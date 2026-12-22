/* SPDX-License-Identifier: MIT-0 */
/*
 * Performance-controller probe (perfctl=1): what user space tells the scheduler about its deadlines.
 *
 * On Apple's phones a closed controller registers sched_perfcontrol_callbacks and sets clocks from them. XNU's
 * half of that interface is open and nothing is registered here, so work_interval_notify(), the call a render
 * thread makes at the end of each frame with its start, finish and deadline, goes nowhere. Whether iOS makes that
 * call on hardware it does not recognise decides whether a governor can work from frame deadlines instead of load.
 *
 * This only counts. Callbacks run on the scheduler's paths, so they touch nothing but atomics; a thread call logs
 * the totals every five seconds, and only when they moved.
 */

#include <stdatomic.h>
#include <stdint.h>
#include <kern/clock.h>
#include <kern/startup.h>
#include <kern/thread_call.h>
#include <machine/machine_routines.h>
#include <pexpert/pexpert.h>
#include <sys/hakios.log.h>
#include <sys/sysctl.h>

#define PERFCTL_LOG_SECS        5
#define PERFCTL_NTYPES          16      /* WORK_INTERVAL_TYPE_MASK's field, shifted down */
#define PERFCTL_TYPE_SHIFT      28

static _Atomic uint64_t notifies[PERFCTL_NTYPES];
static _Atomic uint64_t with_deadline, missed, slack_us;
static _Atomic uint64_t ctl_start, ctl_update, ctl_finish;
static _Atomic uint64_t deadlines_passed;

static thread_call_t call;

SYSCTL_DECL(_kern_hakios);
SYSCTL_QUAD(_kern_hakios, OID_AUTO, perfctl_with_deadline, CTLFLAG_RD | CTLFLAG_LOCKED, (uint64_t *)&with_deadline, "");
SYSCTL_QUAD(_kern_hakios, OID_AUTO, perfctl_missed, CTLFLAG_RD | CTLFLAG_LOCKED, (uint64_t *)&missed, "");

static void
on_notify(perfcontrol_state_t state __unused, perfcontrol_work_interval_t wi)
{
	uint64_t ns;

	atomic_fetch_add_explicit(&notifies[(wi->create_flags >> PERFCTL_TYPE_SHIFT) % PERFCTL_NTYPES], 1, memory_order_relaxed);
	if (wi->deadline == 0 || wi->finish == 0) {
		return;
	}
	atomic_fetch_add_explicit(&with_deadline, 1, memory_order_relaxed);
	if (wi->finish > wi->deadline) {
		atomic_fetch_add_explicit(&missed, 1, memory_order_relaxed);
		return;
	}
	absolutetime_to_nanoseconds(wi->deadline - wi->finish, &ns);
	atomic_fetch_add_explicit(&slack_us, ns / NSEC_PER_USEC, memory_order_relaxed);
}

static void
on_ctl(perfcontrol_state_t state __unused, perfcontrol_work_interval_instance_t wi)
{
	_Atomic uint64_t *count = wi->ctl == WORK_INTERVAL_START ? &ctl_start :
	    wi->ctl == WORK_INTERVAL_UPDATE ? &ctl_update : &ctl_finish;

	atomic_fetch_add_explicit(count, 1, memory_order_relaxed);
}

static void
on_deadline_passed(uint64_t deadline __unused)
{
	atomic_fetch_add_explicit(&deadlines_passed, 1, memory_order_relaxed);
}

static void
tick(thread_call_param_t p0 __unused, thread_call_param_t p1 __unused)
{
	static uint64_t last;
	uint64_t total = 0, deadline, met;
	uint64_t ctl = ctl_start + ctl_update + ctl_finish;

	for (unsigned i = 0; i < PERFCTL_NTYPES; i++) {
		total += notifies[i];
	}
	if (total + ctl + deadlines_passed != last) {
		last = total + ctl + deadlines_passed;
		met = with_deadline - missed;
		say("perfctl: notify %llu (with deadline %llu, missed %llu, mean slack %llu us) ctl %llu/%llu/%llu passed %llu\n",
		    total, (uint64_t)with_deadline, (uint64_t)missed, met ? slack_us / met : 0,
		    (uint64_t)ctl_start, (uint64_t)ctl_update, (uint64_t)ctl_finish, (uint64_t)deadlines_passed);
		for (unsigned i = 0; i < PERFCTL_NTYPES; i++) {
			if (notifies[i] != 0) {
				say("perfctl: type %u: %llu\n", i, (uint64_t)notifies[i]);
			}
		}
	}
	clock_interval_to_deadline(PERFCTL_LOG_SECS, NSEC_PER_SEC, &deadline);
	thread_call_enter_delayed(call, deadline);
}

static struct sched_perfcontrol_callbacks callbacks = {
	.version = SCHED_PERFCONTROL_CALLBACKS_VERSION_7,
	.work_interval_notify = on_notify,
	.work_interval_ctl = on_ctl,
	.deadline_passed = on_deadline_passed,
};

__startup_func
static void
perfctl_init(void)
{
	uint32_t enabled = 0;

	if (!PE_parse_boot_argn("perfctl", &enabled, sizeof(enabled)) || !enabled) {
		return;
	}
	sched_perfcontrol_register_callbacks(&callbacks, 0);
	call = thread_call_allocate(tick, NULL);
	tick(NULL, NULL);
}
STARTUP(EARLY_BOOT, STARTUP_RANK_LAST, perfctl_init);

/*
 * CPU profile (cpuprof=SECONDS): every SECONDS, from a minute after the boot, one line of the processes that used the
 * most CPU since the last, each split into user time (its own code: an app, CoreAnimation in backboardd, Mesa's GL in
 * whoever draws) and system time (the kernel on its behalf: system calls, the drivers they reach, page faults), with
 * kernel_task for the kernel's own threads. Read only: fill_taskprocinfo() as proc_pidinfo(PROC_PIDTASKINFO) answers.
 */
#include <sys/proc_internal.h>
#include <sys/bsdtask_info.h>
extern task_t kernel_task;
#include <sys/systm.h>
#include <libkern/libkern.h>

#define CPUPROF_MAX             640
#define CPUPROF_TOP             8
struct cpuprof_ent {
	int pid;
	uint64_t user, sys;     /* mach absolute time */
	char name[20];
};
static struct cpuprof_ent cp_prev[CPUPROF_MAX], cp_now[CPUPROF_MAX];
static int cp_nprev, cp_nnow;
static uint32_t cpuprof_secs;
static thread_call_t cp_call;

static int
cp_collect(proc_t p, __unused void *arg)
{
	struct proc_taskinfo_internal ti;
	task_t t;
	struct cpuprof_ent *e;

	if (cp_nnow >= CPUPROF_MAX || (t = proc_task(p)) == TASK_NULL) {
		return PROC_RETURNED;
	}
	bzero(&ti, sizeof(ti));
	fill_taskprocinfo(t, &ti);
	e = &cp_now[cp_nnow++];
	e->pid = proc_pid(p);
	e->user = ti.pti_total_user;
	e->sys = ti.pti_total_system;
	strlcpy(e->name, proc_best_name(p), sizeof(e->name));
	return PROC_RETURNED;
}

static uint64_t
cp_ms(uint64_t abs)
{
	uint64_t ns = 0;

	absolutetime_to_nanoseconds(abs, &ns);
	return ns / NSEC_PER_MSEC;
}


/* per thread, for kernel_task and for backboardd: the threads that ran the most since the last tick. Every table is
 * static: a kernel stack is 16 KB (these on it froze the phone a minute after the boot, 18 December 2026); only
 * cp_tick() runs this, from its one thread call */
#define CPT_MAX                 1200
#define CPT_TOP                 10
struct cpt_ent {
	uint64_t tid, ns;       /* user + system, nanoseconds */
	uint64_t user, sys;
	char name[32];
};
static struct cpt_ent cpt_prev[2][CPT_MAX];
static int cpt_nprev[2];
static struct cpt_ent cpt_now[CPT_MAX];
static uint64_t cpt_ids[CPT_MAX];

static void
cp_threads(int slot, task_t task, const char *label)
{
	static struct proc_threadinfo_internal ti;
	static uint64_t d[CPT_MAX], du[CPT_MAX];
	static char line[700];
	int n, top[CPT_TOP], ntop = 0;
	size_t k = 0;

	n = fill_taskthreadlist(task, cpt_ids, CPT_MAX, true) / (int)sizeof(uint64_t);
	for (int i = 0; i < n; i++) {
		bzero(&ti, sizeof(ti));
		cpt_now[i].tid = cpt_ids[i];
		cpt_now[i].name[0] = 0;
		cpt_now[i].user = cpt_now[i].sys = 0;
		if (fill_taskthreadinfo(task, cpt_ids[i], true, &ti, NULL, NULL) == 0) {
			cpt_now[i].user = ti.pth_user_time;
			cpt_now[i].sys = ti.pth_system_time;
			strlcpy(cpt_now[i].name, ti.pth_name, sizeof(cpt_now[i].name));
		}
		cpt_now[i].ns = cpt_now[i].user + cpt_now[i].sys;
		d[i] = du[i] = 0;
		if (strncmp(cpt_now[i].name, "idle", 4) == 0) {
			continue;       /* (the processors' idle threads: time nobody used, not a cost) */
		}
		for (int j = 0; j < cpt_nprev[slot]; j++) {
			if (cpt_prev[slot][j].tid == cpt_now[i].tid) {
				d[i] = cpt_now[i].ns >= cpt_prev[slot][j].ns ? cpt_now[i].ns - cpt_prev[slot][j].ns : 0;
				du[i] = cpt_now[i].user >= cpt_prev[slot][j].user ? cpt_now[i].user - cpt_prev[slot][j].user : 0;
				break;
			}
		}
		int at = ntop;
		while (at > 0 && d[top[at - 1]] < d[i]) {
			at--;
		}
		if (at < CPT_TOP) {
			for (int m = (ntop < CPT_TOP ? ntop : CPT_TOP - 1); m > at; m--) {
				top[m] = top[m - 1];
			}
			top[at] = i;
			if (ntop < CPT_TOP) {
				ntop++;
			}
		}
	}
	if (cpt_nprev[slot] > 0) {
		k += (size_t)snprintf(line + k, sizeof(line) - k, "cpuprof: %s threads (%d):", label, n);
		for (int i = 0; i < ntop && k < sizeof(line) - 80; i++) {
			int x = top[i];

			if (d[x] < NSEC_PER_MSEC) {
				break;
			}
			k += (size_t)snprintf(line + k, sizeof(line) - k, " | %s %llu (u %llu)", cpt_now[x].name[0] ? cpt_now[x].name :
			    "?", d[x] / NSEC_PER_MSEC, du[x] / NSEC_PER_MSEC);
		}
		say("%s\n", line);
	}
	memcpy(cpt_prev[slot], cpt_now, sizeof(cpt_now[0]) * (size_t)n);
	cpt_nprev[slot] = n;
}

static void
cp_tick(__unused thread_call_param_t p0, __unused thread_call_param_t p1)
{
	static uint64_t du[CPUPROF_MAX], ds[CPUPROF_MAX];
	static char line[600];
	uint64_t all = 0, deadline;
	int top[CPUPROF_TOP], ntop = 0;
	size_t k = 0;

	cp_nnow = 0;
	proc_iterate(PROC_ALLPROCLIST, cp_collect, NULL, NULL, NULL);
	for (int i = 0; i < cp_nnow; i++) {
		du[i] = ds[i] = 0;
		for (int j = 0; j < cp_nprev; j++) {
			if (cp_prev[j].pid == cp_now[i].pid) {
				du[i] = cp_now[i].user >= cp_prev[j].user ? cp_now[i].user - cp_prev[j].user : 0;
				ds[i] = cp_now[i].sys >= cp_prev[j].sys ? cp_now[i].sys - cp_prev[j].sys : 0;
				break;
			}
		}
		all += du[i] + ds[i];
		/* the CPUPROF_TOP largest, kept in order */
		int at = ntop;
		while (at > 0 && du[top[at - 1]] + ds[top[at - 1]] < du[i] + ds[i]) {
			at--;
		}
		if (at < CPUPROF_TOP) {
			for (int m = (ntop < CPUPROF_TOP ? ntop : CPUPROF_TOP - 1); m > at; m--) {
				top[m] = top[m - 1];
			}
			top[at] = i;
			if (ntop < CPUPROF_TOP) {
				ntop++;
			}
		}
	}
	if (cp_nprev > 0) {
		k += (size_t)snprintf(line + k, sizeof(line) - k, "cpuprof: %u s: all %llu ms of %u (8 cores x %u s)", cpuprof_secs,
		    cp_ms(all), 8000 * cpuprof_secs, cpuprof_secs);
		for (int i = 0; i < ntop && k < sizeof(line) - 64; i++) {
			int x = top[i];

			if (du[x] + ds[x] == 0) {
				break;
			}
			k += (size_t)snprintf(line + k, sizeof(line) - k, " | %s %llu (u %llu s %llu)", cp_now[x].name,
			    cp_ms(du[x] + ds[x]), cp_ms(du[x]), cp_ms(ds[x]));
		}
		say("%s\n", line);
	}
	memcpy(cp_prev, cp_now, sizeof(cp_now[0]) * (size_t)cp_nnow);
	cp_nprev = cp_nnow;
	cp_threads(0, kernel_task, "kernel_task");
	for (int i = 0; i < cp_nnow; i++) {
		if (strcmp(cp_now[i].name, "backboardd") == 0) {
			proc_t bp = proc_find(cp_now[i].pid);

			if (bp != PROC_NULL) {
				if (proc_task(bp) != TASK_NULL) {
					cp_threads(1, proc_task(bp), "backboardd");
				}
				proc_rele(bp);
			}
			break;
		}
	}
	clock_interval_to_deadline(cpuprof_secs, NSEC_PER_SEC, &deadline);
	thread_call_enter_delayed(cp_call, deadline);
}

__startup_func
static void
cpuprof_init(void)
{
	uint64_t deadline;

	if (!PE_parse_boot_argn("cpuprof", &cpuprof_secs, sizeof(cpuprof_secs)) || cpuprof_secs == 0) {
		return;
	}
	if (cpuprof_secs > 60) {
		cpuprof_secs = 60;
	}
	cp_call = thread_call_allocate(cp_tick, NULL);
	clock_interval_to_deadline(60, NSEC_PER_SEC, &deadline);
	thread_call_enter_delayed(cp_call, deadline);
}
STARTUP(EARLY_BOOT, STARTUP_RANK_LAST, cpuprof_init);

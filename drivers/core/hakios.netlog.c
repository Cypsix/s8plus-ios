/*
 * hakios.netlog.c: the console's text over the network, for a phone with no serial port and a USB port that does not
 * carry a log (the Galaxy S8+: CDC-ACM enumerates and Windows will not start it).
 *
 * Everything that reaches the console is copied into a ring of 1 MB: the kernel's printf (conslog_putc, also while the
 * console is quiet) and every program's writes to /dev/console (console_write, km.c), CoreAnimation's window server
 * and launchd's jobs among them. Copying takes no lock and never waits (a fetch-and-add for the place, then the bytes),
 * so it is safe wherever console_write is called; the ring is static, so nothing is lost before this file's start.
 *
 * With boot-arg netlog=1 a kernel thread listens on TCP port 7777 (netlog_port=N) on every interface, once the network
 * stack takes a socket (it retries every two seconds until then). One client at a time: on connecting it is sent the
 * whole ring as it stands (the boot from its start, while it still fits), then everything new, every 200 ms. A client
 * that goes away is dropped and the next one is waited for. The PC connects to the phone (C:\S8plus\uefi-test\
 * netlog.cmd), not the other way round, so the PC's firewall has nothing to let in. What it sends is the log as the
 * screen shows it: on a network of one's own only.
 */
#include <sys/param.h>
#include <sys/systm.h>
#include <sys/kpi_socket.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <kern/thread.h>
#include <kern/clock.h>
#include <pexpert/pexpert.h>
#include <sys/vnode.h>
#include <sys/vnode_internal.h>
#include <sys/mount.h>
#include <sys/fcntl.h>
#include <sys/kauth.h>

extern kern_return_t thread_terminate(thread_t thread);

#define NETLOG_RING     (1u << 22)      /* 4 MB: a boot and a few minutes after it */
#define NETLOG_CHUNK    8192u

static char netlog_ring[NETLOG_RING];
static uint64_t netlog_head;            /* bytes ever written; the ring holds the last NETLOG_RING of them */

/* any context: no lock, no wait (a byte being written while it is sent may go out stale: it is a log) */
void hakios_netlog_put(const char *s, int n);
void
hakios_netlog_put(const char *s, int n)
{
	uint64_t at;

	if (s == NULL || n <= 0) {
		return;
	}
	at = __atomic_fetch_add(&netlog_head, (uint64_t)n, __ATOMIC_RELAXED);
	for (int i = 0; i < n; i++) {
		netlog_ring[(at + (uint64_t)i) & (NETLOG_RING - 1)] = s[i];
	}
}

static void
netlog_sleep_ms(uint32_t ms)
{
	delay_for_interval(ms, NSEC_PER_MSEC);
}

/* the ring from `pos` up to the head, in pieces; false when the client is gone */
static bool
netlog_send_new(socket_t client, uint64_t *pos)
{
	uint64_t head = __atomic_load_n(&netlog_head, __ATOMIC_RELAXED);

	if (head - *pos > NETLOG_RING - NETLOG_CHUNK) {
		*pos = head - (NETLOG_RING - NETLOG_CHUNK);     /* overrun: the oldest is gone */
	}
	while (*pos < head) {
		uint64_t off = *pos & (NETLOG_RING - 1);
		size_t n = (size_t)MIN(head - *pos, (uint64_t)NETLOG_CHUNK);
		struct iovec iov;
		struct msghdr msg;
		size_t sent = 0;
		errno_t error;

		if (off + n > NETLOG_RING) {
			n = (size_t)(NETLOG_RING - off);
		}
		iov.iov_base = &netlog_ring[off];
		iov.iov_len = n;
		bzero(&msg, sizeof(msg));
		msg.msg_iov = &iov;
		msg.msg_iovlen = 1;
		error = sock_send(client, &msg, 0, &sent);
		if (error != 0 || sent == 0) {
			return false;
		}
		*pos += sent;
	}
	return true;
}

static void
netlog_thread(void *arg, __unused wait_result_t wr)
{
	uint32_t port = (uint32_t)(uintptr_t)arg;
	socket_t listener = NULL;
	bool told = false;

	for (;;) {
		socket_t client = NULL;
		uint64_t pos;

		if (listener == NULL) {
			struct sockaddr_in at;
			int one = 1;

			if (sock_socket(PF_INET, SOCK_STREAM, IPPROTO_TCP, NULL, NULL, &listener) != 0) {
				listener = NULL;
				netlog_sleep_ms(2000);
				continue;
			}
			(void)sock_setsockopt(listener, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
			bzero(&at, sizeof(at));
			at.sin_len = sizeof(at);
			at.sin_family = AF_INET;
			at.sin_port = htons((uint16_t)port);
			at.sin_addr.s_addr = htonl(INADDR_ANY);
			if (sock_bind(listener, (struct sockaddr *)&at) != 0 || sock_listen(listener, 1) != 0) {
				sock_close(listener);
				listener = NULL;
				netlog_sleep_ms(2000);
				continue;
			}
			if (!told) {
				printf("netlog: the console's text on TCP port %u (C:\\S8plus\\uefi-test\\netlog.cmd on the PC)\n", port);
				told = true;
			}
		}
		if (sock_accept(listener, NULL, 0, 0, NULL, NULL, &client) != 0 || client == NULL) {
			netlog_sleep_ms(1000);
			continue;
		}
		{
			struct timeval tv = { .tv_sec = 10, .tv_usec = 0 };     /* a send that cannot go for 10 s: the client is gone */

			(void)sock_setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
		}
		printf("netlog: a client connected: the log from the start of the ring\n");
		pos = 0;
		while (netlog_send_new(client, &pos)) {
			netlog_sleep_ms(200);
		}
		sock_close(client);
		printf("netlog: the client went away\n");
	}
}

/*
 * The halt's log kept on the phone (the Galaxy S8+, 20 Dec 2026): the network goes away part of the way into a shutdown,
 * so from launchd's "shutdown UNINITIALIZED -> COMMITTED" on, the ring's last 512 KB are written to
 * /private/var/log/hakios-halt.log every 2 s, and once more from reboot_kernel just before the halt (the data volume is
 * no longer unmounted on the S8+). Read after the next boot over SSH.
 */
#define HALT_LOG_PATH   "/private/var/log/hakios-halt.log"
#define HALT_LOG_SIZE   (512u * 1024u)

static volatile int halt_log_saving;

void hakios_netlog_save(const char *why);
void
hakios_netlog_save(const char *why)
{
	vfs_context_t context = vfs_context_kernel();
	vnode_t vnode = NULLVP;
	uint64_t head, from, n, at, first;
	off_t offset = 0;
	char line[96];
	int error;

	if (rootvnode == NULLVP || __atomic_exchange_n(&halt_log_saving, 1, __ATOMIC_ACQUIRE)) {
		return;
	}
	snprintf(line, sizeof(line), "\nnetlog: the halt log saved (%s)\n", why);
	hakios_netlog_put(line, (int)strlen(line));
	error = vnode_open(HALT_LOG_PATH, FWRITE | O_CREAT | O_TRUNC | O_NOFOLLOW, 0644, 0, &vnode, context);
	if (error == 0) {
		head = __atomic_load_n(&netlog_head, __ATOMIC_RELAXED);
		from = head > HALT_LOG_SIZE ? head - HALT_LOG_SIZE : 0;
		n = head - from;
		at = from & (NETLOG_RING - 1);
		first = NETLOG_RING - at < n ? NETLOG_RING - at : n;
		error = vn_rdwr(UIO_WRITE, vnode, netlog_ring + at, (int)first, offset, UIO_SYSSPACE, IO_NOAUTH | IO_SYNC,
		    vfs_context_ucred(context), NULL, vfs_context_proc(context));
		offset += (off_t)first;
		if (error == 0 && n > first) {
			error = vn_rdwr(UIO_WRITE, vnode, netlog_ring, (int)(n - first), offset, UIO_SYSSPACE,
			    IO_NOAUTH | IO_SYNC, vfs_context_ucred(context), NULL, vfs_context_proc(context));
		}
		(void)VNOP_FSYNC(vnode, MNT_WAIT, context);
		(void)vnode_close(vnode, FWRITE, context);
	}
	__atomic_store_n(&halt_log_saving, 0, __ATOMIC_RELEASE);
}

/* every 2 s: the new text looked at for launchd's shutdown; from then on, the halt log saved */
static void
halt_log_thread(__unused void *arg, __unused wait_result_t wr)
{
	static const char mark[] = "shutdown UNINITIALIZED -> COMMITTED";
	uint64_t seen = __atomic_load_n(&netlog_head, __ATOMIC_RELAXED);
	size_t matched = 0;
	bool shutting = false;

	for (;;) {
		netlog_sleep_ms(2000);
		if (shutting) {
			hakios_netlog_save("every 2 s");
			continue;
		}
		uint64_t head = __atomic_load_n(&netlog_head, __ATOMIC_RELAXED);
		if (head - seen > NETLOG_RING) {
			seen = head - NETLOG_RING;
		}
		for (; seen < head && !shutting; seen++) {
			char c = netlog_ring[seen & (NETLOG_RING - 1)];
			matched = c == mark[matched] ? matched + 1 : (c == mark[0] ? 1 : 0);
			if (matched == sizeof(mark) - 1) {
				shutting = true;
				printf("netlog: a shutdown: its log saved to %s every 2 s\n", HALT_LOG_PATH);
			}
		}
	}
}

void hakios_netlog_init(void);
void
hakios_netlog_init(void)
{
	uint32_t on = 0, port = 7777;
	thread_t thread;

	if (!PE_parse_boot_argn("netlog", &on, sizeof(on)) || on == 0) {
		return;
	}
	(void)PE_parse_boot_argn("netlog_port", &port, sizeof(port));
	if (port == 0 || port > 65535) {
		port = 7777;
	}
	if (kernel_thread_start(netlog_thread, (void *)(uintptr_t)port, &thread) == KERN_SUCCESS) {
		thread_deallocate(thread);
	}
	if (kernel_thread_start(halt_log_thread, NULL, &thread) == KERN_SUCCESS) {
		thread_deallocate(thread);
	}
}

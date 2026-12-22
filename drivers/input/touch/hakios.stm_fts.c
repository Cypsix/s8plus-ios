#define HAKIOS_SOC_FIXED
/*
 * Touch input for the Galaxy S8+ (dream2lte, SM-G955F, Exynos 8895): an STMicroelectronics FingerTipS FTS8CD56 at
 * 0x49 on hsi2c_23 (0x108E0000, USI09), where the S8 has a Samsung S6SY761 at 0x48 on the same bus
 * (hakios.s6sy761.c). Its records reach /dev/hakios-touch (sys/hakios.input.h). Enabled by boot-arg stm_fts=1.
 *
 * Unlike the S8's, the S8+'s touch supplies are not boot-on in its device tree (every board revision, 07 to 10:
 * tsp_io is the S2MPS17's LDO34 at 1.85 V, tsp_avdd its LDO35 at 3.3 V), so this driver switches them on itself if
 * it finds them off, through ACPM (drivers/soc/exynos/hakios.exynos_acpm.c), as hakios.cs47l93.c does for its own two.
 *
 * The bus is the same polled HSI2C as the S8's (drivers/soc/exynos/hakios.exynos_hsi2c.c), its clocks, USI mode and
 * pins set up here (the bus below); the attention line is the same pin, gpa1-0 of the ALIVE block, low while events wait.
 *
 * Sources for these facts, read and not copied: Samsung's device trees and driver for the S8+
 * (acroreiser/android_kernel_samsung_universal8895@0288020e9751: exynos8895-dream2lte_common.dtsi,
 * exynos8895-dream2lte_eur_open_07..10.dts, drivers/input/touchscreen/stm/fts_ts.c and fts_ts.h, the driver
 * CONFIG_TOUCHSCREEN_FTS of exynos8895-dream2lte_defconfig), and Samsung's drivers/regulator/s2mps17.c for the LDOs'
 * voltage steps. Written, not seen: nobody has run this on an S8+ yet. Every step says what it does in the log.
 */
#include <kern/clock.h>
#include <kern/thread.h>
#include <libkern/libkern.h>
#include <mach/mach_types.h>
#include <pexpert/pexpert.h>
#include <sys/hakios.exynos_acpm.h>
#include <sys/hakios.exynos_hsi2c.h>
#include <sys/hakios.exynos_soc.h>
#include <sys/hakios.input.h>
#include <sys/sysctl.h>
#include <sys/systm.h>
#include <sys/hakios.log.h>
#include <sys/hakios.xnu.h>

/* ---- where things are ---- */
#ifdef EXYNOS_GPIO_ALIVE_PA
#define ALIVE_PA                EXYNOS_GPIO_ALIVE_PA
#else
#define ALIVE_PA                0x164B0000UL    /* the Exynos 8895's pinctrl_alive */
#endif
#define GPA1                    0x040           /* bank gpa1: CON +0, DAT +4, PUD +8 */
#define IRQ_PIN                 0               /* gpa1-0: the chip's attention line (stm,irq_gpio), low with events */
#define CHIP                    0x49

#ifdef EXYNOS_TOUCH_HSI2C_PA
#define TOUCH_HSI2C_PA          EXYNOS_TOUCH_HSI2C_PA
#else
#define TOUCH_HSI2C_PA          0x108E0000UL    /* hsi2c_23 (USI09 of PERIC1) */
#endif

/*
 * Not left set up by anything before this kernel on the S8+ (UEFI's boot: every HSI2C register read 0, 14 December
 * 2026), so set up here as the S8's other buses are (hakios.max77705.c, USI13) and as Floppikrob's S8 loader does for
 * this one (shim/dreamlte/touch_probe.c): CMU_PERIC1's two USI09 gates on, its user mux to the 26 MHz oscillator
 * (+0x240 bit 4 clear), SYSREG_PERIC1's USI09 word to USI v1 mode 3 (hsi2c0_hsi2c1), the pins gpe3-0/1 to function 2.
 */
static struct hakios_hsi2c bus = {
	.name = "stm_fts",
	.regs_pa = TOUCH_HSI2C_PA,
	.usi_mode_pa = 0x1082101C, .usi_mode = 0x3,
	.cmu_pa = 0x10800000, .cmu_size = 0x4000,
	.gates = { 0x20AC, 0x20B0 }, .ngates = 2,
	.qch = 0, .div = 0, .mux = 0x0240,
	.pins_pa = 0x10980120, .pins_mask = 0xffu, .pins_want = 0x22u,
	.ipclk_mhz = 26, .bus_hz = 400000,       /* as the S8's S6SY761 on this bus */
};

/* ---- the chip's protocol (Samsung's fts_ts.h) ---- */

/*
 * Commands of one byte, written alone:
 *   0x93 sense on, 0x92 sense off, 0xA1 flush the event FIFO, 0xA2 force a calibration, 0xAA release info
 * Reads: a command byte, then a repeated start and the answer:
 *   0x85 one event (8 bytes), 0x86 every event waiting (8 bytes each)
 * Its registers ("D3" access): 0xB6 0x00 <reg> written with a value, or written and then read, with ONE DUMMY BYTE in
 * front of the answer:
 *   B6 00 28 80    system reset; the chip answers with the event 0x10, "controller ready"
 *   B6 00 04       chip id: 0x36 0x70 for an FTS
 *   B6 00 23       how many events wait: (the second byte) / 2
 *   B6 00 2C 48    the attention line on (08: off)
 *   B6 00 1E 20    the warm boot's CRC check on (FTS8: off after power-on)
 * An event's byte 0: [3:0] its id (3 a finger down, 4 up, 5 moved), [7:4] the finger. X = b1 | (b2 & 15) << 8,
 * Y = b2 >> 4 | b3 << 4, in pixels, 0-1439 x 0-2959 (stm,max_coords). Other ids take all of byte 0: 0x10 ready
 * (the chip restarted), 0x0F an error, 0x19 and 0x1A release info.
 */
#define CMD_SENSE_ON            0x93
#define CMD_FLUSH               0xA1
#define CMD_FORCE_CAL           0xA2
#define CMD_RELEASE_INFO        0xAA
#define CMD_ONE_EVENT           0x85
#define CMD_ALL_EVENTS          0x86
#define EV_ENTER                0x03
#define EV_LEAVE                0x04
#define EV_MOTION               0x05
#define EV_ERROR                0x0F
#define EV_READY                0x10
#define EV_INTERNAL_RELEASE     0x19
#define EV_EXTERNAL_RELEASE     0x1A
#define FTS_ID0                 0x36
#define FTS_ID1                 0x70
#define EVENT_SIZE              8
#define EVENTS_MOST             31
#define FINGERS                 10
#define MAX_X                   1439
#define MAX_Y                   2959

#define POLL_MS                 4
#define MINUTE_TICKS            (60 * 1000 / POLL_MS)

static vm_offset_t alive;
static uint32_t power = 1;              /* stm_fts_power=0: never touch the supplies */
static uint32_t force_cal = 1;          /* stm_fts_cal=0: no forced calibration after sense on */
static uint32_t repeated_start = 1;     /* stm_fts_rs=0: a STOP between a read's command and its answer */
static struct {
	uint64_t events, downs;
} stats;
static bool finger_down[FINGERS];

static inline uint32_t
rd(vm_offset_t base, uint32_t off)
{
	return *(volatile uint32_t *)(base + off);
}

static inline void
wr(vm_offset_t base, uint32_t off, uint32_t v)
{
	*(volatile uint32_t *)(base + off) = v;
}

/* write bytes to the chip (a command and its data) */
static uint32_t
chip_write(const uint8_t *data, uint32_t len)
{
	uint8_t buf[8];

	if (len == 0 || len > sizeof(buf)) {
		return 1;
	}
	memcpy(buf, data, len);
	return hakios_hsi2c_message(&bus, CHIP, false, buf, len, true);
}

static uint32_t
chip_cmd(uint8_t cmd)
{
	return chip_write(&cmd, 1);
}

/* write `cmd` (1 to 3 bytes), then read the answer; tried three times, as Samsung's fts_read_reg() */
static uint32_t
chip_read(const uint8_t *cmd, uint32_t clen, uint8_t *answer, uint32_t len)
{
	uint8_t c[4];
	uint32_t error = 1;

	if (clen == 0 || clen > sizeof(c)) {
		return 1;
	}
	for (int attempt = 0; attempt < 3; attempt++) {
		memcpy(c, cmd, clen);
		error = hakios_hsi2c_message(&bus, CHIP, false, c, clen, !repeated_start);
		if (error == 0) {
			error = hakios_hsi2c_message(&bus, CHIP, true, answer, len, true);
		}
		if (error == 0) {
			break;
		}
	}
	return error;
}

/* a "D3" register: B6 00 reg, the answer after its dummy byte */
static uint32_t
reg_read(uint8_t reg, uint8_t *answer, uint32_t len)
{
	uint8_t cmd[3] = { 0xB6, 0x00, reg }, buf[16];

	if (len + 1 > sizeof(buf)) {
		return 1;
	}
	uint32_t error = chip_read(cmd, 3, buf, len + 1);
	if (error == 0) {
		memcpy(answer, buf + 1, len);
	}
	return error;
}

static uint32_t
reg_write(uint8_t reg, uint8_t value)
{
	uint8_t cmd[4] = { 0xB6, 0x00, reg, value };

	return chip_write(cmd, 4);
}

/* read one event; 0 and e[0] == 0 when there was none */
static uint32_t
one_event(uint8_t *e)
{
	uint8_t cmd = CMD_ONE_EVENT;

	memset(e, 0, EVENT_SIZE);
	return chip_read(&cmd, 1, e, EVENT_SIZE);
}

/* after a reset: read events until "controller ready", up to `tries` of them 20 ms apart (fts_wait_for_ready()) */
static bool
wait_ready(uint32_t tries)
{
	uint8_t e[EVENT_SIZE];

	for (uint32_t i = 0; i < tries; i++) {
		if (one_event(e) == 0) {
			if (e[0] == EV_READY) {
				return true;
			}
			if (e[0] == EV_ERROR) {
				say("stm_fts: an error event while waiting: %02x %02x %02x %02x%s\n", e[0], e[1], e[2], e[3],
				    e[1] == 0x03 ? " (its flash is corrupt: its firmware would have to be written again)" : "");
				if (e[1] == 0x03) {
					return false;
				}
			}
		}
		delay_for_interval(20, NSEC_PER_MSEC);
	}
	return false;
}

/* ---- events ---- */

extern kern_return_t kernel_thread_start_priority(thread_continue_t continuation, void *parameter, integer_t priority,
    thread_t *new_thread);

static uint32_t trace_left;             /* stm_fts_trace=N: say the first N finger events */

#ifndef HAKIOS_S6SY761
/* kern.hakios.touch_events, as hakios.s6sy761.c has it (the first-boot report prints it); one of the two only */
static uint32_t touch_events;
SYSCTL_DECL(_kern_hakios);
SYSCTL_UINT(_kern_hakios, OID_AUTO, touch_events, CTLFLAG_RD | CTLFLAG_LOCKED, &touch_events, 0,
    "finger events read from the STM FTS");
#else
static uint32_t touch_events;
#endif

static void
fingers_changed(void)
{
	uint32_t down = 0;

	for (uint32_t f = 0; f < FINGERS; f++) {
		down += finger_down[f] ? 1 : 0;
	}
	hakios_exynos_cpufreq_fingers(down);
}

static void
all_up(void)
{
	for (uint32_t f = 0; f < FINGERS; f++) {
		if (finger_down[f]) {
			finger_down[f] = false;
			hakios_touch_post(HAKIOS_TOUCH_UP, f, 0, 0);
		}
	}
	fingers_changed();
}

static void restart_sensing(void);

static void
handle_event(const uint8_t *e)
{
	uint32_t id = e[0] & 0x0f;

	if (id == EV_ENTER || id == EV_LEAVE || id == EV_MOTION) {
		uint32_t f = (e[0] >> 4) & 0x0f;
		uint32_t x = (uint32_t)e[1] | ((uint32_t)(e[2] & 0x0f) << 8);
		uint32_t y = ((uint32_t)e[2] >> 4) | ((uint32_t)e[3] << 4);
		uint32_t nx, ny;

		if (f >= FINGERS) {
			return;
		}
		hakios_exynos_cpufreq_touch();
		touch_events++;
		stats.events++;
		if (trace_left > 0) {
			trace_left--;
			say("stm_fts: t %llu ms: finger %u %s at %u,%u\n", (unsigned long long)(mach_absolute_time() / 26000), f,
			    id == EV_LEAVE ? "up" : (finger_down[f] ? "moved" : "down"), x, y);
		}
		nx = x >= MAX_X ? 65535 : x * 65535 / MAX_X;
		ny = y >= MAX_Y ? 65535 : y * 65535 / MAX_Y;
		if (id == EV_LEAVE) {
			if (finger_down[f]) {
				finger_down[f] = false;
				fingers_changed();
				hakios_touch_post(HAKIOS_TOUCH_UP, f, nx, ny);
			}
		} else if (!finger_down[f]) {
			finger_down[f] = true;
			fingers_changed();
			stats.downs++;
			hakios_touch_post(HAKIOS_TOUCH_DOWN, f, nx, ny);
		} else {
			hakios_touch_post(HAKIOS_TOUCH_MOVE, f, nx, ny);
		}
		return;
	}
	switch (e[0]) {
	case 0x00:
		break;
	case EV_READY:
		/* the chip restarted itself (its watchdog, or ESD): sensing is off again */
		say("stm_fts: the chip restarted itself: sense on again\n");
		all_up();
		restart_sensing();
		break;
	case EV_ERROR:
		say("stm_fts: error event %02x %02x %02x %02x %02x %02x %02x %02x\n", e[0], e[1], e[2], e[3], e[4], e[5],
		    e[6], e[7]);
		break;
	default:
		break;
	}
}

/* how many events wait: B6 00 23, its second byte / 2 (fts_interrupt_handler()) */
static void
read_events(void)
{
	uint8_t count = 0, cmd = CMD_ALL_EVENTS, buf[EVENT_SIZE * EVENTS_MOST];
	uint32_t n;

	/* Samsung reads two bytes into a u16 and keeps its high byte: the one after the dummy, all reg_read() returns */
	if (reg_read(0x23, &count, 1) != 0) {
		return;
	}
	n = count / 2;
	if (n == 0) {
		/* the line is low and no count: read one event the plain way, as fts_wait_for_ready() does */
		uint8_t e[EVENT_SIZE];

		if (one_event(e) == 0 && e[0] != 0) {
			handle_event(e);
		}
		return;
	}
	if (n > EVENTS_MOST) {
		n = EVENTS_MOST;
	}
	if (chip_read(&cmd, 1, buf, n * EVENT_SIZE) != 0) {
		return;
	}
	for (uint32_t i = 0; i < n; i++) {
		handle_event(buf + i * EVENT_SIZE);
	}
}

static bool
irq_low(void)
{
	return ((rd(alive, GPA1 + 4) >> IRQ_PIN) & 1) == 0;
}

/* ---- the supplies: S2MPS17 LDO34 (tsp_io, 1.85 V) and LDO35 (tsp_avdd, 3.3 V) ---- */

/*
 * Samsung's s2mps17-private.h: LDO34's control register is 0x5F, LDO35's 0x60; bits 7:6 the on mode (0xC0), 5:0 the
 * voltage. s2mps17.c: LDO34 from 700 mV in 25 mV steps (1.85 V: 46), LDO35 from 1.8 V in 25 mV steps (3.3 V: 60).
 * Only these two registers are ever written, a voltage only while its LDO is off, and each write is read back.
 */
#define L34CTRL                 0x5f
#define L35CTRL                 0x60
#define LDO_ON                  0xc0
#define LDO_VSEL                0x3f
#define L34_1V85                46
#define L35_3V3                 60

static bool
ldo_on(uint8_t reg, uint8_t vsel, const char *name)
{
	uint8_t v = 0;

	if (reg != L34CTRL && reg != L35CTRL) {
		return false;
	}
	if (hakios_acpm_pmic_read(HAKIOS_ACPM_PMIC_PMIC, reg, &v) != 0) {
		say("stm_fts: the PMIC's register %02x could not be read\n", reg);
		return false;
	}
	if ((v & LDO_ON) == LDO_ON) {
		say("stm_fts: %s (%02x) reads %02x: on already%s\n", name, reg, v,
		    (v & LDO_VSEL) == vsel ? "" : ", at another voltage than Samsung's: left alone");
		return true;
	}
	if ((v & LDO_VSEL) != vsel &&
	    (hakios_acpm_pmic_update(HAKIOS_ACPM_PMIC_PMIC, reg, vsel, LDO_VSEL) != 0 ||
	    hakios_acpm_pmic_read(HAKIOS_ACPM_PMIC_PMIC, reg, &v) != 0 || (v & LDO_VSEL) != vsel)) {
		say("stm_fts: %s's voltage could not be set (reads %02x)\n", name, v);
		return false;
	}
	if (hakios_acpm_pmic_update(HAKIOS_ACPM_PMIC_PMIC, reg, LDO_ON, LDO_ON) != 0 ||
	    hakios_acpm_pmic_read(HAKIOS_ACPM_PMIC_PMIC, reg, &v) != 0 || (v & LDO_ON) != LDO_ON) {
		say("stm_fts: %s could not be switched on (reads %02x)\n", name, v);
		return false;
	}
	say("stm_fts: %s (%02x) switched on: reads %02x\n", name, reg, v);
	return true;
}

/* Samsung's order (fts_power_ctrl()): AVDD, 1 ms, DVDD, 5 ms */
static bool
supplies_on(void)
{
	bool ok;

	if (!hakios_acpm_init(say)) {
		say("stm_fts: no ACPM: the supplies cannot be read or switched\n");
		return false;
	}
	ok = ldo_on(L35CTRL, L35_3V3, "LDO35 (tsp_avdd)");
	delay_for_interval(1, NSEC_PER_MSEC);
	ok = ldo_on(L34CTRL, L34_1V85, "LDO34 (tsp_io)") && ok;
	delay_for_interval(5, NSEC_PER_MSEC);
	return ok;
}

/*
 * The attention pin: an input (function 0) or EINT (0xf), with no pull (attn_irq in the device tree). Android's
 * "off" state is an input pulled down, which would hold the line low; only that pin's fields are written. The 8895's
 * ALIVE banks have 4-bit function fields and 2-bit pull fields (Samsung's pinctrl-exynos.c, bank_type_alive).
 */
static void
pin_setup(void)
{
	uint32_t con = rd(alive, GPA1), pud = rd(alive, GPA1 + 8);
	uint32_t fn = (con >> (4 * IRQ_PIN)) & 0xf, pull = (pud >> (2 * IRQ_PIN)) & 0x3;

	say("stm_fts: gpa1-0: function %x, pull %x, level %s\n", fn, pull, irq_low() ? "low" : "high");
	if (fn != 0 && fn != 0xf) {
		wr(alive, GPA1, con & ~(0xfu << (4 * IRQ_PIN)));
	}
	if (pull != 0) {
		wr(alive, GPA1 + 8, pud & ~(0x3u << (2 * IRQ_PIN)));
	}
}

/* ---- sensing ---- */

/* Samsung's fts_init() after the reset: flush, sense on, calibrate, the attention line on */
static void
restart_sensing(void)
{
	(void)chip_cmd(CMD_FLUSH);
	delay_for_interval(10, NSEC_PER_MSEC);
	(void)chip_cmd(CMD_SENSE_ON);
	if (force_cal) {
		(void)chip_cmd(CMD_FORCE_CAL);
	}
	(void)reg_write(0x2C, 0x48);
}

/* the chip reset and waited for; true when it said it is ready */
static bool
system_reset(void)
{
	(void)reg_write(0x1E, 0x20);            /* the warm boot's CRC check on (fts_set_warmboot_crc_enable()) */
	delay_for_interval(10, NSEC_PER_MSEC);
	if (reg_write(0x28, 0x80) != 0) {
		return false;
	}
	delay_for_interval(10, NSEC_PER_MSEC);
	return wait_ready(12);
}

/* release info, for the log: the firmware's and configuration's versions (fts_get_version_info()) */
static void
say_versions(void)
{
	uint8_t e[EVENT_SIZE];

	if (chip_cmd(CMD_RELEASE_INFO) != 0) {
		return;
	}
	for (int i = 0; i < 12; i++) {
		if (one_event(e) != 0) {
			continue;
		}
		if (e[0] == EV_INTERNAL_RELEASE) {
			say("stm_fts: product %02x, firmware %04x, configuration %04x\n", e[2], e[3] << 8 | e[4], e[6] << 8 | e[5]);
		} else if (e[0] == EV_EXTERNAL_RELEASE) {
			say("stm_fts: main version %04x\n", e[1] << 8 | e[2]);
			return;
		}
	}
}

/*
 * Steps, each said before it is made; boot-arg stm_fts_steps=N stops after the first N:
 *   1  map the pins and the bus, and say what they are set to         (nothing written)
 *   2  the supplies on if they are off, the attention pin set up      (the PMIC's LDO34 and LDO35, gpa1-0)
 *   3  the bus reset and set to 400 kHz
 *   4  the chip reset and asked: ready, its id, its versions          (the first transfers)
 *   5  sense on: flush, sense on, calibration, the attention line on
 *   6  watch it (the default)
 */
static void
touch_thread(void *arg, __unused wait_result_t wr_)
{
	uint32_t steps = (uint32_t)(uintptr_t)arg, step = 0;
	uint8_t id[3] = { 0 };

	say("stm_fts: step 1: map ALIVE's pins and hsi2c_23 (0x%llx)\n", (unsigned long long)bus.regs_pa);
	alive = ml_io_map(ALIVE_PA, 0x1000);
	if (!alive || !hakios_hsi2c_map(&bus, say)) {
		goto out;
	}
	say("stm_fts: the attention line is %s\n", irq_low() ? "low" : "high");
	if (++step >= steps) {
		goto out;
	}

	say("stm_fts: step 2: the supplies (S2MPS17 LDO35 3.3 V, then LDO34 1.85 V) and the attention pin\n");
	if (power && !supplies_on()) {
		say("stm_fts: the supplies are not known to be on: going on anyway\n");
	}
	pin_setup();
	hakios_hsi2c_power(&bus);
	if (++step >= steps) {
		goto out;
	}

	say("stm_fts: step 3: the bus reset, at %u kHz from %u MHz\n", bus.bus_hz / 1000, bus.ipclk_mhz);
	hakios_hsi2c_reset(&bus);
	if (++step >= steps) {
		goto out;
	}

	say("stm_fts: step 4: the chip at 0x%x reset\n", CHIP);
	{
		bool ready = false;

		for (int attempt = 1; attempt <= 3 && !ready; attempt++) {
			ready = system_reset();
			if (!ready) {
				say("stm_fts: no \"ready\" after reset %d of 3 (the bus's last error %x)\n", attempt, bus.last_error);
				delay_for_interval(100, NSEC_PER_MSEC);
			}
		}
		if (!ready) {
			say("stm_fts: the chip never said it is ready: no answer at 0x%x, or no power (stm_fts_power=%u)\n", CHIP,
			    power);
			goto out;
		}
	}
	if (reg_read(0x04, id, 3) == 0) {
		say("stm_fts: chip id %02x %02x %02x (%s)\n", id[0], id[1], id[2],
		    id[0] == FTS_ID0 && id[1] == FTS_ID1 ? "an FTS" : "NOT the 36 70 of an FTS");
	}
	say_versions();
	if (++step >= steps) {
		goto out;
	}

	say("stm_fts: step 5: flush, sense on, %s, the attention line on\n", force_cal ? "calibration" : "no calibration");
	restart_sensing();
	if (++step >= steps) {
		goto out;
	}

	say("stm_fts: step 6: watching the attention line every %u ms; 0-%u x 0-%u\n", POLL_MS, MAX_X, MAX_Y);
	for (unsigned tick = 1;; tick++) {
		for (int rounds = 0; rounds < 4 && irq_low(); rounds++) {
			read_events();
		}
		if (tick % MINUTE_TICKS == 0) {
			say("stm_fts: a minute: %llu touches, %llu events, %llu transfers, %llu failed (last %x)\n", stats.downs,
			    stats.events, bus.transfers, bus.errors, bus.last_error);
		}
		if (bus.errors >= 1000 && bus.errors * 2 > bus.transfers) {
			say("stm_fts: more than half of %llu transfers have failed: giving up\n", bus.transfers);
			all_up();
			break;
		}
		delay_for_interval(POLL_MS, NSEC_PER_MSEC);
	}
out:
	if (step < 6 && steps < 6) {
		say("stm_fts: stopping here (stm_fts_steps=%u)\n", steps);
	}
	thread_terminate(current_thread());
}

/*
 * Boot args: stm_fts=1 enables the driver. stm_fts_steps=N (default 6, see touch_thread()). stm_fts_power=0 never
 * touches the supplies. stm_fts_cal=0 skips the forced calibration. stm_fts_rs=0 puts a STOP between a read's command
 * and its answer. stm_fts_ipclk=MHz sets the HSI2C's input clock (default 26, as the S8's). stm_fts_trace=N says the
 * first N finger events. stm_fts_pri=N: the polling thread's priority (default 92, as s6sy761_pri).
 */
void hakios_stm_fts_init(void);
void
hakios_stm_fts_init(void)
{
	uint32_t enabled = 0, steps = 6, pri = 92;
	thread_t thread;

	if (!PE_parse_boot_argn("stm_fts", &enabled, sizeof(enabled)) || enabled == 0) {
		return;
	}
	PE_parse_boot_argn("stm_fts_steps", &steps, sizeof(steps));
	PE_parse_boot_argn("stm_fts_power", &power, sizeof(power));
	PE_parse_boot_argn("stm_fts_cal", &force_cal, sizeof(force_cal));
	PE_parse_boot_argn("stm_fts_rs", &repeated_start, sizeof(repeated_start));
	PE_parse_boot_argn("stm_fts_ipclk", &bus.ipclk_mhz, sizeof(bus.ipclk_mhz));
	PE_parse_boot_argn("stm_fts_trace", &trace_left, sizeof(trace_left));
	PE_parse_boot_argn("stm_fts_pri", &pri, sizeof(pri));
	if (steps == 0 || bus.ipclk_mhz < 26 || bus.ipclk_mhz > 400) {
		return;
	}
	if (kernel_thread_start_priority((thread_continue_t)touch_thread, (void *)(uintptr_t)steps, (integer_t)pri,
	    &thread) == KERN_SUCCESS) {
		thread_deallocate(thread);
	}
}

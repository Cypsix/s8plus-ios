/*
 * The Galaxy S8/S8+'s USB port, the SoC's half: the Exynos 8895's clocks, power isolation and USB PHY, brought up for
 * the device-neutral gadget driver (drivers/usb/hakios.dwc3.c: usb_gadget=N, usb_gadget_soc=exynos8895). The glue
 * interface is hakios.usb_glue.h; the Exynos 9810's (the Galaxy S9) is hakios.exynos_usb.c, which this follows.
 *
 * The hardware (the phone's own device tree, /sys/firmware/fdt from TWRP, SM-G955F rev 0x0a):
 *   usb@10C00000         "samsung,exynos8895-dwusb3": the DWC3 at 0x10C00000; clocks GATE_USBTV_USB30DRD_LINK (714)
 *                        and USBDRD30 (703); dwc3: is_not_vbus_pad, suspend_clk_freq 66 MHz
 *   phy@10E00000         "samsung,exynos8895-usbdrd-phy": USBCON at 0x10E00000 (port 0) and 0x10E10000 (port 1, the
 *                        second SuperSpeed lane pair); is_not_vbus_pad; change_refclk with usbphy-refclk at
 *                        0x10E50070 + 0xC, bit 24 set; the PMU (system controller at 0x16480000) for the isolation
 * Samsung's 8895 kernel (acroreiser/android_kernel_samsung_universal8895, GPL-2.0, read for facts only, no code taken):
 *   phy-exynos-usbdrd.c: TYPE_EXYNOS8895: USBCON version 01_1_1 (0x0111), refsel CLKCORE (2), use_io_for_ovc false,
 *     common_block_disable false, port 0 (the Type-C orientation GPIO picks port 1 for SuperSpeed only); refclk from
 *     ext_xtal at 26 MHz: EXYNOS_FSEL_26MHZ 0x82 (USBPHY_REFCLK_DIFF_26MHZ); power on = PMU +0x704 (USBDEV_PHY_CONTROL)
 *     bit 0 set; exynos_usbdrd_pipe3_init: change_refclk, clocks, then the CAL's enable; the SuperSpeed tune: SSC on,
 *     range 0
 *   phy-samsung-usb3-cal.c: samsung_exynos_cal_usb3phy_enable (the sequence below, step by step), exynos_cal_ss_enable,
 *     exynos_cal_ss_power_down, exynos_cal_usbphy_q_ch; phy-samsung-usb3-cal.h: the registers. The register at USBCON + 0
 *     is the PHY's version: when it reads non-zero, every other register is 4 further on (the CAL moves its base by 4).
 *   cmucal-sfr.c (cal-if/exynos8895): CMU_TOP 0x15A80000: CLKCMU_FSYS0_USBDRD30 mux +0x1068, divider +0x1864, gate
 *     +0x206C; CMU_FSYS0 0x11000000: the user mux +0x180 (MUX_SEL bit 4), the link's gates ACLK +0x2078, REF_CLK
 *     +0x207C, SUSPEND_CLK +0x2080 (CG_VAL 21, MANUAL 20), QCH_USB30DRD_LINK +0x3044; cmucal-vclklut.c: Android's
 *     USBDRD30 setting, divider 7 and mux 1.
 * Not done: the SuperSpeed CR-port tuning (late_enable; the link runs at high speed), the high-speed tuning registers
 * (the values the boot left are said), OTP tuning.
 */
#include <stdarg.h>
#include <stdint.h>
#include <libkern/libkern.h>
#include <mach/mach_types.h>
#include <pexpert/pexpert.h>
#include <sys/errno.h>
#include <sys/systm.h>
#include "hakios.usb_glue.h"
#include <sys/hakios.xnu.h>

#define DWC3_PA                 0x10C00000u
#define DWC3_SIZE               0x10000u
#define USBCON0_PA              0x10E00000u
#define USBCON1_PA              0x10E10000u
#define REFCLK_PA               0x10E50000u
#define REFCLK_REG              0x7Cu           /* 0x10E50070 + 0xC */
#define REFCLK_BIT              (1u << 24)
#define PMU_PA                  0x16480000u
#define PMU_USB_PHY             0x704u
#define PMU_ENABLE              (1u << 0)
#define CMU_TOP_PA              0x15A80000u
#define TOP_MUX                 0x1068u
#define TOP_DIV                 0x1864u
#define TOP_GATE                0x206Cu
#define CMU_FSYS0_PA            0x11000000u
#define FSYS0_USER_MUX          0x0180u
#define FSYS0_ACLK              0x2078u
#define FSYS0_REFCLK            0x207Cu
#define FSYS0_SUSPCLK           0x2080u
#define FSYS0_QCH_LINK          0x3044u
#define GATE_MANUAL             (1u << 20)
#define GATE_CG_VAL             (1u << 21)
#define USER_MUX_SEL            (1u << 4)
#define ANDROID_TOP_MUX         1u
#define ANDROID_TOP_DIV         7u

/* USBCON, from its base + 4 when the version register reads non-zero (phy-samsung-usb3-cal.h) */
#define LINKSYSTEM              0x04u
#define  LS_LINK_SW_RESET       (1u << 28)
#define  LS_FORCE_VBUSVALID     (1u << 8)
#define  LS_FORCE_BVALID        (1u << 7)
#define PHYUTMI                 0x08u
#define  PU_VBUSVLDEXTSEL       (1u << 10)
#define  PU_VBUSVLDEXT          (1u << 9)
#define  PU_OTGDISABLE          (1u << 6)
#define  PU_DRVVBUS             (1u << 4)
#define  PU_DPPULLDOWN          (1u << 3)
#define  PU_DMPULLDOWN          (1u << 2)
#define  PU_FORCESUSPEND        (1u << 1)
#define  PU_FORCESLEEP          (1u << 0)
#define PHYPIPE                 0x0Cu
#define  PP_PHY_CLOCK_SEL       (1u << 4)
#define PHYCLKRST               0x10u
#define  PC_EN_UTMISUSPEND      (1u << 31)
#define  PC_SSC_REFCLKSEL_MASK  (0xFFu << 23)
#define  PC_SSC_RANGE_MASK      (0x3u << 21)
#define  PC_SSC_EN              (1u << 20)
#define  PC_REF_SSP_EN          (1u << 19)
#define  PC_REF_CLKDIV2         (1u << 18)
#define  PC_MPLL_MULT_MASK      (0x7Fu << 11)
#define  PC_FSEL_MASK           (0x3Fu << 5)
#define  PC_RETENABLEN          (1u << 4)
#define  PC_REFCLKSEL_MASK      (0x3u << 2)
#define  PC_PORTRESET           (1u << 1)
#define  PC_COMMONONN           (1u << 0)
#define PHYREG0                 0x14u
#define PHYPARAM0               0x1Cu
#define  PP0_REF_USE_PAD        (1u << 31)
#define PHYTEST                 0x28u
#define  PT_POWERDOWN_SSP       (1u << 3)
#define  PT_POWERDOWN_HSP       (1u << 2)
#define PHYRESUME               0x34u
#define  PR_DIS_LINKGATE_QACT   (1u << 13)
#define  PR_DIS_ID0_QACT        (1u << 12)
#define  PR_DIS_VBUSVALID_QACT  (1u << 11)
#define  PR_DIS_BVALID_QACT     (1u << 10)
#define  PR_FORCE_QACT          (1u << 9)
#define LINKPORT                0x44u
#define  LP_U3_PORT_DISABLE     (1u << 8)
#define  LP_OVCR_U3_SEL         (1u << 3)
#define  LP_OVCR_U2_SEL         (1u << 2)
#define PHYSELECTION            0x6Cu
#define  PS_PIPE_CLK            (1u << 3)
#define  PS_PIPE                (1u << 1)

#define REFSEL_CLKCORE          2u
#define FSEL_26MHZ              0x82u           /* USBPHY_REFCLK_DIFF_26MHZ */

static vm_offset_t usbcon_page, usbcon1_page, pmu, top, fsys0, refclk;
static vm_offset_t r0, r1;                      /* USBCON's registers, past the version word when there is one */
static uint32_t usbcon_ver;
static bool mapped;

static inline uint32_t
rd(vm_offset_t base, uint32_t off)
{
	return *(volatile uint32_t *)(base + off);
}

static inline void
wr(vm_offset_t base, uint32_t off, uint32_t value)
{
	*(volatile uint32_t *)(base + off) = value;
	__asm__ volatile ("dsb sy" ::: "memory");
}

static bool
map_all(usb_glue_say_t say)
{
	if (mapped) {
		return true;
	}
	pmu = ml_io_map(PMU_PA, 0x1000);
	top = ml_io_map(CMU_TOP_PA, 0x3000);
	fsys0 = ml_io_map(CMU_FSYS0_PA, 0x4000);
	usbcon_page = ml_io_map(USBCON0_PA, 0x1000);
	usbcon1_page = ml_io_map(USBCON1_PA, 0x1000);
	refclk = ml_io_map(REFCLK_PA, 0x1000);
	if (pmu == 0 || top == 0 || fsys0 == 0 || usbcon_page == 0 || usbcon1_page == 0 || refclk == 0) {
		say("usb: exynos8895: could not map the PMU, CMU_TOP, CMU_FSYS0, USBCON or the refclk register\n");
		return false;
	}
	mapped = true;
	return true;
}

static void
find_regs(void)
{
	usbcon_ver = rd(usbcon_page, 0);
	r0 = usbcon_page + (usbcon_ver != 0 ? 4 : 0);
	r1 = usbcon1_page + (usbcon_ver != 0 ? 4 : 0);
}

static void
say_usbcon(usb_glue_say_t say, const char *when)
{
	say("usb: exynos8895: USBCON %s: VER %08x LINKSYSTEM %08x PHYUTMI %08x PHYPIPE %08x PHYCLKRST %08x PHYREG0 %08x\n", when,
	    usbcon_ver, rd(r0, LINKSYSTEM), rd(r0, PHYUTMI), rd(r0, PHYPIPE), rd(r0, PHYCLKRST), rd(r0, PHYREG0));
	say("usb: exynos8895: USBCON %s: PHYPARAM0 %08x PHYTEST %08x PHYRESUME %08x LINKPORT %08x PHYSEL %08x; port 1 PHYTEST %08x PHYUTMI %08x\n",
	    when, rd(r0, PHYPARAM0), rd(r0, PHYTEST), rd(r0, PHYRESUME), rd(r0, LINKPORT), rd(r0, PHYSELECTION),
	    rd(r1, PHYTEST), rd(r1, PHYUTMI));
}

static bool
gate_shut(uint32_t gate)
{
	return (gate & GATE_MANUAL) && !(gate & GATE_CG_VAL);
}

/* the clocks as the boot left them; true when the DWC3 and USBCON have a clock to be read with */
static bool
say_clocks(usb_glue_say_t say)
{
	uint32_t gate = rd(top, TOP_GATE), mux = rd(top, TOP_MUX), div = rd(top, TOP_DIV), user = rd(fsys0, FSYS0_USER_MUX);
	uint32_t aclk = rd(fsys0, FSYS0_ACLK), ref = rd(fsys0, FSYS0_REFCLK), susp = rd(fsys0, FSYS0_SUSPCLK);
	bool from_top = (user & USER_MUX_SEL) != 0;

	say("usb: exynos8895: CMU_TOP CLKCMU_FSYS0_USBDRD30: mux %08x (select %u; Android 1), div %08x (ratio %u; Android 7), "
	    "gate %08x%s\n", mux, mux & 3, div, div & 0xf, gate, gate_shut(gate) ? ": SHUT" : "");
	say("usb: exynos8895: CMU_FSYS0: user mux %08x (%s), ACLK %08x%s, REF_CLK %08x%s, SUSPEND_CLK %08x%s, QCH LINK %08x\n",
	    user, from_top ? "from CMU_TOP" : "OSCCLK", aclk, gate_shut(aclk) ? " SHUT" : "", ref, gate_shut(ref) ? " SHUT" : "",
	    susp, gate_shut(susp) ? " SHUT" : "", rd(fsys0, FSYS0_QCH_LINK));
	return !(from_top && gate_shut(gate)) && !gate_shut(aclk);
}

static bool
exynos8895_look(usb_glue_say_t say, __unused uint32_t flags)
{
	if (!map_all(say)) {
		return false;
	}
	uint32_t iso = rd(pmu, PMU_USB_PHY);

	say("usb: exynos8895: PMU +0x704 %08x (%s), refclk register %08x\n", iso, (iso & PMU_ENABLE) ? "out of isolation" : "isolated",
	    rd(refclk, REFCLK_REG));
	if (!say_clocks(say)) {
		say("usb: exynos8895: the controller's clock is shut: USBCON and the DWC3 are not read (usb_gadget_clk=1 opens it)\n");
		return false;
	}
	find_regs();
	say_usbcon(say, "as the boot left it");
	return true;
}

static uint32_t
change(usb_glue_say_t say, const char *step, const char *name, vm_offset_t base, uint32_t off, uint32_t set, uint32_t clear)
{
	uint32_t before = rd(base, off), want = (before & ~clear) | set;

	wr(base, off, want);
	uint32_t after = rd(base, off);
	say("usb: exynos8895: 2%s: %s %08x -> %08x%s\n", step, name, before, after, after == want ? "" : " (NOT as written)");
	return after;
}

static void
open_gate(usb_glue_say_t say, vm_offset_t base, uint32_t off, const char *name)
{
	uint32_t g = rd(base, off);

	if (gate_shut(g)) {
		wr(base, off, g | GATE_CG_VAL);
		say("usb: exynos8895: 2: usb_gadget_clk=1: %s gate %08x -> %08x\n", name, g, rd(base, off));
	}
}

static int
exynos8895_phy_on(usb_glue_say_t say, uint32_t flags)
{
	if (!map_all(say)) {
		return ENXIO;
	}

	/* the clocks: open only what is shut, only when asked, and as Android sets them */
	if (!say_clocks(say)) {
		if (!(flags & USB_GLUE_CLK)) {
			say("usb: exynos8895: 2: a USB clock is shut and usb_gadget_clk is not 1: stopping here\n");
			return ENXIO;
		}
	}
	if (flags & USB_GLUE_CLK) {
		uint32_t gate = rd(top, TOP_GATE);

		if (gate_shut(gate)) {
			uint32_t mux = rd(top, TOP_MUX), div = rd(top, TOP_DIV);

			if ((mux & 3) != ANDROID_TOP_MUX) {
				wr(top, TOP_MUX, (mux & ~3u) | ANDROID_TOP_MUX);
			}
			if ((div & 0xf) != ANDROID_TOP_DIV) {
				wr(top, TOP_DIV, (div & ~0xfu) | ANDROID_TOP_DIV);
			}
			open_gate(say, top, TOP_GATE, "CMU_TOP USBDRD30");
		}
		uint32_t user = rd(fsys0, FSYS0_USER_MUX);
		if (!(user & USER_MUX_SEL)) {
			wr(fsys0, FSYS0_USER_MUX, user | USER_MUX_SEL);
			delay(10);
			say("usb: exynos8895: 2: usb_gadget_clk=1: CMU_FSYS0 user mux %08x -> %08x\n", user, rd(fsys0, FSYS0_USER_MUX));
		}
		open_gate(say, fsys0, FSYS0_ACLK, "FSYS0 ACLK");
		open_gate(say, fsys0, FSYS0_REFCLK, "FSYS0 REF_CLK");
		open_gate(say, fsys0, FSYS0_SUSPCLK, "FSYS0 SUSPEND_CLK");
		if (!say_clocks(say)) {
			return EIO;
		}
	}

	/* a: power on: out of isolation (exynos_usbdrd_phy_power_on, pipe3 phy_isol(, 0, EXYNOS5_PHY_ENABLE)) */
	uint32_t iso = rd(pmu, PMU_USB_PHY);
	wr(pmu, PMU_USB_PHY, iso | PMU_ENABLE);
	say("usb: exynos8895: 2a: PMU +0x704 %08x -> %08x (the PHY out of isolation)\n", iso, rd(pmu, PMU_USB_PHY));

	/* b: change_refclk (the dt's usbphy-refclk) */
	change(say, "b", "refclk", refclk, REFCLK_REG, REFCLK_BIT, 0);

	find_regs();
	say_usbcon(say, "before");

	/* c: the Q-channel workaround and the link reset (exynos_cal_usbphy_q_ch(, 1)) */
	uint32_t v = rd(r0, PHYRESUME);
	v |= PR_DIS_ID0_QACT | PR_DIS_VBUSVALID_QACT | PR_DIS_BVALID_QACT | PR_DIS_LINKGATE_QACT;
	v &= ~PR_FORCE_QACT;
	delay(500);
	wr(r0, PHYRESUME, v);
	delay(500);
	v = rd(r0, PHYRESUME) | PR_FORCE_QACT;
	delay(500);
	wr(r0, PHYRESUME, v);
	v = rd(r0, LINKSYSTEM);
	wr(r0, LINKSYSTEM, v | LS_LINK_SW_RESET);
	delay(10);
	wr(r0, LINKSYSTEM, v & ~LS_LINK_SW_RESET);
	say("usb: exynos8895: 2c: PHYRESUME %08x (QACT forced), LINKSYSTEM %08x (LINK_SW_RESET pulsed)\n", rd(r0, PHYRESUME),
	    rd(r0, LINKSYSTEM));

	/* d: the PHY mux: port 0 */
	change(say, "d", "PHYSELECTION", r0, PHYSELECTION, 0, PS_PIPE | PS_PIPE_CLK);

	/* e: PHYCLKRST: port reset, the reference clock (CLKCORE, 26 MHz) and the SuperSpeed part (exynos_cal_ss_enable) */
	uint32_t clk = rd(r0, PHYCLKRST);
	clk |= PC_PORTRESET;
	clk = (clk & ~PC_REFCLKSEL_MASK) | (REFSEL_CLKCORE << 2);
	clk = (clk & ~PC_FSEL_MASK) | ((FSEL_26MHZ & 0x3f) << 5);
	clk &= ~PC_COMMONONN;                   /* version >= 01_0_1, common block not disabled */
	clk &= ~PC_EN_UTMISUSPEND;
	clk |= PC_RETENABLEN | PC_REF_SSP_EN;
	wr(r0, PHYPARAM0, rd(r0, PHYPARAM0) & ~PP0_REF_USE_PAD);
	uint32_t reg0 = rd(r0, PHYREG0);
	clk = (clk & ~PC_MPLL_MULT_MASK) | (0x60u << 11);
	clk &= ~PC_REF_CLKDIV2;
	/*
	 * The CAL writes SSC_REFCLKSEL 0x108 into an 8-bit field: its ninth bit lands in bit 31, EN_UTMISUSPEND, which lets the
	 * link put the 2.0 PHY's clock to sleep. Here the field gets its eight bits and EN_UTMISUSPEND stays clear: on the S8+
	 * the controller's endpoint commands went unanswered for over 5 ms after a host's reset (14 December 2026), as they
	 * do while the UTMI clock is stopped.
	 */
	clk = (clk & ~PC_SSC_REFCLKSEL_MASK) | ((0x108u << 23) & PC_SSC_REFCLKSEL_MASK);
	clk |= PC_SSC_EN;
	clk &= ~PC_SSC_RANGE_MASK;
	wr(r0, PHYPIPE, rd(r0, PHYPIPE) | PP_PHY_CLOCK_SEL);
	wr(r0, PHYREG0, reg0);
	wr(r0, PHYCLKRST, clk);
	delay(10);
	clk &= ~PC_PORTRESET;
	wr(r0, PHYCLKRST, clk);
	say("usb: exynos8895: 2e: PHYCLKRST %08x (wrote %08x), PHYPIPE %08x, PHYPARAM0 %08x\n", rd(r0, PHYCLKRST), clk,
	    rd(r0, PHYPIPE), rd(r0, PHYPARAM0));

	/* f: power: both PHYs up, then port 1 down again and its 2.0 side suspended (exynos_cal_ss_power_down(, 1), port 0) */
	uint32_t t0 = rd(r0, PHYTEST) & ~(PT_POWERDOWN_HSP | PT_POWERDOWN_SSP);
	wr(r0, PHYTEST, t0);
	uint32_t t1 = rd(r1, PHYTEST) & ~(PT_POWERDOWN_HSP | PT_POWERDOWN_SSP);
	wr(r1, PHYTEST, t1);
	delay(1000);
	wr(r1, PHYTEST, t1 | PT_POWERDOWN_SSP | PT_POWERDOWN_HSP);
	wr(r1, PHYUTMI, rd(r1, PHYUTMI) | PU_FORCESLEEP | PU_FORCESUSPEND);
	delay(500);
	say("usb: exynos8895: 2f: PHYTEST %08x, port 1 PHYTEST %08x PHYUTMI %08x\n", rd(r0, PHYTEST), rd(r1, PHYTEST), rd(r1, PHYUTMI));

	/* g: UTMI: out of sleep and suspend, no pull-downs; VBUS not from the pad (is_not_vbus_pad): forced valid; no OTG */
	change(say, "g", "LINKSYSTEM", r0, LINKSYSTEM, LS_FORCE_BVALID | LS_FORCE_VBUSVALID, 0);
	change(say, "g", "PHYUTMI", r0, PHYUTMI, PU_VBUSVLDEXTSEL | PU_VBUSVLDEXT | PU_OTGDISABLE,
	    PU_FORCESLEEP | PU_FORCESUSPEND | PU_DMPULLDOWN | PU_DPPULLDOWN | PU_DRVVBUS);

	/* h: over-current from the link, not the pins (use_io_for_ovc false); the U3 port enabled */
	change(say, "h", "LINKPORT", r0, LINKPORT, LP_OVCR_U3_SEL | LP_OVCR_U2_SEL, LP_U3_PORT_DISABLE);
	say_usbcon(say, "after");
	return 0;
}

static void
exynos8895_phy_state(char *out, unsigned size)
{
	if (!mapped || r0 == 0) {
		snprintf(out, size, "(not mapped)");
		return;
	}
	uint32_t utmi = rd(r0, PHYUTMI), test = rd(r0, PHYTEST);

	snprintf(out, size, "PHYUTMI %08x (VBUSVLDEXT %u), PHYTEST %08x (HSP down %u), LINKSYSTEM %08x", utmi,
	    (utmi & PU_VBUSVLDEXT) ? 1 : 0, test, (test & PT_POWERDOWN_HSP) ? 1 : 0, rd(r0, LINKSYSTEM));
}

/* both PHYs powered down and isolated again (samsung_exynos_cal_usb3phy_disable, phy_power_off) */
static void
exynos8895_phy_off(void)
{
	if (!mapped || r0 == 0) {
		return;
	}
	wr(r0, PHYTEST, rd(r0, PHYTEST) | PT_POWERDOWN_HSP | PT_POWERDOWN_SSP);
	wr(pmu, PMU_USB_PHY, rd(pmu, PMU_USB_PHY) & ~PMU_ENABLE);
}

static const struct hakios_usb_glue exynos8895_glue = {
	.name = "exynos8895",
	.dwc3_pa = DWC3_PA,
	.dwc3_size = DWC3_SIZE,
	.look = exynos8895_look,
	.phy_on = exynos8895_phy_on,
	.phy_state = exynos8895_phy_state,
	.phy_off = exynos8895_phy_off,
};

const struct hakios_usb_glue *
hakios_usb_glue_exynos8895(void)
{
	return &exynos8895_glue;
}

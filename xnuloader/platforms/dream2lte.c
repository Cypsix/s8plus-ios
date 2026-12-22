/*
 * Samsung Galaxy S8+ (SM-G955F, dream2lte), Exynos 8895: the S8's SoC, board and memory map under its own name.
 *
 * Compared with Samsung's BSP (acroreiser/android_kernel_samsung_universal8895@0288020e9751,
 * exynos8895-dream2lte_common.dtsi and exynos8895-dream2lte_eur_open_10.dts against the dreamlte ones):
 *   - the same three memory banks (0x80000000 + 0x3C800000, 0xC0000000 + 0x40000000, 0x880000000 + 0x80000000) and the
 *     same reserved memory (both include exynos8895-rmem.dtsi); the S8+ adds memory@900000000 with size 0, a bank the
 *     boot loader fills only on the 6 GB models, which this platform does not use;
 *   - the same GIC, PMU, watchdog, ALIVE pins and keys (gpio_keys: gpa0-3, gpa0-4, gpa0-6, gpa2-4);
 *   - the same panel size, 1440 x 2960 (s6e3ha6_dream2 against s6e3ha6_dream1), its buffer left at 0xCC000000;
 *   - what differs and is not the loader's: the touch controller (an STM FTS8CD56 at 0x49 on hsi2c_23, where the
 *     S8 has a Samsung S6SY761 at 0x48: drivers/input/touch/hakios.stm_fts.c), the battery (3500 mAh against 3000:
 *     hakios.max77705.c's battery_boards), the motor and the cameras.
 * So only the name differs here, and with it what the drivers that look at /arm-io's device_type do. The framebuffer
 * cannot tell it from the S9 or the S8: the image says which it is (loader_platform=dream2lte, devices/dream2lte/mkimage.sh).
 * The banks and reserved memory checked against a G955F's own device tree (/sys/firmware/fdt from TWRP, "SM-G955F rev05",
 * hw_rev 0x0a, 14 December 2026): the same as above. Not yet run on an S8+.
 */
static const struct platform platform_dream2lte = {
	.name = "dream2lte", .io_base = 0x10000000, .io_size = 0x10000000,
	.gic_dist = 0x10201000, .gic_cpu = 0x10202000, .uart = 0,
	/* the same cluster numbering as the S8's: the A53s (0x100..0x103) boot, the M2s are 0x000..0x003 */
	.cores = 8, .core_mpidr = (const uint32_t[]){ 0x100, 0x101, 0x102, 0x103, 0x000, 0x001, 0x002, 0x003 },
	.small_cores = 0x0f,
	.timer_hz = 26000000,
	.fb_base = 0xCC000000,
	/* ALIVE pinctrl@164B0000 GPA0 DAT (+0x24), bit 4: KEY_VOLUMEDOWN (gpa0-4, as on the S8) */
	.vol_down_reg = 0x164B0000 + 0x020 + 0x04, .vol_down_bit = 4,
	.log_other_cpu = 1,
	.recovery_pmu = 0x16480000,
	.pmu_swreset = 0x400,
	.data_part = "USERDATA",
	.exynos_wdt = 0x10060000,
	.affinity_unreliable = 1,
	.payload_home = 0xD2000000,
	.keep_out = {
		{ 0xF4C00000, 0x0B400000, "CP: modem_if, cp_ram_logging, gnss_if" },
		{ 0xEA800000, 0x00400000, "ABOX: abox_rmem" },
	},
	.extra_ram = exynos8895_extra_ram,     /* platforms/dreamlte.c: the same reserved memory */
	.sibling_of = &platform_starlte,
};

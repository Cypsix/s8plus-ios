/*
 * The Samsung Exynos 8895 (S5E8895): its blocks, each number with the source named in soc.conf. Compile-tested at most; never booted.
 * Only numbers the sources give; a driver whose numbers are not all here is not built for this SoC (tools/soc-check.py).
 *
 * L  linux@05441d697f7f arch/arm64/boot/dts/exynos/exynos8895.dtsi
 * B  acroreiser/android_kernel_samsung_universal8895@0288020e9751 arch/arm64/boot/dts/exynos/exynos8895.dtsi
 * D  same tree, drivers/video/fbdev/exynos/dpu/regs-decon.h
 */
#ifndef _SYS_HAKIOS_EXYNOS8895_SOC_H_
#define _SYS_HAKIOS_EXYNOS8895_SOC_H_

/* The SoC */
#define EXYNOS_SOC_BASE_PA                    0x10000000UL   /* L */
#define EXYNOS_CHIPID_PA                      0x10000000UL   /* L */
#define EXYNOS_PRODUCT_ID                     0xE8895000u    /* L: exynos-chipid.c */
#define EXYNOS_PMU_PA                         0x16480000UL   /* L */

/* Interrupts, timer, watchdog */
#define EXYNOS_GIC_DIST_PA                    0x10201000UL   /* L: GIC-400 */
#define EXYNOS_GIC_CPU_PA                     0x10202000UL   /* L */
#define EXYNOS_MCT_PA                         0x10040000UL   /* L */
#define EXYNOS_WDT_CL0_PA                     0x10060000UL   /* B */

/* Thermal */
#define EXYNOS_TMU_8895_PA                    0x10080000UL   /* B / Note8: 6-sensor TMU */

/* The power processor */
#define EXYNOS_APM_MBOX_PA                    0x16440000UL   /* B */
#define EXYNOS_APM_SRAM_PA                    0x16500000UL   /* B */
#define EXYNOS_ACPM_SRAM_SIZE                 0xB400         /* B */
#define EXYNOS_ACPM_SRAM_FIRST                0              /* guess: nothing known to fault */
#define EXYNOS_ACPM_INITDATA                  0x2850         /* B */
#define EXYNOS_ACPM_FVMAP_OFFSET              0              /* B: no fvmap_offset in DT */
#define EXYNOS_ACPM_NO_BUILD_INFO             1              /* B: no build_info at +0x6C in 8895 framework.h */
#define EXYNOS_DVFS_CPUCL0_IS_BIG             1              /* B: cpucl0=M2 (2), cpucl1=A53 (3) */

/* UFS */
#define EXYNOS_UFS_HCI_PA                     0x11120000UL   /* B */
#define EXYNOS_UFS_VS_PA                      0x11121100UL   /* B */
#define EXYNOS_UFS_UNIPRO_PA                  0x11110000UL   /* B */
#define EXYNOS_UFS_PMA_PA                     0x11124000UL   /* B */
#define EXYNOS_UFS_PMU_PHY_PA                 0x16480724UL   /* B */
#define EXYNOS_UFS_SYSREG_COH_PA              0x11020700UL   /* B */
#define EXYNOS_UFS_EXY_SYSREG_COH_BITS        0x300u         /* B */

/* USB */
#define EXYNOS_USB_DWC3_PA                    0x10C00000UL   /* B */

/* Display */
#define EXYNOS_DECON_PA                       0x12860000UL   /* B */
#define EXYNOS_DPP_PA                         0x128B0000UL   /* B */
#define EXYNOS_DPU_DMA_PA                     0x12850000UL   /* B */
#define EXYNOS_DSIM0_PA                       0x12870000UL   /* B */

/* GPU */
#define EXYNOS_MALI_PA                        0x13900000UL   /* B */
#define EXYNOS_CMU_G3D_PA                     0x14AA0000UL   /* Note8: CMU_G3D */
#define EXYNOS_MALI_DTZPC_G3D                 0u             /* Note8: no DTZPC SMC */
#define EXYNOS_PMU_G3D_CONF                   0x40E0         /* B / Note8: pd-g3d@164840e0 */
#define EXYNOS_PMU_G3D_STAT                   0x40E4         /* B / Note8: pd-g3d status */
#define EXYNOS_MALI_G71                       0x60A0u        /* Note8: Mali-G71 MP20 (0x60a00001) */

/* Video */
#define EXYNOS_MFC_PA                         0x13CE0000UL   /* B */

/* ALIVE GPIO (pinctrl_alive) and keys */
#define EXYNOS_GPIO_ALIVE_PA                  0x164B0000UL   /* B */
#define EXYNOS_KEYS_BANK_GPA0                 0x020          /* B */
#define EXYNOS_KEYS_BANK_GPA2                 0x060          /* B */

/* Touch: S6SY761 on hsi2c_23 (USI09, already ungated & muxed by shim/dreamlte) */
#define EXYNOS_TOUCH_HSI2C_PA                 0x108E0000UL   /* B */

/*
 * ABOX, the audio block (drivers/audio/abox/hakios.exynos_abox.c, abox=N; the Galaxy S8 and S8+'s speaker path). The
 * driver sets the 8895's block addresses and the offsets that differ from the 9810's at run time (its is_8895 branch);
 * these are the names it compiles against, with the 8895's values. B: Samsung's 8895 kernel (acroreiser/
 * android_kernel_samsung_universal8895@0288020e9751): exynos8895.dtsi (abox@13E50000: sfr, sysreg 13E20000, sram
 * 13F00000; abox_gic@13EF0000; sysmmu_aud0@13E30000; pinctrl@13E60000), drivers/soc/samsung/cal-if/exynos8895/
 * cmucal-sfr.c (SFR_BLOCK(ABOX, 0x13e00000)), cmucal-node.c (PLL_AUD: PLL_1061X, 1179648000 = M 45 P 1 S 0 K 24319,
 * lock times 150 and 1500), pmucal_local_exynos8895.h (abox_on: ABOX_CONFIGURATION 0x4000, ABOX_STATUS 0x4004),
 * sound/soc/samsung/abox/abox.c (GPIO_MODE_ABOX_SYS_PWR_REG 0x1308, PAD_RETENTION_ABOX_OPTION 0x3048, ABOX_CA7_*
 * 0x2520/0x2524/0x2528, ENABLE_CPU bit 15; standby in ABOX_CA7_STATUS bits 28-29). Read for facts, nothing copied.
 */
#define EXYNOS_CMU_AUD_PA                     0x13E00000UL   /* B: CMU_ABOX */
#define EXYNOS_GPIO_AUD_PA                    0x13E60000UL   /* B: pinctrl@13E60000 (GPIO_ABOX) */
#define EXYNOS_ABOX_SYSREG_PA                 0x13E20000UL   /* B */
#define EXYNOS_ABOX_SFR_PA                    0x13E50000UL   /* B */
#define EXYNOS_ABOX_GICD_PA                   0x13EF1000UL   /* B */
#define EXYNOS_ABOX_SRAM_PA                   0x13F00000UL   /* B */
#define EXYNOS_ABOX_SYSMMU_PA                 0x13E30000UL   /* B */
#define EXYNOS_ABOX_ABOX_DTZPC_ARG            0x13E20204u    /* the 9810's SMC is not made on the 8895 (is_8895) */
#define EXYNOS_ABOX_PMU_AUD_CONFIGURATION     0x4000         /* B: ABOX_CONFIGURATION */
#define EXYNOS_ABOX_PMU_AUD_STATUS            0x4004         /* B: ABOX_STATUS */
#define EXYNOS_ABOX_PMU_GPIO_MODE_ABOX        0x1308         /* B */
#define EXYNOS_ABOX_PMU_PAD_RETENTION_ABOX    0x3048         /* B */
#define EXYNOS_ABOX_PMU_ABOX_CPU_CONFIG       0x2520         /* B: ABOX_CA7_CONFIGURATION */
#define EXYNOS_ABOX_PMU_ABOX_CPU_STATUS       0x2524         /* B: ABOX_CA7_STATUS */
#define EXYNOS_ABOX_PMU_ABOX_CPU_OPTION       0x2528         /* B: ABOX_CA7_OPTION */
#define EXYNOS_ABOX_PMU_ABOX_CPU_ENABLE       (1u << 15)     /* B: ABOX_CA7_OPTION_ENABLE_CPU_MASK */
#define EXYNOS_ABOX_PMU_ABOX_CPU_STANDBY      0x2524         /* B: the standby bits are ABOX_CA7_STATUS's own */
#define EXYNOS_ABOX_CMU_PLL_LOCKTIME          0x0000         /* B */
#define EXYNOS_ABOX_CMU_PLL_CON0              0x0120         /* B */
#define EXYNOS_ABOX_CMU_PLL_CON3              0x012C         /* B */
#define EXYNOS_ABOX_CMU_DIV_AUDIF             0x1800         /* B */
#define EXYNOS_ABOX_CMU_DIV_BUS               0x1804         /* B */
#define EXYNOS_ABOX_CMU_DIV_BUSP              0x1808         /* B */
#define EXYNOS_ABOX_CMU_DIV_PLL               0x1820         /* B */
#define EXYNOS_ABOX_CMU_DIV_UAIF0             0x1828         /* B */
#define EXYNOS_ABOX_CMU_DIV_UAIF1             0x182C         /* B */
#define EXYNOS_ABOX_CMU_MUX_CPU               0x1000         /* B */
#define EXYNOS_ABOX_CMU_MUX_UAIF0             0x1004         /* B */
#define EXYNOS_ABOX_CMU_MUX_UAIF1             0x1008         /* B */
#define EXYNOS_ABOX_CMU_QCH_BCLK0             0x3000         /* (the 9810's name; the 8895's DMYQCH_CON_ABOX_TOP_QCH) */
#define EXYNOS_ABOX_CMU_DIV_BUSY              (1u << 16)
#define EXYNOS_ABOX_GPIO_GPB0                 0x0000
#define EXYNOS_ABOX_PLL_AUD_LOCK              1500u          /* B: PLL_1061X's lock time with K (the 9810's PLL_1031X: 500) */

#endif /* _SYS_HAKIOS_EXYNOS8895_SOC_H_ */

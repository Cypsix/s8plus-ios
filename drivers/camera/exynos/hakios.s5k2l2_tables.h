/* The Galaxy S8+ build has no rear S5K2L2 (behind the 73C3 companion): these tables are empty, and the rear
 * paths that use them are never taken there (hakios.exynos_camera_8895.c runs the front camera only). */
#ifndef HAKIOS_S5K2L2_TABLES_H
#define HAKIOS_S5K2L2_TABLES_H
struct s5k2l2_reg { uint16_t addr; uint16_t val; uint8_t size; };
static const struct s5k2l2_reg s5k2l2_global[] = { { 0, 1, 0 } };
static const struct s5k2l2_reg s5k2l2_2016x1512[] = { { 0, 1, 0 } };
#endif

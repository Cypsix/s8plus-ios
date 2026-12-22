/* Placeholder. The rear S5K2L2's register tables (Samsung's fimc-is-cis-2l2-setB.h) are not in this repository; the rear
 * camera does not work on the S8+ yet. */
#ifndef HAKIOS_S5K2L2_SETB_H
#define HAKIOS_S5K2L2_SETB_H
#define S8P2L2_BURST_ADDR 0x10001u
#define S8P2L2_BURST_DATA 0x10002u
#define S8P2L2_DELAY      0x10003u
struct s8p2l2_reg { uint32_t addr; uint16_t val; uint8_t size; };
static const struct s8p2l2_reg s8p2l2_global[] = { { S8P2L2_DELAY, 1, 0 } };
static const struct s8p2l2_reg s8p2l2_2016x1512[] = { { S8P2L2_DELAY, 1, 0 } };
#endif

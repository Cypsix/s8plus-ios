/* The Galaxy S8+ has no telephoto S5K3M3: empty tables; the Note8's rear paths that use them are never taken there. */
#ifndef HAKIOS_S5K3M3_TABLES_H
#define HAKIOS_S5K3M3_TABLES_H
struct s5k3m3_op { uint16_t reg; uint16_t val; uint8_t size; };
static const struct s5k3m3_op s5k3m3_global[] = { { 0, 1, 0 } };
static const struct s5k3m3_op s5k3m3_2016x1512[] = { { 0, 1, 0 } };
#endif

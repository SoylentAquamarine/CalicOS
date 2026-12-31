// The few things the cartridge code needs from the hardware.
// main.c does them on a Raspberry Pi Pico; test/sim.c does them with pretend cartridges.
#ifndef HAL_H
#define HAL_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

enum { BOARD_2600 = 0, BOARD_C64 = 1, BOARD_VIC20 = 2, BOARD_ATARI8 = 3 };

void hal_lines(uint32_t v);     // set all 24 output lines at once (U1, U2, U3)
uint8_t hal_data(void);         // read the cartridge's data lines
void hal_drive(int v);          // 0-255: put a byte on the data lines; -1: let go
bool hal_sense(int n);          // the slot's two "what am I" lines
void hal_wait_ns(uint32_t ns);
#endif

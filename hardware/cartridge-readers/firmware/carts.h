#ifndef CARTS_H
#define CARTS_H
#include "hal.h"
#define OUT_MAX (132 * 1024)
#define MAX_FILES 5
typedef struct { char name[12]; uint32_t start, size; } cart_file;   // name: 8+3, padded with spaces
typedef struct {
  int nfiles;               // 0 = no cartridge found
  cart_file file[MAX_FILES];
  char kind[80], note[200];
  uint32_t rom_bytes, unsteady;   // unsteady: bytes that read differently the second time
} cart_result;
extern uint8_t cart_out[OUT_MAX];
int cart_forced_types(int board);              // how many settings the button steps through
void cart_read(int board, int force, cart_result *r);   // force 0 = work it out
#endif

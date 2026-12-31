#ifndef DISK_H
#define DISK_H
#include "carts.h"
#define DISK_BLOCK 512
uint32_t disk_blocks(void);
void disk_make(int board, const cart_result *r, const char *trouble);
void disk_block(uint32_t lba, uint8_t *b);   // fills one 512-byte block
#endif

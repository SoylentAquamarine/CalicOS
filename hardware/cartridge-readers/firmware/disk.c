// A read-only USB stick, made up on the spot: one FAT32 partition with the cartridge's files.
// It claims 33 MB only because FAT32 needs that many clusters; CalicOS reads FAT32 alone.
#include <string.h>
#include <stdio.h>
#include "disk.h"
enum { PART = 64, RESERVED = 32, CLUSTERS = 66000, FAT = ((CLUSTERS + 2) * 4 + 511) / 512, DATA = RESERVED + 2 * FAT, TOTAL = DATA + CLUSTERS };
static struct { char name[12]; const uint8_t *data; uint32_t size, first, n; } f[MAX_FILES + 1];
static int nf;
static char info[1400];

static void w16(uint8_t *p, uint32_t v) { p[0] = v; p[1] = v >> 8; }
static void w32(uint8_t *p, uint32_t v) { w16(p, v); w16(p + 2, v >> 16); }
static uint32_t crc32(const uint8_t *p, uint32_t n) {
  uint32_t c = ~0u; while (n--) { c ^= *p++; for (int i = 0; i < 8; i++) c = c >> 1 ^ (0xEDB88320u & -(c & 1)); } return ~c;
}
uint32_t disk_blocks(void) { return PART + TOTAL; }

void disk_make(int board, const cart_result *r, const char *trouble) {
  static const char *const names[] = {"Atari 2600", "Commodore 64 and 128", "Commodore VIC-20", "Atari 400/800/XL/XE"};
  int k = 0; nf = 0;
#define SAY(...) k += snprintf(info + k, k < (int)sizeof info ? sizeof info - k : 0, __VA_ARGS__)
  SAY("CalicOS cartridge reader, %s\r\nEXPERIMENTAL. Check every file before you rely on it.\r\n\r\n", names[board]);
  if (trouble) SAY("%s\r\n", trouble);
  else if (!r->nfiles) SAY("No cartridge could be read.\r\n%s%sUnplug the USB cable, push the cartridge all the way in with its label\r\ntoward the front of the box, and plug the cable back in.\r\n", r->note, r->note[0] ? "\r\n" : "");
  else {
    SAY("Kind: %s\r\nSize: %u bytes\r\n", r->kind, (unsigned)r->rom_bytes);
    if (r->unsteady) SAY("WARNING: %u bytes read differently the second time. Clean the contacts and try again.\r\n", (unsigned)r->unsteady);
    else SAY("Read twice; both times gave the same bytes.\r\n");
    if (r->note[0]) SAY("%s\r\n", r->note);
    SAY("\r\n");
    for (int i = 0; i < r->nfiles; i++) {
      const cart_file *c = &r->file[i];
      memcpy(f[nf].name, c->name, 12); f[nf].data = cart_out + c->start; f[nf].size = c->size; nf++;
      int l = 8; while (l > 1 && c->name[l - 1] == ' ') l--;
      SAY("%.*s.%.3s  %u bytes  CRC-32 %08X\r\n", l, c->name, c->name + 8, (unsigned)c->size, (unsigned)crc32(cart_out + c->start, c->size));
    }
    if (cart_forced_types(board) > 1) SAY("\r\nWrong kind? Press the button to try the next one. After the last it\r\ngoes back to working it out by itself.\r\n");
  }
  SAY("\r\nAlways unplug the USB cable before you put in or take out a cartridge.\r\n");
  if (k > (int)sizeof info - 1) k = sizeof info - 1;
  memcpy(f[nf].name, "INFO    TXT", 12); f[nf].data = (uint8_t *)info; f[nf].size = k; nf++;
  uint32_t c = 3; for (int i = 0; i < nf; i++) { f[i].first = c; f[i].n = (f[i].size + 511) / 512; c += f[i].n; }
}

static uint32_t entry(uint32_t c) {
  if (c == 0) return 0x0FFFFFF8; if (c <= 2) return 0x0FFFFFFF;
  for (int i = 0; i < nf; i++) if (c >= f[i].first && c < f[i].first + f[i].n) return c + 1 == f[i].first + f[i].n ? 0x0FFFFFFF : c + 1;
  return 0;
}
void disk_block(uint32_t lba, uint8_t *b) {
  memset(b, 0, 512);
  if (lba == 0) {
    uint8_t *p = b + 446; w32(b + 440, 0xCA11C05); p[4] = 0x0C; p[1] = p[5] = 0xFE; p[2] = p[3] = p[6] = p[7] = 0xFF;
    w32(p + 8, PART); w32(p + 12, TOTAL); b[510] = 0x55; b[511] = 0xAA; return;
  }
  if (lba < PART) return;
  lba -= PART;
  if (lba == 0 || lba == 6) {
    memcpy(b, "\xEB\x58\x90" "MSDOS5.0", 11); w16(b + 11, 512); b[13] = 1; w16(b + 14, RESERVED); b[16] = 2; b[21] = 0xF8;
    w16(b + 24, 63); w16(b + 26, 255); w32(b + 28, PART); w32(b + 32, TOTAL); w32(b + 36, FAT); w32(b + 44, 2); w16(b + 48, 1); w16(b + 50, 6);
    b[64] = 0x80; b[66] = 0x29; w32(b + 67, 0xCA11C05); memcpy(b + 71, "CARTRIDGE  FAT32   ", 19); b[510] = 0x55; b[511] = 0xAA;
  } else if (lba == 1 || lba == 7) {
    w32(b, 0x41615252); w32(b + 484, 0x61417272); w32(b + 488, ~0u); w32(b + 492, ~0u); w32(b + 508, 0xAA550000);
  } else if (lba >= RESERVED && lba < DATA) {
    uint32_t c = (lba - RESERVED) % FAT * 128; for (int i = 0; i < 128; i++, c++) w32(b + i * 4, entry(c));
  } else if (lba == DATA) {
    memcpy(b, "CARTRIDGE  ", 11); b[11] = 8;
    for (int i = 0; i < nf; i++) {
      uint8_t *e = b + 32 * (i + 1); memcpy(e, f[i].name, 11); e[11] = 0x21;
      w16(e + 14, 0); w16(e + 16, 0x5D9E); w16(e + 18, 0x5D9E); w16(e + 24, 0x5D9E);   // 30 December 2026
      w16(e + 20, f[i].first >> 16); w16(e + 26, f[i].first); w32(e + 28, f[i].size);
    }
  } else if (lba > DATA) {
    uint32_t c = lba - DATA + 2;
    for (int i = 0; i < nf; i++) if (c >= f[i].first && c < f[i].first + f[i].n) {
      uint32_t o = (c - f[i].first) * 512, n = f[i].size - o; memcpy(b, f[i].data + o, n > 512 ? 512 : n);
    }
  }
}

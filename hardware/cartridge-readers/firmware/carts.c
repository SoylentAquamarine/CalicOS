// Works out what kind of cartridge is in the slot and reads it.
// Original code for CalicOS. Facts about the cartridges came from the pinouts and
// format notes listed in the README. EXPERIMENTAL.
#include <string.h>
#include <stdio.h>
#include "carts.h"

uint8_t cart_out[OUT_MAX];
static uint32_t pos, bad;
static bool checking, full;
#define SETTLE 1000     // ns. The slowest old ROMs need about 450.

static void put(uint8_t b) {
  if (pos >= OUT_MAX) { full = true; return; }
  if (checking) bad += cart_out[pos] != b; else cart_out[pos] = b;
  pos++;
}
static void put_be(uint32_t v, int n) { while (n--) put(v >> (8 * n)); }
static void put_str(const char *s, int n) { while (n--) put(*s ? *s++ : 0); }
static void add_file(cart_result *r, const char *name, uint32_t start) {
  if (checking) return;
  cart_file *f = &r->file[r->nfiles++];
  memcpy(f->name, name, 11); f->name[11] = 0; f->start = start; f->size = pos - start;
}
static uint32_t mix(uint32_t h, uint8_t b) { return (h ^ b) * 16777619u; }

// ------------------------------------------------------------- Atari 2600
// Lines 0-12 are A0-A12. A12 high is the only "chip select".
static uint8_t a26(uint32_t a) { hal_lines(a & 0x1FFF); hal_wait_ns(SETTLE); return hal_data(); }
static void a26_touch(uint32_t h) { a26(0x1000 | h); hal_lines(0); hal_wait_ns(SETTLE); }
static uint32_t a26_sum(uint32_t from, uint32_t to) {   // stays off the bank switches at the top
  uint32_t h = 2166136261u;
  for (uint32_t a = from; a < to; a++) if (a >= 0x100 && a < 0xFE0) h = mix(h, a26(0x1000 | a));
  return h;
}
static uint32_t a26_with(uint32_t h, uint32_t from, uint32_t to) { a26_touch(h); return a26_sum(from, to); }
static void a26_3f(int bank) {                          // Tigervision: write to $3F, ROM off (A12 low)
  hal_lines(0x0100); hal_drive(bank); hal_wait_ns(SETTLE);
  hal_lines(0x003F); hal_wait_ns(SETTLE); hal_lines(0x0100); hal_wait_ns(SETTLE); hal_drive(-1);
}
enum { T_AUTO, T_2K, T_4K, T_F8, T_F6, T_F4, T_FA, T_E0, T_3F, T_COUNT, T_E7, T_DIRTY };

static int a26_guess(void) {
  uint32_t x = a26_with(0xFF8, 0, 0xFE0);
  for (int i = 0; i < 3; i++) if (a26_with(0xFF8, 0, 0xFE0) != x) return T_DIRTY;
  // slices picked at $FE0-$FE7: only Parker Brothers cartridges (and M-Network's) do this
  x = a26_with(0xFE0, 0, 0x400);
  uint32_t y = a26_with(0xFE0, 0x400, 0x800); bool one = false, two = false;
  for (int i = 1; i < 7; i++) { one = one || a26_with(0xFE0 + i, 0, 0x400) != x; two = two || a26_with(0xFE0 + i, 0x400, 0x800) != y; }
  if (one && two) return T_E7;
  if (one) return T_E0;
  a26_3f(0); x = a26_sum(0, 0x800);
  for (int i = 1; i < 4; i++) { a26_3f(i); if (a26_sum(0, 0x800) != x) return T_3F; }
  bool on[12] = {0};
  for (int i = 4; i < 12; i++) { x = a26_with(0xFF8, 0, 0xFE0); on[i] = a26_with(0xFF0 + i, 0, 0xFE0) != x; }
  if (on[4] || on[5] || on[11]) return T_F4;
  if (on[6] || on[7]) return T_F6;
  if (on[10]) return T_FA;
  if (on[9]) return T_F8;
  for (uint32_t a = 0; a < 0x800; a++) if (a26(0x1000 | a) != a26(0x1800 | a)) return T_4K;
  return T_2K;
}
static void a26_bank(uint32_t h) {
  a26_touch(h);
  for (uint32_t a = 0; a < 0x1000; a++) {
    put(a26(0x1000 | a));
    if (a >= 0xFF4 && a <= 0xFFB) a26_touch(h);         // that read switched banks: switch back
  }
}
static bool blank(uint32_t from, uint32_t n) { while (n--) if (cart_out[from++] != 0xFF) return false; return true; }

static void read_2600(int force, cart_result *r) {
  static int t; static int banks3f;
  static const char *const names[] = {"", "2K, no bank switching", "4K, no bank switching", "8K, Atari F8 bank switching",
    "16K, Atari F6 bank switching", "32K, Atari F4 bank switching", "12K, CBS FA bank switching",
    "8K, Parker Brothers E0 bank switching", "Tigervision 3F bank switching"};
  if (!checking) t = force ? force : a26_guess();
  uint32_t s = pos; int n = 1, first = 0xFF8;
  if (t == T_E7) { snprintf(r->note, sizeof r->note, "This looks like an M-Network 16K cartridge (E7), which this version can't read yet."); return; }
  if (t == T_DIRTY) { snprintf(r->note, sizeof r->note, "The bytes change from one reading to the next. Clean the cartridge's contacts."); return; }
  switch (t) {
    case T_2K: for (uint32_t a = 0; a < 0x800; a++) put(a26(0x1000 | a)); break;
    case T_4K: for (uint32_t a = 0; a < 0x1000; a++) put(a26(0x1000 | a)); break;
    case T_F8: n = 2; break;
    case T_F6: n = 4; first = 0xFF6; break;
    case T_F4: n = 8; first = 0xFF4; break;
    case T_FA: n = 3; break;
    case T_E0:
      for (int b = 0; b < 7; b++) { a26_touch(0xFE0 + b); for (uint32_t a = 0; a < 0x400; a++) put(a26(0x1000 | a)); }
      for (uint32_t a = 0; a < 0x400; a++) put(a26(0x1C00 | a));
      break;
    case T_3F:
      if (!checking) {
        a26_3f(0); uint32_t x = a26_sum(0, 0x800);
        for (banks3f = 4; banks3f < 64; banks3f *= 2) { a26_3f(banks3f); if (a26_sum(0, 0x800) == x) break; }
      }
      for (int b = 0; b < banks3f; b++) { a26_3f(b); for (uint32_t a = 0; a < 0x800; a++) put(a26(0x1000 | a)); }
      break;
  }
  if (n > 1) for (int b = 0; b < n; b++) a26_bank(first + b);
  hal_lines(0);
  if (checking) return;
  if (!force && blank(s, pos - s)) return;
  snprintf(r->kind, sizeof r->kind, "%s", names[t]);
  if (n > 1 && t != T_FA) {                             // extra RAM hides the same 256 bytes of every bank
    bool ram = true;
    for (int b = 0; b < n; b++) ram = ram && blank(s + b * 0x1000, 0x100);
    if (ram) snprintf(r->note, sizeof r->note, "The first 256 bytes of every bank are blank, so it probably has Atari's extra RAM (SC).");
  }
  if (t == T_FA) snprintf(r->note, sizeof r->note, "The first 512 bytes of every bank belong to the cartridge's RAM.");
  r->rom_bytes = pos - s; add_file(r, "GAME    A26", s);
}

// ------------------------------------------------- Commodore 64 and 128
enum { C_ROML = 1 << 16, C_ROMH = 1 << 17, C_IO1 = 1 << 18, C_IO2 = 1 << 19, C_RW = 1 << 20, C_PHI2 = 1 << 21, C_RESET = 1 << 22, C_BA = 1 << 23 };
#define C_IDLE 0xFF0000u
static uint8_t c64(uint32_t sel, uint32_t a) { hal_lines((C_IDLE & ~sel) | a); hal_wait_ns(SETTLE); return hal_data(); }
static void c64_io1(uint8_t v) {
  uint32_t w = (C_IDLE & ~C_RW) | 0xDE00;
  hal_lines(C_IDLE | 0xDE00); hal_wait_ns(SETTLE); hal_lines(w); hal_drive(v); hal_wait_ns(SETTLE);
  hal_lines(w & ~C_IO1); hal_wait_ns(SETTLE); hal_lines(w); hal_wait_ns(SETTLE); hal_drive(-1); hal_lines(C_IDLE | 0xDE00); hal_wait_ns(SETTLE);
}
static void c64_reset(void) { hal_lines(C_IDLE & ~C_RESET); hal_wait_ns(5000000); hal_lines(C_IDLE); hal_wait_ns(5000000); }
static uint32_t c64_sum(uint32_t sel, uint32_t a, uint32_t n, bool *empty) {
  uint32_t h = 2166136261u; *empty = true;
  while (n--) { uint8_t b = c64(sel, a++); h = mix(h, b); if (b != 0xFF) *empty = false; }
  return h;
}
static void crt_head(int type, int ex, int gm) {
  put_str("C64 CARTRIDGE   ", 16); put_be(0x40, 4); put_be(0x0100, 2); put_be(type, 2); put(ex); put(gm); put_be(0, 4); put_be(0, 2);
  put_str("CARTRIDGE", 32);
}
static void crt_chip(int bank, uint32_t sel, uint32_t addr, uint32_t size) {
  put_str("CHIP", 4); put_be(0x10 + size, 4); put_be(0, 2); put_be(bank, 2); put_be(addr, 2); put_be(size, 2);
  for (uint32_t i = 0; i < size; i++) put(c64(size == 0x4000 && i >= 0x2000 ? C_ROMH : sel, addr + i));
}
static void read_c64(cart_result *r) {
  static int banks, type, ex, gm; static bool lo, hi;
  bool e; uint32_t s = pos;
  c64_reset();
  if (!checking) {
    ex = hal_sense(0); gm = hal_sense(1); banks = 1; type = 0;
    if (!ex) {
      c64_io1(0); uint32_t x = c64_sum(C_ROML, 0x8000, 0x2000, &e);
      c64_io1(1); bool off; uint32_t y = c64_sum(C_ROML, 0x8000, 0x2000, &off);
      if (!e && !off && x != y) {
        for (banks = 2; banks < 64; banks *= 2) { c64_io1(banks); if (c64_sum(C_ROML, 0x8000, 0x2000, &e) == x) break; }
        c64_io1(0x80); type = hal_sense(0) ? 19 : 5; c64_io1(0);
      }
      c64_reset();
    } else {
      c64_sum(C_ROML, 0x8000, gm ? 0x4000 : 0x2000, &e); lo = !e;
      c64_sum(C_ROMH, gm ? 0xC000 : 0xE000, gm ? 0x4000 : 0x2000, &e); hi = !e;
    }
  }
  if (!ex) {
    if (banks > 16) {
      if (!checking) snprintf(r->note, sizeof r->note, "This cartridge holds %dK. This version can read up to 128K, so nothing was saved.", banks * 8);
      return;
    }
    crt_head(type, 0, gm);
    if (banks > 1) for (int b = 0; b < banks; b++) { c64_io1(b); crt_chip(b, C_ROML, 0x8000, 0x2000); }
    else crt_chip(0, C_ROML, 0x8000, gm ? 0x2000 : 0x4000);
    if (banks > 1) c64_io1(0);
    if (checking) return;
    r->rom_bytes = banks > 1 ? banks * 0x2000 : gm ? 0x2000 : 0x4000;
    if (blank(s + 0x50, r->rom_bytes)) { r->rom_bytes = 0; return; }
    if (banks > 1) snprintf(r->kind, sizeof r->kind, "Commodore 64, %dK, %s bank switching", banks * 8, type == 19 ? "Magic Desk" : "Ocean");
    else snprintf(r->kind, sizeof r->kind, "Commodore 64, %s", gm ? "8K" : "16K");
    add_file(r, "GAME    CRT", s);
  } else if (!gm) {
    if (!lo && !hi) return;
    crt_head(0, 1, 0);
    if (lo) crt_chip(0, C_ROML, 0x8000, 0x2000);
    if (hi) crt_chip(0, C_ROMH, 0xE000, 0x2000);
    if (checking) return;
    r->rom_bytes = (lo + hi) * 0x2000; snprintf(r->kind, sizeof r->kind, "Commodore 64, %dK, Ultimax", (lo + hi) * 8);
    add_file(r, "GAME    CRT", s);
  } else {
    if (!lo && !hi) return;
    for (uint32_t i = 0; i < 0x4000; i++) put(c64(C_ROML, 0x8000 + i));
    for (uint32_t i = 0; i < 0x4000; i++) put(c64(C_ROMH, 0xC000 + i));
    if (checking) return;
    r->rom_bytes = 0x8000; snprintf(r->kind, sizeof r->kind, "Commodore 128, 32K");
    snprintf(r->note, sizeof r->note, "Neither C64 line is pulled low, so this is read the way a C128 would.");
    add_file(r, "GAME128 BIN", s);
  }
  hal_lines(C_IDLE);
}

// ------------------------------------------------------ Commodore VIC-20
#define V_IDLE 0xFFC000u         // RESET, RAM1 and every select high
static uint8_t vic(uint32_t blk, uint32_t a) { hal_lines((V_IDLE & ~(1u << (16 + blk))) | (a & 0x3FFF)); hal_wait_ns(SETTLE); return hal_data(); }
static void read_vic(cart_result *r) {
  static const struct { uint32_t addr; const char *name; } blk[4] = {
    {0x2000, "VIC-2000PRG"}, {0x4000, "VIC-4000PRG"}, {0x6000, "VIC-6000PRG"}, {0xA000, "VIC-A000PRG"}};
  static bool there[4]; int n = 0;
  hal_lines(V_IDLE & ~(1u << 14)); hal_wait_ns(5000000); hal_lines(V_IDLE); hal_wait_ns(5000000);
  for (int b = 0; b < 4; b++) {
    if (!checking) { there[b] = false; for (uint32_t i = 0; i < 0x2000 && !there[b]; i++) there[b] = vic(b, blk[b].addr + i) != 0xFF; }
    if (!there[b]) continue;
    uint32_t s = pos; put(blk[b].addr); put(blk[b].addr >> 8);
    for (uint32_t i = 0; i < 0x2000; i++) put(vic(b, blk[b].addr + i));
    add_file(r, blk[b].name, s); n++;
  }
  hal_lines(V_IDLE);
  if (checking || !n) return;
  r->rom_bytes = n * 0x2000; snprintf(r->kind, sizeof r->kind, "Commodore VIC-20, %d block%s of 8K", n, n > 1 ? "s" : "");
  snprintf(r->note, sizeof r->note, "One file for each block, named by its address. A memory expansion shows up as blocks of random bytes.");
}

// ------------------------------------------------- Atari 400/800/XL/XE
enum { A_S4 = 1 << 16, A_S5 = 1 << 17, A_CCTL = 1 << 18, A_RW = 1 << 19, A_PHI2 = 1 << 20 };
#define A_IDLE 0xFF0000u
static uint8_t a8(uint32_t sel, uint32_t a) { hal_lines((A_IDLE & ~sel) | (a & 0x1FFF)); hal_wait_ns(SETTLE); return hal_data(); }
static void a8_ctl(uint32_t a, uint8_t v) {              // write to $D500 + a
  uint32_t w = (A_IDLE & ~(A_RW | A_PHI2)) | (0x1500 + a);
  hal_lines(w); hal_drive(v); hal_wait_ns(SETTLE); hal_lines(w & ~A_CCTL); hal_wait_ns(SETTLE);
  hal_lines((w & ~A_CCTL) | A_PHI2); hal_wait_ns(SETTLE); hal_lines(w & ~A_CCTL); hal_wait_ns(SETTLE);
  hal_lines(w); hal_wait_ns(SETTLE); hal_drive(-1); hal_lines(A_IDLE); hal_wait_ns(SETTLE);
}
static uint32_t a8_sum(uint32_t sel, bool *empty) {
  uint32_t h = 2166136261u; *empty = true;
  for (uint32_t a = 0; a < 0x2000; a++) { uint8_t b = a8(sel, a); h = mix(h, b); if (b != 0xFF) *empty = false; }
  return h;
}
static void read_atari8(cart_result *r) {
  static bool lo, hi; static int banks, type; static uint32_t sum;
  bool e; uint32_t s = pos;
  if (!checking) {
    lo = hal_sense(0); hi = hal_sense(1); banks = 0; type = 0; sum = 0;
    if (hi) {
      uint32_t sel = lo ? A_S4 : A_S5, x, y;             // XEGS: bank number is the data.  Others: it's the address.
      a8_ctl(0, 0); x = a8_sum(sel, &e);
      a8_ctl(lo ? 0 : 1, lo ? 1 : 0); bool off; y = a8_sum(sel, &off);
      if (!e && !off && x != y)
        for (banks = 2; banks < 32; banks *= 2) {
          a8_ctl(lo ? 0 : banks, lo ? banks : 0);
          if (a8_sum(sel, &off) == x || off || !hal_sense(1)) break;
        }
      a8_ctl(0, 0);
    }
    if (banks) {
      if (lo) type = banks == 4 ? 12 : banks == 8 ? 13 : banks == 16 ? 14 : 0;
      else type = banks == 4 ? 22 : banks == 8 ? 8 : banks == 16 ? 41 : 0;
      if (!type) { snprintf(r->note, sizeof r->note, "It switches banks in a way this version doesn't know (%d banks), so nothing was saved.", banks); return; }
    } else type = hi ? (lo ? 2 : 1) : 0;
  }
  if (!lo && !hi) return;
  if (banks && !type) return;
  if (type) { put_str("CART", 4); put_be(type, 4); put_be(0, 4); put_be(0, 4); }
  uint32_t d = pos;
  if (banks) {
    for (int b = 0; b < banks; b++) { a8_ctl(lo ? 0 : b, lo ? b : 0); for (uint32_t a = 0; a < 0x2000; a++) put(a8(lo ? A_S4 : A_S5, a)); }
    a8_ctl(0, 0);
  } else {
    if (lo) for (uint32_t a = 0; a < 0x2000; a++) put(a8(A_S4, a));
    if (hi) for (uint32_t a = 0; a < 0x2000; a++) put(a8(A_S5, a));
  }
  hal_lines(A_IDLE);
  if (checking) { if (type) bad -= (sum & 255) != 0, bad -= (sum >> 8 & 255) != 0, bad -= (sum >> 16 & 255) != 0, bad -= sum >> 24 != 0; return; }
  if (blank(d, pos - d)) return;
  for (uint32_t i = d; i < pos; i++) sum += cart_out[i];
  if (type) for (int i = 0; i < 4; i++) cart_out[s + 8 + i] = sum >> (24 - 8 * i);
  static const char *const why[] = {"8K at $8000 only", "standard"};
  r->rom_bytes = pos - d;
  if (banks) snprintf(r->kind, sizeof r->kind, "Atari 8-bit, %dK, %s bank switching", banks * 8, type == 41 ? "Atarimax" : lo ? "XEGS" : "Williams");
  else snprintf(r->kind, sizeof r->kind, "Atari 8-bit, %uK, %s", (unsigned)(r->rom_bytes / 1024), why[hi]);
  add_file(r, type ? "GAME    CAR" : "GAME    BIN", s);
}

// ------------------------------------------------------------------ all
int cart_forced_types(int board) { return board == BOARD_2600 ? T_COUNT : 1; }

void cart_read(int board, int force, cart_result *r) {
  memset(r, 0, sizeof *r); bad = 0; full = false;
  for (int pass = 0; pass < 2; pass++) {
    checking = pass; pos = 0;
    if (pass && !r->nfiles) break;
    switch (board) {
      case BOARD_2600: read_2600(force, r); break;
      case BOARD_C64: read_c64(r); break;
      case BOARD_VIC20: read_vic(r); break;
      case BOARD_ATARI8: read_atari8(r); break;
    }
  }
  r->unsteady = bad;
}

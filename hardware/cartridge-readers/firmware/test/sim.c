// Pretend cartridges, wired to the same 24 output lines and 8 data lines as the real board.
// Each one answers the way its chips would; the test then compares what the reader saved with what was in the ROM.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "../carts.h"
#include "../disk.h"
static uint8_t rom[1 << 20], ram[256]; static uint32_t L; static int drive = -1; static long fights, steps;
enum { NONE, A2K, A4K, AF8, AF6, AF4, AFA, AE0, AE7, A3F, C8, C16, CULTI, COCEAN, CMAGIC, CSIMONS, C128, CBIG, V8, V16, A8, A16, A8000, XEGS, WILL, AMAX } ;
static int kind, bank, size, slice[3]; static bool off, sc, flaky;
#define SEL(n) (!(L >> (16 + (n)) & 1))
static uint32_t A16_(void) { return L & 0xFFFF; }

static int cart_out_(void) {              // what the cartridge puts on the data lines; -1 = nothing
  uint32_t a = L & 0x1FFF;
  switch (kind) {
    case A2K: return a & 0x1000 ? rom[a & 0x7FF] : -1;
    case A4K: return a & 0x1000 ? rom[a & 0xFFF] : -1;
    case AF8: case AF6: case AF4: case AFA:
      if (!(a & 0x1000)) return -1;
      a &= 0xFFF; if (sc && a < 0x80) return -1; if (sc && a < 0x100) return ram[a & 0x7F];
      if (kind == AFA && a < 0x100) return -1; if (kind == AFA && a < 0x200) return ram[a & 0xFF];
      return rom[bank * 0x1000 + a];
    case AE0: if (!(a & 0x1000)) return -1; a &= 0xFFF; return rom[(a >= 0xC00 ? 7 : slice[a >> 10]) * 0x400 + (a & 0x3FF)];
    case AE7: if (!(a & 0x1000)) return -1; a &= 0xFFF; return a < 0x800 ? rom[bank * 0x800 + a] : rom[7 * 0x800 + (a & 0x7FF)];
    case A3F: if (!(a & 0x1000)) return -1; a &= 0xFFF; return a < 0x800 ? rom[bank * 0x800 % size + a] : rom[size - 0x800 + (a & 0x7FF)];
    case C8: case COCEAN: case CMAGIC: case CBIG: return SEL(0) && !off ? rom[(bank * 0x2000 + (A16_() & 0x1FFF)) % size] : -1;
    case C16: case CSIMONS: if (off) return -1; return SEL(0) ? rom[A16_() & 0x1FFF] : SEL(1) ? rom[0x2000 + (A16_() & 0x1FFF)] : -1;
    case CULTI: return SEL(1) ? rom[A16_() & 0x1FFF] : -1;
    case C128: return SEL(0) ? rom[A16_() & 0x3FFF] : SEL(1) ? rom[0x4000 + (A16_() & 0x3FFF)] : -1;
    case V8: return SEL(3) ? rom[L & 0x1FFF] : -1;
    case V16: return SEL(3) ? rom[L & 0x1FFF] : SEL(2) ? rom[0x2000 + (L & 0x1FFF)] : -1;
    case A8: return SEL(1) ? rom[L & 0x1FFF] : -1;
    case A16: return SEL(0) ? rom[L & 0x1FFF] : SEL(1) ? rom[0x2000 + (L & 0x1FFF)] : -1;
    case A8000: return SEL(0) ? rom[L & 0x1FFF] : -1;
    case XEGS: return SEL(0) ? rom[(bank * 0x2000 % size) + (L & 0x1FFF)] : SEL(1) ? rom[size - 0x2000 + (L & 0x1FFF)] : -1;
    case WILL: case AMAX: return SEL(1) && !off ? rom[(bank * 0x2000 % size) + (L & 0x1FFF)] : -1;
  }
  return -1;
}
static uint8_t bus(void) { int c = cart_out_(); if (c >= 0) { if (drive >= 0) fights++; return c; } return drive >= 0 ? drive : 0xFF; }

void hal_lines(uint32_t v) {
  uint32_t old = L; uint8_t d = bus(); L = v & 0xFFFFFF; steps++;
  uint32_t a = L & 0x1FFF, h = a & 0xFFF; bool moved = (old ^ L) & 0x1FFF;
  if (kind <= A3F && (a & 0x1000) && moved) {
    if (kind == AF8 && h >= 0xFF8 && h <= 0xFF9) bank = h - 0xFF8;
    if (kind == AF6 && h >= 0xFF6 && h <= 0xFF9) bank = h - 0xFF6;
    if (kind == AF4 && h >= 0xFF4 && h <= 0xFFB) bank = h - 0xFF4;
    if (kind == AFA && h >= 0xFF8 && h <= 0xFFA) bank = h - 0xFF8;
    if (kind == AE0 && h >= 0xFE0 && h <= 0xFF7) slice[(h - 0xFE0) >> 3] = h & 7;
    if (kind == AE7 && h >= 0xFE0 && h <= 0xFE6) bank = h & 7;
  }
  if ((sc && (old & 0x1F80) == 0x1000)) ram[old & 0x7F] = d;
  if (kind == AFA && (old & 0x1F00) == 0x1000) ram[old & 0xFF] = d;
  if (kind == A3F && (old & 0x1FFF) <= 0x3F && moved) bank = d;           // latches as the address leaves
  if (kind >= C8 && kind <= CBIG && !(old >> 18 & 1) && (L >> 18 & 1)) {  // IO1 rises
    bool write = !(old >> 20 & 1);
    if ((kind == COCEAN || kind == CBIG) && write) bank = d & 63;
    if (kind == CMAGIC && write) { bank = d & 63; off = d >> 7; }
    if (kind == CSIMONS && write) off = d & 1;
  }
  if (kind >= C8 && kind <= CBIG && !(L >> 22 & 1)) { bank = 0; off = false; }
  if (kind >= XEGS && !(old >> 18 & 1) && (L >> 18 & 1)) {                 // CCTL rises
    if (kind == XEGS) bank = d; int n = old & 0xFF;
    if (kind == WILL) { off = n & 8; if (!off) bank = n & 7; }
    if (kind == AMAX && n < 0x20) { off = n & 0x10; if (!off) bank = n; }
  }
}
uint8_t hal_data(void) { if (drive >= 0) { printf("read while driving!\n"); exit(1); } uint8_t b = bus(); if (flaky && rand() % 3000 == 0) b ^= 4; return b; }
void hal_drive(int v) { drive = v; if (v >= 0) bus(); }
bool hal_sense(int n) {
  if (kind >= C8 && kind <= CBIG) {
    bool ex = kind == CULTI || kind == C128 || off, gm = !(kind == C16 || kind == CSIMONS || kind == CULTI) ; return n ? gm : ex; }
  if (kind >= A8) return n ? (kind != A8000 && !off) : (kind == A16 || kind == A8000 || kind == XEGS);
  return false;
}
void hal_wait_ns(uint32_t n) { (void)n; bus(); }

static int fails;
static uint32_t be(const uint8_t *p) { return (uint32_t)p[0] << 24 | p[1] << 16 | p[2] << 8 | p[3]; }
static uint8_t want[1 << 18]; static uint32_t wn;
static void add(const void *p, uint32_t n) { memcpy(want + wn, p, n); wn += n; }
static void n16(int v) { uint8_t b[2] = {v >> 8, v}; add(b, 2); }
static void n32(uint32_t v) { n16(v >> 16); n16(v); }
static void chip(int b, int at, int n, const uint8_t *p) { add("CHIP", 4); n32(n + 16); n16(0); n16(b); n16(at); n16(n); add(p, n); }
static void crt(int t, int ex, int gm) { uint8_t z[32] = {0}; add("C64 CARTRIDGE   ", 16); n32(64); n16(256); n16(t); uint8_t e[2] = {ex, gm}; add(e, 2); add(z, 6); strcpy((char *)z, "CARTRIDGE"); add(z, 32); }

static void run(const char *name, int board, int k, int sz, const char *file, int force) {
  static cart_result r; kind = k; size = sz; bank = rand() & 1; off = false; slice[0] = slice[1] = slice[2] = 3; drive = -1; fights = steps = 0;
  for (int i = 0; i < sz; i++) rom[i] = rand() >> 7;
  if (k == AF8 || k == AF6 || k == AF4) for (int b = 0; b < sz / 0x1000; b++) for (int i = 0xFF4; i < 0xFFC; i++) rom[b * 0x1000 + i] = 0xEA;  // see README: these bytes
  if (k == AFA) for (int b = 0; b < 3; b++) for (int i = 0xFF8; i < 0xFFB; i++) rom[b * 0x1000 + i] = 0xEA;
  cart_read(board, force, &r);
  wn = 0;
  if (board == 0) { add(rom, sz); if (sc) for (int b = 0; b < sz / 0x1000; b++) memset(want + b * 0x1000, 0xFF, 0x100); if (k == AFA) for (int b = 0; b < 3; b++) memset(want + b * 0x1000, 0xFF, 0x200); }
  if (k == C8) { crt(0, 0, 1); chip(0, 0x8000, sz, rom); } if (k == C16 || k == CSIMONS) { crt(0, 0, 0); chip(0, 0x8000, sz, rom); }
  if (k == CULTI) { crt(0, 1, 0); chip(0, 0xE000, sz, rom); }
  if (k == COCEAN || k == CMAGIC) { crt(k == COCEAN ? 5 : 19, 0, 1); for (int b = 0; b < sz / 0x2000; b++) chip(b, 0x8000, 0x2000, rom + b * 0x2000); }
  if (k == C128 || k == A8000) add(rom, sz);
  if (k == V8) { add("\x00\xA0", 2); add(rom, sz); } if (k == V16) { add("\x00\x60", 2); add(rom + 0x2000, 0x2000); add("\x00\xA0", 2); add(rom, 0x2000); }
  if (board == 3 && k != A8000 && k != NONE) { int t = k == A8 ? 1 : k == A16 ? 2 : k == AMAX ? 41 : k == WILL ? (sz == 0x8000 ? 22 : 8) : sz == 0x8000 ? 12 : sz == 0x10000 ? 13 : 14;
    uint32_t s = 0; for (int i = 0; i < sz; i++) s += rom[i]; add("CART", 4); n32(t); n32(s); n32(0); add(rom, sz); }
  uint32_t got = 0; for (int i = 0; i < r.nfiles; i++) got += r.file[i].size;
  bool good = file ? r.nfiles && got == wn && !memcmp(cart_out, want, wn) && !strncmp(r.file[0].name, file, 11) && !r.unsteady : !r.nfiles;
  if (flaky) good = r.unsteady > 0 || strstr(r.note, "Clean");
  good = good && !fights; fails += !good;
  printf("%-4s %-34s %-52s %6u bytes %5.1f s%s\n", good ? "ok" : "FAIL", name, r.nfiles ? r.kind : r.note[0] ? r.note : "nothing found", (unsigned)r.rom_bytes, steps * 7e-6, fights ? "  TWO THINGS DROVE THE DATA LINES" : "");
  if (!good) for (uint32_t i = 0; i < wn; i++) if (cart_out[i] != want[i]) { printf("     first difference at %X: %02X not %02X; sizes %u %u\n", i, cart_out[i], want[i], got, wn); break; }
  char p[60]; snprintf(p, sizeof p, "disk-%d-%d.img", board, k); FILE *o = getenv("DISKS") ? fopen(p, "wb") : 0;
  if (o) { disk_make(board, &r, 0); uint8_t b[512]; for (uint32_t i = 0; i < disk_blocks(); i++) { disk_block(i, b); fwrite(b, 1, 512, o); } fclose(o); }
}
int main(void) {
  (void)be; srand(2600); const char *g = "GAME    A26";
  run("2600: empty slot", 0, NONE, 0, 0, 0);
  run("2600: 2K", 0, A2K, 0x800, g, 0); run("2600: 4K", 0, A4K, 0x1000, g, 0); run("2600: 8K F8", 0, AF8, 0x2000, g, 0);
  run("2600: 16K F6", 0, AF6, 0x4000, g, 0); run("2600: 32K F4", 0, AF4, 0x8000, g, 0);
  sc = true; run("2600: 8K F8 + extra RAM", 0, AF8, 0x2000, g, 0); run("2600: 16K F6 + extra RAM", 0, AF6, 0x4000, g, 0); run("2600: 32K F4 + extra RAM", 0, AF4, 0x8000, g, 0); sc = false;
  run("2600: 12K CBS", 0, AFA, 0x3000, g, 0); run("2600: 8K Parker Brothers", 0, AE0, 0x2000, g, 0);
  run("2600: 8K Tigervision", 0, A3F, 0x2000, g, 0); run("2600: 32K 3F", 0, A3F, 0x8000, g, 0);
  run("2600: M-Network, refused", 0, AE7, 0x4000, 0, 0); run("2600: 8K F8, chosen by button", 0, AF8, 0x2000, g, 3);
  flaky = true; run("2600: dirty contacts", 0, A4K, 0x1000, g, 0); flaky = false;
  g = "GAME    CRT"; run("C64: empty slot", 1, NONE, 0, 0, 0); run("C64: 8K", 1, C8, 0x2000, g, 0); run("C64: 16K", 1, C16, 0x4000, g, 0); run("C64: Ultimax 8K", 1, CULTI, 0x2000, g, 0);
  run("C64: Simons' BASIC style", 1, CSIMONS, 0x4000, g, 0); run("C64: Ocean 32K", 1, COCEAN, 0x8000, g, 0); run("C64: Ocean 128K", 1, COCEAN, 0x20000, g, 0);
  run("C64: Magic Desk 64K", 1, CMAGIC, 0x10000, g, 0); run("C64: 512K, refused", 1, CBIG, 0x80000, 0, 0); run("C128: 32K", 1, C128, 0x8000, "GAME128 BIN", 0);
  run("VIC-20: empty slot", 2, NONE, 0, 0, 0); run("VIC-20: 8K at A000", 2, V8, 0x2000, "VIC-A000PRG", 0); run("VIC-20: 16K at 6000 + A000", 2, V16, 0x4000, "VIC-6000PRG", 0);
  g = "GAME    CAR"; run("Atari 8-bit: empty slot", 3, NONE, 0, 0, 0); run("Atari 8-bit: 8K", 3, A8, 0x2000, g, 0); run("Atari 8-bit: 16K", 3, A16, 0x4000, g, 0);
  run("Atari 8-bit: 8K at 8000", 3, A8000, 0x2000, "GAME    BIN", 0);
  for (int s = 0x8000; s <= 0x20000; s *= 2) run("Atari 8-bit: XEGS", 3, XEGS, s, g, 0);
  run("Atari 8-bit: Williams 32K", 3, WILL, 0x8000, g, 0); run("Atari 8-bit: Williams 64K", 3, WILL, 0x10000, g, 0); run("Atari 8-bit: Atarimax 128K", 3, AMAX, 0x20000, g, 0);
  printf("%s\n", fails ? "SOME FAILED" : "all passed"); return fails != 0;
}

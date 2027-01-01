#!/usr/bin/env python3
"""Compare how the two loaders leave the firmware and start the kernel (docs/CALICO-C-M6.md).

  python3 tools/tests/efi_m6.py build/calicos-REV.raw      everything
  python3 tools/tests/efi_m6.py --again [--only stale-1]   don't compile again, some parts

IMAGE is only read. Parts: asm (the assembler's bytes, the switch to 32 bits against tramp.S),
made-up (checks, page tables, ExitBootServices, marks, device writes: the C loader's own text
compiled for this PC against ExitTest.HC under OVMF), steps, watchdog, devices, the LIVE cases
(registers and memory at the kernel's first instruction, both loaders under OVMF), and
desktop, desktop-staged, try-new (a copy of the image with the Calico C loader). Exit 0: all passed.
"""
import argparse
import io
from pathlib import Path
import re
import shutil
import socket
import struct
import subprocess
import sys
import time

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.check_pe import check  # noqa: E402
from tools.qemu.desktop import is_desktop  # noqa: E402
from tools.tests import efi_m4  # noqa: E402
from tools.tests.efi_m4 import DIRTY, LOW, NEW, STALE, SLOW, Case, plain  # noqa: E402
from tools.tests.efi_m5 import INFO, PHYS, Report, only  # noqa: E402
from tools.tests.efi_vm import C_DRIVE, DIR, FW, compile_jobs, run  # noqa: E402

WORK = ROOT / "build/vm/efi-m6"
UEFI = ROOT / "tools/uefi"
MB, GB = 1 << 20, 1 << 30
LIMIT = 0x97000
TABLES = 0x4000000  # TEST_TABLES
DOG = 0xFEB00000
PAGES, MAP, EXIT, HALT, OUT, IN, READ, WRITE, IN16, OUT16 = range(1, 11)  # OP_ in ExitTest.HC

# The C side. Its text is not changed: port instructions and the watchdog's registers fault in
# a Linux program, and the handlers below stand in for the devices.
C_HEAD = r"""
#define _GNU_SOURCE
#include <setjmp.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <ucontext.h>
#include "efi.h"
static EFI_BOOT_SERVICES mock_bs, *BS = &mock_bs;
static UINT64 kbuf, the_top;
static int covered;
static jmp_buf stop;
static const char *bad;
static UINT64 bad_value;
static void note(UINT32 op, UINT32 a, UINT32 b, UINT32 c);
static void fail(const char *msg, UINT64 v) { bad = msg; bad_value = v; note(4, 0, 0, 0); longjmp(stop, 1); }
static void *memset_(void *d, int v, UINTN n) { UINT8 *p = d; while (n--) *p++ = v; return d; }
"""
C_TAIL = r"""
typedef struct {
  UINT64 self_lo, self_hi, stack_at, staged, kernel_at, kernel_size, map_need, map_at, map_status,
         table_at, table_status, covered, refuse, map_bad, scan, dog, tco, devices;
  UINT8 inf[40];
} CASE;
typedef struct { UINT32 bdf, id, command, kind; } DEVICE;
typedef struct { UINT32 op, a, b, c; } OP;
static CASE *c;
static DEVICE *dev;
static OP *ops;
static UINT64 op_n, maps, exits;
static UINT32 pci, dog, count;
static UINT8 *out, *screen;
static void put(UINT64 v) { *(UINT64 *)out = v; out += 8; }
static void put_bytes(const void *b, UINT64 n) {
  UINT64 i;
  put(n);
  for (i = 0; i < n; i++) out[i] = ((const UINT8 *)b)[i];
  out += (n + 7) & ~7ULL;
}
static void put_trace(void) { put_bytes(ops, op_n * sizeof(OP)); op_n = 0; }
static void note(UINT32 op, UINT32 a, UINT32 b, UINT32 d) { OP o = {op, a, b, d}; ops[op_n++] = o; }
static EFI_STATUS EFIAPI t_pages(UINTN type, UINTN mem, UINTN pages, UINT64 *addr) {
  note(1, type, pages, *addr);
  if (op_n == 1) { *addr = c->map_at; return c->map_status; }
  *addr = c->table_at;
  return c->table_status;
}
static EFI_STATUS EFIAPI t_map(UINTN *n, EFI_MEMORY_DESCRIPTOR *m, UINTN *key, UINTN *d, UINT32 *v) {
  if (!m) { *n = c->map_need; return EFI_BUFFER_TOO_SMALL; }
  maps++;
  note(2, *n, (UINT64)m, 0);
  *key = 100 + maps;
  *d = 48;
  return c->map_bad && maps >= c->map_bad ? EFI_BUFFER_TOO_SMALL : 0;
}
static EFI_STATUS EFIAPI t_exit(EFI_HANDLE h, UINTN key) {
  note(3, key, 0, 0);
  return ++exits <= c->refuse ? 0x8000000000000015ULL : 0;
}
static UINT32 *reg(void) {
  UINT64 i;
  for (i = 0; i < c->devices; i++)
    if ((pci & 0xFFFFFF00) == (dev[i].bdf | 0x80000000)) {
      if ((pci & 255) == 0) return &dev[i].id;
      if ((pci & 255) == 4) return &dev[i].command;
      if ((pci & 255) == 8) return &dev[i].kind;
    }
  return 0;
}
static int stepping;
static UINT64 at;
static void on_segv(int s, siginfo_t *si, void *u) {
  greg_t *g = ((ucontext_t *)u)->uc_mcontext.gregs;
  UINT8 *ip = (UINT8 *)g[REG_RIP];
  UINT32 *r, v = (UINT32)g[REG_RAX], port = g[REG_RDX] & 0xFFFF;
  if (*ip == 0xEF) {
    note(5, port, v, 0);
    if (port == 0xCF8) pci = v;
    if (port == 0xCFC && (r = reg())) *r = v;
    g[REG_RIP]++;
  } else if (*ip == 0xED) {
    v = port == 0xCFC && (r = reg()) ? *r : 0xFFFFFFFF;
    note(6, port, v, 0);
    g[REG_RAX] = v;
    g[REG_RIP]++;
  } else if (((UINT64)si->si_addr & ~4095ULL) == 0xFEB00000ULL) {
    at = (UINT64)si->si_addr;
    stepping = g[REG_ERR] & 2 ? 2 : 1;
    mprotect((void *)0xFEB00000ULL, 4096, PROT_READ | PROT_WRITE);
    *(UINT32 *)0xFEB00000ULL = dog;
    *(UINT32 *)0xFEB00004ULL = count;
    g[REG_EFL] |= 0x100;  // one instruction, then on_trap
  } else
    _Exit(3);
}
static void on_trap(int s, siginfo_t *si, void *u) {
  UINT32 v = *(UINT32 *)at;
  ((ucontext_t *)u)->uc_mcontext.gregs[REG_EFL] &= ~0x100LL;
  mprotect((void *)0xFEB00000ULL, 4096, PROT_NONE);
  note(stepping == 2 ? 8 : 7, at, v, 0);
  if (stepping == 2) {
    if (at != 0xFEB00000ULL) count = v;
    else if (dog != 0xFFFFFFFF) dog = (dog & 0x108) | (v & 5) | (dog & 2 & (dog & 0x100 ? 2 : ~v));
  }
}
static void one(void) {
  CALICOS_EFI_INFO inf;
  UINT64 gb;
  __builtin_memcpy(&inf, c->inf, 40);
  self_lo = c->self_lo; self_hi = c->self_hi; stack_at = c->stack_at;
  kbuf = c->staged ? c->kernel_at : 0;
  covered = 1;
  op_n = maps = exits = pt_base = the_top = pci = 0; bad = 0; bad_value = 0;
  dog = c->dog; count = 0x55;
  if (!setjmp(stop)) plan(c->kernel_size, inf);
  if (bad && op_n) op_n--;  // the halt
  put_bytes(bad ? bad : "", bad ? __builtin_strlen(bad) : 0); put(bad_value); put(the_top); put(pt_base);
  gb = (the_top + 0x3FFFFFFF) >> 30;
  put_bytes((void *)pt_base, pt_base ? (2 + (gb > 512 ? 512 : gb)) * 4096 : 0);
  put_trace();
  if (!setjmp(stop)) leave(0x4000000, c->map_need + 16384, 0);
  put_trace();
  inf.fb = (UINT64)screen;
  memset_(screen, 0x11, 0x80000);
  covered = c->covered;
  marks(inf);
  put_bytes(screen, (UINT64)inf.pitch * 64 * 4);
  if (c->scan) usb_dma_off();
  wdt_arm(300);
  put_trace();
}
int main(int argc, char **argv) {
  UINT8 *in = calloc(1, 1 << 20), *p = in, *res = calloc(1, 64 << 20);
  FILE *f = fopen(argv[1], "rb");
  struct sigaction a = {0};
  UINT64 i, n;
  int want = MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED_NOREPLACE;
  if (!f || !fread(in, 1, 1 << 20, f)) return 1;
  fclose(f);
  if (mmap((void *)0x4000000, 514 * 4096, PROT_READ | PROT_WRITE, want, -1, 0) == MAP_FAILED) return 4;
  // Where only the C loader goes on.
  if (mmap((void *)0x50000, 514 * 4096, PROT_READ | PROT_WRITE, want, -1, 0) == MAP_FAILED) return 6;
  if (mmap((void *)0xFEB00000ULL, 4096, PROT_NONE, want, -1, 0) == MAP_FAILED) return 5;
  a.sa_flags = SA_SIGINFO;
  a.sa_sigaction = on_segv; sigaction(SIGSEGV, &a, 0);
  a.sa_sigaction = on_trap; sigaction(SIGTRAP, &a, 0);
  screen = malloc(0x80000);
  ops = malloc(4 << 20);
  out = res;
  mock_bs.AllocatePages = t_pages; mock_bs.GetMemoryMap = t_map; mock_bs.ExitBootServices = t_exit;
  n = *(UINT64 *)p; p += 8;
  for (i = 0; i < n; i++) {
    c = (CASE *)p; p += sizeof(CASE);
    dev = (DEVICE *)p; p += c->devices * sizeof(DEVICE);
    one();
  }
  f = fopen(argv[2], "wb");
  return !f || fwrite(res, 1, out - res, f) != (UINT64)(out - res) || fclose(f);
}
"""


def c_source(text):
    """The C loader's last steps as a program, from its own text."""
    parts = [C_HEAD, only(r"^#define KLOAD .*?^#define CALICOS_EFI_SIG[^\n]*\n", text, "defines"),
             only(r"^typedef struct __attribute__\(\(packed\)\) \{[^}]*\} CALICOS_EFI_INFO;", text, "INFO")]
    for pattern, what in (
            (r"^static UINT32 pci_rd\(.*?^\}\n", "pci_rd"), (r"^static void pci_wr\(.*?^\}\n", "pci_wr"),
            (r"^static void usb_dma_off\(.*?^\}\n", "usb_dma_off"),
            (r"^static void wdt_arm\(.*?^\}\n", "wdt_arm"),
            (r"^static UINT64 self_lo, self_hi, stack_at;\n", "self_lo"),
            (r"^static int in_low\([^\n]*\n", "in_low"), (r"^static UINT64 pt_base;\n", "pt_base"),
            (r"^static void pt_build\(.*?^\}\n", "pt_build"), (r"^static void mark\(.*?^\}\n", "mark")):
        parts.append(only(pattern, text, what))
    body = only(r"^EFI_STATUS EFIAPI efi_main\(.*?^\}\n", text, "efi_main")
    checks = only(r'^  msz = 0;\n  BS->GetMemoryMap\(.*?fail\("loader below 0x97000", self_lo\);\n', body,
                  "checks")
    top = only(r"^    e = self_hi; if .*?^    pt_build\(top\);\n", body, "top")
    only(r", top = 0x100000000ULL, e;", body, "first top")
    parts.append("static void plan(UINT64 ksz, CALICOS_EFI_INFO inf) {\n  UINT64 mapbuf, top = 0x100000000ULL,"
                 " e; UINTN msz, key, dsz, cap; UINT32 ver; EFI_STATUS s;\n" + checks
                 + top.replace("pt_build(top)", "the_top = top; pt_build(top)") + "}\n")
    leave = only(r'^  for \(i = 0; i < 4; i\+\+\) \{\n    msz = cap;.*?fail\("ExitBootServices", 0\);\n', body,
                 "exit")
    parts.append("static void leave(UINT64 mapbuf, UINTN cap, EFI_HANDLE img) {\n  UINTN msz, key, dsz;"
                 " UINT32 ver, i; EFI_STATUS s;\n" + leave + "}\n")
    white = only(r"^  mark\(&inf, 1, [^\n]*\n", body, "white mark")
    green = only(r"^  mark\(&inf, 0, [^\n]*\n", body, "green mark")
    parts.append("static void marks(CALICOS_EFI_INFO inf) {\n" + white + green + "}\n")
    return "\n".join(parts) + C_TAIL


# Made-up cases.

NOWHERE = 0xFFFFFFFF
DEVICES = [  # bus, device, function, id, command and status, class register
    (0, 0, 0, 0x29C08086, 0x20900007, 0x06000002),    # host bridge
    (0, 0x1A, 0, 0x29378086, 0x02900005, 0x0C030003),  # UHCI
    (0, 0x1A, 7, 0x293C8086, 0x02900006, 0x0C032003),  # EHCI
    (0, 0x1B, 0, 0x1E318086, 0x02900406, 0x0C033004),  # xHCI: left alone
    (0, 4, 0, 0x0AA710DE, 0x00B00007, 0x0C0310B1),    # NVIDIA OHCI
    (0, 4, 1, 0x0AA610DE, 0x00B0FFFF, 0x0C0320B1),    # NVIDIA EHCI, every command bit set
    (0, 0x0A, 0, 0x0AB010DE, 0x00B00406, 0x020000B1),  # NVIDIA Ethernet
    (0, 0x0B, 0, 0x0AB010DE, 0x00B00406, 0x028000B1),  # NVIDIA, another network class: left alone
    (3, 0, 0, 0x086310DE, 0x00100407, 0x030000B1),    # NVIDIA graphics: left alone
    (1, 0, 0, 0x816810EC, 0x00100407, 0x02000015),    # Realtek Ethernet: left alone
    (1, 0, 4, 0x816D10EC, 0x00100406, 0x0C032015),    # Realtek EHCI, its management: left alone
    (2, 0, 0, 0x10D38086, 0x00100407, 0x02000000),    # Intel Ethernet: left alone
    (2, 1, 0, 0x1234FFFF, 0x00100407, 0x0C032000),    # no vendor: no device
    (0x80, 0x10, 3, 0x43961002, 0x02A00000, 0x0C032000),  # bus mastering already off
    (0xFF, 0x1F, 7, 0x70201106, 0x02000007, 0x0C030000)]  # the very last place


class Made:
    """OWN: text the Calico C loader stops with where the C loader goes on."""

    def __init__(self, own=None, info=(0, 128, 480, 128, 1), devices=(), **numbers):
        self.v = dict(self_lo=0x7E000000, self_hi=0x7E081000, stack_at=0x7FE90ABC, staged=0,
                      kernel_at=0x7C00, kernel_size=0x7F000, map_need=5000, map_at=0x7D000000,
                      map_status=0, table_at=TABLES, table_status=0, covered=0, refuse=0, map_bad=0,
                      scan=0, dog=0, tco=0)
        unknown = numbers.keys() - self.v
        assert not unknown, unknown
        self.v.update(numbers)
        if self.v["staged"] and "kernel_at" not in numbers:
            self.v["kernel_at"] = 0x7C000000
        self.own, self.info, self.devices = own, info, devices

    def pack(self):
        fb, width, height, pitch, form = self.info
        inf = struct.pack("<IIQ6I", 0x49464554 if width else 0, 0, fb, width, height, pitch, form, 0, 0)
        devices = [struct.pack("<4I", b << 16 | d << 11 | f << 8, *rest) for b, d, f, *rest in self.devices]
        return struct.pack("<18Q", *self.v.values(), len(devices)) + inf + b"".join(devices)

    def message(self):
        """What it must stop with, from the rules and not from either loader."""
        v = self.v

        def low(a, b):
            return a < 16*MB and b > MB

        cap = v["map_need"] + 16384
        stack = v["stack_at"] - 0x10000, v["stack_at"] + 0x1000
        for name, a, b, status in (("map buffer", v["map_at"], v["map_at"] + cap, v["map_status"]),
                                   ("loader image", v["self_lo"], v["self_hi"], 0),
                                   ("loader stack", *stack, 0)):
            if status:
                return name
            if low(a, b) or a < 0:
                return name + " in low 16 MB"
            if v["staged"] and a < LIMIT and name != "map buffer":
                return name + " below 0x97000"
        if v["staged"] and v["map_at"] < LIMIT:
            return "map buffer below 0x97000"
        if self.top() > 512*GB:
            return "memory above 512 GB"
        if v["table_status"]:
            return "page tables"
        if low(v["table_at"], v["table_at"] + 4096 * (2 + (self.top() + GB - 1) // GB)):
            return "page tables in low 16 MB"
        if v["staged"] and v["table_at"] < LIMIT:
            return "page tables below 0x97000"
        return ""

    def top(self):
        v = self.v
        fb, width, height, pitch, _ = self.info
        return max(4*GB, v["self_hi"], v["stack_at"] + 0x1000, v["map_at"] + v["map_need"] + 16384,
                   v["kernel_at"] + v["kernel_size"], fb + 4*pitch*height if width else 0)


def made_up():
    res = {"plain": Made(), "staged": Made(staged=1), "devices": Made(devices=DEVICES, scan=1),
           "no devices": Made(scan=1)}
    # Each piece of memory around both edges of what is cleared, and of where the kernel goes.
    size = {"map_at": 5000 + 16384, "self_lo": 0x81000}
    for key in ("map_at", "self_lo", "stack_at"):
        for staged in (0, 1):
            for name, lo in (("before 1 MB", MB - 0x90000), ("over 1 MB", MB - 0x1000), ("in", 5*MB),
                             ("last page", 16*MB - 0x1000), ("behind", 16*MB), ("low", 0x20000),
                             ("under the kernel", LIMIT - 0x1000), ("over the kernel", LIMIT)):
                n = {key: lo, "staged": staged}
                if key == "self_lo":
                    n["self_hi"] = lo + size[key]
                elif key == "stack_at":
                    n[key] = lo + 0x10000
                case = Made(**n)
                case.own = None
                res[f"{key} {name}{' staged' if staged else ''}"] = case
    res["stack at 0x8000"] = Made(own="loader stack in low 16 MB", stack_at=0x8000)
    res["image ends at 1 MB"] = Made(self_lo=MB - 0x5000, self_hi=MB)
    res["image ends behind 1 MB"] = Made(self_lo=MB - 0x5000, self_hi=MB + 1)
    for name, at in (("in", 0x300000), ("last page", 16*MB - 0x1000), ("over 1 MB", MB - 0x5000)):
        res[f"tables {name}"] = Made(table_at=at)
    res["tables under the kernel"] = Made("page tables below 0x97000", table_at=0x50000, staged=1)
    res["no map buffer"] = Made(map_status=0x8000000000000009)
    res["no tables"] = Made(table_status=0x8000000000000009)
    # Up to where the page tables must reach.
    for name, fb in (("ends at 4 GB", 4*GB - 4*1024*768), ("over 4 GB", 4*GB - 4096), ("5 GB", 5*GB - 4*1024*768),
                     ("5 GB and a bit", 5*GB - 4*1024*768 + 4), ("38 GB", 0x980000000),
                     ("512 GB", 512*GB - 4*1024*768)):
        res[f"screen {name}"] = Made(info=(fb, 1024, 768, 1024, 1))
    res["screen above 512 GB"] = Made("memory above 512 GB", info=(512*GB - 4096, 1024, 768, 1024, 1))
    res["image at 6 GB"] = Made(self_lo=6*GB, self_hi=6*GB + 0x81000)
    res["stack at 7 GB"] = Made(stack_at=7*GB - 8)
    res["kernel under 4 GB"] = Made(staged=1, kernel_at=4*GB - 0x7F000)
    # ExitBootServices.
    for n in range(1, 6):
        res[f"refused {n}"] = Made(refuse=n)
        for bad in (1, 2, 4):
            res[f"refused {n}, map fails at {bad}"] = Made(refuse=n, map_bad=bad)
    # The marks.
    for width in (0, 63, 64, 95, 96, 640):
        for form, pitch in ((0, width), (1, width + 24)):
            res[f"marks {width} wide, format {form}"] = Made(info=(0, width, 100, pitch, form))
    res["marks under the picture"] = Made(covered=1)
    # The watchdog.
    amd = (0, 0x14, 0, 0x790B1022, 0x02200403, 0x0C05004A)
    for dog in (0, 1, 2, 3, 4, 5, 6, 7, 8, 0xA, 0x80, 0x102, 0x107, 0xFFFFFFFF, 0xFFFFFFF7):
        res[f"watchdog {dog:#x}"] = Made(dog=dog, devices=[amd])
    for name, number in (("older", 0x780B1022), ("Intel", 0x1E228086)):
        res[f"watchdog {name}"] = Made(devices=[(*amd[:3], number, *amd[4:])])
    smbus = (0, 0x1F, 4, 0x34A38086, 0x02800003, 0x0C050030)
    for name, tco in (("off", 0), ("since 2018", 1), ("before 2018", 2)):
        res[f"watchdog of Intel {name}"] = Made(devices=[smbus], tco=tco)
    res["watchdog and devices"] = Made(devices=[*DEVICES, amd], scan=1, dog=2)
    return res


def results(path, wanted, ours):
    data, at, res = path.read_bytes(), 0, {}

    def number():
        nonlocal at
        at += 8
        return struct.unpack_from("<Q", data, at - 8)[0]

    def block():
        nonlocal at
        size = number()
        at += (size + 7) & -8
        return data[at-((size+7) & -8):][:size]

    def trace():
        raw = block()
        return [struct.unpack_from("<4I", raw, i) for i in range(0, len(raw), 16)]

    if ours:
        res["primitives"] = number()
    for name in wanted:
        r = res[name] = {"fail": block().decode(), "value": number(), "top": number(), "tables": number(),
                         "table bytes": block(), "calls": trace(), "exit": trace()}
        if ours:
            r["exit screen"] = block()
        r["screen"], r["hardware"] = block(), trace()
        if (HALT, 0, 0, 0) in r["exit"]:
            r["exit"] = r["exit"][:r["exit"].index((HALT, 0, 0, 0)) + 1]
    if at != len(data):
        raise ValueError(f"{path.name}: {len(data) - at} bytes left over")
    return res


def squares(case, colours):
    """What the screen buffer must be with these slot -> RRGGBB marks."""
    _, width, _, pitch, form = case.info
    px = [0x11111111] * (pitch * 64)
    for slot, rgb in colours.items():
        if width and width >= 64 + 32*slot:
            if not form:
                rgb = (rgb & 0xFF00) | (rgb & 255) << 16 | rgb >> 16
            for y in range(16, 40):
                at = y*pitch + width - 40 - 32*slot
                px[at:at+24] = [rgb] * 24
    return struct.pack(f"<{len(px)}I", *px)


def hardware(case):
    """The port and register accesses the rules ask for."""
    res, dog = [], case.v["dog"]
    devices = {b << 16 | d << 11 | f << 8: [i, c, k] for b, d, f, i, c, k in case.devices}

    def read(bdf, at):
        value = devices[bdf][{0: 0, 4: 1, 8: 2}[at]] if bdf in devices else NOWHERE
        res.extend([(OUT, 0xCF8, 0x80000000 | bdf | at, 0), (IN, 0xCFC, value, 0)])
        return value

    for bdf in range(0, 1 << 24, 256) if case.v["scan"] else ():
        number = read(bdf, 0)
        if number & 0xFFFF in (0xFFFF, 0x10EC):
            continue
        kind = read(bdf, 8) >> 8
        if kind in (0x0C0300, 0x0C0310, 0x0C0320) or number & 0xFFFF == 0x10DE and kind >> 8 == 0x200:
            command = read(bdf, 4)
            res += [(OUT, 0xCF8, 0x80000004 | bdf, 0), (OUT, 0xCFC, command & 0xFFFB, 0)]
            devices[bdf][1] = command & 0xFFFB
    if read(0x14 << 11, 0) == 0x790B1022:
        res.append((READ, DOG, dog, 0))
        if not dog & 8:
            stays = dog & 0x102 if dog & 0x100 else 0
            res += [(WRITE, DOG, dog, 0), (READ, DOG, dog & 5 | stays, 0), (WRITE, DOG, dog & 0x100, 0),
                    (WRITE, DOG + 4, 300, 0), (WRITE, DOG, dog & 0x100 | 1, 0),
                    (WRITE, DOG, dog & 0x100 | 0x81, 0),
                    # Only ours, since 30 Dec 2026: does it run? The log says "armed" only then.
                    (READ, DOG, dog & 0x100 | stays | 1, 0)]
    else:
        res += intel(case.v["tco"], read)
    return res


def intel(tco, read):
    """Only ours, since 1 Jan 2027: Intel's watchdog, where AMD's isn't there. 300 s are 2 x 250 steps."""
    res = []
    if read(0x1F << 11 | 4 << 8, 0) & 0xFFFF != 0x8086:
        if read(0x1F << 11, 0) & 0xFFFF == 0x8086:
            raise ValueError("no made-up case has the older chipset")
        return res
    read(0x1F << 11 | 4 << 8, 8)

    def config(at, value):
        res.extend([(OUT, 0xCF8, 0x8000FC00 | at, 0), (IN, 0xCFC, value, 0)])
    config(0x54, 0x100 if tco else 0)
    if not tco:
        return res
    config(0x50, 0x401)
    count, halt = 0x408, 0x800
    res += [(IN16, count, 0x1101, 0), (OUT16, count, 0x1001 | halt, 0)]
    if tco == 2:    # it can't be forbidden to reset: then it isn't known whether it may
        return res + [(IN16, count, 0x1000 | halt, 0)]
    return res + [(IN16, count, 0x1001 | halt, 0), (OUT16, count, 0x1000 | halt, 0), (IN16, count, 0x1000 | halt, 0),
                  (OUT16, 0x404, 8, 0), (OUT16, 0x406, 2, 0), (IN16, 0x412, 0x8004, 0), (OUT16, 0x412, 0x8000 | 250, 0),
                  (IN16, 0x412, 0x8000 | 250, 0), (OUT16, 0x400, 1, 0), (IN16, count, 0x1000 | halt, 0),
                  (OUT16, count, 0x1000, 0), (IN16, count, 0x1000, 0)]


def judge(name, case, c, ours):
    bad = []
    want = case.message()
    if case.own is not None:
        if want != case.own:
            bad.append(f"the test disagrees with itself: {want!r}")
    else:
        theirs = c["fail"]
        if theirs == "loader below 0x97000" and want.endswith(" below 0x97000"):
            theirs = want  # the C loader doesn't say which part of it
        elif c["value"] != ours["value"]:
            bad.append(f"the number: C {c['value']:#x}, Calico C {ours['value']:#x}")
        if theirs != ours["fail"]:
            bad.append(f"C stops with {theirs!r}, Calico C with {ours['fail']!r}")
        for key in ("top", "tables", "table bytes", "calls"):
            if c[key] != ours[key]:
                bad.append(f"{key}: C {str(c[key])[:60]}, Calico C {str(ours[key])[:60]}")
    if ours["fail"] != want:
        bad.append(f"stopped with {ours['fail']!r}, expected {want!r}")
    if not want:
        if ours["top"] != case.top():
            bad.append(f"top is {ours['top']:#x}")
        bad += identity(ours["table bytes"], case.top())
    dogs = [x for x in hardware(case) if x[0] == READ]
    if len(dogs) == 3 and c["hardware"]:
        c = dict(c, hardware=c["hardware"] + dogs[2:])  # the C loader doesn't look again
    elif not dogs and c["hardware"]:
        c = dict(c, hardware=c["hardware"] + hardware(case)[len(c["hardware"]):])  # nor for Intel's
    for key in ("exit", "screen", "hardware"):
        if c[key] != ours[key]:
            at = next((i for i, (x, y) in enumerate(zip(c[key], ours[key])) if x != y), "the end")
            bad.append(f"{key}: different from {at}")
    # Leaving, by the rules.
    v, steps = case.v, []
    for n in range(1, 5):
        steps.append((MAP, v["map_need"] + 16384, TABLES, 0))
        if v["map_bad"] and n >= v["map_bad"]:
            steps.append((HALT, 0, 0, 0))
            break
        steps.append((EXIT, 100 + n, 0, 0))
        if n > v["refuse"]:
            break
    else:
        steps.append((HALT, 0, 0, 0))
    if ours["exit"] != steps:
        bad.append(f"leaving went {ours['exit']}, expected {steps}")
    stuck = steps[-1][0] == HALT
    if v["map_bad"] != 1 and ours["exit screen"] != squares(case, {0: 0xFF0000} if stuck else {}):
        bad.append("the red mark")
    if ours["screen"] != squares(case, {} if v["covered"] else {1: 0xFFFFFF, 0: 0xFF00}):
        bad.append("the white and green marks")
    if ours["hardware"] != hardware(case):
        bad.append("device accesses are not what the rules ask for")
    return bad


def identity(raw, top):
    """Follow the tables as the processor does: each address must lead to itself."""
    gb = max(4, -(-top // GB))
    if len(raw) != 4096 * (2 + gb):
        return [f"{len(raw)} bytes of page tables"]
    t = struct.unpack(f"<{len(raw)//8}Q", raw)
    bad = []
    if t[0] != TABLES + 4096 | 3 or any(t[1:512]) or any(t[512+gb:1024]):
        bad.append("the first two tables")
    for i in range(gb):
        if t[512+i] != TABLES + 4096*(2+i) | 3:
            bad.append(f"the entry for GB {i}")
    if any(e != (i << 21 | 0x83) for i, e in enumerate(t[1024:])):
        bad.append("a 2 MB entry")
    return bad


def run_made_up(report):
    wanted = made_up()
    source, program = WORK / "exit.c", WORK / "exit"
    source.write_text(c_source((UEFI / "loader.c").read_text()))
    run("clang", "-O1", "-no-pie", "-fno-builtin", "-fno-strict-aliasing", "-fshort-wchar", "-w", "-I", UEFI,
        "-o", program, source)
    (WORK / "cases.bin").write_bytes(struct.pack("<Q", len(wanted)) + b"".join(c.pack() for c in wanted.values()))
    run(program, WORK / "cases.bin", WORK / "exit-c.bin")
    c = results(WORK / "exit-c.bin", wanted, False)
    disk, fd = WORK / "hand.raw", WORK / "hand.fd"
    disk.write_bytes(b"")
    with disk.open("r+b") as f:
        f.truncate(128 << 20)
    run("mkfs.fat", "-F", "16", "-n", "HANDTEST", disk)
    run("mmd", "-i", disk, "::/EFI", "::/EFI/BOOT")
    run("mcopy", "-i", disk, WORK / "exittest.EFI", "::/EFI/BOOT/BOOTX64.EFI")
    run("mcopy", "-i", disk, WORK / "cases.bin", "::/CASES.BIN")
    shutil.copy(FW / "OVMF_VARS.4m.fd", fd)
    fd.chmod(0o644)
    with efi_m4.Vm("exittest", disk, fd, Case(gpu=("-vga", "none"), memory=512)) as vm:
        if not vm.wait(90, lambda: re.search("HANDTEST|BootManagerMenuApp", vm.text())):
            raise RuntimeError(f"ExitTest did not finish: {vm.text()[-300:]!r}")
        if "HANDTEST DONE" not in vm.text():
            raise RuntimeError(f"ExitTest failed: {plain(vm.text())[-300:]!r}")
    run("mcopy", "-n", "-o", "-i", disk, "::/RESULT.BIN", WORK / "exit-calico.bin")
    ours = results(WORK / "exit-calico.bin", wanted, True)
    report("the assembler routines for ports, registers and tables",
           [f"check {ours['primitives']} failed"] if ours["primitives"] else [])
    before = report.failed
    for name, case in wanted.items():
        report(name, judge(name, case, c[name], ours[name]), True)
    print("ok  " if report.failed == before else "FAIL", f"{len(wanted)} made-up cases", flush=True)


# The assembler.

def symbols(log):
    return {name: int(rva, 16) for rva, name in re.findall(r"\b([0-9A-F]{8}) (\w+)", log)}


def disassemble(code, bits):
    path = WORK / "code.bin"
    path.write_bytes(code)
    text = subprocess.run(["objdump", "-D", "-w", "-b", "binary", "-m",
                           "i386:x86-64" if bits == 64 else "i386", "-M", "intel", str(path)],
                          check=True, capture_output=True, text=True).stdout
    return [(int(a, 16), re.sub(r"\s+", " ", i.split("#")[0]).strip())
            for a, i in re.findall(r"^\s*([0-9a-f]+):\t[0-9a-f ]+\t(.*)$", text, re.MULTILINE)]


FORMS_64 = """mov ds,eax; mov es,eax; mov ss,eax; mov fs,eax; mov gs,eax; mov ax,cs; mov ax,ds;
mov WORD PTR [rcx],ss; mov rax,cr0; mov rax,cr3; mov cr3,rax; mov rax,cr4; sgdt [rcx+0x8]; sidt [rcx+0x12];
lgdt [rcx]; lidt [rcx]; in eax,dx; out dx,eax; cli; sti; hlt; rdmsr; wrmsr; push 0x30; lea rcx,[START];
lea rax,[END]; push rax; rex.W retf"""
FORMS_32 = """mov ax,0x60; mov ds,eax; mov es,eax; mov ss,eax; mov fs,eax; mov gs,eax; mov ax,cs; mov eax,cr0;
mov cr0,eax; mov cr3,eax; mov cr4,eax; and eax,0x7fffffff; and eax,0xfffffeff; mov ecx,0xc0000080; rdmsr;
wrmsr; mov esp,0x7000; mov edx,DWORD PTR [esi+0x4]; lgdtd [ecx]; jmp NEAR; call BACK; push 0x20; push esi; retf"""


def listing(code, bits):
    """Instructions only, without where RIP-relative ones lead: rip_target checks that."""
    return [norm(re.sub(r"\[rip\+0x[0-9a-f]+\]", "[rip]", text)) for _, text in disassemble(code, bits)]


def rip_target(code, at, size):
    return at + size + struct.unpack_from("<i", code, at + size - 4)[0]


def norm(text):
    """objdump names the 16-bit register or the 32-bit one, and "lgdtd" for "lgdt", by version.
    Our assembler writes REX.W also where the processor doesn't need it, and objdump shows that."""
    text = re.sub(r"\bmov (\w\w),e?ax$", r"mov \1,ax", text) if re.match(r"mov [c-g]s|mov [es]s", text) else text
    text = re.sub(r"\bmov e?ax,([c-g]s|[es]s)$", r"mov ax,\1", text)
    text = re.sub(r"\b(lgdt|lidt|sgdt|sidt)d\b", r"\1", text)
    text = re.sub(r"rex.W (?!retf)", "", text)
    return re.sub(r"\b(rex.W retf|retfq)\b", "far return, 8 bytes", text)


def run_asm(report, logs):
    # Forms: a table of bytes that never runs.
    image, sym = (WORK / "forms.EFI").read_bytes(), symbols(logs["forms"])
    f64, f32, end = (sym[n] - 4096 + 512 for n in ("FORMS_64", "FORMS_32", "FORMS_END"))
    bad = []
    a, b = image[f64:f32], image[f32:end]
    want = [norm(x.strip()) for x in FORMS_64.replace("\n", " ").split(";")]
    got = listing(a, 64)
    places = [i for i, x in enumerate(got) if x.startswith("lea ")]
    at = [p for p, x in disassemble(a, 64) if x.startswith("lea ")]
    if [rip_target(a, p, 7) for p in at] != [0, len(a)]:
        bad.append(f"LEA leads to {[rip_target(a, p, 7) for p in at]}")
    for i in places:
        got[i] = want[i] if got[i].split(",")[0] == want[i].split(",")[0] else got[i]
    bad += [f"64-bit: {x!r} instead of {y!r}" for x, y in zip(got, want) if x != y]
    if len(got) != len(want):
        bad.append(f"64-bit: {got}")
    lines = disassemble(b, 32)
    got = [norm(x) for _, x in lines]
    want = [norm(x.strip()) for x in FORMS_32.replace("\n", " ").split(";")]
    near = next(p for p, x in lines if x == "push 0x20")
    for i, x in enumerate(got):
        if re.match("jmp|call", x) and want[i:i+1]:
            target = int(x.split()[1], 16)
            right = near if x.startswith("jmp") else (-len(a)) % (1 << 32)
            got[i] = want[i] if target == right and x[:3] == want[i][:3] else x
    bad += [f"32-bit: {x!r} instead of {y!r}" for x, y in zip(got, want) if x != y]
    if len(got) != len(want):
        bad.append(f"32-bit: {got}")
    report(f"assembler forms, {len(a)} bytes of 64-bit and {len(b)} of 32-bit code", bad)

    # The switch itself against tramp.S.
    image, sym = (WORK / "calico.EFI").read_bytes(), symbols(logs["calico"])
    lo, hi = (sym[n] - 4096 + 512 for n in ("LDR_SWITCH", "LDR_SWITCH_END"))
    ours = image[lo:hi]
    run("clang", "-target", "x86_64-unknown-windows", "-c", "-o", WORK / "tramp.o", UEFI / "tramp.S")
    o, bad = (WORK / "tramp.o").read_bytes(), []
    size, pos = struct.unpack_from("<II", o, o.index(b".text\0\0\0") + 16)
    c = o[pos:pos+size]
    if c not in (WORK / "c.EFI").read_bytes():
        bad.append("tramp.S isn't what the C loader has")
    halves = []
    for code in (ours, c):
        cut = code.index(b"\x48\xcb") + 2
        lines = disassemble(code[:cut], 64)
        lea = next(p for p, x in lines if x.startswith("lea "))
        if rip_target(code, lea, 7) != cut:
            bad.append("LEA doesn't lead to the 32-bit half")
        halves.append((listing(code[:cut], 64), listing(code[cut:], 32)))
    for bits, x, y in zip((64, 32), *halves):
        if x != y:
            bad.append(f"{bits}-bit half: {x} instead of {y}")
    for site in relocations(image):
        if lo <= site - 4096 + 512 + 7 and site - 4096 + 512 < hi:
            bad.append(f"a relocation inside, at {site:#x}")
    same = "the same bytes" if ours == c else f"{len(ours)} bytes, tramp.S {len(c)}"
    report(f"the switch to 32 bits has tramp.S's instructions ({same})", bad)


def relocations(image):
    at = image.index(b".reloc\0\0")
    size, _, _, pos = struct.unpack_from("<4I", image, at + 8)
    end = pos + size
    while pos < end:
        page, span = struct.unpack_from("<II", image, pos)
        for i in range(pos + 8, pos + span, 2):
            item, = struct.unpack_from("<H", image, i)
            if item:
                yield page + (item & 4095)
        pos += span


# Real starts.

def spin(kernel, letter):
    """The kernel, standing still at its 32-bit entry with nothing changed: jmp $."""
    data = bytearray(efi_m4.stop_kernel(kernel, letter))
    at = data.index(b"\xb0" + letter + b"\xe6\xe9\xeb\xfe")
    data[at:at+6] = b"\xeb\xfe\x90" + letter + b"\x90\x90"
    return bytes(data), at - 32


def registers(vm):
    text = vm.monitor("info registers").decode("latin-1")
    res = {n: int(v, 16) for n, v in re.findall(r"\b([ER]?[A-Z][A-Z0-9]{1,2}|EFER|EFL|RFL)=([0-9a-f]+)\b", text)}
    for name, *rest in re.findall(r"\b([C-G]S|SS|ES|LDT|TR) *=([0-9a-f]+) ([0-9a-f]+) ([0-9a-f]+) ([0-9a-f]+)", text):
        res[name] = tuple(int(x, 16) for x in rest)
    for name, *rest in re.findall(r"\b([GI]DT) *= *([0-9a-f]+) ([0-9a-f]+)", text):
        res[name] = tuple(int(x, 16) for x in rest)
    return res


def log_of(case):
    drive = efi_m4.Disks.drive(WORK / "disk.raw", case)
    return efi_m4.mtools("mtype", "-i", drive, "::/TOSLOAD.TXT").stdout.decode("latin-1")


LIVE = {
    "entry": Case("2", disk="removable"),
    "entry-picture": Case("1", disk="removable"),
    "entry-1024": Case("3", {"VIDEO.TXT": b"1024x768"}, "removable"),
    "entry-no-screen": Case("2", disk="removable", gpu=("-vga", "none")),
    "entry-old-data": Case("2", disk="removable", mock=(DIRTY, b"")),
    "entry-staged": Case("2", disk="removable", mock=(LOW | DIRTY, b"")),
    "entry-new": Case("2", {"TRYNEW": b"", "KernelNew.BIN.C": NEW}, "removable"),
    "stale-1": Case("2", disk="removable", mock=(STALE, b"")),
    "stale-3": Case("2", disk="removable", mock=(3*STALE | LOW, b"")),
}
# What the two compilers happen to leave behind. KStart32.HC writes them before it reads them.
LEFTOVER = {"EBX", "EBP", "EDI"}


def begin(vm, case):
    if not vm.wait(60, lambda: efi_m4.menu(vm)):
        raise RuntimeError(f"no menu: {plain(vm.text())[-300:]!r}")
    vm.keys(case.keys)


def arrive(name, case, disks, entries, loader):
    """Start one loader and read everything once the kernel stands at its first instruction."""
    disk, fd = WORK / "disk.raw", WORK / "vars.fd"
    disks.make(disk, case, loader)
    shutil.copy(FW / "OVMF_VARS.4m.fd", fd)
    fd.chmod(0o644)
    with efi_m4.Vm(f"{name}-{loader}", disk, fd, case) as vm:
        begin(vm, case)
        regs = {}

        def there():
            nonlocal regs
            regs = registers(vm)
            return regs.get("EIP") in entries and regs.get("CS", (0,))[0] == 0x20

        if not vm.wait(30, there):
            raise RuntimeError(f"{loader}: the kernel was not started: {plain(vm.text())[-200:]!r} {regs}")
        seen = {"regs": regs, "low": vm.memory(0, 16*MB), "port": vm.out(), "log": log_of(case),
                "screen": vm.screen()}
        if loader == "calico":
            seen["state"], seen["map"] = efi_m4.loader_state(vm, seen["log"])
            seen["copy"] = vm.memory(seen["state"]["kernel_at"], seen["state"]["kernel_size"])
        return seen


def corner(screen):
    """The marks: the top right 88x56 pixels."""
    if not screen:
        return None
    image = Image.open(io.BytesIO(screen)).convert("RGB")
    return image.crop((image.width - 88, 0, image.width, 56))


def ranges(where):
    res = []
    for i in where:
        if res and res[-1][1] == i:
            res[-1][1] = i + 1
        else:
            res.append([i, i + 1])
    return " ".join(f"{a:#x}-{b:#x}" for a, b in res[:12]) + (" ..." if len(res) > 12 else "")


def differ(a, b):
    """Places where two equally long dumps differ, a page at a time."""
    return [i for p in range(0, len(a), 4096) if a[p:p+4096] != b[p:p+4096]
            for i in range(p, min(p + 4096, len(a))) if a[i] != b[i]]


def compare_live(case, c, ours, switch):
    bad = []
    x, y = c["regs"], ours["regs"]
    for key in sorted(x.keys() | y.keys()):
        if x.get(key) != y.get(key) and key not in LEFTOVER:
            bad.append(f"{key}: C {x.get(key)}, Calico C {y.get(key)}")
    want = {"ESP": 0x7000, "CR3": 0, "CR4": 0, "EAX": 0, "ESI": y["EIP"], "GDT": (0x8020, 0x107F)}
    bad += [f"{k} is {y.get(k)}" for k, v in want.items() if y.get(k) != v]
    if y["CR0"] & 0x80000001 != 1 or y["EFL"] & 0x700 or y["EFER"] & 0x500:
        bad.append(f"CR0 {y['CR0']:#x}, flags {y['EFL']:#x}, EFER {y['EFER']:#x}")
    if y["CS"][:2] != (0x20, 0x7C20) or any(y[s][:3] != (0x60, 0, 0xFFFFFFFF) for s in ("DS", "ES", "SS", "FS", "GS")):
        bad.append("segments")
    state, kernel = ours["state"], 0x7C00
    top = state["low_top"]
    if any(ours["low"][MB:top]) or any(c["low"][MB:top]):
        bad.append("memory from 1 MB up is not zero")
    if case.mock and case.mock[0] & DIRTY and (top != 8*MB or "DIRTY\n" not in ours["port"]):
        bad.append(f"there was no old data up to {top:#x}")
    if c["low"][top:top+4096] != ours["low"][top:top+4096]:
        bad.append("the memory behind it differs")
    # The kernel's memory tables describe two slightly different maps, and the switch to 32 bits
    # has a few instructions in another encoding. All the rest must be equal.
    if ours["low"][0x1000:0x1000+len(switch)] != switch:
        bad.append("the switch isn't at 0x1000")
    may = {*range(kernel + 64, kernel + INFO), *range(kernel + PHYS, kernel + PHYS + 8),
           *range(0x1000, 0x1000 + len(switch))}
    # Since 31 December 2026 ours says in the mode that it knows Boot layout 1. The C loader doesn't.
    mode = kernel + INFO + 4
    if ours["low"][mode] == c["low"][mode] | 64:
        may.add(mode)
    where = [i for i in differ(c["low"][:top], ours["low"][:top]) if i not in may]
    if where:
        bad.append(f"low memory differs at {ranges(where)}")
    if state["staged"] != bool(case.mock and case.mock[0] & LOW):
        bad.append("staged is wrong")
    if state["staged"] and differ(ours["copy"], ours["low"][kernel:kernel+len(ours["copy"])]) == []:
        bad.append("nothing was written to the kernel after it was moved")
    if c["port"] != ours["port"]:
        bad.append(f"firmware calls: C {c['port']!r}, Calico C {ours['port']!r}")
    stale = case.mock[0] // STALE if case.mock else 0
    if case.mock and ours["port"].count("EXIT\n") != stale + 1:
        bad.append(f"ExitBootServices was called {ours['port'].count('EXIT')} times")
    a, b = corner(c["screen"]), corner(ours["screen"])
    if "none" not in case.gpu:
        if a.tobytes() != b.tobytes():
            bad.append("the marks on the screen differ")
        marks = b.getpixel((60, 28)), b.getpixel((28, 28))
        if (marks == ((0, 255, 0), (255, 255, 255))) != (case.keys != "1"):
            bad.append(f"the marks are {marks}")
    new = "KernelNew.BIN.C" in case.files
    for seen in (c, ours):
        if (seen["low"][kernel + 32 + y["EIP"] + 3:][:1] == b"N") != new:
            bad.append("the wrong kernel")
    log = [re.sub(r"0x[0-9A-F]{16}|\d+", "?", s["log"]) for s in (c, ours)]
    for part in ("CR3 ? GDT ? IDT ?", "Own page tables at ?", "Map buffer ?, exiting boot services."):
        if any(part.replace("CR3", "CR?") not in t and part not in t for t in log):
            bad.append(f"no {part!r} in the log")
    return bad


def terminal(report, disks):
    """Four stale keys: no way back and no way on. The red mark is all that can be shown."""
    name, case = "stale-4", Case("2", disk="removable", mock=(4*STALE, b""))
    disk, fd = WORK / "disk.raw", WORK / "vars.fd"
    disks.make(disk, case, "calico")
    shutil.copy(FW / "OVMF_VARS.4m.fd", fd)
    fd.chmod(0o644)
    bad = []
    with efi_m4.Vm(name, disk, fd, case) as vm:
        begin(vm, case)
        if not vm.wait(30, lambda: vm.out().count("EXIT\n") == 4):
            bad.append(f"ExitBootServices was called {vm.out().count('EXIT')} times")
        time.sleep(1)
        mark = corner(vm.screen()).getpixel((60, 28))
        if mark != (255, 0, 0):
            bad.append(f"the mark is {mark}")
        halted = "HLT=1" in vm.monitor("info registers").decode("latin-1")
        if not halted:
            bad.append("the processor isn't halted")
        if vm.out().count("EXIT\n") != 4 or "Halted." in vm.text():
            bad.append("it went on after the fourth refusal")
    report(name + " - halts with a red mark", bad)


class Gdb:
    """QEMU's debugger port, the few commands needed here."""

    def __init__(self, path):
        self.s = socket.socket(socket.AF_UNIX)
        self.s.settimeout(30)
        self.s.connect(str(path))
        self.buffer = b""
        self("?")

    def __call__(self, text, reply=True):
        body = text.encode()
        self.s.send(b"$" + body + b"#%02x" % (sum(body) & 255))
        return self.reply() if reply else None

    def reply(self):
        while not (m := re.search(rb"\$([^#]*)#..", self.buffer, re.DOTALL)):
            more = self.s.recv(65536)
            if not more:
                raise RuntimeError("the debugger port closed")
            self.buffer += more
        self.buffer = self.buffer[m.end():]
        self.s.send(b"+")
        return m[1].decode("latin-1")

    def run_to(self, address):
        """Go on until the instruction at ADDRESS is next."""
        self(f"Z1,{address:x},1")
        self("c")
        self(f"z1,{address:x},1")

    def interrupt(self):
        self.s.send(b"\x03")
        return self.reply()

    def close(self):
        self("D")
        self.s.close()


def gdb_case(*args, **kw):
    case = Case(*args, **kw)
    case.extra = (*case.extra, "-gdb", f"unix:{WORK}/vm/gdb,server=on,wait=off")
    return case


def pc(regs):
    return regs.get("RIP", regs.get("EIP"))


def steps(report, disks, entries):
    """One instruction at a time from the copy at 0x1000 to the kernel, both loaders."""
    case, ways = gdb_case("2", disk="removable", mock=(SLOW, b"")), {}
    try:
        for loader in ("c", "calico"):
            disk, fd = WORK / "disk.raw", WORK / "vars.fd"
            disks.make(disk, case, loader)
            shutil.copy(FW / "OVMF_VARS.4m.fd", fd)
            fd.chmod(0o644)
            with efi_m4.Vm(f"steps-{loader}", disk, fd, case) as vm:
                begin(vm, case)
                time.sleep(1)
                gdb = Gdb(vm.dir / "gdb")
                gdb.run_to(0x1000)
                way = [registers(vm)]
                while pc(way[-1]) not in entries and len(way) < 60:
                    gdb("s")
                    way.append(registers(vm))
                ways[loader] = way
    except (RuntimeError, OSError) as error:
        report("steps", [f"{loader}: {error}"])
        return
    bad = []
    for loader, way in ways.items():
        # (selector, long mode, paging) as they change on the way.
        modes = []
        for r in way:
            mode = r["CS"][0], r["EFER"] >> 10 & 1, r["CR0"] >> 31
            if mode not in modes[-1:]:
                modes.append(mode)
        if modes != [(modes[0][0], 1, 1), (0x30, 1, 1), (0x30, 0, 0), (0x20, 0, 0)]:
            bad.append(f"{loader}: modes {modes}")
        first = way[0]
        if first["RCX"] != 0x7C00 + 1036 or first["RDX"] & 0xFFFFFFFF not in entries or first["RFL"] & 0x200:
            bad.append(f"{loader}: arrives with RCX {first['RCX']:#x} RDX {first['RDX']:#x}")
    a, b = ([{k: v for k, v in r.items() if k[1:] in ("AX", "CX", "DX", "SI", "SP", "S", "IP") or k in ("CR0", "CR4", "EFER")}
             for r in ways[n][1:]] for n in ("c", "calico"))
    if len(a) != len(b):
        bad.append(f"C takes {len(a)} steps, Calico C {len(b)}")
    # Until ESI, EAX and EDX are written they are each compiler's own. So compare from LGDT on.
    for n, (x, y) in enumerate(zip(a, b), 1):
        keys = [k for k in x if n > 12 or k[1:] in ("SP", "S", "IP") or k in ("CR0", "CR4", "EFER")]
        keys = [k for k in keys if n > 1 or k != "RSP"]
        if any(x[k] != y.get(k) for k in keys if k not in ("RIP", "EIP")):
            bad.append(f"step {n}: " + ", ".join(f"{k} C {x[k]} Calico C {y.get(k)}" for k in keys if x[k] != y.get(k)))
    report(f"steps - {len(b)} instructions through both far returns", bad)


def watchdog(report, disks, entries, sym):
    """TRYNEW with the AMD device made up by the debugger: the real routines, order and values."""
    case = gdb_case("2", {"TRYNEW": b"", "KernelNew.BIN.C": NEW}, "removable", mock=(SLOW, b""))
    disk, fd = WORK / "disk.raw", WORK / "vars.fd"
    disks.make(disk, case, "calico")
    shutil.copy(FW / "OVMF_VARS.4m.fd", fd)
    fd.chmod(0o644)
    image = (WORK / "calico.EFI").read_bytes()
    seen, bad = [], []
    with efi_m4.Vm("watchdog", disk, fd, case) as vm:
        begin(vm, case)
        if not vm.wait(20, lambda: "stack 0x" in vm.text()):
            raise RuntimeError("no loader address")
        base = int(re.search(r"Loader at 0x(\w+)", plain(vm.text()))[1], 16)
        gdb = Gdb(vm.dir / "gdb")
        gdb.run_to(base + sym["LdrDogArm"])
        # The next port and register instructions, found by their bytes in the routines.
        first = sym["LDR_SWITCH"] - 96
        code, stops = image[first-4096+512:][:96], {}
        for what, start, instruction in (("out", b"\x8b\xc2\x8b\xd1", b"\xef"), ("in", b"\x8b\xd1", b"\xed"),
                                         ("read", b"", b"\x8b\x01"), ("write", b"", b"\x89\x11")):
            if code.count(start + instruction + b"\xc3") != 1:
                report("watchdog", [f"the routines aren't as expected: {code.hex()}"])
                return
            at = base + first + code.index(start + instruction + b"\xc3") + len(start)
            stops[at + len(instruction)] = what  # at RET: the values are still in registers
        for at in stops:
            gdb(f"Z1,{at:x},1")
        answers = {"in": [0x790B1022], "read": [2, 0, 1]}
        for _ in range(10):
            gdb("c")
            r = registers(vm)
            what = stops.get(pc(r))
            if not what:
                break
            if what in answers:
                value = answers[what].pop(0)
                gdb(f"P0={value.to_bytes(8, 'little').hex()}")
                seen.append((what, value))
            elif what == "out":
                seen.append((what, r["RDX"], r["RAX"]))
            else:
                seen.append((what, r["RCX"], r["RDX"] & 0xFFFFFFFF))
            here = pc(r)  # step over it, or it would stop at the same place again
            gdb(f"z1,{here:x},1")
            gdb("s")
            gdb(f"Z1,{here:x},1")
        for at in stops:
            gdb(f"z1,{at:x},1")
        gdb.close()

        def there():
            r = registers(vm)
            return r.get("EIP") in entries and r["CS"][0] == 0x20

        if not vm.wait(20, there):
            bad.append("the kernel was not started afterwards")
    want = [("out", 0xCF8, 0x8000A000), ("in", 0x790B1022), ("read", 2), ("write", DOG, 2), ("read", 0),
            ("write", DOG, 0), ("write", DOG + 4, 300), ("write", DOG, 1), ("write", DOG, 0x81), ("read", 1)]
    if seen != want:
        bad.append(f"accesses {seen}")
    report("watchdog - armed for 300 s with TRYNEW, on a device made up by the debugger", bad)


def devices(report, disks, entries):
    """Both loaders on a computer with USB controllers on two buses, every PCI access recorded."""
    seen = {}
    for loader in ("c", "calico"):
        case = Case("2", disk="fixed", extra=(
            "-device", "piix3-usb-uhci,addr=5", "-device", "pci-ohci,addr=6", "-device", "usb-ehci,addr=7",
            "-device", "ich9-usb-uhci1,addr=8", "-device", "qemu-xhci,addr=9", "-device", "rtl8139,addr=10",
            "-device", "e1000,addr=11", "-device", "pcie-pci-bridge,id=b1", "-device", "usb-ehci,bus=b1,addr=3",
            "-device", "pci-ohci,bus=b1,addr=4", "-trace", "pci_cfg_read", "-trace", "pci_cfg_write",
            "-trace", "memory_region_ops_write", "-D", str(WORK / "trace.log")))
        (WORK / "trace.log").unlink(missing_ok=True)
        arrive("devices", case, disks, entries, loader)
        text = (WORK / "trace.log").read_text("latin-1")
        lines = re.findall(r"(pci_cfg_\w+ .*|memory_region_ops_write .*(?:pci-conf-idx|pci-conf-data).*)", text)
        # The last scan starts at the last selection of register 0 of 0:0.0.
        idx = [i for i, x in enumerate(lines) if "0xcf8 value 0x80000000 " in x]
        lines = [re.sub(r"cpu \d+ |mr 0x\w+ |0x55\w+ ", "", x) for x in lines[idx[-1]:]]
        seen[loader] = lines
    (WORK / "trace.log").unlink()
    a, b, bad = seen["c"], seen["calico"], []
    if a != b:
        at = next((i for i, (x, y) in enumerate(zip(a, b)) if x != y), min(len(a), len(b)))
        bad.append(f"access {at} of {len(a)}/{len(b)}: C {a[at:at+2]}, Calico C {b[at:at+2]}")
    writes = [x for x in b if x.startswith("pci_cfg_write")]
    if len(writes) != 6 or len([x for x in b if "0xcf8" in x]) < 65536:
        bad.append(f"{len(b)} accesses, {len(writes)} device writes: {writes}")
    report(f"devices - {len(b)} PCI accesses the same, bus mastering off for {len(writes)} of 10", bad)


# The whole system.

class Full:
    """The image with the Calico C loader, just compiled, in both places a loader is. With MOCK the loader is
    started through MockFw.HC. FILES go to C:, the volume the firmware takes first."""

    def __init__(self, image, mock=None, files=None):
        self.disk = WORK / "full.raw"
        run("cp", "--sparse=always", "--reflink=auto", image, self.disk)
        self.case = gdb_case("1", disk="fixed", memory=2048)
        files = dict(files or {})
        drives = [f"{self.disk}@@{at}" for at in (C_DRIVE, efi_m4.ESP)]
        self.old = self.read(drives[0], "Kernel.BIN.C").replace(b"CALICOS-DEV-USB!", b"CALICOS-DEV-SATA")
        files["Kernel.BIN.C"] = self.old
        for drive in drives:
            assert self.read(drive, "EFI/BOOT/BOOTX64.EFI"), "the image has no loader here"
            boot = {"EFI/BOOT/BOOTX64.EFI": (WORK / "calico.EFI").read_bytes()}
            if mock is not None:
                boot = {"EFI/BOOT/BOOTX64.EFI": (WORK / "mock.EFI").read_bytes(),
                        "LOADER.EFI": (WORK / "calico.EFI").read_bytes(), "MOCK.BIN": bytes([mock, 0, 0, 0])}
            for name, data in {**files, **boot}.items():
                (WORK / "file").write_bytes(data)
                run("mcopy", "-o", "-i", drive, WORK / "file", f"::/{name}")
        self.drive = drives[0]
        self.fd = WORK / "full.fd"
        shutil.copy(FW / "OVMF_VARS.4m.fd", self.fd)
        self.fd.chmod(0o644)

    @staticmethod
    def read(drive, name):
        done = efi_m4.mtools("mtype", "-i", drive, f"::/{name}")
        return done.stdout if not done.returncode else None

    def up(self, vm, entry, kernel, staged):
        """From the menu to the desktop. Returns what is wrong."""
        seen = len(vm.text())
        if not vm.wait(60, lambda: efi_m4.menu(vm, seen)):
            return [f"no menu: {plain(vm.text())[-200:]!r}"]
        gdb = Gdb(vm.dir / "gdb")
        gdb(f"Z1,{0x7C20 + entry:x},1")
        gdb("c", False)
        vm.keys("1")
        gdb.reply()
        regs, bad = registers(vm), []
        if regs.get("EIP") != entry or regs["CS"][0] != 0x20:
            bad.append(f"stopped somewhere else: {regs}")
        # Which loader was it? Its code is still in memory, where the log says.
        log = self.read(self.drive, "TOSLOAD.TXT").decode("latin-1")
        base = int(re.search(r"Loader at 0x(\w+)", log)[1], 16)
        code = (WORK / "calico.EFI").read_bytes()[512:]
        at = code.index(b"\x0f\x20\xd8")
        if vm.memory(base + 4096 + at - 64, 128) != code[at-64:at+64]:  # no address in there
            bad.append("the loader in memory is not the Calico C one")
        if code[at-64:at+64] in (WORK / "c.EFI").read_bytes():
            bad.append("that code doesn't tell the loaders apart")
        if ("kernel goes there after exit" in log) != staged:
            bad.append("staged is wrong")
        at = kernel.index(b"KREV-")
        if vm.memory(0x7C00 + at, 24) != kernel[at:at+24]:
            bad.append("another kernel was started")
        gdb(f"z1,{0x7C20 + entry:x},1")
        gdb.close()

        def desktop():
            raw = vm.screen()
            return raw and is_desktop(Image.open(io.BytesIO(raw)).convert("RGB"))

        if not vm.wait(60, desktop):
            bad.append("no desktop")
        return bad

    def vm(self, name):
        return efi_m4.Vm(name, self.disk, self.fd, self.case, reboot=True)


def full(report, image, entries, wanted):
    entry = entries[0]
    for name, mock in (("desktop", None), ("desktop-staged", LOW)):
        if name in wanted:
            system = Full(image, mock)
            with system.vm(name) as vm:
                report(name + " - Calico C loader to the desktop", system.up(vm, entry, system.old, mock == LOW))
    if "try-new" in wanted:
        system = Full(image)
        at = system.old.index(b"KREV-")
        new = system.old[:at] + b"KREV-NEW" + system.old[at+8:]
        for name, data in (("TRYNEW", b""), ("KernelNew.BIN.C", new)):
            (WORK / "file").write_bytes(data)
            run("mcopy", "-o", "-i", system.drive, WORK / "file", f"::/{name}")
        with system.vm("try-new") as vm:
            bad = [f"new kernel: {b}" for b in system.up(vm, entry, new, False)]
            if system.read(system.drive, "TRYNEW") is not None:
                bad.append("TRYNEW is still there")
            vm.monitor("system_reset")
            bad += [f"after the reset: {b}" for b in system.up(vm, entry, system.old, False)]
        report("try-new - the new kernel once, then the old one again", bad)
    (WORK / "full.raw").unlink(missing_ok=True)


def build(image):
    """Compile the Calico C files in CalicOS and the C loader here. The kernel is the image's."""
    here = Path(__file__).parent / "uefi"
    names = {"exittest": "ExitTest.HC", "mock": "MockFw.HC", "forms": "AsmForms.HC"}
    jobs = [("calico", "::/Temp/LdrText.HC", "efi_main"), ("exittest", "::/Temp/ExitTest.HC", "efi_main"),
            ("mock", "::/Temp/MockFw.HC", "EFI_MAIN"), ("forms", "::/Temp/AsmForms.HC", "efi_main")]
    for name, (code, log) in compile_jobs(image, WORK, jobs, efi_m4.text_loader() +
                                         [(here / n, f"::/Temp/{n}") for n in names.values()]).items():
        if code != 0:
            sys.exit(f"{name} did not compile ({code}): {log[-1500:]}")
        (WORK / f"{name}.log").write_text(log)
        print("ok   compile", name, "-", check((WORK / f"{name}.EFI").read_bytes()), flush=True)
    efi_m4.c_loader(WORK / "c.EFI")
    run("mcopy", "-n", "-o", "-i", f"{image}@@{efi_m4.ESP}", "::/Kernel.BIN.C", WORK / "kernel.bin")
    (WORK / "image").write_text(str(image))
    (WORK / "guest.raw").unlink(missing_ok=True)


PARTS = ("asm", "made-up", *LIVE, "stale-4", "steps", "watchdog", "devices", "desktop", "desktop-staged", "try-new")


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("image", type=Path, nargs="?")
    parser.add_argument("--again", action="store_true", help="use the files compiled last time")
    parser.add_argument("--only", help="names of parts, with commas: " + ", ".join(PARTS))
    args = parser.parse_args()
    if args.again == bool(args.image):
        parser.error("give an image or --again")
    efi_m4.need_clang()
    wanted = args.only.split(",") if args.only else PARTS
    if unknown := set(wanted) - set(PARTS):
        parser.error(f"unknown parts: {unknown}")
    efi_m4.WORK = WORK
    if args.image:
        shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True, exist_ok=True)
    begun, report = time.time(), Report()
    if args.image:
        build(args.image.resolve())
    image = Path((WORK / "image").read_text())
    logs = {n: (WORK / f"{n}.log").read_text() for n in ("calico", "forms")}
    if "asm" in wanted:
        run_asm(report, logs)
    if "made-up" in wanted:
        run_made_up(report)
    kernel = (WORK / "kernel.bin").read_bytes()
    loaders = {n: (WORK / f"{n}.EFI").read_bytes() for n in ("c", "calico", "mock")}
    disks = efi_m4.Disks(kernel, loaders)
    disks.kernels[b"K"], entry = spin(kernel, b"K")
    disks.kernels[b"N"], _ = spin(kernel, b"N")
    entries, sym = [entry], symbols(logs["calico"])
    switch = loaders["calico"][sym["LDR_SWITCH"]-4096+512:sym["LDR_SWITCH_END"]-4096+512]
    for name, case in LIVE.items():
        if name in wanted:
            try:
                c, ours = (arrive(name, case, disks, entries, n) for n in ("c", "calico"))
                report(name, compare_live(case, c, ours, switch))
            except RuntimeError as error:
                report(name, [str(error)])
    if "stale-4" in wanted:
        terminal(report, disks)
    if "steps" in wanted:
        steps(report, disks, entries)
    if "watchdog" in wanted:
        watchdog(report, disks, entries, sym)
    if "devices" in wanted:
        devices(report, disks, entries)
    full(report, image, entries, wanted)
    print(f"{report.failed} of {report.count} failed" if report.failed else f"all {report.count} passed",
          f"in {time.time()-begun:.0f} s")
    for path in (*WORK.glob("*.raw"), *WORK.glob("*.fd")):
        path.unlink()
    shutil.rmtree(WORK / "vm", ignore_errors=True)
    return bool(report.failed)


if __name__ == "__main__":
    sys.exit(main())

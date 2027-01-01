#!/usr/bin/env python3
"""A small RISC-V machine in Python: enough of RV64IMAD to run the first CalicOS boot programs
and what the code generator makes, without QEMU. It is a test tool, not an emulator to rely on: QEMU is the judge (tools/tests/riscv_vm.py starts it when it is installed).

Written from the RISC-V Instruction Set Manual, Volume I, and the SBI specification
(https://github.com/riscv-non-isa/riscv-sbi-doc): "ecall" is answered as OpenSBI would.
  console: the old putchar (extension 1) and the debug console (extension 0x4442434E)
  system reset (extension 0x53525354) stops the machine
F64 instructions (D): only those the code generator uses, and only with the rounding it asks
for. They stop the machine unless the program has switched the F64 registers on in sstatus,
as real hardware would. Atomic instructions (A): one processor, so they always succeed.
Memory starts at 0x80000000, like QEMU's "virt" board. A 16550 serial port is at 0x10000000.
"""
import math
import struct
from fractions import Fraction

M64 = (1 << 64) - 1
RAM, UART = 0x80000000, 0x10000000


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


class Stop(Exception):
    pass


def f2b(f):
    return struct.unpack("<Q", struct.pack("<d", f))[0]


def b2f(b):
    return struct.unpack("<d", struct.pack("<Q", b & M64))[0]


NAN = 0x7FF8000000000000


def fdiv(a, b):
    if math.isnan(a) or math.isnan(b):
        return math.nan
    if b == 0:
        if a == 0:
            return math.nan
        return math.copysign(math.inf, a) * math.copysign(1, b)
    if math.isinf(a) and math.isinf(b):
        return math.nan
    return a / b


def fused(a, b, c):
    """-(a*b)+c, rounded once."""
    if not (math.isfinite(a) and math.isfinite(b) and math.isfinite(c)):
        return -(a * b) + c
    r = Fraction(c) - Fraction(a) * Fraction(b)
    if r == 0:
        return -(a * b) + c             # the sign of a zero
    try:
        return float(r)
    except OverflowError:
        return math.inf if r > 0 else -math.inf


class Machine:
    def __init__(self, image=b"", at=0x80200000, size=4 << 20, dbcn=True):
        self.mem = bytearray(size)
        self.x = [0] * 32
        self.f = [0] * 32           # the bits of each F64 register
        self.csr = {}
        self.resv = None            # address an lr has reserved
        self.pc = at
        self.out = bytearray()      # what the program printed
        self.uart = bytearray()     # the part that went straight to the serial port
        self.calls = []             # (extension, function) of each ecall
        self.dbcn = dbcn            # False: firmware without the debug console
        self.steps = 0
        self.seen = set()           # every instruction word that ran
        self.load(image, at)
        self.x[10], self.x[11] = 0, RAM + size - 0x10000   # hart 0, "device tree"

    def load(self, data, at):
        self.mem[at - RAM:at - RAM + len(data)] = data

    def read(self, addr, n):
        if UART <= addr < UART + 8:
            return 0x60 if addr == UART + 5 else 0      # always ready to send
        a = addr - RAM
        if a < 0 or a + n > len(self.mem):
            raise Stop(f"read outside memory at {addr:#x}, pc {self.pc:#x}")
        return int.from_bytes(self.mem[a:a + n], "little")

    def write(self, addr, n, v):
        if addr == UART and n == 1:
            self.out.append(v & 255)
            self.uart.append(v & 255)
            return
        if UART < addr < UART + 8:
            return
        a = addr - RAM
        if a < 0 or a + n > len(self.mem):
            raise Stop(f"write outside memory at {addr:#x}, pc {self.pc:#x}")
        self.mem[a:a + n] = (v & ((1 << 8 * n) - 1)).to_bytes(n, "little")

    def ecall(self):
        x = self.x
        ext, fun = x[17], x[16]
        self.calls.append((ext, fun))
        err, val = -2, 0                              # SBI_ERR_NOT_SUPPORTED
        if ext == 1:                                  # legacy console putchar: result in a0 only
            self.out.append(x[10] & 255)
            x[10] = 0
            return
        if ext == 0x10:                               # base
            err = 0
            if fun == 0:
                val = 2 << 24                         # SBI 2.0
            elif fun == 3:                            # probe
                val = int(x[10] in (1, 0x10, 0x53525354) or (x[10] == 0x4442434E and self.dbcn))
        elif ext == 0x4442434E and self.dbcn:
            if fun == 0:                              # write: a0 bytes at a1 (a2: high half)
                data = bytes(self.read(x[11] + i, 1) for i in range(x[10]))
                self.out += data
                err, val = 0, len(data)
            elif fun == 2:                            # write one byte
                self.out.append(x[10] & 255)
                err = 0
        elif ext == 0x53525354 and fun == 0:
            raise Stop("reset")
        x[10], x[11] = err & M64, val & M64

    def float(self, w, op, rd, f3, rs1, rs2, f7):
        """D instructions. Returns a value for x[rd], or None after writing f[rd]."""
        bad = Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
        if not self.csr.get(0x100, 0) & 0x6000:
            raise Stop(f"F64 instruction {w:08x} at {self.pc:#x} with the F64 registers switched off")
        f = self.f
        a, b = b2f(f[rs1]), b2f(f[rs2])
        if op == 0x4B:                               # fnmsub.d
            if f7 & 3 != 1 or f3 != 7:
                raise bad
            f[rd] = f2b(fused(a, b, b2f(f[w >> 27])))
            return None
        if f7 in (0x01, 0x05, 0x09, 0x0D):           # fadd fsub fmul fdiv
            if f3 != 7:
                raise bad
            try:
                r = {1: lambda: a + b, 5: lambda: a - b, 9: lambda: a * b, 13: lambda: fdiv(a, b)}[f7]()
            except OverflowError:
                r = math.inf
            f[rd] = f2b(r) if not math.isnan(r) else NAN
        elif f7 == 0x2D and rs2 == 0 and f3 == 7:    # fsqrt
            f[rd] = f2b(math.sqrt(a)) if a >= 0 else (f[rs1] if a == 0 else NAN)
        elif f7 == 0x11 and f3 < 3:                  # fsgnj, fsgnjn, fsgnjx
            sign = f[rs2] >> 63
            sign = (sign, sign ^ 1, sign ^ f[rs1] >> 63)[f3]
            f[rd] = f[rs1] & (M64 >> 1) | sign << 63
        elif f7 == 0x51 and f3 < 3:                  # fle, flt, feq
            if math.isnan(a) or math.isnan(b):
                return 0
            return int((a <= b, a < b, a == b)[f3])
        elif f7 == 0x61 and rs2 == 2 and f3 == 1:    # fcvt.l.d, towards zero
            if math.isnan(a) or a >= 2.0 ** 63:
                return (1 << 63) - 1
            if a < -2.0 ** 63:
                return 1 << 63
            return int(a)
        elif f7 == 0x69 and rs2 == 2 and f3 == 7:    # fcvt.d.l
            f[rd] = f2b(float(sx(self.x[rs1], 64)))
        elif f7 == 0x79 and rs2 == 0 and f3 == 0:    # fmv.d.x
            f[rd] = self.x[rs1]
        elif f7 == 0x71 and rs2 == 0 and f3 == 0:    # fmv.x.d
            return f[rs1]
        else:
            raise bad
        return None

    def atomic(self, w, f3, addr, b, f5):
        """A instructions on 4 or 8 bytes. The address must be a multiple of the size."""
        n = 1 << f3
        if addr % n:
            raise Stop(f"atomic instruction {w:08x} at {self.pc:#x} on the odd address {addr:#x}")
        old = sx(self.read(addr, n), 8 * n)
        if f5 == 2:                                  # lr
            self.resv = addr
            return old
        if f5 == 3:                                  # sc
            if self.resv != addr:
                return 1
            self.resv = None
            self.write(addr, n, b)
            return 0
        sb = sx(b, 8 * n)
        new = {0: old + sb, 1: sb, 4: old ^ sb, 8: old | sb, 12: old & sb}.get(f5)
        if new is None:
            raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
        self.write(addr, n, new)
        return old

    def step(self):
        x = self.x
        w = self.read(self.pc, 4)
        self.seen.add(w)
        op, rd, f3, rs1, rs2, f7 = w & 127, w >> 7 & 31, w >> 12 & 7, w >> 15 & 31, w >> 20 & 31, w >> 25
        a, b = x[rs1], x[rs2]
        imm_i = sx(w >> 20, 12)
        nxt, res = self.pc + 4, None
        if op == 0x37:
            res = sx(w & 0xFFFFF000, 32)
        elif op == 0x17:
            res = self.pc + sx(w & 0xFFFFF000, 32)
        elif op == 0x6F:
            off = sx((w >> 31) << 20 | (w >> 12 & 0xFF) << 12 | (w >> 20 & 1) << 11 | (w >> 21 & 0x3FF) << 1, 21)
            res, nxt = nxt, self.pc + off
        elif op == 0x67 and f3 == 0:
            res, nxt = nxt, (a + imm_i) & ~1
        elif op == 0x63:
            off = sx((w >> 31) << 12 | (w >> 7 & 1) << 11 | (w >> 25 & 63) << 5 | (w >> 8 & 15) << 1, 13)
            sa, sb = sx(a, 64), sx(b, 64)
            take = {0: a == b, 1: a != b, 4: sa < sb, 5: sa >= sb, 6: a < b, 7: a >= b}.get(f3)
            if take is None:
                raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
            if take:
                nxt = self.pc + off
        elif op == 0x03:
            n = 1 << (f3 & 3)
            v = self.read((a + imm_i) & M64, n)
            if f3 == 7:
                raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
            res = v if f3 & 4 else sx(v, 8 * n)
        elif op == 0x23 and f3 < 4:
            self.write((a + sx((w >> 25) << 5 | rd, 12)) & M64, 1 << f3, b)
        elif op in (0x13, 0x1B, 0x33, 0x3B):
            word = op in (0x1B, 0x3B)
            if op in (0x13, 0x1B):
                b, f7 = imm_i & M64, (w >> 25 if f3 in (1, 5) else 0)
                if f3 in (1, 5) and not word:
                    f7 &= ~1                       # bit 25 is part of a 64-bit shift distance
            bits = 32 if word else 64
            mask = (1 << bits) - 1
            sh = b & (bits - 1)
            if f7 == 1 and op in (0x33, 0x3B):      # M
                sa, sb = sx(a, bits), sx(b, bits)
                ua, ub = a & mask, b & mask
                if f3 == 0:
                    res = sa * sb
                elif f3 == 1 and not word:
                    res = sa * sb >> 64
                elif f3 == 2 and not word:
                    res = sa * ub >> 64
                elif f3 == 3 and not word:
                    res = ua * ub >> 64
                elif f3 == 4:
                    res = -1 if sb == 0 else (abs(sa) // abs(sb)) * (1 if (sa < 0) == (sb < 0) else -1)
                elif f3 == 5:
                    res = mask if ub == 0 else ua // ub
                elif f3 == 6:
                    res = sa if sb == 0 else (abs(sa) % abs(sb)) * (-1 if sa < 0 else 1)
                elif f3 == 7:
                    res = ua if ub == 0 else ua % ub
                else:
                    raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
            elif f3 == 0:
                res = a - b if f7 == 0x20 and op in (0x33, 0x3B) else a + b
            elif f3 == 1:
                res = a << sh
            elif f3 == 2 and not word:
                res = int(sx(a, 64) < sx(b, 64))
            elif f3 == 3 and not word:
                res = int(a < b)
            elif f3 == 4 and not word:
                res = a ^ b
            elif f3 == 5:
                res = sx(a, bits) >> sh if f7 == 0x20 else (a & mask) >> sh
            elif f3 == 6 and not word:
                res = a | b
            elif f3 == 7 and not word:
                res = a & b
            else:
                raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
            if word:
                res = sx(res, 32)
        elif op == 0x0F:
            pass                                    # fence, fence.i
        elif op == 0x73:
            if w == 0x73:
                self.ecall()
            elif w == 0x10500073:
                raise Stop("wfi")
            elif f3 in (1, 2, 3, 5, 6, 7):
                n, old = w >> 20, self.csr.get(w >> 20, 0)
                if n == 0xC01:
                    old = self.steps                # time: it only has to go forward
                src = rs1 if f3 & 4 else a
                if f3 & 3 == 1:
                    self.csr[n] = src
                elif rs1:
                    self.csr[n] = old | src if f3 & 3 == 2 else old & ~src
                res = old
            else:
                raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
        elif op in (0x53, 0x4B):
            res = self.float(w, op, rd, f3, rs1, rs2, f7)
        elif op == 0x2F and f3 in (2, 3):
            res = self.atomic(w, f3, a, b, f7 >> 2)
        else:
            raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
        if res is not None and rd:
            x[rd] = res & M64
        self.pc = nxt & M64
        self.steps += 1

    def run(self, limit=1000000):
        """Run until the program stops itself. Returns why: "reset", "wfi", "limit" or an error."""
        try:
            while self.steps < limit:
                self.step()
        except Stop as why:
            return str(why)
        return "limit"


if __name__ == "__main__":
    import sys
    m = Machine(open(sys.argv[1], "rb").read())
    why = m.run()
    sys.stdout.write(m.out.decode("latin-1"))
    print(f"[stopped: {why}, {m.steps} instructions]")

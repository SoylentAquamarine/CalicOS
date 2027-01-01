#!/usr/bin/env python3
"""A small RISC-V machine in Python: enough of RV64IM to run the first CalicOS boot programs
without QEMU. It is a test tool, not an emulator to rely on: QEMU is the judge (tools/tests/riscv_vm.py starts it when it is installed).

Written from the RISC-V Instruction Set Manual, Volume I, and the SBI specification
(https://github.com/riscv-non-isa/riscv-sbi-doc): "ecall" is answered as OpenSBI would.
  console: the old putchar (extension 1) and the debug console (extension 0x4442434E)
  system reset (extension 0x53525354) stops the machine
Memory starts at 0x80000000, like QEMU's "virt" board. A 16550 serial port is at 0x10000000.
"""
M64 = (1 << 64) - 1
RAM, UART = 0x80000000, 0x10000000


def sx(v, bits):
    v &= (1 << bits) - 1
    return v - (1 << bits) if v >> (bits - 1) else v


class Stop(Exception):
    pass


class Machine:
    def __init__(self, image=b"", at=0x80200000, size=4 << 20, dbcn=True):
        self.mem = bytearray(size)
        self.x = [0] * 32
        self.csr = {}
        self.pc = at
        self.out = bytearray()      # what the program printed
        self.uart = bytearray()     # the part that went straight to the serial port
        self.calls = []             # (extension, function) of each ecall
        self.dbcn = dbcn            # False: firmware without the debug console
        self.steps = 0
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

    def step(self):
        x = self.x
        w = self.read(self.pc, 4)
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
                src = rs1 if f3 & 4 else a
                if f3 & 3 == 1:
                    self.csr[n] = src
                elif rs1:
                    self.csr[n] = old | src if f3 & 3 == 2 else old & ~src
                res = old
            else:
                raise Stop(f"unknown instruction {w:08x} at {self.pc:#x}")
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

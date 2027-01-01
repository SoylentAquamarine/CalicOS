#!/usr/bin/env python3
"""A second RISC-V assembler, in Python, to check the Calico C one (src/System/Compiler/RiscV.HC).

It is written from the specification, not from the Calico C source and not from a toolchain:
  The RISC-V Instruction Set Manual, Volume I (unprivileged), chapters "RV32I", "RV64I",
  "Zicsr", "Zifencei", "M", "A", "D" and the instruction listings "RV32/64G Instruction Set
  Listings"; Volume II (privileged) for sret, mret, wfi, sfence.vma and the CSR numbers.
  https://riscv.org/specifications/ratified/

The two programs share nothing but the text they read. Where they give the same 32 bits, one
mistake would have to be made twice in two languages. tools/tests/test_riscv.py also compares
this file with LLVM's assembler (llvm-mc) where that is installed.

Limits, the same as in RiscV.HC: a line has at most 255 characters, a name at most 31.

Syntax: one instruction a line, "#" or "//" starts a comment, "name:" is a label, registers by
number (x5, f3) or by their usual names (t0, ft3). A branch or jump goes to a label, or to a
number, which is the distance in bytes from the instruction itself.
"""
import re
import struct

XREG = ("zero ra sp gp tp t0 t1 t2 s0 s1 a0 a1 a2 a3 a4 a5 a6 a7 "
        "s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 t3 t4 t5 t6").split()
FREG = ("ft0 ft1 ft2 ft3 ft4 ft5 ft6 ft7 fs0 fs1 fa0 fa1 fa2 fa3 fa4 fa5 fa6 fa7 "
        "fs2 fs3 fs4 fs5 fs6 fs7 fs8 fs9 fs10 fs11 ft8 ft9 ft10 ft11").split()
ROUND = {"rne": 0, "rtz": 1, "rdn": 2, "rup": 3, "rmm": 4, "dyn": 7}
CSR = {"fflags": 0x001, "frm": 0x002, "fcsr": 0x003, "cycle": 0xC00, "time": 0xC01, "instret": 0xC02,
       "sstatus": 0x100, "sie": 0x104, "stvec": 0x105, "scounteren": 0x106, "sscratch": 0x140,
       "sepc": 0x141, "scause": 0x142, "stval": 0x143, "sip": 0x144, "satp": 0x180,
       "mstatus": 0x300, "misa": 0x301, "medeleg": 0x302, "mideleg": 0x303, "mie": 0x304,
       "mtvec": 0x305, "mcounteren": 0x306, "mscratch": 0x340, "mepc": 0x341, "mcause": 0x342,
       "mtval": 0x343, "mip": 0x344, "mvendorid": 0xF11, "marchid": 0xF12, "mimpid": 0xF13,
       "mhartid": 0xF14}


class AsmError(Exception):
    pass


def xreg(s):
    s = s.strip()
    if s in XREG:
        return XREG.index(s)
    if s == "fp":
        return 8
    m = re.fullmatch(r"x(\d+)", s)
    if m and int(m[1]) < 32 and (m[1] == "0" or m[1][0] != "0"):
        return int(m[1])
    raise AsmError(f"no register: {s}")


def freg(s):
    s = s.strip()
    if s in FREG:
        return FREG.index(s)
    m = re.fullmatch(r"f(\d+)", s)
    if m and int(m[1]) < 32 and (m[1] == "0" or m[1][0] != "0"):
        return int(m[1])
    raise AsmError(f"no F64 register: {s}")


def num(s):
    s = s.strip()
    m = re.fullmatch(r"(-?)(?:0[xX]([0-9a-fA-F]+)|(\d+))", s)
    if not m:
        raise AsmError(f"no number: {s}")
    v = int(m[2], 16) if m[2] else int(m[3])
    return -v if m[1] else v


def fits(v, bits):
    return -(1 << (bits - 1)) <= v < (1 << (bits - 1))


def enc_r(op, f3, f7, rd, rs1, rs2):
    return f7 << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op


def enc_i(op, f3, rd, rs1, imm):
    if not fits(imm, 12):
        raise AsmError(f"number {imm} doesn't fit in 12 bits")
    return (imm & 0xFFF) << 20 | rs1 << 15 | f3 << 12 | rd << 7 | op


def enc_s(op, f3, rs1, rs2, imm):
    if not fits(imm, 12):
        raise AsmError(f"number {imm} doesn't fit in 12 bits")
    imm &= 0xFFF
    return (imm >> 5) << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 | (imm & 31) << 7 | op


def enc_b(op, f3, rs1, rs2, off):
    if off & 1 or not fits(off, 13):
        raise AsmError(f"branch distance {off}")
    off &= 0x1FFF
    return ((off >> 12) << 31 | (off >> 5 & 63) << 25 | rs2 << 20 | rs1 << 15 | f3 << 12 |
            (off >> 1 & 15) << 8 | (off >> 11 & 1) << 7 | op)


def enc_u(op, rd, imm):
    if not 0 <= imm < 1 << 20:
        raise AsmError(f"number {imm} doesn't fit in 20 bits")
    return imm << 12 | rd << 7 | op


def enc_j(op, rd, off):
    if off & 1 or not fits(off, 21):
        raise AsmError(f"jump distance {off}")
    off &= 0x1FFFFF
    return ((off >> 20) << 31 | (off >> 1 & 0x3FF) << 21 | (off >> 11 & 1) << 20 |
            (off >> 12 & 0xFF) << 12 | rd << 7 | op)


# name: (opcode, funct3, funct7). From the instruction listings.
R_TYPE = {"add": (0x33, 0, 0), "sub": (0x33, 0, 0x20), "sll": (0x33, 1, 0), "slt": (0x33, 2, 0),
          "sltu": (0x33, 3, 0), "xor": (0x33, 4, 0), "srl": (0x33, 5, 0), "sra": (0x33, 5, 0x20),
          "or": (0x33, 6, 0), "and": (0x33, 7, 0),
          "addw": (0x3B, 0, 0), "subw": (0x3B, 0, 0x20), "sllw": (0x3B, 1, 0), "srlw": (0x3B, 5, 0),
          "sraw": (0x3B, 5, 0x20),
          "mul": (0x33, 0, 1), "mulh": (0x33, 1, 1), "mulhsu": (0x33, 2, 1), "mulhu": (0x33, 3, 1),
          "div": (0x33, 4, 1), "divu": (0x33, 5, 1), "rem": (0x33, 6, 1), "remu": (0x33, 7, 1),
          "mulw": (0x3B, 0, 1), "divw": (0x3B, 4, 1), "divuw": (0x3B, 5, 1), "remw": (0x3B, 6, 1),
          "remuw": (0x3B, 7, 1)}
I_TYPE = {"addi": (0x13, 0), "slti": (0x13, 2), "sltiu": (0x13, 3), "xori": (0x13, 4), "ori": (0x13, 6),
          "andi": (0x13, 7), "addiw": (0x1B, 0)}
SHIFT = {"slli": (0x13, 1, 0, 6), "srli": (0x13, 5, 0, 6), "srai": (0x13, 5, 0x400, 6),
         "slliw": (0x1B, 1, 0, 5), "srliw": (0x1B, 5, 0, 5), "sraiw": (0x1B, 5, 0x400, 5)}
LOAD = {"lb": 0, "lh": 1, "lw": 2, "ld": 3, "lbu": 4, "lhu": 5, "lwu": 6}
STORE = {"sb": 0, "sh": 1, "sw": 2, "sd": 3}
BRANCH = {"beq": 0, "bne": 1, "blt": 4, "bge": 5, "bltu": 6, "bgeu": 7}
SWAPPED = {"bgt": "blt", "ble": "bge", "bgtu": "bltu", "bleu": "bgeu"}
CSR_OP = {"csrrw": 1, "csrrs": 2, "csrrc": 3, "csrrwi": 5, "csrrsi": 6, "csrrci": 7}
FIXED = {"ecall": 0x00000073, "ebreak": 0x00100073, "sret": 0x10200073, "mret": 0x30200073,
         "wfi": 0x10500073, "nop": 0x00000013, "ret": 0x00008067, "fence.i": 0x0000100F,
         "fence": 0x0FF0000F}
AMO = {"lr": 0x02, "sc": 0x03, "amoswap": 0x01, "amoadd": 0x00, "amoxor": 0x04, "amoand": 0x0C,
       "amoor": 0x08, "amomin": 0x10, "amomax": 0x14, "amominu": 0x18, "amomaxu": 0x1C}
# F64: name: (funct7, funct3 or None for a rounding mode, rs2 or None for a register)
F_ARITH = {"fadd.d": 0x01, "fsub.d": 0x05, "fmul.d": 0x09, "fdiv.d": 0x0D}
F_SIGN = {"fsgnj.d": (0x11, 0), "fsgnjn.d": (0x11, 1), "fsgnjx.d": (0x11, 2), "fmin.d": (0x15, 0),
          "fmax.d": (0x15, 1)}
F_CMP = {"feq.d": 2, "flt.d": 1, "fle.d": 0}
F_TO_INT = {"fcvt.w.d": 0, "fcvt.wu.d": 1, "fcvt.l.d": 2, "fcvt.lu.d": 3}
F_FROM_INT = {"fcvt.d.w": 0, "fcvt.d.wu": 1, "fcvt.d.l": 2, "fcvt.d.lu": 3}


def li(rd, v):
    """Instructions that put the 64-bit number v in rd. How many depends on the number only."""
    v &= (1 << 64) - 1
    if v >= 1 << 63:
        v -= 1 << 64
    if fits(v, 32):
        lo = (v & 0xFFF) - ((v & 0x800) << 1)
        hi = (v - lo) >> 12 & 0xFFFFF
        out = []
        if hi:
            out.append(enc_u(0x37, rd, hi))
            if lo:
                out.append(enc_i(0x1B, 0, rd, rd, lo))
        else:
            out.append(enc_i(0x13, 0, rd, 0, lo))
        return out
    lo = (v & 0xFFF) - ((v & 0x800) << 1)
    hi = (v - lo) >> 12          # exact: the low 12 bits of v-lo are zero
    if not fits(hi, 52):         # v-lo went past the largest number: it wraps, as the machine does
        hi -= 1 << 52
    shift = 12
    while not hi & 1:
        hi >>= 1
        shift += 1
    out = li(rd, hi) + [enc_i(0x13, 1, rd, rd, shift)]
    if lo:
        out.append(enc_i(0x13, 0, rd, rd, lo))
    return out


def split(text):
    """The operands of a line: split at commas; "8(sp)" stays one piece."""
    return [p.strip() for p in text.split(",")] if text.strip() else []


def mem(s):
    m = re.fullmatch(r"(.*)\((.*)\)", s.strip())
    if not m:
        raise AsmError(f"wanted number(register): {s}")
    return (num(m[1]) if m[1].strip() else 0), xreg(m[2])


def csr(s):
    s = s.strip()
    if s in CSR:
        return CSR[s]
    v = num(s)
    if not 0 <= v < 4096:
        raise AsmError(f"no control register: {s}")
    return v


def target(s, pc, labels):
    s = s.strip()
    if labels is not None and s in labels:
        return labels[s] - pc
    if re.fullmatch(r"[A-Za-z_.][A-Za-z_0-9.]*", s):
        if labels is None:
            return 0
        raise AsmError(f"no label: {s}")
    return num(s)


def rounding(ops, at, default=7):
    if len(ops) == at:
        return default
    if len(ops) == at + 1 and ops[at] in ROUND:
        return ROUND[ops[at]]
    raise AsmError("operands")


def need(ops, n):
    if len(ops) != n:
        raise AsmError("operands")


def one(name, ops, pc, labels):
    """The words of one instruction at address pc. labels None: first pass, only the size counts."""
    if name in FIXED:
        need(ops, 0)
        return [FIXED[name]]
    if name in R_TYPE:
        need(ops, 3)
        op, f3, f7 = R_TYPE[name]
        return [enc_r(op, f3, f7, xreg(ops[0]), xreg(ops[1]), xreg(ops[2]))]
    if name in I_TYPE:
        need(ops, 3)
        op, f3 = I_TYPE[name]
        return [enc_i(op, f3, xreg(ops[0]), xreg(ops[1]), num(ops[2]))]
    if name in SHIFT:
        need(ops, 3)
        op, f3, top, bits = SHIFT[name]
        n = num(ops[2])
        if not 0 <= n < 1 << bits:
            raise AsmError(f"shift by {n}")
        return [(top | n) << 20 | xreg(ops[1]) << 15 | f3 << 12 | xreg(ops[0]) << 7 | op]
    if name in LOAD:
        need(ops, 2)
        imm, rs1 = mem(ops[1])
        return [enc_i(0x03, LOAD[name], xreg(ops[0]), rs1, imm)]
    if name in STORE:
        need(ops, 2)
        imm, rs1 = mem(ops[1])
        return [enc_s(0x23, STORE[name], rs1, xreg(ops[0]), imm)]
    if name == "fld":
        need(ops, 2)
        imm, rs1 = mem(ops[1])
        return [enc_i(0x07, 3, freg(ops[0]), rs1, imm)]
    if name == "fsd":
        need(ops, 2)
        imm, rs1 = mem(ops[1])
        return [enc_s(0x27, 3, rs1, freg(ops[0]), imm)]
    if name in BRANCH:
        need(ops, 3)
        return [enc_b(0x63, BRANCH[name], xreg(ops[0]), xreg(ops[1]), target(ops[2], pc, labels))]
    if name in SWAPPED:
        need(ops, 3)
        return [enc_b(0x63, BRANCH[SWAPPED[name]], xreg(ops[1]), xreg(ops[0]), target(ops[2], pc, labels))]
    if name in ("beqz", "bnez", "bgez", "bltz"):
        need(ops, 2)
        f3 = {"beqz": 0, "bnez": 1, "bgez": 5, "bltz": 4}[name]
        return [enc_b(0x63, f3, xreg(ops[0]), 0, target(ops[1], pc, labels))]
    if name in ("blez", "bgtz"):
        need(ops, 2)
        return [enc_b(0x63, {"blez": 5, "bgtz": 4}[name], 0, xreg(ops[0]), target(ops[1], pc, labels))]
    if name in ("lui", "auipc"):
        need(ops, 2)
        return [enc_u({"lui": 0x37, "auipc": 0x17}[name], xreg(ops[0]), num(ops[1]))]
    if name == "jal":
        if len(ops) == 1:
            return [enc_j(0x6F, 1, target(ops[0], pc, labels))]
        need(ops, 2)
        return [enc_j(0x6F, xreg(ops[0]), target(ops[1], pc, labels))]
    if name == "j":
        need(ops, 1)
        return [enc_j(0x6F, 0, target(ops[0], pc, labels))]
    if name == "jalr":
        if len(ops) == 1:
            return [enc_i(0x67, 0, 1, xreg(ops[0]), 0)]
        need(ops, 2)
        imm, rs1 = mem(ops[1])
        return [enc_i(0x67, 0, xreg(ops[0]), rs1, imm)]
    if name == "jr":
        need(ops, 1)
        return [enc_i(0x67, 0, 0, xreg(ops[0]), 0)]
    if name in ("call", "la"):
        if name == "call":
            need(ops, 1)
            rd, off = 1, target(ops[0], pc, labels)
        else:
            need(ops, 2)
            rd, off = xreg(ops[0]), target(ops[1], pc, labels)
        lo = (off & 0xFFF) - ((off & 0x800) << 1)
        if not fits(off - lo, 32):
            raise AsmError(f"distance {off}")
        hi = (off - lo) >> 12 & 0xFFFFF
        if name == "call":
            return [enc_u(0x17, 1, hi), enc_i(0x67, 0, 1, 1, lo)]
        return [enc_u(0x17, rd, hi), enc_i(0x13, 0, rd, rd, lo)]
    if name == "li":
        need(ops, 2)
        v = num(ops[1])
        if not -(1 << 63) <= v < 1 << 64:
            raise AsmError("number too large")
        return li(xreg(ops[0]), v)
    if name == "mv":
        need(ops, 2)
        return [enc_i(0x13, 0, xreg(ops[0]), xreg(ops[1]), 0)]
    if name == "not":
        need(ops, 2)
        return [enc_i(0x13, 4, xreg(ops[0]), xreg(ops[1]), -1)]
    if name in ("neg", "negw"):
        need(ops, 2)
        return [enc_r({"neg": 0x33, "negw": 0x3B}[name], 0, 0x20, xreg(ops[0]), 0, xreg(ops[1]))]
    if name == "sext.w":
        need(ops, 2)
        return [enc_i(0x1B, 0, xreg(ops[0]), xreg(ops[1]), 0)]
    if name == "seqz":
        need(ops, 2)
        return [enc_i(0x13, 3, xreg(ops[0]), xreg(ops[1]), 1)]
    if name == "snez":
        need(ops, 2)
        return [enc_r(0x33, 3, 0, xreg(ops[0]), 0, xreg(ops[1]))]
    if name == "sltz":
        need(ops, 2)
        return [enc_r(0x33, 2, 0, xreg(ops[0]), xreg(ops[1]), 0)]
    if name == "sgtz":
        need(ops, 2)
        return [enc_r(0x33, 2, 0, xreg(ops[0]), 0, xreg(ops[1]))]
    if name in CSR_OP:
        need(ops, 3)
        f3 = CSR_OP[name]
        if f3 >= 5:
            src = num(ops[2])
            if not 0 <= src < 32:
                raise AsmError(f"number {src} doesn't fit in 5 bits")
        else:
            src = xreg(ops[2])
        return [csr(ops[1]) << 20 | src << 15 | f3 << 12 | xreg(ops[0]) << 7 | 0x73]
    if name == "csrr":
        need(ops, 2)
        return [csr(ops[1]) << 20 | 2 << 12 | xreg(ops[0]) << 7 | 0x73]
    if name in ("csrw", "csrs", "csrc"):
        need(ops, 2)
        f3 = {"csrw": 1, "csrs": 2, "csrc": 3}[name]
        return [csr(ops[0]) << 20 | xreg(ops[1]) << 15 | f3 << 12 | 0x73]
    if name in ("csrwi", "csrsi", "csrci"):
        need(ops, 2)
        f3 = {"csrwi": 5, "csrsi": 6, "csrci": 7}[name]
        src = num(ops[1])
        if not 0 <= src < 32:
            raise AsmError(f"number {src} doesn't fit in 5 bits")
        return [csr(ops[0]) << 20 | src << 15 | f3 << 12 | 0x73]
    if name == "sfence.vma":
        need(ops, 2)
        return [enc_r(0x73, 0, 0x09, 0, xreg(ops[0]), xreg(ops[1]))]
    m = re.fullmatch(r"(\w+)\.([wd])", name)
    if m and m[1] in AMO:
        f3 = {"w": 2, "d": 3}[m[2]]
        if m[1] == "lr":
            need(ops, 2)
            rs2, addr = 0, ops[1]
        else:
            need(ops, 3)
            rs2, addr = xreg(ops[1]), ops[2]
        imm, rs1 = mem(addr)
        if imm or not addr.startswith("("):
            raise AsmError("wanted (register)")
        return [enc_r(0x2F, f3, AMO[m[1]] << 2, xreg(ops[0]), rs1, rs2)]
    if name in F_ARITH:
        rm = rounding(ops, 3)
        return [enc_r(0x53, rm, F_ARITH[name], freg(ops[0]), freg(ops[1]), freg(ops[2]))]
    if name == "fsqrt.d":
        rm = rounding(ops, 2)
        return [enc_r(0x53, rm, 0x2D, freg(ops[0]), freg(ops[1]), 0)]
    if name in F_SIGN:
        need(ops, 3)
        f7, f3 = F_SIGN[name]
        return [enc_r(0x53, f3, f7, freg(ops[0]), freg(ops[1]), freg(ops[2]))]
    if name in ("fmv.d", "fneg.d", "fabs.d"):
        need(ops, 2)
        f3 = {"fmv.d": 0, "fneg.d": 1, "fabs.d": 2}[name]
        return [enc_r(0x53, f3, 0x11, freg(ops[0]), freg(ops[1]), freg(ops[1]))]
    if name in F_CMP:
        need(ops, 3)
        return [enc_r(0x53, F_CMP[name], 0x51, xreg(ops[0]), freg(ops[1]), freg(ops[2]))]
    if name in F_TO_INT:
        rm = rounding(ops, 2)
        return [enc_r(0x53, rm, 0x61, xreg(ops[0]), freg(ops[1]), F_TO_INT[name])]
    if name in F_FROM_INT:
        # From a 32-bit number the result is always exact and the mode has no meaning. Both
        # assemblers write 0 there unless one is named; from 64 bits the default is "dyn".
        rm = rounding(ops, 2, 0 if name in ("fcvt.d.w", "fcvt.d.wu") else 7)
        return [enc_r(0x53, rm, 0x69, freg(ops[0]), xreg(ops[1]), F_FROM_INT[name])]
    if name == "fmv.x.d":
        need(ops, 2)
        return [enc_r(0x53, 0, 0x71, xreg(ops[0]), freg(ops[1]), 0)]
    if name == "fmv.d.x":
        need(ops, 2)
        return [enc_r(0x53, 0, 0x79, freg(ops[0]), xreg(ops[1]), 0)]
    if name == "fclass.d":
        need(ops, 2)
        return [enc_r(0x53, 1, 0x71, xreg(ops[0]), freg(ops[1]), 0)]
    if name == ".word":
        need(ops, 1)
        v = num(ops[0])
        if not -(1 << 31) <= v < 1 << 32:
            raise AsmError("number too large")
        return [v & 0xFFFFFFFF]
    if name == ".dword":
        need(ops, 1)
        v = num(ops[0])
        if not -(1 << 63) <= v < 1 << 64:
            raise AsmError("number too large")
        return [v & 0xFFFFFFFF, v >> 32 & 0xFFFFFFFF]
    raise AsmError(f"no instruction: {name}")


def lines_of(text):
    """(line number, label or None, name or None, operands) for each line with something on it."""
    for n, line in enumerate(text.split("\n"), 1):
        quote = re.match(r'\s*(?:([A-Za-z_.][A-Za-z_0-9.]*):)?\s*\.asciz\s+"(.*)"\s*$', line)
        if quote:
            yield n, quote[1], '"', quote[2]
            continue
        line = re.sub(r"(#|//).*", "", line).strip()
        label = None
        m = re.match(r"([A-Za-z_.][A-Za-z_0-9.]*):\s*(.*)", line)
        if m:
            label, line = m[1], m[2]
        m = re.match(r"(\S+)\s*(.*)", line)
        if m:
            yield n, label, m[1], m[2]
        elif label:
            yield n, label, None, ""


def line_text(text, n):
    return text.split("\n")[n - 1]


def text_words(s):
    """.asciz: the characters, a zero, and zeros up to a multiple of 4. \\n is a line end."""
    data = s.replace("\\n", "\n").encode("latin-1") + b"\0"
    data += b"\0" * (-len(data) % 4)
    return list(struct.unpack(f"<{len(data) // 4}I", data))


def assemble(text, base=0):
    """Return the 32-bit words of a program at address base. Raises AsmError with the line."""
    labels, first = {}, None
    for final in (False, True):
        pc, out = base, []
        for n, label, name, rest in lines_of(text):
            try:
                if label and not final:
                    if label in labels:
                        raise AsmError(f"label twice: {label}")
                    labels[label] = pc
                if len(line_text(text, n)) > 255:
                    raise AsmError("line too long")
                if label and len(label) > 31 or name and len(name) > 31:
                    raise AsmError("name too long")
                if name == '"':
                    words = text_words(rest)
                elif name:
                    words = one(name, split(rest), pc, labels if final else None)
                else:
                    words = []
            except AsmError as e:
                raise AsmError(f"line {n}: {e}") from None
            out += words
            pc += 4 * len(words)
        if not final:
            first = len(out)
        elif len(out) != first:
            raise AsmError("the two passes differ")
    return out


def image(words):
    return struct.pack(f"<{len(words)}I", *words)


if __name__ == "__main__":
    import sys
    for w in assemble(sys.stdin.read(), 0x80200000):
        print(f"{w:08x}")

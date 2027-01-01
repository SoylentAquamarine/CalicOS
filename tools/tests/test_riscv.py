"""RISC-V tools on Linux, no virtual machine: python3 -B -m unittest tools.tests.test_riscv

Checks the Python assembler (tools/riscv/rvref.py) that the Calico C assembler is compared with:
against instruction words worked out by hand from the specification's tables, against LLVM's
assembler where llvm-mc is installed (all single instructions, and the hello program), and by
running what "li" makes in the small machine (tools/riscv/rvsim.py). The Calico C side is
tools/tests/riscv_vm.py, which needs a CalicOS image.
"""
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/riscv"))
import rvcases  # noqa: E402
import rvref  # noqa: E402
import rvsim  # noqa: E402

HELLO = ROOT / "src/System/Arch/RiscV/Hello.TXT"
LINES = ("CalicOS on RISC-V: hello through SBI\n", "CalicOS on RISC-V: hello straight to the serial port\n")
LLVM = ["llvm-mc", "--triple=riscv64", "-mattr=+m,+a,+d,+zicsr,+zifencei,-relax"]

# Worked out by hand from the tables "RV32/64G Instruction Set Listings" (Volume I) and the
# privileged instructions (Volume II): the fields are opcode, rd, funct3, rs1, rs2, funct7.
BY_HAND = {
    "nop": 0x00000013, "addi a0,a0,1": 0x00150513, "addi sp,sp,-16": 0xFF010113,
    "sd ra,8(sp)": 0x00113423, "ld ra,8(sp)": 0x00813083, "ret": 0x00008067,
    "lui a0,0x12345": 0x12345537, "auipc ra,0": 0x00000097, "jal ra,-4": 0xFFDFF0EF, "j 0": 0x0000006F,
    "add a0,a1,a2": 0x00C58533, "sub a0,a1,a2": 0x40C58533, "mul a0,a0,a1": 0x02B50533,
    "div a0,a1,a2": 0x02C5C533, "rem a0,a1,a2": 0x02C5E533,
    "slli a0,a0,63": 0x03F51513, "srai a0,a0,1": 0x40155513, "sext.w a0,a0": 0x0005051B,
    "beq a0,a1,8": 0x00B50463, "mv a0,a1": 0x00058513, "li a0,-1": 0xFFF00513,
    "ecall": 0x00000073, "ebreak": 0x00100073, "sret": 0x10200073, "mret": 0x30200073, "wfi": 0x10500073,
    "csrrw t0,sstatus,t1": 0x100312F3, "csrr a0,mhartid": 0xF1402573,
    "sfence.vma x0,x0": 0x12000073, "fence.i": 0x0000100F,
    "lr.d a0,(a1)": 0x1005B52F, "sc.d a0,a2,(a1)": 0x18C5B52F, "amoswap.w a0,a2,(a1)": 0x08C5A52F,
    "fadd.d fa0,fa0,fa1": 0x02B57553, "fmv.x.d a0,fa0": 0xE2050553, "fmv.d.x fa0,a0": 0xF2050553,
    "fld fa0,0(a0)": 0x00053507, "fsd fa0,0(a0)": 0x00A53027, "fcvt.l.d a0,fa0,rtz": 0xC2251553,
    "feq.d a0,fa0,fa1": 0xA2B52553, "fsqrt.d fa0,fa0": 0x5A057553,
}


def llvm(text):
    """The words LLVM makes of each instruction in text, or None if it isn't installed."""
    if not shutil.which("llvm-mc"):
        return None
    r = subprocess.run(LLVM + ["--show-encoding"], input=text, capture_output=True, text=True, timeout=120)
    if r.returncode:
        raise RuntimeError(r.stderr[-600:])
    return [int.from_bytes(bytes(int(b, 16) for b in m.split(",")), "little")
            for m in re.findall(r"encoding: \[([^\]]*)\]", r.stdout)]


class RiscVTests(unittest.TestCase):
    def test_by_hand(self):
        for text, word in BY_HAND.items():
            self.assertEqual(rvref.assemble(text), [word], text)

    def test_table_of_the_calico_c_assembler(self):
        """Each line of the table in RiscV.HC, with registers and numbers zero, against rvref.
        Without a virtual machine: a wrong digit in the table shows here in a second."""
        source = (ROOT / "src/System/Compiler/RiscV.HC").read_text("latin-1")
        table = source[source.index("U8 *RvTab("):source.index("U8 *RvXNames(")]
        rows = re.findall(r'(?:"|\\n)([a-z.][a-z0-9.]*) (\S+) ([0-9A-F]+)(?=\\n)', table)
        self.assertGreaterEqual(len(rows), 164)
        put = {"d": "x0", "s": "x0", "t": "x0", "D": "f0", "S": "f0", "T": "f0", "V": "f0", "j": "0", "q": "0",
               ">": "0", "<": "0", "Z": "0", "u": "0", "p": "0", "a": "0", "E": "0", "m": "", "n": "", "-": ""}
        checked = 0
        for name, pattern, word in rows:
            if set(pattern) & set("IACwW"):
                continue
            text = name + " " + "".join(put.get(c, c) for c in pattern)
            self.assertEqual(rvref.assemble(text), [int(word, 16) | (7 << 12 if "m" in pattern else 0)], text)
            checked += 1
        self.assertGreaterEqual(checked, 159)
        names = {name for name, _, _ in rows}
        known = (set(rvref.R_TYPE) | set(rvref.I_TYPE) | set(rvref.SHIFT) | set(rvref.LOAD) | set(rvref.STORE) |
                 set(rvref.BRANCH) | set(rvref.SWAPPED) | set(rvref.CSR_OP) | set(rvref.FIXED) |
                 {f"{a}.{size}" for a in rvref.AMO for size in "wd"} | set(rvref.F_ARITH) | set(rvref.F_SIGN) |
                 set(rvref.F_CMP) | set(rvref.F_TO_INT) | set(rvref.F_FROM_INT))
        self.assertEqual(known - names, set())

    def test_cases_are_what_they_say(self):
        kinds = {"one": 0, "seq": 0, "bad": 0}
        for text, kind in rvcases.cases():
            kinds[kind] += 1
            if kind == "bad":
                with self.assertRaises(rvref.AsmError, msg=text):
                    rvref.assemble(text, rvcases.BASE)
            else:
                words = rvref.assemble(text, rvcases.BASE)
                if kind == "one":
                    self.assertEqual(len(words), 1, text)
        self.assertGreater(min(kinds.values()), 150, kinds)

    def test_same_as_llvm(self):
        ones = [text for text, kind in rvcases.cases() if kind == "one"]
        theirs = llvm("\n".join(ones) + "\n")
        if theirs is None:
            self.skipTest("llvm-mc isn't installed")
        self.assertEqual(len(theirs), len(ones))
        differ = [(t, f"{rvref.assemble(t)[0]:08x}", f"{w:08x}") for t, w in zip(ones, theirs)
                  if rvref.assemble(t) != [w]]
        self.assertEqual(differ, [])

    def test_li_gives_the_number(self):
        longest = 0
        for text, kind in rvcases.cases():
            if kind == "seq" and text.startswith("li "):
                reg, _, number = text[3:].partition(",")
                words = rvref.assemble(text)
                longest = max(longest, len(words))
                m = rvsim.Machine(rvref.image(words + [0x10500073]))
                self.assertEqual(m.run(), "wfi")
                want = int(number, 0) & rvsim.M64 if rvref.xreg(reg) else 0
                self.assertEqual(m.x[rvref.xreg(reg)], want, text)
        self.assertLessEqual(longest, 8)

    def test_la_and_call_reach_the_target(self):
        for text, kind in rvcases.cases():
            if kind == "seq" and text.startswith(("la ", "call ")):
                off = int(text.rpartition(",")[2] if text.startswith("la") else text[5:], 0)
                words = rvref.assemble(text, rvcases.BASE)
                m = rvsim.Machine(rvref.image(words), rvcases.BASE)
                m.step()
                if text.startswith("la"):
                    m.step()
                    reg = rvref.xreg(text[3:].partition(",")[0])
                    self.assertEqual(m.x[reg], (rvcases.BASE + off) & rvsim.M64 if reg else 0, text)
                else:
                    a, imm = m.x[1], rvsim.sx(words[1] >> 20, 12)
                    self.assertEqual((a + imm) & rvsim.M64, (rvcases.BASE + off) & rvsim.M64, text)

    def test_hello_runs(self):
        image = rvref.image(rvref.assemble(HELLO.read_text(), rvcases.BASE))
        self.assertEqual(image[48:56], b"RISCV\0\0\0")
        self.assertEqual(image[56:60], b"RSC\x05")
        for debug_console in (True, False):
            m = rvsim.Machine(image, rvcases.BASE, dbcn=debug_console)
            self.assertEqual(m.run(), "reset")
            self.assertEqual(m.out.decode(), "".join(LINES))
            self.assertEqual(m.uart.decode(), LINES[1])
            self.assertIn((1, 0), m.calls) if not debug_console else self.assertNotIn((1, 0), m.calls)

    def test_machine_notices_a_wrong_program(self):
        """The test of the test: one changed instruction must show."""
        words = rvref.assemble(HELLO.read_text(), rvcases.BASE)
        at = words.index(rvref.assemble("sub s5,t3,s1")[0])
        words[at] = rvref.assemble("add s5,t3,s1")[0]
        m = rvsim.Machine(rvref.image(words), rvcases.BASE)
        m.run(200000)
        self.assertNotEqual(m.out.decode(), "".join(LINES))

    def test_programs_same_as_llvm(self):
        """Whole programs with labels: LLVM makes an object file, its code must be our image."""
        if not (shutil.which("llvm-mc") and shutil.which("llvm-objcopy")):
            self.skipTest("llvm-mc or llvm-objcopy isn't installed")
        for source in [HELLO.read_text()] + rvcases.PROGRAMS + [rvcases.far_program()]:
            ours = rvref.image(rvref.assemble(source, 0))
            text = re.sub(r'(?m)^(.*\.asciz.*)$', r"\1\n.balign 4,0", source)
            # LLVM chooses other instructions for some numbers ("addi" where we write "addiw").
            # Both are right, and test_li_gives_the_number checks ours; here it gets our words.
            text = re.sub(r"(?m)^(\s*(?:\w+:)?\s*)li\s+(\w+)\s*,\s*(\S+)", lambda m: m[1] + "\n".join(
                f".word {w}" for w in rvref.li(rvref.xreg(m[2]), rvref.num(m[3]))) + "\n#", text)
            with tempfile.TemporaryDirectory() as d:
                obj, flat = Path(d) / "a.o", Path(d) / "a.bin"
                r = subprocess.run(LLVM + ["-filetype=obj", "-o", obj], input=text, capture_output=True,
                                   text=True, timeout=120)
                self.assertEqual(r.returncode, 0, r.stderr[-600:])
                subprocess.run(["llvm-objcopy", "-O", "binary", "--only-section=.text", obj, flat], check=True)
                relocs = subprocess.run(["llvm-readobj", "-r", obj], capture_output=True, text=True).stdout
                self.assertNotIn("R_RISCV", relocs, "LLVM left addresses open")
                self.assertEqual(flat.read_bytes(), ours)

    def test_words_in_the_sources(self):
        """Every instruction written as a number in the code generator and in the start files has its
        text in the comment after it. LLVM must make the same number of that text; where the second
        assembler knows the instruction, so must it."""
        found = []
        for name in ("Compiler/RiscVFun.HC", "Arch/RiscV/Rv.HH", "Arch/RiscV/Boot.HC"):
            source = (ROOT / "src/System" / name).read_text("latin-1")
            found += re.findall(r"(?m)^(?:#define \w+|\tDU32)\s+0x([0-9A-F]{8});?\s*//([a-z][a-z0-9.]* ?[^A-Z\n]*)$", source)
        self.assertGreaterEqual(len(found), 40)
        for word, text in found:
            try:
                self.assertEqual(rvref.assemble(text), [int(word, 16)], text)
            except rvref.AsmError:
                pass
        theirs = llvm("\n".join(text for _, text in found) + "\n")
        if theirs is None:
            self.skipTest("llvm-mc isn't installed")
        self.assertEqual([f"{w:08X}" for w in theirs], [word for word, _ in found])

    def test_numbers_of_the_built_in_functions(self):
        """Rv.HH names the functions the compiler makes itself by the number of their IC_ code."""
        codes = {int(n, 16): name for name, n in re.findall(
            r"#define IC_(\w+)\s+0x([0-9A-Fa-f]+)", (ROOT / "src/System/Compiler/CompilerA.HH").read_text("latin-1"))}
        want = {"Bsf": "BSF", "Bsr": "BSR", "Bt": "BT", "Bts": "BTS", "Btr": "BTR", "Btc": "BTC", "LBts": "LBTS",
                "LBtr": "LBTR", "LBtc": "LBTC", "QueInit": "QUE_INIT", "QueIns": "QUE_INS",
                "QueInsRev": "QUE_INS_REV", "QueRem": "QUE_REM", "StrLen": "STRLEN", "ToUpper": "TOUPPER",
                "ToI64": "TO_I64", "ToF64": "TO_F64", "ToBool": "TO_BOOL", "SwapU8": "SWAP_U8",
                "SwapU16": "SWAP_U16", "SwapU32": "SWAP_U32", "SwapI64": "SWAP_I64", "AbsI64": "ABS_I64",
                "SignI64": "SIGN_I64", "MinI64": "MIN_I64", "MinU64": "MIN_U64", "MaxI64": "MAX_I64",
                "MaxU64": "MAX_U64", "ModU64": "MOD_U64", "SqrI64": "SQR_I64", "SqrU64": "SQR_U64", "Sqr": "SQR",
                "Abs": "ABS", "Sqrt": "SQRT", "GetRFlags": "GET_RFLAGS", "SetRFlags": "SET_RFLAGS",
                "GetRBP": "GET_RBP", "GetRSP": "GET_RSP", "GetTSC": "RDTSC"}
        have = re.findall(r"(?m)^_intern 0x([0-9A-F]+) [^(]*?(\w+)\(", (ROOT / "src/System/Arch/RiscV/Rv.HH").read_text("latin-1"))
        self.assertEqual(len(have), len(want))
        for number, name in have:
            self.assertEqual(codes[int(number, 16)], want[name], name)

    def test_small_machine_f64_and_atomic(self):
        """The small machine's F64 and atomic instructions, on a program whose results are known."""
        program = """lui t0,2
            csrs sstatus,t0
            li a1,13
            li a2,-4
            fcvt.d.l f0,a1
            fcvt.d.l f1,a2
            fdiv.d f2,f0,f1
            fsgnj.d f3,f0,f0
            fcvt.l.d t1,f2,rtz
            fcvt.d.l f2,t1
            .word 0x0211704B        # fnmsub.d f0,f2,f1,f0: 13-(-3*-4)
            fsgnj.d f0,f0,f3
            fmv.x.d s1,f0
            flt.d s3,f1,f0
            fle.d s4,f0,f1
            fsub.d f4,f1,f0
            fcvt.l.d s2,f4,rtz
            li t2,0x80200400
            li a3,5
            sd a3,0(t2)
            amoor.w s5,a1,(t2)
            ld s6,0(t2)
            lr.d s7,(t2)
            addi s7,s7,1
            sc.d s8,s7,(t2)
            ld s9,0(t2)
            li a7,0x53525354
            li a6,0
            ecall"""
        m = rvsim.Machine(rvref.image(rvref.assemble(program, rvcases.BASE)), rvcases.BASE)
        self.assertEqual(m.run(), "reset")
        self.assertEqual([rvsim.sx(m.x[r], 64) for r in (9, 18, 19, 20, 21, 22, 23, 24, 25)],
                         [0x3FF0000000000000, -5, 1, 0, 5, 13, 14, 0, 14])
        off = rvsim.Machine(rvref.image(rvref.assemble("fadd.d f0,f0,f0", rvcases.BASE)), rvcases.BASE)
        self.assertIn("switched off", off.run())


if __name__ == "__main__":
    unittest.main()

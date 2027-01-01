#!/usr/bin/env python3
"""Test lines for the RISC-V assemblers: every instruction form, the edges of every number, and
lines that must be refused. The same list goes to the Calico C assembler (tools/tests/riscv_vm.py),
to the Python one (rvref.py) and, where it has the instruction, to LLVM's (tools/tests/test_riscv.py).
"""
import random

import rvref

BASE = 0x80200000


def cases(seed=20270101):
    """(text, kind): kind "one" is a single instruction LLVM can check, "seq" anything else that
    must assemble, "bad" a line that must be refused."""
    rnd = random.Random(seed)
    out = []
    x = lambda: rnd.choice(rvref.XREG + [f"x{rnd.randrange(32)}"])
    f = lambda: rnd.choice(rvref.FREG + [f"f{rnd.randrange(32)}"])
    add = lambda text, kind="one": out.append((text, kind))

    for i in range(32):                          # every register name, in every place
        add(f"add x{i},{rvref.XREG[i]},x{31 - i}")
        add(f"sub {rvref.XREG[31 - i]},x{i},{rvref.XREG[i]}")
        add(f"fadd.d f{i},{rvref.FREG[i]},f{31 - i}")
        add(f"fsgnj.d {rvref.FREG[31 - i]},f{i},{rvref.FREG[i]}")
    add("addi fp,fp,-16")
    for name in rvref.R_TYPE:
        for _ in range(3):
            add(f"{name} {x()},{x()},{x()}")
    edges12 = [-2048, -2047, -1, 0, 1, 5, 2046, 2047, 0x7FF, -0x800]
    for name in rvref.I_TYPE:
        for v in edges12 + [rnd.randint(-2048, 2047) for _ in range(3)]:
            add(f"{name} {x()},{x()},{v}")
        add(f"{name} {x()},{x()},2048", "bad")
        add(f"{name} {x()},{x()},-2049", "bad")
        add(f"{name} {x()},{x()}", "bad")
    for name, (_, _, _, bits) in rvref.SHIFT.items():
        top = (1 << bits) - 1
        for v in (0, 1, top - 1, top, rnd.randint(0, top)):
            add(f"{name} {x()},{x()},{v}")
        add(f"{name} {x()},{x()},{top + 1}", "bad")
        add(f"{name} {x()},{x()},-1", "bad")
    for name in list(rvref.LOAD) + list(rvref.STORE) + ["fld", "fsd"]:
        r = f if name in ("fld", "fsd") else x
        for v in edges12 + [rnd.randint(-2048, 2047) for _ in range(2)]:
            add(f"{name} {r()},{v}({x()})")
        add(f"{name} {r()},({x()})")
        add(f"{name} {r()}, 0x10 ( {x()} )")
        add(f"{name} {r()},2048({x()})", "bad")
        add(f"{name} {r()},-2049({x()})", "bad")
        add(f"{name} {r()},8", "bad")
        add(f"{name} {r()},8({x()}", "bad")
    far = [-4096, -4094, -2, 0, 2, 4, 8, 2048, 4092, 4094]
    for name in list(rvref.BRANCH) + list(rvref.SWAPPED):
        for v in far + [rnd.randrange(-4096, 4096, 2) for _ in range(3)]:
            add(f"{name} {x()},{x()},{v}")
        for v in (4096, -4098, 3, -1):
            add(f"{name} {x()},{x()},{v}", "bad")
    for name in ("beqz", "bnez", "bgez", "bltz", "blez", "bgtz"):
        for v in far + [rnd.randrange(-4096, 4096, 2) for _ in range(2)]:
            add(f"{name} {x()},{v}")
        add(f"{name} {x()},4096", "bad")
    jumps = [-0x100000, -0xFFFFE, -2, 0, 2, 4, 0x800, 0x1000, 0xFF000, 0xFFFFC, 0xFFFFE]
    for v in jumps + [rnd.randrange(-0x100000, 0x100000, 2) for _ in range(20)]:
        add(f"jal {x()},{v}")
        add(f"j {v}")
        add(f"jal {v}")
    for v in (0x100000, -0x100002, 1, 0x7FFFFFFF):
        add(f"jal {x()},{v}", "bad")
        add(f"j {v}", "bad")
    for v in edges12:
        add(f"jalr {x()},{v}({x()})")
    add(f"jalr {x()},({x()})")
    for _ in range(4):
        add(f"jalr {x()}")
        add(f"jr {x()}")
    for name in ("lui", "auipc"):
        for v in (0, 1, 0x7FFFF, 0x80000, 0xFFFFF, 0xfffff, 0Xabcde, rnd.randrange(1 << 20)):
            add(f"{name} {x()},{v if isinstance(v, str) else hex(v)}")
            add(f"{name} {x()},{v}")
        add(f"{name} {x()},0x100000", "bad")
        add(f"{name} {x()},-1", "bad")
    for name in rvref.FIXED:
        add(name)
        add(f"{name} x1", "bad")
    for name in ("mv", "not", "neg", "negw", "sext.w", "seqz", "snez", "sltz", "sgtz"):
        for _ in range(4):
            add(f"{name} {x()},{x()}")
        add(f"{name} {x()}", "bad")
        add(f"{name} {x()},{x()},{x()}", "bad")
    for csr, n in rvref.CSR.items():
        add(f"csrrw {x()},{csr},{x()}")
        add(f"csrr {x()},{csr}")
        add(f"csrw {n},{x()}")
        add(f"csrrs {x()},{hex(n)},{x()}")
    for name in ("csrrw", "csrrs", "csrrc"):
        for n in (0, 1, 0x7FF, 0x800, 0xFFF, rnd.randrange(4096)):
            add(f"{name} {x()},{n},{x()}")
        add(f"{name} {x()},4096,{x()}", "bad")
        add(f"{name} {x()},nosuch,{x()}", "bad")
    for name in ("csrrwi", "csrrsi", "csrrci"):
        for v in (0, 1, 30, 31, rnd.randrange(32)):
            add(f"{name} {x()},sstatus,{v}")
            add(f"{name} {x()},{rnd.randrange(4096)},{v}")
        add(f"{name} {x()},sstatus,32", "bad")
        add(f"{name} {x()},sstatus,-1", "bad")
    for name in ("csrw", "csrs", "csrc"):
        for _ in range(3):
            add(f"{name} {rnd.choice(list(rvref.CSR))},{x()}")
    for name in ("csrwi", "csrsi", "csrci"):
        for v in (0, 31, rnd.randrange(32)):
            add(f"{name} {rnd.choice(list(rvref.CSR))},{v}")
        add(f"{name} sie,32", "bad")
    for _ in range(4):
        add(f"sfence.vma {x()},{x()}")
    for name in rvref.AMO:
        for size in "wd":
            for _ in range(3):
                if name == "lr":
                    add(f"lr.{size} {x()},({x()})")
                else:
                    add(f"{name}.{size} {x()},{x()},({x()})")
            if name != "lr":
                add(f"{name}.{size} {x()},{x()},8({x()})", "bad")
                add(f"{name}.{size} {x()},{x()},{x()}", "bad")
    modes = list(rvref.ROUND)
    for name in rvref.F_ARITH:
        for _ in range(3):
            add(f"{name} {f()},{f()},{f()}")
        for m in modes:
            add(f"{name} {f()},{f()},{f()},{m}")
        add(f"{name} {f()},{f()},{f()},up", "bad")
        add(f"{name} {f()},{x()},{f()}", "bad")
    for m in [""] + ["," + m for m in modes]:
        add(f"fsqrt.d {f()},{f()}{m}")
        for name in rvref.F_TO_INT:
            add(f"{name} {x()},{f()}{m}")
        for name in rvref.F_FROM_INT:
            add(f"{name} {f()},{x()}{m}")
    for name in list(rvref.F_SIGN):
        for _ in range(3):
            add(f"{name} {f()},{f()},{f()}")
        add(f"{name} {f()},{f()},{f()},rtz", "bad")
    for name in rvref.F_CMP:
        for _ in range(3):
            add(f"{name} {x()},{f()},{f()}")
        add(f"{name} {f()},{f()},{f()}", "bad")
    for name in ("fmv.d", "fneg.d", "fabs.d"):
        for _ in range(3):
            add(f"{name} {f()},{f()}")
    for _ in range(3):
        add(f"fmv.x.d {x()},{f()}")
        add(f"fmv.d.x {f()},{x()}")
        add(f"fclass.d {x()},{f()}")
    add("fmv.x.d ft0,a0", "bad")

    # Several instructions a line, or no instruction: not for LLVM, which chooses other ones.
    nums = [0, 1, -1, 2047, 2048, -2048, -2049, 4095, 4096, 0x7FFFF7FF, 0x7FFFF800, 0x7FFFFFFF,
            0x80000000, -0x80000000, -0x80000001, 0xFFFFFFFF, 0x100000000, 0x7FFFFFFFFFFFFFFF,
            -0x8000000000000000, 0x8000000000000000, 0xFFFFFFFFFFFFFFFF, 0x7FFFFFFFFFFFF800,
            0x123456789ABCDEF0, 0x5643534952, 0x4442434E, 0x53525354, 0x10000000, 0xFFFFFFFFFFFFF800]
    nums += [1 << n for n in range(64)] + [(1 << n) - 1 for n in range(1, 64)] + [-(1 << n) for n in range(63)]
    for _ in range(300):
        bits = rnd.randint(1, 64)
        nums.append(rnd.getrandbits(bits) - (1 << 63 if bits == 64 and rnd.random() < .5 else 0))
        nums.append(-rnd.getrandbits(rnd.randint(1, 63)))
    for i, v in enumerate(nums):
        add(f"li {x()},{hex(v) if i % 3 == 0 else v}", "seq")
    for text in ("li a0,0x10000000000000000", "li a0,18446744073709551616", "li a0,-9223372036854775809",
                 "li a0,-0x8000000000000001", "li a0", "li a0,a1", "li a0,12x", "li a0,0x", "li a0,1.5",
                 "li a0,--1", "li 5,a0"):
        add(text, "bad")
    add("li a0,18446744073709551615", "seq")
    add("li a0,-9223372036854775808", "seq")
    for v in (0, 4, -4, 2047, 2048, -2048, -2049, 0x7FFFF7FF, -0x80000800, 0x12345678, -0x12345678):
        add(f"la {x()},{v}", "seq")
        add(f"call {v}", "seq")
    for v in (0x7FFFF800, -0x80000801, 0x100000000):
        add(f"la {x()},{v}", "bad")
        add(f"call {v}", "bad")
    for v in (0, 1, -1, 0xFFFFFFFF, -0x80000000, 0x12345678):
        add(f".word {v}", "seq")
        add(f".dword {v}", "seq")
    for v in (0xFFFFFFFFFFFFFFFF, -0x8000000000000000, 0x123456789ABCDEF0):
        add(f".dword {v}", "seq")
        add(f".word {v}", "bad")
    add(".word 0x100000000", "bad")
    add(".word -0x80000001", "bad")
    for text in ('.asciz ""', '.asciz "a"', '.asciz "abc"', '.asciz "abcd"', '.asciz "Hello\\n"',
                 '.asciz "a # b // c"', '.asciz "say "hi""  ', 'name: .asciz "x"', '\t.asciz\t"tab"'):
        add(text, "seq")
    add('.asciz "open', "bad")
    add(".asciz open", "bad")
    # Writing: spaces, tabs, comments, labels on the line
    for text in ("  addi  a0 , a0 , 1  ", "\taddi\ta0,a0,1", "addi a0,a0,1 # comment", "addi a0,a0,1 // comment",
                 "here: addi a0,a0,1", "here:addi a0,a0,1", "ADDI: addi a0,a0,0X1f", "# nothing", "", "   ",
                 "only:", "only: # with a comment", "loop: j loop", "loop: bnez a0,loop", "l.1_x: jal l.1_x"):
        add(text, "seq")
    for text in ("addi", "addi a0,a0,1,", "addi a0,a0,1 extra", "addi,a0,a0,1", "addi a0 a0 1", "adi a0,a0,1",
                 "addi a0,a0,x1", "addi x32,a0,1", "addi x08,a0,1", "addi x1x,a0,1", "addi ft0,a0,1",
                 "fadd.d a0,ft0,ft1", "add a0,a0", "add a0,a0,1", "j nowhere", "beq a0,a1,nowhere", "twice: nop\ntwice: nop",
                 "ld a0,8(ft0)", "ecall 1", "ADDI a0,a0,1", "addi A0,a0,1", "x" * 40 + ": nop", "nop " + " " * 300,
                 "addi a0,a0,1;", "lui a0", "slli a0,a0", "csrr a0", "fence.i now", ". word 1"):
        add(text, "bad")
    return out


PROGRAMS = ["""# forward and backward labels, every kind of target
start:	li	a0,10
	li	a1,0
loop:	add	a1,a1,a0
	addi	a0,a0,-1
	bnez	a0,loop
	beq	a0,a1,end
	bgt	a1,a0,far
	call	sub
	la	t0,data
	ld	t1,0(t0)
	j	end
sub:	ret
far:	jal	t1,start
data:	.dword	0x1122334455667788
text:	.asciz	"label: not a label # nor a comment"
end:	wfi
""", "a:\nb:	j	b\n	j	a\n	jal	a\n	beqz	x0,c\nc:	la	a0,a\n	call	c\n"]


def far_program():
    """Targets at the edges of each reach."""
    fill = lambda n: "".join("\tnop\n" for _ in range(n))
    return ("b0:\n" + fill(1024) + "\tbeq\ta0,a1,b0\n\tbne\ta0,a1,b1\n" + fill(1022) + "b1:\tnop\n" +
            "j0:\tnop\n\tj\tj1\n" + fill(3000) + "j1:\tj\tj0\n")


if __name__ == "__main__":
    c = cases()
    print(len(c), {k: sum(1 for _, kk in c if kk == k) for k in ("one", "seq", "bad")})

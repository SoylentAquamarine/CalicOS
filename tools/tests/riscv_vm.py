#!/usr/bin/env python3
"""The RISC-V assembler of the Calico C compiler, tested in CalicOS:

  ~/bin/vmslot run python3 -B tools/tests/riscv_vm.py build/calicos-REV.raw

(~/bin/vmslot is main's tools/vmslot.sh, the sign-up sheet for virtual machines.)

CalicOS (x86-64, in QEMU) compiles src/System/Compiler/RiscV.HC as it is in this tree and assembles
every test line of tools/riscv/rvcases.py. Each must give the same 32-bit words as the second
assembler, tools/riscv/rvref.py, or be refused where that one refuses. Then it makes the hello image
(src/System/Arch/RiscV/Hello.TXT). The image must be the same as the second assembler's, run in the
small machine tools/riscv/rvsim.py, and, if qemu-system-riscv64 is installed, print its two lines in
QEMU and switch itself off.

The image only lends its kernel and compiler: any finished build will do. Works on a copy in
build/vm/riscv, one VM at a time, limit 150 s (it takes about 30). Exit 0: all passed.

  ... riscv_vm.py IMAGE break

breaks the code generator on purpose before the run, in two places (BREAKS below): a signed shift
becomes an unsigned one, and += and friends store 8 bytes whatever the variable's size. The
checks that compare results must then fail (MUST_FAIL), and only they. Exit 0 if they do. This shows that
the checks can fail.

  ... riscv_vm.py IMAGE aot [Compiler.BIN.Z]

tests the assembler that is inside the compiler, as a build makes it, and not a fresh compile of
RiscV.HC: CalicOS must know RvAsmBuf and RvAsmFile by itself. Give an image built from this tree,
or an older image and a compiler made from this tree (tools/tests/codegen/newcc.sh); then this
tree's CompilerB.HH goes in with it.
"""
import os
import re
from pathlib import Path
import shutil
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools/riscv"))
from tools.calicos_compress import compress  # noqa: E402
from tools.tests.efi_vm import C_DRIVE, qemu, run  # noqa: E402
import rvcases  # noqa: E402
import rvref  # noqa: E402
import rvsim  # noqa: E402

LINES = "CalicOS on RISC-V: hello through SBI\nCalicOS on RISC-V: hello straight to the serial port\n"
GUEST = r'''
U0 RvSerial(U8 *s)
{
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
}
U0 RvVm(I64)
{//Run RvT.HC in a terminal and keep the terminal's text.
  CTask *t;
  I64 size;
  U8 *b;
  Sleep(3000);
  Del("C:/Temp/SelfBuild.HC");
  t=User;
  Sleep(500);
  t->title_src=TTS_LOCKED_CONST;
  StrCpy(t->task_title,"Job");
  XTalk(t,"#include \"C:/Temp/RvT.HC\";\n");
  Sleep(1000);
  TaskWait(t,TRUE);
  Sleep(1000);
  b=DocSave(DocPut(t),&size);
  FileWrite("C:/Temp/RvLog.DD",b,size);
  Sleep(1500);
  RvSerial("RV-DONE\n");
}
Spawn(&RvVm,NULL,"RISC-V checks");
'''


def expected(text):
    try:
        return rvref.assemble(text, rvcases.BASE)
    except rvref.AsmError:
        return None


def riscv_qemu(image, work):
    """Start the image on QEMU's RISC-V board. Returns what it printed, or None without QEMU."""
    if not shutil.which("qemu-system-riscv64"):
        return None
    serial = work / "riscv.serial"
    serial.unlink(missing_ok=True)
    try:
        subprocess.run(["qemu-system-riscv64", "-machine", "virt", "-m", "512", "-smp", "1", "-display", "none",
                        "-monitor", "none", "-serial", f"file:{serial}", "-bios", "default", "-kernel", image],
                       timeout=60, capture_output=True)
        ended = True
    except subprocess.TimeoutExpired:
        ended = False
    text = serial.read_text("latin-1") if serial.exists() else ""
    return text.replace("\r", ""), ended


BREAKS = (("    RvRI(g->rv,RV_SRAI,r,r,s);", "    RvRI(g->rv,RV_SRLI,r,r,s);"),
          ("    RvMem(rv,TRUE,raw,RVR_A2,rn,off);", "    RvMem(rv,TRUE,RT_I64,RVR_A2,rn,off);"))
MUST_FAIL = {"code generator: every rule of its own gives the known result",
             "code generator: the language test prints what x86-64 prints",
             "code generator: assignments whose result is used, AssignMem"}

# tools/tests/riscv/RuleRv.HC: what each line must show. The lines "fe..." depend on OptPass012, which both
# processors share; they are reported and don't count until its repair is merged.
M = (1 << 64) - 1
RULES = {
    "r1a": 0, "r1b": 1, "r1c": 0, "r1d": 0x8C55, "r1e": 0, "r2a": 0, "r2b": 0, "r2c": 1,
    "r3a": 6, "r3b": 0x400, "fe4a": -5, "r4b": -5, "r4c": -5, "r4d": -2, "fe5a": 5, "fe5b": 5, "fe6a": 0, "fe6b": 0,
    "r7a": 1, "r7b": 1, "r7c": 1, "r8": -5,
    "r11a": 0x123456789ABCDE00, "r11b": -127, "r11c": 0x180000000, "r11d": -2,
    "r12": 0x4010000000000000, "r12p": 0x4010000000000000, "r13a": 0x4034000000000000, "r13b": 2, "r13c": 1,
    "r14a": 0x110, "r14b": 0x10, "r14c": 0, "r14d": 0x12345678, "r14e": 0x5678, "r14f": 1, "r14g": 0,
    "r15a": 0x100F8, "r15b": 0xFFFFFFFC, "r15c": -0x80000000, "r15d": 0,
    "r16a": -16, "r16b": 0x0FFFFFFFFFFFFFF0, "r16c": 0x0FFFFFFFFFFFFFF0, "r16d": -16, "r16e": 0, "r16f": 1,
    "r17a": -2, "r17b": 1, "r17c": 80, "r18a": 16, "r18b": 13, "r18c": 10,
    "r19a": 63, "r19b": 63, "r19c": 8, "r19d": 0xBFF8000000000000, "r19e": 0x7FFFFFFFFFFFFFFF, "r19f": 1,
    "r19f2": 0, "r19g": 3 * 0x123456789ABCDEF + 0x7FFFFFFFFFFFFFFF,
}


def r20(n):
    """R20 of RuleRv.HC, worked out here."""
    def sx(v):
        v &= M
        return v - (1 << 64) if v >> 63 else v
    x, y = 1, 0
    for i in range(n):
        for _ in range(512 if i & 1 else 64):
            x = sx(x * 3 + i)
            y = sx(y ^ x >> 3)
    return x ^ y


RULES["r20"] = r20(3)
RULES.update({"r21a": 0x1122334455667788 - 7 + 0xEE, "r21b": 5, "r21c": 1})


ASSIGN = ("AssignMem", "AssignLoc", "AssignMore")   # AssignNoReg is AssignMore without registers: the same here
ASSIGN_HEAD = r'''//%s for RISC-V: the tests of tools/tests/codegen/assign.py as they are, in a frame that prints
//through the serial port. Made by tools/tests/riscv_vm.py.
#include "::/System/Arch/RiscV/Rv.HH"
#include "::/System/Arch/RiscV/Boot"
#include "::/System/Arch/RiscV/Virt"

I64 ag_fails=0,ag_checks=0;

U0 AgNum(I64 i)
{
  if (i<0) {
    PutChar('-');
    i=-i;
  }
  if (i>9)
    AgNum(i/10);
  PutChar('0'+i%%10);
}

U0 AgR(U8 *name,I64 got)
{
  ag_checks++;
  if (got) {
    ag_fails++;
    if (ag_fails<=400) {
      PutS("FAIL ");
      PutS(name);
      PutS(": ");
      AgNum(got);
      PutChar('\n');
    }
  }
}

U0 AgSave()
{//The x86-64 frame saves its text after each group.
}

U0 AgDone()
{
  AgNum(ag_checks);
  PutS(" checks, ");
  AgNum(ag_fails);
  PutS(" failed\n");
  if (ag_fails)
    PutS("FAILED\n");
  else
    PutS("PASS\n");
}

'''


def assign_projects(work):
    """The assignment tests of the x86-64 compiler (Calico C 0.14), each in a frame for RISC-V.
    Returns {name: number of tests}."""
    made = work / "assign"
    made.mkdir()
    run(sys.executable, "-B", ROOT / "tools/tests/codegen/assign.py", made)
    counts = {}
    for name in ASSIGN:
        text = (made / f"{name}.HC").read_text()
        body = text[text.index("I64 AgZero()"):]
        groups = re.search(r"(?m)^AgGroup\d+;$", body).start()
        calls = re.findall(r"(?m)^(AgGroup\d+);$", body[groups:])
        assert calls and "Option(" not in body
        assert len(calls) == len(re.findall(r"(?m)^U0 AgGroup\d+\(\)", body)), name
        counts[name] = body.count("  AgR(")
        body = body[:groups] + "U0 Main(U8 *fdt)\n{\n" + "".join(f"  {c};\n" for c in calls) + \
            "  AgDone;\n  PowerOff;\n}\n"
        (work / f"{name}.HC").write_text(ASSIGN_HEAD % name + body)
    return counts


def llvm_refuses(words):
    """How many of these instruction words LLVM's disassembler doesn't know; None without LLVM."""
    if not shutil.which("llvm-mc"):
        return None
    text = "".join(" ".join(f"0x{b:02x}" for b in w.to_bytes(4, "little")) + "\n" for w in sorted(words))
    r = subprocess.run(["llvm-mc", "--disassemble", "--triple=riscv64", "-mattr=+m,+a,+d,+zicsr,+zifencei"],
                       input=text, capture_output=True, text=True, timeout=120)
    lines = {int(n) for n in re.findall(r"<stdin>:(\d+):\d+: warning: invalid", r.stderr)}
    return len(lines) if not r.returncode else len(words)


def small_machine(image):
    """Run an image made by RvCompile. Returns why it stopped, what it printed and the machine."""
    if not image:
        return "no image", "", None
    m = rvsim.Machine(image, rvcases.BASE, size=16 << 20)
    why = m.run(200000000)
    return why, m.out.decode("latin-1").replace("\r", ""), m


def generator(got, log, report, counts):
    """RvFun: the rules with known results, and the language test against x86-64. report() counts."""
    why, text, m = small_machine(got("RuleRv.IMG"))
    ran = set(m.seen) if m else set()
    lines = dict(line.split(" ", 1) for line in text.splitlines() if " " in line)
    wrong, known = [], []
    for name, want in RULES.items():
        have = lines.get(name)
        if have != f"{want & M:016X}":
            (known if name.startswith("fe") else wrong).append(f"{name}: {have}, must be {want & M:016X}")
    report("code generator: the program of rules compiles and runs to its end",
           "RVT rule 0" in log and why == "reset" and text.endswith("done\n"),
           f"stopped by {why}" + (f" after {m.steps} instructions, pc {m.pc:#x}" if m else "") +
           ("" if "RVT rule 0" in log else "\n" + log[-2500:]))
    back = [n for n in RULES if not n.startswith("fe")]
    report("code generator: every rule of its own gives the known result", not wrong and len(lines) >= len(RULES),
           f"{len(back) - len(wrong)} of {len(back)} right" + "".join("\n       " + w for w in wrong))
    print("--   rules that depend on the shared part of the compiler (OptPass012):",
          f"{len(RULES) - len(back) - len(known)} of {len(RULES) - len(back)} right" +
          "".join("\n       " + w for w in known))
    why, text, m = small_machine(got("LangRv.IMG"))
    x86 = got("LangX86.TXT").decode("latin-1").replace("\r", "")
    report("code generator: the language test compiles and runs to its end",
           "RVT lang 0" in log and why == "reset" and text.endswith("done\n"),
           f"stopped by {why}" + (f" after {m.steps} instructions, pc {m.pc:#x}" if m else "") +
           ("" if "RVT lang 0" in log else "\n" + log[-2500:]))
    a, b = text.splitlines(), x86.splitlines()
    differ = [f"line {n + 1}: RISC-V {p!r}, x86-64 {q!r}" for n, (p, q) in enumerate(zip(a, b)) if p != q]
    report("code generator: the language test prints what x86-64 prints",
           bool(b) and a == b, f"{len(b)} lines on x86-64, {len(a)} on RISC-V, {len(differ)} differ" +
           "".join("\n       " + d for d in differ[:15]))
    ran |= m.seen if m else set()
    report("code generator: compiling the language test twice gives the same file",
           bool(got("LangRv.IMG")) and got("LangRv.IMG") == got("LangRv2.IMG"),
           f"{len(got('LangRv.IMG'))} and {len(got('LangRv2.IMG'))} bytes")
    for name in ASSIGN:
        why, text, m = small_machine(got(f"{name}.IMG"))
        ran |= m.seen if m else set()
        fails = [line for line in text.splitlines() if line.startswith("FAIL ")]
        # Not for RISC-V: the "Const" cases read a small register variable as 8 bytes, b(I64). On RISC-V every
        # local is in memory, where the other 7 bytes aren't the variable's. assign.py leaves the same cases out
        # of AssignNoReg.HC, which is x86-64 with all variables in memory.
        other = [f for f in fails if not re.match(r"FAIL Ag_[IU]\d+_Const_", f)]
        apart = len(fails) - len(other)
        count = re.search(r"(\d+) checks, (\d+) failed\n(PASS|FAILED)\n$", text)
        report(f"code generator: assignments whose result is used, {name}",
               why == "reset" and count and int(count[1]) == counts[name] and int(count[2]) == len(fails) and not other,
               f"{counts[name]} tests; stopped by {why}; " +
               (f"{count[1]} checks, {len(other)} failed" if count else "no count") +
               (f", {apart} don't apply to variables in memory (b(I64) of a small variable)" if apart else "") +
               "".join("\n       " + f for f in other[:12]))
    unknown = llvm_refuses(ran)
    if unknown is None:
        print("--   the instructions that ran, read by LLVM: NOT TESTED, llvm-mc isn't installed")
    else:
        report("code generator: LLVM's disassembler knows every instruction that ran", ran and not unknown,
               f"{len(ran)} different words, {unknown} unknown to it")


def main():
    image = Path(sys.argv[1]).resolve()
    aot = sys.argv[2:3] == ["aot"]
    broken = sys.argv[2:3] == ["break"]
    compiler = Path(sys.argv[3]).resolve() if len(sys.argv) > 3 else None
    work = ROOT / "build/vm/riscv"
    shutil.rmtree(work, ignore_errors=True)
    work.mkdir(parents=True)
    cases = [text for text, _ in rvcases.cases()] + rvcases.PROGRAMS + [rvcases.far_program()]
    (work / "RvCases.TXT").write_bytes("\n====\n".join(cases).encode("latin-1"))
    (work / "SelfBuild.HC").write_text(GUEST)

    disk = work / "guest.raw"
    run("cp", "--sparse=always", "--reflink=auto", image, disk)
    data = bytearray(disk.read_bytes()[:616448 * 512])  # let the kernel find QEMU's SATA disk
    with open(disk, "r+b") as f:
        f.write(data.replace(b"CALICOS-DEV-USB!", b"CALICOS-DEV-SATA"))
    drive = f"{disk}@@{C_DRIVE}"
    job = (ROOT / "tools/tests/riscv/RvT.HC").read_text()
    if aot:  # the compiler's own copy: don't compile the source again
        fresh = '#include "C:/Temp/RiscV.HC"\n'
        assert job.count(fresh) == 1
        job = job.replace(fresh, "")
        if compiler:
            (work / "CompilerB.HH.Z").write_bytes(compress((ROOT / "src/System/Compiler/CompilerB.HH").read_bytes()))
            run("mcopy", "-o", "-i", drive, compiler, "::/System/Compiler/Compiler.BIN.Z")
            run("mcopy", "-o", "-i", drive, work / "CompilerB.HH.Z", "::/System/Compiler/CompilerB.HH.Z")
    if not aot:  # the code generator isn't in the compiler yet
        job += '#include "C:/Temp/RvGenT.HC"\n#include "C:/Temp/RvFunT.HC"\n'
    (work / "RvT.HC").write_text(job)
    for path in (ROOT / "src/System/Compiler/RiscV.HC", ROOT / "src/System/Arch/RiscV/Hello.HC",
                 ROOT / "src/System/Arch/RiscV/Hello.TXT", work / "RvT.HC",
                 ROOT / "src/System/Compiler/RiscVGen.HC", ROOT / "tools/tests/riscv/RvGenT.HC",
                 work / "RvCases.TXT", work / "SelfBuild.HC"):
        if not (aot and path.name == "RiscV.HC"):
            run("mcopy", "-o", "-i", drive, path, f"::/Temp/{path.name}")
    if not aot:
        for name in ("RvDrive.HC", "RvFunT.HC", "RuleRv.HC", "LangRv.HC", "LangX86.HC", "LangTest.HC"):
            run("mcopy", "-o", "-i", drive, ROOT / "tools/tests/riscv" / name, f"::/Temp/{name}")
        fun = (ROOT / "src/System/Compiler/RiscVFun.HC").read_text("latin-1")
        if broken:
            for good, bad in BREAKS:
                assert fun.count(good) == 1, good
                fun = fun.replace(good, bad)
        (work / "RiscVFun.HC").write_text(fun, "latin-1")
        run("mcopy", "-o", "-i", drive, work / "RiscVFun.HC", "::/Temp/RiscVFun.HC")
        counts = assign_projects(work)
        for name in ASSIGN:
            run("mcopy", "-o", "-i", drive, work / f"{name}.HC", f"::/Temp/{name}.HC")
        for name in ("Rv.HH", "Boot.HC", "Virt.HC"):    # the projects include them from their place in the system
            run("mcopy", "-o", "-i", drive, ROOT / "src/System/Arch/RiscV" / name, f"::/System/Arch/RiscV/{name}")
    text = qemu(work, "riscv", "RV-DONE", 400, "-smp", 2, "-m", 2048, "-drive",
                f"id=d0,if=none,format=raw,file={disk},cache=unsafe", "-device", "ide-hd,drive=d0,bus=ide.0")
    for name in ("RvLog.DD", "RvOut.BIN", "RvHello.IMG", "RvGen.IMG", "RuleRv.IMG", "LangRv.IMG", "LangRv2.IMG", "LangX86.TXT",
                 "AssignMem.IMG", "AssignLoc.IMG", "AssignMore.IMG"):
        subprocess.run(["mcopy", "-n", "-i", drive, f"::/Temp/{name}", str(work / name)],
                       stderr=subprocess.DEVNULL, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))
    disk.unlink()
    failed, names = 0, set()

    def report(name, ok, detail=""):
        nonlocal failed
        failed += not ok
        if not ok:
            names.add(name)
        print("ok  " if ok else "FAIL", name, detail, flush=True)

    def got(name):
        path = work / name
        return path.read_bytes() if path.exists() else b""

    log = got("RvLog.DD").decode("latin-1")
    print("the assembler inside the compiler" if aot else "RiscV.HC compiled from the tree")
    report("the job finished", "RV-DONE" in text and "RVT end" in log,
           "" if "RVT end" in log else "\n" + log[-1500:])
    out, at, wrong, same, refused = got("RvOut.BIN"), 0, [], 0, 0
    for n, case in enumerate(cases):
        if at + 8 > len(out):
            wrong.append((n, case, "no answer"))
            break
        errs, count = struct.unpack_from("<ii", out, at)
        words = list(struct.unpack_from(f"<{count}I", out, at + 8))
        at += 8 + 4 * count
        want = expected(case)
        if want is None:
            refused += 1
            if not errs or count:
                wrong.append((n, case, f"should be refused, got {count} words"))
        elif errs or words != want:
            wrong.append((n, case, f"{errs} mistakes, " + " ".join(f"{w:08x}" for w in words[:8]) +
                          " want " + " ".join(f"{w:08x}" for w in want[:8])))
        else:
            same += 1
    report("every case as the second assembler", not wrong and at == len(out) and same + refused == len(cases),
           f"{same} the same words, {refused} refused by both, {len(wrong)} wrong, of {len(cases)}" +
           "".join(f"\n       case {n} {c[:70]!r}: {why}" for n, c, why in wrong[:12]))
    report("a mistake is named with its line",
           "RISC-V line 2: the number doesn't fit in 12 bits" in log and
           "RISC-V line 3: there is no such label" in log)
    hello = got("RvHello.IMG")
    want = rvref.image(rvref.assemble((ROOT / "src/System/Arch/RiscV/Hello.TXT").read_text(), rvcases.BASE))
    report("hello image as the second assembler", hello == want and "RVT hello 0" in log,
           f"{len(hello)} bytes, wanted {len(want)}")
    for console in (True, False):
        m = rvsim.Machine(hello, rvcases.BASE, dbcn=console)
        why = m.run()
        report("hello in the small machine, " + ("new" if console else "old") + " SBI console",
               why == "reset" and m.out.decode("latin-1") == LINES, f"stopped by {why} after {m.steps} instructions")
    if not aot:
        m = rvsim.Machine(got("RvGen.IMG"), rvcases.BASE)
        why = m.run() if got("RvGen.IMG") else "no image"
        have = [rvsim.sx(m.x[r], 64) for r in (9, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 2)]
        want = [1000, 7, 107000, 248, -8, 41464, -24072, 0xA1, 1, 1, 11, 0x80300000 - (1 << 64)]
        want[-1] = rvsim.sx(0x80300000, 64)
        report("pieces of the code generator: a program made of them runs right",
               why == "reset" and have == want and "RVT gen 0 0" in log, f"stopped by {why}; s1-s11, sp: {have}")
        local = m.read(0x802FFFF0 - 16, 8), m.read(0x802FFFF0 - 8, 8)
        report("expression stack: constants and a local wait without a register, 40+2 is stored",
               local == (42, 0) and "RVT stack 300" in log, f"the local holds {local}")
        generator(got, log, report, counts)
    real = riscv_qemu(work / "RvHello.IMG", work) if hello else None
    if real is None:
        print("--   hello in QEMU for RISC-V: NOT TESTED, qemu-system-riscv64 isn't installed")
    else:
        said, ended = real
        report("hello in QEMU for RISC-V", LINES.splitlines()[0] in said and LINES.splitlines()[1] in said and ended,
               f"switched itself off: {ended}; it printed:\n" + said[-600:])
    if broken:  # the other two assignment programs may fail as well
        may = MUST_FAIL | {f"code generator: assignments whose result is used, {name}" for name in ASSIGN} | \
            {"code generator: the program of rules compiles and runs to its end"}  # it stops on a wild address
        good = MUST_FAIL <= names <= may
        print("broken on purpose: the checks that must fail did, and no other" if good
              else f"broken on purpose, but these failed: {sorted(names)}; wanted {sorted(MUST_FAIL)}")
        return not good
    print(f"{failed} failed" if failed else "all passed")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""The RISC-V assembler of the Calico C compiler, tested in CalicOS:

  tools/vmslot.sh run python3 -B tools/tests/riscv_vm.py build/calicos-REV.raw

CalicOS (x86-64, in QEMU) compiles src/System/Compiler/RiscV.HC as it is in this tree and assembles
every test line of tools/riscv/rvcases.py. Each must give the same 32-bit words as the second
assembler, tools/riscv/rvref.py, or be refused where that one refuses. Then it makes the hello image
(src/System/Arch/RiscV/Hello.TXT). The image must be the same as the second assembler's, run in the
small machine tools/riscv/rvsim.py, and, if qemu-system-riscv64 is installed, print its two lines in
QEMU and switch itself off.

The image only lends its kernel and compiler: any finished build will do. Works on a copy in
build/vm/riscv, one VM at a time, limit 150 s (it takes about 30). Exit 0: all passed.
"""
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools/riscv"))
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


def main():
    image = Path(sys.argv[1]).resolve()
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
    for path in (ROOT / "src/System/Compiler/RiscV.HC", ROOT / "src/System/Arch/RiscV/Hello.HC",
                 ROOT / "src/System/Arch/RiscV/Hello.TXT", ROOT / "tools/tests/riscv/RvT.HC",
                 work / "RvCases.TXT", work / "SelfBuild.HC"):
        run("mcopy", "-o", "-i", drive, path, f"::/Temp/{path.name}")
    text = qemu(work, "riscv", "RV-DONE", 150, "-smp", 2, "-m", 2048, "-drive",
                f"id=d0,if=none,format=raw,file={disk},cache=unsafe", "-device", "ide-hd,drive=d0,bus=ide.0")
    for name in ("RvLog.DD", "RvOut.BIN", "RvHello.IMG"):
        subprocess.run(["mcopy", "-n", "-i", drive, f"::/Temp/{name}", str(work / name)],
                       stderr=subprocess.DEVNULL, env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))
    disk.unlink()
    failed = 0

    def report(name, ok, detail=""):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", name, detail, flush=True)

    def got(name):
        path = work / name
        return path.read_bytes() if path.exists() else b""

    log = got("RvLog.DD").decode("latin-1")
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
    real = riscv_qemu(work / "RvHello.IMG", work) if hello else None
    if real is None:
        print("--   hello in QEMU for RISC-V: NOT TESTED, qemu-system-riscv64 isn't installed")
    else:
        said, ended = real
        report("hello in QEMU for RISC-V", LINES.splitlines()[0] in said and LINES.splitlines()[1] in said and ended,
               f"switched itself off: {ended}; it printed:\n" + said[-600:])
    print(f"{failed} failed" if failed else "all passed")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Run Calico C with CalicOS's own compiler in an ordinary Linux process, without a virtual machine (see host.c).

    host.py IMAGE [-c COMPILER.BIN[.Z]] [-s SRC] [-v] FILE.HC... run test programs; PASS in their C:/Temp/Test.TXT or not (-v: all output)
    host.py IMAGE [-c ...] [-s SRC] -new OUTDIR                 build SRC's compiler three times over, as newcc.sh does

The kernel, and the compiler unless -c names one, come from IMAGE (a finished build). About a second for each start.
It is for the work on the compiler. newcc.sh and lang.sh, in a virtual machine, stay the proof.
"""
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
TOP = HERE.parents[2]
sys.path.insert(0, str(TOP / "tools"))
from calicos_compress import compress, expand  # noqa: E402

HEADERS = "public extern I8i Option(I64i num,I8i val);\n" + "".join(f'#include "/System/{f}.HH"\n' for f in
                  ("Kernel/KernelA", "Compiler/CompilerA", "Kernel/KernelB", "Kernel/KernelC", "Compiler/CompilerB"))


class Host:
    def __init__(self, image, src, work):
        self.src, self.work, self.exe = Path(src), Path(work), Path(work) / "host"
        subprocess.run(["gcc", "-w", "-O1", "-fno-stack-protector", "-fno-builtin", "-fPIE", "-pie", "-o", self.exe,
                        HERE / "host.c"], check=True)
        text = (TOP / "tools/build.sh").read_text()
        start = next(int(line.split("=")[1].split()[0].split(";")[0]) for line in text.replace(" ", "\n").split("\n")
                     if line.startswith("C_START="))
        for name, out in (("::/Kernel.BIN.C", "kernel.bin"), ("::/System/Compiler/Compiler.BIN.Z", "compiler.Z")):
            subprocess.run(["mcopy", "-n", "-o", "-i", f"{image}@@{start * 512}", name, self.work / out], check=True,
                           env={"MTOOLS_SKIP_CHECK": "1", "PATH": "/usr/bin:/bin"})
        self.compiler = self.unpack(self.work / "compiler.Z")

    def unpack(self, path):
        data = Path(path).read_bytes()
        out = self.work / (Path(path).name + ".raw")
        out.write_bytes(expand(data) if str(path).endswith(".Z") else data)
        return out

    def run(self, text, out, name="job.HC", limit=120):
        """Compile and run text. Returns what it printed and the exit code; files it writes are in out."""
        job = Path(out) / name
        job.write_text(HEADERS + text, encoding="latin-1")
        p = subprocess.run([self.exe, self.work / "kernel.bin", self.compiler, self.src, out, job], capture_output=True,
                           timeout=limit)
        return p.stdout.decode("latin-1"), p.returncode


def main():
    args, compiler, src, new, files, verbose = sys.argv[2:], None, TOP / "src", None, [], False
    if not args:
        sys.exit(__doc__)
    while args:
        a = args.pop(0)
        if a == "-c":
            compiler = args.pop(0)
        elif a == "-s":
            src = args.pop(0)
        elif a == "-v":
            verbose = True
        elif a == "-new":
            new = Path(args.pop(0))
        else:
            files.append(Path(a))
    bad = 0
    with tempfile.TemporaryDirectory() as work:
        h = Host(sys.argv[1], src, work)
        if compiler:
            h.compiler = h.unpack(compiler)
        if new:
            new.mkdir(parents=True, exist_ok=True)
            for n in (1, 2, 3):
                said, code = h.run('Cmp("/System/Compiler/Compiler",,"C:/Temp/CompilerNew");;\n', work)
                made = Path(work) / "CompilerNew.BIN"
                if code or not made.exists() or "ERROR" in said:
                    sys.exit(said[-1500:] + f"\nexit {code}" + f"\nhost: compile {n} failed")
                (new / f"C{n}.BIN.Z").write_bytes(compress(made.read_bytes()))
                print(f"host: C{n} {made.stat().st_size} bytes")
                h.compiler = made.rename(Path(work) / f"C{n}.BIN")
            if (new / "C2.BIN.Z").read_bytes() != (new / "C3.BIN.Z").read_bytes():
                sys.exit("host: C2 differs from C3")
            print("host: C2 equals C3")
        for f in files:
            result = Path(work) / "Test.TXT"
            result.unlink(missing_ok=True)
            said, code = h.run(f.read_text(encoding="latin-1"), work, f.name)
            text = result.read_text(encoding="latin-1") if result.exists() else ""
            if code or not text.endswith("PASS\n"):
                bad = 1
                print(f"host: {f.stem} FAILED, exit {code}\n{text}{said[-(99999 if verbose else 700):] if code or not text else ''}")
            else:
                print(f"host: {f.stem} passed ({text.splitlines()[-2]})")
    return bad


if __name__ == "__main__":
    sys.exit(main())

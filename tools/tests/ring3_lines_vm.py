#!/usr/bin/env python3
"""Lines for the command line in ring 3 that once stopped the computer, or got out: each alone, then a good one.

python3 -B tools/tests/ring3_lines_vm.py build/calicos-REV.raw [--only NAME,NAME] [--dump]

The compiler is in ring 0. Whatever a line is made of, the system goes on and nothing of it runs there. With an image
without ring 3 it can't say anything. --dump: the guest's memory in build/ring3-lines/mem.bin when it has stopped.
"""
import shutil
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests.ssh_guest import Guest  # noqa: E402

RAN = b'FileWrite("::/Home/RING0.TXT","ran",3)'
PART = b"5;\n"
# name: the lines. A file's end inside a statement, and commands of a document in the line itself
CASES = {
    "dollar": b'U8 *w=DirCur;$"in %s\\n",w;',
    "dollar-num": b'I64 q=5;$"in %d\\n",q;',
    "no-enter": b"U8 *w=DirCur;",
    "cut": b"I64 q=$",
    "cut-sum": b"I64 q=1+$",
    "cut-call": b"U8 *w=DirCur$",
    "cut-array": b"I64 q[3]={1,2$",
    "cut-open": b"I64 q[]={1,2,$",
    "cut-text": b'U8 *q="abc$',
    "cut-static": b"U0 Fq() {static I64 q=ToI64(Sqrt(4))$",
    "part": b'I64 q=\n#include "Part"\n"%d\\n",q;',
    "part-call": b'I64 q=ToI64(Sqrt(4))+\\\n#include "Part"',
    "command": b'$MU,"x",LE=' + RAN + b'$ "no\\n";',
    "command-exe": b'$TX,"x"#exe {' + RAN + b';}$ "no\\n";',
    "array-text": b"I64 ar3[2] LIST ={1,2,3,4,5,6,7,8,9};",
    "bool-in-list": b'U8 *st=StrNew("kept"); I64 arrarr[4]={1, Bool 2,3,4};',
    "stars": b"U8 *st=StrNew(" + b"*" * 3000 + b'"kept");',
    "braces": b"F64 f=1.0/3;" + b"{" * 6000 + b" f*3;",
}


def main():
    args = [a for a in sys.argv[1:] if a[0] != "-"]
    only = args[1].split(",") if "--only" in sys.argv else list(CASES)
    folder = ROOT / "build/ring3-lines"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    bad = 0

    def say(ok, text):
        nonlocal bad
        bad += not ok
        print("ok  " if ok else "FAIL", text, flush=True)

    def start():
        return Guest(Path(args[0]).resolve(), folder, extra=[("Home/Part.HC", PART)] + [
            (f"Home/L{i}.TXT", CASES[n]) for i, n in enumerate(only)])

    g = start()
    try:
        for i, n in enumerate(only):
            try:
                out = g.do(f'Cd("::/Home");U8 *ls{i}=FileRead("::/Home/L{i}.TXT");R3Shell(ls{i});'
                           f'R3Shell("\\"still %d\\\\n\\",6*7;\\n");', 40)
                (folder / f"{n}.txt").write_text(out)
                ran = g.ask('rb=MStrPrint("%d",FileFind("::/Home/RING0.TXT"));if (*rb!=\'0\') Del("::/Home/RING0.TXT");')
                say(ran == "0", f"{n}: nothing of it ran in the compiler")
                if n in ("dollar", "no-enter"):
                    say("ERROR" not in out, f"{n}: it is compiled")
                say("still 42" in out, f"{n}: the system goes on, and a good line runs")
            except (TimeoutError, RuntimeError, OSError) as e:
                say(False, f"{n}: the computer stopped ({type(e).__name__})")
                g.shot(f"{n}-stopped")
                if "--dump" in sys.argv:
                    g.monitor(f"pmemsave 0 0x40000000 {folder}/mem.bin")
                    time.sleep(5)
                    return 1
                g.stop()
                g = start()
    finally:
        g.stop()
    print(f"{bad} failed, see {folder}" if bad else "all passed")
    return bool(bad)


if __name__ == "__main__":
    sys.exit(main())

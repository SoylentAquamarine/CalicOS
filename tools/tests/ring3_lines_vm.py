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

# Sources whose file has a document command in its name: no message of the compiler may run it. What each brings up
SOURCES = {
    "size": b"U0 F()\n{\n  asm {\n    INC [RAX]\n  }\n}\n",
    "size-top": b"asm {\nAA_BB::\n  INC [RAX]\n  ADD [RAX],1\n  RET\n}\n",
    "reg-try": b"U0 F()\n{\n  I64 reg RSI i=1;\n  try i++;\n  catch i=2;\n  \"%d\\n\",i;\n}\nF;\n",
    "reg-twice": b"U0 F()\n{\n  I64 reg RSI i=1,reg RSI j=2;\n  \"%d\\n\",i+j;\n}\nF;\n",
    "error": b"U0 F()\n{\n  I64 i=nothere;\n}\nF;\n",
    "unused": b"U0 F(I64 i)\n{\n  I64 k;\n}\nF(1);\n",
    "label": b"U0 F()\n{\n  goto nowhere;\n}\nF;\n",
}
# Bare in the text; inside the quotes of a link; begun only: the next dollar of anyone ends it; one dollar
NAMES = ("P$$FG,R0Mark()$$", "P$$ER$$FG,R0Mark()$$", "P$$FG,R0Mark(),", "P$$x")
HELP = b'#help_index "Zzz"\npublic U0 HcF()\n{//Says $$FG,R0Mark()$$ it\n}\n'


def main():
    args = [a for a in sys.argv[1:] if a[0] != "-"]
    only = args[1].split(",") if "--only" in sys.argv else [*CASES, "names"]
    with_names = "names" in only    # the sources with odd names
    only = [n for n in only if n != "names"]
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
            (f"Home/L{i}.TXT", CASES[n]) for i, n in enumerate(only)] + [
            (f"Home/N{i}.TXT", s) for i, s in enumerate(SOURCES.values())] + [("Home/Hc.HC", HELP)])

    def marked():
        return g.ask('rb=MStrPrint("%d",FileFind("::/Home/RING0.TXT"));if (*rb!=\'0\') Del("::/Home/RING0.TXT");') != "0"

    def names():
        g.do('I64 R0Mark() {FileWrite("::/Home/RING0.TXT","ran",3);return 4;}')
        g.do('"$$FG,R0Mark()$$here\\n";')
        say(marked(), "a print in ring 0 does run it, so this can be seen")
        for i, (n, src) in enumerate(SOURCES.items()):
            for j, name in enumerate(NAMES):
                f = f'"::/Home/{name}{i}.HC"'
                out = g.do(f'FileWrite({f},FileRead("::/Home/N{i}.TXT"),{len(src)});"E=%d\\n",R3Make({f},"::/Home/NOut");')
                (folder / f"name-{n}-{j}.txt").write_text(out)
                said = "WARNING" in out or "ERROR" in out
                g.do('"$$FG,8$$ a plain print $$FG$$\\n";')
                say(said and not marked(), f"a command in the file's name, {n} {j}: shown, not run")
        g.do('PrintWarn("%s\\n","$$FG,R0Mark()$$");PrintErr("%s\\n","$$FG,R0Mark()$$");')
        say(not marked(), "nor in any warning or error")
        g.do('PrintWarn("%s\\n","$$FG,R0Mark(),");"rest $$FG$$\\n";PrintErr("%s\\n","$$FG,R0Mark(),");"rest $$FG$$\\n";')
        say(not marked(), "nor in one that is begun there and ended by another print")
        g.do('"$$FG,";PrintWarn("R0Mark()$$ %s\\n","R0Mark()$$");"$$FG$$\\n";')
        say(not marked(), "nor in one that is begun before and goes on there")
        g.do('#include "::/Home/Hc"\nWho("+p",,"Zzz");')
        say(not marked(), "nor in a comment that the help shows")
        g.do('class CZz {U8 *a,b[64];};CZz zz;zz.a="$$FG,R0Mark()$$ 5";MemSet(zz.b,\'x\',60);zz.b[60]=0;')
        out = g.do('ClassRep(&zz,"CZz");')
        (folder / "classrep.txt").write_text(out)
        say(not marked() and "$$FG,R0Mark()$$ 5" in out, "nor in a text that ClassRep shows: it is shown as it is")
        say("x" * 40 in out and "x" * 41 not in out, "ClassRep shows 40 letters")
        g.do('"$$FG,R0Mark()$$here\\n";')
        say(marked(), "afterwards the system's own prints are as before")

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
        if with_names:
            names()
    finally:
        g.stop()
    print(f"{bad} failed, see {folder}" if bad else "all passed")
    return bool(bad)


if __name__ == "__main__":
    sys.exit(main())

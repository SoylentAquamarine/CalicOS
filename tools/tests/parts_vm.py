#!/usr/bin/env python3
"""Programs in ring 3 that take in more sources while they run: python3 -B tools/tests/parts_vm.py IMAGE [--src]
The programs are in tools/tests/parts. About a minute and a half; pictures in build/parts.
--src: src/System/Ring3 from this checkout. The image's compiler must know #needs parts already.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT), str(ROOT / "tools")]
from calicos_compress import compress  # noqa: E402
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
PART = "I64 Who() {return %d;}\nran+=%d;\n;\n"
FILES = {
    "Programs/Parts/Own/A.HC": PART % (1, 10) + "I64 OnlyA() {return 5;}\n;\n",
    "Programs/Parts/Own/B.HC": PART % (2, 100),
    "Programs/Parts/Own/C.HC": PART % (4, 1),
    "Programs/Parts/Own/Bad.HC": "I64 Who() {return nothing_like_it;}\n;\n",
    "Programs/Parts/Own/Exe.HC": "#exe {FileWrite(\"::/Home/EVIL.TXT\",\"x\",1);}\n;\n",
    "Programs/Parts/Own/Steal.HC": "#include \"::/etc/SECRET\"\n;\n",
    "Programs/Parts/Own/Only.HC": "#define NOTHING_ELSE 1\n",
    "Programs/Parts/Own/Deep.HC": "#include \"C:/Programs/Parts/Deep/D\"\n;\n",
    "Programs/Parts/Deep/D.HC": PART % (6, 1),
    "Programs/Held/Own/A.HC": "I64 A() {return 1;}\n;\n",
    "Programs/Many/Own/A.HC": PART % (1, 1),
    "Programs/Loop/Own/Bad2.HC": "U0 X()\n{\n" + "  ran=ran*3+1;\n" * 400 + "}\nX;\n;\n",
    "Home/Parts/Mine.HC": PART % (3, 1000),
    "Home/Parts/Beside.HC": "#include \"C:/Home/Music/M\"\n;\n",
    "Home/Music/M.HC": PART % (7, 1),
    "Home/Held/Mine.HC": "I64 Mine() {return 1;}\n;\n",
    "etc/SECRET.HC": "I64 secret=1;\n",
    "Programs/Leak/Needs.HC": "# needs\tparts \"~/Leak\" \"yours\"\n;\n",
    "Programs/Leak/Own/Var.HC": "I64 thing=5;\nI64 Who() {return thing;}\n;\n",
    "Programs/Leak/Own/Small.HC": "I64 Who() {return 8;}\nran++;\n" + "I64 Fill() {I64 i,n=0; for (i=0;i<9;i++) n+=i*i; return n;}\n;\n",
    "Programs/Leak/Own/Use.HC": "LkOuter lko;\nI64 Use() {lko.in.b=40; return lko.in.b+sizeof(LkOuter);}\n;\n",
    "Programs/Leak/Own/Long.HC": "class LkInner {I64 a,b;};\nclass LkOuter {LkInner in;};\nI64 Ghost() {return 1;}\n" + "ran++;\n" * 1500 + ";\n",
    "Programs/Leak/Own/Bad.HC": "#define ONE 1\nclass CBad {I64 a,b[10]; U8 *c;};\nCBad all[100];\nI64 Good(I64 a,I64 b=ONE) {return a+b;}\n"
                                + "I64 Who() {CBad x; x.a=1; return nothing_like_it;}\n;\n",
    "Programs/Leak/Own/Much.HC": "".join(f"I64 Much{i}(I64 a,I64 b) {{return a*{i}+b;}}\n" for i in range(3000)) + "nothing_like_it;\n;\n",
    "Programs/Leak/Own/TooBig.HC": "//" + "x" * 0x100000 + "\n;\n",
    "Home/Leak/Mine.HC": PART % (1, 1),
    "Home/Leak/Mine.HC.Z": PART % (1, 1),
    "Home/Leak/Big.HC.Z": "//" + "x" * 0x100000 + "\n" + PART % (1, 1),
    "Home/Leak/Includes.HC": "#include \"Big\"\n;\n",
    "Home/Leak/" + "L" * 114 + ".HC": PART % (1, 1),
    "Home/R3_1234_notes.TXT": "mine",
    "Home/Ring3/Tmp/1234_L.PRJ": "left by a program that is gone",
}
GUEST = r'''
U0 Change(I64)
{//Changes a part while its program runs
  while (!FileFind("~/Ring3/Files/Parts/change.TXT")) Sleep(50);
  FileWrite("::/Programs/Parts/Own/C.HC","I64 Who() {return 5;}\n;\n",24);
  FileWrite("~/Ring3/Files/Parts/changed.TXT","x",1);
}
U0 Marks(CTask *task)
{//Writes down how much memory is used: everywhere, and by the task of the program
  U8 *name,*st,*to,*was=NULL;
  while (TRUE) {
    if (FileFind("~/Ring3/Files/Leak/mark.TXT") && (name=FileRead("~/Ring3/Files/Leak/mark.TXT"))) {
      if (*name && (!was || StrCmp(was,name))) {
	Free(was);
	was=name;
	st=MStrPrint("%d %d %d",sys_code_bp->used_u8s/1024,task->data_heap->used_u8s/1024,
		task->r3_proc && HashFind("Ghost",task->r3_proc->syms,HTT_EXPORT_SYS_SYM)!=NULL);
	to=MStrPrint("::/Home/OUT/%s.TXT",name);
	FileWrite(to,st,StrLen(st));
	to=MStrPrint("~/Ring3/Files/Leak/%s-ok.TXT",name);
	FileWrite(to,"x",1);
      } else
	Free(name);
    }
    Sleep(50);
  }
}
U0 Say(U8 *name)
{
  U8 *to=MStrPrint("::/Home/OUT/%s.TXT",name);
  FileWrite(to,"x",1);
  Free(to);
}
U0 Screen(U8 *name)
{
  I64 z;
  U8 *b=DocSave(DocPut,&z),*to=MStrPrint("::/Home/OUT/%s.TXT",name);
  FileWrite(to,b,z);
  Free(b);
  Free(to);
  DocClear;
}
I64 Used() {return sys_code_bp->used_u8s;}
U0 Ends()
{//Ends a program's task at ten different moments
  I64 i,j,n0=0,n1,left=0,longest=0;
  CTask *t;
  CDirEntry *d,*d1;
  U8 *st;
  for (i=0;i<12;i++) {
    t=User("R3App(\"::/Programs/Loop/Run.HC\");\n");
    for (j=0;j<2000 && TaskValidate(t) && !t->r3_proc;j++) Sleep(10);	//Until it has compiled: how long depends on the PC
    if (j>longest) longest=j;
    if (!TaskValidate(t) || !t->r3_proc) left|=0x100;	//It should be at work
    Sleep(300+i*37);
    Kill(t);
    Sleep(1500);
    if (i==1) n0=Used;
  }
  n1=Used;
  R3TmpClean;
  d=FilesFind("~/Ring3/Tmp/*");
  for (d1=d;d1;d1=d1->next) if (!(d1->attr&RS_ATTR_DIR)) left++;
  DirTreeDel(d);
  st=MStrPrint("%d %d %d",(n1-n0)/1024,left,longest*10);
  FileWrite("::/Home/OUT/ends.TXT",st,StrLen(st));
  Free(st);
}
Sleep(8000);
WinToTop(Fs);
DirMk("::/Home/OUT");
DocClear;
Spawn(&Change,NULL,"Change");
R3App("::/Programs/Parts/Run.HC");
Screen("screen1");
Say("ask1");
R3App("::/Programs/Held/Run.HC");
Screen("screen2");
R3App("::/Programs/Held/Run.HC");
R3App("::/Programs/Held/Run.HC");
Screen("screen3");
FileWrite("::/Programs/Held/Own/A.HC","I64 A() {return 2;}\n;\n",22);
WinToTop(Fs);
Say("ask4");
R3App("::/Programs/Held/Run.HC");
R3App("::/Programs/Many/Run.HC");
Screen("screen4");
Ends;
WinToTop(Fs);
Del("~/Ring3/Files/Many/many.TXT");
FileWrite(MStrPrint("~/Ring3/Tmp/%X_P.PRJ",Fs),"x",1);	//As if a task that was ended had had this address
R3App("::/Programs/Many/Run.HC");
DocClear;
Spawn(&Marks,Fs,"Marks");
R3App("::/Programs/Leak/Run.HC");
Screen("screen5");
Say("END");
;
'''


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/parts"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/{f}", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    if "--src" in sys.argv:
        for f in sorted((ROOT / "src/System/Ring3").glob("*.HC")):
            sv.run("mcopy", "-o", "-i", c, f, f"::/System/Ring3/{f.name}")
        sv.run("mdel", "-i", c, "::/System/Kernel/KernelA.HH.Z", ok=False)
        sv.run("mcopy", "-o", "-i", c, ROOT / "src/System/Kernel/KernelA.HH", "::/System/Kernel/KernelA.HH")
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    for d in ["Programs/" + n for n in ("Parts", "Parts/Own", "Parts/Deep", "Held", "Held/Own", "Many", "Many/Own", "Loop",
                                        "Loop/Own", "Leak", "Leak/Own")] + [
                                            "Home/Parts", "Home/Music", "Home/Held", "Home/Leak", "Home/Ring3", "Home/Ring3/Tmp"]:
        sv.run("mmd", "-i", c, "::/" + d, ok=False)
    for name, text in FILES.items():
        put(name, compress(text.encode()) if name[-2:] == ".Z" else text.encode())
    for name in ("Parts", "Held", "Many", "Loop", "Leak"):
        put(f"Programs/{name}/Run.HC", (ROOT / f"tools/tests/parts/{name}.HC").read_bytes())
    put("Home/G.HC", GUEST.encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/v.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(text):
        vm.stdin.write(text.encode() + b"\n")
        vm.stdin.flush()

    def wait(seconds, done=lambda: False):
        end = time.time() + seconds
        while time.time() < end and not done():
            for _ in range(2):  # QEMU on this PC misses finished disk reads unless it is spoken to
                say("info status")
                time.sleep(.25)
        return done()
    began = time.time()
    try:
        for step, keys, to in (("ask1", ("right", "right", "ret"), 90), ("ask4", ("ret",), 60)):
            if not wait(to, lambda: get(f"Home/OUT/{step}.TXT")):
                break
            wait(3)
            say(f"screendump {folder}/{step}.ppm")
            wait(1)
            for key in keys:
                say("sendkey " + key)
                wait(.5)
        wait(240, lambda: get("Home/OUT/END.TXT"))
        say(f"screendump {folder}/end.ppm")
        wait(1)
    finally:
        vm.kill()
        vm.wait()
    failed = 0

    def check(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)
    kept = lambda f, p="Parts": get(f"Home/Ring3/Files/{p}/{f}.TXT")  # noqa: E731

    def same(what, p="Parts", **want):
        got = {k: kept(k.strip("_").replace("_", "-"), p) for k in want}
        check(got == {k: str(v) for k, v in want.items()}, f"{what}: {got}")
    check(bool(get("Home/OUT/END.TXT")), f"finished, {time.time()-began:.0f} s")
    check(sorted(kept("own").split()) == ["A", "B", "Bad", "C", "Deep", "Exe", "Only", "Steal"], "the names beside the program")
    same("two parts with the same names", loadA=1, whoA=1, ran=10, loadB=1, whoB=2, oldA=1)
    same("only the last part's names", early=0, main=0, onlyA=0)
    same("what doesn't compile, #exe, a source from elsewhere", bad=0, afterbad=0, exe=0, steal=0, only=0)
    check(not get("Home/EVIL.TXT"), "#exe didn't run")
    same("one that includes what wasn't counted", deep=-13)
    same("and it goes on", again=1, whoagain=2)
    same("wrong names, addresses and sizes", walls=0)
    same("changed while the program runs", change=1, loadC=-13)
    check(kept("mine").split() == ["Beside", "Mine"] or sorted(kept("mine").split()) == ["Beside", "Mine"], "the person's own")
    same("a stranger: afterwards no network and no setting that is compiled", reg=1, loadMine=1, whoMine=3, net=0, reg2=0)
    same("nothing beside the person's folder", up=-13, beside=0, end=1)
    check(get("Home/Ring3/Reg/Parts/Parts-Kept.TXT") == "I64 kept=2;\n", "the setting is the one from before")
    same("allowed the network: no stranger, its own part yes", "Held", _1_net=1, _1_names=0, _1_mine=-13, _1_own=1)
    same("a stranger first: always allowed doesn't count", "Held", _2_mine=1, _2_net=0)
    same("the next start: allowed, not asked", "Held", _3_net=1, _3_mine=-13, _3_own=1)
    same("a part was changed: asked again", "Held", _4_net=0)
    check(get("etc/allowed.txt").count("\n") == 1, "one line in the list")
    same("no more than 64", "Many", many=64, why=-12)
    ends = get("Home/OUT/ends.TXT").split()
    check(len(ends) == 3 and int(ends[0]) < 2048 and ends[1] == "0",
          f"ended in the middle, 12 times: KB lost in 10, files left, longest start in ms: {ends}")
    check(get("Home/R3_1234_notes.TXT") == "mine", "a file of the person's that is called R3_1234_notes.TXT is still there")
    check(sorted(kept("own", "Leak").split()) == ["Bad", "Long", "Much", "Small", "Use", "Var"],
          f"#needs  parts with more blanks; too big isn't listed: {kept('own', 'Leak').split()}")
    same("a variable isn't found as a function", "Leak", var=1, varfun=0, varwho=1)
    same("too many statements; nothing of it is left behind", "Leak", long=0, small=1, ghost=0)
    use = [[int(n) for n in get(f"Home/OUT/m{i}.TXT").split()] or [0, 0] for i in range(4)]
    ghost = get("Home/OUT/ghost.TXT").split()
    check(len(ghost) == 3 and ghost[2] == "0", f"the kernel doesn't know its function either: {ghost}")
    same("a class from before that it filled in can still be used", "Leak", use=1, used=56)
    lost = use[1][1]-use[0][1]  # See the limit for mistakes in Parts.HC. Without one this is what each costs
    check(0 < lost < 2500, f"50 that don't compile: KB more of the program's task: {lost}")
    lost = [b-a for a, b in zip(use[1], use[2])]
    check(use[2][0] > 0 and max(lost) < 200, f"20 that don't fit: KB more in all, and of the program's task: {lost}")
    lost = use[3][1]-use[2][1]
    check(0 < int(kept("mistakes", "Leak") or 0) < 100 and kept("nomore", "Leak") == "-12" and 0 < lost < 50000,
          f"long ones with a mistake are refused after {kept('mistakes', 'Leak')}, {lost} KB")
    check(kept("mine", "Leak").split() == ["Includes", "Mine"],
          f"the person's: none twice, too big or too long a name: {[n[:12] for n in kept('mine', 'Leak').split()]}")
    same("too big when it is unpacked", "Leak", big=0, includes=0, mineok=1, end=1)
    for i in range(1, 6):
        (folder / f"screen{i}.txt").write_text(get(f"Home/OUT/screen{i}.TXT"))
    raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

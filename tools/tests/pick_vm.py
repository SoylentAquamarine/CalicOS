#!/usr/bin/env python3
"""Files that the person picks for a program in ring 3: python3 -B tools/tests/pick_vm.py IMAGE [--src]
The programs are in tools/tests/pick. About two minutes; pictures in build/pick: look at them too.
--src: the system's side from this checkout. The limits are made small in the test's copy: 30 files and
128 KB in a new folder, 60 numbers.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
FILES = {
    "Home/Pics/one.TXT": "the first", "Home/Pics/two.TXT": "the second", "Home/Pics/old.TXT": "old",
    "Home/Pics/A long name.TXT": "long", "Home/Pics/sub/in.TXT": "deeper", "Home/Pics/Keys.HC": "secret",
    "Home/Pick/Mine.HC": "I64 Mine() {return 1;}\n;\n",
    **{f"Home/Pics/m{i}.TXT": "m" for i in range(80)},
}
GUEST = r'''
U0 Put(U8 *name,I64 val)
{
  U8 *to=MStrPrint("::/Home/OUT/%s.TXT",name),*st=MStrPrint("%d",val);
  FileWrite(to,st,StrLen(st));
  Free(st);
  Free(to);
}
U0 For(U8 *name)
{
  U8 *f=MStrPrint("~/Ring3/Files/Pick/%s.TXT",name);
  while (!FileFind(f)) Sleep(100);
  Free(f);
  Sleep(500);
}
I64 Asking()
{//How many of the system's questions are open
  I64 n=0;
  CTask *t=adam_task;
  do {
    if (!StrCmp(t->task_name,"Permission")) n++;
    t=t->next_task;
  } while (t!=adam_task);
  return n;
}
U0 Ends()
{
  I64 i,n0=0,open=0;
  CTask *t;
  for (i=0;i<12;i++) {
    R3Open("::/Programs/Loop/Run.HC","C:/Home/Pics/one.TXT");
    while (!Asking) Sleep(20);
    Sleep(i*61);
    t=sys_focus_task;
    while (t && !t->r3_proc && t->parent_task) t=t->parent_task;
    if (t && t->r3_proc) Kill(t);
    Sleep(1500);
    open+=Asking;
    if (i==1) n0=sys_code_bp->used_u8s;
  }
  Put("ends",(sys_code_bp->used_u8s-n0)/1024);
  Put("open",open);
}
Sleep(8000);
DirMk("::/Home/OUT");
FileWrite("::/Home/Pics/packed.TXT.Z","packed packed packed packed",27);
Del("::/etc/Walled.TXT",,,FALSE);
R3Open("::/Programs/Pick/Run.HC","C:/Home/Pics/one.TXT",TRUE);
For("ask8");
R3Open("::/Programs/Pick/Run.HC","C:/Home/Pics/two.TXT",TRUE);
For("end");
Put("walled",DocWalled("C:/Home/Pics/save.TXT")+2*DocWalled("D:/home/pics/SAVE.TXT.Z")+4*DocWalled("C:/Documents/Out/sub/deep/b.TXT")+
	8*DocWalled("C:/Home/Pics/two.TXT")+16*DocWalled("C:/Documents/Outer/x.TXT")+32*DocWalled("C:/Home/Pics/save.TXT2"));
Sleep(1500);
R3Open("::/Programs/Pick/Run.HC","C:/Home/Pics/two.TXT",TRUE);
For("2end");
FileWrite("::/etc/Picked-Pick.TXT","\n",1);
r3_kept_gen++;
FileWrite("~/Ring3/Files/Pick/go.TXT","x",1);
For("2end2");
Sleep(1500);
R3Open("::/Programs/Pick/Run.HC","C:/Home/Pics/two.TXT",TRUE);
For("3end");
Sleep(1500);
Ends;
Put("END",1);
;
'''
# What is pressed at each question. The first button has the keys. ask3: Keys.HC first, which is refused
STEPS = (("ask1", ("right", "ret")), ("ask2", ("shift-esc",)), ("ask3", ("down", "down", "ret", "=2", "ret", "=3", "down", "down", "down", "ret")), ("ask4", ("ret",)),
         ("ask5", ("ret", "=3", "ret", "=3", "esc")), ("ask6", ("ret", "=3", "right", "ret")), ("ask7", ("right", "ret")))


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/pick"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/{f}", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    if "--src" in sys.argv:
        files = [f"System/Ring3/{f.name}" for f in sorted((ROOT / "src/System/Ring3").glob("*.HC"))]
        for f in files + ["System/Kernel/KernelA.HH", "System/Adam/DolDoc/DocFile.HC"]:
            sv.run("mdel", "-i", c, f"::/{f}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, ROOT / "src" / f, f"::/{f}")
    head = get("System/Kernel/KernelA.HH") or (ROOT / "src/System/Kernel/KernelA.HH").read_text("latin-1")
    for old, new in (("R3K_NEW_FILES	20000", "R3K_NEW_FILES	30"), ("R3K_NEW_SIZE	0x10000000", "R3K_NEW_SIZE	0x20000"),
                     ("R3K_MAX		1200", "R3K_MAX		60")):
        assert head.count(old) == 1, old
        head = head.replace(old, new)
    sv.run("mdel", "-i", c, "::/System/Kernel/KernelA.HH.Z", ok=False)
    put("System/Kernel/KernelA.HH", head.encode("latin-1"))
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    for d in ("Programs/Pick", "Programs/Loop", "Home/Pics", "Home/Pics/sub", "Home/Pick"):
        sv.run("mmd", "-i", c, "::/" + d, ok=False)
    for name, text in FILES.items():
        put(name, text.encode())
    for name in ("Pick", "Loop"):
        put(f"Programs/{name}/Run.HC", (ROOT / f"tools/tests/pick/{name}.HC").read_bytes())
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
    kept = lambda f: get(f"Home/Ring3/Files/Pick/{f}.TXT")  # noqa: E731
    began = time.time()
    try:
        for i, (step, keys) in enumerate(STEPS):
            if not wait(60 if i else 90, lambda: kept(step)):
                print("FAIL never came to", step, flush=True)
                break
            wait(3)
            n = 0
            for key in keys:
                if key[0] == "=":
                    wait(float(key[1:]))
                    continue
                n += 1
                say(f"screendump {folder}/{step}-{n}.ppm")
                wait(.7)
                say("sendkey " + key)
                wait(.5)
        wait(150, lambda: get("Home/OUT/END.TXT"))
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

    def same(what, want):
        got = {k: kept(k) for k in want}
        check(got == {k: str(v) for k, v in want.items()}, f"{what}: {got}")
    check(bool(get("Home/OUT/END.TXT")), f"finished, {time.time()-began:.0f} s")
    same("opened in Files: a number, its name, size and text",
         {"one": 0, "more": 0, "info": 1, "size": 9, "name": "one.TXT", "read": "the first"})
    same("wrong numbers, addresses, sizes, and rights it doesn't have", {"walls": 0})
    same("the folder around it, and the program went on meanwhile", {"around": 1, "went": 1})
    names = kept("names").split("\n")
    check({"one.TXT", "two.TXT", "A long name.TXT", "sub/"} <= set(names), f"its names: {names[:8]}...")
    same("files in it", {"two": "the second", "again": 1, "long": "long", "packed": "packed packed packed packed"})
    same("ways out of the folder", {"badnames": 0})
    same("nothing picked", {"none": 0})
    check(kept("picked") == "A long name.TXT" and kept("picked-read") == (FILES.get("Home/Pics/" + kept("picked")) or "?"),
          f"picked in the system's window: {kept('picked')} {kept('picked-read')!r}")
    same("names that can't be saved", {"badsave": 0})
    same("saved, and not read before that", {"before": 0, "write": 1, "write2": 1, "after": "saved2"})
    check(get("Home/Pics/save.TXT") == "saved2", "the file is there")
    same("there is one already: kept", {"keep": 0})
    check(get("Home/Pics/two.TXT") == "the second", "it is as it was")
    same("replaced after a yes", {"replace": 1, "notread": 0})
    check(get("Home/Pics/old.TXT") == "new", "it is the new one")
    same("a new folder", {"put1": 1, "put2": 1, "put3": 1, "same": 0, "out": 0, "newread": 0})
    out = [get("Documents/Out/" + f) for f in ("a.TXT", "sub/deep/b.TXT")]
    check(out == ["aaa", "bb"], f"its files: {out}")
    check(not get("x.TXT") and not get("Documents/x.TXT"), "nothing beside it")
    # 30 with a.TXT, sub, deep, b.TXT, only and many. The folder in "a.TXT/x" can't be made and doesn't count
    same("no more than 30 files and folders, and not too large", {"files": 24, "big": 0})
    same("remembered", {"keepit": 1, "keepsave": 1})
    same("a number after closing", {"closed": -9})
    same("opened while it runs: it comes to the same window", {"second": "the second"})
    n = kept("numbers")
    check(n.isdigit() and 45 <= int(n) < 60, f"no more than 60 numbers: {n}")
    same("no stranger after a yes", {"held": -13})
    check(get("Home/OUT/walled.TXT") == "7", f"opens as plain text: {get('Home/OUT/walled.TXT')}")
    same("the next start: what it remembers, and no old number", {"2read": "the first", "2more": 0, "2three": -9})
    check("two.TXT" in kept("2names"), "the remembered folder")
    same("taken back while it runs", {"2gone": 0})
    same("with a stranger in it: nothing", {"3pick": 0, "3raw": -13})
    check(get("Home/Ring3/Files/Loop/given.TXT") == "1", "the one that is ended got its file")
    ends = get("Home/OUT/ends.TXT"), get("Home/OUT/open.TXT")
    check(ends[0].lstrip("-").isdigit() and int(ends[0]) < 2048 and ends[1] == "0",
          f"ended with the window open, 12 times: KB lost in 10, windows left: {ends}")
    raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

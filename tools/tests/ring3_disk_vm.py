#!/usr/bin/env python3
"""Programs in ring 3 while the disk is full: python3 -B tools/tests/ring3_disk_vm.py IMAGE [--src]
What is remembered is written later, a song or a question that fails leaves nothing, parts and names are as before,
a picked file that changes is never read half, and a program that ends then gives its memory back. About two
minutes. The program is in tools/tests/ring3_disk. --src: src/System/Ring3 and KernelA.HH from this checkout.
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
GUEST = r'''
U0 Put(U8 *name,U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv),*to=MStrPrint("::/Home/OUT/%s.TXT",name);
  FileWrite(to,st,StrLen(st));
  Free(st);
  Free(to);
}
CTask *main_task;
Bool race=FALSE;
U0 Race(I64)
{
  U8 *a=MAlloc(300000),*b=MAlloc(7000);
  MemSet(a,'a',300000);
  MemSet(b,'b',7000);
  race=TRUE;
  while (race) {
    FileWrite("C:/Home/Pics/one.TXT",a,300000);
    Sleep(1);
    FileWrite("C:/Home/Pics/one.TXT",b,7000);
    Sleep(1);
  }
}
I64 fills=0,large=0;
Bool One(U8 *name,I64 size)
{
  U8 *buf=CAlloc(size);
  Bool ok=FALSE;
  try
    ok=FileWrite(name,buf,size)!=0;
  catch {
    Fs->catch_except=TRUE;
    DrvsRelease();
    BlkDevsRelease();
  }
  Free(buf);
  return ok;
}
U0 Fill(I64 size)
{//Until nothing of this size fits
  U8 *name;
  Bool ok=TRUE;
  while (ok) {
    name=MStrPrint("C:/Home/FILL/F%d",fills++);
    ok=One(name,size);
    Free(name);
  }
}
U0 Full()
{
  DirMk("C:/Home/FILL");
  Fill(0x1000000);
  if (!large) large=fills;
  Fill(0x100000);
  Fill(0x10000);
  Fill(0x200);
  Fill(0x200);
}
U0 Room()
{//The large ones stay
  U8 *name;
  while (fills>large) {
    name=MStrPrint("C:/Home/FILL/F%d",--fills);
    if (FileFind(name)) Del(name,,,FALSE);
    Free(name);
  }
}
I64 songs=-1,keep=-1,heap0=0,heap1=0;
I64 Songs()
{//How many tasks for songs there are
  I64 n=0;
  CTask *t=main_task->next_child_task;
  while (t!=(&main_task->next_child_task)(U8 *)-offset(CTask.next_sibling_task)) {
    if (!StrCmp(t->task_name,"Song")) n++;
    t=t->next_sibling_task;
  }
  return n;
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
U0 Doer(I64)
{//Does what the window's title says
  U8 *st=main_task->task_title,was[STR_LEN];
  I64 i;
  while (TRUE) {
    i=TRUE;
    StrCpy(was,st);
    if (!StrCmp(was,"race")) {
      Spawn(&Race,NULL,"Race",1);
      while (!race) Sleep(1);
    } else if (!StrCmp(was,"norace")) {
      race=FALSE;
      Sleep(1000);
    } else if (!StrCmp(was,"full")) Full;
    else if (!StrCmp(was,"room")) Room;
    else if (!StrCmp(was,"dialog")) {
      while (!Asking) Sleep(10);
      Sleep(1000);
      Full;
      PostMsg(sys_focus_task,MSG_KEY_DOWN,0,SC_CURSOR_RIGHT);
      Sleep(500);
      PostMsg(sys_focus_task,MSG_KEY_DOWN,'\n',0);
      while (!StrCmp(st,was)) Sleep(5);
      i=FALSE;
    } else if (!StrCmp(was,"songs")) songs=Songs;
    else if (!StrCmp(was,"names")) keep=main_task->cmp_keep;
    else if (!StrCmp(was,"heap0")) heap0=main_task->data_heap->used_u8s;
    else if (!StrCmp(was,"heap1")) heap1=main_task->data_heap->used_u8s;
    else i=FALSE;
    if (i) {
      PostMsg(main_task,MSG_KEY_DOWN,'g',0);
      while (!StrCmp(st,was)) Sleep(5);
    }
    Sleep(10);
  }
}
I64 threw=0;
U0 Start()
{
  try
    R3App("::/Programs/Kept/Run.HC",,,"C:/Home/Pics/one.TXT");
  catch {
    Fs->catch_except=TRUE;
    DrvsRelease();
    BlkDevsRelease();
    threw++;
  }
}
U0 Ends()
{//Ends on a full disk, five times
  I64 i,pool=0,heap=0,saved=0;
  for (i=0;i<5;i++) {
    Start;
    Room;
    Sleep(1000);
    if (FileFind("::/etc/Picked-Kept.TXT")) saved++;
    if (i==1) {
      pool=sys_code_bp->used_u8s;
      heap=adam_task->data_heap->used_u8s;
    }
  }
  Put("ends","%d %d %d %d",threw,saved,(sys_code_bp->used_u8s-pool)/1024,(adam_task->data_heap->used_u8s-heap)/1024);
  Put("after1","%d",Fs->data_heap->used_u8s/1024);
  Put("after","%d %d",Fs->cmp_keep,Fs->r3_proc!=NULL);
}
Sleep(8000);
main_task=Fs;
WinToTop(Fs);
DirMk("::/Home/OUT");
DirMk("::/Home/Ring3");
DirMk("::/Home/Ring3/Tmp");
DirMk("::/Home/Ring3/Songs");
FileWrite("::/Home/Ring3/Tmp/README.TXT","x",1);
FileWrite("::/Home/Ring3/Tmp/ABC.TXT","x",1);
FileWrite("::/Home/Ring3/Tmp/ABC_P.BIN.Z","x",1);
FileWrite("::/Home/Ring3/Songs/README.TXT","x",1);
FileWrite("::/Home/Ring3/Songs/S_ABC.HC","x",1);
Spawn(&Doer,NULL,"Doer");
DocClear;
Start;
Put("first","%d %d %d %d",threw,songs,keep,heap1-heap0);
Sleep(1000);
Put("left","%d",FileFind("::/Home/Ring3/Tmp/README.TXT")+2*FileFind("::/Home/Ring3/Tmp/ABC.TXT")+4*FileFind("::/Home/Ring3/Tmp/ABC_P.BIN.Z")+
	8*FileFind("::/Home/Ring3/Songs/README.TXT")+16*FileFind("::/Home/Ring3/Songs/S_ABC.HC"));
CopyTree("::/etc","::/Home/OUT/etc");
Del("::/etc/Picked-Kept.TXT",,,FALSE);
threw=0;
Ends;
Put("END","x");
;
'''


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/ring3-disk"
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
    for d in ("Programs/Kept", "Programs/Kept/Own", "Home/Pics"):
        sv.run("mmd", "-i", c, "::/" + d, ok=False)
    put("Programs/Kept/Run.HC", (ROOT / "tools/tests/ring3_disk/Kept.HC").read_bytes())
    put("Programs/Kept/Own/Good.HC", b"I64 Good() {return 5;}\nGood;\n;\n")
    put("Home/Pics/one.TXT", b"b" * 7000)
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
    out = lambda f: get(f"Home/OUT/{f}.TXT")  # noqa: E731
    began = time.time()
    try:
        for step, most in (("first", 90 if "--keep" in sys.argv else 200), ("ends", 120), ("END", 20)):
            ok = wait(most, lambda: out(step))
            say(f"screendump {folder}/{step}.ppm")
            wait(1)
            if not ok:
                break
    finally:
        vm.kill()
        vm.wait()
    failed = 0

    def check(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)

    def num(f):
        text = get(f"Home/Ring3/Files/Kept/{f}.TXT")
        return int(text) if text.strip("-").isdigit() else -99

    def nums(f, n):
        text = out(f).split()
        return [int(t) for t in text] if len(text) == n else [-99]*n
    check(bool(out("END")), f"finished, {time.time()-began:.0f} s")
    threw, songs, keep, heap = nums("first", 4)
    check(num("end") == 1 and not threw, "the program goes on with a full disk, and ends as usual")
    check(num("bad") == 0 and num("seen") == 3 and 0 <= num("none") < 40,
          f"a picked file that changes: half ones {num('bad')}, both seen {num('seen')}, none {num('none')}")
    check((num("save"), num("later")) == (0, 1) and "one.TXT" in out("etc/Picked-Kept"),
          f"what it remembers: not saved {num('save')}, later {num('later')}: {out('etc/Picked-Kept')!r}")
    check((num("play"), num("runs"), songs) == (0, 0, 0),
          f"a song: started {num('play')}, runs {num('runs')}, its tasks {songs}")
    check(num("sings") == 1, "and later one plays")
    check(num("part") <= 0 and keep == 1 and num("good") == 1,
          f"a part: {num('part')}, the names are kept {keep}, later {num('good')}")
    check(0 <= heap < 2000, f"200 files that don't fit: {heap} bytes more")
    check(num("told") <= 0 and num("next") == 0, f"a new folder that can't be made: {num('told')}, the next question {num('next')}")
    ends = nums("ends", 4)
    check(ends[0] == 0 and ends[1] == 0 and 0 <= ends[2] < 64 and 0 <= ends[3] < 64,
          f"ends with the list not written, five times: exceptions, lists, KB lost of all and of the system's heap: {ends}")
    check(out("after") == "0 0", "and the window is free for the next: " + out("after"))
    check(out("left") == "11", "only the system's own files in Tmp and Songs are deleted: " + out("left"))
    if not failed or "--keep" not in sys.argv:
        raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

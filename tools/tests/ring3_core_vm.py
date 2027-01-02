#!/usr/bin/env python3
"""The core of ring 3 when something goes wrong: python3 -B tools/tests/ring3_core_vm.py IMAGE [--src]
No memory while a program starts, exit codes that look like a crash, a full disk, a file that changes while it
is read, one that is too large, Ctrl-Alt-C while a part is compiled, the most a folder may hold (also with two
programs at once), names, Refresh, settings inside settings, a command line after lines that crashed, and the
memory in the task manager. About three minutes. The programs are in tools/tests/ring3_core. --src: src/System/Ring3 and KernelA.HH from this checkout; the kernel stays the image's.
"""
import mmap
import shutil
import struct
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
U8 hello[54]={0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//mov rdi,code  mov eax,60  syscall
U8 ends[14]={0x48,0xC7,0xC7,0,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05};
I64 Code(I64 n)
{//A program that ends with n: what does R3Wait say?
  CR3Proc *p;
  I64 res;
  *(ends+3)(I32 *)=n;
  p=R3Spawn(ends,sizeof(ends));
  res=R3Wait(p,5000);
  return res;
}
CMemBlk *hogs;
I64 threw,started,refused;
U0 Hog(I64 pags)
{//Take all that a program could have
  CMemBlk *m;
  while (m=MemPagAlloc(pags,sys_code_bp,R3_MEM_KEEP)) {
    *(m+1)(CMemBlk **)=hogs;
    hogs=m;
  }
}
U0 UnHog()
{
  CMemBlk *m=hogs;
  hogs=*(m+1)(CMemBlk **);
  MemPagFree(m);
}
U0 Sweep()
{//Start a program with no room, then with room for a little more each time
  CR3Proc *p;
  I64 k;
  Hog(0x8000);
  Hog(0x400);
  UnHog;		//So that there are always 64 small ones or more: the rest alone is 0 to 63 by chance
  Hog(0x10);
  started=0;
  for (k=0;k<150 && started<8;k++) {
    p=NULL;
    try
      p=R3Spawn(hello,sizeof(hello));
    catch {
      Fs->catch_except=TRUE;
      threw++;
    }
    if (p) {
      started++;
      R3Wait(p,5000,FALSE);
    } else
      refused++;
    Sleep(30);
    UnHog;
  }
  while (hogs) UnHog;
  Sleep(1500);	//The ended tasks are freed a little later
}
U0 NoRoom()
{
  I64 pool,heap;
  Sweep;
  pool=sys_code_bp->used_u8s;
  heap=adam_task->data_heap->used_u8s;
  threw=started=refused=0;
  Sweep;
  Put("room","%d %d %d %d %d",threw,started,refused,(sys_code_bp->used_u8s-pool)/1024,(adam_task->data_heap->used_u8s-heap)/1024);
}
Bool race=FALSE;
U0 Race(I64)
{
  U8 *a=MAlloc(300000),*b=MAlloc(7000);
  MemSet(a,'a',300000);
  MemSet(b,'b',7000);
  race=TRUE;
  while (race) {
    FileWrite("~/Ring3/Files/Core/race.TXT",a,300000);
    Sleep(1);
    FileWrite("~/Ring3/Files/Core/race.TXT",b,7000);
    Sleep(1);
  }
}
I64 fills=0;
U0 Fill(I64 size)
{//Until the disk is full
  U8 *buf=CAlloc(size),*name;
  Bool ok=TRUE;
  while (ok) {
    name=MStrPrint("C:/Home/FILL/F%d",fills++);
    try
      ok=FileWrite(name,buf,size)!=0;
    catch {
      Fs->catch_except=TRUE;
      ok=FALSE;
      DrvsRelease();
      BlkDevsRelease();
    }
    Free(name);
  }
  Free(buf);
}
CTask *main_task;
I64 Mem()
{//What the task manager shows for this task
  I64 (*fp)(CTask *t);
  fp=R3Fun("TMMem");	//Older ones count the task's own heaps only
  if (fp) return (*fp)(main_task);
  return TaskMemAlloced(main_task);
}
U0 Marks(U8 *dir)
{//Does what the program asks for with mark.TXT
  U8 *name,*to,*was=StrNew(""),*mark=MStrPrint("%s/mark.TXT",dir);
  while (TRUE) {
    if (FileFind(mark) && (name=FileRead(mark))) {
      if (*name && StrCmp(was,name)) {
	Free(was);
	was=name;
	if (!StrCmp(name,"race")) {
	  Spawn(&Race,NULL,"Race",1);
	  while (!race) Sleep(1);
	} else if (!StrCmp(name,"full")) {
	  race=FALSE;
	  Sleep(1000);
	  DirMk("C:/Home/FILL");
	  Fill(0x1000000);
	  Fill(0x100000);
	  Fill(0x4000);		//Nothing of 8 MB, and a little for the rest
	  Del("C:/Home/FILL/F0");
	  Fill(0x200000);
	  to=MStrPrint("C:/Home/FILL/F%d",fills-2);	//The last one that fitted: 2 MB for the small ones
	  Del(to);
	} else if (!StrCmp(name,"room")) DelTree("C:/Home/FILL");
	else if (!StrNCmp(name,"title",5)) Put(name,"%s",main_task->task_title);
	else if (!StrNCmp(name,"mem",3)) Put(name,"%d",Mem/1024);
	else Put(name,"%d",sys_code_bp->used_u8s/1024);
	to=MStrPrint("%s/%s-ok.TXT",dir,name);
	while (!FileWrite(to,"x",1)) {
	  name=MStrPrint("C:/Home/FILL/F%d",--fills);
	  Del(name);
	}
      } else
	Free(name);
    }
    Sleep(50);
  }
}
U0 Stops()
{//Ctrl-Alt-C at ten moments
  CTask *t;
  I64 i,k,ran=0,on=0;
  for (i=0;i<10;i++) {
    t=User("R3App(\"::/Programs/Stop/Run.HC\");\n");
    for (k=0;k<500 && !t->r3_proc;k++) Sleep(20);
    Sleep(500+i*37);
    WinToTop(t);
    Sleep(100+i*7);
    if (t->r3_proc) ran++;
    LBts(sys_ctrl_alt_flags,CTRL_ALT_C);
    Sleep(1500);
    if (TaskValidate(t) && t->r3_proc) on++;
    Kill(t);
    Sleep(500);
  }
  Put("stops","%d %d",ran,on);
}
U0 Two()
{//Two programs with one folder
  I64 i;
  User("R3App(\"::/Programs/Quota/Run.HC\");\n");
  Sleep(1500);
  User("R3App(\"::/Programs/Quota/Run.HC\");\n");
  for (i=0;i<400 && !(FileFind("~/Ring3/Files/Quota/ahad.TXT") && FileFind("~/Ring3/Files/Quota/bhad.TXT"));i++) Sleep(100);
}
#define CL "~/Ring3/Files/CommandLine/"
Sleep(8000);
main_task=Fs;
WinToTop(Fs);
DirMk("::/Home/OUT");
DocClear;
Put("codes","%d %d %d %d %d",Code(-1),Code(-3),Code(-5),Code(-6),Code(7));
NoRoom;
Spawn(&Marks,"~/Ring3/Files/Core","Marks");
R3App("::/Programs/Core/Run.HC");
if (FileFind("C:/Home/FILL")) DelTree("C:/Home/FILL");
Put("core","ended");
Spawn(&Marks,"~/Ring3/Files/More","Marks");
R3App("::/Programs/More/Run.HC");
Put("more","ended");
U8 *shell=CAlloc(20000);
I64 j;
StrCpy(shell,"I64 xx=0;I64 Gh() {return 5;} ");	//Compiles, but there is no room for so many statements
for (j=StrLen(shell);j<8000;j+=5) StrCpy(shell+j,"xx++;");
StrCpy(shell+j,"\nFileWrite(\"" CL "GH1.TXT\",\"1\",1);Gh;\nI64 Gh() {return 7;}\nU8 *c=MStrPrint(\"%d\",Gh());\n"
	"FileWrite(\"" CL "GH2.TXT\",c,1);\n");
R3Shell(shell);
R3Shell("U8 *z=NULL,*b;\n"
	"SettingsPush;*z=1;\nSettingsPush;*z=1;\nSettingsPush;*z=1;\nSettingsPush;*z=1;\n"
	"SettingsPush;*z=1;\nSettingsPush;*z=1;\nSettingsPush;*z=1;\nSettingsPush;*z=1;\n"
	"b=MStrPrint(\"%d %d\",R3Sys(R3S_WIN,R3W_PUSH),Fs->next_settings!=NULL);\n"
	"FileWrite(\"" CL "PUSH.TXT\",b,StrLen(b));\n"
	"U0 Bad(CTask *,CDC *){*z=1;}\n"
	"Fs->draw_it=&Bad;Refresh;\n"
	"b=MStrPrint(\"%d\",r3_in_picture);\n"
	"FileWrite(\"" CL "PIC.TXT\",b,StrLen(b));\n"
	"Refresh;FileWrite(\"" CL "DREW.TXT\",\"1\",1);\n");
Put("shell","ended");
Two;
Put("quota","ended");
Sleep(1500);	//For the picture
Stops;
WinToTop(Fs);
Put("END","x");
;
'''


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/ring3-core"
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
    for d in ("Programs/More", "Programs/Quota", "Home/Ring3", "Home/Ring3/Files", "Home/Ring3/Files/Quota",
              "Programs/Core", "Programs/Stop", "Programs/Stop/Own", "Home/Ring3/Files/Core"):
        sv.run("mmd", "-i", c, "::/" + d, ok=False)
    put("Home/Ring3/Files/Quota/old.DAT", bytes(0x100000))
    put("Home/Ring3/Files/Quota/FAKE.DAT", b"x")
    with open(raw, "r+b") as f, mmap.mmap(f.fileno(), 0) as m:  # It says that it is large
        at = m.find(b"FAKE    DAT", sv.C*512)
        assert at > 0 and at % 32 == 0
        m[at+28:at+32] = struct.pack("<I", 0x10000000-0x100000-1000)
    for name in ("Core", "Stop", "More", "Quota"):
        put(f"Programs/{name}/Run.HC", (ROOT / f"tools/tests/ring3_core/{name}.HC").read_bytes())
    put("Programs/Stop/Own/Bad.HC", ("U0 X()\n{\n  I64 n=0;\n" + "  n=n*3+1;\n" * 300 + "}\nX;\nnothing_like_it;\n;\n").encode())
    huge = b"x" * 17000000
    put("Home/Ring3/Files/Core/huge.TXT.Z", struct.pack("<qqB", len(huge)+17, len(huge), 1) + huge)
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
        for step, most in (("codes", 90), ("room", 60), ("core", 180), ("more", 60), ("shell", 90), ("quota", 60), ("END", 90)):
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
    kept = lambda f: get(f"Home/Ring3/Files/Core/{f}.TXT")  # noqa: E731
    check(bool(out("END")), f"finished, {time.time()-began:.0f} s")
    check(out("codes") == "255 253 251 -6 7", "ends with -1, -3, -5, -6 and 7: " + out("codes"))
    room = [int(n) for n in out("room").split()] or [1]*5
    check(len(room) == 5 and not room[0] and room[1] > 3 and room[2] > 3 and max(room[3:]) < 64,
          f"no room at the start: exceptions, started, refused, KB lost of all and of the system's heap: {room}")
    grew = int(out("m1") or 0) - int(out("m0") or 0)
    check(kept("huge") == "0" and out("m1") and grew < 2000, f"one of 17 MB isn't read, and costs nothing: {kept('huge')}, {grew} KB")
    check(kept("bad") == "0" and kept("seen") == "3" and int(kept("none") or 400) < 40,
          f"a file that changes: half ones {kept('bad')}, both seen {kept('seen')}, none {kept('none')}")
    check(kept("end") == "1", "the program goes on after the disk was full")
    check(kept("full") == "0" and kept("after") == "1", f"the write failed, and later one didn't: {kept('full')}, {kept('after')}")
    check(out("core") == "ended", "and it ended by itself")
    def num(f):
        text = get(f"Home/Ring3/Files/{f}.TXT")
        return int(text) if text.strip("-").isdigit() else -99
    check(num("More/end") == 1 and out("more") == "ended", "the program about limits ran to its end")
    check(1800 < num("More/sixty") < 4000 and 0 <= num("More/one") < 200,
          f"Refresh(60) and Refresh take {num('More/sixty')} and {num('More/one')} ms")
    check((num("More/n120"), num("More/n121")) == (1, 0), f"names of 120 and 121 letters: {num('More/n120')}, {num('More/n121')}")
    check((out("title3"), out("title0")) == ("L7", "L0"),
          f"ten settings inside each other: back from three {out('title3')}, from all {out('title0')}")
    mem = [int(out(m) or 0) for m in ("mem0", "mem1")]
    check(65000 < mem[1]-mem[0] < 67000, f"the task manager sees the 64 MB it took: {mem} KB")
    line = lambda f: get(f"Home/Ring3/Files/CommandLine/{f}.TXT")  # noqa: E731
    check(line("PUSH") == "0 0", "after eight lines that crashed inside settings: push gives, settings left: " + line("PUSH"))
    check((line("GH1"), line("GH2")) == ("", "7"), f"a line that had no room: its function isn't known {line('GH1')!r}, and can be made again {line('GH2')}")
    check(line("PIC") == "0" and line("DREW") == "1", f"after a crash in draw_it pictures go on: {line('PIC')}, {line('DREW')}")
    check((num("Quota/more"), num("Quota/same"), num("Quota/less")) == (0, 1, 1),
          f"a full folder: new {num('Quota/more')}, the same again {num('Quota/same')}, a shorter one {num('Quota/less')}")
    both, had = [num(f"Quota/{c}both") for c in "ab"], [num(f"Quota/{c}had") for c in "ab"]
    check(both == [0, 0] and min(had) > 3, f"two programs at once: written {had}, both fitted {both}")
    stops = out("stops").split()
    check(stops == ["10", "0"], f"Ctrl-Alt-C while a part is compiled: at work, still there: {stops}")
    raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

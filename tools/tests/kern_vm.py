#!/usr/bin/env python3
"""Tasks that end, or get a Ctrl-Alt-C, at a bad moment: python3 -B tools/tests/kern_vm.py IMAGE [PART...]
Each part starts the image once in QEMU, with two processors, and a task in there does what once stopped the system:
filter    an input filter calls Exit, or is ended; then its window gets a key
breakread Ctrl-Alt-C while a task copies blocks from the disk cache, 150 times
killread  the same with Ctrl-Alt-X, 60 times
gap       no test: how long the first processor has its interrupts off while it reads from the cache
master    a task is ended while Adam works for it, and its memory is used again
dying     Ctrl-Alt-X while the window manager frees an ended task
count     a file write is over its time, and the task's task_end_cb throws
write     Ctrl-Alt-C while a file is saved, 150 times; then fsck.fat
spawn     Spawn without enough memory gives all back
spawncpu  the same on the other processor
menu      Ctrl-Alt-C in a task that is computing with TASKf_BREAK_TO_SHIFT_ESC, as a menu does
menuwait  the same while it waits for a message
The guest writes its results to QEMU's debug port: they come out also when no disk works any more.
"""
import argparse
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
COMMON = r'''
U0 Say(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv),*s;
  for (s=st;*s;s++) OutU8(0xE9,*s);
  OutU8(0xE9,'\n');
  Free(st);
}
U0 Check(Bool ok,U8 *what,I64 a=0,I64 b=0)
{
  U8 *st=MStrPrint(what,a,b);
  if (ok) Say("ok   %s",st);
  else Say("FAIL %s",st);
  Free(st);
}
I64 *KVar(U8 *name)
{
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return NULL;
}
//The other processor presses the keys: so they come in the middle of what the first one does
Bool g_stop=FALSE,g_arm=FALSE,g_dying=FALSE,g_off=FALSE;
I64 g_key=CTRL_ALT_C,g_wait=3000000;
I64 Presser(U8 *)
{
  I64 t,seed=GetTSC;
  while (!g_stop) {
    if (g_arm) {
      if (g_dying)
	while (!Bt(&cpu_structs[0].cpu_flags,CPUf_DYING_TASK_QUE) && g_arm) PAUSE
      else {
	seed=seed*6364136223846793005+1442695040888963407;
	t=GetTSC+(seed>>33&0x7FFFFFFF)%g_wait;
	while (GetTSC<t) PAUSE
      }
      if (g_arm) LBts(sys_ctrl_alt_flags,g_key);
      g_arm=FALSE;
    }
    PAUSE
  }
  g_off=TRUE;
  return 0;
}
CTask *FreeAgain(CTask *t)
{//Wait until an ended task's memory was given back
  while (TaskValidate(t)) Sleep(1);
  Sleep(700);
  return t;
}
'''
PARTS = {}
PARTS["filter"] = (60, r'''
U0 Main()
{
  I64 i;
  CTask *t,*f;
  for (i=0;i<2;i++) {
    t=User;
    TaskWait(t);
    Sleep(500);
    if (!i) {
      Say("an input filter calls Exit");
      XTalkStr(t,"Exit;");
    } else {
      Say("an input filter is ended");
      XTalkStr(t,"while (TRUE) Sleep(10);");
      Sleep(500);
      f=t->next_input_filter_task;
      Check(f!=t,"there is a filter");
      Kill(f);
    }
    Sleep(500);
    Check(t->next_input_filter_task==t,"the filter is gone");
    Say("now a key");
    PostMsg(t,MSG_KEY_DOWN,' ',0);
    Check(TRUE,"the system goes on");
    XTalk(t,"OutU8(0xE9,'K');\n");
    Sleep(1500);
    Say("  (a K: the window took text)");
    Check(!Bt(&t->task_flags,TASKf_FILTER_INPUT),"no filter is expected");
    Kill(t);
  }
}
''')
READER = r'''
I64 g_reads=0,g_breaks=0;
Bool g_in=FALSE;
CDrv *g_dv;
U8 *g_buf;
I64 g_blk;
U0 Reader(I64)
{
  Fs->win_inhibit=WIG_USER_TASK_DFT;
  while (!g_stop)
    try {
      while (!g_stop) {
	g_in=TRUE;
	BlkRead(g_dv,g_buf,g_blk,8192);
	g_reads++;
      }
    } catch {
      g_in=FALSE;
      g_breaks++;
      Fs->catch_except=TRUE;
    }
}
Bool Stuck()
{//Nobody holds it for 300 ms
  I64 i;
  for (i=0;i<30;i++) {
    if (!Bt(&sys_semas[SEMA_DSK_CACHE],0)) return FALSE;
    Sleep(10);
  }
  return TRUE;
}
U0 ReadInit()
{
  g_dv=Let2Drv('C');
  g_blk=g_dv->drv_offset;
  g_buf=MAlloc(8192*BLK_SIZE);
  BlkRead(g_dv,g_buf,g_blk,8192);
}
Bool CacheWhole()
{//Every block once in the list, both ways
  CCacheBlk *c=blkdev.cache_ctrl->next_lru;
  I64 n=0,m=blkdev.cache_size/BLK_SIZE;
  while (c!=blkdev.cache_ctrl && n<=m) {
    if (c->next_lru->last_lru!=c || c->next_hash->last_hash!=c) return FALSE;
    n++;
    c=c->next_lru;
  }
  return n==m;
}
'''
PARTS["breakread"] = (150, READER + r'''
U0 Main()
{
  I64 i,b,r,end;
  CTask *t;
  ReadInit;
  t=Spawn(&Reader,NULL,"Reader");
  JobQue(&Presser,NULL,1);
  for (i=0;i<150;i++) {
    r=g_reads;
    while (g_reads<r+2) Sleep(1);
    sys_focus_task=t;
    b=g_breaks;
    g_arm=TRUE;
    end=cnts.jiffies+2000;
    while (g_breaks==b && cnts.jiffies<end) Sleep(1);
    if (Stuck) {
      Check(FALSE,"the disk cache stays locked after Ctrl-Alt-C number %d",i+1);
      return;
    }
    if (g_breaks==b) {
      Check(FALSE,"Ctrl-Alt-C number %d did nothing",i+1);
      return;
    }
  }
  Check(TRUE,"%d times Ctrl-Alt-C, %d reads",g_breaks,g_reads);
  g_stop=TRUE;
  FreeAgain(t);
  Check(CacheWhole,"the cache's lists are whole");
  Check(BlkRead(g_dv,g_buf,g_blk,8192),"the disk can be read");
}
''')
PARTS["killread"] = (150, READER + r'''
U0 Main()
{
  I64 i,r;
  CTask *t;
  ReadInit;
  g_key=CTRL_ALT_X;
  JobQue(&Presser,NULL,1);
  for (i=0;i<60;i++) {
    t=Spawn(&Reader,NULL,"Reader");
    r=g_reads;
    while (g_reads<r+2) Sleep(1);
    sys_focus_task=t;
    g_arm=TRUE;
    while (TaskValidate(t)) Sleep(1);
    if (Stuck) {
      Check(FALSE,"the disk cache stays locked after Ctrl-Alt-X number %d",i+1);
      return;
    }
  }
  Check(TRUE,"%d times Ctrl-Alt-X, %d reads",i,g_reads);
  Check(CacheWhole,"the cache's lists are whole");
  Check(BlkRead(g_dv,g_buf,g_blk,8192),"the disk can be read");
}
''')
PARTS["gap"] = (90, READER + r'''
I64 g_h[2048],g_max;
I64 Watch(U8 *)
{//The first processor's timer counts cnts.jiffies. Longer than a tick between two: it had its interrupts off
  I64 j,t,t0,us;
  while (!g_stop) {
    j=cnts.jiffies;
    while (cnts.jiffies==j) PAUSE
    t0=GetTSC;
    j=cnts.jiffies;
    while (cnts.jiffies==j) PAUSE
    t=GetTSC;
    us=(t-t0)*1000000/cnts.time_stamp_freq;
    if (us>g_max) g_max=us;
    g_h[MinI64(us/10,2047)]++;
  }
  g_off=TRUE;
  return 0;
}
I64 g_hold=0,g_holds=0;
Bool g_hstop=FALSE;
I64 Hold(U8 *)
{//How long the cache's lock is held: in there the first processor's interrupts are off
  I64 t;
  while (!g_hstop) {
    while (!Bt(&sys_semas[SEMA_DSK_CACHE],0) && !g_hstop);
    t=GetTSC;
    while (Bt(&sys_semas[SEMA_DSK_CACHE],0) && !g_hstop);
    t=(GetTSC-t)*1000000/cnts.time_stamp_freq;
    if (t>g_hold) g_hold=t;
    g_h[MinI64(t,2047)]++;
    g_holds++;
  }
  return 0;
}
U0 HoldSay(U8 *what)
{
  I64 i,n=0;
  for (i=2047;i>0 && n+g_h[i]<=g_holds/1000;i--) n+=g_h[i];
  Say("%s: the lock was seen held %d times, 999 of 1000 for %d us or less, longest %d us",what,g_holds,i,g_hold);
  MemSet(g_h,0,sizeof(g_h));
  g_hold=g_holds=0;
}
U0 Look(U8 *what)
{
  I64 i,n=0,all=0;
  for (i=0;i<2048;i++) all+=g_h[i];
  for (i=2047;i>0 && n+g_h[i]<=all/1000;i--) n+=g_h[i];
  Say("%s: %d ticks, 999 of 1000 below %d us, longest %d us",what,all,(i+1)*10,g_max);
  MemSet(g_h,0,sizeof(g_h));
  g_max=0;
}
U0 Main()
{
  I64 i,t0,n;
  ReadInit;
  JobQue(&Watch,NULL,1);
  Sleep(100);
  Look("start");
  Sleep(8000);
  Look("idle");
  t0=cnts.jiffies;
  n=0;
  while (cnts.jiffies<t0+8000) {
    BlkRead(g_dv,g_buf,g_blk,8192);
    n++;
  }
  Look("reading 4 MB from the cache");
  Say("%d MB/s",n*4/8);
  t0=cnts.jiffies;
  for (i=0;i<20;i++) {
    BlkRead(g_dv,g_buf,g_blk,8192);
    DskCacheInvalidate(g_dv);
  }
  Look("emptying the cache");
  Say("%d ms each, with reading it again; %d blocks",(cnts.jiffies-t0)/20,blkdev.cache_size/BLK_SIZE);
  g_stop=TRUE;
  Sleep(50);
  MemSet(g_h,0,sizeof(g_h));
  JobQue(&Hold,NULL,1);
  for (i=0;i<1000;i++) BlkRead(g_dv,g_buf,g_blk,8192);
  HoldSay("reading");
  for (i=0;i<20;i++) {
    DskCacheInvalidate(g_dv);
    BlkRead(g_dv,g_buf,g_blk,8192);
  }
  HoldSay("emptying and filling");
  g_hstop=TRUE;
  Check(TRUE,"measured");
}
''')
PARTS["master"] = (90, r'''
U0 Asks(I64)
{
  Adam("Sleep(2500);");
}
U0 Main()
{
  I64 i,j,bad=0,n=600,at=-1;
  U8 **b=CAlloc(n*8);
  CJob *job;
  CTask *t=Spawn(&Asks,NULL,"Asks");
  Sleep(300);
  Kill(t);
  FreeAgain(t);
  for (i=0;i<n;i++) {
    b[i]=MAlloc(sizeof(CTask),adam_task->code_heap);
    MemSet(b[i],0xFF,sizeof(CTask));
    if (b[i]<=t && t<b[i]+sizeof(CTask)) at=i;
  }
  Check(at>=0,"the ended task's memory is used again, block %d",at);
  Say("Adam's job ends now");
  Sleep(2500);
  for (i=0;i<n;i++)
    for (j=0;j<sizeof(CTask);j++)
      if (b[i][j]!=0xFF) bad++;
  Check(!bad,"%d bytes of it were changed",bad);
  job=TaskExe(adam_task,Fs,"1;",0);
  for (i=0;i<300 && !Bt(&job->flags,JOBf_DONE);i++) Sleep(10);
  Check(Bt(&job->flags,JOBf_DONE),"Adam takes jobs");
}
''')
PARTS["dying"] = (150, r'''
U0 Big(I64)
{
  I64 i;
  for (i=0;i<40000;i++) MAlloc(1100);
  while (TRUE) Sleep(1000);
}
U0 Small(I64)
{
  Fs->win_inhibit=WIG_USER_TASK_DFT;
  while (TRUE) Sleep(1);
}
U0 Main()
{
  I64 i,hit=0;
  CTask *a,*b;
  g_key=CTRL_ALT_X;
  g_dying=TRUE;
  JobQue(&Presser,NULL,1);
  for (i=0;i<40;i++) {
    a=Spawn(&Big,NULL,"Big");
    b=Spawn(&Small,NULL,"Small");
    Sleep(150);
    sys_focus_task=b;
    Kill(a);
    Sleep(100);
    g_arm=TRUE;
    Sleep(700);
    if (TaskValidate(b)) {
      g_arm=FALSE;
      Kill(b);
    } else
      hit++;
    Say("  round %d, %d of them by the key",i+1,hit);
  }
  Check(hit>0,"%d of %d times the key came while ended tasks were freed",hit,i);
}
''')
PARTS["count"] = (90, r'''
I64 *g_writes;
I64 g_left=1,g_threw=0;
U0 EndCB()
{
  throw;
}
U0 Writer(I64)
{
  U8 *buf=CAlloc(0x800000);
  Fs->task_end_cb=&EndCB;
  try
    FileWrite("::/Home/LONG.BIN",buf,0x800000);
  catch {
    g_threw++;
    Fs->catch_except=TRUE;
  }
  g_left=Fs->fs_wr;
}
U0 Main()
{
  CTask *t;
  g_writes=KVar("fs_writes");
  Check(g_writes!=NULL,"the kernel counts writes");
  Sleep(3000);
  t=Spawn(&Writer,NULL,"Writer");
  while (t->fs_wr<1) Yield;
  Sleep(5);
  t->fs_wr_end=1;	//Its 5 seconds are over
  LBts(&t->task_flags,TASKf_KILL_TASK);
  FreeAgain(t);
  Check(g_threw==1,"its callback threw inside the write");
  Check(!g_left,"the task's count is %d",g_left);
  Sleep(2000);
  Check(!*g_writes,"the count of all is %d",*g_writes);
}
''')
PARTS["write"] = (600, r'''
I64 g_n=0,g_done=0,g_breaks=0,g_bad=0,g_size=0x200000;
Bool g_go=FALSE;
U0 Saver(I64)
{
  I64 i,size;
  U8 *buf=MAlloc(g_size),*b;
  Fs->win_inhibit=WIG_USER_TASK_DFT;
  while (!g_stop) {
    while (!g_go && !g_stop) Sleep(1);
    if (!g_stop) {
      g_n++;
      MemSet(buf,g_n,g_size);
      try {
	g_arm=TRUE;
	FileWrite("::/Home/SAVE.BIN",buf,g_size);
	while (g_arm) Sleep(1);	//It came after the write
	Sleep(20);
      } catch {
	g_breaks++;
	Fs->catch_except=TRUE;
      }
      BreakLock;
      b=FileRead("::/Home/SAVE.BIN",&size);
      i=0;
      if (b && size==g_size) for (;i<g_size && b[i]==g_n&255;i++);
      if (i<g_size) g_bad++;
      Free(b);
      LBtr(&Fs->task_flags,TASKf_PENDING_BREAK);
      LBtr(&Fs->task_flags,TASKf_BREAK_LOCKED);
      g_go=FALSE;
      g_done++;
    }
  }
}
U0 Main()
{
  I64 i;
  CTask *t=Spawn(&Saver,NULL,"Saver");
  g_wait=cnts.time_stamp_freq/@PART@;
  JobQue(&Presser,NULL,1);
  for (i=0;i<150;i++) {
    sys_focus_task=t;
    g_go=TRUE;
    while (g_done<=i) Sleep(1);
  }
  g_stop=TRUE;
  Check(g_breaks>100,"%d of %d writes got a Ctrl-Alt-C",g_breaks,i);
  Check(!g_bad,"%d of them didn't save the file",g_bad);
  Sleep(1000);
}
'''.replace("@PART@", "10"))
SPAWN = r'''
U0 Nothing(I64)
{
}
U0 Fill()
{//Everything but the reserve and a little
  I64 size=0x1000000;
  Bool more;
  while (size>=0x20000) {
    more=TRUE;
    while (more)
      try
	MAlloc(size);
      catch {
	more=FALSE;
	Fs->catch_except=TRUE;
      }
    size>>=1;
  }
}
I64 Tries(I64 n,I64 cpu)
{
  I64 i,res=0;
  for (i=0;i<n;i++)
    try
      Spawn(&Nothing,NULL,"Nothing",cpu);
    catch {
      if (Fs->except_ch=='OutMem') res++;
      Fs->catch_except=TRUE;
    }
  return res;
}
'''
PARTS["spawn"] = (90, SPAWN + r'''
U0 Main()
{
  I64 used,n;
  Fill;
  Tries(5,-1);
  used=sys_code_bp->used_u8s;
  n=Tries(300,-1);
  used=sys_code_bp->used_u8s-used;
  Check(n==300,"%d of 300 were refused",n);
  Check(used<0x8000,"%d KB more in use than before",used/1024);
  Say("END");	//There is no memory to compile the next line
}
''')
PARTS["spawncpu"] = (60, SPAWN + r'''
U0 Main()
{
  I64 n;
  Fill;
  Say("now on the other processor");
  n=Tries(20,1);
  Check(n==20,"%d of 20 were refused, and the one who asked was told",n);
  Say("END");
}
''')
PARTS["menu"] = (60, r'''
I64 g_sum=0,g_esc=0,g_code=0;
U0 Busy3(I64)
{
  I64 i,sum=0,end,a,b,c;
  Fs->win_inhibit=WIG_USER_TASK_DFT;
  LBts(&Fs->task_flags,TASKf_BREAK_TO_SHIFT_ESC);
  end=cnts.jiffies+1500;
  i=0;
  sys_focus_task=Fs;	//Here: nobody else runs on this processor until it is done
  g_arm=TRUE;
  while (cnts.jiffies<end) {
    sum+=i*i^sum>>3;
    i++;
  }
  for (c=0;c<i;c++) sum-=c;	//Registers in use
  g_sum=i;
  while ((c=ScanMsg(&a,&b,~1))) {
    g_code=c;
    if (c==MSG_KEY_DOWN && a==CH_SHIFT_ESC) g_esc++;
  }
}
U0 Main()
{
  I64 i;
  CTask *t;
  JobQue(&Presser,NULL,1);
  for (i=0;i<5;i++) {
    g_sum=g_esc=0;
    t=Spawn(&Busy3,NULL,"Menu");
    Say("  number %d begins",i+1);
    Sleep(2500);
    Check(!TaskValidate(t),"number %d: the task ended by itself",i+1);
    Check(g_sum>0,"number %d: it computed to its end",i+1);
    Check(g_esc==1,"number %d: %d times Shift-Esc",i+1,g_esc);
  }
}
''')
PARTS["menuwait"] = (60, r'''
I64 g_esc=0;
U0 Waits(I64)
{
  I64 a,b,c;
  Fs->win_inhibit=WIG_USER_TASK_DFT;
  LBts(&Fs->task_flags,TASKf_BREAK_TO_SHIFT_ESC);
  c=GetMsg(&a,&b,1<<MSG_KEY_DOWN);
  if (a==CH_SHIFT_ESC) g_esc=1;
}
U0 Main()
{
  CTask *t=Spawn(&Waits,NULL,"Menu");
  Sleep(300);
  sys_focus_task=t;
  LBts(sys_ctrl_alt_flags,CTRL_ALT_C);
  Sleep(1000);
  Check(g_esc,"a menu that waits gets Shift-Esc at once");
}
''')


def part(image, name, keep):
    limit, guest = PARTS[name]
    folder = ROOT / f"build/kern-{image.stem}-{name}"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw, port = folder / "d.raw", folder / "port.txt"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    put("Home/K.HC", (COMMON + guest + '\nSleep(8000);\nSay("BEGIN %s");\nMain;\ng_stop=TRUE;\nSay("END");\n' % name).encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/K\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
         "-display", "none", "-monitor", "stdio", "-debugcon", f"file:{port}", "-global", "isa-debugcon.iobase=0xe9",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/v.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(text):
        vm.stdin.write(text.encode() + b"\n")
        vm.stdin.flush()

    def read():
        """What the test wrote. Not what the firmware did, before it."""
        text = port.read_text("latin-1") if port.exists() else ""
        at = text.find(f"BEGIN {name}\n")
        return text[at:].split("\n")[1:] if at >= 0 else None
    began, lines = time.time(), None
    try:
        while time.time() - began < limit + (45 if lines is None else 15):
            for _ in range(3):  # QEMU on this PC misses finished disk reads unless it is spoken to
                say("info status")
                time.sleep(.2)
            lines = read()
            if lines and "END" in lines:
                break
        say(f"screendump {folder}/end.ppm")
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    started = lines is not None
    lines = [x for x in lines or [] if x]
    if "END" in lines:
        lines = lines[:lines.index("END") + 1]
    bad = sum("FAIL" in x for x in lines)
    print(f"{name}:")
    for x in lines:
        if x != "END":
            print("  " + x)
    if "END" not in lines:
        bad += 1
        print(f"  FAIL it stopped here: no answer after {time.time()-began:.0f} s" if started else "  FAIL it never began")
    if name == "write":
        part_file = folder / "c.raw"
        with raw.open("rb") as f, part_file.open("wb") as g:
            f.seek(sv.C*512)
            g.write(f.read(307200*512))
        res = subprocess.run(["fsck.fat", "-n", part_file], capture_output=True, text=True).stdout
        lost = [x.strip() for x in res.split("\n") if "eclaimed" in x or "unused" in x or "orphan" in x]
        bad += bool(lost)
        print("  FAIL lost space: " + "; ".join(lost) if lost else "  ok   fsck.fat finds no lost space")
        part_file.unlink()
    if not bad and not keep:
        raw.unlink()
    sys.stdout.flush()
    return bad


def main():
    a = argparse.ArgumentParser()
    a.add_argument("image", type=Path)
    a.add_argument("parts", nargs="*", default=list(PARTS))
    a.add_argument("--keep", action="store_true", help="keep the disk also when nothing failed")
    o = a.parse_args()
    bad = sum(bool(part(o.image.resolve(), name, o.keep)) for name in o.parts)
    print(f"{bad} of {len(o.parts)} parts failed" if bad else f"all {len(o.parts)} parts passed")
    return bad


if __name__ == "__main__":
    sys.exit(bool(main()))

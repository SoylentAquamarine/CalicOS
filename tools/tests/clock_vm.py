#!/usr/bin/env python3
"""One odd value of the clock must not close a good disk. python3 -B tools/tests/clock_vm.py IMAGE [CASE...]

On the MacBook the lower half of the HPET started again at 1717.987 s. At 1717.986 s a wait for a disk ended
at once, and the disk was closed for writing. The disk here is good, but putting down for good what it keeps in its own
memory (a flush) takes FLUSH_MS (20), as on a real one. So each flush is a wait in which other tasks run.
  none     the clock is asked through the test's own function, which never lies. Must pass, or the rest proves nothing
  back     while a flush waits, the clock is 2^32 counts too low for the task that waits
  forward  the same, too high
  step     the same, as if the flush had just begun
  nvme     forward, with an NVMe disk
  ide, usb forward, with an IDE disk and with a USB stick
  halves   the clock's counter is a place in memory that another processor counts up, over the moment when the lower half
           starts again, 2000 times. HPET() must never be wrong. Reading all 64 bits at once is counted too:
           that must go wrong, or the test proves nothing
  pit      a computer without HPET: the other clock must not go back either. Interrupts are off for some ms each time
  wild     without HPET, and the clock as it is: ROUNDS (400) flushes of about 2.3 ms
  ended    no odd clock: a task is ended in the middle of a flush of 9 s. Its command is still on its way then. The next
           one must wait for it, and the disk must stay good
  endednvme  the same with an NVMe disk
The odd values are counted. Logs and pictures: build/clock/CASE. An image from before the repair fails here, with
"doesn't answer" in its log: that is the proof. gcc is needed, for the slow flush.
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT), str(ROOT / "tools/qemu"), str(ROOT / "tools")]
from tools.tests import disk_error_vm as de, slot_vm as sv  # noqa: E402

WORK = ROOT / "build/clock"
ROUNDS = int(os.environ.get("ROUNDS", "400"))

GUEST = r'''
I64 ck_mode=0,ck_odd=0,ck_waits=0,ck_given=0,ck_t0=0,ck_go=0,ck_done=0,ck_base=0;
Bool ck_end=FALSE;
CTask *ck_task=NULL;
U32 *ck_cell=NULL;
I64 CkSym(U8 *name)
{
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return 0;
}
I64 CkReal()
{
  U32 *c=dev.uncached_alias+0xFED000F0;
  I64 hi,lo;
  do {
    hi=c[1];
    lo=c[0];
  } while (c[1]!=hi);
  return hi<<32|lo;
}
I64 CkClock()
{//Instead of HPET()
  I64 t=CkReal;
  if (ck_odd && Fs==ck_task) {
    ck_given++;
    if (ck_mode==1) t-=0x100000000;
    if (ck_mode==2) t+=0x100000000;
    if (ck_mode==3) t=ck_t0;
  }
  return t;
}
Bool CkWaits()
{//Is a command on its way?
  U8 **port;
  Bool *open;
  CTask **has;
  if (KIND==2) return ToBool(InU8(0x3F6)&0x80);	//IDE: the disk is busy. This port has no side effects
  if (KIND==3) {	//USB: our task has the stick
    has=CkSym("usb_lock_task");
    return *has==ck_task && ck_task;
  }
  if (KIND==1) {
    open=CkSym("nvk_open");
    return *open;
  }
  port=CkSym("ahci_disk");
  return *(*port+0x38)(U32 *)&1;
}
U0 CkWatch(I64)
{//On the other processor. When a command has been on its way for 5 ms, the clock is odd for 1 ms
  I64 t,f=cnts.HPET_freq;
  while (!ck_end) {
    t=CkReal;
    if (CkWaits) {
      ck_t0=t;
      while (CkWaits && CkReal<t+f/200);
      if (CkWaits) {
	ck_waits++;
	if (ck_mode) {
	  ck_odd=1;
	  t=CkReal;
	  while (CkReal<t+f/1000);
	  ck_odd=0;
	}
	while (CkWaits && !ck_end) Yield;
      }
    }
    Yield;
  }
}
U0 CkFlushes(I64 rounds)
{
  U8 *b=CAlloc(5000);
  I64 i,ok=0;
  for (i=0;i<rounds;i++) {
    b[0]=i;
    try
      if (FileWrite("C:/Home/CkTest.DAT",b,5000)) ok++;
    catch
      Fs->catch_except=TRUE;
  }
  Free(b);
  SmSerial("DISK|rounds|%d\nDISK|rounds saved|%d\n",rounds,ok);
}
U0 CkLie(I64 mode)
{
  U8 *f=&HPET;
  CTask *t;
  ck_mode=mode;
  ck_task=Fs;
  f[1]=0xFE;	//Hold whoever calls it, change the rest, let go
  *f(U16 *)=0xFEEB;
  *(f+2)(I64 *)=&CkClock;
  *(f+10)(U16 *)=0xE0FF;
  *f(U16 *)=0xB848;
  t=Spawn(&CkWatch,NULL,"ClockWatch",mp_cnt-1);
  CkFlushes(30);
  ck_end=TRUE;
  Sleep(200);
  SmSerial("DISK|long waits|%d\nDISK|odd values given|%d\n",ck_waits,ck_given);
}
U0 CkWriter(I64)
{
  U8 *b=CAlloc(5000);
  MemSet(b,'w',5000);
  FileWrite("C:/Home/CkEnded.DAT",b,5000);
  SmSerial("DISK|the ended task finished|1\n");
}
U0 CkEnded()
{
  CTask *t;
  F64 began;
  I64 mid=0,wr=0;
  CkFlushes(3);
  SmSerial("LONG FLUSH PLEASE\n");
  Sleep(1000);
  t=Spawn(&CkWriter,NULL,"CkWriter");
  began=tS;
  while (!CkWaits && tS<began+5) Yield;
  Sleep(300);
  if (TaskValidate(t) && CkWaits) wr=t->fs_wr;
  Kill(t,FALSE);
  while (TaskValidate(t) && tS<began+20) Yield;
  if (!TaskValidate(t) && CkWaits) mid=1;
  SmSerial("DISK|was writing|%d\nDISK|ended in the middle|%d\nDISK|ended after ms|%d\n",wr,mid,ToI64((tS-began)*1000));
  CkFlushes(5);
  SmSerial("DISK|all after ms|%d\n",ToI64((tS-began)*1000));
}
I64 ck_edge=0;	//So long the last edge took, in the processor's steps
U0 CkCount(I64)
{//Counts the made-up counter over the edge. Every other time the upper half is late, then early.
//If the host lets this processor stand between the two halves, no reader can be right. A chip doesn't stand there
  I64 r,i,t;
  for (r=1;r<=2000;r++) {
    while (ck_go!=r) PAUSE
    for (i=0;i<0x60;i++) {
      ck_cell[0]++;
      PAUSE
    }
    t=GetTSC;
    if (r&1) {
      ck_cell[0]=0;
      PAUSE PAUSE PAUSE
      ck_cell[1]++;
    } else {
      ck_cell[1]++;
      PAUSE PAUSE PAUSE
      ck_cell[0]=0;
    }
    ck_edge=GetTSC-t;
    for (i=0;i<0x60;i++) {
      ck_cell[0]++;
      PAUSE
    }
    ck_done=r;
  }
}
U0 CkHalves()
{
  I64 r,v,last,n,bad[2],reads[2],which,stood=0,stood_bad=0,lo=0xFFFFFF9F;
  U32 **cnt=CkSym("hpet_cnt");
  bad[0]=bad[1]=reads[0]=reads[1]=0;
  ck_cell=CAllocAligned(64,64);
  Spawn(&CkCount,NULL,"ClockCount",mp_cnt-1);
  for (r=1;r<=2000;r++) {
    which=r>>1&1;	//0: HPET(), 1: all 64 bits at once
    if (!which && !cnt) which=1;
    PUSHFD
    CLI
    ck_base=CkReal>>32;
    ck_cell[1]=ck_base;
    ck_cell[0]=lo;
    last=ck_base<<32|lo;
    if (!which) *cnt=ck_cell;
    ck_go=r;
    n=0;
    while (ck_done!=r) {
      if (which)
	v=*ck_cell(I64 *);
      else
	v=HPET;
      if (v<last || v>(ck_base+1)<<32+0x100) n++;
      else last=v;
      reads[which]++;
    }
    if (!which) *cnt=NULL;
    POPFD
    if (!which && ck_edge>5000) {//It takes some 500. HPET() gives up after 1000 tries: about 10000 here, far longer with a chip
      stood++;
      if (n) stood_bad++;
    } else if (n) bad[which]++;
    if (!(r&15)) Yield;
  }
  SmSerial("DISK|halves|%d\nDISK|times wrong|%d\nDISK|reads|%d\nDISK|times wrong at once|%d\nDISK|reads at once|%d\n"
	"DISK|edges that stood|%d\nDISK|wrong in those|%d\n",cnt!=NULL,bad[0],reads[0],bad[1],reads[1],stood,stood_bad);
}
U0 CkPit()
{
  I64 i,j,v,last,back=0,reads=0;
  SmSerial("DISK|no hpet|%d\n",!cnts.HPET_freq);
  for (i=0;i<300;i++) {
    PUSHFD
    CLI
    last=SysTimerRead;
    for (j=0;j<300;j++) {
      v=SysTimerRead;
      if (v<last) back++;
      last=v;
      reads++;
    }
    POPFD
    Yield;
  }
  SmSerial("DISK|times back|%d\nDISK|clock reads|%d\n",back,reads);
}
'''

SLOW = r'''
#include <unistd.h>
#include <stdlib.h>
#include <sys/syscall.h>
int fdatasync(int fd)
{
  char *t=getenv("FLUSH_US"),*once=getenv("FLUSH_LONG");
  if (once && !unlink(once)) usleep(9000000);
  usleep(t ? atoi(t) : 20000);
  return 0;
}
int fsync(int fd) { return fdatasync(fd); }
'''

CASES = {"none": ("CkLie(0)", "ahci"), "back": ("CkLie(1)", "ahci"), "forward": ("CkLie(2)", "ahci"), "step": ("CkLie(3)", "ahci"),
         "nvme": ("CkLie(2)", "nvme"), "ide": ("CkLie(2)", "ide"), "usb": ("CkLie(2)", "usb"), "halves": ("CkHalves", "ahci"), "pit": ("CkPit", "ahci"),
         "wild": (f"CkFlushes({ROUNDS})", "ahci"), "ended": ("CkEnded", "ahci"), "endednvme": ("CkEnded", "nvme")}


def one(image, case, say):
    call, kind = CASES[case]
    folder = WORK / case
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw, port = folder / "disk.raw", folder / "serial.txt"
    (folder / "slow.c").write_text(SLOW)
    subprocess.run(["gcc", "-shared", "-fPIC", "-o", folder / "slow.so", folder / "slow.c"], check=True)
    guest = GUEST.replace("KIND", str(["ahci", "nvme", "ide", "usb"].index(kind))) + f"U0 DeVBox()\n{{\n  {call};\n}}\n"
    de.prepare(image, kind, raw, guest)
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    # The extra part runs before the disk is judged: see GUEST in disk_error_vm
    graph = {"driver": "raw", "node-name": "bad", "file": {"driver": "file", "filename": str(raw)}}
    machine = de.MACHINE[kind] + (",hpet=off" if case in ("pit", "wild") else ",hpet=on")
    log = (folder / "qemu.txt").open("wb")
    p = subprocess.Popen(
        ["qemu-system-x86_64", "-name", f"clock-{case}", "-machine", machine, "-accel", "kvm", "-smp", "2", "-m", "2048",
         "-nic", "none", "-display", "none", "-monitor", "none", "-qmp", "stdio", "-serial", f"file:{port}",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-blockdev", json.dumps(graph), *de.DEVICE[kind]],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log, text=True,
        env=dict(os.environ, LD_PRELOAD=str(folder / "slow.so"), FLUSH_LONG=str(folder / "long"), FLUSH_US="2300" if case == "wild" else
                 str(int(os.environ.get("FLUSH_MS", "20")) * 1000)))
    began, text, asked = time.time(), "", False

    def ask(command, **more):
        p.stdin.write(json.dumps({"execute": command, **({"arguments": more} if more else {})}) + "\n")
        p.stdin.flush()
        for line in p.stdout:
            got = json.loads(line)
            if "return" in got or "error" in got:
                return got.get("return")
        raise BrokenPipeError("QEMU is gone")
    try:
        json.loads(p.stdout.readline())
        ask("qmp_capabilities")
        while time.time() < began + 120 and "DISK|END" not in text and p.poll() is None:
            time.sleep(0.1)
            ask("query-status")
            text = port.read_text("latin-1") if port.exists() else ""
            if "LONG FLUSH PLEASE" in text and not asked:
                asked = True
                (folder / "long").touch()
        took = time.time() - began
        ask("human-monitor-command", **{"command-line": f"screendump {folder}/end.ppm"})
        ask("quit")
        p.wait(10)
    except (BrokenPipeError, subprocess.TimeoutExpired, ValueError) as x:
        say(False, f"{case}: {x!r}")
        took = time.time() - began
    finally:
        p.kill()
        p.wait()
        log.close()
    de.judge(text, folder / "end.ppm", case, True, took, say)
    got = de.answers(text)
    print(f"     {case}: " + ", ".join(f"{k} {v}" for k, v in got.items()))
    if "rounds" in got:
        say(got["rounds"] == got.get("rounds saved"), f"{case}: {got.get('rounds saved')} of {got['rounds']} files were saved")
        say("doesn't answer" not in text and "No answer" not in text, f"{case}: no disk was called silent")
    if call.startswith("CkLie"):
        say(got.get("long waits", 0) > 0, f"{case}: proof: {got.get('long waits')} waits took over 5 ms" + (
            f", and the clock was odd in them. The waiting task asked it {got.get('odd values given')} times (0: its waits don't need this clock)" if case != "none" else ""))
    if case.startswith("ended"):
        say(got.get("was writing", 0) > 0 and got.get("ended in the middle") == 1 and "the ended task finished" not in got,
            f"{case}: proof: the task was ended after {got.get('ended after ms')} ms, with its flush still on its way")
    if case == "halves":
        say(got.get("times wrong at once", 0) > 0, f"{case}: proof: all 64 bits at once were wrong {got.get('times wrong at once')} times")
        say(got.get("halves") == 1 and got.get("times wrong") == 0 and got.get("reads", 0) > 1000 and got.get("edges that stood", 1000) < 200,
            f"{case}: HPET() was wrong {got.get('times wrong')} times in {got.get('reads')} reads. "
            f"The host let the made-up clock stand at {got.get('edges that stood')} of 1000 edges: wrong at {got.get('wrong in those')} of those")
    if case == "pit":
        say(got.get("no hpet") == 1, f"{case}: proof: this computer has no HPET")
        say(got.get("times back") == 0, f"{case}: the clock went back {got.get('times back')} times in {got.get('clock reads')} reads")
    raw.unlink()


def main():
    args = sys.argv[1:]
    if not args or any(c not in CASES for c in args[1:]):
        sys.exit(__doc__)
    lines = []

    def say(ok, text):
        lines.append(bool(ok))
        print("ok  " if ok else "FAIL", text, flush=True)
    for case in args[1:] or CASES:
        try:
            one(Path(args[0]).resolve(), case, say)
        except Exception as x:  # noqa: BLE001
            say(False, f"{case}: {x!r}")
        if case == "none" and not all(lines):
            print("     fails without any odd value, so the rest would prove nothing")
            break
    print("all passed" if all(lines) else f"{lines.count(False)} failed")
    return not all(lines)


if __name__ == "__main__":
    sys.exit(main())

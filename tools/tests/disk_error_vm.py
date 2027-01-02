#!/usr/bin/env python3
"""The start disk fails once, or for good. Does CalicOS still start? python3 -B tools/tests/disk_error_vm.py IMAGE [ahci] [nvme] [ide] [usb] [tray] [pull] [pause]
CASES="flush-2 write-7": only these, any number will do

QEMU gives errors back for the disk CalicOS starts from: for one command, early or later, or for all of them.
  read:  the first read of one file the start needs. A second try works, so nobody should notice
  write: the 1st, the 20th, or every write. After one error the disk works as before
  none:  no error at all. Runs first; if it fails, the other cases of that kind of disk aren't tried
  flush: the 1st, the 5th, or every flush (the order to put down for good what the disk still keeps in its own
         memory). A failed flush is never asked again: the disk is closed for writing, but reading goes on. Over the
         desktop a window says so. USB is different for the first flush: it is a question at the start, before anything
         is written. One error is asked again. After two the stick counts as one that knows no flush, and the log says so
Each time the desktop must come, and files must be readable. What CalicOS says comes over the serial port,
because the disk may not take anything any more. Each case also proves that the error was delivered: QEMU counts the
failed commands of the disk (and for some disks reports each), and the first must come when CalicOS has the
computer, not the firmware (seen at the address of the processor's page tables). CalicOS's loader writes and flushes too, through the
firmware. The run without errors counts that, and the others begin to count behind it. Logs and pictures: build/disk-error/KIND-CASE.

With --vbox it runs in VirtualBox instead (through "tools/vmslot.sh all", no QEMU beside it), SATA only:
  a second disk, whose file is cut short, so that one place can't be read. After each such error a good place must
  be readable at once. (VirtualBox leaves a SATA disk's error bit standing until the next command is done.)
  load  then reads, writes and flushes on both disks from two processors for LOAD seconds (30). The errors are
        counted here and in VBox.log
  TWICE=1: a second machine does the same beside it
"""
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT), str(ROOT / "tools/qemu"), str(ROOT / "tools")]
from tools.tests import ring3_vm, slot_vm as sv  # noqa: E402
import smoke_checks as checks  # noqa: E402
from desktop import GREY, TEAL, TOLERANCE, is_desktop  # noqa: E402

WORK = ROOT / "build/disk-error"

# Loaded in the Adam task during the start, as vbox_vm.py does. It waits for the desktop in a task of its own.
GUEST = checks.PRELUDE + r'''
U8 *de_names[4]={"C:/System/Adam/ShutDown.HC","C:/System/Kernel/KernelA.HH","C:/System/Kernel/Log.HC","C:/System/Compiler/CompilerA.HH"};
I64 *DeVar(U8 *name)
{//A variable of the desktop's own task
  CHashGlblVar *v=HashFind(name,wmTopTask->hash_table,HTT_GLBL_VAR);
  if (v) return v->data_addr;
  return NULL;
}
I64 DeFlush()
{
  CHashExport *e=HashFind("SlotFlush",adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  Bool (*flush)();
  if (!e) return 0;
  flush=e->val;
  return ToBool((*flush)());
}
U0 DeTraySave()
{
  SetNumPut("detest",7);
}
U0 DeSettings()
{//Both ways in which the desktop itself saves a setting
  I64 *bar=DeVar("cdBarSave"),*tr=DeVar("cdTraySave"),n=0;
  U8 *b=NULL;
  CTrayIcon *t=TrayAdd("Disk error test");
  t->save=&DeTraySave;
  if (bar && tr) {
    *bar=0;
    *tr=tray_num-1;
    TaskMsg(wmTopTask,0,MSG_KEY_DOWN,CH_ESC,SC_ESC,0);
    Sleep(1500);
    if (*bar==-1 && *tr==-1) n=1;
  }
  SmSerial("DISK|settings asked|%d\n",n);
  n=0;
  try
    b=FileRead("::/etc/Settings.TXT");
  catch
    Fs->catch_except=TRUE;
  if (b && StrMatch("detest=7",b) && StrMatch("taskbar=0",b)) n=1;
  Free(b);
  SmSerial("DISK|settings saved|%d\n",n);
}
U0 DeTask(I64)
{
  I64 i,n,bad=0,size;
  U8 *b;
  Bool wr=FALSE,saved=FALSE;
  while (!desktop_drawn) Sleep(50);
  Sleep(3000);
  EXTRA
  for (n=0;n<5;n++) {
    DskCacheInvalidate(Let2Drv('C'));
    for (i=0;i<4;i++) {
      b=NULL;
      try
        b=FileRead(de_names[i],&size);
      catch
        Fs->catch_except=TRUE;
      if (!b || size<1000) bad++;
      Free(b);
    }
  }
  try {
    if (DrvIsWritable('C')) wr=TRUE;
    saved=ToBool(FileWrite("C:/Home/DeTest.TXT","one line\n",9));
  } catch
    Fs->catch_except=TRUE;
  if (Let2BlkDev('C')->flags&0x2000) SmSerial("DISK|unsure|1\n");	//BDF_FLUSH_UNSURE
  if (DeFlush) SmSerial("DISK|updater may go on|%d\n",DeFlush);	//Twice: the log says it once
  SmSerial("DISK|desktop\nDISK|bad reads|%d\nDISK|writable|%d\nDISK|saved|%d\n",bad,wr,saved);
  b=SysLogTxt;	//What the drivers said about it
  for (i=0;b[i];i++) {
    n=i;
    while (b[i] && b[i]!='\n') i++;
    size=b[i];
    b[i]=0;
    if (StrMatch("isk",b+n) || StrMatch("Drive",b+n) || StrMatch("egistry",b+n)) SmSerial("LOG|%s\n",b+n);
    if (!size) i--;
  }
  Free(b);
  DeSettings;
  SmSerial("DISK|END\n");
}
Spawn(&DeTask,NULL,"DiskError");
;;
'''

VBOX_GUEST = r'''
CBlkDev *de_bd;
I64 de_cmds=0,de_bad=0;
Bool de_end=FALSE;
Bool DeRd(CBlkDev *bd,U8 *b,I64 blk,I64 n)
{
  Bool ok=FALSE;
  BlkDevLock(bd);
  try
    ok=DiskRead(bd,b,blk,n);
  catch
    Fs->catch_except=TRUE;
  BlkDevUnlock(bd);
  return ok;
}
U0 DeLoad(I64 let)
{//Files on one drive, again and again
  U8 *b=MAlloc(70000),*r,name[64];
  I64 i,n=0,size;
  MemSet(b,let,70000);
  while (!de_end) {
    size=RandU16+100;
    StrPrint(name,"%c:/DeLoad%d.DAT",let,n++%4);
    r=NULL;
    try {
      if (!FileWrite(name,b,size)) de_bad++;
      r=FileRead(name,&i);
    } catch
      Fs->catch_except=TRUE;
    if (!r || i!=size || MemCmp(r,b,size)) de_bad++;
    Free(r);
    de_cmds++;
  }
  Free(b);
}
U0 DeVBox()
{
  U8 l,x=0,*b=MAlloc(65536),name[32];
  I64 i,wrong=0,right=0,before=0;
  F64 t=tS;
  for (l='D';l<='S';l++) {
    StrPrint(name,"%c:/FATMARK.TXT",l);
    if (Let2Drv(l,FALSE) && FileFind(name)) x=l;
  }
  SmSerial("DISK|second disk|%d\n",x!=0);
  if (x) {
    de_bd=Let2BlkDev(x);
    for (i=0;i<30;i++)
      if (DeRd(de_bd,b,10+i,1+i)) before++;
    SmSerial("DISK|good place read before any error|%d\n",before);
    for (i=0;i<30;i++) {
      if (DeRd(de_bd,b,BADPLACE,1)) wrong++;
      if (DeRd(de_bd,b,10+i,1+i)) right++;
    }
    SmSerial("DISK|bad place read|%d\nDISK|good place read|%d\nDISK|milliseconds|%d\n",wrong,right,ToI64((tS-t)*1000));
    t=tS;
    Spawn(&DeLoad,'C',"Load C",0);
    Spawn(&DeLoad,x,"Load D",mp_cnt-1);
    while (tS<t+LOADSECS) Sleep(100);
    de_end=TRUE;
    Sleep(1500);
    SmSerial("DISK|files|%d\nDISK|wrong files|%d\n",de_cmds,de_bad);
  }
  Free(b);
}
'''

READ_FILE = "::/System/Adam/ShutDown.HC.Z"
CASES = {
    "none": (None, 0, True),
    "read": ("read", 1, True),
    "write-1": ("write", 1, True), "write-20": ("write", 20, True), "write-all": ("write", -1, None),
    "flush-1": ("flush", 1, False), "flush-5": ("flush", 5, False), "flush-all": ("flush", -1, False),
    "flush-first3": ("flush", 3, True),     # USB only: two at the start, one when it is written, then it works
}
BEFORE = {}     # Kind of disk: writes and flushes before CalicOS has the computer
MACHINE = {"ahci": "q35", "nvme": "q35", "usb": "q35", "ide": "pc"}
DEVICE = {"ahci": ["-device", "ide-hd,drive=bad,bus=ide.0,bootindex=1"], "nvme": ["-device", "nvme,serial=x,drive=bad,bootindex=1"],
          "ide": ["-device", "ide-hd,drive=bad,bus=ide.0,unit=0,bootindex=1"],
          "usb": ["-device", "qemu-xhci", "-device", "usb-storage,drive=bad,bootindex=1"]}


def prepare(image, kind, raw, guest=""):
    """A copy of the image with the guest's part on it, and its kernels told which kind of disk they start from."""
    if kind == "usb":
        shutil.copyfile(image, raw)
    else:
        sv.tagged(image, raw)
    if kind == "nvme":
        data = raw.read_bytes()
        with raw.open("r+b") as f:
            for base, count in ((sv.C, 307200), (sv.ESP, 65536)):
                at = data.find(b"CALICOS-DEV-SATA", base*512, (base + count)*512)
                while at >= 0:
                    f.seek(at)
                    f.write(b"CALICOS-DEV-NVME")
                    at = data.find(b"CALICOS-DEV-SATA", at + 16, (base + count)*512)
    c = f"{raw}@@{sv.C*512}"
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(ring3_vm.AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/DiskErr.HC", data=GUEST.replace("  EXTRA\n", "  DeVBox;\n" if guest else "").replace("\nU8 *de_names", guest + "\nU8 *de_names").encode("latin-1"))
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(ring3_vm.AFTER, b'    Adam("#include \\"C:/Home/DiskErr\\";");\n' + ring3_vm.AFTER))
    return c


def rules(what, count, sector):
    """blkdebug's rules: one error at the COUNTth command of that kind, or (0) at every one."""
    if what is None:
        return ""
    if what == "read":
        return f'[inject-error]\nevent = "none"\niotype = "read"\nerrno = "5"\nsector = "{sector}"\nonce = "on"\n'
    if not count:
        return f'[inject-error]\nevent = "none"\niotype = "{what}"\nerrno = "5"\n'
    event = {"write": "write_aio", "flush": "flush_to_disk"}[what]
    once = "on" if count > 0 else "off"     # Below 0: from that one on, all
    count = abs(count)
    steps = "".join(f'[set-state]\nevent = "{event}"\nstate = "{i}"\nnew_state = "{i + 1}"\n\n' for i in range(1, count))
    return steps + f'[inject-error]\nevent = "{event}"\niotype = "{what}"\nstate = "{count}"\nerrno = "5"\nonce = "{once}"\n'


def answers(text):
    return {m[1]: int(m[2]) for m in re.finditer(r"DISK\|([a-z ]+)\|(\d+)", text)}


def got_log(text, words):
    return sum(words in x for x in text.splitlines() if x.startswith("LOG|"))


def one(image, kind, case, say):
    what, count, writable = CASES[case]
    if kind == "usb" and case in ("flush-1", "flush-all"):
        writable = True     # A stick that never confirmed a flush: docs/drivers/DISK-WAITS.md
    unsure = kind == "usb" and case == "flush-all"
    cr3 = ""
    folder = WORK / f"{kind}-{case}"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw, cfg, port = folder / "disk.raw", folder / "errors.txt", folder / "serial.txt"
    c = prepare(image, kind, raw)
    sector = 0
    if what == "read":
        head = sv.run("mcopy", "-i", c, READ_FILE, "-")[:512]
        sector = raw.read_bytes().index(head) // 512
    if what in ("write", "flush"):
        count += BEFORE[kind][what] * (1 if count > 0 else -1)
    cfg.write_text(rules(what, count, sector))
    if case == "flush-first3":
        cfg.write_text("".join(f'[set-state]\nevent = "flush_to_disk"\nstate = "{i}"\nnew_state = "{i + 1}"\n\n[inject-error]\nevent = "flush_to_disk"\n'
                               f'iotype = "flush"\nstate = "{i}"\nerrno = "5"\nonce = "on"\n\n' for i in (1, 2, 3)))
    # The events come from the raw driver, so blkdebug is the one below it
    graph = {"driver": "raw", "node-name": "bad", "file": {"driver": "blkdebug", "config": str(cfg),
             "image": {"driver": "file", "filename": str(raw)}}}
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    log = (folder / "qemu.txt").open("wb")
    p = subprocess.Popen(
        ["qemu-system-x86_64", "-name", f"diskerr-{kind}-{case}", "-machine", MACHINE[kind], "-accel", "kvm", "-smp", "2",
         "-m", "2048", "-nic", "none", "-display", "none", "-monitor", "none", "-qmp", "stdio", "-serial", f"file:{port}",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-blockdev", json.dumps(graph), *DEVICE[kind],
         *(["-trace", "pci_nvme_err_aio", "-trace", "pci_nvme_flush_ns", "-trace", "pci_nvme_write"] if kind == "nvme" else [])],  # QEMU doesn't count failed flushes of an NVMe disk
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=log, text=True)
    began, text, events, tables, mine, first = time.time(), "", [], None, None, None
    counts = {}

    def ask(command, **more):
        p.stdin.write(json.dumps({"execute": command, **({"arguments": more} if more else {})}) + "\n")
        p.stdin.flush()
        for line in p.stdout:
            got = json.loads(line)
            if got.get("event") == "BLOCK_IO_ERROR":
                events.append((round(time.time() - began, 1), got["data"]["operation"], got["data"]["action"]))
            if "return" in got or "error" in got:
                return got.get("return")
        raise BrokenPipeError("QEMU is gone")
    try:
        json.loads(p.stdout.readline())
        ask("qmp_capabilities")
        # Asking often also keeps QEMU going: see slot_vm.start
        while time.time() < began + 75 and "DISK|END" not in text and p.poll() is None:
            time.sleep(0.1)
            now = time.time() - began
            regs = ask("human-monitor-command", **{"command-line": "info registers"})
            cr3 = (re.search(r"CR3=([0-9a-f]+)", regs) or [0, ""])[1]
            for d in ask("query-blockstats"):
                if d.get("qdev") or d.get("device"):
                    st = d["stats"]
                    if d.get("node-name") == "bad":
                        counts = {k: st[f"failed_{k}_operations"] for k in ("rd", "wr", "flush")} | {
                            f"all {k}": st[f"{k}_operations"] for k in ("rd", "wr", "flush")}
            if int(cr3 or "0", 16):
                if tables is None:
                    tables = cr3
                elif cr3 != tables and mine is None and int(cr3, 16) < 0x400000:
                    mine = now          # CalicOS: 0x11B000. The firmware: 0x800000 or near the end of memory
            if kind == "nvme":
                seen = (folder / "qemu.txt").read_text("latin-1")
                # QEMU passes over a flush when nothing was written since the last one: blkdebug never sees it
                counts["all flush"] = len(re.findall(r"pci_nvme_write (?:(?!pci_nvme_flush_ns).)*pci_nvme_flush_ns", seen, re.S))
                if what == "flush":
                    counts["flush"] = seen.count("pci_nvme_err_aio")
            if case == "none" and (mine is None or mine == now):
                BEFORE[kind] = {"write": counts.get("all wr", 0), "flush": counts.get("all flush", 0)}
            if first is None and (counts.get("rd") or counts.get("wr") or counts.get("flush")):
                first = now
            text = port.read_text("latin-1") if port.exists() else ""
        took = time.time() - began
        if "DISK|END" in text:
            time.sleep(8)       # StartUp/DiskWatch.HC looks every 2 s, and once more after 4 s. So no window means none
        ask("human-monitor-command", **{"command-line": f"screendump {folder}/end.ppm"})
        time.sleep(1)
        if unsure:      # The power button: what does the shutdown's line say of this disk?
            ask("system_powerdown")
            try:
                p.wait(40)
            except subprocess.TimeoutExpired:
                print(f"     {kind} {case}: still on 40 s after the power button")
        if p.poll() is None:
            ask("quit")
            p.wait(10)
    except (BrokenPipeError, subprocess.TimeoutExpired, ValueError) as x:
        say(False, f"{kind} {case}: {x!r}")
        took = time.time() - began
    finally:
        p.kill()
        p.wait()
        log.close()
    (folder / "proof.txt").write_text(f"CR3 first {tables}, last {cr3}; CalicOS at {mine}; first error at {first}\n{counts}\n{events}\n")
    if case == "none":
        print(f"     {kind}: before CalicOS has the computer: {BEFORE.get(kind)}")
    print(f"     {kind} {case}: CalicOS has the computer after {mine or -1:.1f} s, first error after {first or -1:.1f} s, {counts}, "
          f"{len(events)} reports {events[:2]}")
    if what:
        n = counts.get({"read": "rd", "write": "wr", "flush": "flush"}[what], 0)
        say(n == (3 if case == "flush-first3" else 1) if CASES[case][1] > 0 else n > 0, f"{kind} {case}: {n} errors were delivered")
        say(bool(mine and first and first >= mine), f"{kind} {case}: and the first to CalicOS, not to the firmware")
    judge(text, folder / "end.ppm", f"{kind} {case}", writable, took, say, unsure)
    if unsure:
        kept = re.findall(r"System\S*", sv.run("mdir", "-b", "-i", c, "::/Logs", ok=False).decode("latin-1"))
        logs = "".join(sv.run("mtype", "-i", c, "::/Logs/" + n, ok=False).decode("latin-1") for n in kept)
        steps = re.search(r"Shutdown steps: .*", logs)
        say(bool(steps) and "C (it doesn't confirm)" in steps[0], f"{kind} {case}: the shutdown's line: {steps[0] if steps else 'none'}")
        say(got_log(text, "doesn't confirm a flush: nobody knows") == 1 and answers(text).get("updater may go on") == 1,
            f"{kind} {case}: an update may go on, and the log says once that nothing is confirmed")
    if case == "flush-first3":
        say("it doesn't confirm a flush" in text and "it confirms flushes now" in text, f"{kind} {case}: the log says that it didn't confirm, and then did")
    raw.unlink()


TRAY_GUEST = r'''
I64 *TgVar(U8 *name)
{
  CHashGlblVar *v=HashFind(name,wmTopTask->hash_table,HTT_GLBL_VAR);
  if (v) return v->data_addr;
  return NULL;
}
U0 DeVBox()
{//A second disk, a stick that fails at every flush: save on it, then take it out by the icon beside the clock
  I64 i,x=0,n=-1,*let,*state,*save;
  for (i=0;i<60 && !x;i++) {
    x=UsbLet;
    Sleep(200);
  }
  SmSerial("DISK|stick|%d\n",x!=0);
  if (!x) return;
  SmSerial("DISK|saved on it|%d\n",ToBool(FileWrite(MStrPrint("%C:/One.TXT",x),"one line\n",9)));
  SmSerial("DISK|flag|%d\n",ToBool(Let2BlkDev(x)->flags&0x2000));
  Sleep(4000);
  SmSerial("DISK|look|1\n");	//The message
  Sleep(3000);
  for (i=0;i<tray_num;i++)
    if (!StrCmp(tray[i].name,"USB stick")) n=i;
  let=TgVar("ust_let");
  state=TgVar("ust_state");
  save=TgVar("cdTraySave");
  if (n<0 || !let || !state || !save) return;
  *let=x;
  *state=1;
  tray_open=n;
  *save=n;
  TaskMsg(wmTopTask,0,MSG_KEY_DOWN,0,0,0);
  for (i=0;i<50 && *state==1;i++) Sleep(100);
  SmSerial("DISK|out|%d\n",*state==2);
  tray_open=n;
  Sleep(1000);
  SmSerial("DISK|look|2\n");
  Sleep(3000);
  tray_open=-1;
}
'''


def tray(image, say):
    """The words beside the clock for a stick that never confirms a flush, and for one that does"""
    for case, bad in (("tray-good", False), ("tray-unsure", True)):
        folder = WORK / case
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        raw, stick, cfg, port = (folder / n for n in ("disk.raw", "stick.raw", "errors.txt", "serial.txt"))
        prepare(image, "ahci", raw, TRAY_GUEST)
        with stick.open("wb") as f:
            f.truncate(48 << 20)
        subprocess.run(["sfdisk", "-q", str(stick)], input=b"label: dos\nstart=2048, size=68000, type=c\n", check=True)
        sv.run("mkfs.fat", "-F", "32", "-s", "1", "--offset=2048", stick, "34000")
        cfg.write_text(rules("flush" if bad else None, -1, 0))
        graph = {"driver": "raw", "node-name": "stick", "file": {"driver": "blkdebug", "config": str(cfg), "image": {"driver": "file", "filename": str(stick)}}}
        shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
        log = (folder / "qemu.txt").open("wb")
        p = subprocess.Popen(
            ["qemu-system-x86_64", "-name", f"diskerr-{case}", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
             "-display", "none", "-monitor", "stdio", "-serial", f"file:{port}",
             "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd", "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
             "-drive", f"if=none,id=bad,format=raw,file={raw}", *DEVICE["ahci"],
             "-blockdev", json.dumps(graph), "-device", "qemu-xhci", "-device", "usb-storage,drive=stick,share-rw=on"],
            stdin=subprocess.PIPE, stdout=log, stderr=log, text=True)
        # QEMU passes over a flush, and calls it good, while nothing was written. So write a block, behind the partition
        p.stdin.write('qemu-io stick "write 47M 512"\n')
        p.stdin.flush()
        time.sleep(1)
        if "wrote 512/512" not in (folder / "qemu.txt").read_text("latin-1"):
            say(False, f"{case}: QEMU didn't write its block, so the stick confirms the first flush: see {folder}/qemu.txt")
        began, text, seen = time.time(), "", 0
        try:
            while time.time() < began + 100 and "DISK|END" not in text and p.poll() is None:
                time.sleep(0.1)
                p.stdin.write("info status\n")     # Asking often keeps QEMU going: see slot_vm.start
                p.stdin.flush()
                text = port.read_text("latin-1") if port.exists() else ""
                if f"DISK|look|{seen + 1}" in text:
                    seen += 1
                    p.stdin.write(f"screendump {folder}/look{seen}.ppm\n")
                    p.stdin.flush()
        finally:
            p.kill()
            p.wait()
            log.close()
        got = answers(text)
        say(got.get("stick") == 1 and got.get("saved on it") == 1, f"{case}: the stick is there and can be written")
        say(got.get("flag") == int(bad), f"{case}: it {'counts' if bad else 'does not count'} as one that can't confirm")
        say(got.get("out") == 1, f"{case}: Eject works")
        try:
            with Image.open(folder / "look1.ppm") as im:
                say(message(im.convert("RGB")) == bad, f"{case}: {'a' if bad else 'no'} window says that it doesn't confirm")
        except OSError as x:
            say(False, f"{case}: no picture: {x}")
        print(f"     {case}: the words after Eject are in {folder}/look2.ppm")
        raw.unlink()


PULL_GUEST = r'''
I64 PgStick(Bool there)
{
  I64 i;
  for (i=0;i<150 && (UsbLet!=0)!=there;i++) Sleep(200);
  return UsbLet;
}
Bool PgSave(I64 l,I64 size)
{
  U8 *b=CAlloc(size),name[32];
  Bool ok=FALSE;
  StrPrint(name,"%C:/Save.BIN",l);
  try
    ok=ToBool(FileWrite(name,b,size));
  catch
    Fs->catch_except=TRUE;
  Free(b);
  return ok;
}
U0 DeVBox()
{//Pulled out while it saves, another one in
  I64 l=PgStick(TRUE);
  SmSerial("DISK|stick|%d\n",l!=0);
  Sleep(3000);	//DiskWatch has begun by now
  SmSerial("DISK|do|1\n");
  SmSerial("DISK|first saved|%d\n",PgSave(l,4000000));
  SmSerial("DISK|gone|%d\n",!PgStick(FALSE));
  Sleep(9000);
  SmSerial("DISK|do|2\n");
  Sleep(6000);
  SmSerial("DISK|do|3\n");
  Sleep(4000);
  SmSerial("DISK|do|4\n");
  l=PgStick(TRUE);
  SmSerial("DISK|second stick|%d\n",l!=0);
  if (l) {
    Sleep(1000);
    SmSerial("DISK|second saved|%d\n",PgSave(l,100000));
  }
  Sleep(9000);
  SmSerial("DISK|do|5\n");
  Sleep(2000);
}
'''


def pull(image, say):
    """A stick is pulled out while something is being saved on it. What is said, what can typed keys do to it, and the next stick"""
    folder = WORK / "pull"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw, port = folder / "disk.raw", folder / "serial.txt"
    prepare(image, "ahci", raw, PULL_GUEST)
    for name in ("s1", "s2"):
        stick = folder / (name + ".raw")
        with stick.open("wb") as f:
            f.truncate(48 << 20)
        subprocess.run(["sfdisk", "-q", str(stick)], input=b"label: dos\nstart=2048, size=68000, type=c\n", check=True)
        sv.run("mkfs.fat", "-F", "32", "-s", "1", "--offset=2048", stick, "34000")
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    log = (folder / "qemu.txt").open("wb")
    p = subprocess.Popen(
        ["qemu-system-x86_64", "-name", "diskerr-pull", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio", "-serial", f"file:{port}",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd", "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"if=none,id=bad,format=raw,file={raw}", *DEVICE["ahci"], "-device", "qemu-xhci,id=x",
         "-drive", f"if=none,id=d1,format=raw,file={folder}/s1.raw,throttling.bps-write=400000", "-drive", f"if=none,id=d2,format=raw,file={folder}/s2.raw",
         "-device", "usb-storage,id=s1,drive=d1,bus=x.0"],
        stdin=subprocess.PIPE, stdout=log, stderr=log, text=True)

    def tell(*lines):
        p.stdin.write("".join(x + "\n" for x in lines))
        p.stdin.flush()

    def picture(name):
        tell(f"screendump {folder}/{name}.ppm")
        time.sleep(1)
        with Image.open(folder / f"{name}.ppm") as im:
            return im.convert("RGB")
    began, text, step, pics = time.time(), "", 0, {}
    try:
        while time.time() < began + 170 and "DISK|END" not in text and p.poll() is None:
            time.sleep(0.1)
            tell("info status")     # Asking often keeps QEMU going: see slot_vm.start
            text = port.read_text("latin-1") if port.exists() else ""
            if f"DISK|do|{step + 1}\n" not in text:
                continue
            step += 1
            if step == 1:
                time.sleep(3)
                tell("device_del s1")
            elif step == 2:
                pics["lost"] = picture("lost")
                for key in "1 2 3 4 5 6 7 8 9 ret spc a b c ret".split():
                    tell(f"sendkey {key}")
                    time.sleep(0.15)
                time.sleep(1)
                pics["typed"] = picture("typed")
            elif step == 3:
                tell("sendkey esc")
                time.sleep(2)
                pics["closed"] = picture("closed")
            elif step == 4:
                tell("device_add usb-storage,id=s2,drive=d2,bus=x.0")
            elif step == 5:
                pics["second"] = picture("second")
    finally:
        p.kill()
        p.wait()
        log.close()
    got = answers(text)
    say(step == 5 and got.get("stick") == 1, f"pull: all steps were done ({step} of 5)")
    say(got.get("first saved") == 0 and got.get("gone") == 1, "pull: it was pulled out while it saved, and the file isn't called saved")
    if len(pics) == 4:
        say(message(pics["lost"]), f"pull: a window says so: see {folder}/lost.ppm")
        w, h = pics["lost"].size
        text_at = (w // 2 - 150, h // 2 - 60, w // 2 + 150, h // 2 + 40)
        say(message(pics["typed"]) and pics["typed"].crop(text_at).tobytes() == pics["lost"].crop(text_at).tobytes(),
            "pull: typed letters, Enter and Space neither change nor close it")
        say(not message(pics["closed"]), "pull: Esc closes it, and no other window comes")
        say(not message(pics["second"]), "pull: no window for the second stick")
    say(got.get("second stick") == 1 and got.get("second saved") == 1, "pull: the second stick can be written")
    raw.unlink()


PAUSE_GUEST = r'''
U0 DeVBox()
{
  I64 i;
  for (i=0;i<60 && !UsbLet;i++) Sleep(200);
  SmSerial("DISK|stick|%d\n",UsbLet!=0);
  if (SAVE && UsbLet) SmSerial("DISK|saved on it|%d\n",ToBool(FileWrite(MStrPrint("%C:/One.TXT",UsbLet),"one line\n",9)));
}
'''


def pause(image, say):
    """Before the power goes, a stick that was written to and doesn't confirm gets 10 s. Nobody else does, and a key or the button skips it"""
    plain = None
    for case, bad, save, skip in (("good", False, 1, None), ("unwritten", True, 0, None), ("unsure", True, 1, None),
                                  ("enter", True, 1, "sendkey ret"), ("button", True, 1, "system_powerdown")):
        folder = WORK / f"pause-{case}"
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        raw, stick, cfg, port = (folder / n for n in ("disk.raw", "stick.raw", "errors.txt", "serial.txt"))
        c = prepare(image, "ahci", raw, PAUSE_GUEST.replace("SAVE", str(save)))
        with stick.open("wb") as f:
            f.truncate(48 << 20)
        subprocess.run(["sfdisk", "-q", str(stick)], input=b"label: dos\nstart=2048, size=68000, type=c\n", check=True)
        sv.run("mkfs.fat", "-F", "32", "-s", "1", "--offset=2048", stick, "34000")
        cfg.write_text(rules("flush" if bad else None, -1, 0))
        graph = {"driver": "raw", "node-name": "stick", "file": {"driver": "blkdebug", "config": str(cfg), "image": {"driver": "file", "filename": str(stick)}}}
        shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
        log = (folder / "qemu.txt").open("wb")
        p = subprocess.Popen(
            ["qemu-system-x86_64", "-name", f"diskerr-pause-{case}", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
             "-display", "none", "-monitor", "stdio", "-serial", f"file:{port}",
             "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd", "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
             "-drive", f"if=none,id=bad,format=raw,file={raw}", *DEVICE["ahci"],
             "-blockdev", json.dumps(graph), "-device", "qemu-xhci", "-device", "usb-storage,drive=stick,share-rw=on"],
            stdin=subprocess.PIPE, stdout=log, stderr=log, text=True)
        # QEMU passes over a flush, and calls it good, while nothing was written. So write a block, behind the partition
        p.stdin.write('qemu-io stick "write 47M 512"\n')
        p.stdin.flush()
        time.sleep(1)
        if "wrote 512/512" not in (folder / "qemu.txt").read_text("latin-1"):
            say(False, f"{case}: QEMU didn't write its block, so the stick confirms the first flush: see {folder}/qemu.txt")

        def run(until, seconds):
            """Ask QEMU often until UNTIL() or the end. True: it came"""
            end = time.time() + seconds
            while time.time() < end and p.poll() is None and not until():
                time.sleep(0.05)
                try:
                    p.stdin.write("info status\n")     # See slot_vm.start
                    p.stdin.flush()
                except BrokenPipeError:
                    pass        # It is just switching off: wait for its end
            return until()

        def text():
            return port.read_text("latin-1") if port.exists() else ""
        took = None
        try:
            run(lambda: "DISK|END" in text(), 100)
            run(lambda: False, 3)
            began = time.time()
            p.stdin.write("system_powerdown\n")
            p.stdin.flush()
            if bad and save and plain:
                run(lambda: False, plain + 3)
                p.stdin.write(f"screendump {folder}/box.ppm\n")
                p.stdin.write((skip or "info status") + "\n")
                p.stdin.flush()
            if run(lambda: p.poll() is not None, 60):
                took = time.time() - began
        except BrokenPipeError:
            took = None
        finally:
            p.kill()
            p.wait()
            log.close()
        name = f"pause {case}"
        say(answers(text()).get("stick") == 1 and answers(text()).get("saved on it", 0) == save, f"{name}: the stick is there" + (" and was written to" if save else ", nothing was written to it"))
        print(f"     {name}: off {took or -1:.1f} s after the power button")
        logs = "".join(sv.run("mtype", "-i", c, "::/Logs/" + n, ok=False).decode("latin-1")
                       for n in re.findall(r"System\S*", sv.run("mdir", "-b", "-i", c, "::/Logs", ok=False).decode("latin-1")))
        say("Clean stop" in logs, f"{name}: the log says \"Clean stop\"")
        say(("(it doesn't confirm)" in logs) == bool(bad and save), f"{name}: the log {'names' if bad and save else 'does not name'} it as one that doesn't confirm")
        if case == "good":
            plain = took
            if not took:
                say(False, f"{name}: it didn't switch off, so the other times would prove nothing")
                break
        elif took is None:
            say(False, f"{name}: it didn't switch off in 60 s")
        elif skip:
            say(plain + 2.5 < took < plain + 6, f"{name}: skipped, {took - plain:.1f} s longer than with a good stick")
        elif save:
            say(plain + 8.5 < took < plain + 14, f"{name}: {took - plain:.1f} s longer than with a good stick, see {folder}/box.ppm")
        else:
            say(took < plain + 3, f"{name}: no pause ({took - plain:.1f} s)")
        raw.unlink()


def near(pixel, want):
    return all(abs(a - b) <= TOLERANCE for a, b in zip(pixel, want))


def message(im):
    """Is the message of StartUp/DiskWatch.HC there? Its dark blue title bar, in the middle of a screen of any size."""
    rows = 0
    for y in range(im.height * 3 // 4):
        blue = all(r < 60 and g < 60 and b > 120 for r, g, b in (im.getpixel((im.width // 2 - d, y)) for d in (20, 40, 60)))
        rows = rows + 1 if blue else 0
        if rows >= 12:
            return True
    return False


def behind(im):
    """The message covers is_desktop's point in the middle. So: the taskbar, and the background at the left edge, below the
    icons. Without a desktop there is a white terminal in both places."""
    return near(im.getpixel((im.width // 2, im.height - 10)), GREY) and near(im.getpixel((20, im.height * 5 // 8)), TEAL)


def judge(text, picture, name, writable, took, say, unsure=False):
    got = answers(text)
    said = [x[4:170] for x in text.splitlines() if x.startswith("LOG|") and re.search(r"error|fail|couldn|status|sense|answer", x)]
    print("".join(f"       log: {x}\n" for x in said[:6]), end="")
    try:
        with Image.open(picture) as im:
            im = im.convert("RGB")
            window = message(im)
            desk = is_desktop(im) or window and behind(im)
    except OSError:
        desk = window = False
    say(desk and "DISK|desktop" in text, f"{name}: the desktop comes ({took:.0f} s)" if "DISK|END" in text else
        f"{name}: no desktop, or no answer, after {took:.0f} s: see {picture}")
    if "DISK|END" in text:
        closed = not got.get("writable")
        say(bool(got.get("unsure")) == unsure, f"{name}: the disk {'counts' if unsure else 'does not count'} as one that can't confirm a flush")
        say(window == (closed or unsure), f"{name}: " + ("a window says that the disk is closed" if closed else
            "a window says that the disk doesn't confirm" if unsure else "no window speaks of the disk"))
        say(got.get("settings asked") == 1, f"{name}: the desktop was asked to save two settings, and went on")
        say(got.get("settings saved") == int(not closed), f"{name}: they are {'not ' if closed else ''}on the disk")
        say(got.get("bad reads") == 0, f"{name}: files can be read ({got.get('bad reads')} of 20 reads failed)")
        if writable is None:
            say(not got.get("saved"), f"{name}: a file that couldn't be written isn't called saved")
        else:
            say(bool(got.get("saved")) == writable and bool(got.get("writable")) == writable,
                f"{name}: the disk {'can still be' if writable else 'is no longer'} written")


def vbox(image, say):
    from tools.tests import vbox_vm as vv
    if pid := vv.qemu_runs():
        print(f"A QEMU machine is running (process {pid})", file=sys.stderr)
        return sys.exit(3)
    load, twice = int(os.environ.get("LOAD", "30")), os.environ.get("TWICE") == "1"
    vv.WORK.mkdir(parents=True, exist_ok=True)
    vv.clean()
    machines = []
    try:
        for name in ("disk-error", "disk-error-2")[:1 + twice]:
            folder = WORK / f"vbox-{name}"
            shutil.rmtree(folder, ignore_errors=True)
            folder.mkdir(parents=True)
            raw, vdi, extra, second = (folder / n for n in ("disk.raw", "disk.vdi", "extra.raw", "second.vdi"))
            bad = 90000     # A sector behind the end of the file, and outside the partition
            prepare(image, "ahci", raw, VBOX_GUEST.replace("BADPLACE", str(bad)).replace("LOADSECS", str(load)))
            with extra.open("wb") as f:
                f.truncate(48 << 20)
            subprocess.run(["sfdisk", "-q", str(extra)], input=b"label: dos\nstart=2048, size=68000, type=c\n", check=True)
            sv.run("mkfs.fat", "-F", "32", "-s", "1", "--offset=2048", extra, "34000")
            sv.run("mcopy", "-i", f"{extra}@@{2048*512}", "-", "::/FATMARK.TXT", data=b"x")
            for a, b in ((raw, vdi), (extra, second)):
                vv.vbox("convertfromraw", a, b, "--format", "VDI", "--variant", "Fixed")
                a.unlink()
            os.truncate(second, vv.VDI_HEAD + (40 << 20))
            vv.MACHINES[name] = ("efi64", "sata", 2048, 2, None, {})
            vm = vv.Machine(name, folder, vdi)
            machines.append(vm)
            vv.vbox("storageattach", vm.name, "--storagectl", "Disk", "--port", 1, "--device", 0, "--type", "hdd", "--medium", second)
            for kind in ("IgnoreFlush", "IgnoreFlushAsync"):
                vv.vbox("setextradata", vm.name, f"VBoxInternal/Devices/ahci/0/LUN#1/Config/{kind}", 1)
        for vm in machines:
            vm.start()
        for vm in machines:
            why = vv.wait(vm, 110 + load, "DISK|END")
            took = time.monotonic() - vm.began
            vm.picture("end")
            vm.off()
            text = vm.serial()
            log = "".join(p.read_text("latin-1") for p in (vm.folder / "vm").glob("*/Logs/VBox.log"))
            (vm.folder / "VBox.log").write_text(log, "latin-1")
            # Port 1's read errors at the bad place are wanted. What else went wrong?
            lines = [x for x in re.findall(r"AHCI#0P\d: .*", log) if not re.match(rf"AHCI#0P1: Read at offset {bad*512} ", x)]
            name = f"VirtualBox, {vm.name[len(vv.PREFIX):]}"
            judge(text, vm.folder / "end.png", name, True, took, say)
            got = answers(text)
            print(f"     {name}: {why or 'finished'}; " + ", ".join(f"{k} {v}" for k, v in got.items()))
            real = re.findall(rf"AHCI#0P1: Read at offset {bad*512} .*", log)
            say(got.get("good place read before any error") == 30, f"{name}: control: before any error the good place can be read")
            say(len(real) > 0, f"{name}: VBox.log shows {len(real)} errors at the bad place" + (f", as: {real[0]}" if real else ""))
            say(got.get("bad place read") == 0, f"{name}: the bad place gives an error")
            say(got.get("good place read") == 30, f"{name}: a good place after it can be read ({got.get('good place read')} of 30)")
            say(got.get("files", 0) > 20 and got.get("wrong files") == 0,
                f"{name}: {got.get('files')} files saved and read in {load} s on both disks, {got.get('wrong files')} wrong")
            say(not lines, f"{name}: VBox.log has {len(lines)} other disk errors" + "".join("\n       " + x for x in lines[:6]))
    finally:
        for vm in machines:
            try:
                vm.off()
                vv.vbox("storageattach", vm.name, "--storagectl", "Disk", "--port", 1, "--device", 0, "--type", "hdd", "--medium", "none", ok=False)
                vv.vbox("closemedium", "disk", vm.folder / "second.vdi", ok=False)
                vm.remove()
            except (RuntimeError, OSError, subprocess.SubprocessError) as x:
                say(False, f"clean-up: {x!r}")
            for n in ("disk.vdi", "second.vdi"):
                (vm.folder / n).unlink(missing_ok=True)


def main():
    args = [a for a in sys.argv[1:] if a[:2] != "--"]
    if not args:
        sys.exit(__doc__)
    image = Path(args[0]).resolve()
    only = os.environ.get("CASES", "").split()
    for case in only:   # Also write-7 or flush-3
        if case not in CASES and re.fullmatch(r"(write|flush)-\d+", case):
            CASES[case] = (case[:5], int(case[6:]), case[0] == "w")
    lines = []

    def say(ok, text):
        lines.append(ok)
        print("ok  " if ok else "FAIL", text, flush=True)
    if "--vbox" in sys.argv:
        vbox(image, say)
        print("all passed" if all(lines) else f"{lines.count(False)} failed")
        return not all(lines)
    if "tray" in args[1:]:
        tray(image, say)
    if "pause" in args[1:]:
        pause(image, say)
    if "pull" in args[1:]:
        pull(image, say)
    for kind in [a for a in args[1:] if a not in ("tray", "pull", "pause")] or ([] if args[1:] else ["ahci", "nvme", "ide", "usb"]):
        for case in ["none"] + [c for c in only or CASES if c != "none" and (c != "flush-first3" or kind == "usb")]:
            before = lines.count(False)
            try:
                one(image, kind, case, say)
            except Exception as x:  # noqa: BLE001
                say(False, f"{kind} {case}: {x!r}")
            if case == "none" and lines.count(False) > before:
                print(f"     {kind}: fails without any error, so its other cases prove nothing and are left out")
                break
    bad = lines.count(False)
    print(f"{bad} failed" if bad else "all passed")
    return bool(bad)


if __name__ == "__main__":
    sys.exit(main())

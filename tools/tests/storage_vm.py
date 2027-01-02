#!/usr/bin/env python3
"""Can files get lost? python3 -B tools/tests/storage_vm.py build/calicos-REV.raw [files] [cut] [ide] [damaged] [third] [names] [usb] [lost] [flush] [flush2] [refused] [big] [move] [loader] [cancel] [short] [retry] [slow] [grow]

files: a FAT32 and a RedSea drive: names that are taken, full drives, folders that grow, copies that
fail. Afterwards Linux checks the FAT drive: no lost clusters. cut: files are replaced while every write
is recorded, then the power goes after each write in turn: every file must be the old or the new one.
ide: a disk on an old IDE controller fails a write, and must be heard. Run damaged separately for one VM.
cancel: run separately. A try whose kernel is missing never begins. It can be cancelled.
loader: run separately. NewSys.HC puts a new start-up loader on C, with a power cut at every write.
move: run separately. Move and typed copies must not lose anything, hidden files and folders included.
flush: run separately. A stick that doesn't know the flush command works, one that fails at it is noticed.
flush2: the same for one that answers nothing useful, from the start or only later. refused: a disk that can't put
down what it has: every file that was being written must hear of it. And the flush of all drives before the end.
big: run separately. Writing at the end of a file of 4 GB, the most that FAT32 can have, must not free its clusters.
lost: run separately. A disk that says yes and writes nothing: a new system on trial must notice.
usb: run separately. A USB disk with a cache of its own loses the writes it wasn't told to finish.
names: run separately. A stick with Russian and Polish names: deleting one folder must not delete others.
short: run separately. The short name of a long one must never be that of another file, also on disks from before.
third: run separately for rename, gaps, RedSea allocation and cyclic EBRs.
damaged: malformed folders, chains, FSInfo and a non-mirrored FAT32 volume.
"""
import json
import os
import re
import shutil
import struct
import subprocess
import tempfile
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import power_cut as pc, slot_rec as sr, slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
FAT_AT, FAT_MB, RED_AT, RED_MB = 2048, 40, 2048 + 41*2048, 6
OLD, NEW = b"o"*20001, b"N"*33003

COMMON = r'''
U8 *so=CAlloc(65536);
I64 sbad=0;
U0 Say(U8 *what,Bool ok)
{
  if (ok) CatPrint(so,"ok   %s\n",what);
  else {
    CatPrint(so,"FAIL %s\n",what);
    sbad++;
  }
}
U8 *Pat(I64 size,I64 seed)
{
  I64 i;
  U8 *b=MAlloc(size+8);
  for (i=0;i<size;i++) b[i]='A'+(i/7+i/512*3+seed)%26;
  return b;
}
Bool Put(U8 *name,I64 size,I64 seed)
{//FALSE also when it throws
  U8 *b=Pat(size,seed);
  I64 c=0;
  try
    c=FileWrite(name,b,size);
  catch
    Fs->catch_except=TRUE;
  Free(b);
  return ToBool(c);
}
Bool Is(U8 *name,I64 size,I64 seed)
{
  U8 *b=Pat(size,seed),*r=NULL;
  I64 n=-1;
  Bool ok=FALSE;
  if (FileFind(name,,FUF_JUST_FILES) && (r=FileRead(name,&n)) && n==size && !MemCmp(b,r,size)) ok=TRUE;
  Free(b);
  Free(r);
  return ok;
}
Bool Cp(U8 *a,U8 *b)
{
  Bool ok=FALSE;
  try
    ok=Copy(a,b);
  catch
    Fs->catch_except=TRUE;
  return ok;
}
U8 *N(U8 let,U8 *rest)
{
  return MStrPrint("%c:/%s",let,rest);
}
'''

LOGS = r'''
Bool Logs(U8 l,I64 from,I64 to)
{//Eight files grow from "from" bytes to "to" bytes, closed together as the log does it, if this system can
  CHashExport *e=HashFind("FCloseAll",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  I64 (*all)(CFile **a,I64 n);
  CFile *f[8];
  U8 *b,n[STR_LEN];
  I64 i;
  Bool ok=TRUE;
  for (i=0;i<8;i++) {
    b=Pat(to,20+i);
    StrPrint(n,"%c:/Log%d.DAT",l,i);
    f[i]=FOpen(n,"w+");
    if (!f[i] || !FBlkWrite(f[i],b+from/512*512,from/512,(to+511)/512-from/512)) ok=FALSE;
    if (f[i]) f[i]->de.size=to;
    Free(b);
  }
  if (e) {
    all=e->val;
    if ((*all)(f,8)) ok=FALSE;
  } else
    for (i=0;i<8;i++) FClose(f[i]);
  return ok;
}
'''

FILES = COMMON + r'''
U0 Both(U8 l,U8 *fs)
{//The same on FAT32 and RedSea
  U8 st[STR_LEN],n1[STR_LEN];
  CFile *f;
  CDirEntry de;
  I64 i,ok;
  U8 *b=Pat(1024,1);
  DirMk(N(l,"Photos"));
  Put(N(l,"Photos/In.TXT"),3000,5);
  StrPrint(st,"%s: a file doesn't replace a folder (whole file)",fs);
  Say(st,!Put(N(l,"Photos"),600,1) && Is(N(l,"Photos/In.TXT"),3000,5));
  f=FOpen(N(l,"Photos"),"w",1);
  StrPrint(st,"%s: a file doesn't replace a folder (opened)",fs);
  Say(st,!f && Is(N(l,"Photos/In.TXT"),3000,5));
  if (f) FClose(f);
  Put(N(l,"Plain"),700,2);
  try
    DirMk(N(l,"Plain"));
  catch
    Fs->catch_except=TRUE;
  StrPrint(st,"%s: a folder doesn't replace a file",fs);
  Say(st,Is(N(l,"Plain"),700,2));
  f=FOpen(N(l,"ThisNameIsMuchTooLongForCalicOSAndWouldRunOverWhatIsBehindIt.TXT"),"w",1);
  StrPrint(st,"%s: a name that is too long",fs);
  Say(st,!f);
  if (f) FClose(f);
  Put(N(l,"A"),100,3);
  Put(N(l,"A1.TXT"),100,3);
  Del(N(l,"A*.TXT"));
  StrPrint(st,"%s: A*.TXT deletes A1.TXT and not A",fs);
  Say(st,Is(N(l,"A"),100,3) && !FileFind(N(l,"A1.TXT")));
  Put(N(l,"Src"),70000,4);
  Put(N(l,"Dst"),5000,6);
  StrPrint(st,"%s: copy onto a file",fs);
  Say(st,Cp(N(l,"Src"),N(l,"Dst")) && Is(N(l,"Dst"),70000,4) && Is(N(l,"Src"),70000,4));
  Put(N(l,"Dst"),0,6);
  Cp(N(l,"Dst"),N(l,"Empty"));
  StrPrint(st,"%s: an empty file, saved and copied",fs);
  Say(st,FileFind(N(l,"Dst")) && FileFind(N(l,"Empty")));
  Put(N(l,"Dst2"),5000,6);
  f=FOpen(N(l,"Dst2"),"ws",0);
  ok=f && Is(N(l,"Dst2"),5000,6);
  if (f) FClose(f);
  StrPrint(st,"%s: an empty file over another one, which stays until the new one is there",fs);
  Say(st,ok && FileFind(N(l,"Dst2"),&de) && !de.size);
  DirMk(N(l,"Many"));
  ok=TRUE;
  for (i=0;i<60;i++) {
    StrPrint(n1,"%c:/Many/File%d.TXT",l,i);
    Put(n1,900+i,i);
  }
  for (i=0;i<60;i++) {
    StrPrint(n1,"%c:/Many/File%d.TXT",l,i);
    if (!Is(n1,900+i,i)) ok=FALSE;
  }
  StrPrint(st,"%s: 60 files in one folder",fs);
  Say(st,ok);
  Free(b);
}
U0 Shorten(U8 l)
{//Clusters behind the end of a file are given back. That none is lost: fsck, afterwards
  CDirEntry de;
  CDrv *dv=Let2Drv(l);
  I64 n,c,had,more;
  Bool rest,again;
  Put(N(l,"Long.TXT"),9000,8);
  FileFind(N(l,"Long.TXT"),&de);
  n=(9000+dv->spc*512-1)/(dv->spc*512);
  c=ClusNumNext(dv,de.clus,n-1);
  had=ClusNumNext(dv,c,1);
  more=ClusAlloc(dv,c,30,FALSE);
  Say("FAT32: thirty clusters too many, for the test",had==INVALID_CLUS && ClusNumNext(dv,c,30)!=INVALID_CLUS);
  rest=FAT32ShortenClus(dv,de.clus,n);
  again=FAT32ShortenClus(dv,de.clus,n);
  Say("FAT32: a file gives back what is behind its end",rest && ClusNumNext(dv,c,1)==INVALID_CLUS && ClusNumNext(dv,more,1)==INVALID_CLUS);
  Say("FAT32: with nothing behind its end, nothing happens",!again && !FAT32ShortenClus(dv,de.clus,n+5) && !FAT32ShortenClus(dv,de.clus,0));
  Say("FAT32: and it is whole",Is(N(l,"Long.TXT"),9000,8));
  Free(de.full_name);
}

U0 Full(U8 l,U8 *fs,I64 big)
{//C:/Home/Big.DAT (big bytes) doesn't fit any more
  U8 st[STR_LEN],n1[STR_LEN];
  I64 i=0,step=1<<20;
  Put(N(l,"Keep"),40000,7);
  while (step>=512) {//Fill it to the last block
    StrPrint(n1,"%c:/Fill%d",l,i++);
    if (!Put(n1,step,9)) step>>=1;
    if (i>200) step=0;
  }
  StrPrint(st,"%s: full, save a larger file: the old one stays",fs);
  Say(st,!Put(N(l,"Keep"),big,8) && Is(N(l,"Keep"),40000,7));
  StrPrint(st,"%s: full, copy onto it: the old one stays",fs);
  Say(st,!Cp("C:/Home/Big.DAT",N(l,"Keep")) && Is(N(l,"Keep"),40000,7));
  StrPrint(st,"%s: full, the others are whole",fs);
  Say(st,Is(N(l,"Photos/In.TXT"),3000,5) && Is(N(l,"Src"),70000,4) && Is(N(l,"Fill0"),1<<20,9));
}
U0 Merge(U8 l)
{//Three neighbours go, the middle one last: their room is one piece again. The folder
//grows first: in between it would settle between two of them
  I64 i;
  U8 n1[STR_LEN];
  Del(N(l,"Fill0"));
  for (i=0;i<40;i++) {
    StrPrint(n1,"%c:/T%d",l,i);
    Put(n1,1,i);
  }
  for (i=0;i<40;i++) {
    StrPrint(n1,"%c:/T%d",l,i);
    Del(n1);
  }
  Put(N(l,"G1"),300000,1);
  Put(N(l,"G2"),300000,2);
  Put(N(l,"G3"),300000,3);
  Del(N(l,"G1"));
  Del(N(l,"G3"));
  Del(N(l,"G2"));
  Say("RedSea: room next to room becomes one piece",Put(N(l,"G"),880000,4) && Is(N(l,"G"),880000,4));
  CFile *f=FOpen(N(l,"NoRoom"),"w");
  U8 *b=Pat(1024,1);
  Bool r=FALSE;
  if (f) {
    //An unbounded handle can now allocate on first write. It still
    //must never use block zero or grow beyond the volume.
    r=FBlkWrite(f,b,f->dv->size,1);
    if (FBlkWrite(f,b,0,1) && (f->de.clus<=f->dv->data_area ||
          f->de.clus>=f->dv->drv_offset+f->dv->size)) r=TRUE;
    FClose(f);
  }
  Say("RedSea: no write without room",!r);
  Free(b);
}
U0 Pieces(U8 l)
{//Two files that grow in turns, so that neither is in one piece
  CFile *f=FOpen(N(l,"P1.BIN.C"),"w"),*g=FOpen(N(l,"P2.DAT"),"w");
  U8 *a=Pat(20*4096,11),*b=Pat(20*4096,12),*r=MAlloc(20*4096);
  I64 i;
  Bool ok=FALSE;
  for (i=0;i<20;i++) {
    FBlkWrite(f,a+i*4096,i*8,8);
    FBlkWrite(g,b+i*4096,i*8,8);
  }
  FClose(f);
  FClose(g);
  if (f=FOpen(N(l,"P1.BIN.C"),"rc")) {
    ok=FBlkRead(f,r,0,160) && !MemCmp(a,r,20*4096);
    FClose(f);
  }
  Say("FAT32: a .C file in pieces is read right",ok);
  Say("FAT32: and copied right",Cp(N(l,"P1.BIN.C"),N(l,"P3.BIN.C")) && Is(N(l,"P3.BIN.C"),20*4096,11) &&
	Is(N(l,"P2.DAT"),20*4096,12));
}
U0 Moves(U8 l)
{
  DirMk(N(l,"M"));
  DirMk(N(l,"M/B"));
  Put(N(l,"M/B/In.TXT"),800,3);
  Bool r=FileMove(N(l,"M"),N(l,"M/B/M"));
  Say("FAT32: a folder doesn't go into itself",!r && Is(N(l,"M/B/In.TXT"),800,3));
  Say("FAT32: an ordinary move",FileMove(N(l,"M"),N(l,"Photos/M2")) && Is(N(l,"Photos/M2/B/In.TXT"),800,3) &&
	!FileFind(N(l,"M")));
}
U0 Main()
{
  U8 l,x=0,r=0;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE)) {
      if (FileFind(N(l,"FATMARK.TXT"))) x=l;
      if (FileFind(N(l,"REDMARK.TXT"))) r=l;
    }
  Say("both test drives found",x && r);
  if (!x || !r) return;
  Fmt(r,TRUE,FALSE,FSt_REDSEA);
  Put("C:/Home/Big.DAT",8<<20,8);
  Both(x,"FAT32");
  Shorten(x);
  Moves(x);
  Pieces(x);
  Full(x,"FAT32",8<<20);
  Both(r,"RedSea");
  Full(r,"RedSea",8<<20);
  Merge(r);
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''

CUT = COMMON + r'''
Put("C:/Home/StGo.TXT",9,1);
U8 *cb=MAlloc(40000);
MemSet(cb,'N',40000);
FileWrite("C:/Home/StA.DAT",cb,33003);
Cp("C:/Home/StNew.DAT","C:/Home/StB.DAT");
Cp("C:/Home/StNew.BIN.C","C:/Home/StC.BIN.C");
StrPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,4);
;
'''

IDE = COMMON + r'''
U0 Main()
{
  U8 l,x=0,*b=MAlloc(1024);
  Bool threw=FALSE;
  CDrv *dv;
  I64 blk=%d;
//The firmware leaves this controller off, as nothing starts from it. Then its disks from I: up.
  PCIWriteU16(0,1,1,4,PCIReadU16(0,1,1,4)|5);
  PCIWriteU16(0,1,1,0x40,0x8000);
  PCIWriteU16(0,1,1,0x42,0x8000);
  blkdev.first_hd_drv_let='I';
  MountIDEAuto;
  for (l='A';l<='S';l++)
    if (Let2Drv(l,FALSE) && l!='C' && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the IDE disk is found",x);
  if (!x) return;
  dv=Let2Drv(x);
  Say("it is an IDE disk",dv->bd->type==BDT_ATA);
  Say("saving works",Put(N(x,"Good.DAT"),50000,3) && Is(N(x,"Good.DAT"),50000,3));
  BlkRead(dv,b,blk,1);
  Say("the bad block reads",*b=='o');
  MemSet(b,'N',512);
  try
    BlkWrite(dv,b,blk,1);
  catch {
    threw=TRUE;
    Fs->catch_except=TRUE;
  }
  Say("a write that fails is heard",threw);
  MemSet(b,0,512);
  BlkRead(dv,b,blk,1);
  Say("and what is read afterwards is what is on the disk",*b=='o');
  Say("saving still works",Put(N(x,"Good2.DAT"),50000,4) && Is(N(x,"Good2.DAT"),50000,4));
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def boot_disk(image, folder, program):
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/St.HC", data=program.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/St\\";\\n");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    return raw, c


def test_disk(path, red):
    with path.open("wb") as f:
        f.truncate((RED_AT + RED_MB*2048 + 2048)*512)
    lines = f"start={FAT_AT}, size={FAT_MB*2048}, type=c\n"
    if red:
        lines += f"start={RED_AT}, size={RED_MB*2048}, type=c\n"
    subprocess.run(["sfdisk", "-q", str(path)], input=("label: dos\n" + lines).encode(), check=True)
    for at, mb, mark, on in ((FAT_AT, FAT_MB, "FATMARK.TXT", True), (RED_AT, RED_MB, "REDMARK.TXT", red)):
        if on:
            bits = ["-F", "32", "-s", "1"] if at == FAT_AT else ["-F", "12"]
            sv.run("mkfs.fat", *bits, f"--offset={at}", path, mb*1024)
            sv.run("mcopy", "-i", f"{path}@@{at*512}", "-", "::/" + mark, data=b"x")


def vm(folder, drives, seconds, answer, machine="q35"):
    """Start, wait for StOut.TXT to end, stop. Returns (text, last answer of 'info blockstats')."""
    log = (folder / "monitor.txt").open("wb")
    p = subprocess.Popen(
        ["qemu-system-x86_64", "-name", "storage-" + folder.name, "-machine", machine, "-accel", "kvm", "-smp", "2",
         "-m", "2048", "-nic", "none", "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd", *drives],
        stdin=subprocess.PIPE, stdout=log, stderr=log, cwd=folder)

    def say(t):
        p.stdin.write(t.encode() + b"\n")
        p.stdin.flush()
    text = ""
    try:
        end = time.time() + seconds
        while time.time() < end and "END\n" not in text and p.poll() is None:
            for _ in range(8):
                say("info status")  # see slot_vm.start
                time.sleep(0.25)
            text = answer()
        say(f"screendump {folder}/end.ppm")
        say("info blockstats")
        time.sleep(1.5)
        say("quit")
        p.wait(10)
    except (BrokenPipeError, subprocess.TimeoutExpired):
        pass
    finally:
        p.kill()
        p.wait()
        log.close()
    return text, (folder / "monitor.txt").read_text(errors="replace")


def sata(raw, name="d", port=0):
    return ["-drive", f"id={name},if=none,format=raw,cache=unsafe,file={raw}", "-device", f"ide-hd,drive={name},bus=ide.{port}"]


def files(image, folder, say):
    raw, c = boot_disk(image, folder, FILES)
    extra = folder / "extra.raw"
    test_disk(extra, True)
    text, _ = vm(folder, sata(raw) + sata(extra, "e", 1), 150,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")
    part = folder / "fat.raw"
    with extra.open("rb") as f:
        f.seek(FAT_AT*512)
        part.write_bytes(f.read(FAT_MB*2048*512))
    r = subprocess.run(["fsck.fat", "-n", str(part)], capture_output=True, text=True)
    (folder / "fsck.txt").write_text(r.stdout + r.stderr)
    say(r.returncode == 0, "FAT32: Linux finds nothing wrong with the drive" +
        ("" if r.returncode == 0 else ": " + " / ".join(r.stdout.splitlines()[1:6])))


def cut(image, folder, say):
    raw, c = boot_disk(image, folder, CUT)
    for name, data in (("StA.DAT", OLD), ("StB.DAT", OLD), ("StC.BIN.C", OLD), ("StNew.DAT", NEW), ("StNew.BIN.C", NEW)):
        sv.run("mcopy", "-o", "-i", c, "-", "::/Home/" + name, data=data)
    log, overlay = folder / "writes.log", folder / "top.qcow2"
    drives = pc.qemu_args(raw, overlay, log, "sata")
    # The overlay can't be read while it is in use: look for the last text in the log. Not a fixed time: on a busy
    # computer the start alone took longer than the 45 seconds that were here

    def ended():
        data = log.read_bytes() if log.exists() else b""
        at = data.find(b"END\n")
        while at >= 0 and at % 512:
            at = data.find(b"END\n", at + 1)
        return "END\n" if at >= 0 else ""
    text, _ = vm(folder, drives, 180, ended)
    entries = pc.read_log(log, raw.stat().st_size)
    disk = raw.open("r+b")
    data = log.open("rb")
    seen, bad, cuts, going = {n: set() for n in ("StA.DAT", "StB.DAT", "StC.BIN.C")}, [], 0, False
    lo = sv.C*512
    for k, e in enumerate(entries):
        if e.flags & (pc.DISCARD | pc.MARK) or not e.blocks:
            continue
        data.seek(e.offset)
        block = data.read(e.blocks*pc.BLOCK)
        disk.seek(e.sector*pc.BLOCK)
        disk.write(block)
        disk.flush()
        if not going:
            going = b"STGO" in block.upper()
            if not going:
                continue
        cuts += 1
        for name, was in seen.items():
            got = sv.run("mtype", "-i", c, "::/Home/" + name, ok=False)
            state = "old" if got == OLD else "new" if got == NEW else "bad"
            if state == "bad":
                bad.append(f"{name} after write {k}: {len(got)} bytes")
            was.add(state)
        if b"END\n" in block[:8]:
            break
    disk.close()
    data.close()
    assert lo
    say(cuts > 10, f"{cuts} places to cut the power")
    for name, was in seen.items():
        say(was == {"old", "new"}, f"{name}: {' and '.join(sorted(was))}" + "".join("\n       " + b for b in bad if b.startswith(name))[:400])


def ide(image, folder, say):
    extra = folder / "extra.raw"
    test_disk(extra, False)
    c2 = f"{extra}@@{FAT_AT*512}"
    sv.run("mcopy", "-i", c2, "-", "::/Bad.DAT", data=b"o"*512)
    where = next(i for i in range(FAT_AT, FAT_AT + FAT_MB*2048)
                 if extra.open("rb").seek(i*512) >= 0 and block_at(extra, i) == b"o"*512)
    raw, c = boot_disk(image, folder, IDE.replace("%d;", f"{where};", 1))
    cfg = folder / "errors.txt"
    cfg.write_text(f'[inject-error]\nevent = "none"\niotype = "write"\nerrno = "5"\nsector = "{where}"\n')
    graph = {"driver": "blkdebug", "node-name": "bad", "config": str(cfg),
             "image": {"driver": "raw", "file": {"driver": "file", "filename": str(extra)}}}
    drives = ["-device", "ahci,id=ah", "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}",
              "-device", "ide-hd,drive=d,bus=ah.0,bootindex=1",
              "-blockdev", json.dumps(graph), "-device", "ide-hd,drive=bad,bus=ide.0,unit=0"]
    text, monitor = vm(folder, drives, 90,
                       lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"), "pc")
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")
    # The counters of the drive without a name: ours is the only -blockdev
    lines, n = monitor.splitlines(), -1
    for i, line in enumerate(lines):
        if line.startswith(": idle_time"):
            n = max([n] + [int(x.split()[1]) for x in lines[i:i+6] if x.startswith("Flush:")])
    say(n > 0, f"the disk was told to empty its cache {n} times")


def block_at(path, n):
    with path.open("rb") as f:
        f.seek(n*512)
        return f.read(512)


DAMAGED = COMMON + r'''
U0 BadRead(U8 *path)
{
  CDrv *dv=Fs->cur_dv;
  U8 *before=StrNew(Fs->cur_dir),*b=NULL;
  Bool rejected=FALSE;
  try
    b=FileRead(path);
  catch {
    Fs->catch_except=TRUE;
    rejected=TRUE;
  }
  Say(path,rejected && !b && Fs->cur_dv==dv && !StrCmp(before,Fs->cur_dir));
  Free(before);
  Free(b);
}

U0 CheckSelfLink(U8 *path)
{
  CDirEntry *tree=FilesFind(path,FUF_RECURSE),*de=tree;
  while (de && StrICmp(de->name,"SELF")) de=de->next;
  if (de && !de->sub) Say(path,TRUE);
  else Say(path,FALSE);
  DirTreeDel(tree);
}

U0 Main()
{
  U8 l,x=0,r=0,y=0;
  CDrv *a,*b;
  Bool one,two,held;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE)) {
      if (FileFind(N(l,"FATMARK.TXT"))) x=l;
      if (FileFind(N(l,"REDMARK.TXT"))) r=l;
      if (FileFind(N(l,"ROMARK.TXT"))) y=l;
    }
  Say("three partitions found",x && r && y);
  if (!x || !r || !y) return;
  a=Let2Drv(x);
  b=Let2Drv(r);
  one=DrvLock(a);
  two=DrvLock(b);
  if (two) DrvUnlock(b);
  held=!BlkDevLock(a->bd);
  if (!held) BlkDevUnlock(a->bd);
  if (one) DrvUnlock(a);
  Say("controller stays locked",one && two && held);
  held=BlkDevLock(a->bd);
  if (held) BlkDevUnlock(a->bd);
  Say("last drive releases controller",held);
  BadRead(N(x,"NONE.BIN"));
  BadRead(N(x,"LOOP.BIN"));
  BadRead(N(x,"RING/ABSENT"));
  CheckSelfLink(N(x,"TREE/*"));
  Say("write with bad FSInfo",Put(N(x,"WRITE.BIN"),800,3));
  Say("read active FAT",Is(N(y,"ACTIVE.BIN"),800,5));
  Say("non-mirrored FAT read only",!DrvIsWritable(y));
  Say("read-only write refused",!Put(N(y,"WRITE.BIN"),800,4));
  CheckSelfLink(N(r,"TREE/*"));
  Say("last slot visible",FileFind(N(r,"TREE/LAST")));
  Say("no end mark",!FileFind(N(r,"TREE/ABSENT")) && !Del(N(r,"TREE/ABSENT")));
  BadRead(N(r,"ZERO/ABSENT"));
  BadRead(N(r,"ODD/ABSENT"));
  BadRead(N(r,"PAST/ABSENT"));
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("unexpected exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def damage(path):
    test_disk(path, True)
    ro = RED_AT + (RED_MB+1)*2048
    boot = block_at(path, FAT_AT)
    fat = FAT_AT + int.from_bytes(boot[14:16], "little")
    span = int.from_bytes(boot[36:40], "little")
    root = fat + 2*span
    info = FAT_AT + int.from_bytes(boot[48:50], "little")
    assert boot[13] == 1 and boot[16] == 2 and int.from_bytes(boot[44:48], "little") == 2

    def write(at, data, offset=0):
        f.seek(at*512 + offset)
        f.write(data)

    def entry(name, cluster, size=0, attr=16):
        return struct.pack("<11sB12xHHI", name.ljust(11), attr, 0x5821, cluster, size)

    def red(name, cluster, size=512, attr=0x810):
        return struct.pack("<H38sqqq", attr, name, cluster, size, 0)

    with path.open("r+b") as f:
        # Third partition is a clean FAT copy with only its second table active.
        write(0, b"\x88", 446+16+4)
        write(0, struct.pack("<4xB3xII", 12, ro, FAT_MB*2048), 446+32)
        f.seek(FAT_AT*512)
        write(ro, f.read(FAT_MB*2048*512))
        write(ro, b"\x81\0", 40)
        write(ro+root-FAT_AT, b"ROMARK  TXT")
        # Only the active table links the two blocks of ACTIVE.BIN.
        write(ro+root-FAT_AT, entry(b"ACTIVE  BIN", 20, 800, 32), 32)
        write(ro+fat+span-FAT_AT, struct.pack("<II", 21, 0x0fffffff), 20*4)
        write(ro+root+18-FAT_AT, bytes(65+(i//7+i//512*3+5)%26 for i in range(800)))
        write(info, b"BAD!", 484)
        # Preserve mtools' marker and use free clusters far beyond it.
        slots = block_at(path, root)
        pos = next(i for i in range(0, 512, 32) if not slots[i])
        write(root, entry(b"NONE    BIN", 0, 16, 32) + entry(b"LOOP    BIN", 20, 2048, 32)
              + entry(b"TREE", 22) + entry(b"RING", 23), pos)
        for table in (fat, fat+span):
            write(table, struct.pack("<4I", 21, 20, 0x0fffffff, 23), 20*4)
        write(root+20, entry(b"SELF", 22))
        write(root+21, (b"\xe5" + bytes(31))*16)

        # RedSea stores absolute block numbers. One root and four single-block folders.
        top = RED_AT+4
        write(RED_AT, struct.pack("<3xB4x5q462xH", 0x88, RED_AT, RED_MB*2048, top, 3, 1, 0xaa55))
        write(RED_AT+1, b"\x3f" + bytes(1535))
        write(top, red(b".", top) + red(b"..", top, 0) + red(b"REDMARK.TXT", 0, 0, 0x800)
              + b"".join(red(n, top+i) for i, n in enumerate((b"TREE", b"ZERO", b"ODD", b"PAST"), 1))
              + bytes(64))
        write(top+1, red(b"TREE", top+1) + red(b"..", top, 0) + red(b"SELF", top+1)
              + red(b"X", 0, 0, 0x100)*4 + red(b"LAST", 0, 0, 0x800))
        for i, size in enumerate((0, 513, RED_MB*2048*512), 2):
            write(top+i, red(b".", top+i, size) + bytes(448))
    return info, ro


def damaged(image, folder, say):
    work = ROOT / "build/vm"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="storage-", dir=work) as tmp:
        raw, _ = boot_disk(image, Path(tmp), DAMAGED)
        shutil.move(Path(tmp) / "vars.fd", folder / "vars.fd")
        extra = Path(tmp) / "extra.raw"
        info, ro = damage(extra)
        before = block_at(extra, info)
        drives = []
        for port, base in enumerate((raw, extra)):
            overlay = Path(tmp) / f"{port}.qcow2"
            sv.run("qemu-img", "create", "-f", "qcow2", "-F", "raw", "-b", base, overlay)
            args = sata(overlay, "de"[port], port)
            args[1] = args[1].replace("format=raw", "format=qcow2")
            drives.extend(args)

        def snapshot(port):
            out = Path(tmp) / "view.raw"
            sv.run("qemu-img", "convert", "-U", "-O", "raw", Path(tmp) / f"{port}.qcow2", out)
            return out

        def answer():
            return sv.run("mtype", "-i", f"{snapshot(0)}@@{sv.C*512}",
                          "::/Home/StOut.TXT", ok=False).decode("latin-1")

        text, _ = vm(folder, drives, 48, answer)
        for line in text.splitlines():
            if line != "END":
                say(line.startswith("ok"), line[5:])
        say("END\n" in text, "the program came to its end")
        view = snapshot(1)
        say(block_at(view, info) == before, "invalid FSInfo untouched")
        with extra.open("rb") as a, view.open("rb") as b:
            a.seek(ro*512)
            b.seek(ro*512)
            say(a.read() == b.read(), "non-mirrored partition unchanged")


THIRD = COMMON + r'''
U0 ThirdFiles(U8 l)
{
  U8 *old=N(l,"OLD.BIN"),*newname=N(l,"NEW.BIN"),*buf=MAlloc(512);
  CFile *f;
  Bool ok;
  Say("rename",FileMove(old,newname) && !FileFind(old) && FileFind(newname));
  MemSet(buf,'W',512);
  f=FOpen(N(l,"GAP.BIN"),"w+");
  ok=f && FBlkWrite(f,buf,5);
  if (f) FClose(f);
  Say("extend past partial sector",ok);
  f=FOpen(N(l,"PRE.BIN"),"w",6);
  ok=f && FBlkWrite(f,buf,5);
  if (f) FClose(f);
  Say("skip preallocated blocks",ok);
  Free(buf);
}
U0 ThirdMain()
{
  CDrv *dv,*red=NULL;
  CHashExport *h;
  Bool (*settype)(U8 l,I64 type);
  U8 l,x=0,r=0;
  I64 c,a,b;
  Bool rejected=FALSE;
  PCIWriteU16(0,1,1,4,PCIReadU16(0,1,1,4)|5);
  PCIWriteU16(0,1,1,0x40,0x8000);
  PCIWriteU16(0,1,1,0x42,0x8000);
  blkdev.first_hd_drv_let='I';
  MountIDEAuto;
  for (l='I';l<='L';l++)
    if ((dv=Let2Drv(l,FALSE)) && dv->bd->type==BDT_ATA) {
      if (dv->drv_offset==@FAT@ && dv->fs_type==FSt_FAT32) x=l;
      if (dv->drv_offset==@BAD@ && dv->fs_type==FSt_UNKNOWN) rejected=TRUE;
      if (dv->drv_offset==@RED@ && dv->fs_type==FSt_REDSEA) {
        r=l;
        red=dv;
      }
    }
  Say("invalid RedSea bitmap refused",rejected);
  Say("primary and logical drives survived EBR cycle",x && r);
  if (!x || !r) return;
//The logical volume is one block shorter than its partition. No MBR
//entry matches, so the format walker must also stop at the cycle.
  h=HashFind("DrvTypeSet",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (h) {
    settype=h->val;
    Say("format walk terminated",!(*settype)(r,FSt_REDSEA));
  } else Say("format walker available",FALSE);
  ThirdFiles(x);
  ThirdFiles(r);
  Say("delete first side",Del(N(x,"A.BIN"))==1 && FileFind(N(x,"B.BIN")));
  Say("delete second side",Del(N(x,"D.BIN"))==1 && FileFind(N(x,"C.BIN")));
//A bogus extent just beyond the end must never enter the free list.
  RedSeaFreeClus(red,red->drv_offset+red->size,1);
  c=ClusAlloc(red,0,1,TRUE);
  RedSeaFreeClus(red,c,1);
  RedSeaFreeClus(red,c,1);
  a=ClusAlloc(red,0,1,TRUE);
  b=ClusAlloc(red,0,1,TRUE);
  Say("free counted once",a!=b && a>red->data_area && b>red->data_area &&
      a<red->drv_offset+red->size && b<red->drv_offset+red->size);
  RedSeaFreeClus(red,a,1);
  RedSeaFreeClus(red,b,1);
}
try
  ThirdMain;
catch {
  Fs->catch_except=TRUE;
  Say("unexpected exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''

BAD_AT = RED_AT + RED_MB*2048


def third_disk(path):
    test_disk(path, False)
    fat = f"{path}@@{FAT_AT*512}"
    for name, data in (("OLD", b"O"*512), ("GAP", b"prefix"), ("A", b"A"*512), ("C", b"C"*512)):
        sv.run("mcopy", "-i", fat, "-", f"::/{name}.BIN", data=data)
    boot = block_at(path, FAT_AT)
    table = FAT_AT + int.from_bytes(boot[14:16], "little")
    root = table + 2*int.from_bytes(boot[36:40], "little")
    slots = bytearray(block_at(path, root))
    ebr = RED_AT-1024
    top = RED_AT+4

    def write(at, data):
        f.seek(at*512)
        f.write(data)

    def part(kind, start, size):
        return struct.pack("<4xB3xII", kind, start, size)

    def red(name, cluster, size=512, attr=0x800):
        return struct.pack("<H38sqqq", attr, name, cluster, size, 0)

    with path.open("r+b") as f:
        f.truncate((BAD_AT+8192)*512)
        # Two interrupted moves. Exercise deletion from both sides independently.
        for index, letter in enumerate((b"A", b"C")):
            i = slots.index(letter + b"       BIN")
            j = (6+index)*32
            assert not slots[j] and not i % 32
            slots[j:j+32] = slots[i:i+32]
            slots[j] += 1
            for here, peer in ((i, j), (j, i)):
                struct.pack_into("<BI", slots, here+13, 0xe0+peer//32, root-FAT_AT)
        slots[5*32] = 0xe5
        write(root, slots)
        gap = struct.unpack_from("<H", slots, slots.index(b"GAP     BIN")+26)[0]
        write(root+gap-2, b"prefix" + b"!"*506)
        assert struct.unpack_from("<H", slots, 4*32+26)[0] == 7
        write(root+6, b"!"*(512*128))
        mbr = bytearray(block_at(path, 0))
        mbr[462:494] = part(0x88, BAD_AT, 8192) + part(15, ebr, BAD_AT-ebr)
        write(0, mbr)
        # The chain goes back on the disk (that is allowed) and only then points to itself.
        write(ebr, bytes(446) + part(5, 2, 10) + bytes(48) + b"\x55\xaa")
        write(ebr+2, bytes(446) + part(5, 1, 10) + bytes(48) + b"\x55\xaa")
        write(ebr+1, bytes(446) + part(0x88, RED_AT-ebr-1, RED_MB*2048)
              + part(5, 1, 10) + bytes(32) + b"\x55\xaa")
        write(BAD_AT, struct.pack("<3xB4x5q462xH", 0x88, BAD_AT, 8192, BAD_AT+2, 1, 1, 0xaa55))
        write(BAD_AT+1, b"\x03" + bytes(511))
        write(BAD_AT+2, red(b".", BAD_AT+2, 512, 0x810) + red(b"..", BAD_AT+2, 0, 0x810) + bytes(384))
        write(RED_AT, struct.pack("<3xB4x5q462xH", 0x88, RED_AT, RED_MB*2048-1, top, 3, 1, 0xaa55))
        write(RED_AT+1, b"\x0f" + bytes(1535))
        write(top, red(b".", top, 512, 0x810) + red(b"..", top, 0, 0x810)
              + red(b"OLD.BIN", top+1) + red(b"GAP.BIN", top+2, 6) + bytes(256))
        write(top+1, b"O"*512 + b"prefix" + b"!"*(512*128-6))
        write(BAD_AT-1, b"!"*512)
    return root, table, top


def third_check(path, log, layout, say):
    root, table, top = layout
    fat = f"{path}@@{FAT_AT*512}"

    def red_files():
        data = block_at(path, top)
        result = {}
        for attr, name, at, size, _ in struct.iter_unpack("<H38sqqq", data):
            if name[0] and not attr & 0x110:
                assert top < at < BAD_AT and 0 <= size <= 3072
                result[name.rstrip(b"\0").decode()] = b"".join(
                    block_at(path, at+i) for i in range((size+511)//512))[:size]
        return result

    def read(name):
        return sv.run("mtype", "-i", fat, "::/" + name, ok=False)

    # Replay each metadata write, including the interval with both FAT names.
    cuts = {root: 0, top: 0}
    paired = False
    with path.open("r+b") as disk, log.open("rb") as data:
        for entry in pc.read_log(log, path.stat().st_size):
            if entry.write:
                data.seek(entry.offset)
                disk.seek(entry.sector*512)
                disk.write(data.read(entry.blocks*512))
                disk.flush()
                for at in cuts:
                    if entry.sector <= at < entry.sector+entry.blocks:
                        cuts[at] += 1
                        get = read if at == root else red_files().get
                        names = get("OLD.BIN"), get("NEW.BIN")
                        assert b"O"*512 in names, (at, cuts[at])
                        if at == root and all(names):
                            slots = block_at(path, root)
                            i, j = (slots.index(n + b"     BIN") for n in (b"OLD", b"NEW"))
                            for here, peer in ((i, j), (j, i)):
                                assert struct.unpack_from("<BI", slots, here+13) == (0xe0+peer//32, root-FAT_AT)
                            paired = True
    say(paired, "both FAT names carried matching move records")
    say(all(cuts.values()), f"rename survived {sum(cuts.values())} directory writes")
    for label, get in (("FAT", read), ("RedSea", red_files().get)):
        say(not get("OLD.BIN") and get("NEW.BIN") == b"O"*512, label + " renamed bytes")
        for name, prefix in (("GAP.BIN", b"prefix"), ("PRE.BIN", b"")):
            say(get(name) == prefix.ljust(5*512, b"\0") + b"W"*512, label + " " + name)
    slots = block_at(path, root)
    for name, value in (("B.BIN", b"A"), ("C.BIN", b"C")):
        pos = slots.index(name[0].encode() + b"       BIN")
        c = struct.unpack_from("<H", slots, pos+26)[0]
        link = struct.unpack_from("<I", block_at(path, table), c*4)[0]
        say(link >= 0xffffff8 and read(name) == value*512, name + " still allocated")
    say(block_at(path, BAD_AT-1) == b"!"*512, "block after volume unchanged")


def third(image, folder, say):
    work = ROOT / "build/vm"
    work.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="storage-third-", dir=work) as tmp:
        base = Path(tmp)
        program = THIRD.replace("@FAT@", str(FAT_AT)).replace("@RED@", str(RED_AT)).replace("@BAD@", str(BAD_AT))
        raw, _ = boot_disk(image, base, program)
        shutil.move(base / "vars.fd", folder / "vars.fd")
        extra, log = base / "extra.raw", base / "writes.log"
        layout = third_disk(extra)
        overlay = base / "boot.qcow2"
        sv.run("qemu-img", "create", "-f", "qcow2", "-F", "raw", "-b", raw, overlay)
        drives = ["-device", "ahci,id=ah", "-drive", f"id=d,if=none,format=qcow2,cache=unsafe,file={overlay}",
                  "-device", "ide-hd,drive=d,bus=ah.0,bootindex=1"]
        drives += pc.qemu_args(extra, base / "extra.qcow2", log, "sata")

        def answer():
            view = base / "boot.raw"
            sv.run("qemu-img", "convert", "-U", "-O", "raw", overlay, view)
            return sv.run("mtype", "-i", f"{view}@@{sv.C*512}", "::/Home/StOut.TXT", ok=False).decode("latin-1")

        text, _ = vm(folder, drives, 45, answer, "pc")
        for line in text.splitlines():
            if line != "END":
                say(line.startswith("ok"), line[5:])
        say("END\n" in text, "the program came to its end")
        third_check(extra, log, layout, say)


NAMES = COMMON + r'''
U0 Main()
{
  U8 l,x=0,a[STR_LEN],b[STR_LEN];
  CDirEntry *head,*p;
  Bool gone=TRUE;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the stick is found",x);
  if (!x) return;
  FileWrite("C:/Home/StGo.TXT","x",1);
  head=FilesFind(N(x,"*"),FUF_RECURSE);
  for (p=head;p;p=p->next) CatPrint(so,"     list %s\n",p->full_name);
  DirTreeDel(head);
  StrPrint(a,"%c:/Year/%cr.TXT",x,0xE5);
  StrPrint(b,"%c:/Year2/%cr.TXT",x,0xE5);
  Say("saving under a name that begins with byte E5",Put(a,650,5));
  Say("and it is there",Is(a,650,5));
  Put(N(x,"Year/Plain.TXT"),650,5);
  Move(N(x,"Year/Plain.TXT"),b);
  Say("moving to such a name keeps the file",Is(N(x,"Year/Plain.TXT"),650,5) || Is(b,650,5));
  Say("a file whose name is all ASCII",Is(N(x,"Two/Auk.TXT"),700,1));
  Say("deleted by its name",Del(N(x,"Two/Auk.TXT"))==1);
  Say("37 letters: the file is right",Is(N(x,"Two/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.TXT"),710,6));
  Say("deleted by its name",Del(N(x,"Two/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA.TXT"))==1);
  Say("a name of 214 letters is deleted by its short one",Del(N(x,"Wide/LLLLLL~1.TXT"))==1);
  Say("CopyTree takes a folder along whose name begins with a dot",CopyTree(N(x,"Dots"),N(x,"Dots2"))==1 &&
	Is(N(x,"Dots2/.dot/In.TXT"),920,9));
  DelTree(N(x,"Dots"));
  Say("and DelTree deletes it",!FileFind(N(x,"Dots")));
  DelTree(N(x,"Trap"));
  Say("a folder with one called /Keep in it is deleted",!FileFind(N(x,"Trap")));
  Say("the real Keep isn't",Is(N(x,"Keep/In.TXT"),900,3));
  Say("C:/Home has the test's own file",FileFind("C:/Home/StGo.TXT"));
  Say("a folder goes into the Recycle Bin",!BinThrow(N(x,"Trip")));
  BinRepair(x);
  head=BinRead(x);
  for (p=head;p;p=p->next) if (!BinDel(p)) gone=FALSE;
  Say("and is deleted there for good",gone && head);
  BinFree(head);
  Say("a file in the top folder is still there",Is(N(x,"Root.TXT"),800,2));
  Say("a file in another folder too",Is(N(x,"Keep/In.TXT"),900,3));
  Say("and one in the folder beside the deleted one",Is(N(x,"Side/In.TXT"),910,7));
  Say("nothing of C:/Home is gone",FileFind("C:/Home/StGo.TXT"));
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


USB = COMMON + r'''
U0 Main()
{
  U8 l,x=0,*b=MAlloc(40000);
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the USB disk is found",x);
  if (!x) return;
  MemSet(b,'N',40000);
  FileWrite(N(x,"StGo.TXT"),"STGO",4);
  FileWrite(N(x,"StA.DAT"),b,33003);
  Say("copied",Cp("C:/Home/StNew.DAT",N(x,"StB.DAT")));
  FileWrite(N(x,"StEnd.TXT"),"END",3);
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def usb(image, folder, say):
    extra, log = folder / "extra.raw", folder / "writes.log"
    test_disk(extra, False)
    for name in ("StA.DAT", "StB.DAT"):
        sv.run("mcopy", "-i", f"{extra}@@{FAT_AT*512}", "-", "::/" + name, data=OLD)
    raw, c = boot_disk(image, folder, USB)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/StNew.DAT", data=NEW)
    drives = sata(raw) + pc.qemu_args(extra, folder / "top.qcow2", log, "usb")
    text, _ = vm(folder, drives, 90,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")
    entries = pc.read_log(log, extra.stat().st_size)
    say(any(e.flags & pc.FLUSH for e in entries),
        f"{sum(e.flags & pc.FLUSH for e in entries)} flushes after {sum(bool(e.write) for e in entries)} writes")
    bad, cuts, view = [], 0, folder / "cut.raw"
    for n in range(1, len(entries) + 1):
        for seed in range(3):
            view.unlink(missing_ok=True)
            pc.make(extra, log, entries, pc.Cut(n), view, seed)
            cuts += 1
            for name in ("StA.DAT", "StB.DAT"):
                got = sv.run("mtype", "-i", f"{view}@@{FAT_AT*512}", "::/" + name, ok=False)
                if got not in (OLD, NEW):
                    bad.append(f"{name} after write {n}, {len(got)} bytes")
    view.unlink(missing_ok=True)
    say(not bad, f"{cuts} power cuts, {len(bad)} times a file was neither the old nor the new one" +
        (": " + "; ".join(bad[:3]) if bad else ""))


LOST = COMMON + r'''
Bool (*lost_real)(U8 *buf,I64 blk,I64 cnt,Bool wr);
Bool LostXfer(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  if (wr) return TRUE;
  return (*lost_real)(buf,blk,cnt,wr);
}
CBlkDev *lost_bd=Let2Drv(':')->bd;
U8 *lost_old;
Bool lost_ok=FALSE;
Say("the check of a new system says yes to a good disk",SlotDiskOk);
Sleep(2100);	//The text has the time in it: it must differ from the one already there
lost_real=lost_old=lost_bd->RAM_dsk;
lost_bd->RAM_dsk=&LostXfer;
try lost_ok=SlotDiskOk; catch Fs->catch_except=TRUE;
lost_bd->RAM_dsk=lost_old;
DskCacheInvalidate(Let2Drv(':'));
Say("and no to one that writes nothing",!lost_ok);
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def lost(image, folder, say):
    raw, c = boot_disk(image, folder, LOST)
    text, _ = vm(folder, sata(raw), 90,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")


FLUSHES = COMMON + r'''
U0 Main()
{
  U8 l,x=0;
  Bool a,b;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the stick is found",x);
  if (!x) return;
  a=Put(N(x,"One.TXT"),30000,1);
  b=Put(N(x,"Two.TXT"),30000,2);
  CatPrint(so,"said %d %d\n",a,b);
  CHashExport *e=HashFind("DiskSync",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  Bool (*sync)(CBlkDev *bd,Bool eject);
  sync=e->val;
  CatPrint(so,"eject %d\n",(*sync)(Let2Drv(x)->bd,TRUE));	//What the tray asks before "you can take it out"
}
try Main; catch Fs->catch_except=TRUE;
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


# Answer to the flush: (saving works, how many times it may be asked for two files; None: after every write)
FLUSH_ANSWERS = {"no": (True, 1), "nosense": (True, None), "no-desc": (True, 1), "attention": (True, None),
                 "aborted-once": (True, None), "hang": (True, 2), "slow": (True, None), "error": (False, None), "error-desc": (False, None),
                 "hardware": (False, None), "busy": (True, None), "busy-desc": (True, None), "aborted": (True, None),
                 "short": (True, None), "dead": (False, None),
                 "late-hang": ("one", None), "late-nosense": ("one", None),
                 "late-attention": ("one", None), "late-aborted": ("one", None)}     # It knew the command: only the first file is safe
SECOND = ("nosense", "hang", "late-hang", "late-nosense", "late-attention", "late-aborted", "slow")


def flush2(image, folder, say):
    flush(image, folder, say, SECOND)


def flush(image, folder, say, kinds=[k for k in FLUSH_ANSWERS if k not in SECOND]):
    for kind in kinds:
        works, most = FLUSH_ANSWERS[kind]
        for old in folder.iterdir():
            old.unlink()
        extra, log, sock, after = (folder / n for n in ("extra.raw", "stick.log", "s", "after.raw"))
        test_disk(extra, False)
        raw, c = boot_disk(image, folder, FLUSHES)
        stick = []

        def answer():
            if not stick and sock.exists():  # On a busy computer QEMU takes its time to open it
                stick.append(subprocess.Popen(
                    [sys.executable, "-B", Path(__file__).with_name("usb_fault_stick.py"), sock.name, extra.name,
                     "--flush", kind, "--log", log.name, "--dump", after.name], cwd=folder, stderr=subprocess.DEVNULL))
            return sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1")
        # A socket's name may have 107 letters at most, so QEMU gets a short one, in its own folder. Not by os.chdir:
        # flush and flush2 run side by side, and that is for both
        began = time.time()
        try:
            text, _ = vm(folder, sata(raw) + ["-device", "qemu-xhci,id=u", "-chardev", f"socket,id=r,path={sock.name},server=on,wait=off",
                                              "-device", "usb-redir,chardev=r,bus=u.0"], 120, answer)
        finally:
            for p in stick:
                p.terminate()
                p.wait(20)
        asked = log.read_text().count("SYNCHRONIZE CACHE")
        ended = "END\n" in text and "ok   the stick is found" in text
        right = all(sv.run("mtype", "-i", f"{after}@@{FAT_AT*512}", "::/" + name, ok=False) == pat(30000, seed)
                    for name, seed in (("One.TXT", 1), ("Two.TXT", 2)))
        if works == "one":
            right = sv.run("mtype", "-i", f"{after}@@{FAT_AT*512}", "::/One.TXT", ok=False) == pat(30000, 1)
        good = ended and asked and ("said 1 0" in text and right and "eject 0" in text if works == "one" else "said 1 1" in text and right and (asked <= most if most else asked > 4) and "eject 1" in text
                               if works else "said 0 0" in text and "eject 0" in text)
        say(good, f"flush {kind}: saving should {'work once' if works == 'one' else 'work' if works else 'fail'}; {' '.join(text.split()[-6:-1])!r}, "
            f"files right: {right}, asked {asked} times, {time.time() - began:.0f} s")


REFUSED = COMMON + r'''
Bool (*rf_real)(U8 *buf,I64 blk,I64 cnt,Bool wr);
I64 rf_asked=0,rf_no=0,rf_skip=0;
Bool RfXfer(U8 *buf,I64 blk,I64 cnt,Bool wr)
{//The disk takes each write. Ordered to put them down for good, it says yes rf_skip times, no rf_no times, then yes
  if (wr==TRUE) {
    rf_asked++;
    if (rf_skip)
      rf_skip--;
    else if (rf_no) {
      rf_no--;
      if (cnt>0) (*rf_real)(buf,blk,cnt,2);
      return FALSE;
    }
  }
  return (*rf_real)(buf,blk,cnt,wr);
}
Bool RfClose(CFile *f)
{
  Bool ok=TRUE;
  try FClose(f);
  catch {
    ok=FALSE;
    Fs->catch_except=TRUE;
  }
  return ok;
}
I64 RfAll()
{//-1: there is no such function
  CHashExport *e=HashFind("DrvsFlushAll",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  I64 (*all)(F64 secs);
  if (!e) return -1;
  all=e->val;
  return (*all)(3.0);
}
U0 RfAgain(CDrv *dv)
{//As if it was mounted again
  rf_no=rf_skip=0;
  LBtr(&dv->fs_type,FStf_DISABLE);
  dv->bd->flags&=~0x1000;
}
I64 rf_held=0;
U0 RfHold(CDrv *dv)
{//Works with the drive for a second. Then the disk is pulled out
  CBlkDev *bd=dv->bd;
  DrvLock(dv);
  rf_held=1;
  Sleep(1000);
  DrvDel(dv);
  BlkDevUnlock(bd);
}
I64 rf_kind=0,rf_scsi=0;
U8 rf_sense[18];
Bool RfScsi(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{//A SCSI disk without partitions. rf_kind: 0 no answer to a flush, 1 "was reset", 2 "I don't know that", 3 that in the other format
  CMemberLst *m;
  no_warn cdb_len,wr;
  if (buf) MemSet(buf,0,len);
  if (cdb[0]==0x25) {
    buf[2]=1;
    buf[6]=2;
  }
  if (cdb[0]!=0x35) return TRUE;
  rf_scsi++;
  if (m=MemberFind("sense",HashFind("CScsiDisk",Fs->hash_table,HTT_CLASS)))	//Not in systems before 1 January 2027
    *(d(U8 *)+m->offset)(U8 **)=rf_sense;
  MemSet(rf_sense,0,18);
  rf_sense[0]=0x70;
  if (rf_kind==1) {
    rf_sense[2]=6;
    rf_sense[12]=0x29;
  } else if (rf_kind==2) {
    rf_sense[2]=5;
    rf_sense[12]=0x20;
  } else if (rf_kind==3) {
    rf_sense[0]=0x72;
    rf_sense[1]=5;
    rf_sense[2]=0x20;
  }
  return FALSE;
}
U0 Main()
{
  U8 l,x=0,y=0,*b=Pat(4096,3);
  I64 i;
  CDrv *dv,*dy;
  CFile *f1,*f2;
  Bool a,c;
  Bool (*sync)(CBlkDev *bd,Bool eject);
  CHashExport *e=HashFind("DiskSync",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  sync=e->val;
  for (i=0;i<4;i++) {
    rf_kind=i;
    rf_scsi=0;
    ScsiDiskAdd(&RfScsi,0,i,0,"test");
    CatPrint(so,"SCSI kind %d: asked %d times, no_sync %d\n",i,rf_scsi,scsi_disk[scsi_cnt-1].no_sync);
    Say("a SCSI disk that only says \"I don't know that\" isn't asked again",rf_scsi && scsi_disk[scsi_cnt-1].no_sync==(i>=2));
  }
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) {
      if (!x) x=l;
      else y=l;
    }
  Say("both disks are found",x && y);
  if (!x || !y) return;
  dv=Let2Drv(x);
  dy=Let2Drv(y);
  rf_real=dv->bd->RAM_dsk;
  dv->bd->RAM_dsk=&RfXfer;
  Say("a file is saved",Put(N(x,"Del.TXT"),9000,1));
  Del(N(x,"Del.TXT"));
  Say("after it is deleted, something waits",ToBool(dv->bd->flags&BDF_UNFLUSHED));
  rf_asked=0;
  i=RfAll;
  CatPrint(so,"all drives: %d, asked %d\n",i,rf_asked);
  Say("the flush of all drives puts it down",!i && rf_asked==1 && !ToBool(dv->bd->flags&BDF_UNFLUSHED));
  Say("a second time there is nothing to do",!RfAll && rf_asked==1);
  f1=FOpen(N(x,"F1.DAT"),"ws",8);
  f2=FOpen(N(x,"F2.DAT"),"ws",8);
  FBlkWrite(f1,b,0,8);
  FBlkWrite(f2,b,0,8);
  rf_no=1;
  a=RfClose(f1);
  Say("the disk says no: the first file isn't saved",!a);
  a=RfClose(f2);
  Say("nor the second: its bytes waited in the same disk",!a);
  Say("nor is there a name for either",!FileFind(N(x,"F1.DAT")) && !FileFind(N(x,"F2.DAT")));
  Say("the flush of all drives tells it",RfAll>0);
  Say("files on it can still be read",FileFind(N(x,"FATMARK.TXT")));
  Say("the other disks go on",Put("C:/Home/After.TXT",5000,2) && Is("C:/Home/After.TXT",5000,2));
  RfAgain(dv);	//Now the second flush fails, that of the folder's sector
  RfAll;
  rf_asked=0;
  rf_skip=rf_no=1;
  a=Put(N(x,"F3.DAT"),3000,1);
  CatPrint(so,"saving asked %d times\n",rf_asked);
  Say("the folder isn't put down: the file isn't saved",!a && !rf_no);
  Say("the flush of all drives tells that too",RfAll>0);
  Say("programs see that the disk can't be written",!DrvIsWritable(x));
  Say("the tray doesn't call it safe",!DiskOffline(x));
  LBtr(&dv->fs_type,FStf_DISABLE);
  Say("nothing more is written to it",!Put(N(x,"F4.DAT"),3000,2));
  LBts(&dv->fs_type,FStf_DISABLE);	//A partition table is only written when nothing is mounted
  dv->bd->RAM_dsk=rf_real;
  BlkDevLock(dv->bd);
  dv->bd->flags&=~0x1000;
  dv->fat_blk_dirty=0;	//What the save above couldn't write
  a=DiskTableReady(dv->bd);
  dv->bd->flags|=0x1000;
  Say("nor is a partition table, which would work without the mark",!DiskTableReady(dv->bd) && a);
  BlkDevUnlock(dv->bd);
  dv->bd->RAM_dsk=&RfXfer;
  RfAgain(dv);
  Put(N(x,"Del.TXT"),9000,1);
  Del(N(x,"Del.TXT"));
  rf_no=1;
  a=(*sync)(dv->bd,FALSE);
  c=(*sync)(dv->bd,FALSE);
  Say("the tray's own flush fails, and a later one that works doesn't hide it",!a && !rf_no && !c && !Put(N(x,"F5.DAT"),3000,2));
  RfAgain(dv);
  RfAll;
  dy->bd->flags|=0x1000;
  i=RfAll;
  CatPrint(so,"all drives: %d\n",i);
  Say("one disk with two drives counts once",i==1);
  RfAgain(dy);
  Put(N(y,"Del.TXT"),9000,1);
  Spawn(&RfHold,dv,"Hold");
  while (!rf_held) Sleep(1);
  Del(N(y,"Del.TXT"));
  a=ToBool(dy->bd->flags&BDF_UNFLUSHED);
  i=-9;
  try i=RfAll;
  catch Fs->catch_except=TRUE;
  CatPrint(so,"all drives: %d, something waited on the next disk %d, still waits %d\n",i,a,ToBool(dy->bd->flags&BDF_UNFLUSHED));
  Say("one is pulled out while it waits: that counts, and the next disk gets its flush",i==1 && !ToBool(dy->bd->flags&BDF_UNFLUSHED));
}
try Main;
catch {
  CatPrint(so,"FAIL exception %c\n",Fs->except_ch);
  Fs->catch_except=TRUE;
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def refused(image, folder, say):
    raw, c = boot_disk(image, folder, REFUSED)
    extra, second = folder / "extra.raw", folder / "second.raw"
    test_disk(extra, False)
    test_disk(second, True)
    text, _ = vm(folder, sata(raw) + sata(extra, "e", 1) + sata(second, "f", 2), 120,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            if line[:5] in ("ok   ", "FAIL "):
                say(line.startswith("ok"), line[5:])
            else:
                print("     " + line)
    say("END\n" in text, "the program came to its end" + ("" if "END\n" in text else f": {text[-300:]!r}"))


BIG = COMMON + r'''
Bool BgClose(CFile *f)
{
  Bool ok=TRUE;
  try FClose(f);
  catch {
    ok=FALSE;
    Fs->catch_except=TRUE;
  }
  return ok;
}
U0 Main()
{
  U8 l,x=0,b[512];
  CFile *f;
  CDirEntry de;
  Bool a;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the disk is found",x);
  if (!x) return;
  MemSet(b,'Z',512);
  f=FOpen(N(x,"Big.DAT"),"w+");
  a=FBlkWrite(f,b,0x7FFFFF,1);
  Say("the last sector of the largest file is written",BgClose(f) && a);
  f=FOpen(N(x,"Big.DAT"),"w+");
  f->de.size=0x100000000;
  f->flags|=FF_NEEDS_WRITE;
  Say("one byte more is refused",!BgClose(f));
  a=FileFind(N(x,"Big.DAT"),&de);
  CatPrint(so,"size %X\n",de.size);
  Say("the file is there, with its size",a && de.size==0xFFFFFFFF);
  Say("another file is saved",Put(N(x,"New.DAT"),9<<20,3));
}
try Main;
catch {
  CatPrint(so,"FAIL exception %c\n",Fs->except_ch);
  Fs->catch_except=TRUE;
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def big(image, folder, say):
    """The largest file FAT32 can have, on a disk that is nearly all holes. Its chain is made here, by hand"""
    size, spc, first, count = 4300 << 20, 64, 20, 131072        # The file: 300 bytes less than 4 GB - 1
    raw, c = boot_disk(image, folder, BIG)
    extra = folder / "extra.raw"
    with extra.open("wb") as f:
        f.truncate(FAT_AT*512 + size)
    subprocess.run(["sfdisk", "-q", str(extra)], input=f"label: dos\nstart={FAT_AT}, type=c\n".encode(), check=True)
    sv.run("mkfs.fat", "-F", "32", "-s", str(spc), f"--offset={FAT_AT}", extra, str(size >> 10))
    sv.run("mcopy", "-i", f"{extra}@@{FAT_AT*512}", "-", "::/FATMARK.TXT", data=b"x")
    sv.run("mcopy", "-i", f"{extra}@@{FAT_AT*512}", "-", "::/Big.DAT", data=b"y")
    with extra.open("r+b") as f:
        f.seek(FAT_AT*512)
        boot = f.read(512)
        reserved, per_fat = struct.unpack_from("<H", boot, 14)[0], struct.unpack_from("<I", boot, 36)[0]
        fats = [(FAT_AT + reserved + i*per_fat)*512 for i in (0, 1)]
        links = list(range(first + 1, first + count)) + [0x0FFFFFFF]
        for at in fats:
            f.seek(at + first*4)
            f.write(struct.pack(f"<{count}I", *links))
        f.seek((FAT_AT + 1)*512 + 488)
        f.write(b"\xff"*8)      # How many clusters are free isn't known
        root = (FAT_AT + reserved + 2*per_fat)*512
        f.seek(root)
        data = f.read(4096)
        at = root + data.index(b"BIG     DAT")
        f.seek(at + 20)
        f.write(struct.pack("<H", 0))
        f.seek(at + 26)
        f.write(struct.pack("<HI", first, 0xFFFFFFFF - 300))
    text, _ = vm(folder, sata(raw) + sata(extra, "e", 1), 150,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line[:5] in ("ok   ", "FAIL "):
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end" + ("" if "END\n" in text else f": {text[-300:]!r}"))
    with extra.open("rb") as f:
        for i, at in enumerate(fats):
            f.seek(at + first*4)
            now = struct.unpack(f"<{count}I", f.read(count*4))
            lost = sum(a != b for a, b in zip(now, links))
            say(not lost, f"table {i + 1}: the file still has all of its {count} clusters" + (f", not {lost}" if lost else ""))
        f.seek(root)
        at = data.index(b"BIG     DAT")
        entry = f.read(4096)[at:at + 32]
        say(struct.unpack_from("<HI", entry, 26) == (first, 0xFFFFFFFF), "its name still leads there")


MOVES = COMMON + r'''
Bool Hid(U8 *name)
{
  CDirEntry de;
  if (!FileFind(name,&de)) return FALSE;
  Free(de.full_name);
  return ToBool(de.attr&RS_ATTR_HIDDEN);
}
Bool Mv(U8 *a,U8 *b)
{
  Bool r=FALSE;
  try r=Move(a,b); catch Fs->catch_except=TRUE;
  return r;
}
U0 Tree(U8 *top)
{
  U8 st[STR_LEN];
  DirMk(top);
  StrPrint(st,"%s/Open.TXT",top); Put(st,500,1);
  StrPrint(st,"%s/Secret.TXT",top); Put(st,600,2); FileHide(st,TRUE);
  StrPrint(st,"%s/Dark",top); DirMk(st);
  StrPrint(st,"%s/Dark/In.TXT",top); Put(st,700,3);
  StrPrint(st,"%s/Dark/Deep.TXT",top); Put(st,800,4); FileHide(st,TRUE);
  StrPrint(st,"%s/Dark",top); FileHide(st,TRUE);
}
Bool Good(U8 *top)
{
  U8 a[STR_LEN],b[STR_LEN],c[STR_LEN],d[STR_LEN],e[STR_LEN];
  StrPrint(a,"%s/Open.TXT",top); StrPrint(b,"%s/Secret.TXT",top); StrPrint(c,"%s/Dark/In.TXT",top);
  StrPrint(d,"%s/Dark/Deep.TXT",top); StrPrint(e,"%s/Dark",top);
  if (Is(a,500,1) && Is(b,600,2) && Is(c,700,3) && Is(d,800,4) && Hid(b) && Hid(d) && Hid(e) &&
	!Hid(a) && !Hid(c)) return TRUE;
  return FALSE;
}
U0 Main()
{
  DirMk("C:/Home/M"); DirMk("C:/Home/M/A"); DirMk("C:/Home/M/B");
  Put("C:/Home/M/A/x.TXT",900,5); Put("C:/Home/M/A/y.TXT",901,6);
  Mv("C:/Home/M/A/x.TXT","C:/Home/M/A");
  Say("moved into the folder it is in, the file is still there",Is("C:/Home/M/A/x.TXT",900,5));
  Put("C:/Home/M/A/x.TXT",900,5);
  Mv("C:/Home/M/A/*.TXT","C:/Home/M/A");
  Say("so are several",Is("C:/Home/M/A/x.TXT",900,5) && Is("C:/Home/M/A/y.TXT",901,6));
  Put("C:/Home/M/A/x.TXT",900,5); Put("C:/Home/M/A/y.TXT",901,6);
  Mv("C:/Home/M/A/*.TXT","C:/Home/M/None");
  Say("several to a folder that isn't there stay",Is("C:/Home/M/A/x.TXT",900,5) && Is("C:/Home/M/A/y.TXT",901,6));
  Put("C:/Home/M/A/x.TXT",900,5); Put("C:/Home/M/A/y.TXT",901,6);
  Mv("C:/Home/M/A/*.TXT","C:/Home/M/B");
  Say("several to another folder arrive",Is("C:/Home/M/B/x.TXT",900,5) && Is("C:/Home/M/B/y.TXT",901,6) &&
	!FileFind("C:/Home/M/A/x.TXT"));
  DirMk("C:/Home/M/B/x");
  Put("C:/Home/M/A/x",300,7);
  Mv("C:/Home/M/A/x","C:/Home/M/B/x");
  Say("a file to a folder with its name isn't lost",Is("C:/Home/M/A/x",300,7) || Is("C:/Home/M/B/x/x",300,7));
  Tree("C:/Home/M/T");
  Say("the test's own folder is right",Good("C:/Home/M/T"));
  Say("CopyTree takes hidden ones along",CopyTree("C:/Home/M/T","C:/Home/M/U")==4 && Good("C:/Home/M/U"));
  Say("Files moves a folder with hidden ones",FMTransfer("C:/Home/M/U","C:/Home/M/V",TRUE) && Good("C:/Home/M/V") &&
	!FileFind("C:/Home/M/U"));
  Say("and into the bin",!BinThrow("C:/Home/M/V") && !FileFind("C:/Home/M/V"));
}
try Main; catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def moves(image, folder, say):
    raw, c = boot_disk(image, folder, MOVES)
    text, _ = vm(folder, sata(raw), 90,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")


LOADER = COMMON + r'''
#include "C:/Home/NewSys"
ns_all=1;
Say("the loader is put in place",NsLoader);
CatPrint(so,"     %s\nEND\n",ns_msg);
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def loader(image, folder, say):
    raw, c = boot_disk(image, folder, LOADER)
    before, view, log = folder / "before.raw", folder / "cut.raw", folder / "writes.log"
    place = "::/EFI/BOOT/BOOTX64.EFI"
    old = sv.run("mtype", "-i", c, place)
    new = b"MZ" + bytes(reversed(old)) + b"new"
    sv.run("mmd", "-i", c, "::/Temp", ok=False)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Temp/Loader.NEW", data=new)
    sv.run("mcopy", "-o", "-i", c, sv.ROOT / "tools/first-update/NewSys.HC", "::/Home/NewSys.HC")
    shutil.copyfile(raw, before)
    log.touch()
    graph = {"driver": "blklogwrites", "node-name": "d", "log-sector-size": 512, "log-super-update-interval": 1,
             "log": {"driver": "file", "filename": str(log), "cache": {"no-flush": True}},
             "file": {"driver": "raw", "file": {"driver": "file", "filename": str(raw), "cache": {"no-flush": True}}}}
    text, _ = vm(folder, ["-blockdev", json.dumps(graph), "-device", "ide-hd,drive=d,bus=ide.0"], 90,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    say("ok   the loader is put in place" in text, "NewSys says: " + text.strip().replace("\n", " / "))
    say(sv.run("mtype", "-i", c, place, ok=False) == new, "the new loader is on the disk")
    say(sv.run("mtype", "-i", c, "::/EFI/BOOT/BOOTX64.B4B", ok=False) == old, "and the old one beside it")
    entries = pc.read_log(log)
    shutil.copyfile(before, view)
    seen, bad = {"old": 0, "new": 0}, []
    with log.open("rb") as data, view.open("r+b") as disk:
        for n, e in enumerate(entries):
            if not e.write:
                continue
            data.seek(e.offset)
            piece = data.read(e.blocks*512)
            for part in ([piece[:e.blocks//2*512]] if e.blocks > 1 else []) + [piece]:
                disk.seek(e.sector*512)
                disk.write(part)
                disk.flush()
                got = sv.run("mtype", "-i", f"{view}@@{sv.C*512}", place, ok=False)
                if got in (old, new):
                    seen["old" if got == old else "new"] += 1
                else:
                    bad.append(f"write {n}: {len(got)} bytes")
    view.unlink()
    say(not bad and seen["old"] and seen["new"], f"{sum(seen.values()) + len(bad)} power cuts: {seen['old']} times the old loader, "
        f"{seen['new']} the new one, {len(bad)} neither " + "; ".join(bad[:3]))


CANCEL = r'''
U0 CT(I64)
{//What is run here sees the system's functions, not those of this file
  while (!HashFind("UpdInstall",Fs->hash_table,HTT_FUN) || !desktop_drawn) Sleep(500);
  Sleep(2000);
  ExeFile("C:/Home/StTry.HC");
}
Spawn(&CT,NULL,"CT");
;
'''
CANCEL_TRY = COMMON + r'''
U8 crec[512];
I64 cact,cw=UpdRecord(crec,&cact);
Say("after the start the try still waits",cw!=2 && crec[22]==1);
Say("an update is refused",!UpdInstall);
Say("and it says what to do",StrFind("cancel",upd.err)!=NULL);
Say("cancelled",UpdCancel);
cw=UpdRecord(crec,&cact);
Say("the record is settled, A runs, B is empty",cw>=0 && cw<2 && cact==1 && !crec[22] && crec[20]==1 && !crec[44]);
Say("a second time there is nothing to cancel",!UpdCancel);
UpdInstall;
Say("an update gets past the record again",StrFind("server",upd.err)!=NULL);
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def cancel(image, folder, say):
    raw, c = boot_disk(image, folder, CANCEL)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/StTry.HC", data=CANCEL_TRY.encode())
    serial, pair = sv.record(raw)
    for step in ((sr.INIT, sr.A, b"A"*16), (sr.WANT, sr.B, b"B"*16)):
        new = sr.next_record(pair, serial, *step)
        at = sr.overwrite(pair, serial)
        pair = tuple(new if i == at else p for i, p in enumerate(pair))
        with raw.open("r+b") as f:
            f.seek((sv.C + (sr.FIRST, sr.SECOND)[at])*512)
            f.write(new)
    text, _ = vm(folder, sata(raw), 120,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text and text.count("ok ") == 7, "the program came to its end")
    say(sv.state(raw) == ("A", "settled"), f"on the disk: {sv.state(raw)}")


SHORT = COMMON + r'''
U0 Main()
{
  U8 l,x=0,a[STR_LEN];
  I64 i,bad=0;
  F64 t;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the drive is found",x);
  if (!x) return;
  DirMk(N(x,"New"));
  Say("a long name is saved",Put(N(x,"New/35D0BA28_L.PRJ"),600,1));
  Say("then its first eight letters alone",Put(N(x,"New/35D0BA28.PRJ"),610,2));
  Say("both files are right",Is(N(x,"New/35D0BA28_L.PRJ"),600,1) && Is(N(x,"New/35D0BA28.PRJ"),610,2));
  Say("a name with a space, then without it",Put(N(x,"New/My File.TXT"),620,3) && Put(N(x,"New/MYFILE.TXT"),630,4));
  Say("both files are right",Is(N(x,"New/My File.TXT"),620,3) && Is(N(x,"New/MYFILE.TXT"),630,4));
  Say("three endings, then two",Put(N(x,"New/Kernel.BIN.X"),640,5) && Put(N(x,"New/KERNEL.X"),650,6) &&
	Is(N(x,"New/Kernel.BIN.X"),640,5) && Is(N(x,"New/KERNEL.X"),650,6));
  Say("other capitals are the same file",Put(N(x,"New/Readme.TXT"),660,7) && Put(N(x,"New/README.TXT"),670,8) &&
	Is(N(x,"New/Readme.TXT"),670,8));
  Say("a folder, then one with its first eight letters",DirMk(N(x,"New/Long folder name")) && DirMk(N(x,"New/LONGFOLD")));
  Say("a real name with ~1, then a long one",Put(N(x,"New/ABCDEF~1.TXT"),680,9) && Put(N(x,"New/ABCDEFGHIJ.TXT"),690,10));
  Say("both files are right",Is(N(x,"New/ABCDEF~1.TXT"),680,9) && Is(N(x,"New/ABCDEFGHIJ.TXT"),690,10));
  Say("a long one, then a real name with ~1",Put(N(x,"New/QRSTUVWXYZ.TXT"),700,11) && Put(N(x,"New/QRSTUV~1.TXT"),710,12));
  Say("both files are right",Is(N(x,"New/QRSTUVWXYZ.TXT"),700,11) && Is(N(x,"New/QRSTUV~1.TXT"),710,12));
  Say("a file called like the drive",Put(N(x,"CALDISK"),720,13) && Is(N(x,"CALDISK"),720,13));
  Say("the last number there is taken",Put(N(x,"Top/A~999999.TXT"),730,14) && Put(N(x,"Top/ABCDEFGHIJ.TXT"),740,15) &&
	Put(N(x,"Top/ABCDEFGHIK.TXT"),750,16) && Is(N(x,"Top/ABCDEFGHIK.TXT"),750,16));

  //A disk written before the repair: OLDNAMEX_L.TXT has the short name OLDNAMEX.TXT
  Say("old disk: the long name is there",Is(N(x,"Old/OLDNAMEX_L.TXT"),800,20));
  Say("old disk: its first eight letters are no file",!FileFind(N(x,"Old/OLDNAMEX.TXT")));
  Say("old disk: that name can be saved",Put(N(x,"Old/OLDNAMEX.TXT"),810,21));
  Say("old disk: both files are right",Is(N(x,"Old/OLDNAMEX_L.TXT"),800,20) && Is(N(x,"Old/OLDNAMEX.TXT"),810,21));
  Say("old disk: and saved again",Put(N(x,"Old/OLDNAMEX.TXT"),5000,22) && Is(N(x,"Old/OLDNAMEX.TXT"),5000,22) &&
	Is(N(x,"Old/OLDNAMEX_L.TXT"),800,20));
  Say("old disk: deleted, and the other one stays",Del(N(x,"Old/OLDNAMEX.TXT"))==1 && Is(N(x,"Old/OLDNAMEX_L.TXT"),800,20) &&
	!FileFind(N(x,"Old/OLDNAMEX.TXT")));
  Say("old disk: a file is moved to that name",Put(N(x,"New/Move.TXT"),820,23) && Move(N(x,"New/Move.TXT"),N(x,"Old/OLDNAMEX.TXT")) &&
	Is(N(x,"Old/OLDNAMEX.TXT"),820,23) && Is(N(x,"Old/OLDNAMEX_L.TXT"),800,20));

  DirMk(N(x,"Many"));
  t=tS;
  for (i=0;i<300;i++) {
    StrPrint(a,"%c:/Many/Photo number %03d.JPG",x,i);
    if (!Put(a,100+i,i)) bad++;
  }
  CatPrint(so,"     300 files with names that begin alike: %5.1f s\n",tS-t);
  for (i=0;i<300;i++) {
    StrPrint(a,"%c:/Many/Photo number %03d.JPG",x,i);
    if (!Is(a,100+i,i)) bad++;
  }
  Say("300 files with names that begin alike",!bad);
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def pat(size, seed):
    return bytes(65 + (i//7 + i//512*3 + seed) % 26 for i in range(size))


def foreign(image, folder, say):
    """A long name is 16-bit letters. The Russian letter Ya is 042F, and 2F alone is a slash."""
    extra = folder / "extra.raw"
    test_disk(extra, False)
    fat = f"{extra}@@{FAT_AT*512}"
    utf = dict(sv.ENV, LC_ALL="C.UTF-8")

    def tool(*args, data=None):
        r = subprocess.run([str(a) for a in args], input=data, capture_output=True, env=utf, timeout=30)
        return r.returncode, r.stdout
    for d in ("Keep", "Side", "Wide", "Two", "Year", "Year2", "Trip", "Trip/Я", "Trip/Яна", "Trip/плёнка", "Trip/a+b", "Trip/abQ", "Trip/~", "Trip/ Side", "Trap", "Trap/abQcd", "Dots", "Dots/.dot"):
        assert not tool("mmd", "-i", fat, "::/" + d)[0], d
    for name, data in (("Root.TXT", pat(800, 2)), ("Keep/In.TXT", pat(900, 3)), ("Two/Łuk.TXT", pat(701, 4)),
                       ("Two/Auk.TXT", pat(700, 1)), ("Side/In.TXT", pat(910, 7)), ("Dots/.dot/In.TXT", pat(920, 9)), ("Trip/a.TXT", b"a"), ("Trip/abQ/f.TXT", b"f"), ("Trip/~/g.TXT", b"g"),
                       ("Two/" + "A"*33 + ".TXT", pat(710, 6)), ("Two/" + "A"*33 + ".TXTĀ", pat(711, 8)), ("Trip/Я/b.TXT", b"b"),
                       ("Trip/Яна/c.TXT", b"c"), ("Trip/плёнка/d.TXT", b"d"), ("Trip/хлеб.TXT", b"e")):
        assert not tool("mcopy", "-i", fat, "-", "::/" + name, data=data)[0], name
    # 13 short names, so that the long one (17 parts and its short entry) lies in three sectors
    # (mtools can't make a folder longer by two sectors at once: make it long first)
    for i in range(40):
        assert not tool("mcopy", "-i", fat, "-", f"::/Wide/S{i}.TXT", data=b"s")[0]
    for i in range(13, 40):
        assert not tool("mdel", "-i", fat, f"::/Wide/S{i}.TXT")[0]
    assert not tool("mcopy", "-i", fat, "-", "::/Wide/" + "L"*210 + ".TXT", data=b"l")[0]
    # A damaged or made-up name: "/Keep" for a folder in Trap, and ".." for one in Trip
    raw_disk = bytearray(extra.read_bytes())
    for old, new in (("abQcd", "/Keep"), ("abQ\0\uffff", "..\0\uffff\uffff")):
        old, new = old.encode("utf-16-le"), new.encode("utf-16-le")
        assert raw_disk.count(old) == 1, old
        raw_disk = raw_disk.replace(old, new)
    extra.write_bytes(raw_disk)
    raw, c = boot_disk(image, folder, NAMES)
    text, _ = vm(folder, sata(raw) + sata(extra, "e", 1), 90,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line.startswith("     "):
            print(line)
        elif line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")
    for name, data in (("Root.TXT", pat(800, 2)), ("Keep/In.TXT", pat(900, 3)), ("Two/Łuk.TXT", pat(701, 4)),
                       ("Two/" + "A"*33 + ".TXTĀ", pat(711, 8)), ("Side/In.TXT", pat(910, 7))):
        say(tool("mtype", "-i", fat, "::/" + name)[1] == data, f"Linux still finds {name}")
    left = extra.read_bytes().count("LLLLL".encode("utf-16-le") + bytes([15]))
    dead = extra.read_bytes().count(b"\xe5" + "LLLLL".encode("utf-16-le") + bytes([15]))
    say(left == dead, f"nothing is left of the name of 214 letters: {left} parts, {dead} of them deleted")
    part = folder / "fat.raw"
    with extra.open("rb") as f:
        f.seek(FAT_AT*512)
        part.write_bytes(f.read(FAT_MB*2048*512))
    r = subprocess.run(["fsck.fat", "-n", str(part)], capture_output=True, text=True)
    say(r.returncode == 0, "Linux finds nothing wrong with the drive" +
        ("" if r.returncode == 0 else ": " + " / ".join(r.stdout.splitlines()[1:8])))


def short(image, folder, say):
    """Each long name has a short one too. It must never be the name that another file has or could get."""
    extra = folder / "extra.raw"
    test_disk(extra, False)
    fat = f"{extra}@@{FAT_AT*512}"
    sv.run("mlabel", "-i", fat, "::CALDISK")
    sv.run("mmd", "-i", fat, "::/Old", "::/Top")
    sv.run("mcopy", "-i", fat, "-", "::/Old/OLDNAMEX_L.TXT", data=pat(800, 20))
    # As our own driver wrote it until build 8: the first eight letters, without a number
    b = bytearray(extra.read_bytes())
    at = b.index(b"OLDNAM~1TXT")
    assert b.count(b"OLDNAM~1TXT") == 1
    b[at:at+11] = b"OLDNAMEXTXT"
    x = 0
    for c in b[at:at+11]:
        x = ((x & 1) << 7) + (x >> 1) + c & 255
    for i in (1, 2):
        assert b[at-32*i+11] == 15
        b[at-32*i+13] = x
    extra.write_bytes(b)
    assert sv.run("mtype", "-i", fat, "::/Old/OLDNAMEX_L.TXT") == pat(800, 20)
    raw, c = boot_disk(image, folder, SHORT)
    text, _ = vm(folder, sata(raw) + sata(extra, "e", 1), 240,
                 lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    for line in text.splitlines():
        if line.startswith("     "):
            print(line)
        elif line != "END":
            say(line.startswith("ok"), line[5:])
    say("END\n" in text, "the program came to its end")
    for name, size, seed in (("35D0BA28_L.PRJ", 600, 1), ("35D0BA28.PRJ", 610, 2), ("My File.TXT", 620, 3), ("MYFILE.TXT", 630, 4),
                             ("Kernel.BIN.X", 640, 5), ("KERNEL.X", 650, 6), ("ABCDEFGHIJ.TXT", 690, 10), ("QRSTUVWXYZ.TXT", 700, 11)):
        say(sv.run("mtype", "-i", fat, "::/New/" + name, ok=False) == pat(size, seed), f"Linux reads the right file: {name}")
    say(all(sv.run("mtype", "-i", fat, f"::/Many/Photo number {i:03}.JPG", ok=False) == pat(100+i, i) for i in range(0, 300, 7)),
        "and of those that begin alike")
    part = folder / "fat.raw"
    with extra.open("rb") as f:
        f.seek(FAT_AT*512)
        part.write_bytes(f.read(FAT_MB*2048*512))
    r = subprocess.run(["fsck.fat", "-n", str(part)], capture_output=True, text=True)
    say(r.returncode == 0, "Linux finds nothing wrong with the drive" +
        ("" if r.returncode == 0 else ": " + " / ".join(r.stdout.splitlines()[1:8])))


RETRY = COMMON + r'''
Bool RtMBR(CBlkDev *bd,Bool *_new)
{//The partition table as it is, written as BootMHDIns does
  Bool (*put)(CBlkDev *bd,U8 *buf,I64 blk,I64 cnt);
  U8 b[512];
  CHashExport *e=HashFind("BlkDevWrite",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  *_new=ToBool(e);
  BlkDevLock(bd);
  DiskRead(bd,b,0,1);
  BlkDevUnlock(bd);
  if (e) {
    put=e->val;
    return (*put)(bd,b,0,1);
  }
  if (bd->type==BDT_ATA) {
    ATAWriteBlks(bd,b,0,1);
    return TRUE;
  }
  cb=bd->RAM_dsk;
  return (*cb)(b,0,1,TRUE);
}
Bool RtSync(CBlkDev *bd)
{
  Bool (*sync)(CBlkDev *bd,Bool eject),ok;
  CHashExport *e=HashFind("DiskSync",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  sync=e->val;
  BlkDevLock(bd);
  ok=(*sync)(bd,FALSE);
  BlkDevUnlock(bd);
  return ok;
}
U0 Main()
{
  U8 l,x=0;
  U16 *id,old;
  I64 i;
  Bool a,b,is_new;
  CBlkDev *bd;
  Bool (*sync)(CBlkDev *bd);
  CHashExport *e=HashFind("ATAPISync",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (ISIDE) MountIDEAuto;
  for (i=0;i<100 && !x;i++) {
    for (l='D';l<='S';l++)
      if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
    Sleep(100);
  }
  Say("the disk is found",x);
  if (!x) return;
  bd=Let2BlkDev(x);
  if (WHAT==1) {
    a=RtMBR(bd,&is_new);
    Say("the partition table isn't called written",!a);
    Say("and the disk is closed for writing",!DrvIsWritable(x) && !Put(N(x,"Two.TXT"),3000,2));
  } else if (WHAT==2) {
    id=bd->dev_id_record;
    old=id[83];
    id[83]=0;	//An old disk: it says nothing about the flush command, and answers that there is none
    b=Put(N(x,"Zero.TXT"),3000,7);	//QEMU passes over a flush when nothing was written since the last good one
    a=b && RtSync(bd);
    b=DrvIsWritable(x) && Put(N(x,"One.TXT"),3000,1);
    Say("an old disk without the command: DiskSync takes that for an answer",a);
    Say("and files can be saved",b && Is(N(x,"One.TXT"),3000,1));
    id[83]=old;
    a=RtSync(bd);
    Say("a disk that has the command, and fails at it: DiskSync says so",!a);
    Say("and the disk is closed for writing",!DrvIsWritable(x) && !Put(N(x,"Two.TXT"),3000,2));
  } else {
    a=Put(N(x,"One.TXT"),3000,1);
    b=Put(N(x,"Two.TXT"),3000,2);
    Say("the disk fails its first flush: the file isn't called saved",!a);
    Say("the next flush would work, but that proves nothing: nor is the next one",!b);
  }
  Say("files on it can still be read",FileFind(N(x,"FATMARK.TXT")));
  for (i=0;i<BLKDEVS_NUM;i++)
    if (blkdev.blkdevs[i].bd_signature==BD_SIGNATURE_VAL && blkdev.blkdevs[i].type==BDT_ATAPI) {
      sync=e->val;
      BlkDevLock(&blkdev.blkdevs[i]);
      a=(*sync)(&blkdev.blkdevs[i]);
      BlkDevUnlock(&blkdev.blkdevs[i]);
      Say("a CD drive that refuses the flush command isn't taken for one that did it",!a);
    }
}
try Main;
catch {
  CatPrint(so,"FAIL exception %c\n",Fs->except_ch);
  Fs->catch_except=TRUE;
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''
DISKS = {"ahci": ["-device", "ide-hd,drive=bad,bus=ide.1"], "nvme": ["-device", "nvme,serial=x,drive=bad"],
         "scsi": ["-device", "virtio-scsi-pci", "-device", "scsi-hd,drive=bad"], "virtio": ["-device", "virtio-blk-pci,drive=bad"],
         "ide": ["-device", "ide-hd,drive=bad,bus=ide.0,unit=0"]}


def said(text, say, kind):
    for line in text.splitlines():
        if line[:5] in ("ok   ", "FAIL "):
            say(line.startswith("ok"), f"{kind}: {line[5:]}")
        elif line != "END":
            print("     " + line)
    say("END\n" in text, f"{kind}: the program came to its end" + ("" if "END\n" in text else f": {text[-300:]!r}"))


def retry(image, folder, say):
    """The disk fails one flush, and the next would work"""
    only = os.environ.get("KINDS", "").split()
    for kind, what in [(k, 0) for k in DISKS] + [("ahci", 1), ("ide", 1), ("ide", 2)]:
        if only and kind not in only:
            continue
        for old in folder.iterdir():
            old.unlink()
        extra, cfg = folder / "extra.raw", folder / "errors.txt"
        test_disk(extra, False)
        raw, c = boot_disk(image, folder, RETRY.replace("WHAT", str(what)).replace("ISIDE", str(int(kind == "ide"))))
        cfg.write_text('[inject-error]\nevent = "none"\niotype = "flush"\nerrno = "5"\nonce = "' + ("off" if what == 2 else "on") + '"\n')
        graph = {"driver": "blkdebug", "node-name": "bad", "config": str(cfg),
                 "image": {"driver": "raw", "file": {"driver": "file", "filename": str(extra)}}}
        if kind == "ide":
            (folder / "cd.raw").write_bytes(bytes(1 << 20))
            boot = ["-device", "ahci,id=ah", "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}",
                    "-device", "ide-hd,drive=d,bus=ah.0,bootindex=1",
                    "-drive", f"id=cd,if=none,format=raw,media=cdrom,file={folder}/cd.raw", "-device", "ide-cd,drive=cd,bus=ide.1"]
        else:
            boot = sata(raw)
        text, _ = vm(folder, boot + ["-blockdev", json.dumps(graph)] + DISKS[kind], 90,
                     lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"), "pc" if kind == "ide" else "q35")
        said(text, say, kind + ("", ", partition table", ", old disk")[what])


SLOW = COMMON + r'''
F64 sl_worst=0;
Bool sl_end=FALSE;
U0 SlBeat(I64)
{//How long does this processor leave another task alone?
  F64 t=tS;
  while (!sl_end) {
    Sleep(1);
    if (tS-t>sl_worst) sl_worst=tS-t;
    t=tS;
  }
}
U0 SlKill(I64 x)
{
  U8 *b=Pat(400000,3);
  FileWrite(N(x,"Kill.DAT"),b,400000);
}
U0 Main()
{
  U8 l,x=0;
  CTask *t;
  F64 t0;
  Bool a;
  while (!desktop_drawn) Sleep(100);
  Sleep(4000);
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) x=l;
  Say("the disk is found",x);
  if (!x) return;
  Spawn(&SlBeat,NULL,"Beat");
  Sleep(1000);
  CatPrint(so,"worst gap of another task while nothing is saved: %9.6f s\n",sl_worst);
  sl_worst=0;
  t0=tS;
  a=Put(N(x,"One.DAT"),60000,1);
  t0=tS-t0;
  CatPrint(so,"saving took %9.6f s, worst gap meanwhile: %9.6f s\n",t0,sl_worst);
  Say("a file is saved on a slow disk",a && t0>1);
  Say("other tasks on the same processor go on meanwhile",sl_worst<0.3);
  sl_end=TRUE;
  t=Spawn(&SlKill,x,"Kill");
  Sleep(1500);
  t0=tS;
  Kill(t);
  CatPrint(so,"the writer was ended after %9.6f s\n",tS-t0);
  a=Put(N(x,"After.DAT"),3000,5);
  DskCacheInvalidate(Let2Drv(x));
  Say("a writer is ended while the disk works: the next file is right",a && Is(N(x,"After.DAT"),3000,5));
  Say("and so is the one before",Is(N(x,"One.DAT"),60000,1));
}
try Main;
catch {
  CatPrint(so,"FAIL exception %c\n",Fs->except_ch);
  Fs->catch_except=TRUE;
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def slow(image, folder, say):
    """A disk that writes 16 KB in a second"""
    for kind in ("ahci", "nvme"):
        for old in folder.iterdir():
            old.unlink()
        extra = folder / "extra.raw"
        test_disk(extra, False)
        raw, c = boot_disk(image, folder, SLOW)
        text, _ = vm(folder, sata(raw) + ["-drive", f"id=bad,if=none,format=raw,cache=unsafe,throttling.bps-write=16384,file={extra}"]
                     + DISKS[kind], 200, lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
        said(text, say, kind)


GROW = COMMON + r'''
U0 Main()
{
  U8 l,r=0,*b=Pat(300*512,4);
  I64 i;
  F64 t0;
  Bool ok=TRUE;
  CFile *f;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"REDMARK.TXT"))) r=l;
  Say("the drive is found",r);
  if (!r) return;
  Fmt(r,TRUE,FALSE,FSt_REDSEA);
  Put(N(r,"Before.DAT"),3000,1);
  t0=tS;
  f=FOpen(N(r,"Grow.DAT"),"w");
  for (i=0;i<300;i++)
    if (!FBlkWrite(f,b+i*512,i,1)) ok=FALSE;
  f->de.size=300*512;
  FClose(f);
  CatPrint(so,"300 sectors, one at a time: %9.6f s\n",tS-t0);
  Say("a file grows sector by sector",ok);
  DskCacheInvalidate(Let2Drv(r));
  Say("it is right",Is(N(r,"Grow.DAT"),300*512,4));
  Say("and so is the file before it",Is(N(r,"Before.DAT"),3000,1));
}
try Main;
catch {
  CatPrint(so,"FAIL exception %c\n",Fs->except_ch);
  Fs->catch_except=TRUE;
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def grow(image, folder, say):
    """RedSea: a file that grows a sector at a time. How many flushes does that cost?"""
    raw, c = boot_disk(image, folder, GROW)
    extra = folder / "extra.raw"
    test_disk(extra, True)
    text, stats = vm(folder, sata(raw) + sata(extra, "e", 1), 200,
                     lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
    said(text, say, "RedSea")
    m = re.search(r"\be: idle.*?Write:\s+(\d+)\s+(\d+).*?Flush:\s+(\d+)", stats, re.S)
    n = int(m[3]) if m else -1
    say(0 < n < 1000, f"RedSea: {n} flushes and {m[2] if m else '?'} writes on that disk, fewer than 1000 flushes")


def main():
    image = Path(sys.argv[1]).resolve()
    names = sys.argv[2:] or ["files", "cut", "ide"]
    failed, lock = [], threading.Lock()

    def go(name):
        lines = []

        def say(ok, what):
            lines.append(("ok   " if ok else "FAIL ") + f"{name}: {what}")
            if not ok:
                failed.append(what)
        folder = ROOT / "build/storage" / image.stem / name
        shutil.rmtree(folder, ignore_errors=True)
        folder.mkdir(parents=True)
        begun = time.time()
        try:
            {"files": files, "cut": cut, "ide": ide, "damaged": damaged, "third": third, "names": foreign, "usb": usb, "lost": lost, "flush": flush, "flush2": flush2, "refused": refused, "big": big, "move": moves, "loader": loader, "cancel": cancel, "short": short, "retry": retry, "slow": slow, "grow": grow}[name](image, folder, say)
        except Exception as x:  # noqa: BLE001
            say(False, repr(x))
        lines.append(f"     {name}: {time.time() - begun:.0f} s")
        with lock:
            print("\n".join(lines), flush=True)
    threads = [threading.Thread(target=go, args=(n,)) for n in names]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    print(f"{len(failed)} failed" if failed else "all passed")
    sys.exit(bool(failed))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Are files safe when a disk loses its memory? python3 -B tools/tests/cut_cache_vm.py build/calicos-REV.raw [sata] [nvme] [ide] [usb] [scsi] [virtio] [lsi] [sd]

A disk says "written" when the data is only in its own memory. After a flush order it is on the disk for good; in a
power cut all of the rest can be lost, or any part of it, in any order. CalicOS makes, replaces, copies, moves,
lengthens and deletes files on a second disk. QEMU records each write and each flush. Then this program cuts the
power after each write and loses what was not flushed: all, nothing, and several parts of it. It looks at each
disk that is left:
- a file that was saved before the cut must be there, whole;
- a file that was being saved must be the old one or the new one;
- no file may use a cluster that is free or belongs to another file, no folder may hold junk.
Lost clusters, a chain longer than its file, and a file that was being deleted and still has its short name are
counted, and are no failure.

An SD card has no order to flush, neither here nor as CalicOS uses real ones. It says that it is busy until a write is
done, and CalicOS waits for that. So for "sd" each write counts as down for good, one after the other.

--sql: a SQLite database instead. Each transaction that was finished must be in it, and it must be whole.
--update: the updater fills system B on the disk CalicOS runs from. System A must stay whole, and if the record
asks for B, all of B must be there. The files are looked at each time the record changes, and every 15th time.

At the end the same writes are judged as if no flush had been there. That must do damage, else the test is blind.
--seed N: lose other parts. --seeds N: so many times, each time other parts. --mdts N: the NVMe disk takes 2^N pages of 4 KB with each command at most (0 any number). --keep DIR: keep the recording. --log DIR: judge a recording again, without QEMU.
"""
import argparse
import hashlib
import pickle
import random
import shutil
import socket
import sqlite3
import struct
import subprocess
import sys
import tempfile
import threading
import time
from array import array
from collections import Counter
from fnmatch import fnmatch
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import power_cut as pc, slot_rec as sr, slot_vm as sv, storage_vm as st  # noqa: E402

AT, MB, ROOM = 2048, 40, 3400    # The volume, and the clusters (of 512 bytes) that stay free beside Fill.BIN

GUEST = st.COMMON + st.LOGS + r'''
U8 dl=0;
Bool StepDone(Bool ok)
{//Over a serial port, as a mark on the disk would change what the test looks at
  F64 end=tS+30;
  OutU8(0x3E8,'n'-'n'*ok+'y'*ok);
  while (!(InU8(0x3ED)&1))
    if (tS>end) return FALSE;
    else Sleep(1);
  InU8(0x3E8);
  return ok;
}
Bool GrowIt(U8 *name,I64 from,I64 to,I64 seed)
{
  U8 *b=Pat(to,seed);
  CFile *f=FOpen(name,"w+");
  Bool ok=FALSE;
  if (f) {
    ok=FBlkWrite(f,b+from,from/512,(to-from)/512);
    f->de.size=to;
    FClose(f);
  }
  Free(b);
  return ok;
}
U0 Main()
{
  U8 l;
  F64 end=tS+40;
  PREPARE
  while (!dl && tS<end) {
    for (l='D';l<='S';l++)
      if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) dl=l;
    if (!dl) Sleep(200);
  }
  Say("the disk is found",dl);
  if (!dl) return;
//QEMU flushes after each write for a virtio disk, as CalicOS doesn't take its flush command. But not after the
//very first one. So that one is a sector that means nothing
  CDrv *dv=Let2Drv(dl);
  U8 sec[512];
  BlkRead(dv,sec,dv->drv_offset+20,1);
  BlkWrite(dv,sec,dv->drv_offset+20,1);
  StepDone(TRUE);
  STEPS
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
WAIT = """I64 sq_i;
for (sq_i=0;sq_i<600 && !(desktop_drawn && HashFind("SqlLoad",Fs->hash_table,HTG_ALL));sq_i++) Sleep(100);
"""
OTHERS = {"scsi": ["-device", "virtio-scsi-pci", "-device", "scsi-hd,drive=pcdisk"],
          "virtio": ["-device", "virtio-blk-pci,drive=pcdisk"], "lsi": ["-device", "mptsas1068", "-device", "scsi-hd,drive=pcdisk"],
          "sd": ["-device", "sdhci-pci", "-device", "sd-card,drive=pcdisk"]}
IDE_ON = """PCIWriteU16(0,1,1,4,PCIReadU16(0,1,1,4)|5);
  PCIWriteU16(0,1,1,0x40,0x8000);
  PCIWriteU16(0,1,1,0x42,0x8000);
  blkdev.first_hd_drv_let='I';
  MountIDEAuto;"""


def steps():
    s = [("dir", "Work")]
    s += [("put", f"Work/Small{i}.TXT", i*700 % 4000 + 1, i % 26) for i in range(24)]
    s += [("put", "Big.DAT", 150000, 1), ("put", "Big.DAT", 180000, 2), ("put", "Big.DAT", 90000, 3),
          ("copy", "Big.DAT", "Work/BigCopy.DAT"), ("move", "Big.DAT", "Work/Moved.DAT"),
          ("put", "Grow.DAT", 5120, 4), ("put", "Between.DAT", 3000, 5), ("grow", "Grow.DAT", 5120, 46080, 4),
          ("put", "Between2.DAT", 3000, 6), ("grow", "Grow.DAT", 46080, 143360, 4), ("move", "Work", "Finished")]
    s += [("put", f"Finished/Small{i}.TXT", i*900 % 5000 + 1, (i + 9) % 26) for i in range(0, 24, 3)]
    s += [("del", "Finished/Small1*.TXT"), ("del", "Finished/Small2.TXT"), ("dir", "Finished/Sub")]
    s += [("put", f"Finished/Sub/A rather long file name {i}.TXT", 2000 + i, i + 3) for i in range(6)]
    s += [("put", f"Loop{i % 2}.DAT", 200000 + i*9000, i + 7) for i in range(8)]
    s += [("copy", "Loop1.DAT", "Loop0.DAT"), ("put", "Empty.DAT", 0, 0), ("put", "Between.DAT", 0, 0),
          ("tree", "Finished/Sub"), ("del", "Loop0.DAT")]
    s += [("put", f"Last{i}.DAT", 1500*i + 1, i + 11) for i in range(8)]
    s += [("put", f"Log{i}.DAT", 300, 20 + i) for i in range(8)] + [("logs", "l", 300, 340), ("logs", "l", 340, 900)]
    s += [("copy", "Finished/Small4.TXT", "Last3.DAT"), ("copy", "Empty.DAT", "Last5.DAT"), ("del", "Last*.DAT"),
          ("put", "Loop1.DAT", 512, 8)]
    return s


def guest(s):
    def n(x):
        return f'N(dl,"{x}")'
    call = {"dir": lambda a: f"DirMk({n(a)})", "put": lambda a, size, seed: f"Put({n(a)},{size},{seed})||!{size}",
            "copy": lambda a, b: f"Cp({n(a)},{n(b)})", "move": lambda a, b: f"FileMove({n(a)},{n(b)})",
            "grow": lambda a, x, y, seed: f"GrowIt({n(a)},{x},{y},{seed})", "del": lambda a: f"Del({n(a)},FALSE,FALSE,FALSE)>0",
            "tree": lambda a: f"DelTree({n(a)})>0", "logs": lambda a, x, y: f"Logs(dl,{x},{y})"}
    return "\n  ".join(f'Say("step {i}: {" ".join(map(str, x))}",StepDone({call[x[0]](*x[1:])}));' for i, x in enumerate(s))


def states(s):
    """What is on the disk before step 0, 1, ... and at the end: name -> "dir" or (size, seed)"""
    now = {}
    out = [now]
    for what, a, *more in s:
        now = dict(now)
        if what == "dir":
            now[a] = "dir"
        elif what == "put":
            now[a] = tuple(more)
        elif what == "copy":
            now[more[0]] = now[a]
        elif what == "grow":
            now[a] = (more[1], more[2])
        elif what == "logs":
            now.update({f"Log{i}.DAT": (more[1], 20 + i) for i in range(8)})
        elif what == "move":
            for name in [x for x in now if x == a or x.startswith(a + "/")]:
                now[more[0] + name[len(a):]] = now.pop(name)
        elif what == "del":
            for name in [x for x in now if fnmatch(x, a) and x.count("/") == a.count("/")]:
                del now[name]
        elif what == "tree":
            for name in [x for x in now if x == a or x.startswith(a + "/")]:
                del now[name]
        out.append(now)
    return out


PATS = {}


def pat(size, seed):
    if (size, seed) not in PATS:
        PATS[size, seed] = bytes(65 + (i//7 + i//512*3 + seed) % 26 for i in range(size))
    return PATS[size, seed]


def make_disk(path):
    with path.open("wb") as f:
        f.truncate((AT + (MB + 1)*2048)*512)
    subprocess.run(["sfdisk", "-q", str(path)], input=f"label: dos\nstart={AT}, size={MB*2048}, type=c\n".encode(), check=True)
    sv.run("mkfs.fat", "-F", "32", "-s", "1", f"--offset={AT}", path, MB*1024)
    sv.run("mcopy", "-i", f"{path}@@{AT*512}", "-", "::/FATMARK.TXT", data=b"x")
    v = Volume(path.read_bytes())
    sv.run("mcopy", "-i", f"{path}@@{AT*512}", "-", "::/Fill.BIN", data=b"F"*((v.end - 4 - ROOM)*512))


class Volume:
    """The disk: what is on it for good, and .top: sector -> what the disk kept of its memory"""
    def __init__(self, data, at=AT):
        self.d = data if isinstance(data, bytearray) else bytearray(data)
        self.top, self.at = {}, at
        b = self.sector(at)
        self.fat = at + int.from_bytes(b[14:16], "little")
        self.span = int.from_bytes(b[36:40], "little")
        self.data, self.fats = self.fat + b[16]*self.span, b[16]
        self.spc = b[13]
        self.end = 2 + (at + int.from_bytes(b[32:36], "little") - self.data)//self.spc
        self.info = at + int.from_bytes(b[48:50], "little")
        self.root = int.from_bytes(b[44:48], "little")
        self.fill = None

    def sector(self, n):
        x = self.top.get(n)
        return x if x is not None else bytes(self.d[n*512:n*512 + 512])

    def where(self, c):
        return self.data + (c - 2)*self.spc

    def cluster(self, c):
        n = self.where(c)
        return b"".join([self.sector(n + i) for i in range(self.spc)])

    def find_fill(self):
        """Fill.BIN is one piece. Nobody may write into it, so that its content needn't be read each time"""
        t = array("I", self.d[self.fat*512:(self.fat + self.span)*512])
        bad, seen = Counter(), {}
        first = next(c for name, c, size in self.folder(self.root, "", seen, bad, []) if name == "Fill.BIN")
        last = first
        while t[last] & 0xFFFFFFF == last + 1:
            last += 1
        assert t[last] & 0xFFFFFFF >= 0xFFFFFF8 and last - first > 60000 and not bad
        self.fill = first, last
        self.links = bytes(self.d[self.fat*512 + first*4:self.fat*512 + last*4 + 4])
        self.edge = (first + 127)//128, (last + 1)//128      # FAT sectors with nothing but links of Fill.BIN

    def table(self):
        """cluster -> link, for all that isn't Fill.BIN. None if a link of Fill.BIN changed"""
        out = {}
        if not self.fill:       # A whole system disk: most of its table is empty, so skip that fast
            b = bytearray(self.d[self.fat*512:(self.fat + self.span)*512])
            for n, x in self.top.items():
                if self.fat <= n < self.fat + self.span:
                    b[(n - self.fat)*512:(n - self.fat + 1)*512] = x
            for at in range(0, len(b), 4096):
                if b[at:at + 4096].count(0) < len(b[at:at + 4096]):
                    for i, v in enumerate(array("I", b[at:at + 4096])):
                        if v & 0xFFFFFFF and 2 <= at//4 + i < self.end:
                            out[at//4 + i] = v & 0xFFFFFFF
            return out
        first, last = self.fill or (0, -1)
        edge = self.edge if self.fill else (0, 0)
        for s in range(self.span):
            if edge[0] <= s < edge[1]:
                x = self.top.get(self.fat + s)
                part = x if x is not None else None
                if part is not None and part != self.links[(s*128 - first)*4:(s*128 - first)*4 + 512]:
                    return None
                continue
            for i, v in enumerate(array("I", self.sector(self.fat + s))):
                c = s*128 + i
                if first <= c <= last:
                    if v & 0xFFFFFFF != struct.unpack_from("<I", self.links, (c - first)*4)[0] & 0xFFFFFFF:
                        return None
                elif v & 0xFFFFFFF and 2 <= c < self.end:
                    out[c] = v & 0xFFFFFFF
        return out

    def chain(self, c, who, seen, bad, mates):
        out = []
        while True:
            if not 2 <= c < self.end:
                bad[f"{who}: its chain leaves the disk"] += 1
                return out
            if self.fill and self.fill[0] <= c <= self.fill[1]:
                bad[f"{who}: has clusters of Fill.BIN"] += 1
                return out
            if c in seen and not (seen[c] in mates):
                bad[f"{who}: has the same cluster as {seen[c]}"] += 1
                return out
            seen[c] = who
            out.append(c)
            if self.links_now is not None:
                c = self.links_now.get(c, 0)
            else:
                c = struct.unpack("<I", self.sector(self.fat + c//128)[c % 128*4:c % 128*4 + 4])[0] & 0xFFFFFFF
            if not c:
                bad[f"{who}: its chain goes to a free cluster"] += 1
                return out
            if c >= 0xFFFFFF8:
                return out

    def folder(self, c, path, seen, bad, mates):
        """[(name, first cluster, size or "dir")], and .places: name -> (sector, slot, its move mark)"""
        out, long, whole = [], {}, 0
        before = None
        for n, c in enumerate(self.chain(c, path or "the root", seen, bad, mates)):
            block = self.cluster(c)
            if self.links_now is not None and block[0]:     # An empty one may have been added just now
                if before and self.second(before) != c or not self.second(c):
                    bad[f"{path or 'the root'}: another chain in the second table"] += 1
            before = c
            for i in range(0, len(block), 32):
                e = block[i:i+32]
                if not e[0]:
                    return out
                if e[0] == 0xE5:
                    long = {}
                    continue
                if e[11] & 0x3F == 15:
                    if e[0] & 0x40:
                        long, whole = {}, e[0] & 0x3F
                    long[e[0] & 0x3F] = (e[1:11] + e[14:26] + e[28:32]), e[13]
                    continue
                short = e[:8].decode("latin-1").rstrip(), e[8:11].decode("latin-1").rstrip()
                name = short[0].lower() if e[12] & 8 else short[0]
                if short[1]:
                    name += "." + (short[1].lower() if e[12] & 16 else short[1])
                x = 0
                for ch in e[:11]:
                    x = ((x & 1) << 7) + (x >> 1) + ch & 255
                if long and all(y == x for _, y in long.values()) and sorted(long) == list(range(1, whole + 1)):
                    name = b"".join(long[k][0] for k in sorted(long)).decode("utf-16le", "replace").split("\0")[0].rstrip("\uffff")
                long, whole = {}, 0
                if e[11] & 8:
                    continue
                if any(ord(ch) < 32 or ord(ch) > 126 for ch in name) or e[11] & 0xC0:
                    bad[f"{path or 'the root'}: junk in the folder"] += 1
                    return out
                first = e[20] << 16 | e[21] << 24 | e[26] | e[27] << 8
                if name in (".", ".."):
                    if not path or n or i > 32:
                        bad[f"{path}: a wrong . or .."] += 1
                    continue
                name = (path + "/" if path else "") + name
                size = "dir" if e[11] & 16 else int.from_bytes(e[28:32], "little")
                mark = None
                if e[13] >> 4 == 14:
                    mark = int.from_bytes(e[14:18], "little"), e[13] & 15
                self.places[name] = (self.where(c) - self.at + i//512, i % 512//32), mark, first
                out.append((name, first, size))
        return out

    places, links_now = {}, None

    def second(self, c):
        """A cluster's link in the second table. That one is for when the first can't be read"""
        if self.info is None or self.fats != 2:
            return self.links_now.get(c)
        return int.from_bytes(self.sector(self.fat + self.span + c//128)[c % 128*4:c % 128*4 + 4], "little") & 0xFFFFFFF

    def look(self, wanted=lambda name: True):
        """(name -> "dir" or (size, content), serious damage, harmless damage). Content None: not wanted"""
        bad, soft, seen, got = Counter(), Counter(), {}, {}
        self.places = {}
        self.links_now = self.table()
        if self.links_now is None:
            return {}, Counter({"Fill.BIN: a link changed": 1}), soft
        if self.info is not None and (self.sector(self.info)[:4] != b"RRaA" or self.sector(self.info)[484:488] != b"rrAa"):
            bad["FSInfo is broken"] += 1
        elif self.info is not None:     # Other systems show this number as the free room
            count = int.from_bytes(self.sector(self.info)[488:492], "little")
            free = self.end - 2 - len(self.links_now) - (self.fill[1] - self.fill[0] + 1 if self.fill else 0)
            if count not in (0xFFFFFFFF, free):
                bad["FSInfo gives a wrong number of free clusters"] += 1
        todo = [(self.root, "", ())]
        while todo:
            c, path, mates = todo.pop()
            for name, first, size in self.folder(c, path, seen, bad, mates):
                if name in ("FATMARK.TXT", "Fill.BIN"):
                    seen[first] = name
                    continue
                # During a move two names mean one file, and each holds the place of the other
                mates2 = tuple(x for x in mates)
                if mates:
                    mates2 = tuple(m + name[len(path):] for m in mates)
                where, mark, _ = self.places[name]
                if mark:
                    mates2 += tuple(x for x, (w, _, f) in self.places.items() if x != name and w == mark and f == first)
                if name in got:
                    bad[f"{name}: there twice"] += 1
                if size == "dir":
                    got[name] = "dir"
                    todo.append((first, name, mates2))
                    continue
                if not first:
                    got[name] = size, b""
                    if size:
                        bad[f"{name}: has a size and no clusters"] += 1
                    continue
                chain = self.chain(first, name, seen, bad, mates2)
                need = (size + self.spc*512 - 1)//(self.spc*512)
                if len(chain) < need:
                    bad[f"{name}: its chain is too short"] += 1
                if self.info is not None and self.fats == 2 and any(    # The second table is for when the first can't be read
                        int.from_bytes(self.sector(self.fat + self.span + c//128)[c % 128*4:c % 128*4 + 4], "little") & 0xFFFFFFF
                        != self.links_now.get(c) for c in chain[:need - 1]):
                    bad[f"{name}: another chain in the second table"] += 1
                elif need and len(chain) >= need and not self.second(chain[need - 1]):
                    bad[f"{name}: its last cluster is free in the second table"] += 1
                if len(chain) > need:
                    soft["a chain longer than its file"] += 1
                got[name] = size, b"".join([self.cluster(c) for c in chain[:need]])[:size] if wanted(name) else None
        if any(c not in seen for c in self.links_now):
            soft["lost clusters"] += 1
        return got, bad, soft


class Volume16(Volume):
    """An EFI partition with FAT16. Its main folder is no chain of clusters: here it gets made-up ones from ROOT16 on"""
    ROOT16 = 1 << 20

    def __init__(self, data, at):
        super().__init__(data, at)
        b = self.sector(at)
        assert b[54:62] == b"FAT16   ", "the EFI partition is neither FAT32 nor FAT16"
        self.span = int.from_bytes(b[22:24], "little")
        self.top_at = self.fat + b[16]*self.span
        size = int.from_bytes(b[17:19], "little")//16
        self.data = self.top_at + size
        self.real = 2 + (at + (int.from_bytes(b[19:21], "little") or int.from_bytes(b[32:36], "little")) - self.data)//self.spc
        self.root, self.end, self.fill = self.ROOT16, self.ROOT16 + size//self.spc, None
        self.info = None

    def where(self, c):
        return self.top_at + (c - self.ROOT16)*self.spc if c >= self.ROOT16 else super().where(c)

    def table(self):
        b = b"".join(self.sector(self.fat + s) for s in range(self.span))
        out = {}
        for c, v in enumerate(array("H", b)):
            if v and 2 <= c < self.real:    # 1: a link to nowhere
                out[c] = 0xFFFFFFF if v >= 0xFFF8 else v if 2 <= v < self.real else 1
        out.update((c, c + 1 if c + 1 < self.end else 0xFFFFFFF) for c in range(self.root, self.end))
        return out


def volume(data, at):
    b = data[at*512:at*512 + 512]
    return (Volume if b[82:87] == b"FAT32" else Volume16)(data, at)


def compare(got, before, after, step, soft):
    """Names that are neither as before nor as after the step"""
    def same(name, want):
        x = got.get(name)
        if want is None or want == "dir" or x is None or x == "dir":
            return x == want
        return x[0] == want[0] and x[1] == pat(*want)
    for name in set(before) | set(after) | set(got):
        a, b = before.get(name), after.get(name)
        if same(name, a) or same(name, b):
            continue
        x = got.get(name)
        if a == b and a is not None:
            yield f"{name}: was saved and is " + ("gone" if x is None else "not whole")
        elif a is None and b is None and step and step[0] in ("del", "tree") and any(
                n not in got and n not in after and v != "dir" and x == (v[0], pat(*v)) and
                n.rpartition("/")[0] == name.rpartition("/")[0] for n, v in before.items()):
            soft["a file that was being deleted has only its short name left"] += 1
        elif a is None and b is None:
            yield f"{name}: should not be there" + (" any more" if name.split("/")[0] else "")
        else:
            yield f"{name}: neither the old nor the new one" + (" (gone)" if x is None else "")
    if step and step[0] == "move" and step[1] not in got and step[2] not in got:
        yield f"{step[1]}: gone in the move"


def parts(waiting, rng):
    """Several ways to lose the memory. waiting: [(sector, data)]. Gives (how, top)"""
    def keep(some):
        top = {}
        for sector, data in some:
            for i in range(0, len(data), 512):
                top[sector + i//512] = data[i:i+512]
        return top
    yield "all kept", keep(waiting)
    if not waiting:
        return
    yield "all lost", {}
    last, data = waiting[-1]
    if len(data) > 512:
        yield "half of the last write", keep(waiting[:-1] + [(last, data[:len(data)//1024*512])])
    if len(waiting) > 1:
        yield "only the last write kept", keep(waiting[-1:])
        yield "the last write lost", keep(waiting[:-1])
        for _ in range(4):
            yield "some writes", keep([w for w in waiting if rng.getrandbits(1)])
    if len(waiting) > 1 or len(data) > 512:
        versions = {}
        for sector, data in waiting:
            for i in range(0, len(data), 512):
                versions.setdefault(sector + i//512, [None]).append(data[i:i+512])
        for _ in range(3):
            pick = {s: rng.choice(v) for s, v in versions.items()}
            yield "some sectors", {s: x for s, x in pick.items() if x is not None}


class Files:
    """The steps of steps(), on a disk that is nearly full"""
    buses, guest, every = ["sata", "nvme", "ide"], GUEST, 1

    def __init__(self):
        self.s = steps()
        self.want = states(self.s)
        self.names = [" ".join(map(str, x)) for x in self.s]

    def program(self):
        return GUEST.replace("STEPS", guest(self.s))

    def extra(self, c):
        pass

    def begin(self, base):
        self.v = Volume(base)
        self.v.find_fill()
        return self.v.d, [self.v.where(c) for c in self.v.fill]

    def check(self, top, done, soft):
        self.v.top = top
        got, hurt, little = self.v.look()
        soft.update(little.keys())
        step = self.s[done] if done < len(self.s) else None
        return list(hurt) + list(compare(got, self.want[done], self.want[min(done + 1, len(self.s))], step, soft))


SQL = ["CREATE TABLE t(id INTEGER PRIMARY KEY,k INTEGER,name TEXT);CREATE INDEX tk ON t(k)",
       "WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<1500) INSERT INTO t SELECT x,x*7%100,'row '||x FROM c",
       "UPDATE t SET name=name||' changed' WHERE k<10", "DELETE FROM t WHERE k>90", "UPDATE t SET k=k+1 WHERE id=77",
       "INSERT INTO t SELECT id+5000,k+3,name FROM t WHERE k<40", "UPDATE t SET k=k*2", "DELETE FROM t WHERE id<300",
       "CREATE TABLE u AS SELECT * FROM t WHERE k<50", "DROP TABLE t", "VACUUM", "INSERT INTO u SELECT id+9000,k,'last' FROM u WHERE k<9"]


class Sql(Files):
    """A SQLite database: after a cut it must open, be whole, and hold each transaction that was finished"""
    every = 3

    def __init__(self):
        self.names, self.want = SQL, [[]]
        db = sqlite3.connect(":memory:", isolation_level=None)
        for x in SQL:
            db.executescript(x + ";")
            self.want.append(self.content(db))
        self.seen = {}

    @staticmethod
    def content(db):
        return [(name, db.execute(f"SELECT * FROM {name} ORDER BY id").fetchall())
                for name, in db.execute("SELECT name FROM sqlite_master WHERE type='table' ORDER BY name").fetchall()]

    def program(self):
        calls = "\n  ".join(f'Say("transaction {i}",StepDone(!Sq("{x};")));' for i, x in enumerate(SQL))
        return GUEST.replace("STEPS", "").replace('''CatPrint(so,"END\\n");''', WAIT + """SqlLoad;
sq_i=0;	//The next line's first word is read before SqlLoad has run
Csqlite3 *sq_db=NULL;
I64 Sq(U8 *st) {return sqlite3_exec(sq_db,st,NULL,NULL,NULL);}
U0 Main2()
{
  Say("open",!sqlite3_open(N(dl,"Test.db"),&sq_db));
  CALLS
  sqlite3_close(sq_db);
}
try
  Main2;
catch {
  Fs->catch_except=TRUE;
  Say("no exception in SQLite",FALSE);
}
CatPrint(so,"END\\n");""".replace("CALLS", calls))

    def check(self, top, done, soft):
        self.v.top = top
        got, hurt, little = self.v.look()
        soft.update(little.keys())
        hurt = list(hurt) + [f"{x}: should not be there" for x in got if x not in ("Test.db", "Test.db-journal")]
        pair = tuple(got.get(x, (0, None))[1] for x in ("Test.db", "Test.db-journal"))
        if pair not in self.seen:
            self.seen[pair] = self.open(*pair)
        now = self.seen[pair]
        if isinstance(now, str):
            hurt.append("the database: " + now)
        elif now not in self.want[done:done + 2]:
            hurt.append("the database: a finished transaction is gone" if now in self.want else "the database: no state it ever had")
        return hurt

    @staticmethod
    def open(db, journal):
        with tempfile.TemporaryDirectory(prefix="cutc-") as d:
            for name, x in (("Test.db", db), ("Test.db-journal", journal)):
                if x is not None:
                    (Path(d) / name).write_bytes(x)
            con = sqlite3.connect(Path(d) / "Test.db", isolation_level=None)
            try:
                text = con.execute("PRAGMA integrity_check").fetchone()[0]
                return Sql.content(con) if text == "ok" else text.splitlines()[0][:60]
            except sqlite3.DatabaseError as e:
                return str(e)
            finally:
                con.close()


class Update(Files):
    """The real updater fills system B and asks for a try. Only the network is replaced, by C:/New"""
    buses, every = ["sata", "nvme", "usb"], 1

    def __init__(self):
        self.names = ["update"]

    def program(self):
        return st.COMMON + GUEST[GUEST.index("Bool StepDone"):GUEST.index("Bool GrowIt")] + WAIT + """sq_i=0;
#include "::/Home/UpdT"
sq_i=0;
StepDone(TRUE);
sq_i=UpdInstall;
if (!sq_i) CatPrint(so,"FAIL update: %s\\n",upd.err);
CatPrint(so,"END\\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
StepDone(sq_i);
;
"""

    def extra(self, c):
        """Put the new version on C, an older one into SystemB, and the changed updater into Home"""
        text = sv.run("mtype", "-i", c, "::/System/Update/Update.HC").decode("latin-1")
        i, j = text.index("Bool UpdLook()"), text.index("//================================ Files")
        text = text[:i] + """Bool UpdLook()
{
  U8 *b=FileRead("C:/New/List.TXT");
  Bool ok=UpdRead(b);
  MemCpy(upd.id,"NEWNEWNEWNEWNEWN",16);
  Free(b);
  if (!ok) UpdFail("The test's list");
  return ok;
}
U8 *UpdNew(CUpdRow *r)
{
  return MStrPrint("C:/New/%s",r->path);
}

""" + text[j:]
        for a, b in (("else if (ok=UpdPut(NULL,to,r))", "else if (ok=UpdPut(UpdNew(r),to,r))"),
                     ('UpdFetch("files/Kernel.BIN.C",0x400000,&size)', 'FileRead("C:/New/Kernel.BIN.C",&size)')):
            assert text.count(a) == 1, a
            text = text.replace(a, b)
        put = lambda name, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + name, data=data)
        put("Home/UpdT.HC", text.encode("latin-1"))
        with tempfile.TemporaryDirectory(dir=ROOT / "build", prefix="cutc-") as d:
            sv.run("mcopy", "-s", "-Q", "-n", "-i", c, "::/System", d)
            top = Path(d)
            rows = ["System/Compiler/Compiler.BIN.Z"]
            for part in ("Update", "StartUp", "Desktop", "Settings"):
                rows += sorted(str(x.relative_to(top)) for x in (top / "System" / part).iterdir() if x.is_file())
            self.a = {x: (top / x).read_bytes() for x in rows}
        kernel = sv.run("mtype", "-i", c, "::/Kernel.BIN.C")
        self.a["Kernel.BIN.C"] = kernel
        self.b, made = {}, set()

        def folder(name):
            for k in range(1, name.count("/") + 1):
                x = "/".join(name.split("/")[:k])
                if x not in made:
                    made.add(x)
                    sv.run("mmd", "-i", c, "::/" + x, ok=False)
        for i, x in enumerate(rows):
            data = self.a[x]
            if i % 5 == 4:          # Changed in the new version
                data = data[:len(data)//2] + b"//new" + data[len(data)//2:] + b"\n//%d\n" % i*9
                folder("New/" + x)
                put("New/" + x, data)
            self.b[x] = data
            old = "SystemB" + x[6:]
            if i % 3 == 0:          # B has an older one
                folder(old)
                put(old, b"old" + self.a[x][:3000])
        folder("SystemB/Gone/x")
        put("SystemB/Gone/Old.HC", b"no version has this any more" * 99)
        put("New/Kernel.BIN.C", kernel.replace(b"CALICOS-DEV-SATA", b"CALICOS-DEV-USB!"))
        self.b["Kernel.BIN.C"] = kernel

        def row(name, data):
            return (f'"{name}":{{"change":"","part":"","send":true,"sha256":"{hashlib.sha256(data).hexdigest()}",'
                    f'"size":{len(data)},"what":""}}')
        new = dict(self.b)
        new["Kernel.BIN.C"] = kernel.replace(b"CALICOS-DEV-SATA", b"CALICOS-DEV-USB!")
        put("New/List.TXT", ('{"base":null,"date":"2026-12-31","files":{' + ",".join(row(k, v) for k, v in sorted(new.items()))
                             + '},"format":"CalicOS-1","removed":{},"scope":"system","track":"development","version":"99.0.0"}\n').encode())

    def begin(self, base):
        self.v = Volume(base, sv.C)
        self.esp = volume(self.v.d, sv.ESP)
        self.last, self.turn, self.saw = None, 0, set()
        return self.v.d, None

    def check(self, top, done, soft):
        """The record each time. The files when the record has changed, when it asks for B, and every 15th time"""
        self.v.top = self.esp.top = top
        serial = int.from_bytes(self.v.sector(sv.C)[67:71], "little")
        pair = [self.v.sector(sv.C + x) for x in (sr.FIRST, sr.SECOND)]
        _, state = self.record(pair, serial)
        self.saw.add(state)
        hurt = ["the record is damaged"] if state == "damaged" else []
        if done and state != "B":
            hurt.append("the record: the update was finished and isn't asked for")
        self.turn += 1
        if state == self.last and state != "B" and self.turn % 15:
            return hurt
        self.last = state
        mine = {k: k for k in self.a}
        other = {(k.replace("System/", "SystemB/", 1) if "/" in k else "KernelB.BIN.C"): k for k in self.b}
        got, bad, little = self.v.look(lambda x: x in mine or x in other)
        soft.update(little.keys())
        hurt += list(bad)
        hurt += [f"{x}: system A is damaged" for x in mine if got.get(x) != (len(self.a[x]), self.a[x])]
        if state == "B":
            hurt += [f"{x}: the record asks for B, and this isn't right" for x, k in other.items()
                     if got.get(x) != (len(self.b[k]), self.b[k])]
            k, bad, _ = self.esp.look()
            hurt += list(bad)
            if k.get("KernelB.BIN.C", (0, b""))[1] != self.b["Kernel.BIN.C"]:
                hurt.append("the loader's KernelB: the record asks for B, and this isn't right")
        return hurt

    @staticmethod
    def record(pair, serial):
        which = sr.choose(pair, serial)
        if which == sr.DAMAGED:
            return which, "damaged"
        return which, "B" if sr.boot(pair, serial) & 3 == sr.B else "A"


def judge(base, log, marks, case, seed, flushes=True, card=False):
    """Returns (cuts, disks looked at, damage -> [times, first example], harmless, most sectors that waited)"""
    d, fill = case.begin(base)
    rng = random.Random(seed)
    waiting, bad, soft, disks, cuts, most, skip = [], {}, Counter(), 0, 0, 0, 0
    entries = pc.read_log(log, len(base))
    with log.open("rb") as f:
        for n in range(len(entries) + 1):
            if n:
                e = entries[n-1]
                if e.write:
                    f.seek(e.offset)
                    waiting.append((e.sector, f.read(e.blocks*512)))
                    if fill and e.sector <= fill[1] and e.sector + e.blocks > fill[0]:
                        bad.setdefault("Fill.BIN: written into", [0, f"write {n}"])[0] += 1
                if e.write and card and flushes:    # See SD in the text above
                    d[e.sector*512:(e.sector + e.blocks)*512] = waiting.pop()[1]
                if e.flags & pc.FUA and flushes:    # This write is down for good at once
                    if len(waiting) != 1:
                        raise ValueError("this test doesn't know such a write behind others that wait")
                    d[e.sector*512:(e.sector + e.blocks)*512] = waiting.pop()[1]
                if e.flags & pc.DISCARD:
                    raise ValueError("this test doesn't know discards")
                if e.flags & pc.FLUSH and (flushes or n <= marks[0]):
                    for sector, data in waiting:
                        d[sector*512:sector*512 + len(data)] = data
                    waiting = []
            if n < marks[0]:
                continue
            size = sum(len(w[1]) for w in waiting)//512
            most = max(most, size)
            skip += 1
            if (skip <= size//400 or skip < case.every) and n not in marks:     # With very much in memory, not each place
                continue
            skip = 0
            done = sum(m <= n for m in marks) - 1
            cuts += 1
            for how, top in parts(waiting, rng):
                disks += 1
                hurt = case.check(top, done, soft)
                name = case.names[done] if done < len(case.names) else "end"
                for h in hurt:
                    x = bad.setdefault(h, [0, f"cut after entry {n}, {how}, step {done}: {name}"])
                    x[0] += 1
                if hurt:
                    bad.setdefault("", [0, ""])[0] += 1
    return cuts, disks, bad, soft, most


def listen(path, log, marks, stop):
    """Each time the guest has finished a step, note how much is in the recording"""
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(0.5)
    while not stop.is_set():
        try:
            s.connect(str(path))
            break
        except OSError:
            time.sleep(0.1)
    while not stop.is_set():
        try:
            x = s.recv(1)
        except socket.timeout:
            continue
        except OSError:
            break
        if not x:
            break
        if x not in b"yn":
            continue        # The firmware talks on it too
        with log.open("rb") as f:
            f.seek(16)
            marks.append(int.from_bytes(f.read(8), "little"))
        s.sendall(b".")
    s.close()


def record(image, folder, bus, case, mdts=None):
    log = folder / "writes.log"
    own = isinstance(case, Update)      # There the disk with the system is the one to look at
    raw, c = st.boot_disk(image, folder, case.program().replace("PREPARE", IDE_ON if bus == "ide" else ""))
    case.extra(c)
    extra = raw if own else folder / "extra.raw"
    if own:
        mark = {"sata": b"CALICOS-DEV-SATA", "nvme": b"CALICOS-DEV-NVME", "usb": b"CALICOS-DEV-USB!"}[bus]
        raw.write_bytes(raw.read_bytes().replace(b"CALICOS-DEV-SATA", mark))
        for d in case.a, case.b:
            d["Kernel.BIN.C"] = d["Kernel.BIN.C"].replace(b"CALICOS-DEV-SATA", mark)
        (folder / "case.pkl").write_bytes(pickle.dumps((case.a, case.b)))
    else:
        make_disk(extra)
        if bus == "sd":     # A card's size must be a power of two. The table of the partition stays as it is
            with extra.open("ab") as f:
                f.truncate(64 << 20)
    args = pc.qemu_args(extra, folder / "top.qcow2", log, bus if bus in pc.DEVICES else "sata")
    if bus in OTHERS:
        args[-2:] = OTHERS[bus]
    if mdts is not None:
        args = [a + f",mdts={mdts}" if a.startswith("nvme,") else a for a in args]
    if own:
        boot = []
    elif bus == "ide":
        boot = ["-device", "ahci,id=ah", "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}",
                "-device", "ide-hd,drive=d,bus=ah.0,bootindex=1"]
    else:
        boot = st.sata(raw)
        args = [a.replace("bus=ide.0", "bus=ide.1") for a in args]
    with tempfile.TemporaryDirectory(prefix="cutc-") as short:      # The path of a socket must be short
        sock = Path(short) / "s"
        args += ["-chardev", f"socket,id=hs,path={sock},server=on,wait=off", "-device", "isa-serial,chardev=hs,iobase=0x3e8,irq=10"]
        marks, stop = [], threading.Event()
        t = threading.Thread(target=listen, args=(sock, log, marks, stop))
        t.start()

        def out(path):
            return sv.run("mtype", "-i", f"{path}@@{sv.C*512}", "::/Home/StOut.TXT", ok=False).decode("latin-1")
        try:
            text, said = st.vm(folder, boot + args, 400 if own else 200,
                               (lambda: "END\n" if len(marks) > 1 else "") if own else lambda: out(raw),
                               "pc" if bus == "ide" else "q35")
        finally:
            stop.set()
            t.join()
    if own:
        sv.run("qemu-img", "convert", "-O", "raw", folder / "top.qcow2", folder / "end.raw")
        text = out(folder / "end.raw")
        (folder / "end.raw").unlink()
    (folder / "out.txt").write_text(text)
    (folder / "marks.txt").write_text(" ".join(map(str, marks)))
    return text, marks


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("bus", nargs="*", default=[])
    p.add_argument("--sql", action="store_true")
    p.add_argument("--update", action="store_true")
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--seeds", type=int, default=1)
    p.add_argument("--keep", type=Path)
    p.add_argument("--mdts", type=int)
    p.add_argument("--log", type=Path)
    a = p.parse_args()
    fails, case = 0, (Sql if a.sql else Update if a.update else Files)()
    size, files = len(case.names), ("disk.raw" if a.update else "extra.raw")

    def say(ok, what):
        nonlocal fails
        fails += not ok
        print(("ok   " if ok else "FAIL ") + what, flush=True)
    (ROOT / "build").mkdir(exist_ok=True)
    for bus in a.bus or case.buses:
        with tempfile.TemporaryDirectory(dir=ROOT / "build", prefix="cutc-") as d:
            folder = Path(d)
            t = time.time()
            if a.log:
                folder = a.log / bus
                text, marks = (folder / "out.txt").read_text(), list(map(int, (folder / "marks.txt").read_text().split()))
            else:
                text, marks = record(a.image.resolve(), folder, bus, case, a.mdts)
            print(f"== {bus}, recorded in {time.time()-t:.0f} s")
            for line in text.splitlines():
                if line.startswith("FAIL"):
                    say(False, line[5:])
            whole = "END\n" in text and len(marks) == size + 1
            say(whole, f"CalicOS did all {size} steps" + ("" if whole else f", or not: {len(marks)} marks, {text[-200:]!r}"))
            if a.keep:
                (a.keep / bus).mkdir(parents=True, exist_ok=True)
                for name in (files, "writes.log", "out.txt", "marks.txt") + (("case.pkl",) if a.update else ()):
                    shutil.copy(folder / name, a.keep / bus / name)
            if not whole:
                continue
            if a.update:
                case.a, case.b = pickle.loads((folder / "case.pkl").read_bytes())
            base, log = (folder / files).read_bytes(), folder / "writes.log"
            entries = pc.read_log(log, len(base))[marks[0]:]
            flushes, fua = (sum(bool(e.flags & x) for e in entries) for x in (pc.FLUSH, pc.FUA))
            print(f"     {sum(bool(e.write) for e in entries)} writes, {flushes} flushes" + (f", {fua} writes for good at once" if fua else ""), flush=True)
            for seed in range(a.seed, a.seed + a.seeds):
                t = time.time()
                cuts, disks, bad, soft, most = judge(base, log, marks, case, seed, card=bus == "sd")
                hurt = bad.pop("", [0])[0]
                say(not bad, f"{cuts} places to cut the power, {disks} disks, {hurt} damaged; at most {most} sectors waited in the disk's memory (seed {seed})")
                for h, (n, first) in sorted(bad.items(), key=lambda x: -x[1][0])[:12]:
                    print(f"       {n} x {h}. First: {first}")
                if len(bad) > 12:
                    print(f"       and {len(bad) - 12} more kinds")
                print("     harmless: " + (", ".join(f"{n} x {h}" for h, n in soft.items()) or "nothing") + f" ({time.time()-t:.0f} s)")
                if a.update:
                    say(case.saw == {"A", "B"}, f"the record asked for {' and '.join(sorted(case.saw))}")
            if flushes + fua:
                t = time.time()
                cuts, disks, bad, _, _ = judge(base, log, marks, case, a.seed, False)
                hurt = bad.pop("", [0])[0]
                say(hurt > 0, f"the same writes as if nothing was flushed: {hurt} of {disks} disks damaged, so the test sees it ({time.time()-t:.0f} s)")
    print(f"{fails} failed")
    return fails > 0


if __name__ == "__main__":
    sys.exit(main())

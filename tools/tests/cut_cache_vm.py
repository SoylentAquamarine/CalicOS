#!/usr/bin/env python3
"""Are files safe when a disk loses its memory? python3 -B tools/tests/cut_cache_vm.py build/calicos-REV.raw [sata] [nvme] [ide] [usb]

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

At the end the same writes are judged as if no flush had been there. That must do damage, else the test is blind.
--seed N: lose other parts. --keep DIR: keep the recording. --log DIR: judge a recording again, without QEMU.
"""
import argparse
import random
import shutil
import socket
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
from tools.tests import power_cut as pc, slot_vm as sv, storage_vm as st  # noqa: E402

AT, MB, ROOM = 2048, 40, 3400    # The volume, and the clusters (of 512 bytes) that stay free beside Fill.BIN

GUEST = st.COMMON + r'''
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
    s += [("copy", "Finished/Small4.TXT", "Last3.DAT"), ("del", "Last*.DAT"), ("put", "Loop1.DAT", 512, 8)]
    return s


def guest(s):
    def n(x):
        return f'N(dl,"{x}")'
    call = {"dir": lambda a: f"DirMk({n(a)})", "put": lambda a, size, seed: f"Put({n(a)},{size},{seed})||!{size}",
            "copy": lambda a, b: f"Cp({n(a)},{n(b)})", "move": lambda a, b: f"FileMove({n(a)},{n(b)})",
            "grow": lambda a, x, y, seed: f"GrowIt({n(a)},{x},{y},{seed})", "del": lambda a: f"Del({n(a)},FALSE,FALSE,FALSE)>0",
            "tree": lambda a: f"DelTree({n(a)})>0"}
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
    def __init__(self, data):
        self.d = bytearray(data)
        self.top = {}
        b = self.sector(AT)
        self.fat = AT + int.from_bytes(b[14:16], "little")
        self.span = int.from_bytes(b[36:40], "little")
        self.data = self.fat + 2*self.span
        self.end = 2 + AT + MB*2048 - self.data
        self.info = AT + int.from_bytes(b[48:50], "little")
        self.root = int.from_bytes(b[44:48], "little")
        self.fill = None

    def sector(self, n):
        x = self.top.get(n)
        return x if x is not None else bytes(self.d[n*512:n*512 + 512])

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
        first, last = self.fill
        for s in range(self.span):
            if self.edge[0] <= s < self.edge[1]:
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
            if self.fill:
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
        for n, c in enumerate(self.chain(c, path or "the root", seen, bad, mates)):
            block = self.sector(self.data + c - 2)
            for i in range(0, 512, 32):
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
                self.places[name] = (self.data + c - 2 - AT, i//32), mark, first
                out.append((name, first, size))
        return out

    places = {}

    def look(self):
        """(name -> "dir" or (size, content), serious damage, harmless damage)"""
        bad, soft, seen, got = Counter(), Counter(), {}, {}
        self.places = {}
        self.links_now = self.table()
        if self.links_now is None:
            return {}, Counter({"Fill.BIN: a link changed": 1}), soft
        if self.sector(self.info)[:4] != b"RRaA" or self.sector(self.info)[484:488] != b"rrAa":
            bad["FSInfo is broken"] += 1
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
                need = (size + 511)//512
                if len(chain) < need:
                    bad[f"{name}: its chain is too short"] += 1
                if len(chain) > need:
                    soft["a chain longer than its file"] += 1
                got[name] = size, b"".join([self.sector(self.data + c - 2) for c in chain[:need]])[:size]
        if any(c not in seen for c in self.links_now):
            soft["lost clusters"] += 1
        return got, bad, soft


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


def judge(base, log, marks, s, seed, flushes=True):
    """Returns (cuts, disks looked at, damage -> [times, first example], harmless, most sectors that waited)"""
    v = Volume(base)
    v.find_fill()
    low, high = (v.data + c - 2 for c in v.fill)
    want = states(s)
    rng = random.Random(seed)
    waiting, bad, soft, disks, cuts, most, skip = [], {}, Counter(), 0, 0, 0, 0
    entries = pc.read_log(log, len(base))
    with log.open("rb") as f:
        for n in range(marks[0], len(entries) + 1):
            if n > marks[0]:
                e = entries[n-1]
                if e.write:
                    f.seek(e.offset)
                    waiting.append((e.sector, f.read(e.blocks*512)))
                    if e.sector <= high and e.sector + e.blocks > low:
                        bad.setdefault("Fill.BIN: written into", [0, f"write {n}"])[0] += 1
                if e.flags & pc.FUA:
                    raise ValueError("this test doesn't know writes with FUA")
                if e.flags & pc.DISCARD:
                    raise ValueError("this test doesn't know discards")
                if e.flags & pc.FLUSH and flushes:
                    for sector, data in waiting:
                        v.d[sector*512:sector*512 + len(data)] = data
                    waiting = []
            size = sum(len(w[1]) for w in waiting)//512
            most = max(most, size)
            skip += 1
            if skip <= size//400 and n not in marks:     # With very much in memory, not each place
                continue
            skip = 0
            done = sum(m <= n for m in marks) - 1
            step = s[done] if done < len(s) else None
            cuts += 1
            for how, top in parts(waiting, rng):
                disks += 1
                v.top = top
                got, hurt, little = v.look()
                hurt = list(hurt) + list(compare(got, want[done], want[min(done + 1, len(s))], step, little))
                soft.update(little.keys())
                for h in hurt:
                    x = bad.setdefault(h, [0, f"cut after entry {n}, {how}, step {done}: {' '.join(map(str, step or ['end']))}"])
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


def record(image, folder, bus, s):
    extra, log = folder / "extra.raw", folder / "writes.log"
    make_disk(extra)
    raw, c = st.boot_disk(image, folder, GUEST.replace("PREPARE", IDE_ON if bus == "ide" else "").replace("STEPS", guest(s)))
    args = pc.qemu_args(extra, folder / "top.qcow2", log, "sata" if bus == "ide" else bus)
    if bus == "ide":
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
        try:
            text, said = st.vm(folder, boot + args, 200,
                               lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"),
                               "pc" if bus == "ide" else "q35")
        finally:
            stop.set()
            t.join()
    (folder / "out.txt").write_text(text)
    (folder / "marks.txt").write_text(" ".join(map(str, marks)))
    return text, marks


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("bus", nargs="*", default=[])
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--keep", type=Path)
    p.add_argument("--log", type=Path)
    a = p.parse_args()
    fails, s = 0, steps()

    def say(ok, what):
        nonlocal fails
        fails += not ok
        print(("ok   " if ok else "FAIL ") + what, flush=True)
    (ROOT / "build").mkdir(exist_ok=True)
    for bus in a.bus or ["sata", "nvme", "ide"]:
        with tempfile.TemporaryDirectory(dir=ROOT / "build", prefix="cutc-") as d:
            folder = Path(d)
            t = time.time()
            if a.log:
                folder = a.log / bus
                text, marks = (folder / "out.txt").read_text(), list(map(int, (folder / "marks.txt").read_text().split()))
            else:
                text, marks = record(a.image.resolve(), folder, bus, s)
            print(f"== {bus}, recorded in {time.time()-t:.0f} s")
            for line in text.splitlines():
                if line.startswith("FAIL"):
                    say(False, line[5:])
            whole = "END\n" in text and len(marks) == len(s) + 1
            say(whole, f"CalicOS did all {len(s)} steps" + ("" if whole else f", or not: {len(marks)} marks, {text[-200:]!r}"))
            if a.keep:
                (a.keep / bus).mkdir(parents=True, exist_ok=True)
                for name in ("extra.raw", "writes.log", "out.txt", "marks.txt"):
                    shutil.copy(folder / name, a.keep / bus / name)
            if not whole:
                continue
            base, log = (folder / "extra.raw").read_bytes(), folder / "writes.log"
            entries = pc.read_log(log, len(base))[marks[0]:]
            flushes = sum(bool(e.flags & pc.FLUSH) for e in entries)
            print(f"     {sum(bool(e.write) for e in entries)} writes, {flushes} flushes")
            t = time.time()
            cuts, disks, bad, soft, most = judge(base, log, marks, s, a.seed)
            hurt = bad.pop("", [0])[0]
            say(not bad, f"{cuts} places to cut the power, {disks} disks, {hurt} damaged; at most {most} sectors waited in the disk's memory")
            for h, (n, first) in sorted(bad.items(), key=lambda x: -x[1][0])[:12]:
                print(f"       {n} x {h}. First: {first}")
            if len(bad) > 12:
                print(f"       and {len(bad) - 12} more kinds")
            print("     harmless: " + (", ".join(f"{n} x {h}" for h, n in soft.items()) or "nothing") + f" ({time.time()-t:.0f} s)")
            if flushes:
                t = time.time()
                cuts, disks, bad, _, _ = judge(base, log, marks, s, a.seed, False)
                hurt = bad.pop("", [0])[0]
                say(hurt > 0, f"the same writes as if nothing was flushed: {hurt} of {disks} disks damaged, so the test sees it ({time.time()-t:.0f} s)")
    print(f"{fails} failed")
    return fails > 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Fixtures for DiskCheck (src/System/Adam/ABlkDev/DiskCheck.HC): clean and damaged FAT12,
FAT16 and FAT32 volumes, each kind of damage once per width.

  python3 -B -m unittest tools.tests.test_diskcheck       # check the fixtures with fsck.fat
  python3 -B tools/tests/test_diskcheck.py --make DIR     # also write them for QEMU

--make writes DIR/diskcheck.img (one MBR partition holding the volumes back to back),
DIR/cases.txt and DIR/DiskCheckTest.HC. See tools/tests/DISKCHECK.md.
Needs mtools and dosfstools."""
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

START = 2048            # first sector of the partition
STRIDE = 69632          # sectors per volume slot (34 MB)
SIZES = {12: (2880, 1), 16: (32768, 4), 32: (STRIDE, 1)}  # sectors, sectors per cluster


class Vol:
    """A FAT volume held in memory, with just enough parsing to damage it."""

    def __init__(self, bits, data):
        self.bits, self.d = bits, bytearray(data)
        self.spc = self.d[13]
        self.res, self.copies = self.u16(14), self.d[16]
        self.nroot = self.u16(17)
        total = self.u16(19) or self.u32(32)
        self.fsec = self.u16(22) or self.u32(36)
        self.root_off = (self.res + self.copies * self.fsec) * 512
        self.data_off = self.root_off + (self.nroot + 15) // 16 * 512
        self.count = (total - self.data_off // 512) // self.spc
        self.limit = self.count + 2
        self.bpc = self.spc * 512
        self.mask = {12: 0xFFF, 16: 0xFFFF, 32: 0x0FFFFFFF}[bits]
        self.eoc, self.bad = self.mask, self.mask - 8

    def u16(self, p):
        return struct.unpack_from("<H", self.d, p)[0]

    def u32(self, p):
        return struct.unpack_from("<I", self.d, p)[0]

    def p16(self, p, v):
        struct.pack_into("<H", self.d, p, v)

    def p32(self, p, v):
        struct.pack_into("<I", self.d, p, v)

    def fat(self, c, copy=0):
        base = (self.res + copy * self.fsec) * 512
        if self.bits == 32:
            return self.u32(base + 4 * c) & self.mask
        if self.bits == 16:
            return self.u16(base + 2 * c)
        v = self.u16(base + c * 3 // 2)
        return v >> 4 if c & 1 else v & 0xFFF

    def setfat(self, c, val, copy=None):
        for n in range(self.copies) if copy is None else (copy,):
            base = (self.res + n * self.fsec) * 512
            if self.bits == 32:
                self.p32(base + 4 * c, val)
            elif self.bits == 16:
                self.p16(base + 2 * c, val)
            else:
                p = base + c * 3 // 2
                v = self.u16(p)
                v = (v & 0x000F) | val << 4 if c & 1 else (v & 0xF000) | val
                self.p16(p, v)

    def chain(self, c):
        out = []
        while 2 <= c < self.limit and c not in out:
            out.append(c)
            c = self.fat(c)
        return out

    def clus_off(self, c):
        return self.data_off + (c - 2) * self.bpc

    def first(self, p):
        c = self.u16(p + 26)
        return c | self.u16(p + 20) << 16 if self.bits == 32 else c

    def set_first(self, p, c):
        self.p16(p + 26, c & 0xFFFF)
        self.p16(p + 20, c >> 16)

    def slots(self, clus=None):
        """Offsets of the 32-byte slots of a directory (None: the root)."""
        if clus is None and self.bits != 32:
            return range(self.root_off, self.data_off, 32)
        clus = self.u32(44) if clus is None else clus
        return [self.clus_off(c) + i for c in self.chain(clus) for i in range(0, self.bpc, 32)]

    def find(self, path):
        """(offset of the short entry, offsets of its long-name slots) of a path."""
        clus, parts = None, path.split("/")
        for n, want in enumerate(parts):
            lfn, long = [], ""
            for p in self.slots(clus):
                e = self.d[p:p + 32]
                if not e[0]:
                    break
                if e[0] == 0xE5:
                    lfn, long = [], ""
                elif e[11] == 0x0F:
                    lfn.append(p)
                    text = (e[1:11] + e[14:26] + e[28:32]).decode("utf-16le")
                    long = text.split("\0")[0] + long
                else:
                    short = e[:8].decode("latin1").rstrip()
                    ext = e[8:11].decode("latin1").rstrip()
                    short += "." + ext if ext else ""
                    if want.lower() in (long.lower(), short.lower()):
                        break
                    lfn, long = [], ""
            else:
                raise KeyError(path)
            if n == len(parts) - 1:
                return p, lfn
            clus = self.first(p)

    def dirclus(self, path):
        return self.first(self.find(path)[0])


def build(bits, tmp):
    """A clean volume made by mkfs.fat and filled by mtools."""
    sectors, spc = SIZES[bits]
    img = tmp / ("base%d.img" % bits)
    subprocess.run(["mkfs.fat", "-F", str(bits), "-s", str(spc), "-n", "CHECK", "-C", str(img),
                    str(sectors // 2)], check=True, stdout=subprocess.DEVNULL)
    bpc = spc * 512

    def mc(*args):
        subprocess.run([args[0], "-i", str(img), *args[1:]], check=True,
                       env={"MTOOLS_SKIP_CHECK": "1", "PATH": "/usr/bin:/bin"})

    def put(name, size):
        f = tmp / "payload"
        f.write_bytes(bytes(i % 251 for i in range(size)))
        mc("mcopy", str(f), "::/" + name)

    put("a.bin", 5 * bpc - 100)         # five clusters
    put("b.bin", 3 * bpc)               # exactly three
    put("empty.txt", 0)
    put("A rather long file name.txt", 0)
    put("Another long name here.dat", 700)
    mc("mmd", "::/subdir", "::/subdir/deeper", "::/big")
    put("subdir/c.bin", 2 * bpc + 1)
    put("subdir/deeper/d.txt", 10)
    for i in range(60):                 # a directory of several clusters
        put("big/Long file number %02d.txt" % i, 0)
    path = "big"
    for i in range(8):                  # nesting
        path += "/level%d" % i
        mc("mmd", "::/" + path)
    return img.read_bytes()


def free_run(v, n):
    for c in range(v.limit - n - 1, 2, -1):
        if not any(v.fat(c + i) for i in range(n)):
            return c
    raise RuntimeError("no free clusters")


def a_chain(v):
    return v.chain(v.first(v.find("a.bin")[0]))


def d_fatcopy(v):
    v.setfat(free_run(v, 1), v.eoc, copy=1)


def d_range(v):
    v.setfat(a_chain(v)[1], v.limit + 3)


def d_freelink(v):
    v.setfat(a_chain(v)[2], 0)


def d_badclus(v):
    v.setfat(a_chain(v)[1], v.bad)


def d_firstclus(v):
    v.set_first(v.find("b.bin")[0], v.limit + 9)


def d_loop(v):
    c = a_chain(v)
    v.setfat(c[-1], c[0])


def d_cross(v):
    v.set_first(v.find("b.bin")[0], a_chain(v)[2])


def d_lost(v):
    c = free_run(v, 3)
    v.setfat(c, c + 1)
    v.setfat(c + 1, c + 2)
    v.setfat(c + 2, v.eoc)


def d_lostring(v):
    c = free_run(v, 2)
    v.setfat(c, c + 1)
    v.setfat(c + 1, c)


def d_sizebig(v):
    p = v.find("a.bin")[0]
    v.p32(p + 28, v.u32(p + 28) + 3 * v.bpc)


def d_sizesmall(v):
    v.p32(v.find("a.bin")[0] + 28, v.bpc)


def d_sizenoclus(v):
    v.p32(v.find("empty.txt")[0] + 28, 100)


def d_dirsize(v):
    v.p32(v.find("subdir")[0] + 28, 512)


def d_dot(v):
    v.set_first(v.clus_off(v.dirclus("subdir")), v.dirclus("big"))


def d_dotdot(v):
    v.set_first(v.clus_off(v.dirclus("subdir/deeper")) + 32, v.dirclus("big"))


def d_dotgone(v):
    v.d[v.clus_off(v.dirclus("subdir"))] = 0xE5


def d_lfnsum(v):
    p = v.find("A rather long file name.txt")[0]
    v.d[p] = ord("Z")                   # the short name no longer matches the checksum


def d_lfnorder(v):
    lfn = v.find("A rather long file name.txt")[1]
    v.d[lfn[1]] = 7


def d_lfnorphan(v):
    v.d[v.find("A rather long file name.txt")[0]] = 0xE5


def d_lfnheadless(v):
    lfn = v.find("A rather long file name.txt")[1]
    v.d[lfn[0]] = 0xE5


def d_dirloop(v):
    v.set_first(v.find("subdir/deeper")[0], v.dirclus("subdir"))


def set_free_count(v, wrong_by=0):
    """FAT32: make FSInfo agree with the FAT (or be off by wrong_by)."""
    free = sum(1 for c in range(2, v.limit) if not v.fat(c))
    v.p32(v.u16(48) * 512 + 488, free + wrong_by)


def d_freecount(v):
    set_free_count(v, 7)


def d_fsinfosig(v):
    v.d[v.u16(48) * 512] = 0


def d_bootsect(v):
    v.p16(11, 513)


# name: (damage, problems DiskCheck must report, text one of them must contain,
#        does fsck.fat -n see it: True/False)
CASES = {
    "clean": (None, 0, "No problems found", False),
    "fatcopy": (d_fatcopy, 1, "FAT copies differ in 1 entries", True),
    "range": (d_range, 2, "links to invalid cluster", True),
    "freelink": (d_freelink, 2, "in use but marked free", True),
    "badclus": (d_badclus, 2, "is marked bad", True),
    "firstclus": (d_firstclus, 2, "b.bin: first cluster", True),
    "loop": (d_loop, 1, "loops back", True),
    "cross": (d_cross, 2, "belongs first to", True),
    "lost": (d_lost, 1, "3 lost clusters in 1 chains", True),
    "lostring": (d_lostring, 1, "2 lost clusters in 1 chains", True),
    "sizebig": (d_sizebig, 1, "chain has 5", True),
    "sizesmall": (d_sizesmall, 1, "needs 1 clusters, chain has 5", True),
    "sizenoclus": (d_sizenoclus, 1, "size 100 but no clusters", True),
    "dirsize": (d_dirsize, 1, "directory has a size of 512", True),
    "dot": (d_dot, 1, "'.' points to cluster", True),
    "dotdot": (d_dotdot, 1, "'..' points to cluster", True),
    "dotgone": (d_dotgone, 1, "'.' entry is missing", True),
    "lfnsum": (d_lfnsum, 1, "checksum does not match", True),
    "lfnorder": (d_lfnorder, 1, "out of order or damaged", True),
    "lfnorphan": (d_lfnorphan, 1, "without its short entry", True),
    "lfnheadless": (d_lfnheadless, 1, "first part missing", True),
    "dirloop": (d_dirloop, 3, "cross-linked", True),
    "freecount": (d_freecount, 1, "FSInfo free count", True),
    "fsinfosig": (d_fsinfosig, 1, "bad signature", True),
    "bootsect": (d_bootsect, 1, "not a valid FAT volume", True),
}


def fixtures(tmp):
    """Yields (name, bits, bytes)."""
    for bits in (12, 16, 32):
        base = build(bits, tmp)
        for name, case in CASES.items():
            if bits != 32 and name.startswith(("freecount", "fsinfo")):
                continue
            v = Vol(bits, base)
            if case[0]:
                case[0](v)
                # One kind of damage per volume: keep the free count right unless
                # the free count or FSInfo itself is what is being damaged.
                if bits == 32 and name not in ("freecount", "fsinfosig", "bootsect"):
                    set_free_count(v)
            yield name, bits, bytes(v.d)


def fsck(data, tmp):
    """(found something, output) of fsck.fat -n."""
    f = tmp / "fsck.img"
    f.write_bytes(data)
    r = subprocess.run(["fsck.fat", "-n", str(f)], capture_output=True, text=True)
    out = r.stdout + r.stderr
    # Several findings are only printed ("Not auto-correcting") with exit status 0, so
    # anything beyond the version line and the closing summary counts.
    said = [x for x in out.splitlines()
            if x and not x.startswith("fsck.fat ") and not x.startswith(str(f) + ":")]
    return r.returncode != 0 or bool(said), out


GUEST = r'''//Generated by tools/tests/test_diskcheck.py. Runs as C:/Temp/SelfBuild.HC at start-up:
//every case is one volume on the test disk, reached by moving the drive's offset.

U0 DtSerial(U8 *s)
{
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
}

U0 DtOut(U8 *fmt,...)
{
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  DtSerial(s);
  Free(s);
}

U0 DtCase(U8 *name,U8 let,I64 esc=FALSE)
{//Run one check and send what it printed, its result and the time to COM1.
  U8 *text;
  I64 r,size,w=blkdev.write_cnt;
  F64 t=tS;
  DocClear;
  if (esc)
    Msg(MSG_KEY_DOWN,CH_ESC,0);
  r=DiskCheck(let);
  text=DocSave(DocPut,&size);
  DtOut("\nCASE %s\n",name);
  DtSerial(text);
  DtOut("\nRESULT %s %d writes %d ms %d\n",name,r,blkdev.write_cnt-w,
	ToI64((tS-t)*1000));
  Free(text);
}

U0 DtRun()
{
  I64 i,let=0,old_off,old_size,free0,free1;
  U8 *b;
  CDrv *dv;
  DtOut("DT-START\n");
  for (i='E';i<='L' && !let;i++)
    if ((dv=Let2Drv(i,FALSE)) && dv->drv_offset==@START@ && dv->size==@SPAN@)
      let=i;
  DtOut("DT-DRIVE %d\n",let);
  if (let) {
    dv=Let2Drv(let);
    old_off=dv->drv_offset;
    old_size=dv->size;
    DtCase("mounted",let);
@CALLS@
    dv->drv_offset=old_off;
    dv->size=old_size;
    //Memory: many runs must not leak. Compare the task heap around them.
    DtCase("warmup",let);
    free0=Fs->data_heap->used_u8s;
    for (i=0;i<20;i++) {
      DocClear;
      DiskCheck(let);
    }
    DocClear;
    free1=Fs->data_heap->used_u8s;
    DtOut("\nDT-HEAP %d %d\n",free0,free1);
  }
  DtCase("boot-C",'C');
  DtCase("boot-D",'D');
  //What this kernel's own writes leave behind on the system drive: compare with boot-C.
  b=CAlloc(20000);
  DirMk("C:/DtDir");
  DirMk("C:/DtDir/Inner");
  FileWrite("C:/DtDir/A long file name here.txt",b,5000);
  FileWrite("C:/DtDir/Inner/x.bin",b,9000);
  DtCase("write-new",'C');
  FileWrite("C:/DtDir/A long file name here.txt",b,100);
  FileWrite("C:/DtDir/Inner/x.bin",b,20000);
  DtCase("write-over",'C');
  Del("C:/DtDir/Inner/x.bin");
  Del("C:/DtDir/A long file name here.txt");
  DtCase("write-del",'C');
  DtCase("esc",'C',TRUE);
  DtCase("ramdrive",'B');
  DtCase("nodrive",'K');
  DtOut("DT-DONE\n");
}

DtRun;
'''


def make(out):
    out.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as t:
        tmp = Path(t)
        vols = list(fixtures(tmp))
        span = len(vols) * STRIDE
        calls, lines = [], []
        with open(out / "diskcheck.img", "wb") as disk:
            mbr = bytearray(512)
            struct.pack_into("<BBBBBBBBII", mbr, 446, 0, 0xFE, 0xFF, 0xFF, 6, 0xFE, 0xFF, 0xFF,
                             START, span)
            mbr[510:512] = b"\x55\xaa"
            disk.write(mbr)
            for n, (name, bits, data) in enumerate(vols):
                disk.seek((START + n * STRIDE) * 512)
                disk.write(data)
                calls.append('    dv->drv_offset=%d; dv->size=%d; DtCase("%s-%d",let);'
                             % (START + n * STRIDE, len(data) // 512, name, bits))
                _, want, text, _ = CASES[name]
                seen, log = fsck(data, tmp)
                (out / ("fsck-%s-%d.txt" % (name, bits))).write_text(log)
                lines.append("%s-%d\t%d\t%s\t%d" % (name, bits, want, text, seen))
            disk.truncate((START + span) * 512)
    (out / "cases.txt").write_text("\n".join(lines) + "\n")
    (out / "DiskCheckTest.HC").write_text(GUEST.replace("@START@", str(START))
                                          .replace("@SPAN@", str(span))
                                          .replace("@CALLS@", "\n".join(calls)))
    print(len(vols), "volumes in", out)


def report(out, serial):
    """Compare a run's serial output with cases.txt. Returns the number of failures."""
    text = Path(serial).read_text(errors="replace").replace("\r", "")
    bad = 0
    for line in (out / "cases.txt").read_text().splitlines():
        name, want, needle, seen = line.split("\t")
        try:
            body = text.split("\nCASE %s\n" % name, 1)[1]
            body, tail = body.split("\nRESULT %s " % name, 1)
            got, _, writes, _, ms = tail.split("\n")[0].split()
        except (IndexError, ValueError):
            print("MISSING", name)
            bad += 1
            continue
        ok = int(got) == int(want) and needle in body and writes == "0"
        bad += not ok
        print("%-4s %-15s problems %s (want %s) writes %s %s ms, fsck.fat %s"
              % ("ok" if ok else "FAIL", name, got, want, writes, ms,
                 "reports it" if seen == "1" else "silent"))
        if not ok:
            print(body)
    return bad


@unittest.skipUnless(all(shutil.which(c) for c in ("mcopy", "mmd", "mkfs.fat", "fsck.fat")),
                     "needs mtools and dosfstools")
class Fixtures(unittest.TestCase):
    def test_fsck_agrees(self):
        with tempfile.TemporaryDirectory() as t:
            tmp = Path(t)
            for name, bits, data in fixtures(tmp):
                with self.subTest(name=name, bits=bits):
                    seen, log = fsck(data, tmp)
                    self.assertEqual(seen, CASES[name][3], log)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--make":
        make(Path(sys.argv[2]))
    elif len(sys.argv) == 4 and sys.argv[1] == "--report":
        sys.exit(report(Path(sys.argv[2]), sys.argv[3]) != 0)
    else:
        unittest.main()

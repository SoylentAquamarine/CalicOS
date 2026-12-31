#!/usr/bin/env python3
"""Atari disk images in CalicOS (Programs/OldDisks): python3 -B tools/tests/old_disks_vm.py build/calicos-REV.raw

Makes disks here, copies them to Documents in CalicOS, and compares every file. Then opens damaged ones, which
must never crash. The disks and the BASIC program are written from the same descriptions as the reader, so a
misunderstanding of the format would not show: real disks have to be tried too. About a minute.
"""
import random
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
FUZZ = 400


class Disk:
    """A DOS 2 disk. my: MyDOS links of 16 bits."""

    def __init__(self, ss=128, secs=720, my=False, full3=False):
        self.ss, self.secs, self.my, self.full3 = ss, secs, my, full3
        self.sec = {n: bytearray(ss) for n in range(1, secs + 1)}
        last = secs if my else min(secs, 1023)  # 10 bits for a link
        self.free = [n for n in range(4, last + 1) if not 360 <= n <= 368]
        self.used = {}
        self.sec[360][0] = 3 if my else 2

    def entry(self, folder, flag, count, start, name, ext):
        i = self.used.get(folder, 0)
        self.used[folder] = i + 1
        e = bytes([flag, count & 255, count >> 8, start & 255, start >> 8]) + name.ljust(8) + ext.ljust(3)
        self.sec[folder + i // 8][i % 8 * 16:i % 8 * 16 + 16] = e
        return i

    def folder(self, parent, name):
        start = next(n for n in self.free if all(n + k in self.free for k in range(8)))
        self.free = [n for n in self.free if not start <= n < start + 8]
        self.entry(parent, 0x10, 8, start, name, b"")
        return start

    def file(self, name, ext, data, folder=361, flag=None, scatter=None):
        room = self.ss - 3
        parts = [data[i:i + room] for i in range(0, len(data), room)] or [b""]
        chain = scatter.sample(self.free, len(parts)) if scatter else self.free[:len(parts)]
        self.free = [n for n in self.free if n not in chain]
        flag = (0x46 if self.my else 0x42) if flag is None else flag
        num = self.entry(folder, flag, len(parts), chain[0], name, ext)
        for k, (n, part) in enumerate(zip(chain, parts)):
            link = chain[k + 1] if k + 1 < len(chain) else 0
            s = self.sec[n]
            s[:len(part)] = part
            s[-3] = link >> 8 if flag & 4 else num << 2 | link >> 8
            s[-2], s[-1] = link & 255, len(part)
        return chain

    def atr(self, header=True):
        body = b"".join(bytes(self.sec[n][:128 if self.ss == 256 and n <= 3 and not self.full3 else self.ss])
                        for n in range(1, self.secs + 1))
        size = len(body) // 16
        head = bytes([0x96, 2, size & 255, size >> 8 & 255, self.ss & 255, self.ss >> 8, size >> 16]) + bytes(9)
        return (head if header else b"") + body


def basic():
    """10 REM HI / 20 DIM A$(20),B(5) / ... tokenized, and its listing."""
    def num(exp, digits):
        return bytes([0x0E, exp]) + bytes.fromhex(digits)
    comma, dollar_par, par, close = b"\x12", b"\x37", b"\x38", b"\x2C"
    a, b, i = b"\x80", b"\x81", b"\x82"
    lines = [
        (10, [bytes([0]) + b"HI, THERE: A$=1\x9b"], "10 REM HI, THERE: A$=1"),
        (20, [bytes([20]) + a + b"\x3B" + num(0x40, "2000000000") + close + comma + b + b"\x39" +
              num(0x40, "0500000000") + close + b"\x16"], "20 DIM A$(20),B(5)"),
        (30, [bytes([54]) + a + b"\x2E\x0F\x05HELLO\x14", bytes([8]) + i + b"\x2D" + num(0x40, "0100000000") + b"\x19" +
              num(0x41, "0120000000") + b"\x1A" + num(0x3F, "5000000000") + b"\x16"],
         '30 A$="HELLO":FOR I=1 TO 120 STEP 0.5'),
        (40, [bytes([32]) + a + b"\x15" + b + par + i + close + b"\x15\x3E\x3A" + num(0x40, "6500000000") + close +
              b"\x16"], "40 PRINT A$;B(I);CHR$(65)"),
        (50, [bytes([7]) + i + b"\x21" + num(0x3E, "0314000000") + b"\x2A" + i + b"\x20" + num(0x46, "0100000000") +
              b"\x1B" + num(0x40, "4000000000") + b"\x16"], "50 IF I>3.14E-04 AND I<1E+12 THEN 40"),
        (60, [bytes([9]) + i + b"\x14", bytes([1]) + b"1,2,\"X$\"\x9b"], '60 NEXT I:DATA 1,2,"X$"'),
        (70, [bytes([31]) + num(0x41, "0710000000") + comma + b"\x36" + num(0x40, "0100000000") + b"\x16"],
         "70 POKE 710,-1"),
        (32768, [bytes([25]) + b"\x0F\x03D:X\x16"], None)]
    names = b"A\xA4" + b"B\xA8" + b"\xC9"
    names_len = len(names) + 1
    table = b""
    for number, stmts, _ in lines:
        body, pos = b"", 3
        for s in stmts:
            pos += 1 + len(s)
            body += bytes([pos]) + s
        table += bytes([number & 255, number >> 8, pos]) + body
    vntp, values = 0x100, 3 * 8
    vvtp = vntp + names_len
    stmtab = vvtp + values
    stmcur = stmtab + len(table) - len(body) - 3
    words = [0, vntp, vvtp - 1, vvtp, stmtab, stmcur, stmtab + len(table)]
    data = b"".join(w.to_bytes(2, "little") for w in words) + names + b"\0" + bytes(values) + table
    return data, "".join(t + "\n" for _, _, t in lines if t).encode()


def make():
    """Images by name, the files each must give, and words its lines in the list must hold."""
    r, images, want, said = random.Random(20), {}, {}, []
    bas, listing = basic()
    text = b"DEAR STEVE,\x9bA$ and $$ COST $5\x9b\x7fTAB\x9b" * 9
    plain = text.replace(b"\x9b", b"\n").replace(b"\x7f", b"\t")
    blob = bytes(r.randrange(256) for _ in range(9000))

    def add(name, disk, files, header=True):
        images[name] = disk.atr(header)
        want[name.rsplit(".", 1)[0]] = files

    d = Disk()
    d.file(b"HELLO", b"BAS", bas)
    d.file(b"LETTER", b"", text)
    d.file(b"GONE", b"TXT", text, flag=0x80)
    d.file(b"DATA1", b"DAT", blob, scatter=r)
    d.file(b"LOCKED", b"TXT", text, flag=0x62)
    d.file(b"LETTER", b"TXT", b"another\x9b")
    d.file(b"A B", b"Z", blob[:125])
    d.file(b"SAME", b"X", blob[:250])
    d.file(b"SAME", b"X", blob[:251])
    add("Single one.ATR", d, {
        "HELLO.BAS": bas, "HELLO.BAS.TXT": listing, "LETTER": text, "LETTER-text.TXT": plain, "DATA1.DAT": blob,
        "LOCKED.TXT": text, "LOCKED.TXT.TXT": plain, "LETTER.TXT": b"another\x9b", "LETTER.TXT.TXT": b"another\n",
        "A_B.Z_": blob[:125], "SAME.X": blob[:250], "SAME-2.X": blob[:251]})
    d = Disk(secs=1040)
    d.file(b"FAR", b"DAT", blob * 9, scatter=r, flag=0x03)
    add("enhanced.atr", d, {"FAR.DAT": blob * 9})
    for name, full3, header in (("DD.ATR", False, True), ("DDFULL.ATR", True, True), ("RAW.XFD", False, False)):
        d = Disk(256, full3=full3)
        d.file(b"BIG", b"OBJ", blob * 5 + b"end", scatter=r)
        d.file(b"T", b"TXT", text)
        add(name, d, {"BIG.OBJ": blob * 5 + b"end", "T.TXT": text, "T.TXT.TXT": plain}, header)
    d = Disk(256, 2880, my=True)
    g = d.folder(361, b"GAMES")
    h = d.folder(g, b"OLD")
    d.file(b"TOP", b"DAT", blob)
    d.file(b"INNER", b"DAT", blob * 20, folder=g, scatter=r)
    d.file(b"DEEP", b"TXT", text, folder=h, scatter=r)
    add("MYDOS.ATR", d, {"TOP.DAT": blob, "GAMES/INNER.DAT": blob * 20, "GAMES/OLD/DEEP.TXT": text,
                         "GAMES/OLD/DEEP.TXT.TXT": plain})
    d = Disk()
    c = d.file(b"RING", b"DAT", blob[:1250])
    d.sec[c[5]][-2] = c[2]
    c = d.file(b"LOST", b"DAT", blob[:1250])
    d.sec[c[3]][-3] = 63 << 2
    d.file(b"OK", b"DAT", blob[:300])
    d.file(b"OPEN", b"DAT", blob[:300], flag=0x43)
    add("Broken.ATR", d, {"RING.DAT": blob[:750], "LOST.DAT": blob[:375], "OK.DAT": blob[:300], "OPEN.DAT": blob[:300]})
    said += ["Broken: RING.DAT: its sectors go around", "Broken: LOST.DAT: sector", "Broken: OPEN.DAT: was never closed"]
    images["GAME.ATR"] = Disk().atr()[:16] + bytes(r.randrange(256) for _ in range(92160))
    images["short.ATR"] = b"\x96\x02abc"
    said += ["GAME.ATR: ", "short.ATR: This isn't"]
    images["readme.txt"] = b"not a disk"
    return images, want, said, bas


PROGRAM = r'''
#include "::/Programs/OldDisks/Load"
U8 *w,*rb,*rc,rt[512];
I64 rn,rbad,rs,ri,rj,rk,rused,rz;
CAtDisk *rd;
CAtFile *rf;
Silent;
DirMk("::/Documents");
w=OldDisksCopy("::/Home/Disks","::/Documents",&rn,&rbad);
Silent(OFF);
StrPrint(rt,"disks %%d bad %%d in %%s\n",rn,rbad,w);
rn=0;
Seed(5);
U0 OneFuzz(U8 *name)
{
  I64 i,n,size,z;
  U8 *b=FileRead(name,&size);
  CAtDisk *d;
  CAtFile *f;
  n=RandU16%%60+1;
  for (i=0;i<n;i++) {
    if (RandU16&1) b[RandU32%%size]=RandU16;
    else b[16+360*128+RandU32%%1024]=RandU16;
  }
  if (!(RandU16%%5)) size=RandU32%%size+1;
  FileWrite("B:/F.ATR",b,size);
  Free(b);
  d=AtOpen("B:/F.ATR");
  for (f=d->files;f;f=f->next)
    if (!f->dir) {
      Free(ODReadable(f,&z));
      rn++;
    }
  AtDel(d);
}
U0 BasFuzz()
{
  I64 i,n,size,z;
  U8 *b=FileRead("::/Home/Disks/HELLO.BAS",&size);
  n=RandU16%%8+1;
  for (i=0;i<n;i++) b[RandU32%%size]=RandU16;
  if (!(RandU16%%3)) size=RandU32%%size+1;
  Free(AtBasicOf(b,size,&z));
  Free(b);
}
rused=0;
for (ri=0;ri<%d;ri++) {
  rused-=Fs->data_heap->used_u8s;
  OneFuzz("::/Home/Disks/Single one.ATR");
  BasFuzz;
  BasFuzz;
  BasFuzz;
  rused+=Fs->data_heap->used_u8s;
}
CatPrint(rt,"fuzz done %%d left %%d\n",%d,rused);
FileWrite("::/Home/OldT.TXT",rt,StrLen(rt));
''' % (FUZZ, FUZZ)


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / "build/oldvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    images, want, said, bas = make()
    sv.run("mmd", "-i", c, "::/Home/Disks")
    for name, data in {**images, "HELLO.BAS": bas}.items():
        sv.run("mcopy", "-o", "-i", c, "-", f"::/Home/Disks/{name}", data=data)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/OldT.HC", data=PROGRAM.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/OldT\\";\\n");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    text = ""
    try:
        end = time.time() + 100
        while time.time() < end and "fuzz" not in text and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            text = sv.run("mtype", "-i", c, "::/Home/OldT.TXT", ok=False).decode(errors="replace")
        vm.stdin.write(f"screendump {folder}/end.ppm\n".encode())
        vm.stdin.flush()
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    bad = 0

    def check(ok, what):
        nonlocal bad
        bad += not ok
        print("ok  " if ok else "FAIL", what)

    print(text.strip() or "nothing written")
    check(text.startswith(f"disks {len(images) - 1} bad 3 in ::/Documents/Old disks"), "all disks looked at, 3 with faults")
    check(f"fuzz done {FUZZ} left 0" in text, f"{FUZZ} damaged disks and {FUZZ*3} damaged programs, no memory lost")
    out = folder / "out"
    out.mkdir()
    sv.run("mcopy", "-s", "-n", "-i", c, "::/Documents/Old disks", str(out), ok=False)
    top = out / "Old disks"
    for disk, files in want.items():
        got = {str(p.relative_to(top / disk)): p.read_bytes() for p in (top / disk).rglob("*") if p.is_file()}
        wrong = sorted(k for k in set(got) | set(files) if got.get(k) != files.get(k))
        check(not wrong, f"{disk}: {len(files)} files" + (f", wrong: {wrong}" if wrong else ""))
    log = (top / "Not copied.TXT").read_text() if (top / "Not copied.TXT").exists() else ""
    for s in said:
        check(s in log, "listed: " + s)
    for name, data in images.items():
        check(sv.run("mtype", "-i", c, f"::/Home/Disks/{name}") == data, f"{name} unchanged")
    print(f"{bad} failed" if bad else "all passed", f"- files in {out}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

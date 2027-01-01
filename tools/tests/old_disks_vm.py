#!/usr/bin/env python3
"""Atari disk images in CalicOS (Programs/OldDisks): python3 -B tools/tests/old_disks_vm.py build/calicos-REV.raw [--src]

Makes disks here, copies them to Documents with the program in ring 3, as a person does, and compares every file.
Pictures in build/oldvm: look at them too. --src: this checkout's files. Then opens damaged ones, which
must never crash. The disks and the BASIC program are written from the same descriptions as the reader, so a
misunderstanding of the format would not show: real disks have to be tried too. About two minutes.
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
SRC = ("System/Kernel/KernelA.HH", "System/Adam/DolDoc/DocFile.HC", "System/Adam/DolDoc/DocPopUp.HC",
       "System/Adam/ABlkDev/Explorer.HC",
       *(f"System/Ring3/{f.name}" for f in sorted((ROOT / "src/System/Ring3").glob("*.HC"))),
       *(f"Programs/OldDisks/{f.name}" for f in sorted((ROOT / "src/Programs/OldDisks").iterdir())))
# The list: everything to Documents, yes, close. All disks: yes to reading, yes to the folder, close. Then the third file,
# a letter with dollar signs, and back; then data: a message
KEYS = ("ret", "=2", "right", "ret", "=6", "down", "ret", "=3", "down", "ret", "=2", "right", "ret", "=2", "right", "ret", "=14",
        "down", "ret", "=3", "down", "down", "down", "ret", "=3", "esc", "=2", "down", "down", "down", "down", "ret", "=2", "ret", "=2",
        "shift-esc", "=2", "shift-esc")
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


def word(n):
    return n.to_bytes(2, "little")


def sp_entry(name, start, size, flags=8):
    stem, _, ext = name.partition(".")
    return (bytes([flags]) + word(start) + size.to_bytes(3, "little")
            + stem.encode().ljust(8) + ext.encode().ljust(3) + bytes(6))


class Sparta(Disk):
    """Read-only fixtures. Leave the allocation bitmap all occupied."""

    def __init__(self, ss, full3=False):
        super().__init__(ss, full3=full3)
        self.sec[360][0] = 0
        boot = self.sec[1]
        boot[6:9] = b"\x4c" + word(0x440 if ss == 512 else 0x3080)
        boot[9:18] = word(5) + word(self.secs) + word(0) + bytes([1]) + word(4)
        boot[22:30] = b"TEST    "
        boot[31:33] = bytes([{128: 128, 256: 0, 512: 1}[ss], 0x21 if ss == 512 else 0x20])
        self.available = iter(range(32, self.secs, 2))

    def mapped(self, start, data):
        # Allocate a second map only once the first is full. All-zero blocks are holes.
        m, pos = start, 4
        for i in range(0, len(data), self.ss):
            if pos == self.ss:
                after = next(self.available)
                self.sec[m][:2] = word(after)
                self.sec[after][2:4] = word(m)
                m, pos = after, 4
            block = data[i:i + self.ss]
            if any(block):
                n = next(self.available)
                self.sec[m][pos:pos + 2] = word(n)
                self.sec[n][:len(block)] = block
            pos += 2

    def directory(self, start, parent, name, entries):
        header = sp_entry(name, parent, (1 + len(entries)) * 23, 0x28)
        self.mapped(start, header + b"".join(entries))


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
    for ss in (128, 256, 512):
        for header in (True, False):
            d = Sparta(ss, full3=not header)
            # A hole, a map transition, a partial final sector and a 24-bit length on SDX.
            data = blob[:ss] + bytes(ss) + (blob * 16)[:ss * (ss // 2 - 3) + 17]
            d.mapped(7, data)
            d.mapped(8, text)
            d.directory(6, 5, "SUB", [sp_entry("NOTE.TXT", 8, len(text), 0x0f)])
            # Put SUB across a sector boundary. Its parent still says 23 bytes.
            d.directory(5, 0, "MAIN", [sp_entry("GONE", 65535, 42, 0x10)] * (ss // 23 - 1)
                        + [sp_entry("SUB", 6, 23, 0x28), sp_entry("BIG.DAT", 7, len(data))])
            add(f"SP{ss}{'A.ATR' if header else 'X.XFD'}", d,
                {"BIG.DAT": data, "SUB/NOTE.TXT": text, "SUB/NOTE.TXT.TXT": plain}, header)
    d = Sparta(128)
    d.mapped(6, blob)
    d.sec[6][:2] = word(6)
    d.mapped(7, blob[:300])
    d.sec[7][6:8] = word(721)
    d.mapped(8, blob[:300])
    d.directory(5, 0, "MAIN", [
        sp_entry("LOOP", 5, 23, 0x28), sp_entry("RING.DAT", 6, len(blob)),
        sp_entry("LOST.DAT", 7, 300), sp_entry("OPEN.DAT", 8, 300, 0x88),
        sp_entry("BAD", 65535, 1), sp_entry("DIR", 9, 23, 0x28)])
    for m in range(9, 18):
        d.directory(m, m - 1 if m > 9 else 5, "DIR", [sp_entry("DIR", m + 1, 23, 0x28)])
    add("SPBAD.ATR", d, {"RING.DAT": blob[:62 * 128], "LOST.DAT": blob[:128], "OPEN.DAT": blob[:300]})
    said += ["SPBAD: LOOP: bad or repeated", "SPBAD: RING.DAT: sector maps go around",
             "SPBAD: LOST.DAT: bad data sector", "SPBAD: OPEN.DAT: was never closed",
             "SPBAD: BAD: missing sector map", "SPBAD: " + "DIR/" * 8 + "DIR: folders too deep"]
    images["GAME.ATR"] = Disk().atr()[:16] + bytes(r.randrange(256) for _ in range(92160))
    images["short.ATR"] = b"\x96\x02abc"
    said += ["GAME.ATR: ", "short.ATR: This isn't"]
    images["readme.txt"] = b"not a disk"
    return images, want, said, bas


PROGRAM = r'''
#include "::/Programs/OldDisks/AtariDisk"
#include "::/Programs/OldDisks/AtariText"
U8 rt[512];
I64 rn,ri,rused;
I64 Open()
{//Its windows
  I64 n=0;
  CTask *t=adam_task;
  do {
    if (t->r3_proc) n++;
    t=t->next_task;
  } while (t!=adam_task);
  return n;
}
Sleep(8000);
ExOpenWith("::/Programs/OldDisks/Run.HC","C:/Home/Disks/Single one.ATR",FALSE);
while (!Open) Sleep(50);
Sleep(1500);
FileWrite("::/Home/Open.TXT","1",1);
while (Open) Sleep(100);
*rt=0;
rn=0;
Seed(5);
U0 OneFuzz(U8 *name,I64 first=361)
{
  I64 i,n,size,z;
  U8 *b=FileRead(name,&size);
  CAtDisk *d;
  CAtFile *f;
  n=RandU16%%60+1;
  for (i=0;i<n;i++) {
    if (RandU16&1) b[RandU32%%size]=RandU16;
    else b[16+(first-1)*128+RandU32%%1024]=RandU16;
  }
  if (!(RandU16%%5)) size=RandU32%%size+1;
  d=AtOpen(b,size);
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
  if (!(ri%%4)) OneFuzz("::/Home/Disks/SPBAD.ATR",5);
  BasFuzz;
  BasFuzz;
  BasFuzz;
  rused+=Fs->data_heap->used_u8s;
}
CatPrint(rt,"fuzz done %%d left %%d\n",%d,rused);
FileWrite("::/Home/OldT.TXT",rt,StrLen(rt));
''' % (FUZZ, FUZZ)


def main():
    image, folder = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve(), ROOT / "build/oldvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    if "--src" in sys.argv:
        for f in SRC:
            sv.run("mdel", "-i", c, f"::/{f}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, ROOT / "src" / f, "::/" + f)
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

    def say(line):
        vm.stdin.write(line.encode() + b"\n")
        vm.stdin.flush()

    def wait(seconds, done=lambda: False):
        end = time.time() + seconds
        while time.time() < end and not done():
            say("info status")  # see slot_vm.start
            time.sleep(.2)
        return done()
    try:
        if wait(90, lambda: sv.run("mtype", "-i", c, "::/Home/Open.TXT", ok=False)):
            for i, key in enumerate(KEYS):
                if key[0] == "=":
                    wait(float(key[1:]))
                    say(f"screendump {folder}/{i:02}.ppm")
                    wait(.8)
                else:
                    say("sendkey " + key)
                    wait(.5)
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
    check(f"fuzz done {FUZZ} left 0" in text, f"{FUZZ + FUZZ // 4} damaged disks and {FUZZ*3} damaged programs, no memory lost")
    out = folder / "out"
    out.mkdir()
    sv.run("mcopy", "-s", "-n", "-i", c, "::/Documents/Old disks", str(out), ok=False)
    top = out / "Old disks"
    for disk, files in want.items():
        got = {str(p.relative_to(top / disk)): p.read_bytes() for p in (top / disk).rglob("*") if p.is_file()}
        wrong = sorted(k for k in set(got) | set(files) if got.get(k) != files.get(k))
        check(not wrong, f"{disk}: {len(files)} files" + (f", wrong: {wrong}" if wrong else ""))
    sv.run("mcopy", "-s", "-n", "-i", c, "::/Documents/Single one", str(out), ok=False)
    one = out / "Single one"
    check({p.name: p.read_bytes() for p in one.glob("*") if p.name != "Not copied.TXT"} == want["Single one"],
          "one disk alone, copied to a folder of its own")
    walled = sv.run("mtype", "-i", c, "::/etc/Walled.TXT", ok=False).decode().split("\n")
    check({"C:/Documents/Old disks/", "C:/Documents/Single one/"} <= set(walled), "both open as plain text")
    log = (top / "Not copied.TXT").read_text() if (top / "Not copied.TXT").exists() else ""
    for s in said:
        check(s in log, "listed: " + s)
    for name, data in images.items():
        check(sv.run("mtype", "-i", c, f"::/Home/Disks/{name}") == data, f"{name} unchanged")
    print(f"{bad} failed" if bad else "all passed", f"- files in {out}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

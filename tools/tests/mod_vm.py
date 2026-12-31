#!/usr/bin/env python3
"""MOD music in CalicOS (Programs/MusicPlayer/Mod.HC): python3 -B tools/tests/mod_vm.py build/calicos-REV.raw

Songs made here from random notes and every effect are played by Mod.HC and by the same player in Python below.
Every sample must be equal. This finds slips in the Calico C, not a wrong idea of the format: both were written
from one description. Damaged songs must never crash it. About a minute.
"""
import random
import shutil
import subprocess
import sys
import time
import zlib
from array import array
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
FUZZ = 300
SECONDS = 12
SEMI = [round(65536*2**(-n/12)) for n in range(16)]
FINE = [round(65536*2**(-(n if n < 8 else n-16)/96)) for n in range(16)]
SINE = [0, 24, 49, 74, 97, 120, 141, 161, 180, 197, 212, 224, 235, 244, 250, 253,
        255, 253, 250, 244, 235, 224, 212, 197, 180, 161, 141, 120, 97, 74, 49, 24]


def clamp(v, a, b):
    return max(a, min(b, v))


class Ch:
    def __init__(self, pan):
        self.smp = self.ins = None
        self.first = False
        self.pos = self.step = self.period = self.target = self.vol = self.out = self.slide = self.offset = 0
        self.vp = self.vs = self.vd = self.vw = self.tp = self.ts = self.td = self.tw = 0
        self.lrow = self.ln = self.note = self.eff = self.num = self.fine = 0
        self.on, self.pan = False, pan


class Song:
    def __init__(self, b, chs):
        self.b, self.chs, self.songs = b, chs, b[950]
        pats = max(b[952:1080]) + 1
        self.pats, pos = pats, 1084 + pats*256*chs
        self.smp = [None]
        for i in range(31):
            h = b[20+i*30:50+i*30]
            size, loop, ll = ((h[k]*256 + h[k+1])*2 for k in (22, 26, 28))
            size = min(size, len(b) - pos)
            data = [v - 256 if v > 127 else v for v in b[pos:pos+size]]
            pos += size
            if ll <= 2 or loop >= size:
                loop = ll = 0
            self.smp.append((data, loop, min(ll, size - loop) if ll else 0, h[24] & 15, min(h[25], 64)))
        pers = [(b[k] & 15)*256 + b[k+1] for k in range(1084, 1084 + pats*256*chs, 4)]
        self.lo, self.hi = (28, 3424) if any(p and not 113 <= p <= 856 for p in pers) else (113, 856)
        self.ch = [Ch(64 if i % 4 in (0, 3) else 192) for i in range(chs)]
        self.order = self.row = self.tick = self.left = self.delay = self.rest = 0
        self.speed, self.bpm, self.jo, self.jr, self.end, self.seen = 6, 125, -1, -1, False, set()

    def tuned(self, note, fine):
        return max(1, (note*FINE[fine] + 32768) >> 16)

    def play(self, c):
        if not c.note or not c.ins:
            return
        c.smp, c.first = c.ins, True
        c.period = self.tuned(c.note, c.fine)
        c.pos = c.offset*256 << 32 if c.eff == 9 else 0
        c.on = True
        if c.vw < 4:
            c.vp = 0
        if c.tw < 4:
            c.tp = 0

    @staticmethod
    def again(c):
        if c.smp:
            c.pos, c.on, c.first = 0, True, True

    @staticmethod
    def wave(w, pos):
        pos &= 63
        k = w & 3
        v = SINE[pos & 31] if k == 0 else 255
        if k == 1:
            v = (pos & 31)*8 if pos < 32 else 255 - (pos & 31)*8
        return -v if pos >= 32 else v

    @staticmethod
    def volume(c, n):
        c.vol = min(64, c.vol + (n >> 4)) if n >> 4 else max(0, c.vol - (n & 15))

    @staticmethod
    def glide(c):
        if c.target and c.period:
            c.period = min(c.target, c.period + c.slide) if c.period < c.target else max(c.target, c.period - c.slide)

    def read_row(self):
        key = self.order*64 + self.row
        if key in self.seen:
            self.end = True
            return
        self.seen.add(key)
        for i, c in enumerate(self.ch):
            k = 1084 + ((self.b[952+self.order]*64 + self.row)*self.chs + i)*4
            p = self.b[k:k+4]
            s, c.note, c.eff, c.num = (p[0] & 0xF0) + (p[2] >> 4), (p[0] & 15)*256 + p[1], p[2] & 15, p[3]
            n, hi, lo = c.num, c.num >> 4, c.num & 15
            if 1 <= s <= 31:
                c.ins = self.smp[s]
                c.fine, c.vol = c.ins[3], c.ins[4]
            if c.eff == 9 and n:
                c.offset = n
            if c.eff == 14 and hi == 5:
                c.fine = lo
            if c.eff in (3, 5):
                if c.note:
                    c.target = self.tuned(c.note, c.fine)
                if c.eff == 3 and n:
                    c.slide = n
                if not c.on:
                    self.play(c)
            elif not (c.eff == 14 and hi == 13 and lo):
                self.play(c)
            if c.eff == 4:
                c.vs, c.vd = hi or c.vs, lo or c.vd
            elif c.eff == 7:
                c.ts, c.td = hi or c.ts, lo or c.td
            elif c.eff == 8:
                c.pan = min(256, n + (n >> 7))
            elif c.eff == 11:
                self.jo, self.jr = n, 0
            elif c.eff == 12:
                c.vol = min(64, n)
            elif c.eff == 13:
                if self.jo < 0:
                    self.jo = self.order + 1
                self.jr = hi*10 + lo if hi*10 + lo < 64 else 0
            elif c.eff == 14:
                self.extra(c, hi, lo)
            elif c.eff == 15:
                if not n:
                    self.jo, self.jr = self.songs, 0
                elif n >= 32:
                    self.bpm = n
                else:
                    self.speed = n

    def extra(self, c, k, n):
        if k == 1:
            c.period = max(self.lo, c.period - n)
        elif k == 2:
            c.period = min(self.hi, c.period + n)
        elif k == 4:
            c.vw = n
        elif k == 6:
            if not n:
                c.lrow = self.row
            else:
                c.ln = c.ln - 1 if c.ln else n
                if c.ln:
                    self.jo, self.jr = self.order, c.lrow
                    self.seen -= {self.order*64 + r for r in range(c.lrow, self.row + 1)}
        elif k == 7:
            c.tw = n
        elif k == 9 and n and not c.note:
            self.again(c)
        elif k == 8:
            c.pan = n*17
        elif k == 10:
            c.vol = min(64, c.vol + n)
        elif k == 11:
            c.vol = max(0, c.vol - n)
        elif k == 12 and not n:
            c.vol = 0
        elif k == 14 and not self.delay:
            self.delay = n + 1

    def effects(self, c):
        n, e = c.num, c.eff
        if e == 1:
            c.period = max(self.lo, c.period - n)
        elif e == 2:
            c.period = min(self.hi, c.period + n)
        if e in (3, 5):
            self.glide(c)
        if e in (5, 6, 10):
            self.volume(c, n)
        if e == 14:
            hi, lo = n >> 4, n & 15
            if hi == 9 and lo:
                if self.tick % lo == 0:
                    self.again(c)
            elif hi == 12 and self.tick == lo:
                c.vol = 0
            elif hi == 13 and lo and self.tick == lo:
                self.play(c)

    def next_tick(self):
        fresh = self.tick == 0 and not self.delay
        if fresh:
            self.read_row()
        else:
            for c in self.ch:
                self.effects(c)
        if self.end:
            return
        for c in self.ch:
            per, c.out = c.period, c.vol
            if c.eff == 0 and c.num:
                t = self.tick % 3
                if t:
                    per = per*SEMI[c.num >> 4 if t == 1 else c.num & 15] >> 16
            elif c.eff in (4, 6) and not fresh:
                per += int(self.wave(c.vw, c.vp)*c.vd/128)
                c.vp = c.vp + c.vs & 63
            elif c.eff == 7 and not fresh:
                c.out = clamp(c.vol + int(self.wave(c.tw, c.tp)*c.td/64), 0, 64)
                c.tp = c.tp + c.ts & 63
            c.step = (3546895 << 32)//per//44100 if per > 0 else 0
        self.left, self.rest = divmod(self.rest + 110250, self.bpm)
        self.tick += 1
        if self.tick >= self.speed:
            self.tick = 0
            if self.delay:
                self.delay -= 1
                if self.delay:
                    return
            if self.jo >= 0:
                self.order, self.row = self.jo, self.jr
            else:
                self.row += 1
                if self.row == 64:
                    self.order, self.row = self.order + 1, 0
            self.jo = self.jr = -1
            self.end = self.order >= self.songs

    def make(self, frames):
        out, gain = array("h"), 2048//self.chs
        while len(out) < frames*2:
            if not self.left:
                if self.end:
                    break
                self.next_tick()
                if not self.left:
                    break
            n = min(self.left, frames - len(out)//2)
            mix = [0]*(n*2)
            for c in self.ch:
                if not c.on or not c.smp or not c.step:
                    continue
                data, loop, ll = c.smp[:3]
                end = loop + ll if ll and (loop or not c.first) else len(data)
                vl, vr = c.out*(256 - c.pan), c.out*c.pan
                for k in range(0, n*2, 2):
                    i = c.pos >> 32
                    if i >= end:
                        if not ll:
                            c.on = False
                            break
                        i, c.first = loop + (i - end) % ll, False
                        end = loop + ll
                        c.pos = (i << 32) + (c.pos & 0xFFFFFFFF)
                    nxt = data[i+1] if i + 1 < end else data[loop] if ll else 0
                    v = data[i]*256 + ((nxt - data[i])*(c.pos >> 17 & 0x7FFF) >> 7)
                    mix[k] += v*vl
                    mix[k+1] += v*vr
                    c.pos += c.step
            out.extend(clamp(v*gain >> 24, -32768, 32767) for v in mix)
            self.left -= n
        return out


def song(r, chs, tag, wide=False):
    """Random notes with every effect."""
    pats, orders = 3, [0, 2, 1, 0]
    head, body = bytearray(b"Test song".ljust(20, b"\0")), b""
    for i in range(31):
        n = r.choice((0, 50, 900, 4000)) if i > 3 else 1500 + i*700
        loop, ll = (r.randrange(n//2), r.randrange(2, n//2)) if n and i % 2 else (0, 1)
        head += b"x".ljust(22, b"\0") + bytes([n >> 8, n & 255, r.randrange(16), r.randrange(20, 65), loop >> 8, loop & 255,
                                               ll >> 8, ll & 255])
        t = r.randrange(9, 90)
        body += bytes(((k % t)*255//t + r.randrange(9)) & 255 for k in range(n*2))
    head += bytes([len(orders), 127]) + bytes(orders).ljust(128, b"\0") + tag
    rows = bytearray()
    for _ in range(pats*64*chs):
        s = r.randrange(1, 32) if r.random() < .3 else 0
        per = r.choice((113, 170, 214, 254, 302, 428, 508, 640, 856) + ((57, 1712) if wide else ())) if s or r.random() < .1 else 0
        s = s or (r.randrange(1, 32) if r.random() < .03 else 0)  # A recording without a note: for the next one
        eff, num = (r.randrange(16), r.randrange(256)) if r.random() < .6 else (0, 0)
        if eff == 11 or eff == 13 and r.random() < .95:
            eff = 0
        if eff == 15:
            num = r.choice((3, 4, 6, 7, 90, 125, 140, 200)) if r.random() < .99 else 0
        if eff in (1, 2, 3):
            num &= 15
        if eff == 14 and num >> 4 in (6, 14):
            num &= 0xF3
        rows += bytes([(s & 0xF0) | per >> 8, per & 255, (s & 15) << 4 | eff, num])
    return bytes(head) + bytes(rows) + body


PROGRAM = r'''
#include "::/Programs/MusicPlayer/Mod";
U8 rt[4096];
I64 ri,rn,rz,rused=0,rlen;
I16 *rb=CAlloc(%d*4+4),*rk=CAlloc(%d*4+4);
U8 *rs,name[STR_LEN];
CMod *rm;
F64 r0;
*rt=0;
for (ri=0;ri<5;ri++) {
  StrPrint(name,"::/Home/S%%d.MOD",ri);
  rs=FileRead(name,&rz);
  rm=ModOpen(rs,rz);
  rlen=ModLength(rm);
  r0=tS;
  rn=0;
  while (rn<%d) {
    rz=ModMake(rm,rb+rn*2,MinI64(RandU16%%3000+1,%d-rn));
    if (!rz) break;
    rn+=rz;
  }
  CatPrint(rt,"song %%d %%d %%d %%s ms %%d\n",ri,rlen,rn,rm->title,ToI64((tS-r0)*1000));
  StrPrint(name,"::/Home/S%%d.PCM",ri);
  FileWrite(name,rb,rn*4);
  rz=rn/3;				//Going to a place must sound like playing up to it
  ModStart(rm);
  ModMake(rm,NULL,rz);
  rn=ModMake(rm,rk,rn-rz);
  if (MemCmp(rk,rb+rz*2,rn*4)) CatPrint(rt,"seek %%d differs\n",ri);
  else CatPrint(rt,"seek %%d equal %%d\n",ri,rn);
  ModDel(rm);
  Free(rs);
}
U0 ModFuzz()
{
  I64 i,n=RandU16%%80,size;
  U8 *b;
  CMod *m;
  b=FileRead("::/Home/S1.MOD",&size);
  for (i=0;i<n;i++)
    if (RandU16&3) b[RandU16%%1080]=RandU16;
    else b[RandU32%%size]=RandU16;
  if (!(RandU16%%4)) size=RandU32%%size;
  m=ModOpen(b,size);
  Free(b);
  if (m) {
    rn++;
    ModMake(m,rb,RandU32%%60000);
    ModLength(m);
    ModMake(m,NULL,RandU32%%3000000);
    ModMake(m,rb,20000);
    ModDel(m);
  }
}
rn=0;
for (ri=0;ri<%d;ri++) {
  rused-=Fs->data_heap->used_u8s;
  ModFuzz;
  rused+=Fs->data_heap->used_u8s;
}
CatPrint(rt,"fuzz done %%d left %%d played %%d\n",ri,rused,rn);
FileWrite("::/Home/ModT.TXT",rt,StrLen(rt));
;
''' % (44100*SECONDS, 44100*SECONDS, 44100*SECONDS, 44100*SECONDS, FUZZ)


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / f"build/modvm-{sys.argv[2] if len(sys.argv) > 2 else 1}"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    r = random.Random(int(sys.argv[2]) if len(sys.argv) > 2 else 1)
    songs = [(song(r, n, tag, wide), n) for n, tag, wide in
             ((4, b"M.K.", False), (4, b"M!K!", True), (6, b"6CHN", False), (8, b"8CHN", True), (12, b"12CH", True))]
    for i, (data, _) in enumerate(songs):
        sv.run("mcopy", "-o", "-i", c, "-", f"::/Home/S{i}.MOD", data=data)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/ModT.HC", data=PROGRAM.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/ModT\\";\\n");\n' + AFTER))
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
        end = time.time() + 90
        while time.time() < end and "fuzz" not in text and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            text = sv.run("mtype", "-i", c, "::/Home/ModT.TXT", ok=False).decode(errors="replace")
        vm.stdin.write(f"screendump {folder}/end.ppm\n".encode())
        vm.stdin.flush()
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    print(text.strip() or "nothing written")
    bad = f"fuzz done {FUZZ} left 0" not in text
    print("FAIL" if bad else "ok  ", f"{FUZZ} damaged songs, no memory lost")
    seeks = text.count(" equal ")
    bad += seeks != len(songs)
    print("ok  " if seeks == len(songs) else "FAIL", f"going to another place: {seeks} of {len(songs)} right")
    for i, (data, chs) in enumerate(songs):
        want = Song(data, chs).make(44100*SECONDS)
        got = array("h", sv.run("mtype", "-i", c, f"::/Home/S{i}.PCM", ok=False))
        same = got == want
        first = next((k for k, (a, b) in enumerate(zip(got, want)) if a != b), min(len(got), len(want)))
        bad += not same
        print("ok  " if same else "FAIL", f"song {i}, {chs} channels: {len(want)//2} frames, loudest {max(map(abs, want))},"
              f" {zlib.crc32(want.tobytes()):08X}", "" if same else f"differs from {first//2}, {len(got)//2} made")
    print(f"{bad} failed" if bad else "all passed")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

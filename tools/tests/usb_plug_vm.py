#!/usr/bin/env python3
"""USB sticks pulled out and plugged in while CalicOS runs, in QEMU.

    python3 -B tools/tests/usb_plug_vm.py build/calicos-REV.raw [ehci] [ehci-comp] [ohci] [uhci] [xhci]
                                          [ehci-comp-hub] [ohci-hub] [uhci-hub] [xhci-hub] [boot-in]
                                          [boot-in-ohci]

One machine after the other, one for each name (all if none is given). In each: plug in, pull out,
another stick into the same port, pull out during a long write and then put another stick in, eject and
pull out, twenty changes in a row. Every time the file on the stick must be the one that belongs there.
All the while keys are typed and the mouse is moved, on the same controller: no key may be missing,
doubled or repeated. Afterwards Linux compares the sticks with what they were: a stick that was put in
after another one was pulled out in the middle of a write must not have changed by one byte.

boot-in, boot-in-ohci: a stick is in when CalicOS starts, and is pulled out later.

QEMU's own USB hub is a slow one (USB 1.1), so it can't hang on an EHCI controller. A slow device behind
a fast hub, where the hub translates, can't be tried here.
"""
import os
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools/qemu"))
import smoke  # noqa: E402

LIMIT = 290             # seconds for one machine, whatever happens in it
QUICK = 3.0             # seconds: a stick's letter must be gone or there by then (see the printed times)
SIZE = 300_000
KBD, MOUSE = "usb-kbd,id=k,usb_version=1,bus=u.0,port=", "usb-mouse,id=m,usb_version=1,bus=u.0,port="

ICH9 = ["-device", "ich9-usb-ehci1,id=u,bus=pcie.0,addr=1d.7,multifunction=on"] + [
    x for n in (1, 2, 3) for x in ("-device", f"ich9-usb-uhci{n},masterbus=u.0,firstport={2*n - 2},bus=pcie.0,"
                                   f"addr=1d.{n - 1},multifunction=on")]
# name: (the controller and what hangs on it from the start, the port for the sticks)
PLACES = {
    "ehci": (["-device", "usb-ehci,id=u", "-device", "usb-kbd,id=k,bus=u.0,port=1",
              "-device", "usb-mouse,id=m,bus=u.0,port=2"], "3"),
    "ehci-comp": (ICH9 + ["-device", KBD + "1", "-device", MOUSE + "2"], "4"),
    "ohci": (["-device", "pci-ohci,id=u,num-ports=4", "-device", KBD + "1", "-device", MOUSE + "2"], "3"),
    # Two ports only: the keyboard and the mouse share a hub
    "uhci": (["-device", "piix3-usb-uhci,id=u", "-device", "usb-hub,id=h,bus=u.0,port=1",
              "-device", KBD + "1.1", "-device", MOUSE + "1.2"], "2"),
    "xhci": (["-device", "qemu-xhci,id=u", "-device", KBD + "1", "-device", MOUSE + "2"], "3"),
    "ehci-comp-hub": (ICH9 + ["-device", KBD + "1", "-device", MOUSE + "2",
                              "-device", "usb-hub,id=h,bus=u.0,port=3"], "3.2"),
    # The hub is plugged in later: with an empty hub in it from the start, QEMU shows an OHCI port as empty
    # once its BIOS is done (CalicOS of 31 December without hot-plug for OHCI sees none there either)
    "ohci-hub": (["-device", "pci-ohci,id=u,num-ports=4", "-device", KBD + "1", "-device", MOUSE + "2"], "3.2"),
    "uhci-hub": (["-device", "piix3-usb-uhci,id=u", "-device", "usb-hub,id=h,bus=u.0,port=1",
                  "-device", KBD + "1.1", "-device", MOUSE + "1.2"], "1.3"),
    "xhci-hub": (["-device", "qemu-xhci,id=u", "-device", KBD + "1", "-device", MOUSE + "2",
                  "-device", "usb-hub,id=h,bus=u.0,port=3"], "3.2"),
}
PLACES["boot-in"] = PLACES["ehci"]
PLACES["boot-in-ohci"] = PLACES["ohci"]

GUEST = r'''//Made by tools/tests/usb_plug_vm.py
I64 ut_lock=0,ut_moves=0,ut_x=0;
Bool ut_write=FALSE,ut_eject=FALSE,ut_end=FALSE;

U0 UtNoWatch()
{//StartUp/DiskWatch.HC opens a window when a stick goes in the middle of a write. It takes the keys that these
//tests count and command with. The window has tests of its own in disk_error_vm.py
  CTask *t=adam_task->next_task,*t1;
  while (t!=adam_task) {
    t1=t->next_task;
    if (!StrCmp(t->task_name,"DiskWatch")) Kill(t);
    t=t1;
  }
}
U0 UtSay(U8 *fmt,...)
{//One whole line to COM1
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*s=b;
  while (LBts(&ut_lock,0)) Yield;
  while (*s) {
    while (!(InU8(0x3FD)&0x20)) Yield;
    OutU8(0x3F8,*s++);
  }
  LBtr(&ut_lock,0);
  Free(b);
}

U0 UtStick(I64 l)
{
  U8 *n=MStrPrint("%C:/DATA.BIN",l),*b=NULL;
  I64 size=0,i,h=0;
  try
    b=FileRead(n,&size);
  catch
    Fs->catch_except=TRUE;
  if (b)
    for (i=0;i<size;i++) h=(h*31+b[i])&0xFFFFFFFF;
  UtSay("UT|STICK|%c|%d|%d\n",l,size,h);
  Free(b);
  Free(n);
}

U0 UtLetter(I64 *_l)
{
  I64 l=UsbLet;
  if (l==*_l) return;
  *_l=l;
  if (l) UtStick(l);
  else UtSay("UT|GONE\n");
}

U0 UtLong(I64 *_l)
{//Write until the stick is pulled out, keep the file open, and try it on the next stick
  U8 *n=MStrPrint("%C:/BIG.DAT",*_l),*b=MAlloc(65536);
  CFile *f=NULL;
  I64 k=0,went=0;
  Bool err=FALSE;
  F64 t=tS;
  MemSet(b,'W',65536);
  try {
    f=FOpen(n,"w");
    UtSay("UT|WRITING\n");
    while (f && !err) {
      if (!FBlkWrite(f,b,(k&127)*128,128)) err=TRUE;
      else k++;
      t=tS;
    }
  } catch
    Fs->catch_except=TRUE;
  UtSay("UT|WERR|%d|%d\n",k,ToI64((tS-t)*1000));
  while (UsbLet) Sleep(5);
  UtLetter(_l);
  while (!UsbLet) Sleep(5);
  UtLetter(_l);
  if (f) {
    try
      if (FBlkWrite(f,b,0,16)) went|=1;
    catch
      Fs->catch_except=TRUE;
    try {
      FClose(f);
      went|=2;
    } catch
      Fs->catch_except=TRUE;
    UtSay("UT|STALE|%d\n",went);
  }
  Free(b);
  Free(n);
}

U0 UtWork(I64)
{
  I64 l=0;
  while (!ut_end) {
    UtLetter(&l);
    if (ut_write && l) {
      ut_write=FALSE;
      UtLong(&l);
    }
    if (ut_eject && l) {
      ut_eject=FALSE;
      UtSay("UT|EJECT|%d\n",ToI64(DiskOffline(l,TRUE)));
    }
    Sleep(10);
  }
}

U0 UtMouse(I64)
{
  I64 x=ms.pos.x,y=ms.pos.y;
  F64 t=tS,d;
  while (!ut_end) {
    d=tS-t;
    if (d>0.4) UtSay("UT|STOOD|%d ms\n",ToI64(d*1000));
    t=tS;
    if (ms.pos.x!=x || ms.pos.y!=y) {
      ut_moves++;
      x=ms.pos.x;
      y=ms.pos.y;
    }
    Sleep(10);
  }
}

U0 UtMain()
{
  U8 *keys=CAlloc(65536),*s;
  I64 n=0,ch;
  Spawn(&UtWork,NULL,"UtWork");
  Spawn(&UtMouse,NULL,"UtMouse");
  UtNoWatch;
  UtSay("\nUT|START\n");
  while (!ut_end) {
    ch=ScanChar;
    if ('0'<=ch<='9') keys[n++]=ch;
    switch (ch) {
      case 'w': ut_write=TRUE; break;
      case 'e': ut_eject=TRUE; break;
      case 'k':
	keys[n]=0;
	UtSay("UT|KEYS|%d|%s\n",ut_moves,keys);
	n=0;
	ut_moves=0;
	break;
      case 'm':
	UtSay("UT|MEM|%d\n",sys_code_bp->used_u8s);
	break;
      case 'q':
	ut_end=TRUE;
	break;
    }
    if (!ch) Sleep(5);
  }
  s=SysLogTxt;
  UtSay("%s\nUT|END\n",s);
}
UtMain;
;;
'''


def data(seed):
    return bytes((i*7 + i//512*seed + seed) & 255 for i in range(SIZE))


def summed(b):
    h = 0
    for c in b:
        h = (h*31 + c) & 0xFFFFFFFF
    return f"{len(b)}|{h}"


def make_stick(path, seed):
    subprocess.run(["mkfs.fat", "-F", "16", "-C", str(path), "65536"], check=True, capture_output=True)
    d = path.with_suffix(".bin")
    d.write_bytes(data(seed))
    subprocess.run(["mcopy", "-i", str(path), str(d), "::/DATA.BIN"], check=True)
    return summed(d.read_bytes())


class Test:
    def __init__(self, image, name, folder):
        self.name, self.failed, self.at, self.sent, self.n = name, [], 0, "", 0
        self.folder = folder
        self.args, self.port = PLACES[name]
        self.sums = {s: make_stick(folder / f"{s}.img", i + 3) for i, s in enumerate("AB")}
        self.times = {"in": [], "out": []}
        boot = smoke.overlay(image, folder, True)
        src, disk = folder / "S.HC", folder / "script.img"
        src.write_text(GUEST, encoding="ascii")
        subprocess.run(["mkfs.fat", "-C", str(disk), "1440"], check=True, capture_output=True)
        subprocess.run(["mcopy", "-i", str(disk), str(src), "::/S.HC"], check=True)
        args = ["-drive", f"id=boot,if=none,format=qcow2,cache=unsafe,file={boot}", "-device", "ide-hd,drive=boot,bus=ide.0",
                "-drive", f"id=script,if=none,format=raw,file={disk}", "-device", "ide-hd,drive=script,bus=ide.1", *self.args]
        for s in "AB":
            args += ["-blockdev", f"driver=raw,node-name=n{s},cache.no-flush=on,file.driver=file,file.filename={folder}/{s}.img"]
        if name.startswith("boot-in"):
            args += ["-device", self.stick("A")]
        if os.environ.get("QTRACE"):  # QEMU's own events, into NAME-qemu.log
            args += [x for t in os.environ["QTRACE"].split() for x in ("-trace", t)] + ["-d", "guest_errors"]
        self.vm, self.lost = smoke.VM("usbplug-" + name, args, folder), 0
        self.echo = [0, 0, 0]  # Size of QEMU's log, when it last grew, when the last key was sent
        self.stop = threading.Timer(LIMIT, self.vm.p.kill)
        self.stop.daemon = True
        self.stop.start()

    def stick(self, s, port=None):
        self.n += 1
        self.now = f"st{self.n}"
        return f"usb-storage,id={self.now},drive=n{s},bus=u.0,port={port or self.port}"

    def say(self, ok, what):
        print(("ok   " if ok else "FAIL ") + f"{self.name}: {what}", flush=True)
        if not ok:
            self.failed.append(what)
        return ok

    def pump(self, seconds=0.1):
        """Type the next digit and move the mouse, all the time."""
        c = str(len(self.sent) % 10)
        self.vm.monitor(f"sendkey {c} 30")
        self.sent += c
        # Round a square: a step back would undo the one before it, and a busy CalicOS that looks after both sees no move
        self.vm.monitor("mouse_move " + ("9 0", "0 9", "-9 0", "0 -9")[len(self.sent) % 4])
        now, size = time.monotonic(), (self.folder / "qemu.log").stat().st_size  # QEMU repeats each command there
        if size != self.echo[0]:
            if now - self.echo[1] > 0.5 and now - self.echo[2] < 0.5:
                print(f"     {self.name}: QEMU itself took no commands for {now - self.echo[1]:.1f} s ({time.strftime('%T')})", flush=True)
            self.echo[:2] = size, now
        self.echo[2] = now
        time.sleep(seconds)

    def wait(self, what, limit=12.0, must=True):
        """The next line from CalicOS that starts with one of WHAT, or None. Keys go on meanwhile.

        The second time that an answer doesn't come, the test ends."""
        end = time.monotonic() + limit
        while time.monotonic() < end and self.vm.alive():
            text = self.vm.serial()
            while (stop := text.find("\n", self.at)) >= 0:
                line, self.at = text[self.at:stop].rstrip("\r"), stop + 1
                if line.startswith("UT|STOOD"):  # Nobody got a turn for that long
                    print(f"     {self.name}: other tasks stood still for {line[9:]} ({time.strftime('%T')})", flush=True)
                if line.startswith(tuple("UT|" + w for w in what.split())):
                    return line[3:]
            self.pump()
        if not self.vm.alive():
            raise RuntimeError(f"QEMU ended, or {LIMIT} s were over")
        if must:
            self.lost += 1
            if self.lost > 1:
                raise RuntimeError(f"no answer from CalicOS ({what}), the test stops here")
        return None

    def ask(self, k, what):
        self.vm.monitor("sendkey " + k + " 30")
        time.sleep(0.15)
        return self.wait(what)

    def plug(self, s, why):
        begun = time.monotonic()
        self.vm.monitor("device_add " + self.stick(s))
        line = self.wait("STICK")
        took = time.monotonic() - begun
        self.times["in"].append(took)
        ok = line is not None and line.split("|", 2)[2] == self.sums[s]
        if why or not ok:
            self.say(ok, f"{why or 'plug in'}: stick {s} is there after {took:.1f} s, its file is right" if ok else
                     f"{why or 'plug in'}: stick {s}: {line} instead of {self.sums[s]}")
        return ok

    def pull(self, why):
        begun = time.monotonic()
        self.vm.monitor("device_del " + self.now)
        line = self.wait("GONE")
        took = time.monotonic() - begun
        self.times["out"].append(took)
        ok = line is not None and took < QUICK
        if why or not ok:
            self.say(ok, f"{why or 'pull out'}: gone after {took:.1f} s" if line else f"{why or 'pull out'}: still there")
        return ok

    def keys(self, why):
        time.sleep(1)
        line = self.ask("k", "KEYS")
        want, self.sent = self.sent, ""
        # wait() may have typed some more after the k: those come next time
        if not line:
            return self.say(False, f"{why}: no answer to a key")
        _, moves, got = line.split("|", 2)
        # On a busy computer the answer comes later: a second's worth, no more
        ok = want.startswith(got) and len(want) - len(got) <= 10
        self.sent = want[len(got):] if ok else ""
        return self.say(ok and int(moves) >= (len(got) + 3)//4,
                        f"{why}: {len(got)} keys typed, all came once; the pointer moved {moves} times" if ok else
                        f"{why}: keys lost or doubled:\n  typed {want}\n  came  {got}")

    def cut_write(self, old, new, i):
        """Pull out stick OLD in the middle of a long write, then put NEW in."""
        n, clean = f"cut {i + 1}", self.bytes(new)
        if not self.say(self.ask("w", "WRITING") is not None, f"{n}: a long write begins"):
            return
        for _ in range(2 + i*3):
            self.pump()
        time.sleep(i*0.013)
        begun = time.monotonic()
        self.vm.monitor("device_del " + self.now)
        line = self.wait("WERR", 20)
        self.say(line is not None, f"{n}: the program got an error after {time.monotonic() - begun:.1f} s ({line})")
        line = self.wait("GONE", 20)
        took = time.monotonic() - begun
        self.say(line is not None and took < QUICK, f"{n}: and the letter is gone after {took:.1f} s")
        self.plug(new, f"{n}: another stick after that")
        self.say((line := self.wait("STALE", 10)) == "STALE|0", f"{n}: the old open file can't write to it ({line})")
        time.sleep(1)
        self.say(self.bytes(new) == clean, f"{n}: and not one byte of it changed")

    def others(self):
        """Two sticks at once, a hub with a stick on it, and the mouse."""
        if self.name != "uhci":  # no third port there
            self.plug("A", "two sticks: the first")
            a = self.now
            self.vm.monitor("device_add " + self.stick("B", self.port[:-1] + str(int(self.port[-1]) + 1)))
            self.say(self.wait("STICK GONE", 3, False) is None, "two sticks: the first keeps its letter")
            b, self.now = self.now, a
            self.vm.monitor("device_del " + a)
            ok = self.wait("GONE", 5) and self.wait("STICK", 10)
            self.say(ok and ok.split("|", 2)[2] == self.sums["B"], f"two sticks: the first is pulled out, then the other has the letter ({ok})")
            self.now = b
            self.pull("two sticks: both out")
        if self.name.endswith("-hub") and self.name != "uhci-hub":
            self.plug("A", "on the hub")
            self.now = "h"
            self.pull("the hub is pulled out with its stick")
            self.vm.monitor("device_add usb-hub,id=h,bus=u.0,port=3")
            for _ in range(20):
                self.pump()
            self.plug("B", "the hub is back, a stick in it")
            self.pull("and out")
        self.keys("before the mouse goes")
        mouse = next(x for x in self.args if x.startswith("usb-mouse"))
        self.vm.monitor("device_del m")
        time.sleep(1.5)
        self.vm.monitor("device_add " + mouse)
        time.sleep(2.5)
        self.vm.monitor("info mice")
        for _ in range(10):
            self.pump()
        self.keys("the mouse was pulled out and is back")

    def bytes(self, s):
        return (self.folder / f"{s}.img").read_bytes()

    def start(self):
        vm = self.vm
        opt = SimpleNamespace(boot_limit=90)

        def desktop():
            im = vm.screen()
            time.sleep(1)
            return im is not None and smoke.is_desktop(im)
        why = smoke.wait_for(opt.boot_limit, vm, desktop)
        if why:
            return self.say(False, why + ", no desktop")
        time.sleep(5)
        vm.monitor('sendkey ctrl-alt-shift-t')  # The terminal with full rights asks first, and No is in front
        time.sleep(4)
        for k in ('right', 'ret'):
            vm.monitor('sendkey ' + k)
            time.sleep(0.5)
        time.sleep(4)
        vm.type('#include "E:/S.HC"\n')
        end = time.monotonic() + 40
        while "UT|START\n" not in vm.serial():
            if time.monotonic() > end:
                vm.screen()
                return self.say(False, "the test program doesn't start")
            time.sleep(0.3)
        return True

    def run(self):
        if not self.start():
            return
        if self.name.startswith("boot-in"):
            line = self.wait("STICK")
            self.say(line is not None and line.split("|", 2)[2] == self.sums["A"], f"in since start-up: {line}")
        else:
            if self.name == "ohci-hub":
                self.vm.monitor("device_add usb-hub,id=h,bus=u.0,port=3")
                for _ in range(20):
                    self.pump()
            self.plug("A", "first stick")
        self.pull("pulled out, idle")
        self.plug("B", "another one, same port")
        self.pull("and out")
        self.plug("B", "the same one again")
        self.keys("so far")

        for i in range(6):
            self.cut_write("BA"[i % 2], "AB"[i % 2], i)
        self.keys("during all that")

        line = self.ask("e", "EJECT")
        self.say(line == "EJECT|1", f"eject ({line})")
        self.pull("pulled out after that")

        self.others()

        good, first = 0, None
        for i in range(20):
            good += self.plug("AB"[i % 2], "") and self.pull("")
            if i == 3:
                first = self.ask("m", "MEM")
        last = self.ask("m", "MEM")
        self.say(good == 20, f"{good} of 20 changes in a row")
        for way in ("in", "out"):
            t = sorted(self.times[way])
            print(f"     {self.name}: plugged {way}: {t[0]:.1f} to {t[-1]:.1f} s, half of them under {t[len(t)//2]:.1f}", flush=True)
        grew = int(last.split("|")[1]) - int(first.split("|")[1]) if first and last else None
        self.say(grew is not None and grew < 100_000, f"memory in use grew by {grew} bytes in 16 changes")
        self.keys("at the end")
        for _ in range(20):
            self.pump()
        self.keys("and the last ones")
        self.vm.monitor("sendkey q 30")
        self.wait("END", 20)
        log = self.vm.serial()
        said, gone = log.count("pulled out without Eject"), log.count("removed\n")
        self.say(said == gone - 1, f"the log says {said} times that a stick wasn't ejected, for {gone} pulled out and one ejected")
        odd = sorted({x[11:] for x in log.splitlines() if any(w in x for w in ("timeout", "failed", "refused", "answer", "didn't"))})
        print(f"     {self.name}: in the log: {odd or 'no complaints'}", flush=True)


def main():
    image = Path(sys.argv[1]).resolve()
    names = sys.argv[2:] or list(PLACES)
    failed = []
    work = ROOT / "build/usbplug"
    work.mkdir(parents=True, exist_ok=True)
    for name in names:
        with tempfile.TemporaryDirectory(prefix=name + "-", dir=work) as d:
            began, t = time.time(), Test(image, name, Path(d))
            try:
                t.run()
            except Exception as x:  # noqa: BLE001
                t.say(False, repr(x))
                if t.vm.alive():  # CalicOS's own log all the same
                    t.vm.monitor("sendkey q 30")
                    time.sleep(3)
            finally:
                if t.failed:
                    t.vm.screen()
                t.stop.cancel()
                t.vm.stop()
                for f in ("serial.txt", "qemu.log", "screen.ppm"):
                    if (Path(d) / f).exists():
                        (work / f"{name}-{f}").write_bytes((Path(d) / f).read_bytes())
            print(f"     {name}: {time.time() - began:.0f} s", flush=True)
            failed += [f"{name}: {x}" for x in t.failed]
    print("FAILED: " + str(len(failed)) if failed else "ALL PASSED")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())

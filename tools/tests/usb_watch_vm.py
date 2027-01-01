#!/usr/bin/env python3
"""USB faults that a stick pulled out by hand doesn't show, made on purpose in QEMU.

    python3 -B tools/tests/usb_watch_vm.py build/calicos-REV.raw [inside] [mount] [swap] [start] [--source REV]

One machine for each name, all if none is given:

inside  The test program reaches into the kernel's USB driver: a finished TD that its queue still holds (on
        an even and on an odd tick), a port that reads as all ones, a controller that is silent for a while,
        addresses of a device we can't use on a hub, a stick on a hub that misses its first reset, a hub that falls silent, a hub whose messages fail.
mount   Sticks with faults: a partition that can't be read at first, one that never can next to a good
        stick, a card reader without a card, and a program that reads a new drive the moment it appears.
swap    Files is open on a stick, and another one takes its place: delete and paste must not touch it.
start   CalicOS starts from a stick that needs seconds until it is ready again.

--source: the commit the image was made from, when that isn't this working tree. The test program needs
the classes of its DskUsb.HC.
"""
import os
import signal
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path[:0] = [str(ROOT / "tools/tests"), str(ROOT / "tools/qemu")]
import smoke  # noqa: E402
import usb_plug_vm as up  # noqa: E402

USB = "src/System/Kernel/BlkDev/DskUsb.HC"
up.PLACES["inside"] = (up.ICH9 + ["-device", up.KBD + "1", "-device", up.MOUSE + "2", "-device", "qemu-xhci,id=x",
                                  "-device", "usb-hub,id=h,bus=u.0,port=3"], "3.2")
up.PLACES["mount"] = up.PLACES["swap"] = up.PLACES["xhci"]

SAVE = r'''
U0 UwSave(I64)
{
  U8 *n=MStrPrint("%C:/P.BIN",UsbLet),*b=CAlloc(100000);
  I64 ok=0;
  UtSay("UT|SAVING\n");
  try
    if (FileWrite(n,b,100000)) ok=1;
  catch
    Fs->catch_except=TRUE;
  UtSay("UT|SAVED|%d\n",ok);
  Free(b);
  Free(n);
}
'''
SAVE_KEYS = r'''
      case 'p': Spawn(&UwSave,NULL,"UwSave"); break;
'''
INSIDE = SAVE + r'''
I64 UwSym(U8 *name)
{//Where a kernel function or variable is that isn't public
  CHashExport *h=HashFind(name,Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (!h) {
    UtSay("UT|NONE|%s\n",name);
    throw('UwSym');
  }
  return h->val;
}

Bool UwHeld(Bool uhci,I64 odd)
{//A TD that is done, in a queue that still holds it. The first look must wait, and not for ever
  U32 *q=CAlloc(256),*t=CAlloc(256);
  I64 a,b,(*e_done)(U32 *q,U32 *t,I64 len),(*u_done)(U32 *q,U32 *t);
  e_done=UwSym("EIntrDone");
  u_done=UwSym("UIntrDone");
  t[1]=7;	//UHCI: 8 bytes came
  while (cnts.jiffies&1==odd) PAUSE
  while (cnts.jiffies&1!=odd) PAUSE
  if (uhci) a=(*u_done)(q,t);
  else a=(*e_done)(q,t,8);
  Sleep(20);
  if (uhci) b=(*u_done)(q,t);
  else b=(*e_done)(q,t,8);
  UtSay("UT|HELD|%d|%d|%d|%d\n",uhci,odd,a,b);
  Free(q);
  Free(t);
  return a==-1 && b==8;
}

U0 UwPorts(Bool ehci)
{//Port 1 reads as all ones, and something is plugged into the last one
  CUsbLHc **_l=UwSym("usb_lhc"),*l=*_l;
  CXhci **_x=UwSym("usb_hc"),*x=*_x;
  I64 i,n,off,step,now,bad,*_plug,*_bad;
  U8 *fake=CAlloc(0x1000),**_op;
  U0 (*lock)(),(*unlock)(),(*look)();
  lock=UwSym("UsbLock");
  unlock=UwSym("UsbUnlock");
  look=UwSym("UsbLook");
  if (ehci) {
    while (l->type!=1) l++;	//LHC_EHCI
    n=l->ports; _op=&l->op; _plug=&l->plug; _bad=&l->bad; off=0x44; step=4;
  } else {
    n=x->ports; _op=&x->op; _plug=&x->plug; _bad=&x->bad; off=0x400; step=16;
  }
  (*lock)();
  for (i=0;i<off+n*step;i+=4) *(fake+i)(U32 *)=*(*_op+i)(U32 *);
  *(fake+off)(U32 *)=0xFFFFFFFF;
  if (ehci) *(fake+off+(n-1)*step)(U32 *)=0x1003;
  else *(fake+off+(n-1)*step)(U32 *)=0x202E1;
  SwapI64(_op,&fake);
  (*look)();
  now=*_plug>>(n-1)&1;
  *_plug&=~(1<<(n-1));
  for (i=0;i<n;i++) *(*_op+off+i*step)(U32 *)=0xFFFFFFFF;
  for (i=0;i<4;i++) (*look)();
  bad=*_bad;
  SwapI64(_op,&fake);
  (*unlock)();
  Sleep(10000);
  UtSay("UT|PORTS|%d|%d|%d|%d\n",ehci,now,bad,*_bad);
  Free(fake);
}

CUsbDev *UwHub()
{
  CUsbDev ***_hub=UwSym("usb_hub"),**h=*_hub;
  while (!*h) h++;
  return *h;
}

U0 UwAddrs()
{
  CUsbLHc **_l=UwSym("usb_lhc"),*l=*_l;
  I64 i,c,n=0,*_cnt=UwSym("usb_lhc_cnt");
  for (c=0;c<*_cnt;c++)
    for (i=1;i<128;i++)
      if (l[c].addr_port[i]) n++;
  UtSay("UT|ADDRS|%d\n",n);
}

U0 UwInside()
{
  I64 i,ok=0;
  for (i=0;i<4;i++) ok+=UwHeld(i>>1,i&1);
  UtSay("UT|QUEUE|%d\n",ok);
  UwPorts(FALSE);
  UwPorts(TRUE);
}
'''
INSIDE_KEYS = SAVE_KEYS + r'''
      case 'i': UwInside; break;
      case 'a': UwAddrs; break;
      case 's':		//The hub falls silent: nothing in its queue (UHCI)
	*(UwHub->q_intr+1)=1;
	UtSay("UT|SILENT\n");
	break;
      case 'b':		//Its messages failed three times
	UwHub->hub_bad=3;
	UtSay("UT|SILENT\n");
	break;
'''
MOUNT = SAVE + r'''
U0 UwRead(I64)
{//Not with BlkRead: after the first time the disk cache answers, and there is no transfer to end
  U8 *b=MAlloc(65536);
  CHashExport *e=HashFind("UsbXfer",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  Bool (*xfer)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  xfer=e->val;
  while (TRUE) {
    (*xfer)(b,0,128,FALSE);
    Yield;
  }
}

U0 UwKill(I64)
{//End a task in the middle of a transfer, again and again
  I64 i,l=0;
  CTask *t;
  for (i=0;i<20;i++) {
    t=Spawn(&UwRead,NULL,"UwRead");
    Sleep(20+i*3);
    Kill(t,FALSE);
    Sleep(100);
  }
  UtSay("UT|KILLED\n");
  UtStick(UsbLet);
}

I64 uw_breaks=0;
U0 UwReadBreak(I64)
{
  try UwRead(0);
  catch {
    uw_breaks++;
    Fs->catch_except=TRUE;
  }
}

U0 UwBreak(I64)
{//<CTRL-ALT-c> in the middle of a transfer, pressed once or twice. The same as BREAK_FOCUS_USER in Sched.HC
  I64 i,k;
  CTask *t;
  for (i=0;i<20;i++) {
    t=Spawn(&UwReadBreak,NULL,"UwReadBreak");
    Sleep(20+i*3);
    for (k=0;k<=(i&1);k++)
      if (LBtr(&t->task_flags,TASKf_BREAK_LOCKED))
	LBts(&t->task_flags,TASKf_PENDING_BREAK);
      else if (uw_breaks==i) {
	t->wake_jiffy=0;
	t->rip=&Break;
      }
    Sleep(300);
    if (uw_breaks!=i+1) break;
  }
  UtSay("UT|BREAKS|%d\n",uw_breaks);
  UtStick(UsbLet);
}

I64 uw_grabs=0;

U0 UwGrab(I64)
{//Read from every USB drive (L: and up) the moment it is there, again and again
  CDrv *dv;
  I64 l;
  U8 *b=MAlloc(BLK_SIZE);
  while (!ut_end) {
    for (l='L';l<='Z';l++) {
      dv=&blkdev.drvs[l-'A'];
      if (dv->dv_signature==DRV_SIGNATURE_VAL)
	try {
	  BlkRead(dv,b,dv->drv_offset,1);
	  uw_grabs++;
	} catch
	  Fs->catch_except=TRUE;
    }
    Yield;
  }
}
'''
MOUNT_KEYS = SAVE_KEYS + r'''
      case 'x': Spawn(&UwKill,NULL,"UwKill"); break;
      case 'z': Spawn(&UwBreak,NULL,"UwBreak"); break;
      case 'g':
	Spawn(&UwGrab,NULL,"UwGrab");
	UtSay("UT|GRAB\n");
	break;
      case 'h': UtSay("UT|GRABS|%d\n",uw_grabs); break;
'''
SWAP = r'''
CTask *uw_files=NULL,*uw_main=NULL;

U0 UwKey(I64 k)
{
  TaskMsg(uw_files,0,MSG_KEY_DOWN,k,0,0);
}

U0 UwDo(I64 k)
{//What Files makes of a key. Its windows take the keyboard, so nothing else may be typed meanwhile
  U8 *s;
  if (k=='o') {
    s=MStrPrint("Explorer(\"%C:/\");\n",UsbLet);
    uw_files=User("%s",s);
    Free(s);
  } else {
    if (k=='c') UwKey('g');
    UwKey(k);
    if (k=='c') UwKey('C');
  }
  Sleep(4000);
  s=MStrPrint("%C:/DATA.BIN",UsbLet);
  UtSay("UT|HAS|%d|%d\n",ToBool(FileFind(s)),ToBool(FileFind("C:/DATA.BIN")));
  Free(s);
  Sleep(3000);
  WinFocus(uw_main);
  UtSay("UT|DONE\n");
}
'''
SWAP_KEYS = r'''
      case 'o':
      case 'd':
      case 'c':
      case 'v':
	uw_main=Fs;
	if (ch=='d') ch='-';
	Spawn(&UwDo,ch,"UwDo");
	break;
'''
PARTS = {"inside": (INSIDE, INSIDE_KEYS), "mount": (MOUNT, MOUNT_KEYS), "swap": (SWAP, SWAP_KEYS)}


def guest(name, rev):
    text, keys = PARTS[name]
    if name == "inside":
        usb = (subprocess.run(["git", "show", f"{rev}:{USB}"], cwd=ROOT, check=True, capture_output=True).stdout.decode("latin-1")
               if rev else (ROOT / USB).read_text("latin-1"))
        text = usb[usb.index("class CUsbRing"):usb.index("//Which kinds of controller")] + text
    g = PLAIN.replace("U0 UtMain()", text + "\nU0 UtMain()", 1).replace("      case 'q':", keys.strip("\n") + "\n      case 'q':", 1)
    return g


PLAIN = up.GUEST


def stick_with_table(path, seed):
    """A stick with a partition table: its one partition begins at block 2048. Returns what its file adds up to."""
    part = path.with_suffix(".part")
    total = up.make_stick(part, seed)
    table = bytearray(512)
    size = part.stat().st_size//512
    table[446:462] = bytes([0, 1, 1, 0, 14, 254, 255, 255]) + (2048).to_bytes(4, "little") + size.to_bytes(4, "little")
    table[510:] = b"\x55\xaa"
    with path.open("wb") as f:
        f.write(table)
        f.seek(2048*512)
        f.write(part.read_bytes())
    part.unlink()
    return total


class Redir:
    """A stick with a fault, tools/tests/usb_fault_stick.py."""
    n = 0

    def __init__(self, folder, image, *options, speed="high"):
        Redir.n += 1
        self.id, self.log, self.sock = f"f{Redir.n}", folder / f"f{Redir.n}.log", folder / f"f{Redir.n}.sock"
        self.cmd = [sys.executable, "-B", str(ROOT / "tools/tests/usb_fault_stick.py"), str(self.sock), str(image),
                    "--speed", speed, "--log", str(self.log), *options]
        self.p = None

    def begin(self):
        end = time.monotonic() + 10
        while not self.sock.exists() and time.monotonic() < end:
            time.sleep(0.1)
        self.p = subprocess.Popen(self.cmd, stderr=subprocess.DEVNULL)

    def plug(self, t, port):
        t.vm.monitor(f"chardev-add socket,id=c{self.id},path={self.sock},server=on,wait=off")
        time.sleep(0.5)
        t.vm.monitor(f"device_add usb-redir,id={self.id},chardev=c{self.id},bus=u.0,port={port}")
        self.begin()

    def pull(self, t):
        t.vm.monitor(f"device_del {self.id}")
        self.end()

    def end(self):
        if self.p:
            self.p.send_signal(signal.SIGTERM)
            try:
                self.p.wait(20)
            except subprocess.TimeoutExpired:
                self.p.kill()
                self.p.wait()

    def count(self, what):
        return self.log.read_text().count(what) if self.log.exists() else 0


def timed(t, what, begin, limit, want=None):
    """Do BEGIN, and wait for WHAT. (the line or None, a text with the time)"""
    begun = time.monotonic()
    begin()
    line = t.wait(what, limit, False)
    good = line is not None and (want is None or line.split("|", 2)[2] == want)
    return good, f"after {time.monotonic() - begun:.1f} s: {line}"


def slow_flush(t, port, speed):
    """Pulled out while it works on a flush, which may take 30 s."""
    r = Redir(t.folder, t.folder / "A.img", "--flush", "slow", speed=speed)
    r.plug(t, port)
    t.wait("STICK", 12)
    t.ask("p", "SAVING")
    early = t.wait("SAVED", 3, False)
    ok, said = timed(t, "SAVED", lambda: t.vm.monitor(f"device_del {r.id}"), 12)
    took = float(said.split()[1])
    t.say(early is None and ok and said.endswith("|0") and took < 1.5, f"pulled out during a slow flush: the program has its error {said} (before: {early})")
    t.wait("GONE", 6, False)
    r.end()


def inside(t):
    slow_flush(t, "3.2", "full")
    first = t.ask("a", "ADDRS")
    for _ in range(5):
        t.vm.monitor("device_add usb-ccid,id=s,bus=u.0,port=3.2")
        for _ in range(25):
            t.pump()
        t.vm.monitor("device_del s")
        for _ in range(20):
            t.pump()
    last = t.ask("a", "ADDRS")
    t.say(first is not None and first == last, f"a device we can't use, five times on a hub: {first} before, {last} after")

    r = Redir(t.folder, t.folder / "A.img", "--deaf", "2", speed="full")
    ok, said = timed(t, "STICK", lambda: r.plug(t, "3.2"), 10, t.sums["A"])
    t.say(ok, f"one on a hub that answers only after a second reset: there {said}")
    r.pull(t)
    t.wait("GONE", 4, False)

    for key, why, limit in (("s", "the hub falls silent", 25), ("b", "the hub's messages fail", 6)):
        t.plug("A", why + ": before")
        for _ in range(25):  # Until the hub has nothing more to tell about that one
            t.pump()
        t.ask(key, "SILENT")
        ok, said = timed(t, "GONE", lambda: t.vm.monitor("device_del " + t.now), limit)
        t.say(ok, f"{why}: pulled out, gone {said}")
        if ok:
            ok, said = timed(t, "STICK", lambda: t.vm.monitor("device_add " + t.stick("B")), limit, t.sums["B"])
            t.say(ok, f"{why}: another one in, there {said}")
            ok, said = timed(t, "GONE", lambda: t.vm.monitor("device_del " + t.now), 6)
            t.say(ok, f"{why}: and out, gone {said}")
        t.lost = 0
        t.vm.monitor("device_del h")  # A new hub for the next one
        t.wait("GONE", 4, False)
        t.vm.monitor("device_add usb-hub,id=h,bus=u.0,port=3")
        for _ in range(30):
            t.pump()
    t.vm.monitor("sendkey i 30")
    line = t.wait("QUEUE", 10)
    for x in [x for x in t.vm.serial().splitlines() if x.startswith("UT|HELD")]:
        uhci, odd, a, b = map(int, x.split("|")[2:])
        t.say((a, b) == (-1, 8), f"a finished TD its queue still holds, {'UHCI' if uhci else 'EHCI'}, {'odd' if odd else 'even'} tick: "
                                 f"the first look says {a} (-1: wait), 20 ms later {b}")
    for n in ("xHCI", "EHCI"):
        line = t.wait("PORTS", 30)
        _, _, now, bad, later = (line or "PORTS|0|0|0|0").split("|")
        t.say(now == "1", f"{n}: port 1 reads as all ones, the change at the last port is seen ({line})")
        t.say(int(bad) >= 3 and later == "0", f"{n}: silent four times, and looked at again 10 s later ({line})")
    t.keys("at the end")


def mount(t):
    d = t.folder
    slow_flush(t, 3, "high")
    total = stick_with_table(d / "P.img", 9)
    r = Redir(d, d / "P.img", "--fault", "stall-data:block=2048:times=3")
    ok, said = timed(t, "STICK", lambda: r.plug(t, 3), 25, total)
    t.say(ok, f"its partition can't be read at first ({r.count('fault=')} errors): there {said}")
    ok, said = timed(t, "GONE", lambda: r.pull(t), 10)
    t.say(ok, f"and out {said}")

    r = Redir(d, d / "P.img", "--fault", "stall-data:block=2048:times=1000")
    ok, said = timed(t, "STICK", lambda: r.plug(t, 3), 8)
    t.say(not ok, f"one whose partition can never be read gets no letter {said}")
    ok, said = timed(t, "STICK", lambda: t.vm.monitor("device_add " + t.stick("B", 4)), 20, t.sums["B"])
    t.say(ok, f"a good stick next to it does {said}")
    b = t.now
    r.pull(t)
    t.say(t.wait("GONE", 4, False) is None, "the bad one is pulled out, the good one stays")
    t.vm.monitor("device_del " + b)
    t.wait("GONE", 6, False)

    r = Redir(d, d / "P.img", "--empty")
    r.plug(t, 3)
    for _ in range(80):
        t.pump()
    n = r.count("READ CAPACITY")
    t.say(0 < n < 4, f"a card reader without a card was asked {n} times for its size in 8 s")
    r.pull(t)
    time.sleep(2)

    t.plug("A", "before a task is ended")
    killed = t.ask("x", "KILLED")
    line = t.wait("STICK", 12, False)
    t.say(killed and line is not None and line.split("|", 2)[2] == t.sums["A"], f"a task was ended 20 times while it read: the stick can still be read ({killed}, {line})")
    broke = t.ask("z", "BREAKS")
    line = t.wait("STICK", 12, False)
    t.say(broke == "BREAKS|20" and line is not None and line.split("|", 2)[2] == t.sums["A"],
          f"Ctrl-Alt-C 20 times while a program read: the stick can still be read ({broke}, {line})")
    t.vm.monitor("device_del " + t.now)
    t.say(t.wait("GONE", 12, False) is not None, "and is gone when it is pulled out")

    t.ask("g", "GRAB")
    good = 0
    for i in range(6):
        ok, said = timed(t, "STICK", lambda: t.vm.monitor("device_add " + t.stick("AB"[i % 2])), 12, t.sums["AB"[i % 2]])
        if not ok:
            break
        good += 1
        t.vm.monitor("device_del " + t.now)
        if not t.wait("GONE", 12, False):
            break
    t.say(good == 6, f"a program reads each new drive at once: {good} of 6 sticks came and went ({said}; {t.ask('h', 'GRABS')})")
    t.keys("at the end")


def swap(t):
    def files(key, picture=""):
        """Nothing is typed or plugged meanwhile. What the program found after 4 s, and a picture of that."""
        t.vm.monitor(f"sendkey {key} 30")
        line, end, at = None, time.monotonic() + 20, t.at
        while "UT|DONE" not in t.vm.serial()[at:] and time.monotonic() < end:
            time.sleep(0.2)
            if line is None and "UT|HAS" in t.vm.serial()[at:]:
                line = t.wait("HAS", 1)
                if picture:  # It may have asked or said something. Otherwise Escape ends Files
                    if im := t.vm.screen():
                        im.save(ROOT / f"build/usbwatch/swap-{picture}.png")
                    t.vm.monitor("sendkey esc 30")
        t.wait("DONE", 2)
        return line

    for what, key in (("paste", "v"), ("delete", "d")):
        t.plug("A", what + ": before")
        files("o")
        if what == "paste":
            files("c")
        t.vm.monitor("device_del " + t.now)
        t.wait("GONE")
        t.plug("B", what + ": another stick in its place")
        line = files(key, what)
        t.say(line == "HAS|1|0", f"{what} in a Files window from before ({line}): the other stick's file is "
                                 f"{'still there' if line and line[4] == '1' else 'GONE'}, {'nothing' if line and line[-1] == '0' else 'A FILE'} was copied")
        t.vm.monitor("device_del " + t.now)
        t.wait("GONE")


def start(image, folder):
    """Not a Test: the stick is the only disk."""
    failed = []
    for ctl, device, speed in (("xHCI", "qemu-xhci", "high"), ("EHCI", "usb-ehci", "high")):
        r = Redir(folder, image, "--again", "2.5", speed=speed)
        vm = smoke.VM("usbwatch-start", ["-chardev", f"socket,id=c,path={r.sock},server=on,wait=on", "-device", f"{device},id=u",
                                         "-device", "usb-redir,id=r,chardev=c,bus=u.0,bootindex=1"], folder)
        began = time.monotonic()
        try:
            r.begin()

            def desktop():
                im = vm.screen()
                time.sleep(1)
                return im is not None and smoke.is_desktop(im)
            why = smoke.wait_for(150, vm, desktop)
            n = r.count("READ CAPACITY")
            text = f"start: {ctl}: from a stick that needs 2.5 s after a reset: {why or 'the desktop'} after {time.monotonic() - began:.0f} s, asked {n} times for its size"
            print(("FAIL " if why else "ok   ") + text, flush=True)
            if why:
                failed.append(text)
                im = vm.screen()
                if im:
                    im.save(ROOT / f"build/usbwatch/start-{ctl}.png")
        finally:
            vm.stop()
            r.end()
            r.sock.unlink(missing_ok=True)
    return failed


def main():
    args = sys.argv[1:]
    rev = None
    if "--source" in args:
        i = args.index("--source")
        rev = args[i + 1]
        del args[i:i + 2]
    image, names, failed = Path(args[0]).resolve(), args[1:] or [*PARTS, "start"], []
    work = ROOT / "build/usbwatch"
    work.mkdir(parents=True, exist_ok=True)
    for name in names:
        with tempfile.TemporaryDirectory(prefix=name + "-", dir=work) as d:
            d, began = Path(d), time.time()
            if name == "start":
                failed += start(image, d)
            else:
                up.GUEST = guest(name, rev)
                t = up.Test(image, name, d)
                try:
                    if t.start():
                        {"inside": inside, "mount": mount, "swap": swap}[name](t)
                except Exception as x:  # noqa: BLE001
                    t.say(False, repr(x))
                finally:
                    if t.vm.alive():
                        t.vm.screen()
                        t.vm.monitor("sendkey q 30")
                        time.sleep(3)
                    t.stop.cancel()
                    t.vm.stop()
                failed += t.failed
            for f in ("serial.txt", "qemu.log", "screen.ppm"):
                if (d / f).exists():
                    os.replace(d / f, work / f"{name}-{f}")
            print(f"     {name}: {time.time() - began:.0f} s", flush=True)
    print(f"FAILED: {len(failed)}" if failed else "ALL PASSED")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())

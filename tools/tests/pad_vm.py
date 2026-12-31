#!/usr/bin/env python3
"""USB game controllers in CalicOS: python3 -B tools/tests/pad_vm.py build/calicos-REV.raw [xhci uhci ohci ehci]

Starts the image with a pretended controller (usb_pad.py) behind each kind of USB controller, moves its stick,
presses buttons, and compares what programs see in pads[]. A USB tablet is there too and must stay a pointer.
About half a minute each.
"""
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
# name, the USB controller, kinds with their speed
HOSTS = {
    "xhci": ("qemu-xhci,id=u", (("daptor", 1), ("pad", 1), ("two", 1))),
    "uhci": ("ich9-usb-uhci1,id=u", (("daptor", 0), ("pad", 1))),
    "ohci": ("pci-ohci,id=u", (("daptor", 0), ("pad", 1))),
    "ehci": ("usb-ehci,id=u", (("daptor", 2), ("pad", 2))),
}
STEPS = ("0 0 -", "-1 0 1", "1 0 2,12", "0 -1 -", "0 1 3", "0 0 -")
PROGRAM = rb'''
U8 pt[8192],pl[512],pn[512];
I64 pj,pk;
*pt=*pl=0;
for (pk=0;pk<1200;pk++) {
  *pn=0;
  for (pj=0;pj<PAD_MAX;pj++)
    if (pads[pj].on)
      CatPrint(pn,"%d %d %d %d %d %d %X %X %s\n",pj,pads[pj].btn_n,pads[pj].ax[0],pads[pj].ax[1],pads[pj].hat,
	    pads[pj].dir,pads[pj].btns,pads[pj].axes,pads[pj].name);
  if (StrCmp(pn,pl) && StrLen(pt)<7000) {
    StrCpy(pl,pn);
    CatPrint(pt,"%s;\n",pn);
    FileWrite("::/Home/PadT.TXT",pt,StrLen(pt));
  }
  Sleep(50);
}
;
'''


def wanted(kind, step):
    """(direction, buttons) for each controller in the device."""
    x, y, b = step.split()
    x, y = int(x), int(y)
    n = sum(1 << int(k) - 1 for k in b.split(",")) if b != "-" else 0

    def way(x, y):
        return (y < 0) | (y > 0) << 1 | (x < 0) << 2 | (x > 0) << 3
    if kind == "two":
        return [(way(x, y), n & 15), (way(-x, -y), n >> 4 & 15)]
    return [(way(x, y), n)]


def one(image, host, kind, speed, folder):
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/PadT.HC", data=PROGRAM)
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/PadT\\";\\n");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    port = [socket.create_server(("127.0.0.1", 0)) for _ in range(2)]
    data, ctl = (s.getsockname()[1] for s in port)
    for s in port:
        s.close()
    log = open(folder / f"{host}-{kind}.log", "w")
    pad = subprocess.Popen([sys.executable, "-B", str(ROOT / "tools/tests/usb_pad.py"), "--port", str(data),
                            "--control", str(ctl), "--kind", kind, "--speed", str(speed)], stderr=log)
    time.sleep(1)
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0",
         "-device", HOSTS[host][0], "-device", "usb-tablet,bus=u.0" + (",usb_version=2" if host == "ehci" else ""),
         "-chardev", f"socket,id=pad,host=127.0.0.1,port={data}", "-device", "usb-redir,chardev=pad,bus=u.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def wait(seconds):
        for _ in range(int(seconds * 4)):
            vm.stdin.write(b"info status\n")  # see slot_vm.start
            vm.stdin.flush()
            time.sleep(0.25)

    def text():
        return sv.run("mtype", "-i", c, "::/Home/PadT.TXT", ok=False).decode(errors="replace")
    try:
        end = time.time() + 40
        while time.time() < end and ";" not in text() and vm.poll() is None:
            wait(1)
        with socket.create_connection(("127.0.0.1", ctl)) as s:
            for step in STEPS:
                s.sendall((step + "\n").encode())
                wait(0.8)
        wait(2)
        got = text()
        vm.stdin.write(f"screendump {folder}/{host}-{kind}.ppm\n".encode())
        vm.stdin.flush()
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
        pad.kill()
        pad.wait()
        log.close()
    (folder / f"{host}-{kind}.txt").write_text(got)
    states = []
    for part in got.split(";\n"):
        rows = re.findall(r"^\d+ \d+ -?\d+ -?\d+ -?\d+ (\d+) ([0-9A-F]+) ", part, re.M)
        if rows:
            states.append([(int(d), int(b, 16)) for d, b in rows])
    at = 0
    for step in STEPS:  # In this order. Others may lie between: a stick and a button need not change together
        want = wanted(kind, step)
        while at < len(states) and states[at] != want:
            at += 1
        if at == len(states):
            return f"FAIL {host} {kind}: '{step}' never seen, {len(states)} states"
    return f"ok   {host} {kind}: {len(STEPS)} steps right"


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / "build/padvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    bad = 0
    for host in sys.argv[2:] or HOSTS:
        for kind, speed in HOSTS[host][1]:
            res = one(image, host, kind, speed, folder)
            print(res, flush=True)
            bad += not res.startswith("ok")
    print(f"{bad} failed" if bad else "all passed")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

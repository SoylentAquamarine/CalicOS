#!/usr/bin/env python3
"""A screen whose memory is far above 4 GB, as Intel's graphics have it since about 2019 (256 GB on the HP laptop).

  python3 -B tools/tests/high_screen_vm.py IMAGE

QEMU has no such graphics card. So a card of plain memory (ivshmem) gets its place there from the firmware, and
at the kernel's first instruction the debugger puts that address where the loader left the real screen's. What the
kernel then paints is in a file of this computer: the start-up text first, later the desktop, with write combining.
"""
import argparse
import re
import shutil
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.qemu.desktop import is_desktop  # noqa: E402
from tools.tests import slot_vm as sv  # noqa: E402
from tools.tests.efi_m5 import INFO  # noqa: E402
from tools.tests.efi_m6 import Gdb, spin  # noqa: E402
from tools.tests.ssh_server_vm import keys_file  # noqa: E402

WORK = ROOT / "build/high_screen"
W, H = 1600, 900
FAILED = []


def say(ok, what, more=""):
    print("ok  " if ok else "FAIL", what, "" if ok else str(more)[-900:], flush=True)
    if not ok:
        FAILED.append(what)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    a = p.parse_args()
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    disk, memory = WORK / "disk.raw", WORK / "screen"
    sv.tagged(a.image.resolve(), disk)
    c = f"{disk}@@{sv.C * 512}"
    sv.run("mdel", "-i", c, "::/VIDEO.TXT")  # the screen's own size
    sv.run("mmd", "-i", c, "::/etc/ssh", ok=False)
    (WORK / "Keys.HC").write_bytes(keys_file(WORK))
    sv.run("mcopy", "-o", "-i", c, WORK / "Keys.HC", "::/etc/ssh/Keys.HC")
    (WORK / "STARTUP.TXT").write_text("show-text\n")
    sv.run("mcopy", "-o", "-i", c, WORK / "STARTUP.TXT", "::/STARTUP.TXT")
    _, entry = spin(sv.run("mtype", "-i", c, "::/Kernel.BIN.C"), b"K")
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", WORK / "vars.fd")
    with open(memory, "wb") as f:
        f.truncate(16 << 20)
    with socket.create_server(("127.0.0.1", 0)) as s:
        port = s.getsockname()[1]
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-cpu", "host", "-smp", "4", "-m", "4096", "-display", "none",
         "-vga", "none", "-device", f"VGA,xres={W},yres={H}", "-monitor", f"unix:{WORK}/monitor,server=on,wait=off",
         "-gdb", f"unix:{WORK}/gdb,server=on,wait=off", "-S", "-serial", f"file:{WORK}/serial",
         "-fw_cfg", "name=opt/ovmf/X-PciMmio64Mb,string=262144",
         "-object", f"memory-backend-file,id=m,share=on,mem-path={memory},size=16M", "-device", "ivshmem-plain,memdev=m,addr=9",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,file={WORK}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={disk}", "-device", "ide-hd,drive=d,bus=ide.0",
         "-nic", f"user,model=e1000e,hostfwd=tcp:127.0.0.1:{port}-:22"])

    def monitor(command):
        with socket.socket(socket.AF_UNIX) as s:
            s.settimeout(10)
            s.connect(f"{WORK}/monitor")
            text = b""
            while not text.endswith(b"(qemu) "):
                text += s.recv(4096)
            s.sendall(command.encode() + b"\n")
            text = b""
            while not text.endswith(b"\n(qemu) "):
                text += s.recv(65536)
        return text.decode("latin-1").replace("\r", "")

    def picture(name):
        im = Image.frombytes("RGB", (W, H), memory.read_bytes()[:W * H * 4], "raw", "BGRX")
        im.save(WORK / f"{name}.png")
        return im

    def ssh(code):
        try:
            return subprocess.run(
                ["ssh", "-n", "-F", "none", "-p", str(port), "-i", WORK / "user", "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none",
                 "-o", f"UserKnownHostsFile={WORK}/known", "-o", "GlobalKnownHostsFile=none", "-o", "HostKeyAlias=calicos",
                 "-o", "StrictHostKeyChecking=yes", "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=5",
                 "temple@127.0.0.1", code], capture_output=True, timeout=20).stdout.decode("latin-1")
        except subprocess.TimeoutExpired:
            return ""
    try:
        for _ in range(60):
            if vm.poll() is not None:
                sys.exit(f"QEMU ended with {vm.returncode}")
            if (WORK / "gdb").exists() and (WORK / "monitor").exists():
                break
            time.sleep(0.5)
        gdb = Gdb(WORK / "gdb")
        gdb.s.settimeout(120)
        gdb.run_to(0x7C20 + entry)
        m = re.search(r"device +9, function 0:.*?BAR2: 64 bit prefetchable memory at (0x[0-9a-f]+)", monitor("info pci"), re.S)
        at = int(m[1], 16) if m else 0
        say(at >= 1 << 38, f"the firmware put the card at {at:#x}", monitor("info pci"))
        info = bytes.fromhex(gdb(f"m{0x7C00 + INFO:x},28"))
        sig, mode, old, w, h, pitch = struct.unpack_from("<IIQ3I", info)
        say((sig, w, h) == (0x49464554, W, H), f"the loader chose the screen's own size, {w}x{h}, at {old:#x}")
        # Memory and nothing else on: what the firmware does for a real screen.
        monitor("o /w 0xcf8 0x80004804")
        monitor("o /h 0xcfc 0x2")
        gdb(f"M{0x7C00 + INFO + 8:x},8:{struct.pack('<Q', at).hex()}")
        gdb("c", False)
        end, text = time.time() + 60, 0
        while time.time() < end and not text:
            time.sleep(0.5)
            text = sum(x > 128 for x in picture("text").convert("L").tobytes())
        say(1000 < text < W * H // 4, "the start-up text is on it", text)
        end, done = time.time() + 180, False
        while time.time() < end and not done:
            time.sleep(3)
            done = "up-ok" in ssh('if (desktop_drawn) "up-ok\\n";')
        time.sleep(3)
        im = picture("desktop")
        say(done and is_desktop(im), "the desktop is on it")
        got = ssh('"wc %d at %X size %d %d\\n",efi_wc,efi_fb->fb,efi_fb->width,efi_fb->height;')
        say(f"wc 1 at {at:X} size {W} {H}" in got, "with write combining", got)
    finally:
        vm.kill()
        vm.wait()
    print(f"{len(FAILED)} failed" if FAILED else "all passed")
    return bool(FAILED)


if __name__ == "__main__":
    sys.exit(main())

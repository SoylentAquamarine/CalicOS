#!/usr/bin/env python3
"""A whole update try in QEMU, UEFI: python3 -B tools/tests/slot_vm.py build/calicos-REV.raw [good] [bad]

good: system B is a copy of A. It is tried once, must report in after two minutes, and must start
again by itself afterwards. bad: B's desktop doesn't compile. It must write "failed" and restart into
A by itself. Which system ran is read from a file each one writes. About 4 minutes each, at the same time.
"""
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_rec as sr  # noqa: E402

FW = Path("/usr/share/edk2/x64")
C, ESP = 63, 616448
ENV = dict(os.environ, MTOOLS_SKIP_CHECK="1")
MARK = b"//Boot menu digit, passed by"
SAY = b'\nFileWrite("::/Logs/Ran.TXT","%s",1);\n'


def run(*args, data=None, ok=True):
    r = subprocess.run([str(a) for a in args], input=data, capture_output=True, env=ENV, timeout=120)
    if ok and r.returncode:
        raise RuntimeError(f"{args[0]}: {r.stderr.decode(errors='replace')[-300:]}")
    return r.stdout


def record(raw):
    with raw.open("rb") as f:
        f.seek(C*512)
        serial = int.from_bytes(f.read(512)[67:71], "little")
        f.seek((C + sr.FIRST)*512)
        left = f.read(512)
        f.seek((C + sr.SECOND)*512)
        return serial, (left, f.read(512))


def prepare(image, raw, bad):
    shutil.copyfile(image, raw)
    c, esp = f"{raw}@@{C*512}", f"{raw}@@{ESP*512}"
    with tempfile.TemporaryDirectory(dir=raw.parent) as d:
        run("mcopy", "-s", "-Q", "-n", "-i", c, "::/System", d)
        top = Path(d) / "System"
        once = top / "StartUp/Once.HC"
        text = once.read_bytes()
        if text.count(MARK) != 1:
            raise RuntimeError("Once.HC has changed: no place for the marker")
        once.write_bytes(text.replace(MARK, SAY % b"A" + MARK))
        run("mcopy", "-o", "-i", c, once, "::/System/StartUp/Once.HC")
        once.write_bytes(text.replace(MARK, SAY % b"B" + MARK))
        if bad:
            (top / "Desktop/Classic.HC").write_bytes(b"This is no program;\n")
        top.rename(Path(d) / "SystemB")
        run("mcopy", "-s", "-Q", "-i", c, Path(d) / "SystemB", "::/")
    # The finished image is marked for a USB stick. Here it is a SATA disk, as after an install.
    kernel = run("mtype", "-i", esp, "::/Kernel.BIN.C")
    if b"CALICOS-DEV-USB!" not in kernel:
        raise RuntimeError("the kernel has no mark for its disk")
    kernel = kernel.replace(b"CALICOS-DEV-USB!", b"CALICOS-DEV-SATA")
    for drive in (c, esp):
        for file in ("Kernel.BIN.C", "KernelB.BIN.C"):
            run("mcopy", "-o", "-i", drive, "-", "::/" + file, data=kernel)
    serial, pair = record(raw)
    pair = list(pair)
    for step in ((sr.INIT, sr.A, b"A"*16), (sr.WANT, sr.B, b"B"*16)):
        new = sr.next_record(pair, serial, *step)
        pair[sr.overwrite(pair, serial)] = new
    with raw.open("r+b") as f:
        for at, block in zip((sr.FIRST, sr.SECOND), pair):
            f.seek((C + at)*512)
            f.write(block)


def start(raw, folder, seconds, until=None):
    """Run for at most SECONDS, or until UNTIL(record, who) is true, looked at from outside."""
    shutil.copyfile(FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-serial", f"file:{folder}/serial", "-monitor", f"unix:{folder}/m.sock,server,nowait",
         "-drive", f"if=pflash,format=raw,readonly=on,file={FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"])
    try:
        began = seen = time.time()
        while time.time() - began < seconds and vm.poll() is None:
            time.sleep(3)
            # QEMU's firmware sometimes (7 of 36 starts, 30 Dec 2026) stops after clearing the screen,
            # before it loads anything of ours. Only that is reset here: a loader that has begun
            # and then hangs must fail the test.
            out = (folder / "serial").read_bytes() if (folder / "serial").exists() else b""
            if out.rfind(b"\x1b[8;042;160t") <= out.rfind(b"BdsDxe: starting"):
                seen = time.time()
            elif time.time() - seen > 15:
                print(f"{folder.name}: the firmware hung before our loader; reset", flush=True)
                run("socat", "-t1", "-", f"unix-connect:{folder}/m.sock", data=b"system_reset\n", ok=False)
                seen = time.time()
            if until and until(state(raw), who(raw)):
                time.sleep(3)
                break
        run("socat", "-t1", "-", f"unix-connect:{folder}/m.sock", data=f"screendump {folder}/end.ppm\n".encode(), ok=False)
        return time.time() - began
    finally:
        vm.kill()
        vm.wait()


def state(raw):
    serial, pair = record(raw)
    which = sr.choose(pair, serial)
    if which > sr.RIGHT:
        return None
    p = pair[which]
    return "?AB"[p[sr.OFF_ACTIVE]], ("settled", "wanted", "started")[p[sr.OFF_STATE]]


def who(raw):
    return run("mtype", "-i", f"{raw}@@{C*512}", "::/Logs/Ran.TXT", ok=False).decode(errors="replace")


def forget(raw):
    run("mdel", "-i", f"{raw}@@{C*512}", "::/Logs/Ran.TXT", ok=False)


def test(image, name, results):
    folder = ROOT / "build" / f"slotvm-{name}"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    bad = []
    try:
        prepare(image, raw, name == "bad")
        print(f"{name}: before the try {state(raw)}", flush=True)
        took = start(raw, folder, 90, lambda s, w: w and s[1] == "started")
        print(f"{name}: after {took:.0f} s {state(raw)}, ran {who(raw)!r}", flush=True)
        if name == "good":
            if (state(raw), who(raw)) != (("A", "started"), "B"):
                bad.append("B wasn't tried, or not marked")
            # Stopped before it reported in: a power cut. A must come back.
            forget(raw)
            start(raw, folder, 90, lambda s, w: w)
            print(f"good: power cut during the try, then {state(raw)}, ran {who(raw)!r}", flush=True)
            if (state(raw), who(raw)) != (("A", "settled"), "A"):
                bad.append("A didn't come back after the power cut")
            prepare(image, raw, False)
            took = start(raw, folder, 260, lambda s, w: s == ("B", "settled"))
            print(f"good: tried again, after {took:.0f} s {state(raw)}, ran {who(raw)!r}", flush=True)
            if (state(raw), who(raw)) != (("B", "settled"), "B"):
                bad.append("B didn't report in")
            forget(raw)
            start(raw, folder, 90, lambda s, w: w)
            print(f"good: next start {state(raw)}, ran {who(raw)!r}", flush=True)
            if (state(raw), who(raw)) != (("B", "settled"), "B"):
                bad.append("B doesn't stay")
        else:
            prepare(image, raw, True)
            took = start(raw, folder, 300, lambda s, w: s == ("A", "settled") and w == "A")
            print(f"bad: after {took:.0f} s {state(raw)}, ran {who(raw)!r}", flush=True)
            if (state(raw), who(raw)) != (("A", "settled"), "A"):
                bad.append("didn't go back to A by itself")
    except (RuntimeError, OSError, subprocess.SubprocessError) as exc:
        bad.append(str(exc))
    results[name] = bad


def main():
    image = Path(sys.argv[1])
    names = sys.argv[2:] or ["good", "bad"]
    results = {}
    jobs = [threading.Thread(target=test, args=(image, n, results)) for n in names]
    for j in jobs:
        j.start()
    for j in jobs:
        j.join()
    for n in names:
        print("FAIL" if results[n] else "PASS", n, "; ".join(results[n]))
    return int(any(results.values()))


if __name__ == "__main__":
    sys.exit(main())

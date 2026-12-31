#!/usr/bin/env python3
"""python3 -B tools/tests/efi_slot.py build/calicos-REV.raw [case ...]

Use the built ESP's loader and kernel. Each kernel writes its own letter at
entry and spins, so we can inspect the handoff before any kernel disk I/O.
"""
import argparse
from dataclasses import dataclass
import os
from pathlib import Path
import select
import shutil
import struct
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import efi_m4 as m4, slot_rec as sr  # noqa: E402

SERIAL = 0xDA7ABA5E
C = 2048
SIZE = 131072
ESP = C + SIZE
ZERO = (sr.ZERO, sr.ZERO)


def step(pair, action, slot=0):
    result = list(pair)
    build = bytes([slot]) * sr.ID_SIZE if slot else None
    block = sr.next_record(pair, SERIAL, action, slot, build)
    if block is None:
        raise ValueError(action)
    result[sr.overwrite(pair, SERIAL)] = block
    return tuple(result)


A = step(ZERO, sr.INIT, sr.A)
WANT = step(A, sr.WANT, sr.B)
START = step(WANT, sr.START)
B = step(START, sr.SUCCESS)
REVERSE = step(step(B, sr.DROP), sr.WANT, sr.A)
TORN = (START[0][:30] + bytes(482), WANT[1])


@dataclass
class Case:
    before: tuple
    kernel: str
    message: str
    action: int = 0
    key: str = "2"
    missing: bool = False
    trynew: bool = False
    in_boot: str = ""  # letters A B N, T for TRYNEW, V for VIDEO, X for VIDEONEW
    bad: bytes | None = None  # extra Boot copy of A
    duplicate: bool = False


KB = "KernelB.BIN.C"
FILES = {"A": m4.K, "B": KB, "N": m4.KN, "T": m4.T, "V": m4.V, "X": m4.VN}


CASES = {
    # Expected entry letter, log and record change on the first start.
    # Bit 6 follows only the chosen letter. Every Boot layout saves its log there.
    "all-boot": Case(A, "A", "settled", in_boot="ABV"),
    "prefer-boot": Case(A, "A", "Kernel from Boot", in_boot="A"),
    "root-a": Case(A, "A", "settled", in_boot="B"),
    "boot-b": Case(B, "B", "settled", in_boot="B"),
    "boot-a": Case(A, "A", "settled", in_boot="A"),
    "root-b": Case(B, "B", "settled", in_boot="A"),
    "bad-boot": Case(A, "A", r"Boot\Kernel.BIN.C unavailable, trying root", bad=bytes(8192)),
    "empty-boot": Case(A, "A", r"Boot\Kernel.BIN.C unavailable, trying root", bad=b""),
    "boot-marker": Case(A, "N", "TRYNEW: booting", trynew=True, in_boot="T"),
    "root-marker": Case(A, "N", "TRYNEW: booting", trynew=True, in_boot="N"),
    "both-markers": Case(A, "N", "TRYNEW: booting", trynew=True, in_boot="ABNTVX", duplicate=True),
    "boot-fail": Case(WANT, "B", "START verified", sr.START, in_boot="B"),
    "legacy": Case(ZERO, "A", "legacy"),
    "a": Case(A, "A", "settled"),
    "b": Case(B, "B", "settled", trynew=True),
    "wanted": Case(WANT, "B", "START verified", sr.START, "1", trynew=True),
    "started": Case(START, "A", "FAIL verified", sr.FAIL, trynew=True),
    "damaged": Case((b"x"*512, b"y"*512), "A", "damaged record"),
    "torn": Case(TORN, "B", "START verified", sr.START),
    "missing": Case(B, "A", "falling back to A", missing=True),
    "missing-trial": Case(WANT, "A", "trial kernel unavailable", missing=True),
    "readonly": Case(WANT, "A", "START not verified"),
    "safe": Case(WANT, "A", "try pending in safe mode", key="3", trynew=True),
    "two": Case(WANT, "B", "START verified", sr.START),
    "gpt": Case(WANT, "B", "START verified", sr.START),
    "reverse": Case(REVERSE, "A", "START verified", sr.START, trynew=True),
    "trynew": Case(A, "N", "TRYNEW: booting", trynew=True),
    "bad-fsinfo": Case(WANT, "A", "record unavailable"),
}


def run(*args, data=None):
    return subprocess.run(args, input=data, stdout=subprocess.PIPE, check=True, timeout=20).stdout


def records(raw, pair=None):
    result = []
    with raw.open("r+b" if pair else "rb") as f:
        for i, sector in enumerate((sr.FIRST, sr.SECOND)):
            f.seek((C + sector)*512)
            if pair:
                f.write(pair[i])
            else:
                result.append(f.read(512))
    return tuple(result)


def disk(raw, name, case, loader, kernel):
    gpt = name == "gpt"
    boot = C if gpt else ESP
    with raw.open("wb") as f:
        f.truncate((ESP + 65536)*512)
    table = (f"label: gpt\n{C},{SIZE},U\n" if gpt else
             f"label: dos\n{C},{SIZE},b\n{ESP},65536,ef\n")
    run("sfdisk", "--quiet", raw, data=table.encode())
    run("mkfs.fat", "-F32", "-s1", "-R32", "-i", f"{SERIAL:08x}",
        f"--offset={C}", raw, str(SIZE//2))
    records(raw, case.before)
    if name == "bad-fsinfo":
        with raw.open("r+b") as f:
            f.seek(C*512 + 48)
            f.write(struct.pack("<H", sr.FIRST))
    if name != "other":
        if not gpt:
            run("mkfs.fat", "-F16", f"--offset={ESP}", raw, "32768")
        drive = f"{raw}@@{boot*512}"
        run("mmd", "-i", drive, "::/EFI", "::/EFI/BOOT")
        files = {"EFI/BOOT/BOOTX64.EFI": loader, m4.K: m4.stop_kernel(kernel, b"A")}
        if not case.missing:
            files[KB] = m4.stop_kernel(kernel, b"B")
        if case.trynew:
            files.update({m4.T: b"1", m4.KN: m4.stop_kernel(kernel, b"N")})
        if case.in_boot or case.bad is not None:
            run("mmd", "-i", drive, "::/Boot")
        if "V" in case.in_boot:
            files[m4.V] = b"1024x768"
        if "X" in case.in_boot:
            files[m4.VN] = b"800x600"
        for code in case.in_boot:
            path = FILES[code]
            files["Boot/" + path] = files.pop(path)
        if name == "prefer-boot":
            files[m4.K] = m4.stop_kernel(kernel, b"N")  # valid but wrong root copy
        if case.bad is not None:
            files["Boot/" + m4.K] = case.bad
        if case.duplicate:
            files.update({m4.T: b"1", m4.VN: b"1024x768"})
        for path, data in files.items():
            run("mcopy", "-i", drive, "-", "::/" + path, data=data)
    overlay = raw.with_suffix(".qcow2")
    run("qemu-img", "create", "-q", "-f", "qcow2", "-F", "raw", "-b", raw, overlay)
    return overlay, boot


class Vm(m4.Vm):
    """M4's monitor, serial and debug port, with qcow2 drives."""
    def __init__(self, folder, name, drives):
        self.dir = folder
        self.serial, self.port = folder / "serial", folder / "port"
        for old in (self.serial, self.port):    # A second start must not take the first one's menu for its own
            old.unlink(missing_ok=True)
        fd = folder / "vars.fd"
        shutil.copyfile(m4.FW / "OVMF_VARS.4m.fd", fd)
        args = ["qemu-system-x86_64", "-name", "slotldr-" + name, "-machine", "q35",
                "-accel", "kvm" if os.access("/dev/kvm", os.W_OK) else "tcg",
                "-m", "512", "-nic", "none", "-display", "none", "-no-reboot",
                "-serial", f"file:{self.serial}", "-debugcon", f"file:{self.port}",
                "-global", "isa-debugcon.iobase=0xe9",
                "-monitor", "stdio",
                "-drive", f"if=pflash,format=raw,readonly=on,file={m4.FW}/OVMF_CODE.4m.fd",
                "-drive", f"if=pflash,format=raw,file={fd}"]
        for i, path in enumerate(drives):
            ro = name == "readonly"
            args += ["-drive", f"id=d{i},if=none,format=qcow2,file={path}" +
                     (",readonly=on" if ro else "")]
            if ro:
                args += ["-device", "qemu-xhci", "-device", "usb-storage,drive=d0,removable=on"]
            else:
                # Enumerate the decoy first, but only the target has a loader.
                args += ["-device", f"ide-hd,drive=d{i},bus=ide.{len(drives)-1-i},bootindex={i+1}"]
        self.process = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        env=dict(os.environ, TMPDIR=str(folder)))
        self.used = time.time()

    def memory(self, at, size):
        """The monitor on stdio echoes what it is sent, so its prompt doesn't prove the file is there."""
        path = self.dir / "memory"
        path.unlink(missing_ok=True)
        self.monitor(f'pmemsave {at:#x} {size} "{path}"')
        end = time.monotonic() + 5
        while time.monotonic() < end:
            if path.exists() and path.stat().st_size == size:
                return path.read_bytes()
            time.sleep(0.05)
        raise RuntimeError("no memory dump")

    def monitor(self, command):
        # A pipe works in sandboxes where Unix monitor sockets are unavailable.
        self.used = time.time()
        if self.process.poll() is not None:
            return
        try:
            self.process.stdin.write((command + "\n").encode())
            self.process.stdin.flush()
        except BrokenPipeError:
            return
        output = b""
        end = time.monotonic() + 4
        while time.monotonic() < end:
            if select.select([self.process.stdout], [], [], 0.1)[0]:
                chunk = os.read(self.process.stdout.fileno(), 4096)
                if not chunk:
                    break
                output += chunk
                if b"\n(qemu) " in output and output.endswith(b"(qemu) "):
                    break


def check(folder, name, loader, kernel):
    case = CASES[name]
    overlay, boot = disk(folder / "boot.raw", name, case, loader, kernel)
    drives = [overlay]
    if name == "two":
        drives.append(disk(folder / "other.raw", "other", CASES["reverse"], loader, kernel)[0])
    check_start(folder, name, case, drives, boot)
    # The entry stubs never report success. Restart the actual written overlay.
    if name == "boot-fail":
        check_start(folder, name, Case(START, "A", "FAIL verified", sr.FAIL, in_boot="B"), drives, boot)
    if name == "both-markers":
        check_start(folder, name, Case(A, "A", "settled", in_boot="ABV"), drives, boot)


def check_start(folder, name, case, drives, boot):
    with Vm(folder, name, drives) as vm:
        if not vm.wait(40, lambda: m4.menu(vm)):
            raise RuntimeError("no menu " + m4.plain(vm.text())[-300:])
        vm.keys(case.key)
        if not vm.wait(15, lambda: vm.out().endswith(("A", "B", "N"))):
            raise RuntimeError("no kernel " + m4.plain(vm.text())[-500:])
        letter = vm.out()[-1]
        sig, flags = struct.unpack("<II", vm.memory(0x7C00 + 68 + 46*20, 8))
        mode, = struct.unpack("<I", vm.memory(0x7C00 + 40, 4))
        log = m4.plain(vm.text())  # read-only USB cannot save TOSLOAD
    errors = []
    for i, path in enumerate(drives):
        raw = folder / f"after{i}.raw"
        run("qemu-img", "convert", "-O", "raw", path, raw)
        if not i and name != "readonly":
            drive = f"{raw}@@{boot*512}"
            sub = "Boot/" if case.in_boot or case.bad is not None else ""
            log = run("mtype", "-i", drive, "::/" + sub + "TOSLOAD.TXT").decode("latin-1")
            for prefix in (("", "Boot/") if sub else ("",)):
                for marker in (m4.T, m4.VN):
                    path = "::/" + prefix + marker
                    kept = subprocess.run(["mdir", "-i", drive, path], timeout=5,
                                          capture_output=True).returncode == 0
                    pending = marker == m4.T and case.trynew and case.kernel != "N"
                    if kept != pending:
                        errors.append("wrong consumption of " + path)
            if "V" in case.in_boot:
                trial = "X" in case.in_boot
                size = "800x600" if trial else "1024x768"
                if bool(flags & 2) != trial or "Using " + size not in log:
                    errors.append("wrong video choice, expected " + size)
        expected = REVERSE if i else (step(case.before, case.action) if case.action else case.before)
        if records(raw) != expected:
            errors.append(f"wrong record pair on drive {i}")
    slot = "B" if case.kernel == "B" else "A"
    want = (8 if slot == "B" else 0) | (16 if case.action == sr.START else 0)
    if case.kernel in case.in_boot:
        want |= 64
    if letter != case.kernel or sig != 0x49464554 or flags & 88 != want or mode != int(case.key):
        errors.append(f"kernel {letter}, handoff {sig:#x} {flags:#x}, menu {mode}")
    if case.message not in log or f"Slot {slot}:" not in log:
        errors.append(f"missing log message {case.message!r} in {log[:1500]!r}")
    if case.action == sr.START and ("no watchdog here" not in log or "watchdog armed" in log):
        errors.append("wrong watchdog report")
    if errors:
        raise RuntimeError(", ".join(errors))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("cases", nargs="*")
    args = parser.parse_args()
    drive = f"{args.image.resolve()}@@{m4.ESP}"
    loader = run("mtype", "-i", drive, "::/EFI/BOOT/BOOTX64.EFI")
    kernel = run("mtype", "-i", drive, "::/" + m4.K)
    work = ROOT / "build/vm"
    work.mkdir(parents=True, exist_ok=True)
    failed = False
    for name in args.cases or CASES:
        if name not in CASES:
            parser.error(f"unknown case {name}")
        with tempfile.TemporaryDirectory(dir=work, prefix="slot-") as folder:
            try:
                check(Path(folder), name, loader, kernel)
                print("PASS", name, flush=True)
            except (RuntimeError, OSError, subprocess.SubprocessError) as exc:
                failed = True
                print("FAIL", name, exc, flush=True)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

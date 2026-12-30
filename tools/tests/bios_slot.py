#!/usr/bin/env python3
"""python3 -B tools/tests/bios_slot.py build/calicos-REV.raw [case ...]

SeaBIOS runs the installed MBR, menu and both FAT32 boot sectors. Only
those blocks are copied. Fake kernels report their letter and BL, then halt.
"""
import argparse
import os
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import time
import zlib

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import efi_slot as e, slot_rec as sr  # noqa: E402


def checksum(block):
    return bytes(block[:508]) + struct.pack("<I", zlib.crc32(block[:508]))


def edit(block, at, value):
    data = bytearray(block)
    data[at] = value
    return checksum(data)


def sequence(block, seq):
    data = bytearray(block)
    struct.pack_into("<Q", data, 8, seq)
    return checksum(data)


# GPT discovery and TRYNEW are EFI-only. Menu 3 loads D even on STARTED.
CASES = {k: v for k, v in e.CASES.items() if k not in ("gpt", "trynew")}
CASES.update({
    "safe": e.Case(e.WANT, "D", "", key="3"),
    "safe-started": e.Case(e.START, "D", "", key="3"),
    "reverse-started": e.Case(e.step(e.REVERSE, sr.START), "B", "", sr.FAIL),
    "readback": e.Case(e.WANT, "A", "", sr.START),
    "bad-map": e.Case(e.WANT, "A", ""),
    "foreign": e.Case(e.WANT, "A", ""),
    "equal": e.Case((e.WANT[1], e.WANT[1]), "B", "", sr.START),
    "conflict": e.Case((sequence(e.B[1], 2), e.WANT[1]), "A", ""),
    "padding": e.Case((sr.ZERO, edit(e.WANT[1], 507, 1)), "A", ""),
    "zero-attempt": e.Case((sr.ZERO, edit(e.WANT[1], 24, 0)), "A", ""),
    "wrong-id": e.Case((e.A[0], edit(e.WANT[1], 44, 3)), "A", ""),
    "carry": e.Case((sequence(e.WANT[1], 0xffffffff), e.A[0]), "B", "", sr.START),
    "unsigned": e.Case((sequence(e.WANT[1], 1 << 63), sequence(e.A[0], (1 << 63)-1)),
                       "B", "", sr.START),
    "full": e.Case((sequence(e.WANT[1], (1 << 64)-1), e.A[0]), "A", ""),
})


def kernel(letter):
    # mov al,letter / out e9,al / mov al,bl / out e9,al / cli / hlt
    return b"\xb0" + letter.encode() + b"\xe6\xe9\x88\xd8\xe6\xe9\xfa\xf4\xeb\xfd"


def extent(slot, count, relative):
    data = bytearray(512)
    struct.pack_into("<QHBBI", data, 0, relative, count, slot, 0, e.SERIAL)
    data[16:32] = bytes([slot]) * 16
    return checksum(data)


def loader(sector):
    # Both BootMHD and BootHD have a count immediately before the EDD packet.
    at = sector.index(b"\x10\0\1\0" + bytes(4))
    return struct.unpack_from("<H8xQ", sector, at-2)


def disk(image, raw, name, case, pair):
    with image.open("rb") as src, raw.open("wb") as dst:
        def read(at, count=1):
            src.seek(at*512)
            data = src.read(count*512)
            if len(data) != count*512:
                raise ValueError("short source image")
            return data

        def put(at, data):
            dst.seek(at*512)
            dst.write(data)

        mbr = read(0)
        c, size, d, rescue = struct.unpack_from("<II8xII", mbr, 454)
        dst.truncate((d + rescue)*512)
        put(0, mbr)
        count, menu = loader(mbr)
        put(menu, read(menu, count))
        boot = bytearray(read(c))
        struct.pack_into("<I", boot, 67, e.SERIAL + (name == "foreign"))
        if name == "bad-fsinfo":
            struct.pack_into("<H", boot, 48, sr.FIRST)
        put(c, boot)
        put(d, read(d))
        mapped_a = name in {"a", "reverse", "started", "missing", "missing-trial",
                            "readonly", "readback", "bad-map", "full", "wrong-id"}
        put(loader(boot)[1], kernel("X" if mapped_a else "A"))
        put(loader(read(d))[1], kernel("D"))
        # Give mapped A a different address to catch stale boot-sector loads.
        put(c+size-2, kernel("A" if mapped_a else "X"))
        put(c+size-1, kernel("B"))
        put(c+8, extent(sr.A, 1, size-2))
        b = extent(sr.B, int(not case.missing), size-1)
        put(c+9, b if name != "bad-map" else b[:508] + bytes(4))
        put(c+sr.FIRST, pair[0])
        put(c+sr.SECOND, pair[1])


class Vm(e.Vm):
    def __init__(self, folder, name, drives):
        self.dir = folder
        self.port = folder / "port"
        args = ["qemu-system-x86_64", "-name", "slotbios-" + name, "-m", "256",
                "-nic", "none", "-display", "none", "-monitor", "stdio", "-no-reboot",
                "-serial", "none", "-debugcon", f"file:{self.port}",
                "-global", "isa-debugcon.iobase=0xe9"]
        for i, path in enumerate(drives):
            drive = f"id=d{i},if=none,format=qcow2,file={path}"
            if name == "readback":
                # Fail the next read after START has reached the overlay.
                cfg = folder / "errors"
                cfg.write_text('[inject-error]\nevent = "pwritev_done"\nerrno = "5"\n'
                               'iotype = "read"\nonce = "on"\n')
                args += ["-blockdev", f"driver=qcow2,node-name=d0,file.driver=file,file.filename={path}",
                         "-blockdev",
                         f"driver=blkdebug,image=d0,node-name=fail,config={cfg}",
                         "-device", "ide-hd,drive=fail,bootindex=1"]
            elif name == "readonly":
                args += ["-drive", drive + ",readonly=on", "-device", "qemu-xhci",
                         "-device", "usb-storage,drive=d0,removable=on,bootindex=1"]
            else:
                args += ["-drive", drive, "-device", f"ide-hd,drive=d{i},bootindex={i+1}"]
        self.process = subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                        env=dict(os.environ, TMPDIR=str(folder)))
        self.used = time.time()


def check(folder, image, name):
    case = CASES[name]
    drives = []
    for i in range(2 if name == "two" else 1):
        raw = folder / f"{i}.raw"
        disk(image, raw, name, case, e.REVERSE if i else case.before)
        drives.append(raw.with_suffix(".qcow2"))
        e.run("qemu-img", "create", "-q", "-f", "qcow2", "-F", "raw", "-b", raw, drives[-1])
    with Vm(folder, name, drives) as vm:
        if not vm.wait(10, lambda: b"CalicOS Boot" in vm.memory(0xb8000, 4000)[::2]):
            raise RuntimeError("no menu")
        vm.keys(case.key)
        if not vm.wait(6, lambda: vm.port.stat().st_size >= 2):
            raise RuntimeError("no kernel")
        got = vm.port.read_bytes()
        # BootHD relocates the patched sector here and increments its LBA.
        if case.kernel == "B" or name == "reverse":
            sector = vm.memory(0x2000, 512)
            with image.open("rb") as src:
                src.seek(454)
                c, size = struct.unpack("<II", src.read(8))
            at = sector.index(b"\x10\0\1\0", 90)
            count, end = struct.unpack_from("<H8xQ", sector, at-2)
            if count != 1 or end != c + size - (case.kernel == "A"):
                raise RuntimeError(f"wrong extent count {count}, end {end}")
    trial = case.action == sr.START and name != "readback"
    flags = int(case.key) | (8 if case.kernel == "B" else 0) | (16 if trial else 0)
    expected = case.kernel.encode() + bytes([flags])
    if got != expected:
        raise RuntimeError(f"kernel and BL {got!r}, expected {expected!r}")
    for i, path in enumerate(drives):
        pair = e.step(case.before, case.action) if case.action else case.before
        expected = folder / "expected.raw"
        disk(image, expected, name, case, e.REVERSE if i else pair)
        # Compare every byte, including both records, boot sectors and decoy.
        e.run("qemu-img", "compare", "-q", "-f", "qcow2", "-F", "raw", path, expected)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("cases", nargs="*")
    args = parser.parse_args()
    work = ROOT / "build/vm"
    work.mkdir(parents=True, exist_ok=True)
    failed = False
    for name in args.cases or CASES:
        if name not in CASES:
            parser.error(f"unknown case {name}")
        with tempfile.TemporaryDirectory(dir=work, prefix="bios-") as folder:
            try:
                check(Path(folder), args.image, name)
                print("PASS", name, flush=True)
            except (ValueError, RuntimeError, OSError, subprocess.SubprocessError) as exc:
                failed = True
                print("FAIL", name, exc, flush=True)
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())

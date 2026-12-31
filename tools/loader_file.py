#!/usr/bin/env python3
"""The UEFI loader as a file: checks for tools/build.sh, and new bootstrap files (docs/BUILD.md).

  loader_file.py seed [c]                   bootstrap/ is complete and unchanged; with c its loader isn't needed
  loader_file.py clear IMAGE                before a stage: no loader left in C:/Temp
  loader_file.py take IMAGE SERIAL OUT      after a stage: the loader it compiled, checked, to OUT
  loader_file.py esp IMAGE FILE             put FILE on the EFI partition
  loader_file.py image IMAGE FILE           every loader in the finished image is FILE
  loader_file.py promote IMAGE [FILE]       make bootstrap/ from a finished image. TEST IT FIRST
                                            FILE: its loader, if the image was built with LOADER=c

IMAGE has C:, D: and the EFI partition as MBR entries 1 to 3. Exit 0 only if all is well.
"""
import hashlib
import os
from pathlib import Path
import re
import struct
import subprocess
import sys
import tempfile
import zlib

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
sys.dont_write_bytecode = True
from tools.calicos_compress import compress, expand  # noqa: E402
from tools.check_pe import check  # noqa: E402

SEED = ROOT / "bootstrap"
FILES = ("BOOTX64.EFI", "Compiler.BIN", "Kernel.BIN.C")
PLACE = "EFI/BOOT/BOOTX64.EFI"
MADE = "Temp/BOOTX64.EFI"  # tools/SelfBuild.HC writes it here
SMALLEST = 50_000  # half of what it is; check_pe finds a file that was cut off


class Bad(Exception):
    pass


def mtools(*cmd):
    return subprocess.run([str(c) for c in cmd], capture_output=True,
                          env=dict(os.environ, MTOOLS_SKIP_CHECK="1"))


def drives(image):
    """mtools' names of C:, D: and the EFI partition."""
    with open(image, "rb") as f:
        mbr = f.read(512)
    if len(mbr) < 512 or mbr[510:] != b"\x55\xaa":
        raise Bad(f"{image} has no partition table")
    return [f"{image}@@{struct.unpack_from('<I', mbr, 454 + 16*i)[0] * 512}" for i in range(3)]


def read(drive, name):
    """A file's contents, or None if it isn't there."""
    done = mtools("mtype", "-i", drive, f"::/{name}")
    return None if done.returncode else done.stdout


def write(drive, name, data):
    with tempfile.NamedTemporaryFile() as f:
        f.write(data)
        f.flush()
        done = mtools("mcopy", "-o", "-i", drive, f.name, f"::/{name}")
    if done.returncode or read(drive, name) != data:
        raise Bad(f"could not write {name}: {done.stderr.decode('latin-1')}")


def loader(data, what):
    """DATA must be a complete loader made by EfiCompile. Returns check_pe's words."""
    if len(data) < SMALLEST:
        raise Bad(f"{what}: only {len(data)} bytes, not a whole loader")
    try:
        words = check(data)
    except (ValueError, struct.error) as error:
        raise Bad(f"{what} is damaged or not made by EfiCompile: {error}")
    if "CalicOS (UEFI)".encode("utf-16le") not in data:
        raise Bad(f"{what} is another EFI program, not the CalicOS loader")
    return words


def sums():
    """bootstrap/SHA256SUMS: {name: hash}."""
    path = SEED / "SHA256SUMS"
    if not path.exists():
        raise Bad("bootstrap/SHA256SUMS is missing")
    lines = [x.split() for x in path.read_text().splitlines() if x.strip() and x[0] != "#"]
    if sorted(x[-1] for x in lines) != sorted(FILES) or any(len(x) != 2 for x in lines):
        raise Bad(f"bootstrap/SHA256SUMS must name exactly {', '.join(FILES)}")
    return {name: digest for digest, name in lines}


def seed(which="calico"):
    for name, want in sums().items():
        if which == "c" and name == "BOOTX64.EFI":
            continue
        path = SEED / name
        if not path.exists():
            raise Bad(f"bootstrap/{name} is missing")
        got = hashlib.sha256(path.read_bytes()).hexdigest()
        if got != want:
            raise Bad(f"bootstrap/{name} is not the file in SHA256SUMS\n  is     {got}\n  should be {want}")
    if which != "c":
        loader((SEED / "BOOTX64.EFI").read_bytes(), "bootstrap/BOOTX64.EFI")
        print("   bootstrap/: hashes OK, the seed loader is a Calico C one")


def clear(image):
    """An old file here could pass for the new one. The stage's own SelfBuild.HC deletes it too."""
    c = drives(image)[0]
    if read(c, MADE) is not None:
        mtools("mdel", "-i", c, f"::/{MADE}")
    if read(c, MADE) is not None:
        raise Bad(f"can't delete the old C:/{MADE}")


def take(image, serial, out):
    text = Path(serial).read_bytes().decode("latin-1")
    found = re.findall(r"SELFBUILD-LOADER (\d+) (\d+) ([0-9A-F]{8})", text)
    if len(found) != 1:
        raise Bad("the stage did not report a loader")
    good, size, crc = int(found[0][0]), int(found[0][1]), int(found[0][2], 16)
    if not good:
        raise Bad("CalicOS could not compile the loader")
    c = drives(image)[0]
    data = read(c, MADE)
    if data is None:
        raise Bad(f"no C:/{MADE} on the disk")
    if (len(data), zlib.crc32(data)) != (size, crc):
        raise Bad(f"C:/{MADE} is not what the stage wrote: {len(data)} bytes, CRC {zlib.crc32(data):08X}; "
                  f"written {size} bytes, CRC {crc:08X}")
    words = loader(data, f"C:/{MADE}")
    clear(image)
    Path(out).write_bytes(data)
    print(f"   loader compiled by CalicOS: {len(data)} bytes, SHA-256 {hashlib.sha256(data).hexdigest()}")
    print(f"   {words}")


def copies(drive):
    """Every *.EFI file on a volume: {path: contents}."""
    done = mtools("mdir", "-/", "-b", "-a", "-i", drive, "::/")
    if done.returncode:
        raise Bad(f"can't list {drive}: {done.stderr.decode('latin-1')}")
    names = [x.strip()[3:] for x in done.stdout.decode("latin-1").splitlines() if x.startswith("::/")]
    return {n: read(drive, n) for n in names if n.lower().endswith(".efi")}


def image(path, file):
    want = Path(file).read_bytes()
    c, d, e = drives(path)
    for letter, drive, places in (("C", c, [PLACE]), ("D", d, []), ("EFI partition", e, [PLACE])):
        found = copies(drive)
        if sorted(x.upper() for x in found) != sorted(x.upper() for x in places):
            raise Bad(f"{letter}: loaders at {sorted(found)}, expected {places}")
        for name, data in found.items():
            if data != want:
                raise Bad(f"{letter}: {name} is not the new loader")
    # What a Mac's firmware looks for besides the loader. MacInstall.HC makes boot.efi from C:'s copy.
    for name in ("mach_kernel", "System/Library/CoreServices/SystemVersion.plist"):
        if read(c, name) != (ROOT / "src" / name).read_bytes():
            raise Bad(f"C: {name} is missing or changed")
    print(f"   read back from the image: the loader on C: and on the EFI partition is {Path(file).name}")


def promote(path, file=None):
    c, _, e = drives(path)
    new = {"BOOTX64.EFI": read(c, PLACE), "Compiler.BIN": read(c, "System/Compiler/Compiler.BIN.Z"),
           "Kernel.BIN.C": read(c, "Kernel.BIN.C")}
    if None in new.values() or new["BOOTX64.EFI"] != read(e, PLACE):
        raise Bad("not a finished image: a file is missing, or its two loaders differ")
    if file:
        new["BOOTX64.EFI"] = Path(file).read_bytes()
    loader(new["BOOTX64.EFI"], file or "the image's loader")
    packed = new["Compiler.BIN"]
    new["Compiler.BIN"] = bytes(expand(packed))
    if compress(new["Compiler.BIN"]) != packed:
        raise Bad("the compiler doesn't unpack and pack to the same file")
    rev = re.search(rb"KREV-([\w.-]+)", new["Kernel.BIN.C"])
    if not rev or rev[1].endswith((b"-dirty", b"dev")):
        raise Bad("the image was not built from a commit, so its source can't be named")
    text = f"# Built from source revision {rev[1].decode()} by tools/build.sh. See README.md.\n"
    for name in FILES:
        (SEED / name).write_bytes(new[name])
        text += f"{hashlib.sha256(new[name]).hexdigest()}  {name}\n"
        print(f"   bootstrap/{name}: {len(new[name])} bytes")
    (SEED / "SHA256SUMS").write_text(text)
    seed()


def main():
    jobs = {"seed": (seed, 0, 1), "clear": (clear, 1, 1), "take": (take, 3, 3), "image": (image, 2, 2),
            "promote": (promote, 1, 2),
            "esp": (lambda i, f: write(drives(i)[2], PLACE, Path(f).read_bytes()), 2, 2)}
    args = sys.argv[1:]
    if not args or args[0] not in jobs or not jobs[args[0]][1] <= len(args) - 1 <= jobs[args[0]][2]:
        sys.exit(__doc__)
    try:
        jobs[args[0]][0](*args[1:])
    except (Bad, OSError) as error:
        sys.exit(f"ERROR: {error}")


if __name__ == "__main__":
    main()

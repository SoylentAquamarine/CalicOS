"""tools/loader_file.py must refuse damaged, old and foreign loaders. No VM, no clang:

    python3 -B -m unittest tools.tests.test_loader_file
"""
import contextlib
import io
from pathlib import Path
import shutil
import struct
import tempfile
import unittest
import zlib

from tools import loader_file as lf

SEED = lf.ROOT / "bootstrap"


def other(data):
    """Another good loader: one letter of a text is different."""
    at = data.index("CalicOS (UEFI)".encode("utf-16le"))
    old = data.index("Halted".encode("utf-16le"))
    assert at != old
    return data[:old] + b"h" + data[old+1:]


class LoaderFile(unittest.TestCase):
    def setUp(self):
        self.dir = Path(tempfile.mkdtemp(prefix="loader-"))
        self.addCleanup(shutil.rmtree, self.dir)
        self.good = (SEED / "BOOTX64.EFI").read_bytes()
        self.disk = self.dir / "disk.raw"
        size = 8192  # sectors of each of the three partitions
        mbr = bytearray(512)
        for i in range(3):
            struct.pack_into("<II", mbr, 454 + 16*i, 1 + i*size, size)
        mbr[510:] = b"\x55\xaa"
        self.disk.write_bytes(bytes(mbr) + bytes(3 * size * 512))
        self.drives = lf.drives(self.disk)
        for drive in self.drives:
            self.assertFalse(lf.mtools("mformat", "-i", drive, "-T", size, "-h", 16, "-s", 32).returncode)
        for name in ("EFI", "EFI/BOOT", "Temp", "System", "System/Library", "System/Library/CoreServices"):
            lf.mtools("mmd", "-i", self.drives[0], f"::/{name}")
        for name in ("EFI", "EFI/BOOT"):
            lf.mtools("mmd", "-i", self.drives[2], f"::/{name}")
        for name in ("mach_kernel", "System/Library/CoreServices/SystemVersion.plist"):
            lf.write(self.drives[0], name, (lf.ROOT / "src" / name).read_bytes())
        self.file = self.dir / "loader.EFI"
        self.file.write_bytes(self.good)

    def quiet(self, job, *args):
        with contextlib.redirect_stdout(io.StringIO()):
            return job(*args)

    def refused(self, words, job, *args):
        with self.assertRaisesRegex(lf.Bad, words):
            self.quiet(job, *args)

    def take(self, data, line=None):
        """What the build does after a stage that left DATA and wrote LINE on the serial port."""
        if data is not None:
            lf.write(self.drives[0], lf.MADE, data)
        serial = self.dir / "serial"
        serial.write_text(line if line is not None else
                          f"SELFBUILD-LOADER 1 {len(self.good)} {zlib.crc32(self.good):08X}\n")
        self.out = self.dir / "out.EFI"
        self.quiet(lf.take, self.disk, serial, self.out)

    def test_good(self):
        self.take(self.good)
        self.assertEqual(self.out.read_bytes(), self.good)
        self.assertIsNone(lf.read(self.drives[0], lf.MADE))  # taken away: it can't be taken twice

    def test_cut_off(self):
        self.refused("is not what the stage wrote", self.take, self.good[:-512])
        # Also if the stage itself saw no more than that.
        for size in (0, 512, len(self.good) // 2, len(self.good) - 512, len(self.good) - 1):
            cut = self.good[:size]
            self.refused("bytes, not a whole loader|damaged", self.take, cut,
                         f"SELFBUILD-LOADER 1 {size} {zlib.crc32(cut):08X}\n")
        self.assertFalse(self.out.exists())

    def test_old(self):
        self.refused("is not what the stage wrote", self.take, other(self.good))
        self.refused("could not compile", self.take, self.good, "SELFBUILD-LOADER 0 0 00000000\n")
        self.refused("did not report", self.take, self.good, "SELFBUILD-DONE 1\n")
        self.quiet(lf.clear, self.disk)
        self.assertIsNone(lf.read(self.drives[0], lf.MADE))

    def test_missing(self):
        self.refused("no C:/Temp", self.take, None)

    def test_image(self):
        c, d, e = self.drives
        lf.write(c, lf.PLACE, self.good)
        self.refused("EFI partition: loaders at", lf.image, self.disk, self.file)
        lf.write(e, lf.PLACE, self.good)
        self.quiet(lf.image, self.disk, self.file)
        for drive, words in ((c, "C: .* not the new"), (e, "EFI partition: .* not the new")):
            lf.write(drive, lf.PLACE, other(self.good))
            self.refused(words, lf.image, self.disk, self.file)
            lf.write(drive, lf.PLACE, self.good)
        for drive, words in ((c, "C: loaders at"), (d, "D: loaders at")):
            lf.write(drive, "Second.efi", self.good)
            self.refused(words, lf.image, self.disk, self.file)
            lf.mtools("mdel", "-i", drive, "::/Second.efi")
        self.quiet(lf.image, self.disk, self.file)
        lf.mtools("mdel", "-i", c, "::/mach_kernel")
        self.refused("mach_kernel", lf.image, self.disk, self.file)

    def test_seed(self):
        copy = self.dir / "bootstrap"
        shutil.copytree(SEED, copy)
        self.addCleanup(setattr, lf, "SEED", SEED)
        lf.SEED = copy
        self.quiet(lf.seed)
        for name in lf.FILES:
            data = (copy / name).read_bytes()
            (copy / name).write_bytes(data[:1000] + bytes([data[1000] ^ 1]) + data[1001:])
            self.refused(f"{name} is not the file", lf.seed)
            (copy / name).unlink()
            self.refused(f"{name} is missing", lf.seed)
            (copy / name).write_bytes(data)
        sums = (copy / "SHA256SUMS").read_text()
        (copy / "SHA256SUMS").write_text("".join(sums.splitlines(True)[:-1]))
        self.refused("must name exactly", lf.seed)


if __name__ == "__main__":
    unittest.main()

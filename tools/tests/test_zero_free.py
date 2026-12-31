"""zero_free.py on small images: files stay the same, deleted ones are gone, damaged file systems are refused."""
import os
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = Path(__file__).resolve().parents[1] / "zero_free.py"
START = 63


def run(*a):
    return subprocess.run([str(x) for x in a], capture_output=True, check=True).stdout


class ZeroFree(unittest.TestCase):
    def setUp(self):
        self.d = tempfile.TemporaryDirectory()
        self.addCleanup(self.d.cleanup)

    def image(self, bits):
        d, sectors = Path(self.d.name), {16: 40000, 32: 80000}[bits]
        part = d / "part"
        part.unlink(missing_ok=True)
        run("mkfs.fat", "-F", bits, "-s", 1, "-C", part, sectors // 2)
        run("mmd", "-i", part, "::/A", "::/A/Long folder name")
        self.files = {"A/Long folder name/A long file name.txt": 1, "A/B.TXT": 511, "C.BIN": 512, "D.BIN": 70001, "E": 0}
        for name, n in self.files.items():
            (d / "f").write_bytes(os.urandom(n))
            self.files[name] = (d / "f").read_bytes()
            run("mcopy", "-i", part, d / "f", f"::/{name}")
        for n in range(40):
            (d / "f").write_bytes(b"SECRET" * 200)
            run("mcopy", "-i", part, d / "f", f"::/A/Secret file {n}.txt")
        run("mdel", "-i", part, "::/A/Secret*")
        mbr = bytearray(512)
        struct.pack_into("<BBBBBBBBII", mbr, 446, 0, 0, 0, 0, 12, 0, 0, 0, START, sectors)
        mbr[510:] = b"\x55\xaa"
        return bytearray(bytes(mbr) + bytes((START - 1) * 512) + part.read_bytes())

    def clean(self, image):
        p = Path(self.d.name) / "disk"
        p.write_bytes(image)
        r = subprocess.run([sys.executable, "-I", TOOL, p], capture_output=True, text=True)
        return r, p.read_bytes()

    def test_clean(self):
        for bits in (16, 32):
            with self.subTest(bits=bits):
                before = self.image(bits)
                self.assertIn(b"SECRET", before)
                r, after = self.clean(before)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertNotIn(b"SECRET", after)
                self.assertNotIn("Secret".encode("utf-16-le")[2:], after)
                part = Path(self.d.name) / "after"
                part.write_bytes(after[START * 512:])
                run("fsck.fat", "-n", part)
                for name, b in self.files.items():
                    self.assertEqual(run("mtype", "-i", part, f"::/{name}"), b, name)
                self.assertEqual(self.clean(after)[1], after)

    def test_refused(self):
        for bits in (16, 32):
            good = self.image(bits)
            at = START * 512
            reserved = struct.unpack_from("<H", good, at + 14)[0]
            fat = at + reserved * 512
            fat_len = (struct.unpack_from("<H", good, at + 22)[0] or struct.unpack_from("<I", good, at + 36)[0]) * 512
            w = bits // 8
            last = next(c for c in range(2, 3000) if good[fat + c * w:fat + c * w + w] not in (bytes(w), b"\xff\xff\xff\x0f"[-w:])
                        and good[fat + c * w] != 0xF8 and good[fat + c * w] != 0xFF)
            faults = {
                "one table differs": [(fat + fat_len + last * w, bytes(w))],
                "chain cut": [(f + last * w, b"\xff" * (w - 1) + (b"\xff" if w == 2 else b"\x0f")) for f in (fat, fat + fat_len)],
                "cluster of a file marked free": [(f + last * w, bytes(w)) for f in (fat, fat + fat_len)],
                "chain in a circle": [(f + last * w, last.to_bytes(w, "little")) for f in (fat, fat + fat_len)],
                "longer than the partition": [(446 + 12, (1000).to_bytes(4, "little"))],
                "partition past the end": [(446 + 12, (10 ** 6).to_bytes(4, "little"))],
            }
            for name, changes in faults.items():
                with self.subTest(bits=bits, fault=name):
                    image = bytearray(good)
                    for where, b in changes:
                        image[where:where + len(b)] = b
                    r, after = self.clean(image)
                    self.assertNotEqual(r.returncode, 0)
                    self.assertEqual(after, image)


if __name__ == "__main__":
    unittest.main()

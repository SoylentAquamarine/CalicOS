"""Independent BPB and packed-entry checks for the disposable FAT fixtures."""
import shutil
import struct
import subprocess
import tempfile
import unittest
from pathlib import Path


def u16(data, pos):
    return struct.unpack_from("<H", data, pos)[0]


def u32(data, pos):
    return struct.unpack_from("<I", data, pos)[0]


def width(count):
    return 12 if count < 4085 else 16 if count < 65525 else 32


def geometry(data):
    total = u16(data, 19) or u32(data, 32)
    length = u16(data, 22) or u32(data, 36)
    root = u16(data, 14) + data[16] * length
    first = root + (u16(data, 17) + 15) // 16
    count = (total - first) // data[13]
    bits = width(count)
    if (u16(data, 11) != 512 or total * 512 > len(data) or count <= 0
            or (count + 2) * bits > length * 4096):
        raise ValueError("invalid volume geometry")
    return bits, root * 512, first * 512


def entry(table, bits, cluster):
    offset, shift = divmod(cluster * bits, 8)
    return (u16(table, offset) >> shift) & ((1 << bits) - 1)


class FatImages(unittest.TestCase):
    def test_cutoffs(self):
        self.assertEqual([width(n) for n in (4084, 4085, 65524, 65525)],
                         [12, 16, 16, 32])

    @unittest.skipUnless(all(shutil.which(cmd) for cmd in
                             ("mcopy", "mmd", "mkfs.fat", "fsck.fat")),
                         "needs mtools and dosfstools")
    def test_mbr(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "images"
            subprocess.run([Path(__file__).with_name("make_fat_images.sh"), out],
                           check=True)
            with (out / "fat-mbr.img").open("rb") as disk:
                mbr = disk.read(512)
                for i, kind in enumerate((1, 4, 6, 14)):
                    pos = 446 + 16 * i
                    self.assertEqual(mbr[pos + 4], kind)
                    start = u32(mbr, pos + 8)
                    disk.seek(start * 512)
                    data = bytearray(disk.read(u32(mbr, pos + 12) * 512))
                    self.assertEqual(u32(data, 28), start)
                    part = out / "slice.img"
                    part.write_bytes(data)
                    subprocess.run(["fsck.fat", "-n", part], check=True)
                    data[54:62] = b"FAT32   "  # Ignore a misleading type label.
                    bits, root, first = geometry(data)
                    self.assertEqual(bits, 12 if kind == 1 else 16)
                    table = data[u16(data, 14)*512:root]
                    half = len(table) // 2
                    self.assertEqual(table[:half], table[half:])
                    directory = data[root:first]
                    self.assertEqual(directory[15*32], 0x43)
                    self.assertEqual(directory[19*32+12] & 0x18, 0x18)
                    size = data[13] * 512
                    sub = first + (u16(directory, 20*32+26)-2) * size
                    c = u16(data, sub+64+26)
                    chain = set()
                    content = bytearray()
                    while 2 <= c < (1 << bits) - 8:
                        self.assertNotIn(c, chain)
                        chain.add(c)
                        offset = first + (c-2) * size
                        content.extend(data[offset:offset+size])
                        c = entry(table, bits, c)
                    self.assertGreaterEqual(c, (1 << bits) - 8)
                    self.assertEqual(content, (out / "chain.bin").read_bytes())
                    if bits == 12:
                        self.assertTrue({341, 682} <= chain)
                    struct.pack_into("<H", data, 22, 1)
                    with self.assertRaises(ValueError):
                        geometry(data)

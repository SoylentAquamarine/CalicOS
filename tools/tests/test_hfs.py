"""Run directly for tests, or pass an output directory to create QEMU fixtures.
Synthetic reader inputs only. No allocation bitmap, journal contents or writable FS.
"""
import struct
import sys
import unittest
import uuid
from pathlib import Path

if __package__:
    from .hfs_reference import Volume, number
else:
    from hfs_reference import Volume, number


def fork(size, runs):
    return (struct.pack(">QII", size, 0, sum(n for b, n in runs))
            + b"".join(struct.pack(">II", *r) for r in runs[:8]).ljust(64, b"\0"))


def catalog(parent, name, cnid, data=None, resource=None, finder=b""):
    name = name.encode("utf-16-be")
    key = struct.pack(">HIH", 6 + len(name), parent, len(name) // 2) + name
    value = bytearray(88 if data is None else 248)
    struct.pack_into(">H6xI4xI", value, 0, 1 if data is None else 2, cnid, 3800000000)
    value[48:48 + len(finder)] = finder
    if data is not None:
        value[88:168] = data
    if resource:
        value[168:248] = resource
    return key + value


def tree(leaves):
    h = bytearray(4096)
    h[8] = 1
    struct.pack_into(">HIIIIHHI", h, 14, 1, 1, sum(map(len, leaves)), 1,
                     len(leaves), 4096, 516, len(leaves) + 1)
    for i, records in enumerate(leaves, 1):
        node = bytearray(4096)
        struct.pack_into(">IIBBH", node, 0, i + 1 if i < len(leaves) else 0,
                         i - 1, 255, 1, len(records))
        offset = 14
        for j, record in enumerate(records + [b""], 1):
            struct.pack_into(">H", node, -2 * j, offset)
            node[offset:offset + len(record)] = record
            offset += len(record)
        h.extend(node)
    return h


def image():
    buf = bytearray(1024 * 1024)
    struct.pack_into(">4sI32xII", buf, 1024, b"H+\0\4", 0x2100, 512, len(buf) // 512)
    buf[1216:1296] = fork(8192, [(8, 16)])
    buf[1296:1376] = fork(12288, [(24, 8), (40, 16)])
    runs = [(64 + i * 2, 1) for i in range(9)]
    extra = struct.pack(">HBBIIII56x", 10, 0, 0, 18, 8, 80, 1)
    buf[4096:12288] = tree([[extra]])
    empty = fork(0, [])
    cat = tree([[catalog(1, "Fixture", 2),
                 catalog(2, "Alias", 20, empty, finder=b"alisMACS\x80\0"),
                 catalog(2, "Cafe\u0301🍎", 21, empty),
                 catalog(2, "Docs", 16)],
                [catalog(2, "HardLink", 19, empty, finder=b"hlnkhfs+"),
                 catalog(16, "big.bin", 18, fork(4099, runs)),
                 catalog(16, "hello.txt", 17, fork(6, [(90, 1)]), fork(4, [(91, 1)]))]])
    buf[12288:16384] = cat[:4096]
    buf[20480:28672] = cat[4096:]
    for i, (b, _) in enumerate(runs):
        buf[b * 512:(b + 1) * 512] = bytes([65 + i]) * 512
    buf[46080:46086] = b"hello\n"
    buf[46592:46596] = b"fork"
    return buf


def gpt(path, clean, dirty):
    # Share the disk manager fixture geometry and CRC generation.
    from test_diskmgr import BLOCKS, header
    apple = uuid.UUID("48465300-0000-11aa-aa11-00306543ecac")
    entries = bytearray(128 * 128)
    hx = bytearray(clean)
    hx[1024:1028] = b"HX\0\5"
    with path.open("wb") as f:
        f.truncate(BLOCKS * 512)
        f.seek(446)
        f.write(struct.pack("<4xB3xII", 0xee, 1, BLOCKS - 1))
        f.seek(510)
        f.write(b"\x55\xaa")
        for slot, data in [(1, clean), (2, dirty), (17, hx)]:
            start = slot * 2048
            struct.pack_into("<16s16sQQ", entries, (slot - 1) * 128, apple.bytes_le,
                             uuid.UUID(int=slot).bytes_le, start, start + 2047)
            f.seek(start * 512)
            f.write(data)
        f.seek(512)
        f.write(header(1, BLOCKS - 1, 2, entries))
        f.write(entries)
        f.seek((BLOCKS - 33) * 512)
        f.write(entries)
        f.write(header(BLOCKS - 1, 1, BLOCKS - 33, entries))


class TestHfs(unittest.TestCase):
    def test_catalog(self):
        v = Volume(image())
        entries = {(p, n): r for p, n, r in v.entries()}
        self.assertIn((2, "Cafe\u0301🍎"), entries)
        self.assertEqual(number(entries[2, "Docs"], 8), 16)
        self.assertEqual(entries[2, "HardLink"][48:56], b"hlnkhfs+")
        self.assertTrue(entries[2, "Alias"][56] & 128)
        hello = entries[16, "hello.txt"]
        self.assertEqual(v.fork(hello[88:], 17), b"hello\n")
        self.assertEqual(v.fork(hello[168:], 17, 255), b"fork")
        big = v.fork(entries[16, "big.bin"][88:], 18)
        self.assertEqual(big, b"".join(bytes([c]) * 512 for c in b"ABCDEFGH") + b"III")

    def test_bad_metadata(self):
        for off, value in [(1030, 32), (1030, 41), (1067, 1),
                           (20480 + 4095, 1), (24576 + 3, 1), (20480 + 15, 255)]:
            with self.subTest(offset=off):
                buf = image()
                buf[off] = value
                with self.assertRaises(ValueError):
                    list(Volume(buf).entries())

    def test_bad_overflow(self):
        buf = image()
        struct.pack_into(">I", buf, 8192 + 14 + 12, 2048)
        v = Volume(buf)
        entry = next(r for _, n, r in v.entries() if n == "big.bin")
        with self.assertRaisesRegex(ValueError, "extent range"):
            v.fork(entry[88:], 18)


if __name__ == "__main__":
    if len(sys.argv) == 2 and not sys.argv[1].startswith("-"):
        out = Path(sys.argv[1])
        out.mkdir(parents=True, exist_ok=True)
        buf = image()
        (out / "hfs.img").write_bytes(buf)
        dirty = bytearray(buf)
        dirty[1030] = 32
        (out / "dirty.img").write_bytes(dirty)
        gpt(out / "hfs-gpt.img", buf, dirty)
    else:
        unittest.main()

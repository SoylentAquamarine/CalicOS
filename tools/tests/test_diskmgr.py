"""Host-side format oracle and disposable QEMU fixture for DiskRep.

Run with no arguments for tests, or --image NEW.raw to generate a GPT disk.
The tiny signature samples are for detection only. Slot 17 is real FAT32.
"""
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import uuid
import zlib

SOURCE = (Path(__file__).resolve().parents[2] /
          "src/System/Adam/ABlkDev/DiskRep.HC").read_text()
BASIC = uuid.UUID("ebd0a0a2-b9e5-4433-87c0-68b6b72699c7")
SAMPLE_TYPE = uuid.UUID("0fc63daf-8483-4772-8e79-3d69d8477de4")
BLOCKS = 139264
FAT_START = 4096
SAMPLES = {
    "FAT12": (54, b"FAT12   "), "FAT16": (54, b"FAT16   "),
    "exFAT": (3, b"EXFAT   "), "NTFS": (3, b"NTFS    "),
    "ext2": (1080, b"\x53\xef"), "ext3": (1080, b"\x53\xef"),
    "ext4": (1080, b"\x53\xef"), "HFS": (1024, b"BD"),
    "HFS+": (1024, b"H+"), "ISO9660": (32769, b"CD001"),
    "unknown": (0, b""),
}


def sample(label):
    data = bytearray(128 * 512)
    pos, magic = SAMPLES[label]
    data[pos:pos + len(magic)] = magic
    if label.startswith("FAT"):
        data[510:512] = b"\x55\xaa"
    if label in ("ext3", "ext4"):
        data[1024 + 92] = 4
    if label == "ext4":
        data[1024 + 96] = 64
    return data


def table():
    entries = bytearray(128 * 128)
    for i, name in enumerate(SAMPLES):
        start = 128 + i * 128
        struct.pack_into("<16s16sQQQ72s", entries, i * 128, SAMPLE_TYPE.bytes_le,
                         uuid.UUID(int=i+1).bytes_le, start, start+127, 0,
                         name.encode("utf-16le"))
    struct.pack_into("<16s16sQQQ72s", entries, 16 * 128, BASIC.bytes_le,
                     uuid.UUID(int=17).bytes_le, FAT_START, FAT_START+131071,
                     0, "Scratch".encode("utf-16le"))
    return entries


def header(current, backup, lba, entries):
    h = bytearray(512)
    struct.pack_into("<8sIIIIQQQQ16sQIII", h, 0, b"EFI PART", 65536, 92, 0, 0,
                     current, backup, 34, BLOCKS-34, uuid.UUID(int=42).bytes_le,
                     lba, 128, 128, zlib.crc32(entries))
    struct.pack_into("<I", h, 16, zlib.crc32(h[:92]))
    return h


def volumes(h, entries):
    lo, hi = struct.unpack_from("<QQ", h, 40)
    lba, count, stride = struct.unpack_from("<QII", h, 72)
    if not (2 <= lba and 0 < count <= 16384 and 128 <= stride <= 4096
            and stride & (stride-1) == 0 and lba*512+count*stride <= lo*512
            and lo <= hi < BLOCKS-1 and count*stride <= len(entries)):
        raise ValueError("invalid table")
    result = {}
    for i in range(count):
        kind, _, first, last, _, name = struct.unpack_from(
            "<16s16sQQQ72s", entries, i*stride)
        if any(kind) and lo <= first <= last <= hi:
            result[i+1] = (uuid.UUID(bytes_le=kind), first, last-first+1,
                           name.decode("utf-16le").rstrip("\0"))
    return result


def image(path):
    entries = table()
    with tempfile.TemporaryDirectory() as tmp:
        fat = Path(tmp) / "fat.raw"
        subprocess.run(["mkfs.fat", "-C", "-F", "32", "-n", "SCRATCH",
                        str(fat), "65536"], check=True)
        with path.open("xb") as f:
            f.truncate(BLOCKS*512)
            f.seek(450)
            f.write(struct.pack("<B3xII", 0xee, 1, BLOCKS-1))
            f.seek(510)
            f.write(b"\x55\xaa")
            f.write(header(1, BLOCKS-1, 2, entries))
            f.write(entries)
            for i, name in enumerate(SAMPLES):
                f.seek((128+i*128)*512)
                f.write(sample(name))
            f.seek(FAT_START*512)
            with fat.open("rb") as src:
                shutil.copyfileobj(src, f)
            f.seek((BLOCKS-33)*512)
            f.write(entries)
            f.write(header(BLOCKS-1, 1, BLOCKS-33, entries))


class DiskFormats(unittest.TestCase):
    def test_slots_and_guid(self):
        entries = table()
        h = header(1, BLOCKS-1, 2, entries)
        self.assertEqual(volumes(h, entries)[17], (BASIC, 4096, 131072, "Scratch"))
        self.assertNotIn(16, volumes(h, entries))
        struct.pack_into("<Q", entries, 40, BLOCKS)
        self.assertNotIn(1, volumes(h, entries))

    def test_bad_geometry(self):
        entries = table()
        for offset, value in [(72, 15), (80, 0xffffffff), (84, 0), (84, 192)]:
            h = header(1, BLOCKS-1, 2, entries)
            struct.pack_into("<I", h, offset, value)
            with self.assertRaises(ValueError):
                volumes(h, entries)

    def test_boot_strings(self):
        # Read the offset, literal and comparison length directly from DiskBoot.
        comparisons = re.findall(
            r'MemCmp\(b\+(\d+),"([^"]+)",(\d+)\)\) return "([^"]+)"', SOURCE)
        for name in ("FAT12", "FAT16", "NTFS", "exFAT"):
            data = sample(name)
            hits = [label for pos, magic, n, label in comparisons
                    if data[int(pos):int(pos)+int(n)] == magic.encode()]
            self.assertEqual(hits, [name])

    def test_ext_features(self):
        for name in ("ext2", "ext3", "ext4"):
            b = sample(name)[1024:]
            self.assertEqual(struct.unpack_from("<H", b, 56)[0], 0xef53)
            compat, incompat, ro = struct.unpack_from("<III", b, 92)
            detected = ("ext4" if incompat & 0x2c0 or ro & 0x78 else
                        "ext3" if compat & 4 else "ext2")
            self.assertEqual(detected, name)

    def test_redsea_bitmap_tail(self):
        # The first data-area bit accounts for the final bitmap block.
        start, size = 2048, 4101
        boot = bytearray(512)
        boot[3] = 0x88
        struct.pack_into("<QQQQ", boot, 8, start, size, start+3, 2)
        boot[510:] = b"\x55\xaa"
        sectors, root, bitmap = struct.unpack_from("<QQQ", boot, 16)
        self.assertEqual(bitmap, (sectors+4095)//4096)
        self.assertTrue(start+bitmap < root < start+sectors)
        bits = 3 | (1 << 4098) | (1 << 4099)
        valid = sectors-bitmap
        self.assertEqual(valid - (bits & ((1 << valid)-1)).bit_count(), 4096)

    def test_report_avoids_writeback(self):
        for forbidden in ("BlkWrite(", "DrvFATBlkSet(", "BlkDevInit(", "FAT32Init("):
            self.assertNotIn(forbidden, SOURCE)


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--image":
        image(Path(sys.argv[2]))
    else:
        unittest.main()

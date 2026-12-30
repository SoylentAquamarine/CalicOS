"""Partition encoding oracle. --fixtures NEW_DIR creates disposable QEMU disks."""
import json
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from uuid import UUID
from zlib import crc32

SOURCE = (Path(__file__).resolve().parents[2] /
          'src/System/Adam/ABlkDev/PartEdit.HC').read_text()
TYPES = ['c12a7328-f81f-11d2-ba4b-00a0c93ec93b',
         '0fc63daf-8483-4772-8e79-3d69d8477de4',
         'ebd0a0a2-b9e5-4433-87c0-68b6b72699c7']
LAST = 131071


def mbr(gpt, create):
    data = bytearray(512)
    data[510:] = b'\x55\xaa'
    if gpt or create:
        struct.pack_into('<B3sB3sII', data, 446, 0,
                         b'\0\2\0' if gpt else b'\xfe\xff\xff',
                         0xee if gpt else 0x83,
                         b'\xff'*3 if gpt else b'\xfe\xff\xff',
                         1 if gpt else 2048, LAST if gpt else 8192)
    return data


def header(cur, entries):
    data = bytearray(512)
    struct.pack_into('<8sIIIIQQQQ16sQIII', data, 0, b'EFI PART', 65536,
                     92, 0, 0, cur, LAST+1-cur, 34, LAST-33,
                     UUID(int=42).bytes_le, 2 if cur == 1 else LAST-32,
                     128, 128, crc32(entries))
    struct.pack_into('<I', data, 16, crc32(data[:92]))
    return data


def write_disk(path, gpt, create=False):
    with path.open('xb') as disk:
        disk.truncate((LAST+1)*512)
        disk.write(mbr(gpt, create))
        if gpt:
            entries = bytearray(16384)
            if create:
                struct.pack_into('<16s16sQQ', entries, 0, UUID(TYPES[1]).bytes_le,
                                 UUID(int=43).bytes_le, 2048, 10239)
            disk.write(header(1, entries))
            disk.write(entries)
            disk.seek((LAST-32)*512)
            disk.write(entries)
            disk.write(header(LAST, entries))


def verified(disk):
    arrays = []
    for cur in (1, LAST):
        disk.seek(cur*512)
        h = bytearray(disk.read(92))
        saved, = struct.unpack_from('<I', h, 16)
        h[16:20] = bytes(4)
        if saved != crc32(h):
            return False
        table, count, stride, checksum = struct.unpack_from('<QIII', h, 72)
        disk.seek(table*512)
        entries = disk.read(count*stride)
        if crc32(entries) != checksum:
            return False
        arrays.append(entries)
    return arrays[0] == arrays[1]


class PartitionTests(unittest.TestCase):
    def test_guid_constants(self):
        words = re.findall(r'\(U64 \*\)=(0x[0-9A-F]{16});', SOURCE)
        self.assertEqual(struct.pack('<6Q', *(int(w, 16) for w in words)),
                         b''.join(UUID(t).bytes_le for t in TYPES))

    def test_damage(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)/'disk'
            write_disk(path, True, True)
            with path.open('r+b') as disk:
                self.assertTrue(verified(disk))
                for block in (1, 2, LAST-32, LAST):
                    disk.seek(block*512)
                    original = disk.read(1)
                    disk.seek(block*512)
                    disk.write(bytes([original[0] ^ 1]))
                    self.assertFalse(verified(disk))
                    disk.seek(block*512)
                    disk.write(original)
                # A valid backup CRC alone doesn't establish agreement.
                disk.seek((LAST-32)*512)
                disk.write(bytes(16384))
                disk.write(header(LAST, bytes(16384)))
                self.assertFalse(verified(disk))

    @unittest.skipUnless(shutil.which('sfdisk'), 'needs sfdisk')
    def test_sfdisk(self):
        with tempfile.TemporaryDirectory() as directory:
            for gpt in (False, True):
                for create in (False, True):
                    path = Path(directory)/f'{gpt}-{create}'
                    write_disk(path, gpt, create)
                    table = json.loads(subprocess.check_output(
                        ['sfdisk', '--json', path]))['partitiontable']
                    self.assertEqual(table['label'], 'gpt' if gpt else 'dos')
                    parts = table.get('partitions', [])
                    self.assertEqual(len(parts), int(create))
                    if create:
                        part = parts[0]
                        self.assertEqual((part['start'], part['size']), (2048, 8192))
                        self.assertEqual(part['type'].lower(), TYPES[1] if gpt else '83')
                    if gpt and shutil.which('sgdisk'):
                        report = subprocess.check_output(['sgdisk', '-v', path], text=True)
                        self.assertIn('No problems found', report)


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--fixtures':
        root = Path(sys.argv[2])
        root.mkdir()
        write_disk(root/'mbr.raw', False)
        write_disk(root/'gpt.raw', True)
    else:
        unittest.main()

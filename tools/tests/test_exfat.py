"""Run directly for tests, or pass --make NEW.img for a populated QEMU disk."""
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from struct import pack, pack_into

if __package__:
    from .exfat_reference import Volume, boot_sum, checksum
else:
    from exfat_reference import Volume, boot_sum, checksum


def synthetic():
    # Minimal metadata for hosts without exfatprogs. One sector per cluster.
    b = bytearray(128*512)
    b[3:11] = b'EXFAT   '
    b[510:512] = b'\x55\xaa'
    pack_into('<Q5I', b, 72, 128, 24, 1, 25, 103, 4)
    pack_into('<H2xBBB', b, 104, 256, 9, 0, 1)
    b[11*512:12*512] = pack('<I', boot_sum(b))*128
    pack_into('<5I', b, 24*512, 0xfffffff8, *([0xffffffff]*4))
    b[25*512] = 7
    table = bytes(range(128)).upper().decode().encode('utf-16le') + pack('<HH', 65535, 65536-128)
    b[26*512:26*512+len(table)] = table
    pack_into('<B19xIQ', b, 27*512, 0x81, 2, 13)
    pack_into('<B3xI12xIQ', b, 27*512+32, 0x82, checksum(table), 3, len(table))
    return b


def record(name, first, size, valid=None, directory=False, linear=True):
    count = (len(name)+14)//15
    r = bytearray(32*(count+2))
    pack_into('<BB2xH', r, 0, 0x85, count+1, 16 if directory else 32)
    pack_into('<BBxBH', r, 32, 0xc0, 3 if linear else 1, len(name),
              checksum(name.upper().encode('utf-16le'), 16))
    pack_into('<Q4xIQ', r, 40, size if valid is None else valid, first, size)
    for i in range(count):
        pack_into('<Bx30s', r, 64+32*i, 0xc1, name[15*i:15*i+15].encode('utf-16le'))
    pack_into('<H', r, 2, checksum(r[:2]+r[4:], 16))
    return r


def populate(b):
    v = Volume(b)
    bs = v.bs
    base = next(i for i in range(2, v.limit-6) if not any(v.used(j) for j in range(i, i+6)))
    for c in range(base, base+6):
        b[v.offset(v.map_start)+(c-2)//8] |= 1 << ((c-2)%8)
    for c, link in [(v.root, base), (base, 0xffffffff), (base+1, base+5), (base+5, 0xffffffff)]:
        pack_into('<I', b, v.fat+4*c, link)
    # Start the file set in the last slot of the original root cluster.
    root = v.offset(v.root)
    for pos in range(root, root+bs-32, 32):
        if not b[pos]:
            b[pos] = 5  # deleted primary
    r = record('A long mixed name.txt', base+2, bs+12, bs+3)
    b[root+bs-32:root+bs] = r[:32]
    more = r[32:] + record('Sub', base+4, bs, directory=True)
    b[v.offset(base):v.offset(base)+len(more)] = more
    for i, ch in [(1, b'A'), (2, b'X'), (3, b'Y'), (5, b'B')]:
        pos = v.offset(base+i)
        b[pos:pos+bs] = ch*bs
    child = record('Chain.bin', base+1, bs+7, linear=False)
    pos = v.offset(base+4)
    b[pos:pos+len(child)] = child
    return base


def verify(b):
    v = Volume(b)
    assert v.read('a LONG mixed NAME.TXT') == b'X'*v.bs+b'YYY'+bytes(9)
    assert v.read('sub/CHAIN.BIN') == b'A'*v.bs+b'B'*7


def make(path):
    with path.open('xb') as f:
        f.truncate(32 << 20)
    subprocess.run(['mkfs.exfat', '-c', '4096', str(path.resolve())], check=True)
    b = bytearray(path.read_bytes())
    populate(b)
    verify(b)
    path.write_bytes(b)


class ExFatTests(unittest.TestCase):
    def setUp(self):
        self.b = synthetic()
        self.base = populate(self.b)
        self.v = Volume(self.b)

    def test_streams(self):
        verify(self.b)

    def test_bad_checksums(self):
        for pos in (90, 11*512+12, 26*512, self.v.offset(self.base)+34):
            with self.subTest(pos=pos), self.assertRaises(ValueError):
                b = self.b.copy()
                b[pos] ^= 1
                Volume(b).read('A long mixed name.txt')

    def test_name_hash(self):
        # Keep the entry checksum valid so only the stream name hash fails.
        pos = self.v.offset(self.base+4)
        self.b[pos+36] ^= 1
        raw = self.b[pos:pos+2] + self.b[pos+4:pos+96]
        pack_into('<H', self.b, pos+2, checksum(raw, 16))
        with self.assertRaises(ValueError):
            self.v.read('Sub/Chain.bin')

    def test_geometry(self):
        for pos, value in [(80, 23), (84, 0), (88, 27), (96, self.v.limit)]:
            b = self.b.copy()
            pack_into('<I', b, pos, value)
            b[11*512:12*512] = pack('<I', boot_sum(b))*128
            with self.assertRaises(ValueError):
                Volume(b)

    def test_unallocated(self):
        self.b[25*512] &= ~(1 << (self.base+1-2))
        with self.assertRaises(ValueError):
            Volume(self.b).read('Sub/Chain.bin')

    def test_broken_chain(self):
        for link in (0xffffffff, self.base+1, self.v.limit):
            pack_into('<I', self.b, self.v.fat+4*(self.base+1), link)
            with self.assertRaises(ValueError):
                self.v.read('Sub/Chain.bin')

    @unittest.skipUnless(shutil.which('mkfs.exfat'), 'install exfatprogs')
    def test_mkfs(self):
        with tempfile.TemporaryDirectory() as tmp:
            make(Path(tmp)/'test.img')


if __name__ == '__main__':
    if sys.argv[1:2] == ['--make']:
        make(Path(sys.argv[2]))
    else:
        unittest.main()

"""Host reference for FileSysISO.HC. Run with python3 tools/tests/test_iso9660.py."""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SECTOR = 2048


def u32(data, offset):
    return int.from_bytes(data[offset:offset+4], 'little')


def rock_name(area, image):
    result = bytearray()
    hops = 0
    while len(area) >= 4:
        tag, n = area[:2], area[2]
        if not 4 <= n <= len(area) or area[3] != 1 or tag == b'ST':
            break
        if tag == b'NM':
            if n < 5 or area[4] > 1 or len(result)+n-5 > 255:
                break
            result.extend(area[5:n])
            if not area[4]:
                return bytes(result)
        if tag == b'CE' and n == 28:
            hops += 1
            sector, off, length = (u32(area, i) for i in (4, 12, 20))
            if hops > 4 or off+length > SECTOR or sector >= len(image)//SECTOR:
                break
            start = sector*SECTOR+off
            area = image[start:start+length]
        else:
            area = area[n:]
    return b''


def entries(image, root, mode):
    base = root*SECTOR
    end = base+u32(image, base+10)
    if end > len(image) or end < base+34 or image[base+32:base+34] != b'\1\0':
        raise ValueError('invalid directory')
    multi = False
    pos = base
    while pos < end:
        n = image[pos]
        if not n:
            pos += SECTOR-pos%SECTOR
            continue
        if n < 34 or pos+n > end or pos%SECTOR+n > SECTOR:
            raise ValueError('record crosses boundary')
        r = image[pos:pos+n]
        pos += n
        k = r[32]
        if not k or 33+k > n:
            raise ValueError('invalid identifier')
        if multi or r[25] & 128:
            multi = bool(r[25] & 128)
            continue
        name = bytes(r[33:33+k])
        if name in (b'\0', b'\1'):
            continue
        nm = rock_name(r[34+k-(k&1):], image) if mode == 'rock' else b''
        if mode == 'joliet':
            name = name.decode('utf-16-be').encode()
        name = nm or name.split(b';')[0].removesuffix(b'.')
        start = (u32(r, 2)+r[1])*SECTOR
        size = u32(r, 10)
        if start+size > len(image):
            raise ValueError('invalid extent')
        yield name, (start//SECTOR, image[start:start+size])


class ISOTest(unittest.TestCase):
    def test_extent_sequence(self):
        image = bytearray(SECTOR)
        for pos, name in ((0, 0), (34, 65), (68, 65), (102, 66)):
            image[pos] = 34
            image[pos+32:pos+34] = bytes((1, name))
        image[10:14] = SECTOR.to_bytes(4, 'little')
        image[34+25] = 128
        self.assertEqual(list(dict(entries(image, 0, 'plain'))), [b'B'])
        image[104:108] = (2).to_bytes(4, 'little')
        with self.assertRaises(ValueError):
            list(entries(image, 0, 'plain'))

    def test_malformed(self):
        image = bytearray(SECTOR)
        image[0] = 34
        image[32] = 1
        image[10:14] = SECTOR.to_bytes(4, 'little')
        for n in (1, 33, 255):
            image[34] = n
            image[66] = 255
            with self.assertRaises(ValueError):
                list(entries(image, 0, 'plain'))
        self.assertFalse(rock_name(b'NM\x08\x01\x01abc', b''))
        self.assertFalse(rock_name(b'CE\x1c\x01'+bytes(24), b''))

    @unittest.skipUnless(shutil.which('xorriso') or shutil.which('genisoimage'),
                         'install xorriso or genisoimage')
    def test_images(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)/'DATA.ISO'
            for kind in ('plain', 'joliet', 'rock', 'both'):
                with self.subTest(kind=kind):
                    subprocess.run([Path(__file__).with_name('make_iso.sh'), path, kind],
                                   check=True)
                    image = path.read_bytes()
                    primary = image[16*SECTOR:17*SECTOR]
                    self.assertEqual(primary[:7], b'\1CD001\1')
                    root = u32(primary, 158)
                    if image[root*SECTOR+34:root*SECTOR+41] == b'SP\7\1\xbe\xef\0':
                        mode = 'rock'
                    elif image[17*SECTOR+88:17*SECTOR+90] == b'%/':
                        mode = 'joliet'
                        root = u32(image, 17*SECTOR+158)
                    else:
                        mode = 'plain'
                    self.assertEqual(mode, 'rock' if kind == 'both' else kind)
                    files = dict(entries(image, root, mode))
                    self.assertEqual(files[b'README.TXT'][1], b'CalicOS optical test\n')
                    self.assertEqual(files[b'ITEM100.TXT'][1], b'100\n')
                    self.assertEqual(files[b'EMPTY.TXT'][1], b'')
                    if mode != 'plain':
                        sub = dict(entries(image, files[b'Mixed Case'][0], mode))
                        name = b'A long file name exceeding thirty seven bytes.txt'
                        self.assertEqual(sub[name][1], b'long name works\n')
                    if mode == 'rock':
                        self.assertEqual(files[b'x'*190+b'.txt'][1], b'continuation\n')


if __name__ == '__main__':
    unittest.main()

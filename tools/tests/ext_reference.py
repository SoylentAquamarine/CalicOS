"""List generated ext images and optionally compare every entry to the source tree."""
import os
import stat
import sys
from pathlib import Path


def num(data, offset, width=4):
    return int.from_bytes(data[offset:offset + width], 'little')


class Ext:
    def __init__(self, image):
        self.file = image.open('rb')
        sb = self.read(1024, 1024)
        assert num(sb, 56, 2) == 0xef53
        self.bs = 1024 << num(sb, 24)
        self.table = (num(sb, 20) + 1) * self.bs
        self.ipg = num(sb, 40)
        self.isize = num(sb, 88, 2) or 128
        self.desc = num(sb, 254, 2) if num(sb, 96) & 128 else 32

    def read(self, offset, size):
        self.file.seek(offset)
        data = self.file.read(size)
        assert len(data) == size
        return data

    def inode(self, ino):
        group, idx = divmod(ino - 1, self.ipg)
        d = self.read(self.table + group * self.desc, self.desc)
        table = num(d, 8) + (num(d, 40) << 32)
        return self.read(table * self.bs + idx * self.isize, self.isize)

    def block(self, n):
        return self.read(n * self.bs, self.bs) if n else bytes(self.bs)

    def extents(self, node, depth):
        assert num(node, 0, 2) == 0xf30a and num(node, 6, 2) == depth
        for i in range(num(node, 2, 2)):
            e = node[12 + i*12:24 + i*12]
            if depth:
                yield from self.extents(self.block(num(e, 4) + (num(e, 8, 2) << 32)), depth-1)
            elif num(e, 4, 2) <= 32768:
                yield num(e, 0), num(e, 4, 2), num(e, 8) + (num(e, 6, 2) << 32)

    def data(self, inode, pos, size):
        pointers = inode[40:100]
        if stat.S_ISLNK(num(inode, 0, 2)) and size < 60:
            return pointers[:size]
        result = bytearray()
        while len(result) < size:
            logical, off = divmod(pos + len(result), self.bs)
            if num(inode, 32) & 0x80000:
                n = next((p + logical - start for start, length, p in
                          self.extents(pointers, num(pointers, 6, 2))
                          if start <= logical < start + length), 0)
            elif logical < 12:
                n = num(pointers, logical * 4)
            else:
                idx, fan = logical - 12, self.bs // 4
                for level in range(1, 4):
                    if idx < fan**level:
                        break
                    idx -= fan**level
                n = num(pointers, 44 + 4 * level)
                for power in reversed(range(level)):
                    n = num(self.block(n), 4 * (idx // fan**power % fan))
            result.extend(self.block(n)[off:off + size - len(result)])
        return bytes(result)

    def walk(self, ino=2, prefix=Path()):
        directory = self.inode(ino)
        for pos in range(0, num(directory, 4), self.bs):
            data = self.data(directory, pos, self.bs)
            i = 0
            while i < self.bs:
                child, length = num(data, i), num(data, i+4, 2)
                assert 8 <= length <= self.bs-i
                name = os.fsdecode(data[i+8:i+8+data[i+6]])
                i += length
                if child and name not in ('.', '..'):
                    inode = self.inode(child)
                    path = prefix / name
                    yield path, inode
                    if stat.S_ISDIR(num(inode, 0, 2)):
                        yield from self.walk(child, path)


def main(image, tree=None):
    fs = Ext(image)
    seen = set()
    for path, inode in fs.walk():
        mode = num(inode, 0, 2)
        size = num(inode, 4) + (num(inode, 108) << 32)
        print(stat.filemode(mode)[0], size, path)
        seen.add(path)
        if tree and path != Path("lost+found"):
            src = tree / path
            assert stat.S_IFMT(mode) == stat.S_IFMT(src.lstat().st_mode), path
            if stat.S_ISLNK(mode):
                assert fs.data(inode, 0, size) == os.fsencode(os.readlink(src))
            elif stat.S_ISREG(mode):
                assert size == src.stat().st_size
                with src.open('rb') as f:
                    offsets = range(0, size, 65536)
                    if size > 2**32:
                        offsets = [0, 65536, 131072, 2**31, 2**32-1024]
                    for pos in offsets:
                        f.seek(pos)
                        expected = f.read(65536)
                        assert fs.data(inode, pos, len(expected)) == expected, (path, pos)
    if tree:
        assert seen - {Path('lost+found')} == {p.relative_to(tree) for p in tree.rglob('*')}


if __name__ == '__main__':
    main(*map(Path, sys.argv[1:]))

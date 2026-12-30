"""Read native HFS+/HFSX volumes. Run on a raw volume, without a partition table."""
import struct
import sys
from pathlib import Path


def number(buf, offset, width=4):
    if offset < 0 or offset + width > len(buf):
        raise ValueError("short record")
    return int.from_bytes(buf[offset:offset + width], "big")


class Volume:
    def __init__(self, data):
        self.data = memoryview(data)
        h = self.data[1024:1536]
        if number(h, 0) not in (0x482B0004, 0x48580005):
            raise ValueError("signature")
        if number(h, 4) & 0x900 != 0x100:
            raise ValueError("dirty")
        self.bs, self.blocks = struct.unpack_from(">II", h, 40)
        if (not 512 <= self.bs <= 1048576 or self.bs & (self.bs - 1)
                or not self.blocks or self.blocks * self.bs > len(data)):
            raise ValueError("geometry")
        self.extra = {}
        self.catalog = h[272:352]
        self.extents = h[192:272]

    def overflow(self, cnid, kind, start):
        key = (cnid, kind, start)
        if key not in self.extra:
            for r in self.records(self.extents, 3):
                if len(r) < 76 or number(r, 0, 2) != 10:
                    raise ValueError("extent key")
                self.extra[number(r, 4), r[2], number(r, 8)] = r[12:76]
        if key not in self.extra:
            raise ValueError("missing overflow")
        return self.extra[key]

    def fork(self, desc, cnid, kind=0):
        size, total = number(desc, 0, 8), number(desc, 12)
        if size > total * self.bs or total > self.blocks:
            raise ValueError("fork size")
        runs = desc[16:80]
        data = bytearray()
        while len(data) < size:
            for b, n in struct.iter_unpack(">II", runs):
                if not n or b + n > self.blocks or len(data) // self.bs + n > total:
                    raise ValueError("extent range")
                data.extend(self.data[b * self.bs:(b + n) * self.bs])
                if len(data) >= size:
                    return data[:size]
            if cnid == 3:
                raise ValueError("extents file overflow")
            runs = self.overflow(cnid, kind, len(data) // self.bs)
        return data

    def records(self, desc, cnid):
        tree = self.fork(desc, cnid)
        n, size, total = number(tree, 24), number(tree, 32, 2), number(tree, 36)
        if (tree[8] != 1 or not 512 <= size <= 32768 or size & (size - 1)
                or total * size > len(tree)):
            raise ValueError("tree header")
        prev = 0
        seen = set()
        while n:
            if n >= total or n in seen:
                raise ValueError("leaf chain")
            seen.add(n)
            leaf = tree[n * size:(n + 1) * size]
            count = number(leaf, 10, 2)
            limit = size - 2 * (count + 1)
            if (number(leaf, 4) != prev or leaf[8:10] != b"\xff\x01"
                    or not count or limit < 14):
                raise ValueError("leaf")
            offsets = struct.unpack_from(f">{count + 1}H", leaf, limit)[::-1]
            for a, b in zip(offsets, offsets[1:]):
                if a < 14 or a % 2 or b < a + 4 or b > limit:
                    raise ValueError("offset table")
                yield leaf[a:b]
            prev, n = n, number(leaf, 0)

    def entries(self):
        root = False
        for r in self.records(self.catalog, 4):
            k = number(r, 0, 2) + 2
            if not 8 <= k <= 518 or k != 8 + 2 * number(r, 6, 2):
                raise ValueError("catalog key")
            parent = number(r, 2)
            name = r[8:k].decode("utf-16-be")
            entry = r[k:]
            kind = number(entry, 0, 2)
            if kind in (1, 2):
                if len(entry) < (88 if kind == 1 else 248):
                    raise ValueError("catalog value")
                if not root:
                    if (parent, kind, number(entry, 8)) != (1, 1, 2):
                        raise ValueError("root")
                    root = True
                yield parent, name, entry
        if not root:
            raise ValueError("empty catalog")


if __name__ == "__main__":
    for parent, name, entry in Volume(Path(sys.argv[1]).read_bytes()).entries():
        print(parent, repr(name), number(entry, 8), number(entry, 88, 8) if len(entry) >= 248 else "dir")

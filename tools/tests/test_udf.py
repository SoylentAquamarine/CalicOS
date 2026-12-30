"""Host side of FileSysUDF.HC: builds small UDF images and reads them back.

python3 tools/tests/test_udf.py              run the tests
python3 tools/tests/test_udf.py --make DIR   write the QEMU fixtures and SHA256SUMS.json

The reader below is a second implementation of the rules FileSysUDF.HC follows, so it
checks the images, not the HolyC: that is tested in QEMU with the --make fixtures. 7z (when
installed) reads the images independently. mkudffs and genisoimage images are also read when
those tools are installed.
"""
import binascii
import hashlib
import json
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

S = 2048
PART = 257          # first sector of the partition; the anchor is at 256
VDS, RVDS = 32, 48


def le16(v): return struct.pack('<H', v)
def le32(v): return struct.pack('<I', v)
def le64(v): return struct.pack('<Q', v)
def u16(b, o): return struct.unpack_from('<H', b, o)[0]
def u32(b, o): return struct.unpack_from('<I', b, o)[0]
def u64(b, o): return struct.unpack_from('<Q', b, o)[0]


def crc(data):
    return binascii.crc_hqx(bytes(data), 0)     # CRC-ITU-T, initial value 0


def tag(ident, body, loc, version=2):
    """A descriptor: 16-byte tag followed by body."""
    t = bytearray(16)
    t[0:2], t[2:4] = le16(ident), le16(version)
    t[8:10], t[10:12], t[12:16] = le16(crc(body)), le16(len(body)), le32(loc)
    t[4] = (sum(t) - t[4]) & 255
    return bytes(t) + bytes(body)


def regid(name, suffix=b''):
    return b'\0' + name.ljust(23, b'\0') + suffix.ljust(8, b'\0')


def cs0(name):
    """OSTA compressed Unicode: 8 bits a character if all fit, else 16."""
    if all(ord(c) < 256 for c in name):
        return b'\x08' + name.encode('latin-1')
    return b'\x10' + name.encode('utf-16-be')


def stamp():
    return struct.pack('<HHBBBBBBBB', 0x1000, 2026, 12, 30, 12, 34, 56, 0, 0, 0)


class Node:
    def __init__(self, kind, data=b'', alloc='short', **kw):
        self.kind, self.data, self.alloc = kind, data, alloc
        self.children = []          # (name, Node, file characteristics)
        self.pieces = kw.get('pieces', 1)
        self.aed = kw.get('aed', False)
        self.hole = kw.get('hole', None)    # block index left unrecorded
        self.lbn = None


def Dir(*children, **kw):
    n = Node(4, alloc=kw.pop('alloc', 'short'), **kw)
    n.children = [(c[0], c[1], c[2] if len(c) > 2 else (2 if c[1].kind == 4 else 0))
                  for c in children]
    return n


def File(data, alloc='short', **kw):
    return Node(5, data, alloc, **kw)


class Builder:
    def __init__(self, root, rev=0x102, efe=False):
        self.rev, self.efe, self.root = rev, efe, root
        self.blocks = {}            # lbn -> bytes
        self.next = 0
        self.marks = {}             # name -> lbn, for the damage cases

    def alloc(self, count=1):
        first = self.next
        self.next += max(count, 0)
        return first

    def put(self, lbn, data):
        for i in range(0, len(data), S):
            self.blocks[lbn + i // S] = data[i:i + S]

    def number(self, node, seen):
        """Give every node its ICB block first: directories must know their children's."""
        if node in seen:
            return
        seen.add(node)
        node.lbn = self.alloc()
        for _, child, _ in node.children:
            self.number(child, seen)

    def extents(self, node, data):
        """Write data, return [(type, length, lbn)]."""
        out = []
        if not data:
            return out
        blocks = (len(data) + S - 1) // S
        per = max(1, (blocks + node.pieces - 1) // node.pieces)
        for first in range(0, blocks, per):
            n = min(per, blocks - first)
            part = data[first * S:(first + n) * S]
            if node.hole is not None and first <= node.hole < first + n:
                out.append((1, len(part), self.alloc(n)))   # allocated, not recorded
                continue
            lbn = self.alloc(n)
            self.alloc(1)           # a gap, so the extents are not neighbours
            self.put(lbn, part)
            out.append((0, len(part), lbn))
        return out

    def ads(self, node, extents):
        def one(kind, length, lbn):
            word = le32(length | kind << 30)
            if node.alloc == 'long':
                return word + le32(lbn) + bytes(8)
            return word + le32(lbn)
        if not node.aed or len(extents) < 2:
            return b''.join(one(*e) for e in extents)
        # one descriptor in the ICB, the rest in a chain of AEDs, one each
        chain = [self.alloc() for _ in extents[1:]]
        for i, e in enumerate(extents[1:]):
            body = one(*e)
            if i + 1 < len(chain):
                body += one(3, S, chain[i + 1])
            self.put(chain[i], tag(258, le32(0) + le32(len(body)) + body, chain[i]))
        self.marks['aed'] = chain[0]
        return one(*extents[0]) + one(3, S, chain[0])

    def icb(self, node, size, alloc, ads, links=1):
        flags = {'short': 0, 'long': 1, 'embedded': 3}[alloc]
        icbtag = le32(0) + le16(4) + le16(0) + le16(1) + bytes([0, node.kind]) + bytes(6) + le16(flags)
        head = icbtag + le32(0) * 2 + le32(0x7FFF) + le16(links) + bytes(2) + le32(0)
        blocks = 0 if alloc == 'embedded' else (size + S - 1) // S
        if self.efe:
            body = head + le64(size) * 2 + le64(blocks) + stamp() * 4 + le32(1) + le32(0)
            body += bytes(32) + regid(b'*CalicOS test') + le64(node.lbn + 16) + le32(0) + le32(len(ads))
            ident = 266
        else:
            body = head + le64(size) + le64(blocks) + stamp() * 3 + le32(1)
            body += bytes(16) + regid(b'*CalicOS test') + le64(node.lbn + 16) + le32(0) + le32(len(ads))
            ident = 261
        return tag(ident, body + ads, node.lbn)

    def fid(self, name, child, chars, loc):
        ident = cs0(name) if name else b''
        body = le16(1) + bytes([chars, len(ident)]) + le32(S) + le32(child.lbn) + le16(0) + bytes(6)
        body += le16(0) + ident
        body += bytes(-(16 + len(body)) % 4)
        return tag(257, body, loc)

    def emit(self, node, parent, done):
        if node in done:
            return
        done.add(node)
        if node.kind == 4:       # its own blocks before the children's
            data = self.fid('', parent, 10, node.lbn)
            for name, child, chars in node.children:
                data += self.fid(name, child, chars, node.lbn)
        else:
            data = node.data
        if node.alloc == 'embedded' and len(data) <= S - 216:
            raw = self.icb(node, len(data), 'embedded', data)
        else:
            alloc = 'short' if node.alloc == 'embedded' else node.alloc
            raw = self.icb(node, len(data), alloc, self.ads(node, self.extents(node, data)))
        self.put(node.lbn, raw)
        for _, child, _ in node.children:
            self.emit(child, node, done)

    def vds(self, start, plen, maps=None):
        out = {}
        pvd = le32(1) + bytes(4) + bytes(480)
        pd = le32(2) + le16(1) + le16(0) + regid(b'+NSR02') + bytes(128) + le32(1)
        pd += le32(PART) + le32(plen) + regid(b'*CalicOS test') + bytes(128 + 156)
        maps = maps or bytes([1, 6]) + le16(1) + le16(0)
        nmaps = 1
        lvd = le32(3) + bytes(64) + bytes(128) + le32(S)
        lvd += regid(b'*OSTA UDF Compliant', le16(self.rev))
        lvd += le32(S) + le32(0) + le16(0) + bytes(6)       # long_ad of the file set
        lvd += le32(len(maps)) + le32(nmaps) + regid(b'*CalicOS test') + bytes(128)
        lvd += le32(0) + le32(0) + maps
        for i, (ident, body) in enumerate(((1, pvd), (5, pd), (6, lvd), (8, bytes(496)))):
            out[start + i] = tag(ident, body, start + i)
        return out

    def image(self, total=None, bridge=None, maps=None):
        fsd = self.alloc()
        assert fsd == 0
        self.number(self.root, set())
        self.emit(self.root, self.root, set())
        body = stamp() + le16(3) * 2 + le32(1) * 4 + bytes(64 + 128 + 64 + 32 + 32 + 32)
        body += le32(S) + le32(self.root.lbn) + le16(0) + bytes(6)
        body = body.ljust(496, b'\0')
        self.put(0, tag(256, body, 0))
        plen = self.next
        total = total or PART + plen + 2
        img = bytearray(total * S)
        at = 16
        if bridge:
            at = 18
        for i, name in enumerate((b'BEA01', b'NSR02', b'TEA01')):
            img[(at + i) * S:(at + i) * S + 7] = b'\0' + name + b'\1'
        for start in (VDS, RVDS):
            for sec, raw in self.vds(start, plen, maps).items():
                img[sec * S:sec * S + len(raw)] = raw
        anchor = le32(16 * S) + le32(VDS) + le32(16 * S) + le32(RVDS) + bytes(480)
        for sec in (256, total - 1):
            img[sec * S:sec * S + 512] = tag(2, anchor, sec)
        for lbn, raw in self.blocks.items():
            img[(PART + lbn) * S:(PART + lbn) * S + len(raw)] = raw
        if bridge:
            iso_tree(img, total, bridge)
        return img


def both32(v): return le32(v) + struct.pack('>I', v)
def both16(v): return le16(v) + struct.pack('>H', v)


def iso_tree(img, total, files):
    """A one-directory ISO 9660 tree (PVD at 16, root at 22, data from 23) for a bridge disc."""
    def record(name, sector, size, flags):
        r = bytearray(33 + len(name) + (1 - len(name) % 2))
        r[0] = len(r)
        r[2:10], r[10:18] = both32(sector), both32(size)
        r[18:25] = bytes((126, 12, 30, 12, 0, 0, 0))
        r[25] = flags
        r[28:32] = both16(1)
        r[32] = len(name)
        r[33:33 + len(name)] = name
        return bytes(r)
    root, data = 22, 23
    listing = record(b'\0', root, S, 2) + record(b'\1', root, S, 2)
    for name, content in files.items():
        listing += record(name.encode() + b';1', data, len(content), 0)
        img[data * S:data * S + len(content)] = content
        data += max(1, (len(content) + S - 1) // S)
    assert data < VDS and len(listing) <= S
    img[root * S:root * S + len(listing)] = listing
    pvd = bytearray(S)
    pvd[0:7] = b'\1CD001\1'
    pvd[80:88] = both32(total)
    pvd[128:132] = both16(S)
    pvd[156:190] = record(b'\0', root, S, 2)
    img[16 * S:17 * S] = pvd
    img[17 * S:17 * S + 7] = b'\xffCD001\1'


# ------------------------------------------------------------------------------ reader

class Bad(ValueError):
    pass


def check(b, ident, loc=None):
    if len(b) < 16 or u16(b, 0) != ident or (sum(b[:16]) - b[4]) & 255 != b[4] or u16(b, 2) not in (2, 3):
        raise Bad('tag')
    n = u16(b, 10)
    if n > len(b) - 16 or crc(b[16:16 + n]) != u16(b, 8):
        raise Bad('crc')
    if loc is not None and u32(b, 12) != loc:
        raise Bad('location')


class Reader:
    def __init__(self, image):
        self.img = image
        self.n = len(image) // S
        self.errors = []
        for at in (256, self.n - 1, self.n - 257):
            if at >= 16 and at < self.n:
                try:
                    check(self.sector(at), 2, at)
                except Bad:
                    continue
                a = self.sector(at)
                for j in (0, 8):
                    try:
                        return self.volume(u32(a, 20 + j), u32(a, 16 + j))
                    except Bad as e:
                        self.errors.append(str(e))
        raise Bad('not a UDF volume')

    def sector(self, k):
        if not 0 <= k < self.n:
            raise Bad('sector out of range')
        return bytes(self.img[k * S:(k + 1) * S])

    def volume(self, loc, length):
        pds, lvd = [], None
        for i in range(min(length // S, 64)):
            b = self.sector(loc + i)
            ident = u16(b, 0)
            if not ident:
                break
            check(b, ident, loc + i)
            if ident == 8:
                break
            if ident == 5 and b[25:30] == b'+NSR0':
                pds.append((u32(b, 16), u16(b, 22), u32(b, 188), u32(b, 192)))
            if ident == 6:
                lvd = b
        if not lvd or not pds:
            raise Bad('incomplete sequence')
        if u32(lvd, 212) != S or lvd[217:236] != b'*OSTA UDF Compliant':
            raise Bad('not OSTA UDF')
        if not 0x102 <= u16(lvd, 240) <= 0x201:
            raise Bad('revision')
        if u32(lvd, 268) != 1 or lvd[440] != 1 or lvd[441] != 6:
            raise Bad('partition map')
        found = [p for p in pds if p[1] == u16(lvd, 444)]
        if not found:
            raise Bad('no partition')
        _, _, self.start, plen = max(found)
        if not plen or self.start >= self.n:
            raise Bad('partition range')
        self.len = min(plen, self.n - self.start)
        lbn = u32(lvd, 252)
        if lbn >= self.len:
            raise Bad('file set range')
        fsd = self.sector(self.start + lbn)
        check(fsd, 256, lbn)
        self.root = self.start + u32(fsd, 404)
        if self.node(self.root)['kind'] != 4:
            raise Bad('root is not a directory')

    def node(self, sector):
        lbn = sector - self.start
        if not 0 <= lbn < self.len:
            raise Bad('ICB out of range')
        b = self.sector(sector)
        ident = u16(b, 0)
        if ident not in (261, 266):
            raise Bad('not a file entry')
        check(b, ident, lbn)
        base, lpos = (176, 168) if ident == 261 else (216, 208)
        lea, lad = u32(b, lpos), u32(b, lpos + 4)
        if u16(b, 20) != 4 or base + lea + lad > S:
            raise Bad('file entry layout')
        alloc, size = b[34] & 7, u64(b, 56)
        if alloc in (2,) or alloc > 3 or size > self.len * S or (alloc == 3 and size > lad):
            raise Bad('allocation or size')
        return dict(kind=b[27], alloc=alloc, size=size, ad=b[base + lea:base + lea + lad])

    def read(self, sector):
        nd = self.node(sector)
        size, ad = nd['size'], nd['ad']
        if nd['alloc'] == 3:
            return ad[:size]
        step = 16 if nd['alloc'] == 1 else 8
        out, off, hops = bytearray(size), 0, 0
        while off < size:
            if len(ad) < step or not u32(ad, 0) & 0x3FFFFFFF:
                raise Bad('short allocation list')
            kind, length, lbn = u32(ad, 0) >> 30, u32(ad, 0) & 0x3FFFFFFF, u32(ad, 4)
            if lbn >= self.len or (step == 16 and u16(ad, 8)):
                raise Bad('extent out of range')
            if kind == 3:
                hops += 1
                if hops > 256:
                    raise Bad('allocation descriptor loop')
                b = self.sector(self.start + lbn)
                check(b, 258, lbn)
                if u32(b, 20) > S - 24:
                    raise Bad('AED length')
                ad = b[24:24 + u32(b, 20)]
                continue
            if off % S:
                raise Bad('partial extent inside a file')
            if kind == 0:
                if lbn + (length + S - 1) // S > self.len:
                    raise Bad('extent out of range')
                n = min(length, size - off)
                out[off:off + n] = self.img[(self.start + lbn) * S:(self.start + lbn) * S + n]
            off += length
            ad = ad[step:]
        return bytes(out)

    def entries(self, sector):
        nd = self.node(sector)
        if nd['kind'] != 4 or nd['size'] > 0x400000:
            raise Bad('directory')
        data, pos = self.read(sector), 0
        while pos + 38 <= len(data):
            lfi, liu = data[pos + 19], u16(data, pos + 36)
            n = (38 + liu + lfi + 3) & ~3
            if pos + n > len(data):
                raise Bad('identifier past end')
            f = data[pos:pos + n]
            check(f, 257)
            pos += n
            if f[18] & 12 or u16(f, 28) or u32(f, 24) >= self.len:
                continue
            raw = f[38 + liu:38 + liu + lfi]
            if len(raw) < 2 or raw[0] not in (8, 16) or (raw[0] == 16 and len(raw) % 2 == 0):
                continue
            name = raw[1:].decode('latin-1' if raw[0] == 8 else 'utf-16-be', 'replace')
            if (name.startswith((' ', '~')) or name.endswith(' ') or name in ('.', '..')
                    or any(c < ' ' or c in '\\/:;*?"$\ufffd' for c in name)
                    or len(name.encode()) > 255):
                continue
            child = self.start + u32(f, 24)
            try:
                kind = self.node(child)['kind']
            except Bad as e:
                self.errors.append(f'{name}: {e}')
                continue
            if kind in (4, 5):
                yield name, child, kind == 4

    def tree(self):
        """{path: contents} of every readable file; errors are collected, never raised."""
        out, seen = {}, set()

        def walk(sector, path, depth):
            try:
                for name, child, isdir in self.entries(sector):
                    if isdir:
                        if depth < 32 and child not in seen and child != self.root:
                            seen.add(child)
                            walk(child, path + name + '/', depth + 1)
                        continue
                    try:
                        out[path + name] = self.read(child)
                    except Bad as e:
                        self.errors.append(f'{path + name}: {e}')
            except Bad as e:
                self.errors.append(f'{path or "/"}: {e}')
        walk(self.root, '', 0)
        return out


# ------------------------------------------------------------------------------ fixtures

def blob(seed, n):
    out = bytearray()
    i = 0
    while len(out) < n:
        out += hashlib.sha256(f'{seed}-{i}'.encode()).digest()
        i += 1
    return bytes(out[:n])


def deep(levels):
    node = Dir(('BOTTOM.TXT', File(b'bottom\n', 'embedded')))
    for i in range(levels, 0, -1):
        node = Dir((f'L{i}', node))
    return node


def good_tree():
    hole = bytearray(blob('hole', 6 * S))
    hole[2 * S:4 * S] = bytes(2 * S)
    return Dir(
        ('README.TXT', File(b'CalicOS UDF test\n', 'embedded')),
        ('EMBED.BIN', File(blob('embed', 1500), 'embedded')),
        ('EMPTY.TXT', File(b'')),
        ('ONE.BIN', File(blob('one', 3 * S))),
        ('BIG.BIN', File(blob('big', 3 * 1024 * 1024 + 777), 'short', pieces=7)),
        ('LONGAD.BIN', File(blob('long', 70000), 'long', pieces=3)),
        ('CHAIN.BIN', File(blob('chain', 40000), 'short', pieces=5, aed=True)),
        ('SPARSE.BIN', File(bytes(hole), 'short', pieces=3, hole=2)),
        ('Mixed Case', Dir(('A long file name exceeding thirty seven bytes.txt',
                            File(b'long name works\n')), alloc='embedded')),
        ('Gr\u00fc\u00dfe.txt', File(b'eight bit name\n')),
        ('\u03a9mega \u20ac.txt', File(b'sixteen bit name\n')),
        ('MANY', Dir(*[(f'ITEM{i:03}.TXT', File(f'{i}\n'.encode(), 'embedded'))
                       for i in range(1, 101)])),
        ('GONE.TXT', File(b'deleted'), 4),
    )


GOOD = {
    'udf102': dict(rev=0x102),
    'udf201': dict(rev=0x201, efe=True),
}

BRIDGE_ISO = {'ISOSIDE.TXT': b'from the ISO 9660 tree\n'}


def build(kind):
    if kind in GOOD:
        return Builder(good_tree(), **GOOD[kind]).image()
    if kind == 'bridge':
        return Builder(Dir(('UDFSIDE.TXT', File(b'from the UDF tree\n')))).image(bridge=BRIDGE_ISO)
    if kind.startswith('anchor-'):
        return anchors(kind)
    return damaged(kind)


def anchors(kind):
    size = len(Builder(good_tree()).image()) // S
    total = size + 300          # room for an anchor 256 sectors before the end
    img = Builder(good_tree()).image(total=total)
    body = img[256 * S + 16:256 * S + 512]
    img[256 * S:257 * S] = bytes(S)
    if kind == 'anchor-257':        # the last sector's copy is lost too
        at = total - 257
        assert not any(img[at * S:(at + 1) * S])
        img[at * S:at * S + 512] = tag(2, body, at)
        img[(total - 1) * S:] = bytes(S)
    return img


DAMAGE = ('checksum', 'crc', 'range', 'adloop', 'deep', 'cycle', 'reserve', 'garbage',
          'partlen', 'sparable', 'truncated')


def damaged(kind):
    """Images with one fault each; GOOD.TXT must stay readable where the volume mounts."""
    good = File(b'still readable\n', 'embedded')
    victim = File(blob('victim', 3 * S), 'short', pieces=3, aed=(kind == 'adloop'))
    other = File(blob('other', 2 * S))
    root = Dir(('GOOD.TXT', good), ('VICTIM.BIN', victim), ('OTHER.BIN', other),
               ('SUB', Dir(('INSIDE.TXT', File(b'inside\n')))))
    if kind == 'deep':
        root.children.append(('DEEP', deep(40), 2))
    if kind == 'cycle':
        a, b = Dir(), Dir()
        a.children = [('B', b, 2), ('B2', b, 2), ('UP', root, 2), ('SELF', a, 2)]
        b.children = [('A', a, 2), ('A2', a, 2), ('F.TXT', File(b'f\n'), 0)]
        root.children.append(('CYCLE', a, 2))
        # 2^30 paths through 30 directories: each must be entered once only
        chain = Dir(('END.TXT', File(b'end\n')))
        for i in range(30):
            chain = Dir(('X', chain), ('Y', chain))
        root.children.append(('DAG', chain, 2))
    bld = Builder(root)
    maps = None
    if kind == 'sparable':
        bld.rev = 0x150
        maps = bytes([2, 64, 0, 0]) + regid(b'*UDF Sparable Partition', le16(0x150)) + bytes(28)
    img = bld.image(maps=maps)

    def icb(node): return (PART + node.lbn) * S
    if kind == 'checksum':
        img[icb(victim) + 4] ^= 0x55
    elif kind == 'crc':
        img[icb(victim) + 56] ^= 1          # the length field, under the CRC
    elif kind == 'range':
        at = icb(victim)
        body = bytearray(img[at + 16:at + 16 + u16(img, at + 10)])
        ad = 160 + u32(body, 152)
        body[ad + 8 + 4:ad + 8 + 8] = le32(0x7FFFFFF0)      # second extent's block
        raw = tag(261, body, victim.lbn)
        img[at:at + len(raw)] = raw
    elif kind == 'adloop':
        lbn = bld.marks['aed']
        ad = le32(S | 3 << 30) + le32(lbn)
        raw = tag(258, le32(0) + le32(len(ad)) + ad, lbn)
        img[(PART + lbn) * S:(PART + lbn) * S + len(raw)] = raw
    elif kind == 'reserve':
        img[(VDS + 2) * S + 20] ^= 1        # main sequence bad, the reserve still good
    elif kind == 'garbage':
        img[VDS * S:(RVDS + 16) * S] = blob('garbage', (RVDS + 16 - VDS) * S)
    elif kind == 'partlen':
        for start in (VDS, RVDS):
            at = (start + 1) * S
            body = bytearray(img[at + 16:at + 16 + u16(img, at + 10)])
            body[176:180] = le32(0xFFFFFFF0)            # partition length
            raw = tag(5, body, start + 1)
            img[at:at + len(raw)] = raw
    elif kind == 'truncated':
        # cut inside VICTIM's first extent: it and everything written later is gone
        first = u32(Reader(img).node(PART + victim.lbn)['ad'], 4)
        img = img[:(PART + first) * S + S // 2]
    return img


def files_of(node, path=''):
    for name, child, chars in node.children:
        if chars & 4:
            continue
        if child.kind == 4:
            yield from files_of(child, path + name + '/')
        else:
            yield path + name, child.data


def make(out):
    out.mkdir(parents=True, exist_ok=True)
    sums = {}
    for kind in (*GOOD, 'bridge', 'anchor-last', 'anchor-257', *DAMAGE):
        (out / f'{kind}.udf').write_bytes(build(kind))
    for kind in GOOD:
        sums[kind] = {n: [len(d), hashlib.sha256(d).hexdigest()] for n, d in files_of(good_tree())}
    subprocess.run(['bash', Path(__file__).with_name('make_iso.sh'), out / 'plain.iso', 'both'], check=True)
    (out / 'SHA256SUMS.json').write_text(json.dumps(sums, indent=1, ensure_ascii=False))
    print('fixtures in', out)


# ------------------------------------------------------------------------------ tests

class UDFTest(unittest.TestCase):
    def test_crc(self):
        self.assertEqual(crc(b'123456789'), 0x31C3)

    def test_good(self):
        want = dict(files_of(good_tree()))
        for kind in GOOD:
            with self.subTest(kind=kind):
                r = Reader(build(kind))
                self.assertEqual(r.tree(), want)
                self.assertEqual(r.errors, [])

    def test_bridge(self):
        img = build('bridge')
        self.assertEqual(img[16 * S:16 * S + 6], b'\1CD001')
        self.assertEqual(Reader(img).tree(), {'UDFSIDE.TXT': b'from the UDF tree\n'})

    def test_backup_anchors(self):
        """Sector 256 lost: the anchor at the last sector, or 256 before it, serves."""
        want = dict(files_of(good_tree()))
        for kind in ('anchor-last', 'anchor-257'):
            with self.subTest(kind=kind):
                self.assertEqual(Reader(build(kind)).tree(), want)

    def test_damaged(self):
        for kind in DAMAGE:
            with self.subTest(kind=kind):
                if kind in ('garbage', 'sparable'):
                    with self.assertRaises(Bad):
                        Reader(build(kind))
                    continue
                r = Reader(build(kind))
                files = r.tree()
                self.assertEqual(files['GOOD.TXT'], b'still readable\n')
                if kind in ('checksum', 'crc', 'range', 'adloop', 'truncated'):
                    self.assertNotIn('VICTIM.BIN', files)
                    self.assertTrue(r.errors)
                if kind == 'deep':
                    self.assertFalse(any(n.endswith('BOTTOM.TXT') for n in files))

    def test_random_damage(self):
        """Flip bytes in the descriptors: the reader may refuse, but only with Bad."""
        base = build('udf102')
        for i in range(300):
            img = bytearray(base)
            r = hashlib.sha256(str(i).encode()).digest()
            for k in range(0, 24, 4):
                sector = (32, 33, 34, 256, PART, PART + 1, PART + 2, PART + 3)[r[k] % 8]
                img[sector * S + int.from_bytes(r[k + 1:k + 3], 'little') % 512] ^= r[k + 3] or 1
            try:
                Reader(img).tree()
            except Bad:
                pass

    @unittest.skipUnless(shutil.which('7z'), 'install 7zip')
    def test_7z_agrees(self):
        """An independent UDF reader must find the same files with the same contents.
        7z can't read unrecorded extents or chained descriptors, and calls a deleted
        identifier a header error, so those are left out here."""
        for kind in GOOD:
            with self.subTest(kind=kind), tempfile.TemporaryDirectory() as tmp:
                tree = good_tree()
                tree.children = [c for c in tree.children
                                 if c[0] not in ('CHAIN.BIN', 'SPARSE.BIN', 'GONE.TXT')]
                image, out = Path(tmp) / 'd.udf', Path(tmp) / 'out'
                image.write_bytes(Builder(tree, **GOOD[kind]).image())
                subprocess.run(['7z', 'x', '-tudf', f'-o{out}', str(image)], check=True,
                               stdout=subprocess.DEVNULL)
                for name, data in files_of(tree):
                    self.assertEqual((out / name).read_bytes(), data, name)

    def foreign(self, command):
        with tempfile.TemporaryDirectory() as tmp:
            image = Path(tmp) / 'd.udf'
            subprocess.run(command(image, Path(tmp)), check=True, stdout=subprocess.DEVNULL)
            return Reader(image.read_bytes()).tree()

    @unittest.skipUnless(shutil.which('mkudffs'), 'mkudffs not installed')
    def test_mkudffs(self):
        for rev in ('1.02', '2.01'):
            with self.subTest(rev=rev):
                self.assertEqual(self.foreign(lambda image, tmp: [
                    'mkudffs', '--blocksize=2048', f'--udfrev={rev}', '--media-type=dvd',
                    str(image), '2048']), {})

    @unittest.skipUnless(shutil.which('genisoimage'), 'genisoimage not installed')
    def test_genisoimage(self):
        def command(image, tmp):
            (tmp / 'tree').mkdir()
            (tmp / 'tree' / 'A.TXT').write_bytes(b'a\n')
            return ['genisoimage', '-quiet', '-udf', '-o', str(image), str(tmp / 'tree')]
        self.assertEqual(self.foreign(command)['A.TXT'], b'a\n')


if __name__ == '__main__':
    if len(sys.argv) == 3 and sys.argv[1] == '--make':
        make(Path(sys.argv[2]))
    else:
        unittest.main()

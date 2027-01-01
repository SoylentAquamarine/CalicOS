#!/usr/bin/env python3
"""Compare two results of tools/tests/codegen (docs/SQLITE-CALICO-C.md section 1.1).

    compare.py BASEDIR NEWDIR

Each folder holds SafeDump.BIN and SafeC.BIN.Z, and after FULL=1 also SafeK.BIN.

The two compilers must produce the same code. Only addresses may differ, because a compiler of
another size pushes everything after it elsewhere. A difference is accepted only if a 4 or 8
byte window around it means the same symbol plus the same offset in both dumps, read as an
absolute address or as a distance from the end of the window (of the instruction, where the
opcode says an immediate follows a RIP-relative operand). An absolute address may also lie up
to 128 bytes in front of a global variable (see before_array). There are no masks by hand.
Exit 0: the same. Exit 1: differences, listed with file and function.
"""
import os
import sys

PAGE = 12


class Symbols:
    """Address ranges, searchable by address. A range covers the 4 KB pages it touches."""

    def __init__(self):
        self.pages = {}
        self.seen = {}

    def add(self, kind, name, addr, size):
        # Several entries may share a name (a later one hides an earlier one): number them in
        # the order the hash chains give, which is the same in both runs.
        n = self.seen.get((kind, name), 0)
        self.seen[(kind, name)] = n + 1
        item = (addr, addr + size, (kind, name, n))
        for page in range(addr >> PAGE, (addr + size - 1 >> PAGE) + 1):
            self.pages.setdefault(page, []).append(item)

    def find(self, value):
        """Every (symbol, offset) that the address can mean."""
        return {(key, value - lo) for lo, hi, key in self.pages.get(value >> PAGE, ())
                if lo <= value < hi}


class File:
    def __init__(self, path):
        self.path = path
        self.syms = Symbols()
        self.funs = {}      # (name, n) -> (addr, size, code)
        self.vars = []      # (kind, name, size) of the file's variables
        self.status = None  # errors, warnings, exception


def parse(path):
    """One dump: the symbols known before the files, and the files."""
    data = open(path, 'rb').read()
    parents, files, pos, count = Symbols(), [], 0, None
    seen = {}
    while pos < len(data):
        end = data.index(b'\n', pos)
        line = data[pos:end].decode('latin-1')
        pos = end + 1
        tag, _, rest = line.partition(' ')
        if tag in ('S', 's'):
            kind, addr, size, name = rest.split(' ', 3)
            addr, size = int(addr, 16), int(size)
            if tag == 'S':
                parents.add(kind, name, addr, size)
            else:
                files[-1].syms.add(kind, name, addr, size)
                if kind in ('glbl', 'static'):
                    files[-1].vars.append((kind, name, size))
        elif tag == 'F':
            files.append(File(rest))
            seen = {}
        elif tag == 'f':
            addr, size, name = rest.split(' ', 2)
            addr, size = int(addr, 16), int(size)
            n = seen.get(name, 0)
            seen[name] = n + 1
            code = b''
            if size > 0:
                code = data[pos:pos + size]
                pos += size
                files[-1].syms.add('fun', name, addr, size)
            files[-1].funs[(name, n)] = (addr, size, code)
        elif tag == 'C':
            files[-1].status = rest
        elif tag == 'END':
            count = int(rest)
        else:
            raise SystemExit('%s: bad record %r at %d' % (path, line[:60], pos))
    if count != len(files):
        raise SystemExit('%s: not complete (END %s, %d files)' % (path, count, len(files)))
    return parents, files


def same_target(a, b, fa, fb, pa, pb):
    """True if address a in the first dump and b in the second mean the same place."""
    return bool((pa.find(a) | fa.syms.find(a)) & (pb.find(b) | fb.syms.find(b)))


def before_array(a, b, fa, fb, pa, pb):
    """True if a and b lie the same short way in front of the same global variable. The compiler
    folds a constant in an index into the array's address: char_map[ch-'A'] becomes
    ch added to the address of char_map less 'A'."""
    def starts(parents, f, value):
        return {key for key, off in parents.find(value) | f.syms.find(value)
                if off == 0 and key[0] == 'glbl'}
    return any(starts(pa, fa, a + k) & starts(pb, fb, b + k) for k in range(1, 129))


def imm_after(code, p):
    """If code[p:p+4] is the distance of a RIP-relative operand and an immediate follows it,
    the immediate's length, else 0. x86 counts such a distance from the end of the whole
    instruction, so the immediate lies between the window and the point counted from. Only
    the instruction forms that carry one are listed; the length comes from the opcode."""
    if p < 2 or code[p - 1] & 0xC7 != 0x05:  # ModRM: mod 0, r/m 101 = [RIP+disp32]
        return 0
    op, reg = code[p - 2], code[p - 1] >> 3 & 7
    i = p - 3  # before the opcode: a REX byte, and before that the operand size prefix
    if i >= 0 and code[i] & 0xF0 == 0x40:
        i -= 1
    word = i >= 0 and code[i] == 0x66  # then the immediate has 2 bytes
    if p >= 3 and code[p - 3] == 0x0F:
        return 1 if op == 0xBA else 0       # BT, BTS, BTR, BTC with a bit number
    if op in (0x80, 0x83, 0xC0, 0xC1, 0xC6, 0x6B) or op == 0xF6 and reg < 2:
        return 1
    if op in (0x81, 0xC7, 0x69) or op == 0xF7 and reg < 2:
        return 2 if word else 4
    return 0


def diff_fun(fa, fb, pa, pb, a, b):
    """Offsets of bytes that no address window explains, and the number of windows used."""
    (addr_a, size, ca), (addr_b, _, cb) = a, b
    bad, windows, done = [], 0, 0  # done: bytes before this are explained
    for i in range(size):
        if i < done or ca[i] == cb[i]:
            continue
        for w, p in ((w, p) for w in (4, 8) for p in range(i - w + 1, i + 1)):
            if p < done or p + w > size:
                continue
            ua, ub = (int.from_bytes(c[p:p + w], 'little') for c in (ca, cb))
            sa, sb = (u - (1 << 8 * w) if u >> (8 * w - 1) else u for u in (ua, ub))
            end = p + w
            if w == 4:
                k = imm_after(ca, p)
                if k and imm_after(cb, p) == k and p + 4 + k <= size:
                    end += k
            if same_target(ua, ub, fa, fb, pa, pb) or \
                    w == 4 and before_array(ua, ub, fa, fb, pa, pb) or \
                    same_target(addr_a + end + sa, addr_b + end + sb, fa, fb, pa, pb):
                windows += 1
                done = p + w
                break
        else:
            bad.append(i)
    return bad, windows


def read(folder, name):
    with open(os.path.join(folder, name), 'rb') as f:
        return f.read()


def main():
    base, new = sys.argv[1], sys.argv[2]
    fails = []

    a, b = read(base, 'SafeC.BIN.Z'), read(new, 'SafeC.BIN.Z')
    if a != b:
        fails.append('set A: SafeC.BIN.Z differs (%d and %d bytes)' % (len(a), len(b)))

    kernels = [os.path.exists(os.path.join(d, 'SafeK.BIN')) for d in (base, new)]
    if any(kernels):
        if not all(kernels):
            fails.append('set A: only one side has a kernel (run both with FULL=1)')
        else:
            a, b = read(base, 'SafeK.BIN'), read(new, 'SafeK.BIN')
            where = [i for i in range(min(len(a), len(b))) if a[i] != b[i]]
            # The kernel holds its compile time, 8 bytes (SYS_COMPILE_TIME, KStart16.HC).
            if len(a) != len(b) or where and where[-1] - where[0] >= 8:
                fails.append('set A: kernel differs (%d and %d bytes, %d differ, first at %s)'
                             % (len(a), len(b), len(where), where[:8]))
            else:
                print('set A: kernel the same but for %d bytes of compile time at %s'
                      % (len(where), where[:1]))

    pa, files_a = parse(os.path.join(base, 'SafeDump.BIN'))
    pb, files_b = parse(os.path.join(new, 'SafeDump.BIN'))
    if [f.path for f in files_a] != [f.path for f in files_b]:
        raise SystemExit('the two dumps hold different file lists: make a new base')
    funs = code = windows = broken = 0
    for fa, fb in zip(files_a, files_b):
        broken += not (fa.status or '').startswith('0 ')
        if fa.status != fb.status:
            fails.append('%s: errors, warnings, exception %s / %s' % (fa.path, fa.status, fb.status))
        if sorted(fa.vars) != sorted(fb.vars):
            fails.append('%s: variables differ: %s' % (fa.path, sorted(set(fa.vars) ^ set(fb.vars))[:4]))
        for key in sorted(set(fa.funs) | set(fb.funs)):
            a, b = fa.funs.get(key), fb.funs.get(key)
            if a is None or b is None:
                fails.append('%s: %s only in %s' % (fa.path, key[0], 'new' if a is None else 'base'))
                continue
            if a[1] != b[1]:
                fails.append('%s: %s size %d / %d' % (fa.path, key[0], a[1], b[1]))
                continue
            if a[1] <= 0:
                continue
            funs += 1
            code += a[1]
            bad, n = diff_fun(fa, fb, pa, pb, a, b)
            windows += n
            if bad:
                i = bad[0]
                fails.append('%s: %s: %d bytes differ, first at +%d: %s / %s' % (
                    fa.path, key[0], len(bad), i,
                    a[2][max(i - 4, 0):i + 8].hex(), b[2][max(i - 4, 0):i + 8].hex()))
    print('%d files (%d with compile errors), %d functions, %d bytes of code, '
          '%d moved addresses accepted' % (len(files_a), broken, funs, code, windows))
    for line in fails:  # all of them: a list that stops at 40 was taken for the whole once
        print('FAIL', line)
    print('%d failures' % len(fails) if fails else 'no difference')
    return 1 if fails else 0


if __name__ == '__main__':
    sys.exit(main())

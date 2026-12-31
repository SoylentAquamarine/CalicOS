#!/usr/bin/env python3
"""Step 6's test: the translated basics against the original, case by case.

    convtest.py [--ref DIR] [--yardstick DIR] [--base IMAGE] [--asserts] [--seed N] [--count N]

1. translate util, hash, bitvec, random, rowset and utf into build/sq/out;
2. build the yardstick once: the original compiled by clang with the plan's options, as a
   shared library in --yardstick (outside the repository; only to compare results with);
3. make random and edge cases, compute the expected lines with the yardstick;
4. run tools/tests/sqlite/Conv.HC in CalicOS on the same cases and compare.

The repository holds no piece of the original: this script only calls its functions.
"""
import argparse, ctypes as C, hashlib, os, random, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(TOP, 'tools', 'sqlite-translate'))
from cfront import OPTIONS, SHA                                   # noqa: E402


def yardstick(ref, folder, more=()):
    """One build, kept. SQLITE_PRIVATE= and objcopy only make the static functions reachable."""
    src = os.path.join(ref, 'sqlite-amalgamation-3550000', 'sqlite3.c')
    if hashlib.sha256(open(src, 'rb').read()).hexdigest() != SHA:
        sys.exit('convtest: not the pinned sqlite3.c')
    lib = os.path.join(folder, 'libyard.so')
    # static functions the tests call
    static = ('strHash', 'kahanBabuskaNeumaierStep')
    if os.path.exists(lib):
        names = subprocess.run(['nm', '-D', '--defined-only', lib], capture_output=True,
                               text=True, check=True).stdout.split()
        if all(x in names for x in static):
            return lib
    os.makedirs(folder, exist_ok=True)
    obj = os.path.join(folder, 'yard.o')
    subprocess.run(['clang', '-c', '-O0', '-fPIC', '-DSQLITE_PRIVATE=', '-o', obj, src]
                   + ['-D' + o for o in list(OPTIONS) + list(more)] + (['-g'] if more else []),
                   check=True, cwd=folder)
    subprocess.run(['objcopy'] + ['--globalize-symbol=' + x for x in static] + [obj],
                   check=True)
    # With these options the single-file source leaves some functions of left-out features
    # undeclared to the linker (virtual tables, and the OS layer of OS_OTHER). None is called
    # by what is tested: give each the address 0.
    missing = [x.split()[-1] for x in subprocess.run(
        ['nm', '-u', obj], capture_output=True, text=True, check=True).stdout.split('\n')
        if x.split() and x.split()[-1].startswith('sqlite3')]
    print('yardstick: not in the original with these options:', ' '.join(missing))
    subprocess.run(['clang', '-shared', '-o', lib, obj]
                   + ['-Wl,--defsym=%s=0' % x for x in missing], check=True)
    os.remove(obj)
    return lib


class FpDecode(C.Structure):
    _fields_ = [('n', C.c_int), ('iDP', C.c_int), ('z', C.c_void_p), ('zBuf', C.c_char * 21),
                ('sign', C.c_ubyte), ('isSpecial', C.c_ubyte)]


class Yard:
    def __init__(self, lib):
        self.L = L = C.CDLL(lib)
        i, u, l, ul, p, d = C.c_int, C.c_uint, C.c_longlong, C.c_ulonglong, C.c_void_p, C.c_double
        s = C.c_char_p
        P = C.POINTER
        for name, res, args in (
                ('strHash', u, [s]), ('sqlite3AtoF', i, [s, P(d)]),
                ('sqlite3FpDecode', None, [P(FpDecode), d, i, i]),
                ('sqlite3PutVarint', i, [p, ul]), ('sqlite3GetVarint', C.c_ubyte, [p, P(ul)]),
                ('sqlite3GetVarint32', C.c_ubyte, [p, P(u)]), ('sqlite3VarintLen', i, [ul]),
                ('sqlite3Put4byte', None, [p, u]), ('sqlite3Get4byte', u, [p]),
                ('sqlite3Int64ToText', i, [l, p]), ('sqlite3Atoi64', i, [s, P(l), i, C.c_ubyte]),
                ('sqlite3GetInt32', i, [s, P(i)]), ('sqlite3DecOrHexToI64', i, [s, P(l)]),
                ('sqlite3GetUInt32', i, [s, P(u)]), ('sqlite3Atoi', i, [s]),
                ('sqlite3_stricmp', i, [s, s]), ('sqlite3_strnicmp', i, [s, s, i]),
                ('sqlite3StrIHash', C.c_ubyte, [s]), ('sqlite3Utf8CharLen', i, [p, i]),
                ('sqlite3Utf8Read', u, [P(p)]), ('sqlite3Utf8ReadLimited', i, [p, i, P(u)]),
                ('sqlite3AppendOneUtf8Character', i, [p, u]),
                ('sqlite3LogEst', C.c_short, [ul]), ('sqlite3LogEstToInt', ul, [C.c_short]),
                ('sqlite3LogEstAdd', C.c_short, [C.c_short, C.c_short]),
                ('sqlite3LogEstFromDouble', C.c_short, [d]),
                ('sqlite3AddInt64', i, [P(l), l]), ('sqlite3SubInt64', i, [P(l), l]),
                ('sqlite3MulInt64', i, [P(l), l]), ('sqlite3AbsInt32', i, [i]),
                ('sqlite3_randomness', None, [i, p]),
                ('sqlite3BitvecBuiltinTest', i, [i, P(i)]), ('sqlite3BitvecCreate', p, [u]),
                ('sqlite3BitvecSet', i, [p, u]), ('sqlite3BitvecClear', None, [p, u, p]),
                ('sqlite3BitvecTest', i, [p, u]), ('sqlite3BitvecSize', u, [p]),
                ('sqlite3BitvecDestroy', None, [p]), ('sqlite3RowSetInit', p, [p]),
                ('sqlite3RowSetInsert', None, [p, l]), ('sqlite3RowSetNext', i, [p, P(l)]),
                ('sqlite3RowSetTest', i, [p, i, l]), ('sqlite3RowSetClear', None, [p]),
                ('sqlite3RowSetDelete', None, [p]), ('sqlite3HashInit', None, [p]),
                ('sqlite3HashInsert', p, [p, p, p]), ('sqlite3HashFind', p, [p, p]),
                ('sqlite3HashClear', None, [p]), ('sqlite3MallocInit', i, [])):
            f = getattr(L, name)
            f.restype, f.argtypes = res, args
        L.sqlite3MallocInit()

    def varint32(self, b, v):
        """As the original's macro: the function is only for numbers of two bytes and more."""
        if b.raw[0] < 0x80:
            v.value = b.raw[0]
            return 1
        return self.L.sqlite3GetVarint32(b, C.byref(v))

    def run(self, op, a):
        L = self.L
        hx = lambda v: '%X' % (v & (1 << 64) - 1)
        if op == 'H':
            return '%X' % L.strHash(a[0])
        if op == 'A':
            r = C.c_double(struct.unpack('<d', struct.pack('<Q', 0x1234))[0])
            rc = L.sqlite3AtoF(a[0], C.byref(r))
            return '%d %s' % (rc, hx(struct.unpack('<Q', struct.pack('<d', r.value))[0]))
        if op == 'F':
            s = FpDecode()
            L.sqlite3FpDecode(C.byref(s), struct.unpack('<d', struct.pack('<Q', a[0]))[0],
                              a[1], a[2])
            out = '%d %d ' % (s.sign, s.isSpecial)
            if not s.isSpecial:
                out += '%d %d %s' % (s.n, s.iDP, C.string_at(s.z, s.n).hex().upper())
            return out
        if op == 'V':
            b = C.create_string_buffer(64)
            n = L.sqlite3PutVarint(b, a[0])
            got, small = C.c_ulonglong(), C.c_uint()
            out = '%d %s' % (n, b.raw[:n].hex().upper())
            m = L.sqlite3GetVarint(b, C.byref(got))
            out += ' %d %s' % (m, hx(got.value))
            m = self.varint32(b, small)
            out += ' %d %X %d' % (m, small.value, L.sqlite3VarintLen(a[0]))
            L.sqlite3Put4byte(b, a[0] & 0xFFFFFFFF)
            return out + ' %X' % L.sqlite3Get4byte(b)
        if op == 'G':
            b = C.create_string_buffer(a[0], 64)
            got, small = C.c_ulonglong(), C.c_uint()
            m = L.sqlite3GetVarint(b, C.byref(got))
            out = '%d %s' % (m, hx(got.value))
            m = self.varint32(b, small)
            return out + ' %d %X %X' % (m, small.value, L.sqlite3Get4byte(b))
        if op == 'I':
            b = C.create_string_buffer(32)
            v = a[0] - (1 << 64) if a[0] >> 63 else a[0]
            n = L.sqlite3Int64ToText(v, b)
            y = C.c_longlong(0x55)
            rc = L.sqlite3Atoi64(b.value, C.byref(y), n, 1)
            return '%d %s %d %s' % (n, b.value.decode(), rc, hx(y.value))
        if op == 'N':
            s = a[0]
            y = C.c_longlong(0x55)
            out = '%d %s' % (L.sqlite3Atoi64(s, C.byref(y), len(s), 1), hx(y.value))
            i32 = C.c_int(0x55)
            rc = L.sqlite3GetInt32(s, C.byref(i32))
            out += ' %d %d' % (rc, i32.value)
            y = C.c_longlong(0x55)
            rc = L.sqlite3DecOrHexToI64(s, C.byref(y))
            out += ' %d %s' % (rc, hx(y.value))
            u32 = C.c_uint(0x55)
            rc = L.sqlite3GetUInt32(s, C.byref(u32))
            return out + ' %d %X %d' % (rc, u32.value, L.sqlite3Atoi(s))
        if op == 'S':
            return '%d %d %d' % (L.sqlite3_stricmp(a[0], a[1]),
                                 L.sqlite3_strnicmp(a[0], a[1], a[2]), L.sqlite3StrIHash(a[0]))
        if op == 'U':
            b = C.create_string_buffer(a[0], len(a[0]) + 8)
            x = a[1]
            out = '%d %d' % (L.sqlite3Utf8CharLen(b, -1), L.sqlite3Utf8CharLen(b, x))
            z = C.c_void_p(C.addressof(b))
            while C.string_at(z.value, 1) != b'\0':
                out += ' %X' % L.sqlite3Utf8Read(C.byref(z))
            if a[0]:
                v = C.c_uint()
                rc = L.sqlite3Utf8ReadLimited(b, len(a[0]), C.byref(v))
                out += ' %d %X' % (rc, v.value)
            return out
        if op == 'O':
            b = C.create_string_buffer(8)
            n = L.sqlite3AppendOneUtf8Character(b, a[0])
            return '%d %s' % (n, b.raw[:n].hex().upper())
        if op == 'L':
            r = struct.unpack('<d', struct.pack('<Q', a[3]))[0]
            x, y = [v - 65536 if v >= 32768 else v for v in a[1:3]]
            e = L.sqlite3LogEst(a[0])
            return '%d %X %d %d' % (e, L.sqlite3LogEstToInt(e), L.sqlite3LogEstAdd(x, y),
                                    L.sqlite3LogEstFromDouble(r))
        if op == 'M':
            x, y = [v - (1 << 64) if v >> 63 else v for v in a]
            out = []
            for f in (L.sqlite3AddInt64, L.sqlite3SubInt64, L.sqlite3MulInt64):
                v = C.c_longlong(x)
                rc = f(C.byref(v), y)
                out.append('%d %s' % (rc, hx(v.value)))
            x32 = C.c_int(a[0] & 0xFFFFFFFF).value
            return ' '.join(out) + ' %d' % L.sqlite3AbsInt32(x32)
        if op == 'R':
            b = C.create_string_buffer(a[0] + 1)
            L.sqlite3_randomness(a[0], b)
            return b.raw[:a[0]].hex().upper()
        if op == 'B':
            prog = (C.c_int * 64)(*a[1:])
            return '%d' % L.sqlite3BitvecBuiltinTest(C.c_int(a[0] & 0xFFFFFFFF).value, prog)
        if op in 'TW':
            mul, add, m64 = 6364136223846793005, 1442695040888963407, (1 << 64) - 1
            signed = lambda v: v - (1 << 64) if v >> 63 else v
        if op == 'T':
            size, ops, seed = a
            bv = L.sqlite3BitvecCreate(size)
            buf = C.create_string_buffer(1024)
            m, out, v = 0, '', seed
            for _ in range(ops):
                v = (v * mul + add) & m64
                sv = signed(v)
                n = ((sv >> 33) & 0x7FFFFFFF) % size + 1
                if (sv >> 20) & 7:
                    if L.sqlite3BitvecSet(bv, n):
                        out += 'set failed '
                else:
                    L.sqlite3BitvecClear(bv, n, buf)
                m = (m * 31 + L.sqlite3BitvecTest(bv, ((sv >> 40) & 0xFFFFF) % size + 1)) & m64
            for i in range(1, size + 1):
                m = (m * 31 + L.sqlite3BitvecTest(bv, i)) & m64
            out += '%d %X' % (L.sqlite3BitvecSize(bv), m)
            L.sqlite3BitvecDestroy(bv)
            return out
        if op == 'W':
            rows, seed, rng = a
            db = C.create_string_buffer(4096)
            rs = L.sqlite3RowSetInit(db)
            v = seed
            for _ in range(rows):
                v = (v * mul + add) & m64
                L.sqlite3RowSetInsert(rs, ((signed(v) >> 33) & 0x7FFFFFFF) % rng - rng // 2)
            n = m = 0
            got = C.c_longlong()
            while L.sqlite3RowSetNext(rs, C.byref(got)):
                m = (m * 31 + got.value) & m64
                n += 1
            out = '%d %X' % (n, m)
            L.sqlite3RowSetClear(rs)
            for i in range(rows):
                rc = L.sqlite3RowSetTest(rs, i // 50, i * 7 % rng)
                m = (m * 3 + rc) & m64
                L.sqlite3RowSetInsert(rs, i * 13 % rng)
            out += ' %X' % m
            L.sqlite3RowSetDelete(rs)
            return out
        if op == 'K':
            names = [C.create_string_buffer(x, 64) for x in a]
            h = C.create_string_buffer(64)
            L.sqlite3HashInit(h)
            out = []
            val = lambda x: str(x or 0)
            for i, z in enumerate(names):
                out.append(val(L.sqlite3HashInsert(h, z, i + 1)))
            for i, z in enumerate(names):
                out.append(val(L.sqlite3HashFind(h, z)))
                if i % 3 == 0:
                    out.append(val(L.sqlite3HashInsert(h, z, None)))
            out += [val(L.sqlite3HashFind(h, z)) for z in names]
            out.append(str(struct.unpack_from('<II', h.raw)[1]))
            L.sqlite3HashClear(h)
            return ' '.join(out)
        raise ValueError(op)


def line_of(op, a):
    def enc(x):
        if isinstance(x, bytes):
            return x.hex() or '-'
        return '%X' % (x & (1 << 64) - 1)
    if op == 'K':
        a = [len(a)] + a
    return op + ' ' + ' '.join(enc(x) for x in a)


def cases(seed, count):
    """(letter, arguments). count: how many random ones of each of the number conversions."""
    R = random.Random(seed)
    out = []
    add = lambda op, *a: out.append((op, list(a)))
    M64 = (1 << 64) - 1
    edges = [0, 1, 2, 9, 10, 127, 128, 255, 256, 16383, 16384, 0x7FFF, 0x8000, 0xFFFF,
             (1 << 21) - 1, 1 << 21, (1 << 28) - 1, 1 << 28, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF,
             1 << 32, (1 << 35) - 1, 1 << 49, (1 << 56) - 1, 1 << 56, 10 ** 18, 10 ** 19,
             (1 << 63) - 1, 1 << 63, (1 << 63) + 1, M64 - 1, M64]
    anyu = lambda: R.choice((R.getrandbits(R.randint(1, 64)), R.getrandbits(64), R.choice(edges)))

    def text(alphabet, n):
        return bytes(R.choice(alphabet) for _ in range(n))

    def rnd_double():
        k = R.randrange(4)
        if k == 0:
            return R.getrandbits(64)
        if k == 1:
            v = R.uniform(-1e6, 1e6)
        elif k == 2:
            v = R.randint(-10 ** 17, 10 ** 17) / 10 ** R.randint(0, 20)
        else:
            v = R.random() * 10.0 ** R.randint(-320, 308)
        return struct.unpack('<Q', struct.pack('<d', v))[0]

    fixed = ['', ' ', '0', '-0', '+0', '0.0', '.5', '5.', '.', '-', '+', 'e5', '1e', '1e+', '1e-',
             '1.5e308', '1.8e308', '-1.8e308', '4.9e-324', '2.4e-324', '2.2250738585072014e-308',
             '9223372036854775807', '9223372036854775808', '-9223372036854775808',
             '18446744073709551615', '18446744073709551616', '3500000000000000.2500001',
             '122.1', '30.6001', '365.25', '1.0e10', '4.6427e+14', 'Inf', '-inf', '+Infinity',
             'NaN', '  12  ', '12abc', 'abc', '1.2.3', '0x10', '1_000', '00000000000000000001',
             '0.1', '0.2', '1e309', '1e-400', '1e400000', '-1e-400000', '100000000000000000000',
             '1.7976931348623157e308', '7.2057594037927933e16', '\t\n 3.14 \r ']
    for s in fixed:
        add('A', s.encode())
        add('N', s.encode())
        add('H', s.encode())
    for b in (0, 1 << 63, 0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000, 1,
              0x000FFFFFFFFFFFFF, 0x0010000000000000, 0x7FEFFFFFFFFFFFFF, 0x3FF0000000000000,
              0x4340000000000000, 0x43E0000000000000, 0x3FB999999999999A):
        for ir_, mx in ((17, 16), (15, 16), (-2, 26), (6, 26), (1, 26)):
            add('F', b, ir_, mx)
    for v in edges:
        add('V', v)
        add('I', v)
        add('N', str(v).encode())
        add('N', str(-v).encode())
        add('N', b'0x%X' % v)
    for _ in range(count):
        # random numbers each way
        d = struct.unpack('<d', struct.pack('<Q', rnd_double()))[0]
        fmt = R.choice(('%.17g', '%.15g', '%.20e', '%r', '%.6f', '%.30g'))
        add('A', ((fmt % d)[:200]).encode())
        add('F', rnd_double(), R.choice((-1, -2, -5, 1, 6, 15, 16, 17)), R.choice((16, 26)))
        add('I', anyu())
        add('V', anyu())
        add('A', text(b'0123456789' * 4 + b'+-.eE _', R.randint(1, 30)))
    for _ in range(count // 5):
        add('N', text(b'0123456789' * 3 + b'+- x.abcdef\t', R.randint(1, 24)))
        add('G', text(bytes(range(256)), 10))
        add('G', text(b'\x80\x81\xff\x00\x7f', 10))
        add('H', text(bytes(range(1, 256)), R.randint(0, 40)))
        add('S', text(b'aAbBzZ_1 \xc4\xe4', R.randint(0, 6)), text(b'aAbBzZ_1 \xc4\xe4',
                                                              R.randint(0, 6)), R.randint(0, 8))
        u = text(bytes(range(1, 256)) + b'\x80\xbf\xc3\xe2\xf0' * 20 + b'abc' * 20,
                 R.randint(0, 30))
        add('U', u, R.randint(0, len(u)))
        add('O', R.choice((R.randrange(0x110000), R.getrandbits(32), R.randrange(0x900))))
        add('L', anyu(), R.randint(-200, 2000), R.randint(-200, 2000),
            struct.unpack('<Q', struct.pack('<d', abs(R.uniform(0, 1e12))))[0])
        add('M', anyu(), anyu())
    for n in (1, 3, 63, 64, 65, 200, 1000):
        add('R', n)
    # the original's program for its own bit vector test: op, count, start, step ... 0
    for prog in ((5, 1, 1, 1, 0), (1, 400, 1, 1, 0), (1, 4000, 1, 1, 0), (1, 5000, 1, 7, 2, 4000,
                 1, 7, 0), (3, 2000, 0), (4, 100, 0), (1, 60, 2147483647, 17, 2, 60, 5, 3, 0)):
        for size in (400, 4000, 40000, 400000):
            add('B', size, *prog)
    for size, ops in ((1, 20), (100, 500), (3968, 3000), (4100, 3000), (40000, 4000),
                      (300000, 3000)):
        add('T', size, ops, R.getrandbits(60))
    for rows, rng in ((0, 10), (1, 10), (10, 5), (500, 1000), (3000, 100000), (4000, 300)):
        add('W', rows, R.getrandbits(60), rng)
    for n in (1, 5, 12, 40, 64):
        add('K', *[text(b'abcXYZ_09', R.randint(1, 5)) for _ in range(n)])
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', default=os.path.expanduser('~/sqlite-work/sqlite-ref'))
    ap.add_argument('--yardstick', default=os.path.expanduser('~/sqlite-work/yardstick'))
    ap.add_argument('--base', default=os.path.join(TOP, 'build', 'sq', 'base.raw'))
    ap.add_argument('--asserts', action='store_true')
    ap.add_argument('--seed', type=int, default=1)
    ap.add_argument('--count', type=int, default=5000)
    a = ap.parse_args()
    work = os.path.join(TOP, 'build', 'sq')
    out = os.path.join(work, 'out')
    os.makedirs(os.path.join(work, 'conv'), exist_ok=True)
    subprocess.run(['rm', '-rf', out], check=True)
    subprocess.run([sys.executable, os.path.join(TOP, 'tools', 'sqlite-translate',
                                                 'translate.py'), '--ref', a.ref, '--out', out,
                    '--files', 'util,hash,bitvec,random,rowset,utf',
                    '--have', os.path.join(HERE, 'ConvMem.HC')]
                   + (['--asserts'] if a.asserts else []), check=True)
    yard = Yard(yardstick(a.ref, a.yardstick))
    todo = cases(a.seed, a.count)
    want = [yard.run(op, list(args)) for op, args in todo]
    lines = [line_of(op, args) for op, args in todo]
    conv = os.path.join(work, 'conv')
    with open(conv + '/Cases.TXT', 'w') as f:
        f.write('\n'.join(lines) + '\n')
    # a copy of the base with the folder for the translation
    base = conv + '/base.raw'
    subprocess.run(['cp', '--sparse=always', a.base, base], check=True)
    env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
    subprocess.run(['mmd', '-i', base + '@@%d' % (63 * 512), '::/Temp/Sq'], check=True, env=env)
    cmd = [os.path.join(HERE, 'vm.sh'), 'run', 'conv', base, os.path.join(HERE, 'Conv.HC')]
    for f in sorted(os.listdir(out)):
        cmd += ['-in', os.path.join(out, f), '/Temp/Sq/' + f]
    cmd += ['-in', os.path.join(HERE, 'ConvMem.HC'), '/Temp/ConvMem.HC',
            '-in', conv + '/Cases.TXT', '/Temp/Cases.TXT',
            '-out', '/Temp/Test.TXT', conv + '/Got.TXT', '-t', '240']
    vm = subprocess.run(cmd)
    os.remove(base)
    if not os.path.exists(conv + '/Got.TXT'):
        sys.exit('convtest: no results; see build/sq/conv.job')
    got = open(conv + '/Got.TXT', 'rb').read().decode('latin-1').split('\n')[:-1]
    kinds, bad = {}, []
    for i, (op, args) in enumerate(todo):
        kinds.setdefault(op, [0, 0])[0] += 1
        g = got[i] if i < len(got) else '(missing)'
        if g != want[i]:
            kinds[op][1] += 1
            bad.append((lines[i], want[i], g))
    print('cases/differences:', ' '.join('%s %d/%d' % (k, v[0], v[1])
                                          for k, v in sorted(kinds.items())))
    for line, w, g in bad[:12]:
        print('  case %s\n    want %s\n    got  %s' % (line[:150], w[:150], g[:150]))
    print('convtest: %d cases, %d differences%s'
          % (len(todo), len(bad), '' if vm.returncode == 0 else ', and the VM run failed'))
    sys.exit(1 if bad or vm.returncode else 0)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Step 9's test, milestone C "Basics": the whole translation in CalicOS against the original.

    basics.py [--ref DIR] [--yardstick DIR] [--base IMAGE] [--asserts] [--seed N] [--mutate NAME]

Number text to F64 and back, the original's printf formats by every public route, malloc.c and
mem1.c, sqlite3Dequote and friends, and the x87 control word. The same cases go to Basics.HC
in CalicOS and to the yardstick (the original compiled by clang, see convtest.py); the lines
must be equal byte for byte.

--mutate puts one deliberate mistake into a copy of the translation. The test must then FAIL;
"--mutate list" names them. The repository holds no piece of the original.
"""
import argparse, ctypes as C, decimal, os, random, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, HERE)
import convtest                                                    # noqa: E402

M64 = (1 << 64) - 1
ROUTES = ('snprintf', 'mprintf', 'vsnprintf', 'vmprintf', 'str_appendf', 'str_vappendf')
CAP = 0x10000


def bits(d):
    return struct.unpack('<Q', struct.pack('<d', d))[0]


def dbl(b):
    return struct.unpack('<d', struct.pack('<Q', b & M64))[0]


def signed(v, n=64):
    v &= (1 << n) - 1
    return v - (1 << n) if v >> (n - 1) else v


def hx(v):
    return '%X' % (v & M64)


def enc(s):
    if s is None:
        return '~'
    return s.hex().upper() if s else '-'


# ---------------------------------------------------------------- the host side

class Yard:
    def __init__(self, lib):
        self.L = L = C.CDLL(lib)
        i, p, s, ll, ull = C.c_int, C.c_void_p, C.c_char_p, C.c_longlong, C.c_ulonglong
        d, P = C.c_double, C.POINTER
        # variadic functions get no argtypes: each argument's type is given with its value
        for name, res, args in (
                ('sqlite3_snprintf', p, None), ('sqlite3_mprintf', p, None),
                ('sqlite3_str_appendf', None, None), ('sqlite3_config', i, None),
                ('sqlite3_free', None, [p]), ('sqlite3_str_new', p, [p]),
                ('sqlite3_str_append', None, [p, s, i]),
                ('sqlite3_str_appendchar', None, [p, i, C.c_char]),
                ('sqlite3_str_appendall', None, [p, s]), ('sqlite3_str_errcode', i, [p]),
                ('sqlite3_str_length', i, [p]), ('sqlite3_str_value', p, [p]),
                ('sqlite3_str_reset', None, [p]), ('sqlite3_str_finish', p, [p]),
                ('sqlite3_malloc', p, [i]), ('sqlite3_malloc64', p, [ull]),
                ('sqlite3_realloc', p, [p, i]), ('sqlite3_realloc64', p, [p, ull]),
                ('sqlite3_msize', ull, [p]), ('sqlite3_memory_used', ll, []),
                ('sqlite3_memory_highwater', ll, [i]),
                ('sqlite3_soft_heap_limit64', ll, [ll]), ('sqlite3_hard_heap_limit64', ll, [ll]),
                ('sqlite3_status64', i, [i, P(ll), P(ll), i]), ('sqlite3HeapNearlyFull', i, []),
                ('sqlite3MallocInit', i, []), ('sqlite3AtoF', i, [s, P(d)]),
                ('sqlite3Atoi64', i, [s, P(ll), i, C.c_ubyte]), ('sqlite3Strlen30', i, [p]),
                ('sqlite3Dequote', None, [p]), ('sqlite3RealToI64', ll, [d]),
                ('sqlite3RealSameAsInt', i, [d, ll]),
                ('kahanBabuskaNeumaierStep', None, [p, d])):
            f = getattr(L, name)
            f.restype = res
            if args is not None:
                f.argtypes = args
        L.sqlite3_config(C.c_int(9), C.c_int(1))        # SQLITE_CONFIG_MEMSTATUS
        if L.sqlite3MallocInit():
            sys.exit('basics: the yardstick has no allocator')
        self.buf = C.create_string_buffer(CAP + 64)
        self.slot, self.size = [None] * 16, [0] * 16

    def text(self, p):
        return C.string_at(p) if p else None

    # ------------------------------------------------------------ printf
    def printf(self, route, size, fmt, args):
        L = self.L
        counts, cargs, raw = [], [], []
        for t, v in args:
            if t == 's':
                cargs.append(C.c_char_p(v))
            elif t == 'z':
                q = None
                if v is not None:
                    q = L.sqlite3_mprintf(C.c_char_p(b'%s'), C.c_char_p(v))
                cargs.append(C.c_void_p(q))
            elif t == 'n':
                c = C.c_int(0x55)
                counts.append(c)
                cargs.append(C.byref(c))
            else:                       # (kind, value): the C type the conversion reads
                cargs.append(v)
        if route in (0, 2):
            C.memset(self.buf, ord('#'), CAP)
            r = L.sqlite3_snprintf(C.c_int(size), self.buf, C.c_char_p(fmt), *cargs)
            last = min(size + 16, CAP)
            out = self.buf.raw[:max(last, 0)].rstrip(b'#')
            line = '%d %s' % (r == C.addressof(self.buf), out.hex().upper())
        elif route in (1, 3):
            r = L.sqlite3_mprintf(C.c_char_p(fmt), *cargs)
            line = enc(self.text(r))
            L.sqlite3_free(r)
        else:
            s = C.c_void_p(L.sqlite3_str_new(None))
            L.sqlite3_str_appendf(s, C.c_char_p(fmt), *cargs)
            L.sqlite3_str_append(s, b'<>xx', 2)
            L.sqlite3_str_appendchar(s, 3, b'.')
            L.sqlite3_str_appendall(s, b'end')
            line = '%d %d %s' % (L.sqlite3_str_errcode(s), L.sqlite3_str_length(s),
                                 enc(self.text(L.sqlite3_str_value(s))))
            if size & 1:
                L.sqlite3_str_reset(s)
                L.sqlite3_str_appendall(s, b'again')
            r = L.sqlite3_str_finish(s)
            line += ' ' + enc(self.text(r))
            L.sqlite3_free(r)
        return line + ''.join(' n=%d' % c.value for c in counts)

    def fmt(self, fmt, *args, size=CAP):
        self.L.sqlite3_snprintf(C.c_int(size), self.buf, C.c_char_p(fmt), *args)
        return self.buf.value

    # ------------------------------------------------------------ numbers
    def nine(self, x):
        f = b'%!.17g|%!.15g|%.17g|%.15g|%g|%.20e|%f|%!.26g|%!0.20f'
        return self.fmt(f, *[C.c_double(x)] * 9).decode('latin-1')

    def atof(self, s):
        r = C.c_double(0.0)
        rc = self.L.sqlite3AtoF(s, C.byref(r))
        return rc, r.value

    def number(self, op, a):
        L = self.L
        if op == 'A':
            rc, x = self.atof(a[0])
            return '%d %X %s' % (rc, bits(x), self.nine(x))
        if op == 'B':
            x = dbl(a[0])
            line = self.nine(x)
            rc, back = self.atof(self.fmt(b'%!.17g', C.c_double(x)))
            return '%s %d %X' % (line, rc, bits(back))
        if op == 'I':
            v = a[0] & M64
            u, s = C.c_ulonglong(v), C.c_longlong(signed(v))
            line = self.fmt(b'%lld|%llu|%llx|%llX|%llo|%,lld|%d|%u|%ld|%+lld', s, u, u, u, u, s,
                            C.c_int(signed(v, 32)), C.c_uint(v & 0xFFFFFFFF), s, s).decode()
            t = self.fmt(b'%lld', s, size=64)
            y = C.c_longlong(0x55)
            rc = L.sqlite3Atoi64(t, C.byref(y), len(t), 1)
            line += ' %d %d %s' % (len(t), rc, hx(y.value))
            rc, x = self.atof(t)
            return line + ' %d %X' % (rc, bits(x))
        if op == 'U':
            b = C.create_string_buffer(a[0], len(a[0]) + 4)
            n = L.sqlite3Strlen30(b)
            L.sqlite3Dequote(b)
            return '%d %s' % (n, enc(b.value))
        if op == 'J':
            x = dbl(a[0])
            return '%s %d' % (hx(L.sqlite3RealToI64(x)), L.sqlite3RealSameAsInt(x, signed(a[1])))
        raise ValueError(op)

    def sum53(self, values):
        ctx = C.create_string_buffer(64)
        for v in values:
            self.L.kahanBabuskaNeumaierStep(ctx, dbl(v))
        return '%X %X' % struct.unpack_from('<QQ', ctx.raw)

    # ------------------------------------------------------------ memory
    def fill(self, slot, a, b):
        if b > a:
            C.memmove(self.slot[slot] + a, bytes((slot * 37 + i * 11) & 255 for i in range(a, b)),
                      b - a)

    def check(self, slot, n):
        want = bytes((slot * 37 + i * 11) & 255 for i in range(n))
        return int(n == 0 or C.string_at(self.slot[slot], n) == want)

    def memory(self, op, slot, n):
        L = self.L
        n &= M64
        had, extra, keep, head = self.size[slot], 0, 1, ''
        if op in 'mM':
            L.sqlite3_free(self.slot[slot])
            self.size[slot] = 0
            q = L.sqlite3_malloc(signed(n, 32)) if op == 'm' else L.sqlite3_malloc64(n)
            self.slot[slot] = q
            if q:
                self.size[slot] = n
                self.fill(slot, 0, n)
            extra = int(bool(q))
        elif op in 'rR':
            if op == 'r':
                n = signed(n, 32)
                q = L.sqlite3_realloc(self.slot[slot], n)
                n = max(n, 0)
            else:
                q = L.sqlite3_realloc64(self.slot[slot], n)
            extra = int(bool(q))
            if q:
                self.slot[slot], self.size[slot] = q, n
                had = min(had, n)
                keep = self.check(slot, had)
                self.fill(slot, had, n)
            elif not n:
                self.slot[slot], self.size[slot] = None, 0
            else:
                keep = self.check(slot, had)
        elif op == 'F':
            L.sqlite3_free(self.slot[slot])
            self.slot[slot], self.size[slot] = None, 0
        elif op == 'S':
            keep = self.check(slot, self.size[slot])
        elif op == 'L':
            extra = L.sqlite3_soft_heap_limit64(signed(n))
        elif op == 'D':
            extra = L.sqlite3_hard_heap_limit64(signed(n))
        elif op == 'H':
            extra = L.sqlite3_memory_highwater(n)
        elif op == 'T':
            cur, high = C.c_longlong(), C.c_longlong()
            extra = L.sqlite3_status64(slot, C.byref(cur), C.byref(high), n)
            head = '%d %d ' % (cur.value, high.value)
            slot = 0
        return head + '%d %d %d %d %d' % (extra, L.sqlite3_msize(self.slot[slot]),
                                          L.sqlite3_memory_used(), L.sqlite3HeapNearlyFull(), keep)

    # ------------------------------------------------------------ the calls of CbDirect
    def direct(self):
        i, u, d, s, ll = C.c_int, C.c_uint, C.c_double, C.c_char_p, C.c_longlong
        name, big = s(b"tab's"), ll(-(1 << 63))
        lines = [
            self.fmt(b'%d %d %u %c %c %s %q %Q', i(-5), i(0x7FFFFFFF), u(0xFFFFFFFF), u(65),
                     u(ord('z')), name, name, name),
            self.fmt(b' %d %d %d %d %u %g %s %w', i(200), i(-100), i(65535), i(-2000000000),
                     u(4000000000), d(1.0e300), s(b'x"y'), s(b'x"y')),
            self.fmt(b' %f %.3f %g %!.15g %f %d %lld %g %s', d(2.5), d(-0.1), d(0.5), d(2.5 + -0.1),
                     d(1.5), i(7), big, d(-2.5), s(None)),
            self.fmt(b' %d|%x|%s|%d|%.3f|%Q|%d|%g|%c|%lld|%g', i(42), u(255), s(b'hi'), i(-1),
                     d(2.5), name, i(43), d(-0.1), u(33), big, d(3.25)),
            self.fmt(b'%d|%d', i(42), i(43), size=100),
        ]
        return ''.join(enc(x) for x in lines)


# ---------------------------------------------------------------- the cases

def number_cases(R, add):
    D = decimal.Decimal
    decimal.getcontext().prec = 1500

    def any_double():
        k = R.randrange(8)
        if k == 0:
            return R.getrandbits(64)
        if k == 1:
            return bits(R.uniform(-1e6, 1e6))
        if k == 2:
            return bits(R.randint(-10 ** 17, 10 ** 17) / 10 ** R.randint(0, 20))
        if k == 3:                                      # denormal and tiny
            return R.getrandbits(R.randint(1, 54)) | R.getrandbits(1) << 63
        if k == 4:                                      # huge
            return (0x7FEFFFFFFFFFFFFF - R.getrandbits(R.randint(1, 60))) | R.getrandbits(1) << 63
        if k == 5:                                      # next to a power of two
            return (R.randint(1, 2046) << 52) + R.randint(-3, 3)
        if k == 6:                                      # next to a power of ten
            return bits(float('1e%d' % R.randint(-323, 308))) + R.randint(-2, 2)
        return bits(R.random() * 10.0 ** R.randint(-320, 308))

    def finite():
        while True:
            b = any_double() & M64
            if (b >> 52) & 0x7FF != 0x7FF:
                return b

    n = {}
    def text(kind, s):
        n[kind] = n.get(kind, 0) + 1
        add('A', s.encode())

    for s in ['', ' ', '0', '-0', '0.0', '-0.0', '.5', '5.', '.', '-', '1e', '1e+', 'e5', 'Inf',
              '-Inf', 'NaN', '  12  ', '12abc', '0x10', '1.5e308', '1.7976931348623157e308',
              '1.7976931348623159e308', '1.8e308', '-1e309', '4.9e-324', '4.9406564584124654e-324',
              '2.4703282292062327e-324', '2.4703282292062328e-324', '2.2250738585072011e-308',
              '2.2250738585072014e-308', '1e400000', '-1e-400000', '1e-400', '9007199254740993',
              '7.2057594037927933e16', '3500000000000000.2500001', '1e23', '8.98846567431158e307',
              '0.000000000000000000000000000000000000000000000000000001', '1' + '0' * 400,
              '0.' + '0' * 400 + '1', '122.1', '30.6001', '365.25', '1.0e10', '4.6427e+14']:
        text('fixed', s)
    for base in (1 << 63, 1 << 64, 1 << 53, 1 << 31, 1 << 32, 10 ** 18, 10 ** 19):
        for off in range(-3, 4):
            for sign in ('', '-'):
                text('limits', sign + str(base + off))
                text('limits', sign + str(base + off) + R.choice(('.0', '.5', 'e0', 'e1', 'e-1')))
    for _ in range(1200):                               # exactly halfway, and just beside
        b = finite() & ~(1 << 63)
        if b == 0x7FEFFFFFFFFFFFFF:
            continue
        mid = (D(dbl(b)) + D(dbl(b + 1))) / 2
        sign = R.choice(('', '-'))
        digits, exp = '{:e}'.format(mid).split('e')
        digits = digits.rstrip('0') if '.' in digits else digits
        if len(digits) > 800:
            continue
        text('halfway', sign + digits + 'e' + exp)
        k = R.randrange(3)
        if k == 0:
            text('beside', sign + digits + ('' if '.' in digits else '.') + '0' * R.randint(0, 5)
                 + '1e' + exp)
        elif k == 1:
            text('beside', sign + '{:.{}e}'.format(mid, R.randint(15, 25)))
    for _ in range(1500):                               # random decimal text
        digits = ''.join(R.choice('0123456789') for _ in range(R.randint(1, R.choice((8, 17, 19,
                                                                                    25, 45)))))
        at = R.randint(0, len(digits))
        s = R.choice(('', '-', '+')) + digits[:at] + R.choice(('.', '', '.')) + digits[at:]
        if R.random() < 0.6:
            s += R.choice('eE') + R.choice(('', '-', '+')) + str(R.randint(0, R.choice((5, 40, 345))))
        text('random', s)
    for _ in range(1200):                               # a double written in 1 to 30 digits
        x = dbl(finite())
        text('digits', '%.*e' % (R.randint(0, 29), x))
    for _ in range(2500):
        n['bits'] = n.get('bits', 0) + 1
        add('B', any_double() & M64)
    for b in (0, 1 << 63, 0x7FF0000000000000, 0xFFF0000000000000, 0x7FF8000000000000,
              0xFFF8000000000001, 0x7FF0000000000001, 1, 0x000FFFFFFFFFFFFF, 0x0010000000000000,
              0x7FEFFFFFFFFFFFFF, 0x3FF0000000000000, 0x4340000000000000, 0x43E0000000000000,
              0xC3E0000000000000, 0x3FB999999999999A):
        n['bits'] = n.get('bits', 0) + 1
        add('B', b)
        add('J', b, 0)
        add('J', b, 1 << 63)
    for v in [0, 1, M64, 1 << 63, (1 << 63) - 1, (1 << 63) + 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF,
              1 << 32, 999, 1000, 1000000, 10 ** 18] + [R.getrandbits(R.randint(1, 64))
                                                        for _ in range(300)]:
        add('I', v)
    for _ in range(300):
        x = R.choice((any_double() & M64, bits(float(R.randint(-10 ** 19, 10 ** 19)))))
        d = dbl(x)
        near = int(d) if d == d and abs(d) < 2.0 ** 63 else 0
        add('J', x, R.choice((near, near + 1, 0, R.getrandbits(64))))
    for _ in range(300):
        # sqlite3Dequote needs a quoted text to be closed: it looks for nothing else
        q = R.choice((b'"', b"'", b'`', b'[', b''))
        close = b']' if q == b'[' else q
        body = b''.join(R.choice((b'a', b'b', b'"', b"'", b'`', b']', b'[', b' '))
                        for _ in range(R.randint(0, 12)))
        if q:
            body = body.replace(close, close * 2) + close + R.choice((b'', b' rest'))
        else:
            body = b'x' + body
        add('U', q + body)
    return n


WORDS = (b'', b'a', b'abc', b"it's", b'say "hi"', b"''", b'back\\slash', b'100%', b'tab\there',
         b'line\nfeed', b'\x01\x02', b'h\xc3\xa9t\xc3\xa9', b'\xe2\x82\xac100',
         b'\xf0\x9f\x99\x82 smile', b'x' * 71, b'y' * 200, b'bad \xc3', b'\x80\xbf', None)


def printf_case(R, route=None, only=None):
    """One random format with its arguments: (route, size, fmt, [(letter, value)...])."""
    route = R.randrange(6) if route is None else route
    fmt, args = b'', []
    size = 0
    if route in (0, 2):
        size = R.choice((0, 1, 2, 3, R.randint(4, 40), R.randint(4, 120), 4096, 4096, 30000))
    else:
        size = R.getrandbits(8)

    def star(v):
        args.append(('i', (C.c_int(v), v & M64)))

    for k in range(R.choice((1, 1, 2, 2, 3, 4))):
        if len(args) > 4:
            break
        fmt += R.choice((b'', b'', b' ', b'|', b'ab ', b'%%', b'x=', b'\xc3\xa9', b'"\''))
        conv = only or R.choice('diuxXocszqQwfeEgGpr' * 6 + 'n%' * 3)
        flags = ''.join(R.sample('-+ #0!,', R.choice((0, 0, 1, 1, 2, 3))))
        spec = '%' + flags
        w = R.randrange(10)
        if w < 3:
            spec += str(R.choice((R.randint(1, 30), R.randint(1, 30), R.randint(60, 90))))
        elif w == 3:
            spec += '*'
            star(R.randint(-40, 40))
        elif w == 4 and R.random() < 0.15:
            spec += str(R.choice((200, 350, 1000, 5000)))
        p = R.randrange(10)
        if p < 3:
            spec += '.' + str(R.choice((0, 1, 2, 3, R.randint(4, 20), R.randint(4, 40))))
        elif p == 3:
            spec += '.*'
            star(R.randint(-5, 30))
        elif p == 4:
            spec += '.' + R.choice(('', '', '80', '350', '1100'))
        long_ = ''
        if conv in 'diuxXo':
            long_ = R.choice(('', '', 'l', 'll'))
        fmt += (spec + long_ + conv).encode()
        if conv in 'diuxXor' or conv == 'c':
            v = R.choice((0, 1, -1, 2, 9, 10, 11, 12, 13, 21, 111, 1000, 1234567, -1234567,
                          0x7FFFFFFF, -0x80000000, 0xFFFFFFFF, -(1 << 63), (1 << 63) - 1,
                          R.getrandbits(64), R.getrandbits(32), R.randint(-10 ** 6, 10 ** 6)))
            if conv == 'c':
                v = R.choice((65, 32, 0, 37, 127, 128, 233, 0x20AC, 0x1F642, 0x10FFFF,
                              R.randrange(0x110000), R.getrandbits(32), R.randint(33, 126)))
                args.append(('i', (C.c_uint(v), v & M64)))
            elif long_:
                args.append(('i', (C.c_longlong(signed(v)), v & M64)))
            elif conv in 'dir':
                if conv == 'r':
                    v = R.choice((v, R.randint(-130, 130)))
                args.append(('i', (C.c_int(signed(v, 32)), v & M64)))
            else:
                args.append(('i', (C.c_uint(v & 0xFFFFFFFF), v & M64)))
        elif conv in 'szqQw':
            s = R.choice((R.choice(WORDS), R.choice(WORDS),
                          bytes(R.choice(b'abc \'"%\\\x07\xc3\xa9') for _ in
                                range(R.randint(0, 30)))))
            letter = 'z' if conv == 'z' and not (route in (0, 2) and size <= 0) else 's'
            args.append((letter, s))
        elif conv in 'feEgG':
            v = R.choice((0.0, -0.0, 1.0, -1.0, 0.5, 2.5, 100.0, 1e6, 1e-7, 123456.789, 9.999999,
                          0.1, 1 / 3, 1e22, 1e23, 5e-324, 1.7976931348623157e308,
                          float('inf'), float('-inf'), float('nan'), R.uniform(-1000, 1000),
                          R.random() * 10.0 ** R.randint(-300, 300),
                          float(R.randint(-10 ** 9, 10 ** 9)), dbl(R.getrandbits(64))))
            if 'f' == conv and abs(v) > 1e60 and R.random() < 0.8:
                v = 1.25
            args.append(('d', (C.c_double(v), bits(v))))
        elif conv == 'p':
            v = R.choice((0, 1, 0x1234ABCD, R.getrandbits(48), M64))
            args.append(('p', (C.c_void_p(v), v)))
        elif conv == 'n':
            args.append(('n', None))
    end = R.randrange(20)
    if end == 0 and not only:
        fmt += R.choice((b'%', b'%y!', b'% ', b'%5', b'%.', b'%l', b'%-', b'%T rest', b'%S rest'))
        if fmt.endswith(b'rest'):
            args.append(('p', (C.c_void_p(0), 0)))
    else:
        fmt += R.choice((b'', b'', b' tail', b'.'))
    return route, size, fmt, args


def printf_cases(R, add, count):
    # every conversion by every route first, then mixtures
    for conv in 'diuxXocszqQwfeEgGpr%n':
        for route in range(6):
            for _ in range(2):
                add('P', *printf_case(R, route, conv))
    for _ in range(count):
        add('P', *printf_case(R))
    s = lambda v: ('s', v)
    ni = lambda v: ('i', (C.c_int(v), v & M64))
    nd = lambda v: ('d', (C.c_double(v), bits(v)))
    # small buffers: every size from 0 to a little past the whole text
    for fmt, args, whole in ((b'%d|%s|%.3f', [ni(-42), s(b'hello'), nd(2.5)], 16),
                             (b'ab%Q%5d', [s(b"q'q"), ni(7)], 14), (b'%-10s|', [s(b'\xc3\xa9')], 12),
                             (b'%!.17g', [nd(0.1)], 6), (b'%,d %c', [ni(1234567), ni(90)], 13)):
        for size in list(range(0, whole + 3)):
            for route in (0, 2):
                add('P', route, size, fmt, args)
    for route in range(6):                          # NULL format text and NULL strings
        add('P', route, 100, b'%s|%q|%Q|%w|%z|%.3s|%5Q', [s(None)] * 5 + [s(None), s(None)])
        add('P', route, 100, b'', [])
        add('P', route, 100, b'%.*s|%.*s|%.*s', [ni(3), s(b'abcdef'), ni(0), s(b'abc'), ni(-1),
                                                  s(b'abc')])
        add('P', route, 4096, b'%d %s %x %.3f %Q', [ni(1), s(b's'), ni(255), nd(1.5), s(b"a'")])


def memory_cases(R, add):
    add('M', 'T', 0, 0)
    sizes = (0, 1, 7, 8, 9, 15, 16, 100, 511, 512, 4096, 4097, 100000, 1 << 20,
             0x7FFFFF00, 0x7FFFFFFF, 1 << 32, M64)
    live = lambda: R.choice((R.randint(1, 64), R.randint(1, 5000), R.choice(sizes[:12]),
                             R.choice(sizes)))

    def ops(count):
        for _ in range(count):
            op = R.choice('mMMrRRRFSHT')
            slot = R.randrange(8)
            n = live()
            if op in 'mr':
                n = R.choice((n & 0x7FFFF, -1 & M64, 0, R.randint(1, 1000)))
            if op == 'H':
                n = R.randrange(2)
            if op == 'T':
                slot, n = R.choice((0, 5, 9)), R.randrange(2)
            if op in 'FS':
                n = 0
            add('M', op, slot, n)

    ops(1200)
    add('M', 'L', 0, M64)                           # ask
    add('M', 'L', 0, 200000)                        # a soft limit: only the flag changes
    ops(500)
    add('M', 'D', 0, M64)
    add('M', 'D', 0, 150000)                        # a hard limit: allocations fail
    ops(600)
    for k in range(120):                            # printf meets the limit
        case = printf_case(R)
        add('N', *case)
    for route in range(6):
        add('N', route, 4096, b'%300000d|', [('i', (C.c_int(1), 1))])
        add('N', route, 4096, b'ab%s%.*c', [('s', b'cd'), ('i', (C.c_int(400000), 400000)),
                                            ('i', (C.c_uint(88), 88))])
    add('M', 'D', 0, 0)
    add('M', 'L', 0, 0)
    ops(200)
    for slot in range(16):
        add('M', 'F', slot, 0)
    add('M', 'T', 0, 1)


def cases(seed):
    R = random.Random(seed)
    out = []
    add = lambda op, *a: out.append((op, list(a)))
    counts = number_cases(R, add)
    printf_cases(R, add, 1600)
    for n in (1, 2, 3, 8, 17, 40):
        for _ in range(25):
            scale = R.choice((1, 1e6, 1e-6))
            add('K', [bits(R.choice((R.uniform(-1, 1), R.uniform(-1, 1) * 1e16, 1.0, 0.1))
                          * scale) for _ in range(n)])
    for _ in range(100):
        # a + b lies just above the middle between two doubles: 64 bits lose the "just above",
        # and the second rounding then goes down. Only a 53-bit x87 gets these right.
        a = 1.0 + 2 * R.getrandbits(51) * 2.0 ** -52
        b = 2.0 ** -53 + 2.0 ** -R.randint(79, 105)
        e = 2.0 ** R.randint(-300, 300)
        add('K', [bits(a * e), bits(b * e)])
    for n in list(range(41)) + [R.randrange(41, 400) for _ in range(40)]:   # overlaps both ways
        for off in [R.randint(-24, 24) for _ in range(8)] + [0, 1, 7, 8, 9, -1, -8, n, -n]:
            s = R.randint(max(0, -off), 0x400 - n - max(0, off))
            add('V', s + off, s, n, R.randrange(n + 2))
    add('Q')
    memory_cases(R, add)
    add('O')                    # last: only CalicOS refuses these, and it moves the marks
    return out, counts


def line_of(op, a):
    if op in 'PN':
        route, size, fmt, args = a
        parts = [op, '%X' % route, '%X' % size, enc(fmt), '%X' % len(args)]
        for letter, v in args:
            parts.append(letter)
            if letter in 'sz':
                parts.append(enc(v))
            elif letter != 'n':
                parts.append(hx(v[1]))
        return ' '.join(parts)
    if op == 'M':
        return 'M %s %X %s' % (a[0], a[1], hx(a[2]))
    if op == 'K':
        return 'K %X %s' % (len(a[0]), ' '.join(hx(x) for x in a[0]))
    if op in 'AU':
        return op + ' ' + enc(a[0])
    return ' '.join([op] + [hx(x) for x in a])


def expect(yard, op, a):
    if op in 'PN':
        route, size, fmt, args = a
        host = [(t, v if t in 'sz' or t == 'n' else v[0]) for t, v in args]
        return yard.printf(route, size, fmt, host)
    if op == 'M':
        return yard.memory(*a)
    if op == 'K':
        return yard.sum53(a[0])
    if op == 'Q':
        return yard.direct()
    if op == 'V':
        d, s, n, k = a
        b = bytearray(((i * i * 7 + i * 13) >> 3) & 255 for i in range(0x400))
        b[d:d + n] = b[s:s + n]
        h = 0
        for x in b:
            h = (h * 31 + x) & M64
        return '%X %d 0' % (h, 0 if k >= n else 1 if b[d + k] ^ 0x81 > b[d + k] else -1)
    if op == 'O':
        return '1 1 1 1 104 0'
    return yard.number(op, a)


# ---------------------------------------------------------------- deliberate mistakes

MUTATIONS = {
    'move-overlap': ('Runtime.HC', 'if (d<=s || d>=s+n)', 'if (TRUE)', 1),
    'move-step': ('Runtime.HC', '    while (n>=8) {\n      n-=8;', '    while (n>=8) {\n      n-=7;', 1),
    'cmp-skips': ('Runtime.HC', '*a(I64 *)==*b(I64 *)', 'TRUE', 1),
    # name: (file, old text, new text, how many places)
    'va-step': ('printf.HC', '*SqPtr(ap++)(I32 *)', '*(ap++)(I32 *)', 0),
    'rounding': ('util.HC', "if (z[iRound] >= '5') {", "if (z[iRound] > '5') {", 1),
    'atof-halfway': ('util.HC', 'm = (u + 1 + ((u >> 2) & 1)) >> 2;', 'm = (u + 2) >> 2;', 1),
    'flag-plus': ('printf.HC', "flag_prefix = '+';", "flag_prefix = ' ';", 0),
    'realloc-size': ('mem1.HC', 'p = SqRealloc(p,nByte + 8);\n  if (p) {\n    p[0] = nByte;\n',
                     'p = SqRealloc(p,nByte + 8);\n  if (p) {\n', 1),
    'leak': ('Runtime.HC', '    MemCpy(q,p,old);\n    Free(p);', '    MemCpy(q,p,old);', 1),
    'fpu': ('Runtime.HC', 'Fldcw(old&0xFCFF|0x200);', 'Fldcw(old);', 1),
}


def mutate(out, name):
    f, old, new, count = MUTATIONS[name]
    path = os.path.join(out, f)
    text = open(path, encoding='latin-1').read()
    n = text.count(old)
    if not n or count and n != count:
        sys.exit('basics: mutation %s: %d places in %s' % (name, n, f))
    open(path, 'w', encoding='latin-1').write(text.replace(old, new))
    print('MISTAKE %s: %d places changed in %s' % (name, n, f))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', default=os.path.expanduser('~/sqlite-work/sqlite-ref'))
    ap.add_argument('--yardstick', default=os.path.expanduser('~/sqlite-work/yardstick'))
    ap.add_argument('--base', default=os.path.join(TOP, 'build', 'sq', 'base.raw'))
    ap.add_argument('--asserts', action='store_true')
    ap.add_argument('--seed', type=int, default=9)
    ap.add_argument('--mutate', choices=sorted(MUTATIONS) + ['list'])
    a = ap.parse_args()
    if a.mutate == 'list':
        print(' '.join(sorted(MUTATIONS)))
        return
    work = os.path.join(TOP, 'build', 'sq')
    out, here = os.path.join(work, 'out9'), os.path.join(work, 'basics')
    os.makedirs(here, exist_ok=True)
    subprocess.run(['rm', '-rf', out], check=True)
    subprocess.run([sys.executable, os.path.join(TOP, 'tools', 'sqlite-translate', 'translate.py'),
                    '--ref', a.ref, '--out', out] + (['--asserts'] if a.asserts else []),
                   check=True, stdout=subprocess.DEVNULL)
    if a.mutate:
        mutate(out, a.mutate)
    yard = Yard(convtest.yardstick(a.ref, a.yardstick))
    todo, counts = cases(a.seed)
    print('seed %d; number texts and bits: %s = %d'
          % (a.seed, ' '.join('%s %d' % x for x in counts.items()), sum(counts.values())))
    lines = [line_of(op, args) for op, args in todo]
    want = [expect(yard, op, args) for op, args in todo]
    with open(here + '/Cases.TXT', 'w') as f:
        f.write('\n'.join(lines) + '\n')
    base, got_file = here + '/base.raw', here + '/Got.TXT'
    env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
    subprocess.run(['cp', '--sparse=always', a.base, base], check=True)
    subprocess.run(['mmd', '-i', base + '@@%d' % (63 * 512), '::/Temp/Sq'], check=True, env=env)
    cmd = [os.path.join(HERE, 'vm.sh'), 'run', 'basics', base, os.path.join(HERE, 'Basics.HC')]
    for f in sorted(os.listdir(out)):
        cmd += ['-in', os.path.join(out, f), '/Temp/Sq/' + f]
    cmd += ['-in', here + '/Cases.TXT', '/Temp/Cases.TXT', '-out', '/Temp/Test.TXT', got_file,
            '-t', '180']
    if os.path.exists(got_file):
        os.remove(got_file)
    vm = subprocess.run(cmd)
    os.remove(base)
    os.remove(os.path.join(work, 'basics.raw'))
    job = os.path.join(work, 'basics.job')
    if os.path.exists(job):
        for x in open(job, 'rb').read().decode('latin-1').split('\n'):
            if x.startswith(('malloc init', 'bytes sqlite', 'heap growth', 'stack:', '53 bits',
                             'other task', 'SqAssert')):
                print('  CalicOS: ' + x)
    if not os.path.exists(got_file):
        sys.exit('basics: FAILED, no results; see build/sq/basics.job and basics.png')
    got = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
    end = got.pop().split() if got and got[-1].startswith('END ') else None
    kinds, bad, sensitive = {}, [], 0
    for i, (op, args) in enumerate(todo):
        name = op
        if op in 'PN':
            name = op + ':' + ROUTES[args[0]]
        kinds.setdefault(name, [0, 0])[0] += 1
        g = got[i] if i < len(got) else '(missing)'
        if op == 'K' and len(g.split()) == 4:
            default, g = ' '.join(g.split()[:2]), ' '.join(g.split()[2:])
            sensitive += default != want[i]
        if g != want[i]:
            kinds[name][1] += 1
            bad.append((lines[i], want[i], g))
    print('cases/differences:', ', '.join('%s %d/%d' % (k, v[0], v[1])
                                          for k, v in sorted(kinds.items())))
    for line, w, g in bad[:8]:
        j = next((j for j, (x, y) in enumerate(zip(w, g)) if x != y), min(len(w), len(g)))
        print('  case %s\n    want ..%s\n    got  ..%s'
              % (line[:160], w[max(j - 30, 0):j + 70], g[max(j - 30, 0):j + 70]))
    print('sums that differ with the default x87 word (proves the word matters): %d of %d'
          % (sensitive, sum(1 for op, _ in todo if op == 'K')))
    fail = []
    if bad:
        fail.append('%d differences' % len(bad))
    if vm.returncode:
        fail.append('the VM run failed')
    if not end:
        fail.append('no END line')
    else:
        used, differ, word, other, ran = map(int, end[1:6])
        if used:
            fail.append('sqlite still holds %d bytes' % used)
        if differ or word or other or not ran:
            fail.append('x87: %d lines differ, word wrong %d, other task wrong %d, ran %d'
                        % (differ, word, other, ran))
    if not sensitive:
        fail.append('no sum depends on the x87 word, so the test proves nothing about it')
    growth = [x for x in open(job, 'rb').read().split(b'\n') if x.startswith(b'heap growth:')] \
        if os.path.exists(job) else []
    if not growth or growth[0].split()[-1] != b'0':
        fail.append('the task\'s memory grew' if growth else 'no memory figure')
    print('basics%s: %d cases: %s' % (' --asserts' if a.asserts else '', len(todo),
                                      'FAILED, ' + '; '.join(fail) if fail else 'all the same'))
    sys.exit(1 if fail else 0)


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""The programs of vdbe.py, but for those copied from SQL (vdbesql.py).

Every program is written for the original's own rules (register numbers, what each opcode may be
given): a live assert that fires in CalicOS is either a translation mistake or a broken rule, and
both must be looked at.
"""
import itertools, math, random, struct

import vdbeyard as Y
from vdbe import Prog, Script, key, DIR


def ints(out):
    row = next((x for x in out if x.startswith('row')), None)
    assert row, out                                         # lines of the VFS may come first
    return [int(x[1:]) for x in row.split()[1:]]

INF = float('inf')
# affinities
BLOB_A, TEXT_A, NUMERIC_A, INTEGER_A, REAL_A, FLEXNUM_A = 65, 66, 67, 68, 69, 70
JUMPIFNULL, NULLEQ = 0x10, 0x80
P2ISREG = 0x10

VALUES = [
    None, 0, 1, -1, 2, 3, 7, 63, 64, -64, 100, 127, 128, 255, 256, 32767, -32768, 65536, 8388607,
    -8388609, 2147483647, -2147483648, 4294967296, 140737488355327, -140737488355329,
    9223372036854775807, -9223372036854775808,
    0.0, -0.0, 1.0, -1.5, 2.5, 3.9999999, 1e15, 1e16, 1e300, -1e300, 9.2233720368547758e18,
    -9.2233720368547758e18, 5e-324, INF, -INF, 4503599627370497.0, 0.1,
    '', '0', '1', '-1', ' 12 ', '12abc', 'abc', 'ABC', 'abc  ', '1.5', '1e3', '.5', '5.', '+7',
    '-9223372036854775808', '9223372036854775807', '9223372036854775808', '1e999', '0x10',
    '  -3.0e+2  ', 'inf', 'nan', '-0', '-0.0', '00012', '1_000', 'é', 'a' * 100,
    b'', b'\x00', b'12', b'1.5', b'abc\x00def', b'\xff\xfe', b'x' * 60, ('z', 5), ('z', 0),
]
BINOPS = ('Add', 'Subtract', 'Multiply', 'Divide', 'Remainder', 'BitAnd', 'BitOr', 'ShiftLeft',
          'ShiftRight', 'Concat', 'And', 'Or')
CMPOPS = ('Eq', 'Ne', 'Lt', 'Le', 'Gt', 'Ge')
COLLS = ('BINARY', 'NOCASE', 'RTRIM', 'rev', 'bylen')


def setup(sc, d=0, name=':memory:', page=1024, journal=0, vacuum=0, cache=100):
    sc.open(d, name, page, journal, vacuum, cache)
    sc('FUNCS', d)


def vec(x, n):
    return ('ai', [n] + x)


# ---------------------------------------------------------------- arithmetic, comparisons, casts

def binary_prog(a, b):
    p = Prog(mem=40)
    p.value(1, a)
    p.value(2, b)
    for i, op in enumerate(BINOPS):
        p('Copy', 1, 10)
        p('Copy', 2, 11)
        p(op, 10, 11, 20 + i)
    p('Copy', 1, 32)
    p('BitNot', 32, 33)
    p('Copy', 1, 34)
    p('Not', 34, 35)
    p('Copy', 1, 36)
    p('IsTrue', 36, 37, 0, ('i', 0))
    p('IsTrue', 36, 38, 0, ('i', 1))
    p('IsTrue', 36, 39, 1, ('i', 0))
    p('ResultRow', 20, 20)
    p('Halt')
    return p


def compare_prog(a, b, p5s, coll):
    p = Prog(mem=40)
    p.value(1, a)
    p.value(2, b)
    out = 10
    n = 0
    for p5 in p5s:
        for op in CMPOPS:
            p('Copy', 1, 3)
            p('Copy', 2, 4)
            p.int(out, 1)
            p(op, 4, 'L%d' % n, 3, ('coll', coll), p5)
            p.int(out, 0)
            p.label('L%d' % n)
            out += 1
            n += 1
        p('Copy', 3, out)               # what the comparison left in its operands
        p('Copy', 4, out + 1)
        out += 2
        p('ResultRow', 10, out - 10)
        out = 10
    # Lt / Gt followed by ElseEq, and ZeroOrNull
    for op in ('Lt', 'Gt'):
        p('Copy', 1, 3)
        p('Copy', 2, 4)
        p.int(out, 0)
        p(op, 4, 'A' + op, 3, ('coll', coll), 0)
        p('ElseEq', 0, 'B' + op)
        p.int(out, 3)                   # greater (for Lt), or NULL
        p('Goto', 0, 'C' + op)
        p.label('A' + op)
        p.int(out, 1)
        p('Goto', 0, 'C' + op)
        p.label('B' + op)
        p.int(out, 2)
        p.label('C' + op)
        out += 1
    p('ZeroOrNull', 1, out, 2)
    p('ResultRow', 10, out + 1 - 10)
    p('Halt')
    return p


def convert_prog(v):
    """Every cast and affinity of one value, the tests that look at its type."""
    p = Prog(mem=60)
    p.value(1, v)
    out = 10
    for aff in (BLOB_A, TEXT_A, NUMERIC_A, INTEGER_A, REAL_A):     # CAST knows no FLEXNUM
        p('Copy', 1, out)
        p('Cast', out, aff)
        out += 1
    for aff in 'ABCDEF':
        p('Copy', 1, out)
        p('Affinity', out, 1, 0, ('s', aff))
        out += 1
    p('Copy', 1, out)
    p('RealAffinity', out)
    out += 1
    p('Copy', 1, out)
    p('AddImm', out, 5)
    out += 1
    p('Copy', 1, out)
    p.int(out + 1, 1)
    p('MustBeInt', out, 'notint')
    p.int(out + 1, 0)
    p.label('notint')
    out += 2
    for mask in (1, 2, 4, 8, 16, 1 | 4, 0x1f):
        p.int(out, 1)
        p('IsType', -1, 'T%d' % mask, 1, None, mask)
        p.int(out, 0)
        p.label('T%d' % mask)
        out += 1
    for op, p3 in (('If', 0), ('If', 1), ('IfNot', 0), ('IfNot', 1)):
        p('Copy', 1, 2)
        p.int(out, 1)
        p(op, 2, 'J%s%d' % (op, p3), p3)
        p.int(out, 0)
        p.label('J%s%d' % (op, p3))
        out += 1
    for op in ('IsNull', 'NotNull'):
        p.int(out, 1)
        p(op, 1, 'N' + op)
        p.int(out, 0)
        p.label('N' + op)
        out += 1
    p('ResultRow', 10, out - 10)
    # moving values about
    p('SCopy', 1, 40)
    p.int(41, 77)
    p('IntCopy', 41, 42)
    p('Copy', 1, 2)
    p.int(3, 9)
    p('Copy', 1, 43, 2)                 # three registers
    p('Move', 43, 47, 3)
    p.value(50, 'keep')
    p('SCopy', 50, 51)
    p('SoftNull', 50)
    p('MakeRecord', 50, 2, 52)
    p('Null', 0, 53, 55)
    p.value(56, v)
    p('Null', 1, 56)
    p('ResultRow', 40, 4)
    p('Halt')
    return p


def group_ops(run):
    a = run.a
    R = random.Random(a.seed)
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)                        # warm up: what the first connection leaves behind
    sc('X', 3, 0)
    sc('MEMBASE')
    setup(sc, 0)
    pairs = [(v, v) for v in VALUES] + \
        [(R.choice(VALUES), R.choice(VALUES)) for _ in range(a.count or 350)]
    for x, z in pairs:
        sc.run(binary_prog(x, z))
    sc('SAY', 'binary')
    for _ in range(a.count or 250):
        x, z = R.choice(VALUES), R.choice(VALUES)
        if R.random() < 0.25:
            z = x
        p5s = [0, JUMPIFNULL, NULLEQ,
               R.choice((TEXT_A, NUMERIC_A, INTEGER_A, REAL_A, BLOB_A, FLEXNUM_A)),
               R.choice((TEXT_A, NUMERIC_A, INTEGER_A, REAL_A)) | R.choice((JUMPIFNULL, NULLEQ))]
        sc.run(compare_prog(x, z, p5s, R.choice(COLLS)))
    sc('SAY', 'compare')
    for v in VALUES:
        sc.run(convert_prog(v))
    sc('SAY', 'convert')
    control_flow(sc, R)
    sc('SAY', 'control')
    functions(sc, R, a.count or 400)
    sc('SAY', 'functions')
    aggregates(sc, R, a.count or 60)
    sc('SAY', 'aggregates')
    compare_vectors(sc, R)
    sc('SAY', 'vectors')
    cursors(sc, R)
    sc('X', 0, 0)
    sc('MEM')
    run.vm(y, sc.lines, {}, [DIR + 'h.db', DIR + 'v.db'], a.seconds)


def control_flow(sc, R):
    # subroutines, Once, coroutines, counters
    p = Prog(mem=60)
    p.int(1, 0)                         # a counter
    p('BeginSubrtn', 0, 2)
    p.label('again')
    p('Once', 0, 'skip1')
    p('AddImm', 1, 100)
    p.label('skip1')
    p('AddImm', 1, 1)
    p.int(3, 5)
    p('Lt', 3, 'again', 1)              # loop while counter < 5 ... (r1 < r3)
    p('Return', 2, 0, 1)                # NULL in r2: falls through
    p('Gosub', 4, 'sub')
    p('Gosub', 4, 'sub')
    p('Goto', 0, 'after')
    p.label('sub')
    p('AddImm', 1, 1000)
    p('Return', 4)
    p.label('after')
    # a coroutine that gives three values
    p('InitCoroutine', 5, 'main', 'co')
    p.label('co')
    for v in (11, 22, 33):
        p.int(6, v)
        p('Yield', 5)
    p('EndCoroutine', 5)
    p.label('main')
    p.label('next')
    p('Yield', 5, 'done')
    p('ResultRow', 6, 1)
    p('Goto', 0, 'next')
    p.label('done')
    p('ResultRow', 1, 1)
    # DecrJumpZero, IfPos, IfNotZero, OffsetLimit, MemMax
    for i, v in enumerate((0, 1, 3, -1, -5, 1 << 62)):
        p.int(10, v)
        p.int(11, 0)
        p('DecrJumpZero', 10, 'dz%d' % i)
        p.int(11, 1)
        p.label('dz%d' % i)
        p.int(12, v)
        p.int(13, 0)
        p('IfPos', 12, 'ip%d' % i, 2)
        p.int(13, 1)
        p.label('ip%d' % i)
        p.int(14, v)
        p.int(15, 0)
        p('IfNotZero', 14, 'nz%d' % i)
        p.int(15, 1)
        p.label('nz%d' % i)
        p.int(16, v)
        p.int(17, R.choice((-1, 0, 4, 1 << 62)))
        p('OffsetLimit', 16, 18, 17)
        p.int(19, R.choice((v, 0, 9)))
        p.int(20, R.choice((v, 1, -9)))
        p('MemMax', 19, 20)
        p('ResultRow', 10, 11)
    p('Noop')
    p('Explain', 1, 0, 0, ('s', 'a step of the plan'))
    p('Halt')
    sc.run(p)
    # Halt and HaltIfNull: codes, the error action, the message
    for code, action, msg, p5 in (
            (0, 0, None, 0), (1, 2, 'went wrong', 0), (19, 2, 't.a', 1), (19, 2, 't.a', 2),
            (19, 3, 'ck', 3), (19, 1, None, 4), (4, 0, 'gone', 0), (19 | 8 << 8, 2, 'u.k', 2),
            (13, 2, None, 0), (5, 2, None, 0)):
        for null in (False, True):
            p = Prog(mem=8)
            p.value(1, None if null else 'x')
            p.value(2, 'from a register')
            p('HaltIfNull', code, action, 1, ('s', msg) if msg else None, p5)
            p('ResultRow', 1, 1)
            p('Halt', code, action, 0, ('s', msg) if msg else None, p5)
            p.load(sc, 0, 0)
            sc('G', 0, 10)
            sc('R', 0)
            sc('G', 0, 10)
            sc('F', 0)
    # Halt with its message in a register
    p = Prog(mem=8)
    p.value(2, 'from a register')
    p('Halt', 1, 2, 2)
    sc.run(p)
    # a sequence of parameters
    p = Prog(mem=20, nvar=4)
    for i in range(4):
        p('Variable', i + 1, i + 1)
    p('ResultRow', 1, 4)
    p('Halt')
    p.load(sc, 0, 0)
    sc('G', 0, 10)
    sc('R', 0)
    sc('B', 0, 1, 'int', 5)
    sc('B', 0, 2, 'text', Y.hexs('two'))
    sc('B', 0, 3, 'blob', Y.hexs(b'\x00\x01'))
    sc('B', 0, 4, 'double', Y.bits(-0.5))
    sc('G', 0, 10)
    sc('R', 0)
    sc('F', 0)


def functions(sc, R, count):
    """The built-in functions as OP_Function and OP_PureFunc."""
    funcs = [('abs', 1), ('length', 1), ('typeof', 1), ('upper', 1), ('lower', 1), ('hex', 1),
             ('quote', 1), ('unicode', 1), ('octet_length', 1), ('unhex', 1), ('likely', 1),
             ('substr', 2), ('substr', 3), ('instr', 2), ('replace', 3), ('trim', 1), ('trim', 2),
             ('ltrim', 2), ('rtrim', 1), ('round', 1), ('round', 2), ('nullif', 2), ('like', 2),
             ('like', 3), ('glob', 2), ('sign', 1), ('coalesce', 3), ('ifnull', 2), ('max', 3),
             ('min', 2), ('char', 3), ('zeroblob', 1), ('printf', 3), ('format', 2),
             ('concat', 3), ('concat_ws', 4), ('unistr', 1), ('unistr_quote', 1),
             ('subtype', 1), ('sqlite_version', 0), ('changes', 0), ('total_changes', 0),
             ('last_insert_rowid', 0), ('date', 1), ('time', 1), ('datetime', 2),
             ('julianday', 1), ('strftime', 2), ('unixepoch', 1), ('timediff', 2)]
    formats = ['%d|%s', '%5.2f|%q', '%!.20g|%Q', '%x|%c', '%,d|%w', '%.3z|%r', '%10s|%-6d|']
    times = ['2024-02-29 13:45:06.789', '1999-12-31', '0001-01-01', '12:34', '2460000.5', 'junk']
    for i in range(count):
        name, n = funcs[i % len(funcs)]
        args = [R.choice(VALUES) for _ in range(n)]
        if name in ('printf', 'format') and args:
            args[0] = R.choice(formats)
        if name in ('date', 'time', 'datetime', 'julianday', 'unixepoch', 'strftime', 'timediff'):
            args = [R.choice(times) for _ in range(n)]
            if name == 'strftime':
                args[0] = '%Y-%j %H:%M:%f %s %J'
            if name == 'datetime':
                args[1] = R.choice(('+1 day', '-3 months', 'start of year', 'weekday 2', 'bad'))
        if name == 'zeroblob':
            args = [R.choice((0, 1, 7, 70, -3, None))]
        if name == 'char':
            args = [R.choice((65, 0, 233, 0x1F600, 0x110000, -1, None)) for _ in range(n)]
        pure = R.random() < 0.3 and name not in ('changes', 'total_changes', 'last_insert_rowid')
        p = Prog(mem=16)
        for k, v in enumerate(args):
            p.value(1 + k, v)
        p('CollSeq', 0, 0, 0, ('coll', R.choice(COLLS)))
        p('Function', 0, 1, 10, ('func', name, n, n, int(pure)))
        p('ResultRow', 10, 1)
        p('Halt')
        sc.run(p)
    # our own functions: every accessor and every kind of result
    for code in range(21):
        for v in R.sample(VALUES, 6) + [None, 7, 1.5, '42', 'x', b'12', ('z', 3)]:
            if code == 17:
                v = R.choice(('one', 'two'))
            p = Prog(mem=16)
            p.int(1, code)
            p.value(2, v)
            p('Function', 1, 1, 3, ('func', 'rs', -1, 2, 0), 0)
            p('ResultRow', 3, 1)
            p('GetSubtype', 3, 4)
            p('ResultRow', 4, 1)
            p('Halt')
            p.load(sc, 0, 0)
            sc('G', 0, 10)
            sc('G', 0, 10)
            sc('REG', 0, 1, 4)
            sc('F', 0)
    for code in range(11):
        for v in R.sample(VALUES, 8) + ['3', '3.5', 'x', b'9', 5, 2.0, None]:
            p = Prog(mem=16, nvar=1)
            p.int(1, code)
            if R.random() < 0.3:
                p('Variable', 1, 2)
            else:
                p.value(2, v)
            p('Function', 0, 1, 3, ('func', 'tv', -1, 2, 0))
            p('ResultRow', 3, 1)
            p('ResultRow', 2, 1)
            p('Halt')
            p.load(sc, 0, 0)
            sc('B', 0, 1, 'int', 9)
            sc('G', 0, 10)
            sc('F', 0)
    # auxdata: the same constant argument twice in a loop keeps what the first call set
    p = Prog(mem=16)
    p.int(1, 17)
    p.value(2, 'kept')
    p.int(5, 3)
    p.label('loop')
    p('Function', 3, 1, 3, ('func', 'rs', -1, 2, 0))
    p('ResultRow', 3, 1)
    p('DecrJumpZero', 5, 'out')
    p('Goto', 0, 'loop')
    p.label('out')
    p('Halt')
    p.load(sc, 0, 0)
    sc('G', 0, 10)
    sc('R', 0)
    sc('G', 0, 10)
    sc('F', 0)
    # subtypes set, read and cleared
    p = Prog(mem=16)
    p.value(1, 'text')
    p.int(2, 200)
    p('SetSubtype', 2, 1)
    p('GetSubtype', 1, 3)
    p('ClrSubtype', 1)
    p('GetSubtype', 1, 4)
    p('Null', 0, 2)
    p('SetSubtype', 2, 1)
    p('GetSubtype', 1, 5)
    p('ResultRow', 1, 5)
    p('Halt')
    sc.run(p)


def agg_prog(R, name, values, nargs, window, coll):
    """One aggregate over constant rows: step, sometimes a value and an inverse, final."""
    p = Prog(mem=40)
    p('Null', 0, 1)                     # the accumulator
    frame = []
    for row in values:
        for k, v in enumerate(row):
            p.value(2 + k, v)
        p('CollSeq', 9, 0, 0, ('coll', coll))
        p('AggStep', 0, 2, 1, ('def', name, nargs), len(row))
        frame.append(row)
        if window and R.random() < 0.4:
            p('AggValue', 1, len(row), 10, ('def', name, nargs))
            p('ResultRow', 10, 1)
        if window and frame and R.random() < 0.3:
            for k, v in enumerate(frame.pop(0)):
                p.value(2 + k, v)
            p('CollSeq', 9, 0, 0, ('coll', coll))
            p('AggInverse', 1, 2, 1, ('def', name, nargs), len(row))
    p('AggFinal', 1, len(values[0]) if values else nargs, 0, ('def', name, nargs))
    p('ResultRow', 1, 1)
    p('Halt')
    return p


def aggregates(sc, R, count):
    kinds = [('sum', 1), ('total', 1), ('avg', 1), ('count', 0), ('count', 1), ('min', 1),
             ('max', 1), ('group_concat', 1), ('group_concat', 2), ('string_agg', 2),
             ('ag', -1), ('aw', -1)]
    windows = {'sum', 'total', 'avg', 'count', 'group_concat', 'string_agg', 'aw'}
    big = [9223372036854775807, 9223372036854775807, 1]
    small = [v for v in VALUES if not isinstance(v, tuple)]
    for i in range(count):
        name, n = kinds[i % len(kinds)]
        width = 1 if n < 0 else max(n, 0)
        rows = R.choice((0, 1, 2, 3, 6, 9))
        pool = R.choice((small, [1, 2, 3, None, -7], big + [1.5, None], [1e308, 1e308, -1e308]))
        values = [[R.choice(pool) for _ in range(width)] for _ in range(rows)]
        if name == 'ag' and i % 3 == 0 and values:
            values[-1] = ['err']
        if name == 'count' and n == 0:
            values = [[] for _ in range(rows)]
        sc.run(agg_prog(R, name, values, n, name in windows and i % 2 == 0, R.choice(COLLS)))


def compare_vectors(sc, R):
    """Compare with Permutation, then Jump."""
    small = [None, 1, 2, 'a', 'A', 'b', b'a', 1.0, 2.5]
    for i in range(60):
        n = R.randint(1, 4)
        perm = R.sample(range(n), n)
        p = Prog(mem=30)
        x = [R.choice(small) for _ in range(n)]
        z = [R.choice(small) if R.random() < 0.5 else v for v in x]
        for k in range(n):
            p.value(1 + k, x[k])
            p.value(10 + k, z[k])
        permute = i % 2
        if permute:
            p('Permutation', 0, 0, 0, ('ai', [n] + perm))
        coll = [(R.choice(COLLS), R.choice((0, 0, 1, 2, 3))) for _ in range(n)]
        p('Compare', 1, 10, n, ('k', n, coll), 1 if permute else 0)
        p('Jump', 'lt', 'eq', 'gt')
        for tag, v in (('lt', -1), ('eq', 0), ('gt', 1)):
            p.label(tag)
            p.int(20, v)
            p('ResultRow', 20, 1)
            p('Halt')
        sc.run(p, regs=False)


# ---------------------------------------------------------------- cursors

def cursors(sc, R):
    """Every cursor opcode on real trees, on a file."""
    name = DIR + 'h.db'
    sc('TRACE', 1)
    sc('O', 1, name, 512, 0, 0, 10)
    sc('FUNCS', 1)

    def writer(cur=4, **kw):
        p = Prog(cursors=cur, mem=60, multi=1, abort=1, **kw)
        p('Transaction', 0, 1)
        return p

    def one(p, rows=1000, regs=True):
        return sc.run(p, d=1, rows=rows, regs=regs)


    # two trees: a table and an index on its first column
    p = writer()
    p('CreateBtree', 0, 1, 1)
    p('CreateBtree', 0, 2, 2)
    p('CreateBtree', 0, 3, 1)
    p('ResultRow', 1, 3)
    p('Halt')
    troot, iroot, copy = ints(one(p))

    def table_cur(p, cur, root, write=False, ncol=3, p5=0):
        p('OpenWrite' if write else 'OpenRead', cur, root, 0, ('i', ncol), p5)

    def index_cur(p, cur, root, write=False, p5=0, nkey=2):
        p('OpenWrite' if write else 'OpenRead', cur, root, 0, key('BINARY', 'BINARY', nkey=nkey), p5)

    # 200 rows, the rowid from NewRowid or given, the index alongside
    p = writer()
    table_cur(p, 0, troot, True)
    index_cur(p, 1, iroot, True)
    rows = []
    for i in range(200):
        text = 'k%03d' % (R.randrange(60)) if i % 9 else 'k' * R.randrange(1, 400)
        p.value(1, text)
        p.value(2, R.choice((None, i, -i * 3, 1.5 * i, 'v%d' % i, b'\x01' * (i % 40))))
        p.value(3, ('z', R.choice((0, 3, 900))) if i % 17 == 0 else 'end')
        if i % 3:
            p('NewRowid', 0, 4, 0)
        else:
            p.int(4, 1000 + i * 2)
        p('MakeRecord', 1, 3, 5)
        p('Insert', 0, 5, 4, None, 0x31 if i % 2 else 0x01)
        p('SCopy', 1, 6)
        p('SCopy', 4, 7)
        p('MakeRecord', 6, 2, 8)
        p('IdxInsert', 1, 8, 6, ('i', 2), 0x01 if i % 5 == 0 else 0)
    p('ResetCount')
    p('Halt')
    one(p, regs=False)
    sc('H', name)

    def reader(cur=4):
        p = Prog(cursors=cur, mem=60)
        p('Transaction', 0, 0)
        return p

    # every way of walking and counting
    p = reader()
    table_cur(p, 0, troot)
    index_cur(p, 1, iroot)
    for tag, start, step in (('f', 'Rewind', 'Next'), ('b', 'Last', 'Prev')):
        for cur in (0, 1):
            t = tag + str(cur)
            p(start, cur, 'e' + t)
            p.label('l' + t)
            p('Column', cur, 0, 1)
            p('Column', cur, 1, 2)
            if cur == 0:
                p('Column', cur, 2, 3)
                p('Rowid', cur, 4)
                p('Sequence', cur, 5)
                p('ResultRow', 1, 5)
            else:
                p('IdxRowid', cur, 3)
                p('ResultRow', 1, 3)
            p(step, cur, 'l' + t)
            p.label('e' + t)
    p('Count', 0, 10, 0)
    p('Count', 1, 11, 0)
    p('Rewind', 0, 'x1')
    p('Count', 0, 12, 1)
    p.label('x1')
    p('Pagecount', 0, 13)
    p('MaxPgcnt', 0, 14, 0)
    p('ReadCookie', 0, 15, 3)
    p('ResultRow', 10, 6)
    for i, (lo, hi) in enumerate(((-1, -1), (0, 10), (70, 80), (-1, 1280))):
        p.int(16, 1)
        p('IfSizeBetween', 0, 's%d' % i, lo, ('i', hi))
        p.int(16, 0)
        p.label('s%d' % i)
        p('ResultRow', 16, 1)
    p.int(17, 1)
    p('NullRow', 0)                     # only a cursor on no row may be asked
    p('IfEmpty', 0, 'empty')
    p.int(17, 0)
    p.label('empty')
    p('ResultRow', 17, 1)
    p('Halt')
    one(p)

    # seeks in the table
    p = reader()
    table_cur(p, 0, troot)
    probes = [-5, 0, 1, 2, 3, 199, 200, 999, 1000, 1001, 1398, 1399, 1400, 100000,
              9223372036854775807, -9223372036854775808]
    probes += [R.randrange(1500) for _ in range(20)]
    probes += [2.5, 1000.0, 1e300, -1e300, '7', '1000', '1001.5', 'abc', None, b'1']
    n = 0
    for v in probes:
        for op in ('SeekGE', 'SeekGT', 'SeekLE', 'SeekLT', 'SeekRowid', 'NotExists'):
            if op == 'NotExists' and not isinstance(v, int):
                continue
            p.value(1, v)
            p('Null', 0, 2, 3)
            p(op, 0, 'n%d' % n, 1)
            p('Rowid', 0, 2)
            p('Column', 0, 0, 3)
            p.label('n%d' % n)
            p('ResultRow', 1, 3)
            n += 1
    p('NullRow', 0)
    p('Column', 0, 0, 1)
    p('Rowid', 0, 2)
    p.int(3, 1)
    p('IfNullRow', 0, 'isnull', 4)
    p.int(3, 0)
    p.label('isnull')
    p('ResultRow', 1, 4)
    p('Halt')
    one(p)

    # IFindKey, what integrity_check does after a Found that missed: the index is looked through
    # for the entry again, without the columns that are expressions
    p = reader()
    index_cur(p, 1, iroot)
    tab = ('t', 0, -1, 1, [('a', 66, 3, 0)])
    n = 0
    for rowid in (1000, 1006, 1012, 1198, 1396, 999, 1001, 5, 100000):
        for first, cols in (('absent', [-2, -1]), ('', [-2, -1]), ('zzzz', [0, -1])):
            p.value(1, first)
            p.int(2, rowid)
            p.int(3, 1)                     # 1: found or found again; 0: not there
            p('Found', 1, 'hit%d' % n, 1, ('i', 2))
            p('IFindKey', 1, 'gone%d' % n, 1, ('idx', cols, tab))  # directly after Found
            p.label('hit%d' % n)
            p('Column', 1, 0, 4)
            p('IdxRowid', 1, 5)
            p('Goto', 0, 'seen%d' % n)
            p.label('gone%d' % n)
            p.int(3, 0)
            p('Null', 0, 4, 5)
            p.label('seen%d' % n)
            p('ResultRow', 3, 3)
            n += 1
    p('Halt')
    one(p)

    # a pinned cursor: nothing may move the others on its tree, so a write through a second
    # cursor is refused until it is unlocked. Trace jumps like Init and does nothing else here
    for lock in (True, False):
        p = writer()
        table_cur(p, 0, troot, True)
        table_cur(p, 2, troot, True)
        p('Trace', 0, 'traced')
        p.label('traced')
        p('Rewind', 0, 'none')
        p('Rewind', 2, 'none')
        p('CursorLock', 0)
        p('Rowid', 0, 1)
        p('Column', 0, 0, 2)
        if not lock:
            p('CursorUnlock', 0)
        p('Delete', 2, 0, 0, None, 0)
        if lock:
            p('CursorUnlock', 0)
        p.label('none')
        p('Count', 2, 3, 0)
        p('ResultRow', 1, 3)
        p('Halt')
        one(p)
    sc('H', name)

    # seeks in the index
    p = reader()
    index_cur(p, 1, iroot)
    table_cur(p, 0, troot)
    p('OpenRead', 2, troot, 0, ('i', 3))
    n = 0
    keys = ['k%03d' % R.randrange(62) for _ in range(40)] + ['', 'a', 'z', 'k' * 30, None, 5]
    for v in keys:
        for nf in (1, 2):
            for op in ('SeekGE', 'SeekGT', 'SeekLE', 'SeekLT'):
                p.value(1, v)
                p.value(2, R.choice((0, 50, 1100, None)))
                p('Null', 0, 3, 5)
                p(op, 1, 'n%d' % n, 1, ('i', nf))
                p('IdxRowid', 1, 3)
                p('Column', 1, 0, 4)
                end = R.choice(('IdxGT', 'IdxGE', 'IdxLT', 'IdxLE'))
                p.int(5, 1)
                p(end, 1, 'm%d' % n, 1, ('i', nf))
                p.int(5, 0)
                p.label('m%d' % n)
                p.label('n%d' % n)
                p('ResultRow', 3, 3)
                n += 1
        p.value(1, v)
        for op in ('Found', 'NotFound', 'NoConflict'):
            p.int(6, 1)
            p(op, 1, 'n%d' % n, 1, ('i', 1))
            p.int(6, 0)
            p.label('n%d' % n)
            p('ResultRow', 6, 1)
            n += 1
        p.value(7, v)
        p.int(8, R.choice((1000, 1002, 3)))
        p('MakeRecord', 7, 2, 9)
        p.int(6, 1)
        p('Found', 1, 'n%d' % n, 9, ('i', 0))
        p.int(6, 0)
        p.label('n%d' % n)
        p('ResultRow', 6, 1)
        n += 1
    # the row of the table, deferred and at once
    p('Rewind', 1, 'end')
    p.label('loop')
    p('DeferredSeek', 1, 0, 0)
    p('Column', 0, 1, 1)
    p('Rowid', 0, 2)
    p('FinishSeek', 0)
    p('DeferredSeek', 1, 0, 0, ('ai', [3, 1, 0, 0]))
    p('Column', 0, 0, 3)                # from the index, by the column map
    p('Column', 0, 2, 4)                # from the table
    p('ResultRow', 1, 4)
    p('Next', 1, 'loop')
    p.label('end')
    p('Halt')
    one(p)

    # SeekScan before SeekGE; SeekHit and IfNoHope
    p = reader()
    index_cur(p, 1, iroot)
    n = 0
    targets = sorted('k%03d' % R.randrange(62) for _ in range(60)) + \
        ['k%03d' % R.randrange(62) for _ in range(30)]
    for v in targets:
        p.value(1, v)
        p('SeekScan', 4, 'x%d' % n)
        p('SeekGE', 1, 'n%d' % n, 1, ('i', 1))
        p('IdxGT', 1, 'n%d' % n, 1, ('i', 1))
        p.label('x%d' % n)
        p('IdxRowid', 1, 2)
        p('ResultRow', 1, 2)
        p.label('n%d' % n)
        n += 1
    p('Rewind', 1, 'end')
    for v in R.sample(targets, 20):
        p.value(1, v)
        p.int(2, R.randrange(1500))
        p('SeekHit', 1, R.randrange(3), R.randrange(2, 4))
        p.int(3, 1)
        p('IfNoHope', 1, 'h%d' % n, 1, ('i', R.randrange(1, 3)))
        p.int(3, 0)
        p.label('h%d' % n)
        p('ResultRow', 3, 1)
        n += 1
    p.label('end')
    p('Halt')
    one(p)

    # a pseudo cursor, whole rows, a copy of one tree into another
    p = writer(cur=5)
    table_cur(p, 0, troot)
    table_cur(p, 1, copy, True)
    p('OpenPseudo', 2, 3, 3)
    p('Null', 0, 8)                     # Insert's data register must hold something
    p('Rewind', 0, 'end')
    p.label('loop')
    p('RowData', 0, 3)
    p('Stale', 2)
    p('NullRow', 2)
    p('Column', 2, 0, 4)
    p('Column', 2, 2, 5)
    p('Column', 2, 1, 6, ('mem', 'i', 7), 0x80)
    p('ResultRow', 4, 3)
    p('Rowid', 0, 7)
    p('SeekEnd', 1)
    p('RowCell', 1, 0, 7)
    p('Insert', 1, 8, 7, None, 0x80 | 0x08)
    p('Next', 0, 'loop')
    p.label('end')
    p('Halt')
    one(p)
    sc('H', name)
    # defaults for columns a record doesn't have; lengths only; a record shorter than asked
    p = reader()
    table_cur(p, 0, troot, ncol=6)
    p('Rewind', 0, 'end')
    p('Column', 0, 3, 1, ('mem', 't', 'dflt'))
    p('Column', 0, 4, 2, ('mem', 'r', Y.bits(2.5)))
    p('Column', 0, 5, 3)
    p('Column', 0, 0, 4, None, 0x40)
    p('Column', 0, 2, 5, None, 0x80)
    p('Column', 0, 2, 6, None, 0xc0)
    # with those flags only the length or the type of what was read may be looked at
    for r, fn in ((4, 'length'), (5, 'typeof'), (6, 'octet_length')):
        p('Function', 0, r, r + 3, ('func', fn, 1, 1, 0))
        p('Copy', r + 3, r)
    p('ResultRow', 1, 6)
    p.label('end')
    p('Halt')
    one(p)

    # deletes with their index entries; IdxDelete of what isn't there
    p = writer()
    table_cur(p, 0, troot, True)
    index_cur(p, 1, iroot, True, nkey=2)
    p.int(9, 0)
    p('Rewind', 0, 'end')
    p.label('loop')
    p('AddImm', 9, 1)
    p.int(10, 3)
    p('Remainder', 10, 9, 11)
    p('IfNot', 11, 'keep')
    p('Goto', 0, 'next')
    p.label('keep')
    p('Column', 0, 0, 1)
    p('Rowid', 0, 2)
    p('IdxDelete', 1, 1, 0, None, 2)
    p('Delete', 0, 1, 0, None, 2)       # counted, the position saved
    p.label('next')
    p('Next', 0, 'loop')
    p.label('end')
    p('ResultRow', 9, 1)
    p('Halt')
    one(p)
    sc('H', name)
    p = writer()
    index_cur(p, 1, iroot, True)
    p.value(1, 'not there')
    p.int(2, 1)
    p('IdxDelete', 1, 1, 0, ('idx', [0, -1], ('t', 0, -1, 1, [('a', 66, 3, 0)])), 2)
    p('Halt')
    one(p)

    # temporary trees: ephemeral, duplicates, reopen, reset, automatic index
    p = Prog(cursors=8, mem=60)
    p('OpenEphemeral', 0, 2, 0, key('BINARY', 'BINARY'))
    p('OpenEphemeral', 1, 2)
    p('OpenDup', 2, 1)
    p('OpenAutoindex', 3, 2, 0, key('NOCASE', 'rev'))
    p('OpenEphemeral', 4, 1, 0, key(('BINARY', 1)), 8)     # unordered
    for i in range(300):
        p.value(1, R.choice(('a', 'A', 'b', 'c', None, 3, 2.5)) if i % 4 else 'n%d' % i)
        p.value(2, R.randrange(20))
        p('MakeRecord', 1, 2, 3)
        p('IdxInsert', 0, 3, 1, ('i', 2))
        p('IdxInsert', 3, 3)
        p('IdxInsert', 4, 3)
        p('NewRowid', 1, 4)
        p('Insert', 1, 3, 4, None, 0x08 if i % 2 else 0)
        if i % 50 == 0:
            p('Sequence', 1, 5)
            p.int(6, 1)
            p('SequenceTest', 2, 'q%d' % i)
            p.int(6, 0)
            p.label('q%d' % i)
            p('ResultRow', 5, 2)
    for cur in (0, 2, 3, 4):
        p('Count', cur, 7, 0)
        p('ResultRow', 7, 1)
        p('Rewind', cur, 'e%d' % cur)
        p.label('l%d' % cur)
        p('Column', cur, 0, 8)
        p('Column', cur, 1, 9)
        p('ResultRow', 8, 2)
        p('Next', cur, 'l%d' % cur)
        p.label('e%d' % cur)
    p('ResetSorter', 0)
    p('ResetSorter', 1)
    for cur in (0, 2):
        p.int(7, 1)
        p('NullRow', cur)               # only a cursor on no row may be asked
        p('IfEmpty', cur, 'z%d' % cur)
        p.int(7, 0)
        p.label('z%d' % cur)
        p('ResultRow', 7, 1)
    p('OpenEphemeral', 0, 2, 0, key('BINARY', 'BINARY'))    # opened again: emptied
    p('MakeRecord', 1, 2, 3)
    p('IdxInsert', 0, 3)
    p('Count', 0, 7, 0)
    p('ResultRow', 7, 1)
    p('CursorLock', 1)
    p('CursorUnlock', 1)
    p('Close', 2)
    p('Close', 7)
    p('Halt')
    one(p, rows=5000, regs=False)

    # ReopenIdx: the same tree is kept, another opens anew
    p = reader()
    index_cur(p, 1, iroot)
    for i in range(3):
        p('ReopenIdx', 1, iroot, 0, key('BINARY', 'BINARY'), 0x02)
        p.value(1, 'k%03d' % (10 + i))
        p('SeekGE', 1, 'n%d' % i, 1, ('i', 1))
        p('IdxGT', 1, 'n%d' % i, 1, ('i', 1))     # the hint of 0x02: equal keys only
        p('IdxRowid', 1, 2)
        p('ResultRow', 2, 1)
        p.label('n%d' % i)
    p('Halt')
    one(p)

    # integrity check over all trees, and a root that is not one
    for roots in ([1, troot, iroot, copy], [troot], [troot, iroot, 9999], [0, troot]):
        p = reader()
        p.int(1, len(roots) - 1 and 100)
        p('IntegrityCk', 1, len(roots), 3, ('ai', [len(roots)] + roots), 0)
        p('ResultRow', 1, 2 + len(roots))
        p('Halt')
        one(p)

    # TypeCheck of a STRICT table
    types = {'ANY': (65, 1), 'BLOB': (65, 2), 'INT': (68, 3), 'INTEGER': (68, 4), 'REAL': (69, 5),
             'TEXT': (66, 6)}
    cols = [('c%d' % i, types[t][0], types[t][1], 0) for i, t in enumerate(types)]
    tab = ('strict', 0x10000, -1, len(cols), cols)
    good = {'ANY': [None, 1, 'x'], 'BLOB': [None, b'1'], 'INT': [None, 1, '12', 3.0],
            'INTEGER': [None, -1, '12'], 'REAL': [None, 1, 2.5, '1e3', 140737488355328, 1 << 40],
            'TEXT': [None, 'x', 5, 2.5]}
    for i in range(80):
        row = [R.choice(good[t]) if R.random() < 0.9 else R.choice(VALUES) for t in types]
        p = Prog(mem=20, abort=1)
        for k, v in enumerate(row):
            p.value(1 + k, v)
        p('TypeCheck', 1, len(cols), 0, ('tab', tab))
        p('ResultRow', 1, len(cols))
        p('Halt')
        sc.run(p, d=1)

    # schema changes without a schema: cookies, expiry, dropping what isn't there, locks
    p = writer()
    p('ReadCookie', 0, 1, 6)
    p('AddImm', 1, 5)
    p('SetCookie', 0, 6, 77)
    p('ReadCookie', 0, 2, 6)
    p('ResultRow', 1, 2)
    p('DropTable', 0, 0, 0, ('s', 'nothing'))
    p('DbLock')
    p('NoWriter', troot, 0)
    p.int(3, 0)                          # the count of rows is added to it
    p('Clear', copy, 0, 3)
    p('Destroy', copy, 4, 0)
    p('ResultRow', 3, 2)
    p('Halt')
    one(p)
    p = writer()
    p('Clear', troot, 0, -1)
    p.int(1, 0)
    p('Clear', iroot, 0, 1)
    p('ResultRow', 1, 1)
    p('Halt')
    one(p)
    sc('H', name)
    for p2 in (0, 1):
        p = Prog(mem=8)
        p('Expire', 1, p2)
        p.int(1, 1)
        p('ResultRow', 1, 1)
        p('Halt')
        p.load(sc, 0, 1)
        sc('G', 0, 10)
        sc('R', 0)
        sc('G', 0, 10)
        sc('F', 0)
        p = Prog(mem=8)
        p.int(1, 1)
        p('ResultRow', 1, 1)
        p('ResultRow', 1, 1)
        p('Halt')
        p.load(sc, 2, 1)
        sc('G', 2, 1)
        q = Prog(mem=8)
        q('Expire', 0, p2)
        q('Halt')
        sc.run(q, s=0, d=1)
        sc('G', 2, 10)
        sc('R', 2)
        sc('G', 2, 10)
        sc('F', 2)
    sc('X', 1, 0)

    # auto-vacuum: pages move to the front one at a time
    name = DIR + 'v.db'
    sc('O', 2, name, 512, 0, 2, 10)
    p = Prog(cursors=2, mem=20, multi=1)
    p('Transaction', 0, 1)
    p('CreateBtree', 0, 1, 1)
    p('CreateBtree', 0, 2, 1)
    p('OpenWrite', 0, 1, 0, ('i', 1), P2ISREG)
    p('OpenWrite', 1, 2, 0, ('i', 1), P2ISREG)
    for i in range(1, 40):
        p.value(3, b'v' * (i * 37 % 900))
        p('MakeRecord', 3, 1, 4)
        p.int(5, i)
        p('Insert', i & 1, 4, 5)
    p('Close', 0)
    p('Close', 1)
    p('ResultRow', 1, 2)
    p('Halt')
    out = sc.run(p, d=2)
    first, second = ints(out)
    p = Prog(mem=20, multi=1)
    p('Transaction', 0, 1)
    p('Destroy', first, 1, 0)
    p('ResultRow', 1, 1)
    p.int(2, 0)
    p.label('loop')
    p('IncrVacuum', 0, 'done')
    p('AddImm', 2, 1)
    p('Goto', 0, 'loop')
    p.label('done')
    p('ResultRow', 2, 1)
    p('Pagecount', 0, 3)
    p('MaxPgcnt', 0, 4, 1000)
    p('ResultRow', 3, 2)
    p('Halt')
    sc.run(p, d=2)
    sc('H', name)
    # JournalMode, the page limit, a schema cookie that does not match
    for mode in (3, 2, 4, 1, -1, 0):       # 5 (WAL) has no name in this build
        p = Prog(mem=10)
        p('JournalMode', 0, 1, mode)
        p('ResultRow', 1, 1)
        p('Halt')
        sc.run(p, d=2)
    for cookie in (0, 5):
        p = Prog(mem=10)
        p('Transaction', 0, 0, cookie, ('i', 0), 1)
        p.int(1, 1)
        p('ResultRow', 1, 1)
        p('Halt')
        sc.run(p, d=2)
    # filters
    for i in range(20):
        p = Prog(mem=40)
        p('Blob', R.choice((1, 16, 1000)), 1)
        kept = []
        for k in range(R.randrange(1, 15)):
            vals = [R.choice((1, 2, 1000, 'a', 'b', 2.0, 2.5, None, b'x')) for _ in range(2)]
            p.value(2, vals[0])
            p.value(3, vals[1])
            p('FilterAdd', 1, 0, 2, ('i', 2))
            kept.append(vals)
        for k in range(20):
            vals = R.choice(kept) if k % 2 else \
                [R.choice((1, 3, 1000, 'a', 'c', 2.0, None)) for _ in range(2)]
            p.value(2, vals[0])
            p.value(3, vals[1])
            p.int(4, 1)
            p('Filter', 1, 'f%d' % k, 2, ('i', 2))
            p.int(4, 0)
            p.label('f%d' % k)
            p('ResultRow', 4, 1)
        p('Halt')
        sc.run(p, d=2)
    # row sets
    for i in range(15):
        p = Prog(mem=20)
        p('Null', 0, 1)
        for k in range(R.randrange(0, 60)):
            p.int(2, R.choice((R.randrange(30), -1 << 40, 1 << 40)))
            p('RowSetAdd', 1, 2)
        if i % 2:
            p.label('read')
            p('RowSetRead', 1, 'end', 3)
            p('ResultRow', 3, 1)
            p('Goto', 0, 'read')
            p.label('end')
        else:
            batch = 0
            for k in range(60):
                if k % 15 == 14:
                    batch += 1
                p.int(2, R.randrange(40))
                p.int(4, 1)
                p('RowSetTest', 1, 't%d' % k, 2, ('i', batch if k < 45 else -1))
                p.int(4, 0)
                p.label('t%d' % k)
                p('ResultRow', 4, 1)
        p('Halt')
        sc.run(p, d=2)
    # foreign key counters
    for deferred, incr, check in itertools.product((0, 1), (-1, 0, 1, 2), (False, True)):
        p = Prog(mem=10, abort=1)
        p('Transaction', 0, 1)          # only a writer may leave a count behind
        p('FkCounter', deferred, incr)
        p.int(1, 1)
        p('FkIfZero', deferred, 'zero')
        p.int(1, 0)
        p.label('zero')
        p('ResultRow', 1, 1)
        if check:
            p('FkCheck')
        p('Halt')
        sc.run(p, d=2)
    sc('X', 2, 0)
    sc('TRACE', 0)
    # OP_Program: a sub-program with parameters, Once, recursion, RAISE(IGNORE), depth
    sub = Prog(mem=10, cursors=0)
    sub('Param', 0, 1)
    sub('Param', 1, 2)
    sub('Once', 0, 'twice')
    sub.int(3, 100)
    sub.label('twice')
    sub('Add', 1, 2, 4)
    sub('ResultRow', 4, 1)
    sub('Halt')
    p = Prog(mem=20)
    p.int(1, 10)
    p.int(2, 20)
    p.int(3, 3)
    p.label('loop')
    n = p('Program', 1, 'ign', 8, None)
    p('AddImm', 1, 1)
    p.label('ign')
    p('DecrJumpZero', 3, 'out')
    p('Goto', 0, 'loop')
    p.label('out')
    p('ResultRow', 1, 1)
    p('Halt')
    p.subs[n] = (sub, 10, 0, 1)
    sc.run(p, d=0)
    for action, depth in itertools.product((4, 2), (3, 2000)):
        sub = Prog(mem=10, abort=1)
        sub('Param', 0, 1)
        sub.int(2, depth)
        sub('Ge', 2, 'stop', 1)
        sub('Param', 0, 3)
        again = sub('Program', 1, 'end', 4, None)
        sub.label('end')
        sub('Halt', 0, 0)
        sub.label('stop')
        sub('Halt', 1 if action == 2 else 0, action, 0, ('s', 'raised') if action == 2 else None)
        p = Prog(mem=20, abort=1)
        p.int(1, 0)
        p.label('loop')
        n = p('Program', 1, 'skip', 8, None)
        p.int(2, 7)
        p('ResultRow', 2, 1)
        p.label('skip')
        p('AddImm', 1, 1)
        p.int(3, 2)
        p('Lt', 3, 'loop', 1)
        p('Halt')
        # the sub-program has its own frame: it passes r1+1 on through its own register 1
        sub.ops[0] = ['Param', 0, 1, 0, None, 0]
        sub.ops.insert(1, ['AddImm', 1, 1, 0, None, 0])
        for k in sub.labels:
            sub.labels[k] += 1
        again += 1
        sub.ops[again - 2] = ['SCopy', 1, 3, 0, None, 0]
        p.subs[n] = (sub, 10, 0, 7)
        p.selfs.append((n, again))
        p.load(sc, 0, 0)
        sc('G', 0, 10)
        sc('R', 0)
        sc('F', 0)


# ---------------------------------------------------------------- cells and records

def mem_words(v):
    if v is None:
        return ['n']
    if isinstance(v, int):
        return ['i', v]
    if isinstance(v, float):
        return ['r', Y.bits(v)]
    if isinstance(v, str):
        return ['t', Y.hexs(v)]
    if isinstance(v, tuple):
        return ['z', v[1]]
    return ['b', Y.hexs(v)]


def varint(v):
    v &= (1 << 64) - 1
    if v >> 56:
        out, v = [v & 255], v >> 8
        for _ in range(8):
            out.append((v & 127) | 128)
            v >>= 7
        return bytes(out[::-1])
    out = [v & 127]
    v >>= 7
    while v:
        out.append((v & 127) | 128)
        v >>= 7
    return bytes(out[::-1])


def field(v, R):
    """Serial type and body of one value; integers sometimes wider than needed."""
    if v is None:
        return 0, b''
    if isinstance(v, float):
        return 7, struct.pack('>d', v)
    if isinstance(v, int):
        if v in (0, 1) and R.random() < 0.6:
            return 8 + v, b''
        sizes = [(t, n) for t, n in ((1, 1), (2, 2), (3, 3), (4, 4), (5, 6), (6, 8))
                 if -(1 << (8 * n - 1)) <= v < 1 << (8 * n - 1)]
        t, n = sizes[0] if R.random() < 0.8 else R.choice(sizes)
        return t, v.to_bytes(n, 'big', signed=True)
    if isinstance(v, str):
        return 13 + 2 * len(v.encode()), v.encode()
    if isinstance(v, tuple):
        return 12 + 2 * v[1], bytes(v[1])
    return 12 + 2 * len(v), v


def record(values, R):
    fields = [field(v, R) for v in values]
    head = b''.join(varint(t) for t, _ in fields)
    size = len(head) + 1
    while size != len(head) + len(varint(size)):
        size = len(head) + len(varint(size))
    return varint(size) + head + b''.join(b for _, b in fields)


def damage(rec, R):
    b = bytearray(rec)
    kind = R.randrange(9)
    if kind == 0 and b:                                 # one byte
        b[R.randrange(len(b))] = R.randrange(256)
    elif kind == 1:                                     # cut short
        del b[R.randrange(len(b) + 1):]
    elif kind == 2 and b:                               # the header size lies
        b[0] = R.choice((0, 1, 2, 3, 0x7f, len(b) % 128, (len(b) + 1) % 128))
    elif kind == 3 and len(b) > 1:                      # a reserved serial type
        b[1] = R.choice((10, 11))
    elif kind == 4:                                     # a huge serial type
        b[1:2] = R.choice((varint(1 << 31), varint((1 << 32) - 1), varint(1 << 40),
                           b'\x8f\xff\xff\xff', b'\xff' * 9))
    elif kind == 5:                                     # a header size of two or more bytes
        b[0:1] = R.choice((varint(200), varint(1 << 20), b'\x80\x02', b'\xff' * 9))
    elif kind == 6:                                     # noise
        b = bytearray(R.randrange(256) for _ in range(R.randrange(1, 40)))
    elif kind == 7 and len(b) > 1:                      # two bytes
        for _ in range(2):
            b[R.randrange(len(b))] ^= 1 << R.randrange(8)
    else:                                               # something behind it
        b += bytes(R.randrange(256) for _ in range(R.randrange(1, 20)))
    return bytes(b)


def group_mem(run):
    a = run.a
    R = random.Random(a.seed)
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)
    sc('MINIT', 3)
    sc('MEND')
    sc('X', 3, 0)
    sc('MEMBASE')
    setup(sc, 0)
    sc('MINIT', 0)
    affs = (64, BLOB_A, TEXT_A, NUMERIC_A, INTEGER_A, REAL_A, FLEXNUM_A)
    fns = [('str', 0), ('str', 1), ('int', 0), ('real', 0), ('num', 0), ('intaff', 0),
           ('intaff', 1), ('getint', 0), ('getreal', 0), ('getbool', 0), ('getbool', 1),
           ('writeable', 0), ('nulterm', 0), ('toobig', 0), ('vtext', 0),
           ('vblob', 0), ('vbytes', 0), ('vint', 0), ('vint64', 0), ('vdouble', 0),
           ('vtype', 0), ('vnumtype', 0), ('vdup', 0), ('release', 0)]
    fns += [('cast', x) for x in affs[1:-1]] + [('aff', x) for x in affs]
    for v in VALUES:
        for fn, arg in fns:
            sc('M', 0, 0, *mem_words(v))
            sc('MF', 0, fn, arg)
    sc('SAY', 'one')
    # chains of conversions on one cell, static and copied text among them
    for _ in range(a.count or 700):
        v = R.choice(VALUES)
        words = mem_words(v)
        if words[0] == 't' and R.random() < 0.4:
            words[0] = 'T'
        sc('M', 0, 0, *words)
        for _ in range(R.randint(2, 7)):
            x = R.random()
            if x < 0.15:
                i, j = R.sample(range(3), 2)
                if x < 0.05:
                    sc('M', 0, j, *mem_words(R.choice(VALUES)))
                    sc('MCP', i, j, 0)
                elif x < 0.1:
                    sc('MCP', i, j, 1)
                    sc('MF', i, 'writeable', 0)     # the copy must own its text before
                    sc('MF', i, R.choice(('str', 'vtext')), 0)
                    sc('MD', j)                     # the source changes
                else:
                    sc('MCP', i, j, 2)
            else:
                fn, arg = R.choice(fns)
                sc('MF', 0, fn, arg)
    sc('SAY', 'chains')
    for i in range(3):
        sc('M', 0, i, 'n')
    pool = VALUES + [1.0, 2 ** 63 * 1.0, 'abc', 'ABC', 'abd', b'abc']
    for _ in range(a.count or 2500):
        x, z = R.choice(pool), R.choice(pool)
        sc('M', 0, 1, *mem_words(x))
        sc('M', 0, 2, *mem_words(z))
        if R.random() < 0.3:
            sc('MF', 1, R.choice(('real', 'num', 'int', 'str')), 0)
        sc('MC', 0, 1, 2, R.choice(('-',) + COLLS))
    sc('SAY', 'compare')
    records(sc, R, a.count or 6000)
    sc('MEND')
    sc('X', 0, 0)
    sc('MEM')
    run.vm(y, sc.lines, {}, [], a.seconds)


def records(sc, R, count):
    small = [None, 0, 1, -1, 5, 127, 128, -129, 70000, 1 << 40, -(1 << 62), 1.5, -0.0, 5.0, INF,
             '', 'a', 'A', 'ab', 'abc', 'abc ', 'b', 'x' * 70, 'é', b'', b'a', b'ab', ('z', 0),
             ('z', 9)]
    for i in range(count):
        nall = R.randint(1, 5) if i % 7 else R.randint(12, 16)
        nkey = R.randint(1, nall)
        colls = [(R.choice(COLLS), R.choice((0, 0, 0, 1, 2, 3))) for _ in range(nall)]
        base = [R.choice(small) for _ in range(R.randint(1, nall))]
        if i % 3 == 0:
            base[0] = R.choice((0, 1, 5, 127, 70000, -1, 1 << 40))     # the integer shortcut
        elif i % 3 == 1:
            base[0] = R.choice(('a', 'ab', 'abc', '', 'b', 'x' * 70))  # the text shortcut
        other = [v if R.random() < 0.6 else R.choice(small) for v in base]
        if R.random() < 0.3:
            other = other[:R.randrange(1, len(other) + 1)]
        if R.random() < 0.3:
            other += [R.choice(small)]
        rec_b, rec_a = record(base, R), record(other, R)
        x = R.random()
        if x < 0.3:
            rec_a = damage(rec_a, R)
        elif x < 0.34:
            rec_a = damage(damage(rec_a, R), R)
        words = [nkey, nall] + [w for f in colls for w in f]
        sc('CMP', 0, *words, Y.hexs(rec_b), Y.hexs(rec_a or b'\x00'),
           R.choice((-1, 0, 1)), R.choice((0, 0, 1, 2)))
        if i % 3 == 0:
            sc('UNP', 0, *words, Y.hexs(damage(rec_b, R) or b'\x00'))


# ---------------------------------------------------------------- the sorter

def sort_prog(R, nrec, nkey, nfield, colls, width, comparer, reset):
    """Fill a sorter, sort, read it back through a pseudo cursor. The ResultRow before the
    first insert gives the script the place to set the sorter's limits (PMA)."""
    p = Prog(cursors=3, mem=30)
    p('SorterOpen', 0, nfield, 0, ('k', nkey, colls))
    p('OpenPseudo', 1, 20, nfield)
    p.int(1, 0)
    p('ResultRow', 1, 1)
    for round_ in range(2 if reset else 1):
        for i in range(nrec):
            for k in range(nfield):
                if k < nkey:
                    v = R.choice((None, R.randrange(-50, 50), R.randrange(-1 << 40, 1 << 40),
                                  'k%05d' % R.randrange(3000), 'K%d' % R.randrange(30),
                                  R.random() * 100, b'\x00' * R.randrange(4), 'w' * R.randrange(9)))
                    if width == 'int':
                        v = R.randrange(-300, 300)
                    elif width == 'text':
                        v = 't%06d' % R.randrange(100000)
                else:
                    v = b'p' * R.randrange(0, width if isinstance(width, int) else 30)
                p.value(2 + k, v)
            p('MakeRecord', 2, nfield, 10)
            p('SorterInsert', 0, 10)
        if comparer:                    # the record before the first: all NULLs
            p('Null', 0, 2, 1 + nfield)
            p('MakeRecord', 2, nfield, 21)
        p('SorterSort', 0, 'none%d' % round_)
        p.label('loop%d' % round_)
        p('SorterData', 0, 20, 1)
        for k in range(nfield):
            p('Column', 1, k, 2 + k)
        if comparer:
            p.int(15, 1)
            p('SorterCompare', 0, 'ne%d' % round_, 21, ('i', nkey))
            p.int(15, 0)
            p.label('ne%d' % round_)
            p('ResultRow', 15, 1)
            p('Copy', 20, 21)
        p('ResultRow', 2, nfield)
        p('SorterNext', 0, 'loop%d' % round_)
        p.label('none%d' % round_)
        p.int(1, 100 + round_)
        p('ResultRow', 1, 1)
        if reset and not round_:
            p('ResetSorter', 0)
    p('Halt')
    return p


def group_sorter(run):
    a = run.a
    R = random.Random(a.seed)
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)
    sc('X', 3, 0)
    sc('MEMBASE')
    setup(sc, 0, name=DIR + 's.db', page=1024)
    sc('TRACE', 1)
    # records, key fields, fields, width of the rest, PMA smallest and largest (0: all in
    # memory), a bulk buffer
    cases = [(0, 1, 2, 20, 0, 0, 0), (1, 1, 2, 20, 0, 0, 0), (2, 1, 2, 20, 0, 0, 0),
             (500, 2, 3, 40, 0, 0, 0), (700, 1, 2, 'int', 0, 0, 0), (700, 1, 2, 'text', 0, 0, 0),
             (0, 1, 2, 20, 4096, 4096, 0),
             (300, 1, 2, 40, 2048, 4096, 0),         # a few runs
             (300, 1, 2, 40, 2048, 4096, 1024),
             (600, 2, 3, 200, 1024, 2048, 1024),     # more than 16: two levels of merging
             (900, 1, 3, 'int', 512, 700, 0),
             (900, 1, 3, 'text', 512, 700, 4096),
             (80, 1, 2, 5000, 1000, 9000, 1024),     # records larger than the limits
             (400, 2, 3, 100, 100000, 200000, 1024)]
    for i in range(a.count or 14):
        cases.append((R.randrange(0, 500), R.randint(1, 3), R.randint(3, 5),
                      R.choice((10, 100, 900)), R.choice((0, 256, 1024, 8192)), 0,
                      R.choice((0, 1024))))
    for i, (n, nkey, nfield, width, mn, mx, bulk) in enumerate(cases):
        if mn and not mx:
            mx = mn * R.randint(1, 4)
        colls = [(R.choice(('-', 'BINARY', 'NOCASE', 'rev')) if i > 3 else 'BINARY',
                  R.choice((0, 0, 1, 2, 3)) if i > 3 else 0) for _ in range(nfield)]
        sc('SAY', 'case%d' % i)
        sc('TRACE', int(n < 400))
        p = sort_prog(R, n, nkey, nfield, colls, width, i % 3 == 0, i % 4 == 1)
        p.load(sc, 0, 0)
        sc('G', 0, 1)
        if mx:
            sc('PMA', 0, 0, mn, mx, bulk)
        sc('G', 0, 5000)
        sc('R', 0)
        if i % 5 == 0:                      # left unfinished: reset and finalize must clean up
            sc('G', 0, 1)
            if mx:
                sc('PMA', 0, 0, mn, mx, bulk)
            sc('G', 0, R.randrange(2, 30))
            sc('R', 0)
        sc('F', 0)
    sc('X', 0, 0)
    sc('MEM')
    run.vm(y, sc.lines, {}, [], a.seconds)


from vdbetxn import group_txn, group_api, group_random                     # noqa: E402

GROUPS = dict(ops=group_ops, mem=group_mem, sorter=group_sorter, txn=group_txn, api=group_api,
              random=group_random)

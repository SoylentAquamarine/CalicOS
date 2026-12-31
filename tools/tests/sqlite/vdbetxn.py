#!/usr/bin/env python3
"""vdbe.py's groups txn (transactions and failures), api and random."""
import os, random, sqlite3

import step10 as S
import vdbeyard as Y
from vdbe import Prog, Script, key, DIR, WORK
from vdbegroups import VALUES, BINOPS, CMPOPS, COLLS, setup, mem_words

OE_ROLLBACK, OE_ABORT, OE_FAIL, OE_IGNORE = 1, 2, 3, 4
NCHANGE, LASTROWID = 0x01, 0x20
LIMIT_LENGTH, LIMIT_VDBE_OP = 0, 5
INTARR = lambda x: ('ai', [len(x)] + x)


def ints(out):
    row = next(x for x in out if x.startswith('row'))      # lines of the VFS may come first
    return [int(x[1:]) for x in row.split()[1:]]


# ---------------------------------------------------------------- small statements

def create(sc, d, kinds=(1, 2)):
    p = Prog(mem=20, multi=1)
    p('Transaction', 0, 1)
    for i, kind in enumerate(kinds):
        p('CreateBtree', 0, 1 + i, kind)
    p('ResultRow', 1, len(kinds))
    p('Halt')
    return ints(sc.run(p, d=d))


def p_auto(commit, rollback):
    p = Prog(mem=4)
    p('AutoCommit', commit, rollback)
    p('Halt')
    return p


def p_savepoint(op, name):
    p = Prog(mem=4)
    p('Savepoint', op, 0, 0, ('s', name))
    p('Halt')
    return p


TAB = ('t', 0, -1, 2, [('a', 66, 3, 0), ('b', 65, 2, 0)])


def p_insert(root, n, seed, fail=-1, action=OE_ABORT, hook=False, width=300):
    """n rows with NewRowid; after row `fail` a Halt with a constraint error."""
    R = random.Random(seed)
    p = Prog(cursors=1, mem=20, multi=1, abort=1)
    p('Transaction', 0, 1)
    p('OpenWrite', 0, root, 0, ('i', 2))
    for i in range(n):
        p.value(1, 'row %d of %d' % (i, seed))
        p.value(2, b'z' * R.randrange(width))
        p('NewRowid', 0, 3, 0)
        p('MakeRecord', 1, 2, 4)
        p('Insert', 0, 4, 3, ('tab', TAB) if hook else None, NCHANGE | LASTROWID)
        if i == fail:
            p('Halt', 19, action, 0, ('s', 't.a'), 2)
    p('Halt')
    return p


def p_delete(root, lo, count, hook=False):
    p = Prog(cursors=1, mem=20, multi=1, abort=1)
    p('Transaction', 0, 1)
    p('OpenWrite', 0, root, 0, ('i', 2))
    p.int(1, lo)
    p.int(2, count)
    p('SeekGE', 0, 'end', 1)
    p.label('loop')
    p('Delete', 0, 1, 0, ('tab', TAB) if hook else None, 2 if not hook else 0)
    p('DecrJumpZero', 2, 'end')
    p('Next', 0, 'loop')
    p.label('end')
    p('Halt')
    return p


def p_scan(root, write=False, mem=20):
    p = Prog(cursors=1, mem=mem, cols=('id', 'a', 'len'))
    p('Transaction', 0, int(write))
    p('OpenWrite' if write else 'OpenRead', 0, root, 0, ('i', 2))
    p('Rewind', 0, 'end')
    p.label('loop')
    p('Rowid', 0, 1)
    p('Column', 0, 0, 2)
    p('Column', 0, 1, 4, None, 0x40)        # the content isn't read: only its length is used
    p('Function', 0, 4, 3, ('func', 'length', 1, 1, 0))
    p('ResultRow', 1, 3)
    p('Next', 0, 'loop')
    p.label('end')
    p('Halt')
    return p


def p_count(root):
    p = Prog(cursors=1, mem=8)
    p('Transaction', 0, 0)
    p('OpenRead', 0, root, 0, ('i', 2))
    p('Count', 0, 1)
    p('ResultRow', 1, 1)
    p('Halt')
    return p


class Sequence:
    """Random statements in one connection: transactions, savepoints, readers left open."""
    READERS = 4

    def __init__(self, sc, R, d, root, path, hook):
        self.sc, self.R, self.d, self.root, self.path, self.hook = sc, R, d, root, path, hook
        self.readers = {}                       # slot: True

    def stmt(self, p, rows=50):
        sc = self.sc
        p.load(sc, 0, self.d)
        out = sc('G', 0, rows)
        sc('INF', 0)
        sc('F', 0)
        return out

    def step(self):
        R, sc = self.R, self.sc
        x = R.random()
        if x < 0.07:
            self.stmt(p_auto(0, 0))
        elif x < 0.14:
            self.stmt(p_auto(1, 0))
        elif x < 0.18:
            self.stmt(p_auto(1, 1))
        elif x < 0.40:
            self.stmt(p_savepoint(R.choice((0, 0, 1, 1, 2, 2)), R.choice(('a', 'b', 'c', 'B'))))
        elif x < 0.55:
            n = R.randrange(1, 30)
            fail = R.randrange(n) if R.random() < 0.4 else -1
            self.stmt(p_insert(self.root, n, R.randrange(1000), fail,
                               R.choice((OE_ROLLBACK, OE_ABORT, OE_ABORT, OE_FAIL)), self.hook,
                               R.choice((20, 300, 1500))))
        elif x < 0.63:
            self.stmt(p_delete(self.root, R.randrange(200), R.randrange(1, 40), self.hook))
        elif x < 0.73:
            free = [s for s in range(1, self.READERS + 1) if s not in self.readers]
            if free:
                s = R.choice(free)
                p_scan(self.root, write=R.random() < 0.15).load(sc, s, self.d)
                self.readers[s] = True
                sc('G', s, R.randrange(1, 4))
        elif x < 0.83 and self.readers:
            s = R.choice(sorted(self.readers))
            sc('G', s, R.randrange(1, 12))
        elif x < 0.90 and self.readers:
            s = R.choice(sorted(self.readers))
            y = R.random()
            if y < 0.4:
                sc('R', s)
                sc('G', s, 2)
            else:
                sc('F', s)
                del self.readers[s]
        elif x < 0.94:
            sc('DBINFO', self.d)
        elif x < 0.97:
            sc('H', self.path)
        else:
            self.stmt(p_count(self.root))

    def end(self):
        for s in sorted(self.readers):
            self.sc('F', s)
        self.readers = {}
        self.stmt(p_scan(self.root), 5000)
        self.sc('DBINFO', self.d)


def group_txn(run):
    a = run.a
    R = random.Random(a.seed)
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)
    sc('X', 3, 0)
    sc('MEMBASE')
    sc('TRACE', 1)
    files = []
    # random sequences: page size, journal mode, auto-vacuum, hooks
    configs = [(512, 0, 0, False), (512, 1, 0, True), (1024, 3, 1, False), (512, 4, 0, False),
               (4096, 0, 2, True), (512, 2, 0, False), (512, 0, 0, False), (1024, 0, 1, True)]
    for i, (page, mode, vacuum, hook) in enumerate(configs):
        path = DIR + 't%d.db' % i
        sc('SAY', 'seq%d' % i)
        sc('O', 0, path, page, mode, vacuum, R.choice((10, 100)))
        sc('FUNCS', 0)
        if hook:
            sc('HOOKS', 0, 0)
        root = create(sc, 0)[0]
        s = Sequence(sc, R, 0, root, path, hook)
        for _ in range(a.count or 140):
            s.step()
        if hook:                                    # a commit hook that says no
            sc('HOOKS', 0, 1)
            s.stmt(p_insert(root, 3, 1, hook=True))
            s.stmt(p_auto(0, 0))
            s.stmt(p_insert(root, 3, 2, hook=True))
            s.stmt(p_auto(1, 0))
            sc('HOOKS', 0, 0)
        s.end()
        sc('X', 0, 0)
        sc('H', path)
        files.append(path)

    # two connections on one file
    path = DIR + 'two.db'
    sc('O', 0, path, 512, 0, 0, 10)
    sc('O', 1, path, 512, 0, 0, 10)
    root = create(sc, 0)[0]
    two = [Sequence(sc, R, d, root, path, False) for d in (0, 1)]
    for s, base in zip(two, (1, 5)):
        s.READERS = base + 3
        s.readers = {}
    for i in range(a.count or 200):
        k = R.randrange(2)
        s = two[k]
        # slots 1..4 for the first connection, 5..8 for the second
        x = R.random()
        if x < 0.2:
            free = [n for n in range(1 + 4 * k, 5 + 4 * k) if n not in s.readers]
            if free:
                n = R.choice(free)
                p_scan(root, write=R.random() < 0.3).load(sc, n, k)
                s.readers[n] = True
                sc('G', n, R.randrange(1, 4))
        elif x < 0.3 and s.readers:
            n = R.choice(sorted(s.readers))
            sc('F', n)
            del s.readers[n]
        elif x < 0.4:
            s.stmt(p_auto(*R.choice(((0, 0), (1, 0), (1, 1)))))
        else:
            s.stmt(p_insert(root, R.randrange(1, 12), i)) if x < 0.75 else \
                s.stmt(p_delete(root, R.randrange(100), 5))
    for s in two:
        for n in sorted(s.readers):
            sc('F', n)
    two[0].stmt(p_auto(1, 1))
    two[1].stmt(p_auto(1, 1))
    two[0].stmt(p_scan(root), 5000)
    sc('X', 1, 0)
    sc('X', 0, 0)
    files.append(path)

    # a write that fails in the middle of a program, and of its commit
    path = DIR + 'die.db'
    sc('O', 0, path, 512, 0, 0, 10)
    root = create(sc, 0)[0]
    s = Sequence(sc, R, 0, root, path, False)
    s.stmt(p_insert(root, 40, 1))
    for n in range(0, a.count or 36):
        sc('DIE', n, n % 2)
        inside = n % 3 == 0
        if inside:
            s.stmt(p_auto(0, 0))
            s.stmt(p_savepoint(0, 'x'))
        s.stmt(p_insert(root, 25, n, width=900) if n % 4 else p_delete(root, 1, 30))
        if inside:
            s.stmt(p_savepoint(1, 'x'))
            s.stmt(p_auto(1, 0))
        sc('REVIVE')
        s.stmt(p_auto(1, 1))
        s.stmt(p_count(root))
        sc('H', path)
    s.stmt(p_scan(root), 5000)
    sc('X', 0, 0)
    files.append(path)

    # interrupt, the limits, a database that may not grow
    path = DIR + 'lim.db'
    sc('O', 0, path, 512, 0, 0, 10)
    sc('FUNCS', 0)
    root = create(sc, 0)[0]
    s = Sequence(sc, R, 0, root, path, False)
    s.stmt(p_insert(root, 30, 1))
    for i in range(4):
        p = p_scan(root, write=i % 2 == 1)
        p.load(sc, 1, 0)
        sc('G', 1, 3)
        sc('INTR', 0)
        sc('G', 1, 3)
        sc('R', 1)
        sc('G', 1, 3)
        sc('F', 1)
    for where in (0, 3):
        p = Prog(cursors=1, mem=20, multi=1, abort=1)
        p('Transaction', 0, 1)
        p('OpenWrite', 0, root, 0, ('i', 2))
        for k in range(8):
            p.value(1, 'x')
            p.value(2, 'y')
            p('NewRowid', 0, 3, 0)
            p('MakeRecord', 1, 2, 4)
            p('Insert', 0, 4, 3, None, NCHANGE)
            if k == where:
                p.int(5, 18)
                p.value(6, 'why')
                p('Function', 1, 5, 7, ('func', 'rs', -1, 2, 0))
        p('Halt')
        s.stmt(p_auto(0, 0))
        s.stmt(p)
        sc('DBINFO', 0)
        s.stmt(p_auto(1, 0))
        s.stmt(p_count(root))
    old = sc('LIM', 0, LIMIT_LENGTH, 1000)[0]
    for op in ('concat', 'string', 'record', 'zeroblob', 'blob', 'function', 'bind'):
        p = Prog(mem=20, nvar=1)
        p.value(1, 'a' * 600)
        p.value(2, 'b' * 600)
        if op == 'concat':
            p('Concat', 1, 2, 3)
        elif op == 'string':
            p.value(3, 'c' * 1200)
        elif op == 'record':
            p('MakeRecord', 1, 2, 3)
        elif op == 'zeroblob':
            p.value(4, ('z', 2000))
            p('Concat', 4, 1, 3)
        elif op == 'blob':
            p('Blob', 2000, 3)
        elif op == 'function':
            p.value(3, 2000)
            p('Function', 0, 3, 4, ('func', 'zeroblob', 1, 1, 0))
        else:
            p('Variable', 1, 3)
        p('ResultRow', 3, 1)
        p('Halt')
        p.load(sc, 1, 0)
        sc('B', 1, 1, 'text', Y.hexs('d' * 1500))
        sc('B', 1, 1, 'zero', 5000)
        sc('G', 1, 5)
        sc('R', 1)
        sc('F', 1)
    sc('LIM', 0, LIMIT_LENGTH, old)
    for limit in (12, 20, 0):
        p = Prog(mem=8)
        p('Transaction', 0, 0)
        p('MaxPgcnt', 0, 1, limit)
        p('ResultRow', 1, 1)
        p('Halt')
        s.stmt(p)
        s.stmt(p_insert(root, 25, 5, width=900))
        sc('DBINFO', 0)
        s.stmt(p_auto(0, 0))
        s.stmt(p_savepoint(0, 's'))
        s.stmt(p_insert(root, 25, 6, width=900))
        s.stmt(p_savepoint(2, 's'))
        s.stmt(p_auto(1, 0))
        s.stmt(p_count(root))
    sc('X', 0, 0)
    files.append(path)
    # close with statements open
    sc('O', 0, DIR + 'z.db', 512, 0, 0, 10)
    root = create(sc, 0)[0]
    s = Sequence(sc, R, 0, root, path, False)
    s.stmt(p_insert(root, 10, 1))
    for v2 in (0, 1):
        p_scan(root).load(sc, 1, 0)
        p_insert(root, 4, 9).load(sc, 2, 0)
        sc('G', 1, 2)
        sc('X', 0, v2)
        sc('G', 1, 2)
        sc('G', 2, 2)
        sc('F', 2)
        sc('F', 1)
    sc('MEM')
    damaged = damage_cases(run, sc, y, R, a.count or 30)
    initial = damaged
    sc('MEM')
    run.vm(y, sc.lines, initial, files, a.seconds)


def damage_cases(run, sc, y, R, count):
    """Files the host's SQLite made, then damaged: programs that read and change them."""
    initial = {}
    path = os.path.join(run.here, 'seed.db')
    for i in range(count):
        if os.path.exists(path):
            os.remove(path)
        h = sqlite3.connect(path)
        h.execute('pragma page_size=512')
        h.execute('create table t(a text, b blob)')
        h.execute('create index i on t(a)')
        with h:
            for k in range(R.randrange(5, 120)):
                h.execute('insert into t values(?,?)', ('k%03d' % R.randrange(80),
                                                        bytes(R.choice((5, 40, 700)))))
        root, iroot = [r[0] for r in h.execute('select rootpage from sqlite_schema order by name '
                                               'desc')]
        h.close()
        data = bytearray(open(path, 'rb').read())
        for _ in range(R.choice((1, 1, 1, 2, 4, 12))):
            page = R.randrange(1, len(data) // 512)
            off = R.choice((R.randrange(12), R.randrange(12, 60), R.randrange(512)))
            data[page * 512 + off] = R.choice((0, 1, 255, R.randrange(256)))
        name = DIR + 'm%d.db' % i
        y.files[name] = bytearray(data)
        initial[name] = bytes(data)
        sc('SAY', 'damaged%d' % i)
        sc('O', 0, name, 512, 0, 0, 50)
        stmts = [p_scan(root), p_count(root)]
        p = Prog(cursors=2, mem=20)
        p('Transaction', 0, 0)
        p('OpenRead', 0, iroot, 0, key('BINARY', 'BINARY'))
        p('OpenRead', 1, root, 0, ('i', 2))
        p('Rewind', 0, 'end')
        p.label('loop')
        p('Column', 0, 0, 1)
        p('IdxRowid', 0, 2)
        p('DeferredSeek', 0, 0, 1)
        p('Column', 1, 1, 4, None, 0x40)
        p('Function', 0, 4, 3, ('func', 'length', 1, 1, 0))
        p('ResultRow', 1, 3)
        p('Next', 0, 'loop')
        p.label('end')
        p('Halt')
        stmts.append(p)
        p = Prog(cursors=1, mem=20)
        p('Transaction', 0, 0)
        p('OpenRead', 0, iroot, 0, key('BINARY', 'BINARY'))
        for k in range(8):
            p.value(1, 'k%03d' % R.randrange(80))
            p(R.choice(('SeekGE', 'SeekGT', 'SeekLE', 'SeekLT')), 0, 'n%d' % k, 1, ('i', 1))
            p('IdxRowid', 0, 2)
            p('ResultRow', 1, 2)
            p.label('n%d' % k)
        p('Halt')
        stmts.append(p)
        p = Prog(mem=20)
        p('Transaction', 0, 0)
        p.int(1, 50)
        p('IntegrityCk', 1, 3, 3, ('ai', [3, 1, root, iroot]), 0)
        p('ResultRow', 1, 5)
        p('Halt')
        stmts.append(p)
        stmts.append(p_delete(root, R.randrange(20), R.randrange(1, 60)))
        stmts.append(p_insert(root, R.randrange(1, 40), i, width=900))
        stmts.append(p_scan(root))
        for p in stmts:
            p.load(sc, 0, 0)
            sc('G', 0, 400)
            sc('F', 0)
        sc('X', 0, 0)
        sc('H', name)
    return initial


# ---------------------------------------------------------------- the public functions

def result_prog(nvar, width=6):
    """Rows of mixed values, with parameters among them."""
    p = Prog(mem=20, nvar=nvar, cols=['c%d' % i for i in range(width)])
    p.int(10, 4)
    p.label('loop')
    p('Variable', 1, 1)
    p('Variable', 2, 2)
    p.value(3, '12.5e1abc')
    p.value(4, b'123')
    p('Copy', 10, 5)
    p('Variable', 3, 6)
    p('ResultRow', 1, width)
    p('DecrJumpZero', 10, 'end')
    p('Goto', 0, 'loop')
    p.label('end')
    p('Halt')
    return p


def bind_words(R):
    v = R.choice(VALUES)
    kinds = ['null', 'int', 'int64', 'double', 'text', 'textz', 'text64', 'blob', 'blob64', 'zero',
             'zero64', 'value']
    k = R.choice(kinds)
    if k == 'null':
        return [k]
    if k in ('int', 'int64'):
        return [k, R.choice((0, 1, -1, 2147483647, -2147483648,
                             9223372036854775807 if k == 'int64' else 77))]
    if k == 'double':
        return [k, Y.bits(R.choice((0.0, -0.0, 1.5, 1e300, float('inf'), float('nan'))))]
    if k in ('text', 'textz', 'text64'):
        return [k, Y.hexs(R.choice(('', 'abc', "it's", '12', ' 3.5 ', 'é' * 40, 'a\x00b')))]
    if k in ('blob', 'blob64'):
        return [k, Y.hexs(R.choice((b'', b'\x00\x01', b'x' * 70)))]
    if k == 'zero':
        return [k, R.choice((0, 3, 100, -1))]
    if k == 'zero64':
        return [k, R.choice((0, 3, 2000000000, 1 << 40))]
    return [k] + mem_words(v)


def group_api(run):
    a = run.a
    R = random.Random(a.seed)
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)
    sc('X', 3, 0)
    sc('MEMBASE')
    setup(sc, 0)
    # bind, step, column by every accessor in every order, reset, rebind, clear
    for i in range(a.count or 150):
        p = result_prog(3)
        p.load(sc, 0, 0)
        if i % 5 == 0:
            sc('SQL', 0, 0x80, Y.hexs('SELECT ?1, ?, ?3 -- ?4 \'?\''))
        for k in (0, 1, 2, 3, 4, -1):
            sc('B', 0, k, *bind_words(R))
        if i % 5 == 0:
            sc('XSQL', 0)
        if i % 7 == 0:
            sc('COL', 0, 0, R.randrange(8))     # before any step
        sc('INF', 0)
        for _ in range(R.randint(3, 25)):
            x = R.random()
            if x < 0.3:
                sc('G', 0, 1)
            elif x < 0.8:
                sc('COL', 0, R.choice((0, 1, 2, 3, 4, 5, 0, 1, 2, -1, 6, 100)), R.randrange(8))
            elif x < 0.85:
                sc('R', 0)
            elif x < 0.92:
                sc('B', 0, R.randint(1, 3), *bind_words(R))     # while it runs: refused
            elif x < 0.95:
                sc('R', 0)      # a row read with Variable points into the bound text,
                sc('BC', 0)     # which clearing the bindings frees
            else:
                sc('INF', 0)
        sc('G', 0, 10)
        sc('COL', 0, 1, 3)                      # after the last row
        sc('G', 0, 2)                           # step again after DONE: starts anew
        sc('R', 0)
        sc('G', 0, 10)
        sc('INF', 0)
        sc('F', 0)
    sc('SAY', 'bind')
    # EXPLAIN and EXPLAIN QUERY PLAN of programs with every kind of P4
    for i in range(12):
        p = Prog(cursors=3, mem=30, nvar=1)
        p('Explain', 1, 0, 5, ('s', 'SCAN t'))
        p('Explain', 2, 1, 0, ('s', 'SEARCH u USING INDEX i (a=?)'))
        p.int(1, R.choice(VALUES[:25]) or 3)
        p.real(2, R.choice((1.5, -2.25, 1e300)))
        p.value(3, "quote'd")
        p.value(4, b'\x01\x02')
        p('OpenEphemeral', 0, 3, 0, key('BINARY', ('NOCASE', 1), ('rev', 3), nkey=2))
        p('SorterOpen', 1, 2, 0, key(('RTRIM', 2), 'BINARY'))
        p('CollSeq', 0, 0, 0, ('coll', R.choice(COLLS)))
        p('Function', 0, 3, 5, ('func', 'substr', 2, 2, 0))
        p('AggStep', 0, 1, 6, ('def', 'sum', 1), 1)
        p('Column', 0, 0, 7, ('mem', 'i', 9) if i % 2 == 0 else ('mem', 'b', b'\x00z'))
        p('Column', 0, 1, 7, ('mem', 't', 'dd'))
        p('Column', 0, 2, 7, ('mem', 'r', Y.bits(0.5)))
        p('Permutation', 0, 0, 0, ('ai', [3, 2, 1, 0]))
        p('Compare', 1, 1, 3, key('BINARY', 'BINARY', 'BINARY'), 1)
        p('Jump', 'j', 'j', 'j')
        p.label('j')
        p('TypeCheck', 1, 1, 0, ('tab', ('s', 0x10000, -1, 1, [('a', 65, 1, 0)])))
        p('Affinity', 1, 3, 0, ('s', 'ABC'))
        p('Found', 0, 'k', 1, ('i', 2))
        p.label('k')
        p('Halt', 19, 2, 0, ('s', 'msg'), 2)
        p.load(sc, 0, 0)
        for mode in (1, 2, 1):
            sc('EXPL', 0, mode)
        sc('F', 0)
    # hooks
    path = DIR + 'api.db'
    sc('TRACE', 1)
    sc('O', 1, path, 512, 0, 0, 10)
    sc('FUNCS', 1)
    root = create(sc, 1)[0]
    sc('HOOKS', 1, 0)
    for p in (p_insert(root, 5, 1, hook=True), p_delete(root, 2, 2, hook=True),
              p_insert(root, 4, 2, fail=2, hook=True), p_insert(root, 3, 3, hook=True),
              p_scan(root)):
        sc.run(p, d=1)
    sc('HOOKS', 1, 1)
    p = p_insert(root, 2, 4, hook=True)
    p.load(sc, 0, 1)
    sc('G', 0, 5)
    sc('INF', 0)
    sc('R', 0)
    sc('F', 0)
    sc('HOOKS', 1, 0)
    sc.run(p_scan(root), d=1)
    # db_config and the statement counters
    for op in (1002, 1003, 1010, 1011):
        sc('CFG', 1, op, 1)
        sc('CFG', 1, op, -1)
    p = p_scan(root)
    p.load(sc, 0, 1)
    for _ in range(3):
        sc('G', 0, 100)
        sc('INF', 0)
    sc('F', 0)
    sc('X', 1, 0)
    sc('X', 0, 0)
    sc('MEM')
    run.vm(y, sc.lines, {}, [path], a.seconds)


# ---------------------------------------------------------------- random programs

FUNCS = [('abs', 1), ('length', 1), ('typeof', 1), ('upper', 1), ('lower', 1), ('hex', 1),
         ('quote', 1), ('substr', 2), ('substr', 3), ('instr', 2), ('replace', 3), ('trim', 2),
         ('round', 1), ('round', 2), ('nullif', 2), ('like', 2), ('glob', 2), ('sign', 1),
         ('coalesce', 3), ('max', 3), ('min', 2), ('char', 2), ('printf', 3), ('concat', 2),
         ('unicode', 1), ('octet_length', 1)]
RREGS = 12                                  # registers 1..RREGS hold values


class Random_:
    def __init__(self, R):
        self.R = R
        self.p = p = Prog(cursors=4, mem=60, multi=0, abort=0)
        self.labels = 0
        p('OpenEphemeral', 0, 2, 0, key(R.choice(COLLS), 'BINARY'))
        p('SorterOpen', 1, 2, 0, key((R.choice(COLLS), R.choice((0, 1, 2, 3))), 'BINARY'))
        p('OpenPseudo', 2, 20, 3)
        p('OpenPseudo', 3, 21, 2)
        pool = R.choice((VALUES, [v for v in VALUES if isinstance(v, (int, float))],
                         [None, 1, 2, '1', '2', 'a', 1.0, 2.0, b'1']))
        self.pool = pool
        for r in range(1, RREGS + 1):
            p.value(r, R.choice(pool))
        p('Null', 0, 30)                    # accumulators
        p('Null', 0, 31)

    def reg(self):
        return self.R.randint(1, RREGS)

    def label(self):
        self.labels += 1
        return 'L%d' % self.labels

    def block(self, n, depth):
        for _ in range(n):
            self.one(depth)

    def guarded(self, depth, emit):
        """A jump over a few instructions."""
        lbl = self.label()
        emit(lbl)
        if depth < 2:
            self.block(self.R.randint(1, 3), depth + 1)
        else:
            self.p('Noop')
        self.p.label(lbl)

    def one(self, depth=0):
        R, p, reg = self.R, self.p, self.reg
        x = R.randrange(20)
        if x < 4:
            op, a, b, c = R.choice(BINOPS), reg(), reg(), reg()
            if op == 'Concat' and c == a:               # OP_Concat may not write its first input
                c = c % RREGS + 1
            p(op, a, b, c)
        elif x == 4:
            op = R.choice(('BitNot', 'Not', 'IsTrue', 'Cast', 'Affinity', 'RealAffinity',
                           'AddImm', 'Copy', 'ZeroOrNull'))
            if op == 'Cast':
                p('Cast', reg(), R.randint(65, 69))
            elif op == 'Affinity':
                r, n = R.randint(1, RREGS - 2), R.randint(1, 3)
                p('Affinity', r, n, 0, ('s', ''.join(R.choice('ABCDE') for _ in range(n))))
            elif op == 'IsTrue':
                p('IsTrue', reg(), reg(), R.randrange(2), ('i', R.randrange(2)))
            elif op in ('RealAffinity',):
                p(op, reg())
            elif op == 'AddImm':
                p(op, reg(), R.randrange(-5, 1000))
            elif op == 'ZeroOrNull':
                p(op, reg(), reg(), reg())
            else:
                a, b = R.sample(range(1, RREGS + 1), 2)
                p(op, a, b)
        elif x == 5:
            p.value(reg(), R.choice(self.pool))
        elif x == 6:
            a, b = reg(), reg()
            self.guarded(depth, lambda l: p(R.choice(CMPOPS), a, l, b, ('coll', R.choice(COLLS)),
                                            R.choice((0, 0x10, 0x80, 65, 66, 67, 68, 0x52))))
        elif x == 7:
            op = R.choice(('If', 'IfNot', 'IsNull', 'NotNull', 'IsType', 'MustBeInt'))
            r = reg()
            if op in ('If', 'IfNot'):
                self.guarded(depth, lambda l: p(op, r, l, R.randrange(2)))
            elif op == 'IsType':
                self.guarded(depth, lambda l: p(op, -1, l, r, None, R.randrange(1, 32)))
            else:
                self.guarded(depth, lambda l: p(op, r, l))
        elif x in (8, 9):
            name, n = R.choice(FUNCS)
            r = R.randint(1, RREGS - n + 1)
            coll = R.choice(COLLS)
            # The functions get copies: value_blob() on a text marks the register a blob as
            # well, and a number made of it later is one that sqlite3_value_type()'s assert
            # does not expect (the original's own debug build stops there too).
            if name in ('printf',):
                p.value(33, R.choice(('%s|%d', '%q %.6g', '%!.15g/%Q', '%5s%x')))
                p('Copy', r, 34, n - 2)
            else:
                p('Copy', r, 33, n - 1)
            r = 33
            out = 40 + R.randrange(3)
            p('CollSeq', 0, 0, 0, ('coll', coll))       # right before its function
            p('Function', 0, r, out, ('func', name, n, n, 0))
            p('Copy', out, reg())
        elif x == 10:
            r = R.randint(1, RREGS - 2)
            aff = ''.join(R.choice('ABCDE') for _ in range(3)) if R.random() < 0.5 else None
            p('MakeRecord', r, 3, 20, ('s', aff) if aff else None)
            p('NullRow', 2)
            p('Column', 2, R.randrange(3), reg())
        elif x == 11:
            r = R.randint(1, RREGS - 1)
            p('MakeRecord', r, 2, 21)
            p('IdxInsert', 0, 21)
            p('NullRow', 3)
            p('Column', 3, R.randrange(2), reg())
        elif x == 12:
            r = R.randint(1, RREGS - 1)
            p('MakeRecord', r, 2, 22)
            p('SorterInsert', 1, 22)
        elif x == 13:
            p('CollSeq', 0, 0, 0, ('coll', R.choice(COLLS)))
            name = R.choice(('count', 'min', 'max', 'group_concat', 'ag'))
            r = reg()
            p('AggStep', 0, r, 30, ('def', name, -1 if name == 'ag' else 1), 1) \
                if name == getattr(self, 'agg', name) else p('Noop')
            self.agg = getattr(self, 'agg', name)
        elif x == 14 and depth < 1:
            counter = 45 + depth
            p.int(counter, R.randint(2, 5))
            top, end = self.label(), self.label()
            p.label(top)
            self.block(R.randint(2, 5), depth + 1)
            p('DecrJumpZero', counter, end)
            p('Goto', 0, top)
            p.label(end)
        elif x == 15:
            key_ = R.randint(1, RREGS - 1)
            n = R.randint(1, 2)
            op = R.choice(('Found', 'NotFound', 'NoConflict'))
            self.guarded(depth, lambda l: p(op, 0, l, key_, ('i', n)))
        elif x == 16:
            key_, n = R.randint(1, RREGS - 1), R.randint(1, 2)
            op = R.choice(('SeekGE', 'SeekGT', 'SeekLE', 'SeekLT'))

            def seek(l):
                p(op, 0, l, key_, ('i', n))
                p('Column', 0, R.randrange(2), reg())
            self.guarded(depth, seek)
        elif x == 17:
            r = R.randint(1, RREGS - 3)
            p('Compare', r, R.randint(1, RREGS - 3), 2,
              ('k', 2, [(R.choice(COLLS), R.choice((0, 1, 2, 3))) for _ in range(2)]))
            a, b, c = self.label(), self.label(), self.label()
            p('Jump', a, b, c)
            end = self.label()
            for l, v in ((a, 'lt'), (b, 'eq'), (c, 'gt')):
                p.label(l)
                p.value(50, v)
                p('ResultRow', 50, 1)
                p('Goto', 0, end)
            p.label(end)
        elif x == 18:
            p('ResultRow', 1, RREGS)
        else:
            a, b = R.sample(range(1, RREGS + 1), 2)     # never a register onto itself
            p('MemMax', reg(), reg()) if R.random() < 0.3 else p('Copy', a, b)

    def build(self, n):
        R, p = self.R, self.p
        self.block(n, 0)
        p('ResultRow', 1, RREGS)
        p('Rewind', 0, 'e0')
        p.label('l0')
        p('Column', 0, 0, 50)
        p('Column', 0, 1, 51)
        p('ResultRow', 50, 2)
        p('Next', 0, 'l0')
        p.label('e0')
        p('SorterSort', 1, 'e1')
        p.label('l1')
        p('SorterData', 1, 21, 3)
        p('Column', 3, 0, 50)
        p('Column', 3, 1, 51)
        p('ResultRow', 50, 2)
        p('SorterNext', 1, 'l1')
        p.label('e1')
        agg = getattr(self, 'agg', 'count')
        p('AggFinal', 30, 1, 0, ('def', agg, -1 if agg == 'ag' else 1))
        p('ResultRow', 30, 1)
        p('Halt')
        return p


def group_random(run):
    a = run.a
    y = run.engine()
    sc = Script(y)
    sc('TRACE', 0)
    setup(sc, 3)
    sc('X', 3, 0)
    sc('MEMBASE')
    setup(sc, 0)
    sc('LIM', 0, LIMIT_LENGTH, 100000)
    ends = {}
    for i in range(a.count or 1500):
        R = random.Random(a.seed * 100000 + i)
        sc('SAY', 'r%d' % i)
        p = Random_(R).build(R.randint(5, 70))
        p.load(sc, 0, 0)
        out = sc('G', 0, 400)
        end = out[-1].split(' rows')[0]
        ends[end] = ends.get(end, 0) + 1
        sc('REG', 0, 1, RREGS)
        if i % 10 == 0:
            sc('EXPL', 0, 1)
            sc('G', 0, 400)
        sc('F', 0)
    print('random: how the programs ended:', ', '.join('%s: %d' % kv for kv in sorted(ends.items())))
    sc('X', 0, 0)
    sc('MEM')
    run.vm(y, sc.lines, {}, [], a.seconds)

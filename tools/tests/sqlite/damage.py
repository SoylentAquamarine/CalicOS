#!/usr/bin/env python3
"""Step 16, "Damage, stops, full disk": SQL run in CalicOS and on the yardstick (first.py's
comparison: rows, errors, every call that changes a file or a lock, the bytes written) while the
machine stops, the file layer or the allocator fails, or the database is damaged.

    damage.py GROUP [--seed N] [--quick] [--no-asserts] [--mutate NAME] [--jobs N]

cut     the machine stops at every change to the disk of 12 transactions, between two writes
        and in the middle of one. After it the database is as before or as after, never between.
power   as cut, but the writes the file layer still held in memory are lost, or half of them
        (Power.HC). CalicOS alone; each transaction also with synchronous=OFF. The same rule.
io      the n-th read, write, sync, ... fails (once, or from then on), a write also with
        SQLITE_FULL. The same rule.
oom     the n-th allocation fails. The same rule, and no allocation is left over.
files   --files damaged databases (and some of the original's fuzzdata*.db): integrity_check,
        reads, writes, VACUUM. Errors are fine; a hang or a crash is not. Files the original
        itself stops on are then run in CalicOS alone, which must come to the end of each.

The part that needs a real disk or a real CalicOS only is in full.py. --quick takes a small
sample of each (about a minute). Everything generated goes to build/sq/s16.
"""
import argparse, collections, concurrent.futures, glob, json, os, random, shutil, sqlite3, struct
import subprocess, sys, time, types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import first                                                       # noqa: E402
import take_tests                                                  # noqa: E402

WORK = os.path.join(first.S.TOP, 'build', 'sq', 's16')
first.WORK = os.path.join(WORK, 'run')
DB, TWO = first.FILES[0], first.FILES[1]

# Mistakes this test is to notice.
first.MUTATIONS.update({
    'hotjournal': ('pager.HC', '*pExists = first != 0;', '*pExists = 0;'),
    'childcheck': ('btree.HC', '\n  if (rc == SQLITE_OK && (pCur->pPage->nCell < 1 || ',
                   '\n  if (rc == SQLITE_OK && (FALSE || '),
})


def E(sql):
    return 'E ' + first.hexs(sql)


def S(sql):
    return 'S ' + first.hexs(sql)


# ---------------------------------------------------------------- the transactions

def rows(n, width, start=1):
    return ('WITH RECURSIVE g(x) AS (SELECT %d UNION ALL SELECT x+1 FROM g WHERE x<%d) '
            'INSERT INTO t SELECT x, x%%7, printf(\'%%.*c\', (x*37)%%%d, \'q\') FROM g'
            % (start, start + n - 1, width))


T = 'CREATE TABLE t(a INTEGER PRIMARY KEY, b, c); CREATE INDEX tb ON t(b, c);'

# name: (setup, the transaction (one string for sqlite3_exec: it stops at the first error),
#        what each connection needs first, the tables that hold the answer)
SCENARIOS = {
    'insert': ('PRAGMA page_size=512; ' + T + rows(60, 90),
               'PRAGMA cache_size=5; BEGIN; %s; COMMIT' % rows(120, 200, 100), '', ('t',)),
    'update-truncate': ('PRAGMA page_size=512; ' + T + rows(100, 120),
                        'PRAGMA journal_mode=truncate; PRAGMA cache_size=6; '
                        'UPDATE t SET c=c||b, b=b+1', '', ('t',)),
    'delete-persist': (T + rows(300, 60), 'PRAGMA journal_mode=persist; DELETE FROM t WHERE a%2', '', ('t',)),
    'schema-autovacuum': ('PRAGMA auto_vacuum=full; PRAGMA page_size=512; ' + T + rows(80, 100)
                          + '; CREATE TABLE u(x); INSERT INTO u SELECT c FROM t',
                          'BEGIN; DROP TABLE u; CREATE INDEX tc ON t(c); CREATE TABLE v(y UNIQUE); '
                          'INSERT INTO v SELECT a FROM t; COMMIT', '', ('t', 'sqlite_schema')),
    'vacuum': ('PRAGMA page_size=512; ' + T + rows(150, 100) + '; DELETE FROM t WHERE a<80',
               'PRAGMA page_size=4096; VACUUM', '', ('t',)),
    'incremental': ('PRAGMA auto_vacuum=incremental; PRAGMA page_size=512; ' + T + rows(150, 100)
                    + '; DELETE FROM t WHERE a%3', 'PRAGMA incremental_vacuum', '', ('t',)),
    'savepoints': (T + rows(100, 80),
                   'PRAGMA cache_size=4; SAVEPOINT a; UPDATE t SET b=b+10; SAVEPOINT b; %s; '
                   'ROLLBACK TO b; DELETE FROM t WHERE a<20; RELEASE b; RELEASE a' % rows(50, 300, 200),
                   '', ('t',)),
    'two-files': (T + rows(40, 60) + "; ATTACH 'C:/Temp/Two.db' AS two; CREATE TABLE two.u(x, y)",
                  'BEGIN; UPDATE t SET b=b+1; INSERT INTO two.u SELECT a, c FROM t; COMMIT',
                  "ATTACH 'C:/Temp/Two.db' AS two", ('t', 'two.u')),
    'statement': ('PRAGMA page_size=512; ' + T + 'CREATE UNIQUE INDEX tu ON t(c, a%50);' + rows(90, 90),
                  'BEGIN; DELETE FROM t WHERE a>80; UPDATE OR REPLACE t SET a=a+1000 WHERE b=2; '
                  'UPDATE OR ROLLBACK t SET b=b+1 WHERE b=3; COMMIT', '', ('t',)),
    'overflow': ('PRAGMA page_size=512; ' + T + rows(8, 3000),
                 'BEGIN; UPDATE t SET c=c||c WHERE a%%2; DELETE FROM t WHERE a=2; %s; COMMIT'
                 % rows(4, 5000, 20), '', ('t',)),
    'without-rowid': ('CREATE TABLE t(a, b, c, PRIMARY KEY(b, a)) WITHOUT ROWID;' + rows(200, 50),
                      'BEGIN; DELETE FROM t WHERE b=3; UPDATE t SET b=b+7 WHERE b=4; COMMIT', '', ('t',)),
    'trigger': (T + 'CREATE TABLE log(x); CREATE TRIGGER g AFTER UPDATE ON t BEGIN '
                'INSERT INTO log VALUES(old.c); END;' + rows(70, 100), 'UPDATE t SET b=b*2', '',
                ('t', 'log')),
}


def checks(sc):
    setup, txn, conn, tables = SCENARIOS[sc]
    out = [E(conn)] if conn else []
    out.append(E('PRAGMA integrity_check'))
    out.append(E('SELECT type, name, sql FROM sqlite_schema ORDER BY name'))
    for t in tables:
        out.append(E('SELECT * FROM %s ORDER BY 1, 2' % t if t != 'sqlite_schema' else
                     'SELECT count(*) FROM sqlite_schema'))
    return out


def before(sc):
    """A new database with the scenario's start in it."""
    setup, txn, conn, tables = SCENARIOS[sc]
    return ['N', E(setup), 'O'] + ([E(conn)] if conn else [])


def remaining(a, lib, lines, arm, read, initial=None):
    """Run lines on the yardstick with arm() done before the last one; what read() then says."""
    folder = os.path.join(WORK, 'count')
    os.makedirs(folder, exist_ok=True)
    own = os.path.join(folder, 'lib%d-%d.so' % (os.getpid(), remaining.n))
    remaining.n += 1
    shutil.copy(lib, own)
    o = first.Original(own, initial or {}, a.seed)
    o.open_()
    for line in lines[:-1]:
        o.command(line.split())
    arm(o)
    o.command(lines[-1].split())
    n = read(o)
    os.remove(own)
    return n


remaining.n = 0


class Batch:
    def __init__(self, name, initial=None):
        self.name, self.lines, self.initial = name, [], initial or {}
        self.refs = {}                      # scenario: [(first, past the last) of its check lines]
        self.points = []                    # (scenario, what, first, past the last)

    def reference(self, sc):
        txn = SCENARIOS[sc][1]
        self.lines += before(sc)
        a = len(self.lines)
        self.lines += checks(sc)
        b = len(self.lines)
        self.lines.append(E(txn))
        self.lines.append('O')
        c = len(self.lines)
        self.lines += checks(sc)
        self.refs[sc] = [(a, b), (c, len(self.lines))]

    def point(self, sc, what, arm, disarm):
        if sc not in self.refs:
            self.reference(sc)
        self.lines += before(sc) + [arm, E(SCENARIOS[sc][1])] + disarm + ['V']
        a = len(self.lines)
        self.lines += checks(sc)
        self.points.append((sc, what, a, len(self.lines)))


def batches_of(points, per, name, initial=None):
    out = []
    for i in range(0, len(points), per):
        b = Batch('%s%02d' % (name, len(out)), initial)
        for p in points[i:i + per]:
            b.point(*p)
        out.append(b)
    return out


def spread(n, most):
    """At most `most` of 0..n-1: the first ones, the last ones and evenly between."""
    if n <= most:
        return list(range(n))
    head = most // 4
    step = (n - 2 * head) / (most - 2 * head)
    return sorted(set(list(range(head)) + [head + int(i * step) for i in range(most - 2 * head)]
                      + list(range(n - head, n))))


def plan_cut(a, lib):
    points, total = [], 0
    for sc in SCENARIOS:
        lines = before(sc) + [E(SCENARIOS[sc][1])]
        n = remaining(a, lib, lines, lambda o: setattr(o, 'left', 10 ** 9),
                      lambda o: 10 ** 9 - o.left)
        total += n
        picked = spread(n, 4 if a.quick else 400)
        print('%-18s %4d changes to the disk, stopping at %d' % (sc, n, len(picked)))
        for k in picked:
            for torn in (0, 1):
                points.append((sc, 'stop at change %d%s' % (k, ' torn' if torn else ''),
                               'K %d %d' % (k, torn), []))
    print('%d stops' % len(points))
    return batches_of(points, 120, 'cut')


FAULTS = (('w', 778), ('w', 13), ('t', 1546), ('s', 1034), ('d', 2570), ('r', 266), ('z', 1802),
          ('l', 3850), ('l', 5), ('u', 2058), ('k', 3594), ('o', 14), ('a', 3338))


def plan_power(a, lib):
    """As cut, but what the file layer held back in memory is lost, as at a power cut. No
    comparison with the original: its files have no such memory. The state must still be the one
    before or after, also with synchronous=OFF, because the layer keeps the order of writes."""
    points, start = [], dict(SCENARIOS)
    for sc, (setup, txn, conn, tables) in start.items():
        if sc == 'two-files':               # SQLite writes no super-journal then: each file has
            continue                        # its own commit
        SCENARIOS[sc + ' off'] = (setup, 'PRAGMA synchronous=off; ' + txn, conn, tables)
    for sc in SCENARIOS:
        lines = before(sc) + [E(SCENARIOS[sc][1])]
        n = remaining(a, lib, lines, lambda o: setattr(o, 'left', 10 ** 9),
                      lambda o: 10 ** 9 - o.left)
        picked = spread(n, 6 if a.quick else 200)
        print('%-22s %4d changes to the disk, power cut at %d' % (sc, n, len(picked)))
        for k in picked:
            for torn in (0, 1):
                points.append((sc, 'power cut at change %d%s' % (k, ' torn' if torn else ''),
                               'K %d %d 1' % (k, torn), []))
    print('%d power cuts' % len(points))
    out = batches_of(points, 150, 'power')
    for b in out:
        b.own = True
        b.scenarios = dict(SCENARIOS)
    return out


def plan_io(a, lib):
    points, count = [], collections.Counter()
    for sc in SCENARIOS:
        for kind, rc in FAULTS:
            lines = before(sc) + [E(SCENARIOS[sc][1])]

            def arm(o):
                o.fkind, o.fn, o.frc, o.fsticky = kind, 10 ** 9, rc, 0
            n = remaining(a, lib, lines, arm, lambda o: 10 ** 9 - o.fn)
            most = 2 if a.quick else 8 if kind in 'rzlu' else 16
            for k in spread(n, most):
                for sticky in (0, 1):
                    count['%s %d' % (kind, rc)] += 1
                    points.append((sc, 'call %d of %s fails with %d%s' % (k, kind, rc,
                                   ', and after' if sticky else ''),
                                   'J %s %d %d %d' % (kind, k, rc, sticky), ['J w -1 0 0']))
    print('%d faults: %s' % (len(points), dict(count)))
    return batches_of(points, 150, 'io')


def plan_oom(a, lib):
    initial = {'C:/Temp/Oom.TXT': b'1'}
    points = []
    for sc in SCENARIOS:
        lines = before(sc) + [E(SCENARIOS[sc][1])]
        n = remaining(a, lib, lines, lambda o: setattr(o, 'oom', 10 ** 9),
                      lambda o: 10 ** 9 - o.oom, initial)
        picked = spread(n, 4 if a.quick else 80)
        print('%-18s %5d allocations, failing at %d of them' % (sc, n, len(picked)))
        for k in picked:
            for sticky in (0, 1):
                points.append((sc, 'allocation %d fails%s' % (k, ', and after' if sticky else ''),
                               'M %d %d' % (k, sticky), ['M -1 0']))
    print('%d failed allocations' % len(points))
    return batches_of(points, 150, 'oom', initial)


# ---------------------------------------------------------------- damaged files

def base_files(folder, seed):
    """Sound databases of this PC to damage."""
    out = []
    shapes = ((512, 0, 40), (1024, 1, 120), (4096, 0, 300), (512, 2, 200), (65536, 0, 50), (512, 0, 3))
    for i, (page, vac, n) in enumerate(shapes):
        path = os.path.join(folder, 'base%d.db' % i)
        if os.path.exists(path):
            os.remove(path)
        r = random.Random(seed + i)
        db = sqlite3.connect(path)
        db.execute('PRAGMA page_size=%d' % page)
        db.execute('PRAGMA auto_vacuum=%d' % vac)
        db.executescript("""
            CREATE TABLE t(a INTEGER PRIMARY KEY, b, c TEXT, d BLOB);
            CREATE INDEX tb ON t(b, c); CREATE INDEX tl ON t(lower(c)) WHERE b>3;
            CREATE TABLE w(k TEXT, n INT, v, PRIMARY KEY(k, n)) WITHOUT ROWID;
            CREATE TABLE e(x UNIQUE, y DEFAULT 5 CHECK(y>0));
            CREATE VIEW v AS SELECT b, count(*) AS q FROM t GROUP BY b;
            CREATE TRIGGER g AFTER DELETE ON t BEGIN INSERT OR IGNORE INTO e VALUES(old.a, 1); END;
        """)
        for k in range(n):
            db.execute('INSERT INTO t VALUES(?,?,?,?)', (
                k * 3 + 1, r.randrange(10), 'x' * r.randrange(60),
                bytes(r.randrange(256) for _ in range(r.randrange(2500 if k % 9 == 0 else 30)))))
            db.execute('INSERT OR IGNORE INTO w VALUES(?,?,?)', ('k%d' % r.randrange(9), k, r.random()))
            if k % 4 == 0:
                db.execute('INSERT OR IGNORE INTO e(x) VALUES(?)', (k,))
        db.execute('DELETE FROM t WHERE a%5=1')     # free pages
        db.execute('ANALYZE')
        db.commit()
        db.close()
        out.append(open(path, 'rb').read())
    return out


def damage(data, r):
    """One thing, or a few, wrong. Returns (bytes, what)."""
    d = bytearray(data)
    page = struct.unpack('>H', d[16:18])[0]
    page = 65536 if page == 1 else page
    pages = max(1, len(d) // page)
    head = lambda p: (p * page) + (100 if p == 0 else 0)
    kind = r.choice(('bytes', 'bytes', 'header', 'page-head', 'page-head', 'cell-pointer',
                     'cell-pointer', 'cell', 'cell', 'zero-page', 'copy-page', 'short', 'pointer',
                     'pointer', 'schema', 'freelist', 'many'))
    p = r.randrange(pages)
    interesting = (0, 1, 2, 3, 0x7F, 0x80, 0xFF, 5, 10, 13, pages, pages + 1, 0xFFFF)
    if kind == 'bytes':
        for _ in range(r.randrange(1, 6)):
            d[r.randrange(len(d))] = r.randrange(256)
    elif kind == 'many':
        for _ in range(r.randrange(20, 200)):
            d[r.randrange(100, len(d))] ^= 1 << r.randrange(8)
    elif kind == 'header':
        at, size = r.choice(((16, 2), (18, 1), (19, 1), (20, 1), (21, 1), (28, 4), (32, 4), (36, 4),
                             (40, 4), (44, 4), (48, 4), (52, 4), (56, 4), (60, 4), (64, 4), (92, 4)))
        v = r.choice(interesting + (r.randrange(1 << (8 * size)),))
        d[at:at + size] = (v & ((1 << (8 * size)) - 1)).to_bytes(size, 'big')
    elif kind == 'page-head':
        at = head(p) + r.choice((0, 1, 3, 5, 7, 8, 9))
        if r.random() < 0.3:
            d[head(p)] = r.choice((0, 2, 5, 10, 13, 1))
        else:
            d[at:at + 2] = (r.choice(interesting + (page - 1, page - 4, 8, 12)) & 0xFFFF).to_bytes(2, 'big')
    elif kind in ('cell-pointer', 'cell', 'pointer'):
        # a page that is a b-tree page
        for _ in range(50):
            p = r.randrange(pages)
            if d[head(p)] in (2, 5, 10, 13):
                break
        h = head(p)
        inner = d[h] in (2, 5)
        cells = struct.unpack('>H', d[h + 3:h + 5])[0]
        if cells and d[h] in (2, 5, 10, 13):
            i = r.randrange(min(cells, 2000))
            at = h + (12 if inner else 8) + 2 * i
            if kind == 'cell-pointer':
                other = struct.unpack('>H', d[h + 8:h + 10])[0]
                d[at:at + 2] = (r.choice((0, 2, page - 1, page - 3, other, r.randrange(page))) & 0xFFFF).to_bytes(2, 'big')
            else:
                c = p * page + struct.unpack('>H', d[at:at + 2])[0]
                if c + 8 < len(d):
                    if kind == 'cell':
                        for _ in range(r.randrange(1, 4)):
                            d[c + r.randrange(8)] = r.choice((0, 0x7F, 0x80, 0xFF, r.randrange(256)))
                    elif inner:         # the child
                        d[c:c + 4] = r.choice((0, 1, p + 1, pages + 1, 2, r.randrange(pages + 1), 0xFFFFFFFF)).to_bytes(4, 'big')
                    else:               # the right child, or an overflow page number
                        at = c + r.randrange(2, 40)
                        d[at:at + 4] = r.choice((0, 1, p + 1, pages + 1, r.randrange(pages + 1))).to_bytes(4, 'big')
        else:
            d[h + 8:h + 12] = r.choice((0, 1, p + 1, pages + 1)).to_bytes(4, 'big')
    elif kind == 'zero-page':
        d[p * page + (100 if p == 0 else 0):(p + 1) * page] = bytes(page - (100 if p == 0 else 0))
    elif kind == 'copy-page':
        q = r.randrange(pages)
        d[head(p):(p + 1) * page] = d[q * page + (head(p) - p * page):(q + 1) * page]
    elif kind == 'short':
        d = d[:r.choice((r.randrange(len(d)), (pages // 2) * page, len(d) - 1, 100, 99, 512, 1))]
    elif kind == 'freelist':
        trunk = struct.unpack('>I', d[32:36])[0]
        if 1 < trunk <= pages:
            at = (trunk - 1) * page + r.choice((0, 4, 8, 12))
            d[at:at + 4] = r.choice((0, 1, trunk, pages + 1, 0xFFFFFFFF, 2)).to_bytes(4, 'big')
        else:
            d[32:40] = struct.pack('>II', r.randrange(2, pages + 2), r.randrange(1, 5))
    elif kind == 'schema':
        for word in r.sample([b'CREATE TABLE', b'CREATE INDEX', b'PRIMARY KEY', b'INTEGER', b'UNIQUE',
                              b'WHERE', b'lower(', b'WITHOUT', b'VIEW', b'table', b'index'], 8):
            at = d.find(word)
            if at >= 0:
                at += r.randrange(len(word))
                d[at] = r.choice(b'xX(),; \'"0')
                break
    return bytes(d), '%s page %d' % (kind, p + 1)


def empty_children(bases):
    """The same files whatever the seed: one b-tree page below a root has no cells (chance
    damage hardly ever leaves a page so, and the check that sees it went untested)."""
    out = []
    for k, data in enumerate(bases):
        page = struct.unpack('>H', data[16:18])[0]
        page = 65536 if page == 1 else page
        found = [p for p in range(1, len(data) // page) if data[p * page] in (2, 5, 10, 13)
                 and data[p * page + 3:p * page + 5] != b'\0\0']
        for p in random.Random(k).sample(found, min(8, len(found))):
            d = bytearray(data)
            d[p * page + 3:p * page + 5] = b'\0\0'
            out.append((bytes(d), 'base %d: page %d has no cells' % (k, p + 1)))
    return out


def fuzz_files(ref, want, r):
    """Databases the original's fuzz testing kept (test/fuzzdata*.db), from outside the repo."""
    found = []
    for path in sorted(glob.glob(os.path.join(ref, 'sqlite-src-3550000', 'test', 'fuzzdata*.db'))):
        db = sqlite3.connect('file:%s?mode=ro' % path, uri=True)
        try:
            for dbid, blob in db.execute('SELECT dbid, dbcontent FROM db'):
                if isinstance(blob, bytes) and blob[:15] == b'SQLite format 3' and len(blob) <= 70000:
                    found.append((blob, '%s db %d' % (os.path.basename(path), dbid)))
        except sqlite3.Error:
            pass
        db.close()
    return r.sample(found, min(want, len(found))), len(found)


def table_names(folder, data):
    path = os.path.join(folder, 'names.db')
    open(path, 'wb').write(data)
    db = sqlite3.connect(path)
    names = []
    try:
        for (n,) in db.execute("SELECT name FROM sqlite_schema WHERE type IN ('table','view') LIMIT 6"):
            if isinstance(n, str) and '\x00' not in n:
                names.append(n)
    except (sqlite3.Error, UnicodeDecodeError):
        pass
    db.close()
    os.remove(path)
    return names


def file_statements(names):
    q = ['"%s"' % n.replace('"', '""') for n in names]
    out = [S('PRAGMA integrity_check'), S('PRAGMA quick_check(5)'),
           S('SELECT type, name, tbl_name, rootpage, sql FROM sqlite_schema')]
    for n in q:
        out.append(S('SELECT * FROM %s' % n))
    out += [S(x) for x in (
        'SELECT a, b, c FROM t WHERE b=3', 'SELECT b, c FROM t WHERE b BETWEEN 2 AND 5 ORDER BY b, c',
        'SELECT * FROM t WHERE a IN (1,4,40,100,301)', 'SELECT count(*), max(a), sum(length(d)) FROM t',
        "SELECT k, n FROM w WHERE k='k3'", 'SELECT * FROM v', 'SELECT * FROM e ORDER BY x DESC')]
    out += [S(x) for x in (
        'PRAGMA page_count', 'PRAGMA freelist_count',
        "INSERT INTO t(b, c, d) VALUES(1, 'new', zeroblob(3000))", 'UPDATE t SET b=b+1 WHERE a%7=0',
        'DELETE FROM t WHERE a%11=0', "INSERT INTO w VALUES('zz', 1, 2)", 'DELETE FROM w WHERE n>30',
        'REINDEX', 'ANALYZE', 'PRAGMA integrity_check(20)')]
    if q:
        out += [S('DELETE FROM %s' % q[-1]), S('DROP TABLE %s' % q[0])]
    out += [S('VACUUM'), S('PRAGMA integrity_check(20)'), S('SELECT count(*) FROM sqlite_schema')]
    return out


def probe(path, lib, seed):
    """One damaged file on the yardstick, in a process of its own."""
    lines = open(path).read().split('\n')[:-1]
    folder = os.path.dirname(path)
    o = first.Original(lib, {'C:/Temp/x.db': open(path + '.db', 'rb').read()}, seed)
    o.open_()
    size = 0
    for line in lines:
        o.command(line.split())
    size = sum(len(x) + 1 for x in o.out)
    o.close()
    print('end %d %d' % (size, max([len(v) for v in o.files.values()] + [0])), flush=True)


def plan_files(a, lib):
    folder = os.path.join(WORK, 'files')
    shutil.rmtree(folder, ignore_errors=True)
    os.makedirs(folder)
    r = random.Random(a.seed)
    bases = base_files(folder, a.seed)
    made = []
    n = 12 if a.quick else a.files
    for i in range(n):
        k = r.randrange(len(bases)) if r.random() < 0.9 else 5
        data, what = damage(bases[k], r)
        if r.random() < 0.25:
            data, more = damage(data, r) if len(data) > 1000 else (data, '')
            what += ' and ' + more
        made.append((data, 'base %d: %s' % (k, what), ['t', 'w', 'e']))
    fuzz, known = fuzz_files(os.path.expanduser(a.ref), 6 if a.quick else a.fuzz, r)
    print('%d damaged files; %d of %d fuzz databases of the original' % (len(made), len(fuzz), known))
    made += [(data, what, table_names(folder, data)) for data, what in fuzz]
    made += [(data, what, ['t', 'w', 'e']) for data, what in empty_children(bases)]

    def one(i):
        data, what, names = made[i]
        path = os.path.join(folder, 'p%d' % i)
        name = 'C:/Temp/x.db'
        lines = ['G ' + name] + file_statements(names)
        open(path, 'w').write('\n'.join(lines) + '\n')
        open(path + '.db', 'wb').write(data)
        own = path + '.so'
        shutil.copy(lib, own)
        try:
            p = subprocess.run([sys.executable, os.path.abspath(__file__), '--probe', path,
                                '--lib', own, '--seed', str(a.seed)], capture_output=True, timeout=20)
            out, code = p.stdout.decode('latin-1').split('\n'), p.returncode
        except subprocess.TimeoutExpired:
            out, code = [], 'timeout'
        for f in (path, path + '.db', own):
            os.remove(f)
        end = [x.split() for x in out if x.startswith('end ')]
        if code == 'timeout':
            return 'the original runs longer than 20 s'
        if code or not end:
            err = p.stderr.decode('latin-1').strip().split('\n')[-1]
            return 'the original stops (code %s) %s' % (code, err[-200:])
        if int(end[0][1]) > 250000 or int(end[0][2]) > 2000000:
            return 'the original prints or writes too much'
        return None

    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        verdicts = list(pool.map(one, range(len(made))))
    good = [i for i in range(len(made)) if not verdicts[i]]
    bad = [(i, verdicts[i]) for i in range(len(made)) if verdicts[i]]
    for i, why in bad:
        print('file %d (%s): %s' % (i, made[i][1], why))
    out = []

    def batch(name, numbers, alone):
        b = Batch(name)
        b.alone, b.files = alone, []
        for j, i in enumerate(numbers):
            data, what, names = made[i]
            gname = 'C:/Temp/D%d.db' % j
            b.initial[gname] = data
            a0 = len(b.lines)
            b.lines += ['G ' + gname] + file_statements(names)
            b.files.append((a0, len(b.lines), 'file %d (%s)' % (i, what)))
        out.append(b)
    for k in range(0, len(good), 40):
        batch('files%02d' % (k // 40), good[k:k + 40], False)
    for k in range(0, len(bad), 10):
        batch('alone%02d' % (k // 10), [i for i, _ in bad[k:k + 10]], True)
    print('%d files compared, %d run in CalicOS alone' % (len(good), len(bad)))
    return out


PLANS = {'cut': plan_cut, 'power': plan_power, 'io': plan_io, 'oom': plan_oom, 'files': plan_files}


# ---------------------------------------------------------------- one batch, one VM

def run_batch(a, b):
    ns = types.SimpleNamespace(group='d' + b.name, no_asserts=a.no_asserts, cmp=False, seed=a.seed,
                               mutate=a.mutate, ref=a.ref, yardstick=a.yardstick, seconds=a.seconds)
    run = first.Run(ns)
    result = {'name': b.name, 'commands': len(b.lines), 'fail': run.fail, 'compared': 0, 'writes': 0,
              'broken': [], 'differ': []}
    SCENARIOS.update(getattr(b, 'scenarios', {}))
    own = getattr(b, 'own', False)          # states are CalicOS's own, nothing is compared
    if getattr(b, 'alone', False):
        got = run.guest(b.lines, b.initial, [])
        if got is not None:
            said = sum(1 for x in got if x.startswith('say '))
            if said != len(b.lines) or any(x.startswith('THROW') for x in got):
                run.fail.append('CalicOS did not come to the end: %d of %d commands; %s'
                                % (said, len(b.lines), [x for x in got if x.startswith('THROW')][:2]))
            result['compared'] = len(got)
    else:
        if own:
            files, want = {}, run.guest(b.lines, b.initial, []) or []
        else:
            files = run.compare(b.lines, b.initial)
            want = open(os.path.join(run.here, 'Want.TXT')).read().split('\n')[:-1]
        blocks = take_tests.blocks(want)
        got_path = os.path.join(run.here, 'Test.TXT')
        got = take_tests.blocks([x for x in open(got_path, 'rb').read().decode('latin-1').split('\n')
                                 if x and not x.startswith(('# ', 'END '))]) \
            if os.path.exists(got_path) else {}
        result['compared'] = len(want)
        result['writes'] = sum(1 for x in want if x.startswith('t w'))
        result['errors'] = dict(collections.Counter(
            x.split()[1] for x in want if x.startswith(('D ', 'exec ', 'XP '))
            and x.split()[1] not in ('0', '101')))
        for k in sorted(set(blocks) | set(got)):
            if blocks.get(k) != got.get(k):
                where = next((w for a0, a1, w in getattr(b, 'files', []) if a0 < k <= a1), '')
                line = b.lines[k - 1] if 0 < k <= len(b.lines) else ''
                sql = bytes.fromhex(line[2:]).decode('latin-1') if line[:2] in ('S ', 'E ') else line
                x, y = blocks.get(k, []), got.get(k, [])
                i = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)))
                result['differ'].append([k, where, sql[:200], [take_tests.shown(v)[:200] for v in x[i:i + 3]],
                                         [take_tests.shown(v)[:200] for v in y[i:i + 3]]])

        def state(a0, a1):
            """What the check commands said: the rows, not the counters of the connection."""
            return [x for k in range(a0 + 1, a1 + 1) for x in blocks.get(k, [])
                    if x.startswith(('cb ', 'exec '))]

        def checked(sc, r):
            # the first check of some is what a new connection needs; the reference runs have it
            return state(r[0] + bool(SCENARIOS[sc][2]), r[1])
        outcome = collections.Counter()
        held = set()
        for sc, what, a0, a1 in b.points:
            old, new = (checked(sc, r) for r in b.refs[sc])
            now = checked(sc, (a0, a1))
            if now == old:
                outcome['as before'] += 1
            elif now == new:
                outcome['as after'] += 1
            else:
                result['broken'].append('%s, %s: neither before nor after: %s' % (
                    sc, what, [take_tests.shown(x)[:150] for x in now[:3]]))
            held.update(x for x in blocks.get(a0, []) if x.startswith('held '))
        ok_line = 'cb ' + '696E746567726974795F636865636B=6F6B'     # integrity_check=ok
        for sc in b.refs:
            for r in b.refs[sc]:
                if ok_line not in state(*r):
                    result['broken'].append('%s: the run without a fault is not ok' % sc)
        result['outcome'] = dict(outcome)
        result['held'] = sorted(held)
        if not getattr(b, 'files', None):
            run.fail += first.host_check(files)
    for f in glob.glob(os.path.join(run.here, '**', '*.raw'), recursive=True) + \
            glob.glob(os.path.join(run.here, '*.so')):
        os.remove(f)
    json.dump(result, open(os.path.join(WORK, 'result-%s.json' % b.name), 'w'))
    if not run.fail and not result['broken'] and not result['differ']:
        shutil.rmtree(run.here)


def main():
    p = argparse.ArgumentParser()
    p.add_argument('group', nargs='?', choices=sorted(PLANS))
    p.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    p.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    p.add_argument('--seed', type=int, default=16)
    p.add_argument('--files', type=int, default=500)
    p.add_argument('--fuzz', type=int, default=150)
    p.add_argument('--seconds', type=int, default=900)
    p.add_argument('--jobs', type=int, default=2)
    p.add_argument('--quick', action='store_true')
    p.add_argument('--no-asserts', action='store_true')
    p.add_argument('--mutate', choices=sorted(first.MUTATIONS))
    p.add_argument('--only', help='only these batches, such as cut00,cut03')
    p.add_argument('--batch', help=argparse.SUPPRESS)
    p.add_argument('--probe', help=argparse.SUPPRESS)
    p.add_argument('--lib', help=argparse.SUPPRESS)
    a = p.parse_args()
    if a.probe:
        return probe(a.probe, a.lib, a.seed)
    os.makedirs(WORK, exist_ok=True)
    plan = os.path.join(WORK, 'plan-%s%s.pickle' % (a.group, '-noassert' if a.no_asserts else ''))
    import pickle
    if a.batch:
        todo = pickle.load(open(plan, 'rb'))
        return run_batch(a, next(Batch_of(x) for x in todo if x['name'] == a.batch))
    lib = take_tests.yard(a)
    batches = PLANS[a.group](a, lib)
    shutil.rmtree(os.path.join(WORK, 'count'), ignore_errors=True)
    pickle.dump([vars(b) for b in batches], open(plan, 'wb'))
    names = [b.name for b in batches]
    if a.only:
        names = [n for n in names if n in a.only.split(',')]
    for n in names:
        path = os.path.join(WORK, 'result-%s.json' % n)
        if os.path.exists(path):
            os.remove(path)
    pass_on = [a.group, '--ref', a.ref, '--yardstick', a.yardstick, '--seed', str(a.seed),
               '--seconds', str(a.seconds)] + ['--no-asserts'] * a.no_asserts \
        + (['--mutate', a.mutate] if a.mutate else [])
    start = time.time()

    def one(n):
        t = time.time()
        log = os.path.join(WORK, 'log-%s.txt' % n)
        with open(log, 'w') as f:
            subprocess.run([sys.executable, os.path.abspath(__file__), '--batch', n] + pass_on,
                           stdout=f, stderr=subprocess.STDOUT)
        path = os.path.join(WORK, 'result-%s.json' % n)
        r = json.load(open(path)) if os.path.exists(path) else None
        print('%s: %s, %.0f s' % (n, 'NO RESULT (see %s)' % log if r is None else
              '%d commands, %d differ, %d broken, %s' % (r['commands'], len(r['differ']),
                                                        len(r['broken']), r['fail'] or 'ok'),
              time.time() - t), flush=True)
        return r

    with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
        results = list(pool.map(one, names))
    total, outcome, errors, ok = collections.Counter(), collections.Counter(), collections.Counter(), True
    for r in results:
        if r is None:
            ok = False
            continue
        total.update({k: r[k] for k in ('commands', 'compared', 'writes')})
        outcome.update(r.get('outcome', {}))
        errors.update(r.get('errors', {}))
        ok = ok and not r['fail'] and not r['broken'] and not r['differ']
        for x in r['broken'][:5]:
            print('BROKEN', x)
        for x in r['differ'][:5]:
            print('DIFFERS', r['name'], x)
    print('%d batches in %.0f s: %d commands, %d lines compared, %d writes'
          % (len(names), time.time() - start, total['commands'], total['compared'], total['writes']))
    if outcome:
        print('after the fault the database was: %s' % dict(outcome))
    print('result codes of failed statements (the original\'s): %s' % dict(errors.most_common()))
    held = sorted({x for r in results for x in (r or {}).get('held', [])})
    if held:
        print('allocations still held after each fault with everything closed: %s' % held)
        ok = ok and len(held) == 1
    print('damage.py %s %s' % (a.group, 'passed' if ok else 'FAILED'))
    sys.exit(0 if ok else 1)


def Batch_of(d):
    b = Batch(d['name'])
    b.__dict__.update(d)
    return b


if __name__ == '__main__':
    main()

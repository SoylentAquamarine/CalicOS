#!/usr/bin/env python3
"""How long statements take in CalicOS, next to this PC's own SQLite, and where the time goes.

    speed.py [--runs N] [--only WORD] [--profile] [--tree DIR] [--qemu ARG]...

Each statement runs N times (default 3) on a fresh database: in CalicOS (Speed.HC, translation
without asserts, compiled to a file as SqlLoad does) and with this PC's sqlite3 (other options),
once with the file in memory (/dev/shm) and once on its disk. QEMU ignores CalicOS's disk
flushes here, so the first is the fair comparison; on the disk the PC waits for real flushes.
"times" compares with memory. Printed: the median and all times, and the load of this PC before each run. The
load must be low, or the numbers say little.

--profile  one run; the timer notes 1000 times a second which function runs. Printed for each
           statement: the functions the time is spent in (self), and those that lead there (with
           all they call).
--tree     takes a folder of translated files as it is, for measuring an older one.
--only     only statements whose name has WORD in it (what they need before runs too).
"""
import argparse, collections, os, re, shutil, sqlite3, statistics, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import first                                                       # noqa: E402
import step10 as S                                                 # noqa: E402

GEN = 'WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<%d) '
SQL = [     # (name, statements)
    ('open', 'PRAGMA cache_size=2000; CREATE TABLE t(a INTEGER PRIMARY KEY, b INT, c TEXT)'),
    ('insert 200000', 'BEGIN; ' + GEN % 200000 +
     "INSERT INTO t SELECT x, (x*7919)%100003, printf('row %d', x) FROM g; COMMIT"),
    ('create index', 'CREATE INDEX tb ON t(b)'),
    ('count, sum', 'SELECT count(*), sum(b), max(c) FROM t'),
    ('group by', 'SELECT b%1000, count(*), sum(a) FROM t GROUP BY 1 ORDER BY 2 DESC LIMIT 5'),
    ('50000 lookups', GEN % 50000 + 'SELECT sum((SELECT a FROM t WHERE b=x)) FROM g'),
    ('range and like', GEN % 100 + "SELECT count(*) FROM g, t WHERE t.a BETWEEN x*100 AND x*100+20 "
     "AND t.c LIKE '%1%'"),
    ('sort', 'SELECT count(*) FROM (SELECT c FROM t ORDER BY c LIMIT -1 OFFSET 1)'),
    ('update third', 'UPDATE t SET b=b+1 WHERE a%3=0'),
    ('delete tenth', 'DELETE FROM t WHERE a%10=0'),
    ('rollback', 'BEGIN; DELETE FROM t WHERE a%2; ROLLBACK'),
    ('vacuum', 'VACUUM'),
    ('100 commits', '; '.join("INSERT INTO t(b,c) VALUES(%d,'one')" % i for i in range(100))),
    ('delete half', 'DELETE FROM t WHERE a%2'),
]


def load():
    return '%.2f' % os.getloadavg()[0]


def guest(a, out, base, tag, profile):
    here = S.WORK
    paths = {n: os.path.join(here, n) for n in ('Ops.TXT', 'Speed.SQL', 'Job.HC', 'Test.TXT')}
    open(paths['Ops.TXT'], 'w').write('profile\n' if profile else 'time\n')
    open(paths['Speed.SQL'], 'w').write('\n'.join(x[1] for x in a.sql) + '\n')
    names = ['sqlite3_open', 'sqlite3_exec', 'sqlite3_close', 'sqlite3_free', 'sqlite3_initialize']
    head = ['#include "C:/Temp/Sq/MakeSqlite"', '#include "C:/Temp/Sq/Sqlite.HH"'] + \
        first.externs(out, names) + ['#include "C:/Temp/TLib"']
    open(paths['Job.HC'], 'w').write('\n'.join(head) + '\n' +
                                     open(os.path.join(HERE, 'Speed.HC')).read() + '\nSpMain;\n')
    ok = S.vm('speed-' + tag, base, paths['Job.HC'],
              inputs=[(paths['Ops.TXT'], '/Temp/Ops.TXT'), (paths['Speed.SQL'], '/Temp/Speed.SQL')],
              outputs=[('/Temp/Test.TXT', paths['Test.TXT'])], seconds=a.seconds, qemu=a.qemu,
              quiet=True)
    if not ok or not os.path.exists(paths['Test.TXT']):
        print(S.vm_log('speed-' + tag)[-3000:])
        sys.exit('the VM run failed')
    S.drop_vm('speed-' + tag)
    text = open(paths['Test.TXT'], 'rb').read().decode('latin-1')
    if 'FAIL' in text or not text.endswith('END\n'):
        print(text[-2000:])
        sys.exit('a statement failed')
    return text


def host(a, folder):
    path = os.path.join(folder, 'calicos-speed-%d.db' % os.getpid())
    if os.path.exists(path):
        os.remove(path)
    db = sqlite3.connect(path, isolation_level=None)
    res = []
    for _, sql in a.sql:
        t = time.perf_counter()
        # rows must be asked for, or a SELECT would stop at its first one
        if ';' in sql:
            db.executescript(sql)
        else:
            db.execute(sql).fetchall()
        res.append(time.perf_counter() - t)
    db.close()
    os.remove(path)
    return res


def report(a, text):
    names, samples, n = {}, {}, -1
    for x in text.split('\n'):
        if x.startswith('T '):
            n += 1
            secs = float(x.split()[2])
            samples[n] = [secs, None]
        elif x.startswith('A '):
            _, addr, name = x.split(' ', 2)
            names[addr] = re.sub(r'\+.*', '', name.replace('&', '')).strip()
        elif x.startswith('S'):
            samples[n][1] = samples[n][1] or []
            samples[n][1].append(x.split()[1:])
    for n, (secs, got) in samples.items():
        got = got or []
        own, below = collections.Counter(), collections.Counter()
        for s in got:
            who = [names.get(x, '?') for x in s] or ['(idle)']
            own[who[0]] += 1
            below.update(set(who))
        total = len(got) or 1
        print('\n== %s: %.3f s, %d samples' % (a.sql[n][0], secs, len(got)))
        print('  self: ' + ', '.join('%s %.1f%%' % (k, 100 * v / total)
                                     for k, v in own.most_common(a.top)))
        print('  with callees: ' + ', '.join('%s %.0f%%' % (k, 100 * v / total)
                                             for k, v in below.most_common(a.top + 14)))


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    p.add_argument('--runs', type=int, default=3)
    p.add_argument('--only')
    p.add_argument('--profile', action='store_true')
    p.add_argument('--top', type=int, default=16)
    p.add_argument('--tree')
    p.add_argument('--tag', default='')
    p.add_argument('--qemu', action='append', default=[])
    p.add_argument('--seconds', type=int, default=600)
    a = p.parse_args()
    a.sql = [x for x in SQL if not a.only or a.only in x[0] or
             x[0] in ('open', 'insert 200000', 'create index')]
    tag = ('p' if a.profile else 't') + a.tag
    S.WORK = os.path.join(S.TOP, 'build', 'sq', 'speed-' + tag)
    shutil.rmtree(S.WORK, ignore_errors=True)
    os.makedirs(S.WORK)
    out = a.tree or S.translate(a.ref, asserts=False)
    base = S.guest_base(out)
    if a.profile:
        report(a, guest(a, out, base, tag, True))
    else:
        ours, theirs, disk = [], [], []
        for i in range(a.runs):
            before = load()
            text = guest(a, out, base, tag, False)
            ours.append([float(x.split()[2]) for x in text.split('\n') if x.startswith('T ')])
            theirs.append(host(a, '/dev/shm'))
            disk.append(host(a, S.WORK))
            print('run %d: load before %s, after %s' % (i + 1, before, load()), flush=True)
        for n, (name, _) in enumerate(a.sql):
            c, h = [r[n] for r in ours], [r[n] for r in theirs]
            mc, mh = statistics.median(c), statistics.median(h)
            print('%-15s CalicOS %7.3f s (%s)  this PC %7.4f s (%s), disk %.3f  %5.1f times' % (
                name, mc, ' '.join('%.3f' % x for x in c), mh, ' '.join('%.4f' % x for x in h),
                statistics.median(r[n] for r in disk), mc / mh))
    os.remove(base)


if __name__ == '__main__':
    main()

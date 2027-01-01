#!/usr/bin/env python3
"""Step 16, the parts without a yardstick (damage.py has those with one).

    full.py GROUP [--quick] [--seed N] [--kills N]

full    E: is a disk of 8 MB that fills up (FullDisk.HC): SQLITE_FULL, the data intact, then
        every database left opens on this PC and fsck.fat looks at the volume.
mem     a VM of 512 MB, where memory really runs out (FullMem.HC): SQLITE_NOMEM, data intact.
huge    values of 100 MB in a VM of 4 GB, in memory and in a file on a second disk
        (FullHuge.HC). This PC then opens the file and compares the values.
leak    translation without asserts: 101 opens and closes must not grow the heap, and the time
        of a few workloads next to this PC's sqlite3 (only reported).
kill    the VM is killed at random moments while it commits (FullKill.HC). This PC then opens
        the file: integrity_check ok, only whole transactions, none that was reported lost.
"""
import argparse, concurrent.futures, os, random, re, shutil, sqlite3, subprocess, sys, time, types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import first                                                       # noqa: E402
import step10 as S                                                 # noqa: E402

WORK = os.path.join(S.TOP, 'build', 'sq', 's16')
first.WORK = os.path.join(WORK, 'run')

SPEED = [
    'PRAGMA cache_size=2000',
    'CREATE TABLE t(a INTEGER PRIMARY KEY, b INT, c TEXT)',
    "BEGIN; WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<200000) "
    "INSERT INTO t SELECT x, (x*7919)%100003, printf('row %d', x) FROM g; COMMIT",
    'CREATE INDEX tb ON t(b)',
    'SELECT count(*), sum(b), max(c) FROM t',
    'SELECT b%1000, count(*), sum(a) FROM t GROUP BY 1 ORDER BY 2 DESC LIMIT 5',
    'WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<50000) '
    'SELECT sum((SELECT a FROM t WHERE b=x)) FROM g',
    'BEGIN; UPDATE t SET b=b+1 WHERE a%3=0; DELETE FROM t WHERE a%10=0; COMMIT',
    'WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<100) '
    "SELECT count(*) FROM g, t WHERE t.a BETWEEN x*100 AND x*100+20 AND t.c LIKE '%1%'",
    'VACUUM',
]


def guest(a, asserts=True):
    """The base image with the translation and our files. Returns the run."""
    ns = types.SimpleNamespace(group='full-' + a.group, no_asserts=not asserts, cmp=True,
                               seed=a.seed, mutate=a.mutate, ref=a.ref, yardstick=a.yardstick,
                               seconds=a.seconds)
    run = first.Run(ns)
    S.run('mcopy', '-o', '-i', '%s@@%d' % (run.base, S.PART), os.path.join(HERE, 'Full.HC'),
          '::/Temp/Full.HC')
    return run


def job(run, name, qemu=(), inputs=(), outputs=(), define='', seconds=900, stop=None):
    here = run.here
    path = os.path.join(here, 'Job.HC')
    text = define + open(os.path.join(HERE, name)).read()
    open(path, 'w').write(text)
    ops = os.path.join(here, 'Ops.TXT')
    open(ops, 'w').write('\n')
    got = os.path.join(here, 'Test.TXT')
    ok = S.vm('s16-' + run.tag[:28], run.base, path, inputs=[(ops, '/Temp/Ops.TXT')] + list(inputs),
              outputs=[('/Temp/Test.TXT', got)] + list(outputs), seconds=seconds, qemu=list(qemu),
              stop=stop)
    text = open(got, 'rb').read().decode('latin-1') if os.path.exists(got) else ''
    return ok, text


def checked(run, ok, text):
    print(text)
    if not ok:
        run.fail.append('the VM run failed')
        print(S.vm_log('s16-' + run.tag[:28])[-3000:])
    if not re.search(r'checks \d+ bad 0\n', text) or 'END' not in text:
        run.fail.append('wrong answers')


def host_opens(run, path, name):
    db = sqlite3.connect(path)
    try:
        res = db.execute('PRAGMA integrity_check').fetchall()
        print('%s on this PC: integrity_check %s' % (name, res[0][0]))
        if res != [('ok',)]:
            run.fail.append('%s: %s' % (name, res[:3]))
    except sqlite3.Error as x:
        run.fail.append('%s does not open on this PC: %s' % (name, x))
    db.close()


def group_full(a):
    run = guest(a)
    disk = S.fat_disk(os.path.join(run.here, 'small.img'), 8, bits=16, cluster=2)
    said = subprocess.run(['mdir', '-i', S.mtools_disk(disk), '::'], capture_output=True, text=True,
                          env=S.ENV).stdout
    free = int(re.search(r'([\d ]+) bytes free', said)[1].replace(' ', ''))
    qemu = ['-drive', 'id=d1,if=none,format=raw,cache=unsafe,file=' + disk,
            '-device', 'ide-hd,drive=d1,bus=ide.1']
    ok, text = job(run, 'FullDisk.HC', qemu, define='#define FD_FREE\t%d\n' % free)
    checked(run, ok, text)
    for name in ('full.db', 'two.db'):
        path = os.path.join(run.here, name)
        S.run('mcopy', '-n', '-i', S.mtools_disk(disk), '::/' + name, path, check=False)
        if os.path.exists(path):
            journal = path + '-journal'
            S.run('mcopy', '-n', '-i', S.mtools_disk(disk), '::/%s-journal' % name, journal,
                  check=False, capture_output=True)
            host_opens(run, path, name)
    code, lines = S.fsck(disk, 2048)
    print('fsck.fat: %d' % code)
    for x in lines[:20]:
        print('   ' + x)
    os.remove(disk)
    return run


def group_mem(a):
    run = guest(a)
    ok, text = job(run, 'FullMem.HC', ['-m', '512'])
    checked(run, ok, text)
    return run


def group_huge(a):
    run = guest(a, asserts=False)
    disk = S.fat_disk(os.path.join(run.here, 'huge.img'), 1500)
    qemu = ['-m', '4096', '-drive', 'id=d1,if=none,format=raw,cache=unsafe,file=' + disk,
            '-device', 'ide-hd,drive=d1,bus=ide.1']
    ok, text = job(run, 'FullHuge.HC', qemu)
    checked(run, ok, text)
    path = os.path.join(run.here, 'huge.db')
    S.run('mcopy', '-n', '-i', S.mtools_disk(disk), '::/huge.db', path, check=False)
    if os.path.exists(path):
        host_opens(run, path, 'huge.db')
        db = sqlite3.connect(path)
        want = ''.join(map(str, range(1, 13000001))) + 'end'
        got = db.execute('SELECT a, v FROM t ORDER BY a').fetchall()
        if [x[0] for x in got] != [1, 2, 3] or len(got[0][1]) != 100000000 or \
                got[1][1] != want or got[2][1] != want:
            run.fail.append('huge.db: other values on this PC')
        else:
            print('huge.db on this PC: the values are right')
        db.close()
        os.remove(path)
    os.remove(disk)
    return run


def group_leak(a):
    run = guest(a, asserts=False)
    path = os.path.join(run.here, 'Speed.SQL')
    open(path, 'w').write('\n'.join(SPEED) + '\n')
    ok, text = job(run, 'FullLeak.HC', inputs=[(path, '/Temp/Speed.SQL')])
    checked(run, ok, text)
    db = os.path.join(run.here, 'speed.db')
    host = sqlite3.connect(db, isolation_level=None)
    print('the same on this PC (SQLite %s, its own options, its disk):' % sqlite3.sqlite_version)
    for line in SPEED:
        t = time.perf_counter()
        host.executescript(line)
        print('speed %7.3f s  %s' % (time.perf_counter() - t, line[:70]))
    host.close()
    os.remove(db)
    return run


def kill_start(path, page):
    if os.path.exists(path):
        os.remove(path)
    db = sqlite3.connect(path)
    db.execute('PRAGMA page_size=%d' % page)
    db.execute('CREATE TABLE acct(id INTEGER PRIMARY KEY, bal INT, pad)')
    db.execute('CREATE INDEX acct_bal ON acct(bal)')
    db.execute('CREATE TABLE log(n INTEGER PRIMARY KEY, src, dst, amount, pad)')
    db.executemany('INSERT INTO acct VALUES(?,1000,zeroblob(100))', [(i,) for i in range(1, 201)])
    db.commit()
    db.close()


def group_kill(a):
    run = guest(a)
    r = random.Random(a.seed)
    modes = ('PRAGMA journal_mode=delete', 'PRAGMA journal_mode=truncate',
             'PRAGMA journal_mode=persist', 'PRAGMA cache_size=3',
             'PRAGMA journal_mode=delete; PRAGMA cache_size=3')
    n = 4 if a.quick else a.kills
    plans = [(i, modes[i % len(modes)], (512, 1024, 4096)[i % 3], r.uniform(0.001, 2.5))
             for i in range(n)]
    totals = {'commits': 0, 'journals': 0, 'lost_clusters': 0}

    def one(p):
        i, mode, page, wait = p
        here = os.path.join(run.here, 'k%02d' % i)
        os.makedirs(here)
        db, md = os.path.join(here, 'start.db'), os.path.join(here, 'Mode.SQL')
        kill_start(db, page)
        open(md, 'w').write(mode)
        job_path = os.path.join(here, 'Job.HC')
        shutil.copy(os.path.join(HERE, 'FullKill.HC'), job_path)
        name = 's16-kill%02d' % i
        end, journal = os.path.join(here, 'K.db'), os.path.join(here, 'K.db-journal')
        ok = S.vm(name, run.base, job_path, inputs=[(db, '/Temp/K.db'), (md, '/Temp/Mode.SQL')],
                  outputs=[('/Temp/K.db', end), ('/Temp/K.db-journal', journal)], seconds=120,
                  stop=round(wait, 3), quiet=True)
        serial = os.path.join(S.vms(), name + '.serial')
        serial = open(serial, 'rb').read().decode('latin-1')
        said = [int(x) for x in re.findall(r'SQ-C (\d+)\r?\n', serial)]
        last = said[-1] if said else 0
        fail = [] if ok else ['the VM was not stopped as planned']
        if 'FAIL' in serial:
            fail.append('a statement failed in CalicOS')
        code, lines = S.fsck(os.path.join(S.vms(), name + '.raw'), 63)
        hot = os.path.exists(journal) and os.path.getsize(journal) > 0
        found = 0
        if not os.path.exists(end):
            fail.append('the database file is gone')
        else:
            c = sqlite3.connect(end)
            try:
                res = c.execute('PRAGMA integrity_check').fetchall()
                if res != [('ok',)]:
                    fail.append('integrity_check: %s' % res[:3])
                found = c.execute('SELECT ifnull(max(n),0) FROM log').fetchone()[0]
                count = c.execute('SELECT count(*) FROM log').fetchone()[0]
                bal = dict(c.execute('SELECT id, bal FROM acct'))
                want = {k: 1000 for k in range(1, 201)}
                for src, dst, amount in c.execute('SELECT src, dst, amount FROM log ORDER BY n'):
                    want[src] -= amount
                    want[dst] += amount
                if count != found or bal != want:
                    fail.append('a transaction is there in part')
                if found < last:
                    fail.append('commit %d was reported, %d is the last in the file' % (last, found))
            except sqlite3.Error as x:
                fail.append('does not open on this PC: %s' % x)
            c.close()
        S.drop_vm(name)
        print('kill %2d: after %.3f s, page %d, %-48s reported %4d, in the file %4d, journal %s, '
              'fsck %d %s' % (i, wait, page, mode, last, found, 'yes' if hot else 'no', code,
                              fail or 'ok'), flush=True)
        bad = [x for x in lines if not re.match(r'\S+: \d+ files', x)]
        if bad:
            print('      ' + ' | '.join(bad[:6])[:400])
        totals['commits'] += found
        totals['journals'] += hot
        totals['lost_clusters'] += any('chain length' in x or 'FATs differ' in x for x in bad)
        run.fail += ['kill %d: %s' % (i, x) for x in fail]
        if not fail:
            shutil.rmtree(here)

    with concurrent.futures.ThreadPoolExecutor(a.jobs) as pool:
        list(pool.map(one, plans))
    print('%d kills: %d commits found, %d with a journal left, %d volumes with something for '
          'fsck.fat to say about clusters' % (n, totals['commits'], totals['journals'],
                                              totals['lost_clusters']))
    return run


def main():
    p = argparse.ArgumentParser()
    p.add_argument('group', choices=('full', 'mem', 'huge', 'leak', 'kill'))
    p.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    p.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    p.add_argument('--seed', type=int, default=16)
    p.add_argument('--kills', type=int, default=40)
    p.add_argument('--jobs', type=int, default=2, help='virtual machines at a time (kill)')
    p.add_argument('--seconds', type=int, default=900)
    p.add_argument('--quick', action='store_true')
    p.add_argument('--mutate', choices=sorted(first.MUTATIONS))
    a = p.parse_args()
    os.makedirs(WORK, exist_ok=True)
    run = {'full': group_full, 'mem': group_mem, 'huge': group_huge, 'leak': group_leak, 'kill': group_kill}[a.group](a)
    for f in ('guest.raw',):
        if os.path.exists(os.path.join(run.here, f)):
            os.remove(os.path.join(run.here, f))
    vm = os.path.join(run.here, 'vm')
    for f in os.listdir(vm) if os.path.isdir(vm) else []:
        if f.endswith('.raw'):
            os.remove(os.path.join(vm, f))
    for x in run.fail:
        print('FAIL:', x)
    print('full.py %s: %s' % (a.group, 'FAILED' if run.fail else 'passed'))
    sys.exit(1 if run.fail else 0)


if __name__ == '__main__':
    main()

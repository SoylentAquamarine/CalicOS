#!/usr/bin/env python3
"""Step 14, "SQL in full": the SQL of the original's test/*.test files, run in CalicOS and on the
yardstick, with everything first.py compares. The database files are also compared (length and
hash) each time a test file starts a new database.

    take_tests.py [--only TEXT] [--cap N] [--no-asserts] [--cmp] [--seed N] [--mutate NAME]

1. tclsql.py takes the statements out of every test file (Tcl, read only, nothing is run).
2. Statements we leave out are dropped here, each with a reason (STATIC).
3. The yardstick runs every file alone, in a process of its own. A command that crashes it,
   takes too long, prints too much or makes the files too big is dropped (with a reason).
4. The files are put into batches; each batch is one VM (first.py's Run.compare), two at a time.

Everything generated goes to build/sq/s14 (never committed: it holds the original's text).
Exit 0 only if every batch ran to its end and no difference is left that EXPECTED doesn't explain.
"""
import argparse, collections, concurrent.futures, glob, hashlib, json, os, re, shutil, struct, subprocess
import sys, time, types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import first                                                       # noqa: E402
import tclsql                                                      # noqa: E402
import convtest                                                    # noqa: E402

WORK = os.path.join(first.S.TOP, 'build', 'sq', 's14')
first.WORK = os.path.join(WORK, 'run')

# Probe limits: what one command, and one file's databases, may cost on the yardstick.
MAX_SECONDS, MAX_OUTPUT, MAX_FILES = 0.25, 200000, 3000000
# The yardstick's local time is CalicOS's as installed (Settings: UTC-5, US summer time).
ZONE = 'EST5EDT,M3.2.0,M11.1.0'
BATCH_OUTPUT, BATCH_COMMANDS = 9000000, 5000

COMMENTS = re.compile(r'^(?:\s|--[^\n]*\n?|/\*.*?(?:\*/|$)|;)*(?:EXPLAIN\s+(?:QUERY\s+PLAN\s+)?)?', re.S | re.I)
STATIC = (
    ('ALTER TABLE: left out, and the original built so jumps to address 0', r'ALTER\b'),
    ('virtual table: left out, and the original built so jumps to address 0', r'CREATE\s+VIRTUAL\b'),
    ('debugging PRAGMA that prints on the terminal', r'PRAGMA\s+(\w+\.)?(vdbe_\w+|parser_trace|'
     r'sql_trace|where_trace|wheretrace|tree_?trace|select_?trace)\b'),
    ('heap limit PRAGMA: depends on the sizes the allocator gives', r'PRAGMA\s+(\w+\.)?\w*heap_limit\b'),
)
ATTACH = re.compile(r"(\bATTACH\s+(?:DATABASE\s+)?|\bVACUUM\s+(?:\w+\s+)?INTO\s+)"
                    r"('(?:[^']|'')*'|\"[^\"]*\"|[\w.]+(?=\s+AS\b))", re.I)


def file_names(sql, others):
    """The test's files become the three names both sides compare. None: too many."""
    bad = []

    def one(m):
        name = m[2][1:-1] if m[2][0] in '\'"' else m[2]
        if name in ('', ':memory:') or sql[m.end():].lstrip().startswith('||'):
            return m[0]
        new = tclsql.FILE_NAMES.get(name)
        if not new:
            if others and name not in others:
                bad.append(name)
            others.add(name)
            new = 'C:/Temp/Copy.db'
        return m[1] + "'%s'" % new
    sql = ATTACH.sub(one, sql)
    return None if bad else sql


def bind_word(v):
    if v is None:
        return 'n:'
    if re.fullmatch(r'-?(0|[1-9]\d*)', v) and -1 << 63 <= int(v) < 1 << 63:
        return 'i:' + v
    n = tclsql.number(v)
    if isinstance(n, float):
        return 'f:' + struct.pack('>d', n).hex().upper()
    data = v.encode('latin-1', 'replace')
    return 't:' + data.hex().upper() if len(data) <= 100 else 'n:'


def commands_of(path, cap, skipped):
    """[[lines], ...]: the command lines of one test file, one group for each statement."""
    items, lost = tclsql.extract(path)
    skipped.update(lost)
    out, conn, others = [], 0, set()
    new = True                                  # the database is new: no need to say so
    for x in items:
        if x[0] == 'N':
            if not new:
                out.append(['N'])
                new, conn = True, 0
        elif x[0] == 'O':
            if not new:
                out.append(['O'])
                conn = 0
        else:
            _, c, sql, values = x
            head = sql[COMMENTS.match(sql).end():]
            why = next((why for why, p in STATIC if re.match(p, head, re.I)), None)
            if not why and len(sql) > 100000:
                why = 'statement longer than 100,000 bytes'
            if not why and re.match(r'ATTACH\b', head, re.I):
                # a name bound from a variable: the yardstick's files know no folders
                values = [tclsql.FILE_NAMES.get(v, v) for v in values]
                if any(v and v != ':memory:' and not v.startswith('C:/') for v in values) \
                        and len(values) == 1:
                    why = 'ATTACH of a relative file name held in a variable'
            if not why:
                sql = file_names(sql, others)
                if sql is None:
                    why = 'more attached files than the harness has names for'
            if why:
                skipped[why] += 1
                continue
            group = []
            if c != conn:
                group.append('C %d' % c)
                conn = c
            if values:
                group.append('B ' + ' '.join(bind_word(v) for v in values))
            group.append('S ' + sql.encode('latin-1', 'replace').hex().upper())
            out.append(group)
            new = False
        if len(out) >= cap:
            skipped['file cut off at the cap of commands'] += sum(1 for y in items if y[0] == 'S') \
                - sum(1 for g in out if g[-1][0] == 'S')
            break
    return out


def flatten(groups):
    """The lines, and for each the number of its group. A dropped group may leave the next one
    on the wrong connection, so C is written where the connection changes."""
    lines, owner, conn, have = [], [], 0, 0
    for i, g in enumerate(groups):
        for x in g:
            if x[0] == 'C':
                conn = int(x[2:])
                continue
            if x in ('N', 'O'):
                conn = have = 0
            if x[0] == 'S' or x[0] == 'B':
                if conn != have:
                    lines.append('C %d' % conn)
                    owner.append(i)
                    have = conn
            lines.append(x)
            owner.append(i)
    return lines, owner


# ---------------------------------------------------------------- the yardstick alone

def probe(path, lib, seed):
    """In a process of its own: run the lines, say what each cost."""
    lines = open(path).read().split('\n')[:-1]
    o = first.Original(lib, {}, seed)
    o.open_()
    sent = 0
    for i, line in enumerate(lines):
        print('at %d' % i, flush=True)
        t = time.time()
        o.command(line.split())
        size = sum(len(x) + 1 for x in o.out[sent:])
        sent = len(o.out)
        print('did %d %.3f %d %d' % (i, time.time() - t, size,
                                     sum(len(v) for v in o.files.values())), flush=True)
    o.close()
    print('end', flush=True)


def filtered(name, groups, lib, seed, skipped):
    """groups without those the yardstick cannot run in our limits. Returns (groups, output).
    What came of a file is kept: the next run probes only files that changed."""
    key = hashlib.sha256(json.dumps([groups, lib, seed, ZONE]).encode()).hexdigest()
    kept = os.path.join(WORK, 'cache', key + '.json')
    if os.path.exists(kept):
        keep, size, why, said = json.load(open(kept))
        skipped.update(why)
        open(os.path.join(WORK, 'dropped.txt'), 'a').write(said)
        return keep, size
    mine, said = collections.Counter(), []
    keep, size = probed(name, groups, lib, seed, mine, said)
    skipped.update(mine)
    said = ''.join(said)
    open(os.path.join(WORK, 'dropped.txt'), 'a').write(said)
    json.dump([keep, size, dict(mine), said], open(kept, 'w'))
    return keep, size


def probed(name, groups, lib, seed, skipped, said):
    path = os.path.join(WORK, 'probe', name + '.txt')
    drops = 0
    began = time.time()
    while groups:
        lines, owner = flatten(groups)
        open(path, 'w').write('\n'.join(lines) + '\n')
        try:
            r = subprocess.run([sys.executable, os.path.abspath(__file__), '--probe', path,
                                '--lib', lib, '--seed', str(seed)], capture_output=True,
                               timeout=20, env=dict(os.environ, TZ=ZONE))
            out, code = r.stdout, r.returncode
        except subprocess.TimeoutExpired as x:
            out, code = x.stdout or b'', 'timeout'
        out = out.decode('latin-1').split('\n')
        bad, why, total = None, None, 0
        for x in out:
            w = x.split()
            if w[:1] == ['at']:
                bad = int(w[1])
            elif w[:1] == ['did']:
                i, sec, size, files = int(w[1]), float(w[2]), int(w[3]), int(w[4])
                total += size
                why = ('too slow on the yardstick' if sec > MAX_SECONDS else
                       'prints too much' if size > MAX_OUTPUT else
                       'makes the database files too big' if files > MAX_FILES else None)
                if why:
                    bad = i
                    break
        if not why:
            if 'end' in out and not code:
                return groups, total
            why = 'the yardstick runs too long' if code == 'timeout' else \
                  'the yardstick stops (crash or failed assert, code %s)' % code
        if bad is None:
            skipped['the yardstick does not start this file'] += len(groups)
            break
        drops += 1
        at = owner[bad]
        if lines[bad] in ('N', 'O') or drops > 25 or time.time() - began > 60:
            skipped['rest of a file after: ' + why] += len(groups) - at
            groups = groups[:at]
        else:
            skipped[why] += 1
            said.append('%s: %s: %s\n' % (
                name, why, bytes.fromhex(groups[at][-1][2:]).decode('latin-1')[:200]
                if groups[at][-1][0] == 'S' else groups[at]))
            groups = groups[:at] + groups[at + 1:]
    return [], 0


def yard(a):
    more = ['SQLITE_MAX_EXPR_DEPTH=100'] + ([] if a.no_asserts else ['SQLITE_DEBUG'])
    folder = os.path.join(os.path.expanduser(a.yardstick), 'first-noassert' if a.no_asserts else 'first')
    return convtest.yardstick(os.path.expanduser(a.ref), folder, more)


def prepare(a):
    """Extract, filter and batch. Writes batches.json."""
    shutil.rmtree(os.path.join(WORK, 'probe'), ignore_errors=True)
    os.makedirs(os.path.join(WORK, 'probe'))
    os.makedirs(os.path.join(WORK, 'cache'), exist_ok=True)
    open(os.path.join(WORK, 'dropped.txt'), 'w').close()
    lib = yard(a)
    ref = os.path.expanduser(a.ref)
    paths = sorted(glob.glob(os.path.join(ref, 'sqlite-src-3550000', 'test', '*.test')))
    if a.only:
        paths = [p for p in paths if re.search(a.only, os.path.basename(p))]
    skipped = collections.Counter()

    def one(path):
        name = os.path.basename(path)[:-5]
        mine = collections.Counter()
        groups = commands_of(path, a.cap, mine)
        groups, size = filtered(name, groups, lib, a.seed, mine) if groups else ([], 0)
        return name, groups, size, mine

    # extraction holds the interpreter lock; the probes are processes of their own
    with concurrent.futures.ThreadPoolExecutor(4) as pool:
        results = list(pool.map(one, paths))
    batches, cur, size, count = [], [], 0, 0
    files = statements = 0
    for name, groups, out, mine in results:
        skipped.update(mine)
        n = sum(1 for g in groups if g[-1][0] == 'S')
        if not n:
            continue
        files += 1
        statements += n
        if cur and (size + out > BATCH_OUTPUT or count + len(groups) > BATCH_COMMANDS):
            batches.append(cur)
            cur, size, count = [], 0, 0
        cur.append((name, groups))
        size += out
        count += len(groups)
    if cur:
        batches.append(cur)
    info = {'test_files': len(paths), 'files': files, 'statements': statements,
            'skipped': dict(skipped), 'batches': batches}
    json.dump(info, open(os.path.join(WORK, 'batches.json'), 'w'))
    shutil.rmtree(os.path.join(WORK, 'probe'))
    print('%d test files read; %d statements from %d of them, %d batches'
          % (len(paths), statements, files, len(batches)))
    for why, n in skipped.most_common():
        print('  skipped %7d  %s' % (n, why))
    return info


# ---------------------------------------------------------------- one batch, one VM

def shown(x):
    def sub(m):
        try:
            return "'%s'" % bytes.fromhex(m[0]).decode()
        except (UnicodeDecodeError, ValueError):
            return m[0]
    return re.sub(r'(?<![0-9A-Za-z#])(?:[0-9A-F]{2}){3,}(?![0-9A-Za-z])|(?<= t)(?:[0-9A-F]{2})+', sub, x)


def blocks(out):
    result, at = {}, 0
    for x in out:
        if x.startswith('say '):
            at = int(x.split()[1])
        result.setdefault(at, []).append(x)
    return result


# Planner paths, as EXPLAIN QUERY PLAN names them: what shows that a path was taken at all.
PATHS = (
    ('full scan', r'^SCAN \S+$'), ('index search', r'^SEARCH .* USING INDEX '),
    ('covering index', r'COVERING INDEX'), ('rowid search', r'USING INTEGER PRIMARY KEY'),
    ('automatic index', r'AUTOMATIC'), ('automatic partial index', r'AUTOMATIC PARTIAL'),
    ('skip-scan', r'ANY\('), ('multi-index OR', r'MULTI-INDEX OR'),
    ('sort', r'TEMP B-TREE FOR ORDER BY'),
    ('partial sort', r'TEMP B-TREE FOR (LAST|RIGHT PART)'), ('group by sorter', r'TEMP B-TREE FOR GROUP BY'),
    ('distinct b-tree', r'TEMP B-TREE FOR (DISTINCT|count\(DISTINCT\))'),
    ('co-routine', r'^CO-ROUTINE'), ('materialize', r'^MATERIALIZE'), ('bloom filter', r'BLOOM FILTER'),
    ('right join', r'RIGHT-JOIN'), ('left join', r'LEFT-JOIN'), ('merge compound', r'^MERGE \('),
    ('compound query', r'^COMPOUND QUERY'), ('list subquery', r'LIST SUBQUERY'),
    ('scalar subquery', r'SCALAR SUBQUERY'), ('correlated', r'CORRELATED'),
    ('recursive CTE', r'RECURSIVE STEP'), ('expression index', r'<expr>'),
    ('index range', r'[<>]\?'), ('reused subquery', r'^REUSE'),
)


def listings(out):
    """What one side said, as counts: the EXPLAIN and EXPLAIN QUERY PLAN listings that came to
    an end, and how many plans took each path."""
    count, seen = collections.Counter(), {}
    for block in blocks(out).values():
        for x in block:
            if x.startswith('tail '):           # what follows is the statement's own answer
                break
            if x.startswith('XP '):
                count['EXPLAIN that fails to prepare'] += 1
            elif x.startswith('rows '):
                pending = seen.pop('plan', None)
                if pending is None:
                    count['EXPLAIN'] += 1
                else:
                    count['EXPLAIN QUERY PLAN'] += 1
                    for tag in pending:
                        count['path: ' + tag] += 1
            elif x.startswith('R '):
                m = re.fullmatch(r'R i\d+ i\d+ i\d+ t([0-9A-F]+)', x)
                if m:
                    detail = bytes.fromhex(m[1]).decode('latin-1')
                    seen.setdefault('plan', set()).update(t for t, p in PATHS if re.search(p, detail))
    return count


def run_batch(a):
    info = json.load(open(os.path.join(WORK, 'batches.json')))
    lines, names = [], []
    for name, groups in info['batches'][a.batch]:
        if lines:
            lines.append('N')
            names.append(name)
        x, _ = flatten(groups)
        lines += x
        names += [name] * len(x)
    ns = types.SimpleNamespace(group='take%03d' % a.batch, no_asserts=a.no_asserts, cmp=a.cmp,
                               seed=a.seed, mutate=a.mutate, ref=a.ref, yardstick=a.yardstick,
                               seconds=a.seconds)
    os.environ['TZ'] = ZONE
    time.tzset()
    run = first.Run(ns)
    got = []
    real = run.guest

    def guest(*args):
        x = real(*args)
        got.append(x)
        return x
    run.guest = guest
    run.compare(lines)
    want = open(os.path.join(run.here, 'Want.TXT')).read().split('\n')[:-1]
    result = {'batch': a.batch, 'commands': len(lines), 'diffs': [], 'fail': run.fail,
              'rows': sum(1 for x in want if x.startswith('R')),
              'writes': sum(1 for x in want if x.startswith('t w')), 'compared': len(want),
              'opcodes': getattr(run, 'opcodes', {}), 'ran': bool(got and got[0] is not None),
              'listings': listings(want)}
    serial = glob.glob(os.path.join(run.here, 'vm', '*.serial'))
    if serial:
        said = re.findall(r'cmd (\d+)', open(serial[0], 'rb').read().decode('latin-1'))
        result['last'] = int(said[-1]) if said else 0

    def sql_of(k):
        line = lines[k - 1] if 0 < k <= len(lines) else ''
        if line[:2] == 'S ':
            return bytes.fromhex(line[2:]).decode('latin-1')
        return line
    if result['ran']:
        w, g = blocks(want), blocks(got[0])
        for k in sorted(set(w) | set(g)):
            x, y = w.get(k, []), g.get(k, [])
            if x == y:
                continue
            i = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)))
            result['diffs'].append({
                'n': k, 'file': names[k - 1] if 0 < k <= len(names) else '?', 'sql': sql_of(k)[:3000],
                'lines': [len(x), len(y)], 'at': i,
                'want': [shown(v)[:300] for v in x[i:i + 4]], 'got': [shown(v)[:300] for v in y[i:i + 4]]})
    else:
        k = result.get('last', 0)
        result['stopped_at'] = {'n': k, 'file': names[k - 1] if 0 < k <= len(names) else '?',
                                'sql': sql_of(k)[:3000]}
    result['throw'] = next((v for v in (got[0] if result['ran'] else []) if v.startswith('THROW')), None)
    json.dump(result, open(os.path.join(WORK, 'result-%03d.json' % a.batch), 'w'))
    for f in glob.glob(os.path.join(run.here, '**', '*.raw'), recursive=True) + \
            glob.glob(os.path.join(run.here, '*.so')):
        os.remove(f)
    if not result['diffs'] and result['ran'] and not run.fail:
        shutil.rmtree(run.here)


# ---------------------------------------------------------------- the differences we can explain

def expected(d):
    """The written reason for a difference, or None."""
    if any('statement is nested too deeply' in x for x in d['got']):
        return 'our stack guard refuses what the original runs'
    return None


def report(a, info, numbers, took):
    total = collections.Counter()
    opcodes, why, open_, broken, consequential = collections.Counter(), collections.Counter(), [], [], 0
    plans = collections.Counter()
    for i in numbers:
        path = os.path.join(WORK, 'result-%03d.json' % i)
        if not os.path.exists(path):
            broken.append('batch %d: no result' % i)
            continue
        r = json.load(open(path))
        for k in ('commands', 'rows', 'writes', 'compared'):
            total[k] += r[k]
        opcodes.update(r['opcodes'])
        plans.update(r.get('listings', {}))
        if not r['ran']:
            at = r['stopped_at']
            broken.append('batch %d stopped in %s at command %d: %s'
                          % (i, at['file'], at['n'], at['sql'][:300]))
        if r['throw']:
            broken.append('batch %d: %s' % (i, r['throw']))
        broken += ['batch %d: %s' % (i, x) for x in r['fail']
                   if not re.match(r'\d+ commands differ|the VM run failed', x)]
        seen = set()
        for d in r['diffs']:
            reason = expected(d)
            if reason:
                why[reason] += 1
                seen.add(d['file'])
            elif d['file'] in seen:
                consequential += 1
                open_.append(dict(d, batch=i, after=True))
            else:
                seen.add(d['file'])
                open_.append(dict(d, batch=i))
    json.dump(open_, open(os.path.join(WORK, 'differences.json'), 'w'), indent=1)
    print('%d batches in %.0f s: %d commands, %d lines compared (%d rows, %d writes)'
          % (len(numbers), took, total['commands'], total['compared'], total['rows'], total['writes']))
    print('%d opcodes ran: %s' % (len(opcodes), ' '.join(sorted(opcodes, key=int))))
    for k, n in sorted(plans.items()):
        print('plans %7d  %s' % (n, k))
    for k, n in why.most_common():
        print('explained %6d  %s' % (n, k))
    firsts = [d for d in open_ if not d.get('after')]
    print('unexplained: %d files (first difference of each), %d more commands after them'
          % (len(firsts), consequential))
    for d in firsts[:15]:
        print('== %s (batch %d, command %d) %s\n   want %s\n   got  %s' % (
            d['file'], d['batch'], d['n'], d['sql'][:200].replace('\n', ' '), d['want'][:2], d['got'][:2]))
    for x in broken:
        print('BROKEN', x)
    return not open_ and not broken


def main():
    p = argparse.ArgumentParser()
    p.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    p.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    p.add_argument('--only', help='regular expression on the test file names')
    p.add_argument('--cap', type=int, default=300, help='commands taken from one file')
    p.add_argument('--seed', type=int, default=14)
    p.add_argument('--seconds', type=int, default=600)
    p.add_argument('--no-asserts', action='store_true')
    p.add_argument('--cmp', action='store_true')
    p.add_argument('--mutate')
    p.add_argument('--reuse', action='store_true', help='keep batches.json')
    p.add_argument('--batches', help='only these, such as 0,3,7')
    p.add_argument('--stop-at-first', action='store_true', help='stop when a batch differs')
    p.add_argument('--batch', type=int, help=argparse.SUPPRESS)
    p.add_argument('--probe', help=argparse.SUPPRESS)
    p.add_argument('--lib', help=argparse.SUPPRESS)
    a = p.parse_args()
    if a.probe:
        return probe(a.probe, a.lib, a.seed)
    if a.batch is not None:
        return run_batch(a)
    os.makedirs(WORK, exist_ok=True)
    if a.reuse:
        info = json.load(open(os.path.join(WORK, 'batches.json')))
    else:
        info = prepare(a)
    numbers = [int(x) for x in a.batches.split(',')] if a.batches else list(range(len(info['batches'])))
    for i in numbers:
        path = os.path.join(WORK, 'result-%03d.json' % i)
        if os.path.exists(path):
            os.remove(path)
    pass_on = ['--ref', a.ref, '--yardstick', a.yardstick, '--seed', str(a.seed),
               '--seconds', str(a.seconds)] + ['--no-asserts'] * a.no_asserts + ['--cmp'] * a.cmp \
        + (['--mutate', a.mutate] if a.mutate else [])
    start, stop = time.time(), []

    def one(i):
        if stop:
            return
        t = time.time()
        log = os.path.join(WORK, 'log-%03d.txt' % i)
        with open(log, 'w') as f:
            subprocess.run([sys.executable, os.path.abspath(__file__), '--batch', str(i)] + pass_on,
                           stdout=f, stderr=subprocess.STDOUT)
        path = os.path.join(WORK, 'result-%03d.json' % i)
        r = json.load(open(path)) if os.path.exists(path) else None
        bad = None if r is None else sum(1 for d in r['diffs'] if not expected(d))
        print('batch %3d: %s, %.0f s' % (i, 'NO RESULT' if r is None else
              'STOPPED' if not r['ran'] else '%d commands, %d differ' % (r['commands'], bad),
              time.time() - t), flush=True)
        if a.stop_at_first and (r is None or not r['ran'] or bad or r['fail']):
            stop.append(i)

    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        list(pool.map(one, numbers))
    if stop:
        print('stopped early: batch %s noticed it' % stop[0])
        return sys.exit(1)
    ok = report(a, info, numbers, time.time() - start)
    print('take_tests.py %s' % ('passed' if ok else 'FAILED'))
    sys.exit(0 if ok else 1)


if __name__ == '__main__':
    main()

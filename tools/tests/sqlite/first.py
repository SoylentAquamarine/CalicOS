#!/usr/bin/env python3
"""Step 13, milestone G, "First SQL": statements run through the public functions in CalicOS
(First.HC) and in the original on this PC. Everything both say must be the same: result rows
with their types, column names, error codes, texts and places, changes and last_insert_rowid,
EXPLAIN and EXPLAIN QUERY PLAN listings, the calls that change a file, and the bytes of the
database files at the end.

    first.py GROUP [--seed N] [--count N] [--no-asserts] [--cmp] [--mutate NAME]

sql     first.sql.
random  statements made from --seed.
deep    deeply nested statements: how much stack they take.
host    a file made by this PC's sqlite3 is read and changed in CalicOS.

--seed also sets the "random" bytes of the VFS on both sides. --cmp loads the file Cmp made
(MakeSqlite.HC) instead of compiling in memory. --mutate puts one deliberate mistake into a
copy of the translation; the test must then FAIL.
"""
import argparse, ctypes as C, os, random, re, shutil, sqlite3, struct, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(HERE, '..', '..', 'sqlite-translate'))
import convtest                                                    # noqa: E402
import pager                                                       # noqa: E402
import step10 as S                                                 # noqa: E402

WORK = os.path.join(S.TOP, 'build', 'sq', 's13')
DB = 'C:/Temp/F.db'
FILES = (DB, 'C:/Temp/Two.db', 'C:/Temp/Copy.db')
P, I, L64 = C.c_void_p, C.c_int, C.c_longlong

MUTATIONS = {
    # name: (file, text in the translation, what it becomes[, how often it is there])
}


def hexs(b):
    b = b.encode() if isinstance(b, str) else b
    return b.hex().upper() or '-'


# ---------------------------------------------------------------- the script

def parse_sql(text):
    """first.sql: a statement starts in the first column, indented lines continue it."""
    items = []
    for line in text.split('\n'):
        if not line.strip() or line.startswith('--'):
            continue
        if line[0] in ' \t' and items:
            items[-1] += '\n' + line
        else:
            items.append(line)
    return items


def ops_of(items):
    """The command lines both sides run."""
    out = []
    for x in items:
        if not x.startswith('.'):
            out.append('S ' + hexs(x))
            continue
        word, _, rest = x.partition(' ')
        if word == '.exec':
            out.append('E ' + hexs(rest))
        elif word == '.late':
            out.append('L ' + hexs(rest))
        elif word == '.twice':
            out.append('T')
        elif word == '.conn':
            out.append('C ' + rest)
        elif word == '.reopen':
            out.append('O')
        elif word == '.bind':
            vals = []
            for v in rest.split():
                kind, _, v = v.partition(':')
                if kind == 'f':
                    v = struct.pack('>d', float(v)).hex().upper()
                elif kind == 't':
                    v = v.encode().hex().upper()
                elif kind == 'b':
                    v = v.upper()
                vals.append(kind + ':' + v)
            out.append('B ' + ' '.join(vals))
        else:
            sys.exit('first.sql: ' + x)
    return out


# ---------------------------------------------------------------- the original's side

class Original(pager.Yard):
    """First.HC's commands on the original, with files held in memory."""

    def __init__(self, lib, files, seed):
        self.seed = seed
        super().__init__(lib, files)
        L = self.L
        for name, res, args in (
                ('sqlite3_open', I, [C.c_char_p, P]), ('sqlite3_close', I, [P]),
                ('sqlite3_prepare_v2', I, [P, P, I, P, P]), ('sqlite3_step', I, [P]),
                ('sqlite3_reset', I, [P]), ('sqlite3_finalize', I, [P]),
                ('sqlite3_exec', I, [P, C.c_char_p, P, P, P]), ('sqlite3_free', None, [P]),
                ('sqlite3_errmsg', P, [P]), ('sqlite3_extended_errcode', I, [P]),
                ('sqlite3_error_offset', I, [P]), ('sqlite3_changes', I, [P]),
                ('sqlite3_total_changes', I, [P]), ('sqlite3_last_insert_rowid', L64, [P]),
                ('sqlite3_get_autocommit', I, [P]), ('sqlite3_column_count', I, [P]),
                ('sqlite3_data_count', I, [P]), ('sqlite3_column_name', P, [P, I]),
                ('sqlite3_column_decltype', P, [P, I]), ('sqlite3_column_type', I, [P, I]),
                ('sqlite3_column_int64', L64, [P, I]),
                ('sqlite3_column_double', C.c_double, [P, I]), ('sqlite3_column_text', P, [P, I]),
                ('sqlite3_column_blob', P, [P, I]), ('sqlite3_column_bytes', I, [P, I]),
                ('sqlite3_bind_parameter_count', I, [P]), ('sqlite3_stmt_readonly', I, [P]),
                ('sqlite3_bind_int64', I, [P, I, L64]), ('sqlite3_bind_double', I, [P, I, C.c_double]),
                ('sqlite3_bind_text', I, [P, I, P, I, P]), ('sqlite3_bind_blob', I, [P, I, P, I, P]),
                ('sqlite3_bind_zeroblob', I, [P, I, I]), ('sqlite3_bind_null', I, [P, I]),
                ('sqlite3_status', I, [I, P, P, I]), ('sqlite3RegisterBuiltinFunctions', None, [])):
            f = getattr(L, name)
            f.restype, f.argtypes = res, args
        L.sqlite3_config(I(9), I(1))            # MEMSTATUS, as First.HC
        L.sqlite3MallocInit()
        L.sqlite3RegisterBuiltinFunctions()
        L.sqlite3_randomness(0, None)
        self.db, self.cur, self.vals, self.twice, self.late = [None, None], 0, [], 0, None
        self.n = 0

        def callback(arg, n, vals, names):
            out = 'cb'
            for i in range(n):
                out += ' %s=%s' % (self.str_(names[i]), self.str_(vals[i]))
            self.out.append(out)
            return 0
        self.callback = C.CFUNCTYPE(I, P, I, C.POINTER(P), C.POINTER(P))(callback)

    # ------------------------------------------------------------ values
    def bytes_(self, p, n):
        if not p:
            return 'null'
        data = C.string_at(p, n)
        return '#%d:%X' % (n, S.fnv(data)) if n > 100 else data.hex().upper()

    def str_(self, p):
        return self.bytes_(p, len(C.string_at(p))) if p else 'null'

    def error(self, what, rc):
        L, db = self.L, self.db[self.cur]
        self.out.append('%s %d %d %d %s' % (what, rc, L.sqlite3_extended_errcode(db),
                                            L.sqlite3_error_offset(db),
                                            self.str_(L.sqlite3_errmsg(db))))

    def status(self):
        L, db = self.L, self.db[self.cur]
        self.out.append('C %d %d %d %d' % (L.sqlite3_changes(db), L.sqlite3_total_changes(db),
                                           L.sqlite3_last_insert_rowid(db),
                                           L.sqlite3_get_autocommit(db)))

    def row(self, st):
        L, out = self.L, 'R'
        for i in range(L.sqlite3_data_count(st)):
            t = L.sqlite3_column_type(st, i)
            if t == 1:
                out += ' i%d' % L.sqlite3_column_int64(st, i)
            elif t == 2:
                out += ' f%X' % struct.unpack(
                    '<Q', struct.pack('<d', L.sqlite3_column_double(st, i)))[0]
            elif t == 3:
                p = L.sqlite3_column_text(st, i)
                out += ' t' + self.bytes_(p, L.sqlite3_column_bytes(st, i))
            elif t == 4:
                p = L.sqlite3_column_blob(st, i)
                out += ' b' + self.bytes_(p, L.sqlite3_column_bytes(st, i))
            else:
                out += ' n'
        self.out.append(out)

    def head(self, st):
        L = self.L
        n = L.sqlite3_column_count(st)
        out = 'N %d %d %d' % (n, L.sqlite3_bind_parameter_count(st), L.sqlite3_stmt_readonly(st))
        for i in range(n):
            out += ' %s:%s' % (self.str_(L.sqlite3_column_name(st, i)),
                               self.str_(L.sqlite3_column_decltype(st, i)))
        self.out.append(out)

    def bind(self, st):
        L = self.L
        transient = P(-1 & (1 << 64) - 1)
        for i, x in enumerate(self.vals):
            kind, v = x[0], x[2:]
            if kind == 'i':
                rc = L.sqlite3_bind_int64(st, i + 1, int(v))
            elif kind == 'f':
                rc = L.sqlite3_bind_double(st, i + 1, struct.unpack('>d', bytes.fromhex(v))[0])
            elif kind in 'tb':
                data = bytes.fromhex(v)
                buf = C.create_string_buffer(data, len(data) + 1)
                f = L.sqlite3_bind_text if kind == 't' else L.sqlite3_bind_blob
                rc = f(st, i + 1, buf, len(data), transient)
            elif kind == 'z':
                rc = L.sqlite3_bind_zeroblob(st, i + 1, int(v))
            else:
                rc = L.sqlite3_bind_null(st, i + 1)
            self.out.append('B %d' % rc)

    def steps(self, st):
        n = 0
        while True:
            rc = self.L.sqlite3_step(st)
            if rc != 100:
                break
            if n < 2000:
                self.row(st)
            n += 1
        self.out.append('rows %d' % n)
        self.error('D', rc)

    def prepare(self, buf, at):
        st, tail = P(), P()
        rc = self.L.sqlite3_prepare_v2(self.db[self.cur], C.addressof(buf) + at, -1,
                                       C.byref(st), C.byref(tail))
        return rc, st.value, (tail.value - C.addressof(buf)) if tail.value else None

    # ------------------------------------------------------------ the commands
    def explain(self, prefix, sql):
        buf = C.create_string_buffer(prefix + sql)
        rc, st, _ = self.prepare(buf, 0)
        if rc:
            self.error('XP', rc)
        elif st:
            self.steps(st)
            self.L.sqlite3_finalize(st)

    def statement(self, sql):
        head = sql.lstrip(b' \n').upper()
        if not head.startswith(b'PRAGMA') and not head.startswith(b'EXPLAIN'):
            self.explain(b'EXPLAIN ', sql)
            self.explain(b'EXPLAIN QUERY PLAN ', sql)
        buf = C.create_string_buffer(sql)
        at = 0
        while at < len(sql):
            rc, st, tail = self.prepare(buf, at)
            self.out.append('tail %d stmt %d' % (-1 if tail is None else tail, bool(st)))
            self.error('P', rc)
            if rc:
                break
            if st:
                self.head(st)
                self.bind(st)
                self.steps(st)
                for _ in range(self.twice):
                    self.out.append('reset %d' % self.L.sqlite3_reset(st))
                    self.steps(st)
                self.error('F', self.L.sqlite3_finalize(st))
                self.status()
            if tail is None or tail == at:
                break
            at = tail

    def exec_(self, sql):
        err = P()
        rc = self.L.sqlite3_exec(self.db[self.cur], sql, self.callback, None, C.byref(err))
        self.out.append('exec %d %s' % (rc, self.str_(err.value)))
        self.L.sqlite3_free(err)
        self.status()

    def open_(self):
        for i in range(2):
            db = P()
            rc = self.L.sqlite3_open(DB.encode(), C.byref(db))
            self.out.append('open %d' % rc)
            self.db[i] = db.value
        self.cur = 0

    def close(self):
        if self.late:
            self.out.append('late-finalize %d' % self.L.sqlite3_finalize(self.late))
            self.late = None
        for i in range(2):
            self.out.append('close %d' % self.L.sqlite3_close(self.db[i]))

    def late_step(self):
        if self.late:
            self.steps(self.late)
            self.head(self.late)
            self.error('F', self.L.sqlite3_finalize(self.late))
            self.late = None

    def command(self, w):
        cmd = w[0]
        if cmd in 'SE':
            sql = bytes.fromhex(w[1])
            (self.statement if cmd == 'S' else self.exec_)(sql)
            self.late_step()
            self.vals, self.twice = [], 0
        elif cmd == 'L':
            buf = C.create_string_buffer(bytes.fromhex(w[1]))
            rc, self.late, _ = self.prepare(buf, 0)
            self.error('P', rc)
        elif cmd == 'B':
            self.vals += w[1:]
        elif cmd == 'T':
            self.twice = 1
        elif cmd == 'C':
            self.cur = int(w[1])
        elif cmd == 'O':
            self.close()
            self.open_()

    def run_all(self, lines):
        cur, high = I(0), I(0)
        self.L.sqlite3_status(9, C.byref(cur), C.byref(high), 0)
        base = cur.value
        self.open_()
        for n, line in enumerate(lines, 1):
            if os.environ.get('FIRST_TRACE'):
                print(n, line[:80], file=sys.stderr, flush=True)
            self.out.append('say %d' % n)
            self.command(line.split())
        self.close()
        self.L.sqlite3_status(9, C.byref(cur), C.byref(high), 0)
        self.out.append('allocs %d' % (cur.value - base))


# ---------------------------------------------------------------- CalicOS's side

def externs(out, names):
    """A program that Loads the compiled file gives each function it calls one extern. Those
    Sqlite.HH has already (a second one would bind to nothing) are left out."""
    have = set(re.findall(r'^extern [^(]*?(\w+)\(', open(os.path.join(out, 'Sqlite.HH')).read(),
                          re.M))
    src = ''.join(open(os.path.join(out, f), encoding='latin-1').read()
                  for f in sorted(os.listdir(out)) if f.endswith('.HC'))
    lines = []
    for n in names:
        if n in have:
            continue
        m = re.search(r'^([A-Za-z_][\w ]*?\**)(?<![\w])' + n + r'(\(.*\))\s*$', src, re.M)
        assert m, n
        lines.append('extern %s %s%s;' % (m[1].strip(), n, m[2]))
    return lines


def called():
    """The database's functions First.HC and VfsShim.HC name."""
    text = ''.join(open(os.path.join(HERE, f)).read() for f in ('First.HC', 'VfsShim.HC'))
    return sorted(set(re.findall(r'\b(sqlite3_\w+)\b(?=[(;)])', text)) - {'sqlite3_vfs'})


def node_class(out):
    """The layer's list of open files, which the job counts: its class isn't in Sqlite.HH."""
    text = open(os.path.join(out, 'os_calicos.HC'), encoding='latin-1').read()
    found = re.findall(r'^class \w+.*?^\};', text, re.M | re.S)
    return found[:[x.split()[1] for x in found].index('CSqNode') + 1]


def job_text(out, cmp):
    head = ['I64 sq_opc[256];', 'F64 fi_t=tS;']
    if cmp:
        head += ['#include "C:/Temp/Sq/MakeSqlite"', 'F64 fi_made=tS-fi_t;',
                 '#include "C:/Temp/Sq/Sqlite.HH"'] + externs(out, called()) + \
            node_class(out) + ['extern CSqNode *sq_os_nodes;', 'extern Csqlite3_vfs sq_os_vfs;']
    else:
        head += ['#include "C:/Temp/Sq/Files"', 'SqInitTables;', 'F64 fi_made=tS-fi_t;']
    head += ['#include "C:/Temp/TLib"', '#include "C:/Temp/VfsShim"',
             'I64 FiFiles()', '{//Files the operating system layer holds open.',
             '  CSqNode *n=sq_os_nodes;', '  I64 count=0;', '  while (n) {', '    count++;',
             '    n=n->next;', '  }', '  return count;', '}',
             'U0 FiOpcodes()', '{', '  I64 i;', '  for (i=0;i<256;i++)', '    if (sq_opc[i])',
             '      TOut(" %d:%d",i,sq_opc[i]);', '}',
             '#include "C:/Temp/First"', 'sqlite3_config(9,1);', 'FiMain;',
             'SqSerial("SQ-MADE %6.2f\\n",fi_made);']
    return '\n'.join(head) + '\n'


class Run:
    def __init__(self, a):
        self.a = a
        tag = a.group + ('-noassert' if a.no_asserts else '') + ('-cmp' if a.cmp else '') \
            + '-s%d' % a.seed + ('-' + a.mutate if a.mutate else '')
        self.tag = tag
        self.here = os.path.join(WORK, tag)
        shutil.rmtree(self.here, ignore_errors=True)
        os.makedirs(self.here)
        # The yardstick: the original with the options of the translation (the depth limit too),
        # built once, outside the repository.
        more = ['SQLITE_MAX_EXPR_DEPTH=100'] + ([] if a.no_asserts else ['SQLITE_DEBUG'])
        folder = os.path.join(os.path.expanduser(a.yardstick),
                              'first-noassert' if a.no_asserts else 'first')
        self.lib = convtest.yardstick(os.path.expanduser(a.ref), folder, more)
        S.WORK = self.here                      # its own translation, image and VM folder
        out = S.translate(a.ref, asserts=not a.no_asserts)
        if a.mutate:
            file, old, new, times = (MUTATIONS[a.mutate] + (1,))[:4]
            path = os.path.join(out, file)
            text = open(path).read()
            if text.count(old) != times:
                sys.exit('mutation %s: the text is there %d times' % (a.mutate, text.count(old)))
            open(path, 'w').write(text.replace(old, new))
        if not a.cmp:                           # count what the engine executes
            path = os.path.join(out, 'vdbe.HC')
            text = open(path).read()
            mark = '    nVmStep++;\n'
            assert text.count(mark) == 1
            open(path, 'w').write(text.replace(mark, mark + '    sq_opc[pOp->opcode]++;\n'))
        self.out = out
        self.base = S.guest_base(out)
        disk = '%s@@%d' % (self.base, S.PART)
        S.run('mcopy', '-o', '-i', disk, os.path.join(HERE, 'First.HC'), '::/Temp/First.HC')
        self.fail = []

    def compare(self, lines, initial=None):
        """Run the command lines on both sides. Returns the files CalicOS left, by name."""
        a, here, fail = self.a, self.here, self.fail
        initial = initial or {}
        lib = os.path.join(here, 'liboriginal.so')     # its own globals: the PRNG, the heap
        shutil.copy(self.lib, lib)
        o = Original(lib, initial, a.seed)
        o.run_all(lines)
        want = o.out
        open(os.path.join(here, 'Want.TXT'), 'w').write('\n'.join(want) + '\n')
        open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(lines) + '\n')
        open(os.path.join(here, 'Seed.TXT'), 'w').write('%d' % a.seed)
        job = os.path.join(here, 'Job.HC')
        open(job, 'w').write(job_text(self.out, a.cmp))
        inputs = [(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT'),
                  (os.path.join(here, 'Seed.TXT'), '/Temp/Seed.TXT')]
        for name, data in initial.items():
            p = os.path.join(here, 'in-' + name.split('/')[-1])
            open(p, 'wb').write(data)
            inputs.append((p, name[2:]))
        got_file = os.path.join(here, 'Test.TXT')
        outs = [(n[2:], os.path.join(here, 'out-' + n.split('/')[-1])) for n in FILES if n in o.files]
        name = 's13-' + self.tag[:28]
        t0 = time.time()
        if not S.vm(name, self.base, job, inputs=inputs,
                    outputs=[('/Temp/Test.TXT', got_file)] + outs, seconds=a.seconds):
            fail.append('the VM run failed')
        took = time.time() - t0
        serial = os.path.join(here, 'vm', name + '.serial')
        serial = open(serial, 'rb').read().decode('latin-1') if os.path.exists(serial) else ''
        made = re.search(r'SQ-MADE +([\d.]+)', serial)
        warned = [x for x in S.vm_log(name).split('\n') if 'WARNING' in x]
        if warned:                              # the compiler's warnings are faults too
            fail.append('%d compiler warnings: %s' % (len(warned), warned[0][-100:]))
        if not os.path.exists(got_file):
            print(S.vm_log(name)[-3000:])
            print(serial[-600:])
            fail.append('no results (see %s/vm)' % here)
            return {}
        got = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
        if not (got and got.pop().startswith('END ')):
            fail.append('the results are cut off')
        opcodes = ''
        for x in got:
            if x.startswith('# opcodes'):
                opcodes = x[10:]
            elif x.startswith('# '):
                print('CalicOS:', x[2:])
                if x.startswith('# files ') and x != '# files 0':
                    fail.append('files left open')
        got = [x for x in got if not x.startswith('# ')]
        print('CalicOS: compiled and set up in %s s; VM %.0f s' % (made[1] if made else '?', took))
        self.opcodes = {int(k): int(v) for k, v in (p.split(':') for p in opcodes.split())}
        bad = self.differences(want, got, lines)
        traced = [x for x in want if x.startswith('t ')]
        print('%d commands; %d lines compared (%d rows, %d VFS calls, %d writes): %d commands '
              'differ' % (len(lines), len(want), sum(1 for x in want if x.startswith('R')),
                          len(traced), sum(1 for x in traced if x.startswith('t w')), bad))
        if bad:
            fail.append('%d commands differ (see %s/diff.txt)' % (bad, here))
        files = {}
        for n in FILES:
            if n not in o.files:
                continue
            p = os.path.join(here, 'out-' + n.split('/')[-1])
            data = open(p, 'rb').read() if os.path.exists(p) else None
            mine = bytes(o.files[n])
            # an empty file does not come back through FileFind's eyes, but mtools copies it
            if data != mine:
                fail.append('%s: %s bytes here, %d in the original, first difference at %s'
                            % (n, None if data is None else len(data), len(mine),
                               next((i for i in range(min(len(data or b''), len(mine)))
                                     if data[i] != mine[i]), 'the end')))
            else:
                print('%s: %d bytes, the same as the original\'s' % (n, len(data)))
            if data is not None:
                files[n] = p
        return files

    def differences(self, want, got, lines):
        def blocks(out):
            result, at = {}, 0
            for x in out:
                if x.startswith('say '):
                    at = int(x.split()[1])
                result.setdefault(at, []).append(x)
            return result

        def shown(x):
            def sub(m):
                try:
                    return "'%s'" % bytes.fromhex(m[0]).decode()
                except (UnicodeDecodeError, ValueError):
                    return m[0]
            return re.sub(r'(?<![0-9A-Za-z#])(?:[0-9A-F]{2}){3,}(?![0-9A-Za-z])|(?<= t)(?:[0-9A-F]{2})+',
                          sub, x)
        w, g = blocks(want), blocks(got)
        bad = [k for k in sorted(set(w) | set(g)) if w.get(k) != g.get(k)]
        if bad:
            with open(os.path.join(self.here, 'diff.txt'), 'w') as f:
                for k in bad[:200]:
                    line = lines[k - 1] if 0 < k <= len(lines) else ''
                    parts = line.split()
                    sql = bytes.fromhex(parts[1]).decode() if parts and parts[0] in 'SEL' else line
                    a, b = w.get(k, []), g.get(k, [])
                    i = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]),
                             min(len(a), len(b)))
                    f.write('== command %d: %s\n   %d/%d lines, differ from line %d\n'
                            % (k, sql[:400], len(a), len(b), i))
                    for x in a[i:i + 4]:
                        f.write('   want %s\n' % shown(x)[:300])
                    for x in b[i:i + 4]:
                        f.write('   got  %s\n' % shown(x)[:300])
            print(open(os.path.join(self.here, 'diff.txt')).read()[:5000])
        return len(bad)


def host_check(files):
    """Every file made in CalicOS opens on this PC."""
    fail = []
    for name, path in files.items():
        copy = path + '.check'
        shutil.copy(path, copy)
        db = sqlite3.connect(copy)
        try:
            res = db.execute('PRAGMA integrity_check').fetchall()
            tables = [r[0] for r in db.execute(
                "SELECT name FROM sqlite_schema WHERE type='table'")]
            rows = sum(db.execute('SELECT count(*) FROM "%s"' % t.replace('"', '""')).fetchone()[0]
                       for t in tables)
            print('%s on this PC (SQLite %s): integrity_check %s, %d tables, %d rows'
                  % (name, sqlite3.sqlite_version, res[0][0], len(tables), rows))
            if res != [('ok',)]:
                fail.append('%s: integrity_check: %s' % (name, res[:3]))
        except sqlite3.Error as x:
            fail.append('%s does not open on this PC: %s' % (name, x))
        finally:
            db.close()
            os.remove(copy)
    return fail


# ---------------------------------------------------------------- the groups

def group_sql(run):
    items = parse_sql(open(os.path.join(HERE, 'first.sql')).read())
    print('first.sql: %d statements' % sum(1 for x in items if not x.startswith('.')))
    files = run.compare(ops_of(items))
    run.fail += host_check(files)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('group', choices=sorted(GROUPS))
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    ap.add_argument('--seed', type=int, default=3)
    ap.add_argument('--count', type=int, default=400)
    ap.add_argument('--seconds', type=int, default=300)
    ap.add_argument('--no-asserts', action='store_true')
    ap.add_argument('--cmp', action='store_true')
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    a = ap.parse_args()
    run = Run(a)
    GROUPS[a.group](run)
    names = dict((int(n), o) for o, n in re.findall(
        r'#define OP_(\w+) (\d+)', open(os.path.join(run.out, 'Sqlite.HH')).read()))
    if getattr(run, 'opcodes', None):
        with open(os.path.join(run.here, 'opcodes.txt'), 'w') as f:
            for k in sorted(run.opcodes):
                f.write('%s %d\n' % (names[k], run.opcodes[k]))
        print('%d different opcodes ran' % len(run.opcodes))
    for x in run.fail:
        print('FAIL:', x)
    print('%s: %s' % (run.tag, 'FAILED' if run.fail else 'passed'))
    for f in ('guest.raw',):
        p = os.path.join(run.here, f)
        if os.path.exists(p):
            os.remove(p)
    for f in os.listdir(os.path.join(run.here, 'vm')):
        if f.endswith('.raw'):
            os.remove(os.path.join(run.here, 'vm', f))
    sys.exit(1 if run.fail else 0)


GROUPS = {'sql': group_sql}

if __name__ == '__main__':
    main()

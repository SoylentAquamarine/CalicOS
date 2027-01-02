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
left    CalicOS only: what the left-out statements say, and statements nested past the stack.
tasks   CalicOS only (Tasks.HC): the lock and the FPU word of runtime/Api.HC.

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

WORK = os.path.join(S.SQ, 's13')
DB = 'C:/Temp/F.db'
FILES = (DB, 'C:/Temp/Two.db', 'C:/Temp/Copy.db')
P, I, L64 = C.c_void_p, C.c_int, C.c_longlong

MUTATIONS = {
    # name: (file, text in the translation, what it becomes[, how often it is there])
    'offset': ('select.HC', 'sqlite3VdbeAddOp3(v,OP_IfPos,iOffset,iContinue,1);',
               'sqlite3VdbeAddOp3(v,OP_IfPos,iOffset,iContinue,2);'),
    'avg': ('func.HC', 'r/ToF64(p->cnt)', 'r/ToF64(p->cnt+1)'),
    'cost': ('where.HC', 'pNew->nOut += nInMul + nIn;', 'pNew->nOut += nInMul;'),
    'reverse': ('wherecode.HC', 'bRev = (pWInfo->revMask >> iLevel) & 1;', 'bRev = 0;'),
    'replace': ('insert.HC', 'if (onError == OE_Replace && onError != (overrideError | 0) && pTab->pIndex) {',
                'if (onError == OE_Fail && onError != (overrideError | 0) && pTab->pIndex) {'),
    'unary': ('parse.HC', '(SQTK_UPLUS - SQTK_PLUS)', '(SQTK_UPLUS - SQTK_PLUS + 1)'),
    'fkcount': ('fkey.HC', 'sqlite3VdbeAddOp2(v,OP_FkCounter,pFKey->isDeferred,nIncr);',
                'sqlite3VdbeAddOp2(v,OP_FkCounter,pFKey->isDeferred,0);', 2),
    # for take_tests.py (step 14)
    'sumover': ('func.HC', '          p->ovrfl = 1;', '          p->ovrfl = 0;'),
    'likebound': ('whereexpr.HC', 'zNew[iTo - 1]++;', 'zNew[iTo - 1]+=2;'),
    'autoindex': ('where.HC', 'pNew->rSetup = rLogSize + rSize;', 'pNew->rSetup = rLogSize + rSize + 40;'),
    'sortcost': ('where.HC', 'rSortCost = nRow + nCol;', 'rSortCost = nRow + nCol + 40;'),
    'winapp': ('window.HC', 'sqlite3VdbeAddOp2(v,OP_AddImm,pWin->regApp + 1 - bInverse,1);',
               'sqlite3VdbeAddOp2(v,OP_AddImm,pWin->regApp + 1 - bInverse,2);'),
    'windesc': ('window.HC', '      op = OP_Le;\n', '      op = OP_Lt;\n'),
    # these three are for the groups tasks and left
    'fpu': ('Api.HC', 'return SqFpuEnter;', 'return Fstcw;'),
    'lock': ('Api.HC', 'while (sq_api_depth && ', 'while (FALSE && '),
    'guard': ('Runtime.HC', 'sp-base<SQ_STACK_MARGIN', 'sp-base<0'),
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
        self.oom, self.oom_sticky = -1, 0
        if 'C:/Temp/Oom.TXT' in files:
            self.mem_hook()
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

    # ------------------------------------------------------------ step 16 (Stress.HC)
    def mem_hook(self):
        MALLOC, REALLOC = C.CFUNCTYPE(P, I), C.CFUNCTYPE(P, P, I)

        class Methods(C.Structure):
            _fields_ = [(n, P) for n in ('xMalloc', 'xFree', 'xRealloc', 'xSize', 'xRoundup',
                                         'xInit', 'xShutdown', 'pAppData')]
        real, wrap = Methods(), Methods()
        self.L.sqlite3_config(I(5), C.byref(real))
        C.memmove(C.byref(wrap), C.byref(real), C.sizeof(Methods))
        malloc, realloc = MALLOC(real.xMalloc), REALLOC(real.xRealloc)

        def fail():
            if self.oom < 0:
                return False
            if self.oom:
                self.oom -= 1
                return False
            if not self.oom_sticky:
                self.oom = -1
            return True
        a = MALLOC(lambda n: None if fail() else malloc(n))
        b = REALLOC(lambda p, n: None if fail() else realloc(p, n))
        wrap.xMalloc, wrap.xRealloc = C.cast(a, P), C.cast(b, P)
        self.hooks = (a, b, wrap)
        self.L.sqlite3_config(I(4), C.byref(wrap))

    def extra(self, w):
        cmd = w[0]
        if cmd == 'K':
            self.left, self.torn = int(w[1]), int(w[2])
        elif cmd == 'V':
            self.close()
            self.out.append('cut %d' % self.dead)
            cur, high = I(0), I(0)
            self.L.sqlite3_status(9, C.byref(cur), C.byref(high), 0)
            self.out.append('held %d' % cur.value)
            self.dead, self.torn, self.left = False, 0, -1
            self.open_()
        elif cmd == 'J':
            self.fkind, self.fn, self.frc, self.fsticky = w[1], int(w[2]), int(w[3]), int(w[4])
        elif cmd == 'M':
            self.oom, self.oom_sticky = int(w[1]), int(w[2])
        elif cmd == 'G':
            self.close()
            self.files.pop(DB, None)
            self.files.pop(DB + '-journal', None)
            self.locks.clear()
            self.files[DB] = bytearray(self.files[w[1]])
            self.open_()
        elif cmd == 'A':
            cur, high = I(0), I(0)
            self.L.sqlite3_status(9, C.byref(cur), C.byref(high), 0)
            self.out.append('held %d' % cur.value)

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
        elif cmd == 'N':
            self.new_()
        else:
            self.extra(w)

    def new_(self):
        """FiNew of First.HC: what the database files hold, then none."""
        self.close()
        for i, name in enumerate(FILES):
            data = bytes(self.files.get(name, b''))
            self.out.append('db %d %d %X' % (i, len(data), S.fnv(data)) if data
                            else 'db %d -' % i)
        self.files.clear()
        self.locks.clear()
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
    power = ['extern I64 SqOsFlush(CSqNode *n);', 'extern CSqNode *sq_os_held;'] if cmp else []
    head += ['#include "C:/Temp/TLib"', '#include "C:/Temp/VfsShim"', 'I64 sq_t_lost=0;'] + power + [
             '#include "C:/Temp/Power"',
             'I64 FiFiles()', '{//Files the operating system layer holds open.',
             '  CSqNode *n=sq_os_nodes;', '  I64 count=0;', '  while (n) {', '    count++;',
             '    n=n->next;', '  }', '  return count;', '}',
             'U0 FiOpcodes()', '{', '  I64 i;', '  for (i=0;i<256;i++)', '    if (sq_opc[i])',
             '      TOut(" %d:%d",i,sq_opc[i]);', '}',
             'MemSet(sq_opc,0,256*8);', '#include "C:/Temp/First"', 'sqlite3_config(9,1);', 'FiMain;',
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
        if getattr(a, 'yard', True):            # full.py needs none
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
        for f in ('First.HC', 'Stress.HC', 'Power.HC'):
            S.run('mcopy', '-o', '-i', disk, os.path.join(HERE, f), '::/Temp/' + f)
        self.fail = []

    def guest(self, lines, initial, copy_out):
        """Run the command lines in CalicOS. Returns the lines that are compared (None: no
        results) and leaves the files of copy_out in the run's folder."""
        a, here, fail = self.a, self.here, self.fail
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
        outs = [(n[2:], os.path.join(here, 'out-' + n.split('/')[-1])) for n in copy_out]
        name = 's13-' + self.tag[:28]
        t0 = time.time()
        if not S.vm(name, self.base, job, inputs=inputs,
                    outputs=[('/Temp/Test.TXT', got_file)] + outs, seconds=a.seconds):
            fail.append('the VM run failed')
        took = time.time() - t0
        serial = os.path.join(S.vms(), name + '.serial')
        serial = open(serial, 'rb').read().decode('latin-1') if os.path.exists(serial) else ''
        made = re.search(r'SQ-MADE +([\d.]+)', serial)
        warned = [x for x in S.vm_log(name).split('\n') if 'WARNING' in x]
        if warned:                              # the compiler's warnings are faults too
            fail.append('%d compiler warnings: %s' % (len(warned), warned[0][-100:]))
        if not os.path.exists(got_file):
            print(S.vm_log(name)[-3000:])
            print(serial[-600:])
            fail.append('no results (see %s/vm)' % here)
            return None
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
        return got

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
        got = self.guest(lines, initial, [n for n in FILES if n in o.files])
        if got is None:
            return {}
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
                    sql = bytes.fromhex(parts[1]).decode(errors='replace') if parts and parts[0] in 'SEL' else line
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


# ---------------------------------------------------------------- random statements

COLS = ('a', 'b', 'c', 'd')


class Maker:
    """Statements from a seed, over three tables. Many fail: that is compared too."""

    def __init__(self, seed):
        self.r = random.Random(seed)

    def value(self):
        r = self.r
        return r.choice((
            'NULL', '0', '1', '-1', str(r.randrange(-1000, 1000)), str(r.randrange(10)),
            '9223372036854775807', '-9223372036854775808', '4294967296',
            '%d.%d' % (r.randrange(-99, 99), r.randrange(1000)), '1e%d' % r.randrange(-20, 20),
            "'%s'" % ''.join(r.choice('abAB %_1.e-') for _ in range(r.randrange(6))),
            "x'%s'" % ''.join(r.choice('0123456789ABCDEF') * 2 for _ in range(r.randrange(4)))))

    def expr(self, names, depth=0):
        r = self.r
        if depth > 2 or r.random() < 0.3:
            return r.choice(names) if names and r.random() < 0.65 else self.value()
        e = lambda: self.expr(names, depth + 1)
        k = r.randrange(13)
        if k == 0:
            return '(%s %s %s)' % (e(), r.choice(('+', '-', '*', '/', '%', '||', '&', '|', '<<', '>>')), e())
        if k == 1:
            return '(%s %s %s)' % (e(), r.choice(('=', '<>', '<', '<=', '>', '>=', 'IS', 'IS NOT')), e())
        if k == 2:
            return '(%s %s %s)' % (e(), r.choice(('AND', 'OR')), e())
        if k == 3:
            return 'CASE WHEN %s THEN %s ELSE %s END' % (e(), e(), e())
        if k == 4:
            return 'CAST(%s AS %s)' % (e(), r.choice(('INTEGER', 'REAL', 'TEXT', 'BLOB', 'NUMERIC')))
        if k == 5:
            f = r.choice(('abs', 'length', 'upper', 'lower', 'typeof', 'quote', 'hex', 'round',
                          'trim', 'sign', 'unicode', 'octet_length', 'likely'))
            return '%s(%s)' % (f, e())
        if k == 6:
            f = r.choice(('coalesce', 'ifnull', 'nullif', 'instr', 'max', 'min', 'round', 'substr'))
            return '%s(%s, %s)' % (f, e(), e())
        if k == 7:
            return '%s %sIN (%s, %s, %s)' % (e(), r.choice(('', 'NOT ')), e(), e(), e())
        if k == 8:
            return '%s BETWEEN %s AND %s' % (e(), e(), e())
        if k == 9:
            return '%s %s %s' % (e(), r.choice(('LIKE', 'GLOB', 'NOT LIKE')), e())
        if k == 10:
            return 'printf(%s, %s)' % (r.choice(("'%d'", "'%.3f'", "'%!.15g'", "'%s|%q'", "'%08.2e'")), e())
        if k == 11:
            return '(SELECT %s FROM t2 WHERE t2.a=%s LIMIT 1)' % (r.choice(COLS), e())
        return r.choice(('- %s', 'NOT %s', '~ %s', '%s IS NULL', '%s NOT NULL',
                         '%s COLLATE NOCASE')) % e()

    def where(self, names):
        r = self.r
        if r.random() < 0.3:
            return ''
        if r.random() < 0.5:
            return ' WHERE %s %s %s' % (r.choice(names), r.choice(('=', '<', '>', '<=', '>=')), self.value())
        return ' WHERE ' + self.expr(names)

    def select(self, depth=0):
        r = self.r
        t = r.choice(('t1', 't2', 't3'))
        names = list(COLS)
        src = t
        if r.random() < 0.3:
            u = r.choice(('t1', 't2', 't3'))
            names = ['x.' + c for c in COLS] + ['y.' + c for c in COLS]
            src = '%s x %s %s y ON x.%s=y.%s' % (t, r.choice(('JOIN', 'LEFT JOIN', 'RIGHT JOIN',
                                                             'FULL JOIN', 'CROSS JOIN')), u,
                                               r.choice(COLS), r.choice(COLS))
        kind = r.randrange(5)
        if kind == 0:
            g = r.choice(names)
            return ('SELECT %s, count(*), count(%s), min(%s), max(%s), total(%s), '
                    'group_concat(%s) FROM %s%s GROUP BY 1%s ORDER BY 1'
                    % (g, r.choice(names), r.choice(names), r.choice(names), r.choice(names),
                       r.choice(names), src, self.where(names),
                       r.choice(('', ' HAVING count(*)>1'))))
        if kind == 1:
            win = 'PARTITION BY %s ORDER BY %s, %s' % tuple(r.choice(names) for _ in range(3))
            f = r.choice(('row_number()', 'rank()', 'dense_rank()', 'count(*)', 'ntile(3)',
                          'lag(%s)' % r.choice(names), 'max(%s)' % r.choice(names),
                          'first_value(%s)' % r.choice(names), 'cume_dist()'))
            frame = r.choice(('', ' ROWS BETWEEN 2 PRECEDING AND 1 FOLLOWING',
                              ' GROUPS CURRENT ROW EXCLUDE GROUP',
                              ' RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW'))
            return 'SELECT %s, %s OVER (%s%s) FROM %s%s' % (r.choice(names), f, win, frame, src,
                                                          self.where(names))
        if kind == 2 and depth < 1:
            return '%s %s %s' % (
                'SELECT a, b FROM %s%s' % (t, self.where(list(COLS))),
                r.choice(('UNION', 'UNION ALL', 'INTERSECT', 'EXCEPT')),
                'SELECT c, d FROM %s%s ORDER BY 1, 2' % (r.choice(('t1', 't2', 't3')),
                                                       self.where(list(COLS))))
        cols = ', '.join(self.expr(names) for _ in range(r.randrange(1, 4)))
        order = ''
        if r.random() < 0.6:
            order = ' ORDER BY %s%s, %s' % (r.choice(names), r.choice(('', ' DESC', ' NULLS LAST')),
                                            r.choice(names))
            if r.random() < 0.4:
                order += ' LIMIT %d OFFSET %d' % (r.randrange(8), r.randrange(4))
        return 'SELECT %s%s FROM %s%s%s' % (r.choice(('', 'DISTINCT ')), cols, src,
                                          self.where(names), order)

    def statements(self, count):
        r = self.r
        out = ['CREATE TABLE t1(a INTEGER PRIMARY KEY, b, c TEXT, d REAL)',
               'CREATE TABLE t2(a INT, b TEXT COLLATE NOCASE, c NUMERIC, d BLOB, UNIQUE(a, b))',
               'CREATE TABLE t3(a, b, c, d, PRIMARY KEY(a, b)) WITHOUT ROWID',
               'CREATE INDEX t1b ON t1(b, c)', 'CREATE INDEX t2c ON t2(c DESC) WHERE c NOT NULL',
               'CREATE INDEX t3d ON t3(d, c)']
        for t in ('t1', 't2', 't3'):
            for i in range(25):
                vals = [self.value() for _ in COLS]
                vals[0] = str(i) if i % 5 else vals[0]
                out.append('INSERT OR IGNORE INTO %s VALUES(%s)' % (t, ', '.join(vals)))
        while len(out) < count:
            k = r.random()
            t = r.choice(('t1', 't2', 't3'))
            if k < 0.62:
                out.append(self.select())
            elif k < 0.70:
                out.append('INSERT %sINTO %s VALUES(%s)%s' % (
                    r.choice(('', 'OR IGNORE ', 'OR REPLACE ', 'OR FAIL ')), t,
                    ', '.join(self.value() for _ in COLS),
                    r.choice(('', ' RETURNING *', ''))))
            elif k < 0.73:
                out.append('INSERT INTO %s SELECT * FROM %s WHERE true ON CONFLICT DO %s' % (
                    t, r.choice(('t1', 't2', 't3')),
                    r.choice(('NOTHING', 'UPDATE SET d=excluded.d'))))
            elif k < 0.81:
                out.append('UPDATE %s%s SET %s=%s%s' % (
                    r.choice(('', 'OR IGNORE ', 'OR REPLACE ')), t, r.choice(COLS),
                    self.expr(list(COLS)), self.where(list(COLS))))
            elif k < 0.86:
                out.append('DELETE FROM %s%s' % (t, self.where(list(COLS))))
            elif k < 0.93:
                out.append(r.choice(('BEGIN', 'COMMIT', 'ROLLBACK', 'SAVEPOINT s', 'RELEASE s',
                                     'ROLLBACK TO s')))
            elif k < 0.95:
                out.append(r.choice(('ANALYZE', 'REINDEX', 'VACUUM', 'PRAGMA integrity_check')))
            elif k < 0.97:
                out.append(r.choice(('DROP INDEX t1b', 'CREATE INDEX t1b ON t1(b, c)',
                                     'DROP INDEX t2c', 'CREATE INDEX t2e ON t2(length(b), a)')))
            else:
                out.append('WITH RECURSIVE g(x) AS (SELECT %d UNION ALL SELECT x+1 FROM g WHERE x<%d) '
                           'INSERT OR IGNORE INTO %s SELECT x, x%%7, printf(\'%%.*c\', x%%%d, \'q\'), '
                           'x/3.0 FROM g' % (r.randrange(50, 100), r.randrange(150, 500), t,
                                           r.randrange(1, 900)))
        out.append('PRAGMA integrity_check')
        return out


def group_random(run):
    items = Maker(run.a.seed).statements(run.a.count)
    files = run.compare(ops_of(items))
    run.fail += host_check(files)


# ---------------------------------------------------------------- deep statements

def chain(n):
    """n tables, each with a trigger that inserts into the next: compiled by recursion."""
    return ['CREATE TABLE c%d(a)' % i for i in range(n + 1)] + [
        'CREATE TRIGGER g%d AFTER INSERT ON c%d BEGIN INSERT INTO c%d VALUES(new.a+1); END'
        % (i, i, i + 1) for i in range(n)] + ['INSERT INTO c0 VALUES(1)', 'SELECT a FROM c%d' % n]


def deep_items():
    n = 99
    items = ['CREATE TABLE t(a INTEGER PRIMARY KEY, b)', 'INSERT INTO t VALUES(1,2),(2,3),(3,4)']
    items += [
        'SELECT ' + '(' * 500 + '1' + ')' * 500,
        'SELECT ' + '1+' * n + '1',
        'SELECT ' + '1+' * (n + 1) + '1',
        'SELECT ' + 'abs(' * 90 + 'a' + ')' * 90 + ' FROM t',
        'SELECT ' + 'CASE WHEN a THEN ' * 80 + 'a' + ' END' * 80 + ' FROM t',
        'SELECT ' + '(SELECT ' * 40 + 'max(a) FROM t' + ')' * 40,
        'SELECT * FROM ' + '(SELECT * FROM ' * 40 + 't' + ')' * 40,
        'SELECT a FROM t WHERE a IN ' + '(SELECT a FROM t WHERE a IN ' * 30 + '(1,2)' + ')' * 30,
        ' UNION ALL '.join(['SELECT a FROM t'] * 120),
        ' UNION ALL '.join(['SELECT 1'] * 501),
        ' UNION '.join('SELECT %d' % i for i in range(100)),
        'SELECT * FROM ' + '(SELECT * FROM ' * 60 + 't' + ' LIMIT 9)' * 60,
        'VALUES' + ','.join('(%d)' % i for i in range(600)),
        'SELECT * FROM t WHERE ' + ' OR '.join('a=%d' % i for i in range(90)),
        'SELECT * FROM t WHERE ' + ' AND '.join('b<>%d' % (i + 9) for i in range(90)),
        'CREATE VIEW v0 AS SELECT * FROM t']
    items += ['CREATE VIEW v%d AS SELECT * FROM v%d WHERE a>0' % (i, i - 1) for i in range(1, 31)]
    items += ['SELECT * FROM v30',
              'CREATE TABLE r(n)', 'PRAGMA recursive_triggers=ON',
              'CREATE TRIGGER r_t AFTER INSERT ON r WHEN new.n<999 BEGIN INSERT INTO r VALUES(new.n+1); END',
              'INSERT INTO r VALUES(1)', 'SELECT count(*), max(n) FROM r']
    items += chain(40)
    # a chain of foreign keys that all cascade
    items += ['PRAGMA foreign_keys=ON', 'CREATE TABLE f(a INTEGER PRIMARY KEY, p REFERENCES f ON DELETE CASCADE)',
              'WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<900) '
              'INSERT INTO f SELECT x, nullif(x-1,0) FROM g',
              'DELETE FROM f WHERE a=1', 'SELECT count(*) FROM f', 'VACUUM', 'PRAGMA integrity_check']
    return items


def group_deep(run):
    items = deep_items()
    files = run.compare(ops_of(items))
    run.fail += host_check(files)


# ---------------------------------------------------------------- a file made on this PC

def host_file(path, page, seed):
    if os.path.exists(path):
        os.remove(path)
    r = random.Random(seed)
    db = sqlite3.connect(path)
    db.execute('PRAGMA page_size=%d' % page)
    db.execute('PRAGMA auto_vacuum=%d' % (seed % 2))
    db.executescript("""
        CREATE TABLE dept(id INTEGER PRIMARY KEY, name TEXT UNIQUE COLLATE NOCASE);
        CREATE TABLE emp(id INTEGER PRIMARY KEY AUTOINCREMENT, dept INT REFERENCES dept,
            name TEXT, pay REAL, photo BLOB, extra AS (upper(name)) STORED);
        CREATE INDEX emp_dept ON emp(dept, pay DESC);
        CREATE INDEX emp_low ON emp(lower(name)) WHERE pay>50;
        CREATE TABLE kv(k TEXT, n INT, v, PRIMARY KEY(k, n)) WITHOUT ROWID;
        CREATE VIEW rich AS SELECT name, pay FROM emp WHERE pay>500;
        CREATE TABLE log(what TEXT);
        CREATE TRIGGER emp_ad AFTER DELETE ON emp BEGIN INSERT INTO log VALUES(old.name); END;
        INSERT INTO dept VALUES(1,'Sales'),(2,'Kitchen'),(3,'Ops');
    """)
    for i in range(1500):
        db.execute('INSERT INTO emp(dept,name,pay,photo) VALUES(?,?,?,?)',
                   (1 + i % 3, 'n%d-%s' % (i, 'x' * r.randrange(30)), r.randrange(100000) / 100,
                    bytes(r.randrange(256) for _ in range(r.randrange(6000 if i % 97 == 0 else 40)))))
        db.execute('INSERT OR IGNORE INTO kv VALUES(?,?,?)',
                   ('k%d' % r.randrange(40), r.randrange(100), r.random()))
    db.execute('DELETE FROM emp WHERE id%11=0')
    db.execute('ANALYZE')
    db.commit()
    db.close()
    return open(path, 'rb').read()


HOST_STATEMENTS = [
    'SELECT type, name, tbl_name, rootpage, sql FROM sqlite_schema ORDER BY rowid',
    'PRAGMA integrity_check', 'PRAGMA page_size', 'PRAGMA page_count', 'PRAGMA freelist_count',
    'SELECT * FROM sqlite_stat1 ORDER BY 1, 2', 'SELECT * FROM emp', 'SELECT * FROM kv',
    'SELECT * FROM log', 'SELECT * FROM rich ORDER BY pay, name LIMIT 20',
    'SELECT d.name, count(*), sum(pay) FROM emp JOIN dept d ON d.id=dept GROUP BY 1 ORDER BY 1',
    "SELECT name FROM emp WHERE lower(name)>'n5' AND pay>50 ORDER BY lower(name) LIMIT 9",
    'SELECT name, pay FROM emp WHERE dept=2 ORDER BY pay DESC LIMIT 9',
    "INSERT INTO emp(dept,name,pay) VALUES(1,'from CalicOS',12.5) RETURNING *",
    'UPDATE emp SET pay=pay+1 WHERE dept=3', 'DELETE FROM emp WHERE id%7=0',
    'CREATE TABLE made_here AS SELECT * FROM kv WHERE n<50',
    'CREATE INDEX made_here_i ON made_here(v)', 'DELETE FROM kv WHERE n>20',
    'SELECT * FROM sqlite_sequence', 'PRAGMA integrity_check', 'VACUUM', 'PRAGMA integrity_check',
    'SELECT count(*), sum(pay) FROM emp']


def group_host(run):
    for page in (512, 4096, 65536):
        print('-- a file of this PC with pages of %d' % page)
        data = host_file(os.path.join(run.here, 'made.db'), page, run.a.seed + page // 512)
        sub = os.path.join(run.here, 'p%d' % page)
        os.makedirs(sub)
        here, run.here = run.here, sub
        shutil.copytree(os.path.join(here, 'out'), os.path.join(sub, 'out'))
        files = run.compare(ops_of(HOST_STATEMENTS), {DB: data})
        run.fail += host_check(files)
        run.here = here


# ---------------------------------------------------------------- what only CalicOS answers

NO_ALTER = 'ALTER TABLE is not in this version'
NO_VTAB = 'virtual tables are not in this version'
TOO_DEEP = 'statement is nested too deeply'


def left_items():
    """(statement, the error it must give or None). The original with these options has no
    functions behind ALTER and virtual tables, and its stack has no 256 KB end."""
    schema = 'SELECT sql FROM sqlite_schema ORDER BY rowid'
    items = [('CREATE TABLE t(a INTEGER PRIMARY KEY, b)', None),
             ('INSERT INTO t VALUES(1,2),(2,3)', None)]
    items += [(x, NO_ALTER) for x in (
        'ALTER TABLE t RENAME TO u', 'ALTER TABLE t RENAME COLUMN b TO c',
        'ALTER TABLE t RENAME b TO c', 'ALTER TABLE t ADD COLUMN z',
        'ALTER TABLE t ADD z INT DEFAULT (1+2) CHECK(z>0) REFERENCES t NOT NULL',
        'ALTER TABLE t DROP COLUMN b', 'ALTER TABLE nosuch DROP b',
        'ALTER TABLE t ALTER COLUMN b SET NOT NULL', 'ALTER TABLE t ALTER b DROP NOT NULL',
        'ALTER TABLE t ADD CONSTRAINT k CHECK(a>0 AND b<9)', 'ALTER TABLE t ADD CHECK(a IN (1,2,3))',
        'ALTER TABLE t DROP CONSTRAINT k')]
    items += [(x, NO_VTAB) for x in (
        'CREATE VIRTUAL TABLE v USING fts5(x)', "CREATE VIRTUAL TABLE IF NOT EXISTS main.v "
        "USING rtree(id, x0, x1, +name TEXT DEFAULT 'a(b)')", 'CREATE VIRTUAL TABLE v USING m')]
    # a file whose schema names a virtual table (the original built so jumps to address 0:
    # step 14 met this in autoinc.test): an error, not a crash, and the file can be repaired
    items += [('CREATE TABLE h(x)', None), ('PRAGMA writable_schema=ON', None),
              ("UPDATE sqlite_schema SET sql='CREATE VIRTUAL TABLE h USING m' WHERE name='h'", None),
              ('PRAGMA writable_schema=RESET', None), ('SELECT * FROM h', 'malformed database schema (h) - ' + NO_VTAB),
              ('PRAGMA writable_schema=ON', None),
              ("UPDATE sqlite_schema SET sql='CREATE TABLE h(x)' WHERE name='h'", None),
              ('PRAGMA writable_schema=RESET', None), ('SELECT * FROM h', None)]
    items += [("SELECT json('{}')", 'no such function: json'),
              (' UNION ALL '.join(['SELECT a FROM t'] * 100), None),
              (' UNION ALL '.join(['SELECT a FROM t'] * 500), TOO_DEEP),
              (' UNION '.join(['SELECT b FROM t'] * 300), None),
              ('SELECT * FROM ' + '(SELECT * FROM ' * 400 + 't' + ' LIMIT 9)' * 400,
               'VIEWs and/or subqueries nested too deep'),
              ('CREATE VIEW deepest AS ' + ' UNION ALL '.join(['SELECT a FROM t'] * 400), None),
              ('SELECT count(*) FROM deepest',
               'Expression tree is too large (maximum depth 100)')]
    items += [(x, None) for x in chain(150)[:-2]]
    items += [('INSERT INTO c0 VALUES(1)', TOO_DEEP), ('SELECT count(*) FROM c0', None),
              ('PRAGMA integrity_check', None), (schema, None), ('SELECT * FROM t', None)]
    return items


def group_left(run):
    items = left_items()
    lines = ops_of([x for x, _ in items])
    got = run.guest(lines, {}, [DB])
    if got is None:
        return
    blocks, at = {}, 0
    for x in got:
        if x.startswith('say '):
            at = int(x.split()[1])
        blocks.setdefault(at, []).append(x)
    wrong = 0
    for n, (sql, error) in enumerate(items, 1):
        said = blocks.get(n, [])
        # the statement's own answers, not its EXPLAIN's
        start = next((i for i, x in enumerate(said) if x.startswith('tail ')), len(said))
        errors = [x.split()[-1] for x in said[start:]
                  if re.match(r'(P|D) ', x) and x.split()[1] not in ('0', '101')]
        errors = [bytes.fromhex(x).decode() for x in errors]
        if errors[:1] != ([error] if error else []) or start == len(said):
            wrong += 1
            print('  %s\n     want %s, got %s' % (sql[:100], error, errors[:1] or said[-3:]))
    print('left: %d statements, %d answered otherwise' % (len(items), wrong))
    if wrong:
        run.fail.append('%d statements answered otherwise' % wrong)
    if 'allocs 0' not in got:
        run.fail.append('allocations left: %s' % [x for x in got if x.startswith('allocs')])
    run.fail += host_check({DB: os.path.join(run.here, 'out-F.db')})


# ---------------------------------------------------------------- tasks (runtime/Api.HC)

def group_tasks(run):
    here, fail = run.here, run.fail
    ops = os.path.join(here, 'Ops.TXT')
    open(ops, 'w').write('\n')
    got_file = os.path.join(here, 'Test.TXT')
    dbs = ['Task0.db', 'Task1.db', 'Task2.db']
    name = 's13-' + run.tag[:28]
    if not S.vm(name, run.base, os.path.join(HERE, 'Tasks.HC'), inputs=[(ops, '/Temp/Ops.TXT')],
                outputs=[('/Temp/Test.TXT', got_file)]
                + [('/Temp/' + d, os.path.join(here, d)) for d in dbs], seconds=run.a.seconds):
        fail.append('the VM run failed')
    if not os.path.exists(got_file):
        print(S.vm_log(name)[-3000:])
        fail.append('no results')
        return
    got = open(got_file).read().split('\n')
    print('\n'.join(got))
    if 'END' not in got or not any(x == '# bad 0 overlaps 0' for x in got):
        fail.append('wrong answers')
    fail += [x for x in got if x.startswith('FAIL')]
    fail += host_check({d: os.path.join(here, d) for d in dbs
                        if os.path.exists(os.path.join(here, d))})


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
    vm = os.path.join(run.here, 'vm')
    for f in os.listdir(vm) if os.path.isdir(vm) else ():   # with SQ_VMS the disks are elsewhere
        if f.endswith('.raw'):
            os.remove(os.path.join(run.here, 'vm', f))
    sys.exit(1 if run.fail else 0)


GROUPS = {'sql': group_sql, 'random': group_random, 'deep': group_deep, 'host': group_host, 'left': group_left, 'tasks': group_tasks}

if __name__ == '__main__':
    main()

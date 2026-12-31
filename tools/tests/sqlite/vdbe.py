#!/usr/bin/env python3
"""Step 12, milestone F: the engine (vdbemem, vdbeaux, vdbe, vdbeapi, vdbesort) in CalicOS
against the original's.

    vdbe.py GROUP [--seed N] [--count N] [--no-asserts] [--mutate NAME]

Instruction lists (register programs with OP_ codes) are built with the original's own
sqlite3Vdbe... functions on both sides: here on the yardstick (vdbeyard.py), in CalicOS by the
loader Vdbe.HC. Every result, register, error text, call that changes a file and lock must be
the same line, and the database files at the end the same bytes.

ops     hand-made programs for the opcodes, over many values.
mem     single memory cells: conversions, affinities, comparisons, copies; records compared and
        unpacked, whole and damaged.
sql     programs copied out of statements the original's parser prepared (vdbesql.py): joins,
        sorting, grouping, windows, triggers, foreign keys, upsert, integrity_check ...
txn     transactions, savepoints, statement journals, errors in the middle of a program, two
        connections, failing writes, damaged files.
sorter  the sorter in memory and writing runs to files.
api     step, reset, finalize, bind, column, value, result, hooks, close.
random  random programs from a seed.

--mutate puts one deliberate mistake into a copy of the translation. The test must then FAIL.
"""
import argparse, os, shutil, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..',
                                'sqlite-translate'))
import convtest                                                    # noqa: E402
import step10 as S                                                 # noqa: E402
import vdbeyard as Y                                               # noqa: E402

WORK = os.path.join(S.TOP, 'build', 'sq', 's12')
DIR = 'C:/Temp/'

MUTATIONS = {
    # name: (file, text in the translation, what it becomes[, how often it is there])
    'decrjump': ('vdbe.HC', 'if (pIn1->u.i == 0) {', 'if (pIn1->u.i == 1) {'),
    'ifpos': ('vdbe.HC', 'pIn1->u.i -= pOp->p3;', 'pIn1->u.i -= 1;'),
    'lastrowid': ('vdbe.HC', 'db->lastRowid = x3.nKey;', 'db->lastRowid = x3.nKey + 1;'),
    'negzero': ('vdbemem.HC', '(ix || !SqSignBit(pMem->u.r))) {', '(TRUE)) {'),
    'fkrestore': ('vdbeaux.HC', 'db->nDeferredCons = p->nStmtDefCons;', 'db->nDeferredCons = 0;'),
    'changes': ('vdbeaux.HC', 'sqlite3VdbeSetChanges(db,0);',
                'sqlite3VdbeSetChanges(db,p->nChange);'),
    'stmtrollback': ('vdbeaux.HC',
                     'rc2 = sqlite3BtreeSavepoint(pBt,SAVEPOINT_ROLLBACK,iSavepoint);',
                     'rc2 = 0;'),
    'merge': ('vdbesort.HC', 'if (res <= 0) {', 'if (res < 0) {', 2),
    'range': ('vdbeapi.HC', 'return SQLITE_RANGE;', 'return SQLITE_OK;', 2),
    'defaultrc': ('vdbeaux.HC', 'res = pPKey2->default_rc;', 'res = 0;', 2),
}


class Prog:
    """An instruction list. Jump targets may be labels; address 0 is OP_Init."""

    def __init__(self, cursors=0, mem=40, nvar=0, cols=(), multi=0, abort=0):
        self.cursors, self.mem, self.nvar, self.cols = cursors, mem, nvar, list(cols)
        self.multi, self.abort = multi, abort
        self.ops, self.labels, self.subs, self.selfs = [], {}, {}, []
        self.init = (0, 1)

    def __call__(self, name, p1=0, p2=0, p3=0, p4=None, p5=0):
        self.ops.append([name, p1, p2, p3, p4, p5])
        return len(self.ops)

    def label(self, name):
        assert name not in self.labels, name
        self.labels[name] = len(self.ops) + 1

    def here(self):
        return len(self.ops) + 1

    # ---- constants
    def int(self, reg, v):
        if -(1 << 31) <= v < 1 << 31:
            self('Integer', v, reg)
        else:
            u = v & (1 << 64) - 1
            self('Int64', signed32(u), reg, signed32(u >> 32))

    def real(self, reg, v):
        u = v if isinstance(v, int) else Y.bits(v)
        self('Real', signed32(u), reg, signed32(u >> 32))

    def value(self, reg, v):
        """None, int, float, str, bytes, ('z', n) a blob of n zeros."""
        if v is None:
            self('Null', 0, reg)
        elif isinstance(v, int):
            self.int(reg, v)
        elif isinstance(v, float):
            self.real(reg, v)
        elif isinstance(v, str):
            self('String8', 0, reg, 0, ('s', v))
        elif isinstance(v, tuple):
            self('Blob', v[1], reg)
        else:
            self('Blob', len(v), reg, 0, ('s', v))

    # ---- writing the commands
    def widened(self):
        """A statement has one number of result columns (OP_ResultRow asserts it). Where a
        program's rows differ, each is copied to a block behind the registers and padded with
        NULLs. Returns the instructions, the new place of each address, registers, columns."""
        widths = {o[2] for o in self.ops if o[0] == 'ResultRow'}
        width = max(widths, default=0)
        move, ops = {0: 0}, []
        for i, o in enumerate(self.ops):
            move[i + 1] = len(ops) + 1
            if o[0] == 'ResultRow' and len(widths) > 1:
                base = self.mem + 1
                ops.append(['Copy', o[1], base, o[2] - 1, None, 0])
                if o[2] < width:
                    ops.append(['Null', 0, base + o[2], base + width - 1, None, 0])
                o = ['ResultRow', base, width, 0, None, 0]
            ops.append(o)
        move[len(self.ops) + 1] = len(ops) + 1
        return ops, move, self.mem + (width if len(widths) > 1 else 0), width

    def load(self, sc, s, d, sub=False, explain=0):
        sc('N', s, d, explain)
        ops, move, mem, width = self.widened()

        def addr(x):
            return move[self.labels[x]] if isinstance(x, str) else x
        used = set()
        for name, p1, p2, p3, p4, p5 in ops:
            if name == 'Transaction':
                used.add(p1)
            sc('I', s, sc.opcode(name), addr(p1), addr(p2), addr(p3), p5, *p4_words(p4))
        for idb in sorted(used):
            sc('U', s, idb)
        for n, (at, (child, nmem, ncsr, token)) in enumerate(sorted(self.subs.items())):
            s2 = sc.free_slot(s)
            child.load(sc, s2, d, sub=True)
            sc('SUB', s, move[at], s2, nmem, ncsr, token)
        for at, inner in self.selfs:
            sc('SELF', s, move[at], inner)
        if not sub:
            cols = self.cols or ['c%d' % i for i in range(width)]
            sc('RDY', s, mem, self.cursors, self.nvar, self.multi, self.abort,
               self.init[0], addr(self.init[1]), len(cols), *cols)


def signed32(x):
    x &= 0xFFFFFFFF
    return x - (1 << 32) if x >> 31 else x


def p4_words(p4):
    if p4 is None:
        return ['-']
    k = p4[0]
    if k in ('i', 'coll', 'def', 'func'):
        return list(p4)
    if k == 's':
        return ['s', Y.hexs(p4[1])]
    if k == 'k':
        # ('k', nkey, [(collation, flags)] for every field)
        fields = p4[2]
        return ['k', p4[1], len(fields)] + [x for f in fields for x in f]
    if k == 'mem':
        if p4[1] in 'tb':
            return ['mem', p4[1], Y.hexs(p4[2])]
        return list(p4)
    if k == 'ai':
        return ['ai', len(p4[1])] + list(p4[1])
    if k == 'tab':
        return ['tab'] + table_words(p4[1])
    if k == 'idx':
        return ['idx', len(p4[1])] + list(p4[1]) + table_words(p4[2])
    raise ValueError(p4)


def table_words(t):
    """(name, tabFlags, iPKey, nNVCol, [(column, affinity, type code, flags)])"""
    name, flags, ipk, nnv, cols = t
    return [name, flags, ipk, nnv, len(cols)] + [x for c in cols for x in c]


def key(*fields, nkey=None):
    """A KeyInfo: each field a collation name or (name, sort flags)."""
    f = [x if isinstance(x, tuple) else (x, 0) for x in fields]
    return ('k', len(f) if nkey is None else nkey, f)


# ---------------------------------------------------------------- the script

class Script:
    """Each command runs on the yardstick at once, so the next can be chosen from the answer."""

    def __init__(self, yard):
        self.y, self.lines = yard, []
        self.slots = set()

    def __call__(self, *w):
        line = ' '.join(str(x) for x in w)
        self.lines.append(line)
        if os.environ.get('VDBE_LINES'):
            print(line, file=sys.stderr, flush=True)
        before = len(self.y.out)
        self.y.line(line.split())
        return self.y.out[before:]

    def opcode(self, name):
        return self.y.opcodes[name]

    def free_slot(self, s):
        return next(i for i in range(23, 0, -1) if i != s and i not in self.y.st)

    def rc(self, out):
        """The result code of a G command's last line."""
        return int(out[-1].split()[1])

    def run(self, prog, s=0, d=0, rows=1000, regs=True, done=True):
        """Load, step to the end, show the registers, finalize."""
        prog.load(self, s, d)
        out = self('G', s, rows)
        if regs:
            self('REG', s, 1, prog.mem)
        if done:
            self('F', s)
        return out

    def open(self, d=0, name=':memory:', page=1024, journal=0, vacuum=0, cache=100):
        return self('O', d, name, page, journal, vacuum, cache)


class Run:
    """A prepared translation and guest image, and one VM run compared with the yardstick."""

    def __init__(self, a):
        self.a = a
        ref = os.path.expanduser(a.ref)
        self.lib = convtest.yardstick(ref, os.path.expanduser(a.yardstick))
        tag = a.group + ('-noassert' if a.no_asserts else '') + \
            ('-' + a.mutate if a.mutate else '')
        self.tag = tag
        self.here = os.path.join(WORK, tag)
        shutil.rmtree(self.here, ignore_errors=True)
        os.makedirs(self.here)
        self.layout = Y.Layout(ref)
        S.WORK = self.here                      # its own translation, image and VM folder
        out = S.translate(a.ref, asserts=not a.no_asserts)
        if a.mutate:
            file, old, new, times = (MUTATIONS[a.mutate] + (1,))[:4]
            path = os.path.join(out, file)
            text = open(path).read()
            if text.count(old) != times:
                sys.exit('mutation %s: the text is there %d times' % (a.mutate, text.count(old)))
            open(path, 'w').write(text.replace(old, new))
        # count what the engine executes
        path = os.path.join(out, 'vdbe.HC')
        text = open(path).read()
        mark = '    nVmStep++;\n'
        assert text.count(mark) == 1
        open(path, 'w').write(text.replace(mark, mark + '    sq_opc[pOp->opcode]++;\n'))
        self.base = S.guest_base(out)
        S.run('mcopy', '-o', '-i', '%s@@%d' % (self.base, S.PART),
              os.path.join(S.HERE, 'VdbeMem.HC'), '::/Temp/VdbeMem.HC')
        self.fail = []
        self.opcounts = {}

    def engine(self, files=None):
        return Y.Engine(self.lib, self.layout, files or {}, not self.a.no_asserts)

    def vm(self, yard, lines, files, copy_out, seconds):
        """Run the script in CalicOS; compare the lines and the files in copy_out."""
        a, here, fail = self.a, self.here, self.fail
        open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(lines) + '\n')
        inputs = [(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT')]
        for name, data in files.items():
            p = os.path.join(here, 'in-' + name.split('/')[-1])
            open(p, 'wb').write(data)
            inputs.append((p, name[2:]))
        if a.echo:
            p = os.path.join(here, 'Echo.TXT')
            open(p, 'w').write('1')
            inputs.append((p, '/Temp/Echo.TXT'))
        got_file = os.path.join(here, 'Test.TXT')
        outs = [(n[2:], os.path.join(here, 'out-' + n.split('/')[-1])) for n in copy_out]
        name = 's12-' + self.tag[:24]
        t0 = time.time()
        ok = S.vm(name, self.base, os.path.join(S.HERE, 'Vdbe.HC'), inputs=inputs,
                  outputs=[('/Temp/Test.TXT', got_file)] + outs, seconds=seconds)
        self.took = time.time() - t0
        self.vm_name = name
        if not ok:
            fail.append('the VM run failed')
        want = [x for x in yard.out if not x.startswith('# ')]
        open(os.path.join(here, 'Want.TXT'), 'w').write('\n'.join(want) + '\n')
        if not os.path.exists(got_file):
            print(S.vm_log(name)[-3000:])
            serial = os.path.join(here, 'vm', name + '.serial')
            if os.path.exists(serial):
                print(open(serial, 'rb').read().decode('latin-1')[-800:])
            fail.append('no results (see %s/vm)' % here)
            return
        got_lines = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
        end = got_lines.pop() if got_lines and got_lines[-1].startswith('END ') else None
        for x in got_lines:
            if x.startswith('# opcodes'):
                for pair in x.split()[2:]:
                    k, v = pair.split(':')
                    self.opcounts[int(k)] = int(v)
            elif x.startswith('# '):
                print('CalicOS:', x[2:])
                if x.startswith('# mem '):
                    _, _, mem, open_files = x.split()
                    # bytes: what SQLite keeps is compared as allocations, a line below
                    if open_files != '0':
                        fail.append('left open: %s files' % open_files)
        got = [x for x in got_lines if not x.startswith('# ')]
        n = len(want)
        bad = [i for i in range(n) if i >= len(got) or got[i] != want[i]]
        traced = sum(1 for x in want if x.startswith('t '))
        print('%d commands; %d lines compared with the original (%d of them calls to the VFS, %d '
              'writes): %d differ' % (len(lines), n, traced,
                                      sum(1 for x in want if x.startswith('t w')), len(bad)))
        if len(got) > n:
            fail.append('%d lines more than the original' % (len(got) - n))
        if bad:
            with open(os.path.join(here, 'diff.txt'), 'w') as f:
                for k in bad[:2000]:
                    f.write('%d: want %s\n%d: got  %s\n' % (k, want[k], k,
                                                            got[k] if k < len(got) else '-'))
            i = bad[0]
            for k in range(max(0, i - 6), min(n, i + 4)):
                print('  %d: want %-90s\n  %d: got  %s' % (k, want[k][:110], k,
                                                           got[k][:110] if k < len(got) else '-'))
            fail.append('%d lines differ from the original' % len(bad))
        if not end:
            fail.append('no END line')
        for n_ in copy_out:
            p = os.path.join(here, 'out-' + n_.split('/')[-1])
            data = open(p, 'rb').read() if os.path.exists(p) else None
            if data is None or data != bytes(yard.files.get(n_, b'')):
                fail.append('%s: the file differs from the original\'s' % n_)

    def finish(self):
        if getattr(self, 'vm_name', None):
            S.drop_vm(self.vm_name)
        if os.path.exists(self.base):
            os.remove(self.base)
        counts = os.path.join(WORK, 'opcodes-%s.txt' % self.tag)
        with open(counts, 'w') as f:
            for k in sorted(self.opcounts):
                f.write('%d %d\n' % (k, self.opcounts[k]))
        if not self.fail:
            shutil.rmtree(self.here)
        print('vdbe %s: %s (%.0f s in the VM, %d opcodes executed)' % (
            self.tag, 'FAILED: ' + '; '.join(self.fail[:8]) if self.fail else 'passed',
            getattr(self, 'took', 0), len(self.opcounts)))
        sys.exit(1 if self.fail else 0)


def coverage(a):
    """The opcodes of the translated engine that no group's last run executed."""
    import glob, re
    src = open(os.path.join(S.TOP, 'src', 'System', 'Sqlite', 'vdbe.HC')).read()
    cases = set(re.findall(r'case (OP_\w+):', src))
    num = {name: int(n) for name, n in re.findall(
        r'#define (OP_\w+) (\d+)', open(os.path.join(S.TOP, 'src', 'System', 'Sqlite',
                                                     'Sqlite.HH')).read())}
    seen = {}
    for f in glob.glob(os.path.join(WORK, 'opcodes-*.txt')):
        for line in open(f):
            k, v = map(int, line.split())
            seen[k] = seen.get(k, 0) + v
    missing = sorted(c for c in cases if num[c] not in seen)
    print('%d opcodes in the engine, %d executed, %d not: %s' % (
        len(cases), len(cases) - len(missing), len(missing), ' '.join(missing) or '-'))
    print('%d instructions executed in CalicOS in all' % sum(seen.values()))


def main():
    import vdbegroups, vdbesql
    groups = dict(vdbegroups.GROUPS, sql=vdbesql.group_sql)
    ap = argparse.ArgumentParser()
    ap.add_argument('group', choices=sorted(groups) + ['coverage'])
    ap.add_argument('--seed', type=int, default=12)
    ap.add_argument('--count', type=int, default=0, help='how many cases; 0: the group\'s own')
    ap.add_argument('--no-asserts', action='store_true')
    ap.add_argument('--echo', action='store_true', help='each command to the serial port')
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    ap.add_argument('--debug-yard', action='store_true',
                    help="host only: an original built with SQLITE_DEBUG, whose live asserts "
                    "check that the test's programs keep the engine's rules")
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--seconds', type=int, default=400)
    ap.add_argument('--host-only', action='store_true', help='make the script; no VM')
    a = ap.parse_args()
    if a.debug_yard:
        a.host_only, a.yardstick = True, os.path.join(a.yardstick, 'debug')
    os.makedirs(WORK, exist_ok=True)
    if a.group == 'coverage':
        coverage(a)
        return
    if a.host_only:
        class Dry:
            def __init__(self):
                self.a, self.fail = a, []
                self.lib = convtest.yardstick(os.path.expanduser(a.ref),
                                              os.path.expanduser(a.yardstick),
                                              ('SQLITE_DEBUG',) if a.debug_yard else ())
                self.layout = Y.Layout(os.path.expanduser(a.ref), a.debug_yard)
                self.here = os.path.join(WORK, 'dry-' + a.group)
                os.makedirs(self.here, exist_ok=True)

            engine = Run.engine

            def vm(self, yard, lines, files, copy_out, seconds):
                open(os.path.join(self.here, 'Ops.TXT'), 'w').write('\n'.join(lines) + '\n')
                open(os.path.join(self.here, 'Want.TXT'), 'w').write('\n'.join(yard.out) + '\n')
                print(len(lines), 'commands,', len(yard.out), 'lines')
        d = Dry()
        t = time.time()
        groups[a.group](d)
        print('%.1f s; %s' % (time.time() - t, d.fail or 'no failures'))
        return
    run = Run(a)
    groups[a.group](run)
    run.finish()


if __name__ == '__main__':
    sys.modules['vdbe'] = sys.modules['__main__']       # the groups import this file by name
    main()

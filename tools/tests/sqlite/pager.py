#!/usr/bin/env python3
"""Step 10, milestone D: the pager in CalicOS against the original's pager and the host's SQLite.

    pager.py GROUP [--mutate NAME]      GROUP: combos, hot, crash, errors, kill

The same script of pager calls runs twice: in CalicOS (Pager.HC) and here on the yardstick (the
original compiled by clang, see convtest.py) under a VFS in memory. Every result, every call that
changes a file (with its offset, length and a hash of the bytes) and every lock must be the same
line. The random numbers are fixed on both sides, so journals are the same byte for byte.

combos  page sizes 512, 1024, 4096, 65536 x journal modes delete, truncate, persist, memory,
        off: change pages and commit, roll back, shrink. The host checks the committed files.
hot     the host's SQLite is killed inside a transaction; CalicOS rolls its journal back.
crash   CalicOS "stops" after every N-th change to the disk; the host and CalicOS recover.
kill    the VM itself is killed at random moments while it commits (--kills N, some minutes).
errors  full disk, damaged journals, missing and read-only files, lock levels, 100 opens.

--mutate puts one deliberate mistake into a copy of the translation. The test must then FAIL.
"""
import argparse, ctypes as C, os, random, shutil, sqlite3, subprocess, sys, tempfile, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import convtest                                                    # noqa: E402
import os_layer                                                    # noqa: E402
import step10 as S                                                 # noqa: E402

MUTATIONS = {
    'journal-checksum': ('pager.HC', '    cksum += aData[i];', '    cksum += aData[i] + 1;'),
    'no-journal-sync': ('pager.HC', 'rc = sqlite3OsSync(pPager->jfd,pPager->syncFlags | sq_t2);',
                        'rc = sq_t2 & 0;'),
}
for _n, (_old, _new) in os_layer.MUTATIONS.items():
    MUTATIONS[_n] = ('os_calicos.HC', _old, _new)

DIR = 'C:/Temp/'
RW, NOCREATE = 0x106, 0x102
FULL_SYNC = 3 | 32          # PAGER_SYNCHRONOUS_FULL | PAGER_CACHESPILL: without the second the
                            # cache never writes pages out before the commit
DELETE, PERSIST, OFF, TRUNCATE, MEMORY = 0, 1, 2, 3, 4
MODES = {DELETE: 'delete', TRUNCATE: 'truncate', PERSIST: 'persist', MEMORY: 'memory', OFF: 'off'}


def mutate(out, name):
    file, old, new = MUTATIONS[name]
    path = os.path.join(out, file)
    text = open(path).read()
    if text.count(old) != 1:
        sys.exit('mutation %s: the text is there %d times' % (name, text.count(old)))
    open(path, 'w').write(text.replace(old, new))


def hexhash(data):
    return '%d %X' % (len(data), S.fnv(data))


# ---------------------------------------------------------------- the yardstick's side

P = C.c_void_p


class File(C.Structure):
    _fields_ = [('pMethods', P), ('id', C.c_int)]


class Yard:
    """The interpreter of Pager.HC, on the original's pager, with files held here."""

    seed = 3                                            # of the VFS's "random" bytes

    def __init__(self, lib, files):
        self.L = L = C.CDLL(lib)
        self.files = {k: bytearray(v) for k, v in files.items()}
        self.out = []
        self.open_files, self.next_id = {}, 0
        self.locks = {}                                 # name: the layer's lock state
        self.readonly = set()                           # drive letters
        self.left, self.torn, self.dead, self.trace = -1, 0, False, True
        self.fkind, self.fn, self.frc, self.fsticky = '', -1, 0, 0    # a call that fails
        self.pagers = {}
        self.snap = {}                                  # name of a snapshot: {file: bytes}
        for n, res, args in (
                ('sqlite3PagerOpen', C.c_int, [P, C.POINTER(P), P, C.c_int, C.c_int, C.c_int, P]),
                ('sqlite3PagerSetBusyHandler', None, [P, P, P]),
                ('sqlite3PagerSetPagesize', C.c_int, [P, C.POINTER(C.c_uint), C.c_int]),
                ('sqlite3PagerSetFlags', None, [P, C.c_uint]),
                ('sqlite3PagerSetCachesize', None, [P, C.c_int]),
                ('sqlite3PagerSetJournalMode', C.c_int, [P, C.c_int]),
                ('sqlite3PagerIsreadonly', C.c_ubyte, [P]), ('sqlite3PagerClose', C.c_int, [P, P]),
                ('sqlite3PagerSharedLock', C.c_int, [P]),
                ('sqlite3PagerGet', C.c_int, [P, C.c_uint, C.POINTER(P), C.c_int]),
                ('sqlite3PagerWrite', C.c_int, [P]), ('sqlite3PagerGetData', P, [P]),
                ('sqlite3PagerUnref', None, [P]), ('sqlite3PagerUnrefPageOne', None, [P]),
                ('sqlite3PagerPagecount', None, [P, C.POINTER(C.c_int)]),
                ('sqlite3PagerBegin', C.c_int, [P, C.c_int, C.c_int]),
                ('sqlite3PagerExclusiveLock', C.c_int, [P]),
                ('sqlite3PagerOpenSavepoint', C.c_int, [P, C.c_int]),
                ('sqlite3PagerSavepoint', C.c_int, [P, C.c_int, C.c_int]),
                ('sqlite3PagerTruncateImage', None, [P, C.c_uint]),
                ('sqlite3PagerCommitPhaseOne', C.c_int, [P, P, C.c_int]),
                ('sqlite3PagerCommitPhaseTwo', C.c_int, [P]), ('sqlite3PagerRollback', C.c_int, [P]),
                ('sqlite3MallocInit', C.c_int, []), ('sqlite3PcacheInitialize', C.c_int, []),
                ('sqlite3_randomness', None, [C.c_int, P]),
                ('sqlite3_vfs_register', C.c_int, [P, C.c_int])):
            f = getattr(L, n)
            f.restype, f.argtypes = res, args
        L.sqlite3MallocInit()
        L.sqlite3PcacheInitialize()
        self._vfs()
        self.reinit = C.CFUNCTYPE(None, P)(lambda p: None)
        self.busy = C.CFUNCTYPE(C.c_int, P)(lambda a: 0)

    def note(self, text):
        if self.trace:
            self.out.append('t ' + text)

    def fault(self, kind):
        """The result code this call is to fail with, or 0 (VfsShim.HC: ShFault)."""
        if self.fn < 0 or kind != self.fkind:
            return 0
        if self.fn:
            self.fn -= 1
            return 0
        if not self.fsticky:
            self.fn = -1
        return self.frc

    def alive(self):
        if self.dead:
            return False
        if self.left >= 0:
            if not self.left:
                self.dead = True
                return False
            self.left -= 1
        return True

    # ------------------------------------------------------------ the VFS
    def _vfs(self):
        I, L64, keep = C.c_int, C.c_longlong, []
        self.keep = keep

        def cb(res, args, fn):
            f = C.CFUNCTYPE(res, *args)(fn)
            keep.append(f)
            return C.cast(f, P)

        def info(p):
            return self.open_files[C.cast(p, C.POINTER(File)).contents.id]

        def close(p):
            h = info(p)
            self.note('c %s' % h['kind'])
            self.unlock(h, 0)
            if h['temp']:
                self.files.pop(h['name'], None)
            return 0

        def read(p, buf, amt, pos):
            rc = self.fault('r')
            if rc:
                return rc
            d = self.files.get(info(p)['name'], bytearray())
            got = bytes(d[pos:pos + amt])
            C.memmove(buf, got + bytes(amt - len(got)), amt)
            return 0 if len(got) == amt else 522

        def put(name, data, pos):
            d = self.files.setdefault(name, bytearray())
            if pos > len(d):
                d.extend(bytes(pos - len(d)))
            d[pos:pos + len(data)] = data

        def write(p, buf, amt, pos):
            rc = self.fault('w')
            if rc:
                return rc
            h = info(p)
            data, was = C.string_at(buf, amt), self.dead
            if not self.alive():
                if not was and self.torn and amt > 1:
                    put(h['name'], data[:amt // 2], pos)
                return 778
            self.note('w %s %d %d %X' % (h['kind'], pos, amt, S.fnv(data)))
            put(h['name'], data, pos)
            return 0

        def truncate(p, size):
            rc = self.fault('t')
            if rc:
                return rc
            h = info(p)
            if not self.alive():
                return 1546
            self.note('t %s %d' % (h['kind'], size))
            d = self.files[h['name']]
            if size < len(d):
                del d[size:]
            else:
                d.extend(bytes(size - len(d)))
            return 0

        def sync(p, flags):
            rc = self.fault('s')
            if rc:
                return rc
            if not self.alive():
                return 1034
            self.note('s %s %d' % (info(p)['kind'], flags))
            return 0

        def filesize(p, out):
            rc = self.fault('z')
            if rc:
                return rc
            out[0] = len(self.files.get(info(p)['name'], b''))
            return 0

        def lock(p, level):
            rc = self.fault('l')
            if rc:
                return rc
            h = info(p)
            rc = self.lock(h, level)
            self.note('l %s %d %d' % (h['kind'], level, rc))
            return rc

        def unlock(p, level):
            rc = self.fault('u')
            if rc:
                return rc
            h = info(p)
            self.unlock(h, level)
            self.note('u %s %d %d' % (h['kind'], level, 0))
            return 0

        def check(p, res):
            rc = self.fault('k')
            if rc:
                return rc
            n = self.locks.get(info(p)['name'])
            res[0] = int(bool(n and (n['reserved'] or n['pending'] or n['exclusive'])))
            return 0

        def control(p, op, arg):
            return 12

        def sector(p):
            return 512

        def device(p):
            return 4096

        def open_(vfs, name, pfile, flags, pout):
            f = C.cast(pfile, C.POINTER(File)).contents
            f.pMethods = None
            temp = not name                             # no name: gone when closed
            name = 'temp%d' % self.next_id if temp else C.string_at(name).decode()
            kind = 'D' if flags & 0x100 else 'J' if flags & 0x800 else '?'
            if self.dead and flags & 4 and kind != 'D':
                return 14
            rc = self.fault('o')
            if rc:
                return rc
            ro = name[0] in self.readonly
            missing = name not in self.files
            if missing and (not flags & 4 or ro or '/nodir/' in name):
                self.note('o %s %X %d' % (kind, flags, 14))
                return 14
            if missing:
                self.files[name] = bytearray()
            self.note('o %s %X %d' % (kind, flags, 0))
            self.next_id += 1
            self.open_files[self.next_id] = dict(name=name, kind=kind, lock=0, temp=temp)
            f.id = self.next_id
            f.pMethods = C.addressof(self.methods)
            if pout:
                pout[0] = (flags & ~6 | 1) if ro else flags
            return 0

        def delete(vfs, name, dirsync):
            rc = self.fault('d')
            if rc:
                return rc
            name = C.string_at(name).decode()
            if not self.alive():
                return 2570
            self.note('d %s %d' % (name, dirsync))
            if name not in self.files:
                return 5898
            del self.files[name]
            self.locks.pop(name, None)
            return 0

        def access(vfs, name, flags, res):
            rc = self.fault('a')
            if rc:
                return rc
            name = C.string_at(name).decode()
            found = name in self.files
            res[0] = int(found and (len(self.files[name]) > 0 if flags == 0 else
                                    name[0] not in self.readonly if flags == 1 else True))
            self.note('a %s %d' % (name, res[0]))
            return 0

        def full(vfs, name, size, out):
            data = C.string_at(name) + b'\0'
            C.memmove(out, data, len(data))
            return 0

        def randomness(vfs, n, out):
            C.memmove(out, bytes((i * 7 + self.seed) & 255 for i in range(n)), n)
            return n

        def sleep(vfs, us):
            return us

        def now(vfs, out):
            out[0] = 2461405 * 86400000
            return 0

        class Methods(C.Structure):
            _fields_ = [('iVersion', I)] + [(n, P) for n in (
                'xClose', 'xRead', 'xWrite', 'xTruncate', 'xSync', 'xFileSize', 'xLock', 'xUnlock',
                'xCheck', 'xControl', 'xSector', 'xDevice')]

        self.methods = Methods(
            1, cb(I, [P], close), cb(I, [P, P, I, L64], read), cb(I, [P, P, I, L64], write),
            cb(I, [P, L64], truncate), cb(I, [P, I], sync), cb(I, [P, C.POINTER(L64)], filesize),
            cb(I, [P, I], lock), cb(I, [P, I], unlock), cb(I, [P, C.POINTER(I)], check),
            cb(I, [P, I, P], control), cb(I, [P], sector), cb(I, [P], device))

        class Vfs(C.Structure):
            _fields_ = [('iVersion', I), ('szOsFile', I), ('mxPathname', I), ('pNext', P),
                        ('zName', C.c_char_p), ('pAppData', P)] + [(n, P) for n in (
                            'xOpen', 'xDelete', 'xAccess', 'xFullPathname', 'xDlOpen', 'xDlError',
                            'xDlSym', 'xDlClose', 'xRandomness', 'xSleep', 'xCurrentTime',
                            'xGetLastError', 'xCurrentTimeInt64')]

        self.vfs = Vfs(2, C.sizeof(File), 512, None, b'test', None,
                       cb(I, [P, P, P, I, C.POINTER(I)], open_), cb(I, [P, P, I], delete),
                       cb(I, [P, P, I, C.POINTER(I)], access), cb(I, [P, P, I, P], full),
                       None, None, None, None, cb(I, [P, I, P], randomness), cb(I, [P, I], sleep),
                       None, None, cb(I, [P, C.POINTER(L64)], now))
        self.L.sqlite3_vfs_register(C.addressof(self.vfs), 1)

    # ------------------------------------------------------------ locks, as os_calicos.HC
    def node(self, name):
        return self.locks.setdefault(name, dict(shared=0, reserved=None, pending=None, exclusive=None))

    def lock(self, h, want):
        n = self.node(h['name'])
        if h['lock'] >= want:
            return 0
        if want == 1:
            if n['pending'] or n['exclusive']:
                return 5
            n['shared'] += 1
            h['lock'] = 1
            return 0
        if h['lock'] < 1 or any(n[k] and n[k] is not h for k in ('reserved', 'pending', 'exclusive')):
            return 5
        if want == 2:
            n['reserved'] = h
            h['lock'] = 2
            return 0
        n['pending'] = h
        h['lock'] = 3
        if n['shared'] > 1:
            return 5
        n['exclusive'] = h
        h['lock'] = 4
        return 0

    def unlock(self, h, level):
        if h['lock'] <= level:
            return
        n = self.node(h['name'])
        for k in ('reserved', 'pending', 'exclusive'):
            if n[k] is h:
                n[k] = None
        if level == 0:
            n['shared'] -= 1
        h['lock'] = level

    # ------------------------------------------------------------ the commands
    def page(self, p, pgno):
        pg = P()
        rc = self.L.sqlite3PagerGet(p['pager'], pgno, C.byref(pg), 0)
        return rc, pg

    def run(self, script):
        for line in script:
            self.line(line.split())
        return self.out

    def line(self, w):
        L, out = self.L, self.out.append
        cmd = w[0]
        if cmd == 'NEW':
            i, name, size, mode, sync, cache, flags = int(w[1]), w[2], *map(int, w[3:8])
            z = C.create_string_buffer(name.encode(), len(name) + 8)
            pager = P()
            rc = L.sqlite3PagerOpen(C.addressof(self.vfs), C.byref(pager), z, 16, 0, flags, self.reinit)
            if rc:
                self.pagers.pop(i, None)
                out('%d' % rc)
                return
            L.sqlite3PagerSetBusyHandler(pager, self.busy, None)
            sz = C.c_uint(size)
            rc = L.sqlite3PagerSetPagesize(pager, C.byref(sz), -1)
            self.pagers[i] = dict(pager=pager, one=None, size=sz.value, name=z)
            L.sqlite3PagerSetFlags(pager, sync)
            L.sqlite3PagerSetCachesize(pager, cache)
            mode = L.sqlite3PagerSetJournalMode(pager, mode)
            out('%d %d %d %d' % (rc, sz.value, mode, L.sqlite3PagerIsreadonly(pager)))
        elif cmd == 'X':
            p = self.pagers.pop(int(w[1]), None)
            if p and p['one']:
                L.sqlite3PagerUnrefPageOne(p['one'])
            out('%d' % L.sqlite3PagerClose(p['pager'], None) if p else '-')
        elif cmd == 'CP':
            d = self.files.get(w[1])
            self.files.pop(w[2], None)
            if d is not None:
                self.files[w[2]] = bytearray(d)
            out('%d' % len(d or b''))
        elif cmd == 'H':
            d = self.files.get(w[1])
            out('none' if d is None else hexhash(d))
        elif cmd == 'DIE':
            self.left, self.torn, self.dead = int(w[1]), int(w[2]), False
            out('ok')
        elif cmd == 'REVIVE':
            out('%d' % self.dead)
            self.left, self.dead = -1, False
        elif cmd == 'RS':
            L.sqlite3_randomness(0, None)
            out('ok')
        elif cmd == 'TRACE':
            self.trace = bool(int(w[1]))
            out('ok')
        elif cmd == 'RO':
            self.readonly.add(w[1][0])
            out('ok')
        elif cmd == 'SNAP':                             # here only: keep the files of this moment
            self.snap[w[1]] = {n: bytes(self.files[n]) for n in w[2:] if n in self.files}
        elif cmd in ('MEMBASE', 'MEM'):
            out('ok' if cmd == 'MEMBASE' else '# mem')
        else:
            p = self.pagers.get(int(w[1]))
            if not p:
                out('closed')
                return
            pg_ = p['pager']
            if cmd == 'L':
                rc, count = L.sqlite3PagerSharedLock(pg_), C.c_int(0)
                if not rc and not p['one']:
                    rc, pg = self.page(p, 1)
                    p['one'] = pg if pg.value else None
                if not rc:
                    L.sqlite3PagerPagecount(pg_, C.byref(count))
                out('%d %d' % (rc, count.value))
            elif cmd == 'U':
                if p['one']:
                    L.sqlite3PagerUnrefPageOne(p['one'])
                p['one'] = None
                out('ok')
            elif cmd == 'B':
                p['bad'] = False
                out('%d' % L.sqlite3PagerBegin(pg_, int(w[2]), 0))
            elif cmd == 'SO':
                out('%d' % L.sqlite3PagerOpenSavepoint(pg_, int(w[2])))
            elif cmd == 'SP':
                out('%d' % L.sqlite3PagerSavepoint(pg_, int(w[2]), int(w[3])))
            elif cmd == 'XL':
                out('%d' % L.sqlite3PagerExclusiveLock(pg_))
            elif cmd in ('P', 'F'):
                rc, pg = self.page(p, int(w[2]))
                if not rc:
                    rc = L.sqlite3PagerWrite(pg)
                    if not rc:
                        data = L.sqlite3PagerGetData(pg)
                        if cmd == 'P':
                            b = bytes.fromhex(w[4])
                            C.memmove(data + int(w[3]), b, len(b))
                        else:
                            b = S.pattern(p['size'], int(w[3]))
                            C.memmove(data, b, len(b))
                    L.sqlite3PagerUnref(pg)
                p['bad'] = p.get('bad') or rc != 0
                out('%d' % rc)
            elif cmd == 'A':
                old, new, hits = bytes([int(w[3])]) * 8, bytes([int(w[4])]) * 8, 0
                rc, pg = self.page(p, int(w[2]))
                if not rc:
                    data = L.sqlite3PagerGetData(pg)
                    buf = C.string_at(data, p['size'])
                    off = buf.find(old)
                    while off >= 0 and not rc:
                        if not hits:
                            rc = L.sqlite3PagerWrite(pg)
                        if not rc:
                            C.memmove(data + off, new, 8)
                            hits += 1
                        off = buf.find(old, off + 8)
                    L.sqlite3PagerUnref(pg)
                p['bad'] = p.get('bad') or rc != 0
                out('%d %d' % (rc, hits))
            elif cmd == 'G':
                rc, pg = self.page(p, int(w[2]))
                if not rc:
                    out('%d %X' % (rc, S.fnv(C.string_at(L.sqlite3PagerGetData(pg), p['size']))))
                    L.sqlite3PagerUnref(pg)
                else:
                    out('%d' % rc)
            elif cmd == 'N':
                count = C.c_int(0)
                L.sqlite3PagerPagecount(pg_, C.byref(count))
                out('%d' % count.value)
            elif cmd == 'T':
                L.sqlite3PagerTruncateImage(pg_, int(w[2]))
                out('ok')
            elif cmd == 'C':
                if p.get('bad'):
                    out('skip')
                    return
                rc, rc2 = L.sqlite3PagerCommitPhaseOne(pg_, None, 0), -1
                if not rc:
                    rc2 = L.sqlite3PagerCommitPhaseTwo(pg_)
                out('%d %d' % (rc, rc2))
            elif cmd == 'R':
                out('%d' % L.sqlite3PagerRollback(pg_))
            else:
                out('?? ' + cmd)


# ---------------------------------------------------------------- the host's SQLite

def make_db(path, ps, rows, width=200):
    if os.path.exists(path):
        os.remove(path)
    con = sqlite3.connect(path, isolation_level=None)
    con.execute('PRAGMA page_size=%d' % ps)
    con.execute('CREATE TABLE t(a INTEGER PRIMARY KEY, b TEXT)')
    con.execute('BEGIN')
    con.executemany('INSERT INTO t VALUES(?,?)', ((i, 'a' * width) for i in range(1, rows + 1)))
    con.execute('COMMIT')
    con.close()
    return open(path, 'rb').read()


def rows_of(db, journal=None):
    """What the host's SQLite reads, after it has dealt with a journal. (integrity, rows)."""
    with tempfile.TemporaryDirectory(dir=S.WORK) as d:
        path = os.path.join(d, 'x.db')
        open(path, 'wb').write(db)
        if journal is not None:
            open(path + '-journal', 'wb').write(journal)
        try:
            con = sqlite3.connect(path)
            ok = con.execute('PRAGMA integrity_check').fetchall()
            rows = con.execute('SELECT a, b FROM t ORDER BY a').fetchall()
            con.close()
        except sqlite3.DatabaseError as x:
            return str(x), None
        return ok[0][0], rows


def hot_journal(folder, base, mode):
    """The host's SQLite, gone in the middle of a transaction: (database, journal)."""
    path = os.path.join(folder, 'hot.db')
    for p in (path, path + '-journal'):
        if os.path.exists(p):
            os.remove(p)
    shutil.copy(base, path)
    code = ('import os, sqlite3, sys\n'
            'con = sqlite3.connect(sys.argv[1], isolation_level=None)\n'
            'con.execute("PRAGMA journal_mode=%s")\n'
            'con.execute("PRAGMA cache_size=5")\n'
            'con.execute("BEGIN")\n'
            'con.execute("UPDATE t SET b=replace(b,\'a\',\'z\')")\n'
            'con.execute("INSERT INTO t SELECT a+1000000, b FROM t")\n'
            'os._exit(0)\n') % mode
    subprocess.run([sys.executable, '-I', '-c', code, path], check=True)
    return open(path, 'rb').read(), open(path + '-journal', 'rb').read()


# ---------------------------------------------------------------- the scripts

def header(n):
    return n.to_bytes(4, 'big').hex().upper()


class Script(list):
    def __call__(self, line):
        self.append(line)

    def open(self, name, ps, mode=DELETE, i=0, cache=10, sync=FULL_SYNC, flags=RW):
        self('NEW %d %s %d %d %d %d %d' % (i, name, ps, mode, sync, cache, flags))

    def change(self, pages, old='a', new='b', i=0):
        for p in pages:
            self('A %d %d %d %d' % (i, p, ord(old), ord(new)))

    def grow(self, n, i=0):
        """Three pages more, on the free list, as a B-tree would leave them."""
        self('P %d 1 28 %s' % (i, header(n + 3)))
        self('P %d 1 32 %s' % (i, header(n + 1) + header(3)))
        self('F %d %d 5' % (i, n + 2))
        self('F %d %d 6' % (i, n + 3))
        self('P %d %d 0 %s' % (i, n + 1, header(0) + header(2) + header(n + 2) + header(n + 3)))


def combos(a, here):
    files, sc, notes = {}, Script(), []
    for ps in (512, 1024, 4096, 65536):
        rows = {512: 300, 1024: 600, 4096: 1500, 65536: 3000}[ps]
        base = 'b%d.db' % ps
        data = make_db(os.path.join(here, base), ps, rows)
        files[DIR + base] = data
        n = len(data) // ps
        for mode, mname in MODES.items():
            w = a.dir + 'w.db'
            sc('CP %s%s %s' % (DIR, base, w))
            sc('CP %snone %s-journal' % (DIR, w))
            sc('RS')
            sc.open(w, ps, mode)
            sc('L 0')
            sc('B 0 0')
            sc.change(range(2, n + 1))
            sc.grow(n)
            sc('C 0')
            sc('N 0')
            for p in (1, 2, n, n + 1, n + 3):
                sc('G 0 %d' % p)
            sc('H %s-journal' % w)
            sc('X 0')
            sc('H %s' % w)
            sc('H %s-journal' % w)
            sc('SNAP c%d-%s %s' % (ps, mname, w))
            notes.append(('commit', 'c%d-%s' % (ps, mname), ps, n))
            # roll back: byte for byte the old file (SQLite leaves it undefined with journal mode off)
            if mode != OFF:
                sc('RS')
                sc.open(w, ps, mode)
                sc('L 0')
                sc('H %s' % w)
                sc('B 0 0')
                sc.change(range(2, n + 1), 'b', 'c')
                sc('P 0 1 100 0D0000000001')
                sc('R 0')
                sc('X 0')
                sc('SNAP r%d-%s %s' % (ps, mname, w))
                sc('H %s' % w)
                notes.append(('rollback', 'r%d-%s' % (ps, mname), ps, mname))
            # shrink: the three pages go again
            sc('RS')
            sc.open(w, ps, mode)
            sc('L 0')
            sc('B 0 0')
            sc('P 0 1 28 %s' % (header(n) + header(0) + header(0)))
            sc('T 0 %d' % n)
            sc('C 0')
            sc('X 0')
            sc('H %s' % w)
            sc('SNAP s%d-%s %s' % (ps, mname, w))
            notes.append(('shrink', 's%d-%s' % (ps, mname), ps, n))
            # savepoints: their pages go to a second journal, in memory until it is 64 KB, then
            # in a file with no name (with journal mode off: undefined)
            if mode == OFF:
                continue
            sc('CP %s%s %s' % (DIR, base, w))
            sc('CP %snone %s-journal' % (DIR, w))
            sc('RS')
            sc.open(w, ps, mode)
            sc('L 0')
            sc('B 0 0')
            sc.change(range(2, n + 1))                  # a to b
            sc('SO 0 1')
            sc.change(range(2, n + 1), 'b', 'c')
            sc('SO 0 2')
            sc.change(range(2, n + 1), 'c', 'd')
            sc('SP 0 2 1')                              # back to c
            sc('G 0 2')
            sc('SP 0 2 0')                              # back to b
            sc('G 0 2')
            sc('SP 0 1 0')                              # release
            sc('C 0')
            sc('X 0')
            sc('H %s' % w)
            sc('SNAP p%d-%s %s' % (ps, mname, w))
            notes.append(('savepoint', 'p%d-%s' % (ps, mname), ps, n))
    if a.dir != DIR:
        sc('CP %sw.db %sw.db' % (a.dir, DIR))
    outs = [('/Temp/w.db', os.path.join(here, 'w.db'))]

    def judge(yard, fail):
        good = 0
        for kind, key, ps, x in notes:
            db = yard.snap[key][a.dir + 'w.db']
            if kind == 'rollback':
                before = yard.snap['c' + key[1:]][a.dir + 'w.db']
                # a rollback leaves the change counter alone: the same bytes
                if db != before:
                    fail.append('%s: not the old file' % key)
                else:
                    good += 1
                continue
            ok, rows = rows_of(db)
            want = x + 3 if kind == 'commit' else x
            if kind == 'savepoint':
                want = x
            if ok != 'ok' or len(db) != want * ps or not rows or \
                    any(set(b) - {'a', 'b'} or len(b) != 200 for _, b in rows) or \
                    sum(b.count('b') for _, b in rows) < 100 * len(rows):
                fail.append('%s: the host says %s, %d pages' % (key, ok[:80], len(db) // ps))
            else:
                good += 1
        print('files with no name opened for savepoints: %d'
              % sum(1 for x in yard.out if x.startswith('t o ? ')))
        print('host: %d of %d files as expected (integrity_check, rows, size)'
              % (good, len(notes)))
        got = os.path.join(here, 'w.db')
        if os.path.exists(got) and open(got, 'rb').read() != bytes(yard.files[a.dir + 'w.db']):
            fail.append('the last file copied out differs')
    return files, sc, outs, judge


def hot(a, here):
    files, sc, checks = {}, Script(), []
    for ps in (512, 1024, 4096, 65536):
        rows = {512: 300, 1024: 600, 4096: 1500, 65536: 4000}[ps]
        base = os.path.join(here, 'b.db')
        data = make_db(base, ps, rows)
        for mode in (DELETE, TRUNCATE, PERSIST):
            db, journal = hot_journal(here, base, MODES[mode])
            k = 'h%d%s.db' % (ps, MODES[mode][0])
            files[DIR + k] = db
            files[DIR + k + '-journal'] = journal
            checks.append((k, data, db, journal, ps, mode))
            sc('RS')
            sc.open(DIR + k, ps, mode)
            sc('L 0')
            sc('X 0')
            sc('H %s%s' % (DIR, k))
            sc('H %s%s-journal' % (DIR, k))
    outs = [('/Temp/' + k, os.path.join(here, 'out-' + k)) for k, *_ in checks]

    def judge(yard, fail):
        good = 0
        for k, old, db, journal, ps, mode in checks:
            path = os.path.join(here, 'out-' + k)
            now = open(path, 'rb').read() if os.path.exists(path) else b''
            hot_ = db != old and len(journal) > 512 and journal[0] != 0
            if now == old and hot_:
                good += 1
            else:
                fail.append('%s: %s' % (k, 'not the old bytes' if hot_ else 'the journal was not hot'))
            print('  %s: database %d bytes (%d when stopped), journal %d: %s' %
                  (k, len(now), len(db), len(journal), 'old state' if now == old else 'WRONG'))
        print('hot journals of the host rolled back byte for byte: %d of %d' % (good, len(checks)))
    return files, sc, outs, judge


def crash(a, here):
    files, sc, cases = {}, Script(), []
    lib = a.lib
    for ps, mode, every in ((1024, DELETE, 1), (1024, TRUNCATE, 4), (1024, PERSIST, 4),
                            (4096, DELETE, 3), (512, PERSIST, 5), (65536, DELETE, 7)):
        base = 'k%d.db' % ps
        data = make_db(os.path.join(here, base), ps, {512: 60, 1024: 110, 4096: 440, 65536: 2500}[ps])
        files[DIR + base] = data
        n = len(data) // ps

        def one(s, name, die, torn):
            w = DIR + name
            s('CP %s%s %s' % (DIR, base, w))
            s('RS')
            s.open(w, ps, mode, cache=5)
            s('L 0')
            s('B 0 0')
            if die is not None:
                s('DIE %d %d' % (die, torn))
            s.change(range(2, n + 1))
            s.grow(n)
            s('C 0')
        # how many changes does the whole transaction make?
        probe = Yard(lib, {DIR + base: data})
        s = Script()
        one(s, 'p.db', None, 0)
        s('X 0')
        ops = sum(1 for x in probe.run(s) if x.startswith(('t w', 't t', 't s', 't d')))
        probe.run(['H ' + DIR + 'p.db'])
        new = bytes(probe.files[DIR + 'p.db'])
        print('page size %d, journal %s: %d changes of the disk in one transaction, every %d. stopped'
              % (ps, MODES[mode], ops, every))
        dies = list(range(0, ops, every))
        if ops - 1 not in dies:
            dies.append(ops - 1)
        for k in dies:
            name = 'c%d.db' % len(cases)
            torn = (len(cases) % 3) == 0
            one(sc, name, k, int(torn))
            sc('X 0')
            sc('REVIVE')
            sc('H %s%s' % (DIR, name))
            sc('H %s%s-journal' % (DIR, name))
            sc('SNAP %s %s%s %s%s-journal' % (name, DIR, name, DIR, name))
            # every sixth: stopped a second time, while rolling back
            again = len(cases) % 6 == 1
            if again:
                sc.open(DIR + name, ps, mode)
                sc('DIE %d 1' % (len(cases) % 5))
                sc('L 0')
                sc('X 0')
                sc('REVIVE')
                sc('SNAP %s-2 %s%s %s%s-journal' % (name, DIR, name, DIR, name))
            # CalicOS recovers its own
            sc.open(DIR + name, ps, mode)
            sc('L 0')
            sc('X 0')
            sc('H %s%s' % (DIR, name))
            sc('SNAP %s-own %s%s' % (name, DIR, name))
            cases.append((name, data, new, again))
    sc.insert(0, 'TRACE 1')
    outs = []

    def judge(yard, fail):
        ref = {}

        def state(rows, old, new):
            for key, db in (('old', old), ('new', new)):
                if db not in ref:
                    ref[db] = rows_of(db)[1]
                if rows == ref[db]:
                    return key
            return 'mixed'
        host, own, hostj = {}, {}, 0
        for name, old, new, again in cases:
            snap = yard.snap[name]
            db, j = snap[DIR + name], snap.get(DIR + name + '-journal')
            hostj += bool(j)
            for label, (d, jj) in (('', (db, j)),) + ((('-2', (yard.snap[name + '-2'][DIR + name],
                                   yard.snap[name + '-2'].get(DIR + name + '-journal'))),) if again else ()):
                ok, rows = rows_of(d, jj)
                got = state(rows, old, new) if ok == 'ok' else 'DAMAGED'
                host[got] = host.get(got, 0) + 1
                if got not in ('old', 'new'):
                    fail.append('%s%s: the host recovers to %s (%s)' % (name, label, got, ok[:60]))
            ok, rows = rows_of(yard.snap[name + '-own'][DIR + name])
            got = state(rows, old, new) if ok == 'ok' else 'DAMAGED'
            own[got] = own.get(got, 0) + 1
            if got not in ('old', 'new'):
                fail.append('%s: recovered by the pager to %s (%s)' % (name, got, ok[:60]))
        print('%d moments (%d left a journal file): recovered by the host %s; by CalicOS\'s pager %s'
              % (len(cases), hostj, host, own))
    return files, sc, outs, judge


def errors(a, here):
    files, sc, expect = {}, Script(), []

    def want(line, result):                             # an expected result, besides the yardstick's
        sc(line)
        expect.append((len([x for x in sc if not x.startswith('SNAP')]) - 1, line, result))
    base = os.path.join(here, 'e.db')
    data = make_db(base, 4096, 100)
    files[DIR + 'e.db'] = data
    n = len(data) // 4096
    w = DIR + 'w.db'
    # ---- damaged journals: whatever the original does with them, the same here
    db, j = hot_journal(here, base, 'delete')

    def patch(off, b):
        x = bytearray(j)
        x[off:off + len(b)] = b
        return bytes(x)
    rec = 4096 + 8
    sect = int.from_bytes(j[20:24], 'big')
    damaged = dict(
        magic=patch(0, b'\x00'), magic2=patch(7, b'\xff'), nrec=patch(8, b'\x00\x00\x00\x02'),
        nrecbig=patch(8, b'\x7f\xff\xff\xff'), nonce=patch(12, b'\x11\x22\x33\x44'),
        dbsize=patch(16, b'\x00\x00\x00\x01'), sector=patch(20, b'\x00\x00\x00\x03'),
        pagesize=patch(24, b'\x00\x00\x10\x01'), cksum2=patch(sect + rec + 4 + 4096, b'\x01\x02\x03\x04'),
        pgno0=patch(sect + rec, b'\x00\x00\x00\x00'), half=j[:sect + rec * 2 + 100],
        short1=j[:1], short27=j[:27], short28=j[:28], headonly=j[:sect], zeros=bytes(len(j)))
    for i, (name, jj) in enumerate(damaged.items()):
        k = DIR + 'd%d.db' % i
        files[k], files[k + '-journal'] = db, jj
        sc('RS')
        sc.open(k, 4096)
        sc('L 0')
        sc('X 0')
        sc('H ' + k)
        sc('H %s-journal' % k)
    # ---- files that are not there
    want('NEW 0 %sno.db 4096 0 35 10 %d' % (DIR, NOCREATE), '14')
    want('NEW 0 %snodir/x.db 4096 0 35 10 %d' % (DIR, RW), '14')
    want('H %sno.db' % DIR, 'none')
    # ---- a read-only drive: RedSea, the RAM drive B:
    files['B:/e.db'] = data
    sc('CP %se.db B:/e.db' % DIR)
    sc('RO B:')
    want('NEW 0 B:/e.db 4096 0 35 10 %d' % RW, '0 4096 0 1')
    want('L 0', '0 %d' % n)
    want('B 0 0', '0')              # the pager lets it: refusing is the B-tree's job
    want('R 0', '0')
    want('X 0', '0')
    # ---- the lock levels, with pagers on one file
    sc('CP %se.db %s' % (DIR, w))
    for i in (0, 1, 2):
        sc.open(w, 4096, i=i)
    want('L 0', '0 %d' % n)
    want('L 1', '0 %d' % n)
    want('B 0 0', '0')              # 0 RESERVED
    want('B 1 0', '5')
    want('L 2', '0 %d' % n)
    want('U 2', 'ok')
    want('P 0 2 0 0D', '0')
    want('XL 0', '5')               # 1 still reads: 0 holds PENDING
    want('L 2', '5 0')              # no new readers
    want('B 1 0', '5')
    want('U 1', 'ok')
    want('XL 0', '0')               # EXCLUSIVE
    want('L 1', '5 0')
    want('C 0', '0 0')
    want('U 0', 'ok')
    want('L 1', '0 %d' % n)
    want('B 1 1', '0')              # EXCLUSIVE at once
    want('L 2', '5 0')
    want('R 1', '0')
    want('L 2', '0 %d' % n)
    for i in (0, 1, 2):
        sc('X %d' % i)
    sc('H ' + w)
    # ---- 100 opens: nothing stays behind
    def cycle(i):
        sc('CP %se.db %s' % (DIR, w))
        sc.open(w, (512, 4096)[0] if False else 4096, mode=(DELETE, TRUNCATE, PERSIST, MEMORY)[i % 4])
        sc('L 0')
        sc('B 0 0')
        sc('P 0 3 0 %s' % header(i))
        sc('C 0' if i % 2 else 'R 0')
        sc('X 0')
    sc('TRACE 0')
    for i in range(4):
        cycle(i)
    sc('MEMBASE')
    for i in range(100):
        cycle(i)
    sc('MEM')
    sc('TRACE 1')
    # ---- a full disk (E:, 8 MB); not for the yardstick, which has no disk
    full = ['RS', 'CP %se.db E:/f.db' % DIR, 'H E:/f.db', 'TRACE 0',
            'NEW 0 E:/f.db 4096 0 35 10 %d' % RW, 'L 0', 'B 0 0', 'A 0 2 97 98']
    full += ['F 0 %d %d' % (n + 1 + i, i) for i in range(2500)]
    # after SQLITE_FULL the pager is in its error state: the journal stays and the next reader
    # plays it back, as on any system
    full += ['C 0', 'R 0', 'X 0', 'H E:/f.db-journal', 'NEW 0 E:/f.db 4096 0 35 10 %d' % RW, 'L 0',
             'X 0', 'H E:/f.db', 'H E:/f.db-journal', 'NEW 0 E:/f.db 4096 0 35 10 %d' % RW,
             'L 0', 'B 0 0', 'A 0 2 97 98', 'C 0', 'X 0']
    a.full = full
    sc.extend(full)
    outs = []

    def judge(yard, fail):
        bad = 0
        got = [x for x in a.got if not x.startswith(('t ', '# '))]
        ours = [x for x in yard.out if not x.startswith(('t ', '# '))]
        del ours
        # expected results, by position among the lines that are not trace
        for pos, line, result in expect:
            g = got[pos] if pos < len(got) else '(missing)'
            if g != result:
                bad += 1
                fail.append('%s: want %s, got %s' % (line, result, g))
        print('expected results: %d of %d' % (len(expect) - bad, len(expect)))
        tail = got[len(got) - len(full):]
        before = tail[2]
        fails = [x for x in tail if x in ('13', '13 -1')]
        first = next((i for i, x in enumerate(tail[8:8 + 2500]) if x != '0'), None)
        after = tail[full.index('H E:/f.db', 3)]
        left = tail[full.index('H E:/f.db-journal')]
        journal = tail[full.index('H E:/f.db', 3) + 1]
        print('full disk: first failure %s at page %s of 2500, R %s; file before %s, '
              'journal left %s; after the next open: file %s, journal %s; then %s'
              % (fails[0] if fails else None, first, tail[full.index('R 0')], before, left, after,
                 journal, tail[-2]))
        if first is None or before != after or left == 'none' or journal != 'none' or tail[-2] != '0 0':
            fail.append('the full disk test')
    return files, sc, outs, judge


# ---------------------------------------------------------------- real stops of the VM

def apply(db, ps, old, new):
    """What command A does to every page but the first."""
    out = bytearray(db)
    for base in range(ps, len(out), ps):
        page = bytes(out[base:base + ps])
        off = page.find(old * 8)
        while off >= 0:
            out[base + off:base + off + 8] = new * 8
            off = page.find(old * 8, off + 8)
    return bytes(out)


def letter(k):
    return bytes([97 + k % 26])


def kill(a, out, base):
    """A VM that commits one transaction after another is killed at a random moment. Whatever is
    on the disk then, the host must read as the last reported state or the next one."""
    R = random.Random(a.seed)
    here = os.path.join(S.WORK, 'kill')
    shutil.rmtree(here, ignore_errors=True)
    os.makedirs(here)
    fail, tally, notes, moments = [], {}, {}, 0
    for run in range(a.kills):
        ps = (1024, 4096)[run % 2]
        mode = (DELETE, TRUNCATE, PERSIST)[run % 3]
        rows = {1024: 200, 4096: 700}[ps]
        data = make_db(os.path.join(here, 'k.db'), ps, rows)
        n = len(data) // ps
        w = DIR + 'k.db'
        sc = Script()
        sc('TRACE 0')
        sc('RS')
        sc.open(w, ps, mode)
        sc('L 0')
        sc('SAY GO 0')
        for k in range(1, 1200):
            sc('B 0 0')
            sc.change(range(2, n + 1), letter(k - 1).decode(), letter(k).decode())
            # odd ones make the file three pages longer, even ones shorten it again
            if k % 2:
                sc.grow(n)
            else:
                sc('P 0 1 28 %s' % (header(n) + header(0) + header(0)))
                sc('T 0 %d' % n)
            sc('C 0')
            sc('SAY C %d' % k)
        open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(sc) + '\n')
        delay = round(R.uniform(0.02, 3.0), 3)
        got, journal = os.path.join(here, 'got.db'), os.path.join(here, 'got.journal')
        for p in (got, journal):
            if os.path.exists(p):
                os.remove(p)
        ok = S.vm('s10-kill', base, os.path.join(S.HERE, 'Pager.HC'),
                  inputs=[(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT'),
                          (os.path.join(here, 'k.db'), '/Temp/k.db')],
                  outputs=[('/Temp/k.db', got), ('/Temp/k.db-journal', journal)],
                  stop=delay, seconds=90, quiet=True)
        serial = open(os.path.join(S.WORK, 'vm', 's10-kill.serial'), 'rb').read().decode('latin-1')
        done = [int(x.split()[1]) for x in serial.split('\n') if x.startswith('SQ-C ') and len(x.split()) > 1]
        last = done[-1] if done else 0
        if not ok or not os.path.exists(got):
            fail.append('run %d: the VM was not stopped, or the file is gone' % run)
            continue
        moments += 1
        db = open(got, 'rb').read()
        j = open(journal, 'rb').read() if os.path.exists(journal) else None
        # the states that may be there: after transaction `last`, and after `last`+1
        state, states = data, {}
        for k in range(0, last + 2):
            if k:
                state = apply(state, ps, letter(k - 1), letter(k))
            if k >= last:
                states[k] = state
        ok_, got_rows = rows_of(db, j)
        which = None
        for k, s in states.items():
            if got_rows == rows_of(s)[1]:
                which = 'the last reported' if k == last else 'the one after'
        verdict = which if ok_ == 'ok' and which else 'DAMAGED (%s)' % ok_[:60]
        tally[verdict] = tally.get(verdict, 0) + 1
        if not which or ok_ != 'ok':
            fail.append('run %d (page %d, %s, %.3f s, %d committed): %s' %
                        (run, ps, MODES[mode], delay, last, verdict))
        rc, lines = S.fsck(os.path.join(S.WORK, 'vm', 's10-kill.raw'), 63)
        kinds = set()
        for i, x in enumerate(lines):
            if x.startswith('/Temp') or x.startswith('/TEMP'):
                kinds.add(x.split('/')[-1] + ': ' + (lines[i + 1].strip()[:50] if i + 1 < len(lines) else ''))
            if 'Reclaimed' in x or 'unused cluster' in x or 'FATs differ' in x or 'share cluster' in x:
                kinds.add(x.strip()[:60])
        for x in kinds:
            key = ''.join('N' if c.isdigit() else c for c in x)
            notes[key] = notes.get(key, 0) + 1
        print('run %2d: page %4d %-8s stopped %.3f s in, after commit %3d; db %6d bytes, journal %s: %s'
              % (run, ps, MODES[mode], delay, last, len(db), 'none' if j is None else len(j), verdict))
    print('%d stops: %s' % (moments, tally))
    print('fsck.fat -n of the stopped volumes (runs with this message):')
    for x, c in sorted(notes.items()):
        print('  %2d  %s' % (c, x))
    S.drop_vm('s10-kill')
    if os.path.exists(base):
        os.remove(base)
    if not fail:
        shutil.rmtree(here)
    print('pager kill: %s' % ('FAILED: ' + '; '.join(fail[:6]) if fail else 'passed'))
    sys.exit(1 if fail else 0)


# ---------------------------------------------------------------- running

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('group', choices=('combos', 'hot', 'crash', 'errors', 'kill'))
    ap.add_argument('--seed', type=int, default=10)
    ap.add_argument('--kills', type=int, default=24)
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    ap.add_argument('--disk', choices=('sata', 'nvme'), default='sata',
                    help='combos only: nvme puts the database on an NVMe disk, L:')
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--seconds', type=int, default=300)
    a = ap.parse_args()
    a.lib = convtest.yardstick(os.path.expanduser(a.ref), os.path.expanduser(a.yardstick))
    out = S.translate(a.ref)
    if a.mutate:
        mutate(out, a.mutate)
    base = S.guest_base(out)
    if a.group == 'kill':
        kill(a, out, base)
    here = os.path.join(S.WORK, a.group)
    shutil.rmtree(here, ignore_errors=True)
    os.makedirs(here)
    a.dir = 'L:/' if a.disk == 'nvme' else DIR
    files, script, outs, judge = globals()[a.group](a, here)
    ops = [x for x in script if not x.startswith('SNAP')]
    open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(ops) + '\n')
    # the yardstick: everything up to the full disk, which it has no disk for
    yard = Yard(a.lib, files)
    stop = len(script) - len(getattr(a, 'full', []))
    yard.run(script[:stop])
    want = [x for x in yard.out if not x.startswith('# ')]
    inputs = [(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT')]
    for name, data in files.items():
        if name.startswith(DIR):
            p = os.path.join(here, 'in-' + name[len(DIR):])
            open(p, 'wb').write(data)
            inputs.append((p, name[2:]))
    got_file = os.path.join(here, 'Test.TXT')
    qemu = []
    if a.group == 'errors':
        disk = S.fat_disk(os.path.join(here, 'small.img'), 8, bits=16, cluster=2)
        qemu = ['-drive', 'id=d1,if=none,format=raw,cache=unsafe,file=' + disk,
                '-device', 'ide-hd,drive=d1,bus=ide.1']
    if a.disk == 'nvme':
        disk = S.fat_disk(os.path.join(here, 'nvme.img'), 128, mbr=True)
        qemu = ['-drive', 'id=n1,if=none,format=raw,cache=unsafe,file=' + disk,
                '-device', 'nvme,drive=n1,serial=sqnvme']
    name = 's10-' + a.group
    t0 = time.time()
    ok = S.vm(name, base, os.path.join(S.HERE, 'Pager.HC'), inputs=inputs,
              outputs=[('/Temp/Test.TXT', got_file)] + outs, seconds=a.seconds, qemu=qemu)
    took = time.time() - t0
    fail = [] if ok else ['the VM run failed']
    if not os.path.exists(got_file):
        print(S.vm_log(name)[-3000:])
        sys.exit('pager %s: FAILED, no results; see build/sq/s10/vm/%s.job' % (a.group, name))
    lines = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
    end = lines.pop() if lines and lines[-1].startswith('END ') else None
    a.got = lines
    for x in lines:
        if x.startswith('# '):
            print('CalicOS:', x[2:])
            if x.startswith('# mem '):
                _, _, mem, open_files = x.split()
                if int(mem) > 0 or open_files != '0':
                    fail.append('left behind: %s bytes, %s files' % (mem, open_files))
    got = [x for x in lines if not x.startswith('# ')]
    n = len(want)
    bad = [(i, want[i], got[i] if i < len(got) else '(missing)') for i in range(n)
           if i >= len(got) or got[i] != want[i]]
    traced = sum(1 for x in want if x.startswith('t '))
    print('%d commands; %d lines compared with the original\'s pager (%d of them calls to the VFS, '
          '%d writes): %d differ' % (len(ops), n, traced, sum(1 for x in want if x.startswith('t w')),
                                     len(bad)))
    if bad:
        i = bad[0][0]
        for k in range(max(0, i - 6), min(n, i + 4)):
            print('  %d: want %-60s got %s' % (k, want[k][:60], got[k][:60] if k < len(got) else '-'))
        fail.append('%d lines differ from the original' % len(bad))
    if not end:
        fail.append('no END line')
    judge(yard, fail)
    S.drop_vm(name)
    if os.path.exists(base):
        os.remove(base)
    shutil.rmtree(here if not fail else os.path.join(here, 'none'), ignore_errors=True)
    print('pager %s: %s (%.0f s in the VM)' % (a.group, 'FAILED: ' + '; '.join(fail[:8]) +
                                               ('; %d more' % (len(fail) - 8) if len(fail) > 8 else '')
                                               if fail else 'passed', took))
    sys.exit(1 if fail else 0)


if __name__ == '__main__':
    main()

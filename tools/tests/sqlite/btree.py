#!/usr/bin/env python3
"""Step 11, milestone E: the B-tree functions in CalicOS against the original's btree.c.

    btree.py GROUP [--seed N] [--no-asserts] [--mutate NAME]    GROUP: random, big, host, damage

The script of calls is made here while the same calls run on the yardstick (the original compiled
by clang) under a VFS in memory, then CalicOS (Btree.HC) runs the script. Every result, every value
read, every call that changes a file (offset, length, hash of the bytes) and every lock must be the
same line, and the database files at the end the same bytes, with nothing left out: both sides have
the same version number and fixed random numbers.

random  random calls, several sequences of them: page sizes, reserved bytes, auto-vacuum, journal
        modes; tables and index trees; cursors; savepoints; rollback; backup; integrity check.
big     20,000 rows and an index on each of the page sizes 512, 4096, 65536, then a third of the
        rows deleted and some rewritten. Time, memory and stack are measured.
host    databases made by the host's SQLite are read (and then changed) through the B-tree.
damage  random bytes changed in the B-tree pages of such files: the same errors and the same data.

A valid sqlite_schema without a schema layer: page 1 is the root of the table sqlite_schema, an
ordinary tree with integer keys. Its rows are records (type, name, tbl_name, rootpage, sql) made
here and sent as bytes (RAW), so the host's SQLite opens the files.

--mutate puts one deliberate mistake into a copy of the translation. The test must then FAIL.
"""
import argparse, ctypes as C, hashlib, os, random, shutil, sqlite3, struct, sys, time

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import convtest                                                    # noqa: E402
import pager                                                       # noqa: E402
import step10 as S                                                 # noqa: E402

WORK = os.path.join(S.TOP, 'build', 'sq', 's11')
DIR = 'C:/Temp/'
P, I, U, L64 = C.c_void_p, C.c_int, C.c_uint, C.c_longlong
INT, BLOB, TEXT, NUM, IDX = range(5)
SAVEPOSITION, APPEND, PREFORMAT, WRCSR = 2, 8, 0x80, 4
DONE, ABORT_ROLLBACK = 101, 516

MUTATIONS = {
    # name: (file, text in the translation, what it becomes)
    'table-seek': ('btree.HC', 'nCellKey = sqlite3VarintValue(pCell);\n      if (nCellKey < intKey) {',
                   'nCellKey = sqlite3VarintValue(pCell);\n      if (nCellKey <= intKey) {'),
    'index-seek': ('btree.HC', '      if (c < 0) {\n        lwr = idx + 1;',
                   '      if (c < 0) {\n        lwr = idx + 2;'),
    'balance-shift': ('btree.HC', 'if (szRight + szD + 2 > szLeft - (',    # only the layout
                      'if (szRight + szD + 2 > szLeft + ('),
    'free-slot': ('btree.HC', '      if (x < 4) {', '      if (x <= 4) {'),  # only the layout
    'overwrite-last-byte': ('btree.HC', 'SqMemMove(pDest,pX->pData + iOffset,iAmt);',
                            'SqMemMove(pDest,pX->pData + iOffset,iAmt - 1);'),
    'freelist-count': ('btree.HC', 'sqlite3Put4byte(&pTrunk->aData[4],(nLeaf + 1) & 0xFFFFFFFF);',
                       'sqlite3Put4byte(&pTrunk->aData[4],nLeaf & 0xFFFFFFFF);'),
    'saved-position': ('btree.HC', 'pCur->nKey = sqlite3BtreeIntegerKey(pCur);',
                       'pCur->nKey = sqlite3BtreeIntegerKey(pCur) + 1;'),
    'savepoint-cursors': ('btree.HC', 'if (op == SAVEPOINT_ROLLBACK) {\n      rc = saveAllCursors(pBt,0,0);',
                          'if (op == SAVEPOINT_ROLLBACK) {\n      rc = 0;'),
    'ptrmap-overflow': ('btree.HC', 'if (info.nLocal < info.nPayload) {\n    I64 ovfl;',
                        'if (info.nLocal > info.nPayload) {\n    I64 ovfl;'),
    'backup-update': ('backup.HC', '    backupUpdate(pBackup,iPage,aData);', '    no_warn iPage,aData;'),
    'backup-offset': ('backup.HC', 'U8 *zOut = &zDestData[iOff%nDestPgsz];',
                      'U8 *zOut = &zDestData[0];'),
    'child-check': ('btree.HC', 'if (rc == SQLITE_OK && (pCur->pPage->nCell < 1 || '
                                'pCur->pPage->intKey != pCur->curIntKey)) {',
                    'if (rc == SQLITE_OK && pCur->pPage->intKey != pCur->curIntKey) {', 2),   # damage
}


# ---------------------------------------------------------------- records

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


def record(fields):
    """A record of the file format from None, int, bytes and str values (as Btree.HC's MkRec)."""
    types, body = [], b''
    for v in fields:
        if v is None:
            types.append(0)
        elif isinstance(v, int):
            for t, n in ((1, 1), (2, 2), (3, 3), (4, 4), (6, 8)):
                if -(1 << (8 * n - 1)) <= v < 1 << (8 * n - 1):
                    break
            types.append(t)
            body += v.to_bytes(n, 'big', signed=True)
        elif isinstance(v, bytes):
            types.append(12 + 2 * len(v))
            body += v
        else:
            types.append(13 + 2 * len(v.encode()))
            body += v.encode()
    head = b''.join(varint(t) for t in types)
    size = len(head) + 1
    while size != len(head) + len(varint(size)):
        size = len(head) + len(varint(size))
    return varint(size) + head + body


def get_varint(b, i):
    v = 0
    for k in range(8):
        v = v << 7 | (b[i + k] & 127)
        if not b[i + k] & 128:
            return v, i + k + 1
    return v << 8 | b[i + 8], i + 9


def unrecord(b):
    size, i = get_varint(b, 0)
    at, out = size, []
    while i < size:
        t, i = get_varint(b, i)
        if t == 0:
            out.append(None)
        elif t <= 6:
            n = (0, 1, 2, 3, 4, 6, 8)[t]
            out.append(int.from_bytes(b[at:at + n], 'big', signed=True))
            at += n
        elif t in (8, 9):
            out.append(t - 8)
        elif t == 7:
            out.append(struct.unpack('>d', b[at:at + 8])[0])
            at += 8
        else:
            n = (t - 12) // 2
            out.append(b[at:at + n] if not t & 1 else b[at:at + n].decode('latin-1'))
            at += n
    return out


def key_value(kind, ident, seed, length):
    if kind == NUM:
        return (ident - 2000) * 1000003
    if kind == TEXT:
        return '%08d' % ident + ''.join(chr(97 + (seed + i) % 26) for i in range(length))
    return ident.to_bytes(4, 'big') + S.pattern(length, seed)


def wr_record(kind, ident, kseed, klen, vseed=0, vlen=0, fields=2):
    f = [key_value(kind, ident, kseed, klen)]
    if fields > 1:
        f.append(S.pattern(vlen, vseed))
    return record(f)


def int_row(vseed, vlen, nzero):
    """(NULL,v) without v's last nzero bytes, which are zero: BtreePayload.nZero."""
    r = record([None, S.pattern(vlen, vseed) + bytes(nzero)])
    return r[:len(r) - nzero]


def big_b(rowid):
    h = rowid * 2654435761 & 0xFFFFFFFF
    return h.to_bytes(4, 'big') + S.pattern(4 + rowid * 7 % 24 - 4, rowid)


def big_len(rowid, ver):
    if not rowid % 97:
        return (rowid * 37 + ver * 1009) % 100001
    return (rowid * 31 + ver * 7) % 180


def big_row(rowid, ver):
    return record([None, big_b(rowid), S.pattern(big_len(rowid, ver), rowid * 3 + ver)])


def schema_record(n, kind, root, desc):
    name = 't%d' % n
    if kind == INT:
        sql = 'CREATE TABLE %s(a INTEGER PRIMARY KEY,v BLOB)' % name
    else:
        sql = 'CREATE TABLE %s(k %s PRIMARY KEY%s,v BLOB) WITHOUT ROWID' % (
            name, {BLOB: 'BLOB', TEXT: 'TEXT', NUM: 'INTEGER'}[kind], ' DESC' if desc else '')
    return record(['table', name, name, root, sql])


# ---------------------------------------------------------------- the yardstick's side

class Payload(C.Structure):
    _fields_ = [('pKey', P), ('nKey', L64), ('pData', P), ('aMem', P), ('nMem', C.c_uint16),
                ('nData', I), ('nZero', I)]


class BtYard(pager.Yard):
    """The interpreter of Btree.HC, on the original's B-tree, with files held in memory."""
    SIGS = '''sqlite3RegisterBuiltinFunctions -
        sqlite3_open i:pp sqlite3_close i:p sqlite3_free -:p sqlite3_errcode i:p
        sqlite3BtreeOpen i:pppPii sqlite3BtreeClose i:p sqlite3BtreeSetCacheSize i:pi
        sqlite3BtreeSetPageSize i:piii sqlite3BtreeGetPageSize i:p sqlite3BtreeSetAutoVacuum i:pi
        sqlite3BtreeGetAutoVacuum i:p sqlite3BtreePager p:p sqlite3BtreeIsReadonly i:p
        sqlite3BtreeLastPage u:p sqlite3BtreeGetReserveNoMutex i:p sqlite3BtreeTxnState i:p
        sqlite3BtreeBeginTrans i:piP sqlite3BtreeCommitPhaseOne i:pp
        sqlite3BtreeCommitPhaseTwo i:pi sqlite3BtreeRollback i:pii sqlite3BtreeBeginStmt i:pi
        sqlite3BtreeSavepoint i:pii sqlite3BtreeCreateTable i:pPi sqlite3BtreeDropTable i:piP
        sqlite3BtreeClearTable i:pip sqlite3BtreeGetMeta -:piP sqlite3BtreeUpdateMeta i:piu
        sqlite3BtreeIncrVacuum i:p sqlite3BtreeCopyFile i:pp sqlite3BtreeCursorSize i:
        sqlite3BtreeCursorZero -:p sqlite3BtreeCursor i:puipp sqlite3BtreeCloseCursor i:p
        sqlite3BtreeFirst i:pP sqlite3BtreeLast i:pP sqlite3BtreeNext i:pi
        sqlite3BtreePrevious i:pi sqlite3BtreeEof i:p sqlite3BtreeIsEmpty i:pP
        sqlite3BtreeTableMoveto i:plip sqlite3BtreeIndexMoveto i:ppP
        sqlite3BtreeCursorHasMoved i:p sqlite3BtreeCursorRestore i:pP
        sqlite3BtreeCursorIsValidNN i:p sqlite3BtreeIntegerKey l:p sqlite3BtreePayloadSize u:p
        sqlite3BtreePayloadFetch p:pP sqlite3BtreePayload i:puup sqlite3BtreeInsert i:ppii
        sqlite3BtreeDelete i:pi sqlite3BtreeCount i:ppp sqlite3BtreeClearTableOfCursor i:p
        sqlite3BtreeTransferRow i:ppl sqlite3KeyInfoAlloc p:pii sqlite3KeyInfoUnref -:p
        sqlite3VdbeAllocUnpackedRecord p:p sqlite3VdbeRecordUnpack -:ipp
        sqlite3VdbeRecordCompare i:ipp sqlite3DbFree -:pp
        sqlite3BtreeIntegrityCheck i:pppPiiPP sqlite3_value_int64 l:p
        sqlite3_backup_init p:pzpz sqlite3_backup_step i:pi sqlite3_backup_finish i:p
        sqlite3_backup_remaining i:p sqlite3_backup_pagecount i:p'''

    def __init__(self, lib, files):
        super().__init__(lib, files)
        L = self.L
        kinds = {'i': I, 'u': U, 'l': L64, 'p': P, 'z': C.c_char_p, '-': None,
                 'P': None}
        words = self.SIGS.split()
        at = 0
        while at < len(words):
            name, sig = words[at], words[at + 1]
            at += 2
            f = getattr(L, name)
            if sig == '-':
                f.restype, f.argtypes = None, []
                continue
            res, args = sig.split(':')
            f.restype = kinds[res]
            # 'P' is a pointer to a result: ctypes checks nothing there
            f.argtypes = [P if a == 'P' else kinds[a] for a in args]
        L.sqlite3RegisterBuiltinFunctions()
        self.slots, self.cur, self.bk, self.walk_max = {}, {}, None, 100000
        self.rows = None                                # when a list, walks put rows into it

    # ------------------------------------------------------------ slots and cursors
    def open(self, b, w):
        L = self.L
        name = w[0]
        psize, reserve, av, flags, cache, mode = map(int, w[1:7])
        z, vfsflags = None, 0x106
        if name != '-':
            z = C.create_string_buffer(name.encode(), len(name) + 8)
        else:
            vfsflags = 0x21E
        db, bt = P(), P()
        rc = L.sqlite3_open(b':memory:', C.byref(db))
        if not rc:
            rc = L.sqlite3BtreeOpen(C.addressof(self.vfs), z, db, C.byref(bt), flags, vfsflags)
        if rc:
            L.sqlite3_close(db)
            return '%d' % rc
        adb = C.c_void_p.from_address(db.value + 32).value          # sqlite3.aDb
        slot = dict(db=db, bt=bt, pbt=C.c_void_p.from_address(adb + 8), name=z)
        slot['mem'] = slot['pbt'].value
        slot['pbt'].value = bt.value
        self.slots[b] = slot
        L.sqlite3BtreeSetCacheSize(bt, cache)
        rc = L.sqlite3BtreeSetPageSize(bt, psize, reserve, 0)
        L.sqlite3BtreeSetAutoVacuum(bt, av)
        mode = L.sqlite3PagerSetJournalMode(L.sqlite3BtreePager(bt), mode)
        return '%d %d %d %d %d' % (rc, L.sqlite3BtreeGetPageSize(bt),
                                   L.sqlite3BtreeGetAutoVacuum(bt), mode, L.sqlite3BtreeIsReadonly(bt))

    def cclose(self, i):
        u = self.cur.pop(i, None)
        if not u:
            return
        self.L.sqlite3BtreeCloseCursor(u['c'])
        if u['rec']:
            self.L.sqlite3DbFree(self.slots[u['slot']]['db'], u['rec'])
        if u['ki']:
            self.L.sqlite3KeyInfoUnref(u['ki'])

    def close(self, b):
        s = self.slots.get(b)
        if not s:
            return '-'
        for i in sorted(self.cur):
            if self.cur[i]['slot'] == b:
                self.cclose(i)
        s['pbt'].value = s['mem']
        rc = self.L.sqlite3BtreeClose(s['bt'])
        rc2 = self.L.sqlite3_close(s['db'])
        del self.slots[b]
        return '%d %d' % (rc, rc2)

    def copen(self, i, w):
        L = self.L
        b, root, wr, kind, desc = map(int, w)
        self.cclose(i)
        s = self.slots.get(b)
        if not s or not L.sqlite3BtreeTxnState(s['bt']) or \
                (wr and L.sqlite3BtreeTxnState(s['bt']) != 2):
            return 'notxn'
        mem = C.create_string_buffer(L.sqlite3BtreeCursorSize())
        u = dict(slot=b, kind=kind, stale=True, mem=mem, c=C.addressof(mem), ki=None, rec=None,
                 key=None)
        L.sqlite3BtreeCursorZero(u['c'])
        if kind != INT:
            u['ki'] = L.sqlite3KeyInfoAlloc(s['db'], 2, 0) if kind == IDX else \
                L.sqlite3KeyInfoAlloc(s['db'], 1, 1)
            flags = C.c_void_p.from_address(u['ki'] + 24).value     # KeyInfo.aSortFlags
            C.c_ubyte.from_address(flags).value = desc
            u['rec'] = L.sqlite3VdbeAllocUnpackedRecord(u['ki'])
        rc = L.sqlite3BtreeCursor(s['bt'], root, WRCSR if wr else 0, u['ki'], u['c'])
        self.cur[i] = u
        if rc:
            self.cclose(i)
        return '%d' % rc

    def unpack(self, u, key, nf):
        """The unpacked key; its values point into the buffer, which must stay."""
        rec, ki = u['rec'], u['ki']
        u['key'] = C.create_string_buffer(key, len(key) + 16)
        C.c_uint16.from_address(rec + 28).value = C.c_uint16.from_address(ki + 8).value + 1
        C.c_byte.from_address(rec + 30).value = 0                   # default_rc
        C.c_ubyte.from_address(rec + 34).value = 0                  # eqSeen: not set by anyone
        self.L.sqlite3VdbeRecordUnpack(len(key), u['key'], rec)
        if nf:
            C.c_uint16.from_address(rec + 28).value = nf

    def nkey(self, u):
        return C.c_uint16.from_address(u['ki'] + 6).value           # KeyInfo.nKeyField

    # ------------------------------------------------------------ reading
    def restore(self, u):
        rc, diff = 0, I(0)
        if self.L.sqlite3BtreeCursorHasMoved(u['c']):
            rc = self.L.sqlite3BtreeCursorRestore(u['c'], C.byref(diff))
        return (not rc and self.L.sqlite3BtreeCursorIsValidNN(u['c']) != 0), rc

    def payload(self, u, off, amt):
        buf = C.create_string_buffer(amt + 1)
        rc = self.L.sqlite3BtreePayload(u['c'], off, amt, buf)
        return rc, buf.raw[:amt]

    def ckey(self, u):
        L = self.L
        if u['stale']:
            return 'stale'
        ok, rc = self.restore(u)
        if not ok:
            return 'eof %d' % rc
        key = L.sqlite3BtreeIntegerKey(u['c']) if u['kind'] == INT else 0
        size = L.sqlite3BtreePayloadSize(u['c'])
        if size > 0x40000:
            return 'big %d' % size
        local = U(0)
        p = L.sqlite3BtreePayloadFetch(u['c'], C.byref(local))
        h3 = S.fnv(C.string_at(p, local.value)) if local.value <= 0x40000 and p else 0
        off, h1, h2 = size // 3, 0, 0
        amt = min(size - off, 700)
        r2 = 0
        if amt > 0:
            r2, data = self.payload(u, off, amt)
            if not r2:
                h2 = S.fnv(data)
        r3, data = self.payload(u, 0, size)
        if not r3:
            h1 = S.fnv(data)
        got = max(size - 5, 0)
        rc, data = self.payload(u, got, size - got)
        if not rc:
            h2 = ((h2 ^ S.fnv(data)) * 0x100000001B3) & (1 << 64) - 1
        return 'k %d %d %X %d %X %d %X' % (key, size, h1, local.value, h3, r2 | r3, h2)

    def walk(self, u, back):
        L = self.L
        res = I(0)
        rc = (L.sqlite3BtreeLast if back else L.sqlite3BtreeFirst)(u['c'], C.byref(res))
        u['stale'] = False
        if not rc and res.value:
            rc = DONE
        n, h = 0, 0

        def add(h, x):
            return ((h ^ (x & (1 << 64) - 1)) * 0x100000001B3) & (1 << 64) - 1
        while not rc and n < self.walk_max:
            key = None
            if u['kind'] == INT:
                key = L.sqlite3BtreeIntegerKey(u['c'])
                h = add(h, key)
            size = L.sqlite3BtreePayloadSize(u['c'])
            h = add(h, size)
            if size <= 0x40000:
                rc, data = self.payload(u, 0, size)
                if not rc:
                    h = add(h, S.fnv(data))
                    if self.rows is not None:
                        self.rows.append((key, data))
            n += 1
            if not rc:
                rc = (L.sqlite3BtreePrevious if back else L.sqlite3BtreeNext)(u['c'], 0)
        return 'walk %d %d %X' % (rc, n, h)

    # ------------------------------------------------------------ changes
    def writable(self, u):
        return self.L.sqlite3BtreeTxnState(self.slots[u['slot']]['bt']) == 2

    def insert(self, u, rowid, data, nzero, flags, mode):
        L = self.L
        x = Payload()
        C.memset(C.byref(x), 0, C.sizeof(x))
        buf = C.create_string_buffer(data, len(data) + 1)
        if u['kind'] == INT:
            x.nKey, x.pData, x.nData, x.nZero = rowid, C.cast(buf, P), len(data), nzero
        else:
            x.pKey, x.nKey = C.cast(buf, P), len(data)
            self.unpack(u, data, self.nkey(u))
            x.aMem, x.nMem = C.c_void_p.from_address(u['rec'] + 8).value, self.nkey(u)
        res, hint, rc = I(0), 0, 0
        if mode == 1:
            if u['kind'] == INT:
                rc = L.sqlite3BtreeTableMoveto(u['c'], rowid, 0, C.byref(res))
            else:
                rc = L.sqlite3BtreeIndexMoveto(u['c'], u['rec'], C.byref(res))
            hint = res.value
        elif mode == 2:
            rc = L.sqlite3BtreeLast(u['c'], C.byref(res))
            if not rc and not res.value:
                if u['kind'] == INT:
                    if L.sqlite3BtreeIntegerKey(u['c']) < rowid:
                        hint = -1
                else:
                    size = L.sqlite3BtreePayloadSize(u['c'])
                    if size <= 0x40000:
                        rc, last = self.payload(u, 0, size)
                        if not rc:
                            last = C.create_string_buffer(last, size + 16)
                            if L.sqlite3VdbeRecordCompare(size, last, u['rec']) < 0:
                                hint = -1
                        C.c_ubyte.from_address(u['rec'] + 31).value = 0     # errCode
                if hint:
                    flags |= APPEND
        # The function's contract for BTREE_SAVEPOSITION: no seek result for a table; for the
        # other trees the cursor must already be on the entry.
        if flags & SAVEPOSITION:
            if u['kind'] == INT:
                hint = 0
            elif mode != 1 or hint:
                flags &= ~SAVEPOSITION
        m = flags & SAVEPOSITION
        if not rc:
            rc = L.sqlite3BtreeInsert(u['c'], C.byref(x), flags, hint)
        u['stale'] = not m or rc != 0
        return rc

    def delete(self, u, flags):
        if u['stale']:
            return -1
        ok, rc = self.restore(u)
        if not ok:
            return -1
        rc = self.L.sqlite3BtreeDelete(u['c'], flags)
        u['stale'] = not flags & SAVEPOSITION or rc != 0
        return rc

    def seek_wr(self, u, key):
        res = I(0)
        self.unpack(u, key, self.nkey(u))
        rc = self.L.sqlite3BtreeIndexMoveto(u['c'], u['rec'], C.byref(res))
        return rc, res.value

    def big(self, cmd, w):
        L = self.L
        t, x = self.cur.get(int(w[0])), self.cur.get(int(w[1]))
        start, count, step = map(int, w[2:5])
        if not t or not x or not self.writable(t):
            return 'notxn'
        rc, done = 0, 0
        for i in range(count):
            if rc:
                break
            n = start + i * step
            b = big_b(n)
            res = I(0)
            if cmd == 'BIG':
                rc = self.insert(t, n, big_row(n, 0), 0, 0, i & 1)
                if not rc:
                    rc = self.insert(x, 0, record([b, n]), 0, 0, 0)
                done += 1
                continue
            rc = L.sqlite3BtreeTableMoveto(t['c'], n, 0, C.byref(res))
            t['stale'] = False
            if rc or res.value:
                continue
            if cmd == 'BIGDEL':
                rc = self.delete(t, 0)
                r = 1
                if not rc:
                    rc, r = self.seek_wr(x, record([b, n]))
                x['stale'] = False
                if not rc and not r:
                    rc = self.delete(x, 0)
                    done += 1
            else:
                rc = self.insert(t, n, big_row(n, 1), 0, 0, 1)
                done += 1
        return '%d %d' % (rc, done)

    def check(self, b, w):
        L = self.L
        s = self.slots[b]
        mx, n = int(w[0]), int(w[1])
        roots = (U * (n + 1))(*[int(x) for x in w[2:2 + n]])
        cnt = C.create_string_buffer(56 * (n + 1))
        msg, nerr = P(), I(0)
        rc = L.sqlite3BtreeIntegrityCheck(s['db'], s['bt'], roots, cnt, n, mx, C.byref(nerr),
                                          C.byref(msg))
        out = '%d %d' % (rc, nerr.value)
        for i in range(n):
            out += ' %d' % L.sqlite3_value_int64(C.addressof(cnt) + 56 * i)
        if msg.value:
            text = C.string_at(msg)
            out += ' %X %s' % (S.fnv(text), ''.join(
                '|' if c in '\n$' else c for c in text[:60].decode('latin-1')))
            L.sqlite3_free(msg)
        return out

    # ------------------------------------------------------------ one line
    CURSOR = ('CUR', 'CC', 'FIRST', 'LAST', 'NEXT', 'PREV', 'EMPTY', 'KEY', 'WALK', 'SEEK',
              'ISEEK', 'HSEEK', 'INS', 'IINS', 'RAW', 'DEL', 'COUNT', 'CLRC')

    def ccmd(self, cmd, w):
        L = self.L
        i = int(w[1])
        if cmd == 'CUR':
            return self.copen(i, w[2:])
        u = self.cur.get(i)
        if not u:
            return 'nocur'
        res = I(0)
        a = w[2:]
        if cmd == 'CC':
            self.cclose(i)
            return 'ok'
        if cmd in ('FIRST', 'LAST'):
            rc = (L.sqlite3BtreeFirst if cmd == 'FIRST' else L.sqlite3BtreeLast)(u['c'], C.byref(res))
            u['stale'] = rc != 0
            return '%d %d' % (rc, res.value)
        if cmd in ('NEXT', 'PREV'):
            if u['stale']:
                return 'stale'
            rc = (L.sqlite3BtreeNext if cmd == 'NEXT' else L.sqlite3BtreePrevious)(u['c'], 0)
            u['stale'] = rc not in (0, DONE)
            return '%d %d' % (rc, L.sqlite3BtreeEof(u['c']))
        if cmd == 'EMPTY':
            if L.sqlite3BtreeCursorIsValidNN(u['c']):   # the original never asks then
                return 'valid'
            rc = L.sqlite3BtreeIsEmpty(u['c'], C.byref(res))
            u['stale'] = True
            return '%d %d' % (rc, res.value)
        if cmd == 'KEY':
            return self.ckey(u)
        if cmd == 'WALK':
            return self.walk(u, int(a[0]))
        if cmd == 'SEEK':
            rc = L.sqlite3BtreeTableMoveto(u['c'], int(a[0]), int(a[1]), C.byref(res))
            u['stale'] = rc != 0
            return '%d %d' % (rc, (res.value > 0) - (res.value < 0))
        if cmd == 'ISEEK':
            ident, kseed, klen, nf = map(int, a)
            self.unpack(u, wr_record(u['kind'], ident, kseed, klen, fields=1), nf)
            rc = L.sqlite3BtreeIndexMoveto(u['c'], u['rec'], C.byref(res))
            u['stale'] = rc != 0
            eq = C.c_ubyte.from_address(u['rec'] + 34)                      # eqSeen
            return '%d %d %d' % (rc, (res.value > 0) - (res.value < 0), eq.value)
        if cmd == 'HSEEK':
            self.unpack(u, bytes.fromhex(a[1]), int(a[0]))
            rc = L.sqlite3BtreeIndexMoveto(u['c'], u['rec'], C.byref(res))
            u['stale'] = rc != 0
            return '%d %d' % (rc, (res.value > 0) - (res.value < 0))
        if cmd in ('INS', 'IINS', 'RAW', 'DEL', 'CLRC') and not self.writable(u):
            return 'notxn'
        if cmd == 'INS':
            rowid, vseed, vlen, nzero, flags, mode = map(int, a)
            return '%d' % self.insert(u, rowid, int_row(vseed, vlen, nzero), nzero, flags, mode)
        if cmd == 'IINS':
            ident, kseed, klen, vseed, vlen, flags, mode = map(int, a)
            return '%d' % self.insert(u, 0, wr_record(u['kind'], ident, kseed, klen, vseed, vlen),
                                      0, flags, mode)
        if cmd == 'RAW':
            return '%d' % self.insert(u, int(a[0]), bytes.fromhex(a[1]), 0, 0, 1)
        if cmd == 'DEL':
            return '%d' % self.delete(u, int(a[0]))
        if cmd == 'COUNT':
            n = L64(0)
            rc = L.sqlite3BtreeCount(self.slots[u['slot']]['db'], u['c'], C.byref(n))
            u['stale'] = True
            return '%d %d' % (rc, n.value)
        if cmd == 'CLRC':
            rc = L.sqlite3BtreeClearTableOfCursor(u['c'])
            u['stale'] = True
            return '%d' % rc
        return '?? ' + cmd

    def copy_rows(self, w):
        L = self.L
        d, s = self.cur.get(int(w[1])), self.cur.get(int(w[2]))
        if not d or not s or not self.writable(d):
            return 'notxn'
        res = I(0)
        rc = L.sqlite3BtreeFirst(s['c'], C.byref(res))
        s['stale'] = rc != 0
        if not rc and res.value:
            rc = DONE
        n, key = 0, 0
        while not rc:
            if s['kind'] == INT:
                key = L.sqlite3BtreeIntegerKey(s['c'])
            rc = L.sqlite3BtreeLast(d['c'], C.byref(res))
            if not rc:
                rc = L.sqlite3BtreeTransferRow(d['c'], s['c'], key)
            if not rc:
                x = Payload()
                C.memset(C.byref(x), 0, C.sizeof(x))
                x.nKey = key
                rc = L.sqlite3BtreeInsert(d['c'], C.byref(x), PREFORMAT | APPEND, -1)
            if not rc:
                n += 1
                rc = L.sqlite3BtreeNext(s['c'], 0)
        d['stale'] = True
        return '%d %d' % (rc, n)

    def bcmd(self, cmd, w):
        L = self.L
        b = int(w[1])
        s = self.slots.get(b)
        if not s:
            return 'closed'
        bt, a = s['bt'], w[2:]
        state = L.sqlite3BtreeTxnState(bt)
        if cmd == 'B':
            v = I(0)
            rc = L.sqlite3BtreeBeginTrans(bt, int(a[0]), C.byref(v))
            return '%d %d %d' % (rc, L.sqlite3BtreeTxnState(bt), v.value)
        if cmd == 'C':
            rc = L.sqlite3BtreeCommitPhaseOne(bt, None)
            rc2 = L.sqlite3BtreeCommitPhaseTwo(bt, 0) if not rc else -1
            return '%d %d' % (rc, rc2)
        if cmd == 'R':
            rc = L.sqlite3BtreeRollback(bt, int(a[0]), int(a[1]))
            return '%d %d' % (rc, L.sqlite3BtreeTxnState(bt))
        if cmd == 'STMT':
            return '%d' % L.sqlite3BtreeBeginStmt(bt, int(a[0])) if state == 2 else 'notxn'
        if cmd == 'SP':
            return '%d' % L.sqlite3BtreeSavepoint(bt, int(a[0]), int(a[1]))
        if cmd == 'INFO':
            return '%d %d %d %d %d %d' % (
                L.sqlite3BtreeGetPageSize(bt), L.sqlite3BtreeLastPage(bt),
                L.sqlite3BtreeGetAutoVacuum(bt), L.sqlite3BtreeGetReserveNoMutex(bt),
                L.sqlite3BtreeTxnState(bt), 0)
        if cmd == 'GM':
            if not state:
                return 'notxn'
            v = U(0)
            L.sqlite3BtreeGetMeta(bt, int(a[0]), C.byref(v))
            return '%d' % v.value
        if cmd == 'CHK':
            return self.check(b, a) if state else 'notxn'
        if cmd == 'BK':
            self.bk = L.sqlite3_backup_init(s['db'], b'main', self.slots[int(a[0])]['db'], b'main')
            return 'ok' if self.bk else '%d' % L.sqlite3_errcode(s['db'])
        if state != 2:
            return 'notxn'
        if cmd == 'MK':
            pg = U(0)
            rc = L.sqlite3BtreeCreateTable(bt, C.byref(pg), int(a[0]))
            return '%d %d' % (rc, pg.value)
        if cmd == 'DROP':
            for i in sorted(self.cur):
                if self.cur[i]['slot'] == b:
                    self.cclose(i)
            moved = I(0)
            rc = L.sqlite3BtreeDropTable(bt, int(a[0]), C.byref(moved))
            return '%d %d' % (rc, moved.value)
        if cmd == 'CLR':
            n = L64(0)
            rc = L.sqlite3BtreeClearTable(bt, int(a[0]), C.byref(n))
            return '%d %d' % (rc, n.value)
        if cmd == 'SM':
            return '%d' % L.sqlite3BtreeUpdateMeta(bt, int(a[0]), int(a[1]))
        if cmd == 'VAC':
            return '%d' % L.sqlite3BtreeIncrVacuum(bt)
        if cmd == 'CPF':
            return '%d' % L.sqlite3BtreeCopyFile(bt, self.slots[int(a[0])]['bt'])
        return '?? ' + cmd

    def line(self, w):
        L, cmd = self.L, w[0]
        if cmd == 'O':
            r = self.open(int(w[1]), w[2:])
        elif cmd == 'X':
            r = self.close(int(w[1]))
        elif cmd == 'H':
            d = self.files.get(w[1])
            r = 'none' if d is None else pager.hexhash(d)
        elif cmd == 'ECHO':
            r = 'ok'
        elif cmd == 'WALKMAX':
            self.walk_max = int(w[1])
            r = 'ok'
        elif cmd == 'TRACE':
            self.trace = bool(int(w[1]))
            r = 'ok'
        elif cmd in ('SAY', 'TIME', 'MEM'):
            return
        elif cmd == 'MEMBASE':
            r = 'ok'
        elif cmd in self.CURSOR:
            r = self.ccmd(cmd, w)
        elif cmd == 'XFER':
            r = self.copy_rows(w)
        elif cmd in ('BIG', 'BIGDEL', 'BIGUPD'):
            r = self.big(cmd, w[1:])
        elif cmd == 'BKS':
            if not self.bk:
                r = 'nobackup'
            else:
                rc = L.sqlite3_backup_step(self.bk, int(w[1]))
                r = '%d %d %d' % (rc, L.sqlite3_backup_remaining(self.bk),
                                  L.sqlite3_backup_pagecount(self.bk))
        elif cmd == 'BKF':
            r = '%d' % L.sqlite3_backup_finish(self.bk)
            self.bk = None
        else:
            r = self.bcmd(cmd, w)
        self.out.append(r)


# ---------------------------------------------------------------- the script maker

class Script:
    """Each call runs on the yardstick at once, so the next can be chosen from the answer."""

    def __init__(self, yard):
        self.y, self.lines = yard, []

    def __call__(self, *w):
        line = ' '.join(str(x) for x in w)
        self.lines.append(line)
        before = len(self.y.out)
        self.y.line(line.split())
        return self.y.out[-1] if len(self.y.out) > before else ''

    def rc(self, *w):
        return self(*w).split()[0]


class Table:
    def __init__(self, n, kind, desc, root):
        self.n, self.kind, self.desc, self.root = n, kind, desc, root
        self.keys = {}                          # rowid or key number: (length, ...) of the value

    def copy(self):
        t = Table(self.n, self.kind, self.desc, self.root)
        t.keys = dict(self.keys)
        return t


def copy_tables(tables):
    return {n: t.copy() for n, t in tables.items()}


class Random:
    """One sequence of random calls on up to two files and one temporary tree."""
    CURSORS = 8                                 # 8 and 9 are for this class itself

    def __init__(self, sc, R, name, psize, reserve, av, mode, cache, temp=None):
        self.sc, self.R = sc, R
        self.psize, self.reserve, self.av, self.mode, self.cache = psize, reserve, av, mode, cache
        self.path = DIR + name + '.db'
        self.temp = temp                        # None: a file; else BtreeOpen's flags, no name
        self.files = [self.path]
        self.tables, self.saved, self.stack = {}, {}, []
        self.txn, self.next_n, self.cur = 0, 1, {}
        self.other = 0                          # backups made
        self.pages = 0                          # the largest the database was
        self.tally = {}

    def say(self, what):
        self.tally[what] = self.tally.get(what, 0) + 1

    def open(self):
        path = self.path if self.temp is None else '-'
        return self.sc('O', 0, path, self.psize, self.reserve, self.av, self.temp or 0, self.cache,
                       self.mode)

    def length(self, big=True):
        R, ps = self.R, self.psize
        k = R.randrange(40)
        if k < 4:
            return R.randrange(6)
        if k < 7:
            u = ps - self.reserve
            return max(0, R.choice((u - 35, (u - 12) * 64 // 255 - 23, (u - 12) * 32 // 255 - 23,
                                    u - 4, 2 * u - 8)) + R.randrange(-6, 7)) % 100001
        if k == 7 and big:
            return R.choice((100000, 99999, R.randrange(100001)))
        if k < 11 and big:
            return R.randrange(1, min(5 * ps, 20000))
        return R.randrange(1, 120)

    def klen(self, ident):
        h = ident * 2654435761 >> 8 & 0xFFFF
        if h % 61 == 0:
            return h * 7 % 100000
        if h % 7 == 0:
            return h % 1500
        return h % 20

    def rowid(self, t):
        R = self.R
        k = R.randrange(20)
        if t.keys and k < 7:
            return R.choice(list(t.keys))
        if k == 7:
            return R.choice((-(1 << 63), (1 << 63) - 1, -1, 0, 1, 1 << 32, -(1 << 40)))
        if t.keys and k == 8:
            return max(-(1 << 63), min((1 << 63) - 1, R.choice(list(t.keys)) + R.choice((-1, 1))))
        return R.randrange(1, 3000)

    def ident(self, t):
        if t.keys and self.R.randrange(3) == 0:
            return self.R.choice(list(t.keys))
        return self.R.randrange(0, 4000)

    def close_cursors(self):
        for i in list(self.cur):
            self.sc('CC', i)
        self.cur = {}

    def cursor(self, write=None, table=None):
        """A cursor of the wanted sort; opens one if there is none."""
        R = self.R
        if not self.tables:
            return None
        if write is None:
            write = self.txn == 2 and R.random() < 0.7
        have = [i for i, (n, w) in self.cur.items()
                if (w or not write) and n in self.tables and (table is None or n == table)]
        if have and R.random() < 0.85:
            return R.choice(have)
        i = R.randrange(self.CURSORS)
        n = table if table is not None else R.choice(list(self.tables))
        t = self.tables[n]
        if self.sc('CUR', i, 0, t.root, int(write), t.kind, t.desc) != '0':
            self.cur.pop(i, None)
            return None
        self.cur[i] = (n, write)
        return i

    # ------------------------------------------------------------ the schema
    def schema(self, n, t=None):
        """Write (t) or take out the row of table n in sqlite_schema."""
        sc = self.sc
        sc('CUR', 9, 0, 1, 1, INT, 0)
        if t:
            sc('RAW', 9, n, schema_record(n, t.kind, t.root, t.desc).hex().upper())
        else:
            sc('SEEK', 9, n, 0)
            sc('DEL', 9, 0)
        sc('CC', 9)

    def create(self, kind=None):
        R, sc = self.R, self.sc
        if kind is None:
            kind = R.choice((INT, INT, INT, BLOB, TEXT, NUM))
        r = sc('MK', 0, 1 if kind == INT else 2).split()
        if r[0] != '0':
            return None
        t = Table(self.next_n, kind, int(kind != INT and R.random() < 0.3), int(r[1]))
        self.next_n += 1
        self.tables[t.n] = t
        self.schema(t.n, t)
        self.say('create')
        return t

    def drop(self, n):
        t = self.tables[n]
        for i in list(self.cur):
            self.sc('CC', i)
        self.cur = {}
        r = self.sc('DROP', 0, t.root).split()
        if r[0] != '0':
            return
        del self.tables[n]
        self.schema(n)
        moved = int(r[1])
        if moved:
            for u in self.tables.values():
                if u.root == moved:
                    u.root = t.root
                    self.schema(u.n, u)
                    self.say('root moved')
        self.say('drop')

    # ------------------------------------------------------------ transactions
    def begin(self, wr):
        r = self.sc('B', 0, wr).split()
        if r[0] == '0':
            was, self.txn = self.txn, int(r[1])
            if self.txn == 2 and was != 2:
                self.saved = copy_tables(self.tables)
                self.stack = []
        return r[0]

    def hashes(self):
        if self.temp is None:
            self.sc('H', self.path)
            self.sc('H', self.path + '-journal')

    def commit(self):
        self.close_cursors()
        self.pages = max(self.pages, self.sc.y.L.sqlite3BtreeLastPage(self.sc.y.slots[0]['bt']))
        self.sc('C', 0)
        self.txn, self.stack = 0, []
        self.hashes()
        self.say('commit')

    def same_trees(self, other):
        return {n: (t.root, t.kind, t.desc) for n, t in self.tables.items()} == \
            {n: (t.root, t.kind, t.desc) for n, t in other.items()}

    def rollback(self):
        R, sc = self.R, self.sc
        trip = R.choice((0, ABORT_ROLLBACK))
        only = R.randrange(2) if trip else 0
        # the function's contract: when the transaction ends here, no cursor may be left that is
        # not tripped
        if not trip or only or R.random() < 0.3:
            self.close_cursors()
        sc('R', 0, trip, only)
        if trip and not only:
            for i in list(self.cur):
                sc('KEY', i)                    # a tripped cursor answers with the error
        self.close_cursors()
        self.tables, self.txn, self.stack = copy_tables(self.saved), 0, []
        self.hashes()
        self.say('rollback')

    def savepoint(self):
        R, sc = self.R, self.sc
        if not self.stack or (R.random() < 0.5 and len(self.stack) < 4):
            if sc('STMT', 0, len(self.stack) + 1) == '0':
                self.stack.append(copy_tables(self.tables))
            self.say('savepoint')
            return
        i = R.randrange(len(self.stack))
        op = R.choice((1, 2, 2))
        if op == 2 and not self.same_trees(self.stack[i]):
            self.close_cursors()
        if sc('SP', 0, op, i) != '0':
            return
        if op == 2:
            self.tables = copy_tables(self.stack[i])
            del self.stack[i + 1:]
            for c in list(self.cur):            # restored cursors look for their keys again
                if R.random() < 0.5:
                    sc('KEY', c)
            self.say('rollback to savepoint')
        else:
            del self.stack[i:]
            self.say('release')

    # ------------------------------------------------------------ one action
    def insert(self, i):
        R, sc = self.R, self.sc
        n, w = self.cur[i]
        t = self.tables[n]
        flags = SAVEPOSITION if R.random() < 0.3 else 0
        mode = R.choice((0, 0, 1, 1, 2))
        if t.kind == INT:
            key = self.rowid(t)
            if mode == 2 and t.keys and R.random() < 0.8:
                key = min((1 << 63) - 1, max(t.keys) + R.randrange(1, 5))
            old = t.keys.get(key)
            vlen, nzero = self.length(), 0
            if old and R.random() < 0.4:
                vlen, nzero = old               # overwrite with the same size
                self.say('same size')
                if R.random() < 0.5:            # or a few bytes less: free blocks and fragments
                    vlen = max(0, vlen - R.randrange(1, 9))
            elif R.random() < 0.08:
                nzero = self.length()
                if vlen + nzero > 100000:
                    vlen = 0
            r = sc('INS', i, key, R.randrange(1000), vlen, nzero, flags, mode)
        else:
            key = self.ident(t)
            old = t.keys.get(key)
            vlen, nzero = self.length(), 0
            if old and R.random() < 0.4:
                vlen = old[0]
                self.say('same size')
                if R.random() < 0.5:
                    vlen = max(0, vlen - R.randrange(1, 9))
            r = sc('IINS', i, key, key, self.klen(key), R.randrange(1000), vlen, flags, mode)
        if r == '0':
            t.keys[key] = (vlen, nzero)
            self.say('insert')
            if flags:
                sc('KEY', i)

    def seek(self, i, key=None):
        R, sc = self.R, self.sc
        t = self.tables[self.cur[i][0]]
        if t.kind == INT:
            key = self.rowid(t) if key is None else key
            return key, sc('SEEK', i, key, int(R.random() < 0.3))
        key = self.ident(t) if key is None else key
        return key, sc('ISEEK', i, key, key, self.klen(key), 0 if R.random() < 0.2 else 1)

    def delete(self, i):
        R, sc = self.R, self.sc
        t = self.tables[self.cur[i][0]]
        key = None
        if t.keys and R.random() < 0.8:
            key, r = self.seek(i, R.choice(list(t.keys)))
            if r.split()[:2] != ['0', '0']:
                key = None
        flags = SAVEPOSITION if R.random() < 0.4 else 0
        r = sc('DEL', i, flags)
        if r == '0':
            self.say('delete')
            if key is not None:
                t.keys.pop(key, None)
            if flags:
                sc(R.choice(('NEXT', 'PREV', 'KEY')), i)
                sc('KEY', i)

    def read_some(self, i):
        R, sc = self.R, self.sc
        k = R.randrange(10)
        if k < 3:
            self.seek(i)
            sc('KEY', i)
        elif k < 5:
            sc(R.choice(('FIRST', 'LAST')), i)
            sc('KEY', i)
        elif k < 8:
            step = R.choice(('NEXT', 'PREV'))
            for _ in range(R.randrange(1, 8)):
                sc(step, i)
                sc('KEY', i)
        elif k == 8:
            sc(R.choice(('COUNT', 'EMPTY', 'KEY')), i)
        else:
            sc('WALK', i, R.randrange(2))

    def check(self):
        roots = [1] + [t.root for t in self.tables.values()]
        if roots:
            r = self.sc('CHK', 0, 100, len(roots), *roots)
            if r.split()[:2] != ['0', '0']:
                self.say('check found errors')
            self.say('integrity check')

    def backup(self):
        """Copy the database to another file, with writes to the source between the steps."""
        R, sc = self.R, self.sc
        self.close_cursors()
        if self.txn == 2:
            self.commit()
        self.other += 1
        path = self.path[:-3] + 'b%d.db' % self.other
        psize = R.choice((512, 1024, 4096, 65536))
        sc('O', 1, path, psize, 0, R.randrange(3), 0, 100, 0)
        if R.random() < 0.5:                    # something in the way: its page size is fixed
            sc('B', 1, 1)
            r = sc('MK', 1, 1).split()
            sc('C', 1)
        if sc('BK', 1, 0) != 'ok':
            sc('X', 1)
            return
        for step in range(200):
            pages = R.choice((1, 2, 5, 17, 100))
            r = sc('BKS', pages if step else 1).split()
            if r[0] not in ('0', '5'):
                break
            # a page that is already in the copy changes (page 1: user_version), whatever the
            # seed does below: the backup has to copy it again
            if not step and r[0] == '0' and self.temp is None and self.begin(1) == '0':
                sc('SM', 0, 6, 1000 + self.other)
                self.commit()
            if step < 6 and self.temp is None and R.random() < 0.6 and self.tables:
                if self.begin(1) == '0':
                    for _ in range(R.randrange(1, 6)):
                        i = self.cursor(write=True)
                        if i is not None:
                            self.insert(i)
                    if R.random() < 0.3:
                        sc('BKS', 3)            # busy: the source has a writer
                    self.commit()
        sc('BKF')
        sc('B', 1, 0)
        roots = [1] + [t.root for t in self.tables.values()]
        sc('CHK', 1, 100, len(roots), *roots)
        for t in self.tables.values():
            sc('CUR', 8, 1, t.root, 0, t.kind, t.desc)
            sc('WALK', 8, 0)
            sc('CC', 8)
        sc('C', 1)
        sc('X', 1)
        sc('H', path)
        self.files.append(path)
        self.say('backup %s' % ('other page size' if psize != self.psize else 'same page size'))

    def copy_table(self):
        if not self.tables:
            return
        src = self.R.choice(list(self.tables.values()))
        dst = self.create(src.kind)
        if not dst:
            return
        dst.desc = src.desc
        self.schema(dst.n, dst)
        self.sc('CUR', 9, 0, dst.root, 1, dst.kind, dst.desc)
        self.sc('CUR', 8, 0, src.root, 0, src.kind, src.desc)
        r = self.sc('XFER', 9, 8).split()
        self.sc('CC', 9)
        self.sc('CC', 8)
        if r[0] in ('0', '101'):
            dst.keys = dict(src.keys)
            self.say('transfer rows')

    def step(self):
        R, sc = self.R, self.sc
        k = R.randrange(1000)
        if not self.txn:
            if k < 700:
                self.begin(R.choice((1, 1, 2)))
            elif k < 850:
                self.begin(0)
            elif k < 870 and self.temp is None:
                sc('X', 0)
                self.open()
                self.say('reopen')
            elif k < 880:
                self.backup()
            elif self.tables:
                sc('GM', 0, R.choice((0, 1, 4, 6)))
                self.begin(0)
            return
        if self.txn == 1:
            if k < 100:
                self.begin(1)
            elif k < 180:
                self.commit()
            elif k < 200:
                self.check()
            else:
                i = self.cursor(write=False)
                if i is not None:
                    self.read_some(i)
            return
        if k < 400:
            i = self.cursor(write=True)
            if i is not None:
                # now and then many in a row, so that the trees grow deep and are balanced
                for _ in range(R.randrange(20, 60) if k < 12 else 1):
                    self.insert(i)
        elif k < 540:
            i = self.cursor(write=True)
            if i is not None:
                self.delete(i)
        elif k < 750:
            i = self.cursor()
            if i is not None:
                self.read_some(i)
        elif k < 765 or not self.tables:
            if len(self.tables) < 6:
                self.create()
        elif k < 773:
            self.drop(R.choice(list(self.tables)))
        elif k < 778:
            n = R.choice(list(self.tables))
            if sc('CLR', 0, self.tables[n].root).split()[0] == '0':
                self.tables[n].keys = {}
                self.say('clear table')
        elif k < 781:
            i = self.cursor(write=True)
            if i is not None and sc('CLRC', i) == '0':
                self.tables[self.cur[i][0]].keys = {}
                self.say('clear by cursor')
        elif k < 830:
            self.savepoint()
        elif k < 875:
            self.commit()
        elif k < 892:
            self.rollback()
        elif k < 910:
            self.check()
        elif k < 940:
            if self.av:
                for _ in range(R.randrange(1, 20)):
                    if sc('VAC', 0) != '0':
                        break
                    self.say('incremental vacuum step')
        elif k < 955:
            sc('SM', 0, R.choice((1, 3, 6, 8)), R.randrange(1, 1000))
            sc('GM', 0, R.choice((1, 3, 6, 8, 15)))
        elif k < 965:
            sc('INFO', 0)
        elif k < 967:
            self.copy_table()
        elif k < 969 and self.temp is None:
            self.cur = {}
            sc('X', 0)                          # closing rolls back
            self.tables, self.txn, self.stack = copy_tables(self.saved), 0, []
            self.open()
            self.say('close in a transaction')
        else:
            i = self.cursor()
            if i is not None:
                self.seek(i)
                sc('KEY', i)

    def run(self, steps):
        sc = self.sc
        self.open()
        self.begin(1)
        sc('SM', 0, 2, 4)                       # file format 4: DESC means descending
        sc('SM', 0, 5, 1)                       # text in UTF-8
        for kind in (INT, BLOB):
            self.create(kind)
        self.commit()
        for _ in range(steps):
            self.step()
        # leave a committed state with everything checked and read
        if self.txn == 2:
            self.commit()
        self.close_cursors()
        if self.txn:
            sc('C', 0)
            self.txn = 0
        if self.temp is None:                   # every file is backed up at least once
            self.backup()
        self.begin(0)
        self.check()
        self.roots = [(t.n, t.kind, t.desc, t.root) for t in self.tables.values()]
        for t in self.tables.values():
            sc('CUR', 8, 0, t.root, 0, t.kind, t.desc)
            sc('WALK', 8, 0)
            sc('WALK', 8, 1)
            sc('COUNT', 8)
            sc('CC', 8)
        sc('C', 0)
        sc('X', 0)
        self.hashes()


# ---------------------------------------------------------------- the host's view

def host_rows(data):
    """integrity_check and every table of a database image, by the host's SQLite."""
    path = os.path.join(WORK, 'host.db')
    for p in (path, path + '-journal'):
        if os.path.exists(p):
            os.remove(p)
    open(path, 'wb').write(data)
    db = sqlite3.connect(path)
    db.text_factory = lambda b: b.decode('latin-1')
    try:
        ok = '; '.join(r[0] for r in db.execute('pragma integrity_check(20)'))
        tables = {}
        for name, sql in db.execute("select name,sql from sqlite_master where type='table' "
                                    "order by name").fetchall():
            tables[name] = db.execute('select * from "%s"' % name).fetchall()
        for name, table, sql in db.execute("select name,tbl_name,sql from sqlite_master where "
                                           "type='index'").fetchall():
            col = sql[sql.index('(') + 1:-1]
            tables[name] = db.execute('select "%s",rowid from "%s" order by 1,2'
                                      % (col, table)).fetchall()
        return ok, tables
    except sqlite3.DatabaseError as e:
        return str(e), None
    finally:
        db.close()


def yard_rows(y, data):
    """Every row of every table, by the yardstick's B-tree: {name: [values]}. y has run its
    script: the library can't be set up twice in one process."""
    y.files['C:/x.db'] = bytearray(data)
    y.trace = False
    sc = Script(y)
    sc('O', 0, 'C:/x.db', 4096, 0, 0, 0, 100, 0)
    sc('B', 0, 0)

    def rows(root, kind, desc):
        y.rows = []
        sc('CUR', 0, 0, root, 0, kind, desc)
        sc('WALK', 0, 0)
        sc('CC', 0)
        out, y.rows = y.rows, None
        return out
    result = {}
    for _, rec in rows(1, INT, 0):
        kind_, name, _, root, sql = unrecord(rec)
        if kind_ == 'index':
            result[name] = [unrecord(d) for _, d in rows(root, IDX, 0)]
        elif 'WITHOUT ROWID' not in sql:
            result[name] = [[k if i == 0 else v for i, v in enumerate(unrecord(d))]
                            for k, d in rows(root, INT, 0)]
        else:
            kk = TEXT if ' TEXT ' in sql else NUM if ' INTEGER ' in sql else BLOB
            result[name] = [unrecord(d) for _, d in rows(root, kk, int(' DESC' in sql))]
    sc('C', 0)
    sc('X', 0)
    return result


def host_check(yard, label, data, fail, tally):
    ok, host = host_rows(data)
    if ok != 'ok':
        fail.append('%s: the host says %s' % (label, ok[:100]))
        return
    mine = yard_rows(yard, data)
    for name, rows in host.items():
        got = [list(r) for r in rows]
        want = mine.get(name)
        if want is None:
            fail.append('%s: no table %s' % (label, name))
        elif [r[:len(got[0])] if got else r for r in want] != got:
            fail.append('%s: table %s differs from the host (%d rows, host %d)'
                        % (label, name, len(want), len(got)))
        tally['rows'] = tally.get('rows', 0) + len(got)
    tally['files'] = tally.get('files', 0) + 1


# ---------------------------------------------------------------- files made by the host

class HostFile:
    """A database of the host's SQLite: tables of every kind the driver can open, and indexes."""

    def __init__(self, R, path, psize, av, rows, long_values=True):
        if os.path.exists(path):
            os.remove(path)
        db = sqlite3.connect(path, isolation_level=None)
        db.execute('pragma page_size=%d' % psize)
        db.execute('pragma auto_vacuum=%d' % av)
        db.execute('pragma journal_mode=delete')

        def length():
            k = R.randrange(40)
            if k < 3:
                return R.randrange(3)
            if k < 6:
                return max(0, R.choice((psize - 35, psize, 2 * psize)) + R.randrange(-6, 7)) % 100001
            if k == 6 and long_values:
                return R.choice((100000, R.randrange(100001)))
            return R.randrange(1, 200)

        def klen(ident):
            return Random.klen(None, ident)
        db.execute('begin')
        db.execute('CREATE TABLE plain(a INTEGER PRIMARY KEY,v BLOB)')
        db.execute('CREATE TABLE mixed(a INTEGER PRIMARY KEY,b,c)')
        db.execute('CREATE INDEX mixed_b ON mixed(b)')
        kinds = (('wblob', BLOB, 'BLOB', 0), ('wtext', TEXT, 'TEXT', 1), ('wnum', NUM, 'INTEGER', 0),
                 ('wdesc', BLOB, 'BLOB', 1))
        for name, kind, decl, desc in kinds:
            db.execute('CREATE TABLE %s(k %s PRIMARY KEY%s,v BLOB) WITHOUT ROWID'
                       % (name, decl, ' DESC' if desc else ''))
        self.keys = {name: [] for name in ('plain', 'mixed', 'wblob', 'wtext', 'wnum', 'wdesc')}
        for i in range(rows):
            a = R.choice((i * 7 - 100, i * 1000003, (1 << 62) + i)) if i % 29 == 0 else i + 1
            db.execute('insert or replace into plain values(?,?)', (a, S.pattern(length(), i)))
            self.keys['plain'].append(a)
            b = R.choice((None, i, -i, i * 1.25, 'word%d' % R.randrange(rows), S.pattern(8, i),
                          R.randrange(50), 'x' * R.randrange(300)))
            db.execute('insert into mixed values(?,?,?)', (i + 1, b, S.pattern(length() // 4, i + 1)))
            self.keys['mixed'].append(i + 1)
        for name, kind, decl, desc in kinds:
            for i in range(rows // 2):
                ident = R.randrange(4000)
                n = klen(ident)
                if kind == TEXT:
                    n %= 3000
                db.execute('insert or replace into %s values(?,?)' % name,
                           (key_value(kind, ident, ident, n), S.pattern(length() // 2, i)))
                self.keys[name].append((ident, n))
        db.execute('commit')
        # holes: a freelist, and in incremental mode pages that wait to be given back
        db.execute('begin')
        for a in self.keys['plain'][::5]:
            db.execute('delete from plain where a=?', (a,))
        for i in range(2, rows, 11):
            db.execute('delete from mixed where a=?', (i,))
        db.execute('commit')
        if av == 2:
            db.execute('pragma incremental_vacuum(3)').fetchall()
        self.schema = {n: (t, r, sql) for t, n, r, sql in db.execute(
            'select type,name,rootpage,sql from sqlite_master')}
        self.index = db.execute('select b,a from mixed order by 1,2').fetchall()
        db.close()
        self.data = open(path, 'rb').read()
        self.psize = psize

    def trees(self):
        """(name, root, kind, desc) of every tree but page 1."""
        for name, (type_, root, sql) in sorted(self.schema.items()):
            if type_ == 'index':
                yield name, root, IDX, 0
            elif 'WITHOUT ROWID' not in sql:
                yield name, root, INT, 0
            else:
                kind = TEXT if ' TEXT ' in sql else NUM if ' INTEGER ' in sql else BLOB
                yield name, root, kind, int(' DESC' in sql)


def read_all(sc, R, f, seeks, walk_back=True):
    """Open cursors on every tree of host file f in slot 0: walk, count, seek, read."""
    roots = [1] + [root for _, root, _, _ in f.trees()]
    sc('CHK', 0, 100, len(roots), *roots)
    for name, root, kind, desc in [('sqlite_schema', 1, INT, 0)] + list(f.trees()):
        sc('CUR', 0, 0, root, 0, kind, desc)
        sc('WALK', 0, 0)
        if walk_back:
            sc('WALK', 0, 1)
        sc('COUNT', 0)
        if name != 'sqlite_schema':
            for _ in range(seeks):
                if kind == INT:
                    key = R.choice(f.keys[name]) + R.choice((0, 0, 0, 1, -1))
                    sc('SEEK', 0, min(key, (1 << 63) - 1), R.randrange(2))
                elif kind == IDX:
                    b, a = R.choice(f.index)
                    if isinstance(b, (bytes, str, int)) or b is None:
                        nf = R.choice((1, 2))
                        sc('HSEEK', 0, nf, record([b, a]).hex().upper())
                else:
                    ident, n = R.choice(f.keys[name])
                    if R.random() < 0.3:
                        ident, n = R.randrange(4000), R.randrange(20)
                    if n < 3000:
                        sc('ISEEK', 0, ident, ident, n, 1)
                sc('KEY', 0)
                if R.random() < 0.5:
                    sc(R.choice(('NEXT', 'PREV')), 0)
                    sc('KEY', 0)
        sc('CC', 0)


def change(sc, R, f, times):
    """Inserts and deletes in the trees of host file f that have no index; values as records."""
    for name, root, kind, desc in f.trees():
        if kind == IDX or name == 'mixed':
            continue
        sc('CUR', 1, 0, root, 1, kind, desc)
        for _ in range(times):
            k = R.randrange(10)
            flags = SAVEPOSITION if R.random() < 0.3 else 0
            vlen = R.choice((0, 5, 100, f.psize, 100000 if k == 0 else 300))
            if kind == INT:
                key = R.choice(f.keys[name]) if R.random() < 0.6 else R.randrange(1, 10000)
                if k < 6:
                    sc('INS', 1, key, R.randrange(1000), vlen, 0, flags, R.randrange(3))
                else:
                    sc('SEEK', 1, key, 0)
                    sc('DEL', 1, flags)
            else:
                ident, n = R.choice(f.keys[name])
                if R.random() < 0.4:
                    ident = R.randrange(4000)
                    n = Random.klen(None, ident) % 3000
                if k < 6:
                    sc('IINS', 1, ident, ident, n, R.randrange(1000), vlen, flags, R.randrange(3))
                elif n < 3000:
                    sc('ISEEK', 1, ident, ident, n, 1)
                    sc('DEL', 1, flags)
        sc('CC', 1)


def group_host(run):
    a = run.a
    R = random.Random(a.seed)
    files, made = {}, []
    path = os.path.join(run.here, 'made.db')
    for i, (psize, av) in enumerate((p, v) for p in (512, 4096, 65536) for v in (0, 1, 2)):
        f = HostFile(R, path, psize, av, 220)
        name = DIR + 'h%d.db' % i
        files[name] = f.data
        made.append((name, f))
    y = BtYard(run.lib, files)
    sc = Script(y)
    sc('TRACE 0')
    sc('O', 3, DIR + 'w.db', 512, 0, 0, 0, 10, 0)
    sc('X', 3)
    sc('MEMBASE')
    for name, f in made:
        sc('O', 0, name, 4096, 0, 0, 0, 100, 0)        # the file's own page size wins
        sc('B', 0, 0)
        sc('INFO', 0)
        for i in range(16):
            sc('GM', 0, i)
        read_all(sc, R, f, 25)
        sc('C', 0)
        sc('H', name)                                  # reading changed nothing
        sc('B', 0, 1)
        sc('TRACE 1')
        change(sc, R, f, 25)
        if f.data[52:56] != bytes(4):
            for _ in range(5):
                sc('VAC', 0)
        sc('C', 0)
        sc('TRACE 0')
        sc('B', 0, 0)
        read_all(sc, R, f, 3, walk_back=False)
        sc('C', 0)
        sc('X', 0)
        sc('H', name)
        sc('SAY HOST %s' % name[-5:])
    sc('MEM')
    # the yardstick's own reading against the host's, before the changes
    before = {}
    for name, f in made:
        before[name] = f.data
    out = run.vm(y, sc.lines, files, list(files), a.seconds)
    tally, after = {}, {}
    for name, data in before.items():
        host_check(y, name, data, run.fail, tally)
    print('host-made files (page sizes 512, 4096, 65536 x vacuum none, full, incremental; %d '
          'bytes): %d files, %d rows and index entries equal' %
          (sum(map(len, before.values())), tally.get('files', 0), tally.get('rows', 0)))
    for name, data in out.items():
        host_check(y, name, data, run.fail, after)
    print('after inserts and deletes: %d files, bytes equal to the original, integrity_check ok, %d rows '
          'equal' % (after.get('files', 0), after.get('rows', 0)))


def damage(R, data, psize, count, roots):
    """A copy with a few bytes changed in pages that belong to trees; a third of the changes are
    in root pages, which every reader passes."""
    out = bytearray(data)
    pages = len(data) // psize

    def interior(n):
        base = (n - 1) * psize + (100 if n == 1 else 0)
        return data[base] in (2, 5, 10, 13)
    trees = [n for n in range(1, pages + 1) if interior(n)]
    for _ in range(count):
        n = R.choice(roots) if R.randrange(3) == 0 else R.choice(trees)
        base = (n - 1) * psize + (100 if n == 1 else 0)
        where = R.randrange(10)
        if where < 3:                               # the page's header
            off = base + R.randrange(12)
        elif where < 6:                             # the cell pointers
            cells = int.from_bytes(data[base + 3:base + 5], 'big')
            off = base + 8 + R.randrange(2 * cells + 6)
        else:
            off = base + R.randrange((n * psize) - base)
        off = min(off, len(out) - 1)
        k = R.randrange(4)
        out[off] = (R.randrange(256) if k < 2 else out[off] ^ (1 << R.randrange(8)) if k == 2
                    else R.choice((0, 255)))
    return bytes(out)


class Pages:
    """Enough of the file format to aim a change at one place of one tree."""

    def __init__(self, data, psize):
        self.data, self.psize = data, psize
        self.count = len(data) // psize

    def base(self, n):                          # where the page's header is
        return (n - 1) * self.psize + (100 if n == 1 else 0)

    def u16(self, at):
        return int.from_bytes(self.data[at:at + 2], 'big')

    def interior(self, n):
        return self.data[self.base(n)] in (2, 5)

    def cell(self, n, i):
        """Where cell i of page n starts."""
        head = 12 if self.interior(n) else 8
        return (n - 1) * self.psize + self.u16(self.base(n) + head + 2 * i)

    def pointer(self, n):
        """Where page n's header ends and its cell pointers start."""
        return self.base(n) + (12 if self.interior(n) else 8)

    def child(self, n):
        """(where the number is, the number) of a child in the middle of interior page n."""
        at = self.cell(n, self.u16(self.base(n) + 3) // 2)
        return at, int.from_bytes(self.data[at:at + 4], 'big')

    def patch(self, at, value):
        out = bytearray(self.data)
        out[at:at + len(value)] = value
        return bytes(out)


def fixed_damage():
    """The same damaged files whatever the seed: one thing wrong in each, in a table tree and in
    an index tree, everything else as it was. [(label, data, HostFile, must the original notice)]"""
    path = os.path.join(S.WORK, 'fixed.db')
    f = HostFile(random.Random(1), path, 512, 0, 700, long_values=False)
    p = Pages(f.data, 512)
    roots = {name: root for name, root, _, _ in f.trees()}
    trees = (('table', roots['plain']), ('index', roots['mixed_b']))
    leaves = {}
    for what, root in trees:
        n = root
        while p.interior(n):
            n = p.child(n)[1]
        leaves[what] = n
    cases = []
    for what, root in trees:
        at, mid = p.child(root)
        if not p.interior(root) or not p.interior(mid):
            sys.exit('fixed damage: the %s tree has not three levels' % what)
        at2, leaf = p.child(mid)
        other = leaves['index' if what == 'table' else 'table']
        for label, data, must in (
                ('interior child without cells', p.patch(p.base(mid) + 3, bytes(2)), True),
                ('leaf without cells', p.patch(p.base(leaf) + 3, bytes(2)), True),
                ('child of the other kind', p.patch(at2, other.to_bytes(4, 'big')), True),
                ('child number 0', p.patch(at2, bytes(4)), True),
                ('child is its own page', p.patch(at2, mid.to_bytes(4, 'big')), True),
                ('child past the end', p.patch(at2, (p.count + 5).to_bytes(4, 'big')), True),
                ('cell pointer outside, leaf', p.patch(p.pointer(leaf) + 2, b'\x7f\xf0'), False),
                ('cell pointer outside, interior', p.patch(p.pointer(mid) + 2, b'\x7f\xf0'), False)):
            cases.append(('%s tree: %s' % (what, label), data, f, must))
    return cases


def group_damage(run):
    a = run.a
    R = random.Random(a.seed)
    path = os.path.join(run.here, 'made.db')
    good = [HostFile(R, path, ps, av, 60, long_values=False)
            for ps, av in ((512, 0), (512, 1), (4096, 0), (4096, 2), (65536, 0))]
    cases, files = [], {}
    for i in range(a.cases):
        f = good[i % len(good)]
        name = DIR + 'd%d.db' % i
        files[name] = damage(R, f.data, f.psize, R.choice((1, 2, 3, 4, 8, 20)),
                             [1] + [root for _, root, _, _ in f.trees()])
        cases.append((name, f, None, False, R))
    fixed = []
    for i, (label, data, f, must) in enumerate(fixed_damage()):
        name = DIR + 'f%d.db' % i
        files[name] = data
        # its own choices: the random cases stay what the seed gave before these were added
        fixed.append((name, f, label, must, random.Random(1000 + i)))
    cases = fixed + cases
    y = BtYard(run.lib, files)
    sc = Script(y)
    sc('TRACE 0')
    if a.echo:
        sc('ECHO 1')
    sc('WALKMAX 2000')
    sc('O', 3, DIR + 'w.db', 512, 0, 0, 0, 10, 0)
    sc('X', 3)
    sc('MEMBASE')
    codes = {}

    def count(since):
        seen = set()
        for x in y.out[since:]:
            w = x.split()
            if w and w[0] == 'walk':
                seen.add(int(w[1]))
            elif w and w[0] in ('11', '7', '26') and len(w) < 6:
                seen.add(int(w[0]))
        return seen
    noticed, hits = 0, {}
    for name, f, label, must, R in cases:
        since = len(y.out)
        sc('SAY CASE %s' % name[len(DIR):-3])
        # one word: it didn't open (else SetPageSize may say READONLY: the file's size is fixed)
        if len(sc('O', 0, name, 4096, 0, 0, 0, 100, 0).split()) == 1:
            continue
        if sc('B', 0, 0).split()[0] == '0':
            read_all(sc, R, f, 12)
            sc('C', 0)
        if sc('B', 0, 1).split()[0] == '0':
            change(sc, R, f, 8)
            roots = [1] + [root for _, root, _, _ in f.trees()]
            sc('CHK', 0, 20, len(roots), *roots)
            sc('R', 0, 0, 0)
        sc('X', 0)
        sc('H', name)
        out = y.out[since:]
        hit = [x for x in out if x.startswith(('walk 11 ', '11', 'walk 7 ', '26'))
               or (x.startswith('0 ') and x.count(' ') > 6 and not x.startswith('0 0 '))]
        noticed += bool(hit)
        if label:
            hits[label] = bool(hit)
            if must and not hit:
                run.fail.append('fixed case not noticed by the original: ' + label)
        for x in out:
            w = x.split()
            if w and w[0] == 'walk':
                codes[w[1]] = codes.get(w[1], 0) + 1
    sc('MEM')
    print('%d fixed cases; the original noticed all but: %s'
          % (len(fixed), '; '.join(k for k, v in hits.items() if not v) or 'none'))
    print('%d damaged files (%d noticed by the original); results of the walks, by error code: %s'
          % (len(cases), noticed, ', '.join('%s: %d' % kv for kv in sorted(codes.items()))))
    run.vm(y, sc.lines, files, list(files), a.seconds)


# ---------------------------------------------------------------- running

class Run:
    """A prepared translation and guest image, and one VM run compared with the yardstick."""

    def __init__(self, a):
        self.a = a
        self.lib = convtest.yardstick(os.path.expanduser(a.ref), os.path.expanduser(a.yardstick))
        self.here = os.path.join(WORK, a.group)
        shutil.rmtree(self.here, ignore_errors=True)
        os.makedirs(self.here)
        S.WORK = self.here                      # its own translation, image and VM folder
        out = S.translate(a.ref, asserts=not a.no_asserts)
        if a.mutate:
            file, old, new, times = (MUTATIONS[a.mutate] + (1,))[:4]
            path = os.path.join(out, file)
            text = open(path).read()
            if text.count(old) != times:
                sys.exit('mutation %s: the text is there %d times' % (a.mutate, text.count(old)))
            open(path, 'w').write(text.replace(old, new))
        self.base = S.guest_base(out)
        self.fail = []

    def vm(self, yard, lines, files, copy_out, seconds):
        """Run the script in CalicOS; compare the lines; return {name: bytes} of copy_out."""
        a, here, fail = self.a, self.here, self.fail
        open(os.path.join(here, 'Ops.TXT'), 'w').write('\n'.join(lines) + '\n')
        inputs = [(os.path.join(here, 'Ops.TXT'), '/Temp/Ops.TXT')]
        for name, data in files.items():
            p = os.path.join(here, 'in-' + name.split('/')[-1])
            open(p, 'wb').write(data)
            inputs.append((p, name[2:]))
        got_file = os.path.join(here, 'Test.TXT')
        outs = [(n[2:], os.path.join(here, 'out-' + n.split('/')[-1])) for n in copy_out]
        name = 's11-' + a.group + (('-' + a.mutate[:12]) if a.mutate else '')
        t0 = time.time()
        ok = S.vm(name, self.base, os.path.join(S.HERE, 'Btree.HC'), inputs=inputs,
                  outputs=[('/Temp/Test.TXT', got_file)] + outs, seconds=seconds)
        self.took = time.time() - t0
        if not ok:
            fail.append('the VM run failed')
        want = [x for x in yard.out if not x.startswith('# ')]
        if not os.path.exists(got_file):
            print(S.vm_log(name)[-3000:])
            serial = os.path.join(here, 'vm', name + '.serial')
            if os.path.exists(serial):
                print(open(serial, 'rb').read().decode('latin-1')[-500:])
            fail.append('no results (see %s/vm)' % here)
            return {}
        got_lines = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
        end = got_lines.pop() if got_lines and got_lines[-1].startswith('END ') else None
        times = []
        for x in got_lines:
            if x.startswith('# time '):
                times.append(int(x.split()[2]))
            elif x.startswith('# '):
                print('CalicOS:', x[2:])
                if x.startswith('# mem '):
                    _, _, mem, open_files = x.split()
                    if int(mem) > 0 or open_files != '0':
                        fail.append('left behind: %s bytes, %s files' % (mem, open_files))
        self.times = [(b - a_) / 1000 for a_, b in zip(times, times[1:])]
        got = [x for x in got_lines if not x.startswith('# ')]
        n = len(want)
        bad = [i for i in range(n) if i >= len(got) or got[i] != want[i]]
        traced = sum(1 for x in want if x.startswith('t '))
        print('%d commands; %d lines compared with the original (%d of them calls to the VFS, %d '
              'writes): %d differ' % (len(lines), n, traced,
                                      sum(1 for x in want if x.startswith('t w')), len(bad)))
        if bad:
            with open(os.path.join(here, 'diff.txt'), 'w') as f:
                for k in bad[:2000]:
                    f.write('%d: want %s\n%d: got  %s\n' % (k, want[k], k,
                                                            got[k] if k < len(got) else '-'))
            i = bad[0]
            for k in range(max(0, i - 8), min(n, i + 4)):
                print('  %d: want %-70s got %s' % (k, want[k][:70],
                                                   got[k][:70] if k < len(got) else '-'))
            fail.append('%d lines differ from the original' % len(bad))
        if not end:
            fail.append('no END line')
        files_out = {}
        for n_ in copy_out:
            p = os.path.join(here, 'out-' + n_.split('/')[-1])
            data = open(p, 'rb').read() if os.path.exists(p) else None
            if data is None or data != bytes(yard.files.get(n_, b'')):
                fail.append('%s: the file differs from the original\'s' % n_)
            else:
                files_out[n_] = data
        return files_out

    def finish(self):
        S.drop_vm('s11-' + self.a.group + (('-' + self.a.mutate[:12]) if self.a.mutate else ''))
        if os.path.exists(self.base):
            os.remove(self.base)
        if not self.fail:
            shutil.rmtree(self.here)
        print('btree %s: %s (%.0f s in the VM)' % (
            self.a.group, 'FAILED: ' + '; '.join(self.fail[:8]) +
            ('; %d more' % (len(self.fail) - 8) if len(self.fail) > 8 else '')
            if self.fail else 'passed', getattr(self, 'took', 0)))
        sys.exit(1 if self.fail else 0)


def group_random(run):
    a = run.a
    R = random.Random(a.seed)
    y = BtYard(run.lib, {})
    sc = Script(y)
    # page size, reserved, auto-vacuum, journal mode, cache, temporary
    configs = [(512, 0, 0, 0, 10), (512, 0, 1, 1, 100), (512, 32, 2, 3, 10),
               (4096, 0, 0, 3, 2000), (4096, 8, 1, 0, 10), (4096, 0, 2, 4, 100),
               (65536, 0, 0, 0, 10), (65536, 0, 1, 1, 100), (65536, 32, 2, 0, 2000),
               (1024, 0, 2, 0, 10, 0), (512, 0, 1, 0, 10, 2)]
    sc('TRACE 0')
    sc('O', 3, DIR + 'w.db', 512, 0, 0, 0, 10, 0)     # warm up, then measure
    sc('X', 3)
    sc('MEMBASE')
    sc('TRACE 1')
    seqs = []
    for i, cfg in enumerate(configs):
        temp = cfg[5] if len(cfg) > 5 else None
        s = Random(sc, random.Random(a.seed * 100 + i), 'r%d' % i, *cfg[:5], temp=temp)
        s.run(a.steps)
        sc('SAY SEQ %d' % i)
        seqs.append(s)
    sc('MEM')
    tally = {}
    for s in seqs:
        for k, v in s.tally.items():
            tally[k] = tally.get(k, 0) + v
    print('pages at most, per sequence:', ' '.join(str(s.pages) for s in seqs))
    print('%d sequences:' % len(seqs), ', '.join('%s %d' % kv for kv in sorted(tally.items())))
    copy_out = [f for s in seqs if s.temp is None for f in s.files]
    files = run.vm(y, sc.lines, {}, copy_out, a.seconds)
    host = {}
    for name, data in files.items():
        host_check(y, name, data, run.fail, host)
    print('host SQLite %s: %d files copied out, byte for byte the original\'s, integrity_check ok, '
          '%d rows equal' % (sqlite3.sqlite_version, host.get('files', 0), host.get('rows', 0)))


def group_big(run):
    a = run.a
    y = BtYard(run.lib, {})
    y.trace = False
    sc = Script(y)
    N = a.rows
    sc('TRACE 0')
    sc('O', 3, DIR + 'w.db', 512, 0, 0, 0, 10, 0)
    sc('X', 3)
    sc('MEMBASE')
    names = []
    for k, (ps, av) in enumerate(((512, 0), (4096, 1), (65536, 0))):
        name = DIR + 'big%d.db' % ps
        names.append(name)
        sc('TIME')
        sc('O', 0, name, ps, 0, av, 0, 2000, 0)
        sc('B', 0, 1)
        sc('SM', 0, 2, 4)
        roots = [1]
        for n, flags in ((1, 1), (2, 2)):
            roots.append(int(sc('MK', 0, flags).split()[1]))
        sc('CUR', 9, 0, 1, 1, INT, 0)
        sc('RAW', 9, 1, record(['table', 't', 't', roots[1],
                                'CREATE TABLE t(a INTEGER PRIMARY KEY,b BLOB,c BLOB)']).hex().upper())
        sc('RAW', 9, 2, record(['index', 'i', 't', roots[2],
                                'CREATE INDEX i ON t(b)']).hex().upper())
        sc('CC', 9)
        sc('CUR', 0, 0, roots[1], 1, INT, 0)
        sc('CUR', 1, 0, roots[2], 1, IDX, 0)
        # 20,000 rows in one transaction
        sc('BIG', 0, 1, 1, N, 1)
        sc('CC', 0)
        sc('CC', 1)
        sc('C', 0)
        sc('TIME')
        sc('H', name)

        def look():
            sc('B', 0, 0)
            sc('CHK', 0, 100, 3, *roots)
            sc('CUR', 0, 0, roots[1], 0, INT, 0)
            sc('CUR', 1, 0, roots[2], 0, IDX, 0)
            for c in (0, 1):
                sc('WALK', c, 0)
                sc('WALK', c, 1)
                sc('COUNT', c)
            sc('CC', 0)
            sc('CC', 1)
            sc('C', 0)
        look()
        sc('TIME')
        # a third deleted, every seventh of the rest rewritten
        sc('B', 0, 1)
        sc('CUR', 0, 0, roots[1], 1, INT, 0)
        sc('CUR', 1, 0, roots[2], 1, IDX, 0)
        sc('BIGDEL', 0, 1, 1 + k, N // 3, 3)
        sc('BIGUPD', 0, 1, 2 + k, N // 7, 7)
        sc('CC', 0)
        sc('CC', 1)
        sc('C', 0)
        sc('H', name)
        look()
        sc('X', 0)
        sc('TIME')
        sc('SAY BIG %d' % ps)
    sc('MEM')
    files = run.vm(y, sc.lines, {}, names, a.seconds)
    t = getattr(run, 'times', [])
    if len(t) == 11:                            # 4 marks a page size: begin, loaded, read, end
        for k, ps in enumerate((512, 4096, 65536)):
            print('page size %5d in CalicOS: %d rows and index in %.1f s; checked and read in '
                  '%.1f s; a third deleted, 1/7 rewritten, read again in %.1f s'
                  % (ps, N, t[4 * k], t[4 * k + 1], t[4 * k + 2]))
    for name, data in files.items():
        ok, tables = host_rows(data)
        rows = tables['t'] if tables else []
        left = [(n, big_b(n)) for n in range(1, N + 1)]
        k = names.index(name)
        gone = {1 + k + 3 * i for i in range(N // 3)}
        new = {2 + k + 7 * i for i in range(N // 7)}
        want = [(n, b, S.pattern(big_len(n, int(n in new)), n * 3 + int(n in new)))
                for n, b in left if n not in gone]
        if ok != 'ok' or rows != want:
            run.fail.append('%s: the host says %s, %d rows (want %d)' % (name, ok[:80], len(rows),
                                                                         len(want)))
        else:
            db = os.path.join(WORK, 'host.db')
            h = sqlite3.connect(db)
            by = h.execute('select a from t indexed by i order by b').fetchall()
            h.close()
            if [r[0] for r in by] != [n for n, _ in sorted([(w[0], w[1]) for w in want],
                                                           key=lambda x: (x[1], x[0]))]:
                run.fail.append('%s: the index gives another order' % name)
            print('%s: %d bytes, host integrity_check ok, %d rows and index equal'
                  % (name, len(data), len(rows)))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('group', choices=('random', 'big', 'host', 'damage'))
    ap.add_argument('--seed', type=int, default=11)
    ap.add_argument('--steps', type=int, default=350, help='random: actions in each sequence')
    ap.add_argument('--rows', type=int, default=20000)
    ap.add_argument('--cases', type=int, default=48, help='damage: damaged files')
    ap.add_argument('--echo', action='store_true', help='damage: each command to the serial port')
    ap.add_argument('--no-asserts', action='store_true')
    ap.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    ap.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--seconds', type=int, default=300)
    ap.add_argument('--host-only', action='store_true', help='make the script; no VM')
    a = ap.parse_args()
    os.makedirs(WORK, exist_ok=True)
    if a.host_only:
        class Dry:
            def __init__(self):
                self.a, self.fail = a, []
                self.here = WORK
                self.lib = convtest.yardstick(os.path.expanduser(a.ref),
                                              os.path.expanduser(a.yardstick))

            def vm(self, yard, lines, files, copy_out, seconds):
                open(os.path.join(WORK, 'Ops.TXT'), 'w').write('\n'.join(lines) + '\n')
                open(os.path.join(WORK, 'Want.TXT'), 'w').write('\n'.join(yard.out) + '\n')
                print(len(lines), 'commands,', len(yard.out), 'lines')
                return {n: bytes(yard.files[n]) for n in copy_out}
        d = Dry()
        t = time.time()
        globals()['group_' + a.group](d)
        print('%.1f s; %s' % (time.time() - t, d.fail or 'no failures'))
        return
    run = Run(a)
    globals()['group_' + a.group](run)
    run.finish()


if __name__ == '__main__':
    main()

#!/usr/bin/env python3
"""Step 12: the yardstick's side of Vdbe.HC (the same commands on the original's engine), the
assembler that writes programs as commands, and the reader that copies a program out of a
statement the original's own parser prepared.

The yardstick is the original compiled by clang (convtest.py). Where a command needs a field of
a structure, its place is asked of clang for exactly the yardstick's options.
"""
import ctypes as C, os, struct, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import convtest                                                    # noqa: E402
import pager                                                       # noqa: E402
import step10 as S                                                 # noqa: E402

P, I, U, L64, U64, D = (C.c_void_p, C.c_int, C.c_uint, C.c_longlong, C.c_ulonglong, C.c_double)
TRANSIENT = C.c_void_p(-1 & (1 << 64) - 1)
ROW, DONE = 100, 101
RUN_STATE = 2
UTF8 = 1

# memory cell flags
MEM_Null, MEM_Str, MEM_Int, MEM_Real, MEM_Blob, MEM_IntReal = 1, 2, 4, 8, 0x10, 0x20
MEM_Subtype, MEM_Zero, MEM_Dyn, MEM_Static, MEM_Ephem, MEM_Agg = 0x800, 0x400, 0x1000, 0x2000, 0x4000, 0x8000
# P4 kinds
P4_STATIC, P4_COLLSEQ, P4_INT32, P4_SUBPROGRAM, P4_TABLE, P4_INDEX, P4_DYNAMIC = -1, -2, -3, -4, -5, -6, -7
P4_FUNCDEF, P4_KEYINFO, P4_MEM, P4_INTARRAY, P4_FUNCCTX, P4_TABLEREF, P4_SUBRTNSIG = -8, -9, -11, -13, -14, -15, -16


def u64(x):
    return x & (1 << 64) - 1


def bits(f):
    return struct.unpack('<Q', struct.pack('<d', f))[0]


def real(b):
    return struct.unpack('<d', struct.pack('<Q', u64(b)))[0]


# ---------------------------------------------------------------- places of fields

STRUCTS = ('Vdbe', 'Parse', 'VdbeOp', 'sqlite3_value', 'sqlite3', 'Db', 'KeyInfo', 'CollSeq',
           'FuncDef', 'sqlite3_context', 'SubProgram', 'Table', 'Column', 'Index', 'VdbeCursor',
           'VdbeSorter', 'SorterList', 'UnpackedRecord')


class Layout:
    """name.field -> (byte offset, bit offset in that byte, width in bits or None)."""

    def __init__(self, ref, debug=False):
        from clang import cindex
        from cfront import OPTIONS
        import subprocess
        res = subprocess.run(['clang', '-print-resource-dir'], capture_output=True, text=True,
                             check=True).stdout.strip()
        path = os.path.join(os.path.expanduser(ref), 'sqlite-amalgamation-3550000', 'sqlite3.c')
        tu = cindex.Index.create().parse(path, ['-x', 'c', '-funsigned-char',
                                                '-DSQLITE_DEBUG' if debug else '-DNDEBUG',
                                                '-DSQLITE_PRIVATE=', '-resource-dir', res]
                                         + ['-D' + o for o in OPTIONS])
        self.f, self.size = {}, {}
        for c in tu.cursor.get_children():
            if c.kind == cindex.CursorKind.STRUCT_DECL and c.is_definition() \
                    and c.spelling in STRUCTS:
                self.size[c.spelling] = c.type.get_size()
                for x in c.type.get_fields():
                    bit = c.type.get_offset(x.spelling)
                    if x.spelling:
                        self.f[c.spelling, x.spelling] = (
                            bit // 8, bit % 8, x.get_bitfield_width() if x.is_bitfield() else None)
        missing = [s for s in STRUCTS if s not in self.size]
        if missing:
            sys.exit('layout: no %s' % missing)

    def at(self, struct_, field):
        return self.f[struct_, field][0]

    def get(self, addr, struct_, field, kind):
        byte, bit, width = self.f[struct_, field]
        if width is not None:
            v = int.from_bytes(C.string_at(addr + byte, 4), 'little')
            return v >> bit & (1 << width) - 1
        return kind.from_address(addr + byte).value or 0

    def set(self, addr, struct_, field, kind, value):
        byte, bit, width = self.f[struct_, field]
        if width is not None:
            v = int.from_bytes(C.string_at(addr + byte, 4), 'little')
            v = v & ~(((1 << width) - 1) << bit) | (value & (1 << width) - 1) << bit
            C.memmove(addr + byte, v.to_bytes(4, 'little'), 4)
        else:
            kind.from_address(addr + byte).value = value


# ---------------------------------------------------------------- the yardstick's side

SIGS = '''sqlite3RegisterBuiltinFunctions -
    sqlite3_open i:zP sqlite3_close i:p sqlite3_close_v2 i:p sqlite3_free -:p sqlite3_mprintf p:z
    sqlite3_exec i:pzppp sqlite3_errmsg z:p sqlite3_errcode i:p sqlite3_extended_errcode i:p
    sqlite3BtreeSetPageSize i:piii sqlite3BtreeGetPageSize i:p sqlite3BtreeSetAutoVacuum i:pi
    sqlite3BtreeSetCacheSize i:pi sqlite3BtreePager p:p sqlite3PagerSetJournalMode i:pi
    sqlite3_prepare_v2 i:pzipP sqlite3_step i:p sqlite3_reset i:p sqlite3_finalize i:p
    sqlite3VdbeCreate p:p sqlite3VdbeAddOp3 i:piiii sqlite3VdbeChangeP4 -:pipi
    sqlite3VdbeChangeP5 -:pi sqlite3VdbeChangeP1 -:pii sqlite3VdbeChangeP2 -:pii
    sqlite3VdbeAddFunctionCall i:piiiipi sqlite3OpenTempDatabase i:p sqlite3VdbeCountChanges -:p sqlite3VdbeUsesBtree -:pi sqlite3VdbeMakeReady -:pp
    sqlite3VdbeSetNumCols -:pi sqlite3VdbeSetColName i:piizp sqlite3VdbeSetSql -:ppii
    sqlite3VdbeTakeOpArray p:ppp sqlite3VdbeLinkSubProgram -:pp sqlite3VdbeDelete -:p
    sqlite3FindFunction p:pzicc sqlite3KeyInfoAlloc p:pii sqlite3KeyInfoUnref -:p
    sqlite3FindCollSeq p:pczi sqlite3DbMallocRawNN p:pl sqlite3DbMallocZero p:pl
    sqlite3DbFree -:pp sqlite3Malloc p:l sqlite3OpcodeName z:i
    sqlite3ValueNew p:p sqlite3ValueFree -:p sqlite3VdbeMemSetNull -:p
    sqlite3VdbeMemSetInt64 -:pl sqlite3VdbeMemSetDouble -:pd sqlite3VdbeMemSetStr i:pplcp
    sqlite3VdbeMemSetZeroBlob i:pi sqlite3VdbeMemStringify i:pcc sqlite3VdbeMemIntegerify i:p
    sqlite3VdbeMemRealify i:p sqlite3VdbeMemNumerify i:p sqlite3VdbeMemCast i:pcc
    sqlite3ValueApplyAffinity -:pcc sqlite3VdbeIntegerAffinity -:pi sqlite3VdbeIntValue l:p
    sqlite3VdbeRealValue d:p sqlite3VdbeBooleanValue i:pi     sqlite3VdbeMemMakeWriteable i:p sqlite3VdbeMemNulTerminate i:p sqlite3VdbeMemTooBig i:p
    sqlite3VdbeMemRelease -:p sqlite3VdbeMemCopy i:pp sqlite3VdbeMemShallowCopy -:ppi
    sqlite3VdbeMemMove -:pp sqlite3MemCompare i:ppp sqlite3VdbeAllocUnpackedRecord p:p
    sqlite3VdbeRecordUnpack -:ipp sqlite3VdbeRecordCompare i:ipp sqlite3VdbeFindCompare p:p
    sqlite3_value_type i:p sqlite3_value_numeric_type i:p sqlite3_value_int i:p
    sqlite3_value_int64 l:p sqlite3_value_double d:p sqlite3_value_text p:p
    sqlite3_value_blob p:p sqlite3_value_bytes i:p sqlite3_value_subtype u:p
    sqlite3_value_dup p:p sqlite3_value_free -:p sqlite3_value_frombind i:p
    sqlite3_value_nochange i:p sqlite3_value_encoding i:p
    sqlite3_column_type i:pi sqlite3_column_int i:pi sqlite3_column_int64 l:pi
    sqlite3_column_double d:pi sqlite3_column_text p:pi sqlite3_column_blob p:pi
    sqlite3_column_bytes i:pi sqlite3_column_value p:pi sqlite3_column_name z:pi
    sqlite3_column_count i:p sqlite3_data_count i:p
    sqlite3_bind_null i:pi sqlite3_bind_int i:pii sqlite3_bind_int64 i:pil
    sqlite3_bind_double i:pid sqlite3_bind_text i:pipip sqlite3_bind_text64 i:piplpc
    sqlite3_bind_blob i:pipip sqlite3_bind_blob64 i:piplp sqlite3_bind_zeroblob i:pii
    sqlite3_bind_zeroblob64 i:pil sqlite3_bind_value i:pip sqlite3_clear_bindings i:p
    sqlite3_bind_parameter_count i:p sqlite3_stmt_explain i:pi sqlite3_stmt_isexplain i:p
    sqlite3_stmt_busy i:p sqlite3_stmt_readonly i:p sqlite3_stmt_status i:pii
    sqlite3_expanded_sql p:p sqlite3_next_stmt p:pp
    sqlite3_changes i:p sqlite3_total_changes i:p sqlite3_last_insert_rowid l:p
    sqlite3_get_autocommit i:p sqlite3_txn_state i:pz sqlite3_interrupt -:p
    sqlite3_is_interrupted i:p sqlite3_limit i:pii sqlite3_db_config i:pi
    sqlite3_create_function i:pziipppp sqlite3_create_window_function i:pziipppppp
    sqlite3_create_collation i:pzipp sqlite3_update_hook p:ppp sqlite3_commit_hook p:ppp
    sqlite3_rollback_hook p:ppp sqlite3_context_db_handle p:p sqlite3_user_data p:p
    sqlite3_aggregate_context p:pi sqlite3_get_auxdata p:pi sqlite3_set_auxdata -:pipp
    sqlite3_result_null -:p sqlite3_result_int -:pi sqlite3_result_int64 -:pl
    sqlite3_result_double -:pd sqlite3_result_text -:ppip sqlite3_result_blob -:ppip
    sqlite3_result_zeroblob -:pi sqlite3_result_zeroblob64 i:pl sqlite3_result_error -:pzi
    sqlite3_result_error_code -:pi sqlite3_result_error_toobig -:p sqlite3_result_error_nomem -:p
    sqlite3_result_value -:pp sqlite3_result_subtype -:pu sqlite3_result_text64 -:pplpc
    sqlite3_result_blob64 -:pplp'''

KINDS = {'i': I, 'u': U, 'l': L64, 'p': P, 'P': P, 'z': C.c_char_p, 'd': D, 'c': C.c_ubyte,
         '-': None}


class Engine(pager.Yard):
    """Vdbe.HC's commands, on the original, with files held in memory."""

    def __init__(self, lib, layout, files, asserts=False):
        super().__init__(lib, files)
        self.asserts = asserts
        self.y = layout
        L = self.L
        words = SIGS.split()
        for name, sig in zip(words[::2], words[1::2]):
            f = getattr(L, name)
            if sig == '-':
                f.restype, f.argtypes = None, []
                continue
            res, args = sig.split(':')
            f.restype = KINDS[res]
            f.argtypes = [KINDS[a] for a in args]
        # two take more than their fixed arguments
        L.sqlite3_mprintf.argtypes = None
        L.sqlite3_db_config.argtypes = None
        L.sqlite3_config(I(9), I(1))            # MEMSTATUS: count allocations (CalicOS does too)
        L.sqlite3RegisterBuiltinFunctions()
        self.db, self.st, self.cell = {}, {}, {}
        self.keep = list(self.keep)
        self.text_keep = []             # bytes a static value or P4 points into
        self.callbacks = {}
        self.opcodes = {}
        import re
        header = open(os.path.join(S.TOP, 'src', 'System', 'Sqlite', 'Sqlite.HH')).read()
        for name, n in re.findall(r'#define OP_(\w+) (\d+)', header):
            assert L.sqlite3OpcodeName(int(n)).decode() == name, name   # the same numbers
            self.opcodes[name] = int(n)
        self._make_callbacks()

    def out_(self, text):
        self.out.append(text)

    # ------------------------------------------------------------ values
    def hexbytes(self, p, n):
        if not p:
            return 'null'
        data = C.string_at(p, n)
        return '#%d:%X' % (n, S.fnv(data)) if n > 48 else data.hex().upper()

    def mem_out(self, m):
        y = self.y
        f = y.get(m, 'sqlite3_value', 'flags', C.c_uint16)
        if not f:
            return ' U'
        if f & MEM_Agg:
            return ' agg'
        if f & MEM_Blob and f & MEM_Dyn:
            return ' obj'
        out = ' %X' % f
        u = m + y.at('sqlite3_value', 'u')
        if f & (MEM_Int | MEM_IntReal):
            out += ':i%d' % L64.from_address(u).value
        if f & MEM_Real:
            out += ':r%X' % U64.from_address(u).value
        if f & (MEM_Str | MEM_Blob):
            n = y.get(m, 'sqlite3_value', 'n', I)
            out += ':e%d:%d:%s' % (y.get(m, 'sqlite3_value', 'enc', C.c_ubyte), n,
                                   self.hexbytes(y.get(m, 'sqlite3_value', 'z', P), n))
            if f & MEM_Zero:
                out += '+%d' % I.from_address(u).value
        if f & MEM_Subtype:
            out += ':s%d' % y.get(m, 'sqlite3_value', 'eSubtype', C.c_ubyte)
        return out

    def value(self, v):
        L = self.L
        t = L.sqlite3_value_type(v)
        if t == 1:
            return 'i%d' % L.sqlite3_value_int64(v)
        if t == 2:
            return 'f%X' % bits(L.sqlite3_value_double(v))
        if t == 3:
            z = L.sqlite3_value_text(v)
            return 't' + self.hexbytes(z, L.sqlite3_value_bytes(v))
        if t == 4:
            z = L.sqlite3_value_blob(v)
            n = L.sqlite3_value_bytes(v)
            return 'b' + self.hexbytes(z, n) + ('' if z else ':%d' % n)
        return 'n'

    def col(self, s, i):
        L = self.L
        t = L.sqlite3_column_type(s, i)
        if t == 1:
            return ' i%d' % L.sqlite3_column_int64(s, i)
        if t == 2:
            return ' f%X' % bits(L.sqlite3_column_double(s, i))
        if t == 3:
            z = L.sqlite3_column_text(s, i)
            return ' t' + self.hexbytes(z, L.sqlite3_column_bytes(s, i))
        if t == 4:
            z = L.sqlite3_column_blob(s, i)
            return ' b' + self.hexbytes(z, L.sqlite3_column_bytes(s, i))
        return ' n'

    def text_line(self, p):
        if p is None:
            return 'null'
        return p[:198].decode('latin-1').replace('\n', '|').replace('\r', '|')

    # ------------------------------------------------------------ functions of our own
    def _make_callbacks(self):
        L = self.L
        argv_t = C.POINTER(P)

        def cb(name, res, args, fn):
            f = C.CFUNCTYPE(res, *args)(fn)
            self.keep.append(f)
            self.callbacks[name] = C.cast(f, P)

        def value_fn(ctx, argc, argv):
            code, x = L.sqlite3_value_int(argv[0]), argv[argc - 1]
            out = ''
            if code == 0:
                out = '%d' % L.sqlite3_value_int(x)
            elif code == 1:
                out = '%d' % L.sqlite3_value_int64(x)
            elif code == 2:
                out = '%X' % bits(L.sqlite3_value_double(x))
            elif code == 3:
                z = L.sqlite3_value_text(x)
                out = self.hexbytes(z, L.sqlite3_value_bytes(x))
            elif code == 4:
                z = L.sqlite3_value_blob(x)
                out = self.hexbytes(z, L.sqlite3_value_bytes(x))
            elif code == 5:
                out = '%d' % L.sqlite3_value_bytes(x)
            elif code == 6:
                out = '%d' % L.sqlite3_value_numeric_type(x)
            elif code == 7:
                out = '%d' % L.sqlite3_value_subtype(x)
            elif code == 8:
                d = L.sqlite3_value_dup(x)
                out = self.value(d)
                L.sqlite3_value_free(d)
            elif code == 9:
                out = '%d %d %d' % (L.sqlite3_value_frombind(x), L.sqlite3_value_nochange(x),
                                    L.sqlite3_value_encoding(x))
            else:
                out = '?'
            out += '/%d' % L.sqlite3_value_type(x)
            L.sqlite3_result_text(ctx, C.create_string_buffer(out.encode('latin-1')), -1,
                                  TRANSIENT)

        def aux_free(p):
            L.sqlite3_free(p)

        def result_fn(ctx, argc, argv):
            code, x = L.sqlite3_value_int(argv[0]), argv[argc - 1]
            if code == 0:
                L.sqlite3_result_null(ctx)
            elif code == 1:
                L.sqlite3_result_int(ctx, L.sqlite3_value_int(x))
            elif code == 2:
                L.sqlite3_result_int64(ctx, L.sqlite3_value_int64(x))
            elif code == 3:
                L.sqlite3_result_double(ctx, L.sqlite3_value_double(x))
            elif code == 4:
                z = L.sqlite3_value_text(x)
                L.sqlite3_result_text(ctx, z, L.sqlite3_value_bytes(x), TRANSIENT)
            elif code == 5:
                z = L.sqlite3_value_blob(x)
                L.sqlite3_result_blob(ctx, z, L.sqlite3_value_bytes(x), TRANSIENT)
            elif code == 6:
                L.sqlite3_result_zeroblob(ctx, L.sqlite3_value_int(x))
            elif code == 7:
                n = L.sqlite3_value_int64(x)
                if L.sqlite3_result_zeroblob64(ctx, n):
                    L.sqlite3_result_error_toobig(ctx)
            elif code == 8:
                L.sqlite3_result_error(ctx, b'boom', -1)
            elif code == 9:
                L.sqlite3_result_error(ctx, b'code', -1)
                L.sqlite3_result_error_code(ctx, L.sqlite3_value_int(x))
            elif code == 10:
                L.sqlite3_result_error_toobig(ctx)
            elif code == 11:
                L.sqlite3_result_error_nomem(ctx)
            elif code == 12:
                L.sqlite3_result_value(ctx, x)
            elif code == 13:
                L.sqlite3_result_int(ctx, 5)
                L.sqlite3_result_subtype(ctx, L.sqlite3_value_int(x) & 0xFFFFFFFF)
            elif code == 14:
                z = L.sqlite3_value_text(x)
                L.sqlite3_result_text64(ctx, z, L.sqlite3_value_bytes(x), TRANSIENT, UTF8)
            elif code == 15:
                z = L.sqlite3_value_blob(x)
                L.sqlite3_result_blob64(ctx, z, L.sqlite3_value_bytes(x), TRANSIENT)
            elif code == 16:
                L.sqlite3_result_text(ctx, self.static, 6, None)
            elif code == 17:
                aux = L.sqlite3_get_auxdata(ctx, 1)
                if aux:
                    text = C.create_string_buffer(b'aux:' + C.string_at(aux))
                    L.sqlite3_result_text(ctx, text, -1, TRANSIENT)
                else:
                    z = L.sqlite3_value_text(x)
                    copy = L.sqlite3_mprintf(b'%s', P(z))
                    L.sqlite3_set_auxdata(ctx, 1, copy, self.callbacks['auxfree'])
                    L.sqlite3_result_text(ctx, self.new, -1, None)
            elif code == 18:
                db = L.sqlite3_context_db_handle(ctx)
                L.sqlite3_interrupt(db)
                L.sqlite3_result_int(ctx, L.sqlite3_is_interrupted(db))
            elif code == 19:
                L.sqlite3_result_int64(ctx, L.sqlite3_user_data(ctx))
            else:
                L.sqlite3_result_int(ctx, -1)

        def agg(ctx, n):
            p = L.sqlite3_aggregate_context(ctx, n)
            return C.cast(p, C.POINTER(L64)) if p else None

        def add64(a, b):
            return (a + b + (1 << 63)) % (1 << 64) - (1 << 63)

        def step(ctx, argc, argv):
            a = agg(ctx, 16)
            if not a:
                return
            if argc and L.sqlite3_value_type(argv[0]) == 3 and \
                    C.string_at(L.sqlite3_value_text(argv[0])) == b'err':
                L.sqlite3_result_error(ctx, b'step refused', -1)
                return
            a[0] += 1
            if argc:
                a[1] = add64(a[1], L.sqlite3_value_int64(argv[0]))

        def inverse(ctx, argc, argv):
            a = agg(ctx, 16)
            if not a:
                return
            a[0] -= 1
            if argc:
                a[1] = add64(a[1], -L.sqlite3_value_int64(argv[0]))

        def value_now(ctx):
            a = agg(ctx, 0)
            if a:
                L.sqlite3_result_int64(ctx, add64(a[0] * 1000000, a[1]))
            else:
                L.sqlite3_result_int(ctx, -5)

        def coll_rev(user, n1, z1, n2, z2):
            a, b = C.string_at(z1, n1), C.string_at(z2, n2)
            n = min(n1, n2)
            rc = 0
            for i in range(n):
                rc = a[i] - b[i]
                if rc:
                    break
            return -(rc or n1 - n2)

        def coll_len(user, n1, z1, n2, z2):
            return n1 - n2

        def update(arg, op, zdb, ztab, rowid):
            self.out_('h update %d %s %s %d' % (op, C.string_at(zdb).decode(),
                                                C.string_at(ztab).decode(), rowid))

        def commit(arg):
            answer = self.db[arg - 1]['hook']
            self.out_('h commit %d' % answer)
            return answer

        def rollback(arg):
            self.out_('h rollback')

        self.static = C.create_string_buffer(b'static text')
        self.new = C.create_string_buffer(b'new')
        cb('value', None, [P, I, argv_t], value_fn)
        cb('result', None, [P, I, argv_t], result_fn)
        cb('auxfree', None, [P], aux_free)
        cb('step', None, [P, I, argv_t], step)
        cb('inverse', None, [P, I, argv_t], inverse)
        cb('final', None, [P], value_now)
        cb('now', None, [P], value_now)
        cb('rev', I, [P, I, P, I, P], coll_rev)
        cb('bylen', I, [P, I, P, I, P], coll_len)
        cb('update', None, [P, I, P, P, L64], update)
        cb('commit', I, [P], commit)
        cb('rollback', None, [P], rollback)

    # ------------------------------------------------------------ one line
    def line(self, w):
        getattr(self, 'c_' + w[0])(w[1:])

    def c_SAY(self, w):
        self.out_('say ' + w[0])

    def allocs(self):
        cur, high = I(0), I(0)
        self.L.sqlite3_status(I(9), C.byref(cur), C.byref(high), I(0))
        return cur.value

    def c_MEMBASE(self, w):
        self.base = self.allocs()
        self.out_('ok')

    def c_MEM(self, w):
        self.out_('allocs %d' % (self.allocs() - self.base))

    def c_TRACE(self, w):
        self.trace = bool(int(w[0]))
        self.out_('ok')

    def c_H(self, w):
        d = self.files.get(w[0])
        self.out_('none' if d is None else '%d %X' % (len(d), S.fnv(d)))

    def c_DIE(self, w):
        self.left, self.torn, self.dead = int(w[0]), int(w[1]), False
        self.out_('ok')

    def c_REVIVE(self, w):
        self.out_('%d' % self.dead)
        self.left, self.dead = -1, False

    # ------------------------------------------------------------ connections
    def c_O(self, w):
        L, y = self.L, self.y
        d, name = int(w[0]), w[1]
        ps, jm, av, cache = map(int, w[2:6])
        db = P()
        rc = L.sqlite3_open(name.encode(), C.byref(db))
        self.db[d] = dict(db=db.value, hook=0)
        if rc:
            self.out_('%d' % rc)
            return
        adb = y.get(db.value, 'sqlite3', 'aDb', P)
        bt = y.get(adb, 'Db', 'pBt', P)
        rc = L.sqlite3BtreeSetPageSize(bt, ps, 0, 0)
        L.sqlite3BtreeSetAutoVacuum(bt, av)
        L.sqlite3BtreeSetCacheSize(bt, cache)
        jm = L.sqlite3PagerSetJournalMode(L.sqlite3BtreePager(bt), jm)
        self.out_('%d %d %d' % (rc, L.sqlite3BtreeGetPageSize(bt), jm))

    def c_X(self, w):
        d = int(w[0])
        f = self.L.sqlite3_close_v2 if int(w[1]) else self.L.sqlite3_close
        rc = f(self.db[d]['db'])
        if not rc:
            self.db[d]['gone'] = True
        self.out_('%d' % rc)

    def c_FUNCS(self, w):
        L, c, db = self.L, self.callbacks, self.db[int(w[0])]['db']
        rc = L.sqlite3_create_function(db, b'tv', -1, UTF8, None, c['value'], None, None)
        rc |= L.sqlite3_create_function(db, b'rs', -1, UTF8, 1234, c['result'], None, None)
        rc |= L.sqlite3_create_function(db, b'ag', -1, UTF8, None, None, c['step'], c['final'])
        rc |= L.sqlite3_create_window_function(db, b'aw', -1, UTF8, None, c['step'], c['final'],
                                               c['now'], c['inverse'], None)
        rc |= L.sqlite3_create_collation(db, b'rev', UTF8, None, c['rev'])
        rc |= L.sqlite3_create_collation(db, b'bylen', UTF8, None, c['bylen'])
        self.out_('%d' % rc)

    def c_HOOKS(self, w):
        d = int(w[0])
        self.db[d]['hook'] = int(w[1])
        db, c, L = self.db[d]['db'], self.callbacks, self.L
        L.sqlite3_update_hook(db, c['update'], None)
        L.sqlite3_commit_hook(db, c['commit'], d + 1)
        L.sqlite3_rollback_hook(db, c['rollback'], None)
        self.out_('ok')

    def c_LIM(self, w):
        self.out_('%d' % self.L.sqlite3_limit(self.db[int(w[0])]['db'], int(w[1]), int(w[2])))

    def c_CFG(self, w):
        res = I(0)
        rc = self.L.sqlite3_db_config(P(self.db[int(w[0])]['db']), I(int(w[1])), I(int(w[2])),
                                      C.byref(res))
        self.out_('%d %d' % (rc, res.value))

    def c_INTR(self, w):
        self.L.sqlite3_interrupt(self.db[int(w[0])]['db'])
        self.out_('ok')

    def c_DBINFO(self, w):
        L, y, db = self.L, self.y, self.db[int(w[0])]['db']
        self.out_('db %d %d %d %d %d %d' % (
            L.sqlite3_get_autocommit(db), L.sqlite3_total_changes(db),
            L.sqlite3_txn_state(db, None), y.get(db, 'sqlite3', 'nSavepoint', I),
            y.get(db, 'sqlite3', 'nStatement', I), L.sqlite3_next_stmt(db, None) is not None))

    # ------------------------------------------------------------ building a program
    def c_N(self, w):
        L, y = self.L, self.y
        s, d, explain = map(int, w[:3])
        mem = C.create_string_buffer(y.size['Parse'])
        parse = C.addressof(mem)
        y.set(parse, 'Parse', 'db', P, self.db[d]['db'])
        y.set(parse, 'Parse', 'explain', C.c_ubyte, explain)
        self.st[s] = dict(mem=mem, parse=parse, d=d, v=L.sqlite3VdbeCreate(parse))

    def c_CC(self, w):
        self.L.sqlite3VdbeCountChanges(self.st[int(w[0])]['v'])
        self.out_('ok')

    def c_U(self, w):
        st, idb = self.st[int(w[0])], int(w[1])
        if idb == 1:                    # the temp database is opened by the code generator
            self.L.sqlite3OpenTempDatabase(st['parse'])
        self.L.sqlite3VdbeUsesBtree(st['v'], idb)

    def dbdup(self, db, data):
        z = self.L.sqlite3DbMallocRawNN(db, len(data) + 1)
        C.memmove(z, data + b'\0', len(data) + 1)
        return z

    def keyinfo(self, db, w):
        """nkey nall (collation flags)*; returns the KeyInfo and the words that are left."""
        L, y = self.L, self.y
        nk, nall = int(w[0]), int(w[1])
        ki = L.sqlite3KeyInfoAlloc(db, nk, nall - nk)
        coll = ki + y.at('KeyInfo', 'aColl')
        flags = y.get(ki, 'KeyInfo', 'aSortFlags', P)
        for i in range(nall):
            name, f = w[2 + 2 * i], int(w[3 + 2 * i])
            P.from_address(coll + 8 * i).value = \
                None if name == '-' else L.sqlite3FindCollSeq(db, UTF8, name.encode(), 0)
            C.c_ubyte.from_address(flags + i).value = f
        return ki, w[2 + 2 * nall:]

    def mem_spec(self, db, w):
        L = self.L
        m = L.sqlite3ValueNew(db)
        k = w[0]
        if k == 'i':
            L.sqlite3VdbeMemSetInt64(m, int(w[1]))
        elif k == 'r':
            L.sqlite3VdbeMemSetDouble(m, real(int(w[1])))
        elif k in 'tb':
            data = unhex(w[1])
            L.sqlite3VdbeMemSetStr(m, data + b'\0', len(data), UTF8 if k == 't' else 0, TRANSIENT)
        return m

    def table(self, db, w):
        L, y = self.L, self.y
        t = L.sqlite3DbMallocZero(db, y.size['Table'])
        y.set(t, 'Table', 'zName', P, self.dbdup(db, w[0].encode()))
        y.set(t, 'Table', 'tabFlags', U, int(w[1]))
        y.set(t, 'Table', 'iPKey', C.c_int16, int(w[2]))
        y.set(t, 'Table', 'nNVCol', C.c_int16, int(w[3]))
        n = int(w[4])
        y.set(t, 'Table', 'nCol', C.c_int16, n)
        cols = L.sqlite3DbMallocZero(db, (n + 1) * y.size['Column'])
        y.set(t, 'Table', 'aCol', P, cols)
        y.set(t, 'Table', 'nTabRef', U, 1)
        for i in range(n):
            c = cols + i * y.size['Column']
            name, aff, etype, flags = w[5 + 4 * i:9 + 4 * i]
            y.set(c, 'Column', 'zCnName', P, self.dbdup(db, name.encode()))
            y.set(c, 'Column', 'affinity', C.c_ubyte, int(aff))
            y.set(c, 'Column', 'eCType', C.c_ubyte, int(etype))
            y.set(c, 'Column', 'colFlags', C.c_uint16, int(flags))
        return t

    def c_I(self, w):
        L, y = self.L, self.y
        st = self.st[int(w[0])]
        v, db = st['v'], self.db[st['d']]['db']
        op, p1, p2, p3, p5 = map(int, w[1:6])
        kind, a = w[6], w[7:]
        if kind == 'func':
            fn = L.sqlite3FindFunction(db, a[0].encode(), int(a[1]), UTF8, 0)
            if not fn:
                self.out_('nofunc')
                return
            L.sqlite3VdbeAddFunctionCall(st['parse'], p1, p2, p3, int(a[2]), fn, int(a[3]))
            L.sqlite3VdbeChangeP5(v, p5)
            return
        addr = L.sqlite3VdbeAddOp3(v, op, p1, p2, p3)
        if p5:
            L.sqlite3VdbeChangeP5(v, p5)
        p4 = None
        if kind == '-':
            return
        if kind == 'i':
            L.sqlite3VdbeChangeP4(v, addr, int(a[0]), P4_INT32)
            return
        if kind == 's':
            p4, n = self.dbdup(db, unhex(a[0])), P4_DYNAMIC
        elif kind == 'k':
            p4, n = self.keyinfo(db, a)[0], P4_KEYINFO
        elif kind == 'coll':
            p4, n = L.sqlite3FindCollSeq(db, UTF8, a[0].encode(), 0), P4_COLLSEQ
        elif kind == 'def':
            p4, n = L.sqlite3FindFunction(db, a[0].encode(), int(a[1]), UTF8, 0), P4_FUNCDEF
            if not p4:
                self.out_('nofunc')
                return
        elif kind == 'mem':
            p4, n = self.mem_spec(db, a), P4_MEM
        elif kind == 'ai':
            count = int(a[0])
            p4, n = L.sqlite3DbMallocZero(db, (count + 1) * 4), P4_INTARRAY
            for i in range(count):
                U.from_address(p4 + 4 * i).value = int(a[1 + i]) & 0xFFFFFFFF
        elif kind == 'tab':
            p4, n = self.table(db, a), P4_TABLE
        elif kind == 'idx':
            ncol = int(a[0])
            p4, n = L.sqlite3DbMallocZero(db, y.size['Index']), P4_INDEX
            y.set(p4, 'Index', 'nColumn', C.c_uint16, ncol)
            cols = L.sqlite3DbMallocZero(db, (ncol + 1) * 2)
            y.set(p4, 'Index', 'aiColumn', P, cols)
            for i in range(ncol):
                C.c_int16.from_address(cols + 2 * i).value = int(a[1 + i])
            y.set(p4, 'Index', 'pTable', P, self.table(db, a[1 + ncol:]))
        else:
            self.out_('?? p4 ' + kind)
            return
        L.sqlite3VdbeChangeP4(v, addr, p4, n)

    def c_SUB(self, w):
        L, y = self.L, self.y
        s, addr, s2, nmem, ncsr, token = map(int, w[:6])
        v, sub_st = self.st[s]['v'], self.st[s2]
        sub = L.sqlite3DbMallocZero(self.db[self.st[s]['d']]['db'], y.size['SubProgram'])
        L.sqlite3VdbeLinkSubProgram(v, sub)
        nop, narg = I(0), I(0)
        y.set(sub, 'SubProgram', 'aOp', P,
              L.sqlite3VdbeTakeOpArray(sub_st['v'], C.byref(nop), C.byref(narg)))
        y.set(sub, 'SubProgram', 'nOp', I, nop.value)
        y.set(sub, 'SubProgram', 'nMem', I, nmem)
        y.set(sub, 'SubProgram', 'nCsr', I, ncsr)
        y.set(sub, 'SubProgram', 'token', P, token)
        L.sqlite3VdbeDelete(sub_st['v'])
        del self.st[s2]
        L.sqlite3VdbeChangeP4(v, addr, sub, P4_SUBPROGRAM)

    def c_SELF(self, w):
        """SELF s addr subaddr: the OP_Program at subaddr of the program at addr calls it."""
        L, y = self.L, self.y
        s, addr, at = map(int, w[:3])
        v, size = self.st[s]['v'], y.size['VdbeOp']
        sub = P.from_address(y.get(v, 'Vdbe', 'aOp', P) + addr * size + y.at('VdbeOp', 'p4')).value
        op = y.get(sub, 'SubProgram', 'aOp', P) + at * size
        y.set(op, 'VdbeOp', 'p4type', C.c_byte, P4_SUBPROGRAM)
        y.set(op, 'VdbeOp', 'p4', P, sub)

    def c_RDY(self, w):
        L, y = self.L, self.y
        s, nmem, ncur, nvar, multi, abort, ip1, ip2, ncol = map(int, w[:9])
        st = self.st[s]
        v, parse = st['v'], st['parse']
        y.set(parse, 'Parse', 'nMem', I, nmem)
        y.set(parse, 'Parse', 'nTab', I, ncur)
        y.set(parse, 'Parse', 'nVar', C.c_int16, nvar)
        y.set(parse, 'Parse', 'isMultiWrite', C.c_ubyte, multi)
        y.set(parse, 'Parse', 'mayAbort', C.c_ubyte, abort)
        L.sqlite3VdbeChangeP1(v, 0, ip1)
        L.sqlite3VdbeChangeP2(v, 0, ip2)
        if ncol:                    # the code generator never asks for none
            L.sqlite3VdbeSetNumCols(v, ncol)
        for i in range(ncol):
            L.sqlite3VdbeSetColName(v, i, 0, w[9 + i].encode(), TRANSIENT)
        L.sqlite3VdbeMakeReady(v, parse)
        self.out_('rdy %d %d' % (y.get(v, 'Vdbe', 'nOp', I), y.get(v, 'Vdbe', 'nMem', I)))

    # ------------------------------------------------------------ running
    def c_SQL(self, w):
        data = unhex(w[2])
        self.L.sqlite3VdbeSetSql(self.st[int(w[0])]['v'], data + b'\0', len(data), int(w[1]))

    def c_XSQL(self, w):
        z = self.L.sqlite3_expanded_sql(self.st[int(w[0])]['v'])
        self.out_('sql ' + self.text_line(C.string_at(z) if z else None))
        self.L.sqlite3_free(z)

    def c_G(self, w):
        L = self.L
        st = self.st[int(w[0])]
        v, db, top = st['v'], self.db[st['d']]['db'], int(w[1])
        rows, rc = 0, 0
        while rows < top:
            rc = L.sqlite3_step(v)
            if rc != ROW:
                break
            rows += 1
            self.out_('row' + ''.join(self.col(v, i) for i in range(L.sqlite3_data_count(v))))
        if rows >= top and rc == ROW:
            self.out_('= %d paused %d' % (rc, rows))
        else:
            self.out_('= %d rows %d ext %d msg %s' % (
                rc, rows, L.sqlite3_extended_errcode(db), self.text_line(L.sqlite3_errmsg(db))))

    def c_R(self, w):
        st = self.st[int(w[0])]
        rc = self.L.sqlite3_reset(st['v'])
        self.out_('%d %s' % (rc, self.text_line(self.L.sqlite3_errmsg(self.db[st['d']]['db']))))

    def c_F(self, w):
        st = self.st.pop(int(w[0]))
        d = self.db[st['d']]
        closed = d.get('gone')
        rc = self.L.sqlite3_finalize(st['v'])
        if closed:
            self.out_('%d' % rc)
        else:
            self.out_('%d %s' % (rc, self.text_line(self.L.sqlite3_errmsg(d['db']))))

    def c_REG(self, w):
        y = self.y
        v, lo, hi = self.st[int(w[0])]['v'], int(w[1]), int(w[2])
        amem, n = y.get(v, 'Vdbe', 'aMem', P), y.get(v, 'Vdbe', 'nMem', I)
        size = y.size['sqlite3_value']
        halted = y.get(v, 'Vdbe', 'eVdbeState', C.c_ubyte) != RUN_STATE

        def reg(m):
            # MEM_Ephem text or blob points into a page its closed cursor has given back:
            # after the program has stopped the bytes are anybody's
            f = y.get(m, 'sqlite3_value', 'flags', C.c_uint16)
            if halted and f & 0x4000 and f & 0x12:
                return ' ephem'
            return self.mem_out(m)
        regs = [reg(amem + i * size) for i in range(lo, min(hi + 1, n))]
        # A debug build (the live asserts need one) leaves every register Undefined when a
        # program halts; a release build keeps what needed no freeing. The run without asserts
        # compares the values.
        if self.asserts and halted:
            regs = [' U'] * len(regs)
        self.out_('regs' + ''.join(regs))

    def c_EXPL(self, w):
        L = self.L
        v, mode = self.st[int(w[0])]['v'], int(w[1])
        rc = L.sqlite3_stmt_explain(v, mode)
        self.out_('explain %d %d %d' % (rc, L.sqlite3_stmt_isexplain(v), L.sqlite3_column_count(v)))
        while True:
            rc = L.sqlite3_step(v)
            if rc != ROW:
                break
            n = L.sqlite3_column_count(v)
            if mode == 1:
                n = 7
            self.out_('x' + ''.join(self.col(v, i) for i in range(n)))
        self.out_('= %d' % rc)
        L.sqlite3_reset(v)
        L.sqlite3_stmt_explain(v, 0)

    def c_B(self, w):
        L = self.L
        st = self.st[int(w[0])]
        v, i, kind, a = st['v'], int(w[1]), w[2], w[3:]
        data = unhex(a[0]) if kind in ('text', 'textz', 'text64', 'blob', 'blob64') else b''
        buf = C.create_string_buffer(data, len(data) + 1)
        n = len(data)
        if kind == 'null':
            rc = L.sqlite3_bind_null(v, i)
        elif kind == 'int':
            rc = L.sqlite3_bind_int(v, i, int(a[0]))
        elif kind == 'int64':
            rc = L.sqlite3_bind_int64(v, i, int(a[0]))
        elif kind == 'double':
            rc = L.sqlite3_bind_double(v, i, real(int(a[0])))
        elif kind == 'text':
            rc = L.sqlite3_bind_text(v, i, buf, n, TRANSIENT)
        elif kind == 'textz':
            rc = L.sqlite3_bind_text(v, i, buf, -1, TRANSIENT)
        elif kind == 'text64':
            rc = L.sqlite3_bind_text64(v, i, buf, n, TRANSIENT, UTF8)
        elif kind == 'blob':
            rc = L.sqlite3_bind_blob(v, i, buf, n, TRANSIENT)
        elif kind == 'blob64':
            rc = L.sqlite3_bind_blob64(v, i, buf, n, TRANSIENT)
        elif kind == 'zero':
            rc = L.sqlite3_bind_zeroblob(v, i, int(a[0]))
        elif kind == 'zero64':
            rc = L.sqlite3_bind_zeroblob64(v, i, int(a[0]))
        elif kind == 'value':
            m = self.mem_spec(self.db[st['d']]['db'], a)
            rc = L.sqlite3_bind_value(v, i, m)
            L.sqlite3ValueFree(m)
        else:
            rc = -1
        self.out_('%d' % rc)

    def c_BC(self, w):
        self.out_('%d' % self.L.sqlite3_clear_bindings(self.st[int(w[0])]['v']))

    def c_INF(self, w):
        L = self.L
        st = self.st.get(int(w[0]))
        db, v = self.db[st['d']]['db'], st['v']
        out = 'info %d %d %d %d' % (L.sqlite3_changes(db), L.sqlite3_total_changes(db),
                                    L.sqlite3_last_insert_rowid(db), L.sqlite3_get_autocommit(db))
        out += ' | %d %d %d %d %d %d |' % (
            L.sqlite3_stmt_busy(v), L.sqlite3_stmt_readonly(v), L.sqlite3_data_count(v),
            L.sqlite3_column_count(v), L.sqlite3_bind_parameter_count(v),
            L.sqlite3_stmt_isexplain(v))
        out += ''.join(' %d' % L.sqlite3_stmt_status(v, i, 0) for i in range(1, 9))
        self.out_(out)

    def c_COL(self, w):
        L = self.L
        v, i, how = self.st[int(w[0])]['v'], int(w[1]), int(w[2])
        out = ''
        if how == 0:
            out = '%d' % L.sqlite3_column_int(v, i)
        elif how == 1:
            out = '%d' % L.sqlite3_column_int64(v, i)
        elif how == 2:
            out = '%X' % bits(L.sqlite3_column_double(v, i))
        elif how == 3:
            z = L.sqlite3_column_text(v, i)
            out = self.hexbytes(z, L.sqlite3_column_bytes(v, i))
        elif how == 4:
            z = L.sqlite3_column_blob(v, i)
            out = self.hexbytes(z, L.sqlite3_column_bytes(v, i))
        elif how == 5:
            out = '%d' % L.sqlite3_column_bytes(v, i)
        elif how == 6:
            d = L.sqlite3_value_dup(L.sqlite3_column_value(v, i))
            out = self.value(d)
            L.sqlite3_value_free(d)
        elif how == 7:
            out = self.text_line(L.sqlite3_column_name(v, i))
        self.out_('col %s %d' % (out, L.sqlite3_column_type(v, i)))

    def c_PMA(self, w):
        L, y = self.L, self.y
        s, cur, mn, mx, bulk = map(int, w[:5])
        v = self.st[s]['v']
        c = P.from_address(y.get(v, 'Vdbe', 'apCsr', P) + 8 * cur).value
        p = P.from_address(c + y.at('VdbeCursor', 'uc')).value
        y.set(p, 'VdbeSorter', 'mnPmaSize', I, mn)
        y.set(p, 'VdbeSorter', 'mxPmaSize', I, mx)
        lst = p + y.at('VdbeSorter', 'list')
        if bulk and not y.get(lst, 'SorterList', 'aMemory', P):
            y.set(p, 'VdbeSorter', 'nMemory', I, bulk)
            y.set(lst, 'SorterList', 'aMemory', P, L.sqlite3Malloc(bulk))
        self.out_('ok')

    # ------------------------------------------------------------ cells and records
    def one(self, i):
        self.out_('cell' + self.mem_out(self.cell[i]))

    def c_MINIT(self, w):
        for i in range(16):
            self.cell[i] = self.L.sqlite3ValueNew(self.db[int(w[0])]['db'])
        self.out_('ok')

    def c_MEND(self, w):
        for i in range(16):
            self.L.sqlite3ValueFree(self.cell.pop(i))
        self.out_('ok')

    def c_M(self, w):
        L = self.L
        db, i, k = self.db[int(w[0])]['db'], int(w[1]), w[2]
        m = self.cell[i]
        if k == 'n':
            L.sqlite3VdbeMemSetNull(m)
        elif k == 'i':
            L.sqlite3VdbeMemSetInt64(m, int(w[3]))
        elif k == 'r':
            L.sqlite3VdbeMemSetNull(m)
            L.sqlite3VdbeMemSetDouble(m, real(int(w[3])))
        elif k in ('t', 'b'):
            data = unhex(w[3])
            buf = C.create_string_buffer(data, len(data) + 1)
            L.sqlite3VdbeMemSetStr(m, buf, len(data), UTF8 if k == 't' else 0, TRANSIENT)
        elif k == 'T':
            data = unhex(w[3])
            z = self.dbdup(db, data)
            L.sqlite3VdbeMemSetStr(m, z, len(data), UTF8, None)
        elif k == 'z':
            L.sqlite3VdbeMemSetZeroBlob(m, int(w[3]))
        self.one(i)

    def c_MD(self, w):
        self.one(int(w[0]))

    def c_MF(self, w):
        L, y = self.L, self.y
        m, fn, a = self.cell[int(w[0])], w[1], int(w[2])
        out, rc = 'mf ', 0

        def flags():
            return y.get(m, 'sqlite3_value', 'flags', C.c_uint16)
        if fn == 'str':                         # only for a number that has no text yet
            if flags() & (MEM_Int | MEM_Real | MEM_IntReal) and \
                    not flags() & (MEM_Str | MEM_Blob | MEM_Zero):
                rc = L.sqlite3VdbeMemStringify(m, UTF8, a)
        elif fn == 'int':
            rc = L.sqlite3VdbeMemIntegerify(m)
        elif fn == 'real':
            rc = L.sqlite3VdbeMemRealify(m)
        elif fn == 'num':
            rc = L.sqlite3VdbeMemNumerify(m)
        elif fn == 'cast':
            rc = L.sqlite3VdbeMemCast(m, a, UTF8)
        elif fn == 'aff':
            L.sqlite3ValueApplyAffinity(m, a, UTF8)
        elif fn == 'intaff':
            if flags() & MEM_Real:
                L.sqlite3VdbeIntegerAffinity(m, a)
        elif fn == 'getint':
            rc = L.sqlite3VdbeIntValue(m)
        elif fn == 'getreal':
            rc = bits(L.sqlite3VdbeRealValue(m))
            rc -= (rc >> 63) << 64
        elif fn == 'getbool':
            rc = L.sqlite3VdbeBooleanValue(m, a)
        elif fn == 'writeable':
            rc = L.sqlite3VdbeMemMakeWriteable(m)
        elif fn == 'nulterm':
            rc = L.sqlite3VdbeMemNulTerminate(m)
        elif fn == 'toobig':
            rc = L.sqlite3VdbeMemTooBig(m)
        elif fn == 'vtext':
            z = L.sqlite3_value_text(m)
            out += self.hexbytes(z, L.sqlite3_value_bytes(m))
        elif fn == 'vblob':
            z = L.sqlite3_value_blob(m)
            out += self.hexbytes(z, L.sqlite3_value_bytes(m))
        elif fn == 'vbytes':
            rc = L.sqlite3_value_bytes(m)
        elif fn == 'vint':
            rc = L.sqlite3_value_int(m)
        elif fn == 'vint64':
            rc = L.sqlite3_value_int64(m)
        elif fn == 'vdouble':
            rc = bits(L.sqlite3_value_double(m))
            rc -= (rc >> 63) << 64
        elif fn == 'vtype':
            rc = L.sqlite3_value_type(m)
        elif fn == 'vnumtype':
            rc = L.sqlite3_value_numeric_type(m)
        elif fn == 'vdup':
            d = L.sqlite3_value_dup(m)
            if d:
                out += self.mem_out(d)
                L.sqlite3_value_free(d)
        elif fn == 'release':                   # what is left may only be set anew
            L.sqlite3VdbeMemRelease(m)
            L.sqlite3VdbeMemSetNull(m)
        self.out_('%s %d :%s' % (out, rc, self.mem_out(m)))

    def c_MCP(self, w):
        L = self.L
        i, j, k = map(int, w[:3])
        a, b = self.cell[i], self.cell[j]
        if k == 0:
            L.sqlite3VdbeMemCopy(a, b)
        elif k == 1:
            L.sqlite3VdbeMemShallowCopy(a, b, MEM_Ephem)
        else:
            L.sqlite3VdbeMemMove(a, b)
        self.one(i)
        self.one(j)

    def c_MC(self, w):
        L, db = self.L, self.db[int(w[0])]['db']
        coll = None if w[3] == '-' else L.sqlite3FindCollSeq(db, UTF8, w[3].encode(), 0)
        rc = L.sqlite3MemCompare(self.cell[int(w[1])], self.cell[int(w[2])], coll)
        self.out_('mc %d' % ((rc > 0) - (rc < 0)))

    def record_buffer(self, text):
        data = unhex(text)
        return len(data), C.create_string_buffer(data, len(data) + 4096)

    def compare(self, w, cmp):
        L, y = self.L, self.y
        db = self.db[int(w[0])]['db']
        ki, rest = self.keyinfo(db, w[1:])
        r = L.sqlite3VdbeAllocUnpackedRecord(ki)
        nb, b = self.record_buffer(rest[0])
        if cmp:
            na, a = self.record_buffer(rest[1])
            dflt, nf = int(rest[2]), int(rest[3])

        def nfield():
            return y.get(r, 'UnpackedRecord', 'nField', C.c_uint16)

        def state(name):
            return y.get(r, 'UnpackedRecord', name, C.c_ubyte)

        def zero(name):
            y.set(r, 'UnpackedRecord', name, C.c_ubyte, 0)
        zero('default_rc')
        zero('eqSeen')
        zero('errCode')
        L.sqlite3VdbeRecordUnpack(nb, b, r)
        out = 'unp %d %d' % (nfield(), state('errCode'))
        if not cmp:
            amem = y.get(r, 'UnpackedRecord', 'aMem', P)
            out += ''.join(self.mem_out(amem + i * y.size['sqlite3_value'])
                           for i in range(nfield()))
        else:
            if nf and nf < nfield():
                y.set(r, 'UnpackedRecord', 'nField', C.c_uint16, nf)
            y.set(r, 'UnpackedRecord', 'default_rc', C.c_byte, dflt)
            if nfield() and not state('errCode'):
                rc = L.sqlite3VdbeRecordCompare(na, a, r)
                out += ' cmp %d %d %d' % ((rc > 0) - (rc < 0), state('errCode'), state('eqSeen'))
                zero('errCode')
                zero('eqSeen')
                f = C.CFUNCTYPE(I, I, P, P)(L.sqlite3VdbeFindCompare(r))
                rc = f(na, C.addressof(a), r)
                out += ' find %d %d %d' % ((rc > 0) - (rc < 0), state('errCode'), state('eqSeen'))
        self.out_(out)
        L.sqlite3DbFree(db, r)
        L.sqlite3KeyInfoUnref(ki)

    def c_CMP(self, w):
        self.compare(w, True)

    def c_UNP(self, w):
        self.compare(w, False)


def unhex(text):
    return b'' if text == '-' else bytes.fromhex(text)


def hexs(data):
    if isinstance(data, str):
        data = data.encode()
    return data.hex().upper() or '-'

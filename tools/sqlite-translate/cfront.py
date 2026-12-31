"""Reading the original: libclang, the source text behind each node, macros and comments.

The original is never changed on disk. What clang sees is the pinned sqlite3.c with a few lines
added in memory (see PATCHES), so that offsetof, va_list and assert arrive in the syntax tree as
ordinary C that the converter already understands.
"""
import bisect, ctypes, hashlib, os, re, subprocess, sys
from clang import cindex
from clang.cindex import CursorKind as K, TranslationUnit, Index, Cursor

SHA = 'd16663a4682aed21b2e595c68d94758b94c1efba655636093cf18f12b4c1df5a'
# The first version's options (docs/SQLITE-CALICO-C.md section 2).
OPTIONS = ['SQLITE_' + o for o in '''OS_OTHER=1 THREADSAFE=0 MAX_MMAP_SIZE=0 OMIT_LOAD_EXTENSION
 DEFAULT_MEMSTATUS=0 TEMP_STORE=3 OMIT_DEPRECATED OMIT_SHARED_CACHE OMIT_AUTOINIT OMIT_WAL
 OMIT_JSON OMIT_VIRTUALTABLE OMIT_UTF16 OMIT_DESERIALIZE OMIT_TRACE OMIT_PROGRESS_CALLBACK
 OMIT_AUTHORIZATION OMIT_LOOKASIDE OMIT_INCRBLOB OMIT_GET_TABLE OMIT_COMPLETE
 OMIT_TCL_VARIABLE OMIT_COMPILEOPTION_DIAGS'''.split()]
# Only for the translation: the portable code instead of compiler builtins and 128-bit numbers,
# and the recursion limit the plan asks for.
TRANSLATE_ONLY = ['SQLITE_DISABLE_INTRINSIC', 'SQLITE_MAX_EXPR_DEPTH=100']

# (header, lines to add after every #include of it)
PATCHES = {
    # glibc wraps these in _Generic to keep 'const'; Calico C has no const.
    'string.h': ['#undef strchr', '#undef strrchr', '#undef strstr', '#undef strpbrk',
                 '#undef memchr'],
    'stddef.h': ['#undef offsetof',
                 '#define offsetof(S,F) ((size_t)&((S*)0)->F)'],
    # va_list becomes a pointer to the next 8-byte argument (types_.py); these three tell the
    # converter where it starts and moves.
    'stdarg.h': ['#undef va_start', '#undef va_arg', '#undef va_end', '#undef va_copy',
                 'void SqVaStart(__builtin_va_list);',
                 'long long *SqVaArg(__builtin_va_list);',
                 '#define va_start(ap,last) SqVaStart(ap)',
                 '#define va_arg(ap,T) (*(T*)SqVaArg(ap))',
                 '#define va_end(ap) ((void)0)',
                 '#define va_copy(a,b) ((a)[0]=(b)[0])'],
}
# Long statements (runtime/Runtime.HC): the original's reads of the interrupt flag become calls
# that also give the processor away. Not the one in sqlite3_is_interrupted(), which any task may
# call at any time. Each text must be there this often: a new version is looked at again.
INTERRUPT_OLD = b'AtomicLoad(&db->u1.isInterrupted)'
INTERRUPT_NEW = b'SqInterrupted(&db->u1.isInterrupted)'
INTERRUPT_KEEP = b'return AtomicLoad(&db->u1.isInterrupted)!=0;'
INTERRUPT_COUNT = 9
# (the text of one line, how often): SqBreathe() goes in front of it, in loops that can run
# long without reading the flag.
BREATHE = []
DECLARE = b'int SqInterrupted(volatile int*); void SqBreathe(void);'
ASSERT_PATCH = ['#undef assert', 'void SqAssert(int,const char*);',
                '#define assert(X) SqAssert((X)!=0,#X)']


class Unsupported(Exception):
    """Something the converter has no rule for. Never guess: the function is reported."""


def yielding(src):
    """The source with the places where a long statement yields."""
    def need(what, have, want):
        if have != want:
            sys.exit('translate: %r is there %d times, not %d' % (what, have, want))
    need(INTERRUPT_KEEP, src.count(INTERRUPT_KEEP), 1)
    parts = src.split(INTERRUPT_KEEP)
    need(INTERRUPT_OLD, sum(p.count(INTERRUPT_OLD) for p in parts), INTERRUPT_COUNT)
    src = INTERRUPT_KEEP.join(p.replace(INTERRUPT_OLD, INTERRUPT_NEW) for p in parts)
    for line, times in BREATHE:
        need(line, src.count(line), times)
        indent = line[:len(line) - len(line.lstrip())]
        src = src.replace(line, indent + b'SqBreathe(); ' + line[len(indent):])
    # On the first line, not a line of its own: line numbers are in error codes and names.
    return DECLARE + b' ' + src


class Front:
    def __init__(self, ref, asserts=False):
        self.path = os.path.join(ref, 'sqlite-amalgamation-3550000', 'sqlite3.c')
        raw = open(self.path, 'rb').read()
        if hashlib.sha256(raw).hexdigest() != SHA:
            sys.exit('translate: not the pinned sqlite3.c (SHA-256 differs)')
        patches = dict(PATCHES)
        if asserts:
            patches['assert.h'] = ASSERT_PATCH
        out = []
        for line in yielding(raw).split(b'\n'):
            out.append(line)
            m = re.match(rb'\s*#\s*include\s*<(\w+\.h)>', line)
            if m and m[1].decode() in patches:
                out.extend(x.encode() for x in patches[m[1].decode()])
        self.src = b'\n'.join(out)
        self.asserts = asserts
        res = subprocess.run(['clang', '-print-resource-dir'], capture_output=True, text=True,
                             check=True).stdout.strip()
        args = ['-x', 'c', '-funsigned-char', '-resource-dir', res]
        args += ['-D' + o for o in OPTIONS + TRANSLATE_ONLY]
        # Live asserts need the original's debug build: many of them call functions that
        # exist only then.
        args.append('-DSQLITE_DEBUG' if asserts else '-DNDEBUG')
        self.tu = Index.create().parse(self.path, args, unsaved_files=[(self.path, self.src)],
                                       options=TranslationUnit.PARSE_DETAILED_PROCESSING_RECORD)
        errors = [d for d in self.tu.diagnostics if d.severity >= 3]
        if errors:
            sys.exit('translate: clang errors: %s' % '; '.join(str(e) for e in errors[:5]))
        self._lib()
        self._macros()
        self._sections()
        self._skipped()

    # ---- libclang functions the Python module doesn't wrap
    def _lib(self):
        lib = cindex.conf.lib
        for name, args, res in (
                ('clang_getCursorUnaryOperatorKind', [Cursor], ctypes.c_int),
                ('clang_Cursor_getVarDeclInitializer', [Cursor], Cursor),
                ('clang_Cursor_Evaluate', [Cursor], ctypes.c_void_p),
                ('clang_EvalResult_getKind', [ctypes.c_void_p], ctypes.c_int),
                ('clang_EvalResult_isUnsignedInt', [ctypes.c_void_p], ctypes.c_uint),
                ('clang_EvalResult_getAsLongLong', [ctypes.c_void_p], ctypes.c_longlong),
                ('clang_EvalResult_getAsUnsigned', [ctypes.c_void_p], ctypes.c_ulonglong),
                ('clang_EvalResult_getAsDouble', [ctypes.c_void_p], ctypes.c_double),
                ('clang_EvalResult_dispose', [ctypes.c_void_p], None)):
            f = getattr(lib, name)
            f.argtypes, f.restype = args, res
        self.lib = lib

    def unop(self, n):
        return ['?', 'post++', 'post--', '++', '--', '&', '*', '+', '-', '~', '!', 'real',
                'imag', 'ext', 'await'][self.lib.clang_getCursorUnaryOperatorKind(n)]

    def initializer(self, n):
        c = self.lib.clang_Cursor_getVarDeclInitializer(n)
        from clang.cindex import conf
        if c is None or conf.lib.clang_Cursor_isNull(c) or c.kind.is_invalid():
            return None
        c._tu = n._tu
        return c

    def evaluate(self, n):
        """('int', value) or ('float', value) if clang can work the node out, else None."""
        r = self.lib.clang_Cursor_Evaluate(n)
        if not r:
            return None
        try:
            kind = self.lib.clang_EvalResult_getKind(r)
            if kind == 1:
                if self.lib.clang_EvalResult_isUnsignedInt(r):
                    return 'int', self.lib.clang_EvalResult_getAsUnsigned(r)
                return 'int', self.lib.clang_EvalResult_getAsLongLong(r)
            if kind == 2:
                return 'float', self.lib.clang_EvalResult_getAsDouble(r)
            return None
        finally:
            self.lib.clang_EvalResult_dispose(r)

    # ---- source text
    def text(self, n):
        return self.src[n.extent.start.offset:n.extent.end.offset].decode('utf-8', 'replace')

    def word_at(self, off):
        m = re.compile(rb'[A-Za-z_]\w*').match(self.src, off)
        return m.group().decode() if m else ''

    def in_main(self, n):
        f = n.location.file
        return f is not None and f.name == self.path

    # ---- macros that stand for one constant
    def _macros(self):
        """Object-like macros whose value may keep its name: nothing in the body may depend
        on how large a structure is, because Calico C lays structures out differently."""
        bodies = {}
        for c in self.tu.cursor.get_children():
            if c.kind != K.MACRO_DEFINITION or not self.in_main(c):
                continue
            a, b = c.extent.start.offset, c.extent.end.offset
            text = self.src[a:b]
            name = c.spelling.encode()
            if not text.startswith(name) or text[len(name):len(name) + 1] == b'(':
                continue
            body = re.sub(rb'/\*.*?\*/', b' ', text[len(name):], flags=re.S)
            if body.lstrip().startswith(b'{'):
                continue        # a list of values (OPFLG_INITIALIZER), not one constant
            bodies[c.spelling] = body.decode('utf-8', 'replace')
        bad = {n for n, b in bodies.items() if re.search(r'sizeof|offsetof', b)}
        changed = True
        while changed:
            changed = False
            for n, b in bodies.items():
                if n not in bad and (set(re.findall(r'[A-Za-z_]\w*', b)) & bad
                                     or re.search(r'\bSZ_', b)):
                    bad.add(n)
                    changed = True
        self.constants = {n for n, b in bodies.items() if n not in bad and b.strip()}
        self.layout_macros = bad

    # ---- which original file a place belongs to
    def _sections(self):
        stack, marks = ['sqlite3.c'], [(0, 'sqlite3.c')]
        # Only at the start of a line: printf.c holds '***** End of script *****'.
        for m in re.finditer(rb'^/\*{5,} (Begin file|End of) (\S+) \*+/', self.src, re.M):
            if m[1] == b'Begin file':
                stack.append(m[2].decode())
            elif len(stack) > 1:
                stack.pop()
            marks.append((m.end(), stack[-1]))
        self.mark_pos = [p for p, _ in marks]
        self.mark_file = [f for _, f in marks]

    def file_of(self, offset):
        return self.mark_file[bisect.bisect_right(self.mark_pos, offset) - 1]

    # ---- text the preprocessor left out, and comments
    def _skipped(self):
        class Range(ctypes.Structure):
            _fields_ = [('ptr', ctypes.c_void_p * 2), ('begin', ctypes.c_uint),
                        ('end', ctypes.c_uint)]

        class List(ctypes.Structure):
            _fields_ = [('count', ctypes.c_uint), ('ranges', ctypes.POINTER(cindex.SourceRange))]
        lib = self.lib
        lib.clang_getSkippedRanges.argtypes = [TranslationUnit, cindex.File]
        lib.clang_getSkippedRanges.restype = ctypes.POINTER(List)
        lib.clang_disposeSourceRangeList.argtypes = [ctypes.POINTER(List)]
        r = lib.clang_getSkippedRanges(self.tu, self.tu.get_file(self.path))
        spans = []
        for i in range(r.contents.count):
            x = r.contents.ranges[i]
            spans.append((x.start.offset, x.end.offset))
        lib.clang_disposeSourceRangeList(r)
        self.skipped = sorted(spans)

    def comments(self, a, b):
        """Comments between two offsets, without the ones in text that isn't compiled.
        Returns (offset, [lines]); an empty list of lines stands for a blank line."""
        if b <= a:
            return []
        buf = bytearray(self.src[a:b])
        i = bisect.bisect_left(self.skipped, (a, 0))
        for s, e in self.skipped[max(i - 1, 0):]:
            if s >= b:
                break
            s, e = max(s, a), min(e, b)
            for j in range(s - a, e - a):
                if buf[j] != 10:
                    buf[j] = 32
        out = []
        text = bytes(buf).decode('utf-8', 'replace')
        for m in re.finditer(r'/\*(.*?)\*/|\n[ \t]*(?=\n)', text, re.S):
            if m[1] is None:
                out.append((a + m.start(), []))
                continue
            lines = [re.sub(r'^\s*\*\*? ?', '', x).rstrip() for x in m[1].split('\n')]
            while lines and not lines[0].strip():
                lines.pop(0)
            while lines and not lines[-1].strip():
                lines.pop()
            if lines and lines[0].startswith('*****'):
                continue
            if lines:
                out.append((a + m.start(), lines))
        return out

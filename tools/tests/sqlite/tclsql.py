#!/usr/bin/env python3
"""Enough of Tcl to take the SQL statements out of the original's test/*.test files.

No Tcl is installed here and none is needed: this reads a test file, carries out the parts that
decide which SQL runs (variables, loops, procs, if, ifcapable, expr, strings and lists) and
collects every statement handed to execsql, catchsql, db eval, do_execsql_test and friends.
Nothing is executed on the database, so whatever needs a result, a file or a test command is
"unresolved": that command is skipped and counted with its reason. Fidelity to the original
test is not the aim: the statements are only compared between CalicOS and the yardstick.

extract(path) returns (items, skipped). An item is
    ('S', connection, sql, [bind values])   ('N',) a new database   ('O',) close and open again
The test files are read only. Nothing of them is kept in the repository.
"""
import collections, random, re, sqlite3


class Unresolved(Exception):
    pass


class Break(Exception):
    pass


class Continue(Exception):
    pass


class Return(Exception):
    def __init__(self, value=''):
        self.value = value


class Stop(Exception):
    """finish_test, or the file's budget is used up."""


# ---------------------------------------------------------------- reading a script

ESC = {'a': '\a', 'b': '\b', 'f': '\f', 'n': '\n', 'r': '\r', 't': '\t', 'v': '\v'}


def backslash(s, i):
    """s[i] is a backslash. Returns (text, next position)."""
    if i + 1 >= len(s):
        return '\\', i + 1
    c = s[i + 1]
    if c == '\n':
        j = i + 2
        while j < len(s) and s[j] in ' \t':
            j += 1
        return ' ', j
    if c in ESC:
        return ESC[c], i + 2
    m = re.compile(r'x([0-9a-fA-F]{1,2})|u([0-9a-fA-F]{1,4})|([0-7]{1,3})').match(s, i + 1)
    if m:
        if m[3]:
            return chr(int(m[3], 8) & 255), m.end()
        n = int(m[1] or m[2], 16)
        return chr(n).encode('utf-8', 'surrogatepass').decode('latin-1'), m.end()
    return c, i + 2


def match_brace(s, i):
    depth, n = 0, len(s)
    while i < n:
        c = s[i]
        if c == '\\':
            i += 2
            continue
        if c == '{':
            depth += 1
        elif c == '}':
            depth -= 1
            if not depth:
                return i
        i += 1
    raise Unresolved('unbalanced braces')


def braced(s):
    return re.sub(r'\\\n[ \t]*', ' ', s)


def match_bracket(s, i):
    """s[i] is '['. The position of its ']'."""
    j, n = i + 1, len(s)
    start = True
    while j < n:
        c = s[j]
        if c == ']':
            return j
        if c == '\\':
            j += 2
            start = False
            continue
        if c == '[':
            j = match_bracket(s, j) + 1
            start = False
            continue
        if c == '{' and s[j - 1] in ' \t\n[;':
            j = match_brace(s, j) + 1
            start = False
            continue
        if c == '"' and s[j - 1] in ' \t\n[;':
            j += 1
            while j < n and s[j] != '"':
                if s[j] == '\\':
                    j += 1
                elif s[j] == '[':
                    j = match_bracket(s, j)
                j += 1
        elif c == '#' and start:
            while j < n and s[j] != '\n':
                j += 1
            continue
        start = c in '\n;' or (start and c in ' \t')
        j += 1
    raise Unresolved('unbalanced brackets')


def parts_of(s, i, stop):
    """A word's pieces from s[i]: text, ('$', name, index parts) and ('[', script). stop is the
    set of characters that end it."""
    out, text, n = [], [], len(s)

    def flush():
        if text:
            out.append(''.join(text))
            text.clear()
    while i < n:
        c = s[i]
        if c in stop:
            break
        if c == '\\':
            if i + 1 < n and s[i + 1] == '\n' and ' ' in stop:
                break
            t, i = backslash(s, i)
            text.append(t)
        elif c == '[':
            j = match_bracket(s, i)
            flush()
            out.append(('[', s[i + 1:j]))
            i = j + 1
        elif c == '$':
            m = re.compile(r'\{([^}]*)\}|((?:\w|::)+)').match(s, i + 1)
            if not m:
                text.append('$')
                i += 1
                continue
            flush()
            i = m.end()
            index = None
            if m[2] and i < n and s[i] == '(':
                index, i = parts_of(s, i + 1, ')')
                i += 1
            out.append(('$', m[1] if m[1] is not None else m[2], index))
        else:
            text.append(c)
            i += 1
    flush()
    return out, i


CACHE = {}


def parse(script):
    """[command, ...]; a command is [(kind, value), ...] with kind 'b' braced, 'w' pieces,
    'x' a {*} word."""
    got = CACHE.get(script)
    if got is not None:
        return got
    cmds, i, n = [], 0, len(script)
    while i < n:
        c = script[i]
        if c in ' \t\n;\r':
            i += 1
            continue
        if c == '\\' and script[i + 1:i + 2] == '\n':
            i += 2
            continue
        if c == '#':
            while i < n and script[i] != '\n':
                i += 2 if script[i] == '\\' else 1
            continue
        words = []
        while i < n and script[i] not in '\n;':
            c = script[i]
            if c in ' \t\r':
                i += 1
                continue
            if c == '\\' and script[i + 1:i + 2] == '\n':
                i += 2
                continue
            expand = script.startswith('{*}', i) and script[i + 3:i + 4] not in ('', ' ', '\n')
            if expand:
                i += 3
                c = script[i]
            if c == '{':
                j = match_brace(script, i)
                word = ('b', braced(script[i + 1:j]))
                i = j + 1
            elif c == '"':
                p, i = parts_of(script, i + 1, '"')
                i += 1
                word = ('w', p)
            else:
                p, i = parts_of(script, i, ' \t\n;\r')
                word = ('w', p)
            words.append(('x', word) if expand else word)
        if words:
            cmds.append(words)
    if len(script) < 20000:
        CACHE[script] = cmds
    return cmds


def split_list(s):
    out, i, n = [], 0, len(s)
    while i < n:
        if s[i] in ' \t\n\r':
            i += 1
            continue
        if s[i] == '{':
            j = match_brace(s, i)
            out.append(braced(s[i + 1:j]))
            i = j + 1
            continue
        quote = s[i] == '"'
        if quote:
            i += 1
        t = []
        while i < n and not (s[i] == '"' if quote else s[i] in ' \t\n\r'):
            if s[i] == '\\':
                x, i = backslash(s, i)
                t.append(x)
            else:
                t.append(s[i])
                i += 1
        i += quote
        out.append(''.join(t))
    return out


def quote_item(x):
    if x and not re.search(r'[\s{}\[\]$";\\]', x):
        return x
    depth = 0
    for c in x:
        depth += (c == '{') - (c == '}')
        if depth < 0:
            break
    if not depth and not x.endswith('\\'):
        return '{%s}' % x
    return re.sub(r'([\s{}\[\]$";\\])', r'\\\1', x)


def make_list(items):
    return ' '.join(quote_item(x) for x in items)


def number(x):
    x = x.strip()
    if len(x) > 400:
        return None
    if re.fullmatch(r'[-+]?\d+', x):
        return int(x.lstrip('+'), 10)
    if re.fullmatch(r'[-+]?0x[0-9a-fA-F]+', x):
        return int(x, 16)
    if re.fullmatch(r'[-+]?(\d+\.?\d*([eE][-+]?\d+)?|\.\d+([eE][-+]?\d+)?)', x):
        return float(x)
    return None


def text_of(v):
    if isinstance(v, bool):
        return '1' if v else '0'
    if isinstance(v, float):
        return repr(v)
    return str(v)


def truth(x):
    v = number(x) if isinstance(x, str) else x
    if v is None:
        low = x.strip().lower()
        if low in ('true', 'yes', 'on'):
            return True
        if low in ('false', 'no', 'off'):
            return False
        raise Unresolved('not a truth value')
    return v != 0


# ---------------------------------------------------------------- what our build leaves out

LACKS = set('''altertable vtab wal json json1 utf16 deserialize trace progress auth authorization
    lookaside incrblob gettable get_table complete tclvar compileoption_diags compile_option
    shared_cache deprecated load_ext load_extension mmap fts1 fts2 fts3 fts4 fts5 rtree icu
    session rbu geopoly stat4 preupdate snapshot memdebug threadsafe threadsafe1 threadsafe2
    mathlib crashtest memorymanage atomicwrite default_autovacuum cursorhints hiddencolumns
    offset_sql_func columnmetadata column_metadata unlock_notify update_delete_limit
    explain_comments uri_00_error enable_persist_wal dbstat_vtab dbpage_vtab bytecode_vtab
    zipfile stmtvtab regexp like_match_blobs_off ssl carray normalize soundex'''.split())

FILE_NAMES = {'test.db': 'C:/Temp/F.db', './test.db': 'C:/Temp/F.db',
              'test2.db': 'C:/Temp/Two.db', './test2.db': 'C:/Temp/Two.db'}


# ---------------------------------------------------------------- expressions

TOKEN = re.compile(r'\s*(?:(0x[0-9a-fA-F]+|\d+\.?\d*(?:[eE][-+]?\d+)?|\.\d+(?:[eE][-+]?\d+)?)|'
                   r'(\*\*|<<|>>|<=|>=|==|!=|&&|\|\||[-+*/%<>!~&|^?:(),])|([A-Za-z_]\w*)|(.))', re.S)

LEVELS = (('||',), ('&&',), ('|',), ('^',), ('&',), ('==', '!=', 'eq', 'ne', 'in', 'ni'),
          ('<', '>', '<=', '>='), ('<<', '>>'), ('+', '-'), ('*', '/', '%'), ('**',))


class Expr:
    def __init__(self, interp, s):
        self.it, self.s, self.i, self.tok = interp, s, 0, None
        self.advance()

    def advance(self):
        s, i = self.s, self.i
        while i < len(s) and (s[i] in ' \t\n\r' or s.startswith('\\\n', i)):
            i += 2 if s[i] == '\\' else 1
        if i >= len(s):
            self.tok, self.i = None, i
            return
        c = s[i]
        if c == '$' or c == '[':
            if c == '[':
                j = match_bracket(s, i)
                part, j = ('[', s[i + 1:j]), j + 1
            else:
                p, j = parts_of(s[:], i, ' \t\n\r+-*/%<>=!&|^?:),')
                part = p[0]
                j = i + 1 + len(part[1]) if part[2] is None else j
            self.tok, self.i = ('v', part), j
            return
        if c == '"':
            p, j = parts_of(s, i + 1, '"')
            self.tok, self.i = ('q', p), j + 1
            return
        if c == '{':
            j = match_brace(s, i)
            self.tok, self.i = ('s', s[i + 1:j]), j + 1
            return
        m = TOKEN.match(s, i)
        self.i = m.end()
        if m[1]:
            self.tok = ('n', number(m[1]))
        elif m[2]:
            self.tok = ('o', m[2])
        elif m[3]:
            self.tok = ('o', m[3]) if m[3] in ('eq', 'ne', 'in', 'ni') else ('f', m[3])
        else:
            raise Unresolved('expr')

    def is_op(self, *ops):
        return self.tok and self.tok[0] == 'o' and self.tok[1] in ops

    def value(self):
        v = self.ternary()
        if self.tok:
            raise Unresolved('expr')
        return v

    def ternary(self):
        v = self.binary(0)
        if self.is_op('?'):
            self.advance()
            a = self.ternary()
            if not self.is_op(':'):
                raise Unresolved('expr')
            self.advance()
            b = self.ternary()
            return a if truth(v) else b
        return v

    def binary(self, level):
        if level == len(LEVELS):
            return self.unary()
        v = self.binary(level + 1)
        while self.is_op(*LEVELS[level]):
            op = self.tok[1]
            self.advance()
            w = self.binary(level + 1)
            v = self.apply(op, v, w)
        return v

    def apply(self, op, a, b):
        if op in ('eq', 'ne'):
            return (text_of(a) == text_of(b)) == (op == 'eq')
        if op in ('in', 'ni'):
            return (text_of(a) in split_list(text_of(b))) == (op == 'in')
        x = number(a) if isinstance(a, str) else a
        y = number(b) if isinstance(b, str) else b
        if x is None or y is None:
            if op in ('==', '!=', '<', '>', '<=', '>='):
                x, y = text_of(a), text_of(b)
            else:
                raise Unresolved('expr on text')
        try:
            if op in ('<<', '**') and abs(y) > 80:
                raise Unresolved('expr too large')
            if op == '/':
                return x // y if isinstance(x, int) and isinstance(y, int) else x / y
            r = {'||': lambda: truth(x) or truth(y), '&&': lambda: truth(x) and truth(y),
                 '|': lambda: x | y, '^': lambda: x ^ y, '&': lambda: x & y,
                 '==': lambda: x == y, '!=': lambda: x != y, '<': lambda: x < y,
                 '>': lambda: x > y, '<=': lambda: x <= y, '>=': lambda: x >= y,
                 '<<': lambda: x << y, '>>': lambda: x >> y, '+': lambda: x + y,
                 '-': lambda: x - y, '*': lambda: x * y, '%': lambda: x % y,
                 '**': lambda: x ** y}[op]()
        except (TypeError, ZeroDivisionError, ValueError, OverflowError):
            raise Unresolved('expr')
        return r

    def unary(self):
        t = self.tok
        if t is None:
            raise Unresolved('expr')
        if self.is_op('-', '+', '!', '~'):
            self.advance()
            v = self.unary()
            n = number(v) if isinstance(v, str) else v
            if t[1] == '!':
                return not truth(v)
            if n is None or (t[1] == '~' and not isinstance(n, int)):
                raise Unresolved('expr')
            return -n if t[1] == '-' else ~n if t[1] == '~' else n
        if self.is_op('('):
            self.advance()
            v = self.ternary()
            if not self.is_op(')'):
                raise Unresolved('expr')
            self.advance()
            return v
        self.advance()
        if t[0] == 'n':
            return t[1]
        if t[0] == 's':
            return t[1]
        if t[0] == 'v':
            return self.it.piece(t[1])
        if t[0] == 'q':
            return self.it.join(t[1])
        if t[0] == 'f':
            name = t[1]
            if name.lower() in ('true', 'false', 'yes', 'no', 'on', 'off'):
                return truth(name)
            if not self.is_op('('):
                raise Unresolved('expr word')
            self.advance()
            args = []
            while not self.is_op(')'):
                args.append(self.ternary())
                if self.is_op(','):
                    self.advance()
            self.advance()
            nums = [number(a) if isinstance(a, str) else a for a in args]
            funcs = {'rand': self.it.random.random, 'int': int, 'wide': int, 'entier': int, 'double': float, 'abs': abs,
                     'round': round, 'max': max, 'min': min, 'pow': lambda a, b: float(a) ** b,
                     'sqrt': lambda a: a ** 0.5}
            if name not in funcs or None in nums:
                raise Unresolved('expr function %s' % name)
            try:
                return funcs[name](*nums)
            except (TypeError, ValueError, OverflowError):
                raise Unresolved('expr')
        raise Unresolved('expr')


# ---------------------------------------------------------------- the interpreter

SQLWORDS = re.compile(r'\b(execsql2?|catchsql|do_execsql_test|do_catchsql_test|db2? +eval)\b')


class Interp:
    def __init__(self):
        self.globals = {'testdir': '.', 'argv0': 'x'}
        self.frames = [self.globals]
        self.links = [set()]
        self.procs = {}
        self.random = random.Random(1)
        self.items = []
        self.skipped = collections.Counter()
        self.conns = {'db': 0}
        self.closed, self.deleted, self.budget, self.depth = False, False, 60000, 0

    # ------------------------------------------------ variables
    def frame(self, name):
        if name.startswith('::'):
            return self.globals, name[2:]
        if name in self.links[-1]:
            return self.globals, name
        return self.frames[-1], name

    def get(self, name, index=None):
        f, name = self.frame(name)
        key = name if index is None else '%s(%s)' % (name, index)
        if key not in f:
            raise Unresolved('Tcl variable')
        return f[key]

    def set_(self, name, value):
        if len(value) > 300000:
            raise Unresolved('value too large')
        f, name = self.frame(name)
        f[name] = value

    def unset(self, name):
        f, name = self.frame(name)
        f.pop(name, None)

    # ------------------------------------------------ substitution
    def piece(self, p):
        if isinstance(p, str):
            return p
        if p[0] == '$':
            return self.get(p[1], None if p[2] is None else self.join(p[2]))
        return self.script(p[1], nested=True)

    def join(self, parts):
        if len(parts) == 1:
            return self.piece(parts[0])
        out = ''.join(self.piece(p) for p in parts)
        if len(out) > 300000:
            raise Unresolved('value too large')
        return out

    def word(self, w):
        return w[1] if w[0] == 'b' else self.join(w[1])

    # ------------------------------------------------ running
    def script(self, text, nested=False):
        """nested: inside [ ], where a failure is the caller's failure."""
        self.depth += 1
        if self.depth > 60:
            self.depth -= 1
            raise Unresolved('too deep')
        result = ''
        try:
            for cmd in parse(text):
                self.budget -= 1
                if self.budget < 0 or len(self.items) > 3000:
                    raise Stop()
                try:
                    result = self.command(cmd)
                except Unresolved as x:
                    self.forget(cmd)
                    if nested:
                        raise
                    result = ''
                    self.lost = str(x)
        finally:
            self.depth -= 1
        return result

    def forget(self, cmd):
        try:
            if len(cmd) > 1 and self.word(cmd[0]) in ('set', 'append', 'lappend', 'incr'):
                self.unset(self.word(cmd[1]))
        except Unresolved:
            pass

    def lose(self, text, why):
        """SQL that will not be run: count the commands in it that would have."""
        n = len(SQLWORDS.findall(text))
        if n:
            self.skipped[why] += n

    def command(self, cmd):
        words = []
        try:
            for w in cmd:
                if w[0] == 'x':
                    words += split_list(self.word(w[1]))
                else:
                    words.append(self.word(w))
        except Unresolved as x:
            for w in cmd:
                if w[0] == 'b':
                    self.lose(w[1], 'argument of a command: %s' % x)
            head = cmd[0][1] if cmd[0][0] == 'b' else ''.join(p for p in cmd[0][1] if isinstance(p, str))
            if head in ('execsql', 'catchsql', 'do_execsql_test', 'do_catchsql_test', 'execsql2') \
                    or (head in ('db', 'db2') and len(cmd) > 1 and cmd[1] == ('w', ['eval'])):
                self.skipped[str(x)] += 1
            raise
        if not words:
            return ''
        name, args = words[0], words[1:]
        if name.startswith('::'):
            name = name[2:]
        if name in self.procs and name not in OVERRIDE:
            return self.call(name, args)
        f = getattr(self, 'c_' + name, None)
        if f:
            try:
                return f(*args)
            except (TypeError, IndexError, ValueError, KeyError, re.error, OverflowError):
                raise Unresolved('command %s' % name)
        if name in self.conns:
            return self.dbcmd(name, args)
        for a in args:
            if len(a) > 10:
                self.lose(a, 'argument of an unknown command')
        raise Unresolved('command %s' % name)

    def call(self, name, args):
        params, body = self.procs[name]
        frame, rest = {}, list(args)
        for i, p in enumerate(params):
            p = split_list(p)
            if p[0] == 'args' and i == len(params) - 1:
                frame['args'] = make_list(rest)
                rest = []
            elif rest:
                frame[p[0]] = rest.pop(0)
            elif len(p) > 1:
                frame[p[0]] = p[1]
            else:
                raise Unresolved('proc arguments')
        if rest:
            raise Unresolved('proc arguments')
        self.frames.append(frame)
        self.links.append(set())
        try:
            self.script(body)
        except Return as r:
            return r.value
        finally:
            self.frames.pop()
            self.links.pop()
        raise Unresolved('result of a proc')

    # ------------------------------------------------ SQL
    def sql(self, text, conn='db'):
        if conn not in self.conns:
            self.skipped['connection that is not ours'] += 1
            return
        c = self.conns[conn]
        if c is None:
            self.skipped['connection to another file'] += 1
            return
        for one in split_sql(text):
            names = []
            one = parameters(one, names)
            values = []
            for n in names[:30]:
                try:
                    v = self.get(n)
                except Unresolved:
                    v = None
                values.append(v)
            self.items.append(('S', c, one, values))

    def dbcmd(self, db, args):
        sub = args[0]
        if sub in ('eval', 'one', 'onecolumn', 'exists'):
            rest = [a for a in args[1:] if not a.startswith('-')]
            self.sql(rest[0], db)
            if len(rest) > 1:
                self.lose(rest[-1], 'script run for each row')
            raise Unresolved('result of SQL')
        if sub == 'transaction':
            self.sql('BEGIN', db)
            try:
                self.script(args[-1])
            finally:
                self.sql('COMMIT', db)
            return ''
        if sub == 'close':
            if db == 'db':
                self.closed = True
            return ''
        if sub in ('last_insert_rowid', 'changes', 'total_changes', 'errorcode', 'status', 'version'):
            raise Unresolved('result of the database command')
        return ''

    def c_sqlite3(self, db, file='', *opts):
        self.conns[db] = None
        same = file in ('test.db', './test.db')
        if db == 'db':
            self.conns[db] = 0
            if self.deleted and same:
                self.items.append(('N',))
                self.deleted = False
            elif self.closed and same:
                self.items.append(('O',))
            elif not same:                      # :memory: or another file: a fresh database
                self.items.append(('N',))
            self.closed = False
        elif same:
            self.conns[db] = 1
        return ''

    def c_reset_db(self):
        self.items.append(('N',))
        self.conns = {'db': 0}
        self.closed = self.deleted = False

    def c_forcedelete(self, *files):
        if 'test.db' in files:
            self.deleted = True
        return ''

    c_delete_file = c_forcedelete

    def c_file(self, sub, *args):
        if sub == 'delete':
            return self.c_forcedelete(*args)
        raise Unresolved('command file')

    def c_execsql(self, text, db='db'):
        self.sql(text, db)
        raise Unresolved('result of SQL')

    c_execsql2 = c_catchsql = c_execsql

    def c_do_execsql_test(self, *args):
        args = list(args)
        db = 'db'
        if args[0] == '-db':
            db, args = args[1], args[2:]
        self.sql(args[1], db)
        return ''

    c_do_catchsql_test = c_do_timed_execsql_test = c_do_execsql_sync_test = c_do_execsql_test
    c_do_realnum_test = c_do_execsql_test

    def c_do_eqp_test(self, *args):
        self.skipped['EXPLAIN QUERY PLAN test (step 15; every statement compares its plan)'] += 1
        a = [x for x in args if x != '-db']
        self.sql(a[1])

    def c_do_select_tests(self, *args):
        for x in split_list(args[-1])[1::3]:
            self.sql(x)

    c_do_createtable_tests = c_do_update_tests = c_do_delete_tests = c_do_select_tests

    def c_do_test(self, name, script, *expected):
        self.script(script)
        return ''

    def c_integrity_check(self, name, db='db'):
        self.sql('PRAGMA integrity_check', db)

    # ------------------------------------------------ the language
    def c_set(self, name, *value):
        if value:
            self.set_(name, value[0])
            return value[0]
        m = re.fullmatch(r'(.*?)\((.*)\)', name, re.S)
        return self.get(m[1], m[2]) if m else self.get(name)

    def c_unset(self, *names):
        for n in names:
            if not n.startswith('-'):
                self.unset(n)
        return ''

    def c_incr(self, name, by='1'):
        f, n = self.frame(name)
        v = str(int(f.get(n, '0')) + int(by))
        f[n] = v
        return v

    def c_append(self, name, *values):
        f, n = self.frame(name)
        v = f.get(n, '') + ''.join(values)
        self.set_(name, v)
        return v

    def c_lappend(self, name, *values):
        f, n = self.frame(name)
        v = f.get(n, '')
        v = v + ' ' + make_list(values) if v and values else v or make_list(values)
        self.set_(name, v)
        return v

    def c_expr(self, *args):
        return text_of(Expr(self, ' '.join(args)).value())

    def cond(self, s):
        return truth(Expr(self, s).value())

    def c_if(self, *args):
        a = list(args)
        try:
            while True:
                test = self.cond(a.pop(0))
                if a and a[0] == 'then':
                    a.pop(0)
                body = a.pop(0)
                if test:
                    return self.script(body)
                if not a:
                    return ''
                if a[0] == 'elseif':
                    a.pop(0)
                    continue
                return self.script(a[-1])
        except Unresolved:
            for x in args:
                self.lose(x, 'condition of an if')
            raise

    def c_for(self, start, test, step, body):
        self.script(start)
        try:
            for i in range(1500):
                if not self.cond(test):
                    return ''
                try:
                    self.script(body)
                except Continue:
                    pass
                except Break:
                    return ''
                self.script(step)
        except Unresolved:
            self.lose(body, 'condition of a loop')
            raise
        self.skipped['loop cut off after 1500 rounds'] += 1
        return ''

    def c_while(self, test, body):
        return self.c_for('', test, '', body)

    def c_foreach(self, *args):
        body = args[-1]
        try:
            pairs = [(split_list(args[i]), split_list(args[i + 1])) for i in range(0, len(args) - 1, 2)]
        except Unresolved:
            self.lose(body, 'list of a foreach')
            raise
        rounds = max((len(v) + len(n) - 1) // len(n) for n, v in pairs)
        for r in range(min(rounds, 1500)):
            for names, values in pairs:
                for i, n in enumerate(names):
                    k = r * len(names) + i
                    self.set_(n, values[k] if k < len(values) else '')
            try:
                self.script(body)
            except Continue:
                pass
            except Break:
                break
        return ''

    def c_break(self):
        raise Break()

    def c_continue(self):
        raise Continue()

    def c_return(self, *a):
        raise Return(a[-1] if a else '')

    def c_proc(self, name, params, body):
        self.procs[name.lstrip(':')] = (split_list(params), body)
        return ''

    def c_global(self, *names):
        self.links[-1].update(names)
        return ''

    def c_variable(self, name, *value):
        self.links[-1].add(name)
        if value:
            self.set_(name, value[0])
        return ''

    def c_catch(self, script, var=None, *a):
        try:
            self.script(script)
        except (Return, Break, Continue):
            pass
        if var:
            self.unset(var)
        raise Unresolved('result of catch')

    def c_eval(self, *args):
        return self.script(' '.join(args))

    def c_uplevel(self, *args):
        a = list(args)
        if len(a) > 1 and re.fullmatch(r'#?\d+', a[0]):
            a.pop(0)
        frames, links = self.frames, self.links
        if len(frames) > 1:
            self.frames, self.links = frames[:-1], links[:-1]
        try:
            return self.script(' '.join(a))
        finally:
            self.frames, self.links = frames, links

    def c_ifcapable(self, expr, body, *rest):
        e = re.sub(r'[A-Za-z_]\w*', lambda m: '0' if m[0].lower() in LACKS else '1', expr)
        if self.cond(e):
            return self.script(body)
        self.lose(body, 'ifcapable: a feature we leave out')
        if len(rest) > 1:
            return self.script(rest[1])
        return ''

    def c_capable(self, expr):
        return self.c_expr(re.sub(r'[A-Za-z_]\w*', lambda m: '0' if m[0].lower() in LACKS else '1', expr))

    def c_finish_test(self):
        raise Stop()

    def c_source(self, *a):
        return ''

    def c_list(self, *a):
        return make_list(a)

    def c_concat(self, *a):
        return ' '.join(x.strip() for x in a if x.strip())

    def c_llength(self, x):
        return str(len(split_list(x)))

    def index(self, i, n):
        m = re.fullmatch(r'(end|\d+)(?:([-+])(\d+))?', i.strip())
        if not m:
            raise Unresolved('index')
        v = n - 1 if m[1] == 'end' else int(m[1])
        if m[2]:
            v += int(m[3]) if m[2] == '+' else -int(m[3])
        return v

    def c_lindex(self, x, *i):
        for one in i:
            v = split_list(x)
            k = self.index(one, len(v))
            x = v[k] if 0 <= k < len(v) else ''
        return x

    def c_lrange(self, x, a, b):
        v = split_list(x)
        return make_list(v[max(0, self.index(a, len(v))):self.index(b, len(v)) + 1])

    def c_lsort(self, *a):
        v = split_list(a[-1])
        opts = a[:-1]
        if any(o not in ('-integer', '-real', '-decreasing', '-increasing', '-unique') for o in opts):
            raise Unresolved('lsort')
        if '-unique' in opts:
            v = list(set(v))
        key = int if '-integer' in opts else float if '-real' in opts else str
        return make_list(sorted(v, key=key, reverse='-decreasing' in opts))

    def c_lreverse(self, x):
        return make_list(split_list(x)[::-1])

    def c_lsearch(self, *a):
        if len(a) == 2:
            v = split_list(a[0])
            return str(v.index(a[1]) if a[1] in v else -1)
        raise Unresolved('lsearch')

    def c_linsert(self, x, i, *a):
        v = split_list(x)
        k = len(v) if i == 'end' else self.index(i, len(v))
        v[k:k] = a
        return make_list(v)

    def c_join(self, x, sep=' '):
        out = sep.join(split_list(x))
        if len(out) > 300000:
            raise Unresolved('value too large')
        return out

    def c_split(self, x, chars=' \t\n'):
        return make_list(re.split('[%s]' % re.escape(chars), x) if chars else list(x))

    def c_array(self, sub, name, *a):
        f, n = self.frame(name)
        if sub == 'set':
            v = split_list(a[0])
            for k in range(0, len(v) - 1, 2):
                f['%s(%s)' % (n, v[k])] = v[k + 1]
            return ''
        keys = [k[len(n) + 1:-1] for k in f if k.startswith(n + '(')]
        if sub == 'names':
            return make_list(keys)
        if sub == 'size':
            return str(len(keys))
        if sub == 'unset':
            for k in keys:
                del f['%s(%s)' % (n, k)]
            return ''
        raise Unresolved('array')

    def c_info(self, sub, name, *a):
        if sub == 'exists':
            f, n = self.frame(name)
            return '1' if n in f else '0'
        if sub in ('commands', 'procs'):
            return name if name in self.procs else ''
        raise Unresolved('info')

    def c_string(self, sub, *a):
        if sub == 'repeat':
            if len(a[0]) * int(a[1]) > 300000:
                raise Unresolved('value too large')
            return a[0] * int(a[1])
        if sub == 'length':
            return str(len(a[0]))
        if sub == 'range':
            return a[0][max(0, self.index(a[1], len(a[0]))):self.index(a[2], len(a[0])) + 1]
        if sub == 'index':
            k = self.index(a[1], len(a[0]))
            return a[0][k] if 0 <= k < len(a[0]) else ''
        if sub == 'toupper' and len(a) == 1:
            return a[0].upper()
        if sub == 'tolower' and len(a) == 1:
            return a[0].lower()
        if sub in ('trim', 'trimleft', 'trimright'):
            f = {'trim': str.strip, 'trimleft': str.lstrip, 'trimright': str.rstrip}[sub]
            return f(a[0], *a[1:2])
        if sub == 'map':
            pairs = split_list(a[-2])
            s, i, out = a[-1], 0, []
            while i < len(s):
                for k in range(0, len(pairs), 2):
                    if pairs[k] and s.startswith(pairs[k], i):
                        out.append(pairs[k + 1])
                        i += len(pairs[k])
                        break
                else:
                    out.append(s[i])
                    i += 1
            return ''.join(out)
        if sub == 'compare':
            return str((a[-2] > a[-1]) - (a[-2] < a[-1]))
        if sub == 'equal':
            return '1' if a[-2] == a[-1] else '0'
        if sub == 'first':
            return str(a[1].find(a[0]))
        raise Unresolved('string %s' % sub)

    def c_format(self, fmt, *a):
        a = list(a)

        def one(m):
            if m[0] == '%%':
                return '%'
            flags, conv = m[1].replace('l', ''), m[2]
            if '*' in flags:
                flags = flags.replace('*', str(int(a.pop(0))), 1)
            v = a.pop(0)
            if len(flags.strip('-+ 0#.')) > 6 or any(int(x) > 100000 for x in re.findall(r'\d+', flags)):
                raise Unresolved('format')
            if conv in 'diouxXc':
                v = int(number(v))
                if conv in 'iu':
                    conv = 'd'
            elif conv in 'eEfgG':
                v = float(number(v))
            return ('%' + flags + conv) % v
        return re.sub(r'%%|%([-+ #0-9.*l]*)([a-zA-Z])', one, fmt)

    def c_subst(self, *a):
        flags, text = set(), a[-1]
        for f in a[:-1]:                        # Tcl takes them shortened
            full = next((x for x in ('-nocommands', '-novariables', '-nobackslashes')
                         if len(f) > 3 and x.startswith(f)), None)
            if full is None:
                raise Unresolved('subst')
            flags.add(full)
        p, _ = parts_of(text, 0, '')
        out = []
        for x in p:
            if not isinstance(x, str) and x[0] == '[' and '-nocommands' in flags:
                out.append('[%s]' % x[1])
            elif not isinstance(x, str) and x[0] == '$' and '-novariables' in flags:
                out.append('$' + x[1])
            else:
                out.append(self.piece(x))
        return ''.join(out)

    def c_switch(self, *a):
        a = list(a)
        while a[0] in ('-exact', '--', '-glob'):
            a.pop(0)
        v = a.pop(0)
        pairs = split_list(a[0]) if len(a) == 1 else a
        for k in range(0, len(pairs), 2):
            if pairs[k] == v or pairs[k] == 'default':
                while pairs[k + 1] == '-':
                    k += 2
                return self.script(pairs[k + 1])
        return ''


# procs of the tester that a test file may define again: ours is what is wanted
OVERRIDE = {'do_execsql_test', 'do_catchsql_test', 'execsql', 'catchsql', 'do_test', 'reset_db',
            'do_eqp_test'}


def split_sql(text):
    """One statement at a time (a trigger's body stays whole)."""
    out, start, i = [], 0, 0
    if len(text) > 100000:
        return [text]
    while True:
        i = text.find(';', i)
        if i < 0:
            break
        i += 1
        try:
            done = sqlite3.complete_statement(text[start:i])
        except (ValueError, sqlite3.Error):
            return [text]
        if done:
            out.append(text[start:i])
            start = i
    out.append(text[start:])
    return [x.strip() for x in out if re.sub(r'--[^\n]*|/\*.*?(\*/|$)|[\s;]', '', x, flags=re.S)]


LEXEME = re.compile(r"'(?:[^']|'')*'?|\"(?:[^\"]|\"\")*\"?|`[^`]*`?|\[[^\]]*\]?|--[^\n]*|/\*.*?(?:\*/|$)|"
                    r"[$@:](?:::)?[A-Za-z_]\w*(?:::\w+)*(?:\([^)]*\))?|\?\d*|[A-Za-z_0-9]+|.", re.S)


def parameters(sql, names):
    """Tcl's forms of a parameter ($::x, $a(1)) become plain ones: our build leaves those out.
    names collects the variables, in the order of their first appearance."""
    seen, out = {}, []
    for m in LEXEME.finditer(sql):
        t = m[0]
        if len(t) > 1 and t[0] in '$@:':
            var = t[1:].lstrip(':')
            plain = t[0] + re.sub(r'\W+', '_', var).strip('_')
            if plain not in seen:
                seen[plain] = var
                names.append(var)
            t = plain
        elif t[0] == '?':
            names.append('?')
        out.append(t)
    return ''.join(out)


def extract(path):
    it = Interp()
    text = open(path, 'rb').read().decode('latin-1')
    try:
        cmds = parse(text)
    except Unresolved:
        it.skipped['the file cannot be read'] += 1
        return [], it.skipped
    try:
        for cmd in cmds:
            try:
                it.command(cmd)
            except Unresolved:
                it.forget(cmd)
            except (Break, Continue, Return):
                pass
    except Stop:
        if it.budget < 0 or len(it.items) > 3000:
            it.skipped['file cut off: too long'] += 1
    except RecursionError:
        it.skipped['file cut off: recursion'] += 1
    return it.items, it.skipped

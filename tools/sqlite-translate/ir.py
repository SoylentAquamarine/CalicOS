"""The Calico C trees the converter builds, how they are written, and how they are read back.

An expression is a tuple:
  ('num', text) ('chr', text) ('str', text) ('name', name)
  ('bin', op, left, right)   ('asg', op, left, right)
  ('un', op, x)              op: ! ~ - * & ++ --
  ('post', op, x)            op: ++ --
  ('call', function, [args]) ('idx', array, index)  ('mem', object, '.' or '->', member)
  ('cast', x, type)          ('sizeof', type)       ('offset', 'CClass.member')

A statement is a tuple:
  ('decl', type, name, dims, init or None)   type is the whole text before the name
  ('fnptr', noreg, return type, name, parameter text, dims)
  ('expr', e) ('if', c, then, else or None) ('while', c, body) ('dowhile', body, c)
  ('for', init, cond, step, body)  init/step: lists of expressions
  ('switch', e, body) ('case', e) ('default',) ('break',) ('continue',) ('goto', label)
  ('label', name) ('return', e or None) ('block', body) ('empty',) ('comment', text)

The check (converter rule 1): after a function is written, its text is read back here with
Calico C's own order of binding (PrsExp.HC, CInit.HC) and the trees must be equal to the ones
it was written from. A comparison that is a bare operand of a comparison is refused, because
Calico C reads 5<i<10 as a range. A cast or "->" that would change how far a ++ or -- steps is
refused too (retype_hazard).
"""
import re

# Smaller binds tighter. From CompilerA.HH (PREC_*) and CInit.HC (binary_ops).
LEVEL = {'<<': 3, '>>': 3, '*': 4, '/': 4, '%': 4, '&': 5, '^': 6, '|': 7, '+': 8, '-': 8,
         '<': 9, '>': 9, '<=': 9, '>=': 9, '==': 10, '!=': 10, '&&': 11, '||': 13}
ASSIGN = 14
ASSIGN_OPS = ('=', '<<=', '>>=', '*=', '/=', '%=', '&=', '|=', '^=', '+=', '-=')
COMPARE = ('<', '>', '<=', '>=', '==', '!=')
UNARY, POSTFIX = 2, 1


def level(e):
    k = e[0]
    if k == 'bin':
        return LEVEL[e[1]]
    if k == 'asg':
        return ASSIGN
    if k == 'un':
        return UNARY
    if k == 'num' and e[1].startswith('-'):
        return UNARY
    return 0


def _clear(parent, child, right):
    """May the child go without brackets for a reader? (Calico C's own need is checked apart.)"""
    if child[0] != 'bin':
        return True
    c, p = child[1], parent[1]
    arith = ('*', '/', '%', '+', '-')
    if c in ('*', '/', '%') and p in ('+', '-') + COMPARE:
        return True
    if c in ('+', '-') and p in COMPARE:
        return True
    if c in arith + COMPARE and p in ('&&', '||'):
        return True
    same = (('+', '-'), ('*', '/', '%'), ('&',), ('|',), ('&&',), ('||',))
    return not right and any(c in s and p in s for s in same)


def show(e, limit=ASSIGN):
    """Text of an expression. limit: the loosest level that needs no brackets here."""
    k = e[0]
    if k in ('num', 'chr', 'str', 'name'):
        s = e[1]
    elif k == 'sizeof':
        s = 'sizeof(%s)' % e[1]
    elif k == 'offset':
        s = 'offset(%s)' % e[1]
    elif k == 'bin':
        op, l, r = e[1], e[2], e[3]
        p = LEVEL[op]
        parts = []
        for child, right in ((l, False), (r, True)):
            need = level(child) > (p - 1 if right else p)
            if child[0] == 'bin' and op in COMPARE and child[1] in COMPARE:
                need = True
            if not need and child[0] in ('bin', 'asg') and not _clear(e, child, right):
                need = True
            t = show(child, ASSIGN)
            parts.append('(%s)' % t if need else t)
        sp = '' if op in ('*', '/', '%') else ' '
        s = parts[0] + sp + op + sp + parts[1]
    elif k == 'asg':
        s = '%s %s %s' % (show(e[2], UNARY), e[1], show(e[3], ASSIGN))
    elif k == 'un':
        op, x = e[1], e[2]
        if op in ('++', '--'):
            # ++*p would be read as *(++p): anything but a plain place gets brackets.
            s = op + show(x, POSTFIX)
        else:
            s = show(x, UNARY)
            if s.startswith(op[-1]) and op in ('-', '&') or op == '-' and s.startswith('-'):
                s = '(%s)' % s
            s = op + s
    elif k == 'post':
        s = show(e[2], POSTFIX) + e[1]
    elif k == 'call':
        s = _head(e[1]) + '(' + ','.join(show(a) for a in e[2]) + ')'
    elif k == 'idx':
        s = _head(e[1]) + '[' + show(e[2]) + ']'
    elif k == 'mem':
        s = _head(e[1]) + e[2] + e[3]
    elif k == 'cast':
        s = _head(e[1]) + '(' + e[2] + ')'
    else:
        raise ValueError(k)
    return '(%s)' % s if level(e) > limit else s


def _head(e):
    """The thing a ( [ . -> follows. After x++ nothing may follow without brackets."""
    s = show(e, ASSIGN)
    if e[0] == 'post' or e[0] == 'un' and e[1] in ('++', '--') or level(e) > POSTFIX:
        return '(%s)' % s
    return s


# ---- what a cast or "->" must not follow

def retype_hazard(x, arrow=False):
    """May a postfix cast (or "->") stand directly after x? Both put their class on the last
    instruction of x (PrsExp.HC). ++ and -- take their step from it, so *(p++)(I32 *) moves an
    I64 pointer by 4 and (++p)->a moves by 1. A load through p++ is joined with the step into
    one instruction (OptPass012.HC, IC_DEREF_PP), so (*pp++)->a moves by the structure's size.
    A cast around v[i]+=1 even crashes the compiler. "->" after an assignment is harmless.
    Measured by tools/tests/sqlite/CastStep.HC."""
    k = x[0]
    if k == 'post' or k == 'un' and x[1] in ('++', '--'):
        return True
    if k == 'asg':
        return not arrow
    return k == 'un' and x[1] == '*' and x[2][0] == 'post' or k == 'idx' and x[1][0] == 'post'


def find_hazard(x):
    """The first cast or "->" in statements or trees that retype_hazard refuses, or None."""
    if isinstance(x, tuple) and x:
        if x[0] == 'cast' and retype_hazard(x[1]) or \
                x[0] == 'mem' and x[2] == '->' and retype_hazard(x[1], True):
            return x
    if isinstance(x, (tuple, list)):
        for y in x:
            found = find_hazard(y)
            if found:
                return found
    return None


# ---- writing statements

def declaration(st):
    if st[0] == 'fnptr':
        _, noreg, ret, name, params, dims = st
        return '%s%s (*%s%s)(%s)' % (ret, ' noreg' if noreg else '', name, dims, params)
    _, typ, name, dims, init = st
    s = typ + ('' if typ.endswith('*') else ' ') + name + dims
    if init is not None:
        s += ' = ' + show(init)
    return s


def wrap_line(line, width=100):
    """Break a long line after a comma, && or ||, outside strings."""
    if len(line) <= width:
        return [line]
    best, i, quote = 0, 0, ''
    while i < min(len(line), width):
        c = line[i]
        if quote:
            if c == '\\':
                i += 1
            elif c == quote:
                quote = ''
        elif c in '"\'':
            quote = c
        elif line.startswith(('&& ', '|| '), i):
            best = i + 2
        elif c == ',' and i > width // 3:
            best = i + 1
        i += 1
    ind = len(line) - len(line.lstrip())
    if best <= ind + 8:
        return [line]
    rest = ' ' * (ind + 4) + line[best:].lstrip()
    return [line[:best].rstrip()] + wrap_line(rest, width)


def write(body, ind, out):
    pad = '  ' * ind
    for st in body:
        k = st[0]
        if k == 'comment':
            if st[1] == '':
                if out and out[-1] != '' and not out[-1].endswith('{'):
                    out.append('')
            elif st[1].startswith('\x01'):      # trailing comment of the line before
                if out and out[-1]:
                    out[-1] += '  //' + st[1][1:]
                else:
                    out.append(pad + '//' + st[1][1:])
            else:
                out.append(pad + '//' + st[1])
            continue
        add = lambda t: out.extend(wrap_line(pad + t))
        if k in ('decl', 'fnptr'):
            add(declaration(st) + ';')
        elif k == 'expr':
            add(show(st[1]) + ';')
        elif k == 'if':
            add('if (%s) {' % show(st[1]))
            while True:
                write(st[2], ind + 1, out)
                other = st[3]
                if other is None:
                    break
                real = [x for x in other if x[0] != 'comment']
                if len(real) == 1 and real[0][0] == 'if':
                    for x in other:
                        if x[0] == 'comment' and x[1]:
                            write([x], ind + 1, out)
                    st = real[0]
                    add('} else if (%s) {' % show(st[1]))
                    continue
                add('} else {')
                write(other, ind + 1, out)
                break
            add('}')
        elif k == 'while':
            add('while (%s) {' % show(st[1]))
            write(st[2], ind + 1, out)
            add('}')
        elif k == 'dowhile':
            add('do {')
            write(st[1], ind + 1, out)
            add('} while (%s);' % show(st[2]))
        elif k == 'for':
            add('for (%s; %s; %s) {' % (','.join(show(x) for x in st[1]),
                                        '' if st[2] is None else show(st[2]),
                                        ','.join(show(x) for x in st[3])))
            write(st[4], ind + 1, out)
            add('}')
        elif k == 'switch':
            add('switch (%s) {' % show(st[1]))
            write(st[2], ind + 1, out)
            add('}')
        elif k == 'case':
            out.append('  ' * max(ind - 0, 0) + 'case %s:' % show(st[1]))
        elif k == 'default':
            out.append(pad + 'default:')
        elif k in ('break', 'continue'):
            add(k + ';')
        elif k == 'goto':
            add('goto %s;' % st[1])
        elif k == 'label':
            out.append('%s:' % st[1])
        elif k == 'return':
            add('return;' if st[1] is None else 'return %s;' % show(st[1]))
        elif k == 'block':
            add('{')
            write(st[1], ind + 1, out)
            add('}')
        elif k == 'empty':
            add(';')
        else:
            raise ValueError(k)
    return out


def strip(body):
    """The statements without comments, for comparing."""
    out = []
    for st in body:
        if st[0] == 'comment':
            continue
        k = st[0]
        if k == 'fnptr':
            st = st[:4] + (st[4].replace(' ', ''),) + st[5:]
        if k == 'if':
            st = (k, st[1], strip(st[2]), None if st[3] is None else strip(st[3]))
        elif k in ('while', 'switch'):
            st = (k, st[1], strip(st[2]))
        elif k == 'dowhile':
            st = (k, strip(st[1]), st[2])
        elif k == 'for':
            st = (k, st[1], st[2], st[3], strip(st[4]))
        elif k == 'block':
            st = (k, strip(st[1]))
        out.append(st)
    return out


# ---- reading back

TOKEN = re.compile(r'''
   (?P<ws>\s+|//[^\n]*)
 | (?P<str>"(?:\\.|[^"\\])*")
 | (?P<chr>'(?:\\.|[^'\\])*')
 | (?P<num>0x[0-9A-Fa-f]+|\d+\.\d+|\d+)
 | (?P<name>[A-Za-z_]\w*)
 | (?P<op><<=|>>=|\.\.\.|->|\+\+|--|<<|>>|<=|>=|==|!=|&&|\|\||\+=|-=|\*=|/=|%=|&=|\|=|\^=
        |[-+*/%&|^~!<>=(){}\[\];:,.?])
''', re.X)


class ReadError(Exception):
    pass


class Reader:
    def __init__(self, text, types):
        self.toks = []
        pos = 0
        while pos < len(text):
            m = TOKEN.match(text, pos)
            if not m:
                raise ReadError('bad character %r' % text[pos:pos + 20])
            pos = m.end()
            if m.lastgroup != 'ws':
                self.toks.append((m.lastgroup, m.group()))
        self.toks.append(('end', ''))
        self.i = 0
        self.types = types

    @property
    def tok(self):
        return self.toks[self.i][1]

    def next(self):
        t = self.toks[self.i]
        self.i += 1
        return t

    def want(self, s):
        if self.tok != s:
            raise ReadError('expected %s, found %s near %s' % (
                s, self.tok, ' '.join(t for _, t in self.toks[max(self.i - 8, 0):self.i + 4])))
        self.i += 1

    def type_text(self):
        t = self.next()[1]
        stars = ''
        while self.tok == '*':
            self.i += 1
            stars += '*'
        return t + (' ' + stars if stars else '')

    def expr(self, limit=ASSIGN):
        left, paren = self.term()
        while True:
            op = self.tok
            if op in ASSIGN_OPS and limit >= ASSIGN:
                self.i += 1
                if not (left[0] in ('name', 'mem', 'idx') or left[0] == 'un' and left[1] == '*'):
                    raise ReadError('invalid lval')
                left, paren = ('asg', op, left, self.expr(ASSIGN)), False
                continue
            p = LEVEL.get(op)
            if p is None or p > limit:
                return left
            if op in COMPARE and left[0] == 'bin' and left[1] in COMPARE and not paren:
                raise ReadError('chained comparison')
            self.i += 1
            right = self.expr(p - 1)
            if op in COMPARE and right[0] == 'bin' and right[1] in COMPARE:
                if self.toks[self.i - 1][1] != ')':
                    raise ReadError('chained comparison')
            left, paren = ('bin', op, left, right), False

    def term(self):
        """A unary expression; also says whether it was in brackets."""
        op = self.tok
        if op in ('!', '~', '-', '*', '&'):
            self.i += 1
            x = self.term()[0]
            return ('un', op, x), False
        if op in ('++', '--'):
            self.i += 1
            # Calico C applies the prefix form to the first place it meets, before an
            # outer * or &: only a name, or something in brackets, may follow.
            if self.tok in ('!', '~', '-', '*', '&', '++', '--'):
                raise ReadError('prefix %s on a unary expression' % op)
            x = self.term()[0]
            return ('un', op, x), False
        kind, t = self.next()
        paren = False
        if t == '(':
            e = self.expr()
            self.want(')')
            paren = True
        elif t == 'sizeof':
            self.want('(')
            e = ('sizeof', self.type_text())
            self.want(')')
        elif t == 'offset':
            self.want('(')
            s = self.next()[1]
            while self.tok == '.':
                self.i += 1
                s += '.' + self.next()[1]
            self.want(')')
            e = ('offset', s)
        elif kind in ('num', 'chr', 'str', 'name'):
            e = (kind, t)
        else:
            raise ReadError('unexpected %s' % t)
        while True:
            t = self.tok
            if t == '(':
                self.i += 1
                if self.tok in self.types:          # postfix cast
                    e = ('cast', e, self.type_text())
                    self.want(')')
                else:
                    args = []
                    while self.tok != ')':
                        args.append(self.expr())
                        if self.tok != ')':
                            self.want(',')
                    self.i += 1
                    e = ('call', e, args)
            elif t == '[':
                self.i += 1
                e = ('idx', e, self.expr())
                self.want(']')
            elif t in ('.', '->'):
                self.i += 1
                e = ('mem', e, t, self.next()[1])
            elif t in ('++', '--'):
                self.i += 1
                e = ('post', t, e)
                if self.tok in ('(', '[', '.', '->', '++', '--'):
                    raise ReadError('something after a postfix %s' % t)
                return e, False
            else:
                return e, paren
            paren = False

    # ---- statements
    def block(self):
        self.want('{')
        out = []
        while self.tok != '}':
            out.append(self.stmt())
        self.i += 1
        return out

    def simple_list(self, end):
        out = []
        while self.tok != end:
            out.append(self.expr())
            if self.tok != end:
                self.want(',')
        self.i += 1
        return out

    def decl(self):
        typ = self.type_text()
        noreg = self.tok == 'noreg'
        if noreg:
            self.i += 1
        if self.tok == '(' and self.toks[self.i + 1][1] == '*':
            self.i += 2
            name = self.next()[1]
            dims = ''
            while self.tok == '[':
                self.i += 1
                dims += '[%s]' % self.next()[1]
                self.want(']')
            self.want(')')
            self.want('(')
            depth, params = 1, []
            while depth:
                t = self.next()[1]
                depth += (t == '(') - (t == ')')
                params.append(t)
            st = ('fnptr', noreg, typ, name, ''.join(params[:-1]).replace(' ', ''), dims)
        else:
            name = self.next()[1]
            dims = ''
            while self.tok == '[':
                self.i += 1
                dims += '[%s]' % self.next()[1]
                self.want(']')
            init = None
            if self.tok == '=':
                self.i += 1
                init = self.expr()
            st = ('decl', typ + (' noreg' if noreg else ''), name, dims, init)
        self.want(';')
        return st

    def stmt(self):
        t = self.tok
        if t in self.types and self.toks[self.i + 1][1] != '.':
            return self.decl()
        if t == '{':
            return ('block', self.block())
        if t == ';':
            self.i += 1
            return ('empty',)
        kind = self.toks[self.i][0]
        if kind == 'name' and self.toks[self.i + 1][1] == ':' and t != 'default':
            self.i += 2
            return ('label', t)
        if t == 'if':
            self.i += 1
            self.want('(')
            c = self.expr()
            self.want(')')
            then = self.block()
            other = None
            if self.tok == 'else':
                self.i += 1
                other = [self.stmt()] if self.tok == 'if' else self.block()
            return ('if', c, then, other)
        if t == 'while':
            self.i += 1
            self.want('(')
            c = self.expr()
            self.want(')')
            return ('while', c, self.block())
        if t == 'do':
            self.i += 1
            body = self.block()
            self.want('while')
            self.want('(')
            c = self.expr()
            self.want(')')
            self.want(';')
            return ('dowhile', body, c)
        if t == 'for':
            self.i += 1
            self.want('(')
            init = self.simple_list(';')
            c = None if self.tok == ';' else self.expr()
            self.want(';')
            step = self.simple_list(')')
            return ('for', init, c, step, self.block())
        if t == 'switch':
            self.i += 1
            self.want('(')
            c = self.expr()
            self.want(')')
            return ('switch', c, self.block())
        if t == 'case':
            self.i += 1
            e = self.expr()
            self.want(':')
            return ('case', e)
        if t == 'default':
            self.i += 1
            self.want(':')
            return ('default',)
        if t in ('break', 'continue'):
            self.i += 1
            self.want(';')
            return (t,)
        if t == 'goto':
            self.i += 1
            name = self.next()[1]
            self.want(';')
            return ('goto', name)
        if t == 'return':
            self.i += 1
            e = None if self.tok == ';' else self.expr()
            self.want(';')
            return ('return', e)
        if t.startswith('"') or t.startswith("'"):
            raise ReadError('a statement that starts with a string would print it')
        e = self.expr()
        self.want(';')
        return ('expr', e)


def check_body(text, body, types):
    """Read the text of a function's body back and compare. Returns None or what differs."""
    try:
        got = Reader(text, types).block()
    except (ReadError, IndexError) as x:
        return str(x)
    a, b = strip(body), got
    if a == b:
        bad = find_hazard(a)
        if bad:
            return 'a cast or -> would change the step of ++ or --: ' + show(bad)
        return None
    return _difference(a, b)


def _difference(a, b):
    if isinstance(a, (list, tuple)) and isinstance(b, (list, tuple)) and len(a) == len(b):
        for x, y in zip(a, b):
            if x != y:
                return _difference(x, y)
    return 'wrote %r, read %r' % (a, b)

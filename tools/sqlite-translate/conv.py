"""One C function (or initialiser) -> Calico C trees (ir.py). The rules are those of
docs/SQLITE-CALICO-C.md section 3.

The invariant everything rests on: the 64-bit value of every converted expression equals the
value C gives it (sign or zero extended for its C type). Where Calico C would break that, a
mask or SqI32() is written. Ranges (neg, bits) keep those away where they can't matter.
"""
import os, re
import struct

from clang.cindex import CursorKind as K, BinaryOperator as BO

import ir
import types_ as ty
from cfront import Unsupported

WRAPPERS = (K.PAREN_EXPR, K.UNEXPOSED_EXPR)
BINOPS = {BO.Mul: '*', BO.Div: '/', BO.Rem: '%', BO.Add: '+', BO.Sub: '-', BO.Shl: '<<',
          BO.Shr: '>>', BO.LT: '<', BO.GT: '>', BO.LE: '<=', BO.GE: '>=', BO.EQ: '==',
          BO.NE: '!=', BO.And: '&', BO.Xor: '^', BO.Or: '|', BO.LAnd: '&&', BO.LOr: '||',
          BO.Assign: '=', BO.MulAssign: '*=', BO.DivAssign: '/=', BO.RemAssign: '%=',
          BO.AddAssign: '+=', BO.SubAssign: '-=', BO.ShlAssign: '<<=', BO.ShrAssign: '>>=',
          BO.AndAssign: '&=', BO.XorAssign: '^=', BO.OrAssign: '|=', BO.Comma: ','}
RANK = {'I8': 4, 'U8': 5, 'I16': 6, 'U16': 7, 'I32': 8, 'U32': 9, 'I64': 10, 'P': 10,
        'U64': 11, 'F64': 14}
UNSIGNED = ('U8', 'U16', 'U32', 'U64')
# Words Calico C keeps for itself (OpCodes.DD), and names CalicOS has that would get in the way.
# The functions a program enters the database by: runtime/Api.HC wraps each.
API = set(re.findall(r'\bsqi_(sqlite3_\w+)', open(os.path.join(
    os.path.dirname(os.path.abspath(__file__)), 'runtime', 'Api.HC')).read()))

RESERVED = set('''include define union catch class try if else for while extern _extern return
 sizeof _intern do asm goto exe break switch start end case default public offset import
 _import ifdef ifndef ifaot ifjit endif assert reg noreg lastclass no_warn help_index help_file
 static lock defined interrupt haserrcode argpop noargpop continue U0 I0 U8 I8 U16 I16 U32 I32
 U64 I64 F64 Bool TRUE FALSE argc argv throw'''.split()) - {'NULL'}
LIBC = {'memcpy': 'SqMemCpy', 'memmove': 'SqMemMove', 'memset': 'SqMemSet', 'memcmp': 'SqMemCmp',
        'strlen': 'SqStrLen', 'strcmp': 'SqStrCmp', 'strncmp': 'SqStrNCmp',
        'strchr': 'SqStrChr', 'strrchr': 'SqStrRChr', 'strcspn': 'SqStrCSpn',
        'strspn': 'SqStrSpn', 'printf': 'SqPrintf', 'SqAssert': 'SqAssert',
        'SqInterrupted': 'SqInterrupted', 'SqBreathe': 'SqBreathe',
        'malloc': 'SqMalloc', 'free': 'SqFree', 'realloc': 'SqRealloc', 'fabs': 'SqFAbs',
        '__builtin_signbit': 'SqSignBit',
        # only in the original's debugging output, which --asserts brings in
        'fprintf': 'SqFPrintf', 'fflush': 'SqFFlush', 'abort': 'SqAbort'}


def num(v):
    """An integer constant as a tree (negative ones as the printer's reader will see them)."""
    if v == -(1 << 63):
        return ('bin', '-', ('un', '-', ('num', '0x7FFFFFFFFFFFFFFF')), ('num', '1'))
    if v < 0:
        return ('un', '-', num(-v))
    return ('num', str(v) if v < 1000000 else '0x%X' % v)


class E:
    """A converted expression: the Calico C tree, its C type, the class Calico C gives it,
    and its range: neg (can be below zero), bits (fits in this many)."""

    def __init__(self, node, t, cls, neg=None, bits=None, const=None, place=None, width=None):
        self.node, self.t, self.cls = node, t, cls
        if neg is None:
            neg, bits = type_range(t)
        self.neg, self.bits, self.const = neg, bits, const
        self.place, self.width = place, width     # 'mem' or 'reg' for something assignable
        self.widened = False
        self.array = None       # the element type, if the tree is the bare name of an array

    def copy(self, **kw):
        e = E(self.node, self.t, self.cls, self.neg, self.bits, self.const, self.place,
              self.width)
        e.__dict__.update(kw)
        return e


def type_range(t):
    if t[0] == 'int':
        return t[2], 8 * t[1]
    if t[0] == 'float':
        return True, 64
    return False, 63


def fits(t, neg, bits):
    """Is every value of that range a value of integer type t?"""
    if t[1] == 8:
        return True
    w = 8 * t[1]
    if t[2]:
        return bits <= w if neg else bits < w
    return not neg and bits <= w


def small(e):
    """Never negative and below 2^63: signed and unsigned operations agree on it."""
    return not e.neg and e.bits <= 63


def maxcls(a, b):
    return a if RANK[a] >= RANK[b] else b


def promote(t):
    if t[0] == 'int' and t[1] < 4:
        return ty.INT
    return t


def usual(a, b):
    """C's usual arithmetic conversions."""
    if 'float' in (a[0], b[0]):
        return ty.FLOAT
    a, b = promote(a), promote(b)
    if a[2] == b[2]:
        return a if a[1] >= b[1] else b
    u, s = (a, b) if not a[2] else (b, a)
    return u if u[1] >= s[1] else s


def chr_text(c):
    special = {39: "'\\''", 92: "'\\\\'", 36: "'$$'", 10: "'\\n'", 13: "'\\r'", 9: "'\\t'",
               0: "'\\0'"}
    if c in special:
        return special[c]
    if 32 <= c < 127:
        return "'%c'" % c
    return None


def str_bytes(spelling):
    """The bytes of a C string literal as clang spells it."""
    if not spelling.startswith('"'):
        raise Unsupported('wide string')
    s, out, i = spelling[1:-1], bytearray(), 0
    simple = {'n': 10, 't': 9, 'r': 13, '"': 34, '\\': 92, "'": 39, 'a': 7, 'b': 8, 'f': 12,
              'v': 11, '?': 63, 'e': 27}
    while i < len(s):
        c = s[i]
        if c != '\\':
            out += c.encode()
            i += 1
        elif s[i + 1] in simple:
            out.append(simple[s[i + 1]])
            i += 2
        elif s[i + 1] == 'x':
            m = re.compile(r'[0-9A-Fa-f]+').match(s, i + 2)
            out.append(int(m[0], 16) & 255)
            i = m.end()
        else:
            m = re.compile(r'[0-7]{1,3}').match(s, i + 1)
            if not m:
                raise Unsupported('escape in string')
            out.append(int(m[0], 8) & 255)
            i = m.end()
    return bytes(out)


def str_text(b):
    out = []
    for c in b:
        if c == 34:
            out.append('\\"')
        elif c == 92:
            out.append('\\\\')
        elif c == 36:
            out.append('$$')
        elif c in (10, 9, 13):
            out.append({10: '\\n', 9: '\\t', 13: '\\r'}[c])
        elif 32 <= c < 127:
            out.append(chr(c))
        else:
            out.append('\\x%02X' % c)
    return '"%s"' % ''.join(out)


def calico_value(node, unit):
    """A constant tree worked out with the sizes Calico C's classes have."""
    k = node[0]
    types = unit.types
    if k == 'num':
        return int(node[1], 0)
    if k == 'name':
        return unit.constants[node[1]]
    if k == 'sizeof':
        t = node[1]
        if t.endswith('*'):
            return 8
        if t in types.names:
            return types.layout(types.names[t])[1]
        return int(t[1:]) // 8
    if k == 'offset':
        return types.offset(node[1])
    if k == 'un' and node[1] == '-':
        return -calico_value(node[2], unit)
    if k == 'call' and node[1][1] in ('SqU64', 'SqI64', 'SqI32'):
        return calico_value(node[2][0], unit)
    if k == 'bin':
        a, b = calico_value(node[2], unit), calico_value(node[3], unit)
        ops = {'+': lambda: a + b, '-': lambda: a - b, '*': lambda: a * b,
               '/': lambda: a // b, '<<': lambda: a << b, '>>': lambda: a >> b,
               '&': lambda: a & b, '|': lambda: a | b}
        if node[1] in ops:
            return ops[node[1]]()
    raise Unsupported('constant that depends on structure sizes: %r' % (node,))


class Unit:
    """What all converted functions together need declared."""

    def __init__(self, front, types):
        self.front, self.types = front, types
        types.dim_hook = self.dimension
        self.resized = {}       # declaration -> (size in C, size here)
        self.constants = {}     # macro name -> value
        self.globals = {}       # Calico name -> VarDecl cursor (file scope or static local)
        self.functions = {}     # Calico name -> FUNCTION_DECL cursor
        self.extra_globals = []  # static locals: (name, cursor)
        self.defined = {}       # name -> definition cursor of every function
        for c in front.tu.cursor.get_children():
            if c.kind == K.FUNCTION_DECL and c.is_definition() and front.in_main(c):
                self.defined[c.spelling] = c
        self.global_names = {c.spelling for c in front.tu.cursor.get_children()
                             if c.kind in (K.VAR_DECL, K.FUNCTION_DECL)}

    def rename(self, name):
        if name in API:
            return 'sqi_' + name        # the public name is runtime/Api.HC's
        if name.startswith('TK_'):
            return 'SQ' + name
        return name + '_' if name in RESERVED else name

    def dimension(self, decl):
        """The length of an array whose size is written with structure sizes, worked out
        with Calico C's sizes: clang's figure is C's. None for every other array."""
        text = self.front.text(decl).split('=')[0]
        m = re.search(r'\[.*\]', text, re.S)
        if not m or not (re.search(r'sizeof|offsetof|\bSZ_', m[0])
                         or set(re.findall(r'\w+', m[0])) & self.front.layout_macros):
            return None
        size = [c for c in decl.get_children() if c.kind.is_expression()]
        if not size:
            raise Unsupported('array size that cannot be seen')
        f = Func(self, decl)
        f.pre = []
        n = calico_value(f.value(size[0]).node, self)
        c_size = decl.type.get_canonical().get_array_size()
        if c_size != n:
            self.resized[decl.spelling] = (c_size, n)
        return n

    def function(self, decl):
        name = decl.spelling
        if name in LIBC:
            return LIBC[name]
        if name.startswith('__builtin'):
            raise Unsupported('builtin ' + name)
        d = self.defined.get(name, decl)
        if not self.front.in_main(d):
            raise Unsupported('library function ' + name)
        out = self.rename(name)
        self.functions[out] = d
        return out


class Local:
    def __init__(self, decl, t, param, scope):
        self.decl, self.t, self.param, self.scope = decl, t, param, scope
        self.addressed = False
        self.modified = False
        self.static = False
        self.name = None
        self.declared = False
        self.noreg = False
        self.exact = None       # declared with exactly this type
        self.regtype = None


class Func:
    def __init__(self, unit, cursor):
        self.u, self.fr, self.ty = unit, unit.front, unit.types
        self.cursor = cursor
        self.name = unit.rename(cursor.spelling)
        self.locals = {}        # cursor hash -> Local
        self.pre = None         # statements that must run before the current expression
        self.temps = []         # declarations of helper variables
        self.used_names = set()
        self.extra_cases = None  # case labels met inside blocks of the current switch
        self.case_labels = 0
        self.pos = 0
        self.labels = 0
        self.loops = []         # how 'continue' is written in the loops around

    # ------------------------------------------------------------------ small helpers
    def kids(self, n):
        return list(n.get_children())

    def strip(self, n):
        """Past brackets and the implicit casts that change nothing."""
        while n.kind in WRAPPERS:
            c = self.kids(n)
            if len(c) != 1:
                break
            if n.kind == K.UNEXPOSED_EXPR and \
                    n.type.get_canonical().kind != c[0].type.get_canonical().kind:
                break
            n = c[0]
        return n

    def strip_all(self, n):
        while n.kind in WRAPPERS:
            c = self.kids(n)
            if len(c) != 1:
                break
            n = c[0]
        return n

    def ctype(self, n):
        return self.ty.of(n.type)

    def opname(self, n):
        return BINOPS[n.binary_operator]

    # ------------------------------------------------------------------ locals
    def collect(self):
        """Every parameter and local, how it is used, and the name it gets."""
        order, params = [], list(self.cursor.get_arguments())
        body = [c for c in self.kids(self.cursor) if c.kind == K.COMPOUND_STMT][-1]
        whole = (self.cursor.extent.start.offset, self.cursor.extent.end.offset)
        refs = set()

        def add(d, scope, param):
            t = self.ty.of_decl(d, self.name, d.spelling)
            if param and t[0] == 'arr':
                t = ('ptr', t[1])
            if param and t[0] == 'fn':
                t = ('ptr', t)
            x = Local(d, t, param, scope)
            self.locals[d.hash] = x
            order.append(x)

        for i, p in enumerate(params):
            add(p, whole, True)

        def walk(n, scope):
            k = n.kind
            if k == K.COMPOUND_STMT:
                a, b = n.extent.start.offset, n.extent.end.offset
                scope = (a, b) if b > a else whole
            elif k == K.VAR_DECL:
                add(n, scope, False)
                if n.storage_class.name == 'STATIC':
                    self.locals[n.hash].static = True
            elif k == K.DECL_REF_EXPR and n.referenced is not None \
                    and n.referenced.kind in (K.FUNCTION_DECL, K.VAR_DECL) \
                    and n.referenced.hash not in self.locals:
                refs.add(n.spelling)
            elif k == K.UNARY_OPERATOR:
                op = self.fr.unop(n)
                if op in ('&', '++', '--', 'post++', 'post--'):
                    self._mark(self.kids(n)[0], op == '&')
            elif k == K.COMPOUND_ASSIGNMENT_OPERATOR:
                self._mark(self.kids(n)[0], False)
            for c in n.get_children():
                walk(c, scope)

        walk(body, whole)
        groups = {}             # name -> [(type key, [scopes])]
        for x in order:
            narrow = x.t[0] == 'int' and x.t[1] < 8
            if x.param:
                x.noreg = narrow and x.modified and not (x.t[2] and x.t[1] == 4)
                x.exact = True
            elif x.t[0] != 'int':
                x.exact = True
            elif x.addressed:
                x.exact = True
            elif narrow and x.modified and not (x.t[2] and x.t[1] == 4):
                x.exact = x.noreg = True
            else:
                x.exact = x.t[1] == 8
                if not x.exact:
                    x.regtype = ty.I64
            base = self.u.rename(x.decl.spelling or 'p%d' % len(groups))
            key = (x.t if x.exact else ('reg',), x.noreg, x.static)
            name, i = base, 1
            while True:
                if name in refs or name in self.ty.names or name in self.u.constants:
                    pass
                elif name not in groups:
                    groups[name] = (key, [x.scope])
                    x.name = name
                    break
                else:
                    k2, scopes = groups[name]
                    a, b = x.scope
                    if k2 == key and not x.static and \
                            all(b <= c or a >= d for c, d in scopes):
                        scopes.append(x.scope)
                        x.name = name
                        x.shared = True
                        break
                i += 1
                name = '%s%d' % (base, i) if i > 1 else base
        # Same name, same type: declared once.
        first = {}
        for x in order:
            x.first = first.setdefault(x.name, x)
        self.used_names = set(groups) | refs
        return order

    def _mark(self, n, address):
        n = self.strip(n)
        if n.kind == K.DECL_REF_EXPR and n.referenced is not None:
            x = self.locals.get(n.referenced.hash)
            if x:
                if address:
                    x.addressed = True
                else:
                    x.modified = True

    def temp(self, t, name=None):
        i = len(self.temps) + 1
        name = 'sq_t%d' % i
        if t[0] == 'int':
            d = self.ty.declare(ty.U64 if t == ty.U64 else ty.I64, name)
            cls = 'U64' if t == ty.U64 else 'I64'
        elif t[0] in ('float', 'ptr', 'rec'):
            d = self.ty.declare(t, name)
            cls = 'P' if t[0] == 'rec' else self.ty.cls(t)
        else:
            raise Unsupported('helper variable of type ' + t[0])
        self.temps.append(d)
        return E(('name', name), t, cls, place='mem' if t[0] != 'int' else 'mem')

    def assign_temp(self, t, e):
        x = self.temp(t)
        self.pre.append(('expr', ('asg', '=', x.node, e.node)))
        return E(x.node, t, x.cls, e.neg, e.bits)

    def capture(self, fn):
        """Run fn with a fresh list for the statements it needs first."""
        old, self.pre = self.pre, []
        try:
            r = fn()
            return r, self.pre
        finally:
            self.pre = old

    # ------------------------------------------------------------------ conversions
    def mask(self, e, bits_):
        m = (1 << bits_) - 1
        return E(('bin', '&', e.node, ('num', '0x' + 'F' * (bits_ // 4)
                                        if bits_ % 4 == 0 else '0x%X' % m)),
                 e.t, maxcls(e.cls, 'I64'), False, bits_)

    def const(self, v, t):
        if v < 0:
            neg, bits_ = True, (-v - 1).bit_length() + 1
        else:
            neg, bits_ = False, v.bit_length()
        return E(num(v), t, 'U64' if v >= 1 << 63 else 'I64', neg, bits_, const=v)

    def fconst(self, v):
        if v == v and abs(v) != float('inf') and v == int(v) and abs(v) < 2 ** 53 and not (v == 0 and str(v).startswith('-')):
            node = ('num', '%d.0' % abs(v))
            if v < 0:
                node = ('un', '-', node)
        else:
            bits_ = struct.unpack('<Q', struct.pack('<d', v))[0]
            node = ('call', ('name', 'SqF'), [('num', '0x%016X' % bits_)])
        return E(node, ty.FLOAT, 'F64', const=v)

    def conv(self, e, d):
        """The value of e converted to C type d."""
        s = e.t
        if d[0] == 'void' or d[0] in ('rec', 'arr', 'fn'):
            return e.copy(t=d)
        if d[0] == 'float':
            if s[0] == 'float':
                return e.copy(t=d)
            if e.const is not None:
                return self.fconst(float(e.const))
            f = 'SqU64ToF64' if s == ty.U64 and not small(e) else 'ToF64'
            return E(('call', ('name', f), [e.node]), d, 'F64')
        if d[0] == 'ptr':
            if s[0] == 'float':
                raise Unsupported('floating point number to pointer')
            return e.copy(t=d, const=None if e.const != 0 else 0)
        if d[0] != 'int':
            raise Unsupported('conversion to ' + d[0])
        if s[0] == 'float':
            if d == ty.U64:
                return E(('call', ('name', 'SqF64ToU64'), [e.node]), d, 'U64')
            x = E(('call', ('name', 'ToI64'), [e.node]), ty.I64, 'I64')
            return self.conv(x, d)
        if e.const is not None:
            w = 8 * d[1]
            v = e.const & ((1 << w) - 1)
            if d[2] and v >> (w - 1):
                v -= 1 << w
            if v == e.const:
                return e.copy(t=d)
            return self.const(v, d)
        if d[1] == 8:
            # Same bits. A negative value becomes a large one and the other way round.
            if d[2]:
                neg, bits_ = (True, 64) if not small(e) else (e.neg, e.bits)
            else:
                neg, bits_ = (False, 64) if e.neg else (False, e.bits)
            return e.copy(t=d, neg=neg, bits=bits_, place=None)
        if fits(d, e.neg, e.bits):
            return e.copy(t=d, place=None)
        if d[2]:
            return E(('call', ('name', 'SqI%d' % (8 * d[1])), [e.node]), d, 'I64')
        r = self.mask(e, 8 * d[1])
        r.t = d
        return r

    def to_signed(self, e):
        """Make Calico C treat the value as signed."""
        if e.cls == 'U64':
            return e.copy(node=('call', ('name', 'SqI64'), [e.node]), cls='I64', place=None)
        if e.cls in UNSIGNED:
            return e.copy(node=('bin', '|', e.node, ('num', '0')), cls='I64', place=None)
        return e

    def to_u64(self, e):
        return e.copy(node=('call', ('name', 'SqU64'), [e.node]), cls='U64', place=None)

    # ------------------------------------------------------------------ binary operators
    def binary(self, op, l, r, t):
        """l op r, both already converted as C converts them; t: C's result type."""
        if op in ir.COMPARE:
            if 'float' in (l.t[0], r.t[0]):
                return self.fcompare(op, l, r)
            if l.t[0] == 'int' and r.t[0] == 'int':
                both = small(l) and small(r)
                if usual(l.t, r.t) == ty.U64:
                    if not both and l.cls != 'U64' and r.cls != 'U64':
                        l = self.to_u64(l)
                elif l.t[2] or r.t[2]:
                    if not both:
                        if l.cls in UNSIGNED:
                            l = self.to_signed(l)
                        if r.cls in UNSIGNED:
                            r = self.to_signed(r)
            return E(('bin', op, l.node, r.node), ty.INT, 'I64', False, 1)
        if l.t[0] in ('ptr', 'arr') or r.t[0] in ('ptr', 'arr'):
            if op not in ('+', '-'):
                raise Unsupported('pointer ' + op)
            if t[0] != 'ptr':       # difference of two pointers
                return E(('bin', op, l.node, r.node), t, 'P', True, 64)
            return E(('bin', op, l.node, r.node), t, 'P')
        if t[0] == 'float':
            return E(('bin', op, l.node, r.node), t, 'F64')
        if t[0] != 'int':
            raise Unsupported('operator %s on %s' % (op, t[0]))
        shift = op in ('<<', '>>')
        cls = maxcls(l.cls, r.cls)
        if op in ('/', '%', '>>'):
            signed_c = t[2]
            safe = small(l) and (small(r) or shift)
            if not safe:
                if signed_c and cls in UNSIGNED:
                    l = self.to_signed(l) if l.cls in UNSIGNED else l
                    r = self.to_signed(r) if r.cls in UNSIGNED else r
                    cls = maxcls(l.cls, r.cls)
                elif not signed_c and t[1] == 8 and cls != 'U64':
                    l = self.to_u64(l)
                    cls = 'U64'
        neg, bits_ = type_range(t)
        if op == '&':
            for a in (l, r):
                if not a.neg:
                    neg, bits_ = False, min(bits_, a.bits)
        elif op in ('|', '^') and not l.neg and not r.neg:
            neg, bits_ = False, max(l.bits, r.bits)
        elif op == '>>' and not l.neg:
            neg = False
            bits_ = max(l.bits - (r.const or 0), 0)
        elif op == '%' and small(l) and small(r):
            neg, bits_ = False, min(l.bits, r.bits)
        elif op == '/' and small(l) and small(r):
            neg, bits_ = False, l.bits
        e = E(('bin', op, l.node, r.node), t, cls, neg, bits_)
        if op in ('+', '-', '*', '<<'):
            if not l.neg and not r.neg and op != '-':
                need = max(l.bits, r.bits) + 1 if op == '+' else \
                    l.bits + r.bits if op == '*' else \
                    l.bits + r.const if r.const is not None else 64
                if need < 8 * t[1]:
                    e.neg, e.bits = False, need
                    return e
            if not t[2] and t[1] < 8:       # unsigned int wraps
                e = self.mask(e, 8 * t[1])
                e.t = t
        return e

    def fcompare(self, op, a, b):
        """Calico C finds nan==nan and, against a constant, -0.0<0.0 true: functions compare as C does."""
        name = {'==': 'SqFEq', '!=': 'SqFNe', '<': 'SqFLt', '<=': 'SqFLe', '>': 'SqFLt',
                '>=': 'SqFLe'}[op]
        args = [a.node, b.node]
        if op in ('>', '>='):
            # The order of evaluation isn't fixed in C, so the sides may change places.
            args.reverse()
        return E(('call', ('name', name), args), ty.INT, 'I64', False, 1)

    def truth(self, x):
        """A value used as a condition."""
        if x.t[0] == 'float':
            return self.fcompare('!=', x, self.fconst(0.0))
        return x

    # ------------------------------------------------------------------ expressions
    def value(self, n, used=True):
        """The converted expression; statements it needs first go to self.pre."""
        x = self._constant(n)
        if x is not None:
            return x
        k = n.kind
        f = getattr(self, '_' + k.name.lower(), None)
        if f is None:
            raise Unsupported('expression ' + k.name)
        if k in (K.BINARY_OPERATOR, K.COMPOUND_ASSIGNMENT_OPERATOR, K.UNARY_OPERATOR):
            return f(n, used)
        return f(n)

    def _constant(self, n):
        """A node that is one object-like macro keeps the macro's name."""
        if n.kind in (K.UNEXPOSED_EXPR, K.STRING_LITERAL):
            return None
        a, b = n.extent.start.offset, n.extent.end.offset
        name = self.fr.word_at(a)
        if not name or b - a != len(name) or name not in self.fr.constants:
            return None
        if n.type.get_canonical().kind.name in ('POINTER', 'RECORD', 'CONSTANTARRAY'):
            return None
        r = self.fr.evaluate(n)
        if r is None or r[0] != 'int' or name in ('NULL', 'TRUE', 'FALSE'):
            return None
        v = r[1]
        out = self.u.rename(name)
        if self.u.constants.setdefault(out, v) != v:
            return None
        t = self.ctype(n)
        e = self.const(v, t)
        e.node = ('name', out)
        return e

    def _unexposed_expr(self, n):
        c = self.kids(n)
        if not c:
            raise Unsupported('expression clang does not show: ' + self.fr.text(n)[:30])
        word = self.fr.word_at(n.extent.start.offset)
        if word in ('AtomicLoad', 'AtomicStore') and len(c) > 1:
            return self.atomic(c[0], c[-1] if word == 'AtomicStore' else None, n)
        if word == 'assert' and len(c) == 2 and c[1].kind == K.INTEGER_LITERAL \
                and c[0].type.get_canonical().kind.name == 'POINTER' \
                and c[0].type.get_canonical().get_pointee().kind == n.type.kind:
            # assert(AtomicLoad(p)) with --asserts: the node begins where 'assert' does
            return self.atomic(c[0], None, n)
        if len(c) > 1:
            raise Unsupported('builtin expression ' + self.fr.word_at(n.extent.start.offset))
        c = c[0]
        d = n.type.get_canonical()
        s = c.type.get_canonical()
        x = self.value(c)
        if d.kind.name == 'FLOAT' and s.kind.name != 'FLOAT':
            # C's 'float' (two constant tables of date.c) is an F64 here: a constant is
            # rounded as C would; nothing else is stored into one.
            if x.const is None:
                raise Unsupported('a value converted to float')
            return self.fconst(struct.unpack('<f', struct.pack('<f', x.const))[0])
        if d.kind.name == 'POINTER':
            t = self.ty.of(d)
            if x.t[0] == 'arr':
                return x.copy(t=t, cls='P', neg=False, bits=63, place=None, array=x.t[1])
            return x.copy(t=t, place=x.place)
        if d.kind == s.kind:
            return x
        t = self.ty.of(d)
        if t[0] in ('rec', 'void'):
            return x
        return self.conv(x, t)

    def atomic(self, pointer, value, n):
        """One task uses a database: an atomic load or store is a plain one."""
        p = self.value(pointer)
        if p.t[0] != 'ptr':
            raise Unsupported('atomic builtin')
        t = p.t[1]
        node = p.node[2] if p.node[0] == 'un' and p.node[1] == '&' else ('un', '*', p.node)
        cls = self.ty.cls(t) if t[0] in ('int', 'float') else 'P'
        if value is None:
            return E(node, t, cls, place='mem')
        return E(('asg', '=', node, self.value(value).node), t, cls)

    def _paren_expr(self, n):
        return self.value(self.kids(n)[0])

    def _integer_literal(self, n):
        r = self.fr.evaluate(n)
        if r is None:
            raise Unsupported('integer literal')
        e = self.const(r[1], self.ctype(n))
        text = self.fr.text(n)
        m = re.fullmatch(r'(0[xX][0-9a-fA-F]+|[1-9]\d*|0)[uUlL]*', text)
        if m and int(m[1], 0) == r[1]:
            e.node = ('num', m[1])
        return e

    def _floating_literal(self, n):
        return self.fconst(self.fr.evaluate(n)[1])

    def _character_literal(self, n):
        v = self.fr.evaluate(n)[1]
        e = self.const(v, self.ctype(n))
        t = chr_text(v)
        if t:
            e.node = ('chr', t)
        return e

    def _string_literal(self, n):
        return E(('str', str_text(str_bytes(n.spelling))), ('arr', ty.U8, 0), 'P', False, 63)

    def _decl_ref_expr(self, n):
        d = n.referenced
        if d is None:
            raise Unsupported('unknown name ' + n.spelling)
        if d.kind == K.FUNCTION_DECL:
            name = self.u.function(d)
            return E(('un', '&', ('name', name)), ('ptr', self.ty.of(d.type)), 'P')
        if d.kind == K.ENUM_CONSTANT_DECL:
            return self.const(d.enum_value, ty.INT)
        x = self.locals.get(d.hash)
        if x is None and d.spelling in ('stdout', 'stderr') and not self.fr.in_main(d):
            # debugging output only (--asserts): SqFPrintf() writes to the terminal
            return E(('name', 'NULL'), ('ptr', ty.VOID), 'P', False, 0, const=0)
        if x is None:
            return self.global_ref(d)
        if x.static:
            return self.global_ref(d, self.name + '_' + x.name)
        t = x.t
        if x.param and t[0] == 'rec':
            # passed as a pointer to the caller's copy (signature, _call_expr)
            return E(('un', '*', ('name', x.name)), t, 'P', place='mem')
        if x.exact:
            cls = self.ty.cls(t)
        else:
            cls = 'I64'
        place = 'mem' if x.noreg or x.addressed or t[0] != 'int' \
            or (not x.param and t[1] == 8) else 'reg'
        if t == ty.FLOAT:
            place = 'mem'
        e = E(('name', x.name), t, cls, place=place)
        e.widened = not x.exact         # declared I64: holds all 64 bits
        return e

    def global_ref(self, d, name=None):
        decl = d.get_definition() or d
        if name is None:
            if not self.fr.in_main(decl):
                raise Unsupported('library variable ' + d.spelling)
            name = self.u.rename(d.spelling)
            owner = decl.semantic_parent
            if owner is not None and owner.kind == K.FUNCTION_DECL \
                    and decl.storage_class.name == 'STATIC':
                name = self.u.rename(owner.spelling) + '_' + name
        self.u.globals[name] = decl
        t = self.ty.of_decl(decl)
        return E(('name', name), t, self.ty.cls(t) if t[0] in ('int', 'float') else 'P',
                 place='mem')

    def _member_ref_expr(self, n):
        c = self.kids(n)
        if not c or not n.spelling:
            raise Unsupported('member without a name')
        b = self.value(c[0])
        if b.node == ('name', 'NULL') and b.t[0] == 'ptr':
            # NULL->member (dead code of left-out features): NULL has no class in Calico C
            b = self.assign_temp(b.t, b)
        member = self.u.rename(n.spelling)
        width = None
        d = n.referenced
        if d is not None and d.is_bitfield():
            width = d.get_bitfield_width()
        t = self.ctype(n)
        node = b.node
        if b.t[0] in ('ptr', 'arr'):
            if node[0] == 'un' and node[1] == '&':
                node = ('mem', node[2], '.', member)
            else:
                node = ('mem', node, '->', member)
        elif node[0] == 'un' and node[1] == '*':
            node = ('mem', node[2], '->', member)
        else:
            node = ('mem', node, '.', member)
        if node[0] == 'mem' and node[2] == '->' and ir.retype_hazard(node[1], True):
            # (p++)->a: SqPtr() gives U8 *, so the class is written again
            node = ('mem', ('cast', self.keep_step(node[1], True), self.ty.base(b.t)
                            if b.t[0] in ('ptr', 'arr') else self.ty.base(('ptr', b.t))),
                    '->', member)
        cls = self.ty.cls(t) if t[0] in ('int', 'float') else 'P'
        e = E(node, t, cls, place='mem')
        if width is not None:
            e.width = width
            e.cls = 'U8' if width <= 8 else 'U32'
            e.neg, e.bits = False, width
        return e

    def _array_subscript_expr(self, n):
        a, i = [self.value(c) for c in self.kids(n)]
        if a.t[0] not in ('ptr', 'arr'):
            a, i = i, a
        t = self.ctype(n)
        cls = self.ty.cls(t) if t[0] in ('int', 'float') else 'P'
        if a.node[0] == 'str':
            # Calico C can't subscript a string literal: go through a pointer
            a = self.assign_temp(('ptr', ty.U8), a)
        base = a.node
        return E(('idx', base, i.node), t, cls, place='mem')

    def _call_expr(self, n):
        c = self.kids(n)
        callee, args = c[0], c[1:]
        head = self.strip_all(callee)
        while head.kind == K.UNARY_OPERATOR and self.fr.unop(head) == '*':
            head = self.strip_all(self.kids(head)[0])
        t = self.ctype(n)
        if head.spelling.startswith('__builtin_inf') or head.spelling.startswith('__builtin_huge'):
            return self.fconst(float('inf'))
        direct = head.kind == K.DECL_REF_EXPR and head.referenced is not None \
            and head.referenced.kind == K.FUNCTION_DECL
        if direct and head.spelling in ('SqVaStart', 'SqVaArg'):
            ap = self.value(args[0])
            if head.spelling == 'SqVaStart':
                return E(('asg', '=', ap.node, ('name', 'argv')), ty.VOID, 'I64')
            return E(('post', '++', ap.node), ('ptr', ty.I64), 'P')
        if direct:
            name = self.u.function(head.referenced)
            f = ('name', name)
        else:
            x = self.value(head)
            f = x.node
            if f[0] not in ('name', 'mem') or head.kind == K.CSTYLE_CAST_EXPR:
                if not ty.is_fnptr(x.t):
                    raise Unsupported('call of ' + head.kind.name)
                f = self.assign_temp(x.t, x).node
        out = []
        for a in args:
            x = self.value(a)
            if x.t[0] == 'rec':
                # Calico C gets this wrong (probe P4): the caller copies, the pointer to
                # the copy is passed. The same for calls through pointers.
                copy = self.temp(x.t)
                self.pre.append(('expr', ('call', ('name', 'MemCpy'), [
                    ('un', '&', copy.node), self.address(x),
                    ('sizeof', self.ty.base(x.t))])))
                out.append(('un', '&', copy.node))
                continue
            out.append(x.node)
        cls = 'U0' if t[0] == 'void' else self.ty.cls(t) if t[0] in ('int', 'float') else 'P'
        if cls == 'U0':
            cls = 'I64'
        e = E(('call', f, out), t, cls)
        if direct and head.spelling in ('strlen',):
            e.neg, e.bits = False, 62
        return e

    def _cstyle_cast_expr(self, n):
        c = self.kids(n)[-1]
        d = self.ctype(n)
        x = self.value(c, used=d[0] != 'void')
        if d[0] == 'void':
            return x.copy(t=d)
        if d[0] == 'ptr':
            return self.pointer_cast(x, d)
        if d[0] in ('int', 'float'):
            if x.t[0] in ('ptr', 'arr'):
                if x.const is not None:
                    return self.conv(x.copy(t=ty.I64), d)
                p = E(('call', ('name', 'SqPtrInt'), [x.node]), ty.I64, 'I64')
                return self.conv(p, d)
            return self.conv(x, d)
        raise Unsupported('cast to ' + d[0])

    def pointer_cast(self, x, d):
        s = ('arr', x.array, 0) if x.array else x.t
        x = x.copy(array=None)
        if ty.is_fnptr(d) or ty.is_fnptr(s):
            return x.copy(t=d, place=None)
        if s[0] == 'int':
            if x.const == 0:
                return E(('name', 'NULL'), d, 'P', False, 0, const=0)
            if x.const == -1:
                # "the end of memory". C compares addresses unsigned, Calico C signed: take
                # the largest signed number, which is above every real address.
                return E(('num', '0x7FFFFFFFFFFFFFFF'), d, 'I64', False, 63,
                         const=0x7FFFFFFFFFFFFFFF)
            if x.const is not None:
                return x.copy(t=d)
            if x.cls not in ('I64', 'U64', 'P') or x.node[0] not in ('name', 'mem', 'idx') \
                    or x.width:
                if x.node[0] in ('name', 'mem', 'idx'):
                    x = E(('call', ('name', 'SqPtr'), [x.node]), ty.VOIDP, 'P')
        if s[0] == 'arr':
            if self.ty.base(('ptr', s[1])) == self.ty.base(d):
                return x.copy(t=d, cls='P', place=None)
            node = x.node
            if node[0] != 'str':
                node = ('un', '&', ('idx', node, ('num', '0')))
            x = x.copy(node=node, t=('ptr', s[1]))
            s = x.t
        if s[0] == 'ptr' and self.ty.base(s) == self.ty.base(d):
            return x.copy(t=d, place=None)
        if x.node == ('name', 'NULL'):
            return x.copy(t=d)
        return E(('cast', self.keep_step(x.node), self.ty.base(d)), d, 'P')

    def keep_step(self, node, arrow=False):
        """A cast or "->" directly after a ++ or -- changes how far it steps (ir.retype_hazard).
        Behind a call they reach the call's class only. A call, not a helper variable: the
        step then stays exactly where C has it in the order of evaluation."""
        if ir.retype_hazard(node, arrow):
            return ('call', ('name', 'SqPtr'), [node])
        return node

    def _unary_operator(self, n, used=True):
        op = self.fr.unop(n)
        c = self.kids(n)[0]
        t = self.ctype(n)
        if op == '&':
            off = self.offset_of(c)
            if off:
                return E(('offset', off), ty.I64, 'I64', False, 31)
            x = self.value(c)
            if x.width:
                raise Unsupported('address of a bit field')
            if x.node[0] == 'un' and x.node[1] == '*':
                return x.copy(node=x.node[2], t=t, cls='P', place=None, neg=False, bits=63)
            if x.node[0] == 'un' and x.node[1] == '&':      # a function
                return x
            return E(('un', '&', x.node), t, 'P')
        if op in ('++', '--', 'post++', 'post--'):
            return self.incdec(op, c, used)
        if op == '!':
            if self.has_logic(c):
                return self.boolean(n)
            x = self.truth(self.value(c))
            return E(('un', '!', x.node), ty.INT, 'I64', False, 1)
        if op == 'ext':
            return self.value(c)
        x = self.value(c)
        if op == '+':
            return x
        if op == '*':
            if ty.is_fnptr(x.t) or t[0] == 'fn':
                return x
            if x.node[0] == 'un' and x.node[1] == '&':
                node = x.node[2]
            else:
                node = ('un', '*', x.node)
            cls = self.ty.cls(t) if t[0] in ('int', 'float') else 'P'
            return E(node, t, cls, place='mem')
        if op == '-':
            if x.const is not None and t[0] == 'int':
                return self.conv(self.const(-x.const, ty.I64), t)
            if t[0] == 'float':
                return E(('un', '-', x.node), t, 'F64')
            cls = x.cls
            if cls in ('U8', 'U16', 'U32'):
                cls = 'I' + cls[1:]
            e = E(('un', '-', x.node), t, cls, True, 8 * t[1])
            if not t[2] and t[1] < 8:
                e = self.mask(e, 8 * t[1])
                e.t = t
            return e
        if op == '~':
            if x.const is not None:
                return self.conv(self.const(~x.const, ty.I64), t)
            e = E(('un', '~', x.node), t, x.cls, True if t[2] else False, 8 * t[1])
            if not t[2] and t[1] < 8:
                e.neg, e.bits = True, 64
                e = self.mask(e, 8 * t[1])
                e.t = t
            return e
        raise Unsupported('unary ' + op)

    def offset_of(self, n):
        """&((T*)0)->a.b, which is what offsetof() is after cfront's patch."""
        names = []
        n = self.strip_all(n)
        while n.kind == K.MEMBER_REF_EXPR:
            names.append(self.u.rename(n.spelling))
            c = self.kids(n)
            if not c:
                return None
            n = self.strip_all(c[0])
        if not names or n.kind != K.CSTYLE_CAST_EXPR:
            return None
        inner = self.strip_all(self.kids(n)[-1])
        r = self.fr.evaluate(inner)
        if r != ('int', 0):
            return None
        t = self.ctype(n)
        if t[0] != 'ptr' or t[1][0] != 'rec':
            return None
        return self.ty.base(t[1]) + '.' + '.'.join(reversed(names))

    def incdec(self, op, c, used):
        x = self.value(c)
        post = op.startswith('post')
        o = op[-2:]
        if x.place is None:
            raise Unsupported('++ on something without a place')
        narrow = x.t[0] == 'int' and (x.t[1] < 4 or x.t[1] == 4 and not x.t[2])
        if x.width or (narrow and x.place != 'mem'):
            raise Unsupported('++ on a bit field')
        if x.node[0] == 'un' and x.node[1] == '*' or x.node[0] in ('mem', 'idx', 'name'):
            pass
        else:
            raise Unsupported('++ on ' + x.node[0])
        node = ('post', o, x.node) if post and used else ('un', o, x.node)
        if post and not used:
            node = ('post', o, x.node)
        e = E(node, x.t, x.cls)
        if used and not post:
            e = self.stored_value(x, e)
        return e

    def has_logic(self, n):
        n = self.strip_all(n)
        if n.kind == K.BINARY_OPERATOR and self.opname(n) in ('&&', '||'):
            return True
        if n.kind == K.UNARY_OPERATOR and self.fr.unop(n) == '!':
            return self.has_logic(self.kids(n)[0])
        return False

    def boolean(self, n):
        """&& and || as a value: both sides would run, so an if sets a helper variable."""
        c = self.cond(n)
        t = self.temp(ty.INT)
        self.pre.append(('if', c, [('expr', ('asg', '=', t.node, ('num', '1')))],
                         [('expr', ('asg', '=', t.node, ('num', '0')))]))
        return E(t.node, ty.INT, 'I64', False, 1)

    def _binary_operator(self, n, used=True):
        op = self.opname(n)
        a, b = self.kids(n)
        if op == '=':
            return self.assign(a, b, used)
        if op == ',':
            self.pre.extend(self.effects(a))
            return self.value(b, used)
        if op in ('&&', '||'):
            return self.boolean(n)
        return self.binary(op, self.value(a), self.value(b), self.ctype(n))

    def _compound_assignment_operator(self, n, used=True):
        a, b = self.kids(n)
        return self.compound(a, self.opname(n)[:-1], b, used)

    def unconverted(self, n):
        """Past the implicit integer conversions around a value: for stores that cut anyway."""
        while True:
            if n.kind == K.PAREN_EXPR:
                n = self.kids(n)[0]
                continue
            if n.kind == K.UNEXPOSED_EXPR and len(self.kids(n)) == 1:
                c = self.kids(n)[0]
                if ty.ty_int(n) and ty.ty_int(c):
                    n = c
                    continue
            return n

    def assign(self, a, b, used):
        lhs = self.value(a)
        if lhs.t[0] == 'rec':
            r = self.value(b)
            if used:
                raise Unsupported('value of a structure assignment')
            return E(('call', ('name', 'MemCpy'), [self.address(lhs), self.address(r),
                                                    ('sizeof', self.ty.base(lhs.t))]),
                     ty.VOID, 'I64')
        if lhs.place is None:
            raise Unsupported('assignment to ' + lhs.node[0])
        cut = lhs.place == 'mem' and not lhs.width and not used and lhs.t[0] == 'int'
        r = self.value(self.unconverted(b) if cut else b)
        if cut and r.t[0] == 'float':
            r = self.conv(r, lhs.t)
        if lhs.width and not (not r.neg and r.bits <= lhs.width):
            r = self.mask(r, lhs.width)
        e = E(('asg', '=', lhs.node, r.node), lhs.t, lhs.cls, r.neg, r.bits)
        if cut:
            e.neg, e.bits = type_range(lhs.t)
        if used:
            e = self.stored_value(lhs, e)
        return e

    def narrow(self, lhs):
        """Is the thing assigned to smaller than a register?"""
        return lhs.width or lhs.t[0] == 'int' and lhs.t[1] < 8 and not lhs.widened

    def stored_value(self, lhs, e):
        """The value of an assignment to something narrow has the right low bytes only: above
        them Calico C gives what lies next to it in memory."""
        if not self.narrow(lhs):
            return e
        if lhs.width:
            return self.mask(e, lhs.width)
        x = e.copy(t=ty.I64, neg=True, bits=64, const=None)
        return self.conv(x, lhs.t)

    def address(self, e):
        if e.node[0] == 'un' and e.node[1] == '*':
            return e.node[2]
        return ('un', '&', e.node)

    def has_effect(self, node):
        if not isinstance(node, tuple):
            return False
        if node[0] in ('call', 'asg', 'post') or node[0] == 'un' and node[1] in ('++', '--'):
            if not (node[0] == 'call' and node[1][0] == 'name'
                    and node[1][1] in ('SqI32', 'SqI16', 'SqI8', 'SqI64', 'SqU64')):
                return True
        return any(self.has_effect(x) if isinstance(x, tuple) else
                   any(self.has_effect(y) for y in x) if isinstance(x, list) else False
                   for x in node[1:])

    def compound(self, a, op, b, used):
        lhs = self.value(a)
        if lhs.place is None:
            raise Unsupported('assignment to ' + lhs.node[0])
        text = op + '='
        if lhs.t[0] == 'ptr':
            r = self.value(b)
            return E(('asg', text, lhs.node, r.node), lhs.t, 'P')
        if lhs.t[0] == 'float':
            r = self.value(b)
            if r.t[0] != 'float':
                r = self.conv(r, ty.FLOAT)
            return E(('asg', text, lhs.node, r.node), lhs.t, 'F64')
        # Cutting stores: + - * & | ^ << give the same low bits however they are computed.
        modular = op in ('+', '-', '*', '&', '|', '^', '<<')
        cuts = lhs.place == 'mem' and not lhs.width
        r = self.value(self.unconverted(b) if modular and (cuts or lhs.t[1] == 8) else b)
        if r.t[0] == 'float':
            comp = ty.FLOAT
        elif op in ('<<', '>>'):
            comp = promote(lhs.t)
        else:
            comp = usual(lhs.t, r.t)
        simple = comp[0] == 'int' and not lhs.width
        if simple:
            if modular:
                simple = cuts or lhs.t[1] == 8 or (comp[2] and lhs.t[2] and lhs.t[1] == 4)
            else:
                safe = small(lhs) and (small(r) or op == '>>')
                if comp[2]:
                    ok = safe or (lhs.cls not in UNSIGNED and r.cls not in UNSIGNED)
                else:
                    ok = safe or lhs.cls == 'U64'
                simple = ok and (cuts or lhs.t[1] == 8 or lhs.t[1] == 4 and lhs.t[2])
        if simple:
            e = E(('asg', text, lhs.node, r.node), lhs.t, lhs.cls)
            return self.stored_value(lhs, e) if used else e
        # The long way: read, compute as C computes, convert, store.
        if self.has_effect(lhs.node):
            p = self.assign_temp(('ptr', lhs.t), E(self.address(lhs), ('ptr', lhs.t), 'P'))
            lhs = lhs.copy(node=('un', '*', p.node))
        left = lhs.copy(place=None)
        if comp != ty.FLOAT:
            left = self.conv(left, comp)
        else:
            left = self.conv(left, ty.FLOAT)
        v = self.conv(self.binary(op, left, r, comp), lhs.t)
        if lhs.width:
            v = self.mask(v, lhs.width)
        e = E(('asg', '=', lhs.node, v.node), lhs.t, lhs.cls, v.neg, v.bits)
        return self.stored_value(lhs, e) if used else e

    def _conditional_operator(self, n):
        c, a, b = self.kids(n)
        cond = self.cond(c)
        x, px = self.capture(lambda: self.value(a))
        y, py = self.capture(lambda: self.value(b))
        t = self.ctype(n)
        if t[0] == 'void':
            raise Unsupported('?: without a value inside an expression')
        tmp = self.temp(t)

        def store(v):
            if t[0] != 'rec':
                return ('expr', ('asg', '=', tmp.node, v.node))
            return ('expr', ('call', ('name', 'MemCpy'), [    # no '=' for structures
                ('un', '&', tmp.node), self.address(v), ('sizeof', self.ty.base(t))]))
        self.pre.append(('if', cond, px + [store(x)], py + [store(y)]))
        if t[0] == 'rec':
            return E(tmp.node, t, 'P', place='mem')
        neg = x.neg or y.neg
        return E(tmp.node, t, tmp.cls, neg, max(x.bits, y.bits))

    def _cxx_unary_expr(self, n):
        if not self.fr.text(n).startswith('sizeof') and \
                self.fr.word_at(n.extent.start.offset) == 'sizeof':
            raise Unsupported('sizeof')
        r = self.fr.evaluate(n)
        if r is None:
            raise Unsupported('sizeof')
        v = r[1]
        c = self.kids(n)
        node = None
        if c and c[-1].kind != K.TYPE_REF:
            t = self.ty.of(c[-1].type)
            node = self.ty.sizeof_ir(t)
        elif c:
            ref = c[0]
            size = ref.type.get_size()
            t = self.ty.of(ref.type)
            if size == v:
                node = self.ty.sizeof_ir(t)
            elif v == 8:
                node = ('sizeof', 'U8 *')
            else:
                raise Unsupported('sizeof of a type')
        else:
            node = ('num', str(v))
        e = self.const(v, ty.U64)
        e.node, e.const = node, None
        if node[0] == 'num':
            e.const = int(node[1])
        e.neg, e.bits = False, 31
        return e

    # ------------------------------------------------------------------ conditions
    def cond(self, n):
        """A tree for if/while: && and || stay, as Calico C stops early there."""
        while n.kind in WRAPPERS and len(self.kids(n)) == 1:
            c = self.kids(n)[0]
            if n.kind == K.UNEXPOSED_EXPR and not (ty.ty_int(n) and ty.ty_int(c)
                                                   and n.type.get_size() >= c.type.get_size()):
                break
            n = c
        if n.kind == K.BINARY_OPERATOR:
            op = self.opname(n)
            if op in ('&&', '||'):
                a, b = self.kids(n)
                left = self.cond(a)
                right, pre = self.capture(lambda: self.cond(b))
                if not pre:
                    return ('bin', op, left, right)
                t = self.temp(ty.INT)
                set1 = ('expr', ('asg', '=', t.node, ('num', '1')))
                set0 = ('expr', ('asg', '=', t.node, ('num', '0')))
                inner = pre + [('if', right, [set1], [set0])]
                if op == '&&':
                    self.pre.append(('if', left, inner, [set0]))
                else:
                    self.pre.append(('if', left, [set1], inner))
                return t.node
        if n.kind == K.UNARY_OPERATOR and self.fr.unop(n) == '!':
            x = self.cond(self.kids(n)[0])
            return ('un', '!', x)
        return self.truth(self.value(n)).node

    # ------------------------------------------------------------------ statements
    def effects(self, n):
        """An expression whose value is dropped, as statements."""
        def build():
            m = self.strip(n)
            k = m.kind
            if k == K.BINARY_OPERATOR:
                op = self.opname(m)
                a, b = self.kids(m)
                if op == ',':
                    self.pre.extend(self.effects(a))
                    self.pre.extend(self.effects(b))
                    return
                if op in ('&&', '||'):
                    c = self.cond(a)
                    if op == '||':
                        c = ('un', '!', c)
                    self.pre.append(('if', c, self.effects(b), None))
                    return
                if op == '=':
                    q = self.strip_all(b)
                    if q.kind == K.BINARY_OPERATOR and self.opname(q) == '=' \
                            and self.plain(self.kids(q)[0]):
                        inner = self.kids(q)[0]
                        probe, _ = self.capture(lambda: self.value(inner))
                        if self.narrow(probe):
                            self.pre.extend(self.effects(q))
                            self.pre.extend(self.assign_from(a, inner, b))
                            return
                    q = self.strip(b)
                    if q.kind == K.CONDITIONAL_OPERATOR and self.plain(a) \
                            and self.strip_all(b).extent.start.offset == q.extent.start.offset:
                        c, x, y = self.kids(q)
                        cond = self.cond(c)
                        one = self.statements_assign(a, x, q)
                        two = self.statements_assign(a, y, q)
                        self.pre.append(('if', cond, one, two))
                        return
            if k == K.CONDITIONAL_OPERATOR:
                c, a, b = self.kids(m)
                cond = self.cond(c)
                self.pre.append(('if', cond, self.effects(a), self.effects(b)))
                return
            if k == K.CSTYLE_CAST_EXPR and self.ctype(m)[0] == 'void':
                self.pre.extend(self.effects(self.kids(m)[-1]))
                return
            e = self.value(m, used=False)
            node = e.node
            if node[0] == 'call' and node[1] == ('name', 'SqMemCpy'):
                node = ('call', ('name', 'MemCpy'), node[2])
            if node[0] == 'call' and node[1] == ('name', 'SqMemSet'):
                node = ('call', ('name', 'MemSet'), node[2])
            if self.has_effect(node):
                self.pre.append(('expr', node))
        _, pre = self.capture(build)
        return pre

    def assign_from(self, a, source, b):
        """a = the value just stored in 'source'; b is the node C converts it in."""
        def build():
            lhs = self.value(a)
            r = self.conv(self.value(source), self.ctype(b))
            if lhs.place != 'mem' or lhs.width:
                r = self.conv(r, lhs.t)
            if lhs.width:
                r = self.mask(r, lhs.width)
            self.pre.append(('expr', ('asg', '=', lhs.node, r.node)))
        return self.capture(build)[1]

    def plain(self, n):
        """An assignable place that may be written twice in two branches."""
        m = self.strip(n)
        if m.kind == K.DECL_REF_EXPR:
            return True
        if m.kind in (K.MEMBER_REF_EXPR, K.ARRAY_SUBSCRIPT_EXPR):
            return all(self.plain(c) for c in self.kids(m))
        if m.kind == K.UNARY_OPERATOR and self.fr.unop(m) == '*':
            return self.plain(self.kids(m)[0])
        return m.kind == K.INTEGER_LITERAL

    def statements_assign(self, a, x, q):
        def build():
            lhs = self.value(a)
            r = self.value(x)
            if lhs.t[0] in ('int', 'float'):
                r = self.conv(r, self.ctype(q)) if r.t[0] in ('int', 'float') else r
                r = self.conv(r, lhs.t) if lhs.place != 'mem' or r.t[0] == 'float' \
                    or lhs.t[0] == 'float' else r
                if lhs.width:
                    r = self.mask(r, lhs.width)
            self.pre.append(('expr', ('asg', '=', lhs.node, r.node)))
        _, pre = self.capture(build)
        return pre

    def gap(self, to, out):
        """Comments between the last statement and offset 'to'."""
        if to <= self.pos:
            return
        for off, lines in self.fr.comments(self.pos, to):
            if not lines:
                out.append(('comment', ''))
                continue
            if self.pos and b'\n' not in self.fr.src[self.pos:off] and out and len(lines) == 1:
                out.append(('comment', '\x01' + lines[0].strip().replace('$', '$$')))
                continue
            for line in lines:
                out.append(('comment', line.replace('$', '$$').replace('\t', '  ')))
        self.pos = to

    def block(self, n):
        """The statements of a loop body or branch."""
        out = []
        if n.kind == K.COMPOUND_STMT:
            a, b = n.extent.start.offset, n.extent.end.offset
            self.gap(a, out)
            self.pos = max(self.pos, a + 1)
            for c in self.kids(n):
                self.stmt(c, out)
            self.gap(b - 1, out)
            self.pos = max(self.pos, b)
        else:
            self.stmt(n, out)
        return out

    def stmt(self, n, out, switch=False):
        a, b = n.extent.start.offset, n.extent.end.offset
        self.gap(a, out)
        old, self.pre = self.pre, []
        try:
            made = self.stmt2(n, out, switch)
        finally:
            self.pre = old
        out.extend(made)
        if n.kind not in (K.CASE_STMT, K.DEFAULT_STMT, K.LABEL_STMT):
            self.pos = max(self.pos, b)
            if self.fr.src[self.pos:self.pos + 1] == b';':
                self.pos += 1

    def stmt2(self, n, out, switch):
        k = n.kind
        c = self.kids(n)
        if k == K.DECL_STMT:
            made = []
            for v in c:
                if v.kind == K.VAR_DECL:
                    made += self.local_decl(v)
                elif v.kind not in (K.STRUCT_DECL, K.UNION_DECL, K.TYPEDEF_DECL):
                    raise Unsupported('declaration ' + v.kind.name)
            return made
        if k == K.COMPOUND_STMT:
            return [('block', self.block(n))]
        if k == K.IF_STMT:
            cond = self.cond(c[0])
            pre = self.pre
            self.pos = max(self.pos, c[0].extent.end.offset)
            then = self.block(c[1])
            other = None
            if len(c) > 2:
                other = []
                e = c[2]
                self.gap(e.extent.start.offset, other)
                self.stmt(e, other) if e.kind == K.IF_STMT else other.extend(self.block(e))
            return pre + [('if', cond, then, other)]
        if k == K.WHILE_STMT:
            cond = self.cond(c[0])
            pre = self.pre
            self.pos = max(self.pos, c[0].extent.end.offset)
            body = self.loop_body(c[1], None)
            if not pre:
                return [('while', cond, body)]
            stop = ('if', ('un', '!', cond), [('break',)], None)
            return [('while', ('name', 'TRUE'), pre + [stop] + body)]
        if k == K.DO_STMT:
            label = self.continue_label()
            body = self.loop_body(c[0], label)
            self.pos = max(self.pos, c[1].extent.start.offset)
            cond = self.cond(c[1])
            pre = self.pre
            if not pre:
                if label[1]:    # 'continue' was rewritten: it needs its label
                    body = body + [('label', label[0])]
                    body.append(('empty',))
                return [('dowhile', body, cond)]
            if label[1]:
                body = body + [('label', label[0])]
            stop = ('if', ('un', '!', cond), [('break',)], None)
            return [('while', ('name', 'TRUE'), body + pre + [stop])]
        if k == K.FOR_STMT:
            return self.for_stmt(n)
        if k == K.RETURN_STMT:
            if not c:
                return [('return', None)]
            m = self.strip(c[0])
            if m.kind == K.CONDITIONAL_OPERATOR and \
                    self.strip_all(c[0]).extent.start.offset == m.extent.start.offset:
                q, x, y = self.kids(m)
                cond = self.cond(q)
                pre = self.pre
                rt = self.ty.of(self.cursor.result_type)

                def ret(z):
                    def build():
                        e = self.value(z)
                        if rt[0] in ('int', 'float'):
                            e = self.conv(self.conv(e, self.ctype(m)), rt)
                        self.pre.append(('return', e.node))
                    return self.capture(build)[1]
                return pre + [('if', cond, ret(x), None)] + ret(y)
            e = self.value(c[0])
            if e.t[0] == 'rec':
                raise Unsupported('structure returned by value')
            return self.pre + [('return', e.node)]
        if k == K.BREAK_STMT:
            return [('break',)]
        if k == K.CONTINUE_STMT:
            if self.loops and self.loops[-1] is not None:
                self.loops[-1][1] = True
                return [('goto', self.loops[-1][0])]
            return [('continue',)]
        if k == K.GOTO_STMT:
            return [('goto', self.u.rename(c[0].spelling))]
        if k == K.LABEL_STMT:
            out.append(('label', self.u.rename(n.spelling)))
            self.pos = max(self.pos, self.fr.src.find(b':', n.extent.start.offset) + 1)
            self.stmt(c[0], out, switch)
            return []
        if k == K.UNEXPOSED_STMT and all(x.kind == K.NULL_STMT for x in c):
            return []       # __attribute__((fallthrough));
        if k == K.NULL_STMT:
            at = n.extent.start.offset
            # a ';' after ')' is what an empty macro such as testcase() left behind
            if self.fr.src[at:at + 1] == b';' and not self.fr.src[:at].rstrip().endswith(b')'):
                return [('empty',)]
            return []
        if k == K.SWITCH_STMT:
            return self.switch_stmt(n)
        if k in (K.CASE_STMT, K.DEFAULT_STMT):
            if not switch and self.extra_cases is None:
                raise Unsupported('case outside a switch')
            if k == K.CASE_STMT:
                if len(c) != 2:
                    raise Unsupported('case range')
                v = self.value(c[0])
                label = ('case', v.node)
                if v.const is None:
                    raise Unsupported('case value')
                self.case_values.append(v.const)
                self.pos = max(self.pos, self.fr.src.find(b':', c[0].extent.end.offset) + 1)
            else:
                label = ('default',)
                self.pos = max(self.pos, self.fr.src.find(b':', n.extent.start.offset) + 1)
            if switch:
                out.append(label)
            else:
                # Calico C takes 'case' only at the switch's own level: a plain label
                # stays here and switch_stmt() adds 'case X: goto label;' at its end.
                self.case_labels += 1
                name = 'sq_case%d' % self.case_labels
                out.append(('label', name))
                self.extra_cases.append((label, name))
            self.stmt(c[-1], out, switch)
            return []
        # an expression statement
        word = self.fr.word_at(n.extent.start.offset)
        if word == 'assert' and not self.fr.asserts:
            text = self.fr.text(n)
            if not text.endswith(')'):
                end = self.fr.src.find(b';', n.extent.start.offset)
                text = self.fr.src[n.extent.start.offset:end].decode('utf-8', 'replace')
            if len(text) > 6:
                text = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S)
                lines = text.rstrip(';').split('\n')
                return [('comment', x.rstrip().replace('$', '$$').replace('\t', ' ') +
                         (';' if i == len(lines) - 1 else '')) for i, x in enumerate(lines)]
            return []
        if k.is_expression():
            return self.effects(n)
        raise Unsupported('statement ' + k.name)

    def continue_label(self):
        self.labels += 1
        return ['sq_next%d' % self.labels, False]

    def loop_body(self, n, label):
        self.loops.append(label)
        try:
            return self.block(n)
        finally:
            self.loops.pop()

    def for_stmt(self, n):
        c = self.kids(n)
        a = n.extent.start.offset
        open_ = self.fr.src.find(b'(', a)
        if not self.fr.text(n).startswith('for'):
            raise Unsupported('loop made by a macro')
        # which of the three parts are there: find the two semicolons of the header
        depth, i, semis, src = 0, open_, [], self.fr.src
        while True:
            m = re.compile(rb'''/\*.*?\*/|'(\\.|[^'\\])*'|"(\\.|[^"\\])*"|[();]''',
                           re.S).search(src, i)
            if not m:
                raise Unsupported('for header')
            t = m[0]
            if t == b'(':
                depth += 1
            elif t == b')':
                depth -= 1
                if not depth:
                    close = m.start()
                    break
            elif t == b';' and depth == 1:
                semis.append(m.start())
            i = m.end()
        if len(semis) != 2:
            raise Unsupported('for header made by a macro')
        init = cond = step = None
        for x in c[:-1]:
            at = x.extent.start.offset
            if at < semis[0]:
                init = x
            elif at < semis[1]:
                cond = x
            elif at < close:
                step = x
            else:
                raise Unsupported('for header')
        before = []
        if init is not None:
            if init.kind == K.DECL_STMT:
                for v in self.kids(init):
                    before += self.local_decl(v)
            else:
                before = self.effects(init)
        cnode, cpre = (('name', 'TRUE'), [])
        if cond is not None:
            cnode, cpre = self.capture(lambda: self.cond(cond))
        after = self.effects(step) if step is not None else []
        self.pos = max(self.pos, close + 1)
        head_init = before and all(x[0] == 'expr' for x in before)
        simple_step = all(x[0] == 'expr' for x in after)
        label = None if simple_step else self.continue_label()
        body = self.loop_body(c[-1], label)
        init_list = [x[1] for x in before] if head_init else []
        lead = [] if head_init else before
        if cpre:
            body = cpre + [('if', ('un', '!', cnode), [('break',)], None)] + body
            cnode = ('name', 'TRUE')
        if not simple_step:
            if label[1]:
                body = body + [('label', label[0])]
            body = body + after
            after = []
        return lead + [('for', init_list, cnode, [x[1] for x in after], body)]

    def switch_stmt(self, n):
        c = self.kids(n)
        e = self.value(c[0])
        pre = self.pre
        body = c[1]
        if body.kind != K.COMPOUND_STMT:
            raise Unsupported('switch without braces')
        saved = getattr(self, 'case_values', None)
        self.case_values = []
        outer, self.extra_cases = self.extra_cases, []
        self.loops.append(self.loops[-1] if self.loops else None)
        out = []
        try:
            self.gap(body.extent.start.offset, out)
            self.pos = max(self.pos, body.extent.start.offset + 1)
            for s in self.kids(body):
                self.stmt(s, out, switch=True)
            self.gap(body.extent.end.offset - 1, out)
            self.pos = max(self.pos, body.extent.end.offset)
            if self.extra_cases:
                real = [x for x in out if x[0] != 'comment']
                if real[-1][0] not in ('break', 'return', 'goto'):
                    out.append(('break',))
                for label, name in self.extra_cases:
                    out += [label, ('goto', name)]
            if self.case_values and max(self.case_values) - min(self.case_values) > 0xFFFF:
                raise Unsupported('switch with case values too far apart')
        finally:
            self.loops.pop()
            self.case_values = saved
            self.extra_cases = outer
        # Calico C takes no declaration between 'switch {' and the first case. A local has
        # the whole function as its place anyway: declare it before the switch.
        decls_, rest = [], []
        for i, s in enumerate(out):
            if s[0] in ('case', 'default'):
                rest += out[i:]
                break
            if s[0] == 'comment':
                rest.append(s)
            elif s[0] == 'fnptr' or s[0] == 'decl' and s[4] is None:
                decls_.append(s)
            else:
                raise Unsupported('statement before the first case')
        return pre + decls_ + [('switch', e.node, rest)]

    def local_decl(self, v):
        x = self.locals[v.hash]
        if x.static:
            name = self.name + '_' + x.name
            self.u.globals[name] = v
            self.ty.of_decl(v)
            return []
        first = x.first
        made = []
        init = self.fr.initializer(v)
        if not first.declared:
            first.declared = True
            t = x.t if x.exact else x.regtype
            made.append(self.ty.declare(t, x.name, x.noreg))
        if init is None:
            return made
        m = self.strip(init)
        if m.kind == K.INIT_LIST_EXPR or (x.t[0] == 'arr'):
            return made + self.local_init(('name', x.name), x.t, init)

        def build():
            cut = x.t[0] == 'int' and (x.noreg or x.addressed)
            e = self.value(self.unconverted(init) if cut else init)
            if x.t[0] == 'rec':
                self.pre.append(('expr', ('call', ('name', 'MemCpy'), [
                    ('un', '&', ('name', x.name)), self.address(e),
                    ('sizeof', self.ty.base(x.t))])))
                return
            if cut and e.t[0] == 'float':
                e = self.conv(e, x.t)
            self.pre.append(('expr', ('asg', '=', ('name', x.name), e.node)))
        _, pre = self.capture(build)
        # join 'T x;' and 'x = e;' into one line when nothing comes between
        if made and len(pre) == 1 and pre[0][0] == 'expr' and pre[0][1][0] == 'asg' \
                and made[-1][0] == 'decl' and not ty.is_fnptr(x.t):
            d = made.pop()
            return made + [d[:4] + (pre[0][1][3],)]
        return made + pre

    def local_init(self, node, t, init):
        """Calico C has no {...} for locals: every place is set by itself."""
        m = self.strip(init)
        if t[0] == 'arr':
            if m.kind == K.STRING_LITERAL:
                b = str_bytes(m.spelling)
                return [('expr', ('call', ('name', 'MemSet'),
                                  [node, ('num', '0'), ('num', str(t[2]))])),
                        ('expr', ('call', ('name', 'MemCpy'),
                                  [node, ('str', str_text(b)),
                                   ('num', str(min(len(b) + 1, t[2])))]))]
        if m.kind == K.INIT_LIST_EXPR:
            items = self.kids(m)
            size = self.ty.sizeof_ir(t)
            zero = ('expr', ('call', ('name', 'MemSet'),
                             [node if t[0] == 'arr' else ('un', '&', node), ('num', '0'), size]))
            if not items or len(items) == 1 and self.fr.evaluate(items[0]) == ('int', 0):
                return [zero]
            if t[0] == 'arr':
                out = [zero] if len(items) < t[2] else []
                for i, x in enumerate(items):
                    out += self.local_init(('idx', node, ('num', str(i))), t[1], x)
                return out
            if t[0] == 'rec' and not t[1].union:
                fields = self.ty.fields(t[1])
                out = [zero] if len(items) < len(fields) else []
                for (name, ft, _), x in zip(fields, items):
                    out += self.local_init(('mem', node, '.', self.u.rename(name)), ft, x)
                return out
            raise Unsupported('initialiser of ' + t[0])

        def build():
            e = self.value(init)
            self.pre.append(('expr', ('asg', '=', node, e.node)))
        return self.capture(build)[1]

    # ------------------------------------------------------------------ the function
    def signature(self):
        """(return type text, parameter text) from the declared types."""
        rt = self.ty.of(self.cursor.result_type)
        if rt[0] == 'rec':
            raise Unsupported('structure returned by value')
        parts = []
        for i, p in enumerate(self.cursor.get_arguments()):
            x = self.locals.get(p.hash)
            t = self.ty.of(p.type)
            if t[0] == 'arr':
                t = ('ptr', t[1])
            if t[0] == 'fn':
                t = ('ptr', t)
            if t[0] == 'rec':
                t = ('ptr', t)
            name = x.name if x and x.name else 'p%d' % i
            d = self.ty.declare(t, name, bool(x and x.noreg))
            parts.append(ir.declaration(d))
        if self.cursor.type.get_canonical().is_function_variadic():
            parts.append('...')
        ret = 'U8 *' if ty.is_fnptr(rt) else self.ty.base(rt)
        head = ret + ('' if ret.endswith('*') else ' ') + self.name
        return head, parts

    def convert(self):
        order = self.collect()
        head, parts = self.signature()
        lead = []
        start = self.cursor.extent.start.offset
        before = self.fr.src.rfind(b'\n/*', 0, start)
        if before >= 0:
            end = self.fr.src.find(b'*/', before)
            if 0 <= end < start and len(self.fr.src[end + 2:start].strip()) < 60 \
                    and b';' not in self.fr.src[end + 2:start] \
                    and b'}' not in self.fr.src[end + 2:start]:
                self.pos = before
                self.gap(start, lead)
        body_node = [c for c in self.kids(self.cursor) if c.kind == K.COMPOUND_STMT][-1]
        self.pos = body_node.extent.start.offset
        self.pre = []
        body = self.block(body_node)
        body = self.temps + body
        lines = ir.write([x for x in lead if x != ('comment', '')], 0, [])
        line = '%s(%s)' % (head, ', '.join(parts))
        lines += ir.wrap_line(line)
        inner = ir.write(body, 1, [])
        text = '\n'.join(['{'] + inner + ['}'])
        types = set(self.ty.names) | {'U0', 'U8', 'I8', 'U16', 'I16', 'U32', 'I32', 'U64',
                                      'I64', 'F64', 'noreg'}
        wrong = ir.check_body(text, body, types)
        if wrong:
            raise Unsupported('CHECK: ' + wrong[:300])
        return '\n'.join(lines + [self.no_warn(order, body, text)])

    def no_warn(self, order, body, text):
        """Parameters and locals nothing names get 'no_warn', or Calico C warns. (The
        original marks them unused with UNUSED_PARAMETER(), which leaves nothing.)"""
        used = set()

        def scan(x):
            if isinstance(x, tuple):
                if len(x) == 2 and x[0] == 'name':
                    used.add(x[1])
                elif x[:1] == ('decl',):
                    scan(x[4])          # the declared name itself is not a use
                    return
            if isinstance(x, (tuple, list)):
                for y in x:
                    scan(y)
        scan(body)
        unused = [x.name for x in order if x.first is x and not x.static and x.name not in used
                  and (x.param or x.declared)]
        if self.cursor.type.get_canonical().is_function_variadic():
            unused += [n for n in ('argc', 'argv') if n not in used]
        if not unused:
            return text
        lines = ir.wrap_line('  no_warn %s;' % ','.join(unused))
        # before a closing 'return', so that it is not read as code that runs after it
        out = text.split('\n')
        at = len(out) - 1
        while at > 1 and out[at - 1].startswith('  return') and out[at - 1].endswith(';'):
            at -= 1
        return '\n'.join(out[:at] + lines + out[at:])

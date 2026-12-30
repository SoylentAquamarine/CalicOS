"""C types as the converter sees them, and the Calico C classes and declarations made from them.

A C type is a tuple:
  ('void',) ('int', bytes, signed) ('float',) ('ptr', t) ('arr', t, n) ('rec', Record)
  ('fn', return type, [parameter types], variadic)
char is unsigned (clang is run with -funsigned-char), so every char is U8.
"""
from clang.cindex import CursorKind as K, TypeKind as T
from cfront import Unsupported

VOID = ('void',)
FLOAT = ('float',)
INT = ('int', 4, True)
I64 = ('int', 8, True)
U64 = ('int', 8, False)
U8 = ('int', 1, False)
VOIDP = ('ptr', VOID)

_INTS = {T.BOOL: (1, False), T.CHAR_U: (1, False), T.UCHAR: (1, False), T.CHAR_S: (1, True),
         T.SCHAR: (1, True), T.SHORT: (2, True), T.USHORT: (2, False), T.INT: (4, True),
         T.UINT: (4, False), T.LONG: (8, True), T.ULONG: (8, False), T.LONGLONG: (8, True),
         T.ULONGLONG: (8, False), T.ENUM: (4, True)}


def is_fnptr(t):
    return t[0] == 'ptr' and t[1][0] == 'fn'


def is_fnptr_array(t):
    while t[0] == 'arr':
        t = t[1]
        if is_fnptr(t):
            return True
    return False


class Record:
    def __init__(self, cursor, name, union):
        self.cursor, self.name, self.union = cursor, name, union
        self.fields = None      # [(name, C type, bit width or None)]
        self.size = None        # Calico C size


class Types:
    def __init__(self, front, renames, taken):
        """renames: original tag -> class name. taken: class names CalicOS already has."""
        self.front, self.renames, self.taken = front, renames, taken
        self.records = {}       # key -> Record
        self.used = set()       # names of records that must be declared
        self.names = {}         # class name -> Record
        self.typedef_of = {}
        self.dim_hook = None    # conv.Unit.dimension
        for c in front.tu.cursor.get_children():
            if c.kind == K.TYPEDEF_DECL:
                d = c.underlying_typedef_type.get_canonical()
                if d.kind == T.RECORD:
                    decl = d.get_declaration()
                    if not decl.spelling or 'unnamed' in decl.spelling \
                            or 'anonymous' in decl.spelling:
                        self.typedef_of[self._key(decl)] = c.spelling

    @staticmethod
    def _key(decl):
        return (decl.extent.start.offset, decl.extent.end.offset, decl.kind.value)

    def record(self, decl, owner=None, field=None):
        d = decl.get_definition() or decl
        key = self._key(d)
        r = self.records.get(key)
        if r is None:
            tag = d.spelling
            if not tag or '(' in tag:
                tag = self.typedef_of.get(key)
            if tag:
                name = self.renames.get(tag) or 'C' + tag
            elif owner:
                # Not the bare 'owner_field': a static local variable has that very name.
                name = (owner if owner in self.names else 'C' + owner) + '_' + field
            else:
                p = d.semantic_parent
                if p is not None and p.kind in (K.STRUCT_DECL, K.UNION_DECL):
                    name = self.record(p).name + '_u'
                else:
                    name = 'CSqAnon%d' % d.extent.start.line
            if name in self.taken:
                name = 'CSq' + name[1:]
            while name in self.names:
                name += '_'
            r = Record(d, name, d.kind == K.UNION_DECL)
            self.records[key] = r
            self.names[name] = r
        return r

    def of(self, t, owner=None, field=None):
        """clang type -> C type."""
        t = t.get_canonical()
        k = t.kind
        if '__va_list_tag' in t.spelling and k in (T.POINTER, T.CONSTANTARRAY):
            return ('ptr', I64)         # va_list: the next argument in argv
        if k in _INTS:
            return ('int',) + _INTS[k]
        if k == T.VOID:
            return VOID
        if k in (T.DOUBLE, T.FLOAT):
            return FLOAT
        if k == T.POINTER:
            return ('ptr', self.of(t.get_pointee(), owner, field))
        if k == T.CONSTANTARRAY:
            return ('arr', self.of(t.get_array_element_type(), owner, field),
                    t.get_array_size())
        if k in (T.INCOMPLETEARRAY, T.VARIABLEARRAY):
            if k == T.VARIABLEARRAY:
                raise Unsupported('variable length array')
            return ('arr', self.of(t.get_array_element_type(), owner, field), 0)
        if k == T.RECORD:
            r = self.record(t.get_declaration(), owner, field)
            self.used.add(r.name)
            return ('rec', r)
        if k == T.FUNCTIONPROTO:
            return ('fn', self.of(t.get_result()),
                    [self.of(a) for a in t.argument_types()], t.is_function_variadic())
        if k == T.FUNCTIONNOPROTO:
            return ('fn', self.of(t.get_result()), [], False)
        raise Unsupported('type ' + k.name)

    def of_decl(self, c, owner=None, field=None):
        """The type of a declaration: an array sized by structure sizes gets Calico C's."""
        t = c.type.get_canonical()
        if t.kind in (T.CONSTANTARRAY, T.VARIABLEARRAY) and self.dim_hook:
            n = self.dim_hook(c)
            if n is not None:
                return ('arr', self.of(t.get_array_element_type(), owner, field), n)
        return self.of(c.type, owner, field)

    # ---- fields and sizes
    def fields(self, r):
        if r.fields is None:
            if not r.cursor.is_definition():
                r.fields = []       # only ever used through pointers
                return r.fields
            fields, anon = [], None
            for c in r.cursor.get_children():
                if c.kind == K.FIELD_DECL:
                    nm = c.spelling
                    t = self.of_decl(c, r.name, nm)
                    width = c.get_bitfield_width() if c.is_bitfield() else None
                    if not nm or '(' in nm:
                        if width is not None:
                            continue
                        nm = ''
                    elif anon is not None and t == ('rec', anon):
                        anon = None
                    fields.append((nm, t, width))
                elif c.kind in (K.STRUCT_DECL, K.UNION_DECL) and c.is_anonymous_record_decl():
                    # A member without a name: written inside the class as it is.
                    sub = self.record(c, r.name, 'anon')
                    if not sub.union:
                        raise Unsupported('struct without a name inside a union or struct')
                    fields.append(('', ('rec', sub), None))
            r.fields = fields
        return r.fields

    def size(self, t):
        """Size in Calico C (no padding of its own: pad members are added)."""
        k = t[0]
        if k == 'int':
            return t[1]
        if k in ('float', 'ptr'):
            return 8
        if k == 'arr':
            return t[2] * self.size(t[1])
        if k == 'rec':
            return self.layout(t[1])[1]
        raise Unsupported('size of ' + k)

    def align(self, t):
        k = t[0]
        if k == 'arr':
            return self.align(t[1])
        if k == 'rec':
            return max([self.align(f[1]) for f in self.fields(t[1])] or [1])
        return self.size(t)

    def offset(self, path):
        """'CClass.member.member' -> the byte offset in Calico C."""
        parts = path.split('.')
        r, at = self.names[parts[0]], 0
        for name in parts[1:]:
            found = self.member(r, name)
            if found is None:
                raise Unsupported('offset of ' + path)
            at += found[0]
            if found[1][0] == 'rec':
                r = found[1][1]
        return at

    def member(self, r, want):
        """(offset, type) of a member, also inside unions without a name; else None."""
        at = 0
        for m in self.layout(r)[0]:
            if m[0] == 'pad':
                at += m[1]
                continue
            name, t, _ = m
            if name.rstrip('_') == want.rstrip('_'):
                return at, t
            if not name:
                inner = self.member(t[1], want)
                if inner:
                    return at + inner[0], inner[1]
            if not r.union:
                at += self.size(t)
        return None

    def layout(self, r):
        """([member or ('pad', n)], size). Members sit where C would put them."""
        if r.size is not None:
            return r.size
        fields = self.fields(r)
        out, at, most, biggest = [], 0, 1, 0
        for name, t, width in fields:
            if width is not None:
                t = ('int', 1 if width <= 8 else 4, False)
            a = self.align(t)
            most = max(most, a)
            n = self.size(t)
            if r.union:
                biggest = max(biggest, n)
            else:
                if at % a:
                    out.append(('pad', a - at % a))
                    at += a - at % a
                at += n
            out.append((name, t, width))
        if r.union:
            at = biggest
        if at % most and not r.union:
            out.append(('pad', most - at % most))
            at += most - at % most
        r.size = (out, at)
        return r.size

    # ---- text
    def base(self, t):
        """Type text for a class, basic type or pointer to them: 'U8 **', 'CFoo *'."""
        stars = 0
        while t[0] == 'ptr':
            if t[1][0] == 'fn':
                # A function pointer where only a data pointer can be written.
                t = ('ptr', U8)
            if t[1][0] == 'arr':
                t = ('ptr', t[1][1])
            t = t[1]
            stars += 1
        k = t[0]
        if k == 'int':
            name = ('I' if t[2] else 'U') + str(8 * t[1])
        elif k == 'float':
            name = 'F64'
        elif k == 'void':
            name = 'U8' if stars else 'U0'
        elif k == 'rec':
            name = t[1].name
            self.used.add(name)
        elif k == 'fn':
            name = 'U8'
        else:
            raise Unsupported('type text of ' + k)
        return name + (' ' + '*' * stars if stars else '')

    def declare(self, t, name, noreg=False):
        """A declaration statement (without initialiser) for ir.py."""
        dims = ''
        while t[0] == 'arr':
            dims += '[%d]' % t[2]
            t = t[1]
        if is_fnptr(t):
            _, ret, params, variadic = t[1]
            ptext = []
            for i, p in enumerate(params):
                if p[0] in ('arr', 'rec'):      # a structure goes as a pointer to a copy
                    p = ('ptr', p[1] if p[0] == 'arr' else p)
                ptext.append(self._param(p, 'p%d' % i))
            if variadic:
                ptext.append('...')
            if dims:    # Calico C has no such declaration: the same as a member of a class
                return ('decl', 'U8 *', name, dims, None)
            return ('fnptr', noreg, self.base(ret), name,
                    ','.join(ptext), dims)
        return ('decl', self.base(t) + (' noreg' if noreg else ''), name, dims, None)

    def _param(self, t, name):
        s = self.base(t)
        return s + ('' if s.endswith('*') else ' ') + name

    def cls(self, t):
        """The class Calico C gives a value of this declared type (OptFixupBinaryOp1)."""
        k = t[0]
        if k == 'int':
            return ('I' if t[2] else 'U') + str(8 * t[1])
        if k == 'float':
            return 'F64'
        return 'P'

    def sizeof_ir(self, t):
        k = t[0]
        if k == 'int':
            return ('num', str(t[1]))
        if k == 'float':
            return ('num', '8')
        if k == 'ptr':
            return ('sizeof', 'U8 *')
        if k == 'rec':
            return ('sizeof', self.base(t))
        if k == 'arr':
            inner = self.sizeof_ir(t[1])
            if inner == ('num', '1'):
                return ('num', str(t[2]))
            return ('bin', '*', ('num', str(t[2])), inner)
        raise Unsupported('sizeof ' + k)


def ty_int(n):
    """Is this node's type an integer?"""
    return n.type.get_canonical().kind in _INTS

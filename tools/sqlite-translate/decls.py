"""Everything around the converted functions: constants, classes, global variables, prototypes,
the tables SqInitTables() fills, stand-ins for functions not translated yet, and the files.

Global variables: only arrays of whole numbers and of strings get a starting value in their
declaration. Everything else is cleared and set by code in SqInitTables(), because a function's
address in a starting value isn't relocated in a compiled file (probe P14), and because Calico C
wants every member of a structure spelled out.
"""
import os, re

from clang.cindex import CursorKind as K

import conv
import ir
import types_ as ty
from cfront import Unsupported

HEADER = '''//%s - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.
'''


def prototype(t, name, cursor):
    """'U8 * name(I64 a, ...)' and the name of the return type."""
    unit, types = t.unit, t.types
    f = conv.Func(unit, cursor)
    rt = types.of(cursor.result_type)
    if rt[0] == 'rec':
        raise Unsupported('structure returned by value')
    ret = 'U8 *' if ty.is_fnptr(rt) else types.base(rt)
    parts = []
    for i, p in enumerate(cursor.get_arguments()):
        pt = types.of(p.type)
        if pt[0] == 'arr':
            pt = ('ptr', pt[1])
        if pt[0] == 'fn':
            pt = ('ptr', pt)
        if pt[0] == 'rec':
            raise Unsupported('structure parameter passed by value')
        pname = unit.rename(p.spelling) if p.spelling else 'p%d' % i
        if pname in types.names or pname in unit.constants:
            pname += '_'
        parts.append(ir.declaration(types.declare(pt, pname)))
    if cursor.type.get_canonical().kind.name == 'FUNCTIONPROTO' \
            and cursor.type.get_canonical().is_function_variadic():
        parts.append('...')
    f = ret + ('' if ret.endswith('*') else ' ') + name
    return '%s(%s)' % (f, ', '.join(parts)), ret


def checked(node, types):
    """The text of an expression that is read back the same."""
    text = ir.show(node)
    r = ir.Reader(text, types)
    got = r.expr()
    if got != node or r.tok:
        raise Unsupported('CHECK: initialiser ' + text[:80])
    return text


class Globals:
    def __init__(self, t):
        self.t = t
        self.done = {}          # name -> (declaration line, needs, init statements)
        self.temps = []

    def type_names(self):
        return set(self.t.types.names) | {'U0', 'U8', 'I8', 'U16', 'I16', 'U32', 'I32', 'U64',
                                          'I64', 'F64'}

    def add(self, name, cursor):
        t = self.t
        ct = t.types.of(cursor.type)
        cursor = cursor.get_definition() or cursor
        init = t.front.initializer(cursor)
        ct = t.types.of(cursor.type)
        if ct[0] == 'arr' and re.search(r'sizeof|\bSZ_',
                                        t.front.text(cursor).split('=')[0]):
            raise Unsupported('global array sized by a structure size')
        f = conv.Func(t.unit, cursor)
        f.pre = []
        d = t.types.declare(ct, name)
        needs, code = [], []
        line = None
        if init is not None:
            text = self.plain_table(f, ct, init, needs)
            if text is not None:
                line = ir.declaration(d) + '=\n' + text + ';'
        if line is None:
            line = ir.declaration(d) + ';'
            place = ('name', name)
            if ct[0] == 'arr':
                head = place
            else:
                head = ('un', '&', place)
            code.append(('expr', ('call', ('name', 'MemSet'),
                                  [head, ('num', '0'), t.types.sizeof_ir(ct)])))
            if init is not None:
                self.fill(f, place, ct, init, code)
        if f.temps:
            raise Unsupported('initialiser that needs a helper variable')
        ir.Reader('{%s}' % '\n'.join(ir.write(code, 0, [])), self.type_names()).block()
        self.done[name] = (line, needs, code)

    def plain_table(self, f, ct, init, needs):
        """'{1,2,3}' for an array of whole numbers or strings, else None."""
        if ct[0] != 'arr':
            return None
        elem = ct[1]
        n = f.strip_all(init)
        if elem == ty.U8 and n.kind == K.STRING_LITERAL:
            b = conv.str_bytes(n.spelling)
            return self.listing([str(x) for x in (b + bytes(ct[2]))[:ct[2]]])
        if n.kind != K.INIT_LIST_EXPR:
            return None
        items = list(n.get_children())
        if len(items) > ct[2]:
            return None
        out = []
        for x in items:
            if elem[0] == 'arr':
                s = self.plain_table(f, elem, x, needs)
            elif elem[0] == 'int' or elem[0] == 'ptr' and elem[1] == ty.U8:
                s = None
                e = f.value(x)
                if f.pre:
                    raise Unsupported('initialiser with statements')
                if elem[0] == 'int' and e.const is not None \
                        or elem[0] == 'ptr' and (e.node[0] == 'str' or e.const == 0
                                                 or e.node == ('name', 'NULL')):
                    s = checked(e.node, self.type_names())
            else:
                return None
            if s is None:
                return None
            out.append(s)
        zero = '0'
        if elem[0] == 'arr':
            if len(out) < ct[2]:
                return None
        out += [zero] * (ct[2] - len(out))
        return self.listing(out)

    @staticmethod
    def listing(items):
        lines, line = [], ' '
        for i, x in enumerate(items):
            s = x + (',' if i < len(items) - 1 else '')
            if len(line) + len(s) > 96 or '\n' in s:
                lines.append(line.rstrip())
                line = ' '
            line += s
        lines.append(line.rstrip())
        return '{\n%s}' % '\n'.join(x for x in lines if x)

    def fill(self, f, place, ct, init, code):
        """Assignments for every place of an initialiser that isn't zero."""
        n = f.strip_all(init)
        if ct[0] == 'arr':
            if n.kind == K.STRING_LITERAL:
                b = conv.str_bytes(n.spelling)
                code.append(('expr', ('call', ('name', 'MemCpy'), [
                    place, ('str', conv.str_text(b)), ('num', str(min(len(b) + 1, ct[2])))])))
                return
            if n.kind != K.INIT_LIST_EXPR:
                raise Unsupported('initialiser of an array')
            items = list(n.get_children())
            if len(items) > ct[2]:
                raise Unsupported('initialiser without its inner braces')
            for i, x in enumerate(items):
                self.fill(f, ('idx', place, ('num', str(i))), ct[1], x, code)
            return
        if ct[0] == 'rec':
            r = ct[1]
            if n.kind != K.INIT_LIST_EXPR:
                if f.fr.evaluate(n) == ('int', 0):
                    return
                raise Unsupported('structure initialised from an expression')
            items = list(n.get_children())
            fields = f.ty.fields(r)
            if r.union:
                if not items:
                    return
                fields = fields[:1]
            if len(items) > len(fields):
                raise Unsupported('initialiser without its inner braces')
            for (name, ft, width), x in zip(fields, items):
                if x.kind == K.UNEXPOSED_EXPR and any(
                        c.kind == K.MEMBER_REF for c in x.get_children()):
                    raise Unsupported('designated initialiser')
                if not name:
                    if f.fr.evaluate(f.strip_all(x)) == ('int', 0):
                        continue
                    raise Unsupported('initialiser of a member without a name')
                self.fill(f, ('mem', place, '.', self.t.unit.rename(name)), ft, x, code)
            return
        e = f.value(init)
        if f.pre:
            raise Unsupported('initialiser with statements')
        if e.const == 0 or e.node == ('name', 'NULL'):
            return
        code.append(('expr', ('asg', '=', place, e.node)))


def mentioned(t):
    """Names of the classes a member's type needs to know of."""
    while t[0] in ('ptr', 'arr'):
        t = t[1]
    if t[0] == 'rec':
        yield t[1].name
    elif t[0] == 'fn':
        for x in [t[1]] + t[2]:
            yield from mentioned(x)


def classes(t):
    """Forward declarations and definitions, members that are inside others first."""
    types = t.types
    seen, order = set(), []

    def need(r):
        if r.name in seen:
            return
        seen.add(r.name)
        types.used.add(r.name)
        for _, ft, _ in types.fields(r):
            x = ft
            while x[0] == 'arr':
                x = x[1]
            if x[0] == 'rec':
                need(x[1])
            else:
                types.declare(ft, 'x')      # marks what it points at
        if r.fields:
            order.append(r)

    while True:
        todo = [types.names[n] for n in sorted(types.used) if n not in seen]
        if not todo:
            break
        for r in todo:
            need(r)

    out = []
    defined, early = set(), set()
    for r in order:
        defined.add(r.name)
        for _, ft, _ in types.fields(r):
            for name in mentioned(ft):
                if name not in defined:
                    early.add(name)
    early |= set(types.used) - defined
    for name in sorted(early):
        r = types.names[name]
        out.append('extern %s %s;' % ('union' if r.union else 'class', name))
    out.append('')
    for r in order:
        members, size = types.layout(r)
        out.append('%s %s' % ('union' if r.union else 'class', r.name))
        out.append('{//%d bytes' % size)
        pads = 0
        for m in members:
            if m[0] == 'pad':
                pads += 1
                out.append('  U8 sq_pad%d[%d];' % (pads, m[1]))
                continue
            name, ft, width = m
            if not name:                    # a union without a name, written out here
                out.append('  union {')
                for n2, t2, _ in types.fields(ft[1]):
                    if not n2:
                        raise Unsupported('unions without a name inside each other')
                    out.append('    %s;' % ir.declaration(types.declare(t2, t.unit.rename(n2))))
                out.append('  };')
                continue
            if ty.is_fnptr_array(ft):
                out.append('  U8 *%s[%d];  //function addresses' % (t.unit.rename(name), ft[2]))
                continue
            note = '  //%d bits in C' % width if width is not None else ''
            out.append('  %s;%s' % (ir.declaration(types.declare(ft, t.unit.rename(name))), note))
        out.append('};')
        out.append('')
    return out


def stub(proto, ret, name, unused):
    body = ''.join('  no_warn %s;\n' % x for x in unused) + '  SqStub("%s");' % name
    if ret != 'U0':
        body += '\n  return 0;'
    return '%s\n{\n%s\n}' % (proto, body)


def write_unit(t, files, out, have=()):
    os.makedirs(out, exist_ok=True)
    unit, types = t.unit, t.types
    selected = [f + '.c' for f in files]
    texts = {f: [] for f in selected}
    translated, failed = set(), []
    order = []
    for where, c in t.functions():
        if where not in selected:
            continue
        try:
            text, override = t.convert(c)
            texts[where].append(text)
            name = unit.rename(c.spelling)
            translated.add(name)
            order.append(name)
        except Unsupported as x:
            failed.append((c.spelling, str(x)))

    # Globals, and what their starting values name, until nothing new turns up.
    globs = Globals(t)
    while True:
        todo = [n for n in unit.globals if n not in globs.done]
        if not todo:
            break
        for name in todo:
            try:
                globs.add(name, unit.globals[name])
            except Unsupported as x:
                failed.append(('variable ' + name, str(x)))
                d = types.declare(types.of(unit.globals[name].type), name)
                globs.done[name] = (ir.declaration(d) + ';  //NOT INITIALISED', [], [])

    protos, stubs = [], []
    for name in sorted(unit.functions):
        try:
            proto, ret = prototype(t, name, unit.functions[name])
        except Unsupported as x:
            failed.append(('prototype ' + name, str(x)))
            continue
        protos.append((name, 'extern %s;' % proto))
        if name not in translated and name not in have:
            unused = [unit.rename(p.spelling) for p in unit.functions[name].get_arguments()
                      if p.spelling]
            unused = [x + '_' if x in types.names or x in unit.constants else x for x in unused]
            if '...' in proto:
                unused += ['argc', 'argv']
            stubs.append(stub(proto, ret, name, unused))
    class_text = classes(t)

    defines = ['#define %s %s' % (n, '(%d)' % v if v < 0 else v if v < 1000000 else '0x%X' % v)
               for n, v in sorted(unit.constants.items())]

    def save(name, lines):
        with open(os.path.join(out, name), 'w') as f:
            f.write(HEADER % name + '\n' + '\n'.join(lines) + '\n;;\n')

    # An extern that nothing uses before the definition gets a warning: leave it out.
    code = '\n'.join(stubs + [x for parts in texts.values() for x in parts])
    code = re.sub(r'//[^\n]*|"(?:\\.|[^"\\\n])*"', ' ', code)
    first = {}
    for m in re.finditer(r'\b\w+\b', code):
        first.setdefault(m[0], m.start())
    at_definition = {m[1]: m.start(1) for m in
                     re.finditer(r'^[A-Za-z_][\w ]*?\**(\w+)\(', code, re.M)}
    needed = [line for name, line in protos
              if name not in at_definition or first.get(name) != at_definition[name]]
    save('Sqlite.HH', defines + [''] + class_text + needed)

    # Arrays whose address is in another's starting value come first.
    data, seen = [], set()

    def emit(name):
        if name in seen:
            return
        seen.add(name)
        line, needs, _ = globs.done[name]
        for n in needs:
            emit(n)
        data.append(line)
    for name in sorted(globs.done):
        emit(name)
    save('Globals.HC', data)
    for f, parts in texts.items():
        save(f[:-2] + '.HC', ['\n\n'.join(parts)])
    save('Stubs.HC', stubs)

    init = []
    for name in sorted(globs.done):
        code = globs.done[name][2]
        if code:
            init.append('U0 SqInit_%s()\n{' % name)
            init += ir.write(code, 1, [])
            init.append('}\n')
    init.append('U0 SqInitTables()\n{//Once, before anything else of the database is used.')
    init += ['  SqInit_%s;' % n for n in sorted(globs.done) if globs.done[n][2]]
    init.append('}')
    save('Init.HC', init)

    names = ['Runtime', 'Sqlite.HH', 'Globals', 'Stubs'] + [f[:-2] for f in selected] + ['Init']
    save('MakeSqlite.HC', ['Cd(__DIR__);;'] + ['#include "%s"' % n for n in names])

    print('%d functions translated, %d stand-ins, %d classes, %d constants, %d variables'
          % (len(translated), len(stubs), len(types.used), len(unit.constants), len(globs.done)))
    for what, why in failed:
        print('  NOT %s: %s' % (what, why))

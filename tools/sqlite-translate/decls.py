"""Everything around the converted functions: constants, classes, global variables, prototypes,
the tables SqInitTables() fills, stand-ins for functions not translated yet, and the files.

Global variables: each at the top of its original file's .HC. Only arrays of whole numbers and of strings get a starting value in their
declaration. Everything else is cleared and set by code in SqInitTables(), because a function's
address in a starting value isn't relocated in a compiled file (probe P14), and because Calico C
wants every member of a structure spelled out.
"""
import os, re, shutil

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


# Cmp starts from nothing, not even I64: the kernel's headers come first, as Compiler.PRJ
# includes them.
PROJECT = [
    '//Cmp("Sqlite") makes Sqlite.BIN.Z. MakeSqlite.HC does that and loads it.',
    '#include "/System/Kernel/KernelA.HH"',
    '#include "/System/Compiler/CompilerA.HH"',
    '#exe {Option(OPTf_EXTERNS_TO_IMPORTS,ON);};',
    '#include "/System/Kernel/KernelB.HH"',
    '#include "/System/Kernel/KernelC.HH"',
    '//Adam\'s function (Settings), for overrides/osLocaltime.HC; in memory it is already known',
    'extern I64 SetNum(U8 *name,I64 dft,I64 lo,I64 hi);',
    '#exe {Option(OPTf_EXTERNS_TO_IMPORTS,OFF);};',
    '#include "Files"',
]

MAKE = [
    '//#include this file to use the database: it loads Sqlite.BIN.Z, compiling it first if it',
    '//isn\'t there. Delete Sqlite.BIN.Z after changing a source file. A program then gives each',
    '//function it calls one extern, with the classes and constants of Sqlite.HH.',
    '//The loaded names belong to the task that included this; a second include is not guarded.',
    'Cd(__DIR__);;',
    'if (!FileFind("Sqlite.BIN.Z"))',
    '  Cmp("Sqlite",,"Sqlite");',
    'Load("Sqlite");',
    'extern U0 SqInitTables();',
    'SqInitTables;  //the variables whose starting values are set by code',
]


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
            pt = ('ptr', pt)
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
        cursor = cursor.get_definition() or cursor
        init = t.front.initializer(cursor)
        ct = t.types.of_decl(cursor)
        f = conv.Func(t.unit, cursor)
        f.pre = []
        d = t.types.declare(ct, name)
        code = []
        line = None
        if init is not None:
            text = self.plain_table(f, ct, init)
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
        wrong = ir.check_body('{%s}' % '\n'.join(ir.write(code, 0, [])), code,
                              self.type_names())
        if wrong:
            raise Unsupported('CHECK: ' + wrong[:300])
        self.done[name] = (line, code)

    def plain_table(self, f, ct, init):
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
                s = self.plain_table(f, elem, x)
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


def parameters(t, cursor, proto):
    """The names a prototype's parameters have, for a stand-in's no_warn."""
    out = []
    for i, p in enumerate(cursor.get_arguments()):
        x = t.unit.rename(p.spelling) if p.spelling else 'p%d' % i
        out.append(x + '_' if x in t.types.names or x in t.unit.constants else x)
    return out + (['argc', 'argv'] if '...' in proto else [])


def stub(proto, ret, name, unused):
    body = ''.join('  no_warn %s;\n' % x for x in unused) + '  SqStub("%s");' % name
    if ret != 'U0':
        body += '\n  return 0;'
    return '%s\n{\n%s\n}' % (proto, body)


def public_constants(t):
    """The whole-number constants of sqlite3.h: a program that uses the database needs them
    also where the translation itself never does."""
    bodies = {}
    fr = t.front
    for c in fr.tu.cursor.get_children():
        if c.kind == K.MACRO_DEFINITION and fr.in_main(c) and c.spelling.startswith('SQLITE_') \
                and fr.file_of(c.extent.start.offset) == 'sqlite3.h':
            text = fr.text(c)[len(c.spelling):]
            bodies[c.spelling] = re.sub(r'/\*.*?\*/', ' ', text, flags=re.S).strip()
    values = {}

    def value(name, seen=()):
        if name in values:
            return values[name]
        body = bodies.get(name)
        if not body or name in seen or not re.fullmatch(r'[\s\w()|<+\-]+', body):
            return None
        out = []
        for word in re.findall(r'\w+|<<|[()|+\-]|\S', body):
            if re.fullmatch(r'0[xX][0-9a-fA-F]+|[1-9]\d*|0', word):
                out.append(str(int(word, 0)))
            elif word in ('<<', '(', ')', '|', '+', '-'):
                out.append(word)
            else:
                v = value(word, seen + (name,))
                if v is None:
                    return None
                out.append('(%d)' % v)
        try:
            values[name] = eval(' '.join(out), {'__builtins__': {}})
        except (SyntaxError, TypeError):
            return None
        return values[name]

    for n in bodies:
        value(n)
    return values


def variables(t):
    """Every variable of file scope that has its storage here: {name: cursor}."""
    out = {}
    for c in t.front.tu.cursor.get_children():
        if c.kind != K.VAR_DECL or not t.front.in_main(c):
            continue
        d = c.get_definition() or c
        if d.storage_class.name == 'EXTERN' and t.front.initializer(d) is None:
            continue
        out[t.unit.rename(d.spelling)] = d
    return out


def words(code):
    """{name: how often} of a text of Calico C, comments and strings left out."""
    code = re.sub(r'//[^\n]*|"(?:\\.|[^"\\\n])*"', ' ', code)
    return set(re.findall(r'\b[A-Za-z_]\w*\b', code))


def late_addresses(texts, names):
    """Cmp refuses '&F' while F is only declared (in memory it is right). Where a function's
    address is taken at or before its definition, a variable stands for it, which
    SqInitTables(), compiled after everything, fills. Returns the names that need one.

    texts: {file: [function text]}, changed in place; names: {file: [their names]}."""
    order = [(f, i, n) for stem in dict.fromkeys(x.rsplit('.', 1)[0] for x in texts)
             for f in texts if f.rsplit('.', 1)[0] == stem for i, n in enumerate(names[f])]
    later = {n for _, _, n in order}
    taken = set()
    token = re.compile(r'(//[^\n]*|"(?:\\.|[^"\\\n])*"|\'(?:\\.|[^\'\\\n])*\')|(?<!&)&(\w+)\b')

    def swap(m):
        if m[2] in later:
            taken.add(m[2])
            return 'sq_fn_' + m[2]
        return m[0]

    for f, i, name in order:
        texts[f][i] = token.sub(swap, texts[f][i])
        later.discard(name)
    return sorted(taken)


# The functions the code generator recurses through, and what each returns when the task's
# stack is nearly used up (runtime/Runtime.HC, SqStackLow).
GUARDS = {'sqlite3Select': 1, 'codeRowTrigger': 0}


def os_layer():
    return os.path.join(os.path.dirname(os.path.abspath(__file__)), 'runtime', 'os_calicos.HC')


def write_unit(t, files, out, have=()):
    os.makedirs(out, exist_ok=True)
    unit, types = t.unit, t.types
    texts = {f: [] for f in files}
    names_of = {f: [] for f in files}
    translated, failed, overrides = set(), [], []
    for where, c in t.functions():
        if where not in texts:
            if len(files) == len(t.all_files):
                failed.append((c.spelling, 'in %s, which is not in the list of files' % where))
            continue
        try:
            text, override = t.convert(c)
            if c.spelling in GUARDS:
                head, brace, body = text.partition('\n{\n')
                assert brace and '*pParse' in head, c.spelling
                text = (head + brace + '  if (SqStackLow) {\n'
                        '    sqlite3ErrorMsg(pParse,SQ_TOO_DEEP);\n'
                        '    return %d;\n  }\n' % GUARDS[c.spelling] + body)
            texts[where].append(text)
            names_of[where].append(unit.rename(c.spelling))
            translated.add(unit.rename(c.spelling))
            if override:
                overrides.append(c.spelling)
        except Unsupported as x:
            failed.append((c.spelling, str(x)))

    # Variables: all of the original's (or the chosen files'), then what their starting
    # values and the functions name, until nothing new turns up.
    everything = len(files) == len(t.all_files)
    for name, d in variables(t).items():
        if everything or t.front.file_of(d.extent.start.offset) in texts:
            unit.globals.setdefault(name, d)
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
                globs.done[name] = (ir.declaration(d) + ';  //NOT INITIALISED', [])

    protos, stubs = [], []
    for name in sorted(unit.functions):
        try:
            proto, ret = prototype(t, name, unit.functions[name])
        except Unsupported as x:
            failed.append(('prototype ' + name, str(x)))
            continue
        protos.append((name, 'extern %s;' % proto))
        if name not in translated and name not in have:
            stubs.append(stub(proto, ret, name, parameters(t, unit.functions[name], proto)))
    class_text = classes(t)
    late = late_addresses(texts, names_of)

    constants = public_constants(t)
    constants.update(unit.constants)
    defines = ['#define %s %s' % (n, '(%d)' % v if v < 0 else v if v < 1000000 else '0x%X' % v)
               for n, v in sorted(constants.items())]

    def save(name, lines, note=None):
        with open(os.path.join(out, name), 'w') as f:
            f.write(HEADER % name + (note or '') + '\n' + '\n'.join(lines) + '\n;;\n')

    # A variable is declared at the top of its original file's .HC. One that a file included
    # earlier names must be declared before that: those few go to Globals.HC.
    used = {f: words('\n'.join(parts)) for f, parts in texts.items()}
    place = {}
    for name in globs.done:
        d = unit.globals[name]
        home = t.front.file_of(d.extent.start.offset)
        first = next((f for f in files if name in used[f]), None)
        if home not in texts or first and files.index(first) < files.index(home):
            home = None
        place[name] = home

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

    save('Globals.HC', [globs.done[n][0] for n in sorted(globs.done) if place[n] is None]
         + (['//Addresses of functions defined further down (Cmp can\'t take them there).']
            + ['U8 *sq_fn_%s;' % n for n in late] if late else []))
    save('Stubs.HC', stubs)
    names = ['Runtime', 'Sqlite.HH', 'Globals', 'Stubs']
    stems = {}              # pragma.h and pragma.c share one output file
    for f in texts:
        stems.setdefault(f.rsplit('.', 1)[0], []).append(f)
    for stem, sources in stems.items():
        data = [globs.done[n][0] for f in sources for n in sorted(globs.done) if place[n] == f]
        parts = [x for f in sources for x in texts[f]]
        if not data and not parts:
            continue
        note = '//Made from parse.y by lemon: change the grammar there.\n' \
            if stem == 'parse' else None
        save(stem + '.HC', data + ([''] if data and parts else [])
             + (['\n\n'.join(parts)] if parts else []), note)
        names.append(stem)

    init, filled = [], []
    for name in sorted(globs.done):
        code = globs.done[name][1]
        if code:
            filled.append(name)
            init.append('U0 SqInit_%s()\n{' % name)
            init += ir.write(code, 1, [])
            init.append('}\n')
    for i in range(0, len(late), 40):     # in parts, to keep the functions small
        init.append('U0 SqInitAddr%d()\n{' % (i // 40))
        init += ['  sq_fn_%s=&%s;' % (n, n) for n in late[i:i + 40]]
        init.append('}\n')
    init.append('U0 SqInitTables()\n{//Once, before anything else of the database is used.')
    init += ['  SqInitAddr%d;' % (i // 40) for i in range(0, len(late), 40)]
    init += ['  SqInit_%s;' % n for n in filled]
    init.append('}')
    save('Init.HC', init)
    with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'runtime',
                           'Runtime.HC')) as f:
        runtime = f.read()
    with open(os.path.join(out, 'Runtime.HC'), 'w') as f:
        f.write(HEADER % 'Runtime.HC'
                + '//This file is a copy of tools/sqlite-translate/runtime/Runtime.HC, which is\n'
                + '//written by hand: change it there.\n\n' + runtime)

    # The operating system layer has no original: it is written by hand, next to Runtime.HC, and
    # only the complete translation has what it needs.
    if everything:
        with open(os_layer()) as f:
            layer = f.read()
        with open(os.path.join(out, 'os_calicos.HC'), 'w') as f:
            f.write(HEADER % 'os_calicos.HC'
                    + '//This file is a copy of tools/sqlite-translate/runtime/os_calicos.HC, which is\n'
                    + '//written by hand: change it there.\n\n' + layer)
        names.append('os_calicos')
        for name in ('Api', 'Omitted'):
            with open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 'runtime',
                                   name + '.HC')) as f:
                text = f.read()
            with open(os.path.join(out, name + '.HC'), 'w') as f:
                f.write(HEADER % (name + '.HC')
                        + '//This file is a copy of tools/sqlite-translate/runtime/%s.HC, which is\n'
                        '//written by hand: change it there.\n\n' % name + text + ';;\n')
            names.append(name)

    # The same list twice: Files.HC compiles everything in memory, Sqlite.PRJ to a file.
    save('Files.HC', ['Cd(__DIR__);;'] + ['#include "%s"' % n for n in names + ['Init']])
    save('Sqlite.PRJ', PROJECT)
    save('MakeSqlite.HC', MAKE)

    print('%d functions translated (%d of them overrides: %s), %d stand-ins, %d classes, '
          '%d constants, %d variables (%d filled by SqInitTables, %d in Globals.HC)'
          % (len(translated), len(overrides), ' '.join(overrides), len(stubs), len(types.used),
             len(constants), len(globs.done), len(filled),
             sum(1 for n in place if place[n] is None)))
    for name, (c_size, here) in sorted(unit.resized.items()):
        print('  array %s: %d places in C, %d here' % (name, c_size, here))
    for what, why in failed:
        print('  NOT %s: %s' % (what, why))
    print('%d function addresses go through a variable' % len(late))
    return globs, place, sorted(translated)

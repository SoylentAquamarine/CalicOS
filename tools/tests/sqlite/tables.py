#!/usr/bin/env python3
"""Step 7's test: every variable of the translation holds what it holds in the original.

    tables.py [--ref DIR] [--yardstick DIR] [--base IMAGE]

1. translate everything into build/sq/out;
2. make a small program of it: Runtime, the declarations, a stand-in for every function, the
   variables and SqInitTables(), and a generated dumper that writes one line for each number,
   address and bit field of each variable;
3. compile and run that in CalicOS;
4. read the same places out of the yardstick (the original compiled by clang, convtest.py)
   and compare. Addresses are compared by what they point at: a function's or variable's
   name, or the bytes of the string.

Each class's sizeof is compared with the converter's figure as well.

Steps 2 and 3 are done twice: with stand-ins, compiled in memory; and with the whole
translation, compiled to a file by Cmp and loaded (build/sq/loaded), where the addresses in
tables are set by the loader and by SqInitTables().

This proves the declarations compile and the starting values arrive; it says nothing about the
functions. Nothing of the original is in the repository.
"""
import argparse, ctypes as C, os, re, struct, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(TOP, 'tools', 'sqlite-translate'))
sys.path.insert(0, HERE)
from clang.cindex import CursorKind as K, TypeKind as T          # noqa: E402
import convtest                                                  # noqa: E402
import decls                                                     # noqa: E402
import translate                                                 # noqa: E402

SMALL = 0x100000        # below this a pointer is a number (SQLITE_INT_TO_PTR)
# Places where the yardstick is rightly different (built without the translation's own options).
EXPECTED = {
    'aHardLimit[3]': 'SQLITE_MAX_EXPR_DEPTH is 100 in the translation',
}

DUMPER = r'''//made by tables.py
U8 *tb_text,*tb_at;
U8 *tb_name[4096],*tb_addr[4096];
I64 tb_size[4096],tb_elem[4096],tb_count=0;

U0 TbOut(U8 *fmt,...)
{
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n=StrLen(s);
  MemCpy(tb_at,s,n+1);
  tb_at+=n;
  Free(s);
}

U0 TbSym(U8 *name,U8 *addr,I64 size,I64 elem)
{//A variable (size>0) or a function (size 0) an address may point at.
  tb_name[tb_count]=name;
  tb_addr[tb_count]=addr;
  tb_size[tb_count]=size;
  tb_elem[tb_count]=elem;
  tb_count++;
}

U0 TbI(U8 *path,I64 v)
{
  TbOut("%s %d\n",path,v);
}

U0 TbII(U8 *path,I64 i,I64 v)
{
  TbOut("%s[%d] %d\n",path,i,v);
}

U0 TbP(U8 *path,U8 *p)
{
  I64 i,off;
  if (p>=0 && p<0x100000) {
    TbOut("%s N %d\n",path,p);
    return;
  }
  for (i=0;i<tb_count;i++) {
    off=p-tb_addr[i];
    if (!off && !tb_size[i]) {
      TbOut("%s F %s\n",path,tb_name[i]);
      return;
    }
    if (off>=0 && off<tb_size[i]) {
      TbOut("%s & %s %d %d\n",path,tb_name[i],off/tb_elem[i],off%tb_elem[i]);
      return;
    }
  }
  TbOut("%s S ",path);
  while (*p)
    TbOut("%02X",*p++);
  TbOut("\n");
}

U0 TbPI(U8 *path,I64 i,U8 *p)
{
  U8 *s=MStrPrint("%s[%d]",path,i);
  TbP(s,p);
  Free(s);
}
'''


class Walk:
    """One variable, walked in the converter's types and in clang's side by side."""

    def __init__(self, unit, read, pointer):
        self.u, self.types = unit, unit.types
        self.read, self.pointer = read, pointer     # the yardstick's memory
        self.code, self.want = [], []

    def put(self, path, value):
        self.want.append('%s %s' % (path, value))

    def walk(self, ct, cl, path, at):
        cl = cl.get_canonical()
        k = ct[0]
        if k == 'int':
            v = int.from_bytes(self.read(at, ct[1]), 'little', signed=ct[2])
            v = v - (1 << 64) if v >= 1 << 63 else v
            self.code.append('TbI("%s",%s);' % (path, path))
            self.put(path, v)
        elif k == 'float':
            self.code.append('TbI("%s",*(&%s)(I64 *));' % (path, path))
            n = cl.get_size()           # C's float has 4 bytes: compare as the F64 it is here
            v = struct.unpack('<f' if n == 4 else '<d', self.read(at, n))[0]
            self.put(path, struct.unpack('<q', struct.pack('<d', v))[0])
        elif k == 'ptr':
            self.code.append('TbP("%s",%s);' % (path, path))
            self.put(path, self.pointer(int.from_bytes(self.read(at, 8), 'little', signed=True)))
        elif k == 'arr':
            elem = cl.get_array_element_type()
            step = elem.get_canonical().get_size()
            n = ct[2]
            if n != cl.get_array_size():
                sys.exit('tables: %s has %d places, %d in C' % (path, n, cl.get_array_size()))
            if ct[1][0] in ('int', 'ptr'):
                f = 'TbII' if ct[1][0] == 'int' else 'TbPI'
                self.code.append('for (i=0;i<%d;i++)\n    %s("%s",i,%s[i]);' % (n, f, path, path))
                for i in range(n):
                    raw = self.read(at + i * step, step)
                    if ct[1][0] == 'int':
                        v = int.from_bytes(raw, 'little', signed=ct[1][2])
                        v = v - (1 << 64) if v >= 1 << 63 else v
                    else:
                        v = self.pointer(int.from_bytes(raw, 'little', signed=True))
                    self.put('%s[%d]' % (path, i), v)
            else:
                for i in range(n):
                    self.walk(ct[1], elem, '%s[%d]' % (path, i), at + i * step)
        elif k == 'rec':
            self.record(ct[1], cl, path, at)
        else:
            sys.exit('tables: %s: type %s' % (path, k))

    def record(self, r, cl, path, at):
        mine = {}

        def gather(rec):
            for name, t, width in self.types.fields(rec):
                if name:
                    mine[name] = (t, width)
                else:
                    gather(t[1])
        gather(r)
        for f in cl.get_fields():
            bit = f.get_field_offsetof()
            name = f.spelling
            if not name or '(' in name:
                if not f.is_bitfield():
                    self.record(r, f.type.get_canonical(), path, at + bit // 8)
            else:
                t, width = mine[name]
                p = '%s.%s' % (path, self.u.rename(name))
                if f.is_bitfield():
                    n = f.get_bitfield_width()
                    raw = int.from_bytes(self.read(at + bit // 8, (bit % 8 + n + 7) // 8), 'little')
                    self.code.append('TbI("%s",%s);' % (p, p))
                    self.put(p, raw >> (bit % 8) & (1 << n) - 1)
                else:
                    self.walk(t, f.type, p, at + bit // 8)
            if r.union:
                break           # C's starting value is the first member's


def symbols(lib):
    """The yardstick loaded here: {symbol: (address, size, is it code)}."""
    handle = C.CDLL(lib)
    out = subprocess.run(['nm', '-S', '--defined-only', lib], capture_output=True, text=True,
                         check=True).stdout
    table = {}
    for line in out.split('\n'):
        p = line.split()
        if len(p) == 4:
            table[p[3]] = (int(p[0], 16), int(p[1], 16), p[2] in 'tTW')
        elif len(p) == 3 and p[1] in 'tTW':
            table[p[2]] = (int(p[0], 16), 0, True)
    base = C.addressof(C.c_char.in_dll(handle, 'sqlite3_version')) - table['sqlite3_version'][0]
    return handle, {n: (a + base, s, code) for n, (a, s, code) in table.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', default=os.path.expanduser('~/sqlite-work/sqlite-ref'))
    ap.add_argument('--yardstick', default=os.path.expanduser('~/sqlite-work/yardstick'))
    ap.add_argument('--base', default=os.path.join(TOP, 'build', 'sq', 'base.raw'))
    a = ap.parse_args()
    sys.setrecursionlimit(5000)
    work = os.path.join(TOP, 'build', 'sq')
    out = os.path.join(work, 'out')
    tb = os.path.join(work, 'tables')
    subprocess.run(['rm', '-rf', out, tb], check=True)
    os.makedirs(tb)

    t = translate.Translation(a.ref)
    globs, place, _ = decls.write_unit(t, translate.FILES, out)
    unit, types = t.unit, t.types

    stubs = []
    for name in sorted(unit.functions):
        proto, ret = decls.prototype(t, name, unit.functions[name])
        stubs.append(decls.stub(proto, ret, name,
                                decls.parameters(t, unit.functions[name], proto)))

    lib = convtest.yardstick(a.ref, a.yardstick)
    handle, table = symbols(lib)

    symbol = {}             # our name -> the yardstick's
    for name in globs.done:
        d = unit.globals[name]
        owner = d.semantic_parent
        if owner is not None and owner.kind == K.FUNCTION_DECL:
            symbol[name] = owner.spelling + '.' + d.spelling
        else:
            symbol[name] = d.spelling
    have = [n for n in sorted(globs.done) if symbol[n] in table]
    missing = [n for n in sorted(globs.done) if symbol[n] not in table]

    targets, registered, odd = [], [], []
    for name in have:
        ct = types.of_decl(unit.globals[name])
        addr, size, _ = table[symbol[name]]
        cl = unit.globals[name].type.get_canonical()
        elem = cl.get_array_element_type().get_canonical().get_size() \
            if cl.kind == T.CONSTANTARRAY else size
        targets.append((addr, size, name, max(elem, 1)))
        if ct[0] == 'arr':
            registered.append('TbSym("%s",&%s[0],%d,%d);' % (
                name, name, types.size(ct), types.size(ct[1])))
        else:
            registered.append('TbSym("%s",&%s,%d,%d);' % (
                name, name, types.size(ct), types.size(ct)))
    code = {}
    for f in unit.functions:
        real = unit.functions[f].spelling
        if real in table:
            code[table[real][0]] = f
        registered.append('TbSym("%s",&%s,0,1);' % (f, f))

    def read(at, n):
        return C.string_at(at, n)

    def pointer(p):
        if 0 <= p < SMALL:
            return 'N %d' % p
        if p in code:
            return 'F %s' % code[p]
        for addr, size, name, elem in targets:
            if addr <= p < addr + size:
                return '& %s %d %d' % (name, (p - addr) // elem, (p - addr) % elem)
        if any(is_code and at == p for at, _, is_code in table.values()):
            odd.append(p)
            return 'F ?'
        return 'S ' + C.string_at(p).hex().upper()

    want, body, calls = [], [], []
    for i, name in enumerate(have):
        w = Walk(unit, read, pointer)
        w.walk(types.of_decl(unit.globals[name]), unit.globals[name].type, name,
               table[symbol[name]][0])
        want += w.want
        loop = any('for (' in x for x in w.code)
        body.append('U0 Tb%d()\n{\n%s  %s\n}\n' % (i, '  I64 i;\n' if loop else '',
                                                 '\n  '.join(w.code)))
        calls.append('Tb%d;' % i)
    # The converter works array sizes out with its own idea of each class's size (Sqlite.HH
    # says how many bytes): Calico C must agree.
    sizes = ['TbI("sizeof(%s)",sizeof(%s));' % (n, n) for n in sorted(types.used)
             if types.fields(types.names[n])]
    want += ['sizeof(%s) %d' % (n, types.layout(types.names[n])[1]) for n in sorted(types.used)
             if types.fields(types.names[n])]
    body.append('U0 TbSizes()\n{\n  %s\n}\n' % '\n  '.join(sizes))
    calls.append('TbSizes;')
    body.append('U0 TbSyms()\n{\n  %s\n}\n' % '\n  '.join(registered))

    def save(name, text):
        with open(os.path.join(tb, name), 'w') as f:
            f.write(text + '\n;;\n')

    save('AllStubs.HC', '\n\n'.join(stubs))
    save('Data.HC', '\n'.join(globs.done[n][0] for f in translate.FILES
                              for n in sorted(globs.done) if place[n] == f))
    save('Dump.HC', DUMPER + '\n' + '\n'.join(body))
    save('Job.HC', '''Cd("C:/Temp/Sq");;
#include "Runtime"
#include "Sqlite.HH"
#include "Globals"
#include "AllStubs"
#include "Data"
#include "Init"
#include "Dump"
tb_text=MAlloc(8*1024*1024);
tb_at=tb_text;
*tb_text=0;
SqInitTables;
TbSyms;
%s
FileWrite("C:/Temp/Tables.TXT",tb_text,tb_at-tb_text);''' % '\n'.join(calls))

    with open(os.path.join(tb, 'Want.TXT'), 'w') as f:
        f.write('\n'.join(want) + '\n')
    print('tables: %d variables, %d values, %d bytes in the original; %d class sizes'
          % (len(have), len(want) - len(sizes), sum(table[symbol[n]][1] for n in have),
             len(sizes)))
    if missing:
        print('  not in the yardstick (unused there, so not compared): %s' % ' '.join(missing))

    ours = [(out, f) for f in ('Runtime.HC', 'Sqlite.HH', 'Globals.HC', 'Init.HC')] \
        + [(tb, f) for f in ('AllStubs.HC', 'Data.HC', 'Dump.HC')]
    failed = compare(a, 'tables', os.path.join(tb, 'Job.HC'), ours, want, 'in memory, stand-ins')

    # The same from a file: the real translation and the dumper, compiled together by Cmp.
    save('Tables.PRJ', '\n'.join(x for x in decls.PROJECT) + '''
#include "Dump"
U0 TbRun()
{
  tb_text=MAlloc(8*1024*1024);
  tb_at=tb_text;
  *tb_text=0;
  SqInitTables;
  TbSyms;
  %s
  FileWrite("C:/Temp/Tables.TXT",tb_text,tb_at-tb_text);
}''' % '\n  '.join(calls))
    save('Loaded.HC', '''Cd("C:/Temp/Sq");;
Cmp("Tables",,"Tables");
Load("Tables");
extern U0 TbRun();
TbRun;''')
    ours = [(out, f) for f in sorted(os.listdir(out))] \
        + [(tb, 'Dump.HC'), (tb, 'Tables.PRJ')]
    failed += compare(a, 'loaded', os.path.join(tb, 'Loaded.HC'), ours, want,
                      'compiled by Cmp and loaded')
    sys.exit(1 if failed or odd else 0)


def compare(a, name, job, files, want, what):
    """Run job in a VM with the files in C:/Temp/Sq and compare its Tables.TXT. 1 if it fails."""
    work = os.path.join(TOP, 'build', 'sq')
    base = os.path.join(work, 'tables', name + '-base.raw')
    subprocess.run(['cp', '--sparse=always', a.base, base], check=True)
    env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
    subprocess.run(['mmd', '-i', base + '@@%d' % (63 * 512), '::/Temp/Sq'], check=True, env=env)
    cmd = [os.path.join(HERE, 'vm.sh'), 'run', name, base, job]
    for folder, f in files:
        cmd += ['-in', os.path.join(folder, f), '/Temp/Sq/' + f]
    got_file = os.path.join(work, 'tables', name + '.TXT')
    cmd += ['-out', '/Temp/Tables.TXT', got_file, '-t', '180']
    vm = subprocess.run(cmd)
    os.remove(base)
    if not os.path.exists(got_file):
        print('tables, %s: no results; see build/sq/%s.job' % (what, name))
        return 1
    got = open(got_file, 'rb').read().decode('latin-1').split('\n')[:-1]
    bad, known = [], []
    if len(got) != len(want):
        bad.append(('line count', len(want), len(got)))
    for w, g in zip(want, got):
        if w != g:
            path = w.split(' ')[0]
            (known if path in EXPECTED else bad).append((path, w, g))
    for path, w, g in known:
        print('  expected: %s (%s)' % (path, EXPECTED[path]))
    for _, w, g in bad[:25]:
        print('  want %s\n  got  %s' % (str(w)[:150], str(g)[:150]))
    print('tables, %s: %d differences%s' % (what, len(bad), '' if vm.returncode == 0
                                            else ', and the VM run failed'))
    return 1 if bad or vm.returncode else 0


if __name__ == '__main__':
    main()

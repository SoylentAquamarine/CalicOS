#!/usr/bin/env python3
"""Translate SQLite's C source into Calico C. See docs/SQLITE-CALICO-C.md section 3.

    translate.py --ref ~/sqlite-work/sqlite-ref --out DIR [--files util,hash] [--asserts]
    translate.py --ref ~/sqlite-work/sqlite-ref --report

--files names original files (".c" may be left out). --report converts every function of the first
version, writes nothing and prints how many get through and what stops the others.
The reference folder is read only; nothing of it goes into the repository.
"""
import argparse, collections, hashlib, os, re, sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from clang.cindex import CursorKind as K                          # noqa: E402
import cfront                                                     # noqa: E402
import conv                                                       # noqa: E402
import decls                                                      # noqa: E402
import types_                                                     # noqa: E402
from cfront import Unsupported                                    # noqa: E402

# The first version's files in the order they are included and tested: the plan's table
# (docs/SQLITE-CALICO-C.md section 2). sqliteInt.h, json.c and the end of the single file
# ("sqlite3.c") each leave one small function.
FILES = '''sqliteInt.h global.c opcodes.c util.c printf.c hash.c bitvec.c random.c malloc.c mem1.c
 fault.c status.c utf.c rowset.c os.c pcache.c pcache1.c pager.c memjournal.c btree.c backup.c
 vdbemem.c vdbeaux.c vdbe.c vdbeapi.c vdbesort.c keywordhash.h tokenize.c parse.c prepare.c
 callback.c legacy.c main.c walker.c loadext.c build.c resolve.c expr.c select.c insert.c
 update.c delete.c upsert.c trigger.c fkey.c attach.c pragma.h pragma.c analyze.c vacuum.c where.c
 wherecode.c whereexpr.c window.c func.c date.c json.c sqlite3.c'''.split()

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(HERE))


def read_names():
    out = {}
    for line in open(os.path.join(HERE, 'names.txt')):
        parts = line.split('#')[0].split()
        if parts:
            out[parts[0]] = parts[1]
    return out


def system_classes():
    """Class and union names CalicOS has: ours must not collide with them."""
    taken = set()
    for dp, _, files in os.walk(os.path.join(TOP, 'src')):
        # Ours: the translation, and the hand-written declarations of it in System/Sql.
        if os.path.basename(dp) in ('Sqlite', 'Sql'):
            continue
        for f in files:
            if f.endswith(('.HH', '.HC')):
                with open(os.path.join(dp, f), 'rb') as h:
                    text = h.read().decode('latin-1')
                taken.update(re.findall(r'\b(?:class|union)\s+(C\w+)', text))
    return taken


def load_overrides():
    """overrides/NAME.HC replaces the converter's NAME. First line:
    //override NAME <SHA-256 of the original function's text, 16 digits>"""
    out = {}
    folder = os.path.join(HERE, 'overrides')
    for f in sorted(os.listdir(folder)):
        if not f.endswith('.HC'):
            continue
        text = open(os.path.join(folder, f)).read()
        m = re.match(r'//override (\w+) ([0-9a-f]{16})\n', text)
        if not m:
            sys.exit('translate: %s: first line must be //override NAME HASH' % f)
        out[m[1]] = (m[2], text)
    return out


def original_hash(front, cursor):
    return hashlib.sha256(front.text(cursor).encode()).hexdigest()[:16]


class Translation:
    def __init__(self, ref, asserts=False):
        self.front = cfront.Front(ref, asserts)
        self.types = types_.Types(self.front, read_names(), system_classes())
        self.unit = conv.Unit(self.front, self.types)
        self.overrides = load_overrides()
        self.all_files = FILES

    def functions(self):
        """Every function definition of the amalgamation: (original file, cursor)."""
        out = []
        for c in self.front.tu.cursor.get_children():
            if c.kind == K.FUNCTION_DECL and c.is_definition() and self.front.in_main(c):
                out.append((self.front.file_of(c.extent.start.offset), c))
        return out

    def convert(self, cursor):
        """(Calico C text, is it an override). Raises Unsupported."""
        o = self.overrides.get(cursor.spelling)
        if o:
            if o[0] != original_hash(self.front, cursor):
                sys.exit('translate: the original of override %s changed (now %s)'
                         % (cursor.spelling, original_hash(self.front, cursor)))
            self.unit.function(cursor)
            return o[1].split('\n', 1)[1].rstrip('\n'), True
        # A failed function must leave nothing behind that the output would have to declare.
        saved = (dict(self.unit.constants), dict(self.unit.globals), dict(self.unit.functions),
                 set(self.types.used))
        try:
            f = conv.Func(self.unit, cursor)
            text = f.convert()
            self.unit.function(cursor)
            return text, False
        except RecursionError:
            raise Unsupported('expression nested too deeply')
        except Unsupported:
            u = self.unit
            u.constants, u.globals, u.functions, self.types.used = saved
            raise


def kind_of(message):
    """The group a reason is counted in."""
    if message.startswith('CHECK'):
        return 'the tree check failed'
    message = re.sub(r'^(expression clang does not show|unknown name|library function|'
                     r'library variable|builtin).*', r'\1', message)
    return message


def report(t):
    reasons, examples = collections.Counter(), collections.defaultdict(list)
    done = total = 0
    for _, c in t.functions():
        total += 1
        try:
            t.convert(c)
            done += 1
        except Unsupported as x:
            kind = kind_of(str(x))
            reasons[kind] += 1
            examples[kind].append(c.spelling)
        except Exception as x:          # a fault of the converter itself: counted apart
            kind = 'converter fault: %s %s' % (type(x).__name__, str(x)[:60])
            reasons[kind] += 1
            examples[kind].append(c.spelling)
    print('%d functions, %d converted, %d not' % (total, done, total - done))
    for kind, n in reasons.most_common():
        print('%5d  %s   (%s)' % (n, kind, ', '.join(examples[kind][:4])))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ref', required=True)
    ap.add_argument('--out')
    ap.add_argument('--files', help='original files, "util.c,hash.c"; default: all')
    ap.add_argument('--asserts', action='store_true')
    ap.add_argument('--report', action='store_true')
    ap.add_argument('--have', action='append', default=[],
                    help='a .HC file whose functions need no stand-in')
    a = ap.parse_args()
    sys.setrecursionlimit(5000)
    t = Translation(os.path.expanduser(a.ref), a.asserts)
    if a.report:
        report(t)
        return
    if not a.out:
        ap.error('--out DIR or --report')
    files = FILES
    if a.files:
        want = [x if '.' in x else x + '.c' for x in a.files.split(',')]
        files = [x for x in FILES if x in want]
    have = set()
    # The complete translation gets the operating system layer: what it defines needs no stand-in.
    ours = [decls.os_layer()] + [os.path.join(HERE, 'runtime', x) for x in ('Api.HC', 'Omitted.HC')]
    for f in a.have + (ours if files == FILES else []):
        have.update(re.findall(r'^[A-Za-z_][\w ]*?\**(\w+)\(', open(f).read(), re.M))
    decls.write_unit(t, files, a.out, have)


if __name__ == '__main__':
    main()

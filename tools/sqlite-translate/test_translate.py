#!/usr/bin/env python3
"""Tests of the converter. SQLITE_REF names the reference folder (default
~/sqlite-work/sqlite-ref); without it the tests that need it are skipped.

The tests hold no piece of C: they name a function of the original and hold the expected
Calico C (SQLite is public domain). That the output also behaves as the original does is
tools/tests/sqlite/convtest.py's job.
"""
import io, os, pathlib, re, subprocess, sys, tempfile, unittest
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import decls                                                       # noqa: E402
import ir                                                          # noqa: E402
import translate                                                   # noqa: E402

REF = os.path.expanduser(os.environ.get('SQLITE_REF', '~/sqlite-work/sqlite-ref'))

# Without their comments. What each shows:
# strHash: a narrow local that is changed keeps its exact width (noreg).
# sqlite3HexToInt, pwr10to2: brackets between different kinds of operator.
# sqlite3Utf8CharLen: (u8*)-1 must stay above every address in a signed comparison.
EXPECTED = {
    'strHash': """\
U32 strHash(U8 *z)
{
  U32 noreg h = 0;
  while (z[0]) {
    h += 0xdf & *z++;
    h *= 0x9e3779b1;
  }
  return h;
}""",
    'sqlite3HexToInt': """\
U8 sqlite3HexToInt(I32 h)
{
  h += 9*(1 & (h >> 6));
  return h & 0xf;
}""",
    'sqlite3VarintLen': """\
I32 sqlite3VarintLen(U64 v)
{
  I64 i;
  for (i = 1; (v >>= 7) != 0; i++) {
  }
  return i;
}""",
    'sqlite3AbsInt32': """\
I32 sqlite3AbsInt32(I32 x)
{
  if (x >= 0) {
    return x;
  }
  if (x == -0x80000000) {
    return 0x7fffffff;
  }
  return -x;
}""",
    'sqlite3BitvecSize': """\
U32 sqlite3BitvecSize(CBitvec *p)
{
  return p->iSize;
}""",
    'pwr10to2': """\
I32 pwr10to2(I32 p)
{
  return (p*108853) >> 15;
}""",
    'sqlite3StrIHash': """\
U8 sqlite3StrIHash(U8 *z)
{
  U8 noreg h = 0;
  if (z == 0) {
    return 0;
  }
  while (z[0]) {
    h += sqlite3UpperToLower[z[0]];
    z++;
  }
  return h;
}""",
    'sqlite3Utf8CharLen': """\
I32 sqlite3Utf8CharLen(U8 *zIn, I32 nByte)
{
  I64 r = 0;
  U8 *z = zIn;
  U8 *zTerm;
  if (nByte >= 0) {
    zTerm = &z[nByte];
  } else {
    zTerm = 0x7FFFFFFFFFFFFFFF;
  }
  while (*z != 0 && z < zTerm) {
    {
      if (*z++ >= 192) {
        while ((*z & 192) == 128) {
          z++;
        }
      }
    }
    r++;
  }
  return r;
}""",
}


def code(text):
    """A translated function without comment lines."""
    return '\n'.join(x for x in text.split('\n') if x.strip() and not x.strip().startswith('//'))


RETYPE = re.compile(r'\((?:I8|U8|I16|U16|I32|U32|I64|U64|F64|U0|C[A-Za-z_]\w*)(?: \*+)?\)|->')


def steps_before_retype(text):
    """A search of the output's text, apart from the converter's own check: every bracket
    group directly before a cast or "->" that holds ++ or -- (and is not a call)."""
    text = re.sub(r'//[^\n]*|"(?:\\.|[^"\\])*"|\'(?:\\.|[^\'\\])*\'', '""', text)
    found = []
    for m in RETYPE.finditer(text):
        at, depth = m.start() - 1, 0
        while at >= 0 and text[at] == ']':          # v[i](T) has the group before [i]
            depth = 1
            while depth:
                at -= 1
                depth += (text[at] == ']') - (text[at] == '[')
            at -= 1
        if at < 0 or text[at] != ')':
            continue
        end, depth = at, 1
        while depth:
            at -= 1
            depth += (text[at] == ')') - (text[at] == '(')
        called = at and (text[at - 1].isalnum() or text[at - 1] == '_') \
            and not re.search(r'\b(return|case)$', text[:at])
        if not called and re.search(r'\+\+|--', text[at:end]):
            found.append(text[at:m.end()])
    return found


def num(n):
    return ('name', n)


def bin_(op, a, b):
    return ('bin', op, a, b)


def to_x(e):
    return [('expr', ('asg', '=', num('x'), e))]


@unittest.skipUnless(os.path.isdir(REF), 'no reference folder (SQLITE_REF)')
class Reference(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        sys.setrecursionlimit(5000)
        cls.t = translate.Translation(REF)
        cls.functions = {c.spelling: (f, c) for f, c in cls.t.functions()}

    def test_expected_text(self):
        for name, want in EXPECTED.items():
            with self.subTest(name):
                self.assertEqual(code(self.t.convert(self.functions[name][1])[0]), want)

    def test_small_files_translate(self):
        files = {'util.c', 'hash.c', 'bitvec.c', 'random.c', 'rowset.c', 'utf.c'}
        n = 0
        for name, (f, c) in self.functions.items():
            if os.path.basename(f) in files:
                with self.subTest(name):
                    self.t.convert(c)           # raises for anything it doesn't know
                    n += 1
        self.assertGreater(n, 90)

    def test_whole_source(self):
        """No tree may differ and the converter may not fail by itself; the count of what
        it converts may only grow."""
        out = io.StringIO()
        with redirect_stdout(out):
            translate.report(self.t)
        text = out.getvalue()
        self.assertNotIn('tree check', text)
        self.assertNotIn('converter fault', text)
        total, done = [int(x.split()[0]) for x in text.split('\n')[0].split(', ')[:2]]
        self.assertEqual(total, 2087)
        self.assertEqual(done, 2087)

    def test_structure_passed_by_value(self):
        """The callee gets a pointer; the caller copies."""
        token = code(self.t.convert(self.functions['tokenExpr'][1])[0])
        self.assertIn('CExpr *tokenExpr(CParse *pParse, I32 op, CToken *t)', token)
        self.assertIn('MemCpy(p->u.zToken,t->z,t->n);', token)
        caller = code(self.t.convert(self.functions['sqlite3RunParser'][1])[0])
        self.assertRegex(caller, r'CToken (sq_t\d+);(.|\n)*MemCpy\(&\1,')
        self.assertRegex(caller, r'sqlite3Parser\(pEngine,\w+,&sq_t\d+\);')

    def test_case_inside_a_block(self):
        text = code(self.t.convert(self.functions['sqlite3VdbeExec'][1])[0])
        self.assertRegex(text, r'\nsq_case1:')
        self.assertRegex(text, r'case OP_\w+:\n\s*goto sq_case1;')

    def test_array_sized_by_structure_sizes(self):
        """Calico C's sizes, not clang's."""
        text = self.t.convert(self.functions['sqlite3NestedParse'][1])[0]
        self.assertIn('U8 saveBuf[136];', text)
        self.assertEqual(self.t.unit.resized['saveBuf'], (-1, 136))

    def test_everything_outside_functions(self):
        """A whole translation: nothing may be left out, and the files of the plan."""
        t = translate.Translation(REF)
        with tempfile.TemporaryDirectory() as out, redirect_stdout(io.StringIO()) as said:
            globs, place, _ = decls.write_unit(t, translate.FILES, out)
            files = set(os.listdir(out))
            text = {f: pathlib.Path(out, f).read_text() for f in files}
        self.assertNotIn('  NOT ', said.getvalue())
        self.assertLessEqual({'Sqlite.HH', 'Init.HC', 'MakeSqlite.HC', 'Runtime.HC',
                              'global.HC', 'parse.HC', 'keywordhash.HC', 'btree.HC'}, files)
        self.assertIn('parse.y by lemon', text['parse.HC'])
        self.assertIn('U16 yy_action[', text['parse.HC'])
        self.assertEqual(text['Files.HC'].count('"pragma"'), 1)
        self.assertIn('#include "Files"', text['Sqlite.PRJ'])
        self.assertIn('Load("Sqlite");', text['MakeSqlite.HC'])
        # step 8's rules: what Calico C refuses or warns about
        code = re.sub(r'//[^\n]*', '', ''.join(v for f, v in text.items() if f != 'Runtime.HC'))
        self.assertNotRegex(code, r'"\[|NULL->')
        self.assertEqual(steps_before_retype('\n'.join(text.values())), [])
        self.assertNotRegex(code, r'switch \([^\n]*\{\n\s*(U8|I64|U32|C\w+) ')
        self.assertIn('  no_warn ', text['func.HC'])
        self.assertIn('p->xCmp == sq_fn_sqlite3BinaryCompare', text['sqliteInt.HC'])
        self.assertIn('sq_fn_sqlite3BinaryCompare=&sqlite3BinaryCompare;', text['Init.HC'])
        # function addresses are filled in by code, never by a starting value
        for name, (line, fill) in globs.done.items():
            self.assertNotRegex(line, r'=(.|\n)*&', name)
        self.assertIn('= &memjrnlClose;', text['Init.HC'])
        self.assertIn('#define SQLITE_ROW 100\n', text['Sqlite.HH'])

    def test_printf_argument_step(self):
        """va_arg of an int: *(ap++)(I32 *) stepped by 4 and printf lost its second number."""
        text = code(self.t.convert(self.functions['sqlite3_str_vappendf'][1])[0])
        self.assertIn('*SqPtr(ap++)(I32 *)', text)
        self.assertEqual(steps_before_retype(text), [])

    def test_changed_original_stops_an_override(self):
        self.t.overrides['strHash'] = ('0' * 16, '//override strHash\n')
        try:
            with self.assertRaises(SystemExit):
                self.t.convert(self.functions['strHash'][1])
        finally:
            del self.t.overrides['strHash']


class Search(unittest.TestCase):
    def test_finds_the_shapes(self):
        for bad in ('x=*(ap++)(I32 *);', '(p++)->a=1;', 'x=(*pp++)->a;', 'x=*(v[i]++)(U8 *);',
                    'x=(++p)(I64)[0];'):
            self.assertNotEqual(steps_before_retype(bad), [], bad)
        for good in ('x=*SqPtr(ap++)(I32 *);', 'x=*p++;', 'x=(*p)(U8 *);', 'a[i++]->b=0;',
                     'F(i++)->b=0;', 'x=(p+1)(I32 *);'):
            self.assertEqual(steps_before_retype(good), [], good)


class LateAddresses(unittest.TestCase):
    def test_only_before_the_definition(self):
        texts = {'a.c': ['U0 A() { x=&A; y=&B; z=a & B; "&B"; //&B\n}', 'U0 B() { x=&A && &B; }'],
                 'b.c': ['U0 C() { x=&B; }']}
        late = decls.late_addresses(texts, {'a.c': ['A', 'B'], 'b.c': ['C']})
        self.assertEqual(late, ['A', 'B'])
        self.assertEqual(texts['a.c'][0],
                         'U0 A() { x=sq_fn_A; y=sq_fn_B; z=a & B; "&B"; //&B\n}')
        self.assertEqual(texts['a.c'][1], 'U0 B() { x=&A && sq_fn_B; }')
        self.assertEqual(texts['b.c'][0], 'U0 C() { x=&B; }')


class SelfCheck(unittest.TestCase):
    """Reading the text back with Calico C's precedence: no reference needed."""

    def check(self, text, expr):
        return ir.check_body("{ %s }" % text, to_x(expr), ('I32', 'U8'))

    def test_written_text_reads_back(self):
        a, b, c = num('a'), num('b'), num('c')
        ops = ('+', '-', '*', '/', '%', '&', '|', '^', '<<', '>>', '<', '==', '!=', '&&', '||')
        for p in ops:
            for q in ops:
                for e in (bin_(p, bin_(q, a, b), c), bin_(p, a, bin_(q, b, c))):
                    with self.subTest(ir.show(e)):
                        self.assertIsNone(self.check('x = %s;' % ir.show(e), e))

    def test_c_reading_is_caught(self):
        a, b, c = num('a'), num('b'), num('c')
        # In C, a + b & c is (a + b) & c. Calico C takes & first.
        self.assertIsNotNone(self.check('x = a + b & c;', bin_('&', bin_('+', a, b), c)))
        self.assertIsNone(self.check('x = a + b & c;', bin_('+', a, bin_('&', b, c))))
        # ++*p would be *(++p)
        self.assertIsNotNone(self.check('x = ++*c;', ('un', '++', ('un', '*', c))))

    def test_no_cast_or_arrow_around_a_step(self):
        """A cast or -> there changes how far ++ steps: the check refuses it."""
        p, i = num('p'), num('i')
        post, pre = ('post', '++', p), ('un', '--', p)
        item = ('idx', num('v'), i)
        bad = [('cast', post, 'I32 *'), ('cast', pre, 'I32 *'), ('cast', ('asg', '+=', item, i),
               'I32 *'), ('cast', ('asg', '=', p, i), 'I32 *'), ('cast', ('un', '*', post), 'U8 *'),
               ('cast', ('idx', post, ('num', '0')), 'U8 *'), ('mem', post, '->', 'a'),
               ('mem', pre, '->', 'a'), ('mem', ('un', '*', post), '->', 'a'),
               ('un', '*', ('cast', ('post', '++', ('mem', p, '->', 'z')), 'I32 *'))]
        good = [('cast', ('call', num('SqPtr'), [post]), 'I32 *'), ('cast', ('un', '*', p), 'U8 *'),
                ('cast', ('bin', '+', p, i), 'I32 *'), ('mem', ('asg', '=', p, i), '->', 'a'),
                ('cast', ('idx', num('v'), post), 'U8 *'), ('un', '*', post),
                ('mem', ('idx', post, ('num', '0')), '.', 'a')]
        for e in bad:
            with self.subTest(ir.show(e)):
                self.assertIn('step of', self.check('x = %s;' % ir.show(e), e) or '')
        for e in good:
            with self.subTest(ir.show(e)):
                self.assertIsNone(self.check('x = %s;' % ir.show(e), e))

    def test_what_calico_c_reads_otherwise_is_refused(self):
        e = bin_('<', bin_('<', num('a'), num('b')), num('c'))
        self.assertIsNotNone(self.check('x = a < b < c;', e))


@unittest.skipUnless(os.path.isdir(REF), 'no reference folder')
class Committed(unittest.TestCase):
    """src/System/Sqlite is exactly what the converter writes now: a change to the converter, to
    runtime/ or overrides/ must be committed together with the new output. About 40 seconds."""

    def test_output_is_up_to_date(self):
        top = os.path.dirname(os.path.dirname(HERE))
        kept = os.path.join(top, 'src', 'System', 'Sqlite')
        with tempfile.TemporaryDirectory() as out:
            subprocess.run([sys.executable, os.path.join(HERE, 'translate.py'), '--ref', REF,
                            '--out', out], check=True, stdout=subprocess.DEVNULL)
            self.assertEqual(sorted(os.listdir(kept)), sorted(os.listdir(out)))
            stale = [n for n in sorted(os.listdir(out))
                     if pathlib.Path(out, n).read_bytes() != pathlib.Path(kept, n).read_bytes()]
            self.assertEqual(stale, [], 'run translate.py --out src/System/Sqlite')


if __name__ == '__main__':
    unittest.main()

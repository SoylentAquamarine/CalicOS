#!/usr/bin/env python3
"""Step 17: the shell Sql(), SqlLoad, the help page, the guide and the example, in two VMs.

    shell.py [--base IMAGE] [--mutate NAME] [--screenshot FILE]

IMAGE is a fresh image of this branch (build/sq/base.raw). The files of src/ that step 17
added are copied into a copy of it first, so no full build is needed after changing them.
The first VM runs Shell.HC (statements from files, closing windows, the load). The second runs
ShellKeys.HC, and this script types into it through QEMU's monitor. Both leave files that are
checked here, the databases with this PC's sqlite3 as well.

--mutate puts a deliberate mistake into the shell; the test must then FAIL.
"""
import argparse, os, re, shutil, socket, sqlite3, subprocess, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
TOP = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
SRC = os.path.join(TOP, 'src')
SQ = os.environ.get('SQ_DIR') or os.path.join(TOP, 'build', 'sq')
WORK = os.path.join(SQ, 's17')
VMS = os.environ.get('SQ_VMS') or SQ     # the machines' disks; /dev/shm/...: in memory
ENV = dict(os.environ, MTOOLS_SKIP_CHECK='1', SQ_WORK=VMS)

SHIPPED = ['System/Sql/Sql.HC', 'System/Sql/SqlApi.HH', 'System/Sql/SqlShell.HC',
           'System/Adam/MakeAdam.HC', 'System/Help/Sqlite.DD', 'System/Help/HelpIndex.DD',
           'Programs/Examples/Sqlite.HC']

# name: (old text in SqlShell.HC, new text)
MUTATIONS = {
    'nodollar': ("if (c=='$$') {", "if (c==256) {"),
    'nocontrol': ('} else if (c<32 || c==127) {', '} else if (c==256) {'),
    'noquote': ('if (c==\'\\\'\' || c==\'"\' || c==\'`\' || c==\'[\') {', 'if (c==256) {'),
    'noendcb': ('Fs->task_end_cb=&SqlTaskEnd;', 'Fs->task_end_cb=NULL;'),
    'noclose': ('  if (!sh->db)\n    return;\n', '  sh->db=NULL;\n  if (!sh->db)\n    return;\n'),
}

# What would be a command if it were printed as it is.
EVIL = '$MA,"Click",LM="Reboot;\\n"$'
ERRORS = [
    ('SELECT * FROM "$MA,x$";', 'no such table: $MA,x$'),
    ('SELECT [$TX,"y"$];', 'no such column: $TX,"y"$'),
    ('CREATE TABLE r(a); CREATE TRIGGER rt BEFORE INSERT ON r BEGIN '
     "SELECT RAISE(ABORT,'$MA,raise$\x07'); END; INSERT INTO r VALUES(1);", '$MA,raise$\\x07'),
    ('CREATE TABLE u("$c$" UNIQUE); INSERT INTO u VALUES(1); INSERT INTO u VALUES(1);',
     'UNIQUE constraint failed: u.$c$'),
    ('SELECT 1 $FG,4$;', 'near "$FG": syntax error'),
    ("SELECT 'unfinished", 'the last statement is not finished'),
]

SCRIPTS = {
    'hostile': '''CREATE TABLE "$MA,1$"("$LK,col$" TEXT, "a""$b", plain);
INSERT INTO "$MA,1$" VALUES(\'''' + EVIL + '''\', '$$', '$');
INSERT INTO "$MA,1$" VALUES(char(1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,
  23,24,25,26,27,28,29,30,31,127), CAST(x'610062' AS TEXT), '$FG,4$red$FG$');
INSERT INTO "$MA,1$" VALUES(x'2400FF', 'end$', NULL);
SELECT * FROM "$MA,1$";
CREATE VIEW "$v$" AS SELECT 1 AS "$MA,2$" WHERE 0;
SELECT * FROM "$v$";
.tables
.schema
.schema $MA,1$
.$bad$
''',
    'shell': '''-- a comment; with a semicolon
CREATE TABLE a(x, y TEXT DEFAULT 'a;b'); /* another; one */
CREATE TABLE log(n);
CREATE TRIGGER tr AFTER INSERT ON a BEGIN
  INSERT INTO log VALUES(new.x);
  INSERT INTO log VALUES(new.x+1);
END;
INSERT INTO a(x)
  VALUES(10);
SELECT * FROM log ORDER BY n;
SELECT 'two
.lines; here' AS s;
SELECT .5 AS half, y FROM a;
CREATE TEMP TABLE tmp1(z);
.tables
.schema a
.help
SELECT 1 AS one; SELECT 2 AS two;
SELECT printf('%.*c', 1500, 'z') AS long;
WITH RECURSIVE g(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM g WHERE i<250)
  SELECT i, 'r'||i AS t FROM g;
SELECT 1.0/3 AS third, 1e300 AS big, -5.5e-20 AS small, -9223372036854775807-1 AS low;
SELECT 3 AS last''',
    'errors': '''CREATE TABLE t(a); INSERT INTO t VALUES(1);
BEGIN;
INSERT INTO t VALUES(2);
SELECT nope FROM t;
INSERT INTO t VALUES(3);
COMMIT;''',
    'errors2': 'SELECT count(*) AS n FROM t;',
    'linux': '''.tables
SELECT * FROM lx ORDER BY val;
PRAGMA integrity_check;
INSERT INTO lx VALUES('from $calicos$', 99, x'00ff');''',
    'notadb': 'SELECT * FROM sqlite_schema;',
    'nodir': 'CREATE TABLE t(a);',
    'memory': 'CREATE TABLE m(a); INSERT INTO m VALUES(7); SELECT * FROM m;',
    'lock1': 'CREATE TABLE t(a);',
    'lock2': 'INSERT INTO t VALUES(1);',
    'kill0': 'CREATE TABLE t(a); INSERT INTO t VALUES(1);',
    'kill1': 'SELECT count(*) AS n FROM t;',
    'kill2': 'SELECT count(*) AS n FROM t; INSERT INTO t VALUES(3);',
}

fails = []
checks = 0


def check(ok, what):
    global checks
    checks += 1
    if not ok:
        fails.append(what)
        print('FAIL', what)


def run(*cmd, **kw):
    return subprocess.run(cmd, check=True, env=ENV, **kw)


def shown(path, what):
    """What the terminal showed, from its saved document. Checks that no command got in."""
    if not os.path.exists(path):
        check(False, '%s: no output' % what)
        return ''
    text = open(path, 'rb').read().decode('latin-1')
    # A saved document starts with its own word wrap command and cursor mark.
    text = text.replace('\x05', '', 1).replace('$WW+H,1$', '', 1)
    # A saved document writes a printed dollar sign as two; a single one starts a command.
    # The terminal's own prompt marks are the commands that may be there.
    token = re.compile(r'\$\$|\$(?:PT|FG|BG)\$')
    rest = token.sub('', text)
    check('$' not in rest, '%s: a command in the output: %r' %
          (what, [l for l in rest.split('\n') if '$' in l][:3]))
    bad = sorted({c for c in text if ord(c) < 32 and c not in '\n\t'})
    check(not bad, '%s: control characters in the output %r' % (what, bad))
    return token.sub(lambda m: '$' if m[0] == '$$' else '', text)


def has(text, part, what):
    check(part in text, '%s: %r is not there' % (what, part))


def blocks():
    """The statements of the help page and the guide, as written."""
    help_text = open(os.path.join(SRC, 'System/Help/Sqlite.DD'), encoding='latin-1').read()
    guide = open(os.path.join(TOP, 'docs/sqlite/README.md'), encoding='latin-1').read()
    fg = [b.strip() for b in re.findall(r'\$FG,2\$(.*?)\$FG\$', help_text, re.S)]
    md = re.findall(r'```(\w*)\n(.*?)```', guide, re.S)
    out = {
        'help_program': [b for b in fg if b.startswith('SqlLoad;\n')],
        'help_script': [b for b in fg if b.startswith('Sql("') and '",' in b],
        'help_typed': [b for b in fg if '.quit' in b],
        'help_config': [b for b in fg if b.startswith('sqlite3_config')],
        'guide_program': [c for lang, c in md if lang == 'c'],
        'guide_typed': [c for lang, c in md if lang == 'sql'],
    }
    for k, v in out.items():
        check(len(v) == 1, 'expected one block %s, found %d' % (k, len(v)))
    return {k: v[0] for k, v in out.items()}


def image(mutate):
    """A copy of the base image with step 17's files of src/ in it."""
    img = os.path.join(WORK, 'base17.raw')
    run('cp', '--sparse=always', ARGS.base, img)
    disk = '%s@@%d' % (img, 63 * 512)
    subprocess.run(['mmd', '-i', disk, '::/System/Sql'], env=ENV, capture_output=True)
    for name in SHIPPED:
        path = os.path.join(SRC, name)
        if mutate and name.endswith('SqlShell.HC'):
            old, new = MUTATIONS[mutate]
            text = open(path, encoding='latin-1').read()
            assert text.count(old) == 1, 'mutation %s does not fit' % mutate
            path = os.path.join(WORK, 'SqlShell.HC')
            open(path, 'w', encoding='latin-1').write(text.replace(old, new))
        subprocess.run(['mdel', '-i', disk, '::/%s.Z' % name], env=ENV, capture_output=True)
        run('mcopy', '-o', '-i', disk, path, '::/%s' % name)
    return img


def vm(name, img, job, inputs, outputs, seconds, typing=None):
    args = [os.path.join(HERE, 'vm.sh'), 'run', name, img, job, '-t', str(seconds)]
    for host, guest in inputs:
        args += ['-in', host, guest]
    for guest, host in outputs:
        if os.path.exists(host):
            os.remove(host)
        args += ['-out', guest, host]
    serial = os.path.join(VMS, name + '.serial')
    if os.path.exists(serial):
        os.remove(serial)
    p = subprocess.Popen(args, env=ENV)
    done = set()
    while p.poll() is None:
        if typing and os.path.exists(serial):
            for m in re.findall(rb'SQ-KEYS (\w+)\r?\n', open(serial, 'rb').read()):
                if m not in done:
                    done.add(m)
                    typing(name, m.decode())
        time.sleep(0.3)
    check(p.returncode == 0, 'the VM run %s failed' % name)
    if typing:
        check(len(done) == 3, 'typed %d of 3 parts' % len(done))


# ---- typing

NAMES = {' ': 'spc', '\n': 'ret', '-': 'minus', '=': 'equal', '[': 'bracket_left',
         ']': 'bracket_right', ';': 'semicolon', "'": 'apostrophe', ',': 'comma', '.': 'dot',
         '/': 'slash', '\\': 'backslash', '`': 'grave_accent'}
SHIFTED = dict(zip('!@#$%^&*()_+{}:"<>?|~', '1234567890-=[];\',./\\`'))


def keyname(c):
    if c in SHIFTED:
        return 'shift-' + keyname(SHIFTED[c])
    if c.isupper():
        return 'shift-' + c.lower()
    return NAMES.get(c, c)


def monitor(name, lines, gap=0.03):
    s = socket.socket(socket.AF_UNIX)
    s.settimeout(10)
    s.connect(os.path.join(VMS, name + '.sock'))
    s.recv(4096)
    for line in lines:
        s.send(line.encode() + b'\n')
        time.sleep(gap)
        s.recv(65536)
    time.sleep(0.3)
    s.close()


def type_text(name, text):
    for line in text.split('\n')[:-1]:
        monitor(name, ['sendkey %s 10' % keyname(c) for c in line + '\n'])
        time.sleep(0.4)


def screenshot(name, path):
    ppm = os.path.join(WORK, 'shot.ppm')
    monitor(name, ['screendump ' + ppm])
    time.sleep(1)
    from PIL import Image
    Image.open(ppm).save(path)
    os.remove(ppm)


def typist(b):
    def typing(name, part):
        time.sleep(2)
        if part == 'help':
            text = b['help_typed']
            assert text.endswith('.quit')
            type_text(name, text[:-len('.quit')] + b['guide_typed'] + '.quit\n')
        elif part == 'shell':
            type_text(name, "CREATE TABLE IF NOT EXISTS q(v);\n"
                      "INSERT INTO q VALUES('kept');\n"
                      # A terminal takes two typed dollar signs for one.
                      "SELECT '$$MA,1$$' AS d, 'a\"b''c' AS quotes;\n"
                      "SELECT 'open\n.tables\n' AS inside;\n"
                      "SELECT 'never closed\n.cancel\n"
                      "SELECT 'cancelled fine' AS ok;\n"
                      ".nonsense\n"
                      "WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g) "
                      "SELECT x FROM g WHERE x%20000=0;\n")
            time.sleep(1)
            monitor(name, ['sendkey ctrl-alt-c'])
            time.sleep(3)
            # A statement that never gives a row, and one that writes in a transaction.
            endless = "WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g) "
            type_text(name, endless + "SELECT count(*) FROM g;\n")
            time.sleep(2)
            monitor(name, ['sendkey ctrl-alt-c'])
            time.sleep(2)
            type_text(name, "BEGIN;\nINSERT INTO q VALUES('gone');\n"
                      "INSERT INTO q " + endless + "SELECT x FROM g;\n")
            time.sleep(2)
            monitor(name, ['sendkey ctrl-alt-c'])
            time.sleep(3)
            type_text(name, "SELECT count(*) AS left FROM q;\n")
            type_text(name, "SELECT 'alive' AS still;\n"
                      "SELECT * FROM nowhere; SELECT 'skipped';\n"
                      "BEGIN;\n"
                      "INSERT INTO q VALUES('lost');\n"
                      "SELECT oops;\n"
                      "SELECT v FROM q;\n")
            time.sleep(1)
            screenshot(name, ARGS.screenshot)
            type_text(name, ".quit\n")
        elif part == 'esc':
            type_text(name, "BEGIN;\nINSERT INTO q VALUES('esc');\n")
            time.sleep(1)
            monitor(name, ['sendkey shift-esc'])
    return typing


# ---- the two runs

def batch(img, b):
    here = os.path.join(WORK, 'batch')
    os.makedirs(here, exist_ok=True)
    inputs = []

    def put(name, text):
        path = os.path.join(here, name)
        open(path, 'w', encoding='latin-1').write(text)
        inputs.append((path, '/Temp/' + name))
        return path

    for name, text in SCRIPTS.items():
        put(name + '.sql', text)
    for i, (sql, _) in enumerate(ERRORS):
        put('err%d.sql' % i, sql)
    put('plain.txt', 'This is a letter, not a database.\n' * 40)
    put('H1.HC', b['help_program'] + '\n')
    put('H2.HC', b['help_script'] + '\n')
    put('R1.HC', b['guide_program'])
    # The help page's words for allocation counts, before anything else has used the database.
    cases = 'TsLog("config %%d",%s);\nsqlite3_initialize;\n' % b['help_config'].rstrip(';')
    cases += ('U0 TsUsed()\n{\n  Csqlite3 *db=NULL;\n  sqlite3_open(":memory:",&db);\n'
              '  TsLog("used %d",sqlite3_memory_used>0);\n  sqlite3_close(db);\n}\nTsUsed;\n')
    for name, file in (('example', '::/Programs/Examples/Sqlite'), ('help_program', 'C:/Temp/H1'),
                       ('help_script', 'C:/Temp/H2'), ('guide_program', 'C:/Temp/R1')):
        cases += 'DocClear;\n#include "%s.HC";\nTsSave("C:/Temp/%s.DD");\n' % (file, name)
    for i in range(len(ERRORS)):
        cases += 'U0 TsErr%d()\n{\n  U8 *sql=FileRead("C:/Temp/err%d.sql");\n' % (i, i)
        cases += '  DocClear;\n  TsLog("rc_err%d %%d",Sql(NULL,sql));\n' % i
        cases += '  TsSave("C:/Temp/err%d.DD");\n  Free(sql);\n}\nTsErr%d;\n' % (i, i)
    put('Cases.HC', cases)

    linux = os.path.join(here, 'Linux.db')
    if os.path.exists(linux):
        os.remove(linux)
    db = sqlite3.connect(linux)
    db.execute('CREATE TABLE lx(name TEXT, val INTEGER, raw BLOB)')
    db.executemany('INSERT INTO lx VALUES(?,?,?)', [('from linux', 1, b'\x01\x02'),
                                                     (EVIL, 2, None)])
    db.commit()
    db.close()
    inputs.append((linux, '/Temp/Linux.db'))

    names = ['Log.TXT', 'example.DD', 'help_program.DD', 'help_script.DD', 'guide_program.DD',
             'again.DD', 'same.DD', 'changed.DD', 'h.db', 's.db', 'Linux.db']
    names += [n + '.DD' for n in SCRIPTS]
    names += ['err%d.DD' % i for i in range(len(ERRORS))]
    outputs = [('/Temp/' + n, os.path.join(here, 'out-' + n)) for n in names]
    outputs += [('/System/Sqlite/Sqlite.BIN.Z', os.path.join(WORK, 'Sqlite.BIN.Z')),
                ('/System/Sqlite/Sqlite.STAMP', os.path.join(WORK, 'Sqlite.STAMP'))]
    vm('sq-shell-a', img, os.path.join(HERE, 'Shell.HC'), inputs, outputs, 180)

    def out(n):
        return os.path.join(here, 'out-' + n)

    log = {}
    if os.path.exists(out('Log.TXT')):
        for line in open(out('Log.TXT')).read().split('\n'):
            if line:
                k, _, v = line.partition(' ')
                log[k] = int(v) if v else 0
    print('batch log:', log)
    check('END' in log, 'the batch job did not reach its end')

    def is_(key, value):
        check(log.get(key) == value, '%s is %r, not %r' % (key, log.get(key), value))

    is_('loaded_before', 0)
    is_('config', 0)
    is_('used', 1)
    has(shown(out('example.DD'), 'example'), 'apple: 3\nplum: 7\npear: 12\n', 'example')
    has(shown(out('help_program.DD'), 'help program'), '42\n', 'help program')
    t = shown(out('help_script.DD'), 'help script')
    has(t, 'ok, 1 row changed\na\n-\n1\n(1 row)\n', 'help script')
    has(shown(out('guide_program.DD'), 'guide program'), 'the sum is 4\n', 'guide program')

    t = shown(out('hostile.DD'), 'hostile')
    is_('rc_hostile', 1)
    for part in (EVIL, '$$', 'a"$b', '$LK,col$', '$FG,4$red$FG$', "x'2400FF'", 'end$',
                 ''.join('\\x%02X' % i for i in range(1, 9)) + '\\t\\n\\x0B\\x0C\\r' +
                 ''.join('\\x%02X' % i for i in range(14, 32)) + '\\x7F',
                 'a\\x00b', '\n$MA,1$\n', '$v$', '$MA,2$', 'CREATE TABLE "$MA,1$"("$LK,col$" TEXT',
                 'Unknown command .$bad$'):
        has(t, part, 'hostile')
    for i, (sql, message) in enumerate(ERRORS):
        t = shown(out('err%d.DD' % i), 'error %d' % i)
        has(t, message, 'error %d' % i)
        check(log.get('rc_err%d' % i, 0) != 0, 'error %d returned 0' % i)

    t = shown(out('shell.DD'), 'shell')
    is_('rc_shell', 0)
    for part in ('n\n--\n10\n11\n(2 rows)\n', 'two\\n.lines; here', '0.5  | a;b',
                 'a\nlog\ntemp.tmp1\n', 'CREATE TRIGGER tr AFTER INSERT ON a BEGIN\n',
                 '.schema [name]', 'one\n---\n1\n(1 row)\ntwo\n', 'z... (1500 bytes)\n',
                 '250 | r250\n(250 rows)\n', '0.33333333333333332 | 1.0e+300 | -5.5e-20',
                 '-9223372036854775808', 'last\n----\n3\n'):
        has(t, part, 'shell')

    t = shown(out('errors.DD'), 'errors')
    is_('rc_errors', 1)
    has(t, 'Error: no such column: nope\n', 'errors')
    has(t, 'The open transaction was rolled back', 'errors')
    has(shown(out('errors2.DD'), 'errors2'), 'n\n-\n1\n', 'the rows of the rolled back transaction')

    t = shown(out('linux.DD'), 'linux')
    is_('rc_linux', 0)
    for part in ('lx\n', 'from linux ', '| 1   | x', "x'0102'", EVIL, 'integrity_check\n', 'ok\n'):
        has(t, part, 'a file from Linux')
    has(shown(out('notadb.DD'), 'notadb'), 'This file is not an SQLite database.', 'notadb')
    has(shown(out('nodir.DD'), 'nodir'), "The file can't be opened.", 'nodir')
    is_('rc_notadb', 26)
    is_('rc_nodir', 14)
    has(shown(out('memory.DD'), 'memory'), 'a\n-\n7\n', 'memory database')
    has(shown(out('lock2.DD'), 'lock'), 'database is locked', 'a second connection')
    is_('rc_lock2', 5)
    for what in ('idle', 'busy'):
        is_(what + '_dead', 1)
        is_(what + '_journal_open', 1)
    is_('idle_journal_after', 0)
    for n in ('kill1', 'kill2'):
        has(shown(out(n + '.DD'), n), 'n\n-\n1\n', 'after a closed window (%s)' % n)
        is_('rc_' + n, 0)
    check('Preparing' not in shown(out('again.DD'), 'again'), 'a second SqlLoad compiled again')
    is_('same', 1)
    check('Preparing' not in shown(out('same.DD'), 'same'), 'compiled again with nothing changed')
    is_('changed', 1)
    is_('restored', 1)
    has(shown(out('changed.DD'), 'changed'), 'Preparing', 'a changed source')

    # Files made in CalicOS, read by this PC's SQLite.
    for n, sql, rows in (
            ('h.db', 'SELECT "$LK,col$","a""$b",plain FROM "$MA,1$" ORDER BY rowid LIMIT 1',
             [(EVIL, '$$', '$')]),
            ('s.db', 'SELECT n FROM log ORDER BY n', [(10,), (11,)]),
            ('Linux.db', 'SELECT name,val,raw FROM lx ORDER BY val',
             [('from linux', 1, b'\x01\x02'), (EVIL, 2, None), ('from $calicos$', 99, b'\0\xff')])):
        try:
            db = sqlite3.connect(out(n))
            check(db.execute('PRAGMA integrity_check').fetchall() == [('ok',)], n + ': integrity')
            got = db.execute(sql).fetchall()
            check(got == rows, '%s read here: %r' % (n, got))
            db.close()
        except sqlite3.Error as e:
            check(False, '%s: %s' % (n, e))
        if shutil.which('sqlite3'):
            said = subprocess.run(['sqlite3', out(n), 'PRAGMA integrity_check'],
                                  capture_output=True, text=True).stdout
            check(said == 'ok\n', 'sqlite3 %s: %r' % (n, said))
    return log


def keys(img, b):
    here = os.path.join(WORK, 'keys')
    os.makedirs(here, exist_ok=True)
    names = ['Log.TXT', 'load.DD', 'khelp.DD', 'kshell.DD', 'after.DD']
    outputs = [('/Temp/' + n, os.path.join(here, n)) for n in names]
    outputs.append(('/Home/my.db', os.path.join(here, 'my.db')))
    # The compiled file of the first run: this run only loads it.
    inputs = [(os.path.join(WORK, n), '/System/Sqlite/' + n) for n in ('Sqlite.BIN.Z', 'Sqlite.STAMP')
              if os.path.exists(os.path.join(WORK, n))]
    vm('sq-shell-k', img, os.path.join(HERE, 'ShellKeys.HC'), inputs, outputs, 300, typist(b))

    def out(n):
        return os.path.join(here, n)

    log = {}
    if os.path.exists(out('Log.TXT')):
        for line in open(out('Log.TXT')).read().split('\n'):
            if line:
                k, _, v = line.partition(' ')
                log[k] = int(v) if v else 0
    print('keys log:', log)
    check('END' in log, 'the typing job did not reach its end')

    def is_(key, value):
        check(log.get(key) == value, '%s is %r, not %r' % (key, log.get(key), value))

    t = shown(out('khelp.DD'), 'help page typed')
    for part in ('1  | first note', 'second\\nnote, over two lines', 'notes\n',
                 'CREATE TABLE notes(', '.schema [name]', 'Lima | 10000000\nOslo | 700000\n',
                 'CREATE TABLE city('):
        has(t, part, 'the statements of the help page and guide, typed')
    check('Error' not in t, 'an error while typing the help page: %r' %
          [l for l in t.split('\n') if 'Error' in l][:3])
    check(os.path.exists(out('load.DD')) and b'Preparing' not in open(out('load.DD'), 'rb').read(),
          'compiled again in the second VM')

    t = shown(out('kshell.DD'), 'shell typed')
    for part in ('$MA,1$ | a"b\'c', 'open\\n.tables\\n', 'cancelled fine', 'Unknown command .nonsense',
                 '\nStopped.\n', 'x\n-----', '\n20000\n40000\n', 'still\n-----\nalive\n', 'The rest of the line was not run.',
                 'sql (transaction open)> ', 'A transaction is still open',
                 'kept\nlost\n(2 rows)\n', 'The open transaction was rolled back'):
        has(t, part, 'typed')
    check(t.count('\nStopped.\n') == 3, '%d statements stopped, not 3' % t.count('\nStopped.\n'))
    has(t, 'The whole transaction was rolled back.', 'Ctrl-Alt-C in a transaction')
    has(t, 'left\n----\n1\n', 'the rows after it')
    check('\nskipped\n' not in t, 'the rest of a line ran after an error')
    is_('quit_journal', 0)
    t = shown(out('after.DD'), 'after quit')
    is_('rc_after', 0)
    has(t, 'n\n-\n1\n', 'rows after .quit in a transaction')
    is_('esc_journal_seen', 1)
    is_('esc_dead', 1)
    is_('esc_journal', 0)
    try:
        db = sqlite3.connect(out('my.db'))
        got = db.execute('SELECT id,body FROM notes').fetchall()
        check(got == [(1, 'first note'), (2, 'second\nnote, over two lines')], 'my.db here: %r' % got)
        db.close()
    except sqlite3.Error as e:
        check(False, 'my.db: %s' % e)
    return log


def main():
    global ARGS
    ap = argparse.ArgumentParser()
    ap.add_argument('--base', default=os.path.join(SQ, 'base.raw'))
    ap.add_argument('--mutate', choices=sorted(MUTATIONS))
    ap.add_argument('--screenshot', default=os.path.join(WORK, 'shell.png'))
    ARGS = ap.parse_args()
    ARGS.screenshot = os.path.abspath(ARGS.screenshot)
    os.makedirs(WORK, exist_ok=True)
    for n in ('Sqlite.BIN.Z', 'Sqlite.STAMP'):
        if os.path.exists(os.path.join(WORK, n)):
            os.remove(os.path.join(WORK, n))
    check(subprocess.run([sys.executable, '-B', os.path.join(HERE, 'make_api.py'), '--check']
                         ).returncode == 0, 'SqlApi.HH is out of date')
    b = blocks()
    img = image(ARGS.mutate)
    batch(img, b)
    keys(img, b)
    os.remove(img)
    for n in ('sq-shell-a', 'sq-shell-k'):
        for ext in ('raw',):
            path = os.path.join(VMS, '%s.%s' % (n, ext))
            if os.path.exists(path):
                os.remove(path)
    print('%d checks, %d failed%s' % (checks, len(fails),
                                      ' (mutation %s)' % ARGS.mutate if ARGS.mutate else ''))
    sys.exit(1 if fails else 0)


if __name__ == '__main__':
    main()

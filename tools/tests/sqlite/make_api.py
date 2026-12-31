#!/usr/bin/env python3
"""Make src/System/Sql/SqlApi.HH, what a program sees of the database after SqlLoad:
one extern for each public function of the translation and the public constants.

    make_api.py           write it
    make_api.py --check   fail if the file no longer fits the translation
"""
import glob, os, re, sys

TOP = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
SRC = os.path.join(TOP, 'src', 'System', 'Sqlite')
OUT = os.path.join(TOP, 'src', 'System', 'Sql', 'SqlApi.HH')

# A definition starts in column 0 and has its brace on a line of its own.
FUNC = re.compile(r'^([A-Za-z_]\w*(?: \w+)*) +(\**)(sqlite3_\w+)\(([^;{]*?)\)[ \t]*(?://[^\n]*)?\n\{',
                  re.M | re.S)
# The constants of sqlite3.h. Compile options (SQLITE_OMIT_... and so on) are left out.
CONST = re.compile(r'^#define (SQLITE_(?:OK|ERROR|INTERNAL|PERM|ABORT|BUSY|LOCKED|NOMEM|READONLY|'
                   r'INTERRUPT|IOERR|CORRUPT|NOTFOUND|FULL|CANTOPEN|PROTOCOL|EMPTY|SCHEMA|TOOBIG|'
                   r'CONSTRAINT|MISMATCH|MISUSE|NOLFS|AUTH|FORMAT|RANGE|NOTADB|NOTICE|WARNING|ROW|DONE|'
                   r'OPEN|CONFIG|DBCONFIG|STATUS|DBSTATUS|STMTSTATUS|LIMIT|PREPARE|TXN|INTEGER|FLOAT|'
                   r'TEXT|BLOB|NULL|UTF8|TRANSIENT|STATIC|DETERMINISTIC|DIRECTONLY|INNOCUOUS)'
                   r'(?:_\w+)?)\b.*$', re.M)

HEAD = '''//SqlApi.HH - made by tools/tests/sqlite/make_api.py from src/System/Sqlite. Don't edit.
//
//The public functions and constants of SQLite, under the original's names, so its own
//documentation applies. SqlLoad() includes this file once, in the Adam task, where every task
//sees it. Programs must NOT include it or declare the functions again: a second extern of the
//same name binds to nothing. The classes are only named here; Sqlite.HH has their insides.
'''


def make():
    funcs = {}
    for name in sorted(glob.glob(os.path.join(SRC, '*.HC'))):
        for m in FUNC.finditer(open(name, encoding='latin-1').read()):
            funcs[m[3]] = '%s %s%s(%s);' % (m[1], m[2], m[3], ' '.join(m[4].split()))
    classes = sorted(set(re.findall(r'\bC(?:sqlite3\w*|Mem)\b', ' '.join(funcs.values()))))
    header = open(os.path.join(SRC, 'Sqlite.HH'), encoding='latin-1').read()
    consts = [m[0].split('//')[0].rstrip() for m in CONST.finditer(header)]
    lines = ['extern class %s;' % c for c in classes]
    lines += [''] + consts + ['', 'extern U0 SqInitTables();']
    lines += ['extern ' + funcs[f] for f in sorted(funcs)]
    return HEAD + '\n' + '\n'.join(lines) + '\n'


if __name__ == '__main__':
    text = make()
    if '--check' in sys.argv:
        if open(OUT, encoding='latin-1').read() != text:
            sys.exit('SqlApi.HH does not fit the translation: run tools/tests/sqlite/make_api.py')
        print('SqlApi.HH fits the translation')
    else:
        open(OUT, 'w', encoding='latin-1').write(text)

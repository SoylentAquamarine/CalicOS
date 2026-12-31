#!/usr/bin/env python3
"""vdbe.py's group sql: the programs of real statements.

The translation has no SQL parser yet. A second copy of the original (the "oracle") prepares
each statement; the program it made is read out of its memory and written as ordinary loader
commands, so both sides build it with sqlite3Vdbe... calls and run it. The oracle then runs the
statement itself, which moves its database on for the next one, and its rows are compared with
the rows of the copied program, to show that the copy is faithful.

Only the OP_Transaction cookie check (P5) is switched off: there is no schema to reload.
"""
import ctypes as C
import os, shutil

import vdbeyard as Y
from vdbe import Prog, Script

P, I = C.c_void_p, C.c_int
NAME = 'C:/Temp/q.db'
# these run SQL text or edit a parsed schema
NEEDS_PARSER = ('ParseSchema', 'Vacuum', 'SqlExec', 'LoadAnalysis', 'DropTable', 'DropIndex',
                'DropTrigger')

SCHEMA = """
CREATE TABLE dept(id INTEGER PRIMARY KEY, name TEXT COLLATE NOCASE UNIQUE, floor INT);
CREATE TABLE emp(id INTEGER PRIMARY KEY, dept INT REFERENCES dept(id) ON DELETE SET NULL,
    name TEXT NOT NULL, pay REAL CHECK(pay>0), note BLOB, boss INT);
CREATE INDEX emp_dept ON emp(dept, pay DESC);
CREATE INDEX emp_name ON emp(lower(name), id) WHERE pay>100;
CREATE TABLE log(seq INTEGER PRIMARY KEY AUTOINCREMENT, what TEXT, who INT);
CREATE TABLE kv(k TEXT PRIMARY KEY, v, n INT DEFAULT 7) WITHOUT ROWID;
CREATE TABLE strict_t(a INT, b TEXT, c REAL, d ANY) STRICT;
CREATE TABLE parent(x INTEGER PRIMARY KEY, y);
CREATE TABLE child(z UNIQUE, x INT REFERENCES parent DEFERRABLE INITIALLY DEFERRED);
CREATE TRIGGER emp_ai AFTER INSERT ON emp BEGIN
    INSERT INTO log(what, who) VALUES('add ' || new.name, new.id);
END;
CREATE TRIGGER emp_au AFTER UPDATE OF pay ON emp WHEN new.pay<>old.pay BEGIN
    INSERT INTO log(what, who) VALUES('pay ' || old.pay || ' -> ' || new.pay, new.id);
END;
CREATE TRIGGER emp_bd BEFORE DELETE ON emp WHEN old.id<5 BEGIN
    SELECT RAISE(IGNORE);
END;
CREATE VIEW rich AS SELECT name, pay, dept FROM emp WHERE pay>500;
INSERT INTO dept VALUES(1,'Sales',1),(2,'Kitchen',0),(3,'Ops',2),(4,'Empty',9);
WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<120)
INSERT INTO emp SELECT i, 1+i%3, printf('%s%03d', CASE i%4 WHEN 0 THEN 'Ann' WHEN 1 THEN 'bob'
    WHEN 2 THEN 'Cy' ELSE 'dee' END, i), 50+(i*37)%911+0.5*(i%3),
    CASE WHEN i%5=0 THEN zeroblob(i*11) END, CASE WHEN i>3 THEN i/4 END FROM c;
INSERT INTO kv(k,v) VALUES('a',1),('b',2.5),('c','three'),('d',x'00ff'),('e',NULL);
INSERT INTO parent VALUES(1,'one'),(2,'two');
"""

STATEMENTS = [
    "SELECT * FROM emp WHERE id=17",
    "SELECT count(*), sum(pay), avg(pay), min(name), max(pay), total(id), group_concat(id) FROM emp",
    "SELECT e.name, d.name, pay FROM emp e JOIN dept d ON d.id=e.dept WHERE pay>800 ORDER BY pay, e.name",
    "SELECT d.name, count(*), sum(pay) FROM dept d LEFT JOIN emp e ON e.dept=d.id GROUP BY d.id ORDER BY 3 DESC",
    "SELECT dept, count(*) c FROM emp GROUP BY dept HAVING c>39 ORDER BY dept DESC",
    "SELECT DISTINCT substr(name,1,1) FROM emp ORDER BY 1",
    "SELECT DISTINCT dept, boss%3 FROM emp",
    "SELECT name FROM emp WHERE dept=2 AND pay BETWEEN 200 AND 400",
    "SELECT name, pay FROM emp ORDER BY pay DESC, name LIMIT 7 OFFSET 3",
    "SELECT id FROM emp WHERE lower(name)='ann008' AND pay>100",
    "SELECT name FROM emp WHERE name LIKE 'c%' AND id<40 ORDER BY name COLLATE NOCASE",
    "SELECT id FROM emp WHERE dept IN (SELECT id FROM dept WHERE floor>0) AND id%7=0",
    "SELECT id, (SELECT name FROM dept WHERE dept.id=emp.dept) FROM emp WHERE id<12",
    "SELECT name FROM dept d WHERE NOT EXISTS (SELECT 1 FROM emp WHERE emp.dept=d.id)",
    "SELECT a.id, b.id FROM emp a, emp b WHERE a.boss=b.id AND a.pay>b.pay+500",
    "SELECT a.name, b.name FROM dept a CROSS JOIN dept b WHERE a.floor<b.floor",
    "SELECT * FROM dept RIGHT JOIN emp ON dept.id=emp.dept AND floor=1 WHERE emp.id<9",
    "SELECT * FROM dept FULL JOIN kv ON dept.id=kv.v",
    "SELECT id FROM emp WHERE id<20 UNION SELECT dept FROM emp ORDER BY 1",
    "SELECT dept FROM emp INTERSECT SELECT id FROM dept",
    "SELECT id FROM dept EXCEPT SELECT dept FROM emp",
    "SELECT id FROM dept UNION ALL SELECT id FROM emp WHERE id>115",
    "WITH RECURSIVE t(id,depth) AS (SELECT 1,0 UNION ALL SELECT emp.id, depth+1 FROM emp, t "
    "WHERE emp.boss=t.id ORDER BY 2 DESC) SELECT * FROM t LIMIT 40",
    "WITH RECURSIVE c(x) AS (VALUES(1) UNION SELECT (x*7)%31 FROM c) SELECT sum(x), count(*) FROM c",
    "SELECT name, pay, row_number() OVER w, rank() OVER w, dense_rank() OVER w, "
    "sum(pay) OVER w FROM emp WHERE id<30 WINDOW w AS (PARTITION BY dept ORDER BY pay/100)",
    "SELECT id, sum(id) OVER (ORDER BY id ROWS BETWEEN 3 PRECEDING AND 2 FOLLOWING), "
    "max(pay) OVER (ORDER BY id ROWS BETWEEN 5 PRECEDING AND CURRENT ROW), "
    "lag(name,2,'-') OVER (ORDER BY id), lead(id) OVER (ORDER BY id) FROM emp WHERE id<25",
    "SELECT id, ntile(4) OVER (ORDER BY pay), percent_rank() OVER (ORDER BY pay), "
    "cume_dist() OVER (ORDER BY pay), first_value(name) OVER (ORDER BY pay), "
    "last_value(name) OVER (ORDER BY pay), nth_value(id,3) OVER (ORDER BY pay) FROM emp WHERE id<22",
    "SELECT id, count(*) OVER (ORDER BY pay/200 RANGE BETWEEN 1 PRECEDING AND 1 FOLLOWING), "
    "group_concat(id) OVER (ORDER BY pay/200 GROUPS BETWEEN CURRENT ROW AND 1 FOLLOWING "
    "EXCLUDE TIES) FROM emp WHERE id<18",
    "SELECT d, n FROM (SELECT dept d, count(*) n FROM emp GROUP BY dept) AS s, dept WHERE dept.id=s.d",
    "SELECT * FROM rich ORDER BY dept, pay LIMIT 9",
    "SELECT r.name FROM rich r JOIN rich s ON r.dept=s.dept AND r.pay=s.pay",
    "SELECT emp.id, kv.k FROM emp, kv WHERE emp.id%5=length(kv.k) AND emp.id<30",
    "SELECT a.id, b.id FROM emp a JOIN emp b ON a.name=b.name AND a.pay=b.pay WHERE a.id<20",
    "SELECT CASE dept WHEN 1 THEN 'x' ELSE upper(name) END, typeof(note), length(note), "
    "coalesce(boss,-1), pay%7, -id, ~id, id<<3, NOT boss FROM emp WHERE id%9=0",
    "SELECT max(name COLLATE NOCASE), min(pay) FROM emp WHERE dept=1",
    "SELECT name, max(pay) FROM emp",
    "SELECT dept, name, max(pay) FROM emp GROUP BY dept",
    "SELECT count(DISTINCT dept), sum(DISTINCT boss%5), group_concat(DISTINCT dept) FROM emp",
    "SELECT group_concat(name, ',' ORDER BY pay DESC) FROM emp WHERE id<15",
    "SELECT count(*) FILTER (WHERE pay>500), sum(pay) FILTER (WHERE dept=2) FROM emp",
    "SELECT * FROM (VALUES (1,'a'),(2,'b'),(3,'c')) ORDER BY 2 DESC",
    "SELECT * FROM kv WHERE k>='b' ORDER BY k DESC",
    "SELECT 9223372036854775807+1, -9223372036854775808/-1, 1/0, 1.0/0, 'a'<x'00', 5 IS NOT NULL, "
    "CAST('12.5abc' AS NUMERIC), CAST(x'3132' AS INTEGER), 2.0*3, round(1.0/3,4)",
    "SELECT abs(-9223372036854775807-1)",
    "PRAGMA integrity_check",
    "PRAGMA quick_check",
    "PRAGMA foreign_key_check",
    "PRAGMA user_version",
    "PRAGMA user_version=41",
    "PRAGMA page_count",
    "PRAGMA freelist_count",
    "PRAGMA max_page_count",
    "PRAGMA journal_mode",
    # changes
    "INSERT INTO emp(dept,name,pay) VALUES(1,'new one',321.5)",
    "INSERT INTO emp(dept,name,pay) VALUES(2,'two',10),(3,'three',20),(1,'four',30)",
    "INSERT INTO emp(dept,name,pay) SELECT dept, name||'+', pay+1 FROM emp WHERE id<10",
    "INSERT INTO emp(id,name,pay) VALUES(1,'dup',5)",
    "INSERT OR IGNORE INTO emp(id,name,pay) VALUES(1,'dup',5),(900,'kept',6)",
    "INSERT OR REPLACE INTO emp(id,name,pay,dept) VALUES(900,'replaced',7,2)",
    "INSERT INTO emp(id,name,pay) VALUES(901,'ok',1),(902,NULL,2)",
    "INSERT OR FAIL INTO emp(id,name,pay) VALUES(903,'first',1),(903,'second',2)",
    "INSERT INTO emp(id,name,pay) VALUES(904,'neg',-1)",
    "INSERT INTO dept VALUES(8,'SALES',1)",
    "INSERT INTO dept VALUES(8,'Sales',3) ON CONFLICT(name) DO UPDATE SET floor=floor+excluded.floor",
    "INSERT INTO kv(k,v) VALUES('a',100),('f',6) ON CONFLICT DO UPDATE SET v=excluded.v, n=n+1",
    "INSERT INTO kv(k,v) VALUES('b',0) ON CONFLICT DO NOTHING",
    "UPDATE emp SET pay=pay*1.1 WHERE dept=2",
    "UPDATE emp SET pay=pay WHERE id<20",
    "UPDATE emp SET id=id+2000 WHERE id BETWEEN 10 AND 14",
    "UPDATE emp SET name='z'||name, dept=NULL WHERE pay<150",
    "UPDATE OR ROLLBACK emp SET id=1 WHERE id=2",
    "UPDATE emp SET pay=d.floor+pay FROM dept d WHERE d.id=emp.dept AND emp.id<30",
    "UPDATE kv SET k=k||'!', n=n*2 WHERE k<'c'",
    "UPDATE emp SET note=randomblob(0) WHERE id=7 RETURNING id, name, typeof(note)",
    "DELETE FROM emp WHERE id<30 AND id%3=0",
    "DELETE FROM emp WHERE id IN (1,2,3)",
    "DELETE FROM dept WHERE id=3",
    "DELETE FROM kv WHERE v IS NULL RETURNING *",
    "DELETE FROM log WHERE seq<5",
    "INSERT INTO log(what) VALUES('by hand') RETURNING seq",
    "DELETE FROM emp WHERE name GLOB 'z*'",
    "INSERT INTO strict_t VALUES(1,'b',2.5,x'01'),(2,3,4,'five')",
    "INSERT INTO strict_t VALUES(1,'b','not a number',0)",
    "INSERT INTO child VALUES(1,1),(2,2)",
    "INSERT INTO child VALUES(3,9)",
    "DELETE FROM parent WHERE x=1",
    "BEGIN",
    "INSERT INTO child VALUES(4,7)",
    "COMMIT",
    "INSERT INTO parent VALUES(7,'seven')",
    "COMMIT",
    # a statement that fails inside a transaction: its changes are not counted, and the count of
    # deferred foreign key violations goes back to what it was, here one
    "BEGIN",
    "INSERT INTO child VALUES(11,98)",
    "INSERT INTO child VALUES(10,99),(10,1)",
    "INSERT INTO emp(id,name,pay) VALUES(906,'ok',1),(907,NULL,2)",
    "COMMIT",
    "ROLLBACK",
    "BEGIN IMMEDIATE",
    "SAVEPOINT a",
    "DELETE FROM emp WHERE id>100",
    "SAVEPOINT b",
    "UPDATE emp SET pay=1",
    "SELECT count(*), sum(pay) FROM emp",
    "ROLLBACK TO b",
    "INSERT INTO emp(id,name,pay) VALUES(5000,'sp',1),(5000,'sp',1)",
    "RELEASE b",
    "RELEASE a",
    "SELECT count(*), sum(pay) FROM emp",
    "ROLLBACK",
    "SELECT count(*), sum(pay) FROM emp",
    "DELETE FROM emp",
    "SELECT count(*), max(seq) FROM log",
    "PRAGMA integrity_check",
]


def signed16(x):
    return x - 0x10000 if x & 0x8000 else x


class Reader:
    """A prepared statement of the oracle, read as a Prog."""

    def __init__(self, oracle):
        self.o, self.y = oracle, oracle.y
        self.names = {n: k for k, n in oracle.opcodes.items()}

    def get(self, a, struct_, field, kind=P):
        return self.y.get(a, struct_, field, kind)

    def cstr(self, p):
        return C.string_at(p) if p else b''

    def table(self, t):
        cols, n = [], signed16(self.get(t, 'Table', 'nCol', C.c_uint16))
        a = self.get(t, 'Table', 'aCol')
        for i in range(n):
            c = a + i * self.y.size['Column']
            cols.append((self.cstr(self.get(c, 'Column', 'zCnName')).decode().replace(' ', '_'),
                         self.get(c, 'Column', 'affinity', C.c_ubyte),
                         self.get(c, 'Column', 'eCType', C.c_ubyte),
                         self.get(c, 'Column', 'colFlags', C.c_uint16)))
        return (self.cstr(self.get(t, 'Table', 'zName')).decode(),
                self.get(t, 'Table', 'tabFlags', C.c_uint),
                signed16(self.get(t, 'Table', 'iPKey', C.c_uint16)),
                signed16(self.get(t, 'Table', 'nNVCol', C.c_uint16)), cols)

    def keyinfo(self, k):
        nk = self.get(k, 'KeyInfo', 'nKeyField', C.c_uint16)
        nall = self.get(k, 'KeyInfo', 'nAllField', C.c_uint16)
        coll, flags = k + self.y.at('KeyInfo', 'aColl'), self.get(k, 'KeyInfo', 'aSortFlags')
        fields = []
        for i in range(nall):
            c = P.from_address(coll + 8 * i).value
            fields.append((self.cstr(P.from_address(c).value).decode() if c else '-',
                           C.c_ubyte.from_address(flags + i).value))
        return ('k', nk, fields)

    def mem(self, m):
        f = self.get(m, 'sqlite3_value', 'flags', C.c_uint16)
        u = m + self.y.at('sqlite3_value', 'u')
        if f & Y.MEM_Null:
            return ('mem', 'n')
        if f & (Y.MEM_Str | Y.MEM_Blob):
            n = self.get(m, 'sqlite3_value', 'n', I)
            data = C.string_at(self.get(m, 'sqlite3_value', 'z'), n)
            return ('mem', 't' if f & Y.MEM_Str else 'b', data)
        if f & Y.MEM_Real:
            return ('mem', 'r', C.c_uint64.from_address(u).value)
        return ('mem', 'i', C.c_int64.from_address(u).value)

    def func(self, f):
        return (self.cstr(self.get(f, 'FuncDef', 'zName')).decode(),
                signed16(self.get(f, 'FuncDef', 'nArg', C.c_uint16)))

    def program(self, a, nop, stack):
        """The instructions after OP_Init. stack: the sub-programs being copied."""
        size = self.y.size['VdbeOp']
        prog = Prog()
        for i in range(nop):
            op = a + i * size
            # ReleaseReg: only a debug build of the original emits it (--debug-yard)
            name = self.names.get(self.get(op, 'VdbeOp', 'opcode', C.c_ubyte), 'Noop')
            p1, p2, p3 = (self.get(op, 'VdbeOp', f, I) for f in ('p1', 'p2', 'p3'))
            p5 = self.get(op, 'VdbeOp', 'p5', C.c_uint16)
            t = C.c_byte.from_address(op + self.y.at('VdbeOp', 'p4type')).value
            p = self.get(op, 'VdbeOp', 'p4')
            if i == 0:
                assert name == 'Init', name
                prog.init = (p1, p2)
                continue
            if name in NEEDS_PARSER:
                raise KeyError(name)
            p4 = None
            if name == 'Transaction':
                p5, t = 0, 0
                p = 0
            if t == Y.P4_INT32:
                p4 = ('i', I.from_address(op + self.y.at('VdbeOp', 'p4')).value)
            elif t in (Y.P4_STATIC, Y.P4_DYNAMIC, 0):
                if p:
                    p4 = ('s', C.string_at(p, p1) if name == 'Blob' else self.cstr(p))
            elif t == Y.P4_COLLSEQ:
                p4 = ('coll', self.cstr(P.from_address(p).value).decode())
            elif t == Y.P4_KEYINFO:
                p4 = self.keyinfo(p)
            elif t == Y.P4_FUNCDEF:
                p4 = ('def',) + self.func(p)
            elif t == Y.P4_FUNCCTX:
                fname, narg = self.func(self.get(p, 'sqlite3_context', 'pFunc'))
                p4 = ('func', fname, narg, self.get(p, 'sqlite3_context', 'argc', C.c_uint16),
                      int(name == 'PureFunc'))
            elif t == Y.P4_MEM:
                p4 = self.mem(p)
            elif t == Y.P4_INTARRAY:
                n = C.c_uint.from_address(p).value
                p4 = ('ai', [C.c_uint.from_address(p + 4 * k).value for k in range(n + 1)])
            elif t in (Y.P4_TABLE, Y.P4_TABLEREF):
                p4 = ('tab', self.table(p)) if p else None
            elif t == Y.P4_INDEX:
                n = self.get(p, 'Index', 'nColumn', C.c_uint16)
                cols = self.get(p, 'Index', 'aiColumn')
                p4 = ('idx', [C.c_int16.from_address(cols + 2 * k).value for k in range(n)],
                      self.table(self.get(p, 'Index', 'pTable')))
            elif t == Y.P4_SUBPROGRAM:
                address = i                     # in the Prog, instruction i is address i
                if p in stack:
                    prog.selfs.append((address, stack[p]))
                else:
                    stack[p] = None
                    child = self.program(self.get(p, 'SubProgram', 'aOp'),
                                         self.get(p, 'SubProgram', 'nOp', I), stack)
                    del stack[p]
                    prog.subs[address] = (child, self.get(p, 'SubProgram', 'nMem', I),
                                          self.get(p, 'SubProgram', 'nCsr', I),
                                          self.get(p, 'SubProgram', 'token'))
            elif t != Y.P4_SUBRTNSIG:
                raise ValueError('P4 type %d of %s' % (t, name))
            prog.ops.append([name, p1, p2, p3, p4, p5])
        return prog

    def read(self, v):
        L = self.o.L
        prog = self.program(self.get(v, 'Vdbe', 'aOp'), self.get(v, 'Vdbe', 'nOp', I), {})
        ncsr = self.get(v, 'Vdbe', 'nCursor', I)
        nmem = self.get(v, 'Vdbe', 'nMem', I)
        # sqlite3VdbeMakeReady() adds the cursors' registers to Parse.nMem again
        prog.mem, prog.cursors = nmem - ncsr - (1 if ncsr == 0 and nmem > 0 else 0), ncsr
        prog.nvar = signed16(self.get(v, 'Vdbe', 'nVar', C.c_uint16))
        prog.multi = prog.abort = int(self.get(v, 'Vdbe', 'usesStmtJournal', C.c_uint))
        prog.counts = self.get(v, 'Vdbe', 'changeCntOn', C.c_uint)
        prog.cols = [self.cstr(L.sqlite3_column_name(v, i)).decode().replace(' ', '_') or '_'
                     for i in range(L.sqlite3_column_count(v))]
        return prog


class Oracle:
    def __init__(self, run):
        folder = os.path.join(run.here, 'oracle')
        os.makedirs(folder, exist_ok=True)
        lib = os.path.join(folder, 'liboracle.so')     # its own globals: the PRNG, the heap
        shutil.copy(run.lib, lib)
        self.e = Y.Engine(lib, run.layout, {}, not run.a.no_asserts)
        self.e.trace = False
        self.e.line(['O', '0', NAME, '1024', '0', '0', '200'])
        self.db = P(self.e.db[0]['db'])

    def exec(self, sql):
        rc = self.e.L.sqlite3_exec(self.db, sql.encode(), None, None, None)
        assert rc == 0, (sql, self.e.L.sqlite3_errmsg(self.db))

    def prepare(self, sql):
        v = P()
        rc = self.e.L.sqlite3_prepare_v2(self.db, sql.encode(), -1, C.byref(v), None)
        assert rc == 0, (sql, self.e.L.sqlite3_errmsg(self.db))
        return v.value

    def finish(self, v):
        L, rows = self.e.L, []
        while True:
            rc = L.sqlite3_step(v)
            if rc != Y.ROW:
                break
            rows.append('row' + ''.join(self.e.col(v, i)
                                        for i in range(L.sqlite3_data_count(v))))
        L.sqlite3_finalize(v)
        return rows, rc


def group_sql(run):
    oracle = Oracle(run)
    oracle.exec('PRAGMA page_size=1024')
    oracle.exec(SCHEMA)
    initial = {NAME: bytes(oracle.e.files[NAME])}
    oracle.exec('PRAGMA foreign_keys=ON')
    y = run.engine(initial)
    sc = Script(y)
    sc('TRACE', 0)
    sc('O', 0, NAME, 1024, 0, 0, 200)
    sc('CFG', 0, 1002, 1)               # foreign keys, as the oracle's statements expect
    sc('MEMBASE')
    sc('TRACE', 1)
    reader = Reader(oracle.e)
    done, skipped, unfaithful = 0, [], []
    # the second round finds a changed database: other rows, other errors
    for turn in range(2):
        for n, sql in enumerate(STATEMENTS):
            v = oracle.prepare(sql)
            try:
                prog = reader.read(v)
            except KeyError as x:                   # not run by either side
                skipped.append((sql, str(x)))
                oracle.e.L.sqlite3_finalize(v)
                continue
            sc('SAY', 's%d.%d' % (turn, n))
            prog.load(sc, 0, 0)
            # kept as prepare_v2 keeps it, so that step returns the error's own code
            sc('SQL', 0, 0x80, Y.hexs(sql))
            if prog.counts:
                sc('CC', 0)
            out = sc('G', 0, 2000)
            sc('INF', 0)
            sc('DBINFO', 0)
            sc('F', 0)
            want, rc = oracle.finish(v)
            got = [x for x in out if x.startswith('row')]
            end = [x for x in out if x.startswith('=')]
            end = int(end[-1].split()[1]) if end else -1
            if got != want or end != rc:
                unfaithful.append((sql, rc, end, want[:3], got[:3]))
            done += 1
    sc('TRACE', 0)
    sc('H', NAME)
    sc('X', 0, 0)
    sc('MEM')
    print('sql: %d programs copied from %d statements; %d statements need the parser; '
          '%d copies did not behave like the statement' % (
              done, len(STATEMENTS), len(skipped), len(unfaithful)))
    for x in skipped[:5]:
        print('  skipped:', x)
    for x in unfaithful[:8]:
        print('  unfaithful:', x)
    if unfaithful:
        run.fail.append('%d copied programs differ from their statements' % len(unfaithful))
    run.vm(y, sc.lines, initial, [NAME], run.a.seconds)

-- Step 13, "First SQL": run by first.py in CalicOS and in the original, everything compared.
-- A statement starts in the first column; indented lines continue it. "--" lines are comments,
-- "." lines are orders to the runner (see first.py).

-- ---------------------------------------------------------------- tables
CREATE TABLE t1(a INTEGER PRIMARY KEY, b TEXT, c REAL, d BLOB, e)
CREATE TABLE IF NOT EXISTS t1(x)
CREATE TABLE t1(x)
CREATE TABLE dept(id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE COLLATE NOCASE,
    floor INT DEFAULT 1 CHECK(floor>=0))
CREATE TABLE emp(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT, dept INT REFERENCES dept(id)
    ON DELETE SET NULL ON UPDATE CASCADE, salary NUMERIC(10,2) DEFAULT 1000, boss INTEGER,
    joined TEXT DEFAULT '2000-01-01')
CREATE TABLE kv(k TEXT, n INT, v, PRIMARY KEY(k, n)) WITHOUT ROWID
CREATE TABLE st(i INTEGER, t TEXT, r REAL, b BLOB, a ANY) STRICT
CREATE TABLE gen(a INT, b INT AS (a*2), c TEXT GENERATED ALWAYS AS ('#'||a) STORED, d INT)
CREATE TABLE [odd name](  "a b" , `c d`, [select] TEXT)
CREATE TABLE dflt(x DEFAULT (1+2*3), y DEFAULT -5, z DEFAULT 'it''s', w DEFAULT x'0AFF', v DEFAULT NULL, u DEFAULT TRUE)
CREATE TEMP TABLE tmp1(q, r)
CREATE TABLE copy1 AS SELECT 1 AS one, 'two' AS two, 3.5 three, NULL four, x'05' five
CREATE TABLE sqlite_no(x)
CREATE TABLE bad1(a, a)
CREATE TABLE bad2(a PRIMARY KEY, b PRIMARY KEY)
CREATE TABLE bad3(a INT AUTOINCREMENT)
CREATE TABLE bad4(a) WITHOUT ROWID
CREATE TABLE bad5(a WIBBLE) STRICT
CREATE TABLE bad6(a, CHECK((SELECT 1)))
CREATE TABLE bad7(a DEFAULT (b))
CREATE TABLE bad8(a, FOREIGN KEY(nope) REFERENCES t1)
SELECT type, name, tbl_name, rootpage, sql FROM sqlite_schema ORDER BY rowid
SELECT * FROM temp.sqlite_schema
SELECT * FROM copy1
PRAGMA table_info(copy1)
PRAGMA table_xinfo(gen)
PRAGMA table_list

-- ---------------------------------------------------------------- indexes, views, triggers
CREATE INDEX i1b ON t1(b)
CREATE UNIQUE INDEX i1c ON t1(c, b DESC)
CREATE INDEX i1x ON t1(length(b), lower(b)) WHERE b IS NOT NULL
CREATE INDEX emp_dept ON emp(dept, salary DESC, name COLLATE NOCASE)
CREATE INDEX emp_boss ON emp(boss)
CREATE INDEX IF NOT EXISTS emp_boss ON emp(boss)
CREATE INDEX emp_boss ON emp(boss)
CREATE INDEX nope ON nosuch(a)
CREATE INDEX nope ON t1(nosuch)
CREATE INDEX nope ON t1(random())
CREATE VIEW v_emp AS SELECT e.id, e.name, d.name AS dname, e.salary FROM emp e
    LEFT JOIN dept d ON d.id=e.dept
CREATE VIEW v_rich(who, pay) AS SELECT name, salary FROM emp WHERE salary>2000
CREATE VIEW v_bad AS SELECT * FROM nosuch
CREATE TABLE log(seq INTEGER PRIMARY KEY, what TEXT, old, new)
CREATE TRIGGER emp_ai AFTER INSERT ON emp BEGIN
    INSERT INTO log(what, old, new) VALUES('ins', NULL, new.name);
  END
CREATE TRIGGER emp_au AFTER UPDATE OF salary ON emp WHEN new.salary<>old.salary BEGIN
    INSERT INTO log(what, old, new) VALUES('upd', old.salary, new.salary);
  END
CREATE TRIGGER emp_bd BEFORE DELETE ON emp BEGIN
    SELECT RAISE(ABORT, 'the boss stays') WHERE old.boss IS NULL AND old.id=1;
    SELECT RAISE(IGNORE) WHERE old.name='keep';
    INSERT INTO log(what, old) VALUES('del', old.name);
  END
CREATE TRIGGER v_ins INSTEAD OF INSERT ON v_rich BEGIN
    INSERT INTO emp(name, salary) VALUES(new.who, new.pay);
  END
CREATE TRIGGER v_upd INSTEAD OF UPDATE ON v_rich BEGIN
    UPDATE emp SET salary=new.pay WHERE name=old.who;
  END
CREATE TRIGGER v_del INSTEAD OF DELETE ON v_rich BEGIN
    DELETE FROM emp WHERE name=old.who;
  END
CREATE TRIGGER bad_t AFTER INSERT ON nosuch BEGIN SELECT 1; END
CREATE TRIGGER emp_ai AFTER INSERT ON emp BEGIN SELECT 1; END

-- ---------------------------------------------------------------- inserts
INSERT INTO dept VALUES(1,'Office',2),(2,'Workshop',0),(3,'Lab',3)
INSERT INTO dept(name) VALUES('Attic')
INSERT INTO dept(name) VALUES('office')
INSERT INTO dept(name, floor) VALUES('Cellar', -1)
INSERT INTO dept(name) VALUES(NULL)
INSERT INTO emp(name, dept, salary, boss) VALUES('Ada', 1, 3000, NULL)
INSERT INTO emp(name, dept, salary, boss) VALUES('Bob', 1, 2500.5, 1),('Cyd', 2, 1800, 1),
    ('Dee', 2, '2200', 3), ('Eve', 3, 4000, 1), ('Fay', NULL, NULL, 5), ('Gus', 3, 999.999, 5)
INSERT INTO emp(name, dept) VALUES('Hal', 9)
INSERT INTO emp DEFAULT VALUES
INSERT INTO emp(id, name) VALUES(100, 'keep')
INSERT INTO emp(name) VALUES('after100')
INSERT INTO t1 VALUES(1,'one',1.5,x'01',1),(2,'two',2.5,x'0202','x'),(3,'Three',-3.25,zeroblob(20),NULL)
INSERT INTO t1(b,c,d,e) VALUES('four', 4, x'', 1e300),('five', 5.0, NULL, -9223372036854775807-1)
INSERT INTO t1(a,b) VALUES(1,'dup')
INSERT OR IGNORE INTO t1(a,b) VALUES(1,'dup'),(6,'six')
INSERT OR REPLACE INTO t1(a,b,c) VALUES(2,'TWO',22)
REPLACE INTO t1(a,b,c) VALUES(3,'THREE',33)
INSERT OR FAIL INTO t1(a,b) VALUES(7,'seven'),(1,'dup'),(8,'eight')
INSERT OR ABORT INTO t1(a,b) VALUES(9,'nine'),(1,'dup')
INSERT INTO t1(a,b) VALUES(9,'nine') RETURNING *, a*10 AS ten
INSERT INTO t1(a) VALUES('abc')
INSERT INTO t1(a,b) VALUES(1,2,3)
INSERT INTO t1(nosuch) VALUES(1)
INSERT INTO nosuch VALUES(1)
INSERT INTO t1 SELECT a+100, b, c+100, d, e FROM t1 WHERE a<4
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<400)
    INSERT INTO kv SELECT printf('k%03d', i%37), i, printf('%.*c', i%90, 'x') FROM n
INSERT INTO kv VALUES('k001', 1, 'dup')
INSERT INTO kv VALUES(NULL, 1, 'null key')
INSERT INTO kv VALUES('k001', 1, 'up') ON CONFLICT(k, n) DO UPDATE SET v=excluded.v||'/'||kv.n
INSERT INTO kv VALUES('k001', 1, 'up2') ON CONFLICT DO NOTHING
INSERT INTO kv VALUES('k002', 2, 'up3') ON CONFLICT(k,n) DO UPDATE SET v='no' WHERE kv.n>1000
INSERT INTO kv VALUES('k003', 3, 'up4') ON CONFLICT(k) DO NOTHING
INSERT INTO dept(id,name) VALUES(2,'Shop') ON CONFLICT(id) DO UPDATE SET floor=floor+excluded.floor
    ON CONFLICT(name) DO NOTHING RETURNING *
INSERT INTO st VALUES(1,'t',1.5,x'AA',1),(2.0, 5, 7, x'', 'any'),('3', 'q', '8', NULL, x'01')
INSERT INTO st(i) VALUES('three')
INSERT INTO st(b) VALUES('text')
INSERT INTO st(i) VALUES(2.5)
SELECT i, t, r, b, a, typeof(i), typeof(t), typeof(r), typeof(a) FROM st
INSERT INTO gen(a, d) VALUES(1, 2),(21, NULL)
INSERT INTO gen(a, b) VALUES(1, 2)
SELECT *, rowid FROM gen
INSERT INTO dflt DEFAULT VALUES
INSERT INTO dflt(x, v) VALUES(randomblob(8), random())
SELECT quote(x), quote(y), quote(z), quote(w), quote(v), quote(u) FROM dflt
INSERT INTO [odd name] VALUES(1,2,'three')
SELECT "a b", [c d], "select" FROM "odd name"
INSERT INTO tmp1 SELECT id, name FROM emp
INSERT INTO v_rich VALUES('Ivy', 5000)
UPDATE v_rich SET pay=pay+1 WHERE who='Ivy'
DELETE FROM v_rich WHERE who='Ivy'
INSERT INTO v_emp VALUES(1,'x','y',2)
SELECT * FROM log

-- ---------------------------------------------------------------- updates and deletes
UPDATE emp SET salary=salary*1.1 WHERE dept=1
UPDATE emp SET salary=salary WHERE dept=2
UPDATE emp SET (name, salary)=('Cyd2', 1900) WHERE name='Cyd' RETURNING id, name, salary
UPDATE t1 SET b=b||'!', e=rowid WHERE a BETWEEN 2 AND 6
UPDATE t1 SET a=a+1000 WHERE a>100
UPDATE OR IGNORE t1 SET a=1 WHERE a=2
UPDATE OR REPLACE t1 SET a=6 WHERE a=7
UPDATE t1 SET a=1 WHERE a=2
UPDATE t1 SET nosuch=1
UPDATE emp SET boss=b.id FROM emp b WHERE b.name='Eve' AND emp.name IN ('Fay','Gus')
UPDATE kv SET n=n+1000 WHERE k='k005'
UPDATE kv SET v=NULL WHERE n%7=0
DELETE FROM kv WHERE n%11=0
DELETE FROM kv WHERE k>'k030' AND k<='k033' RETURNING k, n
DELETE FROM emp WHERE id=1
DELETE FROM emp WHERE name='keep'
DELETE FROM emp WHERE name='after100'
DELETE FROM dept WHERE id=3
UPDATE dept SET id=20 WHERE id=2
SELECT * FROM emp ORDER BY id
SELECT * FROM log ORDER BY seq DESC LIMIT 6
SELECT * FROM sqlite_sequence
SELECT changes(), total_changes(), last_insert_rowid()

-- ---------------------------------------------------------------- selects
SELECT * FROM t1
SELECT a, b FROM t1 ORDER BY b COLLATE NOCASE, a DESC
SELECT b FROM t1 ORDER BY 1 LIMIT 3 OFFSET 2
SELECT b FROM t1 ORDER BY a LIMIT 2, 4
SELECT b FROM t1 LIMIT -1 OFFSET 7
SELECT DISTINCT b IS NULL, length(b) FROM t1
SELECT DISTINCT k FROM kv
SELECT e.name, d.name FROM emp e JOIN dept d ON d.id=e.dept ORDER BY 1
SELECT e.name, d.name FROM emp e LEFT JOIN dept d ON d.id=e.dept ORDER BY 2, 1
SELECT e.name, d.name FROM emp e RIGHT JOIN dept d ON d.id=e.dept ORDER BY 2, 1
SELECT e.name, d.name FROM emp e FULL JOIN dept d ON d.id=e.dept ORDER BY 2, 1
SELECT e.name, b.name FROM emp e, emp b WHERE e.boss=b.id
SELECT name FROM emp NATURAL JOIN dept
SELECT * FROM dept a JOIN dept b USING(floor) ORDER BY a.id
SELECT count(*) FROM emp CROSS JOIN dept CROSS JOIN t1
SELECT name, (SELECT name FROM dept WHERE id=emp.dept) FROM emp
SELECT name FROM emp WHERE dept IN (SELECT id FROM dept WHERE floor>0)
SELECT name FROM emp WHERE dept NOT IN (SELECT dept FROM emp WHERE salary>3000)
SELECT name FROM dept d WHERE EXISTS (SELECT 1 FROM emp e WHERE e.dept=d.id AND e.salary>2000)
SELECT name FROM dept d WHERE NOT EXISTS (SELECT 1 FROM emp e WHERE e.dept=d.id)
SELECT * FROM (SELECT dept, count(*) c, sum(salary) s FROM emp GROUP BY dept) WHERE c>1
SELECT (SELECT a, b FROM t1)
SELECT (1,2,3) < (1,2,4), (1,NULL)=(1,2), (SELECT a, b FROM t1 WHERE a=1)=(1,'one')
SELECT a FROM t1 UNION SELECT id FROM dept
SELECT a FROM t1 UNION ALL SELECT id FROM dept ORDER BY 1 DESC
SELECT a FROM t1 INTERSECT SELECT id FROM emp
SELECT a FROM t1 EXCEPT SELECT id FROM emp ORDER BY a
SELECT 1, 'a' UNION VALUES(2, 'b'), (1, 'a') ORDER BY 2
VALUES(1,2),(3,4),(5,6)
SELECT a FROM t1 UNION SELECT a, b FROM t1
SELECT a FROM t1 ORDER BY a UNION SELECT 1
SELECT dept, count(*), sum(salary), avg(salary), min(name), max(salary), total(boss) FROM emp GROUP BY dept
SELECT dept, group_concat(name, ';'), string_agg(name, ',' ORDER BY name DESC) FROM emp GROUP BY dept
SELECT dept, count(*) AS c FROM emp GROUP BY dept HAVING c>1 ORDER BY c DESC, dept
SELECT k, count(*), count(v), count(DISTINCT length(v)) FROM kv GROUP BY k HAVING count(*)>8 LIMIT 10
SELECT count(*) FILTER (WHERE salary>2000), sum(salary) FILTER (WHERE dept=1) FROM emp
SELECT max(salary), name FROM emp
SELECT count(*) FROM emp WHERE 0 GROUP BY dept
SELECT count(*), max(a), sum(a) FROM t1 WHERE a>100000
SELECT sum(x) FROM (VALUES(9223372036854775807),(1)) AS s(x)
SELECT total(column1), avg(column1) FROM (VALUES(9223372036854775807),(1.5))
SELECT a FROM t1 GROUP BY 2
SELECT a FROM t1 HAVING 1
SELECT count(sum(a)) FROM t1
SELECT nosuch FROM t1
SELECT a FROM t1, t1
SELECT rowid, oid, _rowid_ FROM t1 WHERE a=1
SELECT * FROM v_emp ORDER BY id
SELECT * FROM v_rich ORDER BY pay
SELECT * FROM kv WHERE k='k007' AND n>100 ORDER BY n DESC
SELECT * FROM kv WHERE k IN ('k008','k009') AND n<80
SELECT count(*) FROM kv WHERE k BETWEEN 'k010' AND 'k012'
SELECT b FROM t1 WHERE b LIKE 't%' ORDER BY 1
SELECT b FROM t1 WHERE b GLOB 'T*'
SELECT 'abc' LIKE 'A_C', 'a%c' LIKE 'a\%c' ESCAPE '\', 'abc' GLOB 'a[a-c]c', 'aXc' GLOB 'a[^X]c'
SELECT a FROM t1 WHERE a=1 OR b='two!' OR c=33
SELECT name FROM emp INDEXED BY emp_dept WHERE dept=1
SELECT name FROM emp INDEXED BY nosuch WHERE dept=1
SELECT name FROM emp NOT INDEXED WHERE dept=1

-- ---------------------------------------------------------------- with
WITH c(x) AS (SELECT 1) SELECT * FROM c
WITH RECURSIVE f(n, a, b) AS (SELECT 1, 0, 1 UNION ALL SELECT n+1, b, a+b FROM f LIMIT 40)
    SELECT * FROM f WHERE n%5=0
WITH RECURSIVE r(id, name, depth) AS (
    SELECT id, name, 0 FROM emp WHERE boss IS NULL
    UNION ALL SELECT e.id, e.name, depth+1 FROM emp e JOIN r ON e.boss=r.id ORDER BY 3 DESC, 1
    ) SELECT * FROM r
WITH a AS MATERIALIZED (SELECT * FROM emp), b AS NOT MATERIALIZED (SELECT * FROM a WHERE dept=1)
    SELECT count(*) FROM a, b
WITH RECURSIVE t(x) AS (VALUES(1) UNION SELECT (x*3)%17 FROM t) SELECT group_concat(x) FROM t
WITH c AS (SELECT * FROM c) SELECT * FROM c
WITH c(a,b) AS (SELECT 1) SELECT * FROM c
WITH old AS (SELECT a FROM t1 WHERE a>1000) DELETE FROM t1 WHERE a IN old

-- ---------------------------------------------------------------- window functions
SELECT name, dept, salary, row_number() OVER (ORDER BY salary), rank() OVER (ORDER BY dept),
    dense_rank() OVER (ORDER BY dept) FROM emp
SELECT name, sum(salary) OVER (PARTITION BY dept ORDER BY id) FROM emp
SELECT a, sum(a) OVER (ORDER BY a ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING),
    group_concat(a) OVER (ORDER BY a RANGE BETWEEN 2 PRECEDING AND CURRENT ROW) FROM t1
SELECT a, ntile(3) OVER w, lag(a) OVER w, lead(a, 2, -1) OVER w, first_value(b) OVER w,
    last_value(b) OVER w, nth_value(b, 2) OVER w FROM t1 WINDOW w AS (ORDER BY a)
SELECT a, percent_rank() OVER (ORDER BY c), cume_dist() OVER (ORDER BY c) FROM t1
SELECT a, count(*) OVER (ORDER BY a GROUPS BETWEEN 1 PRECEDING AND 1 FOLLOWING EXCLUDE CURRENT ROW),
    max(c) OVER (ORDER BY a ROWS BETWEEN UNBOUNDED PRECEDING AND UNBOUNDED FOLLOWING EXCLUDE TIES),
    min(c) OVER (ORDER BY a ROWS BETWEEN 2 FOLLOWING AND 3 FOLLOWING) FROM t1
SELECT k, n, avg(n) OVER (PARTITION BY k ORDER BY n ROWS 3 PRECEDING) FROM kv WHERE k<'k003'
SELECT sum(a) FILTER (WHERE a%2) OVER (ORDER BY a) FROM t1
SELECT rank() FROM t1
SELECT sum(a) OVER nosuch FROM t1
SELECT sum(a) OVER (ORDER BY a RANGE BETWEEN 'x' PRECEDING AND CURRENT ROW) FROM t1

-- ---------------------------------------------------------------- expressions and functions
SELECT 1+2, 7/2, 7.0/2, 7%3, -7/2, -7%3, 1/0, 1.0/0, 1%0, 2*3.5, 'a'||'b'||1||2.5
SELECT 9223372036854775807+1, -9223372036854775808, 9223372036854775807*2, 0x7fffffffffffffff, 0xff
SELECT 1<<62, 1<<64, -1>>1, ~5, 5&3, 5|8, NOT 0, NOT NULL, - '3.5', +'x'
SELECT 1=1.0, '1'=1, 1<'a', x'00'>'z', NULL=NULL, NULL IS NULL, 1 IS DISTINCT FROM 2, 3 IS NOT 3
SELECT NULL AND 0, NULL AND 1, NULL OR 1, NULL OR 0, NULL+1, NULL||'a', 1 IN (2,NULL), 1 IN ()
SELECT 2 BETWEEN 1 AND 3, 2 NOT BETWEEN 1 AND 3, CASE 2 WHEN 1 THEN 'a' WHEN 2 THEN 'b' END,
    CASE WHEN NULL THEN 1 ELSE 0 END, iif(1,'y','n'), coalesce(NULL,NULL,3), ifnull(NULL,4), nullif(1,1)
SELECT CAST('123abc' AS INTEGER), CAST(' 1.5e3 ' AS REAL), CAST(3.99 AS INT), CAST(-3.99 AS INT),
    CAST(12 AS TEXT), CAST('ab' AS BLOB), CAST('0x10' AS INT), CAST('9e99' AS INT), CAST('' AS NUMERIC)
SELECT 0.1+0.2, 1.0/3, 2.0/3*3, 1e100*1e100, -1e308*10, 1e-320, 100.0, 1.5e300*2.5e-300, 123456789.123456789
SELECT length('héllo'), octet_length('héllo'), upper('abc'), lower('ABC'), substr('hello',2,3), substr('hello',-3), replace('aaa','a','bb')
SELECT trim('  x  '), ltrim('xxa','x'), rtrim('axx','x'), instr('hello','ll'), hex('ab'), unhex('4142'), hex(zeroblob(4))
SELECT abs(-5), abs(-5.5), abs(NULL), sign(-2), sign('x'), round(2.5), round(-2.5), round(3.14159,3), round(1e20,2)
SELECT max(1,5,3), min(1,5,3), max('a',1), min(NULL,1), char(65,66,0x20AC), unicode('€'), typeof(1.0), typeof(x'')
SELECT quote('a''b'), quote(1.5), quote(x'ab'), quote(NULL), concat('a',NULL,1), concat_ws('-','a',NULL,'b')
SELECT printf('%d|%5.2f|%-6s|%x|%o|%,d', 42, 3.14159, 'ab', 255, 8, 1234567), format('%q %Q %w', 'a''b', NULL, 'c"d')
SELECT printf('%!.20f', 1.0/3), printf('%!.17g', 0.1), printf('%.30e', 123.456), printf('%10.4c|', 'z'), printf('%s')
SELECT 1.7976931348623157e308, 4.9e-324, -0.0, 9223372036854775807.0, 18446744073709551615
SELECT like('a%','abc'), glob('a*','abc'), likely(1), unlikely(0), likelihood(1,0.5), sqlite_version(), sqlite_source_id()
SELECT ceil(1.5), floor(-1.5), trunc(-1.5), sqrt(16), pow(2,10), mod(7,3), exp(1), ln(10), log(100), log2(8), log(3,81)
SELECT pi(), sin(1), cos(1), tan(1), asin(0.5), acos(0.5), atan(1), atan2(1,1), radians(180), degrees(pi())
SELECT sinh(1), cosh(1), tanh(1), asinh(1), acosh(2), atanh(0.5)
SELECT date('2024-03-15','+1 month','start of month'), time('12:34:56.789','+90 minutes'),
    datetime('2000-01-01 00:00:00','-1 second'), julianday('2024-01-01 12:00'), unixepoch('2001-09-09 01:46:40')
SELECT strftime('%Y/%m/%d %H:%M:%f %j %w %W %s', '1999-12-31 23:59:59.5'), date(2460000.5), datetime(1700000000,'unixepoch')
SELECT timediff('2024-03-01','2023-01-15'), date('2024-02-28','+1 day'), date('nonsense'), date('2024-01-31','+1 month','floor')
SELECT random(), hex(randomblob(12)), length(CURRENT_TIMESTAMP), typeof(CURRENT_DATE)
SELECT zeroblob(2000000000)
SELECT abs(-9223372036854775808)
SELECT abs(-9223372036854775807-1)
SELECT nosuch(1)
SELECT length(1,2)
SELECT substr()
SELECT 1 +
SELECT * FROM
SELECT 'unterminated
SELEC 1
SELECT 1 FROM t1 WHERE
SELECT x'0G'
SELECT ?, ?2, :a, @b, $c
.bind i:5 t:hello f:2.5 b:00ff10 n
SELECT ?, ?, ?, ?, ?, ?6
.bind i:-9223372036854775808 i:9223372036854775807
SELECT ?+0, ?+1
.bind i:3
.twice
SELECT a, b FROM t1 WHERE a<?
.twice
INSERT INTO log(what) VALUES('twice')
.exec SELECT a, b, c FROM t1 WHERE a<4; SELECT count(*) FROM kv; UPDATE t1 SET e=1 WHERE a=1
.exec SELECT 1; SELECT * FROM nosuch; SELECT 2
SELECT 1; SELECT 2;  SELECT 3 -- a comment
/* only a comment */
;

-- ---------------------------------------------------------------- transactions and savepoints
BEGIN
INSERT INTO log(what) VALUES('in txn')
BEGIN
COMMIT
COMMIT
ROLLBACK
BEGIN IMMEDIATE
DELETE FROM kv
ROLLBACK
SELECT count(*) FROM kv
BEGIN EXCLUSIVE
CREATE TABLE gone(x)
CREATE INDEX gone_x ON gone(x)
INSERT INTO gone VALUES(1),(2)
ROLLBACK
SELECT * FROM gone
SAVEPOINT a
INSERT INTO log(what) VALUES('sp a')
SAVEPOINT b
INSERT INTO log(what) VALUES('sp b')
CREATE TABLE sp_t(x)
ROLLBACK TO b
SELECT what FROM log ORDER BY seq DESC LIMIT 2
SAVEPOINT b
UPDATE kv SET v='sp' WHERE n<100
RELEASE b
ROLLBACK TO a
RELEASE a
RELEASE nosuch
ROLLBACK TO nosuch
BEGIN
SAVEPOINT s1
INSERT INTO t1(a,b) VALUES(500,'x'),(1,'dup')
INSERT OR ROLLBACK INTO t1(a,b) VALUES(501,'y'),(1,'dup')
COMMIT

-- ---------------------------------------------------------------- foreign keys and constraints
PRAGMA foreign_keys
PRAGMA foreign_keys=ON
PRAGMA foreign_keys
CREATE TABLE par(id INTEGER PRIMARY KEY, u UNIQUE)
CREATE TABLE chi(id INTEGER PRIMARY KEY, p INT REFERENCES par ON DELETE CASCADE ON UPDATE CASCADE,
    q REFERENCES par(u) DEFERRABLE INITIALLY DEFERRED, r INT DEFAULT 1 REFERENCES par ON DELETE SET DEFAULT)
CREATE TABLE chi2(p INT REFERENCES par ON DELETE RESTRICT)
INSERT INTO par VALUES(1,'a'),(2,'b'),(3,'c'),(4,'d')
INSERT INTO chi VALUES(10,2,'b',3),(11,3,NULL,4),(12,2,'c',NULL)
INSERT INTO chi VALUES(13,99,NULL,NULL)
INSERT INTO chi VALUES(14,1,'zz',NULL)
BEGIN
INSERT INTO chi VALUES(15,1,'later',NULL)
COMMIT
INSERT INTO par VALUES(5,'later')
COMMIT
UPDATE par SET id=20 WHERE id=2
SELECT * FROM chi
DELETE FROM par WHERE id=20
SELECT * FROM chi
INSERT INTO chi2 VALUES(4)
DELETE FROM par WHERE id=4
PRAGMA foreign_key_list(chi)
PRAGMA foreign_key_check
CREATE TABLE orphan(x INT REFERENCES missing DEFERRABLE INITIALLY DEFERRED)
PRAGMA foreign_keys=OFF
INSERT INTO orphan VALUES(1),(NULL)
PRAGMA foreign_keys=ON
BEGIN
DROP TABLE orphan
COMMIT
PRAGMA foreign_keys=OFF
INSERT INTO chi VALUES(30,77,'q77',88)
PRAGMA foreign_key_check
PRAGMA foreign_key_check(chi)
DELETE FROM chi WHERE id=30
CREATE TABLE ck(a INT CHECK(a>0 AND a<100), b TEXT NOT NULL DEFAULT 'd', c, CONSTRAINT c_pair CHECK(c IS NULL OR c>a), UNIQUE(a,c) ON CONFLICT REPLACE)
INSERT INTO ck VALUES(5,'x',6)
INSERT INTO ck VALUES(500,'x',NULL)
INSERT INTO ck VALUES(5,'x',4)
INSERT INTO ck(a,b) VALUES(1,NULL)
INSERT OR REPLACE INTO ck(a,b) VALUES(1,NULL)
INSERT INTO ck VALUES(5,'replaced',6)
INSERT OR IGNORE INTO ck(a) VALUES(1000),(50)
SELECT rowid, * FROM ck

-- ---------------------------------------------------------------- pragmas
PRAGMA page_size
PRAGMA page_count
PRAGMA freelist_count
PRAGMA encoding
PRAGMA journal_mode
PRAGMA synchronous
PRAGMA synchronous=NORMAL
PRAGMA cache_size
PRAGMA cache_size=50
PRAGMA user_version=42
PRAGMA user_version
PRAGMA application_id=1234
PRAGMA application_id
PRAGMA schema_version
PRAGMA auto_vacuum
PRAGMA index_list(emp)
PRAGMA index_info(emp_dept)
PRAGMA index_xinfo(i1x)
PRAGMA database_list
PRAGMA collation_list
PRAGMA function_list
PRAGMA pragma_list
PRAGMA count_changes
PRAGMA case_sensitive_like=ON
SELECT 'abc' LIKE 'ABC'
PRAGMA case_sensitive_like=OFF
PRAGMA recursive_triggers=ON
CREATE TABLE rec(n)
CREATE TRIGGER rec_t AFTER INSERT ON rec WHEN new.n<60 BEGIN INSERT INTO rec VALUES(new.n+1); END
INSERT INTO rec VALUES(1)
SELECT count(*), sum(n) FROM rec
CREATE TABLE deep(n)
CREATE TRIGGER deep_t AFTER INSERT ON deep BEGIN INSERT INTO deep VALUES(new.n+1); END
INSERT INTO deep VALUES(1)
PRAGMA recursive_triggers=OFF
PRAGMA reverse_unordered_selects=ON
SELECT id FROM dept
PRAGMA reverse_unordered_selects=OFF
PRAGMA defer_foreign_keys
PRAGMA busy_timeout=10
PRAGMA legacy_file_format
PRAGMA mmap_size
PRAGMA temp_store
PRAGMA locking_mode
PRAGMA secure_delete=ON
PRAGMA wal_checkpoint
PRAGMA journal_mode=WAL
PRAGMA journal_mode=TRUNCATE
INSERT INTO log(what) VALUES('truncate journal')
PRAGMA journal_mode=PERSIST
INSERT INTO log(what) VALUES('persist journal')
PRAGMA journal_mode=MEMORY
INSERT INTO log(what) VALUES('memory journal')
PRAGMA journal_mode=DELETE
PRAGMA nosuch_pragma=1
PRAGMA optimize
PRAGMA shrink_memory
PRAGMA hard_heap_limit

-- ---------------------------------------------------------------- several conflicts at once
CREATE TABLE rp(a UNIQUE ON CONFLICT REPLACE, b UNIQUE ON CONFLICT ABORT, c INTEGER, PRIMARY KEY(c) ON CONFLICT REPLACE)
INSERT INTO rp VALUES(1,1,1),(2,2,2),(3,3,3)
INSERT INTO rp VALUES(1,2,9)
INSERT INTO rp VALUES(1,4,2)
CREATE TABLE rq(a UNIQUE ON CONFLICT ABORT, b UNIQUE ON CONFLICT REPLACE)
INSERT INTO rq VALUES(1,1),(2,2)
INSERT INTO rq VALUES(1,2)
INSERT INTO rq VALUES(3,2)
UPDATE rq SET a=1, b=2 WHERE a=3
SELECT rowid, * FROM rp
SELECT rowid, * FROM rq
-- ---------------------------------------------------------------- planner: which index, which order
CREATE TABLE pl(a INT, b INT, c INT, d INT, e TEXT)
CREATE INDEX pl_ad ON pl(a, d)
CREATE INDEX pl_bc ON pl(b, c)
CREATE INDEX pl_c ON pl(c)
CREATE TABLE pm(x INTEGER PRIMARY KEY, y INT, z INT)
CREATE INDEX pm_y ON pm(y)
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<600)
    INSERT INTO pl SELECT i%50, i%7, i%97, i, 'e'||i FROM n
INSERT INTO pm SELECT d, a, c FROM pl WHERE d<80
SELECT e FROM pl WHERE a IN (1,2,3,4,5,6,7,8) AND b=3
SELECT e FROM pl WHERE a=4 AND b IN (1,2,3)
SELECT e FROM pl WHERE a IN (1,2) AND c IN (3,4,5,6,7,8,9,10,11,12,13,14)
SELECT e FROM pl WHERE b=1 AND c>90 ORDER BY a
SELECT e FROM pl WHERE a=1 OR c=2 ORDER BY d
SELECT count(*) FROM pl WHERE b IN (SELECT y FROM pm WHERE z<10) AND c=5
SELECT count(*) FROM pl, pm WHERE pl.a=pm.y AND pm.z=7
SELECT count(*) FROM pm, pl WHERE pl.d=pm.x AND pl.b=2
SELECT pl.a, count(*) FROM pl JOIN pm ON pl.c=pm.z WHERE pm.y IN (1,2,3) GROUP BY pl.a
SELECT e FROM pl WHERE (a,d) IN (VALUES(1,1),(2,2))
SELECT e FROM pl WHERE a BETWEEN 3 AND 4 AND likely(b=1)
SELECT min(d), max(d) FROM pl WHERE a=7
SELECT DISTINCT b FROM pl ORDER BY b DESC
SELECT a FROM pl WHERE e LIKE 'e1%' LIMIT 3
ANALYZE
SELECT e FROM pl WHERE a IN (1,2,3,4,5,6,7,8) AND b=3
SELECT e FROM pl WHERE a=4 AND b IN (1,2,3)
SELECT e FROM pl WHERE a IN (1,2) AND c IN (3,4,5,6,7,8,9,10,11,12,13,14)
SELECT e FROM pl WHERE b=1 AND c>90 ORDER BY a
SELECT e FROM pl WHERE a=1 OR c=2 ORDER BY d
SELECT count(*) FROM pl WHERE b IN (SELECT y FROM pm WHERE z<10) AND c=5
SELECT count(*) FROM pl, pm WHERE pl.a=pm.y AND pm.z=7
SELECT count(*) FROM pm, pl WHERE pl.d=pm.x AND pl.b=2
SELECT pl.a, count(*) FROM pl JOIN pm ON pl.c=pm.z WHERE pm.y IN (1,2,3) GROUP BY pl.a
SELECT e FROM pl WHERE (a,d) IN (VALUES(1,1),(2,2))
SELECT e FROM pl WHERE a BETWEEN 3 AND 4 AND likely(b=1)
SELECT min(d), max(d) FROM pl WHERE a=7
SELECT DISTINCT b FROM pl ORDER BY b DESC
SELECT a FROM pl WHERE e LIKE 'e1%' LIMIT 3

-- ---------------------------------------------------------------- analyze, reindex, drop, vacuum
ANALYZE
SELECT * FROM sqlite_stat1 ORDER BY tbl, idx
SELECT name FROM emp WHERE dept=1 AND salary>10
SELECT * FROM kv WHERE k='k007' AND n=81
ANALYZE emp
ANALYZE nosuch
UPDATE sqlite_stat1 SET stat='100000 2' WHERE idx='emp_boss'
ANALYZE sqlite_schema
SELECT count(*) FROM emp WHERE boss=1 AND dept=1
REINDEX
REINDEX emp_dept
REINDEX nocase
REINDEX nosuch
DROP INDEX i1x
DROP INDEX nosuch
DROP INDEX IF EXISTS nosuch
DROP INDEX sqlite_autoindex_dept_1
DROP TRIGGER bad_name
DROP TRIGGER v_del
DROP VIEW v_bad
DROP VIEW v_rich
DROP VIEW emp
DROP TABLE v_emp
DROP TABLE nosuch
DROP TABLE sqlite_schema
DROP TABLE [odd name]
DROP TABLE dflt
DROP TABLE deep
CREATE TABLE big(id INTEGER PRIMARY KEY, x TEXT, y BLOB)
WITH RECURSIVE n(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM n WHERE i<300)
    INSERT INTO big SELECT i, printf('%.*c', i*7%500, 'b'), randomblob(i*31%3000) FROM n
INSERT INTO big VALUES(1000, printf('%.*c', 100000, 'L'), zeroblob(70000))
CREATE INDEX big_x ON big(x)
SELECT count(*), sum(length(x)), sum(length(y)) FROM big
SELECT id, length(y), hex(substr(y,1,8)) FROM big ORDER BY x DESC, id LIMIT 5
DELETE FROM big WHERE id%2=0
PRAGMA freelist_count
PRAGMA integrity_check
PRAGMA quick_check(3)
VACUUM
PRAGMA freelist_count
PRAGMA page_count
PRAGMA integrity_check
BEGIN
VACUUM
ROLLBACK
PRAGMA page_size=4096
VACUUM
PRAGMA page_size
PRAGMA auto_vacuum=FULL
VACUUM
PRAGMA auto_vacuum
DELETE FROM big WHERE id<100
PRAGMA page_count
PRAGMA auto_vacuum=INCREMENTAL
DELETE FROM big WHERE id<200
PRAGMA incremental_vacuum(5)
PRAGMA page_count
PRAGMA incremental_vacuum
VACUUM INTO 'C:/Temp/Copy.db'
VACUUM INTO 'C:/Temp/Copy.db'
VACUUM nosuch

-- ---------------------------------------------------------------- attach, reopen, two connections
ATTACH 'C:/Temp/Two.db' AS two
CREATE TABLE two.t(a, b)
CREATE INDEX two.t_a ON t(a)
INSERT INTO two.t SELECT id, name FROM emp
BEGIN
INSERT INTO two.t VALUES(1000,'both')
INSERT INTO log(what) VALUES('both')
COMMIT
SELECT * FROM two.t ORDER BY a DESC LIMIT 3
SELECT count(*) FROM two.t JOIN emp ON emp.id=two.t.a
ATTACH 'C:/Temp/Two.db' AS two
CREATE VIEW two.badview AS SELECT * FROM main.emp
DETACH nosuch
DETACH two
ATTACH ':memory:' AS mem
CREATE TABLE mem.m(x)
INSERT INTO mem.m VALUES(1),(2),(3)
SELECT sum(x) FROM m
DETACH mem
SELECT json('{}')
.reopen
SELECT type, name, tbl_name, rootpage, sql FROM sqlite_schema ORDER BY rowid
PRAGMA integrity_check
SELECT count(*), sum(length(x)) FROM big
SELECT * FROM tmp1
.conn 1
SELECT count(*) FROM emp
BEGIN
INSERT INTO log(what) VALUES('conn 1')
.conn 0
SELECT count(*) FROM log
INSERT INTO log(what) VALUES('conn 0 is refused')
BEGIN IMMEDIATE
.conn 1
COMMIT
.conn 0
INSERT INTO log(what) VALUES('conn 0')
CREATE TABLE added_by_0(x)
.conn 1
SELECT * FROM added_by_0
.conn 0
.late SELECT * FROM emp ORDER BY id LIMIT 2
CREATE TABLE makes_it_stale(x)
.late SELECT * FROM makes_it_stale
DROP TABLE makes_it_stale
SELECT last_insert_rowid(), changes()
PRAGMA integrity_check

-- ---------------------------------------------------------------- sums past 64 bits
-- added in step 14: the mistake "sumover" went unnoticed by the original's statements
.conn 0
CREATE TABLE ov(x)
INSERT INTO ov VALUES(9223372036854775807),(1),(-1),(5),(-9223372036854775807)
SELECT sum(x) FROM ov
SELECT total(x), avg(x) FROM ov
SELECT sum(x) FROM ov WHERE rowid<3
SELECT sum(x) OVER (ORDER BY rowid ROWS 1 PRECEDING) FROM ov
SELECT sum(x) OVER (ORDER BY rowid ROWS BETWEEN CURRENT ROW AND 2 FOLLOWING) FROM ov
DROP TABLE ov
PRAGMA integrity_check

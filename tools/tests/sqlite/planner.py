#!/usr/bin/env python3
"""Step 15, "EXPLAIN and planner": statements that push the query planner down as many of its
paths as possible, run through first.py's comparison. Every statement's EXPLAIN and EXPLAIN QUERY
PLAN listings, rows, errors, file writes and the final database files must be equal to the
original's.

    planner.py [--seed N] [--worlds N] [--per N] [--no-asserts] [--cmp] [--mutate NAME] [--dry]

Each "world" is a new database with its own indexes (plain, DESC, UNIQUE, partial, on
expressions, with a collation), data with many and with few equal values, and three kinds of
statistics in turn: none, ANALYZE's, and made-up rows of sqlite_stat1 (which steer the planner
into plans that real data of this size never would). sqlite_stat4 is not in this build.

--dry runs the original only and shows which paths the statements take. --mutate puts one
deliberate mistake into the planner of a copy of the translation; the test must then FAIL.
"""
import argparse, collections, os, random, shutil, sys, types

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import first                                                       # noqa: E402
import take_tests                                                  # noqa: E402

MUTATIONS = {
    # 'cost' and 'autoindex', 'likebound', 'sortcost' are in first.py
    # skip-scan wants one LogEst step more rows for a value (asserts build: a tuning table)
    'skipscan': ('where.HC', 'aiRowLogEst[saved_nEq + 1] >= sqlite3Tuning[8] &&',
                 'aiRowLogEst[saved_nEq + 1] >= sqlite3Tuning[8] + 1 &&'),
    # a partial index is taken for usable on the left side of a RIGHT JOIN
    'partial': ('where.HC', 'if (jointype & JT_LTORJ) {\n    return 0;', 'if (jointype & JT_LTORJ) {\n    return 1;'),
    # one arm of a multi-index OR costs a little less
    'multior': ('where.HC', 'pNew->rRun = sSum.a[i].rRun + sqlite3Tuning[15];',
                'pNew->rRun = sSum.a[i].rRun + sqlite3Tuning[15] - 1;'),
    # 'unordered' in sqlite_stat1 is not heeded
    'unordered': ('analyze.HC', 'pIndex->bUnordered = 1;', 'pIndex->bUnordered = 0;'),
    # the handicap of a sorted plan is 2 instead of 3
    'sortextra': ('where.HC', 'sqlite3LogEstAdd(rUnsort,aSortCost[isOrdered]) + sqlite3Tuning[20])',
                  'sqlite3LogEstAdd(rUnsort,aSortCost[isOrdered]) + sqlite3Tuning[20] - 1)'),
    # a full scan of a table costs a little less
    'scancost': ('where.HC', 'pNew->rRun = rSize + sqlite3Tuning[10];',
                 'pNew->rRun = rSize + sqlite3Tuning[10] - 1;'),
}


class World:
    """One database and the statements asked of it."""

    def __init__(self, r):
        self.r = r

    # ------------------------------------------------------------ schema and data
    COLS = {'t1': ('a', 'b', 'c', 'd', 'e', 'f'), 't2': ('x', 'y', 'z', 'w'),
            't3': ('p', 'q', 'r', 's'), 't4': ('m', 'n')}
    NUM = {'t1': ('a', 'b', 'c', 'd'), 't2': ('x', 'y', 'z'), 't3': ('p', 'q', 'r'), 't4': ('m', 'n')}
    TXT = {'t1': ('e', 'f'), 't2': ('w',), 't3': ('s',), 't4': ()}
    EXPRS = {'t1': ('b+c', 'lower(f)', 'abs(c-d)', 'substr(e,1,2)', 'b%10', 'coalesce(d,c)'),
             't2': ('x+y', 'length(w)', 'z*2'), 't3': ('q-r', 'upper(s)', 'p|q'), 't4': ('m+n',)}
    PARTIAL = {'t1': ('b IS NOT NULL', 'c>5', "f='abc'", 'd IS NULL', 'b=3', 'c>0 AND d<10'),
               't2': ('z IS NOT NULL', 'y>2', "w>'b'"), 't3': ('r>0', 'p IS NOT NULL', 'q=1'),
               't4': ('n>1',)}

    def word(self):
        r = self.r
        return r.choice(('abc', 'abd', 'ab', 'ABC', 'b', 'Bcd', 'xyz', 'x%z', 'x_z', '', '12', '1a',
                         'a' * r.randrange(1, 4) + r.choice('abc')))

    def lit(self, numeric=None):
        r = self.r
        if numeric is None:
            numeric = r.random() < 0.7
        if numeric:
            return r.choice((str(r.randrange(10)), str(r.randrange(100)), str(r.randrange(10)),
                             '-1', '0', 'NULL' if r.random() < 0.3 else '3', '2.5'))
        return "'%s'" % self.word()

    def schema(self):
        r = self.r
        out = ['CREATE TABLE t1(a INTEGER PRIMARY KEY, b INT, c INT NOT NULL, d INT, '
               'e TEXT COLLATE NOCASE, f TEXT)',
               'CREATE TABLE t2(x INT, y INT, z INT, w TEXT, PRIMARY KEY(x,y)) WITHOUT ROWID',
               'CREATE TABLE t3(p INT, q INT, r INT, s TEXT%s)' % r.choice(('', ', UNIQUE(p,q,r)')),
               'CREATE TABLE t4(m INTEGER PRIMARY KEY, n INT)']
        self.indexes, self.lead, self.used = [], {}, {}
        n = 0
        for t in ('t1', 't2', 't3', 't4'):
            for _ in range(r.choice((1, 2, 3, 4, 5)) if t != 't4' else r.randrange(2)):
                cols = []
                for c in r.sample(self.COLS[t], r.randrange(1, min(4, len(self.COLS[t])) + 1)):
                    if c in ('e', 'f') and r.random() < 0.25:
                        c += r.choice((' COLLATE NOCASE', ' COLLATE BINARY', ' COLLATE RTRIM'))
                    cols.append(c + r.choice(('', '', '', ' DESC')))
                unique, where, kind = '', '', 'i'
                if r.random() < 0.18:
                    cols.insert(r.randrange(len(cols) + 1), r.choice(self.EXPRS[t]))
                    kind = 'ex'
                if r.random() < 0.18:
                    where, kind = ' WHERE ' + r.choice(self.PARTIAL[t]), 'pt'
                if r.random() < 0.05:
                    unique = 'UNIQUE '
                name = '%s%s_%d' % (kind, t, n)
                n += 1
                out.append('CREATE %sINDEX %s ON %s(%s)%s' % (unique, name, t, ', '.join(cols), where))
                self.indexes.append((name, t))
                first_col = cols[0].split()[0]
                if first_col in self.COLS[t]:
                    self.lead.setdefault(t, []).append(first_col)
                for x in cols:
                    x = x[:-5] if x.endswith(' DESC') else x
                    if x in self.EXPRS[t]:
                        self.used.setdefault(t, []).append(x)
        out.append('CREATE VIEW v1 AS SELECT b, count(*) AS k, max(c) AS mc FROM t1 GROUP BY b')
        out.append('CREATE VIEW v2 AS SELECT a, b, c, e FROM t1 WHERE c>2')
        out.append('CREATE VIEW v3 AS SELECT x AS u, y AS v FROM t2 UNION ALL SELECT p, q FROM t3')
        return out

    def data(self):
        r = self.r
        dup = r.choice((2, 4, 12, 40))
        out = []
        num = lambda k: 'NULL' if r.random() < 0.08 else str(r.randrange(k))
        rows = ','.join('(%d,%s,%d,%s,\'%s\',\'%s\')' % (i, num(dup), r.randrange(20), num(50),
                                                    self.word(), self.word()) for i in range(1, 91))
        out.append('INSERT OR IGNORE INTO t1 VALUES' + rows)
        out.append('INSERT OR IGNORE INTO t2 VALUES' + ','.join(
            "(%d,%d,%s,'%s')" % (r.randrange(dup), r.randrange(30), num(20), self.word())
            for _ in range(60)))
        out.append('INSERT OR IGNORE INTO t3 VALUES' + ','.join(
            "(%s,%s,%s,'%s')" % (num(dup), num(15), num(40), self.word()) for _ in range(50)))
        out.append('INSERT OR IGNORE INTO t4 VALUES' + ','.join(
            '(%d,%d)' % (i, r.randrange(6)) for i in range(1, 9)))
        return out

    def fake_stats(self):
        r = self.r
        out = ['ANALYZE', 'DELETE FROM sqlite_stat1']
        rows = []
        for t in ('t1', 't2', 't3', 't4'):
            total = r.choice((10, 200, 5000, 100000, 1000000, 25000000))
            if r.random() < 0.6:
                rows.append("('%s',NULL,'%d')" % (t, total))
            names = [i for i, on in self.indexes if on == t]
            if t == 't2':
                names.append('t2')
            if t == 't3':
                names.append('sqlite_autoindex_t3_1')
            for name in names:
                if r.random() < 0.15:
                    continue
                stat, left = [total], total
                for _ in range(6):
                    left = max(1, left // r.choice((1, 2, 3, 10, 100, 1000, 10000)))
                    stat.append(left)
                text = ' '.join(map(str, stat))
                if r.random() < 0.15:
                    text += ' unordered'
                if r.random() < 0.1:
                    text += ' noskipscan'
                if r.random() < 0.2:
                    text += ' sz=%d' % r.choice((1, 20, 200, 2000))
                rows.append("('%s','%s','%s')" % (t, name, text))
        if rows:
            out.append('INSERT INTO sqlite_stat1 VALUES' + ','.join(rows))
        out.append('ANALYZE sqlite_schema')
        out.append('SELECT * FROM sqlite_stat1 ORDER BY 1,2,3')
        return out

    # ------------------------------------------------------------ conditions
    def term(self, t, q=''):
        """One condition on table t, whose columns are written q+name."""
        r = self.r
        num, txt = self.NUM[t], self.TXT[t]
        c = q + r.choice(num)
        k = r.randrange(22)
        op = r.choice(('=', '=', '=', '<', '>', '<=', '>=', 'IS', '<>', '!='))
        if k in (0, 1, 2, 3):
            return '%s %s %s' % (c, op, self.lit(True))
        if k == 4:
            return '%s BETWEEN %d AND %d' % (c, r.randrange(10), r.randrange(5, 40))
        if k == 5:
            return '%s IN (%s)' % (c, ','.join(self.lit(True) for _ in range(r.choice((1, 2, 3, 8, 30)))))
        if k == 6:
            return '%s %sIN (SELECT %s FROM %s%s)' % (
                c, r.choice(('', '', 'NOT ')), r.choice(('n', 'm')), 't4',
                r.choice(('', ' WHERE n>2', ' ORDER BY n LIMIT 3')))
        if k == 7:
            return '%s %s' % (c, r.choice(('IS NULL', 'IS NOT NULL', 'NOTNULL')))
        if k == 8:
            return '+%s=%s' % (c, self.lit(True))
        if k == 9:
            if r.random() < 0.6:
                return '%s(%s=%s)' % (r.choice(('likely', 'unlikely')), c, self.lit(True))
            return 'likelihood(%s>%s, %s)' % (c, self.lit(True), r.choice(('0.001', '0.5', '0.99')))
        if k == 10:
            e = r.choice(self.used.get(t) or self.EXPRS[t])
            if q:
                e = self.qualify(e, t, q)
            return '%s %s %s' % (e, r.choice(('=', '<', '>', 'IN (1,2,3) OR 0=')),
                                 self.lit(not e.startswith(('lower', 'upper', 'substr'))))
        if k == 11:
            p = r.choice(self.PARTIAL[t])
            return ' AND '.join(self.qualify(x, t, q) for x in p.split(' AND '))
        if k in (12, 13) and txt:
            col = q + r.choice(txt)
            pat = r.choice(('ab%', 'a%', 'abc', 'ab_', '%b', 'x\\%z', 'A%', 'Bc%', '1%', ''))
            how = r.choice(('LIKE', 'LIKE', 'GLOB', 'NOT LIKE'))
            if how == 'GLOB':
                pat = pat.replace('%', '*').replace('_', '?') + r.choice(('', '[a-c]', ''))
            esc = " ESCAPE '\\'" if '\\' in pat and how != 'GLOB' else ''
            return "%s %s '%s'%s" % (col, how, pat, esc)
        if k == 14 and txt:
            col = q + r.choice(txt)
            return "%s %s '%s'%s" % (col, r.choice(('=', '<', '>=', 'IS')), self.word(),
                                     r.choice(('', '', ' COLLATE NOCASE', ' COLLATE BINARY')))
        if k == 15 and len(num) > 1:
            a, b = r.sample(num, 2)
            return '(%s%s, %s%s) %s (%s, %s)' % (q, a, q, b, r.choice(('=', '<', '>', '<=', '>=', 'IS')),
                                                self.lit(True), self.lit(True))
        if k == 16 and len(num) > 1:
            a, b = r.sample(num, 2)
            return '(%s%s, %s%s) IN (%s)' % (q, a, q, b, r.choice((
                'VALUES(1,2),(3,4),(5,6)', 'SELECT m, n FROM t4', 'SELECT x, y FROM t2 WHERE x<3')))
        if k == 17:
            a, b = c, q + r.choice(num)
            return '%s %s %s' % (a, r.choice(('=', '<', '>')), b)
        if k == 18:
            return '(%s OR %s)' % (self.term(t, q), self.term(t, q))
        if k == 19:
            x = '%s=%s' % (c, self.lit(True))
            return '(%s)' % r.choice(('%s OR %s=%s' % (x, c, self.lit(True)),
                                      '%s OR %s>%s' % (x, c, self.lit(True)),
                                      '%s OR %s IS NULL' % (x, c)))
        if k == 20:
            return 'NOT (%s)' % self.term(t, q)
        if k == 21:
            return r.choice(('EXISTS (SELECT 1 FROM t4 WHERE t4.m=%s)' % c,
                             'NOT EXISTS (SELECT 1 FROM t3 WHERE t3.q=%s AND t3.r>5)' % c,
                             '%s=(SELECT min(n) FROM t4 WHERE m>%s)' % (c, c),
                             '%s<(SELECT avg(z) FROM t2)' % c))
        return '%s=%s' % (c, self.lit(True))

    def qualify(self, e, t, q):
        import re
        return re.sub(r"(?<![\w'])(%s)(?![\w'(])" % '|'.join(self.COLS[t]), lambda m: q + m[1], e) \
            if q else e

    def led(self, t, q=''):
        """An equality or IN on a column that leads an index, if the table has one."""
        r = self.r
        if t not in self.lead or r.random() < 0.3:
            if t in self.used and r.random() < 0.6:
                e = r.choice(self.used[t])
                return '%s=%s' % (self.qualify(e, t, q), self.lit(not e.startswith(('lower', 'upper', 'substr'))))
            return self.term(t, q)
        c = r.choice(self.lead[t])
        lit = lambda: self.lit(c in self.NUM[t])
        return r.choice(('%s=%s' % (q + c, lit()), '%s=%s' % (q + c, lit()), '%s>%s' % (q + c, lit()),
                         '%s IN (%s,%s)' % (q + c, lit(), lit()), '%s IS NULL' % (q + c)))

    def terms(self, t, q='', low=1, high=4):
        return ' AND '.join(self.term(t, q) for _ in range(self.r.randrange(low, high)))

    def order(self, names, n=None):
        r = self.r
        picked = r.sample(names, min(len(names), n or r.choice((1, 1, 2, 2, 3))))
        same = r.choice(('', ' DESC', None))
        return ', '.join(x + (r.choice(('', ' DESC', ' NULLS LAST', ' DESC NULLS FIRST', ' ASC'))
                              if same is None else same) for x in picked)

    def table(self):
        return self.r.choice(('t1', 't1', 't1', 't2', 't3'))

    def hint(self, t):
        r = self.r
        mine = [i for i, on in self.indexes if on == t]
        if r.random() < 0.06 and mine:
            return ' INDEXED BY ' + r.choice(mine)
        return ' NOT INDEXED' if r.random() < 0.03 else ''

    def columns(self, t, q=''):
        r = self.r
        k = r.randrange(4)
        if k == 0:
            return '*' if not q else q + '*'
        return ', '.join(q + c for c in r.sample(self.COLS[t], r.randrange(1, len(self.COLS[t]) + 1)))

    # ------------------------------------------------------------ statements
    def q_single(self):
        t = self.table()
        return 'SELECT %s FROM %s%s WHERE %s%s' % (
            self.columns(t), t, self.hint(t), self.terms(t),
            ' ORDER BY ' + self.order(self.COLS[t]) if self.r.random() < 0.45 else '')

    def q_or(self):
        t = self.table()
        parts = ['(%s)' % (self.led(t) if self.r.random() < 0.65 else self.terms(t, '', 1, 3))
                 for _ in range(self.r.randrange(2, 5))]
        extra = self.r.choice(('', '', ' AND ' + self.term(t)))
        where = ' OR '.join(parts)
        return 'SELECT %s FROM %s WHERE (%s)%s%s' % (
            self.r.choice((self.columns(t), 'count(*)', 'DISTINCT ' + self.r.choice(self.COLS[t]))),
            t, where, extra, self.r.choice(('', '', ' ORDER BY ' + self.order(self.COLS[t]))))

    def q_order(self):
        r = self.r
        t = self.table()
        cols = self.COLS[t]
        where = ' WHERE ' + self.terms(t, '', 1, 3) if r.random() < 0.5 else ''
        k = r.randrange(5)
        if k == 0:
            g = r.sample(cols, r.randrange(1, 3))
            return 'SELECT %s, count(*), sum(%s), group_concat(%s) FROM %s%s GROUP BY %s%s%s' % (
                ', '.join(g), r.choice(cols), r.choice(cols), t, where, ', '.join(g),
                r.choice(('', ' HAVING count(*)>1', ' HAVING %s>2' % g[0])),
                r.choice(('', ' ORDER BY ' + self.order(g), ' ORDER BY count(*) DESC, 1')))
        if k == 1:
            d = r.sample(cols, r.randrange(1, 3))
            return 'SELECT DISTINCT %s FROM %s%s%s' % (
                ', '.join(d), t, where, r.choice(('', ' ORDER BY ' + self.order(d))))
        if k == 2:
            return 'SELECT %s FROM %s%s ORDER BY %s LIMIT %d%s' % (
                self.columns(t), t, where, self.order(cols), r.choice((1, 3, 10, 1000)),
                r.choice(('', ' OFFSET 2')))
        if k == 3:
            f = r.choice(('min', 'max'))
            c = r.choice(cols)
            return r.choice(('SELECT %s(%s) FROM %s%s' % (f, c, t, where),
                             'SELECT %s(%s), %s FROM %s%s' % (f, c, r.choice(cols), t, where),
                             'SELECT count(*) FROM %s%s' % (t, where),
                             'SELECT count(DISTINCT %s), sum(DISTINCT %s) FROM %s%s'
                             % (c, r.choice(cols), t, where),
                             'SELECT %s, count(DISTINCT %s) FROM %s%s GROUP BY 1'
                             % (c, r.choice(cols), t, where)))
        return 'SELECT %s FROM %s%s ORDER BY %s' % (
            self.columns(t), t, where, self.order(cols + self.EXPRS[t], 2))

    def join_term(self, a, ta, b, tb):
        r = self.r
        x, y = r.choice(self.NUM[ta]), r.choice(self.NUM[tb])
        k = r.randrange(12)
        if k == 0:
            return '(%s.%s=%s.%s OR %s.%s=%s.%s)' % (a, x, b, y, a, r.choice(self.NUM[ta]), b,
                                                    r.choice(self.NUM[tb]))
        if k == 1:
            return '%s.%s IS %s.%s' % (a, x, b, y)
        if k == 2:
            return '%s.%s=%s.%s+1' % (a, x, b, y)
        if k == 3 and self.TXT[ta] and self.TXT[tb]:
            return '%s.%s=%s.%s AND %s.%s>=%s.%s' % (a, r.choice(self.TXT[ta]), b,
                                                    r.choice(self.TXT[tb]), a, x, b, y)
        if k == 4:
            return '%s.%s=%s.%s AND %s.%s<%s.%s' % (a, x, b, y, a, r.choice(self.NUM[ta]), b,
                                                   r.choice(self.NUM[tb]))
        return '%s.%s=%s.%s' % (a, x, b, y)

    def q_join(self):
        r = self.r
        n = r.choice((2, 2, 2, 3, 3, 4, 5))
        names, tables = [], []
        for i in range(n):
            names.append('j%d' % i)
            tables.append(r.choice(('t1', 't2', 't3', 't4', 't4')))
        src = '%s j0' % tables[0]
        where = []
        style = r.choice(('on', 'on', 'where', 'mixed'))
        for i in range(1, n):
            prev = r.randrange(i)
            cond = self.join_term(names[i], tables[i], names[prev], tables[prev])
            kind = r.choice(('JOIN', 'JOIN', 'JOIN', 'LEFT JOIN', 'LEFT JOIN', 'CROSS JOIN',
                             'RIGHT JOIN', 'FULL JOIN') if style != 'where' else (',', 'CROSS JOIN', 'JOIN'))
            if style == 'where' or (style == 'mixed' and kind == 'JOIN' and r.random() < 0.5):
                src += '%s %s %s' % ('' if kind == ',' else ' ', kind, '%s %s' % (tables[i], names[i]))
                where.append(cond)
            else:
                if r.random() < 0.3:
                    cond += ' AND ' + self.term(tables[i], names[i] + '.')
                src += ' %s %s %s ON %s' % (kind, tables[i], names[i], cond)
        for i in range(r.choice((0, 1, 1, 2))):
            k = r.randrange(n)
            where.append(self.term(tables[k], names[k] + '.'))
        cols = ', '.join('%s.%s' % (names[k], r.choice(self.COLS[tables[k]]))
                         for k in (r.randrange(n) for _ in range(r.randrange(1, 4))))
        order = ''
        if r.random() < 0.4:
            order = ' ORDER BY ' + self.order(['%s.%s' % (names[k], c) for k in range(n)
                                               for c in self.COLS[tables[k]]])
        if r.random() < 0.15:
            order += ' LIMIT %d' % r.randrange(1, 20)
        head = r.choice(('', '', 'DISTINCT '))
        return 'SELECT %s%s FROM %s%s%s' % (head, cols, src,
                                           ' WHERE ' + ' AND '.join(where) if where else '', order)

    def q_sub(self):
        r = self.r
        t = self.table()
        num = self.NUM[t]
        a, b = r.choice(num), r.choice(num)
        inner = r.choice((
            'SELECT %s AS g, count(*) AS k FROM %s GROUP BY %s' % (a, t, a),
            'SELECT %s AS g, %s AS k FROM %s ORDER BY %s LIMIT 7' % (a, b, t, a),
            'SELECT %s AS g, %s AS k FROM %s WHERE %s' % (a, b, t, self.terms(t, '', 1, 3)),
            'SELECT DISTINCT %s AS g, %s AS k FROM %s' % (a, b, t),
            'SELECT %s AS g, %s AS k FROM %s UNION ALL SELECT m, n FROM t4' % (a, b, t),
            'SELECT %s AS g, %s AS k FROM %s UNION SELECT m, n FROM t4' % (a, b, t),
            'SELECT %s AS g, row_number() OVER (PARTITION BY %s ORDER BY %s) AS k FROM %s'
            % (a, a, b, t),
            'SELECT b AS g, k FROM v1', 'SELECT a AS g, c AS k FROM v2', 'SELECT u AS g, v AS k FROM v3',
            'SELECT %s AS g, sum(%s) OVER (ORDER BY %s) AS k FROM %s' % (a, b, a, t)))
        cond = r.choice(('', ' WHERE s.g=%s' % self.lit(True), ' WHERE s.g>3 AND s.k<9',
                         ' WHERE s.k IN (1,2)', ' WHERE s.g=%s OR s.k=%s' % (self.lit(True), self.lit(True))))
        k = r.randrange(9)
        if k == 0:
            return 'SELECT * FROM (%s) AS s%s' % (inner, cond)
        if k == 1:
            return 'SELECT * FROM t4, (%s) AS s WHERE s.g=t4.m' % inner
        if k == 2:
            return 'SELECT * FROM (%s) AS s LEFT JOIN t4 ON t4.n=s.g%s' % (inner, cond)
        if k == 3:
            return 'SELECT t4.m, s.k FROM t4 LEFT JOIN (%s) AS s ON s.g=t4.n' % inner
        if k == 4:
            m = r.choice(('', 'MATERIALIZED ', 'NOT MATERIALIZED '))
            return r.choice((
                'WITH s AS %s(%s) SELECT * FROM s%s' % (m, inner, cond),
                'WITH s AS %s(%s) SELECT count(*) FROM s a, s b WHERE a.g=b.k' % (m, inner),
                'WITH s AS %s(%s) SELECT * FROM t4 WHERE m IN (SELECT g FROM s) '
                'AND n IN (SELECT k FROM s)' % (m, inner)))
        if k == 5:
            return ('WITH RECURSIVE g(gx,gd) AS (SELECT %s, 0 FROM t4 WHERE m<4 UNION%s SELECT %s, gd+1 '
                    'FROM g JOIN %s ON %s=g.gx WHERE gd<2%s) SELECT * FROM g%s' % (
                        'n', r.choice(('', ' ALL')), b, t, a,
                        r.choice(('', ' ORDER BY 1', ' ORDER BY 2 DESC, 1 LIMIT 30', ' LIMIT 40')),
                        r.choice(('', ' ORDER BY 1,2', ' WHERE gx>2'))))
        if k == 6:
            return 'SELECT %s, (SELECT %s FROM (%s) AS s WHERE s.g=o.%s %s) FROM %s AS o' % (
                a, r.choice(('max(k)', 'k', 'count(*)')), inner, b,
                r.choice(('', 'ORDER BY k', 'LIMIT 1')), t)
        if k == 7:
            return 'SELECT * FROM (%s) AS s, (%s) AS u WHERE s.g=u.g%s' % (
                inner, r.choice(('SELECT b AS g, k FROM v1', 'SELECT n AS g, m AS k FROM t4')),
                r.choice(('', ' AND s.k>1', ' ORDER BY 1,2,3,4')))
        return 'SELECT %s FROM (SELECT * FROM (%s) AS i WHERE k>1) AS s%s' % (
            r.choice(('count(*)', 'max(g)', 'g, k')), inner, cond)

    def q_window(self):
        r = self.r
        t = self.table()
        cols = self.COLS[t]
        f = lambda: r.choice(('row_number()', 'rank()', 'dense_rank()', 'count(*)', 'ntile(3)',
                              'sum(%s)' % r.choice(self.NUM[t]), 'lead(%s,2,0)' % r.choice(cols),
                              'min(%s)' % r.choice(cols), 'max(%s)' % r.choice(cols),
                              'last_value(%s)' % r.choice(cols), 'nth_value(%s,2)' % r.choice(cols),
                              'percent_rank()', 'group_concat(%s)' % r.choice(cols)))

        def over():
            part = r.sample(cols, r.choice((0, 1, 1, 2)))
            by = r.sample(cols, r.choice((0, 1, 1, 2)))
            s = ''
            if part:
                s = 'PARTITION BY ' + ', '.join(part)
            if by:
                s += ' ORDER BY ' + self.order(by, len(by))
                s += r.choice(('', '', ' ROWS BETWEEN 1 PRECEDING AND 1 FOLLOWING',
                               ' RANGE BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING',
                               ' ROWS UNBOUNDED PRECEDING EXCLUDE TIES',
                               ' GROUPS BETWEEN 1 PRECEDING AND CURRENT ROW'))
            return s
        where = ' WHERE ' + self.terms(t, '', 1, 3) if r.random() < 0.4 else ''
        if r.random() < 0.3:
            return 'SELECT %s, %s OVER w, %s OVER w FROM %s%s WINDOW w AS (%s)' % (
                r.choice(cols), f(), f(), t, where, over())
        if r.random() < 0.25:
            return 'SELECT * FROM (SELECT %s AS g, %s OVER (%s) AS k FROM %s) WHERE g=%s' % (
                r.choice(cols), f(), over(), t, self.lit(True))
        return 'SELECT %s, %s FROM %s%s%s' % (
            r.choice(cols), ', '.join('%s OVER (%s)' % (f(), over()) for _ in range(r.randrange(1, 4))),
            t, where, r.choice(('', '', ' ORDER BY ' + self.order(cols), ' ORDER BY 1 LIMIT 5')))

    def q_compound(self):
        r = self.r
        t, u = self.table(), self.table()
        k = r.choice((1, 2, 2, 3))
        side = lambda x: 'SELECT %s FROM %s%s' % (
            ', '.join(r.choice(self.COLS[x]) for _ in range(k)), x,
            ' WHERE ' + self.terms(x, '', 1, 3) if r.random() < 0.6 else '')
        ops = ('UNION', 'UNION ALL', 'INTERSECT', 'EXCEPT')
        s = side(t) + ' %s %s' % (r.choice(ops), side(u))
        if r.random() < 0.3:
            s += ' %s %s' % (r.choice(ops), side(t))
        if r.random() < 0.7:
            s += ' ORDER BY ' + ', '.join(str(i + 1) + r.choice(('', ' DESC')) for i in range(r.randrange(1, k + 1)))
            if r.random() < 0.4:
                s += ' LIMIT %d OFFSET %d' % (r.randrange(1, 10), r.randrange(4))
        return s

    def q_change(self):
        """UPDATE and DELETE (one pass or two), inside a transaction that is rolled back."""
        r = self.r
        t = r.choice(('t1', 't2', 't3'))
        where = self.r.choice((self.terms(t, '', 1, 3),
                               '%s OR %s' % (self.term(t), self.term(t))))
        k = r.randrange(5)
        col = r.choice([c for c in self.COLS[t] if c not in ('a', 'x', 'y')])
        if k == 0:
            s = 'DELETE FROM %s WHERE %s' % (t, where)
        elif k == 1:
            s = 'UPDATE OR %s %s SET %s=%s WHERE %s' % (
                r.choice(('IGNORE', 'REPLACE', 'ABORT')), t, col,
                r.choice((self.lit(True), '%s+1' % col)), where)
        elif k == 2:
            s = 'UPDATE OR IGNORE %s SET %s=o.n FROM t4 AS o WHERE o.m=%s.%s AND %s' % (
                t, col, t, r.choice(self.NUM[t]), self.term(t, t + '.'))
        elif k == 3:
            s = 'INSERT OR IGNORE INTO %s SELECT * FROM %s WHERE %s' % (t, t, where)
        else:
            s = 'DELETE FROM %s WHERE %s RETURNING *' % (t, where)
        return ['BEGIN', s, 'SELECT count(*), total(%s), max(%s) FROM %s' % (col, col, t), 'ROLLBACK']

    KINDS = (('q_single', 26), ('q_or', 14), ('q_order', 16), ('q_join', 20), ('q_sub', 16),
             ('q_window', 7), ('q_compound', 7), ('q_change', 5))

    def queries(self, n):
        out = []
        names = [k for k, _ in self.KINDS]
        weights = [w for _, w in self.KINDS]
        for _ in range(n):
            x = getattr(self, self.r.choices(names, weights)[0])()
            out += x if isinstance(x, list) else [x]
        return out

    def statements(self, per):
        r = self.r
        out = self.schema() + self.data()
        out += ['PRAGMA automatic_index=%d' % (r.random() > 0.1),
                'PRAGMA case_sensitive_like=%d' % (r.random() < 0.3),
                'PRAGMA reverse_unordered_selects=%d' % (r.random() < 0.15)]
        for phase in ('none', 'analyze', 'made up', 'made up'):
            if phase == 'analyze':
                out.append(r.choice(('ANALYZE', 'ANALYZE', 'ANALYZE t1', 'PRAGMA optimize=0x10002')))
                out.append('SELECT * FROM sqlite_stat1 ORDER BY 1,2,3')
            elif phase == 'made up':
                out += self.fake_stats()
            out += self.queries(per // 4)
        out.append('PRAGMA integrity_check')
        return out


def build(seed, worlds, per):
    """The command lines of all worlds, one after the other."""
    lines = []
    for i in range(worlds):
        items = World(random.Random(seed * 1000 + i)).statements(per)
        if lines:
            lines.append('N')
        lines += first.ops_of(items)
    return lines


def show(count):
    for k, n in sorted(count.items()):
        print('  %7d  %s' % (n, k))


def main():
    first.MUTATIONS.update(MUTATIONS)
    first.WORK = os.path.join(first.S.TOP, 'build', 'sq', 's15', 'run')
    p = argparse.ArgumentParser()
    p.add_argument('--ref', default='~/sqlite-work/sqlite-ref')
    p.add_argument('--yardstick', default='~/sqlite-work/yardstick')
    p.add_argument('--seed', type=int, default=15)
    p.add_argument('--worlds', type=int, default=10)
    p.add_argument('--per', type=int, default=200, help='statements asked of one world')
    p.add_argument('--seconds', type=int, default=600)
    p.add_argument('--no-asserts', action='store_true')
    p.add_argument('--cmp', action='store_true')
    p.add_argument('--mutate', choices=sorted(first.MUTATIONS))
    p.add_argument('--dry', action='store_true')
    a = p.parse_args()
    lines = build(a.seed, a.worlds, a.per)
    if a.dry:
        lib = take_tests.yard(a)
        folder = os.path.join(first.S.TOP, 'build', 'sq', 's15', 'dry')
        os.makedirs(folder, exist_ok=True)
        own = os.path.join(folder, 'liboriginal.so')
        shutil.copy(lib, own)
        o = first.Original(own, {}, a.seed)
        o.run_all(lines)
        print('%d commands, %d lines' % (len(lines), len(o.out)))
        show(take_tests.listings(o.out))
        errors = collections.Counter()
        for x in o.out:
            w = x.split()
            if w[0] == 'P' and w[1] != '0' and w[4] not in ('-', 'null'):
                errors[bytes.fromhex(w[4]).decode() if w[4][0] != '#' else w[4]] += 1
        print('statements that do not prepare:')
        for k, n in errors.most_common(15):
            print('  %7d  %s' % (n, k))
        shutil.rmtree(folder)
        return
    a.group = 'plan-w%dp%d' % (a.worlds, a.per)
    run = first.Run(a)
    files = run.compare(lines)
    run.fail += first.host_check(files)
    want = os.path.join(run.here, 'Want.TXT')
    print('listings and planner paths (the same on both sides unless a difference is shown):')
    show(take_tests.listings(open(want).read().split('\n')[:-1]))
    for x in run.fail:
        print('FAIL:', x)
    for f in ('guest.raw',):
        if os.path.exists(os.path.join(run.here, f)):
            os.remove(os.path.join(run.here, f))
    vm = os.path.join(run.here, 'vm')
    for f in os.listdir(vm) if os.path.isdir(vm) else ():   # with SQ_VMS the disks are elsewhere
        if f.endswith('.raw'):
            os.remove(os.path.join(run.here, 'vm', f))
    print('%s: %s' % (run.tag, 'FAILED' if run.fail else 'passed'))
    sys.exit(1 if run.fail else 0)


if __name__ == '__main__':
    main()

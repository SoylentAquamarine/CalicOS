//FullMem.HC - step 16 (full.py mem): memory that really runs out, in a VM of 512 MB.
#include "C:/Temp/Full"

U0 FmAfter(Csqlite3 *db,I64 want,I64 held,U8 *what,I64 rc)
{
  I32 cur=0,high=0;
  FuCheck(rc==SQLITE_NOMEM,what);
  TOut("%s: %d\n",what,rc);
  if (!sqlite3_get_autocommit(db))
    FuExec(db,"ROLLBACK");
  FuCheck(FuSound(db),what);
  FuCheck(FuState(db)==want,what);
  sqlite3_status(9,&cur,&high,0);
  TOut("  held %d (before %d)\n",cur,held);
}

U0 FmMain()
{
  Csqlite3 *db=NULL;
  I64 want,rc,i;
  I32 cur=0,high=0;
  sqlite3_initialize;
  FuCheck(!sqlite3_open("C:/Temp/mem.db",&db),"open");
  FuCheck(!FuExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b, c); INSERT INTO t VALUES(1,2,'x')"),
      "start");
  want=FuState(db);
  sqlite3_status(9,&cur,&high,0);
  rc=FuExec(db,"SELECT length(hex(zeroblob(400000000)))");
  FmAfter(db,want,cur,"one huge string",rc);
  rc=FuExec(db,"SELECT length(randomblob(900000000))");
  FmAfter(db,want,cur,"one huge blob",rc);
  rc=FuExec(db,"BEGIN; INSERT INTO t(b,c) VALUES(1,randomblob(300000000)); COMMIT");
  FmAfter(db,want,cur,"a huge row",rc);
  //a database in memory that grows until there is none: many small allocations
  FuCheck(!FuExec(db,"ATTACH ':memory:' AS m; CREATE TABLE m.x(y)"),"attach");
  rc=FuExec(db,"BEGIN; WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<3000) "
      "INSERT INTO m.x SELECT randomblob(400000) FROM g; COMMIT");
  FmAfter(db,want,cur,"a database in memory",rc);
  //a sort that does not fit
  rc=FuExec(db,"WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<3000) "
      "SELECT count(*) FROM (SELECT randomblob(400000) AS r FROM g ORDER BY r LIMIT 3000)");
  FmAfter(db,want,cur,"a sort",rc);
  for (i=0;i<20;i++)
    FuCheck(!FuExec(db,"INSERT INTO t(b,c) VALUES(3,'after')"),"usable afterwards");
  FuCheck(FuNum(db,"SELECT count(*) FROM t")==21,"rows");
  FuCheck(!sqlite3_close(db),"close");
}

TStart("C:/Temp/Ops.TXT");
FmMain;
TOut("checks %d bad %d\nEND\n",fu_checks,fu_bad);
TSave("C:/Temp/Test.TXT");

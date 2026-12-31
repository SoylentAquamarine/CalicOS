//FullLeak.HC - step 16 (full.py leak): without asserts, 100 opens and closes, then speed.
#include "C:/Temp/Full"

U0 FlRound(I64 i)
{
  Csqlite3 *db=NULL;
  Csqlite3_stmt *st=NULL;
  U8 *tail=NULL,*s;
  FuCheck(!sqlite3_open("C:/Temp/leak.db",&db),"open");
  if (!i)
    FuCheck(!FuExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b, c); CREATE INDEX tb ON t(b);"
	"CREATE VIEW v AS SELECT b, count(*) FROM t GROUP BY b;"
	"CREATE TRIGGER g AFTER DELETE ON t BEGIN SELECT 1; END"),"schema");
  s=MStrPrint("INSERT INTO t(b,c) VALUES(%d,printf('%%.*c',%d,'z'))",i%9,i*37%2000);
  FuCheck(!FuExec(db,s),"insert");
  Free(s);
  FuCheck(!FuExec(db,"SELECT * FROM v; SELECT * FROM t ORDER BY c DESC LIMIT 5"),"select");
  FuCheck(!FuExec(db,"WITH x AS MATERIALIZED (SELECT * FROM t) SELECT sum(x.a) OVER (ORDER BY x.a) "
      "FROM x JOIN t ON t.a=x.a LIMIT 9"),"window");
  FuCheck(FuExec(db,"SELECT nosuch FROM t")==1,"an error");
  FuCheck(!sqlite3_prepare_v2(db,"DELETE FROM t WHERE b=?",-1,&st,&tail),"prepare");
  sqlite3_finalize(st);
  FuCheck(!FuExec(db,"ATTACH ':memory:' AS m; CREATE TABLE m.u AS SELECT * FROM t; DETACH m"),
      "attach");
  FuCheck(!sqlite3_close(db),"close");
}

U0 FlSpeed(U8 *what,Csqlite3 *db,U8 *sql)
{
  F64 t0=tS;
  I64 rc=FuExec(db,sql);
  FuCheck(!rc,what);
  TOut("speed %7.3f s  %s\n",tS-t0,what);
}

U0 FlMain()
{
  Csqlite3 *db=NULL;
  I64 i,used,base,first_used=0;
  I32 cur=0,high=0;
  U8 *script,*line,*next;
  sqlite3_initialize;
  sqlite3_status(9,&cur,&high,0);
  base=cur;
  for (i=0;i<101;i++) {
    FlRound(i);
    sqlite3_status(9,&cur,&high,0);
    if (cur!=base)
      FuCheck(FALSE,"allocations left after a close");
    used=TUsed;
    if (i==1)
      first_used=used;
    if (i==1 || i==50 || i==100)
      TOut("after %d opens and closes: %d allocations, heap %d bytes, files %d\n",i,cur-base,used,
	  sq_os_nodes!=NULL);
  }
  TOut("heap growth from the 2nd to the 101st round: %d bytes\n",used-first_used);
  FuCheck(used-first_used<0x10000,"the heap grows");

  //speed: C:/Temp/Speed.SQL, one workload a line (full.py runs the same ones on the PC)
  script=FileRead("C:/Temp/Speed.SQL");
  Del("C:/Temp/speed.db",FALSE,FALSE,FALSE);
  sqlite3_open("C:/Temp/speed.db",&db);
  line=script;
  while (*line) {
    next=StrFirstOcc(line,"\n");
    *next++=0;
    FlSpeed(line,db,line);
    line=next;
  }
  sqlite3_close(db);
}

TStart("C:/Temp/Ops.TXT");
FlMain;
TOut("checks %d bad %d\nEND\n",fu_checks,fu_bad);
TSave("C:/Temp/Test.TXT");

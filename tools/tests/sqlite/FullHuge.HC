//FullHuge.HC - full.py huge: values of 100 MB and more, in memory and in a file on E:.
//The file goes back to the PC, which looks at the same values.
#include "C:/Temp/Full"

#define FH_NUMBERS "WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<13000000) "

U0 FhMem(U8 *what)
{//What is free, and the largest block that can be had in one piece.
  I64 size=0x80000000,i;
  U8 *p;
  for (i=0;i<12;i++) {
    p=SqMalloc(size-0x10000);
    if (p) {
      Free(p);
      i=12;
    } else
      size>>=1;
  }
  TOut("  memory %s: below 2 GB %d of %d MB in use, heap %d MB, largest piece %d MB\n",what,
      sys_code_bp->used_u8s>>20,sys_code_bp->alloced_u8s>>20,Fs->data_heap->used_u8s>>20,size>>20);
}

U0 FhRun(Csqlite3 *db,U8 *what,U8 *sql,I64 want=-1)
{//One statement; want is the number its first value must be.
  F64 t=tS;
  I64 rc=FuExec(db,sql);
  TOut("%7.3f s  rc %d  %s: %s\n",tS-t,rc,what,fu_first);
  SqSerial("%s rc %d\n",what,rc);
  if (rc)
    TOut("  %s\n",sqlite3_errmsg(db));
  FuCheck(!rc,what);
  if (want>=0)
    FuCheck(Str2I64(fu_first)==want,what);
  FhMem("after");
}

U0 FhAll(U8 *name)
{
  Csqlite3 *db=NULL;
  I64 i;
  TOut("%s\n",name);
  FuCheck(!sqlite3_open(name,&db),"open");
  FhRun(db,"table","CREATE TABLE t(a INTEGER PRIMARY KEY, v)");
  for (i=0;i<2;i++) {
    FhRun(db,"length of 100 MB","SELECT length(zeroblob(100000000))",100000000);
    FhRun(db,"100 MB of random bytes","INSERT INTO t VALUES(1,randomblob(100000000))");
    FhRun(db,"its length","SELECT length(v) FROM t WHERE a=1",100000000);
    FhRun(db,"93 MB of text","INSERT INTO t "FH_NUMBERS"SELECT 2, group_concat(x,'') FROM g");
    FhRun(db,"its length","SELECT length(v) FROM t WHERE a=2",92888897);
    FhRun(db,"one end","SELECT substr(v,-8) FROM t WHERE a=2",13000000);
    FhRun(db,"changed","UPDATE t SET v=v||'end' WHERE a=2");
    FhRun(db,"copied","INSERT INTO t SELECT 3, v FROM t WHERE a=2");
    FhRun(db,"equal","SELECT x.v=y.v FROM t x, t y WHERE x.a=2 AND y.a=3",1);
    if (!i)
      FhRun(db,"all deleted","DELETE FROM t");
  }
  FuCheck(FuSound(db),"integrity_check");
  FuCheck(!sqlite3_close(db),"close");
}

TStart("C:/Temp/Ops.TXT");
sqlite3_initialize;
FhMem("at the start");
FhAll(":memory:");
FhMem("closed");
FhAll("E:/huge.db");
FhMem("closed");
TOut("checks %d bad %d\nEND\n",fu_checks,fu_bad);
TSave("C:/Temp/Test.TXT");

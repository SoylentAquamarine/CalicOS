//Gap.HC - yield.py gap: how long a statement keeps the processor to itself, and what it costs.
//A second task does nothing but Yield and notes the longest time between two of its turns.
//Each statement runs twice on a fresh database: once alone (its time), once with the other task.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"

I64 gp_stop=0,gp_on=0,gp_max=0,gp_turns=0,gp_ended=0;

U0 GpTicker(U8 *)
{
  I64 last=cnts.jiffies,now;
  while (!gp_stop) {
    Yield;
    now=cnts.jiffies;
    if (gp_on) {
      if (now-last>gp_max)
        gp_max=now-last;
      gp_turns++;
    }
    last=now;
  }
  gp_ended=1;
}

class CGpStat
{
  U8 *name,*sql;
};

U0 GpRun(Csqlite3 *db,U8 *name,U8 *sql,Bool watched)
{
  I64 t,rc,i;
  U8 *err=NULL;
  if (watched) {
    for (i=0;i<20;i++)
      Yield;
    gp_max=gp_turns=0;
    gp_on=1;
  }
  Yield;
  t=cnts.jiffies;
  rc=sqlite3_exec(db,sql,NULL,NULL,&err);
  t=cnts.jiffies-t;
  if (watched) {
    Yield;                      //the ticker's turn after the statement: the last gap
    Yield;
    gp_on=0;
    TOut("gap %s %d %d %d\n",name,t,gp_max,gp_turns);
    SqSerial("gap %s %d %d %d\n",name,t,gp_max,gp_turns);
  } else {
    TOut("time %s %d\n",name,t);
    SqSerial("time %s %d\n",name,t);
  }
  if (rc)
    TOut("FAIL %s %d %s\n",name,rc,err);
  sqlite3_free(err);
}

U0 GpAll(U8 *file,Bool watched)
{
  Csqlite3 *db=NULL;
  U8 *big,*p;
  I64 i;
  Del(file);
  if (sqlite3_open(file,&db))
    TOut("FAIL open\n");
  GpRun(db,"count2m","WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<2000000) SELECT count(*) FROM c",watched);
  GpRun(db,"insert200k","CREATE TABLE t(a INTEGER PRIMARY KEY, b, c); INSERT INTO t WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<200000) SELECT i, hex(randomblob(12)), i%1000 FROM c",watched);
  GpRun(db,"countstar","SELECT count(*) FROM t",watched);
  GpRun(db,"sort","SELECT count(*) FROM (SELECT b FROM t ORDER BY b LIMIT -1 OFFSET 1)",watched);
  GpRun(db,"groupby","SELECT c%7, count(*), max(b) FROM t GROUP BY 1",watched);
  GpRun(db,"index","CREATE INDEX tb ON t(b)",watched);
  GpRun(db,"check","PRAGMA integrity_check",watched);
  GpRun(db,"update","UPDATE t SET c=c+1",watched);
  GpRun(db,"rollback","BEGIN; DELETE FROM t WHERE a%2; ROLLBACK",watched);
  GpRun(db,"vacuum","VACUUM",watched);
  GpRun(db,"delete","DELETE FROM t",watched);
  GpRun(db,"bigblob","SELECT length(hex(zeroblob(20000000)))",watched);
  GpRun(db,"replace","SELECT length(replace(printf('%.*c',5000000,'x'),'x','yy'))",watched);
  GpRun(db,"like","SELECT printf('%.*c',1500,'a') LIKE '%a%a%a%b'",watched);
  GpRun(db,"memsort","CREATE TEMP TABLE m AS WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<200000) SELECT (i*1103515245+12345)%1000003 AS v FROM c; CREATE INDEX temp.mv ON m(v); SELECT sum(v) FROM (SELECT v FROM m ORDER BY v+0)",watched);
  p=big=MAlloc(2000000);
  StrCpy(p,"SELECT 0");
  p+=StrLen(p);
  for (i=0;i<1500;i++) {
    StrPrint(p," WHERE %d IN (1,2,3,4,5,6,7,8,9)",i);
    StrPrint(p,"; SELECT abs(%d) + length('abcdefgh') * (SELECT count(*) FROM (SELECT 1))",i);
    p+=StrLen(p);
  }
  GpRun(db,"prepare",big,watched);
  Free(big);
  GpRun(db,"small50k","CREATE TABLE s(a)",watched);
  Csqlite3_stmt *st=NULL;
  I64 t=cnts.jiffies;
  sqlite3_prepare_v2(db,"SELECT ?1+1",-1,&st,NULL);
  for (i=0;i<200000;i++) {
    sqlite3_bind_int(st,1,i);
    sqlite3_step(st);
    sqlite3_reset(st);
  }
  sqlite3_finalize(st);
  t=cnts.jiffies-t;
  TOut("time steps200k %d\n",t);
  SqSerial("steps200k %d\n",t);
  sqlite3_close(db);
}

U0 GpMain()
{
  sqlite3_config(9,1);
  sqlite3_initialize;
  TStart("C:/Temp/Ops.TXT");
  GpAll("C:/Temp/Gap.db",FALSE);
  if (StrFind("speed",t_in)) {  //yield.py speed: twice more alone, no other task
    GpAll("C:/Temp/Gap.db",FALSE);
    GpAll("C:/Temp/Gap.db",FALSE);
  } else {
    Spawn(&GpTicker,NULL,"SqTicker",,Fs);
    GpAll("C:/Temp/Gap.db",TRUE);
    gp_stop=1;
    while (!gp_ended)
      Sleep(10);
  }
  TOut("END\n");
  TSave("C:/Temp/Test.TXT");
}

SqInitTables;
GpMain;

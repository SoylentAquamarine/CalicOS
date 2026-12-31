//Tasks.HC - step 13 (first.py tasks): what runtime/Api.HC does at every entry. Several tasks at
//once, a call from inside a call, a throw and a killed task inside, and the FPU word.

I64 sq_opc[256];		//first.py counts opcodes into this
#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"

#define TK_ROUNDS	40

I64 tk_inside=0,tk_overlaps=0,tk_bad_fpu=0,tk_done=0,tk_bad=0,tk_stuck=0;

U0 TkCheck(Bool ok,U8 *what)
{
  if (!ok)
    tk_bad++;
  if (ok)
    TOut("ok %s\n",what);
  else
    TOut("FAIL %s\n",what);
}

U0 TkSlow(Csqlite3_context *ctx,I32 n,CMem **v)
{//Gives the processor away while inside the database: no other task may come in.
  no_warn n,v;
  if (Fstcw&0x300!=0x200)
    tk_bad_fpu++;
  if (tk_inside)
    tk_overlaps++;
  tk_inside++;
  Sleep(2);
  tk_inside--;
  sqlite3_result_int(ctx,1);
}

U0 TkThrow(Csqlite3_context *ctx,I32 n,CMem **v)
{
  no_warn ctx,n,v;
  throw('TkTk');
}

U0 TkForever(Csqlite3_context *ctx,I32 n,CMem **v)
{
  no_warn ctx,n,v;
  tk_stuck=1;
  while (TRUE)
    Sleep(10);
}

Csqlite3 *TkOpen(U8 *name)
{
  Csqlite3 *db=NULL;
  if (sqlite3_open(name,&db))
    tk_bad++;
  sqlite3_create_function(db,"slow",0,SQLITE_UTF8,NULL,&TkSlow,NULL,NULL);
  sqlite3_create_function(db,"thrower",0,SQLITE_UTF8,NULL,&TkThrow,NULL,NULL);
  sqlite3_create_function(db,"forever",0,SQLITE_UTF8,NULL,&TkForever,NULL,NULL);
  return db;
}

I64 TkOne(Csqlite3 *db,U8 *sql)
{//The first column of the first row.
  Csqlite3_stmt *st=NULL;
  U8 *tail;
  I64 res=-1;
  if (sqlite3_prepare_v2(db,sql,-1,&st,&tail))
    return -1;
  if (sqlite3_step(st)==SQLITE_ROW)
    res=sqlite3_column_int64(st,0);
  sqlite3_finalize(st);
  return res;
}

U0 TkWorker(I64 k)
{//Its own database: what the tasks share is SQLite's global data.
  U8 name[64],sql[256];
  Csqlite3 *db;
  I64 i;
  U16 cw=Fstcw;
  StrPrint(name,"C:/Temp/Task%d.db",k);
  db=TkOpen(name);
  if (sqlite3_exec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b, c)",NULL,NULL,NULL))
    tk_bad++;
  for (i=1;i<=TK_ROUNDS;i++) {
    StrPrint(sql,"INSERT INTO t VALUES(%d, randomblob(%d), slow())",i,i*97%3000);
    if (sqlite3_exec(db,sql,NULL,NULL,NULL))
      tk_bad++;
    if (TkOne(db,"SELECT count(*)+sum(slow())-sum(c) FROM t")!=i)
      tk_bad++;
  }
  if (sqlite3_close(db))
    tk_bad++;
  if (Fstcw!=cw)
    tk_bad_fpu++;
  tk_done++;
}

I32 TkNested(U8 *arg,I32 n,U8 **vals,U8 **names)
{//A call from inside a call, by the same task.
  I64 *sum=arg;
  no_warn n,vals,names;
  *sum+=TkOne(sum[1],"SELECT 1+slow()");
  return 0;
}

U0 TkStuckTask(I64)
{
  Csqlite3 *db=TkOpen(":memory:");
  TkOne(db,"SELECT forever()");
}

U0 TkMain()
{
  Csqlite3 *db,*db2;
  CTask *t;
  I64 i,arg[2],used,allocs;
  I32 cur=0,high=0;
  Bool threw=FALSE;
  U16 cw=Fstcw;
  sqlite3_config(9,1);
  sqlite3_initialize;
  TStart("C:/Temp/Ops.TXT");

  db=TkOpen(":memory:");
  arg[0]=0;
  arg[1]=db;
  TkCheck(!sqlite3_exec(db,"VALUES(1),(2),(3)",&TkNested,arg,NULL) && arg[0]==6,"a call inside a call");
  TkCheck(Fstcw==cw,"the FPU word is back after a call");

  for (i=0;i<3;i++)
    Spawn(&TkWorker,i,"SqWorker",,Fs);
  i=0;
  while (tk_done<3 && i++<6000)
    Sleep(10);
  TkCheck(tk_done==3,"three tasks ended");
  TkCheck(!tk_overlaps,"one task at a time inside");
  TkCheck(!tk_bad_fpu,"53 bits inside, the old word outside");

  try
    TkOne(db,"SELECT thrower()");
  catch {
    threw=Fs->except_ch=='TkTk';
    Fs->catch_except=TRUE;
  }
  TkCheck(threw,"a throw comes through");
  TkCheck(Fstcw==cw,"the FPU word is back after a throw");
  db2=TkOpen(":memory:");
  TkCheck(TkOne(db2,"SELECT 41+slow()")==42,"the database works after a throw");

  t=Spawn(&TkStuckTask,NULL,"SqStuck",,Fs);
  i=0;
  while (!tk_stuck && i++<1000)
    Sleep(10);
  TkCheck(tk_stuck,"a task is inside");
  Kill(t);
  Sleep(100);
  TkCheck(TkOne(db2,"SELECT 6*7")==42,"the database works after a task was killed inside");
  TkCheck(!sqlite3_close(db2),"close");

  //what is left after opening, using and closing
  sqlite3_status(9,&cur,&high,0);
  allocs=cur;
  used=TUsed;
  for (i=0;i<20;i++) {
    db2=TkOpen("C:/Temp/Loop.db");
    sqlite3_exec(db2,"CREATE TABLE IF NOT EXISTS t(a, b); CREATE INDEX IF NOT EXISTS ti ON t(a);"
        "INSERT INTO t VALUES(random(), zeroblob(5000)); SELECT * FROM t ORDER BY b, a LIMIT 3",
        NULL,NULL,NULL);
    sqlite3_close(db2);
  }
  sqlite3_status(9,&cur,&high,0);
  TOut("# 20 open and close: %d allocations and %d bytes of the heap more\n",cur-allocs,TUsed-used);
  TkCheck(cur==allocs,"no allocation left");
  TOut("# bad %d overlaps %d\nEND\n",tk_bad,tk_overlaps);
  TSave("C:/Temp/Test.TXT");
}

SqInitTables;
TkMain;

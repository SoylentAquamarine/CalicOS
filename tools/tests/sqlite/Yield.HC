//Yield.HC - yield.py tasks: what a long statement lets other tasks do, and what it must not.
//One database call at a time (Api.HC), the processor given away inside a long one
//(Runtime.HC). Every wait here has a limit, so a mistake ends as FAIL and not as a hang.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"

#define YD_COUNT "WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<%d) SELECT sum(i) FROM c"
#define YD_ENDLESS "WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c) SELECT count(*) FROM c"
#define YD_GROW "WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c) INSERT INTO t SELECT NULL, randomblob(100) FROM c"

I64 yd_bad=0,yd_stop=0,yd_turns=0,yd_gap=0,yd_ended=0,yd_phase=0,yd_gap_phase=0;

U0 YdCheck(Bool ok,U8 *what)
{
  if (ok)
    TOut("ok %s\n",what);
  else {
    yd_bad++;
    TOut("FAIL %s\n",what);
  }
  SqSerial("YD %d %s\n",ok,what);
}

//What ran while the ticker waited longest: 1000 times a second the timer notes the running
//function and its callers. yield.py adds the lines "W" up.
#define YD_DEPTH	20
#define YD_RING		4096
I64 yd_ring[YD_RING*YD_DEPTH],yd_ring_in=0,yd_worst=0,yd_worst_cnt=0,*yd_worst_buf=NULL;

U0 YdTick(CTask *task)
{//In the timer interrupt.
  I64 k,*p=&yd_ring[(yd_ring_in%YD_RING)*YD_DEPTH];
  for (k=0;k<YD_DEPTH;k++)
    p[k]=TaskCaller(task,k,TRUE);
  yd_ring_in++;
}

U0 YdWorst(I64 from,I64 gap)
{//Keep the samples since number from.
  I64 i,n=yd_ring_in-from;
  if (n>YD_RING)
    n=YD_RING;
  yd_worst=gap;
  yd_worst_cnt=n;
  for (i=0;i<n;i++)
    MemCpy(yd_worst_buf+i*YD_DEPTH,&yd_ring[((yd_ring_in-n+i)%YD_RING)*YD_DEPTH],YD_DEPTH*8);
}

U0 YdWorstShow()
{
  I64 i,k,a;
  TOut("# the longest wait, %d ms, had %d timer ticks\n",yd_worst,yd_worst_cnt);
  for (i=0;i<yd_worst_cnt;i++) {
    TOut("W");
    for (k=0;k<YD_DEPTH && (a=yd_worst_buf[i*YD_DEPTH+k]);k++)
      TOut(" %p",a);
    TOut("\n");
  }
  yd_worst=yd_worst_cnt=0;
}

U0 YdTicker(U8 *)
{//A task that has nothing to do with the database.
  I64 last=cnts.jiffies,now,from=yd_ring_in;
  while (!yd_stop) {
    Yield;
    now=cnts.jiffies;
    if (now-last>yd_gap) {
      yd_gap=now-last;
      yd_gap_phase=yd_phase;
      if (yd_gap>yd_worst && yd_gap>40)
	YdWorst(from,yd_gap);
    }
    last=now;
    from=yd_ring_in;
    yd_turns++;
  }
  yd_ended=1;
}

U0 YdClock()
{
  Yield;
  yd_gap=yd_turns=0;
}

Csqlite3 *YdOpen(U8 *name)
{
  Csqlite3 *db=NULL;
  if (sqlite3_open(name,&db))
    yd_bad++;
  return db;
}

I64 YdExec(Csqlite3 *db,U8 *sql)
{
  return sqlite3_exec(db,sql,NULL,NULL,NULL);
}

I64 YdOne(Csqlite3 *db,U8 *sql,I64 *_rc=NULL)
{//The first column of the first row; -1 if there is none.
  Csqlite3_stmt *st=NULL;
  U8 *tail;
  I64 res=-1,rc;
  rc=sqlite3_prepare_v2(db,sql,-1,&st,&tail);
  if (!rc) {
    rc=sqlite3_step(st);
    if (rc==SQLITE_ROW)
      res=sqlite3_column_int64(st,0);
    sqlite3_finalize(st);
  }
  if (_rc)
    *_rc=rc;
  return res;
}

I64 YdSum(Csqlite3 *db,I64 n)
{
  U8 sql[256];
  StrPrint(sql,YD_COUNT,n);
  return YdOne(db,sql);
}

Bool YdWait(I64 *flag,I64 want,I64 ms)
{
  I64 t=cnts.jiffies+ms;
  while (*flag<want && cnts.jiffies<t)
    Sleep(5);
  return *flag>=want;
}

Bool YdSound(U8 *file,I64 rows,U8 *what)
{//Opened by us: whole, with this many rows in t, and it can be written.
  Csqlite3 *db=YdOpen(file);
  Csqlite3_stmt *st=NULL;
  U8 *tail;
  Bool ok=FALSE;
  I64 n;
  if (!sqlite3_prepare_v2(db,"PRAGMA integrity_check",-1,&st,&tail) &&
      sqlite3_step(st)==SQLITE_ROW)
    ok=!StrCmp(sqlite3_column_text(st,0),"ok");
  sqlite3_finalize(st);
  n=YdOne(db,"SELECT count(*) FROM t");
  if (n!=rows) {
    TOut("# %s: %d rows, not %d\n",what,n,rows);
    ok=FALSE;
  }
  if (YdExec(db,"BEGIN; INSERT INTO t VALUES(NULL,1); ROLLBACK"))
    ok=FALSE;
  if (sqlite3_close(db))
    ok=FALSE;
  return ok;
}

//---- 1. one long statement: the others run, the window manager draws

U0 YdAlive()
{
  Csqlite3 *db=YdOpen(":memory:");
  I64 t,frames,sum;
  YdClock;
  frames=winmgr.updates;
  t=cnts.jiffies;
  sum=YdSum(db,3000000);
  t=cnts.jiffies-t;
  frames=winmgr.updates-frames;
  SqSerial("YD # one statement: %d ms, longest wait %d ms, %d screen updates\n",t,yd_gap,frames);
  TOut("# %d ms, other task: %d turns, longest wait %d ms; %d screen updates\n",t,yd_turns,yd_gap,frames);
  YdCheck(sum==3000000*3000001/2,"the answer of the long statement");
  YdCheck(yd_turns>t/20 && yd_gap<60,"another task runs during a long statement");
  YdCheck(frames>t/100,"the screen is updated during a long statement");
  sqlite3_close(db);
}

//---- 2. and 3. several tasks

#define YD_ROUNDS 12

I64 yd_done=0,yd_wrong=0,yd_order[3*YD_ROUNDS],yd_norder=0,yd_busy=0;
U8 *yd_files=0;			//1: one file for all

U0 YdWorker(I64 k)
{//Long and short statements in turn, on its own file or one shared by all.
  U8 name[64],sql[512];
  Csqlite3 *db;
  I64 i,rc,n;
  if (yd_files)
    StrCpy(name,"C:/Temp/Same.db");
  else
    StrPrint(name,"C:/Temp/Own%d.db",k);
  yd_phase=k*1000+1;
  db=YdOpen(name);
  for (i=1;i<=YD_ROUNDS;i++) {
    n=60000+k*1000+i;
    yd_phase=k*1000+i*10+2;
    if (YdSum(db,n)!=n*(n+1)/2)
      yd_wrong++;
    StrPrint(sql,"WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<400) INSERT INTO t SELECT NULL, %d FROM c",k);
    yd_phase=k*1000+i*10+3;
    rc=YdExec(db,sql);
    yd_phase=k*1000+i*10+4;
    if (rc==SQLITE_BUSY)
      yd_busy++;
    else if (rc)
      yd_wrong++;
    StrPrint(sql,"SELECT count(*) FROM t WHERE b=%d",k);
    if (YdOne(db,sql)!=400*(i-yd_busy) && !yd_files)
      yd_wrong++;
    yd_order[yd_norder++]=k;
  }
  yd_phase=k*1000+999;
  if (sqlite3_close(db))
    yd_wrong++;
  yd_done++;
}

U0 YdSeveral(I64 tasks,Bool same)
{
  U8 name[64],what[128];
  Csqlite3 *db;
  I64 i,k,t,n[3],first_end=-1,switches=0;
  yd_done=yd_wrong=yd_norder=yd_busy=0;
  yd_files=same;
  for (k=0;k<tasks;k++) {
    if (same)
      StrCpy(name,"C:/Temp/Same.db");
    else
      StrPrint(name,"C:/Temp/Own%d.db",k);
    if (!same || !k) {
      Del(name);
      db=YdOpen(name);
      YdExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b); CREATE INDEX tb ON t(b)");
      sqlite3_close(db);
    }
  }
  YdClock;
  t=cnts.jiffies;
  for (k=0;k<tasks;k++)
    Spawn(&YdWorker,k,"SqWorker",,Fs);
  StrPrint(what,"%d tasks on %d file(s) end",tasks,1+(tasks-1)*!same);
  YdCheck(YdWait(&yd_done,tasks,120000),what);
  t=cnts.jiffies-t;
  //Turns: no task may have all of its rounds done before another has begun to get any.
  MemSet(n,0,sizeof(n));
  for (i=0;i<yd_norder;i++) {
    if (i && yd_order[i]!=yd_order[i-1])
      switches++;
    n[yd_order[i]]++;
    if (n[yd_order[i]]==YD_ROUNDS && first_end<0) {
      first_end=YD_ROUNDS;
      for (k=0;k<tasks;k++)
	first_end=MinI64(first_end,n[k]);
    }
  }
  SqSerial("YD # %d tasks: %d ms, longest wait %d ms (at %d), %d switches\n",tasks,t,yd_gap,yd_gap_phase,switches);
  TOut("# %d ms, %d switches, the slowest had %d of %d rounds when the first ended; %d busy; longest wait of the other task %d ms\n",
      t,switches,first_end,YD_ROUNDS,yd_busy,yd_gap);
  YdCheck(!yd_wrong,"every task got its own right answers");
  YdCheck(first_end>=YD_ROUNDS/2,"the tasks take turns: none is starved");
  //Disk writes keep the processor now and then, with or without SQLite (tasks writing plain
  //files made another wait 75 ms; here up to 630 ms was seen), so this limit is wide. The
  //narrow one is in YdAlive.
  YdCheck(yd_gap<1500,"a task without a database runs meanwhile");
  if (same) {
    StrPrint(what,"the shared file is sound with all rows");
    YdCheck(!yd_busy && YdSound("C:/Temp/Same.db",tasks*YD_ROUNDS*400,"same"),what);
  } else
    for (k=0;k<tasks;k++) {
      StrPrint(name,"C:/Temp/Own%d.db",k);
      YdCheck(YdSound(name,YD_ROUNDS*400,name),"its own file is sound");
    }
}

//A task in a long statement, another that uses what needs no lock, and one that wants in.
//The connection is the long task's own: what it allocates dies with it. Others only call
//sqlite3_interrupt() on it, or nothing.
I64 yd_long=0,yd_long_done=0,yd_long_rc=0,yd_long_res=0,yd_long_auto=0,yd_long_rows=0;
U8 *yd_long_name=0,*yd_long_setup=0;
Csqlite3 *yd_long_db=NULL;

U0 YdLong(U8 *sql)
{
  Csqlite3 *db=YdOpen(yd_long_name);
  Csqlite3_stmt *st=NULL;
  U8 *tail;
  if (yd_long_setup)
    YdExec(db,yd_long_setup);
  yd_long_rc=sqlite3_prepare_v2(db,sql,-1,&st,&tail);
  if (!yd_long_rc) {
    yd_long_db=db;
    yd_long=1;
    yd_long_rc=sqlite3_step(st);
    if (yd_long_rc==SQLITE_ROW)
      yd_long_res=sqlite3_column_int64(st,0);
    sqlite3_finalize(st);
  }
  yd_long=1;
  yd_long_auto=sqlite3_get_autocommit(db);
  yd_long_rows=YdOne(db,"SELECT count(*) FROM t");
  yd_long_db=NULL;
  if (sqlite3_close(db))
    yd_bad++;
  yd_long_done=1;
}

CTask *YdStart(U8 *name,U8 *sql,U8 *setup=NULL)
{//Spawn YdLong and return once it is inside its step.
  CTask *t;
  yd_long=yd_long_done=yd_long_rc=yd_long_res=yd_long_auto=0;
  yd_long_rows=0;
  yd_long_name=name;
  yd_long_setup=setup;
  t=Spawn(&YdLong,sql,"SqLong",,Fs);
  YdWait(&yd_long,1,20000);
  Sleep(30);
  return t;
}

U0 YdUnlocked()
{
  Csqlite3 *mine=YdOpen(":memory:");
  Csqlite3_stmt *st=NULL;
  U8 *tail,*s,buf[16],sql[256];
  I64 i,calls=0,wrong=0;
  sqlite3_prepare_v2(mine,"SELECT ?1, 'text'",-1,&st,&tail);
  sqlite3_step(st);
  sqlite3_reset(st);
  StrPrint(sql,YD_COUNT,1500000);
  YdStart(":memory:",sql);
  while (!yd_long_done && yd_long_db) {	//none of these waits for the statement
    s=sqlite3_mprintf("%d-%s-%.3f",calls,"abc",1.5);
    if (!s || !StrFind("-abc-1.500",s))
      wrong++;
    sqlite3_free(s);
    sqlite3_free(sqlite3_malloc(5000));
    sqlite3_randomness(16,buf);
    sqlite3_bind_int(st,1,calls);
    sqlite3_errmsg(mine);
    sqlite3_changes(mine);
    if (sqlite3_initialize)
      wrong++;
    calls++;
    Yield;
  }
  TOut("# %d rounds of calls without the lock while the statement ran\n",calls);
  YdCheck(calls>20 && !wrong,"calls that need no lock run meanwhile and are right");
  YdWait(&yd_long_done,1,20000);
  YdCheck(yd_long_res==1500000*1500001/2,"and the statement's answer is right");
  sqlite3_finalize(st);
  YdStart(":memory:",sql);
  i=YdOne(mine,"SELECT 6*7");
  //It got in when the statement's lock was given back, so the statement is over.
  YdCheck(i==42 && yd_long_res==1500000*1500001/2,"a call that needs the lock waits for the statement");
  YdWait(&yd_long_done,1,20000);
  sqlite3_close(mine);
}

//---- 4. sqlite3_interrupt() and Ctrl-Alt-C

U0 YdInterrupt()
{
  Csqlite3 *db;
  Del("C:/Temp/Int.db");
  db=YdOpen("C:/Temp/Int.db");
  YdExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b); INSERT INTO t VALUES(1,1),(2,2)");
  sqlite3_close(db);
  YdStart("C:/Temp/Int.db",YD_ENDLESS);
  YdCheck(!yd_long_done && yd_long_db!=NULL,"an endless statement is under way");
  if (yd_long_db)
    sqlite3_interrupt(yd_long_db);
  YdCheck(YdWait(&yd_long_done,1,3000) && yd_long_rc==SQLITE_INTERRUPT,
      "sqlite3_interrupt from another task ends it with SQLITE_INTERRUPT");
  YdCheck(yd_long_rows==2,"the connection works afterwards");
  YdStart("C:/Temp/Int.db",YD_GROW,"BEGIN; INSERT INTO t VALUES(3,3)");
  Sleep(300);
  if (yd_long_db)
    sqlite3_interrupt(yd_long_db);
  YdCheck(YdWait(&yd_long_done,1,5000) && yd_long_rc==SQLITE_INTERRUPT,"an endless INSERT too");
  YdCheck(yd_long_auto && yd_long_rows==2,"its transaction is rolled back");
  YdCheck(YdSound("C:/Temp/Int.db",2,"interrupt"),"the file is sound");
}

I64 yd_press_after=0,yd_pressed=0,yd_saved=0;
CTask *yd_victim=NULL;
Csqlite3 *yd_victim_db=NULL;

U0 YdPress(U8 *)
{//What the scheduler does for Ctrl-Alt-C (Sched.HC, BREAK_FOCUS_USER), to yd_victim.
  Sleep(yd_press_after);
  if (LBtr(&yd_victim->task_flags,TASKf_BREAK_LOCKED))
    LBts(&yd_victim->task_flags,TASKf_PENDING_BREAK);
  else
    yd_victim->rip=&Break;
  yd_pressed=1;
  Sleep(4000);
  if (yd_pressed) {		//not stopped: end it another way, and say so
    yd_saved=1;
    sqlite3_interrupt(yd_victim_db);
  }
}

U0 YdBreak(U8 *what,U8 *sql,Bool locked,I64 after)
{//Ctrl-Alt-C in the middle of sql. locked: the caller holds BreakLock, as the shell does.
  Csqlite3 *db=YdOpen("C:/Temp/Int.db");
  Csqlite3_stmt *st=NULL;
  U8 *tail,msg[256];
  I64 rc=-1,depth;
  Bool threw=FALSE,returned=FALSE;
  sqlite3_prepare_v2(db,sql,-1,&st,&tail);
  yd_victim=Fs;
  yd_victim_db=db;
  yd_press_after=after;
  yd_pressed=yd_saved=0;
  Spawn(&YdPress,NULL,"SqPress",,Fs);
  try {
    if (locked)
      BreakLock;
    rc=sqlite3_step(st);
    returned=TRUE;
    if (locked)
      BreakUnlock;
  } catch {
    if (Fs->except_ch=='Break') {
      Fs->catch_except=TRUE;
      threw=TRUE;
    }
  }
  yd_pressed=0;
  StrPrint(msg,"Ctrl-Alt-C in %s: thrown, without help",what);
  YdCheck(threw && !yd_saved,msg);
  if (locked) {
    TOut("# returned %d rc %d\n",returned,rc);
    SqSerial("YD # returned %d rc %d\n",returned,rc);
    StrPrint(msg,"Ctrl-Alt-C in %s: the step returned SQLITE_INTERRUPT first",what);
    YdCheck(returned && rc==SQLITE_INTERRUPT,msg);
  }
  depth=sq_api_depth;
  StrPrint(msg,"Ctrl-Alt-C in %s: lock and break state are clean",what);
  YdCheck(!depth && !Bt(&Fs->task_flags,TASKf_PENDING_BREAK) &&
      !Bt(&Fs->task_flags,TASKf_BREAK_LOCKED),msg);
  sqlite3_finalize(st);
  StrPrint(msg,"Ctrl-Alt-C in %s: the connection works, nothing was kept",what);
  YdCheck(YdOne(db,"SELECT count(*) FROM t")==2 && sqlite3_get_autocommit(db),msg);
  sqlite3_close(db);
}

//---- 5. a task killed in the middle

U0 YdKill(U8 *what,U8 *sql,I64 after)
{
  Csqlite3 *db;
  CTask *t;
  U8 msg[256];
  I64 start;
  Del("C:/Temp/Kill.db");
  db=YdOpen("C:/Temp/Kill.db");
  YdExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b); INSERT INTO t VALUES(1,1),(2,2)");
  sqlite3_close(db);
  //a small cache, so that a long INSERT writes the file while it runs
  t=YdStart("C:/Temp/Kill.db",sql,"PRAGMA cache_size=20");
  Sleep(after);
  StrPrint(msg,"%s: under way",what);
  YdCheck(!yd_long_done,msg);
  Kill(t);
  start=cnts.jiffies;
  StrPrint(msg,"%s: killed, the file is sound with the old rows",what);
  YdCheck(YdSound("C:/Temp/Kill.db",2,what),msg);
  StrPrint(msg,"%s: nobody has to wait long afterwards",what);
  YdCheck(cnts.jiffies-start<5000,msg);
  //the dead task's connection is never used again
}

U0 YdKillWaiter()
{
  Csqlite3 *db2;
  CTask *w;
  I64 i;
  YdStart(":memory:",YD_ENDLESS);
  w=Spawn(&YdWorker,0,"SqWaiter",,Fs);	//it waits in sqlite3_open
  Sleep(100);
  Kill(w);
  if (yd_long_db)
    sqlite3_interrupt(yd_long_db);
  YdCheck(YdWait(&yd_long_done,1,3000),"a task killed while it waited leaves no trace (1)");
  db2=YdOpen(":memory:");
  i=YdOne(db2,"SELECT 6*7");
  YdCheck(i==42 && !sq_api_depth,"a task killed while it waited leaves no trace (2)");
  sqlite3_close(db2);
}

//---- 6. yield.py kills: a task that writes one transaction after another, killed again and again

#define YD_KILLS 90
#define YD_BATCH "WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c WHERE i<20) INSERT INTO t SELECT NULL, randomblob(300) FROM c"

Bool YdWhole(Csqlite3 *db)
{
  Csqlite3_stmt *st=NULL;
  U8 *tail,*s;
  Bool res=FALSE;
  if (!sqlite3_prepare_v2(db,"PRAGMA integrity_check",-1,&st,&tail)) {
    if (sqlite3_step(st)==SQLITE_ROW) {
      s=sqlite3_column_text(st,0);
      res=!StrCmp(s,"ok");
      if (!res)
	TOut("# %s\n",s);
    }
    sqlite3_finalize(st);
  }
  return res;
}

I64 yd_acked=0,yd_writing=0;
U8 *yd_pragma=NULL;

U0 YdWriter(I64)
{//Each transaction adds 20 rows and 1 to the numbers in s. Every fifth takes 80 rows and 4 away again.
  Csqlite3 *db=YdOpen("C:/Temp/Kills.db");
  I64 n;
  sqlite3_busy_timeout(db,5000);
  YdExec(db,yd_pragma);
  yd_writing=1;
  while (TRUE) {
    YdExec(db,"BEGIN IMMEDIATE");
    n=YdOne(db,"SELECT n FROM s");
    if (n%5==4 && n>20) {
      YdExec(db,"DELETE FROM t WHERE a IN (SELECT a FROM t ORDER BY a LIMIT 80)");
      YdExec(db,"UPDATE s SET n=n+1, gone=gone+4");
    } else {
      YdExec(db,YD_BATCH);
      YdExec(db,"UPDATE s SET n=n+1, added=added+1");
    }
    if (!YdExec(db,"COMMIT"))
      yd_acked=n+1;
  }
}

U0 YdKills()
{//After each kill the connection that was open all the time, and sometimes a new one, must see whole
//transactions only, and none missing that COMMIT had reported.
  Csqlite3 *db,*db2;
  CTask *t;
  I64 i,n,wrong=0,lost=0,unsound=0,first,rc;
  U8 *ps[4];
  ps[0]="PRAGMA cache_size=20";
  ps[1]="PRAGMA cache_size=20; PRAGMA journal_mode=truncate";
  ps[2]="PRAGMA cache_size=20; PRAGMA journal_mode=persist";
  ps[3]="PRAGMA cache_size=20; PRAGMA synchronous=off";
  Del("C:/Temp/Kills.db*");
  db=YdOpen("C:/Temp/Kills.db");
  sqlite3_busy_timeout(db,5000);
  YdExec(db,"CREATE TABLE t(a INTEGER PRIMARY KEY, b); CREATE TABLE s(n,added,gone); INSERT INTO s VALUES(0,0,0)");
  first=cnts.jiffies;
  for (i=0;i<YD_KILLS;i++) {
    yd_pragma=ps[i&3];
    yd_writing=0;
    t=Spawn(&YdWriter,NULL,"SqWriter",,Fs);
    YdWait(&yd_writing,1,10000);
    Sleep(RandU16%250);
    Kill(t);
    n=YdOne(db,"SELECT n FROM s",&rc);
    if (n<yd_acked || rc!=SQLITE_ROW) {
      lost++;
      TOut("# kill %d: n %d, reported %d, rc %d\n",i,n,yd_acked,rc);
    }
    if (YdOne(db,"SELECT (SELECT count(*) FROM t)=(added-gone)*20 FROM s")!=1) {
      wrong++;
      TOut("# kill %d: not a whole number of transactions\n",i);
    }
    if (!YdWhole(db))
      unsound++;
    if (i%6==5) {
      db2=YdOpen("C:/Temp/Kills.db");
      if (!YdWhole(db2))
	unsound++;
      if (YdOne(db2,"SELECT n FROM s")!=n)
	wrong++;
      sqlite3_close(db2);
    }
  }
  TOut("# %d kills, %d transactions, %d ms\n",YD_KILLS,n,cnts.jiffies-first);
  YdCheck(n>YD_KILLS,"kills: the writers got something done");
  YdCheck(!lost,"kills: what COMMIT reported is there");
  YdCheck(!wrong,"kills: whole transactions only");
  YdCheck(!unsound,"kills: the file is sound each time");
  sqlite3_close(db);
}

U0 YdFinish()
{
  yd_stop=1;
  YdWait(&yd_ended,1,1000);
  Gs->profiler_timer_irq=NULL;
  if (yd_worst_cnt)
    YdWorstShow;
  TOut("# bad %d\nEND\n",yd_bad);
  TSave("C:/Temp/Test.TXT");
}

U0 YdMain()
{
  CSqNode *n;
  I64 open=0,i;
  sqlite3_config(9,1);
  sqlite3_initialize;
  TStart("C:/Temp/Ops.TXT");
  yd_worst_buf=MAlloc(YD_RING*YD_DEPTH*8);
  Gs->profiler_timer_irq=&YdTick;
  Spawn(&YdTicker,NULL,"SqTicker",,Fs);
  if (StrFind("kills",t_in)) {	//yield.py kills: only this
    YdKills;
    YdFinish;
    return;
  }
  if (StrFind("wait",t_in)) {	//yield.py wait: only this, many times
    for (i=0;i<12;i++) {
      YdSeveral(3,FALSE);
      YdSeveral(3,TRUE);
    }
    YdFinish;
    return;
  }
  YdAlive;
  YdSeveral(2,FALSE);
  YdSeveral(3,FALSE);
  YdSeveral(2,TRUE);
  YdSeveral(3,TRUE);
  YdWorstShow;
  YdUnlocked;
  YdInterrupt;
  YdBreak("a count, caller holds the lock",YD_ENDLESS,TRUE,200);
  YdBreak("a count",YD_ENDLESS,FALSE,200);
  YdBreak("an INSERT, caller holds the lock",YD_GROW,TRUE,400);
  YdBreak("an INSERT",YD_GROW,FALSE,400);
  YdKill("a reading statement killed",
      "WITH RECURSIVE c(i) AS (SELECT 1 UNION ALL SELECT i+1 FROM c) SELECT count(*) FROM c, t",200);
  YdKill("a writing statement killed",YD_GROW,1000);
  YdKill("a writing statement killed early",YD_GROW,0);
  YdKillWaiter;
  //The dead tasks' handles were closed when others opened and locked. The one killed last on
  //:memory: has none.
  n=sq_os_nodes;
  while (n) {
    open++;
    n=n->next;
  }
  TOut("# files the layer holds open: %d\n",open);
  YdCheck(!open,"no file stays open");
  YdFinish;
}

SqInitTables;
YdMain;

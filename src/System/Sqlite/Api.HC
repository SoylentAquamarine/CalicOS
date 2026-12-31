//Api.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.
//This file is a copy of tools/sqlite-translate/runtime/Api.HC, which is
//written by hand: change it there.

//Api.HC - the way into the database from a program. Written by hand: there is no original.
//
//The translated functions that can reach a file are named sqi_* here, and the public names are
//the functions below. Each of them does two things that must happen once for every entry from
//outside:
//
//  The FPU to 53 bits, as C's double, and back afterwards (Runtime.HC).
//
//  One lock round the whole database: one call at a time. The build has THREADSAFE=0, so
//  SQLite has no locks of its own. A task gives the processor away inside a call: while it
//  waits for a disk, and since Runtime.HC's SqBreathe() every few milliseconds of a long
//  statement, so that windows stay alive. The lock is NOT given up then: others that want the
//  database wait, others that don't run. Functions that never reach a file never give the
//  processor away, so they need no lock and may run while a statement of another task is
//  half way: they touch their own connection, statement or memory, or one flag
//  (sqlite3_interrupt). A task may enter again: a callback or a user function may call SQLite.
//
//  Ctrl-Alt-C is held back until the call is over (see Runtime.HC).
//
//What can go wrong: a callback of the caller (sqlite3_exec, user functions, hooks) runs at
//53 bits and inside the lock; one that waits for another task that uses the database waits for
//ever. A task killed inside leaves the lock behind: the next one takes it, but the dead task's
//connection must not be used again. A task that must not stop, such as the window manager in
//a DrawIt() of yours, should not call SQLite: it would wait for another task's statement.

#define SQ_WAITER_MS	50	//a task that asked for the lock this lately is still waiting

U8 *sq_api_owner=NULL;
I64 sq_api_owner_num=0,sq_api_waited=0;

Bool SqApiBusy()
{//Is another task inside? It can't leave or enter while the caller doesn't yield.
  CTask *t=sq_api_owner;
  return sq_api_depth && !(t==Fs && sq_api_owner_num==Fs->task_num) &&
      TaskValidate(t) && t->task_num==sq_api_owner_num;
}

Bool SqApiTurn()
{//If another task is inside, say that we wait, give it the processor and return TRUE.
  if (!SqApiBusy)
    return FALSE;
  sq_api_waited=cnts.jiffies;
  Yield;
  return TRUE;
}

U0 SqApiWait()
{//Until no other task is inside. Ctrl-Alt-C ends the wait if the caller didn't lock it.
  while (SqApiTurn) {
  }
}

I64 SqApiEnter()
{//Returns what SqApiLeave() puts back: the FPU word, and bit 16: Ctrl-Alt-C was held here.
  I64 res;
  SqApiWait;
  if (!(sq_api_depth && sq_api_owner==Fs && sq_api_owner_num==Fs->task_num)) {
    sq_api_owner=Fs;
    sq_api_owner_num=Fs->task_num;
    sq_api_depth=0;
  }
  sq_api_depth++;
  res=SqFpuEnter;
  if (sq_api_depth==1 && BreakLock)	//only the outermost call: a callback is inside one
    res|=0x10000;
  return res;
}

U0 SqApiLeave(I64 state)
{//A Ctrl-Alt-C that came meanwhile is thrown at the end, with the lock already given back.
  SqFpuLeave(state);
  sq_api_depth--;
  if (!sq_api_depth) {
    //Somebody waits: give them their turn, or a task that calls in a loop keeps the lock.
    if (cnts.jiffies<sq_api_waited+SQ_WAITER_MS)
      Yield;
    if (state&0x10000)
      BreakUnlock;
  }
}

U0 SqApiThrown(I64 state)
{//An exception goes through. It ends the call, so a waiting Ctrl-Alt-C is dropped.
  SqFpuLeave(state);
  sq_api_depth--;
  if (!sq_api_depth && state&0x10000) {
    LBtr(&Fs->task_flags,TASKf_PENDING_BREAK);
    LBtr(&Fs->task_flags,TASKf_BREAK_LOCKED);
  }
}

//---- the public functions. An exception passes through: the catch only tidies up first.

I32 sqlite3_initialize()
{
  I64 cw;
  I32 res;
  //Done already: don't wait for another task's long statement (SqlLoad asks each time).
  if (sqlite3Config.isInit)
    return SQLITE_OK;
  cw=SqApiEnter;
  try
    res=sqi_sqlite3_initialize;
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_shutdown()
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_shutdown;
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_open(U8 *zFilename, Csqlite3 **ppDb)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_open(zFilename,ppDb);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_open_v2(U8 *filename, Csqlite3 **ppDb, I32 flags, U8 *zVfs)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_open_v2(filename,ppDb,flags,zVfs);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_close(Csqlite3 *db)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_close(db);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_close_v2(Csqlite3 *db)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_close_v2(db);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare(db,zSql,nBytes,ppStmt,pzTail);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare_v2(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare_v2(db,zSql,nBytes,ppStmt,pzTail);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare_v3(Csqlite3 *db, U8 *zSql, I32 nBytes, U32 prepFlags, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare_v3(db,zSql,nBytes,prepFlags,ppStmt,pzTail);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_step(Csqlite3_stmt *pStmt)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_step(pStmt);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_reset(Csqlite3_stmt *pStmt)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_reset(pStmt);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_finalize(Csqlite3_stmt *pStmt)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_finalize(pStmt);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_exec(Csqlite3 *db, U8 *zSql, I32 (*xCallback)(U8 *p0,I32 p1,U8 **p2,U8 **p3), U8 *pArg, U8 **pzErrMsg)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_exec(db,zSql,xCallback,pArg,pzErrMsg);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_db_release_memory(Csqlite3 *db)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_db_release_memory(db);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_db_cacheflush(Csqlite3 *db)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_db_cacheflush(db);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_table_column_metadata(Csqlite3 *db, U8 *zDbName, U8 *zTableName, U8 *zColumnName, U8 **pzDataType, U8 **pzCollSeq, I32 *pNotNull, I32 *pPrimaryKey, I32 *pAutoinc)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_table_column_metadata(db,zDbName,zTableName,zColumnName,pzDataType,pzCollSeq,pNotNull,pPrimaryKey,pAutoinc);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_file_control(Csqlite3 *db, U8 *zDbName, I32 op, U8 *pArg)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_file_control(db,zDbName,op,pArg);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

Csqlite3_backup *sqlite3_backup_init(Csqlite3 *pDestDb, U8 *zDestDb, Csqlite3 *pSrcDb, U8 *zSrcDb)
{
  I64 cw=SqApiEnter;
  Csqlite3_backup *res;
  try
    res=sqi_sqlite3_backup_init(pDestDb,zDestDb,pSrcDb,zSrcDb);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_backup_step(Csqlite3_backup *p, I32 nPage)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_backup_step(p,nPage);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_backup_finish(Csqlite3_backup *p)
{
  I64 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_backup_finish(p);
  catch
    SqApiThrown(cw);
  SqApiLeave(cw);
  return res;
}
;;

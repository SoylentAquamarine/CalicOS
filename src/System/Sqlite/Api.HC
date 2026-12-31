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
//  One lock round the whole database. SQLite's global data (random numbers, the page cache's
//  list of free pages, counters) is shared by all connections, and a task gives the processor
//  away while it waits for a disk. Functions that never reach a file never give it away, so
//  they need no lock. A task may enter again: a callback or a user function may call SQLite.
//
//What can go wrong: a callback of the caller (sqlite3_exec, user functions, hooks) runs at
//53 bits and inside the lock; one that waits for another task that uses the database waits for
//ever. A task killed inside leaves the lock behind: the next one takes it, but the dead task's
//connection must not be used again.

U8 *sq_api_owner=NULL;
I64 sq_api_owner_num=0,sq_api_depth=0;

U16 SqApiEnter()
{
  CTask *t=sq_api_owner;
  while (sq_api_depth && !(t==Fs && sq_api_owner_num==Fs->task_num) &&
      TaskValidate(t) && t->task_num==sq_api_owner_num) {
    Yield;
    t=sq_api_owner;
  }
  if (!(sq_api_depth && t==Fs && sq_api_owner_num==Fs->task_num)) {
    sq_api_owner=Fs;
    sq_api_owner_num=Fs->task_num;
    sq_api_depth=0;
  }
  sq_api_depth++;
  return SqFpuEnter;
}

U0 SqApiLeave(U16 cw)
{
  SqFpuLeave(cw);
  sq_api_depth--;
}

//---- the public functions. An exception passes through: the catch only tidies up first.

I32 sqlite3_initialize()
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_initialize;
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_shutdown()
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_shutdown;
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_open(U8 *zFilename, Csqlite3 **ppDb)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_open(zFilename,ppDb);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_open_v2(U8 *filename, Csqlite3 **ppDb, I32 flags, U8 *zVfs)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_open_v2(filename,ppDb,flags,zVfs);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_close(Csqlite3 *db)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_close(db);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_close_v2(Csqlite3 *db)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_close_v2(db);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare(db,zSql,nBytes,ppStmt,pzTail);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare_v2(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare_v2(db,zSql,nBytes,ppStmt,pzTail);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_prepare_v3(Csqlite3 *db, U8 *zSql, I32 nBytes, U32 prepFlags, Csqlite3_stmt **ppStmt, U8 **pzTail)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_prepare_v3(db,zSql,nBytes,prepFlags,ppStmt,pzTail);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_step(Csqlite3_stmt *pStmt)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_step(pStmt);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_reset(Csqlite3_stmt *pStmt)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_reset(pStmt);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_finalize(Csqlite3_stmt *pStmt)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_finalize(pStmt);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_exec(Csqlite3 *db, U8 *zSql, I32 (*xCallback)(U8 *p0,I32 p1,U8 **p2,U8 **p3), U8 *pArg, U8 **pzErrMsg)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_exec(db,zSql,xCallback,pArg,pzErrMsg);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_db_release_memory(Csqlite3 *db)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_db_release_memory(db);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_db_cacheflush(Csqlite3 *db)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_db_cacheflush(db);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_table_column_metadata(Csqlite3 *db, U8 *zDbName, U8 *zTableName, U8 *zColumnName, U8 **pzDataType, U8 **pzCollSeq, I32 *pNotNull, I32 *pPrimaryKey, I32 *pAutoinc)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_table_column_metadata(db,zDbName,zTableName,zColumnName,pzDataType,pzCollSeq,pNotNull,pPrimaryKey,pAutoinc);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_file_control(Csqlite3 *db, U8 *zDbName, I32 op, U8 *pArg)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_file_control(db,zDbName,op,pArg);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

Csqlite3_backup *sqlite3_backup_init(Csqlite3 *pDestDb, U8 *zDestDb, Csqlite3 *pSrcDb, U8 *zSrcDb)
{
  U16 cw=SqApiEnter;
  Csqlite3_backup *res;
  try
    res=sqi_sqlite3_backup_init(pDestDb,zDestDb,pSrcDb,zSrcDb);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_backup_step(Csqlite3_backup *p, I32 nPage)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_backup_step(p,nPage);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}

I32 sqlite3_backup_finish(Csqlite3_backup *p)
{
  U16 cw=SqApiEnter;
  I32 res;
  try
    res=sqi_sqlite3_backup_finish(p);
  catch
    SqApiLeave(cw);
  SqApiLeave(cw);
  return res;
}
;;

//ConvMem.HC - for convtest.py only: stand-ins for the memory functions of SQLite's malloc.c,
//which part 1 of the converter doesn't translate yet. Included after MakeSqlite.

U8 *sqlite3Malloc(U64 n)
{
  return MAlloc(n);
}

U8 *sqlite3MallocZero(U64 n)
{
  return CAlloc(n);
}

U8 *sqlite3_malloc64(U64 n)
{
  return MAlloc(n);
}

U8 *sqlite3DbMallocRaw(Csqlite3 *db,U64 n)
{
  no_warn db;
  return MAlloc(n);
}

U8 *sqlite3DbMallocRawNN(Csqlite3 *db,U64 n)
{
  no_warn db;
  return MAlloc(n);
}

I32 sqlite3MallocSize(U8 *p)
{
  return MSize(p);
}

I32 sqlite3DbMallocSize(Csqlite3 *db,U8 *p)
{
  no_warn db;
  return MSize(p);
}

U0 sqlite3_free(U8 *p)
{
  Free(p);
}

U0 sqlite3DbFree(Csqlite3 *db,U8 *p)
{
  no_warn db;
  Free(p);
}

U0 sqlite3BeginBenignMalloc()
{
}

U0 sqlite3EndBenignMalloc()
{
}

Csqlite3_vfs cv_vfs;

Csqlite3_vfs *sqlite3_vfs_find(U8 *zVfs)
{//No file layer yet. The original's debug build asserts that there is one, so give it a dummy
//whose randomness is all zeros: the yardstick, with none, starts from zeros too.
  no_warn zVfs;
  return &cv_vfs;
}

I32 sqlite3OsRandomness(Csqlite3_vfs *pVfs,I32 nByte,U8 *zBufOut)
{
  no_warn pVfs;
  MemSet(zBufOut,0,nByte);
  return 0;
}
;;

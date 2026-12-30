//mem1.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3_mem_methods sqlite3MemSetDefault_defaultMethods;

//Like malloc(), but remember the size of the allocation
//so that we can find it later using sqlite3MemSize().
//For this low-level routine, we are guaranteed that nByte>0 because
//cases of nByte<=0 will be intercepted and dealt with by higher level
//routines.
U8 *sqlite3MemMalloc(I32 nByte)
{
  I64 *p;
  //assert( nByte>0 );
  p = SqMalloc(nByte + 8);
  if (p) {
    p[0] = nByte;
    p++;
  } else {
    sqlite3_log(SQLITE_NOMEM,"failed to allocate %u bytes of memory",nByte);
  }
  return p(U8 *);
}

//Like free() but works for allocations obtained from sqlite3MemMalloc()
//or sqlite3MemRealloc().
//For this low-level routine, we already know that pPrior!=0 since
//cases where pPrior==0 will have been intercepted and dealt with
//by higher-level routines.
U0 sqlite3MemFree(U8 *pPrior)
{
  I64 *p = pPrior(I64 *);
  //assert( pPrior!=0 );
  p--;
  SqFree(p);
}

//Report the allocated size of a prior return from xMalloc()
//or xRealloc().
I32 sqlite3MemSize(U8 *pPrior)
{
  I64 *p;
  //assert( pPrior!=0 );
  p = pPrior(I64 *);
  p--;
  return SqI32(p[0]);
}

//Like realloc().  Resize an allocation previously obtained from
//sqlite3MemMalloc().
//For this low-level interface, we know that pPrior!=0.  Cases where
//pPrior==0 while have been intercepted by higher-level routine and
//redirected to xMalloc.  Similarly, we know that nByte>0 because
//cases where nByte<=0 will have been intercepted by higher-level
//routines and redirected to xFree.
U8 *sqlite3MemRealloc(U8 *pPrior, I32 nByte)
{
  I64 *p = pPrior(I64 *);
  //assert( pPrior!=0 && nByte>0 );
  //assert( nByte==ROUND8(nByte) );  //EV: R-46199-30249
  p--;
  p = SqRealloc(p,nByte + 8);
  if (p) {
    p[0] = nByte;
    p++;
  } else {
    sqlite3_log(SQLITE_NOMEM,"failed memory resize %u to %u bytes",sqlite3MemSize(pPrior),nByte);
  }
  return p(U8 *);
}

//Round up a request size to the next valid allocation size.
I32 sqlite3MemRoundup(I32 n)
{
  return (n + 7) & -8;
}

//Initialize this module.
I32 sqlite3MemInit(U8 *NotUsed)
{
  //  defined(__APPLE__) && !defined(SQLITE_WITHOUT_ZONEMALLOC)
  no_warn NotUsed;
  return SQLITE_OK;
}

//Deinitialize this module.
U0 sqlite3MemShutdown(U8 *NotUsed)
{
  no_warn NotUsed;
  return;
}

//This routine is the only routine in this file with external linkage.
//Populate the low-level memory allocation function pointers in
//sqlite3GlobalConfig.m with pointers to the routines in this file.
U0 sqlite3MemSetDefault()
{
  sqlite3_config(SQLITE_CONFIG_MALLOC,&sqlite3MemSetDefault_defaultMethods);
}
;;

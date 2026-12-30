//malloc.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CMem0Global mem0;

//Attempt to release up to n bytes of non-essential memory currently
//held by SQLite. An example of non-essential memory is memory used to
//cache database pages that are not currently in use.
I32 sqlite3_release_memory(I32 n)
{
  // IMPLEMENTATION-OF: R-34391-24921 The sqlite3_release_memory() routine
  //is a no-op returning zero if SQLite is not compiled with
  //SQLITE_ENABLE_MEMORY_MANAGEMENT.
  no_warn n;
  return 0;
}

//Return the memory allocator mutex. sqlite3_status() needs it.
Csqlite3_mutex *sqlite3MallocMutex()
{
  return mem0.mutex;
}

//Set the soft heap-size limit for the library.  An argument of
//zero disables the limit.  A negative argument is a no-op used to
//obtain the return value.
//The return value is the value of the heap limit just before this
//interface was called.
//If the hard heap limit is enabled, then the soft heap limit cannot
//be disabled nor raised above the hard heap limit.
I64 sqlite3_soft_heap_limit64(I64 n)
{
  I64 sq_t1;
  I64 priorLimit;
  I64 excess;
  I64 nUsed;

  priorLimit = mem0.alarmThreshold;
  if (n < 0) {
    return priorLimit;
  }
  if (mem0.hardLimit > 0 && (n > mem0.hardLimit || n == 0)) {
    n = mem0.hardLimit;
  }
  mem0.alarmThreshold = n;
  nUsed = sqlite3StatusValue(SQLITE_STATUS_MEMORY_USED);
  if (n > 0 && n <= nUsed) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  mem0.nearlyFull = sq_t1;
  excess = sqlite3_memory_used() - n;
  if (excess > 0) {
    sqlite3_release_memory(excess & 0x7fffffff);
  }
  return priorLimit;
}

U0 sqlite3_soft_heap_limit(I32 n)
{
  if (n < 0) {
    n = 0;
  }
  sqlite3_soft_heap_limit64(n);
}

//Set the hard heap-size limit for the library. An argument of zero
//disables the hard heap limit.  A negative argument is a no-op used
//to obtain the return value without affecting the hard heap limit.
//The return value is the value of the hard heap limit just prior to
//calling this interface.
//Setting the hard heap limit will also activate the soft heap limit
//and constrain the soft heap limit to be no more than the hard heap
//limit.
I64 sqlite3_hard_heap_limit64(I64 n)
{
  I64 priorLimit;

  priorLimit = mem0.hardLimit;
  if (n >= 0) {
    mem0.hardLimit = n;
    if (n < mem0.alarmThreshold || mem0.alarmThreshold == 0) {
      mem0.alarmThreshold = n;
    }
  }
  return priorLimit;
}

//Initialize the memory allocation subsystem.
I32 sqlite3MallocInit()
{
  I64 rc;
  if (sqlite3Config.m.xMalloc == 0) {
    sqlite3MemSetDefault();
  }
  mem0.mutex = 8;
  if (sqlite3Config.pPage == 0 || sqlite3Config.szPage < 512 || sqlite3Config.nPage <= 0) {
    sqlite3Config.pPage = 0;
    sqlite3Config.szPage = 0;
  }
  rc = sqlite3Config.m.xInit(sqlite3Config.m.pAppData);
  if (rc != SQLITE_OK) {
    MemSet(&mem0,0,sizeof(CMem0Global));
  }
  return rc;
}

//Return true if the heap is currently under memory pressure - in other
//words if the amount of heap used is close to the limit set by
//sqlite3_soft_heap_limit().
I32 sqlite3HeapNearlyFull()
{
  return mem0.nearlyFull;
}

//Deinitialize the memory allocation subsystem.
U0 sqlite3MallocEnd()
{
  if (sqlite3Config.m.xShutdown) {
    sqlite3Config.m.xShutdown(sqlite3Config.m.pAppData);
  }
  MemSet(&mem0,0,sizeof(CMem0Global));
}

//Return the amount of memory currently checked out.
I64 sqlite3_memory_used()
{
  I64 res;
  I64 mx;
  sqlite3_status64(SQLITE_STATUS_MEMORY_USED,&res,&mx,0);
  return res;
}

//Return the maximum amount of memory that has ever been
//checked out since either the beginning of this process
//or since the most recent reset.
I64 sqlite3_memory_highwater(I32 resetFlag)
{
  I64 res;
  I64 mx;
  sqlite3_status64(SQLITE_STATUS_MEMORY_USED,&res,&mx,resetFlag);
  return mx;
}

//Trigger the alarm
U0 sqlite3MallocAlarm(I32 nByte)
{
  if (mem0.alarmThreshold <= 0) {
    return;
  }
  sqlite3_release_memory(nByte);
}

//Do a memory allocation with statistics and alarms.  Assume the
//lock is already held.
U0 mallocWithAlarm(I32 n, U8 **pp)
{
  U8 *p;
  I64 nFull;
  //assert( sqlite3_mutex_held(mem0.mutex) );
  //assert( n>0 );

  // In Firefox (circa 2017-02-08), xRoundup() is remapped to an internal
  //implementation of malloc_good_size(), which must be called in debug
  //mode and specifically when the DMD "Dark Matter Detector" is enabled
  //or else a crash results.  Hence, do not attempt to optimize out the
  //following xRoundup() call.
  nFull = sqlite3Config.m.xRoundup(n);
  // An xRoundup() result smaller than n, other than 0, is a bug in the
  //custom allocator.  A result of 0 causes the allocation to fail.
  //assert( nFull>=n || nFull==0 );

  sqlite3StatusHighwater(SQLITE_STATUS_MALLOC_SIZE,n);
  if (mem0.alarmThreshold > 0) {
    I64 nUsed = sqlite3StatusValue(SQLITE_STATUS_MEMORY_USED);
    if (nUsed >= mem0.alarmThreshold - nFull) {
      mem0.nearlyFull = 1;
      sqlite3MallocAlarm(nFull);
      if (mem0.hardLimit) {
        nUsed = sqlite3StatusValue(SQLITE_STATUS_MEMORY_USED);
        if (nUsed >= mem0.hardLimit - nFull) {
          *pp = 0;
          return;
        }
      }
    } else {
      mem0.nearlyFull = 0;
    }
  }
  p = sqlite3Config.m.xMalloc(nFull);

  //assert( p==0 || nFull>0 );  //xMalloc(0) must return NULL
  if (p) {
    nFull = sqlite3MallocSize(p);
    sqlite3StatusUp(SQLITE_STATUS_MEMORY_USED,nFull);
    sqlite3StatusUp(SQLITE_STATUS_MALLOC_COUNT,1);
  }
  *pp = p;
}

//Allocate memory.  This routine is like sqlite3_malloc() except that it
//assumes the memory subsystem has already been initialized.
U8 *sqlite3Malloc(U64 n)
{
  U8 *p;
  if (n == 0 || n > SQLITE_MAX_ALLOCATION_SIZE) {
    p = 0;
  } else if (sqlite3Config.bMemstat) {
    mallocWithAlarm(SqI32(n),&p);
  } else {
    p = sqlite3Config.m.xMalloc(SqI32(n));
  }
  //assert( EIGHT_BYTE_ALIGNMENT(p) );  //IMP: R-11148-40995
  return p;
}

//This version of the memory allocation is for use by the application.
//First make sure the memory subsystem is initialized, then do the
//allocation.
U8 *sqlite3_malloc(I32 n)
{
  if (n <= 0) {
    return 0;
  }
  return sqlite3Malloc(n);
}

U8 *sqlite3_malloc64(U64 n)
{
  return sqlite3Malloc(n);
}

//Return the size of a memory allocation previously obtained from
//sqlite3Malloc() or sqlite3_malloc().
I32 sqlite3MallocSize(U8 *p)
{
  //assert( sqlite3MemdebugHasType(p, MEMTYPE_HEAP) );
  return sqlite3Config.m.xSize(p);
}

I32 lookasideMallocSize(Csqlite3 *db, U8 *p)
{
  if (p < db->lookaside.pMiddle) {
    return db->lookaside.szTrue;
  }
  return LOOKASIDE_SMALL;

}

I32 sqlite3DbMallocSize(Csqlite3 *db, U8 *p)
{
  //assert( p!=0 );

  if (db) {
    if (SqU64(SqPtrInt(p)) < SqPtrInt(db->lookaside.pTrueEnd)) {
      if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pMiddle)) {
        //assert( sqlite3_mutex_held(db->mutex) );
        return LOOKASIDE_SMALL;
      }
      if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pStart)) {
        //assert( sqlite3_mutex_held(db->mutex) );
        return db->lookaside.szTrue;
      }
    }
  }
  return sqlite3Config.m.xSize(p);
}

U64 sqlite3_msize(U8 *p)
{
  I64 sq_t1;
  //assert( sqlite3MemdebugNoType(p, (u8)~MEMTYPE_HEAP) );
  //assert( sqlite3MemdebugHasType(p, MEMTYPE_HEAP) );
  if (p) {
    sq_t1 = sqlite3Config.m.xSize(p);
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Free memory previously obtained from sqlite3Malloc().
U0 sqlite3_free(U8 *p)
{
  if (p == 0) {
    return;
  }  //IMP: R-49053-54554
  //assert( sqlite3MemdebugHasType(p, MEMTYPE_HEAP) );
  //assert( sqlite3MemdebugNoType(p, (u8)~MEMTYPE_HEAP) );
  if (sqlite3Config.bMemstat) {
    sqlite3StatusDown(SQLITE_STATUS_MEMORY_USED,sqlite3MallocSize(p));
    sqlite3StatusDown(SQLITE_STATUS_MALLOC_COUNT,1);
    sqlite3Config.m.xFree(p);
  } else {
    sqlite3Config.m.xFree(p);
  }
}

//Add the size of memory allocation "p" to the count in
//*db->pnBytesFreed.
U0 measureAllocationSize(Csqlite3 *db, U8 *p)
{
  *db->pnBytesFreed += sqlite3DbMallocSize(db,p);
}

//Free memory that might be associated with a particular database
//connection.  Calling sqlite3DbFree(D,X) for X==0 is a harmless no-op.
//The sqlite3DbFreeNN(D,X) version requires that X be non-NULL.
U0 sqlite3DbFreeNN(Csqlite3 *db, U8 *p)
{
  //assert( db==0 || sqlite3_mutex_held(db->mutex) );
  //assert( p!=0 );
  if (db) {
    if (SqU64(SqPtrInt(p)) < SqPtrInt(db->lookaside.pEnd)) {
      if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pMiddle)) {
        CLookasideSlot *pBuf = p(CLookasideSlot *);
        //assert( db->pnBytesFreed==0 );

        pBuf->pNext = db->lookaside.pSmallFree;
        db->lookaside.pSmallFree = pBuf;
        return;
      }
      // SQLITE_OMIT_TWOSIZE_LOOKASIDE
      if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pStart)) {
        pBuf = p(CLookasideSlot *);
        //assert( db->pnBytesFreed==0 );

        pBuf->pNext = db->lookaside.pFree;
        db->lookaside.pFree = pBuf;
        return;
      }
    }
    if (db->pnBytesFreed) {
      measureAllocationSize(db,p);
      return;
    }
  }
  //assert( sqlite3MemdebugHasType(p, (MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
  //assert( sqlite3MemdebugNoType(p, (u8)~(MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
  //assert( db!=0 || sqlite3MemdebugNoType(p, MEMTYPE_LOOKASIDE) );
  sqlite3_free(p);
}

U0 sqlite3DbNNFreeNN(Csqlite3 *db, U8 *p)
{
  //assert( db!=0 );
  //assert( sqlite3_mutex_held(db->mutex) );
  //assert( p!=0 );
  if (SqU64(SqPtrInt(p)) < SqPtrInt(db->lookaside.pEnd)) {
    if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pMiddle)) {
      CLookasideSlot *pBuf = p(CLookasideSlot *);
      //assert( db->pnBytesFreed==0 );

      pBuf->pNext = db->lookaside.pSmallFree;
      db->lookaside.pSmallFree = pBuf;
      return;
    }
    // SQLITE_OMIT_TWOSIZE_LOOKASIDE
    if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pStart)) {
      pBuf = p(CLookasideSlot *);
      //assert( db->pnBytesFreed==0 );

      pBuf->pNext = db->lookaside.pFree;
      db->lookaside.pFree = pBuf;
      return;
    }
  }
  if (db->pnBytesFreed) {
    measureAllocationSize(db,p);
    return;
  }
  //assert( sqlite3MemdebugHasType(p, (MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
  //assert( sqlite3MemdebugNoType(p, (u8)~(MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
  sqlite3_free(p);
}

U0 sqlite3DbFree(Csqlite3 *db, U8 *p)
{
  //assert( db==0 || sqlite3_mutex_held(db->mutex) );
  if (p) {
    sqlite3DbFreeNN(db,p);
  }
}

//Change the size of an existing memory allocation
U8 *sqlite3Realloc(U8 *pOld, U64 nBytes)
{
  I64 nOld;
  I64 nNew;
  I64 nDiff;
  U8 *pNew;
  //assert( sqlite3MemdebugHasType(pOld, MEMTYPE_HEAP) );
  //assert( sqlite3MemdebugNoType(pOld, (u8)~MEMTYPE_HEAP) );
  if (pOld == 0) {
    return sqlite3Malloc(nBytes);  //IMP: R-04300-56712
  }
  if (nBytes == 0) {
    sqlite3_free(pOld);  //IMP: R-26507-47431
    return 0;
  }
  if (nBytes > SQLITE_MAX_ALLOCATION_SIZE) {
    return 0;
  }
  nOld = sqlite3MallocSize(pOld);
  // IMPLEMENTATION-OF: R-46199-30249 SQLite guarantees that the second
  //argument to xRealloc is always a value returned by a prior call to
  //xRoundup.
  nNew = sqlite3Config.m.xRoundup(SqI32(nBytes));
  // A result of 0 from xRoundup() causes the allocation to fail.
  //assert( nNew>=(int)nBytes || nNew==0 );
  if (nOld == nNew) {
    pNew = pOld;
  } else if (sqlite3Config.bMemstat) {
    I64 nUsed;
    sqlite3StatusHighwater(SQLITE_STATUS_MALLOC_SIZE,SqI32(nBytes));
    nDiff = nNew - nOld;
    if (nDiff > 0 &&
        (nUsed = sqlite3StatusValue(SQLITE_STATUS_MEMORY_USED)) >= mem0.alarmThreshold - nDiff) {
      sqlite3MallocAlarm(nDiff);
      if (mem0.hardLimit > 0 && nUsed >= mem0.hardLimit - nDiff) {
        return 0;
      }
    }
    pNew = sqlite3Config.m.xRealloc(pOld,nNew);

    //assert( pNew==0 || nNew>0 );  //xRealloc(p,0) must return NULL
    if (pNew) {
      nNew = sqlite3MallocSize(pNew);
      sqlite3StatusUp(SQLITE_STATUS_MEMORY_USED,nNew - nOld);
    }
  } else {
    pNew = sqlite3Config.m.xRealloc(pOld,nNew);
    //assert( pNew==0 || nNew>0 );  //xRealloc(p,0) must return NULL
  }
  //assert( EIGHT_BYTE_ALIGNMENT(pNew) );  //IMP: R-11148-40995
  return pNew;
}

//The public interface to sqlite3Realloc.  Make sure that the memory
//subsystem is initialized prior to invoking sqliteRealloc.
U8 *sqlite3_realloc(U8 *pOld, I32 n)
{
  if (n < 0) {
    n = 0;
  }  //IMP: R-26507-47431
  return sqlite3Realloc(pOld,n);
}

U8 *sqlite3_realloc64(U8 *pOld, U64 n)
{
  return sqlite3Realloc(pOld,n);
}

//Allocate and zero memory.
U8 *sqlite3MallocZero(U64 n)
{
  U8 *p = sqlite3Malloc(n);
  if (p) {
    MemSet(p,0,n);
  }
  return p;
}

//Allocate and zero memory.  If the allocation fails, make
//the mallocFailed flag in the connection pointer.
U8 *sqlite3DbMallocZero(Csqlite3 *db, U64 n)
{
  U8 *p;
  p = sqlite3DbMallocRaw(db,n);
  if (p) {
    MemSet(p,0,n);
  }
  return p;
}

// Finish the work of sqlite3DbMallocRawNN for the unusual and
//slower case when the allocation cannot be fulfilled using lookaside.
U8 *dbMallocRawFinish(Csqlite3 *db, U64 n)
{
  U8 *p;
  //assert( db!=0 );
  p = sqlite3Malloc(n);
  if (!p) {
    sqlite3OomFault(db);
  }
  return p;
}

//Allocate memory, either lookaside (if possible) or heap.
//If the allocation fails, set the mallocFailed flag in
//the connection pointer.
//If db!=0 and db->mallocFailed is true (indicating a prior malloc
//failure on the same database connection) then always return 0.
//Hence for a particular database connection, once malloc starts
//failing, it fails consistently until mallocFailed is reset.
//This is an important assumption.  There are many places in the
//code that do things like this:
//        int *a = (int*)sqlite3DbMallocRaw(db, 100);
//        int *b = (int*)sqlite3DbMallocRaw(db, 200);
//        if( b ) a[10] = 9;
//In other words, if a subsequent malloc (ex: "b") worked, it is assumed
//that all prior mallocs (ex: "a") worked too.
//The sqlite3MallocRawNN() variant guarantees that the "db" parameter is
//not a NULL pointer.
U8 *sqlite3DbMallocRaw(Csqlite3 *db, U64 n)
{
  U8 *p;
  if (db) {
    return sqlite3DbMallocRawNN(db,n);
  }
  p = sqlite3Malloc(n);
  return p;
}

U8 *sqlite3DbMallocRawNN(Csqlite3 *db, U64 n)
{
  //assert( db!=0 );
  //assert( sqlite3_mutex_held(db->mutex) );
  //assert( db->pnBytesFreed==0 );
  if (db->mallocFailed) {
    return 0;
  }
  return dbMallocRawFinish(db,n);
}

//Resize the block of memory pointed to by p to n bytes. If the
//resize fails, set the mallocFailed flag in the connection object.
U8 *sqlite3DbRealloc(Csqlite3 *db, U8 *p, U64 n)
{
  //assert( db!=0 );
  if (p == 0) {
    return sqlite3DbMallocRawNN(db,n);
  }
  //assert( sqlite3_mutex_held(db->mutex) );
  if (SqU64(SqPtrInt(p)) < SqPtrInt(db->lookaside.pEnd)) {
    if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pMiddle)) {
      if (n <= LOOKASIDE_SMALL) {
        return p;
      }
    } else if (SqU64(SqPtrInt(p)) >= SqPtrInt(db->lookaside.pStart)) {
      if (n <= db->lookaside.szTrue) {
        return p;
      }
    }
  }
  return dbReallocFinish(db,p,n);
}

U8 *dbReallocFinish(Csqlite3 *db, U8 *p, U64 n)
{
  U8 *pNew = 0;
  //assert( db!=0 );
  //assert( p!=0 );
  if (db->mallocFailed == 0) {
    if (0) {
      pNew = sqlite3DbMallocRawNN(db,n);
      if (pNew) {
        MemCpy(pNew,p,lookasideMallocSize(db,p));
        sqlite3DbFree(db,p);
      }
    } else {
      //assert( sqlite3MemdebugHasType(p, (MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
      //assert( sqlite3MemdebugNoType(p, (u8)~(MEMTYPE_LOOKASIDE|MEMTYPE_HEAP)) );
      pNew = sqlite3Realloc(p,n);
      if (!pNew) {
        sqlite3OomFault(db);
      }
    }
  }
  return pNew;
}

//Attempt to reallocate p.  If the reallocation fails, then free p
//and set the mallocFailed flag in the database connection.
U8 *sqlite3DbReallocOrFree(Csqlite3 *db, U8 *p, U64 n)
{
  U8 *pNew;
  pNew = sqlite3DbRealloc(db,p,n);
  if (!pNew) {
    sqlite3DbFree(db,p);
  }
  return pNew;
}

//Make a copy of a string in memory obtained from sqliteMalloc(). These
//functions call sqlite3MallocRaw() directly instead of sqliteMalloc(). This
//is because when memory debugging is turned on, these two functions are
//called via macros that record the current file and line number in the
//ThreadData structure.
U8 *sqlite3DbStrDup(Csqlite3 *db, U8 *z)
{
  U8 *zNew;
  U64 n;
  if (z == 0) {
    return 0;
  }
  n = SqStrLen(z) + 1;
  zNew = sqlite3DbMallocRaw(db,n);
  if (zNew) {
    MemCpy(zNew,z,n);
  }
  return zNew;
}

U8 *sqlite3DbStrNDup(Csqlite3 *db, U8 *z, U64 n)
{
  U8 *zNew;
  //assert( db!=0 );
  //assert( z!=0 || n==0 );
  //assert( (n&0x7fffffff)==n );
  if (z) {
    zNew = sqlite3DbMallocRawNN(db,n + 1);
  } else {
    zNew = 0;
  }
  if (zNew) {
    MemCpy(zNew,z,n);
    zNew[n] = 0;
  }
  return zNew;
}

//The text between zStart and zEnd represents a phrase within a larger
//SQL statement.  Make a copy of this phrase in space obtained form
//sqlite3DbMalloc().  Omit leading and trailing whitespace.
U8 *sqlite3DbSpanDup(Csqlite3 *db, U8 *zStart, U8 *zEnd)
{
  I64 n;

  while (sqlite3CtypeMap[zStart[0]] & 1) {
    zStart++;
  }
  n = SqI32(zEnd - zStart);
  while (sqlite3CtypeMap[zStart[n - 1]] & 1) {
    n--;
  }
  return sqlite3DbStrNDup(db,zStart,n);
}

//Free any prior content in *pz and replace it with a copy of zNew.
U0 sqlite3SetString(U8 **pz, Csqlite3 *db, U8 *zNew)
{
  U8 *z = sqlite3DbStrDup(db,zNew);
  sqlite3DbFree(db,*pz);
  *pz = z;
}

//Call this routine to record the fact that an OOM (out-of-memory) error
//has happened.  This routine will set db->mallocFailed, and also
//temporarily disable the lookaside memory allocator and interrupt
//any running VDBEs.
//Always return a NULL pointer so that this routine can be invoked using
//     return sqlite3OomFault(db);
//and thereby avoid unnecessary stack frame allocations for the overwhelmingly
//common case where no OOM occurs.
U8 *sqlite3OomFault(Csqlite3 *db)
{
  if (db->mallocFailed == 0 && db->bBenignMalloc == 0) {
    db->mallocFailed = 1;
    if (db->nVdbeExec > 0) {
      db->u1.isInterrupted = 1;
    }
    db->lookaside.bDisable++;
    db->lookaside.sz = DisableLookaside;
    if (db->pParse) {
      CParse *pParse;
      sqlite3ErrorMsg(db->pParse,"out of memory");
      db->pParse->rc = SQLITE_NOMEM_BKPT;
      for (pParse = db->pParse->pOuterParse; pParse; pParse = pParse->pOuterParse) {
        pParse->nErr++;
        pParse->rc = SQLITE_NOMEM;
      }
    }
  }
  return 0;
}

//This routine reactivates the memory allocator and clears the
//db->mallocFailed flag as necessary.
//The memory allocator is not restarted if there are running
//VDBEs.
U0 sqlite3OomClear(Csqlite3 *db)
{
  I64 sq_t1;
  if (db->mallocFailed && db->nVdbeExec == 0) {
    db->mallocFailed = 0;
    db->u1.isInterrupted = 0;
    //assert( db->lookaside.bDisable>0 );
    db->lookaside.bDisable--;
    if (db->lookaside.bDisable) {
      sq_t1 = EnableLookaside;
    } else {
      sq_t1 = db->lookaside.szTrue;
    }
    db->lookaside.sz = sq_t1;
  }
}

//Take actions at the end of an API call to deal with error codes.
I32 apiHandleError(Csqlite3 *db, I32 rc)
{
  if (db->mallocFailed || rc == SQLITE_IOERR_NOMEM) {
    sqlite3OomClear(db);
    sqlite3Error(db,SQLITE_NOMEM);
    return SQLITE_NOMEM_BKPT;
  }
  return rc & db->errMask;
}

//This function must be called before exiting any API function (i.e.
//returning control to the user) that has called sqlite3_malloc or
//sqlite3_realloc.
//The returned value is normally a copy of the second argument to this
//function. However, if a malloc() failure has occurred since the previous
//invocation SQLITE_NOMEM is returned instead.
//If an OOM as occurred, then the connection error-code (the value
//returned by sqlite3_errcode()) is set to SQLITE_NOMEM.
I32 sqlite3ApiExit(Csqlite3 *db, I32 rc)
{
  // If the db handle must hold the connection handle mutex here.
  //Otherwise the read (and possible write) of db->mallocFailed
  //is unsafe, as is the call to sqlite3Error().
  //assert( db!=0 );
  //assert( sqlite3_mutex_held(db->mutex) );
  if (db->mallocFailed || rc) {
    return apiHandleError(db,rc);
  }
  return 0;
}
;;

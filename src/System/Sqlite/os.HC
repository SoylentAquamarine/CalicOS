//os.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3_vfs *vfsList;

//The following routines are convenience wrappers around methods
//of the sqlite3_file object.  This is mostly just syntactic sugar. All
//of this would be completely automatic if SQLite were coded using
//C++ instead of plain old C.
U0 sqlite3OsClose(Csqlite3_file *pId)
{
  if (pId->pMethods) {
    pId->pMethods->xClose(pId);
    pId->pMethods = 0;
  }
}

I32 sqlite3OsRead(Csqlite3_file *id, U8 *pBuf, I32 amt, I64 offset_)
{
  return id->pMethods->xRead(id,pBuf,amt,offset_);
}

I32 sqlite3OsWrite(Csqlite3_file *id, U8 *pBuf, I32 amt, I64 offset_)
{
  return id->pMethods->xWrite(id,pBuf,amt,offset_);
}

I32 sqlite3OsTruncate(Csqlite3_file *id, I64 size)
{
  return id->pMethods->xTruncate(id,size);
}

I32 sqlite3OsSync(Csqlite3_file *id, I32 flags)
{
  if (flags) {
    return id->pMethods->xSync(id,flags);
  }
  return SQLITE_OK;
}

I32 sqlite3OsFileSize(Csqlite3_file *id, I64 *pSize)
{
  return id->pMethods->xFileSize(id,pSize);
}

I32 sqlite3OsLock(Csqlite3_file *id, I32 lockType)
{
  //assert( lockType>=SQLITE_LOCK_SHARED && lockType<=SQLITE_LOCK_EXCLUSIVE );
  return id->pMethods->xLock(id,lockType);
}

I32 sqlite3OsUnlock(Csqlite3_file *id, I32 lockType)
{
  //assert( lockType==SQLITE_LOCK_NONE || lockType==SQLITE_LOCK_SHARED );
  return id->pMethods->xUnlock(id,lockType);
}

I32 sqlite3OsCheckReservedLock(Csqlite3_file *id, I32 *pResOut)
{
  return id->pMethods->xCheckReservedLock(id,pResOut);
}

//Use sqlite3OsFileControl() when we are doing something that might fail
//and we need to know about the failures.  Use sqlite3OsFileControlHint()
//when simply tossing information over the wall to the VFS and we do not
//really care if the VFS receives and understands the information since it
//is only a hint and can be safely ignored.  The sqlite3OsFileControlHint()
//routine has no return value since the return value would be meaningless.
I32 sqlite3OsFileControl(Csqlite3_file *id, I32 op, U8 *pArg)
{
  if (id->pMethods == 0) {
    return SQLITE_NOTFOUND;
  }

  return id->pMethods->xFileControl(id,op,pArg);
}

U0 sqlite3OsFileControlHint(Csqlite3_file *id, I32 op, U8 *pArg)
{
  if (id->pMethods) {
    id->pMethods->xFileControl(id,op,pArg);
  }
}

I32 sqlite3OsSectorSize(Csqlite3_file *id)
{
  I32 (*xSectorSize)(Csqlite3_file *p0);
  xSectorSize = id->pMethods->xSectorSize;
  if (xSectorSize) {
    return xSectorSize(id);
  }
  return SQLITE_DEFAULT_SECTOR_SIZE;
}

I32 sqlite3OsDeviceCharacteristics(Csqlite3_file *id)
{
  if (id->pMethods == 0) {
    return 0;
  }
  return id->pMethods->xDeviceCharacteristics(id);
}

// No-op stubs to use when memory-mapped I/O is disabled
I32 sqlite3OsFetch(Csqlite3_file *id, I64 iOff, I32 iAmt, U8 **pp)
{
  *pp = 0;
  no_warn id,iOff,iAmt;
  return SQLITE_OK;
}

I32 sqlite3OsUnfetch(Csqlite3_file *id, I64 iOff, U8 *p)
{
  no_warn id,iOff,p;
  return SQLITE_OK;
}

//The next group of routines are convenience wrappers around the
//VFS methods.
I32 sqlite3OsOpen(Csqlite3_vfs *pVfs, U8 *zPath, Csqlite3_file *pFile, I32 flags, I32 *pFlagsOut)
{
  I64 rc;
  // 0x87f7f is a mask of SQLITE_OPEN_ flags that are valid to be passed
  //down into the VFS layer.  Some SQLITE_OPEN_ flags (for example,
  //SQLITE_OPEN_FULLMUTEX or SQLITE_OPEN_SHAREDCACHE) are blocked before
  //reaching the VFS.
  //assert( zPath || (flags & SQLITE_OPEN_EXCLUSIVE) );
  rc = pVfs->xOpen(pVfs,zPath,pFile,flags & 0x1087f7f,pFlagsOut);
  //assert( rc==SQLITE_OK || pFile->pMethods==0 );
  return rc;
}

I32 sqlite3OsDelete(Csqlite3_vfs *pVfs, U8 *zPath, I32 dirSync)
{
  I64 rc;
  //assert( dirSync==0 || dirSync==1 );
  if (pVfs->xDelete != 0) {
    rc = pVfs->xDelete(pVfs,zPath,dirSync);
  } else {
    rc = SQLITE_OK;
  }
  //assert( rc==SQLITE_OK || (rc & 0xFF)==SQLITE_IOERR );
  return rc;
}

I32 sqlite3OsAccess(Csqlite3_vfs *pVfs, U8 *zPath, I32 flags, I32 *pResOut)
{
  return pVfs->xAccess(pVfs,zPath,flags,pResOut);
}

I32 sqlite3OsFullPathname(Csqlite3_vfs *pVfs, U8 *zPath, I32 nPathOut, U8 *zPathOut)
{
  zPathOut[0] = 0;
  return pVfs->xFullPathname(pVfs,zPath,nPathOut,zPathOut);
}

I32 sqlite3OsRandomness(Csqlite3_vfs *pVfs, I32 nByte, U8 *zBufOut)
{
  if (sqlite3Config.iPrngSeed) {
    MemSet(zBufOut,0,nByte);
    if (nByte > 4) {
      nByte = 4;
    }
    MemCpy(zBufOut,&sqlite3Config.iPrngSeed,nByte);
    return SQLITE_OK;
  } else {
    return pVfs->xRandomness(pVfs,nByte,zBufOut);
  }

}

I32 sqlite3OsSleep(Csqlite3_vfs *pVfs, I32 nMicro)
{
  return pVfs->xSleep(pVfs,nMicro);
}

I32 sqlite3OsGetLastError(Csqlite3_vfs *pVfs)
{
  if (pVfs->xGetLastError) {
    return pVfs->xGetLastError(pVfs,0,0);
  }
  return 0;
}

I32 sqlite3OsCurrentTimeInt64(Csqlite3_vfs *pVfs, I64 *pTimeOut)
{
  I64 rc;
  // IMPLEMENTATION-OF: R-49045-42493 SQLite will use the xCurrentTimeInt64()
  //method to get the current date and time if that method is available
  //(if iVersion is 2 or greater and the function pointer is not NULL) and
  //will fall back to xCurrentTime() if xCurrentTimeInt64() is
  //unavailable.
  if (pVfs->iVersion >= 2 && pVfs->xCurrentTimeInt64) {
    rc = pVfs->xCurrentTimeInt64(pVfs,pTimeOut);
  } else {
    F64 r;
    rc = pVfs->xCurrentTime(pVfs,&r);
    *pTimeOut = sqlite3RealToI64(r*86400000.0);
  }
  return rc;
}

I32 sqlite3OsOpenMalloc(Csqlite3_vfs *pVfs, U8 *zFile, Csqlite3_file **ppFile, I32 flags,
    I32 *pOutFlags)
{
  I64 rc;
  Csqlite3_file *pFile;
  pFile = sqlite3MallocZero(pVfs->szOsFile)(Csqlite3_file *);
  if (pFile) {
    rc = sqlite3OsOpen(pVfs,zFile,pFile,flags,pOutFlags);
    if (rc != SQLITE_OK) {
      sqlite3_free(pFile);
      *ppFile = 0;
    } else {
      *ppFile = pFile;
    }
  } else {
    *ppFile = 0;
    rc = SQLITE_NOMEM_BKPT;
  }
  //assert( *ppFile!=0 || rc!=SQLITE_OK );
  return rc;
}

U0 sqlite3OsCloseFree(Csqlite3_file *pFile)
{
  //assert( pFile );
  sqlite3OsClose(pFile);
  sqlite3_free(pFile);
}

//This function is a wrapper around the OS specific implementation of
//sqlite3_os_init(). The purpose of the wrapper is to provide the
//ability to simulate a malloc failure, so that the handling of an
//error in sqlite3_os_init() by the upper layers can be tested.
I32 sqlite3OsInit()
{
  U8 *p = sqlite3_malloc(10);
  if (p == 0) {
    return SQLITE_NOMEM_BKPT;
  }
  sqlite3_free(p);
  return sqlite3_os_init();
}

//Locate a VFS by name.  If no name is given, simply return the
//first VFS on the list.
Csqlite3_vfs *sqlite3_vfs_find(U8 *zVfs)
{
  Csqlite3_vfs *pVfs = 0;

  for (pVfs = vfsList; pVfs; pVfs = pVfs->pNext) {
    if (zVfs == 0) {
      break;
    }
    if (SqStrCmp(zVfs,pVfs->zName) == 0) {
      break;
    }
  }
  return pVfs;
}

//Unlink a VFS from the linked list
U0 vfsUnlink(Csqlite3_vfs *pVfs)
{
  //assert( sqlite3_mutex_held(sqlite3MutexAlloc(SQLITE_MUTEX_STATIC_MAIN)) );
  if (pVfs == 0) {
    // No-op
  } else if (vfsList == pVfs) {
    vfsList = pVfs->pNext;
  } else if (vfsList) {
    Csqlite3_vfs *p = vfsList;
    while (p->pNext && p->pNext != pVfs) {
      p = p->pNext;
    }
    if (p->pNext == pVfs) {
      p->pNext = pVfs->pNext;
    }
  }
}

//Register a VFS with the system.  It is harmless to register the same
//VFS multiple times.  The new VFS becomes the default if makeDflt is
//true.
I32 sqlite3_vfs_register(Csqlite3_vfs *pVfs, I32 makeDflt)
{
  vfsUnlink(pVfs);
  if (makeDflt || vfsList == 0) {
    pVfs->pNext = vfsList;
    vfsList = pVfs;
  } else {
    pVfs->pNext = vfsList->pNext;
    vfsList->pNext = pVfs;
  }
  //assert(vfsList);
  return SQLITE_OK;
}

//Unregister a VFS so that it is no longer accessible.
I32 sqlite3_vfs_unregister(Csqlite3_vfs *pVfs)
{
  vfsUnlink(pVfs);
  return SQLITE_OK;
}
;;

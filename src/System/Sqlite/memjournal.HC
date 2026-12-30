//memjournal.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3_io_methods MemJournalMethods;

//Read data from the in-memory journal file.  This is the implementation
//of the sqlite3_vfs.xRead method.
I32 memjrnlRead(Csqlite3_file *pJfd, U8 *zBuf, I32 iAmt, I64 iOfst)
{
  I64 sq_t1;
  CMemJournal *p = pJfd(CMemJournal *);
  U8 *zOut = zBuf;
  I64 nRead = iAmt;
  I64 iChunkOffset;
  CFileChunk *pChunk;

  if (iAmt + iOfst > p->endpoint.iOffset) {
    return SQLITE_IOERR_SHORT_READ;
  }
  //assert( p->readpoint.iOffset==0 || p->readpoint.pChunk!=0 );
  if (p->readpoint.iOffset != iOfst || iOfst == 0) {
    I64 iOff = 0;
    for (pChunk = p->pFirst; pChunk && iOff + p->nChunkSize <= iOfst; pChunk = pChunk->pNext) {
      iOff += p->nChunkSize;
    }
  } else {
    pChunk = p->readpoint.pChunk;
    //assert( pChunk!=0 );
  }

  iChunkOffset = SqI32(iOfst%p->nChunkSize);
  do {
    I64 iSpace = p->nChunkSize - iChunkOffset;
    I64 nCopy;
    if (nRead < p->nChunkSize - iChunkOffset) {
      sq_t1 = nRead;
    } else {
      sq_t1 = p->nChunkSize - iChunkOffset;
    }
    nCopy = sq_t1;
    MemCpy(zOut,pChunk->zChunk + iChunkOffset,nCopy);
    zOut += nCopy;
    nRead -= iSpace;
    iChunkOffset = 0;
  } while (nRead >= 0 && (pChunk = pChunk->pNext) != 0 && nRead > 0);
  if (pChunk) {
    p->readpoint.iOffset = iOfst + iAmt;
  } else {
    p->readpoint.iOffset = 0;
  }
  p->readpoint.pChunk = pChunk;

  return SQLITE_OK;
}

//Free the list of FileChunk structures headed at MemJournal.pFirst.
U0 memjrnlFreeChunks(CFileChunk *pFirst)
{
  CFileChunk *pIter;
  CFileChunk *pNext;
  for (pIter = pFirst; pIter; pIter = pNext) {
    pNext = pIter->pNext;
    sqlite3_free(pIter);
  }
}

//Flush the contents of memory to a real file on disk.
I32 memjrnlCreateFile(CMemJournal *p)
{
  I64 rc;
  Csqlite3_file *pReal = p(Csqlite3_file *);
  CMemJournal copy;
  MemCpy(&copy,p,sizeof(CMemJournal));

  MemSet(p,0,sizeof(CMemJournal));
  rc = sqlite3OsOpen(copy.pVfs,copy.zJournal,pReal,copy.flags,0);
  if (rc == SQLITE_OK) {
    I64 nChunk = copy.nChunkSize;
    I64 iOff = 0;
    CFileChunk *pIter;
    for (pIter = copy.pFirst; pIter; pIter = pIter->pNext) {
      if (iOff + nChunk > copy.endpoint.iOffset) {
        nChunk = SqI32(copy.endpoint.iOffset - iOff);
      }
      rc = sqlite3OsWrite(pReal,pIter->zChunk,nChunk,iOff);
      if (rc) {
        break;
      }
      iOff += nChunk;
    }
    if (rc == SQLITE_OK) {
      // No error has occurred. Free the in-memory buffers.
      memjrnlFreeChunks(copy.pFirst);
    }
  }
  if (rc != SQLITE_OK) {
    // If an error occurred while creating or writing to the file, restore
    //the original before returning. This way, SQLite uses the in-memory
    //journal data to roll back changes made to the internal page-cache
    //before this function was called.
    sqlite3OsClose(pReal);
    MemCpy(p,&copy,sizeof(CMemJournal));
  }
  return rc;
}

//Write data to the file.
I32 memjrnlWrite(Csqlite3_file *pJfd, U8 *zBuf, I32 iAmt, I64 iOfst)
{
  I64 sq_t1;
  CMemJournal *p = pJfd(CMemJournal *);
  I64 nWrite = iAmt;
  U8 *zWrite = zBuf;

  // If the file should be created now, create it and write the new data
  //into the file on disk.
  if (p->nSpill > 0 && iAmt + iOfst > p->nSpill) {
    I64 rc = memjrnlCreateFile(p);
    if (rc == SQLITE_OK) {
      rc = sqlite3OsWrite(pJfd,zBuf,iAmt,iOfst);
    }
    return rc;
  } else {
    // If the contents of this write should be stored in memory
    // An in-memory journal file should only ever be appended to. Random
    //access writes are not required. The only exception to this is when
    //the in-memory journal is being used by a connection using the
    //atomic-write optimization. In this case the first 28 bytes of the
    //journal file may be written as part of committing the transaction.
    //assert( iOfst<=p->endpoint.iOffset );
    if (iOfst > 0 && iOfst != p->endpoint.iOffset) {
      memjrnlTruncate(pJfd,iOfst);
    }
    if (iOfst == 0 && p->pFirst) {
      //assert( p->nChunkSize>iAmt );
      MemCpy(p->pFirst->zChunk,zBuf,iAmt);
    } else {
      while (nWrite > 0) {
        CFileChunk *pChunk = p->endpoint.pChunk;
        I64 iChunkOffset = SqI32(p->endpoint.iOffset%p->nChunkSize);
        I64 iSpace;
        if (nWrite < p->nChunkSize - iChunkOffset) {
          sq_t1 = nWrite;
        } else {
          sq_t1 = p->nChunkSize - iChunkOffset;
        }
        iSpace = sq_t1;

        //assert( pChunk!=0 || iChunkOffset==0 );
        if (iChunkOffset == 0) {
          // New chunk is required to extend the file.
          CFileChunk *pNew = sqlite3_malloc(SqI32(sizeof(CFileChunk) + (p->nChunkSize - 8)));
          if (!pNew) {
            return SQLITE_IOERR_NOMEM_BKPT;
          }
          pNew->pNext = 0;
          if (pChunk) {
            //assert( p->pFirst );
            pChunk->pNext = pNew;
          } else {
            //assert( !p->pFirst );
            p->pFirst = pNew;
          }
          pChunk = p->endpoint.pChunk = pNew;
        }

        //assert( pChunk!=0 );
        MemCpy(pChunk->zChunk + iChunkOffset,zWrite,iSpace);
        zWrite += iSpace;
        nWrite -= iSpace;
        p->endpoint.iOffset += iSpace;
      }
    }
  }

  return SQLITE_OK;
}

//Truncate the in-memory file.
I32 memjrnlTruncate(Csqlite3_file *pJfd, I64 size)
{
  CMemJournal *p = pJfd(CMemJournal *);
  //assert( p->endpoint.pChunk==0 || p->endpoint.pChunk->pNext==0 );
  if (size < p->endpoint.iOffset) {
    CFileChunk *pIter = 0;
    if (size == 0) {
      memjrnlFreeChunks(p->pFirst);
      p->pFirst = 0;
    } else {
      I64 iOff = p->nChunkSize;
      for (pIter = p->pFirst; pIter && iOff < size; pIter = pIter->pNext) {
        iOff += p->nChunkSize;
      }
      if (pIter) {
        memjrnlFreeChunks(pIter->pNext);
        pIter->pNext = 0;
      }
    }

    p->endpoint.pChunk = pIter;
    p->endpoint.iOffset = size;
    p->readpoint.pChunk = 0;
    p->readpoint.iOffset = 0;
  }
  return SQLITE_OK;
}

//Close the file.
I32 memjrnlClose(Csqlite3_file *pJfd)
{
  CMemJournal *p = pJfd(CMemJournal *);
  memjrnlFreeChunks(p->pFirst);
  return SQLITE_OK;
}

//Sync the file.
//If the real file has been created, call its xSync method. Otherwise,
//syncing an in-memory journal is a no-op.
I32 memjrnlSync(Csqlite3_file *pJfd, I32 flags)
{
  no_warn pJfd,flags;
  return SQLITE_OK;
}

//Query the size of the file in bytes.
I32 memjrnlFileSize(Csqlite3_file *pJfd, I64 *pSize)
{
  CMemJournal *p = pJfd(CMemJournal *);
  *pSize = p->endpoint.iOffset;
  return SQLITE_OK;
}

//Open a journal file.
//The behaviour of the journal file depends on the value of parameter
//nSpill. If nSpill is 0, then the journal file is always create and
//accessed using the underlying VFS. If nSpill is less than zero, then
//all content is always stored in main-memory. Finally, if nSpill is a
//positive value, then the journal file is initially created in-memory
//but may be flushed to disk later on. In this case the journal file is
//flushed to disk either when it grows larger than nSpill bytes in size,
//or when sqlite3JournalCreate() is called.
I32 sqlite3JournalOpen(Csqlite3_vfs *pVfs, U8 *zName, Csqlite3_file *pJfd, I32 flags, I32 nSpill)
{
  CMemJournal *p = pJfd(CMemJournal *);

  //assert( zName || nSpill<0 || (flags & SQLITE_OPEN_EXCLUSIVE) );

  // Zero the file-handle object. If nSpill was passed zero, initialize
  //it using the sqlite3OsOpen() function of the underlying VFS. In this
  //case none of the code in this module is executed as a result of calls
  //made on the journal file-handle.
  MemSet(p,0,sizeof(CMemJournal));
  if (nSpill == 0) {
    return sqlite3OsOpen(pVfs,zName,pJfd,flags,0);
  }

  if (nSpill > 0) {
    p->nChunkSize = nSpill;
  } else {
    p->nChunkSize = 8 + MEMJOURNAL_DFLT_FILECHUNKSIZE - sizeof(CFileChunk);
    //assert( MEMJOURNAL_DFLT_FILECHUNKSIZE==fileChunkSize(p->nChunkSize) );
  }

  pJfd->pMethods = &MemJournalMethods;
  p->nSpill = nSpill;
  p->flags = flags;
  p->zJournal = zName;
  p->pVfs = pVfs;
  return SQLITE_OK;
}

//Open an in-memory journal file.
U0 sqlite3MemJournalOpen(Csqlite3_file *pJfd)
{
  sqlite3JournalOpen(0,0,pJfd,0,-1);
}

//The file-handle passed as the only argument is open on a journal file.
//Return true if this "journal file" is currently stored in heap memory,
//or false otherwise.
I32 sqlite3JournalIsInMemory(Csqlite3_file *p)
{
  return p->pMethods == &MemJournalMethods;
}

//Return the number of bytes required to store a JournalFile that uses vfs
//pVfs to create the underlying on-disk files.
I32 sqlite3JournalSize(Csqlite3_vfs *pVfs)
{
  if (pVfs->szOsFile > sizeof(CMemJournal)) {
    return pVfs->szOsFile;
  }
  return sizeof(CMemJournal);
}
;;

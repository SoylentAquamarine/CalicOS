//pager.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 aJournalMagic[8]=
{
 0xd9,0xd5,0x05,0xf9,0x20,0xa1,0x63,0xd7};
U8 sqlite3PagerFilename_zFake[8]=
{
 0,0,0,0,0,0,0,0};
U8 syncJournal_zerobyte;
U8 zeroJournalHdr_zeroHdr[28]=
{
 0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0,0};

//Return true if page pgno can be read directly from the database file
//by the b-tree layer. This is the case if:
//  (1)  the database file is open
//  (2)  the VFS for the database is able to do unaligned sub-page reads
//  (3)  there are no dirty pages in the cache, and
//  (4)  the desired page is not currently in the wal file.
I32 sqlite3PagerDirectReadOk(CPager *pPager, U32 pgno)
{
  //assert( pPager!=0 );
  //assert( pPager->fd!=0 );
  if (pPager->fd->pMethods == 0) {
    return 0;
  }  //Case (1)
  if (sqlite3PCacheIsDirty(pPager->pPCache)) {
    return 0;
  }  //Failed (3)

  //assert( pPager->fd->pMethods->xDeviceCharacteristics!=0 );
  if ((pPager->fd->pMethods->xDeviceCharacteristics(pPager->fd) & SQLITE_IOCAP_SUBPAGE_READ) == 0) {
    return 0;  //Case (2)
  }
  no_warn pgno;
  return 1;
}

//Set the Pager.xGet method for the appropriate routine used to fetch
//content from the pager.
U0 setGetterMethod(CPager *pPager)
{
  if (pPager->errCode) {
    pPager->xGet = sq_fn_getPageError;

    // SQLITE_MAX_MMAP_SIZE>0
  } else {
    pPager->xGet = sq_fn_getPageNormal;
  }
}

//Return true if it is necessary to write page *pPg into the sub-journal.
//A page needs to be written into the sub-journal if there exists one
//or more open savepoints for which:
//  * The page-number is less than or equal to PagerSavepoint.nOrig, and
//  * The bit corresponding to the page-number is not set in
//    PagerSavepoint.pInSavepoint.
I32 subjRequiresPage(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  CPagerSavepoint *p;
  I64 pgno = pPg->pgno;
  I64 i;
  for (i = 0; i < pPager->nSavepoint; i++) {
    p = &pPager->aSavepoint[i];
    if (p->nOrig >= pgno && 0 == sqlite3BitvecTestNotNull(p->pInSavepoint,pgno)) {
      for (i = i + 1; i < pPager->nSavepoint; i++) {
        pPager->aSavepoint[i].bTruncateOnRelease = 0;
      }
      return 1;
    }
  }
  return 0;
}

//Read a 32-bit integer from the given file descriptor.  Store the integer
//that is read in *pRes.  Return SQLITE_OK if everything worked, or an
//error code is something goes wrong.
//All values are stored on disk as big-endian.
I32 read32bits(Csqlite3_file *fd, I64 offset_, U32 *pRes)
{
  U8 ac[4];
  I64 rc = sqlite3OsRead(fd,ac,4,offset_);
  if (rc == SQLITE_OK) {
    *pRes = sqlite3Get4byte(ac);
  }
  return rc;
}

//Write a 32-bit integer into the given file descriptor.  Return SQLITE_OK
//on success or an error code is something goes wrong.
I32 write32bits(Csqlite3_file *fd, I64 offset_, U32 val)
{
  U8 ac[4];
  sqlite3Put4byte(ac,val);
  return sqlite3OsWrite(fd,ac,4,offset_);
}

//Unlock the database file to level eLock, which must be either NO_LOCK
//or SHARED_LOCK. Regardless of whether or not the call to xUnlock()
//succeeds, set the Pager.eLock variable to match the (attempted) new lock.
//Except, if Pager.eLock is set to UNKNOWN_LOCK when this function is
//called, do not modify it. See the comment above the #define of
//UNKNOWN_LOCK for an explanation of this.
I32 pagerUnlockDb(CPager *pPager, I32 eLock)
{
  I64 rc = SQLITE_OK;

  //assert( !pPager->exclusiveMode || pPager->eLock==eLock );
  //assert( eLock==NO_LOCK || eLock==SHARED_LOCK );
  //assert( eLock!=NO_LOCK || pagerUseWal(pPager)==0 );
  if (pPager->fd->pMethods != 0) {
    //assert( pPager->eLock>=eLock );
    if (pPager->noLock) {
      rc = SQLITE_OK;
    } else {
      rc = sqlite3OsUnlock(pPager->fd,eLock);
    }
    if (pPager->eLock != UNKNOWN_LOCK) {
      pPager->eLock = eLock & 0xFF;
    }
  }
  pPager->changeCountDone = pPager->tempFile;  //ticket fb3b3024ea238d5c
  return rc;
}

//Lock the database file to level eLock, which must be either SHARED_LOCK,
//RESERVED_LOCK or EXCLUSIVE_LOCK. If the caller is successful, set the
//Pager.eLock variable to the new locking state.
//Except, if Pager.eLock is set to UNKNOWN_LOCK when this function is
//called, do not modify it unless the new locking state is EXCLUSIVE_LOCK.
//See the comment above the #define of UNKNOWN_LOCK for an explanation
//of this.
I32 pagerLockDb(CPager *pPager, I32 eLock)
{
  I64 rc = SQLITE_OK;

  //assert( eLock==SHARED_LOCK || eLock==RESERVED_LOCK || eLock==EXCLUSIVE_LOCK );
  if ((pPager->eLock | 0) < eLock || pPager->eLock == UNKNOWN_LOCK) {
    if (pPager->noLock) {
      rc = SQLITE_OK;
    } else {
      rc = sqlite3OsLock(pPager->fd,eLock);
    }
    if (rc == SQLITE_OK && (pPager->eLock != UNKNOWN_LOCK || eLock == EXCLUSIVE_LOCK)) {
      pPager->eLock = eLock & 0xFF;
    }
  }
  return rc;
}

//This function determines whether or not the atomic-write or
//atomic-batch-write optimizations can be used with this pager. The
//atomic-write optimization can be used if:
// (a) the value returned by OsDeviceCharacteristics() indicates that
//     a database page may be written atomically, and
// (b) the value returned by OsSectorSize() is less than or equal
//     to the page size.
//If it can be used, then the value returned is the size of the journal
//file when it contains rollback data for exactly one page.
//The atomic-batch-write optimization can be used if OsDeviceCharacteristics()
//returns a value with the SQLITE_IOCAP_BATCH_ATOMIC bit set. -1 is
//returned in this case.
//If neither optimization can be used, 0 is returned.
I32 jrnlBufferSize(CPager *pPager)
{
  //assert( !MEMDB );

  no_warn pPager;
  return 0;
}

//Free a buffer allocated by the readSuperJournal() function.
U0 freeSuperJournal(U8 *zSuper)
{
  if (zSuper) {
    sqlite3_free(&zSuper[-4]);
  }
}

//Check if zSuper is a valid super-journal name. There are two valid
//formats:
//  + The 3rd and 4th last bytes of the filename are ".9", and the
//    following 2 bytes are hex digits. This is a file created in 8.3
//    filenames mode.
//  + The 3rd last byte of the filename is "9" and the filename
//    contains the string "-mj" starting at the 12th last byte.
//    All bytes following the "-mj" are hex digits.
//If the filename matches either of these patterns, return non-zero.
//Otherwise, return zero.
I32 pagerIsSuperJrnlName(U8 *zSuper)
{
  I64 nSuper = sqlite3Strlen30(zSuper);
  I64 ii;

  if (nSuper < 12) {
    return 0;
  }
  if (SqMemCmp(&zSuper[nSuper - 12],"-mj",3)) {
    return 0;
  }
  if (zSuper[nSuper - 3] != '9') {
    return 0;
  }
  for (ii = nSuper - 9; ii < nSuper; ii++) {
    if ((sqlite3CtypeMap[zSuper[ii]] & 8) == 0) {
      return 0;
    }
  }
  return 1;
}

//Parameter pJrnl is a file-handle open on a journal file. This function
//attempts to read a super-journal file name from the end of the journal
//file. If successful, it sets output parameter (*pzSuper) to point to a
//buffer containing the super-journal name as a nul-terminated string.
//The caller is responsible for freeing the buffer using freeSuperJournal().
//Refer to comments above writeSuperJournal() for the format used to store
//a super-journal file name at the end of a journal file.
//Parameter nSuper is passed the maximum allowable size of the super journal
//name in bytes. If the super-journal name in the journal is longer than
//nSuper bytes (including a nul-terminator), then this is handled as if no
//super-journal name were present in the journal.
//If there is no super-journal name at the end of pJrnl, (*pzSuper) is
//set to 0 and SQLITE_OK is returned. Or, if an error occurs while reading
//the super-journal name, an SQLite error code is returned and (*pzSuper)
//is set to 0.
I32 readSuperJournal(Csqlite3_file *pJrnl, U64 nSuper, U8 **pzSuper)
{
  I64 rc;  //Return code
  U32 len;  //Length in bytes of super-journal name
  I64 szJ;  //Total size in bytes of journal file pJrnl
  U32 cksum;  //MJ checksum value read from journal
  U32 noreg cksum2;  //Alternative checksum, with signed bytes
  U8 aMagic[8];  //A buffer to hold the magic header
  U8 *zOut = 0;

  *pzSuper = 0;
  if (SQLITE_OK != (rc = sqlite3OsFileSize(pJrnl,&szJ)) || szJ < 16 ||
      SQLITE_OK != (rc = read32bits(pJrnl,szJ - 16,&len)) || len >= nSuper || (len | 0) > szJ - 16 ||
          len == 0 || SQLITE_OK != (rc = read32bits(pJrnl,szJ - 12,&cksum)) ||
              SQLITE_OK != (rc = sqlite3OsRead(pJrnl,aMagic,8,szJ - 8))) {
    return rc;
  }

  zOut = sqlite3MallocZero((((4 + len) & 0xFFFFFFFF) + 2) & 0xFFFFFFFF);
  if (!zOut) {
    if (SqMemCmp(aMagic,aJournalMagic,8)) {
      rc = SQLITE_OK;
    } else {
      rc = SQLITE_NOMEM_BKPT;
    }
  } else {
    zOut = &zOut[4];
    if (SQLITE_OK == (rc = sqlite3OsRead(pJrnl,zOut,SqI32(len),szJ - 16 - len))) {
      U32 noreg u;  //Unsigned loop counter
      // See if the checksum matches the super-journal name.  Older
      //versions summed the bytes as the native "char" type, which is
      //signed on some platforms and unsigned on others.  Accept either
      //interpretation so that a journal written on one kind of platform
      //can be recovered on the other.
      cksum2 = cksum;
      for (u = 0; u < len; u++) {
        cksum -= zOut[u];
        cksum2 -= zOut(I8 *)[u];
      }
      if (cksum2 == 0) {
        cksum = 0;
      }
    }
    if (rc != SQLITE_OK || !pagerIsSuperJrnlName(zOut) || cksum || SqMemCmp(aMagic,aJournalMagic,
        8) != 0) {
      // Bad magic number
      // If any validity checks fail, that means the super-journal filename
      //is corrupted, so rollback.  Return SQLITE_K and a NULL super-journal
      //name
      freeSuperJournal(zOut);
      zOut = 0;
    }
  }

  *pzSuper = zOut;
  return rc;
}

//Return the offset of the sector boundary at or immediately
//following the value in pPager->journalOff, assuming a sector
//size of pPager->sectorSize bytes.
//i.e for a sector size of 512:
//  Pager.journalOff          Return value
//  ---------------------------------------
//  0                         0
//  512                       512
//  100                       512
//  2000                      2048
I64 journalHdrOffset(CPager *pPager)
{
  I64 offset_ = 0;
  I64 c = pPager->journalOff;
  if (c) {
    offset_ = ((c - 1)/pPager->sectorSize + 1)*pPager->sectorSize;
  }
  //assert( offset%JOURNAL_HDR_SZ(pPager)==0 );
  //assert( offset>=c );
  //assert( (offset-c)<JOURNAL_HDR_SZ(pPager) );
  return offset_;
}

//The journal file must be open when this function is called.
//This function is a no-op if the journal file has not been written to
//within the current transaction (i.e. if Pager.journalOff==0).
//If doTruncate is non-zero or the Pager.journalSizeLimit variable is
//set to 0, then truncate the journal file to zero bytes in size. Otherwise,
//zero the 28-byte header at the start of the journal file. In either case,
//if the pager is not in no-sync mode, sync the journal file immediately
//after writing or truncating it.
//If Pager.journalSizeLimit is set to a positive, non-zero value, and
//following the truncation or zeroing described above the size of the
//journal file in bytes is larger than this value, then truncate the
//journal file to Pager.journalSizeLimit bytes. The journal file does
//not need to be synced following this operation.
//If an IO error occurs, abandon processing and return the IO error code.
//Otherwise, return SQLITE_OK.
I32 zeroJournalHdr(CPager *pPager, I32 doTruncate)
{
  I64 rc = SQLITE_OK;  //Return code
  //assert( isOpen(pPager->jfd) );
  //assert( !sqlite3JournalIsInMemory(pPager->jfd) );
  if (pPager->journalOff) {
    I64 iLimit = pPager->journalSizeLimit;  //Local cache of jsl

    if (doTruncate || iLimit == 0) {
      rc = sqlite3OsTruncate(pPager->jfd,0);
    } else {
      rc = sqlite3OsWrite(pPager->jfd,zeroJournalHdr_zeroHdr,28,0);
    }
    if (rc == SQLITE_OK && !pPager->noSync) {
      rc = sqlite3OsSync(pPager->jfd,SQLITE_SYNC_DATAONLY | pPager->syncFlags);
    }

    // At this point the transaction is committed but the write lock
    //is still held on the file. If there is a size limit configured for
    //the persistent journal and the journal file currently consumes more
    //space than that limit allows for, truncate it now. There is no need
    //to sync the file following this operation.
    if (rc == SQLITE_OK && iLimit > 0) {
      I64 sz;
      rc = sqlite3OsFileSize(pPager->jfd,&sz);
      if (rc == SQLITE_OK && sz > iLimit) {
        rc = sqlite3OsTruncate(pPager->jfd,iLimit);
      }
    }
  }
  return rc;
}

//The journal file must be open when this routine is called. A journal
//header (JOURNAL_HDR_SZ bytes) is written into the journal file at the
//current location.
//The format for the journal header is as follows:
//- 8 bytes: Magic identifying journal format.
//- 4 bytes: Number of records in journal, or -1 no-sync mode is on.
//- 4 bytes: Random number used for page hash.
//- 4 bytes: Initial database page count.
//- 4 bytes: Sector size used by the process that wrote this journal.
//- 4 bytes: Database page size.
//Followed by (JOURNAL_HDR_SZ - 28) bytes of unused space.
I32 writeJournalHdr(CPager *pPager)
{
  I64 rc = SQLITE_OK;  //Return code
  U8 *zHeader = pPager->pTmpSpace;  //Temporary space used to build header
  I64 nHeader = pPager->pageSize & 0xFFFFFFFF;  //Size of buffer pointed to by zHeader
  U32 noreg nWrite;  //Bytes of header sector written
  I64 ii;  //Loop counter

  //assert( isOpen(pPager->jfd) );  //Journal file must be open.

  if (nHeader > pPager->sectorSize) {
    nHeader = pPager->sectorSize;
  }

  // If there are active savepoints and any of them were created
  //since the most recent journal header was written, update the
  //PagerSavepoint.iHdrOffset fields now.
  for (ii = 0; ii < pPager->nSavepoint; ii++) {
    if (pPager->aSavepoint[ii].iHdrOffset == 0) {
      pPager->aSavepoint[ii].iHdrOffset = pPager->journalOff;
    }
  }

  pPager->journalHdr = pPager->journalOff = journalHdrOffset(pPager);

  //Write the nRec Field - the number of page records that follow this
  //journal header. Normally, zero is written to this value at this time.
  //After the records are added to the journal (and the journal synced,
  //if in full-sync mode), the zero is overwritten with the true number
  //of records (see syncJournal()).

  //A faster alternative is to write 0xFFFFFFFF to the nRec field. When
  //reading the journal this value tells SQLite to assume that the
  //rest of the journal file contains valid page records. This assumption
  //is dangerous, as if a failure occurred whilst writing to the journal
  //file it may contain some garbage data. There are two scenarios
  //where this risk can be ignored:

  //  * When the pager is in no-sync mode. Corruption can follow a
  //    power failure in this case anyway.

  //  * When the SQLITE_IOCAP_SAFE_APPEND flag is set. This guarantees
  //    that garbage data is never appended to the journal file.
  //assert( isOpen(pPager->fd) || pPager->noSync );
  if (pPager->noSync || pPager->journalMode == PAGER_JOURNALMODE_MEMORY ||
      (sqlite3OsDeviceCharacteristics(pPager->fd) & SQLITE_IOCAP_SAFE_APPEND)) {
    MemCpy(zHeader,aJournalMagic,8);
    sqlite3Put4byte(&zHeader[8],0xFFFFFFFF);
  } else {
    MemSet(zHeader,0,8 + 4);
  }

  // The random check-hash initializer
  if (pPager->journalMode != PAGER_JOURNALMODE_MEMORY) {
    sqlite3_randomness(4,&pPager->cksumInit);
  }

  sqlite3Put4byte(&zHeader[8 + 4],pPager->cksumInit);

  // The initial database size
  sqlite3Put4byte(&zHeader[8 + 8],pPager->dbOrigSize);
  // The assumed sector size for this process
  sqlite3Put4byte(&zHeader[8 + 12],pPager->sectorSize);

  // The page size
  sqlite3Put4byte(&zHeader[8 + 16],pPager->pageSize & 0xFFFFFFFF);

  // Initializing the tail of the buffer is not necessary.  Everything
  //works find if the following memset() is omitted.  But initializing
  //the memory prevents valgrind from complaining, so we are willing to
  //take the performance hit.
  MemSet(&zHeader[8 + 20],0,nHeader - (8 + 20));

  // In theory, it is only necessary to write the 28 bytes that the
  //journal header consumes to the journal file here. Then increment the
  //Pager.journalOff variable by JOURNAL_HDR_SZ so that the next
  //record is written to the following sector (leaving a gap in the file
  //that will be implicitly filled in by the OS).

  //However it has been discovered that on some systems this pattern can
  //be significantly slower than contiguously writing data to the file,
  //even if that means explicitly writing data to the block of
  //(JOURNAL_HDR_SZ - 28) bytes that will not be used. So that is what
  //is done.

  //The loop is required here in case the sector-size is larger than the
  //database page size. Since the zHeader buffer is only Pager.pageSize
  //bytes in size, more than one call to sqlite3OsWrite() may be required
  //to populate the entire journal header sector.
  for (nWrite = 0; rc == SQLITE_OK && nWrite < pPager->sectorSize; nWrite += nHeader) {
    rc = sqlite3OsWrite(pPager->jfd,zHeader,SqI32(nHeader),pPager->journalOff);
    //assert( pPager->journalHdr <= pPager->journalOff );
    pPager->journalOff += nHeader;
  }

  return rc;
}

//The journal file must be open when this is called. A journal header file
//(JOURNAL_HDR_SZ bytes) is read from the current location in the journal
//file. The current location in the journal file is given by
//pPager->journalOff. See comments above function writeJournalHdr() for
//a description of the journal header format.
//If the header is read successfully, *pNRec is set to the number of
//page records following this header and *pDbSize is set to the size of the
//database before the transaction began, in pages. Also, pPager->cksumInit
//is set to the value read from the journal header. SQLITE_OK is returned
//in this case.
//If the journal header file appears to be corrupted, SQLITE_DONE is
//returned and *pNRec and *PDbSize are undefined.  If JOURNAL_HDR_SZ bytes
//cannot be read from the journal file an error code is returned.
I32 readJournalHdr(CPager *pPager, I32 isHot, I64 journalSize, U32 *pNRec, U32 *pDbSize)
{
  I64 rc;  //Return code
  U8 aMagic[8];  //A buffer to hold the magic header
  I64 iHdrOff;  //Offset of journal header being read

  //assert( isOpen(pPager->jfd) );  //Journal file must be open.

  // Advance Pager.journalOff to the start of the next sector. If the
  //journal file is too small for there to be a header stored at this
  //point, return SQLITE_DONE.
  pPager->journalOff = journalHdrOffset(pPager);
  if (pPager->journalOff + pPager->sectorSize > journalSize) {
    return SQLITE_DONE;
  }
  iHdrOff = pPager->journalOff;

  // Read in the first 8 bytes of the journal header. If they do not match
  //the  magic string found at the start of each journal header, return
  //SQLITE_DONE. If an IO error occurs, return an error code. Otherwise,
  //proceed.
  if (isHot || iHdrOff != pPager->journalHdr) {
    rc = sqlite3OsRead(pPager->jfd,aMagic,8,iHdrOff);
    if (rc) {
      return rc;
    }
    if (SqMemCmp(aMagic,aJournalMagic,8) != 0) {
      return SQLITE_DONE;
    }
  }

  // Read the first three 32-bit fields of the journal header: The nRec
  //field, the checksum-initializer and the database size at the start
  //of the transaction. Return an error code if anything goes wrong.
  if (SQLITE_OK != (rc = read32bits(pPager->jfd,iHdrOff + 8,pNRec)) ||
      SQLITE_OK != (rc = read32bits(pPager->jfd,iHdrOff + 12,&pPager->cksumInit)) ||
          SQLITE_OK != (rc = read32bits(pPager->jfd,iHdrOff + 16,pDbSize))) {
    return rc;
  }

  if (pPager->journalOff == 0) {
    U32 iPageSize;  //Page-size field of journal header
    U32 iSectorSize;  //Sector-size field of journal header

    // Read the page-size and sector-size journal header fields.
    if (SQLITE_OK != (rc = read32bits(pPager->jfd,iHdrOff + 20,&iSectorSize)) ||
        SQLITE_OK != (rc = read32bits(pPager->jfd,iHdrOff + 24,&iPageSize))) {
      return rc;
    }

    // Versions of SQLite prior to 3.5.8 set the page-size field of the
    //journal header to zero. In this case, assume that the Pager.pageSize
    //variable is already set to the correct page size.
    if (iPageSize == 0) {
      iPageSize = pPager->pageSize;
    }

    // Check that the values read from the page-size and sector-size fields
    //are within range. To be 'in range', both values need to be a power
    //of two greater than or equal to 512 or 32, and not greater than their
    //respective compile time maximum limits.
    if (iPageSize < 512 || iSectorSize < 32 || iPageSize > SQLITE_MAX_PAGE_SIZE ||
        iSectorSize > MAX_SECTOR_SIZE || ((iPageSize - 1) & 0xFFFFFFFF & iPageSize) != 0 ||
            ((iSectorSize - 1) & 0xFFFFFFFF & iSectorSize) != 0) {
      // If the either the page-size or sector-size in the journal-header is
      //invalid, then the process that wrote the journal-header must have
      //crashed before the header was synced. In this case stop reading
      //the journal file here.
      return SQLITE_DONE;
    }

    // Update the page-size to match the value read from the journal.
    //Use a testcase() macro to make sure that malloc failure within
    //PagerSetPagesize() is tested.
    rc = sqlite3PagerSetPagesize(pPager,&iPageSize,-1);

    // Update the assumed sector-size to match the value used by
    //the process that created this journal. If this journal was
    //created by a process other than this one, then this routine
    //is being called from within pager_playback(). The local value
    //of Pager.sectorSize is restored at the end of that routine.
    pPager->sectorSize = iSectorSize;
  }

  pPager->journalOff += pPager->sectorSize;
  return rc;
}

//Write the supplied super-journal name into the journal file for pager
//pPager at the current location. The super-journal name must be the last
//thing written to a journal file. If the pager is in full-sync mode, the
//journal file descriptor is advanced to the next sector boundary before
//anything is written. The format is:
//  + 4 bytes: PAGER_SJ_PGNO.
//  + N bytes: super-journal filename in utf-8.
//  + 4 bytes: N (length of super-journal name in bytes, no nul-terminator).
//  + 4 bytes: super-journal name checksum.
//  + 8 bytes: aJournalMagic[].
//The super-journal page checksum is the sum of the bytes in the super-journal
//name, where each byte is interpreted as a native "char".  Because "char"
//is signed on some platforms and unsigned on others, readSuperJournal()
//accepts a checksum computed either way.
//If zSuper is a NULL pointer (occurs for a single database transaction),
//this call is a no-op.  It is also a no-op for a TEMP database, whose
//journal has no name and so is never listed in the super-journal.
I32 writeSuperJournal(CPager *pPager, U8 *zSuper)
{
  I64 rc;  //Return code
  I64 nSuper;  //Length of string zSuper
  I64 iHdrOff;  //Offset of header in journal file
  I64 jrnlSize;  //Size of journal file on disk
  U32 noreg cksum = 0;  //Checksum of string zSuper

  //assert( pPager->setSuper==0 );
  //assert( !pagerUseWal(pPager) );
  //assert( zSuper==0 || pagerIsSuperJrnlName(zSuper) );

  if (pPager->zJournal == 0 || zSuper == 0 || pPager->journalMode == PAGER_JOURNALMODE_MEMORY ||
      !(pPager->jfd->pMethods != 0)) {
    return SQLITE_OK;
  }
  pPager->setSuper = 1;
  //assert( pPager->journalHdr <= pPager->journalOff );

  // Calculate the length in bytes and the checksum of zSuper
  for (nSuper = 0; zSuper[nSuper]; nSuper++) {
    cksum += zSuper[nSuper];
  }

  // If in full-sync mode, advance to the next disk sector before writing
  //the super-journal name. This is in case the previous page written to
  //the journal has already been synced.
  if (pPager->fullSync) {
    pPager->journalOff = journalHdrOffset(pPager);
  }
  iHdrOff = pPager->journalOff;

  // Write the super-journal data to the end of the journal file. If
  //an error occurs, return the error code to the caller.
  if (0 != (rc = write32bits(pPager->jfd,iHdrOff,pPager->lckPgno)) ||
      0 != (rc = sqlite3OsWrite(pPager->jfd,zSuper,nSuper,iHdrOff + 4)) ||
          0 != (rc = write32bits(pPager->jfd,iHdrOff + 4 + nSuper,nSuper & 0xFFFFFFFF)) ||
              0 != (rc = write32bits(pPager->jfd,iHdrOff + 4 + nSuper + 4,cksum)) ||
                  0 != (rc = sqlite3OsWrite(pPager->jfd,aJournalMagic,8,
                      iHdrOff + 4 + nSuper + 8))) {
    return rc;
  }
  pPager->journalOff += nSuper + 20;

  // If the pager is in persistent-journal mode, then the physical
  //journal-file may extend past the end of the super-journal name
  //and 8 bytes of magic data just written to the file. This is
  //dangerous because the code to rollback a hot-journal file
  //will not be able to find the super-journal name to determine
  //whether or not the journal is hot.

  //Easiest thing to do in this scenario is to truncate the journal
  //file to the required size.
  if (SQLITE_OK == (rc = sqlite3OsFileSize(pPager->jfd,&jrnlSize)) &&
      jrnlSize > pPager->journalOff) {
    rc = sqlite3OsTruncate(pPager->jfd,pPager->journalOff);
  }
  return rc;
}

//Discard the entire contents of the in-memory page-cache.
U0 pager_reset(CPager *pPager)
{
  pPager->iDataVersion++;
  sqlite3BackupRestart(pPager->pBackup);
  sqlite3PcacheClear(pPager->pPCache);
}

//Return the pPager->iDataVersion value
U32 sqlite3PagerDataVersion(CPager *pPager)
{
  return pPager->iDataVersion;
}

//Free all structures in the Pager.aSavepoint[] array and set both
//Pager.aSavepoint and Pager.nSavepoint to zero. Close the sub-journal
//if it is open and the pager is not in exclusive mode.
U0 releaseAllSavepoints(CPager *pPager)
{
  I64 ii;  //Iterator for looping through Pager.aSavepoint
  for (ii = 0; ii < pPager->nSavepoint; ii++) {
    sqlite3BitvecDestroy(pPager->aSavepoint[ii].pInSavepoint);
  }
  if (!pPager->exclusiveMode || sqlite3JournalIsInMemory(pPager->sjfd)) {
    sqlite3OsClose(pPager->sjfd);
  }
  sqlite3_free(pPager->aSavepoint);
  pPager->aSavepoint = 0;
  pPager->nSavepoint = 0;
  pPager->nSubRec = 0;
}

//Set the bit number pgno in the PagerSavepoint.pInSavepoint
//bitvecs of all open savepoints. Return SQLITE_OK if successful
//or SQLITE_NOMEM if a malloc failure occurs.
I32 addToSavepointBitvecs(CPager *pPager, U32 pgno)
{
  I64 ii;  //Loop counter
  I64 rc = SQLITE_OK;  //Result code

  for (ii = 0; ii < pPager->nSavepoint; ii++) {
    CPagerSavepoint *p = &pPager->aSavepoint[ii];
    if (pgno <= p->nOrig) {
      rc |= sqlite3BitvecSet(p->pInSavepoint,pgno);
      //assert( rc==SQLITE_OK || rc==SQLITE_NOMEM );
    }
  }
  return rc;
}

//This function is a no-op if the pager is in exclusive mode and not
//in the ERROR state. Otherwise, it switches the pager to PAGER_OPEN
//state.
//If the pager is not in exclusive-access mode, the database file is
//completely unlocked. If the file is unlocked and the file-system does
//not exhibit the UNDELETABLE_WHEN_OPEN property, the journal file is
//closed (if it is open).
//If the pager is in ERROR state when this function is called, the
//contents of the pager cache are discarded before switching back to
//the OPEN state. Regardless of whether the pager is in exclusive-mode
//or not, any journal file left in the file-system will be treated
//as a hot-journal and rolled back the next time a read-transaction
//is opened (by this or by any other connection).
U0 pager_unlock(CPager *pPager)
{
  I64 sq_t1;
  I64 sq_t2;

  //assert( pPager->eState==PAGER_READER
  //       || pPager->eState==PAGER_OPEN
  //       || pPager->eState==PAGER_ERROR
  //  );

  sqlite3BitvecDestroy(pPager->pInJournal);
  pPager->pInJournal = 0;
  releaseAllSavepoints(pPager);

  if (0) {
    //assert( !isOpen(pPager->jfd) );
    if (pPager->eState == PAGER_ERROR) {
      // If an IO error occurs in wal.c while attempting to wrap the wal file,
      //then the Wal object may be holding a write-lock but no read-lock.
      //This call ensures that the write-lock is dropped as well. We cannot
      //have sqlite3WalEndReadTransaction() drop the write-lock, as it once
      //did, because this would break "BEGIN EXCLUSIVE" handling for
      //SQLITE_ENABLE_SETLK_TIMEOUT builds.
    }
    pPager->eState = PAGER_OPEN;
  } else if (!pPager->exclusiveMode) {
    I64 rc;  //Error code returned by pagerUnlockDb()
    I64 iDc;
    if (pPager->fd->pMethods != 0) {
      sq_t1 = sqlite3OsDeviceCharacteristics(pPager->fd);
    } else {
      sq_t1 = 0;
    }
    iDc = sq_t1;

    // If the operating system support deletion of open files, then
    //close the journal file when dropping the database lock.  Otherwise
    //another connection with journal_mode=delete might delete the file
    //out from under us.
    //assert( (PAGER_JOURNALMODE_MEMORY   & 5)!=1 );
    //assert( (PAGER_JOURNALMODE_OFF      & 5)!=1 );
    //assert( (PAGER_JOURNALMODE_WAL      & 5)!=1 );
    //assert( (PAGER_JOURNALMODE_DELETE   & 5)!=1 );
    //assert( (PAGER_JOURNALMODE_TRUNCATE & 5)==1 );
    //assert( (PAGER_JOURNALMODE_PERSIST  & 5)==1 );
    if (0 == (iDc & SQLITE_IOCAP_UNDELETABLE_WHEN_OPEN) || 1 != (pPager->journalMode & 5)) {
      sqlite3OsClose(pPager->jfd);
    }

    // If the pager is in the ERROR state and the call to unlock the database
    //file fails, set the current lock to UNKNOWN_LOCK. See the comment
    //above the #define for UNKNOWN_LOCK for an explanation of why this
    //is necessary.
    rc = pagerUnlockDb(pPager,NO_LOCK);
    if (rc != SQLITE_OK && pPager->eState == PAGER_ERROR) {
      pPager->eLock = UNKNOWN_LOCK;
    }

    // The pager state may be changed from PAGER_ERROR to PAGER_OPEN here
    //without clearing the error code. This is intentional - the error
    //code is cleared and the cache reset in the block below.
    //assert( pPager->errCode || pPager->eState!=PAGER_ERROR );
    pPager->eState = PAGER_OPEN;
  }

  // If Pager.errCode is set, the contents of the pager cache cannot be
  //trusted. Now that there are no outstanding references to the pager,
  //it can safely move back to PAGER_OPEN state. This happens in both
  //normal and exclusive-locking mode.
  //assert( pPager->errCode==SQLITE_OK || !MEMDB );
  if (pPager->errCode) {
    if (pPager->tempFile == 0) {
      pager_reset(pPager);
      pPager->changeCountDone = 0;
      pPager->eState = PAGER_OPEN;
    } else {
      if (pPager->jfd->pMethods != 0) {
        sq_t2 = PAGER_OPEN;
      } else {
        sq_t2 = PAGER_READER;
      }
      pPager->eState = sq_t2;
    }
    if (0) {
      sqlite3OsUnfetch(pPager->fd,0,0);
    }
    pPager->errCode = SQLITE_OK;
    setGetterMethod(pPager);
  }

  pPager->journalOff = 0;
  pPager->journalHdr = 0;
  pPager->setSuper = 0;
}

//This function is called whenever an IOERR or FULL error that requires
//the pager to transition into the ERROR state may have occurred.
//The first argument is a pointer to the pager structure, the second
//the error-code about to be returned by a pager API function. The
//value returned is a copy of the second argument to this function.
//If the second argument is SQLITE_FULL, SQLITE_IOERR or one of the
//IOERR sub-codes, the pager enters the ERROR state and the error code
//is stored in Pager.errCode. While the pager remains in the ERROR state,
//all major API calls on the Pager will immediately return Pager.errCode.
//The ERROR state indicates that the contents of the pager-cache
//cannot be trusted. This state can be cleared by completely discarding
//the contents of the pager-cache. If a transaction was active when
//the persistent error occurred, then the rollback journal may need
//to be replayed to restore the contents of the database file (as if
//it were a hot-journal).
I32 pager_error(CPager *pPager, I32 rc)
{
  I64 rc2 = rc & 0xff;
  //assert( rc==SQLITE_OK || !MEMDB );
  //assert(
  //       pPager->errCode==SQLITE_FULL ||
  //       pPager->errCode==SQLITE_OK ||
  //       (pPager->errCode & 0xff)==SQLITE_IOERR
  //  );
  if (rc2 == SQLITE_FULL || rc2 == SQLITE_IOERR) {
    pPager->errCode = rc;
    pPager->eState = PAGER_ERROR;
    setGetterMethod(pPager);
  }
  return rc;
}

//The write transaction open on pPager is being committed (bCommit==1)
//or rolled back (bCommit==0).
//Return TRUE if and only if all dirty pages should be flushed to disk.
//Rules:
//  *  For non-TEMP databases, always sync to disk.  This is necessary
//     for transactions to be durable.
//  *  Sync TEMP database only on a COMMIT (not a ROLLBACK) when the backing
//     file has been created already (via a spill on pagerStress()) and
//     when the number of dirty pages in memory exceeds 25% of the total
//     cache size.
//  *  Never sync a TEMP database if the current transaction has not
//     modified the database (eState<PAGER_WRITER_CACHEMOD). In this case
//     sqlite3PagerCommitPhaseOne() returns early without flushing any
//     dirty pages left over from earlier transactions, so they must not
//     be marked as clean by pager_end_transaction().
I32 pagerFlushOnCommit(CPager *pPager, I32 bCommit)
{
  if (pPager->tempFile == 0) {
    return 1;
  }
  if (!bCommit) {
    return 0;
  }
  if (!(pPager->fd->pMethods != 0)) {
    return 0;
  }
  if (pPager->eState < PAGER_WRITER_CACHEMOD) {
    return 0;
  }
  return sqlite3PCachePercentDirty(pPager->pPCache) >= 25;
}

//This routine ends a transaction. A transaction is usually ended by
//either a COMMIT or a ROLLBACK operation. This routine may be called
//after rollback of a hot-journal, or if an error occurs while opening
//the journal file or writing the very first journal-header of a
//database transaction.
//This routine is never called in PAGER_ERROR state. If it is called
//in PAGER_OPEN or PAGER_READER state and the lock held is less
//exclusive than a RESERVED lock, it is a no-op.
//Otherwise, any active savepoints are released.
//If the journal file is open, then it is "finalized". Once a journal
//file has been finalized it is not possible to use it to roll back a
//transaction. Nor will it be considered to be a hot-journal by this
//or any other database connection. Exactly how a journal is finalized
//depends on whether or not the pager is running in exclusive mode and
//the current journal-mode (Pager.journalMode value), as follows:
//  journalMode==MEMORY
//    Journal file descriptor is simply closed. This destroys an
//    in-memory journal.
//  journalMode==TRUNCATE
//    Journal file is truncated to zero bytes in size.
//  journalMode==PERSIST
//    The first 28 bytes of the journal file are zeroed. This invalidates
//    the first journal header in the file, and hence the entire journal
//    file. An invalid journal file cannot be rolled back.
//  journalMode==DELETE
//    The journal file is closed and deleted using sqlite3OsDelete().
//    If the pager is running in exclusive mode, this method of finalizing
//    the journal file is never used. Instead, if the journalMode is
//    DELETE and the pager is in exclusive mode, the method described under
//    journalMode==PERSIST is used instead.
//After the journal is finalized, the pager moves to PAGER_READER state.
//If running in non-exclusive rollback mode, the lock on the file is
//downgraded to a SHARED_LOCK.
//SQLITE_OK is returned if no error occurs. If an error occurs during
//any of the IO operations to finalize the journal file or unlock the
//database then the IO error code is returned to the user. If the
//operation to finalize the journal file fails, then the code still
//tries to unlock the database file if not in exclusive mode. If the
//unlock operation fails as well, then the first error code related
//to the first error encountered (the journal finalization one) is
//returned.
I32 pager_end_transaction(CPager *pPager, I32 hasSuper, I32 bCommit)
{
  I64 sq_t1;
  I64 rc = SQLITE_OK;  //Error code from journal finalization operation
  I64 rc2 = SQLITE_OK;  //Error code from db file unlock operation

  // Do nothing if the pager does not have an open write transaction
  //or at least a RESERVED lock. This function may be called when there
  //is no write-transaction active but a RESERVED or greater lock is
  //held under two circumstances:

  //  1. After a successful hot-journal rollback, it is called with
  //     eState==PAGER_NONE and eLock==EXCLUSIVE_LOCK.

  //  2. If a connection with locking_mode=exclusive holding an EXCLUSIVE
  //     lock switches back to locking_mode=normal and then executes a
  //     read-transaction, this function is called with eState==PAGER_READER
  //     and eLock==EXCLUSIVE_LOCK when the read-transaction is closed.
  //assert( assert_pager_state(pPager) );
  //assert( pPager->eState!=PAGER_ERROR );
  if (pPager->eState < PAGER_WRITER_LOCKED && pPager->eLock < RESERVED_LOCK) {
    return SQLITE_OK;
  }

  releaseAllSavepoints(pPager);
  //assert( isOpen(pPager->jfd) || pPager->pInJournal==0
  //      || (sqlite3OsDeviceCharacteristics(pPager->fd)&SQLITE_IOCAP_BATCH_ATOMIC)
  //  );
  if (pPager->jfd->pMethods != 0) {
    //assert( !pagerUseWal(pPager) );

    // Finalize the journal file.
    if (sqlite3JournalIsInMemory(pPager->jfd)) {
      // assert( pPager->journalMode==PAGER_JOURNALMODE_MEMORY );
      sqlite3OsClose(pPager->jfd);
    } else if (pPager->journalMode == PAGER_JOURNALMODE_TRUNCATE) {
      if (pPager->journalOff == 0) {
        rc = SQLITE_OK;
      } else {
        rc = sqlite3OsTruncate(pPager->jfd,0);
        if (rc == SQLITE_OK && pPager->fullSync) {
          // Make sure the new file size is written into the inode right away.
          //Otherwise the journal might resurrect following a power loss and
          //cause the last transaction to roll back.  See
          //https://bugzilla.mozilla.org/show_bug.cgi?id=1072773
          rc = sqlite3OsSync(pPager->jfd,pPager->syncFlags);
        }
      }
      pPager->journalOff = 0;
    } else if (pPager->journalMode == PAGER_JOURNALMODE_PERSIST || (pPager->exclusiveMode &&
        pPager->journalMode < PAGER_JOURNALMODE_WAL)) {
      if (hasSuper || pPager->tempFile) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      rc = zeroJournalHdr(pPager,sq_t1);
      pPager->journalOff = 0;
    } else {
      // This branch may be executed with Pager.journalMode==MEMORY if
      //a hot-journal was just rolled back. In this case the journal
      //file should be closed and deleted. If this connection writes to
      //the database file, it will do so using an in-memory journal.
      I64 bDelete = !pPager->tempFile;
      //assert( sqlite3JournalIsInMemory(pPager->jfd)==0 );
      //assert( pPager->journalMode==PAGER_JOURNALMODE_DELETE
      //           || pPager->journalMode==PAGER_JOURNALMODE_MEMORY
      //           || pPager->journalMode==PAGER_JOURNALMODE_WAL
      //      );
      sqlite3OsClose(pPager->jfd);
      if (bDelete) {
        rc = sqlite3OsDelete(pPager->pVfs,pPager->zJournal,pPager->extraSync);
      }
    }
  }

  sqlite3BitvecDestroy(pPager->pInJournal);
  pPager->pInJournal = 0;
  pPager->nRec = 0;
  if (rc == SQLITE_OK) {
    if (pPager->memDb || pagerFlushOnCommit(pPager,bCommit)) {
      sqlite3PcacheCleanAll(pPager->pPCache);
    } else {
      sqlite3PcacheClearWritable(pPager->pPCache);
    }
    sqlite3PcacheTruncate(pPager->pPCache,pPager->dbSize);
  }

  if (0) {
    // Drop the WAL write-lock, if any. Also, if the connection was in
    //locking_mode=exclusive mode but is no longer, drop the EXCLUSIVE
    //lock held on the database file.
    rc2 = 0;
    //assert( rc2==SQLITE_OK );
  } else if (rc == SQLITE_OK && bCommit && pPager->dbFileSize > pPager->dbSize) {
    // This branch is taken when committing a transaction in rollback-journal
    //mode if the database file on disk is larger than the database image.
    //At this point the journal has been finalized and the transaction
    //successfully committed, but the EXCLUSIVE lock is still held on the
    //file. So it is safe to truncate the database file to its minimum
    //required size.
    //assert( pPager->eLock==EXCLUSIVE_LOCK );
    rc = pager_truncate(pPager,pPager->dbSize);
  }

  if (rc == SQLITE_OK && bCommit) {
    rc = sqlite3OsFileControl(pPager->fd,SQLITE_FCNTL_COMMIT_PHASETWO,0);
    if (rc == SQLITE_NOTFOUND) {
      rc = SQLITE_OK;
    }
  }

  if (!pPager->exclusiveMode && (!0 || 0)) {
    rc2 = pagerUnlockDb(pPager,SHARED_LOCK);
  }
  pPager->eState = PAGER_READER;
  pPager->setSuper = 0;

  if (rc == SQLITE_OK) {
    return rc2;
  }
  return rc;
}

//Execute a rollback if a transaction is active and unlock the
//database file.
//If the pager has already entered the ERROR state, do not attempt
//the rollback at this time. Instead, pager_unlock() is called. The
//call to pager_unlock() will discard all in-memory pages, unlock
//the database file and move the pager back to OPEN state. If this
//means that there is a hot-journal left in the file-system, the next
//connection to obtain a shared lock on the pager (which may be this one)
//will roll it back.
//If the pager has not already entered the ERROR state, but an IO or
//malloc error occurs during a rollback, then this will itself cause
//the pager to enter the ERROR state. Which will be cleared by the
//call to pager_unlock(), as described above.
U0 pagerUnlockAndRollback(CPager *pPager)
{
  if (pPager->eState != PAGER_ERROR && pPager->eState != PAGER_OPEN) {
    //assert( assert_pager_state(pPager) );
    if (pPager->eState >= PAGER_WRITER_LOCKED) {
      sqlite3BeginBenignMalloc();
      sqlite3PagerRollback(pPager);
      sqlite3EndBenignMalloc();
    } else if (!pPager->exclusiveMode) {
      //assert( pPager->eState==PAGER_READER );
      pager_end_transaction(pPager,0,0);
    }
  } else if (pPager->eState == PAGER_ERROR && pPager->journalMode == PAGER_JOURNALMODE_MEMORY &&
      pPager->jfd->pMethods != 0) {
    // Special case for a ROLLBACK due to I/O error with an in-memory
    //journal:  We have to rollback immediately, before the journal is
    //closed, because once it is closed, all content is forgotten.
    I64 errCode = pPager->errCode;
    I64 eLock = pPager->eLock;
    pPager->eState = PAGER_OPEN;
    pPager->errCode = SQLITE_OK;
    pPager->eLock = EXCLUSIVE_LOCK;
    pager_playback(pPager,1);
    pPager->errCode = errCode;
    pPager->eLock = eLock;
  }
  pager_unlock(pPager);
}

//Parameter aData must point to a buffer of pPager->pageSize bytes
//of data. Compute and return a checksum based on the contents of the
//page of data and the current value of pPager->cksumInit.
//This is not a real checksum. It is really just the sum of the
//random initial value (pPager->cksumInit) and every 200th byte
//of the page data, starting with byte offset (pPager->pageSize%200).
//Each byte is interpreted as an 8-bit unsigned integer.
//Changing the formula used to compute this checksum results in an
//incompatible journal file format.
//If journal corruption occurs due to a power failure, the most likely
//scenario is that one end or the other of the record will be changed.
//It is much less likely that the two ends of the journal record will be
//correct and the middle be corrupt.  Thus, this "checksum" scheme,
//though fast and simple, catches the mostly likely kind of corruption.
U32 pager_cksum(CPager *pPager, U8 *aData)
{
  U32 noreg cksum = pPager->cksumInit;  //Checksum value to return
  I64 i = SqI32(pPager->pageSize - 200);  //Loop counter
  while (i > 0) {
    cksum += aData[i];
    i -= 200;
  }
  return cksum;
}

//Read a single page from either the journal file (if isMainJrnl==1) or
//from the sub-journal (if isMainJrnl==0) and playback that page.
//The page begins at offset *pOffset into the file. The *pOffset
//value is increased to the start of the next page in the journal.
//The main rollback journal uses checksums - the statement journal does
//not.
//If the page number of the page record read from the (sub-)journal file
//is greater than the current value of Pager.dbSize, then playback is
//skipped and SQLITE_OK is returned.
//If pDone is not NULL, then it is a record of pages that have already
//been played back.  If the page at *pOffset has already been played back
//(if the corresponding pDone bit is set) then skip the playback.
//Make sure the pDone bit corresponding to the *pOffset page is set
//prior to returning.
//If the page record is successfully read from the (sub-)journal file
//and played back, then SQLITE_OK is returned. If an IO error occurs
//while reading the record from the (sub-)journal file or while writing
//to the database file, then the IO error code is returned. If data
//is successfully read from the (sub-)journal file but appears to be
//corrupted, SQLITE_DONE is returned. Data is considered corrupted in
//two circumstances:
//  * If the record page-number is illegal (0 or PAGER_SJ_PGNO), or
//  * If the record is being rolled back from the main journal file
//    and the checksum field does not match the record content.
//Neither of these two scenarios are possible during a savepoint rollback.
//If this is a savepoint rollback, then memory may have to be dynamically
//allocated by this function. If this is the case and an allocation fails,
//SQLITE_NOMEM is returned.
I32 pager_playback_one_page(CPager *pPager, I64 *pOffset, CBitvec *pDone, I32 isMainJrnl,
    I32 isSavepnt)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 rc;
  CPgHdr *pPg;  //An existing page in the cache
  U32 pgno;  //The page number of a page in journal
  U32 cksum;  //Checksum used for sanity checking
  U8 *aData;  //Temporary storage for the page
  Csqlite3_file *jfd;  //The file descriptor for the journal file
  I64 isSynced;  //True if journal page is synced

  //assert( (isMainJrnl&~1)==0 );  //isMainJrnl is 0 or 1
  //assert( (isSavepnt&~1)==0 );  //isSavepnt is 0 or 1
  //assert( isMainJrnl || pDone );  //pDone always used on sub-journals
  //assert( isSavepnt || pDone==0 );  //pDone never used on non-savepoint

  aData = pPager->pTmpSpace;
  //assert( aData );  //Temp storage must have already been allocated
  //assert( pagerUseWal(pPager)==0 || (!isMainJrnl && isSavepnt) );

  // Either the state is greater than PAGER_WRITER_CACHEMOD (a transaction
  //or savepoint rollback done at the request of the caller) or this is
  //a hot-journal rollback. If it is a hot-journal rollback, the pager
  //is in state OPEN and holds an EXCLUSIVE lock. Hot-journal rollback
  //only reads from the main journal, not the sub-journal.
  //assert( pPager->eState>=PAGER_WRITER_CACHEMOD
  //       || (pPager->eState==PAGER_OPEN && pPager->eLock==EXCLUSIVE_LOCK)
  //  );
  //assert( pPager->eState>=PAGER_WRITER_CACHEMOD || isMainJrnl );

  // Read the page number and page data from the journal or sub-journal
  //file. Return an error code to the caller if an IO error occurs.
  if (isMainJrnl) {
    jfd = pPager->jfd;
  } else {
    jfd = pPager->sjfd;
  }
  rc = read32bits(jfd,*pOffset,&pgno);
  if (rc != SQLITE_OK) {
    return rc;
  }
  rc = sqlite3OsRead(jfd,aData,SqI32(pPager->pageSize),*pOffset + 4);
  if (rc != SQLITE_OK) {
    return rc;
  }
  *pOffset += pPager->pageSize + 4 + isMainJrnl*4;

  // Sanity checking on the page.  This is more important that I originally
  //thought.  If a power failure occurs while the journal is being written,
  //it could cause invalid data to be written into the journal.  We need to
  //detect this invalid data (with high probability) and ignore it.
  if (pgno == 0 || pgno == pPager->lckPgno) {
    //assert( !isSavepnt );
    return SQLITE_DONE;
  }
  if (pgno > pPager->dbSize || sqlite3BitvecTest(pDone,pgno)) {
    return SQLITE_OK;
  }
  if (isMainJrnl) {
    rc = read32bits(jfd,*pOffset - 4,&cksum);
    if (rc) {
      return rc;
    }
    if (!isSavepnt && pager_cksum(pPager,aData) != cksum) {
      return SQLITE_DONE;
    }
  }

  // If this page has already been played back before during the current
  //rollback, then don't bother to play it back again.
  if (pDone && (rc = sqlite3BitvecSet(pDone,pgno)) != SQLITE_OK) {
    return rc;
  }

  // When playing back page 1, restore the nReserve setting
  if (pgno == 1 && pPager->nReserve != (aData[20] | 0)) {
    pPager->nReserve = aData[20];
  }

  // If the pager is in CACHEMOD state, then there must be a copy of this
  //page in the pager cache. In this case just update the pager cache,
  //not the database file. The page is left marked dirty in this case.

  //An exception to the above rule: If the database is in no-sync mode
  //and a page is moved during an incremental vacuum then the page may
  //not be in the pager cache. Later: if a malloc() or IO error occurs
  //during a Movepage() call, then the page may not be in the cache
  //either. So the condition described in the above paragraph is not
  //assert()able.

  //If in WRITER_DBMOD, WRITER_FINISHED or OPEN state, then we update the
  //pager cache if it exists and the main file. The page is then marked
  //not dirty. Since this code is only executed in PAGER_OPEN state for
  //a hot-journal rollback, it is guaranteed that the page-cache is empty
  //if the pager is in OPEN state.

  //Ticket #1171:  The statement journal might contain page content that is
  //different from the page content at the start of the transaction.
  //This occurs when a page is changed prior to the start of a statement
  //then changed again within the statement.  When rolling back such a
  //statement we must not write to the original database unless we know
  //for certain that original page contents are synced into the main rollback
  //journal.  Otherwise, a power loss might leave modified data in the
  //database file without an entry in the rollback journal that can
  //restore the database to its original form.  Two conditions must be
  //met before writing to the database files. (1) the database must be
  //locked.  (2) we know that the original page content is fully synced
  //in the main journal either because the page is not in cache or else
  //the page is marked as needSync==0.

  //2008-04-14:  When attempting to vacuum a corrupt database file, it
  //is possible to fail a statement on a database that does not yet exist.
  //Do not attempt to write if database file has never been opened.
  if (0) {
    pPg = 0;
  } else {
    pPg = sqlite3PagerLookup(pPager,pgno);
  }
  //assert( pPg || !MEMDB );
  //assert( pPager->eState!=PAGER_OPEN || pPg==0 || pPager->tempFile );
  if (isMainJrnl) {
    if (pPager->noSync || *pOffset <= pPager->journalHdr) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    isSynced = sq_t1;
  } else {
    if (pPg == 0 || 0 == (pPg->flags & PGHDR_NEED_SYNC)) {
      sq_t2 = 1;
    } else {
      sq_t2 = 0;
    }
    isSynced = sq_t2;
  }
  if (pPager->fd->pMethods != 0 && (pPager->eState >= PAGER_WRITER_DBMOD ||
      pPager->eState == PAGER_OPEN) && isSynced) {
    I64 ofst = ((pgno - 1) & 0xFFFFFFFF)*pPager->pageSize;
    //assert( !pagerUseWal(pPager) );

    // Write the data read from the journal back into the database file.
    //This is usually safe even for an encrypted database - as the data
    //was encrypted before it was written to the journal file. The exception
    //is if the data was just read from an in-memory sub-journal. In that
    //case it must be encrypted here before it is copied into the database
    //file.
    rc = sqlite3OsWrite(pPager->fd,aData,SqI32(pPager->pageSize),ofst);

    if (pgno > pPager->dbFileSize) {
      pPager->dbFileSize = pgno;
    }
    if (pPager->pBackup) {
      sqlite3BackupUpdate(pPager->pBackup,pgno,aData);
    }
  } else if (!isMainJrnl && pPg == 0) {
    // If this is a rollback of a savepoint and data was not written to
    //the database and the page is not in-memory, there is a potential
    //problem. When the page is next fetched by the b-tree layer, it
    //will be read from the database file, which may or may not be
    //current.

    //There are a couple of different ways this can happen. All are quite
    //obscure. When running in synchronous mode, this can only happen
    //if the page is on the free-list at the start of the transaction, then
    //populated, then moved using sqlite3PagerMovepage().

    //The solution is to add an in-memory page to the cache containing
    //the data just read from the sub-journal. Mark the page as dirty
    //and if the pager requires a journal-sync, then mark the page as
    //requiring a journal-sync before it is written.
    //assert( isSavepnt );
    //assert( (pPager->doNotSpill & SPILLFLAG_ROLLBACK)==0 );
    pPager->doNotSpill |= SPILLFLAG_ROLLBACK;
    rc = sqlite3PagerGet(pPager,pgno,&pPg,1);
    //assert( (pPager->doNotSpill & SPILLFLAG_ROLLBACK)!=0 );
    pPager->doNotSpill &= -3;
    if (rc != SQLITE_OK) {
      return rc;
    }
    sqlite3PcacheMakeDirty(pPg);
  }
  if (pPg) {
    // No page should ever be explicitly rolled back that is in use, except
    //for page 1 which is held in use in order to keep the lock on the
    //database active. However such a page may be rolled back as a result
    //of an internal error resulting in an automatic call to
    //sqlite3PagerRollback().
    U8 *pData;
    pData = pPg->pData;
    MemCpy(pData,aData,pPager->pageSize);
    pPager->xReiniter(pPg);
    // It used to be that sqlite3PcacheMakeClean(pPg) was called here.  But
    //that call was dangerous and had no detectable benefit since the cache
    //is normally cleaned by sqlite3PcacheCleanAll() after rollback and so
    //has been removed.

    // If this was page 1, then restore the value of Pager.dbFileVers.
    //Do this before any decoding.
    if (pgno == 1) {
      MemCpy(&pPager->dbFileVers,&pData[24],16);
    }
    sqlite3PcacheRelease(pPg);
  }
  return rc;
}

//Parameter zSuper is the name of a super-journal file. A single journal
//file that referred to the super-journal file has just been rolled back.
//This routine checks if it is possible to delete the super-journal file,
//and does so if it is.
//Argument zSuper may point to Pager.pTmpSpace. So that buffer is not
//available for use within this function.
//When a super-journal file is created, it is populated with the names
//of all of its child journals, one after another, formatted as utf-8
//encoded text. The end of each child journal file is marked with a
//nul-terminator byte (0x00). i.e. the entire contents of a super-journal
//file for a transaction involving two databases might be:
//  "/home/bill/a.db-journal\x00/home/bill/b.db-journal\x00"
//A super-journal file may only be deleted once all of its child
//journals have been rolled back.
//This function reads the contents of the super-journal file into
//memory and loops through each of the child journal names. For
//each child journal, it checks if:
//  * if the child journal exists, and if so
//  * if the child journal contains a reference to super-journal
//    file zSuper
//If a child journal can be found that matches both of the criteria
//above, this function returns without doing anything. Otherwise, if
//no such child journal can be found, file zSuper is deleted from
//the file-system using sqlite3OsDelete().
//If an IO error within this function, an error code is returned. This
//function allocates memory by calling sqlite3Malloc(). If an allocation
//fails, SQLITE_NOMEM is returned. Otherwise, if no IO or malloc errors
//occur, SQLITE_OK is returned.
//TODO: This function allocates a single block of memory to load
//the entire contents of the super-journal file. This could be
//a couple of kilobytes or so - potentially larger than the page
//size.
I32 pager_delsuper(CPager *pPager, U8 *zSuper)
{
  I64 sq_t1;
  Csqlite3_vfs *pVfs = pPager->pVfs;
  I64 rc;  //Return code
  Csqlite3_file *pSuper;  //Malloc'd super-journal file descriptor
  Csqlite3_file *pJournal;  //Malloc'd child-journal file descriptor
  U8 *zSuperJournal = 0;  //Contents of super-journal file
  I64 nSuperJournal;  //Size of super-journal file
  U8 *zJournal;  //Pointer to one journal within MJ file
  U8 *zFree = 0;  //Free this buffer
  I64 bSeen = 0;  //If super-journal contains pPager->zJournal

  //assert( pPager->zJournal!=0 );

  // Check if this looks like a real super-journal name. If it does not,
  //return SQLITE_OK without attempting to delete it. This is to limit
  //the degree to which a crafted journal file can be used to cause
  //SQLite to delete arbitrary files.

  //This test never fails, becaue the super journal name is checked
  //by readSuperJournal().
  if (pagerIsSuperJrnlName(zSuper) == 0) {
    return SQLITE_OK;
  }

  // Allocate space for both the pJournal and pSuper file descriptors.
  //If successful, open the super-journal file for reading.
  pSuper = sqlite3MallocZero(2*pVfs->szOsFile)(Csqlite3_file *);
  if (!pSuper) {
    rc = SQLITE_NOMEM_BKPT;
    pJournal = 0;
  } else {
    I64 flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_SUPER_JOURNAL;
    rc = sqlite3OsOpen(pVfs,zSuper,pSuper,flags,0);
    pJournal = (pSuper(U8 *) + pVfs->szOsFile)(Csqlite3_file *);
  }
  if (rc != SQLITE_OK) {
    goto delsuper_out;
  }

  // Load the entire super-journal file into space obtained from
  //sqlite3_malloc() and pointed to by zSuperJournal.   Also obtain
  //sufficient space (in zSuperPtr) to hold the names of super-journal
  //files extracted from regular rollback-journals.
  rc = sqlite3OsFileSize(pSuper,&nSuperJournal);
  if (rc != SQLITE_OK) {
    goto delsuper_out;
  }
  //assert( nSuperJournal>=0 );
  zFree = sqlite3Malloc(4 + nSuperJournal + 2);
  if (!zFree) {
    rc = SQLITE_NOMEM_BKPT;
    goto delsuper_out;
  } else {
    //assert( nSuperJournal<=0x7fffffff );
  }
  zFree[3] = 0;
  zFree[2] = zFree[3];
  zFree[1] = zFree[2];
  zFree[0] = zFree[1];
  zSuperJournal = &zFree[4];
  rc = sqlite3OsRead(pSuper,zSuperJournal,SqI32(nSuperJournal),0);
  if (rc != SQLITE_OK) {
    goto delsuper_out;
  }
  zSuperJournal[nSuperJournal] = 0;
  zSuperJournal[nSuperJournal + 1] = 0;

  zJournal = zSuperJournal;
  while (zJournal - zSuperJournal < nSuperJournal) {
    if (SqStrCmp(zJournal,pPager->zJournal) == 0) {
      bSeen = 1;
    } else {
      I32 exists;
      rc = sqlite3OsAccess(pVfs,zJournal,SQLITE_ACCESS_EXISTS,&exists);
      if (rc != SQLITE_OK) {
        goto delsuper_out;
      }
      if (exists) {
        U8 *zSuperPtr = 0;

        // One of the journals pointed to by the super-journal exists.
        //Open it and check if it points at the super-journal. If
        //so, return without deleting the super-journal file.
        //NB:  zJournal is really a MAIN_JOURNAL.  But call it a
        //SUPER_JOURNAL here so that the VFS will not send the zJournal
        //name into sqlite3_database_file_object().
        I64 c;
        flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_SUPER_JOURNAL;
        rc = sqlite3OsOpen(pVfs,zJournal,pJournal,flags,0);
        if (rc != SQLITE_OK) {
          goto delsuper_out;
        }

        rc = readSuperJournal(pJournal,1 + pVfs->mxPathname,&zSuperPtr);
        sqlite3OsClose(pJournal);
        if (rc != SQLITE_OK) {
          //assert( zSuperPtr==0 );
          goto delsuper_out;
        }

        if (zSuperPtr != 0 && SqStrCmp(zSuperPtr,zSuper) == 0) {
          sq_t1 = 1;
        } else {
          sq_t1 = 0;
        }
        c = sq_t1;
        freeSuperJournal(zSuperPtr);
        if (c) {
          // We have a match. Do not delete the super-journal file.
          goto delsuper_out;
        }
      }
    }
    zJournal += sqlite3Strlen30(zJournal) + 1;
  }

  sqlite3OsClose(pSuper);
  if (bSeen) {
    // Only delete the super-journal if bSeen is true - indicating that
    //the super-journal contained a pointer to this database's journal
    //file.
    rc = sqlite3OsDelete(pVfs,zSuper,0);
  }

delsuper_out:
  sqlite3_free(zFree);
  if (pSuper) {
    sqlite3OsClose(pSuper);
    //assert( !isOpen(pJournal) );
    sqlite3_free(pSuper);
  }
  return rc;
}

//This function is used to change the actual size of the database
//file in the file-system. This only happens when committing a transaction,
//or rolling back a transaction (including rolling back a hot-journal).
//If the main database file is not open, or the pager is not in either
//DBMOD or OPEN state, this function is a no-op. Otherwise, the size
//of the file is changed to nPage pages (nPage*pPager->pageSize bytes).
//If the file on disk is currently larger than nPage pages, then use the VFS
//xTruncate() method to truncate it.
//Or, it might be the case that the file on disk is smaller than
//nPage pages. Some operating system implementations can get confused if
//you try to truncate a file to some size that is larger than it
//currently is, so detect this case and write a single zero byte to
//the end of the new file instead.
//If successful, return SQLITE_OK. If an IO error occurs while modifying
//the database file, return the error code to the caller.
I32 pager_truncate(CPager *pPager, U32 nPage)
{
  I64 rc = SQLITE_OK;
  //assert( pPager->eState!=PAGER_ERROR );
  //assert( pPager->eState!=PAGER_READER );

  if (pPager->fd->pMethods != 0 && (pPager->eState >= PAGER_WRITER_DBMOD ||
      pPager->eState == PAGER_OPEN)) {
    I64 currentSize;
    I64 newSize;
    I64 szPage = SqI32(pPager->pageSize);
    //assert( pPager->eLock==EXCLUSIVE_LOCK );
    // TODO: Is it safe to use Pager.dbFileSize here?
    rc = sqlite3OsFileSize(pPager->fd,&currentSize);
    newSize = szPage*nPage;
    if (rc == SQLITE_OK && currentSize != newSize) {
      if (currentSize > newSize) {
        rc = sqlite3OsTruncate(pPager->fd,newSize);
      } else if (currentSize + szPage <= newSize) {
        U8 *pTmp = pPager->pTmpSpace;
        MemSet(pTmp,0,szPage);
        sqlite3OsFileControlHint(pPager->fd,SQLITE_FCNTL_SIZE_HINT,&newSize);
        rc = sqlite3OsWrite(pPager->fd,pTmp,szPage,newSize - szPage);
      }
      if (rc == SQLITE_OK) {
        pPager->dbFileSize = nPage;
      }
    }
  }
  return rc;
}

//Return a sanitized version of the sector-size of OS file pFile. The
//return value is guaranteed to lie between 32 and MAX_SECTOR_SIZE.
I32 sqlite3SectorSize(Csqlite3_file *pFile)
{
  I64 iRet = sqlite3OsSectorSize(pFile);
  if (iRet < 32) {
    iRet = 512;
  } else if (iRet > MAX_SECTOR_SIZE) {
    //assert( MAX_SECTOR_SIZE>=512 );
    iRet = MAX_SECTOR_SIZE;
  }
  return iRet;
}

//Set the value of the Pager.sectorSize variable for the given
//pager based on the value returned by the xSectorSize method
//of the open database file. The sector size will be used
//to determine the size and alignment of journal header and
//super-journal pointers within created journal files.
//For temporary files the effective sector size is always 512 bytes.
//Otherwise, for non-temporary files, the effective sector size is
//the value returned by the xSectorSize() method rounded up to 32 if
//it is less than 32, or rounded down to MAX_SECTOR_SIZE if it
//is greater than MAX_SECTOR_SIZE.
//If the file has the SQLITE_IOCAP_POWERSAFE_OVERWRITE property, then set
//the effective sector size to its minimum value (512).  The purpose of
//pPager->sectorSize is to define the "blast radius" of bytes that
//might change if a crash occurs while writing to a single byte in
//that range.  But with POWERSAFE_OVERWRITE, the blast radius is zero
//(that is what POWERSAFE_OVERWRITE means), so we minimize the sector
//size.  For backwards compatibility of the rollback journal file format,
//we cannot reduce the effective sector size below 512.
U0 setSectorSize(CPager *pPager)
{
  //assert( isOpen(pPager->fd) || pPager->tempFile );

  if (pPager->tempFile ||
      (sqlite3OsDeviceCharacteristics(pPager->fd) & SQLITE_IOCAP_POWERSAFE_OVERWRITE) != 0) {
    // Sector size doesn't matter for temporary files. Also, the file
    //may not have been opened yet, in which case the OsSectorSize()
    //call will segfault.
    pPager->sectorSize = 512;
  } else {
    pPager->sectorSize = sqlite3SectorSize(pPager->fd);
  }
}

//Playback the journal and thus restore the database file to
//the state it was in before we started making changes.
//The journal file format is as follows:
// (1)  8 byte prefix.  A copy of aJournalMagic[].
// (2)  4 byte big-endian integer which is the number of valid page records
//      in the journal.  If this value is 0xffffffff, then compute the
//      number of page records from the journal size.
// (3)  4 byte big-endian integer which is the initial value for the
//      sanity checksum.
// (4)  4 byte integer which is the number of pages to truncate the
//      database to during a rollback.
// (5)  4 byte big-endian integer which is the sector size.  The header
//      is this many bytes in size.
// (6)  4 byte big-endian integer which is the page size.
// (7)  zero padding out to the next sector size.
// (8)  Zero or more pages instances, each as follows:
//       +  4 byte page number.
//       +  pPager->pageSize bytes of data.
//       +  4 byte checksum
//When we speak of the journal header, we mean the first 7 items above.
//Each entry in the journal is an instance of the 8th item.
//Call the value from the second bullet "nRec".  nRec is the number of
//valid page entries in the journal.  In most cases, you can compute the
//value of nRec from the size of the journal file.  But if a power
//failure occurred while the journal was being written, it could be the
//case that the size of the journal file had already been increased but
//the extra entries had not yet made it safely to disk.  In such a case,
//the value of nRec computed from the file size would be too large.  For
//that reason, we always use the nRec value in the header.
//If the nRec value is 0xffffffff it means that nRec should be computed
//from the file size.  This value is used when the user selects the
//no-sync option for the journal.  A power failure could lead to corruption
//in this case.  But for things like temporary table (which will be
//deleted when the power is restored) we don't care.
//If the file opened as the journal file is not a well-formed
//journal file then all pages up to the first corrupted page are rolled
//back (or no pages if the journal header is corrupted). The journal file
//is then deleted and SQLITE_OK returned, just as if no corruption had
//been encountered.
//If an I/O or malloc() error occurs, the journal-file is not deleted
//and an error code is returned.
//The isHot parameter indicates that we are trying to rollback a journal
//that might be a hot journal.  Or, it could be that the journal is
//preserved because of JOURNALMODE_PERSIST or JOURNALMODE_TRUNCATE.
//If the journal really is hot, reset the pager cache prior rolling
//back any content.  If the journal is merely persistent, no reset is
//needed.
I32 pager_playback(CPager *pPager, I32 isHot)
{
  Csqlite3_vfs *pVfs = pPager->pVfs;
  I64 szJ;  //Size of the journal file in bytes
  U32 nRec;  //Number of Records in the journal
  U32 noreg u;  //Unsigned loop counter
  U32 mxPg = 0;  //Size of the original file in pages
  I64 rc;  //Result code of a subroutine
  I32 res = 1;  //Value returned by sqlite3OsAccess()
  U8 *zSuper = 0;  //Name of super-journal file if any
  I64 needPagerReset;  //True to reset page prior to first page rollback
  I64 nPlayback = 0;  //Total number of pages restored from journal
  U32 savedPageSize = pPager->pageSize;

  // Figure out how many records are in the journal.  Abort early if
  //the journal is empty.
  //assert( isOpen(pPager->jfd) );
  rc = sqlite3OsFileSize(pPager->jfd,&szJ);
  if (rc != SQLITE_OK) {
    goto end_playback;
  }

  // Read the super-journal name from the journal, if it is present.
  //If a super-journal file name is specified, but the file is not
  //present on disk, then the journal is not hot and does not need to be
  //played back.
  rc = readSuperJournal(pPager->jfd,1 + pPager->pVfs->mxPathname,&zSuper);
  if (rc == SQLITE_OK && zSuper) {
    rc = sqlite3OsAccess(pVfs,zSuper,SQLITE_ACCESS_EXISTS,&res);
  }
  if (rc != SQLITE_OK || !res) {
    // If the super-journal is gone, the journal is stale. Make
    //pager_end_transaction() truncate or zero it, which it only does
    //when journalOff is non-zero.
    pPager->journalOff = szJ;
    goto end_playback;
  }
  pPager->journalOff = 0;
  needPagerReset = isHot;

  // This loop terminates either when a readJournalHdr() or
  //pager_playback_one_page() call returns SQLITE_DONE or an IO error
  //occurs.
  while (1) {
    // Read the next journal header from the journal file.  If there are
    //not enough bytes left in the journal file for a complete header, or
    //it is corrupted, then a process must have failed while writing it.
    //This indicates nothing more needs to be rolled back.
    rc = readJournalHdr(pPager,isHot,szJ,&nRec,&mxPg);
    if (rc != SQLITE_OK) {
      if (rc == SQLITE_DONE) {
        rc = SQLITE_OK;
      }
      goto end_playback;
    }

    // If nRec is 0xffffffff, then this journal was created by a process
    //working in no-sync mode. This means that the rest of the journal
    //file consists of pages, there are no more journal headers. Compute
    //the value of nRec based on this assumption.
    if (nRec == 0xffffffff) {
      //assert( pPager->journalOff==JOURNAL_HDR_SZ(pPager) );
      nRec = SqI32((szJ - pPager->sectorSize)/(pPager->pageSize + 8));
    }

    // If nRec is 0 and this rollback is of a transaction created by this
    //process and if this is the final header in the journal, then it means
    //that this part of the journal was being filled but has not yet been
    //synced to disk.  Compute the number of pages based on the remaining
    //size of the file.

    //The third term of the test was added to fix ticket #2565.
    //When rolling back a hot journal, nRec==0 always means that the next
    //chunk of the journal contains zero pages to be rolled back.  But
    //when doing a ROLLBACK and the nRec==0 chunk is the last chunk in
    //the journal, it means that the journal might contain additional
    //pages that need to be rolled back and that the number of pages
    //should be computed based on the journal file size.
    if (nRec == 0 && !isHot && pPager->journalHdr + pPager->sectorSize == pPager->journalOff) {
      nRec = SqI32((szJ - pPager->journalOff)/(pPager->pageSize + 8));
    }

    // If this is the first header read from the journal, truncate the
    //database file back to its original size.
    if (pPager->journalOff == (pPager->sectorSize | 0)) {
      rc = pager_truncate(pPager,mxPg);
      if (rc != SQLITE_OK) {
        goto end_playback;
      }
      pPager->dbSize = mxPg;
      if (pPager->mxPgno < mxPg) {
        pPager->mxPgno = mxPg;
      }
    }

    // Copy original pages out of the journal and back into the
    //database file and/or page cache.
    for (u = 0; u < nRec; u++) {
      if (needPagerReset) {
        pager_reset(pPager);
        needPagerReset = 0;
      }
      rc = pager_playback_one_page(pPager,&pPager->journalOff,0,1,0);
      if (rc == SQLITE_OK) {
        nPlayback++;
      } else if (rc == SQLITE_DONE) {
        pPager->journalOff = szJ;
        break;
      } else if (rc == SQLITE_IOERR_SHORT_READ) {
        // If the journal has been truncated, simply stop reading and
        //processing the journal. This might happen if the journal was
        //not completely written and synced prior to a crash.  In that
        //case, the database should have never been written in the
        //first place so it is OK to simply abandon the rollback.
        rc = SQLITE_OK;
        goto end_playback;
      } else {
        // If we are unable to rollback, quit and return the error
        //code.  This will cause the pager to enter the error state
        //so that no further harm will be done.  Perhaps the next
        //process to come along will be able to rollback the database.
        goto end_playback;
      }
    }
  }
  //NOTREACHED
  //assert( 0 );

end_playback:
  if (rc == SQLITE_OK) {
    rc = sqlite3PagerSetPagesize(pPager,&savedPageSize,-1);
  }
  // Following a rollback, the database file should be back in its original
  //state prior to the start of the transaction, so invoke the
  //SQLITE_FCNTL_DB_UNCHANGED file-control method to disable the
  //assertion that the transaction counter was modified.

  // If this playback is happening automatically as a result of an IO or
  //malloc error that occurred after the change-counter was updated but
  //before the transaction was committed, then the change-counter
  //modification may just have been reverted. If this happens in exclusive
  //mode, then subsequent transactions performed by the connection will not
  //update the change-counter at all. This may lead to cache inconsistency
  //problems for other processes at some point in the future. So, just
  //in case this has happened, clear the changeCountDone flag now.
  pPager->changeCountDone = pPager->tempFile;

  if (rc == SQLITE_OK && (pPager->eState >= PAGER_WRITER_DBMOD || pPager->eState == PAGER_OPEN)) {
    rc = sqlite3PagerSync(pPager,0);
  }
  if (rc == SQLITE_OK) {
    rc = pager_end_transaction(pPager,zSuper != 0,0);
  }
  if (rc == SQLITE_OK && zSuper && res) {
    // If there was a super-journal and this routine will return success,
    //see if it is possible to delete the super-journal.
    //assert( memcmp(&zSuper[-4], "\0\0\0\0", 4)==0 );
    rc = pager_delsuper(pPager,zSuper);
  }
  if (isHot && nPlayback) {
    sqlite3_log(SQLITE_NOTICE_RECOVER_ROLLBACK,"recovered %d pages from %s",nPlayback,
        pPager->zJournal);
  }

  // The Pager.sectorSize variable may have been updated while rolling
  //back a journal created by a process with a different sector size
  //value. Reset it to the correct value for this process.
  freeSuperJournal(zSuper);
  setSectorSize(pPager);
  return rc;
}

//Read the content for page pPg out of the database file (or out of
//the WAL if that is where the most recent copy if found) into
//pPg->pData. A shared lock or greater must be held on the database
//file before this function is called.
//If page 1 is read, then the value of Pager.dbFileVers[] is set to
//the value read from the database file.
//If an IO error occurs, then the IO error is returned to the caller.
//Otherwise, SQLITE_OK is returned.
I32 readDbPage(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;  //Pager object associated with page pPg
  I64 rc = SQLITE_OK;  //Return code

  {
    I64 iOffset = ((pPg->pgno - 1) & 0xFFFFFFFF)*pPager->pageSize;
    rc = sqlite3OsRead(pPager->fd,pPg->pData,SqI32(pPager->pageSize),iOffset);
    if (rc == SQLITE_IOERR_SHORT_READ) {
      rc = SQLITE_OK;
    }
  }

  if (pPg->pgno == 1) {
    if (rc) {
      // If the read is unsuccessful, set the dbFileVers[] to something
      //that will never be a valid file version.  dbFileVers[] is a copy
      //of bytes 24..39 of the database.  Bytes 28..31 should always be
      //zero or the size of the database in page. Bytes 32..35 and 35..39
      //should be page numbers which are never 0xffffffff.  So filling
      //pPager->dbFileVers[] with all 0xff bytes should suffice.

      //For an encrypted database, the situation is more complex:  bytes
      //24..39 of the database are white noise.  But the probability of
      //white noise equaling 16 bytes of 0xff is vanishingly small so
      //we should still be ok.
      MemSet(pPager->dbFileVers,0xff,16);
    } else {
      U8 *dbFileVers = &pPg->pData[24];
      MemCpy(&pPager->dbFileVers,dbFileVers,16);
    }
  }

  return rc;
}

//Update the value of the change-counter at offsets 24 and 92 in
//the header and the sqlite version number at offset 96.
//This is an unconditional update.  See also the pager_incr_changecounter()
//routine which only updates the change-counter if the update is actually
//needed, as determined by the pPager->changeCountDone state variable.
U0 pager_write_changecounter(CPgHdr *pPg)
{
  I64 change_counter;
  if (pPg == 0) {
    return;
  }

  // Increment the value just read and write it back to byte 24.
  change_counter = (sqlite3Get4byte(pPg->pPager->dbFileVers) + 1) & 0xFFFFFFFF;
  sqlite3Put4byte(pPg->pData + 24,change_counter);

  // Also store the SQLite version number in bytes 96..99 and in
  //bytes 92..95 store the change counter for which the version number
  //is valid.
  sqlite3Put4byte(pPg->pData + 92,change_counter);
  sqlite3Put4byte(pPg->pData + 96,0x2E9D98);
}

//This function is called as part of the transition from PAGER_OPEN
//to PAGER_READER state to determine the size of the database file
//in pages (assuming the page size currently stored in Pager.pageSize).
//If no error occurs, SQLITE_OK is returned and the size of the database
//in pages is stored in *pnPage. Otherwise, an error code (perhaps
//SQLITE_IOERR_FSTAT) is returned and *pnPage is left unmodified.
I32 pagerPagecount(CPager *pPager, U32 *pnPage)
{
  I64 nPage;  //Value to return via *pnPage

  // Query the WAL sub-system for the database size. The WalDbsize()
  //function returns zero if the WAL is not open (i.e. Pager.pWal==0), or
  //if the database size is not available. The database size is not
  //available from the WAL sub-system if the log file is empty or
  //contains no valid committed transactions.
  //assert( pPager->eState==PAGER_OPEN );
  //assert( pPager->eLock>=SHARED_LOCK );
  //assert( isOpen(pPager->fd) );
  //assert( pPager->tempFile==0 );
  nPage = 0;

  // If the number of pages in the database is not available from the
  //WAL sub-system, determine the page count based on the size of
  //the database file.  If the size of the database file is not an
  //integer multiple of the page-size, round up the result.
  if (nPage == 0 && pPager->fd->pMethods != 0) {
    I64 n = 0;  //Size of db file in bytes
    I64 rc = sqlite3OsFileSize(pPager->fd,&n);
    if (rc != SQLITE_OK) {
      return rc;
    }
    nPage = ((n + pPager->pageSize - 1)/pPager->pageSize) & 0xFFFFFFFF;
  }

  // If the current number of pages in the file is greater than the
  //configured maximum pager number, increase the allowed limit so
  //that the file can be read.
  if (nPage > pPager->mxPgno) {
    pPager->mxPgno = nPage;
  }

  *pnPage = nPage;
  return SQLITE_OK;
}

//Playback savepoint pSavepoint. Or, if pSavepoint==NULL, then playback
//the entire super-journal file. The case pSavepoint==NULL occurs when
//a ROLLBACK TO command is invoked on a SAVEPOINT that is a transaction
//savepoint.
//When pSavepoint is not NULL (meaning a non-transaction savepoint is
//being rolled back), then the rollback consists of up to three stages,
//performed in the order specified:
//  * Pages are played back from the main journal starting at byte
//    offset PagerSavepoint.iOffset and continuing to
//    PagerSavepoint.iHdrOffset, or to the end of the main journal
//    file if PagerSavepoint.iHdrOffset is zero.
//  * If PagerSavepoint.iHdrOffset is not zero, then pages are played
//    back starting from the journal header immediately following
//    PagerSavepoint.iHdrOffset to the end of the main journal file.
//  * Pages are then played back from the sub-journal file, starting
//    with the PagerSavepoint.iSubRec and continuing to the end of
//    the journal file.
//Throughout the rollback process, each time a page is rolled back, the
//corresponding bit is set in a bitvec structure (variable pDone in the
//implementation below). This is used to ensure that a page is only
//rolled back the first time it is encountered in either journal.
//If pSavepoint is NULL, then pages are only played back from the main
//journal file. There is no need for a bitvec in this case.
//In either case, before playback commences the Pager.dbSize variable
//is reset to the value that it held at the start of the savepoint
//(or transaction). No page with a page-number greater than this value
//is played back. If one is encountered it is simply skipped.
I32 pagerPlaybackSavepoint(CPager *pPager, CPagerSavepoint *pSavepoint)
{
  I64 szJ;  //Effective size of the main journal
  I64 iHdrOff;  //End of first segment of main-journal records
  I64 rc = SQLITE_OK;  //Return code
  CBitvec *pDone = 0;  //Bitvec to ensure pages played back only once

  //assert( pPager->eState!=PAGER_ERROR );
  //assert( pPager->eState>=PAGER_WRITER_LOCKED );

  // Allocate a bitvec to use to store the set of pages rolled back
  if (pSavepoint) {
    pDone = sqlite3BitvecCreate(pSavepoint->nOrig);
    if (!pDone) {
      return SQLITE_NOMEM_BKPT;
    }
  }

  // Set the database size back to the value it was before the savepoint
  //being reverted was opened.
  if (pSavepoint) {
    pPager->dbSize = pSavepoint->nOrig;
  } else {
    pPager->dbSize = pPager->dbOrigSize;
  }
  pPager->changeCountDone = pPager->tempFile;

  if (!pSavepoint && 0) {
    return 0;
  }

  // Use pPager->journalOff as the effective size of the main rollback
  //journal.  The actual file might be larger than this in
  //PAGER_JOURNALMODE_TRUNCATE or PAGER_JOURNALMODE_PERSIST.  But anything
  //past pPager->journalOff is off-limits to us.
  szJ = pPager->journalOff;
  //assert( pagerUseWal(pPager)==0 || szJ==0 );

  // Begin by rolling back records from the main journal starting at
  //PagerSavepoint.iOffset and continuing to the next journal header.
  //There might be records in the main journal that have a page number
  //greater than the current database size (pPager->dbSize) but those
  //will be skipped automatically.  Pages are added to pDone as they
  //are played back.
  if (pSavepoint && !0) {
    if (pSavepoint->iHdrOffset) {
      iHdrOff = pSavepoint->iHdrOffset;
    } else {
      iHdrOff = szJ;
    }
    pPager->journalOff = pSavepoint->iOffset;
    while (rc == SQLITE_OK && pPager->journalOff < iHdrOff) {
      rc = pager_playback_one_page(pPager,&pPager->journalOff,pDone,1,1);
    }
    //assert( rc!=SQLITE_DONE );
  } else {
    pPager->journalOff = 0;
  }

  // Continue rolling back records out of the main journal starting at
  //the first journal header seen and continuing until the effective end
  //of the main journal file.  Continue to skip out-of-range pages and
  //continue adding pages rolled back to pDone.
  while (rc == SQLITE_OK && pPager->journalOff < szJ) {
    U32 noreg ii;  //Loop counter
    U32 nJRec = 0;  //Number of Journal Records
    U32 dummy;
    rc = readJournalHdr(pPager,0,szJ,&nJRec,&dummy);
    //assert( rc!=SQLITE_DONE );

    //The "pPager->journalHdr+JOURNAL_HDR_SZ(pPager)==pPager->journalOff"
    //test is related to ticket #2565.  See the discussion in the
    //pager_playback() function for additional information.
    if (nJRec == 0 && pPager->journalHdr + pPager->sectorSize == pPager->journalOff) {
      nJRec = ((szJ - pPager->journalOff)/(pPager->pageSize + 8)) & 0xFFFFFFFF;
    }
    for (ii = 0; rc == SQLITE_OK && ii < nJRec && pPager->journalOff < szJ; ii++) {
      rc = pager_playback_one_page(pPager,&pPager->journalOff,pDone,1,1);
    }
    //assert( rc!=SQLITE_DONE );
  }
  //assert( rc!=SQLITE_OK || pPager->journalOff>=szJ );

  // Finally,  rollback pages from the sub-journal.  Page that were
  //previously rolled back out of the main journal (and are hence in pDone)
  //will be skipped.  Out-of-range pages are also skipped.
  if (pSavepoint) {
    // Loop counter
    I64 offset_ = pSavepoint->iSubRec*(4 + pPager->pageSize);

    if (0) {
      rc = 0;
    }
    for (ii = pSavepoint->iSubRec; rc == SQLITE_OK && ii < pPager->nSubRec; ii++) {
      //assert( offset==(i64)ii*(4+pPager->pageSize) );
      rc = pager_playback_one_page(pPager,&offset_,pDone,0,1);
    }
    //assert( rc!=SQLITE_DONE );
  }

  sqlite3BitvecDestroy(pDone);
  if (rc == SQLITE_OK) {
    pPager->journalOff = szJ;
  }

  return rc;
}

//Change the maximum number of in-memory pages that are allowed
//before attempting to recycle clean and unused pages.
U0 sqlite3PagerSetCachesize(CPager *pPager, I32 mxPage)
{
  sqlite3PcacheSetCachesize(pPager->pPCache,mxPage);
}

//Change the maximum number of in-memory pages that are allowed
//before attempting to spill pages to journal.
I32 sqlite3PagerSetSpillsize(CPager *pPager, I32 mxPage)
{
  return sqlite3PcacheSetSpillsize(pPager->pPCache,mxPage);
}

//Invoke SQLITE_FCNTL_MMAP_SIZE based on the current value of szMmap.
U0 pagerFixMaplimit(CPager *pPager)
{
  no_warn pPager;
}

//Change the maximum size of any memory mapping made of the database file.
U0 sqlite3PagerSetMmapLimit(CPager *pPager, I64 szMmap)
{
  pPager->szMmap = szMmap;
  pagerFixMaplimit(pPager);
}

//Free as much memory as possible from the pager.
U0 sqlite3PagerShrink(CPager *pPager)
{
  sqlite3PcacheShrink(pPager->pPCache);
}

//Adjust settings of the pager to those specified in the pgFlags parameter.
//The "level" in pgFlags & PAGER_SYNCHRONOUS_MASK sets the robustness
//of the database to damage due to OS crashes or power failures by
//changing the number of syncs()s when writing the journals.
//There are four levels:
//   OFF       sqlite3OsSync() is never called.  This is the default
//             for temporary and transient files.
//   NORMAL    The journal is synced once before writes begin on the
//             database.  This is normally adequate protection, but
//             it is theoretically possible, though very unlikely,
//             that an inopertune power failure could leave the journal
//             in a state which would cause damage to the database
//             when it is rolled back.
//   FULL      The journal is synced twice before writes begin on the
//             database (with some additional information - the nRec field
//             of the journal header - being written in between the two
//             syncs).  If we assume that writing a
//             single disk sector is atomic, then this mode provides
//             assurance that the journal will not be corrupted to the
//             point of causing damage to the database during rollback.
//   EXTRA     This is like FULL except that is also syncs the directory
//             that contains the rollback journal after the rollback
//             journal is unlinked.
//The above is for a rollback-journal mode.  For WAL mode, OFF continues
//to mean that no syncs ever occur.  NORMAL means that the WAL is synced
//prior to the start of checkpoint and that the database file is synced
//at the conclusion of the checkpoint if the entire content of the WAL
//was written back into the database.  But no sync operations occur for
//an ordinary commit in NORMAL mode with WAL.  FULL means that the WAL
//file is synced following each commit operation, in addition to the
//syncs associated with NORMAL.  There is no difference between FULL
//and EXTRA for WAL mode.
//Do not confuse synchronous=FULL with SQLITE_SYNC_FULL.  The
//SQLITE_SYNC_FULL macro means to use the MacOSX-style full-fsync
//using fcntl(F_FULLFSYNC).  SQLITE_SYNC_NORMAL means to do an
//ordinary fsync() call.  There is no difference between SQLITE_SYNC_FULL
//and SQLITE_SYNC_NORMAL on platforms other than MacOSX.  But the
//synchronous=FULL versus synchronous=NORMAL setting determines when
//the xSync primitive is called and is relevant to all platforms.
//Numeric values associated with these states are OFF==1, NORMAL=2,
//and FULL=3.
U0 sqlite3PagerSetFlags(CPager *pPager, U32 pgFlags)
{
  I64 sq_t1;
  I64 level = pgFlags & PAGER_SYNCHRONOUS_MASK;
  if (pPager->tempFile || level == PAGER_SYNCHRONOUS_OFF) {
    pPager->noSync = 1;
    pPager->fullSync = 0;
    pPager->extraSync = 0;
  } else {
    pPager->noSync = 0;
    if (level >= PAGER_SYNCHRONOUS_FULL) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    pPager->fullSync = sq_t1;

    // Set Pager.extraSync if "PRAGMA synchronous=EXTRA" is requested, or
    //if the file-system supports F2FS style atomic writes. If this flag
    //is set, SQLite syncs the directory to disk immediately after deleting
    //a journal file in "PRAGMA journal_mode=DELETE" mode.
    if (level == PAGER_SYNCHRONOUS_EXTRA) {
      pPager->extraSync = 1;
    } else {
      pPager->extraSync = 0;
    }
  }
  if (pPager->noSync) {
    pPager->syncFlags = 0;
  } else if (pgFlags & PAGER_FULLFSYNC) {
    pPager->syncFlags = SQLITE_SYNC_FULL;
  } else {
    pPager->syncFlags = SQLITE_SYNC_NORMAL;
  }
  pPager->walSyncFlags = pPager->syncFlags << 2;
  if (pPager->fullSync) {
    pPager->walSyncFlags |= pPager->syncFlags;
  }
  if ((pgFlags & PAGER_CKPT_FULLFSYNC) && !pPager->noSync) {
    pPager->walSyncFlags |= SQLITE_SYNC_FULL << 2;
  }
  if (pgFlags & PAGER_CACHESPILL) {
    pPager->doNotSpill &= -2;
  } else {
    pPager->doNotSpill |= SPILLFLAG_OFF;
  }
}

//Open a temporary file.
//Write the file descriptor into *pFile. Return SQLITE_OK on success
//or some other error code if we fail. The OS will automatically
//delete the temporary file when it is closed.
//The flags passed to the VFS layer xOpen() call are those specified
//by parameter vfsFlags ORed with the following:
//    SQLITE_OPEN_READWRITE
//    SQLITE_OPEN_CREATE
//    SQLITE_OPEN_EXCLUSIVE
//    SQLITE_OPEN_DELETEONCLOSE
I32 pagerOpentemp(CPager *pPager, Csqlite3_file *pFile, I32 vfsFlags)
{
  I64 rc;  //Return code

  vfsFlags |= SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_DELETEONCLOSE;
  rc = sqlite3OsOpen(pPager->pVfs,0,pFile,vfsFlags,0);
  //assert( rc!=SQLITE_OK || isOpen(pFile) );
  return rc;
}

//Set the busy handler function.
//The pager invokes the busy-handler if sqlite3OsLock() returns
//SQLITE_BUSY when trying to upgrade from no-lock to a SHARED lock,
//or when trying to upgrade from a RESERVED lock to an EXCLUSIVE
//lock. It does *not* invoke the busy handler when upgrading from
//SHARED to RESERVED, or when upgrading from SHARED to EXCLUSIVE
//(which occurs during hot-journal rollback). Summary:
//  Transition                        | Invokes xBusyHandler
//  --------------------------------------------------------
//  NO_LOCK       -> SHARED_LOCK      | Yes
//  SHARED_LOCK   -> RESERVED_LOCK    | No
//  SHARED_LOCK   -> EXCLUSIVE_LOCK   | No
//  RESERVED_LOCK -> EXCLUSIVE_LOCK   | Yes
//If the busy-handler callback returns non-zero, the lock is
//retried. If it returns zero, then the SQLITE_BUSY error is
//returned to the caller of the pager API function.
U0 sqlite3PagerSetBusyHandler(CPager *pPager, I32 (*xBusyHandler)(U8 *p0), U8 *pBusyHandlerArg)
{
  U8 **ap;
  pPager->xBusyHandler = xBusyHandler;
  pPager->pBusyHandlerArg = pBusyHandlerArg;
  ap = &pPager->xBusyHandler;
  //assert( ((int(*)(void *))(ap[0]))==xBusyHandler );
  //assert( ap[1]==pBusyHandlerArg );
  sqlite3OsFileControlHint(pPager->fd,SQLITE_FCNTL_BUSYHANDLER,ap(U8 *));
}

//Change the page size used by the Pager object. The new page size
//is passed in *pPageSize.
//If the pager is in the error state when this function is called, it
//is a no-op. The value returned is the error state error code (i.e.
//one of SQLITE_IOERR, an SQLITE_IOERR_xxx sub-code or SQLITE_FULL).
//Otherwise, if all of the following are true:
//  * the new page size (value of *pPageSize) is valid (a power
//    of two between 512 and SQLITE_MAX_PAGE_SIZE, inclusive), and
//  * there are no outstanding page references, and
//  * the database is either not an in-memory database or it is
//    an in-memory database that currently consists of zero pages.
//then the pager object page size is set to *pPageSize.
//If the page size is changed, then this function uses sqlite3PageMalloc()
//to obtain a new Pager.pTmpSpace buffer. If this allocation attempt
//fails, SQLITE_NOMEM is returned and the page size remains unchanged.
//In all other cases, SQLITE_OK is returned.
//If the page size is not changed, either because one of the enumerated
//conditions above is not true, the pager was in error state when this
//function was called, or because the memory allocation attempt failed,
//then *pPageSize is set to the old, retained page size before returning.
I32 sqlite3PagerSetPagesize(CPager *pPager, U32 *pPageSize, I32 nReserve)
{
  I64 rc = SQLITE_OK;

  // It is not possible to do a full assert_pager_state() here, as this
  //function may be called from within PagerOpen(), before the state
  //of the Pager object is internally consistent.

  //At one point this function returned an error if the pager was in
  //PAGER_ERROR state. But since PAGER_ERROR state guarantees that
  //there is at least one outstanding page reference, this function
  //is a no-op for that case anyhow.

  I64 pageSize = *pPageSize;
  //assert( pageSize==0 || (pageSize>=512 && pageSize<=SQLITE_MAX_PAGE_SIZE) );
  if ((pPager->memDb == 0 || pPager->dbSize == 0) && sqlite3PcacheRefCount(pPager->pPCache) == 0 &&
      pageSize && pageSize != (pPager->pageSize & 0xFFFFFFFF)) {
    U8 *pNew = NULL;  //New temp space
    I64 nByte = 0;

    if (pPager->eState > PAGER_OPEN && pPager->fd->pMethods != 0) {
      rc = sqlite3OsFileSize(pPager->fd,&nByte);
    }
    if (rc == SQLITE_OK) {
      // 8 bytes of zeroed overrun space is sufficient so that the b-tree
      //cell header parser will never run off the end of the allocation
      pNew = sqlite3PageMalloc(SqI32((pageSize + 8) & 0xFFFFFFFF));
      if (!pNew) {
        rc = SQLITE_NOMEM_BKPT;
      } else {
        MemSet(pNew + pageSize,0,8);
      }
    }

    if (rc == SQLITE_OK) {
      pager_reset(pPager);
      rc = sqlite3PcacheSetPageSize(pPager->pPCache,SqI32(pageSize));
    }
    if (rc == SQLITE_OK) {
      sqlite3PageFree(pPager->pTmpSpace);
      pPager->pTmpSpace = pNew;
      pPager->dbSize = ((nByte + pageSize - 1)/pageSize) & 0xFFFFFFFF;
      pPager->pageSize = pageSize;
      pPager->lckPgno = ((sqlite3PendingByte & 0xFFFFFFFF)/pageSize + 1) & 0xFFFFFFFF;
    } else {
      sqlite3PageFree(pNew);
    }
  }

  *pPageSize = pPager->pageSize;
  if (rc == SQLITE_OK) {
    if (nReserve < 0) {
      nReserve = pPager->nReserve;
    }
    //assert( nReserve>=0 && nReserve<1000 );
    pPager->nReserve = SqI16(nReserve);
    pagerFixMaplimit(pPager);
  }
  return rc;
}

//Return a pointer to the "temporary page" buffer held internally
//by the pager.  This is a buffer that is big enough to hold the
//entire content of a database page.  This buffer is used internally
//during rollback and will be overwritten whenever a rollback
//occurs.  But other modules are free to use it too, as long as
//no rollbacks are happening.
U8 *sqlite3PagerTempSpace(CPager *pPager)
{
  return pPager->pTmpSpace;
}

//Attempt to set the maximum database page count if mxPage is positive.
//Make no changes if mxPage is zero or negative.  And never reduce the
//maximum page count below the current size of the database.
//Regardless of mxPage, return the current maximum page count.
U32 sqlite3PagerMaxPageCount(CPager *pPager, U32 mxPage)
{
  if (mxPage > 0) {
    pPager->mxPgno = mxPage;
  }
  //assert( pPager->eState!=PAGER_OPEN );  //Called only by OP_MaxPgcnt
  // assert( pPager->mxPgno>=pPager->dbSize );
  // OP_MaxPgcnt ensures that the parameter passed to this function is not
  //less than the total number of valid pages in the database. But this
  //may be less than Pager.dbSize, and so the assert() above is not valid
  return pPager->mxPgno;
}

//Read the first N bytes from the beginning of the file into memory
//that pDest points to.
//If the pager was opened on a transient file (zFilename==""), or
//opened on a file less than N bytes in size, the output buffer is
//zeroed and SQLITE_OK returned. The rationale for this is that this
//function is used to read database headers, and a new transient or
//zero sized database has a header than consists entirely of zeroes.
//If any IO error apart from SQLITE_IOERR_SHORT_READ is encountered,
//the error code is returned to the caller and the contents of the
//output buffer undefined.
I32 sqlite3PagerReadFileheader(CPager *pPager, I32 N, U8 *pDest)
{
  I64 rc = SQLITE_OK;
  MemSet(pDest,0,N);
  //assert( isOpen(pPager->fd) || pPager->tempFile );

  // This routine is only called by btree immediately after creating
  //the Pager object.  There has not been an opportunity to transition
  //to WAL mode yet.
  //assert( !pagerUseWal(pPager) );

  if (pPager->fd->pMethods != 0) {
    rc = sqlite3OsRead(pPager->fd,pDest,N,0);
    if (rc == SQLITE_IOERR_SHORT_READ) {
      rc = SQLITE_OK;
    }
  }
  return rc;
}

//This function may only be called when a read-transaction is open on
//the pager. It returns the total number of pages in the database.
//However, if the file is between 1 and <page-size> bytes in size, then
//this is considered a 1 page file.
U0 sqlite3PagerPagecount(CPager *pPager, I32 *pnPage)
{
  //assert( pPager->eState>=PAGER_READER );
  //assert( pPager->eState!=PAGER_WRITER_FINISHED );
  *pnPage = SqI32(pPager->dbSize);
}

//Try to obtain a lock of type locktype on the database file. If
//a similar or greater lock is already held, this function is a no-op
//(returning SQLITE_OK immediately).
//Otherwise, attempt to obtain the lock using sqlite3OsLock(). Invoke
//the busy callback if the lock is currently not available. Repeat
//until the busy callback returns false or until the attempt to
//obtain the lock succeeds.
//Return SQLITE_OK on success and an error code if we cannot obtain
//the lock. If the lock is obtained successfully, set the Pager.state
//variable to locktype before returning.
I32 pager_wait_on_lock(CPager *pPager, I32 locktype)
{
  I64 rc;  //Return code

  // Check that this is either a no-op (because the requested lock is
  //already held), or one of the transitions that the busy-handler
  //may be invoked during, according to the comment above
  //sqlite3PagerSetBusyhandler().
  //assert( (pPager->eLock>=locktype)
  //       || (pPager->eLock==NO_LOCK && locktype==SHARED_LOCK)
  //       || (pPager->eLock==RESERVED_LOCK && locktype==EXCLUSIVE_LOCK)
  //  );

  do {
    rc = pagerLockDb(pPager,locktype);
  } while (rc == SQLITE_BUSY && pPager->xBusyHandler(pPager->pBusyHandlerArg));
  return rc;
}

//Truncate the in-memory database file image to nPage pages. This
//function does not actually modify the database file on disk. It
//just sets the internal state of the pager object so that the
//truncation will be done when the current transaction is committed.
//This function is only called right before committing a transaction.
//Once this function has been called, the transaction must either be
//rolled back or committed. It is not safe to call this function and
//then continue writing to the database.
U0 sqlite3PagerTruncateImage(CPager *pPager, U32 nPage)
{
  //assert( pPager->dbSize>=nPage || CORRUPT_DB );
  //assert( pPager->eState>=PAGER_WRITER_CACHEMOD );
  pPager->dbSize = nPage;

  // At one point the code here called assertTruncateConstraint() to
  //ensure that all pages being truncated away by this operation are,
  //if one or more savepoints are open, present in the savepoint
  //journal so that they can be restored if the savepoint is rolled
  //back. This is no longer necessary as this function is now only
  //called right before committing a transaction. So although the
  //Pager object may still have open savepoints (Pager.nSavepoint!=0),
  //they cannot be rolled back. So the assertTruncateConstraint() call
  //is no longer correct.
}

//This function is called before attempting a hot-journal rollback. It
//syncs the journal file to disk, then sets pPager->journalHdr to the
//size of the journal file so that the pager_playback() routine knows
//that the entire journal file has been synced.
//Syncing a hot-journal to disk before attempting to roll it back ensures
//that if a power-failure occurs during the rollback, the process that
//attempts rollback following system recovery sees the same journal
//content as this process.
//If everything goes as planned, SQLITE_OK is returned. Otherwise,
//an SQLite error code.
I32 pagerSyncHotJournal(CPager *pPager)
{
  I64 rc = SQLITE_OK;
  if (!pPager->noSync) {
    rc = sqlite3OsSync(pPager->jfd,SQLITE_SYNC_NORMAL);
  }
  if (rc == SQLITE_OK) {
    rc = sqlite3OsFileSize(pPager->jfd,&pPager->journalHdr);
  }
  return rc;
}

//Release a reference to page pPg. pPg must have been returned by an
//earlier call to pagerAcquireMapPage().
U0 pagerReleaseMapPage(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  pPager->nMmapOut--;
  pPg->pDirty = pPager->pMmapFreelist;
  pPager->pMmapFreelist = pPg;

  //assert( pPager->fd->pMethods->iVersion>=3 );
  sqlite3OsUnfetch(pPager->fd,((pPg->pgno - 1) & 0xFFFFFFFF)*pPager->pageSize,pPg->pData);
}

//Free all PgHdr objects stored in the Pager.pMmapFreelist list.
U0 pagerFreeMapHdrs(CPager *pPager)
{
  CPgHdr *p;
  CPgHdr *pNext;
  for (p = pPager->pMmapFreelist; p; p = pNext) {
    pNext = p->pDirty;
    sqlite3_free(p);
  }
}

// Verify that the database file has not be deleted or renamed out from
//under the pager.  Return SQLITE_OK if the database is still where it ought
//to be on disk.  Return non-zero (SQLITE_READONLY_DBMOVED or some other error
//code from sqlite3OsAccess()) if the database has gone missing.
I32 databaseIsUnmoved(CPager *pPager)
{
  I32 bHasMoved = 0;
  I64 rc;

  if (pPager->tempFile) {
    return SQLITE_OK;
  }
  if (pPager->dbSize == 0) {
    return SQLITE_OK;
  }
  //assert( pPager->zFilename && pPager->zFilename[0] );
  rc = sqlite3OsFileControl(pPager->fd,SQLITE_FCNTL_HAS_MOVED,&bHasMoved);
  if (rc == SQLITE_NOTFOUND) {
    // If the HAS_MOVED file-control is unimplemented, assume that the file
    //has not been moved.  That is the historical behavior of SQLite: prior to
    //version 3.8.3, it never checked
    rc = SQLITE_OK;
  } else if (rc == SQLITE_OK && bHasMoved) {
    rc = SQLITE_READONLY_DBMOVED;
  }
  return rc;
}

//Shutdown the page cache.  Free all memory and close all files.
//If a transaction was in progress when this routine is called, that
//transaction is rolled back.  All outstanding pages are invalidated
//and their memory is freed.  Any attempt to use a page associated
//with this page cache after this function returns will likely
//result in a coredump.
//This function always succeeds. If a transaction is active an attempt
//is made to roll it back. If an error occurs during the rollback
//a hot journal may be left in the filesystem but no error is returned
//to the caller.
I32 sqlite3PagerClose(CPager *pPager, Csqlite3 *db)
{
  U8 *pTmp = pPager->pTmpSpace;
  //assert( db || pagerUseWal(pPager)==0 );
  //assert( assert_pager_state(pPager) );
  sqlite3BeginBenignMalloc();
  pagerFreeMapHdrs(pPager);
  // pPager->errCode = 0;
  pPager->exclusiveMode = 0;

  pager_reset(pPager);
  if (pPager->memDb) {
    pager_unlock(pPager);
  } else {
    // If it is open, sync the journal file before calling UnlockAndRollback.
    //If this is not done, then an unsynced portion of the open journal
    //file may be played back into the database. If a power failure occurs
    //while this is happening, the database could become corrupt.

    //If an error occurs while trying to sync the journal, shift the pager
    //into the ERROR state. This causes UnlockAndRollback to unlock the
    //database and close the journal file without attempting to roll it
    //back or finalize it. The next database user will have to do hot-journal
    //rollback before accessing the database file.
    if (pPager->jfd->pMethods != 0) {
      pager_error(pPager,pagerSyncHotJournal(pPager));
    }
    pagerUnlockAndRollback(pPager);
  }
  sqlite3EndBenignMalloc();
  sqlite3OsClose(pPager->jfd);
  sqlite3OsClose(pPager->fd);
  sqlite3PageFree(pTmp);
  sqlite3PcacheClose(pPager->pPCache);
  //assert( !pPager->aSavepoint && !pPager->pInJournal );
  //assert( !isOpen(pPager->jfd) && !isOpen(pPager->sjfd) );

  sqlite3_free(pPager);
  no_warn db;
  return SQLITE_OK;
}

//Increment the reference count for page pPg.
U0 sqlite3PagerRef(CPgHdr *pPg)
{
  sqlite3PcacheRef(pPg);
}

//Sync the journal. In other words, make sure all the pages that have
//been written to the journal have actually reached the surface of the
//disk and can be restored in the event of a hot-journal rollback.
//If the Pager.noSync flag is set, then this function is a no-op.
//Otherwise, the actions required depend on the journal-mode and the
//device characteristics of the file-system, as follows:
//  * If the journal file is an in-memory journal file, no action need
//    be taken.
//  * Otherwise, if the device does not support the SAFE_APPEND property,
//    then the nRec field of the most recently written journal header
//    is updated to contain the number of journal records that have
//    been written following it. If the pager is operating in full-sync
//    mode, then the journal file is synced before this field is updated.
//  * If the device does not support the SEQUENTIAL property, then
//    journal file is synced.
//Or, in pseudo-code:
//  if( NOT <in-memory journal> ){
//    if( NOT SAFE_APPEND ){
//      if( <full-sync mode> ) xSync(<journal file>);
//      <update nRec field>
//    }
//    if( NOT SEQUENTIAL ) xSync(<journal file>);
//  }
//If successful, this routine clears the PGHDR_NEED_SYNC flag of every
//page currently held in memory before returning SQLITE_OK. If an IO
//error is encountered, then the IO error code is returned to the caller.
I32 syncJournal(CPager *pPager, I32 newHdr)
{
  I64 sq_t1;
  I64 rc;  //Return code

  //assert( pPager->eState==PAGER_WRITER_CACHEMOD
  //       || pPager->eState==PAGER_WRITER_DBMOD
  //  );
  //assert( assert_pager_state(pPager) );
  //assert( !pagerUseWal(pPager) );

  rc = sqlite3PagerExclusiveLock(pPager);
  if (rc != SQLITE_OK) {
    return rc;
  }

  if (!pPager->noSync) {
    //assert( !pPager->tempFile );
    if (pPager->jfd->pMethods != 0 && pPager->journalMode != PAGER_JOURNALMODE_MEMORY) {
      I64 iDc = sqlite3OsDeviceCharacteristics(pPager->fd);
      //assert( isOpen(pPager->jfd) );

      if (0 == (iDc & SQLITE_IOCAP_SAFE_APPEND)) {
        // This block deals with an obscure problem. If the last connection
        //that wrote to this database was operating in persistent-journal
        //mode, then the journal file may at this point actually be larger
        //than Pager.journalOff bytes. If the next thing in the journal
        //file happens to be a journal-header (written as part of the
        //previous connection's transaction), and a crash or power-failure
        //occurs after nRec is updated but before this connection writes
        //anything else to the journal file (or commits/rolls back its
        //transaction), then SQLite may become confused when doing the
        //hot-journal rollback following recovery. It may roll back all
        //of this connections data, then proceed to rolling back the old,
        //out-of-date data that follows it. Database corruption.

        //To work around this, if the journal file does appear to contain
        //a valid header following Pager.journalOff, then write a 0x00
        //byte to the start of it to prevent it from being recognized.

        //Variable iNextHdrOffset is set to the offset at which this
        //problematic header will occur, if it exists. aMagic is used
        //as a temporary buffer to inspect the first couple of bytes of
        //the potential journal header.
        I64 iNextHdrOffset;
        U8 aMagic[8];
        U8 zHeader[12];

        MemCpy(zHeader,aJournalMagic,8);
        sqlite3Put4byte(&zHeader[8],pPager->nRec & 0xFFFFFFFF);

        iNextHdrOffset = journalHdrOffset(pPager);
        rc = sqlite3OsRead(pPager->jfd,aMagic,8,iNextHdrOffset);
        if (rc == SQLITE_OK && 0 == SqMemCmp(aMagic,aJournalMagic,8)) {
          rc = sqlite3OsWrite(pPager->jfd,&syncJournal_zerobyte,1,iNextHdrOffset);
        }
        if (rc != SQLITE_OK && rc != SQLITE_IOERR_SHORT_READ) {
          return rc;
        }

        // Write the nRec value into the journal file header. If in
        //full-synchronous mode, sync the journal first. This ensures that
        //all data has really hit the disk before nRec is updated to mark
        //it as a candidate for rollback.

        //This is not required if the persistent media supports the
        //SAFE_APPEND property. Because in this case it is not possible
        //for garbage data to be appended to the file, the nRec field
        //is populated with 0xFFFFFFFF when the journal header is written
        //and never needs to be updated.
        if (pPager->fullSync && 0 == (iDc & SQLITE_IOCAP_SEQUENTIAL)) {
          rc = sqlite3OsSync(pPager->jfd,pPager->syncFlags);
          if (rc != SQLITE_OK) {
            return rc;
          }
        }
        rc = sqlite3OsWrite(pPager->jfd,zHeader,12,pPager->journalHdr);
        if (rc != SQLITE_OK) {
          return rc;
        }
      }
      if (0 == (iDc & SQLITE_IOCAP_SEQUENTIAL)) {
        if (pPager->syncFlags == SQLITE_SYNC_FULL) {
          sq_t1 = SQLITE_SYNC_DATAONLY;
        } else {
          sq_t1 = 0;
        }
        rc = sqlite3OsSync(pPager->jfd,pPager->syncFlags | sq_t1);
        if (rc != SQLITE_OK) {
          return rc;
        }
      }

      pPager->journalHdr = pPager->journalOff;
      if (newHdr && 0 == (iDc & SQLITE_IOCAP_SAFE_APPEND)) {
        pPager->nRec = 0;
        rc = writeJournalHdr(pPager);
        if (rc != SQLITE_OK) {
          return rc;
        }
      }
    } else {
      pPager->journalHdr = pPager->journalOff;
    }
  }

  // Unless the pager is in noSync mode, the journal file was just
  //successfully synced. Either way, clear the PGHDR_NEED_SYNC flag on
  //all pages.
  sqlite3PcacheClearSyncFlags(pPager->pPCache);
  pPager->eState = PAGER_WRITER_DBMOD;
  //assert( assert_pager_state(pPager) );
  return SQLITE_OK;
}

//The argument is the first in a linked list of dirty pages connected
//by the PgHdr.pDirty pointer. This function writes each one of the
//in-memory pages in the list to the database file. The argument may
//be NULL, representing an empty list. In this case this function is
//a no-op.
//The pager must hold at least a RESERVED lock when this function
//is called. Before writing anything to the database file, this lock
//is upgraded to an EXCLUSIVE lock. If the lock cannot be obtained,
//SQLITE_BUSY is returned and no data is written to the database file.
//If the pager is a temp-file pager and the actual file-system file
//is not yet open, it is created and opened before any data is
//written out.
//Once the lock has been upgraded and, if necessary, the file opened,
//the pages are written out to the database file in list order. Writing
//a page is skipped if it meets either of the following criteria:
//  * The page number is greater than Pager.dbSize, or
//  * The PGHDR_DONT_WRITE flag is set on the page.
//If writing out a page causes the database file to grow, Pager.dbFileSize
//is updated accordingly. If page 1 is written out, then the value cached
//in Pager.dbFileVers[] is updated to match the new value stored in
//the database file.
//If everything is successful, SQLITE_OK is returned. If an IO error
//occurs, an IO error code is returned. Or, if the EXCLUSIVE lock cannot
//be obtained, SQLITE_BUSY is returned.
I32 pager_write_pagelist(CPager *pPager, CPgHdr *pList)
{
  I64 rc = SQLITE_OK;  //Return code

  // This function is only called for rollback pagers in WRITER_DBMOD state.
  //assert( !pagerUseWal(pPager) );
  //assert( pPager->tempFile || pPager->eState==PAGER_WRITER_DBMOD );
  //assert( pPager->eLock==EXCLUSIVE_LOCK );
  //assert( isOpen(pPager->fd) || pList->pDirty==0 );

  // If the file is a temp-file has not yet been opened, open it now. It
  //is not possible for rc to be other than SQLITE_OK if this branch
  //is taken, as pager_wait_on_lock() is a no-op for temp-files.
  if (!(pPager->fd->pMethods != 0)) {
    //assert( pPager->tempFile && rc==SQLITE_OK );
    rc = pagerOpentemp(pPager,pPager->fd,SqI32(pPager->vfsFlags));
  }

  // Before the first write, give the VFS a hint of what the final
  //file size will be.
  //assert( rc!=SQLITE_OK || isOpen(pPager->fd) );
  if (rc == SQLITE_OK && pPager->dbHintSize < pPager->dbSize && (pList->pDirty ||
      pList->pgno > pPager->dbHintSize)) {
    I64 szFile = pPager->pageSize*pPager->dbSize;
    sqlite3OsFileControlHint(pPager->fd,SQLITE_FCNTL_SIZE_HINT,&szFile);
    pPager->dbHintSize = pPager->dbSize;
  }

  while (rc == SQLITE_OK && pList) {
    I64 pgno = pList->pgno;

    // If there are dirty pages in the page cache with page numbers greater
    //than Pager.dbSize, this means sqlite3PagerTruncateImage() was called to
    //make the file smaller (presumably by auto-vacuum code). Do not write
    //any such pages to the file.

    //Also, do not write out any page that has the PGHDR_DONT_WRITE flag
    //set (set by sqlite3PagerDontWrite()).
    if (pgno <= pPager->dbSize && 0 == (pList->flags & PGHDR_DONT_WRITE)) {
      I64 offset_ = ((pgno - 1) & 0xFFFFFFFF)*pPager->pageSize;  //Offset to write
      U8 *pData;  //Data to write

      //assert( (pList->flags&PGHDR_NEED_SYNC)==0 );
      if (pList->pgno == 1) {
        pager_write_changecounter(pList);
      }

      pData = pList->pData;

      // Write out the page data.
      rc = sqlite3OsWrite(pPager->fd,pData,SqI32(pPager->pageSize),offset_);

      // If page 1 was just written, update Pager.dbFileVers to match
      //the value now stored in the database file. If writing this
      //page caused the database file to grow, update dbFileSize.
      if (pgno == 1) {
        MemCpy(&pPager->dbFileVers,&pData[24],16);
      }
      if (pgno > pPager->dbFileSize) {
        pPager->dbFileSize = pgno;
      }
      pPager->aStat[PAGER_STAT_WRITE]++;

      // Update any backup objects copying the contents of this pager.
      sqlite3BackupUpdate(pPager->pBackup,pgno,pList->pData);

    } else {
    }
    pList = pList->pDirty;
  }

  return rc;
}

//Ensure that the sub-journal file is open. If it is already open, this
//function is a no-op.
//SQLITE_OK is returned if everything goes according to plan. An
//SQLITE_IOERR_XXX error code is returned if a call to sqlite3OsOpen()
//fails.
I32 openSubJournal(CPager *pPager)
{
  I64 rc = SQLITE_OK;
  if (!(pPager->sjfd->pMethods != 0)) {
    I64 flags = SQLITE_OPEN_SUBJOURNAL | SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_DELETEONCLOSE;
    I64 nStmtSpill = sqlite3Config.nStmtSpill;
    if (pPager->journalMode == PAGER_JOURNALMODE_MEMORY || pPager->subjInMemory) {
      nStmtSpill = -1;
    }
    rc = sqlite3JournalOpen(pPager->pVfs,0,pPager->sjfd,flags,nStmtSpill);
  }
  return rc;
}

//Append a record of the current state of page pPg to the sub-journal.
//If successful, set the bit corresponding to pPg->pgno in the bitvecs
//for all open savepoints before returning.
//This function returns SQLITE_OK if everything is successful, an IO
//error code if the attempt to write to the sub-journal fails, or
//SQLITE_NOMEM if a malloc fails while setting a bit in a savepoint
//bitvec.
I32 subjournalPage(CPgHdr *pPg)
{
  I64 rc = SQLITE_OK;
  CPager *pPager = pPg->pPager;
  if (pPager->journalMode != PAGER_JOURNALMODE_OFF) {
    // Open the sub-journal, if it has not already been opened
    //assert( pPager->useJournal );
    //assert( isOpen(pPager->jfd) || pagerUseWal(pPager) );
    //assert( isOpen(pPager->sjfd) || pPager->nSubRec==0 );
    //assert( pagerUseWal(pPager)
    //         || pageInJournal(pPager, pPg)
    //         || pPg->pgno>pPager->dbOrigSize
    //    );
    rc = openSubJournal(pPager);

    // If the sub-journal was opened successfully (or was already open),
    //write the journal record into the file.
    if (rc == SQLITE_OK) {
      U8 *pData = pPg->pData;
      I64 offset_ = pPager->nSubRec*(4 + pPager->pageSize);
      U8 *pData2;
      pData2 = pData;
      rc = write32bits(pPager->sjfd,offset_,pPg->pgno);
      if (rc == SQLITE_OK) {
        rc = sqlite3OsWrite(pPager->sjfd,pData2,SqI32(pPager->pageSize),offset_ + 4);
      }
    }
  }
  if (rc == SQLITE_OK) {
    pPager->nSubRec++;
    //assert( pPager->nSavepoint>0 );
    rc = addToSavepointBitvecs(pPager,pPg->pgno);
  }
  return rc;
}

I32 subjournalPageIfRequired(CPgHdr *pPg)
{
  if (subjRequiresPage(pPg)) {
    return subjournalPage(pPg);
  } else {
    return SQLITE_OK;
  }
}

//This function is called by the pcache layer when it has reached some
//soft memory limit. The first argument is a pointer to a Pager object
//(cast as a void*). The pager is always 'purgeable' (not an in-memory
//database). The second argument is a reference to a page that is
//currently dirty but has no outstanding references. The page
//is always associated with the Pager object passed as the first
//argument.
//The job of this function is to make pPg clean by writing its contents
//out to the database file, if possible. This may involve syncing the
//journal file.
//If successful, sqlite3PcacheMakeClean() is called on the page and
//SQLITE_OK returned. If an IO error occurs while trying to make the
//page clean, the IO error code is returned. If the page cannot be
//made clean for some other reason, but no error occurs, then SQLITE_OK
//is returned by sqlite3PcacheMakeClean() is not called.
I32 pagerStress(U8 *p, CPgHdr *pPg)
{
  CPager *pPager = p(CPager *);
  I64 rc = SQLITE_OK;

  //assert( pPg->pPager==pPager );
  //assert( pPg->flags&PGHDR_DIRTY );

  // The doNotSpill NOSYNC bit is set during times when doing a sync of
  //journal (and adding a new header) is not allowed.  This occurs
  //during calls to sqlite3PagerWrite() while trying to journal multiple
  //pages belonging to the same sector.

  //The doNotSpill ROLLBACK and OFF bits inhibits all cache spilling
  //regardless of whether or not a sync is required.  This is set during
  //a rollback or by user request, respectively.

  //Spilling is also prohibited when in an error state since that could
  //lead to database corruption.   In the current implementation it
  //is impossible for sqlite3PcacheFetch() to be called with createFlag==3
  //while in the error state, hence it is impossible for this routine to
  //be called in the error state.  Nevertheless, we include a NEVER()
  //test for the error state as a safeguard against future changes.
  if (pPager->errCode) {
    return SQLITE_OK;
  }
  if (pPager->doNotSpill && ((pPager->doNotSpill & (SPILLFLAG_ROLLBACK | SPILLFLAG_OFF)) != 0 ||
      (pPg->flags & PGHDR_NEED_SYNC) != 0)) {
    return SQLITE_OK;
  }

  pPager->aStat[PAGER_STAT_SPILL]++;
  pPg->pDirty = 0;
  if (0) {
    // Write a single frame for this page to the log.
    rc = subjournalPageIfRequired(pPg);
    if (rc == SQLITE_OK) {
      rc = 0;
    }
  } else {
    // Sync the journal file if required.
    if ((pPg->flags & PGHDR_NEED_SYNC) || pPager->eState == PAGER_WRITER_CACHEMOD) {
      rc = syncJournal(pPager,1);
    }

    // Write the contents of the page out to the database file.
    if (rc == SQLITE_OK) {
      //assert( (pPg->flags&PGHDR_NEED_SYNC)==0 );
      rc = pager_write_pagelist(pPager,pPg);
    }
  }

  // Mark the page as clean.
  if (rc == SQLITE_OK) {
    sqlite3PcacheMakeClean(pPg);
  }

  return pager_error(pPager,rc);
}

//Flush all unreferenced dirty pages to disk.
I32 sqlite3PagerFlush(CPager *pPager)
{
  I64 rc = pPager->errCode;
  if (!pPager->memDb) {
    CPgHdr *pList = sqlite3PcacheDirtyList(pPager->pPCache);
    //assert( assert_pager_state(pPager) );
    while (rc == SQLITE_OK && pList) {
      CPgHdr *pNext = pList->pDirty;
      if (pList->nRef == 0) {
        rc = pagerStress(pPager(U8 *),pList);
      }
      pList = pNext;
    }
  }

  return rc;
}

//Allocate and initialize a new Pager object and put a pointer to it
//in *ppPager. The pager should eventually be freed by passing it
//to sqlite3PagerClose().
//The zFilename argument is the path to the database file to open.
//If zFilename is NULL then a randomly-named temporary file is created
//and used as the file to be cached. Temporary files are be deleted
//automatically when they are closed. If zFilename is ":memory:" then
//all information is held in cache. It is never written to disk.
//This can be used to implement an in-memory database.
//The nExtra parameter specifies the number of bytes of space allocated
//along with each page reference. This space is available to the user
//via the sqlite3PagerGetExtra() API.  When a new page is allocated, the
//first 8 bytes of this space are zeroed but the remainder is uninitialized.
//(The extra space is used by btree as the MemPage object.)
//The flags argument is used to specify properties that affect the
//operation of the pager. It should be passed some bitwise combination
//of the PAGER_* flags.
//The vfsFlags parameter is a bitmask to pass to the flags parameter
//of the xOpen() method of the supplied VFS when opening files.
//If the pager object is allocated and the specified file opened
//successfully, SQLITE_OK is returned and *ppPager set to point to
//the new pager object. If an error occurs, *ppPager is set to NULL
//and error code returned. This function may return SQLITE_NOMEM
//(sqlite3Malloc() is used to allocate memory), SQLITE_CANTOPEN or
//various SQLITE_IO_XXX errors.
I32 sqlite3PagerOpen(Csqlite3_vfs *pVfs, CPager **ppPager, U8 *zFilename, I32 nExtra, I32 flags,
    I32 vfsFlags, U0 (*xReinit)(CPgHdr *p0))
{
  I32 (*sq_t1)(U8 *p0,CPgHdr *p1);
  U8 *pPtr;
  CPager *pPager = 0;  //Pager object to allocate and return
  I64 rc = SQLITE_OK;  //Return code
  I64 tempFile = 0;  //True for temp files (incl. in-memory files)
  I64 memDb = 0;  //True if this is an in-memory file
  I64 memJM = 0;  //Memory journal mode
  I64 readOnly = 0;  //True if this is a read-only file
  I64 journalFileSize;  //Bytes to allocate for each journal fd
  U8 *zPathname = 0;  //Full path to database file
  I64 nPathname = 0;  //Number of bytes in zPathname
  I64 useJournal = (flags & PAGER_OMIT_JOURNAL) == 0;  //False to omit journal
  I64 pcacheSize = sqlite3PcacheSize();  //Bytes to allocate for PCache
  U32 szPageDflt = SQLITE_DEFAULT_PAGE_SIZE;  //Default page size
  U8 *zUri = 0;  //URI args to copy
  I64 nUriByte = 1;  //Number of bytes of URI args at *zUri

  // Figure out how much space is required for each journal file-handle
  //(there are two of them, the main journal and the sub-journal).
  journalFileSize = (sqlite3JournalSize(pVfs) + 7) & -8;

  // Set the output variable to NULL in case an error occurs.
  *ppPager = 0;

  if (flags & PAGER_MEMORY) {
    memDb = 1;
    if (zFilename && zFilename[0]) {
      zPathname = sqlite3DbStrDup(0,zFilename);
      if (zPathname == 0) {
        return SQLITE_NOMEM_BKPT;
      }
      nPathname = sqlite3Strlen30(zPathname);
      zFilename = 0;
    }
  }

  // Compute and store the full pathname in an allocated buffer pointed
  //to by zPathname, length nPathname. Or, if this is a temporary file,
  //leave both nPathname and zPathname set to 0.
  if (zFilename && zFilename[0]) {
    U8 *z;
    nPathname = pVfs->mxPathname + 1;
    zPathname = sqlite3DbMallocRaw(0,2*nPathname);
    if (zPathname == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    zPathname[0] = 0;  //Make sure initialized even if FullPathname() fails
    rc = sqlite3OsFullPathname(pVfs,zFilename,nPathname,zPathname);
    if (rc != SQLITE_OK) {
      if (rc == SQLITE_OK_SYMLINK) {
        if (vfsFlags & SQLITE_OPEN_NOFOLLOW) {
          rc = SQLITE_CANTOPEN_SYMLINK;
        } else {
          rc = SQLITE_OK;
        }
      }
    }
    nPathname = sqlite3Strlen30(zPathname);
    z = zUri = &zFilename[sqlite3Strlen30(zFilename) + 1];
    while (*z) {
      z += SqStrLen(z) + 1;
      z += SqStrLen(z) + 1;
    }
    nUriByte = SqI32(&z[1] - zUri);
    //assert( nUriByte>=1 );
    if (rc == SQLITE_OK && nPathname + 8 > pVfs->mxPathname) {
      // This branch is taken when the journal path required by
      //the database being opened will be more than pVfs->mxPathname
      //bytes in length. This means the database cannot be opened,
      //as it will not be possible to open the journal file or even
      //check for a hot-journal before reading.
      rc = sqlite3CantopenError(SQLITE_CANTOPEN_BKPT);
    }
    if (rc != SQLITE_OK) {
      sqlite3DbFree(0,zPathname);
      return rc;
    }
  }

  // Allocate memory for the Pager structure, PCache object, the
  //three file descriptors, the database file name and the journal
  //file name. The layout in memory is as follows:

  //    Pager object                    (sizeof(Pager) bytes)
  //    PCache object                   (sqlite3PcacheSize() bytes)
  //    Database file handle            (pVfs->szOsFile bytes)
  //    Sub-journal file handle         (journalFileSize bytes)
  //    Main journal file handle        (journalFileSize bytes)
  //    Ptr back to the Pager           (sizeof(Pager*) bytes)
  //    \0\0\0\0 database prefix        (4 bytes)
  //    Database file name              (nPathname+1 bytes)
  //    URI query parameters            (nUriByte bytes)
  //    Journal filename                (nPathname+8+1 bytes)
  //    WAL filename                    (nPathname+4+1 bytes)
  //    \0\0\0 terminator               (3 bytes)

  //Some 3rd-party software, over which we have no control, depends on
  //the specific order of the filenames and the \0 separators between them
  //so that it can (for example) find the database filename given the WAL
  //filename without using the sqlite3_filename_database() API.  This is a
  //misuse of SQLite and a bug in the 3rd-party software, but the 3rd-party
  //software is in widespread use, so we try to avoid changing the filename
  //order and formatting if possible.  In particular, the details of the
  //filename format expected by 3rd-party software should be as follows:

  //  - Main Database Path
  //  - \0
  //  - Multiple URI components consisting of:
  //    - Key
  //    - \0
  //    - Value
  //    - \0
  //  - \0
  //  - Journal Path
  //  - \0
  //  - WAL Path (zWALName)
  //  - \0

  //The sqlite3_create_filename() interface and the databaseFilename() utility
  //that is used by sqlite3_filename_database() and kin also depend on the
  //specific formatting and order of the various filenames, so if the format
  //changes here, be sure to change it there as well.
  //assert( SQLITE_PTRSIZE==sizeof(Pager*) );
  pPtr = sqlite3MallocZero(((sizeof(CPager) + 7) & 0xFFFFFFFFFFFFFFF8) + ((pcacheSize + 7) & -8) + ((pVfs->szOsFile + 7) & -8) + journalFileSize*2 + SQLITE_PTRSIZE + 4 + nPathname + 1 + nUriByte + nPathname + 8 + 1 + 3);
  //assert( EIGHT_BYTE_ALIGNMENT(SQLITE_INT_TO_PTR(journalFileSize)) );
  if (!pPtr) {
    sqlite3DbFree(0,zPathname);
    return SQLITE_NOMEM_BKPT;
  }
  pPager = pPtr(CPager *);
  pPtr += (sizeof(CPager) + 7) & 0xFFFFFFFFFFFFFFF8;
  pPager->pPCache = pPtr(CPCache *);
  pPtr += (pcacheSize + 7) & -8;
  pPager->fd = pPtr(Csqlite3_file *);
  pPtr += (pVfs->szOsFile + 7) & -8;
  pPager->sjfd = pPtr(Csqlite3_file *);
  pPtr += journalFileSize;
  pPager->jfd = pPtr(Csqlite3_file *);
  pPtr += journalFileSize;
  //assert( EIGHT_BYTE_ALIGNMENT(pPager->jfd) );
  MemCpy(pPtr,&pPager,SQLITE_PTRSIZE);
  pPtr += SQLITE_PTRSIZE;

  // Fill in the Pager.zFilename and pPager.zQueryParam fields
  pPtr += 4;  //Skip zero prefix
  pPager->zFilename = pPtr;
  if (nPathname > 0) {
    MemCpy(pPtr,zPathname,nPathname);
    pPtr += nPathname + 1;
    if (zUri) {
      MemCpy(pPtr,zUri,nUriByte);
      pPtr += nUriByte;
    } else {
      pPtr++;
    }
  }

  // Fill in Pager.zJournal
  if (nPathname > 0) {
    pPager->zJournal = pPtr;
    MemCpy(pPtr,zPathname,nPathname);
    pPtr += nPathname;
    MemCpy(pPtr,"-journal",8);
    pPtr += 8 + 1;

  } else {
    pPager->zJournal = 0;
  }

  //Suppress warning about unused pPtr value

  if (nPathname) {
    sqlite3DbFree(0,zPathname);
  }
  pPager->pVfs = pVfs;
  pPager->vfsFlags = vfsFlags;

  // Open the pager file.
  if (zFilename && zFilename[0]) {
    I32 fout = 0;  //VFS flags returned by xOpen()
    I64 bImmutable = sqlite3_uri_boolean(pPager->zFilename,"immutable",0);
    if (bImmutable) {
      vfsFlags |= SQLITE_OPEN_READONLY;
      vfsFlags &= ~(SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE);
    }
    rc = sqlite3OsOpen(pVfs,pPager->zFilename,pPager->fd,vfsFlags,&fout);
    if (bImmutable) {
      goto act_like_temp_file;
    }
    //assert( !memDb );
    pPager->memVfs = memJM = (fout & SQLITE_OPEN_MEMORY) != 0;
    readOnly = (fout & SQLITE_OPEN_READONLY) != 0;

    // If the file was successfully opened for read/write access,
    //choose a default page size in case we have to create the
    //database file. The default page size is the maximum of:

    //   + SQLITE_DEFAULT_PAGE_SIZE,
    //   + The value returned by sqlite3OsSectorSize()
    //   + The largest page size that can be written atomically.
    if (rc == SQLITE_OK) {
      I64 iDc = sqlite3OsDeviceCharacteristics(pPager->fd);
      if (!readOnly) {
        setSectorSize(pPager);
        //assert(SQLITE_DEFAULT_PAGE_SIZE<=SQLITE_MAX_DEFAULT_PAGE_SIZE);
        if (szPageDflt < pPager->sectorSize) {
          if (pPager->sectorSize > SQLITE_MAX_DEFAULT_PAGE_SIZE) {
            szPageDflt = SQLITE_MAX_DEFAULT_PAGE_SIZE;
          } else {
            szPageDflt = pPager->sectorSize;
          }
        }

      }
      pPager->noLock = sqlite3_uri_boolean(pPager->zFilename,"nolock",0);
      if ((iDc & SQLITE_IOCAP_IMMUTABLE) != 0) {
        vfsFlags |= SQLITE_OPEN_READONLY;
        goto act_like_temp_file;
      }
    }
  } else {
    // If a temporary file is requested, it is not opened immediately.
    //In this case we accept the default page size and delay actually
    //opening the file until the first call to OsWrite().

    //This branch is also run for an in-memory database. An in-memory
    //database is the same as a temp-file that is never written out to
    //disk and uses an in-memory rollback journal.

    //This branch also runs for files marked as immutable.
act_like_temp_file:
    tempFile = 1;
    pPager->eState = PAGER_READER;  //Pretend we already have a lock
    pPager->eLock = EXCLUSIVE_LOCK;  //Pretend we are in EXCLUSIVE mode
    pPager->noLock = 1;  //Do no locking
    readOnly = vfsFlags & SQLITE_OPEN_READONLY;
    //assert( readOnly==0 || readOnly==1 );
  }

  // The following call to PagerSetPagesize() serves to set the value of
  //Pager.pageSize and to allocate the Pager.pTmpSpace buffer.
  if (rc == SQLITE_OK) {
    //assert( pPager->memDb==0 );
    rc = sqlite3PagerSetPagesize(pPager,&szPageDflt,-1);
  }

  // Initialize the PCache object.
  if (rc == SQLITE_OK) {
    nExtra = (nExtra + 7) & -8;
    //assert( nExtra>=8 && nExtra<1000 );
    if (!memDb) {
      sq_t1 = &pagerStress;
    } else {
      sq_t1 = 0;
    }
    rc = sqlite3PcacheOpen(SqI32(szPageDflt),nExtra,!memDb,sq_t1,pPager(U8 *),pPager->pPCache);
  }

  // If an error occurred above, free the  Pager structure and close the file.
  if (rc != SQLITE_OK) {
    sqlite3OsClose(pPager->fd);
    sqlite3PageFree(pPager->pTmpSpace);
    sqlite3_free(pPager);
    return rc;
  }

  pPager->useJournal = useJournal & 0xFF;
  // pPager->stmtOpen = 0;
  // pPager->stmtInUse = 0;
  // pPager->nRef = 0;
  // pPager->stmtSize = 0;
  // pPager->stmtJSize = 0;
  // pPager->nPage = 0;
  pPager->mxPgno = SQLITE_MAX_PAGE_COUNT;
  // pPager->state = PAGER_UNLOCK;
  // pPager->errMask = 0;
  pPager->tempFile = tempFile & 0xFF;
  //assert( tempFile==PAGER_LOCKINGMODE_NORMAL
  //          || tempFile==PAGER_LOCKINGMODE_EXCLUSIVE );
  //assert( PAGER_LOCKINGMODE_EXCLUSIVE==1 );
  pPager->exclusiveMode = tempFile & 0xFF;
  pPager->changeCountDone = pPager->tempFile;
  pPager->memDb = memDb & 0xFF;
  pPager->readOnly = readOnly & 0xFF;
  //assert( useJournal || pPager->tempFile );
  sqlite3PagerSetFlags(pPager,(SQLITE_DEFAULT_SYNCHRONOUS + 1) | PAGER_CACHESPILL);
  // pPager->pFirst = 0;
  // pPager->pFirstSynced = 0;
  // pPager->pLast = 0;
  pPager->nExtra = nExtra & 0xFFFF;
  pPager->journalSizeLimit = SQLITE_DEFAULT_JOURNAL_SIZE_LIMIT;
  //assert( isOpen(pPager->fd) || tempFile );
  setSectorSize(pPager);
  if (!useJournal) {
    pPager->journalMode = PAGER_JOURNALMODE_OFF;
  } else if (memDb || memJM) {
    pPager->journalMode = PAGER_JOURNALMODE_MEMORY;
  }
  // pPager->xBusyHandler = 0;
  // pPager->pBusyHandlerArg = 0;
  pPager->xReiniter = xReinit;
  setGetterMethod(pPager);
  // memset(pPager->aHash, 0, sizeof(pPager->aHash));
  // pPager->szMmap = SQLITE_DEFAULT_MMAP_SIZE // will be set by btree.c

  *ppPager = pPager;
  return SQLITE_OK;
}

//Return the sqlite3_file for the main database given the name
//of the corresponding WAL or Journal name as passed into
//xOpen.
Csqlite3_file *sqlite3_database_file_object(U8 *zName)
{
  CPager *pPager;
  U8 *p;
  while (zName[-1] != 0 || zName[-2] != 0 || zName[-3] != 0 || zName[-4] != 0) {
    zName--;
  }
  p = zName - 4 - sizeof(U8 *);
  //assert( EIGHT_BYTE_ALIGNMENT(p) );
  pPager = *p(CPager **);
  return pPager->fd;
}

//This function is called while transitioning from PAGER_OPEN to a
//higher state. It tests if there is a hot journal present in
//the file-system for the given pager. A hot journal is one that
//needs to be played back. According to this function, a hot-journal
//file exists if the following criteria are met:
//  * The journal file exists in the file system, and
//  * No process holds a RESERVED or greater lock on the database file, and
//  * The database file itself is greater than 0 bytes in size, and
//  * The first byte of the journal file exists and is not 0x00.
//If the current size of the database file is 0 but a journal file
//exists, that is probably an old journal left over from a prior
//database with the same name. In this case the journal file is
//just deleted using OsDelete, *pExists is set to 0 and SQLITE_OK
//is returned.
//This routine does not check if there is a super-journal filename
//at the end of the file. If there is, and that super-journal file
//does not exist, then the journal file is not really hot. In this
//case this routine will return a false-positive. The pager_playback()
//routine will discover that the journal file is not really hot and
//will not roll it back.
//If a hot-journal file is found to exist, *pExists is set to 1 and
//SQLITE_OK returned. If no hot-journal file is present, *pExists is
//set to 0 and SQLITE_OK returned. If an IO error occurs while trying
//to determine whether or not a hot-journal file exists, the IO error
//code is returned and the value of *pExists is undefined.
I32 hasHotJournal(CPager *pPager, I32 *pExists)
{
  Csqlite3_vfs *pVfs = pPager->pVfs;
  I64 rc = SQLITE_OK;  //Return code
  I32 exists = 1;  //True if a journal file is present
  I64 jrnlOpen = !!(pPager->jfd->pMethods != 0);

  //assert( pPager->useJournal );
  //assert( isOpen(pPager->fd) );
  //assert( pPager->eState==PAGER_OPEN );

  //assert( jrnlOpen==0 || ( sqlite3OsDeviceCharacteristics(pPager->jfd) &
  //    SQLITE_IOCAP_UNDELETABLE_WHEN_OPEN
  //  ));

  *pExists = 0;
  if (!jrnlOpen) {
    rc = sqlite3OsAccess(pVfs,pPager->zJournal,SQLITE_ACCESS_EXISTS,&exists);
  }
  if (rc == SQLITE_OK && exists) {
    I32 locked = 0;  //True if some process holds a RESERVED lock

    // Race condition here:  Another process might have been holding the
    //the RESERVED lock and have a journal open at the sqlite3OsAccess()
    //call above, but then delete the journal and drop the lock before
    //we get to the following sqlite3OsCheckReservedLock() call.  If that
    //is the case, this routine might think there is a hot journal when
    //in fact there is none.  This results in a false-positive which will
    //be dealt with by the playback routine.  Ticket #3883.
    rc = sqlite3OsCheckReservedLock(pPager->fd,&locked);
    if (rc == SQLITE_OK && !locked) {
      U32 nPage;  //Number of pages in database file

      //assert( pPager->tempFile==0 );
      rc = pagerPagecount(pPager,&nPage);
      if (rc == SQLITE_OK) {
        // If the database is zero pages in size, that means that either (1) the
        //journal is a remnant from a prior database with the same name where
        //the database file but not the journal was deleted, or (2) the initial
        //transaction that populates a new database is being rolled back.
        //In either case, the journal file can be deleted.  However, take care
        //not to delete the journal file if it is already open due to
        //journal_mode=PERSIST.
        if (nPage == 0 && !jrnlOpen) {
          sqlite3BeginBenignMalloc();
          if (pagerLockDb(pPager,RESERVED_LOCK) == SQLITE_OK) {
            sqlite3OsDelete(pVfs,pPager->zJournal,0);
            if (!pPager->exclusiveMode) {
              pagerUnlockDb(pPager,SHARED_LOCK);
            }
          }
          sqlite3EndBenignMalloc();
        } else {
          // The journal file exists and no other connection has a reserved
          //or greater lock on the database file. Now check that there is
          //at least one non-zero bytes at the start of the journal file.
          //If there is, then we consider this journal to be hot. If not,
          //it can be ignored.
          if (!jrnlOpen) {
            I32 f = SQLITE_OPEN_READONLY | SQLITE_OPEN_MAIN_JOURNAL;
            rc = sqlite3OsOpen(pVfs,pPager->zJournal,pPager->jfd,f,&f);
          }
          if (rc == SQLITE_OK) {
            U8 first = 0;
            rc = sqlite3OsRead(pPager->jfd,&first,1,0);
            if (rc == SQLITE_IOERR_SHORT_READ) {
              rc = SQLITE_OK;
            }
            if (!jrnlOpen) {
              sqlite3OsClose(pPager->jfd);
            }
            *pExists = first != 0;
          } else if (rc == SQLITE_CANTOPEN) {
            // If we cannot open the rollback journal file in order to see if
            //it has a zero header, that might be due to an I/O error, or
            //it might be due to the race condition described above and in
            //ticket #3883.  Either way, assume that the journal is hot.
            //This might be a false positive.  But if it is, then the
            //automatic journal playback and recovery mechanism will deal
            //with it under an EXCLUSIVE lock where we do not need to
            //worry so much with race conditions.
            *pExists = 1;
            rc = SQLITE_OK;
          }
        }
      }
    }
  }

  return rc;
}

//This function is called to obtain a shared lock on the database file.
//It is illegal to call sqlite3PagerGet() until after this function
//has been successfully called. If a shared-lock is already held when
//this function is called, it is a no-op.
//The following operations are also performed by this function.
//  1) If the pager is currently in PAGER_OPEN state (no lock held
//     on the database file), then an attempt is made to obtain a
//     SHARED lock on the database file. Immediately after obtaining
//     the SHARED lock, the file-system is checked for a hot-journal,
//     which is played back if present. Following any hot-journal
//     rollback, the contents of the cache are validated by checking
//     the 'change-counter' field of the database file header and
//     discarded if they are found to be invalid.
//  2) If the pager is running in exclusive-mode, and there are currently
//     no outstanding references to any pages, and is in the error state,
//     then an attempt is made to clear the error state by discarding
//     the contents of the page cache and rolling back any open journal
//     file.
//If everything is successful, SQLITE_OK is returned. If an IO error
//occurs while locking the database, checking for a hot-journal file or
//rolling back a journal file, the IO error code is returned.
I32 sqlite3PagerSharedLock(CPager *pPager)
{
  I64 rc = SQLITE_OK;  //Return code

  // This routine is only called from b-tree and only when there are no
  //outstanding pages. This implies that the pager state should either
  //be OPEN or READER. READER is only possible if the pager is or was in
  //exclusive access mode.
  //assert( sqlite3PcacheRefCount(pPager->pPCache)==0 );
  //assert( assert_pager_state(pPager) );
  //assert( pPager->eState==PAGER_OPEN || pPager->eState==PAGER_READER );
  //assert( pPager->errCode==SQLITE_OK );

  if (!0 && pPager->eState == PAGER_OPEN) {
    I32 bHotJournal = 1;  //True if there exists a hot journal-file

    //assert( !MEMDB );
    //assert( pPager->tempFile==0 || pPager->eLock==EXCLUSIVE_LOCK );

    rc = pager_wait_on_lock(pPager,SHARED_LOCK);
    if (rc != SQLITE_OK) {
      //assert( pPager->eLock==NO_LOCK || pPager->eLock==UNKNOWN_LOCK );
      goto failed;
    }

    // If a journal file exists, and there is no RESERVED lock on the
    //database file, then it either needs to be played back or deleted.
    if (pPager->eLock <= SHARED_LOCK) {
      rc = hasHotJournal(pPager,&bHotJournal);
    }
    if (rc != SQLITE_OK) {
      goto failed;
    }
    if (bHotJournal) {
      if (pPager->readOnly) {
        rc = SQLITE_READONLY_ROLLBACK;
        goto failed;
      }

      // Get an EXCLUSIVE lock on the database file. At this point it is
      //important that a RESERVED lock is not obtained on the way to the
      //EXCLUSIVE lock. If it were, another process might open the
      //database file, detect the RESERVED lock, and conclude that the
      //database is safe to read while this process is still rolling the
      //hot-journal back.

      //Because the intermediate RESERVED lock is not requested, any
      //other process attempting to access the database file will get to
      //this point in the code and fail to obtain its own EXCLUSIVE lock
      //on the database file.

      //Unless the pager is in locking_mode=exclusive mode, the lock is
      //downgraded to SHARED_LOCK before this function returns.
      rc = pagerLockDb(pPager,EXCLUSIVE_LOCK);
      if (rc != SQLITE_OK) {
        goto failed;
      }

      // If it is not already open and the file exists on disk, open the
      //journal for read/write access. Write access is required because
      //in exclusive-access mode the file descriptor will be kept open
      //and possibly used for a transaction later on. Also, write-access
      //is usually required to finalize the journal in journal_mode=persist
      //mode (and also for journal_mode=truncate on some systems).

      //If the journal does not exist, it usually means that some
      //other connection managed to get in and roll it back before
      //this connection obtained the exclusive lock above. Or, it
      //may mean that the pager was in the error-state when this
      //function was called and the journal file does not exist.
      if (!(pPager->jfd->pMethods != 0) && pPager->journalMode != PAGER_JOURNALMODE_OFF) {
        Csqlite3_vfs *pVfs = pPager->pVfs;
        I32 bExists;  //True if journal file exists
        rc = sqlite3OsAccess(pVfs,pPager->zJournal,SQLITE_ACCESS_EXISTS,&bExists);
        if (rc == SQLITE_OK && bExists) {
          I32 fout = 0;
          I64 f = SQLITE_OPEN_READWRITE | SQLITE_OPEN_MAIN_JOURNAL;
          //assert( !pPager->tempFile );
          rc = sqlite3OsOpen(pVfs,pPager->zJournal,pPager->jfd,f,&fout);
          //assert( rc!=SQLITE_OK || isOpen(pPager->jfd) );
          if (rc == SQLITE_OK && (fout & SQLITE_OPEN_READONLY)) {
            rc = sqlite3CantopenError(65728);
            sqlite3OsClose(pPager->jfd);
          }
        }
      }

      // Playback and delete the journal.  Drop the database write
      //lock and reacquire the read lock. Purge the cache before
      //playing back the hot-journal so that we don't end up with
      //an inconsistent cache.  Sync the hot journal before playing
      //it back since the process that crashed and left the hot journal
      //probably did not sync it and we are required to always sync
      //the journal before playing it back.
      if (pPager->jfd->pMethods != 0) {
        //assert( rc==SQLITE_OK );
        rc = pagerSyncHotJournal(pPager);
        if (rc == SQLITE_OK) {
          rc = pager_playback(pPager,!pPager->tempFile);
          pPager->eState = PAGER_OPEN;
        }
      } else if (!pPager->exclusiveMode) {
        pagerUnlockDb(pPager,SHARED_LOCK);
      }

      if (rc != SQLITE_OK) {
        // This branch is taken if an error occurs while trying to open
        //or roll back a hot-journal while holding an EXCLUSIVE lock. The
        //pager_unlock() routine will be called before returning to unlock
        //the file. If the unlock attempt fails, then Pager.eLock must be
        //set to UNKNOWN_LOCK (see the comment above the #define for
        //UNKNOWN_LOCK above for an explanation).

        //In order to get pager_unlock() to do this, set Pager.eState to
        //PAGER_ERROR now. This is not actually counted as a transition
        //to ERROR state in the state diagram at the top of this file,
        //since we know that the same call to pager_unlock() will very
        //shortly transition the pager object to the OPEN state. Calling
        //assert_pager_state() would fail now, as it should not be possible
        //to be in ERROR state when there are zero outstanding page
        //references.
        pager_error(pPager,rc);
        goto failed;
      }

      //assert( pPager->eState==PAGER_OPEN );
      //assert( (pPager->eLock==SHARED_LOCK)
      //           || (pPager->exclusiveMode && pPager->eLock>SHARED_LOCK)
      //      );
    }

    if (!pPager->tempFile && pPager->hasHeldSharedLock) {
      // The shared-lock has just been acquired then check to
      //see if the database has been modified.  If the database has changed,
      //flush the cache.  The hasHeldSharedLock flag prevents this from
      //occurring on the very first access to a file, in order to save a
      //single unnecessary sqlite3OsRead() call at the start-up.

      //Database changes are detected by looking at 15 bytes beginning
      //at offset 24 into the file.  The first 4 of these 16 bytes are
      //a 32-bit counter that is incremented with each change.  The
      //other bytes change randomly with each file change when
      //a codec is in use.

      //There is a vanishingly small chance that a change will not be
      //detected.  The chance of an undetected change is so small that
      //it can be neglected.
      U8 dbFileVers[16];

      rc = sqlite3OsRead(pPager->fd,&dbFileVers,16,24);
      if (rc != SQLITE_OK) {
        if (rc != SQLITE_IOERR_SHORT_READ) {
          goto failed;
        }
        MemSet(dbFileVers,0,16);
      }

      if (SqMemCmp(pPager->dbFileVers,dbFileVers,16) != 0) {
        pager_reset(pPager);

        // Unmap the database file. It is possible that external processes
        //may have truncated the database file and then extended it back
        //to its original size while this process was not holding a lock.
        //In this case there may exist a Pager.pMap mapping that appears
        //to be the right size but is not actually valid. Avoid this
        //possibility by unmapping the db here.
        if (0) {
          sqlite3OsUnfetch(pPager->fd,0,0);
        }
      }
    }

    // If there is a WAL file in the file-system, open this database in WAL
    //mode. Otherwise, the following function call is a no-op.
    rc = 0;

  }

  if (0) {
    //assert( rc==SQLITE_OK );
    rc = 0;
  }

  if (pPager->tempFile == 0 && pPager->eState == PAGER_OPEN && rc == SQLITE_OK) {
    rc = pagerPagecount(pPager,&pPager->dbSize);
  }

failed:
  if (rc != SQLITE_OK) {
    //assert( !MEMDB );
    pager_unlock(pPager);
    //assert( pPager->eState==PAGER_OPEN );
  } else {
    pPager->eState = PAGER_READER;
    pPager->hasHeldSharedLock = 1;
  }
  return rc;
}

//If the reference count has reached zero, rollback any active
//transaction and unlock the pager.
//Except, in locking_mode=EXCLUSIVE when there is nothing to in
//the rollback journal, the unlock is not performed and there is
//nothing to rollback, so this routine is a no-op.
U0 pagerUnlockIfUnused(CPager *pPager)
{
  if (sqlite3PcacheRefCount(pPager->pPCache) == 0) {
    //assert( pPager->nMmapOut==0 );  //because page1 is never memory mapped
    pagerUnlockAndRollback(pPager);
  }
}

//The page getter methods each try to acquire a reference to a
//page with page number pgno. If the requested reference is
//successfully obtained, it is copied to *ppPage and SQLITE_OK returned.
//There are different implementations of the getter method depending
//on the current state of the pager.
//    getPageNormal()         --  The normal getter
//    getPageError()          --  Used if the pager is in an error state
//    getPageMmap()           --  Used if memory-mapped I/O is enabled
//If the requested page is already in the cache, it is returned.
//Otherwise, a new page object is allocated and populated with data
//read from the database file. In some cases, the pcache module may
//choose not to allocate a new page object and may reuse an existing
//object with no outstanding references.
//The extra data appended to a page is always initialized to zeros the
//first time a page is loaded into memory. If the page requested is
//already in the cache when this function is called, then the extra
//data is left as it was when the page object was last used.
//If the database image is smaller than the requested page or if
//the flags parameter contains the PAGER_GET_NOCONTENT bit and the
//requested page is not already stored in the cache, then no
//actual disk read occurs. In this case the memory image of the
//page is initialized to all zeros.
//If PAGER_GET_NOCONTENT is true, it means that we do not care about
//the contents of the page. This occurs in two scenarios:
//  a) When reading a free-list leaf page from the database, and
//  b) When a savepoint is being rolled back and we need to load
//     a new page into the cache to be filled with the data read
//     from the savepoint journal.
//If PAGER_GET_NOCONTENT is true, then the data returned is zeroed instead
//of being read from the database. Additionally, the bits corresponding
//to pgno in Pager.pInJournal (bitvec of pages already written to the
//journal file) and the PagerSavepoint.pInSavepoint bitvecs of any open
//savepoints are set. This means if the page is made writable at any
//point in the future, using a call to sqlite3PagerWrite(), its contents
//will not be journaled. This saves IO.
//The acquisition might fail for several reasons.  In all cases,
//an appropriate error code is returned and *ppPage is set to NULL.
//See also sqlite3PagerLookup().  Both this routine and Lookup() attempt
//to find a page in the in-memory cache first.  If the page is not already
//in memory, this routine goes to disk to read it in whereas Lookup()
//just returns 0.  This routine acquires a read-lock the first time it
//has to go to disk, and could also playback an old journal if necessary.
//Since Lookup() never goes to disk, it never has to deal with locks
//or journal files.
I32 getPageNormal(CPager *pPager, U32 pgno, CPgHdr **ppPage, I32 flags)
{
  I64 rc = SQLITE_OK;
  CPgHdr *pPg;
  I64 noContent;  //True if PAGER_GET_NOCONTENT is set
  Csqlite3_pcache_page *pBase;

  //assert( pPager->errCode==SQLITE_OK );
  //assert( pPager->eState>=PAGER_READER );
  //assert( assert_pager_state(pPager) );
  //assert( pPager->hasHeldSharedLock==1 );

  if (pgno == 0) {
    return sqlite3CorruptError(SQLITE_CORRUPT_BKPT);
  }
  pBase = sqlite3PcacheFetch(pPager->pPCache,pgno,3);
  if (pBase == 0) {
    pPg = 0;
    rc = sqlite3PcacheFetchStress(pPager->pPCache,pgno,&pBase);
    if (rc != SQLITE_OK) {
      goto pager_acquire_err;
    }
    if (pBase == 0) {
      rc = SQLITE_NOMEM_BKPT;
      goto pager_acquire_err;
    }
  }
  pPg = *ppPage = sqlite3PcacheFetchFinish(pPager->pPCache,pgno,pBase);
  //assert( pPg==(*ppPage) );
  //assert( pPg->pgno==pgno );
  //assert( pPg->pPager==pPager || pPg->pPager==0 );

  noContent = (flags & PAGER_GET_NOCONTENT) != 0;
  if (pPg->pPager && !noContent) {
    // In this case the pcache already contains an initialized copy of
    //the page. Return without further ado.
    //assert( pgno!=PAGER_SJ_PGNO(pPager) );
    pPager->aStat[PAGER_STAT_HIT]++;
    return SQLITE_OK;

  } else {
    // The pager cache has created a new page. Its content needs to
    //be initialized. But first some error checks:

    //(*) obsolete.  Was: maximum page number is 2^31
    //(2) Never try to fetch the locking page
    if (pgno == pPager->lckPgno) {
      rc = sqlite3CorruptError(65973);
      goto pager_acquire_err;
    }

    pPg->pPager = pPager;

    //assert( !isOpen(pPager->fd) || !MEMDB );
    if (!(pPager->fd->pMethods != 0) || pPager->dbSize < pgno || noContent) {
      if (pgno > pPager->mxPgno) {
        rc = SQLITE_FULL;
        if (pgno <= pPager->dbSize) {
          sqlite3PcacheRelease(pPg);
          pPg = 0;
        }
        goto pager_acquire_err;
      }
      if (noContent) {
        // Failure to set the bits in the InJournal bit-vectors is benign.
        //It merely means that we might do some extra work to journal a
        //page that does not need to be journaled.  Nevertheless, be sure
        //to test the case where a malloc error occurs while trying to set
        //a bit in a bit vector.
        sqlite3BeginBenignMalloc();
        if (pgno <= pPager->dbOrigSize) {
          sqlite3BitvecSet(pPager->pInJournal,pgno);
        }
        addToSavepointBitvecs(pPager,pgno);
        sqlite3EndBenignMalloc();
      }
      MemSet(pPg->pData,0,pPager->pageSize);
    } else {
      //assert( pPg->pPager==pPager );
      pPager->aStat[PAGER_STAT_MISS]++;
      rc = readDbPage(pPg);
      if (rc != SQLITE_OK) {
        goto pager_acquire_err;
      }
    }
  }
  return SQLITE_OK;

pager_acquire_err:
  //assert( rc!=SQLITE_OK );
  if (pPg) {
    sqlite3PcacheDrop(pPg);
  }
  pagerUnlockIfUnused(pPager);
  *ppPage = 0;
  return rc;
}

// The page getter method for when the pager is an error state
I32 getPageError(CPager *pPager, U32 pgno, CPgHdr **ppPage, I32 flags)
{
  //assert( pPager->errCode!=SQLITE_OK );
  *ppPage = 0;
  no_warn pgno,flags;
  return pPager->errCode;
}

// Dispatch all page fetch requests to the appropriate getter method.
I32 sqlite3PagerGet(CPager *pPager, U32 pgno, CPgHdr **ppPage, I32 flags)
{
  // Normal, high-speed version of sqlite3PagerGet()
  return pPager->xGet(pPager,pgno,ppPage,flags);
}

//Acquire a page if it is already in the in-memory cache.  Do
//not read the page from disk.  Return a pointer to the page,
//or 0 if the page is not in cache.
//See also sqlite3PagerGet().  The difference between this routine
//and sqlite3PagerGet() is that _get() will go to the disk and read
//in the page if the page is not already in cache.  This routine
//returns NULL if the page is not in cache or if a disk I/O error
//has ever happened.
CPgHdr *sqlite3PagerLookup(CPager *pPager, U32 pgno)
{
  Csqlite3_pcache_page *pPage;
  //assert( pPager!=0 );
  //assert( pgno!=0 );
  //assert( pPager->pPCache!=0 );
  pPage = sqlite3PcacheFetch(pPager->pPCache,pgno,0);
  //assert( pPage==0 || pPager->hasHeldSharedLock );
  if (pPage == 0) {
    return 0;
  }
  return sqlite3PcacheFetchFinish(pPager->pPCache,pgno,pPage);
}

//Release a page reference.
//The sqlite3PagerUnref() and sqlite3PagerUnrefNotNull() may only be used
//if we know that the page being released is not the last reference to page1.
//The btree layer always holds page1 open until the end, so these first
//two routines can be used to release any page other than BtShared.pPage1.
//The assert() at tag-20230419-2 proves that this constraint is always
//honored.
//Use sqlite3PagerUnrefPageOne() to release page1.  This latter routine
//checks the total number of outstanding pages and if the number of
//pages reaches zero it drops the database lock.
U0 sqlite3PagerUnrefNotNull(CPgHdr *pPg)
{
  //assert( pPg!=0 );
  if (pPg->flags & PGHDR_MMAP) {
    //assert( pPg->pgno!=1 );  //Page1 is never memory mapped
    pagerReleaseMapPage(pPg);
  } else {
    sqlite3PcacheRelease(pPg);
  }
  // Do not use this routine to release the last reference to page1
  //assert( sqlite3PcacheRefCount(pPager->pPCache)>0 );  //tag-20230419-2
}

U0 sqlite3PagerUnref(CPgHdr *pPg)
{
  if (pPg) {
    sqlite3PagerUnrefNotNull(pPg);
  }
}

U0 sqlite3PagerUnrefPageOne(CPgHdr *pPg)
{
  CPager *pPager;
  //assert( pPg!=0 );
  //assert( pPg->pgno==1 );
  //assert( (pPg->flags & PGHDR_MMAP)==0 );  //Page1 is never memory mapped
  pPager = pPg->pPager;
  sqlite3PcacheRelease(pPg);
  pagerUnlockIfUnused(pPager);
}

//This function is called at the start of every write transaction.
//There must already be a RESERVED or EXCLUSIVE lock on the database
//file when this routine is called.
//Open the journal file for pager pPager and write a journal header
//to the start of it. If there are active savepoints, open the sub-journal
//as well. This function is only used when the journal file is being
//opened to write a rollback log for a transaction. It is not used
//when opening a hot journal file to roll it back.
//If the journal file is already open (as it may be in exclusive mode),
//then this function just writes a journal header to the start of the
//already open file.
//Whether or not the journal file is opened by this function, the
//Pager.pInJournal bitvec structure is allocated.
//Return SQLITE_OK if everything is successful. Otherwise, return
//SQLITE_NOMEM if the attempt to allocate Pager.pInJournal fails, or
//an IO error code if opening or writing the journal file fails.
I32 pager_open_journal(CPager *pPager)
{
  I64 rc = SQLITE_OK;  //Return code
  Csqlite3_vfs *pVfs = pPager->pVfs;  //Local cache of vfs pointer

  //assert( pPager->eState==PAGER_WRITER_LOCKED );
  //assert( assert_pager_state(pPager) );
  //assert( pPager->pInJournal==0 );

  // If already in the error state, this function is a no-op.  But on
  //the other hand, this routine is never called if we are already in
  //an error state.
  if (pPager->errCode) {
    return pPager->errCode;
  }

  if (!0 && pPager->journalMode != PAGER_JOURNALMODE_OFF) {
    pPager->pInJournal = sqlite3BitvecCreate(pPager->dbSize);
    if (pPager->pInJournal == 0) {
      return SQLITE_NOMEM_BKPT;
    }

    // Open the journal file if it is not already open.
    if (!(pPager->jfd->pMethods != 0)) {
      if (pPager->journalMode == PAGER_JOURNALMODE_MEMORY) {
        sqlite3MemJournalOpen(pPager->jfd);
      } else {
        I64 flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE;
        I64 nSpill;

        if (pPager->tempFile) {
          flags |= SQLITE_OPEN_DELETEONCLOSE | SQLITE_OPEN_TEMP_JOURNAL;
          flags |= SQLITE_OPEN_EXCLUSIVE;
          nSpill = sqlite3Config.nStmtSpill;
        } else {
          flags |= SQLITE_OPEN_MAIN_JOURNAL;
          nSpill = jrnlBufferSize(pPager);
        }

        // Verify that the database still has the same name as it did when
        //it was originally opened.
        rc = databaseIsUnmoved(pPager);
        if (rc == SQLITE_OK) {
          rc = sqlite3JournalOpen(pVfs,pPager->zJournal,pPager->jfd,flags,nSpill);
        }
      }
      //assert( rc!=SQLITE_OK || isOpen(pPager->jfd) );
    }

    // Write the first journal header to the journal file and open
    //the sub-journal if necessary.
    if (rc == SQLITE_OK) {
      // TODO: Check if all of these are really required.
      pPager->nRec = 0;
      pPager->journalOff = 0;
      pPager->setSuper = 0;
      pPager->journalHdr = 0;
      rc = writeJournalHdr(pPager);
    }
  }

  if (rc != SQLITE_OK) {
    sqlite3BitvecDestroy(pPager->pInJournal);
    pPager->pInJournal = 0;
    pPager->journalOff = 0;
  } else {
    //assert( pPager->eState==PAGER_WRITER_LOCKED );
    pPager->eState = PAGER_WRITER_CACHEMOD;
  }

  return rc;
}

//Begin a write-transaction on the specified pager object. If a
//write-transaction has already been opened, this function is a no-op.
//If the exFlag argument is false, then acquire at least a RESERVED
//lock on the database file. If exFlag is true, then acquire at least
//an EXCLUSIVE lock. If such a lock is already held, no locking
//functions need be called.
//If the subjInMemory argument is non-zero, then any sub-journal opened
//within this transaction will be opened as an in-memory file. This
//has no effect if the sub-journal is already opened (as it may be when
//running in exclusive mode) or if the transaction does not require a
//sub-journal. If the subjInMemory argument is zero, then any required
//sub-journal is implemented in-memory if pPager is an in-memory database,
//or using a temporary file otherwise.
I32 sqlite3PagerBegin(CPager *pPager, I32 exFlag, I32 subjInMemory)
{
  I64 rc = SQLITE_OK;

  if (pPager->errCode) {
    return pPager->errCode;
  }
  //assert( pPager->eState>=PAGER_READER && pPager->eState<PAGER_ERROR );
  pPager->subjInMemory = subjInMemory & 0xFF;

  if (pPager->eState == PAGER_READER) {
    //assert( pPager->pInJournal==0 );

    if (0) {
      // If the pager is configured to use locking_mode=exclusive, and an
      //exclusive lock on the database is not already held, obtain it now.
      if (pPager->exclusiveMode && 0) {
        rc = pagerLockDb(pPager,EXCLUSIVE_LOCK);
        if (rc != SQLITE_OK) {
          return rc;
        }
      }

      // Grab the write lock on the log file. If successful, upgrade to
      //PAGER_RESERVED state. Otherwise, return an error code to the caller.
      //The busy-handler is not invoked if another connection already
      //holds the write-lock. If possible, the upper layer will call it.
      rc = 0;
    } else {
      // Obtain a RESERVED lock on the database file. If the exFlag parameter
      //is true, then immediately upgrade this to an EXCLUSIVE lock. The
      //busy-handler callback can be used when upgrading to the EXCLUSIVE
      //lock, but not when obtaining the RESERVED lock.
      rc = pagerLockDb(pPager,RESERVED_LOCK);
      if (rc == SQLITE_OK && exFlag) {
        rc = pager_wait_on_lock(pPager,EXCLUSIVE_LOCK);
      }
    }

    if (rc == SQLITE_OK) {
      // Change to WRITER_LOCKED state.

      //WAL mode sets Pager.eState to PAGER_WRITER_LOCKED or CACHEMOD
      //when it has an open transaction, but never to DBMOD or FINISHED.
      //This is because in those states the code to roll back savepoint
      //transactions may copy data from the sub-journal into the database
      //file as well as into the page cache. Which would be incorrect in
      //WAL mode.
      pPager->eState = PAGER_WRITER_LOCKED;
      pPager->dbHintSize = pPager->dbSize;
      pPager->dbFileSize = pPager->dbSize;
      pPager->dbOrigSize = pPager->dbSize;
      pPager->journalOff = 0;
    }

    //assert( rc==SQLITE_OK || pPager->eState==PAGER_READER );
    //assert( rc!=SQLITE_OK || pPager->eState==PAGER_WRITER_LOCKED );
    //assert( assert_pager_state(pPager) );
  }

  return rc;
}

//Write page pPg onto the end of the rollback journal.
I32 pagerAddPageToRollbackJournal(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  I64 rc;
  I64 cksum;
  U8 *pData2;
  I64 iOff = pPager->journalOff;

  // We should never write to the journal file the page that
  //contains the database locks.  The following assert verifies
  //that we do not.
  //assert( pPg->pgno!=PAGER_SJ_PGNO(pPager) );

  //assert( pPager->journalHdr<=pPager->journalOff );
  pData2 = pPg->pData;
  cksum = pager_cksum(pPager,pData2);

  // Even if an IO or diskfull error occurs while journalling the
  //page in the block above, set the need-sync flag for the page.
  //Otherwise, when the transaction is rolled back, the logic in
  //playback_one_page() will think that the page needs to be restored
  //in the database file. And if an IO error occurs while doing so,
  //then corruption may follow.
  pPg->flags |= PGHDR_NEED_SYNC;

  rc = write32bits(pPager->jfd,iOff,pPg->pgno);
  if (rc != SQLITE_OK) {
    return rc;
  }
  rc = sqlite3OsWrite(pPager->jfd,pData2,SqI32(pPager->pageSize),iOff + 4);
  if (rc != SQLITE_OK) {
    return rc;
  }
  rc = write32bits(pPager->jfd,iOff + pPager->pageSize + 4,cksum);
  if (rc != SQLITE_OK) {
    return rc;
  }

  pPager->journalOff += 8 + pPager->pageSize;
  pPager->nRec++;
  //assert( pPager->pInJournal!=0 );
  rc = sqlite3BitvecSet(pPager->pInJournal,pPg->pgno);
  //assert( rc==SQLITE_OK || rc==SQLITE_NOMEM );
  rc |= addToSavepointBitvecs(pPager,pPg->pgno);
  //assert( rc==SQLITE_OK || rc==SQLITE_NOMEM );
  return rc;
}

//Mark a single data page as writeable. The page is written into the
//main journal or sub-journal as required. If the page is written into
//one of the journals, the corresponding bit is set in the
//Pager.pInJournal bitvec and the PagerSavepoint.pInSavepoint bitvecs
//of any open savepoints as appropriate.
I32 pager_write(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  I64 rc = SQLITE_OK;

  // This routine is not called unless a write-transaction has already
  //been started. The journal file may or may not be open at this point.
  //It is never called in the ERROR state.
  //assert( pPager->eState==PAGER_WRITER_LOCKED
  //       || pPager->eState==PAGER_WRITER_CACHEMOD
  //       || pPager->eState==PAGER_WRITER_DBMOD
  //  );
  //assert( assert_pager_state(pPager) );
  //assert( pPager->errCode==0 );
  //assert( pPager->readOnly==0 );

  // The journal file needs to be opened. Higher level routines have already
  //obtained the necessary locks to begin the write-transaction, but the
  //rollback journal might not yet be open. Open it now if this is the case.

  //This is done before calling sqlite3PcacheMakeDirty() on the page.
  //Otherwise, if it were done after calling sqlite3PcacheMakeDirty(), then
  //an error might occur and the pager would end up in WRITER_LOCKED state
  //with pages marked as dirty in the cache.
  if (pPager->eState == PAGER_WRITER_LOCKED) {
    rc = pager_open_journal(pPager);
    if (rc != SQLITE_OK) {
      return rc;
    }
  }
  //assert( pPager->eState>=PAGER_WRITER_CACHEMOD );
  //assert( assert_pager_state(pPager) );

  // Mark the page that is about to be modified as dirty.
  sqlite3PcacheMakeDirty(pPg);

  // If a rollback journal is in use, them make sure the page that is about
  //to change is in the rollback journal, or if the page is a new page off
  //then end of the file, make sure it is marked as PGHDR_NEED_SYNC.
  //assert( (pPager->pInJournal!=0) == isOpen(pPager->jfd) );
  if (pPager->pInJournal != 0 && sqlite3BitvecTestNotNull(pPager->pInJournal,pPg->pgno) == 0) {
    //assert( pagerUseWal(pPager)==0 );
    if (pPg->pgno <= pPager->dbOrigSize) {
      rc = pagerAddPageToRollbackJournal(pPg);
      if (rc != SQLITE_OK) {
        return rc;
      }
    } else if (pPager->eState != PAGER_WRITER_DBMOD) {
      pPg->flags |= PGHDR_NEED_SYNC;
    }
  }

  // The PGHDR_DIRTY bit is set above when the page was added to the dirty-list
  //and before writing the page into the rollback journal.  Wait until now,
  //after the page has been successfully journalled, before setting the
  //PGHDR_WRITEABLE bit that indicates that the page can be safely modified.
  pPg->flags |= PGHDR_WRITEABLE;

  // If the statement journal is open and the page is not in it,
  //then write the page into the statement journal.
  if (pPager->nSavepoint > 0) {
    rc = subjournalPageIfRequired(pPg);
  }

  // Update the database size and return.
  if (pPager->dbSize < pPg->pgno) {
    pPager->dbSize = pPg->pgno;
  }
  return rc;
}

//This is a variant of sqlite3PagerWrite() that runs when the sector size
//is larger than the page size.  SQLite makes the (reasonable) assumption that
//all bytes of a sector are written together by hardware.  Hence, all bytes of
//a sector need to be journalled in case of a power loss in the middle of
//a write.
//Usually, the sector size is less than or equal to the page size, in which
//case pages can be individually written.  This routine only runs in the
//exceptional case where the page size is smaller than the sector size.
I32 pagerWriteLargeSector(CPgHdr *pPg)
{
  I64 rc = SQLITE_OK;  //Return code
  I64 nPageCount;  //Total number of pages in database file
  I64 pg1;  //First page of the sector pPg is located on.
  I64 nPage = 0;  //Number of pages starting at pg1 to journal
  I64 ii;  //Loop counter
  I64 needSync = 0;  //True if any page has PGHDR_NEED_SYNC
  CPager *pPager = pPg->pPager;  //The pager that owns pPg
  I64 nPagePerSector = (pPager->sectorSize/pPager->pageSize) & 0xFFFFFFFF;

  // Set the doNotSpill NOSYNC bit to 1. This is because we cannot allow
  //a journal header to be written between the pages journaled by
  //this function.
  //assert( !MEMDB );
  //assert( (pPager->doNotSpill & SPILLFLAG_NOSYNC)==0 );
  pPager->doNotSpill |= SPILLFLAG_NOSYNC;

  // This trick assumes that both the page-size and sector-size are
  //an integer power of 2. It sets variable pg1 to the identifier
  //of the first page of the sector pPg is located on.
  pg1 = (((pPg->pgno - 1) & 0xFFFFFFFF & (~((nPagePerSector - 1) & 0xFFFFFFFF) & 0xFFFFFFFF)) + 1) & 0xFFFFFFFF;

  nPageCount = pPager->dbSize;
  if (pPg->pgno > nPageCount) {
    nPage = SqI32((((pPg->pgno - pg1) & 0xFFFFFFFF) + 1) & 0xFFFFFFFF);
  } else if (((((pg1 + nPagePerSector) & 0xFFFFFFFF) - 1) & 0xFFFFFFFF) > nPageCount) {
    nPage = SqI32((((nPageCount + 1) & 0xFFFFFFFF) - pg1) & 0xFFFFFFFF);
  } else {
    nPage = SqI32(nPagePerSector);
  }
  //assert(nPage>0);
  //assert(pg1<=pPg->pgno);
  //assert((pg1+nPage)>pPg->pgno);

  for (ii = 0; ii < nPage && rc == SQLITE_OK; ii++) {
    I64 pg = (pg1 + (ii & 0xFFFFFFFF)) & 0xFFFFFFFF;
    CPgHdr *pPage;
    if (pg == pPg->pgno || !sqlite3BitvecTest(pPager->pInJournal,pg)) {
      if (pg != pPager->lckPgno) {
        rc = sqlite3PagerGet(pPager,pg,&pPage,0);
        if (rc == SQLITE_OK) {
          rc = pager_write(pPage);
          if (pPage->flags & PGHDR_NEED_SYNC) {
            needSync = 1;
          }
          sqlite3PagerUnrefNotNull(pPage);
        }
      }
    } else if ((pPage = sqlite3PagerLookup(pPager,pg)) != 0) {
      if (pPage->flags & PGHDR_NEED_SYNC) {
        needSync = 1;
      }
      sqlite3PagerUnrefNotNull(pPage);
    }
  }

  // If the PGHDR_NEED_SYNC flag is set for any of the nPage pages
  //starting at pg1, then it needs to be set for all of them. Because
  //writing to any of these nPage pages may damage the others, the
  //journal file must contain sync()ed copies of all of them
  //before any of them can be written out to the database file.
  if (rc == SQLITE_OK && needSync) {
    //assert( !MEMDB );
    for (ii = 0; ii < nPage; ii++) {
      pPage = sqlite3PagerLookup(pPager,(pg1 + (ii & 0xFFFFFFFF)) & 0xFFFFFFFF);
      if (pPage) {
        pPage->flags |= PGHDR_NEED_SYNC;
        sqlite3PagerUnrefNotNull(pPage);
      }
    }
  }

  //assert( (pPager->doNotSpill & SPILLFLAG_NOSYNC)!=0 );
  pPager->doNotSpill &= -5;
  return rc;
}

//Mark a data page as writeable. This routine must be called before
//making changes to a page. The caller must check the return value
//of this function and be careful not to change any page data unless
//this routine returns SQLITE_OK.
//The difference between this function and pager_write() is that this
//function also deals with the special case where 2 or more pages
//fit on a single disk sector. In this case all co-resident pages
//must have been written to the journal file before returning.
//If an error occurs, SQLITE_NOMEM or an IO error code is returned
//as appropriate. Otherwise, SQLITE_OK.
I32 sqlite3PagerWrite(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  //assert( (pPg->flags & PGHDR_MMAP)==0 );
  //assert( pPager->eState>=PAGER_WRITER_LOCKED );
  //assert( assert_pager_state(pPager) );
  if ((pPg->flags & PGHDR_WRITEABLE) != 0 && pPager->dbSize >= pPg->pgno) {
    if (pPager->nSavepoint) {
      return subjournalPageIfRequired(pPg);
    }
    return SQLITE_OK;
  } else if (pPager->errCode) {
    return pPager->errCode;
  } else if (pPager->sectorSize > (pPager->pageSize & 0xFFFFFFFF)) {
    //assert( pPager->tempFile==0 );
    return pagerWriteLargeSector(pPg);
  } else {
    return pager_write(pPg);
  }
}

//A call to this routine tells the pager that it is not necessary to
//write the information on page pPg back to the disk, even though
//that page might be marked as dirty.  This happens, for example, when
//the page has been added as a leaf of the freelist and so its
//content no longer matters.
//The overlying software layer calls this routine when all of the data
//on the given page is unused. The pager marks the page as clean so
//that it does not get written to disk.
//Tests show that this optimization can quadruple the speed of large
//DELETE operations.
//This optimization cannot be used with a temp-file, as the page may
//have been dirty at the start of the transaction. In that case, if
//memory pressure forces page pPg out of the cache, the data does need
//to be written out to disk so that it may be read back in if the
//current transaction is rolled back.
U0 sqlite3PagerDontWrite(CPgHdr *pPg)
{
  CPager *pPager = pPg->pPager;
  if (!pPager->tempFile && (pPg->flags & PGHDR_DIRTY) && pPager->nSavepoint == 0) {
    pPg->flags |= PGHDR_DONT_WRITE;
    pPg->flags &= -5;
  }
}

//This routine is called to increment the value of the database file
//change-counter, stored as a 4-byte big-endian integer starting at
//byte offset 24 of the pager file.  The secondary change counter at
//92 is also updated, as is the SQLite version number at offset 96.
//But this only happens if the pPager->changeCountDone flag is false.
//To avoid excess churning of page 1, the update only happens once.
//See also the pager_write_changecounter() routine that does an
//unconditional update of the change counters.
//If the isDirectMode flag is zero, then this is done by calling
//sqlite3PagerWrite() on page 1, then modifying the contents of the
//page data. In this case the file will be updated when the current
//transaction is committed.
//The isDirectMode flag may only be non-zero if the library was compiled
//with the SQLITE_ENABLE_ATOMIC_WRITE macro defined. In this case,
//if isDirect is non-zero, then the database file is updated directly
//by writing an updated version of page 1 using a call to the
//sqlite3OsWrite() function.
I32 pager_incr_changecounter(CPager *pPager, I32 isDirectMode)
{
  I64 rc = SQLITE_OK;

  //assert( pPager->eState==PAGER_WRITER_CACHEMOD
  //       || pPager->eState==PAGER_WRITER_DBMOD
  //  );
  //assert( assert_pager_state(pPager) );

  // Declare and initialize constant integer 'isDirect'. If the
  //atomic-write optimization is enabled in this build, then isDirect
  //is initialized to the value passed as the isDirectMode parameter
  //to this function. Otherwise, it is always set to zero.

  //The idea is that if the atomic-write optimization is not
  //enabled at compile time, the compiler can omit the tests of
  //'isDirect' below, as well as the block enclosed in the
  //"if( isDirect )" condition.
  //assert( isDirectMode==0 );

  if (!pPager->changeCountDone && pPager->dbSize > 0) {
    CPgHdr *pPgHdr;  //Reference to page 1

    //assert( !pPager->tempFile && isOpen(pPager->fd) );

    // Open page 1 of the file for writing.
    rc = sqlite3PagerGet(pPager,1,&pPgHdr,0);
    //assert( pPgHdr==0 || rc==SQLITE_OK );

    // If page one was fetched successfully, and this function is not
    //operating in direct-mode, make page 1 writable.  When not in
    //direct mode, page 1 is always held in cache and hence the PagerGet()
    //above is always successful - hence the ALWAYS on rc==SQLITE_OK.
    if (!DIRECT_MODE && rc == 0) {
      rc = sqlite3PagerWrite(pPgHdr);
    }

    if (rc == SQLITE_OK) {
      // Actually do the update of the change counter
      pager_write_changecounter(pPgHdr);

      // If running in direct mode, write the contents of page 1 to the file.
      if (DIRECT_MODE) {
        U8 *zBuf;
        //assert( pPager->dbFileSize>0 );
        zBuf = pPgHdr->pData;
        if (rc == SQLITE_OK) {
          rc = sqlite3OsWrite(pPager->fd,zBuf,SqI32(pPager->pageSize),0);
          pPager->aStat[PAGER_STAT_WRITE]++;
        }
        if (rc == SQLITE_OK) {
          // Update the pager's copy of the change-counter. Otherwise, the
          //next time a read transaction is opened the cache will be
          //flushed (as the change-counter values will not match).
          U8 *pCopy = &zBuf[24];
          MemCpy(&pPager->dbFileVers,pCopy,16);
          pPager->changeCountDone = 1;
        }
      } else {
        pPager->changeCountDone = 1;
      }
    }

    // Release the page reference.
    sqlite3PagerUnref(pPgHdr);
  }
  no_warn isDirectMode;
  return rc;
}

//Sync the database file to disk. This is a no-op for in-memory databases
//or pages with the Pager.noSync flag set.
//If successful, or if called on a pager for which it is a no-op, this
//function returns SQLITE_OK. Otherwise, an IO error code is returned.
I32 sqlite3PagerSync(CPager *pPager, U8 *zSuper)
{
  I64 rc = SQLITE_OK;
  U8 *pArg = zSuper;
  rc = sqlite3OsFileControl(pPager->fd,SQLITE_FCNTL_SYNC,pArg);
  if (rc == SQLITE_NOTFOUND) {
    rc = SQLITE_OK;
  }
  if (rc == SQLITE_OK && !pPager->noSync) {
    //assert( !MEMDB );
    rc = sqlite3OsSync(pPager->fd,pPager->syncFlags);
  }
  return rc;
}

//This function may only be called while a write-transaction is active in
//rollback. If the connection is in WAL mode, this call is a no-op.
//Otherwise, if the connection does not already have an EXCLUSIVE lock on
//the database file, an attempt is made to obtain one.
//If the EXCLUSIVE lock is already held or the attempt to obtain it is
//successful, or the connection is in WAL mode, SQLITE_OK is returned.
//Otherwise, either SQLITE_BUSY or an SQLITE_IOERR_XXX error code is
//returned.
I32 sqlite3PagerExclusiveLock(CPager *pPager)
{
  I64 rc = pPager->errCode;
  //assert( assert_pager_state(pPager) );
  if (rc == SQLITE_OK) {
    //assert( pPager->eState==PAGER_WRITER_CACHEMOD
    //         || pPager->eState==PAGER_WRITER_DBMOD
    //         || pPager->eState==PAGER_WRITER_LOCKED
    //    );
    //assert( assert_pager_state(pPager) );
    if (0 == 0) {
      rc = pager_wait_on_lock(pPager,EXCLUSIVE_LOCK);
    }
  }
  return rc;
}

//Sync the database file for the pager pPager. zSuper points to the name
//of a super-journal file that should be written into the individual
//journal file. zSuper may be NULL, which is interpreted as no
//super-journal (a single database transaction).
//This routine ensures that:
//  * The database file change-counter is updated,
//  * the journal is synced (unless the atomic-write optimization is used),
//  * all dirty pages are written to the database file,
//  * the database file is truncated (if required), and
//  * the database file synced.
//The only thing that remains to commit the transaction is to finalize
//(delete, truncate or zero the first part of) the journal file (or
//delete the super-journal file if specified).
//Note that if zSuper==NULL, this does not overwrite a previous value
//passed to an sqlite3PagerCommitPhaseOne() call.
//If the final parameter - noSync - is true, then the database file itself
//is not synced. The caller must call sqlite3PagerSync() directly to
//sync the database file before calling CommitPhaseTwo() to delete the
//journal file in this case.
I32 sqlite3PagerCommitPhaseOne(CPager *pPager, U8 *zSuper, I32 noSync)
{
  I64 rc = SQLITE_OK;  //Return code

  //assert( pPager->eState==PAGER_WRITER_LOCKED
  //       || pPager->eState==PAGER_WRITER_CACHEMOD
  //       || pPager->eState==PAGER_WRITER_DBMOD
  //       || pPager->eState==PAGER_ERROR
  //  );
  //assert( assert_pager_state(pPager) );

  // If a prior error occurred, report that error again.
  if (pPager->errCode) {
    return pPager->errCode;
  }

  // Provide the ability to easily simulate an I/O error during testing
  if (sqlite3FaultSim(400)) {
    return SQLITE_IOERR;
  }

  // If no database changes have been made, return early.
  if (pPager->eState < PAGER_WRITER_CACHEMOD) {
    return SQLITE_OK;
  }

  //assert( MEMDB==0 || pPager->tempFile );
  //assert( isOpen(pPager->fd) || pPager->tempFile );
  if (0 == pagerFlushOnCommit(pPager,1)) {
    // If this is an in-memory db, or no pages have been written to, or this
    //function has already been called, it is mostly a no-op.  However, any
    //backup in progress needs to be restarted.
    sqlite3BackupRestart(pPager->pBackup);
  } else {
    CPgHdr *pList;
    if (0) {
      CPgHdr *pPageOne = 0;
      pList = sqlite3PcacheDirtyList(pPager->pPCache);
      if (pList == 0) {
        // Must have at least one page for the WAL commit flag.
        //Ticket [2d1a5c67dfc2363e44f29d9bbd57f] 2011-05-18
        rc = sqlite3PagerGet(pPager,1,&pPageOne,0);
        pList = pPageOne;
        pList->pDirty = 0;
      }
      //assert( rc==SQLITE_OK );
      if (pList) {
        rc = 0;
      }
      sqlite3PagerUnref(pPageOne);
      if (rc == SQLITE_OK) {
        sqlite3PcacheCleanAll(pPager->pPCache);
      }
    } else {
      // The bBatch boolean is true if the batch-atomic-write commit method
      //should be used.  No rollback journal is created if batch-atomic-write
      //is enabled.

      // SQLITE_ENABLE_ATOMIC_WRITE

      rc = pager_incr_changecounter(pPager,0);
      // !SQLITE_ENABLE_ATOMIC_WRITE
      if (rc != SQLITE_OK) {
        goto commit_phase_one_exit;
      }

      // Write the super-journal name into the journal file. If a
      //super-journal file name has already been written to the journal file,
      //or if zSuper is NULL (no super-journal), then this call is a no-op.
      rc = writeSuperJournal(pPager,zSuper);
      if (rc != SQLITE_OK) {
        goto commit_phase_one_exit;
      }

      // Sync the journal file and write all dirty pages to the database.
      //If the atomic-update optimization is being used, this sync will not
      //create the journal file or perform any real IO.

      //Because the change-counter page was just modified, unless the
      //atomic-update optimization is used it is almost certain that the
      //journal requires a sync here. However, in locking_mode=exclusive
      //on a system under memory pressure it is just possible that this is
      //not the case. In this case it is likely enough that the redundant
      //xSync() call will be changed to a no-op by the OS anyhow.
      rc = syncJournal(pPager,0);
      if (rc != SQLITE_OK) {
        goto commit_phase_one_exit;
      }

      pList = sqlite3PcacheDirtyList(pPager->pPCache);

      // SQLITE_ENABLE_BATCH_ATOMIC_WRITE

      if (bBatch == 0) {
        rc = pager_write_pagelist(pPager,pList);
      }
      if (rc != SQLITE_OK) {
        //assert( rc!=SQLITE_IOERR_BLOCKED );
        goto commit_phase_one_exit;
      }
      sqlite3PcacheCleanAll(pPager->pPCache);

      // If the file on disk is smaller than the database image, use
      //pager_truncate to grow the file here. This can happen if the database
      //image was extended as part of the current transaction and then the
      //last page in the db image moved to the free-list. In this case the
      //last page is never written out to disk, leaving the database file
      //undersized. Fix this now if it is the case.
      if (pPager->dbSize > pPager->dbFileSize) {
        I64 nNew = (pPager->dbSize - (pPager->dbSize == pPager->lckPgno)) & 0xFFFFFFFF;
        //assert( pPager->eState==PAGER_WRITER_DBMOD );
        rc = pager_truncate(pPager,nNew);
        if (rc != SQLITE_OK) {
          goto commit_phase_one_exit;
        }
      }

      // Finally, sync the database file.
      if (!noSync) {
        rc = sqlite3PagerSync(pPager,zSuper);
      }
    }
  }

commit_phase_one_exit:
  if (rc == SQLITE_OK && !0) {
    pPager->eState = PAGER_WRITER_FINISHED;
  }
  return rc;
}

//When this function is called, the database file has been completely
//updated to reflect the changes made by the current transaction and
//synced to disk. The journal file still exists in the file-system
//though, and if a failure occurs at this point it will eventually
//be used as a hot-journal and the current transaction rolled back.
//This function finalizes the journal file, either by deleting,
//truncating or partially zeroing it, so that it cannot be used
//for hot-journal rollback. Once this is done the transaction is
//irrevocably committed.
//If an error occurs, an IO error code is returned and the pager
//moves into the error state. Otherwise, SQLITE_OK is returned.
I32 sqlite3PagerCommitPhaseTwo(CPager *pPager)
{
  I64 rc = SQLITE_OK;  //Return code

  // This routine should not be called if a prior error has occurred.
  //But if (due to a coding error elsewhere in the system) it does get
  //called, just return the same error code without doing anything.
  if (pPager->errCode) {
    return pPager->errCode;
  }
  pPager->iDataVersion++;

  //assert( pPager->eState==PAGER_WRITER_LOCKED
  //       || pPager->eState==PAGER_WRITER_FINISHED
  //       || (pagerUseWal(pPager) && pPager->eState==PAGER_WRITER_CACHEMOD)
  //  );
  //assert( assert_pager_state(pPager) );

  // An optimization. If the database was not actually modified during
  //this transaction, the pager is running in exclusive-mode and is
  //using persistent journals, then this function is a no-op.

  //The start of the journal file currently contains a single journal
  //header with the nRec field set to 0. If such a journal is used as
  //a hot-journal during hot-journal rollback, 0 changes will be made
  //to the database file. So there is no need to zero the journal
  //header. Since the pager is in exclusive mode, there is no need
  //to drop any locks either.
  if (pPager->eState == PAGER_WRITER_LOCKED && pPager->exclusiveMode &&
      pPager->journalMode == PAGER_JOURNALMODE_PERSIST) {
    //assert( pPager->journalOff==JOURNAL_HDR_SZ(pPager) || !pPager->journalOff );
    pPager->eState = PAGER_READER;
    return SQLITE_OK;
  }

  rc = pager_end_transaction(pPager,pPager->setSuper,1);
  return pager_error(pPager,rc);
}

//If a write transaction is open, then all changes made within the
//transaction are reverted and the current write-transaction is closed.
//The pager falls back to PAGER_READER state if successful, or PAGER_ERROR
//state if an error occurs.
//If the pager is already in PAGER_ERROR state when this function is called,
//it returns Pager.errCode immediately. No work is performed in this case.
//Otherwise, in rollback mode, this function performs two functions:
//  1) It rolls back the journal file, restoring all database file and
//     in-memory cache pages to the state they were in when the transaction
//     was opened, and
//  2) It finalizes the journal file, so that it is not used for hot
//     rollback at any point in the future.
//Finalization of the journal file (task 2) is only performed if the
//rollback is successful.
//In WAL mode, all cache-entries containing data modified within the
//current transaction are either expelled from the cache or reverted to
//their pre-transaction state by re-reading data from the database or
//WAL files. The WAL transaction is then closed.
I32 sqlite3PagerRollback(CPager *pPager)
{
  I64 rc = SQLITE_OK;  //Return code

  // PagerRollback() is a no-op if called in READER or OPEN state. If
  //the pager is already in the ERROR state, the rollback is not
  //attempted here. Instead, the error code is returned to the caller.
  //assert( assert_pager_state(pPager) );
  if (pPager->eState == PAGER_ERROR) {
    return pPager->errCode;
  }
  if (pPager->eState <= PAGER_READER) {
    return SQLITE_OK;
  }

  if (0) {
    I64 rc2;
    rc = sqlite3PagerSavepoint(pPager,SAVEPOINT_ROLLBACK,-1);
    rc2 = pager_end_transaction(pPager,pPager->setSuper,0);
    if (rc == SQLITE_OK) {
      rc = rc2;
    }
  } else if (!(pPager->jfd->pMethods != 0) || pPager->eState == PAGER_WRITER_LOCKED) {
    I64 eState = pPager->eState;
    rc = pager_end_transaction(pPager,0,0);
    if (!pPager->memDb && eState > PAGER_WRITER_LOCKED) {
      // This can happen using journal_mode=off. Move the pager to the error
      //state to indicate that the contents of the cache may not be trusted.
      //Any active readers will get SQLITE_ABORT.
      pPager->errCode = SQLITE_ABORT;
      pPager->eState = PAGER_ERROR;
      setGetterMethod(pPager);
      return rc;
    }
  } else {
    rc = pager_playback(pPager,0);
  }

  //assert( pPager->eState==PAGER_READER || rc!=SQLITE_OK );
  //assert( rc==SQLITE_OK || rc==SQLITE_FULL || rc==SQLITE_CORRUPT
  //          || rc==SQLITE_NOMEM || (rc&0xFF)==SQLITE_IOERR
  //          || rc==SQLITE_CANTOPEN
  //  );

  // If an error occurs during a ROLLBACK, we can no longer trust the pager
  //cache. So call pager_error() on the way out to make any error persistent.
  return pager_error(pPager,rc);
}

//Return TRUE if the database file is opened read-only.  Return FALSE
//if the database is (in theory) writable.
U8 sqlite3PagerIsreadonly(CPager *pPager)
{
  return pPager->readOnly;
}

//Return the approximate number of bytes of memory currently
//used by the pager and its associated cache.
I32 sqlite3PagerMemUsed(CPager *pPager)
{
  I64 perPageSize = SqI32(pPager->pageSize + pPager->nExtra + SqI32(sizeof(CPgHdr) + 5*8));
  return SqI32(perPageSize*sqlite3PcachePagecount(pPager->pPCache) + sqlite3MallocSize(pPager) + pPager->pageSize);
}

//Return the number of references to the specified page.
I32 sqlite3PagerPageRefcount(CPgHdr *pPage)
{
  return SqI32(sqlite3PcachePageRefcount(pPage));
}

//Parameter eStat must be one of SQLITE_DBSTATUS_CACHE_HIT, _MISS, _WRITE,
//or _WRITE+1.  The SQLITE_DBSTATUS_CACHE_WRITE+1 case is a translation
//of SQLITE_DBSTATUS_CACHE_SPILL.  The _SPILL case is not contiguous because
//it was added later.
//Before returning, *pnVal is incremented by the
//current cache hit or miss count, according to the value of eStat. If the
//reset parameter is non-zero, the cache hit or miss count is zeroed before
//returning.
U0 sqlite3PagerCacheStat(CPager *pPager, I32 eStat, I32 reset, U64 *pnVal)
{
  //assert( eStat==SQLITE_DBSTATUS_CACHE_HIT
  //       || eStat==SQLITE_DBSTATUS_CACHE_MISS
  //       || eStat==SQLITE_DBSTATUS_CACHE_WRITE
  //       || eStat==SQLITE_DBSTATUS_CACHE_WRITE+1
  //  );

  //assert( SQLITE_DBSTATUS_CACHE_HIT+1==SQLITE_DBSTATUS_CACHE_MISS );
  //assert( SQLITE_DBSTATUS_CACHE_HIT+2==SQLITE_DBSTATUS_CACHE_WRITE );
  //assert( PAGER_STAT_HIT==0 && PAGER_STAT_MISS==1
  //           && PAGER_STAT_WRITE==2 && PAGER_STAT_SPILL==3 );

  eStat -= SQLITE_DBSTATUS_CACHE_HIT;
  *pnVal += pPager->aStat[eStat];
  if (reset) {
    pPager->aStat[eStat] = 0;
  }
}

//Return true if this is an in-memory or temp-file backed pager.
I32 sqlite3PagerIsMemdb(CPager *pPager)
{
  I64 sq_t1;
  if (pPager->tempFile || pPager->memVfs) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Check that there are at least nSavepoint savepoints open. If there are
//currently less than nSavepoints open, then open one or more savepoints
//to make up the difference. If the number of savepoints is already
//equal to nSavepoint, then this function is a no-op.
//If a memory allocation fails, SQLITE_NOMEM is returned. If an error
//occurs while opening the sub-journal file, then an IO error code is
//returned. Otherwise, SQLITE_OK.
I32 pagerOpenSavepoint(CPager *pPager, I32 nSavepoint)
{
  I64 rc = SQLITE_OK;  //Return code
  I64 nCurrent = pPager->nSavepoint;  //Current number of savepoints
  I64 ii;  //Iterator variable
  CPagerSavepoint *aNew;  //New Pager.aSavepoint array

  //assert( pPager->eState>=PAGER_WRITER_LOCKED );
  //assert( assert_pager_state(pPager) );
  //assert( nSavepoint>nCurrent && pPager->useJournal );

  // Grow the Pager.aSavepoint array using realloc(). Return SQLITE_NOMEM
  //if the allocation fails. Otherwise, zero the new portion in case a
  //malloc failure occurs while populating it in the for(...) loop below.
  aNew = sqlite3Realloc(pPager->aSavepoint,sizeof(CPagerSavepoint)*nSavepoint)(CPagerSavepoint *);
  if (!aNew) {
    return SQLITE_NOMEM_BKPT;
  }
  MemSet(&aNew[nCurrent],0,(nSavepoint - nCurrent)*sizeof(CPagerSavepoint));
  pPager->aSavepoint = aNew;

  // Populate the PagerSavepoint structures just allocated.
  for (ii = nCurrent; ii < nSavepoint; ii++) {
    aNew[ii].nOrig = pPager->dbSize;
    if (pPager->jfd->pMethods != 0 && pPager->journalOff > 0) {
      aNew[ii].iOffset = pPager->journalOff;
    } else {
      aNew[ii].iOffset = pPager->sectorSize;
    }
    aNew[ii].iSubRec = pPager->nSubRec;
    aNew[ii].pInSavepoint = sqlite3BitvecCreate(pPager->dbSize);
    aNew[ii].bTruncateOnRelease = 1;
    if (!aNew[ii].pInSavepoint) {
      return SQLITE_NOMEM_BKPT;
    }
    if (0) {
    }
    pPager->nSavepoint = ii + 1;
  }
  //assert( pPager->nSavepoint==nSavepoint );
  return rc;
}

I32 sqlite3PagerOpenSavepoint(CPager *pPager, I32 nSavepoint)
{
  //assert( pPager->eState>=PAGER_WRITER_LOCKED );
  //assert( assert_pager_state(pPager) );

  if (nSavepoint > pPager->nSavepoint && pPager->useJournal) {
    return pagerOpenSavepoint(pPager,nSavepoint);
  } else {
    return SQLITE_OK;
  }
}

//This function is called to rollback or release (commit) a savepoint.
//The savepoint to release or rollback need not be the most recently
//created savepoint.
//Parameter op is always either SAVEPOINT_ROLLBACK or SAVEPOINT_RELEASE.
//If it is SAVEPOINT_RELEASE, then release and destroy the savepoint with
//index iSavepoint. If it is SAVEPOINT_ROLLBACK, then rollback all changes
//that have occurred since the specified savepoint was created.
//The savepoint to rollback or release is identified by parameter
//iSavepoint. A value of 0 means to operate on the outermost savepoint
//(the first created). A value of (Pager.nSavepoint-1) means operate
//on the most recently created savepoint. If iSavepoint is greater than
//(Pager.nSavepoint-1), then this function is a no-op.
//If a negative value is passed to this function, then the current
//transaction is rolled back. This is different to calling
//sqlite3PagerRollback() because this function does not terminate
//the transaction or unlock the database, it just restores the
//contents of the database to its original state.
//In any case, all savepoints with an index greater than iSavepoint
//are destroyed. If this is a release operation (op==SAVEPOINT_RELEASE),
//then savepoint iSavepoint is also destroyed.
//This function may return SQLITE_NOMEM if a memory allocation fails,
//or an IO error code if an IO error occurs while rolling back a
//savepoint. If no errors occur, SQLITE_OK is returned.
I32 sqlite3PagerSavepoint(CPager *pPager, I32 op, I32 iSavepoint)
{
  I64 sq_t1;
  CPagerSavepoint *sq_t2;
  I64 rc = pPager->errCode;

  //assert( op==SAVEPOINT_RELEASE || op==SAVEPOINT_ROLLBACK );
  //assert( iSavepoint>=0 || op==SAVEPOINT_ROLLBACK );

  if (rc == SQLITE_OK && iSavepoint < pPager->nSavepoint) {
    I64 ii;  //Iterator variable
    I64 nNew;  //Number of remaining savepoints after this op.

    // Figure out how many savepoints will still be active after this
    //operation. Store this value in nNew. Then free resources associated
    //with any savepoints that are destroyed by this operation.
    if (op == SAVEPOINT_RELEASE) {
      sq_t1 = 0;
    } else {
      sq_t1 = 1;
    }
    nNew = iSavepoint + sq_t1;
    for (ii = nNew; ii < pPager->nSavepoint; ii++) {
      sqlite3BitvecDestroy(pPager->aSavepoint[ii].pInSavepoint);
    }
    pPager->nSavepoint = nNew;

    // Truncate the sub-journal so that it only includes the parts
    //that are still in use.
    if (op == SAVEPOINT_RELEASE) {
      CPagerSavepoint *pRel = &pPager->aSavepoint[nNew];
      if (pRel->bTruncateOnRelease && pPager->sjfd->pMethods != 0) {
        // Only truncate if it is an in-memory sub-journal.
        if (sqlite3JournalIsInMemory(pPager->sjfd)) {
          I64 sz = (pPager->pageSize + 4)*pRel->iSubRec;
          rc = sqlite3OsTruncate(pPager->sjfd,sz);
          //assert( rc==SQLITE_OK );
        }
        pPager->nSubRec = pRel->iSubRec;
      }
      // Else this is a rollback operation, playback the specified savepoint.
      //If this is a temp-file, it is possible that the journal file has
      //not yet been opened. In this case there have been no changes to
      //the database file, so the playback operation can be skipped.
    } else if (0 || pPager->jfd->pMethods != 0) {
      CPagerSavepoint *pSavepoint;
      if (nNew == 0) {
        sq_t2 = 0;
      } else {
        sq_t2 = &pPager->aSavepoint[nNew - 1];
      }
      pSavepoint = sq_t2;
      rc = pagerPlaybackSavepoint(pPager,pSavepoint);
      //assert(rc!=SQLITE_DONE);
    }

  }

  return rc;
}

//Return the full pathname of the database file.
//Except, if the pager is in-memory only, then return an empty string if
//nullIfMemDb is true.  This routine is called with nullIfMemDb==1 when
//used to report the filename to the user, for compatibility with legacy
//behavior.  But when the Btree needs to know the filename for matching to
//shared cache, it uses nullIfMemDb==0 so that in-memory databases can
//participate in shared-cache.
//The return value to this routine is always safe to use with
//sqlite3_uri_parameter() and sqlite3_filename_database() and friends.
U8 *sqlite3PagerFilename(CPager *pPager, I32 nullIfMemDb)
{
  if (nullIfMemDb && (pPager->memDb || 0)) {
    return &sqlite3PagerFilename_zFake[4];
  } else {
    return pPager->zFilename;
  }
}

//Return the VFS structure for the pager.
Csqlite3_vfs *sqlite3PagerVfs(CPager *pPager)
{
  return pPager->pVfs;
}

//Return the file handle for the database file associated
//with the pager.  This might return NULL if the file has
//not yet been opened.
Csqlite3_file *sqlite3PagerFile(CPager *pPager)
{
  return pPager->fd;
}

//Return the file handle for the journal file (if it exists).
//This will be either the rollback journal or the WAL file.
Csqlite3_file *sqlite3PagerJrnlFile(CPager *pPager)
{
  return pPager->jfd;

}

//Return the full pathname of the journal file.
U8 *sqlite3PagerJournalname(CPager *pPager)
{
  return pPager->zJournal;
}

//Move the page pPg to location pgno in the file.
//There must be no references to the page previously located at
//pgno (which we call pPgOld) though that page is allowed to be
//in cache.  If the page previously located at pgno is not already
//in the rollback journal, it is not put there by by this routine.
//References to the page pPg remain valid. Updating any
//meta-data associated with pPg (i.e. data stored in the nExtra bytes
//allocated along with the page) is the responsibility of the caller.
//A transaction must be active when this routine is called. It used to be
//required that a statement transaction was not active, but this restriction
//has been removed (CREATE INDEX needs to move a page when a statement
//transaction is active).
//If the fourth argument, isCommit, is non-zero, then this page is being
//moved as part of a database reorganization just before the transaction
//is being committed. In this case, it is guaranteed that the database page
//pPg refers to will not be written to again within this transaction.
//This function may return SQLITE_NOMEM or an IO error code if an error
//occurs. Otherwise, it returns SQLITE_OK.
I32 sqlite3PagerMovepage(CPager *pPager, CPgHdr *pPg, U32 pgno, I32 isCommit)
{
  CPgHdr *pPgOld;  //The page being overwritten.
  I64 needSyncPgno = 0;  //Old value of pPg->pgno, if sync is required
  I64 rc;  //Return code
  I64 origPgno;  //The original page number

  //assert( pPg->nRef>0 );
  //assert( pPager->eState==PAGER_WRITER_CACHEMOD
  //       || pPager->eState==PAGER_WRITER_DBMOD
  //  );
  //assert( assert_pager_state(pPager) );

  // In order to be able to rollback, an in-memory database must journal
  //the page we are moving from.
  //assert( pPager->tempFile || !MEMDB );
  if (pPager->tempFile) {
    rc = sqlite3PagerWrite(pPg);
    if (rc) {
      return rc;
    }
  }

  // If the page being moved is dirty and has not been saved by the latest
  //savepoint, then save the current contents of the page into the
  //sub-journal now. This is required to handle the following scenario:

  //  BEGIN;
  //    <journal page X, then modify it in memory>
  //    SAVEPOINT one;
  //      <Move page X to location Y>
  //    ROLLBACK TO one;

  //If page X were not written to the sub-journal here, it would not
  //be possible to restore its contents when the "ROLLBACK TO one"
  //statement were is processed.

  //subjournalPage() may need to allocate space to store pPg->pgno into
  //one or more savepoint bitvecs. This is the reason this function
  //may return SQLITE_NOMEM.
  if ((pPg->flags & PGHDR_DIRTY) != 0 && SQLITE_OK != (rc = subjournalPageIfRequired(pPg))) {
    return rc;
  }

  // If the journal needs to be sync()ed before page pPg->pgno can
  //be written to, store pPg->pgno in local variable needSyncPgno.

  //If the isCommit flag is set, there is no need to remember that
  //the journal needs to be sync()ed before database page pPg->pgno
  //can be written to. The caller has already promised not to write to it.
  if ((pPg->flags & PGHDR_NEED_SYNC) && !isCommit) {
    needSyncPgno = pPg->pgno;
    //assert( pPager->journalMode==PAGER_JOURNALMODE_OFF ||
    //            pageInJournal(pPager, pPg) || pPg->pgno>pPager->dbOrigSize );
    //assert( pPg->flags&PGHDR_DIRTY );
  }

  // If the cache contains a page with page-number pgno, remove it
  //from its hash chain. Also, if the PGHDR_NEED_SYNC flag was set for
  //page pgno before the 'move' operation, it needs to be retained
  //for the page moved there.
  pPg->flags &= -9;
  pPgOld = sqlite3PagerLookup(pPager,pgno);
  //assert( !pPgOld || pPgOld->nRef==1 || CORRUPT_DB );
  if (pPgOld) {
    if (pPgOld->nRef > 1) {
      sqlite3PagerUnrefNotNull(pPgOld);
      return sqlite3CorruptError(67641);
    }
    pPg->flags |= pPgOld->flags & PGHDR_NEED_SYNC;
    if (pPager->tempFile) {
      // Do not discard pages from an in-memory database since we might
      //need to rollback later.  Just move the page out of the way.
      sqlite3PcacheMove(pPgOld,(pPager->dbSize + 1) & 0xFFFFFFFF);
    } else {
      sqlite3PcacheDrop(pPgOld);
    }
  }

  origPgno = pPg->pgno;
  sqlite3PcacheMove(pPg,pgno);
  sqlite3PcacheMakeDirty(pPg);

  // For an in-memory database, make sure the original page continues
  //to exist, in case the transaction needs to roll back.  Use pPgOld
  //as the original page since it has already been allocated.
  if (pPager->tempFile && pPgOld) {
    sqlite3PcacheMove(pPgOld,origPgno);
    sqlite3PagerUnrefNotNull(pPgOld);
  }

  if (needSyncPgno) {
    // If needSyncPgno is non-zero, then the journal file needs to be
    //sync()ed before any data is written to database file page needSyncPgno.
    //Currently, no such page exists in the page-cache and the
    //"is journaled" bitvec flag has been set. This needs to be remedied by
    //loading the page into the pager-cache and setting the PGHDR_NEED_SYNC
    //flag.

    //If the attempt to load the page into the page-cache fails, (due
    //to a malloc() or IO failure), clear the bit in the pInJournal[]
    //array. Otherwise, if the page is loaded and written again in
    //this transaction, it may be written to the database file before
    //it is synced into the journal file. This way, it may end up in
    //the journal file twice, but that is not a problem.
    CPgHdr *pPgHdr;
    rc = sqlite3PagerGet(pPager,needSyncPgno,&pPgHdr,0);
    if (rc != SQLITE_OK) {
      if (needSyncPgno <= pPager->dbOrigSize) {
        //assert( pPager->pTmpSpace!=0 );
        sqlite3BitvecClear(pPager->pInJournal,needSyncPgno,pPager->pTmpSpace);
      }
      return rc;
    }
    pPgHdr->flags |= PGHDR_NEED_SYNC;
    sqlite3PcacheMakeDirty(pPgHdr);
    sqlite3PagerUnrefNotNull(pPgHdr);
  }

  return SQLITE_OK;
}

//The page handle passed as the first argument refers to a dirty page
//with a page number other than iNew. This function changes the page's
//page number to iNew and sets the value of the PgHdr.flags field to
//the value passed as the third parameter.
U0 sqlite3PagerRekey(CPgHdr *pPg, U32 iNew, U16 flags)
{
  //assert( pPg->pgno!=iNew );
  pPg->flags = flags;
  sqlite3PcacheMove(pPg,iNew);
}

//Return a pointer to the data for the specified page.
U8 *sqlite3PagerGetData(CPgHdr *pPg)
{
  //assert( pPg->nRef>0 || pPg->pPager->memDb );
  return pPg->pData;
}

//Return a pointer to the Pager.nExtra bytes of "extra" space
//allocated along with the specified page.
U8 *sqlite3PagerGetExtra(CPgHdr *pPg)
{
  return pPg->pExtra;
}

//Get/set the locking-mode for this pager. Parameter eMode must be one
//of PAGER_LOCKINGMODE_QUERY, PAGER_LOCKINGMODE_NORMAL or
//PAGER_LOCKINGMODE_EXCLUSIVE. If the parameter is not _QUERY, then
//the locking-mode is set to the value specified.
//The returned value is either PAGER_LOCKINGMODE_NORMAL or
//PAGER_LOCKINGMODE_EXCLUSIVE, indicating the current (possibly updated)
//locking-mode.
I32 sqlite3PagerLockingMode(CPager *pPager, I32 eMode)
{
  //assert( eMode==PAGER_LOCKINGMODE_QUERY
  //            || eMode==PAGER_LOCKINGMODE_NORMAL
  //            || eMode==PAGER_LOCKINGMODE_EXCLUSIVE );
  //assert( PAGER_LOCKINGMODE_QUERY<0 );
  //assert( PAGER_LOCKINGMODE_NORMAL>=0 && PAGER_LOCKINGMODE_EXCLUSIVE>=0 );
  //assert( pPager->exclusiveMode || 0==sqlite3WalHeapMemory(pPager->pWal) );
  if (eMode >= 0 && !pPager->tempFile && !0) {
    pPager->exclusiveMode = eMode & 0xFF;
  }
  return pPager->exclusiveMode;
}

//Set the journal-mode for this pager. Parameter eMode must be one of:
//   PAGER_JOURNALMODE_DELETE
//   PAGER_JOURNALMODE_TRUNCATE
//   PAGER_JOURNALMODE_PERSIST
//   PAGER_JOURNALMODE_OFF
//   PAGER_JOURNALMODE_MEMORY
//   PAGER_JOURNALMODE_WAL
//The journalmode is set to the value specified if the change is allowed.
//The change may be disallowed for the following reasons:
//  *  An in-memory database can only have its journal_mode set to _OFF
//     or _MEMORY.
//  *  Temporary databases cannot have _WAL journalmode.
//The returned indicate the current (possibly updated) journal-mode.
I32 sqlite3PagerSetJournalMode(CPager *pPager, I32 eMode)
{
  I64 eOld = pPager->journalMode;  //Prior journalmode

  // The eMode parameter is always valid
  //assert(      eMode==PAGER_JOURNALMODE_DELETE
  //            || eMode==PAGER_JOURNALMODE_PERSIST
  //            || eMode==PAGER_JOURNALMODE_OFF
  //            || eMode==PAGER_JOURNALMODE_TRUNCATE
  //            || eMode==PAGER_JOURNALMODE_MEMORY
  //            || eMode==PAGER_JOURNALMODE_WAL         );

  // This routine is only called from the OP_JournalMode opcode, and
  //the logic there will never allow a temporary file to be changed
  //to WAL mode.
  //assert( pPager->tempFile==0 || eMode!=PAGER_JOURNALMODE_WAL );

  // Do allow the journalmode of an in-memory database to be set to
  //anything other than MEMORY or OFF
  if (pPager->memDb) {
    //assert( eOld==PAGER_JOURNALMODE_MEMORY || eOld==PAGER_JOURNALMODE_OFF );
    if (eMode != PAGER_JOURNALMODE_MEMORY && eMode != PAGER_JOURNALMODE_OFF) {
      eMode = eOld;
    }
  }

  if (eMode != eOld) {
    // Change the journal mode.
    //assert( pPager->eState!=PAGER_ERROR );
    pPager->journalMode = eMode & 0xFF;

    // When transitioning from TRUNCATE or PERSIST to any other journal
    //mode except WAL, unless the pager is in locking_mode=exclusive mode,
    //delete the journal file.
    //assert( (PAGER_JOURNALMODE_TRUNCATE & 5)==1 );
    //assert( (PAGER_JOURNALMODE_PERSIST & 5)==1 );
    //assert( (PAGER_JOURNALMODE_DELETE & 5)==0 );
    //assert( (PAGER_JOURNALMODE_MEMORY & 5)==4 );
    //assert( (PAGER_JOURNALMODE_OFF & 5)==0 );
    //assert( (PAGER_JOURNALMODE_WAL & 5)==5 );

    //assert( isOpen(pPager->fd) || pPager->exclusiveMode );
    if (!pPager->exclusiveMode && (eOld & 5) == 1 && (eMode & 1) == 0) {
      // In this case we would like to delete the journal file. If it is
      //not possible, then that is not a problem. Deleting the journal file
      //here is an optimization only.

      //Before deleting the journal file, obtain a RESERVED lock on the
      //database file. This ensures that the journal file is not deleted
      //while it is in use by some other client.
      sqlite3OsClose(pPager->jfd);
      if (pPager->eLock >= RESERVED_LOCK) {
        sqlite3OsDelete(pPager->pVfs,pPager->zJournal,0);
      } else {
        I64 rc = SQLITE_OK;
        I64 state = pPager->eState;
        //assert( state==PAGER_OPEN || state==PAGER_READER );
        if (state == PAGER_OPEN) {
          rc = sqlite3PagerSharedLock(pPager);
        }
        if (pPager->eState == PAGER_READER) {
          //assert( rc==SQLITE_OK );
          rc = pagerLockDb(pPager,RESERVED_LOCK);
        }
        if (rc == SQLITE_OK) {
          sqlite3OsDelete(pPager->pVfs,pPager->zJournal,0);
        }
        if (rc == SQLITE_OK && state == PAGER_READER) {
          pagerUnlockDb(pPager,SHARED_LOCK);
        } else if (state == PAGER_OPEN) {
          pager_unlock(pPager);
        }
        //assert( state==pPager->eState );
      }
    } else if (eMode == PAGER_JOURNALMODE_OFF || eMode == PAGER_JOURNALMODE_MEMORY) {
      sqlite3OsClose(pPager->jfd);
    }
  }

  // Return the new journal mode
  return pPager->journalMode;
}

//Return the current journal mode.
I32 sqlite3PagerGetJournalMode(CPager *pPager)
{
  return pPager->journalMode;
}

//Return TRUE if the pager is in a state where it is OK to change the
//journalmode.  Journalmode changes can only happen when the database
//is unmodified.
I32 sqlite3PagerOkToChangeJournalMode(CPager *pPager)
{
  //assert( assert_pager_state(pPager) );
  if (pPager->eState >= PAGER_WRITER_CACHEMOD) {
    return 0;
  }
  if (pPager->jfd->pMethods != 0 && pPager->journalOff > 0) {
    return 0;
  }
  return 1;
}

//Get/set the size-limit used for persistent journal files.
//Setting the size limit to -1 means no limit is enforced.
//An attempt to set a limit smaller than -1 is a no-op.
I64 sqlite3PagerJournalSizeLimit(CPager *pPager, I64 iLimit)
{
  if (iLimit >= -1) {
    pPager->journalSizeLimit = iLimit;
  }
  return pPager->journalSizeLimit;
}

//Return a pointer to the pPager->pBackup variable. The backup module
//in backup.c maintains the content of this variable. This module
//uses it opaquely as an argument to sqlite3BackupRestart() and
//sqlite3BackupUpdate() only.
Csqlite3_backup **sqlite3PagerBackupPtr(CPager *pPager)
{
  return &pPager->pBackup;
}

//Unless this is an in-memory or temporary database, clear the pager cache.
U0 sqlite3PagerClearCache(CPager *pPager)
{
  //assert( MEMDB==0 || pPager->tempFile );
  if (pPager->tempFile == 0) {
    pager_reset(pPager);
  }
}
;;

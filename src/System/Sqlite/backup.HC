//backup.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Return a pointer corresponding to database zDb (i.e. "main", "temp")
//in connection handle pDb. If such a database cannot be found, return
//a NULL pointer and write an error message to pErrorDb.
//If the "temp" database is requested, it may need to be opened by this
//function. If an error occurs while doing so, return 0 and write an
//error message to pErrorDb.
CBtree *findBtree(Csqlite3 *pErrorDb, Csqlite3 *pDb, U8 *zDb)
{
  I64 i;

  //assert( pDb!=0 );
  i = sqlite3FindDbName(pDb,zDb);
  if (i == 1) {
    CParse sParse;
    I64 rc = 0;
    sqlite3ParseObjectInit(&sParse,pDb);
    if (sqlite3OpenTempDatabase(&sParse)) {
      sqlite3ErrorWithMsg(pErrorDb,sParse.rc,"%s",sParse.zErrMsg);
      rc = SQLITE_ERROR;
    }
    sqlite3DbFree(pErrorDb,sParse.zErrMsg);
    sqlite3ParseObjectReset(&sParse);
    if (rc) {
      return 0;
    }
  }

  if (i < 0) {
    sqlite3ErrorWithMsg(pErrorDb,SQLITE_ERROR,"unknown database %s",zDb);
    return 0;
  }

  return pDb->aDb[i].pBt;
}

//Attempt to set the page size of the destination to match the page size
//of the source.
I32 setDestPgsz(CBtree *pDest, CBtree *pSrc)
{
  return sqlite3BtreeSetPageSize(pDest,sqlite3BtreeGetPageSize(pSrc),0,0);
}

//Check that there is no open read-transaction on the b-tree passed as the
//second argument. If there is not, return SQLITE_OK. Otherwise, if there
//is an open read-transaction, return SQLITE_ERROR and leave an error
//message in database handle db.
I32 checkReadTransaction(Csqlite3 *db, CBtree *p)
{
  if (sqlite3BtreeTxnState(p) != SQLITE_TXN_NONE) {
    sqlite3ErrorWithMsg(db,SQLITE_ERROR,"destination database is in use");
    return SQLITE_ERROR;
  }
  return SQLITE_OK;
}

//Create an sqlite3_backup process to copy the contents of zSrcDb from
//connection handle pSrcDb to zDestDb in pDestDb. If successful, return
//a pointer to the new sqlite3_backup object.
//If an error occurs, NULL is returned and an error code and error message
//stored in database handle pDestDb.
Csqlite3_backup *sqi_sqlite3_backup_init(Csqlite3 *pDestDb, U8 *zDestDb, Csqlite3 *pSrcDb,
    U8 *zSrcDb)
{
  Csqlite3_backup *p;  //Value to return

  // Lock the source database handle. The destination database
  //handle is not locked in this routine, but it is locked in
  //sqlite3_backup_step(). The user is required to ensure that no
  //other thread accesses the destination handle for the duration
  //of the backup operation.  Any attempt to use the destination
  //database connection while a backup is in progress may cause
  //a malfunction or a deadlock.

  if (pSrcDb == pDestDb) {
    sqlite3ErrorWithMsg(pDestDb,SQLITE_ERROR,"source and destination must be distinct");
    p = 0;
  } else {
    I64 nDest = sqlite3Strlen30(zDestDb);

    // Allocate space for a new sqlite3_backup object...
    //EVIDENCE-OF: R-64852-21591 The sqlite3_backup object is created by a
    //call to sqlite3_backup_init() and is destroyed by a call to
    //sqlite3_backup_finish().
    p = sqlite3MallocZero(sizeof(Csqlite3_backup) + nDest + 1)(Csqlite3_backup *);
    if (!p) {
      sqlite3Error(pDestDb,SQLITE_NOMEM_BKPT);
    } else {
      p->zDestDb = (&p[1])(U8 *);
      MemCpy(p->zDestDb,zDestDb,nDest);
    }
  }

  // If the allocation succeeded, populate the new object.
  if (p) {
    // Do not store the pointer to the destination b-tree at this point.
    //This is because there is nothing preventing it from being detached
    //or otherwise freed before the first call to sqlite3_backup_step()
    //on this object. The source b-tree does not have this problem, as
    //incrementing Btree.nBackup (see below) effectively locks the object.
    CBtree *pDest = findBtree(pDestDb,pDestDb,zDestDb);
    p->pSrc = findBtree(pDestDb,pSrcDb,zSrcDb);
    p->pDestDb = pDestDb;
    p->pSrcDb = pSrcDb;
    p->iNext = 1;
    p->isAttached = 0;

    if (0 == p->pSrc || 0 == pDest || checkReadTransaction(pDestDb,pDest) != SQLITE_OK) {
      // One (or both) of the named databases did not exist or an OOM
      //error was hit. Or there is a transaction open on the destination
      //database. The error has already been written into the pDestDb
      //handle. All that is left to do here is free the sqlite3_backup
      //structure.
      sqlite3_free(p);
      p = 0;
    }
  }
  if (p) {
    p->pSrc->nBackup++;
  }

  return p;
}

//Argument rc is an SQLite error code. Return true if this error is
//considered fatal if encountered during a backup operation. All errors
//are considered fatal except for SQLITE_BUSY and SQLITE_LOCKED and
//their associated extended error codes.
I32 isFatalError(I32 rc)
{
  I64 sq_t1;
  I64 prc = rc & 0xff;
  if (rc != SQLITE_OK && prc != SQLITE_BUSY && prc != SQLITE_LOCKED) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Parameter zSrcData points to a buffer containing the data for
//page iSrcPg from the source database. Copy this data into the
//destination database.
I32 backupOnePage(Csqlite3_backup *p, U32 iSrcPg, U8 *zSrcData, I32 bUpdate)
{
  I64 sq_t1;
  CPager *pDestPager = sqlite3BtreePager(p->pDest);
  I64 nSrcPgsz = sqlite3BtreeGetPageSize(p->pSrc);
  I64 nDestPgsz = sqlite3BtreeGetPageSize(p->pDest);
  I64 nCopy;
  if (nSrcPgsz < nDestPgsz) {
    sq_t1 = nSrcPgsz;
  } else {
    sq_t1 = nDestPgsz;
  }
  nCopy = sq_t1;
  I64 iEnd = iSrcPg*nSrcPgsz;
  I64 rc = SQLITE_OK;
  I64 iOff;

  //assert( sqlite3BtreeGetReserveNoMutex(p->pSrc)>=0 );
  //assert( p->bDestLocked );
  //assert( !isFatalError(p->rc) );
  //assert( iSrcPg!=PENDING_BYTE_PAGE(p->pSrc->pBt) );
  //assert( zSrcData );
  //assert( nSrcPgsz==nDestPgsz || sqlite3PagerIsMemdb(pDestPager)==0 );

  // This loop runs once for each destination page spanned by the source
  //page. For each iteration, variable iOff is set to the byte offset
  //of the destination page.
  for (iOff = iEnd - nSrcPgsz; rc == SQLITE_OK && iOff < iEnd; iOff += nDestPgsz) {
    CPgHdr *pDestPg = 0;
    I64 iDest = (((iOff/nDestPgsz) & 0xFFFFFFFF) + 1) & 0xFFFFFFFF;
    if (iDest == (((sqlite3PendingByte & 0xFFFFFFFF)/p->pDest->pBt->pageSize + 1) & 0xFFFFFFFF)) {
      continue;
    }
    if (SQLITE_OK == (rc = sqlite3PagerGet(pDestPager,iDest,&pDestPg,0)) &&
        SQLITE_OK == (rc = sqlite3PagerWrite(pDestPg))) {
      U8 *zIn = &zSrcData[iOff%nSrcPgsz];
      U8 *zDestData = sqlite3PagerGetData(pDestPg);
      U8 *zOut = &zDestData[iOff%nDestPgsz];

      // Copy the data from the source page into the destination page.
      //Then clear the Btree layer MemPage.isInit flag. Both this module
      //and the pager code use this trick (clearing the first byte
      //of the page 'extra' space to invalidate the Btree layers
      //cached parse of the page). MemPage.isInit is marked
      //"MUST BE FIRST" for this purpose.
      MemCpy(zOut,zIn,nCopy);
      sqlite3PagerGetExtra(pDestPg)[0] = 0;
      if (iOff == 0 && bUpdate == 0) {
        sqlite3Put4byte(&zOut[28],sqlite3BtreeLastPage(p->pSrc));
      }
    }
    sqlite3PagerUnref(pDestPg);
  }

  return rc;
}

//If pFile is currently larger than iSize bytes, then truncate it to
//exactly iSize bytes. If pFile is not larger than iSize bytes, then
//this function is a no-op.
//Return SQLITE_OK if everything is successful, or an SQLite error
//code if an error occurs.
I32 backupTruncateFile(Csqlite3_file *pFile, I64 iSize)
{
  I64 iCurrent;
  I64 rc = sqlite3OsFileSize(pFile,&iCurrent);
  if (rc == SQLITE_OK && iCurrent > iSize) {
    rc = sqlite3OsTruncate(pFile,iSize);
  }
  return rc;
}

//Register this backup object with the associated source pager for
//callbacks when pages are changed or the cache invalidated.
U0 attachBackupObject(Csqlite3_backup *p)
{
  Csqlite3_backup **pp;
  //assert( sqlite3BtreeHoldsMutex(p->pSrc) );
  pp = sqlite3PagerBackupPtr(sqlite3BtreePager(p->pSrc));
  p->pNext = *pp;
  *pp = p;
  p->isAttached = 1;
}

//Copy nPage pages from the source b-tree to the destination.
I32 sqi_sqlite3_backup_step(Csqlite3_backup *p, I32 nPage)
{
  I64 rc;
  I64 destMode = 0;  //Destination journal mode
  I64 pgszSrc = 0;  //Source page size
  I64 pgszDest = 0;  //Destination page size

  if (p->pDestDb) {
  }

  rc = p->rc;
  if (!isFatalError(rc)) {
    CPager *pSrcPager = sqlite3BtreePager(p->pSrc);  //Source pager
    CBtree *pDest = 0;  //Dest btree
    CPager *pDestPager = 0;  //Dest pager
    I64 ii;  //Iterator variable
    I64 nSrcPage = -1;  //Size of source db in pages
    I64 bCloseTrans = 0;  //True if src db requires unlocking

    // If the source pager is currently in a write-transaction, return
    //SQLITE_BUSY immediately.
    if (p->pDestDb && p->pSrc->pBt->inTransaction == TRANS_WRITE) {
      rc = SQLITE_BUSY;
    } else {
      rc = SQLITE_OK;
    }

    // If there is no open read-transaction on the source database, open
    //one now. If a transaction is opened here, then it will be closed
    //before this function exits.
    if (rc == SQLITE_OK && SQLITE_TXN_NONE == sqlite3BtreeTxnState(p->pSrc)) {
      rc = sqlite3BtreeBeginTrans(p->pSrc,0,0);
      bCloseTrans = 1;
    }

    // Locate the destination btree and pager.
    if ((pDest = p->pDest) == 0) {
      pDest = findBtree(p->pDestDb,p->pDestDb,p->zDestDb);
    }
    if (pDest == 0) {
      rc = SQLITE_ERROR;
    } else {
      pDestPager = sqlite3BtreePager(pDest);
    }

    // If the destination database has not yet been locked (i.e. if this
    //is the first call to backup_step() for the current backup operation),
    //try to set its page size to the same as the source database. This
    //is especially important on ZipVFS systems, as in that case it is
    //not possible to create a database file that uses one page size by
    //writing to it with another.
    if (p->bDestLocked == 0 && rc == SQLITE_OK && setDestPgsz(pDest,p->pSrc) == SQLITE_NOMEM) {
      rc = SQLITE_NOMEM;
    }

    // Lock the destination database, if it is not locked already.
    if (SQLITE_OK == rc && p->bDestLocked == 0 && SQLITE_OK == (rc = sqlite3BtreeBeginTrans(pDest,2,
        (&p->iDestSchema)(I32 *)))) {
      p->bDestLocked = 1;
      p->pDest = pDest;
    }

    // Do not allow backup if the destination database is in WAL mode
    //and the page sizes are different between source and destination
    if (rc == SQLITE_OK) {
      pgszSrc = sqlite3BtreeGetPageSize(p->pSrc);
      pgszDest = sqlite3BtreeGetPageSize(p->pDest);
      destMode = sqlite3PagerGetJournalMode(sqlite3BtreePager(p->pDest));
      if ((destMode == PAGER_JOURNALMODE_WAL || sqlite3PagerIsMemdb(pDestPager)) &&
          pgszSrc != pgszDest) {
        rc = SQLITE_READONLY;
      }
    }

    // Now that there is a read-lock on the source database, query the
    //source pager for the number of pages in the database.
    nSrcPage = SqI32(sqlite3BtreeLastPage(p->pSrc));
    //assert( nSrcPage>=0 );
    for (ii = 0; (nPage < 0 || ii < nPage) && p->iNext <= (nSrcPage & 0xFFFFFFFF) && !rc; ii++) {
      I64 iSrcPg = p->iNext;  //Source page number
      if (iSrcPg != (((sqlite3PendingByte & 0xFFFFFFFF)/p->pSrc->pBt->pageSize + 1) & 0xFFFFFFFF)) {
        CPgHdr *pSrcPg;  //Source page object
        rc = sqlite3PagerGet(pSrcPager,iSrcPg,&pSrcPg,PAGER_GET_READONLY);
        if (rc == SQLITE_OK) {
          rc = backupOnePage(p,iSrcPg,sqlite3PagerGetData(pSrcPg),0);
          sqlite3PagerUnref(pSrcPg);
        }
      }
      p->iNext++;
    }
    if (rc == SQLITE_OK) {
      p->nPagecount = nSrcPage;
      p->nRemaining = (((nSrcPage + 1) & 0xFFFFFFFF) - p->iNext) & 0xFFFFFFFF;
      if (p->iNext > (nSrcPage & 0xFFFFFFFF)) {
        rc = SQLITE_DONE;
      } else if (!p->isAttached) {
        attachBackupObject(p);
      }
    }

    // Update the schema version field in the destination database. This
    //is to make sure that the schema-version really does change in
    //the case where the source and destination databases have the
    //same schema version.
    if (rc == SQLITE_DONE) {
      if (nSrcPage == 0) {
        rc = sqlite3BtreeNewDb(p->pDest);
        nSrcPage = 1;
      }
      if (rc == SQLITE_OK || rc == SQLITE_DONE) {
        rc = sqlite3BtreeUpdateMeta(p->pDest,1,(p->iDestSchema + 1) & 0xFFFFFFFF);
      }
      if (rc == SQLITE_OK) {
        if (p->pDestDb) {
          sqlite3ResetAllSchemasOfConnection(p->pDestDb);
        }
        if (destMode == PAGER_JOURNALMODE_WAL) {
          rc = sqlite3BtreeSetVersion(p->pDest,2);
        }
      }
      if (rc == SQLITE_OK) {
        I64 nDestTruncate;
        // Set nDestTruncate to the final number of pages in the destination
        //database. The complication here is that the destination page
        //size may be different to the source page size.

        //If the source page size is smaller than the destination page size,
        //round up. In this case the call to sqlite3OsTruncate() below will
        //fix the size of the file. However it is important to call
        //sqlite3PagerTruncateImage() here so that any pages in the
        //destination file that lie beyond the nDestTruncate page mark are
        //journalled by PagerCommitPhaseOne() before they are destroyed
        //by the file truncation.
        //assert( pgszSrc==sqlite3BtreeGetPageSize(p->pSrc) );
        //assert( pgszDest==sqlite3BtreeGetPageSize(p->pDest) );
        if (pgszSrc < pgszDest) {
          I64 ratio = pgszDest/pgszSrc;
          nDestTruncate = (nSrcPage + ratio - 1)/ratio;
          if (nDestTruncate == SqI32(((sqlite3PendingByte & 0xFFFFFFFF)/p->pDest->pBt->pageSize + 1) & 0xFFFFFFFF)) {
            nDestTruncate--;
          }
        } else {
          nDestTruncate = nSrcPage*(pgszSrc/pgszDest);
        }
        //assert( nDestTruncate>0 );

        if (pgszSrc < pgszDest) {
          // If the source page-size is smaller than the destination page-size,
          //two extra things may need to happen:

          //  * The destination may need to be truncated, and

          //  * Data stored on the pages immediately following the
          //    pending-byte page in the source database may need to be
          //    copied into the destination database.
          I64 iSize = pgszSrc*nSrcPage;
          Csqlite3_file *pFile = sqlite3PagerFile(pDestPager);
          U32 noreg iPg;
          I32 nDstPage;
          I64 iOff;
          I64 iEnd;

          //assert( pFile );
          //assert( nDestTruncate==0
          //              || (i64)nDestTruncate*(i64)pgszDest >= iSize || (
          //                nDestTruncate==(int)(PENDING_BYTE_PAGE(p->pDest->pBt)-1)
          //             && iSize>=PENDING_BYTE && iSize<=PENDING_BYTE+pgszDest
          //          ));

          // This block ensures that all data required to recreate the original
          //database has been stored in the journal for pDestPager and the
          //journal synced to disk. So at this point we may safely modify
          //the database file in any way, knowing that if a power failure
          //occurs, the original database will be reconstructed from the
          //journal file.
          sqlite3PagerPagecount(pDestPager,&nDstPage);
          for (iPg = nDestTruncate; rc == SQLITE_OK && iPg <= (nDstPage & 0xFFFFFFFF); iPg++) {
            if (iPg != (((sqlite3PendingByte & 0xFFFFFFFF)/p->pDest->pBt->pageSize + 1) & 0xFFFFFFFF)) {
              CPgHdr *pPg;
              rc = sqlite3PagerGet(pDestPager,iPg,&pPg,0);
              if (rc == SQLITE_OK) {
                rc = sqlite3PagerWrite(pPg);
                sqlite3PagerUnref(pPg);
              }
            }
          }
          if (rc == SQLITE_OK) {
            rc = sqlite3PagerCommitPhaseOne(pDestPager,0,1);
          }

          // Write the extra pages and truncate the database file as required
          if (sqlite3PendingByte + pgszDest < iSize) {
            iEnd = sqlite3PendingByte + pgszDest;
          } else {
            iEnd = iSize;
          }
          for (iOff = sqlite3PendingByte + pgszSrc; rc == SQLITE_OK &&
              iOff < iEnd; iOff += pgszSrc) {
            pSrcPg = 0;
            iSrcPg = (iOff/pgszSrc + 1) & 0xFFFFFFFF;
            rc = sqlite3PagerGet(pSrcPager,iSrcPg,&pSrcPg,0);
            if (rc == SQLITE_OK) {
              U8 *zData = sqlite3PagerGetData(pSrcPg);
              rc = sqlite3OsWrite(pFile,zData,pgszSrc,iOff);
            }
            sqlite3PagerUnref(pSrcPg);
          }
          if (rc == SQLITE_OK) {
            rc = backupTruncateFile(pFile,iSize);
          }

          // Sync the database file to disk.
          if (rc == SQLITE_OK) {
            rc = sqlite3PagerSync(pDestPager,0);
          }
        } else {
          sqlite3PagerTruncateImage(pDestPager,nDestTruncate & 0xFFFFFFFF);
          rc = sqlite3PagerCommitPhaseOne(pDestPager,0,0);
        }

        // Finish committing the transaction to the destination database.
        if (SQLITE_OK == rc && SQLITE_OK == (rc = sqlite3BtreeCommitPhaseTwo(p->pDest,0))) {
          if (p->pDest->inTrans == TRANS_READ) {
            I32 nNew;
            sqlite3PagerPagecount(pDestPager,&nNew);
            p->pDest->pBt->nPage = nNew & 0xFFFFFFFF;
          }
          rc = SQLITE_DONE;
        }
      }
    }

    // If bCloseTrans is true, then this function opened a read transaction
    //on the source database. Close the read transaction here. There is
    //no need to check the return values of the btree methods here, as
    //"committing" a read-only transaction cannot fail.
    if (bCloseTrans) {
      sqlite3BtreeCommitPhaseOne(p->pSrc,0);
      sqlite3BtreeCommitPhaseTwo(p->pSrc,0);
      //assert( rc2==SQLITE_OK );
    }

    if (rc == SQLITE_IOERR_NOMEM) {
      rc = SQLITE_NOMEM_BKPT;
    }
    p->rc = rc;
  }
  if (p->pDestDb) {
  }
  return rc;
}

//Release all resources associated with an sqlite3_backup* handle.
I32 sqi_sqlite3_backup_finish(Csqlite3_backup *p)
{
  Csqlite3_backup **pp;  //Ptr to head of pagers backup list
  Csqlite3 *pSrcDb;  //Source database connection
  I64 rc;  //Value to return

  // Enter the mutexes
  if (p == 0) {
    return SQLITE_OK;
  }
  pSrcDb = p->pSrcDb;
  if (p->pDestDb) {
  }

  // Detach this backup from the source pager.
  if (p->pDestDb) {
    p->pSrc->nBackup--;
  }
  if (p->isAttached) {
    pp = sqlite3PagerBackupPtr(sqlite3BtreePager(p->pSrc));
    //assert( pp!=0 );
    while (*pp != p) {
      pp = &(*pp)->pNext;
      //assert( pp!=0 );
    }
    *pp = p->pNext;
  }

  // If a transaction is still open on the Btree, roll it back.
  if (p->pDest) {
    sqlite3BtreeRollback(p->pDest,SQLITE_OK,0);
  }

  // Set the error code of the destination database handle.
  if (p->rc == SQLITE_DONE) {
    rc = SQLITE_OK;
  } else {
    rc = p->rc;
  }
  if (p->pDestDb) {
    sqlite3Error(p->pDestDb,rc);

    // Exit the mutexes and free the backup context structure.
    sqlite3LeaveMutexAndCloseZombie(p->pDestDb);
  }
  if (p->pDestDb) {
    // EVIDENCE-OF: R-64852-21591 The sqlite3_backup object is created by a
    //call to sqlite3_backup_init() and is destroyed by a call to
    //sqlite3_backup_finish().
    sqlite3_free(p);
  }
  sqlite3LeaveMutexAndCloseZombie(pSrcDb);
  return rc;
}

//Return the number of pages still to be backed up as of the most recent
//call to sqlite3_backup_step().
I32 sqlite3_backup_remaining(Csqlite3_backup *p)
{
  return SqI32(p->nRemaining);
}

//Return the total number of pages in the source database as of the most
//recent call to sqlite3_backup_step().
I32 sqlite3_backup_pagecount(Csqlite3_backup *p)
{
  return SqI32(p->nPagecount);
}

//This function is called after the contents of page iPage of the
//source database have been modified. If page iPage has already been
//copied into the destination database, then the data written to the
//destination is now invalidated. The destination copy of iPage needs
//to be updated with the new data before the backup operation is
//complete.
//It is assumed that the mutex associated with the BtShared object
//corresponding to the source database is held when this function is
//called.
U0 backupUpdate(Csqlite3_backup *p, U32 iPage, U8 *aData)
{
  //assert( p!=0 );
  do {
    //assert( sqlite3_mutex_held(p->pSrc->pBt->mutex) );
    if (!isFatalError(p->rc) && iPage < p->iNext) {
      // The backup process p has already copied page iPage. But now it
      //has been modified by a transaction on the source pager. Copy
      //the new data into the backup.
      I64 rc;
      //assert( p->pDestDb );
      rc = backupOnePage(p,iPage,aData,1);
      //assert( rc!=SQLITE_BUSY && rc!=SQLITE_LOCKED );
      if (rc != SQLITE_OK) {
        p->rc = rc;
      }
    }
  } while ((p = p->pNext) != 0);
}

U0 sqlite3BackupUpdate(Csqlite3_backup *pBackup, U32 iPage, U8 *aData)
{
  if (pBackup) {
    backupUpdate(pBackup,iPage,aData);
  }
}

//Restart the backup process. This is called when the pager layer
//detects that the database has been modified by an external database
//connection. In this case there is no way of knowing which of the
//pages that have been copied into the destination database are still
//valid and which are not, so the entire process needs to be restarted.
//It is assumed that the mutex associated with the BtShared object
//corresponding to the source database is held when this function is
//called.
U0 sqlite3BackupRestart(Csqlite3_backup *pBackup)
{
  Csqlite3_backup *p;  //Iterator variable
  for (p = pBackup; p; p = p->pNext) {
    //assert( sqlite3_mutex_held(p->pSrc->pBt->mutex) );
    p->iNext = 1;
  }
}

//Copy the complete content of pBtFrom into pBtTo.  A transaction
//must be active for both files.
//The size of file pTo may be reduced by this operation. If anything
//goes wrong, the transaction on pTo is rolled back. If successful, the
//transaction is committed before returning.
I32 sqlite3BtreeCopyFile(CBtree *pTo, CBtree *pFrom)
{
  I64 rc;
  Csqlite3_file *pFd;  //File descriptor for database pTo
  Csqlite3_backup b;

  //assert( sqlite3BtreeTxnState(pTo)==SQLITE_TXN_WRITE );
  pFd = sqlite3PagerFile(sqlite3BtreePager(pTo));
  if (pFd->pMethods) {
    I64 nByte = sqlite3BtreeGetPageSize(pFrom)*sqlite3BtreeLastPage(pFrom);
    rc = sqlite3OsFileControl(pFd,SQLITE_FCNTL_OVERWRITE,&nByte);
    if (rc == SQLITE_NOTFOUND) {
      rc = SQLITE_OK;
    }
    if (rc) {
      goto copy_finished;
    }
  }

  // Set up an sqlite3_backup object. sqlite3_backup.pDestDb must be set
  //to 0. This is used by the implementations of sqlite3_backup_step()
  //and sqlite3_backup_finish() to detect that they are being called
  //from this function, not directly by the user.
  MemSet(&b,0,sizeof(Csqlite3_backup));
  b.pSrcDb = pFrom->db;
  b.pSrc = pFrom;
  b.pDest = pTo;
  b.iNext = 1;

  // 0x7FFFFFFF is the hard limit for the number of pages in a database
  //file. By passing this as the number of pages to copy to
  //sqlite3_backup_step(), we can guarantee that the copy finishes
  //within a single call (unless an error occurs). The assert() statement
  //checks this assumption - (p->rc) should be set to either SQLITE_DONE
  //or an error code.
  sqi_sqlite3_backup_step(&b,0x7FFFFFFF);
  //assert( b.rc!=SQLITE_OK );

  rc = sqi_sqlite3_backup_finish(&b);
  if (rc == SQLITE_OK) {
    pTo->pBt->btsFlags &= -3;
  } else {
    sqlite3PagerClearCache(sqlite3BtreePager(b.pDest));
  }

  //assert( sqlite3BtreeTxnState(pTo)!=SQLITE_TXN_WRITE );
copy_finished:
  return rc;
}
;;

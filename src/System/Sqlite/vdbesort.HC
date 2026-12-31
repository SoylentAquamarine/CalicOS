//vdbesort.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 vdbeSorterCompareInt_aLen[10]=
{
 0,1,2,3,4,6,8,0,0,0};

//Free all memory belonging to the PmaReader object passed as the
//argument. All structure fields are set to zero before returning.
U0 vdbePmaReaderClear(CPmaReader *pReadr)
{
  sqlite3_free(pReadr->aAlloc);
  sqlite3_free(pReadr->aBuffer);
  if (pReadr->aMap) {
    sqlite3OsUnfetch(pReadr->pFd,0,pReadr->aMap);
  }
  vdbeIncrFree(pReadr->pIncr);
  MemSet(pReadr,0,sizeof(CPmaReader));
}

//Read the next nByte bytes of data from the PMA p.
//If successful, set *ppOut to point to a buffer containing the data
//and return SQLITE_OK. Otherwise, if an error occurs, return an SQLite
//error code.
//The buffer returned in *ppOut is only valid until the
//next call to this function.
I32 vdbePmaReadBlob(CPmaReader *p, I32 nByte, U8 **ppOut)
{
  I64 sq_t1;
  I64 iBuf;  //Offset within buffer to read from
  I64 nAvail;  //Bytes of data available in buffer

  if (p->aMap) {
    *ppOut = &p->aMap[p->iReadOff];
    p->iReadOff += nByte;
    return SQLITE_OK;
  }

  //assert( p->aBuffer );

  // If there is no more data to be read from the buffer, read the next
  //p->nBuffer bytes of data from the file into it. Or, if there are less
  //than p->nBuffer bytes remaining in the PMA, read all remaining data.
  iBuf = SqI32(p->iReadOff%p->nBuffer);
  if (iBuf == 0) {
    I64 nRead;  //Bytes to read from disk
    I64 rc;  //sqlite3OsRead() return code

    // Determine how many bytes of data to read.
    if (p->iEof - p->iReadOff > p->nBuffer) {
      nRead = p->nBuffer;
    } else {
      nRead = SqI32(p->iEof - p->iReadOff);
    }
    //assert( nRead>0 );

    // Readr data from the file. Return early if an error occurs.
    rc = sqlite3OsRead(p->pFd,p->aBuffer,nRead,p->iReadOff);
    //assert( rc!=SQLITE_IOERR_SHORT_READ );
    if (rc != SQLITE_OK) {
      return rc;
    }
  }
  nAvail = p->nBuffer - iBuf;

  if (nByte <= nAvail) {
    // The requested data is available in the in-memory buffer. In this
    //case there is no need to make a copy of the data, just return a
    //pointer into the buffer to the caller.
    *ppOut = &p->aBuffer[iBuf];
    p->iReadOff += nByte;
  } else {
    // The requested data is not all available in the in-memory buffer.
    //In this case, allocate space at p->aAlloc[] to copy the requested
    //range into. Then return a copy of pointer p->aAlloc to the caller.
    I64 nRem;  //Bytes remaining to copy

    // Extend the p->aAlloc[] allocation if required.
    if (p->nAlloc < nByte) {
      U8 *aNew;
      I64 nNew;
      if (128 > 2*p->nAlloc) {
        sq_t1 = 128;
      } else {
        sq_t1 = 2*p->nAlloc;
      }
      nNew = sq_t1;
      while (nByte > nNew) {
        nNew = nNew*2;
      }
      aNew = sqlite3Realloc(p->aAlloc,nNew);
      if (!aNew) {
        return SQLITE_NOMEM_BKPT;
      }
      p->nAlloc = nNew;
      p->aAlloc = aNew;
    }

    // Copy as much data as is available in the buffer into the start of
    //p->aAlloc[].
    MemCpy(p->aAlloc,&p->aBuffer[iBuf],nAvail);
    p->iReadOff += nAvail;
    nRem = nByte - nAvail;

    // The following loop copies up to p->nBuffer bytes per iteration into
    //the p->aAlloc[] buffer.
    while (nRem > 0) {
      // vdbePmaReadBlob() return code
      I64 nCopy;  //Number of bytes to copy
      U8 *aNext = 0;  //Pointer to buffer to copy data from

      nCopy = nRem;
      if (nRem > p->nBuffer) {
        nCopy = p->nBuffer;
      }
      rc = vdbePmaReadBlob(p,nCopy,&aNext);
      if (rc != SQLITE_OK) {
        return rc;
      }
      //assert( aNext!=p->aAlloc );
      //assert( aNext!=0 );
      MemCpy(&p->aAlloc[nByte - nRem],aNext,nCopy);
      nRem -= nCopy;
    }

    *ppOut = p->aAlloc;
  }

  return SQLITE_OK;
}

//Read a varint from the stream of data accessed by p. Set *pnOut to
//the value read.
I32 vdbePmaReadVarint(CPmaReader *p, U64 *pnOut)
{
  I64 iBuf;

  if (p->aMap) {
    p->iReadOff += sqlite3GetVarint(&p->aMap[p->iReadOff],pnOut);
  } else {
    iBuf = SqI32(p->iReadOff%p->nBuffer);
    if (iBuf && p->nBuffer - iBuf >= 9) {
      p->iReadOff += sqlite3GetVarint(&p->aBuffer[iBuf],pnOut);
    } else {
      U8 aVarint[16];
      U8 *a;
      I64 i = 0;
      I64 rc;
      do {
        rc = vdbePmaReadBlob(p,1,&a);
        if (rc) {
          return rc;
        }
        aVarint[i++ & 0xf] = a[0];
      } while ((a[0] & 0x80) != 0);
      sqlite3GetVarint(aVarint,pnOut);
    }
  }

  return SQLITE_OK;
}

//Attempt to memory map file pFile. If successful, set *pp to point to the
//new mapping and return SQLITE_OK. If the mapping is not attempted
//(because the file is too large or the VFS layer is configured not to use
//mmap), return SQLITE_OK and set *pp to NULL.
//Or, if an error occurs, return an SQLite error code. The final value of
//*pp is undefined in this case.
I32 vdbeSorterMapFile(CSortSubtask *pTask, CSorterFile *pFile, U8 **pp)
{
  I64 rc = SQLITE_OK;
  if (pFile->iEof <= pTask->pSorter->db->nMaxSorterMmap) {
    Csqlite3_file *pFd = pFile->pFd;
    if (pFd->pMethods->iVersion >= 3) {
      rc = sqlite3OsFetch(pFd,0,SqI32(pFile->iEof),pp);
    }
  }
  return rc;
}

//Attach PmaReader pReadr to file pFile (if it is not already attached to
//that file) and seek it to offset iOff within the file.  Return SQLITE_OK
//if successful, or an SQLite error code if an error occurs.
I32 vdbePmaReaderSeek(CSortSubtask *pTask, CPmaReader *pReadr, CSorterFile *pFile, I64 iOff)
{
  I64 rc = SQLITE_OK;

  //assert( pReadr->pIncr==0 || pReadr->pIncr->bEof==0 );

  if (sqlite3FaultSim(201)) {
    return SQLITE_IOERR_READ;
  }
  if (pReadr->aMap) {
    sqlite3OsUnfetch(pReadr->pFd,0,pReadr->aMap);
    pReadr->aMap = 0;
  }
  pReadr->iReadOff = iOff;
  pReadr->iEof = pFile->iEof;
  pReadr->pFd = pFile->pFd;

  rc = vdbeSorterMapFile(pTask,pFile,&pReadr->aMap);
  if (rc == SQLITE_OK && pReadr->aMap == 0) {
    I64 pgsz = pTask->pSorter->pgsz;
    I64 iBuf = SqI32(pReadr->iReadOff%pgsz);
    if (pReadr->aBuffer == 0) {
      pReadr->aBuffer = sqlite3Malloc(pgsz);
      if (pReadr->aBuffer == 0) {
        rc = SQLITE_NOMEM_BKPT;
      }
      pReadr->nBuffer = pgsz;
    }
    if (rc == SQLITE_OK && iBuf) {
      I64 nRead = pgsz - iBuf;
      if (pReadr->iReadOff + nRead > pReadr->iEof) {
        nRead = SqI32(pReadr->iEof - pReadr->iReadOff);
      }
      rc = sqlite3OsRead(pReadr->pFd,&pReadr->aBuffer[iBuf],nRead,pReadr->iReadOff);
    }
  }

  return rc;
}

//Advance PmaReader pReadr to the next key in its PMA. Return SQLITE_OK if
//no error occurs, or an SQLite error code if one does.
I32 vdbePmaReaderNext(CPmaReader *pReadr)
{
  I64 rc = SQLITE_OK;  //Return Code
  U64 nRec = 0;  //Size of record in bytes

  if (pReadr->iReadOff >= pReadr->iEof) {
    CIncrMerger *pIncr = pReadr->pIncr;
    I64 bEof = 1;
    if (pIncr) {
      rc = vdbeIncrSwap(pIncr);
      if (rc == SQLITE_OK && pIncr->bEof == 0) {
        rc = vdbePmaReaderSeek(pIncr->pTask,pReadr,&pIncr->aFile[0],pIncr->iStartOff);
        bEof = 0;
      }
    }

    if (bEof) {
      // This is an EOF condition
      vdbePmaReaderClear(pReadr);
      return rc;
    }
  }

  if (rc == SQLITE_OK) {
    rc = vdbePmaReadVarint(pReadr,&nRec);
  }
  if (rc == SQLITE_OK) {
    pReadr->nKey = SqI32(nRec);
    rc = vdbePmaReadBlob(pReadr,SqI32(nRec),&pReadr->aKey);
  }

  return rc;
}

//Initialize PmaReader pReadr to scan through the PMA stored in file pFile
//starting at offset iStart and ending at offset iEof-1. This function
//leaves the PmaReader pointing to the first key in the PMA (or EOF if the
//PMA is empty).
//If the pnByte parameter is NULL, then it is assumed that the file
//contains a single PMA, and that that PMA omits the initial length varint.
I32 vdbePmaReaderInit(CSortSubtask *pTask, CSorterFile *pFile, I64 iStart, CPmaReader *pReadr,
    I64 *pnByte)
{
  I64 rc;

  //assert( pFile->iEof>iStart );
  //assert( pReadr->aAlloc==0 && pReadr->nAlloc==0 );
  //assert( pReadr->aBuffer==0 );
  //assert( pReadr->aMap==0 );

  rc = vdbePmaReaderSeek(pTask,pReadr,pFile,iStart);
  if (rc == SQLITE_OK) {
    U64 nByte = 0;  //Size of PMA in bytes
    rc = vdbePmaReadVarint(pReadr,&nByte);
    pReadr->iEof = pReadr->iReadOff + nByte;
    *pnByte += nByte;
  }

  if (rc == SQLITE_OK) {
    rc = vdbePmaReaderNext(pReadr);
  }
  return rc;
}

//A version of vdbeSorterCompare() that assumes that it has already been
//determined that the first field of key1 is equal to the first field of
//key2.
I32 vdbeSorterCompareTail(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1, U8 *pKey2,
    I32 nKey2)
{
  CUnpackedRecord *r2 = pTask->pUnpacked;
  if (*pbKey2Cached == 0) {
    sqlite3VdbeRecordUnpack(nKey2,pKey2,r2);
    *pbKey2Cached = 1;
  }
  return sqlite3VdbeRecordCompareWithSkip(nKey1,pKey1,r2,1);
}

//Compare key1 (buffer pKey1, size nKey1 bytes) with key2 (buffer pKey2,
//size nKey2 bytes). Use (pTask->pKeyInfo) for the collation sequences
//used by the comparison. Return the result of the comparison.
//If IN/OUT parameter *pbKey2Cached is true when this function is called,
//it is assumed that (pTask->pUnpacked) contains the unpacked version
//of key2. If it is false, (pTask->pUnpacked) is populated with the unpacked
//version of key2 and *pbKey2Cached set to true before returning.
//If an OOM error is encountered, (pTask->pUnpacked->error_rc) is set
//to SQLITE_NOMEM.
I32 vdbeSorterCompare(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1, U8 *pKey2,
    I32 nKey2)
{
  CUnpackedRecord *r2 = pTask->pUnpacked;
  if (!*pbKey2Cached) {
    sqlite3VdbeRecordUnpack(nKey2,pKey2,r2);
    *pbKey2Cached = 1;
  }
  return sqlite3VdbeRecordCompare(nKey1,pKey1,r2);
}

//A specially optimized version of vdbeSorterCompare() that assumes that
//the first field of each key is a TEXT value and that the collation
//sequence to compare them with is BINARY.
I32 vdbeSorterCompareText(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1, U8 *pKey2,
    I32 nKey2)
{
  I64 sq_t1;
  U8 *p1 = pKey1;
  U8 *p2 = pKey2;
  U8 *v1 = &p1[p1[0]];  //Pointer to value 1
  U8 *v2 = &p2[p2[0]];  //Pointer to value 2

  I32 n1;
  I32 n2;
  I64 res;

  n1 = p1[1];
  if (n1 >= 128) {
    sqlite3GetVarint32(&p1[1],(&n1)(U32 *));
  }
  n2 = p2[1];
  if (n2 >= 128) {
    sqlite3GetVarint32(&p2[1],(&n2)(U32 *));
  }
  if (n1 < n2) {
    sq_t1 = n1;
  } else {
    sq_t1 = n2;
  }
  res = SqMemCmp(v1,v2,(sq_t1 - 13)/2);
  if (res == 0) {
    res = n1 - n2;
  }

  if (res == 0) {
    if (pTask->pSorter->pKeyInfo->nKeyField > 1) {
      res = vdbeSorterCompareTail(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2);
    }
    //assert( pTask->pSorter->pKeyInfo->aSortFlags!=0 );
    //assert( !(pTask->pSorter->pKeyInfo->aSortFlags[0]&KEYINFO_ORDER_BIGNULL) );
  } else if (pTask->pSorter->pKeyInfo->aSortFlags[0]) {
    res = res*-1;
  }

  return res;
}

//A specially optimized version of vdbeSorterCompare() that assumes that
//the first field of each key is an INTEGER value.
I32 vdbeSorterCompareInt(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1, U8 *pKey2,
    I32 nKey2)
{
  U8 *p1 = pKey1;
  U8 *p2 = pKey2;
  I64 s1 = p1[1];  //Left hand serial type
  I64 s2 = p2[1];  //Right hand serial type
  U8 *v1 = &p1[p1[0]];  //Pointer to value 1
  U8 *v2 = &p2[p2[0]];  //Pointer to value 2
  I64 res;  //Return value

  //assert( (s1>0 && s1<7) || s1==8 || s1==9 );
  //assert( (s2>0 && s2<7) || s2==8 || s2==9 );

  if (s1 == s2) {
    // The two values have the same sign. Compare using memcmp().
    I64 n = vdbeSorterCompareInt_aLen[s1];
    I64 i;
    res = 0;
    for (i = 0; i < n; i++) {
      if ((res = v1[i] - v2[i]) != 0) {
        if (((v1[0] ^ v2[0]) & 0x80) != 0) {
          if (v1[0] & 0x80) {
            res = -1;
          } else {
            res = 1;
          }
        }
        break;
      }
    }
  } else if (s1 > 7 && s2 > 7) {
    res = s1 - s2;
  } else {
    if (s2 > 7) {
      res = 1;
    } else if (s1 > 7) {
      res = -1;
    } else {
      res = s1 - s2;
    }
    //assert( res!=0 );

    if (res > 0) {
      if (*v1 & 0x80) {
        res = -1;
      }
    } else if (*v2 & 0x80) {
      res = 1;
    }
  }

  //assert( pTask->pSorter->pKeyInfo->aSortFlags!=0 );
  if (res == 0) {
    if (pTask->pSorter->pKeyInfo->nKeyField > 1) {
      res = vdbeSorterCompareTail(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2);
    }
  } else if (pTask->pSorter->pKeyInfo->aSortFlags[0]) {
    //assert( !(pTask->pSorter->pKeyInfo->aSortFlags[0]&KEYINFO_ORDER_BIGNULL) );
    res = res*-1;
  }

  return res;
}

// Helper function for vdbeSorterCompareReal().
//The first elements of both pKey1 and pKey2 have been decoded into double
//values r1 and r2.  Do the comparison between those keys and return the
//result.  If r1==r2, break the tie with a comparison of subsequent elements
//from each key.
I32 vdbeSorterFinishRealCompare(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1,
    U8 *pKey2, I32 nKey2, F64 r1, F64 r2)
{
  I64 res;
  if (SqFLt(r1,r2)) {
    res = -1;
  } else if (SqFLt(r2,r1)) {
    res = 1;
  } else {
    res = 0;
  }
  //assert( pTask->pSorter->pKeyInfo->aSortFlags!=0 );
  if (res == 0) {
    if (pTask->pSorter->pKeyInfo->nKeyField > 1) {
      res = vdbeSorterCompareTail(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2);
    }
  } else if (pTask->pSorter->pKeyInfo->aSortFlags[0]) {
    //assert( !(pTask->pSorter->pKeyInfo->aSortFlags[0]&KEYINFO_ORDER_BIGNULL) );
    res = res*-1;
  }
  return res;
}

// Helper function for vdbeSorterCompareReal().
//Buffer p[] is a record where the first term is guaranteed to be either
//a floating-point value, or an integer stand-in for a floating point
//value (a MEM_IntReal).  Whatever its format, extract the value and
//return it.
F64 vdbeSorterGetReal(U8 *p)
{
  F64 r;  //the return value

  //assert( p[0]<0x80 );  //1-byte headers: nAllField<13
  //assert( p[1]>0 && p[1]<10 );  //first fields proven numeric

  if (p[1] == 7) {
    U64 x = sqlite3Get8byte(p + p[0]);
    //assert( !IsNaN(x) );
    MemCpy(&r,&x,8);
  } else {
    CMem m;
    m.u.i = 0;
    sqlite3VdbeSerialGet(p + p[0],p[1],&m);
    //assert( m.flags==MEM_Int );
    r = ToF64(m.u.i);
  }
  return r;
}

// Helper function for vdbeSorterCompareReal()
//This routine handles the case of comparing two floating-point values
//where one or both of the floating-point are represented by integers.
//In other words, where one both is an MEM_RealInt.
//This subroutine is factored out from vdbeSorterCompareReal() for
//efficiency.  If inlined into vdbeSorterCompareReal(), this routine
//will use extra stack space and consume CPU cycles setting up and
//breaking down that stack space, even if in the common case where
//this path is not used.
I32 vdbeSorterCompareRealInt(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1,
    U8 *pKey2, I32 nKey2)
{
  U8 *p1 = pKey1;
  U8 *p2 = pKey2;
  if (p1[1] == 6 || p2[1] == 6) {
    // 64-bit integer values cannot be represented exactly by a double so
    //must be handled by the generalized comparison function.
    return vdbeSorterCompare(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2);
  } else {
    F64 r1 = vdbeSorterGetReal(p1);
    F64 r2 = vdbeSorterGetReal(p2);
    return vdbeSorterFinishRealCompare(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2,r1,r2);
  }
}

//Comparison function optimized for the case where the first term
//of both keys are either MEM_Real or MEM_RealInt.
//See also vdbeSorterCompareInt() for MEM_Int values and
//vdbeSorterCompareText() for MEM_Str values.  The general
//case is vdbeSorterCompare() which handles anything, but is slower.
I32 vdbeSorterCompareReal(CSortSubtask *pTask, I32 *pbKey2Cached, U8 *pKey1, I32 nKey1, U8 *pKey2,
    I32 nKey2)
{
  U8 *p1 = pKey1;  //Left key record
  U8 *p2 = pKey2;  //Right key record
  U64 x;  //A real value stored as an integer
  F64 r1;  //First element of pKey1
  F64 r2;  //First element of pKey2

  //assert( p1[0]<0x80 && p2[0]<0x80 );  //1-byte headers: nAllField<13
  //assert( p1[1]>0 && p1[1]<10 );  //first field guaranteed numeric
  //assert( p2[1]>0 && p2[1]<10 );  //first field guaranteed numeric

  if (p1[1] != 7 || p2[1] != 7) {
    // One or both floating point values are stored as INTEGER.  This might
    //be because of the MEM_RealInt encoding.  Try to optimize that case.
    return vdbeSorterCompareRealInt(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2);
  }
  //assert( p1[0]<=nKey1-8 && p2[0]<=nKey2-8 );

  x = sqlite3Get8byte(p1 + *p1);
  //assert( !IsNaN(x) );
  MemCpy(&r1,&x,8);
  x = sqlite3Get8byte(p2 + *p2);
  //assert( !IsNaN(x) );
  MemCpy(&r2,&x,8);
  return vdbeSorterFinishRealCompare(pTask,pbKey2Cached,pKey1,nKey1,pKey2,nKey2,r1,r2);
}

//Initialize the temporary index cursor just opened as a sorter cursor.
//Usually, the sorter module uses the value of (pCsr->pKeyInfo->nKeyField)
//to determine the number of fields that should be compared from the
//records being sorted. However, if the value passed as argument nField
//is non-zero and the sorter is able to guarantee a stable sort, nField
//is used instead. This is used when sorting records for a CREATE INDEX
//statement. In this case, keys are always delivered to the sorter in
//order of the primary key, which happens to be make up the final part
//of the records being sorted. So if the sort is stable, there is never
//any reason to compare PK fields and they can be ignored for a small
//performance boost.
//The sorter can guarantee a stable sort when running in single-threaded
//mode, but not in multi-threaded mode.
//SQLITE_OK is returned if successful, or an SQLite error code otherwise.
I32 sqlite3VdbeSorterInit(Csqlite3 *db, I32 nField, CVdbeCursor *pCsr)
{
  I64 pgsz;  //Page size of main database
  I64 i;  //Used to iterate through aTask[]
  CVdbeSorter *pSorter;  //The new sorter
  CKeyInfo *pKeyInfo;  //Copy of pCsr->pKeyInfo with db==0
  I64 szKeyInfo;  //Size of pCsr->pKeyInfo in bytes
  I64 sz;  //Size of pSorter in bytes
  I64 rc = SQLITE_OK;

  // Initialize the upper limit on the number of worker threads

  // Do not allow the total number of threads (main thread + all workers)
  //to exceed the maximum merge count

  //assert( pCsr->pKeyInfo );
  //assert( !pCsr->isEphemeral );
  //assert( pCsr->eCurType==CURTYPE_SORTER );
  //assert( sizeof(KeyInfo) + UMXV(pCsr->pKeyInfo->nKeyField)*sizeof(CollSeq*)
  //               < 0x7fffffff );
  //assert( pCsr->pKeyInfo->nKeyField<=pCsr->pKeyInfo->nAllField );
  szKeyInfo = SqI32(offset(CKeyInfo.aColl) + pCsr->pKeyInfo->nAllField*sizeof(U8 *));
  sz = offset(CVdbeSorter.aTask) + (0 + 1)*sizeof(CSortSubtask);

  pSorter = sqlite3DbMallocZero(db,sz + szKeyInfo)(CVdbeSorter *);
  pCsr->uc.pSorter = pSorter;
  if (pSorter == 0) {
    rc = SQLITE_NOMEM_BKPT;
  } else {
    CBtree *pBt = db->aDb[0].pBt;
    pSorter->pKeyInfo = pKeyInfo = (pSorter(U8 *) + sz)(CKeyInfo *);
    MemCpy(pKeyInfo,pCsr->pKeyInfo,szKeyInfo);
    pKeyInfo->db = 0;
    if (nField && nWorker == 0) {
      pKeyInfo->nKeyField = nField;
      //assert( nField<=pCsr->pKeyInfo->nAllField );
    }
    // It is OK that pKeyInfo reuses the aSortFlags field from pCsr->pKeyInfo,
    //since the pCsr->pKeyInfo->aSortFlags[] array is invariant and lives
    //longer that pSorter.
    //assert( pKeyInfo->aSortFlags==pCsr->pKeyInfo->aSortFlags );
    pSorter->pgsz = pgsz = sqlite3BtreeGetPageSize(pBt);
    pSorter->nTask = nWorker + 1;
    pSorter->iPrev = (nWorker - 1) & 0xFF;
    pSorter->bUseThreads = pSorter->nTask > 1;
    pSorter->db = db;
    for (i = 0; i < (pSorter->nTask | 0); i++) {
      CSortSubtask *pTask = &pSorter->aTask[i];
      pTask->pSorter = pSorter;
    }

    if (!sqlite3TempInMemory(db)) {
      I64 mxCache;  //Cache size in bytes
      I64 szPma = sqlite3Config.szPma;
      pSorter->mnPmaSize = (szPma*(pgsz & 0xFFFFFFFF)) & 0xFFFFFFFF;

      mxCache = db->aDb[0].pSchema->cache_size;
      if (mxCache < 0) {
        // A negative cache-size value C indicates that the cache is abs(C)
        //KiB in size.
        mxCache = mxCache*-1024;
      } else {
        mxCache = mxCache*pgsz;
      }
      if (mxCache < (1 << 29)) {
        mxCache = mxCache;
      } else {
        mxCache = 1 << 29;
      }
      if (pSorter->mnPmaSize > SqI32(mxCache)) {
        pSorter->mxPmaSize = pSorter->mnPmaSize;
      } else {
        pSorter->mxPmaSize = SqI32(mxCache);
      }

      // Avoid large memory allocations if the application has requested
      //SQLITE_CONFIG_SMALL_MALLOC.
      if (sqlite3Config.bSmallMalloc == 0) {
        //assert( pSorter->iMemory==0 );
        pSorter->nMemory = pgsz;
        pSorter->list.aMemory = sqlite3Malloc(pgsz);
        if (!pSorter->list.aMemory) {
          rc = SQLITE_NOMEM_BKPT;
        }
      }
    }

    if (pKeyInfo->nAllField < 13 && (pKeyInfo->aColl[0] == 0 ||
        pKeyInfo->aColl[0] == db->pDfltColl) &&
            (pKeyInfo->aSortFlags[0] & KEYINFO_ORDER_BIGNULL) == 0) {
      pSorter->typeMask = SORTER_TYPE_INTEGER | SORTER_TYPE_TEXT | SORTER_TYPE_REAL;
    }
  }

  return rc;
}

//Free the list of sorted records starting at pRecord.
U0 vdbeSorterRecordFree(Csqlite3 *db, CSorterRecord *pRecord)
{
  CSorterRecord *p;
  CSorterRecord *pNext;
  for (p = pRecord; p; p = pNext) {
    pNext = p->u.pNext;
    sqlite3DbFree(db,p);
  }
}

//Free all resources owned by the object indicated by argument pTask. All
//fields of *pTask are zeroed before returning.
U0 vdbeSortSubtaskCleanup(Csqlite3 *db, CSortSubtask *pTask)
{
  sqlite3DbFree(db,pTask->pUnpacked);

  {
    //assert( pTask->list.aMemory==0 );
    vdbeSorterRecordFree(0,pTask->list.pList);
  }
  if (pTask->file.pFd) {
    sqlite3OsCloseFree(pTask->file.pFd);
  }
  if (pTask->file2.pFd) {
    sqlite3OsCloseFree(pTask->file2.pFd);
  }
  MemSet(pTask,0,sizeof(CSortSubtask));
}

//Allocate a new MergeEngine object capable of handling up to
//nReader PmaReader inputs.
//nReader is automatically rounded up to the next power of two.
//nReader may not exceed SORTER_MAX_MERGE_COUNT even after rounding up.
CMergeEngine *vdbeMergeEngineNew(I32 nReader)
{
  I64 N = 2;  //Smallest power of two >= nReader
  I64 nByte;  //Total bytes of space to allocate
  CMergeEngine *pNew;  //Pointer to allocated object to return

  //assert( nReader<=SORTER_MAX_MERGE_COUNT );

  while (N < nReader) {
    N += N;
  }
  nByte = sizeof(CMergeEngine) + N*(4 + sizeof(CPmaReader));

  if (sqlite3FaultSim(100)) {
    pNew = 0;
  } else {
    pNew = sqlite3MallocZero(nByte)(CMergeEngine *);
  }
  if (pNew) {
    pNew->nTree = N;
    pNew->pTask = 0;
    pNew->aReadr = (&pNew[1])(CPmaReader *);
    pNew->aTree = (&pNew->aReadr[N])(I32 *);
  }
  return pNew;
}

//Free the MergeEngine object passed as the only argument.
U0 vdbeMergeEngineFree(CMergeEngine *pMerger)
{
  I64 i;
  if (pMerger) {
    for (i = 0; i < pMerger->nTree; i++) {
      vdbePmaReaderClear(&pMerger->aReadr[i]);
    }
  }
  sqlite3_free(pMerger);
}

//Free all resources associated with the IncrMerger object indicated by
//the first argument.
U0 vdbeIncrFree(CIncrMerger *pIncr)
{
  if (pIncr) {
    vdbeMergeEngineFree(pIncr->pMerger);
    sqlite3_free(pIncr);
  }
}

//Reset a sorting cursor back to its original empty state.
U0 sqlite3VdbeSorterReset(Csqlite3 *db, CVdbeSorter *pSorter)
{
  I64 i;
  //assert( pSorter->bUseThreads || pSorter->pReader==0 );

  vdbeMergeEngineFree(pSorter->pMerger);
  pSorter->pMerger = 0;
  for (i = 0; i < (pSorter->nTask | 0); i++) {
    CSortSubtask *pTask = &pSorter->aTask[i];
    vdbeSortSubtaskCleanup(db,pTask);
    pTask->pSorter = pSorter;
  }
  if (pSorter->list.aMemory == 0) {
    vdbeSorterRecordFree(0,pSorter->list.pList);
  }
  pSorter->list.pList = 0;
  pSorter->list.szPMA = 0;
  pSorter->bUsePMA = 0;
  pSorter->iMemory = 0;
  pSorter->mxKeysize = 0;
  sqlite3DbFree(db,pSorter->pUnpacked);
  pSorter->pUnpacked = 0;
}

//Free any cursor components allocated by sqlite3VdbeSorterXXX routines.
U0 sqlite3VdbeSorterClose(Csqlite3 *db, CVdbeCursor *pCsr)
{
  CVdbeSorter *pSorter;
  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  if (pSorter) {
    // Increment db->nSpill by the total number of bytes of data written
    //to temp files by this sort operation.
    I64 ii;
    for (ii = 0; ii < (pSorter->nTask | 0); ii++) {
      db->nSpill += pSorter->aTask[ii].nSpill;
    }
    sqlite3VdbeSorterReset(db,pSorter);
    sqlite3_free(pSorter->list.aMemory);
    sqlite3DbFree(db,pSorter);
    pCsr->uc.pSorter = 0;
  }
}

//Allocate space for a file-handle and open a temporary file. If successful,
//set *ppFd to point to the malloc'd file-handle and return SQLITE_OK.
//Otherwise, set *ppFd to 0 and return an SQLite error code.
I32 vdbeSorterOpenTempFile(Csqlite3 *db, I64 nExtend, Csqlite3_file **ppFd)
{
  I32 rc;
  if (sqlite3FaultSim(202)) {
    return SQLITE_IOERR_ACCESS;
  }
  rc = sqlite3OsOpenMalloc(db->pVfs,0,ppFd,
      SQLITE_OPEN_TEMP_JOURNAL | SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_DELETEONCLOSE,&rc);
  if (rc == SQLITE_OK) {
    I64 max = 0;
    sqlite3OsFileControlHint(*ppFd,SQLITE_FCNTL_MMAP_SIZE,(&max)(U8 *));
    if (nExtend > 0) {
    }
  }
  return rc;
}

//If it has not already been allocated, allocate the UnpackedRecord
//structure at pTask->pUnpacked. Return SQLITE_OK if successful (or
//if no allocation was required), or SQLITE_NOMEM otherwise.
I32 vdbeSortAllocUnpacked(CSortSubtask *pTask)
{
  if (pTask->pUnpacked == 0) {
    pTask->pUnpacked = sqlite3VdbeAllocUnpackedRecord(pTask->pSorter->pKeyInfo);
    if (pTask->pUnpacked == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    pTask->pUnpacked->nField = pTask->pSorter->pKeyInfo->nKeyField;
    pTask->pUnpacked->errCode = 0;
  }
  return SQLITE_OK;
}

//Merge the two sorted lists p1 and p2 into a single list.
CSorterRecord *vdbeSorterMerge(CSortSubtask *pTask, CSorterRecord *p1, CSorterRecord *p2)
{
  CSorterRecord *pFinal = 0;
  CSorterRecord **pp = &pFinal;
  I32 bCached = 0;

  //assert( p1!=0 && p2!=0 );
  for (; TRUE; ) {
    I64 res;
    res = pTask->xCompare(pTask,&bCached,(p1 + 1)(U8 *),p1->nVal,(p2 + 1)(U8 *),p2->nVal);

    if (res <= 0) {
      *pp = p1;
      pp = &p1->u.pNext;
      p1 = p1->u.pNext;
      if (p1 == 0) {
        *pp = p2;
        break;
      }
    } else {
      *pp = p2;
      pp = &p2->u.pNext;
      p2 = p2->u.pNext;
      bCached = 0;
      if (p2 == 0) {
        *pp = p1;
        break;
      }
    }
  }
  return pFinal;
}

//Return the SorterCompare function to compare values collected by the
//sorter object passed as the only argument.
U8 *vdbeSorterGetCompare(CVdbeSorter *p)
{
  if (p->typeMask & SORTER_TYPE_INTEGER) {
    return &vdbeSorterCompareInt;
  } else if (p->typeMask & SORTER_TYPE_TEXT) {
    return &vdbeSorterCompareText;
  } else if (p->typeMask & SORTER_TYPE_REAL) {
    return &vdbeSorterCompareReal;
  }
  return &vdbeSorterCompare;
}

//Sort the linked list of records headed at pTask->pList. Return
//SQLITE_OK if successful, or an SQLite error code (i.e. SQLITE_NOMEM) if
//an error occurs.
I32 vdbeSorterSort(CSortSubtask *pTask, CSorterList *pList)
{
  I64 i;
  CSorterRecord *p;
  I64 rc;
  CSorterRecord *aSlot[64];

  rc = vdbeSortAllocUnpacked(pTask);
  if (rc != SQLITE_OK) {
    return rc;
  }

  p = pList->pList;
  pTask->xCompare = vdbeSorterGetCompare(pTask->pSorter);
  MemSet(aSlot,0,64*sizeof(U8 *));

  while (p) {
    CSorterRecord *pNext;
    if (pList->aMemory) {
      if (p(U8 *) == pList->aMemory) {
        pNext = 0;
      } else {
        //assert( p->u.iNext<sqlite3MallocSize(pList->aMemory) );
        pNext = (&pList->aMemory[p->u.iNext])(CSorterRecord *);
      }
    } else {
      pNext = p->u.pNext;
    }

    p->u.pNext = 0;
    for (i = 0; aSlot[i]; i++) {
      p = vdbeSorterMerge(pTask,p,aSlot[i]);
      // ,--Each aSlot[] holds twice as much as the previous. So we cannot use
      //|  up all 64 aSlots[] with only a 64-bit address space.
      //v
      //assert( i<ArraySize(aSlot) );
      aSlot[i] = 0;
    }
    aSlot[i] = p;
    p = pNext;
  }

  p = 0;
  for (i = 0; i < 64*sizeof(U8 *)/sizeof(U8 *); i++) {
    if (aSlot[i] == 0) {
      continue;
    }
    if (p) {
      p = vdbeSorterMerge(pTask,p,aSlot[i]);
    } else {
      p = aSlot[i];
    }
  }
  pList->pList = p;

  //assert( pTask->pUnpacked->errCode==SQLITE_OK
  //       || pTask->pUnpacked->errCode==SQLITE_NOMEM
  //  );
  return pTask->pUnpacked->errCode;
}

//Initialize a PMA-writer object.
U0 vdbePmaWriterInit(Csqlite3_file *pFd, CPmaWriter *p, I32 nBuf, I64 iStart)
{
  MemSet(p,0,sizeof(CPmaWriter));
  p->aBuffer = sqlite3Malloc(nBuf);
  if (!p->aBuffer) {
    p->eFWErr = SQLITE_NOMEM_BKPT;
  } else {
    p->iBufStart = iStart%nBuf;
    p->iBufEnd = p->iBufStart;
    p->iWriteOff = iStart - p->iBufStart;
    p->nBuffer = nBuf;
    p->pFd = pFd;
  }
}

//Write nData bytes of data to the PMA. Return SQLITE_OK
//if successful, or an SQLite error code if an error occurs.
U0 vdbePmaWriteBlob(CPmaWriter *p, U8 *pData, I32 nData)
{
  I64 nRem = nData;
  while (nRem > 0 && p->eFWErr == 0) {
    I64 nCopy = nRem;
    if (nCopy > p->nBuffer - p->iBufEnd) {
      nCopy = p->nBuffer - p->iBufEnd;
    }

    MemCpy(&p->aBuffer[p->iBufEnd],&pData[nData - nRem],nCopy);
    p->iBufEnd += nCopy;
    if (p->iBufEnd == p->nBuffer) {
      p->eFWErr = sqlite3OsWrite(p->pFd,&p->aBuffer[p->iBufStart],p->iBufEnd - p->iBufStart,
          p->iWriteOff + p->iBufStart);
      p->nPmaSpill += p->iBufEnd - p->iBufStart;
      p->iBufEnd = 0;
      p->iBufStart = p->iBufEnd;
      p->iWriteOff += p->nBuffer;
    }
    //assert( p->iBufEnd<p->nBuffer );

    nRem -= nCopy;
  }
}

//Flush any buffered data to disk and clean up the PMA-writer object.
//The results of using the PMA-writer after this call are undefined.
//Return SQLITE_OK if flushing the buffered data succeeds or is not
//required. Otherwise, return an SQLite error code.
//Before returning, set *piEof to the offset immediately following the
//last byte written to the file. Also, increment (*pnSpill) by the total
//number of bytes written to the file.
I32 vdbePmaWriterFinish(CPmaWriter *p, I64 *piEof, U64 *pnSpill)
{
  I64 rc;
  if (p->eFWErr == 0 && p->aBuffer && p->iBufEnd > p->iBufStart) {
    p->eFWErr = sqlite3OsWrite(p->pFd,&p->aBuffer[p->iBufStart],p->iBufEnd - p->iBufStart,
        p->iWriteOff + p->iBufStart);
    p->nPmaSpill += p->iBufEnd - p->iBufStart;
  }
  *piEof = p->iWriteOff + p->iBufEnd;
  *pnSpill += p->nPmaSpill;
  sqlite3_free(p->aBuffer);
  rc = p->eFWErr;
  MemSet(p,0,sizeof(CPmaWriter));
  return rc;
}

//Write value iVal encoded as a varint to the PMA. Return
//SQLITE_OK if successful, or an SQLite error code if an error occurs.
U0 vdbePmaWriteVarint(CPmaWriter *p, U64 iVal)
{
  I64 nByte;
  U8 aByte[10];
  nByte = sqlite3PutVarint(aByte,iVal);
  vdbePmaWriteBlob(p,aByte,nByte);
}

//Write the current contents of in-memory linked-list pList to a level-0
//PMA in the temp file belonging to sub-task pTask. Return SQLITE_OK if
//successful, or an SQLite error code otherwise.
//The format of a PMA is:
//    * A varint. This varint contains the total number of bytes of content
//      in the PMA (not including the varint itself).
//    * One or more records packed end-to-end in order of ascending keys.
//      Each record consists of a varint followed by a blob of data (the
//      key). The varint is the number of bytes in the blob of data.
I32 vdbeSorterListToPMA(CSortSubtask *pTask, CSorterList *pList)
{
  Csqlite3 *db = pTask->pSorter->db;
  I64 rc = SQLITE_OK;  //Return code
  CPmaWriter writer;  //Object used to write to the file

  MemSet(&writer,0,sizeof(CPmaWriter));
  //assert( pList->szPMA>0 );

  // If the first temporary PMA file has not been opened, open it now.
  if (pTask->file.pFd == 0) {
    rc = vdbeSorterOpenTempFile(db,0,&pTask->file.pFd);
    //assert( rc!=SQLITE_OK || pTask->file.pFd );
    //assert( pTask->file.iEof==0 );
    //assert( pTask->nPMA==0 );
  }

  // Try to get the file to memory map
  if (rc == SQLITE_OK) {
  }

  // Sort the list
  if (rc == SQLITE_OK) {
    rc = vdbeSorterSort(pTask,pList);
  }

  if (rc == SQLITE_OK) {
    CSorterRecord *p;
    CSorterRecord *pNext = 0;

    vdbePmaWriterInit(pTask->file.pFd,&writer,pTask->pSorter->pgsz,pTask->file.iEof);
    pTask->nPMA++;
    vdbePmaWriteVarint(&writer,pList->szPMA);
    for (p = pList->pList; p; p = pNext) {
      pNext = p->u.pNext;
      vdbePmaWriteVarint(&writer,p->nVal);
      vdbePmaWriteBlob(&writer,(p + 1)(U8 *),p->nVal);
      if (pList->aMemory == 0) {
        sqlite3_free(p);
      }
    }
    pList->pList = p;
    rc = vdbePmaWriterFinish(&writer,&pTask->file.iEof,&pTask->nSpill);
  }

  //assert( rc!=SQLITE_OK || pList->pList==0 );
  //assert( rc!=SQLITE_OK || pTask->file.iEof==iSz );
  return rc;
}

//Advance the MergeEngine to its next entry.
//Set *pbEof to true there is no next entry because
//the MergeEngine has reached the end of all its inputs.
//Return SQLITE_OK if successful or an error code if an error occurs.
I32 vdbeMergeEngineStep(CMergeEngine *pMerger, I32 *pbEof)
{
  I64 rc;
  I64 iPrev = pMerger->aTree[1];  //Index of PmaReader to advance
  CSortSubtask *pTask = pMerger->pTask;

  // Advance the current PmaReader
  rc = vdbePmaReaderNext(&pMerger->aReadr[iPrev]);

  // Update contents of aTree[]
  if (rc == SQLITE_OK) {
    I64 i;  //Index of aTree[] to recalculate
    CPmaReader *pReadr1;  //First PmaReader to compare
    CPmaReader *pReadr2;  //Second PmaReader to compare
    I32 bCached = 0;

    // Find the first two PmaReaders to compare. The one that was just
    //advanced (iPrev) and the one next to it in the array.
    pReadr1 = &pMerger->aReadr[iPrev & 0xFFFE];
    pReadr2 = &pMerger->aReadr[iPrev | 0x0001];

    for (i = (pMerger->nTree + iPrev)/2; i > 0; i = i/2) {
      // Compare pReadr1 and pReadr2. Store the result in variable iRes.
      I64 iRes;
      if (pReadr1->pFd == 0) {
        iRes = 1;
      } else if (pReadr2->pFd == 0) {
        iRes = -1;
      } else {
        iRes = pTask->xCompare(pTask,&bCached,pReadr1->aKey,pReadr1->nKey,pReadr2->aKey,
            pReadr2->nKey);
      }

      // If pReadr1 contained the smaller value, set aTree[i] to its index.
      //Then set pReadr2 to the next PmaReader to compare to pReadr1. In this
      //case there is no cache of pReadr2 in pTask->pUnpacked, so set
      //pKey2 to point to the record belonging to pReadr2.

      //Alternatively, if pReadr2 contains the smaller of the two values,
      //set aTree[i] to its index and update pReadr1. If vdbeSorterCompare()
      //was actually called above, then pTask->pUnpacked now contains
      //a value equivalent to pReadr2. So set pKey2 to NULL to prevent
      //vdbeSorterCompare() from decoding pReadr2 again.

      //If the two values were equal, then the value from the oldest
      //PMA should be considered smaller. The VdbeSorter.aReadr[] array
      //is sorted from oldest to newest, so pReadr1 contains older values
      //than pReadr2 iff (pReadr1<pReadr2).
      if (iRes < 0 || (iRes == 0 && pReadr1 < pReadr2)) {
        pMerger->aTree[i] = SqI32(pReadr1 - pMerger->aReadr);
        pReadr2 = &pMerger->aReadr[pMerger->aTree[i ^ 0x0001]];
        bCached = 0;
      } else {
        if (pReadr1->pFd) {
          bCached = 0;
        }
        pMerger->aTree[i] = SqI32(pReadr2 - pMerger->aReadr);
        pReadr1 = &pMerger->aReadr[pMerger->aTree[i ^ 0x0001]];
      }
    }
    *pbEof = pMerger->aReadr[pMerger->aTree[1]].pFd == 0;
  }

  if (rc == SQLITE_OK) {
    return pTask->pUnpacked->errCode;
  }
  return rc;
}

//Flush the current contents of VdbeSorter.list to a new PMA, possibly
//using a background thread.
I32 vdbeSorterFlushPMA(CVdbeSorter *pSorter)
{
  pSorter->bUsePMA = 1;
  return vdbeSorterListToPMA(&pSorter->aTask[0],&pSorter->list);

  // SQLITE_MAX_WORKER_THREADS!=0
}

//Add a record to the sorter.
I32 sqlite3VdbeSorterWrite(CVdbeCursor *pCsr, CMem *pVal)
{
  I64 sq_t1;
  I64 sq_t2;
  CVdbeSorter *pSorter;
  I64 rc = SQLITE_OK;  //Return Code
  CSorterRecord *pNew;  //New list element
  I64 bFlush;  //True to flush contents of memory to PMA
  I64 nReq;  //Bytes of memory required
  I64 nPMA;  //Bytes of PMA space required
  I32 t;  //serial type of first record field

  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  t = pVal->z[1];
  if (t >= 128) {
    sqlite3GetVarint32(&pVal->z[1],(&t)(U32 *));
  }
  if (t > 0 && t < 10) {
    if (t == 7) {
      pSorter->typeMask &= SORTER_TYPE_REAL;
    } else {
      pSorter->typeMask &= SORTER_TYPE_INTEGER | SORTER_TYPE_REAL;
    }
  } else if (t > 10 && (t & 0x01)) {
    pSorter->typeMask &= SORTER_TYPE_TEXT;
  } else {
    pSorter->typeMask = 0;
  }

  //assert( pSorter );

  // Figure out whether or not the current contents of memory should be
  //flushed to a PMA before continuing. If so, do so.

  //If using the single large allocation mode (pSorter->aMemory!=0), then
  //flush the contents of memory to a new PMA if (a) at least one value is
  //already in memory and (b) the new value will not fit in memory.

  //Or, if using separate allocations for each record, flush the contents
  //of memory to a PMA if either of the following are true:

  //  * The total memory allocated for the in-memory list is greater
  //    than (page-size * cache-size), or

  //  * The total memory allocated for the in-memory list is greater
  //    than (page-size * 10) and sqlite3HeapNearlyFull() returns true.
  nReq = pVal->n + sizeof(CSorterRecord);
  nPMA = pVal->n + sqlite3VarintLen(pVal->n);
  if (pSorter->mxPmaSize) {
    if (pSorter->list.aMemory) {
      if (pSorter->iMemory && pSorter->iMemory + nReq > pSorter->mxPmaSize) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      bFlush = sq_t1;
    } else {
      if (pSorter->list.szPMA > pSorter->mxPmaSize || (pSorter->list.szPMA > pSorter->mnPmaSize &&
          sqlite3HeapNearlyFull())) {
        sq_t2 = 1;
      } else {
        sq_t2 = 0;
      }
      bFlush = sq_t2;
    }
    if (bFlush) {
      rc = vdbeSorterFlushPMA(pSorter);
      pSorter->list.szPMA = 0;
      pSorter->iMemory = 0;
      //assert( rc!=SQLITE_OK || pSorter->list.pList==0 );
    }
  }

  pSorter->list.szPMA += nPMA;
  if (nPMA > pSorter->mxKeysize) {
    pSorter->mxKeysize = nPMA;
  }

  if (pSorter->list.aMemory) {
    I64 nMin = SqI32(pSorter->iMemory + nReq);

    if (nMin > pSorter->nMemory) {
      U8 *aNew;
      I64 nNew = 2*pSorter->nMemory;
      I64 iListOff = -1;
      if (pSorter->list.pList) {
        iListOff = SqI32(pSorter->list.pList(U8 *) - pSorter->list.aMemory);
      }
      while (nNew < nMin) {
        nNew = nNew*2;
      }
      if (nNew > pSorter->mxPmaSize) {
        nNew = pSorter->mxPmaSize;
      }
      if (nNew < nMin) {
        nNew = nMin;
      }
      aNew = sqlite3Realloc(pSorter->list.aMemory,nNew);
      if (!aNew) {
        return SQLITE_NOMEM_BKPT;
      }
      if (iListOff >= 0) {
        pSorter->list.pList = (&aNew[iListOff])(CSorterRecord *);
      }
      pSorter->list.aMemory = aNew;
      pSorter->nMemory = nNew;
    }

    pNew = (&pSorter->list.aMemory[pSorter->iMemory])(CSorterRecord *);
    pSorter->iMemory += (nReq + 7) & -8;
    if (pSorter->list.pList) {
      pNew->u.iNext = SqI32(pSorter->list.pList(U8 *) - pSorter->list.aMemory);
    }
  } else {
    pNew = sqlite3Malloc(nReq)(CSorterRecord *);
    if (pNew == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    pNew->u.pNext = pSorter->list.pList;
  }

  MemCpy((pNew + 1)(U8 *),pVal->z,pVal->n);
  pNew->nVal = pVal->n;
  pSorter->list.pList = pNew;

  return rc;
}

//Read keys from pIncr->pMerger and populate pIncr->aFile[1]. The format
//of the data stored in aFile[1] is the same as that used by regular PMAs,
//except that the number-of-bytes varint is omitted from the start.
I32 vdbeIncrPopulate(CIncrMerger *pIncr)
{
  I64 rc = SQLITE_OK;
  I64 rc2;
  I64 iStart = pIncr->iStartOff;
  CSorterFile *pOut = &pIncr->aFile[1];
  CSortSubtask *pTask = pIncr->pTask;
  CMergeEngine *pMerger = pIncr->pMerger;
  CPmaWriter writer;
  //assert( pIncr->bEof==0 );

  vdbePmaWriterInit(pOut->pFd,&writer,pTask->pSorter->pgsz,iStart);
  while (rc == SQLITE_OK) {
    I32 dummy;
    CPmaReader *pReader = &pMerger->aReadr[pMerger->aTree[1]];
    I64 nKey = pReader->nKey;
    I64 iEof = writer.iWriteOff + writer.iBufEnd;

    // Check if the output file is full or if the input has been exhausted.
    //In either case exit the loop.
    if (pReader->pFd == 0) {
      break;
    }
    if (iEof + nKey + sqlite3VarintLen(nKey) > iStart + pIncr->mxSz) {
      break;
    }

    // Write the next key to the output.
    vdbePmaWriteVarint(&writer,nKey);
    vdbePmaWriteBlob(&writer,pReader->aKey,nKey);
    //assert( pIncr->pMerger->pTask==pTask );
    rc = vdbeMergeEngineStep(pIncr->pMerger,&dummy);
  }

  rc2 = vdbePmaWriterFinish(&writer,&pOut->iEof,&pTask->nSpill);
  if (rc == SQLITE_OK) {
    rc = rc2;
  }
  return rc;
}

//This function is called when the PmaReader corresponding to pIncr has
//finished reading the contents of aFile[0]. Its purpose is to "refill"
//aFile[0] such that the PmaReader should start rereading it from the
//beginning.
//For single-threaded objects, this is accomplished by literally reading
//keys from pIncr->pMerger and repopulating aFile[0].
//For multi-threaded objects, all that is required is to wait until the
//background thread is finished (if it is not already) and then swap
//aFile[0] and aFile[1] in place. If the contents of pMerger have not
//been exhausted, this function also launches a new background thread
//to populate the new aFile[1].
//SQLITE_OK is returned on success, or an SQLite error code otherwise.
I32 vdbeIncrSwap(CIncrMerger *pIncr)
{
  I64 rc = SQLITE_OK;

  {
    rc = vdbeIncrPopulate(pIncr);
    MemCpy(&pIncr->aFile[0],&pIncr->aFile[1],sizeof(CSorterFile));
    if (pIncr->aFile[0].iEof == pIncr->iStartOff) {
      pIncr->bEof = 1;
    }
  }

  return rc;
}

//Allocate and return a new IncrMerger object to read data from pMerger.
//If an OOM condition is encountered, return NULL. In this case free the
//pMerger argument before returning.
I32 vdbeIncrMergerNew(CSortSubtask *pTask, CMergeEngine *pMerger, CIncrMerger **ppOut)
{
  U8 *sq_t1;
  I64 rc = SQLITE_OK;
  CIncrMerger *pIncr;
  if (sqlite3FaultSim(100)) {
    sq_t1 = 0;
  } else {
    sq_t1 = sqlite3MallocZero(sizeof(CIncrMerger));
  }
  pIncr = *ppOut = sq_t1(CIncrMerger *);
  if (pIncr) {
    pIncr->pMerger = pMerger;
    pIncr->pTask = pTask;
    if (pTask->pSorter->mxKeysize + 9 > pTask->pSorter->mxPmaSize/2) {
      pIncr->mxSz = pTask->pSorter->mxKeysize + 9;
    } else {
      pIncr->mxSz = pTask->pSorter->mxPmaSize/2;
    }
    pTask->file2.iEof += pIncr->mxSz;
  } else {
    vdbeMergeEngineFree(pMerger);
    rc = SQLITE_NOMEM_BKPT;
  }
  //assert( *ppOut!=0 || rc!=SQLITE_OK );
  return rc;
}

//Recompute pMerger->aTree[iOut] by comparing the next keys on the
//two PmaReaders that feed that entry.  Neither of the PmaReaders
//are advanced.  This routine merely does the comparison.
U0 vdbeMergeEngineCompare(CMergeEngine *pMerger, I32 iOut)
{
  I64 i1;
  I64 i2;
  I64 iRes;
  CPmaReader *p1;
  CPmaReader *p2;

  //assert( iOut<pMerger->nTree && iOut>0 );

  if (iOut >= pMerger->nTree/2) {
    i1 = (iOut - pMerger->nTree/2)*2;
    i2 = i1 + 1;
  } else {
    i1 = pMerger->aTree[iOut*2];
    i2 = pMerger->aTree[iOut*2 + 1];
  }

  p1 = &pMerger->aReadr[i1];
  p2 = &pMerger->aReadr[i2];

  if (p1->pFd == 0) {
    iRes = i2;
  } else if (p2->pFd == 0) {
    iRes = i1;
  } else {
    CSortSubtask *pTask = pMerger->pTask;
    I32 bCached = 0;
    I64 res;
    //assert( pTask->pUnpacked!=0 );  //from vdbeSortSubtaskMain()
    res = pTask->xCompare(pTask,&bCached,p1->aKey,p1->nKey,p2->aKey,p2->nKey);
    if (res <= 0) {
      iRes = i1;
    } else {
      iRes = i2;
    }
  }

  pMerger->aTree[iOut] = iRes;
}

//Initialize the MergeEngine object passed as the second argument. Once this
//function returns, the first key of merged data may be read from the
//MergeEngine object in the usual fashion.
//If argument eMode is INCRINIT_ROOT, then it is assumed that any IncrMerge
//objects attached to the PmaReader objects that the merger reads from have
//already been populated, but that they have not yet populated aFile[0] and
//set the PmaReader objects up to read from it. In this case all that is
//required is to call vdbePmaReaderNext() on each PmaReader to point it at
//its first key.
//Otherwise, if eMode is any value other than INCRINIT_ROOT, then use
//vdbePmaReaderIncrMergeInit() to initialize each PmaReader that feeds data
//to pMerger.
//SQLITE_OK is returned if successful, or an SQLite error code otherwise.
I32 vdbeMergeEngineInit(CSortSubtask *pTask, CMergeEngine *pMerger, I32 eMode)
{
  I64 rc = SQLITE_OK;  //Return code
  I64 i;  //For looping over PmaReader objects
  I64 nTree;  //Number of subtrees to merge

  // Failure to allocate the merge would have been detected prior to
  //invoking this routine
  //assert( pMerger!=0 );

  // eMode is always INCRINIT_NORMAL in single-threaded mode
  //assert( SQLITE_MAX_WORKER_THREADS>0 || eMode==INCRINIT_NORMAL );

  // Verify that the MergeEngine is assigned to a single thread
  //assert( pMerger->pTask==0 );
  pMerger->pTask = pTask;

  nTree = pMerger->nTree;
  for (i = 0; i < nTree; i++) {
    if (SQLITE_MAX_WORKER_THREADS > 0 && eMode == INCRINIT_ROOT) {
      // PmaReaders should be normally initialized in order, as if they are
      //reading from the same temp file this makes for more linear file IO.
      //However, in the INCRINIT_ROOT case, if PmaReader aReadr[nTask-1] is
      //in use it will block the vdbePmaReaderNext() call while it uses
      //the main thread to fill its buffer. So calling PmaReaderNext()
      //on this PmaReader before any of the multi-threaded PmaReaders takes
      //better advantage of multi-processor hardware.
      rc = vdbePmaReaderNext(&pMerger->aReadr[nTree - i - 1]);
    } else {
      rc = vdbePmaReaderIncrInit(&pMerger->aReadr[i],INCRINIT_NORMAL);
    }
    if (rc != SQLITE_OK) {
      return rc;
    }
  }

  for (i = pMerger->nTree - 1; i > 0; i--) {
    vdbeMergeEngineCompare(pMerger,i);
  }
  return pTask->pUnpacked->errCode;
}

//The PmaReader passed as the first argument is guaranteed to be an
//incremental-reader (pReadr->pIncr!=0). This function serves to open
//and/or initialize the temp file related fields of the IncrMerge
//object at (pReadr->pIncr).
//If argument eMode is set to INCRINIT_NORMAL, then all PmaReaders
//in the sub-tree headed by pReadr are also initialized. Data is then
//loaded into the buffers belonging to pReadr and it is set to point to
//the first key in its range.
//If argument eMode is set to INCRINIT_TASK, then pReadr is guaranteed
//to be a multi-threaded PmaReader and this function is being called in a
//background thread. In this case all PmaReaders in the sub-tree are
//initialized as for INCRINIT_NORMAL and the aFile[1] buffer belonging to
//pReadr is populated. However, pReadr itself is not set up to point
//to its first key. A call to vdbePmaReaderNext() is still required to do
//that.
//The reason this function does not call vdbePmaReaderNext() immediately
//in the INCRINIT_TASK case is that vdbePmaReaderNext() assumes that it has
//to block on thread (pTask->thread) before accessing aFile[1]. But, since
//this entire function is being run by thread (pTask->thread), that will
//lead to the current background thread attempting to join itself.
//Finally, if argument eMode is set to INCRINIT_ROOT, it may be assumed
//that pReadr->pIncr is a multi-threaded IncrMerge objects, and that all
//child-trees have already been initialized using IncrInit(INCRINIT_TASK).
//In this case vdbePmaReaderNext() is called on all child PmaReaders and
//the current PmaReader set to point to the first key in its range.
//SQLITE_OK is returned if successful, or an SQLite error code otherwise.
I32 vdbePmaReaderIncrMergeInit(CPmaReader *pReadr, I32 eMode)
{
  I64 rc = SQLITE_OK;
  CIncrMerger *pIncr = pReadr->pIncr;
  CSortSubtask *pTask = pIncr->pTask;
  Csqlite3 *db = pTask->pSorter->db;

  // eMode is always INCRINIT_NORMAL in single-threaded mode
  //assert( SQLITE_MAX_WORKER_THREADS>0 || eMode==INCRINIT_NORMAL );

  rc = vdbeMergeEngineInit(pTask,pIncr->pMerger,eMode);

  // Set up the required files for pIncr. A multi-threaded IncrMerge object
  //requires two temp files to itself, whereas a single-threaded object
  //only requires a region of pTask->file2.
  if (rc == SQLITE_OK) {
    I64 mxSz = pIncr->mxSz;

    //if( !pIncr->bUseThread )
    {
      if (pTask->file2.pFd == 0) {
        //assert( pTask->file2.iEof>0 );
        rc = vdbeSorterOpenTempFile(db,pTask->file2.iEof,&pTask->file2.pFd);
        pTask->file2.iEof = 0;
      }
      if (rc == SQLITE_OK) {
        pIncr->aFile[1].pFd = pTask->file2.pFd;
        pIncr->iStartOff = pTask->file2.iEof;
        pTask->file2.iEof += mxSz;
      }
    }
  }

  if (rc == SQLITE_OK && (SQLITE_MAX_WORKER_THREADS == 0 || eMode != INCRINIT_TASK)) {
    rc = vdbePmaReaderNext(pReadr);
  }

  return rc;
}

//If the PmaReader passed as the first argument is not an incremental-reader
//(if pReadr->pIncr==0), then this function is a no-op. Otherwise, it invokes
//the vdbePmaReaderIncrMergeInit() function with the parameters passed to
//this routine to initialize the incremental merge.
//If the IncrMerger object is multi-threaded (IncrMerger.bUseThread==1),
//then a background thread is launched to call vdbePmaReaderIncrMergeInit().
//Or, if the IncrMerger is single threaded, the same function is called
//using the current thread.
I32 vdbePmaReaderIncrInit(CPmaReader *pReadr, I32 eMode)
{
  CIncrMerger *pIncr = pReadr->pIncr;  //Incremental merger
  I64 rc = SQLITE_OK;  //Return code
  if (pIncr) {
    {
      rc = vdbePmaReaderIncrMergeInit(pReadr,eMode);
    }
  }
  return rc;
}

//Allocate a new MergeEngine object to merge the contents of nPMA level-0
//PMAs from pTask->file. If no error occurs, set *ppOut to point to
//the new object and return SQLITE_OK. Or, if an error does occur, set *ppOut
//to NULL and return an SQLite error code.
//When this function is called, *piOffset is set to the offset of the
//first PMA to read from pTask->file. Assuming no error occurs, it is
//set to the offset immediately following the last byte of the last
//PMA before returning. If an error does occur, then the final value of
//*piOffset is undefined.
I32 vdbeMergeEngineLevel0(CSortSubtask *pTask, I32 nPMA, I64 *piOffset, CMergeEngine **ppOut)
{
  CMergeEngine *pNew;  //Merge engine to return
  I64 iOff = *piOffset;
  I64 i;
  I64 rc = SQLITE_OK;

  *ppOut = pNew = vdbeMergeEngineNew(nPMA);
  if (pNew == 0) {
    rc = SQLITE_NOMEM_BKPT;
  }

  for (i = 0; i < nPMA && rc == SQLITE_OK; i++) {
    I64 nDummy = 0;
    CPmaReader *pReadr = &pNew->aReadr[i];
    rc = vdbePmaReaderInit(pTask,&pTask->file,iOff,pReadr,&nDummy);
    iOff = pReadr->iEof;
  }

  if (rc != SQLITE_OK) {
    vdbeMergeEngineFree(pNew);
    *ppOut = 0;
  }
  *piOffset = iOff;
  return rc;
}

//Return the depth of a tree comprising nPMA PMAs, assuming a fanout of
//SORTER_MAX_MERGE_COUNT. The returned value does not include leaf nodes.
//i.e.
//  nPMA<=16    -> TreeDepth() == 0
//  nPMA<=256   -> TreeDepth() == 1
//  nPMA<=65536 -> TreeDepth() == 2
I32 vdbeSorterTreeDepth(I32 nPMA)
{
  I64 nDepth = 0;
  I64 nDiv = SORTER_MAX_MERGE_COUNT;
  while (nDiv < nPMA) {
    nDiv = nDiv*SORTER_MAX_MERGE_COUNT;
    nDepth++;
  }
  return nDepth;
}

//pRoot is the root of an incremental merge-tree with depth nDepth (according
//to vdbeSorterTreeDepth()). pLeaf is the iSeq'th leaf to be added to the
//tree, counting from zero. This function adds pLeaf to the tree.
//If successful, SQLITE_OK is returned. If an error occurs, an SQLite error
//code is returned and pLeaf is freed.
I32 vdbeSorterAddToTree(CSortSubtask *pTask, I32 nDepth, I32 iSeq, CMergeEngine *pRoot,
    CMergeEngine *pLeaf)
{
  I64 rc = SQLITE_OK;
  I64 nDiv = 1;
  I64 i;
  CMergeEngine *p = pRoot;
  CIncrMerger *pIncr;

  rc = vdbeIncrMergerNew(pTask,pLeaf,&pIncr);

  for (i = 1; i < nDepth; i++) {
    nDiv = nDiv*SORTER_MAX_MERGE_COUNT;
  }

  for (i = 1; i < nDepth && rc == SQLITE_OK; i++) {
    I64 iIter = iSeq/nDiv%SORTER_MAX_MERGE_COUNT;
    CPmaReader *pReadr = &p->aReadr[iIter];

    if (pReadr->pIncr == 0) {
      CMergeEngine *pNew = vdbeMergeEngineNew(SORTER_MAX_MERGE_COUNT);
      if (pNew == 0) {
        rc = SQLITE_NOMEM_BKPT;
      } else {
        rc = vdbeIncrMergerNew(pTask,pNew,&pReadr->pIncr);
      }
    }
    if (rc == SQLITE_OK) {
      p = pReadr->pIncr->pMerger;
      nDiv = nDiv/SORTER_MAX_MERGE_COUNT;
    }
  }

  if (rc == SQLITE_OK) {
    p->aReadr[iSeq%SORTER_MAX_MERGE_COUNT].pIncr = pIncr;
  } else {
    vdbeIncrFree(pIncr);
  }
  return rc;
}

//This function is called as part of a SorterRewind() operation on a sorter
//that has already written two or more level-0 PMAs to one or more temp
//files. It builds a tree of MergeEngine/IncrMerger/PmaReader objects that
//can be used to incrementally merge all PMAs on disk.
//If successful, SQLITE_OK is returned and *ppOut set to point to the
//MergeEngine object at the root of the tree before returning. Or, if an
//error occurs, an SQLite error code is returned and the final value
//of *ppOut is undefined.
I32 vdbeSorterMergeTreeBuild(CVdbeSorter *pSorter, CMergeEngine **ppOut)
{
  CMergeEngine *pMain = 0;
  I64 rc = SQLITE_OK;
  I64 iTask;

  for (iTask = 0; rc == SQLITE_OK && iTask < (pSorter->nTask | 0); iTask++) {
    CSortSubtask *pTask = &pSorter->aTask[iTask];
    //assert( pTask->nPMA>0 || SQLITE_MAX_WORKER_THREADS>0 );
    if (SQLITE_MAX_WORKER_THREADS == 0 || pTask->nPMA) {
      CMergeEngine *pRoot = 0;  //Root node of tree for this task
      I64 nDepth = vdbeSorterTreeDepth(pTask->nPMA);
      I64 iReadOff = 0;

      if (pTask->nPMA <= SORTER_MAX_MERGE_COUNT) {
        rc = vdbeMergeEngineLevel0(pTask,pTask->nPMA,&iReadOff,&pRoot);
      } else {
        I64 i;
        I64 iSeq = 0;
        pRoot = vdbeMergeEngineNew(SORTER_MAX_MERGE_COUNT);
        if (pRoot == 0) {
          rc = SQLITE_NOMEM_BKPT;
        }
        for (i = 0; i < pTask->nPMA && rc == SQLITE_OK; i += SORTER_MAX_MERGE_COUNT) {
          CMergeEngine *pMerger = 0;  //New level-0 PMA merger
          I64 nReader;  //Number of level-0 PMAs to merge

          if (pTask->nPMA - i < 16) {
            nReader = pTask->nPMA - i;
          } else {
            nReader = 16;
          }
          rc = vdbeMergeEngineLevel0(pTask,nReader,&iReadOff,&pMerger);
          if (rc == SQLITE_OK) {
            rc = vdbeSorterAddToTree(pTask,nDepth,iSeq++,pRoot,pMerger);
          }
        }
      }

      if (rc == SQLITE_OK) {
        {
          //assert( pMain==0 );
          pMain = pRoot;
        }
      } else {
        vdbeMergeEngineFree(pRoot);
      }
    }
  }

  if (rc != SQLITE_OK) {
    vdbeMergeEngineFree(pMain);
    pMain = 0;
  }
  *ppOut = pMain;
  return rc;
}

//This function is called as part of an sqlite3VdbeSorterRewind() operation
//on a sorter that has written two or more PMAs to temporary files. It sets
//up either VdbeSorter.pMerger (for single threaded sorters) or pReader
//(for multi-threaded sorters) so that it can be used to iterate through
//all records stored in the sorter.
//SQLITE_OK is returned if successful, or an SQLite error code otherwise.
I32 vdbeSorterSetupMerge(CVdbeSorter *pSorter)
{
  I64 rc;  //Return code
  CSortSubtask *pTask0 = &pSorter->aTask[0];
  CMergeEngine *pMain = 0;

  rc = vdbeSorterMergeTreeBuild(pSorter,&pMain);
  if (rc == SQLITE_OK) {
    {
      rc = vdbeMergeEngineInit(pTask0,pMain,INCRINIT_NORMAL);
      pSorter->pMerger = pMain;
      pMain = 0;
    }
  }

  if (rc != SQLITE_OK) {
    vdbeMergeEngineFree(pMain);
  }
  return rc;
}

//Once the sorter has been populated by calls to sqlite3VdbeSorterWrite,
//this function is called to prepare for iterating through the records
//in sorted order.
I32 sqlite3VdbeSorterRewind(CVdbeCursor *pCsr, I32 *pbEof)
{
  CVdbeSorter *pSorter;
  I64 rc = SQLITE_OK;  //Return code

  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  //assert( pSorter );

  // If no data has been written to disk, then do not do so now. Instead,
  //sort the VdbeSorter.pRecord list. The vdbe layer will read data directly
  //from the in-memory list.
  if (pSorter->bUsePMA == 0) {
    if (pSorter->list.pList) {
      *pbEof = 0;
      rc = vdbeSorterSort(&pSorter->aTask[0],&pSorter->list);
    } else {
      *pbEof = 1;
    }
    return rc;
  }

  // Write the current in-memory list to a PMA. When the VdbeSorterWrite()
  //function flushes the contents of memory to disk, it immediately always
  //creates a new list consisting of a single key immediately afterwards.
  //So the list is never empty at this point.
  //assert( pSorter->list.pList );
  rc = vdbeSorterFlushPMA(pSorter);

  // Join all threads
  rc = rc;

  // Assuming no errors have occurred, set up a merger structure to
  //incrementally read and merge all remaining PMAs.
  //assert( pSorter->pReader==0 );
  if (rc == SQLITE_OK) {
    rc = vdbeSorterSetupMerge(pSorter);
    *pbEof = 0;
  }

  return rc;
}

//Advance to the next element in the sorter.  Return value:
//   SQLITE_OK     success
//   SQLITE_DONE   end of data
//   otherwise     some kind of error.
I32 sqlite3VdbeSorterNext(Csqlite3 *db, CVdbeCursor *pCsr)
{
  CVdbeSorter *pSorter;
  I64 rc;  //Return code

  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  //assert( pSorter->bUsePMA || (pSorter->pReader==0 && pSorter->pMerger==0) );
  if (pSorter->bUsePMA) {
    //assert( pSorter->pReader==0 || pSorter->pMerger==0 );
    //assert( pSorter->bUseThreads==0 || pSorter->pReader );
    //assert( pSorter->bUseThreads==1 || pSorter->pMerger );

    //if( !pSorter->bUseThreads )
    {
      I32 res = 0;
      //assert( pSorter->pMerger!=0 );
      //assert( pSorter->pMerger->pTask==(&pSorter->aTask[0]) );
      rc = vdbeMergeEngineStep(pSorter->pMerger,&res);
      if (rc == SQLITE_OK && res) {
        rc = SQLITE_DONE;
      }
    }
  } else {
    CSorterRecord *pFree = pSorter->list.pList;
    pSorter->list.pList = pFree->u.pNext;
    pFree->u.pNext = 0;
    if (pSorter->list.aMemory == 0) {
      vdbeSorterRecordFree(db,pFree);
    }
    if (pSorter->list.pList) {
      rc = SQLITE_OK;
    } else {
      rc = SQLITE_DONE;
    }
  }
  return rc;
}

//Return a pointer to a buffer owned by the sorter that contains the
//current key.
U8 *vdbeSorterRowkey(CVdbeSorter *pSorter, I32 *pnKey)
{
  U8 *pKey;
  if (pSorter->bUsePMA) {
    CPmaReader *pReader;

    //if( !pSorter->bUseThreads )
    {
      pReader = &pSorter->pMerger->aReadr[pSorter->pMerger->aTree[1]];
    }
    *pnKey = pReader->nKey;
    pKey = pReader->aKey;
  } else {
    *pnKey = pSorter->list.pList->nVal;
    pKey = (pSorter->list.pList + 1)(U8 *);
  }
  return pKey;
}

//Copy the current sorter key into the memory cell pOut.
I32 sqlite3VdbeSorterRowkey(CVdbeCursor *pCsr, CMem *pOut)
{
  CVdbeSorter *pSorter;
  U8 *pKey;
  I32 nKey;  //Sorter key to copy into pOut

  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  pKey = vdbeSorterRowkey(pSorter,&nKey);
  if (sqlite3VdbeMemClearAndResize(pOut,nKey)) {
    return SQLITE_NOMEM_BKPT;
  }
  pOut->n = nKey;
  pOut->flags = (pOut->flags & ~(3519 | 1024)) | 16;
  MemCpy(pOut->z,pKey,nKey);

  return SQLITE_OK;
}

//Compare the key in memory cell pVal with the key that the sorter cursor
//passed as the first argument currently points to. For the purposes of
//the comparison, ignore the rowid field at the end of each record.
//If the sorter cursor key contains any NULL values, consider it to be
//less than pVal. Even if pVal also contains NULL values.
//If an error occurs, return an SQLite error code (i.e. SQLITE_NOMEM).
//Otherwise, set *pRes to a negative, zero or positive value if the
//key in pVal is smaller than, equal to or larger than the current sorter
//key.
//This routine forms the core of the OP_SorterCompare opcode, which in
//turn is used to verify uniqueness when constructing a UNIQUE INDEX.
I32 sqlite3VdbeSorterCompare(CVdbeCursor *pCsr, CMem *pVal, I32 nKeyCol, I32 *pRes)
{
  CVdbeSorter *pSorter;
  CUnpackedRecord *r2;
  CKeyInfo *pKeyInfo;
  I64 i;
  U8 *pKey;
  I32 nKey;  //Sorter key to compare pVal with

  //assert( pCsr->eCurType==CURTYPE_SORTER );
  pSorter = pCsr->uc.pSorter;
  r2 = pSorter->pUnpacked;
  pKeyInfo = pCsr->pKeyInfo;
  if (r2 == 0) {
    r2 = pSorter->pUnpacked = sqlite3VdbeAllocUnpackedRecord(pKeyInfo);
    if (r2 == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    r2->nField = nKeyCol;
  }
  //assert( r2->nField==nKeyCol );

  pKey = vdbeSorterRowkey(pSorter,&nKey);
  sqlite3VdbeRecordUnpack(nKey,pKey,r2);
  for (i = 0; i < nKeyCol; i++) {
    if (r2->aMem[i].flags & MEM_Null) {
      *pRes = -1;
      return SQLITE_OK;
    }
  }

  *pRes = sqlite3VdbeRecordCompare(pVal->n,pVal->z,r2);
  return SQLITE_OK;
}
;;

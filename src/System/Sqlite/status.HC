//status.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3StatType sqlite3Stat;
U8 statMutex[10]=
{
 0,1,1,0,0,0,0,1,0,0};

//Return the current value of a status parameter.  The caller must
//be holding the appropriate mutex.
I64 sqlite3StatusValue(I32 op)
{
  ;
  //assert( op>=0 && op<ArraySize(wsdStat.nowValue) );
  //assert( op>=0 && op<ArraySize(statMutex) );
  //assert( sqlite3_mutex_held(statMutex[op] ? sqlite3Pcache1Mutex()
  //                                           : sqlite3MallocMutex()) );
  return sqlite3Stat.nowValue[op];
}

//Add N to the value of a status record.  The caller must hold the
//appropriate mutex.  (Locking is checked by assert()).
//The StatusUp() routine can accept positive or negative values for N.
//The value of N is added to the current status value and the high-water
//mark is adjusted if necessary.
//The StatusDown() routine lowers the current value by N.  The highwater
//mark is unchanged.  N must be non-negative for StatusDown().
U0 sqlite3StatusUp(I32 op, I32 N)
{
  ;
  //assert( op>=0 && op<ArraySize(wsdStat.nowValue) );
  //assert( op>=0 && op<ArraySize(statMutex) );
  //assert( sqlite3_mutex_held(statMutex[op] ? sqlite3Pcache1Mutex()
  //                                           : sqlite3MallocMutex()) );
  sqlite3Stat.nowValue[op] += N;
  if (sqlite3Stat.nowValue[op] > sqlite3Stat.mxValue[op]) {
    sqlite3Stat.mxValue[op] = sqlite3Stat.nowValue[op];
  }
}

U0 sqlite3StatusDown(I32 op, I32 N)
{
  ;
  //assert( N>=0 );
  //assert( op>=0 && op<ArraySize(statMutex) );
  //assert( sqlite3_mutex_held(statMutex[op] ? sqlite3Pcache1Mutex()
  //                                           : sqlite3MallocMutex()) );
  //assert( op>=0 && op<ArraySize(wsdStat.nowValue) );
  sqlite3Stat.nowValue[op] -= N;
}

//Adjust the highwater mark if necessary.
//The caller must hold the appropriate mutex.
U0 sqlite3StatusHighwater(I32 op, I32 X)
{
  I64 newValue;
  ;
  //assert( X>=0 );
  newValue = X;
  //assert( op>=0 && op<ArraySize(wsdStat.nowValue) );
  //assert( op>=0 && op<ArraySize(statMutex) );
  //assert( sqlite3_mutex_held(statMutex[op] ? sqlite3Pcache1Mutex()
  //                                           : sqlite3MallocMutex()) );
  //assert( op==SQLITE_STATUS_MALLOC_SIZE
  //          || op==SQLITE_STATUS_PAGECACHE_SIZE
  //          || op==SQLITE_STATUS_PARSER_STACK );
  if (newValue > sqlite3Stat.mxValue[op]) {
    sqlite3Stat.mxValue[op] = newValue;
  }
}

//Query status information.
I32 sqlite3_status64(I32 op, I64 *pCurrent, I64 *pHighwater, I32 resetFlag)
{
  Csqlite3_mutex *pMutex;
  ;
  if (op < 0 || op >= 10*8/8) {
    return sqlite3MisuseError(SQLITE_MISUSE_BKPT);
  }

  if (statMutex[op]) {
    pMutex = sqlite3Pcache1Mutex();
  } else {
    pMutex = sqlite3MallocMutex();
  }
  *pCurrent = sqlite3Stat.nowValue[op];
  *pHighwater = sqlite3Stat.mxValue[op];
  if (resetFlag) {
    sqlite3Stat.mxValue[op] = sqlite3Stat.nowValue[op];
  }  //Prevent warning when SQLITE_THREADSAFE=0
  return SQLITE_OK;
}

I32 sqlite3_status(I32 op, I32 *pCurrent, I32 *pHighwater, I32 resetFlag)
{
  I64 iCur = 0;
  I64 iHwtr = 0;
  I64 rc;

  rc = sqlite3_status64(op,&iCur,&iHwtr,resetFlag);
  if (rc == 0) {
    *pCurrent = SqI32(iCur);
    *pHighwater = SqI32(iHwtr);
  }
  return rc;
}

//Return the number of LookasideSlot elements on the linked list
U32 countLookasideSlots(CLookasideSlot *p)
{
  U32 noreg cnt = 0;
  while (p) {
    p = p->pNext;
    cnt++;
  }
  return cnt;
}

//Count the number of slots of lookaside memory that are outstanding
I32 sqlite3LookasideUsed(Csqlite3 *db, I32 *pHighwater)
{
  U32 noreg nInit = countLookasideSlots(db->lookaside.pInit);
  U32 noreg nFree = countLookasideSlots(db->lookaside.pFree);
  nInit += countLookasideSlots(db->lookaside.pSmallInit);
  nFree += countLookasideSlots(db->lookaside.pSmallFree);
  // SQLITE_OMIT_TWOSIZE_LOOKASIDE
  //assert( db->lookaside.nSlot >= nInit+nFree );
  if (pHighwater) {
    *pHighwater = SqI32((db->lookaside.nSlot - nInit) & 0xFFFFFFFF);
  }
  return SqI32((db->lookaside.nSlot - ((nInit + nFree) & 0xFFFFFFFF)) & 0xFFFFFFFF);
}

//Query status information for a single database connection
I32 sqlite3_db_status64(Csqlite3 *db, I32 op, I64 *pCurrent, I64 *pHighwtr, I32 resetFlag)
{
  I64 sq_t1;
  I64 rc = SQLITE_OK;  //Return code

  switch (op) {
    case SQLITE_DBSTATUS_LOOKASIDE_USED:
    {
      I32 H = 0;
      *pCurrent = sqlite3LookasideUsed(db,&H);
      *pHighwtr = H;
      if (resetFlag) {
        CLookasideSlot *p = db->lookaside.pFree;
        if (p) {
          while (p->pNext) {
            p = p->pNext;
          }
          p->pNext = db->lookaside.pInit;
          db->lookaside.pInit = db->lookaside.pFree;
          db->lookaside.pFree = 0;
        }
        p = db->lookaside.pSmallFree;
        if (p) {
          while (p->pNext) {
            p = p->pNext;
          }
          p->pNext = db->lookaside.pSmallInit;
          db->lookaside.pSmallInit = db->lookaside.pSmallFree;
          db->lookaside.pSmallFree = 0;
        }
      }
      break;
    }

    case SQLITE_DBSTATUS_LOOKASIDE_HIT:
    case SQLITE_DBSTATUS_LOOKASIDE_MISS_SIZE:
    case SQLITE_DBSTATUS_LOOKASIDE_MISS_FULL:
    {
      //assert( (op-SQLITE_DBSTATUS_LOOKASIDE_HIT)>=0 );
      //assert( (op-SQLITE_DBSTATUS_LOOKASIDE_HIT)<3 );
      *pCurrent = 0;
      *pHighwtr = db->lookaside.anStat[op - SQLITE_DBSTATUS_LOOKASIDE_HIT];
      if (resetFlag) {
        db->lookaside.anStat[op - SQLITE_DBSTATUS_LOOKASIDE_HIT] = 0;
      }
      break;
    }

    //Return an approximation for the amount of memory currently used
    //by all pagers associated with the given database connection.  The
    //highwater mark is meaningless and is returned as zero.
    case SQLITE_DBSTATUS_CACHE_USED_SHARED:
    case SQLITE_DBSTATUS_CACHE_USED:
    {
      I64 totalUsed = 0;
      I64 i;
      for (i = 0; i < db->nDb; i++) {
        CBtree *pBt = db->aDb[i].pBt;
        if (pBt) {
          CPager *pPager = sqlite3BtreePager(pBt);
          I64 nByte = sqlite3PagerMemUsed(pPager);
          if (op == SQLITE_DBSTATUS_CACHE_USED_SHARED) {
            nByte = nByte/1;
          }
          totalUsed += nByte;
        }
      }
      *pCurrent = totalUsed;
      *pHighwtr = 0;
      break;
    }

    //*pCurrent gets an accurate estimate of the amount of memory used
    //to store the schema for all databases (main, temp, and any ATTACHed
    //databases.  *pHighwtr is set to zero.
    case SQLITE_DBSTATUS_SCHEMA_USED:
    {
      // Used to iterate through schemas
      I32 nByte2 = 0;  //Used to accumulate return value

      db->pnBytesFreed = &nByte2;
      //assert( db->lookaside.pEnd==db->lookaside.pTrueEnd );
      db->lookaside.pEnd = db->lookaside.pStart;
      for (i = 0; i < db->nDb; i++) {
        CSchema *pSchema = db->aDb[i].pSchema;
        if (pSchema != 0) {
          CHashElem *p2;

          nByte2 += ((sqlite3Config.m.xRoundup(sizeof(CHashElem)) & 0xFFFFFFFF)*((((((pSchema->tblHash.count + pSchema->trigHash.count) & 0xFFFFFFFF) + pSchema->idxHash.count) & 0xFFFFFFFF) + pSchema->fkeyHash.count) & 0xFFFFFFFF)) & 0xFFFFFFFF;
          nByte2 += sqlite3_msize(pSchema->tblHash.ht);
          nByte2 += sqlite3_msize(pSchema->trigHash.ht);
          nByte2 += sqlite3_msize(pSchema->idxHash.ht);
          nByte2 += sqlite3_msize(pSchema->fkeyHash.ht);

          for (p2 = pSchema->trigHash.first; p2; p2 = p2->next) {
            sqlite3DeleteTrigger(db,p2->data(CTrigger *));
          }
          for (p2 = pSchema->tblHash.first; p2; p2 = p2->next) {
            sqlite3DeleteTable(db,p2->data(CTable *));
          }
        }
      }
      db->pnBytesFreed = 0;
      db->lookaside.pEnd = db->lookaside.pTrueEnd;

      *pHighwtr = 0;
      *pCurrent = nByte2;
      break;
    }

    //*pCurrent gets an accurate estimate of the amount of memory used
    //to store all prepared statements.
    //*pHighwtr is set to zero.
    case SQLITE_DBSTATUS_STMT_USED:
    {
      CVdbe *pVdbe;  //Used to iterate through VMs
      nByte2 = 0;  //Used to accumulate return value

      db->pnBytesFreed = &nByte2;
      //assert( db->lookaside.pEnd==db->lookaside.pTrueEnd );
      db->lookaside.pEnd = db->lookaside.pStart;
      for (pVdbe = db->pVdbe; pVdbe; pVdbe = pVdbe->pVNext) {
        sqlite3VdbeDelete(pVdbe);
      }
      db->lookaside.pEnd = db->lookaside.pTrueEnd;
      db->pnBytesFreed = 0;

      *pHighwtr = 0;  //IMP: R-64479-57858
      *pCurrent = nByte2;

      break;
    }

    //Set *pCurrent to the total cache hits or misses encountered by all
    //pagers the database handle is connected to. *pHighwtr is always set
    //to zero.
    case SQLITE_DBSTATUS_CACHE_SPILL:
    op = SQLITE_DBSTATUS_CACHE_WRITE + 1;
    // no break
    case SQLITE_DBSTATUS_CACHE_HIT:
    case SQLITE_DBSTATUS_CACHE_MISS:
    case SQLITE_DBSTATUS_CACHE_WRITE:
    {
      U64 nRet = 0;
      //assert( SQLITE_DBSTATUS_CACHE_MISS==SQLITE_DBSTATUS_CACHE_HIT+1 );
      //assert( SQLITE_DBSTATUS_CACHE_WRITE==SQLITE_DBSTATUS_CACHE_HIT+2 );

      for (i = 0; i < db->nDb; i++) {
        if (db->aDb[i].pBt) {
          pPager = sqlite3BtreePager(db->aDb[i].pBt);
          sqlite3PagerCacheStat(pPager,op,resetFlag,&nRet);
        }
      }
      *pHighwtr = 0;  //IMP: R-42420-56072
      // IMP: R-54100-20147
      // IMP: R-29431-39229
      *pCurrent = nRet;
      break;
    }

    // Set *pCurrent to the number of bytes that the db database connection
    //has spilled to the filesystem in temporary files that could have been
    //stored in memory, had sufficient memory been available.
    //The *pHighwater is always set to zero.
    case SQLITE_DBSTATUS_TEMPBUF_SPILL:
    {
      nRet = 0;
      if (db->aDb[1].pBt) {
        pPager = sqlite3BtreePager(db->aDb[1].pBt);
        sqlite3PagerCacheStat(pPager,SQLITE_DBSTATUS_CACHE_WRITE,resetFlag,&nRet);
        nRet *= sqlite3BtreeGetPageSize(db->aDb[1].pBt);
      }
      nRet += db->nSpill;
      if (resetFlag) {
        db->nSpill = 0;
      }
      *pHighwtr = 0;
      *pCurrent = nRet;
      break;
    }

    // Set *pCurrent to non-zero if there are unresolved deferred foreign
    //key constraints.  Set *pCurrent to zero if all foreign key constraints
    //have been satisfied.  The *pHighwtr is always set to zero.
    case SQLITE_DBSTATUS_DEFERRED_FKS:
    {
      *pHighwtr = 0;  //IMP: R-11967-56545
      if (db->nDeferredImmCons > 0 || db->nDeferredCons > 0) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      *pCurrent = sq_t1;
      break;
    }

    default:
    {
      rc = SQLITE_ERROR;
    }
  }
  return rc;
}

//32-bit variant of sqlite3_db_status64()
I32 sqlite3_db_status(Csqlite3 *db, I32 op, I32 *pCurrent, I32 *pHighwtr, I32 resetFlag)
{
  I64 C = 0;
  I64 H = 0;
  I64 rc;

  rc = sqlite3_db_status64(db,op,&C,&H,resetFlag);
  if (rc == 0) {
    *pCurrent = C & 0x7fffffff;
    *pHighwtr = H & 0x7fffffff;
  }
  return rc;
}
;;

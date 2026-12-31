//analyze.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CopenStatTable_aTable openStatTable_aTable[3];
CFuncDef statGetFuncdef;
CFuncDef statInitFuncdef;
CFuncDef statPushFuncdef;

//This routine generates code that opens the sqlite_statN tables.
//The sqlite_stat1 table is always relevant.  sqlite_stat2 is now
//obsolete.  sqlite_stat3 and sqlite_stat4 are only opened when
//appropriate compile-time options are provided.
//If the sqlite_statN tables do not previously exist, it is created.
//Argument zWhere may be a pointer to a buffer containing a table name,
//or it may be a NULL pointer. If it is not NULL, then all entries in
//the sqlite_statN tables associated with the named table are deleted.
//If zWhere==0, then code is generated to delete all stat table entries.
U0 openStatTable(CParse *pParse, I32 iDb, I32 iStatCur, U8 *zWhere, U8 *zWhereType)
{
  I64 i;
  Csqlite3 *db = pParse->db;
  CDb *pDb;
  CVdbe *v = sqlite3GetVdbe(pParse);
  U32 aRoot[3];
  U8 aCreateTbl[3];

  I64 nToOpen = 1;

  if (v == 0) {
    return;
  }
  //assert( sqlite3BtreeHoldsAllMutexes(db) );
  //assert( sqlite3VdbeDb(v)==db );
  pDb = &db->aDb[iDb];

  // Create new statistic tables if they do not exist, or clear them
  //if they do already exist.
  for (i = 0; i < 3*sizeof(CopenStatTable_aTable)/sizeof(CopenStatTable_aTable); i++) {
    U8 *zTab = openStatTable_aTable[i].zName;
    CTable *pStat;
    aCreateTbl[i] = 0;
    if ((pStat = sqlite3FindTable(db,zTab,pDb->zDbSName)) == 0) {
      if (i < nToOpen) {
        // The sqlite_statN table does not exist. Create it. Note that a
        //side-effect of the CREATE TABLE statement is to leave the rootpage
        //of the new table in register pParse->regRoot. This is important
        //because the OpenWrite opcode below will be needing it.
        sqlite3NestedParse(pParse,"CREATE TABLE %Q.%s(%s)",pDb->zDbSName,zTab,
            openStatTable_aTable[i].zCols);
        //assert( pParse->isCreate || pParse->nErr );
        aRoot[i] = pParse->u1.cr.regRoot & 0xFFFFFFFF;
        aCreateTbl[i] = OPFLAG_P2ISREG;
      }
    } else {
      // The table already exists. If zWhere is not NULL, delete all entries
      //associated with the table zWhere. If zWhere is NULL, delete the
      //entire contents of the table.
      aRoot[i] = pStat->tnum;
      if (zWhere) {
        sqlite3NestedParse(pParse,"DELETE FROM %Q.%s WHERE %s=%Q",pDb->zDbSName,zTab,zWhereType,
            zWhere);

      } else {
        // The sqlite_stat[134] table already exists.  Delete all rows.
        sqlite3VdbeAddOp2(v,OP_Clear,SqI32(aRoot[i]),iDb);
      }
    }
  }

  // Open the sqlite_stat[134] tables for writing.
  for (i = 0; i < nToOpen; i++) {
    //assert( i<ArraySize(aTable) );
    sqlite3VdbeAddOp4Int(v,OP_OpenWrite,iStatCur + i,SqI32(aRoot[i]),iDb,3);
    sqlite3VdbeChangeP5(v,aCreateTbl[i]);
  }
}

//Reclaim all memory of a StatAccum structure.
U0 statAccumDestructor(U8 *pOld)
{
  CStatAccum *p = pOld(CStatAccum *);

  sqlite3DbFree(p->db,p);
}

//Implementation of the stat_init(N,K,C,L) SQL function. The four parameters
//are:
//    N:    The number of columns in the index including the rowid/pk (note 1)
//    K:    The number of columns in the index excluding the rowid/pk.
//    C:    Estimated number of rows in the index
//    L:    A limit on the number of rows to scan, or 0 for no-limit
//Note 1:  In the special case of the covering index that implements a
//WITHOUT ROWID table, N is the number of PRIMARY KEY columns, not the
//total number of columns in the table.
//For indexes on ordinary rowid tables, N==K+1.  But for indexes on
//WITHOUT ROWID tables, N=K+P where P is the number of columns in the
//PRIMARY KEY of the table.  The covering index that implements the
//original WITHOUT ROWID table as N==K as a special case.
//This routine allocates the StatAccum object in heap memory. The return
//value is a pointer to the StatAccum object.  The datatype of the
//return value is BLOB, but it is really just a pointer to the StatAccum
//object.
U0 statInit(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CStatAccum *p;
  I64 nCol;  //Number of columns in index being sampled
  I64 nKeyCol;  //Number of key columns
  I64 nColUp;  //nCol rounded up for alignment
  I64 n;  //Bytes of space to allocate
  Csqlite3 *db = sqlite3_context_db_handle(context);  //Database connection

  // Decode the three function arguments
  nCol = sqlite3_value_int(argv_[0]);
  //assert( nCol>0 );
  if (8 < 8) {
    nColUp = (nCol + 1) & -2;
  } else {
    nColUp = nCol;
  }
  nKeyCol = sqlite3_value_int(argv_[1]);
  //assert( nKeyCol<=nCol );
  //assert( nKeyCol>0 );

  // Allocate the space required for the StatAccum object
  n = sizeof(CStatAccum) + 8*nColUp;  //StatAccum.anDLt

  p = sqlite3DbMallocZero(db,n);
  if (p == 0) {
    sqlite3_result_error_nomem(context);
    return;
  }

  p->db = db;
  p->nEst = sqlite3_value_int64(argv_[2]);
  p->nRow = 0;
  p->nLimit = sqlite3_value_int(argv_[3]);
  p->nCol = nCol;
  p->nKeyCol = nKeyCol;
  p->nSkipAhead = 0;
  p->current.anDLt = (&p[1])(U64 *);

  // Return a pointer to the allocated object to the caller.  Note that
  //only the pointer (the 2nd parameter) matters.  The size of the object
  //(given by the 3rd parameter) is never used and can be any positive
  //value.
  sqlite3_result_blob(context,p,sizeof(CStatAccum),&statAccumDestructor);
  no_warn argc_;
}

//Implementation of the stat_push SQL function:  stat_push(P,C,R)
//Arguments:
//   P     Pointer to the StatAccum object created by stat_init()
//   C     Index of left-most column to differ from previous row
//   R     Rowid for the current row.  Might be a key record for
//         WITHOUT ROWID tables.
//The purpose of this routine is to collect statistical data and/or
//samples from the index being analyzed into the StatAccum object.
//The stat_get() SQL function will be used afterwards to
//retrieve the information gathered.
//This SQL function usually returns NULL, but might return an integer
//if it wants the byte-code to do special processing.
//The R parameter is only used for STAT4
U0 statPush(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 i;

  // The three function arguments
  CStatAccum *p = sqlite3_value_blob(argv_[0])(CStatAccum *);
  I64 iChng = sqlite3_value_int(argv_[1]);

  //assert( p->nCol>0 );
  //assert( iChng<p->nCol );

  if (p->nRow == 0) {
    // This is the first call to this function. Do initialization.

  } else {
    // Second and subsequent calls get processed here

    // Update anDLt[], anLt[] and anEq[] to reflect the values that apply
    //to the current row of the index.

    for (i = iChng; i < p->nCol; i++) {
      p->current.anDLt[i]++;

    }
  }

  p->nRow++;

  if (p->nLimit && p->nRow > p->nLimit*(p->nSkipAhead + 1)) {
    p->nSkipAhead++;
    sqlite3_result_int(context,p->current.anDLt[0] > 0);
  }
  no_warn argc_;
}

//Implementation of the stat_get(P,J) SQL function.  This routine is
//used to query statistical information that has been gathered into
//the StatAccum object by prior calls to stat_push().  The P parameter
//has type BLOB but it is really just a pointer to the StatAccum object.
//The content to returned is determined by the parameter J
//which is one of the STAT_GET_xxxx values defined above.
//The stat_get(P,J) function is not available to generic SQL.  It is
//inserted as part of a manually constructed bytecode program.  (See
//the callStatGet() routine below.)  It is guaranteed that the P
//parameter will always be a pointer to a StatAccum object, never a
//NULL.
//If STAT4 is not enabled, then J is always
//STAT_GET_STAT1 and is hence omitted and this routine becomes
//a one-parameter function, stat_get(P), that always returns the
//stat1 table entry information.
U0 statGet(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U64 sq_t1;
  CStatAccum *p = sqlite3_value_blob(argv_[0])(CStatAccum *);

  //assert( argc==1 );
  {
    // Return the value to store in the "stat" column of the sqlite_stat1
    //table for this index.

    //The value is a string composed of a list of integers describing
    //the index. The first integer in the list is the total number of
    //entries in the index. There is one additional integer in the list
    //for each indexed column. This additional integer is an estimate of
    //the number of rows matched by a equality query on the index using
    //a key with the corresponding number of fields. In other words,
    //if the index is on columns (a,b) and the sqlite_stat1 value is
    //"100 10 2", then SQLite estimates that:

    //  * the index contains 100 rows,
    //  * "WHERE a=?" matches 10 rows, and
    //  * "WHERE a=? AND b=?" matches 2 rows.

    //If D is the count of distinct values and K is the total number of
    //rows, then each estimate is usually computed as:

    //       I = (K+D-1)/D

    //In other words, I is K/D rounded up to the next whole integer.
    //However, if I is between 1.0 and 1.1 (in other words if I is
    //close to 1.0 but just a little larger) then do not round up but
    //instead keep the I value at 1.0.
    Csqlite3_str sStat;  //Text of the constructed "stat" line
    I64 i;  //Loop counter

    sqlite3StrAccumInit(&sStat,0,0,0,(p->nKeyCol + 1)*100);
    if (p->nSkipAhead) {
      sq_t1 = p->nEst;
    } else {
      sq_t1 = p->nRow;
    }
    sqlite3_str_appendf(&sStat,"%llu",sq_t1);
    for (i = 0; i < p->nKeyCol; i++) {
      U64 nDistinct = p->current.anDLt[i] + 1;
      U64 iVal = (p->nRow + nDistinct - 1)/nDistinct;
      if (iVal == 2 && p->nRow*10 <= nDistinct*11) {
        iVal = 1;
      }
      sqlite3_str_appendf(&sStat," %llu",iVal);

    }
    sqlite3_result_str(context,&sStat,SQLITE_XFER);
  }

  // SQLITE_ENABLE_STAT4
  no_warn argc_;
}

U0 callStatGet(CParse *pParse, I32 regStat, I32 iParam, I32 regOut)
{
  //assert( regOut!=regStat && regOut!=regStat+1 );
  sqlite3VdbeAddFunctionCall(pParse,0,regStat,regOut,1 + IsStat4,&statGetFuncdef,0);
  no_warn iParam;
}

//Generate code to do an analysis of all indices associated with
//a single table.
U0 analyzeOneTable(CParse *pParse, CTable *pTab, CIndex *pOnlyIdx, I32 iStatCur, I32 iMem, I32 iTab)
{
  Csqlite3 *db = pParse->db;  //Database handle
  CIndex *pIdx;  //An index to being analyzed
  I64 iIdxCur;  //Cursor open on index being analyzed
  I64 iTabCur;  //Table cursor
  CVdbe *v;  //The virtual machine being built up
  I64 i;  //Loop counter
  I64 jZeroRows = -1;  //Jump from here if number of rows is zero
  I64 iDb;  //Index of database containing pTab
  I64 needTableCnt = 1;  //True to count the table
  I64 regNewRowid = iMem++;  //Rowid for the inserted record
  I64 regStat = iMem++;  //Register to hold StatAccum object
  I64 regChng = iMem++;  //Index of changed index field
  I64 regRowid = iMem++;  //Rowid argument passed to stat_push()
  I64 regTemp = iMem++;  //Temporary use register
  I64 regTemp2 = iMem++;  //Second temporary use register
  I64 regTabname = iMem++;  //Register containing table name
  I64 regIdxname = iMem++;  //Register containing index name
  I64 regStat1 = iMem++;  //Value for the stat column of sqlite_stat1
  I64 regPrev = iMem;  //MUST BE LAST (see below)

  sqlite3TouchRegister(pParse,iMem);
  //assert( sqlite3NoTempsInRange(pParse, regNewRowid, iMem) );
  v = sqlite3GetVdbe(pParse);
  if (v == 0 || pTab == 0) {
    return;
  }
  if (!(pTab->eTabType == 0)) {
    // Do not gather statistics on views or virtual tables
    return;
  }
  if (sqlite3_strlike("sqlite\\_%",pTab->zName,'\\') == 0) {
    // Do not gather statistics on system tables
    return;
  }
  //assert( sqlite3BtreeHoldsAllMutexes(db) );
  iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
  //assert( iDb>=0 );
  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );

  // Establish a read-lock on the table at the shared-cache level.
  //Open a read-only cursor on the table. Also allocate a cursor number
  //to use for scanning indexes (iIdxCur). No index cursor is opened at
  //this time though.
  iTabCur = iTab++;
  iIdxCur = iTab++;
  if (pParse->nTab > iTab) {
    pParse->nTab = pParse->nTab;
  } else {
    pParse->nTab = iTab;
  }
  sqlite3OpenTable(pParse,iTabCur,iDb,pTab,OP_OpenRead);
  sqlite3VdbeLoadString(v,regTabname,pTab->zName);

  for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
    I64 nCol;  //Number of columns in pIdx. "N"
    I64 addrGotoEnd;  //Address of "OP_Rewind iIdxCur"
    I64 addrNextRow;  //Address of "next_row:"
    U8 *zIdxName;  //Name of the index
    I64 nColTest;  //Number of columns to test for changes

    if (pOnlyIdx && pOnlyIdx != pIdx) {
      continue;
    }
    if (pIdx->pPartIdxWhere == 0) {
      needTableCnt = 0;
    }
    if (!((pTab->tabFlags & 128) == 0) && pIdx->idxType == 2) {
      nCol = pIdx->nKeyCol;
      zIdxName = pTab->zName;
      nColTest = nCol - 1;
    } else {
      nCol = pIdx->nColumn;
      zIdxName = pIdx->zName;
      if (pIdx->uniqNotNull) {
        nColTest = pIdx->nKeyCol - 1;
      } else {
        nColTest = nCol - 1;
      }
    }

    // Populate the register containing the index name.
    sqlite3VdbeLoadString(v,regIdxname,zIdxName);

    //Pseudo-code for loop that calls stat_push():

    //  regChng = 0
    //  Rewind csr
    //  if eof(csr){
    //     stat_init() with count = 0;
    //     goto end_of_scan;
    //  }
    //  count()
    //  stat_init()
    //  goto chng_addr_0;

    // next_row:
    //  regChng = 0
    //  if( idx(0) != regPrev(0) ) goto chng_addr_0
    //  regChng = 1
    //  if( idx(1) != regPrev(1) ) goto chng_addr_1
    //  ...
    //  regChng = N
    //  goto chng_addr_N

    // chng_addr_0:
    //  regPrev(0) = idx(0)
    // chng_addr_1:
    //  regPrev(1) = idx(1)
    // ...

    // endDistinctTest:
    //  regRowid = idx(rowid)
    //  stat_push(P, regChng, regRowid)
    //  Next csr
    //  if !eof(csr) goto next_row;

    // end_of_scan:

    // Make sure there are enough memory cells allocated to accommodate
    //the regPrev array and a trailing rowid (the rowid slot is required
    //when building a record to insert into the sample column of
    //the sqlite_stat4 table.
    sqlite3TouchRegister(pParse,regPrev + nColTest);

    // Open a read-only cursor on the index being analyzed.
    //assert( iDb==sqlite3SchemaToIndex(db, pIdx->pSchema) );
    sqlite3VdbeAddOp3(v,OP_OpenRead,iIdxCur,SqI32(pIdx->tnum),iDb);
    sqlite3VdbeSetP4KeyInfo(pParse,pIdx);

    // Implementation of the following:

    //  regChng = 0
    //  Rewind csr
    //  if eof(csr){
    //     stat_init() with count = 0;
    //     goto end_of_scan;
    //  }
    //  count()
    //  stat_init()
    //  goto chng_addr_0;
    //assert( regTemp2==regStat+4 );
    sqlite3VdbeAddOp2(v,OP_Integer,db->nAnalysisLimit,regTemp2);

    // Arguments to stat_init():
    //   (1) the number of columns in the index including the rowid
    //       (or for a WITHOUT ROWID table, the number of PK columns),
    //   (2) the number of columns in the key without the rowid/pk
    //   (3) estimated number of rows in the index.
    sqlite3VdbeAddOp2(v,OP_Integer,nCol,regStat + 1);
    //assert( regRowid==regStat+2 );
    sqlite3VdbeAddOp2(v,OP_Integer,pIdx->nKeyCol,regRowid);
    sqlite3VdbeAddOp3(v,OP_Count,iIdxCur,regTemp,(db->dbOptFlags & (1 << (12 - 1))) != 0);
    sqlite3VdbeAddFunctionCall(pParse,0,regStat + 1,regStat,4,&statInitFuncdef,0);
    addrGotoEnd = sqlite3VdbeAddOp1(v,OP_Rewind,iIdxCur);

    sqlite3VdbeAddOp2(v,OP_Integer,0,regChng);
    addrNextRow = sqlite3VdbeCurrentAddr(v);

    if (nColTest > 0) {
      I64 endDistinctTest = sqlite3VdbeMakeLabel(pParse);
      I32 *aGotoChng;  //Array of jump instruction addresses
      aGotoChng = sqlite3DbMallocRawNN(db,4*nColTest);
      if (aGotoChng == 0) {
        continue;
      }

      // next_row:
      //  regChng = 0
      //  if( idx(0) != regPrev(0) ) goto chng_addr_0
      //  regChng = 1
      //  if( idx(1) != regPrev(1) ) goto chng_addr_1
      //  ...
      //  regChng = N
      //  goto endDistinctTest
      sqlite3VdbeAddOp0(v,OP_Goto);
      addrNextRow = sqlite3VdbeCurrentAddr(v);
      if (nColTest == 1 && pIdx->nKeyCol == 1 && pIdx->onError != 0) {
        // For a single-column UNIQUE index, once we have found a non-NULL
        //row, we know that all the rest will be distinct, so skip
        //subsequent distinctness tests.
        sqlite3VdbeAddOp2(v,OP_NotNull,regPrev,endDistinctTest);
      }
      for (i = 0; i < nColTest; i++) {
        U8 *pColl = sqlite3LocateCollSeq(pParse,pIdx->azColl[i])(U8 *);
        sqlite3VdbeAddOp2(v,OP_Integer,i,regChng);
        sqlite3VdbeAddOp3(v,OP_Column,iIdxCur,i,regTemp);
        aGotoChng[i] = sqlite3VdbeAddOp4(v,OP_Ne,regTemp,0,regPrev + i,pColl,P4_COLLSEQ);
        sqlite3VdbeChangeP5(v,SQLITE_NULLEQ);
      }
      sqlite3VdbeAddOp2(v,OP_Integer,nColTest,regChng);
      sqlite3VdbeGoto(v,endDistinctTest);

      // chng_addr_0:
      //  regPrev(0) = idx(0)
      // chng_addr_1:
      //  regPrev(1) = idx(1)
      // ...
      sqlite3VdbeJumpHere(v,addrNextRow - 1);
      for (i = 0; i < nColTest; i++) {
        sqlite3VdbeJumpHere(v,aGotoChng[i]);
        sqlite3VdbeAddOp3(v,OP_Column,iIdxCur,i,regPrev + i);
      }
      sqlite3VdbeResolveLabel(v,endDistinctTest);
      sqlite3DbFree(db,aGotoChng);
    }

    // chng_addr_N:
    //  regRowid = idx(rowid)            // STAT4 only
    //  stat_push(P, regChng, regRowid)  // 3rd parameter STAT4 only
    //  Next csr
    //  if !eof(csr) goto next_row;

    //assert( regChng==(regStat+1) );
    {
      sqlite3VdbeAddFunctionCall(pParse,1,regStat,regTemp,2 + IsStat4,&statPushFuncdef,0);
      if (db->nAnalysisLimit) {
        I64 j1;
        I64 j2;
        I64 j3;
        j1 = sqlite3VdbeAddOp1(v,OP_IsNull,regTemp);
        j2 = sqlite3VdbeAddOp1(v,OP_If,regTemp);
        j3 = sqlite3VdbeAddOp4Int(v,OP_SeekGT,iIdxCur,0,regPrev,1);
        sqlite3VdbeJumpHere(v,j1);
        sqlite3VdbeAddOp2(v,OP_Next,iIdxCur,addrNextRow);
        sqlite3VdbeJumpHere(v,j2);
        sqlite3VdbeJumpHere(v,j3);
      } else {
        sqlite3VdbeAddOp2(v,OP_Next,iIdxCur,addrNextRow);
      }
    }

    // Add the entry to the stat1 table.
    if (pIdx->pPartIdxWhere) {
      // Partial indexes might get a zero-entry in sqlite_stat1.  But
      //an empty table is omitted from sqlite_stat1.
      sqlite3VdbeJumpHere(v,addrGotoEnd);
      addrGotoEnd = 0;
    }
    callStatGet(pParse,regStat,STAT_GET_STAT1,regStat1);
    //assert( "BBB"[0]==SQLITE_AFF_TEXT );
    sqlite3VdbeAddOp4(v,OP_MakeRecord,regTabname,3,regTemp,"BBB",0);
    sqlite3VdbeAddOp2(v,OP_NewRowid,iStatCur,regNewRowid);
    sqlite3VdbeAddOp3(v,OP_Insert,iStatCur,regTemp,regNewRowid);

    sqlite3VdbeChangeP5(v,OPFLAG_APPEND);

    // Add the entries to the stat4 table.

    // SQLITE_ENABLE_STAT4

    // End of analysis
    if (addrGotoEnd) {
      sqlite3VdbeJumpHere(v,addrGotoEnd);
    }
  }

  // Create a single sqlite_stat1 entry containing NULL as the index
  //name and the row count as the content.
  if (pOnlyIdx == 0 && needTableCnt) {
    sqlite3VdbeAddOp2(v,OP_Count,iTabCur,regStat1);
    jZeroRows = sqlite3VdbeAddOp1(v,OP_IfNot,regStat1);
    sqlite3VdbeAddOp2(v,OP_Null,0,regIdxname);
    //assert( "BBB"[0]==SQLITE_AFF_TEXT );
    sqlite3VdbeAddOp4(v,OP_MakeRecord,regTabname,3,regTemp,"BBB",0);
    sqlite3VdbeAddOp2(v,OP_NewRowid,iStatCur,regNewRowid);
    sqlite3VdbeAddOp3(v,OP_Insert,iStatCur,regTemp,regNewRowid);
    sqlite3VdbeChangeP5(v,OPFLAG_APPEND);

    sqlite3VdbeJumpHere(v,jZeroRows);
  }
}

//Generate code that will cause the most recent index analysis to
//be loaded into internal hash tables where is can be used.
U0 loadAnalysis(CParse *pParse, I32 iDb)
{
  CVdbe *v = sqlite3GetVdbe(pParse);
  if (v) {
    sqlite3VdbeAddOp1(v,OP_LoadAnalysis,iDb);
  }
}

//Generate code that will do an analysis of an entire database
U0 analyzeDatabase(CParse *pParse, I32 iDb)
{
  Csqlite3 *db = pParse->db;
  CSchema *pSchema = db->aDb[iDb].pSchema;  //Schema of database iDb
  CHashElem *k;
  I64 iStatCur;
  I64 iMem;
  I64 iTab;

  sqlite3BeginWriteOperation(pParse,0,iDb);
  iStatCur = pParse->nTab;
  pParse->nTab += 3;
  openStatTable(pParse,iDb,iStatCur,0,0);
  iMem = pParse->nMem + 1;
  iTab = pParse->nTab;
  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
  for (k = pSchema->tblHash.first; k; k = k->next) {
    CTable *pTab = k->data(CTable *);
    analyzeOneTable(pParse,pTab,0,iStatCur,iMem,iTab);

    //assert( iMem==sqlite3FirstAvailableRegister(pParse,iMem) );
  }
  loadAnalysis(pParse,iDb);
}

//Generate code that will do an analysis of a single table in
//a database.  If pOnlyIdx is not NULL then it is a single index
//in pTab that should be analyzed.
U0 analyzeTable(CParse *pParse, CTable *pTab, CIndex *pOnlyIdx)
{
  I64 iDb;
  I64 iStatCur;

  //assert( pTab!=0 );
  //assert( sqlite3BtreeHoldsAllMutexes(pParse->db) );
  iDb = sqlite3SchemaToIndex(pParse->db,pTab->pSchema);
  sqlite3BeginWriteOperation(pParse,0,iDb);
  iStatCur = pParse->nTab;
  pParse->nTab += 3;
  if (pOnlyIdx) {
    openStatTable(pParse,iDb,iStatCur,pOnlyIdx->zName,"idx");
  } else {
    openStatTable(pParse,iDb,iStatCur,pTab->zName,"tbl");
  }
  analyzeOneTable(pParse,pTab,pOnlyIdx,iStatCur,pParse->nMem + 1,pParse->nTab);
  loadAnalysis(pParse,iDb);
}

//Generate code for the ANALYZE command.  The parser calls this routine
//when it recognizes an ANALYZE command.
//       ANALYZE                            -- 1
//       ANALYZE  <database>                -- 2
//       ANALYZE  ?<database>.?<tablename>  -- 3
//Form 1 causes all indices in all attached databases to be analyzed.
//Form 2 analyzes all indices the single database named.
//Form 3 analyzes all indices associated with the named table.
U0 sqlite3Analyze(CParse *pParse, CToken *pName1, CToken *pName2)
{
  Csqlite3 *db = pParse->db;
  I64 iDb;
  I64 i;
  U8 *z;
  U8 *zDb;
  CTable *pTab;
  CIndex *pIdx;
  CToken *pTableName;
  CVdbe *v;

  // Read the database schema. If an error occurs, leave an error message
  //and code in pParse and return NULL.
  //assert( sqlite3BtreeHoldsAllMutexes(pParse->db) );
  if (SQLITE_OK != sqlite3ReadSchema(pParse)) {
    return;
  }

  //assert( pName2!=0 || pName1==0 );
  if (pName1 == 0) {
    // Form 1:  Analyze everything
    for (i = 0; i < db->nDb; i++) {
      if (i == 1) {
        continue;
      }  //Do not analyze the TEMP database
      analyzeDatabase(pParse,i);
    }
  } else if (pName2->n == 0 && (iDb = sqlite3FindDb(db,pName1)) >= 0) {
    // Analyze the schema named as the argument
    analyzeDatabase(pParse,iDb);
  } else {
    // Form 3: Analyze the table or index named as an argument
    iDb = sqlite3TwoPartName(pParse,pName1,pName2,&pTableName);
    if (iDb >= 0) {
      if (pName2->n) {
        zDb = db->aDb[iDb].zDbSName;
      } else {
        zDb = 0;
      }
      z = sqlite3NameFromToken(db,pTableName);
      if (z) {
        if ((pIdx = sqlite3FindIndex(db,z,zDb)) != 0) {
          analyzeTable(pParse,pIdx->pTable,pIdx);
        } else if ((pTab = sqlite3LocateTable(pParse,0,z,zDb)) != 0) {
          analyzeTable(pParse,pTab,0);
        }
        sqlite3DbFree(db,z);
      }
    }
  }
  if (db->nSqlExec == 0 && (v = sqlite3GetVdbe(pParse)) != 0) {
    sqlite3VdbeAddOp0(v,OP_Expire);
  }
}

//The first argument points to a nul-terminated string containing a
//list of space separated integers. Read the first nOut of these into
//the array aOut[].
U0 decodeIntArray(U8 *zIntArray, I32 nOut, U64 *aOut, I16 *aLog, CIndex *pIndex)
{
  U8 *z = zIntArray;
  I64 c;
  I64 i;
  U64 v;

  //assert( z!=0 );
  for (i = 0; *z && i < nOut; i++) {
    v = 0;
    while ((c = z[0]) >= '0' && c <= '9') {
      v = v*10 + c - '0';
      z++;
    }

    //assert( aOut==0 );
    //assert( aLog!=0 );
    aLog[i] = sqlite3LogEst(v);
    if (*z == ' ') {
      z++;
    }
  }
  //assert( pIndex!=0 );
  {
    pIndex->bUnordered = 0;
    pIndex->noSkipScan = 0;
    while (z[0]) {
      if (sqlite3_strglob("unordered*",z) == 0) {
        pIndex->bUnordered = 1;
      } else if (sqlite3_strglob("sz=[0-9]*",z) == 0) {
        I64 sz = sqlite3Atoi(z + 3);
        if (sz < 2) {
          sz = 2;
        }
        pIndex->szIdxRow = sqlite3LogEst(sz);
      } else if (sqlite3_strglob("noskipscan*",z) == 0) {
        pIndex->noSkipScan = 1;
      }

      while (z[0] != 0 && z[0] != ' ') {
        z++;
      }
      while (z[0] == ' ') {
        z++;
      }
    }
  }
  no_warn aOut;
}

//This callback is invoked once for each index when reading the
//sqlite_stat1 table.
//    argv[0] = name of the table
//    argv[1] = name of the index (might be NULL)
//    argv[2] = results of analysis - on integer for each column
//Entries for which argv[1]==NULL simply record the number of rows in
//the table.
I32 analysisLoader(U8 *pData, I32 argc_, U8 **argv_, U8 **NotUsed)
{
  CanalysisInfo *pInfo = pData(CanalysisInfo *);
  CIndex *pIndex;
  CTable *pTable;
  U8 *z;

  //assert( argc==3 );

  if (argv_ == 0 || argv_[0] == 0 || argv_[2] == 0) {
    return 0;
  }
  pTable = sqlite3FindTable(pInfo->db,argv_[0],pInfo->zDatabase);
  if (pTable == 0) {
    return 0;
  }
  if (argv_[1] == 0) {
    pIndex = 0;
  } else if (sqlite3_stricmp(argv_[0],argv_[1]) == 0) {
    pIndex = sqlite3PrimaryKeyIndex(pTable);
  } else {
    pIndex = sqlite3FindIndex(pInfo->db,argv_[1],pInfo->zDatabase);
  }
  z = argv_[2];

  if (pIndex) {
    U64 *aiRowEst = 0;
    I64 nCol = pIndex->nKeyCol + 1;

    pIndex->bUnordered = 0;
    decodeIntArray(z,nCol,aiRowEst,pIndex->aiRowLogEst,pIndex);
    pIndex->hasStat1 = 1;
    if (pIndex->pPartIdxWhere == 0) {
      pTable->nRowLogEst = pIndex->aiRowLogEst[0];
      pTable->tabFlags |= TF_HasStat1;
    }
  } else {
    CIndex fakeIdx;
    fakeIdx.szIdxRow = pTable->szTabRow;

    decodeIntArray(z,1,0,&pTable->nRowLogEst,&fakeIdx);
    pTable->szTabRow = fakeIdx.szIdxRow;
    pTable->tabFlags |= TF_HasStat1;
  }

  no_warn argc_,NotUsed;
  return 0;
}

//If the Index.aSample variable is not NULL, delete the aSample[] array
//and its contents.
U0 sqlite3DeleteIndexSamples(Csqlite3 *db, CIndex *pIdx)
{
  //assert( db!=0 );
  //assert( pIdx!=0 );

  // SQLITE_ENABLE_STAT4
  no_warn db,pIdx;
}

//Load the content of the sqlite_stat1 and sqlite_stat4 tables. The
//contents of sqlite_stat1 are used to populate the Index.aiRowEst[]
//arrays. The contents of sqlite_stat4 are used to populate the
//Index.aSample[] arrays.
//If the sqlite_stat1 table is not present in the database, SQLITE_ERROR
//is returned. In this case, even if SQLITE_ENABLE_STAT4 was defined
//during compilation and the sqlite_stat4 table is present, no data is
//read from it.
//If SQLITE_ENABLE_STAT4 was defined during compilation and the
//sqlite_stat4 table is not present in the database, SQLITE_ERROR is
//returned. However, in this case, data is read from the sqlite_stat1
//table (if it is present) before returning.
//If an OOM error occurs, this function always sets db->mallocFailed.
//This means if the caller does not care about other errors, the return
//code may be ignored.
I32 sqlite3AnalysisLoad(Csqlite3 *db, I32 iDb)
{
  CanalysisInfo sInfo;
  CHashElem *i;
  U8 *zSql;
  I64 rc = SQLITE_OK;
  CSchema *pSchema = db->aDb[iDb].pSchema;
  CTable *pStat1;

  //assert( iDb>=0 && iDb<db->nDb );
  //assert( db->aDb[iDb].pBt!=0 );

  // Clear any prior statistics
  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
  for (i = pSchema->tblHash.first; i; i = i->next) {
    CTable *pTab = i->data;
    pTab->tabFlags &= -17;
  }
  for (i = pSchema->idxHash.first; i; i = i->next) {
    CIndex *pIdx = i->data;
    pIdx->hasStat1 = 0;

  }

  // Load new statistics out of the sqlite_stat1 table
  sInfo.db = db;
  sInfo.zDatabase = db->aDb[iDb].zDbSName;
  if ((pStat1 = sqlite3FindTable(db,"sqlite_stat1",sInfo.zDatabase)) && pStat1->eTabType == 0) {
    zSql = sqlite3MPrintf(db,"SELECT tbl,idx,stat FROM %Q.sqlite_stat1",sInfo.zDatabase);
    if (zSql == 0) {
      rc = SQLITE_NOMEM_BKPT;
    } else {
      rc = sqi_sqlite3_exec(db,zSql,&analysisLoader,&sInfo,0);
      sqlite3DbFree(db,zSql);
    }
  }

  // Set appropriate defaults on all indexes not in the sqlite_stat1 table
  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
  for (i = pSchema->idxHash.first; i; i = i->next) {
    pIdx = i->data;
    if (!pIdx->hasStat1) {
      sqlite3DefaultRowEst(pIdx);
    }
  }

  // Load the statistics from the sqlite_stat4 table.

  if (rc == SQLITE_NOMEM) {
    sqlite3OomFault(db);
  }
  return rc;
}
;;

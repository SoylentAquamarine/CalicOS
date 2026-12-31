//update.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//The most recently coded instruction was an OP_Column to retrieve the
//i-th column of table pTab. This routine sets the P4 parameter of the
//OP_Column to the default value, if any.
//The default value of a column is specified by a DEFAULT clause in the
//column definition. This was either supplied by the user when the table
//was created, or added later to the table definition by an ALTER TABLE
//command. If the latter, then the row-records in the table btree on disk
//may not contain a value for the column and the default value, taken
//from the P4 parameter of the OP_Column instruction, is returned instead.
//If the former, then all row-records are guaranteed to include a value
//for the column and the P4 value is not required.
//Column definitions created by an ALTER TABLE command may only have
//literal default values specified: a number, null or a string. (If a more
//complicated default expression value was provided, it is evaluated
//when the ALTER TABLE is executed and one of the literal values written
//into the sqlite_schema table.)
//Therefore, the P4 parameter is only required if the default value for
//the column is a literal number, string or null. The sqlite3ValueFromExpr()
//function is capable of transforming these types of expressions into
//sqlite3_value objects.
//If column as REAL affinity and the table is an ordinary b-tree table
//(not a virtual table) then the value might have been stored as an
//integer.  In that case, add an OP_RealAffinity opcode to make sure
//it has been converted into REAL.
U0 columnDefaultUncommonCase(CVdbe *v, CTable *pTab, CColumn *pCol)
{
  CMem *pValue = 0;
  I64 enc = sqlite3VdbeDb(v)->enc;
  CParse *pParse = sqlite3VdbeParser(v);
  //assert( !IsView(pTab) );
  sqlite3ValueFromExpr(sqlite3VdbeDb(v),sqlite3ColumnExprAuth(pTab,pCol,pParse),enc,pCol->affinity,
      &pValue);
  if (pValue) {
    sqlite3VdbeAppendP4(v,pValue,P4_MEM);
  }
}

U0 sqlite3ColumnDefault(CVdbe *v, CTable *pTab, I32 i, I32 iReg)
{
  CColumn *pCol;
  //assert( pTab!=0 );
  //assert( pTab->nCol>i );
  pCol = &pTab->aCol[i];
  if (pCol->iDflt) {
    columnDefaultUncommonCase(v,pTab,pCol);
  }
  if (pCol->affinity == SQLITE_AFF_REAL) {
    sqlite3VdbeAddOp1(v,OP_RealAffinity,iReg);
  }
}

//Check to see if column iCol of index pIdx references any of the
//columns defined by aXRef and chngRowid.  Return true if it does
//and false if not.  This is an optimization.  False-positives are a
//performance degradation, but false-negatives can result in a corrupt
//index and incorrect answers.
//aXRef[j] will be non-negative if column j of the original table is
//being updated.  chngRowid will be true if the rowid of the table is
//being updated.
I32 indexColumnIsBeingUpdated(CIndex *pIdx, I32 iCol, I32 *aXRef, I32 chngRowid)
{
  I64 iIdxCol = pIdx->aiColumn[iCol];
  //assert( iIdxCol!=XN_ROWID );  //Cannot index rowid
  if (iIdxCol >= 0) {
    return aXRef[iIdxCol] >= 0;
  }
  //assert( iIdxCol==XN_EXPR );
  //assert( pIdx->aColExpr!=0 );
  //assert( pIdx->aColExpr->a[iCol].pExpr!=0 );
  return sqlite3ExprReferencesUpdatedColumn(pIdx->aColExpr->a[iCol].pExpr,aXRef,chngRowid);
}

//Check to see if index pIdx is a partial index whose conditional
//expression might change values due to an UPDATE.  Return true if
//the index is subject to change and false if the index is guaranteed
//to be unchanged.  This is an optimization.  False-positives are a
//performance degradation, but false-negatives can result in a corrupt
//index and incorrect answers.
//aXRef[j] will be non-negative if column j of the original table is
//being updated.  chngRowid will be true if the rowid of the table is
//being updated.
I32 indexWhereClauseMightChange(CIndex *pIdx, I32 *aXRef, I32 chngRowid)
{
  if (pIdx->pPartIdxWhere == 0) {
    return 0;
  }
  return sqlite3ExprReferencesUpdatedColumn(pIdx->pPartIdxWhere,aXRef,chngRowid);
}

//Allocate and return a pointer to an expression of type TK_ROW with
//Expr.iColumn set to value (iCol+1). The resolver will modify the
//expression to be a TK_COLUMN reading column iCol of the first
//table in the source-list (pSrc->a[0]).
CExpr *exprRowColumn(CParse *pParse, I32 iCol)
{
  CExpr *pRet = sqlite3PExpr(pParse,SQTK_ROW,0,0);
  if (pRet) {
    pRet->iColumn = iCol + 1;
  }
  return pRet;
}

//Assuming both the pLimit and pOrderBy parameters are NULL, this function
//generates VM code to run the query:
//  SELECT <other-columns>, pChanges FROM pTabList WHERE pWhere
//and write the results to the ephemeral table already opened as cursor
//iEph. None of pChanges, pTabList or pWhere are modified or consumed by
//this function, they must be deleted by the caller.
//Or, if pLimit and pOrderBy are not NULL, and pTab is not a view:
//  SELECT <other-columns>, pChanges FROM pTabList
//  WHERE pWhere
//  GROUP BY <other-columns>
//  ORDER BY pOrderBy LIMIT pLimit
//If pTab is a view, the GROUP BY clause is omitted.
//Exactly how results are written to table iEph, and exactly what
//the <other-columns> in the query above are is determined by the type
//of table pTabList->a[0].pTab.
//If the table is a WITHOUT ROWID table, then argument pPk must be its
//PRIMARY KEY. In this case <other-columns> are the primary key columns
//of the table, in order. The results of the query are written to ephemeral
//table iEph as index keys, using OP_IdxInsert.
//If the table is actually a view, then <other-columns> are all columns of
//the view. The results are written to the ephemeral table iEph as records
//with automatically assigned integer keys.
//If the table is a virtual or ordinary intkey table, then <other-columns>
//is its rowid. For a virtual table, the results are written to iEph as
//records with automatically assigned integer keys For intkey tables, the
//rowid value in <other-columns> is used as the integer key, and the
//remaining fields make up the table record.
U0 updateFromSelect(CParse *pParse, I32 iEph, CIndex *pPk, CExprList *pChanges, CSrcList *pTabList,
    CExpr *pWhere, CExprList *pOrderBy, CExpr *pLimit)
{
  I64 i;
  CSelectDest dest;
  CSelect *pSelect = 0;
  CExprList *pList = 0;
  CExprList *pGrp = 0;
  CExpr *pLimit2 = 0;
  CExprList *pOrderBy2 = 0;
  Csqlite3 *db = pParse->db;
  CTable *pTab = pTabList->a[0].pSTab;
  CSrcList *pSrc;
  CExpr *pWhere2;
  I64 eDest;

  pSrc = sqlite3SrcListDup(db,pTabList,0);
  pWhere2 = sqlite3ExprDup(db,pWhere,0);

  //assert( pTabList->nSrc>1 );
  if (pSrc) {
    //assert( pSrc->a[0].fg.notCte );
    pSrc->a[0].iCursor = -1;
    pSrc->a[0].pSTab->nTabRef--;
    pSrc->a[0].pSTab = 0;
  }
  if (pPk) {
    for (i = 0; i < (pPk->nKeyCol | 0); i++) {
      CExpr *pNew = exprRowColumn(pParse,pPk->aiColumn[i]);

      pList = sqlite3ExprListAppend(pParse,pList,pNew);
    }
    if (0) {
      eDest = SRT_Table;
    } else {
      eDest = SRT_Upfrom;
    }
  } else if (pTab->eTabType == 2) {
    for (i = 0; i < pTab->nCol; i++) {
      pList = sqlite3ExprListAppend(pParse,pList,exprRowColumn(pParse,i));
    }
    eDest = SRT_Table;
  } else {
    if (0) {
      eDest = SRT_Table;
    } else {
      eDest = SRT_Upfrom;
    }
    pList = sqlite3ExprListAppend(pParse,0,sqlite3PExpr(pParse,SQTK_ROW,0,0));

  }
  //assert( pChanges!=0 || pParse->db->mallocFailed );
  if (pChanges) {
    for (i = 0; i < pChanges->nExpr; i++) {
      pList = sqlite3ExprListAppend(pParse,pList,sqlite3ExprDup(db,pChanges->a[i].pExpr,0));
    }
  }
  pSelect = sqlite3SelectNew(pParse,pList,pSrc,pWhere2,pGrp,0,pOrderBy2,
      SF_UFSrcCheck | SF_IncludeHidden | SF_UpdateFrom,pLimit2);
  if (pSelect) {
    pSelect->selFlags |= SF_OrderByReqd;
  }
  sqlite3SelectDestInit(&dest,eDest,iEph);
  if (pPk) {
    dest.iSDParm2 = pPk->nKeyCol;
  } else {
    dest.iSDParm2 = -1;
  }
  sqlite3Select(pParse,pSelect,&dest);
  sqlite3SelectDelete(db,pSelect);
  no_warn pOrderBy,pLimit;
}

//Process an UPDATE statement.
//  UPDATE OR IGNORE tbl SET a=b, c=d FROM tbl2... WHERE e<5 AND f NOT NULL;
//         \_______/ \_/     \______/      \_____/       \________________/
//          onError   |      pChanges         |                pWhere
//                    \_______________________/
//                              pTabList
U0 sqlite3Update(CParse *pParse, CSrcList *pTabList, CExprList *pChanges, CExpr *pWhere,
    I32 onError, CExprList *pOrderBy, CExpr *pLimit, CUpsert *pUpsert)
{
  U64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  I64 sq_t7;
  I64 sq_t8;
  I64 sq_t9;
  I64 sq_t10;
  I64 sq_t11;
  I64 i;
  I64 j;
  I64 k;  //Loop counters
  CTable *pTab;  //The table to be updated
  I64 addrTop = 0;  //VDBE instruction address of the start of the loop
  CWhereInfo *pWInfo = 0;  //Information about the WHERE clause
  CVdbe *v;  //The virtual database engine
  CIndex *pIdx;  //For looping over indices
  CIndex *pPk;  //The PRIMARY KEY index for WITHOUT ROWID tables
  I64 nIdx;  //Number of indices that need updating
  I64 nAllIdx;  //Total number of indexes
  I64 iBaseCur;  //Base cursor number
  I64 iDataCur;  //Cursor for the canonical data btree
  I64 iIdxCur;  //Cursor for the first index
  Csqlite3 *db;  //The database structure
  I32 *aRegIdx = 0;  //Registers for to each index and the main table
  I32 *aXRef = 0;
  // aXRef[i] is the index in pChanges->a[] of the
  //an expression for the i-th column of the table.
  //aXRef[i]==-1 if the i-th column is not changed.
  U8 *aToOpen;  //1 for tables and indices to be opened
  I64 chngPk;  //PRIMARY KEY changed in a WITHOUT ROWID table
  I64 chngRowid;  //Rowid changed in a normal table
  I64 chngKey;  //Either chngPk or chngRowid
  CExpr *pRowidExpr = 0;  //Expression defining the new record number
  I64 iRowidExpr = -1;  //Index of "rowid=" (or IPK) assignment in pChanges
  CAuthContext sContext;  //The authorization context
  CNameContext sNC;  //The name-context to resolve expressions in
  I64 iDb;  //Database containing the table being updated
  I64 eOnePass;  //ONEPASS_XXX value from where.c
  I64 hasFK;  //True if foreign key processing is required
  I64 labelBreak;  //Jump here to break out of UPDATE loop
  I64 labelContinue;  //Jump here to continue next step of UPDATE loop
  I64 flags;  //Flags for sqlite3WhereBegin()

  I64 isView;  //True when updating a view (INSTEAD OF trigger)
  CTrigger *pTrigger;  //List of triggers on pTab, if required
  I32 tmask;  //Mask of TRIGGER_BEFORE|TRIGGER_AFTER
  I64 newmask;  //Mask of NEW.* columns accessed by BEFORE triggers
  I64 iEph = 0;  //Ephemeral table holding all primary key values
  I64 nKey = 0;  //Number of elements in regKey for WITHOUT ROWID
  I32 aiCurOnePass[2];  //The write cursors opened by WHERE_ONEPASS
  I64 addrOpen = 0;  //Address of OP_OpenEphemeral
  I64 iPk = 0;  //First of nPk cells holding PRIMARY KEY value
  I64 nPk = 0;  //Number of components of the PRIMARY KEY
  I32 bReplace = 0;  //True if REPLACE conflict resolution might happen
  I64 bFinishSeek = 1;  //The OP_FinishSeek opcode is needed
  I64 nChangeFrom = 0;  //If there is a FROM, pChanges->nExpr, else 0

  // Register Allocations
  I64 regRowCount = 0;  //A count of rows changed
  I64 regOldRowid = 0;  //The old rowid
  I64 regNewRowid = 0;  //The new rowid
  I64 regNew = 0;  //Content of the NEW.* table in triggers
  I64 regOld = 0;  //Content of OLD.* table in triggers
  I64 regRowSet = 0;  //Rowset of rows to be updated
  I64 regKey = 0;  //composite PRIMARY KEY value

  MemSet(&sContext,0,sizeof(CAuthContext));
  db = pParse->db;
  //assert( db->pParse==pParse );
  if (pParse->nErr) {
    goto update_cleanup;
  }
  //assert( db->mallocFailed==0 );

  // Locate the table which we want to update.
  pTab = sqlite3SrcListLookup(pParse,pTabList);
  if (pTab == 0) {
    goto update_cleanup;
  }
  iDb = sqlite3SchemaToIndex(pParse->db,pTab->pSchema);

  // Figure out if we have any triggers and if the table being
  //updated is a view.
  pTrigger = sqlite3TriggersExist(pParse,pTab,SQTK_UPDATE,pChanges,&tmask);
  isView = pTab->eTabType == 2;
  //assert( pTrigger || tmask==0 );

  // If there was a FROM clause, set nChangeFrom to the number of expressions
  //in the change-list. Otherwise, set it to 0. There cannot be a FROM
  //clause if this function is being called to generate code for part of
  //an UPSERT statement.
  if (pTabList->nSrc > 1) {
    nChangeFrom = pChanges->nExpr;
  } else {
    nChangeFrom = 0;
  }
  //assert( nChangeFrom==0 || pUpsert==0 );

  if (sqlite3ViewGetColumnNames(pParse,pTab)) {
    goto update_cleanup;
  }
  if (sqlite3IsReadOnly(pParse,pTab,pTrigger)) {
    goto update_cleanup;
  }

  // Allocate a cursors for the main database table and for all indices.
  //The index cursors might not be used, but if they are used they
  //need to occur right after the database cursor.  So go ahead and
  //allocate enough space, just in case.
  iBaseCur = iDataCur = pParse->nTab++;
  iIdxCur = iDataCur + 1;
  if ((pTab->tabFlags & 128) == 0) {
    pPk = 0;
  } else {
    pPk = sqlite3PrimaryKeyIndex(pTab);
  }
  for (nIdx = 0,pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext,nIdx++) {
    if (pPk == pIdx) {
      iDataCur = pParse->nTab;
    }
    pParse->nTab++;
  }
  if (pUpsert) {
    // On an UPSERT, reuse the same cursors already opened by INSERT
    iDataCur = pUpsert->iDataCur;
    iIdxCur = pUpsert->iIdxCur;
    pParse->nTab = iBaseCur;
  }
  pTabList->a[0].iCursor = iDataCur;

  // Allocate space for aXRef[], aRegIdx[], and aToOpen[].
  //Initialize aXRef[] and aToOpen[] to their default values.
  aXRef = sqlite3DbMallocRawNN(db,4*(pTab->nCol + nIdx + 1) + nIdx + 2);
  if (aXRef == 0) {
    goto update_cleanup;
  }
  aRegIdx = aXRef + pTab->nCol;
  aToOpen = (aRegIdx + nIdx + 1)(U8 *);
  MemSet(aToOpen,1,nIdx + 1);
  aToOpen[nIdx + 1] = 0;
  for (i = 0; i < pTab->nCol; i++) {
    aXRef[i] = -1;
  }

  // Initialize the name-context
  MemSet(&sNC,0,sizeof(CNameContext));
  sNC.pParse = pParse;
  sNC.pSrcList = pTabList;
  sNC.uNC.pUpsert = pUpsert;
  sNC.ncFlags = NC_UUpsert;

  // Begin generating code.
  v = sqlite3GetVdbe(pParse);
  if (v == 0) {
    goto update_cleanup;
  }

  // Resolve the column names in all the expressions of the
  //of the UPDATE statement.  Also find the column index
  //for each column to be updated in the pChanges array.  For each
  //column to be updated, make sure we have authorization to change
  //that column.
  chngRowid = chngPk = 0;
  for (i = 0; i < pChanges->nExpr; i++) {
    // If this is an UPDATE with a FROM clause, do not resolve expressions
    //here. The call to sqlite3Select() below will do that.
    if (nChangeFrom == 0 && sqlite3ResolveExprNames(&sNC,pChanges->a[i].pExpr)) {
      goto update_cleanup;
    }
    j = sqlite3ColumnIndex(pTab,pChanges->a[i].zEName);
    if (j >= 0) {
      if (j == pTab->iPKey) {
        chngRowid = 1;
        pRowidExpr = pChanges->a[i].pExpr;
        iRowidExpr = i;
      } else if (pPk && (pTab->aCol[j].colFlags & COLFLAG_PRIMKEY) != 0) {
        chngPk = 1;
      } else if (pTab->aCol[j].colFlags & COLFLAG_GENERATED) {
        sqlite3ErrorMsg(pParse,"cannot UPDATE generated column \"%s\"",pTab->aCol[j].zCnName);
        goto update_cleanup;
      }
      aXRef[j] = i;
    } else if (pPk == 0 && sqlite3IsRowid(pChanges->a[i].zEName)) {
      j = -1;
      chngRowid = 1;
      pRowidExpr = pChanges->a[i].pExpr;
      iRowidExpr = i;
    } else {
      sqlite3ErrorMsg(pParse,"no such column: %s",pChanges->a[i].zEName);
      pParse->checkSchema = 1;
      goto update_cleanup;
    }

  }
  //assert( (chngRowid & chngPk)==0 );
  //assert( chngRowid==0 || chngRowid==1 );
  //assert( chngPk==0 || chngPk==1 );
  chngKey = (chngRowid + chngPk) & 0xFF;

  // Mark generated columns as changing if their generator expressions
  //reference any changing column.  The actual aXRef[] value for
  //generated expressions is not used, other than to check to see that it
  //is non-negative, so the value of aXRef[] for generated columns can be
  //set to any non-negative number.  We use 99999 so that the value is
  //obvious when looking at aXRef[] in a symbolic debugger.
  if (pTab->tabFlags & TF_HasGenerated) {
    I64 bProgress;
    do {
      bProgress = 0;
      for (i = 0; i < pTab->nCol; i++) {
        if (aXRef[i] >= 0) {
          continue;
        }
        if ((pTab->aCol[i].colFlags & COLFLAG_GENERATED) == 0) {
          continue;
        }
        if (sqlite3ExprReferencesUpdatedColumn(sqlite3ColumnExpr(pTab,&pTab->aCol[i]),aXRef,
            chngRowid)) {
          aXRef[i] = 99999;
          bProgress = 1;
        }
      }
    } while (bProgress);
  }

  // The SET expressions are not actually used inside the WHERE loop.
  //So reset the colUsed mask. Unless this is a virtual table. In that
  //case, set all bits of the colUsed mask (to ensure that the virtual
  //table implementation makes all columns available).
  if (0) {
    sq_t1 = ALLBITS;
  } else {
    sq_t1 = 0;
  }
  pTabList->a[0].colUsed = sq_t1;

  hasFK = sqlite3FkRequired(pParse,pTab,aXRef,chngKey);

  // There is one entry in the aRegIdx[] array for each index on the table
  //being updated.  Fill in aRegIdx[] with a register number that will hold
  //the key for accessing each index.
  if (onError == OE_Replace) {
    bReplace = 1;
  }
  for (nAllIdx = 0,pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext,nAllIdx++) {
    I64 reg_;
    if (chngKey || hasFK > 1 || pIdx == pPk || indexWhereClauseMightChange(pIdx,aXRef,chngRowid)) {
      reg_ = SqI32(++pParse->nMem);
      pParse->nMem += pIdx->nColumn;
    } else {
      reg_ = 0;
      for (i = 0; i < (pIdx->nKeyCol | 0); i++) {
        if (indexColumnIsBeingUpdated(pIdx,i,aXRef,chngRowid)) {
          reg_ = SqI32(++pParse->nMem);
          pParse->nMem += pIdx->nColumn;
          if (onError == OE_Default && pIdx->onError == OE_Replace) {
            bReplace = 1;
          }
          break;
        }
      }
    }
    if (reg_ == 0) {
      aToOpen[nAllIdx + 1] = 0;
    }
    aRegIdx[nAllIdx] = reg_;
  }
  aRegIdx[nAllIdx] = SqI32(++pParse->nMem);  //Register storing the table record
  if (bReplace) {
    // If REPLACE conflict resolution might be invoked, open cursors on all
    //indexes in case they are needed to delete records.
    MemSet(aToOpen,1,nIdx + 1);
  }

  if (pParse->nested == 0) {
    sqlite3VdbeCountChanges(v);
  }
  if (pTrigger || hasFK) {
    sq_t2 = 1;
  } else {
    sq_t2 = 0;
  }
  sqlite3BeginWriteOperation(pParse,sq_t2,iDb);

  // Allocate required registers.
  if (!0) {
    // For now, regRowSet and aRegIdx[nAllIdx] share the same register.
    //If regRowSet turns out to be needed, then aRegIdx[nAllIdx] will be
    //reallocated.  aRegIdx[nAllIdx] is the register in which the main
    //table record is written.  regRowSet holds the RowSet for the
    //two-pass update algorithm.
    //assert( aRegIdx[nAllIdx]==pParse->nMem );
    regRowSet = aRegIdx[nAllIdx];
    regOldRowid = regNewRowid = SqI32(++pParse->nMem);
    if (chngPk || pTrigger || hasFK) {
      regOld = pParse->nMem + 1;
      pParse->nMem += pTab->nCol;
    }
    if (chngKey || pTrigger || hasFK) {
      regNewRowid = SqI32(++pParse->nMem);
    }
    regNew = pParse->nMem + 1;
    pParse->nMem += pTab->nCol;
  }

  // Start the view context.
  if (isView) {
  }

  // If we are trying to update a view, realize that view into
  //an ephemeral table.
  if (nChangeFrom == 0 && isView) {
    sqlite3MaterializeView(pParse,pTab,pWhere,pOrderBy,pLimit,iDataCur);
    pOrderBy = 0;
    pLimit = 0;
  }

  // Resolve the column names in all the expressions in the
  //WHERE clause.
  if (nChangeFrom == 0 && sqlite3ResolveExprNames(&sNC,pWhere)) {
    goto update_cleanup;
  }

  // Jump to labelBreak to abandon further processing of this UPDATE
  labelContinue = labelBreak = sqlite3VdbeMakeLabel(pParse);

  // Not an UPSERT.  Normal processing.  Begin by
  //initialize the count of updated rows
  if ((db->flags & SQLITE_CountRows) != 0 && !pParse->pTriggerTab && !pParse->nested &&
      !pParse->bReturning && pUpsert == 0) {
    regRowCount = SqI32(++pParse->nMem);
    sqlite3VdbeAddOp2(v,OP_Integer,0,regRowCount);
  }

  if (nChangeFrom == 0 && (pTab->tabFlags & 128) == 0) {
    sqlite3VdbeAddOp3(v,OP_Null,0,regRowSet,regOldRowid);
    iEph = pParse->nTab++;
    addrOpen = sqlite3VdbeAddOp3(v,OP_OpenEphemeral,iEph,0,regRowSet);
  } else {
    //assert( pPk!=0 || HasRowid(pTab) );
    if (pPk) {
      sq_t3 = pPk->nKeyCol;
    } else {
      sq_t3 = 0;
    }
    nPk = SqI16(sq_t3);
    iPk = pParse->nMem + 1;
    pParse->nMem += nPk;
    pParse->nMem += nChangeFrom;
    regKey = SqI32(++pParse->nMem);
    if (pUpsert == 0) {
      I64 nEphCol;
      if (isView) {
        sq_t4 = pTab->nCol;
      } else {
        sq_t4 = 0;
      }
      nEphCol = nPk + nChangeFrom + sq_t4;
      iEph = pParse->nTab++;
      if (pPk) {
        sqlite3VdbeAddOp3(v,OP_Null,0,iPk,iPk + nPk - 1);
      }
      addrOpen = sqlite3VdbeAddOp2(v,OP_OpenEphemeral,iEph,nEphCol);
      if (pPk) {
        CKeyInfo *pKeyInfo = sqlite3KeyInfoOfIndex(pParse,pPk);
        if (pKeyInfo) {
          pKeyInfo->nAllField = nEphCol;
          sqlite3VdbeAppendP4(v,pKeyInfo,P4_KEYINFO);
        }
      }
      if (nChangeFrom) {
        updateFromSelect(pParse,iEph,pPk,pChanges,pTabList,pWhere,pOrderBy,pLimit);
        if (isView) {
          iDataCur = iEph;
        }
      }
    }
  }

  if (nChangeFrom) {
    sqlite3MultiWrite(pParse);
    eOnePass = ONEPASS_OFF;
    nKey = nPk;
    regKey = iPk;
  } else {
    if (pUpsert) {
      // If this is an UPSERT, then all cursors have already been opened by
      //the outer INSERT and the data cursor should be pointing at the row
      //that is to be updated.  So bypass the code that searches for the
      //row(s) to be updated.
      pWInfo = 0;
      eOnePass = ONEPASS_SINGLE;
      sqlite3ExprIfFalse(pParse,pWhere,labelBreak,SQLITE_JUMPIFNULL);
      bFinishSeek = 0;
    } else {
      // Begin the database scan.

      //Do not consider a single-pass strategy for a multi-row update if
      //there is anything that might disrupt the cursor being used to do
      //the UPDATE:
      //  (1) This is a nested UPDATE
      //  (2) There are triggers
      //  (3) There are FOREIGN KEY constraints
      //  (4) There are REPLACE conflict handlers
      //  (5) There are subqueries in the WHERE clause
      flags = WHERE_ONEPASS_DESIRED;
      if (!pParse->nested && !pTrigger && !hasFK && !chngKey && !bReplace && (pWhere == 0 ||
          !((pWhere->flags & 0x400000) != 0))) {
        flags |= WHERE_ONEPASS_MULTIROW;
      }
      pWInfo = sqlite3WhereBegin(pParse,pTabList,pWhere,0,0,0,flags & 0xFFFF,iIdxCur);
      if (pWInfo == 0) {
        goto update_cleanup;
      }

      // A one-pass strategy that might update more than one row may not
      //be used if any column of the index used for the scan is being
      //updated. Otherwise, if there is an index on "b", statements like
      //the following could create an infinite loop:

      //  UPDATE t1 SET b=b+1 WHERE b>?

      //Fall back to ONEPASS_OFF if where.c has selected a ONEPASS_MULTI
      //strategy that uses an index for which one or more columns are being
      //updated.
      eOnePass = sqlite3WhereOkOnePass(pWInfo,aiCurOnePass);
      bFinishSeek = sqlite3WhereUsesDeferredSeek(pWInfo);
      if (eOnePass != ONEPASS_SINGLE) {
        sqlite3MultiWrite(pParse);
        if (eOnePass == ONEPASS_MULTI) {
          I64 iCur = aiCurOnePass[1];
          if (iCur >= 0 && iCur != iDataCur && aToOpen[iCur - iBaseCur]) {
            eOnePass = ONEPASS_OFF;
          }
          //assert( iCur!=iDataCur || !HasRowid(pTab) );
        }
      }
    }

    if ((pTab->tabFlags & 128) == 0) {
      // Read the rowid of the current row of the WHERE scan. In ONEPASS_OFF
      //mode, write the rowid into the FIFO. In either of the one-pass modes,
      //leave it in register regOldRowid.
      sqlite3VdbeAddOp2(v,OP_Rowid,iDataCur,regOldRowid);
      if (eOnePass == ONEPASS_OFF) {
        aRegIdx[nAllIdx] = SqI32(++pParse->nMem);
        sqlite3VdbeAddOp3(v,OP_Insert,iEph,regRowSet,regOldRowid);
      } else if (addrOpen) {
        sqlite3VdbeChangeToNoop(v,addrOpen);
      }
    } else {
      // Read the PK of the current row into an array of registers. In
      //ONEPASS_OFF mode, serialize the array into a record and store it in
      //the ephemeral table. Or, in ONEPASS_SINGLE or MULTI mode, change
      //the OP_OpenEphemeral instruction to a Noop (the ephemeral table
      //is not required) and leave the PK fields in the array of registers.
      for (i = 0; i < nPk; i++) {
        //assert( pPk->aiColumn[i]>=0 );
        sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,pPk->aiColumn[i],iPk + i);
      }
      if (eOnePass) {
        if (addrOpen) {
          sqlite3VdbeChangeToNoop(v,addrOpen);
        }
        nKey = nPk;
        regKey = iPk;
      } else {
        sqlite3VdbeAddOp4(v,OP_MakeRecord,iPk,nPk,regKey,sqlite3IndexAffinityStr(db,pPk),nPk);
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iEph,regKey,iPk,nPk);
      }
    }
  }

  if (pUpsert == 0) {
    if (nChangeFrom == 0 && eOnePass != ONEPASS_MULTI) {
      sqlite3WhereEnd(pWInfo);
    }

    if (!isView) {
      I64 addrOnce = 0;
      I32 iNotUsed1 = 0;
      I32 iNotUsed2 = 0;

      // Open every index that needs updating.
      if (eOnePass != ONEPASS_OFF) {
        if (aiCurOnePass[0] >= 0) {
          aToOpen[aiCurOnePass[0] - iBaseCur] = 0;
        }
        if (aiCurOnePass[1] >= 0) {
          aToOpen[aiCurOnePass[1] - iBaseCur] = 0;
        }
      }

      if (eOnePass == ONEPASS_MULTI && nIdx - (aiCurOnePass[1] >= 0) > 0) {
        addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
      }
      sqlite3OpenTableAndIndices(pParse,pTab,OP_OpenWrite,0,iBaseCur,aToOpen,&iNotUsed1,&iNotUsed2);
      if (addrOnce) {
        sqlite3VdbeJumpHereOrPopInst(v,addrOnce);
      }
    }

    // Top of the update loop
    if (eOnePass != ONEPASS_OFF) {
      if (aiCurOnePass[0] != iDataCur && aiCurOnePass[1] != iDataCur) {
        //assert( pPk );
        sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,labelBreak,regKey,nKey);
      }
      if (eOnePass != ONEPASS_SINGLE) {
        labelContinue = sqlite3VdbeMakeLabel(pParse);
      }
      if (pPk) {
        sq_t5 = regKey;
      } else {
        sq_t5 = regOldRowid;
      }
      sqlite3VdbeAddOp2(v,OP_IsNull,sq_t5,labelBreak);
    } else if (pPk || nChangeFrom) {
      labelContinue = sqlite3VdbeMakeLabel(pParse);
      sqlite3VdbeAddOp2(v,OP_Rewind,iEph,labelBreak);
      addrTop = sqlite3VdbeCurrentAddr(v);
      if (nChangeFrom) {
        if (!isView) {
          if (pPk) {
            for (i = 0; i < nPk; i++) {
              sqlite3VdbeAddOp3(v,OP_Column,iEph,i,iPk + i);
            }
            sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,labelContinue,iPk,nPk);
          } else {
            sqlite3VdbeAddOp2(v,OP_Rowid,iEph,regOldRowid);
            sqlite3VdbeAddOp3(v,OP_NotExists,iDataCur,labelContinue,regOldRowid);
          }
        }
      } else {
        sqlite3VdbeAddOp2(v,OP_RowData,iEph,regKey);
        sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,labelContinue,regKey,0);
      }
    } else {
      sqlite3VdbeAddOp2(v,OP_Rewind,iEph,labelBreak);
      labelContinue = sqlite3VdbeMakeLabel(pParse);
      addrTop = sqlite3VdbeAddOp2(v,OP_Rowid,iEph,regOldRowid);
      sqlite3VdbeAddOp3(v,OP_NotExists,iDataCur,labelContinue,regOldRowid);
    }
  }

  // If the rowid value will change, set register regNewRowid to
  //contain the new value. If the rowid is not being modified,
  //then regNewRowid is the same register as regOldRowid, which is
  //already populated.
  //assert( chngKey || pTrigger || hasFK || regOldRowid==regNewRowid );
  if (chngRowid) {
    //assert( iRowidExpr>=0 );
    if (nChangeFrom == 0) {
      sqlite3ExprCode(pParse,pRowidExpr,regNewRowid);
    } else {
      I64 nOff;
      if (isView) {
        sq_t6 = pTab->nCol;
      } else {
        sq_t6 = 0;
      }
      nOff = sq_t6;
      sqlite3VdbeAddOp3(v,OP_Column,iEph,nOff + iRowidExpr,regNewRowid);
    }
    sqlite3VdbeAddOp1(v,OP_MustBeInt,regNewRowid);
    sqlite3MayAbort(pParse);
  }

  // Compute the old pre-UPDATE content of the row being changed, if that
  //information is needed
  if (chngPk || hasFK || pTrigger) {
    U32 noreg oldmask;
    if (hasFK) {
      sq_t7 = sqlite3FkOldmask(pParse,pTab);
    } else {
      sq_t7 = 0;
    }
    oldmask = sq_t7;
    oldmask |= sqlite3TriggerColmask(pParse,pTrigger,pChanges,0,TRIGGER_BEFORE | TRIGGER_AFTER,pTab,
        onError);
    for (i = 0; i < pTab->nCol; i++) {
      I64 colFlags = pTab->aCol[i].colFlags;
      k = sqlite3TableColumnToStorage(pTab,SqI16(i)) + regOld;
      if (oldmask == 0xffffffff || (i < 32 && (oldmask & ((1 << i) & 0xFFFFFFFF)) != 0) ||
          (colFlags & COLFLAG_PRIMKEY) != 0) {
        sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,i,k);
      } else {
        sqlite3VdbeAddOp2(v,OP_Null,0,k);
      }
    }
    if (chngRowid == 0 && pPk == 0) {
      sqlite3VdbeAddOp2(v,OP_Copy,regOldRowid,regNewRowid);
    }
  }

  // Populate the array of registers beginning at regNew with the new
  //row data. This array is used to check constants, create the new
  //table and index records, and as the values for any new.* references
  //made by triggers.

  //If there are one or more BEFORE triggers, then do not populate the
  //registers associated with columns that are (a) not modified by
  //this UPDATE statement and (b) not accessed by new.* references. The
  //values for registers not modified by the UPDATE must be reloaded from
  //the database after the BEFORE triggers are fired anyway (as the trigger
  //may have modified them). So not loading those that are not going to
  //be used eliminates some redundant opcodes.
  newmask = SqI32(sqlite3TriggerColmask(pParse,pTrigger,pChanges,1,TRIGGER_BEFORE,pTab,onError));
  if (newmask != 0 && (pTab->tabFlags & TF_HasGenerated) != 0) {
    // If a BEFORE trigger reads a generated column via new.*, then we do
    //not know exactly which columns are needed, so load them all
    for (i = 0; i < pTab->nCol; i++) {
      if ((pTab->aCol[i].colFlags & COLFLAG_GENERATED) != 0) {
        if (i < 31) {
          sq_t8 = i;
        } else {
          sq_t8 = 31;
        }
        if ((newmask & 0xFFFFFFFF & ((1 << sq_t8) & 0xFFFFFFFF)) != 0) {
          sq_t9 = 1;
        } else {
          sq_t9 = 0;
        }
      } else {
        sq_t9 = 0;
      }
      if (sq_t9) {
        newmask = -1;
        break;
      }
    }
  }
  for (i = 0,k = regNew; i < pTab->nCol; i++,k++) {
    if (i == pTab->iPKey) {
      sqlite3VdbeAddOp2(v,OP_Null,0,k);
    } else if ((pTab->aCol[i].colFlags & COLFLAG_GENERATED) != 0) {
      if (pTab->aCol[i].colFlags & COLFLAG_VIRTUAL) {
        k--;
      }
    } else {
      j = aXRef[i];
      if (j >= 0) {
        if (nChangeFrom) {
          if (isView) {
            sq_t10 = pTab->nCol;
          } else {
            sq_t10 = nPk;
          }
          nOff = sq_t10;
          //assert( eOnePass==ONEPASS_OFF );
          sqlite3VdbeAddOp3(v,OP_Column,iEph,nOff + j,k);
        } else {
          sqlite3ExprCode(pParse,pChanges->a[j].pExpr,k);
        }
      } else if (0 == (tmask & TRIGGER_BEFORE) || i > 31 ||
          (newmask & 0xFFFFFFFF & ((1 << i) & 0xFFFFFFFF))) {
        // This branch loads the value of a column that will not be changed
        //into a register. This is done if there are no BEFORE triggers, or
        //if there are one or more BEFORE triggers that use this value via
        //a new.* reference in a trigger program.
        sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,i,k);
        bFinishSeek = 0;
      } else {
        sqlite3VdbeAddOp2(v,OP_Null,0,k);
      }
    }
  }
  if (pTab->tabFlags & TF_HasGenerated) {
    sqlite3ComputeGeneratedColumns(pParse,regNew,pTab);
  }

  // Fire any BEFORE UPDATE triggers. This happens before constraints are
  //verified. One could argue that this is wrong.
  if (tmask & TRIGGER_BEFORE) {
    sqlite3TableAffinity(v,pTab,regNew);
    sqlite3CodeRowTrigger(pParse,pTrigger,SQTK_UPDATE,pChanges,TRIGGER_BEFORE,pTab,regOldRowid,
        onError,labelContinue);

    if (!isView) {
      // The row-trigger may have deleted the row being updated. In this
      //case, jump to the next row. No updates or AFTER triggers are
      //required. This behavior - what happens when the row being updated
      //is deleted or renamed by a BEFORE trigger - is left undefined in the
      //documentation.
      if (pPk) {
        sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,labelContinue,regKey,nKey);
      } else {
        sqlite3VdbeAddOp3(v,OP_NotExists,iDataCur,labelContinue,regOldRowid);
      }

      // After-BEFORE-trigger-reload-loop:
      //If it did not delete it, the BEFORE trigger may still have modified
      //some of the columns of the row being updated. Load the values for
      //all columns not modified by the update statement into their registers
      //in case this has happened. Only unmodified columns are reloaded.
      //The values computed for modified columns use the values before the
      //BEFORE trigger runs.  See test case trigger1-18.0 (added 2018-04-26)
      //for an example.
      for (i = 0,k = regNew; i < pTab->nCol; i++,k++) {
        if (pTab->aCol[i].colFlags & COLFLAG_GENERATED) {
          if (pTab->aCol[i].colFlags & COLFLAG_VIRTUAL) {
            k--;
          }
        } else if (aXRef[i] < 0 && i != pTab->iPKey) {
          sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,i,k);
        }
      }
      if (pTab->tabFlags & TF_HasGenerated) {
        sqlite3ComputeGeneratedColumns(pParse,regNew,pTab);
      }
    }
  }

  if (!isView) {
    // Do constraint checks.
    //assert( regOldRowid>0 );
    sqlite3GenerateConstraintChecks(pParse,pTab,aRegIdx,iDataCur,iIdxCur,regNewRowid,regOldRowid,
        chngKey,onError & 0xFF,labelContinue,&bReplace,aXRef,0);

    // If REPLACE conflict handling may have been used, or if the PK of the
    //row is changing, then the GenerateConstraintChecks() above may have
    //moved cursor iDataCur. Reseek it.
    if (bReplace || chngKey) {
      if (pPk) {
        sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,labelContinue,regKey,nKey);
      } else {
        sqlite3VdbeAddOp3(v,OP_NotExists,iDataCur,labelContinue,regOldRowid);
      }
    }

    // Do FK constraint checks.
    if (hasFK) {
      sqlite3FkCheck(pParse,pTab,regOldRowid,0,aXRef,chngKey);
    }

    // Delete the index entries associated with the current record.
    sqlite3GenerateRowIndexDelete(pParse,pTab,iDataCur,iIdxCur,aRegIdx,-1);

    // We must run the OP_FinishSeek opcode to resolve a prior
    //OP_DeferredSeek if there is any possibility that there have been
    //no OP_Column opcodes since the OP_DeferredSeek was issued.  But
    //we want to avoid the OP_FinishSeek if possible, as running it
    //costs CPU cycles.
    if (bFinishSeek) {
      sqlite3VdbeAddOp1(v,OP_FinishSeek,iDataCur);
    }

    // If changing the rowid value, or if there are foreign key constraints
    //to process, delete the old record. Otherwise, add a noop OP_Delete
    //to invoke the pre-update hook.

    //That (regNew==regnewRowid+1) is true is also important for the
    //pre-update hook. If the caller invokes preupdate_new(), the returned
    //value is copied from memory cell (regNewRowid+1+iCol), where iCol
    //is the column index supplied by the user.
    //assert( regNew==regNewRowid+1 );

    if (hasFK > 1 || chngKey) {
      sqlite3VdbeAddOp2(v,OP_Delete,iDataCur,0);
    }

    if (hasFK) {
      sqlite3FkCheck(pParse,pTab,0,regNewRowid,aXRef,chngKey);
    }

    // Insert the new index entries and the new record.
    if (eOnePass == ONEPASS_MULTI) {
      sq_t11 = OPFLAG_SAVEPOSITION;
    } else {
      sq_t11 = 0;
    }
    sqlite3CompleteInsertion(pParse,pTab,iDataCur,iIdxCur,regNewRowid,aRegIdx,
        OPFLAG_ISUPDATE | sq_t11,0,0);

    // Do any ON CASCADE, SET NULL or SET DEFAULT operations required to
    //handle rows (possibly in other tables) that refer via a foreign key
    //to the row just updated.
    if (hasFK) {
      sqlite3FkActions(pParse,pTab,pChanges,regOldRowid,aXRef,chngKey);
    }
  }

  // Increment the row counter
  if (regRowCount) {
    sqlite3VdbeAddOp2(v,OP_AddImm,regRowCount,1);
  }

  if (pTrigger) {
    sqlite3CodeRowTrigger(pParse,pTrigger,SQTK_UPDATE,pChanges,TRIGGER_AFTER,pTab,regOldRowid,
        onError,labelContinue);
  }

  // Repeat the above with the next record to be updated, until
  //all record selected by the WHERE clause have been updated.
  if (eOnePass == ONEPASS_SINGLE) {
    // Nothing to do at end-of-loop for a single-pass
  } else if (eOnePass == ONEPASS_MULTI) {
    sqlite3VdbeResolveLabel(v,labelContinue);
    sqlite3WhereEnd(pWInfo);
  } else {
    sqlite3VdbeResolveLabel(v,labelContinue);
    sqlite3VdbeAddOp2(v,OP_Next,iEph,addrTop);
  }
  sqlite3VdbeResolveLabel(v,labelBreak);

  // Update the sqlite_sequence table by storing the content of the
  //maximum rowid counter values recorded while inserting into
  //autoincrement tables.
  if (pParse->nested == 0 && pParse->pTriggerTab == 0 && pUpsert == 0) {
    sqlite3AutoincrementEnd(pParse);
  }

  //Return the number of rows that were changed, if we are tracking
  //that information.
  if (regRowCount) {
    sqlite3CodeChangeCount(v,regRowCount,"rows updated");
  }

update_cleanup:
  sqlite3DbFree(db,aXRef);  //Also frees aRegIdx[] and aToOpen[]
  sqlite3SrcListDelete(db,pTabList);
  sqlite3ExprListDelete(db,pChanges);
  sqlite3ExprDelete(db,pWhere);

  return;
}
;;

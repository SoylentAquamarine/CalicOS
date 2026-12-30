//delete.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//While a SrcList can in general represent multiple tables and subqueries
//(as in the FROM clause of a SELECT statement) in this case it contains
//the name of a single table, as one might find in an INSERT, DELETE,
//or UPDATE statement.  Look up that table in the symbol table and
//return a pointer.  Set an error message and return NULL if the table
//name is not found or if any other error occurs.
//The following fields are initialized appropriate in pSrc:
//   pSrc->a[0].spTab        Pointer to the Table object
//   pSrc->a[0].u2.pIBIndex  Pointer to the INDEXED BY index, if there is one
CTable *sqlite3SrcListLookup(CParse *pParse, CSrcList *pSrc)
{
  CSrcItem *pItem = pSrc->a;
  CTable *pTab;
  //assert( pItem && pSrc->nSrc>=1 );
  pTab = sqlite3LocateTableItem(pParse,0,pItem);
  if (pItem->pSTab) {
    sqlite3DeleteTable(pParse->db,pItem->pSTab);
  }
  pItem->pSTab = pTab;
  pItem->fg.notCte = 1;
  if (pTab) {
    pTab->nTabRef++;
    if (pItem->fg.isIndexedBy && sqlite3IndexedByLookup(pParse,pItem)) {
      pTab = 0;
    }
  }
  return pTab;
}

// Generate byte-code that will report the number of rows modified
//by a DELETE, INSERT, or UPDATE statement.
U0 sqlite3CodeChangeCount(CVdbe *v, I32 regCounter, U8 *zColName)
{
  sqlite3VdbeAddOp0(v,OP_FkCheck);
  sqlite3VdbeAddOp2(v,OP_ResultRow,regCounter,1);
  sqlite3VdbeSetNumCols(v,1);
  sqlite3VdbeSetColName(v,0,COLNAME_NAME,zColName,SQLITE_STATIC);
}

// Return true if table pTab is read-only.
//A table is read-only if any of the following are true:
//  1) It is a virtual table and no implementation of the xUpdate method
//     has been provided
//  2) A trigger is currently being coded and the table is a virtual table
//     that is SQLITE_VTAB_DIRECTONLY or if PRAGMA trusted_schema=OFF and
//     the table is not SQLITE_VTAB_INNOCUOUS.
//  3) It is a system table (i.e. sqlite_schema), this call is not
//     part of a nested parse and writable_schema pragma has not
//     been specified
//  4) The table is a shadow table, the database connection is in
//     defensive mode, and the current sqlite3_prepare()
//     is for a top-level SQL statement.
I32 vtabIsReadOnly(CParse *pParse, CTable *pTab)
{
  CVTable *sq_t1;
  //assert( IsVirtual(pTab) );
  sq_t1 = NULL;
  if (sq_t1->pMod->pModule->xUpdate == 0) {
    return 1;
  }

  // Within triggers:
  //  *  Do not allow DELETE, INSERT, or UPDATE of SQLITE_VTAB_DIRECTONLY
  //     virtual tables
  //  *  Only allow DELETE, INSERT, or UPDATE of non-SQLITE_VTAB_INNOCUOUS
  //     virtual tables if PRAGMA trusted_schema=ON.
  if ((pParse->pToplevel != 0 || (pParse->prepFlags & SQLITE_PREPARE_FROM_DDL)) &&
      pTab->u.vtab.p->eVtabRisk > ((pParse->db->flags & SQLITE_TrustedSchema) != 0)) {
    sqlite3ErrorMsg(pParse,"unsafe use of virtual table \"%s\"",pTab->zName);
  }
  return 0;
}

I32 tabIsReadOnly(CParse *pParse, CTable *pTab)
{
  I64 sq_t1;
  Csqlite3 *db;
  if (0) {
    return vtabIsReadOnly(pParse,pTab);
  }
  if ((pTab->tabFlags & (TF_Readonly | TF_Shadow)) == 0) {
    return 0;
  }
  db = pParse->db;
  if ((pTab->tabFlags & TF_Readonly) != 0) {
    if (sqlite3WritableSchema(db) == 0 && pParse->nested == 0) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    return sq_t1;
  }
  //assert( pTab->tabFlags & TF_Shadow );
  return sqlite3ReadOnlyShadowTables(db);
}

//Check to make sure the given table is writable.
//If pTab is not writable  ->  generate an error message and return 1.
//If pTab is writable but other errors have occurred -> return 1.
//If pTab is writable and no prior errors -> return 0;
I32 sqlite3IsReadOnly(CParse *pParse, CTable *pTab, CTrigger *pTrigger)
{
  if (tabIsReadOnly(pParse,pTab)) {
    sqlite3ErrorMsg(pParse,"table %s may not be modified",pTab->zName);
    return 1;
  }
  if (pTab->eTabType == 2 && (pTrigger == 0 || (pTrigger->bReturning && pTrigger->pNext == 0))) {
    sqlite3ErrorMsg(pParse,"cannot modify %s because it is a view",pTab->zName);
    return 1;
  }
  return 0;
}

//Evaluate a view and store its result in an ephemeral table.  The
//pWhere argument is an optional WHERE clause that restricts the
//set of rows in the view that are to be added to the ephemeral table.
U0 sqlite3MaterializeView(CParse *pParse, CTable *pView, CExpr *pWhere, CExprList *pOrderBy,
    CExpr *pLimit, I32 iCur)
{
  CSelectDest dest;
  CSelect *pSel;
  CSrcList *pFrom;
  Csqlite3 *db = pParse->db;
  I64 iDb = sqlite3SchemaToIndex(db,pView->pSchema);
  pWhere = sqlite3ExprDup(db,pWhere,0);
  pFrom = sqlite3SrcListAppend(pParse,0,0,0);
  if (pFrom) {
    //assert( pFrom->nSrc==1 );
    pFrom->a[0].zName = sqlite3DbStrDup(db,pView->zName);
    //assert( pFrom->a[0].fg.fixedSchema==0 && pFrom->a[0].fg.isSubquery==0 );
    pFrom->a[0].u4.zDatabase = sqlite3DbStrDup(db,db->aDb[iDb].zDbSName);
    //assert( pFrom->a[0].fg.isUsing==0 );
    //assert( pFrom->a[0].u3.pOn==0 );
  }
  pSel = sqlite3SelectNew(pParse,0,pFrom,pWhere,0,0,pOrderBy,SF_IncludeHidden,pLimit);
  sqlite3SelectDestInit(&dest,SRT_EphemTab,iCur);
  sqlite3Select(pParse,pSel,&dest);
  sqlite3SelectDelete(db,pSel);
}

//Generate code for a DELETE FROM statement.
//    DELETE FROM table_wxyz WHERE a<5 AND b NOT NULL;
//                \________/       \________________/
//                 pTabList              pWhere
U0 sqlite3DeleteFrom(CParse *pParse, CSrcList *pTabList, CExpr *pWhere, CExprList *pOrderBy,
    CExpr *pLimit)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  CVdbe *v;  //The virtual database engine
  CTable *pTab;  //The table from which records will be deleted
  I64 i;  //Loop counter
  CWhereInfo *pWInfo;  //Information about the WHERE clause
  CIndex *pIdx;  //For looping over indices of the table
  I64 iTabCur;  //Cursor number for the table
  I32 iDataCur = 0;  //VDBE cursor for the canonical data source
  I32 iIdxCur = 0;  //Cursor number of the first index
  I64 nIdx;  //Number of indices
  Csqlite3 *db;  //Main database structure
  CAuthContext sContext;  //Authorization context
  CNameContext sNC;  //Name context to resolve expressions in
  I64 iDb;  //Database number
  I64 memCnt = 0;  //Memory cell used for change counting
  I64 rcauth;  //Value returned by authorization callback
  I64 eOnePass;  //ONEPASS_OFF or _SINGLE or _MULTI
  I32 aiCurOnePass[2];  //The write cursors opened by WHERE_ONEPASS
  U8 *aToOpen = 0;  //Open cursor iTabCur+j if aToOpen[j] is true
  CIndex *pPk;  //The PRIMARY KEY index on the table
  I64 iPk = 0;  //First of nPk registers holding PRIMARY KEY value
  I64 nPk = 1;  //Number of columns in the PRIMARY KEY
  I64 iKey;  //Memory cell holding key of row to be deleted
  I64 nKey;  //Number of memory cells in the row key
  I64 iEphCur = 0;  //Ephemeral table holding all primary key values
  I64 iRowSet = 0;  //Register for rowset of rows to delete
  I64 addrBypass = 0;  //Address of jump over the delete logic
  I64 addrLoop = 0;  //Top of the delete loop
  I64 addrEphOpen = 0;  //Instruction to open the Ephemeral table
  I64 bComplex;
  // True if there are triggers or FKs or
  //subqueries in the WHERE clause

  I64 isView;  //True if attempting to delete from a view
  CTrigger *pTrigger;  //List of table triggers, if required

  MemSet(&sContext,0,sizeof(CAuthContext));
  db = pParse->db;
  //assert( db->pParse==pParse );
  if (pParse->nErr) {
    goto delete_from_cleanup;
  }
  //assert( db->mallocFailed==0 );
  //assert( pTabList->nSrc==1 );

  // Locate the table which we want to delete.  This table has to be
  //put in an SrcList structure because some of the subroutines we
  //will be calling are designed to work with multiple tables and expect
  //an SrcList* parameter instead of just a Table* parameter.
  pTab = sqlite3SrcListLookup(pParse,pTabList);
  if (pTab == 0) {
    goto delete_from_cleanup;
  }

  // Figure out if we have any triggers and if the table being
  //deleted from is a view
  pTrigger = sqlite3TriggersExist(pParse,pTab,SQTK_DELETE,0,0);
  isView = pTab->eTabType == 2;

  if (pTrigger || sqlite3FkRequired(pParse,pTab,0,0)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  bComplex = sq_t1;

  // If pTab is really a view, make sure it has been initialized.
  if (sqlite3ViewGetColumnNames(pParse,pTab)) {
    goto delete_from_cleanup;
  }

  if (sqlite3IsReadOnly(pParse,pTab,pTrigger)) {
    goto delete_from_cleanup;
  }
  iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
  //assert( iDb<db->nDb );
  rcauth = 0;
  //assert( rcauth==SQLITE_OK || rcauth==SQLITE_DENY || rcauth==SQLITE_IGNORE );
  if (rcauth == SQLITE_DENY) {
    goto delete_from_cleanup;
  }
  //assert(!isView || pTrigger);

  // Assign cursor numbers to the table and all its indices.
  //assert( pTabList->nSrc==1 );
  iTabCur = SqI32(pTabList->a[0].iCursor = pParse->nTab++);
  for (nIdx = 0,pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext,nIdx++) {
    pParse->nTab++;
  }

  // Start the view context
  if (isView) {
  }

  // Begin generating code.
  v = sqlite3GetVdbe(pParse);
  if (v == 0) {
    goto delete_from_cleanup;
  }
  if (pParse->nested == 0) {
    sqlite3VdbeCountChanges(v);
  }
  sqlite3BeginWriteOperation(pParse,bComplex,iDb);

  // If we are trying to delete from a view, realize that view into
  //an ephemeral table.
  if (isView) {
    sqlite3MaterializeView(pParse,pTab,pWhere,pOrderBy,pLimit,iTabCur);
    iIdxCur = iTabCur;
    iDataCur = iIdxCur;
    pOrderBy = 0;
    pLimit = 0;
  }

  // Resolve the column names in the WHERE clause.
  MemSet(&sNC,0,sizeof(CNameContext));
  sNC.pParse = pParse;
  sNC.pSrcList = pTabList;
  if (sqlite3ResolveExprNames(&sNC,pWhere)) {
    goto delete_from_cleanup;
  }

  // Initialize the counter of the number of rows deleted, if
  //we are counting rows.
  if ((db->flags & SQLITE_CountRows) != 0 && !pParse->nested && !pParse->pTriggerTab &&
      !pParse->bReturning) {
    memCnt = SqI32(++pParse->nMem);
    sqlite3VdbeAddOp2(v,OP_Integer,0,memCnt);
  }

  // Special case: A DELETE without a WHERE clause deletes everything.
  //It is easier just to erase the whole table. Prior to version 3.6.5,
  //this optimization caused the row change count (the value returned by
  //API function sqlite3_count_changes) to be set incorrectly.

  //The "rcauth==SQLITE_OK" terms is the
  //IMPLEMENTATION-OF: R-17228-37124 If the action code is SQLITE_DELETE and
  //the callback returns SQLITE_IGNORE then the DELETE operation proceeds but
  //the truncate optimization is disabled and all rows are deleted
  //individually.
  if (rcauth == SQLITE_OK && pWhere == 0 && !bComplex && !0) {
    //assert( !isView );
    if ((pTab->tabFlags & 128) == 0) {
      if (memCnt) {
        sq_t2 = memCnt;
      } else {
        sq_t2 = -1;
      }
      sqlite3VdbeAddOp4(v,OP_Clear,SqI32(pTab->tnum),iDb,sq_t2,pTab->zName,P4_STATIC);
    }
    for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
      //assert( pIdx->pSchema==pTab->pSchema );
      if (pIdx->idxType == 2 && !((pTab->tabFlags & 128) == 0)) {
        if (memCnt) {
          sq_t3 = memCnt;
        } else {
          sq_t3 = -1;
        }
        sqlite3VdbeAddOp3(v,OP_Clear,SqI32(pIdx->tnum),iDb,sq_t3);
      } else {
        sqlite3VdbeAddOp2(v,OP_Clear,SqI32(pIdx->tnum),iDb);
      }
    }
  } else {
    // SQLITE_OMIT_TRUNCATE_OPTIMIZATION
    U16 noreg wcf = WHERE_ONEPASS_DESIRED | WHERE_DUPLICATES_OK;
    if (sNC.ncFlags & NC_Subquery) {
      bComplex = 1;
    }
    if (bComplex) {
      sq_t4 = 0;
    } else {
      sq_t4 = WHERE_ONEPASS_MULTIROW;
    }
    wcf |= sq_t4;
    if ((pTab->tabFlags & 128) == 0) {
      // For a rowid table, initialize the RowSet to an empty set
      pPk = 0;
      //assert( nPk==1 );
      iRowSet = SqI32(++pParse->nMem);
      sqlite3VdbeAddOp2(v,OP_Null,0,iRowSet);
    } else {
      // For a WITHOUT ROWID table, create an ephemeral table used to
      //hold all primary keys for rows to be deleted.
      pPk = sqlite3PrimaryKeyIndex(pTab);
      //assert( pPk!=0 );
      nPk = SqI16(pPk->nKeyCol);
      iPk = pParse->nMem + 1;
      pParse->nMem += nPk;
      iEphCur = pParse->nTab++;
      addrEphOpen = sqlite3VdbeAddOp2(v,OP_OpenEphemeral,iEphCur,nPk);
      sqlite3VdbeSetP4KeyInfo(pParse,pPk);
    }

    // Construct a query to find the rowid or primary key for every row
    //to be deleted, based on the WHERE clause. Set variable eOnePass
    //to indicate the strategy used to implement this delete:

    // ONEPASS_OFF:    Two-pass approach - use a FIFO for rowids/PK values.
    // ONEPASS_SINGLE: One-pass approach - at most one row deleted.
    // ONEPASS_MULTI:  One-pass approach - any number of rows may be deleted.
    pWInfo = sqlite3WhereBegin(pParse,pTabList,pWhere,0,0,0,wcf,iTabCur + 1);
    if (pWInfo == 0) {
      goto delete_from_cleanup;
    }
    eOnePass = sqlite3WhereOkOnePass(pWInfo,aiCurOnePass);
    //assert( IsVirtual(pTab)==0 || eOnePass!=ONEPASS_MULTI );
    //assert( IsVirtual(pTab) || bComplex || eOnePass!=ONEPASS_OFF
    //            || OptimizationDisabled(db, SQLITE_OnePass) );
    if (eOnePass != ONEPASS_SINGLE) {
      sqlite3MultiWrite(pParse);
    }
    if (sqlite3WhereUsesDeferredSeek(pWInfo)) {
      sqlite3VdbeAddOp1(v,OP_FinishSeek,iTabCur);
    }

    // Keep track of the number of rows to be deleted
    if (memCnt) {
      sqlite3VdbeAddOp2(v,OP_AddImm,memCnt,1);
    }

    // Extract the rowid or primary key for the current row
    if (pPk) {
      for (i = 0; i < nPk; i++) {
        //assert( pPk->aiColumn[i]>=0 );
        sqlite3ExprCodeGetColumnOfTable(v,pTab,iTabCur,pPk->aiColumn[i],iPk + i);
      }
      iKey = iPk;
    } else {
      iKey = SqI32(++pParse->nMem);
      sqlite3ExprCodeGetColumnOfTable(v,pTab,iTabCur,-1,iKey);
    }

    if (eOnePass != ONEPASS_OFF) {
      // For ONEPASS, no need to store the rowid/primary-key. There is only
      //one, so just keep it in its register(s) and fall through to the
      //delete code.
      nKey = nPk;  //OP_Found will use an unpacked key
      aToOpen = sqlite3DbMallocRawNN(db,nIdx + 2);
      if (aToOpen == 0) {
        sqlite3WhereEnd(pWInfo);
        goto delete_from_cleanup;
      }
      MemSet(aToOpen,1,nIdx + 1);
      aToOpen[nIdx + 1] = 0;
      if (aiCurOnePass[0] >= 0) {
        aToOpen[aiCurOnePass[0] - iTabCur] = 0;
      }
      if (aiCurOnePass[1] >= 0) {
        aToOpen[aiCurOnePass[1] - iTabCur] = 0;
      }
      if (addrEphOpen) {
        sqlite3VdbeChangeToNoop(v,addrEphOpen);
      }
      addrBypass = sqlite3VdbeMakeLabel(pParse);
    } else {
      if (pPk) {
        // Add the PK key for this row to the temporary table
        iKey = SqI32(++pParse->nMem);
        nKey = 0;  //Zero tells OP_Found to use a composite key
        sqlite3VdbeAddOp4(v,OP_MakeRecord,iPk,nPk,iKey,sqlite3IndexAffinityStr(pParse->db,pPk),nPk);
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iEphCur,iKey,iPk,nPk);
      } else {
        // Add the rowid of the row to be deleted to the RowSet
        nKey = 1;  //OP_DeferredSeek always uses a single rowid
        sqlite3VdbeAddOp2(v,OP_RowSetAdd,iRowSet,iKey);
      }
      sqlite3WhereEnd(pWInfo);
    }

    // Unless this is a view, open cursors for the table we are
    //deleting from and all its indices. If this is a view, then the
    //only effect this statement has is to fire the INSTEAD OF
    //triggers.
    if (!isView) {
      I64 iAddrOnce = 0;
      if (eOnePass == ONEPASS_MULTI) {
        iAddrOnce = sqlite3VdbeAddOp0(v,OP_Once);
      }
      sqlite3OpenTableAndIndices(pParse,pTab,OP_OpenWrite,OPFLAG_FORDELETE,iTabCur,aToOpen,
          &iDataCur,&iIdxCur);
      //assert( pPk || IsVirtual(pTab) || iDataCur==iTabCur );
      //assert( pPk || IsVirtual(pTab) || iIdxCur==iDataCur+1 );
      if (eOnePass == ONEPASS_MULTI) {
        sqlite3VdbeJumpHereOrPopInst(v,iAddrOnce);
      }
    }

    // Set up a loop over the rowids/primary-keys that were found in the
    //where-clause loop above.
    if (eOnePass != ONEPASS_OFF) {
      //assert( nKey==nPk );  //OP_Found will use an unpacked key
      if (!0 && aToOpen[iDataCur - iTabCur]) {
        //assert( pPk!=0 || IsView(pTab) );
        sqlite3VdbeAddOp4Int(v,OP_NotFound,iDataCur,addrBypass,iKey,nKey);
      }
    } else if (pPk) {
      addrLoop = sqlite3VdbeAddOp1(v,OP_Rewind,iEphCur);
      if (0) {
        sqlite3VdbeAddOp3(v,OP_Column,iEphCur,0,iKey);
      } else {
        sqlite3VdbeAddOp2(v,OP_RowData,iEphCur,iKey);
      }
      //assert( nKey==0 );  //OP_Found will use a composite key
    } else {
      addrLoop = sqlite3VdbeAddOp3(v,OP_RowSetRead,iRowSet,0,iKey);
      //assert( nKey==1 );
    }

    // Delete the row

    {
      I64 count = pParse->nested == 0;  //True to count changes
      sqlite3GenerateRowDelete(pParse,pTab,pTrigger,iDataCur,iIdxCur,iKey,nKey,count & 0xFF,
          OE_Default,eOnePass & 0xFF,aiCurOnePass[1]);
    }

    // End of the loop over all rowids/primary-keys.
    if (eOnePass != ONEPASS_OFF) {
      sqlite3VdbeResolveLabel(v,addrBypass);
      sqlite3WhereEnd(pWInfo);
    } else if (pPk) {
      sqlite3VdbeAddOp2(v,OP_Next,iEphCur,addrLoop + 1);
      sqlite3VdbeJumpHere(v,addrLoop);
    } else {
      sqlite3VdbeGoto(v,addrLoop);
      sqlite3VdbeJumpHere(v,addrLoop);
    }
  }  //End non-truncate path

  // Update the sqlite_sequence table by storing the content of the
  //maximum rowid counter values recorded while inserting into
  //autoincrement tables.
  if (pParse->nested == 0 && pParse->pTriggerTab == 0) {
    sqlite3AutoincrementEnd(pParse);
  }

  // Return the number of rows that were deleted. If this routine is
  //generating code because of a call to sqlite3NestedParse(), do not
  //invoke the callback function.
  if (memCnt) {
    sqlite3CodeChangeCount(v,memCnt,"rows deleted");
  }

delete_from_cleanup:
  sqlite3SrcListDelete(db,pTabList);
  sqlite3ExprDelete(db,pWhere);

  if (aToOpen) {
    sqlite3DbNNFreeNN(db,aToOpen);
  }
  return;
}

//This routine generates VDBE code that causes a single row of a
//single table to be deleted.  Both the original table entry and
//all indices are removed.
//Preconditions:
//  1.  iDataCur is an open cursor on the btree that is the canonical data
//      store for the table.  (This will be either the table itself,
//      in the case of a rowid table, or the PRIMARY KEY index in the case
//      of a WITHOUT ROWID table.)
//  2.  Read/write cursors for all indices of pTab must be open as
//      cursor number iIdxCur+i for the i-th index.
//  3.  The primary key for the row to be deleted must be stored in a
//      sequence of nPk memory cells starting at iPk.  If nPk==0 that means
//      that a search record formed from OP_MakeRecord is contained in the
//      single memory location iPk.
//eMode:
//  Parameter eMode may be passed either ONEPASS_OFF (0), ONEPASS_SINGLE, or
//  ONEPASS_MULTI.  If eMode is not ONEPASS_OFF, then the cursor
//  iDataCur already points to the row to delete. If eMode is ONEPASS_OFF
//  then this function must seek iDataCur to the entry identified by iPk
//  and nPk before reading from it.
//  If eMode is ONEPASS_MULTI, then this call is being made as part
//  of a ONEPASS delete that affects multiple rows. In this case, if
//  iIdxNoSeek is a valid cursor number (>=0) and is not the same as
//  iDataCur, then its position should be preserved following the delete
//  operation. Or, if iIdxNoSeek is not a valid cursor number, the
//  position of iDataCur should be preserved instead.
//iIdxNoSeek:
//  If iIdxNoSeek is a valid cursor number (>=0) not equal to iDataCur,
//  then it identifies an index cursor (from within array of cursors
//  starting at iIdxCur) that already points to the index entry to be deleted.
//  Except, this optimization is disabled if there are BEFORE triggers since
//  the trigger body might have moved the cursor.
U0 sqlite3GenerateRowDelete(CParse *pParse, CTable *pTab, CTrigger *pTrigger, I32 iDataCur,
    I32 iIdxCur, I32 iPk, I16 nPk, U8 count, U8 onconf, U8 eMode, I32 iIdxNoSeek)
{
  I64 sq_t1;
  I64 sq_t2;
  CVdbe *v = pParse->pVdbe;  //Vdbe
  I64 iOld = 0;  //First register in OLD.* array
  I64 iLabel;  //Label resolved to end of generated code
  I64 opSeek;  //Seek opcode

  // Vdbe is guaranteed to have been allocated by this stage.
  //assert( v );

  // Seek cursor iCur to the row to delete. If this row no longer exists
  //(this can happen if a trigger program has already deleted it), do
  //not attempt to delete it or fire any DELETE triggers.
  iLabel = sqlite3VdbeMakeLabel(pParse);
  if ((pTab->tabFlags & 128) == 0) {
    sq_t1 = OP_NotExists;
  } else {
    sq_t1 = OP_NotFound;
  }
  opSeek = sq_t1;
  if (eMode == ONEPASS_OFF) {
    sqlite3VdbeAddOp4Int(v,opSeek,iDataCur,iLabel,iPk,nPk);
  }

  // If there are any triggers to fire, allocate a range of registers to
  //use for the old.* references in the triggers.
  if (sqlite3FkRequired(pParse,pTab,0,0) || pTrigger) {
    U32 noreg mask;  //Mask of OLD.* columns in use
    I64 iCol;  //Iterator used while populating OLD.*
    I64 addrStart;  //Start of BEFORE trigger programs

    // TODO: Could use temporary registers here. Also could attempt to
    //avoid copying the contents of the rowid register.
    mask = sqlite3TriggerColmask(pParse,pTrigger,0,0,TRIGGER_BEFORE | TRIGGER_AFTER,pTab,onconf);
    mask |= sqlite3FkOldmask(pParse,pTab);
    iOld = pParse->nMem + 1;
    pParse->nMem += 1 + pTab->nCol;

    // Populate the OLD.* pseudo-table register array. These values will be
    //used by any BEFORE and AFTER triggers that exist.
    sqlite3VdbeAddOp2(v,OP_Copy,iPk,iOld);
    for (iCol = 0; iCol < pTab->nCol; iCol++) {
      if (mask == 0xffffffff || (iCol <= 31 && (mask & ((1 << iCol) & 0xFFFFFFFF)) != 0)) {
        I64 kk = sqlite3TableColumnToStorage(pTab,SqI16(iCol));
        sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,iCol,iOld + kk + 1);
      }
    }

    // Invoke BEFORE DELETE trigger programs.
    addrStart = sqlite3VdbeCurrentAddr(v);
    sqlite3CodeRowTrigger(pParse,pTrigger,SQTK_DELETE,0,TRIGGER_BEFORE,pTab,iOld,onconf,iLabel);

    // If any BEFORE triggers were coded, then seek the cursor to the
    //row to be deleted again. It may be that the BEFORE triggers moved
    //the cursor or already deleted the row that the cursor was
    //pointing to.

    //Also disable the iIdxNoSeek optimization since the BEFORE trigger
    //may have moved that cursor.
    if (addrStart < sqlite3VdbeCurrentAddr(v)) {
      sqlite3VdbeAddOp4Int(v,opSeek,iDataCur,iLabel,iPk,nPk);
      iIdxNoSeek = -1;
    }

    // Do FK processing. This call checks that any FK constraints that
    //refer to this table (i.e. constraints attached to other tables)
    //are not violated by deleting this row.
    sqlite3FkCheck(pParse,pTab,iOld,0,0,0);
  }

  // Delete the index and table entries. Skip this step if pTab is really
  //a view (in which case the only effect of the DELETE statement is to
  //fire the INSTEAD OF triggers).

  //If variable 'count' is non-zero, then this OP_Delete instruction should
  //invoke the update-hook. The pre-update-hook, on the other hand should
  //be invoked unless table pTab is a system table. The difference is that
  //the update-hook is not invoked for rows removed by REPLACE, but the
  //pre-update-hook is.
  if (!(pTab->eTabType == 2)) {
    U8 noreg p5 = 0;
    sqlite3GenerateRowIndexDelete(pParse,pTab,iDataCur,iIdxCur,0,iIdxNoSeek);
    if (count) {
      sq_t2 = OPFLAG_NCHANGE;
    } else {
      sq_t2 = 0;
    }
    sqlite3VdbeAddOp2(v,OP_Delete,iDataCur,sq_t2);
    if (pParse->nested == 0 || 0 == sqlite3_stricmp(pTab->zName,"sqlite_stat1")) {
      sqlite3VdbeAppendP4(v,pTab(U8 *),P4_TABLE);
    }
    if (eMode != ONEPASS_OFF) {
      sqlite3VdbeChangeP5(v,OPFLAG_AUXDELETE);
    }
    if (iIdxNoSeek >= 0 && iIdxNoSeek != iDataCur) {
      sqlite3VdbeAddOp1(v,OP_Delete,iIdxNoSeek);
    }
    if (eMode == ONEPASS_MULTI) {
      p5 |= OPFLAG_SAVEPOSITION;
    }
    sqlite3VdbeChangeP5(v,p5);
  }

  // Do any ON CASCADE, SET NULL or SET DEFAULT operations required to
  //handle rows (possibly in other tables) that refer via a foreign key
  //to the row just deleted.
  sqlite3FkActions(pParse,pTab,0,iOld,0,0);

  // Invoke AFTER DELETE trigger programs.
  if (pTrigger) {
    sqlite3CodeRowTrigger(pParse,pTrigger,SQTK_DELETE,0,TRIGGER_AFTER,pTab,iOld,onconf,iLabel);
  }

  // Jump here if the row had already been deleted before any BEFORE
  //trigger programs were invoked. Or if a trigger program throws a
  //RAISE(IGNORE) exception.
  sqlite3VdbeResolveLabel(v,iLabel);
}

//This routine generates VDBE code that causes the deletion of all
//index entries associated with a single row of a single table, pTab
//Preconditions:
//  1.  A read/write cursor "iDataCur" must be open on the canonical storage
//      btree for the table pTab.  (This will be either the table itself
//      for rowid tables or to the primary key index for WITHOUT ROWID
//      tables.)
//  2.  Read/write cursors for all indices of pTab must be open as
//      cursor number iIdxCur+i for the i-th index.  (The pTab->pIndex
//      index is the 0-th index.)
//  3.  The "iDataCur" cursor must be already be positioned on the row
//      that is to be deleted.
U0 sqlite3GenerateRowIndexDelete(CParse *pParse, CTable *pTab, I32 iDataCur, I32 iIdxCur,
    I32 *aRegIdx, I32 iIdxNoSeek)
{
  I64 sq_t1;
  I64 i;  //Index loop counter
  I64 r1 = -1;  //Register holding an index key
  I32 iPartIdxLabel;  //Jump destination for skipping partial index entries
  CIndex *pIdx;  //Current index
  CIndex *pPrior = 0;  //Prior index
  CVdbe *v;  //The prepared statement under construction
  CIndex *pPk;  //PRIMARY KEY index, or NULL for rowid tables

  v = pParse->pVdbe;
  if ((pTab->tabFlags & 128) == 0) {
    pPk = 0;
  } else {
    pPk = sqlite3PrimaryKeyIndex(pTab);
  }
  for (i = 0,pIdx = pTab->pIndex; pIdx; i++,pIdx = pIdx->pNext) {
    I64 p3 = 0;
    //assert( iIdxCur+i!=iDataCur || pPk==pIdx );
    if (aRegIdx != 0 && aRegIdx[i] == 0) {
      continue;
    }
    if (pIdx == pPk) {
      continue;
    }
    if (iIdxCur + i == iIdxNoSeek) {
      continue;
    }
    r1 = sqlite3GenerateIndexKey(pParse,pIdx,iDataCur,0,1,&iPartIdxLabel,pPrior,r1);
    if (pIdx->bHasExpr && aRegIdx) {
      p3 = aRegIdx[i];
    }
    sqlite3VdbeAddOp3(v,OP_IdxDelete,iIdxCur + i,r1,p3);
    sqlite3VdbeChangeP4(v,-1,pIdx(U8 *),P4_INDEX);
    if (pIdx->uniqNotNull) {
      sq_t1 = pIdx->nKeyCol;
    } else {
      sq_t1 = pIdx->nColumn;
    }
    sqlite3VdbeChangeP5(v,sq_t1);
    sqlite3ResolvePartIdxLabel(pParse,iPartIdxLabel);
    pPrior = pIdx;
  }
}

//Generate code that will assemble an index key and stores it in register
//regOut.  The key with be for index pIdx which is an index on pTab.
//iCur is the index of a cursor open on the pTab table and pointing to
//the entry that needs indexing.  If pTab is a WITHOUT ROWID table, then
//iCur must be the cursor of the PRIMARY KEY index.
//Return a register number which is the first in a block of
//registers that holds the elements of the index key.  The
//block of registers has already been deallocated by the time
//this routine returns.
//If *piPartIdxLabel is not NULL, fill it in with a label and jump
//to that label if pIdx is a partial index that should be skipped.
//The label should be resolved using sqlite3ResolvePartIdxLabel().
//A partial index should be skipped if its WHERE clause evaluates
//to false or null.  If pIdx is not a partial index, *piPartIdxLabel
//will be set to zero which is an empty label that is ignored by
//sqlite3ResolvePartIdxLabel().
//The pPrior and regPrior parameters are used to implement a cache to
//avoid unnecessary register loads.  If pPrior is not NULL, then it is
//a pointer to a different index for which an index key has just been
//computed into register regPrior.  If the current pIdx index is generating
//its key into the same sequence of registers and if pPrior and pIdx share
//a column in common, then the register corresponding to that column already
//holds the correct value and the loading of that register is skipped.
//This optimization is helpful when doing a DELETE or an INTEGRITY_CHECK
//on a table with multiple indices, and especially with the ROWID or
//PRIMARY KEY columns of the index.
I32 sqlite3GenerateIndexKey(CParse *pParse, CIndex *pIdx, I32 iDataCur, I32 regOut, I32 prefixOnly,
    I32 *piPartIdxLabel, CIndex *pPrior, I32 regPrior)
{
  CVdbe *v = pParse->pVdbe;
  I64 j;
  I64 regBase;
  I64 nCol;

  if (piPartIdxLabel) {
    if (pIdx->pPartIdxWhere) {
      *piPartIdxLabel = sqlite3VdbeMakeLabel(pParse);
      pParse->iSelfTab = iDataCur + 1;
      sqlite3ExprIfFalseDup(pParse,pIdx->pPartIdxWhere,*piPartIdxLabel,SQLITE_JUMPIFNULL);
      pParse->iSelfTab = 0;
      pPrior = 0;
      // Ticket a9efb42811fa41ee 2019-11-02;
      //pPartIdxWhere may have corrupted regPrior registers
    } else {
      *piPartIdxLabel = 0;
    }
  }
  if (prefixOnly && pIdx->uniqNotNull) {
    nCol = pIdx->nKeyCol;
  } else {
    nCol = pIdx->nColumn;
  }
  regBase = sqlite3GetTempRange(pParse,nCol);
  if (pPrior && (regBase != regPrior || pPrior->pPartIdxWhere)) {
    pPrior = 0;
  }
  for (j = 0; j < nCol; j++) {
    I64 iTabCol;
    if (pPrior && pPrior->aiColumn[j] == pIdx->aiColumn[j] && pPrior->aiColumn[j] != XN_EXPR) {
      // This column was already computed by the previous index
      continue;
    }
    sqlite3ExprCodeLoadIndexColumn(pParse,pIdx,iDataCur,j,regBase + j);
    if ((iTabCol = pIdx->aiColumn[j]) >= 0 &&
        (pIdx->pTable->aCol[iTabCol].colFlags & COLFLAG_VIRTUAL) == 0) {
      // If the column affinity is REAL but the number is an integer, then it
      //might be stored in the table as an integer (using a compact
      //representation) then converted to REAL by an OP_RealAffinity opcode.
      //But we are getting ready to store this value back into an index, where
      //it should be converted by to INTEGER again.  So omit the
      //OP_RealAffinity opcode if it is present
      sqlite3VdbeDeletePriorOpcode(v,OP_RealAffinity);
    }
  }
  if (regOut) {
    sqlite3VdbeAddOp3(v,OP_MakeRecord,regBase,nCol,regOut);
  }
  sqlite3ReleaseTempRange(pParse,regBase,nCol);
  return regBase;
}

//If a prior call to sqlite3GenerateIndexKey() generated a jump-over label
//because it was a partial index, then this routine should be called to
//resolve that label.
U0 sqlite3ResolvePartIdxLabel(CParse *pParse, I32 iLabel)
{
  if (iLabel) {
    sqlite3VdbeResolveLabel(pParse->pVdbe,iLabel);
  }
}
;;

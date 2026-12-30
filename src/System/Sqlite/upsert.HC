//upsert.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Free a list of Upsert objects
U0 upsertDelete(Csqlite3 *db, CUpsert *p)
{
  do {
    CUpsert *pNext = p->pNextUpsert;
    sqlite3ExprListDelete(db,p->pUpsertTarget);
    sqlite3ExprDelete(db,p->pUpsertTargetWhere);
    sqlite3ExprListDelete(db,p->pUpsertSet);
    sqlite3ExprDelete(db,p->pUpsertWhere);
    sqlite3DbFree(db,p->pToFree);
    sqlite3DbFree(db,p);
    p = pNext;
  } while (p);
}

U0 sqlite3UpsertDelete(Csqlite3 *db, CUpsert *p)
{
  if (p) {
    upsertDelete(db,p);
  }
}

//Duplicate an Upsert object.
CUpsert *sqlite3UpsertDup(Csqlite3 *db, CUpsert *p)
{
  if (p == 0) {
    return 0;
  }
  return sqlite3UpsertNew(db,sqlite3ExprListDup(db,p->pUpsertTarget,0),sqlite3ExprDup(db,
      p->pUpsertTargetWhere,0),sqlite3ExprListDup(db,p->pUpsertSet,0),sqlite3ExprDup(db,
          p->pUpsertWhere,0),sqlite3UpsertDup(db,p->pNextUpsert));
}

//Create a new Upsert object.
CUpsert *sqlite3UpsertNew(Csqlite3 *db, CExprList *pTarget, CExpr *pTargetWhere, CExprList *pSet,
    CExpr *pWhere, CUpsert *pNext)
{
  CUpsert *pNew;
  pNew = sqlite3DbMallocZero(db,sizeof(CUpsert));
  if (pNew == 0) {
    sqlite3ExprListDelete(db,pTarget);
    sqlite3ExprDelete(db,pTargetWhere);
    sqlite3ExprListDelete(db,pSet);
    sqlite3ExprDelete(db,pWhere);
    sqlite3UpsertDelete(db,pNext);
    return 0;
  } else {
    pNew->pUpsertTarget = pTarget;
    pNew->pUpsertTargetWhere = pTargetWhere;
    pNew->pUpsertSet = pSet;
    pNew->pUpsertWhere = pWhere;
    pNew->isDoUpdate = pSet != 0;
    pNew->pNextUpsert = pNext;
  }
  return pNew;
}

//Return an expression for column ii of index pIdx, using sCol[2] as
//scratch space.
CExpr *upsertIdxColExpr(CIndex *pIdx, I32 ii, CExpr *sCol)
{
  CExpr *pExpr;
  sCol[0].u.zToken = pIdx->azColl[ii];
  if (pIdx->aiColumn[ii] == XN_EXPR) {
    //assert( pIdx->aColExpr!=0 );
    //assert( pIdx->aColExpr->nExpr>ii );
    //assert( pIdx->bHasExpr );
    pExpr = pIdx->aColExpr->a[ii].pExpr;
    if (pExpr->op != SQTK_COLLATE) {
      sCol[0].pLeft = pExpr;
      pExpr = &sCol[0];
    }
  } else {
    sCol[0].pLeft = &sCol[1];
    sCol[1].iColumn = pIdx->aiColumn[ii];
    pExpr = &sCol[0];
  }
  return pExpr;
}

//Analyze the ON CONFLICT clause described by pUpsert.  Resolve all
//symbols in the conflict-target.
//Return SQLITE_OK if everything works, or an error code is something
//is wrong.
I32 sqlite3UpsertAnalyzeTarget(CParse *pParse, CSrcList *pTabList, CUpsert *pUpsert, CUpsert *pAll)
{
  U64 sq_t1;
  CTable *pTab;  //That table into which we are inserting
  I64 rc;  //Result code
  I64 iCursor;  //Cursor used by pTab
  CIndex *pIdx;  //One of the indexes of pTab
  CExprList *pTarget;  //The conflict-target clause
  CExpr *pTerm;  //One term of the conflict-target clause
  CNameContext sNC;  //Context for resolving symbolic names
  CExpr sCol[2];  //Index column converted into an Expr
  I64 nClause = 0;  //Counter of ON CONFLICT clauses

  //assert( pTabList->nSrc==1 );
  //assert( pTabList->a[0].pSTab!=0 );
  //assert( pUpsert!=0 );
  //assert( pUpsert->pUpsertTarget!=0 );

  // Resolve all symbolic names in the conflict-target clause, which
  //includes both the list of columns and the optional partial-index
  //WHERE clause.
  MemSet(&sNC,0,sizeof(CNameContext));
  sNC.pParse = pParse;
  sNC.pSrcList = pTabList;
  for (; pUpsert && pUpsert->pUpsertTarget; pUpsert = pUpsert->pNextUpsert,nClause++) {
    rc = sqlite3ResolveExprListNames(&sNC,pUpsert->pUpsertTarget);
    if (rc) {
      return rc;
    }
    rc = sqlite3ResolveExprNames(&sNC,pUpsert->pUpsertTargetWhere);
    if (rc) {
      return rc;
    }

    // Check to see if the conflict target matches the rowid.
    pTab = pTabList->a[0].pSTab;
    pTarget = pUpsert->pUpsertTarget;
    iCursor = pTabList->a[0].iCursor;
    if ((pTab->tabFlags & 128) == 0 && pTarget->nExpr == 1 &&
        (pTerm = pTarget->a[0].pExpr)->op == SQTK_COLUMN && pTerm->iColumn == XN_ROWID) {
      // The conflict-target is the rowid of the primary table
      //assert( pUpsert->pUpsertIdx==0 );
      continue;
    }

    // Initialize sCol[0..1] to be an expression parse tree for a
    //single column of an index.  The sCol[0] node will be the TK_COLLATE
    //operator and sCol[1] will be the TK_COLUMN operator.  Code below
    //will populate the specific collation and column number values
    //prior to comparing against the conflict-target expression.
    MemSet(sCol,0,2*sizeof(CExpr));
    sCol[0].op = SQTK_COLLATE;
    sCol[0].pLeft = &sCol[1];
    sCol[1].op = SQTK_COLUMN;
    sCol[1].iTable = pTabList->a[0].iCursor;

    // Check for matches against other indexes
    for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
      I64 ii;
      I64 jj;
      I64 nn;
      U64 mTarget = 0;  //Target terms matched by some index column
      if (!(pIdx->onError != 0)) {
        continue;
      }
      if (pTarget->nExpr != (pIdx->nKeyCol | 0)) {
        continue;
      }
      if (pIdx->pPartIdxWhere) {
        if (pUpsert->pUpsertTargetWhere == 0) {
          continue;
        }
        if (sqlite3ExprCompare(pParse,pUpsert->pUpsertTargetWhere,pIdx->pPartIdxWhere,
            iCursor) != 0) {
          continue;
        }
      }
      nn = pIdx->nKeyCol;
      for (ii = 0; ii < nn; ii++) {
        CExpr *pExpr = upsertIdxColExpr(pIdx,ii,sCol);
        U64 mCol = 0;  //Target terms matched by index column ii
        I64 bHit = 0;  //Index column matches some target term
        for (jj = 0; jj < nn; jj++) {
          if (sqlite3ExprCompare(0,pTarget->a[jj].pExpr,pExpr,iCursor) < 2) {
            // Column ii of the index matches column jj of target
            bHit = 1;
            if (jj < SqI32(8*8)) {
              mCol |= 1 << jj;
            }
          }
        }
        if (!bHit) {
          // The target contains no match for column ii of the index
          break;
        }
        mTarget |= mCol;
      }
      if (ii < nn) {
        // Column ii of the index did not match any term of the conflict target.
        //Continue the search with the next index.
        continue;
      }
      if (nn < SqI32(8*8)) {
        sq_t1 = (1 << nn) - 1;
      } else {
        sq_t1 = ALLBITS;
      }
      if (mTarget != sq_t1) {
        // Every column of the index matches a term of the conflict target,
        //but some term of the target matches no column of the index.  This
        //can happen if the index contains the same column twice, as in
        //UNIQUE(b,b) versus a conflict target of (b,c).  Not a match.
        //Only the first BMS terms of the target are checked this way.
        //Any remaining terms are checked by the loop below.
        continue;
      }
      if (nn > SqI32(8*8)) {
        // If there are more than BMS terms in the index/target, then check
        //that all target terms that were not checked by the mTarget mask
        //above really do map to an index term.
        for (jj = SqI32(8*8); jj < nn; jj++) {
          CExpr *pTargetExpr = pTarget->a[jj].pExpr;
          for (ii = 0; ii < nn; ii++) {
            pExpr = upsertIdxColExpr(pIdx,ii,sCol);
            if (sqlite3ExprCompare(0,pTargetExpr,pExpr,iCursor) < 2) {
              break;
            }
          }
          if (ii == nn) {
            break;
          }
        }
        if (jj < nn) {
          continue;
        }
      }

      pUpsert->pUpsertIdx = pIdx;
      if (sqlite3UpsertOfIndex(pAll,pIdx) != pUpsert) {
        // Really this should be an error.  The isDup ON CONFLICT clause will
        //never fire.  But this problem was not discovered until three years
        //after multi-CONFLICT upsert was added, and so we silently ignore
        //the problem to prevent breaking applications that might actually
        //have redundant ON CONFLICT clauses.
        pUpsert->isDup = 1;
      }
      break;
    }
    if (pUpsert->pUpsertIdx == 0) {
      U8 zWhich[16];
      if (nClause == 0 && pUpsert->pNextUpsert == 0) {
        zWhich[0] = 0;
      } else {
        sqlite3_snprintf(16,zWhich,"%r ",nClause + 1);
      }
      sqlite3ErrorMsg(pParse,"%sON CONFLICT clause does not match any PRIMARY KEY or UNIQUE constraint",zWhich);
      return SQLITE_ERROR;
    }
  }
  return SQLITE_OK;
}

//Return true if pUpsert is the last ON CONFLICT clause with a
//conflict target, or if pUpsert is followed by another ON CONFLICT
//clause that targets the INTEGER PRIMARY KEY.
I32 sqlite3UpsertNextIsIPK(CUpsert *pUpsert)
{
  CUpsert *pNext;
  if (pUpsert == 0) {
    return 0;
  }
  pNext = pUpsert->pNextUpsert;
  while (1) {
    //exit-by-return
    if (pNext == 0) {
      return 1;
    }
    if (pNext->pUpsertTarget == 0) {
      return 1;
    }
    if (pNext->pUpsertIdx == 0) {
      return 1;
    }
    if (!pNext->isDup) {
      return 0;
    }
    pNext = pNext->pNextUpsert;
  }
  return 0;
}

//Given the list of ON CONFLICT clauses described by pUpsert, and
//a particular index pIdx, return a pointer to the particular ON CONFLICT
//clause that applies to the index.  Or, if the index is not subject to
//any ON CONFLICT clause, return NULL.
CUpsert *sqlite3UpsertOfIndex(CUpsert *pUpsert, CIndex *pIdx)
{
  while (pUpsert && pUpsert->pUpsertTarget != 0 && pUpsert->pUpsertIdx != pIdx) {
    pUpsert = pUpsert->pNextUpsert;
  }
  return pUpsert;
}

//Generate bytecode that does an UPDATE as part of an upsert.
//If pIdx is NULL, then the UNIQUE constraint that failed was the IPK.
//In this case parameter iCur is a cursor open on the table b-tree that
//currently points to the conflicting table row. Otherwise, if pIdx
//is not NULL, then pIdx is the constraint that failed and iCur is a
//cursor points to the conflicting row.
U0 sqlite3UpsertDoUpdate(CParse *pParse, CUpsert *pUpsert, CTable *pTab, CIndex *pIdx, I32 iCur)
{
  CVdbe *v = pParse->pVdbe;
  Csqlite3 *db = pParse->db;
  CSrcList *pSrc;  //FROM clause for the UPDATE
  I64 iDataCur;
  I64 i;
  CUpsert *pTop = pUpsert;

  //assert( v!=0 );
  //assert( pUpsert!=0 );
  iDataCur = pUpsert->iDataCur;
  pUpsert = sqlite3UpsertOfIndex(pTop,pIdx);
  if (pIdx && iCur != iDataCur) {
    if ((pTab->tabFlags & 128) == 0) {
      I64 regRowid = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp2(v,OP_IdxRowid,iCur,regRowid);
      sqlite3VdbeAddOp3(v,OP_SeekRowid,iDataCur,0,regRowid);
      sqlite3ReleaseTempReg(pParse,regRowid);
    } else {
      CIndex *pPk = sqlite3PrimaryKeyIndex(pTab);
      I64 nPk = pPk->nKeyCol;
      I64 iPk = pParse->nMem + 1;
      pParse->nMem += nPk;
      for (i = 0; i < nPk; i++) {
        I64 k;
        //assert( pPk->aiColumn[i]>=0 );
        k = sqlite3TableColumnToIndex(pIdx,pPk->aiColumn[i]);
        sqlite3VdbeAddOp3(v,OP_Column,iCur,k,iPk + i);
      }
      i = sqlite3VdbeAddOp4Int(v,OP_Found,iDataCur,0,iPk,nPk);
      sqlite3VdbeAddOp4(v,OP_Halt,SQLITE_CORRUPT,OE_Abort,0,"corrupt database",P4_STATIC);
      sqlite3MayAbort(pParse);
      sqlite3VdbeJumpHere(v,i);
    }
  }
  // pUpsert does not own pTop->pUpsertSrc - the outer INSERT statement does.
  //So we have to make a copy before passing it down into sqlite3Update()
  pSrc = sqlite3SrcListDup(db,pTop->pUpsertSrc,0);
  // excluded.* columns of type REAL need to be converted to a hard real
  for (i = 0; i < pTab->nCol; i++) {
    if (pTab->aCol[i].affinity == SQLITE_AFF_REAL) {
      I64 iStorage = pTop->regData + sqlite3TableColumnToStorage(pTab,SqI16(i));
      sqlite3VdbeAddOp1(v,OP_RealAffinity,iStorage);
    }
  }
  sqlite3Update(pParse,pSrc,sqlite3ExprListDup(db,pUpsert->pUpsertSet,0),sqlite3ExprDup(db,
      pUpsert->pUpsertWhere,0),OE_Abort,0,0,pUpsert);
}
;;

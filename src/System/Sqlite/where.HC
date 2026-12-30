//where.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Return the estimated number of output rows from a WHERE clause
I16 sqlite3WhereOutputRowCount(CWhereInfo *pWInfo)
{
  return pWInfo->nRowOut;
}

//Return one of the WHERE_DISTINCT_xxxxx values to indicate how this
//WHERE clause returns outputs for DISTINCT processing.
I32 sqlite3WhereIsDistinct(CWhereInfo *pWInfo)
{
  return pWInfo->eDistinct;
}

//Return true if pWInfo is for a correlated subquery inside of a statement
//that writes to the database.  Such a subquery runs once for each row
//and can see rows that earlier runs caused to be written.  Structures
//built on the first run, such as Bloom filters and automatic indexes,
//might be out of date by the time a later run uses them.
I32 sqlite3WhereMightRerunAfterWrite(CWhereInfo *pWInfo)
{
  CParse *sq_t1;
  if (pWInfo->pSelect == 0) {
    return 0;
  }
  if ((pWInfo->pSelect->selFlags & SF_Correlated) == 0) {
    return 0;
  }
  if (pWInfo->pParse->pToplevel) {
    sq_t1 = pWInfo->pParse->pToplevel;
  } else {
    sq_t1 = pWInfo->pParse;
  }
  return sq_t1->writeMask != 0;
}

//Return the number of ORDER BY terms that are satisfied by the
//WHERE clause.  A return of 0 means that the output must be
//completely sorted.  A return equal to the number of ORDER BY
//terms means that no sorting is needed at all.  A return that
//is positive but less than the number of ORDER BY terms means that
//block sorting is required.
I32 sqlite3WhereIsOrdered(CWhereInfo *pWInfo)
{
  if (pWInfo->nOBSat < 0) {
    return 0;
  }
  return pWInfo->nOBSat;
}

//In the ORDER BY LIMIT optimization, if the inner-most loop is known
//to emit rows in increasing order, and if the last row emitted by the
//inner-most loop did not fit within the sorter, then we can skip all
//subsequent rows for the current iteration of the inner loop (because they
//will not fit in the sorter either) and continue with the second inner
//loop - the loop immediately outside the inner-most.
//When a row does not fit in the sorter (because the sorter already
//holds LIMIT+OFFSET rows that are smaller), then a jump is made to the
//label returned by this function.
//If the ORDER BY LIMIT optimization applies, the jump destination should
//be the continuation for the second-inner-most loop.  If the ORDER BY
//LIMIT optimization does not apply, then the jump destination should
//be the continuation for the inner-most loop.
//It is always safe for this routine to return the continuation of the
//inner-most loop, in the sense that a correct answer will result.
//Returning the continuation the second inner loop is an optimization
//that might make the code run a little faster, but should not change
//the final answer.
I32 sqlite3WhereOrderByLimitOptLabel(CWhereInfo *pWInfo)
{
  CWhereLevel *pInner;
  if (!pWInfo->bOrderedInnerLoop) {
    // The ORDER BY LIMIT optimization does not apply.  Jump to the
    //continuation of the inner-most loop.
    return pWInfo->iContinue;
  }
  pInner = &pWInfo->a[pWInfo->nLevel - 1];
  //assert( pInner->addrNxt!=0 );
  if (pInner->pRJ) {
    return pWInfo->iContinue;
  }
  return pInner->addrNxt;
}

//While generating code for the min/max optimization, after handling
//the aggregate-step call to min() or max(), check to see if any
//additional looping is required.  If the output order is such that
//we are certain that the correct answer has already been found, then
//code an OP_Goto to by pass subsequent processing.
//Any extra OP_Goto that is coded here is an optimization.  The
//correct answer should be obtained regardless.  This OP_Goto just
//makes the answer appear faster.
U0 sqlite3WhereMinMaxOptEarlyOut(CVdbe *v, CWhereInfo *pWInfo)
{
  CWhereLevel *pInner;
  I64 i;
  if (!pWInfo->bOrderedInnerLoop) {
    return;
  }
  if (pWInfo->nOBSat == 0) {
    return;
  }
  for (i = pWInfo->nLevel - 1; i >= 0; i--) {
    pInner = &pWInfo->a[i];
    if ((pInner->pWLoop->wsFlags & WHERE_COLUMN_IN) != 0) {
      sqlite3VdbeGoto(v,pInner->addrNxt);
      return;
    }
  }
  sqlite3VdbeGoto(v,pWInfo->iBreak);
}

//Return the VDBE address or label to jump to in order to continue
//immediately with the next row of a WHERE clause.
I32 sqlite3WhereContinueLabel(CWhereInfo *pWInfo)
{
  //assert( pWInfo->iContinue!=0 );
  return pWInfo->iContinue;
}

//Return the VDBE address or label to jump to in order to break
//out of a WHERE loop.
I32 sqlite3WhereBreakLabel(CWhereInfo *pWInfo)
{
  return pWInfo->iBreak;
}

//Return ONEPASS_OFF (0) if an UPDATE or DELETE statement is unable to
//operate directly on the rowids returned by a WHERE clause.  Return
//ONEPASS_SINGLE (1) if the statement can operation directly because only
//a single row is to be changed.  Return ONEPASS_MULTI (2) if the one-pass
//optimization can be used on multiple
//If the ONEPASS optimization is used (if this routine returns true)
//then also write the indices of open cursors used by ONEPASS
//into aiCur[0] and aiCur[1].  iaCur[0] gets the cursor of the data
//table and aiCur[1] gets the cursor used by an auxiliary index.
//Either value may be -1, indicating that cursor is not used.
//Any cursors returned will have been opened for writing.
//aiCur[0] and aiCur[1] both get -1 if the where-clause logic is
//unable to use the ONEPASS optimization.
I32 sqlite3WhereOkOnePass(CWhereInfo *pWInfo, I32 *aiCur)
{
  MemCpy(aiCur,pWInfo->aiCurOnePass,4*2);

  return pWInfo->eOnePass;
}

//Return TRUE if the WHERE loop uses the OP_DeferredSeek opcode to move
//the data cursor to the row selected by the index cursor.
I32 sqlite3WhereUsesDeferredSeek(CWhereInfo *pWInfo)
{
  return pWInfo->bDeferredSeek;
}

//Move the content of pSrc into pDest
U0 whereOrMove(CWhereOrSet *pDest, CWhereOrSet *pSrc)
{
  pDest->n = pSrc->n;
  MemCpy(pDest->a,pSrc->a,pDest->n*sizeof(CWhereOrCost));
}

//Try to insert a new prerequisite/cost entry into the WhereOrSet pSet.
//The new entry might overwrite an existing entry, or it might be
//appended, or it might be discarded.  Do whatever is the right thing
//so that pSet keeps the N_OR_COST best entries seen so far.
I32 whereOrInsert(CWhereOrSet *pSet, U64 prereq, I16 rRun, I16 nOut)
{
  U16 noreg i;
  CWhereOrCost *p;
  for (i = pSet->n,p = pSet->a; i > 0; i--,p++) {
    if (rRun <= p->rRun && (prereq & p->prereq) == prereq) {
      goto whereOrInsert_done;
    }
    if (p->rRun <= rRun && (p->prereq & prereq) == p->prereq) {
      return 0;
    }
  }
  if (pSet->n < N_OR_COST) {
    p = &pSet->a[pSet->n++];
  } else {
    // The set is full.  Replace the most expensive entry, but only if the
    //new entry is less expensive than it.
    p = pSet->a;
    for (i = 1; i < pSet->n; i++) {
      if (p->rRun < pSet->a[i].rRun) {
        p = pSet->a + i;
      }
    }
    if (p->rRun <= rRun) {
      return 0;
    }
  }
  p->nOut = nOut;
whereOrInsert_done:
  p->prereq = prereq;
  p->rRun = rRun;
  if (p->nOut > nOut) {
    p->nOut = nOut;
  }
  return 1;
}

//Return the bitmask for the given cursor number.  Return 0 if
//iCursor is not in the set.
U64 sqlite3WhereGetMask(CWhereMaskSet *pMaskSet, I32 iCursor)
{
  I64 i;
  //assert( pMaskSet->n<=(int)sizeof(Bitmask)*8 );
  //assert( pMaskSet->n>0 || pMaskSet->ix[0]<0 );
  //assert( iCursor>=-1 );
  if (pMaskSet->ix[0] == iCursor) {
    return 1;
  }
  for (i = 1; i < pMaskSet->n; i++) {
    if (pMaskSet->ix[i] == iCursor) {
      return 1 << i;
    }
  }
  return 0;
}

// Allocate memory that is automatically freed when pWInfo is freed.
U8 *sqlite3WhereMalloc(CWhereInfo *pWInfo, U64 nByte)
{
  CWhereMemBlock *pBlock;
  pBlock = sqlite3DbMallocRawNN(pWInfo->pParse->db,nByte + sizeof(CWhereMemBlock));
  if (pBlock) {
    pBlock->pNext = pWInfo->pMemToFree;
    pBlock->sz = nByte;
    pWInfo->pMemToFree = pBlock;
    pBlock++;
  }
  return pBlock(U8 *);
}

U8 *sqlite3WhereRealloc(CWhereInfo *pWInfo, U8 *pOld, U64 nByte)
{
  U8 *pNew = sqlite3WhereMalloc(pWInfo,nByte);
  if (pNew && pOld) {
    CWhereMemBlock *pOldBlk = pOld(CWhereMemBlock *);
    pOldBlk--;
    //assert( pOldBlk->sz<nByte );
    MemCpy(pNew,pOld,pOldBlk->sz);
  }
  return pNew;
}

//Create a new mask for cursor iCursor.
//There is one cursor per table in the FROM clause.  The number of
//tables in the FROM clause is limited by a test early in the
//sqlite3WhereBegin() routine.  So we know that the pMaskSet->ix[]
//array will never overflow.
U0 createMask(CWhereMaskSet *pMaskSet, I32 iCursor)
{
  //assert( pMaskSet->n < ArraySize(pMaskSet->ix) );
  pMaskSet->ix[pMaskSet->n++] = iCursor;
}

//If the right-hand branch of the expression is a TK_COLUMN, then return
//a pointer to the right-hand branch.  Otherwise, return NULL.
CExpr *whereRightSubexprIsColumn(CExpr *p)
{
  p = sqlite3ExprSkipCollateAndLikely(p->pRight);
  if (p != 0 && p->op == SQTK_COLUMN && !((p->flags & 32) != 0)) {
    return p;
  }
  return 0;
}

//Term pTerm is guaranteed to be a WO_IN term. It may be a component term
//of a vector IN expression of the form "(x, y, ...) IN (SELECT ...)".
//This function checks to see if the term is compatible with an index
//column with affinity idxaff (one of the SQLITE_AFF_XYZ values). If so,
//it returns a pointer to the name of the collation sequence (e.g. "BINARY"
//or "NOCASE") used by the comparison in pTerm. If it is not compatible
//with affinity idxaff, NULL is returned.
U8 *indexInAffinityOk(CParse *pParse, CWhereTerm *pTerm, U8 idxaff)
{
  CExpr *pX = pTerm->pExpr;
  CExpr inexpr;

  //assert( pTerm->eOperator & WO_IN );

  if ((pX->flags & 4096) != 0) {
    I64 iField = 0;
    inexpr.flags = 0;
    inexpr.op = SQTK_EQ;
    if (sqlite3ExprIsVector(pX->pLeft)) {
      iField = pTerm->u.x.iField - 1;
      inexpr.pLeft = pX->pLeft->x.pList->a[iField].pExpr;
    } else {
      inexpr.pLeft = pX->pLeft;
    }
    inexpr.pRight = pX->x.pSelect->pEList->a[iField].pExpr;
    pX = &inexpr;
  }

  if (sqlite3IndexAffinityOk(pX,idxaff)) {
    CCollSeq *pRet = sqlite3ExprCompareCollSeq(pParse,pX);
    if (pRet) {
      return pRet->zName;
    }
    return sqlite3StrBINARY;
  }
  return 0;
}

//pX is the expression of a WHERE clause term for which the LHS is a
//vector. Return the collation sequence used by the comparison that the
//term applies to the leftmost column of the comparison (see
//whereRangeVectorLen for handling of subsequent columns).
CCollSeq *whereVectorTermCollSeq(CParse *pParse, CExpr *pX)
{
  CExpr *pL;
  CExpr *pR;
  //assert( pX->pLeft && pX->pLeft->op==TK_VECTOR );
  if (pX->op == SQTK_IN) {
    return sqlite3ExprCompareCollSeq(pParse,pX);
  }
  pL = sqlite3VectorFieldCollExpr(pX->pLeft,0);
  pR = sqlite3VectorFieldCollExpr(pX->pRight,0);
  //assert( pX->op>=TK_GT && pX->op<=TK_GE );
  if ((pX->flags & 1024) != 0) {
    CExpr *t = pL;
    pL = pR;
    pR = t;
  }
  return sqlite3BinaryCompareCollSeq(pParse,pL,pR);
}

//pTerm is a WO_EQUIV term "X=Y" that whereScanNext() might use to add
//Y to the equivalence class of X. Return true if any of the following
//are true:
//  * Parameter zCollName is NULL,
//  * The collation sequence of pTerm is BINARY, or
//  * The collation sequence of pTerm is zCollName.
//Otherwise return false.
I32 whereScanEquivCollOk(CParse *pParse, CWhereTerm *pTerm, U8 *zCollName)
{
  CCollSeq *pColl;
  pColl = sqlite3ExprCompareCollSeq(pParse,pTerm->pExpr);
  if (sqlite3IsBinary(pColl)) {
    return 1;
  }
  if (zCollName == 0) {
    return 0;
  }
  return sqlite3StrICmp(pColl->zName,zCollName) == 0;
}

//Advance to the next WhereTerm that matches according to the criteria
//established when the pScan object was initialized by whereScanInit().
//Return NULL if there are no more matching WhereTerms.
CWhereTerm *whereScanNext(CWhereScan *pScan)
{
  I64 sq_t1;
  I64 iCur;  //The cursor on the LHS of the term
  I64 iColumn;  //The column on the LHS of the term.  -1 for IPK
  CExpr *pX;  //An expression being tested
  CWhereClause *pWC;  //Shorthand for pScan->pWC
  CWhereTerm *pTerm;  //The term being tested
  I64 k = pScan->k;  //Where to start scanning

  //assert( pScan->iEquiv<=pScan->nEquiv );
  pWC = pScan->pWC;
  while (1) {
    iColumn = pScan->aiColumn[pScan->iEquiv - 1];
    iCur = pScan->aiCur[pScan->iEquiv - 1];
    //assert( pWC!=0 );
    //assert( iCur>=0 );
    do {
      for (pTerm = pWC->a + k; k < pWC->nTerm; k++,pTerm++) {
        //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 || pTerm->leftCursor<0 );
        if (pTerm->leftCursor == iCur && pTerm->u.x.leftColumn == iColumn && (iColumn != XN_EXPR ||
            sqlite3ExprCompareSkip(pTerm->pExpr->pLeft,pScan->pIdxExpr,iCur) == 0) &&
                (pScan->iEquiv <= 1 || !((pTerm->pExpr->flags & 1) != 0))) {
          if ((pTerm->eOperator & WO_EQUIV) != 0 && pScan->nEquiv < 11*4/4 &&
              (pX = whereRightSubexprIsColumn(pTerm->pExpr)) != 0 &&
                  whereScanEquivCollOk(pWC->pWInfo->pParse,pTerm,pScan->zCollName)) {
            I64 j;
            for (j = 0; j < (pScan->nEquiv | 0); j++) {
              if (pScan->aiCur[j] == pX->iTable && pScan->aiColumn[j] == pX->iColumn) {
                break;
              }
            }
            if (j == (pScan->nEquiv | 0)) {
              pScan->aiCur[j] = pX->iTable;
              pScan->aiColumn[j] = pX->iColumn;
              pScan->nEquiv++;
            }
          }
          if ((pTerm->eOperator & pScan->opMask) != 0) {
            // Verify the affinity and collating sequence match
            if (pScan->zCollName && (pTerm->eOperator & WO_ISNULL) == 0) {
              U8 *zCollName;
              CParse *pParse = pWC->pWInfo->pParse;
              pX = pTerm->pExpr;

              if (pTerm->eOperator & WO_IN) {
                zCollName = indexInAffinityOk(pParse,pTerm,pScan->idxaff);
                if (!zCollName) {
                  continue;
                }
              } else {
                CCollSeq *pColl;
                if (!sqlite3IndexAffinityOk(pX,pScan->idxaff)) {
                  continue;
                }
                //assert(pX->pLeft);
                if (pX->pLeft->op == SQTK_VECTOR) {
                  //assert( pTerm->u.x.iField==0 );
                  pColl = whereVectorTermCollSeq(pParse,pX);
                } else {
                  pColl = sqlite3ExprCompareCollSeq(pParse,pX);
                }
                if (pColl) {
                  zCollName = pColl->zName;
                } else {
                  zCollName = sqlite3StrBINARY;
                }
              }

              if (sqlite3StrICmp(zCollName,pScan->zCollName)) {
                continue;
              }
            }
            if ((pTerm->eOperator & (WO_EQ | WO_IS)) != 0) {
              pX = pTerm->pExpr->pRight;
              if (pX != 0) {
                sq_t1 = 1;
              } else {
                sq_t1 = 0;
              }
            } else {
              sq_t1 = 0;
            }
            if (sq_t1 && pX->op == SQTK_COLUMN && pX->iTable == pScan->aiCur[0] &&
                pX->iColumn == pScan->aiColumn[0]) {
              continue;
            }
            pScan->pWC = pWC;
            pScan->k = k + 1;

            return pTerm;
          }
        }
      }
      pWC = pWC->pOuter;
      k = 0;
    } while (pWC != 0);
    if (pScan->iEquiv >= pScan->nEquiv) {
      break;
    }
    pWC = pScan->pOrigWC;
    k = 0;
    pScan->iEquiv++;
  }
  return 0;
}

//This is whereScanInit() for the case of an index on an expression.
//It is factored out into a separate tail-recursion subroutine so that
//the normal whereScanInit() routine, which is a high-runner, does not
//need to push registers onto the stack as part of its prologue.
CWhereTerm *whereScanInitIndexExpr(CWhereScan *pScan)
{
  pScan->idxaff = sqlite3ExprAffinity(pScan->pIdxExpr);
  return whereScanNext(pScan);
}

//Initialize a WHERE clause scanner object.  Return a pointer to the
//first match.  Return NULL if there are no matches.
//The scanner will be searching the WHERE clause pWC.  It will look
//for terms of the form "X <op> <expr>" where X is column iColumn of table
//iCur.   Or if pIdx!=0 then X is column iColumn of index pIdx.  pIdx
//must be one of the indexes of table iCur.
//The <op> must be one of the operators described by opMask.
//If the search is for X and the WHERE clause contains terms of the
//form X=Y then this routine might also return terms of the form
//"Y <op> <expr>".  The number of levels of transitivity is limited,
//but is enough to handle most commonly occurring SQL statements.
//If X is not the INTEGER PRIMARY KEY then X must be compatible with
//index pIdx.
CWhereTerm *whereScanInit(CWhereScan *pScan, CWhereClause *pWC, I32 iCur, I32 iColumn, U32 opMask,
    CIndex *pIdx)
{
  pScan->pOrigWC = pWC;
  pScan->pWC = pWC;
  pScan->pIdxExpr = 0;
  pScan->idxaff = 0;
  pScan->zCollName = 0;
  pScan->opMask = opMask;
  pScan->k = 0;
  pScan->aiCur[0] = iCur;
  pScan->nEquiv = 1;
  pScan->iEquiv = 1;
  if (pIdx) {
    I64 j = iColumn;
    iColumn = pIdx->aiColumn[j];
    if (iColumn == pIdx->pTable->iPKey) {
      iColumn = XN_ROWID;
    } else if (iColumn >= 0) {
      pScan->idxaff = pIdx->pTable->aCol[iColumn].affinity;
      pScan->zCollName = pIdx->azColl[j];
    } else if (iColumn == XN_EXPR) {
      pScan->pIdxExpr = pIdx->aColExpr->a[j].pExpr;
      pScan->zCollName = pIdx->azColl[j];
      pScan->aiColumn[0] = XN_EXPR;
      return whereScanInitIndexExpr(pScan);
    }
  } else if (iColumn == XN_EXPR) {
    return 0;
  }
  pScan->aiColumn[0] = iColumn;
  return whereScanNext(pScan);
}

//Search for a term in the WHERE clause that is of the form "X <op> <expr>"
//where X is a reference to the iColumn of table iCur or of index pIdx
//if pIdx!=0 and <op> is one of the WO_xx operator codes specified by
//the op parameter.  Return a pointer to the term.  Return 0 if not found.
//If pIdx!=0 then it must be one of the indexes of table iCur.
//Search for terms matching the iColumn-th column of pIdx
//rather than the iColumn-th column of table iCur.
//The term returned might by Y=<expr> if there is another constraint in
//the WHERE clause that specifies that X=Y.  Any such constraints will be
//identified by the WO_EQUIV bit in the pTerm->eOperator field.  The
//aiCur[]/iaColumn[] arrays hold X and all its equivalents. There are 11
//slots in aiCur[]/aiColumn[] so that means we can look for X plus up to 10
//other equivalent values.  Hence a search for X will return <expr> if X=A1
//and A1=A2 and A2=A3 and ... and A9=A10 and A10=<expr>.
//If there are multiple terms in the WHERE clause of the form "X <op> <expr>"
//then try for the one with no dependencies on <expr> - in other words where
//<expr> is a constant expression of some kind.  Only return entries of
//the form "X <op> Y" where Y is a column in another table if no terms of
//the form "X <op> <const-expr>" exist.   If no terms with a constant RHS
//exist, try to return a term that does not use WO_EQUIV.
CWhereTerm *sqlite3WhereFindTerm(CWhereClause *pWC, I32 iCur, I32 iColumn, U64 notReady,
    U32 noreg op, CIndex *pIdx)
{
  CWhereTerm *pResult = 0;
  CWhereTerm *p;
  CWhereScan scan;

  p = whereScanInit(&scan,pWC,iCur,iColumn,op,pIdx);
  op &= WO_EQ | WO_IS;
  while (p) {
    if ((p->prereqRight & notReady) == 0) {
      if (p->prereqRight == 0 && (p->eOperator & op) != 0) {
        return p;
      }
      if (pResult == 0) {
        pResult = p;
      }
    }
    p = whereScanNext(&scan);
  }
  return pResult;
}

//This function searches pList for an entry that matches the iCol-th column
//of index pIdx.
//If such an expression is found, its index in pList->a[] is returned. If
//no expression is found, -1 is returned.
I32 findIndexCol(CParse *pParse, CExprList *pList, I32 iBase, CIndex *pIdx, I32 iCol)
{
  I64 i;
  U8 *zColl = pIdx->azColl[iCol];

  for (i = 0; i < pList->nExpr; i++) {
    CExpr *p = sqlite3ExprSkipCollateAndLikely(pList->a[i].pExpr);
    if (p != 0 && (p->op == SQTK_COLUMN || p->op == SQTK_AGG_COLUMN) &&
        p->iColumn == pIdx->aiColumn[iCol] && p->iTable == iBase) {
      CCollSeq *pColl = sqlite3ExprNNCollSeq(pParse,pList->a[i].pExpr);
      if (0 == sqlite3StrICmp(pColl->zName,zColl)) {
        return i;
      }
    }
  }

  return -1;
}

//Return TRUE if the iCol-th column of index pIdx is NOT NULL
I32 indexColumnNotNull(CIndex *pIdx, I32 iCol)
{
  I64 j;
  //assert( pIdx!=0 );
  //assert( iCol>=0 && iCol<pIdx->nColumn );
  j = pIdx->aiColumn[iCol];
  if (j >= 0) {
    return pIdx->pTable->aCol[j].notNull;
  } else if (j == -1) {
    return 1;
  } else {
    //assert( j==(-2) );
    return 0;  //Assume an indexed expression can always yield a NULL

  }
}

//Return true if the DISTINCT expression-list passed as the third argument
//is redundant.
//A DISTINCT list is redundant if any subset of the columns in the
//DISTINCT list are collectively unique and individually non-null.
I32 isDistinctRedundant(CParse *pParse, CSrcList *pTabList, CWhereClause *pWC, CExprList *pDistinct)
{
  CTable *pTab;
  CIndex *pIdx;
  I64 i;
  I64 iBase;

  // If there is more than one table or sub-select in the FROM clause of
  //this query, then it will not be possible to show that the DISTINCT
  //clause is redundant.
  if (pTabList->nSrc != 1) {
    return 0;
  }
  iBase = pTabList->a[0].iCursor;
  pTab = pTabList->a[0].pSTab;

  // If any of the expressions is an IPK column on table iBase, then return
  //true. Note: The (p->iTable==iBase) part of this test may be false if the
  //current SELECT is a correlated sub-query.
  for (i = 0; i < pDistinct->nExpr; i++) {
    CExpr *p = sqlite3ExprSkipCollateAndLikely(pDistinct->a[i].pExpr);
    if (p == 0) {
      continue;
    }
    if (p->op != SQTK_COLUMN && p->op != SQTK_AGG_COLUMN) {
      continue;
    }
    if (p->iTable == iBase && p->iColumn < 0) {
      return 1;
    }
  }

  // Loop through all indices on the table, checking each to see if it makes
  //the DISTINCT qualifier redundant. It does so if:

  //  1. The index is itself UNIQUE, and

  //  2. All of the columns in the index are either part of the pDistinct
  //     list, or else the WHERE clause contains a term of the form "col=X",
  //     where X is a constant value. The collation sequences of the
  //     comparison and select-list expressions must match those of the index.

  //  3. All of those index columns for which the WHERE clause does not
  //     contain a "col=X" term are subject to a NOT NULL constraint.
  for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
    if (!(pIdx->onError != 0)) {
      continue;
    }
    if (pIdx->pPartIdxWhere) {
      continue;
    }
    for (i = 0; i < (pIdx->nKeyCol | 0); i++) {
      if (0 == sqlite3WhereFindTerm(pWC,iBase,i,0xFFFFFFFFFFFFFFFF,WO_EQ,pIdx)) {
        if (findIndexCol(pParse,pDistinct,iBase,pIdx,i) < 0) {
          break;
        }
        if (indexColumnNotNull(pIdx,i) == 0) {
          break;
        }
      }
    }
    if (i == (pIdx->nKeyCol | 0)) {
      // This index implies that the DISTINCT qualifier is redundant.
      return 1;
    }
  }

  return 0;
}

//Estimate the logarithm of the input value to base 2.
I16 estLog(I16 N)
{
  I64 sq_t1;
  if (N <= 10) {
    sq_t1 = 0;
  } else {
    sq_t1 = sqlite3LogEst(N) - 33;
  }
  return SqI16(sq_t1);
}

//Convert OP_Column opcodes to OP_Copy in previously generated code.
//This routine runs over generated VDBE code and translates OP_Column
//opcodes into OP_Copy when the table is being accessed via co-routine
//instead of via table lookup.
//If the iAutoidxCur is not zero, then any OP_Rowid instructions on
//cursor iTabCur are transformed into OP_Sequence opcode for the
//iAutoidxCur cursor, in order to generate unique rowids for the
//automatic index being generated.
U0 translateColumnToCopy(CParse *pParse, I32 iStart, I32 iTabCur, I32 iRegister, I32 iAutoidxCur)
{
  CVdbe *v = pParse->pVdbe;
  CVdbeOp *pOp = sqlite3VdbeGetOp(v,iStart);
  I64 iEnd = sqlite3VdbeCurrentAddr(v);
  if (pParse->db->mallocFailed) {
    return;
  }

  for (; iStart < iEnd; iStart++,pOp++) {
    if (pOp->p1 != iTabCur) {
      continue;
    }
    if (pOp->opcode == OP_Column) {
      pOp->opcode = OP_Copy;
      pOp->p1 = pOp->p2 + iRegister;
      pOp->p2 = pOp->p3;
      pOp->p3 = 0;
      pOp->p5 = 2;  //Cause the MEM_Subtype flag to be cleared
    } else if (pOp->opcode == OP_Rowid) {
      pOp->opcode = OP_Sequence;
      pOp->p1 = iAutoidxCur;

    }
  }
}

//We know that pSrc is an operand of an outer join.  Return true if
//pTerm is a constraint that is compatible with that join.
//pTerm must be EP_OuterON if pSrc is the right operand of an
//outer join.  pTerm can be either EP_OuterON or EP_InnerON if pSrc
//is the left operand of a RIGHT join.
//See https://sqlite.org/forum/forumpost/206d99a16dd9212f
//for an example of a WHERE clause constraints that may not be used on
//the right table of a RIGHT JOIN because the constraint implies a
//not-NULL condition on the left table of the RIGHT JOIN.
I32 constraintCompatibleWithOuterJoin(CWhereTerm *pTerm, CSrcItem *pSrc)
{
  //assert( (pSrc->fg.jointype&(JT_LEFT|JT_LTORJ|JT_RIGHT))!=0 );  //By caller
  if (!((pTerm->pExpr->flags & (1 | 2)) != 0) || pTerm->pExpr->w.iJoin != pSrc->iCursor) {
    return 0;
  }
  if ((pSrc->fg.jointype & (JT_LEFT | JT_RIGHT)) != 0 && (pTerm->pExpr->flags & 2) != 0) {
    return 0;
  }
  return 1;
}

//Return true if column iCol of table pTab seem like it might be a
//good column to use as part of a query-time index.
//Current algorithm (subject to improvement!):
//  1.   If iCol is already the left-most column of some other index,
//       then return false.
//  2.   If iCol is part of an existing index that has an aiRowLogEst of
//       more than 20, then return false.
//  3.   If no disqualifying conditions above are found, return true.
//2025-01-03: I experimented with a new rule that returns false if the
//the datatype of the column is "BOOLEAN". This did not improve
//performance on any queries at hand, but it did burn CPU cycles, so the
//idea was not committed.
I32 columnIsGoodIndexCandidate(CTable *pTab, I32 iCol)
{
  CIndex *pIdx;
  for (pIdx = pTab->pIndex; pIdx != 0; pIdx = pIdx->pNext) {
    I64 j;
    for (j = 0; j < (pIdx->nKeyCol | 0); j++) {
      if (pIdx->aiColumn[j] == iCol) {
        if (j == 0) {
          return 0;
        }
        if (pIdx->hasStat1 && pIdx->aiRowLogEst[j + 1] > 20) {
          return 0;
        }
        break;
      }
    }
  }
  return 1;
}

//Return TRUE if the WHERE clause term pTerm is of a form where it
//could be used with an index to access pSrc, assuming an appropriate
//index existed.
I32 termCanDriveIndex(CWhereTerm *pTerm, CSrcItem *pSrc, U64 notReady)
{
  I64 aff;
  I64 leftCol;

  if (pTerm->leftCursor != pSrc->iCursor) {
    return 0;
  }
  if ((pTerm->eOperator & (WO_EQ | WO_IS)) == 0) {
    return 0;
  }
  //assert( (pSrc->fg.jointype & JT_RIGHT)==0 );
  if ((pSrc->fg.jointype & (JT_LEFT | JT_LTORJ | JT_RIGHT)) != 0 &&
      !constraintCompatibleWithOuterJoin(pTerm,pSrc)) {
    return 0;  //See https://sqlite.org/forum/forumpost/51e6959f61
  }
  if ((pTerm->prereqRight & notReady) != 0) {
    return 0;
  }
  //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 );
  leftCol = pTerm->u.x.leftColumn;
  if (leftCol < 0) {
    return 0;
  }
  aff = pSrc->pSTab->aCol[leftCol].affinity;
  if (!sqlite3IndexAffinityOk(pTerm->pExpr,aff)) {
    return 0;
  }
  return columnIsGoodIndexCandidate(pSrc->pSTab,leftCol);
}

//Generate code to construct the Index object for an automatic index
//and to set up the WhereLevel object pLevel so that the code generator
//makes use of the automatic index.
U0 constructAutomaticIndex(CParse *pParse, CWhereClause *pWC, U64 notReady, CWhereLevel *pLevel)
{
  I64 nKeyCol;  //Number of columns in the constructed index
  CWhereTerm *pTerm;  //A single term of the WHERE clause
  CWhereTerm *pWCEnd;  //End of pWC->a[]
  CIndex *pIdx;  //Object describing the transient index
  CVdbe *v;  //Prepared statement under construction
  I64 addrInit;  //Address of the initialization bypass jump
  CTable *pTable;  //The table being indexed
  I64 addrTop;  //Top of the index fill loop
  I64 regRecord;  //Register holding an index record
  I64 n;  //Column counter
  I64 i;  //Loop counter
  I64 mxBitCol;  //Maximum column in pSrc->colUsed
  CCollSeq *pColl;  //Collating sequence to on a column
  CWhereLoop *pLoop;  //The Loop object
  U8 *zNotUsed;  //Extra space on the end of pIdx
  U64 idxCols;  //Bitmap of columns used for indexing
  U64 pkCols;  //PK cols whose key collation keeps them unique
  U64 extraCols;  //Bitmap of additional columns
  I64 bHighCols;  //True to add all columns >= BMS-1
  I64 sentWarning = 0;  //True if a warning has been issued
  I64 useBloomFilter = 1;  //True to also add a Bloom filter
  CExpr *pPartial = 0;  //Partial Index Expression
  I64 iContinue = 0;  //Jump here to skip excluded rows
  CSrcList *pTabList;  //The complete FROM clause
  CSrcItem *pSrc;  //The FROM clause term to get the next index
  I64 addrCounter = 0;  //Address where integer counter is initialized
  I64 regBase;  //Array of registers where record is assembled

  // Generate code to skip over the creation and initialization of the
  //transient index on 2nd and subsequent iterations of the loop.
  v = pParse->pVdbe;
  //assert( v!=0 );
  addrInit = sqlite3VdbeAddOp0(v,OP_Once);

  // Count the number of columns that will be added to the index
  //and used to match WHERE clause constraints
  nKeyCol = 0;
  pTabList = pWC->pWInfo->pTabList;
  pSrc = &pTabList->a[pLevel->iFrom];
  pTable = pSrc->pSTab;
  pWCEnd = &pWC->a[pWC->nTerm];
  pLoop = pLevel->pWLoop;
  idxCols = 0;
  pkCols = 0;
  for (pTerm = pWC->a; pTerm < pWCEnd; pTerm++) {
    CExpr *pExpr = pTerm->pExpr;
    // Make the automatic index a partial index if there are terms in the
    //WHERE clause (or the ON clause of a LEFT join) that constrain which
    //rows of the target table (pSrc) that can be used.
    if ((pTerm->wtFlags & TERM_VIRTUAL) == 0 && sqlite3ExprIsSingleTableConstraint(pExpr,pTabList,
        pLevel->iFrom,0)) {
      pPartial = sqlite3ExprAnd(pParse,pPartial,sqlite3ExprDup(pParse->db,pExpr,0));
    }
    if (termCanDriveIndex(pTerm,pSrc,notReady)) {
      I64 iCol;
      U64 cMask;
      //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 );
      iCol = pTerm->u.x.leftColumn;
      if (iCol >= SqI32(8*8)) {
        cMask = 1 << (SqI32(8*8) - 1);
      } else {
        cMask = 1 << iCol;
      }
      if (!sentWarning) {
        sqlite3_log(SQLITE_WARNING_AUTOINDEX,"automatic index on %s(%s)",pTable->zName,
            pTable->aCol[iCol].zCnName);
        sentWarning = 1;
      }
      if ((idxCols & cMask) == 0) {
        if (whereLoopResize(pParse->db,pLoop,nKeyCol + 1)) {
          goto end_auto_index_create;
        }
        pLoop->aLTerm[nKeyCol++] = pTerm;
        idxCols |= cMask;

        // For a WITHOUT ROWID table, all PRIMARY KEY columns must be
        //present in the automatic index, sorted with either BINARY or
        //the same collation used by the PK index itself, to guarantee each
        //entry is unique. If the current field matches that criteria,
        //set the corresponding bit in pkCols.
        if (!((pTable->tabFlags & 128) == 0) && iCol < SqI32(8*8) - 1 &&
            (pTable->aCol[iCol].colFlags & COLFLAG_PRIMKEY)) {
          CIndex *pPk = sqlite3PrimaryKeyIndex(pTable);
          CCollSeq *pX = sqlite3ExprCompareCollSeq(pParse,pExpr);
          I64 bOk = 1;
          if (!sqlite3IsBinary(pX)) {
            // A PK column might appear more than once, with different
            //collations.  Every appearance must use the same collation.
            I64 iPk;
            for (iPk = 0; iPk < (pPk->nKeyCol | 0); iPk++) {
              if (pPk->aiColumn[iPk] == iCol && sqlite3StrICmp(pPk->azColl[iPk],pX->zName) != 0) {
                bOk = 0;
                break;
              }
            }
          }
          if (bOk) {
            pkCols |= cMask;
          }
        }
      }
    }
  }
  //assert( nKeyCol>0 || pParse->db->mallocFailed );
  pLoop->nLTerm = nKeyCol;
  pLoop->u.btree.nEq = pLoop->nLTerm;
  pLoop->wsFlags = WHERE_COLUMN_EQ | WHERE_IDX_ONLY | WHERE_INDEXED | WHERE_AUTO_INDEX;

  // Count the number of additional columns needed to create a
  //covering index.  A "covering index" is an index that contains all
  //columns that are needed by the query.  With a covering index, the
  //original table never needs to be accessed.  Automatic indices must
  //be a covering index because the index will not be updated if the
  //original table changes and the index and table cannot both be used
  //if they go out of sync.
  if (pTable->eTabType == 2) {
    extraCols = ALLBITS & ~idxCols;
  } else {
    extraCols = pSrc->colUsed & (~idxCols | (1 << (SqI32(8*8) - 1)));
  }
  bHighCols = (pSrc->colUsed & (1 << (SqI32(8*8) - 1))) != 0;
  if (!((pTable->tabFlags & 128) == 0)) {
    // For WITHOUT ROWID tables, ensure that all PRIMARY KEY columns are
    //either in the pkCols mask or in the extraCols mask. A column that
    //is already an index key but is not in pkCols is added a second
    //time, using the BINARY collating sequence.
    for (i = 0; i < pTable->nCol; i++) {
      if ((pTable->aCol[i].colFlags & COLFLAG_PRIMKEY) == 0) {
        continue;
      }
      if (i >= SqI32(8*8) - 1) {
        bHighCols = 1;
        break;
      }
      if (pkCols & (1 << i)) {
        continue;
      }
      extraCols |= 1 << i;
    }
  }
  if (SqI32(8*8) - 1 < pTable->nCol) {
    mxBitCol = SqI32(8*8) - 1;
  } else {
    mxBitCol = pTable->nCol;
  }
  for (i = 0; i < mxBitCol; i++) {
    if (extraCols & (1 << i)) {
      nKeyCol++;
    }
  }
  if (bHighCols) {
    nKeyCol += pTable->nCol - SqI32(8*8) + 1;
  }

  // Construct the Index object to describe this index
  //assert( nKeyCol <= pTable->nCol + MIN(pTable->nCol, BMS) );
  // ^-- This guarantees that the number of index columns will fit in the u16
  pIdx = sqlite3AllocateIndexObject(pParse->db,nKeyCol + ((pTable->tabFlags & 128) == 0),0,
      &zNotUsed);
  if (pIdx == 0) {
    goto end_auto_index_create;
  }
  pLoop->u.btree.pIndex = pIdx;
  pIdx->zName = "auto-index";
  pIdx->pTable = pTable;
  n = 0;
  idxCols = 0;
  for (pTerm = pWC->a; pTerm < pWCEnd; pTerm++) {
    if (termCanDriveIndex(pTerm,pSrc,notReady)) {
      //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 );
      iCol = pTerm->u.x.leftColumn;
      if (iCol >= SqI32(8*8)) {
        cMask = 1 << (SqI32(8*8) - 1);
      } else {
        cMask = 1 << iCol;
      }
      if ((idxCols & cMask) == 0) {
        CExpr *pX2 = pTerm->pExpr;
        idxCols |= cMask;
        pIdx->aiColumn[n] = pTerm->u.x.leftColumn;
        pColl = sqlite3ExprCompareCollSeq(pParse,pX2);  //TH3 collate01.810
        if (!sqlite3IsBinary(pColl)) {
          // Disallow the use of a Bloom filter if any non-BINARY collating
          //sequence is involved.  tag-202607231411
          useBloomFilter = 0;
        }
        if (pColl) {
          pIdx->azColl[n] = pColl->zName;
        } else {
          pIdx->azColl[n] = sqlite3StrBINARY;
        }
        n++;
      }
    }
  }
  //assert( (u32)n==pLoop->u.btree.nEq );

  // Add additional columns needed to make the automatic index into
  //a covering index
  for (i = 0; i < mxBitCol; i++) {
    if (extraCols & (1 << i)) {
      pIdx->aiColumn[n] = i;
      pIdx->azColl[n] = sqlite3StrBINARY;
      n++;
    }
  }
  if (bHighCols) {
    for (i = SqI32(8*8) - 1; i < pTable->nCol; i++) {
      pIdx->aiColumn[n] = i;
      pIdx->azColl[n] = sqlite3StrBINARY;
      n++;
    }
  }
  //assert( n==nKeyCol );
  if ((pTable->tabFlags & 128) == 0) {
    pIdx->aiColumn[n] = XN_ROWID;
    pIdx->azColl[n] = sqlite3StrBINARY;
  }

  // Create the automatic index
  //assert( pLevel->iIdxCur>=0 );
  pLevel->iIdxCur = pParse->nTab++;
  sqlite3VdbeAddOp2(v,OP_OpenAutoindex,pLevel->iIdxCur,nKeyCol + 1);
  sqlite3VdbeSetP4KeyInfo(pParse,pIdx);
  if ((pParse->db->dbOptFlags & (1 << (20 - 1))) == 0 && useBloomFilter) {
    sqlite3WhereExplainBloomFilter(pParse,pWC->pWInfo,pLevel);
    pLevel->regFilter = SqI32(++pParse->nMem);
    sqlite3VdbeAddOp2(v,OP_Blob,10000,pLevel->regFilter);
  }

  // Fill the automatic index with content
  //assert( pSrc == &pWC->pWInfo->pTabList->a[pLevel->iFrom] );
  if (pSrc->fg.viaCoroutine) {
    I64 regYield;
    CSubquery *pSubq;
    //assert( pSrc->fg.isSubquery );
    pSubq = pSrc->u4.pSubq;
    //assert( pSubq!=0 );
    regYield = pSubq->regReturn;
    addrCounter = sqlite3VdbeAddOp2(v,OP_Integer,0,0);
    sqlite3VdbeAddOp3(v,OP_InitCoroutine,regYield,0,pSubq->addrFillSub);
    addrTop = sqlite3VdbeAddOp1(v,OP_Yield,regYield);
  } else {
    //assert( pLevel->addrHalt );
    addrTop = sqlite3VdbeAddOp2(v,OP_Rewind,pLevel->iTabCur,pLevel->addrHalt);
  }
  if (pPartial) {
    iContinue = sqlite3VdbeMakeLabel(pParse);
    sqlite3ExprIfFalse(pParse,pPartial,iContinue,SQLITE_JUMPIFNULL);
    pLoop->wsFlags |= WHERE_PARTIALIDX;
  }
  regRecord = sqlite3GetTempReg(pParse);
  regBase = sqlite3GenerateIndexKey(pParse,pIdx,pLevel->iTabCur,regRecord,0,0,0,0);
  if (pLevel->regFilter) {
    //assert( sqlite3WhereLoopBloomable(pLoop) );
    sqlite3VdbeAddOp4Int(v,OP_FilterAdd,pLevel->regFilter,0,regBase,pLoop->u.btree.nEq);
  }
  sqlite3VdbeAddOp2(v,OP_IdxInsert,pLevel->iIdxCur,regRecord);
  sqlite3VdbeChangeP5(v,OPFLAG_USESEEKRESULT);
  if (pPartial) {
    sqlite3VdbeResolveLabel(v,iContinue);
  }
  if (pSrc->fg.viaCoroutine) {
    //assert( pSrc->fg.isSubquery && pSrc->u4.pSubq!=0 );
    sqlite3VdbeChangeP2(v,addrCounter,regBase + n);
    //assert( pLevel->iIdxCur>0 );
    translateColumnToCopy(pParse,addrTop,pLevel->iTabCur,pSrc->u4.pSubq->regResult,pLevel->iIdxCur);
    sqlite3VdbeGoto(v,addrTop);
    pSrc->fg.viaCoroutine = 0;
    sqlite3VdbeJumpHere(v,addrTop);
  } else {
    sqlite3VdbeAddOp2(v,OP_Next,pLevel->iTabCur,addrTop + 1);
    sqlite3VdbeChangeP5(v,SQLITE_STMTSTATUS_AUTOINDEX);
    if ((pSrc->fg.jointype & JT_LEFT) != 0) {
      sqlite3VdbeJumpHere(v,addrTop);
    }
  }
  sqlite3ReleaseTempReg(pParse,regRecord);

  // Jump here when skipping the initialization
  sqlite3VdbeJumpHere(v,addrInit);

end_auto_index_create:
  sqlite3ExprDelete(pParse->db,pPartial);
}

//Generate bytecode that will initialize a Bloom filter that is appropriate
//for pLevel.
//If there are inner loops within pLevel that have the WHERE_BLOOMFILTER
//flag set, initialize a Bloomfilter for them as well.
//When the Bloom filter is initialized, the WHERE_BLOOMFILTER flag is cleared
//from the loop, but the regFilter value is set to a register that implements
//the Bloom filter.  When regFilter is positive, the
//sqlite3WhereCodeOneLoopStart() will generate code to test the Bloom filter
//and skip the subsequence B-Tree seek if the Bloom filter indicates that
//no matching rows exist.
//This routine may only be called if it has previously been determined that
//the loop would benefit from a Bloom filter, and the WHERE_BLOOMFILTER bit
//is set.
U0 sqlite3ConstructBloomFilter(CWhereInfo *pWInfo, I32 iLevel, CWhereLevel *pLevel, U64 notReady)
{
  I64 addrOnce;  //Address of opening OP_Once
  I64 addrTop;  //Address of OP_Rewind
  I64 addrCont;  //Jump here to skip a row
  CWhereTerm *pTerm;  //For looping over WHERE clause terms
  CWhereTerm *pWCEnd;  //Last WHERE clause term
  CParse *pParse = pWInfo->pParse;  //Parsing context
  CVdbe *v = pParse->pVdbe;  //VDBE under construction
  CWhereLoop *pLoop = pLevel->pWLoop;  //The loop being coded
  I64 iCur;  //Cursor for table getting the filter
  CIndexedExpr *saved_pIdxEpr;  //saved copy of Parse.pIdxEpr
  CIndexedExpr *saved_pIdxPartExpr;  //saved copy of Parse.pIdxPartExpr

  saved_pIdxEpr = pParse->pIdxEpr;
  saved_pIdxPartExpr = pParse->pIdxPartExpr;
  pParse->pIdxEpr = 0;
  pParse->pIdxPartExpr = 0;

  //assert( pLoop!=0 );
  //assert( v!=0 );
  //assert( pLoop->wsFlags & WHERE_BLOOMFILTER );
  //assert( (pLoop->wsFlags & WHERE_IDX_ONLY)==0 );

  addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
  do {
    CSrcList *pTabList;
    CSrcItem *pItem;
    CTable *pTab;
    U64 sz;
    I64 iSrc;
    sqlite3WhereExplainBloomFilter(pParse,pWInfo,pLevel);
    addrCont = sqlite3VdbeMakeLabel(pParse);
    iCur = pLevel->iTabCur;
    pLevel->regFilter = SqI32(++pParse->nMem);

    // The Bloom filter is a Blob held in a register.  Initialize it
    //to zero-filled blob of at least 80K bits, but maybe more if the
    //estimated size of the table is larger.  We could actually
    //measure the size of the table at run-time using OP_Count with
    //P3==1 and use that value to initialize the blob.  But that makes
    //testing complicated.  By basing the blob size on the value in the
    //sqlite_stat1 table, testing is much easier.
    pTabList = pWInfo->pTabList;
    iSrc = pLevel->iFrom;
    pItem = &pTabList->a[iSrc];
    //assert( pItem!=0 );
    pTab = pItem->pSTab;
    //assert( pTab!=0 );
    sz = sqlite3LogEstToInt(pTab->nRowLogEst);
    if (sz < 10000) {
      sz = 10000;
    } else if (sz > 10000000) {
      sz = 10000000;
    }
    //assert( sqlite3WhereLoopBloomable(pLoop) );
    sqlite3VdbeAddOp2(v,OP_Blob,SqI32(sz),pLevel->regFilter);

    addrTop = sqlite3VdbeAddOp1(v,OP_Rewind,iCur);
    pWCEnd = &pWInfo->sWC.a[pWInfo->sWC.nTerm];
    for (pTerm = pWInfo->sWC.a; pTerm < pWCEnd; pTerm++) {
      CExpr *pExpr = pTerm->pExpr;
      if ((pTerm->wtFlags & TERM_VIRTUAL) == 0 && sqlite3ExprIsSingleTableConstraint(pExpr,pTabList,
          iSrc,0)) {
        sqlite3ExprIfFalse(pParse,pTerm->pExpr,addrCont,SQLITE_JUMPIFNULL);
      }
    }
    if (pLoop->wsFlags & WHERE_IPK) {
      I64 r1 = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp2(v,OP_Rowid,iCur,r1);
      sqlite3VdbeAddOp4Int(v,OP_FilterAdd,pLevel->regFilter,0,r1,1);
      sqlite3ReleaseTempReg(pParse,r1);
    } else {
      CIndex *pIdx = pLoop->u.btree.pIndex;
      I64 n = pLoop->u.btree.nEq;
      r1 = sqlite3GetTempRange(pParse,n);
      I64 jj;
      //assert( pIdx!=0 );
      for (jj = 0; jj < n; jj++) {
        //assert( pIdx->pTable==pItem->pSTab );
        sqlite3ExprCodeLoadIndexColumn(pParse,pIdx,iCur,jj,r1 + jj);
      }
      sqlite3VdbeAddOp4Int(v,OP_FilterAdd,pLevel->regFilter,0,r1,n);
      sqlite3ReleaseTempRange(pParse,r1,n);
    }
    sqlite3VdbeResolveLabel(v,addrCont);
    sqlite3VdbeAddOp2(v,OP_Next,pLevel->iTabCur,addrTop + 1);
    sqlite3VdbeJumpHere(v,addrTop);
    pLoop->wsFlags &= -0x400001;
    while (SqI32(++iLevel) < (pWInfo->nLevel | 0)) {
      CSrcItem *pTabItem;
      pLevel = &pWInfo->a[iLevel];
      pTabItem = &pWInfo->pTabList->a[pLevel->iFrom];
      if (pTabItem->fg.jointype & (JT_LEFT | JT_LTORJ)) {
        continue;
      }
      pLoop = pLevel->pWLoop;
      if (pLoop == 0) {
        continue;
      }
      if (pLoop->prereq & notReady) {
        continue;
      }
      if ((pLoop->wsFlags & (WHERE_BLOOMFILTER | WHERE_COLUMN_IN)) == WHERE_BLOOMFILTER) {
        // This is a candidate for bloom-filter pull-down (early evaluation).
        //The test that WHERE_COLUMN_IN is omitted is important, as we are
        //not able to do early evaluation of bloom filters that make use of
        //the IN operator
        break;
      }
    }
  } while (iLevel < (pWInfo->nLevel | 0));
  sqlite3VdbeJumpHere(v,addrOnce);
  pParse->pIdxEpr = saved_pIdxEpr;
  pParse->pIdxPartExpr = saved_pIdxPartExpr;
}

//If it is not NULL, pTerm is a term that provides an upper or lower
//bound on a range scan. Without considering pTerm, it is estimated
//that the scan will visit nNew rows. This function returns the number
//estimated to be visited after taking pTerm into account.
//If the user explicitly specified a likelihood() value for this term,
//then the return value is the likelihood multiplied by the number of
//input rows. Otherwise, this function assumes that an "IS NOT NULL" term
//has a likelihood of 0.50, and any other term a likelihood of 0.25.
I16 whereRangeAdjust(CWhereTerm *pTerm, I16 nNew)
{
  I16 noreg nRet = nNew;
  if (pTerm) {
    if (pTerm->truthProb <= 0) {
      nRet += pTerm->truthProb;
    } else if ((pTerm->wtFlags & TERM_VNULL) == 0) {
      nRet -= 20;
      //assert( 20==sqlite3LogEst(4) );
    }
  }
  return nRet;
}

//This function is used to estimate the number of rows that will be visited
//by scanning an index for a range of values. The range may have an upper
//bound, a lower bound, or both. The WHERE clause terms that set the upper
//and lower bounds are represented by pLower and pUpper respectively. For
//example, assuming that index p is on t1(a):
//  ... FROM t1 WHERE a > ? AND a < ? ...
//                   |_____|   |_____|
//                      |         |
//                    pLower    pUpper
//If either of the upper or lower bound is not present, then NULL is passed in
//place of the corresponding WhereTerm.
//The value in (pBuilder->pNew->u.btree.nEq) is the number of the index
//column subject to the range constraint. Or, equivalently, the number of
//equality constraints optimized by the proposed index scan. For example,
//assuming index p is on t1(a, b), and the SQL query is:
//  ... FROM t1 WHERE a = ? AND b > ? AND b < ? ...
//then nEq is set to 1 (as the range restricted column, b, is the second
//left-most column of the index). Or, if the query is:
//  ... FROM t1 WHERE a > ? AND a < ? ...
//then nEq is set to 0.
//When this function is called, *pnOut is set to the sqlite3LogEst() of the
//number of rows that the index scan is expected to visit without
//considering the range constraints. If nEq is 0, then *pnOut is the number of
//rows in the index. Assuming no error occurs, *pnOut is adjusted (reduced)
//to account for the range constraints pLower and pUpper.
//In the absence of sqlite_stat4 ANALYZE data, or if such data cannot be
//used, a single range inequality reduces the search space by a factor of 4.
//and a pair of constraints (x>? AND x<?) reduces the expected number of
//rows visited by a factor of 64.
I32 whereRangeScanEst(CParse *pParse, CWhereLoopBuilder *pBuilder, CWhereTerm *pLower,
    CWhereTerm *pUpper, CWhereLoop *pLoop)
{
  I64 rc = SQLITE_OK;
  I64 nOut = pLoop->nOut;
  I16 noreg nNew;

  //assert( pLower || pUpper );
  //assert( pUpper==0 || (pUpper->wtFlags & TERM_VNULL)==0 || pParse->nErr>0 );
  nNew = whereRangeAdjust(pLower,SqI16(nOut));
  nNew = whereRangeAdjust(pUpper,nNew);

  // TUNING: If there is both an upper and lower limit and neither limit
  //has an application-defined likelihood(), assume the range is
  //reduced by an additional 75%. This means that, by default, an open-ended
  //range query (e.g. col > ?) is assumed to match 1/4 of the rows in the
  //index. While a closed range (e.g. col BETWEEN ? AND ?) is estimated to
  //match 1/64 of the index.
  if (pLower && pLower->truthProb > 0 && pUpper && pUpper->truthProb > 0) {
    nNew -= 20;
  }

  nOut -= (pLower != 0) + (pUpper != 0);
  if (nNew < 10) {
    nNew = 10;
  }
  if (nNew < nOut) {
    nOut = nNew;
  }

  pLoop->nOut = SqI16(nOut);
  no_warn pParse,pBuilder;
  return rc;
}

//Convert bulk memory into a valid WhereLoop that can be passed
//to whereLoopClear harmlessly.
U0 whereLoopInit(CWhereLoop *p)
{
  p->aLTerm = p->aLTermSpace;
  p->nLTerm = 0;
  p->nLSlot = 3*sizeof(U8 *)/sizeof(U8 *);
  p->wsFlags = 0;
}

//Clear the WhereLoop.u union.  Leave WhereLoop.pLTerm intact.
U0 whereLoopClearUnion(Csqlite3 *db, CWhereLoop *p)
{
  if (p->wsFlags & (WHERE_VIRTUALTABLE | WHERE_AUTO_INDEX)) {
    if ((p->wsFlags & WHERE_VIRTUALTABLE) != 0 && p->u.vtab.needFree) {
      sqlite3_free(p->u.vtab.idxStr);
      p->u.vtab.needFree = 0;
      p->u.vtab.idxStr = 0;
    } else if ((p->wsFlags & WHERE_AUTO_INDEX) != 0 && p->u.btree.pIndex != 0) {
      sqlite3DbFree(db,p->u.btree.pIndex->zColAff);
      sqlite3DbFreeNN(db,p->u.btree.pIndex);
      p->u.btree.pIndex = 0;
    }
  }
}

//Deallocate internal memory used by a WhereLoop object.  Leave the
//object in an initialized state, as if it had been newly allocated.
U0 whereLoopClear(Csqlite3 *db, CWhereLoop *p)
{
  if (p->aLTerm != p->aLTermSpace) {
    sqlite3DbFreeNN(db,p->aLTerm);
    p->aLTerm = p->aLTermSpace;
    p->nLSlot = 3*sizeof(U8 *)/sizeof(U8 *);
  }
  whereLoopClearUnion(db,p);
  p->nLTerm = 0;
  p->wsFlags = 0;
}

//Increase the memory allocation for pLoop->aLTerm[] to be at least n.
I32 whereLoopResize(Csqlite3 *db, CWhereLoop *p, I32 n)
{
  CWhereTerm **paNew;
  if ((p->nLSlot | 0) >= n) {
    return SQLITE_OK;
  }
  n = (n + 7) & -8;
  paNew = sqlite3DbMallocRawNN(db,sizeof(U8 *)*n);
  if (paNew == 0) {
    return SQLITE_NOMEM_BKPT;
  }
  MemCpy(paNew,p->aLTerm,sizeof(U8 *)*p->nLSlot);
  if (p->aLTerm != p->aLTermSpace) {
    sqlite3DbFreeNN(db,p->aLTerm);
  }
  p->aLTerm = paNew;
  p->nLSlot = n;
  return SQLITE_OK;
}

//Transfer content from the second pLoop into the first.
I32 whereLoopXfer(Csqlite3 *db, CWhereLoop *pTo, CWhereLoop *pFrom)
{
  whereLoopClearUnion(db,pTo);
  if (pFrom->nLTerm > pTo->nLSlot && whereLoopResize(db,pTo,pFrom->nLTerm)) {
    MemSet(pTo,0,offset(CWhereLoop.nLSlot));
    return SQLITE_NOMEM_BKPT;
  }
  MemCpy(pTo,pFrom,offset(CWhereLoop.nLSlot));
  MemCpy(pTo->aLTerm,pFrom->aLTerm,pTo->nLTerm*sizeof(U8 *));
  if (pFrom->wsFlags & WHERE_VIRTUALTABLE) {
    pFrom->u.vtab.needFree = 0;
  } else if ((pFrom->wsFlags & WHERE_AUTO_INDEX) != 0) {
    pFrom->u.btree.pIndex = 0;
  }
  return SQLITE_OK;
}

//Delete a WhereLoop object
U0 whereLoopDelete(Csqlite3 *db, CWhereLoop *p)
{
  //assert( db!=0 );
  whereLoopClear(db,p);
  sqlite3DbNNFreeNN(db,p);
}

//Free a WhereInfo structure
U0 whereInfoFree(Csqlite3 *db, CWhereInfo *pWInfo)
{
  //assert( pWInfo!=0 );
  //assert( db!=0 );
  sqlite3WhereClauseClear(&pWInfo->sWC);
  while (pWInfo->pLoops) {
    CWhereLoop *p = pWInfo->pLoops;
    pWInfo->pLoops = p->pNextLoop;
    whereLoopDelete(db,p);
  }
  while (pWInfo->pMemToFree) {
    CWhereMemBlock *pNext = pWInfo->pMemToFree->pNext;
    sqlite3DbNNFreeNN(db,pWInfo->pMemToFree);
    pWInfo->pMemToFree = pNext;
  }
  sqlite3DbNNFreeNN(db,pWInfo);
}

//Return TRUE if X is a proper subset of Y but is of equal or less cost.
//In other words, return true if all constraints of X are also part of Y
//and Y has additional constraints that might speed the search that X lacks
//but the cost of running X is not more than the cost of running Y.
//In other words, return true if the cost relationship between X and Y
//is inverted and needs to be adjusted.
//Case 1:
//  (1a)  X and Y use the same index.
//  (1b)  X has fewer == terms than Y
//  (1c)  Neither X nor Y use skip-scan
//  (1d)  X does not have a a greater cost than Y
//Case 2:
//  (2a)  X has the same or lower cost, or returns the same or fewer rows,
//        than Y.
//  (2b)  X uses fewer WHERE clause terms than Y
//  (2c)  Every WHERE clause term used by X is also used by Y
//  (2d)  X skips at least as many columns as Y
//  (2e)  If X is a covering index, than Y is too
I32 whereLoopCheaperProperSubset(CWhereLoop *pX, CWhereLoop *pY)
{
  I64 i;
  I64 j;
  if (pX->rRun > pY->rRun && pX->nOut > pY->nOut) {
    return 0;
  }  //(1d) and (2a)
  //assert( (pX->wsFlags & WHERE_VIRTUALTABLE)==0 );
  //assert( (pY->wsFlags & WHERE_VIRTUALTABLE)==0 );
  if (pX->u.btree.nEq < pY->u.btree.nEq && pX->u.btree.pIndex == pY->u.btree.pIndex &&
      pX->nSkip == 0 && pY->nSkip == 0) {
    // (1c)
    return 1;  //Case 1 is true
  }
  if (((pX->nLTerm - pX->nSkip) | 0) >= ((pY->nLTerm - pY->nSkip) | 0)) {
    return 0;  //(2b)
  }
  if (pY->nSkip > pX->nSkip) {
    return 0;
  }  //(2d)
  for (i = pX->nLTerm - 1; i >= 0; i--) {
    if (pX->aLTerm[i] == 0) {
      continue;
    }
    for (j = pY->nLTerm - 1; j >= 0; j--) {
      if (pY->aLTerm[j] == pX->aLTerm[i]) {
        break;
      }
    }
    if (j < 0) {
      return 0;
    }  //(2c)
  }
  if ((pX->wsFlags & WHERE_IDX_ONLY) != 0 && (pY->wsFlags & WHERE_IDX_ONLY) == 0) {
    return 0;  //(2e)
  }
  return 1;  //Case 2 is true
}

//Try to adjust the cost and number of output rows of WhereLoop pTemplate
//upwards or downwards so that:
//  (1) pTemplate costs less than any other WhereLoops that are a proper
//      subset of pTemplate
//  (2) pTemplate costs more than any other WhereLoops for which pTemplate
//      is a proper subset.
//To say "WhereLoop X is a proper subset of Y" means that X uses fewer
//WHERE clause terms than Y and that every WHERE clause term used by X is
//also used by Y.
U0 whereLoopAdjustCost(CWhereLoop *p, CWhereLoop *pTemplate)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  if ((pTemplate->wsFlags & WHERE_INDEXED) == 0) {
    return;
  }
  for (; p; p = p->pNextLoop) {
    if (p->iTab != pTemplate->iTab) {
      continue;
    }
    if ((p->wsFlags & WHERE_INDEXED) == 0) {
      continue;
    }
    if (whereLoopCheaperProperSubset(p,pTemplate)) {
      // Adjust pTemplate cost downward so that it is cheaper than its
      //subset p.
      if (p->rRun < pTemplate->rRun) {
        sq_t1 = p->rRun;
      } else {
        sq_t1 = pTemplate->rRun;
      }
      pTemplate->rRun = sq_t1;
      if (p->nOut - 1 < pTemplate->nOut) {
        sq_t2 = p->nOut - 1;
      } else {
        sq_t2 = pTemplate->nOut;
      }
      pTemplate->nOut = sq_t2;
    } else if (whereLoopCheaperProperSubset(pTemplate,p)) {
      // Adjust pTemplate cost upward so that it is costlier than p since
      //pTemplate is a proper subset of p
      if (p->rRun > pTemplate->rRun) {
        sq_t3 = p->rRun;
      } else {
        sq_t3 = pTemplate->rRun;
      }
      pTemplate->rRun = sq_t3;
      if (p->nOut + 1 > pTemplate->nOut) {
        sq_t4 = p->nOut + 1;
      } else {
        sq_t4 = pTemplate->nOut;
      }
      pTemplate->nOut = sq_t4;
    }
  }
}

//Search the list of WhereLoops in *ppPrev looking for one that can be
//replaced by pTemplate.
//Return NULL if pTemplate does not belong on the WhereLoop list.
//In other words if pTemplate ought to be dropped from further consideration.
//If pX is a WhereLoop that pTemplate can replace, then return the
//link that points to pX.
//If pTemplate cannot replace any existing element of the list but needs
//to be added to the list as a new entry, then return a pointer to the
//tail of the list.
CWhereLoop **whereLoopFindLesser(CWhereLoop **ppPrev, CWhereLoop *pTemplate)
{
  CWhereLoop *p;
  for (p = *ppPrev; p; ppPrev = &p->pNextLoop,p = *ppPrev) {
    if (p->iTab != pTemplate->iTab || p->iSortIdx != pTemplate->iSortIdx) {
      // If either the iTab or iSortIdx values for two WhereLoop are different
      //then those WhereLoops need to be considered separately.  Neither is
      //a candidate to replace the other.
      continue;
    }
    // In the current implementation, the rSetup value is either zero
    //or the cost of building an automatic index (NlogN) and the NlogN
    //is the same for compatible WhereLoops.
    //assert( p->rSetup==0 || pTemplate->rSetup==0
    //                 || p->rSetup==pTemplate->rSetup );

    // whereLoopAddBtree() always generates and inserts the automatic index
    //case first.  Hence compatible candidate WhereLoops never have a larger
    //rSetup. Call this SETUP-INVARIANT
    //assert( p->rSetup>=pTemplate->rSetup );

    // Any loop using an application-defined index (or PRIMARY KEY or
    //UNIQUE constraint) with one or more == constraints is better
    //than an automatic index. Unless it is a skip-scan.
    if ((p->wsFlags & WHERE_AUTO_INDEX) != 0 && pTemplate->nSkip == 0 &&
        (pTemplate->wsFlags & WHERE_INDEXED) != 0 && (pTemplate->wsFlags & WHERE_COLUMN_EQ) != 0 &&
            (p->prereq & pTemplate->prereq) == pTemplate->prereq) {
      break;
    }

    // If existing WhereLoop p is better than pTemplate, pTemplate can be
    //discarded.  WhereLoop p is better if:
    //  (1)  p has no more dependencies than pTemplate, and
    //  (2)  p has an equal or lower cost than pTemplate
    if ((p->prereq & pTemplate->prereq) == p->prereq && p->rSetup <= pTemplate->rSetup &&
        p->rRun <= pTemplate->rRun && p->nOut <= pTemplate->nOut) {
      // (2c)
      return 0;  //Discard pTemplate
    }

    // If pTemplate is always better than p, then cause p to be overwritten
    //with pTemplate.  pTemplate is better than p if:
    //  (1)  pTemplate has no more dependencies than p, and
    //  (2)  pTemplate has an equal or lower cost than p.
    if ((p->prereq & pTemplate->prereq) == pTemplate->prereq && p->rRun >= pTemplate->rRun &&
        p->nOut >= pTemplate->nOut) {
      // (2b)
      //assert( p->rSetup>=pTemplate->rSetup );  //SETUP-INVARIANT above
      break;  //Cause p to be overwritten by pTemplate
    }
  }
  return ppPrev;
}

//Insert or replace a WhereLoop entry using the template supplied.
//An existing WhereLoop entry might be overwritten if the new template
//is better and has fewer dependencies.  Or the template will be ignored
//and no insert will occur if an existing WhereLoop is faster and has
//fewer dependencies than the template.  Otherwise a new WhereLoop is
//added based on the template.
//If pBuilder->pOrSet is not NULL then we care about only the
//prerequisites and rRun and nOut costs of the N best loops.  That
//information is gathered in the pBuilder->pOrSet object.  This special
//processing mode is used only for OR clause processing.
//When accumulating multiple loops (when pBuilder->pOrSet is NULL) we
//still might overwrite similar loops with the new template if the
//new template is better.  Loops may be overwritten if the following
//conditions are met:
//   (1)  They have the same iTab.
//   (2)  They have the same iSortIdx.
//   (3)  The template has same or fewer dependencies than the current loop
//   (4)  The template has the same or lower cost than the current loop
I32 whereLoopInsert(CWhereLoopBuilder *pBuilder, CWhereLoop *pTemplate)
{
  CWhereLoop **ppPrev;
  CWhereLoop *p;
  CWhereInfo *pWInfo = pBuilder->pWInfo;
  Csqlite3 *db = pWInfo->pParse->db;
  I64 rc;

  // Stop the search once we hit the query planner search limit
  if (pBuilder->iPlanLimit == 0) {
    if (pBuilder->pOrSet) {
      pBuilder->pOrSet->n = 0;
    }
    return SQLITE_DONE;
  }
  pBuilder->iPlanLimit--;

  whereLoopAdjustCost(pWInfo->pLoops,pTemplate);

  // If pBuilder->pOrSet is defined, then only keep track of the costs
  //and prereqs.
  if (pBuilder->pOrSet != 0) {
    if (pTemplate->nLTerm) {
      whereOrInsert(pBuilder->pOrSet,pTemplate->prereq,pTemplate->rRun,pTemplate->nOut);

    }
    return SQLITE_OK;
  }

  // Look for an existing WhereLoop to replace with pTemplate
  ppPrev = whereLoopFindLesser(&pWInfo->pLoops,pTemplate);

  if (ppPrev == 0) {
    // There already exists a WhereLoop on the list that is better
    //than pTemplate, so just ignore pTemplate

    return SQLITE_OK;
  } else {
    p = *ppPrev;
  }

  // If we reach this point it means that either p[] should be overwritten
  //with pTemplate[] if p[] exists, or if p==NULL then allocate a new
  //WhereLoop and insert it.

  if (p == 0) {
    // Allocate a new WhereLoop to add to the end of the list
    *ppPrev = p = sqlite3DbMallocRawNN(db,sizeof(CWhereLoop));
    if (p == 0) {
      return SQLITE_NOMEM_BKPT;
    }
    whereLoopInit(p);
    p->pNextLoop = 0;
  } else {
    // We will be overwriting WhereLoop p[].  But before we do, first
    //go through the rest of the list and delete any other entries besides
    //p[] that are also supplanted by pTemplate
    CWhereLoop **ppTail = &p->pNextLoop;
    CWhereLoop *pToDel;
    while (*ppTail) {
      ppTail = whereLoopFindLesser(ppTail,pTemplate);
      if (ppTail == 0) {
        break;
      }
      pToDel = *ppTail;
      if (pToDel == 0) {
        break;
      }
      *ppTail = pToDel->pNextLoop;

      whereLoopDelete(db,pToDel);
    }
  }
  rc = whereLoopXfer(db,p,pTemplate);
  if ((p->wsFlags & WHERE_VIRTUALTABLE) == 0) {
    CIndex *pIndex = p->u.btree.pIndex;
    if (pIndex && pIndex->idxType == SQLITE_IDXTYPE_IPK) {
      p->u.btree.pIndex = 0;
    }
  }
  return rc;
}

//Callback for estLikePatternLength().
//If this node is a string literal that is longer pWalker->sz, then set
//pWalker->sz to the byte length of that string literal.
//pWalker->eCode indicates how to count characters:
//   eCode==0     Count as a GLOB pattern
//   eCode==1     Count as a LIKE pattern
I32 exprNodePatternLengthEst(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_STRING) {
    I64 sz = 0;  //Pattern size in bytes
    U8 *z = pExpr->u.zToken;  //The pattern
    I64 c;  //Next character of the pattern
    I64 c1;
    I64 c2;
    I64 c3;  //Wildcards
    if (pWalker->eCode) {
      c1 = '%';
      c2 = '_';
      c3 = 0;
    } else {
      c1 = '*';
      c2 = '?';
      c3 = '[';
    }
    while ((c = *z++) != 0) {
      if (c == c3) {
        if (*z) {
          z++;
        }
        while (*z && *z != ']') {
          z++;
        }
      } else if (c != c1 && c != c2) {
        sz++;
      }
    }
    if (sz > pWalker->u.sz) {
      pWalker->u.sz = sz;
    }
  }
  return WRC_Continue;
}

//Return the length of the longest string literal in the given
//expression.
//eCode indicates how to count characters:
//   eCode==0     Count as a GLOB pattern
//   eCode==1     Count as a LIKE pattern
I32 estLikePatternLength(CExpr *p, U16 eCode)
{
  CWalker w;
  w.u.sz = 0;
  w.eCode = eCode;
  w.xExprCallback = &exprNodePatternLengthEst;
  w.xSelectCallback = &sqlite3SelectWalkFail;

  sqlite3WalkExpr(&w,p);
  return w.u.sz;
}

//Adjust the WhereLoop.nOut value downward to account for terms of the
//WHERE clause that reference the loop but which are not used by an
//index.
//For every WHERE clause term that is not used by the index
//and which has a truth probability assigned by one of the likelihood(),
//likely(), or unlikely() SQL functions, reduce the estimated number
//of output rows by the probability specified.
//TUNING:  For every WHERE clause term that is not used by the index
//and which does not have an assigned truth probability, heuristics
//described below are used to try to estimate the truth probability.
//TODO --> Perhaps this is something that could be improved by better
//table statistics.
//Heuristic 1:  Estimate the truth probability as 93.75%.  The 93.75%
//value corresponds to -1 in LogEst notation, so this means decrement
//the WhereLoop.nOut field for every such WHERE clause term.
//Heuristic 2:  If there exists one or more WHERE clause terms of the
//form "x==EXPR" and EXPR is not a constant 0 or 1, then make sure the
//final output row estimate is no greater than 1/4 of the total number
//of rows in the table.  In other words, assume that x==EXPR will filter
//out at least 3 out of 4 rows.  If EXPR is -1 or 0 or 1, then maybe the
//"x" column is boolean or else -1 or 0 or 1 is a common default value
//on the "x" column and so in that case only cap the output row estimate
//at 1/2 instead of 1/4.
//Heuristic 3:  If there is a LIKE or GLOB (or REGEXP or MATCH) operator
//with a large constant pattern, then reduce the size of the search
//space according to the length of the pattern, under the theory that
//longer patterns are less likely to match.  This heuristic was added
//to give better output-row count estimates when preparing queries for
//the Join-Order Benchmarks.  See forum thread 2026-01-30T09:57:54z
U0 whereLoopOutputAdjust(CWhereClause *pWC, CWhereLoop *pLoop, I16 nRow)
{
  CWhereTerm *pTerm;
  CWhereTerm *pX;
  U64 notAllowed = ~(pLoop->prereq | pLoop->maskSelf);
  I64 i;
  I64 j;
  I64 iReduce = 0;  //pLoop->nOut should not exceed nRow-iReduce

  // Skip all this if the FROM clause of the query is a single table and
  //there is no ORDER BY. In this case it doesn't matter how accurate
  //the WhereLoop.nOut values are.
  if (pWC->pWInfo->pTabList->nSrc <= 1 && pWC->pWInfo->pOrderBy == 0) {
    return;
  }

  //assert( (pLoop->wsFlags & WHERE_AUTO_INDEX)==0 );
  for (i = pWC->nBase,pTerm = pWC->a; i > 0; i--,pTerm++) {
    //assert( pTerm!=0 );
    if ((pTerm->prereqAll & notAllowed) != 0) {
      continue;
    }
    if ((pTerm->prereqAll & pLoop->maskSelf) == 0) {
      continue;
    }
    if ((pTerm->wtFlags & TERM_VIRTUAL) != 0) {
      continue;
    }
    for (j = pLoop->nLTerm - 1; j >= 0; j--) {
      pX = pLoop->aLTerm[j];
      if (pX == 0) {
        continue;
      }
      if (pX == pTerm) {
        break;
      }
      if (pX->iParent >= 0 && &pWC->a[pX->iParent] == pTerm) {
        break;
      }
    }
    if (j < 0) {
      sqlite3ProgressCheck(pWC->pWInfo->pParse);
      if (pLoop->maskSelf == pTerm->prereqAll) {
        // If there are extra terms in the WHERE clause not used by an index
        //that depend only on the table being scanned, and that will tend to
        //cause many rows to be omitted, then mark that table as
        //"self-culling".

        //2022-03-24:  Self-culling only applies if either the extra terms
        //are straight comparison operators that are non-true with NULL
        //operand, or if the loop is not an OUTER JOIN.
        if ((pTerm->eOperator & 0x3f) != 0 ||
            (pWC->pWInfo->pTabList->a[pLoop->iTab].fg.jointype & (JT_LEFT | JT_LTORJ)) == 0) {
          pLoop->wsFlags |= WHERE_SELFCULL;
        }
      }
      if (pTerm->truthProb <= 0) {
        // If a truth probability is specified using the likelihood() hints,
        //then use the probability provided by the application.
        pLoop->nOut += pTerm->truthProb;
      } else {
        // In the absence of explicit truth probabilities, use heuristics to
        //guess a reasonable truth probability.
        CExpr *pOpExpr = pTerm->pExpr;
        pLoop->nOut--;
        if ((pTerm->eOperator & (WO_EQ | WO_IS)) != 0 && (pTerm->wtFlags & TERM_HIGHTRUTH) == 0) {
          // tag-20200224-1
          CExpr *pRight = pOpExpr->pRight;
          CParse *pParse = pWC->pWInfo->pParse;
          I32 k = 0;
          if (sqlite3ExprIsInteger(pRight,&k,pParse,1) && k >= -1 && k <= 1) {
            k = 10;
          } else {
            k = 20;
          }
          if (iReduce < k) {
            pTerm->wtFlags |= TERM_HEURTRUTH;
            iReduce = SqI16(k);
          }
        } else if ((pOpExpr->flags & 256) != 0 && pOpExpr->op == SQTK_FUNCTION) {
          I64 eOp;
          //assert( ExprUseXList(pOpExpr) );
          //assert( pOpExpr->x.pList->nExpr>=2 );
          eOp = sqlite3ExprIsLikeOperator(pOpExpr);
          if (eOp > 0) {
            I64 szPattern;
            CExpr *pRHS = pOpExpr->x.pList->a[0].pExpr;
            eOp = eOp == SQLITE_INDEX_CONSTRAINT_LIKE;
            szPattern = estLikePatternLength(pRHS,eOp & 0xFFFF);
            if (szPattern > 0) {
              pLoop->nOut -= szPattern*2;
            }
          }
        }
      }
    }
  }
  if (pLoop->nOut > nRow - iReduce) {
    pLoop->nOut = nRow - iReduce;
  }
}

//Term pTerm is a vector range comparison operation. The first comparison
//in the vector can be optimized using column nEq of the index. This
//function returns the total number of vector elements that can be used
//as part of the range comparison.
//For example, if the query is:
//  WHERE a = ? AND (b, c, d) > (?, ?, ?)
//and the index:
//  CREATE INDEX ... ON (a, b, c, d, e)
//then this function would be invoked with nEq=1. The value returned in
//this case is 3.
I32 whereRangeVectorLen(CParse *pParse, I32 iCur, CIndex *pIdx, I32 nEq, CWhereTerm *pTerm)
{
  I64 nCmp = sqlite3ExprVectorSize(pTerm->pExpr->pLeft);
  I64 i;

  if (nCmp < pIdx->nColumn - nEq) {
    nCmp = nCmp;
  } else {
    nCmp = pIdx->nColumn - nEq;
  }
  for (i = 1; i < nCmp; i++) {
    // Test if comparison i of pTerm is compatible with column (i+nEq)
    //of the index. If not, exit the loop.
    I64 aff;  //Comparison affinity
    I64 idxaff = 0;  //Indexed columns affinity
    CCollSeq *pColl;  //Comparison collation sequence
    CExpr *pLhs;
    CExpr *pRhs;

    //assert( ExprUseXList(pTerm->pExpr->pLeft) );
    pLhs = pTerm->pExpr->pLeft->x.pList->a[i].pExpr;
    pRhs = pTerm->pExpr->pRight;
    if ((pRhs->flags & 4096) != 0) {
      pRhs = pRhs->x.pSelect->pEList->a[i].pExpr;
    } else {
      pRhs = pRhs->x.pList->a[i].pExpr;
    }

    // Check that the LHS of the comparison is a column reference to
    //the right column of the right source table. And that the sort
    //order of the index column is the same as the sort order of the
    //leftmost index column.
    if (pLhs->op != SQTK_COLUMN || pLhs->iTable != iCur ||
        pLhs->iColumn != pIdx->aiColumn[i + nEq] ||
            pIdx->aSortOrder[i + nEq] != pIdx->aSortOrder[nEq]) {
      break;
    }

    aff = sqlite3CompareAffinity(pRhs,sqlite3ExprAffinity(pLhs));
    idxaff = sqlite3TableColumnAffinity(pIdx->pTable,pLhs->iColumn);
    if (aff != idxaff) {
      break;
    }

    // A column of a sub-select has no collating sequence.
    pRhs = sqlite3VectorFieldCollExpr(pTerm->pExpr->pRight,i);
    if ((pTerm->pExpr->flags & 1024) != 0) {
      CExpr *t = pRhs;
      pRhs = pLhs;
      pLhs = t;
    }
    pColl = sqlite3BinaryCompareCollSeq(pParse,pLhs,pRhs);
    if (pColl == 0) {
      break;
    }
    if (sqlite3StrICmp(pColl->zName,pIdx->azColl[i + nEq])) {
      break;
    }
  }
  return i;
}

//We have so far matched pBuilder->pNew->u.btree.nEq terms of the
//index pIndex. Try to match one more.
//When this function is called, pBuilder->pNew->nOut contains the
//number of rows expected to be visited by filtering using the nEq
//terms only. If it is modified, this value is restored before this
//function returns.
//If pProbe->idxType==SQLITE_IDXTYPE_IPK, that means pIndex is
//a fake index used for the INTEGER PRIMARY KEY.
I32 whereLoopAddBtreeIndex(CWhereLoopBuilder *pBuilder, CSrcItem *pSrc, CIndex *pProbe, I16 nInMul)
{
  CWhereInfo *pWInfo = pBuilder->pWInfo;  //WHERE analyze context
  CParse *pParse = pWInfo->pParse;  //Parsing context
  Csqlite3 *db = pParse->db;  //Database connection malloc context
  CWhereLoop *pNew;  //Template WhereLoop under construction
  CWhereTerm *pTerm;  //A WhereTerm under consideration
  I64 opMask;  //Valid operators for constraints
  CWhereScan scan;  //Iterator for WHERE terms
  U64 saved_prereq;  //Original value of pNew->prereq
  I64 saved_nLTerm;  //Original value of pNew->nLTerm
  I64 saved_nEq;  //Original value of pNew->u.btree.nEq
  I64 saved_nBtm;  //Original value of pNew->u.btree.nBtm
  I64 saved_nTop;  //Original value of pNew->u.btree.nTop
  I64 saved_nSkip;  //Original value of pNew->nSkip
  I64 saved_wsFlags;  //Original value of pNew->wsFlags
  I64 saved_nOut;  //Original value of pNew->nOut
  I64 rc = SQLITE_OK;  //Return code
  I64 rSize;  //Number of rows in the table
  I64 rLogSize;  //Logarithm of table size
  CWhereTerm *pTop = 0;
  CWhereTerm *pBtm = 0;  //Top and bottom range constraints

  pNew = pBuilder->pNew;
  //assert( db->mallocFailed==0 || pParse->nErr>0 );
  if (pParse->nErr) {
    return pParse->rc;
  }

  //assert( (pNew->wsFlags & WHERE_VIRTUALTABLE)==0 );
  //assert( (pNew->wsFlags & WHERE_TOP_LIMIT)==0 );
  if (pNew->wsFlags & WHERE_BTM_LIMIT) {
    opMask = WO_LT | WO_LE;
  } else {
    //assert( pNew->u.btree.nBtm==0 );
    opMask = WO_EQ | WO_IN | WO_GT | WO_GE | WO_LT | WO_LE | WO_ISNULL | WO_IS;
  }
  if (pProbe->bUnordered) {
    opMask &= ~(WO_GT | WO_GE | WO_LT | WO_LE);
  }

  //assert( pNew->u.btree.nEq<pProbe->nColumn );
  //assert( pNew->u.btree.nEq<pProbe->nKeyCol
  //       || pProbe->idxType!=SQLITE_IDXTYPE_PRIMARYKEY );

  saved_nEq = pNew->u.btree.nEq;
  saved_nBtm = pNew->u.btree.nBtm;
  saved_nTop = pNew->u.btree.nTop;
  saved_nSkip = pNew->nSkip;
  saved_nLTerm = pNew->nLTerm;
  saved_wsFlags = pNew->wsFlags;
  saved_prereq = pNew->prereq;
  saved_nOut = pNew->nOut;
  pTerm = whereScanInit(&scan,pBuilder->pWC,pSrc->iCursor,saved_nEq,opMask & 0xFFFFFFFF,pProbe);
  pNew->rSetup = 0;
  rSize = pProbe->aiRowLogEst[0];
  rLogSize = estLog(rSize);
  for (; rc == SQLITE_OK && pTerm != 0; pTerm = whereScanNext(&scan)) {
    I64 eOp = pTerm->eOperator;  //Shorthand for pTerm->eOperator
    I64 rCostIdx;
    I64 nOutUnadjusted;  //nOut before IN() and WHERE adjustments
    I64 nIn = 0;

    if ((eOp == WO_ISNULL || (pTerm->wtFlags & TERM_VNULL) != 0) && indexColumnNotNull(pProbe,
        saved_nEq)) {
      continue;  //ignore IS [NOT] NULL constraints on NOT NULL columns
    }
    if (pTerm->prereqRight & pNew->maskSelf) {
      continue;
    }

    // Do not allow the upper bound of a LIKE optimization range constraint
    //to mix with a lower range bound from some other source
    if ((pTerm->wtFlags & TERM_LIKEOPT) && pTerm->eOperator == WO_LT) {
      continue;
    }

    if ((pSrc->fg.jointype & (JT_LEFT | JT_LTORJ | JT_RIGHT)) != 0 &&
        !constraintCompatibleWithOuterJoin(pTerm,pSrc)) {
      continue;
    }
    if (pProbe->onError != 0 && saved_nEq == pProbe->nKeyCol - 1) {
      pBuilder->bldFlags1 |= SQLITE_BLDF1_UNIQUE;
    } else {
      pBuilder->bldFlags1 |= SQLITE_BLDF1_INDEXED;
    }
    pNew->wsFlags = saved_wsFlags;
    pNew->u.btree.nEq = saved_nEq;
    pNew->u.btree.nBtm = saved_nBtm;
    pNew->u.btree.nTop = saved_nTop;
    pNew->nLTerm = saved_nLTerm;
    if (pNew->nLTerm >= pNew->nLSlot && whereLoopResize(db,pNew,pNew->nLTerm + 1)) {
      break;  //OOM while trying to enlarge the pNew->aLTerm array
    }
    pNew->aLTerm[pNew->nLTerm++] = pTerm;
    pNew->prereq = (saved_prereq | pTerm->prereqRight) & ~pNew->maskSelf;

    //assert( nInMul==0
    //        || (pNew->wsFlags & WHERE_COLUMN_NULL)!=0
    //        || (pNew->wsFlags & WHERE_COLUMN_IN)!=0
    //        || (pNew->wsFlags & WHERE_SKIPSCAN)!=0
    //    );

    if (eOp & WO_IN) {
      CExpr *pExpr = pTerm->pExpr;
      if ((pExpr->flags & 4096) != 0) {
        // "x IN (SELECT ...)":  TUNING: the SELECT returns 25 rows
        I64 i;
        I64 bRedundant = 0;
        nIn = 46;
        //assert( 46==sqlite3LogEst(25) );

        // The expression may actually be of the form (x, y) IN (SELECT...).
        //In this case there is a separate term for each of (x) and (y).
        //However, the nIn multiplier should only be applied once, not once
        //for each such term. The following loop checks that pTerm is the
        //first such term in use, and sets nIn back to 0 if it is not.
        for (i = 0; i < pNew->nLTerm - 1; i++) {
          if (pNew->aLTerm[i] && pNew->aLTerm[i]->pExpr == pExpr) {
            nIn = 0;
            if (pNew->aLTerm[i]->u.x.iField == pTerm->u.x.iField) {
              // Detect when two or more columns of an index match the same
              //column of a vector IN operater, and avoid adding the column
              //to the WhereLoop more than once.  See tag-20250707-01
              //in test/rowvalue.test
              bRedundant = 1;
            }
          }
        }
        if (bRedundant) {
          pNew->nLTerm--;
          continue;
        }
      } else if (pExpr->x.pList && pExpr->x.pList->nExpr) {
        // "x IN (value, value, ...)"
        nIn = sqlite3LogEst(pExpr->x.pList->nExpr);
      }
      if (pProbe->hasStat1 && rLogSize >= 10) {
        I64 M;
        I64 logK;
        I64 x;
        // Let:
        //  N = the total number of rows in the table
        //  K = the number of entries on the RHS of the IN operator
        //  M = the number of rows in the table that match terms to the
        //      to the left in the same index.  If the IN operator is on
        //      the left-most index column, M==N.

        //Given the definitions above, it is better to omit the IN operator
        //from the index lookup and instead do a scan of the M elements,
        //testing each scanned row against the IN operator separately, if:

        //       M*log(K) < K*log(N)

        //Our estimates for M, K, and N might be inaccurate, so we build in
        //a safety margin of 2 (LogEst: 10) that favors using the IN operator
        //with the index, as using an index has better worst-case behavior.
        //If we do not have real sqlite_stat1 data, always prefer to use
        //the index.  Do not bother with this optimization on very small
        //tables (less than 2 rows) as it is pointless in that case.
        M = pProbe->aiRowLogEst[saved_nEq];
        logK = estLog(SqI16(nIn));
        // TUNING             v-----  10 to bias toward indexed IN
        x = SqI16(M + logK + 10 - (nIn + rLogSize));
        if (x >= 0) {
        } else if (nInMul < 2 && (db->dbOptFlags & (1 << (18 - 1))) == 0) {
          pNew->wsFlags |= WHERE_IN_SEEKSCAN;
        } else {
          continue;
        }
      }
      pNew->wsFlags |= WHERE_COLUMN_IN;
    } else if (eOp & (WO_EQ | WO_IS)) {
      I64 iCol = pProbe->aiColumn[saved_nEq];
      pNew->wsFlags |= WHERE_COLUMN_EQ;
      //assert( saved_nEq==pNew->u.btree.nEq );
      if (iCol == XN_ROWID || (iCol >= 0 && nInMul == 0 && saved_nEq == pProbe->nKeyCol - 1)) {
        if (iCol == XN_ROWID || pProbe->uniqNotNull || (pProbe->nKeyCol == 1 && pProbe->onError &&
            (eOp & WO_EQ))) {
          pNew->wsFlags |= WHERE_ONEROW;
        } else {
          pNew->wsFlags |= WHERE_UNQ_WANTED;
        }
      }
      if (scan.iEquiv > 1) {
        pNew->wsFlags |= WHERE_TRANSCONS;
      }
    } else if (eOp & WO_ISNULL) {
      pNew->wsFlags |= WHERE_COLUMN_NULL;
    } else {
      I64 nVecLen = whereRangeVectorLen(pParse,pSrc->iCursor,pProbe,saved_nEq,pTerm);
      if (eOp & (WO_GT | WO_GE)) {
        pNew->wsFlags |= WHERE_COLUMN_RANGE | WHERE_BTM_LIMIT;
        pNew->u.btree.nBtm = nVecLen;
        pBtm = pTerm;
        pTop = 0;
        if (pTerm->wtFlags & TERM_LIKEOPT) {
          // Range constraints that come from the LIKE optimization are
          //always used in pairs.
          pTop = &pTerm[1];
          //assert( (pTop-(pTerm->pWC->a))<pTerm->pWC->nTerm );
          //assert( pTop->wtFlags & TERM_LIKEOPT );
          //assert( pTop->eOperator==WO_LT );
          if (whereLoopResize(db,pNew,pNew->nLTerm + 1)) {
            break;
          }  //OOM
          pNew->aLTerm[pNew->nLTerm++] = pTop;
          pNew->wsFlags |= WHERE_TOP_LIMIT;
          pNew->u.btree.nTop = 1;
        }
      } else {
        //assert( eOp & (WO_LT|WO_LE) );
        pNew->wsFlags |= WHERE_COLUMN_RANGE | WHERE_TOP_LIMIT;
        pNew->u.btree.nTop = nVecLen;
        pTop = pTerm;
        if ((pNew->wsFlags & WHERE_BTM_LIMIT) != 0) {
          pBtm = pNew->aLTerm[pNew->nLTerm - 2];
        } else {
          pBtm = 0;
        }
      }
    }

    // At this point pNew->nOut is set to the number of rows expected to
    //be visited by the index scan before considering term pTerm, or the
    //values of nIn and nInMul. In other words, assuming that all
    //"x IN(...)" terms are replaced with "x = ?". This block updates
    //the value of pNew->nOut to account for pTerm (but not nIn/nInMul).
    //assert( pNew->nOut==saved_nOut );
    if (pNew->wsFlags & WHERE_COLUMN_RANGE) {
      // Adjust nOut using stat4 data. Or, if there is no stat4
      //data, using some other estimate.
      whereRangeScanEst(pParse,pBuilder,pBtm,pTop,pNew);
    } else {
      I64 nEq = ++pNew->u.btree.nEq & 0xFFFF;
      //assert( eOp & (WO_ISNULL|WO_EQ|WO_IN|WO_IS) );

      //assert( pNew->nOut==saved_nOut );
      if (pTerm->truthProb <= 0 && pProbe->aiColumn[saved_nEq] >= 0) {
        //assert( (eOp & WO_IN) || nIn==0 );
        pNew->nOut += pTerm->truthProb;
        pNew->nOut -= nIn;
      } else {
        {
          pNew->nOut += pProbe->aiRowLogEst[nEq] - pProbe->aiRowLogEst[nEq - 1];
          if (eOp & WO_ISNULL) {
            // TUNING: If there is no likelihood() value, assume that a
            //"col IS NULL" expression matches twice as many rows
            //as (col=?).
            pNew->nOut += 10;
          }
        }
      }
    }

    // Set rCostIdx to the estimated cost of visiting selected rows in the
    //index.  The estimate is the sum of two values:
    //  1.  The cost of doing one search-by-key to find the first matching
    //      entry
    //  2.  Stepping forward in the index pNew->nOut times to find all
    //      additional matching entries.
    //assert( pSrc->pSTab->szTabRow>0 );
    if (pProbe->idxType == SQLITE_IDXTYPE_IPK) {
      // The pProbe->szIdxRow is low for an IPK table since the interior
      //pages are small.  Thus szIdxRow gives a good estimate of seek cost.
      //But the leaf pages are full-size, so pProbe->szIdxRow would badly
      //under-estimate the scanning cost.
      rCostIdx = SqI16(pNew->nOut + 16);
    } else {
      rCostIdx = SqI16(pNew->nOut + 1 + 15*pProbe->szIdxRow/pSrc->pSTab->szTabRow);
    }
    rCostIdx = sqlite3LogEstAdd(rLogSize,rCostIdx);

    // Estimate the cost of running the loop.  If all data is coming
    //from the index, then this is just the cost of doing the index
    //lookup and scan.  But if some data is coming out of the main table,
    //we also have to add in the cost of doing pNew->nOut searches to
    //locate the row in the main table that corresponds to the index entry.
    pNew->rRun = rCostIdx;
    if ((pNew->wsFlags & (WHERE_IDX_ONLY | WHERE_IPK | WHERE_EXPRIDX)) == 0) {
      pNew->rRun = sqlite3LogEstAdd(pNew->rRun,SqI16(pNew->nOut + 16));
    }

    nOutUnadjusted = pNew->nOut;
    pNew->rRun += nInMul + nIn;
    pNew->nOut += nInMul + nIn;
    whereLoopOutputAdjust(pBuilder->pWC,pNew,rSize);
    if (pSrc->fg.fromExists) {
      pNew->nOut = 0;
    }
    rc = whereLoopInsert(pBuilder,pNew);

    if (pNew->wsFlags & WHERE_COLUMN_RANGE) {
      pNew->nOut = saved_nOut;
    } else {
      pNew->nOut = nOutUnadjusted;
    }

    if ((pNew->wsFlags & WHERE_TOP_LIMIT) == 0 && pNew->u.btree.nEq < pProbe->nColumn &&
        (pNew->u.btree.nEq < pProbe->nKeyCol || pProbe->idxType != SQLITE_IDXTYPE_PRIMARYKEY)) {
      if (pNew->u.btree.nEq > 3) {
        sqlite3ProgressCheck(pParse);
      }
      whereLoopAddBtreeIndex(pBuilder,pSrc,pProbe,SqI16(nInMul + nIn));
    }
    pNew->nOut = saved_nOut;

  }
  pNew->prereq = saved_prereq;
  pNew->u.btree.nEq = saved_nEq;
  pNew->u.btree.nBtm = saved_nBtm;
  pNew->u.btree.nTop = saved_nTop;
  pNew->nSkip = saved_nSkip;
  pNew->wsFlags = saved_wsFlags;
  pNew->nOut = saved_nOut;
  pNew->nLTerm = saved_nLTerm;

  // Consider using a skip-scan if there are no WHERE clause constraints
  //available for the left-most terms of the index, and if the average
  //number of repeats in the left-most terms is at least 18.

  //The magic number 18 is selected on the basis that scanning 17 rows
  //is almost always quicker than an index seek (even though if the index
  //contains fewer than 2^17 rows we assume otherwise in other parts of
  //the code). And, even if it is not, it should not be too much slower.
  //On the other hand, the extra seeks could end up being significantly
  //more expensive.
  //assert( 42==sqlite3LogEst(18) );
  if (saved_nEq == saved_nSkip && saved_nEq + 1 < pProbe->nKeyCol && saved_nEq == pNew->nLTerm &&
      pProbe->noSkipScan == 0 && pProbe->hasStat1 != 0 && (db->dbOptFlags & (1 << (15 - 1))) == 0 &&
          pProbe->aiRowLogEst[saved_nEq + 1] >= 42 && pSrc->fg.fromExists == 0 &&
              (rc = whereLoopResize(db,pNew,pNew->nLTerm + 1)) == SQLITE_OK) {
    I16 noreg nIter;
    pNew->u.btree.nEq++;
    pNew->nSkip++;
    pNew->aLTerm[pNew->nLTerm++] = 0;
    pNew->wsFlags |= WHERE_SKIPSCAN;
    nIter = pProbe->aiRowLogEst[saved_nEq] - pProbe->aiRowLogEst[saved_nEq + 1];
    pNew->nOut -= nIter;
    // TUNING:  Because uncertainties in the estimates for skip-scan queries,
    //add a 1.375 fudge factor to make skip-scan slightly less likely.
    nIter += 5;
    whereLoopAddBtreeIndex(pBuilder,pSrc,pProbe,SqI16(nIter + nInMul));
    pNew->nOut = saved_nOut;
    pNew->u.btree.nEq = saved_nEq;
    pNew->nSkip = saved_nSkip;
    pNew->wsFlags = saved_wsFlags;
  }

  return rc;
}

//Return True if it is possible that pIndex might be useful in
//implementing the ORDER BY clause in pBuilder.
//Return False if pBuilder does not contain an ORDER BY clause or
//if there is no way for pIndex to be useful in implementing that
//ORDER BY clause.
I32 indexMightHelpWithOrderBy(CWhereLoopBuilder *pBuilder, CIndex *pIndex, I32 iCursor)
{
  CExprList *pOB;
  CExprList *aColExpr;
  I64 ii;
  I64 jj;

  if (pIndex->bUnordered) {
    return 0;
  }
  if ((pOB = pBuilder->pWInfo->pOrderBy) == 0) {
    return 0;
  }
  for (ii = 0; ii < pOB->nExpr; ii++) {
    CExpr *pExpr = sqlite3ExprSkipCollateAndLikely(pOB->a[ii].pExpr);
    if (pExpr == 0) {
      continue;
    }
    if ((pExpr->op == SQTK_COLUMN || pExpr->op == SQTK_AGG_COLUMN) && pExpr->iTable == iCursor) {
      if (pExpr->iColumn < 0) {
        return 1;
      }
      for (jj = 0; jj < (pIndex->nKeyCol | 0); jj++) {
        if (pExpr->iColumn == pIndex->aiColumn[jj]) {
          return 1;
        }
      }
    } else if ((aColExpr = pIndex->aColExpr) != 0) {
      for (jj = 0; jj < (pIndex->nKeyCol | 0); jj++) {
        if (pIndex->aiColumn[jj] != XN_EXPR) {
          continue;
        }
        if (sqlite3ExprCompareSkip(pExpr,aColExpr->a[jj].pExpr,iCursor) == 0) {
          return 1;
        }
      }
    }
  }
  return 0;
}

// Check to see if a partial index with pPartIndexWhere can be used
//in the current query.  Return true if it can be and false if not.
I32 whereUsablePartialIndex(I32 iTab, U8 jointype, CWhereClause *pWC, CExpr *pWhere)
{
  I64 i;
  CWhereTerm *pTerm;
  CParse *pParse;

  if (jointype & JT_LTORJ) {
    return 0;
  }
  pParse = pWC->pWInfo->pParse;
  while (pWhere->op == SQTK_AND) {
    if (!whereUsablePartialIndex(iTab,jointype,pWC,pWhere->pLeft)) {
      return 0;
    }
    pWhere = pWhere->pRight;
  }
  for (i = 0,pTerm = pWC->a; i < pWC->nTerm; i++,pTerm++) {
    CExpr *pExpr;
    pExpr = pTerm->pExpr;
    if ((!((pExpr->flags & 1) != 0) || pExpr->w.iJoin == iTab) && ((jointype & JT_OUTER) == 0 ||
        (pExpr->flags & 1) != 0) && sqlite3ExprImpliesExpr(pParse,pExpr,pWhere,iTab) &&
            !sqlite3ExprImpliesExpr(pParse,pExpr,pWhere,-1) && (pTerm->wtFlags & TERM_VNULL) == 0) {
      return 1;
    }
  }
  return 0;
}

//pIdx is an index containing expressions.  Check it see if any of the
//expressions in the index match the pExpr expression.
I32 exprIsCoveredByIndex(CExpr *pExpr, CIndex *pIdx, I32 iTabCur)
{
  I64 i;
  for (i = 0; i < (pIdx->nColumn | 0); i++) {
    if (pIdx->aiColumn[i] == XN_EXPR && sqlite3ExprCompare(0,pExpr,pIdx->aColExpr->a[i].pExpr,
        iTabCur) == 0) {
      return 1;
    }
  }
  return 0;
}

//Return true if pExpr is a term of the WHERE clause pCk->pWC (not merely
//a copy of such a term) and is identical to one of the AND-connected
//terms of the WHERE clause of partial index pCk->pIdx.  Such a term is
//never evaluated when pCk->pIdx drives the loop, because the
//whereApplyPartialIndexConstraints() routine marks it as already coded.
//Hence any columns used by the term do not need to be in the index.
I32 whereTermImpliedByPartialIndex(CCoveringIndexCheck *pCk, CExpr *pExpr)
{
  CWhereClause *pWC = pCk->pWC;
  CExpr *pPart;
  I64 i;
  for (i = 0; i < pWC->nTerm; i++) {
    if (pWC->a[i].pExpr == pExpr) {
      break;
    }
  }
  if (i >= pWC->nTerm) {
    return 0;
  }
  pPart = pCk->pIdx->pPartIdxWhere;
  while (pPart->op == SQTK_AND) {
    if (sqlite3ExprCompare(0,pExpr,pPart->pRight,pCk->iTabCur) == 0) {
      return 1;
    }
    pPart = pPart->pLeft;
  }
  return sqlite3ExprCompare(0,pExpr,pPart,pCk->iTabCur) == 0;
}

//Information passed in is pWalk->u.pCovIdxCk.  Call it pCk.
//If the Expr node references the table with cursor pCk->iTabCur, then
//make sure that column is covered by the index pCk->pIdx.  We know that
//all columns less than 63 (really BMS-1) are covered, so we don't need
//to check them.  But we do need to check any column at 63 or greater.
//If the index does not cover the column, then set pWalk->eCode to
//non-zero and return WRC_Abort to stop the search.
//If this node does not disprove that the index can be a covering index,
//then just return WRC_Continue, to continue the search.
//If pCk->pIdx contains indexed expressions and one of those expressions
//matches pExpr, then prune the search.
I32 whereIsCoveringIndexWalkCallback(CWalker *pWalk, CExpr *pExpr)
{
  I64 i;  //Loop counter
  CIndex *pIdx;  //The index of interest
  I16 *aiColumn;  //Columns contained in the index
  I64 nColumn;  //Number of columns in the index
  CCoveringIndexCheck *pCk;  //Info about this search

  pCk = pWalk->u.pCovIdxCk;
  pIdx = pCk->pIdx;
  if (pCk->pWC && whereTermImpliedByPartialIndex(pCk,pExpr)) {
    return WRC_Prune;
  }
  if (pExpr->op == SQTK_COLUMN || pExpr->op == SQTK_AGG_COLUMN) {
    // if( pExpr->iColumn<(BMS-1) && pIdx->bHasExpr==0 ) return WRC_Continue;
    if (pExpr->iTable != pCk->iTabCur) {
      return WRC_Continue;
    }
    pIdx = pWalk->u.pCovIdxCk->pIdx;
    aiColumn = pIdx->aiColumn;
    nColumn = pIdx->nColumn;
    for (i = 0; i < nColumn; i++) {
      if (aiColumn[i] == pExpr->iColumn) {
        return WRC_Continue;
      }
    }
    pCk->bUnidx = 1;
    return WRC_Abort;
  } else if (pIdx->bHasExpr && exprIsCoveredByIndex(pExpr,pIdx,pWalk->u.pCovIdxCk->iTabCur)) {
    pCk->bExpr = 1;
    return WRC_Prune;
  }
  return WRC_Continue;
}

//pIdx is an index that covers all of the low-number columns used by
//pWInfo->pSelect (columns from 0 through 62) or an index that has
//expressions terms.  Hence, we cannot determine whether or not it is
//a covering index by using the colUsed bitmasks.  We have to do a search
//to see if the index is covering.  This routine does that search.
//If pWC is not NULL, then pIdx is a partial index and terms of the
//WHERE clause pWC that are implied by the WHERE clause of pIdx are
//ignored, as they will never be evaluated when pIdx drives the loop.
//In this case pIdx might not cover all low-numbered columns used by
//pWInfo->pSelect.
//The return value is one of these:
//     0                The index is definitely not a covering index
//     WHERE_IDX_ONLY   The index is definitely a covering index
//     WHERE_EXPRIDX    The index is likely a covering index, but it is
//                      difficult to determine precisely because of the
//                      expressions that are indexed.  Score it as a
//                      covering index, but still keep the main table open
//                      just in case we need it.
//This routine is an optimization.  It is always safe to return zero.
//But returning one of the other two values when zero should have been
//returned can lead to incorrect bytecode and assertion faults.
U32 whereIsCoveringIndex(CWhereInfo *pWInfo, CIndex *pIdx, I32 iTabCur, CWhereClause *pWC)
{
  I64 i;
  I64 rc;
  CCoveringIndexCheck ck;
  CWalker w;
  if (pWInfo->pSelect == 0) {
    // We don't have access to the full query, so we cannot check to see
    //if pIdx is covering.  Assume it is not.
    return 0;
  }
  if (pIdx->bHasExpr == 0 && pWC == 0) {
    for (i = 0; i < (pIdx->nColumn | 0); i++) {
      if (pIdx->aiColumn[i] >= SqI32(8*8) - 1) {
        break;
      }
    }
    if (i >= (pIdx->nColumn | 0)) {
      // pIdx does not index any columns greater than 62, but we know from
      //colMask that columns greater than 62 are used, so this is not a
      //covering index
      return 0;
    }
  }
  ck.pIdx = pIdx;
  ck.iTabCur = iTabCur;
  ck.pWC = pWC;
  ck.bExpr = 0;
  ck.bUnidx = 0;
  MemSet(&w,0,sizeof(CWalker));
  w.xExprCallback = &whereIsCoveringIndexWalkCallback;
  w.xSelectCallback = &sqlite3SelectWalkNoop;
  w.u.pCovIdxCk = &ck;
  sqlite3WalkSelect(&w,pWInfo->pSelect);
  if (ck.bUnidx) {
    rc = 0;
  } else if (ck.bExpr) {
    rc = WHERE_EXPRIDX;
  } else {
    rc = WHERE_IDX_ONLY;
  }
  return rc & 0xFFFFFFFF;
}

//This is an sqlite3ParserAddCleanup() callback that is invoked to
//free the Parse->pIdxEpr list when the Parse object is destroyed.
U0 whereIndexedExprCleanup(Csqlite3 *db, U8 *pObject)
{
  CIndexedExpr **pp = pObject(CIndexedExpr **);
  while (*pp != 0) {
    CIndexedExpr *p = *pp;
    *pp = p->pIENext;
    sqlite3ExprDelete(db,p->pExpr);
    sqlite3DbFreeNN(db,p);
  }
}

//This function is called for a partial index - one with a WHERE clause - in
//two scenarios. In both cases, it determines whether or not the WHERE
//clause on the index implies that a column of the table may be safely
//replaced by a constant expression. For example, in the following
//SELECT:
//  CREATE INDEX i1 ON t1(b, c) WHERE a=<expr>;
//  SELECT a, b, c FROM t1 WHERE a=<expr> AND b=?;
//The "a" in the select-list may be replaced by <expr>, iff:
//   (a) <expr> is a constant expression, and
//   (b) The (a=<expr>) comparison uses the BINARY collation sequence, and
//   (c) Column "a" has an affinity other than NONE or BLOB.
//If argument pItem is NULL, then pMask must not be NULL. In this case this
//function is being called as part of determining whether or not pIdx
//is a covering index. This function clears any bits in (*pMask)
//corresponding to columns that may be replaced by constants as described
//above.
//Otherwise, if pItem is not NULL, then this function is being called
//as part of coding a loop that uses index pIdx. In this case, add entries
//to the Parse.pIdxPartExpr list for each column that can be replaced
//by a constant.
U0 wherePartIdxExpr(CParse *pParse, CIndex *pIdx, CExpr *pPart, U64 *pMask, I32 iIdxCur,
    CSrcItem *pItem)
{
  //assert( pItem==0 || (pItem->fg.jointype & JT_RIGHT)==0 );
  //assert( (pItem==0 || pMask==0) && (pMask!=0 || pItem!=0) );

  if (pPart->op == SQTK_AND) {
    wherePartIdxExpr(pParse,pIdx,pPart->pRight,pMask,iIdxCur,pItem);
    pPart = pPart->pLeft;
  }

  if (pPart->op == SQTK_EQ || pPart->op == SQTK_IS) {
    CExpr *pLeft = pPart->pLeft;
    CExpr *pRight = pPart->pRight;
    CTable *pLeftTab;  //Table of the left operand
    CColumn *pLeftCol;  //Column of the left operand
    I64 affRight;
    I64 affLeft;

    if (pLeft->op != SQTK_COLUMN) {
      return;
    }
    if (!sqlite3ExprIsConstant(0,pRight)) {
      return;
    }
    if (!sqlite3IsBinary(sqlite3ExprCompareCollSeq(pParse,pPart))) {
      return;
    }
    if (pLeft->iColumn < 0) {
      return;
    }
    pLeftTab = pIdx->pTable;
    pLeftCol = &pLeftTab->aCol[pLeft->iColumn];
    affLeft = pLeftCol->affinity;
    //assert( SQLITE_AFF_BLOB<SQLITE_AFF_TEXT );
    if (affLeft < SQLITE_AFF_TEXT) {
      return;
    }
    affRight = sqlite3ExprAffinity(pRight);
    if (affRight != 0 && affRight != affLeft) {
      return;
    }
    if (pItem) {
      Csqlite3 *db = pParse->db;
      CIndexedExpr *p = sqlite3DbMallocRaw(db,sizeof(CIndexedExpr))(CIndexedExpr *);
      if (p) {
        I64 bNullRow = (pItem->fg.jointype & (JT_LEFT | JT_LTORJ)) != 0;
        pRight = sqlite3ExprDup(db,pRight,0);
        if ((pLeftTab->tabFlags & TF_Strict) != 0) {
          CToken t;
          t.z = sqlite3ColumnType(pLeftCol,0);
          //assert( t.z!=0 );  //Because affLeft>=SQLITE_AFF_TEXT
          t.n = SqI32(SqStrLen(t.z));
          p->pExpr = sqlite3ExprAlloc(db,SQTK_CAST,&t,1);
          sqlite3ExprAttachSubtrees(db,p->pExpr,pRight,0);
        } else {
          p->pExpr = pRight;
        }
        p->iDataCur = pItem->iCursor;
        p->iIdxCur = iIdxCur;
        p->iIdxCol = pLeft->iColumn;
        p->bMaybeNullRow = bNullRow;
        p->pIENext = pParse->pIdxPartExpr;
        p->aff = affLeft;
        pParse->pIdxPartExpr = p;
        if (p->pIENext == 0) {
          U8 *pArg = (&pParse->pIdxPartExpr)(U8 *);
          sqlite3ParserAddCleanup(pParse,&whereIndexedExprCleanup,pArg);
        }
      }
    } else if (pLeft->iColumn < SqI32(8*8) - 1) {
      *pMask &= ~(1 << pLeft->iColumn);
    }
  }
}

//Add all WhereLoop objects for a single table of the join where the table
//is identified by pBuilder->pNew->iTab.  That table is guaranteed to be
//a b-tree table, not a virtual table.
//The costs (WhereLoop.rRun) of the b-tree loops added by this function
//are calculated as follows:
//For a full scan, assuming the table (or index) contains nRow rows:
//    cost = nRow * 3.0                    // full-table scan
//    cost = nRow * K                      // scan of covering index
//    cost = nRow * (K+3.0)                // scan of non-covering index
//where K is a value between 1.1 and 3.0 set based on the relative
//estimated average size of the index and table records.
//For an index scan, where nVisit is the number of index rows visited
//by the scan, and nSeek is the number of seek operations required on
//the index b-tree:
//    cost = nSeek * (log(nRow) + K * nVisit)          // covering index
//    cost = nSeek * (log(nRow) + (K+3.0) * nVisit)    // non-covering index
//Normally, nSeek is 1. nSeek values greater than 1 come about if the
//WHERE clause includes "x IN (....)" terms used in place of "x=?". Or when
//implicit "x IN (SELECT x FROM tbl)" terms are added for skip-scans.
//The estimated values (nRow, nVisit, nSeek) often contain a large amount
//of uncertainty.  For this reason, scoring is designed to pick plans that
//"do the least harm" if the estimates are inaccurate.  For example, a
//log(nRow) factor is omitted from a non-covering index scan in order to
//bias the scoring in favor of using an index, since the worst-case
//performance of using an index is far better than the worst-case performance
//of a full table scan.
I32 whereLoopAddBtree(CWhereLoopBuilder *pBuilder, U64 mPrereq)
{
  I64 sq_t1;
  I64 sq_t2;
  CWhereInfo *pWInfo;  //WHERE analysis context
  CIndex *pProbe;  //An index we are evaluating
  CIndex sPk;  //A fake index object for the primary key
  I16 aiRowEstPk[2];  //The aiRowLogEst[] value for the sPk index
  I16 aiColumnPk = -1;  //The aColumn[] value for the sPk index
  CSrcList *pTabList;  //The FROM clause
  CSrcItem *pSrc;  //The FROM clause btree term to add
  CWhereLoop *pNew;  //Template WhereLoop object
  I64 rc = SQLITE_OK;  //Return code
  I64 iSortIdx;  //Index number
  I64 b;  //A boolean value
  I64 rSize;  //number of rows in the table
  CWhereClause *pWC;  //The parsed WHERE clause
  CTable *pTab;  //Table being queried

  pNew = pBuilder->pNew;
  pWInfo = pBuilder->pWInfo;
  pTabList = pWInfo->pTabList;
  pSrc = pTabList->a + pNew->iTab;
  pTab = pSrc->pSTab;
  pWC = pBuilder->pWC;
  //assert( !IsVirtual(pSrc->pSTab) );

  if (pSrc->fg.isIndexedBy) {
    //assert( pSrc->fg.isCte==0 );
    // An INDEXED BY clause specifies a particular index to use
    pProbe = pSrc->u2.pIBIndex;
  } else if (!((pTab->tabFlags & 128) == 0)) {
    if (pSrc->fg.notIndexed) {
      pProbe = sqlite3PrimaryKeyIndex(pTab);
    } else {
      pProbe = pTab->pIndex;
    }
  } else {
    // There is no INDEXED BY clause.  Create a fake Index object in local
    //variable sPk to represent the rowid primary key index.  Make this
    //fake index the first in a chain of Index objects with all of the real
    //indices to follow
    CIndex *pFirst;  //First of real indices on the table
    MemSet(&sPk,0,sizeof(CIndex));
    sPk.nKeyCol = 1;
    sPk.nColumn = 1;
    sPk.aiColumn = &aiColumnPk;
    sPk.aiRowLogEst = aiRowEstPk;
    sPk.onError = OE_Replace;
    sPk.pTable = pTab;
    sPk.szIdxRow = 3;
    // TUNING:            ^--- Interior rows of IPK table are very small
    sPk.idxType = SQLITE_IDXTYPE_IPK;
    aiRowEstPk[0] = pTab->nRowLogEst;
    aiRowEstPk[1] = 0;
    pFirst = pSrc->pSTab->pIndex;
    sPk.pNext = pFirst;
    pProbe = &sPk;
  }
  rSize = pTab->nRowLogEst;

  // Automatic indexes
  if (!pBuilder->pOrSet && (pWInfo->wctrlFlags & (WHERE_RIGHT_JOIN | WHERE_OR_SUBCLAUSE)) == 0 &&
      (pWInfo->pParse->db->flags & SQLITE_AutoIndex) != 0 && !pSrc->fg.isIndexedBy &&
          !pSrc->fg.notIndexed && !pSrc->fg.isCorrelated && !pSrc->fg.isRecursive &&
              (pSrc->fg.jointype & JT_RIGHT) == 0) {
    // Not the right tab of a RIGHT JOIN
    // Generate auto-index WhereLoops
    I64 rLogSize;  //Logarithm of the number of rows in the table
    CWhereTerm *pTerm;
    CWhereTerm *pWCEnd = pWC->a + pWC->nTerm;
    rLogSize = estLog(rSize);
    for (pTerm = pWC->a; rc == SQLITE_OK && pTerm < pWCEnd; pTerm++) {
      if (pTerm->prereqRight & pNew->maskSelf) {
        continue;
      }
      if (termCanDriveIndex(pTerm,pSrc,0)) {
        pNew->u.btree.nEq = 1;
        pNew->nSkip = 0;
        pNew->u.btree.pIndex = 0;
        pNew->nLTerm = 1;
        pNew->aLTerm[0] = pTerm;
        // TUNING: One-time cost for computing the automatic index is
        //estimated to be X*N*log2(N) where N is the number of rows in
        //the table being indexed and where X is 7 (LogEst=28) for normal
        //tables or 0.5 (LogEst=-10) for views and subqueries.  The value
        //of X is smaller for views and subqueries so that the query planner
        //will be more aggressive about generating automatic indexes for
        //those objects, since there is no opportunity to add schema
        //indexes on subqueries and views.
        pNew->rSetup = rLogSize + rSize;
        if (!(pTab->eTabType == 2) && (pTab->tabFlags & TF_Ephemeral) == 0) {
          pNew->rSetup += 28;
        } else {
          pNew->rSetup -= 25;
          //                 ^^--  Greatly reduced setup cost for auto
          //indexes on ephemeral materializations of views
        }
        if (pNew->rSetup < 0) {
          pNew->rSetup = 0;
        }
        // TUNING: Each index lookup yields 20 rows in the table.  This
        //is more than the usual guess of 10 rows, since we have no way
        //of knowing how selective the index will ultimately be.  It would
        //not be unreasonable to make this value much larger.
        pNew->nOut = 43;
        //assert( 43==sqlite3LogEst(20) );
        pNew->rRun = sqlite3LogEstAdd(rLogSize,pNew->nOut);
        pNew->wsFlags = WHERE_AUTO_INDEX;
        pNew->prereq = mPrereq | pTerm->prereqRight;
        rc = whereLoopInsert(pBuilder,pNew);
      }
    }
  }
  // SQLITE_OMIT_AUTOMATIC_INDEX

  // Loop over all indices. If there was an INDEXED BY clause, then only
  //consider index pProbe.
  for (iSortIdx = 1; rc == SQLITE_OK && pProbe; ) {
    if (pProbe->pPartIdxWhere != 0 && !whereUsablePartialIndex(pSrc->iCursor,pSrc->fg.jointype,pWC,
        pProbe->pPartIdxWhere)) {
      // See ticket [98d973b8f5]
      goto sq_next1;  //Partial index inappropriate for this query
    }
    if (pProbe->bNoQuery) {
      goto sq_next1;
    }
    rSize = pProbe->aiRowLogEst[0];
    pNew->u.btree.nEq = 0;
    pNew->u.btree.nBtm = 0;
    pNew->u.btree.nTop = 0;
    pNew->u.btree.nDistinctCol = 0;
    pNew->nSkip = 0;
    pNew->nLTerm = 0;
    pNew->iSortIdx = 0;
    pNew->rSetup = 0;
    pNew->prereq = mPrereq;
    pNew->nOut = rSize;
    pNew->u.btree.pIndex = pProbe;
    pNew->u.btree.pOrderBy = 0;
    b = indexMightHelpWithOrderBy(pBuilder,pProbe,pSrc->iCursor);

    // The ONEPASS_DESIRED flags never occurs together with ORDER BY
    //assert( (pWInfo->wctrlFlags & WHERE_ONEPASS_DESIRED)==0 || b==0 );
    if (pProbe->idxType == SQLITE_IDXTYPE_IPK) {
      // Integer primary key index
      pNew->wsFlags = WHERE_IPK;

      // Full table scan
      if (b) {
        sq_t1 = iSortIdx;
      } else {
        sq_t1 = 0;
      }
      pNew->iSortIdx = sq_t1;
      // TUNING: Cost of full table scan is 3.0*N.  The 3.0 factor is an
      //extra cost designed to discourage the use of full table scans,
      //since index lookups have better worst-case performance if our
      //stat guesses are wrong.  Reduce the 3.0 penalty slightly
      //(to 2.75) if we have valid STAT4 information for the table.
      //At 2.75, a full table scan is preferred over using an index on
      //a column with just two distinct values where each value has about
      //an equal number of appearances.  Without STAT4 data, we still want
      //to use an index in that case, since the constraint might be for
      //the scarcer of the two values, and in that case an index lookup is
      //better.
      pNew->rRun = rSize + 16;

      whereLoopOutputAdjust(pWC,pNew,rSize);
      if (pSrc->fg.isSubquery) {
        if (pSrc->fg.viaCoroutine) {
          pNew->wsFlags |= WHERE_COROUTINE;
        }
        // Do not set btree.pOrderBy for a recursive CTE. In this case
        //the ORDER BY clause does not determine the overall order that
        //rows are emitted from the CTE in.
        if ((pSrc->u4.pSubq->pSelect->selFlags & SF_Recursive) == 0) {
          pNew->u.btree.pOrderBy = pSrc->u4.pSubq->pSelect->pOrderBy;
        }
      } else if (pSrc->fg.fromExists) {
        pNew->nOut = 0;
      }
      rc = whereLoopInsert(pBuilder,pNew);
      pNew->nOut = rSize;
      if (rc) {
        break;
      }
    } else {
      U64 m;
      CWhereClause *pPartWC = 0;  //WHERE terms that pProbe might imply
      if (pProbe->isCovering) {
        m = 0;
        pNew->wsFlags = WHERE_IDX_ONLY | WHERE_INDEXED;
      } else {
        m = pSrc->colUsed & pProbe->colNotIdxed;
        if (pProbe->pPartIdxWhere && (pWInfo->wctrlFlags & WHERE_OR_SUBCLAUSE) == 0) {
          wherePartIdxExpr(pWInfo->pParse,pProbe,pProbe->pPartIdxWhere,&m,0,0);
          // WHERE clause terms implied by the partial index WHERE clause
          //are not evaluated, so the columns they use need not be in the
          //index.  But this does not apply to outer joins.  See the
          //call to whereApplyPartialIndexConstraints() in wherecode.c.
          if ((pSrc->fg.jointype & (JT_LEFT | JT_LTORJ | JT_RIGHT)) == 0 && pWC == &pWInfo->sWC) {
            pPartWC = pWC;
          }
        }
        pNew->wsFlags = WHERE_INDEXED;
        if (m == 0) {
          if ((pTab->tabFlags & 128) == 0 || pWInfo->pSelect != 0 || sqlite3FaultSim(700)) {
            pNew->wsFlags = WHERE_IDX_ONLY | WHERE_INDEXED;
          }
        } else if (m == (1 << (SqI32(8*8) - 1)) || (pProbe->bHasExpr && !pProbe->bHasVCol) ||
            pPartWC) {
          I64 isCov = whereIsCoveringIndex(pWInfo,pProbe,pSrc->iCursor,pPartWC);
          if (isCov == 0) {
            //assert( m!=0 );
          } else {
            m = 0;
            pNew->wsFlags |= isCov;
            if (isCov & WHERE_IDX_ONLY) {
            } else {
              //assert( isCov==WHERE_EXPRIDX );
            }
          }
        }
      }

      // Full scan via index
      if (b || !((pTab->tabFlags & 128) == 0) || pProbe->pPartIdxWhere != 0 ||
          pSrc->fg.isIndexedBy || (m == 0 && pProbe->bUnordered == 0 &&
              pProbe->szIdxRow < pTab->szTabRow &&
                  (pWInfo->wctrlFlags & WHERE_ONEPASS_DESIRED) == 0 && sqlite3Config.bUseCis &&
                      (pWInfo->pParse->db->dbOptFlags & (1 << (6 - 1))) == 0)) {
        if (b) {
          sq_t2 = iSortIdx;
        } else {
          sq_t2 = 0;
        }
        pNew->iSortIdx = sq_t2;

        // The cost of visiting the index rows is N*K, where K is
        //between 1.1 and 3.0, depending on the relative sizes of the
        //index and table rows.
        pNew->rRun = rSize + 1 + 15*pProbe->szIdxRow/pTab->szTabRow;
        if (m != 0) {
          // If this is a non-covering index scan, add in the cost of
          //doing table lookups.  The cost will be 3x the number of
          //lookups.  Take into account WHERE clause terms that can be
          //satisfied using just the index, and that do not require a
          //table lookup.
          I16 noreg nLookup = rSize + 16;  //Base cost:  N*3
          I64 ii;
          I64 iCur = pSrc->iCursor;
          CWhereClause *pWC2 = &pWInfo->sWC;
          for (ii = 0; ii < pWC2->nTerm; ii++) {
            pTerm = &pWC2->a[ii];
            if (!sqlite3ExprCoveredByIndex(pTerm->pExpr,iCur,pProbe)) {
              break;
            }
            // pTerm can be evaluated using just the index.  So reduce
            //the expected number of table lookups accordingly
            if (pTerm->truthProb <= 0) {
              nLookup += pTerm->truthProb;
            } else {
              nLookup--;
              if (pTerm->eOperator & (WO_EQ | WO_IS)) {
                nLookup -= 19;
              }
            }
          }

          pNew->rRun = sqlite3LogEstAdd(pNew->rRun,nLookup);
        }
        whereLoopOutputAdjust(pWC,pNew,rSize);
        if ((pSrc->fg.jointype & JT_RIGHT) != 0 && pProbe->aColExpr) {
          // Do not do an SCAN of a index-on-expression in a RIGHT JOIN
          //because the cursor used to access the index might not be
          //positioned to the correct row during the right-join no-match
          //loop.
        } else {
          if (pSrc->fg.fromExists) {
            pNew->nOut = 0;
          }
          rc = whereLoopInsert(pBuilder,pNew);
        }
        pNew->nOut = rSize;
        if (rc) {
          break;
        }
      }
    }

    pBuilder->bldFlags1 = 0;
    rc = whereLoopAddBtreeIndex(pBuilder,pSrc,pProbe,0);
    if (pBuilder->bldFlags1 == SQLITE_BLDF1_INDEXED) {
      // If a non-unique index is used, or if a prefix of the key for
      //unique index is used (making the index functionally non-unique)
      //then the sqlite_stat1 data becomes important for scoring the
      //plan
      pTab->tabFlags |= TF_MaybeReanalyze;
    }

sq_next1:
    if (pSrc->fg.isIndexedBy || pSrc->fg.notIndexed) {
      pProbe = 0;
    } else {
      pProbe = pProbe->pNext;
    }
    iSortIdx++;
  }
  return rc;
}

//Add WhereLoop entries to handle OR terms.  This works for either
//btrees or virtual tables.
I32 whereLoopAddOr(CWhereLoopBuilder *pBuilder, U64 mPrereq, U64 mUnusable)
{
  CWhereInfo *pWInfo = pBuilder->pWInfo;
  CWhereClause *pWC;
  CWhereLoop *pNew;
  CWhereTerm *pTerm;
  CWhereTerm *pWCEnd;
  I64 rc = SQLITE_OK;
  I64 iCur;
  CWhereClause tempWC;
  CWhereLoopBuilder sSubBuild;
  CWhereOrSet sSum;
  CWhereOrSet sCur;
  CSrcItem *pItem;

  pWC = pBuilder->pWC;
  pWCEnd = pWC->a + pWC->nTerm;
  pNew = pBuilder->pNew;
  MemSet(&sSum,0,sizeof(CWhereOrSet));
  pItem = pWInfo->pTabList->a + pNew->iTab;
  iCur = pItem->iCursor;

  // The multi-index OR optimization does not work for RIGHT and FULL JOIN
  if (pItem->fg.jointype & JT_RIGHT) {
    return SQLITE_OK;
  }

  for (pTerm = pWC->a; pTerm < pWCEnd && rc == SQLITE_OK; pTerm++) {
    if ((pTerm->eOperator & WO_OR) != 0 && (pTerm->u.pOrInfo->indexable & pNew->maskSelf) != 0 &&
        (!((pTerm->pExpr->flags & 1) != 0) || pTerm->pExpr->w.iJoin == iCur)) {
      CWhereClause *pOrWC = &pTerm->u.pOrInfo->wc;
      CWhereTerm *pOrWCEnd = &pOrWC->a[pOrWC->nTerm];
      CWhereTerm *pOrTerm;
      I64 once = 1;
      I64 i;
      I64 j;

      MemCpy(&sSubBuild,pBuilder,sizeof(CWhereLoopBuilder));
      sSubBuild.pOrSet = &sCur;

      for (pOrTerm = pOrWC->a; pOrTerm < pOrWCEnd; pOrTerm++) {
        if ((pOrTerm->eOperator & WO_AND) != 0) {
          sSubBuild.pWC = &pOrTerm->u.pAndInfo->wc;
        } else if (pOrTerm->leftCursor == iCur) {
          tempWC.pWInfo = pWC->pWInfo;
          tempWC.pOuter = pWC;
          tempWC.op = SQTK_AND;
          tempWC.nTerm = 1;
          tempWC.nBase = 1;
          tempWC.a = pOrTerm;
          sSubBuild.pWC = &tempWC;
        } else {
          continue;
        }
        sCur.n = 0;

        {
          rc = whereLoopAddBtree(&sSubBuild,mPrereq);
        }
        if (rc == SQLITE_OK) {
          rc = whereLoopAddOr(&sSubBuild,mPrereq,mUnusable);
        }
        if (sCur.n == 0) {
          sSum.n = 0;
          break;
        } else if (once) {
          whereOrMove(&sSum,&sCur);
          once = 0;
        } else {
          CWhereOrSet sPrev;
          whereOrMove(&sPrev,&sSum);
          sSum.n = 0;
          for (i = 0; i < (sPrev.n | 0); i++) {
            for (j = 0; j < (sCur.n | 0); j++) {
              whereOrInsert(&sSum,sPrev.a[i].prereq | sCur.a[j].prereq,
                  sqlite3LogEstAdd(sPrev.a[i].rRun,sCur.a[j].rRun),sqlite3LogEstAdd(sPrev.a[i].nOut,
                      sCur.a[j].nOut));
            }
          }
        }
      }
      pNew->nLTerm = 1;
      pNew->aLTerm[0] = pTerm;
      pNew->wsFlags = WHERE_MULTI_OR;
      pNew->rSetup = 0;
      pNew->iSortIdx = 0;
      MemSet(&pNew->u,0,sizeof(CWhereLoop_u));
      for (i = 0; rc == SQLITE_OK && i < (sSum.n | 0); i++) {
        // TUNING: Currently sSum.a[i].rRun is set to the sum of the costs
        //of all sub-scans required by the OR-scan. However, due to rounding
        //errors, it may be that the cost of the OR-scan is equal to its
        //most expensive sub-scan. Add the smallest possible penalty
        //(equivalent to multiplying the cost by 1.07) to ensure that
        //this does not happen. Otherwise, for WHERE clauses such as the
        //following where there is an index on "y":

        //    WHERE likelihood(x=?, 0.99) OR y=?

        //the planner may elect to "OR" together a full-table scan and an
        //index lookup. And other similarly odd results.
        pNew->rRun = sSum.a[i].rRun + 1;
        pNew->nOut = sSum.a[i].nOut;
        pNew->prereq = sSum.a[i].prereq;
        rc = whereLoopInsert(pBuilder,pNew);
      }
    }
  }
  return rc;
}

//Add all WhereLoop objects for all tables
I32 whereLoopAddAll(CWhereLoopBuilder *pBuilder)
{
  CWhereInfo *pWInfo = pBuilder->pWInfo;
  U64 mPrereq = 0;
  U64 mPrior = 0;
  I64 iTab;
  CSrcList *pTabList = pWInfo->pTabList;
  CSrcItem *pItem;
  CSrcItem *pEnd = &pTabList->a[pWInfo->nLevel];
  Csqlite3 *db = pWInfo->pParse->db;
  I64 rc = SQLITE_OK;
  I64 bFirstPastRJ = 0;
  I64 hasRightCrossJoin = 0;
  CWhereLoop *pNew;

  // Loop over the tables in the join, from left to right
  pNew = pBuilder->pNew;

  // Verify that pNew has already been initialized
  //assert( pNew->nLTerm==0 );
  //assert( pNew->wsFlags==0 );
  //assert( pNew->nLSlot>=ArraySize(pNew->aLTermSpace) );
  //assert( pNew->aLTerm!=0 );

  pBuilder->iPlanLimit = SQLITE_QUERY_PLANNER_LIMIT;
  for (iTab = 0,pItem = pTabList->a; pItem < pEnd; iTab++,pItem++) {
    U64 mUnusable = 0;
    pNew->iTab = iTab;
    pBuilder->iPlanLimit += SQLITE_QUERY_PLANNER_LIMIT_INCR;
    pNew->maskSelf = sqlite3WhereGetMask(&pWInfo->sMaskSet,pItem->iCursor);
    if (bFirstPastRJ || (pItem->fg.jointype & (JT_OUTER | JT_CROSS | JT_LTORJ)) != 0) {
      // Add prerequisites to prevent reordering of FROM clause terms
      //across CROSS joins and outer joins.  The bFirstPastRJ boolean
      //prevents the right operand of a RIGHT JOIN from being swapped with
      //other elements even further to the right.

      //The hasRightCrossJoin flag prevent FROM-clause terms from moving
      //from the right side of a LEFT JOIN or CROSS JOIN over to the
      //left side of that same join.  This is a required restriction in
      //the case of LEFT JOIN - an incorrect answer may results if it is
      //not enforced.  This restriction is not required for CROSS JOIN.
      //It is provided merely as a means of controlling join order, under
      //the theory that no real-world queries that care about performance
      //actually use the CROSS JOIN syntax.
      if (pItem->fg.jointype & (JT_LTORJ | JT_CROSS)) {
        hasRightCrossJoin = 1;
      }
      mPrereq |= mPrior;
      bFirstPastRJ = (pItem->fg.jointype & JT_RIGHT) != 0;
    } else if (pItem->fg.fromExists) {
      // joins that result from the EXISTS-to-JOIN optimization should not
      //be moved to the left of any of their dependencies
      CWhereClause *pWC = &pWInfo->sWC;
      CWhereTerm *pTerm;
      I64 i;
      for (i = pWC->nBase,pTerm = pWC->a; i > 0; i--,pTerm++) {
        if ((pNew->maskSelf & pTerm->prereqAll) != 0) {
          mPrereq |= pTerm->prereqAll & (pNew->maskSelf - 1);
        }
      }
    } else if (!hasRightCrossJoin) {
      mPrereq = 0;
    }

    // SQLITE_OMIT_VIRTUALTABLE
    {
      rc = whereLoopAddBtree(pBuilder,mPrereq);
    }
    if (rc == SQLITE_OK && pBuilder->pWC->hasOr) {
      rc = whereLoopAddOr(pBuilder,mPrereq,mUnusable);
    }
    mPrior |= pNew->maskSelf;
    if (rc || db->mallocFailed) {
      if (rc == SQLITE_DONE) {
        // We hit the query planner search limit set by iPlanLimit
        sqlite3_log(SQLITE_WARNING,"abbreviated query algorithm search");
        rc = SQLITE_OK;
      } else {
        break;
      }
    }
  }

  whereLoopClear(db,pNew);
  return rc;
}

// Implementation of the order-by-subquery optimization:
//WhereLoop pLoop, which the iLoop-th term of the nested loop, is really
//a subquery or CTE that has an ORDER BY clause.  See if any of the terms
//in the subquery ORDER BY clause will satisfy pOrderBy from the outer
//query.  Mark off all satisfied terms (by setting bits in *pOBSat) and
//return TRUE if they do.  If not, return false.
//Example:
//   CREATE TABLE t1(a,b,c, PRIMARY KEY(a,b));
//   CREATE TABLE t2(x,y);
//   WITH t3(p,q) AS MATERIALIZED (SELECT x+y, x-y FROM t2 ORDER BY x+y)
//      SELECT * FROM t3 JOIN t1 ON a=q ORDER BY p, b;
//The CTE named "t3" comes out in the natural order of "p", so the first
//first them of "ORDER BY p,b" is satisfied by a sequential scan of "t3"
//and sorting only needs to occur on the second term "b".
//Limitations:
//(1)  The optimization is not applied if the outer ORDER BY contains
//     a COLLATE clause.  The optimization might be applied if the
//     outer ORDER BY uses NULLS FIRST, NULLS LAST, ASC, and/or DESC as
//     long as the subquery ORDER BY does the same.  But if the
//     outer ORDER BY uses COLLATE, even a redundant COLLATE, the
//     optimization is bypassed.
//(2)  The subquery ORDER BY terms must exactly match subquery result
//     columns, and the collations used must match as well.
//(3)  The subquery and outer ORDER BY can be in opposite directions as
//     long as  the subquery is materialized.  If the subquery is
//     implemented as a co-routine, the sort orders must be in the same
//     direction because there is no way to run a co-routine backwards.
I32 wherePathMatchSubqueryOB(CParse *pParse, CWhereLoop *pLoop, I32 iLoop, I32 iCur,
    CExprList *pOrderBy, U64 *pRevMask, U64 *pOBSat, U16 wctrlFlags)
{
  I64 iOB;  //Index into pOrderBy->a[]
  I64 jSub;  //Index into pSubOB->a[]
  I64 rev = 0;  //True if iOB and jSub sort in opposite directions
  I64 revIdx = 0;  //Sort direction for jSub
  CExpr *pOBExpr;  //Current term of outer ORDER BY
  CExprList *pSubOB;  //Complete ORDER BY on the subquery

  pSubOB = pLoop->u.btree.pOrderBy;
  //assert( pSubOB!=0 );
  for (iOB = 0; ((1 << iOB) & *pOBSat) != 0; iOB++) {
  }
  for (jSub = 0; jSub < pSubOB->nExpr && iOB < pOrderBy->nExpr; jSub++,iOB++) {
    CExprList_item *pItem = &pSubOB->a[jSub];
    if (pItem->u.x.iOrderByCol == 0) {
      break;
    }
    pOBExpr = pOrderBy->a[iOB].pExpr;
    if (pOBExpr->op != SQTK_COLUMN && pOBExpr->op != SQTK_AGG_COLUMN) {
      break;
    }
    if (pOBExpr->iTable != iCur) {
      break;
    }
    if (pOBExpr->iColumn != pItem->u.x.iOrderByCol - 1) {
      break;
    }
    if (0 == sqlite3ExprCollSeqMatch(pParse,pOBExpr,pItem->pExpr)) {
      break;
    }
    if ((wctrlFlags & WHERE_GROUPBY) == 0) {
      I64 sfOB = pOrderBy->a[iOB].fg.sortFlags;  //sortFlags for iOB
      I64 sfSub = pItem->fg.sortFlags;  //sortFlags for jSub
      if ((sfSub & KEYINFO_ORDER_BIGNULL) != (sfOB & KEYINFO_ORDER_BIGNULL)) {
        break;
      }
      revIdx = sfSub & KEYINFO_ORDER_DESC;
      if (jSub > 0) {
        if ((rev ^ revIdx) != (sfOB & KEYINFO_ORDER_DESC)) {
          break;
        }
      } else {
        rev = revIdx ^ (sfOB & KEYINFO_ORDER_DESC);
        if (rev) {
          if ((pLoop->wsFlags & WHERE_COROUTINE) != 0) {
            // Cannot run a co-routine in reverse order
            break;
          }
          *pRevMask |= 1 << iLoop;
        }
      }
    }
    *pOBSat |= 1 << iOB;
  }
  return jSub > 0;
}

//Examine a WherePath (with the addition of the extra WhereLoop of the 6th
//parameters) to see if it outputs rows in the requested ORDER BY
//(or GROUP BY) without requiring a separate sort operation.  Return N:
//  N>0:   N terms of the ORDER BY clause are satisfied
//  N==0:  No terms of the ORDER BY clause are satisfied
//  N<0:   Unknown yet how many terms of ORDER BY might be satisfied.
//Note that processing for WHERE_GROUPBY and WHERE_DISTINCTBY is not as
//strict.  With GROUP BY and DISTINCT the only requirement is that
//equivalent rows appear immediately adjacent to one another.  GROUP BY
//and DISTINCT do not require rows to appear in any particular order as long
//as equivalent rows are grouped together.  Thus for GROUP BY and DISTINCT
//the pOrderBy terms can be matched in any order.  With ORDER BY, the
//pOrderBy terms must be matched in strict left-to-right order.
I8 wherePathSatisfiesOrderBy(CWhereInfo *pWInfo, CExprList *pOrderBy, CWherePath *pPath,
    U16 wctrlFlags, U16 nLoop, CWhereLoop *pLast, U64 *pRevMask)
{
  I64 sq_t1;
  U64 sq_t2;
  I64 revSet;  //True if rev is known
  I64 rev;  //Composite sort order
  I64 revIdx;  //Index sort order
  I64 isOrderDistinct;  //All prior WhereLoops are order-distinct
  I64 distinctColumns;  //True if the loop has UNIQUE NOT NULL columns
  I64 isMatch;  //iColumn matches a term of the ORDER BY clause
  U16 noreg eqOpMask;  //Allowed equality operators
  I64 nKeyCol;  //Number of key columns in pIndex
  I64 nColumn;  //Total number of ordered columns in the index
  I64 nOrderBy;  //Number terms in the ORDER BY clause
  I64 iLoop;  //Index of WhereLoop in pPath being processed
  I64 i;
  I64 j;  //Loop counters
  I64 iCur;  //Cursor number for current WhereLoop
  I64 iColumn;  //A column number within table iCur
  CWhereLoop *pLoop = 0;  //Current WhereLoop being processed.
  CWhereTerm *pTerm;  //A single term of the WHERE clause
  CExpr *pOBExpr;  //An expression from the ORDER BY clause
  CCollSeq *pColl;  //COLLATE function from an ORDER BY clause term
  CIndex *pIndex;  //The index associated with pLoop
  Csqlite3 *db = pWInfo->pParse->db;  //Database connection
  U64 obSat = 0;  //Mask of ORDER BY terms satisfied so far
  U64 obDone;  //Mask of all ORDER BY terms
  U64 orderDistinctMask;  //Mask of all well-ordered loops
  U64 ready;  //Mask of inner loops

  //We say the WhereLoop is "one-row" if it generates no more than one
  //row of output.  A WhereLoop is one-row if all of the following are true:
  // (a) All index columns match with WHERE_COLUMN_EQ.
  // (b) The index is unique
  //Any WhereLoop with an WHERE_COLUMN_EQ constraint on the rowid is one-row.
  //Every one-row WhereLoop will have the WHERE_ONEROW bit set in wsFlags.

  //We say the WhereLoop is "order-distinct" if the set of columns from
  //that WhereLoop that are in the ORDER BY clause are different for every
  //row of the WhereLoop.  Every one-row WhereLoop is automatically
  //order-distinct.   A WhereLoop that has no columns in the ORDER BY clause
  //is not order-distinct. To be order-distinct is not quite the same as being
  //UNIQUE since a UNIQUE column or index can have multiple rows that
  //are NULL and NULL values are equivalent for the purpose of order-distinct.
  //To be order-distinct, the columns must be UNIQUE and NOT NULL.

  //The rowid for a table is always UNIQUE and NOT NULL so whenever the
  //rowid appears in the ORDER BY clause, the corresponding WhereLoop is
  //automatically order-distinct.

  //assert( pOrderBy!=0 );
  if (nLoop && (db->dbOptFlags & (1 << (7 - 1))) != 0) {
    return 0;
  }

  nOrderBy = pOrderBy->nExpr & 0xFFFF;
  if (nOrderBy > SqI32(8*8) - 1) {
    return 0;
  }  //Cannot optimize overly large ORDER BYs
  isOrderDistinct = 1;
  obDone = (1 << nOrderBy) - 1;
  orderDistinctMask = 0;
  ready = 0;
  eqOpMask = WO_EQ | WO_IS | WO_ISNULL;
  if (wctrlFlags & (WHERE_ORDERBY_LIMIT | WHERE_ORDERBY_MAX | WHERE_ORDERBY_MIN)) {
    eqOpMask |= WO_IN;
  }
  for (iLoop = 0; isOrderDistinct && obSat < obDone && iLoop <= (nLoop | 0); iLoop++) {
    if (iLoop > 0) {
      ready |= pLoop->maskSelf;
    }
    if (iLoop < (nLoop | 0)) {
      pLoop = pPath->aLoop[iLoop];
      if (wctrlFlags & WHERE_ORDERBY_LIMIT) {
        continue;
      }
    } else {
      pLoop = pLast;
    }
    if (pLoop->wsFlags & WHERE_VIRTUALTABLE) {
      if (pLoop->u.vtab.isOrdered && pWInfo->pOrderBy == pOrderBy) {
        obSat = obDone;
      } else {
        // No further ORDER BY terms may be matched. So this call should
        //return >=0, not -1. Clear isOrderDistinct to ensure it does so.
        isOrderDistinct = 0;
      }
      break;
    }
    iCur = pWInfo->pTabList->a[pLoop->iTab].iCursor;

    // Mark off any ORDER BY term X that is a column in the table of
    //the current loop for which there is term in the WHERE
    //clause of the form X IS NULL or X=? that reference only outer
    //loops.
    for (i = 0; i < nOrderBy; i++) {
      if ((1 << i) & obSat) {
        continue;
      }
      pOBExpr = sqlite3ExprSkipCollateAndLikely(pOrderBy->a[i].pExpr);
      if (pOBExpr == 0) {
        continue;
      }
      if (pOBExpr->op != SQTK_COLUMN && pOBExpr->op != SQTK_AGG_COLUMN) {
        continue;
      }
      if (pOBExpr->iTable != iCur) {
        continue;
      }
      pTerm = sqlite3WhereFindTerm(&pWInfo->sWC,iCur,pOBExpr->iColumn,~ready,eqOpMask,0);
      if (pTerm == 0) {
        continue;
      }
      if (pTerm->eOperator == WO_IN) {
        // IN terms are only valid for sorting in the ORDER BY LIMIT
        //optimization, and then only if they are actually used
        //by the query plan
        //assert( wctrlFlags &
        //               (WHERE_ORDERBY_LIMIT|WHERE_ORDERBY_MIN|WHERE_ORDERBY_MAX) );
        for (j = 0; j < (pLoop->nLTerm | 0) && pTerm != pLoop->aLTerm[j]; j++) {
        }
        if (j >= (pLoop->nLTerm | 0)) {
          continue;
        }
      }
      if ((pTerm->eOperator & (WO_EQ | WO_IS)) != 0 && pOBExpr->iColumn >= 0) {
        CParse *pParse = pWInfo->pParse;
        CCollSeq *pColl1 = sqlite3ExprNNCollSeq(pParse,pOrderBy->a[i].pExpr);
        CExpr *pCExpr = pTerm->pExpr;
        CCollSeq *pColl2 = sqlite3ExprCompareCollSeq(pParse,pCExpr);
        I64 affRight;
        //assert( pColl1 );
        if (pColl2 == 0 || sqlite3StrICmp(pColl1->zName,pColl2->zName)) {
          continue;
        }
        affRight = sqlite3ExprAffinity(pCExpr->pRight);
        // Left operand must be a column, hence always has affinity
        //assert( sqlite3ExprAffinity(pCExpr->pLeft)!=0 );
        if (affRight != 0 && affRight != sqlite3ExprAffinity(pCExpr->pLeft)) {
          continue;  //An affinity conversion would be required
        }
      }
      obSat |= 1 << i;
    }

    if ((pLoop->wsFlags & WHERE_ONEROW) == 0) {
      if (pLoop->wsFlags & WHERE_IPK) {
        if (pLoop->u.btree.pOrderBy && (db->dbOptFlags & (1 << (29 - 1))) == 0 &&
            wherePathMatchSubqueryOB(pWInfo->pParse,pLoop,iLoop,iCur,pOrderBy,pRevMask,&obSat,
                wctrlFlags)) {
          nColumn = 0;
          isOrderDistinct = 0;
        } else {
          nColumn = 1;
        }
        pIndex = 0;
        nKeyCol = 1;
      } else if ((pIndex = pLoop->u.btree.pIndex) == 0 || pIndex->bUnordered) {
        return 0;
      } else {
        nKeyCol = pIndex->nKeyCol;
        nColumn = pIndex->nColumn;
        //assert( nColumn==nKeyCol+1 || !HasRowid(pIndex->pTable) );
        //assert( pIndex->aiColumn[nColumn-1]==XN_ROWID
        //                          || !HasRowid(pIndex->pTable));
        // All relevant terms of the index must also be non-NULL in order
        //for isOrderDistinct to be true.  So the isOrderDistinct value
        //computed here might be a false positive.  Corrections will be
        //made at tag-20210426-1 below
        if (pIndex->onError != 0 && (pLoop->wsFlags & WHERE_SKIPSCAN) == 0) {
          sq_t1 = 1;
        } else {
          sq_t1 = 0;
        }
        isOrderDistinct = sq_t1;
      }

      // Loop through all columns of the index and deal with the ones
      //that are not constrained by == or IN.
      rev = revSet = 0;
      distinctColumns = 0;
      for (j = 0; j < nColumn; j++) {
        I64 bOnce = 1;  //True to run the ORDER BY search loop

        //assert( j>=pLoop->u.btree.nEq
        //            || (pLoop->aLTerm[j]==0)==(j<pLoop->nSkip)
        //        );
        if (j < (pLoop->u.btree.nEq | 0) && j >= (pLoop->nSkip | 0)) {
          I64 eOp = pLoop->aLTerm[j]->eOperator;

          // Skip over == and IS and ISNULL terms.  (Also skip IN terms when
          //doing WHERE_ORDERBY_LIMIT processing).  Except, IS and ISNULL
          //terms imply that the index is not UNIQUE NOT NULL in which case
          //the loop need to be marked as not order-distinct because it can
          //have repeated NULL rows.

          //If the current term is a column of an ((?,?) IN (SELECT...))
          //expression for which the SELECT returns more than one column,
          //check that it is the only column used by this loop. Otherwise,
          //if it is one of two or more, none of the columns can be
          //considered to match an ORDER BY term.
          if ((eOp & eqOpMask) != 0) {
            if (eOp & (WO_ISNULL | WO_IS)) {
              isOrderDistinct = 0;
            }
            continue;
          } else if (eOp & 1) {
            // ALWAYS() justification: eOp is an equality operator due to the
            //j<pLoop->u.btree.nEq constraint above.  Any equality other
            //than WO_IN is captured by the previous "if".  So this one
            //always has to be WO_IN.
            CExpr *pX = pLoop->aLTerm[j]->pExpr;
            for (i = j + 1; i < (pLoop->u.btree.nEq | 0); i++) {
              if (pLoop->aLTerm[i]->pExpr == pX) {
                //assert( (pLoop->aLTerm[i]->eOperator & WO_IN) );
                bOnce = 0;
                break;
              }
            }
          }
        }

        // Get the column number in the table (iColumn) and sort order
        //(revIdx) for the j-th column of the index.
        if (pIndex) {
          iColumn = pIndex->aiColumn[j];
          revIdx = pIndex->aSortOrder[j] & KEYINFO_ORDER_DESC;
          if (iColumn == pIndex->pTable->iPKey) {
            iColumn = XN_ROWID;
          }
        } else {
          iColumn = XN_ROWID;
          revIdx = 0;
        }

        // An unconstrained column that might be NULL means that this
        //WhereLoop is not well-ordered.  tag-20210426-1
        if (isOrderDistinct) {
          if (iColumn >= 0 && j >= (pLoop->u.btree.nEq | 0) &&
              pIndex->pTable->aCol[iColumn].notNull == 0) {
            isOrderDistinct = 0;
          }
          if (iColumn == XN_EXPR) {
            isOrderDistinct = 0;
          }
        }

        // Find the ORDER BY term that corresponds to the j-th column
        //of the index and mark that ORDER BY term having been satisfied.
        isMatch = 0;
        for (i = 0; bOnce && i < nOrderBy; i++) {
          if ((1 << i) & obSat) {
            continue;
          }
          pOBExpr = sqlite3ExprSkipCollateAndLikely(pOrderBy->a[i].pExpr);
          if (pOBExpr == 0) {
            continue;
          }
          if ((wctrlFlags & (WHERE_GROUPBY | WHERE_DISTINCTBY)) == 0) {
            bOnce = 0;
          }
          if (iColumn >= XN_ROWID) {
            if (pOBExpr->op != SQTK_COLUMN && pOBExpr->op != SQTK_AGG_COLUMN) {
              continue;
            }
            if (pOBExpr->iTable != iCur) {
              continue;
            }
            if (pOBExpr->iColumn != iColumn) {
              continue;
            }
          } else {
            CExpr *pIxExpr = pIndex->aColExpr->a[j].pExpr;
            if (sqlite3ExprCompareSkip(pOBExpr,pIxExpr,iCur)) {
              continue;
            }
          }
          if (iColumn != XN_ROWID) {
            pColl = sqlite3ExprNNCollSeq(pWInfo->pParse,pOrderBy->a[i].pExpr);
            if (sqlite3StrICmp(pColl->zName,pIndex->azColl[j]) != 0) {
              continue;
            }
          }
          if (wctrlFlags & WHERE_DISTINCTBY) {
            pLoop->u.btree.nDistinctCol = j + 1;
          }
          isMatch = 1;
          break;
        }
        if (isMatch && (wctrlFlags & WHERE_GROUPBY) == 0) {
          // Make sure the sort order is compatible in an ORDER BY clause.
          //Sort order is irrelevant for a GROUP BY clause.
          if (revSet) {
            if ((rev ^ revIdx) != (pOrderBy->a[i].fg.sortFlags & KEYINFO_ORDER_DESC)) {
              isMatch = 0;
            }
          } else {
            rev = revIdx ^ (pOrderBy->a[i].fg.sortFlags & KEYINFO_ORDER_DESC);
            if (rev) {
              *pRevMask |= 1 << iLoop;
            }
            revSet = 1;
          }
        }
        if (isMatch && (pOrderBy->a[i].fg.sortFlags & KEYINFO_ORDER_BIGNULL)) {
          if (j == (pLoop->u.btree.nEq | 0) && (j < nKeyCol ||
              (pIndex->pTable->tabFlags & 128) == 0 || !(pIndex->idxType == 2))) {
            // If this is the PK of a WITHOUT ROWID table, do not use any
            //field past nKeyCol for a NULLS LAST sort. If ALTER TABLE has
            //been used to add columns to the table, this field may not
            //be present in all records, which causes problems for the seeks
            //used by NULLS LAST sorts.
            pLoop->wsFlags |= WHERE_BIGNULL_SORT;
          } else {
            isMatch = 0;
          }
        }
        if (isMatch) {
          if (iColumn == XN_ROWID) {
            distinctColumns = 1;
          }
          obSat |= 1 << i;
        } else {
          // No match found
          //assert( nKeyCol>0 );
          if (j < nKeyCol) {
            isOrderDistinct = 0;
          }
          break;
        }
      }  //end Loop over all index columns
      if (distinctColumns) {
        isOrderDistinct = 1;
      }
    }  //end-if not one-row

    // Mark off any other ORDER BY terms that reference pLoop
    if (isOrderDistinct) {
      orderDistinctMask |= pLoop->maskSelf;
      for (i = 0; i < nOrderBy; i++) {
        CExpr *p;
        U64 mTerm;
        if ((1 << i) & obSat) {
          continue;
        }
        p = pOrderBy->a[i].pExpr;
        mTerm = sqlite3WhereExprUsage(&pWInfo->sMaskSet,p);
        if (mTerm == 0 && !sqlite3ExprIsConstant(0,p)) {
          continue;
        }
        if ((mTerm & ~orderDistinctMask) == 0) {
          obSat |= 1 << i;
        }
      }
    }
  }  //End the loop over all WhereLoops from outer-most down to inner-most
  if (obSat == obDone) {
    return SqI8(nOrderBy);
  }
  if (!isOrderDistinct) {
    for (i = nOrderBy - 1; i > 0; i--) {
      U64 m;
      if (i < SqI32(8*8)) {
        sq_t2 = (1 << i) - 1;
      } else {
        sq_t2 = 0;
      }
      m = sq_t2;
      if ((obSat & m) == m) {
        return SqI8(i);
      }
    }
    return 0;
  }
  return -1;
}

//If the WHERE_GROUPBY flag is set in the mask passed to sqlite3WhereBegin(),
//the planner assumes that the specified pOrderBy list is actually a GROUP
//BY clause - and so any order that groups rows as required satisfies the
//request.
//Normally, in this case it is not possible for the caller to determine
//whether or not the rows are really being delivered in sorted order, or
//just in some other order that provides the required grouping. However,
//if the WHERE_SORTBYGROUP flag is also passed to sqlite3WhereBegin(), then
//this function may be called on the returned WhereInfo object. It returns
//true if the rows really will be sorted in the specified order, or false
//otherwise.
//For example, assuming:
//  CREATE INDEX i1 ON t1(x, Y);
//then
//  SELECT * FROM t1 GROUP BY x,y ORDER BY x,y;   -- IsSorted()==1
//  SELECT * FROM t1 GROUP BY y,x ORDER BY y,x;   -- IsSorted()==0
I32 sqlite3WhereIsSorted(CWhereInfo *pWInfo)
{
  //assert( pWInfo->wctrlFlags & (WHERE_GROUPBY|WHERE_DISTINCTBY) );
  //assert( pWInfo->wctrlFlags & WHERE_SORTBYGROUP );
  return pWInfo->sorted;
}

//Return the cost of sorting nRow rows, assuming that the keys have
//nOrderby columns and that the first nSorted columns are already in
//order.
I16 whereSortingCost(CWhereInfo *pWInfo, I16 noreg nRow, I32 nOrderBy, I32 nSorted)
{
  // Estimated cost of a full external sort, where N is
  //the number of rows to sort is:

  //  cost = (K * N * log(N)).

  //Or, if the order-by clause has X terms but only the last Y
  //terms are out of order, then block-sorting will reduce the
  //sorting cost to:

  //  cost = (K * N * log(N)) * (Y/X)

  //The constant K is at least 2.0 but will be larger if there are a
  //large number of columns to be sorted, as the sorting time is
  //proportional to the amount of content to be sorted.  The algorithm
  //does not currently distinguish between fat columns (BLOBs and TEXTs)
  //and skinny columns (INTs).  It just uses the number of columns as
  //an approximation for the row width.

  //And extra factor of 2.0 or 3.0 is added to the sorting cost if the sort
  //is built using OP_IdxInsert and OP_Sort rather than with OP_SorterInsert.
  I16 noreg rSortCost;
  I64 nCol;
  //assert( pWInfo->pSelect!=0 );
  //assert( pWInfo->pSelect->pEList!=0 );
  // TUNING: sorting cost proportional to the number of output columns:
  nCol = sqlite3LogEst((pWInfo->pSelect->pEList->nExpr + 59)/30);
  rSortCost = nRow + nCol;
  if (nSorted > 0) {
    // Scale the result by (Y/X)
    rSortCost += sqlite3LogEst((nOrderBy - nSorted)*100/nOrderBy) - 66;
  }

  // Multiple by log(M) where M is the number of output rows.
  //Use the LIMIT for M if it is smaller.  Or if this sort is for
  //a DISTINCT operator, M will be the number of distinct output
  //rows, so fudge it downwards a bit.
  if ((pWInfo->wctrlFlags & WHERE_USE_LIMIT) != 0) {
    rSortCost += 10;  //TUNING: Extra 2.0x if using LIMIT
    if (nSorted != 0) {
      rSortCost += 6;  //TUNING: Extra 1.5x for partial sort
    }
    if (pWInfo->iLimit < nRow) {
      nRow = pWInfo->iLimit;
    }
  } else if (pWInfo->wctrlFlags & WHERE_WANT_DISTINCT) {
    // TUNING: In the sort for a DISTINCT operator, assume that the DISTINCT
    //reduces the number of output rows by a factor of 2
    if (nRow > 10) {
      nRow -= 10;
      //assert( 10==sqlite3LogEst(2) );
    }
  }
  rSortCost += estLog(nRow);
  return rSortCost;
}

//Compute the maximum number of paths in the solver algorithm, for
//queries that have three or more terms in the FROM clause.  Queries with
//two or fewer FROM clause terms are handled by the caller.
//Query planning is NP-hard.  We must limit the number of paths at
//each step of the solver search algorithm to avoid exponential behavior.
//The value returned is a tuning parameter.  Currently the value is:
//    18    for star queries
//    12    otherwise
//For the purposes of this heuristic, a star-query is defined as a query
//with a central "fact" table that is joined against multiple
//"dimension" tables, subject to the following constraints:
//  (aa)  Only a five-way or larger join is considered for this
//        optimization.  If there are fewer than four terms in the FROM
//        clause, this heuristic does not apply.
//  (bb)  The join between the fact table and the dimension tables must
//        be an INNER join.  CROSS and OUTER JOINs do not qualify.
//  (cc)  A table must have 3 or more dimension tables in order to be
//        considered a fact table. (Was 4 prior to 2026-02-10.)
//  (dd)  A table that is a self-join cannot be a dimension table.
//        Dimension tables are joined against fact tables.
//SIDE EFFECT:  (and really the whole point of this subroutine)
//If pWInfo describes a star-query, then the cost for SCANs of dimension
//WhereLoops is increased to be slightly larger than the cost of a SCAN
//in the fact table.  Only SCAN costs are increased.  SEARCH costs are
//unchanged. This heuristic helps keep fact tables in outer loops. Without
//this heuristic, paths with fact tables in outer loops tend to get pruned
//by the mxChoice limit on the number of paths, resulting in poor query
//plans.  See the starschema1.test test module for examples of queries
//that need this heuristic to find good query plans.
//This heuristic can be completely disabled, so that no query is
//considered a star-query, using SQLITE_TESTCTRL_OPTIMIZATION to
//disable the SQLITE_StarQuery optimization.  In the CLI, the command
//to do that is:  ".testctrl opt -starquery".
//HISTORICAL NOTES:
//This optimization was first added on 2024-05-09 by check-in 38db9b5c83d.
//The original optimization reduced the cost and output size estimate for
//fact tables to help them move to outer loops.  But months later (as people
//started upgrading) performance regression reports started caming in,
//including:
//   forum post b18ef983e68d06d1 (2024-12-21)
//   forum post 0025389d0860af82 (2025-01-14)
//   forum post d87570a145599033 (2025-01-17)
//To address these, the criteria for a star-query was tightened to exclude
//cases where the fact and dimensions are separated by an outer join, and
//the affect of star-schema detection was changed to increase the rRun cost
//on just full table scans of dimension tables, rather than reducing costs
//in the all access methods of the fact table.
I32 computeMxChoice(CWhereInfo *pWInfo)
{
  I64 nLoop = pWInfo->nLevel;  //Number of terms in the join
  CWhereLoop *pWLoop;  //For looping over WhereLoops

  // SQLITE_DEBUG

  if (nLoop >= 4 && !pWInfo->bStarDone && (pWInfo->pParse->db->dbOptFlags & (1 << (30 - 1))) == 0) {
    CSrcItem *aFromTabs;  //All terms of the FROM clause
    I64 iFromIdx;  //Term of FROM clause is the candidate fact-table
    U64 m;  //Bitmask for candidate fact-table
    U64 mSelfJoin = 0;  //Tables that cannot be dimension tables
    CWhereLoop *pStart;  //Where to start searching for dimension-tables

    pWInfo->bStarDone = 1;  //Only do this computation once

    // Look for fact tables with three or more dimensions where the
    //dimension tables are not separately from the fact tables by an outer
    //or cross join.  Adjust cost weights if found.
    //assert( !pWInfo->bStarUsed );
    aFromTabs = pWInfo->pTabList->a;
    pStart = pWInfo->pLoops;
    for (iFromIdx = 0,m = 1; iFromIdx < nLoop; iFromIdx++,m <<= 1) {
      I64 nDep = 0;  //Number of dimension tables
      I16 noreg mxRun;  //Maximum SCAN cost of a fact table
      U64 mSeen = 0;  //Mask of dimension tables
      CSrcItem *pFactTab;  //The candidate fact table

      pFactTab = aFromTabs + iFromIdx;
      if ((pFactTab->fg.jointype & (JT_OUTER | JT_CROSS)) != 0) {
        // If the candidate fact-table is the right table of an outer join
        //restrict the search for dimension-tables to be tables to the right
        //of the fact-table.  Constraint (bb)
        if (iFromIdx + 3 > nLoop) {
          break;  //^-- Impossible to reach nDep>=2 - Constraint (cc)
        }
        while (pStart && (pStart->iTab | 0) <= iFromIdx) {
          pStart = pStart->pNextLoop;
        }
      }
      for (pWLoop = pStart; pWLoop; pWLoop = pWLoop->pNextLoop) {
        if ((aFromTabs[pWLoop->iTab].fg.jointype & (JT_OUTER | JT_CROSS)) != 0) {
          break;  //Constraint (bb)
        }
        if ((pWLoop->prereq & m) != 0 && (pWLoop->maskSelf & mSeen) == 0 &&
            (pWLoop->maskSelf & mSelfJoin) == 0) {
          // Not a self-join
          if (aFromTabs[pWLoop->iTab].pSTab == pFactTab->pSTab) {
            mSelfJoin |= m;
          } else {
            nDep++;
            mSeen |= pWLoop->maskSelf;
          }
        }
      }
      if (nDep <= 2) {
        continue;  //Constraint (cc)
      }

      // If we reach this point, it means that pFactTab is a fact table
      //with four or more dimensions connected by inner joins.  Proceed
      //to make cost adjustments.

      pWInfo->bStarUsed = 1;

      // Compute the maximum cost of any WhereLoop for the
      //fact table plus one epsilon
      mxRun = LOGEST_MIN;
      for (pWLoop = pStart; pWLoop; pWLoop = pWLoop->pNextLoop) {
        if ((pWLoop->iTab | 0) < iFromIdx) {
          continue;
        }
        if ((pWLoop->iTab | 0) > iFromIdx) {
          break;
        }
        if (pWLoop->rRun > mxRun) {
          mxRun = pWLoop->rRun;
        }
      }
      if (mxRun < LOGEST_MAX) {
        mxRun++;
      }

      // Increase the cost of table scans for dimension tables to be
      //slightly more than the maximum cost of the fact table
      for (pWLoop = pStart; pWLoop; pWLoop = pWLoop->pNextLoop) {
        if ((pWLoop->maskSelf & mSeen) == 0) {
          continue;
        }
        if (pWLoop->nLTerm) {
          continue;
        }
        if (pWLoop->rRun < mxRun) {
          // WHERETRACE_ENABLED
          pWLoop->rRun = mxRun;
        }
      }
    }

  }
  if (pWInfo->bStarUsed) {
    return 18;  //TUNING: Preserve 18 paths for star-queries
  } else {
    return 12;  //TUNING: Preserve 12 paths for others
  }
}

//Two WhereLoop objects, pCandidate and pBaseline, are known to have the
//same cost.  Look deep into each to see if pCandidate is even slightly
//better than pBaseline.  Return false if it is, if pCandidate is is preferred.
//Return true if pBaseline is preferred or if we cannot tell the difference.
//   Result       Meaning
//   --------     ----------------------------------------------------------
//   true         We cannot tell the difference in pCandidate and pBaseline
//   false        pCandidate seems like a better choice than pBaseline
I32 whereLoopIsNoBetter(CWhereLoop *pCandidate, CWhereLoop *pBaseline)
{
  if ((pCandidate->wsFlags & WHERE_INDEXED) == 0) {
    return 1;
  }
  if ((pBaseline->wsFlags & WHERE_INDEXED) == 0) {
    return 1;
  }
  if (pCandidate->u.btree.pIndex->szIdxRow < pBaseline->u.btree.pIndex->szIdxRow) {
    return 0;
  }
  return 1;
}

//Given the list of WhereLoop objects at pWInfo->pLoops, this routine
//attempts to find the lowest cost path that visits each WhereLoop
//once.  This path is then loaded into the pWInfo->a[].pWLoop fields.
//Assume that the total number of output rows that will need to be sorted
//will be nRowEst (in the 10*log2 representation).  Or, ignore sorting
//costs if nRowEst==0.
//Return SQLITE_OK on success or SQLITE_NOMEM of a memory allocation
//error occurs.
I32 wherePathSolver(CWhereInfo *pWInfo, I16 nRowEst)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 mxChoice;  //Maximum number of simultaneous paths tracked
  I64 nLoop;  //Number of terms in the join
  CParse *pParse;  //Parsing context
  I64 iLoop;  //Loop counter over the terms of the join
  I64 ii;
  I64 jj;  //Loop counters
  I64 mxI = 0;  //Index of next entry to replace
  I64 nOrderBy;  //Number of ORDER BY clause terms
  I64 mxCost = 0;  //Maximum cost of a set of paths
  I64 mxUnsort = 0;  //Maximum unsorted cost of a set of path
  I64 nTo;
  I64 nFrom;  //Number of valid entries in aTo[] and aFrom[]
  CWherePath *aFrom;  //All nFrom paths at the previous level
  CWherePath *aTo;  //The nTo best paths at the current level
  CWherePath *pFrom;  //An element of aFrom[] that we are working on
  CWherePath *pTo;  //An element of aTo[] that we are working on
  CWhereLoop *pWLoop;  //One of the WhereLoop objects
  CWhereLoop **pX;  //Used to divy up the pSpace memory
  I16 *aSortCost = 0;  //Sorting and partial sorting costs
  U8 *pSpace;  //Temporary memory used by this routine
  I64 nSpace;  //Bytes of space allocated at pSpace

  pParse = pWInfo->pParse;
  nLoop = pWInfo->nLevel;
  // TUNING: mxChoice is the maximum number of possible paths to preserve
  //at each step.  Based on the number of loops in the FROM clause:

  //    nLoop      mxChoice
  //    -----      --------
  //      1            1            // the most common case
  //      2            5
  //      3+        12 or 18        // see computeMxChoice()
  if (nLoop <= 1) {
    mxChoice = 1;
  } else if (nLoop == 2) {
    mxChoice = 5;
  } else if (pParse->nErr) {
    mxChoice = 1;
  } else {
    mxChoice = computeMxChoice(pWInfo);
  }
  //assert( nLoop<=pWInfo->pTabList->nSrc );

  // If nRowEst is zero and there is an ORDER BY clause, ignore it. In this
  //case the purpose of this call is to estimate the number of rows returned
  //by the overall query. Once this estimate has been obtained, the caller
  //will invoke this function a second time, passing the estimate as the
  //nRowEst parameter.
  if (pWInfo->pOrderBy == 0 || nRowEst == 0) {
    nOrderBy = 0;
  } else {
    nOrderBy = pWInfo->pOrderBy->nExpr;
  }

  // Allocate and initialize space for aTo, aFrom and aSortCost[]
  nSpace = SqI32((sizeof(CWherePath) + sizeof(U8 *)*nLoop)*mxChoice*2);
  nSpace = SqI32(nSpace + 2*nOrderBy);
  pSpace = sqlite3DbMallocRawNN(pParse->db,nSpace);
  if (pSpace == 0) {
    return SQLITE_NOMEM_BKPT;
  }
  aTo = pSpace(CWherePath *);
  aFrom = aTo + mxChoice;
  MemSet(aFrom,0,sizeof(CWherePath));
  pX = (aFrom + mxChoice)(CWhereLoop **);
  for (ii = mxChoice*2,pFrom = aTo; ii > 0; ii--,pFrom++,pX += nLoop) {
    pFrom->aLoop = pX;
  }
  if (nOrderBy) {
    // If there is an ORDER BY clause and it is not being ignored, set up
    //space for the aSortCost[] array. Each element of the aSortCost array
    //is either zero - meaning it has not yet been initialized - or the
    //cost of sorting nRowEst rows of data where the first X terms of
    //the ORDER BY clause are already in order, where X is the array
    //index.
    aSortCost = pX(I16 *);
    MemSet(aSortCost,0,2*nOrderBy);
  }
  //assert( aSortCost==0 || &pSpace[nSpace]==(char*)&aSortCost[nOrderBy] );
  //assert( aSortCost!=0 || &pSpace[nSpace]==(char*)pX );

  // Seed the search with a single WherePath containing zero WhereLoops.

  //TUNING: Do not let the number of iterations go above 28.  If the cost
  //of computing an automatic index is not paid back within the first 28
  //rows, then do not use the automatic index.
  if (pParse->nQueryLoop < 48) {
    sq_t1 = pParse->nQueryLoop;
  } else {
    sq_t1 = 48;
  }
  aFrom[0].nRow = sq_t1;
  //assert( 48==sqlite3LogEst(28) );
  nFrom = 1;
  //assert( aFrom[0].isOrdered==0 );
  if (nOrderBy) {
    // If nLoop is zero, then there are no FROM terms in the query. Since
    //in this case the query may return a maximum of one row, the results
    //are already in the requested order. Set isOrdered to nOrderBy to
    //indicate this. Or, if nLoop is greater than zero, set isOrdered to
    //-1, indicating that the result set may or may not be ordered,
    //depending on the loops added to the current plan.
    if (nLoop > 0) {
      sq_t2 = -1;
    } else {
      sq_t2 = nOrderBy;
    }
    aFrom[0].isOrdered = sq_t2;
  }

  // Compute successively longer WherePaths using the previous generation
  //of WherePaths as the basis for the next.  Keep track of the mxChoice
  //best paths at each generation
  for (iLoop = 0; iLoop < nLoop; iLoop++) {
    nTo = 0;
    for (ii = 0,pFrom = aFrom; ii < nFrom; ii++,pFrom++) {
      for (pWLoop = pWInfo->pLoops; pWLoop; pWLoop = pWLoop->pNextLoop) {
        I64 nOut;  //Rows visited by (pFrom+pWLoop)
        I64 rCost;  //Cost of path (pFrom+pWLoop)
        I16 noreg rUnsort;  //Unsorted cost of (pFrom+pWLoop)
        I64 isOrdered;  //isOrdered for (pFrom+pWLoop)
        U64 maskNew;  //Mask of src visited by (..)
        U64 revMask;  //Mask of rev-order loops for (..)

        if ((pWLoop->prereq & ~pFrom->maskLoop) != 0) {
          continue;
        }
        if ((pWLoop->maskSelf & pFrom->maskLoop) != 0) {
          continue;
        }
        if ((pWLoop->wsFlags & WHERE_AUTO_INDEX) != 0 && pFrom->nRow < 3) {
          // Do not use an automatic index if the this loop is expected
          //to run less than 1.25 times.  It is tempting to also exclude
          //automatic index usage on an outer loop, but sometimes an automatic
          //index is useful in the outer loop of a correlated subquery.
          //assert( 10==sqlite3LogEst(2) );
          continue;
        }

        // At this point, pWLoop is a candidate to be the next loop.
        //Compute its cost
        rUnsort = pWLoop->rRun + pFrom->nRow;
        if (pWLoop->rSetup) {
          rUnsort = sqlite3LogEstAdd(pWLoop->rSetup,rUnsort);
        }
        rUnsort = sqlite3LogEstAdd(rUnsort,pFrom->rUnsort);
        nOut = SqI16(pFrom->nRow + pWLoop->nOut);
        maskNew = pFrom->maskLoop | pWLoop->maskSelf;
        isOrdered = pFrom->isOrdered;
        if (isOrdered < 0) {
          revMask = 0;
          isOrdered = wherePathSatisfiesOrderBy(pWInfo,pWInfo->pOrderBy,pFrom,pWInfo->wctrlFlags,
              iLoop & 0xFFFF,pWLoop,&revMask);
        } else {
          revMask = pFrom->revLoop;
        }
        if (isOrdered >= 0 && isOrdered < nOrderBy) {
          if (aSortCost[isOrdered] == 0) {
            aSortCost[isOrdered] = whereSortingCost(pWInfo,nRowEst,nOrderBy,isOrdered);
          }
          // TUNING:  Add a small extra penalty (3) to sorting as an
          //extra encouragement to the query planner to select a plan
          //where the rows emerge in the correct order without any sorting
          //required.
          rCost = SqI16(sqlite3LogEstAdd(rUnsort,aSortCost[isOrdered]) + 3);

        } else {
          rCost = rUnsort;
          rUnsort -= 2;  //TUNING:  Slight bias to no-sort plans
        }

        // Check to see if pWLoop should be added to the set of
        //mxChoice best-so-far paths.

        //First look for an existing path among best-so-far paths
        //that:
        //    (1) covers the same set of loops, and
        //    (2) has a compatible isOrdered value.

        //"Compatible isOrdered value" means either
        //    (A) both have isOrdered==-1, or
        //    (B) both have isOrder>=0, or
        //    (C) ordering does not matter because this is the last round
        //        of the solver.

        //The term "((pTo->isOrdered^isOrdered)&0x80)==0" is equivalent
        //to (pTo->isOrdered==(-1))==(isOrdered==(-1))" for the range
        //of legal values for isOrdered, -1..64.
        for (jj = 0,pTo = aTo; jj < nTo; jj++,pTo++) {
          if (pTo->maskLoop == maskNew && (((pTo->isOrdered ^ isOrdered) & 0x80) == 0 ||
              iLoop == nLoop - 1)) {
            break;
          }
        }
        if (jj >= nTo) {
          // None of the existing best-so-far paths match the candidate.
          if (nTo >= mxChoice && (rCost > mxCost || (rCost == mxCost && rUnsort >= mxUnsort))) {
            // The current candidate is no better than any of the mxChoice
            //paths currently in the best-so-far buffer.  So discard
            //this candidate as not viable.

            continue;
          }
          // If we reach this points it means that the new candidate path
          //needs to be added to the set of best-so-far paths.
          if (nTo < mxChoice) {
            // Increase the size of the aTo set by one
            jj = nTo++;
          } else {
            // New path replaces the prior worst to keep count below mxChoice
            jj = mxI;
          }
          pTo = &aTo[jj];

          // Control reaches here if best-so-far path pTo=aTo[jj] covers the
          //same set of loops and has the same isOrdered setting as the
          //candidate path.  Check to see if the candidate should replace
          //pTo or if the candidate should be skipped.
          //The conditional is an expanded vector comparison equivalent to:
          //  (pTo->rCost,pTo->nRow,pTo->rUnsort) <= (rCost,nOut,rUnsort)
          // Control reaches here if the candidate path is better than the
          //pTo path.  Replace pTo with the candidate.
        } else if (pTo->rCost < rCost || (pTo->rCost == rCost && pTo->nRow < nOut) ||
            (pTo->rCost == rCost && pTo->nRow == nOut && pTo->rUnsort < rUnsort) ||
                (pTo->rCost == rCost && pTo->nRow == nOut && pTo->rUnsort == rUnsort &&
                    whereLoopIsNoBetter(pWLoop,pTo->aLoop[iLoop]))) {
          // Discard the candidate path from further consideration
          continue;
        }
        // pWLoop is a winner.  Add it to the set of best so far
        pTo->maskLoop = pFrom->maskLoop | pWLoop->maskSelf;
        pTo->revLoop = revMask;
        pTo->nRow = nOut;
        pTo->rCost = rCost;
        pTo->rUnsort = rUnsort;
        pTo->isOrdered = isOrdered;
        MemCpy(pTo->aLoop,pFrom->aLoop,sizeof(U8 *)*iLoop);
        pTo->aLoop[iLoop] = pWLoop;
        if (nTo >= mxChoice) {
          mxI = 0;
          mxCost = aTo[0].rCost;
          mxUnsort = aTo[0].nRow;
          for (jj = 1,pTo = &aTo[1]; jj < mxChoice; jj++,pTo++) {
            if (pTo->rCost > mxCost || (pTo->rCost == mxCost && pTo->rUnsort > mxUnsort)) {
              mxCost = pTo->rCost;
              mxUnsort = pTo->rUnsort;
              mxI = jj;
            }
          }
        }
      }
    }

    // Swap the roles of aFrom and aTo for the next generation
    pFrom = aTo;
    aTo = aFrom;
    aFrom = pFrom;
    nFrom = nTo;
  }

  if (nFrom == 0) {
    sqlite3ErrorMsg(pParse,"no query solution");
    sqlite3DbFreeNN(pParse->db,pSpace);
    return SQLITE_ERROR;
  }

  // Only one path is available, which is the best path
  //assert( nFrom==1 );
  pFrom = aFrom;

  //assert( pWInfo->nLevel==nLoop );
  // Load the lowest cost path into pWInfo
  for (iLoop = 0; iLoop < nLoop; iLoop++) {
    CWhereLevel *pLevel = pWInfo->a + iLoop;
    pLevel->pWLoop = pWLoop = pFrom->aLoop[iLoop];
    pLevel->iFrom = pWLoop->iTab;
    pLevel->iTabCur = pWInfo->pTabList->a[pLevel->iFrom].iCursor;
  }
  if ((pWInfo->wctrlFlags & WHERE_WANT_DISTINCT) != 0 &&
      (pWInfo->wctrlFlags & WHERE_DISTINCTBY) == 0 && pWInfo->eDistinct == WHERE_DISTINCT_NOOP &&
          nRowEst) {
    U64 notUsed;
    I64 rc = wherePathSatisfiesOrderBy(pWInfo,pWInfo->pResultSet,pFrom,WHERE_DISTINCTBY,
        (nLoop - 1) & 0xFFFF,pFrom->aLoop[nLoop - 1],&notUsed);
    if (rc == pWInfo->pResultSet->nExpr) {
      pWInfo->eDistinct = WHERE_DISTINCT_ORDERED;
    }
  }
  pWInfo->bOrderedInnerLoop = 0;
  if (pWInfo->pOrderBy) {
    pWInfo->nOBSat = pFrom->isOrdered;
    if (pWInfo->wctrlFlags & WHERE_DISTINCTBY) {
      if (pFrom->isOrdered == pWInfo->pOrderBy->nExpr) {
        pWInfo->eDistinct = WHERE_DISTINCT_ORDERED;
      }
      // vvv--- See check-in [12ad822d9b827777] on 2023-03-16 ---vvv
      //assert( pWInfo->pSelect->pOrderBy==0
      //           || pWInfo->nOBSat <= pWInfo->pSelect->pOrderBy->nExpr );
    } else {
      pWInfo->revMask = pFrom->revLoop;
      if (pWInfo->nOBSat <= 0) {
        pWInfo->nOBSat = 0;
        if (nLoop > 0) {
          I64 wsFlags = pFrom->aLoop[nLoop - 1]->wsFlags;
          if ((wsFlags & WHERE_ONEROW) == 0 &&
              (wsFlags & (WHERE_IPK | WHERE_COLUMN_IN)) != (WHERE_IPK | WHERE_COLUMN_IN)) {
            U64 m = 0;
            rc = wherePathSatisfiesOrderBy(pWInfo,pWInfo->pOrderBy,pFrom,WHERE_ORDERBY_LIMIT,
                (nLoop - 1) & 0xFFFF,pFrom->aLoop[nLoop - 1],&m);
            if (rc == pWInfo->pOrderBy->nExpr) {
              pWInfo->bOrderedInnerLoop = 1;
              pWInfo->revMask = m;
            }
          }
        }
      } else if (nLoop && pWInfo->nOBSat == 1 &&
          (pWInfo->wctrlFlags & (WHERE_ORDERBY_MIN | WHERE_ORDERBY_MAX)) != 0) {
        pWInfo->bOrderedInnerLoop = 1;
      }
    }
    if ((pWInfo->wctrlFlags & WHERE_SORTBYGROUP) && pWInfo->nOBSat == pWInfo->pOrderBy->nExpr &&
        nLoop > 0) {
      revMask = 0;
      I64 nOrder = wherePathSatisfiesOrderBy(pWInfo,pWInfo->pOrderBy,pFrom,0,(nLoop - 1) & 0xFFFF,
          pFrom->aLoop[nLoop - 1],&revMask);
      //assert( pWInfo->sorted==0 );
      if (nOrder == pWInfo->pOrderBy->nExpr) {
        pWInfo->sorted = 1;
        pWInfo->revMask = revMask;
      }
    }
  }

  pWInfo->nRowOut = pFrom->nRow;

  // Free temporary memory and return success
  sqlite3DbFreeNN(pParse->db,pSpace);
  return SQLITE_OK;
}

//This routine implements a heuristic designed to improve query planning.
//This routine is called in between the first and second call to
//wherePathSolver().  Hence the name "Interstage" "Heuristic".
//The first call to wherePathSolver() (hereafter just "solver()") computes
//the best path without regard to the order of the outputs.  The second call
//to the solver() builds upon the first call to try to find an alternative
//path that satisfies the ORDER BY clause.
//This routine looks at the results of the first solver() run, and for
//every FROM clause term in the resulting query plan that uses an equality
//constraint against an index, disable other WhereLoops for that same
//FROM clause term that would try to do a full-table scan.  This prevents
//an index search from being converted into a full-table scan in order to
//satisfy an ORDER BY clause, since even though we might get slightly better
//performance using the full-scan without sorting if the output size
//estimates are very precise, we might also get severe performance
//degradation using the full-scan if the output size estimate is too large.
//It is better to err on the side of caution.
//Except, if the first solver() call generated a full-table scan in an outer
//loop then stop this analysis at the first full-scan, since the second
//solver() run might try to swap that full-scan for another in order to
//get the output into the correct order.  In other words, we allow a
//rewrite like this:
//    First Solver()                      Second Solver()
//      |-- SCAN t1                         |-- SCAN t2
//      |-- SEARCH t2                       `-- SEARCH t1
//      `-- SORT USING B-TREE
//The purpose of this routine is to disallow rewrites such as:
//    First Solver()                      Second Solver()
//      |-- SEARCH t1                       |-- SCAN t2     <--- bad!
//      |-- SEARCH t2                       `-- SEARCH t1
//      `-- SORT USING B-TREE
//See test cases in test/whereN.test for the real-world query that
//originally provoked this heuristic.
U0 whereInterstageHeuristic(CWhereInfo *pWInfo)
{
  I64 i;

  for (i = 0; i < (pWInfo->nLevel | 0); i++) {
    CWhereLoop *p = pWInfo->a[i].pWLoop;
    if (p == 0) {
      break;
    }
    if ((p->wsFlags & WHERE_VIRTUALTABLE) != 0) {
      // A vtab loop that uses no constraints is similar to a full-table
      //scan, so break out of the loop. One that does use constraints
      //is treated like an index - so continue with the next loop.
      if (p->nLTerm == 0) {
        break;
      }
      continue;
    }
    if ((p->wsFlags & (WHERE_COLUMN_EQ | WHERE_COLUMN_NULL | WHERE_COLUMN_IN)) != 0) {
      I64 iTab = p->iTab;
      CWhereLoop *pLoop;
      for (pLoop = pWInfo->pLoops; pLoop; pLoop = pLoop->pNextLoop) {
        if (pLoop->iTab != iTab) {
          continue;
        }
        if ((pLoop->wsFlags & (WHERE_CONSTRAINT | WHERE_AUTO_INDEX)) != 0) {
          // Auto-index and index-constrained loops allowed to remain
          continue;
        }

        // WHERETRACE_ENABLED
        pLoop->prereq = ALLBITS;  //Prevent 2nd solver() from using this one
      }
    } else {
      break;
    }
  }
}

//Most queries use only a single table (they are not joins) and have
//simple == constraints against indexed fields.  This routine attempts
//to plan those simple cases using much less ceremony than the
//general-purpose query planner, and thereby yield faster sqlite3_prepare()
//times for the common case.
//Return non-zero on success, if this query can be handled by this
//no-frills query planner.  Return zero if this query needs the
//general-purpose query planner.
I32 whereShortCut(CWhereLoopBuilder *pBuilder)
{
  CWhereInfo *pWInfo;
  CSrcItem *pItem;
  CWhereClause *pWC;
  CWhereTerm *pTerm;
  CWhereLoop *pLoop;
  I64 iCur;
  I64 j;
  CTable *pTab;
  CIndex *pIdx;
  CWhereScan scan;

  pWInfo = pBuilder->pWInfo;
  if (pWInfo->wctrlFlags & WHERE_OR_SUBCLAUSE) {
    return 0;
  }
  //assert( pWInfo->pTabList->nSrc>=1 );
  pItem = pWInfo->pTabList->a;
  pTab = pItem->pSTab;
  if (0) {
    return 0;
  }
  if (pItem->fg.isIndexedBy || pItem->fg.notIndexed) {
    return 0;
  }
  iCur = pItem->iCursor;
  pWC = &pWInfo->sWC;
  pLoop = pBuilder->pNew;
  pLoop->wsFlags = 0;
  pLoop->nSkip = 0;
  pTerm = whereScanInit(&scan,pWC,iCur,-1,WO_EQ | WO_IS,0);
  while (pTerm && pTerm->prereqRight) {
    pTerm = whereScanNext(&scan);
  }
  if (pTerm) {
    pLoop->wsFlags = WHERE_COLUMN_EQ | WHERE_IPK | WHERE_ONEROW;
    pLoop->aLTerm[0] = pTerm;
    pLoop->nLTerm = 1;
    pLoop->u.btree.nEq = 1;
    // TUNING: Cost of a rowid lookup is 10
    pLoop->rRun = 33;  //33==sqlite3LogEst(10)
  } else {
    for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
      I64 opMask;
      //assert( pLoop->aLTermSpace==pLoop->aLTerm );
      if (!(pIdx->onError != 0) || pIdx->pPartIdxWhere != 0 ||
          pIdx->nKeyCol > 3*sizeof(U8 *)/sizeof(U8 *)) {
        continue;
      }
      if (pIdx->uniqNotNull) {
        opMask = WO_EQ | WO_IS;
      } else {
        opMask = WO_EQ;
      }
      for (j = 0; j < (pIdx->nKeyCol | 0); j++) {
        pTerm = whereScanInit(&scan,pWC,iCur,j,opMask & 0xFFFFFFFF,pIdx);
        while (pTerm && pTerm->prereqRight) {
          pTerm = whereScanNext(&scan);
        }
        if (pTerm == 0) {
          break;
        }
        pLoop->aLTerm[j] = pTerm;
      }
      if (j != (pIdx->nKeyCol | 0)) {
        continue;
      }
      pLoop->wsFlags = WHERE_COLUMN_EQ | WHERE_ONEROW | WHERE_INDEXED;
      if (pIdx->isCovering || (pItem->colUsed & pIdx->colNotIdxed) == 0) {
        pLoop->wsFlags |= WHERE_IDX_ONLY;
      }
      pLoop->nLTerm = j;
      pLoop->u.btree.nEq = j;
      pLoop->u.btree.pIndex = pIdx;
      // TUNING: Cost of a unique index lookup is 15
      pLoop->rRun = 39;  //39==sqlite3LogEst(15)
      break;
    }
  }
  if (pLoop->wsFlags) {
    pLoop->nOut = 1;
    pWInfo->a[0].pWLoop = pLoop;
    //assert( pWInfo->sMaskSet.n==1 && iCur==pWInfo->sMaskSet.ix[0] );
    pLoop->maskSelf = 1;  //sqlite3WhereGetMask(&pWInfo->sMaskSet, iCur);
    pWInfo->a[0].iTabCur = iCur;
    pWInfo->nRowOut = 1;
    if (pWInfo->pOrderBy) {
      pWInfo->nOBSat = pWInfo->pOrderBy->nExpr;
    }
    if (pWInfo->wctrlFlags & WHERE_WANT_DISTINCT) {
      pWInfo->eDistinct = WHERE_DISTINCT_UNIQUE;
    }
    if (scan.iEquiv > 1) {
      pLoop->wsFlags |= WHERE_TRANSCONS;
    }

    return 1;
  }
  return 0;
}

//Helper function for exprIsDeterministic().
I32 exprNodeIsDeterministic(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_FUNCTION && ((pExpr->flags & 0x100000) != 0) == 0) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }
  return WRC_Continue;
}

//Return true if the expression contains no non-deterministic SQL
//functions. Do not consider non-deterministic SQL functions that are
//part of sub-select statements.
I32 exprIsDeterministic(CExpr *p)
{
  CWalker w;
  MemSet(&w,0,sizeof(CWalker));
  w.eCode = 1;
  w.xExprCallback = &exprNodeIsDeterministic;
  w.xSelectCallback = &sqlite3SelectWalkFail;
  sqlite3WalkExpr(&w,p);
  return w.eCode;
}

// Attempt to omit tables from a join that do not affect the result.
//For a table to not affect the result, the following must be true:
//  1) The query must not be an aggregate.
//  2) The table must be the RHS of a LEFT JOIN.
//  3) Either the query must be DISTINCT, or else the ON or USING clause
//     must contain a constraint that limits the scan of the table to
//     at most a single row.
//  4) The table must not be referenced by any part of the query apart
//     from its own USING or ON clause.
//  5) The table must not have an inner-join ON or USING clause if there is
//     a RIGHT JOIN anywhere in the query.  Otherwise the ON/USING clause
//     might move from the right side to the left side of the RIGHT JOIN.
//     Note: Due to (2), this condition can only arise if the table is
//     the right-most table of a subquery that was flattened into the
//     main query and that subquery was the right-hand operand of an
//     inner join that held an ON or USING clause.
//  6) The ORDER BY clause has 63 or fewer terms
//  7) The omit-noop-join optimization is enabled.
//Items (1), (6), and (7) are checked by the caller.
//For example, given:
//    CREATE TABLE t1(ipk INTEGER PRIMARY KEY, v1);
//    CREATE TABLE t2(ipk INTEGER PRIMARY KEY, v2);
//    CREATE TABLE t3(ipk INTEGER PRIMARY KEY, v3);
//then table t2 can be omitted from the following:
//    SELECT v1, v3 FROM t1
//      LEFT JOIN t2 ON (t1.ipk=t2.ipk)
//      LEFT JOIN t3 ON (t1.ipk=t3.ipk)
//or from:
//    SELECT DISTINCT v1, v3 FROM t1
//      LEFT JOIN t2
//      LEFT JOIN t3 ON (t1.ipk=t3.ipk)
U64 whereOmitNoopJoin(CWhereInfo *pWInfo, U64 notReady)
{
  I64 i;
  U64 tabUsed;
  I64 hasRightJoin;

  // Preconditions checked by the caller
  //assert( pWInfo->nLevel>=2 );
  //assert( OptimizationEnabled(pWInfo->pParse->db, SQLITE_OmitNoopJoin) );

  // These two preconditions checked by the caller combine to guarantee
  //condition (1) of the header comment
  //assert( pWInfo->pResultSet!=0 );
  //assert( 0==(pWInfo->wctrlFlags & WHERE_AGG_DISTINCT) );

  tabUsed = sqlite3WhereExprListUsage(&pWInfo->sMaskSet,pWInfo->pResultSet);
  if (pWInfo->pOrderBy) {
    tabUsed |= sqlite3WhereExprListUsage(&pWInfo->sMaskSet,pWInfo->pOrderBy);
  }
  hasRightJoin = (pWInfo->pTabList->a[0].fg.jointype & JT_LTORJ) != 0;
  for (i = pWInfo->nLevel - 1; i >= 1; i--) {
    CWhereTerm *pTerm;
    CWhereTerm *pEnd;
    CSrcItem *pItem;
    CWhereLoop *pLoop;
    U64 m1;
    pLoop = pWInfo->a[i].pWLoop;
    pItem = &pWInfo->pTabList->a[pLoop->iTab];
    if ((pItem->fg.jointype & (JT_LEFT | JT_RIGHT)) != JT_LEFT) {
      continue;
    }
    if ((pWInfo->wctrlFlags & WHERE_WANT_DISTINCT) == 0 && (pLoop->wsFlags & WHERE_ONEROW) == 0) {
      continue;
    }
    if ((tabUsed & pLoop->maskSelf) != 0) {
      continue;
    }
    pEnd = pWInfo->sWC.a + pWInfo->sWC.nTerm;
    for (pTerm = pWInfo->sWC.a; pTerm < pEnd; pTerm++) {
      if ((pTerm->prereqAll & pLoop->maskSelf) != 0) {
        if (!((pTerm->pExpr->flags & 1) != 0) || pTerm->pExpr->w.iJoin != pItem->iCursor) {
          break;
        }
      }
      if (hasRightJoin && (pTerm->pExpr->flags & 2) != 0 &&
          pTerm->pExpr->w.iJoin == pItem->iCursor) {
        break;  //restriction (5)
      }
    }
    if (pTerm < pEnd) {
      continue;
    }
    m1 = (1 << i) - 1;
    pWInfo->revMask = (m1 & pWInfo->revMask) | ((pWInfo->revMask >> 1) & ~m1);
    notReady &= ~pLoop->maskSelf;
    for (pTerm = pWInfo->sWC.a; pTerm < pEnd; pTerm++) {
      if ((pTerm->prereqAll & pLoop->maskSelf) != 0) {
        pTerm->wtFlags |= TERM_CODED;
        pTerm->prereqAll = 0;
      }
    }
    if (i != pWInfo->nLevel - 1) {
      I64 nByte = SqI32((pWInfo->nLevel - 1 - i)*sizeof(CWhereLevel));
      SqMemMove(&pWInfo->a[i],&pWInfo->a[i + 1],nByte);
    }
    pWInfo->nLevel--;
    //assert( pWInfo->nLevel>0 );
  }
  return notReady;
}

//Check to see if there are any SEARCH loops that might benefit from
//using a Bloom filter.  Consider a Bloom filter if:
//  (1)  The SEARCH happens more than N times where N is the number
//       of rows in the table that is being considered for the Bloom
//       filter.
//  (2)  Some searches are expected to find zero rows.  (This is determined
//       by the WHERE_SELFCULL flag on the term.)
//  (3)  Bloom-filter processing is not disabled.  (Checked by the
//       caller.)
//  (4)  The size of the table being searched is known by ANALYZE.
//This block of code merely checks to see if a Bloom filter would be
//appropriate, and if so sets the WHERE_BLOOMFILTER flag on the
//WhereLoop.  The implementation of the Bloom filter comes further
//down where the code for each WhereLoop is generated.
U0 whereCheckIfBloomFilterIsUseful(CWhereInfo *pWInfo)
{
  I64 i;
  I16 noreg nSearch = 0;

  //assert( pWInfo->nLevel>=2 );
  //assert( OptimizationEnabled(pWInfo->pParse->db, SQLITE_BloomFilter) );
  for (i = 0; i < (pWInfo->nLevel | 0); i++) {
    CWhereLoop *pLoop = pWInfo->a[i].pWLoop;
    I64 reqFlags = WHERE_SELFCULL | WHERE_COLUMN_EQ;
    CSrcItem *pItem = &pWInfo->pTabList->a[pLoop->iTab];
    CTable *pTab = pItem->pSTab;
    if ((pTab->tabFlags & TF_HasStat1) == 0) {
      break;
    }
    pTab->tabFlags |= TF_MaybeReanalyze;
    if (i >= 1 && (pLoop->wsFlags & reqFlags) == reqFlags && sqlite3WhereLoopBloomable(pLoop) &&
        nSearch > pTab->nRowLogEst) {
      pLoop->wsFlags |= WHERE_BLOOMFILTER;
      pLoop->wsFlags &= -65;
    }
    nSearch += pLoop->nOut;
  }
}

//The index pIdx is used by a query and contains one or more expressions.
//In other words pIdx is an index on an expression.  iIdxCur is the cursor
//number for the index and iDataCur is the cursor number for the corresponding
//table.
//This routine adds IndexedExpr entries to the Parse->pIdxEpr field for
//each of the expressions in the index so that the expression code generator
//will know to replace occurrences of the indexed expression with
//references to the corresponding column of the index.
U0 whereAddIndexedExpr(CParse *pParse, CIndex *pIdx, I32 iIdxCur, CSrcItem *pTabItem)
{
  I64 i;
  CIndexedExpr *p;
  CTable *pTab;
  //assert( pIdx->bHasExpr );
  pTab = pIdx->pTable;
  for (i = 0; i < (pIdx->nColumn | 0); i++) {
    CExpr *pExpr;
    CExpr *pX;
    I64 j = pIdx->aiColumn[i];
    if (j == XN_EXPR) {
      pExpr = pIdx->aColExpr->a[i].pExpr;
    } else if (j >= 0 && (pTab->aCol[j].colFlags & COLFLAG_VIRTUAL) != 0) {
      pExpr = sqlite3ColumnExpr(pTab,&pTab->aCol[j]);
      // The index affinity string does not distinguish REAL from the other
      //numeric affinities, so check for that mismatch here.
      if ((pTab->aCol[j].affinity == SQLITE_AFF_REAL) != (sqlite3ExprAffinity(pExpr) == SQLITE_AFF_REAL)) {
        continue;
      }
      // CAST(x AS NUMERIC) leaves a large REAL value unchanged, but
      //storing that value in the column converts it to INTEGER.
      pX = sqlite3ExprSkipCollateAndLikely(pExpr);
      if (pX && pX->op == SQTK_CAST && sqlite3ExprAffinity(pX) == SQLITE_AFF_NUMERIC) {
        continue;
      }
    } else {
      continue;
    }
    if (sqlite3ExprIsConstant(0,pExpr)) {
      continue;
    }
    p = sqlite3DbMallocRaw(pParse->db,sizeof(CIndexedExpr));
    if (p == 0) {
      break;
    }
    p->pIENext = pParse->pIdxEpr;

    p->pExpr = sqlite3ExprDup(pParse->db,pExpr,0);
    p->iDataCur = pTabItem->iCursor;
    p->iIdxCur = iIdxCur;
    p->iIdxCol = i;
    p->bMaybeNullRow = (pTabItem->fg.jointype & (JT_LEFT | JT_LTORJ | JT_RIGHT)) != 0;
    if (sqlite3IndexAffinityStr(pParse->db,pIdx)) {
      p->aff = pIdx->zColAff[i];
    }

    pParse->pIdxEpr = p;
    if (p->pIENext == 0) {
      U8 *pArg = (&pParse->pIdxEpr)(U8 *);
      sqlite3ParserAddCleanup(pParse,&whereIndexedExprCleanup,pArg);
    }
  }
}

//Set the reverse-scan order mask to one for all tables in the query
//with the exception of MATERIALIZED common table expressions that have
//their own internal ORDER BY clauses.
//This implements the PRAGMA reverse_unordered_selects=ON setting.
//(Also SQLITE_DBCONFIG_REVERSE_SCANORDER).
U0 whereReverseScanOrder(CWhereInfo *pWInfo)
{
  I64 ii;
  for (ii = 0; ii < pWInfo->pTabList->nSrc; ii++) {
    CSrcItem *pItem = &pWInfo->pTabList->a[ii];
    if (!pItem->fg.isCte || pItem->u2.pCteUse->eM10d != M10d_Yes || pItem->fg.isSubquery == 0 ||
        pItem->u4.pSubq->pSelect->pOrderBy == 0) {
      pWInfo->revMask |= 1 << ii;
    }
  }
}

//Generate the beginning of the loop used for WHERE clause processing.
//The return value is a pointer to an opaque structure that contains
//information needed to terminate the loop.  Later, the calling routine
//should invoke sqlite3WhereEnd() with the return value of this function
//in order to complete the WHERE clause processing.
//If an error occurs, this routine returns NULL.
//The basic idea is to do a nested loop, one loop for each table in
//the FROM clause of a select.  (INSERT and UPDATE statements are the
//same as a SELECT with only a single table in the FROM clause.)  For
//example, if the SQL is this:
//      SELECT * FROM t1, t2, t3 WHERE ...;
//Then the code generated is conceptually like the following:
//     foreach row1 in t1 do       \    Code generated
//       foreach row2 in t2 do      |-- by sqlite3WhereBegin()
//         foreach row3 in t3 do   /
//           ...
//         end                     \    Code generated
//       end                        |-- by sqlite3WhereEnd()
//     end                         /
//Note that the loops might not be nested in the order in which they
//appear in the FROM clause if a different order is better able to make
//use of indices.  Note also that when the IN operator appears in
//the WHERE clause, it might result in additional nested loops for
//scanning through all values on the right-hand side of the IN.
//There are Btree cursors associated with each table.  t1 uses cursor
//number pTabList->a[0].iCursor.  t2 uses the cursor pTabList->a[1].iCursor.
//And so forth.  This routine generates code to open those VDBE cursors
//and sqlite3WhereEnd() generates the code to close them.
//The code that sqlite3WhereBegin() generates leaves the cursors named
//in pTabList pointing at their appropriate entries.  The [...] code
//can use OP_Column and OP_Rowid opcodes on these cursors to extract
//data from the various tables of the loop.
//If the WHERE clause is empty, the foreach loops must each scan their
//entire tables.  Thus a three-way join is an O(N^3) operation.  But if
//the tables have indices and there are terms in the WHERE clause that
//refer to those indices, a complete table scan can be avoided and the
//code will run much faster.  Most of the work of this routine is checking
//to see if there are indices that can be used to speed up the loop.
//Terms of the WHERE clause are also used to limit which rows actually
//make it to the "..." in the middle of the loop.  After each "foreach",
//terms of the WHERE clause that use only terms in that loop and outer
//loops are evaluated and if false a jump is made around all subsequent
//inner loops (or around the "..." if the test occurs within the inner-
//most loop)
//OUTER JOINS
//An outer join of tables t1 and t2 is conceptually coded as follows:
//   foreach row1 in t1 do
//     flag = 0
//     foreach row2 in t2 do
//       start:
//         ...
//         flag = 1
//     end
//     if flag==0 then
//       move the row2 cursor to a null row
//       goto start
//     fi
//   end
//ORDER BY CLAUSE PROCESSING
//pOrderBy is a pointer to the ORDER BY clause (or the GROUP BY clause
//if the WHERE_GROUPBY flag is set in wctrlFlags) of a SELECT statement
//if there is one.  If there is no ORDER BY clause or if this routine
//is called from an UPDATE or DELETE statement, then pOrderBy is NULL.
//The iIdxCur parameter is the cursor number of an index.  If
//WHERE_OR_SUBCLAUSE is set, iIdxCur is the cursor number of an index
//to use for OR clause processing.  The WHERE clause should use this
//specific cursor.  If WHERE_ONEPASS_DESIRED is set, then iIdxCur is
//the first cursor in an array of cursors for all indices.  iIdxCur should
//be used to compute the appropriate cursor depending on which index is
//used.
CWhereInfo *sqlite3WhereBegin(CParse *pParse, CSrcList *pTabList, CExpr *pWhere,
    CExprList *pOrderBy, CExprList *pResultSet, CSelect *pSelect, U16 noreg wctrlFlags, I32 iAuxArg)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 nByteWInfo;  //Num. bytes allocated for WhereInfo struct
  I64 nTabList;  //Number of elements in pTabList
  CWhereInfo *pWInfo;  //Will become the return value of this function
  CVdbe *v = pParse->pVdbe;  //The virtual database engine
  U64 notReady;  //Cursors that are not yet positioned
  CWhereLoopBuilder sWLB;  //The WhereLoop builder
  CWhereMaskSet *pMaskSet;  //The expression mask set
  CWhereLevel *pLevel;  //A single level in pWInfo->a[]
  CWhereLoop *pLoop;  //Pointer to a single WhereLoop object
  I64 ii;  //Loop counter
  Csqlite3 *db;  //Database connection
  I64 rc;  //Return code
  I64 bFordelete = 0;  //OPFLAG_FORDELETE or zero, as appropriate

  //assert( (wctrlFlags & WHERE_ONEPASS_MULTIROW)==0 || (
  //        (wctrlFlags & WHERE_ONEPASS_DESIRED)!=0
  //     && (wctrlFlags & WHERE_OR_SUBCLAUSE)==0
  //  ));

  // Only one of WHERE_OR_SUBCLAUSE or WHERE_USE_LIMIT
  //assert( (wctrlFlags & WHERE_OR_SUBCLAUSE)==0
  //            || (wctrlFlags & WHERE_USE_LIMIT)==0 );

  // Variable initialization
  db = pParse->db;
  MemSet(&sWLB,0,sizeof(CWhereLoopBuilder));

  // An ORDER/GROUP BY clause of more than 63 terms cannot be optimized
  if (pOrderBy && pOrderBy->nExpr >= SqI32(8*8)) {
    pOrderBy = 0;
    wctrlFlags &= -257;
    wctrlFlags |= WHERE_KEEP_ALL_JOINS;  //Disable omit-noop-join opt
  }

  // The number of tables in the FROM clause is limited by the number of
  //bits in a Bitmask
  if (pTabList->nSrc > SqI32(8*8)) {
    sqlite3ErrorMsg(pParse,"at most %d tables in a join",SqI32(8*8));
    return 0;
  }

  // This function normally generates a nested loop for all tables in
  //pTabList.  But if the WHERE_OR_SUBCLAUSE flag is set, then we should
  //only generate code for the first table in pTabList and assume that
  //any cursors associated with subsequent tables are uninitialized.
  if (wctrlFlags & WHERE_OR_SUBCLAUSE) {
    nTabList = 1;
  } else {
    nTabList = pTabList->nSrc;
  }

  // Allocate and initialize the WhereInfo structure that will become the
  //return value. A single allocation is used to store the WhereInfo
  //struct, the contents of WhereInfo.a[], the WhereClause structure
  //and the WhereMaskSet structure. Since WhereClause contains an 8-byte
  //field (type Bitmask) it must be aligned on an 8-byte boundary on
  //some architectures. Hence the ROUND8() below.
  nByteWInfo = SqI32((offset(CWhereInfo.a) + nTabList*sizeof(CWhereLevel) + 7) & 0xFFFFFFFFFFFFFFF8);
  pWInfo = sqlite3DbMallocRawNN(db,nByteWInfo + sizeof(CWhereLoop));
  if (db->mallocFailed) {
    sqlite3DbFree(db,pWInfo);
    pWInfo = 0;
    goto whereBeginError;
  }
  pWInfo->pParse = pParse;
  pWInfo->pTabList = pTabList;
  pWInfo->pOrderBy = pOrderBy;

  pWInfo->pResultSet = pResultSet;
  pWInfo->aiCurOnePass[0] = SqI32(pWInfo->aiCurOnePass[1] = -1);
  pWInfo->nLevel = nTabList;
  pWInfo->iContinue = sqlite3VdbeMakeLabel(pParse);
  pWInfo->iBreak = pWInfo->iContinue;
  pWInfo->wctrlFlags = wctrlFlags;
  pWInfo->iLimit = iAuxArg;
  pWInfo->savedNQueryLoop = pParse->nQueryLoop;
  pWInfo->pSelect = pSelect;
  MemSet(&pWInfo->nOBSat,0,offset(CWhereInfo.sWC) - offset(CWhereInfo.nOBSat));
  MemSet(&pWInfo->a[0],0,sizeof(CWhereLoop) + nTabList*sizeof(CWhereLevel));
  //assert( pWInfo->eOnePass==ONEPASS_OFF );  //ONEPASS defaults to OFF
  pMaskSet = &pWInfo->sMaskSet;
  pMaskSet->n = 0;
  pMaskSet->ix[0] = -99;
  // Initialize ix[0] to a value that can never be
  //a valid cursor number, to avoid an initial
  //test for pMaskSet->n==0 in sqlite3WhereGetMask()
  sWLB.pWInfo = pWInfo;
  sWLB.pWC = &pWInfo->sWC;
  sWLB.pNew = (pWInfo(U8 *) + nByteWInfo)(CWhereLoop *);
  //assert( EIGHT_BYTE_ALIGNMENT(sWLB.pNew) );
  whereLoopInit(sWLB.pNew);

  // Split the WHERE clause into separate subexpressions where each
  //subexpression is separated by an AND operator.
  sqlite3WhereClauseInit(&pWInfo->sWC,pWInfo);
  sqlite3WhereSplit(&pWInfo->sWC,pWhere,SQTK_AND);

  // Special case: No FROM clause
  if (nTabList == 0) {
    if (pOrderBy) {
      pWInfo->nOBSat = pOrderBy->nExpr;
    }
    if ((wctrlFlags & WHERE_WANT_DISTINCT) != 0 && (db->dbOptFlags & (1 << (5 - 1))) == 0) {
      pWInfo->eDistinct = WHERE_DISTINCT_UNIQUE;
    }
    if (pWInfo->pSelect && (pWInfo->pSelect->selFlags & SF_MultiValue) == 0) {
      sqlite3VdbeExplain(pParse,0,"SCAN CONSTANT ROW");
    }
  } else {
    // Assign a bit from the bitmask to every term in the FROM clause.

    //The N-th term of the FROM clause is assigned a bitmask of 1<<N.

    //The rule of the previous sentence ensures that if X is the bitmask for
    //a table T, then X-1 is the bitmask for all other tables to the left of T.
    //Knowing the bitmask for all tables to the left of a left join is
    //important.  Ticket #3015.

    //Note that bitmasks are created for all pTabList->nSrc tables in
    //pTabList, not just the first nTabList tables.  nTabList is normally
    //equal to pTabList->nSrc but might be shortened to 1 if the
    //WHERE_OR_SUBCLAUSE flag is set.
    ii = 0;
    do {
      createMask(pMaskSet,pTabList->a[ii].iCursor);
      sqlite3WhereTabFuncArgs(pParse,&pTabList->a[ii],&pWInfo->sWC);
    } while (++ii < pTabList->nSrc);

  }

  // Analyze all of the subexpressions.
  sqlite3WhereExprAnalyze(pTabList,&pWInfo->sWC);
  if (pSelect && pSelect->pLimit) {
    sqlite3WhereAddLimit(&pWInfo->sWC,pSelect);
  }
  if (pParse->nErr) {
    goto whereBeginError;
  }

  // The False-WHERE-Term-Bypass optimization:

  //If there are WHERE terms that are false, then no rows will be output,
  //so skip over all of the code generated here.

  //Conditions:

  //  (1)  The WHERE term must not refer to any tables in the join.
  //  (2)  The term must not come from an ON clause on the
  //       right-hand side of a LEFT or FULL JOIN.
  //  (3)  The term must not come from an ON clause, or there must be
  //       no RIGHT or FULL OUTER joins in pTabList.
  //  (4)  If the expression contains non-deterministic functions
  //       that are not within a sub-select. This is not required
  //       for correctness but rather to preserves SQLite's legacy
  //       behaviour in the following two cases:

  //         WHERE random()>0;           -- eval random() once per row
  //         WHERE (SELECT random())>0;  -- eval random() just once overall

  //Note that the Where term need not be a constant in order for this
  //optimization to apply, though it does need to be constant relative to
  //the current subquery (condition 1).  The term might include variables
  //from outer queries so that the value of the term changes from one
  //invocation of the current subquery to the next.
  for (ii = 0; ii < sWLB.pWC->nBase; ii++) {
    CWhereTerm *pT = &sWLB.pWC->a[ii];  //A term of the WHERE clause
    CExpr *pX;  //The expression of pT
    if (pT->wtFlags & TERM_VIRTUAL) {
      continue;
    }
    pX = pT->pExpr;
    //assert( pX!=0 );
    //assert( pT->prereqAll!=0 || !ExprHasProperty(pX, EP_OuterON) );
    if (pT->prereqAll == 0 && (nTabList == 0 || exprIsDeterministic(pX)) && !((pX->flags & 2) != 0 &&
        (pTabList->a[0].fg.jointype & JT_LTORJ) != 0)) {
      sqlite3ExprIfFalse(pParse,pX,pWInfo->iBreak,SQLITE_JUMPIFNULL);
      pT->wtFlags |= TERM_CODED;
    }
  }

  if (wctrlFlags & WHERE_WANT_DISTINCT) {
    if ((db->dbOptFlags & (1 << (5 - 1))) != 0) {
      // Disable the DISTINCT optimization if SQLITE_DistinctOpt is set via
      //sqlite3_test_ctrl(SQLITE_TESTCTRL_OPTIMIZATIONS,...)
      wctrlFlags &= -257;
      pWInfo->wctrlFlags &= -257;
    } else if (isDistinctRedundant(pParse,pTabList,&pWInfo->sWC,pResultSet)) {
      // The DISTINCT marking is pointless.  Ignore it.
      pWInfo->eDistinct = WHERE_DISTINCT_UNIQUE;
    } else if (pOrderBy == 0) {
      // Try to ORDER BY the result set to make distinct processing easier
      pWInfo->wctrlFlags |= WHERE_DISTINCTBY;
      pWInfo->pOrderBy = pResultSet;
    }
  }

  // Construct the WhereLoop objects

  if (nTabList != 1 || whereShortCut(&sWLB) == 0) {
    rc = whereLoopAddAll(&sWLB);
    if (rc) {
      goto whereBeginError;
    }

    wherePathSolver(pWInfo,0);
    if (db->mallocFailed) {
      goto whereBeginError;
    }
    if (pWInfo->pOrderBy) {
      whereInterstageHeuristic(pWInfo);
      if (pWInfo->nRowOut < 0) {
        sq_t1 = 1;
      } else {
        sq_t1 = pWInfo->nRowOut + 1;
      }
      wherePathSolver(pWInfo,SqI16(sq_t1));
      if (db->mallocFailed) {
        goto whereBeginError;
      }
    }

    // TUNING:  Assume that a DISTINCT clause on a subquery reduces
    //the output size by a factor of 8 (LogEst -30).  Search for
    //tag-20250414a to see other cases.
    if ((pWInfo->wctrlFlags & WHERE_WANT_DISTINCT) != 0) {
      pWInfo->nRowOut -= 30;
    }

  }
  //assert( pWInfo->pTabList!=0 );
  if (pWInfo->pOrderBy == 0 && (db->flags & SQLITE_ReverseOrder) != 0) {
    whereReverseScanOrder(pWInfo);
  }
  if (pParse->nErr) {
    goto whereBeginError;
  }
  //assert( db->mallocFailed==0 );

  // Attempt to omit tables from a join that do not affect the result.
  //See the comment on whereOmitNoopJoin() for further information.

  //This query optimization is factored out into a separate "no-inline"
  //procedure to keep the sqlite3WhereBegin() procedure from becoming
  //too large.  If sqlite3WhereBegin() becomes too large, that prevents
  //some C-compiler optimizers from in-lining the
  //sqlite3WhereCodeOneLoopStart() procedure, and it is important to
  //in-line sqlite3WhereCodeOneLoopStart() for performance reasons.
  notReady = 0xFFFFFFFFFFFFFFFF;
  if (pWInfo->nLevel >= 2 && pResultSet != 0 &&
      0 == (wctrlFlags & (WHERE_AGG_DISTINCT | WHERE_KEEP_ALL_JOINS)) &&
          (db->dbOptFlags & (1 << (9 - 1))) == 0) {
    // (7)
    notReady = whereOmitNoopJoin(pWInfo,notReady);
    nTabList = pWInfo->nLevel;
    //assert( nTabList>0 );
  }

  // Check to see if there are any SEARCH loops that might benefit from
  //using a Bloom filter.
  if (pWInfo->nLevel >= 2 && (db->dbOptFlags & (1 << (20 - 1))) == 0 &&
      !sqlite3WhereMightRerunAfterWrite(pWInfo)) {
    whereCheckIfBloomFilterIsUseful(pWInfo);
  }

  pWInfo->pParse->nQueryLoop += pWInfo->nRowOut;

  // If the caller is an UPDATE or DELETE statement that is requesting
  //to use a one-pass algorithm, determine if this is appropriate.

  //A one-pass approach can be used if the caller has requested one
  //and either (a) the scan visits at most one row or (b) each
  //of the following are true:

  //  * the caller has indicated that a one-pass approach can be used
  //    with multiple rows (by setting WHERE_ONEPASS_MULTIROW), and
  //  * the table is not a virtual table, and
  //  * either the scan does not use the OR optimization or the caller
  //    is a DELETE operation (WHERE_DUPLICATES_OK is only specified
  //    for DELETE).

  //The last qualification is because an UPDATE statement uses
  //WhereInfo.aiCurOnePass[1] to determine whether or not it really can
  //use a one-pass approach, and this is not set accurately for scans
  //that use the OR optimization.
  //assert( (wctrlFlags & WHERE_ONEPASS_DESIRED)==0 || pWInfo->nLevel==1 );
  if ((wctrlFlags & WHERE_ONEPASS_DESIRED) != 0) {
    I64 wsFlags = SqI32(pWInfo->a[0].pWLoop->wsFlags);
    I64 bOnerow = (wsFlags & WHERE_ONEROW) != 0;
    //assert( !(wsFlags&WHERE_VIRTUALTABLE) || IsVirtual(pTabList->a[0].pSTab) );
    if (bOnerow || (0 != (wctrlFlags & WHERE_ONEPASS_MULTIROW) && !0 &&
        (0 == (wsFlags & WHERE_MULTI_OR) || (wctrlFlags & WHERE_DUPLICATES_OK)) &&
            (db->dbOptFlags & (1 << (28 - 1))) == 0)) {
      if (bOnerow) {
        sq_t2 = ONEPASS_SINGLE;
      } else {
        sq_t2 = ONEPASS_MULTI;
      }
      pWInfo->eOnePass = sq_t2;
      if ((pTabList->a[0].pSTab->tabFlags & 128) == 0 && (wsFlags & WHERE_IDX_ONLY)) {
        if (wctrlFlags & WHERE_ONEPASS_MULTIROW) {
          bFordelete = OPFLAG_FORDELETE;
        }
        pWInfo->a[0].pWLoop->wsFlags = wsFlags & -65;
      }
    }
  }

  // Open all tables in the pTabList and any indices selected for
  //searching those tables.
  for (ii = 0,pLevel = pWInfo->a; ii < nTabList; ii++,pLevel++) {
    CTable *pTab;  //Table to open
    I64 iDb;  //Index of database containing table/index
    CSrcItem *pTabItem;

    pTabItem = &pTabList->a[pLevel->iFrom];
    pTab = pTabItem->pSTab;
    iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
    pLoop = pLevel->pWLoop;
    pLevel->addrBrk = sqlite3VdbeMakeLabel(pParse);
    if (ii == 0 || (pTabItem[0].fg.jointype & JT_LEFT) != 0) {
      pLevel->addrHalt = pLevel->addrBrk;
    } else if (pWInfo->a[ii - 1].pRJ) {
      pLevel->addrHalt = pWInfo->a[ii - 1].addrBrk;
    } else {
      pLevel->addrHalt = pWInfo->a[ii - 1].addrHalt;
    }
    if ((pTab->tabFlags & TF_Ephemeral) != 0 || pTab->eTabType == 2) {
      // Do nothing
    } else if (((pLoop->wsFlags & WHERE_IDX_ONLY) == 0 && (wctrlFlags & WHERE_OR_SUBCLAUSE) == 0) ||
        (pTabItem->fg.jointype & (JT_LTORJ | JT_RIGHT)) != 0) {
      I64 op = OP_OpenRead;
      if (pWInfo->eOnePass != ONEPASS_OFF) {
        op = OP_OpenWrite;
        pWInfo->aiCurOnePass[0] = pTabItem->iCursor;
      }
      ;
      sqlite3OpenTable(pParse,pTabItem->iCursor,iDb,pTab,op);
      //assert( pTabItem->iCursor==pLevel->iTabCur );
      if (pWInfo->eOnePass == ONEPASS_OFF && pTab->nCol < SqI32(8*8) &&
          (pTab->tabFlags & (TF_HasGenerated | TF_WithoutRowid)) == 0 &&
              (pLoop->wsFlags & (WHERE_AUTO_INDEX | WHERE_BLOOMFILTER)) == 0) {
        // If we know that only a prefix of the record will be used,
        //it is advantageous to reduce the "column count" field in
        //the P4 operand of the OP_OpenRead/Write opcode.
        U64 b = pTabItem->colUsed;
        I64 n = 0;
        for (; b; b = b >> 1,n++) {
        }
        sqlite3VdbeChangeP4(v,-1,n(U8 *),P4_INT32);
        //assert( n<=pTab->nCol );
      }

      {
        sqlite3VdbeChangeP5(v,bFordelete);
      }

      if (ii >= 2 && (pTabItem[0].fg.jointype & (JT_LTORJ | JT_LEFT)) == 0 &&
          pLevel->addrHalt == pWInfo->a[0].addrHalt) {
        sqlite3VdbeAddOp2(v,OP_IfEmpty,pTabItem->iCursor,pWInfo->iBreak);
      }
    } else {
    }
    if (pLoop->wsFlags & WHERE_INDEXED) {
      CIndex *pIx = pLoop->u.btree.pIndex;
      I64 iIndexCur;
      op = OP_OpenRead;
      // iAuxArg is always set to a positive value if ONEPASS is possible
      //assert( iAuxArg!=0 || (pWInfo->wctrlFlags & WHERE_ONEPASS_DESIRED)==0 );
      if (!((pTab->tabFlags & 128) == 0) && pIx->idxType == 2 &&
          (wctrlFlags & WHERE_OR_SUBCLAUSE) != 0) {
        // This is one term of an OR-optimization using the PRIMARY KEY of a
        //WITHOUT ROWID table.  No need for a separate index
        iIndexCur = pLevel->iTabCur;
        op = 0;
      } else if (pWInfo->eOnePass != ONEPASS_OFF) {
        CIndex *pJ = pTabItem->pSTab->pIndex;
        iIndexCur = iAuxArg;
        //assert( wctrlFlags & WHERE_ONEPASS_DESIRED );
        while (pJ && pJ != pIx) {
          iIndexCur++;
          pJ = pJ->pNext;
        }
        op = OP_OpenWrite;
        pWInfo->aiCurOnePass[1] = iIndexCur;
      } else if (iAuxArg && (wctrlFlags & WHERE_OR_SUBCLAUSE) != 0) {
        iIndexCur = iAuxArg;
        op = OP_ReopenIdx;
      } else {
        iIndexCur = pParse->nTab++;
        if (pIx->bHasExpr && (db->dbOptFlags & (1 << (25 - 1))) == 0) {
          whereAddIndexedExpr(pParse,pIx,iIndexCur,pTabItem);
        }
        if (pIx->pPartIdxWhere && (pTabItem->fg.jointype & JT_RIGHT) == 0) {
          wherePartIdxExpr(pParse,pIx,pIx->pPartIdxWhere,0,iIndexCur,pTabItem);
        }
      }
      pLevel->iIdxCur = iIndexCur;
      //assert( pIx!=0 );
      //assert( pIx->pSchema==pTab->pSchema );
      //assert( iIndexCur>=0 );
      if (op) {
        sqlite3VdbeAddOp3(v,op,iIndexCur,SqI32(pIx->tnum),iDb);
        sqlite3VdbeSetP4KeyInfo(pParse,pIx);
        if ((pLoop->wsFlags & WHERE_CONSTRAINT) != 0 &&
            (pLoop->wsFlags & (WHERE_COLUMN_RANGE | WHERE_SKIPSCAN)) == 0 &&
                (pLoop->wsFlags & WHERE_BIGNULL_SORT) == 0 &&
                    (pLoop->wsFlags & WHERE_IN_SEEKSCAN) == 0 &&
                        (pWInfo->wctrlFlags & WHERE_ORDERBY_MIN) == 0 &&
                            pWInfo->eDistinct != WHERE_DISTINCT_ORDERED) {
          sqlite3VdbeChangeP5(v,OPFLAG_SEEKEQ);
        }

        // SQLITE_ENABLE_COLUMN_USED_MASK

      }
    }
    if (iDb >= 0) {
      sqlite3CodeVerifySchema(pParse,iDb);
    }
    if ((pTabItem->fg.jointype & JT_RIGHT) != 0 && (pLevel->pRJ = sqlite3WhereMalloc(pWInfo,
        sizeof(CWhereRightJoin))) != 0) {
      CWhereRightJoin *pRJ = pLevel->pRJ;
      I64 bBloomable = 0;
      pRJ->iMatch = pParse->nTab++;
      pRJ->regReturn = SqI32(++pParse->nMem);
      sqlite3VdbeAddOp2(v,OP_Null,0,pRJ->regReturn);
      //assert( pTab==pTabItem->pSTab );
      if ((pTab->tabFlags & 128) == 0) {
        CKeyInfo *pInfo;
        sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pRJ->iMatch,1);
        bBloomable = 1;
        pInfo = sqlite3KeyInfoAlloc(pParse->db,1,0);
        if (pInfo) {
          pInfo->aColl[0] = 0;
          pInfo->aSortFlags[0] = 0;
          sqlite3VdbeAppendP4(v,pInfo,P4_KEYINFO);
        }
      } else {
        CIndex *pPk = sqlite3PrimaryKeyIndex(pTab);
        sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pRJ->iMatch,pPk->nKeyCol);
        sqlite3VdbeSetP4KeyInfo(pParse,pPk);
        bBloomable = sqlite3IndexBloomable(pPk,pPk->nKeyCol);
      }
      if (bBloomable) {
        pRJ->regBloom = SqI32(++pParse->nMem);
        sqlite3VdbeAddOp2(v,OP_Blob,65536,pRJ->regBloom);
      } else {
        pRJ->regBloom = 0;
      }
      pLoop->wsFlags &= -65;
      // The nature of RIGHT JOIN processing is such that it messes up
      //the output order.  So omit any ORDER BY/GROUP BY elimination
      //optimizations.  We need to do an actual sort for RIGHT JOIN.
      pWInfo->nOBSat = 0;
      pWInfo->eDistinct = WHERE_DISTINCT_UNORDERED;
    }
  }
  pWInfo->iTop = sqlite3VdbeCurrentAddr(v);
  if (db->mallocFailed) {
    goto whereBeginError;
  }

  // Generate the code to do the search.  Each iteration of the for
  //loop below generates code for a single nested loop of the VM
  //program.
  for (ii = 0; ii < nTabList; ii++) {
    I64 addrExplain;
    CSrcItem *pSrc;
    if (pParse->nErr) {
      goto whereBeginError;
    }
    pLevel = &pWInfo->a[ii];
    wsFlags = SqI32(pLevel->pWLoop->wsFlags);
    pSrc = &pTabList->a[pLevel->iFrom];
    if (pSrc->fg.isMaterialized) {
      CSubquery *pSubq;
      I64 iOnce = 0;
      //assert( pSrc->fg.isSubquery );
      pSubq = pSrc->u4.pSubq;
      if (pSrc->fg.isCorrelated == 0) {
        iOnce = sqlite3VdbeAddOp0(v,OP_Once);
      } else {
        iOnce = 0;
      }
      sqlite3VdbeAddOp2(v,OP_Gosub,pSubq->regReturn,pSubq->addrFillSub);
      if (iOnce) {
        sqlite3VdbeJumpHere(v,iOnce);
      }
    }
    //assert( pTabList == pWInfo->pTabList );
    if ((wsFlags & (WHERE_AUTO_INDEX | WHERE_BLOOMFILTER)) != 0) {
      if ((wsFlags & WHERE_AUTO_INDEX) != 0) {
        constructAutomaticIndex(pParse,&pWInfo->sWC,notReady,pLevel);
      } else {
        sqlite3ConstructBloomFilter(pWInfo,ii,pLevel,notReady);
      }
      if (db->mallocFailed) {
        goto whereBeginError;
      }
    }
    addrExplain = sqlite3WhereExplainOneScan(pParse,pTabList,pLevel,wctrlFlags);
    pLevel->addrBody = sqlite3VdbeCurrentAddr(v);
    notReady = sqlite3WhereCodeOneLoopStart(pParse,v,pWInfo,ii,pLevel,notReady);
    pWInfo->iContinue = pLevel->addrCont;
    if ((wsFlags & WHERE_MULTI_OR) == 0 && (wctrlFlags & WHERE_OR_SUBCLAUSE) == 0) {
    }
  }

  // Done.
  pWInfo->iEndWhere = sqlite3VdbeCurrentAddr(v);
  return pWInfo;

  // Jump here if malloc fails
whereBeginError:
  if (pWInfo) {
    pParse->nQueryLoop = pWInfo->savedNQueryLoop;
    whereInfoFree(db,pWInfo);
  }

  // WHERETRACE_ENABLED
  return 0;
}

//Disable all entries on the Parse.pIdxEpr list that use index cursor
//iIdxCur.  This is done when the loop that owns the cursor ends, since
//the cursor is not valid, and might never have been opened, after that.
U0 disableIndexedExprs(CParse *pParse, I32 iIdxCur)
{
  CIndexedExpr *p = pParse->pIdxEpr;
  while (p) {
    if (p->iIdxCur == iIdxCur) {
      p->iDataCur = -1;
      p->iIdxCur = -1;
    }
    p = p->pIENext;
  }
}

//Generate the end of the WHERE loop.  See comments on
//sqlite3WhereBegin() for additional information.
U0 sqlite3WhereEnd(CWhereInfo *pWInfo)
{
  I64 sq_t1;
  CParse *pParse = pWInfo->pParse;
  CVdbe *v = pParse->pVdbe;
  I64 i;
  CWhereLevel *pLevel;
  CWhereLoop *pLoop;
  CSrcList *pTabList = pWInfo->pTabList;
  Csqlite3 *db = pParse->db;
  I64 iEnd = sqlite3VdbeCurrentAddr(v);
  I64 nRJ = 0;
  I64 addrSeek = 0;

  // Generate loop termination code.
  for (i = pWInfo->nLevel - 1; i >= 0; i--) {
    I64 addr;
    pLevel = &pWInfo->a[i];
    if (pLevel->pRJ) {
      // Terminate the subroutine that forms the interior of the loop of
      //the RIGHT JOIN table
      CWhereRightJoin *pRJ = pLevel->pRJ;
      sqlite3VdbeResolveLabel(v,pLevel->addrCont);
      // Replace addrCont with a new label that will never be used, just so
      //the subsequent call to resolve pLevel->addrCont will have something
      //to resolve.
      pLevel->addrCont = sqlite3VdbeMakeLabel(pParse);
      pRJ->endSubrtn = sqlite3VdbeCurrentAddr(v);
      sqlite3VdbeAddOp3(v,OP_Return,pRJ->regReturn,pRJ->addrSubrtn,1);
      nRJ++;
    }
    pLoop = pLevel->pWLoop;
    if (pLevel->op != OP_Noop) {
      CIndex *pIdx;
      I64 n;
      if (pWInfo->eDistinct == WHERE_DISTINCT_ORDERED && i == pWInfo->nLevel - 1 &&
          (pLoop->wsFlags & WHERE_INDEXED) != 0 && (pIdx = pLoop->u.btree.pIndex)->hasStat1 &&
              (n = pLoop->u.btree.nDistinctCol) > 0 && pIdx->aiRowLogEst[n] >= 36) {
        I64 r1 = pParse->nMem + 1;
        I64 j;
        I64 op;
        I64 addrIfNull = 0;  //Init to avoid false-positive compiler warning
        if (pLevel->iLeftJoin) {
          addrIfNull = sqlite3VdbeAddOp2(v,OP_IfNullRow,pLevel->iIdxCur,r1);
        }
        for (j = 0; j < n; j++) {
          sqlite3VdbeAddOp3(v,OP_Column,pLevel->iIdxCur,j,r1 + j);
        }
        pParse->nMem += n + 1;
        if (pLevel->op == OP_Prev) {
          op = OP_SeekLT;
        } else {
          op = OP_SeekGT;
        }
        addrSeek = sqlite3VdbeAddOp4Int(v,op,pLevel->iIdxCur,0,r1,n);
        sqlite3VdbeAddOp2(v,OP_Goto,1,pLevel->p2);
        if (pLevel->iLeftJoin) {
          sqlite3VdbeJumpHere(v,addrIfNull);
        }
      }
      // SQLITE_DISABLE_SKIPAHEAD_DISTINCT
    }
    if (pTabList->a[pLevel->iFrom].fg.fromExists) {
      // This is an EXISTS-to-JOIN optimization loop. If this loop sees a
      //successful row, it should break out of itself.
      sqlite3VdbeAddOp2(v,OP_Goto,0,pLevel->addrBrk);
    }
    if (pLevel->addrDeleteCont) {
      // An inner loop matched no rows on this auto-index driven loop and
      //there are outer loops.  So delete the auto-index entry to avoid
      //future unnecessary work.
      I64 iBypass = sqlite3VdbeAddOp0(v,OP_Goto);
      //assert( pLoop->wsFlags & WHERE_AUTO_INDEX );
      sqlite3VdbeResolveLabel(v,pLevel->addrDeleteCont);
      sqlite3VdbeAddOp1(v,OP_Delete,pLevel->iIdxCur);
      sqlite3VdbeChangeP5(v,OPFLAG_SAVEPOSITION);
      sqlite3VdbeJumpHere(v,iBypass);
    }
    sqlite3VdbeResolveLabel(v,pLevel->addrCont);
    if (pLevel->op != OP_Noop) {
      sqlite3VdbeAddOp3(v,pLevel->op,pLevel->p1,pLevel->p2,pLevel->p3);
      sqlite3VdbeChangeP5(v,pLevel->p5);
      if (addrSeek) {
        sqlite3VdbeJumpHere(v,addrSeek);
        addrSeek = 0;
      }
      if (pLevel->regBignull) {
        sqlite3VdbeResolveLabel(v,pLevel->addrBignull);
        sqlite3VdbeAddOp2(v,OP_DecrJumpZero,pLevel->regBignull,pLevel->p2 - 1);
      }
    }
    if (pLevel->addrNxt != pLevel->addrBrk) {
      // This occurs in three cases - (a) for a LIKE/GLOB scan that must visit
      //ranges of text and blob values separately, and (b) when there is
      //an IN(...) constraint driving the index, and (c) when a prior error
      //such as an OOM has left us in an unusual state. This is asserted()
      //in the next block, inside the #ifndef.
      sqlite3VdbeResolveLabel(v,pLevel->addrNxt);
    }
    //assert( (pLevel->addrNxt==pLevel->addrBrk)
    //         || (pLevel->addrLikeRep)
    //         || ((pLoop->wsFlags & WHERE_IN_ABLE) && pLevel->u.in.nIn>0)
    //         || pWInfo->pParse->nErr>0
    //    );
    if (pLevel->addrLikeRep) {
      // The LIKE optimization loop is nested inside any IN(...) and
      //skip-scan loops, so it is closed here, before either of those.
      sqlite3VdbeAddOp2(v,OP_DecrJumpZero,pLevel->iLikeRepCntr >> 1,pLevel->addrLikeRep);
    }
    if ((pLoop->wsFlags & WHERE_IN_ABLE) != 0 && pLevel->u.in.nIn > 0) {
      CInLoop *pIn;
      for (j = pLevel->u.in.nIn,pIn = &pLevel->u.in.aInLoop[j - 1]; j > 0; j--,pIn--) {
        // The second and subsequent components of a row-value IN operator
        //have eEndLoopOp==OP_Noop. Nothing to do for them.
        if (pIn->eEndLoopOp == OP_Noop) {
          continue;
        }

        if (pIn->nPrefix) {
          I64 bEarlyOut;
          if ((pLoop->wsFlags & WHERE_VIRTUALTABLE) == 0 &&
              (pLoop->wsFlags & WHERE_IN_EARLYOUT) != 0) {
            sq_t1 = 1;
          } else {
            sq_t1 = 0;
          }
          bEarlyOut = sq_t1;
          if (pLevel->iLeftJoin) {
            // For LEFT JOIN queries, cursor pIn->iCur might have been
            //disabled by OP_NullRow.  This occurs for WHERE clauses such
            //as "a = ? AND b IN (...)", where the index is on (a, b).
            //When the OP_IfNullRow jump is taken, the pIn->iBase register
            //is NULLed out as a side effect.  But as that register is not
            //used when the jump is taken, the side-effect is harmless.
            sqlite3VdbeAddOp3(v,OP_IfNullRow,pIn->iCur,sqlite3VdbeCurrentAddr(v) + 2 + bEarlyOut,
                pIn->iBase);
          }
          if (bEarlyOut) {
            sqlite3VdbeAddOp4Int(v,OP_IfNoHope,pLevel->iIdxCur,sqlite3VdbeCurrentAddr(v) + 2,
                pIn->iBase,pIn->nPrefix);
          }
        }

        // The OP_IsNull opcodes that test the components of the RHS of the
        //IN operator jump directly here to the end-of-loop opcode. They
        //must jump past the OP_IfNoHope above, because they may also jump
        //past the OP_Affinity codes that prepare the key used by IfNoHope.
        sqlite3VdbeResolveLabel(v,pIn->lblNull);

        sqlite3VdbeAddOp2(v,pIn->eEndLoopOp,pIn->iCur,pIn->addrInTop);
        sqlite3VdbeJumpHere(v,pIn->addrInTop - 1);
      }
    }
    sqlite3VdbeResolveLabel(v,pLevel->addrBrk);
    if (pLevel->pRJ) {
      sqlite3VdbeAddOp3(v,OP_Return,pLevel->pRJ->regReturn,0,1);
    }
    if (pLevel->addrSkip) {
      sqlite3VdbeGoto(v,pLevel->addrSkip);
      sqlite3VdbeJumpHere(v,pLevel->addrSkip);
      sqlite3VdbeJumpHere(v,pLevel->addrSkip - 2);
    }
    if (pLevel->iLeftJoin) {
      I64 ws = SqI32(pLoop->wsFlags);
      addr = sqlite3VdbeAddOp1(v,OP_IfPos,pLevel->iLeftJoin);
      //assert( (ws & WHERE_IDX_ONLY)==0 || (ws & WHERE_INDEXED)!=0 );
      if ((ws & WHERE_IDX_ONLY) == 0) {
        CSrcItem *pSrc = &pTabList->a[pLevel->iFrom];
        //assert( pLevel->iTabCur==pSrc->iCursor );
        if (pSrc->fg.viaCoroutine) {
          I64 m;
          //assert( pSrc->fg.isSubquery );
          n = pSrc->u4.pSubq->regResult;
          //assert( pSrc->pSTab!=0 );
          m = pSrc->pSTab->nCol;
          sqlite3VdbeAddOp3(v,OP_Null,0,n,n + m - 1);
        }
        sqlite3VdbeAddOp1(v,OP_NullRow,pLevel->iTabCur);
      }
      if ((ws & WHERE_INDEXED) || ((ws & WHERE_MULTI_OR) && pLevel->u.pCoveringIdx)) {
        if (ws & WHERE_MULTI_OR) {
          CIndex *pIx = pLevel->u.pCoveringIdx;
          I64 iDb = sqlite3SchemaToIndex(db,pIx->pSchema);
          sqlite3VdbeAddOp3(v,OP_ReopenIdx,pLevel->iIdxCur,SqI32(pIx->tnum),iDb);
          sqlite3VdbeSetP4KeyInfo(pParse,pIx);
        }
        sqlite3VdbeAddOp1(v,OP_NullRow,pLevel->iIdxCur);
      }
      if (ws & WHERE_IN_ABLE) {
        for (m = 0; m < pLevel->u.in.nIn; m++) {
          pIn = &pLevel->u.in.aInLoop[m];
          if (pIn->eEndLoopOp != OP_Noop) {
            sqlite3VdbeAddOp1(v,OP_NullRow,pIn->iCur);
          }
        }
      }
      if (pLevel->addrLikeRep) {
        // The LIKE loop counter is initialized after the == and IN terms
        //are coded, so a NULL == term or an empty IN list can reach this
        //point without ever setting it.  Set it to 0 so that the
        //OP_DecrJumpZero at the bottom of the loop falls through after
        //the NULL row instead of reading an undefined register.
        sqlite3VdbeAddOp2(v,OP_Integer,0,pLevel->iLikeRepCntr >> 1);
      }
      if (pLevel->op == OP_Return) {
        sqlite3VdbeAddOp2(v,OP_Gosub,pLevel->p1,pLevel->addrFirst);
      } else {
        sqlite3VdbeGoto(v,pLevel->addrFirst);
      }
      sqlite3VdbeJumpHere(v,addr);
    }
  }

  //assert( pWInfo->nLevel<=pTabList->nSrc );
  for (i = 0,pLevel = pWInfo->a; i < (pWInfo->nLevel | 0); i++,pLevel++) {
    I64 k;
    I64 last;
    CVdbeOp *pOp;
    CVdbeOp *pLastOp;
    pIdx = 0;
    CSrcItem *pTabItem = &pTabList->a[pLevel->iFrom];
    CTable *pTab = pTabItem->pSTab;
    //assert( pTab!=0 );
    pLoop = pLevel->pWLoop;

    // Do RIGHT JOIN processing.  Generate code that will output the
    //unmatched rows of the right operand of the RIGHT JOIN with
    //all of the columns of the left operand set to NULL.
    if (pLevel->pRJ) {
      sqlite3WhereRightJoinLoop(pWInfo,i,pLevel);
      if ((pLoop->wsFlags & WHERE_INDEXED) != 0 && pLoop->u.btree.pIndex->bHasExpr) {
        disableIndexedExprs(pParse,pLevel->iIdxCur);
      }
      continue;
    }

    // For a co-routine, change all OP_Column references to the table of
    //the co-routine into OP_Copy of result contained in a register.
    //OP_Rowid becomes OP_Null.
    if (pTabItem->fg.viaCoroutine) {
      //assert( pTabItem->fg.isSubquery );
      //assert( pTabItem->u4.pSubq->regResult>=0 );
      translateColumnToCopy(pParse,pLevel->addrBody,pLevel->iTabCur,pTabItem->u4.pSubq->regResult,
          0);
      continue;
    }

    // If this scan uses an index, make VDBE code substitutions to read data
    //from the index instead of from the table where possible.  In some cases
    //this optimization prevents the table from ever being read, which can
    //yield a significant performance boost.

    //Calls to the code generator in between sqlite3WhereBegin and
    //sqlite3WhereEnd will have created code that references the table
    //directly.  This loop scans all that code looking for opcodes
    //that reference the table and converts them into opcodes that
    //reference the index.
    if (pLoop->wsFlags & (WHERE_INDEXED | WHERE_IDX_ONLY)) {
      pIdx = pLoop->u.btree.pIndex;
    } else if (pLoop->wsFlags & WHERE_MULTI_OR) {
      pIdx = pLevel->u.pCoveringIdx;
    }
    if (pIdx && !db->mallocFailed) {
      if (pWInfo->eOnePass == ONEPASS_OFF || !((pIdx->pTable->tabFlags & 128) == 0)) {
        last = iEnd;
      } else {
        last = pWInfo->iEndWhere;
      }
      if (pIdx->bHasExpr) {
        disableIndexedExprs(pParse,pLevel->iIdxCur);
      }
      k = pLevel->addrBody + 1;

      pOp = sqlite3VdbeGetOp(v,k);
      pLastOp = pOp + (last - k);
      //assert( pOp<=pLastOp );
      do {
        if (pOp->p1 != pLevel->iTabCur) {
          // no-op
        } else if (pOp->opcode == OP_Column) {
          I64 x = pOp->p2;
          //assert( pIdx->pTable==pTab );

          if (!((pTab->tabFlags & 128) == 0)) {
            CIndex *pPk = sqlite3PrimaryKeyIndex(pTab);
            x = pPk->aiColumn[x];
            //assert( x>=0 );
          } else {
            x = sqlite3StorageColumnToTable(pTab,SqI16(x));
          }
          x = sqlite3TableColumnToIndex(pIdx,x);
          if (x >= 0) {
            pOp->p2 = x;
            pOp->p1 = pLevel->iIdxCur;
          } else if (pLoop->wsFlags & (WHERE_IDX_ONLY | WHERE_EXPRIDX)) {
            if (pLoop->wsFlags & WHERE_IDX_ONLY) {
              // An error. pLoop is supposed to be a covering index loop,
              //and yet the VM code refers to a column of the table that
              //is not part of the index.
              sqlite3ErrorMsg(pParse,"internal query planner error");
              pParse->rc = SQLITE_INTERNAL;
            } else {
              // The WHERE_EXPRIDX flag is set by the planner when it is likely
              //that pLoop is a covering index loop, but it is not possible
              //to be 100% sure. In this case, any OP_Explain opcode
              //corresponding to this loop describes the index as a "COVERING
              //INDEX". But, pOp proves that pLoop is not actually a covering
              //index loop. So clear the WHERE_EXPRIDX flag and rewrite the
              //text that accompanies the OP_Explain opcode, if any.
              pLoop->wsFlags &= -0x4000001;
              sqlite3WhereAddExplainText(pParse,pLevel->addrBody - 1,pTabList,pLevel,
                  pWInfo->wctrlFlags);
            }
          }
        } else if (pOp->opcode == OP_Rowid) {
          pOp->p1 = pLevel->iIdxCur;
          pOp->opcode = OP_IdxRowid;
        } else if (pOp->opcode == OP_IfNullRow) {
          pOp->p1 = pLevel->iIdxCur;
        }

      } while (++pOp < pLastOp);

    }
  }

  // The "break" point is here, just past the end of the outer loop.
  //Set it.
  sqlite3VdbeResolveLabel(v,pWInfo->iBreak);

  // Final cleanup
  pParse->nQueryLoop = pWInfo->savedNQueryLoop;
  whereInfoFree(db,pWInfo);
  pParse->withinRJSubrtn -= nRJ;
  return;
}
;;

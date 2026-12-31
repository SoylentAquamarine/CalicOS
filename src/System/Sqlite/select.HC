//select.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3JoinType_aKeyword sqlite3JoinType_aKeyword[7];
U8 sqlite3JoinType_zKeyText[34]=
{
 110,97,116,117,114,97,108,101,102,116,111,117,116,101,114,105,103,104,116,102,117,108,108,105,
 110,110,101,114,99,114,111,115,115,0};
CToken sqlite3ProcessJoin_tkCoalesce;

//Delete all the content of a Select structure.  Deallocate the structure
//itself depending on the value of bFree
//If bFree==1, call sqlite3DbFree() on the p object.
//If bFree==0, Leave the first Select object unfreed
U0 clearSelect(Csqlite3 *db, CSelect *p, I32 bFree)
{
  //assert( db!=0 );
  while (p) {
    CSelect *pPrior = p->pPrior;
    sqlite3ExprListDelete(db,p->pEList);
    sqlite3SrcListDelete(db,p->pSrc);
    sqlite3ExprDelete(db,p->pWhere);
    sqlite3ExprListDelete(db,p->pGroupBy);
    sqlite3ExprDelete(db,p->pHaving);
    sqlite3ExprListDelete(db,p->pOrderBy);
    sqlite3ExprDelete(db,p->pLimit);
    if (p->pWith) {
      sqlite3WithDelete(db,p->pWith);
    }
    if (p->pWinDefn) {
      sqlite3WindowListDelete(db,p->pWinDefn);
    }
    while (p->pWin) {
      //assert( p->pWin->ppThis==&p->pWin );
      sqlite3WindowUnlinkFromSelect(p->pWin);
    }
    if (bFree) {
      sqlite3DbNNFreeNN(db,p);
    }
    p = pPrior;
    bFree = 1;
  }
}

//Initialize a SelectDest structure.
U0 sqlite3SelectDestInit(CSelectDest *pDest, I32 eDest, I32 iParm)
{
  pDest->eDest = eDest & 0xFF;
  pDest->iSDParm = iParm;
  pDest->iSDParm2 = 0;
  pDest->zAffSdst = 0;
  pDest->iSdst = 0;
  pDest->nSdst = 0;
}

//Allocate a new Select structure and return a pointer to that
//structure.
CSelect *sqlite3SelectNew(CParse *pParse, CExprList *pEList, CSrcList *pSrc, CExpr *pWhere,
    CExprList *pGroupBy, CExpr *pHaving, CExprList *pOrderBy, U32 selFlags, CExpr *pLimit)
{
  CSelect *pNew;
  CSelect *pAllocated;
  CSelect standin;
  pAllocated = pNew = sqlite3DbMallocRawNN(pParse->db,sizeof(CSelect));
  if (pNew == 0) {
    //assert( pParse->db->mallocFailed );
    pNew = &standin;
  }
  if (pEList == 0) {
    pEList = sqlite3ExprListAppend(pParse,0,sqlite3Expr(pParse->db,SQTK_ASTERISK,0));
  }
  pNew->pEList = pEList;
  pNew->op = SQTK_SELECT;
  pNew->selFlags = selFlags;
  pNew->iLimit = 0;
  pNew->iOffset = 0;
  pNew->selId = SqI32(++pParse->nSelect);
  pNew->nSelectRow = 0;
  if (pSrc == 0) {
    pSrc = sqlite3DbMallocZero(pParse->db,offset(CSrcList.a) + sizeof(CSrcItem));
  }
  pNew->pSrc = pSrc;
  pNew->pWhere = pWhere;
  pNew->pGroupBy = pGroupBy;
  pNew->pHaving = pHaving;
  pNew->pOrderBy = pOrderBy;
  pNew->pPrior = 0;
  pNew->pNext = 0;
  pNew->pLimit = pLimit;
  pNew->pWith = 0;
  pNew->pWin = 0;
  pNew->pWinDefn = 0;
  if (pParse->db->mallocFailed) {
    clearSelect(pParse->db,pNew,pNew != &standin);
    pAllocated = 0;
  } else {
    //assert( pNew->pSrc!=0 || pParse->nErr>0 );
  }
  return pAllocated;
}

//Delete the given Select structure and all of its substructures.
U0 sqlite3SelectDelete(Csqlite3 *db, CSelect *p)
{
  if (p) {
    clearSelect(db,p,1);
  }
}

U0 sqlite3SelectDeleteGeneric(Csqlite3 *db, U8 *p)
{
  if (p) {
    clearSelect(db,p(CSelect *),1);
  }
}

//Return a pointer to the right-most SELECT statement in a compound.
CSelect *findRightmost(CSelect *p)
{
  while (p->pNext) {
    p = p->pNext;
  }
  return p;
}

//Given 1 to 3 identifiers preceding the JOIN keyword, determine the
//type of join.  Return an integer constant that expresses that type
//in terms of the following bit values:
//    JT_INNER
//    JT_CROSS
//    JT_OUTER
//    JT_NATURAL
//    JT_LEFT
//    JT_RIGHT
//A full outer join is the combination of JT_LEFT and JT_RIGHT.
//If an illegal or unsupported join type is seen, then still return
//a join type, but put an error in the pParse structure.
//These are the valid join types:
//     pA       pB       pC               Return Value
//    -------  -----    -----             ------------
//    CROSS      -        -                 JT_CROSS
//    INNER      -        -                 JT_INNER
//    LEFT       -        -                 JT_LEFT|JT_OUTER
//    LEFT     OUTER      -                 JT_LEFT|JT_OUTER
//    RIGHT      -        -                 JT_RIGHT|JT_OUTER
//    RIGHT    OUTER      -                 JT_RIGHT|JT_OUTER
//    FULL       -        -                 JT_LEFT|JT_RIGHT|JT_OUTER
//    FULL     OUTER      -                 JT_LEFT|JT_RIGHT|JT_OUTER
//    NATURAL  INNER      -                 JT_NATURAL|JT_INNER
//    NATURAL  LEFT       -                 JT_NATURAL|JT_LEFT|JT_OUTER
//    NATURAL  LEFT     OUTER               JT_NATURAL|JT_LEFT|JT_OUTER
//    NATURAL  RIGHT      -                 JT_NATURAL|JT_RIGHT|JT_OUTER
//    NATURAL  RIGHT    OUTER               JT_NATURAL|JT_RIGHT|JT_OUTER
//    NATURAL  FULL       -                 JT_NATURAL|JT_LEFT|JT_RIGHT
//    NATURAL  FULL     OUTER               JT_NATRUAL|JT_LEFT|JT_RIGHT
//To preserve historical compatibly, SQLite also accepts a variety
//of other non-standard and in many cases nonsensical join types.
//This routine makes as much sense at it can from the nonsense join
//type and returns a result.  Examples of accepted nonsense join types
//include but are not limited to:
//         INNER CROSS JOIN        ->   same as JOIN
//         NATURAL CROSS JOIN      ->   same as NATURAL JOIN
//         OUTER LEFT JOIN         ->   same as LEFT JOIN
//         LEFT NATURAL JOIN       ->   same as NATURAL LEFT JOIN
//         LEFT RIGHT JOIN         ->   same as FULL JOIN
//         RIGHT OUTER FULL JOIN   ->   same as FULL JOIN
//         CROSS CROSS CROSS JOIN  ->   same as JOIN
//The only restrictions on the join type name are:
//   *   "INNER" cannot appear together with "OUTER", "LEFT", "RIGHT",
//       or "FULL".
//   *   "CROSS" cannot appear together with "OUTER", "LEFT", "RIGHT,
//       or "FULL".
//   *   If "OUTER" is present then there must also be one of
//       "LEFT", "RIGHT", or "FULL"
I32 sqlite3JoinType(CParse *pParse, CToken *pA, CToken *pB, CToken *pC)
{
  I64 jointype = 0;
  CToken *apAll[3];
  CToken *p;
  //   0123456789 123456789 123456789 123
  I64 i;
  I64 j;
  apAll[0] = pA;
  apAll[1] = pB;
  apAll[2] = pC;
  for (i = 0; i < 3 && apAll[i]; i++) {
    p = apAll[i];
    for (j = 0; j < 7*sizeof(Csqlite3JoinType_aKeyword)/sizeof(Csqlite3JoinType_aKeyword); j++) {
      if (p->n == sqlite3JoinType_aKeyword[j].nChar && sqlite3_strnicmp(p->z,
          &sqlite3JoinType_zKeyText[sqlite3JoinType_aKeyword[j].i],SqI32(p->n)) == 0) {
        jointype |= sqlite3JoinType_aKeyword[j].code;
        break;
      }
    }
    if (j >= 7*sizeof(Csqlite3JoinType_aKeyword)/sizeof(Csqlite3JoinType_aKeyword)) {
      jointype |= JT_ERROR;
      break;
    }
  }
  if ((jointype & (JT_INNER | JT_OUTER)) == (JT_INNER | JT_OUTER) || (jointype & JT_ERROR) != 0 ||
      (jointype & (JT_OUTER | JT_LEFT | JT_RIGHT)) == JT_OUTER) {
    U8 *zSp1 = " ";
    U8 *zSp2 = " ";
    if (pB == 0) {
      zSp1++;
    }
    if (pC == 0) {
      zSp2++;
    }
    sqlite3ErrorMsg(pParse,"unknown join type: %T%s%T%s%T",pA,zSp1,pB,zSp2,pC);
    jointype = JT_INNER;
  }
  return jointype;
}

//Return the index of a column in a table.  Return -1 if the column
//is not contained in the table.
I32 sqlite3ColumnIndex(CTable *pTab, U8 *zCol)
{
  I64 i;
  I64 h;
  CColumn *aCol;
  I64 nCol;

  h = sqlite3StrIHash(zCol);
  aCol = pTab->aCol;
  nCol = pTab->nCol;

  // See if the aHx gives us a lucky match
  i = pTab->aHx[h%16];
  //assert( i<nCol );
  if (aCol[i].hName == h && sqlite3StrICmp(aCol[i].zCnName,zCol) == 0) {
    return i;
  }

  // No lucky match from the hash table.  Do a full search.
  i = 0;
  while (1) {
    //exit-by-break
    if (aCol[i].hName == h && sqlite3StrICmp(aCol[i].zCnName,zCol) == 0) {
      return i;
    }
    i++;
    if (i >= nCol) {
      break;
    }
  }
  return -1;
}

//Mark a subquery result column as having been used.
U0 sqlite3SrcItemColumnUsed(CSrcItem *pItem, I32 iCol)
{
  //assert( pItem!=0 );
  //assert( (int)pItem->fg.isNestedFrom == IsNestedFrom(pItem) );
  if (pItem->fg.isNestedFrom) {
    CExprList *pResults;
    //assert( pItem->fg.isSubquery );
    //assert( pItem->u4.pSubq!=0 );
    //assert( pItem->u4.pSubq->pSelect!=0 );
    pResults = pItem->u4.pSubq->pSelect->pEList;
    //assert( pResults!=0 );
    //assert( iCol>=0 && iCol<pResults->nExpr );
    pResults->a[iCol].fg.bUsed = 1;
  }
}

//Search the tables iStart..iEnd (inclusive) in pSrc, looking for a
//table that has a column named zCol.  The search is left-to-right.
//The first match found is returned.
//When found, set *piTab and *piCol to the table index and column index
//of the matching column and return TRUE.
//If not found, return FALSE.
I32 tableAndColumnIndex(CSrcList *pSrc, I32 iStart, I32 iEnd, U8 *zCol, I32 *piTab, I32 *piCol,
    I32 bIgnoreHidden)
{
  I64 i;  //For looping over tables in pSrc
  I64 iCol;  //Index of column matching zCol

  //assert( iEnd<pSrc->nSrc );
  //assert( iStart>=0 );
  //assert( (piTab==0)==(piCol==0) );  //Both or neither are NULL

  for (i = iStart; i <= iEnd; i++) {
    iCol = sqlite3ColumnIndex(pSrc->a[i].pSTab,zCol);
    if (iCol >= 0 && (bIgnoreHidden == 0 || 0 == 0)) {
      if (piTab) {
        sqlite3SrcItemColumnUsed(&pSrc->a[i],iCol);
        *piTab = i;
        *piCol = iCol;
      }
      return 1;
    }
  }
  return 0;
}

//Set the EP_OuterON property on all terms of the given expression.
//And set the Expr.w.iJoin to iTable for every term in the
//expression.
//The EP_OuterON property is used on terms of an expression to tell
//the OUTER JOIN processing logic that this term is part of the
//join restriction specified in the ON or USING clause and not a part
//of the more general WHERE clause.  These terms are moved over to the
//WHERE clause during join processing but we need to remember that they
//originated in the ON or USING clause.
//The Expr.w.iJoin tells the WHERE clause processing that the
//expression depends on table w.iJoin even if that table is not
//explicitly mentioned in the expression.  That information is needed
//for cases like this:
//   SELECT * FROM t1 LEFT JOIN t2 ON t1.a=t2.b AND t1.x=5
//The where clause needs to defer the handling of the t1.x=5
//term until after the t2 loop of the join.  In that way, a
//NULL t2 row will be inserted whenever t1.x!=5.  If we do not
//defer the handling of t1.x=5, it will be processed immediately
//after the t1 loop and rows with t1.x!=5 will never appear in
//the output, which is incorrect.
U0 sqlite3SetJoinExpr(CExpr *p, I32 iTable, U32 joinFlag)
{
  //assert( joinFlag==EP_OuterON || joinFlag==EP_InnerON );
  while (p) {
    p->flags |= joinFlag;
    //assert( !ExprHasProperty(p, EP_TokenOnly|EP_Reduced) );
    p->w.iJoin = iTable;
    if ((p->flags & 4096) == 0) {
      if (p->x.pList) {
        I64 i;
        for (i = 0; i < p->x.pList->nExpr; i++) {
          sqlite3SetJoinExpr(p->x.pList->a[i].pExpr,iTable,joinFlag);
        }
      }
    }
    sqlite3SetJoinExpr(p->pLeft,iTable,joinFlag);
    p = p->pRight;
  }
}

// Undo the work of sqlite3SetJoinExpr().  This is used when a LEFT JOIN
//is simplified into an ordinary JOIN, and when an ON expression is
//"pushed down" into the WHERE clause of a subquery.
//Convert every term that is marked with EP_OuterON and w.iJoin==iTable into
//an ordinary term that omits the EP_OuterON mark.  Or if iTable<0, then
//just clear every EP_OuterON and EP_InnerON mark from the expression tree.
//If nullable is true, that means that Expr p might evaluate to NULL even
//if it is a reference to a NOT NULL column.  This can happen, for example,
//if the table that p references is on the left side of a RIGHT JOIN.
//If nullable is true, then take care to not remove the EP_CanBeNull bit.
//See forum thread https://sqlite.org/forum/forumpost/b40696f50145d21c
U0 unsetJoinExpr(CExpr *p, I32 iTable, I32 nullable)
{
  while (p) {
    if (iTable < 0 || ((p->flags & 1) != 0 && p->w.iJoin == iTable)) {
      p->flags &= ~(1 | 2) & 0xFFFFFFFF;
      if (iTable >= 0) {
        p->flags |= 2;
      }
    }
    if (p->op == SQTK_COLUMN && p->iTable == iTable && !nullable) {
      p->flags &= 0xFFDFFFFF;
    }
    if (p->op == SQTK_FUNCTION) {
      //assert( ExprUseXList(p) );
      //assert( p->pLeft==0 );
      if (p->x.pList) {
        I64 i;
        for (i = 0; i < p->x.pList->nExpr; i++) {
          unsetJoinExpr(p->x.pList->a[i].pExpr,iTable,nullable);
        }
      }
    }
    unsetJoinExpr(p->pLeft,iTable,nullable);
    p = p->pRight;
  }
}

//Tree walker expression callback for clearOuterOnExpr().
//If the Expr node is marked as coming from an outer join for
//table pWalker->u.iCur, then clear its join markers completely.
I32 clearOuterOnExprCb(CWalker *pWalker, CExpr *p)
{
  if ((p->flags & 1) != 0 && p->w.iJoin == pWalker->u.iCur) {
    p->flags &= ~(1 | 2) & 0xFFFFFFFF;
  }
  return WRC_Continue;
}

//Remove the EP_OuterON mark, without substituting EP_InnerON, from every
//term of the expression tree p that is marked EP_OuterON with w.iJoin==iTable.
//The resulting terms are ordinary WHERE-clause terms.
//This is used when table iTable was marked as an outer-join table only
//because it was the left operand of a RIGHT JOIN (JT_LTORJ) and that
//status has been removed by OUTER JOIN strength reduction.
U0 clearOuterOnExpr(CExpr *p, I32 iTable)
{
  CWalker w;
  MemSet(&w,0,sizeof(CWalker));
  w.u.iCur = iTable;
  w.xExprCallback = &clearOuterOnExprCb;
  w.xSelectCallback = 0;
  sqlite3WalkExpr(&w,p);
}

//This routine processes the join information for a SELECT statement.
//  *  A NATURAL join is converted into a USING join.  After that, we
//     do not need to be concerned with NATURAL joins and we only have
//     think about USING joins.
//  *  ON and USING clauses result in extra terms being added to the
//     WHERE clause to enforce the specified constraints.  The extra
//     WHERE clause terms will be tagged with EP_OuterON or
//     EP_InnerON so that we know that they originated in ON/USING.
//The terms of a FROM clause are contained in the Select.pSrc structure.
//The left most table is the first entry in Select.pSrc.  The right-most
//table is the last entry.  The join operator is held in the entry to
//the right.  Thus entry 1 contains the join operator for the join between
//entries 0 and 1.  Any ON or USING clauses associated with the join are
//also attached to the right entry.
//This routine returns the number of errors encountered.
I32 sqlite3ProcessJoin(CParse *pParse, CSelect *p)
{
  I64 sq_t1;
  I64 sq_t2;
  CSrcList *pSrc;  //All tables in the FROM clause
  I64 i;
  I64 j;  //Loop counters
  CSrcItem *pLeft;  //Left table being joined
  CSrcItem *pRight;  //Right table being joined
  I64 bSeenTFunc = 0;  //True if have seen table-valued function

  pSrc = p->pSrc;
  if (pSrc->nSrc <= 1) {
    return 0;
  }
  pLeft = &pSrc->a[0];
  pRight = &pLeft[1];
  for (i = 0; i < pSrc->nSrc - 1; i++,pRight++,pLeft++) {
    CTable *pRightTab = pRight->pSTab;
    I64 joinType;

    if (pLeft->pSTab == 0 || pRightTab == 0) {
      continue;
    }
    if ((pRight->fg.jointype & JT_OUTER) != 0) {
      sq_t1 = EP_OuterON;
    } else {
      sq_t1 = EP_InnerON;
    }
    joinType = sq_t1;

    // If this is a NATURAL join, synthesize an appropriate USING clause
    //to specify which columns should be joined.
    if (pRight->fg.jointype & JT_NATURAL) {
      CIdList *pUsing = 0;
      if (pRight->fg.isUsing || pRight->u3.pOn) {
        sqlite3ErrorMsg(pParse,"a NATURAL join may not have an ON or USING clause",0);
        return 1;
      }
      for (j = 0; j < pRightTab->nCol; j++) {
        U8 *zName;  //Name of column in the right table

        if (0) {
          continue;
        }
        zName = pRightTab->aCol[j].zCnName;
        if (tableAndColumnIndex(pSrc,0,i,zName,0,0,1)) {
          pUsing = sqlite3IdListAppend(pParse,pUsing,0);
          if (pUsing) {
            //assert( pUsing->nId>0 );
            //assert( pUsing->a[pUsing->nId-1].zName==0 );
            pUsing->a[pUsing->nId - 1].zName = sqlite3DbStrDup(pParse->db,zName);
          }
        }
      }
      if (pUsing) {
        pRight->fg.isUsing = 1;
        pRight->fg.isSynthUsing = 1;
        pRight->u3.pUsing = pUsing;
      }
      if (pParse->nErr) {
        return 1;
      }
    }

    // Create extra terms on the WHERE clause for each column named
    //in the USING clause.  Example: If the two tables to be joined are
    //A and B and the USING clause names X, Y, and Z, then add this
    //to the WHERE clause:    A.X=B.X AND A.Y=B.Y AND A.Z=B.Z
    //Report an error if any column mentioned in the USING clause is
    //not contained in both tables to be joined.
    if (pRight->fg.isUsing) {
      CIdList *pList = pRight->u3.pUsing;
      Csqlite3 *db = pParse->db;
      //assert( pList!=0 );
      for (j = 0; j < pList->nId; j++) {
        // Name of the term in the USING clause
        I32 iLeft;  //Table on the left with matching column name
        I32 iLeftCol;  //Column number of matching column on the left
        I64 iRightCol;  //Column number of matching column on the right
        CExpr *pE1;  //Reference to the column on the LEFT of the join
        CExpr *pE2;  //Reference to the column on the RIGHT of the join
        CExpr *pEq;  //Equality constraint.  pE1 == pE2

        zName = pList->a[j].zName;
        iRightCol = sqlite3ColumnIndex(pRightTab,zName);
        if (iRightCol < 0 || tableAndColumnIndex(pSrc,0,i,zName,&iLeft,&iLeftCol,
            pRight->fg.isSynthUsing) == 0) {
          sqlite3ErrorMsg(pParse,"cannot join using column %s - column not present in both tables",
              zName);
          return 1;
        }
        pE1 = sqlite3CreateColumnExpr(db,pSrc,iLeft,iLeftCol);
        sqlite3SrcItemColumnUsed(&pSrc->a[iLeft],iLeftCol);
        if ((pSrc->a[0].fg.jointype & JT_LTORJ) != 0 && pParse->nErr == 0) {
          // This branch runs if the query contains one or more RIGHT or FULL
          //JOINs.  If only a single table on the left side of this join
          //contains the zName column, then this branch is a no-op.
          //But if there are two or more tables on the left side
          //of the join, construct a coalesce() function that gathers all
          //such tables.  Raise an error if more than one of those references
          //to zName is not also within a prior USING clause.

          //We really ought to raise an error if there are two or more
          //non-USING references to zName on the left of an INNER or LEFT
          //JOIN.  But older versions of SQLite do not do that, so we avoid
          //adding a new error so as to not break legacy applications.
          CExprList *pFuncArgs = 0;  //Arguments to the coalesce()
          //assert( pE1!=0 );
          pE1->flags |= 0x200000;
          while (tableAndColumnIndex(pSrc,iLeft + 1,i,zName,&iLeft,&iLeftCol,
              pRight->fg.isSynthUsing) != 0) {
            if (pSrc->a[iLeft].fg.isUsing == 0 || sqlite3IdListIndex(pSrc->a[iLeft].u3.pUsing,
                zName) < 0) {
              sqlite3ErrorMsg(pParse,"ambiguous reference to %s in USING()",zName);
              break;
            }
            pFuncArgs = sqlite3ExprListAppend(pParse,pFuncArgs,pE1);
            pE1 = sqlite3CreateColumnExpr(db,pSrc,iLeft,iLeftCol);
            sqlite3SrcItemColumnUsed(&pSrc->a[iLeft],iLeftCol);
          }
          if (pFuncArgs) {
            pFuncArgs = sqlite3ExprListAppend(pParse,pFuncArgs,pE1);
            pE1 = sqlite3ExprFunction(pParse,pFuncArgs,&sqlite3ProcessJoin_tkCoalesce,0);
            if (pE1) {
              pE1->affExpr = SQLITE_AFF_DEFER;
            }
          }
        } else if ((pSrc->a[i + 1].fg.jointype & JT_LEFT) != 0 && pParse->nErr == 0) {
          //assert( pE1!=0 );
          pE1->flags |= 0x200000;
        }
        pE2 = sqlite3CreateColumnExpr(db,pSrc,i + 1,iRightCol);
        sqlite3SrcItemColumnUsed(pRight,iRightCol);
        pEq = sqlite3PExpr(pParse,SQTK_EQ,pE1,pE2);
        //assert( pE2!=0 || pEq==0 );
        if (pEq) {
          pEq->flags |= joinType;
          //assert( !ExprHasProperty(pEq, EP_TokenOnly|EP_Reduced) );
          pEq->w.iJoin = pE2->iTable;
        }
        p->pWhere = sqlite3ExprAnd(pParse,p->pWhere,pEq);
        if (pParse->nErr) {
          return 1;
        }
      }
      // Add the ON clause to the end of the WHERE clause, connected by
      //an AND operator.
    } else if (pRight->u3.pOn) {
      sqlite3SetJoinExpr(pRight->u3.pOn,pRight->iCursor,joinType);
      p->pWhere = sqlite3ExprAnd(pParse,p->pWhere,pRight->u3.pOn);
      pRight->u3.pOn = 0;
      pRight->fg.isOn = 1;
      p->selFlags |= SF_OnToWhere;
    }

    if (bSeenTFunc == 0) {
      if (pLeft->fg.isTabFunc && pLeft->u1.pFuncArg) {
        sq_t2 = 1;
      } else {
        sq_t2 = 0;
      }
      bSeenTFunc = sq_t2;
    }

    // We also need to call sqlite3SelectCheckOnClauses() to verify that
    //table-valued function arguments do not illegally refer to any tables to
    //their right. This test is required if either (a) there is a RIGHT JOIN
    //in the SrcList, or (b) there is a LEFT JOIN to the right of a
    //table-valued function.
    if ((pRight->fg.isTabFunc && joinType == EP_OuterON && pRight->u1.pFuncArg) || (bSeenTFunc &&
        joinType == EP_OuterON)) {
      p->selFlags |= SF_OnToWhere;
    }
  }
  return 0;
}

//This routine does the work of loading query data into an array of
//registers so that it can be added to the sorter.
U0 innerLoopLoadRow(CParse *pParse, CSelect *pSelect, CRowLoadInfo *pInfo)
{
  sqlite3ExprCodeExprList(pParse,pSelect->pEList,pInfo->regResult,0,pInfo->ecelFlags);

}

//Code the OP_MakeRecord instruction that generates the entry to be
//added into the sorter.
//Return the register in which the result is stored.
I32 makeSorterRecord(CParse *pParse, CSortCtx *pSort, CSelect *pSelect, I32 regBase, I32 nBase)
{
  I64 nOBSat = pSort->nOBSat;
  CVdbe *v = pParse->pVdbe;
  I64 regOut = SqI32(++pParse->nMem);
  if (pSort->pDeferredRowLoad) {
    innerLoopLoadRow(pParse,pSelect,pSort->pDeferredRowLoad);
  }
  sqlite3VdbeAddOp3(v,OP_MakeRecord,regBase + nOBSat,nBase - nOBSat,regOut);
  return regOut;
}

//Generate code that will push the record in registers regData
//through regData+nData-1 onto the sorter.
U0 pushOntoSorter(CParse *pParse, CSortCtx *pSort, CSelect *pSelect, I32 regData, I32 regOrigData,
    I32 nData, I32 nPrefixReg)
{
  I64 sq_t1;
  I64 sq_t2;
  CVdbe *v = pParse->pVdbe;  //Stmt under construction
  I64 bSeq = (pSort->sortFlags & SORTFLAG_UseSorter) == 0;
  I64 nExpr = pSort->pOrderBy->nExpr;  //No. of ORDER BY terms
  I64 nBase = nExpr + bSeq + nData;  //Fields in sorter record
  I64 regBase;  //Regs for sorter record
  I64 regRecord = 0;  //Assembled sorter record
  I64 nOBSat = pSort->nOBSat;  //ORDER BY terms to skip
  I64 op;  //Opcode to add sorter record to sorter
  I64 iLimit;  //LIMIT counter
  I64 iSkip = 0;  //End of the sorter insert loop

  //assert( bSeq==0 || bSeq==1 );

  // Three cases:
  //  (1) The data to be sorted has already been packed into a Record
  //      by a prior OP_MakeRecord.  In this case nData==1 and regData
  //      will be completely unrelated to regOrigData.
  //  (2) All output columns are included in the sort record.  In that
  //      case regData==regOrigData.
  //  (3) Some output columns are omitted from the sort record due to
  //      the SQLITE_ENABLE_SORTER_REFERENCES optimization, or due to the
  //      SQLITE_ECEL_OMITREF optimization, or due to the
  //      SortCtx.pDeferredRowLoad optimization.  In any of these cases
  //      regOrigData is 0 to prevent this routine from trying to copy
  //      values that might not yet exist.
  //assert( nData==1 || regData==regOrigData || regOrigData==0 );

  if (nPrefixReg) {
    //assert( nPrefixReg==nExpr+bSeq );
    regBase = regData - nPrefixReg;
  } else {
    regBase = pParse->nMem + 1;
    pParse->nMem += nBase;
  }
  //assert( pSelect->iOffset==0 || pSelect->iLimit!=0 );
  if (pSelect->iOffset) {
    iLimit = pSelect->iOffset + 1;
  } else {
    iLimit = pSelect->iLimit;
  }
  pSort->labelDone = sqlite3VdbeMakeLabel(pParse);
  if (regOrigData) {
    sq_t1 = SQLITE_ECEL_REF;
  } else {
    sq_t1 = 0;
  }
  sqlite3ExprCodeExprList(pParse,pSort->pOrderBy,regBase,regOrigData,SQLITE_ECEL_DUP | sq_t1);
  if (bSeq) {
    sqlite3VdbeAddOp2(v,OP_Sequence,pSort->iECursor,regBase + nExpr);
  }
  if (nPrefixReg == 0 && nData > 0) {
    sqlite3ExprCodeMove(pParse,regData,regBase + nExpr + bSeq,nData);
  }
  if (nOBSat > 0) {
    I64 regPrevKey;  //The first nOBSat columns of the previous row
    I64 addrFirst;  //Address of the OP_IfNot opcode
    I64 addrJmp;  //Address of the OP_Jump opcode
    CVdbeOp *pOp;  //Opcode that opens the sorter
    I64 nKey;  //Number of sorting key columns, including OP_Sequence
    CKeyInfo *pKI;  //Original KeyInfo on the sorter table

    regRecord = makeSorterRecord(pParse,pSort,pSelect,regBase,nBase);
    regPrevKey = pParse->nMem + 1;
    pParse->nMem += pSort->nOBSat;
    nKey = nExpr - pSort->nOBSat + bSeq;
    if (bSeq) {
      addrFirst = sqlite3VdbeAddOp1(v,OP_IfNot,regBase + nExpr);
    } else {
      addrFirst = sqlite3VdbeAddOp1(v,OP_SequenceTest,pSort->iECursor);
    }
    sqlite3VdbeAddOp3(v,OP_Compare,regPrevKey,regBase,pSort->nOBSat);
    pOp = sqlite3VdbeGetOp(v,pSort->addrSortIndex);
    if (pParse->db->mallocFailed) {
      return;
    }
    pOp->p2 = nKey + nData;
    pKI = pOp->p4.pKeyInfo;
    MemSet(pKI->aSortFlags,0,pKI->nKeyField);  //Makes OP_Jump testable
    sqlite3VdbeChangeP4(v,-1,pKI(U8 *),P4_KEYINFO);
    pOp->p4.pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pSort->pOrderBy,nOBSat,
        pKI->nAllField - pKI->nKeyField - 1);
    pOp = 0;  //Ensure pOp not used after sqlite3VdbeAddOp3()
    addrJmp = sqlite3VdbeCurrentAddr(v);
    sqlite3VdbeAddOp3(v,OP_Jump,addrJmp + 1,0,addrJmp + 1);
    pSort->labelBkOut = sqlite3VdbeMakeLabel(pParse);
    pSort->regReturn = SqI32(++pParse->nMem);
    sqlite3VdbeAddOp2(v,OP_Gosub,pSort->regReturn,pSort->labelBkOut);
    sqlite3VdbeAddOp1(v,OP_ResetSorter,pSort->iECursor);
    if (iLimit) {
      sqlite3VdbeAddOp2(v,OP_IfNot,iLimit,pSort->labelDone);
    }
    sqlite3VdbeJumpHere(v,addrFirst);
    sqlite3ExprCodeMove(pParse,regBase,regPrevKey,pSort->nOBSat);
    sqlite3VdbeJumpHere(v,addrJmp);
  }
  if (iLimit) {
    // At this point the values for the new sorter entry are stored
    //in an array of registers. They need to be composed into a record
    //and inserted into the sorter if either (a) there are currently
    //less than LIMIT+OFFSET items or (b) the new record is smaller than
    //the largest record currently in the sorter. If (b) is true and there
    //are already LIMIT+OFFSET items in the sorter, delete the largest
    //entry before inserting the new one. This way there are never more
    //than LIMIT+OFFSET items in the sorter.

    //If the new record does not need to be inserted into the sorter,
    //jump to the next iteration of the loop. If the pSort->labelOBLopt
    //value is not zero, then it is a label of where to jump.  Otherwise,
    //just bypass the row insert logic.  See the header comment on the
    //sqlite3WhereOrderByLimitOptLabel() function for additional info.
    I64 iCsr = pSort->iECursor;
    sqlite3VdbeAddOp2(v,OP_IfNotZero,iLimit,sqlite3VdbeCurrentAddr(v) + 4);
    sqlite3VdbeAddOp2(v,OP_Last,iCsr,0);
    iSkip = sqlite3VdbeAddOp4Int(v,OP_IdxLE,iCsr,0,regBase + nOBSat,nExpr - nOBSat);
    sqlite3VdbeAddOp1(v,OP_Delete,iCsr);
  }
  if (regRecord == 0) {
    regRecord = makeSorterRecord(pParse,pSort,pSelect,regBase,nBase);
  }
  if (pSort->sortFlags & SORTFLAG_UseSorter) {
    op = OP_SorterInsert;
  } else {
    op = OP_IdxInsert;
  }
  sqlite3VdbeAddOp4Int(v,op,pSort->iECursor,regRecord,regBase + nOBSat,nBase - nOBSat);
  if (iSkip) {
    if (pSort->labelOBLopt) {
      sq_t2 = pSort->labelOBLopt;
    } else {
      sq_t2 = sqlite3VdbeCurrentAddr(v);
    }
    sqlite3VdbeChangeP2(v,iSkip,sq_t2);
  }

}

//Add code to implement the OFFSET
U0 codeOffset(CVdbe *v, I32 iOffset, I32 iContinue)
{
  if (iOffset > 0) {
    sqlite3VdbeAddOp3(v,OP_IfPos,iOffset,iContinue,1);
  }
}

//Add code that will check to make sure the array of registers starting at
//iMem form a distinct entry. This is used by both "SELECT DISTINCT ..." and
//distinct aggregates ("SELECT count(DISTINCT <expr>) ..."). Three strategies
//are available. Which is used depends on the value of parameter eTnctType,
//as follows:
//  WHERE_DISTINCT_UNORDERED/WHERE_DISTINCT_NOOP:
//    Build an ephemeral table that contains all entries seen before and
//    skip entries which have been seen before.
//    Parameter iTab is the cursor number of an ephemeral table that must
//    be opened before the VM code generated by this routine is executed.
//    The ephemeral cursor table is queried for a record identical to the
//    record formed by the current array of registers. If one is found,
//    jump to VM address addrRepeat. Otherwise, insert a new record into
//    the ephemeral cursor and proceed.
//    The returned value in this case is a copy of parameter iTab.
//  WHERE_DISTINCT_ORDERED:
//    In this case rows are being delivered sorted order. The ephemeral
//    table is not required. Instead, the current set of values
//    is compared against previous row. If they match, the new row
//    is not distinct and control jumps to VM address addrRepeat. Otherwise,
//    the VM program proceeds with processing the new row.
//    The returned value in this case is the register number of the first
//    in an array of registers used to store the previous result row so that
//    it can be compared to the next. The caller must ensure that this
//    register is initialized to NULL.  (The fixDistinctOpenEph() routine
//    will take care of this initialization.)
//  WHERE_DISTINCT_UNIQUE:
//    In this case it has already been determined that the rows are distinct.
//    No special action is required. The return value is zero.
//Parameter pEList is the list of expressions used to generated the
//contents of each row. It is used by this routine to determine (a)
//how many elements there are in the array of registers and (b) the
//collation sequences that should be used for the comparisons if
//eTnctType is WHERE_DISTINCT_ORDERED.
I32 codeDistinct(CParse *pParse, I32 eTnctType, I32 iTab, I32 addrRepeat, CExprList *pEList,
    I32 regElem)
{
  I64 iRet = 0;
  I64 nResultCol = pEList->nExpr;
  CVdbe *v = pParse->pVdbe;

  switch (eTnctType) {
    case WHERE_DISTINCT_ORDERED:
    {
      I64 i;
      I64 iJump;  //Jump destination
      I64 regPrev;  //Previous row content

      // Allocate space for the previous row
      iRet = regPrev = pParse->nMem + 1;
      pParse->nMem += nResultCol;

      iJump = sqlite3VdbeCurrentAddr(v) + nResultCol;
      for (i = 0; i < nResultCol; i++) {
        CCollSeq *pColl = sqlite3ExprCollSeq(pParse,pEList->a[i].pExpr);
        if (i < nResultCol - 1) {
          sqlite3VdbeAddOp3(v,OP_Ne,regElem + i,iJump,regPrev + i);
        } else {
          sqlite3VdbeAddOp3(v,OP_Eq,regElem + i,addrRepeat,regPrev + i);
        }
        sqlite3VdbeChangeP4(v,-1,pColl(U8 *),P4_COLLSEQ);
        sqlite3VdbeChangeP5(v,SQLITE_NULLEQ);
      }
      //assert( sqlite3VdbeCurrentAddr(v)==iJump || pParse->db->mallocFailed );
      sqlite3VdbeAddOp3(v,OP_Copy,regElem,regPrev,nResultCol - 1);
      break;
    }

    case WHERE_DISTINCT_UNIQUE:
    {
      // nothing to do
      break;
    }

    default:
    {
      I64 r1 = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp4Int(v,OP_Found,iTab,addrRepeat,regElem,nResultCol);
      sqlite3VdbeAddOp3(v,OP_MakeRecord,regElem,nResultCol,r1);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iTab,r1,regElem,nResultCol);
      sqlite3VdbeChangeP5(v,OPFLAG_USESEEKRESULT);
      sqlite3ReleaseTempReg(pParse,r1);
      iRet = iTab;
      break;
    }
  }

  return iRet;
}

//This routine runs after codeDistinct().  It makes necessary
//adjustments to the OP_OpenEphemeral opcode that the codeDistinct()
//routine made use of.  This processing must be done separately since
//sometimes codeDistinct is called before the OP_OpenEphemeral is actually
//laid down.
//WHERE_DISTINCT_NOOP:
//WHERE_DISTINCT_UNORDERED:
//    No adjustments necessary.  This function is a no-op.
//WHERE_DISTINCT_UNIQUE:
//    The ephemeral table is not needed.  So change the
//    OP_OpenEphemeral opcode into an OP_Noop.
//WHERE_DISTINCT_ORDERED:
//    The ephemeral table is not needed.  But we do need register
//    iVal to be initialized to NULL.  So change the OP_OpenEphemeral
//    into an OP_Null on the iVal register.
U0 fixDistinctOpenEph(CParse *pParse, I32 eTnctType, I32 iVal, I32 iOpenEphAddr)
{
  if (pParse->nErr == 0 && (eTnctType == WHERE_DISTINCT_UNIQUE ||
      eTnctType == WHERE_DISTINCT_ORDERED)) {
    CVdbe *v = pParse->pVdbe;
    sqlite3VdbeChangeToNoop(v,iOpenEphAddr);
    if (sqlite3VdbeGetOp(v,iOpenEphAddr + 1)->opcode == OP_Explain) {
      sqlite3VdbeChangeToNoop(v,iOpenEphAddr + 1);
    }
    if (eTnctType == WHERE_DISTINCT_ORDERED) {
      // Change the OP_OpenEphemeral to an OP_Null that sets the MEM_Cleared
      //bit on the first register of the previous value.  This will cause the
      //OP_Ne added in codeDistinct() to always fail on the first iteration of
      //the loop even if the first row is all NULLs.
      CVdbeOp *pOp = sqlite3VdbeGetOp(v,iOpenEphAddr);
      pOp->opcode = OP_Null;
      pOp->p1 = 1;
      pOp->p2 = iVal;
    }
  }
}

//This routine generates the code for the inside of the inner loop
//of a SELECT.
//If srcTab is negative, then the p->pEList expressions
//are evaluated in order to get the data for this row.  If srcTab is
//zero or more, then data is pulled from srcTab and p->pEList is used only
//to get the number of columns and the collation sequence for each column.
U0 selectInnerLoop(CParse *pParse, CSelect *p, I32 srcTab, CSortCtx *pSort, CDistinctCtx *pDistinct,
    CSelectDest *pDest, I32 iContinue, I32 iBreak)
{
  CVdbe *v = pParse->pVdbe;
  I64 i;
  I64 hasDistinct;  //True if the DISTINCT keyword is present
  I64 eDest = pDest->eDest;  //How to dispose of results
  I64 iParm = pDest->iSDParm;  //First argument to disposal method
  I64 nResultCol;  //Number of result columns
  I64 nPrefixReg = 0;  //Number of extra registers before regResult
  CRowLoadInfo sRowLoadInfo;  //Info for deferred row loading

  // Usually, regResult is the first cell in an array of memory cells
  //containing the current result row. In this case regOrig is set to the
  //same value. However, if the results are being sent to the sorter, the
  //values for any expressions that are also part of the sort-key are omitted
  //from this array. In this case regOrig is set to zero.
  I64 regResult;  //Start of memory holding current results
  I64 regOrig;  //Start of memory holding full result (or 0)

  //assert( v );
  //assert( p->pEList!=0 );
  if (pDistinct) {
    hasDistinct = pDistinct->eTnctType;
  } else {
    hasDistinct = WHERE_DISTINCT_NOOP;
  }
  if (pSort && pSort->pOrderBy == 0) {
    pSort = 0;
  }
  if (pSort == 0 && !hasDistinct) {
    //assert( iContinue!=0 );
    codeOffset(v,p->iOffset,iContinue);
  }

  // Pull the requested columns.
  nResultCol = p->pEList->nExpr;

  if (pDest->iSdst == 0) {
    if (pSort) {
      nPrefixReg = pSort->pOrderBy->nExpr;
      if (!(pSort->sortFlags & SORTFLAG_UseSorter)) {
        nPrefixReg++;
      }
      pParse->nMem += nPrefixReg;
    }
    pDest->iSdst = pParse->nMem + 1;
    pParse->nMem += nResultCol;
  } else if (pDest->iSdst + nResultCol > pParse->nMem) {
    // This is an error condition that can result, for example, when a SELECT
    //on the right-hand side of an INSERT contains more result columns than
    //there are columns in the table on the left.  The error will be caught
    //and reported later.  But we need to make sure enough memory is allocated
    //to avoid other spurious errors in the meantime.
    pParse->nMem += nResultCol;
  }
  pDest->nSdst = nResultCol;
  regOrig = regResult = pDest->iSdst;
  if (srcTab >= 0) {
    for (i = 0; i < nResultCol; i++) {
      sqlite3VdbeAddOp3(v,OP_Column,srcTab,i,regResult + i);
    }
  } else if (eDest != SRT_Exists || hasDistinct) {
    // If the destination is an EXISTS(...) expression, the actual
    //values returned by the SELECT are only required if the query is
    //DISTINCT.

    U8 noreg ecelFlags;  //"ecel" is an abbreviation of "ExprCodeExprList"
    CExprList *pEList;
    if (eDest == SRT_Mem || eDest == SRT_Output || eDest == SRT_Coroutine) {
      ecelFlags = SQLITE_ECEL_DUP;
    } else {
      ecelFlags = 0;
    }
    if (pSort && hasDistinct == 0 && eDest != SRT_EphemTab && eDest != SRT_Table) {
      // For each expression in p->pEList that is a copy of an expression in
      //the ORDER BY clause (pSort->pOrderBy), set the associated
      //iOrderByCol value to one more than the index of the ORDER BY
      //expression within the sort-key that pushOntoSorter() will generate.
      //This allows the p->pEList field to be omitted from the sorted record,
      //saving space and CPU cycles.
      ecelFlags |= SQLITE_ECEL_OMITREF | SQLITE_ECEL_REF;

      for (i = pSort->nOBSat; i < pSort->pOrderBy->nExpr; i++) {
        I64 j;
        if ((j = pSort->pOrderBy->a[i].u.x.iOrderByCol) > 0) {
          p->pEList->a[j - 1].u.x.iOrderByCol = i + 1 - pSort->nOBSat;
        }
      }

      // Adjust nResultCol to account for columns that are omitted
      //from the sorter by the optimizations in this branch
      pEList = p->pEList;
      for (i = 0; i < pEList->nExpr; i++) {
        if (pEList->a[i].u.x.iOrderByCol > 0) {
          nResultCol--;
          regOrig = 0;
        }
      }

      //assert( eDest==SRT_Set || eDest==SRT_Mem
      //           || eDest==SRT_Coroutine || eDest==SRT_Output
      //           || eDest==SRT_Upfrom );
    }
    sRowLoadInfo.regResult = regResult;
    sRowLoadInfo.ecelFlags = ecelFlags;

    if (p->iLimit && (ecelFlags & SQLITE_ECEL_OMITREF) != 0 && nPrefixReg > 0) {
      //assert( pSort!=0 );
      //assert( hasDistinct==0 );
      pSort->pDeferredRowLoad = &sRowLoadInfo;
      regOrig = 0;
    } else {
      innerLoopLoadRow(pParse,p,&sRowLoadInfo);
    }
  }

  // If the DISTINCT keyword was present on the SELECT statement
  //and this row has been seen before, then do not make this row
  //part of the result.
  if (hasDistinct) {
    I64 eType = pDistinct->eTnctType;
    I64 iTab = pDistinct->tabTnct;
    //assert( nResultCol==p->pEList->nExpr );
    iTab = codeDistinct(pParse,eType,iTab,iContinue,p->pEList,regResult);
    fixDistinctOpenEph(pParse,eType,iTab,pDistinct->addrTnct);
    if (pSort == 0) {
      codeOffset(v,p->iOffset,iContinue);
    }
  }

  switch (eDest) {
    // Store the result as data using a unique key.
    case SRT_Fifo:
    case SRT_DistFifo:
    case SRT_Table:
    case SRT_EphemTab:
    {
      I64 r1 = sqlite3GetTempRange(pParse,nPrefixReg + 1);
      sqlite3VdbeAddOp3(v,OP_MakeRecord,regResult,nResultCol,r1 + nPrefixReg);

      if (eDest == SRT_DistFifo) {
        // If the destination is DistFifo, then cursor (iParm+1) is open
        //on an ephemeral index. If the current row is already present
        //in the index, do not write it to the output. If not, add the
        //current row to the index and proceed with writing it to the
        //output table as well.
        I64 addr = sqlite3VdbeCurrentAddr(v) + 4;
        sqlite3VdbeAddOp4Int(v,OP_Found,iParm + 1,addr,r1,0);
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm + 1,r1,regResult,nResultCol);
        //assert( pSort==0 );
      }
      if (pSort) {
        //assert( regResult==regOrig );
        pushOntoSorter(pParse,pSort,p,r1 + nPrefixReg,regOrig,1,nPrefixReg);
      } else {
        I64 r2 = sqlite3GetTempReg(pParse);
        sqlite3VdbeAddOp2(v,OP_NewRowid,iParm,r2);
        sqlite3VdbeAddOp3(v,OP_Insert,iParm,r1,r2);
        sqlite3VdbeChangeP5(v,OPFLAG_APPEND);
        sqlite3ReleaseTempReg(pParse,r2);
      }
      sqlite3ReleaseTempRange(pParse,r1,nPrefixReg + 1);
      break;
    }

    case SRT_Upfrom:
    {
      if (pSort) {
        pushOntoSorter(pParse,pSort,p,regResult,regOrig,nResultCol,nPrefixReg);
      } else {
        I64 i2 = pDest->iSDParm2;
        r1 = sqlite3GetTempReg(pParse);

        // If the UPDATE FROM join is an aggregate that matches no rows, it
        //might still be trying to return one row, because that is what
        //aggregates do.  Don't record that empty row in the output table.
        sqlite3VdbeAddOp2(v,OP_IsNull,regResult,iBreak);

        sqlite3VdbeAddOp3(v,OP_MakeRecord,regResult + (i2 < 0),nResultCol - (i2 < 0),r1);
        if (i2 < 0) {
          sqlite3VdbeAddOp3(v,OP_Insert,iParm,r1,regResult);
        } else {
          sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,r1,regResult,i2);
        }
      }
      break;
    }

    // If we are creating a set for an "expr IN (SELECT ...)" construct,
    //then there should be a single item on the stack.  Write this
    //item into the set table with bogus data.
    case SRT_Set:
    {
      if (pSort) {
        // At first glance you would think we could optimize out the
        //ORDER BY in this case since the order of entries in the set
        //does not matter.  But there might be a LIMIT clause, in which
        //case the order does matter
        pushOntoSorter(pParse,pSort,p,regResult,regOrig,nResultCol,nPrefixReg);
        pDest->iSDParm2 = 0;  //Signal that any Bloom filter is unpopulated
      } else {
        r1 = sqlite3GetTempReg(pParse);
        //assert( sqlite3Strlen30(pDest->zAffSdst)==nResultCol );
        sqlite3VdbeAddOp4(v,OP_MakeRecord,regResult,nResultCol,r1,pDest->zAffSdst,nResultCol);
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,r1,regResult,nResultCol);
        if (pDest->iSDParm2) {
          //assert( sqlite3CursorBloomable(pParse,iParm,nResultCol) );
          sqlite3VdbeAddOp4Int(v,OP_FilterAdd,pDest->iSDParm2,0,regResult,nResultCol);
          sqlite3VdbeExplain(pParse,0,"CREATE BLOOM FILTER");
        }
        sqlite3ReleaseTempReg(pParse,r1);
      }
      break;
    }

    // If any row exist in the result set, record that fact and abort.
    case SRT_Exists:
    {
      sqlite3VdbeAddOp2(v,OP_Integer,1,iParm);
      // The LIMIT clause will terminate the loop for us
      break;
    }

    // If this is a scalar select that is part of an expression, then
    //store the results in the appropriate memory cell or array of
    //memory cells and break out of the scan loop.
    case SRT_Mem:
    {
      if (pSort) {
        //assert( nResultCol<=pDest->nSdst );
        pushOntoSorter(pParse,pSort,p,regResult,regOrig,nResultCol,nPrefixReg);
        pDest->iSDParm = regResult;
        //assert( nResultCol==pDest->nSdst );
        // The LIMIT clause will jump out of the loop for us
      } else if (regResult != iParm) {
        // This occurs in cases where the SELECT had both a DISTINCT and
        //an OFFSET clause.
        sqlite3VdbeAddOp3(v,OP_Copy,regResult,iParm,nResultCol - 1);
      }
      break;
    }
    // #ifndef SQLITE_OMIT_SUBQUERY

    case SRT_Coroutine:  //Send data to a co-routine
    case SRT_Output:
    {
      // Return the results
      if (pSort) {
        pushOntoSorter(pParse,pSort,p,regResult,regOrig,nResultCol,nPrefixReg);
      } else if (eDest == SRT_Coroutine) {
        sqlite3VdbeAddOp1(v,OP_Yield,pDest->iSDParm);
      } else {
        sqlite3VdbeAddOp2(v,OP_ResultRow,regResult,nResultCol);
      }
      break;
    }

    // Write the results into a priority queue that is order according to
    //pDest->pOrderBy (in pSO).  pDest->iSDParm (in iParm) is the cursor for an
    //index with pSO->nExpr+2 columns.  Build a key using pSO for the first
    //pSO->nExpr columns, then make sure all keys are unique by adding a
    //final OP_Sequence column.  The last column is the record as a blob.
    case SRT_DistQueue:
    case SRT_Queue:
    {
      I64 nKey;
      I64 r3;
      I64 addrTest = 0;
      CExprList *pSO;
      pSO = pDest->pOrderBy;
      //assert( pSO );
      nKey = pSO->nExpr;
      r1 = sqlite3GetTempReg(pParse);
      r2 = sqlite3GetTempRange(pParse,nKey + 2);
      r3 = r2 + nKey + 1;
      if (eDest == SRT_DistQueue) {
        // If the destination is DistQueue, then cursor (iParm+1) is open
        //on a second ephemeral index that holds all values every previously
        //added to the queue.
        addrTest = sqlite3VdbeAddOp4Int(v,OP_Found,iParm + 1,0,regResult,nResultCol);
      }
      sqlite3VdbeAddOp3(v,OP_MakeRecord,regResult,nResultCol,r3);
      if (eDest == SRT_DistQueue) {
        sqlite3VdbeAddOp2(v,OP_IdxInsert,iParm + 1,r3);
        sqlite3VdbeChangeP5(v,OPFLAG_USESEEKRESULT);
      }
      for (i = 0; i < nKey; i++) {
        sqlite3VdbeAddOp2(v,OP_SCopy,regResult + pSO->a[i].u.x.iOrderByCol - 1,r2 + i);
      }
      sqlite3VdbeAddOp2(v,OP_Sequence,iParm,r2 + nKey);
      sqlite3VdbeAddOp3(v,OP_MakeRecord,r2,nKey + 2,r1);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,r1,r2,nKey + 2);
      if (addrTest) {
        sqlite3VdbeJumpHere(v,addrTest);
      }
      sqlite3ReleaseTempReg(pParse,r1);
      sqlite3ReleaseTempRange(pParse,r2,nKey + 2);
      break;
    }
    // SQLITE_OMIT_CTE

    // Discard the results.  This is used for SELECT statements inside
    //the body of a TRIGGER.  The purpose of such selects is to call
    //user-defined functions that have side effects.  We do not care
    //about the actual results of the select.
    default:
    {
      //assert( eDest==SRT_Discard );
      break;
    }
  }

  // Jump to the end of the loop if the LIMIT is reached.  Except, if
  //there is a sorter, in which case the sorter has already limited
  //the output for us.
  if (pSort == 0 && p->iLimit) {
    sqlite3VdbeAddOp2(v,OP_DecrJumpZero,p->iLimit,iBreak);
  }
}

//Allocate a KeyInfo object sufficient for an index of N key columns and
//X extra columns.
CKeyInfo *sqlite3KeyInfoAlloc(Csqlite3 *db, I32 N, I32 X)
{
  I64 nExtra = SqI32((N + X)*(sizeof(U8 *) + 1));
  CKeyInfo *p;
  //assert( X>=0 );
  if (N + X > 65535) {
    return sqlite3OomFault(db)(CKeyInfo *);
  }
  p = sqlite3DbMallocRawNN(db,offset(CKeyInfo.aColl) + 0*sizeof(U8 *) + nExtra);
  if (p) {
    p->aSortFlags = (&p->aColl[N + X])(U8 *);
    p->nKeyField = N & 0xFFFF;
    p->nAllField = (N + X) & 0xFFFF;
    p->enc = db->enc;
    p->db = db;
    p->nRef = 1;
    MemSet(p->aColl,0,nExtra);
  } else {
    return sqlite3OomFault(db)(CKeyInfo *);
  }
  return p;
}

//Deallocate a KeyInfo object
U0 sqlite3KeyInfoUnref(CKeyInfo *p)
{
  if (p) {
    //assert( p->db!=0 );
    //assert( p->nRef>0 );
    p->nRef--;
    if (p->nRef == 0) {
      sqlite3DbNNFreeNN(p->db,p);
    }
  }
}

//Make a new pointer to a KeyInfo object
CKeyInfo *sqlite3KeyInfoRef(CKeyInfo *p)
{
  if (p) {
    //assert( p->nRef>0 );
    p->nRef++;
  }
  return p;
}

//Given an expression list, generate a KeyInfo structure that records
//the collating sequence for each expression in that expression list.
//If the ExprList is an ORDER BY or GROUP BY clause then the resulting
//KeyInfo structure is appropriate for initializing a virtual index to
//implement that clause.  If the ExprList is the result set of a SELECT
//then the KeyInfo structure is appropriate for initializing a virtual
//index to implement a DISTINCT test.
//Space to hold the KeyInfo structure is obtained from malloc.  The calling
//function is responsible for seeing that this structure is eventually
//freed.
CKeyInfo *sqlite3KeyInfoFromExprList(CParse *pParse, CExprList *pList, I32 iStart, I32 nExtra)
{
  I64 nExpr;
  CKeyInfo *pInfo;
  CExprList_item *pItem;
  Csqlite3 *db = pParse->db;
  I64 i;

  nExpr = pList->nExpr;
  pInfo = sqlite3KeyInfoAlloc(db,nExpr - iStart,nExtra + 1);
  if (pInfo) {
    //assert( sqlite3KeyInfoIsWriteable(pInfo) );
    for (i = iStart,pItem = pList->a + iStart; i < nExpr; i++,pItem++) {
      pInfo->aColl[i - iStart] = sqlite3ExprNNCollSeq(pParse,pItem->pExpr);
      pInfo->aSortFlags[i - iStart] = pItem->fg.sortFlags;
    }
  }
  return pInfo;
}

//Name of the connection operator, used for error messages.
U8 *sqlite3SelectOpName(I32 id)
{
  U8 *z;
  switch (id) {
    case SQTK_ALL:
    z = "UNION ALL";
    break;
    case SQTK_INTERSECT:
    z = "INTERSECT";
    break;
    case SQTK_EXCEPT:
    z = "EXCEPT";
    break;
    default:
    z = "UNION";
    break;
  }
  return z;
}

//Unless an "EXPLAIN QUERY PLAN" command is being processed, this function
//is a no-op. Otherwise, it adds a single row of output to the EQP result,
//where the caption is of the form:
//  "USE TEMP B-TREE FOR xxx"
//where xxx is one of "DISTINCT", "ORDER BY" or "GROUP BY". Exactly which
//is determined by the zUsage argument.
U0 explainTempTable(CParse *pParse, U8 *zUsage)
{
  sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR %s",zUsage);
}

//If the inner loop was generated using a non-null pOrderBy argument,
//then the results were placed in a sorter.  After the loop is terminated
//we need to run the sorter and output the results.  The following
//routine generates the code needed to do that.
U0 generateSortTail(CParse *pParse, CSelect *p, CSortCtx *pSort, I32 nColumn, CSelectDest *pDest)
{
  U8 *sq_t1;
  CVdbe *v = pParse->pVdbe;  //The prepared statement
  I64 addrBreak = pSort->labelDone;  //Jump here to exit loop
  I64 addrContinue = sqlite3VdbeMakeLabel(pParse);  //Jump here for next cycle
  I64 addr;  //Top of output loop. Jump for Next.
  I64 addrOnce = 0;
  I64 iTab;
  CExprList *pOrderBy = pSort->pOrderBy;
  I64 eDest = pDest->eDest;
  I64 iParm = pDest->iSDParm;
  I64 regRow;
  I64 regRowid;
  I64 iCol;
  I64 nKey;  //Number of key columns in sorter record
  I64 iSortTab;  //Sorter cursor to read from
  I64 i;
  I64 bSeq;  //True if sorter record includes seq. no.

  I64 nRefCol = 0;  //Total PK columns of deferred tables
  CExprList_item *aOutEx = p->pEList->a;

  nKey = pOrderBy->nExpr - pSort->nOBSat;
  if (pSort->nOBSat == 0 || nKey == 1) {
    if (pSort->nOBSat) {
      sq_t1 = "LAST TERM OF ";
    } else {
      sq_t1 = "";
    }
    sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR %sORDER BY",sq_t1);
  } else {
    sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR LAST %d TERMS OF ORDER BY",nKey);
  }

  //assert( addrBreak<0 );
  if (pSort->labelBkOut) {
    sqlite3VdbeAddOp2(v,OP_Gosub,pSort->regReturn,pSort->labelBkOut);
    sqlite3VdbeGoto(v,addrBreak);
    sqlite3VdbeResolveLabel(v,pSort->labelBkOut);
  }

  iTab = pSort->iECursor;
  if (eDest == SRT_Output || eDest == SRT_Coroutine || eDest == SRT_Mem) {
    if (eDest == SRT_Mem && p->iOffset) {
      sqlite3VdbeAddOp2(v,OP_Null,0,pDest->iSdst);
    }
    regRowid = 0;
    regRow = pDest->iSdst;
  } else {
    regRowid = sqlite3GetTempReg(pParse);
    if (eDest == SRT_EphemTab || eDest == SRT_Table) {
      regRow = sqlite3GetTempReg(pParse);
      nColumn = 0;
    } else {
      regRow = sqlite3GetTempRange(pParse,nColumn);
    }
  }
  if (pSort->sortFlags & SORTFLAG_UseSorter) {
    I64 regSortOut = SqI32(++pParse->nMem);
    iSortTab = pParse->nTab++;
    if (pSort->labelBkOut) {
      addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
    }
    sqlite3VdbeAddOp3(v,OP_OpenPseudo,iSortTab,regSortOut,nKey + 1 + nColumn + nRefCol);
    if (addrOnce) {
      sqlite3VdbeJumpHere(v,addrOnce);
    }
    addr = 1 + sqlite3VdbeAddOp2(v,OP_SorterSort,iTab,addrBreak);
    //assert( p->iLimit==0 && p->iOffset==0 );
    sqlite3VdbeAddOp3(v,OP_SorterData,iTab,regSortOut,iSortTab);
    bSeq = 0;
  } else {
    addr = 1 + sqlite3VdbeAddOp2(v,OP_Sort,iTab,addrBreak);
    codeOffset(v,p->iOffset,addrContinue);
    iSortTab = iTab;
    bSeq = 1;
    if (p->iOffset > 0) {
      sqlite3VdbeAddOp2(v,OP_AddImm,p->iLimit,-1);
    }
  }
  for (i = 0,iCol = nKey + bSeq - 1; i < nColumn; i++) {
    if (aOutEx[i].u.x.iOrderByCol == 0) {
      iCol++;
    }
  }

  for (i = nColumn - 1; i >= 0; i--) {
    {
      I64 iRead;
      if (aOutEx[i].u.x.iOrderByCol) {
        iRead = aOutEx[i].u.x.iOrderByCol - 1;
      } else {
        iRead = iCol--;
      }
      sqlite3VdbeAddOp3(v,OP_Column,iSortTab,iRead,regRow + i);
    }
  }
  switch (eDest) {
    case SRT_Table:
    case SRT_EphemTab:
    {
      sqlite3VdbeAddOp3(v,OP_Column,iSortTab,nKey + bSeq,regRow);
      sqlite3VdbeAddOp2(v,OP_NewRowid,iParm,regRowid);
      sqlite3VdbeAddOp3(v,OP_Insert,iParm,regRow,regRowid);
      sqlite3VdbeChangeP5(v,OPFLAG_APPEND);
      break;
    }
    case SRT_Set:
    {
      //assert( nColumn==sqlite3Strlen30(pDest->zAffSdst) );
      sqlite3VdbeAddOp4(v,OP_MakeRecord,regRow,nColumn,regRowid,pDest->zAffSdst,nColumn);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,regRowid,regRow,nColumn);
      break;
    }
    case SRT_Mem:
    {
      // The LIMIT clause will terminate the loop for us
      break;
    }
    case SRT_Upfrom:
    {
      I64 i2 = pDest->iSDParm2;
      I64 r1 = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp3(v,OP_MakeRecord,regRow + (i2 < 0),nColumn - (i2 < 0),r1);
      if (i2 < 0) {
        sqlite3VdbeAddOp3(v,OP_Insert,iParm,r1,regRow);
      } else {
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,r1,regRow,i2);
      }
      break;
    }
    default:
    {
      //assert( eDest==SRT_Output || eDest==SRT_Coroutine );
      if (eDest == SRT_Output) {
        sqlite3VdbeAddOp2(v,OP_ResultRow,pDest->iSdst,nColumn);
      } else {
        sqlite3VdbeAddOp1(v,OP_Yield,pDest->iSDParm);
      }
      break;
    }
  }
  if (regRowid) {
    if (eDest == SRT_Set) {
      sqlite3ReleaseTempRange(pParse,regRow,nColumn);
    } else {
      sqlite3ReleaseTempReg(pParse,regRow);
    }
    sqlite3ReleaseTempReg(pParse,regRowid);
  }
  // The bottom of the loop
  sqlite3VdbeResolveLabel(v,addrContinue);
  if (pSort->sortFlags & SORTFLAG_UseSorter) {
    sqlite3VdbeAddOp2(v,OP_SorterNext,iTab,addr);
  } else {
    sqlite3VdbeAddOp2(v,OP_Next,iTab,addr);
  }
  if (pSort->regReturn) {
    sqlite3VdbeAddOp1(v,OP_Return,pSort->regReturn);
  }
  sqlite3VdbeResolveLabel(v,addrBreak);
}

U8 *columnTypeImpl(CNameContext *pNC, CExpr *pExpr)
{
  U8 *zType = 0;
  I64 j;

  //assert( pExpr!=0 );
  //assert( pNC->pSrcList!=0 );
  switch (pExpr->op) {
    case SQTK_COLUMN:
    {
      // The expression is a column. Locate the table the column is being
      //extracted from in NameContext.pSrcList. This table may be real
      //database table or a subquery.
      CTable *pTab = 0;  //Table structure column is extracted from
      CSelect *pS = 0;  //Select the column is extracted from
      I64 iCol = pExpr->iColumn;  //Index of column in pTab
      while (pNC && !pTab) {
        CSrcList *pTabList = pNC->pSrcList;
        for (j = 0; j < pTabList->nSrc && pTabList->a[j].iCursor != pExpr->iTable; j++) {
        }
        if (j < pTabList->nSrc) {
          pTab = pTabList->a[j].pSTab;
          if (pTabList->a[j].fg.isSubquery) {
            pS = pTabList->a[j].u4.pSubq->pSelect;
          } else {
            pS = 0;
          }
        } else {
          pNC = pNC->pNext;
        }
      }

      if (pTab == 0) {
        // At one time, code such as "SELECT new.x" within a trigger would
        //cause this condition to run.  Since then, we have restructured how
        //trigger code is generated and so this condition is no longer
        //possible. However, it can still be true for statements like
        //the following:

        //  CREATE TABLE t1(col INTEGER);
        //  SELECT (SELECT t1.col) FROM FROM t1;

        //when columnType() is called on the expression "t1.col" in the
        //sub-select. In this case, set the column type to NULL, even
        //though it should really be "INTEGER".

        //This is not a problem, as the column type of "t1.col" is never
        //used. When columnType() is called on the expression
        //"(SELECT t1.col)", the correct type is returned (see the TK_SELECT
        //branch below.
        break;
      }

      //assert( pTab && ExprUseYTab(pExpr) && pExpr->y.pTab==pTab );
      if (pS) {
        // The "table" is actually a sub-select or a view in the FROM clause
        //of the SELECT statement. Return the declaration type and origin
        //data for the result-set column of the sub-select.
        if (iCol < pS->pEList->nExpr && (!ViewCanHaveRowid || iCol >= 0)) {
          // If iCol is less than zero, then the expression requests the
          //rowid of the sub-select or view. This expression is legal (see
          //test case misc2.2.2) - it always evaluates to NULL.
          CNameContext sNC;
          CExpr *p = pS->pEList->a[iCol].pExpr;
          sNC.pSrcList = pS->pSrc;
          sNC.pNext = pNC;
          sNC.pParse = pNC->pParse;
          zType = columnTypeImpl(&sNC,p);
        }
        // A real table or a CTE table
        //assert( !pS );
        //assert( iCol==XN_ROWID || (iCol>=0 && iCol<pTab->nCol) );
      } else if (iCol < 0) {
        zType = "INTEGER";
      } else {
        zType = sqlite3ColumnType(&pTab->aCol[iCol],0);
      }
      break;
    }
    case SQTK_SELECT:
    {
      // The expression is a sub-select. Return the declaration type and
      //origin info for the single column in the result set of the SELECT
      //statement.
      //assert( ExprUseXSelect(pExpr) );
      pS = pExpr->x.pSelect;
      p = pS->pEList->a[0].pExpr;
      sNC.pSrcList = pS->pSrc;
      sNC.pNext = pNC;
      sNC.pParse = pNC->pParse;
      zType = columnTypeImpl(&sNC,p);
      break;
    }
  }

  return zType;
}

//Generate code that will tell the VDBE the declaration types of columns
//in the result set.
U0 generateColumnTypes(CParse *pParse, CSrcList *pTabList, CExprList *pEList)
{
  CVdbe *v = pParse->pVdbe;
  I64 i;
  CNameContext sNC;
  sNC.pSrcList = pTabList;
  sNC.pParse = pParse;
  sNC.pNext = 0;
  for (i = 0; i < pEList->nExpr; i++) {
    CExpr *p = pEList->a[i].pExpr;
    U8 *zType;

    zType = columnTypeImpl(&sNC,p);
    sqlite3VdbeSetColName(v,i,COLNAME_DECLTYPE,zType,SQLITE_TRANSIENT);
  }

  // !defined(SQLITE_OMIT_DECLTYPE)
}

//Compute the column names for a SELECT statement.
//The only guarantee that SQLite makes about column names is that if the
//column has an AS clause assigning it a name, that will be the name used.
//That is the only documented guarantee.  However, countless applications
//developed over the years have made baseless assumptions about column names
//and will break if those assumptions changes.  Hence, use extreme caution
//when modifying this routine to avoid breaking legacy.
//See Also: sqlite3ColumnsFromExprList()
//The PRAGMA short_column_names and PRAGMA full_column_names settings are
//deprecated.  The default setting is short=ON, full=OFF.  99.9% of all
//applications should operate this way.  Nevertheless, we need to support the
//other modes for legacy:
//   short=OFF, full=OFF:      Column name is the text of the expression has it
//                             originally appears in the SELECT statement.  In
//                             other words, the zSpan of the result expression.
//   short=ON, full=OFF:       (This is the default setting).  If the result
//                             refers directly to a table column, then the
//                             result column name is just the table column
//                             name: COLUMN.  Otherwise use zSpan.
//   full=ON, short=ANY:       If the result refers directly to a table column,
//                             then the result column name with the table name
//                             prefix, ex: TABLE.COLUMN.  Otherwise use zSpan.
U0 sqlite3GenerateColumnNames(CParse *pParse, CSelect *pSelect)
{
  I64 sq_t1;
  CVdbe *v = pParse->pVdbe;
  I64 i;
  CTable *pTab;
  CSrcList *pTabList;
  CExprList *pEList;
  Csqlite3 *db = pParse->db;
  I64 fullName;  //TABLE.COLUMN if no AS clause and is a direct table ref
  I64 srcName;  //COLUMN or TABLE.COLUMN if no AS clause and is direct

  if (pParse->colNamesSet) {
    return;
  }
  // Column names are determined by the left-most term of a compound select
  while (pSelect->pPrior) {
    pSelect = pSelect->pPrior;
  }
  pTabList = pSelect->pSrc;
  pEList = pSelect->pEList;
  //assert( v!=0 );
  //assert( pTabList!=0 );
  pParse->colNamesSet = 1;
  fullName = (db->flags & SQLITE_FullColNames) != 0;
  if ((db->flags & SQLITE_ShortColNames) != 0 || fullName) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  srcName = sq_t1;
  sqlite3VdbeSetNumCols(v,pEList->nExpr);
  for (i = 0; i < pEList->nExpr; i++) {
    CExpr *p = pEList->a[i].pExpr;

    //assert( p!=0 );
    //assert( p->op!=TK_AGG_COLUMN );  //Agg processing has not run yet
    //assert( p->op!=TK_COLUMN
    //        || (ExprUseYTab(p) && p->y.pTab!=0) );  //Covering idx not yet coded
    if (pEList->a[i].zEName && pEList->a[i].fg.eEName == ENAME_NAME) {
      // An AS clause always takes first priority
      U8 *zName = pEList->a[i].zEName;
      sqlite3VdbeSetColName(v,i,COLNAME_NAME,zName,SQLITE_TRANSIENT);
    } else if (srcName && p->op == SQTK_COLUMN) {
      U8 *zCol;
      I64 iCol = p->iColumn;
      pTab = p->y.pTab;
      //assert( pTab!=0 );
      if (iCol < 0) {
        iCol = pTab->iPKey;
      }
      //assert( iCol==-1 || (iCol>=0 && iCol<pTab->nCol) );
      if (iCol < 0) {
        zCol = "rowid";
      } else {
        zCol = pTab->aCol[iCol].zCnName;
      }
      if (fullName) {
        zName = 0;
        zName = sqlite3MPrintf(db,"%s.%s",pTab->zName,zCol);
        sqlite3VdbeSetColName(v,i,COLNAME_NAME,zName,&sqlite3RowSetClear);
      } else {
        sqlite3VdbeSetColName(v,i,COLNAME_NAME,zCol,SQLITE_TRANSIENT);
      }
    } else {
      U8 *z = pEList->a[i].zEName;
      if (z == 0) {
        z = sqlite3MPrintf(db,"column%d",i + 1);
      } else {
        z = sqlite3DbStrDup(db,z);
      }
      sqlite3VdbeSetColName(v,i,COLNAME_NAME,z,&sqlite3RowSetClear);
    }
  }
  generateColumnTypes(pParse,pTabList,pEList);
}

//Given an expression list (which is really the list of expressions
//that form the result set of a SELECT statement) compute appropriate
//column names for a table that would hold the expression list.
//All column names will be unique.
//Only the column names are computed.  Column.zType, Column.zColl,
//and other fields of Column are zeroed.
//Return SQLITE_OK on success.  If a memory allocation error occurs,
//store NULL in *paCol and 0 in *pnCol and return SQLITE_NOMEM.
//The only guarantee that SQLite makes about column names is that if the
//column has an AS clause assigning it a name, that will be the name used.
//That is the only documented guarantee.  However, countless applications
//developed over the years have made baseless assumptions about column names
//and will break if those assumptions changes.  Hence, use extreme caution
//when modifying this routine to avoid breaking legacy.
//See Also: sqlite3GenerateColumnNames()
I32 sqlite3ColumnsFromExprList(CParse *pParse, CExprList *pEList, I16 *pnCol, CColumn **paCol)
{
  Csqlite3 *db = pParse->db;  //Database connection
  I64 i;
  I64 j;  //Loop counters
  U32 cnt;  //Index added to make the name unique
  CColumn *aCol;
  CColumn *pCol;  //For looping over result columns
  I64 nCol;  //Number of columns in the result set
  U8 *zName;  //Column name
  I64 nName;  //Size of name in zName[]
  CSqHash ht;  //Hash table of column names
  CTable *pTab;

  sqlite3HashInit(&ht);
  if (pEList) {
    nCol = pEList->nExpr;
    aCol = sqlite3DbMallocZero(db,sizeof(CColumn)*nCol);
    if (nCol > 32767) {
      nCol = 32767;
    }
  } else {
    nCol = 0;
    aCol = 0;
  }
  //assert( nCol==(i16)nCol );
  *pnCol = nCol;
  *paCol = aCol;

  for (i = 0,pCol = aCol; i < nCol && !pParse->nErr; i++,pCol++) {
    CExprList_item *pX = &pEList->a[i];
    CExprList_item *pCollide;
    // Get an appropriate name for the column
    if ((zName = pX->zEName) != 0 && pX->fg.eEName == ENAME_NAME) {
      // If the column contains an "AS <name>" phrase, use <name> as the name
    } else {
      CExpr *pColExpr = sqlite3ExprSkipCollateAndLikely(pX->pExpr);
      while (pColExpr != 0 && pColExpr->op == SQTK_DOT) {
        pColExpr = pColExpr->pRight;
        //assert( pColExpr!=0 );
      }
      if (pColExpr->op == SQTK_COLUMN && (pColExpr->flags & (0x1000000 | 0x2000000)) == 0 &&
          pColExpr->y.pTab != 0) {
        // For columns use the column name name
        I64 iCol = pColExpr->iColumn;
        pTab = pColExpr->y.pTab;
        if (iCol < 0) {
          iCol = pTab->iPKey;
        }
        if (iCol >= 0) {
          zName = pTab->aCol[iCol].zCnName;
        } else {
          zName = "rowid";
        }
      } else if (pColExpr->op == SQTK_ID) {
        //assert( !ExprHasProperty(pColExpr, EP_IntValue) );
        zName = pColExpr->u.zToken;
      } else {
        // Use the original text of the column expression as its name
        //assert( zName==pX->zEName );  //pointer comparison intended
      }
    }
    if (zName && !sqlite3IsTrueOrFalse(zName)) {
      zName = sqlite3DbStrDup(db,zName);
    } else {
      zName = sqlite3MPrintf(db,"column%d",i + 1);
    }

    // Make sure the column name is unique.  If the name is not unique,
    //append an integer to the name so that it becomes unique.
    cnt = 0;
    while (zName && (pCollide = sqlite3HashFind(&ht,zName)) != 0) {
      if (pCollide->fg.bUsingTerm) {
        pCol->colFlags |= COLFLAG_NOEXPAND;
      }
      nName = sqlite3Strlen30(zName);
      if (nName > 0) {
        for (j = nName - 1; j > 0 && (sqlite3CtypeMap[zName[j]] & 4); j--) {
        }
        if (zName[j] == ':') {
          nName = j;
        }
      }
      zName = sqlite3MPrintf(db,"%.*z:%u",nName,zName,++cnt & 0xFFFFFFFF);
      sqlite3ProgressCheck(pParse);
      if (cnt > 3) {
        sqlite3_randomness(4,&cnt);
      }
    }
    pCol->zCnName = zName;
    pCol->hName = sqlite3StrIHash(zName);
    if (pX->fg.bNoExpand) {
      pCol->colFlags |= COLFLAG_NOEXPAND;
    }
    if (zName && sqlite3HashInsert(&ht,zName,pX) == pX) {
      sqlite3OomFault(db);
    }
  }
  sqlite3HashClear(&ht);
  if (pParse->nErr) {
    for (j = 0; j < i; j++) {
      sqlite3DbFree(db,aCol[j].zCnName);
    }
    sqlite3DbFree(db,aCol);
    *paCol = 0;
    *pnCol = 0;
    return pParse->rc;
  }
  return SQLITE_OK;
}

//pTab is a transient Table object that represents a subquery of some
//kind (maybe a parenthesized subquery in the FROM clause of a larger
//query, or a VIEW, or a CTE).  This routine computes type information
//for that Table object based on the Select object that implements the
//subquery.  For the purposes of this routine, "type information" means:
//   *   The datatype name, as it might appear in a CREATE TABLE statement
//   *   Which collating sequence to use for the column
//   *   The affinity of the column
U0 sqlite3SubqueryColumnTypes(CParse *pParse, CTable *pTab, CSelect *pSelect, U8 aff)
{
  Csqlite3 *db = pParse->db;
  CColumn *pCol;
  CCollSeq *pColl;
  I64 i;
  I64 j;
  CExpr *p;
  CExprList_item *a;
  CNameContext sNC;

  //assert( pSelect!=0 );
  //assert( (pSelect->selFlags & SF_Resolved)!=0 );
  //assert( pTab->nCol==pSelect->pEList->nExpr || pParse->nErr>0 );
  //assert( aff==SQLITE_AFF_NONE || aff==SQLITE_AFF_BLOB );
  if (db->mallocFailed || IN_RENAME_OBJECT) {
    return;
  }
  while (pSelect->pPrior) {
    pSelect = pSelect->pPrior;
  }
  a = pSelect->pEList->a;
  MemSet(&sNC,0,sizeof(CNameContext));
  sNC.pSrcList = pSelect->pSrc;
  for (i = 0,pCol = pTab->aCol; i < pTab->nCol; i++,pCol++) {
    U8 *zType;
    I64 n;
    I64 m = 0;
    CSelect *pS2 = pSelect;
    pTab->tabFlags |= pCol->colFlags & COLFLAG_NOINSERT;
    p = a[i].pExpr;
    // pCol->szEst = ... // Column size est for SELECT tables never used
    pCol->affinity = sqlite3ExprAffinity(p);
    while (pCol->affinity <= SQLITE_AFF_NONE && pS2->pNext != 0) {
      m |= sqlite3ExprDataType(pS2->pEList->a[i].pExpr);
      pS2 = pS2->pNext;
      pCol->affinity = sqlite3ExprAffinity(pS2->pEList->a[i].pExpr);
    }
    if (pCol->affinity <= SQLITE_AFF_NONE) {
      pCol->affinity = aff;
    }
    if (pCol->affinity >= SQLITE_AFF_TEXT && (pS2->pNext || pS2 != pSelect)) {
      for (pS2 = pS2->pNext; pS2; pS2 = pS2->pNext) {
        m |= sqlite3ExprDataType(pS2->pEList->a[i].pExpr);
      }
      if (pCol->affinity == SQLITE_AFF_TEXT && (m & 0x01) != 0) {
        pCol->affinity = SQLITE_AFF_BLOB;
      } else if (pCol->affinity >= SQLITE_AFF_NUMERIC && (m & 0x02) != 0) {
        pCol->affinity = SQLITE_AFF_BLOB;
      }
      if (pCol->affinity >= SQLITE_AFF_NUMERIC && p->op == SQTK_CAST) {
        pCol->affinity = SQLITE_AFF_FLEXNUM;
      }
    }
    if (pCol->affinity == SQLITE_AFF_TEXT) {
      // Remember if the column might hold a number despite TEXT affinity,
      //as the USING column of a FULL JOIN can.
      for (pS2 = pSelect; pS2; pS2 = pS2->pNext) {
        if (sqlite3ExprTextMayBeNumeric(pS2->pEList->a[i].pExpr)) {
          pCol->colFlags |= COLFLAG_NOTTEXT;
          break;
        }
      }
    }
    zType = columnTypeImpl(&sNC,p);
    if (zType == 0 || pCol->affinity != sqlite3AffinityType(zType,0)) {
      if (pCol->affinity == SQLITE_AFF_NUMERIC || pCol->affinity == SQLITE_AFF_FLEXNUM) {
        zType = "NUM";
      } else {
        zType = 0;
        for (j = 1; j < SQLITE_N_STDTYPE; j++) {
          if (sqlite3StdTypeAffinity[j] == pCol->affinity) {
            zType = sqlite3StdType[j];
            break;
          }
        }
      }
    }
    if (zType) {
      I64 k = SqStrLen(zType);
      n = SqStrLen(pCol->zCnName);
      pCol->zCnName = sqlite3DbReallocOrFree(db,pCol->zCnName,n + k + 2);
      pCol->colFlags &= ~(COLFLAG_HASTYPE | COLFLAG_HASCOLL);
      if (pCol->zCnName) {
        MemCpy(&pCol->zCnName[n + 1],zType,k + 1);
        pCol->colFlags |= COLFLAG_HASTYPE;
      }
    }
    pColl = sqlite3ExprCollSeq(pParse,p);
    if (pColl) {
      //assert( pTab->pIndex==0 );
      sqlite3ColumnSetColl(db,pCol,pColl->zName);
    }
  }
  pTab->szTabRow = 1;  //Any non-zero value works
}

//Check the current subquery nesting depth.  Return true and set an
//error if it has gone too deep.
I32 checkSubqueryNestingDepth(CParse *pParse)
{
  if (pParse->nNestSel >= pParse->db->aLimit[SQLITE_LIMIT_EXPR_DEPTH]) {
    sqlite3ErrorMsg(pParse,"VIEWs and/or subqueries nested too deep");
    return 1;
  }
  return 0;
}

//Given a SELECT statement, generate a Table structure that describes
//the result set of that SELECT.
CTable *sqlite3ResultSetOfSelect(CParse *pParse, CSelect *pSelect, U8 aff)
{
  CTable *pTab;
  Csqlite3 *db = pParse->db;
  U64 savedFlags;

  pParse->nNestSel++;
  if (checkSubqueryNestingDepth(pParse)) {
    return 0;
  }
  savedFlags = db->flags;
  db->flags &= 0xFFFFFFFFFFFFFFFB;
  db->flags |= SQLITE_ShortColNames;
  sqlite3SelectPrep(pParse,pSelect,0);
  db->flags = savedFlags;
  if (pParse->nErr) {
    return 0;
  }
  while (pSelect->pPrior) {
    pSelect = pSelect->pPrior;
  }
  pTab = sqlite3DbMallocZero(db,sizeof(CTable));
  if (pTab == 0) {
    return 0;
  }
  pTab->nTabRef = 1;
  pTab->zName = 0;
  pTab->nRowLogEst = 200;
  //assert( 200==sqlite3LogEst(1048576) );
  sqlite3ColumnsFromExprList(pParse,pSelect->pEList,&pTab->nCol,&pTab->aCol);
  sqlite3SubqueryColumnTypes(pParse,pTab,pSelect,aff);
  pTab->iPKey = -1;
  if (db->mallocFailed) {
    sqlite3DeleteTable(db,pTab);
    return 0;
  }
  pParse->nNestSel--;
  //assert( pParse->nNestSel>=0 );
  return pTab;
}

//Get a VDBE for the given parser context.  Create a new one if necessary.
//If an error occurs, return NULL and leave a message in pParse.
CVdbe *sqlite3GetVdbe(CParse *pParse)
{
  if (pParse->pVdbe) {
    return pParse->pVdbe;
  }
  if (pParse->pToplevel == 0) {
    pParse->okConstFactor = 1;
  }
  return sqlite3VdbeCreate(pParse);
}

//Compute the iLimit and iOffset fields of the SELECT based on the
//pLimit expressions.  pLimit->pLeft and pLimit->pRight hold the expressions
//that appear in the original SQL statement after the LIMIT and OFFSET
//keywords.  Or NULL if those keywords are omitted. iLimit and iOffset
//are the integer memory register numbers for counters used to compute
//the limit and offset.  If there is no limit and/or offset, then
//iLimit and iOffset are negative.
//This routine changes the values of iLimit and iOffset only if
//a limit or offset is defined by pLimit->pLeft and pLimit->pRight.  iLimit
//and iOffset should have been preset to appropriate default values (zero)
//prior to calling this routine.
//The iOffset register (if it exists) is initialized to the value
//of the OFFSET.  The iLimit register is initialized to LIMIT.  Register
//iOffset+1 is initialized to LIMIT+OFFSET.
//Only if pLimit->pLeft!=0 do the limit registers get
//redefined.  The UNION ALL operator uses this property to force
//the reuse of the same limit and offset registers across multiple
//SELECT statements.
U0 computeLimitRegisters(CParse *pParse, CSelect *p, I32 iBreak)
{
  CVdbe *v = 0;
  I64 iLimit = 0;
  I64 iOffset;
  I32 n;
  CExpr *pLimit = p->pLimit;

  if (p->iLimit) {
    return;
  }

  //"LIMIT -1" always shows all rows.  There is some
  //controversy about what the correct behavior should be.
  //The current implementation interprets "LIMIT 0" to mean
  //no rows.
  if (pLimit) {
    //assert( pLimit->op==TK_LIMIT );
    //assert( pLimit->pLeft!=0 );
    p->iLimit = iLimit = SqI32(++pParse->nMem);
    v = sqlite3GetVdbe(pParse);
    //assert( v!=0 );
    if (sqlite3ExprIsInteger(pLimit->pLeft,&n,pParse,0)) {
      sqlite3VdbeAddOp2(v,OP_Integer,n,iLimit);
      if (n == 0) {
        sqlite3VdbeGoto(v,iBreak);
      } else if (n >= 0 && p->nSelectRow > sqlite3LogEst(n)) {
        p->nSelectRow = sqlite3LogEst(n);
        p->selFlags |= SF_FixedLimit;
      }
    } else {
      sqlite3ExprCode(pParse,pLimit->pLeft,iLimit);
      sqlite3VdbeAddOp1(v,OP_MustBeInt,iLimit);
      sqlite3MayAbort(pParse);
      sqlite3VdbeAddOp2(v,OP_IfNot,iLimit,iBreak);
    }
    if (pLimit->pRight) {
      p->iOffset = iOffset = SqI32(++pParse->nMem);
      pParse->nMem++;  //Allocate an extra register for limit+offset
      sqlite3ExprCode(pParse,pLimit->pRight,iOffset);
      sqlite3VdbeAddOp1(v,OP_MustBeInt,iOffset);
      sqlite3MayAbort(pParse);
      sqlite3VdbeAddOp3(v,OP_OffsetLimit,iLimit,iOffset + 1,iOffset);
    }
  }
}

//Return the appropriate collating sequence for the iCol-th column of
//the result set for the compound-select statement "p".  Return NULL if
//the column has no default collating sequence.
//The collating sequence for the compound select is taken from the
//left-most term of the select that has a collating sequence.
CCollSeq *multiSelectCollSeq(CParse *pParse, CSelect *p, I32 iCol)
{
  CCollSeq *pRet;
  if (p->pPrior) {
    pRet = multiSelectCollSeq(pParse,p->pPrior,iCol);
  } else {
    pRet = 0;
  }
  //assert( iCol>=0 );
  // iCol must be less than p->pEList->nExpr. Otherwise an error would
  //have been thrown during name resolution and we would not have gotten
  //this far. If p is really a multi-row VALUES statement, it is guaranteed
  //not to have any collation sequences. So leave pRet set to 0 in this case
  if (pRet == 0 && iCol < p->pEList->nExpr && ((p->selFlags & SF_Values) == 0 ||
      p->pSrc->nSrc == 0)) {
    // multi-row VALUES
    pRet = sqlite3ExprCollSeq(pParse,p->pEList->a[iCol].pExpr);
  }

  return pRet;
}

//This routine is called by the name resolver for a SELECT statement
//created by convertCompoundSelectToSubquery() - one with the SF_Converted
//flag set. pSub is the compound sub-query and pOrderBy the ORDER BY clause
//of the outer query, which has already been resolved against pSub. This
//function adds TK_COLLATE wrappers around any ORDER BY terms that require
//them.
U0 sqlite3ConvertedOrderByColl(CParse *pParse, CSelect *pSub, CExprList *pOrderBy)
{
  if (IN_RENAME_OBJECT == 0) {
    I64 i;
    for (i = 0; i < pOrderBy->nExpr; i++) {
      CExprList_item *p = &pOrderBy->a[i];
      I64 iCol = p->u.x.iOrderByCol - 1;
      CCollSeq *pColl;
      //assert( iCol>=0 && iCol<pSub->pEList->nExpr );
      if ((p->pExpr->flags & 512) != 0) {
        continue;
      }
      pColl = multiSelectCollSeq(pParse,pSub,iCol);
      if (pColl) {
        p->pExpr = sqlite3ExprAddCollateString(pParse,p->pExpr,pColl->zName);
      }
    }
  }
}

//The select statement passed as the second parameter is a compound SELECT
//with an ORDER BY clause. This function allocates and returns a KeyInfo
//structure suitable for implementing the ORDER BY.
//Space to hold the KeyInfo structure is obtained from malloc. The calling
//function is responsible for ensuring that this structure is eventually
//freed.
CKeyInfo *multiSelectByMergeKeyInfo(CParse *pParse, CSelect *p, I32 nExtra)
{
  I64 sq_t1;
  CExprList *pOrderBy = p->pOrderBy;
  I64 nOrderBy;
  if (pOrderBy != 0) {
    sq_t1 = pOrderBy->nExpr;
  } else {
    sq_t1 = 0;
  }
  nOrderBy = sq_t1;
  Csqlite3 *db = pParse->db;
  CKeyInfo *pRet = sqlite3KeyInfoAlloc(db,nOrderBy + nExtra,1);
  if (pRet) {
    I64 i;
    for (i = 0; i < nOrderBy; i++) {
      CExprList_item *pItem = &pOrderBy->a[i];
      CExpr *pTerm = pItem->pExpr;
      CCollSeq *pColl;

      if (pTerm->flags & EP_Collate) {
        pColl = sqlite3ExprCollSeq(pParse,pTerm);
      } else {
        pColl = multiSelectCollSeq(pParse,p,pItem->u.x.iOrderByCol - 1);
        if (pColl == 0) {
          pColl = db->pDfltColl;
        }
        pOrderBy->a[i].pExpr = sqlite3ExprAddCollateString(pParse,pTerm,pColl->zName);
      }
      //assert( sqlite3KeyInfoIsWriteable(pRet) );
      pRet->aColl[i] = pColl;
      pRet->aSortFlags[i] = pOrderBy->a[i].fg.sortFlags;
    }
  }

  return pRet;
}

//This routine generates VDBE code to compute the content of a WITH RECURSIVE
//query of the form:
//  <recursive-table> AS (<setup-query> UNION [ALL] <recursive-query>)
//                        \___________/             \_______________/
//                          p->pPrior                      p
//There is exactly one reference to the recursive-table in the FROM clause
//of recursive-query, marked with the SrcList->a[].fg.isRecursive flag.
//The setup-query runs once to generate an initial set of rows that go
//into a Queue table.  Rows are extracted from the Queue table one by
//one.  Each row extracted from Queue is output to pDest.  Then the single
//extracted row (now in the iCurrent table) becomes the content of the
//recursive-table for a recursive-query run.  The output of the recursive-query
//is added back into the Queue table.  Then another row is extracted from Queue
//and the iteration continues until the Queue table is empty.
//If the compound query operator is UNION then no duplicate rows are ever
//inserted into the Queue table.  The iDistinct table keeps a copy of all rows
//that have ever been inserted into Queue and causes duplicates to be
//discarded.  If the operator is UNION ALL, then duplicates are allowed.
//If the query has an ORDER BY, then entries in the Queue table are kept in
//ORDER BY order and the first entry is extracted for each cycle.  Without
//an ORDER BY, the Queue table is just a FIFO.
//If a LIMIT clause is provided, then the iteration stops after LIMIT rows
//have been output to pDest.  A LIMIT of zero means to output no rows and a
//negative LIMIT means to output all rows.  If there is also an OFFSET clause
//with a positive value, then the first OFFSET outputs are discarded rather
//than being sent to pDest.  The LIMIT count does not begin until after OFFSET
//rows have been skipped.
U0 generateWithRecursiveQuery(CParse *pParse, CSelect *p, CSelectDest *pDest)
{
  CSrcList *pSrc = p->pSrc;  //The FROM clause of the recursive query
  I64 nCol = p->pEList->nExpr;  //Number of columns in the recursive table
  CVdbe *v = pParse->pVdbe;  //The prepared statement under construction
  CSelect *pSetup;  //The setup query
  CSelect *pFirstRec;  //Left-most recursive term
  I64 addrTop;  //Top of the loop
  I64 addrCont;
  I64 addrBreak;  //CONTINUE and BREAK addresses
  I64 iCurrent = 0;  //The Current table
  I64 regCurrent;  //Register holding Current table
  I64 iQueue;  //The Queue table
  I64 iDistinct = 0;  //To ensure unique results if UNION
  I64 eDest = SRT_Fifo;  //How to write to Queue
  CSelectDest destQueue;  //SelectDest targeting the Queue table
  I64 i;  //Loop counter
  I64 rc;  //Result code
  CExprList *pOrderBy;  //The ORDER BY clause
  CExpr *pLimit;  //Saved LIMIT and OFFSET
  I64 regLimit;
  I64 regOffset;  //Registers used by LIMIT and OFFSET

  if (p->pWin) {
    sqlite3ErrorMsg(pParse,"cannot use window functions in recursive queries");
    return;
  }

  // Obtain authorization to do a recursive query
  if (0) {
    return;
  }

  // Process the LIMIT and OFFSET clauses, if they exist
  addrBreak = sqlite3VdbeMakeLabel(pParse);
  p->nSelectRow = 320;  //4 billion rows
  computeLimitRegisters(pParse,p,addrBreak);
  pLimit = p->pLimit;
  regLimit = p->iLimit;
  regOffset = p->iOffset;
  p->pLimit = 0;
  p->iOffset = 0;
  p->iLimit = p->iOffset;
  pOrderBy = p->pOrderBy;

  // Locate the cursor number of the Current table
  for (i = 0; i < pSrc->nSrc; i++) {
    if (pSrc->a[i].fg.isRecursive) {
      iCurrent = pSrc->a[i].iCursor;
      break;
    }
  }

  // Allocate cursors numbers for Queue and Distinct.  The cursor number for
  //the Distinct table must be exactly one greater than Queue in order
  //for the SRT_DistFifo and SRT_DistQueue destinations to work.
  iQueue = pParse->nTab++;
  if (p->op == SQTK_UNION) {
    if (pOrderBy) {
      eDest = SRT_DistQueue;
    } else {
      eDest = SRT_DistFifo;
    }
    iDistinct = pParse->nTab++;
  } else if (pOrderBy) {
    eDest = SRT_Queue;
  } else {
    eDest = SRT_Fifo;
  }
  sqlite3SelectDestInit(&destQueue,eDest,iQueue);

  // Allocate cursors for Current, Queue, and Distinct.
  regCurrent = SqI32(++pParse->nMem);
  sqlite3VdbeAddOp3(v,OP_OpenPseudo,iCurrent,regCurrent,nCol);
  if (pOrderBy) {
    CKeyInfo *pKeyInfo = multiSelectByMergeKeyInfo(pParse,p,1);
    sqlite3VdbeAddOp4(v,OP_OpenEphemeral,iQueue,pOrderBy->nExpr + 2,0,pKeyInfo(U8 *),P4_KEYINFO);
    destQueue.pOrderBy = pOrderBy;
  } else {
    sqlite3VdbeAddOp2(v,OP_OpenEphemeral,iQueue,nCol);
  }
  if (iDistinct) {
    // Generate an ephemeral table used to enforce distinctness on the
    //output of the recursive part of the CTE.  //Collating sequence for the result set
    CCollSeq **apColl;  //For looping through pKeyInfo->aColl[]

    //assert( p->pNext==0 );
    //assert( p->pEList!=0 );
    nCol = p->pEList->nExpr;
    pKeyInfo = sqlite3KeyInfoAlloc(pParse->db,nCol,1);
    if (pKeyInfo) {
      for (i = 0,apColl = pKeyInfo->aColl; i < nCol; i++,apColl++) {
        *apColl = multiSelectCollSeq(pParse,p,i);
        if (0 == *apColl) {
          *apColl = pParse->db->pDfltColl;
        }
      }
      sqlite3VdbeAddOp4(v,OP_OpenEphemeral,iDistinct,nCol,0,pKeyInfo(U8 *),P4_KEYINFO);
    } else {
      //assert( pParse->nErr>0 );
    }
  }

  // Detach the ORDER BY clause from the compound SELECT
  p->pOrderBy = 0;

  // Figure out how many elements of the compound SELECT are part of the
  //recursive query.  Make sure no recursive elements use aggregate
  //functions.  Mark the recursive elements as UNION ALL even if they
  //are really UNION because the distinctness will be enforced by the
  //iDistinct table.  pFirstRec is left pointing to the left-most
  //recursive term of the CTE.
  for (pFirstRec = p; pFirstRec != 0; pFirstRec = pFirstRec->pPrior) {
    if (pFirstRec->selFlags & SF_Aggregate) {
      sqlite3ErrorMsg(pParse,"recursive aggregate queries not supported");
      goto end_of_recursive_query;
    }
    pFirstRec->op = SQTK_ALL;
    if ((pFirstRec->pPrior->selFlags & SF_Recursive) == 0) {
      break;
    }
  }

  // Store the results of the setup-query in Queue.
  pSetup = pFirstRec->pPrior;
  pSetup->pNext = 0;
  sqlite3VdbeExplain(pParse,1,"SETUP");
  rc = sqlite3Select(pParse,pSetup,&destQueue);
  pSetup->pNext = p;
  if (rc) {
    goto end_of_recursive_query;
  }

  // Find the next row in the Queue and output that row
  addrTop = sqlite3VdbeAddOp2(v,OP_Rewind,iQueue,addrBreak);

  // Transfer the next row in Queue over to Current
  sqlite3VdbeAddOp1(v,OP_Stale,iCurrent);  //To reset column cache
  if (pOrderBy) {
    sqlite3VdbeAddOp3(v,OP_Column,iQueue,pOrderBy->nExpr + 1,regCurrent);
  } else {
    sqlite3VdbeAddOp2(v,OP_RowData,iQueue,regCurrent);
  }
  sqlite3VdbeAddOp1(v,OP_Delete,iQueue);

  // Output the single row in Current
  addrCont = sqlite3VdbeMakeLabel(pParse);
  codeOffset(v,regOffset,addrCont);
  selectInnerLoop(pParse,p,iCurrent,0,0,pDest,addrCont,addrBreak);
  if (regLimit) {
    sqlite3VdbeAddOp2(v,OP_DecrJumpZero,regLimit,addrBreak);
  }
  sqlite3VdbeResolveLabel(v,addrCont);

  // Execute the recursive SELECT taking the single row in Current as
  //the value for the recursive-table. Store the results in the Queue.
  pFirstRec->pPrior = 0;
  sqlite3VdbeExplain(pParse,1,"RECURSIVE STEP");
  sqlite3Select(pParse,p,&destQueue);
  //assert( pFirstRec->pPrior==0 );
  pFirstRec->pPrior = pSetup;

  // Keep running the loop until the Queue is empty
  sqlite3VdbeGoto(v,addrTop);
  sqlite3VdbeResolveLabel(v,addrBreak);

end_of_recursive_query:
  sqlite3ExprListDelete(pParse->db,p->pOrderBy);
  p->pOrderBy = pOrderBy;
  p->pLimit = pLimit;
  return;
}

//Handle the special case of a compound-select that originates from a
//VALUES clause.  By handling this as a special case, we avoid deep
//recursion, and thus do not need to enforce the SQLITE_LIMIT_COMPOUND_SELECT
//on a VALUES clause.
//Because the Select object originates from a VALUES clause:
//  (1) There is no LIMIT or OFFSET or else there is a LIMIT of exactly 1
//  (2) All terms are UNION ALL
//  (3) There is no ORDER BY clause
//The "LIMIT of exactly 1" case of condition (1) comes about when a VALUES
//clause occurs within scalar expression (ex: "SELECT (VALUES(1),(2),(3))").
//The sqlite3CodeSubselect will have added the LIMIT 1 clause in tht case.
//Since the limit is exactly 1, we only need to evaluate the left-most VALUES.
I32 multiSelectValues(CParse *pParse, CSelect *p, CSelectDest *pDest)
{
  U8 *sq_t1;
  I64 nRow = 1;
  I64 rc = 0;
  I64 bShowAll = p->pLimit == 0;
  //assert( p->selFlags & SF_MultiValue );
  do {
    //assert( p->selFlags & SF_Values );
    //assert( p->op==TK_ALL || (p->op==TK_SELECT && p->pPrior==0) );
    //assert( p->pNext==0 || p->pEList->nExpr==p->pNext->pEList->nExpr );
    if (p->pWin) {
      return -1;
    }
    if (p->pPrior == 0) {
      break;
    }
    //assert( p->pPrior->pNext==p );
    p = p->pPrior;
    nRow += bShowAll;
  } while (1);
  if (nRow == 1) {
    sq_t1 = "";
  } else {
    sq_t1 = "S";
  }
  sqlite3VdbeExplain(pParse,0,"SCAN %d CONSTANT ROW%s",nRow,sq_t1);
  while (p) {
    selectInnerLoop(pParse,p,-1,0,0,pDest,1,1);
    if (!bShowAll) {
      break;
    }
    p->nSelectRow = nRow;
    p = p->pNext;
  }
  return rc;
}

//Return true if the SELECT statement which is known to be the recursive
//part of a recursive CTE still has its anchor terms attached.  If the
//anchor terms have already been removed, then return false.
I32 hasAnchor(CSelect *p)
{
  while (p && (p->selFlags & SF_Recursive) != 0) {
    p = p->pPrior;
  }
  return p != 0;
}

//Return TRUE if every compound operator in the compound SELECT that
//ends with p is UNION ALL.
I32 selectIsUnionAll(CSelect *p)
{
  for (; p->pPrior; p = p->pPrior) {
    if (p->op != SQTK_ALL) {
      return 0;
    }
  }
  return 1;
}

//Return TRUE if p is preceded by zero or more UNION operators, and
//then zero or more UNION ALL operators.  If there are any EXCEPT
//or INTERSECT operators to the left of p, or if any UNION operator
//to the left of p comes before a UNION ALL operator, then return FALSE.
I32 selectIsUnionAndUnionAll(CSelect *p)
{
  for (p = p->pPrior; p->pPrior && p->op == SQTK_UNION; p = p->pPrior) {
  }
  return selectIsUnionAll(p);
}

//Return TRUE if p is a UNION with a LIMIT of exactly 1 and no OFFSET
//clause.  This is a precondition for a couple of related optimizations.
//False negatives are harmless (apart from resulting in a slower query).
//False positives can result in incorrect answers, however.  To provoke
//false negatives for testing purposes, disable the SQLITE_UnionLimit
//optimization.
I32 unionWithLimitOne(Csqlite3 *db, CSelect *p)
{
  I32 v;
  if (p->op != SQTK_UNION) {
    return 0;
  }
  if (p->pLimit == 0) {
    return 0;
  }
  if (p->pLimit->pRight) {
    return 0;
  }  //No OFFSET
  v = 0;
  //assert( p->pLimit->pLeft!=0 );
  if (sqlite3ExprIsInteger(p->pLimit->pLeft,&v,0,0) == 0) {
    return 0;
  }
  if (v != 1) {
    return 0;
  }
  if ((db->dbOptFlags & (1 << (32 - 1))) != 0) {
    return 0;
  }
  return 1;
}

//This routine is called to process a compound query formed from
//two or more separate queries using UNION, UNION ALL, EXCEPT, or
//INTERSECT
//"p" points to the right-most of the two queries.  The query on the
//left is p->pPrior.  The left query could also be a compound query
//in which case this routine will be called recursively.
//The results of the total query are to be written into a destination
//of type eDest with parameter iParm.
//Example 1:  Consider a three-way compound SQL statement.
//    SELECT a FROM t1 UNION SELECT b FROM t2 UNION SELECT c FROM t3
//This statement is parsed up as follows:
//    SELECT c FROM t3
//     |
//     `----->  SELECT b FROM t2
//               |
//               `------>  SELECT a FROM t1
//The arrows in the diagram above represent the Select.pPrior pointer.
//So if this routine is called with p equal to the t3 query, then
//pPrior will be the t2 query.  p->op will be TK_UNION in this case.
//Notice that because of the way SQLite parses compound SELECTs, the
//individual selects always group from left to right.
I32 multiSelect(CParse *pParse, CSelect *p, CSelectDest *pDest)
{
  I64 rc = SQLITE_OK;  //Success code from a subroutine
  CSelect *pPrior;  //Another SELECT immediately to our left
  CVdbe *v;  //Generate code to this VDBE
  CSelectDest dest;  //Alternative data destination
  CSelect *pDelete = 0;  //Chain of simple selects to delete
  Csqlite3 *db;  //Database connection

  // Make sure there is no ORDER BY or LIMIT clause on prior SELECTs.  Only
  //the last (right-most) SELECT in the series may have an ORDER BY or LIMIT.
  //assert( p && p->pPrior );  //Calling function guarantees this much
  //assert( (p->selFlags & SF_Recursive)==0 || p->op==TK_ALL || p->op==TK_UNION );
  //assert( p->selFlags & SF_Compound );
  db = pParse->db;
  pPrior = p->pPrior;
  MemCpy(&dest,pDest,sizeof(CSelectDest));
  //assert( pPrior->pOrderBy==0 );
  //assert( pPrior->pLimit==0 );

  v = sqlite3GetVdbe(pParse);
  //assert( v!=0 );  //The VDBE already created by calling function

  // Create the destination temporary table if necessary
  if (dest.eDest == SRT_EphemTab) {
    //assert( p->pEList );
    sqlite3VdbeAddOp2(v,OP_OpenEphemeral,dest.iSDParm,p->pEList->nExpr);
    dest.eDest = SRT_Table;
  }

  // Special handling for a compound-select that originates as a VALUES clause.
  if (p->selFlags & SF_MultiValue) {
    rc = multiSelectValues(pParse,p,&dest);
    if (rc >= 0) {
      goto multi_select_end;
    }
    rc = SQLITE_OK;
  }

  // Make sure all SELECTs in the statement have the same number of elements
  //in their result sets.
  //assert( p->pEList && pPrior->pEList );
  //assert( p->pEList->nExpr==pPrior->pEList->nExpr );

  if ((p->selFlags & SF_Recursive) != 0 && hasAnchor(p)) {
    generateWithRecursiveQuery(pParse,p,&dest);
  } else if (p->pOrderBy) {
    // If the compound has an ORDER BY clause, then always use the merge
    //algorithm.
    return multiSelectByMerge(pParse,p,pDest);
  } else if (!selectIsUnionAll(p) && !(unionWithLimitOne(db,p) && selectIsUnionAndUnionAll(p))) {
    // If the compound is EXCEPT, INTERSECT, or UNION (anything other than
    //UNION ALL) then also always use the merge algorithm.  However, the
    //multiSelectByMerge() routine requires that the compound have an
    //ORDER BY clause, and it doesn't right now.  So invent one first.
    CExpr *pOne = sqlite3ExprInt32(db,1);
    p->pOrderBy = sqlite3ExprListAppend(pParse,0,pOne);
    if (pParse->nErr) {
      goto multi_select_end;
    }
    //assert( p->pOrderBy!=0 );
    p->pOrderBy->a[0].u.x.iOrderByCol = 1;
    return multiSelectByMerge(pParse,p,pDest);
  } else {
    // For a UNION ALL compound without ORDER BY, or for a UNION with a
    //LIMIT of exactly 1 and no OFFSET and no ORDER BY and with no
    //EXCEPT or INTERSECT operators to the left and with no UNION operators
    //to the left that are followed by UNION ALL, simply run the compound
    //to the left of p, then run p
    I64 addr = 0;
    I32 nLimit = 0;  //Initialize to suppress harmless compiler warning

    if (pPrior->pPrior == 0) {
      sqlite3VdbeExplain(pParse,1,"COMPOUND QUERY");
      sqlite3VdbeExplain(pParse,1,"LEFT-MOST SUBQUERY");
    }
    //assert( !pPrior->pLimit );
    pPrior->iLimit = p->iLimit;
    pPrior->iOffset = p->iOffset;
    pPrior->pLimit = sqlite3ExprDup(db,p->pLimit,0);
    rc = sqlite3Select(pParse,pPrior,&dest);
    sqlite3ExprDelete(db,pPrior->pLimit);
    pPrior->pLimit = 0;
    if (rc) {
      goto multi_select_end;
    }
    p->pPrior = 0;
    p->iLimit = pPrior->iLimit;
    p->iOffset = pPrior->iOffset;
    if (p->iLimit) {
      addr = sqlite3VdbeAddOp1(v,OP_IfNot,p->iLimit);
      if (p->iOffset) {
        sqlite3VdbeAddOp3(v,OP_OffsetLimit,p->iLimit,p->iOffset + 1,p->iOffset);
      }
    }
    sqlite3VdbeExplain(pParse,1,"UNION ALL");
    rc = sqlite3Select(pParse,p,&dest);
    pDelete = p->pPrior;
    p->pPrior = pPrior;
    p->nSelectRow = sqlite3LogEstAdd(p->nSelectRow,pPrior->nSelectRow);
    if (p->pLimit && sqlite3ExprIsInteger(p->pLimit->pLeft,&nLimit,pParse,0) && nLimit > 0 &&
        p->nSelectRow > sqlite3LogEst(nLimit)) {
      p->nSelectRow = sqlite3LogEst(nLimit);
    }
    if (addr) {
      sqlite3VdbeJumpHere(v,addr);
    }
    if (p->pNext == 0) {
      sqlite3VdbeExplainPop(pParse);
    }
  }

multi_select_end:
  pDest->iSdst = dest.iSdst;
  pDest->nSdst = dest.nSdst;
  pDest->iSDParm2 = dest.iSDParm2;
  if (pDelete) {
    sqlite3ParserAddCleanup(pParse,&sqlite3SelectDeleteGeneric,pDelete);
  }
  return rc;
}

//Error message for when two or more terms of a compound select have different
//size result sets.
U0 sqlite3SelectWrongNumTermsError(CParse *pParse, CSelect *p)
{
  if (p->selFlags & SF_Values) {
    sqlite3ErrorMsg(pParse,"all VALUES must have the same number of terms");
  } else {
    sqlite3ErrorMsg(pParse,"SELECTs to the left and right of %s do not have the same number of result columns",sqlite3SelectOpName(p->op));
  }
}

//Code an output subroutine for a coroutine implementation of a
//SELECT statement.
//The data to be output is contained in an array of pIn->nSdst registers
//starting at register pIn->iSdst.  pDest is where the output should
//be sent.
//regReturn is the number of the register holding the subroutine
//return address.
//If regPrev>0 then it is the first register in a vector that
//records the previous output.  mem[regPrev] is a flag that is false
//if there has been no previous output.  If regPrev>0 then code is
//generated to suppress duplicates.  pKeyInfo is used for comparing
//keys.
//If the LIMIT found in p->iLimit is reached, jump immediately to
//iBreak.
I32 generateOutputSubroutine(CParse *pParse, CSelect *p, CSelectDest *pIn, CSelectDest *pDest,
    I32 regReturn, I32 regPrev, CKeyInfo *pKeyInfo, I32 iBreak)
{
  CVdbe *v = pParse->pVdbe;
  I64 iContinue;
  I64 addr;

  //assert( pIn->eDest==SRT_Coroutine );

  addr = sqlite3VdbeCurrentAddr(v);
  iContinue = sqlite3VdbeMakeLabel(pParse);

  // Suppress duplicates for UNION, EXCEPT, and INTERSECT
  if (regPrev) {
    I64 addr1;
    I64 addr2;
    addr1 = sqlite3VdbeAddOp1(v,OP_IfNot,regPrev);
    addr2 = sqlite3VdbeAddOp4(v,OP_Compare,pIn->iSdst,regPrev + 1,pIn->nSdst,
        sqlite3KeyInfoRef(pKeyInfo)(U8 *),P4_KEYINFO);
    sqlite3VdbeAddOp3(v,OP_Jump,addr2 + 2,iContinue,addr2 + 2);
    sqlite3VdbeJumpHere(v,addr1);
    sqlite3VdbeAddOp3(v,OP_Copy,pIn->iSdst,regPrev + 1,pIn->nSdst - 1);
    sqlite3VdbeAddOp2(v,OP_Integer,1,regPrev);
  }
  if (pParse->db->mallocFailed) {
    return 0;
  }

  // Suppress the first OFFSET entries if there is an OFFSET clause
  codeOffset(v,p->iOffset,iContinue);

  switch (pDest->eDest) {
    // Store the result as data using a unique key.
    case SRT_Fifo:
    case SRT_DistFifo:
    case SRT_Table:
    case SRT_EphemTab:
    {
      I64 r1 = sqlite3GetTempReg(pParse);
      I64 r2 = sqlite3GetTempReg(pParse);
      I64 iParm = pDest->iSDParm;
      sqlite3VdbeAddOp3(v,OP_MakeRecord,pIn->iSdst,pIn->nSdst,r1);

      // UPDATE_DELETE_LIMIT
      if (pDest->eDest == SRT_DistFifo) {
        // If the destination is DistFifo, then cursor (iParm+1) is open
        //on an ephemeral index that is used to enforce uniqueness on the
        //total result.  At this point, we are processing the setup portion
        //of the recursive CTE using the merge algorithm, so the results are
        //guaranteed to be unique anyhow.  But we still need to populate the
        //(iParm+1) cursor for use by the subsequent recursive phase.
        sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm + 1,r1,pIn->iSdst,pIn->nSdst);
      }
      sqlite3VdbeAddOp2(v,OP_NewRowid,iParm,r2);
      sqlite3VdbeAddOp3(v,OP_Insert,iParm,r1,r2);
      sqlite3VdbeChangeP5(v,OPFLAG_APPEND);
      sqlite3ReleaseTempReg(pParse,r2);
      sqlite3ReleaseTempReg(pParse,r1);
      break;
    }

    // If any row exist in the result set, record that fact and abort.
    case SRT_Exists:
    {
      sqlite3VdbeAddOp2(v,OP_Integer,1,pDest->iSDParm);
      // The LIMIT clause will terminate the loop for us
      break;
    }

    // If we are creating a set for an "expr IN (SELECT ...)".
    case SRT_Set:
    {
      r1 = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp4(v,OP_MakeRecord,pIn->iSdst,pIn->nSdst,r1,pDest->zAffSdst,pIn->nSdst);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,pDest->iSDParm,r1,pIn->iSdst,pIn->nSdst);
      if (pDest->iSDParm2 > 0) {
        //assert( sqlite3CursorBloomable(pParse, pDest->iSDParm, pIn->nSdst) );
        sqlite3VdbeAddOp4Int(v,OP_FilterAdd,pDest->iSDParm2,0,pIn->iSdst,pIn->nSdst);
        sqlite3VdbeExplain(pParse,0,"CREATE BLOOM FILTER");
      }
      sqlite3ReleaseTempReg(pParse,r1);
      break;
    }

    // If this is a scalar select that is part of an expression, then
    //store the results in the appropriate memory cell and break out
    //of the scan loop.  Note that the select might return multiple columns
    //if it is the RHS of a row-value IN operator.
    case SRT_Mem:
    {
      sqlite3ExprCodeMove(pParse,pIn->iSdst,pDest->iSDParm,pIn->nSdst);
      // The LIMIT clause will jump out of the loop for us
      break;
    }
    // #ifndef SQLITE_OMIT_SUBQUERY

    // The results are stored in a sequence of registers
    //starting at pDest->iSdst.  Then the co-routine yields.
    case SRT_Coroutine:
    {
      if (pDest->iSdst == 0) {
        pDest->iSdst = sqlite3GetTempRange(pParse,pIn->nSdst);
        pDest->nSdst = pIn->nSdst;
      }
      sqlite3ExprCodeMove(pParse,pIn->iSdst,pDest->iSdst,pIn->nSdst);
      sqlite3VdbeAddOp1(v,OP_Yield,pDest->iSDParm);
      break;
    }

    // Write the results into a priority queue that is order according to
    //pDest->pOrderBy (in pSO).  pDest->iSDParm (in iParm) is the cursor for an
    //index with pSO->nExpr+2 columns.  Build a key using pSO for the first
    //pSO->nExpr columns, then make sure all keys are unique by adding a
    //final OP_Sequence column.  The last column is the record as a blob.
    case SRT_DistQueue:
    case SRT_Queue:
    {
      I64 nKey;
      I64 r3;
      I64 ii;
      CExprList *pSO;
      iParm = pDest->iSDParm;
      pSO = pDest->pOrderBy;
      //assert( pSO );
      nKey = pSO->nExpr;
      r1 = sqlite3GetTempReg(pParse);
      r2 = sqlite3GetTempRange(pParse,nKey + 2);
      r3 = r2 + nKey + 1;

      sqlite3VdbeAddOp3(v,OP_MakeRecord,pIn->iSdst,pIn->nSdst,r3);
      if (pDest->eDest == SRT_DistQueue) {
        sqlite3VdbeAddOp2(v,OP_IdxInsert,iParm + 1,r3);
      }
      for (ii = 0; ii < nKey; ii++) {
        sqlite3VdbeAddOp2(v,OP_SCopy,pIn->iSdst + pSO->a[ii].u.x.iOrderByCol - 1,r2 + ii);
      }
      sqlite3VdbeAddOp2(v,OP_Sequence,iParm,r2 + nKey);
      sqlite3VdbeAddOp3(v,OP_MakeRecord,r2,nKey + 2,r1);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iParm,r1,r2,nKey + 2);
      sqlite3ReleaseTempReg(pParse,r1);
      sqlite3ReleaseTempRange(pParse,r2,nKey + 2);
      break;
    }
    // SQLITE_OMIT_CTE

    // Ignore the output
    case SRT_Discard:
    {
      break;
    }

    // If none of the above, then the result destination must be
    //SRT_Output.

    //For SRT_Output, results are stored in a sequence of registers.
    //Then the OP_ResultRow opcode is used to cause sqlite3_step() to
    //return the next row of result.
    default:
    {
      //assert( pDest->eDest==SRT_Output );
      sqlite3VdbeAddOp2(v,OP_ResultRow,pIn->iSdst,pIn->nSdst);
      break;
    }
  }

  // Jump to the end of the loop if the LIMIT is reached.
  if (p->iLimit) {
    sqlite3VdbeAddOp2(v,OP_DecrJumpZero,p->iLimit,iBreak);
  }

  // Generate the subroutine return
  sqlite3VdbeResolveLabel(v,iContinue);
  sqlite3VdbeAddOp1(v,OP_Return,regReturn);

  return addr;
}

//Generate code for a compound SELECT statement using a merge
//algorithm.  The compound must have an ORDER BY clause for this
//to work.
//We assume a query of the following form:
//     <selectA>  <operator>  <selectB>  ORDER BY <orderbylist>
//<operator> is one of UNION ALL, UNION, EXCEPT, or INTERSECT.  The idea
//is to code both <selectA> and <selectB> with the ORDER BY clause as
//co-routines.  Then run the co-routines in parallel and merge the results
//into the output.  In addition to the two coroutines (called selectA and
//selectB) there are 7 subroutines:
//   outA:    Move the output of the selectA coroutine into the output
//            of the compound query.
//   outB:    Move the output of the selectB coroutine into the output
//            of the compound query.  (Only generated for UNION and
//            UNION ALL.  EXCEPT and INTERSECT never output a row that
//            appears only in B.)
//   AltB:    Called when there is data from both coroutines and A<B.
//   AeqB:    Called when there is data from both coroutines and A==B.
//   AgtB:    Called when there is data from both coroutines and A>B.
//   EofA:    Called when data is exhausted from selectA.
//   EofB:    Called when data is exhausted from selectB.
//The implementation of the latter five subroutines depend on which
//<operator> is used:
//            UNION ALL         UNION            EXCEPT          INTERSECT
//         -------------  -----------------  --------------  -----------------
//  AltB:   outA, nextA      outA, nextA       outA, nextA         nextA
//  AeqB:   outA, nextA         nextA             nextA         outA, nextA
//  AgtB:   outB, nextB      outB, nextB          nextB            nextB
//  EofA:   outB, nextB      outB, nextB          halt             halt
//  EofB:   outA, nextA      outA, nextA       outA, nextA         halt
//In the AltB, AeqB, and AgtB subroutines, an EOF on A following nextA
//causes an immediate jump to EofA and an EOF on B following nextB causes
//an immediate jump to EofB.  Within EofA and EofB, and EOF on entry or
//following nextX causes a jump to the end of the select processing.
//Duplicate removal in the UNION, EXCEPT, and INTERSECT cases is handled
//within the output subroutine.  The regPrev register set holds the previously
//output value.  A comparison is made against this value and the output
//is skipped if the next results would be the same as the previous.
//The implementation plan is to implement the two coroutines and seven
//subroutines first, then put the control logic at the bottom.  Like this:
//         goto Init
//    coA: coroutine for left query (A)
//    coB: coroutine for right query (B)
//   outA: output one row of A
//   outB: output one row of B (UNION and UNION ALL only)
//   EofA: ...
//   EofB: ...
//   AltB: ...
//   AeqB: ...
//   AgtB: ...
//   Init: initialize coroutine registers
//         yield coA, on eof goto EofA
//         yield coB, on eof goto EofB
//   Cmpr: Compare A, B
//         Jump AltB, AeqB, AgtB
//    End: ...
//We call AltB, AeqB, AgtB, EofA, and EofB "subroutines" but they are not
//actually called using Gosub and they do not Return.  EofA and EofB loop
//until all data is exhausted then jump to the "end" label.  AltB, AeqB,
//and AgtB jump to either Cmpr or to one of EofA or EofB.
I32 multiSelectByMerge(CParse *pParse, CSelect *p, CSelectDest *pDest)
{
  I64 sq_t1;
  I64 i;
  I64 j;  //Loop counters
  CSelect *pPrior;  //Another SELECT immediately to our left
  CSelect *pSplit;  //Left-most SELECT in the right-hand group
  I64 nSelect;  //Number of SELECT statements in the compound
  CVdbe *v;  //Generate code to this VDBE
  CSelectDest destA;  //Destination for coroutine A
  CSelectDest destB;  //Destination for coroutine B
  I64 regAddrA;  //Address register for select-A coroutine
  I64 regAddrB;  //Address register for select-B coroutine
  I64 addrSelectA;  //Address of the select-A coroutine
  I64 addrSelectB;  //Address of the select-B coroutine
  I64 regOutA;  //Address register for the output-A subroutine
  I64 regOutB;  //Address register for the output-B subroutine
  I64 addrOutA;  //Address of the output-A subroutine
  I64 addrOutB = 0;  //Address of the output-B subroutine
  I64 addrEofA;  //Address of the select-A-exhausted subroutine
  I64 addrEofA_noB;  //Alternate addrEofA if B is uninitialized
  I64 addrEofB;  //Address of the select-B-exhausted subroutine
  I64 addrAltB;  //Address of the A<B subroutine
  I64 addrAeqB;  //Address of the A==B subroutine
  I64 addrAgtB;  //Address of the A>B subroutine
  I64 regLimitA;  //Limit register for select-A
  I64 regLimitB;  //Limit register for select-A
  I64 regPrev;  //A range of registers to hold previous output
  I64 savedLimit;  //Saved value of p->iLimit
  I64 savedOffset;  //Saved value of p->iOffset
  I64 labelCmpr;  //Label for the start of the merge algorithm
  I64 labelEnd;  //Label for the end of the overall SELECT stmt
  I64 addr1;  //Jump instructions that get retargeted
  I64 op;  //One of TK_ALL, TK_UNION, TK_EXCEPT, TK_INTERSECT
  CKeyInfo *pKeyDup = 0;  //Comparison information for duplicate removal
  CKeyInfo *pKeyMerge;  //Comparison information for merging rows
  Csqlite3 *db;  //Database connection
  CExprList *pOrderBy;  //The ORDER BY clause
  I64 nOrderBy;  //Number of terms in the ORDER BY clause
  U32 *aPermute;  //Mapping from ORDER BY terms to result set columns

  //assert( p->pOrderBy!=0 );
  //assert( pKeyDup==0 );  //"Managed" code needs this.  Ticket #3382.
  db = pParse->db;
  v = pParse->pVdbe;
  //assert( v!=0 );  //Already thrown the error if VDBE alloc failed
  labelEnd = sqlite3VdbeMakeLabel(pParse);
  labelCmpr = sqlite3VdbeMakeLabel(pParse);

  // Patch up the ORDER BY clause
  op = p->op;
  //assert( p->pPrior->pOrderBy==0 );
  pOrderBy = p->pOrderBy;
  //assert( pOrderBy );
  nOrderBy = pOrderBy->nExpr;

  // For operators other than UNION ALL we have to make sure that
  //the ORDER BY clause covers every term of the result set.  Add
  //terms to the ORDER BY clause as necessary.  Do the same for UNION ALL
  //if any operator to the left is not UNION ALL, so that the ORDER BY
  //carries the collation of every column into that sub-compound.
  for (pPrior = p; pPrior && pPrior->op == SQTK_ALL; pPrior = pPrior->pPrior) {
  }
  if (pPrior && pPrior->pPrior) {
    for (i = 1; db->mallocFailed == 0 && i <= p->pEList->nExpr; i++) {
      CExprList_item *pItem;
      for (j = 0,pItem = pOrderBy->a; j < nOrderBy; j++,pItem++) {
        //assert( pItem!=0 );
        //assert( pItem->u.x.iOrderByCol>0 );
        if ((pItem->u.x.iOrderByCol | 0) == i) {
          break;
        }
      }
      if (j == nOrderBy) {
        CExpr *pNew = sqlite3ExprInt32(db,i);
        if (pNew == 0) {
          return SQLITE_NOMEM_BKPT;
        }
        p->pOrderBy = pOrderBy = sqlite3ExprListAppend(pParse,pOrderBy,pNew);
        if (pOrderBy) {
          pOrderBy->a[nOrderBy++].u.x.iOrderByCol = i & 0xFFFF;
        }
      }
    }
  }

  // Compute the comparison permutation and keyinfo that is used with
  //the permutation to determine if the next row of results comes
  //from selectA or selectB.  Also add literal collations to the
  //ORDER BY clause terms so that when selectA and selectB are
  //evaluated, they use the correct collation.
  aPermute = sqlite3DbMallocRawNN(db,4*(nOrderBy + 1));
  if (aPermute) {
    I64 bKeep = 0;
    aPermute[0] = nOrderBy;
    for (i = 1,pItem = pOrderBy->a; i <= nOrderBy; i++,pItem++) {
      //assert( pItem!=0 );
      //assert( pItem->u.x.iOrderByCol>0 );
      //assert( pItem->u.x.iOrderByCol<=p->pEList->nExpr );
      aPermute[i] = pItem->u.x.iOrderByCol - 1;
      if (aPermute[i] != (((i & 0xFFFFFFFF) - 1) & 0xFFFFFFFF)) {
        bKeep = 1;
      }
    }
    if (bKeep == 0) {
      sqlite3DbFreeNN(db,aPermute);
      aPermute = 0;
    }
  }
  pKeyMerge = multiSelectByMergeKeyInfo(pParse,p,1);

  // Allocate a range of temporary registers and the KeyInfo needed
  //for the logic that removes duplicate result rows when the
  //operator is UNION, EXCEPT, or INTERSECT (but not UNION ALL).
  if (op == SQTK_ALL) {
    regPrev = 0;
  } else {
    I64 nExpr = p->pEList->nExpr;
    //assert( nOrderBy>=nExpr || db->mallocFailed );
    regPrev = pParse->nMem + 1;
    pParse->nMem += nExpr + 1;
    sqlite3VdbeAddOp2(v,OP_Integer,0,regPrev);
    pKeyDup = sqlite3KeyInfoAlloc(db,nExpr,1);
    if (pKeyDup) {
      //assert( sqlite3KeyInfoIsWriteable(pKeyDup) );
      // Use the ORDER BY collations, not multiSelectCollSeq(p), because
      //p might be just one part of a larger compound, in which case
      //the ORDER BY carries the COLLATE of the larger compound.
      for (i = 0; pKeyMerge && i < nOrderBy; i++) {
        pKeyDup->aColl[pOrderBy->a[i].u.x.iOrderByCol - 1] = pKeyMerge->aColl[i];
      }
    }
  }

  // Separate the left and the right query from one another
  nSelect = 1;
  if ((op == SQTK_ALL || op == SQTK_UNION) && (db->dbOptFlags & (1 << (22 - 1))) == 0) {
    for (pSplit = p; pSplit->pPrior != 0 && (pSplit->op | 0) == op; pSplit = pSplit->pPrior) {
      nSelect++;
      //assert( pSplit->pPrior->pNext==pSplit );
    }
  }
  if (nSelect <= 3) {
    pSplit = p;
  } else {
    pSplit = p;
    for (i = 2; i < nSelect; i += 2) {
      pSplit = pSplit->pPrior;
    }
  }
  pPrior = pSplit->pPrior;
  //assert( pPrior!=0 );
  pSplit->pPrior = 0;
  pPrior->pNext = 0;
  //assert( p->pOrderBy == pOrderBy );
  //assert( pOrderBy!=0 || db->mallocFailed );
  pPrior->pOrderBy = sqlite3ExprListDup(pParse->db,pOrderBy,0);
  sqlite3ResolveOrderGroupBy(pParse,p,p->pOrderBy,"ORDER");
  sqlite3ResolveOrderGroupBy(pParse,pPrior,pPrior->pOrderBy,"ORDER");

  // Compute the limit registers
  computeLimitRegisters(pParse,p,labelEnd);
  if (p->iLimit && (op == SQTK_ALL || unionWithLimitOne(db,p))) {
    regLimitA = SqI32(++pParse->nMem);
    regLimitB = SqI32(++pParse->nMem);
    if (p->iOffset) {
      sq_t1 = p->iOffset + 1;
    } else {
      sq_t1 = p->iLimit;
    }
    sqlite3VdbeAddOp2(v,OP_Copy,sq_t1,regLimitA);
    sqlite3VdbeAddOp2(v,OP_Copy,regLimitA,regLimitB);
  } else {
    regLimitA = regLimitB = 0;
  }
  sqlite3ExprDelete(db,p->pLimit);
  p->pLimit = 0;

  regAddrA = SqI32(++pParse->nMem);
  regAddrB = SqI32(++pParse->nMem);
  regOutA = SqI32(++pParse->nMem);
  regOutB = SqI32(++pParse->nMem);
  sqlite3SelectDestInit(&destA,SRT_Coroutine,regAddrA);
  sqlite3SelectDestInit(&destB,SRT_Coroutine,regAddrB);

  sqlite3VdbeExplain(pParse,1,"MERGE (%s)",sqlite3SelectOpName(p->op));

  // Generate a coroutine to evaluate the SELECT statement to the
  //left of the compound operator - the "A" select.
  addrSelectA = sqlite3VdbeCurrentAddr(v) + 1;
  addr1 = sqlite3VdbeAddOp3(v,OP_InitCoroutine,regAddrA,0,addrSelectA);
  pPrior->iLimit = regLimitA;
  sqlite3VdbeExplain(pParse,1,"LEFT");
  sqlite3Select(pParse,pPrior,&destA);
  sqlite3VdbeEndCoroutine(v,regAddrA);
  sqlite3VdbeJumpHere(v,addr1);

  // Generate a coroutine to evaluate the SELECT statement on
  //the right - the "B" select
  addrSelectB = sqlite3VdbeCurrentAddr(v) + 1;
  addr1 = sqlite3VdbeAddOp3(v,OP_InitCoroutine,regAddrB,0,addrSelectB);
  savedLimit = p->iLimit;
  savedOffset = p->iOffset;
  p->iLimit = regLimitB;
  p->iOffset = 0;
  sqlite3VdbeExplain(pParse,1,"RIGHT");
  sqlite3Select(pParse,p,&destB);
  p->iLimit = savedLimit;
  p->iOffset = savedOffset;
  sqlite3VdbeEndCoroutine(v,regAddrB);

  // Generate a subroutine that outputs the current row of the A
  //select as the next output row of the compound select.
  addrOutA = generateOutputSubroutine(pParse,p,&destA,pDest,regOutA,regPrev,pKeyDup,labelEnd);

  // Generate a subroutine that outputs the current row of the B
  //select as the next output row of the compound select.
  if (op == SQTK_ALL || op == SQTK_UNION) {
    addrOutB = generateOutputSubroutine(pParse,p,&destB,pDest,regOutB,regPrev,pKeyDup,labelEnd);
  }
  sqlite3KeyInfoUnref(pKeyDup);

  // Generate a subroutine to run when the results from select A
  //are exhausted and only data in select B remains.
  if (op == SQTK_EXCEPT || op == SQTK_INTERSECT) {
    addrEofA_noB = addrEofA = labelEnd;
  } else {
    addrEofA = sqlite3VdbeAddOp2(v,OP_Gosub,regOutB,addrOutB);
    addrEofA_noB = sqlite3VdbeAddOp2(v,OP_Yield,regAddrB,labelEnd);
    sqlite3VdbeGoto(v,addrEofA);
    p->nSelectRow = sqlite3LogEstAdd(p->nSelectRow,pPrior->nSelectRow);
  }

  // Generate a subroutine to run when the results from select B
  //are exhausted and only data in select A remains.
  if (op == SQTK_INTERSECT) {
    addrEofB = addrEofA;
    if (p->nSelectRow > pPrior->nSelectRow) {
      p->nSelectRow = pPrior->nSelectRow;
    }
  } else {
    addrEofB = sqlite3VdbeAddOp2(v,OP_Gosub,regOutA,addrOutA);
    sqlite3VdbeAddOp2(v,OP_Yield,regAddrA,labelEnd);
    sqlite3VdbeGoto(v,addrEofB);
  }

  // Generate code to handle the case of A<B
  addrAltB = sqlite3VdbeAddOp2(v,OP_Gosub,regOutA,addrOutA);
  sqlite3VdbeAddOp2(v,OP_Yield,regAddrA,addrEofA);
  sqlite3VdbeGoto(v,labelCmpr);

  // Generate code to handle the case of A==B
  if (op == SQTK_ALL) {
    addrAeqB = addrAltB;
  } else if (op == SQTK_INTERSECT) {
    addrAeqB = addrAltB;
    addrAltB++;
  } else {
    addrAeqB = addrAltB + 1;
  }

  // Generate code to handle the case of A>B
  addrAgtB = sqlite3VdbeCurrentAddr(v);
  if (op == SQTK_ALL || op == SQTK_UNION) {
    sqlite3VdbeAddOp2(v,OP_Gosub,regOutB,addrOutB);
    sqlite3VdbeAddOp2(v,OP_Yield,regAddrB,addrEofB);
    sqlite3VdbeGoto(v,labelCmpr);
  } else {
    addrAgtB++;
    // Just do next-B.  Might as well use the next-B call
    //in the next code block
  }

  // This code runs once to initialize everything.
  sqlite3VdbeJumpHere(v,addr1);
  sqlite3VdbeAddOp2(v,OP_Yield,regAddrA,addrEofA_noB);
  // v---  Also the A>B case for EXCEPT and INTERSECT
  sqlite3VdbeAddOp2(v,OP_Yield,regAddrB,addrEofB);

  // Implement the main merge loop
  if (aPermute != 0) {
    sqlite3VdbeAddOp4(v,OP_Permutation,0,0,0,aPermute(U8 *),P4_INTARRAY);
  }
  sqlite3VdbeResolveLabel(v,labelCmpr);
  sqlite3VdbeAddOp4(v,OP_Compare,destA.iSdst,destB.iSdst,nOrderBy,pKeyMerge(U8 *),P4_KEYINFO);
  if (aPermute != 0) {
    sqlite3VdbeChangeP5(v,OPFLAG_PERMUTE);
  }
  sqlite3VdbeAddOp3(v,OP_Jump,addrAltB,addrAeqB,addrAgtB);

  // Jump to the this point in order to terminate the query.
  sqlite3VdbeResolveLabel(v,labelEnd);

  // Make arrangements to free the 2nd and subsequent arms of the compound
  //after the parse has finished
  if (pSplit->pPrior) {
    sqlite3ParserAddCleanup(pParse,&sqlite3SelectDeleteGeneric,pSplit->pPrior);
  }
  pSplit->pPrior = pPrior;
  pPrior->pNext = pSplit;
  sqlite3ExprListDelete(db,pPrior->pOrderBy);
  pPrior->pOrderBy = 0;

  //TBD:  Insert subroutine calls to close cursors on incomplete
  //** subqueries ***
  sqlite3VdbeExplainPop(pParse);
  return pParse->nErr != 0;
}

//Scan through the expression pExpr.  Replace every reference to
//a column in table number iTable with a copy of the iColumn-th
//entry in pEList.  (But leave references to the ROWID column
//unchanged.)
//This routine is part of the flattening procedure.  A subquery
//whose result set is defined by pEList appears as entry in the
//FROM clause of a SELECT such that the VDBE cursor assigned to that
//FORM clause entry is iTable.  This routine makes the necessary
//changes to pExpr so that it refers directly to the source table
//of the subquery rather the result set of the subquery.
CExpr *substExpr(CSubstContext *pSubst, CExpr *pExpr)
{
  U8 *sq_t1;
  if (pExpr == 0) {
    return 0;
  }
  if ((pExpr->flags & (1 | 2)) != 0 && pExpr->w.iJoin == pSubst->iTable) {
    pExpr->w.iJoin = pSubst->iNewTable;
  }
  if (pExpr->op == SQTK_COLUMN && pExpr->iTable == pSubst->iTable && pSubst->pEList != 0 &&
      !((pExpr->flags & 32) != 0)) {
    {
      CExpr *pNew;
      I64 iColumn;
      CExpr *pCopy;
      CExpr ifNullRow;
      iColumn = pExpr->iColumn;
      //assert( iColumn>=0 );
      //assert( pSubst->pEList!=0 && iColumn<pSubst->pEList->nExpr );
      //assert( pExpr->pRight==0 );
      pCopy = pSubst->pEList->a[iColumn].pExpr;
      if (sqlite3ExprIsVector(pCopy)) {
        sqlite3VectorErrorMsg(pSubst->pParse,pCopy);
      } else {
        Csqlite3 *db = pSubst->pParse->db;
        if (pSubst->isOuterJoin && (pCopy->op != SQTK_COLUMN ||
            pCopy->iTable != pSubst->iNewTable)) {
          MemSet(&ifNullRow,0,sizeof(CExpr));
          ifNullRow.op = SQTK_IF_NULL_ROW;
          ifNullRow.pLeft = pCopy;
          ifNullRow.iTable = pSubst->iNewTable;
          ifNullRow.iColumn = -99;
          ifNullRow.flags = EP_IfNullRow;
          pCopy = &ifNullRow;
        }
        pNew = sqlite3ExprDup(db,pCopy,0);
        if (db->mallocFailed) {
          sqlite3ExprDelete(db,pNew);
          return pExpr;
        }
        if (pSubst->isOuterJoin) {
          pNew->flags |= 0x200000;
        }
        if (pNew->op == SQTK_TRUEFALSE) {
          pNew->u.iValue = sqlite3ExprTruthValue(pNew);
          pNew->op = SQTK_INTEGER;
          pNew->flags |= 2048;
        }

        // Ensure that the expression now has an implicit collation sequence,
        //just as it did when it was a column of a view or sub-query.
        {
          CCollSeq *pNat = sqlite3ExprCollSeq(pSubst->pParse,pNew);
          CCollSeq *pColl = sqlite3ExprCollSeq(pSubst->pParse,pSubst->pCList->a[iColumn].pExpr);
          if (pNat != pColl || (pNew->op != SQTK_COLUMN && pNew->op != SQTK_COLLATE)) {
            if (pColl) {
              sq_t1 = pColl->zName;
            } else {
              sq_t1 = "BINARY";
            }
            pNew = sqlite3ExprAddCollateString(pSubst->pParse,pNew,sq_t1);
          }
        }
        pNew->flags &= 0xFFFFFDFF;
        if ((pExpr->flags & (1 | 2)) != 0) {
          sqlite3SetJoinExpr(pNew,pExpr->w.iJoin,pExpr->flags & (EP_OuterON | EP_InnerON));
        }
        sqlite3ExprDelete(db,pExpr);
        pExpr = pNew;
      }
    }
  } else {
    if (pExpr->op == SQTK_IF_NULL_ROW && pExpr->iTable == pSubst->iTable) {
      if (pSubst->pEList == 0) {
        // Unwrap mode.  See unwrapIfNullRow().
        CExpr *pInner = pExpr->pLeft;
        pExpr->pLeft = 0;
        sqlite3ExprDelete(pSubst->pParse->db,pExpr);
        return substExpr(pSubst,pInner);
      }
      pExpr->iTable = pSubst->iNewTable;
    }
    if (pExpr->op == SQTK_AGG_FUNCTION && pSubst->pEList != 0 &&
        (pExpr->op2 | 0) >= pSubst->nSelDepth) {
      pExpr->op2--;
    }
    pExpr->pLeft = substExpr(pSubst,pExpr->pLeft);
    pExpr->pRight = substExpr(pSubst,pExpr->pRight);
    if ((pExpr->flags & 4096) != 0) {
      substSelect(pSubst,pExpr->x.pSelect,1);
    } else {
      substExprList(pSubst,pExpr->x.pList);
    }
    if ((pExpr->flags & 0x1000000) != 0) {
      CWindow *pWin = pExpr->y.pWin;
      pWin->pFilter = substExpr(pSubst,pWin->pFilter);
      substExprList(pSubst,pWin->pPartition);
      substExprList(pSubst,pWin->pOrderBy);
    }
  }
  return pExpr;
}

U0 substExprList(CSubstContext *pSubst, CExprList *pList)
{
  I64 i;
  if (pList == 0) {
    return;
  }
  for (i = 0; i < pList->nExpr; i++) {
    pList->a[i].pExpr = substExpr(pSubst,pList->a[i].pExpr);
  }
}

U0 substSelect(CSubstContext *pSubst, CSelect *p, I32 doPrior)
{
  CSrcList *pSrc;
  CSrcItem *pItem;
  I64 i;
  if (!p) {
    return;
  }
  pSubst->nSelDepth++;
  do {
    substExprList(pSubst,p->pEList);
    substExprList(pSubst,p->pGroupBy);
    substExprList(pSubst,p->pOrderBy);
    p->pHaving = substExpr(pSubst,p->pHaving);
    p->pWhere = substExpr(pSubst,p->pWhere);
    pSrc = p->pSrc;
    //assert( pSrc!=0 );
    for (i = pSrc->nSrc,pItem = pSrc->a; i > 0; i--,pItem++) {
      if (pItem->fg.isSubquery) {
        substSelect(pSubst,pItem->u4.pSubq->pSelect,1);
      }
      if (pItem->fg.isTabFunc) {
        substExprList(pSubst,pItem->u1.pFuncArg);
      }
    }
  } while (doPrior && (p = p->pPrior) != 0);
  pSubst->nSelDepth--;
}

//The flattener wraps each substituted expression in a TK_IF_NULL_ROW
//operator when the subquery being flattened is on the NULL-able side of
//an outer join.  The wrapper is keyed to the cursor iCur of the
//(single-table) subquery.
//If OUTER JOIN strength reduction later determines that the table with
//cursor iCur can no longer be a NULL row, then those wrappers are
//unnecessary.  Worse, they are harmful if the FROM-clause term for iCur
//is itself a subquery that is flattened later.  The flattener would
//then renumber the wrappers to refer to the first table of that
//subquery, and that table might legitimately be a NULL row (for example,
//if it is the left operand of a FULL JOIN inside the subquery). The
//substituted expressions would then be incorrectly forced to NULL.
//So when strength reduction removes the NULL-able status from the
//table at iCur, remove all of the TK_IF_NULL_ROW wrappers for iCur from
//the entire SELECT statement p.
U0 unwrapIfNullRow(CParse *pParse, CSelect *p, I32 iCur)
{
  CSubstContext x;
  MemSet(&x,0,sizeof(CSubstContext));
  x.pParse = pParse;
  x.iTable = iCur;
  x.iNewTable = iCur;
  substSelect(&x,p,0);
}

//pSelect is a SELECT statement and pSrcItem is one item in the FROM
//clause of that SELECT.
//This routine scans the entire SELECT statement and recomputes the
//pSrcItem->colUsed mask.
I32 recomputeColumnsUsedExpr(CWalker *pWalker, CExpr *pExpr)
{
  CSrcItem *pItem;
  if (pExpr->op != SQTK_COLUMN) {
    return WRC_Continue;
  }
  pItem = pWalker->u.pSrcItem;
  if (pItem->iCursor != pExpr->iTable) {
    return WRC_Continue;
  }
  if (pExpr->iColumn < 0) {
    return WRC_Continue;
  }
  pItem->colUsed |= sqlite3ExprColUsed(pExpr);
  return WRC_Continue;
}

U0 recomputeColumnsUsed(CSelect *pSelect, CSrcItem *pSrcItem)
{
  CWalker w;
  if (pSrcItem->pSTab == 0) {
    return;
  }
  MemSet(&w,0,sizeof(CWalker));
  w.xExprCallback = &recomputeColumnsUsedExpr;
  w.xSelectCallback = &sqlite3SelectWalkNoop;
  w.u.pSrcItem = pSrcItem;
  pSrcItem->colUsed = 0;
  sqlite3WalkSelect(&w,pSelect);
}

//Assign new cursor numbers to each of the items in pSrc. For each
//new cursor number assigned, set an entry in the aCsrMap[] array
//to map the old cursor number to the new:
//    aCsrMap[iOld+1] = iNew;
//The array is guaranteed by the caller to be large enough for all
//existing cursor numbers in pSrc.  aCsrMap[0] is the array size.
//If pSrc contains any sub-selects, call this routine recursively
//on the FROM clause of each such sub-select, with iExcept set to -1.
U0 srclistRenumberCursors(CParse *pParse, I32 *aCsrMap, CSrcList *pSrc, I32 iExcept)
{
  I64 i;
  CSrcItem *pItem;
  for (i = 0,pItem = pSrc->a; i < pSrc->nSrc; i++,pItem++) {
    if (i != iExcept) {
      CSelect *p;
      //assert( pItem->iCursor < aCsrMap[0] );
      if (!pItem->fg.isRecursive || aCsrMap[pItem->iCursor + 1] == 0) {
        aCsrMap[pItem->iCursor + 1] = pParse->nTab++;
      }
      pItem->iCursor = aCsrMap[pItem->iCursor + 1];
      if (pItem->fg.isSubquery) {
        for (p = pItem->u4.pSubq->pSelect; p; p = p->pPrior) {
          srclistRenumberCursors(pParse,aCsrMap,p->pSrc,-1);
        }
      }
    }
  }
}

//*piCursor is a cursor number.  Change it if it needs to be mapped.
U0 renumberCursorDoMapping(CWalker *pWalker, I32 *piCursor)
{
  I32 *aCsrMap = pWalker->u.aiCol;
  I64 iCsr = *piCursor;
  if (iCsr < aCsrMap[0] && aCsrMap[iCsr + 1] > 0) {
    *piCursor = aCsrMap[iCsr + 1];
  }
}

//Expression walker callback used by renumberCursors() to update
//Expr objects to match newly assigned cursor numbers.
I32 renumberCursorsCb(CWalker *pWalker, CExpr *pExpr)
{
  I64 op = pExpr->op;
  if (op == SQTK_COLUMN || op == SQTK_IF_NULL_ROW) {
    renumberCursorDoMapping(pWalker,&pExpr->iTable);
  }
  if ((pExpr->flags & (1 | 2)) != 0) {
    renumberCursorDoMapping(pWalker,&pExpr->w.iJoin);
  }
  return WRC_Continue;
}

//Assign a new cursor number to each cursor in the FROM clause (Select.pSrc)
//of the SELECT statement passed as the second argument, and to each
//cursor in the FROM clause of any FROM clause sub-selects, recursively.
//Except, do not assign a new cursor number to the iExcept'th element in
//the FROM clause of (*p). Update all expressions and other references
//to refer to the new cursor numbers.
//Argument aCsrMap is an array that may be used for temporary working
//space. Two guarantees are made by the caller:
//  * the array is larger than the largest cursor number used within the
//    select statement passed as an argument, and
//  * the array entries for all cursor numbers that do *not* appear in
//    FROM clauses of the select statement as described above are
//    initialized to zero.
U0 renumberCursors(CParse *pParse, CSelect *p, I32 iExcept, I32 *aCsrMap)
{
  CWalker w;
  srclistRenumberCursors(pParse,aCsrMap,p->pSrc,iExcept);
  MemSet(&w,0,sizeof(CWalker));
  w.u.aiCol = aCsrMap;
  w.xExprCallback = &renumberCursorsCb;
  w.xSelectCallback = &sqlite3SelectWalkNoop;
  sqlite3WalkSelect(&w,p);
}

//If pSel is not part of a compound SELECT, return a pointer to its
//expression list. Otherwise, return a pointer to the expression list
//of the leftmost SELECT in the compound.
CExprList *findLeftmostExprlist(CSelect *pSel)
{
  while (pSel->pPrior) {
    pSel = pSel->pPrior;
  }
  return pSel->pEList;
}

//Return true if any of the result-set columns in the compound query
//have incompatible affinities on one or more arms of the compound.
I32 compoundHasDifferentAffinities(CSelect *p)
{
  I64 ii;
  CExprList *pList;
  //assert( p!=0 );
  //assert( p->pEList!=0 );
  //assert( p->pPrior!=0 );
  pList = p->pEList;
  for (ii = 0; ii < pList->nExpr; ii++) {
    I64 aff;
    CSelect *pSub1;
    //assert( pList->a[ii].pExpr!=0 );
    aff = sqlite3ExprAffinity(pList->a[ii].pExpr);
    for (pSub1 = p->pPrior; pSub1; pSub1 = pSub1->pPrior) {
      //assert( pSub1->pEList!=0 );
      //assert( pSub1->pEList->nExpr>ii );
      //assert( pSub1->pEList->a[ii].pExpr!=0 );
      if (sqlite3ExprAffinity(pSub1->pEList->a[ii].pExpr) != aff) {
        return 1;
      }
    }
  }
  return 0;
}

//Return true if the FROM clause pSrc, other than item iExcept, contains
//a subquery implemented using a co-routine.  Such co-routines may have
//been coded while the SQL text was being parsed, before query planning.
I32 srcListHasCoroutine(CSrcList *pSrc, I32 iExcept)
{
  I64 i;
  for (i = 0; i < pSrc->nSrc; i++) {
    CSrcItem *pItem = &pSrc->a[i];
    if (i == iExcept) {
      continue;
    }
    if (pItem->fg.viaCoroutine) {
      return 1;
    }
    if (pItem->fg.isSubquery) {
      CSelect *pSelect;
      for (pSelect = pItem->u4.pSubq->pSelect; pSelect; pSelect = pSelect->pPrior) {
        if (srcListHasCoroutine(pSelect->pSrc,-1)) {
          return 1;
        }
      }
    }
  }
  return 0;
}

//This routine attempts to flatten subqueries as a performance optimization.
//This routine returns 1 if it makes changes and 0 if no flattening occurs.
//To understand the concept of flattening, consider the following
//query:
//    SELECT a FROM (SELECT x+y AS a FROM t1 WHERE z<100) WHERE a>5
//The default way of implementing this query is to execute the
//subquery first and store the results in a temporary table, then
//run the outer query on that temporary table.  This requires two
//passes over the data.  Furthermore, because the temporary table
//has no indices, the WHERE clause on the outer query cannot be
//optimized.
//This routine attempts to rewrite queries such as the above into
//a single flat select, like this:
//    SELECT x+y AS a FROM t1 WHERE z<100 AND a>5
//The code generated for this simplification gives the same result
//but only has to scan the data once.  And because indices might
//exist on the table t1, a complete scan of the data might be
//avoided.
//Flattening is subject to the following constraints:
// (**)  We no longer attempt to flatten aggregate subqueries. Was:
//       The subquery and the outer query cannot both be aggregates.
// (**)  We no longer attempt to flatten aggregate subqueries. Was:
//       (2) If the subquery is an aggregate then
//       (2a) the outer query must not be a join and
//       (2b) the outer query must not use subqueries
//            other than the one FROM-clause subquery that is a candidate
//            for flattening.  (This is due to ticket [2f7170d73bf9abf80]
//            from 2015-02-09.)
//  (3)  If the subquery is the right operand of a LEFT JOIN then
//       (3a) the subquery may not be a join
//       (**) Was (3b): "the FROM clause of the subquery may not contain
//            a virtual table"
//       (**) Was: "The outer query may not have a GROUP BY." This case
//            is now managed correctly
//       (3d) the outer query may not be DISTINCT.
//       See also (26) for restrictions on RIGHT JOIN.
//  (4)  The subquery can not be DISTINCT.
// (**)  At one point restrictions (4) and (5) defined a subset of DISTINCT
//       sub-queries that were excluded from this optimization. Restriction
//       (4) has since been expanded to exclude all DISTINCT subqueries.
// (**)  We no longer attempt to flatten aggregate subqueries.  Was:
//       If the subquery is aggregate, the outer query may not be DISTINCT.
//  (7)  The subquery must have a FROM clause.  TODO:  For subqueries without
//       A FROM clause, consider adding a FROM clause with the special
//       table sqlite_once that consists of a single row containing a
//       single NULL.
//  (8)  If the subquery uses LIMIT then the outer query may not be a join.
//  (9)  If the subquery uses LIMIT then the outer query may not be aggregate.
// (**)  Restriction (10) was removed from the code on 2005-02-05 but we
//       accidentally carried the comment forward until 2014-09-15.  Original
//       constraint: "If the subquery is aggregate then the outer query
//       may not use LIMIT."
// (11)  The subquery and the outer query may not both have ORDER BY clauses.
// (**)  Not implemented.  Subsumed into restriction (3).  Was previously
//       a separate restriction deriving from ticket #350.
// (13)  The subquery and outer query may not both use LIMIT.
// (14)  The subquery may not use OFFSET.
// (15)  If the outer query is part of a compound select, then the
//       subquery may not use LIMIT.
//       (See ticket #2339 and ticket [02a8e81d44]).
// (16)  If the outer query is aggregate, then the subquery may not
//       use ORDER BY.  (Ticket #2942)  This used to not matter
//       until we introduced the group_concat() function.
// (17)  If the subquery is a compound select, then
//       (17a) all compound operators must be a UNION ALL, and
//       (17b) no terms within the subquery compound may be aggregate
//             or DISTINCT, and
//       (17c) every term within the subquery compound must have a FROM clause
//       (17d) the outer query may not be
//             (17d1) aggregate, or
//             (17d2) DISTINCT
//       (17e) the subquery may not contain window functions, and
//       (17f) the subquery must not be the RHS of a LEFT JOIN.
//       (17g) either the subquery is the first element of the outer
//             query or there are no RIGHT or FULL JOINs in any arm
//             of the subquery.  (This is a duplicate of condition (27b).)
//       (17h) The corresponding result set expressions in all arms of the
//             compound must have the same affinity.
//       The parent and sub-query may contain WHERE clauses. Subject to
//       rules (11), (13) and (14), they may also contain ORDER BY,
//       LIMIT and OFFSET clauses.  The subquery cannot use any compound
//       operator other than UNION ALL because all the other compound
//       operators have an implied DISTINCT which is disallowed by
//       restriction (4).
//       Also, each component of the sub-query must return the same number
//       of result columns. This is actually a requirement for any compound
//       SELECT statement, but all the code here does is make sure that no
//       such (illegal) sub-query is flattened. The caller will detect the
//       syntax error and return a detailed message.
// (18)  If the sub-query is a compound select, then all terms of the
//       ORDER BY clause of the parent must be copies of a term returned
//       by the parent query.
// (19)  If the subquery uses LIMIT then the outer query may not
//       have a WHERE clause.
// (20)  If the sub-query is a compound select, then it must not use
//       an ORDER BY clause.  Ticket #3773.  We could relax this constraint
//       somewhat by saying that the terms of the ORDER BY clause must
//       appear as unmodified result columns in the outer query.  But we
//       have other optimizations in mind to deal with that case.
// (21)  If the subquery uses LIMIT then the outer query may not be
//       DISTINCT.  (See ticket [752e1646fc]).
// (22)  The subquery may not be a recursive CTE.
// (23)  If the outer query is a recursive CTE, then the sub-query may not be
//       a compound query.  This restriction is because transforming the
//       parent to a compound query confuses the code that handles
//       recursive queries in multiSelect().
// (**)  We no longer attempt to flatten aggregate subqueries.  Was:
//       The subquery may not be an aggregate that uses the built-in min() or
//       or max() functions.  (Without this restriction, a query like:
//       "SELECT x FROM (SELECT max(y), x FROM t1)" would not necessarily
//       return the value X for which Y was maximal.)
// (25)  If either the subquery or the parent query contains a window
//       function in the select list or ORDER BY clause, flattening
//       is not attempted.
// (26)  The subquery may not be the right operand of a RIGHT JOIN.
//       See also (3) for restrictions on LEFT JOIN.
// (27)  The subquery may not contain a FULL or RIGHT JOIN unless it
//       is the first element of the parent query.  Two subcases:
//       (27a) the subquery is not a compound query.
//       (27b) the subquery is a compound query and the RIGHT JOIN occurs
//             in any arm of the compound query.  (See also (17g).)
// (28)  The subquery is not a MATERIALIZED CTE.  (This is handled
//       in the caller before ever reaching this routine.)
//In this routine, the "p" parameter is a pointer to the outer query.
//The subquery is p->pSrc->a[iFrom].  isAgg is true if the outer query
//uses aggregates.
//If flattening is not attempted, this routine is a no-op and returns 0.
//If flattening is attempted this routine returns 1.
//All of the expression analysis must occur on both the outer query and
//the subquery before this routine runs.
I32 flattenSubquery(CParse *pParse, CSelect *p, I32 iFrom, I32 isAgg)
{
  CParse *sq_t1;
  U8 *zSavedAuthContext = pParse->zAuthContext;
  CSelect *pParent;  //Current UNION ALL term of the other query
  CSelect *pSub;  //The inner query or "subquery"
  CSelect *pSub1;  //Pointer to the rightmost select in sub-query
  CSrcList *pSrc;  //The FROM clause of the outer query
  CSrcList *pSubSrc;  //The FROM clause of the subquery
  I64 iParent;  //VDBE cursor number of the pSub result set temp table
  I64 iNewParent = -1;  //Replacement table for iParent
  I64 isOuterJoin = 0;  //True if pSub is the right side of a LEFT JOIN
  I64 i;  //Loop counter
  CExpr *pWhere;  //The WHERE clause
  CSrcItem *pSubitem;  //The subquery
  Csqlite3 *db = pParse->db;
  CWalker w;  //Walker to persist agginfo data
  I32 *aCsrMap = 0;

  // Check to see if flattening is permitted.  Return 0 if not.
  //assert( p!=0 );
  //assert( p->pPrior==0 );
  if ((db->dbOptFlags & (1 << (1 - 1))) != 0) {
    return 0;
  }
  pSrc = p->pSrc;
  //assert( pSrc && iFrom>=0 && iFrom<pSrc->nSrc );
  pSubitem = &pSrc->a[iFrom];
  iParent = pSubitem->iCursor;
  //assert( pSubitem->fg.isSubquery );
  pSub = pSubitem->u4.pSubq->pSelect;
  //assert( pSub!=0 );

  if (p->pWin || pSub->pWin) {
    return 0;
  }  //Restriction (25)

  pSubSrc = pSub->pSrc;
  //assert( pSubSrc );
  // Prior to version 3.1.2, when LIMIT and OFFSET had to be simple constants,
  //not arbitrary expressions, we allowed some combining of LIMIT and OFFSET
  //because they could be computed at compile-time.  But when LIMIT and OFFSET
  //became arbitrary expressions, we were forced to add restrictions (13)
  //and (14).
  if (pSub->pLimit && p->pLimit) {
    return 0;
  }  //Restriction (13)
  if (pSub->pLimit && pSub->pLimit->pRight) {
    return 0;
  }  //Restriction (14)
  if ((p->selFlags & SF_Compound) != 0 && pSub->pLimit) {
    return 0;  //Restriction (15)
  }
  if (pSubSrc->nSrc == 0) {
    return 0;
  }  //Restriction (7)
  if (pSub->selFlags & SF_Distinct) {
    return 0;
  }  //Restriction (4)
  if (pSub->pLimit && (pSrc->nSrc > 1 || isAgg)) {
    return 0;  //Restrictions (8)(9)
  }
  if (p->pOrderBy && pSub->pOrderBy) {
    return 0;  //Restriction (11)
  }
  if (isAgg && pSub->pOrderBy) {
    return 0;
  }  //Restriction (16)
  if (pSub->pLimit && p->pWhere) {
    return 0;
  }  //Restriction (19)
  if (pSub->pLimit && (p->selFlags & SF_Distinct) != 0) {
    return 0;  //Restriction (21)
  }
  if (pSub->selFlags & SF_Recursive) {
    return 0;  //Restrictions (22)
  }

  //If the subquery is the right operand of a LEFT JOIN, then the
  //subquery may not be a join itself (3a). Example of why this is not
  //allowed:

  //        t1 LEFT OUTER JOIN (t2 JOIN t3)

  //If we flatten the above, we would get

  //        (t1 LEFT OUTER JOIN t2) JOIN t3

  //which is not at all the same thing.

  //See also tickets #306, #350, and #3300.
  if ((pSubitem->fg.jointype & (JT_OUTER | JT_LTORJ)) != 0) {
    if (pSubSrc->nSrc > 1 || (p->selFlags & SF_Distinct) != 0 ||
        (pSubitem->fg.jointype & JT_RIGHT) != 0) {
      // (26)
      return 0;
    }
    isOuterJoin = 1;
  }

  //assert( pSubSrc->nSrc>0 );  //True by restriction (7)
  if (iFrom > 0 && (pSubSrc->a[0].fg.jointype & JT_LTORJ) != 0) {
    return 0;  //Restriction (27a)
  }

  // Condition (28) is blocked by the caller
  //assert( !pSubitem->fg.isCte || pSubitem->u2.pCteUse->eM10d!=M10d_Yes );

  // Restriction (17): If the sub-query is a compound SELECT, then it must
  //use only the UNION ALL operator. And none of the simple select queries
  //that make up the compound SELECT are allowed to be aggregate or distinct
  //queries.
  if (pSub->pPrior) {
    I64 ii;
    if (pSub->pOrderBy) {
      return 0;  //Restriction (20)
    }
    if (isAgg || (p->selFlags & SF_Distinct) != 0 || isOuterJoin > 0) {
      return 0;  //(17d1), (17d2), or (17f)
    }
    for (pSub1 = pSub; pSub1; pSub1 = pSub1->pPrior) {
      //assert( pSub->pSrc!=0 );
      //assert( (pSub->selFlags & SF_Recursive)==0 );
      //assert( pSub->pEList->nExpr==pSub1->pEList->nExpr );
      if ((pSub1->selFlags & (SF_Distinct | SF_Aggregate)) != 0 || (pSub1->pPrior &&
          pSub1->op != SQTK_ALL) || pSub1->pSrc->nSrc < 1 || pSub1->pWin) {
        // (17e)
        return 0;
      }
      if (iFrom > 0 && (pSub1->pSrc->a[0].fg.jointype & JT_LTORJ) != 0) {
        // Without this restriction, the JT_LTORJ flag would end up being
        //omitted on left-hand tables of the right join that is being
        //flattened.
        return 0;  //Restrictions (17g), (27b)
      }
    }

    // Restriction (18).
    if (p->pOrderBy) {
      for (ii = 0; ii < p->pOrderBy->nExpr; ii++) {
        if (p->pOrderBy->a[ii].u.x.iOrderByCol == 0) {
          return 0;
        }
      }
    }

    // Restriction (23)
    if (p->selFlags & SF_Recursive) {
      return 0;
    }

    // Restriction (17h)
    if (compoundHasDifferentAffinities(pSub)) {
      return 0;
    }

    if (pSrc->nSrc > 1) {
      if (pParse->nSelect > 500) {
        return 0;
      }
      if ((db->dbOptFlags & (1 << (24 - 1))) != 0) {
        return 0;
      }
      if (p->pOrderBy && srcListHasCoroutine(pSrc,iFrom)) {
        return 0;
      }
      aCsrMap = sqlite3DbMallocZero(db,(pParse->nTab + 1)*4);
      if (aCsrMap) {
        aCsrMap[0] = pParse->nTab;
      }
    }
  }

  //** If we reach this point, flattening is permitted. ****

  // Authorize the subquery
  pParse->zAuthContext = pSubitem->zName;
  pParse->zAuthContext = zSavedAuthContext;

  // Delete the transient structures associated with the subquery

  if (pSubitem->fg.isSubquery) {
    pSub1 = sqlite3SubqueryDetach(db,pSubitem);
  } else {
    pSub1 = 0;
  }
  //assert( pSubitem->fg.isSubquery==0 );
  //assert( pSubitem->fg.fixedSchema==0 );
  sqlite3DbFree(db,pSubitem->zName);
  sqlite3DbFree(db,pSubitem->zAlias);
  pSubitem->zName = 0;
  pSubitem->zAlias = 0;
  //assert( pSubitem->fg.isUsing!=0 || pSubitem->u3.pOn==0 );

  // If the sub-query is a compound SELECT statement, then (by restrictions
  //17 and 18 above) it must be a UNION ALL and the parent query must
  //be of the form:

  //    SELECT <expr-list> FROM (<sub-query>) <where-clause>

  //followed by any ORDER BY, LIMIT and/or OFFSET clauses. This block
  //creates N-1 copies of the parent query without any ORDER BY, LIMIT or
  //OFFSET clauses and joins them to the left-hand-side of the original
  //using UNION ALL operators. In this case N is the number of simple
  //select statements in the compound sub-query.

  //Example:

  //    SELECT a+1 FROM (
  //       SELECT x FROM tab
  //       UNION ALL
  //       SELECT y FROM tab
  //       UNION ALL
  //       SELECT abs(z*2) FROM tab2
  //    ) WHERE a!=5 ORDER BY 1

  //Transformed into:

  //    SELECT x+1 FROM tab WHERE x+1!=5
  //    UNION ALL
  //    SELECT y+1 FROM tab WHERE y+1!=5
  //    UNION ALL
  //    SELECT abs(z*2)+1 FROM tab2 WHERE abs(z*2)+1!=5
  //    ORDER BY 1

  //We call this the "compound-subquery flattening".
  for (pSub = pSub->pPrior; pSub; pSub = pSub->pPrior) {
    CSelect *pNew;
    CExprList *pOrderBy = p->pOrderBy;
    CExpr *pLimit = p->pLimit;
    CSelect *pPrior = p->pPrior;
    CTable *pItemTab = pSubitem->pSTab;
    pSubitem->pSTab = 0;
    p->pOrderBy = 0;
    p->pPrior = 0;
    p->pLimit = 0;
    pNew = sqlite3SelectDup(db,p,0);
    p->pLimit = pLimit;
    p->pOrderBy = pOrderBy;
    p->op = SQTK_ALL;
    pSubitem->pSTab = pItemTab;
    if (pNew == 0) {
      p->pPrior = pPrior;
    } else {
      pNew->selId = SqI32(++pParse->nSelect);
      if (aCsrMap && db->mallocFailed == 0) {
        renumberCursors(pParse,pNew,iFrom,aCsrMap);
      }
      pNew->pPrior = pPrior;
      if (pPrior) {
        pPrior->pNext = pNew;
      }
      pNew->pNext = p;
      p->pPrior = pNew;
    }
    //assert( pSubitem->fg.isSubquery==0 );
  }
  sqlite3DbFree(db,aCsrMap);
  if (db->mallocFailed) {
    //assert( pSubitem->fg.fixedSchema==0 );
    //assert( pSubitem->fg.isSubquery==0 );
    //assert( pSubitem->u4.zDatabase==0 );
    sqlite3SrcItemAttachSubquery(pParse,pSubitem,pSub1,0);
    return 1;
  }

  // Defer deleting the Table object associated with the
  //subquery until code generation is
  //complete, since there may still exist Expr.pTab entries that
  //refer to the subquery even after flattening.  Ticket #3346.

  //pSubitem->pSTab is always non-NULL by test restrictions and tests above.
  if (pSubitem->pSTab != 0) {
    CTable *pTabToDel = pSubitem->pSTab;
    if (pTabToDel->nTabRef == 1) {
      CParse *pToplevel;
      if (pParse->pToplevel) {
        sq_t1 = pParse->pToplevel;
      } else {
        sq_t1 = pParse;
      }
      pToplevel = sq_t1;
      sqlite3ParserAddCleanup(pToplevel,&sqlite3DeleteTableGeneric,pTabToDel);
    } else {
      pTabToDel->nTabRef--;
    }
    pSubitem->pSTab = 0;
  }

  // The following loop runs once for each term in a compound-subquery
  //flattening (as described above).  If we are doing a different kind
  //of flattening - a flattening other than a compound-subquery flattening -
  //then this loop only runs once.

  //This loop moves all of the FROM elements of the subquery into the
  //the FROM clause of the outer query.  Before doing this, remember
  //the cursor number for the original outer query FROM element in
  //iParent.  The iParent cursor will never be used.  Subsequent code
  //will scan expressions looking for iParent references and replace
  //those references with expressions that resolve to the subquery FROM
  //elements we are now copying in.
  pSub = pSub1;
  for (pParent = p; pParent; pParent = pParent->pPrior,pSub = pSub->pPrior) {
    I64 nSubSrc;
    I64 jointype = pParent->pSrc->a[iFrom].fg.jointype;
    //assert( pSub!=0 );
    pSubSrc = pSub->pSrc;  //FROM clause of subquery
    nSubSrc = pSubSrc->nSrc;  //Number of terms in subquery FROM clause
    pSrc = pParent->pSrc;  //FROM clause of the outer query

    // The subquery uses a single slot of the FROM clause of the outer
    //query.  If the subquery has more than one element in its FROM clause,
    //then expand the outer query to make space for it to hold all elements
    //of the subquery.

    //Example:

    //   SELECT * FROM tabA, (SELECT * FROM sub1, sub2), tabB;

    //The outer query has 3 slots in its FROM clause.  One slot of the
    //outer query (the middle slot) is used by the subquery.  The next
    //block of code will expand the outer query FROM clause to 4 slots.
    //The middle slot is expanded to two slots in order to make space
    //for the two elements in the FROM clause of the subquery.
    if (nSubSrc > 1) {
      pSrc = sqlite3SrcListEnlarge(pParse,pSrc,nSubSrc - 1,iFrom + 1);
      if (pSrc == 0) {
        break;
      }
      pParent->pSrc = pSrc;
    }

    // Transfer the FROM clause terms from the subquery into the
    //outer query.
    iNewParent = pSubSrc->a[0].iCursor;
    for (i = 0; i < nSubSrc; i++) {
      CSrcItem *pItem = &pSrc->a[i + iFrom];
      //assert( pItem->fg.isTabFunc==0 );
      //assert( pItem->fg.isSubquery
      //           || pItem->fg.fixedSchema
      //           || pItem->u4.zDatabase==0 );
      if (pItem->fg.isUsing) {
        sqlite3IdListDelete(db,pItem->u3.pUsing);
      }
      MemCpy(pItem,&pSubSrc->a[i],sizeof(CSrcItem));
      pItem->fg.jointype |= jointype & JT_LTORJ;
      MemSet(&pSubSrc->a[i],0,sizeof(CSrcItem));
    }
    pSrc->a[iFrom].fg.jointype |= jointype;

    // Begin substituting subquery result set expressions for
    //references to the iParent in the outer query.

    //Example:

    //  SELECT a+5, b*10 FROM (SELECT x*3 AS a, y+10 AS b FROM t1) WHERE a>b;
    //  \                     \_____________ subquery __________/          /
    //   \_____________________ outer query ______________________________/

    //We look at every expression in the outer query and every place we see
    //"a" we substitute "x*3" and every place we see "b" we substitute "y+10".
    if (pSub->pOrderBy) {
      // At this point, any non-zero iOrderByCol values indicate that the
      //ORDER BY column expression is identical to the iOrderByCol'th
      //expression returned by SELECT statement pSub. Since these values
      //do not necessarily correspond to columns in SELECT statement pParent,
      //zero them before transferring the ORDER BY clause.

      //Not doing this may cause an error if a subsequent call to this
      //function attempts to flatten a compound sub-query into pParent.
      //See ticket [d11a6e908f].
      pOrderBy = pSub->pOrderBy;
      for (i = 0; i < pOrderBy->nExpr; i++) {
        pOrderBy->a[i].u.x.iOrderByCol = 0;
      }
      //assert( pParent->pOrderBy==0 );
      pParent->pOrderBy = pOrderBy;
      pSub->pOrderBy = 0;
    }
    pWhere = pSub->pWhere;
    pSub->pWhere = 0;
    if (isOuterJoin > 0) {
      //assert( pSubSrc->nSrc==1 );
      sqlite3SetJoinExpr(pWhere,iNewParent,EP_OuterON);
    }
    if (pWhere) {
      if (pParent->pWhere) {
        pParent->pWhere = sqlite3PExpr(pParse,SQTK_AND,pWhere,pParent->pWhere);
      } else {
        pParent->pWhere = pWhere;
      }
    }
    if (db->mallocFailed == 0) {
      CSubstContext x;
      x.pParse = pParse;
      x.iTable = iParent;
      x.iNewTable = iNewParent;
      x.isOuterJoin = isOuterJoin;
      x.nSelDepth = 0;
      x.pEList = pSub->pEList;
      x.pCList = findLeftmostExprlist(pSub);
      substSelect(&x,pParent,0);
    }

    // The flattened query is a compound if either the inner or the
    //outer query is a compound.
    pParent->selFlags |= pSub->selFlags & SF_Compound;
    //assert( (pSub->selFlags & SF_Distinct)==0 );  //restriction (17b)

    //SELECT ... FROM (SELECT ... LIMIT a OFFSET b) LIMIT x OFFSET y;

    //One is tempted to try to add a and b to combine the limits.  But this
    //does not work if either limit is negative.
    if (pSub->pLimit) {
      pParent->pLimit = pSub->pLimit;
      pSub->pLimit = 0;
    }

    // Recompute the SrcItem.colUsed masks for the flattened
    //tables.
    for (i = 0; i < nSubSrc; i++) {
      recomputeColumnsUsed(pParent,&pSrc->a[i + iFrom]);
    }
  }

  // Finally, delete what is left of the subquery and return success.
  sqlite3AggInfoPersistWalkerInit(&w,pParse);
  sqlite3WalkSelect(&w,pSub1);
  sqlite3SelectDelete(db,pSub1);

  return 1;
}

//Add a new entry to the pConst object, if appropriate.
//   *   Do not add if pValue is not constant.  (This is enforced by
//       the caller)
//   *   Do not add duplicate pColumn entries
//   *   Do not add if pValue has an affinity
//   *   Do not add if the comparison uses a collating sequence other
//       than binary.
//   *   Do not add if pValue is a function that might return a subtype
//The caller guarantees the pColumn is a column.
U0 constInsert(CWhereConst *pConst, CExpr *pColumn, CExpr *pValue, CExpr *pExpr)
{
  I64 i;
  //assert( pColumn->op==TK_COLUMN );
  //assert( sqlite3ExprIsConstant(pConst->pParse, pValue) );
  if ((pColumn->flags & 32) != 0) {
    return;
  }
  if (sqlite3ExprAffinity(pValue) != 0) {
    return;
  }
  if (!sqlite3IsBinary(sqlite3ExprCompareCollSeq(pConst->pParse,pExpr))) {
    return;
  }
  if (sqlite3ExprCanReturnSubtype(pConst->pParse,pValue)) {
    return;
  }

  // 2018-10-25 ticket [cf5ed20f]
  //Make sure the same pColumn is not inserted more than once
  for (i = 0; i < pConst->nConst; i++) {
    CExpr *pE2 = pConst->apExpr[i*2];
    //assert( pE2->op==TK_COLUMN );
    if (pE2->iTable == pColumn->iTable && pE2->iColumn == pColumn->iColumn) {
      return;  //Already present.  Return without doing anything.
    }
  }
  //assert( SQLITE_AFF_NONE<SQLITE_AFF_BLOB );
  if (sqlite3ExprAffinity(pColumn) <= SQLITE_AFF_BLOB) {
    pConst->bHasAffBlob = 1;
  }

  pConst->nConst++;
  pConst->apExpr = sqlite3DbReallocOrFree(pConst->pParse->db,pConst->apExpr,
      pConst->nConst*2*sizeof(U8 *));
  if (pConst->apExpr == 0) {
    pConst->nConst = 0;
  } else {
    pConst->apExpr[pConst->nConst*2 - 2] = pColumn;
    pConst->apExpr[pConst->nConst*2 - 1] = pValue;
  }
}

//Find all terms of COLUMN=VALUE or VALUE=COLUMN in pExpr where VALUE
//is a constant expression and where the term must be true because it
//is part of the AND-connected terms of the expression.  For each term
//found, add it to the pConst structure.
U0 findConstInWhere(CWhereConst *pConst, CExpr *pExpr)
{
  CExpr *pRight;
  CExpr *pLeft;
  if (pExpr == 0) {
    return;
  }
  if ((pExpr->flags & pConst->mExcludeOn) != 0) {
    return;
  }
  if (pExpr->op == SQTK_AND) {
    findConstInWhere(pConst,pExpr->pRight);
    findConstInWhere(pConst,pExpr->pLeft);
    return;
  }
  if (pExpr->op != SQTK_EQ) {
    return;
  }
  pRight = pExpr->pRight;
  pLeft = pExpr->pLeft;
  //assert( pRight!=0 );
  //assert( pLeft!=0 );
  if (pRight->op == SQTK_COLUMN && sqlite3ExprIsConstant(pConst->pParse,pLeft)) {
    constInsert(pConst,pRight,pLeft,pExpr);
  }
  if (pLeft->op == SQTK_COLUMN && sqlite3ExprIsConstant(pConst->pParse,pRight)) {
    constInsert(pConst,pLeft,pRight,pExpr);
  }
}

//This is a helper function for Walker callback propagateConstantExprRewrite().
//Argument pExpr is a candidate expression to be replaced by a value. If
//pExpr is equivalent to one of the columns named in pWalker->u.pConst,
//then overwrite it with the corresponding value. Except, do not do so
//if argument bIgnoreAffBlob is non-zero and the affinity of pExpr
//is SQLITE_AFF_BLOB.
I32 propagateConstantExprRewriteOne(CWhereConst *pConst, CExpr *pExpr, I32 bIgnoreAffBlob)
{
  I64 i;
  if (pConst->pOomFault[0]) {
    return WRC_Prune;
  }
  if (pExpr->op != SQTK_COLUMN) {
    return WRC_Continue;
  }
  if ((pExpr->flags & (32 | pConst->mExcludeOn)) != 0) {
    return WRC_Continue;
  }
  for (i = 0; i < pConst->nConst; i++) {
    CExpr *pColumn = pConst->apExpr[i*2];
    if (pColumn == pExpr) {
      continue;
    }
    if (pColumn->iTable != pExpr->iTable) {
      continue;
    }
    if (pColumn->iColumn != pExpr->iColumn) {
      continue;
    }
    //assert( SQLITE_AFF_NONE<SQLITE_AFF_BLOB );
    if (bIgnoreAffBlob && sqlite3ExprAffinity(pColumn) <= SQLITE_AFF_BLOB) {
      break;
    }
    // A match is found.  Add the EP_FixedCol property
    pConst->nChng++;
    pExpr->flags &= 0xFF7FFFFF;
    pExpr->flags |= 32;
    //assert( pExpr->pLeft==0 );
    pExpr->pLeft = sqlite3ExprDup(pConst->pParse->db,pConst->apExpr[i*2 + 1],0);
    if (pConst->pParse->db->mallocFailed) {
      return WRC_Prune;
    }
    break;
  }
  return WRC_Prune;
}

//This is a Walker expression callback. pExpr is a node from the WHERE
//clause of a SELECT statement. This function examines pExpr to see if
//any substitutions based on the contents of pWalker->u.pConst should
//be made to pExpr or its immediate children.
//A substitution is made if:
//  + pExpr is a column with an affinity other than BLOB that matches
//    one of the columns in pWalker->u.pConst, or
//  + pExpr is a binary comparison operator (=, <=, >=, <, >) that
//    uses an affinity other than TEXT and one of its immediate
//    children is a column that matches one of the columns in
//    pWalker->u.pConst.
I32 propagateConstantExprRewrite(CWalker *pWalker, CExpr *pExpr)
{
  CWhereConst *pConst = pWalker->u.pConst;
  //assert( TK_GT==TK_EQ+1 );
  //assert( TK_LE==TK_EQ+2 );
  //assert( TK_LT==TK_EQ+3 );
  //assert( TK_GE==TK_EQ+4 );
  if (pConst->bHasAffBlob) {
    if ((pExpr->op >= SQTK_EQ && pExpr->op <= SQTK_GE) || pExpr->op == SQTK_IS) {
      if (sqlite3ExprAffinity(pExpr->pRight) != SQLITE_AFF_TEXT) {
        propagateConstantExprRewriteOne(pConst,pExpr->pLeft,0);
      }
      if (sqlite3ExprAffinity(pExpr->pLeft) != SQLITE_AFF_TEXT) {
        propagateConstantExprRewriteOne(pConst,pExpr->pRight,0);
      }
    }
  }
  return propagateConstantExprRewriteOne(pConst,pExpr,pConst->bHasAffBlob);
}

//The WHERE-clause constant propagation optimization.
//If the WHERE clause contains terms of the form COLUMN=CONSTANT or
//CONSTANT=COLUMN that are top-level AND-connected terms that are not
//part of a ON clause from an OUTER JOIN, then throughout the query
//replace all other occurrences of COLUMN with CONSTANT.
//For example, the query:
//     SELECT * FROM t1, t2, t3 WHERE t1.a=39 AND t2.b=t1.a AND t3.c=t2.b
//Is transformed into
//     SELECT * FROM t1, t2, t3 WHERE t1.a=39 AND t2.b=39 AND t3.c=39
//Return true if any transformations where made and false if not.
//Implementation note:  Constant propagation is tricky due to affinity
//and collating sequence interactions.  Consider this example:
//   CREATE TABLE t1(a INT,b TEXT);
//   INSERT INTO t1 VALUES(123,'0123');
//   SELECT * FROM t1 WHERE a=123 AND b=a;
//   SELECT * FROM t1 WHERE a=123 AND b=123;
//The two SELECT statements above should return different answers.  b=a
//is always true because the comparison uses numeric affinity, but b=123
//is false because it uses text affinity and '0123' is not the same as '123'.
//To work around this, the expression tree is not actually changed from
//"b=a" to "b=123" but rather the "a" in "b=a" is tagged with EP_FixedCol
//and the "123" value is hung off of the pLeft pointer.  Code generator
//routines know to generate the constant "123" instead of looking up the
//column value.  Also, to avoid collation problems, this optimization is
//only attempted if the "a=123" term uses the default BINARY collation.
//2021-05-25 forum post 6a06202608: Another troublesome case is...
//   CREATE TABLE t1(x);
//   INSERT INTO t1 VALUES(10.0);
//   SELECT 1 FROM t1 WHERE x=10 AND x LIKE 10;
//The query should return no rows, because the t1.x value is '10.0' not '10'
//and '10.0' is not LIKE '10'.  But if we are not careful, the first WHERE
//term "x=10" will cause the second WHERE term to become "10 LIKE 10",
//resulting in a false positive.  To avoid this, constant propagation for
//columns with BLOB affinity is only allowed if the constant is used with
//operators ==, <=, <, >=, >, or IS in a way that will cause the correct
//type conversions to occur.  See logic associated with the bHasAffBlob flag
//for details.
I32 propagateConstants(CParse *pParse, CSelect *p)
{
  CWhereConst x;
  CWalker w;
  I64 nChng = 0;
  x.pParse = pParse;
  x.pOomFault = &pParse->db->mallocFailed;
  do {
    x.nConst = 0;
    x.nChng = 0;
    x.apExpr = 0;
    x.bHasAffBlob = 0;
    if (p->pSrc != 0 && p->pSrc->nSrc > 0 && (p->pSrc->a[0].fg.jointype & JT_LTORJ) != 0) {
      // Do not propagate constants on any ON clause if there is a
      //RIGHT JOIN anywhere in the query
      x.mExcludeOn = EP_InnerON | EP_OuterON;
    } else {
      // Do not propagate constants through the ON clause of a LEFT JOIN
      x.mExcludeOn = EP_OuterON;
    }
    findConstInWhere(&x,p->pWhere);
    if (x.nConst) {
      MemSet(&w,0,sizeof(CWalker));
      w.pParse = pParse;
      w.xExprCallback = &propagateConstantExprRewrite;
      w.xSelectCallback = &sqlite3SelectWalkNoop;
      w.xSelectCallback2 = 0;
      w.walkerDepth = 0;
      w.u.pConst = &x;
      sqlite3WalkExpr(&w,p->pWhere);
      sqlite3DbFree(x.pParse->db,x.apExpr);
      nChng += x.nChng;
    }
  } while (x.nChng);
  return nChng;
}

//This function is called to determine whether or not it is safe to
//push WHERE clause expression pExpr down to FROM clause sub-query
//pSubq, which contains at least one window function. Return 1
//if it is safe and the expression should be pushed down, or 0
//otherwise.
//It is only safe to push the expression down if it consists only
//of constants and copies of expressions that appear in the PARTITION
//BY clause of all window function used by the sub-query. It is safe
//to filter out entire partitions, but not rows within partitions, as
//this may change the results of the window functions.
//At the time this function is called it is guaranteed that
//  * the sub-query uses only one distinct window frame, and
//  * that the window frame has a PARTITION BY clause.
I32 pushDownWindowCheck(CParse *pParse, CSelect *pSubq, CExpr *pExpr)
{
  //assert( pSubq->pWin->pPartition );
  //assert( (pSubq->selFlags & SF_MultiPart)==0 );
  //assert( pSubq->pPrior==0 );
  return sqlite3ExprIsConstantOrGroupBy(pParse,pExpr,pSubq->pWin->pPartition);
}

//pSrc is a subquery in the FROM clause that uses DISTINCT or a compound
//operator other than UNION ALL.  Those operations discard rows that are
//equal to another row, even though the rows may be distinguishable.
//For example, 1 and 1.0 are equal but typeof() tells them apart.  Return
//true if the WHERE clause term pWhere gives the same answer for every
//member of a set of equal rows, and is therefore safe to push down into
//the subquery.  Return false if it might not be.
//This is the same test as for moving a HAVING term to the WHERE clause,
//with every column of the subquery playing the role of a GROUP BY term.
//See sqlite3ExprIsConstantOrGroupBy().
I32 pushDownIsEqualityInvariant(CParse *pParse, CExpr *pWhere, CSrcItem *pSrc)
{
  Csqlite3 *db = pParse->db;
  CExprList *pList = 0;
  CTable *pTab = pSrc->pSTab;
  I64 i;
  I64 rc;
  //assert( pTab->nCol>0 );
  for (i = 0; i < pTab->nCol; i++) {
    CExpr *pCol = sqlite3ExprAlloc(db,SQTK_COLUMN,0,0);
    if (pCol == 0) {
      break;
    }
    pCol->iTable = pSrc->iCursor;
    pCol->iColumn = SqI16(i);
    pCol->y.pTab = pTab;
    pList = sqlite3ExprListAppend(pParse,pList,pCol);
  }
  //assert( pList!=0 || db->mallocFailed );
  if (db->mallocFailed) {
    sqlite3ExprListDelete(db,pList);
    return 0;
  }
  rc = sqlite3ExprIsConstantOrGroupBy(pParse,pWhere,pList);
  sqlite3ExprListDelete(db,pList);
  return rc;
}

//Make copies of relevant WHERE clause terms of the outer query into
//the WHERE clause of subquery.  Example:
//   SELECT * FROM (SELECT a AS x, c-d AS y FROM t1) WHERE x=5 AND y=10;
//Transformed into:
//   SELECT * FROM (SELECT a AS x, c-d AS y FROM t1 WHERE a=5 AND c-d=10)
//    WHERE x=5 AND y=10;
//The hope is that the terms added to the inner query will make it more
//efficient.
//NAME AMBIGUITY
//This optimization is called the "WHERE-clause push-down optimization"
//or sometimes the "predicate push-down optimization".
//Do not confuse this optimization with another unrelated optimization
//with a similar name:  The "MySQL push-down optimization" causes WHERE
//clause terms that can be evaluated using only the index and without
//reference to the table are run first, so that if they are false,
//unnecessary table seeks are avoided.
//RULES
//Do not attempt this optimization if:
//  (1) (** This restriction was removed on 2017-09-29.  We used to
//          disallow this optimization for aggregate subqueries, but now
//          it is allowed by putting the extra terms on the HAVING clause.
//          The added HAVING clause is pointless if the subquery lacks
//          a GROUP BY clause.  But such a HAVING clause is also harmless
//          so there does not appear to be any reason to add extra logic
//          to suppress it. **)
//  (2) The inner query is the recursive part of a common table expression.
//  (3) The inner query has a LIMIT clause (since the changes to the WHERE
//      clause would change the meaning of the LIMIT).
//  (4) The inner query is the right operand of a LEFT JOIN and the
//      expression to be pushed down does not come from the ON clause
//      on that LEFT JOIN.
//  (5) The WHERE clause expression originates in the ON or USING clause
//      of a LEFT JOIN where iCursor is not the right-hand table of that
//      left join.  An example:
//          SELECT *
//          FROM (SELECT 1 AS a1 UNION ALL SELECT 2) AS aa
//          JOIN (SELECT 1 AS b2 UNION ALL SELECT 2) AS bb ON (a1=b2)
//          LEFT JOIN (SELECT 8 AS c3 UNION ALL SELECT 9) AS cc ON (b2=2);
//      The correct answer is three rows:  (1,1,NULL),(2,2,8),(2,2,9).
//      But if the (b2=2) term were to be pushed down into the bb subquery,
//      then the (1,1,NULL) row would be suppressed.
//  (6) Window functions make things tricky as changes to the WHERE clause
//      of the inner query could change the window over which window
//      functions are calculated. Therefore, do not attempt the optimization
//      if:
//    (6a) The inner query uses multiple incompatible window partitions.
//    (6b) The inner query is a compound and uses window-functions.
//    (6c) The WHERE clause does not consist entirely of constants and
//         copies of expressions found in the PARTITION BY clause of
//         all window-functions used by the sub-query. It is safe to
//         filter out entire partitions, as this does not change the
//         window over which any window-function is calculated.
//  (7) The inner query is a Common Table Expression (CTE) that should
//      be materialized.  (This restriction is implemented in the calling
//      routine.)
//  (8) If the subquery is a compound that uses UNION, INTERSECT,
//      or EXCEPT, then all of the result set columns for all arms of
//      the compound must use the BINARY collating sequence.
//  (9) All three of the following are true:
//      (9a) The WHERE clause expression originates in the ON or USING clause
//           of a join (either an INNER or an OUTER join), and
//      (9b) The subquery is to the right of the ON/USING clause
//      (9c) There is a RIGHT JOIN (or FULL JOIN) in between the ON/USING
//           clause and the subquery.
//      Without this restriction, the WHERE-clause push-down optimization
//      might move the ON/USING filter expression from the left side of a
//      RIGHT JOIN over to the right side, which leads to incorrect answers.
//      See also restriction (6) in sqlite3ExprIsSingleTableConstraint().
// (10) The inner query is not the right-hand table of a RIGHT JOIN.
// (11) The subquery is not a VALUES clause
// (12) The WHERE clause is not "rowid ISNULL" or the equivalent.  This
//      case only comes up if SQLite is compiled using
//      SQLITE_ALLOW_ROWID_IN_VIEW.
// (13) If the subquery uses DISTINCT, or is a compound that uses UNION,
//      INTERSECT, or EXCEPT, then the WHERE clause term may refer to the
//      result columns of the subquery only as operands of comparison and
//      logical operators.  Those operations discard rows that are equal
//      but not identical, such as 1 and 1.0.  A term like typeof(x)='integer'
//      can be true for one of two equal rows and false for the other, so
//      applying it before the rows are discarded can change the result.
//      For EXCEPT and INTERSECT it can even add or remove rows from the
//      answer.  See pushDownIsEqualityInvariant().
//Return 0 if no changes are made and non-zero if one or more WHERE clause
//terms are duplicated into the subquery.
I32 pushDownWhereTerms(CParse *pParse, CSelect *pSubq, CExpr *pWhere, CSrcList *pSrcList, I32 iSrc)
{
  CExpr *pNew;
  CSrcItem *pSrc;  //The subquery FROM term into which WHERE is pushed
  I64 nChng = 0;
  I64 bCollapse = 0;  //Subquery discards rows that are equal
  pSrc = &pSrcList->a[iSrc];
  if (pWhere == 0) {
    return 0;
  }
  if (pSubq->selFlags & (SF_Recursive | SF_MultiPart)) {
    return 0;  //restrictions (2) and (11)
  }
  if (pSrc->fg.jointype & (JT_LTORJ | JT_RIGHT)) {
    return 0;  //restrictions (10)
  }

  if (pSubq->pPrior) {
    CSelect *pSel;
    I64 notUnionAll = 0;
    for (pSel = pSubq; pSel; pSel = pSel->pPrior) {
      I64 op = pSel->op;
      if (pSel->selFlags & SF_Distinct) {
        bCollapse = 1;
      }
      //assert( op==TK_ALL || op==TK_SELECT
      //           || op==TK_UNION || op==TK_INTERSECT || op==TK_EXCEPT );
      if (op != SQTK_ALL && op != SQTK_SELECT) {
        notUnionAll = 1;
        bCollapse = 1;
      }
      if (pSel->pWin) {
        return 0;
      }  //restriction (6b)
    }
    if (notUnionAll) {
      // If any of the compound arms are connected using UNION, INTERSECT,
      //or EXCEPT, then we must ensure that none of the columns use a
      //non-BINARY collating sequence.
      for (pSel = pSubq; pSel; pSel = pSel->pPrior) {
        I64 ii;
        CExprList *pList = pSel->pEList;
        //assert( pList!=0 );
        for (ii = 0; ii < pList->nExpr; ii++) {
          CCollSeq *pColl = sqlite3ExprCollSeq(pParse,pList->a[ii].pExpr);
          if (!sqlite3IsBinary(pColl)) {
            return 0;  //Restriction (8)
          }
        }
      }
    }
  } else {
    if (pSubq->pWin && pSubq->pWin->pPartition == 0) {
      return 0;
    }
    if (pSubq->selFlags & SF_Distinct) {
      bCollapse = 1;
    }
  }

  if (pSubq->pLimit != 0) {
    return 0;  //restriction (3)
  }
  while (pWhere->op == SQTK_AND) {
    nChng += pushDownWhereTerms(pParse,pSubq,pWhere->pRight,pSrcList,iSrc);
    pWhere = pWhere->pLeft;
  }

  if (sqlite3ExprIsSingleTableConstraint(pWhere,pSrcList,iSrc,1)) {
    if (bCollapse && !pushDownIsEqualityInvariant(pParse,pWhere,pSrc)) {
      return nChng;  //restriction (13)
    }
    nChng++;
    pSubq->selFlags |= SF_PushDown;
    while (pSubq) {
      CSubstContext x;
      pNew = sqlite3ExprDup(pParse->db,pWhere,0);
      unsetJoinExpr(pNew,-1,1);
      x.pParse = pParse;
      x.iTable = pSrc->iCursor;
      x.iNewTable = pSrc->iCursor;
      x.isOuterJoin = 0;
      x.nSelDepth = 0;
      x.pEList = pSubq->pEList;
      x.pCList = findLeftmostExprlist(pSubq);
      pNew = substExpr(&x,pNew);
      //assert( pNew!=0 || pParse->nErr!=0 );
      if (pParse->nErr == 0 && pNew->op == SQTK_IN && (pNew->flags & 4096) != 0) {
        //assert( pNew->x.pSelect!=0 );
        pNew->x.pSelect->selFlags |= SF_ClonedRhsIn;
        //assert( pWhere!=0 );
        //assert( pWhere->op==TK_IN );
        //assert( ExprUseXSelect(pWhere) );
        //assert( pWhere->x.pSelect!=0 );
        pWhere->x.pSelect->selFlags |= SF_ClonedRhsIn;
      }
      if (pSubq->pWin && 0 == pushDownWindowCheck(pParse,pSubq,pNew)) {
        // Restriction 6c has prevented push-down in this case
        sqlite3ExprDelete(pParse->db,pNew);
        nChng--;
        break;
      }
      if (pSubq->selFlags & SF_Aggregate) {
        pSubq->pHaving = sqlite3ExprAnd(pParse,pSubq->pHaving,pNew);
      } else {
        pSubq->pWhere = sqlite3ExprAnd(pParse,pSubq->pWhere,pNew);
      }
      pSubq = pSubq->pPrior;
    }
  }
  return nChng;
}

//Check to see if a subquery contains result-set columns that are
//never used.  If it does, change the value of those result-set columns
//to NULL so that they do not cause unnecessary work to compute.
//Return the number of column that were changed to NULL.
I32 disableUnusedSubqueryResultColumns(CSrcItem *pItem)
{
  I64 sq_t1;
  U64 sq_t2;
  I64 nCol;
  CSelect *pSub;  //The subquery to be simplified
  CSelect *pX;  //For looping over compound elements of pSub
  CTable *pTab;  //The table that describes the subquery
  I64 j;  //Column number
  I64 nChng = 0;  //Number of columns converted to NULL
  U64 colUsed;  //Columns that may not be NULLed out

  //assert( pItem!=0 );
  if (pItem->fg.isCorrelated || pItem->fg.isCte) {
    return 0;
  }
  //assert( pItem->pSTab!=0 );
  pTab = pItem->pSTab;
  //assert( pItem->fg.isSubquery );
  pSub = pItem->u4.pSubq->pSelect;
  //assert( pSub->pEList->nExpr==pTab->nCol );
  for (pX = pSub; pX; pX = pX->pPrior) {
    if ((pX->selFlags & (SF_Distinct | SF_Aggregate)) != 0) {
      return 0;
    }
    if (pX->pPrior && pX->op != SQTK_ALL) {
      // This optimization does not work for compound subqueries that
      //use UNION, INTERSECT, or EXCEPT.  Only UNION ALL is allowed.
      return 0;
    }
    if (pX->pWin) {
      // This optimization does not work for subqueries that use window
      //functions.
      return 0;
    }
  }
  colUsed = pItem->colUsed;
  if (pSub->pOrderBy) {
    CExprList *pList = pSub->pOrderBy;
    for (j = 0; j < pList->nExpr; j++) {
      U16 noreg iCol = pList->a[j].u.x.iOrderByCol;
      if (iCol > 0) {
        iCol--;
        if ((iCol | 0) >= SqI32(8*8)) {
          sq_t1 = SqI32(8*8) - 1;
        } else {
          sq_t1 = iCol;
        }
        colUsed |= 1 << sq_t1;
      }
    }
  }
  nCol = pTab->nCol;
  for (j = 0; j < nCol; j++) {
    U64 m;
    if (j < SqI32(8*8) - 1) {
      sq_t2 = 1 << j;
    } else {
      sq_t2 = 1 << (SqI32(8*8) - 1);
    }
    m = sq_t2;
    if ((m & colUsed) != 0) {
      continue;
    }
    for (pX = pSub; pX; pX = pX->pPrior) {
      CExpr *pY = pX->pEList->a[j].pExpr;
      if (pY->op == SQTK_NULL) {
        continue;
      }
      pY->op = SQTK_NULL;
      pY->flags &= ~(8192 | 524288) & 0xFFFFFFFF;
      nChng++;
    }
  }
  if (nChng) {
    // If there were any changes, mark the SELECT as modified. This is
    //to let isSelfJoinView() know not to allow another reference to this
    //view to use the existing materialization.
    pSub->selFlags |= SF_PushDown;
  }
  return nChng;
}

//The pFunc is the only aggregate function in the query.  Check to see
//if the query is a candidate for the min/max optimization.
//If the query is a candidate for the min/max optimization, then set
//*ppMinMax to be an ORDER BY clause to be used for the optimization
//and return either WHERE_ORDERBY_MIN or WHERE_ORDERBY_MAX depending on
//whether pFunc is a min() or max() function.
//If the query is not a candidate for the min/max optimization, return
//WHERE_ORDERBY_NORMAL (which must be zero).
//This routine must be called after aggregate functions have been
//located but before their arguments have been subjected to aggregate
//analysis.
U8 minMaxQuery(Csqlite3 *db, CExpr *pFunc, CExprList **ppMinMax)
{
  I64 eRet = WHERE_ORDERBY_NORMAL;  //Return value
  CExprList *pEList;  //Arguments to agg function
  U8 *zFunc;  //Name of aggregate function pFunc
  CExprList *pOrderBy;
  I64 sortFlags = 0;

  //assert( *ppMinMax==0 );
  //assert( pFunc->op==TK_AGG_FUNCTION );
  //assert( !IsWindowFunc(pFunc) );
  //assert( ExprUseXList(pFunc) );
  pEList = pFunc->x.pList;
  if (pEList == 0 || pEList->nExpr != 1 || (pFunc->flags & 0x1000000) != 0 ||
      (db->dbOptFlags & (1 << (17 - 1))) != 0) {
    return eRet & 0xFF;
  }
  //assert( !ExprHasProperty(pFunc, EP_IntValue) );
  zFunc = pFunc->u.zToken;
  if (sqlite3StrICmp(zFunc,"min") == 0) {
    eRet = WHERE_ORDERBY_MIN;
    if (sqlite3ExprCanBeNull(pEList->a[0].pExpr)) {
      sortFlags = KEYINFO_ORDER_BIGNULL;
    }
  } else if (sqlite3StrICmp(zFunc,"max") == 0) {
    eRet = WHERE_ORDERBY_MAX;
    sortFlags = KEYINFO_ORDER_DESC;
  } else {
    return eRet & 0xFF;
  }
  *ppMinMax = pOrderBy = sqlite3ExprListDup(db,pEList,0);
  //assert( pOrderBy!=0 || db->mallocFailed );
  if (pOrderBy) {
    pOrderBy->a[0].fg.sortFlags = sortFlags;
  }
  return eRet & 0xFF;
}

//The select statement passed as the first argument is an aggregate query.
//The second argument is the associated aggregate-info object. This
//function tests if the SELECT is of the form:
//  SELECT count(*) FROM <tbl>
//where table is a database table, not a sub-select or view. If the query
//does match this pattern, then a pointer to the Table object representing
//<tbl> is returned. Otherwise, NULL is returned.
//This routine checks to see if it is safe to use the count optimization.
//A correct answer is still obtained (though perhaps more slowly) if
//this routine returns NULL when it could have returned a table pointer.
//But returning the pointer when NULL should have been returned can
//result in incorrect answers and/or crashes.  So, when in doubt, return NULL.
CTable *isSimpleCount(CSelect *p, CAggInfo *pAggInfo)
{
  CTable *pTab;
  CExpr *pExpr;

  //assert( !p->pGroupBy );

  if (p->pWhere || p->pEList->nExpr != 1 || p->pSrc->nSrc != 1 || p->pSrc->a[0].fg.isSubquery ||
      pAggInfo->nFunc != 1 || p->pHaving) {
    return 0;
  }
  pTab = p->pSrc->a[0].pSTab;
  //assert( pTab!=0 );
  //assert( !IsView(pTab) );
  if (!(pTab->eTabType == 0)) {
    return 0;
  }
  pExpr = p->pEList->a[0].pExpr;
  //assert( pExpr!=0 );
  if (pExpr->op != SQTK_AGG_FUNCTION) {
    return 0;
  }
  if (pExpr->pAggInfo != pAggInfo) {
    return 0;
  }
  if ((pAggInfo->aFunc[0].pFunc->funcFlags & SQLITE_FUNC_COUNT) == 0) {
    return 0;
  }
  //assert( pAggInfo->aFunc[0].pFExpr==pExpr );
  if ((pExpr->flags & (4 | 0x1000000)) != 0) {
    return 0;
  }

  return pTab;
}

//If the source-list item passed as an argument was augmented with an
//INDEXED BY clause, then try to locate the specified index. If there
//was such a clause and the named index cannot be found, return
//SQLITE_ERROR and leave an error in pParse. Otherwise, populate
//pFrom->pIndex and return SQLITE_OK.
I32 sqlite3IndexedByLookup(CParse *pParse, CSrcItem *pFrom)
{
  CTable *pTab = pFrom->pSTab;
  U8 *zIndexedBy = pFrom->u1.zIndexedBy;
  CIndex *pIdx;
  //assert( pTab!=0 );
  //assert( pFrom->fg.isIndexedBy!=0 );

  for (pIdx = pTab->pIndex; pIdx && sqlite3StrICmp(pIdx->zName,zIndexedBy); pIdx = pIdx->pNext) {
  }
  if (!pIdx) {
    sqlite3ErrorMsg(pParse,"no such index: %s",zIndexedBy,0);
    pParse->checkSchema = 1;
    return SQLITE_ERROR;
  }
  //assert( pFrom->fg.isCte==0 );
  pFrom->u2.pIBIndex = pIdx;
  return SQLITE_OK;
}

//Detect compound SELECT statements that use an ORDER BY clause with
//an alternative collating sequence.
//   SELECT ... FROM t1 EXCEPT SELECT ... FROM t2 ORDER BY .. COLLATE ...
//These are rewritten as a subquery:
//   SELECT * FROM (SELECT ... FROM t1 EXCEPT SELECT ... FROM t2)
//    ORDER BY ... COLLATE ...
//This transformation is necessary because the multiSelectByMerge() routine
//above that generates the code for a compound SELECT with an ORDER BY clause
//uses a merge algorithm that requires the same collating sequence on the
//result columns as on the ORDER BY clause.  See ticket
//http://sqlite.org/src/info/6709574d2a
//This transformation is only needed for EXCEPT, INTERSECT, and UNION.
//The UNION ALL operator works fine with multiSelectByMerge() even when
//there are COLLATE terms in the ORDER BY.
I32 convertCompoundSelectToSubquery(CWalker *pWalker, CSelect *p)
{
  I64 i;
  CSelect *pNew;
  CSelect *pX;
  Csqlite3 *db;
  CExprList_item *a;
  CSrcList *pNewSrc;
  CParse *pParse;
  CToken dummy;

  if (p->pPrior == 0) {
    return WRC_Continue;
  }
  if (p->pOrderBy == 0) {
    return WRC_Continue;
  }
  if (p->selFlags & SF_Recursive) {
    return WRC_Continue;
  }
  for (pX = p; pX && (pX->op == SQTK_ALL || pX->op == SQTK_SELECT); pX = pX->pPrior) {
  }
  if (pX == 0) {
    return WRC_Continue;
  }
  a = p->pOrderBy->a;
  // If iOrderByCol is already non-zero, then it has already been matched
  //to a result column of the SELECT statement. This occurs when the
  //SELECT is rewritten for window-functions processing and then passed
  //to sqlite3SelectPrep() and similar a second time. The rewriting done
  //by this function is not required in this case.
  if (a[0].u.x.iOrderByCol) {
    return WRC_Continue;
  }
  for (i = p->pOrderBy->nExpr - 1; i >= 0; i--) {
    if (a[i].pExpr->flags & EP_Collate) {
      break;
    }
  }
  if (i < 0) {
    return WRC_Continue;
  }

  // If we reach this point, that means the transformation is required.

  pParse = pWalker->pParse;
  db = pParse->db;
  pNew = sqlite3DbMallocZero(db,sizeof(CSelect));
  if (pNew == 0) {
    return WRC_Abort;
  }
  MemSet(&dummy,0,sizeof(CToken));
  pNewSrc = sqlite3SrcListAppendFromTerm(pParse,0,0,0,&dummy,pNew,0);
  //assert( pNewSrc!=0 || pParse->nErr );
  if (pParse->nErr) {
    sqlite3SrcListDelete(db,pNewSrc);
    return WRC_Abort;
  }
  MemCpy(pNew,p,sizeof(CSelect));
  p->pSrc = pNewSrc;
  p->pEList = sqlite3ExprListAppend(pParse,0,sqlite3Expr(db,SQTK_ASTERISK,0));
  p->op = SQTK_SELECT;
  p->pWhere = 0;
  p->pGroupBy = 0;
  p->pHaving = 0;
  pNew->pOrderBy = 0;
  p->pPrior = 0;
  p->pNext = 0;
  p->pWith = 0;
  p->pWinDefn = 0;
  p->selFlags &= ~(SF_Compound | SF_Distinct) & 0xFFFFFFFF;
  //assert( (p->selFlags & SF_Converted)==0 );
  p->selFlags |= SF_Converted;
  //assert( pNew->pPrior!=0 );
  pNew->pPrior->pNext = pNew;
  pNew->pLimit = 0;
  return WRC_Continue;
}

//Check to see if the FROM clause term pFrom has table-valued function
//arguments.  If it does, leave an error message in pParse and return
//non-zero, since pFrom is not allowed to be a table-valued function.
I32 cannotBeFunction(CParse *pParse, CSrcItem *pFrom)
{
  if (pFrom->fg.isTabFunc) {
    sqlite3ErrorMsg(pParse,"'%s' is not a function",pFrom->zName);
    return 1;
  }
  return 0;
}

//Argument pWith (which may be NULL) points to a linked list of nested
//WITH contexts, from inner to outermost. If the table identified by
//FROM clause element pItem is really a common-table-expression (CTE)
//then return a pointer to the CTE definition for that table. Otherwise
//return NULL.
//If a non-NULL value is returned, set *ppContext to point to the With
//object that the returned CTE belongs to.
CCte *searchWith(CWith *pWith, CSrcItem *pItem, CWith **ppContext)
{
  U8 *zName = pItem->zName;
  CWith *p;
  //assert( pItem->fg.fixedSchema || pItem->u4.zDatabase==0 );
  //assert( zName!=0 );
  for (p = pWith; p; p = p->pOuter) {
    I64 i;
    for (i = 0; i < p->nCte; i++) {
      if (sqlite3StrICmp(zName,p->a[i].zName) == 0) {
        *ppContext = p;
        return &p->a[i];
      }
    }
    if (p->bView) {
      break;
    }
  }
  return 0;
}

// The code generator maintains a stack of active WITH clauses
//with the inner-most WITH clause being at the top of the stack.
//This routine pushes the WITH clause passed as the second argument
//onto the top of the stack. If argument bFree is true, then this
//WITH clause will never be popped from the stack but should instead
//be freed along with the Parse object. In other cases, when
//bFree==0, the With object will be freed along with the SELECT
//statement with which it is associated.
//This routine returns a copy of pWith.  Or, if bFree is true and
//the pWith object is destroyed immediately due to an OOM condition,
//then this routine return NULL.
//If bFree is true, do not continue to use the pWith pointer after
//calling this routine,  Instead, use only the return value.
CWith *sqlite3WithPush(CParse *pParse, CWith *pWith, U8 bFree)
{
  if (pWith) {
    if (bFree) {
      pWith = sqlite3ParserAddCleanup(pParse,&sqlite3WithDeleteGeneric,pWith)(CWith *);
      if (pWith == 0) {
        return 0;
      }
    }
    if (pParse->nErr == 0) {
      //assert( pParse->pWith!=pWith );
      pWith->pOuter = pParse->pWith;
      pParse->pWith = pWith;
    }
  }
  return pWith;
}

//This function checks to see if argument pFrom refers to a CTE declared by
//a WITH clause on the stack currently maintained by the parser (on the
//pParse->pWith linked list).  And if currently processing a CTE expression,
//it also checks to see if the reference is a recursive reference to the CTE.
//If pFrom matches a CTE, pFrom->pSTab and other fields are populated
//accordingly.
//Return 0 if no match is found.
//Return 1 if a match is found.
//Return 2 if an error condition is detected.
I32 resolveFromTermToCte(CParse *pParse, CWalker *pWalker, CSrcItem *pFrom)
{
  I64 sq_t1;
  CCte *pCte;  //Matched CTE (or NULL if no match)
  CWith *pWith;  //The matching WITH

  //assert( pFrom->pSTab==0 );
  if (pParse->pWith == 0) {
    // There are no WITH clauses in the stack.  No match is possible
    return 0;
  }
  if (pParse->nErr) {
    // Prior errors might have left pParse->pWith in a goofy state, so
    //go no further.
    return 0;
  }
  //assert( pFrom->fg.hadSchema==0 || pFrom->fg.notCte!=0 );
  if (pFrom->fg.fixedSchema == 0 && pFrom->u4.zDatabase != 0) {
    // The FROM term contains a schema qualifier (ex: main.t1) and so
    //it cannot possibly be a CTE reference.
    return 0;
  }
  if (pFrom->fg.notCte) {
    // The FROM term is specifically excluded from matching a CTE.
    //  (1)  It is part of a trigger that used to have zDatabase but had
    //       zDatabase removed by sqlite3FixTriggerStep().
    //  (2)  This is the first term in the FROM clause of an UPDATE.
    return 0;
  }
  pCte = searchWith(pParse->pWith,pFrom,&pWith);
  if (pCte) {
    Csqlite3 *db = pParse->db;
    CTable *pTab;
    CExprList *pEList;
    CSelect *pSel;
    CSelect *pLeft;  //Left-most SELECT statement
    CSelect *pRecTerm;  //Left-most recursive term
    I64 bMayRecursive;  //True if compound joined by UNION [ALL]
    CWith *pSavedWith;  //Initial value of pParse->pWith
    I64 iRecTab = -1;  //Cursor for recursive table
    CCteUse *pCteUse;

    // If pCte->zCteErr is non-NULL at this point, then this is an illegal
    //recursive reference to CTE pCte. Leave an error in pParse and return
    //early. If pCte->zCteErr is NULL, then this is not a recursive reference.
    //In this case, proceed.
    if (pCte->zCteErr) {
      sqlite3ErrorMsg(pParse,pCte->zCteErr,pCte->zName);
      return 2;
    }
    if (cannotBeFunction(pParse,pFrom)) {
      return 2;
    }

    //assert( pFrom->pSTab==0 );
    pTab = sqlite3DbMallocZero(db,sizeof(CTable));
    if (pTab == 0) {
      return 2;
    }
    pCteUse = pCte->pUse;
    if (pCteUse == 0) {
      pCte->pUse = pCteUse = sqlite3DbMallocZero(db,sizeof(CCteUse));
      if (pCteUse == 0 || sqlite3ParserAddCleanup(pParse,&sqlite3DbFree,pCteUse) == 0) {
        sqlite3DbFree(db,pTab);
        return 2;
      }
      pCteUse->eM10d = pCte->eM10d;
    }
    pFrom->pSTab = pTab;
    pTab->nTabRef = 1;
    pTab->zName = sqlite3DbStrDup(db,pCte->zName);
    pTab->iPKey = -1;
    pTab->nRowLogEst = 200;
    //assert( 200==sqlite3LogEst(1048576) );
    pTab->tabFlags |= TF_Ephemeral | TF_NoVisibleRowid;
    sqlite3SrcItemAttachSubquery(pParse,pFrom,pCte->pSelect,1);
    if (db->mallocFailed) {
      return 2;
    }
    //assert( pFrom->fg.isSubquery && pFrom->u4.pSubq );
    pSel = pFrom->u4.pSubq->pSelect;
    //assert( pSel!=0 );
    pSel->selFlags |= SF_CopyCte;
    if (pFrom->fg.isIndexedBy) {
      sqlite3ErrorMsg(pParse,"no such index: \"%s\"",pFrom->u1.zIndexedBy);
      return 2;
    }
    //assert( !pFrom->fg.isIndexedBy );
    pFrom->fg.isCte = 1;
    pFrom->u2.pCteUse = pCteUse;
    pCteUse->nUse++;

    // Check if this is a recursive CTE.
    pRecTerm = pSel;
    if (pSel->op == SQTK_ALL || pSel->op == SQTK_UNION) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    bMayRecursive = sq_t1;
    while (bMayRecursive && pRecTerm->op == pSel->op) {
      I64 i;
      CSrcList *pSrc = pRecTerm->pSrc;
      //assert( pRecTerm->pPrior!=0 );
      for (i = 0; i < pSrc->nSrc; i++) {
        CSrcItem *pItem = &pSrc->a[i];
        if (pItem->zName != 0 && !pItem->fg.hadSchema && !pItem->fg.isSubquery &&
            (pItem->fg.fixedSchema || pItem->u4.zDatabase == 0) && 0 == sqlite3StrICmp(pItem->zName,
                pCte->zName)) {
          pItem->pSTab = pTab;
          pTab->nTabRef++;
          pItem->fg.isRecursive = 1;
          if (pRecTerm->selFlags & SF_Recursive) {
            sqlite3ErrorMsg(pParse,"multiple references to recursive table: %s",pCte->zName);
            return 2;
          }
          pRecTerm->selFlags |= SF_Recursive;
          if (iRecTab < 0) {
            iRecTab = pParse->nTab++;
          }
          pItem->iCursor = iRecTab;
        }
      }
      if ((pRecTerm->selFlags & SF_Recursive) == 0) {
        break;
      }
      pRecTerm = pRecTerm->pPrior;
    }

    if (pParse->nTab >= db->aLimit[SQLITE_LIMIT_CTES] && db->aLimit[SQLITE_LIMIT_CTES] > 0) {
      sqlite3ErrorMsg(pParse,"too many CTEs");
      return 2;
    }
    pParse->nNestSel++;
    if (checkSubqueryNestingDepth(pParse)) {
      return 2;
    }
    pCte->zCteErr = "circular reference: %s";
    pSavedWith = pParse->pWith;
    pParse->pWith = pWith;
    if (pSel->selFlags & SF_Recursive) {
      I64 rc;
      //assert( pRecTerm!=0 );
      if (pParse->hasCompound) {
        // Convert compounds with COLLATE on ORDER BY into subqueries.  This
        //skips the recursive compound itself. See bug 2026-11-29T00:09:37Z
        I32 (*xSel)(CWalker *p0,CSelect *p1);
        xSel = pWalker->xSelectCallback;
        U0 (*xSel2)(CWalker *p0,CSelect *p1);
        xSel2 = pWalker->xSelectCallback2;
        pWalker->xSelectCallback = &convertCompoundSelectToSubquery;
        pWalker->xSelectCallback2 = 0;
        sqlite3WalkSelect(pWalker,pSel);
        pWalker->xSelectCallback = xSel;
        pWalker->xSelectCallback2 = xSel2;
      }
      //assert( (pRecTerm->selFlags & SF_Recursive)==0 );
      //assert( pRecTerm->pNext!=0 );
      //assert( (pRecTerm->pNext->selFlags & SF_Recursive)!=0 );
      //assert( pRecTerm->pWith==0 );
      pRecTerm->pWith = pSel->pWith;
      rc = sqlite3WalkSelect(pWalker,pRecTerm);
      pRecTerm->pWith = 0;
      if (rc) {
        pParse->pWith = pSavedWith;
        return 2;
      }
    } else if (selectExpanderWalk(pWalker,pSel)) {
      pParse->pWith = pSavedWith;
      return 2;
    }
    pParse->pWith = pWith;
    pParse->nNestSel--;
    //assert( pParse->nNestSel>=0 );

    for (pLeft = pSel; pLeft->pPrior; pLeft = pLeft->pPrior) {
    }
    pEList = pLeft->pEList;
    if (pCte->pCols) {
      if (pEList && pEList->nExpr != pCte->pCols->nExpr) {
        sqlite3ErrorMsg(pParse,"table %s has %d values for %d columns",pCte->zName,pEList->nExpr,
            pCte->pCols->nExpr);
        pParse->pWith = pSavedWith;
        return 2;
      }
      pEList = pCte->pCols;
    }

    sqlite3ColumnsFromExprList(pParse,pEList,&pTab->nCol,&pTab->aCol);
    if (bMayRecursive) {
      if (pSel->selFlags & SF_Recursive) {
        pCte->zCteErr = "multiple recursive references: %s";
      } else {
        pCte->zCteErr = "recursive reference in a subquery: %s";
      }
      sqlite3WalkSelect(pWalker,pSel);
    }
    pCte->zCteErr = 0;
    pParse->pWith = pSavedWith;
    return 1;  //Success
  }
  return 0;  //No match
}

//If the SELECT passed as the second argument has an associated WITH
//clause, pop it from the stack stored as part of the Parse object.
//This function is used as the xSelectCallback2() callback by
//sqlite3SelectExpand() when walking a SELECT tree to resolve table
//names and other FROM clause elements.
U0 sqlite3SelectPopWith(CWalker *pWalker, CSelect *p)
{
  CParse *pParse = pWalker->pParse;
  if (pParse->pWith && p->pPrior == 0) {
    CWith *pWith = findRightmost(p)->pWith;
    if (pWith != 0) {
      //assert( pParse->pWith==pWith || pParse->nErr );
      pParse->pWith = pWith->pOuter;
    }
  }
}

//The SrcItem structure passed as the second argument represents a
//sub-query in the FROM clause of a SELECT statement. This function
//allocates and populates the SrcItem.pTab object. If successful,
//SQLITE_OK is returned. Otherwise, if an OOM error is encountered,
//SQLITE_NOMEM.
I32 sqlite3ExpandSubquery(CParse *pParse, CSrcItem *pFrom)
{
  CSelect *pSel;
  CTable *pTab;

  //assert( pFrom->fg.isSubquery );
  //assert( pFrom->u4.pSubq!=0 );
  pSel = pFrom->u4.pSubq->pSelect;
  //assert( pSel );
  pFrom->pSTab = pTab = sqlite3DbMallocZero(pParse->db,sizeof(CTable));
  if (pTab == 0) {
    return SQLITE_NOMEM;
  }
  pTab->nTabRef = 1;
  if (pFrom->zAlias) {
    pTab->zName = sqlite3DbStrDup(pParse->db,pFrom->zAlias);
  } else {
    pTab->zName = sqlite3MPrintf(pParse->db,"%!S",pFrom);
  }
  while (pSel->pPrior) {
    pSel = pSel->pPrior;
  }
  sqlite3ColumnsFromExprList(pParse,pSel->pEList,&pTab->nCol,&pTab->aCol);
  pTab->iPKey = -1;
  pTab->eTabType = TABTYP_VIEW;
  pTab->nRowLogEst = 200;
  //assert( 200==sqlite3LogEst(1048576) );
  // The usual case - do not allow ROWID on a subquery
  pTab->tabFlags |= TF_Ephemeral | TF_NoVisibleRowid;

  if (pParse->nErr) {
    return SQLITE_ERROR;
  }
  return SQLITE_OK;
}

//Check the N SrcItem objects to the right of pBase.  (N might be zero!)
//If any of those SrcItem objects have a USING clause containing zName
//then return true.
//If N is zero, or none of the N SrcItem objects to the right of pBase
//contains a USING clause, or if none of the USING clauses contain zName,
//then return false.
I32 inAnyUsingClause(U8 *zName, CSrcItem *pBase, I32 N)
{
  while (N > 0) {
    N--;
    pBase++;
    if (pBase->fg.isUsing == 0) {
      continue;
    }
    if (pBase->u3.pUsing == 0) {
      continue;
    }
    if (sqlite3IdListIndex(pBase->u3.pUsing,zName) >= 0) {
      return 1;
    }
  }
  return 0;
}

//This routine is a Walker callback for "expanding" a SELECT statement.
//"Expanding" means to do the following:
//   (1)  Make sure VDBE cursor numbers have been assigned to every
//        element of the FROM clause.
//   (2)  Fill in the pTabList->a[].pTab fields in the SrcList that
//        defines FROM clause.  When views appear in the FROM clause,
//        fill pTabList->a[].pSelect with a copy of the SELECT statement
//        that implements the view.  A copy is made of the view's SELECT
//        statement so that we can freely modify or delete that statement
//        without worrying about messing up the persistent representation
//        of the view.
//   (3)  Add terms to the WHERE clause to accommodate the NATURAL keyword
//        on joins and the ON and USING clause of joins.
//   (4)  Scan the list of columns in the result set (pEList) looking
//        for instances of the "*" operator or the TABLE.* operator.
//        If found, expand each "*" to be every column in every table
//        and TABLE.* to be every column in TABLE.
I32 selectExpander(CWalker *pWalker, CSelect *p)
{
  I64 sq_t1;
  I64 sq_t2;
  CParse *pParse = pWalker->pParse;
  I64 i;
  I64 j;
  I64 k;
  I64 rc;
  CSrcList *pTabList;
  CExprList *pEList;
  CSrcItem *pFrom;
  Csqlite3 *db = pParse->db;
  CExpr *pE;
  CExpr *pRight;
  CExpr *pExpr;
  I64 selFlags = p->selFlags & 0xFFFF;
  U32 noreg elistFlags = 0;

  p->selFlags |= SF_Expanded;
  if (db->mallocFailed) {
    return WRC_Abort;
  }
  //assert( p->pSrc!=0 );
  if ((selFlags & SF_Expanded) != 0) {
    return WRC_Prune;
  }
  if (pWalker->eCode) {
    // Renumber selId because it has been copied from a view
    p->selId = SqI32(++pParse->nSelect);
  }
  pTabList = p->pSrc;
  pEList = p->pEList;
  if (pParse->pWith && (p->selFlags & SF_View)) {
    if (p->pWith == 0) {
      p->pWith = sqlite3DbMallocZero(db,offset(CWith.a) + 1*sizeof(CCte))(CWith *);
      if (p->pWith == 0) {
        return WRC_Abort;
      }
    }
    p->pWith->bView = 1;
  }
  sqlite3WithPush(pParse,p->pWith,0);

  // Make sure cursor numbers have been assigned to all entries in
  //the FROM clause of the SELECT statement.
  sqlite3SrcListAssignCursors(pParse,pTabList);

  // Look up every table named in the FROM clause of the select.  If
  //an entry of the FROM clause is a subquery instead of a table or view,
  //then create a transient table structure to describe the subquery.
  for (i = 0,pFrom = pTabList->a; i < pTabList->nSrc; i++,pFrom++) {
    CTable *pTab;
    //assert( pFrom->fg.isRecursive==0 || pFrom->pSTab!=0 );
    if (pFrom->pSTab) {
      continue;
    }
    //assert( pFrom->fg.isRecursive==0 );
    if (pFrom->zName == 0) {
      CSelect *pSel;
      //assert( pFrom->fg.isSubquery && pFrom->u4.pSubq!=0 );
      pSel = pFrom->u4.pSubq->pSelect;
      // A sub-query in the FROM clause of a SELECT
      //assert( pSel!=0 );
      //assert( pFrom->pSTab==0 );
      // Count the nesting here too, as a chain of views can nest
      //subqueries more deeply than a single statement can.
      pParse->nNestSel++;
      if (checkSubqueryNestingDepth(pParse)) {
        return WRC_Abort;
      }
      if (sqlite3WalkSelect(pWalker,pSel)) {
        return WRC_Abort;
      }
      pParse->nNestSel--;
      //assert( pParse->nNestSel>=0 );
      if (sqlite3ExpandSubquery(pParse,pFrom)) {
        return WRC_Abort;
      }
    } else if ((rc = resolveFromTermToCte(pParse,pWalker,pFrom)) != 0) {
      if (rc > 1) {
        return WRC_Abort;
      }
      pTab = pFrom->pSTab;
      //assert( pTab!=0 );
    } else {
      // An ordinary table or view name in the FROM clause
      //assert( pFrom->pSTab==0 );
      pFrom->pSTab = pTab = sqlite3LocateTableItem(pParse,0,pFrom);
      if (pTab == 0) {
        return WRC_Abort;
      }
      if (pTab->nTabRef >= 0xffff) {
        sqlite3ErrorMsg(pParse,"too many references to \"%s\": max 65535",pTab->zName);
        pFrom->pSTab = 0;
        return WRC_Abort;
      }
      pTab->nTabRef++;
      if (!0 && cannotBeFunction(pParse,pFrom)) {
        return WRC_Abort;
      }
      if (!(pTab->eTabType == 0)) {
        I64 nCol;
        I64 eCodeOrig = pWalker->eCode & 0xFF;
        if (sqlite3ViewGetColumnNames(pParse,pTab)) {
          return WRC_Abort;
        }
        //assert( pFrom->fg.isSubquery==0 );
        if (pTab->eTabType == 2) {
          if ((db->flags & SQLITE_EnableView) == 0 && pTab->pSchema != db->aDb[1].pSchema) {
            sqlite3ErrorMsg(pParse,"access to view \"%s\" prohibited",pTab->zName);
          }
          sqlite3SrcItemAttachSubquery(pParse,pFrom,pTab->u.view.pSelect,1);
        }

        nCol = pTab->nCol;
        pTab->nCol = -1;
        pWalker->eCode = 1;  //Turn on Select.selId renumbering
        if (pFrom->fg.isSubquery) {
          I64 hasCompound = pParse->hasCompound;
          pParse->hasCompound = 1;
          selectExpanderWalk(pWalker,pFrom->u4.pSubq->pSelect);
          pParse->hasCompound = hasCompound & 0x1;
        }
        pWalker->eCode = eCodeOrig;
        pTab->nCol = nCol;
      }
    }

    // Locate the index named by the INDEXED BY clause, if any.
    if (pFrom->fg.isIndexedBy && sqlite3IndexedByLookup(pParse,pFrom)) {
      return WRC_Abort;
    }
  }

  // Process NATURAL keywords, and ON and USING clauses of joins.
  //assert( db->mallocFailed==0 || pParse->nErr!=0 );
  if (pParse->nErr || sqlite3ProcessJoin(pParse,p)) {
    return WRC_Abort;
  }

  // For every "*" that occurs in the column list, insert the names of
  //all columns in all tables.  And for every TABLE.* insert the names
  //of all columns in TABLE.  The parser inserted a special expression
  //with the TK_ASTERISK operator for each "*" that it found in the column
  //list.  The following code just has to locate the TK_ASTERISK
  //expressions and expand each one to the list of all columns in
  //all tables.

  //The first loop just checks to see if there are any "*" operators
  //that need expanding.
  for (k = 0; k < pEList->nExpr; k++) {
    pE = pEList->a[k].pExpr;
    if (pE->op == SQTK_ASTERISK) {
      break;
    }
    //assert( pE->op!=TK_DOT || pE->pRight!=0 );
    //assert( pE->op!=TK_DOT || (pE->pLeft!=0 && pE->pLeft->op==TK_ID) );
    if (pE->op == SQTK_DOT && pE->pRight->op == SQTK_ASTERISK) {
      break;
    }
    elistFlags |= pE->flags;
  }
  if (k < pEList->nExpr) {
    //If we get here it means the result set contains one or more "*"
    //operators that need to be expanded.  Loop through each expression
    //in the result set and expand them one by one.
    CExprList_item *a = pEList->a;
    CExprList *pNew = 0;
    I64 flags = SqI32(pParse->db->flags);
    I64 longNames;
    if ((flags & SQLITE_FullColNames) != 0 && (flags & SQLITE_ShortColNames) == 0) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    longNames = sq_t1;

    for (k = 0; k < pEList->nExpr; k++) {
      pE = a[k].pExpr;
      elistFlags |= pE->flags;
      pRight = pE->pRight;
      //assert( pE->op!=TK_DOT || pRight!=0 );
      if (pE->op != SQTK_ASTERISK && (pE->op != SQTK_DOT || pRight->op != SQTK_ASTERISK)) {
        // This particular expression does not need to be expanded.
        pNew = sqlite3ExprListAppend(pParse,pNew,a[k].pExpr);
        if (pNew) {
          pNew->a[pNew->nExpr - 1].zEName = a[k].zEName;
          pNew->a[pNew->nExpr - 1].fg.eEName = a[k].fg.eEName;
          a[k].zEName = 0;
        }
        a[k].pExpr = 0;
      } else {
        // This expression is a "*" or a "TABLE.*" and needs to be
        //expanded.
        I64 tableSeen = 0;  //Set to 1 when TABLE matches
        U8 *zTName = 0;  //text of name of TABLE
        I64 iErrOfst;
        if (pE->op == SQTK_DOT) {
          //assert( (selFlags & SF_NestedFrom)==0 );
          //assert( pE->pLeft!=0 );
          //assert( !ExprHasProperty(pE->pLeft, EP_IntValue) );
          zTName = pE->pLeft->u.zToken;
          //assert( ExprUseWOfst(pE->pLeft) );
          iErrOfst = pE->pRight->w.iOfst;
        } else {
          //assert( pE->pLeft==0 );
          //assert( ExprUseWOfst(pE) );
          iErrOfst = pE->w.iOfst;
        }
        for (i = 0,pFrom = pTabList->a; i < pTabList->nSrc; i++,pFrom++) {
          I64 nAdd;  //Number of cols including rowid
          pTab = pFrom->pSTab;  //Table for this data source
          CExprList *pNestedFrom;  //Result-set of a nested FROM clause
          U8 *zTabName;  //AS name for this data source
          U8 *zSchemaName = 0;  //Schema name for this data source
          I64 iDb;  //Schema index for this data src
          CIdList *pUsing;  //USING clause for pFrom[1]

          if ((zTabName = pFrom->zAlias) == 0) {
            zTabName = pTab->zName;
          }
          if (db->mallocFailed) {
            break;
          }
          //assert( (int)pFrom->fg.isNestedFrom == IsNestedFrom(pFrom) );
          if (pFrom->fg.isNestedFrom) {
            //assert( pFrom->fg.isSubquery && pFrom->u4.pSubq );
            //assert( pFrom->u4.pSubq->pSelect!=0 );
            pNestedFrom = pFrom->u4.pSubq->pSelect->pEList;
            //assert( pNestedFrom!=0 );
            //assert( pNestedFrom->nExpr==pTab->nCol );
            //assert( VisibleRowid(pTab)==0 || ViewCanHaveRowid );
          } else {
            if (zTName && sqlite3StrICmp(zTName,zTabName) != 0) {
              continue;
            }
            pNestedFrom = 0;
            iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
            if (iDb >= 0) {
              zSchemaName = db->aDb[iDb].zDbSName;
            } else {
              zSchemaName = "*";
            }
          }
          if (i + 1 < pTabList->nSrc && pFrom[1].fg.isUsing && (selFlags & SF_NestedFrom) != 0) {
            I64 ii;
            pUsing = pFrom[1].u3.pUsing;
            for (ii = 0; ii < pUsing->nId; ii++) {
              U8 *zUName = pUsing->a[ii].zName;
              pRight = sqlite3Expr(db,SQTK_ID,zUName);
              sqlite3ExprSetErrorOffset(pRight,iErrOfst);
              pNew = sqlite3ExprListAppend(pParse,pNew,pRight);
              if (pNew) {
                CExprList_item *pX = &pNew->a[pNew->nExpr - 1];
                //assert( pX->zEName==0 );
                pX->zEName = sqlite3MPrintf(db,"..%s",zUName);
                pX->fg.eEName = ENAME_TAB;
                pX->fg.bUsingTerm = 1;
              }
            }
          } else {
            pUsing = 0;
          }

          nAdd = pTab->nCol;
          if ((pTab->tabFlags & 512) == 0 && (selFlags & SF_NestedFrom) != 0) {
            nAdd++;
          }
          for (j = 0; j < nAdd; j++) {
            U8 *zName;  //Newly added ExprList term

            if (j == pTab->nCol) {
              zName = sqlite3RowidAlias(pTab);
              if (zName == 0) {
                continue;
              }
            } else {
              zName = pTab->aCol[j].zCnName;

              // If pTab is actually an SF_NestedFrom sub-select, do not
              //expand any ENAME_ROWID columns.
              if (pNestedFrom && pNestedFrom->a[j].fg.eEName == ENAME_ROWID) {
                continue;
              }

              if (zTName && pNestedFrom && sqlite3MatchEName(&pNestedFrom->a[j],0,zTName,0,
                  0) == 0) {
                continue;
              }

              // If a column is marked as 'hidden', omit it from the expanded
              //result-set list unless the SELECT has the SF_IncludeHidden
              //bit set.
              if ((p->selFlags & SF_IncludeHidden) == 0 && 0) {
                continue;
              }
              if ((pTab->aCol[j].colFlags & COLFLAG_NOEXPAND) != 0 && zTName == 0 &&
                  (selFlags & SF_NestedFrom) == 0) {
                continue;
              }
            }
            //assert( zName );
            tableSeen = 1;

            if (i > 0 && zTName == 0 && (selFlags & SF_NestedFrom) == 0) {
              if (pFrom->fg.isUsing && sqlite3IdListIndex(pFrom->u3.pUsing,zName) >= 0) {
                // In a join with a USING clause, omit columns in the
                //using clause from the table on the right.
                continue;
              }
            }
            pRight = sqlite3Expr(db,SQTK_ID,zName);
            if ((pTabList->nSrc > 1 && ((pFrom->fg.jointype & JT_LTORJ) == 0 || zTName != 0 ||
                (selFlags & SF_NestedFrom) != 0 || !inAnyUsingClause(zName,pFrom,
                    pTabList->nSrc - i - 1))) || IN_RENAME_OBJECT) {
              CExpr *pLeft;
              pLeft = sqlite3Expr(db,SQTK_ID,zTabName);
              pExpr = sqlite3PExpr(pParse,SQTK_DOT,pLeft,pRight);
              if (IN_RENAME_OBJECT && pE->pLeft) {
                //assert( pE->op==TK_DOT && pE->pRight->op==TK_ASTERISK );
                sqlite3RenameTokenRemap(pParse,pLeft,pE->pLeft);
              }
              if (zSchemaName) {
                pLeft = sqlite3Expr(db,SQTK_ID,zSchemaName);
                pExpr = sqlite3PExpr(pParse,SQTK_DOT,pLeft,pExpr);
              }
            } else {
              pExpr = pRight;
            }
            sqlite3ExprSetErrorOffset(pExpr,iErrOfst);
            pNew = sqlite3ExprListAppend(pParse,pNew,pExpr);
            if (pNew == 0) {
              break;  //OOM
            }
            pX = &pNew->a[pNew->nExpr - 1];
            //assert( pX->zEName==0 );
            if ((selFlags & SF_NestedFrom) != 0 && !IN_RENAME_OBJECT) {
              if (pNestedFrom && (!ViewCanHaveRowid || j < pNestedFrom->nExpr)) {
                //assert( j<pNestedFrom->nExpr );
                pX->zEName = sqlite3DbStrDup(db,pNestedFrom->a[j].zEName);
              } else {
                pX->zEName = sqlite3MPrintf(db,"%s.%s.%s",zSchemaName,zTabName,zName);
              }
              if (j == pTab->nCol) {
                sq_t2 = ENAME_ROWID;
              } else {
                sq_t2 = ENAME_TAB;
              }
              pX->fg.eEName = sq_t2;
              if ((pFrom->fg.isUsing && sqlite3IdListIndex(pFrom->u3.pUsing,zName) >= 0) ||
                  (pUsing && sqlite3IdListIndex(pUsing,zName) >= 0) || (j < pTab->nCol &&
                      (pTab->aCol[j].colFlags & COLFLAG_NOEXPAND))) {
                pX->fg.bNoExpand = 1;
              }
            } else if (longNames) {
              pX->zEName = sqlite3MPrintf(db,"%s.%s",zTabName,zName);
              pX->fg.eEName = ENAME_NAME;
            } else {
              pX->zEName = sqlite3DbStrDup(db,zName);
              pX->fg.eEName = ENAME_NAME;
              if (IN_RENAME_OBJECT) {
                pX->fg.bStarName = 1;
              }
            }
          }
        }
        if (!tableSeen) {
          if (zTName) {
            sqlite3ErrorMsg(pParse,"no such table: %s",zTName);
          } else {
            sqlite3ErrorMsg(pParse,"no tables specified");
          }
        }
      }
    }
    sqlite3ExprListDelete(db,pEList);
    p->pEList = pNew;
  }
  if (p->pEList) {
    if (p->pEList->nExpr > db->aLimit[SQLITE_LIMIT_COLUMN]) {
      sqlite3ErrorMsg(pParse,"too many columns in result set");
      return WRC_Abort;
    }
    if ((elistFlags & (EP_HasFunc | EP_Subquery)) != 0) {
      p->selFlags |= SF_ComplexResult;
    }
  }

  return WRC_Continue;
}

//The first argument is a Walker object created by sqlite3SelectExpand().
//This function uses the walker to expand the SELECT statement passed
//as the second argument. If necessary, it also converts any compound
//SELECT statements that have COLLATE clauses on ORDER BY expressions
//to sub-queries. Return the return value of sqlite3WalkSelect().
I32 selectExpanderWalk(CWalker *pWalker, CSelect *pSelect)
{
  //assert( pWalker->xExprCallback==sqlite3ExprWalkNoop );
  //assert( pWalker->pParse!=0 );
  if (pWalker->pParse->hasCompound) {
    pWalker->xSelectCallback = &convertCompoundSelectToSubquery;
    pWalker->xSelectCallback2 = 0;
    sqlite3WalkSelect(pWalker,pSelect);
  }
  pWalker->xSelectCallback = &selectExpander;
  pWalker->xSelectCallback2 = &sqlite3SelectPopWith;
  return sqlite3WalkSelect(pWalker,pSelect);
}

//This routine "expands" a SELECT statement and all of its subqueries.
//For additional information on what it means to "expand" a SELECT
//statement, see the comment on the selectExpand worker callback above.
//Expanding a SELECT statement is the first step in processing a
//SELECT statement.  The SELECT statement must be expanded before
//name resolution is performed.
//If anything goes wrong, an error message is written into pParse.
//The calling function can detect the problem by looking at pParse->nErr
//and/or pParse->db->mallocFailed.
U0 sqlite3SelectExpand(CParse *pParse, CSelect *pSelect)
{
  CWalker w;
  w.xExprCallback = &sqlite3ExprWalkNoop;
  w.pParse = pParse;
  w.eCode = 0;
  selectExpanderWalk(&w,pSelect);
}

//This is a Walker.xSelectCallback callback for the sqlite3SelectTypeInfo()
//interface.
//For each FROM-clause subquery, add Column.zType, Column.zColl, and
//Column.affinity information to the Table structure that represents
//the result set of that subquery.
//The Table structure that represents the result set was constructed
//by selectExpander() but the type and collation and affinity information
//was omitted at that point because identifiers had not yet been resolved.
//This routine is called after identifier resolution.
U0 selectAddSubqueryTypeInfo(CWalker *pWalker, CSelect *p)
{
  CParse *pParse;
  I64 i;
  CSrcList *pTabList;
  CSrcItem *pFrom;

  if (p->selFlags & SF_HasTypeInfo) {
    return;
  }
  p->selFlags |= SF_HasTypeInfo;
  pParse = pWalker->pParse;
  //assert( (p->selFlags & SF_Resolved) );
  pTabList = p->pSrc;
  for (i = 0,pFrom = pTabList->a; i < pTabList->nSrc; i++,pFrom++) {
    CTable *pTab = pFrom->pSTab;
    //assert( pTab!=0 );
    if ((pTab->tabFlags & TF_Ephemeral) != 0 && pFrom->fg.isSubquery) {
      // A sub-query in the FROM clause of a SELECT
      CSelect *pSel = pFrom->u4.pSubq->pSelect;
      sqlite3SubqueryColumnTypes(pParse,pTab,pSel,SQLITE_AFF_NONE);
    }
  }
}

//This routine adds datatype and collating sequence information to
//the Table structures of all FROM-clause subqueries in a
//SELECT statement.
//Use this routine after name resolution.
U0 sqlite3SelectAddTypeInfo(CParse *pParse, CSelect *pSelect)
{
  CWalker w;
  w.xSelectCallback = &sqlite3SelectWalkNoop;
  w.xSelectCallback2 = &selectAddSubqueryTypeInfo;
  w.xExprCallback = &sqlite3ExprWalkNoop;
  w.pParse = pParse;
  sqlite3WalkSelect(&w,pSelect);
}

//This routine sets up a SELECT statement for processing.  The
//following is accomplished:
//    *  VDBE Cursor numbers are assigned to all FROM-clause terms.
//    *  Ephemeral Table objects are created for all FROM-clause subqueries.
//    *  ON and USING clauses are shifted into WHERE statements
//    *  Wildcards "*" and "TABLE.*" in result sets are expanded.
//    *  Identifiers in expression are matched to tables.
//This routine acts recursively on all subqueries within the SELECT.
U0 sqlite3SelectPrep(CParse *pParse, CSelect *p, CNameContext *pOuterNC)
{
  //assert( p!=0 || pParse->db->mallocFailed );
  //assert( pParse->db->pParse==pParse );
  if (pParse->db->mallocFailed) {
    return;
  }
  if (p->selFlags & SF_HasTypeInfo) {
    return;
  }
  sqlite3SelectExpand(pParse,p);
  if (pParse->nErr) {
    return;
  }
  sqlite3ResolveSelectNames(pParse,p,pOuterNC);
  if (pParse->nErr) {
    return;
  }
  sqlite3SelectAddTypeInfo(pParse,p);
}

//Analyze the arguments to aggregate functions.  Create new pAggInfo->aCol[]
//entries for columns that are arguments to aggregate functions but which
//are not otherwise used.
//The aCol[] entries in AggInfo prior to nAccumulator are columns that
//are referenced outside of aggregate functions.  These might be columns
//that are part of the GROUP by clause, for example.  Other database engines
//would throw an error if there is a column reference that is not in the
//GROUP BY clause and that is not part of an aggregate function argument.
//But SQLite allows this.
//The aCol[] entries beginning with the aCol[nAccumulator] and following
//are column references that are used exclusively as arguments to
//aggregate functions.  This routine is responsible for computing
//(or recomputing) those aCol[] entries.
U0 analyzeAggFuncArgs(CAggInfo *pAggInfo, CNameContext *pNC)
{
  I64 i;
  //assert( pAggInfo!=0 );
  //assert( pAggInfo->iFirstReg==0 );
  pNC->ncFlags |= NC_InAggFunc;
  for (i = 0; i < pAggInfo->nFunc; i++) {
    CExpr *pExpr = pAggInfo->aFunc[i].pFExpr;
    //assert( pExpr->op==TK_FUNCTION || pExpr->op==TK_AGG_FUNCTION );
    //assert( ExprUseXList(pExpr) );
    sqlite3ExprAnalyzeAggList(pNC,pExpr->x.pList);
    if (pExpr->pLeft) {
      //assert( pExpr->pLeft->op==TK_ORDER );
      //assert( ExprUseXList(pExpr->pLeft) );
      sqlite3ExprAnalyzeAggList(pNC,pExpr->pLeft->x.pList);
    }
    //assert( !IsWindowFunc(pExpr) );
    if ((pExpr->flags & 0x1000000) != 0) {
      sqlite3ExprAnalyzeAggregates(pNC,pExpr->y.pWin->pFilter);
    }
  }
  pNC->ncFlags &= -131073;
}

//An index on expressions is being used in the inner loop of an
//aggregate query with a GROUP BY clause.  This routine attempts
//to adjust the AggInfo object to take advantage of index and to
//perhaps use the index as a covering index.
U0 optimizeAggregateUseOfIndexedExpr(CParse *pParse, CSelect *pSelect, CAggInfo *pAggInfo,
    CNameContext *pNC)
{
  //assert( pAggInfo->iFirstReg==0 );
  //assert( pSelect!=0 );
  //assert( pSelect->pGroupBy!=0 );
  pAggInfo->nColumn = pAggInfo->nAccumulator;
  if (pAggInfo->nSortingColumn > 0) {
    I64 mx = pSelect->pGroupBy->nExpr - 1;
    I64 j;
    I64 k;
    for (j = 0; j < pAggInfo->nColumn; j++) {
      k = pAggInfo->aCol[j].iSorterColumn;
      if (k > mx) {
        mx = k;
      }
    }
    pAggInfo->nSortingColumn = mx + 1;
  }
  analyzeAggFuncArgs(pAggInfo,pNC);

  no_warn pParse;
}

//Walker callback for aggregateConvertIndexedExprRefToColumn().
I32 aggregateIdxEprRefToColCallback(CWalker *pWalker, CExpr *pExpr)
{
  CAggInfo *pAggInfo;
  CAggInfo_col *pCol;
  if (pExpr->pAggInfo == 0) {
    return WRC_Continue;
  }
  if (pExpr->op == SQTK_AGG_COLUMN) {
    return WRC_Continue;
  }
  if (pExpr->op == SQTK_AGG_FUNCTION) {
    return WRC_Continue;
  }
  if (pExpr->op == SQTK_IF_NULL_ROW) {
    return WRC_Continue;
  }
  pAggInfo = pExpr->pAggInfo;
  if (pExpr->iAgg >= pAggInfo->nColumn) {
    return WRC_Continue;
  }
  //assert( pExpr->iAgg>=0 );
  pCol = &pAggInfo->aCol[pExpr->iAgg];
  pExpr->op = SQTK_AGG_COLUMN;
  pExpr->iTable = pCol->iTable;
  pExpr->iColumn = pCol->iColumn;
  pExpr->flags &= ~(8192 | 512 | 524288) & 0xFFFFFFFF;
  no_warn pWalker;
  return WRC_Prune;
}

//Convert every pAggInfo->aFunc[].pExpr such that any node within
//those expressions that has pAppInfo set is changed into a TK_AGG_COLUMN
//opcode.
U0 aggregateConvertIndexedExprRefToColumn(CAggInfo *pAggInfo)
{
  I64 i;
  CWalker w;
  MemSet(&w,0,sizeof(CWalker));
  w.xExprCallback = &aggregateIdxEprRefToColCallback;
  for (i = 0; i < pAggInfo->nFunc; i++) {
    sqlite3WalkExpr(&w,pAggInfo->aFunc[i].pFExpr);
  }
}

//Allocate a block of registers so that there is one register for each
//pAggInfo->aCol[] and pAggInfo->aFunc[] entry in pAggInfo.  The first
//register in this block is stored in pAggInfo->iFirstReg.
//This routine may only be called once for each AggInfo object.  Prior
//to calling this routine:
//    *  The aCol[] and aFunc[] arrays may be modified
//    *  The AggInfoColumnReg() and AggInfoFuncReg() macros may not be used
//After calling this routine:
//    *  The aCol[] and aFunc[] arrays are fixed
//    *  The AggInfoColumnReg() and AggInfoFuncReg() macros may be used
U0 assignAggregateRegisters(CParse *pParse, CAggInfo *pAggInfo)
{
  //assert( pAggInfo!=0 );
  //assert( pAggInfo->iFirstReg==0 );
  pAggInfo->iFirstReg = pParse->nMem + 1;
  pParse->nMem += pAggInfo->nColumn + pAggInfo->nFunc;
}

//Reset the aggregate accumulator.
//The aggregate accumulator is a set of memory cells that hold
//intermediate results while calculating an aggregate.  This
//routine generates code that stores NULLs in all of those memory
//cells.
U0 resetAccumulator(CParse *pParse, CAggInfo *pAggInfo)
{
  CVdbe *v = pParse->pVdbe;
  I64 i;
  CAggInfo_func *pFunc;
  I64 nReg = pAggInfo->nFunc + pAggInfo->nColumn;
  //assert( pAggInfo->iFirstReg>0 );
  //assert( pParse->db->pParse==pParse );
  //assert( pParse->db->mallocFailed==0 || pParse->nErr!=0 );
  if (nReg == 0) {
    return;
  }
  if (pParse->nErr) {
    return;
  }
  if (pAggInfo->nFunc) {
    sqlite3MayAbort(pParse);
  }
  sqlite3VdbeAddOp3(v,OP_Null,0,pAggInfo->iFirstReg,pAggInfo->iFirstReg + nReg - 1);
  for (pFunc = pAggInfo->aFunc,i = 0; i < pAggInfo->nFunc; i++,pFunc++) {
    if (pFunc->iDistinct >= 0) {
      CExpr *pE = pFunc->pFExpr;
      //assert( ExprUseXList(pE) );
      if (pE->x.pList == 0 || pE->x.pList->nExpr != 1) {
        sqlite3ErrorMsg(pParse,"DISTINCT aggregates must have exactly one argument");
        pFunc->iDistinct = -1;
      } else {
        CKeyInfo *pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pE->x.pList,0,0);
        pFunc->iDistAddr = sqlite3VdbeAddOp4(v,OP_OpenEphemeral,pFunc->iDistinct,0,0,pKeyInfo(U8 *),
            P4_KEYINFO);
        sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR %s(DISTINCT)",pFunc->pFunc->zName);
      }
    }
    if (pFunc->iOBTab >= 0) {
      CExprList *pOBList;
      I64 nExtra = 0;
      //assert( pFunc->pFExpr->pLeft!=0 );
      //assert( pFunc->pFExpr->pLeft->op==TK_ORDER );
      //assert( ExprUseXList(pFunc->pFExpr->pLeft) );
      //assert( pFunc->pFunc!=0 );
      pOBList = pFunc->pFExpr->pLeft->x.pList;
      if (!pFunc->bOBUnique) {
        nExtra++;  //One extra column for the OP_Sequence
      }
      if (pFunc->bOBPayload) {
        // extra columns for the function arguments
        //assert( ExprUseXList(pFunc->pFExpr) );
        //assert( pFunc->pFExpr->x.pList!=0 );
        nExtra += pFunc->pFExpr->x.pList->nExpr;
      }
      if (pFunc->bUseSubtype) {
        nExtra += pFunc->pFExpr->x.pList->nExpr;
      }
      pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pOBList,0,nExtra);
      if (!pFunc->bOBUnique && pParse->nErr == 0) {
        pKeyInfo->nKeyField++;
      }
      sqlite3VdbeAddOp4(v,OP_OpenEphemeral,pFunc->iOBTab,pOBList->nExpr + nExtra,0,pKeyInfo(U8 *),
          P4_KEYINFO);
      sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR %s(ORDER BY)",pFunc->pFunc->zName);
    }
  }
}

//Invoke the OP_AggFinalize opcode for every aggregate function
//in the AggInfo structure.
U0 finalizeAggFunctions(CParse *pParse, CAggInfo *pAggInfo)
{
  I64 sq_t1;
  I64 sq_t2;
  CVdbe *v = pParse->pVdbe;
  I64 i;
  CAggInfo_func *pF;
  for (i = 0,pF = pAggInfo->aFunc; i < pAggInfo->nFunc; i++,pF++) {
    CExprList *pList;
    //assert( ExprUseXList(pF->pFExpr) );
    if (pParse->nErr) {
      return;
    }
    pList = pF->pFExpr->x.pList;
    if (pF->iOBTab >= 0) {
      // For an ORDER BY aggregate, calls to OP_AggStep were deferred.  Inputs
      //were stored in emphermal table pF->iOBTab.  Here, we extract those
      //inputs (in ORDER BY order) and make all calls to OP_AggStep
      //before doing the OP_AggFinal call.
      I64 iTop;  //Start of loop for extracting columns
      I64 nArg;  //Number of columns to extract
      I64 nKey;  //Key columns to be skipped
      I64 regAgg;  //Extract into this array
      I64 j;  //Loop counter

      //assert( pF->pFunc!=0 );
      nArg = pList->nExpr;
      regAgg = sqlite3GetTempRange(pParse,nArg);

      if (pF->bOBPayload == 0) {
        nKey = 0;
      } else {
        //assert( pF->pFExpr->pLeft!=0 );
        //assert( ExprUseXList(pF->pFExpr->pLeft) );
        //assert( pF->pFExpr->pLeft->x.pList!=0 );
        nKey = pF->pFExpr->pLeft->x.pList->nExpr;
        if (!pF->bOBUnique) {
          nKey++;
        }
      }
      iTop = sqlite3VdbeAddOp1(v,OP_Rewind,pF->iOBTab);
      for (j = nArg - 1; j >= 0; j--) {
        sqlite3VdbeAddOp3(v,OP_Column,pF->iOBTab,nKey + j,regAgg + j);
      }
      if (pF->bUseSubtype) {
        I64 regSubtype = sqlite3GetTempReg(pParse);
        I64 iBaseCol;
        if (pF->bOBPayload == 0 && pF->bOBUnique == 0) {
          sq_t1 = 1;
        } else {
          sq_t1 = 0;
        }
        iBaseCol = nKey + nArg + sq_t1;
        for (j = nArg - 1; j >= 0; j--) {
          sqlite3VdbeAddOp3(v,OP_Column,pF->iOBTab,iBaseCol + j,regSubtype);
          sqlite3VdbeAddOp2(v,OP_SetSubtype,regSubtype,regAgg + j);
        }
        sqlite3ReleaseTempReg(pParse,regSubtype);
      }
      sqlite3VdbeAddOp3(v,OP_AggStep,0,regAgg,pAggInfo->iFirstReg + pAggInfo->nColumn + i);
      sqlite3VdbeAppendP4(v,pF->pFunc,P4_FUNCDEF);
      sqlite3VdbeChangeP5(v,nArg & 0xFFFF);
      sqlite3VdbeAddOp2(v,OP_Next,pF->iOBTab,iTop + 1);
      sqlite3VdbeJumpHere(v,iTop);
      sqlite3ReleaseTempRange(pParse,regAgg,nArg);
    }
    if (pList) {
      sq_t2 = pList->nExpr;
    } else {
      sq_t2 = 0;
    }
    sqlite3VdbeAddOp2(v,OP_AggFinal,pAggInfo->iFirstReg + pAggInfo->nColumn + i,sq_t2);
    sqlite3VdbeAppendP4(v,pF->pFunc,P4_FUNCDEF);
  }
}

//Generate code that will update the accumulator memory cells for an
//aggregate based on the current cursor position.
//If regAcc is non-zero and there are no min() or max() aggregates
//in pAggInfo, then only populate the pAggInfo->nAccumulator accumulator
//registers if register regAcc contains 0. The caller will take care
//of setting and clearing regAcc.
//For an ORDER BY aggregate, the actual accumulator memory cell update
//is deferred until after all input rows have been received, so that they
//can be run in the requested order.  In that case, instead of invoking
//OP_AggStep to update the accumulator, just add the arguments that would
//have been passed into OP_AggStep into the sorting ephemeral table
//(along with the appropriate sort key).
U0 updateAccumulator(CParse *pParse, I32 regAcc, CAggInfo *pAggInfo, I32 eDistinctType)
{
  I64 sq_t1;
  CVdbe *v = pParse->pVdbe;
  I64 i;
  I64 regHit = 0;
  I64 addrHitTest = 0;
  CAggInfo_func *pF;
  CAggInfo_col *pC;

  //assert( pAggInfo->iFirstReg>0 );
  if (pParse->nErr) {
    return;
  }
  pAggInfo->directMode = 1;
  for (i = 0,pF = pAggInfo->aFunc; i < pAggInfo->nFunc; i++,pF++) {
    I64 nArg;
    I64 addrNext = 0;
    I64 regAgg;
    I64 regAggSz = 0;
    I64 regDistinct = 0;
    CExprList *pList;
    //assert( ExprUseXList(pF->pFExpr) );
    //assert( !IsWindowFunc(pF->pFExpr) );
    //assert( pF->pFunc!=0 );
    pList = pF->pFExpr->x.pList;
    if ((pF->pFExpr->flags & 0x1000000) != 0) {
      CExpr *pFilter = pF->pFExpr->y.pWin->pFilter;
      if (pAggInfo->nAccumulator && (pF->pFunc->funcFlags & SQLITE_FUNC_NEEDCOLL) && regAcc) {
        // If regAcc==0, there there exists some min() or max() function
        //without a FILTER clause that will ensure the magnet registers
        //are populated.
        if (regHit == 0) {
          regHit = SqI32(++pParse->nMem);
        }
        // If this is the first row of the group (regAcc contains 0), clear the
        //"magnet" register regHit so that the accumulator registers
        //are populated if the FILTER clause jumps over the the
        //invocation of min() or max() altogether. Or, if this is not
        //the first row (regAcc contains 1), set the magnet register so that
        //the accumulators are not populated unless the min()/max() is invoked
        //and indicates that they should be.
        sqlite3VdbeAddOp2(v,OP_Copy,regAcc,regHit);
      }
      addrNext = sqlite3VdbeMakeLabel(pParse);
      sqlite3ExprIfFalse(pParse,pFilter,addrNext,SQLITE_JUMPIFNULL);
    }
    if (pF->iOBTab >= 0) {
      // Instead of invoking AggStep, we must push the arguments that would
      //have been passed to AggStep onto the sorting table.
      I64 jj;  //Registered used so far in building the record
      CExprList *pOBList;  //The ORDER BY clause
      //assert( pList!=0 );
      nArg = pList->nExpr;
      //assert( nArg>0 );
      //assert( pF->pFExpr->pLeft!=0 );
      //assert( pF->pFExpr->pLeft->op==TK_ORDER );
      //assert( ExprUseXList(pF->pFExpr->pLeft) );
      pOBList = pF->pFExpr->pLeft->x.pList;
      //assert( pOBList!=0 );
      //assert( pOBList->nExpr>0 );
      regAggSz = pOBList->nExpr;
      if (!pF->bOBUnique) {
        regAggSz++;  //One register for OP_Sequence
      }
      if (pF->bOBPayload) {
        regAggSz += nArg;
      }
      if (pF->bUseSubtype) {
        regAggSz += nArg;
      }
      regAggSz++;  //One extra register to hold result of MakeRecord
      regAgg = sqlite3GetTempRange(pParse,regAggSz);
      regDistinct = regAgg;
      sqlite3ExprCodeExprList(pParse,pOBList,regAgg,0,SQLITE_ECEL_DUP);
      jj = pOBList->nExpr;
      if (!pF->bOBUnique) {
        sqlite3VdbeAddOp2(v,OP_Sequence,pF->iOBTab,regAgg + jj);
        jj++;
      }
      if (pF->bOBPayload) {
        regDistinct = regAgg + jj;
        sqlite3ExprCodeExprList(pParse,pList,regDistinct,0,SQLITE_ECEL_DUP);
        jj += nArg;
      }
      if (pF->bUseSubtype) {
        I64 kk;
        I64 regBase;
        if (pF->bOBPayload) {
          sq_t1 = regDistinct;
        } else {
          sq_t1 = regAgg;
        }
        regBase = sq_t1;
        for (kk = 0; kk < nArg; kk++,jj++) {
          sqlite3VdbeAddOp2(v,OP_GetSubtype,regBase + kk,regAgg + jj);
        }
      }
    } else if (pList) {
      nArg = pList->nExpr;
      regAgg = sqlite3GetTempRange(pParse,nArg);
      regDistinct = regAgg;
      sqlite3ExprCodeExprList(pParse,pList,regAgg,0,SQLITE_ECEL_DUP);
    } else {
      nArg = 0;
      regAgg = 0;
    }
    if (pF->iDistinct >= 0 && pList) {
      if (addrNext == 0) {
        addrNext = sqlite3VdbeMakeLabel(pParse);
      }
      pF->iDistinct = codeDistinct(pParse,eDistinctType,pF->iDistinct,addrNext,pList,regDistinct);
    }
    if (pF->iOBTab >= 0) {
      // Insert a new record into the ORDER BY table
      sqlite3VdbeAddOp3(v,OP_MakeRecord,regAgg,regAggSz - 1,regAgg + regAggSz - 1);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,pF->iOBTab,regAgg + regAggSz - 1,regAgg,regAggSz - 1);
      sqlite3ReleaseTempRange(pParse,regAgg,regAggSz);
    } else {
      // Invoke the AggStep function
      if (pF->pFunc->funcFlags & SQLITE_FUNC_NEEDCOLL) {
        CCollSeq *pColl = 0;
        CExprList_item *pItem;
        I64 j;
        //assert( pList!=0 );  //pList!=0 if pF->pFunc has NEEDCOLL
        for (j = 0,pItem = pList->a; !pColl && j < nArg; j++,pItem++) {
          pColl = sqlite3ExprCollSeq(pParse,pItem->pExpr);
        }
        if (!pColl) {
          pColl = pParse->db->pDfltColl;
        }
        if (regHit == 0 && pAggInfo->nAccumulator) {
          regHit = SqI32(++pParse->nMem);
        }
        sqlite3VdbeAddOp4(v,OP_CollSeq,regHit,0,0,pColl(U8 *),P4_COLLSEQ);
      }
      sqlite3VdbeAddOp3(v,OP_AggStep,0,regAgg,pAggInfo->iFirstReg + pAggInfo->nColumn + i);
      sqlite3VdbeAppendP4(v,pF->pFunc,P4_FUNCDEF);
      sqlite3VdbeChangeP5(v,nArg & 0xFFFF);
      sqlite3ReleaseTempRange(pParse,regAgg,nArg);
    }
    if (addrNext) {
      sqlite3VdbeResolveLabel(v,addrNext);
    }
    if (pParse->nErr) {
      return;
    }
  }
  if (regHit == 0 && pAggInfo->nAccumulator) {
    regHit = regAcc;
  }
  if (regHit) {
    addrHitTest = sqlite3VdbeAddOp1(v,OP_If,regHit);
  }
  for (i = 0,pC = pAggInfo->aCol; i < pAggInfo->nAccumulator; i++,pC++) {
    sqlite3ExprCode(pParse,pC->pCExpr,pAggInfo->iFirstReg + i);
    if (pParse->nErr) {
      return;
    }
  }

  pAggInfo->directMode = 0;
  if (addrHitTest) {
    sqlite3VdbeJumpHereOrPopInst(v,addrHitTest);
  }
}

//Add a single OP_Explain instruction to the VDBE to explain a simple
//count(*) query ("SELECT count(*) FROM pTab").
U0 explainSimpleCount(CParse *pParse, CTable *pTab, CIndex *pIdx)
{
  I64 sq_t1;
  U8 *sq_t2;
  U8 *sq_t3;
  if (pParse->explain == 2) {
    I64 bCover;
    if (pIdx != 0 && ((pTab->tabFlags & 128) == 0 || !(pIdx->idxType == 2))) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    bCover = sq_t1;
    if (bCover) {
      sq_t2 = " USING COVERING INDEX ";
    } else {
      sq_t2 = "";
    }
    if (bCover) {
      sq_t3 = pIdx->zName;
    } else {
      sq_t3 = "";
    }
    sqlite3VdbeExplain(pParse,0,"SCAN %s%s%s",pTab->zName,sq_t2,sq_t3);
  }
}

//sqlite3WalkExpr() callback used by havingToWhere().
//If the node passed to the callback is a TK_AND node, return
//WRC_Continue to tell sqlite3WalkExpr() to iterate through child nodes.
//Otherwise, return WRC_Prune. In this case, also check if the
//sub-expression matches the criteria for being moved to the WHERE
//clause. If so, add it to the WHERE clause and replace the sub-expression
//within the HAVING expression with a constant "1".
I32 havingToWhereExprCb(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op != SQTK_AND) {
    CSelect *pS = pWalker->u.pSelect;
    // This routine is called before the HAVING clause of the current
    //SELECT is analyzed for aggregates. So if pExpr->pAggInfo is set
    //here, it indicates that the expression is a correlated reference to a
    //column from an outer aggregate query, or an aggregate function that
    //belongs to an outer query. Do not move the expression to the WHERE
    //clause in this obscure case, as doing so may corrupt the outer Select
    //statements AggInfo structure.
    if (sqlite3ExprIsConstantOrGroupBy(pWalker->pParse,pExpr,pS->pGroupBy) &&
        ((pExpr->flags & (1 | 0x20000000)) == 0x20000000) == 0 && pExpr->pAggInfo == 0) {
      Csqlite3 *db = pWalker->pParse->db;
      CExpr *pNew = sqlite3ExprInt32(db,1);
      if (pNew) {
        CExpr *pWhere = pS->pWhere;
        {
          CExpr t;
          MemCpy(&t,pNew,sizeof(CExpr));
          MemCpy(pNew,pExpr,sizeof(CExpr));
          MemCpy(pExpr,&t,sizeof(CExpr));
        }
        pNew = sqlite3ExprAnd(pWalker->pParse,pWhere,pNew);
        pS->pWhere = pNew;
        pWalker->eCode = 1;
      }
    }
    return WRC_Prune;
  }
  return WRC_Continue;
}

//Transfer eligible terms from the HAVING clause of a query, which is
//processed after grouping, to the WHERE clause, which is processed before
//grouping. For example, the query:
//  SELECT * FROM <tables> WHERE a=? GROUP BY b HAVING b=? AND c=?
//can be rewritten as:
//  SELECT * FROM <tables> WHERE a=? AND b=? GROUP BY b HAVING c=?
//A term of the HAVING expression is eligible for transfer if it consists
//entirely of constants and expressions that are also GROUP BY terms that
//use the "BINARY" collation sequence.
U0 havingToWhere(CParse *pParse, CSelect *p)
{
  CWalker sWalker;
  MemSet(&sWalker,0,sizeof(CWalker));
  sWalker.pParse = pParse;
  sWalker.xExprCallback = &havingToWhereExprCb;
  sWalker.u.pSelect = p;
  sqlite3WalkExpr(&sWalker,p->pHaving);

}

//Check to see if the pThis entry of pTabList is a self-join of another view.
//Search FROM-clause entries in the range of iFirst..iEnd, including iFirst
//but stopping before iEnd.
//If pThis is a self-join, then return the SrcItem for the first other
//instance of that view found.  If pThis is not a self-join then return 0.
CSrcItem *isSelfJoinView(CSrcList *pTabList, CSrcItem *pThis, I32 iFirst, I32 iEnd)
{
  CSrcItem *pItem;
  CSelect *pSel;
  //assert( pThis->fg.isSubquery );
  pSel = pThis->u4.pSubq->pSelect;
  //assert( pSel!=0 );
  if (pSel->selFlags & SF_PushDown) {
    return 0;
  }
  while (iFirst < iEnd) {
    CSelect *pS1;
    pItem = &pTabList->a[iFirst++];
    if (!pItem->fg.isSubquery) {
      continue;
    }
    if (pItem->fg.viaCoroutine) {
      continue;
    }
    if (pItem->zName == 0) {
      continue;
    }
    //assert( pItem->pSTab!=0 );
    //assert( pThis->pSTab!=0 );
    if (pItem->pSTab->pSchema != pThis->pSTab->pSchema) {
      continue;
    }
    if (sqlite3_stricmp(pItem->zName,pThis->zName) != 0) {
      continue;
    }
    pS1 = pItem->u4.pSubq->pSelect;
    if (pItem->pSTab->pSchema == 0 && pSel->selId != pS1->selId) {
      // The query flattener left two different CTE tables with identical
      //names in the same FROM clause.
      continue;
    }
    if (pS1->selFlags & SF_PushDown) {
      // The view was modified by some other optimization such as
      //pushDownWhereTerms()
      continue;
    }
    return pItem;
  }
  return 0;
}

//Deallocate a single AggInfo object
U0 agginfoFree(Csqlite3 *db, U8 *pArg)
{
  CAggInfo *p = pArg(CAggInfo *);
  sqlite3DbFree(db,p->aCol);
  sqlite3DbFree(db,p->aFunc);
  sqlite3DbFreeNN(db,p);
}

//Attempt to transform a query of the form
//   SELECT count(*) FROM (SELECT x FROM t1 UNION ALL SELECT y FROM t2)
//Into this:
//   SELECT (SELECT count(*) FROM t1)+(SELECT count(*) FROM t2)
//The transformation only works if all of the following are true:
//  *  The subquery is a UNION ALL of two or more terms
//  *  The subquery does not have a LIMIT clause
//  *  There is no WHERE or GROUP BY or HAVING clauses on the subqueries
//  *  The outer query is a simple count(*) with no WHERE clause or other
//     extraneous syntax.
//  *  None of the subqueries are DISTINCT (forumpost/a860f5fb2e 2025-03-10)
//  *  None of the subqueries use window functions
//Return TRUE if the optimization is undertaken.
I32 countOfViewOptimization(CParse *pParse, CSelect *p)
{
  CSelect *pSub;
  CSelect *pPrior;
  CExpr *pExpr;
  CExpr *pCount;
  Csqlite3 *db;
  CSrcItem *pFrom;
  if ((p->selFlags & SF_Aggregate) == 0) {
    return 0;
  }  //This is an aggregate
  if (p->pEList->nExpr != 1) {
    return 0;
  }  //Single result column
  if (p->pWhere) {
    return 0;
  }
  if (p->pHaving) {
    return 0;
  }
  if (p->pGroupBy) {
    return 0;
  }
  if (p->pOrderBy) {
    return 0;
  }
  pExpr = p->pEList->a[0].pExpr;
  if (pExpr->op != SQTK_AGG_FUNCTION) {
    return 0;
  }  //Result is an aggregate
  //assert( ExprUseUToken(pExpr) );
  if (sqlite3_stricmp(pExpr->u.zToken,"count")) {
    return 0;
  }  //Is count()
  //assert( ExprUseXList(pExpr) );
  if (pExpr->x.pList != 0) {
    return 0;
  }  //Must be count(*)
  if (p->pSrc->nSrc != 1) {
    return 0;
  }  //One table in FROM
  if ((pExpr->flags & 0x1000000) != 0) {
    return 0;
  }  //Not a window function
  pFrom = p->pSrc->a;
  if (pFrom->fg.isSubquery == 0) {
    return 0;
  }  //FROM is a subquery
  if ((p->selFlags & SF_Correlated) != 0) {
    return 0;
  }  //Not a correlated subq
  pSub = pFrom->u4.pSubq->pSelect;
  if (pSub->pPrior == 0) {
    return 0;
  }  //Must be a compound
  if (pSub->selFlags & SF_CopyCte) {
    return 0;
  }  //Not a CTE
  do {
    if (pSub->op != SQTK_ALL && pSub->pPrior) {
      return 0;
    }  //Must be UNION ALL
    if (pSub->pWhere) {
      return 0;
    }  //No WHERE clause
    if (pSub->pLimit) {
      return 0;
    }  //No LIMIT clause
    if (pSub->pWin) {
      return 0;
    }  //No window functions
    if (pSub->selFlags & (SF_Aggregate | SF_Distinct)) {
      return 0;  //Not an aggregate nor DISTINCT
    }
    //assert( pSub->pHaving==0 );  //Due to the previous
    pSub = pSub->pPrior;  //Repeat over compound
  } while (pSub);

  // If we reach this point then it is OK to perform the transformation

  db = pParse->db;
  pCount = pExpr;
  pExpr = 0;
  pSub = sqlite3SubqueryDetach(db,pFrom);
  sqlite3SrcListDelete(db,p->pSrc);
  p->pSrc = sqlite3DbMallocZero(pParse->db,offset(CSrcList.a) + sizeof(CSrcItem));
  while (pSub) {
    CExpr *pTerm;
    pPrior = pSub->pPrior;
    pSub->pPrior = 0;
    pSub->pNext = 0;
    pSub->selFlags |= SF_Aggregate;
    pSub->selFlags &= 0xFFFFFEFF;
    pSub->nSelectRow = 0;
    sqlite3ParserAddCleanup(pParse,&sqlite3ExprListDeleteGeneric,pSub->pEList);
    if (pPrior) {
      pTerm = sqlite3ExprDup(db,pCount,0);
    } else {
      pTerm = pCount;
    }
    pSub->pEList = sqlite3ExprListAppend(pParse,0,pTerm);
    pTerm = sqlite3PExpr(pParse,SQTK_SELECT,0,0);
    sqlite3PExprAddSelect(pParse,pTerm,pSub);
    if (pExpr == 0) {
      pExpr = pTerm;
    } else {
      pExpr = sqlite3PExpr(pParse,SQTK_PLUS,pTerm,pExpr);
    }
    if (pParse->nErr) {
      sqlite3ExprDelete(db,pExpr);
      pExpr = 0;
    }
    pSub = pPrior;
  }
  p->pEList->a[0].pExpr = pExpr;
  p->selFlags &= 0xFFFFFFF7;

  return 1;
}

//If any term of pSrc, or any SF_NestedFrom sub-query, is not the same
//as pSrcItem but has the same alias as p0, then return true.
//Otherwise return false.
I32 sameSrcAlias(CSrcItem *p0, CSrcList *pSrc)
{
  I64 i;
  for (i = 0; i < pSrc->nSrc; i++) {
    CSrcItem *p1 = &pSrc->a[i];
    if (p1 == p0) {
      continue;
    }
    if (p0->pSTab == p1->pSTab && 0 == sqlite3_stricmp(p0->zAlias,p1->zAlias)) {
      return 1;
    }
    if (p1->fg.isSubquery && (p1->u4.pSubq->pSelect->selFlags & SF_NestedFrom) != 0 &&
        sameSrcAlias(p0,p1->u4.pSubq->pSelect->pSrc)) {
      return 1;
    }
  }
  return 0;
}

//Return TRUE (non-zero) if the i-th entry in the pTabList SrcList can
//be implemented as a co-routine.  The i-th entry is guaranteed to be
//a subquery.
//The subquery is implemented as a co-routine if all of the following are
//true:
//   (1)  The subquery will likely be implemented in the outer loop of
//        the query.  This will be the case if any one of the following
//        conditions hold:
//        (a)  The subquery is the only term in the FROM clause
//        (b)  The subquery is the left-most term and a CROSS JOIN or similar
//             requires it to be the outer loop
//        (c)  All of the following are true:
//               (i) The subquery is the left-most subquery in the FROM clause
//              (ii) There is nothing that would prevent the subquery from
//                   being used as the outer loop if the sqlite3WhereBegin()
//                   routine nominates it to that position.
//             (iii) The query is not a UPDATE ... FROM
//   (2)  The subquery is not a CTE that should be materialized because
//        (a) the AS MATERIALIZED keyword is used, or
//        (b) the CTE is used multiple times and does not have the
//            NOT MATERIALIZED keyword
//   (3)  The subquery is not part of a left operand for a RIGHT JOIN
//   (4)  The SQLITE_Coroutine optimization disable flag is not set
//   (5)  The subquery is not self-joined
I32 fromClauseTermCanBeCoroutine(CParse *pParse, CSrcList *pTabList, I32 i, I32 selFlags)
{
  CSrcItem *pItem = &pTabList->a[i];
  if (pItem->fg.isCte) {
    CCteUse *pCteUse = pItem->u2.pCteUse;
    if (pCteUse->eM10d == M10d_Yes) {
      return 0;
    }  //(2a)
    if (pCteUse->nUse >= 2 && pCteUse->eM10d != M10d_No) {
      return 0;
    }  //(2b)
  }
  if (pTabList->a[0].fg.jointype & JT_LTORJ) {
    return 0;
  }  //(3)
  if ((pParse->db->dbOptFlags & (1 << (26 - 1))) != 0) {
    return 0;
  }  //(4)
  if (isSelfJoinView(pTabList,pItem,i + 1,pTabList->nSrc) != 0) {
    return 0;  //(5)
  }
  if (i == 0) {
    if (pTabList->nSrc == 1) {
      return 1;
    }  //(1a)
    if (pTabList->a[1].fg.jointype & JT_CROSS) {
      return 1;
    }  //(1b)
    if (selFlags & SF_UpdateFrom) {
      return 0;
    }  //(1c-iii)
    return 1;
  }
  if (selFlags & SF_UpdateFrom) {
    return 0;
  }  //(1c-iii)
  while (1) {
    //exit-by-break
    if (pItem->fg.jointype & (JT_OUTER | JT_CROSS)) {
      return 0;
    }  //(1c-ii)
    if (i == 0) {
      break;
    }
    i--;
    pItem--;
    if (pItem->fg.isSubquery) {
      return 0;
    }  //(1c-i)
  }
  return 1;
}

//Argument pWhere is the WHERE clause belonging to SELECT statement p. This
//function attempts to transform expressions of the form:
//    EXISTS (SELECT ...)
//into joins. For example, given
//   CREATE TABLE sailors(sid INTEGER PRIMARY KEY, name TEXT);
//   CREATE TABLE reserves(sid INT, day DATE, PRIMARY KEY(sid, day));
//   SELECT name FROM sailors AS S WHERE EXISTS (
//     SELECT * FROM reserves AS R WHERE S.sid = R.sid AND R.day = '2022-10-25'
//   );
//the SELECT statement may be transformed as follows:
//   SELECT name FROM sailors AS S, reserves AS R
//     WHERE S.sid = R.sid AND R.day = '2022-10-25';
//**Approximately**.  Really, we have to ensure that the FROM-clause term
//that was formerly inside the EXISTS is only executed once.  This is handled
//by setting the SrcItem.fg.fromExists flag, which then causes code in
//the where.c file to exit the corresponding loop after the first successful
//match (if any).
U0 existsToJoin(CParse *pParse, CSelect *p, CExpr *pWhere)
{
  if (pParse->nErr == 0 && pWhere != 0 && !((pWhere->flags & (1 | 2)) != 0) && p->pSrc != 0 &&
      p->pSrc->nSrc < SqI32(8*8) && (p->pLimit == 0 || p->pLimit->pRight == 0)) {
    if (pWhere->op == SQTK_AND) {
      CExpr *pRight = pWhere->pRight;
      existsToJoin(pParse,p,pWhere->pLeft);
      existsToJoin(pParse,p,pRight);
    } else if (pWhere->op == SQTK_EXISTS) {
      CSelect *pSub = pWhere->x.pSelect;
      CExpr *pSubWhere = pSub->pWhere;
      if (pSub->pSrc->nSrc == 1 && (pSub->selFlags & SF_Aggregate) == 0 &&
          !pSub->pSrc->a[0].fg.isSubquery && pSub->pLimit == 0 && pSub->pPrior == 0) {
        // Before combining the sub-select with the parent, renumber the
        //cursor used by the subselect. This is because the EXISTS expression
        //might be a copy of another EXISTS expression from somewhere
        //else in the tree, and in this case it is important that it use
        //a unique cursor number.
        Csqlite3 *db = pParse->db;
        I32 *aCsrMap = sqlite3DbMallocZero(db,(pParse->nTab + 2)*4);
        if (aCsrMap == 0) {
          return;
        }
        aCsrMap[0] = pParse->nTab + 1;
        renumberCursors(pParse,pSub,-1,aCsrMap);
        sqlite3DbFree(db,aCsrMap);

        MemSet(pWhere,0,sizeof(CExpr));
        pWhere->op = SQTK_INTEGER;
        pWhere->u.iValue = 1;
        pWhere->flags |= 2048;
        //assert( p->pWhere!=0 );
        pSub->pSrc->a[0].fg.fromExists = 1;
        p->pSrc = sqlite3SrcListAppendList(pParse,p->pSrc,pSub->pSrc);
        if (pSubWhere) {
          p->pWhere = sqlite3PExpr(pParse,SQTK_AND,p->pWhere,pSubWhere);
          pSub->pWhere = 0;
        }
        pSub->pSrc = 0;
        sqlite3ParserAddCleanup(pParse,&sqlite3SelectDeleteGeneric,pSub);
        recomputeColumnsUsed(p,&p->pSrc->a[p->pSrc->nSrc - 1]);

      }
    }
  }
}

//The xExpr callback for the search of invalid ON clause terms.
I32 selectCheckOnClausesExpr(CWalker *pWalker, CExpr *pExpr)
{
  U8 *sq_t1;
  CCheckOnCtx *pCtx = pWalker->u.pCheckOnCtx;

  // Check if pExpr is root or near-root of an ON clause constraint that needs
  //to be checked to ensure that it does not refer to tables in its FROM
  //clause to the right of itself. i.e. it is either:

  //  + an ON clause on an OUTER join, or
  //  + an ON clause on an INNER join within a FROM that features at
  //    least one RIGHT or FULL join.
  if ((pExpr->flags & 1) != 0 || ((pExpr->flags & 2) != 0 &&
      (pCtx->pSrc->a[0].fg.jointype & 64) != 0)) {
    // If CheckOnCtx.iJoin is already set, then fall through and process
    //this expression node as normal. Or, if CheckOnCtx.iJoin is still 0,
    //set it to the cursor number of the RHS of the join to which this
    //ON expression was attached and then iterate through the entire
    //expression.
    //assert( pCtx->iJoin<0 || pCtx->iJoin==pExpr->w.iJoin );
    if (pCtx->iJoin < 0) {
      pCtx->iJoin = pExpr->w.iJoin;
      sqlite3WalkExprNN(pWalker,pExpr);
      pCtx->iJoin = -1;
      return WRC_Prune;
    }
  }

  if (pExpr->op == SQTK_COLUMN) {
    // A column expression. Find the SrcList (if any) to which it refers.
    //Then, if CheckOnCtx.iJoin indicates that this expression is part of an
    //ON clause from that SrcList (i.e. if iJoin is non-zero), check that it
    //does not refer to a table to the right of CheckOnCtx.iJoin.
    I64 iTab = pExpr->iTable;
    do {
      CSrcList *pSrc = pCtx->pSrc;
      I64 nSrc = pSrc->nSrc;
      I64 ii;
      for (ii = 0; ii < nSrc && pSrc->a[ii].iCursor != iTab; ii++) {
      }
      if (ii < nSrc) {
        // pSrc is the FROM clause that contains iTab
        if (pCtx->iJoin >= 0) {
          for (ii--; ii >= 0 && pSrc->a[ii].iCursor != pCtx->iJoin; ii--) {
          }
          if (ii >= 0) {
            // Table iJoin appears to the left of table iTab in the SrcList.
            //Therefore the expression refers to a table to its right.
            if (pCtx->bFuncArg) {
              sq_t1 = "table-function argument";
            } else {
              sq_t1 = "ON clause";
            }
            sqlite3ErrorMsg(pWalker->pParse,"%s references tables to its right",sq_t1);
            return WRC_Abort;
          }
        }
        break;
      }
      pCtx = pCtx->pParent;
    } while (pCtx);
  }
  return WRC_Continue;
}

//The xSelect callback for the search of invalid ON clause terms.
I32 selectCheckOnClausesSelect(CWalker *pWalker, CSelect *pSelect)
{
  CCheckOnCtx *pCtx = pWalker->u.pCheckOnCtx;
  if (pSelect->pSrc == pCtx->pSrc || pSelect->pSrc->nSrc == 0) {
    return WRC_Continue;
  } else {
    CCheckOnCtx sCtx;
    MemSet(&sCtx,0,sizeof(CCheckOnCtx));
    sCtx.pSrc = pSelect->pSrc;
    sCtx.pParent = pCtx;
    sCtx.iJoin = -1;
    pWalker->u.pCheckOnCtx = &sCtx;
    sqlite3WalkSelect(pWalker,pSelect);
    pWalker->u.pCheckOnCtx = pCtx;
    pSelect->selFlags &= -0x40000001;
    return WRC_Prune;
  }
}

//Check all ON clauses in pSelect to verify that they do not reference
//columns to the right.
U0 sqlite3SelectCheckOnClauses(CParse *pParse, CSelect *pSelect)
{
  CWalker w;
  CCheckOnCtx sCtx;
  I64 ii;
  //assert( pSelect->selFlags & SF_OnToWhere );
  //assert( pSelect->pSrc!=0 && pSelect->pSrc->nSrc>=2 );
  MemSet(&w,0,sizeof(CWalker));
  w.pParse = pParse;
  w.xExprCallback = &selectCheckOnClausesExpr;
  w.xSelectCallback = &selectCheckOnClausesSelect;
  w.u.pCheckOnCtx = &sCtx;
  MemSet(&sCtx,0,sizeof(CCheckOnCtx));
  sCtx.pSrc = pSelect->pSrc;
  sCtx.iJoin = -1;
  sqlite3WalkExpr(&w,pSelect->pWhere);
  pSelect->selFlags &= -0x40000001;

  // Check for any table-function args that are attached to virtual tables
  //on the RHS of an outer join. They are subject to similar constraints
  //as ON clauses. Specifically:

  //* If the table-valued function is to the left of any RIGHT JOIN, or if
  //  it is the RHS of a RIGHT JOIN, then the table-valued function arguments
  //  may not refer to any tables to the right of this one.

  //* If the table-valued function is to the left of a LEFT JOIN, then it
  //  may not refer to any table that occurs to the right of the LEFT JOIN.
  sCtx.bFuncArg = 1;
  for (ii = 0; ii < pSelect->pSrc->nSrc; ii++) {
    CSrcItem *pItem = &pSelect->pSrc->a[ii];
    if (pItem->fg.isTabFunc) {
      sCtx.iJoin = -1;
      if (pItem->fg.jointype & (JT_LTORJ | JT_RIGHT)) {
        sCtx.iJoin = pItem->iCursor;
      } else {
        I64 jj;
        for (jj = ii + 1; jj < pSelect->pSrc->nSrc; jj++) {
          CSrcItem *pItem2 = &pSelect->pSrc->a[jj];
          if (pItem2->fg.jointype & JT_OUTER) {
            sCtx.iJoin = pItem2[-1].iCursor;
            break;
          }
        }
      }
      if (sCtx.iJoin >= 0) {
        sqlite3WalkExprList(&w,pItem->u1.pFuncArg);
      }
    }
  }
}

//Omit the ORDER BY clause of SELECT statement p because it cannot affect
//the result.  The ORDER BY expressions are not freed until the Parse
//object is cleaned up, because an outer query might have an AggInfo that
//points into them.  Remove any window functions in the ORDER BY from
//p->pWin, so that sqlite3WindowRewrite() does not modify them.
U0 selectOmitOrderBy(CParse *pParse, CSelect *p)
{
  CExprList *pOrderBy = p->pOrderBy;
  I64 i;
  //assert( pOrderBy!=0 );
  for (i = 0; i < pOrderBy->nExpr; i++) {
    sqlite3WindowRemoveExprFromSelect(p,pOrderBy->a[i].pExpr);
  }
  sqlite3ParserAddCleanup(pParse,&sqlite3ExprListDeleteGeneric,pOrderBy);
  p->pOrderBy = 0;
}

//If p2 exists and p1 and p2 have the same number of terms, then change
//every term of p1 to have the same sort order as p2 and return true.
//If p2 is NULL or p1 and p2 are different lengths, then make no changes
//and return false.
//p1 must be non-NULL.
I32 sqlite3CopySortOrder(CExprList *p1, CExprList *p2)
{
  //assert( p1 );
  if (p2 && p1->nExpr == p2->nExpr) {
    I64 ii;
    for (ii = 0; ii < p1->nExpr; ii++) {
      I64 sortFlags;
      sortFlags = p2->a[ii].fg.sortFlags & KEYINFO_ORDER_DESC;
      p1->a[ii].fg.sortFlags = sortFlags;
    }
    return 1;
  } else {
    return 0;
  }
}

//Generate byte-code for the SELECT statement given in the p argument.
//The results are returned according to the SelectDest structure.
//See comments in sqliteInt.h for further information.
//This routine returns the number of errors.  If any errors are
//encountered, then an appropriate error message is left in
//pParse->zErrMsg.
//This routine does NOT free the Select structure passed in.  The
//calling function needs to do that.
//This is a long function.  The following is an outline of the processing
//steps, with tags referencing various milestones:
// *  Resolve names and similar preparation                tag-select-0100
// *  Scan of the FROM clause                              tag-select-0200
//     +  OUTER JOIN strength reduction                      tag-select-0220
//     +  Sub-query ORDER BY removal                         tag-select-0230
//     +  Query flattening                                   tag-select-0240
// *  Separate subroutine for compound-SELECT              tag-select-0300
// *  WHERE-clause constant propagation                    tag-select-0330
// *  Count()-of-VIEW optimization                         tag-select-0350
// *  Scan of the FROM clause again                        tag-select-0400
//     +  Authorize unreferenced tables                      tag-select-0410
//     +  Predicate push-down optimization                   tag-select-0420
//     +  Omit unused subquery columns optimization          tag-select-0440
//     +  Generate code to implement subqueries              tag-select-0480
//        -  Co-routines                                       tag-select-0482
//        -  Reuse previously computed CTE                     tag-select-0484
//        -  REuse previously computed VIEW                    tag-select-0486
//        -  Materialize a VIEW or CTE                         tag-select-0488
// *  DISTINCT ORDER BY -> GROUP BY optimization           tag-select-0500
// *  Set up for ORDER BY                                  tag-select-0600
// *  Create output table                                  tag-select-0630
// *  Prepare registers for LIMIT                          tag-select-0650
// *  Setup for DISTINCT                                   tag-select-0680
// *  Generate code for non-aggregate and non-GROUP BY     tag-select-0700
// *  Generate code for aggregate and/or GROUP BY          tag-select-0800
//     +  GROUP BY queries                                   tag-select-0810
//     +  non-GROUP BY queries                               tag-select-0820
//        -  Special case of count() w/o GROUP BY              tag-select-0821
//        -  General case of non-GROUP BY aggregates           tag-select-0822
// *  Sort results, as needed                              tag-select-0900
// *  Internal self-checks                                 tag-select-1000
I32 sqlite3Select(CParse *pParse, CSelect *p, CSelectDest *pDest)
{
  if (SqStackLow) {
    sqlite3ErrorMsg(pParse,SQ_TOO_DEEP);
    return 1;
  }
  U8 *sq_t1;
  CSelect *sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  I64 sq_t7;
  U8 *sq_t8;
  I64 sq_t9;
  I64 i;
  I64 j;  //Loop counters
  CWhereInfo *pWInfo;  //Return from sqlite3WhereBegin()
  CVdbe *v;  //The virtual machine under construction
  I64 isAgg;  //True for select lists like "count(*)"
  CExprList *pEList = 0;  //List of columns to extract.
  CSrcList *pTabList;  //List of tables to select from
  CExpr *pWhere;  //The WHERE clause.  May be NULL
  CExprList *pGroupBy;  //The GROUP BY clause.  May be NULL
  CExpr *pHaving;  //The HAVING clause.  May be NULL
  CAggInfo *pAggInfo = 0;  //Aggregate information
  I64 rc = 1;  //Value to return from this function
  CDistinctCtx sDistinct;  //Info on how to code the DISTINCT keyword
  CSortCtx sSort;  //Info on how to code the ORDER BY clause
  I64 iEnd;  //Address of the end of the query
  Csqlite3 *db;  //The database connection
  CExprList *pMinMaxOrderBy = 0;  //Added ORDER BY for min/max queries
  I64 minMaxFlag;  //Flag for min/max queries

  db = pParse->db;
  //assert( pParse==db->pParse );
  v = sqlite3GetVdbe(pParse);
  if (p == 0 || pParse->nErr) {
    return 1;
  }
  //assert( db->mallocFailed==0 );
  if (0) {
    return 1;
  }

  // tag-select-0100
  //assert( p->pOrderBy==0 || pDest->eDest!=SRT_DistFifo );
  //assert( p->pOrderBy==0 || pDest->eDest!=SRT_Fifo );
  //assert( p->pOrderBy==0 || pDest->eDest!=SRT_DistQueue );
  //assert( p->pOrderBy==0 || pDest->eDest!=SRT_Queue );
  if (pDest->eDest <= 4) {
    //assert(pDest->eDest==SRT_Exists     || pDest->eDest==SRT_Discard ||
    //           pDest->eDest==SRT_DistQueue  || pDest->eDest==SRT_DistFifo );
    // All of these destinations are also able to ignore the ORDER BY clause
    if (p->pOrderBy) {
      selectOmitOrderBy(pParse,p);
    }
    // Do not ignore DISTINCT for an EXISTS subquery with an OFFSET clause.
    //In this case the OFFSET must be applied after duplicates are discarded,
    //so the DISTINCT is required.  Likewise, do not ignore DISTINCT for a
    //trigger step (SRT_Discard) with a LIMIT, since the DISTINCT then
    //determines which rows are computed, and computing a row can have
    //side effects such as RAISE().
    if ((pDest->eDest != SRT_Exists || (p->pLimit != 0 && p->pLimit->pRight == 0)) &&
        (pDest->eDest != SRT_Discard || p->pLimit == 0)) {
      p->selFlags &= 0xFFFFFFFE;
    }
  }
  sqlite3SelectPrep(pParse,p,0);
  if (pParse->nErr) {
    goto select_end;
  }
  //assert( db->mallocFailed==0 );
  //assert( p->pEList!=0 );

  // If the SF_UFSrcCheck flag is set, then this function is being called
  //as part of populating the temp table for an UPDATE...FROM statement.
  //In this case, it is an error if the target object (pSrc->a[0]) name
  //or alias is duplicated within FROM clause (pSrc->a[1..n]).

  //Postgres disallows this case too. The reason is that some other
  //systems handle this case differently, and not all the same way,
  //which is just confusing. To avoid this, we follow PG's lead and
  //disallow it altogether.
  if (p->selFlags & SF_UFSrcCheck) {
    CSrcItem *p0 = &p->pSrc->a[0];
    if (sameSrcAlias(p0,p->pSrc)) {
      if (p0->zAlias) {
        sq_t1 = p0->zAlias;
      } else {
        sq_t1 = p0->pSTab->zName;
      }
      sqlite3ErrorMsg(pParse,"target object/alias may not appear in FROM clause: %s",sq_t1);
      goto select_end;
    }

    // Clear the SF_UFSrcCheck flag. The check has already been performed,
    //and leaving this flag set can cause errors if a compound sub-query
    //in p->pSrc is flattened into this query and this function called
    //again as part of compound SELECT processing.
    p->selFlags &= 0xFF7FFFFF;
  }

  if (pDest->eDest == SRT_Output) {
    sqlite3GenerateColumnNames(pParse,p);
  }

  if (sqlite3WindowRewrite(pParse,p)) {
    //assert( pParse->nErr );
    goto select_end;
  }

  // SQLITE_OMIT_WINDOWFUNC
  pTabList = p->pSrc;
  isAgg = (p->selFlags & SF_Aggregate) != 0;
  MemSet(&sSort,0,sizeof(CSortCtx));
  sSort.pOrderBy = p->pOrderBy;

  // Try to do various optimizations (flattening subqueries, and strength
  //reduction of join operators) in the FROM clause up into the main query
  //tag-select-0200
  for (i = 0; !p->pPrior && i < pTabList->nSrc; i++) {
    CSrcItem *pItem = &pTabList->a[i];
    CSelect *pSub;
    if (pItem->fg.isSubquery) {
      sq_t2 = pItem->u4.pSubq->pSelect;
    } else {
      sq_t2 = 0;
    }
    pSub = sq_t2;
    CTable *pTab = pItem->pSTab;

    // The expander should have already created transient Table objects
    //even for FROM clause elements such as subqueries that do not correspond
    //to a real table
    //assert( pTab!=0 );

    // Try to simplify joins:

    //     LEFT JOIN  ->  JOIN
    //    RIGHT JOIN  ->  JOIN
    //     FULL JOIN  ->  RIGHT JOIN

    //If terms of the i-th table are used in the WHERE clause in such a
    //way that the i-th table cannot be the NULL row of a join, then
    //perform the appropriate simplification. This is called
    //"OUTER JOIN strength reduction" in the SQLite documentation.
    //tag-select-0220
    if ((pItem->fg.jointype & (JT_LEFT | JT_LTORJ)) != 0 && sqlite3ExprImpliesNonNullRow(p->pWhere,
        pItem->iCursor,pItem->fg.jointype & JT_LTORJ) && (db->dbOptFlags & (1 << (14 - 1))) == 0) {
      if (pItem->fg.jointype & JT_LEFT) {
        if (pItem->fg.jointype & JT_RIGHT) {
          pItem->fg.jointype &= -9;
        } else {
          pItem->fg.jointype &= ~(JT_LEFT | JT_OUTER);
          unsetJoinExpr(p->pWhere,pItem->iCursor,0);
        }
      }
      if (pItem->fg.jointype & JT_LTORJ) {
        for (j = i + 1; j < pTabList->nSrc; j++) {
          CSrcItem *pI2 = &pTabList->a[j];
          if (pI2->fg.jointype & JT_RIGHT) {
            if (pI2->fg.jointype & JT_LEFT) {
              pI2->fg.jointype &= -17;
            } else {
              pI2->fg.jointype &= ~(JT_RIGHT | JT_OUTER);
              unsetJoinExpr(p->pWhere,pI2->iCursor,1);
            }
          }
        }
        for (j = pTabList->nSrc - 1; j >= 0; j--) {
          pI2 = &pTabList->a[j];
          pI2->fg.jointype &= -65;
          if ((pI2->fg.jointype & (JT_LEFT | JT_RIGHT)) == 0) {
            clearOuterOnExpr(p->pWhere,pI2->iCursor);
            unwrapIfNullRow(pParse,p,pI2->iCursor);
          }
          if (pI2->fg.jointype & JT_RIGHT) {
            break;
          }
        }
      }
    }

    // No further action if this term of the FROM clause is not a subquery
    if (pSub == 0) {
      continue;
    }

    // Catch mismatch in the declared columns of a view and the number of
    //columns in the SELECT on the RHS
    if (pTab->nCol != pSub->pEList->nExpr) {
      sqlite3ErrorMsg(pParse,"expected %d columns for '%s' but got %d",pTab->nCol,pTab->zName,
          pSub->pEList->nExpr);
      goto select_end;
    }

    // Do not attempt the usual optimizations (flattening and ORDER BY
    //elimination) on a MATERIALIZED common table expression because
    //a MATERIALIZED common table expression is an optimization fence.
    if (pItem->fg.isCte && pItem->u2.pCteUse->eM10d == M10d_Yes) {
      continue;
    }

    // Do not try to flatten an aggregate subquery.

    //Flattening an aggregate subquery is only possible if the outer query
    //is not a join.  But if the outer query is not a join, then the subquery
    //will be implemented as a co-routine and there is no advantage to
    //flattening in that case.
    if ((pSub->selFlags & SF_Aggregate) != 0) {
      continue;
    }
    //assert( pSub->pGroupBy==0 );

    // tag-select-0230:
    //If a FROM-clause subquery has an ORDER BY clause that is not
    //really doing anything, then delete it now so that it does not
    //interfere with query flattening.  See the discussion at
    //https://sqlite.org/forum/forumpost/2d76f2bcf65d256a

    //Beware of these cases where the ORDER BY clause may not be safely
    //omitted:

    //   (1)   There is also a LIMIT clause
    //   (2)   The subquery was added to help with window-function
    //         processing
    //   (3)   The subquery is in the FROM clause of an UPDATE
    //   (4)   The outer query uses an aggregate function other than
    //         the built-in count(), min(), or max().
    //   (5)   The ORDER BY isn't going to accomplish anything because
    //         one of:
    //           (a)  The outer query has a different ORDER BY clause
    //           (b)  The subquery is part of a join
    //         See forum post 062d576715d277c8
    //   (6)   The subquery is not a recursive CTE.  ORDER BY has a different
    //         meaning for recursive CTEs and this optimization does not
    //         apply.

    //Also retain the ORDER BY if the OmitOrderBy optimization is disabled.
    if (pSub->pOrderBy != 0 && (p->pOrderBy != 0 || pTabList->nSrc > 1) && pSub->pLimit == 0 &&
        (pSub->selFlags & (SF_OrderByReqd | SF_Recursive)) == 0 &&
            (p->selFlags & SF_OrderByReqd) == 0 && (db->dbOptFlags & (1 << (19 - 1))) == 0) {
      selectOmitOrderBy(pParse,pSub);
    }

    // If the outer query contains a "complex" result set (that is,
    //if the result set of the outer query uses functions or subqueries)
    //and if the subquery contains an ORDER BY clause and if
    //it will be implemented as a co-routine, then do not flatten.  This
    //restriction allows SQL constructs like this:

    // SELECT expensive_function(x)
    //   FROM (SELECT x FROM tab ORDER BY y LIMIT 10);

    //The expensive_function() is only computed on the 10 rows that
    //are output, rather than every row of the table.

    //The requirement that the outer query have a complex result set
    //means that flattening does occur on simpler SQL constraints without
    //the expensive_function() like:

    // SELECT x FROM (SELECT x FROM tab ORDER BY y LIMIT 10);
    if (pSub->pOrderBy != 0 && i == 0 && (p->selFlags & SF_ComplexResult) != 0 &&
        (pTabList->nSrc == 1 || (pTabList->a[1].fg.jointype & (JT_OUTER | JT_CROSS)) != 0)) {
      continue;
    }

    // tag-select-0240
    if (flattenSubquery(pParse,p,i,isAgg)) {
      if (pParse->nErr) {
        goto select_end;
      }
      // This subquery can be absorbed into its parent.
      i = -1;
    }
    pTabList = p->pSrc;
    if (db->mallocFailed) {
      goto select_end;
    }
    if (!(pDest->eDest <= 6)) {
      sSort.pOrderBy = p->pOrderBy;
    }
  }

  // Handle compound SELECT statements using the separate multiSelect()
  //procedure.  tag-select-0300
  if (p->pPrior) {
    rc = multiSelect(pParse,p,pDest);

    if (p->pNext == 0) {
      sqlite3VdbeExplainPop(pParse);
    }
    return rc;
  }

  // If there may be an "EXISTS (SELECT ...)" in the WHERE clause, attempt
  //to change it into a join.
  if (pParse->bHasExists && (db->dbOptFlags & (1 << (31 - 1))) == 0) {
    existsToJoin(pParse,p,p->pWhere);
    pTabList = p->pSrc;
  }

  // Do the WHERE-clause constant propagation optimization if this is
  //a join.  No need to spend time on this operation for non-join queries
  //as the equivalent optimization will be handled by query planner in
  //sqlite3WhereBegin().  tag-select-0330
  if (p->pWhere != 0 && p->pWhere->op == SQTK_AND && (db->dbOptFlags & (1 << (16 - 1))) == 0 &&
      propagateConstants(pParse,p)) {
  } else {
  }

  // tag-select-0350
  if ((db->dbOptFlags & ((1 << (1 - 1)) | (1 << (10 - 1)))) == 0 && countOfViewOptimization(pParse,
      p)) {
    if (db->mallocFailed) {
      goto select_end;
    }
    pTabList = p->pSrc;
  }

  // Loop over all terms in the FROM clause and do two things for each term:

  //  (1) Authorize unreferenced tables
  //  (2) Generate code for all sub-queries

  //tag-select-0400
  for (i = 0; i < pTabList->nSrc; i++) {
    pItem = &pTabList->a[i];
    CSrcItem *pPrior;
    CSelectDest dest;
    CSubquery *pSubq;
    U8 *zSavedAuthContext;

    // Authorized unreferenced tables.  tag-select-0410

    //Issue SQLITE_READ authorizations with a fake column name for any
    //tables that are referenced but from which no values are extracted.
    //Examples of where these kinds of null SQLITE_READ authorizations
    //would occur:

    //    SELECT count(*) FROM t1;   -- SQLITE_READ t1.""
    //    SELECT t1.* FROM t1, t2;   -- SQLITE_READ t2.""

    //The fake column name is an empty string.  It is possible for a table to
    //have a column named by the empty string, in which case there is no way to
    //distinguish between an unreferenced table and an actual reference to the
    //"" column. The original design was for the fake column name to be a NULL,
    //which would be unambiguous.  But legacy authorization callbacks might
    //assume the column name is non-NULL and segfault.  The use of an empty
    //string for the fake column name seems safer.
    if (pItem->colUsed == 0 && pItem->zName != 0) {
      U8 *zDb;
      if (pItem->fg.fixedSchema) {
        I64 iDb = sqlite3SchemaToIndex(pParse->db,pItem->u4.pSchema);
        zDb = db->aDb[iDb].zDbSName;
      } else if (pItem->fg.isSubquery) {
        zDb = 0;
      } else {
        zDb = pItem->u4.zDatabase;
      }
    }

    // Generate code for all sub-queries in the FROM clause
    if (pItem->fg.isSubquery == 0) {
      continue;
    }
    pSubq = pItem->u4.pSubq;
    //assert( pSubq!=0 );
    pSub = pSubq->pSelect;

    // The code for a subquery should only be generated once.
    if (pSubq->addrFillSub != 0) {
      continue;
    }

    // Increment Parse.nHeight by the height of the largest expression
    //tree referred to by this, the parent select. The child select
    //may contain expression trees of at most
    //(SQLITE_MAX_EXPR_DEPTH-Parse.nHeight) height. This is a bit
    //more conservative than necessary, but much easier than enforcing
    //an exact limit.
    pParse->nHeight += sqlite3SelectExprHeight(p);

    // Make copies of constant WHERE-clause terms in the outer query down
    //inside the subquery.  This can help the subquery to run more efficiently.
    //This is the "predicate push-down optimization".  tag-select-0420
    if ((db->dbOptFlags & (1 << (13 - 1))) == 0 && (pItem->fg.isCte == 0 ||
        (pItem->u2.pCteUse->eM10d != M10d_Yes && pItem->u2.pCteUse->nUse < 2)) &&
            pushDownWhereTerms(pParse,pSub,p->pWhere,pTabList,i)) {
      //assert( pSubq->pSelect && (pSub->selFlags & SF_PushDown)!=0 );
    } else {
    }

    // Convert unused result columns of the subquery into simple NULL
    //expressions, to avoid unneeded searching and computation.
    //tag-select-0440
    if ((db->dbOptFlags & (1 << (27 - 1))) == 0 && disableUnusedSubqueryResultColumns(pItem)) {
    }

    zSavedAuthContext = pParse->zAuthContext;
    pParse->zAuthContext = pItem->zName;

    // Generate byte-code to implement the subquery  tag-select-0480
    if (fromClauseTermCanBeCoroutine(pParse,pTabList,i,SqI32(p->selFlags))) {
      // Implement a co-routine that will return a single row of the result
      //set on each invocation.  tag-select-0482
      I64 addrTop = sqlite3VdbeCurrentAddr(v) + 1;

      pSubq->regReturn = SqI32(++pParse->nMem);
      sqlite3VdbeAddOp3(v,OP_InitCoroutine,pSubq->regReturn,0,addrTop);
      pSubq->addrFillSub = addrTop;
      sqlite3SelectDestInit(&dest,SRT_Coroutine,pSubq->regReturn);
      sqlite3VdbeExplain(pParse,1,"CO-ROUTINE %!S",pItem);
      sqlite3Select(pParse,pSub,&dest);
      pItem->pSTab->nRowLogEst = pSub->nSelectRow;
      pItem->fg.viaCoroutine = 1;
      pSubq->regResult = dest.iSdst;
      sqlite3VdbeEndCoroutine(v,pSubq->regReturn);
      sqlite3VdbeJumpHere(v,addrTop - 1);
      sqlite3ClearTempRegCache(pParse);
    } else if (pItem->fg.isCte && pItem->u2.pCteUse->addrM9e > 0) {
      // This is a CTE for which materialization code has already been
      //generated.  Invoke the subroutine to compute the materialization,
      //then make the pItem->iCursor be a copy of the ephemeral table that
      //holds the result of the materialization. tag-select-0484
      CCteUse *pCteUse = pItem->u2.pCteUse;
      // The materialization is computed once per run of the statement or
      //trigger program and does not change after that.  So the subroutine
      //call and the OP_OpenDup are needed on the first pass only.  The
      //OP_NullRow runs on every pass and leaves the duplicate cursor not
      //positioned on a row, as OP_OpenDup does.
      I64 addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
      sqlite3VdbeAddOp2(v,OP_Gosub,pCteUse->regRtn,pCteUse->addrM9e);
      if (pItem->iCursor != pCteUse->iCur) {
        sqlite3VdbeAddOp2(v,OP_OpenDup,pItem->iCursor,pCteUse->iCur);
      }
      sqlite3VdbeJumpHere(v,addrOnce);
      if (pItem->iCursor != pCteUse->iCur) {
        sqlite3VdbeAddOp1(v,OP_NullRow,pItem->iCursor);
      }
      pSub->nSelectRow = pCteUse->nRowEst;
    } else if ((pPrior = isSelfJoinView(pTabList,pItem,0,i)) != 0) {
      // This view has already been materialized by a prior entry in
      //this same FROM clause.  Reuse it.  tag-select-0486
      CSubquery *pPriorSubq;
      //assert( pPrior->fg.isSubquery );
      pPriorSubq = pPrior->u4.pSubq;
      //assert( pPriorSubq!=0 );
      if (pPriorSubq->addrFillSub) {
        sqlite3VdbeAddOp2(v,OP_Gosub,pPriorSubq->regReturn,pPriorSubq->addrFillSub);
      }
      sqlite3VdbeAddOp2(v,OP_OpenDup,pItem->iCursor,pPrior->iCursor);
      pSub->nSelectRow = pPriorSubq->pSelect->nSelectRow;
    } else {
      // Materialize the view.  If the view is not correlated, generate a
      //subroutine to do the materialization so that subsequent uses of
      //the same view can reuse the materialization.  tag-select-0488
      I64 topAddr;
      I64 onceAddr = 0;

      pSubq->regReturn = SqI32(++pParse->nMem);
      topAddr = sqlite3VdbeAddOp0(v,OP_Goto);
      pSubq->addrFillSub = topAddr + 1;
      pItem->fg.isMaterialized = 1;
      if (pItem->fg.isCorrelated == 0) {
        // If the subquery is not correlated and if we are not inside of
        //a trigger, then we only need to compute the value of the subquery
        //once.
        onceAddr = sqlite3VdbeAddOp0(v,OP_Once);
      } else {
      }
      sqlite3SelectDestInit(&dest,SRT_EphemTab,pItem->iCursor);

      sqlite3VdbeExplain(pParse,1,"MATERIALIZE %!S",pItem);
      sqlite3Select(pParse,pSub,&dest);
      pItem->pSTab->nRowLogEst = pSub->nSelectRow;
      if (onceAddr) {
        sqlite3VdbeJumpHere(v,onceAddr);
      }
      sqlite3VdbeAddOp2(v,OP_Return,pSubq->regReturn,topAddr + 1);
      sqlite3VdbeJumpHere(v,topAddr);
      sqlite3ClearTempRegCache(pParse);
      if (pItem->fg.isCte && pItem->fg.isCorrelated == 0) {
        pCteUse = pItem->u2.pCteUse;
        pCteUse->addrM9e = pSubq->addrFillSub;
        pCteUse->regRtn = pSubq->regReturn;
        pCteUse->iCur = pItem->iCursor;
        pCteUse->nRowEst = pSub->nSelectRow;
      }
    }
    if (db->mallocFailed) {
      goto select_end;
    }
    pParse->nHeight -= sqlite3SelectExprHeight(p);
    pParse->zAuthContext = zSavedAuthContext;
  }

  // Various elements of the SELECT copied into local variables for
  //convenience
  pEList = p->pEList;
  pWhere = p->pWhere;
  pGroupBy = p->pGroupBy;
  pHaving = p->pHaving;
  sDistinct.isTnct = (p->selFlags & SF_Distinct) != 0;

  // tag-select-0500

  //If the query is DISTINCT with an ORDER BY but is not an aggregate, and
  //if the select-list is the same as the ORDER BY list, then this query
  //can be rewritten as a GROUP BY. In other words, this:

  //    SELECT DISTINCT xyz FROM ... ORDER BY xyz

  //is transformed to:

  //    SELECT xyz FROM ... GROUP BY xyz ORDER BY xyz

  //The second form is preferred as a single index (or temp-table) may be
  //used for both the ORDER BY and DISTINCT processing. As originally
  //written the query must use a temp-table for at least one of the ORDER
  //BY and DISTINCT, and an index or separate temp-table for the other.
  if ((p->selFlags & (SF_Distinct | SF_Aggregate)) == SF_Distinct && sqlite3CopySortOrder(pEList,
      sSort.pOrderBy) && sqlite3ExprListCompare(pEList,sSort.pOrderBy,-1) == 0 &&
          (db->dbOptFlags & (1 << (3 - 1))) == 0 && p->pWin == 0) {
    p->selFlags &= 0xFFFFFFFE;
    pGroupBy = p->pGroupBy = sqlite3ExprListDup(db,pEList,0);
    if (pGroupBy) {
      for (i = 0; i < pGroupBy->nExpr; i++) {
        pGroupBy->a[i].u.x.iOrderByCol = i + 1;
      }
    }
    p->selFlags |= SF_Aggregate;
    // Notice that even thought SF_Distinct has been cleared from p->selFlags,
    //the sDistinct.isTnct is still set.  Hence, isTnct represents the
    //original setting of the SF_Distinct flag, not the current setting
    //assert( sDistinct.isTnct );
    sDistinct.isTnct = 2;

  }

  // If there is an ORDER BY clause, then create an ephemeral index to
  //do the sorting.  But this sorting ephemeral index might end up
  //being unused if the data can be extracted in pre-sorted order.
  //If that is the case, then the OP_OpenEphemeral instruction will be
  //changed to an OP_Noop once we figure out that the sorting index is
  //not needed.  The sSort.addrSortIndex variable is used to facilitate
  //that change.  tag-select-0600
  if (sSort.pOrderBy) {
    CKeyInfo *pKeyInfo;
    pKeyInfo = sqlite3KeyInfoFromExprList(pParse,sSort.pOrderBy,0,pEList->nExpr);
    sSort.iECursor = pParse->nTab++;
    sSort.addrSortIndex = sqlite3VdbeAddOp4(v,OP_OpenEphemeral,sSort.iECursor,
        sSort.pOrderBy->nExpr + 1 + pEList->nExpr,0,pKeyInfo(U8 *),P4_KEYINFO);
  } else {
    sSort.addrSortIndex = -1;
  }

  // If the output is destined for a temporary table, open that table.
  //tag-select-0630
  if (pDest->eDest == SRT_EphemTab) {
    sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pDest->iSDParm,pEList->nExpr);
    if (p->selFlags & SF_NestedFrom) {
      // Delete or NULL-out result columns that will never be used
      I64 ii;
      for (ii = pEList->nExpr - 1; ii > 0 && pEList->a[ii].fg.bUsed == 0; ii--) {
        sqlite3ExprDelete(db,pEList->a[ii].pExpr);
        sqlite3DbFree(db,pEList->a[ii].zEName);
        pEList->nExpr--;
      }
      for (ii = 0; ii < pEList->nExpr; ii++) {
        if (pEList->a[ii].fg.bUsed == 0) {
          pEList->a[ii].pExpr->op = SQTK_NULL;
        }
      }
    }
  }

  // Set the limiter.  tag-select-0650
  iEnd = sqlite3VdbeMakeLabel(pParse);
  if ((p->selFlags & SF_FixedLimit) == 0) {
    p->nSelectRow = 320;  //4 billion rows
  }
  if (p->pLimit) {
    computeLimitRegisters(pParse,p,iEnd);
  }
  if (p->iLimit == 0 && sSort.addrSortIndex >= 0) {
    sqlite3VdbeChangeOpcode(v,sSort.addrSortIndex,OP_SorterOpen);
    sSort.sortFlags |= SORTFLAG_UseSorter;
  }

  // Open an ephemeral index to use for the distinct set. tag-select-0680
  if (p->selFlags & SF_Distinct) {
    sDistinct.tabTnct = pParse->nTab++;
    sDistinct.addrTnct = sqlite3VdbeAddOp4(v,OP_OpenEphemeral,sDistinct.tabTnct,0,0,
        sqlite3KeyInfoFromExprList(pParse,p->pEList,0,0)(U8 *),P4_KEYINFO);
    sqlite3VdbeChangeP5(v,BTREE_UNORDERED);
    sDistinct.eTnctType = WHERE_DISTINCT_UNORDERED;
  } else {
    sDistinct.eTnctType = WHERE_DISTINCT_NOOP;
  }

  if (!isAgg && pGroupBy == 0) {
    // No aggregate functions and no GROUP BY clause.  tag-select-0700
    I64 wctrlFlags;
    if (sDistinct.isTnct) {
      sq_t3 = WHERE_WANT_DISTINCT;
    } else {
      sq_t3 = 0;
    }
    wctrlFlags = sq_t3 | (p->selFlags & SF_FixedLimit);
    CWindow *pWin = p->pWin;  //Main window object (or NULL)
    if (pWin) {
      sqlite3WindowCodeInit(pParse,p);
    }
    //assert( WHERE_USE_LIMIT==SF_FixedLimit );

    // Begin the database scan.
    pWInfo = sqlite3WhereBegin(pParse,pTabList,pWhere,sSort.pOrderBy,p->pEList,p,wctrlFlags,
        p->nSelectRow);
    if (pWInfo == 0) {
      goto select_end;
    }
    if (sqlite3WhereOutputRowCount(pWInfo) < p->nSelectRow) {
      p->nSelectRow = sqlite3WhereOutputRowCount(pWInfo);
      if (pDest->eDest <= SRT_DistQueue && pDest->eDest >= SRT_DistFifo) {
        // TUNING: For a UNION CTE, because UNION is implies DISTINCT,
        //reduce the estimated output row count by 8 (LogEst 30).
        //Search for tag-20250414a to see other cases
        p->nSelectRow -= 30;
      }
    }
    if (sDistinct.isTnct && sqlite3WhereIsDistinct(pWInfo)) {
      sDistinct.eTnctType = sqlite3WhereIsDistinct(pWInfo);
    }
    if (sSort.pOrderBy) {
      sSort.nOBSat = sqlite3WhereIsOrdered(pWInfo);
      sSort.labelOBLopt = sqlite3WhereOrderByLimitOptLabel(pWInfo);
      if (sSort.nOBSat == sSort.pOrderBy->nExpr) {
        sSort.pOrderBy = 0;
      }
    }

    // If sorting index that was created by a prior OP_OpenEphemeral
    //instruction ended up not being needed, then change the OP_OpenEphemeral
    //into an OP_Noop.
    if (sSort.addrSortIndex >= 0 && sSort.pOrderBy == 0) {
      sqlite3VdbeChangeToNoop(v,sSort.addrSortIndex);
    }

    //assert( p->pEList==pEList );
    if (pWin) {
      I64 addrGosub = sqlite3VdbeMakeLabel(pParse);
      I64 iCont = sqlite3VdbeMakeLabel(pParse);
      I64 iBreak = sqlite3VdbeMakeLabel(pParse);
      I64 regGosub = SqI32(++pParse->nMem);

      sqlite3WindowCodeStep(pParse,p,pWInfo,regGosub,addrGosub);

      sqlite3VdbeAddOp2(v,OP_Goto,0,iBreak);
      sqlite3VdbeResolveLabel(v,addrGosub);
      sSort.labelOBLopt = 0;
      selectInnerLoop(pParse,p,-1,&sSort,&sDistinct,pDest,iCont,iBreak);
      sqlite3VdbeResolveLabel(v,iCont);
      sqlite3VdbeAddOp1(v,OP_Return,regGosub);
      sqlite3VdbeResolveLabel(v,iBreak);
    } else {
      // SQLITE_OMIT_WINDOWFUNC
      // Use the standard inner loop.
      selectInnerLoop(pParse,p,-1,&sSort,&sDistinct,pDest,sqlite3WhereContinueLabel(pWInfo),
          sqlite3WhereBreakLabel(pWInfo));

      // End the database scan loop.
      sqlite3WhereEnd(pWInfo);
    }
  } else {
    // This case is for when there exist aggregate functions or a GROUP BY
    //clause or both.  tag-select-0800
    CNameContext sNC;  //Name context for processing aggregate information
    I64 iAMem;  //First Mem address for storing current GROUP BY
    I64 iBMem;  //First Mem address for previous GROUP BY
    I64 iUseFlag;
    // Mem address holding flag indicating that at least
    //one row of the input to the aggregator has been
    //processed
    I64 iAbortFlag;  //Mem address which causes query abort if positive
    I64 groupBySort;  //Rows come from source in GROUP BY order
    I64 addrEnd;  //End of processing for this SELECT
    I64 sortPTab = 0;  //Pseudotable used to decode sorting results
    I64 sortOut = 0;  //Output register from the sorter
    I64 orderByGrp = 0;  //True if the GROUP BY and ORDER BY are the same

    // Remove any and all aliases between the result set and the
    //GROUP BY clause.
    if (pGroupBy) {
      I64 k;  //Loop counter
      CExprList_item *pItem2;  //For looping over expression in a list

      for (k = p->pEList->nExpr,pItem2 = p->pEList->a; k > 0; k--,pItem2++) {
        pItem2->u.x.iAlias = 0;
      }
      for (k = pGroupBy->nExpr,pItem2 = pGroupBy->a; k > 0; k--,pItem2++) {
        pItem2->u.x.iAlias = 0;
      }
      //assert( 66==sqlite3LogEst(100) );
      if (p->nSelectRow > 66) {
        p->nSelectRow = 66;
      }

      // If there is both a GROUP BY and an ORDER BY clause and they are
      //identical, then it may be possible to disable the ORDER BY clause
      //on the grounds that the GROUP BY will cause elements to come out
      //in the correct order. It also may not - the GROUP BY might use a
      //database index that causes rows to be grouped together as required
      //but not actually sorted. Either way, record the fact that the
      //ORDER BY and GROUP BY clauses are the same by setting the orderByGrp
      //variable.
      if (sqlite3CopySortOrder(pGroupBy,sSort.pOrderBy) && sqlite3ExprListCompare(pGroupBy,
          sSort.pOrderBy,-1) == 0) {
        orderByGrp = 1;
      }
    } else {
      //assert( 0==sqlite3LogEst(1) );
      p->nSelectRow = 0;
    }

    // Create a label to jump to when we want to abort the query
    addrEnd = sqlite3VdbeMakeLabel(pParse);

    // Convert TK_COLUMN nodes into TK_AGG_COLUMN and make entries in
    //sAggInfo for all TK_AGG_FUNCTION nodes in expressions of the
    //SELECT statement.
    pAggInfo = sqlite3DbMallocZero(db,sizeof(CAggInfo));
    if (pAggInfo) {
      sqlite3ParserAddCleanup(pParse,&agginfoFree,pAggInfo);
    }
    if (db->mallocFailed) {
      goto select_end;
    }
    pAggInfo->selId = p->selId;

    MemSet(&sNC,0,sizeof(CNameContext));
    sNC.pParse = pParse;
    sNC.pSrcList = pTabList;
    sNC.uNC.pAggInfo = pAggInfo;
    if (pGroupBy) {
      sq_t4 = pGroupBy->nExpr;
    } else {
      sq_t4 = 0;
    }
    pAggInfo->nSortingColumn = sq_t4;
    pAggInfo->pGroupBy = pGroupBy;
    sqlite3ExprAnalyzeAggList(&sNC,pEList);
    sqlite3ExprAnalyzeAggList(&sNC,sSort.pOrderBy);
    if (pHaving) {
      if (pGroupBy && (db->dbOptFlags & (1 << (33 - 1))) == 0) {
        //assert( pWhere==p->pWhere );
        //assert( pHaving==p->pHaving );
        //assert( pGroupBy==p->pGroupBy );
        havingToWhere(pParse,p);
        pWhere = p->pWhere;
      }
      sqlite3ExprAnalyzeAggregates(&sNC,pHaving);
    }
    pAggInfo->nAccumulator = pAggInfo->nColumn;
    if (p->pGroupBy == 0 && p->pHaving == 0 && pAggInfo->nFunc == 1) {
      minMaxFlag = minMaxQuery(db,pAggInfo->aFunc[0].pFExpr,&pMinMaxOrderBy);
    } else {
      minMaxFlag = WHERE_ORDERBY_NORMAL;
    }
    analyzeAggFuncArgs(pAggInfo,&sNC);
    if (db->mallocFailed) {
      goto select_end;
    }

    // Processing for aggregates with GROUP BY is very different and
    //much more complex than aggregates without a GROUP BY.  tag-select-0810
    if (pGroupBy) {
      // Keying information for the group by clause
      I64 addr1;  //A-vs-B comparison jump
      I64 addrOutputRow;  //Start of subroutine that outputs a result row
      I64 regOutputRow;  //Return address register for output subroutine
      I64 addrSetAbort;  //Set the abort flag and return
      I64 addrTopOfLoop;  //Top of the input loop
      I64 addrSortingIdx;  //The OP_OpenEphemeral for the sorting index
      I64 addrReset;  //Subroutine for resetting the accumulator
      I64 regReset;  //Return address register for reset subroutine
      CExprList *pDistinct = 0;
      I64 distFlag = 0;
      I64 eDist = WHERE_DISTINCT_NOOP;

      if (pAggInfo->nFunc == 1 && pAggInfo->aFunc[0].iDistinct >= 0 &&
          pAggInfo->aFunc[0].pFExpr != 0 && (pAggInfo->aFunc[0].pFExpr->flags & 4096) == 0 &&
              pAggInfo->aFunc[0].pFExpr->x.pList != 0) {
        CExpr *pExpr = pAggInfo->aFunc[0].pFExpr->x.pList->a[0].pExpr;
        pExpr = sqlite3ExprDup(db,pExpr,0);
        pDistinct = sqlite3ExprListDup(db,pGroupBy,0);
        pDistinct = sqlite3ExprListAppend(pParse,pDistinct,pExpr);
        if (pDistinct) {
          sq_t5 = WHERE_WANT_DISTINCT | WHERE_AGG_DISTINCT;
        } else {
          sq_t5 = 0;
        }
        distFlag = sq_t5;
      }

      // If there is a GROUP BY clause we might need a sorting index to
      //implement it.  Allocate that sorting index now.  If it turns out
      //that we do not need it after all, the OP_SorterOpen instruction
      //will be converted into a Noop.
      pAggInfo->sortingIdx = pParse->nTab++;
      pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pGroupBy,0,pAggInfo->nColumn);
      addrSortingIdx = sqlite3VdbeAddOp4(v,OP_SorterOpen,pAggInfo->sortingIdx,
          SqI32(pAggInfo->nSortingColumn),0,pKeyInfo(U8 *),P4_KEYINFO);

      // Initialize memory locations used by GROUP BY aggregate processing
      iUseFlag = SqI32(++pParse->nMem);
      iAbortFlag = SqI32(++pParse->nMem);
      regOutputRow = SqI32(++pParse->nMem);
      addrOutputRow = sqlite3VdbeMakeLabel(pParse);
      regReset = SqI32(++pParse->nMem);
      addrReset = sqlite3VdbeMakeLabel(pParse);
      iAMem = pParse->nMem + 1;
      pParse->nMem += pGroupBy->nExpr;
      iBMem = pParse->nMem + 1;
      pParse->nMem += pGroupBy->nExpr;
      sqlite3VdbeAddOp2(v,OP_Integer,0,iAbortFlag);
      sqlite3VdbeAddOp3(v,OP_Null,0,iAMem,iAMem + pGroupBy->nExpr - 1);
      sqlite3ExprNullRegisterRange(pParse,iAMem,pGroupBy->nExpr);

      // Begin a loop that will extract all source rows in GROUP BY order.
      //This might involve two separate loops with an OP_Sort in between, or
      //it might be a single loop that uses an index to extract information
      //in the right order to begin with.
      sqlite3VdbeAddOp2(v,OP_Gosub,regReset,addrReset);
      if (sDistinct.isTnct == 2) {
        sq_t6 = WHERE_DISTINCTBY;
      } else {
        sq_t6 = WHERE_GROUPBY;
      }
      if (orderByGrp) {
        sq_t7 = WHERE_SORTBYGROUP;
      } else {
        sq_t7 = 0;
      }
      pWInfo = sqlite3WhereBegin(pParse,pTabList,pWhere,pGroupBy,pDistinct,p,
          sq_t6 | sq_t7 | distFlag,0);
      if (pWInfo == 0) {
        sqlite3ExprListDelete(db,pDistinct);
        goto select_end;
      }
      if (pParse->pIdxEpr) {
        optimizeAggregateUseOfIndexedExpr(pParse,p,pAggInfo,&sNC);
      }
      assignAggregateRegisters(pParse,pAggInfo);
      eDist = sqlite3WhereIsDistinct(pWInfo);
      if (sqlite3WhereIsOrdered(pWInfo) == pGroupBy->nExpr) {
        // The optimizer is able to deliver rows in group by order so
        //we do not have to sort.  The OP_OpenEphemeral table will be
        //cancelled later because we still need to use the pKeyInfo
        groupBySort = 0;
      } else {
        // Rows are coming out in undetermined order.  We have to push
        //each row into a sorting index, terminate the first loop,
        //then loop over the sorting index in order to get the output
        //in sorted order
        I64 regBase;
        I64 regRecord;
        I64 nCol;
        I64 nGroupBy;

        if (sDistinct.isTnct && (p->selFlags & 1) == 0) {
          sq_t8 = "DISTINCT";
        } else {
          sq_t8 = "GROUP BY";
        }
        sqlite3VdbeExplain(pParse,0,"USE TEMP B-TREE FOR %s",sq_t8);

        groupBySort = 1;
        nGroupBy = pGroupBy->nExpr;
        nCol = nGroupBy;
        j = nGroupBy;
        for (i = 0; i < pAggInfo->nColumn; i++) {
          if (pAggInfo->aCol[i].iSorterColumn >= j) {
            nCol++;
            j++;
          }
        }
        regBase = sqlite3GetTempRange(pParse,nCol);
        sqlite3ExprCodeExprList(pParse,pGroupBy,regBase,0,0);
        j = nGroupBy;
        pAggInfo->directMode = 1;
        for (i = 0; i < pAggInfo->nColumn; i++) {
          CAggInfo_col *pCol = &pAggInfo->aCol[i];
          if (pCol->iSorterColumn >= j) {
            sqlite3ExprCode(pParse,pCol->pCExpr,j + regBase);
            j++;
          }
        }
        pAggInfo->directMode = 0;
        regRecord = sqlite3GetTempReg(pParse);
        sqlite3VdbeAddOp3(v,OP_MakeRecord,regBase,nCol,regRecord);
        sqlite3VdbeAddOp2(v,OP_SorterInsert,pAggInfo->sortingIdx,regRecord);
        sqlite3ReleaseTempReg(pParse,regRecord);
        sqlite3ReleaseTempRange(pParse,regBase,nCol);
        sqlite3WhereEnd(pWInfo);
        pAggInfo->sortingIdxPTab = sortPTab = pParse->nTab++;
        sortOut = sqlite3GetTempReg(pParse);
        sqlite3VdbeAddOp3(v,OP_OpenPseudo,sortPTab,sortOut,nCol);
        sqlite3VdbeAddOp2(v,OP_SorterSort,pAggInfo->sortingIdx,addrEnd);
        pAggInfo->useSortingIdx = 1;
      }

      // If there are entries in pAgggInfo->aFunc[] that contain subexpressions
      //that are indexed (and that were previously identified and tagged
      //in optimizeAggregateUseOfIndexedExpr()) then those subexpressions
      //must now be converted into a TK_AGG_COLUMN node so that the value
      //is correctly pulled from the index rather than being recomputed.
      if (pParse->pIdxEpr) {
        aggregateConvertIndexedExprRefToColumn(pAggInfo);

      }

      // If the index or temporary table used by the GROUP BY sort
      //will naturally deliver rows in the order required by the ORDER BY
      //clause, cancel the ephemeral table open coded earlier.

      //This is an optimization - the correct answer should result regardless.
      //Use the SQLITE_GroupByOrder flag with SQLITE_TESTCTRL_OPTIMIZER to
      //disable this optimization for testing purposes.
      if (orderByGrp && (db->dbOptFlags & (1 << (3 - 1))) == 0 && (groupBySort ||
          sqlite3WhereIsSorted(pWInfo))) {
        sSort.pOrderBy = 0;
        sqlite3VdbeChangeToNoop(v,sSort.addrSortIndex);
      }

      // Evaluate the current GROUP BY terms and store in b0, b1, b2...
      //(b0 is memory location iBMem+0, b1 is iBMem+1, and so forth)
      //Then compare the current GROUP BY terms against the GROUP BY terms
      //from the previous row currently stored in a0, a1, a2...
      addrTopOfLoop = sqlite3VdbeCurrentAddr(v);
      if (groupBySort) {
        sqlite3VdbeAddOp3(v,OP_SorterData,pAggInfo->sortingIdx,sortOut,sortPTab);
      }
      for (j = 0; j < pGroupBy->nExpr; j++) {
        I64 iOrderByCol = pGroupBy->a[j].u.x.iOrderByCol;

        if (groupBySort) {
          sqlite3VdbeAddOp3(v,OP_Column,sortPTab,j,iBMem + j);
        } else {
          pAggInfo->directMode = 1;
          sqlite3ExprCode(pParse,pGroupBy->a[j].pExpr,iBMem + j);
        }

        if (iOrderByCol) {
          CExpr *pX = p->pEList->a[iOrderByCol - 1].pExpr;
          CExpr *pBase = sqlite3ExprSkipCollateAndLikely(pX);
          while (pBase != 0 && pBase->op == SQTK_IF_NULL_ROW) {
            pX = pBase->pLeft;
            pBase = sqlite3ExprSkipCollateAndLikely(pX);
          }
          if (pBase != 0 && pBase->op != SQTK_AGG_COLUMN && pBase->op != SQTK_REGISTER) {
            sqlite3ExprToRegister(pX,iAMem + j);
          }
        }
      }
      sqlite3VdbeAddOp4(v,OP_Compare,iAMem,iBMem,pGroupBy->nExpr,sqlite3KeyInfoRef(pKeyInfo)(U8 *),
          P4_KEYINFO);
      addr1 = sqlite3VdbeCurrentAddr(v);
      sqlite3VdbeAddOp3(v,OP_Jump,addr1 + 1,0,addr1 + 1);

      // Generate code that runs whenever the GROUP BY changes.
      //Changes in the GROUP BY are detected by the previous code
      //block.  If there were no changes, this block is skipped.

      //This code copies current group by terms in b0,b1,b2,...
      //over to a0,a1,a2.  It then calls the output subroutine
      //and resets the aggregate accumulator registers in preparation
      //for the next GROUP BY batch.
      sqlite3VdbeAddOp2(v,OP_Gosub,regOutputRow,addrOutputRow);
      sqlite3ExprCodeMove(pParse,iBMem,iAMem,pGroupBy->nExpr);
      sqlite3VdbeAddOp2(v,OP_IfPos,iAbortFlag,addrEnd);
      sqlite3VdbeAddOp2(v,OP_Gosub,regReset,addrReset);

      // Update the aggregate accumulators based on the content of
      //the current row
      sqlite3VdbeJumpHere(v,addr1);
      updateAccumulator(pParse,iUseFlag,pAggInfo,eDist);
      sqlite3VdbeAddOp2(v,OP_Integer,1,iUseFlag);

      // End of the loop
      if (groupBySort) {
        sqlite3VdbeAddOp2(v,OP_SorterNext,pAggInfo->sortingIdx,addrTopOfLoop);
      } else {
        sqlite3WhereEnd(pWInfo);
        sqlite3VdbeChangeToNoop(v,addrSortingIdx);
      }
      sqlite3ExprListDelete(db,pDistinct);

      // Output the final row of result
      sqlite3VdbeAddOp2(v,OP_Gosub,regOutputRow,addrOutputRow);

      // Jump over the subroutines
      sqlite3VdbeGoto(v,addrEnd);

      // Generate a subroutine that outputs a single row of the result
      //set.  This subroutine first looks at the iUseFlag.  If iUseFlag
      //is less than or equal to zero, the subroutine is a no-op.  If
      //the processing calls for the query to abort, this subroutine
      //increments the iAbortFlag memory location before returning in
      //order to signal the caller to abort.
      addrSetAbort = sqlite3VdbeCurrentAddr(v);
      sqlite3VdbeAddOp2(v,OP_Integer,1,iAbortFlag);
      sqlite3VdbeAddOp1(v,OP_Return,regOutputRow);
      sqlite3VdbeResolveLabel(v,addrOutputRow);
      addrOutputRow = sqlite3VdbeCurrentAddr(v);
      sqlite3VdbeAddOp2(v,OP_IfPos,iUseFlag,addrOutputRow + 2);
      sqlite3VdbeAddOp1(v,OP_Return,regOutputRow);
      finalizeAggFunctions(pParse,pAggInfo);
      sqlite3ExprIfFalse(pParse,pHaving,addrOutputRow + 1,SQLITE_JUMPIFNULL);
      selectInnerLoop(pParse,p,-1,&sSort,&sDistinct,pDest,addrOutputRow + 1,addrSetAbort);
      sqlite3VdbeAddOp1(v,OP_Return,regOutputRow);

      // Generate a subroutine that will reset the group-by accumulator
      sqlite3VdbeResolveLabel(v,addrReset);
      resetAccumulator(pParse,pAggInfo);
      sqlite3VdbeAddOp2(v,OP_Integer,0,iUseFlag);
      sqlite3VdbeAddOp1(v,OP_Return,regReset);

      if (distFlag != 0 && eDist != WHERE_DISTINCT_NOOP) {
        CAggInfo_func *pF = &pAggInfo->aFunc[0];
        fixDistinctOpenEph(pParse,eDist,pF->iDistinct,pF->iDistAddr);
      }
    } else {
      // endif pGroupBy.  Begin aggregate queries without GROUP BY:
      // Aggregate functions without GROUP BY. tag-select-0820
      if ((pTab = isSimpleCount(p,pAggInfo)) != 0) {
        // tag-select-0821

        //If isSimpleCount() returns a pointer to a Table structure, then
        //the SQL statement is of the form:

        //  SELECT count(*) FROM <tbl>

        //where the Table structure returned represents table <tbl>.

        //This statement is so common that it is optimized specially. The
        //OP_Count instruction is executed either on the intkey table that
        //contains the data for table <tbl> or on one of its indexes. It
        //is better to execute the op on an index, as indexes are almost
        //always spread across less pages than their corresponding tables.
        iDb = sqlite3SchemaToIndex(pParse->db,pTab->pSchema);
        I64 iCsr = pParse->nTab++;  //Cursor to scan b-tree
        CIndex *pIdx;  //Iterator variable
        pKeyInfo = 0;  //Keyinfo for scanned index
        CIndex *pBest = 0;  //Best index found so far
        I64 iRoot = pTab->tnum;  //Root page of scanned b-tree

        sqlite3CodeVerifySchema(pParse,iDb);

        // Search for the index that has the lowest scan cost.

        //(2011-04-15) Do not do a full scan of an unordered index.

        //(2013-10-03) Do not count the entries in a partial index.

        //In practice the KeyInfo structure will not be used. It is only
        //passed to keep OP_OpenRead happy.
        if (!((pTab->tabFlags & 128) == 0)) {
          pBest = sqlite3PrimaryKeyIndex(pTab);
        }
        if (!p->pSrc->a[0].fg.notIndexed) {
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            if (pIdx->bUnordered == 0 && pIdx->szIdxRow < pTab->szTabRow &&
                pIdx->pPartIdxWhere == 0 && (!pBest || pIdx->szIdxRow < pBest->szIdxRow)) {
              pBest = pIdx;
            }
          }
        }
        if (pBest) {
          iRoot = pBest->tnum;
          pKeyInfo = sqlite3KeyInfoOfIndex(pParse,pBest);
        }

        // Open a read-only cursor, execute the OP_Count, close the cursor.
        sqlite3VdbeAddOp4Int(v,OP_OpenRead,iCsr,SqI32(iRoot),iDb,1);
        if (pKeyInfo) {
          sqlite3VdbeChangeP4(v,-1,pKeyInfo(U8 *),P4_KEYINFO);
        }
        assignAggregateRegisters(pParse,pAggInfo);
        sqlite3VdbeAddOp2(v,OP_Count,iCsr,pAggInfo->iFirstReg + pAggInfo->nColumn + 0);
        sqlite3VdbeAddOp1(v,OP_Close,iCsr);
        explainSimpleCount(pParse,pTab,pBest);
      } else {
        // The general case of an aggregate query without GROUP BY
        //tag-select-0822
        I64 regAcc = 0;  //"populate accumulators" flag
        pDistinct = 0;
        distFlag = 0;

        // If there are accumulator registers but no min() or max() functions
        //without FILTER clauses, allocate register regAcc. Register regAcc
        //will contain 0 the first time the inner loop runs, and 1 thereafter.
        //The code generated by updateAccumulator() uses this to ensure
        //that the accumulator registers are (a) updated only once if
        //there are no min() or max functions or (b) always updated for the
        //first row visited by the aggregate, so that they are updated at
        //least once even if the FILTER clause means the min() or max()
        //function visits zero rows.
        if (pAggInfo->nAccumulator) {
          for (i = 0; i < pAggInfo->nFunc; i++) {
            if ((pAggInfo->aFunc[i].pFExpr->flags & 0x1000000) != 0) {
              continue;
            }
            if (pAggInfo->aFunc[i].pFunc->funcFlags & SQLITE_FUNC_NEEDCOLL) {
              break;
            }
          }
          if (i == pAggInfo->nFunc) {
            regAcc = SqI32(++pParse->nMem);
            sqlite3VdbeAddOp2(v,OP_Integer,0,regAcc);
          }
        } else if (pAggInfo->nFunc == 1 && pAggInfo->aFunc[0].iDistinct >= 0) {
          //assert( ExprUseXList(pAggInfo->aFunc[0].pFExpr) );
          pDistinct = pAggInfo->aFunc[0].pFExpr->x.pList;
          if (pDistinct) {
            sq_t9 = WHERE_WANT_DISTINCT | WHERE_AGG_DISTINCT;
          } else {
            sq_t9 = 0;
          }
          distFlag = sq_t9;
        }
        assignAggregateRegisters(pParse,pAggInfo);

        // This case runs if the aggregate has no GROUP BY clause.  The
        //processing is much simpler since there is only a single row
        //of output.
        //assert( p->pGroupBy==0 );
        resetAccumulator(pParse,pAggInfo);

        // If this query is a candidate for the min/max optimization, then
        //minMaxFlag will have been previously set to either
        //WHERE_ORDERBY_MIN or WHERE_ORDERBY_MAX and pMinMaxOrderBy will
        //be an appropriate ORDER BY expression for the optimization.
        //assert( minMaxFlag==WHERE_ORDERBY_NORMAL || pMinMaxOrderBy!=0 );
        //assert( pMinMaxOrderBy==0 || pMinMaxOrderBy->nExpr==1 );

        pWInfo = sqlite3WhereBegin(pParse,pTabList,pWhere,pMinMaxOrderBy,pDistinct,p,
            minMaxFlag | distFlag,0);
        if (pWInfo == 0) {
          goto select_end;
        }
        eDist = sqlite3WhereIsDistinct(pWInfo);
        updateAccumulator(pParse,regAcc,pAggInfo,eDist);
        if (eDist != WHERE_DISTINCT_NOOP) {
          pF = pAggInfo->aFunc;
          if (pF) {
            fixDistinctOpenEph(pParse,eDist,pF->iDistinct,pF->iDistAddr);
          }
        }

        if (regAcc) {
          sqlite3VdbeAddOp2(v,OP_Integer,1,regAcc);
        }
        if (minMaxFlag) {
          sqlite3WhereMinMaxOptEarlyOut(v,pWInfo);
        }
        sqlite3WhereEnd(pWInfo);
        finalizeAggFunctions(pParse,pAggInfo);
      }

      sSort.pOrderBy = 0;
      sqlite3ExprIfFalse(pParse,pHaving,addrEnd,SQLITE_JUMPIFNULL);
      selectInnerLoop(pParse,p,-1,0,0,pDest,addrEnd,addrEnd);
    }
    sqlite3VdbeResolveLabel(v,addrEnd);

  }  //endif aggregate query

  if (sDistinct.eTnctType == WHERE_DISTINCT_UNORDERED) {
    explainTempTable(pParse,"DISTINCT");
  }

  // If there is an ORDER BY clause, then we need to sort the results
  //and send them to the callback one by one.  tag-select-0900
  if (sSort.pOrderBy) {
    //assert( p->pEList==pEList );
    generateSortTail(pParse,p,&sSort,pEList->nExpr,pDest);
  }

  // Jump here to skip this query
  sqlite3VdbeResolveLabel(v,iEnd);

  // The SELECT has been coded. If there is an error in the Parse structure,
  //set the return code to 1. Otherwise 0.
  rc = pParse->nErr > 0;

  // Control jumps to here if an error is encountered above, or upon
  //successful coding of the SELECT.
select_end:
  //assert( db->mallocFailed==0 || db->mallocFailed==1 );
  //assert( db->mallocFailed==0 || pParse->nErr!=0 );
  sqlite3ExprListDelete(db,pMinMaxOrderBy);

  sqlite3VdbeExplainPop(pParse);
  return rc;
}
;;

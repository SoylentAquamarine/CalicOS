//window.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 cume_distName[10]=
{
 99,117,109,101,95,100,105,115,116,0};
U8 dense_rankName[11]=
{
 100,101,110,115,101,95,114,97,110,107,0};
U8 first_valueName[12]=
{
 102,105,114,115,116,95,118,97,108,117,101,0};
U8 lagName[4]=
{
 108,97,103,0};
U8 last_valueName[11]=
{
 108,97,115,116,95,118,97,108,117,101,0};
U8 leadName[5]=
{
 108,101,97,100,0};
U8 nth_valueName[10]=
{
 110,116,104,95,118,97,108,117,101,0};
U8 ntileName[6]=
{
 110,116,105,108,101,0};
U8 percent_rankName[13]=
{
 112,101,114,99,101,110,116,95,114,97,110,107,0};
U8 rankName[5]=
{
 114,97,110,107,0};
U8 row_numberName[11]=
{
 114,111,119,95,110,117,109,98,101,114,0};
CFuncDef sqlite3WindowFunctions_aWindowFuncs[15];
I32 windowCheckValue_aOp[5]=
{
 OP_Ge,OP_Ge,OP_Gt,OP_Ge,OP_Ge};
U8 *windowCheckValue_azErr[5]=
{
 "frame starting offset must be a non-negative integer",
 "frame ending offset must be a non-negative integer",
 "second argument to nth_value must be a positive integer",
 "frame starting offset must be a non-negative number",
 "frame ending offset must be a non-negative number"};

//Implementation of built-in window function row_number(). Assumes that the
//window frame has been coerced to:
//  ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
U0 row_numberStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  I64 *p = sqlite3_aggregate_context(pCtx,8)(I64 *);
  if (p) {
    (*p)++;
  }
  no_warn nArg,apArg;
}

U0 row_numberValueFunc(Csqlite3_context *pCtx)
{
  I64 sq_t1;
  I64 *p = sqlite3_aggregate_context(pCtx,8)(I64 *);
  if (p) {
    sq_t1 = *p;
  } else {
    sq_t1 = 0;
  }
  sqlite3_result_int64(pCtx,sq_t1);
}

//Implementation of built-in window function dense_rank(). Assumes that
//the window frame has been set to:
//  RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
U0 dense_rankStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    p->nStep = 1;
  }
  no_warn nArg,apArg;
}

U0 dense_rankValueFunc(Csqlite3_context *pCtx)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    if (p->nStep) {
      p->nValue++;
      p->nStep = 0;
    }
    sqlite3_result_int64(pCtx,p->nValue);
  }
}

U0 nth_valueStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CNthValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CNthValueCtx))(CNthValueCtx *);
  if (p) {
    I64 iVal;
    switch (sqlite3_value_numeric_type(apArg[1])) {
      case SQLITE_INTEGER:
      iVal = sqlite3_value_int64(apArg[1]);
      break;
      case SQLITE_FLOAT:
      {
        F64 fVal = sqlite3_value_double(apArg[1]);
        if (SqFNe(ToF64(sqlite3RealToI64(fVal)),fVal)) {
          goto error_out;
        }
        iVal = ToI64(fVal);
        break;
      }
      default:
      goto error_out;
    }
    if (iVal <= 0) {
      goto error_out;
    }

    p->nStep++;
    if (iVal == p->nStep) {
      p->pValue = sqlite3_value_dup(apArg[0]);
      if (!p->pValue) {
        sqlite3_result_error_nomem(pCtx);
      }
    }
  }
  return;

error_out:
  sqlite3_result_error(pCtx,"second argument to nth_value must be a positive integer",-1);
  no_warn nArg;
}

U0 nth_valueFinalizeFunc(Csqlite3_context *pCtx)
{
  CNthValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,0)(CNthValueCtx *);
  if (p && p->pValue) {
    sqlite3_result_value(pCtx,p->pValue);
    sqlite3_value_free(p->pValue);
    p->pValue = 0;
  }
}

U0 first_valueStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CNthValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CNthValueCtx))(CNthValueCtx *);
  if (p && p->pValue == 0) {
    p->pValue = sqlite3_value_dup(apArg[0]);
    if (!p->pValue) {
      sqlite3_result_error_nomem(pCtx);
    }
  }
  no_warn nArg;
}

U0 first_valueFinalizeFunc(Csqlite3_context *pCtx)
{
  CNthValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CNthValueCtx))(CNthValueCtx *);
  if (p && p->pValue) {
    sqlite3_result_value(pCtx,p->pValue);
    sqlite3_value_free(p->pValue);
    p->pValue = 0;
  }
}

//Implementation of built-in window function rank(). Assumes that
//the window frame has been set to:
//  RANGE BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
U0 rankStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    p->nStep++;
    if (p->nValue == 0) {
      p->nValue = p->nStep;
    }
  }
  no_warn nArg,apArg;
}

U0 rankValueFunc(Csqlite3_context *pCtx)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    sqlite3_result_int64(pCtx,p->nValue);
    p->nValue = 0;
  }
}

//Implementation of built-in window function percent_rank(). Assumes that
//the window frame has been set to:
//  GROUPS BETWEEN CURRENT ROW AND UNBOUNDED FOLLOWING
U0 percent_rankStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  //assert( nArg==0 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    p->nTotal++;
  }
  no_warn nArg,apArg;
}

U0 percent_rankInvFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  //assert( nArg==0 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  //assert( p!=0 );
  p->nStep++;
  no_warn nArg,apArg;
}

U0 percent_rankValueFunc(Csqlite3_context *pCtx)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    p->nValue = p->nStep;
    if (p->nTotal > 1) {
      F64 r = ToF64(p->nValue)/ToF64(p->nTotal - 1);
      sqlite3_result_double(pCtx,r);
    } else {
      sqlite3_result_double(pCtx,0.0);
    }
  }
}

//Implementation of built-in window function cume_dist(). Assumes that
//the window frame has been set to:
//  GROUPS BETWEEN 1 FOLLOWING AND UNBOUNDED FOLLOWING
U0 cume_distStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  //assert( nArg==0 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  if (p) {
    p->nTotal++;
  }
  no_warn nArg,apArg;
}

U0 cume_distInvFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CCallCount *p;
  //assert( nArg==0 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CCallCount))(CCallCount *);
  //assert( p!=0 );
  p->nStep++;
  no_warn nArg,apArg;
}

U0 cume_distValueFunc(Csqlite3_context *pCtx)
{
  CCallCount *p;
  p = sqlite3_aggregate_context(pCtx,0)(CCallCount *);
  if (p) {
    F64 r = ToF64(p->nStep)/ToF64(p->nTotal);
    sqlite3_result_double(pCtx,r);
  }
}

//Implementation of ntile(). This assumes that the window frame has
//been coerced to:
//  ROWS CURRENT ROW AND UNBOUNDED FOLLOWING
U0 ntileStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CNtileCtx *p;
  //assert( nArg==1 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CNtileCtx))(CNtileCtx *);
  if (p) {
    if (p->nTotal == 0) {
      p->nParam = sqlite3_value_int64(apArg[0]);
      if (p->nParam <= 0) {
        sqlite3_result_error(pCtx,"argument of ntile must be a positive integer",-1);
      }
    }
    p->nTotal++;
  }
  no_warn nArg;
}

U0 ntileInvFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CNtileCtx *p;
  //assert( nArg==1 );
  p = sqlite3_aggregate_context(pCtx,sizeof(CNtileCtx))(CNtileCtx *);
  //assert( p!=0 );
  p->iRow++;
  no_warn nArg,apArg;
}

U0 ntileValueFunc(Csqlite3_context *pCtx)
{
  CNtileCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CNtileCtx))(CNtileCtx *);
  if (p && p->nParam > 0) {
    I64 nSize = SqI32(p->nTotal/p->nParam);
    if (nSize == 0) {
      sqlite3_result_int64(pCtx,p->iRow + 1);
    } else {
      I64 nLarge = p->nTotal - p->nParam*nSize;
      I64 iSmall = nLarge*(nSize + 1);
      I64 iRow = p->iRow;

      //assert( (nLarge*(nSize+1) + (p->nParam-nLarge)*nSize)==p->nTotal );

      if (iRow < iSmall) {
        sqlite3_result_int64(pCtx,1 + iRow/(nSize + 1));
      } else {
        sqlite3_result_int64(pCtx,1 + nLarge + (iRow - iSmall)/nSize);
      }
    }
  }
}

//Implementation of last_value().
U0 last_valueStepFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CLastValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CLastValueCtx))(CLastValueCtx *);
  if (p) {
    sqlite3_value_free(p->pVal);
    p->pVal = sqlite3_value_dup(apArg[0]);
    if (p->pVal == 0) {
      sqlite3_result_error_nomem(pCtx);
    } else {
      p->nVal++;
    }
  }
  no_warn nArg;
}

U0 last_valueInvFunc(Csqlite3_context *pCtx, I32 nArg, CMem **apArg)
{
  CLastValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CLastValueCtx))(CLastValueCtx *);
  if (p) {
    p->nVal--;
    if (p->nVal == 0) {
      sqlite3_value_free(p->pVal);
      p->pVal = 0;
    }
  }
  no_warn nArg,apArg;
}

U0 last_valueValueFunc(Csqlite3_context *pCtx)
{
  CLastValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,0)(CLastValueCtx *);
  if (p && p->pVal) {
    sqlite3_result_value(pCtx,p->pVal);
  }
}

U0 last_valueFinalizeFunc(Csqlite3_context *pCtx)
{
  CLastValueCtx *p;
  p = sqlite3_aggregate_context(pCtx,sizeof(CLastValueCtx))(CLastValueCtx *);
  if (p && p->pVal) {
    sqlite3_result_value(pCtx,p->pVal);
    sqlite3_value_free(p->pVal);
    p->pVal = 0;
  }
}

//No-op implementations of xStep() and xFinalize().  Used as place-holders
//for built-in window functions that never call those interfaces.
//The noopValueFunc() is called but is expected to do nothing.  The
//noopStepFunc() is never called, and so it is marked with NO_TEST to
//let the test coverage routine know not to expect this function to be
//invoked.
U0 noopStepFunc(Csqlite3_context *p, I32 n, CMem **a)
{
  //NO_TEST  //NO_TEST  //NO_TEST  //NO_TEST
  //assert(0);  //NO_TEST
  no_warn p,n,a;
}

U0 noopValueFunc(Csqlite3_context *p)
{
  //no-op
  no_warn p;
}

//Register those built-in window functions that are not also aggregates.
U0 sqlite3WindowFunctions()
{
  sqlite3InsertBuiltinFuncs(sqlite3WindowFunctions_aWindowFuncs,
      15*sizeof(CFuncDef)/sizeof(CFuncDef));
}

CWindow *windowFind(CParse *pParse, CWindow *pList, U8 *zName)
{
  CWindow *p;
  for (p = pList; p; p = p->pNextWin) {
    if (sqlite3StrICmp(p->zName,zName) == 0) {
      break;
    }
  }
  if (p == 0) {
    sqlite3ErrorMsg(pParse,"no such window: %s",zName);
  }
  return p;
}

//This function is called immediately after resolving the function name
//for a window function within a SELECT statement. Argument pList is a
//linked list of WINDOW definitions for the current SELECT statement.
//Argument pFunc is the function definition just resolved and pWin
//is the Window object representing the associated OVER clause. This
//function updates the contents of pWin as follows:
//  * If the OVER clause referred to a named window (as in "max(x) OVER win"),
//    search list pList for a matching WINDOW definition, and update pWin
//    accordingly. If no such WINDOW clause can be found, leave an error
//    in pParse.
//  * If the function is a built-in window function that requires the
//    window to be coerced (see "BUILT-IN WINDOW FUNCTIONS" at the top
//    of this file), pWin is updated here.
U0 sqlite3WindowUpdate(CParse *pParse, CWindow *pList, CWindow *pWin, CFuncDef *pFunc)
{
  if (pWin->zName && pWin->eFrmType == 0) {
    CWindow *p = windowFind(pParse,pList,pWin->zName);
    if (p == 0) {
      return;
    }
    pWin->pPartition = sqlite3ExprListDup(pParse->db,p->pPartition,0);
    pWin->pOrderBy = sqlite3ExprListDup(pParse->db,p->pOrderBy,0);
    pWin->pStart = sqlite3ExprDup(pParse->db,p->pStart,0);
    pWin->pEnd = sqlite3ExprDup(pParse->db,p->pEnd,0);
    pWin->eStart = p->eStart;
    pWin->eEnd = p->eEnd;
    pWin->eFrmType = p->eFrmType;
    pWin->eExclude = p->eExclude;
  } else {
    sqlite3WindowChain(pParse,pWin,pList);
  }
  if (pWin->eFrmType == SQTK_RANGE && (pWin->pStart || pWin->pEnd) && (pWin->pOrderBy == 0 ||
      pWin->pOrderBy->nExpr != 1)) {
    sqlite3ErrorMsg(pParse,"RANGE with offset PRECEDING/FOLLOWING requires one ORDER BY expression");
  } else if (pFunc->funcFlags & SQLITE_FUNC_WINDOW) {
    Csqlite3 *db = pParse->db;
    if (pWin->pFilter) {
      sqlite3ErrorMsg(pParse,"FILTER clause may only be used with aggregate window functions");
    } else {
      CWindowUpdate aUp[8];
      aUp[0].zFunc = row_numberName;
      aUp[0].eFrmType = SQTK_ROWS;
      aUp[0].eStart = SQTK_UNBOUNDED;
      aUp[0].eEnd = SQTK_CURRENT;
      aUp[1].zFunc = dense_rankName;
      aUp[1].eFrmType = SQTK_RANGE;
      aUp[1].eStart = SQTK_UNBOUNDED;
      aUp[1].eEnd = SQTK_CURRENT;
      aUp[2].zFunc = rankName;
      aUp[2].eFrmType = SQTK_RANGE;
      aUp[2].eStart = SQTK_UNBOUNDED;
      aUp[2].eEnd = SQTK_CURRENT;
      aUp[3].zFunc = percent_rankName;
      aUp[3].eFrmType = SQTK_GROUPS;
      aUp[3].eStart = SQTK_CURRENT;
      aUp[3].eEnd = SQTK_UNBOUNDED;
      aUp[4].zFunc = cume_distName;
      aUp[4].eFrmType = SQTK_GROUPS;
      aUp[4].eStart = SQTK_FOLLOWING;
      aUp[4].eEnd = SQTK_UNBOUNDED;
      aUp[5].zFunc = ntileName;
      aUp[5].eFrmType = SQTK_ROWS;
      aUp[5].eStart = SQTK_CURRENT;
      aUp[5].eEnd = SQTK_UNBOUNDED;
      aUp[6].zFunc = leadName;
      aUp[6].eFrmType = SQTK_ROWS;
      aUp[6].eStart = SQTK_UNBOUNDED;
      aUp[6].eEnd = SQTK_UNBOUNDED;
      aUp[7].zFunc = lagName;
      aUp[7].eFrmType = SQTK_ROWS;
      aUp[7].eStart = SQTK_UNBOUNDED;
      aUp[7].eEnd = SQTK_CURRENT;
      I64 i;
      for (i = 0; i < 8*sizeof(CWindowUpdate)/sizeof(CWindowUpdate); i++) {
        if (pFunc->zName == aUp[i].zFunc) {
          sqlite3ExprDelete(db,pWin->pStart);
          sqlite3ExprDelete(db,pWin->pEnd);
          pWin->pEnd = pWin->pStart = 0;
          pWin->eFrmType = aUp[i].eFrmType;
          pWin->eStart = aUp[i].eStart;
          pWin->eEnd = aUp[i].eEnd;
          pWin->eExclude = 0;
          if (pWin->eStart == SQTK_FOLLOWING) {
            pWin->pStart = sqlite3ExprInt32(db,1);
          }
          break;
        }
      }
    }
  }
  pWin->pWFunc = pFunc;
}

//Callback function used by selectWindowRewriteEList(). If necessary,
//this function appends to the output expression-list and updates
//expression (*ppExpr) in place.
I32 selectWindowRewriteExprCb(CWalker *pWalker, CExpr *pExpr)
{
  I64 sq_t1;
  CWindowRewrite *p = pWalker->u.pRewrite;
  CParse *pParse = pWalker->pParse;
  //assert( p!=0 );
  //assert( p->pWin!=0 );

  // If this function is being called from within a scalar sub-select
  //that used by the SELECT statement being processed, only process
  //TK_COLUMN and TK_AGGREGATE expressions that refer to it (the outer
  //SELECT). Do not process window functions at all, as they belong to the
  //scalar sub-select.
  if (p->pSubSelect) {
    if (pExpr->op == SQTK_AGG_FUNCTION) {
      // If op2==walkerDepth, then this expression aggregates over the rows
      //of the SELECT being processed, even though it is within a scalar
      //sub-select. In that case proceed, otherwise skip this node.
      if ((pExpr->op2 | 0) != pWalker->walkerDepth) {
        return WRC_Continue;
      }
    } else if (pExpr->op != SQTK_COLUMN) {
      return WRC_Continue;
    } else {
      I64 nSrc = p->pSrc->nSrc;
      I64 i;
      for (i = 0; i < nSrc; i++) {
        if (pExpr->iTable == p->pSrc->a[i].iCursor) {
          break;
        }
      }
      if (i == nSrc) {
        return WRC_Continue;
      }
    }
  }

  switch (pExpr->op) {
    case SQTK_FUNCTION:
    if (!((pExpr->flags & 0x1000000) != 0)) {
      break;
    } else {
      CWindow *pWin;
      for (pWin = p->pWin; pWin; pWin = pWin->pNextWin) {
        if (pExpr->y.pWin == pWin) {
          //assert( pWin->pOwner==pExpr );
          return WRC_Prune;
        }
      }
    }
    // no break

    case SQTK_IF_NULL_ROW:
    case SQTK_AGG_FUNCTION:
    case SQTK_COLUMN:
    {
      I64 iCol = -1;
      if (pParse->db->mallocFailed) {
        return WRC_Abort;
      }
      if (p->pSub) {
        for (i = 0; i < p->pSub->nExpr; i++) {
          if (0 == sqlite3ExprCompare(0,p->pSub->a[i].pExpr,pExpr,-1)) {
            iCol = i;
            break;
          }
        }
      }
      if (iCol < 0) {
        CExpr *pDup = sqlite3ExprDup(pParse->db,pExpr,0);
        if (pDup && pDup->op == SQTK_AGG_FUNCTION) {
          pDup->op = SQTK_FUNCTION;
        }
        p->pSub = sqlite3ExprListAppend(pParse,p->pSub,pDup);
      }
      if (p->pSub) {
        I64 f = pExpr->flags & (EP_Collate | EP_OuterON | EP_InnerON);
        I64 iJoin = pExpr->w.iJoin;

        //assert( ExprHasProperty(pExpr, EP_Static)==0 );
        pExpr->flags |= 0x8000000;
        sqlite3ExprDelete(pParse->db,pExpr);
        pExpr->flags &= 0xF7FFFFFF;
        MemSet(pExpr,0,sizeof(CExpr));

        pExpr->op = SQTK_COLUMN;
        if (iCol < 0) {
          sq_t1 = p->pSub->nExpr - 1;
        } else {
          sq_t1 = iCol;
        }
        pExpr->iColumn = sq_t1;
        pExpr->iTable = p->pWin->iEphCsr;
        pExpr->y.pTab = p->pTab;
        pExpr->flags = f;
        if (f & (EP_OuterON | EP_InnerON)) {
          pExpr->w.iJoin = iJoin;
        }
      }
      if (pParse->db->mallocFailed) {
        return WRC_Abort;
      }
      break;
    }

    default:  //no-op
    break;
  }

  return WRC_Continue;
}

I32 selectWindowRewriteSelectCb(CWalker *pWalker, CSelect *pSelect)
{
  CWindowRewrite *p = pWalker->u.pRewrite;
  CSelect *pSave = p->pSubSelect;
  if (pSave == pSelect) {
    return WRC_Continue;
  } else {
    p->pSubSelect = pSelect;
    pWalker->walkerDepth++;
    sqlite3WalkSelect(pWalker,pSelect);
    pWalker->walkerDepth--;
    p->pSubSelect = pSave;
  }
  return WRC_Prune;
}

//Iterate through each expression in expression-list pEList. For each:
//  * TK_COLUMN,
//  * aggregate function, or
//  * window function with a Window object that is not a member of the
//    Window list passed as the second argument (pWin).
//Append the node to output expression-list (*ppSub). And replace it
//with a TK_COLUMN that reads the (N-1)th element of table
//pWin->iEphCsr, where N is the number of elements in (*ppSub) after
//appending the new one.
U0 selectWindowRewriteEList(CParse *pParse, CWindow *pWin, CSrcList *pSrc, CExprList *pEList,
    CTable *pTab, CExprList **ppSub)
{
  CWalker sWalker;
  CWindowRewrite sRewrite;

  //assert( pWin!=0 );
  MemSet(&sWalker,0,sizeof(CWalker));
  MemSet(&sRewrite,0,sizeof(CWindowRewrite));

  sRewrite.pSub = *ppSub;
  sRewrite.pWin = pWin;
  sRewrite.pSrc = pSrc;
  sRewrite.pTab = pTab;

  sWalker.pParse = pParse;
  sWalker.xExprCallback = &selectWindowRewriteExprCb;
  sWalker.xSelectCallback = &selectWindowRewriteSelectCb;
  sWalker.u.pRewrite = &sRewrite;

  sqlite3WalkExprList(&sWalker,pEList);

  *ppSub = sRewrite.pSub;
}

//Append a copy of each expression in expression-list pAppend to
//expression list pList. Return a pointer to the result list.
CExprList *exprListAppendList(CParse *pParse, CExprList *pList, CExprList *pAppend, I32 bIntToNull)
{
  I64 sq_t1;
  if (pAppend) {
    I64 i;
    I64 nInit;
    if (pList) {
      sq_t1 = pList->nExpr;
    } else {
      sq_t1 = 0;
    }
    nInit = sq_t1;
    for (i = 0; i < pAppend->nExpr; i++) {
      Csqlite3 *db = pParse->db;
      CExpr *pDup = sqlite3ExprDup(db,pAppend->a[i].pExpr,0);
      if (db->mallocFailed) {
        sqlite3ExprDelete(db,pDup);
        break;
      }
      if (bIntToNull) {
        I32 iDummy;
        CExpr *pSub;
        pSub = sqlite3ExprSkipCollateAndLikely(pDup);
        if (sqlite3ExprIsInteger(pSub,&iDummy,0,0)) {
          pSub->op = SQTK_NULL;
          pSub->flags &= ~(EP_IntValue | EP_IsTrue | EP_IsFalse);
          pSub->u.zToken = 0;
        }
      }
      pList = sqlite3ExprListAppend(pParse,pList,pDup);
      if (pList) {
        pList->a[nInit + i].fg.sortFlags = pAppend->a[i].fg.sortFlags;
      }
    }
  }
  return pList;
}

//When rewriting a query, if the new subquery in the FROM clause
//contains TK_AGG_FUNCTION nodes that refer to an outer query,
//then we have to increase the Expr->op2 values of those nodes
//due to the extra subquery layer that was added.
//See also the incrAggDepth() routine in resolve.c
I32 sqlite3WindowExtraAggFuncDepth(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_AGG_FUNCTION && (pExpr->op2 | 0) >= pWalker->walkerDepth) {
    pExpr->op2++;
  }
  return WRC_Continue;
}

//Walker callback used to detect aggregate functions in the ORDER BY
//clause of an otherwise non-aggregate SELECT.
I32 disallowAggregatesInOrderByCb(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_AGG_FUNCTION && pExpr->pAggInfo == 0 &&
      (pExpr->op2 | 0) == pWalker->walkerDepth) {
    //assert( !ExprHasProperty(pExpr, EP_IntValue) );
    sqlite3ErrorMsg(pWalker->pParse,"misuse of aggregate: %s()",pExpr->u.zToken);
  }
  return WRC_Continue;
}

//If the SELECT statement passed as the second argument does not invoke
//any SQL window functions, this function is a no-op. Otherwise, it
//rewrites the SELECT statement so that window function xStep functions
//are invoked in the correct order as described under "SELECT REWRITING"
//at the top of this file.
I32 sqlite3WindowRewrite(CParse *pParse, CSelect *p)
{
  I64 rc = SQLITE_OK;
  if (p->pWin && p->pPrior == 0 && (p->selFlags & 0x100000) == 0 && !0) {
    CVdbe *v = sqlite3GetVdbe(pParse);
    Csqlite3 *db = pParse->db;
    CSelect *pSub = 0;  //The subquery
    CSrcList *pSrc = p->pSrc;
    CExpr *pWhere = p->pWhere;
    CExprList *pGroupBy = p->pGroupBy;
    CExpr *pHaving = p->pHaving;
    CExprList *pSort = 0;

    CExprList *pSublist = 0;  //Expression list for sub-query
    CWindow *pMWin = p->pWin;  //Main window object
    CWindow *pWin;  //Window object iterator
    CTable *pTab;
    CWalker w;

    I64 selFlags = p->selFlags;

    pTab = sqlite3DbMallocZero(db,sizeof(CTable));
    if (pTab == 0) {
      return sqlite3ErrorToParser(db,SQLITE_NOMEM);
    }
    sqlite3AggInfoPersistWalkerInit(&w,pParse);
    sqlite3WalkSelect(&w,p);
    if ((p->selFlags & SF_Aggregate) == 0) {
      w.xExprCallback = &disallowAggregatesInOrderByCb;
      w.xSelectCallback = &sqlite3WalkerDepthIncrease;
      w.xSelectCallback2 = &sqlite3WalkerDepthDecrease;
      w.walkerDepth = 0;
      sqlite3WalkExprList(&w,p->pOrderBy);
    }

    p->pSrc = 0;
    p->pWhere = 0;
    p->pGroupBy = 0;
    p->pHaving = 0;
    p->selFlags &= 0xFFFFFFF7;
    p->selFlags |= SF_WinRewrite;

    // Create the ORDER BY clause for the sub-select. This is the concatenation
    //of the window PARTITION and ORDER BY clauses. Then, if this makes it
    //redundant, remove the ORDER BY from the parent SELECT.
    pSort = exprListAppendList(pParse,0,pMWin->pPartition,1);
    pSort = exprListAppendList(pParse,pSort,pMWin->pOrderBy,1);
    if (pSort && p->pOrderBy && p->pOrderBy->nExpr <= pSort->nExpr) {
      I64 nSave = pSort->nExpr;
      pSort->nExpr = p->pOrderBy->nExpr;
      if (sqlite3ExprListCompare(pSort,p->pOrderBy,-1) == 0) {
        sqlite3ExprListDelete(db,p->pOrderBy);
        p->pOrderBy = 0;
      }
      pSort->nExpr = nSave;
    }

    // Assign a cursor number for the ephemeral table used to buffer rows.
    //The OpenEphemeral instruction is coded later, after it is known how
    //many columns the table will have.
    pMWin->iEphCsr = pParse->nTab++;
    pParse->nTab += 3;

    selectWindowRewriteEList(pParse,pMWin,pSrc,p->pEList,pTab,&pSublist);
    selectWindowRewriteEList(pParse,pMWin,pSrc,p->pOrderBy,pTab,&pSublist);
    if (pSublist) {
      pMWin->nBufferCol = pSublist->nExpr;
    } else {
      pMWin->nBufferCol = 0;
    }

    // Append the PARTITION BY and ORDER BY expressions to the to the
    //sub-select expression list. They are required to figure out where
    //boundaries for partitions and sets of peer rows lie.
    pSublist = exprListAppendList(pParse,pSublist,pMWin->pPartition,0);
    pSublist = exprListAppendList(pParse,pSublist,pMWin->pOrderBy,0);

    // Append the arguments passed to each window function to the
    //sub-select expression list. Also allocate two registers for each
    //window function - one for the accumulator, another for interim
    //results.
    for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
      CExprList *pArgs;
      //assert( ExprUseXList(pWin->pOwner) );
      //assert( pWin->pWFunc!=0 );
      pArgs = pWin->pOwner->x.pList;
      if (pWin->pWFunc->funcFlags & SQLITE_SUBTYPE) {
        selectWindowRewriteEList(pParse,pMWin,pSrc,pArgs,pTab,&pSublist);
        if (pSublist) {
          pWin->iArgCol = pSublist->nExpr;
        } else {
          pWin->iArgCol = 0;
        }
        pWin->bExprArgs = 1;
      } else {
        if (pSublist) {
          pWin->iArgCol = pSublist->nExpr;
        } else {
          pWin->iArgCol = 0;
        }
        pSublist = exprListAppendList(pParse,pSublist,pArgs,0);
      }
      if (pWin->pFilter) {
        CExpr *pFilter = sqlite3ExprDup(db,pWin->pFilter,0);
        pSublist = sqlite3ExprListAppend(pParse,pSublist,pFilter);
      }
      pWin->regAccum = SqI32(++pParse->nMem);
      pWin->regResult = SqI32(++pParse->nMem);
      sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regAccum);
    }

    // If there is no ORDER BY or PARTITION BY clause, and the window
    //function accepts zero arguments, and there are no other columns
    //selected (e.g. "SELECT row_number() OVER () FROM t1"), it is possible
    //that pSublist is still NULL here. Add a constant expression here to
    //keep everything legal in this case.
    if (pSublist == 0) {
      pSublist = sqlite3ExprListAppend(pParse,0,sqlite3ExprInt32(db,0));
    }

    pSub = sqlite3SelectNew(pParse,pSublist,pSrc,pWhere,pGroupBy,pHaving,pSort,0,0);
    p->pSrc = sqlite3SrcListAppend(pParse,0,0,0);
    //assert( pSub!=0 || p->pSrc==0 );
    // Due to db->mallocFailed test inside
    //of sqlite3DbMallocRawNN() called from
    //sqlite3SrcListAppend()
    if (p->pSrc == 0) {
      sqlite3SelectDelete(db,pSub);
    } else if (sqlite3SrcItemAttachSubquery(pParse,&p->pSrc->a[0],pSub,0)) {
      CTable *pTab2;
      p->pSrc->a[0].fg.isCorrelated = 1;
      sqlite3SrcListAssignCursors(pParse,p->pSrc);
      pSub->selFlags |= SF_Expanded | SF_OrderByReqd;
      pTab2 = sqlite3ResultSetOfSelect(pParse,pSub,SQLITE_AFF_NONE);
      pSub->selFlags |= selFlags & SF_Aggregate;
      if (pTab2 == 0) {
        // Might actually be some other kind of error, but in that case
        //pParse->nErr will be set, so if SQLITE_NOMEM is set, we will get
        //the correct error message regardless.
        rc = SQLITE_NOMEM;
      } else {
        MemCpy(pTab,pTab2,sizeof(CTable));
        pTab->tabFlags |= TF_Ephemeral;
        p->pSrc->a[0].pSTab = pTab;
        pTab = pTab2;
        MemSet(&w,0,sizeof(CWalker));
        w.xExprCallback = &sqlite3WindowExtraAggFuncDepth;
        w.xSelectCallback = &sqlite3WalkerDepthIncrease;
        w.xSelectCallback2 = &sqlite3WalkerDepthDecrease;
        sqlite3WalkSelect(&w,pSub);
      }
    }
    if (db->mallocFailed) {
      rc = SQLITE_NOMEM;
    }

    // Defer deleting the temporary table pTab because if an error occurred,
    //there could still be references to that table embedded in the
    //result-set or ORDER BY clause of the SELECT statement p.
    sqlite3ParserAddCleanup(pParse,&sqlite3DbFree,pTab);
  }

  //assert( rc==SQLITE_OK || pParse->nErr!=0 );
  return rc;
}

//Unlink the Window object from the Select to which it is attached,
//if it is attached.
U0 sqlite3WindowUnlinkFromSelect(CWindow *p)
{
  if (p->ppThis) {
    *p->ppThis = p->pNextWin;
    if (p->pNextWin) {
      p->pNextWin->ppThis = p->ppThis;
    }
    p->ppThis = 0;
  }
}

//Free the Window object passed as the second argument.
U0 sqlite3WindowDelete(Csqlite3 *db, CWindow *p)
{
  if (p) {
    sqlite3WindowUnlinkFromSelect(p);
    sqlite3ExprDelete(db,p->pFilter);
    sqlite3ExprListDelete(db,p->pPartition);
    sqlite3ExprListDelete(db,p->pOrderBy);
    sqlite3ExprDelete(db,p->pEnd);
    sqlite3ExprDelete(db,p->pStart);
    sqlite3DbFree(db,p->zName);
    sqlite3DbFree(db,p->zBase);
    sqlite3DbFree(db,p);
  }
}

//Free the linked list of Window objects starting at the second argument.
U0 sqlite3WindowListDelete(Csqlite3 *db, CWindow *p)
{
  while (p) {
    CWindow *pNext = p->pNextWin;
    sqlite3WindowDelete(db,p);
    p = pNext;
  }
}

//The argument expression is an PRECEDING or FOLLOWING offset.  The
//value should be a non-negative integer.  If the value is not a
//constant, change it to NULL.  The fact that it is then a non-negative
//integer will be caught later.  But it is important not to leave
//variable values in the expression tree.
CExpr *sqlite3WindowOffsetExpr(CParse *pParse, CExpr *pExpr)
{
  if (0 == sqlite3ExprIsConstant(0,pExpr)) {
    if (IN_RENAME_OBJECT) {
      sqlite3RenameExprUnmap(pParse,pExpr);
    }
    sqlite3ExprDelete(pParse->db,pExpr);
    pExpr = sqlite3ExprAlloc(pParse->db,SQTK_NULL,0,0);
  }
  return pExpr;
}

//Allocate and return a new Window object describing a Window Definition.
CWindow *sqlite3WindowAlloc(CParse *pParse, I32 eType, I32 eStart, CExpr *pStart, I32 eEnd,
    CExpr *pEnd, U8 eExclude)
{
  CWindow *pWin = 0;
  I64 bImplicitFrame = 0;

  // Parser assures the following:
  //assert( eType==0 || eType==TK_RANGE || eType==TK_ROWS || eType==TK_GROUPS );
  //assert( eStart==TK_CURRENT || eStart==TK_PRECEDING
  //           || eStart==TK_UNBOUNDED || eStart==TK_FOLLOWING );
  //assert( eEnd==TK_CURRENT || eEnd==TK_FOLLOWING
  //           || eEnd==TK_UNBOUNDED || eEnd==TK_PRECEDING );
  //assert( (eStart==TK_PRECEDING || eStart==TK_FOLLOWING)==(pStart!=0) );
  //assert( (eEnd==TK_FOLLOWING || eEnd==TK_PRECEDING)==(pEnd!=0) );

  if (eType == 0) {
    bImplicitFrame = 1;
    eType = SQTK_RANGE;
  }

  // Additionally, the
  //starting boundary type may not occur earlier in the following list than
  //the ending boundary type:

  //  UNBOUNDED PRECEDING
  //  <expr> PRECEDING
  //  CURRENT ROW
  //  <expr> FOLLOWING
  //  UNBOUNDED FOLLOWING

  //The parser ensures that "UNBOUNDED PRECEDING" cannot be used as an ending
  //boundary, and than "UNBOUNDED FOLLOWING" cannot be used as a starting
  //frame boundary.
  if ((eStart == SQTK_CURRENT && eEnd == SQTK_PRECEDING) || (eStart == SQTK_FOLLOWING &&
      (eEnd == SQTK_PRECEDING || eEnd == SQTK_CURRENT))) {
    sqlite3ErrorMsg(pParse,"unsupported frame specification");
    goto windowAllocErr;
  }

  pWin = sqlite3DbMallocZero(pParse->db,sizeof(CWindow))(CWindow *);
  if (pWin == 0) {
    goto windowAllocErr;
  }
  pWin->eFrmType = eType;
  pWin->eStart = eStart;
  pWin->eEnd = eEnd;
  if (eExclude == 0 && (pParse->db->dbOptFlags & (1 << (2 - 1))) != 0) {
    eExclude = SQTK_NO;
  }
  pWin->eExclude = eExclude;
  pWin->bImplicitFrame = bImplicitFrame;
  pWin->pEnd = sqlite3WindowOffsetExpr(pParse,pEnd);
  pWin->pStart = sqlite3WindowOffsetExpr(pParse,pStart);
  return pWin;

windowAllocErr:
  sqlite3ExprDelete(pParse->db,pEnd);
  sqlite3ExprDelete(pParse->db,pStart);
  return 0;
}

//Attach PARTITION and ORDER BY clauses pPartition and pOrderBy to window
//pWin. Also, if parameter pBase is not NULL, set pWin->zBase to the
//equivalent nul-terminated string.
CWindow *sqlite3WindowAssemble(CParse *pParse, CWindow *pWin, CExprList *pPartition,
    CExprList *pOrderBy, CToken *pBase)
{
  if (pWin) {
    pWin->pPartition = pPartition;
    pWin->pOrderBy = pOrderBy;
    if (pBase) {
      pWin->zBase = sqlite3DbStrNDup(pParse->db,pBase->z,pBase->n);
    }
  } else {
    sqlite3ExprListDelete(pParse->db,pPartition);
    sqlite3ExprListDelete(pParse->db,pOrderBy);
  }
  return pWin;
}

//Window *pWin has just been created from a WINDOW clause. Token pBase
//is the base window. Earlier windows from the same WINDOW clause are
//stored in the linked list starting at pWin->pNextWin. This function
//either updates *pWin according to the base specification, or else
//leaves an error in pParse.
U0 sqlite3WindowChain(CParse *pParse, CWindow *pWin, CWindow *pList)
{
  if (pWin->zBase) {
    Csqlite3 *db = pParse->db;
    CWindow *pExist = windowFind(pParse,pList,pWin->zBase);
    if (pExist) {
      U8 *zErr = 0;
      // Check for errors
      if (pWin->pPartition) {
        zErr = "PARTITION clause";
      } else if (pExist->pOrderBy && pWin->pOrderBy) {
        zErr = "ORDER BY clause";
      } else if (pExist->bImplicitFrame == 0) {
        zErr = "frame specification";
      }
      if (zErr) {
        sqlite3ErrorMsg(pParse,"cannot override %s of window: %s",zErr,pWin->zBase);
      } else {
        pWin->pPartition = sqlite3ExprListDup(db,pExist->pPartition,0);
        if (pExist->pOrderBy) {
          //assert( pWin->pOrderBy==0 );
          pWin->pOrderBy = sqlite3ExprListDup(db,pExist->pOrderBy,0);
        }
        sqlite3DbFree(db,pWin->zBase);
        pWin->zBase = 0;
      }
    }
  }
}

//Attach window object pWin to expression p.
U0 sqlite3WindowAttach(CParse *pParse, CExpr *p, CWindow *pWin)
{
  if (p) {
    //assert( p->op==TK_FUNCTION );
    //assert( pWin );
    //assert( ExprIsFullSize(p) );
    p->y.pWin = pWin;
    p->flags |= 0x1000000 | 131072;
    pWin->pOwner = p;
    if ((p->flags & EP_Distinct) && pWin->eFrmType != SQTK_FILTER) {
      sqlite3ErrorMsg(pParse,"DISTINCT is not supported for window functions");
    }
  } else {
    sqlite3WindowDelete(pParse->db,pWin);
  }
}

//Possibly link window pWin into the list at pSel->pWin (window functions
//to be processed as part of SELECT statement pSel). The window is linked
//in if either (a) there are no other windows already linked to this
//SELECT, or (b) the windows already linked use a compatible window frame.
U0 sqlite3WindowLink(CSelect *pSel, CWindow *pWin)
{
  if (pSel) {
    if (0 == pSel->pWin || 0 == sqlite3WindowCompare(0,pSel->pWin,pWin,0)) {
      pWin->pNextWin = pSel->pWin;
      if (pSel->pWin) {
        pSel->pWin->ppThis = &pWin->pNextWin;
      }
      pSel->pWin = pWin;
      pWin->ppThis = &pSel->pWin;
    } else if (sqlite3ExprListCompare(pWin->pPartition,pSel->pWin->pPartition,-1)) {
      pSel->selFlags |= SF_MultiPart;
    }
  }
}

//Return 0 if the two window objects are identical, 1 if they are
//different, or 2 if it cannot be determined if the objects are identical
//or not. Identical window objects can be processed in a single scan.
I32 sqlite3WindowCompare(CParse *pParse, CWindow *p1, CWindow *p2, I32 bFilter)
{
  I64 res;
  if (p1 == 0 || p2 == 0) {
    return 1;
  }
  if (p1->eFrmType != p2->eFrmType) {
    return 1;
  }
  if (p1->eStart != p2->eStart) {
    return 1;
  }
  if (p1->eEnd != p2->eEnd) {
    return 1;
  }
  if (p1->eExclude != p2->eExclude) {
    return 1;
  }
  if (sqlite3ExprCompare(pParse,p1->pStart,p2->pStart,-1)) {
    return 1;
  }
  if (sqlite3ExprCompare(pParse,p1->pEnd,p2->pEnd,-1)) {
    return 1;
  }
  if (res = sqlite3ExprListCompare(p1->pPartition,p2->pPartition,-1)) {
    return res;
  }
  if (res = sqlite3ExprListCompare(p1->pOrderBy,p2->pOrderBy,-1)) {
    return res;
  }
  if (bFilter) {
    if (res = sqlite3ExprCompare(pParse,p1->pFilter,p2->pFilter,-1)) {
      return res;
    }
  }
  return 0;
}

//This is called by code in select.c before it calls sqlite3WhereBegin()
//to begin iterating through the sub-query results. It is used to allocate
//and initialize registers and cursors used by sqlite3WindowCodeStep().
U0 sqlite3WindowCodeInit(CParse *pParse, CSelect *pSelect)
{
  CWindow *pWin;
  I64 nEphExpr;
  CWindow *pMWin;
  CVdbe *v;

  //assert( pSelect->pSrc->a[0].fg.isSubquery );
  nEphExpr = pSelect->pSrc->a[0].u4.pSubq->pSelect->pEList->nExpr;
  pMWin = pSelect->pWin;
  v = sqlite3GetVdbe(pParse);

  sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pMWin->iEphCsr,nEphExpr);
  sqlite3VdbeAddOp2(v,OP_OpenDup,pMWin->iEphCsr + 1,pMWin->iEphCsr);
  sqlite3VdbeAddOp2(v,OP_OpenDup,pMWin->iEphCsr + 2,pMWin->iEphCsr);
  sqlite3VdbeAddOp2(v,OP_OpenDup,pMWin->iEphCsr + 3,pMWin->iEphCsr);

  // Allocate registers to use for PARTITION BY values, if any. Initialize
  //said registers to NULL.
  if (pMWin->pPartition) {
    I64 nExpr = pMWin->pPartition->nExpr;
    pMWin->regPart = pParse->nMem + 1;
    pParse->nMem += nExpr;
    sqlite3VdbeAddOp3(v,OP_Null,0,pMWin->regPart,pMWin->regPart + nExpr - 1);
  }

  pMWin->regOne = SqI32(++pParse->nMem);
  sqlite3VdbeAddOp2(v,OP_Integer,1,pMWin->regOne);

  if (pMWin->eExclude) {
    pMWin->regStartRowid = SqI32(++pParse->nMem);
    pMWin->regEndRowid = SqI32(++pParse->nMem);
    pMWin->csrApp = pParse->nTab++;
    sqlite3VdbeAddOp2(v,OP_Integer,1,pMWin->regStartRowid);
    sqlite3VdbeAddOp2(v,OP_Integer,0,pMWin->regEndRowid);
    sqlite3VdbeAddOp2(v,OP_OpenDup,pMWin->csrApp,pMWin->iEphCsr);
    return;
  }

  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    CFuncDef *p = pWin->pWFunc;
    if ((p->funcFlags & SQLITE_FUNC_MINMAX) && pWin->eStart != SQTK_UNBOUNDED) {
      // The inline versions of min() and max() require a single ephemeral
      //table and 3 registers. The registers are used as follows:

      //  regApp+0: slot to copy min()/max() argument to for MakeRecord
      //  regApp+1: integer value used to ensure keys are unique
      //  regApp+2: output of MakeRecord
      CExprList *pList;
      CKeyInfo *pKeyInfo;
      //assert( ExprUseXList(pWin->pOwner) );
      pList = pWin->pOwner->x.pList;
      pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pList,0,0);
      pWin->csrApp = pParse->nTab++;
      pWin->regApp = pParse->nMem + 1;
      pParse->nMem += 3;
      if (pKeyInfo && pWin->pWFunc->zName[1] == 'i') {
        //assert( pKeyInfo->aSortFlags[0]==0 );
        pKeyInfo->aSortFlags[0] = KEYINFO_ORDER_DESC;
      }
      sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pWin->csrApp,2);
      sqlite3VdbeAppendP4(v,pKeyInfo,P4_KEYINFO);
      sqlite3VdbeAddOp2(v,OP_Integer,0,pWin->regApp + 1);
    } else if (p->zName == nth_valueName || p->zName == first_valueName) {
      // Allocate two registers at pWin->regApp. These will be used to
      //store the start and end index of the current frame.
      pWin->regApp = pParse->nMem + 1;
      pWin->csrApp = pParse->nTab++;
      pParse->nMem += 2;
      sqlite3VdbeAddOp2(v,OP_OpenDup,pWin->csrApp,pMWin->iEphCsr);
    } else if (p->zName == leadName || p->zName == lagName) {
      pWin->csrApp = pParse->nTab++;
      sqlite3VdbeAddOp2(v,OP_OpenDup,pWin->csrApp,pMWin->iEphCsr);
    }
  }
}

//A "PRECEDING <expr>" (eCond==0) or "FOLLOWING <expr>" (eCond==1) or the
//value of the second argument to nth_value() (eCond==2) has just been
//evaluated and the result left in register reg. This function generates VM
//code to check that the value is a non-negative integer and throws an
//exception if it is not.
U0 windowCheckValue(CParse *pParse, I32 reg_, I32 eCond)
{
  CVdbe *v = sqlite3GetVdbe(pParse);
  I64 regZero = sqlite3GetTempReg(pParse);
  //assert( eCond>=0 && eCond<ArraySize(azErr) );
  sqlite3VdbeAddOp2(v,OP_Integer,0,regZero);
  if (eCond >= WINDOW_STARTING_NUM) {
    I64 regString = sqlite3GetTempReg(pParse);
    sqlite3VdbeAddOp4(v,OP_String8,0,regString,0,"",P4_STATIC);
    sqlite3VdbeAddOp3(v,OP_Ge,regString,sqlite3VdbeCurrentAddr(v) + 2,reg_);
    sqlite3VdbeChangeP5(v,SQLITE_AFF_NUMERIC | SQLITE_JUMPIFNULL);
    //assert( eCond==3 || eCond==4 );
  } else {
    sqlite3VdbeAddOp2(v,OP_MustBeInt,reg_,sqlite3VdbeCurrentAddr(v) + 2);
    //assert( eCond==0 || eCond==1 || eCond==2 );
  }
  sqlite3VdbeAddOp3(v,windowCheckValue_aOp[eCond],regZero,sqlite3VdbeCurrentAddr(v) + 2,reg_);
  sqlite3VdbeChangeP5(v,SQLITE_AFF_NUMERIC);  //NULL case captured by  //the OP_MustBeInt  //NULL case caught by  //the OP_Ge
  sqlite3MayAbort(pParse);
  sqlite3VdbeAddOp2(v,OP_Halt,SQLITE_ERROR,OE_Abort);
  sqlite3VdbeAppendP4(v,windowCheckValue_azErr[eCond],P4_STATIC);
  sqlite3ReleaseTempReg(pParse,regZero);
}

//Return the number of arguments passed to the window-function associated
//with the object passed as the only argument to this function.
I32 windowArgCount(CWindow *pWin)
{
  CExprList *pList;
  //assert( ExprUseXList(pWin->pOwner) );
  pList = pWin->pOwner->x.pList;
  if (pList) {
    return pList->nExpr;
  }
  return 0;
}

//Generate VM code to read the window frames peer values from cursor csr into
//an array of registers starting at reg.
U0 windowReadPeerValues(CWindowCodeArg *p, I32 csr, I32 reg_)
{
  I64 sq_t1;
  CWindow *pMWin = p->pMWin;
  CExprList *pOrderBy = pMWin->pOrderBy;
  if (pOrderBy) {
    CVdbe *v = sqlite3GetVdbe(p->pParse);
    CExprList *pPart = pMWin->pPartition;
    I64 iColOff;
    if (pPart) {
      sq_t1 = pPart->nExpr;
    } else {
      sq_t1 = 0;
    }
    iColOff = pMWin->nBufferCol + sq_t1;
    I64 i;
    for (i = 0; i < pOrderBy->nExpr; i++) {
      sqlite3VdbeAddOp3(v,OP_Column,csr,iColOff + i,reg_ + i);
    }
  }
}

//Generate VM code to invoke either xStep() (if bInverse is 0) or
//xInverse (if bInverse is non-zero) for each window function in the
//linked list starting at pMWin. Or, for built-in window functions
//that do not use the standard function API, generate the required
//inline VM code.
//If argument csr is greater than or equal to 0, then argument reg is
//the first register in an array of registers guaranteed to be large
//enough to hold the array of arguments for each function. In this case
//the arguments are extracted from the current row of csr into the
//array of registers before invoking OP_AggStep or OP_AggInverse
//Or, if csr is less than zero, then the array of registers at reg is
//already populated with all columns from the current row of the sub-query.
//If argument regPartSize is non-zero, then it is a register containing the
//number of rows in the current partition.
U0 windowAggStep(CWindowCodeArg *p, CWindow *pMWin, I32 csr, I32 bInverse, I32 reg_)
{
  I64 sq_t1;
  I64 sq_t2;
  CParse *pParse = p->pParse;
  CVdbe *v = sqlite3GetVdbe(pParse);
  CWindow *pWin;
  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    CFuncDef *pFunc = pWin->pWFunc;
    I64 regArg;
    I64 nArg;
    if (pWin->bExprArgs) {
      sq_t1 = 0;
    } else {
      sq_t1 = windowArgCount(pWin);
    }
    nArg = sq_t1;
    I64 i;
    I64 addrIf = 0;
    I64 addrSkip = 0;
    I64 iSkip;

    //assert( bInverse==0 || pWin->eStart!=TK_UNBOUNDED );

    // All OVER clauses in the same window function aggregate step must
    //be the same.
    //assert( pWin==pMWin || sqlite3WindowCompare(pParse,pWin,pMWin,0)!=1 );

    for (i = 0; i < nArg; i++) {
      if (i != 1 || pFunc->zName != nth_valueName) {
        sqlite3VdbeAddOp3(v,OP_Column,csr,pWin->iArgCol + i,reg_ + i);
      } else {
        sqlite3VdbeAddOp3(v,OP_Column,pMWin->iEphCsr,pWin->iArgCol + i,reg_ + i);
      }
    }
    regArg = reg_;

    if (pWin->pFilter) {
      I64 regTmp;
      //assert( ExprUseXList(pWin->pOwner) );
      //assert( pWin->bExprArgs || !nArg ||nArg==pWin->pOwner->x.pList->nExpr );
      //assert( pWin->bExprArgs || nArg  ||pWin->pOwner->x.pList==0 );
      regTmp = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp3(v,OP_Column,csr,pWin->iArgCol + nArg,regTmp);
      addrIf = sqlite3VdbeAddOp3(v,OP_IfNot,regTmp,0,1);
      sqlite3ReleaseTempReg(pParse,regTmp);
    }

    if (pMWin->regStartRowid == 0 && (pFunc->funcFlags & SQLITE_FUNC_MINMAX) &&
        pWin->eStart != SQTK_UNBOUNDED) {
      I64 addrIsNull = sqlite3VdbeAddOp1(v,OP_IsNull,regArg);
      if (bInverse == 0) {
        sqlite3VdbeAddOp2(v,OP_AddImm,pWin->regApp + 1,1);
        sqlite3VdbeAddOp2(v,OP_SCopy,regArg,pWin->regApp);
        sqlite3VdbeAddOp3(v,OP_MakeRecord,pWin->regApp,2,pWin->regApp + 2);
        sqlite3VdbeAddOp2(v,OP_IdxInsert,pWin->csrApp,pWin->regApp + 2);
      } else {
        sqlite3VdbeAddOp4Int(v,OP_SeekGE,pWin->csrApp,0,regArg,1);
        sqlite3VdbeAddOp1(v,OP_Delete,pWin->csrApp);
        sqlite3VdbeJumpHere(v,sqlite3VdbeCurrentAddr(v) - 2);
      }
      sqlite3VdbeJumpHere(v,addrIsNull);
    } else if (pWin->regApp) {
      //assert( pWin->pFilter==0 );
      //assert( pFunc->zName==nth_valueName
      //           || pFunc->zName==first_valueName
      //      );
      //assert( bInverse==0 || bInverse==1 );
      sqlite3VdbeAddOp2(v,OP_AddImm,pWin->regApp + 1 - bInverse,1);
    } else if (pFunc->xSFunc != &noopStepFunc) {
      if (pWin->bExprArgs) {
        I64 iOp = sqlite3VdbeCurrentAddr(v);
        I64 iEnd;

        //assert( ExprUseXList(pWin->pOwner) );
        nArg = pWin->pOwner->x.pList->nExpr;
        regArg = sqlite3GetTempRange(pParse,nArg);
        sqlite3ExprCodeExprList(pParse,pWin->pOwner->x.pList,regArg,0,0);

        for (iEnd = sqlite3VdbeCurrentAddr(v); iOp < iEnd; iOp++) {
          CVdbeOp *pOp = sqlite3VdbeGetOp(v,iOp);
          if (pOp->opcode == OP_Column && pOp->p1 == pMWin->iEphCsr) {
            pOp->p1 = csr;
          }
        }
      }
      if (pFunc->funcFlags & SQLITE_FUNC_NEEDCOLL) {
        CCollSeq *pColl;
        //assert( nArg>0 );
        //assert( ExprUseXList(pWin->pOwner) );
        pColl = sqlite3ExprNNCollSeq(pParse,pWin->pOwner->x.pList->a[0].pExpr);
        sqlite3VdbeAddOp4(v,OP_CollSeq,0,0,0,pColl(U8 *),P4_COLLSEQ);
      }
      sqlite3MayAbort(pParse);
      if (bInverse) {
        iSkip = p->regSkipInv;
      } else {
        iSkip = p->regSkipStep;
      }
      if (iSkip) {
        // Rows that are in no frame must not reach xStep or xInverse.
        addrSkip = sqlite3VdbeAddOp3(v,OP_IfPos,iSkip,0,1);
      }
      if (bInverse) {
        sq_t2 = OP_AggInverse;
      } else {
        sq_t2 = OP_AggStep;
      }
      sqlite3VdbeAddOp3(v,sq_t2,bInverse,regArg,pWin->regAccum);
      sqlite3VdbeAppendP4(v,pFunc,P4_FUNCDEF);
      sqlite3VdbeChangeP5(v,nArg & 0xFFFF);
      if (addrSkip) {
        sqlite3VdbeJumpHere(v,addrSkip);
      }
      if (pWin->bExprArgs) {
        sqlite3ReleaseTempRange(pParse,regArg,nArg);
      }
    }

    if (addrIf) {
      sqlite3VdbeJumpHere(v,addrIf);
    }
  }
}

//Generate VM code to invoke either xValue() (bFin==0) or xFinalize()
//(bFin==1) for each window function in the linked list starting at
//pMWin. Or, for built-in window-functions that do not use the standard
//API, generate the equivalent VM code.
U0 windowAggFinal(CWindowCodeArg *p, I32 bFin)
{
  CParse *pParse = p->pParse;
  CWindow *pMWin = p->pMWin;
  CVdbe *v = sqlite3GetVdbe(pParse);
  CWindow *pWin;

  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    if (pMWin->regStartRowid == 0 && (pWin->pWFunc->funcFlags & SQLITE_FUNC_MINMAX) &&
        pWin->eStart != SQTK_UNBOUNDED) {
      sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regResult);
      sqlite3VdbeAddOp1(v,OP_Last,pWin->csrApp);
      sqlite3VdbeAddOp3(v,OP_Column,pWin->csrApp,0,pWin->regResult);
      sqlite3VdbeJumpHere(v,sqlite3VdbeCurrentAddr(v) - 2);
    } else if (pWin->regApp) {
      //assert( pMWin->regStartRowid==0 );
    } else {
      I64 nArg = windowArgCount(pWin);
      sqlite3MayAbort(pParse);
      if (bFin) {
        sqlite3VdbeAddOp2(v,OP_AggFinal,pWin->regAccum,nArg);
        sqlite3VdbeAppendP4(v,pWin->pWFunc,P4_FUNCDEF);
        sqlite3VdbeAddOp2(v,OP_Copy,pWin->regAccum,pWin->regResult);
        sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regAccum);
      } else {
        sqlite3VdbeAddOp3(v,OP_AggValue,pWin->regAccum,nArg,pWin->regResult);
        sqlite3VdbeAppendP4(v,pWin->pWFunc,P4_FUNCDEF);
      }
    }
  }
}

//Generate code to calculate the current values of all window functions in the
//p->pMWin list by doing a full scan of the current window frame. Store the
//results in the Window.regResult registers, ready to return the upper
//layer.
U0 windowFullScan(CWindowCodeArg *p)
{
  CWindow *pWin;
  CParse *pParse = p->pParse;
  CWindow *pMWin = p->pMWin;
  CVdbe *v = p->pVdbe;

  I64 regCRowid = 0;  //Current rowid value
  I64 regCPeer = 0;  //Current peer values
  I64 regRowid = 0;  //AggStep rowid value
  I64 regPeer = 0;  //AggStep peer values

  I64 nPeer;
  I64 lblNext;
  I64 lblBrk;
  I64 addrNext;
  I64 csr;

  //assert( pMWin!=0 );
  csr = pMWin->csrApp;
  if (pMWin->pOrderBy) {
    nPeer = pMWin->pOrderBy->nExpr;
  } else {
    nPeer = 0;
  }

  lblNext = sqlite3VdbeMakeLabel(pParse);
  lblBrk = sqlite3VdbeMakeLabel(pParse);

  regCRowid = sqlite3GetTempReg(pParse);
  regRowid = sqlite3GetTempReg(pParse);
  if (nPeer) {
    regCPeer = sqlite3GetTempRange(pParse,nPeer);
    regPeer = sqlite3GetTempRange(pParse,nPeer);
  }

  sqlite3VdbeAddOp2(v,OP_Rowid,pMWin->iEphCsr,regCRowid);
  windowReadPeerValues(p,pMWin->iEphCsr,regCPeer);

  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regAccum);
  }

  sqlite3VdbeAddOp3(v,OP_SeekGE,csr,lblBrk,pMWin->regStartRowid);
  addrNext = sqlite3VdbeCurrentAddr(v);
  sqlite3VdbeAddOp2(v,OP_Rowid,csr,regRowid);
  sqlite3VdbeAddOp3(v,OP_Gt,pMWin->regEndRowid,lblBrk,regRowid);

  if (pMWin->eExclude == SQTK_CURRENT) {
    sqlite3VdbeAddOp3(v,OP_Eq,regCRowid,lblNext,regRowid);
  } else if (pMWin->eExclude != SQTK_NO) {
    I64 addr;
    I64 addrEq = 0;
    CKeyInfo *pKeyInfo = 0;

    if (pMWin->pOrderBy) {
      pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pMWin->pOrderBy,0,0);
    }
    if (pMWin->eExclude == SQTK_TIES) {
      addrEq = sqlite3VdbeAddOp3(v,OP_Eq,regCRowid,0,regRowid);
    }
    if (pKeyInfo) {
      windowReadPeerValues(p,csr,regPeer);
      sqlite3VdbeAddOp3(v,OP_Compare,regPeer,regCPeer,nPeer);
      sqlite3VdbeAppendP4(v,pKeyInfo(U8 *),P4_KEYINFO);
      addr = sqlite3VdbeCurrentAddr(v) + 1;
      sqlite3VdbeAddOp3(v,OP_Jump,addr,lblNext,addr);
    } else {
      sqlite3VdbeAddOp2(v,OP_Goto,0,lblNext);
    }
    if (addrEq) {
      sqlite3VdbeJumpHere(v,addrEq);
    }
  }

  windowAggStep(p,pMWin,csr,0,p->regArg);

  sqlite3VdbeResolveLabel(v,lblNext);
  sqlite3VdbeAddOp2(v,OP_Next,csr,addrNext);
  sqlite3VdbeJumpHere(v,addrNext - 1);
  sqlite3VdbeJumpHere(v,addrNext + 1);
  sqlite3ReleaseTempReg(pParse,regRowid);
  sqlite3ReleaseTempReg(pParse,regCRowid);
  if (nPeer) {
    sqlite3ReleaseTempRange(pParse,regPeer,nPeer);
    sqlite3ReleaseTempRange(pParse,regCPeer,nPeer);
  }

  windowAggFinal(p,1);
}

//Invoke the sub-routine at regGosub (generated by code in select.c) to
//return the current row of Window.iEphCsr. If all window functions are
//aggregate window functions that use the standard API, a single
//OP_Gosub instruction is all that this routine generates. Extra VM code
//for per-row processing is only generated for the following built-in window
//functions:
//  nth_value()
//  first_value()
//  lag()
//  lead()
U0 windowReturnOneRow(CWindowCodeArg *p)
{
  I64 sq_t1;
  I64 sq_t2;
  CWindow *pMWin = p->pMWin;
  CVdbe *v = p->pVdbe;

  if (pMWin->regStartRowid) {
    windowFullScan(p);
  } else {
    CParse *pParse = p->pParse;
    CWindow *pWin;

    for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
      CFuncDef *pFunc = pWin->pWFunc;
      //assert( ExprUseXList(pWin->pOwner) );
      if (pFunc->zName == nth_valueName || pFunc->zName == first_valueName) {
        I64 csr = pWin->csrApp;
        I64 lbl = sqlite3VdbeMakeLabel(pParse);
        I64 tmpReg = sqlite3GetTempReg(pParse);
        sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regResult);

        if (pFunc->zName == nth_valueName) {
          sqlite3VdbeAddOp3(v,OP_Column,pMWin->iEphCsr,pWin->iArgCol + 1,tmpReg);
          windowCheckValue(pParse,tmpReg,2);
        } else {
          sqlite3VdbeAddOp2(v,OP_Integer,1,tmpReg);
        }
        sqlite3VdbeAddOp3(v,OP_Add,tmpReg,pWin->regApp,tmpReg);
        sqlite3VdbeAddOp3(v,OP_Gt,pWin->regApp + 1,lbl,tmpReg);
        sqlite3VdbeAddOp3(v,OP_SeekRowid,csr,0,tmpReg);
        sqlite3VdbeAddOp3(v,OP_Column,csr,pWin->iArgCol,pWin->regResult);
        sqlite3VdbeResolveLabel(v,lbl);
        sqlite3ReleaseTempReg(pParse,tmpReg);
      } else if (pFunc->zName == leadName || pFunc->zName == lagName) {
        I64 nArg = pWin->pOwner->x.pList->nExpr;
        csr = pWin->csrApp;
        lbl = sqlite3VdbeMakeLabel(pParse);
        tmpReg = sqlite3GetTempReg(pParse);
        I64 iEph = pMWin->iEphCsr;

        if (nArg < 3) {
          sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regResult);
        } else {
          sqlite3VdbeAddOp3(v,OP_Column,iEph,pWin->iArgCol + 2,pWin->regResult);
        }
        sqlite3VdbeAddOp2(v,OP_Rowid,iEph,tmpReg);
        if (nArg < 2) {
          I64 val;
          if (pFunc->zName == leadName) {
            sq_t1 = 1;
          } else {
            sq_t1 = -1;
          }
          val = sq_t1;
          sqlite3VdbeAddOp2(v,OP_AddImm,tmpReg,val);
        } else {
          I64 op;
          if (pFunc->zName == leadName) {
            sq_t2 = OP_Add;
          } else {
            sq_t2 = OP_Subtract;
          }
          op = sq_t2;
          I64 tmpReg2 = sqlite3GetTempReg(pParse);
          sqlite3VdbeAddOp3(v,OP_Column,iEph,pWin->iArgCol + 1,tmpReg2);
          sqlite3VdbeAddOp3(v,op,tmpReg2,tmpReg,tmpReg);
          sqlite3ReleaseTempReg(pParse,tmpReg2);
        }

        sqlite3VdbeAddOp3(v,OP_SeekRowid,csr,lbl,tmpReg);
        sqlite3VdbeAddOp3(v,OP_Column,csr,pWin->iArgCol,pWin->regResult);
        sqlite3VdbeResolveLabel(v,lbl);
        sqlite3ReleaseTempReg(pParse,tmpReg);
      }
    }
  }
  sqlite3VdbeAddOp2(v,OP_Gosub,p->regGosub,p->addrGosub);
}

//Generate code to set the accumulator register for each window function
//in the linked list passed as the second argument to NULL. And perform
//any equivalent initialization required by any built-in window functions
//in the list.
I32 windowInitAccum(CParse *pParse, CWindow *pMWin)
{
  CVdbe *v = sqlite3GetVdbe(pParse);
  I64 regArg;
  I64 nArg = 0;
  CWindow *pWin;
  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    CFuncDef *pFunc = pWin->pWFunc;
    //assert( pWin->regAccum );
    sqlite3VdbeAddOp2(v,OP_Null,0,pWin->regAccum);
    if (nArg > windowArgCount(pWin)) {
      nArg = nArg;
    } else {
      nArg = windowArgCount(pWin);
    }
    if (pMWin->regStartRowid == 0) {
      if (pFunc->zName == nth_valueName || pFunc->zName == first_valueName) {
        sqlite3VdbeAddOp2(v,OP_Integer,0,pWin->regApp);
        sqlite3VdbeAddOp2(v,OP_Integer,0,pWin->regApp + 1);
      }

      if ((pFunc->funcFlags & SQLITE_FUNC_MINMAX) && pWin->csrApp) {
        //assert( pWin->eStart!=TK_UNBOUNDED );
        sqlite3VdbeAddOp1(v,OP_ResetSorter,pWin->csrApp);
        sqlite3VdbeAddOp2(v,OP_Integer,0,pWin->regApp + 1);
      }
    }
  }
  regArg = pParse->nMem + 1;
  pParse->nMem += nArg;
  return regArg;
}

//Return true if the current frame should be cached in the ephemeral table,
//even if there are no xInverse() calls required.
I32 windowCacheFrame(CWindow *pMWin)
{
  CWindow *pWin;
  if (pMWin->regStartRowid) {
    return 1;
  }
  for (pWin = pMWin; pWin; pWin = pWin->pNextWin) {
    CFuncDef *pFunc = pWin->pWFunc;
    if (pFunc->zName == nth_valueName || pFunc->zName == first_valueName ||
        pFunc->zName == leadName || pFunc->zName == lagName) {
      return 1;
    }
  }
  return 0;
}

//regOld and regNew are each the first register in an array of size
//pOrderBy->nExpr. This function generates code to compare the two
//arrays of registers using the collation sequences and other comparison
//parameters specified by pOrderBy.
//If the two arrays are not equal, the contents of regNew is copied to
//regOld and control falls through. Otherwise, if the contents of the arrays
//are equal, an OP_Goto is executed. The address of the OP_Goto is returned.
U0 windowIfNewPeer(CParse *pParse, CExprList *pOrderBy, I32 regNew, I32 regOld, I32 addr)
{
  CVdbe *v = sqlite3GetVdbe(pParse);
  if (pOrderBy) {
    I64 nVal = pOrderBy->nExpr;
    CKeyInfo *pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pOrderBy,0,0);
    sqlite3VdbeAddOp3(v,OP_Compare,regOld,regNew,nVal);
    sqlite3VdbeAppendP4(v,pKeyInfo(U8 *),P4_KEYINFO);
    sqlite3VdbeAddOp3(v,OP_Jump,sqlite3VdbeCurrentAddr(v) + 1,addr,sqlite3VdbeCurrentAddr(v) + 1);
    sqlite3VdbeAddOp3(v,OP_Copy,regNew,regOld,nVal - 1);
  } else {
    sqlite3VdbeAddOp2(v,OP_Goto,0,addr);
  }
}

//This function is called as part of generating VM programs for RANGE
//offset PRECEDING/FOLLOWING frame boundaries. Assuming "ASC" order for
//the ORDER BY term in the window, and that argument op is OP_Ge, it generates
//code equivalent to:
//  if( csr1.peerVal + regVal >= csr2.peerVal ) goto lbl;
//The value of parameter op may also be OP_Gt or OP_Le. In these cases the
//operator in the above pseudo-code is replaced with ">" or "<=", respectively.
//If the sort-order for the ORDER BY term in the window is DESC, then the
//comparison is reversed. Instead of adding regVal to csr1.peerVal, it is
//subtracted. And the comparison operator is inverted to - ">=" becomes "<=",
//">" becomes "<", and so on. So, with DESC sort order, if the argument op
//is OP_Ge, the test is logically:
//  if( csr1.peerVal - regVal <= csr2.peerVal ) goto lbl;
//But in the DESC case, to avoid integer overflow in some cases, in practice:
//  if( csr1.peerVal <= csr2.peerVal + regVal ) goto lbl;
//A special type of arithmetic is used such that if the peer-value that
//regVal is added to is not a numeric type (real or integer), then the
//result of the addition is a copy of that peer-value.
U0 windowCodeRangeTest(CWindowCodeArg *p, I32 op, I32 csr1, I32 regVal, I32 csr2, I32 lbl)
{
  I64 sq_t1;
  CParse *pParse = p->pParse;
  CVdbe *v = sqlite3GetVdbe(pParse);
  CExprList *pOrderBy = p->pMWin->pOrderBy;  //ORDER BY clause for window
  I64 reg1 = sqlite3GetTempReg(pParse);  //Reg. for csr1.peerVal+regVal
  I64 reg2 = sqlite3GetTempReg(pParse);  //Reg. for csr2.peerVal
  I64 regString = SqI32(++pParse->nMem);  //Reg. for constant value ''
  I64 regArith = reg1;  //Register to add regVal to
  I64 bDesc = 0;  //True for DESC ORDER BY
  I64 addrGe;  //Jump destination
  I64 addrDone = sqlite3VdbeMakeLabel(pParse);  //Address past OP_Ge
  CCollSeq *pColl;

  // Read the peer-value from each cursor into a register
  windowReadPeerValues(p,csr1,reg1);
  windowReadPeerValues(p,csr2,reg2);

  //assert( op==OP_Ge || op==OP_Gt || op==OP_Le );
  //assert( pOrderBy && pOrderBy->nExpr==1 );
  if (pOrderBy->a[0].fg.sortFlags & KEYINFO_ORDER_DESC) {
    switch (op) {
      case OP_Ge:
      op = OP_Le;
      break;
      case OP_Gt:
      op = OP_Lt;
      break;
      default:
      //assert( op==OP_Le );
      op = OP_Ge;
      break;
    }
    bDesc = 1;
    regArith = reg2;
  }

  // If the BIGNULL flag is set for the ORDER BY, then it is required to
  //consider NULL values to be larger than all other values, instead of
  //the usual smaller. The VDBE opcodes OP_Ge and so on do not handle this
  //(and adding that capability causes a performance regression), so
  //instead if the BIGNULL flag is set then cases where either reg1 or
  //reg2 are NULL are handled separately in the following block. The code
  //generated is equivalent to:

  //  if( reg1 IS NULL ){
  //    if( op==OP_Ge ) goto lbl;
  //    if( op==OP_Gt && reg2 IS NOT NULL ) goto lbl;
  //    if( op==OP_Le && reg2 IS NULL ) goto lbl;
  //  }else if( reg2 IS NULL ){
  //    if( op==OP_Le ) goto lbl;
  //  }

  //Additionally, if either reg1 or reg2 are NULL but the jump to lbl is
  //not taken, control jumps over the comparison operator coded below this
  //block.
  if (pOrderBy->a[0].fg.sortFlags & KEYINFO_ORDER_BIGNULL) {
    // This block runs if reg1 contains a NULL.
    I64 addr = sqlite3VdbeAddOp1(v,OP_NotNull,reg1);
    switch (op) {
      case OP_Ge:
      sqlite3VdbeAddOp2(v,OP_Goto,0,lbl);
      break;
      case OP_Gt:
      sqlite3VdbeAddOp2(v,OP_NotNull,reg2,lbl);
      break;
      case OP_Le:
      sqlite3VdbeAddOp2(v,OP_IsNull,reg2,lbl);
      break;
      default:
      //assert( op==OP_Lt );  //no-op
      break;
    }
    sqlite3VdbeAddOp2(v,OP_Goto,0,addrDone);

    // This block runs if reg1 is not NULL, but reg2 is.
    sqlite3VdbeJumpHere(v,addr);
    if (op == OP_Gt || op == OP_Ge) {
      sq_t1 = addrDone;
    } else {
      sq_t1 = lbl;
    }
    sqlite3VdbeAddOp2(v,OP_IsNull,reg2,sq_t1);
  }

  // Register regArith currently contains a peer-value - csr1.peerVal for
  //ASC, or csr2.peerVal for DESC. This block adds the numeric value in
  //regVal to it. Or, if regArith is not numeric (it is a NULL, a text value
  //or a blob), then leave it as it is. In pseudo-code, this is implemented
  //as:

  //  if( regArith>='' ) goto addrGe;
  //  regArith = regArith + regVal
  //  addrGe:

  //Since all strings and blobs are greater-than-or-equal-to an empty string,
  //the addition is skipped for these, as required. If regArith is a NULL,
  //then the arithmetic is performed, but since adding to NULL is always
  //NULL anyway, this case is handled as required too.
  sqlite3VdbeAddOp4(v,OP_String8,0,regString,0,"",P4_STATIC);
  addrGe = sqlite3VdbeAddOp3(v,OP_Ge,regString,0,regArith);

  // For OP_Ge and OP_Gt (ASC), or OP_Le and OP_Lt (DESC), if the condition
  //is already true before regVal is added, jump to lbl immediately.
  //Mathematically this makes no difference, as regVal is non-negative.
  //But floating point rounding (e.g. when a large integer is converted
  //to a real for the addition) can cause (X + regVal) to be less than X.
  if ((!bDesc && (op == OP_Ge || op == OP_Gt)) || (bDesc && (op == OP_Le || op == OP_Lt))) {
    sqlite3VdbeAddOp3(v,op,reg2,lbl,reg1);
  }
  sqlite3VdbeAddOp3(v,OP_Add,regVal,regArith,regArith);
  sqlite3VdbeJumpHere(v,addrGe);

  // Compare registers reg2 and reg1, taking the jump if required. Note that
  //control skips over this test if the BIGNULL flag is set and either
  //reg1 or reg2 contain a NULL value.
  sqlite3VdbeAddOp3(v,op,reg2,lbl,reg1);
  pColl = sqlite3ExprNNCollSeq(pParse,pOrderBy->a[0].pExpr);
  sqlite3VdbeAppendP4(v,pColl(U8 *),P4_COLLSEQ);
  sqlite3VdbeChangeP5(v,SQLITE_NULLEQ);
  sqlite3VdbeResolveLabel(v,addrDone);

  //assert( op==OP_Ge || op==OP_Gt || op==OP_Lt || op==OP_Le );
  sqlite3ReleaseTempReg(pParse,reg1);
  sqlite3ReleaseTempReg(pParse,reg2);

}

//Helper function for sqlite3WindowCodeStep(). Each call to this function
//generates VM code for a single RETURN_ROW, AGGSTEP or AGGINVERSE
//operation. Refer to the header comment for sqlite3WindowCodeStep() for
//details.
I32 windowCodeOp(CWindowCodeArg *p, I32 op, I32 regCountdown, I32 jumpOnEof)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 csr;
  I64 reg_;
  CParse *pParse = p->pParse;
  CWindow *pMWin = p->pMWin;
  I64 ret = 0;
  CVdbe *v = p->pVdbe;
  I64 addrContinue = 0;
  I64 bPeer = pMWin->eFrmType != SQTK_ROWS;

  I64 lblDone = sqlite3VdbeMakeLabel(pParse);
  I64 addrNextRange = 0;

  // Special case - WINDOW_AGGINVERSE is always a no-op if the frame
  //starts with UNBOUNDED PRECEDING.
  if (op == WINDOW_AGGINVERSE && pMWin->eStart == SQTK_UNBOUNDED) {
    //assert( regCountdown==0 && jumpOnEof==0 );
    return 0;
  }

  if (regCountdown > 0) {
    if (pMWin->eFrmType == SQTK_RANGE) {
      addrNextRange = sqlite3VdbeCurrentAddr(v);
      //assert( op==WINDOW_AGGINVERSE || op==WINDOW_AGGSTEP );
      if (op == WINDOW_AGGINVERSE) {
        if (pMWin->eStart == SQTK_FOLLOWING) {
          windowCodeRangeTest(p,OP_Le,p->current.csr,regCountdown,p->start_.csr,lblDone);
        } else {
          windowCodeRangeTest(p,OP_Ge,p->start_.csr,regCountdown,p->current.csr,lblDone);
        }
      } else {
        windowCodeRangeTest(p,OP_Gt,p->end_.csr,regCountdown,p->current.csr,lblDone);
      }
    } else {
      sqlite3VdbeAddOp3(v,OP_IfPos,regCountdown,lblDone,1);
    }
  }

  if (op == WINDOW_RETURN_ROW && pMWin->regStartRowid == 0) {
    windowAggFinal(p,0);
  }
  addrContinue = sqlite3VdbeCurrentAddr(v);

  // If this is a (RANGE BETWEEN a FOLLOWING AND b FOLLOWING) or
  //(RANGE BETWEEN b PRECEDING AND a PRECEDING) frame, ensure the
  //start cursor does not advance past the end cursor within the
  //temporary table. It otherwise might, if (a>b). Also ensure that,
  //if the input cursor is still finding new rows, that the end
  //cursor does not go past it to EOF.
  if (pMWin->eStart == pMWin->eEnd && regCountdown && pMWin->eFrmType == SQTK_RANGE) {
    I64 regRowid1 = sqlite3GetTempReg(pParse);
    I64 regRowid2 = sqlite3GetTempReg(pParse);
    if (op == WINDOW_AGGINVERSE) {
      sqlite3VdbeAddOp2(v,OP_Rowid,p->start_.csr,regRowid1);
      sqlite3VdbeAddOp2(v,OP_Rowid,p->end_.csr,regRowid2);
      sqlite3VdbeAddOp3(v,OP_Ge,regRowid2,lblDone,regRowid1);
    } else if (p->regRowid) {
      sqlite3VdbeAddOp2(v,OP_Rowid,p->end_.csr,regRowid1);
      sqlite3VdbeAddOp3(v,OP_Ge,p->regRowid,lblDone,regRowid1);
    }
    sqlite3ReleaseTempReg(pParse,regRowid1);
    sqlite3ReleaseTempReg(pParse,regRowid2);
    //assert( pMWin->eStart==TK_PRECEDING || pMWin->eStart==TK_FOLLOWING );
  }

  switch (op) {
    case WINDOW_RETURN_ROW:
    csr = p->current.csr;
    reg_ = p->current.reg_;
    windowReturnOneRow(p);
    break;

    case WINDOW_AGGINVERSE:
    csr = p->start_.csr;
    reg_ = p->start_.reg_;
    if (pMWin->regStartRowid) {
      //assert( pMWin->regEndRowid );
      sqlite3VdbeAddOp2(v,OP_AddImm,pMWin->regStartRowid,1);
    } else {
      windowAggStep(p,pMWin,csr,1,p->regArg);
    }
    break;

    default:
    //assert( op==WINDOW_AGGSTEP );
    csr = p->end_.csr;
    reg_ = p->end_.reg_;
    if (pMWin->regStartRowid) {
      //assert( pMWin->regEndRowid );
      sqlite3VdbeAddOp2(v,OP_AddImm,pMWin->regEndRowid,1);
    } else {
      windowAggStep(p,pMWin,csr,0,p->regArg);
    }
    break;
  }

  if (op == p->eDelete) {
    sqlite3VdbeAddOp1(v,OP_Delete,csr);
    sqlite3VdbeChangeP5(v,OPFLAG_SAVEPOSITION);
  }

  if (jumpOnEof) {
    sqlite3VdbeAddOp2(v,OP_Next,csr,sqlite3VdbeCurrentAddr(v) + 2);
    ret = sqlite3VdbeAddOp0(v,OP_Goto);
  } else {
    sqlite3VdbeAddOp2(v,OP_Next,csr,sqlite3VdbeCurrentAddr(v) + 1 + bPeer);
    if (bPeer) {
      sqlite3VdbeAddOp2(v,OP_Goto,0,lblDone);
    }
  }

  if (bPeer) {
    I64 nReg;
    if (pMWin->pOrderBy) {
      sq_t1 = pMWin->pOrderBy->nExpr;
    } else {
      sq_t1 = 0;
    }
    nReg = sq_t1;
    I64 regTmp;
    if (nReg) {
      sq_t2 = sqlite3GetTempRange(pParse,nReg);
    } else {
      sq_t2 = 0;
    }
    regTmp = sq_t2;
    windowReadPeerValues(p,csr,regTmp);
    windowIfNewPeer(pParse,pMWin->pOrderBy,regTmp,reg_,addrContinue);
    sqlite3ReleaseTempRange(pParse,regTmp,nReg);
  }

  if (addrNextRange) {
    sqlite3VdbeAddOp2(v,OP_Goto,0,addrNextRange);
  }
  sqlite3VdbeResolveLabel(v,lblDone);
  return ret;
}

//Allocate and return a duplicate of the Window object indicated by the
//third argument. Set the Window.pOwner field of the new object to
//pOwner.
CWindow *sqlite3WindowDup(Csqlite3 *db, CExpr *pOwner, CWindow *p)
{
  CWindow *pNew = 0;
  if (p) {
    pNew = sqlite3DbMallocZero(db,sizeof(CWindow));
    if (pNew) {
      pNew->zName = sqlite3DbStrDup(db,p->zName);
      pNew->zBase = sqlite3DbStrDup(db,p->zBase);
      pNew->pFilter = sqlite3ExprDup(db,p->pFilter,0);
      pNew->pWFunc = p->pWFunc;
      pNew->pPartition = sqlite3ExprListDup(db,p->pPartition,0);
      pNew->pOrderBy = sqlite3ExprListDup(db,p->pOrderBy,0);
      pNew->eFrmType = p->eFrmType;
      pNew->eEnd = p->eEnd;
      pNew->eStart = p->eStart;
      pNew->eExclude = p->eExclude;
      pNew->regResult = p->regResult;
      pNew->regAccum = p->regAccum;
      pNew->iArgCol = p->iArgCol;
      pNew->iEphCsr = p->iEphCsr;
      pNew->bExprArgs = p->bExprArgs;
      pNew->pStart = sqlite3ExprDup(db,p->pStart,0);
      pNew->pEnd = sqlite3ExprDup(db,p->pEnd,0);
      pNew->pOwner = pOwner;
      pNew->bImplicitFrame = p->bImplicitFrame;
    }
  }
  return pNew;
}

//Return a copy of the linked list of Window objects passed as the
//second argument.
CWindow *sqlite3WindowListDup(Csqlite3 *db, CWindow *p)
{
  CWindow *pWin;
  CWindow *pRet = 0;
  CWindow **pp = &pRet;

  for (pWin = p; pWin; pWin = pWin->pNextWin) {
    *pp = sqlite3WindowDup(db,0,pWin);
    if (*pp == 0) {
      break;
    }
    pp = &(*pp)->pNextWin;
  }

  return pRet;
}

//Return true if it can be determined at compile time that expression
//pExpr evaluates to a value that, when cast to an integer, is greater
//than zero. False otherwise.
//If an OOM error occurs, this function sets the Parse.db.mallocFailed
//flag and returns zero.
I32 windowExprGtZero(CParse *pParse, CExpr *pExpr)
{
  I64 ret = 0;
  Csqlite3 *db = pParse->db;
  CMem *pVal = 0;
  sqlite3ValueFromExpr(db,pExpr,db->enc,SQLITE_AFF_NUMERIC,&pVal);
  if (pVal && sqlite3_value_int64(pVal) > 0) {
    ret = 1;
  }
  sqlite3ValueFree(pVal);
  return ret;
}

//sqlite3WhereBegin() has already been called for the SELECT statement
//passed as the second argument when this function is invoked. It generates
//code to populate the Window.regResult register for each window function
//and invoke the sub-routine at instruction addrGosub once for each row.
//sqlite3WhereEnd() is always called before returning.
//This function handles several different types of window frames, which
//require slightly different processing. The following pseudo code is
//used to implement window frames of the form:
//  ROWS BETWEEN <expr1> PRECEDING AND <expr2> FOLLOWING
//Other window frame types use variants of the following:
//    ... loop started by sqlite3WhereBegin() ...
//      if( new partition ){
//        Gosub flush
//      }
//      Insert new row into eph table.
//      if( first row of partition ){
//        // Rewind three cursors, all open on the eph table.
//        Rewind(csrEnd);
//        Rewind(csrStart);
//        Rewind(csrCurrent);
//        regEnd = <expr2>          // FOLLOWING expression
//        regStart = <expr1>        // PRECEDING expression
//      }else{
//        // First time this branch is taken, the eph table contains two
//        // rows. The first row in the partition, which all three cursors
//        // currently point to, and the following row.
//        AGGSTEP
//        if( (regEnd--)<=0 ){
//          RETURN_ROW
//          if( (regStart--)<=0 ){
//            AGGINVERSE
//          }
//        }
//      }
//    }
//    flush:
//      AGGSTEP
//      while( 1 ){
//        RETURN ROW
//        if( csrCurrent is EOF ) break;
//        if( (regStart--)<=0 ){
//          AggInverse(csrStart)
//          Next(csrStart)
//        }
//      }
//The pseudo-code above uses the following shorthand:
//  AGGSTEP:    invoke the aggregate xStep() function for each window function
//              with arguments read from the current row of cursor csrEnd, then
//              step cursor csrEnd forward one row (i.e. sqlite3BtreeNext()).
//  RETURN_ROW: return a row to the caller based on the contents of the
//              current row of csrCurrent and the current state of all
//              aggregates. Then step cursor csrCurrent forward one row.
//  AGGINVERSE: invoke the aggregate xInverse() function for each window
//              functions with arguments read from the current row of cursor
//              csrStart. Then step csrStart forward one row.
//There are two other ROWS window frames that are handled significantly
//differently from the above - "BETWEEN <expr> PRECEDING AND <expr> PRECEDING"
//and "BETWEEN <expr> FOLLOWING AND <expr> FOLLOWING". These are special
//cases because they change the order in which the three cursors (csrStart,
//csrCurrent and csrEnd) iterate through the ephemeral table. Cases that
//use UNBOUNDED or CURRENT ROW are much simpler variations on one of these
//three.
//  ROWS BETWEEN <expr1> PRECEDING AND <expr2> PRECEDING
//    ... loop started by sqlite3WhereBegin() ...
//      if( new partition ){
//        Gosub flush
//      }
//      Insert new row into eph table.
//      if( first row of partition ){
//        Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//        regEnd = <expr2>
//        regStart = <expr1>
//      }else{
//        if( (regEnd--)<=0 ){
//          AGGSTEP
//        }
//        RETURN_ROW
//        if( (regStart--)<=0 ){
//          AGGINVERSE
//        }
//      }
//    }
//    flush:
//      if( (regEnd--)<=0 ){
//        AGGSTEP
//      }
//      RETURN_ROW
//  ROWS BETWEEN <expr1> FOLLOWING AND <expr2> FOLLOWING
//  ... loop started by sqlite3WhereBegin() ...
//    if( new partition ){
//      Gosub flush
//    }
//    Insert new row into eph table.
//    if( first row of partition ){
//      Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//      regEnd = <expr2>
//      regStart = regEnd - <expr1>
//    }else{
//      AGGSTEP
//      if( (regEnd--)<=0 ){
//        RETURN_ROW
//      }
//      if( (regStart--)<=0 ){
//        AGGINVERSE
//      }
//    }
//  }
//  flush:
//    AGGSTEP
//    while( 1 ){
//      if( (regEnd--)<=0 ){
//        RETURN_ROW
//        if( eof ) break;
//      }
//      if( (regStart--)<=0 ){
//        AGGINVERSE
//        if( eof ) break
//      }
//    }
//    while( !eof csrCurrent ){
//      RETURN_ROW
//    }
//For the most part, the patterns above are adapted to support UNBOUNDED by
//assuming that it is equivalent to "infinity PRECEDING/FOLLOWING" and
//CURRENT ROW by assuming that it is equivalent to "0 PRECEDING/FOLLOWING".
//This is optimized of course - branches that will never be taken and
//conditions that are always true are omitted from the VM code. The only
//exceptional case is:
//  ROWS BETWEEN <expr1> FOLLOWING AND UNBOUNDED FOLLOWING
//    ... loop started by sqlite3WhereBegin() ...
//    if( new partition ){
//      Gosub flush
//    }
//    Insert new row into eph table.
//    if( first row of partition ){
//      Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//      regStart = <expr1>
//    }else{
//      AGGSTEP
//    }
//  }
//  flush:
//    AGGSTEP
//    while( 1 ){
//      if( (regStart--)<=0 ){
//        AGGINVERSE
//        if( eof ) break
//      }
//      RETURN_ROW
//    }
//    while( !eof csrCurrent ){
//      RETURN_ROW
//    }
//Also requiring special handling are the cases:
//  ROWS BETWEEN <expr1> PRECEDING AND <expr2> PRECEDING
//  ROWS BETWEEN <expr1> FOLLOWING AND <expr2> FOLLOWING
//when (expr1 < expr2). This is detected at runtime, not by this function.
//To handle this case, the pseudo-code programs depicted above are modified
//slightly to be:
//    ... loop started by sqlite3WhereBegin() ...
//    if( new partition ){
//      Gosub flush
//    }
//    Insert new row into eph table.
//    if( first row of partition ){
//      Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//      regEnd = <expr2>
//      regStart = <expr1>
//      if( regEnd < regStart ){
//        RETURN_ROW
//        delete eph table contents
//        continue
//      }
//    ...
//The new "continue" statement in the above jumps to the next iteration
//of the outer loop - the one started by sqlite3WhereBegin().
//The various GROUPS cases are implemented using the same patterns as
//ROWS. The VM code is modified slightly so that:
//  1. The else branch in the main loop is only taken if the row just
//     added to the ephemeral table is the start of a new group. In
//     other words, it becomes:
//        ... loop started by sqlite3WhereBegin() ...
//        if( new partition ){
//          Gosub flush
//        }
//        Insert new row into eph table.
//        if( first row of partition ){
//          Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//          regEnd = <expr2>
//          regStart = <expr1>
//        }else if( new group ){
//          ...
//        }
//      }
//  2. Instead of processing a single row, each RETURN_ROW, AGGSTEP or
//     AGGINVERSE step processes the current row of the relevant cursor and
//     all subsequent rows belonging to the same group.
//RANGE window frames are a little different again. As for GROUPS, the
//main loop runs once per group only. And RETURN_ROW, AGGSTEP and AGGINVERSE
//deal in groups instead of rows. As for ROWS and GROUPS, there are three
//basic cases:
//  RANGE BETWEEN <expr1> PRECEDING AND <expr2> FOLLOWING
//    ... loop started by sqlite3WhereBegin() ...
//      if( new partition ){
//        Gosub flush
//      }
//      Insert new row into eph table.
//      if( first row of partition ){
//        Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//        regEnd = <expr2>
//        regStart = <expr1>
//      }else{
//        AGGSTEP
//        while( (csrCurrent.key + regEnd) < csrEnd.key ){
//          RETURN_ROW
//          while( csrStart.key + regStart) < csrCurrent.key ){
//            AGGINVERSE
//          }
//        }
//      }
//    }
//    flush:
//      AGGSTEP
//      while( 1 ){
//        RETURN ROW
//        if( csrCurrent is EOF ) break;
//          while( csrStart.key + regStart) < csrCurrent.key ){
//            AGGINVERSE
//          }
//        }
//      }
//In the above notation, "csr.key" means the current value of the ORDER BY
//expression (there is only ever 1 for a RANGE that uses an <expr> FOLLOWING
//or <expr PRECEDING) read from cursor csr.
//  RANGE BETWEEN <expr1> PRECEDING AND <expr2> PRECEDING
//    ... loop started by sqlite3WhereBegin() ...
//      if( new partition ){
//        Gosub flush
//      }
//      Insert new row into eph table.
//      if( first row of partition ){
//        Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//        regEnd = <expr2>
//        regStart = <expr1>
//      }else{
//        while( (csrEnd.key + regEnd) <= csrCurrent.key ){
//          AGGSTEP
//        }
//        while( (csrStart.key + regStart) < csrCurrent.key ){
//          AGGINVERSE
//        }
//        RETURN_ROW
//      }
//    }
//    flush:
//      while( (csrEnd.key + regEnd) <= csrCurrent.key ){
//        AGGSTEP
//      }
//      while( (csrStart.key + regStart) < csrCurrent.key ){
//        AGGINVERSE
//      }
//      RETURN_ROW
//  RANGE BETWEEN <expr1> FOLLOWING AND <expr2> FOLLOWING
//    ... loop started by sqlite3WhereBegin() ...
//      if( new partition ){
//        Gosub flush
//      }
//      Insert new row into eph table.
//      if( first row of partition ){
//        Rewind(csrEnd) ; Rewind(csrStart) ; Rewind(csrCurrent)
//        regEnd = <expr2>
//        regStart = <expr1>
//      }else{
//        AGGSTEP
//        while( (csrCurrent.key + regEnd) < csrEnd.key ){
//          while( (csrCurrent.key + regStart) > csrStart.key ){
//            AGGINVERSE
//          }
//          RETURN_ROW
//        }
//      }
//    }
//    flush:
//      AGGSTEP
//      while( 1 ){
//        while( (csrCurrent.key + regStart) > csrStart.key ){
//          AGGINVERSE
//          if( eof ) break "while( 1 )" loop.
//        }
//        RETURN_ROW
//      }
//      while( !eof csrCurrent ){
//        RETURN_ROW
//      }
//The text above leaves out many details. Refer to the code and comments
//below for a more complete picture.
U0 sqlite3WindowCodeStep(CParse *pParse, CSelect *p, CWhereInfo *pWInfo, I32 regGosub,
    I32 addrGosub)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  I64 sq_t5;
  I64 sq_t6;
  CWindow *pMWin = p->pWin;
  CExprList *pOrderBy = pMWin->pOrderBy;
  CVdbe *v = sqlite3GetVdbe(pParse);
  I64 csrWrite;  //Cursor used to write to eph. table
  I64 csrInput = p->pSrc->a[0].iCursor;  //Cursor of sub-select
  I64 nInput = p->pSrc->a[0].pSTab->nCol;  //Number of cols returned by sub
  I64 iInput;  //To iterate through sub cols
  I64 addrNe;  //Address of OP_Ne
  I64 addrGosubFlush = 0;  //Address of OP_Gosub to flush:
  I64 addrInteger = 0;  //Address of OP_Integer
  I64 addrEmpty;  //Address of OP_Rewind in flush:
  I64 regNew;  //Array of registers holding new input row
  I64 regRecord;  //regNew array in record form
  I64 regNewPeer = 0;  //Peer values for new row (part of regNew)
  I64 regPeer = 0;  //Peer values for current row
  I64 regFlushPart = 0;  //Register for "Gosub flush_partition"
  CWindowCodeArg s;  //Context object for sub-routines
  I64 lblWhereEnd;  //Label just before sqlite3WhereEnd() code
  I64 regStart = 0;  //Value of <expr> PRECEDING
  I64 regEnd = 0;  //Value of <expr> FOLLOWING

  //assert( pMWin->eStart==TK_PRECEDING || pMWin->eStart==TK_CURRENT
  //       || pMWin->eStart==TK_FOLLOWING || pMWin->eStart==TK_UNBOUNDED
  //  );
  //assert( pMWin->eEnd==TK_FOLLOWING || pMWin->eEnd==TK_CURRENT
  //       || pMWin->eEnd==TK_UNBOUNDED || pMWin->eEnd==TK_PRECEDING
  //  );
  //assert( pMWin->eExclude==0 || pMWin->eExclude==TK_CURRENT
  //       || pMWin->eExclude==TK_GROUP || pMWin->eExclude==TK_TIES
  //       || pMWin->eExclude==TK_NO
  //  );

  lblWhereEnd = sqlite3VdbeMakeLabel(pParse);

  // Fill in the context object
  MemSet(&s,0,sizeof(CWindowCodeArg));
  s.pParse = pParse;
  s.pMWin = pMWin;
  s.pVdbe = v;
  s.regGosub = regGosub;
  s.addrGosub = addrGosub;
  s.current.csr = pMWin->iEphCsr;
  csrWrite = s.current.csr + 1;
  s.start_.csr = s.current.csr + 2;
  s.end_.csr = s.current.csr + 3;

  // Figure out when rows may be deleted from the ephemeral table. There
  //are four options - they may never be deleted (eDelete==0), they may
  //be deleted as soon as they are no longer part of the window frame
  //(eDelete==WINDOW_AGGINVERSE), they may be deleted as after the row
  //has been returned to the caller (WINDOW_RETURN_ROW), or they may
  //be deleted after they enter the frame (WINDOW_AGGSTEP).
  switch (pMWin->eStart) {
    case SQTK_FOLLOWING:
    if (pMWin->eFrmType != SQTK_RANGE && windowExprGtZero(pParse,pMWin->pStart)) {
      s.eDelete = WINDOW_RETURN_ROW;
    }
    break;
    case SQTK_UNBOUNDED:
    if (windowCacheFrame(pMWin) == 0) {
      if (pMWin->eEnd == SQTK_PRECEDING) {
        if (pMWin->eFrmType != SQTK_RANGE && windowExprGtZero(pParse,pMWin->pEnd)) {
          s.eDelete = WINDOW_AGGSTEP;
        }
      } else {
        s.eDelete = WINDOW_RETURN_ROW;
      }
    }
    break;
    default:
    s.eDelete = WINDOW_AGGINVERSE;
    break;
  }

  // Allocate registers for the array of values from the sub-query, the
  //same values in record form, and the rowid used to insert said record
  //into the ephemeral table.
  regNew = pParse->nMem + 1;
  pParse->nMem += nInput;
  regRecord = SqI32(++pParse->nMem);
  s.regRowid = SqI32(++pParse->nMem);
  if (pMWin->eStart == SQTK_FOLLOWING && pMWin->eFrmType == SQTK_ROWS &&
      pMWin->regStartRowid == 0) {
    s.regSkipStep = SqI32(++pParse->nMem);
    s.regSkipInv = SqI32(++pParse->nMem);
  }

  // If the window frame contains an "<expr> PRECEDING" or "<expr> FOLLOWING"
  //clause, allocate registers to store the results of evaluating each
  //<expr>.
  if (pMWin->eStart == SQTK_PRECEDING || pMWin->eStart == SQTK_FOLLOWING) {
    regStart = SqI32(++pParse->nMem);
  }
  if (pMWin->eEnd == SQTK_PRECEDING || pMWin->eEnd == SQTK_FOLLOWING) {
    regEnd = SqI32(++pParse->nMem);
  }

  // If this is not a "ROWS BETWEEN ..." frame, then allocate arrays of
  //registers to store copies of the ORDER BY expressions (peer values)
  //for the main loop, and for each cursor (start, current and end).
  if (pMWin->eFrmType != SQTK_ROWS) {
    I64 nPeer;
    if (pOrderBy) {
      sq_t1 = pOrderBy->nExpr;
    } else {
      sq_t1 = 0;
    }
    nPeer = sq_t1;
    regNewPeer = regNew + pMWin->nBufferCol;
    if (pMWin->pPartition) {
      regNewPeer += pMWin->pPartition->nExpr;
    }
    regPeer = pParse->nMem + 1;
    pParse->nMem += nPeer;
    s.start_.reg_ = pParse->nMem + 1;
    pParse->nMem += nPeer;
    s.current.reg_ = pParse->nMem + 1;
    pParse->nMem += nPeer;
    s.end_.reg_ = pParse->nMem + 1;
    pParse->nMem += nPeer;
  }

  // Load the column values for the row returned by the sub-select
  //into an array of registers starting at regNew. Assemble them into
  //a record in register regRecord.
  for (iInput = 0; iInput < nInput; iInput++) {
    sqlite3VdbeAddOp3(v,OP_Column,csrInput,iInput,regNew + iInput);
  }
  sqlite3VdbeAddOp3(v,OP_MakeRecord,regNew,nInput,regRecord);

  // An input row has just been read into an array of registers starting
  //at regNew. If the window has a PARTITION clause, this block generates
  //VM code to check if the input row is the start of a new partition.
  //If so, it does an OP_Gosub to an address to be filled in later. The
  //address of the OP_Gosub is stored in local variable addrGosubFlush.
  if (pMWin->pPartition) {
    I64 addr;
    CExprList *pPart = pMWin->pPartition;
    I64 nPart = pPart->nExpr;
    I64 regNewPart = regNew + pMWin->nBufferCol;
    CKeyInfo *pKeyInfo = sqlite3KeyInfoFromExprList(pParse,pPart,0,0);

    regFlushPart = SqI32(++pParse->nMem);
    addr = sqlite3VdbeAddOp3(v,OP_Compare,regNewPart,pMWin->regPart,nPart);
    sqlite3VdbeAppendP4(v,pKeyInfo(U8 *),P4_KEYINFO);
    sqlite3VdbeAddOp3(v,OP_Jump,addr + 2,addr + 4,addr + 2);
    addrGosubFlush = sqlite3VdbeAddOp1(v,OP_Gosub,regFlushPart);
    sqlite3VdbeAddOp3(v,OP_Copy,regNewPart,pMWin->regPart,nPart - 1);
  }

  // Insert the new row into the ephemeral table
  sqlite3VdbeAddOp2(v,OP_NewRowid,csrWrite,s.regRowid);
  sqlite3VdbeAddOp3(v,OP_Insert,csrWrite,regRecord,s.regRowid);
  addrNe = sqlite3VdbeAddOp3(v,OP_Ne,pMWin->regOne,0,s.regRowid);

  // This block is run for the first row of each partition
  s.regArg = windowInitAccum(pParse,pMWin);

  if (regStart) {
    sqlite3ExprCode(pParse,pMWin->pStart,regStart);
    if (pMWin->eFrmType == SQTK_RANGE) {
      sq_t2 = 3;
    } else {
      sq_t2 = 0;
    }
    windowCheckValue(pParse,regStart,0 + sq_t2);
  }
  if (regEnd) {
    sqlite3ExprCode(pParse,pMWin->pEnd,regEnd);
    if (pMWin->eFrmType == SQTK_RANGE) {
      sq_t3 = 3;
    } else {
      sq_t3 = 0;
    }
    windowCheckValue(pParse,regEnd,1 + sq_t3);
  }

  if (pMWin->eFrmType != SQTK_RANGE && pMWin->eStart == pMWin->eEnd && regStart) {
    I64 op;
    if (pMWin->eStart == SQTK_FOLLOWING) {
      sq_t4 = OP_Ge;
    } else {
      sq_t4 = OP_Le;
    }
    op = sq_t4;
    I64 addrGe = sqlite3VdbeAddOp3(v,op,regStart,0,regEnd);  //NeverNull because bound <expr>  //values previously checked
    windowAggFinal(&s,0);
    sqlite3VdbeAddOp1(v,OP_Rewind,s.current.csr);
    windowReturnOneRow(&s);
    sqlite3VdbeAddOp1(v,OP_ResetSorter,s.current.csr);
    sqlite3VdbeAddOp2(v,OP_Goto,0,lblWhereEnd);
    sqlite3VdbeJumpHere(v,addrGe);
  }
  if (s.regSkipStep) {
    // The first <expr> rows of the partition are in no frame.  Keep them
    //out of the aggregate, so that xStep and xInverse never see them.
    sqlite3VdbeAddOp2(v,OP_Copy,regStart,s.regSkipStep);
    sqlite3VdbeAddOp2(v,OP_Copy,regStart,s.regSkipInv);
  }
  if (pMWin->eStart == SQTK_FOLLOWING && pMWin->eFrmType != SQTK_RANGE && regEnd) {
    //assert( pMWin->eEnd==TK_FOLLOWING );
    sqlite3VdbeAddOp3(v,OP_Subtract,regStart,regEnd,regStart);
  }

  if (pMWin->eStart != SQTK_UNBOUNDED) {
    sqlite3VdbeAddOp1(v,OP_Rewind,s.start_.csr);
  }
  sqlite3VdbeAddOp1(v,OP_Rewind,s.current.csr);
  sqlite3VdbeAddOp1(v,OP_Rewind,s.end_.csr);
  if (regPeer && pOrderBy) {
    sqlite3VdbeAddOp3(v,OP_Copy,regNewPeer,regPeer,pOrderBy->nExpr - 1);
    sqlite3VdbeAddOp3(v,OP_Copy,regPeer,s.start_.reg_,pOrderBy->nExpr - 1);
    sqlite3VdbeAddOp3(v,OP_Copy,regPeer,s.current.reg_,pOrderBy->nExpr - 1);
    sqlite3VdbeAddOp3(v,OP_Copy,regPeer,s.end_.reg_,pOrderBy->nExpr - 1);
  }

  sqlite3VdbeAddOp2(v,OP_Goto,0,lblWhereEnd);

  sqlite3VdbeJumpHere(v,addrNe);

  // Beginning of the block executed for the second and subsequent rows.
  if (regPeer) {
    windowIfNewPeer(pParse,pOrderBy,regNewPeer,regPeer,lblWhereEnd);
  }
  if (pMWin->eStart == SQTK_FOLLOWING) {
    windowCodeOp(&s,WINDOW_AGGSTEP,0,0);
    if (pMWin->eEnd != SQTK_UNBOUNDED) {
      if (pMWin->eFrmType == SQTK_RANGE) {
        I64 lbl = sqlite3VdbeMakeLabel(pParse);
        I64 addrNext = sqlite3VdbeCurrentAddr(v);
        windowCodeRangeTest(&s,OP_Ge,s.current.csr,regEnd,s.end_.csr,lbl);
        windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
        windowCodeOp(&s,WINDOW_RETURN_ROW,0,0);
        sqlite3VdbeAddOp2(v,OP_Goto,0,addrNext);
        sqlite3VdbeResolveLabel(v,lbl);
      } else {
        windowCodeOp(&s,WINDOW_RETURN_ROW,regEnd,0);
        windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
      }
    }
  } else if (pMWin->eEnd == SQTK_PRECEDING) {
    I64 bRPS;
    if (pMWin->eStart == SQTK_PRECEDING && pMWin->eFrmType == SQTK_RANGE) {
      sq_t5 = 1;
    } else {
      sq_t5 = 0;
    }
    bRPS = sq_t5;
    windowCodeOp(&s,WINDOW_AGGSTEP,regEnd,0);
    if (bRPS) {
      windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
    }
    windowCodeOp(&s,WINDOW_RETURN_ROW,0,0);
    if (!bRPS) {
      windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
    }
  } else {
    addr = 0;
    windowCodeOp(&s,WINDOW_AGGSTEP,0,0);
    if (pMWin->eEnd != SQTK_UNBOUNDED) {
      if (pMWin->eFrmType == SQTK_RANGE) {
        lbl = 0;
        addr = sqlite3VdbeCurrentAddr(v);
        if (regEnd) {
          lbl = sqlite3VdbeMakeLabel(pParse);
          windowCodeRangeTest(&s,OP_Ge,s.current.csr,regEnd,s.end_.csr,lbl);
        }
        windowCodeOp(&s,WINDOW_RETURN_ROW,0,0);
        windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
        if (regEnd) {
          sqlite3VdbeAddOp2(v,OP_Goto,0,addr);
          sqlite3VdbeResolveLabel(v,lbl);
        }
      } else {
        if (regEnd) {
          addr = sqlite3VdbeAddOp3(v,OP_IfPos,regEnd,0,1);
        }
        windowCodeOp(&s,WINDOW_RETURN_ROW,0,0);
        windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
        if (regEnd) {
          sqlite3VdbeJumpHere(v,addr);
        }
      }
    }
  }

  // End of the main input loop
  sqlite3VdbeResolveLabel(v,lblWhereEnd);
  sqlite3WhereEnd(pWInfo);

  // Fall through
  if (pMWin->pPartition) {
    addrInteger = sqlite3VdbeAddOp2(v,OP_Integer,0,regFlushPart);
    sqlite3VdbeJumpHere(v,addrGosubFlush);
  }

  s.regRowid = 0;
  addrEmpty = sqlite3VdbeAddOp1(v,OP_Rewind,csrWrite);
  if (pMWin->eEnd == SQTK_PRECEDING) {
    if (pMWin->eStart == SQTK_PRECEDING && pMWin->eFrmType == SQTK_RANGE) {
      sq_t6 = 1;
    } else {
      sq_t6 = 0;
    }
    bRPS = sq_t6;
    windowCodeOp(&s,WINDOW_AGGSTEP,regEnd,0);
    if (bRPS) {
      windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
    }
    windowCodeOp(&s,WINDOW_RETURN_ROW,0,0);
  } else if (pMWin->eStart == SQTK_FOLLOWING) {
    I64 addrStart;
    I64 addrBreak1;
    I64 addrBreak2;
    I64 addrBreak3;
    windowCodeOp(&s,WINDOW_AGGSTEP,0,0);
    if (pMWin->eFrmType == SQTK_RANGE) {
      addrStart = sqlite3VdbeCurrentAddr(v);
      addrBreak2 = windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,1);
      addrBreak1 = windowCodeOp(&s,WINDOW_RETURN_ROW,0,1);
    } else if (pMWin->eEnd == SQTK_UNBOUNDED) {
      addrStart = sqlite3VdbeCurrentAddr(v);
      addrBreak1 = windowCodeOp(&s,WINDOW_RETURN_ROW,regStart,1);
      addrBreak2 = windowCodeOp(&s,WINDOW_AGGINVERSE,0,1);
    } else {
      //assert( pMWin->eEnd==TK_FOLLOWING );
      // assert( regStart>=0 );
      //regEnd = regEnd - regStart;
      //regStart = 0;
      sqlite3VdbeAddOp3(v,OP_Subtract,regStart,regEnd,regEnd);
      sqlite3VdbeAddOp2(v,OP_Integer,0,regStart);

      addrStart = sqlite3VdbeCurrentAddr(v);
      addrBreak1 = windowCodeOp(&s,WINDOW_RETURN_ROW,regEnd,1);
      addrBreak2 = windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,1);
    }
    sqlite3VdbeAddOp2(v,OP_Goto,0,addrStart);
    sqlite3VdbeJumpHere(v,addrBreak2);
    addrStart = sqlite3VdbeCurrentAddr(v);
    addrBreak3 = windowCodeOp(&s,WINDOW_RETURN_ROW,0,1);
    sqlite3VdbeAddOp2(v,OP_Goto,0,addrStart);
    sqlite3VdbeJumpHere(v,addrBreak1);
    sqlite3VdbeJumpHere(v,addrBreak3);
  } else {
    I64 addrBreak;
    windowCodeOp(&s,WINDOW_AGGSTEP,0,0);
    addrStart = sqlite3VdbeCurrentAddr(v);
    addrBreak = windowCodeOp(&s,WINDOW_RETURN_ROW,0,1);
    windowCodeOp(&s,WINDOW_AGGINVERSE,regStart,0);
    sqlite3VdbeAddOp2(v,OP_Goto,0,addrStart);
    sqlite3VdbeJumpHere(v,addrBreak);
  }
  sqlite3VdbeJumpHere(v,addrEmpty);

  sqlite3VdbeAddOp1(v,OP_ResetSorter,s.current.csr);
  if (pMWin->pPartition) {
    if (pMWin->regStartRowid) {
      sqlite3VdbeAddOp2(v,OP_Integer,1,pMWin->regStartRowid);
      sqlite3VdbeAddOp2(v,OP_Integer,0,pMWin->regEndRowid);
    }
    sqlite3VdbeChangeP1(v,addrInteger,sqlite3VdbeCurrentAddr(v));
    sqlite3VdbeAddOp1(v,OP_Return,regFlushPart);
  }
}
;;

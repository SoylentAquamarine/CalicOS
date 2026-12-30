//walker.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Walk all expressions linked into the list of Window objects passed
//as the second argument.
I32 walkWindowList(CWalker *pWalker, CWindow *pList, I32 bOneOnly)
{
  CWindow *pWin;
  for (pWin = pList; pWin; pWin = pWin->pNextWin) {
    I64 rc;
    rc = sqlite3WalkExprList(pWalker,pWin->pOrderBy);
    if (rc) {
      return WRC_Abort;
    }
    rc = sqlite3WalkExprList(pWalker,pWin->pPartition);
    if (rc) {
      return WRC_Abort;
    }
    rc = sqlite3WalkExpr(pWalker,pWin->pFilter);
    if (rc) {
      return WRC_Abort;
    }
    rc = sqlite3WalkExpr(pWalker,pWin->pStart);
    if (rc) {
      return WRC_Abort;
    }
    rc = sqlite3WalkExpr(pWalker,pWin->pEnd);
    if (rc) {
      return WRC_Abort;
    }
    if (bOneOnly) {
      break;
    }
  }
  return WRC_Continue;
}

//Walk an expression tree.  Invoke the callback once for each node
//of the expression, while descending.  (In other words, the callback
//is invoked before visiting children.)
//The return value from the callback should be one of the WRC_*
//constants to specify how to proceed with the walk.
//   WRC_Continue      Continue descending down the tree.
//   WRC_Prune         Do not descend into child nodes, but allow
//                     the walk to continue with sibling nodes.
//   WRC_Abort         Do no more callbacks.  Unwind the stack and
//                     return from the top-level walk call.
//The return value from this routine is WRC_Abort to abandon the tree walk
//and WRC_Continue to continue.
I32 sqlite3WalkExprNN(CWalker *pWalker, CExpr *pExpr)
{
  I64 rc;
  while (1) {
    rc = pWalker->xExprCallback(pWalker,pExpr);
    if (rc) {
      return rc & WRC_Abort;
    }
    if (!((pExpr->flags & (65536 | 0x800000)) != 0)) {
      //assert( pExpr->x.pList==0 || pExpr->pRight==0 );
      if (pExpr->pLeft && sqlite3WalkExprNN(pWalker,pExpr->pLeft)) {
        return WRC_Abort;
      }
      if (pExpr->pRight) {
        //assert( !ExprHasProperty(pExpr, EP_WinFunc) );
        pExpr = pExpr->pRight;
        continue;
      } else if ((pExpr->flags & 4096) != 0) {
        //assert( !ExprHasProperty(pExpr, EP_WinFunc) );
        if (sqlite3WalkSelect(pWalker,pExpr->x.pSelect)) {
          return WRC_Abort;
        }
      } else {
        if (pExpr->x.pList) {
          if (sqlite3WalkExprList(pWalker,pExpr->x.pList)) {
            return WRC_Abort;
          }
        }
        if ((pExpr->flags & 0x1000000) != 0) {
          if (walkWindowList(pWalker,pExpr->y.pWin,1)) {
            return WRC_Abort;
          }
        }
      }
    }
    break;
  }
  return WRC_Continue;
}

I32 sqlite3WalkExpr(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr) {
    return sqlite3WalkExprNN(pWalker,pExpr);
  }
  return WRC_Continue;
}

//Call sqlite3WalkExpr() for every expression in list p or until
//an abort request is seen.
I32 sqlite3WalkExprList(CWalker *pWalker, CExprList *p)
{
  I64 i;
  CExprList_item *pItem;
  if (p) {
    for (i = p->nExpr,pItem = p->a; i > 0; i--,pItem++) {
      if (sqlite3WalkExpr(pWalker,pItem->pExpr)) {
        return WRC_Abort;
      }
    }
  }
  return WRC_Continue;
}

//This is a no-op callback for Walker->xSelectCallback2.  If this
//callback is set, then the Select->pWinDefn list is traversed.
U0 sqlite3WalkWinDefnDummyCallback(CWalker *pWalker, CSelect *p)
{
  // No-op
  no_warn pWalker,p;
}

//Walk all expressions associated with SELECT statement p.  Do
//not invoke the SELECT callback on p, but do (of course) invoke
//any expr callbacks and SELECT callbacks that come from subqueries.
//Return WRC_Abort or WRC_Continue.
I32 sqlite3WalkSelectExpr(CWalker *pWalker, CSelect *p)
{
  if (sqlite3WalkExprList(pWalker,p->pEList)) {
    return WRC_Abort;
  }
  if (sqlite3WalkExpr(pWalker,p->pWhere)) {
    return WRC_Abort;
  }
  if (sqlite3WalkExprList(pWalker,p->pGroupBy)) {
    return WRC_Abort;
  }
  if (sqlite3WalkExpr(pWalker,p->pHaving)) {
    return WRC_Abort;
  }
  if (sqlite3WalkExprList(pWalker,p->pOrderBy)) {
    return WRC_Abort;
  }
  if (sqlite3WalkExpr(pWalker,p->pLimit)) {
    return WRC_Abort;
  }
  if (p->pWinDefn) {
    CParse *pParse;
    if (pWalker->xSelectCallback2 == &sqlite3WalkWinDefnDummyCallback ||
        ((pParse = pWalker->pParse) != 0 && IN_RENAME_OBJECT) ||
            pWalker->xSelectCallback2 == sq_fn_sqlite3SelectPopWith) {
      // The following may return WRC_Abort if there are unresolvable
      //symbols (e.g. a table that does not exist) in a window definition.
      I64 rc = walkWindowList(pWalker,p->pWinDefn,0);
      return rc;
    }
  }
  return WRC_Continue;
}

//Walk the parse trees associated with all subqueries in the
//FROM clause of SELECT statement p.  Do not invoke the select
//callback on p, but do invoke it on each FROM clause subquery
//and on any subqueries further down in the tree.  Return
//WRC_Abort or WRC_Continue;
I32 sqlite3WalkSelectFrom(CWalker *pWalker, CSelect *p)
{
  CSrcList *pSrc;
  I64 i;
  CSrcItem *pItem;

  pSrc = p->pSrc;
  if (pSrc) {
    for (i = pSrc->nSrc,pItem = pSrc->a; i > 0; i--,pItem++) {
      if (pItem->fg.isSubquery && sqlite3WalkSelect(pWalker,pItem->u4.pSubq->pSelect)) {
        return WRC_Abort;
      }
      if (pItem->fg.isTabFunc && sqlite3WalkExprList(pWalker,pItem->u1.pFuncArg)) {
        return WRC_Abort;
      }
    }
  }
  return WRC_Continue;
}

//Call sqlite3WalkExpr() for every expression in Select statement p.
//Invoke sqlite3WalkSelect() for subqueries in the FROM clause and
//on the compound select chain, p->pPrior.
//If it is not NULL, the xSelectCallback() callback is invoked before
//the walk of the expressions and FROM clause. The xSelectCallback2()
//method is invoked following the walk of the expressions and FROM clause,
//but only if both xSelectCallback and xSelectCallback2 are both non-NULL
//and if the expressions and FROM clause both return WRC_Continue;
//Return WRC_Continue under normal conditions.  Return WRC_Abort if
//there is an abort request.
//If the Walker does not have an xSelectCallback() then this routine
//is a no-op returning WRC_Continue.
I32 sqlite3WalkSelect(CWalker *pWalker, CSelect *p)
{
  I64 rc;
  if (p == 0) {
    return WRC_Continue;
  }
  if (pWalker->xSelectCallback == 0) {
    return WRC_Continue;
  }
  do {
    rc = pWalker->xSelectCallback(pWalker,p);
    if (rc) {
      return rc & WRC_Abort;
    }
    if (sqlite3WalkSelectExpr(pWalker,p) || sqlite3WalkSelectFrom(pWalker,p)) {
      return WRC_Abort;
    }
    if (pWalker->xSelectCallback2) {
      pWalker->xSelectCallback2(pWalker,p);
    }
    p = p->pPrior;
  } while (p != 0);
  return WRC_Continue;
}

// Increase the walkerDepth when entering a subquery, and
//decrease when leaving the subquery.
I32 sqlite3WalkerDepthIncrease(CWalker *pWalker, CSelect *pSelect)
{
  pWalker->walkerDepth++;
  no_warn pSelect;
  return WRC_Continue;
}

U0 sqlite3WalkerDepthDecrease(CWalker *pWalker, CSelect *pSelect)
{
  pWalker->walkerDepth--;
  no_warn pSelect;
}

//No-op routine for the parse-tree walker.
//When this routine is the Walker.xExprCallback then expression trees
//are walked without any actions being taken at each node.  Presumably,
//when this routine is used for Walker.xExprCallback then
//Walker.xSelectCallback is set to do something useful for every
//subquery in the parser tree.
I32 sqlite3ExprWalkNoop(CWalker *NotUsed, CExpr *NotUsed2)
{
  no_warn NotUsed,NotUsed2;
  return WRC_Continue;
}

//No-op routine for the parse-tree walker for SELECT statements.
//subquery in the parser tree.
I32 sqlite3SelectWalkNoop(CWalker *NotUsed, CSelect *NotUsed2)
{
  no_warn NotUsed,NotUsed2;
  return WRC_Continue;
}

//This is a SELECT-node callback for the expression walker that
//always "fails".  By "fail" in this case, we mean set
//pWalker->eCode to zero and abort.
//This callback is used by multiple expression walkers.
I32 sqlite3SelectWalkFail(CWalker *pWalker, CSelect *NotUsed)
{
  pWalker->eCode = 0;
  no_warn NotUsed;
  return WRC_Abort;
}
;;

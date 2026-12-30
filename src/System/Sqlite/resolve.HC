//resolve.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Walk the expression tree pExpr and increase the aggregate function
//depth (the Expr.op2 field) by N on every TK_AGG_FUNCTION node.
//This needs to occur when copying a TK_AGG_FUNCTION node from an
//outer query into an inner subquery.
//incrAggFunctionDepth(pExpr,n) is the main routine.  incrAggDepth(..)
//is a helper function - a callback for the tree walker.
//See also the sqlite3WindowExtraAggFuncDepth() routine in window.c
I32 incrAggDepth(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_AGG_FUNCTION) {
    pExpr->op2 += pWalker->u.n;
  }
  return WRC_Continue;
}

U0 incrAggFunctionDepth(CExpr *pExpr, I32 N)
{
  if (N > 0) {
    CWalker w;
    MemSet(&w,0,sizeof(CWalker));
    w.xExprCallback = &incrAggDepth;
    w.u.n = N;
    sqlite3WalkExpr(&w,pExpr);
  }
}

//Turn the pExpr expression into an alias for the iCol-th column of the
//result set in pEList.
//If the reference is followed by a COLLATE operator, then make sure
//the COLLATE operator is preserved.  For example:
//    SELECT a+b, c+d FROM t1 ORDER BY 1 COLLATE nocase;
//Should be transformed into:
//    SELECT a+b, c+d FROM t1 ORDER BY (a+b) COLLATE nocase;
//The nSubquery parameter specifies how many levels of subquery the
//alias is removed from the original expression.  The usual value is
//zero but it might be more if the alias is contained within a subquery
//of the original expression.  The Expr.op2 field of TK_AGG_FUNCTION
//structures must be increased by the nSubquery amount.
U0 resolveAlias(CParse *pParse, CExprList *pEList, I32 iCol, CExpr *pExpr, I32 nSubquery)
{
  CExpr *pOrig;  //The iCol-th column of the result set
  CExpr *pDup;  //Copy of pOrig
  Csqlite3 *db;  //The database connection
  I64 bSubtArg;  //True if pExpr is an EP_SubtArg expression

  //assert( iCol>=0 && iCol<pEList->nExpr );
  pOrig = pEList->a[iCol].pExpr;
  //assert( pOrig!=0 );
  //assert( !ExprHasProperty(pExpr, EP_Reduced|EP_TokenOnly) );
  if (pExpr->pAggInfo) {
    return;
  }
  db = pParse->db;
  bSubtArg = (pExpr->flags & 0x80000000) != 0;
  pDup = sqlite3ExprDup(db,pOrig,0);
  if (db->mallocFailed) {
    sqlite3ExprDelete(db,pDup);
    pDup = 0;
  } else {
    CExpr temp;
    incrAggFunctionDepth(pDup,nSubquery);
    if (pExpr->op == SQTK_COLLATE) {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      pDup = sqlite3ExprAddCollateString(pParse,pDup,pExpr->u.zToken);
    }
    MemCpy(&temp,pDup,sizeof(CExpr));
    MemCpy(pDup,pExpr,sizeof(CExpr));
    MemCpy(pExpr,&temp,sizeof(CExpr));
    if (bSubtArg) {
      // The alias was an argument to a function that might use subtypes.
      //Mark the already-resolved copy that replaces it the same way.
      resolveSetOneExprSubtypeArg(pExpr,1);
    }
    if ((pExpr->flags & 0x1000000) != 0) {
      if (pExpr->y.pWin != 0) {
        pExpr->y.pWin->pOwner = pExpr;
      }
    }
    sqlite3ExprDeferredDelete(pParse,pDup);
  }
}

//Subqueries store the original database, table and column names for their
//result sets in ExprList.a[].zSpan, in the form "DATABASE.TABLE.COLUMN",
//and mark the expression-list item by setting ExprList.a[].fg.eEName
//to ENAME_TAB.
//Check to see if the zSpan/eEName of the expression-list item passed to this
//routine matches the zDb, zTab, and zCol.  If any of zDb, zTab, and zCol are
//NULL then those fields will match anything. Return true if there is a match,
//or false otherwise.
//SF_NestedFrom subqueries also store an entry for the implicit rowid (or
//_rowid_, or oid) column by setting ExprList.a[].fg.eEName to ENAME_ROWID,
//and setting zSpan to "DATABASE.TABLE.<rowid-alias>". This type of pItem
//argument matches if zCol is a rowid alias. If it is not NULL, (*pbRowid)
//is set to 1 if there is this kind of match.
I32 sqlite3MatchEName(CExprList_item *pItem, U8 *zCol, U8 *zTab, U8 *zDb, I32 *pbRowid)
{
  I64 n;
  U8 *zSpan;
  I64 eEName = pItem->fg.eEName;
  if (eEName != ENAME_TAB && (eEName != ENAME_ROWID || pbRowid == 0)) {
    return 0;
  }
  //assert( pbRowid==0 || *pbRowid==0 );
  zSpan = pItem->zEName;
  for (n = 0; zSpan[n] && zSpan[n] != '.'; n++) {
  }
  if (zDb && (sqlite3_strnicmp(zSpan,zDb,n) != 0 || zDb[n] != 0)) {
    return 0;
  }
  zSpan += n + 1;
  for (n = 0; zSpan[n] && zSpan[n] != '.'; n++) {
  }
  if (zTab && (sqlite3_strnicmp(zSpan,zTab,n) != 0 || zTab[n] != 0)) {
    return 0;
  }
  zSpan += n + 1;
  if (zCol) {
    if (eEName == ENAME_TAB && sqlite3StrICmp(zSpan,zCol) != 0) {
      return 0;
    }
    if (eEName == ENAME_ROWID && sqlite3IsRowid(zCol) == 0) {
      return 0;
    }
  }
  if (eEName == ENAME_ROWID) {
    *pbRowid = 1;
  }
  return 1;
}

//Return TRUE if the double-quoted string  mis-feature should be supported.
I32 areDoubleQuotedStringsEnabled(Csqlite3 *db, CNameContext *pTopNC)
{
  if (db->init.busy) {
    return 1;
  }  //Always support for legacy schemas
  if (pTopNC->ncFlags & NC_IsDDL) {
    // Currently parsing a DDL statement
    if (sqlite3WritableSchema(db) && (db->flags & SQLITE_DqsDML) != 0) {
      return 1;
    }
    return (db->flags & SQLITE_DqsDDL) != 0;
  } else {
    // Currently parsing a DML statement
    return (db->flags & SQLITE_DqsDML) != 0;
  }
}

//The argument is guaranteed to be a non-NULL Expr node of type TK_COLUMN.
//return the appropriate colUsed mask.
U64 sqlite3ExprColUsed(CExpr *pExpr)
{
  I64 n;
  CTable *pExTab;

  n = pExpr->iColumn;
  //assert( ExprUseYTab(pExpr) );
  pExTab = pExpr->y.pTab;
  //assert( pExTab!=0 );
  //assert( n < pExTab->nCol );
  if ((pExTab->tabFlags & TF_HasGenerated) != 0 &&
      (pExTab->aCol[n].colFlags & COLFLAG_GENERATED) != 0) {
    if (pExTab->nCol >= SqI32(8*8)) {
      return ALLBITS;
    }
    return (1 << pExTab->nCol) - 1;
  } else {
    if (n >= SqI32(8*8)) {
      n = SqI32(8*8) - 1;
    }
    return 1 << n;
  }
}

//Create a new expression term for the column specified by pMatch and
//iColumn.  Append this new expression term to the FULL JOIN Match set
//in *ppList.  Create a new *ppList if this is the first term in the
//set.
U0 extendFJMatch(CParse *pParse, CExprList **ppList, CSrcItem *pMatch, I16 iColumn)
{
  CExpr *pNew = sqlite3ExprAlloc(pParse->db,SQTK_COLUMN,0,0);
  if (pNew) {
    pNew->iTable = pMatch->iCursor;
    pNew->iColumn = iColumn;
    pNew->y.pTab = pMatch->pSTab;
    //assert( (pMatch->fg.jointype & (JT_LEFT|JT_LTORJ))!=0 );
    pNew->flags |= 0x200000;
    *ppList = sqlite3ExprListAppend(pParse,*ppList,pNew);
  }
}

//Return TRUE (non-zero) if zTab is a valid name for the schema table pTab.
I32 isValidSchemaTableName(U8 *zTab, CTable *pTab, U8 *zDb)
{
  U8 *sq_t1;
  U8 *sq_t2;
  U8 *sq_t3;
  U8 *sq_t4;
  U8 *sq_t5;
  U8 *zLegacy;
  //assert( pTab!=0 );
  //assert( pTab->tnum==1 );
  if (sqlite3_strnicmp(zTab,"sqlite_",7) != 0) {
    return 0;
  }
  zLegacy = pTab->zName;
  sq_t1 = "sqlite_temp_master";
  if (SqStrCmp(zLegacy + 7,&sq_t1[7]) == 0) {
    sq_t2 = "sqlite_temp_schema";
    if (sqlite3StrICmp(zTab + 7,&sq_t2[7]) == 0) {
      return 1;
    }
    if (zDb == 0) {
      return 0;
    }
    sq_t3 = "sqlite_master";
    if (sqlite3StrICmp(zTab + 7,&sq_t3[7]) == 0) {
      return 1;
    }
    sq_t4 = "sqlite_schema";
    if (sqlite3StrICmp(zTab + 7,&sq_t4[7]) == 0) {
      return 1;
    }
  } else {
    sq_t5 = "sqlite_schema";
    if (sqlite3StrICmp(zTab + 7,&sq_t5[7]) == 0) {
      return 1;
    }
  }
  return 0;
}

//Given the name of a column of the form X.Y.Z or Y.Z or just Z, look up
//that name in the set of source tables in pSrcList and make the pExpr
//expression node refer back to that source column.  The following changes
//are made to pExpr:
//   pExpr->iDb           Set the index in db->aDb[] of the database X
//                        (even if X is implied).
//   pExpr->iTable        Set to the cursor number for the table obtained
//                        from pSrcList.
//   pExpr->y.pTab        Points to the Table structure of X.Y (even if
//                        X and/or Y are implied.)
//   pExpr->iColumn       Set to the column number within the table.
//   pExpr->op            Set to TK_COLUMN.
//   pExpr->pLeft         Any expression this points to is deleted
//   pExpr->pRight        Any expression this points to is deleted.
//The zDb variable is the name of the database (the "X").  This value may be
//NULL meaning that name is of the form Y.Z or Z.  Any available database
//can be used.  The zTable variable is the name of the table (the "Y").  This
//value can be NULL if zDb is also NULL.  If zTable is NULL it
//means that the form of the name is Z and that columns from any table
//can be used.
//If the name cannot be resolved unambiguously, leave an error message
//in pParse and return WRC_Abort.  Return WRC_Prune on success.
I32 lookupName(CParse *pParse, U8 *zDb, U8 *zTab, CExpr *pRight, CNameContext *pNC, CExpr *pExpr)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 i;
  I64 j;  //Loop counters
  I64 cnt = 0;  //Number of matching column names
  I64 cntTab = 0;  //Number of potential "rowid" matches
  I64 nSubquery = 0;  //How many levels of subquery
  Csqlite3 *db = pParse->db;  //The database connection
  CSrcItem *pItem;  //Use for looping over pSrcList items
  CSrcItem *pMatch = 0;  //The matching pSrcList item
  CNameContext *pTopNC = pNC;  //First namecontext in the list
  CSchema *pSchema = 0;  //Schema of the expression
  I64 eNewExprOp = SQTK_COLUMN;  //New value for pExpr->op on success
  CTable *pTab = 0;  //Table holding the row
  CExprList *pFJMatch = 0;  //Matches for FULL JOIN .. USING
  U8 *zCol = pRight->u.zToken;

  //assert( pNC );  //the name context cannot be NULL.
  //assert( zCol );  //The Z in X.Y.Z cannot be NULL
  //assert( zDb==0 || zTab!=0 );
  //assert( !ExprHasProperty(pExpr, EP_TokenOnly|EP_Reduced) );

  // Initialize the node to no-match
  pExpr->iTable = -1;

  // Translate the schema name in zDb into a pointer to the corresponding
  //schema.  If not found, pSchema will remain NULL and nothing will match
  //resulting in an appropriate error message toward the end of this routine
  if (zDb) {
    if ((pNC->ncFlags & (NC_PartIdx | NC_IsCheck)) != 0) {
      // Silently ignore database qualifiers inside CHECK constraints and
      //partial indices.  Do not raise errors because that might break
      //legacy and because it does not hurt anything to just ignore the
      //database name.
      zDb = 0;
    } else {
      for (i = 0; i < db->nDb; i++) {
        //assert( db->aDb[i].zDbSName );
        if (sqlite3StrICmp(db->aDb[i].zDbSName,zDb) == 0) {
          pSchema = db->aDb[i].pSchema;
          break;
        }
      }
      if (i == db->nDb && sqlite3StrICmp("main",zDb) == 0) {
        // This branch is taken when the main database has been renamed
        //using SQLITE_DBCONFIG_MAINDBNAME.
        pSchema = db->aDb[0].pSchema;
        zDb = db->aDb[0].zDbSName;
      }
    }
  }

  // Start at the inner-most context and move outward until a match is found
  //assert( pNC && cnt==0 );
  do {
    CExprList *pEList;
    CSrcList *pSrcList = pNC->pSrcList;

    if (pSrcList) {
      for (i = 0,pItem = pSrcList->a; i < pSrcList->nSrc; i++,pItem++) {
        pTab = pItem->pSTab;
        //assert( pTab!=0 && pTab->zName!=0 );
        //assert( pTab->nCol>0 || pParse->nErr );
        //assert( (int)pItem->fg.isNestedFrom == IsNestedFrom(pItem));
        if (pItem->fg.isNestedFrom) {
          // In this case, pItem is a subquery that has been formed from a
          //parenthesized subset of the FROM clause terms.  Example:
          //  .... FROM t1 LEFT JOIN (t2 RIGHT JOIN t3 USING(x)) USING(y) ...
          //                         \_________________________/
          //            This pItem -------------^
          I64 hit = 0;
          CSelect *pSel;
          //assert( pItem->fg.isSubquery );
          //assert( pItem->u4.pSubq!=0 );
          pSel = pItem->u4.pSubq->pSelect;
          //assert( pSel!=0 );
          pEList = pSel->pEList;
          //assert( pEList!=0 );
          //assert( pEList->nExpr==pTab->nCol );
          for (j = 0; j < pEList->nExpr; j++) {
            I32 bRowid = 0;  //True if possible rowid match
            if (!sqlite3MatchEName(&pEList->a[j],zCol,zTab,zDb,&bRowid)) {
              continue;
            }
            if (bRowid == 0) {
              if (cnt > 0) {
                if (pItem->fg.isUsing == 0 || sqlite3IdListIndex(pItem->u3.pUsing,zCol) < 0 ||
                    pMatch == pItem) {
                  // Two or more tables have the same column name which is
                  //not joined by USING. Or, a single table has two columns
                  //that match a USING term (if pMatch==pItem). These are both
                  //"ambiguous column name" errors. Signal as much by clearing
                  //pFJMatch and letting cnt go above 1.
                  sqlite3ExprListDelete(db,pFJMatch);
                  pFJMatch = 0;
                } else if ((pItem->fg.jointype & JT_RIGHT) == 0) {
                  // An INNER or LEFT JOIN.  Use the left-most table
                  continue;
                } else if ((pItem->fg.jointype & JT_LEFT) == 0) {
                  // A RIGHT JOIN.  Use the right-most table
                  cnt = 0;
                  sqlite3ExprListDelete(db,pFJMatch);
                  pFJMatch = 0;
                } else {
                  // For a FULL JOIN, we must construct a coalesce() func
                  extendFJMatch(pParse,&pFJMatch,pMatch,pExpr->iColumn);
                }
              }
              cnt++;
              hit = 1;
            } else if (cnt > 0) {
              // This is a potential rowid match, but there has already been
              //a real match found. So this can be ignored.
              continue;
            }
            cntTab++;
            pMatch = pItem;
            pExpr->iColumn = j;
            pEList->a[j].fg.bUsed = 1;

            // rowid cannot be part of a USING clause - assert() this.
            //assert( bRowid==0 || pEList->a[j].fg.bUsingTerm==0 );
            if (pEList->a[j].fg.bUsingTerm) {
              break;
            }
          }
          if (hit || zTab == 0) {
            continue;
          }
        }
        //assert( zDb==0 || zTab!=0 );
        if (zTab) {
          if (zDb) {
            if (pTab->pSchema != pSchema) {
              continue;
            }
            if (pSchema == 0 && SqStrCmp(zDb,"*") != 0) {
              continue;
            }
          }
          if (pItem->zAlias != 0) {
            if (sqlite3StrICmp(zTab,pItem->zAlias) != 0) {
              continue;
            }
          } else if (sqlite3StrICmp(zTab,pTab->zName) != 0) {
            if (pTab->tnum != 1) {
              continue;
            }
            if (!isValidSchemaTableName(zTab,pTab,zDb)) {
              continue;
            }
          }
          //assert( ExprUseYTab(pExpr) );
          if (IN_RENAME_OBJECT && pItem->zAlias) {
            sqlite3RenameTokenRemap(pParse,0,(&pExpr->y.pTab)(U8 *));
          }
        }
        j = sqlite3ColumnIndex(pTab,zCol);
        if (j >= 0) {
          if (cnt > 0) {
            if (pItem->fg.isUsing == 0 || sqlite3IdListIndex(pItem->u3.pUsing,zCol) < 0) {
              // Two or more tables have the same column name which is
              //not joined by USING.  This is an error.  Signal as much
              //by clearing pFJMatch and letting cnt go above 1.
              sqlite3ExprListDelete(db,pFJMatch);
              pFJMatch = 0;
            } else if ((pItem->fg.jointype & JT_RIGHT) == 0) {
              // An INNER or LEFT JOIN.  Use the left-most table
              continue;
            } else if ((pItem->fg.jointype & JT_LEFT) == 0) {
              // A RIGHT JOIN.  Use the right-most table
              cnt = 0;
              sqlite3ExprListDelete(db,pFJMatch);
              pFJMatch = 0;
            } else {
              // For a FULL JOIN, we must construct a coalesce() func
              extendFJMatch(pParse,&pFJMatch,pMatch,pExpr->iColumn);
            }
          }
          cnt++;
          pMatch = pItem;
          // Substitute the rowid (column -1) for the INTEGER PRIMARY KEY.
          //Except when parsing for ALTER TABLE. In that case leave
          //Expr.iColumn set to iCol so that it can be distinguished from
          //literal "rowid" references.
          if (j == pTab->iPKey && !IN_RENAME_OBJECT) {
            pExpr->iColumn = -1;
          } else {
            pExpr->iColumn = SqI16(j);
          }
          if (pItem->fg.isNestedFrom) {
            sqlite3SrcItemColumnUsed(pItem,j);
          }
        }
        if (0 == cnt && (pTab->tabFlags & 512) == 0) {
          // pTab is a potential ROWID match.  Keep track of it and match
          //the ROWID later if that seems appropriate.  (Search for "cntTab"
          //to find related code.)  Only allow a ROWID match if there is
          //a single ROWID match candidate.

          // The (much more common) non-SQLITE_ALLOW_ROWID_IN_VIEW case is
          //simpler since we require exactly one candidate, which will
          //always be a non-VIEW
          cntTab++;
          pMatch = pItem;
        }
      }
      if (pMatch) {
        pExpr->iTable = pMatch->iCursor;
        //assert( ExprUseYTab(pExpr) );
        pExpr->y.pTab = pMatch->pSTab;
        if ((pMatch->fg.jointype & (JT_LEFT | JT_LTORJ)) != 0) {
          pExpr->flags |= 0x200000;
        }
        pSchema = pExpr->y.pTab->pSchema;
      }
    }  //if( pSrcList )

    // If we have not already resolved the name, then maybe
    //it is a new.* or old.* trigger argument reference.  Or
    //maybe it is an excluded.* from an upsert.  Or maybe it is
    //a reference in the RETURNING clause to a table being modified.
    if (cnt == 0 && zDb == 0) {
      pTab = 0;
      if (pParse->pTriggerTab != 0) {
        I64 op = pParse->eTriggerOp;
        //assert( op==TK_DELETE || op==TK_UPDATE || op==TK_INSERT );
        if (pParse->bReturning) {
          if ((pNC->ncFlags & NC_UBaseReg) != 0 && (zTab == 0 || sqlite3StrICmp(zTab,
              pParse->pTriggerTab->zName) == 0 || isValidSchemaTableName(zTab,pParse->pTriggerTab,
                  0))) {
            pExpr->iTable = op != SQTK_DELETE;
            pTab = pParse->pTriggerTab;
          }
        } else if (op != SQTK_DELETE && zTab && sqlite3StrICmp("new",zTab) == 0) {
          pExpr->iTable = 1;
          pTab = pParse->pTriggerTab;
        } else if (op != SQTK_INSERT && zTab && sqlite3StrICmp("old",zTab) == 0) {
          pExpr->iTable = 0;
          pTab = pParse->pTriggerTab;
        }
      }
      // SQLITE_OMIT_TRIGGER
      if ((pNC->ncFlags & NC_UUpsert) != 0 && zTab != 0) {
        CUpsert *pUpsert = pNC->uNC.pUpsert;
        if (pUpsert && sqlite3StrICmp("excluded",zTab) == 0) {
          pTab = pUpsert->pUpsertSrc->a[0].pSTab;
          pExpr->iTable = EXCLUDED_TABLE_NUMBER;
          if (IN_RENAME_OBJECT) {
            sqlite3RenameTokenRemap(pParse,0,(&pExpr->y.pTab)(U8 *));
          }
        }
      }
      // SQLITE_OMIT_UPSERT

      if (pTab) {
        I64 iCol;
        pSchema = pTab->pSchema;
        cntTab++;
        iCol = sqlite3ColumnIndex(pTab,zCol);
        if (iCol >= 0) {
          if (pTab->iPKey == iCol && !IN_RENAME_OBJECT) {
            iCol = -1;
          }
        } else if (sqlite3IsRowid(zCol) && (pTab->tabFlags & 512) == 0) {
          iCol = -1;
        } else {
          iCol = pTab->nCol;
        }
        if (iCol < pTab->nCol) {
          cnt++;
          pMatch = 0;
          if (pExpr->iTable == EXCLUDED_TABLE_NUMBER) {
            //assert( ExprUseYTab(pExpr) );
            pExpr->iColumn = iCol;
            pExpr->y.pTab = pTab;
            if (IN_RENAME_OBJECT) {
              eNewExprOp = SQTK_COLUMN;
            } else {
              pExpr->iTable = pNC->uNC.pUpsert->regData + sqlite3TableColumnToStorage(pTab,
                  SqI16(iCol));
              // Keep the column identity so that the register has the
              //affinity and collation of the column.
              pExpr->op2 = SQTK_COLUMN;
              eNewExprOp = SQTK_REGISTER;
            }
          } else {
            // SQLITE_OMIT_UPSERT
            //assert( ExprUseYTab(pExpr) );
            pExpr->y.pTab = pTab;
            if (pParse->bReturning) {
              eNewExprOp = SQTK_REGISTER;
              pExpr->op2 = SQTK_COLUMN;
              pExpr->iColumn = iCol;
              pExpr->iTable = pNC->uNC.iBaseReg + (pTab->nCol + 1)*pExpr->iTable + sqlite3TableColumnToStorage(pTab,SqI16(iCol)) + 1;
            } else {
              pExpr->iColumn = SqI16(iCol);
              eNewExprOp = SQTK_TRIGGER;
              if (iCol < 0) {
                pExpr->affExpr = SQLITE_AFF_INTEGER;
              } else if (pExpr->iTable == 0) {
                if (iCol >= 32) {
                  sq_t1 = 0xffffffff;
                } else {
                  sq_t1 = (1 << iCol) & 0xFFFFFFFF;
                }
                pParse->oldmask |= sq_t1;
              } else {
                if (iCol >= 32) {
                  sq_t2 = 0xffffffff;
                } else {
                  sq_t2 = (1 << iCol) & 0xFFFFFFFF;
                }
                pParse->newmask |= sq_t2;
              }
              // SQLITE_OMIT_TRIGGER
            }
          }
        }
      }
    }
    // !defined(SQLITE_OMIT_TRIGGER) || !defined(SQLITE_OMIT_UPSERT)

    //Perhaps the name is a reference to the ROWID
    if (cnt == 0 && cntTab >= 1 && pMatch && (pNC->ncFlags & (NC_IdxExpr | NC_GenCol)) == 0 &&
        sqlite3IsRowid(zCol) && ((pMatch->pSTab->tabFlags & 512) == 0 || pMatch->fg.isNestedFrom)) {
      cnt = cntTab;

      if (pMatch->fg.isNestedFrom == 0) {
        pExpr->iColumn = -1;
      }
      pExpr->affExpr = SQLITE_AFF_INTEGER;
    }

    //If the input is of the form Z (not Y.Z or X.Y.Z) then the name Z
    //might refer to an result-set alias.  This happens, for example, when
    //we are resolving names in the WHERE clause of the following command:

    //    SELECT a+b AS x FROM table WHERE x<10;

    //In cases like this, replace pExpr with a copy of the expression that
    //forms the result set entry ("a+b" in the example) and return immediately.
    //Note that the expression in the result set should have already been
    //resolved by the time the WHERE clause is resolved.

    //The ability to use an output result-set column in the WHERE, GROUP BY,
    //or HAVING clauses, or as part of a larger expression in the ORDER BY
    //clause is not standard SQL.  This is a (goofy) SQLite extension, that
    //is supported for backwards compatibility only. Hence, we issue a warning
    //on sqlite3_log() whenever the capability is used.
    if (cnt == 0 && (pNC->ncFlags & NC_UEList) != 0 && zTab == 0) {
      pEList = pNC->uNC.pEList;
      //assert( pEList!=0 );
      for (j = 0; j < pEList->nExpr; j++) {
        U8 *zAs = pEList->a[j].zEName;
        if (pEList->a[j].fg.eEName == ENAME_NAME && sqlite3_stricmp(zAs,zCol) == 0) {
          CExpr *pOrig;
          //assert( pExpr->pLeft==0 && pExpr->pRight==0 );
          //assert( ExprUseXList(pExpr)==0 || pExpr->x.pList==0 );
          //assert( ExprUseXSelect(pExpr)==0 || pExpr->x.pSelect==0 );
          pOrig = pEList->a[j].pExpr;
          if ((pNC->ncFlags & NC_AllowAgg) == 0 && (pOrig->flags & 16) != 0) {
            sqlite3ErrorMsg(pParse,"misuse of aliased aggregate %s",zAs);
            return WRC_Abort;
          }
          if ((pOrig->flags & 32768) != 0 && ((pNC->ncFlags & NC_AllowWin) == 0 || pNC != pTopNC)) {
            sqlite3ErrorMsg(pParse,"misuse of aliased window function %s",zAs);
            return WRC_Abort;
          }
          if (sqlite3ExprVectorSize(pOrig) != 1) {
            sqlite3ErrorMsg(pParse,"row value misused");
            return WRC_Abort;
          }
          resolveAlias(pParse,pEList,j,pExpr,nSubquery);
          cnt = 1;
          pMatch = 0;
          //assert( zTab==0 && zDb==0 );
          if (IN_RENAME_OBJECT) {
            sqlite3RenameTokenRemap(pParse,0,pExpr(U8 *));
          }
          goto lookupname_end;
        }
      }
    }

    // Advance to the next name context.  The loop will exit when either
    //we have a match (cnt>0) or when we run out of name contexts.
    if (cnt) {
      break;
    }
    pNC = pNC->pNext;
    nSubquery++;
  } while (pNC);

  //If X and Y are NULL (in other words if only the column name Z is
  //supplied) and the value of Z is enclosed in double-quotes, then
  //Z is a string literal if it doesn't match any column names.  In that
  //case, we need to return right away and not make any changes to
  //pExpr.

  //Because no reference was made to outer contexts, the pNC->nRef
  //fields are not changed in any context.
  if (cnt == 0 && zTab == 0) {
    //assert( pExpr->op==TK_ID );
    if ((pExpr->flags & 128) != 0 && areDoubleQuotedStringsEnabled(db,pTopNC)) {
      // If a double-quoted identifier does not match any known column name,
      //then treat it as a string.

      //This hack was added in the early days of SQLite in a misguided attempt
      //to be compatible with MySQL 3.x, which used double-quotes for strings.
      //I now sorely regret putting in this hack. The effect of this hack is
      //that misspelled identifier names are silently converted into strings
      //rather than causing an error, to the frustration of countless
      //programmers. To all those frustrated programmers, my apologies.

      //Someday, I hope to get rid of this hack. Unfortunately there is
      //a huge amount of legacy SQL that uses it. So for now, we just
      //issue a warning.
      sqlite3_log(SQLITE_WARNING,"double-quoted string literal: \"%w\"",zCol);

      pExpr->op = SQTK_STRING;
      MemSet(&pExpr->y,0,sizeof(CExpr_u___));
      return WRC_Prune;
    }
    if (sqlite3ExprIdToTrueFalse(pExpr)) {
      return WRC_Prune;
    }
  }

  //cnt==0 means there was not match.
  //cnt>1 means there were two or more matches.

  //cnt==0 is always an error.  cnt>1 is often an error, but might
  //be multiple matches for a NATURAL OUTER JOIN or a OUTER JOIN USING.
  //assert( pFJMatch==0 || cnt>0 );
  //assert( !ExprHasProperty(pExpr, EP_xIsSelect|EP_IntValue) );
  if (cnt != 1) {
    U8 *zErr;
    if (pFJMatch) {
      if (pFJMatch->nExpr == cnt - 1) {
        if ((pExpr->flags & 0x800000) != 0) {
          pExpr->flags &= 0xFF7FFFFF;
        } else {
          sqlite3ExprDelete(db,pExpr->pLeft);
          pExpr->pLeft = 0;
          sqlite3ExprDelete(db,pExpr->pRight);
          pExpr->pRight = 0;
        }
        extendFJMatch(pParse,&pFJMatch,pMatch,pExpr->iColumn);
        pExpr->op = SQTK_FUNCTION;
        pExpr->u.zToken = "coalesce";
        pExpr->x.pList = pFJMatch;
        pExpr->affExpr = SQLITE_AFF_DEFER;
        cnt = 1;
        goto lookupname_end;
      } else {
        sqlite3ExprListDelete(db,pFJMatch);
        pFJMatch = 0;
      }
    }
    if (cnt == 0) {
      zErr = "no such column";
    } else {
      zErr = "ambiguous column name";
    }
    if (zDb) {
      sqlite3ErrorMsg(pParse,"%s: %s.%s.%s",zErr,zDb,zTab,zCol);
    } else if (zTab) {
      sqlite3ErrorMsg(pParse,"%s: %s.%s",zErr,zTab,zCol);
    } else if (cnt == 0 && (pRight->flags & 128) != 0) {
      sqlite3ErrorMsg(pParse,"%s: \"%s\" - should this be a string literal in single-quotes?",zErr,
          zCol);
    } else {
      sqlite3ErrorMsg(pParse,"%s: %s",zErr,zCol);
    }
    sqlite3RecordErrorOffsetOfExpr(pParse->db,pExpr);
    pParse->checkSchema = 1;
    pTopNC->nNcErr++;
    eNewExprOp = SQTK_NULL;
  }
  //assert( pFJMatch==0 );

  // Remove all substructure from pExpr
  if (!((pExpr->flags & (65536 | 0x800000)) != 0)) {
    sqlite3ExprDelete(db,pExpr->pLeft);
    pExpr->pLeft = 0;
    sqlite3ExprDelete(db,pExpr->pRight);
    pExpr->pRight = 0;
    pExpr->flags |= 0x800000;
  }

  // If a column from a table in pSrcList is referenced, then record
  //this fact in the pSrcList.a[].colUsed bitmask.  Column 0 causes
  //bit 0 to be set.  Column 1 sets bit 1.  And so forth.  Bit 63 is
  //set if the 63rd or any subsequent column is used.

  //The colUsed mask is an optimization used to help determine if an
  //index is a covering index.  The correct answer is still obtained
  //if the mask contains extra set bits.  However, it is important to
  //avoid setting bits beyond the maximum column number of the table.
  //(See ticket [b92e5e8ec2cdbaa1]).

  //If a generated column is referenced, set bits for every column
  //of the table.
  if (pMatch) {
    if (pExpr->iColumn >= 0) {
      pMatch->colUsed |= sqlite3ExprColUsed(pExpr);
    } else {
      pMatch->fg.rowidUsed = 1;
    }
  }

  pExpr->op = eNewExprOp;
lookupname_end:
  if (cnt == 1) {
    //assert( pNC!=0 );

    // Increment the nRef value on all name contexts from TopNC up to
    //the point where the name matched.
    for (; TRUE; ) {
      //assert( pTopNC!=0 );
      pTopNC->nRef++;
      if (pTopNC == pNC) {
        break;
      }
      pTopNC = pTopNC->pNext;
    }
    return WRC_Prune;
  } else {
    return WRC_Abort;
  }
}

//Allocate and return a pointer to an expression to load the column iCol
//from datasource iSrc in SrcList pSrc.
CExpr *sqlite3CreateColumnExpr(Csqlite3 *db, CSrcList *pSrc, I32 iSrc, I32 iCol)
{
  I64 sq_t1;
  CExpr *p = sqlite3ExprAlloc(db,SQTK_COLUMN,0,0);
  if (p) {
    CSrcItem *pItem = &pSrc->a[iSrc];
    CTable *pTab;
    //assert( ExprUseYTab(p) );
    pTab = p->y.pTab = pItem->pSTab;
    p->iTable = pItem->iCursor;
    if (p->y.pTab->iPKey == iCol) {
      p->iColumn = -1;
    } else {
      p->iColumn = SqI16(iCol);
      if ((pTab->tabFlags & TF_HasGenerated) != 0 &&
          (pTab->aCol[iCol].colFlags & COLFLAG_GENERATED) != 0) {
        if (pTab->nCol >= 64) {
          pItem->colUsed = ALLBITS;
        } else {
          pItem->colUsed = (1 << pTab->nCol) - 1;
        }
      } else {
        if (iCol >= SqI32(8*8)) {
          sq_t1 = SqI32(8*8) - 1;
        } else {
          sq_t1 = iCol;
        }
        pItem->colUsed |= 1 << sq_t1;
      }
    }
  }
  return p;
}

//Report an error that an expression is not valid for some set of
//pNC->ncFlags values determined by validMask.
//static void notValid(
//  Parse *pParse,       // Leave error message here
//  NameContext *pNC,    // The name context
//  const char *zMsg,    // Type of error
//  int validMask,       // Set of contexts for which prohibited
//  Expr *pExpr          // Invalidate this expression on error
//){...}
//As an optimization, since the conditional is almost always false
//(because errors are rare), the conditional is moved outside of the
//function call using a macro.
U0 notValidImpl(CParse *pParse, CNameContext *pNC, U8 *zMsg, CExpr *pExpr, CExpr *pError)
{
  U8 *zIn = "partial index WHERE clauses";
  if (pNC->ncFlags & NC_IdxExpr) {
    zIn = "index expressions";
  } else if (pNC->ncFlags & NC_IsCheck) {
    zIn = "CHECK constraints";
  } else if (pNC->ncFlags & NC_GenCol) {
    zIn = "generated columns";
  }
  sqlite3ErrorMsg(pParse,"%s prohibited in %s",zMsg,zIn);
  if (pExpr) {
    pExpr->op = SQTK_NULL;
  }
  sqlite3RecordErrorOffsetOfExpr(pParse->db,pError);
}

//Expression p should encode a floating point value between 1.0 and 0.0.
//Return 134,217,728 (2^27) times this value.  Or return -1 if p is not
//a floating point value between 1.0 and 0.0.
I32 exprProbability(CExpr *p)
{
  F64 r = -1.0;
  if (p->op != SQTK_FLOAT) {
    return -1;
  }
  //assert( !ExprHasProperty(p, EP_IntValue) );
  sqlite3AtoF(p->u.zToken,&r);
  //assert( r>=0.0 );
  if (SqFLt(1.0,r)) {
    return -1;
  }
  return SqI32(ToI64(r*134217728.0));
}

//Set the EP_SubtArg property on pExpr.  If pExpr is a subquery, then
//also set the EP_SubtArg property on the first result-set column of
//that subquery.
//If bDeep is true, then also set EP_SubtArg on the arguments of any
//function that pExpr computes.  The resolver normally does that when
//it reaches the function, so bDeep is only needed when pExpr has
//already been resolved, as happens when it replaces an alias.
U0 resolveSetOneExprSubtypeArg(CExpr *pExpr, I32 bDeep)
{
  while (1) {
    //exit-by-break
    pExpr->flags |= 0x80000000;
    if (pExpr->op == SQTK_SELECT) {
      //assert( ExprUseXSelect(pExpr) );
      //assert( pExpr->x.pSelect!=0 );
      resolveSetExprSubtypeArg(pExpr->x.pSelect->pEList,bDeep);
      break;
    }
    if (pExpr->op == SQTK_UPLUS || pExpr->op == SQTK_CAST || pExpr->op == SQTK_COLLATE) {
      pExpr = pExpr->pLeft;
      //assert( pExpr!=0 );
    } else if (pExpr->op == SQTK_CASE) {
      //assert( ExprUseXList(pExpr) );
      resolveSetExprSubtypeArg(pExpr->x.pList,bDeep);
      break;
    } else if (bDeep && (pExpr->op == SQTK_FUNCTION || pExpr->op == SQTK_AGG_FUNCTION)) {
      //assert( ExprUseXList(pExpr) );
      resolveSetExprSubtypeArg(pExpr->x.pList,1);
      break;
    } else {
      break;
    }
  }
}

//Set the EP_SubtArg property on every expression inside of
//pList, as described for resolveSetOneExprSubtypeArg().
U0 resolveSetExprSubtypeArg(CExprList *pList, I32 bDeep)
{
  I64 nn;
  I64 ii;
  if (pList) {
    nn = pList->nExpr;
  } else {
    nn = 0;
  }
  for (ii = 0; ii < nn; ii++) {
    resolveSetOneExprSubtypeArg(pList->a[ii].pExpr,bDeep);
  }
}

//This routine is callback for sqlite3WalkExpr().
//Resolve symbolic names into TK_COLUMN operators for the current
//node in the expression tree.  Return 0 to continue the search down
//the tree or 2 to abort the tree walk.
//This routine also does error checking and name resolution for
//function names.  The operator for aggregate functions is changed
//to TK_AGG_FUNCTION.
I32 resolveExprStep(CWalker *pWalker, CExpr *pExpr)
{
  CWindow *sq_t1;
  I64 sq_t2;
  CWindow *sq_t3;
  CNameContext *pNC;
  CParse *pParse;

  pNC = pWalker->u.pNC;
  //assert( pNC!=0 );
  pParse = pNC->pParse;
  //assert( pParse==pWalker->pParse );

  switch (pExpr->op) {
    // The special operator TK_ROW means use the rowid for the first
    //column in the FROM clause.  This is used by the LIMIT and ORDER BY
    //clause processing on UPDATE and DELETE statements, and by
    //UPDATE ... FROM statement processing.
    case SQTK_ROW:
    {
      CSrcList *pSrcList = pNC->pSrcList;
      CSrcItem *pItem;
      //assert( pSrcList && pSrcList->nSrc>=1 );
      pItem = pSrcList->a;
      pExpr->op = SQTK_COLUMN;
      //assert( ExprUseYTab(pExpr) );
      pExpr->y.pTab = pItem->pSTab;
      pExpr->iTable = pItem->iCursor;
      pExpr->iColumn--;
      pExpr->affExpr = SQLITE_AFF_INTEGER;
      break;
    }

    // An optimization:  Attempt to convert

    //     "expr IS NOT NULL"  -->  "TRUE"
    //     "expr IS NULL"      -->  "FALSE"

    //if we can prove that "expr" is never NULL.  Call this the
    //"NOT NULL strength reduction optimization".

    //If this optimization occurs, also restore the NameContext ref-counts
    //to the state they where in before the "column" LHS expression was
    //resolved.  This prevents "column" from being counted as having been
    //referenced, which might prevent a SELECT from being erroneously
    //marked as correlated.

    //2024-03-28: Beware of aggregates.  A bare column of aggregated table
    //can still evaluate to NULL even though it is marked as NOT NULL.
    //Example:

    //      CREATE TABLE t1(a INT NOT NULL);
    //      SELECT a, a IS NULL, a IS NOT NULL, count(*) FROM t1;

    //The "a IS NULL" and "a IS NOT NULL" expressions cannot be optimized
    //here because at the time this case is hit, we do not yet know whether
    //or not t1 is being aggregated.  We have to assume the worst and omit
    //the optimization.  The only time it is safe to apply this optimization
    //is within the WHERE clause.
    case SQTK_NOTNULL:
    case SQTK_ISNULL:
    {
      I32 anRef[8];
      CNameContext *p;
      I64 i;
      for (i = 0,p = pNC; p && i < 8*4/4; p = p->pNext,i++) {
        anRef[i] = p->nRef;
      }
      sqlite3WalkExpr(pWalker,pExpr->pLeft);
      if (IN_RENAME_OBJECT) {
        return WRC_Prune;
      }
      if (sqlite3ExprCanBeNull(pExpr->pLeft)) {
        // The expression can be NULL.  So the optimization does not apply
        return WRC_Prune;
      }

      for (i = 0,p = pNC; p; p = p->pNext,i++) {
        if ((p->ncFlags & NC_Where) == 0) {
          return WRC_Prune;  //Not in a WHERE clause.  Unsafe to optimize.
        }
      }
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );

      // TREETRACE_ENABLED
      pExpr->u.iValue = pExpr->op == SQTK_NOTNULL;
      pExpr->flags |= EP_IntValue;
      pExpr->op = SQTK_INTEGER;
      for (i = 0,p = pNC; p && i < 8*4/4; p = p->pNext,i++) {
        p->nRef = anRef[i];
      }
      sqlite3ExprDelete(pParse->db,pExpr->pLeft);
      pExpr->pLeft = 0;
      return WRC_Prune;
    }

    // A column name:                    ID
    //Or table name and column name:    ID.ID
    //Or a database, table and column:  ID.ID.ID

    //The TK_ID and TK_OUT cases are combined so that there will only
    //be one call to lookupName().  Then the compiler will in-line
    //lookupName() for a size reduction and performance increase.
    case SQTK_ID:
    case SQTK_DOT:
    {
      U8 *zTable;
      U8 *zDb;
      CExpr *pRight;

      if (pExpr->op == SQTK_ID) {
        zDb = 0;
        zTable = 0;
        //assert( !ExprHasProperty(pExpr, EP_IntValue) );
        pRight = pExpr;
      } else {
        CExpr *pLeft = pExpr->pLeft;
        if ((pNC->ncFlags & (32 | 8)) != 0) {
          notValidImpl(pParse,pNC,"the \".\" operator",0,pExpr);
        }
        pRight = pExpr->pRight;
        if (pRight->op == SQTK_ID) {
          zDb = 0;
        } else {
          //assert( pRight->op==TK_DOT );
          //assert( !ExprHasProperty(pRight, EP_IntValue) );
          zDb = pLeft->u.zToken;
          pLeft = pRight->pLeft;
          pRight = pRight->pRight;
        }
        //assert( ExprUseUToken(pLeft) && ExprUseUToken(pRight) );
        zTable = pLeft->u.zToken;
        //assert( ExprUseYTab(pExpr) );
        if (IN_RENAME_OBJECT) {
          sqlite3RenameTokenRemap(pParse,pExpr(U8 *),pRight(U8 *));
          sqlite3RenameTokenRemap(pParse,(&pExpr->y.pTab)(U8 *),pLeft(U8 *));
        }
      }
      return lookupName(pParse,zDb,zTable,pRight,pNC,pExpr);
    }

    // Resolve function names
    case SQTK_FUNCTION:
    {
      CExprList *pList;  //The argument list
      I64 n;  //Number of arguments
      I64 no_such_func = 0;  //True if no such function exists
      I64 wrong_num_args = 0;  //True if wrong number of arguments
      I64 is_agg = 0;  //True if is an aggregate function
      U8 *zId;  //The function name.
      CFuncDef *pDef;  //Information about the function
      I64 enc = pParse->db->enc;  //The database encoding
      I64 savedAllowFlags = pNC->ncFlags & (NC_AllowAgg | NC_AllowWin);
      CWindow *pWin;
      if ((pExpr->flags & 0x1000000) != 0 && pExpr->y.pWin->eFrmType != 167) {
        sq_t1 = pExpr->y.pWin;
      } else {
        sq_t1 = 0;
      }
      pWin = sq_t1;
      //assert( !ExprHasProperty(pExpr, EP_xIsSelect|EP_IntValue) );
      //assert( pExpr->pLeft==0 || pExpr->pLeft->op==TK_ORDER );
      pList = pExpr->x.pList;
      if (pList) {
        n = pList->nExpr;
      } else {
        n = 0;
      }
      zId = pExpr->u.zToken;

      // Mark every function call that comes from the schema, whether or
      //not the function exists at this point. The function may be
      //registered later, or (for internal-only functions) be invisible
      //here but visible when code is generated within a nested parse.
      if (pNC->ncFlags & NC_FromDDL) {
        pExpr->flags |= 0x40000000;
      }

      pDef = sqlite3FindFunction(pParse->db,zId,n,enc,0);
      if (pDef == 0) {
        pDef = sqlite3FindFunction(pParse->db,zId,-2,enc,0);
        if (pDef == 0) {
          no_such_func = 1;
        } else {
          wrong_num_args = 1;
        }
      } else {
        is_agg = pDef->xFinalize != 0;
        if (pDef->funcFlags & SQLITE_FUNC_UNLIKELY) {
          pExpr->flags |= 524288;
          if (n == 2) {
            pExpr->iTable = exprProbability(pList->a[1].pExpr);
            if (pExpr->iTable < 0) {
              sqlite3ErrorMsg(pParse,
                  "second argument to %#T() must be a constant between 0.0 and 1.0",pExpr);
              pNC->nNcErr++;
            }
            // EVIDENCE-OF: R-61304-29449 The unlikely(X) function is
            //equivalent to likelihood(X, 0.0625).
            //EVIDENCE-OF: R-01283-11636 The unlikely(X) function is
            //short-hand for likelihood(X,0.0625).
            //EVIDENCE-OF: R-36850-34127 The likely(X) function is short-hand
            //for likelihood(X,0.9375).
            //EVIDENCE-OF: R-53436-40973 The likely(X) function is equivalent
            //to likelihood(X,0.9375).
            // TUNING: unlikely() probability is 0.0625.  likely() is 0.9375
          } else if (pDef->zName[0] == 'u') {
            pExpr->iTable = 8388608;
          } else {
            pExpr->iTable = 125829120;
          }
        }

        // If the function may call sqlite3_value_subtype(), then set the
        //EP_SubtArg flag on all of its argument expressions. This prevents
        //where.c from replacing the expression with a value read from an
        //index on the same expression, which will not have the correct
        //subtype. Also set the flag if the function expression itself is
        //an EP_SubtArg expression. In this case subtypes are required as
        //the function may return a value with a subtype back to its
        //caller using sqlite3_result_value().
        if ((pDef->funcFlags & SQLITE_SUBTYPE) || (pExpr->flags & 0x80000000) != 0) {
          resolveSetExprSubtypeArg(pList,0);
        }

        if (pDef->funcFlags & (SQLITE_FUNC_CONSTANT | SQLITE_FUNC_SLOCHNG)) {
          // For the purposes of the EP_ConstFunc flag, date and time
          //functions and other functions that change slowly are considered
          //constant because they are constant for the duration of one query.
          //This allows them to be factored out of inner loops.
          pExpr->flags |= 0x100000;
        }
        if ((pDef->funcFlags & SQLITE_FUNC_CONSTANT) == 0) {
          // Clearly non-deterministic functions like random(), but also
          //date/time functions that use 'now', and other functions like
          //sqlite_version() that might change over time cannot be used
          //in an index or generated column.  Curiously, they can be used
          //in a CHECK constraint.  SQLServer, MySQL, and PostgreSQL all
          //allow this.
          if ((pNC->ncFlags & (32 | 2 | 8)) != 0) {
            notValidImpl(pParse,pNC,"non-deterministic functions",0,pExpr);
          }
        } else {
          //assert( (NC_SelfRef & 0xff)==NC_SelfRef );  //Must fit in 8 bits
          pExpr->op2 = pNC->ncFlags & NC_SelfRef;
        }
        if ((pDef->funcFlags & SQLITE_FUNC_INTERNAL) != 0 && pParse->nested == 0 &&
            (pParse->db->mDbFlags & DBFLAG_InternalFunc) == 0) {
          // Internal-use-only functions are disallowed unless the
          //SQL is being compiled using sqlite3NestedParse() or
          //the SQLITE_TESTCTRL_INTERNAL_FUNCTIONS test-control has be
          //used to activate internal functions for testing purposes.

          //The 2 value for no_such_func means that the function is
          //an internal-use-only function which should be treated as a
          //non-existant function for name resolution purposes.
          no_such_func = 2;
          pDef = 0;
        } else if ((pDef->funcFlags & (SQLITE_FUNC_DIRECT | SQLITE_FUNC_UNSAFE)) != 0 &&
            !IN_RENAME_OBJECT) {
          sqlite3ExprFunctionUsable(pParse,pExpr,pDef);
        }
      }

      if (0 == IN_RENAME_OBJECT) {
        //assert( is_agg==0 || (pDef->funcFlags & SQLITE_FUNC_MINMAX)
        //          || (pDef->xValue==0 && pDef->xInverse==0)
        //          || (pDef->xValue && pDef->xInverse && pDef->xSFunc && pDef->xFinalize)
        //        );
        if (pDef && pDef->xValue == 0 && pWin) {
          sqlite3ErrorMsg(pParse,"%#T() may not be used as a window function",pExpr);
          pNC->nNcErr++;
        } else if ((is_agg && (pNC->ncFlags & NC_AllowAgg) == 0) || (is_agg &&
            (pDef->funcFlags & SQLITE_FUNC_WINDOW) && !pWin) || (is_agg && pWin &&
                (pNC->ncFlags & NC_AllowWin) == 0)) {
          U8 *zType;
          if ((pDef->funcFlags & SQLITE_FUNC_WINDOW) || pWin) {
            zType = "window";
          } else {
            zType = "aggregate";
          }
          sqlite3ErrorMsg(pParse,"misuse of %s function %#T()",zType,pExpr);
          pNC->nNcErr++;
          is_agg = 0;
        } else if (no_such_func && (pParse->db->init.busy == 0 || (no_such_func == 2 &&
            pParse->db->init.busy == 2))) {
          // Suppress "no such function" errors when reading
          //the sqlite_schema table.  Except, do raise the error
          //if init.busy is 2, meaning the schema parse is due
          //to an ALTER TABLE ADD COLUMN statement, and the function
          //is an internal-use-only function (no_such_func==2).

          sqlite3ErrorMsg(pParse,"no such function: %#T",pExpr);
          pNC->nNcErr++;
        } else if (wrong_num_args) {
          sqlite3ErrorMsg(pParse,"wrong number of arguments to function %#T()",pExpr);
          pNC->nNcErr++;
        } else if (is_agg == 0 && (pExpr->flags & 0x1000000) != 0) {
          sqlite3ErrorMsg(pParse,"FILTER may not be used with non-aggregate %#T()",pExpr);
          pNC->nNcErr++;
        } else if (is_agg == 0 && pExpr->pLeft) {
          sqlite3ExprOrderByAggregateError(pParse,pExpr);
          pNC->nNcErr++;
        }
        if (is_agg) {
          // Window functions may not be arguments of aggregate functions.
          //Or arguments of other window functions. But aggregate functions
          //may be arguments for window functions.
          if (!pWin) {
            sq_t2 = NC_AllowAgg;
          } else {
            sq_t2 = 0;
          }
          pNC->ncFlags &= ~(NC_AllowWin | sq_t2);

        }
      } else if ((pExpr->flags & 0x1000000) != 0 || pExpr->pLeft) {
        is_agg = 1;
      }
      sqlite3WalkExprList(pWalker,pList);
      if (is_agg) {
        if (pExpr->pLeft) {
          //assert( pExpr->pLeft->op==TK_ORDER );
          //assert( ExprUseXList(pExpr->pLeft) );
          sqlite3WalkExprList(pWalker,pExpr->pLeft->x.pList);
        }
        if (pWin && pParse->nErr == 0) {
          CSelect *pSel = pNC->pWinSelect;
          //assert( ExprUseYWin(pExpr) && pWin==pExpr->y.pWin );
          if (IN_RENAME_OBJECT == 0) {
            if (pSel) {
              sq_t3 = pSel->pWinDefn;
            } else {
              sq_t3 = 0;
            }
            sqlite3WindowUpdate(pParse,sq_t3,pWin,pDef);
            if (pParse->db->mallocFailed) {
              break;
            }
          }
          sqlite3WalkExprList(pWalker,pWin->pPartition);
          sqlite3WalkExprList(pWalker,pWin->pOrderBy);
          sqlite3WalkExpr(pWalker,pWin->pFilter);
          sqlite3WindowLink(pSel,pWin);
          pNC->ncFlags |= NC_HasWin;
        } else {
          // SQLITE_OMIT_WINDOWFUNC
          CNameContext *pNC2;  //For looping up thru outer contexts
          pExpr->op = SQTK_AGG_FUNCTION;
          pExpr->op2 = 0;
          if ((pExpr->flags & 0x1000000) != 0) {
            sqlite3WalkExpr(pWalker,pExpr->y.pWin->pFilter);
          }
          pNC2 = pNC;
          while (pNC2 && sqlite3ReferencesSrcList(pParse,pExpr,pNC2->pSrcList) == 0) {
            pExpr->op2 += (1 + pNC2->nNestedSelect) & 0xFFFFFFFF;
            pNC2 = pNC2->pNext;
          }
          //assert( pDef!=0 || IN_RENAME_OBJECT );
          if (pNC2 && pDef) {
            pExpr->op2 += pNC2->nNestedSelect;
            //assert( SQLITE_FUNC_MINMAX==NC_MinMaxAgg );
            //assert( SQLITE_FUNC_ANYORDER==NC_OrderAgg );
            pNC2->ncFlags |= NC_HasAgg | ((pDef->funcFlags ^ SQLITE_FUNC_ANYORDER) & (SQLITE_FUNC_MINMAX | SQLITE_FUNC_ANYORDER));
          }
        }
        pNC->ncFlags |= savedAllowFlags;
      }
      // FIX ME:  Compute pExpr->affinity based on the expected return
      //type of the function
      return WRC_Prune;
    }
    case SQTK_EXISTS:
    case SQTK_SELECT:
    case SQTK_IN:
    {
      if ((pExpr->flags & 4096) != 0) {
        I64 nRef = pNC->nRef;
        //assert( pExpr->x.pSelect );
        if (pExpr->op == SQTK_EXISTS) {
          pParse->bHasExists = 1;
        }
        if (pNC->ncFlags & NC_SelfRef) {
          notValidImpl(pParse,pNC,"subqueries",pExpr,pExpr);
        } else {
          sqlite3WalkSelect(pWalker,pExpr->x.pSelect);
        }
        //assert( pNC->nRef>=nRef );
        if (nRef != pNC->nRef) {
          pExpr->flags |= 64;
          pExpr->x.pSelect->selFlags |= SF_Correlated;
        }
        pNC->ncFlags |= NC_Subquery;
      }
      break;
    }
    case SQTK_VARIABLE:
    {
      if ((pNC->ncFlags & (4 | 2 | 32 | 8)) != 0) {
        notValidImpl(pParse,pNC,"parameters",pExpr,pExpr);
      }
      break;
    }
    case SQTK_IS:
    case SQTK_ISNOT:
    {
      pRight = sqlite3ExprSkipCollateAndLikely(pExpr->pRight);
      //assert( !ExprHasProperty(pExpr, EP_Reduced) );
      // Handle special cases of "x IS TRUE", "x IS FALSE", "x IS NOT TRUE",
      //and "x IS NOT FALSE".
      if (pRight && (pRight->op == SQTK_ID || pRight->op == SQTK_TRUEFALSE)) {
        I64 rc = resolveExprStep(pWalker,pRight);
        if (rc == WRC_Abort) {
          return WRC_Abort;
        }
        if (pRight->op == SQTK_TRUEFALSE) {
          pExpr->op2 = pExpr->op;
          pExpr->op = SQTK_TRUTH;
          return WRC_Continue;
        }
      }
      // no break
    }
    case SQTK_BETWEEN:
    case SQTK_EQ:
    case SQTK_NE:
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    {
      I64 nLeft;
      I64 nRight;
      if (pParse->db->mallocFailed) {
        break;
      }
      //assert( pExpr->pLeft!=0 );
      nLeft = sqlite3ExprVectorSize(pExpr->pLeft);
      if (pExpr->op == SQTK_BETWEEN) {
        //assert( ExprUseXList(pExpr) );
        nRight = sqlite3ExprVectorSize(pExpr->x.pList->a[0].pExpr);
        if (nRight == nLeft) {
          nRight = sqlite3ExprVectorSize(pExpr->x.pList->a[1].pExpr);
        }
      } else {
        //assert( pExpr->pRight!=0 );
        nRight = sqlite3ExprVectorSize(pExpr->pRight);
      }
      if (nLeft != nRight) {
        sqlite3ErrorMsg(pParse,"row value misused");
        sqlite3RecordErrorOffsetOfExpr(pParse->db,pExpr);
      }
      break;
    }
  }
  //assert( pParse->db->mallocFailed==0 || pParse->nErr!=0 );
  if (pParse->nErr) {
    return WRC_Abort;
  }
  return WRC_Continue;
}

//pEList is a list of expressions which are really the result set of the
//a SELECT statement.  pE is a term in an ORDER BY or GROUP BY clause.
//This routine checks to see if pE is a simple identifier which corresponds
//to the AS-name of one of the terms of the expression list.  If it is,
//this routine return an integer between 1 and N where N is the number of
//elements in pEList, corresponding to the matching entry.  If there is
//no match, or if pE is not a simple identifier, then this routine
//return 0.
//pEList has been resolved.  pE has not.
I32 resolveAsName(CParse *pParse, CExprList *pEList, CExpr *pE)
{
  I64 i;  //Loop counter

  if (pE->op == SQTK_ID) {
    U8 *zCol;
    //assert( !ExprHasProperty(pE, EP_IntValue) );
    zCol = pE->u.zToken;
    for (i = 0; i < pEList->nExpr; i++) {
      if (pEList->a[i].fg.eEName == ENAME_NAME && sqlite3_stricmp(pEList->a[i].zEName,zCol) == 0) {
        return i + 1;
      }
    }
  }
  no_warn pParse;
  return 0;
}

//pE is a pointer to an expression which is a single term in the
//ORDER BY of a compound SELECT.  The expression has not been
//name resolved.
//At the point this routine is called, we already know that the
//ORDER BY term is not an integer index into the result set.  That
//case is handled by the calling routine.
//Attempt to match pE against result set columns in the left-most
//SELECT statement.  Return the index i of the matching column,
//as an indication to the caller that it should sort by the i-th column.
//The left-most column is 1.  In other words, the value returned is the
//same integer value that would be used in the SQL statement to indicate
//the column.
//If there is no match, return 0.  Return -1 if an error occurs.
I32 resolveOrderByTermToExprList(CParse *pParse, CSelect *pSelect, CExpr *pE)
{
  I64 i;  //Loop counter
  CExprList *pEList;  //The columns of the result set
  CNameContext nc;  //Name context for resolving pE
  Csqlite3 *db;  //Database connection
  I64 rc;  //Return code from subprocedures
  I64 savedSuppErr;  //Saved value of db->suppressErr

  //assert( sqlite3ExprIsInteger(pE, &i, 0, 1)==0 );
  pEList = pSelect->pEList;

  // Resolve all names in the ORDER BY term expression
  MemSet(&nc,0,sizeof(CNameContext));
  nc.pParse = pParse;
  nc.pSrcList = pSelect->pSrc;
  nc.uNC.pEList = pEList;
  nc.ncFlags = NC_AllowAgg | NC_UEList | NC_NoSelect;
  nc.nNcErr = 0;
  db = pParse->db;
  savedSuppErr = db->suppressErr;
  db->suppressErr = 1;
  rc = sqlite3ResolveExprNames(&nc,pE);
  db->suppressErr = savedSuppErr;
  if (rc) {
    return 0;
  }

  // Try to match the ORDER BY expression against an expression
  //in the result set.  Return an 1-based index of the matching
  //result-set entry.
  for (i = 0; i < pEList->nExpr; i++) {
    if (sqlite3ExprCompare(0,pEList->a[i].pExpr,pE,-1) < 2) {
      return i + 1;
    }
  }

  // If no match, return 0.
  return 0;
}

//ORDER BY term pE, a simple identifier, has been matched by resolveAsName()
//against the iCol-th (1-based) entry of result-set pEList. If this is an
//ALTER TABLE rename, and the name of that entry was generated by expanding
//"*" or "tbl.*", then modify pE to refer to the table column directly.
U0 resolveRenameStarTerm(CParse *pParse, CExprList *pEList, I32 iCol, CExpr *pE)
{
  if (IN_RENAME_OBJECT && pEList->a[iCol - 1].fg.bStarName) {
    CExpr *pX = pEList->a[iCol - 1].pExpr;
    if (pX->op == SQTK_COLUMN && pE->op == 60) {
      pE->op = SQTK_COLUMN;
      pE->iTable = pX->iTable;
      pE->iColumn = pX->iColumn;
      pE->y.pTab = pX->y.pTab;
    }
  }
  no_warn pParse;
}

//Generate an ORDER BY or GROUP BY term out-of-range error.
U0 resolveOutOfRangeError(CParse *pParse, U8 *zType, I32 i, I32 mx, CExpr *pError)
{
  sqlite3ErrorMsg(pParse,"%r %s BY term out of range - should be between 1 and %d",i,zType,mx);
  sqlite3RecordErrorOffsetOfExpr(pParse->db,pError);
}

//Analyze the ORDER BY clause in a compound SELECT statement.   Modify
//each term of the ORDER BY clause is a constant integer between 1
//and N where N is the number of columns in the compound SELECT.
//ORDER BY terms that are already an integer between 1 and N are
//unmodified.  ORDER BY terms that are integers outside the range of
//1 through N generate an error.  ORDER BY terms that are expressions
//are matched against result set expressions of compound SELECT
//beginning with the left-most SELECT and working toward the right.
//At the first match, the ORDER BY expression is transformed into
//the integer column number.
//Return the number of errors seen.
I32 resolveCompoundOrderBy(CParse *pParse, CSelect *pSelect)
{
  I64 i;
  CExprList *pOrderBy;
  CExprList *pEList;
  Csqlite3 *db;
  I64 moreToDo = 1;

  pOrderBy = pSelect->pOrderBy;
  if (pOrderBy == 0) {
    return 0;
  }
  db = pParse->db;
  if (pOrderBy->nExpr > db->aLimit[SQLITE_LIMIT_COLUMN]) {
    sqlite3ErrorMsg(pParse,"too many terms in ORDER BY clause");
    return 1;
  }
  for (i = 0; i < pOrderBy->nExpr; i++) {
    pOrderBy->a[i].fg.done = 0;
  }
  pSelect->pNext = 0;
  while (pSelect->pPrior) {
    pSelect->pPrior->pNext = pSelect;
    pSelect = pSelect->pPrior;
  }
  while (pSelect && moreToDo) {
    CExprList_item *pItem;
    moreToDo = 0;
    pEList = pSelect->pEList;
    //assert( pEList!=0 );
    for (i = 0,pItem = pOrderBy->a; i < pOrderBy->nExpr; i++,pItem++) {
      I32 iCol = -1;
      CExpr *pE;
      CExpr *pDup;
      if (pItem->fg.done) {
        continue;
      }
      pE = sqlite3ExprSkipCollateAndLikely(pItem->pExpr);
      if (pE == 0) {
        continue;
      }
      if (sqlite3ExprIsInteger(pE,&iCol,0,1)) {
        if (iCol <= 0 || iCol > pEList->nExpr) {
          resolveOutOfRangeError(pParse,"ORDER",i + 1,pEList->nExpr,pE);
          return 1;
        }
      } else {
        iCol = resolveAsName(pParse,pEList,pE);
        if (iCol > 0) {
          resolveRenameStarTerm(pParse,pEList,iCol,pE);
        } else {
          // Now test if expression pE matches one of the values returned
          //by pSelect. In the usual case this is done by duplicating the
          //expression, resolving any symbols in it, and then comparing
          //it against each expression returned by the SELECT statement.
          //Once the comparisons are finished, the duplicate expression
          //is deleted.

          //If this is running as part of an ALTER TABLE operation and
          //the symbols resolve successfully, also resolve the symbols in the
          //actual expression. This allows the code in alter.c to modify
          //column references within the ORDER BY expression as required.
          pDup = sqlite3ExprDup(db,pE,0);
          if (!db->mallocFailed) {
            //assert(pDup);
            iCol = resolveOrderByTermToExprList(pParse,pSelect,pDup);
            if (IN_RENAME_OBJECT && iCol > 0) {
              resolveOrderByTermToExprList(pParse,pSelect,pE);
            }
          }
          sqlite3ExprDelete(db,pDup);
        }
      }
      if (iCol > 0) {
        // Convert the ORDER BY term into an integer column number iCol,
        //taking care to preserve the COLLATE clause if it exists.
        if (!IN_RENAME_OBJECT) {
          CExpr *pNew = sqlite3ExprInt32(db,iCol);
          if (pNew == 0) {
            return 1;
          }
          if (pItem->pExpr == pE) {
            pItem->pExpr = pNew;
          } else {
            CExpr *pParent = pItem->pExpr;
            //assert( pParent->op==TK_COLLATE );
            while (pParent->pLeft->op == SQTK_COLLATE) {
              pParent = pParent->pLeft;
            }
            //assert( pParent->pLeft==pE );
            pParent->pLeft = pNew;
          }
          sqlite3ExprDelete(db,pE);
          pItem->u.x.iOrderByCol = iCol & 0xFFFF;
        }
        pItem->fg.done = 1;
      } else {
        moreToDo = 1;
      }
    }
    pSelect = pSelect->pNext;
  }
  for (i = 0; i < pOrderBy->nExpr; i++) {
    if (pOrderBy->a[i].fg.done == 0) {
      sqlite3ErrorMsg(pParse,"%r ORDER BY term does not match any column in the result set",i + 1);
      return 1;
    }
  }
  return 0;
}

//Check every term in the ORDER BY or GROUP BY clause pOrderBy of
//the SELECT statement pSelect.  If any term is reference to a
//result set expression (as determined by the ExprList.a.u.x.iOrderByCol
//field) then convert that term into a copy of the corresponding result set
//column.
//If any errors are detected, add an error message to pParse and
//return non-zero.  Return zero if no errors are seen.
I32 sqlite3ResolveOrderGroupBy(CParse *pParse, CSelect *pSelect, CExprList *pOrderBy, U8 *zType)
{
  I64 i;
  Csqlite3 *db = pParse->db;
  CExprList *pEList;
  CExprList_item *pItem;

  if (pOrderBy == 0 || pParse->db->mallocFailed || IN_RENAME_OBJECT) {
    return 0;
  }
  if (pOrderBy->nExpr > db->aLimit[SQLITE_LIMIT_COLUMN]) {
    sqlite3ErrorMsg(pParse,"too many terms in %s BY clause",zType);
    return 1;
  }
  pEList = pSelect->pEList;
  //assert( pEList!=0 );  //sqlite3SelectNew() guarantees this
  for (i = 0,pItem = pOrderBy->a; i < pOrderBy->nExpr; i++,pItem++) {
    if (pItem->u.x.iOrderByCol) {
      if ((pItem->u.x.iOrderByCol | 0) > pEList->nExpr) {
        resolveOutOfRangeError(pParse,zType,i + 1,pEList->nExpr,0);
        return 1;
      }
      resolveAlias(pParse,pEList,pItem->u.x.iOrderByCol - 1,pItem->pExpr,0);
    }
  }
  return 0;
}

//Walker callback for sqlite3WindowRemoveExprFromSelect().
I32 resolveRemoveWindowsCb(CWalker *pWalker, CExpr *pExpr)
{
  if ((pExpr->flags & 0x1000000) != 0) {
    CWindow *pWin = pExpr->y.pWin;
    sqlite3WindowUnlinkFromSelect(pWin);
  }
  no_warn pWalker;
  return WRC_Continue;
}

//Remove any Window objects owned by the expression pExpr from the
//Select.pWin list of Select object pSelect.
U0 sqlite3WindowRemoveExprFromSelect(CSelect *pSelect, CExpr *pExpr)
{
  if (pSelect->pWin) {
    CWalker sWalker;
    MemSet(&sWalker,0,sizeof(CWalker));
    sWalker.xExprCallback = &resolveRemoveWindowsCb;
    sWalker.u.pSelect = pSelect;
    sqlite3WalkExpr(&sWalker,pExpr);
  }
}

//pOrderBy is an ORDER BY or GROUP BY clause in SELECT statement pSelect.
//The Name context of the SELECT statement is pNC.  zType is either
//"ORDER" or "GROUP" depending on which type of clause pOrderBy is.
//This routine resolves each term of the clause into an expression.
//If the order-by term is an integer I between 1 and N (where N is the
//number of columns in the result set of the SELECT) then the expression
//in the resolution is a copy of the I-th result-set expression.  If
//the order-by term is an identifier that corresponds to the AS-name of
//a result-set expression, then the term resolves to a copy of the
//result-set expression.  Otherwise, the expression is resolved in
//the usual way - using sqlite3ResolveExprNames().
//This routine returns the number of errors.  If errors occur, then
//an appropriate error message might be left in pParse.  (OOM errors
//excepted.)
I32 resolveOrderGroupBy(CNameContext *pNC, CSelect *pSelect, CExprList *pOrderBy, U8 *zType)
{
  I64 i;
  I64 j;  //Loop counters
  I32 iCol;  //Column number
  CExprList_item *pItem;  //A term of the ORDER BY clause
  CParse *pParse;  //Parsing context
  I64 nResult;  //Number of terms in the result set

  //assert( pOrderBy!=0 );
  nResult = pSelect->pEList->nExpr;
  pParse = pNC->pParse;
  for (i = 0,pItem = pOrderBy->a; i < pOrderBy->nExpr; i++,pItem++) {
    CExpr *pE = pItem->pExpr;
    CExpr *pE2 = sqlite3ExprSkipCollateAndLikely(pE);
    if (pE2 == 0) {
      continue;
    }
    if (zType[0] != 'G') {
      iCol = resolveAsName(pParse,pSelect->pEList,pE2);
      if (iCol > 0) {
        resolveRenameStarTerm(pParse,pSelect->pEList,iCol,pE2);
        // If an AS-name match is found, mark this ORDER BY column as being
        //a copy of the iCol-th result-set column.  The subsequent call to
        //sqlite3ResolveOrderGroupBy() will convert the expression to a
        //copy of the iCol-th result-set expression.
        pItem->u.x.iOrderByCol = iCol & 0xFFFF;
        continue;
      }
    }
    if (sqlite3ExprIsInteger(pE2,&iCol,0,1)) {
      // The ORDER BY term is an integer constant.  Again, set the column
      //number so that sqlite3ResolveOrderGroupBy() will convert the
      //order-by term to a copy of the result-set expression
      if (iCol < 1 || iCol > 0xffff) {
        resolveOutOfRangeError(pParse,zType,i + 1,nResult,pE2);
        return 1;
      }
      pItem->u.x.iOrderByCol = iCol & 0xFFFF;
      continue;
    }

    // Otherwise, treat the ORDER BY term as an ordinary expression
    pItem->u.x.iOrderByCol = 0;
    if (sqlite3ResolveExprNames(pNC,pE)) {
      return 1;
    }
    for (j = 0; j < pSelect->pEList->nExpr; j++) {
      if (sqlite3ExprCompare(0,pE,pSelect->pEList->a[j].pExpr,-1) == 0) {
        // Since this expression is being changed into a reference
        //to an identical expression in the result set, remove all Window
        //objects belonging to the expression from the Select.pWin list.
        sqlite3WindowRemoveExprFromSelect(pSelect,pE);
        pItem->u.x.iOrderByCol = j + 1;
      }
    }
  }
  return sqlite3ResolveOrderGroupBy(pParse,pSelect,pOrderBy,zType);
}

//Resolve names in the SELECT statement p and all of its descendants.
I32 resolveSelectStep(CWalker *pWalker, CSelect *p)
{
  I64 sq_t1;
  CNameContext *pOuterNC;  //Context that contains this SELECT
  CNameContext sNC;  //Name context of this SELECT
  I64 isCompound;  //True if p is a compound select
  I64 nCompound;  //Number of compound terms processed so far
  CParse *pParse;  //Parsing context
  I64 i;  //Loop counter
  CExprList *pGroupBy;  //The GROUP BY clause
  CSelect *pLeftmost;  //Left-most of SELECT of a compound
  Csqlite3 *db;  //Database connection

  //assert( p!=0 );
  if (p->selFlags & SF_Resolved) {
    return WRC_Prune;
  }
  pOuterNC = pWalker->u.pNC;
  pParse = pWalker->pParse;
  db = pParse->db;

  // Normally sqlite3SelectExpand() will be called first and will have
  //already expanded this SELECT.  However, if this is a subquery within
  //an expression, sqlite3ResolveExprNames() will be called without a
  //prior call to sqlite3SelectExpand().  When that happens, let
  //sqlite3SelectPrep() do all of the processing for this SELECT.
  //sqlite3SelectPrep() will invoke both sqlite3SelectExpand() and
  //this routine in the correct order.
  if ((p->selFlags & SF_Expanded) == 0) {
    sqlite3SelectPrep(pParse,p,pOuterNC);
    if (pParse->nErr) {
      return WRC_Abort;
    }
    return WRC_Prune;
  }

  isCompound = p->pPrior != 0;
  nCompound = 0;
  pLeftmost = p;
  while (p) {
    //assert( (p->selFlags & SF_Expanded)!=0 );
    //assert( (p->selFlags & SF_Resolved)==0 );
    p->selFlags |= SF_Resolved;

    // Resolve the expressions in the LIMIT and OFFSET clauses. These
    //are not allowed to refer to any names, so pass an empty NameContext.
    MemSet(&sNC,0,sizeof(CNameContext));
    sNC.pParse = pParse;
    sNC.pWinSelect = p;
    if (sqlite3ResolveExprNames(&sNC,p->pLimit)) {
      return WRC_Abort;
    }

    // If the SF_Converted flags is set, then this Select object was
    //was created by the convertCompoundSelectToSubquery() function.
    //In this case the ORDER BY clause (p->pOrderBy) should be resolved
    //as if it were part of the sub-query, not the parent. This block
    //moves the pOrderBy down to the sub-query. It will be moved back
    //after the names have been resolved.
    if (p->selFlags & SF_Converted) {
      CSelect *pSub;
      //assert( p->pSrc->a[0].fg.isSubquery );
      //assert( p->pSrc->a[0].u4.pSubq!=0 );
      pSub = p->pSrc->a[0].u4.pSubq->pSelect;
      //assert( pSub!=0 );
      //assert( p->pSrc->nSrc==1 && p->pOrderBy );
      //assert( pSub->pPrior && pSub->pOrderBy==0 );
      pSub->pOrderBy = p->pOrderBy;
      p->pOrderBy = 0;
    }

    // Recursively resolve names in all subqueries in the FROM clause
    if (pOuterNC) {
      pOuterNC->nNestedSelect++;
    }
    for (i = 0; i < p->pSrc->nSrc; i++) {
      CSrcItem *pItem = &p->pSrc->a[i];
      //assert( pItem->zName!=0
      //              || pItem->fg.isSubquery );  //Test of tag-20240424-1
      if (pItem->fg.isSubquery && (pItem->u4.pSubq->pSelect->selFlags & SF_Resolved) == 0) {
        I64 nRef;
        if (pOuterNC) {
          sq_t1 = pOuterNC->nRef;
        } else {
          sq_t1 = 0;
        }
        nRef = sq_t1;
        U8 *zSavedContext = pParse->zAuthContext;

        if (pItem->zName) {
          pParse->zAuthContext = pItem->zName;
        }
        sqlite3ResolveSelectNames(pParse,pItem->u4.pSubq->pSelect,pOuterNC);
        pParse->zAuthContext = zSavedContext;
        if (pParse->nErr) {
          return WRC_Abort;
        }
        //assert( db->mallocFailed==0 );

        // If the number of references to the outer context changed when
        //expressions in the sub-select were resolved, the sub-select
        //is correlated. It is not required to check the refcount on any
        //but the innermost outer context object, as lookupName() increments
        //the refcount on all contexts between the current one and the
        //context containing the column when it resolves a name.
        if (pOuterNC) {
          //assert( pItem->fg.isCorrelated==0 && pOuterNC->nRef>=nRef );
          pItem->fg.isCorrelated = pOuterNC->nRef > nRef;
        }
      }
    }
    if (pOuterNC && pOuterNC->nNestedSelect > 0) {
      pOuterNC->nNestedSelect--;
    }

    // Set up the local name-context to pass to sqlite3ResolveExprNames() to
    //resolve the result-set expression list.
    sNC.ncFlags = NC_AllowAgg | NC_AllowWin;
    sNC.pSrcList = p->pSrc;
    sNC.pNext = pOuterNC;

    // Resolve names in the result set.
    if (sqlite3ResolveExprListNames(&sNC,p->pEList)) {
      return WRC_Abort;
    }
    sNC.ncFlags &= -16385;

    // If there are no aggregate functions in the result-set, and no GROUP BY
    //expression, do not allow aggregates in any of the other expressions.
    //assert( (p->selFlags & SF_Aggregate)==0 );
    pGroupBy = p->pGroupBy;
    if (pGroupBy || (sNC.ncFlags & NC_HasAgg) != 0) {
      //assert( NC_MinMaxAgg==SF_MinMaxAgg );
      //assert( NC_OrderAgg==SF_OrderByReqd );
      p->selFlags |= SF_Aggregate | (sNC.ncFlags & (NC_MinMaxAgg | NC_OrderAgg));
    } else {
      sNC.ncFlags &= -2;
    }

    // Add the output column list to the name-context before parsing the
    //other expressions in the SELECT statement. This is so that
    //expressions in the WHERE clause (etc.) can refer to expressions by
    //aliases in the result set.

    //Minor point: If this is the case, then the expression will be
    //re-evaluated for each reference to it.
    //assert( (sNC.ncFlags & (NC_UAggInfo|NC_UUpsert|NC_UBaseReg))==0 );
    sNC.uNC.pEList = p->pEList;
    sNC.ncFlags |= NC_UEList;
    if (p->pHaving) {
      if ((p->selFlags & SF_Aggregate) == 0) {
        sqlite3ErrorMsg(pParse,"HAVING clause on a non-aggregate query");
        return WRC_Abort;
      }
      if (sqlite3ResolveExprNames(&sNC,p->pHaving)) {
        return WRC_Abort;
      }
    }
    sNC.ncFlags |= NC_Where;
    if (sqlite3ResolveExprNames(&sNC,p->pWhere)) {
      return WRC_Abort;
    }
    sNC.ncFlags &= -0x100001;

    // Resolve names in table-valued-function arguments
    for (i = 0; i < p->pSrc->nSrc; i++) {
      pItem = &p->pSrc->a[i];
      if (pItem->fg.isTabFunc && sqlite3ResolveExprListNames(&sNC,pItem->u1.pFuncArg)) {
        return WRC_Abort;
      }
    }

    if (IN_RENAME_OBJECT) {
      CWindow *pWin;
      for (pWin = p->pWinDefn; pWin; pWin = pWin->pNextWin) {
        if (sqlite3ResolveExprListNames(&sNC,pWin->pOrderBy) || sqlite3ResolveExprListNames(&sNC,
            pWin->pPartition)) {
          return WRC_Abort;
        }
      }
    }

    sNC.ncFlags |= NC_AllowAgg | NC_AllowWin;

    // If this is a converted compound query, move the ORDER BY clause from
    //the sub-query back to the parent query. At this point each term
    //within the ORDER BY clause has been transformed to an integer value.
    //These integers will be replaced by copies of the corresponding result
    //set expressions by the call to resolveOrderGroupBy() below.
    if (p->selFlags & SF_Converted) {
      //assert( p->pSrc->a[0].fg.isSubquery );
      pSub = p->pSrc->a[0].u4.pSubq->pSelect;
      //assert( pSub!=0 );
      p->pOrderBy = pSub->pOrderBy;
      pSub->pOrderBy = 0;
      if (p->pOrderBy) {
        sqlite3ConvertedOrderByColl(pParse,pSub,p->pOrderBy);
      }
    }

    // Process the ORDER BY clause for singleton SELECT statements.
    //The ORDER BY clause for compounds SELECT statements is handled
    //below, after all of the result-sets for all of the elements of
    //the compound have been resolved.

    //If there is an ORDER BY clause on a term of a compound-select other
    //than the right-most term, then that is a syntax error.  But the error
    //is not detected until much later, and so we need to go ahead and
    //resolve those symbols on the incorrect ORDER BY for consistency.
    if (p->pOrderBy != 0 && isCompound <= nCompound && resolveOrderGroupBy(&sNC,p,p->pOrderBy,
        "ORDER")) {
      return WRC_Abort;
    }
    if (db->mallocFailed) {
      return WRC_Abort;
    }
    sNC.ncFlags &= -16385;

    // Resolve the GROUP BY clause.  At the same time, make sure
    //the GROUP BY clause does not contain aggregate functions.
    if (pGroupBy) {
      CExprList_item *pItem2;

      if (resolveOrderGroupBy(&sNC,p,pGroupBy,"GROUP") || db->mallocFailed) {
        return WRC_Abort;
      }
      for (i = 0,pItem2 = pGroupBy->a; i < pGroupBy->nExpr; i++,pItem2++) {
        if ((pItem2->pExpr->flags & 16) != 0) {
          sqlite3ErrorMsg(pParse,"aggregate functions are not allowed in the GROUP BY clause");
          return WRC_Abort;
        }
      }
    }

    // If this is part of a compound SELECT, check that it has the right
    //number of expressions in the select list.
    if (p->pNext && p->pEList->nExpr != p->pNext->pEList->nExpr) {
      sqlite3SelectWrongNumTermsError(pParse,p->pNext);
      return WRC_Abort;
    }

    // If the SELECT statement contains ON clauses that were moved into
    //the WHERE clause, go through and verify that none of the terms
    //in the ON clauses reference tables to the right of the ON clause.
    if (p->selFlags & SF_OnToWhere) {
      sqlite3SelectCheckOnClauses(pParse,p);
      if (pParse->nErr) {
        return WRC_Abort;
      }
    }

    // Advance to the next term of the compound
    p = p->pPrior;
    nCompound++;
  }

  // Resolve the ORDER BY on a compound SELECT after all terms of
  //the compound have been resolved.
  if (isCompound && resolveCompoundOrderBy(pParse,pLeftmost)) {
    return WRC_Abort;
  }

  return WRC_Prune;
}

//This routine walks an expression tree and resolves references to
//table columns and result-set columns.  At the same time, do error
//checking on function usage and set a flag if any aggregate functions
//are seen.
//To resolve table columns references we look for nodes (or subtrees) of the
//form X.Y.Z or Y.Z or just Z where
//     X:   The name of a database.  Ex:  "main" or "temp" or
//          the symbolic name assigned to an ATTACH-ed database.
//     Y:   The name of a table in a FROM clause.  Or in a trigger
//          one of the special names "old" or "new".
//     Z:   The name of a column in table Y.
//The node at the root of the subtree is modified as follows:
//   Expr.op        Changed to TK_COLUMN
//   Expr.pTab      Points to the Table object for X.Y
//   Expr.iColumn   The column index in X.Y.  -1 for the rowid.
//   Expr.iTable    The VDBE cursor number for X.Y
//To resolve result-set references, look for expression nodes of the
//form Z (with no X and Y prefix) where the Z matches the right-hand
//size of an AS clause in the result-set of a SELECT.  The Z expression
//is replaced by a copy of the left-hand side of the result-set expression.
//Table-name and function resolution occurs on the substituted expression
//tree.  For example, in:
//     SELECT a+b AS x, c+d AS y FROM t1 ORDER BY x;
//The "x" term of the order by is replaced by "a+b" to render:
//     SELECT a+b AS x, c+d AS y FROM t1 ORDER BY a+b;
//Function calls are checked to make sure that the function is
//defined and that the correct number of arguments are specified.
//If the function is an aggregate function, then the NC_HasAgg flag is
//set and the opcode is changed from TK_FUNCTION to TK_AGG_FUNCTION.
//If an expression contains aggregate functions then the EP_Agg
//property on the expression is set.
//An error message is left in pParse if anything is amiss.  The number
//if errors is returned.
I32 sqlite3ResolveExprNames(CNameContext *pNC, CExpr *pExpr)
{
  I64 sq_t1;
  I64 savedHasAgg;
  CWalker w;

  if (pExpr == 0) {
    return SQLITE_OK;
  }
  savedHasAgg = pNC->ncFlags & (NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
  pNC->ncFlags &= ~(NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
  w.pParse = pNC->pParse;
  w.xExprCallback = &resolveExprStep;
  if (pNC->ncFlags & NC_NoSelect) {
    w.xSelectCallback = 0;
  } else {
    w.xSelectCallback = &resolveSelectStep;
  }
  w.xSelectCallback2 = 0;
  w.u.pNC = pNC;
  w.pParse->nHeight += pExpr->nHeight;
  if (sqlite3ExprCheckHeight(w.pParse,w.pParse->nHeight)) {
    return SQLITE_ERROR;
  }
  //assert( pExpr!=0 );
  sqlite3WalkExprNN(&w,pExpr);
  w.pParse->nHeight -= pExpr->nHeight;
  //assert( EP_Agg==NC_HasAgg );
  //assert( EP_Win==NC_HasWin );
  pExpr->flags |= pNC->ncFlags & (16 | 32768);
  pNC->ncFlags |= savedHasAgg;
  if (pNC->nNcErr > 0 || w.pParse->nErr > 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Resolve all names for all expression in an expression list.  This is
//just like sqlite3ResolveExprNames() except that it works for an expression
//list rather than a single expression.
//The return value is SQLITE_OK (0) for success or SQLITE_ERROR (1) for a
//failure.
I32 sqlite3ResolveExprListNames(CNameContext *pNC, CExprList *pList)
{
  I64 i;
  I64 savedHasAgg = 0;
  CWalker w;
  if (pList == 0) {
    return SQLITE_OK;
  }
  w.pParse = pNC->pParse;
  w.xExprCallback = &resolveExprStep;
  w.xSelectCallback = &resolveSelectStep;
  w.xSelectCallback2 = 0;
  w.u.pNC = pNC;
  savedHasAgg = pNC->ncFlags & (NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
  pNC->ncFlags &= ~(NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
  for (i = 0; i < pList->nExpr; i++) {
    CExpr *pExpr = pList->a[i].pExpr;
    if (pExpr == 0) {
      continue;
    }
    w.pParse->nHeight += pExpr->nHeight;
    if (sqlite3ExprCheckHeight(w.pParse,w.pParse->nHeight)) {
      return SQLITE_ERROR;
    }
    sqlite3WalkExprNN(&w,pExpr);
    w.pParse->nHeight -= pExpr->nHeight;
    //assert( EP_Agg==NC_HasAgg );
    //assert( EP_Win==NC_HasWin );
    if (pNC->ncFlags & (NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg)) {
      pExpr->flags |= pNC->ncFlags & (16 | 32768);
      savedHasAgg |= pNC->ncFlags & (NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
      pNC->ncFlags &= ~(NC_HasAgg | NC_MinMaxAgg | NC_HasWin | NC_OrderAgg);
    }
    if (w.pParse->nErr > 0) {
      return SQLITE_ERROR;
    }
  }
  pNC->ncFlags |= savedHasAgg;
  return SQLITE_OK;
}

//Resolve all names in all expressions of a SELECT and in all
//descendants of the SELECT, including compounds off of p->pPrior,
//subqueries in expressions, and subqueries used as FROM clause
//terms.
//See sqlite3ResolveExprNames() for a description of the kinds of
//transformations that occur.
//All SELECT statements should have been expanded using
//sqlite3SelectExpand() prior to invoking this routine.
U0 sqlite3ResolveSelectNames(CParse *pParse, CSelect *p, CNameContext *pOuterNC)
{
  CWalker w;

  //assert( p!=0 );
  w.xExprCallback = &resolveExprStep;
  w.xSelectCallback = &resolveSelectStep;
  w.xSelectCallback2 = 0;
  w.pParse = pParse;
  w.u.pNC = pOuterNC;
  sqlite3WalkSelect(&w,p);
}

//Resolve names in expressions that can only reference a single table
//or which cannot reference any tables at all.  Examples:
//                                                   "type" flag
//                                                   ------------
//   (1)   CHECK constraints                         NC_IsCheck
//   (2)   WHERE clauses on partial indices          NC_PartIdx
//   (3)   Expressions in indexes on expressions     NC_IdxExpr
//   (4)   Expression arguments to VACUUM INTO.      0
//   (5)   GENERATED ALWAYS as expressions           NC_GenCol
//In all cases except (4), the Expr.iTable value for Expr.op==TK_COLUMN
//nodes of the expression is set to -1 and the Expr.iColumn value is
//set to the column number.  In case (4), TK_COLUMN nodes cause an error.
//Any errors cause an error message to be set in pParse.
I32 sqlite3ResolveSelfReference(CParse *pParse, CTable *pTab, I32 type, CExpr *pExpr,
    CExprList *pList)
{
  CSrcList *pSrc;  //Fake SrcList for pParse->pNewTable
  CNameContext sNC;  //Name context for pParse->pNewTable
  I64 rc;
  Csqlite3ResolveSelfReference_uSrc uSrc;

  //assert( type==0 || pTab!=0 );
  //assert( type==NC_IsCheck || type==NC_PartIdx || type==NC_IdxExpr
  //          || type==NC_GenCol || pTab==0 );
  MemSet(&sNC,0,sizeof(CNameContext));
  MemSet(&uSrc,0,sizeof(Csqlite3ResolveSelfReference_uSrc));
  pSrc = &uSrc.sSrc;
  if (pTab) {
    pSrc->nSrc = 1;
    pSrc->a[0].zName = pTab->zName;
    pSrc->a[0].pSTab = pTab;
    pSrc->a[0].iCursor = -1;
    if (pTab->pSchema != pParse->db->aDb[1].pSchema) {
      // Cause EP_FromDDL to be set on TK_FUNCTION nodes of non-TEMP
      //schema elements
      type |= NC_FromDDL;
    }
  }
  sNC.pParse = pParse;
  sNC.pSrcList = pSrc;
  sNC.ncFlags = type | NC_IsDDL;
  if ((rc = sqlite3ResolveExprNames(&sNC,pExpr)) != SQLITE_OK) {
    return rc;
  }
  if (pList) {
    rc = sqlite3ResolveExprListNames(&sNC,pList);
  }
  return rc;
}
;;

//fkey.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CToken fkParentChildEq_tNumeric;

//A foreign key constraint requires that the key columns in the parent
//table are collectively subject to a UNIQUE or PRIMARY KEY constraint.
//Given that pParent is the parent table for foreign key constraint pFKey,
//search the schema for a unique index on the parent key columns.
//If successful, zero is returned. If the parent key is an INTEGER PRIMARY
//KEY column, then output variable *ppIdx is set to NULL. Otherwise, *ppIdx
//is set to point to the unique index.
//If the parent key consists of a single column (the foreign key constraint
//is not a composite foreign key), output variable *paiCol is set to NULL.
//Otherwise, it is set to point to an allocated array of size N, where
//N is the number of columns in the parent key. The first element of the
//array is the index of the child table column that is mapped by the FK
//constraint to the parent table column stored in the left-most column
//of index *ppIdx. The second element of the array is the index of the
//child table column that corresponds to the second left-most column of
//*ppIdx, and so on.
//If the required index cannot be found, either because:
//  1) The named parent key columns do not exist, or
//  2) The named parent key columns do exist, but are not subject to a
//     UNIQUE or PRIMARY KEY constraint, or
//  3) No parent key columns were provided explicitly as part of the
//     foreign key definition, and the parent table does not have a
//     PRIMARY KEY, or
//  4) No parent key columns were provided explicitly as part of the
//     foreign key definition, and the PRIMARY KEY of the parent table
//     consists of a different number of columns to the child key in
//     the child table.
//then non-zero is returned, and a "foreign key mismatch" error loaded
//into pParse. If an OOM error occurs, non-zero is returned and the
//pParse->db->mallocFailed flag is set.
I32 sqlite3FkLocateIndex(CParse *pParse, CTable *pParent, CFKey *pFKey, CIndex **ppIdx,
    I32 **paiCol)
{
  CIndex *pIdx = 0;  //Value to return via *ppIdx
  I32 *aiCol = 0;  //Value to return via *paiCol
  I64 nCol = pFKey->nCol;  //Number of columns in parent key
  U8 *zKey = pFKey->aCol[0].zCol;  //Name of left-most parent key column

  // The caller is responsible for zeroing output parameters.
  //assert( ppIdx && *ppIdx==0 );
  //assert( !paiCol || *paiCol==0 );
  //assert( pParse );

  // If this is a non-composite (single column) foreign key, check if it
  //maps to the INTEGER PRIMARY KEY of table pParent. If so, leave *ppIdx
  //and *paiCol set to zero and return early.

  //Otherwise, for a composite foreign key (more than one column), allocate
  //space for the aiCol array (returned via output parameter *paiCol).
  //Non-composite foreign keys do not require the aiCol array.
  if (nCol == 1) {
    // The FK maps to the IPK if any of the following are true:

    //  1) There is an INTEGER PRIMARY KEY column and the FK is implicitly
    //     mapped to the primary key of table pParent, or
    //  2) The FK is explicitly mapped to a column declared as INTEGER
    //     PRIMARY KEY.
    if (pParent->iPKey >= 0) {
      if (!zKey) {
        return 0;
      }
      if (!sqlite3StrICmp(pParent->aCol[pParent->iPKey].zCnName,zKey)) {
        return 0;
      }
    }
  } else if (paiCol) {
    //assert( nCol>1 );
    aiCol = sqlite3DbMallocRawNN(pParse->db,nCol*4)(I32 *);
    if (!aiCol) {
      return 1;
    }
    *paiCol = aiCol;
  }

  for (pIdx = pParent->pIndex; pIdx; pIdx = pIdx->pNext) {
    if ((pIdx->nKeyCol | 0) == nCol && pIdx->onError != 0 && pIdx->pPartIdxWhere == 0) {
      // pIdx is a UNIQUE index (or a PRIMARY KEY) and has the right number
      //of columns. If each indexed column corresponds to a foreign key
      //column of pFKey, then this index is a winner.

      if (zKey == 0) {
        // If zKey is NULL, then this foreign key is implicitly mapped to
        //the PRIMARY KEY of table pParent. The PRIMARY KEY index may be
        //identified by the test.
        if (pIdx->idxType == 2) {
          if (aiCol) {
            I64 i;
            for (i = 0; i < nCol; i++) {
              aiCol[i] = pFKey->aCol[i].iFrom;
            }
          }
          break;
        }
      } else {
        // If zKey is non-NULL, then this foreign key was declared to
        //map to an explicit list of columns in table pParent. Check if this
        //index matches those columns. Also, check that the index uses
        //the default collation sequences for each column.
        I64 j;
        for (i = 0; i < nCol; i++) {
          I64 iCol = pIdx->aiColumn[i];  //Index of column in parent tbl
          U8 *zDfltColl;  //Def. collation for column
          U8 *zIdxCol;  //Name of indexed column

          if (iCol < 0) {
            break;
          }  //No foreign keys against expression indexes

          // If the index uses a collation sequence that is different from
          //the default collation sequence for the column, this index is
          //unusable. Bail out early in this case.
          zDfltColl = sqlite3ColumnColl(&pParent->aCol[iCol]);
          if (!zDfltColl) {
            zDfltColl = sqlite3StrBINARY;
          }
          if (sqlite3StrICmp(pIdx->azColl[i],zDfltColl)) {
            break;
          }

          zIdxCol = pParent->aCol[iCol].zCnName;
          for (j = 0; j < nCol; j++) {
            if (sqlite3StrICmp(pFKey->aCol[j].zCol,zIdxCol) == 0) {
              if (aiCol) {
                aiCol[i] = pFKey->aCol[j].iFrom;
              }
              break;
            }
          }
          if (j == nCol) {
            break;
          }
        }
        if (i == nCol) {
          break;
        }  //pIdx is usable
      }
    }
  }

  if (!pIdx) {
    if (!pParse->disableTriggers) {
      sqlite3ErrorMsg(pParse,"foreign key mismatch - \"%w\" referencing \"%w\"",pFKey->pFrom->zName,
          pFKey->zTo);
    }
    sqlite3DbFree(pParse->db,aiCol);
    return 1;
  }

  *ppIdx = pIdx;
  return 0;
}

//This function is called when a row is inserted into or deleted from the
//child table of foreign key constraint pFKey. If an SQL UPDATE is executed
//on the child table of pFKey, this function is invoked twice for each row
//affected - once to "delete" the old row, and then again to "insert" the
//new row.
//Each time it is called, this function generates VDBE code to locate the
//row in the parent table that corresponds to the row being inserted into
//or deleted from the child table. If the parent row can be found, no
//special action is taken. Otherwise, if the parent row can *not* be
//found in the parent table:
//  Operation | FK type   | Action taken
//  --------------------------------------------------------------------------
//  INSERT      immediate   Increment the "immediate constraint counter".
//  DELETE      immediate   Decrement the "immediate constraint counter".
//  INSERT      deferred    Increment the "deferred constraint counter".
//  DELETE      deferred    Decrement the "deferred constraint counter".
//These operations are identified in the comment at the top of this file
//(fkey.c) as "I.1" and "D.1".
U0 fkLookupParent(CParse *pParse, I32 iDb, CTable *pTab, CIndex *pIdx, CFKey *pFKey, I32 *aiCol,
    I32 regData, I32 nIncr, I32 isIgnore)
{
  I64 i;  //Iterator variable
  CVdbe *v = sqlite3GetVdbe(pParse);  //Vdbe to add code to
  I64 iCur = pParse->nTab - 1;  //Cursor number to use
  I64 iOk = sqlite3VdbeMakeLabel(pParse);  //jump here if parent key found

  // If nIncr is less than zero, then check at runtime if there are any
  //outstanding constraints to resolve. If there are not, there is no need
  //to check if deleting this row resolves any outstanding violations.

  //Check if any of the key columns in the child table row are NULL. If
  //any are, then the constraint is considered satisfied. No need to
  //search for a matching row in the parent table.
  if (nIncr < 0) {
    sqlite3VdbeAddOp2(v,OP_FkIfZero,pFKey->isDeferred,iOk);
  }
  for (i = 0; i < pFKey->nCol; i++) {
    I64 iReg = sqlite3TableColumnToStorage(pFKey->pFrom,SqI16(aiCol[i])) + regData + 1;
    sqlite3VdbeAddOp2(v,OP_IsNull,iReg,iOk);
  }

  if (isIgnore == 0) {
    if (pIdx == 0) {
      // If pIdx is NULL, then the parent key is the INTEGER PRIMARY KEY
      //column of the parent table (table pTab).
      I64 iMustBeInt;  //Address of MustBeInt instruction
      I64 regTemp = sqlite3GetTempReg(pParse);

      // Invoke MustBeInt to coerce the child key value to an integer (i.e.
      //apply the affinity of the parent key). If this fails, then there
      //is no matching parent key. Before using MustBeInt, make a copy of
      //the value. Otherwise, the value inserted into the child key column
      //will have INTEGER affinity applied to it, which may not be correct.
      sqlite3VdbeAddOp2(v,OP_SCopy,sqlite3TableColumnToStorage(pFKey->pFrom,
          SqI16(aiCol[0])) + 1 + regData,regTemp);
      iMustBeInt = sqlite3VdbeAddOp2(v,OP_MustBeInt,regTemp,0);

      // If the parent table is the same as the child table, and we are about
      //to increment the constraint-counter (i.e. this is an INSERT operation),
      //then check if the row being inserted matches itself. If so, do not
      //increment the constraint-counter.
      if (pTab == pFKey->pFrom && nIncr == 1) {
        sqlite3VdbeAddOp3(v,OP_Eq,regData,iOk,regTemp);
        sqlite3VdbeChangeP5(v,SQLITE_NOTNULL);
      }

      sqlite3OpenTable(pParse,iCur,iDb,pTab,OP_OpenRead);
      sqlite3VdbeAddOp3(v,OP_NotExists,iCur,0,regTemp);
      sqlite3VdbeGoto(v,iOk);
      sqlite3VdbeJumpHere(v,sqlite3VdbeCurrentAddr(v) - 2);
      sqlite3VdbeJumpHere(v,iMustBeInt);
      sqlite3ReleaseTempReg(pParse,regTemp);
    } else {
      I64 nCol = pFKey->nCol;
      regTemp = sqlite3GetTempRange(pParse,nCol);

      sqlite3VdbeAddOp3(v,OP_OpenRead,iCur,SqI32(pIdx->tnum),iDb);
      sqlite3VdbeSetP4KeyInfo(pParse,pIdx);
      for (i = 0; i < nCol; i++) {
        sqlite3VdbeAddOp2(v,OP_Copy,sqlite3TableColumnToStorage(pFKey->pFrom,
            SqI16(aiCol[i])) + 1 + regData,regTemp + i);
      }
      sqlite3VdbeAddOp4(v,OP_Affinity,regTemp,nCol,0,sqlite3IndexAffinityStr(pParse->db,pIdx),nCol);

      // If the parent table is the same as the child table, and we are about
      //to increment the constraint-counter (i.e. this is an INSERT operation),
      //then check if the row being inserted matches itself. If so, do not
      //increment the constraint-counter.

      //If any of the parent-key values are NULL, then the row cannot match
      //itself. So set JUMPIFNULL to make sure we do the OP_Found if any
      //of the parent-key values are NULL (at this point it is known that
      //none of the child key values are).
      if (pTab == pFKey->pFrom && nIncr == 1) {
        I64 iJump = sqlite3VdbeCurrentAddr(v) + nCol + 1;
        for (i = 0; i < nCol; i++) {
          CCollSeq *pColl = sqlite3LocateCollSeq(pParse,pIdx->azColl[i]);
          I64 iChild = regTemp + i;
          I64 iParent = 1 + regData;
          iParent += sqlite3TableColumnToStorage(pIdx->pTable,pIdx->aiColumn[i]);
          //assert( pIdx->aiColumn[i]>=0 );
          //assert( aiCol[i]!=pTab->iPKey );
          if (pIdx->aiColumn[i] == pTab->iPKey) {
            // The parent key is a composite key that includes the IPK column
            iParent = regData;
          }
          sqlite3VdbeAddOp4(v,OP_Ne,iChild,iJump,iParent,pColl(U8 *),P4_COLLSEQ);
          sqlite3VdbeChangeP5(v,SQLITE_JUMPIFNULL);
        }
        sqlite3VdbeGoto(v,iOk);
      }

      sqlite3VdbeAddOp4Int(v,OP_Found,iCur,iOk,regTemp,nCol);
      sqlite3ReleaseTempRange(pParse,regTemp,nCol);
    }
  }

  if (!pFKey->isDeferred && !(pParse->db->flags & SQLITE_DeferFKs) && !pParse->pToplevel &&
      !pParse->isMultiWrite) {
    // Special case: If this is an INSERT statement that will insert exactly
    //one row into the table, raise a constraint immediately instead of
    //incrementing a counter. This is necessary as the VM code is being
    //generated for will not open a statement transaction.
    //assert( nIncr==1 );
    sqlite3HaltConstraint(pParse,SQLITE_CONSTRAINT_FOREIGNKEY,OE_Abort,0,P4_STATIC,P5_ConstraintFK);
  } else {
    if (nIncr > 0 && pFKey->isDeferred == 0) {
      sqlite3MayAbort(pParse);
    }
    sqlite3VdbeAddOp2(v,OP_FkCounter,pFKey->isDeferred,nIncr);
  }

  sqlite3VdbeResolveLabel(v,iOk);
  sqlite3VdbeAddOp1(v,OP_Close,iCur);
}

//Return an Expr object that refers to a memory register corresponding
//to column iCol of table pTab.
//regBase is the first of an array of register that contains the data
//for pTab.  regBase itself holds the rowid.  regBase+1 holds the first
//column.  regBase+2 holds the second column, and so forth.
CExpr *exprTableRegister(CParse *pParse, CTable *pTab, I32 regBase, I16 iCol)
{
  CExpr *pExpr;
  CColumn *pCol;
  U8 *zColl;
  Csqlite3 *db = pParse->db;

  pExpr = sqlite3Expr(db,SQTK_REGISTER,0);
  if (pExpr) {
    if (iCol >= 0 && iCol != pTab->iPKey) {
      pCol = &pTab->aCol[iCol];
      pExpr->iTable = regBase + sqlite3TableColumnToStorage(pTab,iCol) + 1;
      pExpr->affExpr = pCol->affinity;
      zColl = sqlite3ColumnColl(pCol);
      if (zColl == 0) {
        zColl = db->pDfltColl->zName;
      }
      pExpr = sqlite3ExprAddCollateString(pParse,pExpr,zColl);
    } else {
      pExpr->iTable = regBase;
      pExpr->affExpr = SQLITE_AFF_INTEGER;
    }
  }
  return pExpr;
}

//Return an Expr object that refers to column iCol of table pTab which
//has cursor iCur.
CExpr *exprTableColumn(Csqlite3 *db, CTable *pTab, I32 iCursor, I16 iCol)
{
  CExpr *pExpr = sqlite3Expr(db,SQTK_COLUMN,0);
  if (pExpr) {
    //assert( ExprUseYTab(pExpr) );
    pExpr->y.pTab = pTab;
    pExpr->iTable = iCursor;
    pExpr->iColumn = iCol;
  }
  return pExpr;
}

//Column iCol1 of table p1 is to be compared to column iCol2 of table p2.
//Return non-zero if the comparison will use an affinity compatible
//with the affinity of column iCol1 of table p1. Or zero if it will not.
//This is used in cases where (p1.iCol1 = p2.iCol2) must be evaluated
//using the affinity of p1.iCol1 as part of foreign key processing.
I32 fkUsesLhsAffinity(CTable *p1, I32 iCol1, CTable *p2, I32 iCol2)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 aff1;
  if (iCol1 >= 0) {
    sq_t1 = p1->aCol[iCol1].affinity;
  } else {
    sq_t1 = SQLITE_AFF_NUMERIC;
  }
  aff1 = sq_t1;
  I64 aff2 = p2->aCol[iCol2].affinity;

  // If either side has a numeric affinity, then the comparison uses numeric
  //affinity. So the affinity matches if aff1 is numeric, but not if aff1
  //is not numeric but aff2 is.
  if (aff1 >= 67) {
    return 1;
  }
  if (aff2 >= 67) {
    return 0;
  }

  //assert( aff1==SQLITE_AFF_TEXT || aff1==SQLITE_AFF_BLOB );
  //assert( aff2==SQLITE_AFF_TEXT || aff2==SQLITE_AFF_BLOB );

  // At this point, either the affinities are the same or one is TEXT and
  //the other BLOB. In the second case the comparison will be done with
  //BLOB affinity, which does not match if aff1 is TEXT.
  if (aff1 == aff2 || aff1 == SQLITE_AFF_BLOB) {
    sq_t2 = 1;
  } else {
    sq_t2 = 0;
  }
  return sq_t2;
}

//Return non-zero if a lookup on column iCol of table pTab, using collation
//sequence BINARY, can be done using either the rowid or an index. That is,
//if iCol is the INTEGER PRIMARY KEY of pTab, or if pTab has an index
//whose left-most column is iCol and whose collation sequence for that
//column is BINARY. Return zero otherwise.
I32 fkChildKeyIsIndexed(CTable *pTab, I32 iCol)
{
  CIndex *pIdx;
  if (iCol == pTab->iPKey) {
    return 1;
  }
  for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
    if (pIdx->aiColumn[0] == iCol && pIdx->pPartIdxWhere == 0 && sqlite3StrICmp(pIdx->azColl[0],
        sqlite3StrBINARY) == 0) {
      return 1;
    }
  }
  return 0;
}

//Return an expression equivalent to (pLeft = pRight), where pLeft is a
//parent key value and pRight is an unresolved reference to column
//iChildCol of child table pChild. The comparison uses the affinity and
//collation sequence of column iCol of parent table pTab. pLeft must
//already carry that affinity and collation sequence. Ownership of
//both pLeft and pRight passes to this routine.
//If the simple (pLeft = pRight) does not naturally use the affinity of
//the parent column, the comparison is coded as (pLeft = +pRight). But
//the unary + prevents any index on the child column from being used.
//So in that case, if the child column is indexed (or the FK is composite)
//and the parent key collation sequence is BINARY, an extra term is added:
//    (pLeft = +pRight) AND
//    (pRight COLLATE BINARY IN (+pLeft, +CAST(pLeft AS NUMERIC)))
//Each child value that matches pLeft under the affinity of the parent
//column is either equal to pLeft itself or numerically equal to
//CAST(pLeft AS NUMERIC). So the IN term matches a superset of the
//child rows that the exact (pLeft = +pRight) term does, and since it
//compares using the affinity of the child column, it may be used with
//an index on the child column.
CExpr *fkParentChildEq(CParse *pParse, CExpr *pLeft, CExpr *pRight, CTable *pTab, I32 iCol,
    CTable *pChild, I32 iChildCol, I32 bComposite)
{
  Csqlite3 *db = pParse->db;
  CExpr *pEq;
  CExpr *pIn = 0;

  if (fkUsesLhsAffinity(pTab,iCol,pChild,iChildCol)) {
    return sqlite3PExpr(pParse,SQTK_EQ,pLeft,pRight);
  }
  //assert( iCol>=0 );

  {
    U8 *zColl = sqlite3ColumnColl(&pTab->aCol[iCol]);

    // The IN term is only useful if it can drive a lookup on the child
    //table. Omit it otherwise, so that a full scan of the child table
    //does not have to evaluate it for every row.
    if ((zColl == 0 || sqlite3StrICmp(zColl,sqlite3StrBINARY) == 0) && (bComposite ||
        fkChildKeyIsIndexed(pChild,iChildCol))) {
      CExpr *pCast;
      CExprList *pList;

      pCast = sqlite3ExprAlloc(db,SQTK_CAST,&fkParentChildEq_tNumeric,0);
      sqlite3ExprAttachSubtrees(db,pCast,sqlite3ExprDup(db,pLeft,0),0);
      pList = sqlite3ExprListAppend(pParse,0,sqlite3PExpr(pParse,SQTK_UPLUS,sqlite3ExprDup(db,pLeft,
          0),0));
      pList = sqlite3ExprListAppend(pParse,pList,sqlite3PExpr(pParse,SQTK_UPLUS,pCast,0));
      pIn = sqlite3PExpr(pParse,SQTK_IN,sqlite3ExprAddCollateString(pParse,sqlite3ExprDup(db,pRight,
          0),sqlite3StrBINARY),0);
      if (pIn) {
        pIn->x.pList = pList;
        sqlite3ExprSetHeightAndFlags(pParse,pIn);
      } else {
        sqlite3ExprListDelete(db,pList);
      }
    }
  }

  pRight = sqlite3PExpr(pParse,SQTK_UPLUS,pRight,0);
  pEq = sqlite3PExpr(pParse,SQTK_EQ,pLeft,pRight);
  pEq = sqlite3ExprAnd(pParse,pEq,pIn);
  return pEq;
}

//This function is called to generate code executed when a row is deleted
//from the parent table of foreign key constraint pFKey and, if pFKey is
//deferred, when a row is inserted into the same table. When generating
//code for an SQL UPDATE operation, this function may be called twice -
//once to "delete" the old row and once to "insert" the new row.
//Parameter nIncr is passed -1 when inserting a row (as this may decrease
//the number of FK violations in the db) or +1 when deleting one (as this
//may increase the number of FK constraint problems).
//The code generated by this function scans through the rows in the child
//table that correspond to the parent table row being deleted or inserted.
//For each child row found, one of the following actions is taken:
//  Operation | FK type   | Action taken
//  --------------------------------------------------------------------------
//  DELETE      immediate   Increment the "immediate constraint counter".
//  INSERT      immediate   Decrement the "immediate constraint counter".
//  DELETE      deferred    Increment the "deferred constraint counter".
//  INSERT      deferred    Decrement the "deferred constraint counter".
//These operations are identified in the comment at the top of this file
//(fkey.c) as "I.2" and "D.2".
U0 fkScanChildren(CParse *pParse, CSrcList *pSrc, CTable *pTab, CIndex *pIdx, CFKey *pFKey,
    I32 *aiCol, I32 regData, I32 nIncr)
{
  I64 sq_t1;
  I64 sq_t2;
  Csqlite3 *db = pParse->db;  //Database handle
  I64 i;  //Iterator variable
  CExpr *pWhere = 0;  //WHERE clause to scan with
  CNameContext sNameContext;  //Context used to resolve WHERE clause
  CWhereInfo *pWInfo;  //Context used by sqlite3WhereXXX()
  I64 iFkIfZero = 0;  //Address of OP_FkIfZero
  CVdbe *v = sqlite3GetVdbe(pParse);

  //assert( pIdx==0 || pIdx->pTable==pTab );
  //assert( pIdx==0 || pIdx->nKeyCol==pFKey->nCol );
  //assert( pIdx!=0 || pFKey->nCol==1 );
  //assert( pIdx!=0 || HasRowid(pTab) );

  if (nIncr < 0) {
    iFkIfZero = sqlite3VdbeAddOp2(v,OP_FkIfZero,pFKey->isDeferred,0);
  }

  // Create an Expr object representing an SQL expression like:

  //  <parent-key1> = <child-key1> AND <parent-key2> = <child-key2> ...

  //The collation sequence used for the comparison should be that of
  //the parent key columns. The affinity of the parent key column should
  //be applied to each child key value before the comparison takes place.
  for (i = 0; i < pFKey->nCol; i++) {
    CExpr *pLeft;  //Value from parent table row
    CExpr *pRight;  //Column ref to child table
    CExpr *pEq;  //Expression (pLeft = pRight)
    I64 iCol;  //Index of column in parent table
    I64 iCol2;  //Index of column in child table
    U8 *zCol;  //Name of column in child table

    if (pIdx) {
      sq_t1 = pIdx->aiColumn[i];
    } else {
      sq_t1 = -1;
    }
    iCol = sq_t1;
    pLeft = exprTableRegister(pParse,pTab,regData,iCol);
    if (aiCol) {
      sq_t2 = aiCol[i];
    } else {
      sq_t2 = pFKey->aCol[0].iFrom;
    }
    iCol2 = SqI16(sq_t2);
    //assert( iCol2>=0 );
    zCol = pFKey->pFrom->aCol[iCol2].zCnName;
    pRight = sqlite3Expr(db,SQTK_ID,zCol);
    pEq = fkParentChildEq(pParse,pLeft,pRight,pTab,iCol,pFKey->pFrom,iCol2,pFKey->nCol > 1);
    pWhere = sqlite3ExprAnd(pParse,pWhere,pEq);
  }

  // If the child table is the same as the parent table, then add terms
  //to the WHERE clause that prevent this entry from being scanned.
  //The added WHERE clause terms are like this:

  //    $$current_rowid!=rowid
  //    NOT( $$current_a==a AND $$current_b==b AND ... )

  //The first form is used for rowid tables.  The second form is used
  //for WITHOUT ROWID tables. In the second form, the *parent* key is
  //(a,b,...). Either the parent or primary key could be used to
  //uniquely identify the current row, but the parent key is more convenient
  //as the required values have already been loaded into registers
  //by the caller.
  if (pTab == pFKey->pFrom && nIncr > 0) {
    CExpr *pNe;  //Expression (pLeft != pRight)  //Value from parent table row  //Column ref to child table
    if ((pTab->tabFlags & 128) == 0) {
      pLeft = exprTableRegister(pParse,pTab,regData,-1);
      pRight = exprTableColumn(db,pTab,pSrc->a[0].iCursor,-1);
      pNe = sqlite3PExpr(pParse,SQTK_NE,pLeft,pRight);
    } else {
      CExpr *pAll = 0;
      //assert( pIdx!=0 );
      for (i = 0; i < (pIdx->nKeyCol | 0); i++) {
        iCol = pIdx->aiColumn[i];
        //assert( iCol>=0 );
        pLeft = exprTableRegister(pParse,pTab,regData,iCol);
        pRight = sqlite3Expr(db,SQTK_ID,pTab->aCol[iCol].zCnName);
        pEq = sqlite3PExpr(pParse,SQTK_IS,pLeft,pRight);
        pAll = sqlite3ExprAnd(pParse,pAll,pEq);
      }
      pNe = sqlite3PExpr(pParse,SQTK_NOT,pAll,0);
    }
    pWhere = sqlite3ExprAnd(pParse,pWhere,pNe);
  }

  // Resolve the references in the WHERE clause.
  MemSet(&sNameContext,0,sizeof(CNameContext));
  sNameContext.pSrcList = pSrc;
  sNameContext.pParse = pParse;
  sqlite3ResolveExprNames(&sNameContext,pWhere);

  // Create VDBE to loop through the entries in pSrc that match the WHERE
  //clause. For each row found, increment either the deferred or immediate
  //foreign key constraint counter.
  if (pParse->nErr == 0) {
    pWInfo = sqlite3WhereBegin(pParse,pSrc,pWhere,0,0,0,0,0);
    sqlite3VdbeAddOp2(v,OP_FkCounter,pFKey->isDeferred,nIncr);
    if (pWInfo) {
      sqlite3WhereEnd(pWInfo);
    }
  }

  // Clean up the WHERE clause constructed above.
  sqlite3ExprDelete(db,pWhere);
  if (iFkIfZero) {
    sqlite3VdbeJumpHereOrPopInst(v,iFkIfZero);
  }
}

//This function returns a linked list of FKey objects (connected by
//FKey.pNextTo) holding all children of table pTab.  For example,
//given the following schema:
//  CREATE TABLE t1(a PRIMARY KEY);
//  CREATE TABLE t2(b REFERENCES t1(a);
//Calling this function with table "t1" as an argument returns a pointer
//to the FKey structure representing the foreign key constraint on table
//"t2". Calling this function with "t2" as the argument would return a
//NULL pointer (as there are no FK constraints for which t2 is the parent
//table).
CFKey *sqlite3FkReferences(CTable *pTab)
{
  return sqlite3HashFind(&pTab->pSchema->fkeyHash,pTab->zName)(CFKey *);
}

//The second argument is a Trigger structure allocated by the
//fkActionTrigger() routine. This function deletes the Trigger structure
//and all of its sub-components.
//The Trigger structure or any of its sub-components may be allocated from
//the lookaside buffer belonging to database handle dbMem.
U0 fkTriggerDelete(Csqlite3 *dbMem, CTrigger *p)
{
  if (p) {
    CTriggerStep *pStep = p->step_list;
    sqlite3SrcListDelete(dbMem,pStep->pSrc);
    sqlite3ExprDelete(dbMem,pStep->pWhere);
    sqlite3ExprListDelete(dbMem,pStep->pExprList);
    sqlite3SelectDelete(dbMem,pStep->pSelect);
    sqlite3ExprDelete(dbMem,p->pWhen);
    sqlite3DbFree(dbMem,p);
  }
}

//Clear the apTrigger[] cache of CASCADE triggers for all foreign keys
//in a particular database.  This needs to happen when the schema
//changes.
U0 sqlite3FkClearTriggerCache(Csqlite3 *db, I32 iDb)
{
  CHashElem *k;
  CSqHash *pHash = &db->aDb[iDb].pSchema->tblHash;
  for (k = pHash->first; k; k = k->next) {
    CTable *pTab = k->data;
    CFKey *pFKey;
    if (!(pTab->eTabType == 0)) {
      continue;
    }
    for (pFKey = pTab->u.tab.pFKey; pFKey; pFKey = pFKey->pNextFrom) {
      fkTriggerDelete(db,pFKey->apTrigger[0]);
      pFKey->apTrigger[0] = 0;
      fkTriggerDelete(db,pFKey->apTrigger[1]);
      pFKey->apTrigger[1] = 0;
    }
  }
}

//This function is called to generate code that runs when table pTab is
//being dropped from the database. The SrcList passed as the second argument
//to this function contains a single entry guaranteed to resolve to
//table pTab.
//Normally, no code is required. However, if either
//  (a) The table is the parent table of a FK constraint, or
//  (b) The table is the child table of a deferred FK constraint and it is
//      determined at runtime that there are outstanding deferred FK
//      constraint violations in the database,
//then the equivalent of "DELETE FROM <tbl>" is executed before dropping
//the table from the database. Triggers are disabled while running this
//DELETE, but foreign key actions are not.
U0 sqlite3FkDropTable(CParse *pParse, CSrcList *pName, CTable *pTab)
{
  Csqlite3 *db = pParse->db;
  if ((db->flags & SQLITE_ForeignKeys) && pTab->eTabType == 0) {
    I64 iSkip = 0;
    CVdbe *v = sqlite3GetVdbe(pParse);

    //assert( v );  //VDBE has already been allocated
    //assert( IsOrdinaryTable(pTab) );
    if (sqlite3FkReferences(pTab) == 0) {
      // Search for a deferred foreign key constraint for which this table
      //is the child table. If one cannot be found, return without
      //generating any VDBE code. If one can be found, then jump over
      //the entire DELETE if there are no outstanding deferred constraints
      //when this statement is run.
      CFKey *p;
      for (p = pTab->u.tab.pFKey; p; p = p->pNextFrom) {
        if (p->isDeferred || (db->flags & SQLITE_DeferFKs)) {
          break;
        }
      }
      if (!p) {
        return;
      }
      iSkip = sqlite3VdbeMakeLabel(pParse);
      sqlite3VdbeAddOp2(v,OP_FkIfZero,1,iSkip);
    }

    pParse->disableTriggers = 1;
    sqlite3DeleteFrom(pParse,sqlite3SrcListDup(db,pName,0),0,0,0);
    pParse->disableTriggers = 0;

    // If the DELETE has generated immediate foreign key constraint
    //violations, halt the VDBE and return an error at this point, before
    //any modifications to the schema are made. This is because statement
    //transactions are not able to rollback schema changes.

    //If the SQLITE_DeferFKs flag is set, then this is not required, as
    //the statement transaction will not be rolled back even if FK
    //constraints are violated.
    if ((db->flags & SQLITE_DeferFKs) == 0) {
      sqlite3VdbeAddOp2(v,OP_FkIfZero,0,sqlite3VdbeCurrentAddr(v) + 2);
      sqlite3HaltConstraint(pParse,SQLITE_CONSTRAINT_FOREIGNKEY,OE_Abort,0,P4_STATIC,
          P5_ConstraintFK);
    }

    if (iSkip) {
      sqlite3VdbeResolveLabel(v,iSkip);
    }
  }
}

//The second argument points to an FKey object representing a foreign key
//for which pTab is the child table. An UPDATE statement against pTab
//is currently being processed. For each column of the table that is
//actually updated, the corresponding element in the aChange[] array
//is zero or greater (if a column is unmodified the corresponding element
//is set to -1). If the rowid column is modified by the UPDATE statement
//the bChngRowid argument is non-zero.
//This function returns true if any of the columns that are part of the
//child key for FK constraint *p are modified.
I32 fkChildIsModified(CTable *pTab, CFKey *p, I32 *aChange, I32 bChngRowid)
{
  I64 i;
  for (i = 0; i < p->nCol; i++) {
    I64 iChildKey = p->aCol[i].iFrom;
    if (aChange[iChildKey] >= 0) {
      return 1;
    }
    if (iChildKey == pTab->iPKey && bChngRowid) {
      return 1;
    }
  }
  return 0;
}

//The second argument points to an FKey object representing a foreign key
//for which pTab is the parent table. An UPDATE statement against pTab
//is currently being processed. For each column of the table that is
//actually updated, the corresponding element in the aChange[] array
//is zero or greater (if a column is unmodified the corresponding element
//is set to -1). If the rowid column is modified by the UPDATE statement
//the bChngRowid argument is non-zero.
//This function returns true if any of the columns that are part of the
//parent key for FK constraint *p are modified.
I32 fkParentIsModified(CTable *pTab, CFKey *p, I32 *aChange, I32 bChngRowid)
{
  I64 i;
  for (i = 0; i < p->nCol; i++) {
    U8 *zKey = p->aCol[i].zCol;
    I64 iKey;
    for (iKey = 0; iKey < pTab->nCol; iKey++) {
      if (aChange[iKey] >= 0 || (iKey == pTab->iPKey && bChngRowid)) {
        CColumn *pCol = &pTab->aCol[iKey];
        if (zKey) {
          if (0 == sqlite3StrICmp(pCol->zCnName,zKey)) {
            return 1;
          }
        } else if (pCol->colFlags & COLFLAG_PRIMKEY) {
          return 1;
        }
      }
    }
  }
  return 0;
}

//Return true if the parser passed as the first argument is being
//used to code a trigger that is really a "SET NULL" action belonging
//to trigger pFKey.
I32 isSetNullAction(CParse *pParse, CFKey *pFKey)
{
  CTrigger *p = pParse->pTrigCoded;
  if (p) {
    if ((p == pFKey->apTrigger[0] && pFKey->aAction[0] == OE_SetNull) || (p == pFKey->apTrigger[1] &&
        pFKey->aAction[1] == OE_SetNull)) {
      //assert( (pParse->db->flags & SQLITE_FkNoAction)==0 );
      return 1;
    }
  }
  return 0;
}

//Return true if the child table of FK constraint pFKey has one or
//more triggers that could interfere with the action (either
//a CASCADE or SET NULL) caused by either a DELETE (if bUpdate==0)
//or UPDATE (if bUpdate==1) of the parent table. Or false otherwise.
I32 fkTriggersExist(CParse *pParse, CFKey *pFKey, I32 bUpdate)
{
  I64 sq_t1;
  I64 op;
  if (!bUpdate && pFKey->aAction[0] == OE_Cascade) {
    sq_t1 = SQTK_DELETE;
  } else {
    sq_t1 = SQTK_UPDATE;
  }
  op = sq_t1;
  return sqlite3TriggersExist(pParse,pFKey->pFrom,op,0,0) != 0;
}

//This function is called when inserting, deleting or updating a row of
//table pTab to generate VDBE code to perform foreign key constraint
//processing for the operation.
//For a DELETE operation, parameter regOld is passed the index of the
//first register in an array of (pTab->nCol+1) registers containing the
//rowid of the row being deleted, followed by each of the column values
//of the row being deleted, from left to right. Parameter regNew is passed
//zero in this case.
//For an INSERT operation, regOld is passed zero and regNew is passed the
//first register of an array of (pTab->nCol+1) registers containing the new
//row data.
//For an UPDATE operation, this function is called twice. Once before
//the original record is deleted from the table using the calling convention
//described for DELETE. Then again after the original record is deleted
//but before the new record is inserted using the INSERT convention.
U0 sqlite3FkCheck(CParse *pParse, CTable *pTab, I32 regOld, I32 regNew, I32 *aChange,
    I32 bChngRowid)
{
  Csqlite3 *db = pParse->db;  //Database handle
  CFKey *pFKey;  //Used to iterate through FKs
  I64 iDb;  //Index of database containing pTab
  U8 *zDb;  //Name of database containing pTab
  I64 isIgnoreErrors = pParse->disableTriggers;
  I64 iPass;  //0: immediate FKs, 1: deferred FKs

  // Exactly one of regOld and regNew should be non-zero.
  //assert( (regOld==0)!=(regNew==0) );

  // If foreign-keys are disabled, this function is a no-op.
  if ((db->flags & SQLITE_ForeignKeys) == 0) {
    return;
  }
  if (!(pTab->eTabType == 0)) {
    return;
  }

  iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
  //assert( iDb>=00 && iDb<db->nDb );
  zDb = db->aDb[iDb].zDbSName;

  // Loop through all the foreign key constraints for which pTab is the
  //child table (the table that the foreign key definition is part of).

  //Immediate constraints are processed first, then deferred constraints
  //in a second pass. This is because immediate FK processing may halt
  //the VM, and in cases where there is no statement journal this needs
  //to happen before any deferred FKs are processed.
  for (iPass = 0; iPass < 2; iPass++) {
    for (pFKey = pTab->u.tab.pFKey; pFKey; pFKey = pFKey->pNextFrom) {
      CTable *pTo;  //Parent table of foreign key pFKey
      CIndex *pIdx = 0;  //Index on key columns in pTo
      I32 *aiFree = 0;
      I32 *aiCol;
      I32 iCol;
      I64 i;
      I64 bIgnore = 0;

      //assert( pFKey->isDeferred==0 || pFKey->isDeferred==1 );
      if ((pFKey->isDeferred | 0) != iPass) {
        continue;
      }

      if (aChange && sqlite3_stricmp(pTab->zName,pFKey->zTo) != 0 && fkChildIsModified(pTab,pFKey,
          aChange,bChngRowid) == 0) {
        continue;
      }

      // Find the parent table of this foreign key. Also find a unique index
      //on the parent key columns in the parent table. If either of these
      //schema items cannot be located, set an error in pParse and return
      //early.
      if (pParse->disableTriggers) {
        pTo = sqlite3FindTable(db,pFKey->zTo,zDb);
      } else {
        pTo = sqlite3LocateTable(pParse,0,pFKey->zTo,zDb);
      }
      if (!pTo || sqlite3FkLocateIndex(pParse,pTo,pFKey,&pIdx,&aiFree)) {
        //assert( isIgnoreErrors==0 || (regOld!=0 && regNew==0) );
        if (!isIgnoreErrors || db->mallocFailed) {
          return;
        }
        if (pTo == 0) {
          // If isIgnoreErrors is true, then a table is being dropped. In this
          //case SQLite runs a "DELETE FROM xxx" on the table being dropped
          //before actually dropping it in order to check FK constraints.
          //If the parent table of an FK constraint on the current table is
          //missing, behave as if it is empty. i.e. decrement the relevant
          //FK counter for each row of the current table with non-NULL keys.
          CVdbe *v = sqlite3GetVdbe(pParse);
          I64 iJump = sqlite3VdbeCurrentAddr(v) + pFKey->nCol + 1;
          for (i = 0; i < pFKey->nCol; i++) {
            I64 iFromCol;
            I64 iReg;
            iFromCol = pFKey->aCol[i].iFrom;
            iReg = sqlite3TableColumnToStorage(pFKey->pFrom,SqI16(iFromCol)) + regOld + 1;
            sqlite3VdbeAddOp2(v,OP_IsNull,iReg,iJump);
          }
          sqlite3VdbeAddOp2(v,OP_FkCounter,pFKey->isDeferred,-1);
        }
        continue;
      }
      //assert( pFKey->nCol==1 || (aiFree && pIdx) );

      if (aiFree) {
        aiCol = aiFree;
      } else {
        iCol = pFKey->aCol[0].iFrom;
        aiCol = &iCol;
      }
      for (i = 0; i < pFKey->nCol; i++) {
        if (aiCol[i] == pTab->iPKey) {
          aiCol[i] = -1;
        }
        //assert( pIdx==0 || pIdx->aiColumn[i]>=0 );

      }

      // Take a shared-cache advisory read-lock on the parent table. Allocate
      //a cursor to use to search the unique index on the parent key columns
      //in the parent table.
      pParse->nTab++;

      if (regOld != 0) {
        // A row is being removed from the child table. Search for the parent.
        //If the parent does not exist, removing the child row resolves an
        //outstanding foreign key constraint violation.
        fkLookupParent(pParse,iDb,pTo,pIdx,pFKey,aiCol,regOld,-1,bIgnore);
      }
      if (regNew != 0 && !isSetNullAction(pParse,pFKey)) {
        // A row is being added to the child table. If a parent row cannot
        //be found, adding the child row has violated the FK constraint.

        //If this operation is being performed as part of a trigger program
        //that is actually a "SET NULL" action belonging to this very
        //foreign key, then omit this scan altogether. As all child key
        //values are guaranteed to be NULL, it is not possible for adding
        //this row to cause an FK violation.
        fkLookupParent(pParse,iDb,pTo,pIdx,pFKey,aiCol,regNew,1,bIgnore);
      }

      sqlite3DbFree(db,aiFree);
    }
  }

  // Loop through all the foreign key constraints that refer to this table.
  //(the "child" constraints)
  for (pFKey = sqlite3FkReferences(pTab); pFKey; pFKey = pFKey->pNextTo) {
    pIdx = 0;  //Foreign key index for pFKey
    CSrcList *pSrc;
    aiCol = 0;

    if (aChange && fkParentIsModified(pTab,pFKey,aChange,bChngRowid) == 0) {
      continue;
    }

    if (!pFKey->isDeferred && !(db->flags & SQLITE_DeferFKs) && !pParse->pToplevel &&
        !pParse->isMultiWrite) {
      //assert( regOld==0 && regNew!=0 );
      // Inserting a single row into a parent table cannot cause (or fix)
      //an immediate foreign key violation. So do nothing in this case.
      continue;
    }

    if (sqlite3FkLocateIndex(pParse,pTab,pFKey,&pIdx,&aiCol)) {
      if (!isIgnoreErrors || db->mallocFailed) {
        return;
      }
      continue;
    }
    //assert( aiCol || pFKey->nCol==1 );

    // Create a SrcList structure containing the child table.  We need the
    //child table as a SrcList for sqlite3WhereBegin()
    pSrc = sqlite3SrcListAppend(pParse,0,0,0);
    if (pSrc) {
      CSrcItem *pItem = pSrc->a;
      pItem->pSTab = pFKey->pFrom;
      pItem->zName = pFKey->pFrom->zName;
      pItem->pSTab->nTabRef++;
      pItem->iCursor = pParse->nTab++;

      if (regNew != 0) {
        fkScanChildren(pParse,pSrc,pTab,pIdx,pFKey,aiCol,regNew,-1);
      }
      if (regOld != 0) {
        I64 eAction = pFKey->aAction[aChange != 0];
        if (db->flags & SQLITE_FkNoAction) {
          eAction = OE_None;
        }

        fkScanChildren(pParse,pSrc,pTab,pIdx,pFKey,aiCol,regOld,1);
        // If this is an immediate FK constraint, then foreign key violations
        //caused by removing the parent key may cause an abort.

        //Except - if a CASCADE or SET NULL action applies, then any such
        //foreign key violations will be rectified by the action trigger. So
        //do not set the "may-abort" flag in this case.

        //Except - if there are any triggers on the child table, then
        //a BEFORE trigger may use RAISE(IGNORE) to prevent the SET NULL or
        //CASCADE action from taking place. Or, if more than one row in
        //the child table is mapped to the deleted or updated parent row,
        //a RAISE(FAIL) (or other) may halt the VM before the change is
        //cascaded to the second or subsequent child rows. So do set the
        //"may-abort" flag in these cases as well.

        //Note 1: If the FK is declared "ON UPDATE CASCADE", then the
        //may-abort flag will eventually be set on this statement anyway
        //(when this function is called as part of processing the UPDATE
        //within the action trigger).

        //Note 2: At first glance it may seem like SQLite could simply omit
        //all OP_FkCounter related scans when either CASCADE or SET NULL
        //applies. The trouble starts if the CASCADE or SET NULL action
        //trigger causes other triggers or action rules attached to the
        //child table to fire. In these cases the fk constraint counters
        //might be set incorrectly if any OP_FkCounter related scans are
        //omitted.
        if (!pFKey->isDeferred && ((eAction != OE_Cascade && eAction != OE_SetNull) ||
            fkTriggersExist(pParse,pFKey,aChange != 0))) {
          sqlite3MayAbort(pParse);
        }
      }
      pItem->zName = 0;
      sqlite3SrcListDelete(db,pSrc);
    }
    sqlite3DbFree(db,aiCol);
  }
}

//This function is called before generating code to update or delete a
//row contained in table pTab.
U32 sqlite3FkOldmask(CParse *pParse, CTable *pTab)
{
  I64 sq_t1;
  I64 sq_t2;
  U32 noreg mask = 0;
  if ((pParse->db->flags & SQLITE_ForeignKeys) && pTab->eTabType == 0) {
    CFKey *p;
    I64 i;
    for (p = pTab->u.tab.pFKey; p; p = p->pNextFrom) {
      for (i = 0; i < p->nCol; i++) {
        if (p->aCol[i].iFrom > 31) {
          sq_t1 = 0xFFFFFFFF;
        } else {
          sq_t1 = (1 << p->aCol[i].iFrom) & 0xFFFFFFFF;
        }
        mask |= sq_t1;
      }
    }
    for (p = sqlite3FkReferences(pTab); p; p = p->pNextTo) {
      CIndex *pIdx = 0;
      sqlite3FkLocateIndex(pParse,pTab,p,&pIdx,0);
      if (pIdx) {
        for (i = 0; i < (pIdx->nKeyCol | 0); i++) {
          //assert( pIdx->aiColumn[i]>=0 );
          if (pIdx->aiColumn[i] > 31) {
            sq_t2 = 0xFFFFFFFF;
          } else {
            sq_t2 = (1 << pIdx->aiColumn[i]) & 0xFFFFFFFF;
          }
          mask |= sq_t2;
        }
      }
    }
  }
  return mask;
}

//This function is called before generating code to update or delete a
//row contained in table pTab. If the operation is a DELETE, then
//parameter aChange is passed a NULL value. For an UPDATE, aChange points
//to an array of size N, where N is the number of columns in table pTab.
//If the i'th column is not modified by the UPDATE, then the corresponding
//entry in the aChange[] array is set to -1. If the column is modified,
//the value is 0 or greater. Parameter chngRowid is set to true if the
//UPDATE statement modifies the rowid fields of the table.
//If any foreign key processing will be required, this function returns
//non-zero. If there is no foreign key related processing, this function
//returns zero.
//For an UPDATE, this function returns 2 if:
//  * There are any FKs for which pTab is the child and the parent table
//    and any FK processing at all is required (even of a different FK), or
//  * the UPDATE modifies one or more parent keys for which the action is
//    not "NO ACTION" (i.e. is CASCADE, SET DEFAULT or SET NULL), or
//  * the UPDATE modifies one or more parent keys of an FK for which pTab
//    is also the child table. The old version of the row must be removed
//    from the table before the FK checks run, as otherwise the scan for
//    rows that refer to the new parent key may find it.
//Or, assuming some other foreign key processing is required, 1.
I32 sqlite3FkRequired(CParse *pParse, CTable *pTab, I32 *aChange, I32 chngRowid)
{
  I64 sq_t1;
  I64 eRet = 1;  //Value to return if bHaveFK is true
  I64 bHaveFK = 0;  //If FK processing is required
  if ((pParse->db->flags & SQLITE_ForeignKeys) && pTab->eTabType == 0) {
    if (!aChange) {
      // A DELETE operation. Foreign key processing is required if the
      //table in question is either the child or parent table for any
      //foreign key constraint.
      if (sqlite3FkReferences(pTab) || pTab->u.tab.pFKey) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      bHaveFK = sq_t1;
    } else {
      // This is an UPDATE. Foreign key processing is only required if the
      //operation modifies one or more child or parent key columns.
      CFKey *p;

      // Check if any child key columns are being modified.
      for (p = pTab->u.tab.pFKey; p; p = p->pNextFrom) {
        if (fkChildIsModified(pTab,p,aChange,chngRowid)) {
          if (0 == sqlite3_stricmp(pTab->zName,p->zTo)) {
            eRet = 2;
          }
          bHaveFK = 1;
        }
      }

      // Check if any parent key columns are being modified.
      for (p = sqlite3FkReferences(pTab); p; p = p->pNextTo) {
        if (fkParentIsModified(pTab,p,aChange,chngRowid)) {
          if ((pParse->db->flags & SQLITE_FkNoAction) == 0 && p->aAction[1] != OE_None) {
            return 2;
          }
          if (p->pFrom == pTab) {
            eRet = 2;
          }
          bHaveFK = 1;
        }
      }
    }
  }
  if (bHaveFK) {
    return eRet;
  }
  return 0;
}

//This function is called when an UPDATE or DELETE operation is being
//compiled on table pTab, which is the parent table of foreign-key pFKey.
//If the current operation is an UPDATE, then the pChanges parameter is
//passed a pointer to the list of columns being modified. If it is a
//DELETE, pChanges is passed a NULL pointer.
//It returns a pointer to a Trigger structure containing a trigger
//equivalent to the ON UPDATE or ON DELETE action specified by pFKey.
//If the action is "NO ACTION" then a NULL pointer is returned (these actions
//require no special handling by the triggers sub-system, code for them is
//created by fkScanChildren()).
//For example, if pFKey is the foreign key and pTab is table "p" in
//the following schema:
//  CREATE TABLE p(pk PRIMARY KEY);
//  CREATE TABLE c(ck REFERENCES p ON DELETE CASCADE);
//then the returned trigger structure is equivalent to:
//  CREATE TRIGGER ... DELETE ON p BEGIN
//    DELETE FROM c WHERE ck = old.pk;
//  END;
//The returned pointer is cached as part of the foreign key object. It
//is eventually freed along with the rest of the foreign key object by
//sqlite3FkDelete().
CTrigger *fkActionTrigger(CParse *pParse, CTable *pTab, CFKey *pFKey, CExprList *pChanges)
{
  I64 sq_t1;
  I64 sq_t2;
  Csqlite3 *db = pParse->db;  //Database handle
  I64 action;  //One of OE_None, OE_Cascade etc.
  CTrigger *pTrigger;  //Trigger definition to return
  I64 iAction = pChanges != 0;  //1 for UPDATE, 0 for DELETE

  action = pFKey->aAction[iAction];
  if (db->flags & SQLITE_FkNoAction) {
    action = OE_None;
  }
  if (action == OE_Restrict && (db->flags & SQLITE_DeferFKs)) {
    return 0;
  }
  pTrigger = pFKey->apTrigger[iAction];

  if (action != OE_None && !pTrigger) {
    U8 *zFrom;  //Name of child table
    I64 nFrom;  //Length in bytes of zFrom
    CIndex *pIdx = 0;  //Parent key index for this FK
    I32 *aiCol = 0;  //child table cols -> parent key cols
    CTriggerStep *pStep = 0;  //First (only) step of trigger program
    CExpr *pWhere = 0;  //WHERE clause of trigger step
    CExprList *pList = 0;  //Changes list if ON UPDATE CASCADE
    CSelect *pSelect = 0;  //If RESTRICT, "SELECT RAISE(...)"
    I64 i;  //Iterator variable
    CExpr *pWhen = 0;  //WHEN clause for the trigger

    if (sqlite3FkLocateIndex(pParse,pTab,pFKey,&pIdx,&aiCol)) {
      return 0;
    }
    //assert( aiCol || pFKey->nCol==1 );

    for (i = 0; i < pFKey->nCol; i++) {
      CToken tOld;
      tOld.z = "old";
      tOld.n = 3;  //Literal "old" token
      CToken tNew;
      tNew.z = "new";
      tNew.n = 3;  //Literal "new" token
      CToken tFromCol;  //Name of column in child table
      CToken tToCol;  //Name of column in parent table
      I64 iFromCol;  //Idx of column in child table
      I64 iToCol;  //Idx of column in parent table
      CExpr *pEq;  //OLD.tToCol = tFromCol
      CExpr *pLeft;  //OLD.tToCol
      CExpr *pRight;  //tFromCol

      if (aiCol) {
        iFromCol = aiCol[i];
      } else {
        iFromCol = pFKey->aCol[0].iFrom;
      }
      //assert( iFromCol>=0 );
      //assert( pIdx!=0 || (pTab->iPKey>=0 && pTab->iPKey<pTab->nCol) );
      //assert( pIdx==0 || pIdx->aiColumn[i]>=0 );
      if (pIdx) {
        iToCol = pIdx->aiColumn[i];
      } else {
        iToCol = pTab->iPKey;
      }
      sqlite3TokenInit(&tToCol,pTab->aCol[iToCol].zCnName);
      sqlite3TokenInit(&tFromCol,pFKey->pFrom->aCol[iFromCol].zCnName);

      pLeft = sqlite3PExpr(pParse,SQTK_DOT,sqlite3ExprAlloc(db,SQTK_ID,&tOld,0),sqlite3ExprAlloc(db,
          SQTK_ID,&tToCol,0));
      pRight = sqlite3ExprAlloc(db,SQTK_ID,&tFromCol,0);

      // OLD.* columns do not normally have an affinity. So set the affinity
      //of OLD.tToCol (the parent key) explicitly here.
      if (pLeft) {
        pLeft->affExpr = pTab->aCol[iToCol].affinity;
      }

      // Create the expression "OLD.tToCol = tFromCol". It is important
      //that the "OLD.tToCol" term is on the LHS of the = operator, so
      //that the collation sequence associated with the parent table is
      //used for the comparison.
      pEq = fkParentChildEq(pParse,pLeft,pRight,pTab,iToCol,pFKey->pFrom,iFromCol,pFKey->nCol > 1);
      pWhere = sqlite3ExprAnd(pParse,pWhere,pEq);

      // For ON UPDATE, construct the next term of the WHEN clause.
      //The final WHEN clause will be like this:

      //   WHEN NOT(old.col1 IS new.col1 AND ... AND old.colN IS new.colN)
      if (pChanges) {
        pEq = sqlite3PExpr(pParse,SQTK_IS,sqlite3PExpr(pParse,SQTK_DOT,sqlite3ExprAlloc(db,SQTK_ID,
            &tOld,0),sqlite3ExprAlloc(db,SQTK_ID,&tToCol,0)),sqlite3PExpr(pParse,SQTK_DOT,
                sqlite3ExprAlloc(db,SQTK_ID,&tNew,0),sqlite3ExprAlloc(db,SQTK_ID,&tToCol,0)));
        pWhen = sqlite3ExprAnd(pParse,pWhen,pEq);
      }

      if (action != OE_Restrict && (action != OE_Cascade || pChanges)) {
        CExpr *pNew;
        if (action == OE_Cascade) {
          pNew = sqlite3PExpr(pParse,SQTK_DOT,sqlite3ExprAlloc(db,SQTK_ID,&tNew,0),
              sqlite3ExprAlloc(db,SQTK_ID,&tToCol,0));
        } else if (action == OE_SetDflt) {
          CColumn *pCol = pFKey->pFrom->aCol + iFromCol;
          CExpr *pDflt;
          if (pCol->colFlags & COLFLAG_GENERATED) {
            pDflt = 0;
          } else {
            pDflt = sqlite3ColumnExprAuth(pFKey->pFrom,pCol,pParse);
          }
          if (pDflt) {
            pNew = sqlite3ExprDup(db,pDflt,0);
          } else {
            pNew = sqlite3ExprAlloc(db,SQTK_NULL,0,0);
          }
        } else {
          pNew = sqlite3ExprAlloc(db,SQTK_NULL,0,0);
        }
        pList = sqlite3ExprListAppend(pParse,pList,pNew);
        sqlite3ExprListSetName(pParse,pList,&tFromCol,0);
      }
    }
    sqlite3DbFree(db,aiCol);

    zFrom = pFKey->pFrom->zName;
    nFrom = sqlite3Strlen30(zFrom);

    if (action == OE_Restrict) {
      CSrcList *pSrc;
      CExpr *pRaise;

      pRaise = sqlite3Expr(db,SQTK_STRING,"FOREIGN KEY constraint failed");
      pRaise = sqlite3PExpr(pParse,SQTK_RAISE,pRaise,0);
      if (pRaise) {
        pRaise->affExpr = OE_Abort;
      }
      pSrc = sqlite3SrcListAppend(pParse,0,0,0);
      if (pSrc) {
        CSrcItem *pItem = &pSrc->a[0];
        pItem->zName = sqlite3DbStrDup(db,zFrom);
        pItem->fg.fixedSchema = 1;
        pItem->u4.pSchema = pTab->pSchema;
      }
      pSelect = sqlite3SelectNew(pParse,sqlite3ExprListAppend(pParse,0,pRaise),pSrc,pWhere,0,0,0,0,
          0);
      pWhere = 0;
    }

    // Disable lookaside memory allocation
    db->lookaside.bDisable++;
    db->lookaside.sz = DisableLookaside;

    pTrigger = sqlite3DbMallocZero(db,sizeof(CTrigger) + sizeof(CTriggerStep))(CTrigger *);
    if (pTrigger) {
      pStep = pTrigger->step_list = (&pTrigger[1])(CTriggerStep *);
      pStep->pSrc = sqlite3SrcListAppend(pParse,0,0,0);
      if (pStep->pSrc) {
        pItem = &pStep->pSrc->a[0];
        pItem->zName = sqlite3DbStrNDup(db,zFrom,nFrom);
        pItem->u4.pSchema = pTab->pSchema;
        pItem->fg.fixedSchema = 1;
      }
      pStep->pWhere = sqlite3ExprDup(db,pWhere,EXPRDUP_REDUCE);
      pStep->pExprList = sqlite3ExprListDup(db,pList,EXPRDUP_REDUCE);
      pStep->pSelect = sqlite3SelectDup(db,pSelect,EXPRDUP_REDUCE);
      if (pWhen) {
        pWhen = sqlite3PExpr(pParse,SQTK_NOT,pWhen,0);
        pTrigger->pWhen = sqlite3ExprDup(db,pWhen,EXPRDUP_REDUCE);
      }
    }

    // Re-enable the lookaside buffer, if it was disabled earlier.
    db->lookaside.bDisable--;
    if (db->lookaside.bDisable) {
      sq_t1 = EnableLookaside;
    } else {
      sq_t1 = db->lookaside.szTrue;
    }
    db->lookaside.sz = sq_t1;

    sqlite3ExprDelete(db,pWhere);
    sqlite3ExprDelete(db,pWhen);
    sqlite3ExprListDelete(db,pList);
    sqlite3SelectDelete(db,pSelect);
    if (db->mallocFailed == 1) {
      fkTriggerDelete(db,pTrigger);
      return 0;
    }
    //assert( pStep!=0 );
    //assert( pTrigger!=0 );

    switch (action) {
      case OE_Restrict:
      pStep->op = SQTK_SELECT;
      break;
      case OE_Cascade:
      if (!pChanges) {
        pStep->op = SQTK_DELETE;
        break;
      }
      // no break
      default:
      pStep->op = SQTK_UPDATE;
    }
    pStep->pTrig = pTrigger;
    pTrigger->pSchema = pTab->pSchema;
    pTrigger->pTabSchema = pTab->pSchema;
    pFKey->apTrigger[iAction] = pTrigger;
    if (pChanges) {
      sq_t2 = SQTK_UPDATE;
    } else {
      sq_t2 = SQTK_DELETE;
    }
    pTrigger->op = sq_t2;
  }

  return pTrigger;
}

//This function is called when deleting or updating a row to implement
//any required CASCADE, SET NULL or SET DEFAULT actions.
U0 sqlite3FkActions(CParse *pParse, CTable *pTab, CExprList *pChanges, I32 regOld, I32 *aChange,
    I32 bChngRowid)
{
  // If foreign-key support is enabled, iterate through all FKs that
  //refer to table pTab. If there is an action associated with the FK
  //for this operation (either update or delete), invoke the associated
  //trigger sub-program.
  if (pParse->db->flags & SQLITE_ForeignKeys) {
    CFKey *pFKey;  //Iterator variable
    for (pFKey = sqlite3FkReferences(pTab); pFKey; pFKey = pFKey->pNextTo) {
      if (aChange == 0 || fkParentIsModified(pTab,pFKey,aChange,bChngRowid)) {
        CTrigger *pAct = fkActionTrigger(pParse,pTab,pFKey,pChanges);
        if (pAct) {
          sqlite3CodeRowTriggerDirect(pParse,pAct,pTab,regOld,OE_Abort,0);
        }
      }
    }
  }
}

//Free all memory associated with foreign key definitions attached to
//table pTab. Remove the deleted foreign keys from the Schema.fkeyHash
//hash table.
U0 sqlite3FkDelete(Csqlite3 *db, CTable *pTab)
{
  U8 *sq_t1;
  CFKey *pFKey;  //Iterator variable
  CFKey *pNext;  //Copy of pFKey->pNextFrom

  //assert( IsOrdinaryTable(pTab) );
  //assert( db!=0 );
  for (pFKey = pTab->u.tab.pFKey; pFKey; pFKey = pNext) {
    //assert( db==0 || sqlite3SchemaMutexHeld(db, 0, pTab->pSchema) );

    // Remove the FK from the fkeyHash hash table.
    if (db->pnBytesFreed == 0) {
      if (pFKey->pPrevTo) {
        pFKey->pPrevTo->pNextTo = pFKey->pNextTo;
      } else {
        U8 *z;
        if (pFKey->pNextTo) {
          sq_t1 = pFKey->pNextTo->zTo;
        } else {
          sq_t1 = pFKey->zTo;
        }
        z = sq_t1;
        sqlite3HashInsert(&pTab->pSchema->fkeyHash,z,pFKey->pNextTo);
      }
      if (pFKey->pNextTo) {
        pFKey->pNextTo->pPrevTo = pFKey->pPrevTo;
      }
    }

    // EV: R-30323-21917 Each foreign key constraint in SQLite is
    //classified as either immediate or deferred.
    //assert( pFKey->isDeferred==0 || pFKey->isDeferred==1 );

    // Delete any triggers created to implement actions for this FK.
    fkTriggerDelete(db,pFKey->apTrigger[0]);
    fkTriggerDelete(db,pFKey->apTrigger[1]);

    pNext = pFKey->pNextFrom;
    sqlite3DbFree(db,pFKey);
  }
}
;;

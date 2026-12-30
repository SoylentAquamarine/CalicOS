//expr.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 sqlite3ExprCodeTarget_zAff[10]=
{
 66,0,67,0,68,0,69,0,70,0};
CExprList_item zeroItem;

//Return the affinity character for a single column of a table.
U8 sqlite3TableColumnAffinity(CTable *pTab, I32 iCol)
{
  if (iCol < 0 || iCol >= pTab->nCol) {
    return SQLITE_AFF_INTEGER;
  }
  return pTab->aCol[iCol].affinity;
}

//Return the 'affinity' of the expression pExpr if any.
//If pExpr is a column, a reference to a column via an 'AS' alias,
//or a sub-select with a column as the return value, then the
//affinity of that column is returned. Otherwise, 0x00 is returned,
//indicating no affinity for the expression.
//i.e. the WHERE clause expressions in the following statements all
//have an affinity:
//CREATE TABLE t1(a);
//SELECT * FROM t1 WHERE a;
//SELECT a AS b FROM t1 WHERE b;
//SELECT * FROM t1 WHERE (select a from t1);
U8 sqlite3ExprAffinity(CExpr *pExpr)
{
  I64 sq_t1;
  I64 op;
  op = pExpr->op;
  while (1) {
    // exit-by-break
    if (op == SQTK_COLUMN || (op == SQTK_AGG_COLUMN && pExpr->y.pTab != 0)) {
      //assert( ExprUseYTab(pExpr) );
      //assert( pExpr->y.pTab!=0 );
      return sqlite3TableColumnAffinity(pExpr->y.pTab,pExpr->iColumn);
    }
    if (op == SQTK_SELECT) {
      //assert( ExprUseXSelect(pExpr) );
      //assert( pExpr->x.pSelect!=0 );
      //assert( pExpr->x.pSelect->pEList!=0 );
      //assert( pExpr->x.pSelect->pEList->a[0].pExpr!=0 );
      return sqlite3ExprAffinity(pExpr->x.pSelect->pEList->a[0].pExpr);
    }
    if (op == SQTK_CAST) {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      return sqlite3AffinityType(pExpr->u.zToken,0);
    }
    if (op == SQTK_SELECT_COLUMN) {
      //assert( pExpr->pLeft!=0 && ExprUseXSelect(pExpr->pLeft) );
      //assert( pExpr->iColumn < pExpr->iTable );
      //assert( pExpr->iColumn >= 0 );
      //assert( pExpr->iTable==pExpr->pLeft->x.pSelect->pEList->nExpr );
      return sqlite3ExprAffinity(pExpr->pLeft->x.pSelect->pEList->a[pExpr->iColumn].pExpr);
    }
    if (op == SQTK_VECTOR) {
      //assert( ExprUseXList(pExpr) );
      return sqlite3ExprAffinity(pExpr->x.pList->a[0].pExpr);
    }
    if (op == SQTK_FUNCTION && pExpr->affExpr == SQLITE_AFF_DEFER) {
      // The USING column of a FULL JOIN: coalesce(L.x, R.x). Use the
      //affinity of L.x, except that REAL becomes NUMERIC, since the
      //value may come from R.x and so need not be REAL.
      I64 aff = sqlite3ExprAffinity(pExpr->x.pList->a[0].pExpr);
      if (aff == SQLITE_AFF_REAL) {
        sq_t1 = SQLITE_AFF_NUMERIC;
      } else {
        sq_t1 = aff;
      }
      return sq_t1;
    }
    if ((pExpr->flags & (8192 | 262144)) != 0) {
      //assert( pExpr->op==TK_COLLATE
      //           || pExpr->op==TK_IF_NULL_ROW
      //           || (pExpr->op==TK_REGISTER && pExpr->op2==TK_IF_NULL_ROW) );
      pExpr = pExpr->pLeft;
      op = pExpr->op;
      continue;
    }
    if (op != SQTK_REGISTER) {
      break;
    }
    op = pExpr->op2;
    if (op == 176) {
      break;
    }
  }
  return pExpr->affExpr;
}

//Make a guess at all the possible datatypes of the result that could
//be returned by an expression.  Return a bitmask indicating the answer:
//    0x01         Numeric
//    0x02         Text
//    0x04         Blob
//If the expression must return NULL, then 0x00 is returned.
I32 sqlite3ExprDataType(CExpr *pExpr)
{
  while (pExpr) {
    switch (pExpr->op) {
      case SQTK_COLLATE:
      case SQTK_IF_NULL_ROW:
      case SQTK_UPLUS:
      {
        pExpr = pExpr->pLeft;
        break;
      }
      case SQTK_NULL:
      {
        pExpr = 0;
        break;
      }
      case SQTK_STRING:
      {
        return 0x02;
      }
      case SQTK_BLOB:
      {
        return 0x04;
      }
      case SQTK_CONCAT:
      {
        return 0x06;
      }
      case SQTK_VARIABLE:
      case SQTK_AGG_FUNCTION:
      case SQTK_FUNCTION:
      {
        return 0x07;
      }
      case SQTK_COLUMN:
      case SQTK_AGG_COLUMN:
      case SQTK_SELECT:
      case SQTK_CAST:
      case SQTK_SELECT_COLUMN:
      case SQTK_VECTOR:
      {
        I64 aff = sqlite3ExprAffinity(pExpr);
        if (aff >= SQLITE_AFF_NUMERIC) {
          return 0x05;
        }
        if (aff == SQLITE_AFF_TEXT) {
          return 0x06;
        }
        return 0x07;
      }
      case SQTK_CASE:
      {
        I64 res = 0;
        I64 ii;
        CExprList *pList = pExpr->x.pList;
        //assert( ExprUseXList(pExpr) && pList!=0 );
        //assert( pList->nExpr > 0);
        for (ii = 1; ii < pList->nExpr; ii += 2) {
          res |= sqlite3ExprDataType(pList->a[ii].pExpr);
        }
        if (pList->nExpr%2) {
          res |= sqlite3ExprDataType(pList->a[pList->nExpr - 1].pExpr);
        }
        return res;
      }
      default:
      {
        return 0x01;
      }
    }  //End of switch(op)
  }  //End of while(pExpr)
  return 0x00;
}

//pExpr has TEXT affinity.  Return true if its value might be a number
//anyway.  This happens for the USING column of a FULL JOIN, which is
//coalesce(L.x, R.x) with the affinity of L.x, and for a column of a
//subquery, view, or CTE that returns such a value.
I32 sqlite3ExprTextMayBeNumeric(CExpr *pExpr)
{
  if (sqlite3ExprDataType(pExpr) & 0x01) {
    return 1;
  }
  pExpr = sqlite3ExprSkipCollate(pExpr);
  if (pExpr->op == SQTK_COLUMN) {
    //assert( ExprUseYTab(pExpr) && pExpr->y.pTab!=0 );
    // A rowid is numeric, so sqlite3ExprDataType() has already returned.
    if (pExpr->iColumn >= 0 &&
        (pExpr->y.pTab->aCol[pExpr->iColumn].colFlags & COLFLAG_NOTTEXT) != 0) {
      return 1;
    }
  }
  return 0;
}

//Set the collating sequence for expression pExpr to be the collating
//sequence named by pToken.   Return a pointer to a new Expr node that
//implements the COLLATE operator.
//If a memory allocation error occurs, that fact is recorded in pParse->db
//and the pExpr parameter is returned unchanged.
CExpr *sqlite3ExprAddCollateToken(CParse *pParse, CExpr *pExpr, CToken *pCollName, I32 dequote)
{
  if (pCollName->n > 0 && pParse->nErr == 0) {
    CExpr *pNew = sqlite3ExprAlloc(pParse->db,SQTK_COLLATE,pCollName,dequote);
    //assert( pExpr!=0 );
    if (pNew) {
      pNew->pLeft = pExpr;
      pNew->flags |= EP_Collate | EP_Skip;
      pNew->nHeight = pExpr->nHeight + 1;
      sqlite3ExprCheckHeight(pParse,pNew->nHeight);
      pExpr = pNew;
    }
  }
  return pExpr;
}

CExpr *sqlite3ExprAddCollateString(CParse *pParse, CExpr *pExpr, U8 *zC)
{
  CToken s;
  //assert( zC!=0 );
  sqlite3TokenInit(&s,zC);
  return sqlite3ExprAddCollateToken(pParse,pExpr,&s,0);
}

//Skip over any TK_COLLATE operators.
CExpr *sqlite3ExprSkipCollate(CExpr *pExpr)
{
  while (pExpr && (pExpr->flags & 8192) != 0) {
    //assert( pExpr->op==TK_COLLATE );
    pExpr = pExpr->pLeft;
  }
  return pExpr;
}

//Skip over any TK_COLLATE operators and/or any unlikely()
//or likelihood() or likely() functions at the root of an
//expression.
CExpr *sqlite3ExprSkipCollateAndLikely(CExpr *pExpr)
{
  while (pExpr && (pExpr->flags & (8192 | 524288)) != 0) {
    if ((pExpr->flags & 524288) != 0) {
      //assert( ExprUseXList(pExpr) );
      //assert( pExpr->x.pList->nExpr>0 );
      //assert( pExpr->op==TK_FUNCTION );
      pExpr = pExpr->x.pList->a[0].pExpr;
    } else if (pExpr->op == SQTK_COLLATE) {
      pExpr = pExpr->pLeft;
    } else {
      break;
    }
  }
  return pExpr;
}

//Return the collation sequence for the expression pExpr. If
//there is no defined collating sequence, return NULL.
//See also: sqlite3ExprNNCollSeq()
//The sqlite3ExprNNCollSeq() works the same exact that it returns the
//default collation if pExpr has no defined collation.
//The collating sequence might be determined by a COLLATE operator
//or by the presence of a column with a defined collating sequence.
//COLLATE operators take first precedence.  Left operands take
//precedence over right operands.
CCollSeq *sqlite3ExprCollSeq(CParse *pParse, CExpr *pExpr)
{
  Csqlite3 *db = pParse->db;
  CCollSeq *pColl = 0;
  CExpr *p = pExpr;
  while (p) {
    I64 op = p->op;
    if (op == SQTK_REGISTER) {
      op = p->op2;
    }
    if ((op == SQTK_AGG_COLUMN && p->y.pTab != 0) || op == SQTK_COLUMN || op == SQTK_TRIGGER) {
      I64 j;
      //assert( ExprUseYTab(p) );
      //assert( p->y.pTab!=0 );
      if ((j = p->iColumn) >= 0) {
        U8 *zColl = sqlite3ColumnColl(&p->y.pTab->aCol[j]);
        pColl = sqlite3FindCollSeq(db,db->enc,zColl,0);
      }
      break;
    }
    if (op == SQTK_CAST || op == SQTK_UPLUS) {
      p = p->pLeft;
      continue;
    }
    if (op == SQTK_VECTOR || (op == SQTK_FUNCTION && p->affExpr == SQLITE_AFF_DEFER)) {
      //assert( ExprUseXList(p) );
      p = p->x.pList->a[0].pExpr;
      continue;
    }
    if (op == SQTK_COLLATE) {
      //assert( !ExprHasProperty(p, EP_IntValue) );
      pColl = sqlite3GetCollSeq(pParse,db->enc,0,p->u.zToken);
      break;
    }
    if (p->flags & EP_Collate) {
      if (p->pLeft && (p->pLeft->flags & EP_Collate) != 0) {
        p = p->pLeft;
      } else {
        CExpr *pNext = p->pRight;
        // The Expr.x union is never used at the same time as Expr.pRight
        //assert( !ExprUseXList(p) || p->x.pList==0 || p->pRight==0 );
        if ((p->flags & 4096) == 0 && p->x.pList != 0 && !db->mallocFailed) {
          I64 i;
          for (i = 0; i < p->x.pList->nExpr; i++) {
            if ((p->x.pList->a[i].pExpr->flags & 512) != 0) {
              pNext = p->x.pList->a[i].pExpr;
              break;
            }
          }
        }
        p = pNext;
      }
    } else {
      break;
    }
  }
  if (sqlite3CheckCollSeq(pParse,pColl)) {
    pColl = 0;
  }
  return pColl;
}

//Return the collation sequence for the expression pExpr. If
//there is no defined collating sequence, return a pointer to the
//default collation sequence.
//See also: sqlite3ExprCollSeq()
//The sqlite3ExprCollSeq() routine works the same except that it
//returns NULL if there is no defined collation.
CCollSeq *sqlite3ExprNNCollSeq(CParse *pParse, CExpr *pExpr)
{
  CCollSeq *p = sqlite3ExprCollSeq(pParse,pExpr);
  if (p == 0) {
    p = pParse->db->pDfltColl;
  }
  //assert( p!=0 );
  return p;
}

//Return TRUE if the two expressions have equivalent collating sequences.
I32 sqlite3ExprCollSeqMatch(CParse *pParse, CExpr *pE1, CExpr *pE2)
{
  CCollSeq *pColl1 = sqlite3ExprNNCollSeq(pParse,pE1);
  CCollSeq *pColl2 = sqlite3ExprNNCollSeq(pParse,pE2);
  //assert( (pColl1==pColl2) ==
  //          (sqlite3_stricmp(pColl1->zName,pColl2->zName)==0) );
  return pColl1 == pColl2;
}

//pExpr is an operand of a comparison operator.  aff2 is the
//type affinity of the other operand.  This routine returns the
//type affinity that should be used for the comparison operator.
U8 sqlite3CompareAffinity(CExpr *pExpr, U8 aff2)
{
  I64 sq_t1;
  I64 aff1 = sqlite3ExprAffinity(pExpr);
  if (aff1 > SQLITE_AFF_NONE && aff2 > SQLITE_AFF_NONE) {
    // Both sides of the comparison are columns. If one has numeric
    //affinity, use that. Otherwise use no affinity.
    if (aff1 >= 67 || aff2 >= 67) {
      return SQLITE_AFF_NUMERIC;
    } else {
      return SQLITE_AFF_BLOB;
    }
  } else {
    // One side is a column, the other is not. Use the columns affinity.
    //assert( aff1<=SQLITE_AFF_NONE || aff2<=SQLITE_AFF_NONE );
    if (aff1 <= SQLITE_AFF_NONE) {
      sq_t1 = aff2;
    } else {
      sq_t1 = aff1;
    }
    return sq_t1 | SQLITE_AFF_NONE;
  }
}

//pExpr is a comparison operator.  Return the type affinity that should
//be applied to both operands prior to doing the comparison.
U8 comparisonAffinity(CExpr *pExpr)
{
  I64 aff;
  //assert( pExpr->op==TK_EQ || pExpr->op==TK_IN || pExpr->op==TK_LT ||
  //          pExpr->op==TK_GT || pExpr->op==TK_GE || pExpr->op==TK_LE ||
  //          pExpr->op==TK_NE || pExpr->op==TK_IS || pExpr->op==TK_ISNOT );
  //assert( pExpr->pLeft );
  //assert( !ExprUseXSelect(pExpr) );
  aff = sqlite3ExprAffinity(pExpr->pLeft);
  if (pExpr->pRight) {
    aff = sqlite3CompareAffinity(pExpr->pRight,aff);
  } else if (aff == 0) {
    aff = SQLITE_AFF_BLOB;
  }
  return aff;
}

//pExpr is a comparison expression, eg. '=', '<', IN(...) etc.
//idx_affinity is the affinity of an indexed column. Return true
//if the index with affinity idx_affinity may be used to implement
//the comparison in pExpr.
I32 sqlite3IndexAffinityOk(CExpr *pExpr, U8 idx_affinity)
{
  I64 aff = comparisonAffinity(pExpr);
  if (aff < SQLITE_AFF_TEXT) {
    return 1;
  }
  if (aff == SQLITE_AFF_TEXT) {
    return idx_affinity == SQLITE_AFF_TEXT;
  }
  return idx_affinity >= 67;
}

//Return the P5 value that should be used for a binary comparison
//opcode (OP_Eq, OP_Ge etc.) used to compare pExpr1 and pExpr2.
U8 binaryCompareP5(CExpr *pExpr1, CExpr *pExpr2, I32 jumpIfNull)
{
  I64 aff = sqlite3ExprAffinity(pExpr2);
  aff = sqlite3CompareAffinity(pExpr1,aff) | (jumpIfNull & 0xFF);
  return aff;
}

//Return a pointer to the collation sequence that should be used by
//a binary comparison operator comparing pLeft and pRight.
//If the left hand expression has a collating sequence type, then it is
//used. Otherwise the collation sequence for the right hand expression
//is used, or the default (BINARY) if neither expression has a collating
//type.
//Argument pRight (but not pLeft) may be a null pointer. In this case,
//it is not considered.
CCollSeq *sqlite3BinaryCompareCollSeq(CParse *pParse, CExpr *pLeft, CExpr *pRight)
{
  CCollSeq *pColl;
  //assert( pLeft );
  if (pLeft->flags & EP_Collate) {
    pColl = sqlite3ExprCollSeq(pParse,pLeft);
  } else if (pRight && (pRight->flags & EP_Collate) != 0) {
    pColl = sqlite3ExprCollSeq(pParse,pRight);
  } else {
    pColl = sqlite3ExprCollSeq(pParse,pLeft);
    if (!pColl) {
      pColl = sqlite3ExprCollSeq(pParse,pRight);
    }
  }
  return pColl;
}

// Expression p is a comparison operator.  Return a collation sequence
//appropriate for the comparison operator.
//This is normally just a wrapper around sqlite3BinaryCompareCollSeq().
//However, if the OP_Commuted flag is set, then the order of the operands
//is reversed in the sqlite3BinaryCompareCollSeq() call so that the
//correct collating sequence is found.
CCollSeq *sqlite3ExprCompareCollSeq(CParse *pParse, CExpr *p)
{
  if ((p->flags & 1024) != 0) {
    return sqlite3BinaryCompareCollSeq(pParse,p->pRight,p->pLeft);
  } else {
    return sqlite3BinaryCompareCollSeq(pParse,p->pLeft,p->pRight);
  }
}

//Generate code for a comparison operator.
I32 codeCompare(CParse *pParse, CExpr *pLeft, CExpr *pRight, I32 opcode, I32 in1, I32 in2, I32 dest,
    I32 jumpIfNull, I32 isCommuted)
{
  I64 p5;
  I64 addr;
  CCollSeq *p4;

  if (pParse->nErr) {
    return 0;
  }
  if (isCommuted) {
    p4 = sqlite3BinaryCompareCollSeq(pParse,pRight,pLeft);
  } else {
    p4 = sqlite3BinaryCompareCollSeq(pParse,pLeft,pRight);
  }
  p5 = binaryCompareP5(pLeft,pRight,jumpIfNull);
  addr = sqlite3VdbeAddOp4(pParse->pVdbe,opcode,in2,dest,in1,p4(U8 *),P4_COLLSEQ);
  sqlite3VdbeChangeP5(pParse->pVdbe,p5 & 0xFFFF);
  return addr;
}

//Return true if expression pExpr is a vector, or false otherwise.
//A vector is defined as any expression that results in two or more
//columns of result.  Every TK_VECTOR node is an vector because the
//parser will not generate a TK_VECTOR with fewer than two entries.
//But a TK_SELECT might be either a vector or a scalar. It is only
//considered a vector if it has two or more result columns.
I32 sqlite3ExprIsVector(CExpr *pExpr)
{
  return sqlite3ExprVectorSize(pExpr) > 1;
}

//If the expression passed as the only argument is of type TK_VECTOR
//return the number of expressions in the vector. Or, if the expression
//is a sub-select, return the number of columns in the sub-select. For
//any other type of expression, return 1.
I32 sqlite3ExprVectorSize(CExpr *pExpr)
{
  I64 op = pExpr->op;
  if (op == SQTK_REGISTER) {
    op = pExpr->op2;
  }
  if (op == SQTK_VECTOR) {
    //assert( ExprUseXList(pExpr) );
    return pExpr->x.pList->nExpr;
  } else if (op == SQTK_SELECT) {
    //assert( ExprUseXSelect(pExpr) );
    return pExpr->x.pSelect->pEList->nExpr;
  } else {
    return 1;
  }
}

//Return a pointer to a subexpression of pVector that is the i-th
//column of the vector (numbered starting with 0).  The caller must
//ensure that i is within range.
//If pVector is really a scalar (and "scalar" here includes subqueries
//that return a single column!) then return pVector unmodified.
//pVector retains ownership of the returned subexpression.
//If the vector is a (SELECT ...) then the expression returned is
//just the expression for the i-th term of the result set, and may
//not be ready for evaluation because the table cursor has not yet
//been positioned.
CExpr *sqlite3VectorFieldSubexpr(CExpr *pVector, I32 i)
{
  //assert( i<sqlite3ExprVectorSize(pVector) || pVector->op==TK_ERROR );
  if (sqlite3ExprIsVector(pVector)) {
    //assert( pVector->op2==0 || pVector->op==TK_REGISTER );
    if (pVector->op == SQTK_SELECT || pVector->op2 == 139) {
      // ^^^^^-- Due to checkin 0dbe70f24e
      //assert( ExprUseXSelect(pVector) );
      return pVector->x.pSelect->pEList->a[i].pExpr;
    } else {
      //assert( ExprUseXList(pVector) );
      return pVector->x.pList->a[i].pExpr;
    }
  }
  return pVector;
}

//Return an expression that has the collating sequence of the i-th
//column of vector pVector, for use with sqlite3BinaryCompareCollSeq()
//and sqlite3ExprCollSeq().  This is the same as the expression returned
//by sqlite3VectorFieldSubexpr() unless pVector is a (SELECT ...).  A
//column of a sub-select, like a scalar sub-select, has no collating
//sequence, so in that case pVector itself is returned.
CExpr *sqlite3VectorFieldCollExpr(CExpr *pVector, I32 i)
{
  if (pVector->op == SQTK_SELECT) {
    return pVector;
  }
  return sqlite3VectorFieldSubexpr(pVector,i);
}

//Compute and return a new Expr object which when passed to
//sqlite3ExprCode() will generate all necessary code to compute
//the iField-th column of the vector expression pVector.
//It is ok for pVector to be a scalar (as long as iField==0).
//In that case, this routine works like sqlite3ExprDup().
//The caller owns the returned Expr object and is responsible for
//ensuring that the returned value eventually gets freed.
//The caller retains ownership of pVector.  If pVector is a TK_SELECT,
//then the returned object will reference pVector and so pVector must remain
//valid for the life of the returned object.  If pVector is a TK_VECTOR
//or a scalar expression, then it can be deleted as soon as this routine
//returns.
//A trick to cause a TK_SELECT pVector to be deleted together with
//the returned Expr object is to attach the pVector to the pRight field
//of the returned TK_SELECT_COLUMN Expr object.
CExpr *sqlite3ExprForVectorField(CParse *pParse, CExpr *pVector, I32 iField, I32 nField)
{
  CExpr *pRet;
  if (pVector->op == SQTK_SELECT) {
    //assert( ExprUseXSelect(pVector) );
    // The TK_SELECT_COLUMN Expr node:

    //pLeft:           pVector containing TK_SELECT.  Not deleted.
    //pRight:          not used.  But recursively deleted.
    //iColumn:         Index of a column in pVector
    //iTable:          0 or the number of columns on the LHS of an assignment
    //pLeft->iTable:   First in an array of register holding result, or 0
    //                 if the result is not yet computed.

    //sqlite3ExprDelete() specifically skips the recursive delete of
    //pLeft on TK_SELECT_COLUMN nodes.  But pRight is followed, so pVector
    //can be attached to pRight to cause this node to take ownership of
    //pVector.  Typically there will be multiple TK_SELECT_COLUMN nodes
    //with the same pLeft pointer to the pVector, but only one of them
    //will own the pVector.
    pRet = sqlite3PExpr(pParse,SQTK_SELECT_COLUMN,0,0);
    if (pRet) {
      pRet->flags |= 131072;
      pRet->iTable = nField;
      pRet->iColumn = iField;
      pRet->pLeft = pVector;
    }
  } else {
    if (pVector->op == SQTK_VECTOR) {
      CExpr **ppVector;
      //assert( ExprUseXList(pVector) );
      ppVector = &pVector->x.pList->a[iField].pExpr;
      pVector = *ppVector;
      if (IN_RENAME_OBJECT) {
        // This must be a vector UPDATE inside a trigger
        *ppVector = 0;
        return pVector;
      }
    }
    pRet = sqlite3ExprDup(pParse->db,pVector,0);
  }
  return pRet;
}

//If expression pExpr is of type TK_SELECT, generate code to evaluate
//it. Return the register in which the result is stored (or, if the
//sub-select returns more than one column, the first in an array
//of registers in which the result is stored).
//If pExpr is not a TK_SELECT expression, return 0.
I32 exprCodeSubselect(CParse *pParse, CExpr *pExpr)
{
  I64 reg_ = 0;
  if (pExpr->op == SQTK_SELECT) {
    reg_ = sqlite3CodeSubselect(pParse,pExpr);
  }
  return reg_;
}

//Argument pVector points to a vector expression - either a TK_VECTOR
//or TK_SELECT that returns more than one column. This function returns
//the register number of a register that contains the value of
//element iField of the vector.
//If pVector is a TK_SELECT expression, then code for it must have
//already been generated using the exprCodeSubselect() routine. In this
//case parameter regSelect should be the first in an array of registers
//containing the results of the sub-select.
//If pVector is of type TK_VECTOR, then code for the requested field
//is generated. In this case (*pRegFree) may be set to the number of
//a temporary register to be freed by the caller before returning.
//Before returning, output parameter (*ppExpr) is set to point to the
//Expr object corresponding to element iElem of the vector.
I32 exprVectorRegister(CParse *pParse, CExpr *pVector, I32 iField, I32 regSelect, CExpr *pTmp,
    CExpr **ppExpr, I32 *pRegFree)
{
  I64 op = pVector->op;
  //assert( op==TK_VECTOR || op==TK_REGISTER || op==TK_SELECT || op==TK_ERROR );
  if (op == SQTK_REGISTER) {
    if (pVector->op2 == SQTK_SELECT) {
      // A sub-select that has already been coded into registers (e.g. the
      //LHS of a BETWEEN or the base expression of a CASE).  Handle it
      //in the same way as the TK_SELECT case below, so that the
      //collation sequence of the sub-select result expression is not
      //used.
      op = SQTK_SELECT;
      regSelect = pVector->iTable;
    } else {
      *ppExpr = sqlite3VectorFieldSubexpr(pVector,iField);
      return pVector->iTable + iField;
    }
  }
  if (op == SQTK_SELECT) {
    //assert( ExprUseXSelect(pVector) );
    // Use the temporary expression node to wrap expression iField of the
    //sub-select in a TK_SELECT_COLUMN node. This causes the caller to
    //use the affinity of the expression in any comparison, but not the
    //collation sequence.
    MemSet(pTmp,0,sizeof(CExpr));
    pTmp->op = SQTK_SELECT_COLUMN;
    pTmp->pLeft = pVector;
    pTmp->iColumn = iField;
    pTmp->iTable = pVector->x.pSelect->pEList->nExpr;
    *ppExpr = pTmp;
    return regSelect + iField;
  }
  if (op == SQTK_VECTOR) {
    //assert( ExprUseXList(pVector) );
    *ppExpr = pVector->x.pList->a[iField].pExpr;
    return sqlite3ExprCodeTemp(pParse,*ppExpr,pRegFree);
  }
  return 0;
}

//Expression pExpr is a comparison between two vector values. Compute
//the result of the comparison (1, 0, or NULL) and write that
//result into register dest.
//The caller must satisfy the following preconditions:
//   if pExpr->op==TK_IS:      op==TK_EQ and p5==SQLITE_NULLEQ
//   if pExpr->op==TK_ISNOT:   op==TK_NE and p5==SQLITE_NULLEQ
//   otherwise:                op==pExpr->op and p5==0
U0 codeVectorCompare(CParse *pParse, CExpr *pExpr, I32 dest, U8 op, U8 p5)
{
  CVdbe *v = pParse->pVdbe;
  CExpr *pLeft = pExpr->pLeft;
  CExpr *pRight = pExpr->pRight;
  I64 nLeft = sqlite3ExprVectorSize(pLeft);
  I64 i;
  I64 regLeft = 0;
  I64 regRight = 0;
  I64 opx = op;
  I64 addrCmp = 0;
  I64 addrDone = sqlite3VdbeMakeLabel(pParse);
  I64 isCommuted = (pExpr->flags & 1024) != 0;

  //assert( !ExprHasVVAProperty(pExpr,EP_Immutable) );
  if (pParse->nErr) {
    return;
  }
  if (nLeft != sqlite3ExprVectorSize(pRight)) {
    sqlite3ErrorMsg(pParse,"row value misused");
    return;
  }
  //assert( pExpr->op==TK_EQ || pExpr->op==TK_NE
  //       || pExpr->op==TK_IS || pExpr->op==TK_ISNOT
  //       || pExpr->op==TK_LT || pExpr->op==TK_GT
  //       || pExpr->op==TK_LE || pExpr->op==TK_GE
  //  );
  //assert( pExpr->op==op || (pExpr->op==TK_IS && op==TK_EQ)
  //            || (pExpr->op==TK_ISNOT && op==TK_NE) );
  //assert( p5==0 || pExpr->op!=op );
  //assert( p5==SQLITE_NULLEQ || pExpr->op==op );

  if (op == SQTK_LE) {
    opx = SQTK_LT;
  }
  if (op == SQTK_GE) {
    opx = SQTK_GT;
  }
  if (op == SQTK_NE) {
    opx = SQTK_EQ;
  }

  regLeft = exprCodeSubselect(pParse,pLeft);
  regRight = exprCodeSubselect(pParse,pRight);

  sqlite3VdbeAddOp2(v,OP_Integer,1,dest);
  for (i = 0; 1; i++) {
    I32 regFree1 = 0;
    I32 regFree2 = 0;
    CExpr *pL = 0;
    CExpr *pR = 0;
    CExpr tmp1;
    CExpr tmp2;
    I64 r1;
    I64 r2;
    //assert( i>=0 && i<nLeft );
    if (addrCmp) {
      sqlite3VdbeJumpHere(v,addrCmp);
    }
    r1 = exprVectorRegister(pParse,pLeft,i,regLeft,&tmp1,&pL,&regFree1);
    r2 = exprVectorRegister(pParse,pRight,i,regRight,&tmp2,&pR,&regFree2);
    addrCmp = sqlite3VdbeCurrentAddr(v);
    codeCompare(pParse,pL,pR,opx,r1,r2,addrDone,p5,isCommuted);
    sqlite3ReleaseTempReg(pParse,regFree1);
    sqlite3ReleaseTempReg(pParse,regFree2);
    if ((opx == SQTK_LT || opx == SQTK_GT) && i < nLeft - 1) {
      addrCmp = sqlite3VdbeAddOp0(v,OP_ElseEq);
    }
    if (p5 == SQLITE_NULLEQ) {
      sqlite3VdbeAddOp2(v,OP_Integer,0,dest);
    } else {
      sqlite3VdbeAddOp3(v,OP_ZeroOrNull,r1,dest,r2);
    }
    if (i == nLeft - 1) {
      break;
    }
    if (opx == SQTK_EQ) {
      sqlite3VdbeAddOp2(v,OP_NotNull,dest,addrDone);
    } else {
      //assert( op==TK_LT || op==TK_GT || op==TK_LE || op==TK_GE );
      sqlite3VdbeAddOp2(v,OP_Goto,0,addrDone);
      if (i == nLeft - 2) {
        opx = op;
      }
    }
  }
  sqlite3VdbeJumpHere(v,addrCmp);
  sqlite3VdbeResolveLabel(v,addrDone);
  if (op == SQTK_NE) {
    sqlite3VdbeAddOp2(v,OP_Not,dest,dest);
  }
}

//Check that argument nHeight is less than or equal to the maximum
//expression depth allowed. If it is not, leave an error message in
//pParse.
I32 sqlite3ExprCheckHeight(CParse *pParse, I32 nHeight)
{
  I64 rc = SQLITE_OK;
  I64 mxHeight = pParse->db->aLimit[SQLITE_LIMIT_EXPR_DEPTH];
  if (nHeight > mxHeight) {
    sqlite3ErrorMsg(pParse,"Expression tree is too large (maximum depth %d)",mxHeight);
    rc = SQLITE_ERROR;
  }
  return rc;
}

// The following three functions, heightOfExpr(), heightOfExprList()
//and heightOfSelect(), are used to determine the maximum height
//of any expression tree referenced by the structure passed as the
//first argument.
//If this maximum height is greater than the current value pointed
//to by pnHeight, the second parameter, then set *pnHeight to that
//value.
U0 heightOfExpr(CExpr *p, I32 *pnHeight)
{
  if (p) {
    if (p->nHeight > *pnHeight) {
      *pnHeight = p->nHeight;
    }
  }
}

U0 heightOfExprList(CExprList *p, I32 *pnHeight)
{
  if (p) {
    I64 i;
    for (i = 0; i < p->nExpr; i++) {
      heightOfExpr(p->a[i].pExpr,pnHeight);
    }
  }
}

U0 heightOfSelect(CSelect *pSelect, I32 *pnHeight)
{
  CSelect *p;
  for (p = pSelect; p; p = p->pPrior) {
    heightOfExpr(p->pWhere,pnHeight);
    heightOfExpr(p->pHaving,pnHeight);
    heightOfExpr(p->pLimit,pnHeight);
    heightOfExprList(p->pEList,pnHeight);
    heightOfExprList(p->pGroupBy,pnHeight);
    heightOfExprList(p->pOrderBy,pnHeight);
  }
}

//Set the Expr.nHeight variable in the structure passed as an
//argument. An expression with no children, Expr.pList or
//Expr.pSelect member has a height of 1. Any other expression
//has a height equal to the maximum height of any other
//referenced Expr plus one.
//Also propagate EP_Propagate flags up from Expr.x.pList to Expr.flags,
//if appropriate.
U0 exprSetHeight(CExpr *p)
{
  I64 sq_t1;
  I32 nHeight;
  if (p->pLeft) {
    sq_t1 = p->pLeft->nHeight;
  } else {
    sq_t1 = 0;
  }
  nHeight = sq_t1;
  if (p->pRight && p->pRight->nHeight > nHeight) {
    nHeight = p->pRight->nHeight;
  }
  if ((p->flags & 4096) != 0) {
    heightOfSelect(p->x.pSelect,&nHeight);
  } else if (p->x.pList) {
    heightOfExprList(p->x.pList,&nHeight);
    p->flags |= EP_Propagate & sqlite3ExprListFlags(p->x.pList);
  }
  p->nHeight = nHeight + 1;
}

//Set the Expr.nHeight variable using the exprSetHeight() function. If
//the height is greater than the maximum allowed expression depth,
//leave an error in pParse.
//Also propagate all EP_Propagate flags from the Expr.x.pList into
//Expr.flags.
U0 sqlite3ExprSetHeightAndFlags(CParse *pParse, CExpr *p)
{
  if (pParse->nErr) {
    return;
  }
  exprSetHeight(p);
  sqlite3ExprCheckHeight(pParse,p->nHeight);
}

//Return the maximum height of any expression tree referenced
//by the select statement passed as an argument.
I32 sqlite3SelectExprHeight(CSelect *p)
{
  I32 nHeight = 0;
  heightOfSelect(p,&nHeight);
  return nHeight;
}

//Set the error offset for an Expr node, if possible.
U0 sqlite3ExprSetErrorOffset(CExpr *pExpr, I32 iOfst)
{
  if (pExpr == 0) {
    return;
  }
  if ((pExpr->flags & (2 | 1)) != 0) {
    return;
  }
  pExpr->w.iOfst = iOfst;
}

//This routine is the core allocator for Expr nodes.
//Construct a new expression node and return a pointer to it.  Memory
//for this node and for the pToken argument is a single allocation
//obtained from sqlite3DbMalloc().  The calling function
//is responsible for making sure the node eventually gets freed.
//If dequote is true, then the token (if it exists) is dequoted.
//If dequote is false, no dequoting is performed.  The deQuote
//parameter is ignored if pToken is NULL or if the token does not
//appear to be quoted.  If the quotes were of the form "..." (double-quotes)
//then the EP_DblQuoted flag is set on the expression node.
//Special case (tag-20240227-a):  If op==TK_INTEGER and pToken points to
//a string that can be translated into a 32-bit integer, then the token is
//not stored in u.zToken.  Instead, the integer values is written
//into u.iValue and the EP_IntValue flag is set. No extra storage
//is allocated to hold the integer text and the dequote flag is ignored.
//See also tag-20240227-b.
CExpr *sqlite3ExprAlloc(Csqlite3 *db, I32 op, CToken *pToken, I32 dequote)
{
  I64 sq_t1;
  CExpr *pNew;
  I64 nExtra;
  if (pToken) {
    sq_t1 = (pToken->n + 1) & 0xFFFFFFFF;
  } else {
    sq_t1 = 0;
  }
  nExtra = SqI32(sq_t1);

  //assert( db!=0 );
  pNew = sqlite3DbMallocRawNN(db,sizeof(CExpr) + nExtra);
  if (pNew) {
    MemSet(pNew,0,sizeof(CExpr));
    pNew->op = op & 0xFF;
    pNew->iAgg = -1;
    if (nExtra) {
      //assert( pToken!=0 );
      pNew->u.zToken = (&pNew[1])(U8 *);
      //assert( pToken->z!=0 || pToken->n==0 );
      if (pToken->n) {
        MemCpy(pNew->u.zToken,pToken->z,pToken->n);
      }
      pNew->u.zToken[pToken->n] = 0;
      if (dequote && (sqlite3CtypeMap[pNew->u.zToken[0]] & 128)) {
        sqlite3DequoteExpr(pNew);
      }
    }
    pNew->nHeight = 1;
  }
  return pNew;
}

//Allocate a new expression node from a zero-terminated token that has
//already been dequoted.
CExpr *sqlite3Expr(Csqlite3 *db, I32 op, U8 *zToken)
{
  CToken x;
  x.z = zToken;
  x.n = sqlite3Strlen30(zToken);
  return sqlite3ExprAlloc(db,op,&x,0);
}

//Allocate an expression for a 32-bit signed integer literal.
CExpr *sqlite3ExprInt32(Csqlite3 *db, I32 iVal)
{
  I64 sq_t1;
  CExpr *pNew = sqlite3DbMallocRawNN(db,sizeof(CExpr));
  if (pNew) {
    MemSet(pNew,0,sizeof(CExpr));
    pNew->op = SQTK_INTEGER;
    pNew->iAgg = -1;
    if (iVal) {
      sq_t1 = EP_IsTrue;
    } else {
      sq_t1 = EP_IsFalse;
    }
    pNew->flags = EP_IntValue | EP_Leaf | sq_t1;
    pNew->u.iValue = iVal;
    pNew->nHeight = 1;
  }
  return pNew;
}

//Attach subtrees pLeft and pRight to the Expr node pRoot.
//If pRoot==NULL that means that a memory allocation error has occurred.
//In that case, delete the subtrees pLeft and pRight.
U0 sqlite3ExprAttachSubtrees(Csqlite3 *db, CExpr *pRoot, CExpr *pLeft, CExpr *pRight)
{
  if (pRoot == 0) {
    //assert( db->mallocFailed );
    sqlite3ExprDelete(db,pLeft);
    sqlite3ExprDelete(db,pRight);
  } else {
    //assert( ExprUseXList(pRoot) );
    //assert( pRoot->x.pSelect==0 );
    if (pRight) {
      pRoot->pRight = pRight;
      pRoot->flags |= EP_Propagate & pRight->flags;
      pRoot->nHeight = pRight->nHeight + 1;
    } else {
      pRoot->nHeight = 1;
    }
    if (pLeft) {
      pRoot->pLeft = pLeft;
      pRoot->flags |= EP_Propagate & pLeft->flags;
      if (pLeft->nHeight >= pRoot->nHeight) {
        pRoot->nHeight = pLeft->nHeight + 1;
      }
    }
  }
}

//Allocate an Expr node which joins as many as two subtrees.
//One or both of the subtrees can be NULL.  Return a pointer to the new
//Expr node.  Or, if an OOM error occurs, set pParse->db->mallocFailed,
//free the subtrees and return NULL.
CExpr *sqlite3PExpr(CParse *pParse, I32 op, CExpr *pLeft, CExpr *pRight)
{
  CExpr *p;
  p = sqlite3DbMallocRawNN(pParse->db,sizeof(CExpr));
  if (p) {
    MemSet(p,0,sizeof(CExpr));
    p->op = op & 0xff;
    p->iAgg = -1;
    sqlite3ExprAttachSubtrees(pParse->db,p,pLeft,pRight);
    sqlite3ExprCheckHeight(pParse,p->nHeight);
  } else {
    sqlite3ExprDelete(pParse->db,pLeft);
    sqlite3ExprDelete(pParse->db,pRight);
  }
  return p;
}

//Add pSelect to the Expr.x.pSelect field.  Or, if pExpr is NULL (due
//do a memory allocation failure) then delete the pSelect object.
U0 sqlite3PExprAddSelect(CParse *pParse, CExpr *pExpr, CSelect *pSelect)
{
  if (pExpr) {
    pExpr->x.pSelect = pSelect;
    pExpr->flags |= 4096 | 0x400000;
    sqlite3ExprSetHeightAndFlags(pParse,pExpr);
  } else {
    //assert( pParse->db->mallocFailed );
    sqlite3SelectDelete(pParse->db,pSelect);
  }
}

//Expression list pEList is a list of vector values. This function
//converts the contents of pEList to a VALUES(...) Select statement
//returning 1 row for each element of the list. For example, the
//expression list:
//  ( (1,2), (3,4) (5,6) )
//is translated to the equivalent of:
//  VALUES(1,2), (3,4), (5,6)
//Each of the vector values in pEList must contain exactly nElem terms.
//If a list element that is not a vector or does not contain nElem terms,
//an error message is left in pParse.
//This is used as part of processing IN(...) expressions with a list
//of vectors on the RHS. e.g. "... IN ((1,2), (3,4), (5,6))".
CSelect *sqlite3ExprListToValues(CParse *pParse, I32 nElem, CExprList *pEList)
{
  U8 *sq_t1;
  I64 ii;
  CSelect *pRet = 0;
  //assert( nElem>1 );
  for (ii = 0; ii < pEList->nExpr; ii++) {
    CSelect *pSel;
    CExpr *pExpr = pEList->a[ii].pExpr;
    I64 nExprElem;
    if (pExpr->op == SQTK_VECTOR) {
      //assert( ExprUseXList(pExpr) );
      nExprElem = pExpr->x.pList->nExpr;
    } else {
      nExprElem = 1;
    }
    if (nExprElem != nElem) {
      if (nExprElem > 1) {
        sq_t1 = "s";
      } else {
        sq_t1 = "";
      }
      sqlite3ErrorMsg(pParse,"IN(...) element has %d term%s - expected %d",nExprElem,sq_t1,nElem);
      break;
    }
    //assert( ExprUseXList(pExpr) );
    pSel = sqlite3SelectNew(pParse,pExpr->x.pList,0,0,0,0,0,SF_Values,0);
    pExpr->x.pList = 0;
    if (pSel) {
      if (pRet) {
        pSel->op = SQTK_ALL;
        pSel->pPrior = pRet;
      }
      pRet = pSel;
    }
  }

  if (pRet && pRet->pPrior) {
    pRet->selFlags |= SF_MultiValue;
  }
  sqlite3ExprListDelete(pParse->db,pEList);
  return pRet;
}

//Join two expressions using an AND operator.  If either expression is
//NULL, then just return the other expression.
//If one side or the other of the AND is known to be false, and neither side
//is part of an ON clause, then instead of returning an AND expression,
//just return a constant expression with a value of false.
CExpr *sqlite3ExprAnd(CParse *pParse, CExpr *pLeft, CExpr *pRight)
{
  Csqlite3 *db = pParse->db;
  if (pLeft == 0) {
    return pRight;
  } else if (pRight == 0) {
    return pLeft;
  } else {
    I64 f = pLeft->flags | pRight->flags;
    if ((f & (EP_OuterON | EP_InnerON | EP_IsFalse | EP_HasFunc)) == EP_IsFalse &&
        !IN_RENAME_OBJECT) {
      CExpr *p;
      sqlite3ExprDeferredDelete(pParse,pLeft);
      sqlite3ExprDeferredDelete(pParse,pRight);
      p = sqlite3ExprInt32(db,0);
      if (p) {
        p->op2 = 1;
      }
      return p;
    } else {
      return sqlite3PExpr(pParse,SQTK_AND,pLeft,pRight);
    }
  }
}

//Construct a new expression node for a function with multiple
//arguments.
CExpr *sqlite3ExprFunction(CParse *pParse, CExprList *pList, CToken *pToken, I32 eDistinct)
{
  CExpr *pNew;
  Csqlite3 *db = pParse->db;
  //assert( pToken );
  if (pList && pList->nExpr > pParse->db->aLimit[SQLITE_LIMIT_FUNCTION_ARG] && !pParse->nested) {
    sqlite3ErrorMsg(pParse,"too many arguments on function %T",pToken);
  }
  pNew = sqlite3ExprAlloc(db,SQTK_FUNCTION,pToken,1);
  if (pNew == 0) {
    sqlite3ExprListDelete(db,pList);  //Avoid memory leak when malloc fails
    return 0;
  }
  //assert( !ExprHasProperty(pNew, EP_InnerON|EP_OuterON) );
  pNew->w.iOfst = SqI32(pToken->z - pParse->zTail);
  pNew->x.pList = pList;
  pNew->flags |= 8;
  //assert( ExprUseXList(pNew) );
  sqlite3ExprSetHeightAndFlags(pParse,pNew);
  if (eDistinct == SF_Distinct) {
    pNew->flags |= 4;
  }

  // SQLITE_ENABLE_SANDBOX_FUNCTION
  return pNew;
}

//Report an error when attempting to use an ORDER BY clause within
//the arguments of a non-aggregate function.
U0 sqlite3ExprOrderByAggregateError(CParse *pParse, CExpr *p)
{
  sqlite3ErrorMsg(pParse,"ORDER BY may not be used with non-aggregate %#T()",p);
}

//Attach an ORDER BY clause to a function call.
//    functionname( arguments ORDER BY sortlist )
//    \_____________________/          \______/
//            pExpr                    pOrderBy
//The ORDER BY clause is inserted into a new Expr node of type TK_ORDER
//and added to the Expr.pLeft field of the parent TK_FUNCTION node.
U0 sqlite3ExprAddFunctionOrderBy(CParse *pParse, CExpr *pExpr, CExprList *pOrderBy)
{
  CExpr *pOB;
  Csqlite3 *db = pParse->db;
  if (pOrderBy == 0) {
    //assert( db->mallocFailed );
    return;
  }
  if (pExpr == 0) {
    //assert( db->mallocFailed );
    sqlite3ExprListDelete(db,pOrderBy);
    return;
  }
  //assert( pExpr->op==TK_FUNCTION );
  //assert( pExpr->pLeft==0 );
  //assert( ExprUseXList(pExpr) );
  if (pExpr->x.pList == 0 || pExpr->x.pList->nExpr == 0) {
    // Ignore ORDER BY on zero-argument aggregates
    sqlite3ParserAddCleanup(pParse,sq_fn_sqlite3ExprListDeleteGeneric,pOrderBy);
    return;
  }
  if ((pExpr->flags & 0x1000000) != 0 && pExpr->y.pWin->eFrmType != 167) {
    sqlite3ExprOrderByAggregateError(pParse,pExpr);
    sqlite3ExprListDelete(db,pOrderBy);
    return;
  }
  if (pOrderBy->nExpr > db->aLimit[SQLITE_LIMIT_COLUMN]) {
    sqlite3ErrorMsg(pParse,"too many terms in ORDER BY clause");
    sqlite3ExprListDelete(db,pOrderBy);
    return;
  }

  pOB = sqlite3ExprAlloc(db,SQTK_ORDER,0,0);
  if (pOB == 0) {
    sqlite3ExprListDelete(db,pOrderBy);
    return;
  }
  pOB->x.pList = pOrderBy;
  //assert( ExprUseXList(pOB) );
  pExpr->pLeft = pOB;
  pOB->flags |= 131072;
}

//Check to see if a function is usable according to current access
//rules:
//   SQLITE_FUNC_DIRECT    -     Only usable from top-level SQL
//   SQLITE_FUNC_UNSAFE    -     Usable if TRUSTED_SCHEMA or from
//                               top-level SQL
//If the function is not usable, create an error.
U0 sqlite3ExprFunctionUsable(CParse *pParse, CExpr *pExpr, CFuncDef *pDef)
{
  //assert( !IN_RENAME_OBJECT );
  //assert( (pDef->funcFlags & (SQLITE_FUNC_DIRECT|SQLITE_FUNC_UNSAFE))!=0 );
  if ((pExpr->flags & 0x40000000) != 0 || (pParse->prepFlags & SQLITE_PREPARE_FROM_DDL)) {
    if ((pDef->funcFlags & SQLITE_FUNC_DIRECT) != 0 ||
        (pParse->db->flags & SQLITE_TrustedSchema) == 0) {
      // Functions prohibited in triggers and views if:
      //    (1) tagged with SQLITE_DIRECTONLY
      //    (2) not tagged with SQLITE_INNOCUOUS (which means it
      //        is tagged with SQLITE_FUNC_UNSAFE) and
      //        SQLITE_DBCONFIG_TRUSTED_SCHEMA is off (meaning
      //        that the schema is possibly tainted).
      sqlite3ErrorMsg(pParse,"unsafe use of %#T()",pExpr);
    }
  }
}

//Assign a variable number to an expression that encodes a wildcard
//in the original SQL statement.
//Wildcards consisting of a single "?" are assigned the next sequential
//variable number.
//Wildcards of the form "?nnn" are assigned the number "nnn".  We make
//sure "nnn" is not too big to avoid a denial of service attack when
//the SQL statement comes from an external source.
//Wildcards of the form ":aaa", "@aaa", or "$$aaa" are assigned the same number
//as the previous instance of the same wildcard.  Or if this is the first
//instance of the wildcard, the next sequential variable number is
//assigned.
U0 sqlite3ExprAssignVarNumber(CParse *pParse, CExpr *pExpr, U32 n)
{
  Csqlite3 *db = pParse->db;
  U8 *z;
  I64 x;

  if (pExpr == 0) {
    return;
  }
  //assert( !ExprHasProperty(pExpr, EP_IntValue|EP_Reduced|EP_TokenOnly) );
  z = pExpr->u.zToken;
  //assert( z!=0 );
  //assert( z[0]!=0 );
  //assert( n==(u32)sqlite3Strlen30(z) );
  if (z[1] == 0) {
    // Wildcard of the form "?".  Assign the next variable number
    //assert( z[0]=='?' );
    x = SqI16(++pParse->nVar);
  } else {
    I64 doAdd = 0;
    if (z[0] == '?') {
      // Wildcard of the form "?nnn".  Convert "nnn" to an integer and
      //use it as the variable number
      I64 i;
      I64 bOk;
      if (n == 2) {
        //OPTIMIZATION-IF-TRUE
        i = z[1] - '0';  //The common case of ?N for a single digit N
        bOk = 1;
      } else {
        bOk = 0 == sqlite3Atoi64(&z[1],&i,SqI32((n - 1) & 0xFFFFFFFF),SQLITE_UTF8);
      }
      if (bOk == 0 || i < 1 || i > db->aLimit[SQLITE_LIMIT_VARIABLE_NUMBER]) {
        sqlite3ErrorMsg(pParse,"variable number must be between ?1 and ?%d",
            db->aLimit[SQLITE_LIMIT_VARIABLE_NUMBER]);
        sqlite3RecordErrorOffsetOfExpr(pParse->db,pExpr);
        return;
      }
      x = SqI16(i);
      if (x > pParse->nVar) {
        pParse->nVar = x;
        doAdd = 1;
      } else if (x < SQLITE_VNBMC*64) {
        doAdd = (pParse->aVnbmc[x >> 6] & (1 << (x & 63))) == 0;
      } else if (sqlite3VListNumToName(pParse->pVList,x) == 0) {
        doAdd = 1;
      }
    } else {
      // Wildcards like ":aaa", "$$aaa" or "@aaa".  Reuse the same variable
      //number as the prior appearance of the same name, or if the name
      //has never appeared before, reuse the same variable number
      x = SqI16(sqlite3VListNameToNum(pParse->pVList,z,SqI32(n)));
      if (x == 0) {
        x = SqI16(++pParse->nVar);
        doAdd = 1;
      }
    }
    if (doAdd) {
      pParse->pVList = sqlite3VListAdd(db,pParse->pVList,z,SqI32(n),x);
      if (pParse->pVList != 0 && x < SQLITE_VNBMC*64) {
        pParse->aVnbmc[x >> 6] |= 1 << (x & 63);
      }
    }
  }
  pExpr->iColumn = x;
  if (x > db->aLimit[SQLITE_LIMIT_VARIABLE_NUMBER]) {
    sqlite3ErrorMsg(pParse,"too many SQL variables");
    sqlite3RecordErrorOffsetOfExpr(pParse->db,pExpr);
  }
}

//Recursively delete an expression tree.
U0 sqlite3ExprDeleteNN(Csqlite3 *db, CExpr *p)
{
  //assert( p!=0 );
  //assert( db!=0 );
exprDeleteRestart:
  //assert( !ExprUseUValue(p) || p->u.iValue>=0 );
  //assert( !ExprUseYWin(p) || !ExprUseYSub(p) );
  //assert( !ExprUseYWin(p) || p->y.pWin!=0 || db->mallocFailed );
  //assert( p->op!=TK_FUNCTION || !ExprUseYSub(p) );

  if (!((p->flags & (65536 | 0x800000)) != 0)) {
    // The Expr.x union is never used at the same time as Expr.pRight
    //assert( (ExprUseXList(p) && p->x.pList==0) || p->pRight==0 );
    if (p->pRight) {
      //assert( !ExprHasProperty(p, EP_WinFunc) );
      sqlite3ExprDeleteNN(db,p->pRight);
    } else if ((p->flags & 4096) != 0) {
      //assert( !ExprHasProperty(p, EP_WinFunc) );
      sqlite3SelectDelete(db,p->x.pSelect);
    } else {
      sqlite3ExprListDelete(db,p->x.pList);
      if ((p->flags & 0x1000000) != 0) {
        sqlite3WindowDelete(db,p->y.pWin);
      }
    }
    if (p->pLeft && p->op != SQTK_SELECT_COLUMN) {
      CExpr *pLeft = p->pLeft;
      if (!((p->flags & 0x8000000) != 0) && !((pLeft->flags & 0x8000000) != 0)) {
        // Avoid unnecessary recursion on unary operators
        sqlite3DbNNFreeNN(db,p);
        p = pLeft;
        goto exprDeleteRestart;
      } else {
        sqlite3ExprDeleteNN(db,pLeft);
      }
    }
  }
  if (!((p->flags & 0x8000000) != 0)) {
    sqlite3DbNNFreeNN(db,p);
  }
}

U0 sqlite3ExprDelete(Csqlite3 *db, CExpr *p)
{
  if (p) {
    sqlite3ExprDeleteNN(db,p);
  }
}

U0 sqlite3ExprDeleteGeneric(Csqlite3 *db, U8 *p)
{
  if (p) {
    sqlite3ExprDeleteNN(db,p(CExpr *));
  }
}

//Clear both elements of an OnOrUsing object
U0 sqlite3ClearOnOrUsing(Csqlite3 *db, COnOrUsing *p)
{
  if (p == 0) {
    // Nothing to clear
  } else if (p->pOn) {
    sqlite3ExprDeleteNN(db,p->pOn);
  } else if (p->pUsing) {
    sqlite3IdListDelete(db,p->pUsing);
  }
}

//Arrange to cause pExpr to be deleted when the pParse is deleted.
//This is similar to sqlite3ExprDelete() except that the delete is
//deferred until the pParse is deleted.
//The pExpr might be deleted immediately on an OOM error.
//Return 0 if the delete was successfully deferred.  Return non-zero
//if the delete happened immediately because of an OOM.
I32 sqlite3ExprDeferredDelete(CParse *pParse, CExpr *pExpr)
{
  return 0 == sqlite3ParserAddCleanup(pParse,&sqlite3ExprDeleteGeneric,pExpr);
}

// Invoke sqlite3RenameExprUnmap() and sqlite3ExprDelete() on the
//expression.
U0 sqlite3ExprUnmapAndDelete(CParse *pParse, CExpr *p)
{
  if (p) {
    if (IN_RENAME_OBJECT) {
      sqlite3RenameExprUnmap(pParse,p);
    }
    sqlite3ExprDeleteNN(pParse->db,p);
  }
}

//Return the number of bytes allocated for the expression structure
//passed as the first argument. This is always one of EXPR_FULLSIZE,
//EXPR_REDUCEDSIZE or EXPR_TOKENONLYSIZE.
I32 exprStructSize(CExpr *p)
{
  if ((p->flags & 65536) != 0) {
    return offset(CExpr.pLeft);
  }
  if ((p->flags & 16384) != 0) {
    return offset(CExpr.iTable);
  }
  return sizeof(CExpr);
}

//The dupedExpr*Size() routines each return the number of bytes required
//to store a copy of an expression or expression tree.  They differ in
//how much of the tree is measured.
//    dupedExprStructSize()     Size of only the Expr structure
//    dupedExprNodeSize()       Size of Expr + space for token
//    dupedExprSize()           Expr + token + subtree components
//*************************************************************************
//The dupedExprStructSize() function returns two values OR-ed together:
//(1) the space required for a copy of the Expr structure only and
//(2) the EP_xxx flags that indicate what the structure size should be.
//The return values is always one of:
//     EXPR_FULLSIZE
//     EXPR_REDUCEDSIZE   | EP_Reduced
//     EXPR_TOKENONLYSIZE | EP_TokenOnly
//The size of the structure can be found by masking the return value
//of this routine with 0xfff.  The flags can be found by masking the
//return value with EP_Reduced|EP_TokenOnly.
//Note that with flags==EXPRDUP_REDUCE, this routines works on full-size
//(unreduced) Expr objects as they or originally constructed by the parser.
//During expression analysis, extra information is computed and moved into
//later parts of the Expr object and that extra information might get chopped
//off if the expression is reduced.  Note also that it does not work to
//make an EXPRDUP_REDUCE copy of a reduced expression.  It is only legal
//to reduce a pristine expression tree from the parser.  The implementation
//of dupedExprStructSize() contain multiple assert() statements that attempt
//to enforce this constraint.
I32 dupedExprStructSize(CExpr *p, I32 flags)
{
  I64 nSize;
  //assert( flags==EXPRDUP_REDUCE || flags==0 );  //Only one flag value allowed
  //assert( EXPR_FULLSIZE<=0xfff );
  //assert( (0xfff & (EP_Reduced|EP_TokenOnly))==0 );
  if (0 == flags || (p->flags & 131072) != 0) {
    nSize = sizeof(CExpr);
    //assert( !ExprHasProperty(p, EP_TokenOnly|EP_Reduced) );
    //assert( !ExprHasProperty(p, EP_OuterON) );
    //assert( !ExprHasVVAProperty(p, EP_NoReduce) );
  } else if (p->pLeft || p->x.pList) {
    nSize = offset(CExpr.iTable) | EP_Reduced;
  } else {
    //assert( p->pRight==0 );
    nSize = offset(CExpr.pLeft) | EP_TokenOnly;
  }
  return nSize;
}

//This function returns the space in bytes required to store the copy
//of the Expr structure and a copy of the Expr.u.zToken string (if that
//string is defined.)
I32 dupedExprNodeSize(CExpr *p, I32 flags)
{
  I64 nByte = dupedExprStructSize(p,flags) & 0xfff;
  if (!((p->flags & 2048) != 0) && p->u.zToken) {
    nByte = SqI32(nByte + ((SqStrLen(p->u.zToken) & 0x3FFFFFFF) + 1));
  }
  return (nByte + 7) & -8;
}

//Return the number of bytes required to create a duplicate of the
//expression passed as the first argument.
//The value returned includes space to create a copy of the Expr struct
//itself and the buffer referred to by Expr.u.zToken, if any.
//The return value includes space to duplicate all Expr nodes in the
//tree formed by Expr.pLeft and Expr.pRight, but not any other
//substructure such as Expr.x.pList, Expr.x.pSelect, and Expr.y.pWin.
U64 dupedExprSize(CExpr *p)
{
  U64 nByte;
  //assert( p!=0 );
  nByte = dupedExprNodeSize(p,EXPRDUP_REDUCE);
  if (p->pLeft) {
    nByte += dupedExprSize(p->pLeft);
  }
  if (p->pRight) {
    nByte += dupedExprSize(p->pRight);
  }
  //assert( nByte==ROUND8(nByte) );
  return nByte;
}

//This function is similar to sqlite3ExprDup(), except that if pEdupBuf
//is not NULL then it points to memory that can be used to store a copy
//of the input Expr p together with its p->u.zToken (if any).  pEdupBuf
//is updated with the new buffer tail prior to returning.
CExpr *exprDup(Csqlite3 *db, CExpr *p, I32 dupFlags, CEdupBuf *pEdupBuf)
{
  I64 sq_t1;
  CExpr *pNew;  //Value to return
  CEdupBuf sEdupBuf;  //Memory space from which to build Expr object
  I64 staticFlag;  //EP_Static if space not obtained from malloc
  I64 nToken = -1;  //Space needed for p->u.zToken.  -1 means unknown

  //assert( db!=0 );
  //assert( p );
  //assert( dupFlags==0 || dupFlags==EXPRDUP_REDUCE );
  //assert( pEdupBuf==0 || dupFlags==EXPRDUP_REDUCE );

  // Figure out where to write the new Expr structure.
  if (pEdupBuf) {
    sEdupBuf.zAlloc = pEdupBuf->zAlloc;

    staticFlag = EP_Static;
    //assert( sEdupBuf.zAlloc!=0 );
    //assert( dupFlags==EXPRDUP_REDUCE );
  } else {
    U64 nAlloc;
    if (dupFlags) {
      nAlloc = dupedExprSize(p);
    } else if (!((p->flags & 2048) != 0) && p->u.zToken) {
      nToken = (SqStrLen(p->u.zToken) & 0x3FFFFFFF) + 1;
      nAlloc = (sizeof(CExpr) + nToken + 7) & 0xFFFFFFFFFFFFFFF8;
    } else {
      nToken = 0;
      nAlloc = (sizeof(CExpr) + 7) & 0xFFFFFFFFFFFFFFF8;
    }
    //assert( nAlloc==ROUND8(nAlloc) );
    sEdupBuf.zAlloc = sqlite3DbMallocRawNN(db,nAlloc);

    staticFlag = 0;
  }
  pNew = sEdupBuf.zAlloc(CExpr *);
  //assert( EIGHT_BYTE_ALIGNMENT(pNew) );

  if (pNew) {
    // Set nNewSize to the size allocated for the structure pointed to
    //by pNew. This is either EXPR_FULLSIZE, EXPR_REDUCEDSIZE or
    //EXPR_TOKENONLYSIZE. nToken is set to the number of bytes consumed
    //by the copy of the p->u.zToken string (if any).
    I64 nStructSize = dupedExprStructSize(p,dupFlags) & 0xFFFFFFFF;
    I64 nNewSize = nStructSize & 0xfff;
    if (nToken < 0) {
      if (!((p->flags & 2048) != 0) && p->u.zToken) {
        nToken = sqlite3Strlen30(p->u.zToken) + 1;
      } else {
        nToken = 0;
      }
    }
    if (dupFlags) {
      //assert( (int)(sEdupBuf.zEnd - sEdupBuf.zAlloc) >= nNewSize+nToken );
      //assert( ExprHasProperty(p, EP_Reduced)==0 );
      MemCpy(sEdupBuf.zAlloc,p,nNewSize);
    } else {
      I64 nSize = exprStructSize(p) & 0xFFFFFFFF;
      //assert( (int)(sEdupBuf.zEnd - sEdupBuf.zAlloc) >=
      //                                                   (int)EXPR_FULLSIZE+nToken );
      MemCpy(sEdupBuf.zAlloc,p,nSize);
      if (nSize < sizeof(CExpr)) {
        MemSet(&sEdupBuf.zAlloc[nSize],0,sizeof(CExpr) - nSize);
      }
      nNewSize = sizeof(CExpr);
    }

    // Set the EP_Reduced, EP_TokenOnly, and EP_Static flags appropriately.
    pNew->flags &= ~(EP_Reduced | EP_TokenOnly | EP_Static);
    pNew->flags |= nStructSize & (EP_Reduced | EP_TokenOnly);
    pNew->flags |= staticFlag;
    if (dupFlags) {
    }

    // Copy the p->u.zToken string, if any.
    //assert( nToken>=0 );
    if (nToken > 0) {
      U8 *zToken = pNew->u.zToken = &sEdupBuf.zAlloc[nNewSize];
      MemCpy(zToken,p->u.zToken,nToken);
      nNewSize += nToken;
    }
    sEdupBuf.zAlloc += (nNewSize + 7) & -8;

    if (((p->flags | pNew->flags) & (EP_TokenOnly | EP_Leaf)) == 0) {
      // Fill in the pNew->x.pSelect or pNew->x.pList member.
      if ((p->flags & 4096) != 0) {
        pNew->x.pSelect = sqlite3SelectDup(db,p->x.pSelect,dupFlags);
      } else {
        if (p->op != SQTK_ORDER) {
          sq_t1 = dupFlags;
        } else {
          sq_t1 = 0;
        }
        pNew->x.pList = sqlite3ExprListDup(db,p->x.pList,sq_t1);
      }

      if ((p->flags & 0x1000000) != 0) {
        pNew->y.pWin = sqlite3WindowDup(db,pNew,p->y.pWin);
        //assert( ExprHasProperty(pNew, EP_WinFunc) );
      }
      // SQLITE_OMIT_WINDOWFUNC

      // Fill in pNew->pLeft and pNew->pRight.
      if (dupFlags) {
        if (p->op == SQTK_SELECT_COLUMN) {
          pNew->pLeft = p->pLeft;
          //assert( p->pRight==0
          //               || p->pRight==p->pLeft
          //               || ExprHasProperty(p->pLeft, EP_Subquery) );
        } else if (p->pLeft) {
          pNew->pLeft = exprDup(db,p->pLeft,EXPRDUP_REDUCE,&sEdupBuf);
        } else {
          pNew->pLeft = 0;
        }
        if (p->pRight) {
          pNew->pRight = exprDup(db,p->pRight,EXPRDUP_REDUCE,&sEdupBuf);
        } else {
          pNew->pRight = 0;
        }
      } else {
        if (p->op == SQTK_SELECT_COLUMN) {
          pNew->pLeft = p->pLeft;
          //assert( p->pRight==0
          //               || p->pRight==p->pLeft
          //               || ExprHasProperty(p->pLeft, EP_Subquery) );
        } else {
          pNew->pLeft = sqlite3ExprDup(db,p->pLeft,0);
        }
        pNew->pRight = sqlite3ExprDup(db,p->pRight,0);
      }
    }
  }
  if (pEdupBuf) {
    MemCpy(pEdupBuf,&sEdupBuf,sizeof(CEdupBuf));
  }
  //assert( sEdupBuf.zAlloc <= sEdupBuf.zEnd );
  return pNew;
}

//Create and return a deep copy of the object passed as the second
//argument. If an OOM condition is encountered, NULL is returned
//and the db->mallocFailed flag set.
CWith *sqlite3WithDup(Csqlite3 *db, CWith *p)
{
  CWith *pRet = 0;
  if (p) {
    I64 nByte = offset(CWith.a) + p->nCte*sizeof(CCte);
    pRet = sqlite3DbMallocZero(db,nByte);
    if (pRet) {
      I64 i;
      pRet->nCte = p->nCte;
      for (i = 0; i < p->nCte; i++) {
        pRet->a[i].pSelect = sqlite3SelectDup(db,p->a[i].pSelect,0);
        pRet->a[i].pCols = sqlite3ExprListDup(db,p->a[i].pCols,0);
        pRet->a[i].zName = sqlite3DbStrDup(db,p->a[i].zName);
        pRet->a[i].eM10d = p->a[i].eM10d;
      }
    }
  }
  return pRet;
}

//The gatherSelectWindows() procedure and its helper routine
//gatherSelectWindowsCallback() are used to scan all the expressions
//an a newly duplicated SELECT statement and gather all of the Window
//objects found there, assembling them onto the linked list at Select->pWin.
I32 gatherSelectWindowsCallback(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_FUNCTION && (pExpr->flags & 0x1000000) != 0) {
    CSelect *pSelect = pWalker->u.pSelect;
    CWindow *pWin = pExpr->y.pWin;
    //assert( pWin );
    //assert( IsWindowFunc(pExpr) );
    //assert( pWin->ppThis==0 );
    sqlite3WindowLink(pSelect,pWin);
  }
  return WRC_Continue;
}

I32 gatherSelectWindowsSelectCallback(CWalker *pWalker, CSelect *p)
{
  if (p == pWalker->u.pSelect) {
    return WRC_Continue;
  }
  return WRC_Prune;
}

U0 gatherSelectWindows(CSelect *p)
{
  CWalker w;
  w.xExprCallback = &gatherSelectWindowsCallback;
  w.xSelectCallback = &gatherSelectWindowsSelectCallback;
  w.xSelectCallback2 = 0;
  w.pParse = 0;
  w.u.pSelect = p;
  sqlite3WalkSelect(&w,p);
}

//The following group of routines make deep copies of expressions,
//expression lists, ID lists, and select statements.  The copies can
//be deleted (by being passed to their respective ...Delete() routines)
//without effecting the originals.
//The expression list, ID, and source lists return by sqlite3ExprListDup(),
//sqlite3IdListDup(), and sqlite3SrcListDup() can not be further expanded
//by subsequent calls to sqlite*ListAppend() routines.
//Any tables that the SrcList might point to are not duplicated.
//The flags parameter contains a combination of the EXPRDUP_XXX flags.
//If the EXPRDUP_REDUCE flag is set, then the structure returned is a
//truncated version of the usual Expr structure that will be stored as
//part of the in-memory representation of the database schema.
CExpr *sqlite3ExprDup(Csqlite3 *db, CExpr *p, I32 flags)
{
  //assert( flags==0 || flags==EXPRDUP_REDUCE );
  if (p) {
    return exprDup(db,p,flags,0);
  }
  return 0;
}

CExprList *sqlite3ExprListDup(Csqlite3 *db, CExprList *p, I32 flags)
{
  CExprList *pNew;
  CExprList_item *pItem;
  CExprList_item *pOldItem;
  I64 i;
  CExpr *pPriorSelectColOld = 0;
  CExpr *pPriorSelectColNew = 0;
  //assert( db!=0 );
  if (p == 0) {
    return 0;
  }
  pNew = sqlite3DbMallocRawNN(db,sqlite3DbMallocSize(db,p));
  if (pNew == 0) {
    return 0;
  }
  pNew->nExpr = p->nExpr;
  pNew->nAlloc = p->nAlloc;
  pItem = pNew->a;
  pOldItem = p->a;
  for (i = 0; i < p->nExpr; i++,pItem++,pOldItem++) {
    CExpr *pOldExpr = pOldItem->pExpr;
    CExpr *pNewExpr;
    pItem->pExpr = sqlite3ExprDup(db,pOldExpr,flags);
    if (pOldExpr && pOldExpr->op == SQTK_SELECT_COLUMN && (pNewExpr = pItem->pExpr) != 0) {
      if (pNewExpr->pRight) {
        pPriorSelectColOld = pOldExpr->pRight;
        pPriorSelectColNew = pNewExpr->pRight;
        pNewExpr->pLeft = pNewExpr->pRight;
      } else {
        if (pOldExpr->pLeft != pPriorSelectColOld) {
          pPriorSelectColOld = pOldExpr->pLeft;
          pPriorSelectColNew = sqlite3ExprDup(db,pPriorSelectColOld,flags);
          pNewExpr->pRight = pPriorSelectColNew;
        }
        pNewExpr->pLeft = pPriorSelectColNew;
      }
    }
    pItem->zEName = sqlite3DbStrDup(db,pOldItem->zEName);
    MemCpy(&pItem->fg,&pOldItem->fg,sizeof(CExprList_item_u));
    MemCpy(&pItem->u,&pOldItem->u,sizeof(CExprList_item_u_));
  }
  return pNew;
}

CSrcList *sqlite3SrcListDup(Csqlite3 *db, CSrcList *p, I32 flags)
{
  CSrcList *pNew;
  I64 i;
  //assert( db!=0 );
  if (p == 0) {
    return 0;
  }
  pNew = sqlite3DbMallocRawNN(db,offset(CSrcList.a) + p->nSrc*sizeof(CSrcItem));
  if (pNew == 0) {
    return 0;
  }
  pNew->nAlloc = p->nSrc;
  pNew->nSrc = SqI32(pNew->nAlloc);
  for (i = 0; i < p->nSrc; i++) {
    CSrcItem *pNewItem = &pNew->a[i];
    CSrcItem *pOldItem = &p->a[i];
    CTable *pTab;
    MemCpy(&pNewItem->fg,&pOldItem->fg,sizeof(CSrcItem_u));
    if (pOldItem->fg.isSubquery) {
      CSubquery *pNewSubq = sqlite3DbMallocRaw(db,sizeof(CSubquery));
      if (pNewSubq == 0) {
        //assert( db->mallocFailed );
        pNewItem->fg.isSubquery = 0;
      } else {
        MemCpy(pNewSubq,pOldItem->u4.pSubq,sizeof(CSubquery));
        pNewSubq->pSelect = sqlite3SelectDup(db,pNewSubq->pSelect,flags);
        if (pNewSubq->pSelect == 0) {
          sqlite3DbFree(db,pNewSubq);
          pNewSubq = 0;
          pNewItem->fg.isSubquery = 0;
        }
      }
      pNewItem->u4.pSubq = pNewSubq;
    } else if (pOldItem->fg.fixedSchema) {
      pNewItem->u4.pSchema = pOldItem->u4.pSchema;
    } else {
      pNewItem->u4.zDatabase = sqlite3DbStrDup(db,pOldItem->u4.zDatabase);
    }
    pNewItem->zName = sqlite3DbStrDup(db,pOldItem->zName);
    pNewItem->zAlias = sqlite3DbStrDup(db,pOldItem->zAlias);
    pNewItem->iCursor = pOldItem->iCursor;
    if (pNewItem->fg.isIndexedBy) {
      pNewItem->u1.zIndexedBy = sqlite3DbStrDup(db,pOldItem->u1.zIndexedBy);
    } else if (pNewItem->fg.isTabFunc) {
      pNewItem->u1.pFuncArg = sqlite3ExprListDup(db,pOldItem->u1.pFuncArg,flags);
    } else {
      pNewItem->u1.nRow = pOldItem->u1.nRow;
    }
    MemCpy(&pNewItem->u2,&pOldItem->u2,sizeof(CSrcItem_u____));
    if (pNewItem->fg.isCte) {
      pNewItem->u2.pCteUse->nUse++;
    }
    pTab = pNewItem->pSTab = pOldItem->pSTab;
    if (pTab) {
      pTab->nTabRef++;
    }
    if (pOldItem->fg.isUsing) {
      //assert( pNewItem->fg.isUsing );
      pNewItem->u3.pUsing = sqlite3IdListDup(db,pOldItem->u3.pUsing);
    } else {
      pNewItem->u3.pOn = sqlite3ExprDup(db,pOldItem->u3.pOn,flags);
    }
    pNewItem->colUsed = pOldItem->colUsed;
  }
  return pNew;
}

CIdList *sqlite3IdListDup(Csqlite3 *db, CIdList *p)
{
  CIdList *pNew;
  I64 i;
  //assert( db!=0 );
  if (p == 0) {
    return 0;
  }
  pNew = sqlite3DbMallocRawNN(db,offset(CIdList.a) + p->nId*sizeof(CIdList_item));
  if (pNew == 0) {
    return 0;
  }
  pNew->nId = p->nId;
  for (i = 0; i < p->nId; i++) {
    CIdList_item *pNewItem = &pNew->a[i];
    CIdList_item *pOldItem = &p->a[i];
    pNewItem->zName = sqlite3DbStrDup(db,pOldItem->zName);
  }
  return pNew;
}

CSelect *sqlite3SelectDup(Csqlite3 *db, CSelect *pDup, I32 flags)
{
  CSelect *pRet = 0;
  CSelect *pNext = 0;
  CSelect **pp = &pRet;
  CSelect *p;

  //assert( db!=0 );
  for (p = pDup; p; p = p->pPrior) {
    CSelect *pNew = sqlite3DbMallocRawNN(db,sizeof(CSelect));
    if (pNew == 0) {
      break;
    }
    pNew->pEList = sqlite3ExprListDup(db,p->pEList,flags);
    pNew->pSrc = sqlite3SrcListDup(db,p->pSrc,flags);
    pNew->pWhere = sqlite3ExprDup(db,p->pWhere,flags);
    pNew->pGroupBy = sqlite3ExprListDup(db,p->pGroupBy,flags);
    pNew->pHaving = sqlite3ExprDup(db,p->pHaving,flags);
    pNew->pOrderBy = sqlite3ExprListDup(db,p->pOrderBy,flags);
    pNew->op = p->op;
    pNew->pNext = pNext;
    pNew->pPrior = 0;
    pNew->pLimit = sqlite3ExprDup(db,p->pLimit,flags);
    pNew->iLimit = 0;
    pNew->iOffset = 0;
    pNew->selFlags = p->selFlags;
    pNew->nSelectRow = p->nSelectRow;
    pNew->pWith = sqlite3WithDup(db,p->pWith);
    pNew->pWin = 0;
    pNew->pWinDefn = sqlite3WindowListDup(db,p->pWinDefn);
    if (p->pWin && db->mallocFailed == 0) {
      gatherSelectWindows(pNew);
    }
    pNew->selId = p->selId;
    if (db->mallocFailed) {
      // Any prior OOM might have left the Select object incomplete.
      //Delete the whole thing rather than allow an incomplete Select
      //to be used by the code generator.
      pNew->pNext = 0;
      sqlite3SelectDelete(db,pNew);
      break;
    }
    *pp = pNew;
    pp = &pNew->pPrior;
    pNext = pNew;
  }
  return pRet;
}

CExprList *sqlite3ExprListAppendNew(Csqlite3 *db, CExpr *pExpr)
{
  CExprList_item *pItem;
  CExprList *pList;

  pList = sqlite3DbMallocRawNN(db,offset(CExprList.a) + 4*sizeof(CExprList_item));
  if (pList == 0) {
    sqlite3ExprDelete(db,pExpr);
    return 0;
  }
  pList->nAlloc = 4;
  pList->nExpr = 1;
  pItem = &pList->a[0];
  MemCpy(pItem,&zeroItem,sizeof(CExprList_item));
  pItem->pExpr = pExpr;
  return pList;
}

CExprList *sqlite3ExprListAppendGrow(Csqlite3 *db, CExprList *pList, CExpr *pExpr)
{
  CExprList_item *pItem;
  CExprList *pNew;
  pList->nAlloc *= 2;
  pNew = sqlite3DbRealloc(db,pList,offset(CExprList.a) + pList->nAlloc*sizeof(CExprList_item));
  if (pNew == 0) {
    sqlite3ExprListDelete(db,pList);
    sqlite3ExprDelete(db,pExpr);
    return 0;
  } else {
    pList = pNew;
  }
  pItem = &pList->a[pList->nExpr++];
  MemCpy(pItem,&zeroItem,sizeof(CExprList_item));
  pItem->pExpr = pExpr;
  return pList;
}

CExprList *sqlite3ExprListAppend(CParse *pParse, CExprList *pList, CExpr *pExpr)
{
  CExprList_item *pItem;
  if (pList == 0) {
    return sqlite3ExprListAppendNew(pParse->db,pExpr);
  }
  if (pList->nAlloc < pList->nExpr + 1) {
    return sqlite3ExprListAppendGrow(pParse->db,pList,pExpr);
  }
  pItem = &pList->a[pList->nExpr++];
  MemCpy(pItem,&zeroItem,sizeof(CExprList_item));
  pItem->pExpr = pExpr;
  return pList;
}

//pColumns and pExpr form a vector assignment which is part of the SET
//clause of an UPDATE statement.  Like this:
//       (a,b,c) = (expr1,expr2,expr3)
//Or:    (a,b,c) = (SELECT x,y,z FROM ....)
//For each term of the vector assignment, append new entries to the
//expression list pList.  In the case of a subquery on the RHS, append
//TK_SELECT_COLUMN expressions.
CExprList *sqlite3ExprListAppendVector(CParse *pParse, CExprList *pList, CIdList *pColumns,
    CExpr *pExpr)
{
  I64 sq_t1;
  Csqlite3 *db = pParse->db;
  I64 n;
  I64 i;
  I64 iFirst;
  if (pList) {
    sq_t1 = pList->nExpr;
  } else {
    sq_t1 = 0;
  }
  iFirst = sq_t1;
  // pColumns can only be NULL due to an OOM but an OOM will cause an
  //exit prior to this routine being invoked
  if (pColumns == 0) {
    goto vector_append_error;
  }
  if (pExpr == 0) {
    goto vector_append_error;
  }

  // If the RHS is a vector, then we can immediately check to see that
  //the size of the RHS and LHS match.  But if the RHS is a SELECT,
  //wildcards ("*") in the result set of the SELECT must be expanded before
  //we can do the size check, so defer the size check until code generation.
  if (pExpr->op != SQTK_SELECT && pColumns->nId != (n = sqlite3ExprVectorSize(pExpr))) {
    sqlite3ErrorMsg(pParse,"%d columns assigned %d values",pColumns->nId,n);
    goto vector_append_error;
  }

  for (i = 0; i < pColumns->nId; i++) {
    CExpr *pSubExpr = sqlite3ExprForVectorField(pParse,pExpr,i,pColumns->nId);
    //assert( pSubExpr!=0 || db->mallocFailed );
    if (pSubExpr == 0) {
      continue;
    }
    pList = sqlite3ExprListAppend(pParse,pList,pSubExpr);
    if (pList) {
      //assert( pList->nExpr==iFirst+i+1 );
      pList->a[pList->nExpr - 1].zEName = pColumns->a[i].zName;
      pColumns->a[i].zName = 0;
    }
  }

  if (!db->mallocFailed && pExpr->op == SQTK_SELECT && pList != 0) {
    CExpr *pFirst = pList->a[iFirst].pExpr;
    //assert( pFirst!=0 );
    //assert( pFirst->op==TK_SELECT_COLUMN );

    // Store the SELECT statement in pRight so it will be deleted when
    //sqlite3ExprListDelete() is called
    pFirst->pRight = pExpr;
    pExpr = 0;

    // Remember the size of the LHS in iTable so that we can check that
    //the RHS and LHS sizes match during code generation.
    pFirst->iTable = pColumns->nId;
  }

vector_append_error:
  sqlite3ExprUnmapAndDelete(pParse,pExpr);
  sqlite3IdListDelete(db,pColumns);
  return pList;
}

//Set the sort order for the last element on the given ExprList.
U0 sqlite3ExprListSetSortOrder(CExprList *p, I32 iSortOrder, I32 eNulls)
{
  CExprList_item *pItem;
  if (p == 0) {
    return;
  }
  //assert( p->nExpr>0 );

  //assert( SQLITE_SO_UNDEFINED<0 && SQLITE_SO_ASC==0 && SQLITE_SO_DESC>0 );
  //assert( iSortOrder==SQLITE_SO_UNDEFINED
  //       || iSortOrder==SQLITE_SO_ASC
  //       || iSortOrder==SQLITE_SO_DESC
  //  );
  //assert( eNulls==SQLITE_SO_UNDEFINED
  //       || eNulls==SQLITE_SO_ASC
  //       || eNulls==SQLITE_SO_DESC
  //  );

  pItem = &p->a[p->nExpr - 1];
  //assert( pItem->fg.bNulls==0 );
  if (iSortOrder == SQLITE_SO_UNDEFINED) {
    iSortOrder = SQLITE_SO_ASC;
  }
  pItem->fg.sortFlags = iSortOrder & 0xFF;

  if (eNulls != SQLITE_SO_UNDEFINED) {
    pItem->fg.bNulls = 1;
    if (iSortOrder != eNulls) {
      pItem->fg.sortFlags |= KEYINFO_ORDER_BIGNULL;
    }
  }
}

//Set the ExprList.a[].zEName element of the most recently added item
//on the expression list.
//pList might be NULL following an OOM error.  But pName should never be
//NULL.  If a memory allocation fails, the pParse->db->mallocFailed flag
//is set.
U0 sqlite3ExprListSetName(CParse *pParse, CExprList *pList, CToken *pName, I32 dequote)
{
  //assert( pList!=0 || pParse->db->mallocFailed!=0 );
  //assert( pParse->eParseMode!=PARSE_MODE_UNMAP || dequote==0 );
  if (pList) {
    CExprList_item *pItem;
    //assert( pList->nExpr>0 );
    pItem = &pList->a[pList->nExpr - 1];
    //assert( pItem->zEName==0 );
    //assert( pItem->fg.eEName==ENAME_NAME );
    pItem->zEName = sqlite3DbStrNDup(pParse->db,pName->z,pName->n);
    if (dequote) {
      // If dequote==0, then pName->z does not point to part of a DDL
      //statement handled by the parser. And so no token need be added
      //to the token-map.
      sqlite3Dequote(pItem->zEName);
      if (IN_RENAME_OBJECT) {
        sqlite3RenameTokenMap(pParse,pItem->zEName,pName);
      }
    }
  }
}

//Set the ExprList.a[].zSpan element of the most recently added item
//on the expression list.
//pList might be NULL following an OOM error.  But pSpan should never be
//NULL.  If a memory allocation fails, the pParse->db->mallocFailed flag
//is set.
U0 sqlite3ExprListSetSpan(CParse *pParse, CExprList *pList, U8 *zStart, U8 *zEnd)
{
  Csqlite3 *db = pParse->db;
  //assert( pList!=0 || db->mallocFailed!=0 );
  if (pList) {
    CExprList_item *pItem = &pList->a[pList->nExpr - 1];
    //assert( pList->nExpr>0 );
    if (pItem->zEName == 0) {
      pItem->zEName = sqlite3DbSpanDup(db,zStart,zEnd);
      pItem->fg.eEName = ENAME_SPAN;
    }
  }
}

//If the expression list pEList contains more than iLimit elements,
//leave an error message in pParse.
U0 sqlite3ExprListCheckLength(CParse *pParse, CExprList *pEList, U8 *zObject)
{
  I64 mx = pParse->db->aLimit[SQLITE_LIMIT_COLUMN];
  if (pEList && pEList->nExpr > mx) {
    sqlite3ErrorMsg(pParse,"too many columns in %s",zObject);
  }
}

//Delete an entire expression list.
U0 exprListDeleteNN(Csqlite3 *db, CExprList *pList)
{
  I64 i = pList->nExpr;
  CExprList_item *pItem = pList->a;
  //assert( pList->nExpr>0 );
  //assert( db!=0 );
  do {
    sqlite3ExprDelete(db,pItem->pExpr);
    if (pItem->zEName) {
      sqlite3DbNNFreeNN(db,pItem->zEName);
    }
    pItem++;
  } while (--i > 0);
  sqlite3DbNNFreeNN(db,pList);
}

U0 sqlite3ExprListDelete(Csqlite3 *db, CExprList *pList)
{
  if (pList) {
    exprListDeleteNN(db,pList);
  }
}

U0 sqlite3ExprListDeleteGeneric(Csqlite3 *db, U8 *pList)
{
  if (pList) {
    exprListDeleteNN(db,pList(CExprList *));
  }
}

//Return the bitwise-OR of all Expr.flags fields in the given
//ExprList.
U32 sqlite3ExprListFlags(CExprList *pList)
{
  I64 i;
  U32 noreg m = 0;
  //assert( pList!=0 );
  for (i = 0; i < pList->nExpr; i++) {
    CExpr *pExpr = pList->a[i].pExpr;
    //assert( pExpr!=0 );
    m |= pExpr->flags;
  }
  return m;
}

//Check the input string to see if it is "true" or "false" (in any case).
//      If the string is....           Return
//        "true"                         EP_IsTrue
//        "false"                        EP_IsFalse
//        anything else                  0
U32 sqlite3IsTrueOrFalse(U8 *zIn)
{
  if (sqlite3StrICmp(zIn,"true") == 0) {
    return EP_IsTrue;
  }
  if (sqlite3StrICmp(zIn,"false") == 0) {
    return EP_IsFalse;
  }
  return 0;
}

//If the input expression is an ID with the name "true" or "false"
//then convert it into an TK_TRUEFALSE term.  Return non-zero if
//the conversion happened, and zero if the expression is unaltered.
I32 sqlite3ExprIdToTrueFalse(CExpr *pExpr)
{
  I64 v;
  //assert( pExpr->op==TK_ID || pExpr->op==TK_STRING );
  if (!((pExpr->flags & (0x4000000 | 2048)) != 0) &&
      (v = sqlite3IsTrueOrFalse(pExpr->u.zToken)) != 0) {
    pExpr->op = SQTK_TRUEFALSE;
    pExpr->flags |= v;
    return 1;
  }
  return 0;
}

//The argument must be a TK_TRUEFALSE Expr node.  Return 1 if it is TRUE
//and 0 if it is FALSE.
I32 sqlite3ExprTruthValue(CExpr *pExpr)
{
  pExpr = sqlite3ExprSkipCollateAndLikely(pExpr);
  //assert( pExpr->op==TK_TRUEFALSE );
  //assert( !ExprHasProperty(pExpr, EP_IntValue) );
  //assert( sqlite3StrICmp(pExpr->u.zToken,"true")==0
  //       || sqlite3StrICmp(pExpr->u.zToken,"false")==0 );
  return pExpr->u.zToken[4] == 0;
}

//If pExpr is an AND or OR expression, try to simplify it by eliminating
//terms that are always true or false.  Return the simplified expression.
//Or return the original expression if no simplification is possible.
//Examples:
//    (x<10) AND true                =>   (x<10)
//    (x<10) AND false               =>   false
//    (x<10) AND (y=22 OR false)     =>   (x<10) AND (y=22)
//    (x<10) AND (y=22 OR true)      =>   (x<10)
//    (y=22) OR true                 =>   true
CExpr *sqlite3ExprSimplifiedAndOr(CExpr *pExpr)
{
  //assert( pExpr!=0 );
  if (pExpr->op == SQTK_AND || pExpr->op == SQTK_OR) {
    CExpr *pRight = sqlite3ExprSimplifiedAndOr(pExpr->pRight);
    CExpr *pLeft = sqlite3ExprSimplifiedAndOr(pExpr->pLeft);
    if ((pLeft->flags & (1 | 0x10000000)) == 0x10000000 ||
        (pRight->flags & (1 | 0x20000000)) == 0x20000000) {
      if (pExpr->op == SQTK_AND) {
        pExpr = pRight;
      } else {
        pExpr = pLeft;
      }
    } else if ((pRight->flags & (1 | 0x10000000)) == 0x10000000 ||
        (pLeft->flags & (1 | 0x20000000)) == 0x20000000) {
      if (pExpr->op == SQTK_AND) {
        pExpr = pLeft;
      } else {
        pExpr = pRight;
      }
    }
  }
  return pExpr;
}

//Return true if it might be advantageous to compute the right operand
//of expression pExpr first, before the left operand.
//Normally the left operand is computed before the right operand.  But if
//the left operand contains a subquery and the right does not, then it
//might be more efficient to compute the right operand first.
I32 exprEvalRhsFirst(CExpr *pExpr)
{
  if ((pExpr->pLeft->flags & 0x400000) != 0 && !((pExpr->pRight->flags & 0x400000) != 0)) {
    return 1;
  } else {
    return 0;
  }
}

//Compute the two operands of a binary operator.
//If either operand contains a subquery, then the code strives to
//compute the operand containing the subquery second.  If the other
//operand evalutes to NULL, then a jump is made.  The address of the
//IsNull operand that does this jump is returned.  The caller can use
//this to optimize the computation so as to avoid doing the potentially
//expensive subquery.
//If no optimization opportunities exist, return 0.
I32 exprComputeOperands(CParse *pParse, CExpr *pExpr, I32 *pR1, I32 *pR2, I32 *pFree1, I32 *pFree2)
{
  I64 addrIsNull;
  I64 r1;
  I64 r2;
  CVdbe *v = pParse->pVdbe;

  //assert( v!=0 );
  //If the left operand contains a (possibly expensive) subquery and the
  //right operand does not and the right operation might be NULL,
  //then compute the right operand first and do an IsNull jump if the
  //right operand evalutes to NULL.
  if (exprEvalRhsFirst(pExpr) && sqlite3ExprCanBeNull(pExpr->pRight)) {
    r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,pFree2);
    addrIsNull = sqlite3VdbeAddOp1(v,OP_IsNull,r2);
  } else {
    r2 = 0;  //Silence a false-positive uninit-var warning in MSVC
    addrIsNull = 0;
  }
  r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,pFree1);
  if (addrIsNull == 0) {
    //If the right operand contains a subquery and the left operand does not
    //and the left operand might be NULL, then do an IsNull check
    //check on the left operand before computing the right operand.
    if ((pExpr->pRight->flags & 0x400000) != 0 && sqlite3ExprCanBeNull(pExpr->pLeft)) {
      addrIsNull = sqlite3VdbeAddOp1(v,OP_IsNull,r1);
    }
    r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,pFree2);
  }
  *pR1 = r1;
  *pR2 = r2;
  return addrIsNull;
}

//pExpr is a TK_FUNCTION node.  Try to determine whether or not the
//function is a constant function.  A function is constant if all of
//the following are true:
//   (1)  It is a scalar function (not an aggregate or window function)
//   (2)  It has either the SQLITE_FUNC_CONSTANT or SQLITE_FUNC_SLOCHNG
//        property.
//   (3)  All of its arguments are constants
//This routine sets pWalker->eCode to 0 if pExpr is not a constant.
//It makes no changes to pWalker->eCode if pExpr is constant.  In
//every case, it returns WRC_Abort.
//Called as a service subroutine from exprNodeIsConstant().
I32 exprNodeIsConstantFunction(CWalker *pWalker, CExpr *pExpr)
{
  I64 n;  //Number of arguments
  CExprList *pList;  //List of arguments
  CFuncDef *pDef;  //The function
  Csqlite3 *db;  //The database

  //assert( pExpr->op==TK_FUNCTION );
  if ((pExpr->flags & 65536) != 0 || (pList = pExpr->x.pList) == 0) {
    ;
    n = 0;
  } else {
    n = pList->nExpr;
    sqlite3WalkExprList(pWalker,pList);
    if (pWalker->eCode == 0) {
      return WRC_Abort;
    }
  }
  db = pWalker->pParse->db;
  pDef = sqlite3FindFunction(db,pExpr->u.zToken,n,db->enc,0);
  if (pDef == 0 || pDef->xFinalize != 0 ||
      (pDef->funcFlags & (SQLITE_FUNC_CONSTANT | SQLITE_FUNC_SLOCHNG)) == 0 ||
          (pExpr->flags & 0x1000000) != 0) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }
  return WRC_Prune;
}

//These routines are Walker callbacks used to check expressions to
//see if they are "constant" for some definition of constant.  The
//Walker.eCode value determines the type of "constant" we are looking
//for.
//These callback routines are used to implement the following:
//    sqlite3ExprIsConstant()                  pWalker->eCode==1
//    sqlite3ExprIsConstantNotJoin()           pWalker->eCode==2
//    sqlite3ExprIsTableConstant()             pWalker->eCode==3
//    sqlite3ExprIsConstantOrFunction()        pWalker->eCode==4 or 5
//    sqlite3ExprListIsConstant()              pWalker->eCode==6
//In all cases, the callbacks set Walker.eCode=0 and abort if the expression
//is found to not be a constant.
//The sqlite3ExprIsConstantOrFunction() is used for evaluating DEFAULT
//expressions in a CREATE TABLE statement.  The Walker.eCode value is 5
//when parsing an existing schema out of the sqlite_schema table and 4
//when processing a new CREATE TABLE statement.  A bound parameter raises
//an error for new statements, but is silently converted
//to NULL for existing schemas.  This allows sqlite_schema tables that
//contain a bound parameter because they were generated by older versions
//of SQLite to be parsed by newer versions of SQLite without raising a
//malformed schema error.
I32 exprNodeIsConstant(CWalker *pWalker, CExpr *pExpr)
{
  //assert( pWalker->eCode>0 );

  // If pWalker->eCode is 2 then any term of the expression that comes from
  //the ON or USING clauses of an outer join disqualifies the expression
  //from being considered constant.
  if (pWalker->eCode == 2 && (pExpr->flags & 1) != 0) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }

  switch (pExpr->op) {
    case SQTK_FUNCTION:
    if ((pExpr->flags & 0x1000000) != 0) {
      pWalker->eCode = 0;  //Window functions are never constant
      return WRC_Abort;
    } else if (pWalker->eCode >= 4 && pWalker->eCode <= 5) {
      // Functions used within a CREATE TABLE statement are constant as
      //long as all of their arguments are constant
      if (pWalker->eCode == 5) {
        pExpr->flags |= 0x40000000;
      }
      return WRC_Continue;
    } else if ((pExpr->flags & 0x100000) != 0) {
      // Functions marked with EP_ConstFunc are constant as long as
      //all their arugments are constant and they are not window functions
      return WRC_Continue;
    } else if (pWalker->pParse) {
      // Functions are constant if they have SQLITE_FUNC_CONSTANT or
      //SQLITE_FUNC_SLOCHNG and if all arguments are constant
      return exprNodeIsConstantFunction(pWalker,pExpr);
    } else {
      pWalker->eCode = 0;  //Function call is not constant
      return WRC_Abort;
    }
    case SQTK_ID:
    // Convert "true" or "false" in a DEFAULT clause into the
    //appropriate TK_TRUEFALSE operator
    if (sqlite3ExprIdToTrueFalse(pExpr)) {
      return WRC_Prune;
    }
    // no break
    case SQTK_COLUMN:
    case SQTK_AGG_FUNCTION:
    case SQTK_AGG_COLUMN:
    if ((pExpr->flags & 32) != 0 && pWalker->eCode != 2) {
      return WRC_Continue;
    }
    if (pWalker->eCode == 3 && pExpr->iTable == pWalker->u.iCur) {
      return WRC_Continue;
    }
    // no break
    case SQTK_IF_NULL_ROW:
    case SQTK_REGISTER:
    case SQTK_DOT:
    case SQTK_RAISE:
    pWalker->eCode = 0;
    return WRC_Abort;
    case SQTK_IS:
    case SQTK_ISNOT:
    if (pWalker->eCode == 6) {
      pWalker->eCode = 0;
      return WRC_Abort;
    }
    if (pWalker->eCode == 4 || pWalker->eCode == 5) {
      // This is a DEFAULT expression. As it will never be name resolved,
      //attempt the the TK_IS -> TK_TRUTH transform here.
      CExpr *pRight = sqlite3ExprSkipCollateAndLikely(pExpr->pRight);
      if (pRight) {
        if (pRight->op == SQTK_ID) {
          sqlite3ExprIdToTrueFalse(pRight);
        }
        if (pRight->op == SQTK_TRUEFALSE) {
          pExpr->op2 = pExpr->op;
          pExpr->op = SQTK_TRUTH;
        }
      }
    }
    return WRC_Continue;
    case SQTK_VARIABLE:
    if (pWalker->eCode == 5) {
      // Silently convert bound parameters that appear inside of CREATE
      //statements into a NULL when parsing the CREATE statement text out
      //of the sqlite_schema table
      pExpr->op = SQTK_NULL;
    } else if (pWalker->eCode == 4) {
      // A bound parameter in a CREATE statement that originates from
      //sqlite3_prepare() causes an error
      pWalker->eCode = 0;
      return WRC_Abort;
    }
    // no break
    default:  //sqlite3SelectWalkFail() disallows  //sqlite3SelectWalkFail() disallows
    return WRC_Continue;
  }
}

I32 exprIsConst(CParse *pParse, CExpr *p, I32 initFlag)
{
  CWalker w;
  w.eCode = initFlag;
  w.pParse = pParse;
  w.xExprCallback = &exprNodeIsConstant;
  w.xSelectCallback = &sqlite3SelectWalkFail;

  sqlite3WalkExpr(&w,p);
  return w.eCode;
}

//Walk an expression tree.  Return non-zero if the expression is constant
//or return zero if the expression involves variables or function calls.
//For the purposes of this function, a double-quoted string (ex: "abc")
//is considered a variable but a single-quoted string (ex: 'abc') is
//a constant.
//The pParse parameter may be NULL.  But if it is NULL, there is no way
//to determine if function calls are constant or not, and hence all
//function calls will be considered to be non-constant.  If pParse is
//not NULL, then a function call might be constant, depending on the
//function and on its parameters.
I32 sqlite3ExprIsConstant(CParse *pParse, CExpr *p)
{
  return exprIsConst(pParse,p,1);
}

//Return true if all expressions in pList are constant.  Expressions
//that contain "IS" operators are not considered constant, as expressions
//like "x IS TRUE" need to be transformed to TK_TRUTH expression nodes,
//which happens at the same time as column name resolution.
I32 sqlite3ExprListIsConstant(CParse *pParse, CExprList *pList)
{
  I64 ii;
  for (ii = 0; ii < pList->nExpr; ii++) {
    if (0 == exprIsConst(pParse,pList->a[ii].pExpr,6)) {
      return 0;
    }
  }
  return 1;
}

//Walk an expression tree.  Return non-zero if
//  (1) the expression is constant, and
//  (2) the expression does not originate in the ON or USING clause
//      of a LEFT JOIN, and
//  (3) the expression does not contain any EP_FixedCol TK_COLUMN
//      operands created by the constant propagation optimization.
//When this routine returns true, it indicates that the expression
//can be added to the pParse->pConstExpr list and evaluated once when
//the prepared statement starts up.  See sqlite3ExprCodeRunJustOnce().
I32 sqlite3ExprIsConstantNotJoin(CParse *pParse, CExpr *p)
{
  return exprIsConst(pParse,p,2);
}

//This routine examines sub-SELECT statements as an expression is being
//walked as part of sqlite3ExprIsTableConstant().  Sub-SELECTs are considered
//constant as long as they are uncorrelated - meaning that they do not
//contain any terms from outer contexts.
I32 exprSelectWalkTableConstant(CWalker *pWalker, CSelect *pSelect)
{
  //assert( pSelect!=0 );
  //assert( pWalker->eCode==3 || pWalker->eCode==0 );
  if ((pSelect->selFlags & SF_Correlated) != 0) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }
  return WRC_Prune;
}

//Walk an expression tree.  Return non-zero if the expression is constant
//for any single row of the table with cursor iCur.  In other words, the
//expression must not refer to any non-deterministic function nor any
//table other than iCur.
//Consider uncorrelated subqueries to be constants if the bAllowSubq
//parameter is true.
I32 sqlite3ExprIsTableConstant(CExpr *p, I32 iCur, I32 bAllowSubq)
{
  CWalker w;
  w.eCode = 3;
  w.pParse = 0;
  w.xExprCallback = &exprNodeIsConstant;
  if (bAllowSubq) {
    w.xSelectCallback = &exprSelectWalkTableConstant;
  } else {
    w.xSelectCallback = &sqlite3SelectWalkFail;

  }
  w.u.iCur = iCur;
  sqlite3WalkExpr(&w,p);
  return w.eCode;
}

//Check pExpr to see if it is an constraint on the single data source
//pSrc = &pSrcList->a[iSrc].  In other words, check to see if pExpr
//constrains pSrc but does not depend on any other tables or data
//sources anywhere else in the query.  Return true (non-zero) if pExpr
//is a constraint on pSrc only.
//This is an optimization.  False negatives will perhaps cause slower
//queries, but false positives will yield incorrect answers.  So when in
//doubt, return 0.
//To be an single-source constraint, the following must be true:
//  (1)  pExpr cannot refer to any table other than pSrc->iCursor.
//  (2a) pExpr cannot use subqueries unless the bAllowSubq parameter is
//       true and the subquery is non-correlated
//  (2b) pExpr cannot use non-deterministic functions.
//  (3)  pSrc cannot be part of the left operand for a RIGHT JOIN.
//       (Is there some way to relax this constraint?)
//  (4)  If pSrc is the right operand of a LEFT JOIN, then...
//        (4a)  pExpr must come from an ON clause..
//        (4b)  and specifically the ON clause associated with the LEFT JOIN.
//  (5)  If pSrc is the right operand of a LEFT JOIN or the left
//       operand of a RIGHT JOIN, then pExpr must be from the WHERE
//       clause, not an ON clause.
//  (6) Either:
//      (6a) pExpr does not originate in an ON or USING clause, or
//      (6b) The ON or USING clause from which pExpr is derived is
//           not to the left of a RIGHT JOIN (or FULL JOIN).
//      Without this restriction, accepting pExpr as a single-table
//      constraint might move the the ON/USING filter expression
//      from the left side of a RIGHT JOIN over to the right side,
//      which leads to incorrect answers.  See also restriction (9)
//      on push-down.
I32 sqlite3ExprIsSingleTableConstraint(CExpr *pExpr, CSrcList *pSrcList, I32 iSrc, I32 bAllowSubq)
{
  CSrcItem *pSrc = &pSrcList->a[iSrc];
  if (pSrc->fg.jointype & JT_LTORJ) {
    return 0;  //rule (3)
  }
  if (pSrc->fg.jointype & JT_LEFT) {
    if (!((pExpr->flags & 1) != 0)) {
      return 0;
    }  //rule (4a)
    if (pExpr->w.iJoin != pSrc->iCursor) {
      return 0;
    }  //rule (4b)  //rule (5)
  } else if ((pExpr->flags & 1) != 0) {
    return 0;
  }
  if ((pExpr->flags & (1 | 2)) != 0 && (pSrcList->a[0].fg.jointype & JT_LTORJ) != 0) {
    // Fast pre-test of (6b)
    I64 jj;
    for (jj = 0; jj < iSrc; jj++) {
      if (pExpr->w.iJoin == pSrcList->a[jj].iCursor) {
        if ((pSrcList->a[jj].fg.jointype & JT_LTORJ) != 0) {
          return 0;  //restriction (6)
        }
        break;
      }
    }
  }
  // Rules (1), (2a), and (2b) handled by the following:
  return sqlite3ExprIsTableConstant(pExpr,pSrc->iCursor,bAllowSubq);
}

//Return true if pExpr is a copy of a term of pGroupBy that sorts using
//the BINARY collating sequence.
I32 exprIsBinaryGroupByTerm(CParse *pParse, CExpr *pExpr, CExprList *pGroupBy)
{
  I64 i;
  for (i = 0; i < pGroupBy->nExpr; i++) {
    CExpr *p = pGroupBy->a[i].pExpr;
    if (sqlite3ExprCompare(0,pExpr,p,-1) < 2) {
      CCollSeq *pColl = sqlite3ExprNNCollSeq(pParse,p);
      if (sqlite3IsBinary(pColl)) {
        return 1;
      }
    }
  }
  return 0;
}

//Inspect operand pOp of an operator and return a mask of GBOP_* bits that
//describe it.  GBOP_GROUPBY is set if pOp is a GROUP BY term.  Then
//GBOP_INEXACT is also set if that term might be a number, and GBOP_NOAFF
//if it has no affinity.  GBOP_TEXT is set if pOp has TEXT affinity.
I32 exprScanOperand(CWalker *pWalker, CExpr *pOp)
{
  I64 m = 0;
  if (pOp) {
    I64 aff = sqlite3ExprAffinity(pOp);
    if (exprIsBinaryGroupByTerm(pWalker->pParse,pOp,pWalker->u.pGroupBy)) {
      m |= GBOP_GROUPBY;
      if (aff <= SQLITE_AFF_NONE) {
        m |= GBOP_NOAFF;
      }
      if (aff != SQLITE_AFF_TEXT && pOp->op != SQTK_CONCAT) {
        m |= GBOP_INEXACT;
      }
      if (aff == SQLITE_AFF_TEXT && sqlite3ExprTextMayBeNumeric(pOp)) {
        // TEXT affinity was not applied to the values of this term, so
        //treat it as a term with no affinity that might be a number.
        m |= GBOP_INEXACT | GBOP_NOAFF;
      }
    }
    if (aff == SQLITE_AFF_TEXT) {
      m |= GBOP_TEXT;
    }
  }
  return m;
}

//pExpr is not itself a GROUP BY term.  Return true if it has an operand
//that is a GROUP BY term, and the value of pExpr might depend on which
//member of a group that operand was taken from.
//The rows of a group are equal in the GROUP BY sense but are not always
//identical.  With the BINARY collating sequence, two values in the same
//group can still differ in type: 1 and 1.0 (also -0.0 and 0.0) are in the
//same group.  So typeof(x), length(x), x||'', x/2, x+1 and so forth can
//have a different value for different rows of one group.  A GROUP BY
//term that might be a number may therefore only be an operand of a
//comparison, because comparisons treat values that are equal as
//interchangeable, or of a logical operator.  A GROUP BY term that is
//always TEXT or BLOB (the result of the || operator, or a column or CAST
//with TEXT affinity) can be an operand of anything, since equal text
//values are identical.
//The exception for comparisons is a comparison of a GROUP BY term that
//has no affinity (an expression, not a column) against a TEXT operand.
//TEXT affinity is applied to the term and converts 1 to '1' but 1.0 to
//'1.0'.  A GROUP BY term in the list on the right of IN is treated as
//having no affinity, because the affinity of the left operand of IN is
//applied to every value in that list.
I32 exprGroupByOperandUnsafe(CWalker *pWalker, CExpr *pExpr)
{
  I64 sq_t1;
  I64 bCmp = 0;  //True for a comparison operator
  I64 bOther = 0;
  // True for any operator or function that is not a
  //comparison or a logical operator
  I64 m = 0;  //Union of the GBOP_* bits for all operands
  I64 i;

  switch (pExpr->op) {
    case SQTK_EQ:
    case SQTK_NE:
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    case SQTK_IS:
    case SQTK_ISNOT:
    case SQTK_IN:
    case SQTK_BETWEEN:
    {
      bCmp = 1;
      break;
    }
    case SQTK_ISNULL:
    case SQTK_NOTNULL:
    case SQTK_AND:
    case SQTK_OR:
    case SQTK_NOT:
    {
      break;
    }
    default:
    {
      bOther = 1;
      break;
    }
  }
  m |= exprScanOperand(pWalker,pExpr->pLeft);
  m |= exprScanOperand(pWalker,pExpr->pRight);
  //assert( ExprUseXList(pExpr) );  //Sub-selects were handled by the caller
  if (pExpr->x.pList) {
    for (i = 0; i < pExpr->x.pList->nExpr; i++) {
      I64 mx = exprScanOperand(pWalker,pExpr->x.pList->a[i].pExpr);
      // The values in the list on the right of IN are compared as if
      //they had no affinity, even if they are columns.
      if (pExpr->op == SQTK_IN && (mx & GBOP_INEXACT) != 0) {
        mx |= GBOP_NOAFF;
      }
      m |= mx;
    }
  }
  if ((m & GBOP_GROUPBY) == 0) {
    return 0;
  }

  // Any other operator or function is unsafe if it has an operand that
  //is a GROUP BY term that might be a number.
  if (bOther) {
    return (m & GBOP_INEXACT) != 0;
  }

  // A comparison is unsafe if a GROUP BY operand without affinity is
  //compared against an operand with TEXT affinity.
  if (bCmp && (m & (GBOP_NOAFF | GBOP_TEXT)) == (GBOP_NOAFF | GBOP_TEXT)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//sqlite3WalkExpr() callback used by sqlite3ExprIsConstantOrGroupBy().
I32 exprNodeIsConstantOrGroupBy(CWalker *pWalker, CExpr *pExpr)
{
  CExprList *pGroupBy = pWalker->u.pGroupBy;

  // Check if pExpr is identical to any GROUP BY term. If so, consider
  //it constant.
  if (exprIsBinaryGroupByTerm(pWalker->pParse,pExpr,pGroupBy)) {
    return WRC_Prune;
  }

  // Check if pExpr is a sub-select. If so, consider it variable.
  if ((pExpr->flags & 4096) != 0) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }

  // An operator applied to a GROUP BY term is constant only if its value
  //is the same for every member of a group.
  if (exprGroupByOperandUnsafe(pWalker,pExpr)) {
    pWalker->eCode = 0;
    return WRC_Abort;
  }

  return exprNodeIsConstant(pWalker,pExpr);
}

//Walk the expression tree passed as the first argument. Return non-zero
//if the expression consists entirely of constants or copies of terms
//in pGroupBy that sort with the BINARY collation sequence.
//This routine is used to determine if a term of the HAVING clause can
//be promoted into the WHERE clause.  In order for such a promotion to work,
//the value of the HAVING clause term must be the same for all members of
//a "group".  There are two requirements for this.
//(1) Members of a group are equal in the sense of the GROUP BY collating
//    sequence, but need not be identical.  The requirement that the
//    GROUP BY term be BINARY assumes that no other collating sequence
//    will have a finer-grained grouping than binary.  In other words
//    (A=B COLLATE binary) implies A=B in every other collating sequence.
//    The requirement that the GROUP BY be BINARY is stricter than
//    necessary.  It would also work to promote HAVING clauses that use the
//    same alternative collating sequence as the GROUP BY term, but that
//    is much harder to check, alternative collating sequences are
//    uncommon, and this is only an optimization, so we take the easy way
//    out and simply require the GROUP BY to use the BINARY collating
//    sequence.
//(2) Even with BINARY, equal values can be distinguishable, as in the
//    case of 1 and 1.0.  A GROUP BY term may therefore only be used as
//    an operand of a comparison or logical operator.  See
//    exprGroupByOperandUnsafe() for details.
I32 sqlite3ExprIsConstantOrGroupBy(CParse *pParse, CExpr *p, CExprList *pGroupBy)
{
  CWalker w;
  if (pParse->nErr) {
    return 0;
  }  //The sequel depends on a valid AST
  w.eCode = 1;
  w.xExprCallback = &exprNodeIsConstantOrGroupBy;
  w.xSelectCallback = 0;
  w.u.pGroupBy = pGroupBy;
  w.pParse = pParse;
  sqlite3WalkExpr(&w,p);
  return w.eCode;
}

//Walk an expression tree for the DEFAULT field of a column definition
//in a CREATE TABLE statement.  Return non-zero if the expression is
//acceptable for use as a DEFAULT.  That is to say, return non-zero if
//the expression is constant or a function call with constant arguments.
//Return 0 if there are any variables.
//isInit is true when parsing from sqlite_schema.  isInit is false when
//processing a new CREATE TABLE statement.  When isInit is true, parameters
//(such as ? or $$abc) in the expression are converted into NULL.  When
//isInit is false, parameters raise an error.  Parameters should not be
//allowed in a CREATE TABLE statement, but some legacy versions of SQLite
//allowed it, so we need to support it when reading sqlite_schema for
//backwards compatibility.
//If isInit is true, set EP_FromDDL on every TK_FUNCTION node.
//For the purposes of this function, a double-quoted string (ex: "abc")
//is considered a variable but a single-quoted string (ex: 'abc') is
//a constant.
I32 sqlite3ExprIsConstantOrFunction(CExpr *p, U8 isInit)
{
  //assert( isInit==0 || isInit==1 );
  return exprIsConst(0,p,4 + isInit);
}

//Walk an expression tree.  Return 1 if the expression contains a
//subquery of some kind.  Return 0 if there are no subqueries.
I32 sqlite3ExprContainsSubquery(CExpr *p)
{
  CWalker w;
  w.eCode = 1;
  w.xExprCallback = &sqlite3ExprWalkNoop;
  w.xSelectCallback = &sqlite3SelectWalkFail;

  sqlite3WalkExpr(&w,p);
  return w.eCode == 0;
}

//If the expression p codes a constant integer between 0 and 0x7fffffff,
//then return 1 and put the value of the integer in *pValue.  If the
//expression is not an integer or if it is an integer that is out side
//the range of 0...0x7fffffff, then return 0 and leave *pValue unchanged.
//If the pParse pointer is provided, then allow the expression p to be
//a parameter (TK_VARIABLE) that is bound to an integer between 0 and
//0x7fffffff.  Variables that hold anything other than integers, or that
//hold integers outside the range of 0..0x7fffffff are not seen.
//But if pParse is NULL, then p must be a pure integer literal between
//0 and 0x7fffffff.
//If pParse is not NULL and expression p is a variable, then the variable
//is marked so as to cause the statement to be reprepared each time a new
//value is bound to it. Except, if parameter bRSI is true, then the statement
//will only be reprepared if the rebind changes the value to or from a
//"small integer" (either 0 or 1).
//If pParse is NULL but bRSI is non-zero, then to not accept the input
//as an integer if the TK_INTEGER opcode has its op2 field set to non-zero.
//A non-zero Expr.op2 indicates that the expression is a compile-time
//reduction of a constant expression.  For example, "123 NOTNULL" would
//be rendered by the parser as a TK_INTEGER with value 1, but with op2 set.
//Summary:
//  pParse    bRsi   What happens
//  --------  ----   ------------------------------------------------
//  NULL      0      Reject if TK_VARIABLE.  Accept if op2!=0
//  NULL      1      Reject if TK_VARIABLE or op2!=0
//  not-NULL  0      Accept TK_VARIABLE and/or op2!=0 but for TK_VARIABLE,
//                   cause the statement to reprepare on *any*
//                   binding change
//  not-NULL  1      As previous, except reprepare only happens if a binding
//                   change move the variable value to or from an integer 0
//                   or 1.
I32 sqlite3ExprIsInteger(CExpr *p, I32 *pValue, CParse *pParse, I32 bRSI)
{
  I64 iSign = 1;  //Either +1 or -1.
  while (1) {
    //exit-by-break
    if (p == 0) {
      return 0;
    }
    if ((p->flags & 2048) != 0) {
      //assert( p->op==TK_INTEGER );
      *pValue = p->u.iValue*iSign;
      if (bRSI && pParse == 0 && p->op2) {
        return 0;
      }
      return 1;
    }
    if (p->op == SQTK_UPLUS) {
      p = p->pLeft;
      pParse = 0;
      continue;
    }
    if (p->op == SQTK_UMINUS) {
      iSign = -iSign;
      p = p->pLeft;
      pParse = 0;
      continue;
    }
    if (p->op == SQTK_VARIABLE && pParse != 0) {
      CMem *pVal;  //The variable
      I64 rc = 0;  //1 if successful, 0 if failed
      //assert( iSign==1 );
      if (pParse->pVdbe == 0) {
        break;
      }
      if ((pParse->db->flags & SQLITE_EnableQPSG) != 0) {
        break;
      }
      pVal = sqlite3VdbeGetBoundValue(pParse->pReprepare,p->iColumn,SQLITE_AFF_BLOB);
      if (pVal) {
        I64 vv;
        if (sqlite3_value_type(pVal) == SQLITE_INTEGER && (vv = sqlite3_value_int64(pVal)) >= 0 &&
            vv <= 0x7fffffff) {
          *pValue = SqI32(vv);
          rc = 1;
        }
        sqlite3ValueFree(pVal);
      }
      sqlite3VdbeReprepareOnBind(pParse->pVdbe,p->iColumn,bRSI);
      return rc;
    }
    break;
  }
  return 0;
}

//Return FALSE if there is no chance that the expression can be NULL.
//If the expression might be NULL or if the expression is too complex
//to tell return TRUE.
//This routine is used as an optimization, to skip OP_IsNull opcodes
//when we know that a value cannot be NULL.  Hence, a false positive
//(returning TRUE when in fact the expression can never be NULL) might
//be a small performance hit but is otherwise harmless.  On the other
//hand, a false negative (returning FALSE when the result could be NULL)
//will likely result in an incorrect answer.  So when in doubt, return
//TRUE.
I32 sqlite3ExprCanBeNull(CExpr *p)
{
  I64 sq_t1;
  I64 op;
  //assert( p!=0 );
  while (p->op == SQTK_UPLUS || p->op == SQTK_UMINUS) {
    p = p->pLeft;
    //assert( p!=0 );
  }
  op = p->op;
  if (op == SQTK_REGISTER) {
    op = p->op2;
  }
  switch (op) {
    case SQTK_INTEGER:
    case SQTK_STRING:
    case SQTK_FLOAT:
    case SQTK_BLOB:
    return 0;
    case SQTK_COLUMN:
    //assert( ExprUseYTab(p) );
    if ((p->flags & 0x200000) != 0 || p->y.pTab == 0 || (p->iColumn >= 0 && p->y.pTab->aCol != 0 &&
        p->iColumn < p->y.pTab->nCol && p->y.pTab->aCol[p->iColumn].notNull == 0)) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    return sq_t1;
    default:
    return 1;
  }
}

//Return TRUE if the given expression is a constant which would be
//unchanged by OP_Affinity with the affinity given in the second
//argument.
//This routine is used to determine if the OP_Affinity operation
//can be omitted.  When in doubt return FALSE.  A false negative
//is harmless.  A false positive, however, can result in the wrong
//answer.
I32 sqlite3ExprNeedsNoAffinityChange(CExpr *p, U8 aff)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 op;
  I64 unaryMinus = 0;
  if (aff == SQLITE_AFF_BLOB) {
    return 1;
  }
  while (p->op == SQTK_UPLUS || p->op == SQTK_UMINUS) {
    if (p->op == SQTK_UMINUS) {
      unaryMinus = 1;
    }
    p = p->pLeft;
  }
  op = p->op;
  if (op == SQTK_REGISTER) {
    op = p->op2;
  }
  switch (op) {
    case SQTK_INTEGER:
    {
      return aff >= SQLITE_AFF_NUMERIC;
    }
    case SQTK_FLOAT:
    {
      return aff >= SQLITE_AFF_NUMERIC;
    }
    case SQTK_STRING:
    {
      if (!unaryMinus && aff == SQLITE_AFF_TEXT) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      return sq_t1;
    }
    case SQTK_BLOB:
    {
      return !unaryMinus;
    }
    case SQTK_COLUMN:
    {
      //assert( p->iTable>=0 );  //p cannot be part of a CHECK constraint
      if (aff >= SQLITE_AFF_NUMERIC && p->iColumn < 0) {
        sq_t2 = 1;
      } else {
        sq_t2 = 0;
      }
      return sq_t2;
    }
    default:
    {
      return 0;
    }
  }
}

//Return TRUE if the given string is a row-id column name.
I32 sqlite3IsRowid(U8 *z)
{
  if (sqlite3StrICmp(z,"_ROWID_") == 0) {
    return 1;
  }
  if (sqlite3StrICmp(z,"ROWID") == 0) {
    return 1;
  }
  if (sqlite3StrICmp(z,"OID") == 0) {
    return 1;
  }
  return 0;
}

//Return a pointer to a buffer containing a usable rowid alias for table
//pTab. An alias is usable if there is not an explicit user-defined column
//of the same name.
U8 *sqlite3RowidAlias(CTable *pTab)
{
  U8 *azOpt[3];
  azOpt[0] = "_ROWID_";
  azOpt[1] = "ROWID";
  azOpt[2] = "OID";
  I64 ii;
  //assert( VisibleRowid(pTab) );
  for (ii = 0; ii < 3*sizeof(U8 *)/sizeof(U8 *); ii++) {
    if (sqlite3ColumnIndex(pTab,azOpt[ii]) < 0) {
      return azOpt[ii];
    }
  }
  return 0;
}

//pX is the RHS of an IN operator.  If pX is a SELECT statement
//that can be simplified to a direct table access, then return
//a pointer to the SELECT statement.  If pX is not a SELECT statement,
//or if the SELECT statement needs to be materialized into a transient
//table, then return NULL.
CSelect *isCandidateForInOpt(CExpr *pX)
{
  CSelect *p;
  CSrcList *pSrc;
  CExprList *pEList;
  CTable *pTab;
  I64 i;
  if (!((pX->flags & 4096) != 0)) {
    return 0;
  }  //Not a subquery
  if ((pX->flags & 64) != 0) {
    return 0;
  }  //Correlated subq
  p = pX->x.pSelect;
  if (p->pPrior) {
    return 0;
  }  //Not a compound SELECT
  if (p->selFlags & SF_Aggregate) {
    return 0;  //No GROUP BY keyword or aggregate functions
  }
  //assert( p->pGroupBy==0 );  //Has no GROUP BY clause
  if (p->pLimit) {
    return 0;
  }  //Has no LIMIT clause
  if (p->pWhere) {
    return 0;
  }  //Has no WHERE clause
  pSrc = p->pSrc;
  //assert( pSrc!=0 );
  if (pSrc->nSrc != 1) {
    return 0;
  }  //Single term in FROM clause
  if (pSrc->a[0].fg.isSubquery) {
    return 0;
  }  //FROM is not a subquery or view
  pTab = pSrc->a[0].pSTab;
  //assert( pTab!=0 );
  //assert( !IsView(pTab)  );  //FROM clause is not a view
  if (0) {
    return 0;
  }  //FROM clause not a virtual table
  pEList = p->pEList;
  //assert( pEList!=0 );
  // All SELECT results must be columns.
  for (i = 0; i < pEList->nExpr; i++) {
    CExpr *pRes = pEList->a[i].pExpr;
    if (pRes->op != SQTK_COLUMN) {
      return 0;
    }
    //assert( pRes->iTable==pSrc->a[0].iCursor );  //Not a correlated subquery
  }
  return p;
}

//Generate code that checks the left-most column of index table iCur to see if
//it contains any NULL entries.  Cause the register at regHasNull to be set
//to a non-NULL value if iCur contains no NULLs.  Cause register regHasNull
//to be set to NULL if iCur contains one or more NULL values.
U0 sqlite3SetHasNullFlag(CVdbe *v, I32 iCur, I32 regHasNull, I32 eSortOrder)
{
  I64 addr1;
  I64 op;
  sqlite3VdbeAddOp2(v,OP_Integer,0,regHasNull);
  if (eSortOrder == SQLITE_SO_ASC) {
    op = OP_Rewind;
  } else {
    op = OP_Last;
  }
  addr1 = sqlite3VdbeAddOp1(v,op,iCur);
  sqlite3VdbeAddOp3(v,OP_Column,iCur,0,regHasNull);
  sqlite3VdbeChangeP5(v,OPFLAG_TYPEOFARG);
  sqlite3VdbeJumpHere(v,addr1);
}

//The argument is an IN operator with a list (not a subquery) on the
//right-hand side.  Return TRUE if that list is constant.
I32 sqlite3InRhsIsConstant(CParse *pParse, CExpr *pIn)
{
  CExpr *pLHS;
  I64 res;
  //assert( !ExprHasProperty(pIn, EP_xIsSelect) );
  pLHS = pIn->pLeft;
  pIn->pLeft = 0;
  res = sqlite3ExprIsConstant(pParse,pIn);
  pIn->pLeft = pLHS;
  return res;
}

//This function is used by the implementation of the IN (...) operator.
//The pX parameter is the expression on the RHS of the IN operator, which
//might be either a list of expressions or a subquery.
//The job of this routine is to find or create a b-tree object that can
//be used either to test for membership in the RHS set or to iterate through
//all members of the RHS set, skipping duplicates.
//A cursor is opened on the b-tree object that is the RHS of the IN operator
//and the *piTab parameter is set to the index of that cursor.
//The returned value of this function indicates the b-tree type, as follows:
//  IN_INDEX_ROWID      - The cursor was opened on a database table.
//  IN_INDEX_INDEX_ASC  - The cursor was opened on an ascending index.
//  IN_INDEX_INDEX_DESC - The cursor was opened on a descending index.
//  IN_INDEX_EPH        - The cursor was opened on a specially created and
//                        populated ephemeral table.
//  IN_INDEX_NOOP       - No cursor was allocated.  The IN operator must be
//                        implemented as a sequence of comparisons.
//An existing b-tree might be used if the RHS expression pX is a simple
//subquery such as:
//    SELECT <column1>, <column2>... FROM <table>
//If the RHS of the IN operator is a list or a more complex subquery, then
//an ephemeral table might need to be generated from the RHS and then
//pX->iTable made to point to the ephemeral table instead of an
//existing table.  In this case, the creation and initialization of the
//ephemeral table might be put inside of a subroutine, the EP_Subrtn flag
//will be set on pX and the pX->y.sub fields will be set to show where
//the subroutine is coded.
//The inFlags parameter must contain, at a minimum, one of the bits
//IN_INDEX_MEMBERSHIP or IN_INDEX_LOOP but not both.  If inFlags contains
//IN_INDEX_MEMBERSHIP, then the generated table will be used for a fast
//membership test.  When the IN_INDEX_LOOP bit is set, the IN index will
//be used to loop over all values of the RHS of the IN operator.
//When IN_INDEX_LOOP is used (and the b-tree will be used to iterate
//through the set members) then the b-tree must not contain duplicates.
//An ephemeral table will be created unless the selected columns are guaranteed
//to be unique - either because it is an INTEGER PRIMARY KEY or due to
//a UNIQUE constraint or index.
//When IN_INDEX_MEMBERSHIP is used (and the b-tree will be used
//for fast set membership tests) then an ephemeral table must
//be used unless <columns> is a single INTEGER PRIMARY KEY column or an
//index can be found with the specified <columns> as its left-most.
//If the IN_INDEX_NOOP_OK and IN_INDEX_MEMBERSHIP are both set and
//if the RHS of the IN operator is a list (not a subquery) then this
//routine might decide that creating an ephemeral b-tree for membership
//testing is too expensive and return IN_INDEX_NOOP.  In that case, the
//calling routine should implement the IN operator using a sequence
//of Eq or Ne comparison operations.
//When the b-tree is being used for membership tests, the calling function
//might need to know whether or not the RHS side of the IN operator
//contains a NULL.  If prRhsHasNull is not a NULL pointer and
//if there is any chance that the (...) might contain a NULL value at
//runtime, then a register is allocated and the register number written
//to *prRhsHasNull. If there is no chance that the (...) contains a
//NULL value, then *prRhsHasNull is left unchanged.
//If a register is allocated and its location stored in *prRhsHasNull, then
//the value in that register will be NULL if the b-tree contains one or more
//NULL values, and it will be some non-NULL value if the b-tree contains no
//NULL values.
//If the aiMap parameter is not NULL, it must point to an array containing
//one element for each column returned by the SELECT statement on the RHS
//of the IN(...) operator. The i'th entry of the array is populated with the
//offset of the index column that matches the i'th column returned by the
//SELECT. For example, if the expression and selected index are:
//  (?,?,?) IN (SELECT a, b, c FROM t1)
//  CREATE INDEX i1 ON t1(b, c, a);
//then aiMap[] is populated with {2, 0, 1}.
I32 sqlite3FindInIndex(CParse *pParse, CExpr *pX, U32 inFlags, I32 *prRhsHasNull, I32 *aiMap,
    I32 *piTab)
{
  CSelect *p;  //SELECT to the right of IN operator
  I64 eType = 0;  //Type of RHS table. IN_INDEX_*
  I64 iTab;  //Cursor of the RHS table
  I64 mustBeUnique;  //True if RHS must be unique
  CVdbe *v = sqlite3GetVdbe(pParse);  //Virtual machine being coded

  //assert( pX->op==TK_IN );
  mustBeUnique = (inFlags & IN_INDEX_LOOP) != 0;
  iTab = pParse->nTab++;

  // If the RHS of this IN(...) operator is a SELECT, and if it matters
  //whether or not the SELECT result contains NULL values, check whether
  //or not NULL is actually possible (it may not be, for example, due
  //to NOT NULL constraints in the schema). If no NULL values are possible,
  //set prRhsHasNull to 0 before continuing.
  if (prRhsHasNull && (pX->flags & 4096) != 0) {
    I64 i;
    CExprList *pEList = pX->x.pSelect->pEList;
    for (i = 0; i < pEList->nExpr; i++) {
      if (sqlite3ExprCanBeNull(pEList->a[i].pExpr)) {
        break;
      }
    }
    if (i == pEList->nExpr) {
      prRhsHasNull = 0;
    }
  }

  // Check to see if an existing table or index can be used to
  //satisfy the query.  This is preferable to generating a new
  //ephemeral table.
  if (pParse->nErr == 0 && (p = isCandidateForInOpt(pX)) != 0) {
    Csqlite3 *db = pParse->db;  //Database connection
    CTable *pTab;  //Table <table>.
    I64 iDb;  //Database idx for pTab
    pEList = p->pEList;
    I64 nExpr = pEList->nExpr;

    //assert( p->pEList!=0 );  //Because of isCandidateForInOpt(p)
    //assert( p->pEList->a[0].pExpr!=0 );  //Because of isCandidateForInOpt(p)
    //assert( p->pSrc!=0 );  //Because of isCandidateForInOpt(p)
    pTab = p->pSrc->a[0].pSTab;

    // Code an OP_Transaction and OP_TableLock for <table>.
    iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
    //assert( iDb>=0 && iDb<SQLITE_MAX_DB );
    sqlite3CodeVerifySchema(pParse,iDb);

    //assert(v);  //sqlite3GetVdbe() has always been previously called
    if (nExpr == 1 && pEList->a[0].pExpr->iColumn < 0) {
      // The "x IN (SELECT rowid FROM table)" case
      I64 iAddr = sqlite3VdbeAddOp0(v,OP_Once);

      sqlite3OpenTable(pParse,iTab,iDb,pTab,OP_OpenRead);
      eType = IN_INDEX_ROWID;
      sqlite3VdbeExplain(pParse,0,"USING ROWID SEARCH ON TABLE %s FOR IN-OPERATOR",pTab->zName);
      sqlite3VdbeJumpHere(v,iAddr);
    } else {
      CIndex *pIdx;  //Iterator variable
      I64 affinity_ok = 1;

      // Check that the affinity that will be used to perform each
      //comparison is the same as the affinity of each column in table
      //on the RHS of the IN operator.  If it not, it is not possible to
      //use any index of the RHS table.
      for (i = 0; i < nExpr && affinity_ok; i++) {
        CExpr *pLhs = sqlite3VectorFieldSubexpr(pX->pLeft,i);
        I64 iCol = pEList->a[i].pExpr->iColumn;
        I64 idxaff = sqlite3TableColumnAffinity(pTab,iCol);  //RHS table
        I64 cmpaff = sqlite3CompareAffinity(pLhs,idxaff);
        switch (cmpaff) {
          case SQLITE_AFF_BLOB:
          break;
          case SQLITE_AFF_TEXT:
          // sqlite3CompareAffinity() only returns TEXT if one side or the
          //other has no affinity and the other side is TEXT.  Hence,
          //the only way for cmpaff to be TEXT is for idxaff to be TEXT
          //and for the term on the LHS of the IN to have no affinity.
          //assert( idxaff==SQLITE_AFF_TEXT );
          break;
          default:
          affinity_ok = idxaff >= 67;
        }
      }

      if (affinity_ok) {
        // Search for an existing index that will work for this IN operator
        for (pIdx = pTab->pIndex; pIdx && eType == 0; pIdx = pIdx->pNext) {
          U64 colUsed;  //Columns of the index used
          U64 mCol;  //Mask for the current column
          if ((pIdx->nColumn | 0) < nExpr) {
            continue;
          }
          if (pIdx->pPartIdxWhere != 0) {
            continue;
          }
          // Maximum nColumn is BMS-2, not BMS-1, so that we can compute
          //BITMASK(nExpr) without overflowing
          if ((pIdx->nColumn | 0) >= SqI32(8*8) - 1) {
            continue;
          }
          if (mustBeUnique) {
            if ((pIdx->nKeyCol | 0) > nExpr || ((pIdx->nColumn | 0) > nExpr &&
                !(pIdx->onError != 0))) {
              continue;  //This index is not unique over the IN RHS columns
            }
          }

          colUsed = 0;  //Columns of index used so far
          for (i = 0; i < nExpr; i++) {
            pLhs = sqlite3VectorFieldCollExpr(pX->pLeft,i);
            CExpr *pRhs = pEList->a[i].pExpr;
            CCollSeq *pReq = sqlite3BinaryCompareCollSeq(pParse,pLhs,pRhs);
            I64 j;

            for (j = 0; j < nExpr; j++) {
              if (pIdx->aiColumn[j] != pRhs->iColumn) {
                continue;
              }
              //assert( pIdx->azColl[j] );
              if (pReq != 0 && sqlite3StrICmp(pReq->zName,pIdx->azColl[j]) != 0) {
                continue;
              }
              break;
            }
            if (j == nExpr) {
              break;
            }
            mCol = 1 << j;
            if (mCol & colUsed) {
              break;
            }  //Each column used only once
            colUsed |= mCol;
            if (aiMap) {
              aiMap[i] = j;
            }
          }

          //assert( nExpr>0 && nExpr<BMS );
          //assert( i==nExpr || colUsed!=(MASKBIT(nExpr)-1) );
          if (colUsed == (1 << nExpr) - 1) {
            // If we reach this point, that means the index pIdx is usable
            iAddr = sqlite3VdbeAddOp0(v,OP_Once);
            sqlite3VdbeExplain(pParse,0,"USING INDEX %s FOR IN-OPERATOR",pIdx->zName);
            sqlite3VdbeAddOp3(v,OP_OpenRead,iTab,SqI32(pIdx->tnum),iDb);
            sqlite3VdbeSetP4KeyInfo(pParse,pIdx);
            //assert( IN_INDEX_INDEX_DESC == IN_INDEX_INDEX_ASC+1 );
            eType = IN_INDEX_INDEX_ASC + pIdx->aSortOrder[0];

            if (prRhsHasNull) {
              *prRhsHasNull = SqI32(++pParse->nMem);
              if (nExpr == 1) {
                sqlite3SetHasNullFlag(v,iTab,*prRhsHasNull,pIdx->aSortOrder[0]);
              }
            }
            sqlite3VdbeJumpHere(v,iAddr);
          }
        }  //End loop over indexes
      }  //End if( affinity_ok )
    }  //End if not an rowid index
  }  //End attempt to optimize using an index

  // If no preexisting index is available for the IN clause
  //and IN_INDEX_NOOP is an allowed reply
  //and the RHS of the IN operator is a list, not a subquery
  //and the RHS is not constant or has two or fewer terms,
  //then it is not worth creating an ephemeral table to evaluate
  //the IN operator so return IN_INDEX_NOOP.
  if (eType == 0 && (inFlags & IN_INDEX_NOOP_OK) && (pX->flags & 4096) == 0 &&
      (!sqlite3InRhsIsConstant(pParse,pX) || pX->x.pList->nExpr <= 2)) {
    pParse->nTab--;  //Back out the allocation of the unused cursor
    iTab = -1;  //Cursor is not allocated
    eType = IN_INDEX_NOOP;
  }

  if (eType == 0) {
    // Could not find an existing table or index to use as the RHS b-tree.
    //We will have to generate an ephemeral table to do the job.
    I64 savedNQueryLoop = pParse->nQueryLoop & 0xFFFFFFFF;
    I64 rMayHaveNull = 0;
    I64 bloomOk = (inFlags & IN_INDEX_MEMBERSHIP) != 0;
    eType = IN_INDEX_EPH;
    if (inFlags & IN_INDEX_LOOP) {
      pParse->nQueryLoop = 0;
    } else if (prRhsHasNull) {
      *prRhsHasNull = rMayHaveNull = SqI32(++pParse->nMem);
    }
    //assert( pX->op==TK_IN );
    if (!bloomOk && (pX->flags & 4096) != 0 && (pX->x.pSelect->selFlags & SF_ClonedRhsIn) != 0) {
      bloomOk = 1;
    }
    sqlite3CodeRhsOfIN(pParse,pX,iTab,bloomOk);
    if (rMayHaveNull) {
      sqlite3SetHasNullFlag(v,iTab,rMayHaveNull,SQLITE_SO_ASC);
    }
    pParse->nQueryLoop = savedNQueryLoop;
  }

  if (aiMap && eType != IN_INDEX_INDEX_ASC && eType != IN_INDEX_INDEX_DESC) {
    I64 n;
    n = sqlite3ExprVectorSize(pX->pLeft);
    for (i = 0; i < n; i++) {
      aiMap[i] = i;
    }
  }
  *piTab = iTab;
  return eType;
}

//Argument pExpr is an (?, ?...) IN(...) expression. This
//function allocates and returns a nul-terminated string containing
//the affinities to be used for each column of the comparison.
//NUMERIC affinity is used in place of REAL.  Within a comparison the
//two are the same, except that REAL affinity (as applied by OP_Affinity
//and OP_MakeRecord) converts integers into floating point, and that
//might change the value of a large integer.
//It is the responsibility of the caller to ensure that the returned
//string is eventually freed using sqlite3DbFree().
U8 *exprINAffinity(CParse *pParse, CExpr *pExpr)
{
  CSelect *sq_t1;
  CExpr *pLeft = pExpr->pLeft;
  I64 nVal = sqlite3ExprVectorSize(pLeft);
  CSelect *pSelect;
  if ((pExpr->flags & 4096) != 0) {
    sq_t1 = pExpr->x.pSelect;
  } else {
    sq_t1 = 0;
  }
  pSelect = sq_t1;
  U8 *zRet;

  //assert( pExpr->op==TK_IN );
  zRet = sqlite3DbMallocRaw(pParse->db,1 + nVal);
  if (zRet) {
    I64 i;
    for (i = 0; i < nVal; i++) {
      CExpr *pA = sqlite3VectorFieldSubexpr(pLeft,i);
      I64 a = sqlite3ExprAffinity(pA);
      if (pSelect) {
        zRet[i] = sqlite3CompareAffinity(pSelect->pEList->a[i].pExpr,a);
      } else {
        zRet[i] = a;
      }
      if (zRet[i] == SQLITE_AFF_REAL) {
        zRet[i] = SQLITE_AFF_NUMERIC;
      }
    }
    zRet[nVal] = '\0';
  }
  return zRet;
}

//Load the Parse object passed as the first argument with an error
//message of the form:
//  "sub-select returns N columns - expected M"
U0 sqlite3SubselectError(CParse *pParse, I32 nActual, I32 nExpect)
{
  if (pParse->nErr == 0) {
    U8 *zFmt = "sub-select returns %d columns - expected %d";
    sqlite3ErrorMsg(pParse,zFmt,nActual,nExpect);
  }
}

//Expression pExpr is a vector that has been used in a context where
//it is not permitted. If pExpr is a sub-select vector, this routine
//loads the Parse object with a message of the form:
//  "sub-select returns N columns - expected 1"
//Or, if it is a regular scalar vector:
//  "row value misused"
U0 sqlite3VectorErrorMsg(CParse *pParse, CExpr *pExpr)
{
  if ((pExpr->flags & 4096) != 0) {
    sqlite3SubselectError(pParse,pExpr->x.pSelect->pEList->nExpr,1);
  } else {
    sqlite3ErrorMsg(pParse,"row value misused");
  }
}

//Scan all previously generated bytecode looking for an OP_BeginSubrtn
//that is compatible with pExpr.  If found, add the y.sub values
//to pExpr and return true.  If not found, return false.
I32 findCompatibleInRhsSubrtn(CParse *pParse, CExpr *pExpr, CSubrtnSig *pNewSig)
{
  CVdbeOp *pOp;
  CVdbeOp *pEnd;
  CSubrtnSig *pSig;
  CVdbe *v;

  if (pNewSig == 0) {
    return 0;
  }
  if ((pParse->mSubrtnSig & (1 << (pNewSig->selId & 7))) == 0) {
    return 0;
  }
  //assert( pExpr->op==TK_IN );
  //assert( !ExprUseYSub(pExpr) );
  //assert( ExprUseXSelect(pExpr) );
  //assert( pExpr->x.pSelect!=0 );
  //assert( (pExpr->x.pSelect->selFlags & SF_All)==0 );
  v = pParse->pVdbe;
  //assert( v!=0 );
  pOp = sqlite3VdbeGetOp(v,1);
  pEnd = sqlite3VdbeGetLastOp(v);
  for (; pOp < pEnd; pOp++) {
    if (pOp->p4type != P4_SUBRTNSIG) {
      continue;
    }
    //assert( pOp->opcode==OP_BeginSubrtn );
    pSig = pOp->p4.pSubrtnSig;
    //assert( pSig!=0 );
    if (!pSig->bComplete) {
      continue;
    }
    if (pNewSig->selId != pSig->selId) {
      continue;
    }
    if (SqStrCmp(pNewSig->zAff,pSig->zAff) != 0) {
      continue;
    }
    pExpr->y.sub.iAddr = pSig->iAddr;
    pExpr->y.sub.regReturn = pSig->regReturn;
    pExpr->iTable = pSig->iTable;
    pExpr->flags |= 0x2000000;
    return 1;
  }
  return 0;
}

//Generate code that will construct an ephemeral table containing all terms
//in the RHS of an IN operator.  The IN operator can be in either of two
//forms:
//    x IN (4,5,11)              -- IN operator with list on right-hand side
//    x IN (SELECT a FROM b)     -- IN operator with subquery on the right
//The pExpr parameter is the IN operator.  The cursor number for the
//constructed ephemeral table is returned.  The first time the ephemeral
//table is computed, the cursor number is also stored in pExpr->iTable,
//however the cursor number returned might not be the same, as it might
//have been duplicated using OP_OpenDup.
//If the LHS expression ("x" in the examples) is a column value, or
//the SELECT statement returns a column value, then the affinity of that
//column is used to build the index keys. If both 'x' and the
//SELECT... statement are columns, then numeric affinity is used
//if either column has NUMERIC or INTEGER affinity. If neither
//'x' nor the SELECT... statement are columns, then numeric affinity
//is used.
U0 sqlite3CodeRhsOfIN(CParse *pParse, CExpr *pExpr, I32 iTab, I32 allowBloom)
{
  U8 *sq_t1;
  I64 addrOnce = 0;  //Address of the OP_Once instruction at top
  I64 addr;  //Address of OP_OpenEphemeral instruction
  CExpr *pLeft;  //the LHS of the IN operator
  CKeyInfo *pKeyInfo = 0;  //Key information
  I64 nVal;  //Size of vector pLeft
  CVdbe *v;  //The prepared statement under construction
  CSubrtnSig *pSig = 0;  //Signature for this subroutine

  v = pParse->pVdbe;
  //assert( v!=0 );

  // The evaluation of the IN must be repeated every time it
  //is encountered if any of the following is true:

  //   *  The right-hand side is a correlated subquery
  //   *  The right-hand side is an expression list containing variables
  //   *  We are inside a trigger

  //If all of the above are false, then we can compute the RHS just once
  //and reuse it many names.
  if (!((pExpr->flags & 64) != 0) && pParse->iSelfTab == 0) {
    // Reuse of the RHS is allowed

    //Compute a signature for the RHS of the IN operator to facility
    //finding and reusing prior instances of the same IN operator.
    //assert( !ExprUseXSelect(pExpr) || pExpr->x.pSelect!=0 );
    if ((pExpr->flags & 4096) != 0 && (pExpr->x.pSelect->selFlags & SF_All) == 0) {
      pSig = sqlite3DbMallocRawNN(pParse->db,sizeof(CSubrtnSig));
      if (pSig) {
        pSig->selId = pExpr->x.pSelect->selId;
        pSig->zAff = exprINAffinity(pParse,pExpr);
      }
    }

    // Check to see if there is a prior materialization of the RHS of
    //this IN operator.  If there is, then make use of that prior
    //materialization rather than recomputing it.
    if ((pExpr->flags & 0x2000000) != 0 || findCompatibleInRhsSubrtn(pParse,pExpr,pSig)) {
      addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
      if ((pExpr->flags & 4096) != 0) {
        sqlite3VdbeExplain(pParse,0,"REUSE LIST SUBQUERY %d",pExpr->x.pSelect->selId);
      }
      //assert( ExprUseYSub(pExpr) );
      sqlite3VdbeAddOp2(v,OP_Gosub,pExpr->y.sub.regReturn,pExpr->y.sub.iAddr);
      //assert( iTab!=pExpr->iTable );
      sqlite3VdbeAddOp2(v,OP_OpenDup,iTab,pExpr->iTable);
      sqlite3VdbeJumpHere(v,addrOnce);
      if (pSig) {
        sqlite3DbFree(pParse->db,pSig->zAff);
        sqlite3DbFree(pParse->db,pSig);
      }
      return;
    }

    // Begin coding the subroutine
    //assert( !ExprUseYWin(pExpr) );
    pExpr->flags |= 0x2000000;
    //assert( !ExprHasProperty(pExpr, EP_TokenOnly|EP_Reduced) );
    pExpr->y.sub.regReturn = SqI32(++pParse->nMem);
    pExpr->y.sub.iAddr = sqlite3VdbeAddOp2(v,OP_BeginSubrtn,0,pExpr->y.sub.regReturn) + 1;
    if (pSig) {
      pSig->bComplete = 0;
      pSig->iAddr = pExpr->y.sub.iAddr;
      pSig->regReturn = pExpr->y.sub.regReturn;
      pSig->iTable = iTab;
      pParse->mSubrtnSig = 1 << (pSig->selId & 7);
      sqlite3VdbeChangeP4(v,-1,pSig(U8 *),P4_SUBRTNSIG);
    }
    addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
  }

  // Check to see if this is a vector IN operator
  pLeft = pExpr->pLeft;
  nVal = sqlite3ExprVectorSize(pLeft);

  // Construct the ephemeral table that will contain the content of
  //RHS of the IN operator.
  pExpr->iTable = iTab;
  addr = sqlite3VdbeAddOp2(v,OP_OpenEphemeral,pExpr->iTable,nVal);

  pKeyInfo = sqlite3KeyInfoAlloc(pParse->db,nVal,1);
  //assert( pKeyInfo!=0 || pParse->nErr );
  if (pKeyInfo == 0) {
    return;
  }

  if ((pExpr->flags & 4096) != 0) {
    // Case 1:     expr IN (SELECT ...)

    //Generate code to write the results of the select into the temporary
    //table allocated and opened above.
    CSelect *pSelect = pExpr->x.pSelect;
    CExprList *pEList = pSelect->pEList;

    if (addrOnce) {
      sq_t1 = "";
    } else {
      sq_t1 = "CORRELATED ";
    }
    sqlite3VdbeExplain(pParse,1,"%sLIST SUBQUERY %d",sq_t1,pSelect->selId);
    // If the LHS and RHS of the IN operator do not match, that
    //error will have been caught long before we reach this point.
    if (pEList->nExpr == nVal) {
      CSelect *pCopy;
      CSelectDest dest;
      I64 i;
      I64 rc;
      I64 addrBloom = 0;
      sqlite3SelectDestInit(&dest,SRT_Set,iTab);
      dest.zAffSdst = exprINAffinity(pParse,pExpr);
      pSelect->iLimit = 0;
      //assert( pEList!=0 );
      //assert( pEList->nExpr>0 );
      //assert( sqlite3KeyInfoIsWriteable(pKeyInfo) );
      for (i = 0; i < nVal; i++) {
        CExpr *p = sqlite3VectorFieldCollExpr(pLeft,i);
        CCollSeq *pColl;
        pKeyInfo->aColl[i] = pColl = sqlite3BinaryCompareCollSeq(pParse,p,pEList->a[i].pExpr);
        if (!sqlite3IsBinary(pColl)) {
          allowBloom = 0;  //tag-202607231411
        }
      }
      if (addrOnce && allowBloom && (pParse->db->dbOptFlags & (1 << (20 - 1))) == 0) {
        I64 regBloom = SqI32(++pParse->nMem);
        addrBloom = sqlite3VdbeAddOp2(v,OP_Blob,10000,regBloom);
        dest.iSDParm2 = regBloom;
        sqlite3VdbeChangeP4(v,addr,pKeyInfo(U8 *),P4_KEYINFO);
        pKeyInfo = 0;
      }
      pCopy = sqlite3SelectDup(pParse->db,pSelect,0);
      if (pParse->db->mallocFailed) {
        rc = 1;
      } else {
        rc = sqlite3Select(pParse,pCopy,&dest);
      }
      sqlite3SelectDelete(pParse->db,pCopy);
      sqlite3DbFree(pParse->db,dest.zAffSdst);
      if (addrBloom) {
        // Remember that location of the Bloom filter in the P3 operand
        //of the OP_Once that began this subroutine. tag-202407032019
        sqlite3VdbeGetOp(v,addrOnce)->p3 = dest.iSDParm2;
        if (dest.iSDParm2 == 0) {
          // If the Bloom filter won't actually be used, keep it small
          sqlite3VdbeGetOp(v,addrBloom)->p1 = 10;
        }
      }
      if (rc) {
        sqlite3KeyInfoUnref(pKeyInfo);
        return;
      }
    }
  } else if (pExpr->x.pList != 0) {
    // Case 2:     expr IN (exprlist)

    //For each expression, build an index key from the evaluation and
    //store it in the temporary table. If <expr> is a column, then use
    //that columns affinity when building index keys. If <expr> is not
    //a column, use numeric affinity.
    U8 affinity;  //Affinity of the LHS of the IN
    CExprList *pList = pExpr->x.pList;
    CExprList_item *pItem;
    I64 r1;
    I64 r2;
    affinity = sqlite3ExprAffinity(pLeft);
    if (affinity <= SQLITE_AFF_NONE) {
      affinity = SQLITE_AFF_BLOB;
    } else if (affinity == SQLITE_AFF_REAL) {
      affinity = SQLITE_AFF_NUMERIC;
    }
    //assert( pKeyInfo!=0 );
    //assert( sqlite3KeyInfoIsWriteable(pKeyInfo) );
    pKeyInfo->aColl[0] = sqlite3ExprCollSeq(pParse,pExpr->pLeft);

    // Loop through each expression in <exprlist>.
    r1 = sqlite3GetTempReg(pParse);
    r2 = sqlite3GetTempReg(pParse);
    for (i = pList->nExpr,pItem = pList->a; i > 0; i--,pItem++) {
      CExpr *pE2 = pItem->pExpr;

      // If the expression is not constant then we will need to
      //disable the test that was generated above that makes sure
      //this code only executes once.  Because for a non-constant
      //expression we need to rerun this code each time.
      if (addrOnce && !sqlite3ExprIsConstant(pParse,pE2)) {
        sqlite3VdbeChangeToNoop(v,addrOnce - 1);
        sqlite3VdbeChangeToNoop(v,addrOnce);
        pExpr->flags &= 0xFDFFFFFF;
        addrOnce = 0;
      }

      // Evaluate the expression and insert it into the temp table
      sqlite3ExprCode(pParse,pE2,r1);
      sqlite3VdbeAddOp4(v,OP_MakeRecord,r1,1,r2,&affinity,1);
      sqlite3VdbeAddOp4Int(v,OP_IdxInsert,iTab,r2,r1,1);
    }
    sqlite3ReleaseTempReg(pParse,r1);
    sqlite3ReleaseTempReg(pParse,r2);
  }
  if (pSig) {
    pSig->bComplete = 1;
  }
  if (pKeyInfo) {
    sqlite3VdbeChangeP4(v,addr,pKeyInfo(U8 *),P4_KEYINFO);
  }
  if (addrOnce) {
    sqlite3VdbeAddOp1(v,OP_NullRow,iTab);
    sqlite3VdbeJumpHere(v,addrOnce);
    // Subroutine return
    //assert( ExprUseYSub(pExpr) );
    //assert( sqlite3VdbeGetOp(v,pExpr->y.sub.iAddr-1)->opcode==OP_BeginSubrtn
    //            || pParse->nErr );
    sqlite3VdbeAddOp3(v,OP_Return,pExpr->y.sub.regReturn,pExpr->y.sub.iAddr,1);
    sqlite3ClearTempRegCache(pParse);
  }
}

//Generate code for scalar subqueries used as a subquery expression
//or EXISTS operator:
//    (SELECT a FROM b)          -- subquery
//    EXISTS (SELECT a FROM b)   -- EXISTS subquery
//The pExpr parameter is the SELECT or EXISTS operator to be coded.
//Return the register that holds the result.  For a multi-column SELECT,
//the result is stored in a contiguous array of registers and the
//return value is the register of the left-most result column.
//Return 0 if an error occurs.
I32 sqlite3CodeSubselect(CParse *pParse, CExpr *pExpr)
{
  U8 *sq_t1;
  I64 addrOnce = 0;  //Address of OP_Once at top of subroutine
  I64 rReg = 0;  //Register storing resulting
  CSelect *pSel;  //SELECT statement to encode
  CSelectDest dest;  //How to deal with SELECT result
  I64 nReg;  //Registers to allocate
  CExpr *pLimit;  //New limit expression

  CVdbe *v = pParse->pVdbe;
  //assert( v!=0 );
  if (pParse->nErr) {
    return 0;
  }
  //assert( pExpr->op==TK_EXISTS || pExpr->op==TK_SELECT );
  //assert( ExprUseXSelect(pExpr) );
  pSel = pExpr->x.pSelect;

  // If this routine has already been coded, then invoke it as a
  //subroutine.
  if ((pExpr->flags & 0x2000000) != 0) {
    sqlite3VdbeExplain(pParse,0,"REUSE SUBQUERY %d",pSel->selId);
    //assert( ExprUseYSub(pExpr) );
    sqlite3VdbeAddOp2(v,OP_Gosub,pExpr->y.sub.regReturn,pExpr->y.sub.iAddr);
    return pExpr->iTable;
  }

  // Begin coding the subroutine
  //assert( !ExprUseYWin(pExpr) );
  //assert( !ExprHasProperty(pExpr, EP_Reduced|EP_TokenOnly) );
  pExpr->flags |= 0x2000000;
  pExpr->y.sub.regReturn = SqI32(++pParse->nMem);
  pExpr->y.sub.iAddr = sqlite3VdbeAddOp2(v,OP_BeginSubrtn,0,pExpr->y.sub.regReturn) + 1;

  // The evaluation of the EXISTS/SELECT must be repeated every time it
  //is encountered if any of the following is true:

  //   *  The right-hand side is a correlated subquery
  //   *  The right-hand side is an expression list containing variables
  //   *  We are inside a trigger

  //If all of the above are false, then we can run this code just once
  //save the results, and reuse the same result on subsequent invocations.
  if (!((pExpr->flags & 64) != 0)) {
    addrOnce = sqlite3VdbeAddOp0(v,OP_Once);
  }

  // For a SELECT, generate code to put the values for all columns of
  //the first row into an array of registers and return the index of
  //the first register.

  //If this is an EXISTS, write an integer 0 (not exists) or 1 (exists)
  //into a register and return that register number.

  //In both cases, the query is augmented with "LIMIT 1".  Any
  //preexisting limit is discarded in place of the new LIMIT 1.
  if (addrOnce) {
    sq_t1 = "";
  } else {
    sq_t1 = "CORRELATED ";
  }
  sqlite3VdbeExplain(pParse,1,"%sSCALAR SUBQUERY %d",sq_t1,pSel->selId);
  if (pExpr->op == SQTK_SELECT) {
    nReg = pSel->pEList->nExpr;
  } else {
    nReg = 1;
  }
  sqlite3SelectDestInit(&dest,0,pParse->nMem + 1);
  pParse->nMem += nReg;
  if (pExpr->op == SQTK_SELECT) {
    dest.eDest = SRT_Mem;
    if ((pSel->selFlags & SF_Distinct) && pSel->pLimit && pSel->pLimit->pRight) {
      // If there is both a DISTINCT and an OFFSET clause, then allocate
      //a separate dest.iSdst array for sqlite3Select() and other
      //routines to populate. In this case results will be copied over
      //into the dest.iSDParm array only after OFFSET processing. This
      //ensures that in the case where OFFSET excludes all rows, the
      //dest.iSDParm array is not left populated with the contents of the
      //last row visited - it should be all NULLs if all rows were
      //excluded by OFFSET.
      dest.iSdst = pParse->nMem + 1;
      pParse->nMem += nReg;
    } else {
      dest.iSdst = dest.iSDParm;
    }
    dest.nSdst = nReg;
    sqlite3VdbeAddOp3(v,OP_Null,0,dest.iSDParm,pParse->nMem);
  } else {
    dest.eDest = SRT_Exists;
    sqlite3VdbeAddOp2(v,OP_Integer,0,dest.iSDParm);
  }
  if (pSel->pLimit) {
    // The subquery already has a limit.  If the pre-existing limit X is
    //not already integer value 1 or 0, then make the new limit X<>0 so that
    //the new limit is either 1 or 0
    CExpr *pLeft = pSel->pLimit->pLeft;
    if (((pLeft->flags & 2048) != 0) == 0 || (pLeft->u.iValue != 1 && pLeft->u.iValue != 0)) {
      Csqlite3 *db = pParse->db;
      pLimit = sqlite3ExprInt32(db,0);
      if (pLimit) {
        pLimit->affExpr = SQLITE_AFF_NUMERIC;
        pLimit = sqlite3PExpr(pParse,SQTK_NE,sqlite3ExprDup(db,pLeft,0),pLimit);
      }
      sqlite3ExprDeferredDelete(pParse,pLeft);
      pSel->pLimit->pLeft = pLimit;
    }
  } else {
    // If there is no limit add a limit of 1. (tag-202611101908)
    pLimit = sqlite3ExprInt32(pParse->db,1);
    pSel->pLimit = sqlite3PExpr(pParse,SQTK_LIMIT,pLimit,0);
  }
  pSel->iLimit = 0;
  if (sqlite3Select(pParse,pSel,&dest)) {
    pExpr->op2 = pExpr->op;
    pExpr->op = SQTK_ERROR;
    return 0;
  }
  pExpr->iTable = rReg = dest.iSDParm;
  if (addrOnce) {
    sqlite3VdbeJumpHere(v,addrOnce);
  }

  if (dest.eDest == SRT_Mem) {
    if (pSel->pPrior != 0 || sqlite3ExprCanReturnSubtype(pParse,pSel->pEList->a[0].pExpr)) {
      //  1.  Always run OP_ClrSubtype on a compound.  The cost is minimal,
      //     it doesn't happen that often, and it is easier than checking
      //     sqlite3ExprCanReturnSubtype() for every arm of the compound.
      // 2.  We only check the first column, because functions cannot take
      //     row-values as an argument and hence other subtypes don't matter
      sqlite3VdbeAddOp1(v,OP_ClrSubtype,rReg);
    }
  }

  // Subroutine return
  //assert( ExprUseYSub(pExpr) );
  //assert( sqlite3VdbeGetOp(v,pExpr->y.sub.iAddr-1)->opcode==OP_BeginSubrtn
  //          || pParse->nErr );
  sqlite3VdbeAddOp3(v,OP_Return,pExpr->y.sub.regReturn,pExpr->y.sub.iAddr,1);
  sqlite3ClearTempRegCache(pParse);
  return rReg;
}

//Expr pIn is an IN(...) expression. This function checks that the
//sub-select on the RHS of the IN() operator has the same number of
//columns as the vector on the LHS. Or, if the RHS of the IN() is not
//a sub-query, that the LHS is a vector of size 1.
I32 sqlite3ExprCheckIN(CParse *pParse, CExpr *pIn)
{
  I64 nVector = sqlite3ExprVectorSize(pIn->pLeft);
  if ((pIn->flags & 4096) != 0 && !pParse->db->mallocFailed) {
    if (nVector != pIn->x.pSelect->pEList->nExpr) {
      sqlite3SubselectError(pParse,pIn->x.pSelect->pEList->nExpr,nVector);
      return 1;
    }
  } else if (nVector != 1) {
    sqlite3VectorErrorMsg(pParse,pIn->pLeft);
    return 1;
  }
  return 0;
}

//Generate code for an IN expression.
//     x IN (SELECT ...)
//     x IN (value, value, ...)
//The left-hand side (LHS) is a scalar or vector expression.  The
//right-hand side (RHS) is an array of zero or more scalar values, or a
//subquery.  If the RHS is a subquery, the number of result columns must
//match the number of columns in the vector on the LHS.  If the RHS is
//a list of values, the LHS must be a scalar.
//The IN operator is true if the LHS value is contained within the RHS.
//The result is false if the LHS is definitely not in the RHS.  The
//result is NULL if the presence of the LHS in the RHS cannot be
//determined due to NULLs.
//This routine generates code that jumps to destIfFalse if the LHS is not
//contained within the RHS.  If due to NULLs we cannot determine if the LHS
//is contained in the RHS then jump to destIfNull.  If the LHS is contained
//within the RHS then fall through.
//See the separate in-operator.md documentation file in the canonical
//SQLite source tree for additional information.
U0 sqlite3ExprCodeIN(CParse *pParse, CExpr *pExpr, I32 destIfFalse, I32 destIfNull)
{
  I32 *sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I32 rRhsHasNull = 0;  //Register that is true if RHS contains NULL values
  I64 eType;  //Type of the RHS
  I64 rLhs;  //Register(s) holding the LHS values
  CVdbe *v;  //Statement under construction
  I32 *aiMap = 0;  //Map from vector field to index column
  U8 *zAff = 0;  //Affinity string for comparisons
  I64 nVector;  //Size of vectors for this IN operator
  I32 iDummy;  //Dummy parameter to exprCodeVector()
  CExpr *pLeft;  //The LHS of the IN operator
  I64 i;  //loop counter
  I64 destStep2;  //Where to jump when NULLs seen in step 2
  I64 destStep6 = 0;  //Start of code for Step 6
  I64 addrTruthOp;  //Address of opcode that determines the IN is true
  I64 destNotNull;  //Jump here if a comparison is not true in step 6
  I64 addrTop;  //Top of the step-6 loop
  I32 iTab = 0;  //Index to use
  I64 okConstFactor = pParse->okConstFactor;

  //assert( !ExprHasVVAProperty(pExpr,EP_Immutable) );
  pLeft = pExpr->pLeft;
  if (sqlite3ExprCheckIN(pParse,pExpr)) {
    return;
  }
  zAff = exprINAffinity(pParse,pExpr);
  nVector = sqlite3ExprVectorSize(pExpr->pLeft);
  aiMap = sqlite3DbMallocZero(pParse->db,nVector*4)(I32 *);
  if (pParse->db->mallocFailed) {
    goto sqlite3ExprCodeIN_oom_error;
  }

  // Attempt to compute the RHS. After this step, if anything other than
  //IN_INDEX_NOOP is returned, the table opened with cursor iTab
  //contains the values that make up the RHS. If IN_INDEX_NOOP is returned,
  //the RHS has not yet been coded.
  v = pParse->pVdbe;
  //assert( v!=0 );  //OOM detected prior to this routine
  if (destIfFalse == destIfNull) {
    sq_t1 = 0;
  } else {
    sq_t1 = &rRhsHasNull;
  }
  eType = sqlite3FindInIndex(pParse,pExpr,IN_INDEX_MEMBERSHIP | IN_INDEX_NOOP_OK,sq_t1,aiMap,&iTab);

  //assert( pParse->nErr || nVector==1 || eType==IN_INDEX_EPH
  //       || eType==IN_INDEX_INDEX_ASC || eType==IN_INDEX_INDEX_DESC
  //  );

  // Code the LHS, the <expr> from "<expr> IN (...)". If the LHS is a
  //vector, then it is stored in an array of nVector registers starting
  //at r1.

  //sqlite3FindInIndex() might have reordered the fields of the LHS vector
  //so that the fields are in the same order as an existing index.   The
  //aiMap[] array contains a mapping from the original LHS field order to
  //the field order that matches the RHS index.

  //Avoid factoring the LHS of the IN(...) expression out of the loop,
  //even if it is constant, as OP_Affinity may be used on the register
  //by code generated below.
  //assert( pParse->okConstFactor==okConstFactor );
  pParse->okConstFactor = 0;
  rLhs = exprCodeVector(pParse,pLeft,&iDummy);
  pParse->okConstFactor = okConstFactor & 0x1;

  // If sqlite3FindInIndex() did not find or create an index that is
  //suitable for evaluating the IN operator, then evaluate using a
  //sequence of comparisons.

  //This is step (1) in the in-operator.md optimized algorithm.
  if (eType == IN_INDEX_NOOP) {
    CExprList *pList;
    CCollSeq *pColl;
    I64 labelOk = sqlite3VdbeMakeLabel(pParse);
    I64 r2;
    I32 regToFree;
    I64 regCkNull = 0;
    I64 ii;
    //assert( nVector==1 );
    //assert( ExprUseXList(pExpr) );
    pList = pExpr->x.pList;
    pColl = sqlite3ExprCollSeq(pParse,pExpr->pLeft);
    if (destIfNull != destIfFalse) {
      regCkNull = sqlite3GetTempReg(pParse);
      sqlite3VdbeAddOp3(v,OP_BitAnd,rLhs,rLhs,regCkNull);
    }
    for (ii = 0; ii < pList->nExpr; ii++) {
      r2 = sqlite3ExprCodeTemp(pParse,pList->a[ii].pExpr,&regToFree);
      if (regCkNull && sqlite3ExprCanBeNull(pList->a[ii].pExpr)) {
        sqlite3VdbeAddOp3(v,OP_BitAnd,regCkNull,r2,regCkNull);
      }
      sqlite3ReleaseTempReg(pParse,regToFree);
      if (ii < pList->nExpr - 1 || destIfNull != destIfFalse) {
        I64 op;
        if (rLhs != r2) {
          sq_t2 = OP_Eq;
        } else {
          sq_t2 = OP_NotNull;
        }
        op = sq_t2;
        sqlite3VdbeAddOp4(v,op,rLhs,labelOk,r2,pColl(U8 *),P4_COLLSEQ);
        sqlite3VdbeChangeP5(v,zAff[0]);
      } else {
        if (rLhs != r2) {
          sq_t3 = OP_Ne;
        } else {
          sq_t3 = OP_IsNull;
        }
        op = sq_t3;
        //assert( destIfNull==destIfFalse );
        sqlite3VdbeAddOp4(v,op,rLhs,destIfFalse,r2,pColl(U8 *),P4_COLLSEQ);
        sqlite3VdbeChangeP5(v,zAff[0] | SQLITE_JUMPIFNULL);
      }
    }
    if (regCkNull) {
      sqlite3VdbeAddOp2(v,OP_IsNull,regCkNull,destIfNull);
      sqlite3VdbeGoto(v,destIfFalse);
    }
    sqlite3VdbeResolveLabel(v,labelOk);
    sqlite3ReleaseTempReg(pParse,regCkNull);
    goto sqlite3ExprCodeIN_finished;
  }

  if (eType != IN_INDEX_ROWID) {
    // If this IN operator will use an index, then the order of columns in the
    //vector might be different from the order in the index.  In that case,
    //we need to reorder the LHS values to be in index order.  Run Affinity
    //before reordering the columns, so that the affinity is correct.
    if (nVector == 1) {
      I64 aff = zAff[0];
      if (aff >= SQLITE_AFF_TEXT && aff != sqlite3ExprAffinity(pLeft)) {
        // The OP_Affinity below may change the value. In this case, create a
        //copy of rLhs to run OP_Affinity on, in case the original register
        //is used again (e.g. if it is TK_AGG_COLUMN).
        I64 rTmp = sqlite3GetTempReg(pParse);
        sqlite3VdbeAddOp3(v,OP_Copy,rLhs,rTmp,0);
        rLhs = rTmp;
        sqlite3VdbeAddOp4(v,OP_Affinity,rLhs,1,0,zAff,1);
      }
    } else {
      sqlite3VdbeAddOp4(v,OP_Affinity,rLhs,nVector,0,zAff,nVector);
    }

    for (i = 0; i < nVector && aiMap[i] == i; i++) {
    }  //Are LHS fields reordered?
    if (i != nVector) {
      // Need to reorder the LHS fields according to aiMap
      I64 rLhsOrig = rLhs;
      rLhs = sqlite3GetTempRange(pParse,nVector);
      for (i = 0; i < nVector; i++) {
        sqlite3VdbeAddOp3(v,OP_Copy,rLhsOrig + i,rLhs + aiMap[i],0);
      }
    }
  }

  // Step 2: Check to see if the LHS contains any NULL columns.  If the
  //LHS does contain NULLs then the result must be either FALSE or NULL.
  //We will then skip the binary search of the RHS.
  if (destIfNull == destIfFalse) {
    destStep2 = destIfFalse;
  } else {
    destStep2 = destStep6 = sqlite3VdbeMakeLabel(pParse);
  }
  for (i = 0; i < nVector; i++) {
    CExpr *p = sqlite3VectorFieldSubexpr(pExpr->pLeft,i);
    if (pParse->nErr) {
      goto sqlite3ExprCodeIN_oom_error;
    }
    if (sqlite3ExprCanBeNull(p)) {
      sqlite3VdbeAddOp2(v,OP_IsNull,rLhs + aiMap[i],destStep2);
    }
  }

  // Step 3.  The LHS is now known to be non-NULL.  Do the binary search
  //of the RHS using the LHS as a probe.  If found, the result is
  //true.
  if (eType == IN_INDEX_ROWID) {
    // In this case, the RHS is the ROWID of table b-tree and so we also
    //know that the RHS is non-NULL.  Hence, we combine steps 3 and 4
    //into a single opcode.
    //assert( nVector==1 );
    sqlite3VdbeAddOp3(v,OP_SeekRowid,iTab,destIfFalse,rLhs);
    addrTruthOp = sqlite3VdbeAddOp0(v,OP_Goto);  //Return True
  } else {
    if (destIfFalse == destIfNull) {
      // Combine Step 3 and Step 5 into a single opcode
      if ((pExpr->flags & 0x2000000) != 0) {
        CVdbeOp *pOp = sqlite3VdbeGetOp(v,pExpr->y.sub.iAddr);
        //assert( pOp->opcode==OP_Once || pParse->nErr );
        if (pOp->p3 > 0) {
          // tag-202407032019
          //assert( OptimizationEnabled(pParse->db, SQLITE_BloomFilter)
          //                 || pParse->nErr );
          sqlite3VdbeAddOp4Int(v,OP_Filter,pOp->p3,destIfFalse,rLhs,nVector);
        }
      }
      sqlite3VdbeAddOp4Int(v,OP_NotFound,iTab,destIfFalse,rLhs,nVector);
      goto sqlite3ExprCodeIN_finished;
    }
    // Ordinary Step 3, for the case where FALSE and NULL are distinct
    addrTruthOp = sqlite3VdbeAddOp4Int(v,OP_Found,iTab,0,rLhs,nVector);
  }

  // Step 4.  If the RHS is known to be non-NULL and we did not find
  //an match on the search above, then the result must be FALSE.
  if (rRhsHasNull && nVector == 1) {
    sqlite3VdbeAddOp2(v,OP_NotNull,rRhsHasNull,destIfFalse);
  }

  // Step 5.  If we do not care about the difference between NULL and
  //FALSE, then just return false.
  if (destIfFalse == destIfNull) {
    sqlite3VdbeGoto(v,destIfFalse);
  }

  // Step 6: Loop through rows of the RHS.  Compare each row to the LHS.
  //If any comparison is NULL, then the result is NULL.  If all
  //comparisons are FALSE then the final result is FALSE.

  //For a scalar LHS, it is sufficient to check just the first row
  //of the RHS.
  if (destStep6) {
    sqlite3VdbeResolveLabel(v,destStep6);
  }
  if (eType == IN_INDEX_INDEX_DESC && nVector == 1) {
    addrTop = sqlite3VdbeAddOp2(v,OP_Last,iTab,destIfFalse);
  } else {
    addrTop = sqlite3VdbeAddOp2(v,OP_Rewind,iTab,destIfFalse);
  }
  if (nVector > 1) {
    destNotNull = sqlite3VdbeMakeLabel(pParse);
  } else {
    // For nVector==1, combine steps 6 and 7 by immediately returning
    //FALSE if the first comparison is not NULL
    destNotNull = destIfFalse;
  }
  for (i = 0; i < nVector; i++) {
    I64 r3 = sqlite3GetTempReg(pParse);
    p = sqlite3VectorFieldCollExpr(pLeft,i);
    if ((pExpr->flags & 4096) != 0) {
      CExpr *pRhs = pExpr->x.pSelect->pEList->a[i].pExpr;
      pColl = sqlite3BinaryCompareCollSeq(pParse,p,pRhs);
    } else {
      // If the RHS of the IN(...) expression are scalar expressions, do
      //not consider their collation sequences. The documentation says
      //"The collating sequence used for expressions of the form "x IN (y, z,
      //...)" is the collating sequence of x.".
      pColl = sqlite3ExprCollSeq(pParse,p);
    }
    sqlite3VdbeAddOp3(v,OP_Column,iTab,aiMap[i],r3);
    sqlite3VdbeAddOp4(v,OP_Ne,rLhs + aiMap[i],destNotNull,r3,pColl(U8 *),P4_COLLSEQ);
    sqlite3ReleaseTempReg(pParse,r3);
  }
  sqlite3VdbeAddOp2(v,OP_Goto,0,destIfNull);
  if (nVector > 1) {
    sqlite3VdbeResolveLabel(v,destNotNull);
    sqlite3VdbeAddOp2(v,OP_Next,iTab,addrTop + 1);

    // Step 7:  If we reach this point, we know that the result must
    //be false.
    sqlite3VdbeAddOp2(v,OP_Goto,0,destIfFalse);
  }

  // Jumps here in order to return true.
  sqlite3VdbeJumpHere(v,addrTruthOp);

sqlite3ExprCodeIN_finished:
sqlite3ExprCodeIN_oom_error:
  sqlite3DbFree(pParse->db,aiMap);
  sqlite3DbFree(pParse->db,zAff);
}

//Generate an instruction that will put the floating point
//value described by z[0..n-1] into register iMem.
//The z[] string will probably not be zero-terminated.  But the
//z[n] character is guaranteed to be something that does not look
//like the continuation of the number.
U0 codeReal(CVdbe *v, U8 *z, I32 negateFlag, I32 iMem)
{
  if (z != 0) {
    F64 value;
    sqlite3AtoF(z,&value);
    //assert( !sqlite3IsNaN(value) );  //The new AtoF never returns NaN
    if (negateFlag) {
      value = -value;
    }
    sqlite3VdbeAddDouble(v,iMem,value);
  }
}

//Generate an instruction that will put the integer describe by
//text z[0..n-1] into register iMem.
//Expr.u.zToken is always UTF8 and zero-terminated.
U0 codeInteger(CParse *pParse, CExpr *pExpr, I32 negFlag, I32 iMem)
{
  U8 *sq_t1;
  CVdbe *v = pParse->pVdbe;
  if (pExpr->flags & EP_IntValue) {
    I64 i = pExpr->u.iValue;
    //assert( i>=0 );
    if (negFlag) {
      i = -i;
    }
    sqlite3VdbeAddOp2(v,OP_Integer,i,iMem);
  } else {
    I64 c;
    I64 value;
    U8 *z = pExpr->u.zToken;
    //assert( z!=0 );
    c = sqlite3DecOrHexToI64(z,&value);
    if ((c == 3 && !negFlag) || c == 2 || (negFlag && value == SMALLEST_INT64)) {
      if (sqlite3_strnicmp(z,"0x",2) == 0) {
        if (negFlag) {
          sq_t1 = "-";
        } else {
          sq_t1 = "";
        }
        sqlite3ErrorMsg(pParse,"hex literal too big: %s%#T",sq_t1,pExpr);
      } else {
        codeReal(v,z,negFlag,iMem);
      }
    } else {
      if (negFlag) {
        if (c == 3) {
          value = SMALLEST_INT64;
        } else {
          value = -value;
        }
      }
      sqlite3VdbeAddInt64(v,iMem,value);
    }
  }
}

// Generate code that will load into register regOut a value that is
//appropriate for the iIdxCol-th column of index pIdx.
U0 sqlite3ExprCodeLoadIndexColumn(CParse *pParse, CIndex *pIdx, I32 iTabCur, I32 iIdxCol,
    I32 regOut)
{
  I64 iTabCol = pIdx->aiColumn[iIdxCol];
  if (iTabCol == XN_EXPR) {
    //assert( pIdx->aColExpr );
    //assert( pIdx->aColExpr->nExpr>iIdxCol );
    pParse->iSelfTab = iTabCur + 1;
    sqlite3ExprCodeCopy(pParse,pIdx->aColExpr->a[iIdxCol].pExpr,regOut);
    pParse->iSelfTab = 0;
  } else {
    sqlite3ExprCodeGetColumnOfTable(pParse->pVdbe,pIdx->pTable,iTabCur,iTabCol,regOut);
  }
}

//Generate code that will compute the value of generated column pCol
//and store the result in register regOut
U0 sqlite3ExprCodeGeneratedColumn(CParse *pParse, CTable *pTab, CColumn *pCol, I32 regOut)
{
  I64 iAddr;
  CVdbe *v = pParse->pVdbe;
  I64 nErr = pParse->nErr;
  //assert( v!=0 );
  //assert( pParse->iSelfTab!=0 );
  // Limit the depth of generated columns that depend on other generated
  //columns, to avoid a stack overflow.
  if (pParse->nNestSel >= pParse->db->aLimit[SQLITE_LIMIT_EXPR_DEPTH]) {
    sqlite3ErrorMsg(pParse,"generated columns nested too deep");
    pParse->db->errByteOffset = -1;
    return;
  }
  pParse->nNestSel++;
  if (pParse->iSelfTab > 0) {
    iAddr = sqlite3VdbeAddOp3(v,OP_IfNullRow,pParse->iSelfTab - 1,0,regOut);
  } else {
    iAddr = 0;
  }
  sqlite3ExprCodeCopy(pParse,sqlite3ColumnExpr(pTab,pCol),regOut);
  if ((pCol->colFlags & COLFLAG_VIRTUAL) != 0 && (pTab->tabFlags & TF_Strict) != 0) {
    I64 p3 = 2 + SqI32(pCol - pTab->aCol);
    sqlite3MayAbort(pParse);
    sqlite3VdbeAddOp4(v,OP_TypeCheck,regOut,1,p3,pTab(U8 *),P4_TABLE);
  } else if (pCol->affinity >= SQLITE_AFF_TEXT) {
    sqlite3VdbeAddOp4(v,OP_Affinity,regOut,1,0,&pCol->affinity,1);
  }
  if (iAddr) {
    sqlite3VdbeJumpHere(v,iAddr);
  }
  if (pParse->nErr > nErr) {
    pParse->db->errByteOffset = -1;
  }
  pParse->nNestSel--;
  //assert( pParse->nNestSel>=0 );
}

//Generate code to extract the value of the iCol-th column of a table.
U0 sqlite3ExprCodeGetColumnOfTable(CVdbe *v, CTable *pTab, I32 iTabCur, I32 iCol, I32 regOut)
{
  CColumn *pCol;
  //assert( v!=0 );
  //assert( pTab!=0 );
  //assert( iCol!=XN_EXPR );
  if (iCol < 0 || iCol == pTab->iPKey) {
    sqlite3VdbeAddOp2(v,OP_Rowid,iTabCur,regOut);
  } else {
    I64 x;
    if (0) {
      x = iCol;
      sqlite3VdbeAddOp3(v,OP_VColumn,iTabCur,x,regOut);
      return;
    } else if ((pCol = &pTab->aCol[iCol])->colFlags & COLFLAG_VIRTUAL) {
      CParse *pParse = sqlite3VdbeParser(v);
      if (pCol->colFlags & COLFLAG_BUSY) {
        sqlite3ErrorMsg(pParse,"generated column loop on \"%s\"",pCol->zCnName);
      } else {
        I64 savedSelfTab = pParse->iSelfTab;
        pCol->colFlags |= COLFLAG_BUSY;
        pParse->iSelfTab = iTabCur + 1;
        sqlite3ExprCodeGeneratedColumn(pParse,pTab,pCol,regOut);
        pParse->iSelfTab = savedSelfTab;
        pCol->colFlags &= -257;
      }
      return;
    } else if (!((pTab->tabFlags & 128) == 0)) {
      x = sqlite3TableColumnToIndex(sqlite3PrimaryKeyIndex(pTab),iCol);
    } else {
      x = sqlite3TableColumnToStorage(pTab,SqI16(iCol));
    }
    sqlite3VdbeAddOp3(v,OP_Column,iTabCur,x,regOut);
    sqlite3ColumnDefault(v,pTab,iCol,regOut);
  }
}

//Generate code that will extract the iColumn-th column from
//table pTab and store the column value in register iReg.
//There must be an open cursor to pTab in iTable when this routine
//is called.  If iColumn<0 then code is generated that extracts the rowid.
I32 sqlite3ExprCodeGetColumn(CParse *pParse, CTable *pTab, I32 iColumn, I32 iTable, I32 iReg, U8 p5)
{
  //assert( pParse->pVdbe!=0 );
  //assert( (p5 & (OPFLAG_NOCHNG|OPFLAG_TYPEOFARG|OPFLAG_LENGTHARG))==p5 );
  //assert( IsVirtual(pTab) || (p5 & OPFLAG_NOCHNG)==0 );
  sqlite3ExprCodeGetColumnOfTable(pParse->pVdbe,pTab,iTable,iColumn,iReg);
  if (p5) {
    CVdbeOp *pOp = sqlite3VdbeGetLastOp(pParse->pVdbe);
    if (pOp->opcode == OP_Column) {
      pOp->p5 = p5;
    }
    if (pOp->opcode == OP_VColumn) {
      pOp->p5 = p5 & OPFLAG_NOCHNG;
    }
  }
  return iReg;
}

//Generate code to move content from registers iFrom...iFrom+nReg-1
//over to iTo..iTo+nReg-1.
U0 sqlite3ExprCodeMove(CParse *pParse, I32 iFrom, I32 iTo, I32 nReg)
{
  sqlite3VdbeAddOp3(pParse->pVdbe,OP_Move,iFrom,iTo,nReg);
}

//Convert a scalar expression node to a TK_REGISTER referencing
//register iReg.  The caller must ensure that iReg already contains
//the correct value for the expression.
U0 sqlite3ExprToRegister(CExpr *pExpr, I32 iReg)
{
  CExpr *p = sqlite3ExprSkipCollateAndLikely(pExpr);
  if (p == 0) {
    return;
  }
  if (p->op == SQTK_REGISTER) {
    //assert( p->iTable==iReg );
  } else {
    p->op2 = p->op;
    p->op = SQTK_REGISTER;
    p->iTable = iReg;
    p->flags &= 0xFFFFDFFF;
  }
}

//Evaluate an expression (either a vector or a scalar expression) and store
//the result in contiguous temporary registers.  Return the index of
//the first register used to store the result.
//If the returned result register is a temporary scalar, then also write
//that register number into *piFreeable.  If the returned result register
//is not a temporary or if the expression is a vector set *piFreeable
//to 0.
I32 exprCodeVector(CParse *pParse, CExpr *p, I32 *piFreeable)
{
  I64 iResult;
  I64 nResult = sqlite3ExprVectorSize(p);
  if (nResult == 1) {
    iResult = sqlite3ExprCodeTemp(pParse,p,piFreeable);
  } else {
    *piFreeable = 0;
    if (p->op == SQTK_SELECT) {
      iResult = sqlite3CodeSubselect(pParse,p);
    } else {
      I64 i;
      iResult = pParse->nMem + 1;
      pParse->nMem += nResult;
      //assert( ExprUseXList(p) );
      for (i = 0; i < nResult; i++) {
        sqlite3ExprCodeFactorable(pParse,p->x.pList->a[i].pExpr,i + iResult);
      }
    }
  }
  return iResult;
}

//If the last opcode is a OP_Copy, then set the do-not-merge flag (p5)
//so that a subsequent copy will not be merged into this one.
U0 setDoNotMergeFlagOnCopy(CVdbe *v)
{
  if (sqlite3VdbeGetLastOp(v)->opcode == OP_Copy) {
    sqlite3VdbeChangeP5(v,1);  //Tag trailing OP_Copy as not mergeable
  }
}

//Generate code to implement special SQL functions that are implemented
//in-line rather than by using the usual callbacks.
I32 exprCodeInlineFunction(CParse *pParse, CExprList *pFarg, I32 iFuncId, I32 target)
{
  U8 *sq_t1;
  I64 nFarg;
  CVdbe *v = pParse->pVdbe;
  //assert( v!=0 );
  //assert( pFarg!=0 );
  nFarg = pFarg->nExpr;
  //assert( nFarg>0 );  //All in-line functions have at least one argument
  switch (iFuncId) {
    case INLINEFUNC_coalesce:
    {
      // Attempt a direct implementation of the built-in COALESCE() and
      //IFNULL() functions.  This avoids unnecessary evaluation of
      //arguments past the first non-NULL argument.
      I64 endCoalesce = sqlite3VdbeMakeLabel(pParse);
      I64 i;
      //assert( nFarg>=2 );
      sqlite3ExprCode(pParse,pFarg->a[0].pExpr,target);
      for (i = 1; i < nFarg; i++) {
        sqlite3VdbeAddOp2(v,OP_NotNull,target,endCoalesce);
        sqlite3ExprCode(pParse,pFarg->a[i].pExpr,target);
      }
      setDoNotMergeFlagOnCopy(v);
      sqlite3VdbeResolveLabel(v,endCoalesce);
      break;
    }
    case INLINEFUNC_iif:
    {
      CExpr caseExpr;
      MemSet(&caseExpr,0,sizeof(CExpr));
      caseExpr.op = SQTK_CASE;
      caseExpr.x.pList = pFarg;
      return sqlite3ExprCodeTarget(pParse,&caseExpr,target);
    }

    default:
    {
      // The UNLIKELY() function is a no-op.  The result is the value
      //of the first argument.
      //assert( nFarg==1 || nFarg==2 );
      target = sqlite3ExprCodeTarget(pParse,pFarg->a[0].pExpr,target);
      break;
    }

    case INLINEFUNC_expr_compare:
    {
      // Compare two expressions using sqlite3ExprCompare()
      //assert( nFarg==2 );
      sqlite3VdbeAddOp2(v,OP_Integer,sqlite3ExprCompare(0,pFarg->a[0].pExpr,pFarg->a[1].pExpr,-1),
          target);
      break;
    }

    case INLINEFUNC_expr_implies_expr:
    {
      // Compare two expressions using sqlite3ExprImpliesExpr()
      //assert( nFarg==2 );
      sqlite3VdbeAddOp2(v,OP_Integer,sqlite3ExprImpliesExpr(pParse,pFarg->a[0].pExpr,
          pFarg->a[1].pExpr,-1),target);
      break;
    }

    case INLINEFUNC_implies_nonnull_row:
    {
      // Result of sqlite3ExprImpliesNonNullRow()
      CExpr *pA1;
      //assert( nFarg==2 );
      pA1 = pFarg->a[1].pExpr;
      if (pA1->op == SQTK_COLUMN) {
        sqlite3VdbeAddOp2(v,OP_Integer,sqlite3ExprImpliesNonNullRow(pFarg->a[0].pExpr,pA1->iTable,
            1),target);
      } else {
        sqlite3VdbeAddOp2(v,OP_Null,0,target);
      }
      break;
    }

    case INLINEFUNC_affinity:
    {
      // The AFFINITY() function evaluates to a string that describes
      //the type affinity of the argument.  This is used for testing of
      //the SQLite type logic.
      U8 *azAff[6];
      azAff[0] = "blob";
      azAff[1] = "text";
      azAff[2] = "numeric";
      azAff[3] = "integer";
      azAff[4] = "real";
      azAff[5] = "flexnum";
      I64 aff;
      //assert( nFarg==1 );
      aff = sqlite3ExprAffinity(pFarg->a[0].pExpr);
      //assert( aff<=SQLITE_AFF_NONE
      //           || (aff>=SQLITE_AFF_BLOB && aff<=SQLITE_AFF_FLEXNUM) );
      if (aff <= SQLITE_AFF_NONE) {
        sq_t1 = "none";
      } else {
        sq_t1 = azAff[aff - SQLITE_AFF_BLOB];
      }
      sqlite3VdbeLoadString(v,target,sq_t1);
      break;
    }
    // !defined(SQLITE_UNTESTABLE)
  }
  return target;
}

//Expression Node callback for sqlite3ExprCanReturnSubtype().  If
//pExpr is able to return a subtype, set pWalker->eCode and abort
//the search.  If pExpr can never return a subtype, prune search.
//The only expressions that can return a subtype are:
//   1.  A function, including an aggregate function
//   2.  The no-op "+" operator
//   3.  A CASE...END expression
//   4.  A CAST() expression
//   5.  A "expr COLLATE colseq" expression.
//For any other kind of expression, prune the search.
//For case 1, the expression can yield a subtype if the function has
//the SQLITE_RESULT_SUBTYPE property.  Functions can also return
//a subtype (via sqlite3_result_value()) if any of the arguments can
//return a subtype.
//In all cases 1 through 5, the expression might also return a subtype
//if any operand can return a subtype.
I32 exprNodeCanReturnSubtype(CWalker *pWalker, CExpr *pExpr)
{
  I64 n;
  CFuncDef *pDef;
  Csqlite3 *db;
  if (pExpr->op == SQTK_CASE || pExpr->op == SQTK_UPLUS || pExpr->op == SQTK_COLLATE ||
      pExpr->op == SQTK_CAST) {
    return WRC_Continue;
  }
  if (pExpr->op != SQTK_FUNCTION && pExpr->op != SQTK_AGG_FUNCTION) {
    return WRC_Prune;
  }
  //assert( ExprUseXList(pExpr) );
  db = pWalker->pParse->db;
  if (pExpr->x.pList) {
    n = pExpr->x.pList->nExpr;
  } else {
    n = 0;
  }
  pDef = sqlite3FindFunction(db,pExpr->u.zToken,n,db->enc,0);

  //assert( pDef!=0 );
  if ((pDef->funcFlags & SQLITE_RESULT_SUBTYPE) != 0) {
    pWalker->eCode = 1;
    return WRC_Abort;
  }
  return WRC_Continue;
}

//Return TRUE if expression pExpr is able to return a subtype.
//A TRUE return does not guarantee that a subtype will be returned.
//It only indicates that a subtype return is possible.  False positives
//are acceptable as they only disable an optimization.  False negatives,
//on the other hand, can lead to incorrect answers.
I32 sqlite3ExprCanReturnSubtype(CParse *pParse, CExpr *pExpr)
{
  CWalker w;
  MemSet(&w,0,sizeof(CWalker));
  w.pParse = pParse;
  w.xExprCallback = &exprNodeCanReturnSubtype;
  sqlite3WalkExpr(&w,pExpr);
  return w.eCode;
}

//Return 0 iff the expression in IndexedExpr object p is identical to
//expression pExpr, and the affinity is such that an entry read from
//the index may be substituted for pExpr in any context. Otherwise
//return non-zero.
I32 indexedExprCompare(CIndexedExpr *p, CExpr *pExpr, I32 iDataCur)
{
  I64 exprAff;
  if (sqlite3ExprCompare(0,pExpr,p->pExpr,iDataCur) != 0) {
    return 1;
  }
  //assert( p->aff>=SQLITE_AFF_BLOB && p->aff<=SQLITE_AFF_NUMERIC );
  exprAff = sqlite3ExprAffinity(pExpr);
  if ((exprAff <= SQLITE_AFF_BLOB && p->aff != SQLITE_AFF_BLOB) || (exprAff == SQLITE_AFF_TEXT &&
      p->aff != SQLITE_AFF_TEXT) || (exprAff >= SQLITE_AFF_NUMERIC &&
          p->aff != SQLITE_AFF_NUMERIC)) {
    // Affinity mismatch on a generated column
    return 1;
  }
  return 0;
}

//Check to see if pExpr is one of the indexed expressions on pParse->pIdxEpr.
//If it is, then resolve the expression by reading from the index and
//return the register into which the value has been read.  If pExpr is
//not an indexed expression, then return negative.
I32 sqlite3IndexedExprLookup(CParse *pParse, CExpr *pExpr, I32 target)
{
  CIndexedExpr *p;
  CVdbe *v;

  for (p = pParse->pIdxEpr; p; p = p->pIENext) {
    I64 iDataCur = p->iDataCur;
    if (iDataCur < 0) {
      continue;
    }
    if (pParse->iSelfTab) {
      if (p->iDataCur != pParse->iSelfTab - 1) {
        continue;
      }
      iDataCur = -1;
    }
    if (indexedExprCompare(p,pExpr,iDataCur) != 0) {
      continue;
    }

    // Functions that might set a subtype should not be replaced by the
    //value taken from an expression index if they are themselves an
    //argument to another scalar function or aggregate.
    //https://sqlite.org/forum/forumpost/68d284c86b082c3e
    if ((pExpr->flags & 0x80000000) != 0 && sqlite3ExprCanReturnSubtype(pParse,pExpr)) {
      continue;
    }

    // Do not read the value from an index if the expression is a constant.
    //This prevents an attempt to use an index value outside of the loop that
    //uses the index. (Bugs 2026-10-11T19:26:40Z and 2026-11-03T02:12:43Z).
    if (sqlite3ExprIsConstant(pParse,pExpr)) {
      return -1;
    }

    v = pParse->pVdbe;
    //assert( v!=0 );
    if (p->bMaybeNullRow) {
      // The value of pExpr should be computed from the original expression,
      //not from the index, if the index might be on a NULL row due to an
      //outer join.
      I64 addr = sqlite3VdbeCurrentAddr(v);
      sqlite3VdbeAddOp3(v,OP_IfNullRow,p->iIdxCur,addr + 3,target);
      sqlite3VdbeAddOp3(v,OP_Column,p->iIdxCur,p->iIdxCol,target);
      sqlite3VdbeGoto(v,0);
      p = pParse->pIdxEpr;
      pParse->pIdxEpr = 0;
      sqlite3ExprCode(pParse,pExpr,target);
      pParse->pIdxEpr = p;
      sqlite3VdbeJumpHere(v,addr + 2);
    } else {
      sqlite3VdbeAddOp3(v,OP_Column,p->iIdxCur,p->iIdxCol,target);
    }
    return target;
  }
  return -1;  //Not found
}

//Expression pExpr is guaranteed to be a TK_COLUMN or equivalent. This
//function checks the Parse.pIdxPartExpr list to see if this column
//can be replaced with a constant value. If so, it generates code to
//put the constant value in a register (ideally, but not necessarily,
//register iTarget) and returns the register number.
//Or, if the TK_COLUMN cannot be replaced by a constant, zero is
//returned.
I32 exprPartidxExprLookup(CParse *pParse, CExpr *pExpr, I32 iTarget)
{
  CIndexedExpr *p;
  for (p = pParse->pIdxPartExpr; p; p = p->pIENext) {
    if (pExpr->iColumn == p->iIdxCol && pExpr->iTable == p->iDataCur) {
      CVdbe *v = pParse->pVdbe;
      I64 addr = 0;
      I64 ret;
      I64 okConstFactor = pParse->okConstFactor;

      if (p->bMaybeNullRow) {
        // OP_IfNullRow can overwrite the result register with NULL, so the
        //value must be recomputed each time, not factored out.
        addr = sqlite3VdbeAddOp1(v,OP_IfNullRow,p->iIdxCur);
        pParse->okConstFactor = 0;
      }
      ret = sqlite3ExprCodeTarget(pParse,p->pExpr,iTarget);
      sqlite3VdbeAddOp4(pParse->pVdbe,OP_Affinity,ret,1,0,&p->aff,1);
      if (sqlite3ExprCanReturnSubtype(pParse,p->pExpr)) {
        // If the expression value may have a sub-type, clear it. Values
        //read from columns do not have subtypes.
        sqlite3VdbeAddOp1(pParse->pVdbe,OP_ClrSubtype,ret);
      }
      if (addr) {
        pParse->okConstFactor = okConstFactor & 0x1;
        sqlite3VdbeJumpHere(v,addr);
        sqlite3VdbeChangeP3(v,addr,ret);
      }
      return ret;
    }
  }
  return 0;
}

//Generate code that evaluates an AND or OR operator leaving a
//boolean result in a register.  pExpr is the AND/OR expression.
//Store the result in the "target" register.  Use short-circuit
//evaluation to avoid computing both operands, if possible.
//The code generated might require the use of a temporary register.
//If it does, then write the number of that temporary register
//into *pTmpReg.  If not, leave *pTmpReg unchanged.
I32 exprCodeTargetAndOr(CParse *pParse, CExpr *pExpr, I32 target, I32 *pTmpReg)
{
  I64 op;  //The opcode.  TK_AND or TK_OR
  I64 skipOp;  //Opcode for the branch that skips one operand
  I64 addrSkip;  //Branch instruction that skips one of the operands
  I64 regSS = 0;  //Register holding computed operand when other omitted
  I64 r1;
  I64 r2;  //Registers for left and right operands, respectively
  CExpr *pAlt;  //Alternative, simplified expression
  CVdbe *v;  //statement being coded

  //assert( pExpr!=0 );
  op = pExpr->op;
  //assert( op==TK_AND || op==TK_OR );
  //assert( TK_AND==OP_And );
  //assert( TK_OR==OP_Or );
  //assert( pParse->pVdbe!=0 );
  v = pParse->pVdbe;
  pAlt = sqlite3ExprSimplifiedAndOr(pExpr);
  if (pAlt != pExpr) {
    r1 = sqlite3ExprCodeTarget(pParse,pAlt,target);
    sqlite3VdbeAddOp3(v,OP_And,r1,r1,target);
    return target;
  }
  if (op == SQTK_AND) {
    skipOp = OP_IfNot;
  } else {
    skipOp = OP_If;
  }
  if (exprEvalRhsFirst(pExpr)) {
    // Compute the right operand first.  Skip the computation of the left
    //operand if the right operand fully determines the result
    r2 = regSS = sqlite3ExprCodeTarget(pParse,pExpr->pRight,target);
    addrSkip = sqlite3VdbeAddOp1(v,skipOp,r2);
    r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,pTmpReg);
  } else {
    // Compute the left operand first
    r1 = sqlite3ExprCodeTarget(pParse,pExpr->pLeft,target);
    if ((pExpr->pRight->flags & 0x400000) != 0) {
      // Skip over the computation of the right operand if the right
      //operand is a subquery and the left operand completely determines
      //the result
      regSS = r1;
      addrSkip = sqlite3VdbeAddOp1(v,skipOp,r1);
    } else {
      addrSkip = regSS = 0;
    }
    r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,pTmpReg);
  }
  sqlite3VdbeAddOp3(v,op,r2,r1,target);
  if (addrSkip) {
    sqlite3VdbeAddOp2(v,OP_Goto,0,sqlite3VdbeCurrentAddr(v) + 2);
    sqlite3VdbeJumpHere(v,addrSkip);
    sqlite3VdbeAddOp3(v,OP_Or,regSS,regSS,target);
  }
  return target;
}

//Generate code into the current Vdbe to evaluate the given
//expression.  Attempt to store the results in register "target".
//Return the register where results are stored.
//With this routine, there is no guarantee that results will
//be stored in target.  The result might be stored in some other
//register if it is convenient to do so.  The calling function
//must check the return code and move the results to the desired
//register.
I32 sqlite3ExprCodeTarget(CParse *pParse, CExpr *pExpr, I32 target)
{
  CVdbe *v = pParse->pVdbe;  //The VM under construction
  I64 op;  //The opcode being coded
  I64 inReg = target;  //Results stored in register inReg
  I32 regFree1 = 0;  //If non-zero free this temporary register
  I32 regFree2 = 0;  //If non-zero free this temporary register
  I32 r1;
  I32 r2;  //Various register numbers
  CExpr tempX;  //Temporary expression node
  I64 p5 = 0;

  //assert( target>0 && target<=pParse->nMem );
  //assert( v!=0 );

expr_code_doover:
  if (pExpr == 0) {
    op = SQTK_NULL;
  } else if (pParse->pIdxEpr != 0 && !((pExpr->flags & 0x800000) != 0) &&
      SqI32(r1 = sqlite3IndexedExprLookup(pParse,pExpr,target)) >= 0) {
    return r1;
  } else {
    //assert( !ExprHasVVAProperty(pExpr,EP_Immutable) );
    op = pExpr->op;
  }
  //assert( op!=TK_ORDER );
  switch (op) {
    case SQTK_AGG_COLUMN:
    {
      CAggInfo *pAggInfo = pExpr->pAggInfo;
      CAggInfo_col *pCol;
      //assert( pAggInfo!=0 );
      //assert( pExpr->iAgg>=0 );
      if (pExpr->iAgg >= pAggInfo->nColumn) {
        // Happens when the left table of a RIGHT JOIN is null and
        //is using an expression index
        sqlite3VdbeAddOp2(v,OP_Null,0,target);

        break;
      }
      pCol = &pAggInfo->aCol[pExpr->iAgg];
      if (!pAggInfo->directMode) {
        return pAggInfo->iFirstReg + pExpr->iAgg;
      } else if (pAggInfo->useSortingIdx) {
        CTable *pTab = pCol->pTab;
        sqlite3VdbeAddOp3(v,OP_Column,pAggInfo->sortingIdxPTab,pCol->iSorterColumn,target);
        if (pTab == 0) {
          // No comment added
        } else if (pCol->iColumn < 0) {
        } else if (pTab->aCol[pCol->iColumn].affinity == SQLITE_AFF_REAL) {
          sqlite3VdbeAddOp1(v,OP_RealAffinity,target);
        }
        return target;
      } else if (pExpr->y.pTab == 0) {
        // This case happens when the argument to an aggregate function
        //is rewritten by aggregateConvertIndexedExprRefToColumn()
        sqlite3VdbeAddOp3(v,OP_Column,pExpr->iTable,pExpr->iColumn,target);
        return target;
      }
      // Otherwise, fall thru into the TK_COLUMN case
      // no break
    }
    case SQTK_COLUMN:
    {
      I64 iTab = pExpr->iTable;
      I64 iReg;
      if ((pExpr->flags & 32) != 0) {
        // This COLUMN expression is really a constant due to WHERE clause
        //constraints, and that constant is coded by the pExpr->pLeft
        //expression.  However, make sure the constant has the correct
        //datatype by applying the Affinity of the table column to the
        //constant.
        I64 aff;
        iReg = sqlite3ExprCodeTarget(pParse,pExpr->pLeft,target);
        //assert( ExprUseYTab(pExpr) );
        //assert( pExpr->y.pTab!=0 );
        aff = sqlite3TableColumnAffinity(pExpr->y.pTab,pExpr->iColumn);
        if (aff > SQLITE_AFF_BLOB) {
          //assert( SQLITE_AFF_BLOB=='A' );
          //assert( SQLITE_AFF_TEXT=='B' );
          sqlite3VdbeAddOp4(v,OP_Affinity,iReg,1,0,&sqlite3ExprCodeTarget_zAff[(aff - 'B')*2],
              P4_STATIC);
        }
        return iReg;
      }
      if (iTab < 0) {
        if (pParse->iSelfTab < 0) {
          // Other columns in the same row for CHECK constraints or
          //generated columns or for inserting into partial index.
          //The row is unpacked into registers beginning at
          //0-(pParse->iSelfTab).  The rowid (if any) is in a register
          //immediately prior to the first column.
          CColumn *pCol2;
          I64 iSrc;
          I64 iCol = pExpr->iColumn;
          //assert( ExprUseYTab(pExpr) );
          pTab = pExpr->y.pTab;
          //assert( pTab!=0 );
          //assert( iCol>=XN_ROWID );
          //assert( iCol<pTab->nCol );
          if (iCol < 0) {
            return -1 - pParse->iSelfTab;
          }
          pCol2 = pTab->aCol + iCol;
          iSrc = sqlite3TableColumnToStorage(pTab,SqI16(iCol)) - pParse->iSelfTab;
          if (pCol2->colFlags & COLFLAG_GENERATED) {
            if (pCol2->colFlags & COLFLAG_BUSY) {
              sqlite3ErrorMsg(pParse,"generated column loop on \"%s\"",pCol2->zCnName);
              return 0;
            }
            pCol2->colFlags |= COLFLAG_BUSY;
            if (pCol2->colFlags & COLFLAG_NOTAVAIL) {
              sqlite3ExprCodeGeneratedColumn(pParse,pTab,pCol2,iSrc);
            }
            pCol2->colFlags &= ~(COLFLAG_BUSY | COLFLAG_NOTAVAIL);
            return iSrc;
            // SQLITE_OMIT_GENERATED_COLUMNS
          } else if (pCol2->affinity == SQLITE_AFF_REAL) {
            sqlite3VdbeAddOp2(v,OP_SCopy,iSrc,target);
            sqlite3VdbeAddOp1(v,OP_RealAffinity,target);
            return target;
          } else {
            return iSrc;
          }
        } else {
          // Coding an expression that is part of an index where column names
          //in the index refer to the table to which the index belongs
          iTab = pParse->iSelfTab - 1;
        }
      } else if (pParse->pIdxPartExpr && 0 != SqI32(r1 = exprPartidxExprLookup(pParse,pExpr,
          target))) {
        return r1;
      }
      //assert( ExprUseYTab(pExpr) );
      //assert( pExpr->y.pTab!=0 );
      iReg = sqlite3ExprCodeGetColumn(pParse,pExpr->y.pTab,pExpr->iColumn,iTab,target,pExpr->op2);
      return iReg;
    }
    case SQTK_INTEGER:
    {
      codeInteger(pParse,pExpr,0,target);
      return target;
    }
    case SQTK_TRUEFALSE:
    {
      sqlite3VdbeAddOp2(v,OP_Integer,sqlite3ExprTruthValue(pExpr),target);
      return target;
    }
    case SQTK_FLOAT:
    {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      codeReal(v,pExpr->u.zToken,0,target);
      return target;
    }
    case SQTK_STRING:
    {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      sqlite3VdbeLoadString(v,target,pExpr->u.zToken);
      return target;
    }
    case SQTK_NULLS:
    {
      // Set a range of registers to NULL.  pExpr->y.nReg registers starting
      //with target
      sqlite3VdbeAddOp3(v,OP_Null,0,target,target + pExpr->y.nReg - 1);
      return target;
    }
    default:
    {
      // Make NULL the default case so that if a bug causes an illegal
      //Expr node to be passed into this function, it will be handled
      //sanely and not crash.  But keep the assert() to bring the problem
      //to the attention of the developers.
      //assert( op==TK_NULL || op==TK_ERROR || pParse->db->mallocFailed );
      sqlite3VdbeAddOp2(v,OP_Null,0,target);
      return target;
    }
    case SQTK_BLOB:
    {
      I64 n;
      U8 *z;
      U8 *zBlob;
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      //assert( pExpr->u.zToken[0]=='x' || pExpr->u.zToken[0]=='X' );
      //assert( pExpr->u.zToken[1]=='\'' );
      z = &pExpr->u.zToken[2];
      n = sqlite3Strlen30(z) - 1;
      //assert( z[n]=='\'' );
      zBlob = sqlite3HexToBlob(sqlite3VdbeDb(v),z,n);
      sqlite3VdbeAddOp4(v,OP_Blob,n/2,target,0,zBlob,P4_DYNAMIC);
      return target;
    }
    case SQTK_VARIABLE:
    {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      //assert( pExpr->u.zToken!=0 );
      //assert( pExpr->u.zToken[0]!=0 );
      sqlite3VdbeAddOp2(v,OP_Variable,pExpr->iColumn,target);
      return target;
    }
    case SQTK_REGISTER:
    {
      return pExpr->iTable;
    }
    case SQTK_CAST:
    {
      // Expressions of the form:   CAST(pLeft AS token)
      sqlite3ExprCode(pParse,pExpr->pLeft,target);
      //assert( inReg==target );
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      sqlite3VdbeAddOp2(v,OP_Cast,target,sqlite3AffinityType(pExpr->u.zToken,0));
      return inReg;
    }
    // SQLITE_OMIT_CAST
    case SQTK_IS:
    case SQTK_ISNOT:
    if (op == SQTK_IS) {
      op = SQTK_EQ;
    } else {
      op = SQTK_NE;
    }
    p5 = SQLITE_NULLEQ;
    // no break
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    case SQTK_NE:
    case SQTK_EQ:
    {
      CExpr *pLeft = pExpr->pLeft;
      I64 addrIsNull = 0;
      if (sqlite3ExprIsVector(pLeft)) {
        codeVectorCompare(pParse,pExpr,target,op & 0xFF,p5 & 0xFF);
      } else {
        if ((pExpr->flags & 0x400000) != 0 && p5 != SQLITE_NULLEQ) {
          addrIsNull = exprComputeOperands(pParse,pExpr,&r1,&r2,&regFree1,&regFree2);
        } else {
          r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
          r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,&regFree2);
        }
        sqlite3VdbeAddOp2(v,OP_Integer,1,inReg);
        codeCompare(pParse,pLeft,pExpr->pRight,op,r1,r2,sqlite3VdbeCurrentAddr(v) + 2,p5,
            (pExpr->flags & 1024) != 0);
        //assert(TK_LT==OP_Lt);
        //assert(TK_LE==OP_Le);
        //assert(TK_GT==OP_Gt);
        //assert(TK_GE==OP_Ge);
        //assert(TK_EQ==OP_Eq);
        //assert(TK_NE==OP_Ne);
        if (p5 == SQLITE_NULLEQ) {
          sqlite3VdbeAddOp2(v,OP_Integer,0,inReg);
        } else {
          sqlite3VdbeAddOp3(v,OP_ZeroOrNull,r1,inReg,r2);
          if (addrIsNull) {
            sqlite3VdbeAddOp2(v,OP_Goto,0,sqlite3VdbeCurrentAddr(v) + 2);
            sqlite3VdbeJumpHere(v,addrIsNull);
            sqlite3VdbeAddOp2(v,OP_Null,0,inReg);
          }
        }
      }
      break;
    }
    case SQTK_AND:
    case SQTK_OR:
    {
      inReg = exprCodeTargetAndOr(pParse,pExpr,target,&regFree1);
      break;
    }
    case SQTK_PLUS:
    case SQTK_STAR:
    case SQTK_MINUS:
    case SQTK_REM:
    case SQTK_BITAND:
    case SQTK_BITOR:
    case SQTK_SLASH:
    case SQTK_LSHIFT:
    case SQTK_RSHIFT:
    case SQTK_CONCAT:
    {
      //assert( TK_PLUS==OP_Add );
      //assert( TK_MINUS==OP_Subtract );
      //assert( TK_REM==OP_Remainder );
      //assert( TK_BITAND==OP_BitAnd );
      //assert( TK_BITOR==OP_BitOr );
      //assert( TK_SLASH==OP_Divide );
      //assert( TK_LSHIFT==OP_ShiftLeft );
      //assert( TK_RSHIFT==OP_ShiftRight );
      //assert( TK_CONCAT==OP_Concat );
      if ((pExpr->flags & 0x400000) != 0) {
        addrIsNull = exprComputeOperands(pParse,pExpr,&r1,&r2,&regFree1,&regFree2);
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
        r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,&regFree2);
        addrIsNull = 0;
      }
      sqlite3VdbeAddOp3(v,op,r2,r1,target);
      if (addrIsNull) {
        sqlite3VdbeAddOp2(v,OP_Goto,0,sqlite3VdbeCurrentAddr(v) + 2);
        sqlite3VdbeJumpHere(v,addrIsNull);
        sqlite3VdbeAddOp2(v,OP_Null,0,target);
      }
      break;
    }
    case SQTK_UMINUS:
    {
      pLeft = pExpr->pLeft;
      //assert( pLeft );
      if (pLeft->op == SQTK_INTEGER) {
        codeInteger(pParse,pLeft,1,target);
        return target;
      } else if (pLeft->op == SQTK_FLOAT) {
        //assert( !ExprHasProperty(pExpr, EP_IntValue) );
        codeReal(v,pLeft->u.zToken,1,target);
        return target;
      } else {
        tempX.op = SQTK_INTEGER;
        tempX.flags = EP_IntValue | EP_TokenOnly;
        tempX.u.iValue = 0;
        r1 = sqlite3ExprCodeTemp(pParse,&tempX,&regFree1);
        r2 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree2);
        sqlite3VdbeAddOp3(v,OP_Subtract,r2,r1,target);
      }
      break;
    }
    case SQTK_BITNOT:
    case SQTK_NOT:
    {
      //assert( TK_BITNOT==OP_BitNot );
      //assert( TK_NOT==OP_Not );
      r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
      sqlite3VdbeAddOp2(v,op,r1,inReg);
      break;
    }
    case SQTK_TRUTH:
    {
      I64 isTrue;  //IS TRUE or IS NOT TRUE
      I64 bNormal;  //IS TRUE or IS FALSE
      r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
      isTrue = sqlite3ExprTruthValue(pExpr->pRight);
      bNormal = pExpr->op2 == SQTK_IS;
      sqlite3VdbeAddOp4Int(v,OP_IsTrue,r1,inReg,!isTrue,isTrue ^ bNormal);
      break;
    }
    case SQTK_ISNULL:
    case SQTK_NOTNULL:
    {
      I64 addr;
      //assert( TK_ISNULL==OP_IsNull );
      //assert( TK_NOTNULL==OP_NotNull );
      sqlite3VdbeAddOp2(v,OP_Integer,1,target);
      r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
      addr = sqlite3VdbeAddOp1(v,op,r1);
      sqlite3VdbeAddOp2(v,OP_Integer,0,target);
      sqlite3VdbeJumpHere(v,addr);
      break;
    }
    case SQTK_AGG_FUNCTION:
    {
      CAggInfo *pInfo = pExpr->pAggInfo;
      if (pInfo == 0 || pExpr->iAgg < 0 || pExpr->iAgg >= pInfo->nFunc) {
        //assert( !ExprHasProperty(pExpr, EP_IntValue) );
        sqlite3ErrorMsg(pParse,"misuse of aggregate: %#T()",pExpr);
      } else {
        return pInfo->iFirstReg + pInfo->nColumn + pExpr->iAgg;
      }
      break;
    }
    case SQTK_FUNCTION:
    {
      CExprList *pFarg;  //List of function arguments
      I64 nFarg;  //Number of function arguments
      CFuncDef *pDef;  //The function definition object
      U8 *zId;  //The function name
      U32 noreg constMask = 0;  //Mask of function arguments that are constant
      I64 i;  //Loop counter
      Csqlite3 *db = pParse->db;  //The database connection
      I64 enc = db->enc;  //The text encoding used by this database
      CCollSeq *pColl = 0;  //A collating sequence

      if ((pExpr->flags & 0x1000000) != 0) {
        return pExpr->y.pWin->regResult;
      }

      if (pParse->okConstFactor && sqlite3ExprIsConstantNotJoin(pParse,pExpr)) {
        // SQL functions can be expensive. So try to avoid running them
        //multiple times if we know they always give the same result
        return sqlite3ExprCodeRunJustOnce(pParse,pExpr,-1);
      }
      //assert( !ExprHasProperty(pExpr, EP_TokenOnly) );
      //assert( ExprUseXList(pExpr) );
      pFarg = pExpr->x.pList;
      if (pFarg) {
        nFarg = pFarg->nExpr;
      } else {
        nFarg = 0;
      }
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      zId = pExpr->u.zToken;
      pDef = sqlite3FindFunction(db,zId,nFarg,enc,0);

      if (pDef == 0 || pDef->xFinalize != 0 || ((pDef->funcFlags & SQLITE_FUNC_INTERNAL) != 0 &&
          !pParse->nested && (db->mDbFlags & DBFLAG_InternalFunc) == 0)) {
        sqlite3ErrorMsg(pParse,"unknown function: %#T()",pExpr);
        break;
      }
      if ((pDef->funcFlags & SQLITE_FUNC_INLINE) != 0 && pFarg != 0) {
        //assert( (pDef->funcFlags & SQLITE_FUNC_UNSAFE)==0 );
        //assert( (pDef->funcFlags & SQLITE_FUNC_DIRECT)==0 );
        return exprCodeInlineFunction(pParse,pFarg,SqI32(SqPtrInt(pDef->pUserData)),target);
      } else if (pDef->funcFlags & (SQLITE_FUNC_DIRECT | SQLITE_FUNC_UNSAFE)) {
        sqlite3ExprFunctionUsable(pParse,pExpr,pDef);
      }

      for (i = 0; i < nFarg; i++) {
        if (i < 32 && sqlite3ExprIsConstant(pParse,pFarg->a[i].pExpr)) {
          constMask |= (1 << i) & 0xFFFFFFFF;
        }
        if ((pDef->funcFlags & SQLITE_FUNC_NEEDCOLL) != 0 && !pColl) {
          pColl = sqlite3ExprCollSeq(pParse,pFarg->a[i].pExpr);
        }
      }
      if (pFarg) {
        if (constMask) {
          r1 = pParse->nMem + 1;
          pParse->nMem += nFarg;
        } else {
          r1 = sqlite3GetTempRange(pParse,nFarg);
        }

        // For length() and typeof() and octet_length() functions,
        //set the P5 parameter to the OP_Column opcode to OPFLAG_LENGTHARG
        //or OPFLAG_TYPEOFARG or OPFLAG_BYTELENARG respectively, to avoid
        //unnecessary data loading.
        if ((pDef->funcFlags & (SQLITE_FUNC_LENGTH | SQLITE_FUNC_TYPEOF)) != 0) {
          I64 exprOp;
          //assert( nFarg==1 );
          //assert( pFarg->a[0].pExpr!=0 );
          exprOp = pFarg->a[0].pExpr->op;
          if (exprOp == SQTK_COLUMN || exprOp == SQTK_AGG_COLUMN) {
            //assert( SQLITE_FUNC_LENGTH==OPFLAG_LENGTHARG );
            //assert( SQLITE_FUNC_TYPEOF==OPFLAG_TYPEOFARG );
            //assert( SQLITE_FUNC_BYTELEN==OPFLAG_BYTELENARG );
            //assert( (OPFLAG_LENGTHARG|OPFLAG_TYPEOFARG)==OPFLAG_BYTELENARG );
            pFarg->a[0].pExpr->op2 = pDef->funcFlags & OPFLAG_BYTELENARG;
          }
        }

        sqlite3ExprCodeExprList(pParse,pFarg,r1,0,SQLITE_ECEL_FACTOR);
      } else {
        r1 = 0;
      }

      if (pDef->funcFlags & SQLITE_FUNC_NEEDCOLL) {
        if (!pColl) {
          pColl = db->pDfltColl;
        }
        sqlite3VdbeAddOp4(v,OP_CollSeq,0,0,0,pColl(U8 *),P4_COLLSEQ);
      }
      sqlite3VdbeAddFunctionCall(pParse,SqI32(constMask),r1,target,nFarg,pDef,pExpr->op2);
      if (nFarg) {
        if (constMask == 0) {
          sqlite3ReleaseTempRange(pParse,r1,nFarg);
        } else {
        }
      }
      return target;
    }
    case SQTK_EXISTS:
    case SQTK_SELECT:
    {
      I64 nCol;
      if (pParse->db->mallocFailed) {
        return 0;
      } else if (op == SQTK_SELECT && (pExpr->flags & 4096) != 0 &&
          (nCol = pExpr->x.pSelect->pEList->nExpr) != 1) {
        sqlite3SubselectError(pParse,nCol,1);
      } else {
        return sqlite3CodeSubselect(pParse,pExpr);
      }
      break;
    }
    case SQTK_SELECT_COLUMN:
    {
      pLeft = pExpr->pLeft;
      if (pLeft->iTable == 0 || pParse->withinRJSubrtn > pLeft->op2) {
        pLeft->iTable = sqlite3CodeSubselect(pParse,pLeft);
        pLeft->op2 = pParse->withinRJSubrtn;
      }
      //assert( pLeft->op==TK_SELECT || pLeft->op==TK_ERROR );
      n = sqlite3ExprVectorSize(pLeft);
      if (pExpr->iTable != n) {
        sqlite3ErrorMsg(pParse,"%d columns assigned %d values",pExpr->iTable,n);
      }
      return pLeft->iTable + pExpr->iColumn;
    }
    case SQTK_IN:
    {
      I64 destIfFalse = sqlite3VdbeMakeLabel(pParse);
      I64 destIfNull = sqlite3VdbeMakeLabel(pParse);
      sqlite3VdbeAddOp2(v,OP_Null,0,target);
      sqlite3ExprCodeIN(pParse,pExpr,destIfFalse,destIfNull);
      sqlite3VdbeAddOp2(v,OP_Integer,1,target);
      sqlite3VdbeResolveLabel(v,destIfFalse);
      sqlite3VdbeAddOp2(v,OP_AddImm,target,0);
      sqlite3VdbeResolveLabel(v,destIfNull);
      return target;
    }
    // SQLITE_OMIT_SUBQUERY

    //   x BETWEEN y AND z

    //This is equivalent to

    //   x>=y AND x<=z

    //X is stored in pExpr->pLeft.
    //Y is stored in pExpr->pList->a[0].pExpr.
    //Z is stored in pExpr->pList->a[1].pExpr.
    case SQTK_BETWEEN:
    {
      exprCodeBetween(pParse,pExpr,target,0,0);
      return target;
    }
    case SQTK_COLLATE:
    {
      if (!((pExpr->flags & 512) != 0)) {
        // A TK_COLLATE Expr node without the EP_Collate tag is a so-called
        //"SOFT-COLLATE" that is added to constraints that are pushed down
        //from outer queries into sub-queries by the WHERE-clause push-down
        //optimization. Clear subtypes as subtypes may not cross a subquery
        //boundary.
        //assert( pExpr->pLeft );
        sqlite3ExprCode(pParse,pExpr->pLeft,target);
        sqlite3VdbeAddOp1(v,OP_ClrSubtype,target);
        return target;
      } else {
        pExpr = pExpr->pLeft;
        goto expr_code_doover;  //2018-04-28: Prevent deep recursion.
      }
    }
    case SQTK_SPAN:
    case SQTK_UPLUS:
    {
      pExpr = pExpr->pLeft;
      goto expr_code_doover;  //2018-04-28: Prevent deep recursion. OSSFuzz.
    }

    case SQTK_TRIGGER:
    {
      // If the opcode is TK_TRIGGER, then the expression is a reference
      //to a column in the new.* or old.* pseudo-tables available to
      //trigger programs. In this case Expr.iTable is set to 1 for the
      //new.* pseudo-table, or 0 for the old.* pseudo-table. Expr.iColumn
      //is set to the column of the pseudo-table to read, or to -1 to
      //read the rowid field.

      //The expression is implemented using an OP_Param opcode. The p1
      //parameter is set to 0 for an old.rowid reference, or to (i+1)
      //to reference another column of the old.* pseudo-table, where
      //i is the index of the column. For a new.rowid reference, p1 is
      //set to (n+1), where n is the number of columns in each pseudo-table.
      //For a reference to any other column in the new.* pseudo-table, p1
      //is set to (n+2+i), where n and i are as defined previously. For
      //example, if the table on which triggers are being fired is
      //declared as:

      //  CREATE TABLE t1(a, b);

      //Then p1 is interpreted as follows:

      //  p1==0   ->    old.rowid     p1==3   ->    new.rowid
      //  p1==1   ->    old.a         p1==4   ->    new.a
      //  p1==2   ->    old.b         p1==5   ->    new.b
      I64 p1;

      //assert( ExprUseYTab(pExpr) );
      pTab = pExpr->y.pTab;
      iCol = pExpr->iColumn;
      p1 = pExpr->iTable*(pTab->nCol + 1) + 1 + sqlite3TableColumnToStorage(pTab,SqI16(iCol));

      //assert( pExpr->iTable==0 || pExpr->iTable==1 );
      //assert( iCol>=-1 && iCol<pTab->nCol );
      //assert( pTab->iPKey<0 || iCol!=pTab->iPKey );
      //assert( p1>=0 && p1<(pTab->nCol*2+2) );

      sqlite3VdbeAddOp2(v,OP_Param,p1,target);

      // If the column has REAL affinity, it may currently be stored as an
      //integer. Use OP_RealAffinity to make sure it is really real.

      //EVIDENCE-OF: R-60985-57662 SQLite will convert the value back to
      //floating point when extracting it from the record.
      if (iCol >= 0 && pTab->aCol[iCol].affinity == SQLITE_AFF_REAL) {
        sqlite3VdbeAddOp1(v,OP_RealAffinity,target);
      }
      break;
    }

    case SQTK_VECTOR:
    {
      sqlite3ErrorMsg(pParse,"row value misused");
      break;
    }

    // TK_IF_NULL_ROW Expr nodes are inserted ahead of expressions
    //that derive from the right-hand table of a LEFT JOIN.  The
    //Expr.iTable value is the table number for the right-hand table.
    //The expression is only evaluated if that table is not currently
    //on a LEFT JOIN NULL row.
    case SQTK_IF_NULL_ROW:
    {
      I64 addrINR;
      I64 okConstFactor = pParse->okConstFactor;
      pAggInfo = pExpr->pAggInfo;
      if (pAggInfo) {
        //assert( pExpr->iAgg>=0 && pExpr->iAgg<pAggInfo->nColumn );
        if (!pAggInfo->directMode) {
          inReg = pAggInfo->iFirstReg + pExpr->iAgg;
          break;
        }
        if (pExpr->pAggInfo->useSortingIdx) {
          sqlite3VdbeAddOp3(v,OP_Column,pAggInfo->sortingIdxPTab,
              pAggInfo->aCol[pExpr->iAgg].iSorterColumn,target);
          inReg = target;
          break;
        }
      }
      addrINR = sqlite3VdbeAddOp3(v,OP_IfNullRow,pExpr->iTable,0,target);
      // The OP_IfNullRow opcode above can overwrite the result register with
      //NULL.  So we have to ensure that the result register is not a value
      //that is suppose to be a constant.  Two defenses are needed:
      //  (1)  Temporarily disable factoring of constant expressions
      //  (2)  Make sure the computed value really is stored in register
      //       "target" and not someplace else.
      pParse->okConstFactor = 0;  //note (1) above
      sqlite3ExprCode(pParse,pExpr->pLeft,target);
      //assert( target==inReg );
      pParse->okConstFactor = okConstFactor & 0x1;
      sqlite3VdbeJumpHere(v,addrINR);
      break;
    }

    //Form A:
    //  CASE x WHEN e1 THEN r1 WHEN e2 THEN r2 ... WHEN eN THEN rN ELSE y END

    //Form B:
    //  CASE WHEN e1 THEN r1 WHEN e2 THEN r2 ... WHEN eN THEN rN ELSE y END

    //Form A is can be transformed into the equivalent form B as follows:
    //  CASE WHEN x=e1 THEN r1 WHEN x=e2 THEN r2 ...
    //       WHEN x=eN THEN rN ELSE y END

    //X (if it exists) is in pExpr->pLeft.
    //Y is in the last element of pExpr->x.pList if pExpr->x.pList->nExpr is
    //odd.  The Y is also optional.  If the number of elements in x.pList
    //is even, then Y is omitted and the "otherwise" result is NULL.
    //Ei is in pExpr->pList->a[i*2] and Ri is pExpr->pList->a[i*2+1].

    //The result of the expression is the Ri for the first matching Ei,
    //or if there is no matching Ei, the ELSE term Y, or if there is
    //no ELSE term, NULL.
    case SQTK_CASE:
    {
      I64 endLabel;  //GOTO label for end of CASE stmt
      I64 nextCase;  //GOTO label for next WHEN clause
      I64 nExpr;  //2x number of WHEN terms  //Loop counter
      CExprList *pEList;  //List of WHEN terms
      CExprList_item *aListelem;  //Array of WHEN terms
      CExpr opCompare;  //The X==Ei expression
      CExpr *pX;  //The X expression
      CExpr *pTest = 0;  //X==Ei (form A) or just Ei (form B)
      CExpr *pDel = 0;
      db = pParse->db;

      //assert( ExprUseXList(pExpr) && pExpr->x.pList!=0 );
      //assert(pExpr->x.pList->nExpr > 0);
      pEList = pExpr->x.pList;
      aListelem = pEList->a;
      nExpr = pEList->nExpr;
      endLabel = sqlite3VdbeMakeLabel(pParse);
      if ((pX = pExpr->pLeft) != 0) {
        pDel = sqlite3ExprDup(db,pX,0);
        if (db->mallocFailed) {
          sqlite3ExprDelete(db,pDel);
          break;
        }
        sqlite3ExprToRegister(pDel,exprCodeVector(pParse,pDel,&regFree1));
        MemSet(&opCompare,0,sizeof(CExpr));
        opCompare.op = SQTK_EQ;
        opCompare.pLeft = pDel;
        pTest = &opCompare;
        // Ticket b351d95f9cd5ef17e9d9dbae18f5ca8611190001:
        //The value in regFree1 might get SCopy-ed into the file result.
        //So make sure that the regFree1 register is not reused for other
        //purposes and possibly overwritten.
        regFree1 = 0;
      }
      for (i = 0; i < nExpr - 1; i = i + 2) {
        if (pX) {
          //assert( pTest!=0 );
          opCompare.pRight = aListelem[i].pExpr;
        } else {
          pTest = aListelem[i].pExpr;
        }
        nextCase = sqlite3VdbeMakeLabel(pParse);
        sqlite3ExprIfFalse(pParse,pTest,nextCase,SQLITE_JUMPIFNULL);
        sqlite3ExprCode(pParse,aListelem[i + 1].pExpr,target);
        sqlite3VdbeGoto(v,endLabel);
        sqlite3VdbeResolveLabel(v,nextCase);
      }
      if ((nExpr & 1) != 0) {
        sqlite3ExprCode(pParse,pEList->a[nExpr - 1].pExpr,target);
      } else {
        sqlite3VdbeAddOp2(v,OP_Null,0,target);
      }
      sqlite3ExprDelete(db,pDel);
      setDoNotMergeFlagOnCopy(v);
      sqlite3VdbeResolveLabel(v,endLabel);
      break;
    }
    case SQTK_RAISE:
    {
      //assert( pExpr->affExpr==OE_Rollback
      //           || pExpr->affExpr==OE_Abort
      //           || pExpr->affExpr==OE_Fail
      //           || pExpr->affExpr==OE_Ignore
      //      );
      if (!pParse->pTriggerTab) {
        sqlite3ErrorMsg(pParse,"RAISE() may only be used within a trigger-program");
        return 0;
      }
      if (pExpr->affExpr == OE_Abort) {
        sqlite3MayAbort(pParse);
      }
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      if (pExpr->affExpr == OE_Ignore) {
        sqlite3VdbeAddOp2(v,OP_Halt,SQLITE_OK,OE_Ignore);
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
        sqlite3VdbeAddOp3(v,OP_Halt,SQLITE_CONSTRAINT_TRIGGER,pExpr->affExpr,r1);
      }
      break;
    }
  }
  sqlite3ReleaseTempReg(pParse,regFree1);
  sqlite3ReleaseTempReg(pParse,regFree2);
  return inReg;
}

//Generate code that will evaluate expression pExpr just one time
//per prepared statement execution.
//If the expression uses functions (that might throw an exception) then
//guard them with an OP_Once opcode to ensure that the code is only executed
//once. If no functions are involved, then factor the code out and put it at
//the end of the prepared statement in the initialization section.
//If regDest>0 then the result is always stored in that register and the
//result is not reusable.  If regDest<0 then this routine is free to
//store the value wherever it wants.  The register where the expression
//is stored is returned.  When regDest<0, two identical expressions might
//code to the same register, if they do not contain function calls and hence
//are factored out into the initialization section at the end of the
//prepared statement.
I32 sqlite3ExprCodeRunJustOnce(CParse *pParse, CExpr *pExpr, I32 regDest)
{
  CExprList *p;
  //assert( ConstFactorOk(pParse) );
  //assert( regDest!=0 );
  p = pParse->pConstExpr;
  if (regDest < 0 && p) {
    CExprList_item *pItem;
    I64 i;
    for (pItem = p->a,i = p->nExpr; i > 0; pItem++,i--) {
      if (pItem->fg.reusable && sqlite3ExprCompare(0,pItem->pExpr,pExpr,-1) == 0) {
        return pItem->u.iConstExprReg;
      }
    }
  }
  pExpr = sqlite3ExprDup(pParse->db,pExpr,0);
  if (pExpr != 0 && (pExpr->flags & 8) != 0) {
    CVdbe *v = pParse->pVdbe;
    I64 addr;
    //assert( v );
    addr = sqlite3VdbeAddOp0(v,OP_Once);
    pParse->okConstFactor = 0;
    if (!pParse->db->mallocFailed) {
      if (regDest < 0) {
        regDest = SqI32(++pParse->nMem);
      }
      sqlite3ExprCode(pParse,pExpr,regDest);
    }
    pParse->okConstFactor = 1;
    sqlite3ExprDelete(pParse->db,pExpr);
    sqlite3VdbeJumpHere(v,addr);
  } else {
    p = sqlite3ExprListAppend(pParse,p,pExpr);
    if (p) {
      pItem = &p->a[p->nExpr - 1];
      pItem->fg.reusable = regDest < 0;
      if (regDest < 0) {
        regDest = SqI32(++pParse->nMem);
      }
      pItem->u.iConstExprReg = regDest;
    }
    pParse->pConstExpr = p;
  }
  return regDest;
}

//Make arrangements to invoke OP_Null on a range of registers
//during initialization.
U0 sqlite3ExprNullRegisterRange(CParse *pParse, I32 iReg, I32 nReg)
{
  I64 okConstFactor = pParse->okConstFactor;
  CExpr t;
  MemSet(&t,0,sizeof(CExpr));
  t.op = SQTK_NULLS;
  t.y.nReg = nReg;
  pParse->okConstFactor = 1;
  sqlite3ExprCodeRunJustOnce(pParse,&t,iReg);
  pParse->okConstFactor = okConstFactor & 0x1;
}

//Generate code to evaluate an expression and store the results
//into a register.  Return the register number where the results
//are stored.
//If the register is a temporary register that can be deallocated,
//then write its number into *pReg.  If the result register is not
//a temporary, then set *pReg to zero.
//If pExpr is a constant, then this routine might generate this
//code to fill the register in the initialization section of the
//VDBE program, in order to factor it out of the evaluation loop.
I32 sqlite3ExprCodeTemp(CParse *pParse, CExpr *pExpr, I32 *pReg)
{
  I64 r2;
  pExpr = sqlite3ExprSkipCollateAndLikely(pExpr);
  if (pParse->okConstFactor && pExpr != 0 && pExpr->op != SQTK_REGISTER &&
      sqlite3ExprIsConstantNotJoin(pParse,pExpr)) {
    *pReg = 0;
    r2 = sqlite3ExprCodeRunJustOnce(pParse,pExpr,-1);
  } else {
    I64 r1 = sqlite3GetTempReg(pParse);
    r2 = sqlite3ExprCodeTarget(pParse,pExpr,r1);
    if (r2 == r1) {
      *pReg = r1;
    } else {
      sqlite3ReleaseTempReg(pParse,r1);
      *pReg = 0;
    }
  }
  return r2;
}

//Generate code that will evaluate expression pExpr and store the
//results in register target.  The results are guaranteed to appear
//in register target.
U0 sqlite3ExprCode(CParse *pParse, CExpr *pExpr, I32 target)
{
  I64 inReg;

  //assert( pExpr==0 || !ExprHasVVAProperty(pExpr,EP_Immutable) );
  //assert( target>0 && target<=pParse->nMem );
  //assert( pParse->pVdbe!=0 || pParse->db->mallocFailed );
  if (pParse->pVdbe == 0) {
    return;
  }
  inReg = sqlite3ExprCodeTarget(pParse,pExpr,target);
  if (inReg != target) {
    I64 op;
    CExpr *pX = sqlite3ExprSkipCollateAndLikely(pExpr);
    if (pX && ((pX->flags & 0x400000) != 0 || pX->op == SQTK_REGISTER)) {
      op = OP_Copy;
    } else {
      op = OP_SCopy;
    }
    sqlite3VdbeAddOp2(pParse->pVdbe,op,inReg,target);
  }
}

//Make a transient copy of expression pExpr and then code it using
//sqlite3ExprCode().  This routine works just like sqlite3ExprCode()
//except that the input expression is guaranteed to be unchanged.
U0 sqlite3ExprCodeCopy(CParse *pParse, CExpr *pExpr, I32 target)
{
  Csqlite3 *db = pParse->db;
  pExpr = sqlite3ExprDup(db,pExpr,0);
  if (!db->mallocFailed) {
    sqlite3ExprCode(pParse,pExpr,target);
  }
  sqlite3ExprDelete(db,pExpr);
}

//Generate code that will evaluate expression pExpr and store the
//results in register target.  The results are guaranteed to appear
//in register target.  If the expression is constant, then this routine
//might choose to code the expression at initialization time.
U0 sqlite3ExprCodeFactorable(CParse *pParse, CExpr *pExpr, I32 target)
{
  if (pParse->okConstFactor && sqlite3ExprIsConstantNotJoin(pParse,pExpr)) {
    sqlite3ExprCodeRunJustOnce(pParse,pExpr,target);
  } else {
    sqlite3ExprCodeCopy(pParse,pExpr,target);
  }
}

//Generate code that pushes the value of every element of the given
//expression list into a sequence of registers beginning at target.
//Return the number of elements evaluated.  The number returned will
//usually be pList->nExpr but might be reduced if SQLITE_ECEL_OMITREF
//is defined.
//The SQLITE_ECEL_DUP flag prevents the arguments from being
//filled using OP_SCopy.  OP_Copy must be used instead.
//The SQLITE_ECEL_FACTOR argument allows constant arguments to be
//factored out into initialization code.
//The SQLITE_ECEL_REF flag means that expressions in the list with
//ExprList.a[].u.x.iOrderByCol>0 have already been evaluated and stored
//in registers at srcReg, and so the value can be copied from there.
//If SQLITE_ECEL_OMITREF is also set, then the values with u.x.iOrderByCol>0
//are simply omitted rather than being copied from srcReg.
I32 sqlite3ExprCodeExprList(CParse *pParse, CExprList *pList, I32 target, I32 srcReg,
    U8 noreg flags)
{
  I64 sq_t1;
  CExprList_item *pItem;
  I64 i;
  I64 j;
  I64 n;
  I64 copyOp;
  if (flags & SQLITE_ECEL_DUP) {
    sq_t1 = OP_Copy;
  } else {
    sq_t1 = OP_SCopy;
  }
  copyOp = sq_t1;
  CVdbe *v = pParse->pVdbe;
  //assert( pList!=0 );
  //assert( target>0 );
  //assert( pParse->pVdbe!=0 );  //Never gets this far otherwise
  n = pList->nExpr;
  if (!pParse->okConstFactor) {
    flags &= -3;
  }
  for (pItem = pList->a,i = 0; i < n; i++,pItem++) {
    CExpr *pExpr = pItem->pExpr;

    if ((flags & SQLITE_ECEL_REF) != 0 && (j = pItem->u.x.iOrderByCol) > 0) {
      if (flags & SQLITE_ECEL_OMITREF) {
        i--;
        n--;
      } else {
        sqlite3VdbeAddOp2(v,copyOp,j + srcReg - 1,target + i);
      }
    } else if ((flags & SQLITE_ECEL_FACTOR) != 0 && sqlite3ExprIsConstantNotJoin(pParse,pExpr)) {
      sqlite3ExprCodeRunJustOnce(pParse,pExpr,target + i);
    } else {
      I64 inReg = sqlite3ExprCodeTarget(pParse,pExpr,target + i);
      if (inReg != target + i) {
        CVdbeOp *pOp;
        if (copyOp == OP_Copy && (pOp = sqlite3VdbeGetLastOp(v))->opcode == OP_Copy &&
            pOp->p1 + pOp->p3 + 1 == inReg && pOp->p2 + pOp->p3 + 1 == target + i && pOp->p5 == 0) {
          // The do-not-merge flag must be clear
          pOp->p3++;
        } else {
          sqlite3VdbeAddOp2(v,copyOp,inReg,target + i);
        }
      }
    }
  }
  return n;
}

//Generate code for a BETWEEN operator.
//   x BETWEEN y AND z
//The above is equivalent to
//   x>=y AND x<=z
//Code it as such, taking care to do the common subexpression
//elimination of x.
//The xJumpIf parameter determines details:
//   NULL:                   Store the boolean result in reg[dest]
//   sqlite3ExprIfTrue:      Jump to dest if true
//   sqlite3ExprIfFalse:     Jump to dest if false
//The jumpIfNull parameter is ignored if xJumpIf is NULL.
U0 exprCodeBetween(CParse *pParse, CExpr *pExpr, I32 dest, U0 (*xJump)(CParse *p0,CExpr *p1,I32 p2,
    I32 p3), I32 jumpIfNull)
{
  CExpr exprAnd;  //The AND operator in  x>=y AND x<=z
  CExpr compLeft;  //The  x>=y  term
  CExpr compRight;  //The  x<=z  term
  I32 regFree1 = 0;  //Temporary use register
  CExpr *pDel = 0;
  Csqlite3 *db = pParse->db;

  MemSet(&compLeft,0,sizeof(CExpr));
  MemSet(&compRight,0,sizeof(CExpr));
  MemSet(&exprAnd,0,sizeof(CExpr));

  //assert( ExprUseXList(pExpr) );
  pDel = sqlite3ExprDup(db,pExpr->pLeft,0);
  if (db->mallocFailed == 0) {
    exprAnd.op = SQTK_AND;
    exprAnd.pLeft = &compLeft;
    exprAnd.pRight = &compRight;
    compLeft.op = SQTK_GE;
    compLeft.pLeft = pDel;
    compLeft.pRight = pExpr->x.pList->a[0].pExpr;
    compRight.op = SQTK_LE;
    compRight.pLeft = pDel;
    compRight.pRight = pExpr->x.pList->a[1].pExpr;
    sqlite3ExprToRegister(pDel,exprCodeVector(pParse,pDel,&regFree1));
    if (xJump) {
      xJump(pParse,&exprAnd,dest,jumpIfNull);
    } else {
      // Mark the expression is being from the ON or USING clause of a join
      //so that the sqlite3ExprCodeTarget() routine will not attempt to move
      //it into the Parse.pConstExpr list.  We should use a new bit for this,
      //for clarity, but we are out of bits in the Expr.flags field so we
      //have to reuse the EP_OuterON bit.  Bummer.
      pDel->flags |= EP_OuterON;
      sqlite3ExprCodeTarget(pParse,&exprAnd,dest);
    }
    sqlite3ReleaseTempReg(pParse,regFree1);
  }
  sqlite3ExprDelete(db,pDel);

  // Ensure adequate test coverage
}

//Generate code for a boolean expression such that a jump is made
//to the label "dest" if the expression is true but execution
//continues straight thru if the expression is false.
//If the expression evaluates to NULL (neither true nor false), then
//take the jump if the jumpIfNull flag is SQLITE_JUMPIFNULL.
//This code depends on the fact that certain token values (ex: TK_EQ)
//are the same as opcode values (ex: OP_Eq) that implement the corresponding
//operation.  Special comments in vdbe.c and the mkopcodeh.awk script in
//the make process cause these values to align.  Assert()s in the code
//below verify that the numbers are aligned correctly.
U0 sqlite3ExprIfTrue(CParse *pParse, CExpr *pExpr, I32 dest, I32 jumpIfNull)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  CVdbe *v = pParse->pVdbe;
  I64 op = 0;
  I32 regFree1 = 0;
  I32 regFree2 = 0;
  I32 r1;
  I32 r2;

  //assert( jumpIfNull==SQLITE_JUMPIFNULL || jumpIfNull==0 );
  if (v == 0) {
    return;
  }  //Existence of VDBE checked by caller
  if (pExpr == 0) {
    return;
  }  //No way this can happen
  //assert( !ExprHasVVAProperty(pExpr, EP_Immutable) );
  op = pExpr->op;
  switch (op) {
    case SQTK_AND:
    case SQTK_OR:
    {
      CExpr *pAlt = sqlite3ExprSimplifiedAndOr(pExpr);
      if (pAlt != pExpr) {
        sqlite3ExprIfTrue(pParse,pAlt,dest,jumpIfNull);
      } else {
        CExpr *pFirst;
        CExpr *pSecond;
        if (exprEvalRhsFirst(pExpr)) {
          pFirst = pExpr->pRight;
          pSecond = pExpr->pLeft;
        } else {
          pFirst = pExpr->pLeft;
          pSecond = pExpr->pRight;
        }
        if (op == SQTK_AND) {
          I64 d2 = sqlite3VdbeMakeLabel(pParse);
          sqlite3ExprIfFalse(pParse,pFirst,d2,jumpIfNull ^ SQLITE_JUMPIFNULL);
          sqlite3ExprIfTrue(pParse,pSecond,dest,jumpIfNull);
          sqlite3VdbeResolveLabel(v,d2);
        } else {
          sqlite3ExprIfTrue(pParse,pFirst,dest,jumpIfNull);
          sqlite3ExprIfTrue(pParse,pSecond,dest,jumpIfNull);
        }
      }
      break;
    }
    case SQTK_NOT:
    {
      sqlite3ExprIfFalse(pParse,pExpr->pLeft,dest,jumpIfNull);
      break;
    }
    case SQTK_TRUTH:
    {
      I64 isNot;  //IS NOT TRUE or IS NOT FALSE
      I64 isTrue;  //IS TRUE or IS NOT TRUE
      isNot = pExpr->op2 == SQTK_ISNOT;
      isTrue = sqlite3ExprTruthValue(pExpr->pRight);
      if (isTrue ^ isNot) {
        if (isNot) {
          sq_t1 = SQLITE_JUMPIFNULL;
        } else {
          sq_t1 = 0;
        }
        sqlite3ExprIfTrue(pParse,pExpr->pLeft,dest,sq_t1);
      } else {
        if (isNot) {
          sq_t2 = SQLITE_JUMPIFNULL;
        } else {
          sq_t2 = 0;
        }
        sqlite3ExprIfFalse(pParse,pExpr->pLeft,dest,sq_t2);
      }
      break;
    }
    case SQTK_IS:
    case SQTK_ISNOT:
    if (op == SQTK_IS) {
      op = SQTK_EQ;
    } else {
      op = SQTK_NE;
    }
    jumpIfNull = SQLITE_NULLEQ;
    // no break
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    case SQTK_NE:
    case SQTK_EQ:
    {
      I64 addrIsNull;
      if (sqlite3ExprIsVector(pExpr->pLeft)) {
        goto default_expr;
      }
      if ((pExpr->flags & 0x400000) != 0 && jumpIfNull != SQLITE_NULLEQ) {
        addrIsNull = exprComputeOperands(pParse,pExpr,&r1,&r2,&regFree1,&regFree2);
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
        r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,&regFree2);
        addrIsNull = 0;
      }
      codeCompare(pParse,pExpr->pLeft,pExpr->pRight,op,r1,r2,dest,jumpIfNull,
          (pExpr->flags & 1024) != 0);
      //assert(TK_LT==OP_Lt);
      //assert(TK_LE==OP_Le);
      //assert(TK_GT==OP_Gt);
      //assert(TK_GE==OP_Ge);
      //assert(TK_EQ==OP_Eq);
      //assert(TK_NE==OP_Ne);
      if (addrIsNull) {
        if (jumpIfNull) {
          sqlite3VdbeChangeP2(v,addrIsNull,dest);
        } else {
          sqlite3VdbeJumpHere(v,addrIsNull);
        }
      }
      break;
    }
    case SQTK_ISNULL:
    case SQTK_NOTNULL:
    {
      //assert( TK_ISNULL==OP_IsNull );
      //assert( TK_NOTNULL==OP_NotNull );
      r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
      //assert( regFree1==0 || regFree1==r1 );
      if (regFree1) {
        sqlite3VdbeTypeofColumn(v,r1);
      }
      sqlite3VdbeAddOp2(v,op,r1,dest);
      break;
    }
    case SQTK_BETWEEN:
    {
      exprCodeBetween(pParse,pExpr,dest,sq_fn_sqlite3ExprIfTrue,jumpIfNull);
      break;
    }
    case SQTK_IN:
    {
      I64 destIfFalse = sqlite3VdbeMakeLabel(pParse);
      I64 destIfNull;
      if (jumpIfNull) {
        sq_t3 = dest;
      } else {
        sq_t3 = destIfFalse;
      }
      destIfNull = sq_t3;
      sqlite3ExprCodeIN(pParse,pExpr,destIfFalse,destIfNull);
      sqlite3VdbeGoto(v,dest);
      sqlite3VdbeResolveLabel(v,destIfFalse);
      break;
    }
    default:
    {
default_expr:
      if ((pExpr->flags & (1 | 0x10000000)) == 0x10000000) {
        sqlite3VdbeGoto(v,dest);
      } else if ((pExpr->flags & (1 | 0x20000000)) == 0x20000000) {
        // No-op
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr,&regFree1);
        sqlite3VdbeAddOp3(v,OP_If,r1,dest,jumpIfNull != 0);
      }
      break;
    }
  }
  sqlite3ReleaseTempReg(pParse,regFree1);
  sqlite3ReleaseTempReg(pParse,regFree2);
}

//Generate code for a boolean expression such that a jump is made
//to the label "dest" if the expression is false but execution
//continues straight thru if the expression is true.
//If the expression evaluates to NULL (neither true nor false) then
//jump if jumpIfNull is SQLITE_JUMPIFNULL or fall through if jumpIfNull
//is 0.
U0 sqlite3ExprIfFalse(CParse *pParse, CExpr *pExpr, I32 dest, I32 jumpIfNull)
{
  I64 sq_t1;
  I64 sq_t2;
  CVdbe *v = pParse->pVdbe;
  I64 op = 0;
  I32 regFree1 = 0;
  I32 regFree2 = 0;
  I32 r1;
  I32 r2;

  //assert( jumpIfNull==SQLITE_JUMPIFNULL || jumpIfNull==0 );
  if (v == 0) {
    return;
  }  //Existence of VDBE checked by caller
  if (pExpr == 0) {
    return;
  }
  //assert( !ExprHasVVAProperty(pExpr,EP_Immutable) );

  // The value of pExpr->op and op are related as follows:

  //      pExpr->op            op
  //      ---------          ----------
  //      TK_ISNULL          OP_NotNull
  //      TK_NOTNULL         OP_IsNull
  //      TK_NE              OP_Eq
  //      TK_EQ              OP_Ne
  //      TK_GT              OP_Le
  //      TK_LE              OP_Gt
  //      TK_GE              OP_Lt
  //      TK_LT              OP_Ge

  //For other values of pExpr->op, op is undefined and unused.
  //The value of TK_ and OP_ constants are arranged such that we
  //can compute the mapping above using the following expression.
  //Assert()s verify that the computation is correct.
  op = ((pExpr->op + (SQTK_ISNULL & 1)) ^ 1) - (SQTK_ISNULL & 1);

  // Verify correct alignment of TK_ and OP_ constants
  //assert( pExpr->op!=TK_ISNULL || op==OP_NotNull );
  //assert( pExpr->op!=TK_NOTNULL || op==OP_IsNull );
  //assert( pExpr->op!=TK_NE || op==OP_Eq );
  //assert( pExpr->op!=TK_EQ || op==OP_Ne );
  //assert( pExpr->op!=TK_LT || op==OP_Ge );
  //assert( pExpr->op!=TK_LE || op==OP_Gt );
  //assert( pExpr->op!=TK_GT || op==OP_Le );
  //assert( pExpr->op!=TK_GE || op==OP_Lt );

  switch (pExpr->op) {
    case SQTK_AND:
    case SQTK_OR:
    {
      CExpr *pAlt = sqlite3ExprSimplifiedAndOr(pExpr);
      if (pAlt != pExpr) {
        sqlite3ExprIfFalse(pParse,pAlt,dest,jumpIfNull);
      } else {
        CExpr *pFirst;
        CExpr *pSecond;
        if (exprEvalRhsFirst(pExpr)) {
          pFirst = pExpr->pRight;
          pSecond = pExpr->pLeft;
        } else {
          pFirst = pExpr->pLeft;
          pSecond = pExpr->pRight;
        }
        if (pExpr->op == SQTK_AND) {
          sqlite3ExprIfFalse(pParse,pFirst,dest,jumpIfNull);
          sqlite3ExprIfFalse(pParse,pSecond,dest,jumpIfNull);
        } else {
          I64 d2 = sqlite3VdbeMakeLabel(pParse);
          sqlite3ExprIfTrue(pParse,pFirst,d2,jumpIfNull ^ SQLITE_JUMPIFNULL);
          sqlite3ExprIfFalse(pParse,pSecond,dest,jumpIfNull);
          sqlite3VdbeResolveLabel(v,d2);
        }
      }
      break;
    }
    case SQTK_NOT:
    {
      sqlite3ExprIfTrue(pParse,pExpr->pLeft,dest,jumpIfNull);
      break;
    }
    case SQTK_TRUTH:
    {
      I64 isNot;  //IS NOT TRUE or IS NOT FALSE
      I64 isTrue;  //IS TRUE or IS NOT TRUE
      isNot = pExpr->op2 == SQTK_ISNOT;
      isTrue = sqlite3ExprTruthValue(pExpr->pRight);
      if (isTrue ^ isNot) {
        // IS TRUE and IS NOT FALSE
        if (isNot) {
          sq_t1 = 0;
        } else {
          sq_t1 = SQLITE_JUMPIFNULL;
        }
        sqlite3ExprIfFalse(pParse,pExpr->pLeft,dest,sq_t1);

      } else {
        // IS FALSE and IS NOT TRUE
        if (isNot) {
          sq_t2 = 0;
        } else {
          sq_t2 = SQLITE_JUMPIFNULL;
        }
        sqlite3ExprIfTrue(pParse,pExpr->pLeft,dest,sq_t2);
      }
      break;
    }
    case SQTK_IS:
    case SQTK_ISNOT:
    if (pExpr->op == SQTK_IS) {
      op = SQTK_NE;
    } else {
      op = SQTK_EQ;
    }
    jumpIfNull = SQLITE_NULLEQ;
    // no break
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    case SQTK_NE:
    case SQTK_EQ:
    {
      I64 addrIsNull;
      if (sqlite3ExprIsVector(pExpr->pLeft)) {
        goto default_expr;
      }
      if ((pExpr->flags & 0x400000) != 0 && jumpIfNull != SQLITE_NULLEQ) {
        addrIsNull = exprComputeOperands(pParse,pExpr,&r1,&r2,&regFree1,&regFree2);
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
        r2 = sqlite3ExprCodeTemp(pParse,pExpr->pRight,&regFree2);
        addrIsNull = 0;
      }
      codeCompare(pParse,pExpr->pLeft,pExpr->pRight,op,r1,r2,dest,jumpIfNull,
          (pExpr->flags & 1024) != 0);
      //assert(TK_LT==OP_Lt);
      //assert(TK_LE==OP_Le);
      //assert(TK_GT==OP_Gt);
      //assert(TK_GE==OP_Ge);
      //assert(TK_EQ==OP_Eq);
      //assert(TK_NE==OP_Ne);
      if (addrIsNull) {
        if (jumpIfNull) {
          sqlite3VdbeChangeP2(v,addrIsNull,dest);
        } else {
          sqlite3VdbeJumpHere(v,addrIsNull);
        }
      }
      break;
    }
    case SQTK_ISNULL:
    case SQTK_NOTNULL:
    {
      r1 = sqlite3ExprCodeTemp(pParse,pExpr->pLeft,&regFree1);
      //assert( regFree1==0 || regFree1==r1 );
      if (regFree1) {
        sqlite3VdbeTypeofColumn(v,r1);
      }
      sqlite3VdbeAddOp2(v,op,r1,dest);
      break;
    }
    case SQTK_BETWEEN:
    {
      exprCodeBetween(pParse,pExpr,dest,sq_fn_sqlite3ExprIfFalse,jumpIfNull);
      break;
    }
    case SQTK_IN:
    {
      if (jumpIfNull) {
        sqlite3ExprCodeIN(pParse,pExpr,dest,dest);
      } else {
        I64 destIfNull = sqlite3VdbeMakeLabel(pParse);
        sqlite3ExprCodeIN(pParse,pExpr,dest,destIfNull);
        sqlite3VdbeResolveLabel(v,destIfNull);
      }
      break;
    }
    default:
    {
default_expr:
      if ((pExpr->flags & (1 | 0x20000000)) == 0x20000000) {
        sqlite3VdbeGoto(v,dest);
      } else if ((pExpr->flags & (1 | 0x10000000)) == 0x10000000) {
        // no-op
      } else {
        r1 = sqlite3ExprCodeTemp(pParse,pExpr,&regFree1);
        sqlite3VdbeAddOp3(v,OP_IfNot,r1,dest,jumpIfNull != 0);
      }
      break;
    }
  }
  sqlite3ReleaseTempReg(pParse,regFree1);
  sqlite3ReleaseTempReg(pParse,regFree2);
}

//Like sqlite3ExprIfFalse() except that a copy is made of pExpr before
//code generation, and that copy is deleted after code generation. This
//ensures that the original pExpr is unchanged.
U0 sqlite3ExprIfFalseDup(CParse *pParse, CExpr *pExpr, I32 dest, I32 jumpIfNull)
{
  Csqlite3 *db = pParse->db;
  CExpr *pCopy = sqlite3ExprDup(db,pExpr,0);
  if (db->mallocFailed == 0) {
    sqlite3ExprIfFalse(pParse,pCopy,dest,jumpIfNull);
  }
  sqlite3ExprDelete(db,pCopy);
}

//Expression pVar is guaranteed to be an SQL variable. pExpr may be any
//type of expression.
//If pExpr is a simple SQL value - an integer, real, string, blob
//or NULL value - then the VDBE currently being prepared is configured
//to re-prepare each time a new value is bound to variable pVar.
//Additionally, if pExpr is a simple SQL value and the value is the
//same as that currently bound to variable pVar, non-zero is returned.
//Otherwise, if the values are not the same or if pExpr is not a simple
//SQL value, zero is returned.
//If the SQLITE_EnableQPSG flag is set on the database connection, then
//this routine always returns false.
I32 exprCompareVariable(CParse *pParse, CExpr *pVar, CExpr *pExpr)
{
  I64 res = 2;
  I64 iVar;
  CMem *pL;
  CMem *pR = 0;

  if (pExpr->op == SQTK_VARIABLE && pVar->iColumn == pExpr->iColumn) {
    return 0;
  }
  if ((pParse->db->flags & SQLITE_EnableQPSG) != 0) {
    return 2;
  }
  sqlite3ValueFromExpr(pParse->db,pExpr,SQLITE_UTF8,SQLITE_AFF_BLOB,&pR);
  if (pR) {
    iVar = pVar->iColumn;
    sqlite3VdbeReprepareOnBind(pParse->pVdbe,iVar,0);
    pL = sqlite3VdbeGetBoundValue(pParse->pReprepare,iVar,SQLITE_AFF_BLOB);
    if (pL) {
      I64 eType;
      if (sqlite3_value_type(pL) == SQLITE_TEXT) {
        sqlite3_value_text(pL);  //Make sure the encoding is UTF-8
      }
      // The bound value and the literal must be interchangeable, not
      //just compare equal. For example, integer 1 and real 1.0 are equal
      //according to MemCompare(), but are different if TEXT affinity
      //is applied to them.
      eType = sqlite3_value_type(pL);
      if (eType == sqlite3_value_type(pR) && sqlite3MemCompare(pL,pR,0) == 0) {
        res = 0;
      }
    }
    sqlite3ValueFree(pR);
    sqlite3ValueFree(pL);
  }
  return res;
}

//Do a deep comparison of two expression trees.  Return 0 if the two
//expressions are completely identical.  Return 1 if they differ only
//by a COLLATE operator at the top level.  Return 2 if there are differences
//other than the top-level COLLATE operator.
//If any subelement of pB has Expr.iTable==(-1) then it is allowed
//to compare equal to an equivalent element in pA with Expr.iTable==iTab.
//The pA side might be using TK_REGISTER.  If that is the case and pB is
//not using TK_REGISTER but is otherwise equivalent, then still return 0.
//Sometimes this routine will return 2 even if the two expressions
//really are equivalent.  If we cannot prove that the expressions are
//identical, we return 2 just to be safe.  So if this routine
//returns 2, then you do not really know for certain if the two
//expressions are the same.  But if you get a 0 or 1 return, then you
//can be sure the expressions are the same.  In the places where
//this routine is used, it does not hurt to get an extra 2 - that
//just might result in some slightly slower code.  But returning
//an incorrect 0 or 1 could lead to a malfunction.
//If pParse is not NULL and SQLITE_EnableQPSG is off then TK_VARIABLE
//terms in pA with bindings in pParse->pReprepare can be matched against
//literals in pB.  The pParse->pVdbe->expmask bitmask is updated for
//each variable referenced.
I32 sqlite3ExprCompare(CParse *pParse, CExpr *pA, CExpr *pB, I32 iTab)
{
  I64 combinedFlags;
  if (pA == 0 || pB == 0) {
    if (pB == pA) {
      return 0;
    }
    return 2;
  }
  if (pParse && pA->op == SQTK_VARIABLE) {
    return exprCompareVariable(pParse,pA,pB);
  }
  combinedFlags = pA->flags | pB->flags;
  if (combinedFlags & EP_IntValue) {
    if ((pA->flags & pB->flags & EP_IntValue) != 0 && pA->u.iValue == pB->u.iValue) {
      return 0;
    }
    return 2;
  }
  if (pA->op != pB->op || pA->op == SQTK_RAISE) {
    if (pA->op == SQTK_COLLATE && sqlite3ExprCompare(pParse,pA->pLeft,pB,iTab) < 2) {
      return 1;
    }
    if (pB->op == SQTK_COLLATE && sqlite3ExprCompare(pParse,pA,pB->pLeft,iTab) < 2) {
      return 1;
    }
    if (pA->op == SQTK_AGG_COLUMN && pB->op == SQTK_COLUMN && pB->iTable < 0 &&
        pA->iTable == iTab) {
      // fall through
    } else {
      return 2;
    }
  }
  //assert( !ExprHasProperty(pA, EP_IntValue) );
  //assert( !ExprHasProperty(pB, EP_IntValue) );
  if (pA->u.zToken) {
    if (pA->op == SQTK_FUNCTION || pA->op == SQTK_AGG_FUNCTION) {
      if (sqlite3StrICmp(pA->u.zToken,pB->u.zToken) != 0) {
        return 2;
      }
      //assert( pA->op==pB->op );
      if (((pA->flags & 0x1000000) != 0) != ((pB->flags & 0x1000000) != 0)) {
        return 2;
      }
      if ((pA->flags & 0x1000000) != 0) {
        if (sqlite3WindowCompare(pParse,pA->y.pWin,pB->y.pWin,1) != 0) {
          return 2;
        }
      }
    } else if (pA->op == SQTK_NULL) {
      return 0;
    } else if (pA->op == SQTK_COLLATE) {
      if (sqlite3_stricmp(pA->u.zToken,pB->u.zToken) != 0) {
        return 2;
      }
    } else if (pB->u.zToken != 0 && pA->op != SQTK_COLUMN && pA->op != SQTK_AGG_COLUMN &&
        SqStrCmp(pA->u.zToken,pB->u.zToken) != 0) {
      return 2;
    }
  }
  if ((pA->flags & (EP_Distinct | EP_Commuted)) != (pB->flags & (EP_Distinct | EP_Commuted))) {
    return 2;
  }
  if ((combinedFlags & 65536) == 0) {
    if (combinedFlags & EP_xIsSelect) {
      return 2;
    }
    if ((combinedFlags & EP_FixedCol) == 0 && sqlite3ExprCompare(pParse,pA->pLeft,pB->pLeft,iTab)) {
      return 2;
    }
    if (sqlite3ExprCompare(pParse,pA->pRight,pB->pRight,iTab)) {
      return 2;
    }
    if (sqlite3ExprListCompare(pA->x.pList,pB->x.pList,iTab)) {
      return 2;
    }
    if (pA->op != SQTK_STRING && pA->op != SQTK_TRUEFALSE && (combinedFlags & 16384) == 0) {
      if (pA->iColumn != pB->iColumn) {
        return 2;
      }
      if (pA->op2 != pB->op2 && pA->op == SQTK_TRUTH) {
        return 2;
      }
      if (pA->op != SQTK_IN && pA->iTable != pB->iTable && pA->iTable != iTab) {
        return 2;
      }
    }
  }
  return 0;
}

//Compare two ExprList objects.  Return 0 if they are identical, 1
//if they are certainly different, or 2 if it is not possible to
//determine if they are identical or not.
//If any subelement of pB has Expr.iTable==(-1) then it is allowed
//to compare equal to an equivalent element in pA with Expr.iTable==iTab.
//This routine might return non-zero for equivalent ExprLists.  The
//only consequence will be disabled optimizations.  But this routine
//must never return 0 if the two ExprList objects are different, or
//a malfunction will result.
//Two NULL pointers are considered to be the same.  But a NULL pointer
//always differs from a non-NULL pointer.
I32 sqlite3ExprListCompare(CExprList *pA, CExprList *pB, I32 iTab)
{
  I64 i;
  if (pA == 0 && pB == 0) {
    return 0;
  }
  if (pA == 0 || pB == 0) {
    return 1;
  }
  if (pA->nExpr != pB->nExpr) {
    return 1;
  }
  for (i = 0; i < pA->nExpr; i++) {
    I64 res;
    CExpr *pExprA = pA->a[i].pExpr;
    CExpr *pExprB = pB->a[i].pExpr;
    if (pA->a[i].fg.sortFlags != pB->a[i].fg.sortFlags) {
      return 1;
    }
    if (res = sqlite3ExprCompare(0,pExprA,pExprB,iTab)) {
      return res;
    }
  }
  return 0;
}

//Like sqlite3ExprCompare() except COLLATE operators at the top-level
//are ignored.
I32 sqlite3ExprCompareSkip(CExpr *pA, CExpr *pB, I32 iTab)
{
  return sqlite3ExprCompare(0,sqlite3ExprSkipCollate(pA),sqlite3ExprSkipCollate(pB),iTab);
}

//Return non-zero if Expr p can only be true if pNN is not NULL.
//Or if seenNot is true, return non-zero if Expr p can only be
//non-NULL if pNN is not NULL
I32 exprImpliesNotNull(CParse *pParse, CExpr *p, CExpr *pNN, I32 iTab, I32 seenNot)
{
  //assert( p );
  //assert( pNN );
  if (sqlite3ExprCompare(pParse,p,pNN,iTab) == 0) {
    return pNN->op != SQTK_NULL;
  }
  switch (p->op) {
    case SQTK_IN:
    {
      if (seenNot && (p->flags & 4096) != 0) {
        return 0;
      }
      //assert( ExprUseXSelect(p) || (p->x.pList!=0 && p->x.pList->nExpr>0) );
      return exprImpliesNotNull(pParse,p->pLeft,pNN,iTab,1);
    }
    case SQTK_BETWEEN:
    {
      CExprList *pList;
      //assert( ExprUseXList(p) );
      pList = p->x.pList;
      //assert( pList!=0 );
      //assert( pList->nExpr==2 );
      if (seenNot) {
        return 0;
      }
      if (exprImpliesNotNull(pParse,pList->a[0].pExpr,pNN,iTab,1) || exprImpliesNotNull(pParse,
          pList->a[1].pExpr,pNN,iTab,1)) {
        return 1;
      }
      return exprImpliesNotNull(pParse,p->pLeft,pNN,iTab,1);
    }
    case SQTK_EQ:
    case SQTK_NE:
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    case SQTK_PLUS:
    case SQTK_MINUS:
    case SQTK_BITOR:
    case SQTK_LSHIFT:
    case SQTK_RSHIFT:
    case SQTK_CONCAT:
    seenNot = 1;
    // no break
    case SQTK_STAR:
    case SQTK_REM:
    case SQTK_BITAND:
    case SQTK_SLASH:
    {
      if (exprImpliesNotNull(pParse,p->pRight,pNN,iTab,seenNot)) {
        return 1;
      }
      // no break
    }
    case SQTK_SPAN:
    case SQTK_COLLATE:
    case SQTK_UPLUS:
    case SQTK_UMINUS:
    {
      return exprImpliesNotNull(pParse,p->pLeft,pNN,iTab,seenNot);
    }
    case SQTK_TRUTH:
    {
      if (seenNot) {
        return 0;
      }
      if (p->op2 != SQTK_IS) {
        return 0;
      }
      return exprImpliesNotNull(pParse,p->pLeft,pNN,iTab,1);
    }
    case SQTK_BITNOT:
    case SQTK_NOT:
    {
      return exprImpliesNotNull(pParse,p->pLeft,pNN,iTab,1);
    }
  }
  return 0;
}

//Return true if the boolean value of the expression is always either
//FALSE or NULL.
I32 sqlite3ExprIsNotTrue(CExpr *pExpr)
{
  I32 v;
  if (pExpr->op == SQTK_NULL) {
    return 1;
  }
  if (pExpr->op == SQTK_TRUEFALSE && sqlite3ExprTruthValue(pExpr) == 0) {
    return 1;
  }
  v = 1;
  if (sqlite3ExprIsInteger(pExpr,&v,0,0) && v == 0) {
    return 1;
  }
  return 0;
}

//Return true if the expression is one of the following:
//   CASE WHEN x THEN y END
//   CASE WHEN x THEN y ELSE NULL END
//   CASE WHEN x THEN y ELSE false END
//   iif(x,y)
//   iif(x,y,NULL)
//   iif(x,y,false)
I32 sqlite3ExprIsIIF(Csqlite3 *db, CExpr *pExpr)
{
  CExprList *pList;
  if (pExpr->op == SQTK_FUNCTION) {
    U8 *z = pExpr->u.zToken;
    CFuncDef *pDef;
    if (z[0] != 'i' && z[0] != 'I') {
      return 0;
    }
    if (pExpr->x.pList == 0) {
      return 0;
    }
    pDef = sqlite3FindFunction(db,z,pExpr->x.pList->nExpr,db->enc,0);

    if (pDef == 0) {
      return 0;
    }
    if ((pDef->funcFlags & SQLITE_FUNC_INLINE) == 0) {
      return 0;
    }
    if (SqI32(SqPtrInt(pDef->pUserData)) != INLINEFUNC_iif) {
      return 0;
    }
  } else if (pExpr->op == SQTK_CASE) {
    if (pExpr->pLeft != 0) {
      return 0;
    }
  } else {
    return 0;
  }
  pList = pExpr->x.pList;
  //assert( pList!=0 );
  if (pList->nExpr == 2) {
    return 1;
  }
  if (pList->nExpr == 3 && sqlite3ExprIsNotTrue(pList->a[2].pExpr)) {
    return 1;
  }
  return 0;
}

//Return true if we can prove the pE2 will always be true if pE1 is
//true.  Return false if we cannot complete the proof or if pE2 might
//be false.  Examples:
//    pE1: x==5        pE2: x==5             Result: true
//    pE1: x>0         pE2: x==5             Result: false
//    pE1: x=21        pE2: x=21 OR y=43     Result: true
//    pE1: x!=123      pE2: x IS NOT NULL    Result: true
//    pE1: x!=?1       pE2: x IS NOT NULL    Result: true
//    pE1: x IS NULL   pE2: x IS NOT NULL    Result: false
//    pE1: x IS ?2     pE2: x IS NOT NULL    Result: false
//    pE1: iif(x,y)    pE2: x                Result: true
//    PE1: iif(x,y,0)  pE2: x                Result: true
//When comparing TK_COLUMN nodes between pE1 and pE2, if pE2 has
//Expr.iTable<0 then assume a table number given by iTab.
//If pParse is not NULL, then the values of bound variables in pE1 are
//compared against literal values in pE2 and pParse->pVdbe->expmask is
//modified to record which bound variables are referenced.  If pParse
//is NULL, then false will be returned if pE1 contains any bound variables.
//When in doubt, return false.  Returning true might give a performance
//improvement.  Returning false might cause a performance reduction, but
//it will always give the correct answer and is hence always safe.
I32 sqlite3ExprImpliesExpr(CParse *pParse, CExpr *pE1, CExpr *pE2, I32 iTab)
{
  if (sqlite3ExprCompare(pParse,pE1,pE2,iTab) == 0) {
    return 1;
  }
  if (pE2->op == SQTK_OR && (sqlite3ExprImpliesExpr(pParse,pE1,pE2->pLeft,iTab) ||
      sqlite3ExprImpliesExpr(pParse,pE1,pE2->pRight,iTab))) {
    return 1;
  }
  if (pE2->op == SQTK_NOTNULL && exprImpliesNotNull(pParse,pE1,pE2->pLeft,iTab,0)) {
    return 1;
  }
  if (sqlite3ExprIsIIF(pParse->db,pE1)) {
    return sqlite3ExprImpliesExpr(pParse,pE1->x.pList->a[0].pExpr,pE2,iTab);
  }
  return 0;
}

// This is a helper function to impliesNotNullRow().  In this routine,
//set pWalker->eCode to one only if *both* of the input expressions
//separately have the implies-not-null-row property.
U0 bothImplyNotNullRow(CWalker *pWalker, CExpr *pE1, CExpr *pE2)
{
  if (pWalker->eCode == 0) {
    sqlite3WalkExpr(pWalker,pE1);
    if (pWalker->eCode) {
      pWalker->eCode = 0;
      sqlite3WalkExpr(pWalker,pE2);
    }
  }
}

//This is the Expr node callback for sqlite3ExprImpliesNonNullRow().
//If the expression node requires that the table at pWalker->iCur
//have one or more non-NULL column, then set pWalker->eCode to 1 and abort.
//pWalker->mWFlags is non-zero if this inquiry is being undertaking on
//behalf of a RIGHT JOIN (or FULL JOIN).  That makes a difference when
//evaluating terms in the ON clause of an inner join.
//This routine controls an optimization.  False positives (setting
//pWalker->eCode to 1 when it should not be) are deadly, but false-negatives
//(never setting pWalker->eCode) is a harmless missed optimization.
I32 impliesNotNullRow(CWalker *pWalker, CExpr *pExpr)
{
  if ((pExpr->flags & 1) != 0) {
    return WRC_Prune;
  }
  if ((pExpr->flags & 2) != 0 && pWalker->mWFlags) {
    // If iCur is used in an inner-join ON clause to the left of a
    //RIGHT JOIN, that does *not* mean that the table must be non-null.
    //But it is difficult to check for that condition precisely.
    //To keep things simple, any use of iCur from any inner-join is
    //ignored while attempting to simplify a RIGHT JOIN.
    return WRC_Prune;
  }
  switch (pExpr->op) {
    case SQTK_ISNOT:
    case SQTK_ISNULL:
    case SQTK_NOTNULL:
    case SQTK_IS:
    case SQTK_VECTOR:
    case SQTK_FUNCTION:
    case SQTK_TRUTH:
    case SQTK_CASE:
    return WRC_Prune;

    case SQTK_COLUMN:
    if (pWalker->u.iCur == pExpr->iTable) {
      pWalker->eCode = 1;
      return WRC_Abort;
    }
    return WRC_Prune;

    case SQTK_OR:
    case SQTK_AND:
    // Both sides of an AND or OR must separately imply non-null-row.
    //Consider these cases:
    //   1.  NOT (x AND y)
    //   2.  x OR y
    //If only one of x or y is non-null-row, then the overall expression
    //can be true if the other arm is false (case 1) or true (case 2).
    bothImplyNotNullRow(pWalker,pExpr->pLeft,pExpr->pRight);
    return WRC_Prune;

    case SQTK_IN:
    // Beware of "x NOT IN ()" and "x NOT IN (SELECT 1 WHERE false)",
    //both of which can be true.  But apart from these cases, if
    //the left-hand side of the IN is NULL then the IN itself will be
    //NULL.
    if ((pExpr->flags & 4096) == 0 && pExpr->x.pList->nExpr > 0) {
      sqlite3WalkExpr(pWalker,pExpr->pLeft);
    }
    return WRC_Prune;

    case SQTK_BETWEEN:
    // In "x NOT BETWEEN y AND z" either x must be non-null-row or else
    //both y and z must be non-null row
    //assert( ExprUseXList(pExpr) );
    //assert( pExpr->x.pList->nExpr==2 );
    sqlite3WalkExpr(pWalker,pExpr->pLeft);
    bothImplyNotNullRow(pWalker,pExpr->x.pList->a[0].pExpr,pExpr->x.pList->a[1].pExpr);
    return WRC_Prune;

    // Virtual tables are allowed to use constraints like x=NULL.  So
    //a term of the form x=y does not prove that y is not null if x
    //is the column of a virtual table
    case SQTK_EQ:
    case SQTK_NE:
    case SQTK_LT:
    case SQTK_LE:
    case SQTK_GT:
    case SQTK_GE:
    {
      CExpr *pLeft = pExpr->pLeft;
      CExpr *pRight = pExpr->pRight;
      // The y.pTab=0 assignment in wherecode.c always happens after the
      //impliesNotNullRow() test
      //assert( pLeft->op!=TK_COLUMN || ExprUseYTab(pLeft) );
      //assert( pRight->op!=TK_COLUMN || ExprUseYTab(pRight) );
      if ((pLeft->op == SQTK_COLUMN && pLeft->y.pTab != 0 && 0) || (pRight->op == SQTK_COLUMN &&
          pRight->y.pTab != 0 && 0)) {
        return WRC_Prune;
      }
      // no break
    }
    default:
    return WRC_Continue;
  }
}

//Return true (non-zero) if expression p can only be true if at least
//one column of table iTab is non-null.  In other words, return true
//if expression p will always be NULL or false if every column of iTab
//is NULL.
//False negatives are acceptable.  In other words, it is ok to return
//zero even if expression p will never be true of every column of iTab
//is NULL.  A false negative is merely a missed optimization opportunity.
//False positives are not allowed, however.  A false positive may result
//in an incorrect answer.
//Terms of p that are marked with EP_OuterON (and hence that come from
//the ON or USING clauses of OUTER JOINS) are excluded from the analysis.
//This routine is used to check if a LEFT JOIN can be converted into
//an ordinary JOIN.  The p argument is the WHERE clause.  If the WHERE
//clause requires that some column of the right table of the LEFT JOIN
//be non-NULL, then the LEFT JOIN can be safely converted into an
//ordinary join.
I32 sqlite3ExprImpliesNonNullRow(CExpr *p, I32 iTab, I32 isRJ)
{
  CWalker w;
  p = sqlite3ExprSkipCollateAndLikely(p);
  if (p == 0) {
    return 0;
  }
  if (p->op == SQTK_NOTNULL) {
    p = p->pLeft;
  } else {
    while (p->op == SQTK_AND) {
      if (sqlite3ExprImpliesNonNullRow(p->pLeft,iTab,isRJ)) {
        return 1;
      }
      p = p->pRight;
    }
  }
  w.xExprCallback = &impliesNotNullRow;
  w.xSelectCallback = 0;
  w.xSelectCallback2 = 0;
  w.eCode = 0;
  w.mWFlags = isRJ != 0;
  w.u.iCur = iTab;
  sqlite3WalkExpr(&w,p);
  return w.eCode;
}

//Check to see if there are references to columns in table
//pWalker->u.pIdxCover->iCur can be satisfied using the index
//pWalker->u.pIdxCover->pIdx.
I32 exprIdxCover(CWalker *pWalker, CExpr *pExpr)
{
  if (pExpr->op == SQTK_COLUMN && pExpr->iTable == pWalker->u.pIdxCover->iCur &&
      sqlite3TableColumnToIndex(pWalker->u.pIdxCover->pIdx,pExpr->iColumn) < 0) {
    pWalker->eCode = 1;
    return WRC_Abort;
  }
  return WRC_Continue;
}

//Determine if an index pIdx on table with cursor iCur contains will
//the expression pExpr.  Return true if the index does cover the
//expression and false if the pExpr expression references table columns
//that are not found in the index pIdx.
//An index covering an expression means that the expression can be
//evaluated using only the index and without having to lookup the
//corresponding table entry.
I32 sqlite3ExprCoveredByIndex(CExpr *pExpr, I32 iCur, CIndex *pIdx)
{
  CWalker w;
  CIdxCover xcov;
  MemSet(&w,0,sizeof(CWalker));
  xcov.iCur = iCur;
  xcov.pIdx = pIdx;
  w.xExprCallback = &exprIdxCover;
  w.u.pIdxCover = &xcov;
  sqlite3WalkExpr(&w,pExpr);
  return !w.eCode;
}

//Walker SELECT callbacks for sqlite3ReferencesSrcList().
//When entering a new subquery on the pExpr argument, add all FROM clause
//entries for that subquery to the exclude list.
//When leaving the subquery, remove those entries from the exclude list.
I32 selectRefEnter(CWalker *pWalker, CSelect *pSelect)
{
  CRefSrcList *p = pWalker->u.pRefSrcList;
  CSrcList *pSrc = pSelect->pSrc;
  I64 i;
  I64 j;
  I32 *piNew;
  if (pSrc->nSrc == 0) {
    return WRC_Continue;
  }
  j = p->nExclude;
  p->nExclude += pSrc->nSrc;
  piNew = sqlite3DbRealloc(p->db,p->aiExclude,p->nExclude*4);
  if (piNew == 0) {
    p->nExclude = 0;
    return WRC_Abort;
  } else {
    p->aiExclude = piNew;
  }
  for (i = 0; i < pSrc->nSrc; i++,j++) {
    p->aiExclude[j] = pSrc->a[i].iCursor;
  }
  return WRC_Continue;
}

U0 selectRefLeave(CWalker *pWalker, CSelect *pSelect)
{
  CRefSrcList *p = pWalker->u.pRefSrcList;
  CSrcList *pSrc = pSelect->pSrc;
  if (p->nExclude) {
    //assert( p->nExclude>=pSrc->nSrc );
    p->nExclude -= pSrc->nSrc;
  }
}

// This is the Walker EXPR callback for sqlite3ReferencesSrcList().
//Set the 0x01 bit of pWalker->eCode if there is a reference to any
//of the tables shown in RefSrcList.pRef.
//Set the 0x02 bit of pWalker->eCode if there is a reference to a
//table is in neither RefSrcList.pRef nor RefSrcList.aiExclude.
I32 exprRefToSrcList(CWalker *pWalker, CExpr *pExpr)
{
  I64 sq_t1;
  if (pExpr->op == SQTK_COLUMN || pExpr->op == SQTK_AGG_COLUMN) {
    I64 i;
    CRefSrcList *p = pWalker->u.pRefSrcList;
    CSrcList *pSrc = p->pRef;
    I64 nSrc;
    if (pSrc) {
      sq_t1 = pSrc->nSrc;
    } else {
      sq_t1 = 0;
    }
    nSrc = sq_t1;
    for (i = 0; i < nSrc; i++) {
      if (pExpr->iTable == pSrc->a[i].iCursor) {
        pWalker->eCode |= 1;
        return WRC_Continue;
      }
    }
    for (i = 0; i < p->nExclude && p->aiExclude[i] != pExpr->iTable; i++) {
    }
    if (i >= p->nExclude) {
      pWalker->eCode |= 2;
    }
  }
  return WRC_Continue;
}

//Check to see if pExpr references any tables in pSrcList.
//Possible return values:
//   1         pExpr does references a table in pSrcList.
//   0         pExpr references some table that is not defined in either
//             pSrcList or in subqueries of pExpr itself.
//  -1         pExpr only references no tables at all, or it only
//             references tables defined in subqueries of pExpr itself.
//As currently used, pExpr is always an aggregate function call.  That
//fact is exploited for efficiency.
I32 sqlite3ReferencesSrcList(CParse *pParse, CExpr *pExpr, CSrcList *pSrcList)
{
  CWalker w;
  CRefSrcList x;
  //assert( pParse->db!=0 );
  MemSet(&w,0,sizeof(CWalker));
  MemSet(&x,0,sizeof(CRefSrcList));
  w.xExprCallback = &exprRefToSrcList;
  w.xSelectCallback = &selectRefEnter;
  w.xSelectCallback2 = &selectRefLeave;
  w.u.pRefSrcList = &x;
  x.db = pParse->db;
  x.pRef = pSrcList;
  //assert( pExpr->op==TK_AGG_FUNCTION );
  //assert( ExprUseXList(pExpr) );
  sqlite3WalkExprList(&w,pExpr->x.pList);
  if (pExpr->pLeft) {
    //assert( pExpr->pLeft->op==TK_ORDER );
    //assert( ExprUseXList(pExpr->pLeft) );
    //assert( pExpr->pLeft->x.pList!=0 );
    sqlite3WalkExprList(&w,pExpr->pLeft->x.pList);
  }
  if ((pExpr->flags & 0x1000000) != 0) {
    sqlite3WalkExpr(&w,pExpr->y.pWin->pFilter);
  }
  if (x.aiExclude) {
    sqlite3DbNNFreeNN(pParse->db,x.aiExclude);
  }
  if (w.eCode & 0x01) {
    return 1;
  } else if (w.eCode) {
    return 0;
  } else {
    return -1;
  }
}

//This is a Walker expression node callback.
//For Expr nodes that contain pAggInfo pointers, make sure the AggInfo
//object that is referenced does not refer directly to the Expr.  If
//it does, make a copy.  This is done because the pExpr argument is
//subject to change.
//The copy is scheduled for deletion using the sqlite3ExprDeferredDelete()
//which builds on the sqlite3ParserAddCleanup() mechanism.
I32 agginfoPersistExprCb(CWalker *pWalker, CExpr *pExpr)
{
  if (!((pExpr->flags & (65536 | 16384)) != 0) && pExpr->pAggInfo != 0) {
    CAggInfo *pAggInfo = pExpr->pAggInfo;
    I64 iAgg = pExpr->iAgg;
    CParse *pParse = pWalker->pParse;
    Csqlite3 *db = pParse->db;
    //assert( iAgg>=0 );
    if (pExpr->op != SQTK_AGG_FUNCTION) {
      if (iAgg < pAggInfo->nColumn && pAggInfo->aCol[iAgg].pCExpr == pExpr) {
        pExpr = sqlite3ExprDup(db,pExpr,0);
        if (pExpr && !sqlite3ExprDeferredDelete(pParse,pExpr)) {
          pAggInfo->aCol[iAgg].pCExpr = pExpr;
        }
      }
      //assert( pExpr->op==TK_AGG_FUNCTION );
    } else if (iAgg < pAggInfo->nFunc && pAggInfo->aFunc[iAgg].pFExpr == pExpr) {
      pExpr = sqlite3ExprDup(db,pExpr,0);
      if (pExpr && !sqlite3ExprDeferredDelete(pParse,pExpr)) {
        pAggInfo->aFunc[iAgg].pFExpr = pExpr;
      }
    }
  }
  return WRC_Continue;
}

//Initialize a Walker object so that will persist AggInfo entries referenced
//by the tree that is walked.
U0 sqlite3AggInfoPersistWalkerInit(CWalker *pWalker, CParse *pParse)
{
  MemSet(pWalker,0,sizeof(CWalker));
  pWalker->pParse = pParse;
  pWalker->xExprCallback = &agginfoPersistExprCb;
  pWalker->xSelectCallback = &sqlite3SelectWalkNoop;
}

//Add a new element to the pAggInfo->aCol[] array.  Return the index of
//the new element.  Return a negative number if malloc fails.
I32 addAggInfoColumn(Csqlite3 *db, CAggInfo *pInfo)
{
  I32 i;
  pInfo->aCol = sqlite3ArrayAllocate(db,pInfo->aCol,sizeof(CAggInfo_col),&pInfo->nColumn,&i);
  return i;
}

//Add a new element to the pAggInfo->aFunc[] array.  Return the index of
//the new element.  Return a negative number if malloc fails.
I32 addAggInfoFunc(Csqlite3 *db, CAggInfo *pInfo)
{
  I32 i;
  pInfo->aFunc = sqlite3ArrayAllocate(db,pInfo->aFunc,sizeof(CAggInfo_func),&pInfo->nFunc,&i);
  return i;
}

//Search the AggInfo object for an aCol[] entry that has iTable and iColumn.
//Return the index in aCol[] of the entry that describes that column.
//If no prior entry is found, create a new one and return -1.  The
//new column will have an index of pAggInfo->nColumn-1.
U0 findOrCreateAggInfoColumn(CParse *pParse, CAggInfo *pAggInfo, CExpr *pExpr)
{
  CAggInfo_col *pCol;
  I64 k;
  I64 mxTerm = pParse->db->aLimit[SQLITE_LIMIT_COLUMN];

  //assert( mxTerm <= SMXV(i16) );
  //assert( pAggInfo->iFirstReg==0 );
  pCol = pAggInfo->aCol;
  for (k = 0; k < pAggInfo->nColumn; k++,pCol++) {
    if (pCol->pCExpr == pExpr) {
      return;
    }
    if (pCol->iTable == pExpr->iTable && pCol->iColumn == pExpr->iColumn &&
        pExpr->op != SQTK_IF_NULL_ROW) {
      goto fix_up_expr;
    }
  }
  k = addAggInfoColumn(pParse->db,pAggInfo);
  if (k < 0) {
    // OOM on resize
    //assert( pParse->db->mallocFailed );
    return;
  }
  if (k > mxTerm) {
    sqlite3ErrorMsg(pParse,"more than %d aggregate terms",mxTerm);
    k = mxTerm;
  }
  pCol = &pAggInfo->aCol[k];
  //assert( ExprUseYTab(pExpr) );
  pCol->pTab = pExpr->y.pTab;
  pCol->iTable = pExpr->iTable;
  pCol->iColumn = pExpr->iColumn;
  pCol->iSorterColumn = -1;
  pCol->pCExpr = pExpr;
  if (pAggInfo->pGroupBy && pExpr->op != SQTK_IF_NULL_ROW) {
    I64 j;
    I64 n;
    CExprList *pGB = pAggInfo->pGroupBy;
    CExprList_item *pTerm = pGB->a;
    n = pGB->nExpr;
    for (j = 0; j < n; j++,pTerm++) {
      CExpr *pE = pTerm->pExpr;
      if (pE->op == SQTK_COLUMN && pE->iTable == pExpr->iTable && pE->iColumn == pExpr->iColumn) {
        pCol->iSorterColumn = j;
        break;
      }
    }
  }
  if (pCol->iSorterColumn < 0) {
    pCol->iSorterColumn = pAggInfo->nSortingColumn++;
  }
fix_up_expr:
  //assert( pExpr->pAggInfo==0 || pExpr->pAggInfo==pAggInfo );
  pExpr->pAggInfo = pAggInfo;
  if (pExpr->op == SQTK_COLUMN) {
    pExpr->op = SQTK_AGG_COLUMN;
  }
  //assert( k <= SMXV(pExpr->iAgg) );
  pExpr->iAgg = SqI16(k);
}

//This is the xExprCallback for a tree walker.  It is used to
//implement sqlite3ExprAnalyzeAggregates().  See sqlite3ExprAnalyzeAggregates
//for additional information.
I32 analyzeAggregate(CWalker *pWalker, CExpr *pExpr)
{
  I64 i;
  CNameContext *pNC = pWalker->u.pNC;
  CParse *pParse = pNC->pParse;
  CSrcList *pSrcList = pNC->pSrcList;
  CAggInfo *pAggInfo = pNC->uNC.pAggInfo;

  //assert( pNC->ncFlags & NC_UAggInfo );
  //assert( pAggInfo->iFirstReg==0 );
  switch (pExpr->op) {
    default:
    {
      CIndexedExpr *pIEpr;
      CExpr tmp;
      //assert( pParse->iSelfTab==0 );
      if ((pNC->ncFlags & NC_InAggFunc) == 0) {
        break;
      }
      if (pParse->pIdxEpr == 0) {
        break;
      }
      if (pWalker->walkerDepth > 0) {
        break;  //See bug report 2026-11-07T18:33:11Z
      }
      for (pIEpr = pParse->pIdxEpr; pIEpr; pIEpr = pIEpr->pIENext) {
        I64 iDataCur = pIEpr->iDataCur;
        if (iDataCur < 0) {
          continue;
        }
        // If the index might be on the NULL row of an outer join, then the
        //expression must not be replaced by a plain read of the index
        //column, as the value of the expression on the NULL row is not
        //necessarily NULL. In many cases (when the GROUP BY is not
        //using temp b-tree to sort), sqlite3IndexedExprLookup() will make
        //the same substitution later on anyway.
        if (pIEpr->bMaybeNullRow) {
          continue;
        }
        if (indexedExprCompare(pIEpr,pExpr,iDataCur) == 0) {
          break;
        }
      }
      if (pIEpr == 0) {
        break;
      }
      if (!((pExpr->flags & (0x1000000 | 0x2000000)) == 0)) {
        break;
      }
      for (i = 0; i < pSrcList->nSrc; i++) {
        if (pSrcList->a[i].iCursor == pIEpr->iDataCur) {
          break;
        }
      }
      if (i >= pSrcList->nSrc) {
        break;
      }
      if (pExpr->pAggInfo != 0) {
        break;
      }  //Resolved by outer context
      if ((pExpr->flags & 0x80000000) != 0 && sqlite3ExprCanReturnSubtype(pParse,pExpr)) {
        break;
      }
      if (pParse->nErr) {
        return WRC_Abort;
      }

      // If we reach this point, it means that expression pExpr can be
      //translated into a reference to an index column as described by
      //pIEpr.
      MemSet(&tmp,0,sizeof(CExpr));
      tmp.op = SQTK_AGG_COLUMN;
      tmp.iTable = pIEpr->iIdxCur;
      tmp.iColumn = pIEpr->iIdxCol;
      findOrCreateAggInfoColumn(pParse,pAggInfo,&tmp);
      if (pParse->nErr) {
        return WRC_Abort;
      }
      //assert( pAggInfo->aCol!=0 );
      //assert( tmp.iAgg<pAggInfo->nColumn );
      pAggInfo->aCol[tmp.iAgg].pCExpr = pExpr;
      pExpr->pAggInfo = pAggInfo;
      pExpr->iAgg = tmp.iAgg;
      return WRC_Prune;
    }
    case SQTK_IF_NULL_ROW:
    case SQTK_AGG_COLUMN:
    case SQTK_COLUMN:
    {
      // Check to see if the column is in one of the tables in the FROM
      //clause of the aggregate query
      if (pSrcList != 0) {
        CSrcItem *pItem = pSrcList->a;
        for (i = 0; i < pSrcList->nSrc; i++,pItem++) {
          //assert( !ExprHasProperty(pExpr, EP_TokenOnly|EP_Reduced) );
          if (pExpr->iTable == pItem->iCursor) {
            findOrCreateAggInfoColumn(pParse,pAggInfo,pExpr);
            break;
          }  //endif pExpr->iTable==pItem->iCursor
        }  //end loop over pSrcList
      }
      return WRC_Continue;
    }
    case SQTK_AGG_FUNCTION:
    {
      if ((pNC->ncFlags & NC_InAggFunc) == 0 && pWalker->walkerDepth == (pExpr->op2 | 0) &&
          pExpr->pAggInfo == 0) {
        // Check to see if pExpr is a duplicate of another aggregate
        //function that is already in the pAggInfo structure
        CAggInfo_func *pItem2 = pAggInfo->aFunc;
        I64 mxTerm = pParse->db->aLimit[SQLITE_LIMIT_COLUMN];
        //assert( mxTerm <= SMXV(i16) );
        for (i = 0; i < pAggInfo->nFunc; i++,pItem2++) {
          if (pItem2->pFExpr == pExpr) {
            break;
          }
          if (sqlite3ExprCompare(0,pItem2->pFExpr,pExpr,-1) == 0 &&
              ((pItem2->pFExpr->flags & 0x80000000) != 0) == ((pExpr->flags & 0x80000000) != 0)) {
            // Only reuse identical aggregate exprs, where the EP_SubtArg bit
            //part of the meaning of "identical".
            break;
          }
        }
        if (i > mxTerm) {
          sqlite3ErrorMsg(pParse,"more than %d aggregate terms",mxTerm);
          i = mxTerm;
          //assert( i<pAggInfo->nFunc );
        } else if (i >= pAggInfo->nFunc) {
          // pExpr is original.  Make a new entry in pAggInfo->aFunc[]
          I64 enc = pParse->db->enc;
          i = addAggInfoFunc(pParse->db,pAggInfo);
          if (i >= 0) {
            I64 nArg;
            //assert( !ExprHasProperty(pExpr, EP_xIsSelect) );
            pItem2 = &pAggInfo->aFunc[i];
            pItem2->pFExpr = pExpr;
            //assert( ExprUseUToken(pExpr) );
            if (pExpr->x.pList) {
              nArg = pExpr->x.pList->nExpr;
            } else {
              nArg = 0;
            }
            pItem2->pFunc = sqlite3FindFunction(pParse->db,pExpr->u.zToken,nArg,enc,0);
            //assert( pItem->bOBUnique==0 );
            if (pExpr->pLeft && (pItem2->pFunc->funcFlags & SQLITE_FUNC_NEEDCOLL) == 0) {
              // The NEEDCOLL test above causes any ORDER BY clause on
              //aggregate min() or max() to be ignored.
              CExprList *pOBList;
              //assert( nArg>0 );
              //assert( pExpr->pLeft->op==TK_ORDER );
              //assert( ExprUseXList(pExpr->pLeft) );
              pItem2->iOBTab = pParse->nTab++;
              pOBList = pExpr->pLeft->x.pList;
              //assert( pOBList->nExpr>0 );
              //assert( pItem->bOBUnique==0 );
              if (pOBList->nExpr == 1 && nArg == 1 && sqlite3ExprCompare(0,pOBList->a[0].pExpr,
                  pExpr->x.pList->a[0].pExpr,-1) == 0) {
                pItem2->bOBPayload = 0;
                pItem2->bOBUnique = (pExpr->flags & 4) != 0;
              } else {
                pItem2->bOBPayload = 1;
              }
              pItem2->bUseSubtype = (pItem2->pFunc->funcFlags & SQLITE_SUBTYPE) != 0;
            } else {
              pItem2->iOBTab = -1;
            }
            if ((pExpr->flags & 4) != 0 && !pItem2->bOBUnique) {
              pItem2->iDistinct = pParse->nTab++;
            } else {
              pItem2->iDistinct = -1;
            }
          }
        }
        // Make pExpr point to the appropriate pAggInfo->aFunc[] entry
        //assert( !ExprHasProperty(pExpr, EP_TokenOnly|EP_Reduced) );
        //assert( i <= SMXV(pExpr->iAgg) );
        pExpr->iAgg = SqI16(i);
        pExpr->pAggInfo = pAggInfo;
        return WRC_Prune;
      } else {
        return WRC_Continue;
      }
    }
  }
  return WRC_Continue;
}

//Analyze the pExpr expression looking for aggregate functions and
//for variables that need to be added to AggInfo object that pNC->pAggInfo
//points to.  Additional entries are made on the AggInfo object as
//necessary.
//This routine should only be called after the expression has been
//analyzed by sqlite3ResolveExprNames().
U0 sqlite3ExprAnalyzeAggregates(CNameContext *pNC, CExpr *pExpr)
{
  CWalker w;
  w.xExprCallback = &analyzeAggregate;
  w.xSelectCallback = &sqlite3WalkerDepthIncrease;
  w.xSelectCallback2 = &sqlite3WalkerDepthDecrease;
  w.walkerDepth = 0;
  w.u.pNC = pNC;
  w.pParse = 0;
  //assert( pNC->pSrcList!=0 );
  sqlite3WalkExpr(&w,pExpr);
}

//Call sqlite3ExprAnalyzeAggregates() for every expression in an
//expression list.  Return the number of errors.
//If an error is found, the analysis is cut short.
U0 sqlite3ExprAnalyzeAggList(CNameContext *pNC, CExprList *pList)
{
  CExprList_item *pItem;
  I64 i;
  if (pList) {
    for (pItem = pList->a,i = 0; i < pList->nExpr; i++,pItem++) {
      sqlite3ExprAnalyzeAggregates(pNC,pItem->pExpr);
    }
  }
}

//Allocate a single new register for use to hold some intermediate result.
I32 sqlite3GetTempReg(CParse *pParse)
{
  if (pParse->nTempReg == 0) {
    return SqI32(++pParse->nMem);
  }
  return pParse->aTempReg[--pParse->nTempReg & 0xFF];
}

//Deallocate a register, making available for reuse for some other
//purpose.
U0 sqlite3ReleaseTempReg(CParse *pParse, I32 iReg)
{
  if (iReg) {
    if (pParse->nTempReg < 8*4/4) {
      pParse->aTempReg[pParse->nTempReg++] = iReg;
    }
  }
}

//Allocate or deallocate a block of nReg consecutive registers.
I32 sqlite3GetTempRange(CParse *pParse, I32 nReg)
{
  I64 i;
  I64 n;
  if (nReg == 1) {
    return sqlite3GetTempReg(pParse);
  }
  i = pParse->iRangeReg;
  n = pParse->nRangeReg;
  if (nReg <= n) {
    pParse->iRangeReg += nReg;
    pParse->nRangeReg -= nReg;
  } else {
    i = pParse->nMem + 1;
    pParse->nMem += nReg;
  }
  return i;
}

U0 sqlite3ReleaseTempRange(CParse *pParse, I32 iReg, I32 nReg)
{
  if (nReg == 1) {
    sqlite3ReleaseTempReg(pParse,iReg);
    return;
  }
  if (nReg > pParse->nRangeReg) {
    pParse->nRangeReg = nReg;
    pParse->iRangeReg = iReg;
  }
}

//Mark all temporary registers as being unavailable for reuse.
//Always invoke this procedure after coding a subroutine or co-routine
//that might be invoked from other parts of the code, to ensure that
//the sub/co-routine does not use registers in common with the code that
//invokes the sub/co-routine.
U0 sqlite3ClearTempRegCache(CParse *pParse)
{
  pParse->nTempReg = 0;
  pParse->nRangeReg = 0;
}

//Make sure sufficient registers have been allocated so that
//iReg is a valid register number.
U0 sqlite3TouchRegister(CParse *pParse, I32 iReg)
{
  if (pParse->nMem < iReg) {
    pParse->nMem = iReg;
  }
}
;;

//whereexpr.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 exprAnalyze_ops[2]=
{
 SQTK_GE,SQTK_LE};
Csqlite3ExprIsLikeOperator_aOp sqlite3ExprIsLikeOperator_aOp[4];

//Deallocate all memory associated with a WhereOrInfo object.
U0 whereOrInfoDelete(Csqlite3 *db, CWhereOrInfo *p)
{
  sqlite3WhereClauseClear(&p->wc);
  sqlite3DbFree(db,p);
}

//Deallocate all memory associated with a WhereAndInfo object.
U0 whereAndInfoDelete(Csqlite3 *db, CWhereAndInfo *p)
{
  sqlite3WhereClauseClear(&p->wc);
  sqlite3DbFree(db,p);
}

//Add a single new WhereTerm entry to the WhereClause object pWC.
//The new WhereTerm object is constructed from Expr p and with wtFlags.
//The index in pWC->a[] of the new WhereTerm is returned on success.
//0 is returned if the new WhereTerm could not be added due to a memory
//allocation error.  The memory allocation failure will be recorded in
//the db->mallocFailed flag so that higher-level functions can detect it.
//This routine will increase the size of the pWC->a[] array as necessary.
//If the wtFlags argument includes TERM_DYNAMIC, then responsibility
//for freeing the expression p is assumed by the WhereClause object pWC.
//This is true even if this routine fails to allocate a new WhereTerm.
//WARNING:  This routine might reallocate the space used to store
//WhereTerms.  All pointers to WhereTerms should be invalidated after
//calling this routine.  Such pointers may be reinitialized by referencing
//the pWC->a[] array.
I32 whereClauseInsert(CWhereClause *pWC, CExpr *p, U16 wtFlags)
{
  CWhereTerm *pTerm;
  I64 idx;
  if (pWC->nTerm >= pWC->nSlot) {
    CWhereTerm *pOld = pWC->a;
    Csqlite3 *db = pWC->pWInfo->pParse->db;
    pWC->a = sqlite3WhereMalloc(pWC->pWInfo,sizeof(CWhereTerm)*pWC->nSlot*2);
    if (pWC->a == 0) {
      if (wtFlags & TERM_DYNAMIC) {
        sqlite3ExprDelete(db,p);
      }
      pWC->a = pOld;
      return 0;
    }
    MemCpy(pWC->a,pOld,sizeof(CWhereTerm)*pWC->nTerm);
    pWC->nSlot = pWC->nSlot*2;
  }
  pTerm = &pWC->a[idx = pWC->nTerm++];
  if ((wtFlags & TERM_VIRTUAL) == 0) {
    pWC->nBase = pWC->nTerm;
  }
  if (p && (p->flags & 524288) != 0) {
    pTerm->truthProb = sqlite3LogEst(p->iTable) - 270;
  } else {
    pTerm->truthProb = 1;
  }
  pTerm->pExpr = sqlite3ExprSkipCollateAndLikely(p);
  pTerm->wtFlags = wtFlags;
  pTerm->pWC = pWC;
  pTerm->iParent = -1;
  MemSet(&pTerm->eOperator,0,sizeof(CWhereTerm) - offset(CWhereTerm.eOperator));
  return idx;
}

//Return TRUE if the given operator is one of the operators that is
//allowed for an indexable WHERE clause term.  The allowed operators are
//"=", "<", ">", "<=", ">=", "IN", "IS", and "IS NULL"
I32 allowedOp(I32 op)
{
  I64 sq_t1;
  //assert( TK_GT>TK_EQ && TK_GT<TK_GE );
  //assert( TK_LT>TK_EQ && TK_LT<TK_GE );
  //assert( TK_LE>TK_EQ && TK_LE<TK_GE );
  //assert( TK_GE==TK_EQ+4 );
  //assert( TK_IN<TK_EQ );
  //assert( TK_IS<TK_EQ );
  //assert( TK_ISNULL<TK_EQ );
  if (op > SQTK_GE) {
    return 0;
  }
  if (op >= SQTK_EQ) {
    return 1;
  }
  if (op == SQTK_IN || op == SQTK_ISNULL || op == SQTK_IS) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Commute a comparison operator.  Expressions of the form "X op Y"
//are converted into "Y op X".
U16 exprCommute(CParse *pParse, CExpr *pExpr)
{
  if (pExpr->pLeft->op == SQTK_VECTOR || pExpr->pRight->op == SQTK_VECTOR ||
      sqlite3BinaryCompareCollSeq(pParse,pExpr->pLeft,
          pExpr->pRight) != sqlite3BinaryCompareCollSeq(pParse,pExpr->pRight,pExpr->pLeft)) {
    pExpr->flags ^= EP_Commuted;
  }
  {
    CExpr *t = pExpr->pRight;
    pExpr->pRight = pExpr->pLeft;
    pExpr->pLeft = t;
  }
  if (pExpr->op >= SQTK_GT) {
    //assert( TK_LT==TK_GT+2 );
    //assert( TK_GE==TK_LE+2 );
    //assert( TK_GT>TK_EQ );
    //assert( TK_GT<TK_LE );
    //assert( pExpr->op>=TK_GT && pExpr->op<=TK_GE );
    pExpr->op = ((pExpr->op - SQTK_GT) ^ 2) + SQTK_GT;
  }
  return 0;
}

//Translate from TK_xx operator to WO_xx bitmask.
U16 operatorMask(I32 op)
{
  I64 c;
  //assert( allowedOp(op) );
  if (op >= SQTK_EQ) {
    //assert( (WO_EQ<<(op-TK_EQ)) < 0x7fff );
    c = (WO_EQ << (op - SQTK_EQ)) & 0xFFFF;
  } else if (op == SQTK_IN) {
    c = WO_IN;
  } else if (op == SQTK_ISNULL) {
    c = WO_ISNULL;
  } else {
    //assert( op==TK_IS );
    c = WO_IS;
  }
  //assert( op!=TK_ISNULL || c==WO_ISNULL );
  //assert( op!=TK_IN || c==WO_IN );
  //assert( op!=TK_EQ || c==WO_EQ );
  //assert( op!=TK_LT || c==WO_LT );
  //assert( op!=TK_LE || c==WO_LE );
  //assert( op!=TK_GT || c==WO_GT );
  //assert( op!=TK_GE || c==WO_GE );
  //assert( op!=TK_IS || c==WO_IS );
  return c;
}

//The input is an N-byte GLOB or LIKE pattern prefix
//with the following guarantees:
//  (1)  It contains no wildcards.
//  (2)  z[N]==0
//  (3)  N>0
//  (4)  bHasSpace is true if and only if the original complete LIKE/GLOB
//       pattern contained wildcards and/or escapes.  (It is usually true,
//       therefore).  bHasSpace also means that there is at least one byte
//       of overrun space at z[N+1] that this routine may use.
//This routine checks to see if the input will be a prefix to
//any number (integer or floating-point) that SQLite might generate
//from a MEM_Int or MEM_Real, including "Inf" and "-Inf".
//Return true if the input is a possible numeric prefix and
//false if the input cannot possibly be a numeric prefix.
I32 isNumericPrefix(U8 *z, I32 N, I32 bHasSpace)
{
  I64 x;
  F64 rDummy;
  //assert( N>0 );
  if (sqlite3AtoF(z,&rDummy) > 0) {
    return 1;
  }  //Boundary is itself a number
  if (bHasSpace) {
    z[N] = '0';
    z[N + 1] = 0;
    x = sqlite3AtoF(z,&rDummy);  //Prefix like "1.0e" or "-"
    z[N] = 0;
    if (x > 0) {
      return 1;
    }
  }
  if (z[0] == '-') {
    z++;
    N--;
  }
  if (N > 0 && N <= 3 && sqlite3_strnicmp(z,"inf",N) == 0) {
    return 1;
  }
  return 0;
}

//Check to see if the given expression is a LIKE or GLOB operator that
//can be optimized using inequality constraints.  Return TRUE if it is
//so and false if not.
//In order for the operator to be optimizible, the RHS must be a string
//literal that does not begin with a wildcard.  The LHS must be a column
//that may only be NULL, a string, or a BLOB, never a number. (This means
//that virtual tables cannot participate in the LIKE optimization.)  The
//collating sequence for the column on the LHS must be appropriate for
//the operator.
I32 isLikeOrGlob(CParse *pParse, CExpr *pExpr, CExpr **ppPrefix, I32 *pisComplete, I32 *pnoCase)
{
  I64 sq_t1;
  U8 *z = 0;  //String on RHS of LIKE operator
  CExpr *pRight;
  CExpr *pLeft;  //Right and left size of LIKE operator
  CExprList *pList;  //List of operands to the LIKE operator
  I64 c;  //One character in z[]
  I64 cnt;  //Number of non-wildcard prefix characters
  I64 iLast = 0;  //Offset of the last character in the prefix
  U8 wc[4];  //Wildcard characters
  Csqlite3 *db = pParse->db;  //Database connection
  CMem *pVal = 0;
  I64 op;  //Opcode of pRight
  I64 rc;  //Result code to return

  if (!sqlite3IsLikeFunction(db,pExpr,pnoCase,wc)) {
    return 0;
  }

  //assert( ExprUseXList(pExpr) );
  pList = pExpr->x.pList;
  pLeft = pList->a[1].pExpr;

  pRight = sqlite3ExprSkipCollate(pList->a[0].pExpr);
  op = pRight->op;
  if (op == SQTK_VARIABLE && (db->flags & SQLITE_EnableQPSG) == 0) {
    CVdbe *pReprepare = pParse->pReprepare;
    I64 iCol = pRight->iColumn;
    pVal = sqlite3VdbeGetBoundValue(pReprepare,iCol,SQLITE_AFF_BLOB);
    if (pVal && sqlite3_value_type(pVal) == SQLITE_TEXT) {
      z = sqlite3_value_text(pVal);
    }
    sqlite3VdbeReprepareOnBind(pParse->pVdbe,iCol,0);
    //assert( pRight->op==TK_VARIABLE || pRight->op==TK_REGISTER );
  } else if (op == SQTK_STRING) {
    //assert( !ExprHasProperty(pRight, EP_IntValue) );
    z = pRight->u.zToken;
  }
  if (z) {
    // Count the number of prefix bytes prior to the first wildcard,
    //U+fffd character, or malformed utf-8. If the underlying database
    //has a UTF16LE encoding, then only consider ASCII characters.  Note that
    //the encoding of z[] is UTF8 - we are dealing with only UTF8 here in this
    //code, but the database engine itself might be processing content using a
    //different encoding.
    cnt = 0;
    while ((c = z[cnt]) != 0 && c != wc[0] && c != wc[1] && c != wc[2]) {
      I64 iThis = cnt;
      cnt++;
      if (c == wc[3] && z[cnt] > 0 && z[cnt] < 0x80) {
        cnt++;
      } else if (c >= 0x80) {
        U8 *z2 = z + cnt - 1;
        I64 u;
        if (c == 0xff || (u = sqlite3Utf8Read(&z2)) >= 0xfffd || u == 0x7ff || u == 0xd7ff ||
            db->enc == SQLITE_UTF16LE) {
          // (5)
          // Do not accept this character as part of the prefix because
          //  (1)  0xff is not part of any valid UTF-8 character and the
          //       0xff causes difficult when incrementing to the upper bound
          //  (2)  0xfffd is not a valid UTF-8 character and values greater
          //       start getting into the surrogate pairs in UTF16BE.
          //  (3)  When incrementing this code point to the upper bound,
          //       that would require adding an extra byte to the UTF-8
          //  (4)  Incrementing U+d7ff yields U+d800, a surrogate, which
          //       is not valid in UTF16BE.
          //  (5)  UTF16LE does not compare in sorted order.  Only
          //       UTF16BE and UTF8 have that property.
          cnt--;
          break;
        } else {
          cnt = SqI32(z2 - z);
        }
      }
      iLast = iThis;
    }

    // In UTF16BE, do not let the prefix end with U+007F, escaped or not.
    //Incrementing it for the upper bound yields a 0x80 byte, which the
    //conversion to UTF16BE merges into any preceding multi-byte character,
    //giving an upper bound that is far too large.
    if (cnt > 0 && z[cnt - 1] == 0x7f && db->enc == SQLITE_UTF16BE) {
      cnt = iLast;
      c = z[cnt];
    }

    // The optimization is possible only if either (1a) the pattern does not
    //begin with a wildcard and if (1b) the non-wildcard prefix does not end
    //with an (illegal) 0xff character, or (2) the pattern does not consist of
    //a single escape character. The (1b) condition is necessary so
    //that we can increment the prefix key to find an upper bound for the
    //range search. The (2) is because the caller assumes that the pattern
    //consists of at least one character after all escapes have been
    //removed.
    if ((cnt > 1 || (cnt > 0 && z[0] != wc[3])) && 255 != z[cnt - 1]) {
      CExpr *pPrefix;

      // A "complete" match if the pattern ends with "*" or "%"
      if (c == wc[0] && z[cnt + 1] == 0 && db->enc != SQLITE_UTF16LE) {
        sq_t1 = 1;
      } else {
        sq_t1 = 0;
      }
      *pisComplete = sq_t1;

      // Get the pattern prefix.  Remove all escapes from the prefix.
      pPrefix = sqlite3Expr(db,SQTK_STRING,z);
      if (pPrefix) {
        I64 iFrom;
        I64 iTo;
        U8 *zNew;
        //assert( !ExprHasProperty(pPrefix, EP_IntValue) );
        zNew = pPrefix->u.zToken;
        zNew[cnt] = 0;
        for (iFrom = iTo = 0; iFrom < cnt; iFrom++) {
          if (zNew[iFrom] == wc[3]) {
            iFrom++;
          }
          zNew[iTo++] = zNew[iFrom];
        }
        zNew[iTo] = 0;
        //assert( iTo>0 );

        // If the LHS is not an ordinary column with TEXT affinity, then the
        //pattern prefix boundaries (both the start and end boundaries) must
        //not look like a number or the prefix of a number.  Otherwise the
        //pattern might might match against a number, which means this
        //optimization will not work.  If either the start or end boundary
        //strings has any possibility of matching against a text rendering
        //of a MEM_Int or MEM_Real, then we must return 0.

        //Getting this right has been a persistent source of bugs in the
        //LIKE optimization.  See, for example:
        //   2018-09-10 https://sqlite.org/src/info/c94369cae9b561b1
        //   2019-05-02 https://sqlite.org/src/info/b043a54c3de54b28
        //   2019-06-10 https://sqlite.org/src/info/fd76310a5e843e07
        //   2019-06-14 https://sqlite.org/src/info/ce8717f0885af975
        //   2019-09-03 https://sqlite.org/src/info/0f0428096f17252a
        //   2026-10-28 https://sqlite.org/bugs/info/e85ab73aa1483325
        if (pLeft->op != SQTK_COLUMN || sqlite3ExprAffinity(pLeft) != SQLITE_AFF_TEXT ||
            ((pLeft->flags & (0x1000000 | 0x2000000)) == 0 && pLeft->y.pTab && 0)) {
          // Might be numeric
          I64 bHasSpace = iTo < SqI32(SqStrLen(z));
          I64 x;
          //assert( zNew[iTo]==0 );
          x = isNumericPrefix(zNew,iTo,bHasSpace);  //start boundary
          if (x == 0) {
            zNew[iTo - 1]++;
            x = isNumericPrefix(zNew,iTo,bHasSpace);  //end boundary
            zNew[iTo - 1]--;
          }
          if (x != 0) {
            sqlite3ExprDelete(db,pPrefix);
            sqlite3ValueFree(pVal);
            return 0;
          }
        }
      }
      *ppPrefix = pPrefix;

      // If the RHS pattern is a bound parameter, make arrangements to
      //reprepare the statement when that parameter is rebound
      if (op == SQTK_VARIABLE) {
        CVdbe *v = pParse->pVdbe;
        sqlite3VdbeReprepareOnBind(v,pRight->iColumn,0);
        //assert( !ExprHasProperty(pRight, EP_IntValue) );
        if (*pisComplete && pRight->u.zToken[1]) {
          // If the rhs of the LIKE expression is a variable, and the current
          //value of the variable means there is no need to invoke the LIKE
          //function, then no OP_Variable will be added to the program.
          //This causes problems for the sqlite3_bind_parameter_name()
          //API. To work around them, add a dummy OP_Variable here.
          I64 r1 = sqlite3GetTempReg(pParse);
          sqlite3ExprCodeTarget(pParse,pRight,r1);
          sqlite3VdbeChangeP3(v,sqlite3VdbeCurrentAddr(v) - 1,0);
          sqlite3ReleaseTempReg(pParse,r1);
        }
      }
    } else {
      z = 0;
    }
  }

  rc = z != 0;
  sqlite3ValueFree(pVal);
  return rc;
}

//If pExpr is one of "like", "glob", "match", or "regexp", then
//return the corresponding SQLITE_INDEX_CONSTRAINT_xxxx value.
//If not, return 0.
//pExpr is guaranteed to be a TK_FUNCTION.
I32 sqlite3ExprIsLikeOperator(CExpr *pExpr)
{
  I64 i;
  //assert( pExpr->op==TK_FUNCTION );
  //assert( !ExprHasProperty(pExpr, EP_IntValue) );
  for (i = 0; i < 4*sizeof(Csqlite3ExprIsLikeOperator_aOp)/sizeof(Csqlite3ExprIsLikeOperator_aOp); i++) {
    if (sqlite3StrICmp(pExpr->u.zToken,sqlite3ExprIsLikeOperator_aOp[i].zOp) == 0) {
      return sqlite3ExprIsLikeOperator_aOp[i].eOp;
    }
  }
  return 0;
}

//If the pBase expression originated in the ON or USING clause of
//a join, then transfer the appropriate markings over to derived.
U0 transferJoinMarkings(CExpr *pDerived, CExpr *pBase)
{
  if (pDerived && (pBase->flags & (1 | 2)) != 0) {
    pDerived->flags |= pBase->flags & (EP_OuterON | EP_InnerON);
    pDerived->w.iJoin = pBase->w.iJoin;
  }
}

//Mark term iChild as being a child of term iParent
U0 markTermAsChild(CWhereClause *pWC, I32 iChild, I32 iParent)
{
  pWC->a[iChild].iParent = iParent;
  pWC->a[iChild].truthProb = pWC->a[iParent].truthProb;
  //assert(   pWC->a[iParent].nChild <  UMXV(pWC->a[0].nChild) );
  pWC->a[iParent].nChild++;

}

//Return the N-th AND-connected subterm of pTerm.  Or if pTerm is not
//a conjunction, then return just pTerm when N==0.  If N is exceeds
//the number of available subterms, return NULL.
CWhereTerm *whereNthSubterm(CWhereTerm *pTerm, I32 N)
{
  if (pTerm->eOperator != WO_AND) {
    if (N == 0) {
      return pTerm;
    }
    return 0;
  }
  if (N < pTerm->u.pAndInfo->wc.nTerm) {
    return &pTerm->u.pAndInfo->wc.a[N];
  }
  return 0;
}

//Subterms pOne and pTwo are contained within WHERE clause pWC.  The
//two subterms are in disjunction - they are OR-ed together.
//If these two terms are both of the form:  "A op B" with the same
//A and B values but different operators and if the operators are
//compatible (if one is = and the other is <, for example) then
//add a new virtual AND term to pWC that is the combination of the
//two.
//Some examples:
//   x<y OR x=y    -->     x<=y
//   x=y OR x=y    -->     x=y
//   x<=y OR x<y   -->     x<=y
//The following is NOT generated:
//   x<y OR x>y    -->     x!=y
U0 whereCombineDisjuncts(CSrcList *pSrc, CWhereClause *pWC, CWhereTerm *pOne, CWhereTerm *pTwo)
{
  I64 eOp = pOne->eOperator | pTwo->eOperator;
  Csqlite3 *db;  //Database connection (for malloc)
  CExpr *pNew;  //New virtual expression
  I64 op;  //Operator for the combined expression
  I64 idxNew;  //Index in pWC of the next virtual term
  CExpr *pA;
  CExpr *pB;  //Expressions associated with pOne and pTwo

  if ((pOne->wtFlags | pTwo->wtFlags) & (TERM_VNULL | TERM_LIKEOPT)) {
    return;
  }
  if ((pOne->eOperator & (WO_EQ | WO_LT | WO_LE | WO_GT | WO_GE)) == 0) {
    return;
  }
  if ((pTwo->eOperator & (WO_EQ | WO_LT | WO_LE | WO_GT | WO_GE)) == 0) {
    return;
  }
  if ((eOp & (WO_EQ | WO_LT | WO_LE)) != eOp && (eOp & (WO_EQ | WO_GT | WO_GE)) != eOp) {
    return;
  }
  pA = pOne->pExpr;
  pB = pTwo->pExpr;
  //assert( pA->pLeft!=0 && pA->pRight!=0 );
  //assert( pB->pLeft!=0 && pB->pRight!=0 );
  if (sqlite3ExprCompare(0,pA->pLeft,pB->pLeft,-1)) {
    return;
  }
  if (sqlite3ExprCompare(0,pA->pRight,pB->pRight,-1)) {
    return;
  }
  if (((pA->flags & 1024) != 0) != ((pB->flags & 1024) != 0)) {
    return;
  }
  // If we reach this point, it means the two subterms can be combined
  if ((eOp & (eOp - 1)) != 0) {
    if (eOp & (WO_LT | WO_LE)) {
      eOp = WO_LE;
    } else {
      //assert( eOp & (WO_GT|WO_GE) );
      eOp = WO_GE;
    }
  }
  db = pWC->pWInfo->pParse->db;
  pNew = sqlite3ExprDup(db,pA,0);
  if (pNew == 0) {
    return;
  }
  for (op = SQTK_EQ; eOp != (WO_EQ << (op - SQTK_EQ)); op++) {
    //assert( op<TK_GE );
  }
  pNew->op = op;
  idxNew = whereClauseInsert(pWC,pNew,TERM_VIRTUAL | TERM_DYNAMIC);
  exprAnalyze(pSrc,pWC,idxNew);
}

//Analyze a term that consists of two or more OR-connected
//subterms.  So in:
//    ... WHERE  (a=5) AND (b=7 OR c=9 OR d=13) AND (d=13)
//                         ^^^^^^^^^^^^^^^^^^^^
//This routine analyzes terms such as the middle term in the above example.
//A WhereOrTerm object is computed and attached to the term under
//analysis, regardless of the outcome of the analysis.  Hence:
//    WhereTerm.wtFlags   |=  TERM_ORINFO
//    WhereTerm.u.pOrInfo  =  a dynamically allocated WhereOrTerm object
//The term being analyzed must have two or more of OR-connected subterms.
//A single subterm might be a set of AND-connected sub-subterms.
//Examples of terms under analysis:
//    (A)     t1.x=t2.y OR t1.x=t2.z OR t1.y=15 OR t1.z=t3.a+5
//    (B)     x=expr1 OR expr2=x OR x=expr3
//    (C)     t1.x=t2.y OR (t1.x=t2.z AND t1.y=15)
//    (D)     x=expr1 OR (y>11 AND y<22 AND z LIKE '*hello*')
//    (E)     (p.a=1 AND q.b=2 AND r.c=3) OR (p.x=4 AND q.y=5 AND r.z=6)
//    (F)     x>A OR (x=A AND y>=B)
//CASE 1:
//If all subterms are of the form T.C=expr for some single column of C and
//a single table T (as shown in example B above) then create a new virtual
//term that is an equivalent IN expression.  In other words, if the term
//being analyzed is:
//     x = expr1  OR  expr2 = x  OR  x = expr3
//then create a new virtual term like this:
//     x IN (expr1,expr2,expr3)
//CASE 2:
//If there are exactly two disjuncts and one side has x>A and the other side
//has x=A (for the same x and A) then add a new virtual conjunct term to the
//WHERE clause of the form "x>=A".  Example:
//     x>A OR (x=A AND y>B)    adds:    x>=A
//The added conjunct can sometimes be helpful in query planning.
//CASE 3:
//If all subterms are indexable by a single table T, then set
//    WhereTerm.eOperator              =  WO_OR
//    WhereTerm.u.pOrInfo->indexable  |=  the cursor number for table T
//A subterm is "indexable" if it is of the form
//"T.C <op> <expr>" where C is any column of table T and
//<op> is one of "=", "<", "<=", ">", ">=", "IS NULL", or "IN".
//A subterm is also indexable if it is an AND of two or more
//subsubterms at least one of which is indexable.  Indexable AND
//subterms have their eOperator set to WO_AND and they have
//u.pAndInfo set to a dynamically allocated WhereAndTerm object.
//From another point of view, "indexable" means that the subterm could
//potentially be used with an index if an appropriate index exists.
//This analysis does not consider whether or not the index exists; that
//is decided elsewhere.  This analysis only looks at whether subterms
//appropriate for indexing exist.
//All examples A through E above satisfy case 3.  But if a term
//also satisfies case 1 (such as B) we know that the optimizer will
//always prefer case 1, so in that case we pretend that case 3 is not
//satisfied.
//It might be the case that multiple tables are indexable.  For example,
//(E) above is indexable on tables P, Q, and R.
//Terms that satisfy case 3 are candidates for lookup by using
//separate indices to find rowids for each subterm and composing
//the union of all rowids using a RowSet object.  This is similar
//to "bitmap indices" in other database engines.
//OTHERWISE:
//If none of cases 1, 2, or 3 apply, then leave the eOperator set to
//zero.  This term is not useful for search.
U0 exprAnalyzeOrTerm(CSrcList *pSrc, CWhereClause *pWC, I32 idxTerm)
{
  CWhereInfo *pWInfo = pWC->pWInfo;  //WHERE clause processing context
  CParse *pParse = pWInfo->pParse;  //Parser context
  Csqlite3 *db = pParse->db;  //Database connection
  CWhereTerm *pTerm = &pWC->a[idxTerm];  //The term to be analyzed
  CExpr *pExpr = pTerm->pExpr;  //The expression of the term
  I64 i;  //Loop counters
  CWhereClause *pOrWc;  //Breakup of pTerm into subterms
  CWhereTerm *pOrTerm;  //A Sub-term within the pOrWc
  CWhereOrInfo *pOrInfo;  //Additional information associated with pTerm
  U64 chngToIN;  //Tables that might satisfy case 1
  U64 indexable;  //Tables that are indexable, satisfying case 2

  //Break the OR clause into its separate subterms.  The subterms are
  //stored in a WhereClause structure containing within the WhereOrInfo
  //object that is attached to the original OR clause term.
  //assert( (pTerm->wtFlags & (TERM_DYNAMIC|TERM_ORINFO|TERM_ANDINFO))==0 );
  //assert( pExpr->op==TK_OR );
  pTerm->u.pOrInfo = pOrInfo = sqlite3DbMallocZero(db,sizeof(CWhereOrInfo));
  if (pOrInfo == 0) {
    return;
  }
  pTerm->wtFlags |= TERM_ORINFO;
  pOrWc = &pOrInfo->wc;
  MemSet(pOrWc->aStatic,0,8*sizeof(CWhereTerm));
  sqlite3WhereClauseInit(pOrWc,pWInfo);
  sqlite3WhereSplit(pOrWc,pExpr,SQTK_OR);
  sqlite3WhereExprAnalyze(pSrc,pOrWc);
  if (db->mallocFailed) {
    return;
  }
  //assert( pOrWc->nTerm>=2 );

  //Compute the set of tables that might satisfy cases 1 or 3.
  indexable = 0xFFFFFFFFFFFFFFFF;
  chngToIN = 0xFFFFFFFFFFFFFFFF;
  for (i = pOrWc->nTerm - 1,pOrTerm = pOrWc->a; i >= 0 && indexable; i--,pOrTerm++) {
    if ((pOrTerm->eOperator & WO_SINGLE) == 0) {
      CWhereAndInfo *pAndInfo;
      //assert( (pOrTerm->wtFlags & (TERM_ANDINFO|TERM_ORINFO))==0 );
      chngToIN = 0;
      pAndInfo = sqlite3DbMallocRawNN(db,sizeof(CWhereAndInfo));
      if (pAndInfo) {
        CWhereClause *pAndWC;
        CWhereTerm *pAndTerm;
        I64 j;
        U64 b = 0;
        pOrTerm->u.pAndInfo = pAndInfo;
        pOrTerm->wtFlags |= TERM_ANDINFO;
        pOrTerm->eOperator = WO_AND;
        pOrTerm->leftCursor = -1;
        pAndWC = &pAndInfo->wc;
        MemSet(pAndWC->aStatic,0,8*sizeof(CWhereTerm));
        sqlite3WhereClauseInit(pAndWC,pWC->pWInfo);
        sqlite3WhereSplit(pAndWC,pOrTerm->pExpr,SQTK_AND);
        sqlite3WhereExprAnalyze(pSrc,pAndWC);
        pAndWC->pOuter = pWC;
        if (!db->mallocFailed) {
          for (j = 0,pAndTerm = pAndWC->a; j < pAndWC->nTerm; j++,pAndTerm++) {
            //assert( pAndTerm->pExpr );
            if (allowedOp(pAndTerm->pExpr->op) || pAndTerm->eOperator == WO_AUX) {
              b |= sqlite3WhereGetMask(&pWInfo->sMaskSet,pAndTerm->leftCursor);
            }
          }
        }
        indexable &= b;
      }
    } else if (pOrTerm->wtFlags & TERM_COPIED) {
      // Skip this term for now.  We revisit it when we process the
      //corresponding TERM_VIRTUAL term
    } else {
      b = sqlite3WhereGetMask(&pWInfo->sMaskSet,pOrTerm->leftCursor);
      if (pOrTerm->wtFlags & TERM_VIRTUAL) {
        CWhereTerm *pOther = &pOrWc->a[pOrTerm->iParent];
        b |= sqlite3WhereGetMask(&pWInfo->sMaskSet,pOther->leftCursor);
      }
      indexable &= b;
      if ((pOrTerm->eOperator & WO_EQ) == 0) {
        chngToIN = 0;
      } else {
        chngToIN &= b;
      }
    }
  }

  //Record the set of tables that satisfy case 3.  The set might be
  //empty.
  pOrInfo->indexable = indexable;
  pTerm->eOperator = WO_OR;
  pTerm->leftCursor = -1;
  if (indexable) {
    pWC->hasOr = 1;
  }

  // For a two-way OR, attempt to implementation case 2.
  if (indexable && pOrWc->nTerm == 2) {
    I64 iOne = 0;
    CWhereTerm *pOne;
    while ((pOne = whereNthSubterm(&pOrWc->a[0],iOne++)) != 0) {
      I64 iTwo = 0;
      CWhereTerm *pTwo;
      while ((pTwo = whereNthSubterm(&pOrWc->a[1],iTwo++)) != 0) {
        whereCombineDisjuncts(pSrc,pWC,pOne,pTwo);
      }
    }
  }

  //chngToIN holds a set of tables that *might* satisfy case 1.  But
  //we have to do some additional checking to see if case 1 really
  //is satisfied.

  //chngToIN will hold either 0, 1, or 2 bits.  The 0-bit case means
  //that there is no possibility of transforming the OR clause into an
  //IN operator because one or more terms in the OR clause contain
  //something other than == on a column in the single table.  The 1-bit
  //case means that every term of the OR clause is of the form
  //"table.column=expr" for some single table.  The one bit that is set
  //will correspond to the common table.  We still need to check to make
  //sure the same column is used on all terms.  The 2-bit case is when
  //the all terms are of the form "table1.column=table2.column".  It
  //might be possible to form an IN operator with either table1.column
  //or table2.column as the LHS if either is common to every term of
  //the OR clause.

  //Note that terms of the form "table.column1=table.column2" (the
  //same table on both sizes of the ==) cannot be optimized.
  if (chngToIN) {
    I64 okToChngToIN = 0;  //True if the conversion to IN is valid
    I64 iColumn = -1;  //Column index on lhs of IN operator
    I64 iCursor = -1;  //Table cursor common to all terms
    j = 0;  //Loop counter

    // Search for a table and column that appears on one side or the
    //other of the == operator in every subterm.  That table and column
    //will be recorded in iCursor and iColumn.  There might not be any
    //such table and column.  Set okToChngToIN if an appropriate table
    //and column is found but leave okToChngToIN false if not found.
    for (j = 0; j < 2 && !okToChngToIN; j++) {
      CExpr *pLeft = 0;
      pOrTerm = pOrWc->a;
      for (i = pOrWc->nTerm - 1; i >= 0; i--,pOrTerm++) {
        //assert( pOrTerm->eOperator & WO_EQ );
        pOrTerm->wtFlags &= -65;
        if (pOrTerm->leftCursor == iCursor) {
          // This is the 2-bit case and we are on the second iteration and
          //current term is from the first iteration.  So skip this term.
          //assert( j==1 );
          continue;
        }
        if ((chngToIN & sqlite3WhereGetMask(&pWInfo->sMaskSet,pOrTerm->leftCursor)) == 0) {
          // This term must be of the form t1.a==t2.b where t2 is in the
          //chngToIN set but t1 is not.  This term will be either preceded
          //or followed by an inverted copy (t2.b==t1.a).  Skip this term
          //and use its inversion.
          //assert( pOrTerm->wtFlags & (TERM_COPIED|TERM_VIRTUAL) );
          continue;
        }
        //assert( (pOrTerm->eOperator & (WO_OR|WO_AND))==0 );
        iColumn = pOrTerm->u.x.leftColumn;
        iCursor = pOrTerm->leftCursor;
        pLeft = pOrTerm->pExpr->pLeft;
        break;
      }
      if (i < 0) {
        // No candidate table+column was found.  This can only occur
        //on the second iteration
        //assert( j==1 );
        //assert( IsPowerOfTwo(chngToIN) );
        //assert( chngToIN==sqlite3WhereGetMask(&pWInfo->sMaskSet, iCursor) );
        break;
      }

      // We have found a candidate table and column.  Check to see if that
      //table and column is common to every term in the OR clause
      okToChngToIN = 1;
      for (; i >= 0 && okToChngToIN; i--,pOrTerm++) {
        //assert( pOrTerm->eOperator & WO_EQ );
        //assert( (pOrTerm->eOperator & (WO_OR|WO_AND))==0 );
        if (pOrTerm->leftCursor != iCursor) {
          pOrTerm->wtFlags &= -65;
        } else if (pOrTerm->u.x.leftColumn != iColumn || (iColumn == XN_EXPR &&
            sqlite3ExprCompare(pParse,pOrTerm->pExpr->pLeft,pLeft,-1))) {
          okToChngToIN = 0;
        } else {
          I64 affLeft;
          I64 affRight;
          // If the right-hand side is also a column, then the affinities
          //of both right and left sides must be such that no type
          //conversions are required on the right.  (Ticket #2249)
          affRight = sqlite3ExprAffinity(pOrTerm->pExpr->pRight);
          affLeft = sqlite3ExprAffinity(pOrTerm->pExpr->pLeft);
          if (affRight != 0 && affRight != affLeft) {
            okToChngToIN = 0;
          } else {
            pOrTerm->wtFlags |= TERM_OK;
          }
        }
      }
    }

    // At this point, okToChngToIN is true if original pTerm is a
    //candidate to satisfy case 1, though we are not yet certain that
    //the collating sequences are all compatible.  Try to construct a
    //new virtual term that is pTerm converted from an OR operator
    //into an IN operator.

    //During construction, verify that the collating sequences on all
    //subterms of the OR are compatible.  Omit the construction of the
    //new IN operator if there are any collating sequence mismatches.
    if (okToChngToIN) {
      CExpr *pDup;  //A transient duplicate expression
      CExprList *pList = 0;  //The RHS of the IN operator
      pLeft = 0;  //The LHS of the IN operator
      CCollSeq *pCollSeq = 0;  //Collating sequence to use
      CExpr *pNew;  //The complete IN operator

      for (i = pOrWc->nTerm - 1,pOrTerm = pOrWc->a; i >= 0; i--,pOrTerm++) {
        CExpr *pThis;
        if ((pOrTerm->wtFlags & TERM_OK) == 0) {
          continue;
        }
        //assert( pOrTerm->eOperator & WO_EQ );
        //assert( (pOrTerm->eOperator & (WO_OR|WO_AND))==0 );
        //assert( pOrTerm->leftCursor==iCursor );
        //assert( pOrTerm->u.x.leftColumn==iColumn );
        pThis = pOrTerm->pExpr;
        pDup = sqlite3ExprDup(db,pThis->pRight,0);
        pList = sqlite3ExprListAppend(pWInfo->pParse,pList,pDup);
        if (pLeft == 0) {
          pLeft = pThis->pLeft;
          pCollSeq = sqlite3ExprCompareCollSeq(pParse,pThis);
          //assert( 0==sqlite3ExprCompare(pParse,
          //                        sqlite3ExprSkipCollate(pThis->pLeft),
          //                        sqlite3ExprSkipCollate(pLeft), -1) );
        } else if (pCollSeq != sqlite3ExprCompareCollSeq(pParse,pThis)) {
          pLeft = 0;  //Collating sequence mismatch
          break;
        }
      }
      if (pLeft == 0) {
        pNew = 0;  //Collating sequence mismatch
      } else {
        pDup = sqlite3ExprDup(db,pLeft,0);
        if (sqlite3ExprCollSeq(pParse,pDup) != pCollSeq && pCollSeq != 0) {
          //assert( pCollSeq->zName!=0 );
          pDup = sqlite3ExprAddCollateString(pParse,pDup,pCollSeq->zName);
        }
        pNew = sqlite3PExpr(pParse,SQTK_IN,pDup,0);
      }
      if (pNew) {
        I64 idxNew;
        transferJoinMarkings(pNew,pExpr);
        //assert( ExprUseXList(pNew) );
        pNew->x.pList = pList;
        idxNew = whereClauseInsert(pWC,pNew,TERM_VIRTUAL | TERM_DYNAMIC);
        exprAnalyze(pSrc,pWC,idxNew);
        // pTerm = &pWC->a[idxTerm]; // would be needed if pTerm where reused
        markTermAsChild(pWC,idxNew,idxTerm);
      } else {
        sqlite3ExprListDelete(db,pList);
      }
    }
  }
}

//We already know that pExpr is a binary operator where both operands are
//column references.  This routine checks to see if pExpr is an equivalence
//relation:
//  1.  The SQLITE_Transitive optimization must be enabled
//  2.  Must be either an == or an IS operator
//  3.  Not originating in the ON clause of an OUTER JOIN
//  4.  The operator is not IS or else the query does not contain RIGHT JOIN
//  5.  The affinities of A and B must be compatible
//  6.  Both operands use the same collating sequence, and they must not
//      use explicit COLLATE clauses.
//If this routine returns TRUE, that means that the RHS can be substituted
//for the LHS anyplace else in the WHERE clause where the LHS column occurs.
//This is an optimization.  No harm comes from returning 0.  But if 1 is
//returned when it should not be, then incorrect answers might result.
I32 termIsEquivalence(CParse *pParse, CExpr *pExpr, CSrcList *pSrc)
{
  I64 aff1;
  I64 aff2;
  if (!((pParse->db->dbOptFlags & (1 << (8 - 1))) == 0)) {
    return 0;
  }  //(1)
  if (pExpr->op != SQTK_EQ && pExpr->op != SQTK_IS) {
    return 0;
  }  //(2)
  if ((pExpr->flags & (1 | 512)) != 0) {
    return 0;
  }  //(3)
  //assert( pSrc!=0 );
  if (pExpr->op == SQTK_IS && pSrc->nSrc >= 2 && (pSrc->a[0].fg.jointype & JT_LTORJ) != 0) {
    return 0;  //(4)
  }
  aff1 = sqlite3ExprAffinity(pExpr->pLeft);
  aff2 = sqlite3ExprAffinity(pExpr->pRight);
  if (aff1 != aff2 && (!(aff1 >= 67) || !(aff2 >= 67))) {
    return 0;  //(5)
  }
  if (!sqlite3ExprCollSeqMatch(pParse,pExpr->pLeft,pExpr->pRight)) {
    return 0;  //(6)
  }
  return 1;
}

//Recursively walk the expressions of a SELECT statement and generate
//a bitmask indicating which tables are used in that expression
//tree.
U64 exprSelectUsage(CWhereMaskSet *pMaskSet, CSelect *pS)
{
  U64 mask = 0;
  while (pS) {
    CSrcList *pSrc = pS->pSrc;
    mask |= sqlite3WhereExprListUsage(pMaskSet,pS->pEList);
    mask |= sqlite3WhereExprListUsage(pMaskSet,pS->pGroupBy);
    mask |= sqlite3WhereExprListUsage(pMaskSet,pS->pOrderBy);
    mask |= sqlite3WhereExprUsage(pMaskSet,pS->pWhere);
    mask |= sqlite3WhereExprUsage(pMaskSet,pS->pHaving);
    if (pSrc != 0) {
      I64 i;
      for (i = 0; i < pSrc->nSrc; i++) {
        if (pSrc->a[i].fg.isSubquery) {
          mask |= exprSelectUsage(pMaskSet,pSrc->a[i].u4.pSubq->pSelect);
        }
        if (pSrc->a[i].fg.isUsing == 0) {
          mask |= sqlite3WhereExprUsage(pMaskSet,pSrc->a[i].u3.pOn);
        }
        if (pSrc->a[i].fg.isTabFunc) {
          mask |= sqlite3WhereExprListUsage(pMaskSet,pSrc->a[i].u1.pFuncArg);
        }
      }
    }
    pS = pS->pPrior;
  }
  return mask;
}

//Expression pExpr is one operand of a comparison operator that might
//be useful for indexing.  This routine checks to see if pExpr appears
//in any index.  Return TRUE (1) if pExpr is an indexed term and return
//FALSE (0) if not.  If TRUE is returned, also set aiCurCol[0] to the cursor
//number of the table that is indexed and aiCurCol[1] to the column number
//of the column that is indexed, or XN_EXPR (-2) if an expression is being
//indexed.
//If pExpr is a TK_COLUMN column reference, then this routine always returns
//true even if that particular column is not indexed, because the column
//might be added to an automatic index later.
I32 exprMightBeIndexed2(CSrcList *pFrom, I32 *aiCurCol, CExpr *pExpr, I32 j)
{
  CIndex *pIdx;
  I64 i;
  I64 iCur;
  do {
    iCur = pFrom->a[j].iCursor;
    for (pIdx = pFrom->a[j].pSTab->pIndex; pIdx; pIdx = pIdx->pNext) {
      if (pIdx->aColExpr == 0) {
        continue;
      }
      for (i = 0; i < (pIdx->nKeyCol | 0); i++) {
        if (pIdx->aiColumn[i] != XN_EXPR) {
          continue;
        }
        //assert( pIdx->bHasExpr );
        if (sqlite3ExprCompareSkip(pExpr,pIdx->aColExpr->a[i].pExpr,iCur) == 0 &&
            !sqlite3ExprIsConstant(0,pIdx->aColExpr->a[i].pExpr)) {
          aiCurCol[0] = iCur;
          aiCurCol[1] = XN_EXPR;
          return 1;
        }
      }
    }
  } while (SqI32(++j) < pFrom->nSrc);
  return 0;
}

I32 exprMightBeIndexed(CSrcList *pFrom, I32 *aiCurCol, CExpr *pExpr, I32 op)
{
  I64 i;

  // If this expression is a vector to the left or right of a
  //inequality constraint (>, <, >= or <=), perform the processing
  //on the first element of the vector.
  //assert( TK_GT+1==TK_LE && TK_GT+2==TK_LT && TK_GT+3==TK_GE );
  //assert( TK_IS<TK_GE && TK_ISNULL<TK_GE && TK_IN<TK_GE );
  //assert( op<=TK_GE );
  if (pExpr->op == SQTK_VECTOR && (op >= SQTK_GT && op <= 58)) {
    //assert( ExprUseXList(pExpr) );
    pExpr = pExpr->x.pList->a[0].pExpr;
  }

  if (pExpr->op == SQTK_COLUMN) {
    aiCurCol[0] = pExpr->iTable;
    aiCurCol[1] = pExpr->iColumn;
    return 1;
  }

  for (i = 0; i < pFrom->nSrc; i++) {
    CIndex *pIdx;
    for (pIdx = pFrom->a[i].pSTab->pIndex; pIdx; pIdx = pIdx->pNext) {
      if (pIdx->aColExpr) {
        return exprMightBeIndexed2(pFrom,aiCurCol,pExpr,i);
      }
    }
  }
  return 0;
}

//The input to this routine is an WhereTerm structure with only the
//"pExpr" field filled in.  The job of this routine is to analyze the
//subexpression and populate all the other fields of the WhereTerm
//structure.
//If the expression is of the form "<expr> <op> X" it gets commuted
//to the standard form of "X <op> <expr>".
//If the expression is of the form "X <op> Y" where both X and Y are
//columns, then the original expression is unchanged and a new virtual
//term of the form "Y <op> X" is added to the WHERE clause and
//analyzed separately.  The original term is marked with TERM_COPIED
//and the new term is marked with TERM_DYNAMIC (because it's pExpr
//needs to be freed with the WhereClause) and TERM_VIRTUAL (because it
//is a commuted copy of a prior term.)  The original term has nChild=1
//and the copy has idxParent set to the index of the original term.
U0 exprAnalyze(CSrcList *pSrc, CWhereClause *pWC, I32 idxTerm)
{
  I64 sq_t1;
  CWhereInfo *pWInfo = pWC->pWInfo;  //WHERE clause processing context
  CWhereTerm *pTerm;  //The term to be analyzed
  CWhereMaskSet *pMaskSet;  //Set of table index masks
  CExpr *pExpr;  //The expression to be analyzed
  U64 prereqLeft;  //Prerequisites of the pExpr->pLeft
  U64 prereqAll;  //Prerequisites of pExpr
  U64 extraRight = 0;  //Extra dependencies on LEFT JOIN
  CExpr *pStr1 = 0;  //RHS of LIKE/GLOB operator
  I32 isComplete = 0;  //RHS of LIKE/GLOB ends with wildcard
  I32 noCase = 0;  //uppercase equivalent to lowercase
  I64 op;  //Top-level operator.  pExpr->op
  CParse *pParse = pWInfo->pParse;  //Parsing context
  Csqlite3 *db = pParse->db;  //Database connection
  I64 eOp2 = 0;  //op2 value for LIKE/REGEXP/GLOB
  I64 nLeft;  //Number of elements on left side vector

  if (db->mallocFailed) {
    return;
  }
  //assert( pWC->nTerm > idxTerm );
  pTerm = &pWC->a[idxTerm];

  pMaskSet = &pWInfo->sMaskSet;
  pExpr = pTerm->pExpr;
  //assert( pExpr!=0 );  //Because malloc() has not failed
  //assert( pExpr->op!=TK_AS && pExpr->op!=TK_COLLATE );
exprAnalyze_restart:
  pMaskSet->bVarSelect = 0;
  prereqLeft = sqlite3WhereExprUsage(pMaskSet,pExpr->pLeft);
  op = pExpr->op;
  if (op == SQTK_IN) {
    //assert( pExpr->pRight==0 );
    if (sqlite3ExprCheckIN(pParse,pExpr)) {
      return;
    }
    if ((pExpr->flags & 4096) != 0) {
      pTerm->prereqRight = exprSelectUsage(pMaskSet,pExpr->x.pSelect);
    } else {
      pTerm->prereqRight = sqlite3WhereExprListUsage(pMaskSet,pExpr->x.pList);
    }
    prereqAll = prereqLeft | pTerm->prereqRight;
  } else {
    pTerm->prereqRight = sqlite3WhereExprUsage(pMaskSet,pExpr->pRight);
    if (pExpr->pLeft == 0 || (pExpr->flags & (4096 | 262144)) != 0 || pExpr->x.pList != 0) {
      prereqAll = sqlite3WhereExprUsageNN(pMaskSet,pExpr);
    } else {
      prereqAll = prereqLeft | pTerm->prereqRight;
    }
  }
  if (pMaskSet->bVarSelect) {
    pTerm->wtFlags |= TERM_VARSELECT;
  }

  if ((pExpr->flags & (1 | 2)) != 0) {
    U64 x = sqlite3WhereGetMask(pMaskSet,pExpr->w.iJoin);
    if ((pExpr->flags & 1) != 0) {
      prereqAll |= x;
      extraRight = x - 1;
      // ON clause terms may not be used with an index
      //on left table of a LEFT JOIN.  Ticket #3015
    } else if ((prereqAll >> 1) >= x) {
      pExpr->flags &= 0xFFFFFFFD;
    }
  }
  pTerm->prereqAll = prereqAll;
  pTerm->leftCursor = -1;
  pTerm->iParent = -1;
  pTerm->eOperator = 0;
  if (allowedOp(op)) {
    I32 aiCurCol[2];
    CExpr *pLeft = sqlite3ExprSkipCollate(pExpr->pLeft);
    CExpr *pRight = sqlite3ExprSkipCollate(pExpr->pRight);
    I64 opMask;
    if ((pTerm->prereqRight & prereqLeft) == 0) {
      sq_t1 = WO_ALL;
    } else {
      sq_t1 = WO_EQUIV;
    }
    opMask = sq_t1;

    if (pTerm->u.x.iField > 0) {
      //assert( op==TK_IN );
      //assert( pLeft->op==TK_VECTOR );
      //assert( ExprUseXList(pLeft) );
      pLeft = pLeft->x.pList->a[pTerm->u.x.iField - 1].pExpr;
    }

    if (exprMightBeIndexed(pSrc,aiCurCol,pLeft,op)) {
      pTerm->leftCursor = aiCurCol[0];
      //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 );
      pTerm->u.x.leftColumn = aiCurCol[1];
      pTerm->eOperator = operatorMask(op) & opMask;
    }
    if (op == SQTK_IS) {
      pTerm->wtFlags |= TERM_IS;
    }
    if (pRight && exprMightBeIndexed(pSrc,aiCurCol,pRight,op) && !((pRight->flags & 32) != 0)) {
      CWhereTerm *pNew;
      CExpr *pDup;
      I64 eExtraOp = 0;  //Extra bits for pNew->eOperator
      //assert( pTerm->u.x.iField==0 );
      if (pTerm->leftCursor >= 0) {
        I64 idxNew;
        pDup = sqlite3ExprDup(db,pExpr,0);
        if (db->mallocFailed) {
          sqlite3ExprDelete(db,pDup);
          return;
        }
        idxNew = whereClauseInsert(pWC,pDup,TERM_VIRTUAL | TERM_DYNAMIC);
        if (idxNew == 0) {
          return;
        }
        pNew = &pWC->a[idxNew];
        markTermAsChild(pWC,idxNew,idxTerm);
        if (op == SQTK_IS) {
          pNew->wtFlags |= TERM_IS;
        }
        pTerm = &pWC->a[idxTerm];
        pTerm->wtFlags |= TERM_COPIED;
        //assert( pWInfo->pTabList!=0 );
        if (termIsEquivalence(pParse,pDup,pWInfo->pTabList)) {
          pTerm->eOperator |= WO_EQUIV;
          eExtraOp = WO_EQUIV;
        }
      } else {
        pDup = pExpr;
        pNew = pTerm;
      }
      pNew->wtFlags |= exprCommute(pParse,pDup);
      pNew->leftCursor = aiCurCol[0];
      //assert( (pTerm->eOperator & (WO_OR|WO_AND))==0 );
      pNew->u.x.leftColumn = aiCurCol[1];
      pNew->prereqRight = prereqLeft | extraRight;
      pNew->prereqAll = prereqAll;
      pNew->eOperator = (operatorMask(pDup->op) + eExtraOp) & opMask;
    } else if (op == SQTK_ISNULL && !((pExpr->flags & 1) != 0) &&
        0 == sqlite3ExprCanBeNull(pLeft)) {
      //assert( !ExprHasProperty(pExpr, EP_IntValue) );
      pExpr->op = SQTK_TRUEFALSE;  //See tag-20230504-1
      pExpr->u.zToken = "false";
      pExpr->flags |= 0x20000000;
      pTerm->prereqAll = 0;
      pTerm->eOperator = 0;
    }
    // If a term is the BETWEEN operator, create two new virtual terms
    //that define the range that the BETWEEN implements.  For example:
    //     a BETWEEN b AND c
    //is converted into:
    //     (a BETWEEN b AND c) AND (a>=b) AND (a<=c)
    //The two new terms are added onto the end of the WhereClause object.
    //The new terms are "dynamic" and are children of the original BETWEEN
    //term.  That means that if the BETWEEN term is coded, the children are
    //skipped.  Or, if the children are satisfied by an index, the original
    //BETWEEN term is skipped.
  } else if (pExpr->op == SQTK_BETWEEN && pWC->op == SQTK_AND) {
    CExprList *pList;
    I64 i;
    //assert( ExprUseXList(pExpr) );
    pList = pExpr->x.pList;
    //assert( pList!=0 );
    //assert( pList->nExpr==2 );
    //assert( pWC->a[idxTerm].nChild==0 );
    for (i = 0; i < 2; i++) {
      CExpr *pNewExpr;
      pNewExpr = sqlite3PExpr(pParse,exprAnalyze_ops[i],sqlite3ExprDup(db,pExpr->pLeft,0),
          sqlite3ExprDup(db,pList->a[i].pExpr,0));
      transferJoinMarkings(pNewExpr,pExpr);
      idxNew = whereClauseInsert(pWC,pNewExpr,TERM_VIRTUAL | TERM_DYNAMIC);
      exprAnalyze(pSrc,pWC,idxNew);
      pTerm = &pWC->a[idxTerm];
      markTermAsChild(pWC,idxNew,idxTerm);
    }
    // SQLITE_OMIT_BETWEEN_OPTIMIZATION
    // Analyze a term that is composed of two or more subterms connected by
    //an OR operator.
  } else if (pExpr->op == SQTK_OR && !((pExpr->flags & 512) != 0)) {
    CExpr *pAlt = sqlite3ExprSimplifiedAndOr(pExpr);
    if (pAlt != pExpr) {
      pTerm->pExpr = pExpr = sqlite3ExprSkipCollateAndLikely(pAlt);
      goto exprAnalyze_restart;
    }
    //assert( pWC->op==TK_AND );
    exprAnalyzeOrTerm(pSrc,pWC,idxTerm);
    pTerm = &pWC->a[idxTerm];
    // SQLITE_OMIT_OR_OPTIMIZATION
    // The form "x IS NOT NULL" can sometimes be evaluated more efficiently
    //as "x>NULL" if x is not an INTEGER PRIMARY KEY.  So construct a
    //virtual term of that form.
    //The virtual term must be tagged with TERM_VNULL.
  } else if (pExpr->op == SQTK_NOTNULL) {
    if (pExpr->pLeft->op == SQTK_COLUMN && pExpr->pLeft->iColumn >= 0 &&
        !((pExpr->flags & 1) != 0)) {
      pLeft = pExpr->pLeft;
      CWhereTerm *pNewTerm;

      pNewExpr = sqlite3PExpr(pParse,SQTK_GT,sqlite3ExprDup(db,pLeft,0),sqlite3ExprAlloc(db,
          SQTK_NULL,0,0));

      idxNew = whereClauseInsert(pWC,pNewExpr,TERM_VIRTUAL | TERM_DYNAMIC | TERM_VNULL);
      if (idxNew) {
        pNewTerm = &pWC->a[idxNew];
        pNewTerm->prereqRight = 0;
        pNewTerm->leftCursor = pLeft->iTable;
        pNewTerm->u.x.leftColumn = pLeft->iColumn;
        pNewTerm->eOperator = WO_GT;
        markTermAsChild(pWC,idxNew,idxTerm);
        pTerm = &pWC->a[idxTerm];
        pTerm->wtFlags |= TERM_COPIED;
        pNewTerm->prereqAll = pTerm->prereqAll;
      }
    }
    // Add constraints to reduce the search space on a LIKE or GLOB
    //operator.
    //A like pattern of the form "x LIKE 'aBc%'" is changed into constraints
    //         x>='ABC' AND x<'abd' AND x LIKE 'aBc%'
    //The last character of the prefix "abc" is incremented to form the
    //termination condition "abd".  If case is not significant (the default
    //for LIKE) then the lower-bound is made all uppercase and the upper-
    //bound is made all lowercase so that the bounds also work when comparing
    //BLOBs.
  } else if (pExpr->op == SQTK_FUNCTION && pWC->op == SQTK_AND && isLikeOrGlob(pParse,pExpr,&pStr1,
      &isComplete,&noCase)) {
    // LHS of LIKE/GLOB operator
    CExpr *pStr2;  //Copy of pStr1 - RHS of LIKE/GLOB operator
    CExpr *pNewExpr1;
    CExpr *pNewExpr2;
    I64 idxNew1;
    I64 idxNew2;
    U8 *zCollSeqName;  //Name of collating sequence
    I64 wtFlags = TERM_LIKEOPT | TERM_VIRTUAL | TERM_DYNAMIC;

    //assert( ExprUseXList(pExpr) );
    pLeft = pExpr->x.pList->a[1].pExpr;
    pStr2 = sqlite3ExprDup(db,pStr1,0);
    //assert( pStr1==0 || !ExprHasProperty(pStr1, EP_IntValue) );
    //assert( pStr2==0 || !ExprHasProperty(pStr2, EP_IntValue) );

    // Convert the lower bound to upper-case and the upper bound to
    //lower-case (upper-case is less than lower-case in ASCII) so that
    //the range constraints also work for BLOBs
    if (noCase && !pParse->db->mallocFailed) {
      I64 c;
      pTerm->wtFlags |= TERM_LIKE;
      for (i = 0; (c = pStr1->u.zToken[i]) != 0; i++) {
        pStr1->u.zToken[i] = c & ~(sqlite3CtypeMap[c] & 32);
        pStr2->u.zToken[i] = sqlite3UpperToLower[c];
      }
    }

    if (!db->mallocFailed) {
      U8 *pC;  //Last character before the first wildcard
      pC = &pStr2->u.zToken[sqlite3Strlen30(pStr2->u.zToken) - 1];
      if (noCase) {
        // The point is to increment the last character before the first
        //wildcard.  But if we increment '@', that will push it into the
        //alphabetic range where case conversions will mess up the
        //inequality.  To avoid this, make sure to also run the full
        //LIKE on all candidate expressions by clearing the isComplete flag
        if ((*pC | 0) == 'A' - 1) {
          isComplete = 0;
        }
        *pC = sqlite3UpperToLower[*pC];
      }

      // Increment the value of the last utf8 character in the prefix.
      while (*pC == 0xBF && pC > pStr2->u.zToken) {
        *pC = 0x80;
        pC--;
      }
      //assert( *pC!=0xFF );  //isLikeOrGlob() guarantees this
      (*pC)++;
    }
    if (noCase) {
      zCollSeqName = "NOCASE";
    } else {
      zCollSeqName = sqlite3StrBINARY;
    }
    pNewExpr1 = sqlite3ExprDup(db,pLeft,0);
    pNewExpr1 = sqlite3PExpr(pParse,SQTK_GE,sqlite3ExprAddCollateString(pParse,pNewExpr1,
        zCollSeqName),pStr1);
    transferJoinMarkings(pNewExpr1,pExpr);
    idxNew1 = whereClauseInsert(pWC,pNewExpr1,wtFlags);
    pNewExpr2 = sqlite3ExprDup(db,pLeft,0);
    pNewExpr2 = sqlite3PExpr(pParse,SQTK_LT,sqlite3ExprAddCollateString(pParse,pNewExpr2,
        zCollSeqName),pStr2);
    transferJoinMarkings(pNewExpr2,pExpr);
    idxNew2 = whereClauseInsert(pWC,pNewExpr2,wtFlags);
    exprAnalyze(pSrc,pWC,idxNew1);
    exprAnalyze(pSrc,pWC,idxNew2);
    pTerm = &pWC->a[idxTerm];
    if (isComplete) {
      markTermAsChild(pWC,idxNew1,idxTerm);
      markTermAsChild(pWC,idxNew2,idxTerm);
    }
  }
  // SQLITE_OMIT_LIKE_OPTIMIZATION

  // If there is a vector == or IS term - e.g. "(a, b) == (?, ?)" - create
  //new terms for each component comparison - "a = ?" and "b = ?".  The
  //new terms completely replace the original vector comparison, which is
  //no longer used.

  //This is only required if at least one side of the comparison operation
  //is not a sub-select.

  //tag-20220128a
  if ((pExpr->op == SQTK_EQ || pExpr->op == SQTK_IS) &&
      (nLeft = sqlite3ExprVectorSize(pExpr->pLeft)) > 1 &&
          sqlite3ExprVectorSize(pExpr->pRight) == nLeft &&
              ((pExpr->pLeft->flags & EP_xIsSelect) == 0 ||
                  (pExpr->pRight->flags & EP_xIsSelect) == 0) && pWC->op == SQTK_AND) {
    for (i = 0; i < nLeft; i++) {
      CExpr *pNew2;
      pLeft = sqlite3ExprForVectorField(pParse,pExpr->pLeft,i,nLeft);
      pRight = sqlite3ExprForVectorField(pParse,pExpr->pRight,i,nLeft);

      pNew2 = sqlite3PExpr(pParse,pExpr->op,pLeft,pRight);
      transferJoinMarkings(pNew2,pExpr);
      idxNew = whereClauseInsert(pWC,pNew2,TERM_DYNAMIC | TERM_SLICE);
      exprAnalyze(pSrc,pWC,idxNew);
    }
    pTerm = &pWC->a[idxTerm];
    pTerm->wtFlags |= TERM_CODED | TERM_VIRTUAL;  //Disable the original
    pTerm->eOperator = WO_ROWVAL;
    // If there is a vector IN term - e.g. "(a, b) IN (SELECT ...)" - create
    //a virtual term for each vector component. The expression object
    //used by each such virtual term is pExpr (the full vector IN(...)
    //expression). The WhereTerm.u.x.iField variable identifies the index within
    //the vector on the LHS that the virtual term represents.
    //This only works if the RHS is a simple SELECT (not a compound) that does
    //not use window functions or a LIMIT clause.
  } else if (pExpr->op == SQTK_IN && pTerm->u.x.iField == 0 && pExpr->pLeft->op == SQTK_VECTOR &&
      (pExpr->flags & 4096) != 0 && (pExpr->x.pSelect->pPrior == 0 ||
          (pExpr->x.pSelect->selFlags & SF_Values)) && pExpr->x.pSelect->pWin == 0 &&
              (pExpr->x.pSelect->selFlags & SF_MinMaxAgg) == 0 && pExpr->x.pSelect->pLimit == 0 &&
                  pWC->op == SQTK_AND && pExpr->x.pSelect->pEList->nExpr <= (1 << (1*8)) - 1) {
    // ^-- See bug 2026-06-04T10:00:49Z
    //assert( pTerm->nChild==0 );
    for (i = 0; i < sqlite3ExprVectorSize(pExpr->pLeft); i++) {
      idxNew = whereClauseInsert(pWC,pExpr,TERM_VIRTUAL | TERM_SLICE);
      pWC->a[idxNew].u.x.iField = i + 1;
      exprAnalyze(pSrc,pWC,idxNew);
      markTermAsChild(pWC,idxNew,idxTerm);
    }
  }

  // SQLITE_OMIT_VIRTUALTABLE

  // Prevent ON clause terms of a LEFT JOIN from being used to drive
  //an index for tables to the left of the join.
  pTerm = &pWC->a[idxTerm];
  pTerm->prereqRight |= extraRight;
  no_warn eOp2;
}

//This routine identifies subexpressions in the WHERE clause where
//each subexpression is separated by the AND operator or some other
//operator specified in the op parameter.  The WhereClause structure
//is filled with pointers to subexpressions.  For example:
//   WHERE  a=='hello' AND coalesce(b,11)<10 AND (c+12!=d OR c==22)
//          \________/     \_______________/     \________________/
//           slot[0]            slot[1]               slot[2]
//The original WHERE clause in pExpr is unaltered.  All this routine
//does is make slot[] entries point to substructure within pExpr.
//In the previous sentence and in the diagram, "slot[]" refers to
//the WhereClause.a[] array.  The slot[] array grows as needed to contain
//all terms of the WHERE clause.
U0 sqlite3WhereSplit(CWhereClause *pWC, CExpr *pExpr, U8 op)
{
  CExpr *pE2 = sqlite3ExprSkipCollateAndLikely(pExpr);
  pWC->op = op;
  //assert( pE2!=0 || pExpr==0 );
  if (pE2 == 0) {
    return;
  }
  if (pE2->op != op) {
    whereClauseInsert(pWC,pExpr,0);
  } else {
    sqlite3WhereSplit(pWC,pE2->pLeft,op);
    sqlite3WhereSplit(pWC,pE2->pRight,op);
  }
}

//Add either a LIMIT (if eMatchOp==SQLITE_INDEX_CONSTRAINT_LIMIT) or
//OFFSET (if eMatchOp==SQLITE_INDEX_CONSTRAINT_OFFSET) term to the
//where-clause passed as the first argument. The value for the term
//is found in register iReg.
//In the common case where the value is a simple integer
//(example: "LIMIT 5 OFFSET 10") then the expression codes as a
//TK_INTEGER so that it will be available to sqlite3_vtab_rhs_value().
//If not, then it codes as a TK_REGISTER expression.
U0 whereAddLimitExpr(CWhereClause *pWC, I32 iReg, CExpr *pExpr, I32 iCsr, I32 eMatchOp)
{
  CParse *pParse = pWC->pWInfo->pParse;
  Csqlite3 *db = pParse->db;
  CExpr *pNew;
  I32 iVal = 0;

  if (sqlite3ExprIsInteger(pExpr,&iVal,pParse,0) && iVal >= 0) {
    CExpr *pVal = sqlite3ExprInt32(db,iVal);
    if (pVal == 0) {
      return;
    }
    pNew = sqlite3PExpr(pParse,SQTK_MATCH,0,pVal);
  } else {
    pVal = sqlite3ExprAlloc(db,SQTK_REGISTER,0,0);
    if (pVal == 0) {
      return;
    }
    pVal->iTable = iReg;
    pNew = sqlite3PExpr(pParse,SQTK_MATCH,0,pVal);
  }
  if (pNew) {
    CWhereTerm *pTerm;
    I64 idx;
    idx = whereClauseInsert(pWC,pNew,TERM_DYNAMIC | TERM_VIRTUAL);
    pTerm = &pWC->a[idx];
    pTerm->leftCursor = iCsr;
    pTerm->eOperator = WO_AUX;
    pTerm->eMatchOp = eMatchOp;
  }
}

//Possibly add terms corresponding to the LIMIT and OFFSET clauses of the
//SELECT statement passed as the second argument. These terms are only
//added if:
//  1. The SELECT statement has a LIMIT clause, and
//  2. The SELECT statement is not an aggregate or DISTINCT query, and
//  3. The SELECT statement has exactly one object in its FROM clause, and
//     that object is a virtual table, and
//  4. There are no terms in the WHERE clause that will not be passed
//     to the virtual table xBestIndex method.
//  5. The ORDER BY clause, if any, will be made available to the xBestIndex
//     method.
//LIMIT and OFFSET terms are ignored by most of the planner code. They
//exist only so that they may be passed to the xBestIndex method of the
//single virtual table in the FROM clause of the SELECT.
U0 sqlite3WhereAddLimit(CWhereClause *pWC, CSelect *p)
{
  //assert( p!=0 && p->pLimit!=0 );  //1 -- checked by caller
  if (p->pGroupBy == 0 && (p->selFlags & (SF_Distinct | SF_Aggregate)) == 0 && (p->pSrc->nSrc == 1 &&
      0)) {
    // 3
    CExprList *pOrderBy = p->pOrderBy;
    I64 iCsr = p->pSrc->a[0].iCursor;
    I64 ii;

    // Check condition (4). Return early if it is not met.
    for (ii = 0; ii < pWC->nTerm; ii++) {
      if (pWC->a[ii].wtFlags & TERM_CODED) {
        // This term is a vector operation that has been decomposed into
        //other, subsequent terms.  It can be ignored. See tag-20220128a
        //assert( pWC->a[ii].wtFlags & TERM_VIRTUAL );
        //assert( pWC->a[ii].eOperator==WO_ROWVAL );
        continue;
      }
      if (pWC->a[ii].nChild) {
        // If this term has child terms, then they are also part of the
        //pWC->a[] array. So this term can be ignored, as a LIMIT clause
        //will only be added if each of the child terms passes the
        //(leftCursor==iCsr) test below.
        continue;
      }
      if (pWC->a[ii].leftCursor == iCsr && pWC->a[ii].prereqRight == 0) {
        continue;
      }

      // If this term has a parent with exactly one child, and the parent will
      //be passed through to xBestIndex, then this term can be ignored.
      if (pWC->a[ii].iParent >= 0) {
        CWhereTerm *pParent = &pWC->a[pWC->a[ii].iParent];
        if (pParent->leftCursor == iCsr && pParent->prereqRight == 0 && pParent->nChild == 1) {
          continue;
        }
      }

      // This term will not be passed through. Do not add a LIMIT clause.
      return;
    }

    // Check condition (5). Return early if it is not met.
    if (pOrderBy) {
      for (ii = 0; ii < pOrderBy->nExpr; ii++) {
        CExpr *pExpr = pOrderBy->a[ii].pExpr;
        if (pExpr->op != SQTK_COLUMN) {
          return;
        }
        if (pExpr->iTable != iCsr) {
          return;
        }
        if (pOrderBy->a[ii].fg.sortFlags & KEYINFO_ORDER_BIGNULL) {
          return;
        }
      }
    }

    // All conditions are met. Add the terms to the where-clause object.
    //assert( p->pLimit->op==TK_LIMIT );
    if (p->iOffset != 0 && (p->selFlags & SF_Compound) == 0) {
      whereAddLimitExpr(pWC,p->iOffset,p->pLimit->pRight,iCsr,SQLITE_INDEX_CONSTRAINT_OFFSET);
    }
    if (p->iOffset == 0 || (p->selFlags & SF_Compound) == 0) {
      whereAddLimitExpr(pWC,p->iLimit,p->pLimit->pLeft,iCsr,SQLITE_INDEX_CONSTRAINT_LIMIT);
    }
  }
}

//Initialize a preallocated WhereClause structure.
U0 sqlite3WhereClauseInit(CWhereClause *pWC, CWhereInfo *pWInfo)
{
  pWC->pWInfo = pWInfo;
  pWC->hasOr = 0;
  pWC->pOuter = 0;
  pWC->nTerm = 0;
  pWC->nBase = 0;
  pWC->nSlot = 8*sizeof(CWhereTerm)/sizeof(CWhereTerm);
  pWC->a = pWC->aStatic;
}

//Deallocate a WhereClause structure.  The WhereClause structure
//itself is not freed.  This routine is the inverse of
//sqlite3WhereClauseInit().
U0 sqlite3WhereClauseClear(CWhereClause *pWC)
{
  Csqlite3 *db = pWC->pWInfo->pParse->db;
  //assert( pWC->nTerm>=pWC->nBase );
  if (pWC->nTerm > 0) {
    CWhereTerm *a = pWC->a;
    CWhereTerm *aLast = &pWC->a[pWC->nTerm - 1];

    while (1) {
      //assert( a->eMatchOp==0 || a->eOperator==WO_AUX );
      if (a->wtFlags & TERM_DYNAMIC) {
        sqlite3ExprDelete(db,a->pExpr);
      }
      if (a->wtFlags & (TERM_ORINFO | TERM_ANDINFO)) {
        if (a->wtFlags & TERM_ORINFO) {
          //assert( (a->wtFlags & TERM_ANDINFO)==0 );
          whereOrInfoDelete(db,a->u.pOrInfo);
        } else {
          //assert( (a->wtFlags & TERM_ANDINFO)!=0 );
          whereAndInfoDelete(db,a->u.pAndInfo);
        }
      }
      if (a == aLast) {
        break;
      }
      a++;
    }
  }
}

//These routines walk (recursively) an expression tree and generate
//a bitmask indicating which tables are used in that expression
//tree.
//sqlite3WhereExprUsage(MaskSet, Expr) ->
//      Return a Bitmask of all tables referenced by Expr.  Expr can be
//      be NULL, in which case 0 is returned.
//sqlite3WhereExprUsageNN(MaskSet, Expr) ->
//      Same as sqlite3WhereExprUsage() except that Expr must not be
//      NULL.  The "NN" suffix on the name stands for "Not Null".
//sqlite3WhereExprListUsage(MaskSet, ExprList) ->
//      Return a Bitmask of all tables referenced by every expression
//      in the expression list ExprList.  ExprList can be NULL, in which
//      case 0 is returned.
//sqlite3WhereExprUsageFull(MaskSet, ExprList) ->
//      Internal use only.  Called only by sqlite3WhereExprUsageNN() for
//      complex expressions that require pushing register values onto
//      the stack.  Many calls to sqlite3WhereExprUsageNN() do not need
//      the more complex analysis done by this routine.  Hence, the
//      computations done by this routine are broken out into a separate
//      "no-inline" function to avoid the stack push overhead in the
//      common case where it is not needed.
U64 sqlite3WhereExprUsageFull(CWhereMaskSet *pMaskSet, CExpr *p)
{
  U64 mask;
  if (p->op == SQTK_IF_NULL_ROW) {
    mask = sqlite3WhereGetMask(pMaskSet,p->iTable);
  } else {
    mask = 0;
  }
  if (p->pLeft) {
    mask |= sqlite3WhereExprUsageNN(pMaskSet,p->pLeft);
  }
  if (p->pRight) {
    mask |= sqlite3WhereExprUsageNN(pMaskSet,p->pRight);
    //assert( p->x.pList==0 );
  } else if ((p->flags & 4096) != 0) {
    if ((p->flags & 64) != 0) {
      pMaskSet->bVarSelect = 1;
    }
    mask |= exprSelectUsage(pMaskSet,p->x.pSelect);
  } else if (p->x.pList) {
    mask |= sqlite3WhereExprListUsage(pMaskSet,p->x.pList);
  }
  if ((p->op == SQTK_FUNCTION || p->op == SQTK_AGG_FUNCTION) && (p->flags & 0x1000000) != 0) {
    //assert( p->y.pWin!=0 );
    mask |= sqlite3WhereExprListUsage(pMaskSet,p->y.pWin->pPartition);
    mask |= sqlite3WhereExprListUsage(pMaskSet,p->y.pWin->pOrderBy);
    mask |= sqlite3WhereExprUsage(pMaskSet,p->y.pWin->pFilter);
  }
  return mask;
}

U64 sqlite3WhereExprUsageNN(CWhereMaskSet *pMaskSet, CExpr *p)
{
  if (p->op == SQTK_COLUMN && !((p->flags & 32) != 0)) {
    return sqlite3WhereGetMask(pMaskSet,p->iTable);
  } else if ((p->flags & (65536 | 0x800000)) != 0) {
    //assert( p->op!=TK_IF_NULL_ROW );
    return 0;
  }
  return sqlite3WhereExprUsageFull(pMaskSet,p);
}

U64 sqlite3WhereExprUsage(CWhereMaskSet *pMaskSet, CExpr *p)
{
  if (p) {
    return sqlite3WhereExprUsageNN(pMaskSet,p);
  }
  return 0;
}

U64 sqlite3WhereExprListUsage(CWhereMaskSet *pMaskSet, CExprList *pList)
{
  I64 i;
  U64 mask = 0;
  if (pList) {
    for (i = 0; i < pList->nExpr; i++) {
      mask |= sqlite3WhereExprUsage(pMaskSet,pList->a[i].pExpr);
    }
  }
  return mask;
}

//Call exprAnalyze on all terms in a WHERE clause.
//Note that exprAnalyze() might add new virtual terms onto the
//end of the WHERE clause.  We do not want to analyze these new
//virtual terms, so start analyzing at the end and work forward
//so that the added virtual terms are never processed.
U0 sqlite3WhereExprAnalyze(CSrcList *pTabList, CWhereClause *pWC)
{
  I64 i;
  for (i = pWC->nTerm - 1; i >= 0; i--) {
    exprAnalyze(pTabList,pWC,i);
  }
}

//For table-valued-functions, transform the function arguments into
//new WHERE clause terms.
//Each function argument translates into an equality constraint against
//a HIDDEN column in the table.
U0 sqlite3WhereTabFuncArgs(CParse *pParse, CSrcItem *pItem, CWhereClause *pWC)
{
  CTable *pTab;
  I64 j;
  I64 k;
  CExprList *pArgs;
  CExpr *pColRef;
  CExpr *pTerm;
  if (pItem->fg.isTabFunc == 0) {
    return;
  }
  pTab = pItem->pSTab;
  //assert( pTab!=0 );
  if (!0) {
    sqlite3ErrorMsg(pParse,"'%s' is not a function",pItem->zName);
    return;
  }
  pArgs = pItem->u1.pFuncArg;
  if (pArgs == 0) {
    return;
  }
  for (j = k = 0; j < pArgs->nExpr; j++) {
    CExpr *pRhs;
    I64 joinType;
    while (k < pTab->nCol && (pTab->aCol[k].colFlags & COLFLAG_HIDDEN) == 0) {
      k++;
    }
    if (k >= pTab->nCol) {
      sqlite3ErrorMsg(pParse,"too many arguments on %s() - max %d",pTab->zName,j);
      return;
    }
    pColRef = sqlite3ExprAlloc(pParse->db,SQTK_COLUMN,0,0);
    if (pColRef == 0) {
      return;
    }
    pColRef->iTable = pItem->iCursor;
    pColRef->iColumn = k++;
    //assert( ExprUseYTab(pColRef) );
    pColRef->y.pTab = pTab;
    pItem->colUsed |= sqlite3ExprColUsed(pColRef);
    pRhs = sqlite3PExpr(pParse,SQTK_UPLUS,sqlite3ExprDup(pParse->db,pArgs->a[j].pExpr,0),0);
    pTerm = sqlite3PExpr(pParse,SQTK_EQ,pColRef,pRhs);
    if (pItem->fg.jointype & (JT_LEFT | JT_RIGHT)) {
      // testtag-20230227a  //testtag-20230227b
      joinType = EP_OuterON;
    } else {
      // testtag-20230227c
      joinType = EP_InnerON;
    }
    sqlite3SetJoinExpr(pTerm,pItem->iCursor,joinType);
    whereClauseInsert(pWC,pTerm,TERM_DYNAMIC);
  }
}

//Return true if the WhereLoop pLoop can be use a Bloom filter.
//tag-202607231411
I32 sqlite3WhereLoopBloomable(CWhereLoop *pLoop)
{
  if (pLoop->wsFlags & WHERE_IPK) {
    return 1;
  }
  if ((pLoop->wsFlags & 512) == 0) {
    return 0;
  }
  return sqlite3IndexBloomable(pLoop->u.btree.pIndex,pLoop->u.btree.nEq);
}
;;

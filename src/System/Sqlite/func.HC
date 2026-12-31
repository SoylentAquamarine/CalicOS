//func.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CcompareInfo globInfo;
U8 hexdigits[16]=
{
 '0','1','2','3','4','5','6','7','8','9','A','B','C','D','E','F'};
CcompareInfo likeInfoAlt;
CcompareInfo likeInfoNorm;
CFuncDef sqlite3RegisterBuiltinFunctions_aBuiltinFunc[70];
U8 *trimFunc_azOne[1]=
{
 " "};
U32 trimFunc_lenOne[1]=
{
 1};
U8 *typeofFunc_azType[5]=
{
 "integer","real","text","blob","null"};

//Return the collating function associated with a function.
CCollSeq *sqlite3GetFuncCollSeq(Csqlite3_context *context)
{
  CVdbeOp *pOp;
  //assert( context->pVdbe!=0 );
  pOp = &context->pVdbe->aOp[context->iOp - 1];
  //assert( pOp->opcode==OP_CollSeq );
  //assert( pOp->p4type==P4_COLLSEQ );
  return pOp->p4.pColl;
}

//Indicate that the accumulator load should be skipped on this
//iteration of the aggregate loop.
U0 sqlite3SkipAccumulatorLoad(Csqlite3_context *context)
{
  //assert( context->isError<=0 );
  context->isError = -1;
  context->skipFlag = 1;
}

//Implementation of the non-aggregate min() and max() functions
U0 minmaxFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 i;
  I64 mask;  //0 for min() or 0xffffffff for max()
  I64 iBest;
  CCollSeq *pColl;

  //assert( argc>1 );
  if (sqlite3_user_data(context) == 0) {
    mask = 0;
  } else {
    mask = -1;
  }
  pColl = sqlite3GetFuncCollSeq(context);
  //assert( pColl );
  //assert( mask==-1 || mask==0 );
  iBest = 0;
  if (sqlite3_value_type(argv_[0]) == SQLITE_NULL) {
    return;
  }
  for (i = 1; i < argc_; i++) {
    if (sqlite3_value_type(argv_[i]) == SQLITE_NULL) {
      return;
    }
    if ((sqlite3MemCompare(argv_[iBest],argv_[i],pColl) ^ mask) >= 0) {
      iBest = i;
    }
  }
  sqlite3_result_value(context,argv_[iBest]);
}

//Return the type of the argument.
U0 typeofFunc(Csqlite3_context *context, I32 NotUsed, CMem **argv_)
{
  I64 i = sqlite3_value_type(argv_[0]) - 1;
  //assert( i>=0 && i<ArraySize(azType) );
  //assert( SQLITE_INTEGER==1 );
  //assert( SQLITE_FLOAT==2 );
  //assert( SQLITE_TEXT==3 );
  //assert( SQLITE_BLOB==4 );
  //assert( SQLITE_NULL==5 );
  // EVIDENCE-OF: R-01470-60482 The sqlite3_value_type(V) interface returns
  //the datatype code for the initial datatype of the sqlite3_value object
  //V. The returned value is one of SQLITE_INTEGER, SQLITE_FLOAT,
  //SQLITE_TEXT, SQLITE_BLOB, or SQLITE_NULL.
  sqlite3_result_text(context,typeofFunc_azType[i],-1,SQLITE_STATIC);
  no_warn NotUsed;
}

// subtype(X)
//Return the subtype of X
U0 subtypeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  sqlite3_result_int(context,SqI32(sqlite3_value_subtype(argv_[0])));
  no_warn argc_;
}

//Implementation of the length() function
U0 lengthFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  //assert( argc==1 );
  switch (sqlite3_value_type(argv_[0])) {
    case SQLITE_BLOB:
    case SQLITE_INTEGER:
    case SQLITE_FLOAT:
    {
      sqlite3_result_int(context,sqlite3_value_bytes(argv_[0]));
      break;
    }
    case SQLITE_TEXT:
    {
      U8 *z = sqlite3_value_text(argv_[0]);
      U8 *z0;
      if (z == 0) {
        return;
      }
      z0 = z;
      while (1) {
        //exit-by-break
        //  vvvvvv----  See tag-20260418-01
        if (((z[0] - 1) & 0xFF) < 0x80 - 1) {
          z++;
        } else if (z[0] == 0) {
          break;
        } else {
          z++;
          while ((z[0] & 0xc0) == 0x80) {
            z++;
            z0++;
          }
        }
      }
      sqlite3_result_int(context,SqI32(z - z0));
      break;
    }
    default:
    {
      sqlite3_result_null(context);
      break;
    }
  }
  no_warn argc_;
}

//Implementation of the octet_length() function
U0 bytelengthFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 sq_t1;
  //assert( argc==1 );
  switch (sqlite3_value_type(argv_[0])) {
    case SQLITE_BLOB:
    {
      sqlite3_result_int(context,sqlite3_value_bytes(argv_[0]));
      break;
    }
    case SQLITE_INTEGER:
    case SQLITE_FLOAT:
    {
      I64 m;
      if (sqlite3_context_db_handle(context)->enc <= SQLITE_UTF8) {
        sq_t1 = 1;
      } else {
        sq_t1 = 2;
      }
      m = sq_t1;
      sqlite3_result_int64(context,sqlite3_value_bytes(argv_[0])*m);
      break;
    }
    case SQLITE_TEXT:
    {
      if (sqlite3_value_encoding(argv_[0]) <= SQLITE_UTF8) {
        sqlite3_result_int(context,sqlite3_value_bytes(argv_[0]));
      } else {
        sqlite3_result_int(context,sqlite3_value_bytes16(argv_[0]));
      }
      break;
    }
    default:
    {
      sqlite3_result_null(context);
      break;
    }
  }
  no_warn argc_;
}

//Implementation of the abs() function.
//IMP: R-23979-26855 The abs(X) function returns the absolute value of
//the numeric argument X.
U0 absFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  //assert( argc==1 );
  switch (sqlite3_value_type(argv_[0])) {
    case SQLITE_INTEGER:
    {
      I64 iVal = sqlite3_value_int64(argv_[0]);
      if (iVal < 0) {
        if (iVal == SMALLEST_INT64) {
          // IMP: R-31676-45509 If X is the integer -9223372036854775808
          //then abs(X) throws an integer overflow error since there is no
          //equivalent positive 64-bit two complement value.
          sqlite3_result_error(context,"integer overflow",-1);
          return;
        }
        iVal = -iVal;
      }
      sqlite3_result_int64(context,iVal);
      break;
    }
    case SQLITE_NULL:
    {
      // IMP: R-37434-19929 Abs(X) returns NULL if X is NULL.
      sqlite3_result_null(context);
      break;
    }
    default:
    {
      // Because sqlite3_value_double() returns 0.0 if the argument is not
      //something that can be converted into a number, we have:
      //IMP: R-01992-00519 Abs(X) returns 0.0 if X is a string or blob
      //that cannot be converted to a numeric value.
      F64 rVal = sqlite3_value_double(argv_[0]);
      if (SqSignBit(rVal)) {
        rVal = -rVal;
      }
      sqlite3_result_double(context,rVal);
      break;
    }
  }
  no_warn argc_;
}

//Implementation of the instr() function.
//instr(haystack,needle) finds the first occurrence of needle
//in haystack and returns the number of previous characters plus 1,
//or 0 if needle does not occur within haystack.
//If both haystack and needle are BLOBs, then the result is one more than
//the number of bytes in haystack prior to the first occurrence of needle,
//or 0 if needle never occurs in haystack.
U0 instrFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zHaystack;
  U8 *zNeedle;
  I64 nHaystack;
  I64 nNeedle;
  I64 typeHaystack;
  I64 typeNeedle;
  I64 N = 1;
  I64 isText;
  I64 firstChar;
  CMem *pC1 = 0;
  CMem *pC2 = 0;

  typeHaystack = sqlite3_value_type(argv_[0]);
  typeNeedle = sqlite3_value_type(argv_[1]);
  if (typeHaystack == SQLITE_NULL || typeNeedle == SQLITE_NULL) {
    return;
  }
  nHaystack = sqlite3_value_bytes(argv_[0]);
  nNeedle = sqlite3_value_bytes(argv_[1]);
  if (nNeedle > 0) {
    if (typeHaystack == SQLITE_BLOB && typeNeedle == SQLITE_BLOB) {
      zHaystack = sqlite3_value_blob(argv_[0]);
      zNeedle = sqlite3_value_blob(argv_[1]);
      isText = 0;
    } else if (typeHaystack != SQLITE_BLOB && typeNeedle != SQLITE_BLOB) {
      zHaystack = sqlite3_value_text(argv_[0]);
      zNeedle = sqlite3_value_text(argv_[1]);
      isText = 1;
    } else {
      pC1 = sqlite3_value_dup(argv_[0]);
      zHaystack = sqlite3_value_text(pC1);
      if (zHaystack == 0) {
        goto endInstrOOM;
      }
      nHaystack = sqlite3_value_bytes(pC1);
      pC2 = sqlite3_value_dup(argv_[1]);
      zNeedle = sqlite3_value_text(pC2);
      if (zNeedle == 0) {
        goto endInstrOOM;
      }
      nNeedle = sqlite3_value_bytes(pC2);
      isText = 1;
    }
    if (zNeedle == 0 || (nHaystack && zHaystack == 0)) {
      goto endInstrOOM;
    }
    firstChar = zNeedle[0];
    while (nNeedle <= nHaystack && (zHaystack[0] != firstChar || SqMemCmp(zHaystack,zNeedle,
        nNeedle) != 0)) {
      N++;
      do {
        nHaystack--;
        zHaystack++;
      } while (isText && (zHaystack[0] & 0xc0) == 0x80);
    }
    if (nNeedle > nHaystack) {
      N = 0;
    }
  }
  sqlite3_result_int(context,N);
endInstr:
  sqlite3_value_free(pC1);
  sqlite3_value_free(pC2);
  return;
endInstrOOM:
  sqlite3_result_error_nomem(context);
  goto endInstr;
  no_warn argc_;
}

//Implementation of the printf() (a.k.a. format()) SQL function.
U0 printfFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CPrintfArguments x;
  Csqlite3_str str;
  U8 *zFormat;
  Csqlite3 *db = sqlite3_context_db_handle(context);

  if (argc_ >= 1 && (zFormat = sqlite3_value_text(argv_[0])) != 0) {
    x.nArg = argc_ - 1;
    x.nUsed = 0;
    x.apArg = argv_ + 1;
    sqlite3StrAccumInit(&str,db,0,0,db->aLimit[SQLITE_LIMIT_LENGTH]);
    str.printfFlags = SQLITE_PRINTF_SQLFUNC;
    sqlite3_str_appendf(&str,zFormat,&x);
    sqlite3_result_str(context,&str,SQLITE_XFER);
  }
}

// Return true if any of the eight bytes in word is NUL or non-ASCII.
I32 containsNulOrNonAscii(U64 word)
{
  U64 byteOnes = 0x101010101010101;
  U64 byteHighBits = 0x8080808080808080;
  // NUL causes a borrow into a high bit; non-ASCII already has one set.
  return ((word | (word - byteOnes)) & byteHighBits) != 0;
}

//Implementation of the substr() function.
//substr(x,p1,p2)  returns p2 characters of x[] beginning with p1.
//p1 is 1-indexed.  So substr(x,1,1) returns the first character
//of x.  If x is text, then we actually count UTF-8 characters.
//If x is a blob, then we count bytes.
//If p1 is negative, then we begin abs(p1) from the end of x[].
//If p2 is negative, return the p2 characters preceding p1.
U0 substrFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *z;
  U8 *z2;
  I64 len;
  I64 p0type;
  I64 p1;
  I64 p2;

  //assert( argc==3 || argc==2 );
  p0type = sqlite3_value_type(argv_[0]);
  p1 = sqlite3_value_int64(argv_[1]);
  if (p0type == SQLITE_BLOB) {
    len = sqlite3_value_bytes(argv_[0]);
    if (len == 0) {
      // sqlite3_value_blob() returns a NULL pointer for a zero-length blob.
      //But the call to sqlite3_result_blob() below interprets a NULL pointer
      //as an SQL NULL. So set z to point to some non-NULL location here.
      z = "";
    } else {
      z = sqlite3_value_blob(argv_[0]);
      if (z == 0) {
        return;
      }
    }
    //assert( len==sqlite3_value_bytes(argv[0]) );
  } else {
    z = sqlite3_value_text(argv_[0]);
    if (z == 0) {
      return;
    }
    len = 0;
    if (p1 < 0) {
      for (z2 = z; *z2; len++) {
        {
          if (*z2++ >= 192) {
            while ((*z2 & 192) == 128) {
              z2++;
            }
          }
        }
      }
    }
  }
  if (argc_ == 3) {
    p2 = sqlite3_value_int64(argv_[2]);
    if (p2 == 0 && sqlite3_value_type(argv_[2]) == SQLITE_NULL) {
      return;
    }
  } else {
    p2 = LARGEST_INT64;
  }
  if (p1 == 0) {
    if (sqlite3_value_type(argv_[1]) == SQLITE_NULL) {
      return;
    }
  }
  if (p1 < 0) {
    p1 += len;
    if (p1 < 0) {
      if (p2 < 0) {
        p2 = 0;
      } else if (argc_ == 3) {
        p2 += p1;
      }
      p1 = 0;
    }
  } else if (p1 > 0) {
    p1--;
  } else if (p2 > 0) {
    p2--;
  }
  if (p2 < 0) {
    if (p2 < -p1) {
      p2 = p1;
    } else {
      p2 = -p2;
    }
    p1 -= p2;
  }
  //assert( p1>=0 && p2>=0 );
  if (p0type != SQLITE_BLOB) {
    if (p1 >= 8) {
      // Skip 8 characters at a time while all 8 bytes are in 0x01..0x7f
      U8 *zEnd = z + sqlite3_value_bytes(argv_[0]);
      while (p1 >= 8 && zEnd - z >= 8) {
        U64 word;
        MemCpy(&word,z,8);
        // Handle NUL and UTF-8 with the scalar loop below.
        if (containsNulOrNonAscii(word)) {
          break;
        }
        z += 8;
        p1 -= 8;
      }
    }
    for (; p1 > 0; p1--) {
      //  vvvvvv----  See tag-20260418-01
      if (((z[0] - 1) & 0xFF) < 0x80 - 1) {
        z++;
      } else if (z[0] == 0) {
        break;
      } else {
        do {
          z++;
        } while ((z[0] & 0xc0) == 0x80);
      }
    }
    for (z2 = z; p2 > 0; p2--) {
      //  vvvvvv----  See tag-20260418-01
      if (((z2[0] - 1) & 0xFF) < 0x80 - 1) {
        z2++;
      } else if (z2[0] == 0) {
        break;
      } else {
        do {
          z2++;
        } while ((z2[0] & 0xc0) == 0x80);
      }
    }
    sqlite3_result_text64(context,z,z2 - z,SQLITE_TRANSIENT,SQLITE_UTF8);
  } else {
    if (p1 >= len) {
      p1 = p2 = 0;
    } else if (p2 > len - p1) {
      p2 = len - p1;
      //assert( p2>0 );
    }
    sqlite3_result_blob64(context,&z[p1],p2,SQLITE_TRANSIENT);
  }
}

//Implementation of the round() function
U0 roundFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 n = 0;
  F64 r;
  U8 *zBuf;
  //assert( argc==1 || argc==2 );
  if (argc_ == 2) {
    if (SQLITE_NULL == sqlite3_value_type(argv_[1])) {
      return;
    }
    n = sqlite3_value_int64(argv_[1]);
    if (n > 30) {
      n = 30;
    }
    if (n < 0) {
      n = 0;
    }
  }
  if (sqlite3_value_type(argv_[0]) == SQLITE_NULL) {
    return;
  }
  r = sqlite3_value_double(argv_[0]);
  // If Y==0 and X will fit in a 64-bit int,
  //handle the rounding directly,
  //otherwise use printf.
  if (SqFLt(r,-4503599627370496.0) || SqFLt(4503599627370496.0,r)) {
    // The value has no fractional part so there is nothing to round
  } else {
    zBuf = sqlite3_mprintf("%#!.*f",SqI32(n),r);
    if (zBuf == 0) {
      sqlite3_result_error_nomem(context);
      return;
    }
    sqlite3AtoF(zBuf,&r);
    sqlite3_free(zBuf);
  }
  sqlite3_result_double(context,r);
}

//Allocate nByte bytes of space using sqlite3Malloc(). If the
//allocation fails, call sqlite3_result_error_nomem() to notify
//the database handle that malloc() has failed and return NULL.
//If nByte is larger than the maximum string or blob length, then
//raise an SQLITE_TOOBIG exception and return NULL.
U8 *contextMalloc(Csqlite3_context *context, I64 nByte)
{
  U8 *z;
  Csqlite3 *db = sqlite3_context_db_handle(context);
  //assert( nByte>0 );
  if (nByte > db->aLimit[SQLITE_LIMIT_LENGTH]) {
    sqlite3_result_error_toobig(context);
    z = 0;
  } else {
    z = sqlite3Malloc(nByte);
    if (!z) {
      sqlite3_result_error_nomem(context);
    }
  }
  return z;
}

//Implementation of the upper() and lower() SQL functions.
U0 upperFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *z1;
  U8 *z2;
  I64 i;
  I64 n;
  z2 = sqlite3_value_text(argv_[0]);
  n = sqlite3_value_bytes(argv_[0]);
  // Verify that the call to _bytes() does not invalidate the _text() pointer
  //assert( z2==(char*)sqlite3_value_text(argv[0]) );
  if (z2) {
    z1 = contextMalloc(context,n + 1);
    if (z1) {
      for (i = 0; i < n; i++) {
        z1[i] = z2[i] & ~(sqlite3CtypeMap[z2[i]] & 32);
      }
      sqlite3_result_text(context,z1,n,&sqlite3_free);
    }
  }
  no_warn argc_;
}

U0 lowerFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *z1;
  U8 *z2;
  I64 i;
  I64 n;
  z2 = sqlite3_value_text(argv_[0]);
  n = sqlite3_value_bytes(argv_[0]);
  // Verify that the call to _bytes() does not invalidate the _text() pointer
  //assert( z2==(char*)sqlite3_value_text(argv[0]) );
  if (z2) {
    z1 = contextMalloc(context,n + 1);
    if (z1) {
      for (i = 0; i < n; i++) {
        z1[i] = sqlite3UpperToLower[z2[i]];
      }
      sqlite3_result_text(context,z1,n,&sqlite3_free);
    }
  }
  no_warn argc_;
}

//Implementation of random().  Return a random integer.
U0 randomFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  I64 r;
  sqlite3_randomness(8,&r);
  if (r < 0) {
    // We need to prevent a random number of 0x8000000000000000
    //(or -9223372036854775808) since when you do abs() of that
    //number of you get the same value back again.  To do this
    //in a way that is testable, mask the sign bit off of negative
    //values, resulting in a positive value.  Then take the
    //2s complement of that positive value.  The end result can
    //therefore be no less than -9223372036854775807.
    r = -(r & LARGEST_INT64);
  }
  sqlite3_result_int64(context,r);
  no_warn NotUsed,NotUsed2;
}

//Implementation of randomblob(N).  Return a random blob
//that is N bytes long.
U0 randomBlob(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 n;
  U8 *p;
  //assert( argc==1 );
  n = sqlite3_value_int64(argv_[0]);
  if (n < 1) {
    n = 1;
  }
  p = contextMalloc(context,n);
  if (p) {
    sqlite3_randomness(SqI32(n),p);
    sqlite3_result_blob(context,p,SqI32(n),&sqlite3_free);
  }
  no_warn argc_;
}

//Implementation of the last_insert_rowid() SQL function.  The return
//value is the same as the sqlite3_last_insert_rowid() API function.
U0 last_insert_rowid(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  Csqlite3 *db = sqlite3_context_db_handle(context);
  // IMP: R-51513-12026 The last_insert_rowid() SQL function is a
  //wrapper around the sqlite3_last_insert_rowid() C/C++ interface
  //function.
  sqlite3_result_int64(context,sqlite3_last_insert_rowid(db));
  no_warn NotUsed,NotUsed2;
}

//Implementation of the changes() SQL function.
//IMP: R-32760-32347 The changes() SQL function is a wrapper
//around the sqlite3_changes64() C/C++ function and hence follows the
//same rules for counting changes.
U0 changes(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  Csqlite3 *db = sqlite3_context_db_handle(context);
  sqlite3_result_int64(context,sqlite3_changes64(db));
  no_warn NotUsed,NotUsed2;
}

//Implementation of the total_changes() SQL function.  The return value is
//the same as the sqlite3_total_changes64() API function.
U0 total_changes(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  Csqlite3 *db = sqlite3_context_db_handle(context);
  // IMP: R-11217-42568 This function is a wrapper around the
  //sqlite3_total_changes64() C/C++ interface.
  sqlite3_result_int64(context,sqlite3_total_changes64(db));
  no_warn NotUsed,NotUsed2;
}

//Compare two UTF-8 strings for equality where the first string is
//a GLOB or LIKE expression.  Return values:
//   SQLITE_MATCH:            Match
//   SQLITE_NOMATCH:          No match
//   SQLITE_NOWILDCARDMATCH:  No match in spite of having * or % wildcards.
//Globbing rules:
//     '*'       Matches any sequence of zero or more characters.
//     '?'       Matches exactly one character.
//    [...]      Matches one character from the enclosed list of
//               characters.
//    [^...]     Matches one character not in the enclosed list.
//With the [...] and [^...] matching, a ']' character can be included
//in the list by making it the first character after '[' or '^'.  A
//range of characters can be specified using '-'.  Example:
//"[a-z]" matches any single lower-case letter.  To match a '-', make
//it the last character in the list.
//Like matching rules:
//     '%'       Matches any sequence of zero or more characters
//*     '_'       Matches any one character
//     Ec        Where E is the "esc" character and c is any other
//               character, including '%', '_', and esc, match exactly c.
//The comments within this routine usually assume glob matching.
//This routine is usually quick, but can be N**2 in the worst case.
I32 patternCompare(U8 *zPattern, U8 *zString, CcompareInfo *pInfo, U32 matchOther)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 c;
  I64 c2;  //Next pattern and input string chars
  I64 matchOne = pInfo->matchOne;  //"?" or "_"
  I64 matchAll = pInfo->matchAll;  //"*" or "%"
  I64 noCase = pInfo->noCase;  //True if uppercase==lowercase
  U8 *zEscaped = 0;  //One past the last escaped input char

  while (TRUE) {
    if (zPattern[0] < 128) {
      sq_t1 = *zPattern++;
    } else {
      sq_t1 = sqlite3Utf8Read(&zPattern);
    }
    if (!((c = sq_t1) != 0)) {
      break;
    }
    if (c == matchAll) {
      // Match "*"
      // Skip over multiple "*" characters in the pattern.  If there
      //are also "?" characters, skip those as well, but consume a
      //single character of the input string for each "?" skipped
      while (TRUE) {
        if (zPattern[0] < 128) {
          sq_t2 = *zPattern++;
        } else {
          sq_t2 = sqlite3Utf8Read(&zPattern);
        }
        if (!((c = sq_t2) == matchAll || (c == matchOne && matchOne != 0))) {
          break;
        }
        if (c == matchOne && sqlite3Utf8Read(&zString) == 0) {
          return SQLITE_NOWILDCARDMATCH;
        }
      }
      if (c == 0) {
        return SQLITE_MATCH;  //"*" at the end of the pattern matches
      } else if (c == matchOther) {
        if (pInfo->matchSet == 0) {
          c = sqlite3Utf8Read(&zPattern);
          if (c == 0) {
            return SQLITE_NOWILDCARDMATCH;
          }
        } else {
          // "[...]" immediately follows the "*".  We have to do a slow
          //recursive search in this case, but it is an unusual case.
          //assert( matchOther<0x80 );  //'[' is a single-byte character
          while (*zString) {
            I64 bMatch = patternCompare(&zPattern[-1],zString,pInfo,matchOther);
            if (bMatch != SQLITE_NOMATCH) {
              return bMatch;
            }
            {
              if (*zString++ >= 192) {
                while ((*zString & 192) == 128) {
                  zString++;
                }
              }
            }
          }
          return SQLITE_NOWILDCARDMATCH;
        }
      }

      // At this point variable c contains the first character of the
      //pattern string past the "*".  Search in the input string for the
      //first matching character and recursively continue the match from
      //that point.

      //For a case-insensitive search, set variable cx to be the same as
      //c but in the other case and search the input string for either
      //c or cx.
      if (c < 0x80) {
        U8 zStop[3];
        // If the next pattern character is an ordinary ASCII character,
        //then a candidate position can only match if the next input
        //character is nx or ny.  Check that inline, to avoid most of the
        //recursive calls.  nx==0 disables this check.
        I64 nx = zPattern[0];
        I64 ny = nx;
        if (nx >= 0x80 || nx == matchAll || nx == matchOne || nx == matchOther) {
          nx = 0;
        }
        if (noCase) {
          zStop[0] = c & (~(sqlite3CtypeMap[c & 0xFF] & 32) & 0xFFFFFFFF);
          zStop[1] = sqlite3UpperToLower[c & 0xFF];
          zStop[2] = 0;
          nx = nx & ~(sqlite3CtypeMap[nx] & 32);
          ny = sqlite3UpperToLower[ny];
        } else {
          zStop[0] = c;
          zStop[1] = 0;
        }
        while (1) {
          zString += SqStrCSpn(zString,zStop);
          if (zString[0] == 0) {
            break;
          }
          zString++;
          if (nx && zString[0] != nx && zString[0] != ny) {
            continue;
          }
          bMatch = patternCompare(zPattern,zString,pInfo,matchOther);
          if (bMatch != SQLITE_NOMATCH) {
            return bMatch;
          }
        }
      } else {
        while (TRUE) {
          if (zString[0] < 128) {
            sq_t3 = *zString++;
          } else {
            sq_t3 = sqlite3Utf8Read(&zString);
          }
          if (!((c2 = sq_t3) != 0)) {
            break;
          }
          if (c2 != c) {
            continue;
          }
          bMatch = patternCompare(zPattern,zString,pInfo,matchOther);
          if (bMatch != SQLITE_NOMATCH) {
            return bMatch;
          }
        }
      }
      return SQLITE_NOWILDCARDMATCH;
    }
    if (c == matchOther) {
      if (pInfo->matchSet == 0) {
        c = sqlite3Utf8Read(&zPattern);
        if (c == 0) {
          return SQLITE_NOMATCH;
        }
        zEscaped = zPattern;
      } else {
        I64 prior_c = 0;
        I64 seen = 0;
        I64 invert = 0;
        c = sqlite3Utf8Read(&zString);
        if (c == 0) {
          return SQLITE_NOMATCH;
        }
        c2 = sqlite3Utf8Read(&zPattern);
        if (c2 == '^') {
          invert = 1;
          c2 = sqlite3Utf8Read(&zPattern);
        }
        if (c2 == ']') {
          if (c == ']') {
            seen = 1;
          }
          c2 = sqlite3Utf8Read(&zPattern);
        }
        while (c2 && c2 != ']') {
          if (c2 == '-' && zPattern[0] != ']' && zPattern[0] != 0 && prior_c > 0) {
            c2 = sqlite3Utf8Read(&zPattern);
            if (c >= prior_c && c <= c2) {
              seen = 1;
            }
            prior_c = 0;
          } else {
            if (c == c2) {
              seen = 1;
            }
            prior_c = c2;
          }
          c2 = sqlite3Utf8Read(&zPattern);
        }
        if (c2 == 0 || (seen ^ invert) == 0) {
          return SQLITE_NOMATCH;
        }
        continue;
      }
    }
    if (zString[0] < 128) {
      c2 = *zString++;
    } else {
      c2 = sqlite3Utf8Read(&zString);
    }
    if (c == c2) {
      continue;
    }
    if (noCase && sqlite3UpperToLower[c & 0xFF] == sqlite3UpperToLower[c2 & 0xFF] && c < 0x80 &&
        c2 < 0x80) {
      continue;
    }
    if (c == matchOne && zPattern != zEscaped && c2 != 0) {
      continue;
    }
    return SQLITE_NOMATCH;
  }
  if (*zString == 0) {
    return SQLITE_MATCH;
  }
  return SQLITE_NOMATCH;
}

//The sqlite3_strglob() interface.  Return 0 on a match (like strcmp()) and
//non-zero if there is no match.
I32 sqlite3_strglob(U8 *zGlobPattern, U8 *zString)
{
  if (zString == 0) {
    return zGlobPattern != 0;
  } else if (zGlobPattern == 0) {
    return 1;
  } else {
    return patternCompare(zGlobPattern,zString,&globInfo,'[');
  }
}

//The sqlite3_strlike() interface.  Return 0 on a match and non-zero for
//a miss - like strcmp().
I32 sqlite3_strlike(U8 *zPattern, U8 *zStr, U32 esc)
{
  if (zStr == 0) {
    return zPattern != 0;
  } else if (zPattern == 0) {
    return 1;
  } else {
    return patternCompare(zPattern,zStr,&likeInfoNorm,esc);
  }
}

//Implementation of the like() SQL function.  This function implements
//the built-in LIKE operator.  The first argument to the function is the
//pattern and the second argument is the string.  So, the SQL statements:
//      A LIKE B
//is implemented as like(B,A).
//This same function (with a different compareInfo structure) computes
//the GLOB operator.
U0 likeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zA;
  U8 *zB;
  I64 escape;
  I64 nPat;
  Csqlite3 *db = sqlite3_context_db_handle(context);
  CcompareInfo *pInfo = sqlite3_user_data(context);
  CcompareInfo backupInfo;

  // Limit the length of the LIKE or GLOB pattern to avoid problems
  //of deep recursion and N*N behavior in patternCompare().
  nPat = sqlite3_value_bytes(argv_[0]);
  if (nPat > db->aLimit[SQLITE_LIMIT_LIKE_PATTERN_LENGTH]) {
    sqlite3_result_error(context,"LIKE or GLOB pattern too complex",-1);
    return;
  }
  if (argc_ == 3) {
    // The escape character string must consist of a single UTF-8 character.
    //Otherwise, return an error.
    U8 *zEsc = sqlite3_value_text(argv_[2]);
    if (zEsc == 0) {
      return;
    }
    if (sqlite3Utf8CharLen(zEsc,-1) != 1) {
      sqlite3_result_error(context,"ESCAPE expression must be a single character",-1);
      return;
    }
    escape = sqlite3Utf8Read(&zEsc);
    if (escape == pInfo->matchAll || escape == pInfo->matchOne) {
      MemCpy(&backupInfo,pInfo,sizeof(CcompareInfo));
      pInfo = &backupInfo;
      if (escape == pInfo->matchAll) {
        pInfo->matchAll = 0;
      }
      if (escape == pInfo->matchOne) {
        pInfo->matchOne = 0;
      }
    }
  } else {
    escape = pInfo->matchSet;
  }
  zB = sqlite3_value_text(argv_[0]);
  zA = sqlite3_value_text(argv_[1]);
  if (zA && zB) {
    sqlite3_result_int(context,patternCompare(zB,zA,pInfo,escape) == SQLITE_MATCH);
  }
}

//Implementation of the NULLIF(x,y) function.  The result is the first
//argument if the arguments are different.  The result is NULL if the
//arguments are equal to each other.
U0 nullifFunc(Csqlite3_context *context, I32 NotUsed, CMem **argv_)
{
  CCollSeq *pColl = sqlite3GetFuncCollSeq(context);
  if (sqlite3MemCompare(argv_[0],argv_[1],pColl) != 0) {
    sqlite3_result_value(context,argv_[0]);
  }
  no_warn NotUsed;
}

//Implementation of the sqlite_version() function.  The result is the version
//of the SQLite library that is running.
U0 versionFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  // IMP: R-48699-48617 This function is an SQL wrapper around the
  //sqlite3_libversion() C-interface.
  sqlite3_result_text(context,sqlite3_libversion(),-1,SQLITE_STATIC);
  no_warn NotUsed,NotUsed2;
}

//Implementation of the sqlite_source_id() function. The result is a string
//that identifies the particular version of the source code used to build
//SQLite.
U0 sourceidFunc(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  // IMP: R-24470-31136 This function is an SQL wrapper around the
  //sqlite3_sourceid() C interface.
  sqlite3_result_text(context,sqlite3_sourceid(),-1,SQLITE_STATIC);
  no_warn NotUsed,NotUsed2;
}

//Implementation of the sqlite_log() function.  This is a wrapper around
//sqlite3_log().  The return value is NULL.  The function exists purely for
//its side-effects.
U0 errlogFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  sqlite3_log(sqlite3_value_int(argv_[0]),"%s",sqlite3_value_text(argv_[1]));
  no_warn context,argc_;
}

//Append to pStr text that is the SQL literal representation of the
//value contained in pValue.
U0 sqlite3QuoteValue(Csqlite3_str *pStr, CMem *pValue, I32 bEscape)
{
  U8 *sq_t1;
  // As currently implemented, the string must be initially empty.
  //we might relax this requirement in the future, but that will
  //require enhancements to the implementation.
  //assert( pStr!=0 && pStr->nChar==0 );

  switch (sqlite3_value_type(pValue)) {
    case SQLITE_FLOAT:
    {
      //    ,---  Show infinity as 9.0e+999
      //   |
      //   | ,--- 17 precision guarantees round-trip
      //   v v
      sqlite3_str_appendf(pStr,"%!0.17g",sqlite3_value_double(pValue));
      break;
    }
    case SQLITE_INTEGER:
    {
      sqlite3_str_appendf(pStr,"%lld",sqlite3_value_int64(pValue));
      break;
    }
    case SQLITE_BLOB:
    {
      U8 *zBlob = sqlite3_value_blob(pValue);
      I64 nBlob = sqlite3_value_bytes(pValue);
      //assert( zBlob==sqlite3_value_blob(pValue) );  //No encoding change
      sqlite3StrAccumEnlarge(pStr,nBlob*2 + 4);
      if (pStr->accError == 0) {
        U8 *zText = pStr->zText;
        I64 i;
        for (i = 0; i < nBlob; i++) {
          zText[i*2 + 2] = hexdigits[(zBlob[i] >> 4) & 0x0F];
          zText[i*2 + 3] = hexdigits[zBlob[i] & 0x0F];
        }
        zText[nBlob*2 + 2] = '\'';
        zText[nBlob*2 + 3] = '\0';
        zText[0] = 'X';
        zText[1] = '\'';
        pStr->nChar = nBlob*2 + 3;
      }
      break;
    }
    case SQLITE_TEXT:
    {
      U8 *zArg = sqlite3_value_text(pValue);
      if (bEscape) {
        sq_t1 = "%#Q";
      } else {
        sq_t1 = "%Q";
      }
      sqlite3_str_appendf(pStr,sq_t1,zArg);
      break;
    }
    default:
    {
      //assert( sqlite3_value_type(pValue)==SQLITE_NULL );
      sqlite3_str_append(pStr,"NULL",4);
      break;
    }
  }
}

//Return true if z[] begins with N hexadecimal digits, and write
//a decoding of those digits into *pVal.  Or return false if any
//one of the first N characters in z[] is not a hexadecimal digit.
I32 isNHex(U8 *z, I32 N, U32 *pVal)
{
  I64 i;
  I64 v = 0;
  for (i = 0; i < N; i++) {
    if (!(sqlite3CtypeMap[z[i]] & 8)) {
      return 0;
    }
    v = (((v << 4) & 0xFFFFFFFF) + sqlite3HexToInt(z[i])) & 0xFFFFFFFF;
  }
  *pVal = v;
  return 1;
}

//Implementation of the UNISTR() function.
//This is intended to be a work-alike of the UNISTR() function in
//PostgreSQL.  Quoting from the PG documentation (PostgreSQL 17 -
//scraped on 2025-02-22):
//   Evaluate escaped Unicode characters in the argument. Unicode
//   characters can be specified as \XXXX (4 hexadecimal digits),
//   \+XXXXXX (6 hexadecimal digits), \uXXXX (4 hexadecimal digits),
//   or \UXXXXXXXX (8 hexadecimal digits). To specify a backslash,
//   write two backslashes. All other characters are taken literally.
U0 unistrFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zOut;
  U8 *zIn;
  I64 nIn;
  I64 i;
  I64 j;
  I64 n;
  U32 v;

  //assert( argc==1 );
  zIn = sqlite3_value_text(argv_[0]);
  if (zIn == 0) {
    return;
  }
  nIn = sqlite3_value_bytes(argv_[0]);
  zOut = sqlite3_malloc64(nIn + 1);
  if (zOut == 0) {
    sqlite3_result_error_nomem(context);
    return;
  }
  i = j = 0;
  while (i < nIn) {
    U8 *z = SqStrChr(&zIn[i],'\\');
    if (z == 0) {
      n = nIn - i;
      SqMemMove(&zOut[j],&zIn[i],n);
      j += n;
      break;
    }
    n = SqI32(z - &zIn[i]);
    if (n > 0) {
      SqMemMove(&zOut[j],&zIn[i],n);
      j += n;
      i += n;
    }
    if (zIn[i + 1] == '\\') {
      i += 2;
      zOut[j++] = '\\';
    } else if (sqlite3CtypeMap[zIn[i + 1]] & 8) {
      if (!isNHex(&zIn[i + 1],4,&v)) {
        goto unistr_error;
      }
      i += 5;
      j += sqlite3AppendOneUtf8Character(&zOut[j],v);
    } else if (zIn[i + 1] == '+') {
      if (!isNHex(&zIn[i + 2],6,&v)) {
        goto unistr_error;
      }
      i += 8;
      j += sqlite3AppendOneUtf8Character(&zOut[j],v);
    } else if (zIn[i + 1] == 'u') {
      if (!isNHex(&zIn[i + 2],4,&v)) {
        goto unistr_error;
      }
      i += 6;
      j += sqlite3AppendOneUtf8Character(&zOut[j],v);
    } else if (zIn[i + 1] == 'U') {
      if (!isNHex(&zIn[i + 2],8,&v)) {
        goto unistr_error;
      }
      i += 10;
      j += sqlite3AppendOneUtf8Character(&zOut[j],v);
    } else {
      goto unistr_error;
    }
  }
  zOut[j] = 0;
  sqlite3_result_text64(context,zOut,j,&sqlite3_free,SQLITE_UTF8_ZT);
  return;

unistr_error:
  sqlite3_free(zOut);
  sqlite3_result_error(context,"invalid Unicode escape",-1);
  no_warn argc_;
  return;
}

//Implementation of the QUOTE() function.
//The quote(X) function returns the text of an SQL literal which is the
//value of its argument suitable for inclusion into an SQL statement.
//Strings are surrounded by single-quotes with escapes on interior quotes
//as needed. BLOBs are encoded as hexadecimal literals. Strings with
//embedded NUL characters cannot be represented as string literals in SQL
//and hence the returned string literal is truncated prior to the first NUL.
//If sqlite3_user_data() is non-zero, then the UNISTR_QUOTE() function is
//implemented instead.  The difference is that UNISTR_QUOTE() uses the
//UNISTR() function to escape control characters.
U0 quoteFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  Csqlite3_str str;
  Csqlite3 *db = sqlite3_context_db_handle(context);
  //assert( argc==1 );
  sqlite3StrAccumInit(&str,db,0,0,db->aLimit[SQLITE_LIMIT_LENGTH]);
  sqlite3QuoteValue(&str,argv_[0],SqI32(SqPtrInt(sqlite3_user_data(context))));
  sqlite3_result_str(context,&str,SQLITE_XFER);
  no_warn argc_;
}

//The unicode() function.  Return the integer unicode code-point value
//for the first character of the input string.
U0 unicodeFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *z = sqlite3_value_text(argv_[0]);
  if (z && z[0]) {
    sqlite3_result_int(context,SqI32(sqlite3Utf8Read(&z)));
  }
  no_warn argc_;
}

//The char() function takes zero or more arguments, each of which is
//an integer.  It constructs a string where each character of the string
//is the unicode character for the corresponding integer argument.
U0 charFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *z;
  U8 *zOut;
  I64 i;
  zOut = z = sqlite3_malloc64(argc_*4 + 1);
  if (z == 0) {
    sqlite3_result_error_nomem(context);
    return;
  }
  for (i = 0; i < argc_; i++) {
    I64 x;
    I64 c;
    x = sqlite3_value_int64(argv_[i]);
    if (x < 0 || x > 0x10ffff) {
      x = 0xfffd;
    }
    c = x & 0x1fffff;
    if (c < 0x00080) {
      *zOut++ = c & 0xFF;
    } else if (c < 0x00800) {
      *zOut++ = 0xC0 + ((c >> 6) & 0x1F);
      *zOut++ = 0x80 + (c & 0x3F);
    } else if (c < 0x10000) {
      *zOut++ = 0xE0 + ((c >> 12) & 0x0F);
      *zOut++ = 0x80 + ((c >> 6) & 0x3F);
      *zOut++ = 0x80 + (c & 0x3F);
    } else {
      *zOut++ = 0xF0 + ((c >> 18) & 0x07);
      *zOut++ = 0x80 + ((c >> 12) & 0x3F);
      *zOut++ = 0x80 + ((c >> 6) & 0x3F);
      *zOut++ = 0x80 + (c & 0x3F);
    }
  }
  *zOut = 0;
  sqlite3_result_text64(context,z,zOut - z,&sqlite3_free,SQLITE_UTF8_ZT);
}

//The hex() function.  Interpret the argument as a blob.  Return
//a hexadecimal rendering as text.
U0 hexFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 i;
  I64 n;
  U8 *pBlob;
  U8 *zHex;
  U8 *z;
  //assert( argc==1 );
  pBlob = sqlite3_value_blob(argv_[0]);
  n = sqlite3_value_bytes(argv_[0]);
  //assert( pBlob==sqlite3_value_blob(argv[0]) );  //No encoding change
  z = zHex = contextMalloc(context,n*2 + 1);
  if (zHex) {
    for (i = 0; i < n; i++,pBlob++) {
      I64 c = *pBlob;
      *z++ = hexdigits[(c >> 4) & 0xf];
      *z++ = hexdigits[c & 0xf];
    }
    *z = 0;
    sqlite3_result_text64(context,zHex,z - zHex,&sqlite3_free,SQLITE_UTF8_ZT);
  }
  no_warn argc_;
}

//Buffer zStr contains nStr bytes of utf-8 encoded text. Return 1 if zStr
//contains character ch, or 0 if it does not.
I32 strContainsChar(U8 *zStr, I32 nStr, U32 ch)
{
  I64 sq_t1;
  U8 *zEnd = &zStr[nStr];
  U8 *z = zStr;
  while (z < zEnd) {
    I64 tst;
    if (z[0] < 128) {
      sq_t1 = *z++;
    } else {
      sq_t1 = sqlite3Utf8Read(&z);
    }
    tst = sq_t1;
    if (tst == ch) {
      return 1;
    }
  }
  return 0;
}

//The unhex() function. This function may be invoked with either one or
//two arguments. In both cases the first argument is interpreted as text
//a text value containing a set of pairs of hexadecimal digits which are
//decoded and returned as a blob.
//If there is only a single argument, then it must consist only of an
//even number of hexadecimal digits. Otherwise, return NULL.
//Or, if there is a second argument, then any character that appears in
//the second argument is also allowed to appear between pairs of hexadecimal
//digits in the first argument. If any other character appears in the
//first argument, or if one of the allowed characters appears between
//two hexadecimal digits that make up a single byte, NULL is returned.
//The following expressions are all true:
//    unhex('ABCD')       IS x'ABCD'
//    unhex('AB CD')      IS NULL
//    unhex('AB CD', ' ') IS x'ABCD'
//    unhex('A BCD', ' ') IS NULL
U0 unhexFunc(Csqlite3_context *pCtx, I32 argc_, CMem **argv_)
{
  I64 sq_t1;
  U8 *zPass = "";
  I64 nPass = 0;
  U8 *zHex = sqlite3_value_text(argv_[0]);
  I64 nHex = sqlite3_value_bytes(argv_[0]);

  U8 *pBlob = 0;
  U8 *p = 0;

  //assert( argc==1 || argc==2 );
  if (argc_ == 2) {
    zPass = sqlite3_value_text(argv_[1]);
    nPass = sqlite3_value_bytes(argv_[1]);
  }
  if (!zHex || !zPass) {
    return;
  }

  p = pBlob = contextMalloc(pCtx,nHex/2 + 1);
  if (pBlob) {
    I64 c;  //Most significant digit of next byte
    I64 d;  //Least significant digit of next byte

    while ((c = *zHex) != 0x00) {
      while (!(sqlite3CtypeMap[c] & 8)) {
        I64 ch;
        if (zHex[0] < 128) {
          sq_t1 = *zHex++;
        } else {
          sq_t1 = sqlite3Utf8Read(&zHex);
        }
        ch = sq_t1;
        //assert( zHex<=zEnd );
        if (!strContainsChar(zPass,nPass,ch)) {
          goto unhex_null;
        }
        c = *zHex;
        if (c == 0x00) {
          goto unhex_done;
        }
      }
      zHex++;
      //assert( *zEnd==0x00 );
      //assert( zHex<=zEnd );
      d = *zHex++;
      if (!(sqlite3CtypeMap[d] & 8)) {
        goto unhex_null;
      }
      *p++ = (sqlite3HexToInt(c) << 4) | sqlite3HexToInt(d);
    }
  }

unhex_done:
  sqlite3_result_blob(pCtx,pBlob,SqI32(p - pBlob),&sqlite3_free);
  return;

unhex_null:
  sqlite3_free(pBlob);
  return;
}

//The zeroblob(N) function returns a zero-filled blob of size N bytes.
U0 zeroblobFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 n;
  I64 rc;
  //assert( argc==1 );
  n = sqlite3_value_int64(argv_[0]);
  if (n < 0) {
    n = 0;
  }
  rc = sqlite3_result_zeroblob64(context,n);  //IMP: R-00293-64994
  if (rc) {
    sqlite3_result_error_code(context,rc);
  }
  no_warn argc_;
}

//The replace() function.  Three arguments are all strings: call
//them A, B, and C. The result is also a string which is derived
//from A by replacing every occurrence of B with C.  The match
//must be exact.  Collating sequences are not used.
U0 replaceFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zStr;  //The input string A
  U8 *zPattern;  //The pattern string B
  U8 *zRep;  //The replacement string C
  U8 *zOut;  //The output
  I64 nStr;  //Size of zStr
  I64 nPattern;  //Size of zPattern
  I64 nRep;  //Size of zRep
  I64 nOut;  //Maximum size of zOut
  I64 loopLimit;  //Last zStr[] that might match zPattern[]
  I64 i;
  I64 j;  //Loop counters
  U32 noreg cntExpand;  //Number zOut expansions
  Csqlite3 *db = sqlite3_context_db_handle(context);

  //assert( argc==3 );
  zStr = sqlite3_value_text(argv_[0]);
  if (zStr == 0) {
    return;
  }
  nStr = sqlite3_value_bytes(argv_[0]);
  //assert( zStr==sqlite3_value_text(argv[0]) );  //No encoding change
  zPattern = sqlite3_value_text(argv_[1]);
  if (zPattern == 0) {
    //assert( sqlite3_value_type(argv[1])==SQLITE_NULL
    //            || sqlite3_context_db_handle(context)->mallocFailed );
    return;
  }
  if (zPattern[0] == 0) {
    //assert( sqlite3_value_type(argv[1])!=SQLITE_NULL );
    sqlite3_result_text(context,zStr,nStr,SQLITE_TRANSIENT);
    return;
  }
  nPattern = sqlite3_value_bytes(argv_[1]);
  //assert( zPattern==sqlite3_value_text(argv[1]) );  //No encoding change
  zRep = sqlite3_value_text(argv_[2]);
  if (zRep == 0) {
    return;
  }
  nRep = sqlite3_value_bytes(argv_[2]);
  //assert( zRep==sqlite3_value_text(argv[2]) );
  nOut = nStr + 1;
  //assert( nOut<SQLITE_MAX_LENGTH );
  zOut = contextMalloc(context,nOut);
  if (zOut == 0) {
    return;
  }
  loopLimit = nStr - nPattern;
  cntExpand = 0;
  for (i = j = 0; i <= loopLimit; i++) {
    if (zStr[i] != zPattern[0] || SqMemCmp(&zStr[i],zPattern,nPattern)) {
      zOut[j++] = zStr[i];
    } else {
      if (nRep > nPattern) {
        nOut += nRep - nPattern;
        if (nOut - 1 > db->aLimit[SQLITE_LIMIT_LENGTH]) {
          sqlite3_result_error_toobig(context);
          sqlite3_free(zOut);
          return;
        }
        cntExpand++;
        if ((cntExpand & ((cntExpand - 1) & 0xFFFFFFFF)) == 0) {
          // Grow the size of the output buffer only on substitutions
          //whose index is a power of two: 1, 2, 4, 8, 16, 32, ...
          U8 *zOld;
          zOld = zOut;
          zOut = sqlite3Realloc(zOut,SqI32(nOut) + (nOut - nStr - 1));
          if (zOut == 0) {
            sqlite3_result_error_nomem(context);
            sqlite3_free(zOld);
            return;
          }
        }
      }
      MemCpy(&zOut[j],zRep,nRep);
      j += nRep;
      i += nPattern - 1;
    }
  }
  //assert( j+nStr-i+1<=nOut );
  MemCpy(&zOut[j],&zStr[i],nStr - i);
  j += nStr - i;
  //assert( j<=nOut );
  zOut[j] = 0;
  sqlite3_result_text(context,zOut,SqI32(j),&sqlite3_free);
  no_warn argc_;
}

//Implementation of the TRIM(), LTRIM(), and RTRIM() functions.
//The userdata is 0x1 for left trim, 0x2 for right trim, 0x3 for both.
U0 trimFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zIn;  //Input string
  U8 *zCharSet;  //Set of characters to trim
  U32 noreg nIn;  //Number of bytes in input
  I64 flags;  //1: trimleft  2: trimright  3: trim
  I64 i;  //Loop counter
  U32 *aLen = 0;  //Length of each character in zCharSet
  U8 **azChar = 0;  //Individual characters in zCharSet
  I64 nChar;  //Number of characters in zCharSet

  if (sqlite3_value_type(argv_[0]) == SQLITE_NULL) {
    return;
  }
  zIn = sqlite3_value_text(argv_[0]);
  if (zIn == 0) {
    return;
  }
  nIn = sqlite3_value_bytes(argv_[0]) & 0xFFFFFFFF;
  //assert( zIn==sqlite3_value_text(argv[0]) );
  if (argc_ == 1) {
    nChar = 1;
    aLen = trimFunc_lenOne;
    azChar = trimFunc_azOne;
    zCharSet = 0;
  } else if ((zCharSet = sqlite3_value_text(argv_[1])) == 0) {
    return;
  } else {
    U8 *z;
    for (z = zCharSet,nChar = 0; *z; nChar++) {
      {
        if (*z++ >= 192) {
          while ((*z & 192) == 128) {
            z++;
          }
        }
      }
    }
    if (nChar > 0) {
      azChar = contextMalloc(context,nChar*(8 + 4));
      if (azChar == 0) {
        return;
      }
      aLen = (&azChar[nChar])(U32 *);
      for (z = zCharSet,nChar = 0; *z; nChar++) {
        azChar[nChar] = z;
        {
          if (*z++ >= 192) {
            while ((*z & 192) == 128) {
              z++;
            }
          }
        }
        aLen[nChar] = (z - azChar[nChar]) & 0xFFFFFFFF;
      }
    }
  }
  if (nChar > 0) {
    flags = SqI32(SqPtrInt(sqlite3_user_data(context)));
    if (flags & 1) {
      while (nIn > 0) {
        I64 len = 0;
        for (i = 0; i < nChar; i++) {
          len = aLen[i];
          if (len <= nIn && SqMemCmp(zIn,azChar[i],len) == 0) {
            break;
          }
        }
        if (i >= nChar) {
          break;
        }
        zIn += len;
        nIn -= len;
      }
    }
    if (flags & 2) {
      while (nIn > 0) {
        len = 0;
        for (i = 0; i < nChar; i++) {
          len = aLen[i];
          if (len <= nIn && SqMemCmp(&zIn[(nIn - len) & 0xFFFFFFFF],azChar[i],len) == 0) {
            break;
          }
        }
        if (i >= nChar) {
          break;
        }
        nIn -= len;
      }
    }
    if (zCharSet) {
      sqlite3_free(azChar);
    }
  }
  sqlite3_result_text(context,zIn,SqI32(nIn),SQLITE_TRANSIENT);
}

// The core implementation of the CONCAT(...) and CONCAT_WS(SEP,...)
//functions.
//Return a string value that is the concatenation of all non-null
//entries in argv[].  Use zSep as the separator.
U0 concatFuncCore(Csqlite3_context *context, I32 argc_, CMem **argv_, I32 nSep, U8 *zSep)
{
  I64 j;
  I64 n = 0;
  I64 i;
  I64 nNotNull = 0;  //Number of NOT NULL arguments
  I64 bNotNull = 0;  //True after at least NOT NULL argument seen
  U8 *z;
  Csqlite3 *db = sqlite3_context_db_handle(context);
  for (i = 0; i < argc_; i++) {
    if (sqlite3_value_type(argv_[i]) != SQLITE_NULL) {
      n += sqlite3_value_bytes(argv_[i]);
      nNotNull++;
    }
  }
  if (nNotNull > 1) {
    n += (nNotNull - 1)*nSep;
  }
  // Check the length before allocating, as replace() does.
  if (n > db->aLimit[SQLITE_LIMIT_LENGTH]) {
    sqlite3_result_error_toobig(context);
    return;
  }
  z = sqlite3_malloc64(n + 1);
  if (z == 0) {
    sqlite3_result_error_nomem(context);
    return;
  }
  j = 0;
  for (i = 0; i < argc_; i++) {
    if (sqlite3_value_type(argv_[i]) != SQLITE_NULL) {
      I64 k = sqlite3_value_bytes(argv_[i]);
      U8 *v = sqlite3_value_text(argv_[i]);
      if (v != 0) {
        if (bNotNull && nSep > 0) {
          MemCpy(&z[j],zSep,nSep);
          j += nSep;
        }
        MemCpy(&z[j],v,k);
        j += k;
        bNotNull = 1;
      }
    }
  }
  z[j] = 0;
  //assert( j<=n );
  sqlite3_result_text64(context,z,j,&sqlite3_free,SQLITE_UTF8_ZT);
}

//The CONCAT(...) function.  Generate a string result that is the
//concatentation of all non-null arguments.
U0 concatFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  concatFuncCore(context,argc_,argv_,0,"");
}

//The CONCAT_WS(separator, ...) function.
//Generate a string that is the concatenation of 2nd through the Nth
//argument.  Use the first argument (which must be non-NULL) as the
//separator.
U0 concatwsFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 nSep = sqlite3_value_bytes(argv_[0]);
  U8 *zSep = sqlite3_value_text(argv_[0]);
  if (zSep == 0) {
    return;
  }
  concatFuncCore(context,argc_ - 1,argv_ + 1,nSep,zSep);
}

//Do one step of the Kahan-Babushka-Neumaier summation.
//https://en.wikipedia.org/wiki/Kahan_summation_algorithm
//Variables are marked "volatile" to defeat c89 x86 floating point
//optimizations can mess up this algorithm.
U0 kahanBabuskaNeumaierStep(CSumCtx *pSum, F64 r)
{
  F64 s = pSum->rSum;
  F64 t = s + r;
  if (SqFLt(SqFAbs(r),SqFAbs(s))) {
    pSum->rErr += s - t + r;
  } else {
    pSum->rErr += r - t + s;
  }
  pSum->rSum = t;
}

//Add a (possibly large) integer to the running sum.
U0 kahanBabuskaNeumaierStepInt64(CSumCtx *pSum, I64 iVal)
{
  if (iVal <= -0x10000000000000 || iVal >= 4503599627370496) {
    I64 iBig;
    I64 iSm;
    iSm = iVal%16384;
    iBig = iVal - iSm;
    kahanBabuskaNeumaierStep(pSum,ToF64(iBig));
    kahanBabuskaNeumaierStep(pSum,ToF64(iSm));
  } else {
    kahanBabuskaNeumaierStep(pSum,ToF64(iVal));
  }
}

//Initialize the Kahan-Babaska-Neumaier sum from a 64-bit integer
U0 kahanBabuskaNeumaierInit(CSumCtx *p, I64 iVal)
{
  if (iVal <= -0x10000000000000 || iVal >= 4503599627370496) {
    I64 iSm = iVal%16384;
    p->rSum = ToF64(iVal - iSm);
    p->rErr = ToF64(iSm);
  } else {
    p->rSum = ToF64(iVal);
    p->rErr = 0.0;
  }
}

//Routines used to compute the sum, average, and total.
//The SUM() function follows the (broken) SQL standard which means
//that it returns NULL if it sums over no inputs.  TOTAL returns
//0.0 in that case.  In addition, TOTAL always returns a float where
//SUM might return an integer if it never encounters a floating point
//value.  TOTAL never fails, but SUM might throw an exception if
//it overflows an integer.
U0 sumStep(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CSumCtx *p;
  I64 type;
  //assert( argc==1 );
  p = sqlite3_aggregate_context(context,sizeof(CSumCtx));
  type = sqlite3_value_numeric_type(argv_[0]);
  if (p && type != SQLITE_NULL) {
    p->cnt++;
    if (p->approx == 0) {
      if (type != SQLITE_INTEGER) {
        kahanBabuskaNeumaierInit(p,p->iSum);
        p->approx = 1;
        kahanBabuskaNeumaierStep(p,sqlite3_value_double(argv_[0]));
      } else {
        I64 x = p->iSum;
        if (sqlite3AddInt64(&x,sqlite3_value_int64(argv_[0])) == 0) {
          p->iSum = x;
        } else {
          I64 iVal = sqlite3_value_int64(argv_[0]);
          p->ovrfl = 1;
          kahanBabuskaNeumaierInit(p,p->iSum);
          p->approx = 1;
          kahanBabuskaNeumaierStepInt64(p,iVal);
          p->iSum = p->iSum + iVal;
        }
      }
    } else if (type == SQLITE_INTEGER) {
      iVal = sqlite3_value_int64(argv_[0]);
      kahanBabuskaNeumaierStepInt64(p,iVal);
      if (p->ovrfl) {
        p->iSum = p->iSum + iVal;
      }
    } else {
      p->ovrfl = 0;
      kahanBabuskaNeumaierStep(p,sqlite3_value_double(argv_[0]));
    }
  }
  no_warn argc_;
}

//If p->ovrfl is set, then the sum so far consisted of integers only and
//overflowed an i64 at some point.  In that case p->iSum holds the exact
//value of the sum modulo 2^64, and the Kahan-Babuska-Neumaier accumulator
//holds an approximation of the true sum that is accurate to far less than
//2^63.  If the approximation shows that the true sum is once again within
//the range of an i64, then it is equal to p->iSum, so return to exact
//integer arithmetic.  This happens in window frames when an xInverse
//call removes a row after the xStep call for a new row caused a transient
//overflow.
U0 sumRecoverFromOverflow(CSumCtx *p)
{
  F64 d = (p->rSum + p->rErr - ToF64(p->iSum))/SqF(0x43F0000000000000);
  if (SqFLt(-SqF(0x3FE0000000000000),d) && SqFLt(d,SqF(0x3FE0000000000000))) {
    p->approx = 0;
    p->ovrfl = 0;
  }
}

U0 sumInverse(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CSumCtx *p;
  I64 type;
  //assert( argc==1 );
  p = sqlite3_aggregate_context(context,sizeof(CSumCtx));
  type = sqlite3_value_numeric_type(argv_[0]);
  // p is always non-NULL because sumStep() will have been called first
  //to initialize it
  if (p && type != SQLITE_NULL) {
    //assert( p->cnt>0 );
    p->cnt--;
    if (!p->approx) {
      I64 x = p->iSum;
      if (sqlite3SubInt64(&x,sqlite3_value_int64(argv_[0])) == 0) {
        p->iSum = x;
        return;
      }
      p->ovrfl = 1;
      p->approx = 1;
      kahanBabuskaNeumaierInit(p,p->iSum);
    }
    if (type == SQLITE_INTEGER) {
      I64 iVal = sqlite3_value_int64(argv_[0]);
      if (iVal != SMALLEST_INT64) {
        kahanBabuskaNeumaierStepInt64(p,-iVal);
      } else {
        kahanBabuskaNeumaierStepInt64(p,LARGEST_INT64);
        kahanBabuskaNeumaierStepInt64(p,1);
      }
      if (p->ovrfl) {
        p->iSum = p->iSum - iVal;
        sumRecoverFromOverflow(p);
      }
    } else {
      kahanBabuskaNeumaierStep(p,-sqlite3_value_double(argv_[0]));
    }
  }
  no_warn argc_;
}

U0 sumFinalize(Csqlite3_context *context)
{
  CSumCtx *p;
  p = sqlite3_aggregate_context(context,0);
  if (p && p->cnt > 0) {
    if (p->approx) {
      if (p->ovrfl) {
        sqlite3_result_error(context,"integer overflow",-1);
      } else if (!sqlite3IsOverflow(p->rErr)) {
        sqlite3_result_double(context,p->rSum + p->rErr);
      } else {
        sqlite3_result_double(context,p->rSum);
      }
    } else {
      sqlite3_result_int64(context,p->iSum);
    }
  }
}

U0 avgFinalize(Csqlite3_context *context)
{
  CSumCtx *p;
  p = sqlite3_aggregate_context(context,0);
  if (p && p->cnt > 0) {
    F64 r;
    if (p->approx) {
      r = p->rSum;
      if (!sqlite3IsOverflow(p->rErr)) {
        r += p->rErr;
      }
    } else {
      r = ToF64(p->iSum);
    }
    sqlite3_result_double(context,r/ToF64(p->cnt));
  }
}

U0 totalFinalize(Csqlite3_context *context)
{
  CSumCtx *p;
  F64 r = 0.0;
  p = sqlite3_aggregate_context(context,0);
  if (p) {
    if (p->approx) {
      r = p->rSum;
      if (!sqlite3IsOverflow(p->rErr)) {
        r += p->rErr;
      }
    } else {
      r = ToF64(p->iSum);
    }
  }
  sqlite3_result_double(context,r);
}

//Routines to implement the count() aggregate function.
U0 countStep(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CCountCtx *p;
  p = sqlite3_aggregate_context(context,sizeof(CCountCtx));
  if ((argc_ == 0 || SQLITE_NULL != sqlite3_value_type(argv_[0])) && p) {
    p->n++;
  }

}

U0 countFinalize(Csqlite3_context *context)
{
  I64 sq_t1;
  CCountCtx *p;
  p = sqlite3_aggregate_context(context,0);
  if (p) {
    sq_t1 = p->n;
  } else {
    sq_t1 = 0;
  }
  sqlite3_result_int64(context,sq_t1);
}

U0 countInverse(Csqlite3_context *ctx, I32 argc_, CMem **argv_)
{
  CCountCtx *p;
  p = sqlite3_aggregate_context(ctx,sizeof(CCountCtx));
  // p is always non-NULL since countStep() will have been called first
  if ((argc_ == 0 || SQLITE_NULL != sqlite3_value_type(argv_[0])) && p) {
    p->n--;

  }
}

//Routines to implement min() and max() aggregate functions.
U0 minmaxStep(Csqlite3_context *context, I32 NotUsed, CMem **argv_)
{
  CMem *pArg = argv_[0];
  CMem *pBest;

  pBest = sqlite3_aggregate_context(context,sizeof(CMem))(CMem *);
  if (!pBest) {
    return;
  }

  if (sqlite3_value_type(pArg) == SQLITE_NULL) {
    if (pBest->flags) {
      sqlite3SkipAccumulatorLoad(context);
    }
  } else if (pBest->flags) {
    I64 max;
    I64 cmp;
    CCollSeq *pColl = sqlite3GetFuncCollSeq(context);
    // This step function is used for both the min() and max() aggregates,
    //the only difference between the two being that the sense of the
    //comparison is inverted. For the max() aggregate, the
    //sqlite3_user_data() function returns (void *)-1. For min() it
    //returns (void *)db, where db is the sqlite3* database pointer.
    //Therefore the next statement sets variable 'max' to 1 for the max()
    //aggregate, or 0 for min().
    max = sqlite3_user_data(context) != 0;
    cmp = sqlite3MemCompare(pBest,pArg,pColl);
    if ((max && cmp < 0) || (!max && cmp > 0)) {
      sqlite3VdbeMemCopy(pBest,pArg);
    } else {
      sqlite3SkipAccumulatorLoad(context);
    }
  } else {
    pBest->db = sqlite3_context_db_handle(context);
    sqlite3VdbeMemCopy(pBest,pArg);
  }
  no_warn NotUsed;
}

U0 minMaxValueFinalize(Csqlite3_context *context, I32 bValue)
{
  CMem *pRes;
  pRes = sqlite3_aggregate_context(context,0)(CMem *);
  if (pRes) {
    if (pRes->flags) {
      sqlite3_result_value(context,pRes);
    }
    if (bValue == 0) {
      sqlite3VdbeMemRelease(pRes);
    }
  }
}

U0 minMaxValue(Csqlite3_context *context)
{
  minMaxValueFinalize(context,1);
}

U0 minMaxFinalize(Csqlite3_context *context)
{
  minMaxValueFinalize(context,0);
}

U0 groupConcatStep(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  U8 *zVal;
  CGroupConcatCtx *pGCC;
  U8 *zSep;
  I64 nVal;
  I64 nSep;
  //assert( argc==1 || argc==2 );
  if (sqlite3_value_type(argv_[0]) == SQLITE_NULL) {
    return;
  }
  pGCC = sqlite3_aggregate_context(context,sizeof(CGroupConcatCtx))(CGroupConcatCtx *);
  if (pGCC) {
    Csqlite3 *db = sqlite3_context_db_handle(context);
    I64 firstTerm = pGCC->str.mxAlloc == 0;
    pGCC->str.mxAlloc = db->aLimit[SQLITE_LIMIT_LENGTH];
    if (argc_ == 1) {
      if (!firstTerm) {
        sqlite3_str_appendchar(&pGCC->str,1,',');
      } else {
        pGCC->nFirstSepLength = 1;
      }
    } else if (!firstTerm) {
      zSep = sqlite3_value_text(argv_[1]);
      nSep = sqlite3_value_bytes(argv_[1]);
      if (zSep) {
        sqlite3_str_append(&pGCC->str,zSep,nSep);
      } else {
        nSep = 0;
      }
      if (nSep != pGCC->nFirstSepLength || pGCC->pnSepLengths != 0) {
        I32 *pnsl = pGCC->pnSepLengths;
        if (pnsl == 0) {
          // First separator length variation seen, start tracking them.
          pnsl = sqlite3_malloc64((pGCC->nAccum + 1)*4)(I32 *);
          if (pnsl != 0) {
            I64 i = 0;
            I64 nA = pGCC->nAccum - 1;
            while (i < nA) {
              pnsl[i++] = pGCC->nFirstSepLength;
            }
          }
        } else {
          pnsl = sqlite3_realloc64(pnsl,pGCC->nAccum*4)(I32 *);
        }
        if (pnsl != 0) {
          if (pGCC->nAccum > 0) {
            pnsl[pGCC->nAccum - 1] = nSep;
          }
          pGCC->pnSepLengths = pnsl;
        } else {
          sqlite3StrAccumSetError(&pGCC->str,SQLITE_NOMEM);
        }
      }
    } else {
      pGCC->nFirstSepLength = sqlite3_value_bytes(argv_[1]);
    }
    pGCC->nAccum += 1;
    zVal = sqlite3_value_text(argv_[0]);
    nVal = sqlite3_value_bytes(argv_[0]);
    if (zVal) {
      sqlite3_str_append(&pGCC->str,zVal,nVal);
    }
  }
}

U0 groupConcatInverse(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  CGroupConcatCtx *pGCC;
  //assert( argc==1 || argc==2 );  //Suppress unused parameter warning
  if (sqlite3_value_type(argv_[0]) == SQLITE_NULL) {
    return;
  }
  pGCC = sqlite3_aggregate_context(context,sizeof(CGroupConcatCtx))(CGroupConcatCtx *);
  // pGCC is always non-NULL since groupConcatStep() will have always
  //run first to initialize it
  if (pGCC) {
    I64 nVS;  //Number of characters to remove
    // Must call sqlite3_value_text() to convert the argument into text prior
    //to invoking sqlite3_value_bytes(), in case the text encoding is UTF16
    sqlite3_value_text(argv_[0]);
    nVS = sqlite3_value_bytes(argv_[0]);
    pGCC->nAccum -= 1;
    if (pGCC->pnSepLengths != 0) {
      //assert(pGCC->nAccum >= 0);
      if (pGCC->nAccum > 0) {
        nVS += *pGCC->pnSepLengths;
        SqMemMove(pGCC->pnSepLengths,pGCC->pnSepLengths + 1,(pGCC->nAccum - 1)*4);
      }
    } else {
      // If removing single accumulated string, harmlessly over-do.
      nVS += pGCC->nFirstSepLength;
    }
    if (nVS >= SqI32(pGCC->str.nChar)) {
      pGCC->str.nChar = 0;
    } else {
      pGCC->str.nChar -= nVS;
      SqMemMove(pGCC->str.zText,&pGCC->str.zText[nVS],pGCC->str.nChar);
    }
    if (pGCC->nAccum == 0) {
      pGCC->str.mxAlloc = 0;
      sqlite3_free(pGCC->pnSepLengths);
      pGCC->pnSepLengths = 0;
    }
  }
  no_warn argc_;
}

U0 groupConcatFinalize(Csqlite3_context *context)
{
  CGroupConcatCtx *pGCC = sqlite3_aggregate_context(context,0)(CGroupConcatCtx *);
  if (pGCC) {
    sqlite3_result_str(context,&pGCC->str,SQLITE_XFER);
    sqlite3_free(pGCC->pnSepLengths);
  }
}

U0 groupConcatValue(Csqlite3_context *context)
{
  CGroupConcatCtx *pGCC = sqlite3_aggregate_context(context,0)(CGroupConcatCtx *);
  if (pGCC && pGCC->nAccum > 0) {
    sqlite3_result_str(context,&pGCC->str,SQLITE_COPY);
  }
}

//This routine does per-connection function registration.  Most
//of the built-in functions above are part of the global function set.
//This routine only deals with those that are not global.
U0 sqlite3RegisterPerConnectionBuiltinFunctions(Csqlite3 *db)
{
  I64 rc = sqlite3_overload_function(db,"MATCH",2);
  //assert( rc==SQLITE_NOMEM || rc==SQLITE_OK );
  if (rc == SQLITE_NOMEM) {
    sqlite3OomFault(db);
  }
}

//Re-register the built-in LIKE functions.  The caseSensitive
//parameter determines whether or not the LIKE operator is case
//sensitive.
U0 sqlite3RegisterLikeFunctions(Csqlite3 *db, I32 caseSensitive)
{
  CFuncDef *pDef;
  CcompareInfo *pInfo;
  I64 flags;
  I64 nArg;
  if (caseSensitive) {
    pInfo = &likeInfoAlt;
    flags = SQLITE_FUNC_LIKE | SQLITE_FUNC_CASE;
  } else {
    pInfo = &likeInfoNorm;
    flags = SQLITE_FUNC_LIKE;
  }
  for (nArg = 2; nArg <= 3; nArg++) {
    sqlite3CreateFunc(db,"like",nArg,SQLITE_UTF8,pInfo,&likeFunc,0,0,0,0,0);
    pDef = sqlite3FindFunction(db,"like",nArg,SQLITE_UTF8,0);
    //assert( pDef!=0 );
    // The sqlite3CreateFunc() call above cannot fail
    //because the "like" SQL-function already exists
    pDef->funcFlags |= flags;
    pDef->funcFlags &= -0x200001;
  }
}

//pExpr points to an expression which implements a function.  If
//it is appropriate to apply the LIKE optimization to that function
//then set aWc[0] through aWc[2] to the wildcard characters and the
//escape character and then return TRUE.  If the function is not a
//LIKE-style function then return FALSE.
//The expression "a LIKE b ESCAPE c" is only considered a valid LIKE
//operator if c is a string literal that is exactly one byte in length.
//That one byte is stored in aWc[3].  aWc[3] is set to zero if there is
//no ESCAPE clause.
//*pIsNocase is set to true if uppercase and lowercase are equivalent for
//the function (default for LIKE).  If the function makes the distinction
//between uppercase and lowercase (as does GLOB) then *pIsNocase is set to
//false.
I32 sqlite3IsLikeFunction(Csqlite3 *db, CExpr *pExpr, I32 *pIsNocase, U8 *aWc)
{
  CFuncDef *pDef;
  I64 nExpr;
  //assert( pExpr!=0 );
  //assert( pExpr->op==TK_FUNCTION );
  //assert( ExprUseXList(pExpr) );
  if (!pExpr->x.pList) {
    return 0;
  }
  nExpr = pExpr->x.pList->nExpr;
  //assert( !ExprHasProperty(pExpr, EP_IntValue) );
  pDef = sqlite3FindFunction(db,pExpr->u.zToken,nExpr,SQLITE_UTF8,0);

  if (pDef == 0 || (pDef->funcFlags & SQLITE_FUNC_LIKE) == 0) {
    return 0;
  }

  // The memcpy() statement assumes that the wildcard characters are
  //the first three statements in the compareInfo structure.  The
  //asserts() that follow verify that assumption
  MemCpy(aWc,pDef->pUserData,3);
  //assert( (char*)&likeInfoAlt == (char*)&likeInfoAlt.matchAll );
  //assert( &((char*)&likeInfoAlt)[1] == (char*)&likeInfoAlt.matchOne );
  //assert( &((char*)&likeInfoAlt)[2] == (char*)&likeInfoAlt.matchSet );

  if (nExpr < 3) {
    aWc[3] = 0;
  } else {
    CExpr *pEscape = pExpr->x.pList->a[2].pExpr;
    U8 *zEscape;
    if (pEscape->op != SQTK_STRING) {
      return 0;
    }
    //assert( !ExprHasProperty(pEscape, EP_IntValue) );
    zEscape = pEscape->u.zToken;
    if (zEscape[0] == 0 || zEscape[1] != 0) {
      return 0;
    }
    if (zEscape[0] == aWc[0]) {
      return 0;
    }
    if (zEscape[0] == aWc[1]) {
      return 0;
    }
    aWc[3] = zEscape[0];
  }

  *pIsNocase = (pDef->funcFlags & SQLITE_FUNC_CASE) == 0;
  return 1;
}

//Implementation of sign(X) function.
U0 signFunc(Csqlite3_context *context, I32 argc_, CMem **argv_)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 type0;
  F64 x;
  //assert( argc==1 );
  type0 = sqlite3_value_numeric_type(argv_[0]);
  if (type0 != SQLITE_INTEGER && type0 != SQLITE_FLOAT) {
    return;
  }
  x = sqlite3_value_double(argv_[0]);
  if (SqFLt(x,0.0)) {
    sq_t2 = -1;
  } else {
    if (SqFLt(0.0,x)) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    sq_t2 = sq_t1;
  }
  sqlite3_result_int(context,sq_t2);
  no_warn argc_;
}

//All of the FuncDef structures in the aBuiltinFunc[] array above
//to the global function hash table.  This occurs at start-time (as
//a consequence of calling sqlite3_initialize()).
//After this routine runs
U0 sqlite3RegisterBuiltinFunctions()
{
  //The following array holds FuncDef structures for all of the functions
  //defined in this file.

  //The array cannot be constant since changes are made to the
  //FuncDef.pHash elements at start-time.  The elements of this array
  //are read-only after initialization is complete.

  //For peak efficiency, put the most frequently used function last.

  sqlite3WindowFunctions();
  sqlite3RegisterDateTimeFunctions();
  sqlite3RegisterJsonFunctions();
  sqlite3InsertBuiltinFuncs(sqlite3RegisterBuiltinFunctions_aBuiltinFunc,
      70*sizeof(CFuncDef)/sizeof(CFuncDef));

}
;;

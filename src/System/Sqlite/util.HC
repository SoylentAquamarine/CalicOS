//util.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U64 powerOfTen_aBase[27]=
{
 0x8000000000000000,0xA000000000000000,0xC800000000000000,0xFA00000000000000,0x9C40000000000000,
 0xC350000000000000,0xF424000000000000,0x9896800000000000,0xBEBC200000000000,0xEE6B280000000000,
 0x9502F90000000000,0xBA43B74000000000,0xE8D4A51000000000,0x9184E72A00000000,0xB5E620F480000000,
 0xE35FA931A0000000,0x8E1BC9BF04000000,0xB1A2BC2EC5000000,0xDE0B6B3A76400000,0x8AC7230489E80000,
 0xAD78EBC5AC620000,0xD8D726B7177A8000,0x878678326EAC9000,0xA968163F0A57B400,0xD3C21BCECCEDA100,
 0x84595161401484A0,0xA56FA5B99019A5C8};
U64 powerOfTen_aScale[26]=
{
 0x8049A4AC0C5811AE,0xCF42894A5DCE35EA,0xA76C582338ED2621,0x873E4F75E2224E68,0xDA7F5BF590966848,
 0xB080392CC4349DEC,0x8E938662882AF53E,0xE65829B3046B0AFA,0xBA121A4650E4DDEB,0x964E858C91BA2655,
 0xF2D56790AB41C2A2,0xC428D05AA4751E4C,0x9E74D1B791E07E48,0xCCCCCCCCCCCCCCCC,0xCECB8F27F4200F3A,
 0xA70C3C40A64E6C51,0x86F0AC99B4E8DAFD,0xDA01EE641A708DE9,0xB01AE745B101E9E4,0x8E41ADE9FBEBC27D,
 0xE5D3EF282A242E81,0xB9A74A0637CE2EE1,0x95F83D0A1FB69CD9,0xF24A01A73CF2DCCF,0xC3B8358109E84F07,
 0x9E19DB92B4E31BA9};
U32 powerOfTen_aScaleLo[26]=
{
 0x205b896d,0x52064cad,0xaf2af2b8,0x5a7744a7,0xaf39a475,0xbd8d794e,0x547eb47b,0x0cb4a5a3,
 0x92f34d62,0x3a6a07f9,0xfae27299,0xaa97e14c,0x775ea265,0xcccccccc,0x00000000,0x999090b6,
 0x69a028bb,0xe80e6f48,0x5ec05dd0,0x14588f14,0x8f1668c9,0x6d953e2c,0x4abdaf10,0xbc633b39,
 0x0a862f81,0x6c07a2c2};
CSqAnon39055 sqlite3DigitPairs;
U8 sqlite3LogEstAdd_x[32]=
{
 10,10,9,9,8,8,7,7,7,6,6,6,5,5,5,4,4,4,4,3,3,3,3,3,3,2,2,2,2,2,2,2};
I16 sqlite3LogEst_a[8]=
{
 0,2,3,5,6,7,8,9};

//Calls to sqlite3FaultSim() are used to simulate a failure during testing,
//or to bypass normal error detection during testing in order to let
//execute proceed further downstream.
//In deployment, sqlite3FaultSim() *always* return SQLITE_OK (0).  The
//sqlite3FaultSim() function only returns non-zero during testing.
//During testing, if the test harness has set a fault-sim callback using
//a call to sqlite3_test_control(SQLITE_TESTCTRL_FAULT_INSTALL), then
//each call to sqlite3FaultSim() is relayed to that application-supplied
//callback and the integer return value form the application-supplied
//callback is returned by sqlite3FaultSim().
//The integer argument to sqlite3FaultSim() is a code to identify which
//sqlite3FaultSim() instance is being invoked. Each call to sqlite3FaultSim()
//should have a unique code.  To prevent legacy testing applications from
//breaking, the codes should not be changed or reused.
I32 sqlite3FaultSim(I32 iTest)
{
  I32 (*xCallback)(I32 p0);
  xCallback = sqlite3Config.xTestCallback;
  if (xCallback) {
    return xCallback(iTest);
  }
  return SQLITE_OK;
}

//Return true if the floating point value is Not a Number (NaN).
//Use the math library isnan() function if compiled with SQLITE_HAVE_ISNAN.
//Otherwise, we have our own implementation that works on most systems.
I32 sqlite3IsNaN(F64 x)
{
  I64 sq_t1;
  I64 rc;  //The value return
  U64 y;
  MemCpy(&y,&x,8);
  if ((y & (2047 << 52)) == (2047 << 52) && (y & ((1 << 52) - 1)) != 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  rc = sq_t1;

  // HAVE_ISNAN
  return rc;
}

//Return true if the floating point value is NaN or +Inf or -Inf.
I32 sqlite3IsOverflow(F64 x)
{
  I64 rc;  //The value return
  U64 y;
  MemCpy(&y,&x,8);
  rc = (y & (2047 << 52)) == (2047 << 52);
  return rc;
}

//Compute a string length that is limited to what can be stored in
//lower 30 bits of a 32-bit signed integer.
//The value returned will never be negative.  Nor will it ever be greater
//than the actual length of the string.  For very long strings (greater
//than 1GiB) the value returned might be less than the true string length.
I32 sqlite3Strlen30(U8 *z)
{
  if (z == 0) {
    return 0;
  }
  return 0x3fffffff & SqI32(SqStrLen(z));
}

//Return the declared type of a column.  Or return zDflt if the column
//has no declared type.
//The column type is an extra string stored after the zero-terminator on
//the column name if and only if the COLFLAG_HASTYPE flag is set.
U8 *sqlite3ColumnType(CColumn *pCol, U8 *zDflt)
{
  if (pCol->colFlags & COLFLAG_HASTYPE) {
    return pCol->zCnName + SqStrLen(pCol->zCnName) + 1;
  } else if (pCol->eCType) {
    //assert( pCol->eCType<=SQLITE_N_STDTYPE );
    return sqlite3StdType[pCol->eCType - 1];
  } else {
    return zDflt;
  }
}

//Helper function for sqlite3Error() - called rarely.  Broken out into
//a separate routine to avoid unnecessary register saves on entry to
//sqlite3Error().
U0 sqlite3ErrorFinish(Csqlite3 *db, I32 err_code)
{
  if (db->pErr) {
    sqlite3ValueSetNull(db->pErr);
  }
  sqlite3SystemError(db,err_code);
}

//Set the current error code to err_code and clear any prior error message.
//Also set iSysErrno (by calling sqlite3System) if the err_code indicates
//that would be appropriate.
U0 sqlite3Error(Csqlite3 *db, I32 err_code)
{
  //assert( db!=0 );
  db->errCode = err_code;
  if (err_code || db->pErr) {
    sqlite3ErrorFinish(db,err_code);
  } else {
    db->errByteOffset = -1;
  }
}

//The equivalent of sqlite3Error(db, SQLITE_OK).  Clear the error state
//and error message.
U0 sqlite3ErrorClear(Csqlite3 *db)
{
  //assert( db!=0 );
  db->errCode = SQLITE_OK;
  db->errByteOffset = -1;
  if (db->pErr) {
    sqlite3ValueSetNull(db->pErr);
  }
}

//Load the sqlite3.iSysErrno field if that is an appropriate thing
//to do based on the SQLite error code in rc.
U0 sqlite3SystemError(Csqlite3 *db, I32 rc)
{
  if (rc == SQLITE_IOERR_NOMEM) {
    return;
  }

  rc &= 0xff;
  if (rc == SQLITE_CANTOPEN || rc == SQLITE_IOERR) {
    db->iSysErrno = sqlite3OsGetLastError(db->pVfs);
  }
}

//Set the most recent error code and error string for the sqlite
//handle "db". The error code is set to "err_code".
//If it is not NULL, string zFormat specifies the format of the
//error string.  zFormat and any string tokens that follow it are
//assumed to be encoded in UTF-8.
//To clear the most recent error for sqlite handle "db", sqlite3Error
//should be called with err_code set to SQLITE_OK and zFormat set
//to NULL.
U0 sqlite3ErrorWithMsg(Csqlite3 *db, I32 err_code, U8 *zFormat, ...)
{
  //assert( db!=0 );
  db->errCode = err_code;
  sqlite3SystemError(db,err_code);
  if (zFormat == 0) {
    sqlite3Error(db,err_code);
  } else if (db->pErr || (db->pErr = sqlite3ValueNew(db)) != 0) {
    U8 *z;
    I64 *ap;
    ap = argv;
    z = sqlite3VMPrintf(db,zFormat,ap);
    sqlite3ValueSetStr(db->pErr,-1,z,SQLITE_UTF8,sq_fn_sqlite3RowSetClear);
  }
  no_warn argc;
}

//Check for interrupts and invoke progress callback.
U0 sqlite3ProgressCheck(CParse *p)
{
  Csqlite3 *db = p->db;
  if (SqInterrupted(&db->u1.isInterrupted)) {
    p->nErr++;
    p->rc = SQLITE_INTERRUPT;
  }

}

//Add an error message to pParse->zErrMsg and increment pParse->nErr.
//This function should be used to report any error that occurs while
//compiling an SQL statement (i.e. within sqlite3_prepare()). The
//last thing the sqlite3_prepare() function does is copy the error
//stored by this function into the database handle using sqlite3Error().
//Functions sqlite3Error() or sqlite3ErrorWithMsg() should be used
//during statement execution (sqlite3_step() etc.).
U0 sqlite3ErrorMsg(CParse *pParse, U8 *zFormat, ...)
{
  U8 *zMsg;
  I64 *ap;
  Csqlite3 *db = pParse->db;
  //assert( db!=0 );
  //assert( db->pParse==pParse || db->pParse->pToplevel==pParse );
  db->errByteOffset = -2;
  ap = argv;
  zMsg = sqlite3VMPrintf(db,zFormat,ap);
  if (db->errByteOffset < -1) {
    db->errByteOffset = -1;
  }
  if (db->suppressErr) {
    sqlite3DbFree(db,zMsg);
    if (db->mallocFailed) {
      pParse->nErr++;
      pParse->rc = SQLITE_NOMEM;
    }
  } else {
    pParse->nErr++;
    sqlite3DbFree(db,pParse->zErrMsg);
    pParse->zErrMsg = zMsg;
    pParse->rc = SQLITE_ERROR;
    pParse->pWith = 0;
  }
  no_warn argc;
}

//If database connection db is currently parsing SQL, then transfer
//error code errCode to that parser if the parser has not already
//encountered some other kind of error.
I32 sqlite3ErrorToParser(Csqlite3 *db, I32 errCode)
{
  CParse *pParse;
  if (db == 0 || (pParse = db->pParse) == 0) {
    return errCode;
  }
  pParse->rc = errCode;
  pParse->nErr++;
  return errCode;
}

//Convert an SQL-style quoted string into a normal string by removing
//the quote characters.  The conversion is done in-place.  If the
//input does not begin with a quote character, then this routine
//is a no-op.
//The input string must be zero-terminated.  A new zero-terminator
//is added to the dequoted string.
//The return value is -1 if no dequoting occurs or the length of the
//dequoted string, exclusive of the zero terminator, if dequoting does
//occur.
//2002-02-14: This routine is extended to remove MS-Access style
//brackets from around identifiers.  For example:  "[a-b-c]" becomes
//"a-b-c".
U0 sqlite3Dequote(U8 *z)
{
  I64 quote;
  I64 i;
  I64 j;
  if (z == 0) {
    return;
  }
  quote = z[0];
  if (!(sqlite3CtypeMap[quote] & 128)) {
    return;
  }
  if (quote == '[') {
    quote = ']';
  }
  for (i = 1,j = 0; TRUE; i++) {
    //assert( z[i] );
    if (z[i] == quote) {
      if (z[i + 1] == quote) {
        z[j++] = quote;
        i++;
      } else {
        break;
      }
    } else {
      z[j++] = z[i];
    }
  }
  z[j] = 0;
}

U0 sqlite3DequoteExpr(CExpr *p)
{
  I64 sq_t1;
  //assert( !ExprHasProperty(p, EP_IntValue) );
  //assert( sqlite3Isquote(p->u.zToken[0]) );
  if (p->u.zToken[0] == '"') {
    sq_t1 = EP_Quoted | EP_DblQuoted;
  } else {
    sq_t1 = EP_Quoted;
  }
  p->flags |= sq_t1;
  sqlite3Dequote(p->u.zToken);
}

//Expression p is a QNUMBER (quoted number). Dequote the value in p->u.zToken
//and set the type to INTEGER or FLOAT. "Quoted" integers or floats are those
//that contain '_' characters that must be removed before further processing.
U0 sqlite3DequoteNumber(CParse *pParse, CExpr *p)
{
  I64 sq_t1;
  //assert( p!=0 || pParse->db->mallocFailed );
  if (p) {
    U8 *pIn = p->u.zToken;
    U8 *pOut = p->u.zToken;
    I64 bHex;
    if (pIn[0] == '0' && (pIn[1] == 'x' || pIn[1] == 'X')) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    bHex = sq_t1;
    I32 iValue;
    //assert( p->op==TK_QNUMBER );
    p->op = SQTK_INTEGER;
    do {
      if (*pIn != SQLITE_DIGIT_SEPARATOR) {
        *pOut++ = *pIn;
        if (*pIn == 'e' || *pIn == 'E' || *pIn == '.') {
          p->op = SQTK_FLOAT;
        }
      } else if ((bHex == 0 && (!(sqlite3CtypeMap[pIn[-1]] & 4) ||
          !(sqlite3CtypeMap[pIn[1]] & 4))) || (bHex == 1 && (!(sqlite3CtypeMap[pIn[-1]] & 8) ||
              !(sqlite3CtypeMap[pIn[1]] & 8)))) {
        sqlite3ErrorMsg(pParse,"unrecognized token: \"%s\"",p->u.zToken);
      }
    } while (*pIn++);
    if (bHex) {
      p->op = SQTK_INTEGER;
    }

    // tag-20240227-a: If after dequoting, the number is an integer that
    //fits in 32 bits, then it must be converted into EP_IntValue.  Other
    //parts of the code expect this.  See also tag-20240227-b.
    if (p->op == SQTK_INTEGER && sqlite3GetInt32(p->u.zToken,&iValue)) {
      p->u.iValue = iValue;
      p->flags |= EP_IntValue;
    }
  }
}

//If the input token p is quoted, try to adjust the token to remove
//the quotes.  This is not always possible:
//    "abc"     ->   abc
//    "ab""cd"  ->   (not possible because of the interior "")
//Remove the quotes if possible.  This is a optimization.  The overall
//system should still return the correct answer even if this routine
//is always a no-op.
U0 sqlite3DequoteToken(CToken *p)
{
  U32 noreg i;
  if (p->n < 2) {
    return;
  }
  if (!(sqlite3CtypeMap[p->z[0]] & 128)) {
    return;
  }
  for (i = 1; i < ((p->n - 1) & 0xFFFFFFFF); i++) {
    if (sqlite3CtypeMap[p->z[i]] & 128) {
      return;
    }
  }
  p->n -= 2;
  p->z++;
}

//Generate a Token object from a string
U0 sqlite3TokenInit(CToken *p, U8 *z)
{
  p->z = z;
  p->n = sqlite3Strlen30(z);
}

//Some systems have stricmp().  Others have strcasecmp().  Because
//there is no consistency, we will define our own.
//IMPLEMENTATION-OF: R-30243-02494 The sqlite3_stricmp() and
//sqlite3_strnicmp() APIs allow applications and extensions to compare
//the contents of two buffers containing UTF-8 strings in a
//case-independent fashion, using the same definition of "case
//independence" that SQLite uses internally when comparing identifiers.
I32 sqlite3_stricmp(U8 *zLeft, U8 *zRight)
{
  if (zLeft == 0) {
    if (zRight) {
      return -1;
    }
    return 0;
  } else if (zRight == 0) {
    return 1;
  }
  return sqlite3StrICmp(zLeft,zRight);
}

I32 sqlite3StrICmp(U8 *zLeft, U8 *zRight)
{
  U8 *a;
  U8 *b;
  I64 c;
  I64 x;
  a = zLeft;
  b = zRight;
  for (; TRUE; ) {
    c = *a;
    x = *b;
    if (c == x) {
      if (c == 0) {
        break;
      }
    } else {
      c = sqlite3UpperToLower[c] - sqlite3UpperToLower[x];
      if (c) {
        break;
      }
    }
    a++;
    b++;
  }
  return c;
}

I32 sqlite3_strnicmp(U8 *zLeft, U8 *zRight, I32 N)
{
  U8 *a;
  U8 *b;
  if (zLeft == 0) {
    if (zRight) {
      return -1;
    }
    return 0;
  } else if (zRight == 0) {
    return 1;
  }
  a = zLeft;
  b = zRight;
  while (N-- > 0 && *a != 0 && sqlite3UpperToLower[*a] == sqlite3UpperToLower[*b]) {
    a++;
    b++;
  }
  if (N < 0) {
    return 0;
  }
  return sqlite3UpperToLower[*a] - sqlite3UpperToLower[*b];
}

//Compute an 8-bit hash on a string that is insensitive to case differences
U8 sqlite3StrIHash(U8 *z)
{
  U8 noreg h = 0;
  if (z == 0) {
    return 0;
  }
  while (z[0]) {
    h += sqlite3UpperToLower[z[0]];
    z++;
  }
  return h;
}

//Two inputs are multiplied to get a 128-bit result.  Write the
//lower 64-bits of the result into *pLo, and return the high-order
//64 bits.
U64 sqlite3Multiply128(U64 a, U64 b, U64 *pLo)
{
  U64 a0 = a & 0xFFFFFFFF;
  U64 a1 = a >> 32;
  U64 b0 = b & 0xFFFFFFFF;
  U64 b1 = b >> 32;
  U64 a0b0 = a0*b0;
  U64 a1b1 = a1*b1;
  U64 a0b1 = a0*b1;
  U64 a1b0 = a1*b0;
  U64 t = (a0b0 >> 32) + (a0b1 & 0xFFFFFFFF) + (a1b0 & 0xFFFFFFFF);
  *pLo = (a0b0 & 0xFFFFFFFF) | (t << 32);
  return a1b1 + (a0b1 >> 32) + (a1b0 >> 32) + (t >> 32);
}

//A is an unsigned 96-bit integer formed by (a<<32)+aLo.
//B is an unsigned 64-bit integer.
//Compute the upper 96 bits of 160-bit result of A*B.
//Write ((A*B)>>64 & 0xffffffff) (the middle 32 bits of A*B)
//into *pLo.  Return the upper 64 bits of A*B.
//The lower 64 bits of A*B are discarded.
U64 sqlite3Multiply160(U64 a, U32 aLo, U64 b, U32 *pLo)
{
  U64 x2 = a >> 32;
  U64 x1 = a & 0xffffffff;
  U64 x0 = aLo;
  U64 y1 = b >> 32;
  U64 y0 = b & 0xffffffff;
  U64 x2y1 = x2*y1;
  U64 r4 = x2y1 >> 32;
  U64 x2y0 = x2*y0;
  U64 x1y1 = x1*y1;
  U64 r3 = (x2y1 & 0xffffffff) + (x2y0 >> 32) + (x1y1 >> 32);
  U64 x1y0 = x1*y0;
  U64 x0y1 = x0*y1;
  U64 r2 = (x2y0 & 0xffffffff) + (x1y1 & 0xffffffff) + (x1y0 >> 32) + (x0y1 >> 32);
  U64 x0y0 = x0*y0;
  U64 r1 = (x1y0 & 0xffffffff) + (x0y1 & 0xffffffff) + (x0y0 >> 32);
  r2 += r1 >> 32;
  r3 += r2 >> 32;
  *pLo = r2 & 0xffffffff;
  return (r4 << 32) + r3;
}

//For any p between -348 and +347, return the integer part of
//   pow(10,p) * pow(2,63-pow10to2(p))
//Or, in other words, for any p in range, return the most significant
//64 bits of pow(10,p).  The pow(10,p) value is shifted left or right,
//as appropriate so the most significant 64 bits fit exactly into a
//64-bit unsigned integer.
//Write into *pLo the next 32 significant bits of the answer after
//the first 64.
//Algorithm:
//(1) For p between 0 and 26, return the value directly from the aBase[]
//    lookup table.
//(2) For p outside the range 0 to 26, use aScale[] for the initial value
//    then refine that result (if necessary) by a single multiplication
//    against aBase[].
//The constant tables aBase[], aScale[], and aScaleLo[] are generated
//by the C program at ../tool/mkfptab.c run with the --round option.
U64 powerOfTen(I32 p, U32 *pLo)
{
  I64 g;
  I64 n;
  U64 s;
  U64 x;
  U32 lo;

  //assert( p>=POWERSOF10_FIRST && p<=POWERSOF10_LAST );
  if (p < 0) {
    if (p == -1) {
      *pLo = powerOfTen_aScaleLo[13];
      return powerOfTen_aScale[13];
    }
    g = p/27;
    n = p%27;
    if (n) {
      g--;
      n += 27;
    }
  } else if (p < 27) {
    *pLo = 0;
    return powerOfTen_aBase[p];
  } else {
    g = p/27;
    n = p%27;
  }
  s = powerOfTen_aScale[g + 13];
  if (n == 0) {
    *pLo = powerOfTen_aScaleLo[g + 13];
    return s;
  }
  x = sqlite3Multiply160(s,powerOfTen_aScaleLo[g + 13],powerOfTen_aBase[n],&lo);
  if (((1 << 63) & x) == 0) {
    x = (x << 1) | ((lo >> 31) & 1);
    lo = ((lo << 1) & 0xFFFFFFFF) | 1;
  }
  *pLo = lo;
  return x;
}

//pow10to2(x) computes floor(log2(pow(10,x))).
//pow2to10(y) computes floor(log10(pow(2,y))).
//Conceptually, pow10to2(p) converts a base-10 exponent p into
//a corresponding base-2 exponent, and pow2to10(e) converts a base-2
//exponent into a base-10 exponent.
//The conversions are based on the observation that:
//    ln(10.0)/ln(2.0) == 108853/32768     (approximately)
//    ln(2.0)/ln(10.0) == 78913/262144     (approximately)
//These ratios are approximate, but they are accurate to 5 digits,
//which is close enough for the usage here.  Right-shift is used
//for division so that rounding of negative numbers happens in the
//right direction.
I32 pwr10to2(I32 p)
{
  return (p*108853) >> 15;
}

I32 pwr2to10(I32 p)
{
  return (p*78913) >> 18;
}

//Count leading zeros for a 64-bit unsigned integer.
I32 countLeadingZeros(U64 m)
{
  I64 n = 0;
  if (m <= 0x00000000ffffffff) {
    n += 32;
    m <<= 32;
  }
  if (m <= 0x0000ffffffffffff) {
    n += 16;
    m <<= 16;
  }
  if (m <= 0x00ffffffffffffff) {
    n += 8;
    m <<= 8;
  }
  if (m <= 0x0fffffffffffffff) {
    n += 4;
    m <<= 4;
  }
  if (m <= 0x3fffffffffffffff) {
    n += 2;
    m <<= 2;
  }
  if (m <= 0x7fffffffffffffff) {
    n += 1;
  }
  return n;
}

//Given m and e, which represent a quantity r == m*pow(2,e),
//return values *pD and *pP such that r == (*pD)*pow(10,*pP),
//approximately.  *pD should contain at least n significant digits.
//The input m is required to have its highest bit set.  In other words,
//m should be left-shifted, and e decremented, to maximize the value of m.
U0 sqlite3Fp2Convert10(U64 m, I32 e, I32 n, U64 *pD, I32 *pP)
{
  I64 p;
  U64 h;
  U64 d1;
  U32 d2;
  //assert( n>=1 && n<=18 );
  p = n - 1 - pwr2to10(e + 63);
  h = sqlite3Multiply128(m,powerOfTen(p,&d2),&d1);
  //assert( -(e + pwr10to2(p) + 2) >= 0  );
  //assert( -(e + pwr10to2(p) + 1) <= 63 );
  if (n == 18) {
    h >>= -(e + pwr10to2(p) + 2);
    *pD = (h + ((h << 1) & 2)) >> 1;
  } else {
    *pD = h >> -(e + pwr10to2(p) + 1);
  }
  *pP = -p;
}

//Return an IEEE754 floating point value that approximates d*pow(10,p).
//The (current) algorithm is adapted from the work of Ross Cox at
//https://github.com/rsc/fpfmt
F64 sqlite3Fp10Convert2(U64 d, I64 p)
{
  I64 b;
  I64 lp;
  I64 e;
  I64 adj;
  I64 s;
  U32 pwr10l;
  I64 mid1;
  U64 pwr10h;
  U64 x;
  U64 hi;
  U64 lo;
  U64 sticky;
  U64 u;
  U64 m;
  F64 r;
  if (p < POWERSOF10_FIRST) {
    return 0.0;
  }
  if (p > POWERSOF10_LAST) {
    return SqF(0x7FF0000000000000);
  }
  b = 64 - countLeadingZeros(d);
  lp = pwr10to2(SqI32(p));
  e = 53 - b - lp;
  if (e > 1074) {
    if (e >= 1130) {
      return 0.0;
    }
    e = 1074;
  }
  s = -(e - (64 - b) + lp + 3);
  pwr10h = powerOfTen(SqI32(p),&pwr10l);
  if (pwr10l != 0) {
    pwr10h++;
    pwr10l = ~pwr10l & 0xFFFFFFFF;
  }
  x = d << (64 - b);
  hi = sqlite3Multiply128(x,pwr10h,&lo);
  mid1 = lo >> 32;
  sticky = 1;
  if ((hi & ((1 << s) - 1)) == 0) {
    I64 mid2 = sqlite3Multiply128(x,pwr10l << 32,&lo) >> 32;
    sticky = ((mid1 - mid2) & 0xFFFFFFFF) > 1;
    hi -= mid1 < mid2;
  }
  u = (hi >> s) | sticky;
  adj = u >= (1 << 55) - 2;
  if (adj) {
    u = (u >> adj) | (u & 1);
    e -= adj;
  }
  m = (u + 1 + ((u >> 2) & 1)) >> 2;
  if (e <= -972) {
    return SqF(0x7FF0000000000000);
  }
  if ((m & (1 << 52)) != 0) {
    m = (m & ~(1 << 52)) | ((1075 - e) << 52);
  }
  MemCpy(&r,&m,8);
  return r;
}

//The string z[] is an text representation of a real number.
//Convert this string to a double and write it into *pResult.
//z[] must be UTF-8 and zero-terminated.
//Return positive if the result is a valid real number (or integer) and
//zero or negative if the string is empty or contains extraneous text.
//Lower bits of the return value contain addition information about the
//parse:
//  bit 0       =>   Set if any prefix of the input is valid.  Clear if
//                   there is no prefix of the input that can be seen as
//                   a valid floating point number.
//  bit 1       =>   Set if the input contains a decimal point or eNNN
//                   clause or other text that disqualifies it as an
//                   integer value.  Zero if the input is an integer.
//  bit 2       =>   The input is exactly 0.0, not an underflow from
//                   some value near zero.
//  bit 3       =>   Set if there are more than about 19 significant
//                   digits in the input.
//  bit 4       =>   The input is a special value like "Inf" or "NaN"
//If the input contains a syntax error but begins with text that might
//be a valid number of some kind, then the result is negative.  The
//result is only zero if no prefix of the input could be interpreted as
//a number.
//Leading and trailing whitespace is ignored.  Valid numbers are in
//one of the formats below:
//   [+-]digits[E[+-]digits]
//   [+-]digits.[digits][E[+-]digits]
//   [+-].digits[E[+-]digits]
//Algorithm sketch:  Compute an unsigned 64-bit integer s and a base-10
//exponent d such that the value encoding by the input is s*pow(10,d).
//Then invoke sqlite3Fp10Convert2() to calculated the closest possible
//IEEE754 double.  The sign is added back afterwards, if the input string
//starts with a "-".  The use of an unsigned 64-bit s mantissa means that
//only about the first 19 significant digits of the input can contribute
//to the result.  This can result in suboptimal rounding decisions when
//correct rounding requires more than 19 input digits.  For example,
//this routine renders "3500000000000000.2500001" as
//3500000000000000.0 instead of 3500000000000000.5 because the decision
//to round up instead of using banker's rounding to round down is determined
//by the 23rd significant digit, which this routine ignores. It is not
//possible to do better without some kind of BigNum.
I32 sqlite3AtoF(U8 *zIn, F64 *pResult)
{
  F64 sq_t1;
  U8 *z = zIn;
  I64 neg = 0;  //True for a negative value
  U64 s = 0;  //mantissa
  I64 d = 0;  //Value is s * pow(10,d)
  I64 mState = 0;  //1: digit seen 2: fp 4: hard-zero
  I64 v;  //Value of a single digit

start_of_text:
  if ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
parse_integer_part:
    mState = 1;
    s = v;
    z++;
    while ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
      s = s*10 + v;
      z++;
      if (s >= (LARGEST_UINT64 - 9)/10) {
        mState = 9;
        while (sqlite3CtypeMap[z[0]] & 4) {
          z++;
          d++;
        }
        break;
      }
    }
  } else if (z[0] == '-') {
    neg = 1;
    z++;
    if ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
      goto parse_integer_part;
    }
  } else if (z[0] == '+') {
    z++;
    if ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
      goto parse_integer_part;
    }
  } else if (sqlite3CtypeMap[z[0]] & 1) {
    do {
      z++;
    } while (sqlite3CtypeMap[z[0]] & 1);
    goto start_of_text;
  } else {
    s = 0;
  }

  // if decimal point is present
  if (*z == '.') {
    z++;
    if (sqlite3CtypeMap[z[0]] & 4) {
      mState |= 1;
      do {
        if (s < (LARGEST_UINT64 - 9)/10) {
          s = s*10 + z[0] - '0';
          d--;
        } else {
          mState = 11;
        }
      } while (sqlite3CtypeMap[*++z] & 4);
    } else if (mState == 0) {
      *pResult = 0.0;
      return 0;
    }
    mState |= 2;
  } else if (mState == 0) {
    if (sqlite3StrICmp(z,"Inf") == 0) {
      if (neg) {
        sq_t1 = -SqF(0x7FF0000000000000);
      } else {
        sq_t1 = SqF(0x7FF0000000000000);
      }
      *pResult = sq_t1;
      return 0x13;
    } else {
      *pResult = 0.0;
      return 0;
    }
  }

  // if exponent is present
  if (*z == 'e' || *z == 'E') {
    I64 esign;
    z++;

    // get sign of exponent
    if (*z == '-') {
      esign = -1;
      z++;
    } else {
      esign = 1;
      if (*z == '+') {
        z++;
      }
    }
    // copy digits to exponent
    if ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
      U64 exp = v;
      z++;
      mState |= 2;
      while ((v = (z[0] - '0') & 0xFFFFFFFF) < 10) {
        exp = exp*10 + v + (exp & (0xff << 32));
        z++;
      }
      d += esign*(exp & ((1 << 48) - 1));
    } else {
      z--;
      // Leave z[0] at 'e' or '+' or '-',
      //so that the return is 0 or -1
    }
  }

  // Convert s*pow(10,d) into real
  if (s == 0) {
    *pResult = 0.0;
    mState |= 4;
  } else {
    *pResult = sqlite3Fp10Convert2(s,d);
  }
  if (neg) {
    *pResult = -*pResult;
  }
  //assert( !sqlite3IsNaN(*pResult) );

  // return true if number and no extra non-whitespace characters after
  if (z[0] == 0) {
    return mState;
  }
  if (sqlite3CtypeMap[z[0]] & 1) {
    do {
      z++;
    } while (sqlite3CtypeMap[*z] & 1);
    if (z[0] == 0) {
      return mState;
    }
  }
  return SqI32(0xfffffff0 | (mState & 0xFFFFFFFF));

  // SQLITE_OMIT_FLOATING_POINT
}

//Render an signed 64-bit integer as text.  Store the result in zOut[] and
//return the length of the string that was stored, in bytes.  The value
//returned does not include the zero terminator at the end of the output
//string.
//The caller must ensure that zOut[] is at least 21 bytes in size.
I32 sqlite3Int64ToText(I64 v, U8 *zOut)
{
  I64 i;
  U64 x;
  Csqlite3Int64ToText_u u;
  if (v > 0) {
    x = v;
  } else if (v == 0) {
    zOut[0] = '0';
    zOut[1] = 0;
    return 1;
  } else if (v == SMALLEST_INT64) {
    x = 1 << 63;
  } else {
    x = -v;
  }

  i = SqI32(21 - 1);
  u.a[i] = 0;
  while (x >= 10) {
    I64 kk = SqI32(x%100*2);
    //assert( TWO_BYTE_ALIGNMENT(&sqlite3DigitPairs.a[kk]) );
    //assert( TWO_BYTE_ALIGNMENT(&u.a[i-2]) );
    *(&u.a[i - 2])(U16 *) = *(&sqlite3DigitPairs.a[kk])(U16 *);
    i -= 2;
    x /= 100;
  }
  if (x) {
    u.a[--i] = x + '0';
  }
  // SQLITE_AVOID_U64_DIVIDE
  if (v < 0) {
    u.a[--i] = '-';
  }
  MemCpy(zOut,&u.a[i],21 - i);
  return SqI32(21 - 1 - i);
}

//Compare the 19-character string zNum against the text representation
//value 2^63:  9223372036854775808.  Return negative, zero, or positive
//if zNum is less than, equal to, or greater than the string.
//Note that zNum must contain exactly 19 characters.
//Unlike memcmp() this routine is guaranteed to return the difference
//in the values of the last digit if the only difference is in the
//last digit.  So, for example,
//     compare2pow63("9223372036854775800", 1)
//will return -8.
I32 compare2pow63(U8 *zNum, I32 incr)
{
  I64 c = 0;
  I64 i;
  // 012345678901234567
  U8 *pow63 = "922337203685477580";
  for (i = 0; c == 0 && i < 18; i++) {
    c = (zNum[i*incr] - pow63[i])*10;
  }
  if (c == 0) {
    c = zNum[18*incr] - '8';
  }
  return c;
}

//Convert zNum to a 64-bit signed integer.  zNum must be decimal. This
//routine does *not* accept hexadecimal notation.
//Returns:
//   -1    Not even a prefix of the input text looks like an integer
//    0    Successful transformation.  Fits in a 64-bit signed integer.
//    1    Excess non-space text after the integer value
//    2    Integer too large for a 64-bit signed integer or is malformed
//    3    Special case of 9223372036854775808
//length is the number of bytes in the string (bytes, not characters).
//The string is not necessarily zero-terminated.  The encoding is
//given by enc.
I32 sqlite3Atoi64(U8 *zNum, I64 *pNum, I32 length, U8 enc)
{
  I64 incr;
  U64 u = 0;
  I64 neg = 0;  //assume positive
  I64 i;
  I64 j;
  I64 c = 0;
  I64 nonNum = 0;  //True if input contains UTF16 with high byte non-zero
  I64 rc;  //Baseline return code
  U8 *zStart;
  U8 *zEnd = zNum + length;
  //assert( enc==SQLITE_UTF8 || enc==SQLITE_UTF16LE || enc==SQLITE_UTF16BE );
  if (enc == SQLITE_UTF8) {
    incr = 1;
  } else {
    incr = 2;
    length &= -2;
    //assert( SQLITE_UTF16LE==2 && SQLITE_UTF16BE==3 );
    for (i = 3 - enc; i < length && zNum[i] == 0; i += 2) {
    }
    nonNum = i < length;
    zEnd = &zNum[i ^ 1];
    zNum += enc & 1;
  }
  while (zNum < zEnd && (sqlite3CtypeMap[*zNum] & 1)) {
    zNum += incr;
  }
  if (zNum < zEnd) {
    if (*zNum == '-') {
      neg = 1;
      zNum += incr;
    } else if (*zNum == '+') {
      zNum += incr;
    }
  }
  zStart = zNum;
  while (zNum < zEnd && zNum[0] == '0') {
    zNum += incr;
  }  //Skip leading zeros.
  for (i = 0; &zNum[i] < zEnd && (c = (zNum[i] - '0') & 0xFFFFFFFF) <= 9; i += incr) {
    u = u*10 + c;
  }
  if (u > LARGEST_INT64) {
    // This test and assignment is needed only to suppress UB warnings
    //from clang and -fsanitize=undefined.  This test and assignment make
    //the code a little larger and slower, and no harm comes from omitting
    //them, but we must appease the undefined-behavior pharisees.
    if (neg) {
      *pNum = SMALLEST_INT64;
    } else {
      *pNum = LARGEST_INT64;
    }
  } else if (neg) {
    *pNum = -u;
  } else {
    *pNum = u;
  }
  rc = 0;
  if (i == 0 && zStart == zNum) {
    // No digits
    rc = -1;
  } else if (nonNum) {
    // UTF16 with high-order bytes non-zero
    rc = 1;
  } else if (&zNum[i] < zEnd) {
    // Extra bytes at the end
    I64 jj = i;
    do {
      if (!(sqlite3CtypeMap[zNum[jj]] & 1)) {
        rc = 1;  //Extra non-space text after the integer
        break;
      }
      jj += incr;
    } while (&zNum[jj] < zEnd);
  }
  if (i < 19*incr) {
    // Less than 19 digits, so we know that it fits in 64 bits
    //assert( u<=LARGEST_INT64 );
    return rc;
  } else {
    // zNum is a 19-digit numbers.  Compare it against 9223372036854775808.
    if (i > 19*incr) {
      j = 1;
    } else {
      j = compare2pow63(zNum,incr);
    }
    if (j < 0) {
      // zNum is less than 9223372036854775808 so it fits
      //assert( u<=LARGEST_INT64 );
      return rc;
    } else {
      if (neg) {
        *pNum = SMALLEST_INT64;
      } else {
        *pNum = LARGEST_INT64;
      }
      if (j > 0) {
        // zNum is greater than 9223372036854775808 so it overflows
        return 2;
      } else {
        // zNum is exactly 9223372036854775808.  Fits if negative.  The
        //special case 2 overflow if positive
        //assert( u-1==LARGEST_INT64 );
        if (neg) {
          return rc;
        }
        return 3;
      }
    }
  }
}

//Transform a UTF-8 integer literal, in either decimal or hexadecimal,
//into a 64-bit signed integer.  This routine accepts hexadecimal literals,
//whereas sqlite3Atoi64() does not.
//Returns:
//    0    Successful transformation.  Fits in a 64-bit signed integer.
//    1    Excess text after the integer value
//    2    Integer too large for a 64-bit signed integer or is malformed
//    3    Special case of 9223372036854775808
I32 sqlite3DecOrHexToI64(U8 *z, I64 *pOut)
{
  if (z[0] == '0' && (z[1] == 'x' || z[1] == 'X')) {
    U64 u = 0;
    I64 i;
    I64 k;
    for (i = 2; z[i] == '0'; i++) {
    }
    for (k = i; sqlite3CtypeMap[z[k]] & 8; k++) {
      u = u*16 + sqlite3HexToInt(z[k]);
    }
    MemCpy(pOut,&u,8);
    if (k - i > 16) {
      return 2;
    }
    if (z[k] != 0) {
      return 1;
    }
    return 0;
  } else {
    // SQLITE_OMIT_HEX_INTEGER
    I64 n = 0x3fffffff & SqStrSpn(z,"+- \n\t0123456789");
    if (z[n]) {
      n++;
    }
    return sqlite3Atoi64(z,pOut,n,SQLITE_UTF8);
  }
}

//If zNum represents an integer that will fit in 32-bits, then set
//*pValue to that integer and return true.  Otherwise return false.
//This routine accepts both decimal and hexadecimal notation for integers.
//Any non-numeric characters that following zNum are ignored.
//This is different from sqlite3Atoi64() which requires the
//input number to be zero-terminated.
I32 sqlite3GetInt32(U8 *zNum, I32 *pValue)
{
  I64 v = 0;
  I64 i;
  I64 c;
  I64 neg = 0;
  if (zNum[0] == '-') {
    neg = 1;
    zNum++;
  } else if (zNum[0] == '+') {
    zNum++;
  } else if (zNum[0] == '0' && (zNum[1] == 'x' || zNum[1] == 'X') &&
      (sqlite3CtypeMap[zNum[2]] & 8)) {
    U32 u = 0;
    zNum += 2;
    while (zNum[0] == '0') {
      zNum++;
    }
    for (i = 0; i < 8 && (sqlite3CtypeMap[zNum[i]] & 8); i++) {
      u = (((u*16) & 0xFFFFFFFF) + sqlite3HexToInt(zNum[i])) & 0xFFFFFFFF;
    }
    if ((u & 0x80000000) == 0 && (sqlite3CtypeMap[zNum[i]] & 8) == 0) {
      MemCpy(pValue,&u,4);
      return 1;
    } else {
      return 0;
    }
  }
  if (!(sqlite3CtypeMap[zNum[0]] & 4)) {
    return 0;
  }
  while (zNum[0] == '0') {
    zNum++;
  }
  for (i = 0; i < 11 && (c = zNum[i] - '0') >= 0 && c <= 9; i++) {
    v = v*10 + c;
  }

  // The longest decimal representation of a 32 bit integer is 10 digits:

  //            1234567890
  //    2^31 -> 2147483648
  if (i > 10) {
    return 0;
  }
  if (v - neg > 2147483647) {
    return 0;
  }
  if (neg) {
    v = -v;
  }
  *pValue = SqI32(v);
  return 1;
}

//Return a 32-bit integer value extracted from a string.  If the
//string is not an integer, just return 0.
I32 sqlite3Atoi(U8 *z)
{
  I32 x = 0;
  sqlite3GetInt32(z,&x);
  return x;
}

//Decode a floating-point value into an approximate decimal
//representation.
//If iRound<=0 then round to -iRound significant digits to the
//the right of the decimal point, or to a maximum of mxRound total
//significant digits.
//If iRound>0 round to min(iRound,mxRound) significant digits total.
//mxRound must be positive.  iRound must not be less than -100000000
//(the SQLITE_FP_PRECISION_LIMIT maximum in printf.c) so that the
//computation of the number of significant digits cannot overflow.
//The significant digits of the decimal representation are
//stored in p->z[] which is a often (but not always) a pointer
//into the middle of p->zBuf[].  There are p->n significant digits.
//The p->z[] array is *not* zero-terminated.
U0 sqlite3FpDecode(CFpDecode *p, F64 r, I32 iRound, I32 mxRound)
{
  I64 sq_t1;
  I64 i;  //Index into zBuf[] where to put next character
  I64 n;  //Number of digits
  U64 v;  //mantissa
  I64 e;
  I32 exp = 0;  //Base-2 and base-10 exponent
  U8 *zBuf;  //Local alias for p->zBuf
  U8 *z;  //Local alias for p->z

  p->isSpecial = 0;
  //assert( mxRound>0 );
  //assert( iRound>=-100000000 );

  // Convert negative numbers to positive.  Deal with Infinity, 0.0, and
  //NaN.
  if (SqFLt(r,0.0)) {
    p->sign = '-';
    r = -r;
  } else if (SqFEq(r,0.0)) {
    p->sign = '+';
    p->n = 1;
    p->iDP = 1;
    p->z = "0";
    return;
  } else {
    p->sign = '+';
  }
  MemCpy(&v,&r,8);
  e = (v >> 52) & 0x7ff;
  if (e == 0x7ff) {
    p->isSpecial = 1 + (v != 0x7ff0000000000000);
    p->n = 0;
    p->iDP = 0;
    p->z = p->zBuf;
    return;
  }
  v &= 0x000fffffffffffff;
  if (e == 0) {
    I64 nn = countLeadingZeros(v);
    v <<= nn;
    e = -1074 - nn;
  } else {
    v = (v << 11) | (1 << 63);
    e -= 1086;
  }
  if (iRound <= 0 || iRound >= 16) {
    sq_t1 = 18;
  } else {
    sq_t1 = iRound + 3;
  }
  sqlite3Fp2Convert10(v,e,sq_t1,&v,&exp);

  // Extract significant digits, start at the right-most slot in p->zBuf
  //and working back to the right.  "i" keeps track of the next slot in
  //which to store a digit.
  //assert( sizeof(p->zBuf)==SQLITE_U64_DIGITS+1 );
  //assert( v>0 );
  zBuf = p->zBuf;

  i = SQLITE_U64_DIGITS;
  while (v >= 10) {
    I64 kk = SqI32(v%100*2);
    //assert( TWO_BYTE_ALIGNMENT(&sqlite3DigitPairs.a[kk]) );
    //assert( TWO_BYTE_ALIGNMENT(&zBuf[i]) );
    //assert( i-2>=0 );
    *(&zBuf[i - 2])(U16 *) = *(&sqlite3DigitPairs.a[kk])(U16 *);
    i -= 2;
    v /= 100;
  }
  if (v) {
    //assert( v<10 );
    //assert( i>0 );
    zBuf[--i] = v + '0';
  }
  // SQLITE_AVOID_U64_DIVIDE
  //assert( i>=0 && i<SQLITE_U64_DIGITS );
  n = SQLITE_U64_DIGITS - i;  //Total number of digits extracted
  //assert( n>0 );
  //assert( n<=SQLITE_U64_DIGITS );
  p->iDP = n + exp;
  if (iRound <= 0) {
    iRound = p->iDP - iRound;
    if (iRound == 0 && zBuf[i] >= '5') {
      iRound = 1;
      zBuf[--i] = '0';
      n++;
      p->iDP++;
    }
  }
  z = &zBuf[i];  //z points to the first digit
  if (iRound > 0 && (iRound < n || n > mxRound)) {
    if (iRound > mxRound) {
      iRound = mxRound;
    }
    if (iRound == 17) {
      // If the precision is exactly 17, which only happens with the "!"
      //flag (ex: "%!.17g") then try to reduce the precision if that
      //yields text that will round-trip to the original floating-point.
      //value.  Thus, for exaple, 49.47 will render as 49.47, rather than
      //as 49.469999999999999.
      if (z[15] == '9' && z[14] == '9') {
        I64 jj;
        U64 v2;
        for (jj = 14; jj > 0 && z[jj - 1] == '9'; jj--) {
        }
        if (jj == 0) {
          v2 = 1;
        } else {
          v2 = z[0] - '0';
          for (kk = 1; kk < jj; kk++) {
            v2 = v2*10 + z[kk] - '0';
          }
          v2++;
        }
        if (SqFEq(r,sqlite3Fp10Convert2(v2,exp + n - jj))) {
          iRound = jj + 1;
        }
      } else if (p->iDP >= n || (z[15] == '0' && z[14] == '0' && z[13] == '0')) {
        //assert( z[0]!='0' );
        for (jj = 13; z[jj - 1] == '0'; jj--) {
        }
        v2 = z[0] - '0';
        for (kk = 1; kk < jj; kk++) {
          v2 = v2*10 + z[kk] - '0';
        }
        if (SqFEq(r,sqlite3Fp10Convert2(v2,exp + n - jj))) {
          iRound = jj + 1;
        }
      }
    }
    n = iRound;
    if (z[iRound] >= '5') {
      I64 j = iRound - 1;
      while (1) {
        //exit-by-break
        z[j]++;
        if (z[j] <= '9') {
          break;
        }
        z[j] = '0';
        if (j == 0) {
          z--;
          z[0] = '1';
          n++;
          p->iDP++;
          break;
        } else {
          j--;
        }
      }
    }
  }
  //assert( n>0 );
  while (z[n - 1] == '0') {
    n--;
    //assert( n>0 );
  }
  p->n = n;
  p->z = z;
}

//Try to convert z into an unsigned 32-bit integer.  Return true on
//success and false if there is an error.
//Only decimal notation is accepted.
I32 sqlite3GetUInt32(U8 *z, U32 *pI)
{
  U64 v = 0;
  I64 i;
  for (i = 0; sqlite3CtypeMap[z[i]] & 4; i++) {
    v = v*10 + z[i] - '0';
    if (v > 4294967295) {
      *pI = 0;
      return 0;
    }
  }
  if (i == 0 || z[i] != 0) {
    *pI = 0;
    return 0;
  }
  *pI = v & 0xFFFFFFFF;
  return 1;
}

//Write a 64-bit variable-length integer to memory starting at p[0].
//The length of data write will be between 1 and 9 bytes.  The number
//of bytes written is returned.
//A variable-length integer consists of the lower 7 bits of each byte
//for all bytes that have the 8th bit set and one byte with the 8th
//bit clear.  Except, if we get to the 9th byte, it stores the full
//8 bits and is the last byte.
I32 putVarint64(U8 *p, U64 v)
{
  I64 i;
  I64 j;
  I64 n;
  U8 buf[10];
  if (v & (0xff000000 << 32)) {
    p[8] = v & 0xFF;
    v >>= 8;
    for (i = 7; i >= 0; i--) {
      p[i] = (v & 0x7f) | 0x80;
      v >>= 7;
    }
    return 9;
  }
  n = 0;
  do {
    buf[n++] = (v & 0x7f) | 0x80;
    v >>= 7;
  } while (v != 0);
  buf[0] &= 0x7f;
  //assert( n<=9 );
  for (i = 0,j = n - 1; j >= 0; j--,i++) {
    p[i] = buf[j];
  }
  return n;
}

I32 sqlite3PutVarint(U8 *p, U64 v)
{
  if (v <= 0x7f) {
    p[0] = v & 0x7f;
    return 1;
  }
  if (v <= 0x3fff) {
    p[0] = ((v >> 7) & 0x7f) | 0x80;
    p[1] = v & 0x7f;
    return 2;
  }
  return putVarint64(p,v);
}

//Read a 64-bit variable-length integer from memory starting at p[0].
//Return the number of bytes read.  The value is stored in *v.
U8 sqlite3GetVarint(U8 *p, U64 *v)
{
  U64 iKey = p[0];
  U8 *pStart = p;
  if (iKey >= 0x80) {
    I64 x;
    iKey = (iKey << 7) ^ (x = *++p);
    if (x >= 0x80) {
      iKey = (iKey << 7) ^ (x = *++p);
      if (x >= 0x80) {
        iKey = ((iKey << 7) ^ 0x10204000) ^ (x = *++p);
        if (x >= 0x80) {
          iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
          if (x >= 0x80) {
            iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
            if (x >= 0x80) {
              iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
              if (x >= 0x80) {
                iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
                if (x >= 0x80) {
                  iKey = ((iKey << 8) ^ 0x8000) ^ *++p;
                }
              }
            }
          }
        }
      } else {
        iKey ^= 0x204000;
      }
    } else {
      iKey ^= 0x4000;
    }
  }
  *v = iKey;
  return (((p - pStart) & 0xFF) + 1) & 0xFF;
}

//Return the value of a variable-length integer without computing
//its length.  This is an optimization on sqlite3GetVarint() for the
//cases when the return value of sqlite3GetVarint() is not needed.
I64 sqlite3VarintValue(U8 *p)
{
  U64 iKey = p[0];
  if (iKey >= 0x80) {
    I64 x;
    iKey = (iKey << 7) ^ (x = *++p);
    if (x >= 0x80) {
      iKey = (iKey << 7) ^ (x = *++p);
      if (x >= 0x80) {
        iKey = ((iKey << 7) ^ 0x10204000) ^ (x = *++p);
        if (x >= 0x80) {
          iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
          if (x >= 0x80) {
            iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
            if (x >= 0x80) {
              iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
              if (x >= 0x80) {
                iKey = ((iKey << 7) ^ 0x4000) ^ (x = *++p);
                if (x >= 0x80) {
                  iKey = ((iKey << 8) ^ 0x8000) ^ *++p;
                }
              }
            }
          }
        }
      } else {
        iKey ^= 0x204000;
      }
    } else {
      iKey ^= 0x4000;
    }
  }
  return *(&iKey)(I64 *);
}

//Read a 32-bit variable-length integer from memory starting at p[0].
//Return the number of bytes read.  The value is stored in *v.
//If the varint stored in p[0] is larger than can fit in a 32-bit unsigned
//integer, then set *v to 0xffffffff.
//A MACRO version, getVarint32, is provided which inlines the
//single-byte case.  All code should use the MACRO version as
//this function assumes the single-byte case has already been handled.
U8 sqlite3GetVarint32(U8 *p, U32 *v)
{
  U64 v64;
  I64 n;

  // Assume that the single-byte case has already been handled by
  //the getVarint32() macro
  //assert( (p[0] & 0x80)!=0 );

  if ((p[1] & 0x80) == 0) {
    // This is the two-byte case
    *v = ((p[0] & 0x7f) << 7) | p[1];
    return 2;
  }
  if ((p[2] & 0x80) == 0) {
    // This is the three-byte case
    *v = ((p[0] & 0x7f) << 14) | ((p[1] & 0x7f) << 7) | p[2];
    return 3;
  }
  // four or more bytes
  n = sqlite3GetVarint(p,&v64);
  //assert( n>3 && n<=9 );
  if ((v64 & SQLITE_MAX_U32) != v64) {
    *v = 0xffffffff;
  } else {
    *v = v64 & 0xFFFFFFFF;
  }
  return n;
}

//Return the number of bytes that will be needed to store the given
//64-bit integer.
I32 sqlite3VarintLen(U64 v)
{
  I64 i;
  for (i = 1; (v >>= 7) != 0; i++) {
    //assert( i<10 );
  }
  return i;
}

//Read an unsigned 32-bit integer from an unaligned big-endian array of bytes.
U32 sqlite3Get4byte(U8 *p)
{
  // Test this limb using -DSQLITE_BYTEORDER=0
  return ((p[0] << 24) & 0xFFFFFFFF) | (p[1] << 16) | (p[2] << 8) | p[3];
}

// Write an unsigned 32-bit integer into an unaligned big-endian array of bytes.
U0 sqlite3Put4byte(U8 *p, U32 v)
{
  // Test this limb using -DSQLITE_BYTEORDER=0
  p[0] = v >> 24;
  p[1] = (v >> 16) & 0xFF;
  p[2] = (v >> 8) & 0xFF;
  p[3] = v & 0xFF;
}

//Read an unsigned 64-bit integer from an unaligned big-endian byte array.
U64 sqlite3Get8byte(U8 *p)
{
  // Test this limb using -DSQLITE_BYTEORDER=0
  return (p[0] << 56) + (p[1] << 48) + (p[2] << 40) + (p[3] << 32) + (p[4] << 24) + (p[5] << 16) + (p[6] << 8) + (p[7] << 0);
}

//Byte-swap a 64-bit unsigned integer.
U64 sqlite3BSwap64(U64 x)
{
  // Test this limb using -DSQLITE_BYTEORDER=0
  x = (x << 32) | (x >> 32);
  x = ((x & 0xFFFF0000FFFF) << 16) | ((x & 0xFFFF0000FFFF0000) >> 16);
  x = ((x & 0xFF00FF00FF00FF) << 8) | ((x & 0xFF00FF00FF00FF00) >> 8);
  return x;
}

//Translate a single byte of Hex into an integer.
//This routine only works if h really is a valid hexadecimal
//character:  0..9a..fA..F
U8 sqlite3HexToInt(I32 h)
{
  //assert( (h>='0' && h<='9') ||  (h>='a' && h<='f') ||  (h>='A' && h<='F') );
  h += 9*(1 & (h >> 6));

  return h & 0xf;
}

//Convert a BLOB literal of the form "x'hhhhhh'" into its binary
//value.  Return a pointer to its binary value.  Space to hold the
//binary value has been obtained from malloc and must be freed by
//the calling routine.
U8 *sqlite3HexToBlob(Csqlite3 *db, U8 *z, I32 n)
{
  U8 *zBlob;
  I64 i;

  zBlob = sqlite3DbMallocRawNN(db,n/2 + 1);
  n--;
  if (zBlob) {
    for (i = 0; i < n; i += 2) {
      zBlob[i/2] = (sqlite3HexToInt(z[i]) << 4) | sqlite3HexToInt(z[i + 1]);
    }
    zBlob[i/2] = 0;
  }
  return zBlob;
}

//Log an error that is an API call on a connection pointer that should
//not have been used.  The "type" of connection pointer is given as the
//argument.  The zType is a word like "NULL" or "closed" or "invalid".
U0 logBadConnection(U8 *zType)
{
  sqlite3_log(SQLITE_MISUSE,"API call with %s database connection pointer",zType);
}

//Check to make sure we have a valid db pointer.  This test is not
//foolproof but it does provide some measure of protection against
//misuse of the interface such as passing in db pointers that are
//NULL or which have been previously closed.  If this routine returns
//1 it means that the db pointer is valid and 0 if it should not be
//dereferenced for any reason.  The calling function should invoke
//SQLITE_MISUSE immediately.
//sqlite3SafetyCheckOk() requires that the db pointer be valid for
//use.  sqlite3SafetyCheckSickOrOk() allows a db pointer that failed to
//open properly and is not fit for general use but which can be
//used as an argument to sqlite3_errmsg() or sqlite3_close().
I32 sqlite3SafetyCheckOk(Csqlite3 *db)
{
  I64 eOpenState;
  if (db == 0) {
    logBadConnection("NULL");
    return 0;
  }
  eOpenState = db->eOpenState;
  if (eOpenState != SQLITE_STATE_OPEN) {
    if (sqlite3SafetyCheckSickOrOk(db)) {
      logBadConnection("unopened");
    }
    return 0;
  } else {
    return 1;
  }
}

I32 sqlite3SafetyCheckSickOrOk(Csqlite3 *db)
{
  I64 eOpenState;
  eOpenState = db->eOpenState;
  if (eOpenState != SQLITE_STATE_SICK && eOpenState != SQLITE_STATE_OPEN &&
      eOpenState != SQLITE_STATE_BUSY) {
    logBadConnection("invalid");
    return 0;
  } else {
    return 1;
  }
}

//Attempt to add, subtract, or multiply the 64-bit signed value iB against
//the other 64-bit signed integer at *pA and store the result in *pA.
//Return 0 on success.  Or if the operation would have resulted in an
//overflow, leave *pA unchanged and return 1.
I32 sqlite3AddInt64(I64 *pA, I64 iB)
{
  I64 iA = *pA;
  if (iB >= 0) {
    if (iA > 0 && LARGEST_INT64 - iA < iB) {
      return 1;
    }
  } else if (iA < 0 && -(iA + LARGEST_INT64) > iB + 1) {
    return 1;
  }
  *pA += iB;
  return 0;
}

I32 sqlite3SubInt64(I64 *pA, I64 iB)
{
  if (iB == SMALLEST_INT64) {
    if (*pA >= 0) {
      return 1;
    }
    *pA -= iB;
    return 0;
  } else {
    return sqlite3AddInt64(pA,-iB);
  }
}

I32 sqlite3MulInt64(I64 *pA, I64 iB)
{
  I64 iA = *pA;
  if (iB > 0) {
    if (iA > LARGEST_INT64/iB) {
      return 1;
    }
    if (iA < SMALLEST_INT64/iB) {
      return 1;
    }
  } else if (iB < 0) {
    if (iA > 0) {
      if (iB < SMALLEST_INT64/iA) {
        return 1;
      }
    } else if (iA < 0) {
      if (iB == SMALLEST_INT64) {
        return 1;
      }
      if (iA == SMALLEST_INT64) {
        return 1;
      }
      if (-iA > LARGEST_INT64/-iB) {
        return 1;
      }
    }
  }
  *pA = iA*iB;
  return 0;
}

//Compute the absolute value of a 32-bit signed integer, if possible.  Or
//if the integer has a value of -2147483648, return +2147483647
I32 sqlite3AbsInt32(I32 x)
{
  if (x >= 0) {
    return x;
  }
  if (x == -0x80000000) {
    return 0x7fffffff;
  }
  return -x;
}

//Find (an approximate) sum of two LogEst values.  This computation is
//not a simple "+" operator because LogEst is stored as a logarithmic
//value.
I16 sqlite3LogEstAdd(I16 a, I16 b)
{
  if (a >= b) {
    if (a > b + 49) {
      return a;
    }
    if (a > b + 31) {
      return SqI16(a + 1);
    }
    return SqI16(a + sqlite3LogEstAdd_x[a - b]);
  } else {
    if (b > a + 49) {
      return b;
    }
    if (b > a + 31) {
      return SqI16(b + 1);
    }
    return SqI16(b + sqlite3LogEstAdd_x[b - a]);
  }
}

//Convert an integer into a LogEst.  In other words, compute an
//approximation for 10*log2(x).
I16 sqlite3LogEst(U64 x)
{
  I16 noreg y = 40;
  if (x < 8) {
    if (x < 2) {
      return 0;
    }
    while (x < 8) {
      y -= 10;
      x <<= 1;
    }
  } else {
    while (x > 255) {
      y += 40;
      x >>= 4;
    }  //OPTIMIZATION-IF-TRUE
    while (x > 15) {
      y += 10;
      x >>= 1;
    }
  }
  return SqI16(sqlite3LogEst_a[x & 7] + y - 10);
}

//Convert a double into a LogEst
//In other words, compute an approximation for 10*log2(x).
I16 sqlite3LogEstFromDouble(F64 x)
{
  U64 a;
  I64 e;
  //assert( sizeof(x)==8 && sizeof(a)==8 );
  if (SqFLe(x,1.0)) {
    return 0;
  }
  if (SqFLe(x,2000000000.0)) {
    return sqlite3LogEst(SqF64ToU64(x));
  }
  MemCpy(&a,&x,8);
  e = SqI16((a >> 52) - 1022);
  return SqI16(e*10);
}

//Convert a LogEst into an integer.
U64 sqlite3LogEstToInt(I16 noreg x)
{
  U64 n;
  n = x%10;
  x /= 10;
  if (n >= 5) {
    n -= 2;
  } else if (n >= 1) {
    n -= 1;
  }
  if (x > 60) {
    return LARGEST_INT64;
  }
  if (x >= 3) {
    return (n + 8) << (x - 3);
  }
  return (n + 8) >> (3 - x);
}

//Add a new name/number pair to a VList.  This might require that the
//VList object be reallocated, so return the new VList.  If an OOM
//error occurs, the original VList returned and the
//db->mallocFailed flag is set.
//A VList is really just an array of integers.  To destroy a VList,
//simply pass it to sqlite3DbFree().
//The first integer is the number of integers allocated for the whole
//VList.  The second integer is the number of integers actually used.
//Each name/number pair is encoded by subsequent groups of 3 or more
//integers.
//Each name/number pair starts with two integers which are the numeric
//value for the pair and the size of the name/number pair, respectively.
//The text name overlays one or more following integers.  The text name
//is always zero-terminated.
//Conceptually:
//   struct VList {
//     int nAlloc;   // Number of allocated slots
//     int nUsed;    // Number of used slots
//     struct VListEntry {
//       int iValue;    // Value for this entry
//       int nSlot;     // Slots used by this entry
//       // ... variable name goes here
//     } a[0];
//   }
//During code generation, pointers to the variable names within the
//VList are taken.  When that happens, nAlloc is set to zero as an
//indication that the VList may never again be enlarged, since the
//accompanying realloc() would invalidate the pointers.
I32 *sqlite3VListAdd(Csqlite3 *db, I32 *pIn, U8 *zName, I32 nName, I32 iVal)
{
  I64 sq_t1;
  I64 nInt;  //number of sizeof(int) objects needed for zName
  U8 *z;  //Pointer to where zName will be stored
  I64 i;  //Index in pIn[] where zName is stored

  nInt = nName/4 + 3;
  //assert( pIn==0 || pIn[0]>=3 );  //Verify ok to add new elements
  if (pIn == 0 || pIn[1] + nInt > pIn[0]) {
    // Enlarge the allocation
    I64 nAlloc;
    if (pIn) {
      sq_t1 = 2*pIn[0];
    } else {
      sq_t1 = 10;
    }
    nAlloc = sq_t1 + nInt;
    I32 *pOut = sqlite3DbRealloc(db,pIn,nAlloc*4);
    if (pOut == 0) {
      return pIn;
    }
    if (pIn == 0) {
      pOut[1] = 2;
    }
    pIn = pOut;
    pIn[0] = nAlloc;
  }
  i = pIn[1];
  pIn[i] = iVal;
  pIn[i + 1] = nInt;
  z = (&pIn[i + 2])(U8 *);
  pIn[1] = i + nInt;
  //assert( pIn[1]<=pIn[0] );
  MemCpy(z,zName,nName);
  z[nName] = 0;
  return pIn;
}

//Return a pointer to the name of a variable in the given VList that
//has the value iVal.  Or return a NULL if there is no such variable in
//the list
U8 *sqlite3VListNumToName(I32 *pIn, I32 iVal)
{
  I64 i;
  I64 mx;
  if (pIn == 0) {
    return 0;
  }
  mx = pIn[1];
  i = 2;
  do {
    if (pIn[i] == iVal) {
      return (&pIn[i + 2])(U8 *);
    }
    i += pIn[i + 1];
  } while (i < mx);
  return 0;
}

//Return the number of the variable named zName, if it is in VList.
//or return 0 if there is no such variable.
I32 sqlite3VListNameToNum(I32 *pIn, U8 *zName, I32 nName)
{
  I64 i;
  I64 mx;
  if (pIn == 0) {
    return 0;
  }
  mx = pIn[1];
  i = 2;
  do {
    U8 *z = (&pIn[i + 2])(U8 *);
    if (SqStrNCmp(z,zName,nName) == 0 && z[nName] == 0) {
      return pIn[i];
    }
    i += pIn[i + 1];
  } while (i < mx);
  return 0;
}
;;

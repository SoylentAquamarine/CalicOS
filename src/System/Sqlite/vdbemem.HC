//vdbemem.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Render a Mem object which is one of MEM_Int, MEM_Real, or MEM_IntReal
//into a buffer.
U0 vdbeMemRenderNum(I32 sz, U8 *zBuf, CMem *p)
{
  I64 sq_t1;
  Csqlite3_str acc;
  //assert( p->flags & (MEM_Int|MEM_Real|MEM_IntReal) );
  //assert( sz>22 );
  if (p->flags & (MEM_Int | MEM_IntReal)) {
    p->n = sqlite3Int64ToText(p->u.i,zBuf);
    if (p->flags & MEM_IntReal) {
      MemCpy(zBuf + p->n,".0",3);
      p->n += 2;
    }
  } else {
    sqlite3StrAccumInit(&acc,0,zBuf,sz,0);
    if (p->db) {
      sq_t1 = p->db->nFpDigit;
    } else {
      sq_t1 = 17;
    }
    sqlite3_str_appendf(&acc,"%!.*g",sq_t1,p->u.r);
    //assert( acc.zText==zBuf && acc.mxAlloc<=0 );
    zBuf[acc.nChar] = 0;  //Fast version of sqlite3StrAccumFinish(&acc)
    p->n = acc.nChar;
  }
}

//If pMem is an object with a valid string representation, this routine
//ensures the internal encoding for the string representation is
//'desiredEnc', one of SQLITE_UTF8, SQLITE_UTF16LE or SQLITE_UTF16BE.
//If pMem is not a string object, or the encoding of the string
//representation is already stored using the requested encoding, then this
//routine is a no-op.
//SQLITE_OK is returned if the conversion is successful (or not required).
//SQLITE_NOMEM may be returned if a malloc() fails during conversion
//between formats.
I32 sqlite3VdbeChangeEncoding(CMem *pMem, I32 desiredEnc)
{
  //assert( pMem!=0 );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  //assert( desiredEnc==SQLITE_UTF8 || desiredEnc==SQLITE_UTF16LE
  //           || desiredEnc==SQLITE_UTF16BE );
  if (!(pMem->flags & MEM_Str)) {
    pMem->enc = desiredEnc;
    return SQLITE_OK;
  }
  if ((pMem->enc | 0) == desiredEnc) {
    return SQLITE_OK;
  }
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  return SQLITE_ERROR;

}

//Make sure pMem->z points to a writable allocation of at least n bytes.
//If the bPreserve argument is true, then copy of the content of
//pMem->z into the new allocation.  pMem must be either a string or
//blob if bPreserve is true.  If bPreserve is false, any prior content
//in pMem->z is discarded.
I32 sqlite3VdbeMemGrow(CMem *pMem, I32 n, I32 bPreserve)
{
  //assert( sqlite3VdbeCheckMemInvariants(pMem) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );

  // If the bPreserve flag is set to true, then the memory cell must already
  //contain a valid string or blob value.
  //assert( bPreserve==0 || pMem->flags&(MEM_Blob|MEM_Str) );

  //assert( pMem->szMalloc==0
  //       || (pMem->flags==MEM_Undefined
  //           && pMem->szMalloc<=sqlite3DbMallocSize(pMem->db,pMem->zMalloc))
  //       || pMem->szMalloc==sqlite3DbMallocSize(pMem->db,pMem->zMalloc));
  if (pMem->szMalloc > 0 && bPreserve && pMem->z == pMem->zMalloc) {
    if (pMem->db) {
      pMem->z = pMem->zMalloc = sqlite3DbReallocOrFree(pMem->db,pMem->z,n);
    } else {
      pMem->zMalloc = sqlite3Realloc(pMem->z,n);
      if (pMem->zMalloc == 0) {
        sqlite3_free(pMem->z);
      }
      pMem->z = pMem->zMalloc;
    }
    bPreserve = 0;
  } else {
    if (pMem->szMalloc > 0) {
      sqlite3DbFreeNN(pMem->db,pMem->zMalloc);
    }
    pMem->zMalloc = sqlite3DbMallocRaw(pMem->db,n);
  }
  if (pMem->zMalloc == 0) {
    sqlite3VdbeMemSetNull(pMem);
    pMem->z = 0;
    pMem->szMalloc = 0;
    return SQLITE_NOMEM_BKPT;
  } else {
    pMem->szMalloc = sqlite3DbMallocSize(pMem->db,pMem->zMalloc);
  }

  if (bPreserve && pMem->z) {
    //assert( pMem->z!=pMem->zMalloc );
    MemCpy(pMem->zMalloc,pMem->z,pMem->n);
  }
  if ((pMem->flags & MEM_Dyn) != 0) {
    //assert( pMem->xDel!=0 && pMem->xDel!=SQLITE_DYNAMIC );
    pMem->xDel(pMem->z);
  }

  pMem->z = pMem->zMalloc;
  pMem->flags &= ~(MEM_Dyn | MEM_Ephem | MEM_Static);
  return SQLITE_OK;
}

//Change the pMem->zMalloc allocation to be at least szNew bytes.
//If pMem->zMalloc already meets or exceeds the requested size, this
//routine is a no-op.
//Any prior string or blob content in the pMem object may be discarded.
//The pMem->xDel destructor is called, if it exists.  Though MEM_Str
//and MEM_Blob values may be discarded, MEM_Int, MEM_Real, MEM_IntReal,
//and MEM_Null values are preserved.
//Return SQLITE_OK on success or an error code (probably SQLITE_NOMEM)
//if unable to complete the resizing.
I32 sqlite3VdbeMemClearAndResize(CMem *pMem, I32 szNew)
{
  //assert( CORRUPT_DB || szNew>0 );
  //assert( (pMem->flags & MEM_Dyn)==0 || pMem->szMalloc==0 );
  if (pMem->szMalloc < szNew) {
    return sqlite3VdbeMemGrow(pMem,szNew,0);
  }
  //assert( (pMem->flags & MEM_Dyn)==0 );
  pMem->z = pMem->zMalloc;
  pMem->flags &= MEM_Null | MEM_Int | MEM_Real | MEM_IntReal;
  return SQLITE_OK;
}

//If pMem is already a string, detect if it is a zero-terminated
//string, or make it into one if possible, and mark it as such.
//This is an optimization.  Correct operation continues even if
//this routine is a no-op.
//Return true if the strig is zero-terminated after this routine is
//called and false if it is not.
I32 sqlite3VdbeMemZeroTerminateIfAble(CMem *pMem)
{
  if ((pMem->flags & (MEM_Str | MEM_Term | MEM_Ephem | MEM_Static)) != MEM_Str) {
    // pMem must be a string, and it cannot be an ephemeral or static string
    return 0;
  }
  if (pMem->enc != SQLITE_UTF8) {
    return 0;
  }
  //assert( pMem->z!=0 );
  if (pMem->flags & MEM_Dyn) {
    if (pMem->xDel == &sqlite3_free && sqlite3_msize(pMem->z) >= pMem->n + 1) {
      pMem->z[pMem->n] = 0;
      pMem->flags |= MEM_Term;
      return 1;
    }
    if (pMem->xDel == &sqlite3RCStrUnref) {
      // Blindly assume that all RCStr objects are zero-terminated
      pMem->flags |= MEM_Term;
      return 1;
    }
  } else if (pMem->szMalloc >= pMem->n + 1) {
    pMem->z[pMem->n] = 0;
    pMem->flags |= MEM_Term;
    return 1;
  }
  return 0;
}

//It is already known that pMem contains an unterminated string.
//Add the zero terminator.
//Three bytes of zero are added.  In this way, there is guaranteed
//to be a double-zero byte at an even byte boundary in order to
//terminate a UTF16 string, even if the initial size of the buffer
//is an odd number of bytes.
I32 vdbeMemAddTerminator(CMem *pMem)
{
  if (sqlite3VdbeMemGrow(pMem,pMem->n + 3,1)) {
    return SQLITE_NOMEM_BKPT;
  }
  pMem->z[pMem->n] = 0;
  pMem->z[pMem->n + 1] = 0;
  pMem->z[pMem->n + 2] = 0;
  pMem->flags |= MEM_Term;
  return SQLITE_OK;
}

//Change pMem so that its MEM_Str or MEM_Blob value is stored in
//MEM.zMalloc, where it can be safely written.
//Return SQLITE_OK on success or SQLITE_NOMEM if malloc fails.
I32 sqlite3VdbeMemMakeWriteable(CMem *pMem)
{
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  if ((pMem->flags & (MEM_Str | MEM_Blob)) != 0) {
    if (0) {
      return SQLITE_NOMEM;
    }
    if (pMem->szMalloc == 0 || pMem->z != pMem->zMalloc) {
      I64 rc = vdbeMemAddTerminator(pMem);
      if (rc) {
        return rc;
      }
    }
  }
  pMem->flags &= -16385;

  return SQLITE_OK;
}

//Make sure the given Mem is \u0000 terminated.
I32 sqlite3VdbeMemNulTerminate(CMem *pMem)
{
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  if ((pMem->flags & (MEM_Term | MEM_Str)) != MEM_Str) {
    return SQLITE_OK;  //Nothing to do
  } else {
    return vdbeMemAddTerminator(pMem);
  }
}

//Add MEM_Str to the set of representations for the given Mem.  This
//routine is only called if pMem is a number of some kind, not a NULL
//or a BLOB.
//Existing representations MEM_Int, MEM_Real, or MEM_IntReal are invalidated
//if bForce is true but are retained if bForce is false.
//A MEM_Null value will never be passed to this function. This function is
//used for converting values to text for returning to the user (i.e. via
//sqlite3_value_text()), or for ensuring that values to be used as btree
//keys are strings. In the former case a NULL pointer is returned the
//user and the latter is an internal programming error.
I32 sqlite3VdbeMemStringify(CMem *pMem, U8 enc, U8 bForce)
{
  I64 nByte = 32;

  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( !(pMem->flags&MEM_Zero) );
  //assert( !(pMem->flags&(MEM_Str|MEM_Blob)) );
  //assert( pMem->flags&(MEM_Int|MEM_Real|MEM_IntReal) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );

  if (sqlite3VdbeMemClearAndResize(pMem,nByte)) {
    pMem->enc = 0;
    return SQLITE_NOMEM_BKPT;
  }

  vdbeMemRenderNum(nByte,pMem->z,pMem);
  //assert( pMem->z!=0 );
  //assert( pMem->n==(int)sqlite3Strlen30NN(pMem->z) );
  pMem->enc = SQLITE_UTF8;
  pMem->flags |= MEM_Str | MEM_Term;
  if (bForce) {
    pMem->flags &= ~(MEM_Int | MEM_Real | MEM_IntReal);
  }
  sqlite3VdbeChangeEncoding(pMem,enc);
  return SQLITE_OK;
}

//Memory cell pMem contains the context of an aggregate function.
//This routine calls the finalize method for that function.  The
//result of the aggregate is stored back into pMem.
//Return SQLITE_ERROR if the finalizer reports an error.  SQLITE_OK
//otherwise.
I32 sqlite3VdbeMemFinalize(CMem *pMem, CFuncDef *pFunc)
{
  Csqlite3_context ctx;
  CMem t;
  //assert( pFunc!=0 );
  //assert( pMem!=0 );
  //assert( pMem->db!=0 );
  //assert( pFunc->xFinalize!=0 );
  //assert( (pMem->flags & MEM_Null)!=0 || pFunc==pMem->u.pDef );
  //assert( sqlite3_mutex_held(pMem->db->mutex) );
  MemSet(&ctx,0,sizeof(Csqlite3_context));
  MemSet(&t,0,sizeof(CMem));
  t.flags = MEM_Null;
  t.db = pMem->db;
  ctx.pOut = &t;
  ctx.pMem = pMem;
  ctx.pFunc = pFunc;
  ctx.enc = t.db->enc;
  pFunc->xFinalize(&ctx);  //IMP: R-24505-23230
  //assert( (pMem->flags & MEM_Dyn)==0 );
  if (pMem->szMalloc > 0) {
    sqlite3DbFreeNN(pMem->db,pMem->zMalloc);
  }
  MemCpy(pMem,&t,sizeof(CMem));
  return ctx.isError;
}

//Memory cell pAccum contains the context of an aggregate function.
//This routine calls the xValue method for that function and stores
//the results in memory cell pMem.
//SQLITE_ERROR is returned if xValue() reports an error. SQLITE_OK
//otherwise.
I32 sqlite3VdbeMemAggValue(CMem *pAccum, CMem *pOut, CFuncDef *pFunc)
{
  Csqlite3_context ctx;
  //assert( pFunc!=0 );
  //assert( pFunc->xValue!=0 );
  //assert( (pAccum->flags & MEM_Null)!=0 || pFunc==pAccum->u.pDef );
  //assert( pAccum->db!=0 );
  //assert( sqlite3_mutex_held(pAccum->db->mutex) );
  MemSet(&ctx,0,sizeof(Csqlite3_context));
  sqlite3VdbeMemSetNull(pOut);
  ctx.pOut = pOut;
  ctx.pMem = pAccum;
  ctx.pFunc = pFunc;
  ctx.enc = pAccum->db->enc;
  pFunc->xValue(&ctx);
  return ctx.isError;
}

//If the memory cell contains a value that must be freed by
//invoking the external callback in Mem.xDel, then this routine
//will free that value.  It also sets Mem.flags to MEM_Null.
//This is a helper routine for sqlite3VdbeMemSetNull() and
//for sqlite3VdbeMemRelease().  Use those other routines as the
//entry point for releasing Mem resources.
U0 vdbeMemClearExternAndSetNull(CMem *p)
{
  //assert( p->db==0 || sqlite3_mutex_held(p->db->mutex) );
  //assert( VdbeMemDynamic(p) );
  if (p->flags & MEM_Agg) {
    sqlite3VdbeMemFinalize(p,p->u.pDef);
    //assert( (p->flags & MEM_Agg)==0 );
  }
  if (p->flags & MEM_Dyn) {
    //assert( p->xDel!=SQLITE_DYNAMIC && p->xDel!=0 );
    p->xDel(p->z);
  }
  p->flags = MEM_Null;
}

//Release memory held by the Mem p, both external memory cleared
//by p->xDel and memory in p->zMalloc.
//This is a helper routine invoked by sqlite3VdbeMemRelease() in
//the unusual case where there really is memory in p that needs
//to be freed.
U0 vdbeMemClear(CMem *p)
{
  if ((p->flags & (32768 | 4096)) != 0) {
    vdbeMemClearExternAndSetNull(p);
  }
  if (p->szMalloc) {
    sqlite3DbFreeNN(p->db,p->zMalloc);
    p->szMalloc = 0;
  }
  p->z = 0;
}

//Release any memory resources held by the Mem.  Both the memory that is
//free by Mem.xDel and the Mem.zMalloc allocation are freed.
//Use this routine prior to clean up prior to abandoning a Mem, or to
//reset a Mem back to its minimum memory utilization.
//Use sqlite3VdbeMemSetNull() to release just the Mem.xDel space
//prior to inserting new content into the Mem.
U0 sqlite3VdbeMemRelease(CMem *p)
{
  //assert( sqlite3VdbeCheckMemInvariants(p) );
  if ((p->flags & (32768 | 4096)) != 0 || p->szMalloc) {
    vdbeMemClear(p);
  }
}

// Like sqlite3VdbeMemRelease() but faster for cases where we
//know in advance that the Mem is not MEM_Dyn or MEM_Agg.
U0 sqlite3VdbeMemReleaseMalloc(CMem *p)
{
  //assert( !VdbeMemDynamic(p) );
  if (p->szMalloc) {
    vdbeMemClear(p);
  }
}

//Return some kind of integer value which is the best we can do
//at representing the value that *pMem describes as an integer.
//If pMem is an integer, then the value is exact.  If pMem is
//a floating-point then the value returned is the integer part.
//If pMem is a string or blob, then we make an attempt to convert
//it into an integer and return that.  If pMem represents an
//an SQL-NULL value, return 0.
//If pMem represents a string value, its encoding might be changed.
I64 memIntValue(CMem *pMem)
{
  I64 value = 0;
  sqlite3Atoi64(pMem->z,&value,pMem->n,pMem->enc);
  return value;
}

I64 sqlite3VdbeIntValue(CMem *pMem)
{
  I64 flags;
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );
  flags = pMem->flags;
  if (flags & (MEM_Int | MEM_IntReal)) {
    return pMem->u.i;
  } else if (flags & MEM_Real) {
    return sqlite3RealToI64(pMem->u.r);
  } else if ((flags & (MEM_Str | MEM_Blob)) != 0 && pMem->z != 0) {
    return memIntValue(pMem);
  } else {
    return 0;
  }
}

//This routine implements the uncommon and slower path for
//sqlite3MemRealValueRC() that has to deal with input strings
//that are not UTF8 or that are not zero-terminated.  It is
//broken out into a separate no-inline routine so that the
//main sqlite3MemRealValueRC() routine can avoid unnecessary
//stack pushes.
//A text->float translation of pMem->z is written into *pValue.
//Result code invariants:
//   rc==0         =>   ERROR: Input string not well-formed, or OOM
//   rc<0          =>   Some prefix of the input is well-formed
//   rc>0          =>   All of the input is well-formed
//   (rc&2)==0     =>   The number is expressed as an integer, with no
//                      decimal point or eNNN suffix.
I32 sqlite3MemRealValueRCSlowPath(CMem *pMem, F64 *pValue)
{
  I64 rc = SQLITE_OK;
  *pValue = 0.0;
  if (pMem->enc == SQLITE_UTF8) {
    U8 *zCopy = sqlite3DbStrNDup(pMem->db,pMem->z,pMem->n);
    if (zCopy) {
      rc = sqlite3AtoF(zCopy,pValue);
      sqlite3DbFree(pMem->db,zCopy);
    }
    return rc;
  } else {
    I64 n;
    I64 i;
    I64 j;
    U8 *z;

    n = pMem->n & -2;
    zCopy = sqlite3DbMallocRaw(pMem->db,n/2 + 2);
    if (zCopy) {
      z = pMem->z;
      if (pMem->enc == SQLITE_UTF16LE) {
        for (i = j = 0; i < n - 1; i += 2,j++) {
          zCopy[j] = z[i];
          if (z[i + 1] != 0) {
            break;
          }
        }
      } else {
        for (i = j = 0; i < n - 1; i += 2,j++) {
          if (z[i] != 0) {
            break;
          }
          zCopy[j] = z[i + 1];
        }
      }
      //assert( j<=n/2 );
      zCopy[j] = 0;
      rc = sqlite3AtoF(zCopy,pValue);
      if (i < n && rc > 0) {
        // Only a prefix was converted. Adjust rc to match would
        //sqlite3AtoF() would have done.
        rc |= -16;
      }
      sqlite3DbFree(pMem->db,zCopy);
    }
    return rc;
  }
}

//Invoke sqlite3AtoF() on the text value of pMem.  Write the
//translation of the text input into *pValue.
//The caller must ensure that pMem->db!=0 and that pMem is in
//mode MEM_Str or MEM_Blob.
//Result code invariants:
//   rc==0         =>   ERROR: Input string not well-formed, or OOM
//   rc<0          =>   Some prefix of the input is well-formed
//   rc>0          =>   All of the input is well-formed
//   (rc&2)==0     =>   The number is expressed as an integer, with no
//                      decimal point or eNNN suffix.
I32 sqlite3MemRealValueRC(CMem *pMem, F64 *pValue)
{
  //assert( pMem->flags & (MEM_Str|MEM_Blob) );
  if (pMem->z == 0) {
    *pValue = 0.0;
    return 0;
  } else if (pMem->enc == SQLITE_UTF8 && ((pMem->flags & MEM_Term) != 0 ||
      sqlite3VdbeMemZeroTerminateIfAble(pMem))) {
    return sqlite3AtoF(pMem->z,pValue);
  } else if (pMem->n == 0) {
    *pValue = 0.0;
    return 0;
  } else {
    return sqlite3MemRealValueRCSlowPath(pMem,pValue);
  }
}

//This routine acts as a bridge from sqlite3VdbeRealValue() to
//sqlite3VdbeRealValueRC, allowing sqlite3VdbeRealValue() to avoid
//stuffing values onto the stack.
F64 sqlite3MemRealValueNoRC(CMem *pMem)
{
  F64 r;
  sqlite3MemRealValueRC(pMem,&r);
  return r;
}

//Return the best representation of pMem that we can get into a
//double.  If pMem is already a double or an integer, return its
//value.  If it is a string or blob, try to convert it to a double.
//If it is a NULL, return 0.0.
F64 sqlite3VdbeRealValue(CMem *pMem)
{
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );
  if (pMem->flags & MEM_Real) {
    return pMem->u.r;
  } else if (pMem->flags & (MEM_Int | MEM_IntReal)) {
    return ToF64(pMem->u.i);
  } else if (pMem->flags & (MEM_Str | MEM_Blob)) {
    return sqlite3MemRealValueNoRC(pMem);
  } else {
    // (double)0 In case of SQLITE_OMIT_FLOATING_POINT...
    return 0.0;
  }
}

//Return 1 if pMem represents true, and return 0 if pMem represents false.
//Return the value ifNull if pMem is NULL.
I32 sqlite3VdbeBooleanValue(CMem *pMem, I32 ifNull)
{
  if (pMem->flags & (MEM_Int | MEM_IntReal)) {
    return pMem->u.i != 0;
  }
  if (pMem->flags & MEM_Null) {
    return ifNull;
  }
  return SqFNe(sqlite3VdbeRealValue(pMem),0.0);
}

//The MEM structure is already a MEM_Real or MEM_IntReal. Try to
//make it a MEM_Int if we can.
//This routine only converts REAL values into INTEGER if the REAL
//has no fractional part and if the value can be exactly expressed
//as a signed 64-bit integer.
//The bFromText parameter is true if the MEM was originally text.
//If the value was originally text then this routine will not convert
//-9223372036854775808.0 into -9223372036854775808 because if the value
//was originally text, it would have been converted into an integer
//already, and since it was not, that means that the original text
//content had the last four significant digits greater than "5808"
//and the hence the text value was not really -9223372036854775808.0
//but rather some nearby value that happens to have the same IEEE 754
//representation. We don't want text '-9223372036854775900.0' to get
//converted into -9223372036854775808.
//But if bFromText is false, then the value started out as REAL and
//so it is ok to convert -9223372036854775808.0 into -9223372036854775808
//in that case, because -9223372036854775808.0 is the exact value of
//the underlying IEEE 754 representation.
U0 sqlite3VdbeIntegerAffinity(CMem *pMem, I32 bFromText)
{
  //assert( pMem!=0 );
  //assert( pMem->flags & (MEM_Real|MEM_IntReal) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );

  if (pMem->flags & MEM_IntReal) {
    pMem->flags = (pMem->flags & ~(3519 | 1024)) | 4;
  } else {
    I64 ix = sqlite3RealToI64(pMem->u.r);

    // Only mark the value as an integer if

    //   (1) the round-trip conversion real->int->real is a no-op, and
    //   (2) The integer is neither the largest nor the smallest
    //       possible integer (ticket #3922)

    //The second and third terms in the following conditional enforces
    //the second condition under the assumption that addition overflow causes
    //values to wrap around.
    if (SqFEq(pMem->u.r,ToF64(ix)) && ix < LARGEST_INT64 && (!bFromText || ix > SMALLEST_INT64) &&
        (ix || !SqSignBit(pMem->u.r))) {
      pMem->u.i = ix;
      pMem->flags = (pMem->flags & ~(3519 | 1024)) | 4;
    }
  }
}

//Convert pMem to type integer.  Invalidate any prior representations.
I32 sqlite3VdbeMemIntegerify(CMem *pMem)
{
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );

  pMem->u.i = sqlite3VdbeIntValue(pMem);
  pMem->flags = (pMem->flags & ~(3519 | 1024)) | 4;
  return SQLITE_OK;
}

//Convert pMem so that it is of type MEM_Real.
//Invalidate any prior representations.
I32 sqlite3VdbeMemRealify(CMem *pMem)
{
  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( EIGHT_BYTE_ALIGNMENT(pMem) );

  pMem->u.r = sqlite3VdbeRealValue(pMem);
  pMem->flags = (pMem->flags & ~(3519 | 1024)) | 8;
  return SQLITE_OK;
}

// Compare a floating point value to an integer.  Return true if the two
//values are the same within the precision of the floating point value.
//This function assumes that i was obtained by assignment from r1.
//For some versions of GCC on 32-bit machines, if you do the more obvious
//comparison of "r1==(double)i" you sometimes get an answer of false even
//though the r1 and (double)i values are bit-for-bit the same.
I32 sqlite3RealSameAsInt(F64 r1, I64 i)
{
  I64 sq_t1;
  F64 r2 = ToF64(i);
  if (SqFEq(r1,0.0) || (SqMemCmp(&r1,&r2,8) == 0 && i >= -0x8000000000000 &&
      i < 2251799813685248)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

// Convert a floating point value to its closest integer.  Do so in
//a way that avoids 'outside the range of representable values' warnings
//from UBSAN.
I64 sqlite3RealToI64(F64 r)
{
  if (SqFLt(r,-SqF(0x43DFFFFFFFFFFFFF))) {
    return SMALLEST_INT64;
  }
  if (SqFLt(SqF(0x43DFFFFFFFFFFFFF),r)) {
    return LARGEST_INT64;
  }
  return ToI64(r);
}

//Convert pMem so that it has type MEM_Real or MEM_Int.
//Invalidate any prior representations.
//Every effort is made to force the conversion, even if the input
//is a string that does not look completely like a number.  Convert
//as much of the string as we can and ignore the rest.
I32 sqlite3VdbeMemNumerify(CMem *pMem)
{
  //assert( pMem!=0 );
  if ((pMem->flags & (MEM_Int | MEM_Real | MEM_IntReal | MEM_Null)) == 0) {
    I64 rc;
    I64 ix;
    //assert( (pMem->flags & (MEM_Blob|MEM_Str))!=0 );
    //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
    rc = sqlite3MemRealValueRC(pMem,&pMem->u.r);
    if (((rc & 2) == 0 && sqlite3Atoi64(pMem->z,&ix,pMem->n,pMem->enc) < 2) ||
        sqlite3RealSameAsInt(pMem->u.r,ix = sqlite3RealToI64(pMem->u.r))) {
      pMem->u.i = ix;
      pMem->flags = (pMem->flags & ~(3519 | 1024)) | 4;
    } else {
      pMem->flags = (pMem->flags & ~(3519 | 1024)) | 8;
    }
  }
  //assert( (pMem->flags & (MEM_Int|MEM_Real|MEM_IntReal|MEM_Null))!=0 );
  pMem->flags &= ~(MEM_Str | MEM_Blob | MEM_Zero);
  return SQLITE_OK;
}

//Cast the datatype of the value in pMem according to the affinity
//"aff".  Casting is different from applying affinity in that a cast
//is forced.  In other words, the value is converted into the desired
//affinity even if that results in loss of data.  This routine is
//used (for example) to implement the SQL "cast()" operator.
I32 sqlite3VdbeMemCast(CMem *pMem, U8 aff, U8 encoding)
{
  if (pMem->flags & MEM_Null) {
    return SQLITE_OK;
  }
  switch (aff) {
    case SQLITE_AFF_BLOB:
    {
      // Really a cast to BLOB
      if ((pMem->flags & MEM_Blob) == 0) {
        sqlite3ValueApplyAffinity(pMem,SQLITE_AFF_TEXT,encoding);
        //assert( pMem->flags & MEM_Str || pMem->db->mallocFailed );
        if (pMem->flags & MEM_Str) {
          pMem->flags = (pMem->flags & ~(3519 | 1024)) | 16;
        }
      } else {
        pMem->flags &= ~(MEM_TypeMask & -17);
      }
      break;
    }
    case SQLITE_AFF_NUMERIC:
    {
      sqlite3VdbeMemNumerify(pMem);
      break;
    }
    case SQLITE_AFF_INTEGER:
    {
      sqlite3VdbeMemIntegerify(pMem);
      break;
    }
    case SQLITE_AFF_REAL:
    {
      sqlite3VdbeMemRealify(pMem);
      break;
    }
    default:
    {
      I64 rc;
      //assert( aff==SQLITE_AFF_TEXT );
      //assert( MEM_Str==(MEM_Blob>>3) );
      pMem->flags |= (pMem->flags & MEM_Blob) >> 3;
      sqlite3ValueApplyAffinity(pMem,SQLITE_AFF_TEXT,encoding);
      //assert( pMem->flags & MEM_Str || pMem->db->mallocFailed );
      pMem->flags &= ~(MEM_Int | MEM_Real | MEM_IntReal | MEM_Blob | MEM_Zero);
      if (encoding != SQLITE_UTF8) {
        pMem->n &= -2;
      }
      rc = sqlite3VdbeChangeEncoding(pMem,encoding);
      if (rc) {
        return rc;
      }
      sqlite3VdbeMemZeroTerminateIfAble(pMem);
    }
  }
  return SQLITE_OK;
}

//Initialize bulk memory to be a consistent Mem object.
//The minimum amount of initialization feasible is performed.
U0 sqlite3VdbeMemInit(CMem *pMem, Csqlite3 *db, U16 flags)
{
  //assert( (flags & ~MEM_TypeMask)==0 );
  pMem->flags = flags;
  pMem->db = db;
  pMem->szMalloc = 0;
}

//Delete any previous value and set the value stored in *pMem to NULL.
//This routine calls the Mem.xDel destructor to dispose of values that
//require the destructor.  But it preserves the Mem.zMalloc memory allocation.
//To free all resources, use sqlite3VdbeMemRelease(), which both calls this
//routine to invoke the destructor and deallocates Mem.zMalloc.
//Use this routine to reset the Mem prior to insert a new value.
//Use sqlite3VdbeMemRelease() to complete erase the Mem prior to abandoning it.
U0 sqlite3VdbeMemSetNull(CMem *pMem)
{
  if ((pMem->flags & (32768 | 4096)) != 0) {
    vdbeMemClearExternAndSetNull(pMem);
  } else {
    pMem->flags = MEM_Null;
  }
}

U0 sqlite3ValueSetNull(CMem *p)
{
  sqlite3VdbeMemSetNull(p);
}

I32 sqlite3VdbeMemSetZeroBlob(CMem *pMem, I32 n)
{
  I64 sq_t1;
  I64 nByte;
  if (n > 0) {
    sq_t1 = n;
  } else {
    sq_t1 = 1;
  }
  nByte = sq_t1;
  if (sqlite3VdbeMemGrow(pMem,nByte,0)) {
    return SQLITE_NOMEM_BKPT;
  }
  //assert( pMem->z!=0 );
  //assert( sqlite3DbMallocSize(pMem->db, pMem->z)>=nByte );
  MemSet(pMem->z,0,nByte);
  if (n > 0) {
    pMem->n = n;
  } else {
    pMem->n = 0;
  }
  pMem->flags = MEM_Blob;
  pMem->enc = SQLITE_UTF8;
  return SQLITE_OK;
}

//The pMem is known to contain content that needs to be destroyed prior
//to a value change.  So invoke the destructor, then set the value to
//a 64-bit integer.
U0 vdbeReleaseAndSetInt64(CMem *pMem, I64 val)
{
  sqlite3VdbeMemSetNull(pMem);
  pMem->u.i = val;
  pMem->flags = MEM_Int;
}

//Delete any previous value and set the value stored in *pMem to val,
//manifest type INTEGER.
U0 sqlite3VdbeMemSetInt64(CMem *pMem, I64 val)
{
  if ((pMem->flags & (32768 | 4096)) != 0) {
    vdbeReleaseAndSetInt64(pMem,val);
  } else {
    pMem->u.i = val;
    pMem->flags = MEM_Int;
  }
}

//Set the iIdx'th entry of array aMem[] to contain integer value val.
U0 sqlite3MemSetArrayInt64(CMem *aMem, I32 iIdx, I64 val)
{
  sqlite3VdbeMemSetInt64(&aMem[iIdx],val);
}

// A no-op destructor
U0 sqlite3NoopDestructor(U8 *p)
{
  no_warn p;
}

//Set the value stored in *pMem should already be a NULL.
//Also store a pointer to go with it.
U0 sqlite3VdbeMemSetPointer(CMem *pMem, U8 *pPtr, U8 *zPType, U0 (*xDestructor)(U8 *p0))
{
  //assert( pMem->flags==MEM_Null );
  vdbeMemClear(pMem);
  if (zPType) {
    pMem->u.zPType = zPType;
  } else {
    pMem->u.zPType = "";
  }
  pMem->z = pPtr;
  pMem->flags = MEM_Null | MEM_Dyn | MEM_Subtype | MEM_Term;
  pMem->eSubtype = 'p';
  if (xDestructor) {
    pMem->xDel = xDestructor;
  } else {
    pMem->xDel = &sqlite3NoopDestructor;
  }
}

//Delete any previous value and set the value stored in *pMem to val,
//manifest type REAL.
U0 sqlite3VdbeMemSetDouble(CMem *pMem, F64 val)
{
  sqlite3VdbeMemSetNull(pMem);
  if (!sqlite3IsNaN(val)) {
    pMem->u.r = val;
    pMem->flags = MEM_Real;
  }
}

//Delete any previous value and set the value of pMem to be an
//empty boolean index.
//Return SQLITE_OK on success and SQLITE_NOMEM if a memory allocation
//error occurs.
I32 sqlite3VdbeMemSetRowSet(CMem *pMem)
{
  Csqlite3 *db = pMem->db;
  CRowSet *p;
  //assert( db!=0 );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  sqlite3VdbeMemRelease(pMem);
  p = sqlite3RowSetInit(db);
  if (p == 0) {
    return SQLITE_NOMEM;
  }
  pMem->z = p(U8 *);
  pMem->flags = MEM_Blob | MEM_Dyn;
  pMem->xDel = &sqlite3RowSetDelete;
  return SQLITE_OK;
}

//Return true if the Mem object contains a TEXT or BLOB that is
//too large - whose size exceeds SQLITE_MAX_LENGTH.
I32 sqlite3VdbeMemTooBig(CMem *p)
{
  //assert( p->db!=0 );
  if (p->flags & (MEM_Str | MEM_Blob)) {
    I64 n = p->n;
    if (p->flags & MEM_Zero) {
      n += p->u.nZero;
    }
    return n > p->db->aLimit[SQLITE_LIMIT_LENGTH];
  }
  return 0;
}

//Make an shallow copy of pFrom into pTo.  Prior contents of
//pTo are freed.  The pFrom->z field is not duplicated.  If
//pFrom->z is used, then pTo->z points to the same thing as pFrom->z
//and flags gets srcType (either MEM_Ephem or MEM_Static).
U0 vdbeClrCopy(CMem *pTo, CMem *pFrom, I32 eType)
{
  vdbeMemClearExternAndSetNull(pTo);
  //assert( !VdbeMemDynamic(pTo) );
  sqlite3VdbeMemShallowCopy(pTo,pFrom,eType);
}

U0 sqlite3VdbeMemShallowCopy(CMem *pTo, CMem *pFrom, I32 srcType)
{
  //assert( !sqlite3VdbeMemIsRowSet(pFrom) );
  //assert( pTo->db==pFrom->db );
  if ((pTo->flags & (32768 | 4096)) != 0) {
    vdbeClrCopy(pTo,pFrom,srcType);
    return;
  }
  MemCpy(pTo,pFrom,offset(CMem.db));
  if ((pFrom->flags & MEM_Static) == 0) {
    pTo->flags &= ~(MEM_Dyn | MEM_Static | MEM_Ephem);
    //assert( srcType==MEM_Ephem || srcType==MEM_Static );
    pTo->flags |= srcType;
  }
}

//Make a full copy of pFrom into pTo.  Prior contents of pTo are
//freed before the copy is made.
I32 sqlite3VdbeMemCopy(CMem *pTo, CMem *pFrom)
{
  I64 rc = SQLITE_OK;

  //assert( !sqlite3VdbeMemIsRowSet(pFrom) );
  if ((pTo->flags & (32768 | 4096)) != 0) {
    vdbeMemClearExternAndSetNull(pTo);
  }
  MemCpy(pTo,pFrom,offset(CMem.db));
  pTo->flags &= -4097;
  if (pTo->flags & (MEM_Str | MEM_Blob)) {
    if (0 == (pFrom->flags & MEM_Static)) {
      pTo->flags |= MEM_Ephem;
      rc = sqlite3VdbeMemMakeWriteable(pTo);
    }
  }

  return rc;
}

//Transfer the contents of pFrom to pTo. Any existing value in pTo is
//freed. If pFrom contains ephemeral data, a copy is made.
//pFrom contains an SQL NULL when this routine returns.
U0 sqlite3VdbeMemMove(CMem *pTo, CMem *pFrom)
{
  //assert( pFrom->db==0 || sqlite3_mutex_held(pFrom->db->mutex) );
  //assert( pTo->db==0 || sqlite3_mutex_held(pTo->db->mutex) );
  //assert( pFrom->db==0 || pTo->db==0 || pFrom->db==pTo->db );

  sqlite3VdbeMemRelease(pTo);
  MemCpy(pTo,pFrom,sizeof(CMem));
  pFrom->flags = MEM_Null;
  pFrom->szMalloc = 0;
}

//Change the value of a Mem to be a string or a BLOB.
//The memory management strategy depends on the value of the xDel
//parameter. If the value passed is SQLITE_TRANSIENT, then the
//string is copied into a (possibly existing) buffer managed by the
//Mem structure. Otherwise, any existing buffer is freed and the
//pointer copied.
//If the string is too large (if it exceeds the SQLITE_LIMIT_LENGTH
//size limit) then no memory allocation occurs.  If the string can be
//stored without allocating memory, then it is.  If a memory allocation
//is required to store the string, then value of pMem is unchanged.  In
//either case, SQLITE_TOOBIG is returned.
//The "enc" parameter is the text encoding for the string, or zero
//to store a blob.  If enc not 0 or SQLITE_UTF8 and the string
//begins with a BOM, the BOM is removed.  To retain the BOM on a UTF16
//string, use a non-negative "n" and set enc to SQLITE_UTF8, and
//separately set pMem->enc to the correct encoding after this function
//returns.
//If n is negative and enc is not zero and is set correctly, then the
//string consists of all bytes up to but excluding the first zero
//character.  The n parameter must be non-negative for blobs or if
//enc is not set accurately.
I32 sqlite3VdbeMemSetStr(CMem *pMem, U8 *z, I64 n, U8 enc, U0 (*xDel)(U8 *p0))
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 nByte = n;  //New value for pMem->n
  I64 iLimit;  //Maximum allowed string or blob size
  U16 noreg flags;  //New value for pMem->flags
  I64 xenc;  //Encoding without the ENC_KEEPBOM bit

  //assert( pMem!=0 );
  //assert( pMem->db==0 || sqlite3_mutex_held(pMem->db->mutex) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  xenc = enc & ENC_MASK;
  //assert( xenc!=0 || n>=0 );

  // If z is a NULL pointer, set pMem to contain an SQL NULL.
  if (!z) {
    sqlite3VdbeMemSetNull(pMem);
    return SQLITE_OK;
  }

  if (pMem->db) {
    iLimit = pMem->db->aLimit[SQLITE_LIMIT_LENGTH];
  } else {
    iLimit = SQLITE_MAX_LENGTH;
  }
  if (nByte < 0) {
    //assert( xenc!=0 );
    if (xenc == SQLITE_UTF8) {
      nByte = SqStrLen(z);
    } else {
      for (nByte = 0; nByte <= iLimit && (z[nByte] | z[nByte + 1]); nByte += 2) {
      }
    }
    flags = MEM_Str | MEM_Term;
  } else if (xenc == 0) {
    flags = MEM_Blob;
    xenc = SQLITE_UTF8;
  } else {
    flags = MEM_Str;
  }
  if (nByte > iLimit) {
    if (xDel && xDel != SQLITE_TRANSIENT) {
      if (xDel == &sqlite3RowSetClear) {
        sqlite3DbFree(pMem->db,z);
      } else {
        xDel(z);
      }
    }
    sqlite3VdbeMemSetNull(pMem);
    return sqlite3ErrorToParser(pMem->db,SQLITE_TOOBIG);
  }

  // The following block sets the new values of Mem.z and Mem.xDel. It
  //also sets a flag in local variable "flags" to indicate the memory
  //management (one of MEM_Dyn or MEM_Static).
  if (xDel == SQLITE_TRANSIENT) {
    I64 nAlloc = nByte;
    if (flags & MEM_Term) {
      if (xenc == SQLITE_UTF8) {
        sq_t1 = 1;
      } else {
        sq_t1 = 2;
      }
      nAlloc += sq_t1;
    }

    if (nAlloc > 32) {
      sq_t2 = nAlloc;
    } else {
      sq_t2 = 32;
    }
    if (sqlite3VdbeMemClearAndResize(pMem,SqI32(sq_t2))) {
      return SQLITE_NOMEM_BKPT;
    }
    //assert( pMem->z!=0 );
    MemCpy(pMem->z,z,nAlloc);
  } else {
    sqlite3VdbeMemRelease(pMem);
    pMem->z = z;
    if (xDel == &sqlite3RowSetClear) {
      pMem->zMalloc = pMem->z;
      pMem->szMalloc = sqlite3DbMallocSize(pMem->db,pMem->zMalloc);
    } else {
      pMem->xDel = xDel;
      if (xDel == SQLITE_STATIC) {
        sq_t3 = MEM_Static;
      } else {
        sq_t3 = MEM_Dyn;
      }
      flags |= sq_t3;
    }
  }

  pMem->n = nByte & 0x7fffffff;
  pMem->flags = flags;
  pMem->enc = xenc;

  return SQLITE_OK;
}

// Like sqlite3VdbeMemSetStr() except:
//  enc is always SQLITE_UTF8
//  pMem->db is always non-NULL
I32 sqlite3VdbeMemSetText(CMem *pMem, U8 *z, I64 n, U0 (*xDel)(U8 *p0))
{
  I64 sq_t1;
  I64 nByte = n;  //New value for pMem->n
  U16 noreg flags;

  //assert( pMem!=0 );
  //assert( pMem->db!=0 );
  //assert( sqlite3_mutex_held(pMem->db->mutex) );
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );

  // If z is a NULL pointer, set pMem to contain an SQL NULL.
  if (!z) {
    sqlite3VdbeMemSetNull(pMem);
    return SQLITE_OK;
  }

  if (nByte < 0) {
    nByte = SqStrLen(z);
    flags = MEM_Str | MEM_Term;
  } else {
    flags = MEM_Str;
  }
  if (nByte > pMem->db->aLimit[SQLITE_LIMIT_LENGTH]) {
    if (xDel && xDel != SQLITE_TRANSIENT) {
      if (xDel == &sqlite3RowSetClear) {
        sqlite3DbFree(pMem->db,z);
      } else {
        xDel(z);
      }
    }
    sqlite3VdbeMemSetNull(pMem);
    return sqlite3ErrorToParser(pMem->db,SQLITE_TOOBIG);
  }

  // The following block sets the new values of Mem.z and Mem.xDel. It
  //also sets a flag in local variable "flags" to indicate the memory
  //management (one of MEM_Dyn or MEM_Static).
  if (xDel == SQLITE_TRANSIENT) {
    I64 nAlloc = nByte + 1;

    if (nAlloc > 32) {
      sq_t1 = nAlloc;
    } else {
      sq_t1 = 32;
    }
    if (sqlite3VdbeMemClearAndResize(pMem,SqI32(sq_t1))) {
      return SQLITE_NOMEM_BKPT;
    }
    //assert( pMem->z!=0 );
    MemCpy(pMem->z,z,nByte);
    pMem->z[nByte] = 0;
  } else {
    sqlite3VdbeMemRelease(pMem);
    pMem->z = z;
    if (xDel == &sqlite3RowSetClear) {
      pMem->zMalloc = pMem->z;
      pMem->szMalloc = sqlite3DbMallocSize(pMem->db,pMem->zMalloc);
      pMem->xDel = 0;
    } else if (xDel == SQLITE_STATIC) {
      pMem->xDel = xDel;
      flags |= MEM_Static;
    } else {
      pMem->xDel = xDel;
      flags |= MEM_Dyn;
    }
  }
  pMem->flags = flags;
  pMem->n = nByte & 0x7fffffff;
  pMem->enc = SQLITE_UTF8;
  return SQLITE_OK;
}

//Move data out of a btree key or data field and into a Mem structure.
//The data is payload from the entry that pCur is currently pointing
//to.  offset and amt determine what portion of the data or key to retrieve.
//The result is written into the pMem element.
//The pMem object must have been initialized.  This routine will use
//pMem->zMalloc to hold the content from the btree, if possible.  New
//pMem->zMalloc space will be allocated if necessary.  The calling routine
//is responsible for making sure that the pMem object is eventually
//destroyed.
//If this routine fails for any reason (malloc returns NULL or unable
//to read from the disk) then the pMem is left in an inconsistent state.
I32 sqlite3VdbeMemFromBtree(CBtCursor *pCur, U32 offset_, U32 amt, CMem *pMem)
{
  I64 rc;
  pMem->flags = MEM_Null;
  if (amt >= SQLITE_MAX_ALLOCATION_SIZE) {
    return SQLITE_NOMEM_BKPT;
  }
  if (SqU64(amt + offset_) > sqlite3BtreeMaxRecordSize(pCur)) {
    return sqlite3CorruptError(88178);
  }
  if (SQLITE_OK == (rc = sqlite3VdbeMemClearAndResize(pMem,SqI32((amt + 8) & 0xFFFFFFFF)))) {
    rc = sqlite3BtreePayload(pCur,offset_,amt,pMem->z);
    if (rc == SQLITE_OK) {
      MemSet(pMem->z + amt,0,8);  //Overrun area for malformed records
      pMem->flags = MEM_Blob;
      pMem->n = SqI32(amt);
    } else {
      sqlite3VdbeMemRelease(pMem);
    }
  }
  return rc;
}

I32 sqlite3VdbeMemFromBtreeZeroOffset(CBtCursor *pCur, U32 amt, CMem *pMem)
{
  U32 available = 0;  //Number of bytes available on the local btree page
  I64 rc = SQLITE_OK;  //Return code

  //assert( sqlite3BtreeCursorIsValid(pCur) );
  //assert( !VdbeMemDynamic(pMem) );

  // Note: the calls to BtreeKeyFetch() and DataFetch() below assert()
  //that both the BtShared and database handle mutexes are held.
  //assert( !sqlite3VdbeMemIsRowSet(pMem) );
  pMem->z = sqlite3BtreePayloadFetch(pCur,&available);
  //assert( pMem->z!=0 );

  if (amt <= available) {
    pMem->flags = MEM_Blob | MEM_Ephem;
    pMem->n = SqI32(amt);
  } else {
    rc = sqlite3VdbeMemFromBtree(pCur,0,amt,pMem);
  }

  return rc;
}

//The pVal argument is known to be a value other than NULL.
//Convert it into a string with encoding enc and return a pointer
//to a zero-terminated version of that string.
U8 *valueToText(CMem *pVal, U8 enc)
{
  //assert( pVal!=0 );
  //assert( pVal->db==0 || sqlite3_mutex_held(pVal->db->mutex) );
  //assert( (enc&3)==(enc&~SQLITE_UTF16_ALIGNED) );
  //assert( !sqlite3VdbeMemIsRowSet(pVal) );
  //assert( (pVal->flags & (MEM_Null))==0 );
  if (pVal->flags & (MEM_Blob | MEM_Str)) {
    if (0) {
      return 0;
    }
    pVal->flags |= MEM_Str;
    if (pVal->enc != (enc & -9)) {
      sqlite3VdbeChangeEncoding(pVal,enc & -9);
    }
    if ((enc & SQLITE_UTF16_ALIGNED) != 0 && 1 == (1 & SqI32(SqPtrInt(pVal->z)))) {
      //assert( (pVal->flags & (MEM_Ephem|MEM_Static))!=0 );
      if (sqlite3VdbeMemMakeWriteable(pVal) != SQLITE_OK) {
        return 0;
      }
    }
    sqlite3VdbeMemNulTerminate(pVal);  //IMP: R-31275-44060
  } else {
    sqlite3VdbeMemStringify(pVal,enc,0);
    //assert( 0==(1&SQLITE_PTR_TO_INT(pVal->z)) );
  }
  //assert(pVal->enc==(enc & ~SQLITE_UTF16_ALIGNED) || pVal->db==0
  //              || pVal->db->mallocFailed );
  if (pVal->enc == (enc & -9)) {
    //assert( sqlite3VdbeMemValidStrRep(pVal) );
    return pVal->z;
  } else {
    return 0;
  }
}

// This function is only available internally, it is not part of the
//external API. It works in a similar way to sqlite3_value_text(),
//except the data returned is in the encoding specified by the second
//parameter, which must be one of SQLITE_UTF16BE, SQLITE_UTF16LE or
//SQLITE_UTF8.
//(2006-02-16:)  The enc value can be or-ed with SQLITE_UTF16_ALIGNED.
//If that is the case, then the result must be aligned on an even byte
//boundary.
U8 *sqlite3ValueText(CMem *pVal, U8 enc)
{
  if (!pVal) {
    return 0;
  }
  //assert( pVal->db==0 || sqlite3_mutex_held(pVal->db->mutex) );
  //assert( (enc&3)==(enc&~SQLITE_UTF16_ALIGNED) );
  //assert( !sqlite3VdbeMemIsRowSet(pVal) );
  if ((pVal->flags & (MEM_Str | MEM_Term)) == (MEM_Str | MEM_Term) && pVal->enc == enc) {
    //assert( sqlite3VdbeMemValidStrRep(pVal) );
    return pVal->z;
  }
  if (pVal->flags & MEM_Null) {
    return 0;
  }
  return valueToText(pVal,enc);
}

// Return true if sqlit3_value object pVal is a string or blob value
//that uses the destructor specified in the second argument.
//TODO:  Maybe someday promote this interface into a published API so
//that third-party extensions can get access to it?
I32 sqlite3ValueIsOfClass(CMem *pVal, U0 (*xFree)(U8 *p0))
{
  if (pVal != 0 && (pVal->flags & (2 | 16)) != 0 && (pVal->flags & MEM_Dyn) != 0 &&
      pVal->xDel == xFree) {
    return 1;
  } else {
    return 0;
  }
}

//Create a new sqlite3_value object.
CMem *sqlite3ValueNew(Csqlite3 *db)
{
  CMem *p = sqlite3DbMallocZero(db,sizeof(CMem));
  if (p) {
    p->flags = MEM_Null;
    p->db = db;
  }
  return p;
}

//Allocate and return a pointer to a new sqlite3_value object. If
//the second argument to this function is NULL, the object is allocated
//by calling sqlite3ValueNew().
//Otherwise, if the second argument is non-zero, then this function is
//being called indirectly by sqlite3Stat4ProbeSetValue(). If it has not
//already been allocated, allocate the UnpackedRecord structure that
//that function will return to its caller here. Then return a pointer to
//an sqlite3_value within the UnpackedRecord.a[] array.
CMem *valueNew(Csqlite3 *db, CValueNewStat4Ctx *p)
{
  // defined(SQLITE_ENABLE_STAT4)
  no_warn p;
  return sqlite3ValueNew(db);
}

//Extract a value from the supplied expression in the manner described
//above sqlite3ValueFromExpr(). Allocate the sqlite3_value object
//using valueNew().
//If pCtx is NULL and an error occurs after the sqlite3_value object
//has been allocated, it is freed before returning. Or, if pCtx is not
//NULL, it is assumed that the caller will free any allocated object
//in all cases.
I32 valueFromExpr(Csqlite3 *db, CExpr *pExpr, U8 enc, U8 affinity, CMem **ppVal,
    CValueNewStat4Ctx *pCtx)
{
  I64 op;
  U8 *zVal = 0;
  CMem *pVal = 0;
  I64 negInt = 1;
  U8 *zNeg = "";
  I64 rc = SQLITE_OK;

  //assert( pExpr!=0 );
  while ((op = pExpr->op) == SQTK_UPLUS || op == SQTK_SPAN) {
    pExpr = pExpr->pLeft;
  }
  if (op == SQTK_REGISTER) {
    op = pExpr->op2;
  }

  // Compressed expressions only appear when parsing the DEFAULT clause
  //on a table column definition, and hence only when pCtx==0.  This
  //check ensures that an EP_TokenOnly expression is never passed down
  //into valueFromFunction().
  //assert( (pExpr->flags & EP_TokenOnly)==0 || pCtx==0 );

  if (op == SQTK_CAST) {
    I64 aff;
    //assert( !ExprHasProperty(pExpr, EP_IntValue) );
    aff = sqlite3AffinityType(pExpr->u.zToken,0);
    rc = valueFromExpr(db,pExpr->pLeft,enc,SQLITE_AFF_BLOB,ppVal,pCtx);
    if (*ppVal) {
      // zero-blobs only come from functions, not literal values.  And
      //functions are only processed under STAT4
      //assert( (ppVal[0][0].flags & MEM_Zero)==0 );
      sqlite3VdbeMemCast(*ppVal,aff,enc);
      sqlite3ValueApplyAffinity(*ppVal,affinity,enc);
    }
    return rc;
  }

  // Handle negative integers in a single step.  This is needed in the
  //case when the value is -9223372036854775808. Except - do not do this
  //for hexadecimal literals.
  if (op == SQTK_UMINUS) {
    CExpr *pLeft = pExpr->pLeft;
    if (pLeft->op == SQTK_INTEGER || pLeft->op == SQTK_FLOAT) {
      if ((pLeft->flags & 2048) != 0 || pLeft->u.zToken[0] != '0' ||
          (pLeft->u.zToken[1] & -33) != 'X') {
        pExpr = pLeft;
        op = pExpr->op;
        negInt = -1;
        zNeg = "-";
      }
    }
  }

  if (op == SQTK_STRING || op == SQTK_FLOAT || op == SQTK_INTEGER) {
    pVal = valueNew(db,pCtx);
    if (pVal == 0) {
      goto no_mem;
    }
    if ((pExpr->flags & 2048) != 0) {
      sqlite3VdbeMemSetInt64(pVal,pExpr->u.iValue*negInt);
    } else {
      I64 iVal;
      if (op == SQTK_INTEGER && 0 == sqlite3DecOrHexToI64(pExpr->u.zToken,&iVal)) {
        sqlite3VdbeMemSetInt64(pVal,iVal*negInt);
      } else {
        zVal = sqlite3MPrintf(db,"%s%s",zNeg,pExpr->u.zToken);
        if (zVal == 0) {
          goto no_mem;
        }
        sqlite3ValueSetStr(pVal,-1,zVal,SQLITE_UTF8,&sqlite3RowSetClear);
        if (op == SQTK_FLOAT) {
          //assert( pVal && pVal->z && pVal->flags==(MEM_Str|MEM_Term) );
          sqlite3AtoF(pVal->z,&pVal->u.r);
          pVal->flags = MEM_Real;
        }
      }
    }
    if (affinity == SQLITE_AFF_BLOB) {
      if (op == SQTK_INTEGER) {
        // This case is required by -9223372036854775808 and other strings
        //that look like integers but cannot be handled by the
        //sqlite3DecOrHexToI64() call above.
        sqlite3ValueApplyAffinity(pVal,SQLITE_AFF_NUMERIC,SQLITE_UTF8);
      }
    } else {
      sqlite3ValueApplyAffinity(pVal,affinity,SQLITE_UTF8);
    }
    //assert( (pVal->flags & MEM_IntReal)==0 );
    if (pVal->flags & (MEM_Int | MEM_IntReal | MEM_Real)) {
      pVal->flags &= -3;
    }
    if (enc != SQLITE_UTF8) {
      rc = sqlite3VdbeChangeEncoding(pVal,enc);
    }
  } else if (op == SQTK_UMINUS) {
    // This branch happens for multiple negative signs.  Ex: -(-5)
    if (SQLITE_OK == valueFromExpr(db,pExpr->pLeft,enc,affinity,&pVal,pCtx) && pVal != 0) {
      sqlite3VdbeMemNumerify(pVal);
      if (pVal->flags & MEM_Real) {
        pVal->u.r = -pVal->u.r;
      } else if (pVal->u.i == SMALLEST_INT64) {
        pVal->u.r = -SqF(0xC3E0000000000000);

        pVal->flags = (pVal->flags & ~(3519 | 1024)) | 8;
      } else {
        pVal->u.i = -pVal->u.i;
      }
      sqlite3ValueApplyAffinity(pVal,affinity,enc);
    }
  } else if (op == SQTK_NULL) {
    pVal = valueNew(db,pCtx);
    if (pVal == 0) {
      goto no_mem;
    }
    sqlite3VdbeMemSetNull(pVal);
  } else if (op == SQTK_BLOB) {
    I64 nVal;
    //assert( !ExprHasProperty(pExpr, EP_IntValue) );
    //assert( pExpr->u.zToken[0]=='x' || pExpr->u.zToken[0]=='X' );
    //assert( pExpr->u.zToken[1]=='\'' );
    pVal = valueNew(db,pCtx);
    if (!pVal) {
      goto no_mem;
    }
    zVal = &pExpr->u.zToken[2];
    nVal = sqlite3Strlen30(zVal) - 1;
    //assert( zVal[nVal]=='\'' );
    sqlite3VdbeMemSetStr(pVal,sqlite3HexToBlob(db,zVal,nVal),nVal/2,0,&sqlite3RowSetClear);
    pVal->enc = enc;
  } else if (op == SQTK_TRUEFALSE) {
    //assert( !ExprHasProperty(pExpr, EP_IntValue) );
    pVal = valueNew(db,pCtx);
    if (pVal) {
      pVal->flags = MEM_Int;
      pVal->u.i = pExpr->u.zToken[4] == 0;
      sqlite3ValueApplyAffinity(pVal,affinity,enc);
    }
  }

  *ppVal = pVal;
  return rc;

no_mem:

  sqlite3OomFault(db);
  sqlite3DbFree(db,zVal);
  //assert( *ppVal==0 );

  //assert( pCtx==0 );
  sqlite3ValueFree(pVal);
  return SQLITE_NOMEM_BKPT;
}

//Create a new sqlite3_value object, containing the value of pExpr.
//This only works for very simple expressions that consist of one constant
//token (i.e. "5", "5.1", "'a string'"). If the expression can
//be converted directly into a value, then the value is allocated and
//a pointer written to *ppVal. The caller is responsible for deallocating
//the value by passing it to sqlite3ValueFree() later on. If the expression
//cannot be converted to a value, then *ppVal is set to NULL.
I32 sqlite3ValueFromExpr(Csqlite3 *db, CExpr *pExpr, U8 enc, U8 affinity, CMem **ppVal)
{
  I64 rc = SQLITE_OK;
  CMem *pVal = 0;
  if (pExpr) {
    rc = valueFromExpr(db,pExpr,enc,affinity,&pVal,0);
    if (rc == SQLITE_OK && pVal && affinity == SQLITE_AFF_REAL && (pVal->flags & MEM_Int) &&
        (pVal->u.i < -0x800000000000 || pVal->u.i > 140737488355327)) {
      // If the integer value is too large to fit in a 6-byte integer and
      //the affinity is REAL, convert it to a real value now. In most
      //cases an OP_RealAffinity opcode will be used to convert the
      //value to an actual real, but this opcode is omitted if the values
      //are being read directly from a table in order to create an index
      //key. It is important to get a "real" real value for the larger
      //magnitude integer values so that comparisons work correctly -
      //SQLite by default will convert real values to integers before
      //doing the comparison, which is different from converting to real
      //first.
      sqlite3VdbeMemRealify(pVal);
    }
  }
  *ppVal = pVal;
  return rc;
}

//Change the string value of an sqlite3_value object
U0 sqlite3ValueSetStr(CMem *v, I32 n, U8 *z, U8 enc, U0 (*xDel)(U8 *p0))
{
  if (v) {
    sqlite3VdbeMemSetStr(v,z,n,enc,xDel);
  }
}

//Free an sqlite3_value object
U0 sqlite3ValueFree(CMem *v)
{
  if (!v) {
    return;
  }
  sqlite3VdbeMemRelease(v);
  sqlite3DbFreeNN(v->db,v);
}

//The sqlite3ValueBytes() routine returns the number of bytes in the
//sqlite3_value object assuming that it uses the encoding "enc".
//The valueBytes() routine is a helper function.
I32 valueBytes(CMem *pVal, U8 enc)
{
  if (valueToText(pVal,enc) != 0) {
    return pVal->n;
  }
  return 0;
}

I32 sqlite3ValueBytes(CMem *pVal, U8 enc)
{
  CMem *p = pVal;
  //assert( (p->flags & MEM_Null)==0 || (p->flags & (MEM_Str|MEM_Blob))==0 );
  if ((p->flags & MEM_Str) != 0 && pVal->enc == enc) {
    return p->n;
  }
  if ((p->flags & MEM_Str) != 0 && enc != SQLITE_UTF8 && pVal->enc != SQLITE_UTF8) {
    return p->n;
  }
  if ((p->flags & MEM_Blob) != 0) {
    if (p->flags & MEM_Zero) {
      return p->n + p->u.nZero;
    } else {
      return p->n;
    }
  }
  if (p->flags & MEM_Null) {
    return 0;
  }
  return valueBytes(pVal,enc);
}
;;

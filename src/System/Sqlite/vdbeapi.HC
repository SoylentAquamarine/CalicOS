//vdbeapi.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U16 azExplainColNames16data[60]=
{
 'a','d','d','r',0,'o','p','c','o','d','e',0,'p','1',0,'p','2',0,'p','3',0,'p','4',0,'p','5',0,
 'c','o','m','m','e','n','t',0,'i','d',0,'p','a','r','e','n','t',0,'n','o','t','u','s','e','d',
 0,'d','e','t','a','i','l',0};
U8 *azExplainColNames8[12]=
{
 "addr","opcode","p1","p2","p3","p4","p5","comment","id","parent","notused","detail"};
CMem columnNullValue_nullMem;
U8 iExplainColNames16[12]=
{
 0,5,12,15,18,21,24,27,35,38,45,53};
U8 sqlite3_value_type_aType[64]=
{
 SQLITE_BLOB,SQLITE_NULL,SQLITE_TEXT,SQLITE_NULL,SQLITE_INTEGER,SQLITE_NULL,SQLITE_INTEGER,
 SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_INTEGER,SQLITE_NULL,
 SQLITE_INTEGER,SQLITE_NULL,SQLITE_BLOB,SQLITE_NULL,SQLITE_TEXT,SQLITE_NULL,SQLITE_INTEGER,
 SQLITE_NULL,SQLITE_INTEGER,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,
 SQLITE_INTEGER,SQLITE_NULL,SQLITE_INTEGER,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,
 SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,
 SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_BLOB,
 SQLITE_NULL,SQLITE_TEXT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,
 SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,SQLITE_NULL,SQLITE_FLOAT,
 SQLITE_NULL};

//Check on a Vdbe to make sure it has not been finalized.  Log
//an error and return true if it has been finalized (or is otherwise
//invalid).  Return false if it is ok.
I32 vdbeSafety(CVdbe *p)
{
  if (p->db == 0) {
    sqlite3_log(SQLITE_MISUSE,"API called with finalized prepared statement");
    return 1;
  } else {
    return 0;
  }
}

I32 vdbeSafetyNotNull(CVdbe *p)
{
  if (p == 0) {
    sqlite3_log(SQLITE_MISUSE,"API called with NULL prepared statement");
    return 1;
  } else {
    return vdbeSafety(p);
  }
}

//The following routine destroys a virtual machine that is created by
//the sqlite3_compile() routine. The integer returned is an SQLITE_
//success/failure code that describes the result of executing the virtual
//machine.
//This routine sets the error code and string returned by
//sqlite3_errcode(), sqlite3_errmsg() and sqlite3_errmsg16().
I32 sqi_sqlite3_finalize(Csqlite3_stmt *pStmt)
{
  I64 rc;
  if (pStmt == 0) {
    // IMPLEMENTATION-OF: R-57228-12904 Invoking sqlite3_finalize() on a NULL
    //pointer is a harmless no-op.
    rc = SQLITE_OK;
  } else {
    CVdbe *v = pStmt(CVdbe *);
    Csqlite3 *db = v->db;
    if (vdbeSafety(v)) {
      return sqlite3MisuseError(94998);
    }

    //assert( v->eVdbeState>=VDBE_READY_STATE );
    rc = sqlite3VdbeReset(v);
    sqlite3VdbeDelete(v);
    rc = sqlite3ApiExit(db,rc);
    sqlite3LeaveMutexAndCloseZombie(db);
  }
  return rc;
}

//Terminate the current execution of an SQL statement and reset it
//back to its starting state so that it can be reused. A success code from
//the prior execution is returned.
//This routine sets the error code and string returned by
//sqlite3_errcode(), sqlite3_errmsg() and sqlite3_errmsg16().
I32 sqi_sqlite3_reset(Csqlite3_stmt *pStmt)
{
  I64 rc;
  if (pStmt == 0) {
    rc = SQLITE_OK;
  } else {
    CVdbe *v = pStmt(CVdbe *);
    Csqlite3 *db = v->db;
    rc = sqlite3VdbeReset(v);
    sqlite3VdbeRewind(v);
    //assert( (rc & (db->errMask))==rc );
    rc = sqlite3ApiExit(db,rc);
  }
  return rc;
}

//Set all the parameters in the compiled SQL statement to NULL.
I32 sqlite3_clear_bindings(Csqlite3_stmt *pStmt)
{
  I64 sq_t1;
  I64 i;
  I64 rc = SQLITE_OK;
  CVdbe *p = pStmt(CVdbe *);
  U32 noreg maskSmallInt = 0;  //Bitmask of bindings with value 0 or 1

  for (i = 0; i < p->nVar; i++) {
    CMem *pVar = &p->aVar[i];
    if ((pVar->flags & MEM_Int) != 0 && pVar->u.i >= 0 && pVar->u.i <= 1) {
      if (i >= 31) {
        sq_t1 = 0x80000000;
      } else {
        sq_t1 = (1 << i) & 0xFFFFFFFF;
      }
      maskSmallInt |= sq_t1;
    }
    sqlite3VdbeMemRelease(pVar);
    pVar->flags = MEM_Null;
  }
  //assert( (p->prepFlags & SQLITE_PREPARE_SAVESQL)!=0 || p->expmask==0 );
  if ((p->expmask & (~p->smimask & 0xFFFFFFFF)) != 0 || (p->smimask & maskSmallInt) != 0) {
    p->expired = 1;
  }
  return rc;
}

U8 *sqlite3_value_blob(CMem *pVal)
{
  CMem *p = pVal;
  if (p->flags & (MEM_Blob | MEM_Str)) {
    if (0 != SQLITE_OK) {
      //assert( p->flags==MEM_Null && p->z==0 );
      return 0;
    }
    p->flags |= MEM_Blob;
    if (p->n) {
      return p->z;
    }
    return 0;
  } else {
    return sqlite3_value_text(pVal);
  }
}

I32 sqlite3_value_bytes(CMem *pVal)
{
  return sqlite3ValueBytes(pVal,SQLITE_UTF8);
}

I32 sqlite3_value_bytes16(CMem *pVal)
{
  return sqlite3ValueBytes(pVal,SQLITE_UTF16NATIVE);
}

F64 sqlite3_value_double(CMem *pVal)
{
  return sqlite3VdbeRealValue(pVal);
}

I32 sqlite3_value_int(CMem *pVal)
{
  return SqI32(sqlite3VdbeIntValue(pVal));
}

I64 sqlite3_value_int64(CMem *pVal)
{
  return sqlite3VdbeIntValue(pVal);
}

U32 sqlite3_value_subtype(CMem *pVal)
{
  I64 sq_t1;
  CMem *pMem = pVal;
  if (pMem->flags & MEM_Subtype) {
    sq_t1 = pMem->eSubtype;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

U8 *sqlite3_value_pointer(CMem *pVal, U8 *zPType)
{
  CMem *p = pVal;
  if ((p->flags & (MEM_TypeMask | MEM_Term | MEM_Subtype)) == (MEM_Null | MEM_Term | MEM_Subtype) &&
      zPType != 0 && p->eSubtype == 'p' && SqStrCmp(p->u.zPType,zPType) == 0) {
    return p->z;
  } else {
    return 0;
  }
}

U8 *sqlite3_value_text(CMem *pVal)
{
  return sqlite3ValueText(pVal,SQLITE_UTF8);
}

// EVIDENCE-OF: R-12793-43283 Every value in SQLite has one of five
//fundamental datatypes: 64-bit signed integer 64-bit IEEE floating
//point number string BLOB NULL
I32 sqlite3_value_type(CMem *pVal)
{
  return sqlite3_value_type_aType[pVal->flags & MEM_AffMask];
}

I32 sqlite3_value_encoding(CMem *pVal)
{
  return pVal->enc;
}

// Return true if a parameter to xUpdate represents an unchanged column
I32 sqlite3_value_nochange(CMem *pVal)
{
  return (pVal->flags & (MEM_Null | MEM_Zero)) == (MEM_Null | MEM_Zero);
}

// Return true if a parameter value originated from an sqlite3_bind()
I32 sqlite3_value_frombind(CMem *pVal)
{
  return (pVal->flags & MEM_FromBind) != 0;
}

// Make a copy of an sqlite3_value object
CMem *sqlite3_value_dup(CMem *pOrig)
{
  CMem *pNew;
  if (pOrig == 0) {
    return 0;
  }
  pNew = sqlite3_malloc(sizeof(CMem));
  if (pNew == 0) {
    return 0;
  }
  MemSet(pNew,0,sizeof(CMem));
  MemCpy(pNew,pOrig,offset(CMem.db));
  pNew->flags &= -4097;
  pNew->db = 0;
  if (pNew->flags & (MEM_Str | MEM_Blob)) {
    pNew->flags &= ~(MEM_Static | MEM_Dyn);
    pNew->flags |= MEM_Ephem;
    if (sqlite3VdbeMemMakeWriteable(pNew) != SQLITE_OK) {
      sqlite3ValueFree(pNew);
      pNew = 0;
    }
  } else if (pNew->flags & MEM_Null) {
    // Do not duplicate pointer values
    pNew->flags &= ~(MEM_Term | MEM_Subtype);
  }
  return pNew;
}

// Destroy an sqlite3_value object previously obtained from
//sqlite3_value_dup().
U0 sqlite3_value_free(CMem *pOld)
{
  sqlite3ValueFree(pOld);
}

U0 setResultStrOrError(Csqlite3_context *pCtx, U8 *z, I32 n, U8 enc, U0 (*xDel)(U8 *p0))
{
  CMem *pOut = pCtx->pOut;
  I64 rc;
  if (enc == SQLITE_UTF8) {
    rc = sqlite3VdbeMemSetText(pOut,z,n,xDel);
  } else if (enc == SQLITE_UTF8_ZT) {
    // It is usually considered improper to assert() on an input. However,
    //the following assert() is checking for inputs that are documented
    //to result in undefined behavior.
    //assert( z==0
    //         || n<0
    //         || n>pOut->db->aLimit[SQLITE_LIMIT_LENGTH]
    //         || z[n]==0
    //    );
    rc = sqlite3VdbeMemSetText(pOut,z,n,xDel);
    pOut->flags |= MEM_Term;
  } else {
    rc = sqlite3VdbeMemSetStr(pOut,z,n,enc,xDel);
  }
  if (rc) {
    if (rc == SQLITE_TOOBIG) {
      sqlite3_result_error_toobig(pCtx);
    } else {
      // The only errors possible from sqlite3VdbeMemSetStr are
      //SQLITE_TOOBIG and SQLITE_NOMEM
      //assert( rc==SQLITE_NOMEM );
      sqlite3_result_error_nomem(pCtx);
    }
    return;
  }
  sqlite3VdbeChangeEncoding(pOut,pCtx->enc);
  if (sqlite3VdbeMemTooBig(pOut)) {
    sqlite3_result_error_toobig(pCtx);
  }
}

I32 invokeValueDestructor(U8 *p, U0 (*xDel)(U8 *p0), Csqlite3_context *pCtx)
{
  //assert( xDel!=SQLITE_DYNAMIC );
  if (xDel == 0) {
    // noop
  } else if (xDel == SQLITE_TRANSIENT) {
    // noop
  } else {
    xDel(p);
  }

  //assert( pCtx!=0 );
  sqlite3_result_error_toobig(pCtx);
  return SQLITE_TOOBIG;
}

U0 sqlite3_result_blob(Csqlite3_context *pCtx, U8 *z, I32 n, U0 (*xDel)(U8 *p0))
{
  //assert( n>=0 );
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  setResultStrOrError(pCtx,z,n,0,xDel);
}

U0 sqlite3_result_blob64(Csqlite3_context *pCtx, U8 *z, U64 n, U0 (*xDel)(U8 *p0))
{
  //assert( xDel!=SQLITE_DYNAMIC );

  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  if (n > 0x7fffffff) {
    invokeValueDestructor(z,xDel,pCtx);
  } else {
    setResultStrOrError(pCtx,z,SqI32(n),0,xDel);
  }
}

U0 sqlite3_result_double(Csqlite3_context *pCtx, F64 rVal)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemSetDouble(pCtx->pOut,rVal);
}

U0 sqlite3_result_error(Csqlite3_context *pCtx, U8 *z, I32 n)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  pCtx->isError = SQLITE_ERROR;
  sqlite3VdbeMemSetStr(pCtx->pOut,z,n,SQLITE_UTF8,SQLITE_TRANSIENT);
}

U0 sqlite3_result_int(Csqlite3_context *pCtx, I32 iVal)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemSetInt64(pCtx->pOut,iVal);
}

U0 sqlite3_result_int64(Csqlite3_context *pCtx, I64 iVal)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemSetInt64(pCtx->pOut,iVal);
}

U0 sqlite3_result_null(Csqlite3_context *pCtx)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemSetNull(pCtx->pOut);
}

U0 sqlite3_result_pointer(Csqlite3_context *pCtx, U8 *pPtr, U8 *zPType, U0 (*xDestructor)(U8 *p0))
{
  CMem *pOut;

  pOut = pCtx->pOut;
  //assert( sqlite3_mutex_held(pOut->db->mutex) );
  sqlite3VdbeMemRelease(pOut);
  pOut->flags = MEM_Null;
  sqlite3VdbeMemSetPointer(pOut,pPtr,zPType,xDestructor);
}

U0 sqlite3_result_subtype(Csqlite3_context *pCtx, U32 eSubtype)
{
  CMem *pOut;

  // SQLITE_STRICT_SUBTYPE
  pOut = pCtx->pOut;
  //assert( sqlite3_mutex_held(pOut->db->mutex) );
  pOut->eSubtype = eSubtype & 0xff;
  pOut->flags |= MEM_Subtype;
}

U0 sqlite3_result_text(Csqlite3_context *pCtx, U8 *z, I32 n, U0 (*xDel)(U8 *p0))
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  setResultStrOrError(pCtx,z,n,SQLITE_UTF8,xDel);
}

U0 sqlite3_result_text64(Csqlite3_context *pCtx, U8 *z, U64 n, U0 (*xDel)(U8 *p0), U8 enc)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  //assert( xDel!=SQLITE_DYNAMIC );
  if (enc != SQLITE_UTF8 && enc != SQLITE_UTF8_ZT) {
    if (enc == SQLITE_UTF16) {
      enc = SQLITE_UTF16NATIVE;
    }
    n &= 0xFFFFFFFFFFFFFFFE;
  }
  if (n > 0x7fffffff) {
    invokeValueDestructor(z,xDel,pCtx);
  } else {
    setResultStrOrError(pCtx,z,SqI32(n),enc,xDel);
    sqlite3VdbeMemZeroTerminateIfAble(pCtx->pOut);
  }
}

U0 sqlite3_result_value(Csqlite3_context *pCtx, CMem *pValue)
{
  CMem *pOut;

  pOut = pCtx->pOut;
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemCopy(pOut,pValue);
  sqlite3VdbeChangeEncoding(pOut,pCtx->enc);
  if (sqlite3VdbeMemTooBig(pOut)) {
    sqlite3_result_error_toobig(pCtx);
  }
}

U0 sqlite3_result_zeroblob(Csqlite3_context *pCtx, I32 n)
{
  I64 sq_t1;
  if (n > 0) {
    sq_t1 = n;
  } else {
    sq_t1 = 0;
  }
  sqlite3_result_zeroblob64(pCtx,sq_t1);
}

I32 sqlite3_result_zeroblob64(Csqlite3_context *pCtx, U64 n)
{
  CMem *pOut;

  pOut = pCtx->pOut;
  //assert( sqlite3_mutex_held(pOut->db->mutex) );
  if (n > pOut->db->aLimit[SQLITE_LIMIT_LENGTH]) {
    sqlite3_result_error_toobig(pCtx);
    return SQLITE_TOOBIG;
  }

  return sqlite3VdbeMemSetZeroBlob(pCtx->pOut,SqI32(n));
}

U0 sqlite3_result_error_code(Csqlite3_context *pCtx, I32 errCode)
{
  if (errCode) {
    pCtx->isError = errCode;
  } else {
    pCtx->isError = -1;
  }

  if (pCtx->pOut->flags & MEM_Null) {
    setResultStrOrError(pCtx,sqlite3ErrStr(errCode),-1,SQLITE_UTF8,SQLITE_STATIC);
  }
}

// Cause the SQL function to raise an SQLITE_TOOBIG error.
U0 sqlite3_result_error_toobig(Csqlite3_context *pCtx)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  pCtx->isError = SQLITE_TOOBIG;
  sqlite3VdbeMemSetStr(pCtx->pOut,"string or blob too big",-1,SQLITE_UTF8,SQLITE_STATIC);
}

// Cause the SQL function to raise an SQLITE_NOMEM error.
U0 sqlite3_result_error_nomem(Csqlite3_context *pCtx)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  sqlite3VdbeMemSetNull(pCtx->pOut);
  pCtx->isError = SQLITE_NOMEM_BKPT;
  sqlite3OomFault(pCtx->pOut->db);
}

// Make the return value of the SQL function or virtual table pCtx
//be the content of the sqlite3_str object pStr.  The eOwn flag
//determines ownership of the sqlite3_str object and its content.
//   eOwn             Ownership transfer
//   -------------    ------------------------------------------------
//   SQLITE_COPY      The SQL function returns a copy the sqlite3_str
//                    content and leaves the sqlite3_str object itself
//                    unchanged.
//   SQLITE_XFER      The content of the sqlite3_str is transferred to
//                    the SQL function and the SQL function takes
//                    responsibility for freeing that content when it is
//                    no longer needed.  The sqlite3_str object is reset
//                    to an empty string.
//   SQLITE_FINISH    Like SQLITE_XFER except that the pStr is also
//                    freed using sqlite3_str_free().
U0 sqlite3_result_str(Csqlite3_context *pCtx, Csqlite3_str *pStr, I32 eOwn)
{
  if (pStr->accError == 0) {
    if (pStr->nChar == 0) {
      setResultStrOrError(pCtx,"",0,SQLITE_UTF8_ZT,SQLITE_STATIC);
      sqlite3_str_reset(pStr);
    } else {
      U8 *zText = sqlite3_str_value(pStr);
      // Only internal code has the ability to capture a pointer to
      //an sqlite3_str object that uses static buffer.  And none of
      //those internal use cases every invoke the sqlite3_result_str()
      //interface on a static-buffer sqlite3_str.  Should this change
      //in the future, the following assert() will let us know.
      //assert( isMalloced(pStr) );
      if (eOwn == SQLITE_COPY) {
        setResultStrOrError(pCtx,zText,SqI32(pStr->nChar),SQLITE_UTF8,SQLITE_TRANSIENT);
      } else {
        setResultStrOrError(pCtx,zText,SqI32(pStr->nChar),SQLITE_UTF8_ZT,&sqlite3RowSetClear);
        sqlite3StrAccumInit(pStr,pStr->db,0,0,SqI32(pStr->mxAlloc));
      }
    }
  } else if (pStr->accError == SQLITE_NOMEM) {
    sqlite3_result_error_nomem(pCtx);
  } else {
    //assert( pStr->accError==SQLITE_TOOBIG );
    sqlite3_result_error_toobig(pCtx);
  }
  if (eOwn == SQLITE_FINISH) {
    sqlite3_str_free(pStr);
  }
}

// Force the INT64 value currently stored as the result to be
//a MEM_IntReal value.  See the SQLITE_TESTCTRL_RESULT_INTREAL
//test-control.
U0 sqlite3ResultIntReal(Csqlite3_context *pCtx)
{
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );
  if (pCtx->pOut->flags & MEM_Int) {
    pCtx->pOut->flags &= -5;
    pCtx->pOut->flags |= MEM_IntReal;
  }
}

//This function is called after a transaction has been committed. It
//invokes callbacks registered with sqlite3_wal_hook() as required.
I32 doWalCallbacks(Csqlite3 *db)
{
  I64 rc = SQLITE_OK;

  no_warn db;
  return rc;
}

//Execute the statement pStmt, either until a row of data is ready, the
//statement is completely executed or an error occurs.
//This routine implements the bulk of the logic behind the sqlite_step()
//API.  The only thing omitted is the automatic recompile if a
//schema change has occurred.  That detail is handled by the
//outer sqlite3_step() wrapper procedure.
I32 sqlite3Step(CVdbe *p)
{
  Csqlite3 *db;
  I64 rc;

  //assert(p);
  db = p->db;
  if (p->eVdbeState != VDBE_RUN_STATE) {
restart_step:
    if (p->eVdbeState == VDBE_READY_STATE) {
      if (p->expired) {
        p->rc = SQLITE_SCHEMA;
        rc = SQLITE_ERROR;
        if ((p->prepFlags & SQLITE_PREPARE_SAVESQL) != 0) {
          // If this statement was prepared using saved SQL and an
          //error has occurred, then return the error code in p->rc to the
          //caller. Set the error code in the database handle to the same
          //value.
          rc = sqlite3VdbeTransferError(p);
        }
        goto end_of_step;
      }

      // If there are no other statements currently running, then
      //reset the interrupt flag.  This prevents a call to sqlite3_interrupt
      //from interrupting a statement that has not yet started.
      if (db->nVdbeActive == 0) {
        db->u1.isInterrupted = 0;
      }

      //assert( db->nVdbeWrite>0 || db->autoCommit==0
      //          || ((db->nDeferredCons + db->nDeferredImmCons)==0)
      //      );

      db->nVdbeActive++;
      if (p->readOnly == 0) {
        db->nVdbeWrite++;
      }
      if (p->bIsReader) {
        db->nVdbeRead++;
      }
      p->pc = 0;
      p->eVdbeState = VDBE_RUN_STATE;
    } else if (p->eVdbeState == 3) {
      // We used to require that sqlite3_reset() be called before retrying
      //sqlite3_step() after any error or after SQLITE_DONE.  But beginning
      //with version 3.7.0, we changed this so that sqlite3_reset() would
      //be called automatically instead of throwing the SQLITE_MISUSE error.
      //This "automatic-reset" change is not technically an incompatibility,
      //since any application that receives an SQLITE_MISUSE is broken by
      //definition.

      //Nevertheless, some published applications that were originally written
      //for version 3.6.23 or earlier do in fact depend on SQLITE_MISUSE
      //returns, and those were broken by the automatic-reset change.  As a
      //a work-around, the SQLITE_OMIT_AUTORESET compile-time restores the
      //legacy behavior of returning SQLITE_MISUSE for cases where the
      //previous sqlite3_step() returned something other than a SQLITE_LOCKED
      //or SQLITE_BUSY error.

      sqi_sqlite3_reset(p(Csqlite3_stmt *));
      //assert( p->eVdbeState==VDBE_READY_STATE );
      goto restart_step;
    }
  }

  if (p->explain) {
    rc = sqlite3VdbeList(p);
  } else {
    // SQLITE_OMIT_EXPLAIN
    db->nVdbeExec++;
    rc = sqlite3VdbeExec(p);
    db->nVdbeExec--;
  }

  if (rc == SQLITE_ROW) {
    //assert( p->rc==SQLITE_OK );
    //assert( db->mallocFailed==0 );
    db->errCode = SQLITE_ROW;
    return SQLITE_ROW;
  } else {
    p->pResultRow = 0;
    if (rc == SQLITE_DONE && db->autoCommit) {
      //assert( p->rc==SQLITE_OK );
      p->rc = doWalCallbacks(db);
      if (p->rc != SQLITE_OK) {
        rc = SQLITE_ERROR;
      }
    } else if (rc != SQLITE_DONE && (p->prepFlags & SQLITE_PREPARE_SAVESQL) != 0) {
      // If this statement was prepared using saved SQL and an
      //error has occurred, then return the error code in p->rc to the
      //caller. Set the error code in the database handle to the same value.
      rc = sqlite3VdbeTransferError(p);
    }
  }

  db->errCode = rc;
  if (SQLITE_NOMEM == sqlite3ApiExit(p->db,p->rc)) {
    p->rc = SQLITE_NOMEM_BKPT;
    if ((p->prepFlags & SQLITE_PREPARE_SAVESQL) != 0) {
      rc = p->rc;
    }
  }
end_of_step:
  // There are only a limited number of result codes allowed from the
  //statements prepared using the legacy sqlite3_prepare() interface
  //assert( (p->prepFlags & SQLITE_PREPARE_SAVESQL)!=0
  //       || rc==SQLITE_ROW  || rc==SQLITE_DONE   || rc==SQLITE_ERROR
  //       || (rc&0xff)==SQLITE_BUSY || rc==SQLITE_MISUSE
  //  );
  return rc & db->errMask;
}

//This is the top-level implementation of sqlite3_step().  Call
//sqlite3Step() to do most of the work.  If a schema error occurs,
//call sqlite3Reprepare() and try again.
I32 sqi_sqlite3_step(Csqlite3_stmt *pStmt)
{
  I64 rc = SQLITE_OK;  //Result from sqlite3Step()
  CVdbe *v = pStmt(CVdbe *);  //the prepared statement
  I64 cnt = 0;  //Counter to prevent infinite loop of reprepares
  Csqlite3 *db;  //The database connection

  if (vdbeSafetyNotNull(v)) {
    return sqlite3MisuseError(95881);
  }
  db = v->db;
  while ((rc = sqlite3Step(v)) == SQLITE_SCHEMA && cnt++ < SQLITE_MAX_SCHEMA_RETRY) {
    I64 savedPc = v->pc;
    rc = sqlite3Reprepare(v);
    if (rc != SQLITE_OK) {
      // This case occurs after failing to recompile an sql statement.
      //The error message from the SQL compiler has already been loaded
      //into the database handle. This block copies the error message
      //from the database handle into the statement and sets the statement
      //program counter to 0 to ensure that when the statement is
      //finalized or reset the parser error message is available via
      //sqlite3_errmsg() and sqlite3_errcode().
      U8 *zErr = sqlite3_value_text(db->pErr);
      sqlite3DbFree(db,v->zErrMsg);
      if (!db->mallocFailed) {
        v->zErrMsg = sqlite3DbStrDup(db,zErr);
        v->rc = rc = sqlite3ApiExit(db,rc);
      } else {
        v->zErrMsg = 0;
        v->rc = rc = sqlite3ApiExit(db,SQLITE_NOMEM_BKPT);
      }
      break;
    }
    sqi_sqlite3_reset(pStmt);
    if (savedPc >= 0) {
      // Setting minWriteFileFormat to 254 is a signal to the OP_Init and
      //OP_Trace opcodes to *not* perform SQLITE_TRACE_STMT because it has
      //already been done once on a prior invocation that failed due to
      //SQLITE_SCHEMA.   tag-20220401a
      v->minWriteFileFormat = 254;
    }
    //assert( v->expired==0 );
  }
  return rc;
}

//Extract the user data from a sqlite3_context structure and return a
//pointer to it.
U8 *sqlite3_user_data(Csqlite3_context *p)
{
  //assert( p && p->pFunc );
  return p->pFunc->pUserData;
}

//Extract the user data from a sqlite3_context structure and return a
//pointer to it.
//IMPLEMENTATION-OF: R-46798-50301 The sqlite3_context_db_handle() interface
//returns a copy of the pointer to the database connection (the 1st
//parameter) of the sqlite3_create_function() and
//sqlite3_create_function16() routines that originally registered the
//application defined function.
Csqlite3 *sqlite3_context_db_handle(Csqlite3_context *p)
{
  //assert( p && p->pOut );
  return p->pOut->db;
}

//If this routine is invoked from within an xColumn method of a virtual
//table, then it returns true if and only if the the call is during an
//UPDATE operation and the value of the column will not be modified
//by the UPDATE.
//If this routine is called from any context other than within the
//xColumn method of a virtual table, then the return value is meaningless
//and arbitrary.
//Virtual table implements might use this routine to optimize their
//performance by substituting a NULL result, or some other light-weight
//value, as a signal to the xUpdate routine that the column is unchanged.
I32 sqlite3_vtab_nochange(Csqlite3_context *p)
{
  //assert( p );
  return sqlite3_value_nochange(p->pOut);
}

//The destructor function for a ValueList object.  This needs to be
//a separate function, unknowable to the application, to ensure that
//calls to sqlite3_vtab_in_first()/sqlite3_vtab_in_next() that are not
//preceded by activation of IN processing via sqlite3_vtab_int() do not
//try to access a fake ValueList object inserted by a hostile extension.
U0 sqlite3VdbeValueListFree(U8 *pToDelete)
{
  sqlite3_free(pToDelete);
}

//Implementation of sqlite3_vtab_in_first() (if bNext==0) and
//sqlite3_vtab_in_next() (if bNext!=0).
I32 valueFromValueList(CMem *pVal, CMem **ppOut, I32 bNext)
{
  I64 sq_t1;
  I64 rc;
  CValueList *pRhs;

  *ppOut = 0;
  if (pVal == 0) {
    return sqlite3MisuseError(96002);
  }
  if ((pVal->flags & MEM_Dyn) == 0 || pVal->xDel != &sqlite3VdbeValueListFree) {
    return SQLITE_ERROR;
  } else {
    //assert( (pVal->flags&(MEM_TypeMask|MEM_Term|MEM_Subtype)) ==
    //                 (MEM_Null|MEM_Term|MEM_Subtype) );
    //assert( pVal->eSubtype=='p' );
    //assert( pVal->u.zPType!=0 && strcmp(pVal->u.zPType,"ValueList")==0 );
    pRhs = pVal->z(CValueList *);
  }
  if (bNext) {
    rc = sqlite3BtreeNext(pRhs->pCsr,0);
  } else {
    I32 dummy = 0;
    rc = sqlite3BtreeFirst(pRhs->pCsr,&dummy);
    //assert( rc==SQLITE_OK || sqlite3BtreeEof(pRhs->pCsr) );
    if (sqlite3BtreeEof(pRhs->pCsr)) {
      rc = SQLITE_DONE;
    }
  }
  if (rc == SQLITE_OK) {
    I64 sz;  //Size of current row in bytes
    CMem sMem;  //Raw content of current row
    MemSet(&sMem,0,sizeof(CMem));
    sz = sqlite3BtreePayloadSize(pRhs->pCsr);
    rc = sqlite3VdbeMemFromBtreeZeroOffset(pRhs->pCsr,sz,&sMem);
    if (rc == SQLITE_OK) {
      U8 *zBuf = sMem.z;
      U32 iSerial;
      CMem *pOut = pRhs->pOut;
      I64 iOff;
      if (zBuf[1] < 128) {
        iSerial = zBuf[1];
        sq_t1 = 1;
      } else {
        sq_t1 = sqlite3GetVarint32(&zBuf[1],&iSerial);
      }
      iOff = 1 + sq_t1;
      sqlite3VdbeSerialGet(&zBuf[iOff],iSerial,pOut);
      pOut->enc = pOut->db->enc;
      if ((pOut->flags & MEM_Ephem) != 0 && sqlite3VdbeMemMakeWriteable(pOut)) {
        rc = SQLITE_NOMEM;
      } else {
        *ppOut = pOut;
      }
    }
    sqlite3VdbeMemRelease(&sMem);
  }
  return rc;
}

//Set the iterator value pVal to point to the first value in the set.
//Set (*ppOut) to point to this value before returning.
I32 sqlite3_vtab_in_first(CMem *pVal, CMem **ppOut)
{
  return valueFromValueList(pVal,ppOut,0);
}

//Set the iterator value pVal to point to the next value in the set.
//Set (*ppOut) to point to this value before returning.
I32 sqlite3_vtab_in_next(CMem *pVal, CMem **ppOut)
{
  return valueFromValueList(pVal,ppOut,1);
}

//Return the current time for a statement.  If the current time
//is requested more than once within the same run of a single prepared
//statement, the exact same time is returned for each invocation regardless
//of the amount of time that elapses between invocations.  In other words,
//the time returned is always the time of the first call.
I64 sqlite3StmtCurrentTime(Csqlite3_context *p)
{
  I64 rc;
  I64 *piTime = &p->pVdbe->iCurrentTime;
  //assert( p->pVdbe!=0 );

  if (*piTime == 0) {
    rc = sqlite3OsCurrentTimeInt64(p->pOut->db->pVfs,piTime);
    if (rc) {
      *piTime = 0;
    }
  }
  return *piTime;
}

//Create a new aggregate context for p and return a pointer to
//its pMem->z element.
U8 *createAggContext(Csqlite3_context *p, I32 nByte)
{
  CMem *pMem = p->pMem;
  //assert( (pMem->flags & MEM_Agg)==0 );
  if (nByte <= 0) {
    sqlite3VdbeMemSetNull(pMem);
    pMem->z = 0;
  } else {
    sqlite3VdbeMemClearAndResize(pMem,nByte);
    pMem->flags = MEM_Agg;
    pMem->u.pDef = p->pFunc;
    if (pMem->z) {
      MemSet(pMem->z,0,nByte);
    }
  }
  return pMem->z;
}

//Allocate or return the aggregate context for a user function.  A new
//context is allocated on the first call.  Subsequent calls return the
//same context that was returned on prior calls.
U8 *sqlite3_aggregate_context(Csqlite3_context *p, I32 nByte)
{
  //assert( p && p->pFunc && p->pFunc->xFinalize );
  //assert( sqlite3_mutex_held(p->pOut->db->mutex) );
  if ((p->pMem->flags & MEM_Agg) == 0) {
    return createAggContext(p,nByte);
  } else {
    return p->pMem->z;
  }
}

//Return the auxiliary data pointer, if any, for the iArg'th argument to
//the user-function defined by pCtx.
//The left-most argument is 0.
//Undocumented behavior:  If iArg is negative then access a cache of
//auxiliary data pointers that is available to all functions within a
//single prepared statement.  The iArg values must match.
U8 *sqlite3_get_auxdata(Csqlite3_context *pCtx, I32 iArg)
{
  CAuxData *pAuxData;

  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );

  //assert( pCtx->pVdbe!=0 );
  for (pAuxData = pCtx->pVdbe->pAuxData; pAuxData; pAuxData = pAuxData->pNextAux) {
    if (pAuxData->iAuxArg == iArg && (pAuxData->iAuxOp == pCtx->iOp || iArg < 0)) {
      return pAuxData->pAux;
    }
  }
  return 0;
}

//Set the auxiliary data pointer and delete function, for the iArg'th
//argument to the user-function defined by pCtx. Any previous value is
//deleted by calling the delete function specified when it was set.
//The left-most argument is 0.
//Undocumented behavior:  If iArg is negative then make the data available
//to all functions within the current prepared statement using iArg as an
//access code.
U0 sqlite3_set_auxdata(Csqlite3_context *pCtx, I32 iArg, U8 *pAux, U0 (*xDelete)(U8 *p0))
{
  CAuxData *pAuxData;
  CVdbe *pVdbe;

  pVdbe = pCtx->pVdbe;
  //assert( sqlite3_mutex_held(pCtx->pOut->db->mutex) );

  //assert( pVdbe!=0 );

  for (pAuxData = pVdbe->pAuxData; pAuxData; pAuxData = pAuxData->pNextAux) {
    if (pAuxData->iAuxArg == iArg && (pAuxData->iAuxOp == pCtx->iOp || iArg < 0)) {
      break;
    }
  }
  if (pAuxData == 0) {
    pAuxData = sqlite3DbMallocZero(pVdbe->db,sizeof(CAuxData));
    if (!pAuxData) {
      goto failed;
    }
    pAuxData->iAuxOp = pCtx->iOp;
    pAuxData->iAuxArg = iArg;
    pAuxData->pNextAux = pVdbe->pAuxData;
    pVdbe->pAuxData = pAuxData;
    if (pCtx->isError == 0) {
      pCtx->isError = -1;
    }
  } else if (pAuxData->xDeleteAux) {
    pAuxData->xDeleteAux(pAuxData->pAux);
  }

  pAuxData->pAux = pAux;
  pAuxData->xDeleteAux = xDelete;
  return;

failed:
  if (xDelete) {
    xDelete(pAux);
  }
}

//Return the number of columns in the result set for the statement pStmt.
I32 sqlite3_column_count(Csqlite3_stmt *pStmt)
{
  CVdbe *pVm = pStmt(CVdbe *);
  if (pVm == 0) {
    return 0;
  }
  return pVm->nResColumn;
}

//Return the number of values available from the current row of the
//currently executing statement pStmt.
I32 sqlite3_data_count(Csqlite3_stmt *pStmt)
{
  CVdbe *pVm = pStmt(CVdbe *);
  if (pVm == 0 || pVm->pResultRow == 0) {
    return 0;
  }
  return pVm->nResColumn;
}

//Return a pointer to static memory containing an SQL NULL value.
CMem *columnNullValue()
{
  // Even though the Mem structure contains an element
  //of type i64, on certain architectures (x86) with certain compiler
  //switches (-Os), gcc may align this Mem object on a 4-byte boundary
  //instead of an 8-byte one. This all works fine, except that when
  //running with SQLITE_DEBUG defined the SQLite code sometimes assert()s
  //that a Mem structure is located on an 8-byte boundary. To prevent
  //these assert()s from failing, when building with SQLITE_DEBUG defined
  //using gcc, we force nullMem to be 8-byte aligned using the magical
  //__attribute__((aligned(8))) macro.
  return &columnNullValue_nullMem;
}

//Check to see if column iCol of the given statement is valid.  If
//it is, return a pointer to the Mem for the value of that column.
//If iCol is not valid, return a pointer to a Mem which has a value
//of NULL.
CMem *columnMem(Csqlite3_stmt *pStmt, I32 i)
{
  CVdbe *pVm;
  CMem *pOut;

  pVm = pStmt(CVdbe *);
  if (pVm == 0) {
    return columnNullValue();
  }
  //assert( pVm->db );
  if (pVm->pResultRow != 0 && i < (pVm->nResColumn | 0) && i >= 0) {
    pOut = &pVm->pResultRow[i];
  } else {
    sqlite3Error(pVm->db,SQLITE_RANGE);
    pOut = columnNullValue();
  }
  return pOut;
}

//This function is called after invoking an sqlite3_value_XXX function on a
//column value (i.e. a value returned by evaluating an SQL expression in the
//select list of a SELECT statement) that may cause a malloc() failure. If
//malloc() has failed, the threads mallocFailed flag is cleared and the result
//code of statement pStmt set to SQLITE_NOMEM.
//Specifically, this is called from within:
//    sqlite3_column_int()
//    sqlite3_column_int64()
//    sqlite3_column_text()
//    sqlite3_column_text16()
//    sqlite3_column_double()
//    sqlite3_column_bytes()
//    sqlite3_column_bytes16()
//    sqlite3_column_blob()
U0 columnMallocFailure(Csqlite3_stmt *pStmt)
{
  // If malloc() failed during an encoding conversion within an
  //sqlite3_column_XXX API, then set the return code of the statement to
  //SQLITE_NOMEM. The next call to _step() (if any) will return SQLITE_ERROR
  //and _finalize() will return NOMEM.
  CVdbe *p = pStmt(CVdbe *);
  if (p) {
    //assert( p->db!=0 );
    //assert( sqlite3_mutex_held(p->db->mutex) );
    p->rc = sqlite3ApiExit(p->db,p->rc);
  }
}

U8 *sqlite3_column_blob(Csqlite3_stmt *pStmt, I32 i)
{
  U8 *val;
  val = sqlite3_value_blob(columnMem(pStmt,i));
  // Even though there is no encoding conversion, value_blob() might
  //need to call malloc() to expand the result of a zeroblob()
  //expression.
  columnMallocFailure(pStmt);
  return val;
}

I32 sqlite3_column_bytes(Csqlite3_stmt *pStmt, I32 i)
{
  I64 val = sqlite3_value_bytes(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

I32 sqlite3_column_bytes16(Csqlite3_stmt *pStmt, I32 i)
{
  I64 val = sqlite3_value_bytes16(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

F64 sqlite3_column_double(Csqlite3_stmt *pStmt, I32 i)
{
  F64 val = sqlite3_value_double(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

I32 sqlite3_column_int(Csqlite3_stmt *pStmt, I32 i)
{
  I64 val = sqlite3_value_int(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

I64 sqlite3_column_int64(Csqlite3_stmt *pStmt, I32 i)
{
  I64 val = sqlite3_value_int64(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

U8 *sqlite3_column_text(Csqlite3_stmt *pStmt, I32 i)
{
  U8 *val = sqlite3_value_text(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return val;
}

CMem *sqlite3_column_value(Csqlite3_stmt *pStmt, I32 i)
{
  CMem *pOut = columnMem(pStmt,i);
  if (pOut->flags & MEM_Static) {
    pOut->flags &= -8193;
    pOut->flags |= MEM_Ephem;
  }
  columnMallocFailure(pStmt);
  return pOut;
}

I32 sqlite3_column_type(Csqlite3_stmt *pStmt, I32 i)
{
  I64 iType = sqlite3_value_type(columnMem(pStmt,i));
  columnMallocFailure(pStmt);
  return iType;
}

//Convert the N-th element of pStmt->pColName[] into a string using
//xFunc() then return that string.  If N is out of range, return 0.
//There are up to 5 names for each column.  useType determines which
//name is returned.  Here are the names:
//   0      The column name as it should be displayed for output
//   1      The datatype name for the column
//   2      The name of the database that the column derives from
//   3      The name of the table that the column derives from
//   4      The name of the table column that the result column derives from
//If the result is not a simple column reference (if it is an expression
//or a constant) then useTypes 2, 3, and 4 return NULL.
U8 *columnName(Csqlite3_stmt *pStmt, I32 N, I32 useUtf16, I32 useType)
{
  U8 *ret;
  CVdbe *p;
  I64 n;
  Csqlite3 *db;

  if (N < 0) {
    return 0;
  }
  ret = 0;
  p = pStmt(CVdbe *);
  db = p->db;
  //assert( db!=0 );

  if (p->explain) {
    if (useType > 0) {
      goto columnName_end;
    }
    if (p->explain == 1) {
      n = 8;
    } else {
      n = 4;
    }
    if (N >= n) {
      goto columnName_end;
    }
    if (useUtf16) {
      I64 i = iExplainColNames16[N + 8*p->explain - 8];
      ret = (&azExplainColNames16data[i])(U8 *);
    } else {
      ret = azExplainColNames8[N + 8*p->explain - 8];
    }
    goto columnName_end;
  }
  n = p->nResColumn;
  if (N < n) {
    I64 prior_mallocFailed = db->mallocFailed;
    N += useType*n;

    {
      ret = sqlite3_value_text(&p->aColName[N]);
    }
    // A malloc may have failed inside of the _text() call. If this
    //is the case, clear the mallocFailed flag and return NULL.
    //assert( db->mallocFailed==0 || db->mallocFailed==1 );
    if (db->mallocFailed > prior_mallocFailed) {
      sqlite3OomClear(db);
      ret = 0;
    }
  }
columnName_end:
  return ret;
}

//Return the name of the Nth column of the result set returned by SQL
//statement pStmt.
U8 *sqlite3_column_name(Csqlite3_stmt *pStmt, I32 N)
{
  return columnName(pStmt,N,0,COLNAME_NAME);
}

//Return the column declaration type (if applicable) of the 'i'th column
//of the result set of SQL statement pStmt.
U8 *sqlite3_column_decltype(Csqlite3_stmt *pStmt, I32 N)
{
  return columnName(pStmt,N,0,COLNAME_DECLTYPE);
}

//Unbind the value bound to variable i in virtual machine p. This is the
//the same as binding a NULL value to the column. If the "i" parameter is
//out of range, then SQLITE_RANGE is returned. Otherwise SQLITE_OK.
//A successful evaluation of this routine acquires the mutex on p.
//the mutex is released if any kind of error occurs.
//The error code stored in database p->db is overwritten with the return
//value in any case.
//(tag-20240917-01) If  vdbeUnbind(p,(u32)(i-1))  returns SQLITE_OK,
//that means all of the the following will be true:
//    p!=0
//    p->pVar!=0
//    i>0
//    i<=p->nVar
//An assert() is normally added after vdbeUnbind() to help static analyzers
//realize this.
I32 vdbeUnbind(CVdbe *p, U32 i)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  I64 sq_t4;
  CMem *pVar;
  if (vdbeSafetyNotNull(p)) {
    return sqlite3MisuseError(96618);
  }
  if (p->eVdbeState != VDBE_READY_STATE) {
    sqlite3Error(p->db,sqlite3MisuseError(96622));
    sqlite3_log(SQLITE_MISUSE,"bind on a busy prepared statement: [%s]",p->zSql);
    return sqlite3MisuseError(96626);
  }
  if (i >= (p->nVar & 0xFFFFFFFF)) {
    sqlite3Error(p->db,SQLITE_RANGE);
    return SQLITE_RANGE;
  }

  pVar = &p->aVar[i];

  // If the bit corresponding to this variable in Vdbe.expmask is set, then
  //binding a new value to this variable invalidates the current query plan.

  //IMPLEMENTATION-OF: R-57496-20354 If the specific value bound to a host
  //parameter in the WHERE clause might influence the choice of query plan
  //for a statement, then the statement will be automatically recompiled,
  //as if there had been a schema change, on the first sqlite3_step() call
  //following any change to the bindings of that parameter.
  //assert( (p->prepFlags & SQLITE_PREPARE_SAVESQL)!=0 || p->expmask==0 );
  //assert( (p->expmask & p->smimask)==p->smimask );
  if (p->expmask != 0) {
    if (i >= 31) {
      sq_t1 = 0x80000000;
    } else {
      sq_t1 = (1 << i) & 0xFFFFFFFF;
    }
    if ((p->expmask & sq_t1) != 0) {
      sq_t2 = 1;
    } else {
      sq_t2 = 0;
    }
  } else {
    sq_t2 = 0;
  }
  if (sq_t2) {
    // If the p->smimask bit is also set, then only expire the statement if
    //the value being clobbered was integer value 0 or 1.
    if (p->smimask == 0) {
      sq_t4 = 1;
    } else {
      if (i >= 31) {
        sq_t3 = 0x80000000;
      } else {
        sq_t3 = (1 << i) & 0xFFFFFFFF;
      }
      if ((p->smimask & sq_t3) == 0) {
        sq_t4 = 1;
      } else {
        sq_t4 = 0;
      }
    }
    if (sq_t4 || ((pVar->flags & MEM_Int) != 0 && pVar->u.i >= 0 && pVar->u.i <= 1)) {
      p->expired = 1;
    }
  }

  sqlite3VdbeMemRelease(pVar);
  pVar->flags = MEM_Null;
  p->db->errCode = SQLITE_OK;

  return SQLITE_OK;
}

//Bind a text or BLOB value.
I32 bindText(Csqlite3_stmt *pStmt, I32 i, U8 *zData, I64 nData, U0 (*xDel)(U8 *p0), U8 encoding)
{
  CVdbe *p = pStmt(CVdbe *);
  CMem *pVar;
  I64 rc;

  //assert( (encoding&ENC_KEEPBOM)==0 || (encoding&ENC_MASK)>SQLITE_UTF8 );
  rc = vdbeUnbind(p,(i - 1) & 0xFFFFFFFF);
  if (rc == SQLITE_OK) {
    //assert( p!=0 && p->aVar!=0 && i>0 && i<=p->nVar );  //tag-20240917-01
    if (zData != 0) {
      pVar = &p->aVar[i - 1];
      if (encoding == SQLITE_UTF8) {
        rc = sqlite3VdbeMemSetText(pVar,zData,nData,xDel);
      } else if (encoding == SQLITE_UTF8_ZT) {
        // It is usually consider improper to assert() on an input.
        //However, the following assert() is checking for inputs
        //that are documented to result in undefined behavior.
        //assert( zData==0
        //             || nData<0
        //             || nData>pVar->db->aLimit[SQLITE_LIMIT_LENGTH]
        //             || ((u8*)zData)[nData]==0
        //        );
        rc = sqlite3VdbeMemSetText(pVar,zData,nData,xDel);
        pVar->flags |= MEM_Term;
      } else {
        rc = sqlite3VdbeMemSetStr(pVar,zData,nData,encoding,xDel);
        if (encoding == 0) {
          pVar->enc = p->db->enc;
        }
      }
      if (rc == SQLITE_OK && encoding != 0) {
        rc = sqlite3VdbeChangeEncoding(pVar,p->db->enc);
      }
      if (rc) {
        sqlite3Error(p->db,rc);
        rc = sqlite3ApiExit(p->db,rc);
      }
    }
  } else if (xDel != SQLITE_STATIC && xDel != SQLITE_TRANSIENT) {
    xDel(zData);
  }
  return rc;
}

//Bind a blob value to an SQL statement variable.
I32 sqlite3_bind_blob(Csqlite3_stmt *pStmt, I32 i, U8 *zData, I32 nData, U0 (*xDel)(U8 *p0))
{
  return bindText(pStmt,i,zData,nData,xDel,0);
}

I32 sqlite3_bind_blob64(Csqlite3_stmt *pStmt, I32 i, U8 *zData, U64 nData, U0 (*xDel)(U8 *p0))
{
  //assert( xDel!=SQLITE_DYNAMIC );
  return bindText(pStmt,i,zData,nData,xDel,0);
}

I32 sqlite3_bind_double(Csqlite3_stmt *pStmt, I32 i, F64 rValue)
{
  I64 rc;
  CVdbe *p = pStmt(CVdbe *);
  rc = vdbeUnbind(p,(i - 1) & 0xFFFFFFFF);
  if (rc == SQLITE_OK) {
    //assert( p!=0 && p->aVar!=0 && i>0 && i<=p->nVar );  //tag-20240917-01
    sqlite3VdbeMemSetDouble(&p->aVar[i - 1],rValue);
  }
  return rc;
}

I32 sqlite3_bind_int(Csqlite3_stmt *p, I32 i, I32 iValue)
{
  return sqlite3_bind_int64(p,i,iValue);
}

I32 sqlite3_bind_int64(Csqlite3_stmt *pStmt, I32 i, I64 iValue)
{
  I64 sq_t1;
  I64 sq_t2;
  I64 sq_t3;
  CMem *pVar;
  CVdbe *p = pStmt(CVdbe *);
  if (vdbeSafetyNotNull(p)) {
    return sqlite3MisuseError(96762);
  }
  if (p->eVdbeState != VDBE_READY_STATE) {
    sqlite3Error(p->db,sqlite3MisuseError(96766));
    sqlite3_log(SQLITE_MISUSE,"bind on a busy prepared statement: [%s]",p->zSql);
    return sqlite3MisuseError(96770);
  }
  if (i <= 0 || SqI32(--i) >= p->nVar) {
    sqlite3Error(p->db,SQLITE_RANGE);
    return SQLITE_RANGE;
  }
  pVar = &p->aVar[i];
  if (p->expmask != 0) {
    I64 expireMask;
    if (i >= 32) {
      sq_t1 = 0x80000000;
    } else {
      sq_t1 = (1 << i) & 0xFFFFFFFF;
    }
    expireMask = sq_t1;
    //assert( (p->expmask & p->smimask)==p->smimask );
    if ((p->expmask & expireMask) != 0) {
      if ((p->smimask & expireMask) != 0) {
        // If the smimask bit is set, only expire the prepared statement
        //if the value is changing to or from (0,1) and something else
        I64 sm1;
        if ((pVar->flags & MEM_Int) != 0 && pVar->u.i >= 0 && pVar->u.i <= 1) {
          sq_t2 = 1;
        } else {
          sq_t2 = 0;
        }
        sm1 = sq_t2;
        I64 sm2;
        if (iValue >= 0 && iValue <= 1) {
          sq_t3 = 1;
        } else {
          sq_t3 = 0;
        }
        sm2 = sq_t3;
        if (sm1 != sm2) {
          p->expired = 1;
        }
      } else if ((pVar->flags & MEM_Int) == 0 || iValue != pVar->u.i) {
        // Always expire if the smimask bit is clear
        p->expired = 1;
      }
    }
  }
  sqlite3VdbeMemSetInt64(pVar,iValue);
  return SQLITE_OK;
}

I32 sqlite3_bind_null(Csqlite3_stmt *pStmt, I32 i)
{
  I64 rc;
  CVdbe *p = pStmt(CVdbe *);
  rc = vdbeUnbind(p,(i - 1) & 0xFFFFFFFF);
  if (rc == SQLITE_OK) {
    //assert( p!=0 && p->aVar!=0 && i>0 && i<=p->nVar );  //tag-20240917-01
  }
  return rc;
}

I32 sqlite3_bind_pointer(Csqlite3_stmt *pStmt, I32 i, U8 *pPtr, U8 *zPTtype,
    U0 (*xDestructor)(U8 *p0))
{
  I64 rc;
  CVdbe *p = pStmt(CVdbe *);
  rc = vdbeUnbind(p,(i - 1) & 0xFFFFFFFF);
  if (rc == SQLITE_OK) {
    //assert( p!=0 && p->aVar!=0 && i>0 && i<=p->nVar );  //tag-20240917-01
    sqlite3VdbeMemSetPointer(&p->aVar[i - 1],pPtr,zPTtype,xDestructor);
  } else if (xDestructor) {
    xDestructor(pPtr);
  }
  return rc;
}

I32 sqlite3_bind_text(Csqlite3_stmt *pStmt, I32 i, U8 *zData, I32 nData, U0 (*xDel)(U8 *p0))
{
  return bindText(pStmt,i,zData,nData,xDel,SQLITE_UTF8);
}

I32 sqlite3_bind_text64(Csqlite3_stmt *pStmt, I32 i, U8 *zData, U64 nData, U0 (*xDel)(U8 *p0),
    U8 enc)
{
  //assert( xDel!=SQLITE_DYNAMIC );
  if (enc != SQLITE_UTF8 && enc != SQLITE_UTF8_ZT) {
    if (enc == SQLITE_UTF16) {
      enc = SQLITE_UTF16NATIVE;
    }
    nData &= 0xFFFFFFFFFFFFFFFE;
  }
  return bindText(pStmt,i,zData,nData,xDel,enc);
}

I32 sqlite3_bind_value(Csqlite3_stmt *pStmt, I32 i, CMem *pValue)
{
  F64 sq_t1;
  I64 sq_t2;
  I64 rc;
  switch (sqlite3_value_type(pValue)) {
    case SQLITE_INTEGER:
    {
      rc = sqlite3_bind_int64(pStmt,i,pValue->u.i);
      break;
    }
    case SQLITE_FLOAT:
    {
      //assert( pValue->flags & (MEM_Real|MEM_IntReal) );
      if (pValue->flags & MEM_Real) {
        sq_t1 = pValue->u.r;
      } else {
        sq_t1 = ToF64(pValue->u.i);
      }
      rc = sqlite3_bind_double(pStmt,i,sq_t1);
      break;
    }
    case SQLITE_BLOB:
    {
      if (pValue->flags & MEM_Zero) {
        rc = sqlite3_bind_zeroblob(pStmt,i,pValue->u.nZero);
      } else {
        rc = sqlite3_bind_blob(pStmt,i,pValue->z,pValue->n,SQLITE_TRANSIENT);
      }
      break;
    }
    case SQLITE_TEXT:
    {
      //assert( pValue->enc!=0 );
      if (pValue->enc <= SQLITE_UTF8) {
        sq_t2 = pValue->enc;
      } else {
        sq_t2 = pValue->enc | ENC_KEEPBOM;
      }
      rc = bindText(pStmt,i,pValue->z,pValue->n,SQLITE_TRANSIENT,sq_t2);
      break;
    }
    default:
    {
      rc = sqlite3_bind_null(pStmt,i);
      break;
    }
  }
  return rc;
}

I32 sqlite3_bind_zeroblob(Csqlite3_stmt *pStmt, I32 i, I32 n)
{
  I64 rc;
  CVdbe *p = pStmt(CVdbe *);
  rc = vdbeUnbind(p,(i - 1) & 0xFFFFFFFF);
  if (rc == SQLITE_OK) {
    //assert( p!=0 && p->aVar!=0 && i>0 && i<=p->nVar );  //tag-20240917-01

    rc = sqlite3VdbeMemSetZeroBlob(&p->aVar[i - 1],n);
    p->aVar[i - 1].enc = p->db->enc;
  }
  return rc;
}

I32 sqlite3_bind_zeroblob64(Csqlite3_stmt *pStmt, I32 i, U64 n)
{
  I64 rc;
  CVdbe *p = pStmt(CVdbe *);

  if (n > p->db->aLimit[SQLITE_LIMIT_LENGTH]) {
    rc = SQLITE_TOOBIG;
  } else {
    //assert( (n & 0x7FFFFFFF)==n );
    rc = sqlite3_bind_zeroblob(pStmt,i,SqI32(n));
  }
  rc = sqlite3ApiExit(p->db,rc);
  return rc;
}

//Return the number of wildcards that can be potentially bound to.
//This routine is added to support DBD::SQLite.
I32 sqlite3_bind_parameter_count(Csqlite3_stmt *pStmt)
{
  CVdbe *p = pStmt(CVdbe *);
  if (p) {
    return p->nVar;
  }
  return 0;
}

//Return the name of a wildcard parameter.  Return NULL if the index
//is out of range or if the wildcard is unnamed.
//The result is always UTF-8.
U8 *sqlite3_bind_parameter_name(Csqlite3_stmt *pStmt, I32 i)
{
  CVdbe *p = pStmt(CVdbe *);
  if (p == 0) {
    return 0;
  }
  return sqlite3VListNumToName(p->pVList,i);
}

//Given a wildcard parameter name, return the index of the variable
//with that name.  If there is no variable with the given name,
//return 0.
I32 sqlite3VdbeParameterIndex(CVdbe *p, U8 *zName, I32 nName)
{
  if (p == 0 || zName == 0) {
    return 0;
  }
  return sqlite3VListNameToNum(p->pVList,zName,nName);
}

I32 sqlite3_bind_parameter_index(Csqlite3_stmt *pStmt, U8 *zName)
{
  return sqlite3VdbeParameterIndex(pStmt(CVdbe *),zName,sqlite3Strlen30(zName));
}

//Transfer all bindings from the first statement over to the second.
I32 sqlite3TransferBindings(Csqlite3_stmt *pFromStmt, Csqlite3_stmt *pToStmt)
{
  CVdbe *pFrom = pFromStmt(CVdbe *);
  CVdbe *pTo = pToStmt(CVdbe *);
  I64 i;
  //assert( pTo->db==pFrom->db );
  //assert( pTo->nVar==pFrom->nVar );
  for (i = 0; i < pFrom->nVar; i++) {
    sqlite3VdbeMemMove(&pTo->aVar[i],&pFrom->aVar[i]);
  }
  return SQLITE_OK;
}

//Return the sqlite3* database handle to which the prepared statement given
//in the argument belongs.  This is the same database handle that was
//the first argument to the sqlite3_prepare() that was used to create
//the statement in the first place.
Csqlite3 *sqlite3_db_handle(Csqlite3_stmt *pStmt)
{
  if (pStmt) {
    return pStmt(CVdbe *)->db;
  }
  return 0;
}

//Return true if the prepared statement is guaranteed to not modify the
//database.
I32 sqlite3_stmt_readonly(Csqlite3_stmt *pStmt)
{
  if (pStmt) {
    return pStmt(CVdbe *)->readOnly;
  }
  return 1;
}

//Return 1 if the statement is an EXPLAIN and return 2 if the
//statement is an EXPLAIN QUERY PLAN
I32 sqlite3_stmt_isexplain(Csqlite3_stmt *pStmt)
{
  if (pStmt) {
    return pStmt(CVdbe *)->explain;
  }
  return 0;
}

//Set the explain mode for a statement.
I32 sqlite3_stmt_explain(Csqlite3_stmt *pStmt, I32 eMode)
{
  CVdbe *v = pStmt(CVdbe *);
  I64 rc;

  if ((v->explain | 0) == eMode) {
    rc = SQLITE_OK;
  } else if (eMode < 0 || eMode > 2) {
    rc = SQLITE_ERROR;
  } else if ((v->prepFlags & SQLITE_PREPARE_SAVESQL) == 0) {
    rc = SQLITE_ERROR;
  } else if (v->eVdbeState != VDBE_READY_STATE) {
    rc = SQLITE_BUSY;
  } else if (v->nMem >= 10 && (eMode != 2 || v->haveEqpOps)) {
    // No reprepare necessary
    v->explain = eMode & 0xFFFFFFFF & 0x3;
    rc = SQLITE_OK;
  } else {
    I64 savedMode = v->explain;
    v->explain = eMode & 0xFFFFFFFF & 0x3;
    rc = sqlite3Reprepare(v);
    if (rc) {
      v->explain = savedMode & 0xFFFFFFFF & 0x3;
      rc = sqlite3ApiExit(v->db,rc);
    } else {
      v->haveEqpOps = eMode == 2;
    }
  }
  if (v->explain) {
    v->nResColumn = 12 - 4*v->explain;
  } else {
    v->nResColumn = v->nResAlloc;
  }
  return rc;
}

//Return true if the prepared statement is in need of being reset.
I32 sqlite3_stmt_busy(Csqlite3_stmt *pStmt)
{
  I64 sq_t1;
  CVdbe *v = pStmt(CVdbe *);
  if (v != 0 && v->eVdbeState == VDBE_RUN_STATE) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//Return a pointer to the next prepared statement after pStmt associated
//with database connection pDb.  If pStmt is NULL, return the first
//prepared statement for the database connection.  Return NULL if there
//are no more.
Csqlite3_stmt *sqlite3_next_stmt(Csqlite3 *pDb, Csqlite3_stmt *pStmt)
{
  Csqlite3_stmt *pNext;

  if (pStmt == 0) {
    pNext = pDb->pVdbe(Csqlite3_stmt *);
  } else {
    pNext = pStmt(CVdbe *)->pVNext(Csqlite3_stmt *);
  }
  return pNext;
}

//Return the value of a status counter for a prepared statement
I32 sqlite3_stmt_status(Csqlite3_stmt *pStmt, I32 op, I32 resetFlag)
{
  CVdbe *pVdbe = pStmt(CVdbe *);
  U32 v;

  if (op == SQLITE_STMTSTATUS_MEMUSED) {
    Csqlite3 *db = pVdbe->db;
    v = 0;
    db->pnBytesFreed = (&v)(I32 *);
    //assert( db->lookaside.pEnd==db->lookaside.pTrueEnd );
    db->lookaside.pEnd = db->lookaside.pStart;
    sqlite3VdbeDelete(pVdbe);
    db->pnBytesFreed = 0;
    db->lookaside.pEnd = db->lookaside.pTrueEnd;
  } else {
    v = pVdbe->aCounter[op];
    if (resetFlag) {
      pVdbe->aCounter[op] = 0;
    }
  }
  return SqI32(v);
}

//Return the SQL associated with a prepared statement
U8 *sqlite3_sql(Csqlite3_stmt *pStmt)
{
  CVdbe *p = pStmt(CVdbe *);
  if (p) {
    return p->zSql;
  }
  return 0;
}

//Return the SQL associated with a prepared statement with
//bound parameters expanded.  Space to hold the returned string is
//obtained from sqlite3_malloc().  The caller is responsible for
//freeing the returned string by passing it to sqlite3_free().
//The SQLITE_TRACE_SIZE_LIMIT puts an upper bound on the size of
//expanded bound parameters.
U8 *sqlite3_expanded_sql(Csqlite3_stmt *pStmt)
{
  return 0;

  no_warn pStmt;
}
;;

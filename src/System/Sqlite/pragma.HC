//pragma.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CPragmaName aPragmaName[60];
U8 *pragCName[57]=
{
 "id","seq","table","from","to","on_update","on_delete","match","cid","name","type","notnull",
 "dflt_value","pk","hidden","name","builtin","type","enc","narg","flags","schema","name","type",
 "ncol","wr","strict","seqno","cid","name","desc","coll","key","seq","name","unique","origin",
 "partial","tbl","idx","wdth","hght","flgs","table","rowid","parent","fkid","busy","log",
 "checkpointed","seq","name","file","database","status","cache_size","timeout"};
U8 getSafetyLevel_iLength[8]=
{
 2,2,3,5,3,4,5,4};
U8 getSafetyLevel_iOffset[8]=
{
 0,1,2,4,9,12,15,20};
U8 getSafetyLevel_iValue[8]=
{
 1,0,0,0,1,1,3,2};
U8 getSafetyLevel_zText[25]=
{
 111,110,111,102,102,97,108,115,101,121,101,115,116,114,117,101,120,116,114,97,102,117,108,108,0};
U8 *pragmaFunclistLine_azEnc[4]=
{
 0,"utf8","utf16le","utf16be"};
U8 *sqlite3JournalModename_azModeName[5]=
{
 "delete","persist","off","truncate","memory"};
U8 sqlite3Pragma_aStdTypeMask[6]=
{
 0x1f,0x18,0x11,0x11,0x13,0x14};
CVdbeOpList sqlite3Pragma_endCode[7];
I32 sqlite3Pragma_iLn;
I32 sqlite3Pragma_iLn2;
CVdbeOpList sqlite3Pragma_readCookie[3];
CVdbeOpList sqlite3Pragma_setCookie[2];
CVdbeOpList sqlite3Pragma_setMeta6[5];

//Interpret the given string as a safety level.  Return 0 for OFF,
//1 for ON or NORMAL, 2 for FULL, and 3 for EXTRA.  Return 1 for an empty or
//unrecognized string argument.  The FULL and EXTRA option is disallowed
//if the omitFull parameter it 1.
//Note that the values returned are one less that the values that
//should be passed into sqlite3BtreeSetSafetyLevel().  The is done
//to support legacy SQL code.  The safety level used to be boolean
//and older scripts may have used numbers 0 for OFF and 1 for ON.
U8 getSafetyLevel(U8 *z, I32 omitFull, U8 dflt)
{
  // 123456789 123456789 123
  // on no off false yes true extra full
  I64 i;
  I64 n;
  if (sqlite3CtypeMap[*z] & 4) {
    return sqlite3Atoi(z) != 0;
  }
  n = sqlite3Strlen30(z);
  for (i = 0; i < 8/1; i++) {
    if ((getSafetyLevel_iLength[i] | 0) == n &&
        sqlite3_strnicmp(&getSafetyLevel_zText[getSafetyLevel_iOffset[i]],z,n) == 0 && (!omitFull ||
            getSafetyLevel_iValue[i] <= 1)) {
      return getSafetyLevel_iValue[i];
    }
  }
  return dflt;
}

//Interpret the given string as a boolean value.
U8 sqlite3GetBoolean(U8 *z, U8 dflt)
{
  return getSafetyLevel(z,1,dflt) != 0;
}

//Interpret the given string as a locking mode value.
I32 getLockingMode(U8 *z)
{
  if (z) {
    if (0 == sqlite3StrICmp(z,"exclusive")) {
      return PAGER_LOCKINGMODE_EXCLUSIVE;
    }
    if (0 == sqlite3StrICmp(z,"normal")) {
      return PAGER_LOCKINGMODE_NORMAL;
    }
  }
  return PAGER_LOCKINGMODE_QUERY;
}

//Interpret the given string as an auto-vacuum mode value.
//The following strings, "none", "full" and "incremental" are
//acceptable, as are their numeric equivalents: 0, 1 and 2 respectively.
I32 getAutoVacuum(U8 *z)
{
  I64 sq_t1;
  I64 i;
  if (0 == sqlite3StrICmp(z,"none")) {
    return BTREE_AUTOVACUUM_NONE;
  }
  if (0 == sqlite3StrICmp(z,"full")) {
    return BTREE_AUTOVACUUM_FULL;
  }
  if (0 == sqlite3StrICmp(z,"incremental")) {
    return BTREE_AUTOVACUUM_INCR;
  }
  i = sqlite3Atoi(z);
  if (i >= 0 && i <= 2) {
    sq_t1 = i;
  } else {
    sq_t1 = 0;
  }
  return sq_t1 & 0xFF;
}

//Interpret the given string as a temp db location. Return 1 for file
//backed temporary databases, 2 for the Red-Black tree in memory database
//and 0 to use the compile-time default.
I32 getTempStore(U8 *z)
{
  if (z[0] >= '0' && z[0] <= '2') {
    return z[0] - '0';
  } else if (sqlite3StrICmp(z,"file") == 0) {
    return 1;
  } else if (sqlite3StrICmp(z,"memory") == 0) {
    return 2;
  } else {
    return 0;
  }
}

//Invalidate temp storage, either when the temp storage is changed
//from default, or when 'file' and the temp_store_directory has changed
I32 invalidateTempStorage(CParse *pParse)
{
  Csqlite3 *db = pParse->db;
  if (db->aDb[1].pBt != 0) {
    if (!db->autoCommit || sqlite3BtreeTxnState(db->aDb[1].pBt) != SQLITE_TXN_NONE) {
      sqlite3ErrorMsg(pParse,"temporary storage cannot be changed from within a transaction");
      return SQLITE_ERROR;
    }
    if (sqlite3BtreeIsInBackup(db->aDb[1].pBt)) {
      sqlite3ErrorMsg(pParse,"temporary storage cannot be changed while a backup is running");
      return SQLITE_ERROR;
    }
    sqlite3BtreeClose(db->aDb[1].pBt);
    db->aDb[1].pBt = 0;
    sqlite3ResetAllSchemasOfConnection(db);
  }
  return SQLITE_OK;
}

//If the TEMP database is open, close it and mark the database schema
//as needing reloading.  This must be done when using the SQLITE_TEMP_STORE
//or DEFAULT_TEMP_STORE pragmas.
I32 changeTempStorage(CParse *pParse, U8 *zStorageType)
{
  I64 ts = getTempStore(zStorageType);
  Csqlite3 *db = pParse->db;
  if ((db->temp_store | 0) == ts) {
    return SQLITE_OK;
  }
  if (invalidateTempStorage(pParse) != SQLITE_OK) {
    return SQLITE_ERROR;
  }
  db->temp_store = ts & 0xFF;
  return SQLITE_OK;
}

//Set result column names for a pragma.
U0 setPragmaResultColumnNames(CVdbe *v, CPragmaName *pPragma)
{
  I64 sq_t1;
  I64 n = pPragma->nPragCName;
  if (n == 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = n;
  }
  sqlite3VdbeSetNumCols(v,sq_t1);
  if (n == 0) {
    sqlite3VdbeSetColName(v,0,COLNAME_NAME,pPragma->zName,SQLITE_STATIC);
  } else {
    I64 i;
    I64 j;
    for (i = 0,j = pPragma->iPragCName; i < n; i++,j++) {
      sqlite3VdbeSetColName(v,i,COLNAME_NAME,pragCName[j],SQLITE_STATIC);
    }
  }
}

//Generate code to return a single integer value.
U0 returnSingleInt(CVdbe *v, I64 value)
{
  sqlite3VdbeAddInt64(v,1,value);
  sqlite3VdbeAddOp2(v,OP_ResultRow,1,1);
}

//Generate code to return a single text value.
U0 returnSingleText(CVdbe *v, U8 *zValue)
{
  if (zValue) {
    sqlite3VdbeLoadString(v,1,zValue);
    sqlite3VdbeAddOp2(v,OP_ResultRow,1,1);
  }
}

//Set the safety_level and pager flags for pager iDb.  Or if iDb<0
//set these values for all pagers.
U0 setAllPagerFlags(Csqlite3 *db)
{
  if (db->autoCommit) {
    CDb *pDb = db->aDb;
    I64 n = db->nDb;
    //assert( SQLITE_FullFSync==PAGER_FULLFSYNC );
    //assert( SQLITE_CkptFullFSync==PAGER_CKPT_FULLFSYNC );
    //assert( SQLITE_CacheSpill==PAGER_CACHESPILL );
    //assert( (PAGER_FULLFSYNC | PAGER_CKPT_FULLFSYNC | PAGER_CACHESPILL)
    //             ==  PAGER_FLAGS_MASK );
    //assert( (pDb->safety_level & PAGER_SYNCHRONOUS_MASK)==pDb->safety_level );
    while (n-- > 0) {
      if (pDb->pBt) {
        sqlite3BtreeSetPagerFlags(pDb->pBt,pDb->safety_level | (db->flags & PAGER_FLAGS_MASK));
      }
      pDb++;
    }
  }
}

//Return a human-readable name for a constraint resolution action.
U8 *actionName(U8 action)
{
  U8 *zName;
  switch (action) {
    case OE_SetNull:
    zName = "SET NULL";
    break;
    case OE_SetDflt:
    zName = "SET DEFAULT";
    break;
    case OE_Cascade:
    zName = "CASCADE";
    break;
    case OE_Restrict:
    zName = "RESTRICT";
    break;
    default:
    zName = "NO ACTION";
    //assert( action==OE_None );
    break;
  }
  return zName;
}

//Parameter eMode must be one of the PAGER_JOURNALMODE_XXX constants
//defined in pager.h. This function returns the associated lowercase
//journal-mode name.
U8 *sqlite3JournalModename(I32 eMode)
{
  //assert( PAGER_JOURNALMODE_DELETE==0 );
  //assert( PAGER_JOURNALMODE_PERSIST==1 );
  //assert( PAGER_JOURNALMODE_OFF==2 );
  //assert( PAGER_JOURNALMODE_TRUNCATE==3 );
  //assert( PAGER_JOURNALMODE_MEMORY==4 );
  //assert( PAGER_JOURNALMODE_WAL==5 );
  //assert( eMode>=0 && eMode<=ArraySize(azModeName) );

  if (eMode == 5*sizeof(U8 *)/sizeof(U8 *)) {
    return 0;
  }
  return sqlite3JournalModename_azModeName[eMode];
}

//Locate a pragma in the aPragmaName[] array.
CPragmaName *pragmaLocate(U8 *zName)
{
  I64 upr;
  I64 lwr;
  I64 mid = 0;
  I64 rc;
  lwr = 0;
  upr = 60*sizeof(CPragmaName)/sizeof(CPragmaName) - 1;
  while (lwr <= upr) {
    mid = (lwr + upr)/2;
    rc = sqlite3_stricmp(zName,aPragmaName[mid].zName);
    if (rc == 0) {
      break;
    }
    if (rc < 0) {
      upr = mid - 1;
    } else {
      lwr = mid + 1;
    }
  }
  if (lwr > upr) {
    return 0;
  }
  return &aPragmaName[mid];
}

//Create zero or more entries in the output for the SQL functions
//defined by FuncDef p.
U0 pragmaFunclistLine(CVdbe *v, CFuncDef *p, I32 isBuiltin, I32 showInternFuncs)
{
  I64 mask = SQLITE_DETERMINISTIC | SQLITE_DIRECTONLY | SQLITE_SUBTYPE | SQLITE_INNOCUOUS | SQLITE_FUNC_INTERNAL;
  if (showInternFuncs) {
    mask = 0xffffffff;
  }
  for (; p; p = p->pNext) {
    U8 *zType;

    //assert( SQLITE_FUNC_ENCMASK==0x3 );
    //assert( strcmp(azEnc[SQLITE_UTF8],"utf8")==0 );
    //assert( strcmp(azEnc[SQLITE_UTF16LE],"utf16le")==0 );
    //assert( strcmp(azEnc[SQLITE_UTF16BE],"utf16be")==0 );

    if (p->xSFunc == 0) {
      continue;
    }
    if ((p->funcFlags & SQLITE_FUNC_INTERNAL) != 0 && showInternFuncs == 0) {
      continue;
    }
    if (p->xValue != 0) {
      zType = "w";
    } else if (p->xFinalize != 0) {
      zType = "a";
    } else {
      zType = "s";
    }
    sqlite3VdbeMultiLoad(v,1,"sissii",p->zName,isBuiltin,zType,
        pragmaFunclistLine_azEnc[p->funcFlags & SQLITE_FUNC_ENCMASK],p->nArg,
            (p->funcFlags & mask) ^ SQLITE_INNOCUOUS);
  }
}

//Helper subroutine for PRAGMA integrity_check:
//Generate code to output a single-column result row with a value of the
//string held in register 3.  Decrement the result count in register 1
//and halt if the maximum number of result rows have been issued.
//If iCol is not negative, then after the result row has been output,
//also load column iCol of cursor iCur into register 3. This is to ensure
//the cursor's column cache is valid after it is invalidated by the
//OP_ResultRow.
I32 integrityCheckResultRow(CVdbe *v, I32 iCur, I32 iCol)
{
  I64 addr;
  sqlite3VdbeAddOp2(v,OP_ResultRow,3,1);
  addr = sqlite3VdbeAddOp3(v,OP_IfPos,1,sqlite3VdbeCurrentAddr(v) + 2,1);
  sqlite3VdbeAddOp0(v,OP_Halt);
  if (iCol >= 0) {
    sqlite3VdbeAddOp3(v,OP_Column,iCur,iCol,3);
    sqlite3VdbeTypeofColumn(v,3);
  }
  return addr;
}

//Should table pTab be skipped when doing an integrity_check?
//Return true or false.
//If pObjTab is not null, the return true if pTab matches pObjTab.
//If pObjTab is null, then return true only if pTab is an imposter table.
I32 tableSkipIntegrityCheck(CTable *pTab, CTable *pObjTab)
{
  if (pObjTab) {
    return pTab != pObjTab;
  } else {
    return (pTab->tabFlags & TF_Imposter) != 0;
  }
}

//Process a pragma statement.
//Pragmas are of this form:
//     PRAGMA [schema.]id [= value]
//The identifier might also be a string.  The value is a string, and
//identifier, or a number.  If minusFlag is true, then the value is
//a number that was preceded by a minus sign.
//If the left side is "database.id" then pId1 is the database name
//and pId2 is the id.  If the left side is just "id" then pId1 is the
//id and pId2 is any empty string.
U0 sqlite3Pragma(CParse *pParse, CToken *pId1, CToken *pId2, CToken *pValue, I32 minusFlag)
{
  I64 sq_t1;
  I64 sq_t2;
  U8 *sq_t3;
  I64 sq_t4;
  U8 *sq_t5;
  U8 *sq_t6;
  I64 sq_t7;
  U8 *sq_t8;
  I64 sq_t9;
  I64 sq_t10;
  U8 *zLeft = 0;  //Nul-terminated UTF-8 string <id>
  U8 *zRight = 0;  //Nul-terminated UTF-8 string <value>, or NULL
  U8 *zDb = 0;  //The database name
  CToken *pId;  //Pointer to <id> token
  U8 *aFcntl[4];  //Argument to SQLITE_FCNTL_PRAGMA
  I64 iDb;  //Database index for <database>
  I64 rc;  //return value form SQLITE_FCNTL_PRAGMA
  Csqlite3 *db = pParse->db;  //The database connection
  CDb *pDb;  //The specific database being pragmaed
  CVdbe *v = sqlite3GetVdbe(pParse);  //Prepared statement
  CPragmaName *pPragma;  //The pragma

  if (v == 0) {
    return;
  }
  sqlite3VdbeRunOnlyOnce(v);
  pParse->nMem = 2;

  // Interpret the [schema.] part of the pragma statement. iDb is the
  //index of the database this pragma is being applied to in db.aDb[].
  iDb = sqlite3TwoPartName(pParse,pId1,pId2,&pId);
  if (iDb < 0) {
    return;
  }
  pDb = &db->aDb[iDb];

  // If the temp database has been explicitly named as part of the
  //pragma, make sure it is open.
  if (iDb == 1 && sqlite3OpenTempDatabase(pParse)) {
    return;
  }

  zLeft = sqlite3NameFromToken(db,pId);
  if (!zLeft) {
    return;
  }
  if (minusFlag) {
    zRight = sqlite3MPrintf(db,"-%T",pValue);
  } else {
    zRight = sqlite3NameFromToken(db,pValue);
  }

  //assert( pId2 );
  if (pId2->n > 0) {
    zDb = pDb->zDbSName;
  } else {
    zDb = 0;
  }
  if (0) {
    goto pragma_out;
  }

  // Send an SQLITE_FCNTL_PRAGMA file-control to the underlying VFS
  //connection.  If it returns SQLITE_OK, then assume that the VFS
  //handled the pragma and generate a no-op prepared statement.

  //IMPLEMENTATION-OF: R-12238-55120 Whenever a PRAGMA statement is parsed,
  //an SQLITE_FCNTL_PRAGMA file control is sent to the open sqlite3_file
  //object corresponding to the database file to which the pragma
  //statement refers.

  //IMPLEMENTATION-OF: R-29875-31678 The argument to the SQLITE_FCNTL_PRAGMA
  //file control is an array of pointers to strings (char**) in which the
  //second element of the array is the name of the pragma and the third
  //element is the argument to the pragma or NULL if the pragma has no
  //argument.
  aFcntl[0] = 0;
  aFcntl[1] = zLeft;
  aFcntl[2] = zRight;
  aFcntl[3] = 0;
  db->busyHandler.nBusy = 0;
  rc = sqi_sqlite3_file_control(db,zDb,SQLITE_FCNTL_PRAGMA,(&aFcntl[0])(U8 *));
  if (rc == SQLITE_OK) {
    sqlite3VdbeSetNumCols(v,1);
    sqlite3VdbeSetColName(v,0,COLNAME_NAME,aFcntl[0],SQLITE_TRANSIENT);
    returnSingleText(v,aFcntl[0]);
    sqlite3_free(aFcntl[0]);
    goto pragma_out;
  }
  if (rc != SQLITE_NOTFOUND) {
    if (aFcntl[0]) {
      sqlite3ErrorMsg(pParse,"%s",aFcntl[0]);
      sqlite3_free(aFcntl[0]);
    }
    pParse->nErr++;
    pParse->rc = rc;
    goto pragma_out;
  }

  // Locate the pragma in the lookup table
  pPragma = pragmaLocate(zLeft);
  if (pPragma == 0) {
    // IMP: R-43042-22504 No error messages are generated if an
    //unknown pragma is issued.
    goto pragma_out;
  }

  // Make sure the database schema is loaded if the pragma requires that
  if ((pPragma->mPragFlg & PragFlg_NeedSchema) != 0) {
    if (sqlite3ReadSchema(pParse)) {
      goto pragma_out;
    }
  }

  // Register the result column names for pragmas that return results
  if ((pPragma->mPragFlg & PragFlg_NoColumns) == 0 &&
      ((pPragma->mPragFlg & PragFlg_NoColumns1) == 0 || zRight == 0)) {
    setPragmaResultColumnNames(v,pPragma);
  }

  // Jump to the appropriate pragma handler
  switch (pPragma->ePragTyp) {
    // !SQLITE_OMIT_PAGER_PRAGMAS && !SQLITE_OMIT_DEPRECATED

    // PRAGMA [schema.]page_size
    // PRAGMA [schema.]page_size=N

    //The first form reports the current setting for the
    //database page size in bytes.  The second form sets the
    //database page size value.  The value can only be set if
    //the database has not yet been created.
    case PragTyp_PAGE_SIZE:
    {
      CBtree *pBt = pDb->pBt;
      //assert( pBt!=0 );
      if (!zRight) {
        I64 size;
        if (pBt) {
          sq_t1 = sqlite3BtreeGetPageSize(pBt);
        } else {
          sq_t1 = 0;
        }
        size = sq_t1;
        returnSingleInt(v,size);
      } else {
        // Malloc may fail when setting the page-size, as there is an internal
        //buffer that the pager module resizes using sqlite3_realloc().
        db->nextPagesize = sqlite3Atoi(zRight);
        if (SQLITE_NOMEM == sqlite3BtreeSetPageSize(pBt,db->nextPagesize,0,0)) {
          sqlite3OomFault(db);
        }
      }
      break;
    }

    // PRAGMA [schema.]secure_delete
    // PRAGMA [schema.]secure_delete=ON/OFF/FAST

    //The first form reports the current setting for the
    //secure_delete flag.  The second form changes the secure_delete
    //flag setting and reports the new value.
    case PragTyp_SECURE_DELETE:
    {
      pBt = pDb->pBt;
      I64 b = -1;
      //assert( pBt!=0 );
      if (zRight) {
        if (sqlite3_stricmp(zRight,"fast") == 0) {
          b = 2;
        } else {
          b = sqlite3GetBoolean(zRight,0);
        }
      }
      if (pId2->n == 0 && b >= 0) {
        I64 ii;
        for (ii = 0; ii < db->nDb; ii++) {
          sqlite3BtreeSecureDelete(db->aDb[ii].pBt,b);
        }
      }
      b = sqlite3BtreeSecureDelete(pBt,b);
      returnSingleInt(v,b);
      break;
    }

    // PRAGMA [schema.]max_page_count
    // PRAGMA [schema.]max_page_count=N

    //The first form reports the current setting for the
    //maximum number of pages in the database file.  The
    //second form attempts to change this setting.  Both
    //forms return the current setting.

    //The absolute value of N is used.  This is undocumented and might
    //change.  The only purpose is to provide an easy way to test
    //the sqlite3AbsInt32() function.

    // PRAGMA [schema.]page_count

    //Return the number of pages in the specified database.
    case PragTyp_PAGE_COUNT:
    {
      I64 iReg;
      I64 x = 0;
      sqlite3CodeVerifySchema(pParse,iDb);
      iReg = SqI32(++pParse->nMem);
      if (sqlite3UpperToLower[zLeft[0]] == 'p') {
        sqlite3VdbeAddOp2(v,OP_Pagecount,iDb,iReg);
      } else {
        if (zRight && sqlite3DecOrHexToI64(zRight,&x) == 0) {
          if (x < 0) {
            x = 0;
          } else if (x > 0xfffffffe) {
            x = 0xfffffffe;
          }
        } else {
          x = 0;
        }
        sqlite3VdbeAddOp3(v,OP_MaxPgcnt,iDb,iReg,SqI32(x));
      }
      sqlite3VdbeAddOp2(v,OP_ResultRow,iReg,1);
      break;
    }

    // PRAGMA [schema.]locking_mode
    // PRAGMA [schema.]locking_mode = (normal|exclusive)
    case PragTyp_LOCKING_MODE:
    {
      U8 *zRet = "normal";
      I64 eMode = getLockingMode(zRight);

      if (pId2->n == 0 && eMode == PAGER_LOCKINGMODE_QUERY) {
        // Simple "PRAGMA locking_mode;" statement. This is a query for
        //the current default locking mode (which may be different to
        //the locking-mode of the main database).
        eMode = db->dfltLockMode;
      } else {
        CPager *pPager;
        if (pId2->n == 0) {
          // This indicates that no database name was specified as part
          //of the PRAGMA command. In this case the locking-mode must be
          //set on all attached databases, as well as the main db file.

          //Also, the sqlite3.dfltLockMode variable is set so that
          //any subsequently attached databases also use the specified
          //locking mode.
          //assert(pDb==&db->aDb[0]);
          for (ii = 2; ii < db->nDb; ii++) {
            pPager = sqlite3BtreePager(db->aDb[ii].pBt);
            sqlite3PagerLockingMode(pPager,eMode);
          }
          db->dfltLockMode = eMode & 0xFF;
        }
        pPager = sqlite3BtreePager(pDb->pBt);
        eMode = sqlite3PagerLockingMode(pPager,eMode);
      }

      //assert( eMode==PAGER_LOCKINGMODE_NORMAL
      //            || eMode==PAGER_LOCKINGMODE_EXCLUSIVE );
      if (eMode == PAGER_LOCKINGMODE_EXCLUSIVE) {
        zRet = "exclusive";
      }
      returnSingleText(v,zRet);
      break;
    }

    // PRAGMA [schema.]journal_mode
    // PRAGMA [schema.]journal_mode =
    //                     (delete|persist|off|truncate|memory|wal|off)
    case PragTyp_JOURNAL_MODE:
    {
      // One of the PAGER_JOURNALMODE_XXX symbols  //Loop counter

      if (zRight == 0) {
        // If there is no "=MODE" part of the pragma, do a query for the
        //current mode
        eMode = PAGER_JOURNALMODE_QUERY;
      } else {
        U8 *zMode;
        I64 n = sqlite3Strlen30(zRight);
        for (eMode = 0; (zMode = sqlite3JournalModename(eMode)) != 0; eMode++) {
          if (sqlite3_strnicmp(zRight,zMode,n) == 0) {
            break;
          }
        }
        if (!zMode) {
          // If the "=MODE" part does not match any known journal mode,
          //then do a query
          eMode = PAGER_JOURNALMODE_QUERY;
        }
        if (eMode == PAGER_JOURNALMODE_OFF && (db->flags & SQLITE_Defensive) != 0) {
          // Do not allow journal-mode "OFF" in defensive since the database
          //can become corrupted using ordinary SQL when the journal is off
          eMode = PAGER_JOURNALMODE_QUERY;
        }
      }
      if (eMode == PAGER_JOURNALMODE_QUERY && pId2->n == 0) {
        // Convert "PRAGMA journal_mode" into "PRAGMA main.journal_mode"
        iDb = 0;
        pId2->n = 1;
      }
      for (ii = db->nDb - 1; ii >= 0; ii--) {
        if (db->aDb[ii].pBt && (ii == iDb || pId2->n == 0)) {
          sqlite3VdbeUsesBtree(v,ii);
          sqlite3VdbeAddOp3(v,OP_JournalMode,ii,1,eMode);
        }
      }
      sqlite3VdbeAddOp2(v,OP_ResultRow,1,1);
      break;
    }

    // PRAGMA [schema.]journal_size_limit
    // PRAGMA [schema.]journal_size_limit=N

    //Get or set the size limit on rollback journal files.
    case PragTyp_JOURNAL_SIZE_LIMIT:
    {
      pPager = sqlite3BtreePager(pDb->pBt);
      I64 iLimit = -2;
      if (zRight) {
        sqlite3DecOrHexToI64(zRight,&iLimit);
        if (iLimit < -1) {
          iLimit = -1;
        }
      }
      iLimit = sqlite3PagerJournalSizeLimit(pPager,iLimit);
      returnSingleInt(v,iLimit);
      break;
    }

    // SQLITE_OMIT_PAGER_PRAGMAS

    // PRAGMA [schema.]auto_vacuum
    // PRAGMA [schema.]auto_vacuum=N

    //Get or set the value of the database 'auto-vacuum' parameter.
    //The value is one of:  0 NONE 1 FULL 2 INCREMENTAL
    case PragTyp_AUTO_VACUUM:
    {
      pBt = pDb->pBt;
      //assert( pBt!=0 );
      if (!zRight) {
        returnSingleInt(v,sqlite3BtreeGetAutoVacuum(pBt));
      } else {
        I64 eAuto = getAutoVacuum(zRight);
        //assert( eAuto>=0 && eAuto<=2 );
        db->nextAutovac = eAuto & 0xFF;
        // Call SetAutoVacuum() to set initialize the internal auto and
        //incr-vacuum flags. This is required in case this connection
        //creates the database file. It is important that it is created
        //as an auto-vacuum capable db.
        rc = sqlite3BtreeSetAutoVacuum(pBt,eAuto);
        if (rc == SQLITE_OK && (eAuto == 1 || eAuto == 2)) {
          // When setting the auto_vacuum mode to either "full" or
          //"incremental", write the value of meta[6] in the database
          //file. Before writing to meta[6], check that meta[3] indicates
          //that this really is an auto-vacuum capable database.
          CVdbeOp *aOp;
          I64 iAddr = sqlite3VdbeCurrentAddr(v);
          aOp = sqlite3VdbeAddOpList(v,5*sizeof(CVdbeOpList)/sizeof(CVdbeOpList),
              sqlite3Pragma_setMeta6,sqlite3Pragma_iLn);
          if (0) {
            break;
          }
          aOp[0].p1 = iDb;
          aOp[1].p1 = iDb;
          aOp[2].p2 = iAddr + 4;
          aOp[4].p1 = iDb;
          aOp[4].p3 = eAuto - 1;
          sqlite3VdbeUsesBtree(v,iDb);
        }
      }
      break;
    }

    // PRAGMA [schema.]incremental_vacuum(N)

    //Do N steps of incremental vacuuming on a database.
    case PragTyp_INCREMENTAL_VACUUM:
    {
      I32 iLimit2 = 0;
      I64 addr;
      if (zRight == 0 || !sqlite3GetInt32(zRight,&iLimit2) || iLimit2 <= 0) {
        iLimit2 = 0x7fffffff;
      }
      sqlite3BeginWriteOperation(pParse,0,iDb);
      sqlite3VdbeAddOp2(v,OP_Integer,iLimit2,1);
      addr = sqlite3VdbeAddOp1(v,OP_IncrVacuum,iDb);
      sqlite3VdbeAddOp1(v,OP_ResultRow,1);
      sqlite3VdbeAddOp2(v,OP_AddImm,1,-1);
      sqlite3VdbeAddOp2(v,OP_IfPos,1,addr);
      sqlite3VdbeJumpHere(v,addr);
      break;
    }

    // PRAGMA [schema.]cache_size
    // PRAGMA [schema.]cache_size=N

    //The first form reports the current local setting for the
    //page cache size. The second form sets the local
    //page cache size value.  If N is positive then that is the
    //number of pages in the cache.  If N is negative, then the
    //number of pages is adjusted so that the cache uses -N kibibytes
    //of memory.
    case PragTyp_CACHE_SIZE:
    {
      //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
      if (!zRight) {
        returnSingleInt(v,pDb->pSchema->cache_size);
      } else {
        size = sqlite3Atoi(zRight);
        pDb->pSchema->cache_size = size;
        sqlite3BtreeSetCacheSize(pDb->pBt,pDb->pSchema->cache_size);
      }
      break;
    }

    // PRAGMA [schema.]cache_spill
    // PRAGMA cache_spill=BOOLEAN
    // PRAGMA [schema.]cache_spill=N

    //The first form reports the current local setting for the
    //page cache spill size. The second form turns cache spill on
    //or off.  When turning cache spill on, the size is set to the
    //current cache_size.  The third form sets a spill size that
    //may be different form the cache size.
    //If N is positive then that is the
    //number of pages in the cache.  If N is negative, then the
    //number of pages is adjusted so that the cache uses -N kibibytes
    //of memory.

    //If the number of cache_spill pages is less then the number of
    //cache_size pages, no spilling occurs until the page count exceeds
    //the number of cache_size pages.

    //The cache_spill=BOOLEAN setting applies to all attached schemas,
    //not just the schema specified.
    case PragTyp_CACHE_SPILL:
    {
      //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
      if (!zRight) {
        if ((db->flags & SQLITE_CacheSpill) == 0) {
          sq_t2 = 0;
        } else {
          sq_t2 = sqlite3BtreeSetSpillSize(pDb->pBt,0);
        }
        returnSingleInt(v,sq_t2);
      } else {
        I32 size2 = 1;
        if (sqlite3GetInt32(zRight,&size2)) {
          sqlite3BtreeSetSpillSize(pDb->pBt,size2);
        }
        if (sqlite3GetBoolean(zRight,size2 != 0)) {
          db->flags |= SQLITE_CacheSpill;
        } else {
          db->flags &= 0xFFFFFFFFFFFFFFDF;
        }
        setAllPagerFlags(db);
      }
      break;
    }

    // PRAGMA [schema.]mmap_size(N)

    //Used to set mapping size limit. The mapping size limit is
    //used to limit the aggregate size of all memory mapped regions of the
    //database file. If this parameter is set to zero, then memory mapping
    //is not used at all.  If N is negative, then the default memory map
    //limit determined by sqlite3_config(SQLITE_CONFIG_MMAP_SIZE) is set.
    //The parameter N is measured in bytes.

    //This value is advisory.  The underlying VFS is free to memory map
    //as little or as much as it wants.  Except, if N is set to 0 then the
    //upper layers will never invoke the xFetch interfaces to the VFS.
    case PragTyp_MMAP_SIZE:
    {
      I64 sz;

      sz = 0;
      rc = SQLITE_OK;
      if (rc == SQLITE_OK) {
        returnSingleInt(v,sz);
      } else if (rc != SQLITE_NOTFOUND) {
        pParse->nErr++;
        pParse->rc = rc;
      }
      break;
    }

    //  PRAGMA temp_store
    //  PRAGMA temp_store = "default"|"memory"|"file"

    //Return or set the local value of the temp_store flag.  Changing
    //the local value does not make changes to the disk file and the default
    //value will be restored the next time the database is opened.

    //Note that it is possible for the library compile-time options to
    //override this setting
    case PragTyp_TEMP_STORE:
    {
      if (!zRight) {
        returnSingleInt(v,db->temp_store);
      } else {
        changeTempStorage(pParse,zRight);
      }
      break;
    }

    //  PRAGMA temp_store_directory
    //  PRAGMA temp_store_directory = ""|"directory_name"

    //Return or set the local value of the temp_store_directory flag.  Changing
    //the value sets a specific directory to be used for temporary files.
    //Setting to a null string reverts to the default temporary directory search.
    //If temporary directory is changed, then invalidateTempStorage.
    case PragTyp_TEMP_STORE_DIRECTORY:
    {
      if (!zRight) {
        returnSingleText(v,sqlite3_temp_directory);
      } else {
        if (zRight[0]) {
          I32 res;
          rc = sqlite3OsAccess(db->pVfs,zRight,SQLITE_ACCESS_READWRITE,&res);
          if (rc != SQLITE_OK || res == 0) {
            sqlite3ErrorMsg(pParse,"not a writable directory");
            goto pragma_out;
          }
        }
        if (3 == 0 || (3 == 1 && db->temp_store <= 1) || (3 == 2 && db->temp_store == 1)) {
          invalidateTempStorage(pParse);
        }
        sqlite3_free(sqlite3_temp_directory);
        if (zRight[0]) {
          sqlite3_temp_directory = sqlite3_mprintf("%s",zRight);
        } else {
          sqlite3_temp_directory = 0;
        }
        // SQLITE_OMIT_WSD
      }
      break;
    }

    // SQLITE_ENABLE_LOCKING_STYLE

    //  PRAGMA [schema.]synchronous
    //  PRAGMA [schema.]synchronous=OFF|ON|NORMAL|FULL|EXTRA

    //Return or set the local value of the synchronous flag.  Changing
    //the local value does not make changes to the disk file and the
    //default value will be restored the next time the database is
    //opened.
    case PragTyp_SYNCHRONOUS:
    {
      if (!zRight) {
        returnSingleInt(v,pDb->safety_level - 1);
      } else if (!db->autoCommit) {
        sqlite3ErrorMsg(pParse,"Safety level may not be changed inside a transaction");
      } else if (iDb != 1) {
        I64 iLevel;
        if (sqlite3CtypeMap[zRight[0]] & 4) {
          iLevel = sqlite3Atoi(zRight);
        } else {
          iLevel = getSafetyLevel(zRight,0,1);
        }
        iLevel = (iLevel + 1) & PAGER_SYNCHRONOUS_MASK;
        if (iLevel == 0) {
          iLevel = 1;
        }
        pDb->safety_level = iLevel;
        pDb->bSyncSet = 1;
        setAllPagerFlags(db);
      }
      break;
    }
    // SQLITE_OMIT_PAGER_PRAGMAS

    case PragTyp_FLAG:
    {
      if (zRight == 0) {
        setPragmaResultColumnNames(v,pPragma);
        returnSingleInt(v,(db->flags & pPragma->iArg) != 0);
      } else {
        U64 mask = pPragma->iArg;  //Mask of bits to set or clear.
        if (db->autoCommit == 0) {
          // Foreign key support may not be enabled or disabled while not
          //in auto-commit mode.
          mask &= -16385;
        }

        if (sqlite3GetBoolean(zRight,0)) {
          if ((mask & SQLITE_WriteSchema) == 0 || (db->flags & SQLITE_Defensive) == 0) {
            db->flags |= mask;
          }
        } else {
          db->flags &= ~mask;
          if (mask == SQLITE_DeferFKs) {
            db->nDeferredImmCons = 0;
            db->nDeferredCons = 0;
          }
          if ((mask & SQLITE_WriteSchema) != 0 && sqlite3_stricmp(zRight,"reset") == 0) {
            // IMP: R-60817-01178 If the argument is "RESET" then schema
            //writing is disabled (as with "PRAGMA writable_schema=OFF") and,
            //in addition, the schema is reloaded.
            sqlite3ResetAllSchemasOfConnection(db);
          }
        }

        // Many of the flag-pragmas modify the code generated by the SQL
        //compiler (eg. count_changes). So add an opcode to expire all
        //compiled SQL statements after modifying a pragma value.
        sqlite3VdbeAddOp0(v,OP_Expire);
        setAllPagerFlags(db);
      }
      break;
    }
    // SQLITE_OMIT_FLAG_PRAGMAS

    //  PRAGMA table_info(<table>)

    //Return a single row for each column of the named table. The columns of
    //the returned data set are:

    //cid:        Column id (numbered from left to right, starting at 0)
    //name:       Column name
    //type:       Column declaration type.
    //notnull:    True if 'NOT NULL' is part of column declaration
    //dflt_value: The default value for the column, if any.
    //pk:         Non-zero for PK fields.
    case PragTyp_TABLE_INFO:
    if (zRight) {
      CTable *pTab;
      sqlite3CodeVerifyNamedSchema(pParse,zDb);
      pTab = sqlite3LocateTable(pParse,LOCATE_NOERR,zRight,zDb);
      if (pTab) {
        I64 i;
        I64 k;
        I64 nHidden = 0;
        CColumn *pCol;
        CIndex *pPk = sqlite3PrimaryKeyIndex(pTab);
        pParse->nMem = 7;
        sqlite3ViewGetColumnNames(pParse,pTab);
        for (i = 0,pCol = pTab->aCol; i < pTab->nCol; i++,pCol++) {
          I64 isHidden = 0;
          CExpr *pColExpr;
          if (pCol->colFlags & COLFLAG_NOINSERT) {
            if (pPragma->iArg == 0) {
              nHidden++;
              continue;
            }
            if (pCol->colFlags & COLFLAG_VIRTUAL) {
              isHidden = 2;  //GENERATED ALWAYS AS ... VIRTUAL
            } else if (pCol->colFlags & COLFLAG_STORED) {
              isHidden = 3;  //GENERATED ALWAYS AS ... STORED
            } else {
              //assert( pCol->colFlags & COLFLAG_HIDDEN );
              isHidden = 1;  //HIDDEN
            }
          }
          if ((pCol->colFlags & COLFLAG_PRIMKEY) == 0) {
            k = 0;
          } else if (pPk == 0) {
            k = 1;
          } else {
            for (k = 1; k <= pTab->nCol && pPk->aiColumn[k - 1] != i; k++) {
            }
          }
          pColExpr = sqlite3ColumnExpr(pTab,pCol);
          //assert( pColExpr==0 || pColExpr->op==TK_SPAN || isHidden>=2 );
          //assert( pColExpr==0 || !ExprHasProperty(pColExpr, EP_IntValue)
          //                  || isHidden>=2 );
          if (pPragma->iArg) {
            sq_t3 = "issisii";
          } else {
            sq_t3 = "issisi";
          }
          if (pCol->notNull) {
            sq_t4 = 1;
          } else {
            sq_t4 = 0;
          }
          if (isHidden >= 2 || pColExpr == 0) {
            sq_t5 = 0;
          } else {
            sq_t5 = pColExpr->u.zToken;
          }
          sqlite3VdbeMultiLoad(v,1,sq_t3,i - nHidden,pCol->zCnName,sqlite3ColumnType(pCol,""),sq_t4,
              sq_t5,k,isHidden);
        }
      }
    }
    break;

    //  PRAGMA table_list

    //Return a single row for each table, virtual table, or view in the
    //entire schema.

    //schema:     Name of attached database hold this table
    //name:       Name of the table itself
    //type:       "table", "view", "virtual", "shadow"
    //ncol:       Number of columns
    //wr:         True for a WITHOUT ROWID table
    //strict:     True for a STRICT table
    case PragTyp_TABLE_LIST:
    {
      pParse->nMem = 6;
      sqlite3CodeVerifyNamedSchema(pParse,zDb);
      for (ii = 0; ii < db->nDb; ii++) {
        CHashElem *k2;
        CSqHash *pHash;
        I64 initNCol;
        if (zDb && sqlite3_stricmp(zDb,db->aDb[ii].zDbSName) != 0) {
          continue;
        }

        // Ensure that the Table.nCol field is initialized for all views
        //and virtual tables.  Each time we initialize a Table.nCol value
        //for a table, that can potentially disrupt the hash table, so restart
        //the initialization scan.
        pHash = &db->aDb[ii].pSchema->tblHash;
        initNCol = SqI32(pHash->count);
        while (initNCol--) {
          for (k2 = pHash->first; 1; k2 = k2->next) {
            if (k2 == 0) {
              initNCol = 0;
              break;
            }
            pTab = k2->data;
            if (pTab->nCol == 0) {
              U8 *zSql = sqlite3MPrintf(db,"SELECT*FROM\"%w\"",pTab->zName);
              if (zSql) {
                Csqlite3_stmt *pDummy = 0;
                sqi_sqlite3_prepare_v3(db,zSql,-1,SQLITE_PREPARE_DONT_LOG,&pDummy,0);
                sqi_sqlite3_finalize(pDummy);
                sqlite3DbFree(db,zSql);
              }
              if (db->mallocFailed) {
                sqlite3ErrorMsg(db->pParse,"out of memory");
                db->pParse->rc = SQLITE_NOMEM_BKPT;
              }
              pHash = &db->aDb[ii].pSchema->tblHash;
              break;
            }
          }
        }

        for (k2 = pHash->first; k2; k2 = k2->next) {
          pTab = k2->data;
          U8 *zType;
          if (zRight && sqlite3_stricmp(zRight,pTab->zName) != 0) {
            continue;
          }
          if (pTab->eTabType == 2) {
            zType = "view";
          } else if (0) {
            zType = "virtual";
          } else if (pTab->tabFlags & TF_Shadow) {
            zType = "shadow";
          } else {
            zType = "table";
          }
          sqlite3VdbeMultiLoad(v,1,"sssiii",db->aDb[ii].zDbSName,
              sqlite3PreferredTableName(pTab->zName),zType,pTab->nCol,
                  (pTab->tabFlags & TF_WithoutRowid) != 0,(pTab->tabFlags & TF_Strict) != 0);
        }
      }
    }
    break;

    case PragTyp_INDEX_INFO:
    if (zRight) {
      CIndex *pIdx;
      pIdx = sqlite3FindIndex(db,zRight,zDb);
      if (pIdx == 0) {
        // If there is no index named zRight, check to see if there is a
        //WITHOUT ROWID table named zRight, and if there is, show the
        //structure of the PRIMARY KEY index for that table.
        pTab = sqlite3LocateTable(pParse,LOCATE_NOERR,zRight,zDb);
        if (pTab && !((pTab->tabFlags & 128) == 0)) {
          pIdx = sqlite3PrimaryKeyIndex(pTab);
        }
      }
      if (pIdx) {
        I64 iIdxDb = sqlite3SchemaToIndex(db,pIdx->pSchema);
        I64 mx;
        if (pPragma->iArg) {
          // PRAGMA index_xinfo (newer version with more rows and columns)
          mx = pIdx->nColumn;
          pParse->nMem = 6;
        } else {
          // PRAGMA index_info (legacy version)
          mx = pIdx->nKeyCol;
          pParse->nMem = 3;
        }
        pTab = pIdx->pTable;
        sqlite3CodeVerifySchema(pParse,iIdxDb);
        //assert( pParse->nMem<=pPragma->nPragCName );
        for (i = 0; i < mx; i++) {
          I64 cnum = pIdx->aiColumn[i];
          if (cnum < 0) {
            sq_t6 = 0;
          } else {
            sq_t6 = pTab->aCol[cnum].zCnName;
          }
          sqlite3VdbeMultiLoad(v,1,"iisX",i,cnum,sq_t6);
          if (pPragma->iArg) {
            sqlite3VdbeMultiLoad(v,4,"isiX",pIdx->aSortOrder[i],pIdx->azColl[i],
                i < (pIdx->nKeyCol | 0));
          }
          sqlite3VdbeAddOp2(v,OP_ResultRow,1,pParse->nMem);
        }
      }
    }
    break;

    case PragTyp_INDEX_LIST:
    if (zRight) {
      pTab = sqlite3FindTable(db,zRight,zDb);
      if (pTab) {
        I64 iTabDb = sqlite3SchemaToIndex(db,pTab->pSchema);
        pParse->nMem = 5;
        sqlite3CodeVerifySchema(pParse,iTabDb);
        for (pIdx = pTab->pIndex,i = 0; pIdx; pIdx = pIdx->pNext,i++) {
          U8 *azOrigin[3];
          azOrigin[0] = "c";
          azOrigin[1] = "u";
          azOrigin[2] = "pk";
          sqlite3VdbeMultiLoad(v,1,"isisi",i,pIdx->zName,pIdx->onError != 0,azOrigin[pIdx->idxType],
              pIdx->pPartIdxWhere != 0);
        }
      }
    }
    break;

    case PragTyp_DATABASE_LIST:
    {
      pParse->nMem = 3;
      for (i = 0; i < db->nDb; i++) {
        if (db->aDb[i].pBt == 0) {
          continue;
        }
        //assert( db->aDb[i].zDbSName!=0 );
        sqlite3VdbeMultiLoad(v,1,"iss",i,db->aDb[i].zDbSName,
            sqlite3BtreeGetFilename(db->aDb[i].pBt));
      }
    }
    break;

    case PragTyp_COLLATION_LIST:
    {
      i = 0;
      CHashElem *p;
      pParse->nMem = 2;
      for (p = db->aCollSeq.first; p; p = p->next) {
        CCollSeq *pColl = p->data(CCollSeq *);
        sqlite3VdbeMultiLoad(v,1,"is",i++,pColl->zName);
      }
    }
    break;

    case PragTyp_FUNCTION_LIST:
    {
      CHashElem *j;
      CFuncDef *p2;
      I64 showInternFunc = (db->mDbFlags & DBFLAG_InternalFunc) != 0;
      pParse->nMem = 6;
      for (i = 0; i < SQLITE_FUNC_HASH_SZ; i++) {
        for (p2 = sqlite3BuiltinFunctions.a[i]; p2; p2 = p2->u.pHash) {
          //assert( p->funcFlags & SQLITE_FUNC_BUILTIN );
          pragmaFunclistLine(v,p2,1,showInternFunc);
        }
      }
      for (j = db->aFunc.first; j; j = j->next) {
        p2 = j->data(CFuncDef *);
        //assert( (p->funcFlags & SQLITE_FUNC_BUILTIN)==0 );
        pragmaFunclistLine(v,p2,0,showInternFunc);
      }
    }
    break;

    // SQLITE_OMIT_VIRTUALTABLE

    case PragTyp_PRAGMA_LIST:
    {
      for (i = 0; i < 60*sizeof(CPragmaName)/sizeof(CPragmaName); i++) {
        sqlite3VdbeMultiLoad(v,1,"s",aPragmaName[i].zName);
      }
    }
    break;
    // SQLITE_INTROSPECTION_PRAGMAS

    // SQLITE_OMIT_SCHEMA_PRAGMAS

    case PragTyp_FOREIGN_KEY_LIST:
    if (zRight) {
      CFKey *pFK;
      pTab = sqlite3FindTable(db,zRight,zDb);
      if (pTab && pTab->eTabType == 0) {
        pFK = pTab->u.tab.pFKey;
        if (pFK) {
          iTabDb = sqlite3SchemaToIndex(db,pTab->pSchema);
          i = 0;
          pParse->nMem = 8;
          sqlite3CodeVerifySchema(pParse,iTabDb);
          while (pFK) {
            I64 j2;
            for (j2 = 0; j2 < pFK->nCol; j2++) {
              sqlite3VdbeMultiLoad(v,1,"iissssss",i,j2,pFK->zTo,
                  pTab->aCol[pFK->aCol[j2].iFrom].zCnName,pFK->aCol[j2].zCol,
                      actionName(pFK->aAction[1]),actionName(pFK->aAction[0]),"NONE");
            }
            ++i;
            pFK = pFK->pNextFrom;
          }
        }
      }
    }
    break;
    // !defined(SQLITE_OMIT_FOREIGN_KEY)

    case PragTyp_FOREIGN_KEY_CHECK:
    {
      // A foreign key constraint  //Child table contain "REFERENCES" keyword
      CTable *pParent;  //Parent table that child points to  //Index in the parent table  //Loop counter:  Foreign key number for pTab  //Loop counter:  Field of the foreign key  //Loop counter:  Next table in schema
      I64 x2;  //result variable
      I64 regResult;  //3 registers to hold a result row
      I64 regRow;  //Registers to hold a row from pTab
      I64 addrTop;  //Top of a loop checking foreign keys
      I64 addrOk;  //Jump here if the key is OK
      I32 *aiCols;  //child to parent column mapping

      regResult = pParse->nMem + 1;
      pParse->nMem += 4;
      regRow = SqI32(++pParse->nMem);
      k2 = db->aDb[iDb].pSchema->tblHash.first;
      while (k2) {
        if (zRight) {
          pTab = sqlite3LocateTable(pParse,0,zRight,zDb);
          k2 = 0;
        } else {
          pTab = k2->data(CTable *);
          k2 = k2->next;
        }
        if (pTab == 0 || !(pTab->eTabType == 0) || pTab->u.tab.pFKey == 0) {
          continue;
        }
        iDb = sqlite3SchemaToIndex(db,pTab->pSchema);
        zDb = db->aDb[iDb].zDbSName;
        sqlite3CodeVerifySchema(pParse,iDb);
        sqlite3TouchRegister(pParse,pTab->nCol + regRow);
        sqlite3OpenTable(pParse,0,iDb,pTab,OP_OpenRead);
        sqlite3VdbeLoadString(v,regResult,pTab->zName);
        //assert( IsOrdinaryTable(pTab) );
        for (i = 1,pFK = pTab->u.tab.pFKey; pFK; i++,pFK = pFK->pNextFrom) {
          pParent = sqlite3FindTable(db,pFK->zTo,zDb);
          if (pParent == 0) {
            continue;
          }
          pIdx = 0;
          x2 = sqlite3FkLocateIndex(pParse,pParent,pFK,&pIdx,0);
          if (x2 == 0) {
            if (pIdx == 0) {
              sqlite3OpenTable(pParse,i,iDb,pParent,OP_OpenRead);
            } else {
              sqlite3VdbeAddOp3(v,OP_OpenRead,i,SqI32(pIdx->tnum),iDb);
              sqlite3VdbeSetP4KeyInfo(pParse,pIdx);
            }
          } else {
            k2 = 0;
            break;
          }
        }
        //assert( pParse->nErr>0 || pFK==0 );
        if (pFK) {
          break;
        }
        if (pParse->nTab < i) {
          pParse->nTab = i;
        }
        addrTop = sqlite3VdbeAddOp1(v,OP_Rewind,0);
        //assert( IsOrdinaryTable(pTab) );
        for (i = 1,pFK = pTab->u.tab.pFKey; pFK; i++,pFK = pFK->pNextFrom) {
          pParent = sqlite3FindTable(db,pFK->zTo,zDb);
          pIdx = 0;
          aiCols = 0;
          if (pParent) {
            x2 = sqlite3FkLocateIndex(pParse,pParent,pFK,&pIdx,&aiCols);
            //assert( x==0 || db->mallocFailed );
          }
          addrOk = sqlite3VdbeMakeLabel(pParse);

          // Generate code to read the child key values into registers
          //regRow..regRow+n. If any of the child key values are NULL, this
          //row cannot cause an FK violation. Jump directly to addrOk in
          //this case.
          sqlite3TouchRegister(pParse,regRow + pFK->nCol);
          for (j2 = 0; j2 < pFK->nCol; j2++) {
            I64 iCol;
            if (aiCols) {
              sq_t7 = aiCols[j2];
            } else {
              sq_t7 = pFK->aCol[j2].iFrom;
            }
            iCol = sq_t7;
            sqlite3ExprCodeGetColumnOfTable(v,pTab,0,iCol,regRow + j2);
            sqlite3VdbeAddOp2(v,OP_IsNull,regRow + j2,addrOk);
          }

          // Generate code to query the parent index for a matching parent
          //key. If a match is found, jump to addrOk.
          if (pIdx) {
            sqlite3VdbeAddOp4(v,OP_Affinity,regRow,pFK->nCol,0,sqlite3IndexAffinityStr(db,pIdx),
                pFK->nCol);
            sqlite3VdbeAddOp4Int(v,OP_Found,i,addrOk,regRow,pFK->nCol);
          } else if (pParent) {
            I64 jmp = sqlite3VdbeCurrentAddr(v) + 2;
            sqlite3VdbeAddOp3(v,OP_SeekRowid,i,jmp,regRow);
            sqlite3VdbeGoto(v,addrOk);
            //assert( pFK->nCol==1 || db->mallocFailed );
          }

          // Generate code to report an FK violation to the caller.
          if ((pTab->tabFlags & 128) == 0) {
            sqlite3VdbeAddOp2(v,OP_Rowid,0,regResult + 1);
          } else {
            sqlite3VdbeAddOp2(v,OP_Null,0,regResult + 1);
          }
          sqlite3VdbeMultiLoad(v,regResult + 2,"siX",pFK->zTo,i - 1);
          sqlite3VdbeAddOp2(v,OP_ResultRow,regResult,4);
          sqlite3VdbeResolveLabel(v,addrOk);
          sqlite3DbFree(db,aiCols);
        }
        sqlite3VdbeAddOp2(v,OP_Next,0,addrTop + 1);
        sqlite3VdbeJumpHere(v,addrTop);
      }
    }
    break;
    // !defined(SQLITE_OMIT_TRIGGER)
    // !defined(SQLITE_OMIT_FOREIGN_KEY)

    // Reinstall the LIKE and GLOB functions.  The variant of LIKE
    //used will be case sensitive or not depending on the RHS.
    case PragTyp_CASE_SENSITIVE_LIKE:
    {
      if (zRight) {
        sqlite3RegisterLikeFunctions(db,sqlite3GetBoolean(zRight,0));
      }
    }
    break;
    // SQLITE_OMIT_CASE_SENSITIVE_LIKE_PRAGMA

    //    PRAGMA integrity_check
    //   PRAGMA integrity_check(N)
    //   PRAGMA quick_check
    //   PRAGMA quick_check(N)

    //Verify the integrity of the database.

    //The "quick_check" is reduced version of
    //integrity_check designed to detect most database corruption
    //without the overhead of cross-checking indexes.  Quick_check
    //is linear time whereas integrity_check is O(NlogN).

    //The maximum number of errors is 100 by default.  A different default
    //can be specified using a numeric parameter N.

    //Or, the parameter N can be the name of a table.  In that case, only
    //the one table named is verified.  The freelist is only verified if
    //the named table is "sqlite_schema" (or one of its aliases).

    //All schemas are checked by default.  To check just a single
    //schema, use the form:

    //     PRAGMA schema.integrity_check;
    case PragTyp_INTEGRITY_CHECK:
    {
      I32 mxErr;
      CTable *pObjTab = 0;  //Check only this one table, if not NULL

      I64 isQuick = sqlite3UpperToLower[zLeft[0]] == 'q';

      // If the PRAGMA command was of the form "PRAGMA <db>.integrity_check",
      //then iDb is set to the index of the database identified by <db>.
      //In this case, the integrity of database iDb only is verified by
      //the VDBE created below.

      //Otherwise, if the command was simply "PRAGMA integrity_check" (or
      //"PRAGMA quick_check"), then iDb is set to 0. In this case, set iDb
      //to -1 here, to indicate that the VDBE should verify the integrity
      //of all attached databases.
      //assert( iDb>=0 );
      //assert( iDb==0 || pId2->z );
      if (pId2->z == 0) {
        iDb = -1;
      }

      // Initialize the VDBE program
      pParse->nMem = 6;

      // Set the maximum error count
      mxErr = SQLITE_INTEGRITY_CHECK_ERROR_MAX;
      if (zRight) {
        if (sqlite3GetInt32(pValue->z,&mxErr)) {
          if (mxErr <= 0) {
            mxErr = SQLITE_INTEGRITY_CHECK_ERROR_MAX;
          }
        } else {
          if (iDb >= 0) {
            sq_t8 = db->aDb[iDb].zDbSName;
          } else {
            sq_t8 = 0;
          }
          pObjTab = sqlite3LocateTable(pParse,0,zRight,sq_t8);
        }
      }
      sqlite3VdbeAddOp2(v,OP_Integer,mxErr - 1,1);  //reg[1] holds errors left

      // Do an integrity check on each database file
      for (i = 0; i < db->nDb; i++) {
        CHashElem *x3;  //For looping over tables in the schema
        CSqHash *pTbls;  //Set of all tables in the schema
        I32 *aRoot;  //Array of root page numbers of all btrees
        I64 cnt = 0;  //Number of entries in aRoot[]

        if (OMIT_TEMPDB && i == 1) {
          continue;
        }
        if (iDb >= 0 && i != iDb) {
          continue;
        }

        sqlite3CodeVerifySchema(pParse,i);
        pParse->okConstFactor = 0;  //tag-20230327-1

        // Do an integrity check of the B-Tree

        //Begin by finding the root pages numbers
        //for all tables and indices in the database.
        //assert( sqlite3SchemaMutexHeld(db, i, 0) );
        pTbls = &db->aDb[i].pSchema->tblHash;
        for (cnt = 0,x3 = pTbls->first; x3; x3 = x3->next) {
          pTab = x3->data;  //Current table  //An index on pTab
          if (tableSkipIntegrityCheck(pTab,pObjTab)) {
            continue;
          }
          if ((pTab->tabFlags & 128) == 0) {
            cnt++;
          }
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            cnt++;
          }
        }
        if (cnt == 0) {
          continue;
        }
        if (pObjTab) {
          cnt++;
        }
        aRoot = sqlite3DbMallocRawNN(db,4*(cnt + 1));
        if (aRoot == 0) {
          break;
        }
        cnt = 0;
        if (pObjTab) {
          aRoot[++cnt] = 0;
        }
        for (x3 = pTbls->first; x3; x3 = x3->next) {
          pTab = x3->data;
          if (tableSkipIntegrityCheck(pTab,pObjTab)) {
            continue;
          }
          if ((pTab->tabFlags & 128) == 0) {
            aRoot[++cnt] = pTab->tnum;
          }
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            aRoot[++cnt] = pIdx->tnum;
          }
        }
        aRoot[0] = cnt;

        // Make sure sufficient number of registers have been allocated
        sqlite3TouchRegister(pParse,8 + cnt);
        sqlite3VdbeAddOp3(v,OP_Null,0,8,8 + cnt);
        sqlite3ClearTempRegCache(pParse);

        // Do the b-tree integrity checks
        sqlite3VdbeAddOp4(v,OP_IntegrityCk,1,cnt,8,aRoot(U8 *),P4_INTARRAY);
        sqlite3VdbeChangeP5(v,i & 0xFFFF);
        addr = sqlite3VdbeAddOp1(v,OP_IsNull,2);
        sqlite3VdbeAddOp4(v,OP_String8,0,3,0,sqlite3MPrintf(db,"*** in database %s ***\n",
            db->aDb[i].zDbSName),P4_DYNAMIC);
        sqlite3VdbeAddOp3(v,OP_Concat,2,3,3);
        integrityCheckResultRow(v,0,-1);
        sqlite3VdbeJumpHere(v,addr);

        // Check that the indexes all have the right number of rows
        if (pObjTab) {
          cnt = 1;
        } else {
          cnt = 0;
        }
        sqlite3VdbeLoadString(v,2,"wrong # of entries in index ");
        for (x3 = pTbls->first; x3; x3 = x3->next) {
          I64 iTab = 0;
          pTab = x3->data;
          if (tableSkipIntegrityCheck(pTab,pObjTab)) {
            continue;
          }
          if ((pTab->tabFlags & 128) == 0) {
            iTab = cnt++;
          } else {
            iTab = cnt;
            for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
              if (pIdx->idxType == 2) {
                break;
              }
              iTab++;
            }
          }
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            if (pIdx->pPartIdxWhere == 0) {
              addr = sqlite3VdbeAddOp3(v,OP_Eq,8 + cnt,0,8 + iTab);
              sqlite3VdbeLoadString(v,4,pIdx->zName);
              sqlite3VdbeAddOp3(v,OP_Concat,4,2,3);
              integrityCheckResultRow(v,0,-1);
              sqlite3VdbeJumpHere(v,addr);
            }
            cnt++;
          }
        }

        // Make sure all the indices are constructed correctly.
        if (pObjTab) {
          cnt = 1;
        } else {
          cnt = 0;
        }
        for (x3 = pTbls->first; x3; x3 = x3->next) {
          pTab = x3->data;
          CIndex *pPrior = 0;  //Previous index
          I64 loopTop;
          I32 iDataCur;
          I32 iIdxCur;
          I64 r1 = -1;
          I64 bStrict;  //True for a STRICT table
          I64 r2;  //Previous key for WITHOUT ROWID tables
          I64 mxCol;  //Maximum non-virtual column number
          I64 regIdxCnt;  //reg[regIdxCnt+j] is the size of index j
          I64 nPartIdx = 0;  //Number of partial indexes
          I64 regPartCnt = 0;  //Row counts for the partial indexes
          I64 iPart;  //Loop counter over partial indexes

          if (tableSkipIntegrityCheck(pTab,pObjTab)) {
            continue;
          }
          // Count the indexes the same way as for aRoot[] above
          if ((pTab->tabFlags & 128) == 0) {
            cnt++;
          }
          regIdxCnt = 8 + cnt;
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            cnt++;
            if (pIdx->pPartIdxWhere) {
              nPartIdx++;
            }
          }
          if (!(pTab->eTabType == 0)) {
            continue;
          }
          if ((pTab->tabFlags & 128) == 0) {
            pPk = 0;
            r2 = 0;
          } else {
            pPk = sqlite3PrimaryKeyIndex(pTab);
            r2 = sqlite3GetTempRange(pParse,pPk->nKeyCol);
            sqlite3VdbeAddOp3(v,OP_Null,1,r2,r2 + pPk->nKeyCol - 1);
          }
          sqlite3OpenTableAndIndices(pParse,pTab,OP_OpenRead,0,1,0,&iDataCur,&iIdxCur);
          // reg[7] counts the number of entries in the table.
          sqlite3VdbeAddOp2(v,OP_Integer,0,7);
          //assert( sqlite3NoTempsInRange(pParse,1,7) );
          if (!isQuick && nPartIdx > 0) {
            // Count the rows that satisfy the WHERE clause of each partial
            //index.  After the loop, compare each count with the number of
            //entries in that index.
            regPartCnt = sqlite3GetTempRange(pParse,nPartIdx);
            for (iPart = 0; iPart < nPartIdx; iPart++) {
              sqlite3VdbeAddOp2(v,OP_Integer,0,regPartCnt + iPart);
            }
          }
          sqlite3VdbeAddOp2(v,OP_Rewind,iDataCur,0);
          loopTop = sqlite3VdbeAddOp2(v,OP_AddImm,7,1);

          // Fetch the right-most column from the table.  This will cause
          //the entire record header to be parsed and sanity checked.  It
          //will also prepopulate the cursor column cache that is used
          //by the OP_IsType code, so it is a required step.
          //assert( !IsVirtual(pTab) );
          if ((pTab->tabFlags & 128) == 0) {
            mxCol = pTab->nNVCol - 1;
          } else {
            // COLFLAG_VIRTUAL columns are not included in the WITHOUT ROWID
            //PK index column-count, so there is no need to account for them
            //in this case.
            mxCol = sqlite3PrimaryKeyIndex(pTab)->nColumn - 1;
          }
          //assert( mxCol>=0 );
          sqlite3VdbeAddOp3(v,OP_Column,iDataCur,mxCol,3);
          sqlite3VdbeTypeofColumn(v,3);

          if (pPk) {
            // Verify WITHOUT ROWID keys are in ascending order
            I64 a1;
            U8 *zErr;
            a1 = sqlite3VdbeAddOp4Int(v,OP_IdxGT,iDataCur,0,r2,pPk->nKeyCol);
            sqlite3VdbeAddOp1(v,OP_IsNull,r2);
            zErr = sqlite3MPrintf(db,"row not in PRIMARY KEY order for %s",pTab->zName);
            sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
            integrityCheckResultRow(v,iDataCur,mxCol);
            sqlite3VdbeJumpHere(v,a1);
            sqlite3VdbeJumpHere(v,a1 + 1);
            for (j2 = 0; j2 < (pPk->nKeyCol | 0); j2++) {
              sqlite3ExprCodeLoadIndexColumn(pParse,pPk,iDataCur,j2,r2 + j2);
            }
          }
          // Verify datatypes for all columns:

          //  (1) NOT NULL columns may not contain a NULL
          //  (2) Datatype must be exact for non-ANY columns in STRICT tables
          //  (3) Datatype for TEXT columns in non-STRICT tables must be
          //      NULL, TEXT, or BLOB.
          //  (4) Datatype for numeric columns in non-STRICT tables must not
          //      be a TEXT value that can be losslessly converted to numeric.
          bStrict = (pTab->tabFlags & TF_Strict) != 0;
          for (j2 = 0; j2 < pTab->nCol; j2++) {
            pCol = pTab->aCol + j2;  //The column to be checked
            I64 labelError;  //Jump here to report an error
            I64 labelOk;  //Jump here if all looks ok
            I64 p1;
            I64 p3;
            I64 p4;  //Operands to the OP_IsType opcode
            I64 doTypeCheck;  //Check datatypes (besides NOT NULL)

            if (j2 == pTab->iPKey) {
              continue;
            }
            if (bStrict) {
              doTypeCheck = pCol->eCType > COLTYPE_ANY;
            } else {
              doTypeCheck = pCol->affinity > SQLITE_AFF_BLOB;
            }
            if (pCol->notNull == 0 && !doTypeCheck) {
              continue;
            }

            // Compute the operands that will be needed for OP_IsType
            p4 = SQLITE_NULL;
            if (pCol->colFlags & COLFLAG_VIRTUAL) {
              sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,j2,3);
              p1 = -1;
              p3 = 3;
            } else {
              if (pCol->iDflt) {
                CMem *pDfltValue = 0;
                sqlite3ValueFromExpr(db,sqlite3ColumnExprAuth(pTab,pCol,pParse),db->enc,
                    pCol->affinity,&pDfltValue);
                if (pDfltValue) {
                  p4 = sqlite3_value_type(pDfltValue);
                  sqlite3ValueFree(pDfltValue);
                }
              }
              p1 = iDataCur;
              if (!((pTab->tabFlags & 128) == 0)) {
                p3 = sqlite3TableColumnToIndex(sqlite3PrimaryKeyIndex(pTab),j2);
              } else {
                p3 = sqlite3TableColumnToStorage(pTab,SqI16(j2));
              }
            }

            labelError = sqlite3VdbeMakeLabel(pParse);
            labelOk = sqlite3VdbeMakeLabel(pParse);
            if (pCol->notNull) {
              // (1) NOT NULL columns may not contain a NULL
              I64 jmp3;
              I64 jmp2 = sqlite3VdbeAddOp4Int(v,OP_IsType,p1,labelOk,p3,p4);
              if (p1 < 0) {
                sqlite3VdbeChangeP5(v,0x0f);  //INT, REAL, TEXT, or BLOB
                jmp3 = jmp2;
              } else {
                sqlite3VdbeChangeP5(v,0x0d);  //INT, TEXT, or BLOB
                // OP_IsType does not detect NaN values in the database file
                //which should be treated as a NULL.  So if the header type
                //is REAL, we have to load the actual data using OP_Column
                //to reliably determine if the value is a NULL.
                sqlite3VdbeAddOp3(v,OP_Column,p1,p3,3);
                sqlite3ColumnDefault(v,pTab,j2,3);
                jmp3 = sqlite3VdbeAddOp2(v,OP_NotNull,3,labelOk);
              }
              zErr = sqlite3MPrintf(db,"NULL value in %s.%s",pTab->zName,pCol->zCnName);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
              if (doTypeCheck) {
                sqlite3VdbeGoto(v,labelError);
                sqlite3VdbeJumpHere(v,jmp2);
                sqlite3VdbeJumpHere(v,jmp3);
              } else {
                // VDBE byte code will fall thru
              }
            }
            if (bStrict && doTypeCheck) {
              // (2) Datatype must be exact for non-ANY columns in STRICT tables
              sqlite3VdbeAddOp4Int(v,OP_IsType,p1,labelOk,p3,p4);
              //assert( pCol->eCType>=1 && pCol->eCType<=sizeof(aStdTypeMask) );
              sqlite3VdbeChangeP5(v,sqlite3Pragma_aStdTypeMask[pCol->eCType - 1]);
              zErr = sqlite3MPrintf(db,"non-%s value in %s.%s",sqlite3StdType[pCol->eCType - 1],
                  pTab->zName,pTab->aCol[j2].zCnName);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
            } else if (!bStrict && pCol->affinity == SQLITE_AFF_TEXT) {
              // (3) Datatype for TEXT columns in non-STRICT tables must be
              //    NULL, TEXT, or BLOB.
              sqlite3VdbeAddOp4Int(v,OP_IsType,p1,labelOk,p3,p4);
              sqlite3VdbeChangeP5(v,0x1c);  //NULL, TEXT, or BLOB
              zErr = sqlite3MPrintf(db,"NUMERIC value in %s.%s",pTab->zName,pTab->aCol[j2].zCnName);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
            } else if (!bStrict && pCol->affinity >= SQLITE_AFF_NUMERIC) {
              // (4) Datatype for numeric columns in non-STRICT tables must not
              //    be a TEXT value that can be converted to numeric.
              sqlite3VdbeAddOp4Int(v,OP_IsType,p1,labelOk,p3,p4);
              sqlite3VdbeChangeP5(v,0x1b);  //NULL, INT, FLOAT, or BLOB
              if (p1 >= 0) {
                sqlite3ExprCodeGetColumnOfTable(v,pTab,iDataCur,j2,3);
              }
              sqlite3VdbeAddOp4(v,OP_Affinity,3,1,0,"C",P4_STATIC);
              sqlite3VdbeAddOp4Int(v,OP_IsType,-1,labelOk,3,p4);
              sqlite3VdbeChangeP5(v,0x1c);  //NULL, TEXT, or BLOB
              zErr = sqlite3MPrintf(db,"TEXT value in %s.%s",pTab->zName,pTab->aCol[j2].zCnName);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
            }
            sqlite3VdbeResolveLabel(v,labelError);
            integrityCheckResultRow(v,iDataCur,mxCol);
            sqlite3VdbeResolveLabel(v,labelOk);
          }
          // Verify CHECK constraints
          if (pTab->pCheck && (db->flags & SQLITE_IgnoreChecks) == 0) {
            CExprList *pCheck = sqlite3ExprListDup(db,pTab->pCheck,0);
            if (db->mallocFailed == 0) {
              I64 addrCkFault = sqlite3VdbeMakeLabel(pParse);
              I64 addrCkOk = sqlite3VdbeMakeLabel(pParse);
              pParse->iSelfTab = iDataCur + 1;
              for (k = pCheck->nExpr - 1; k > 0; k--) {
                sqlite3ExprIfFalse(pParse,pCheck->a[k].pExpr,addrCkFault,0);
              }
              sqlite3ExprIfTrue(pParse,pCheck->a[0].pExpr,addrCkOk,SQLITE_JUMPIFNULL);
              sqlite3VdbeResolveLabel(v,addrCkFault);
              pParse->iSelfTab = 0;
              zErr = sqlite3MPrintf(db,"CHECK constraint failed in %s",pTab->zName);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,zErr,P4_DYNAMIC);
              integrityCheckResultRow(v,0,-1);
              sqlite3VdbeResolveLabel(v,addrCkOk);
            }
            sqlite3ExprListDelete(db,pCheck);
          }
          if (!isQuick) {
            // Omit the remaining tests for quick_check
            // Validate index entries for the current row
            iPart = 0;
            for (j2 = 0,pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext,j2++) {
              I32 jmp32;
              I64 jmp4;
              I64 jmp5;
              I64 label6;
              I64 kk;
              I64 ckUniq = sqlite3VdbeMakeLabel(pParse);
              if (pPk == pIdx) {
                continue;
              }
              r1 = sqlite3GenerateIndexKey(pParse,pIdx,iDataCur,0,0,&jmp32,pPrior,r1);
              pPrior = pIdx;
              if (pIdx->pPartIdxWhere) {
                // Count this row for the partial index
                sqlite3VdbeAddOp2(v,OP_AddImm,regPartCnt + iPart,1);
                iPart++;
              }
              // Verify that an index entry exists for the current table row
              sqlite3VdbeAddOp4Int(v,OP_Found,iIdxCur + j2,ckUniq,r1,pIdx->nColumn);
              jmp2 = sqlite3VdbeAddOp3(v,OP_IFindKey,iIdxCur + j2,ckUniq,r1);
              sqlite3VdbeChangeP4(v,-1,pIdx(U8 *),P4_INDEX);
              sqlite3VdbeAddOp4(v,OP_String8,0,3,0,sqlite3MPrintf(db,
                  "index %s stores an imprecise floating-point value for row ",pIdx->zName),
                      P4_DYNAMIC);
              sqlite3VdbeAddOp3(v,OP_Concat,7,3,3);
              integrityCheckResultRow(v,0,-1);
              sqlite3VdbeAddOp2(v,OP_Goto,0,ckUniq);

              sqlite3VdbeJumpHere(v,jmp2);
              sqlite3VdbeLoadString(v,3,"row ");
              sqlite3VdbeAddOp3(v,OP_Concat,7,3,3);
              sqlite3VdbeLoadString(v,4," missing from index ");
              sqlite3VdbeAddOp3(v,OP_Concat,4,3,3);
              jmp5 = sqlite3VdbeLoadString(v,4,pIdx->zName);
              sqlite3VdbeAddOp3(v,OP_Concat,4,3,3);
              jmp4 = integrityCheckResultRow(v,0,-1);
              sqlite3VdbeResolveLabel(v,ckUniq);

              // The OP_IdxRowid opcode is an optimized version of OP_Column
              //that extracts the rowid off the end of the index record.
              //But it only works correctly if index record does not have
              //any extra bytes at the end.  Verify that this is the case.
              if ((pTab->tabFlags & 128) == 0) {
                I64 jmp7;
                sqlite3VdbeAddOp2(v,OP_IdxRowid,iIdxCur + j2,3);
                jmp7 = sqlite3VdbeAddOp3(v,OP_Eq,3,0,r1 + pIdx->nColumn - 1);
                sqlite3VdbeLoadString(v,3,"rowid not at end-of-record for row ");
                sqlite3VdbeAddOp3(v,OP_Concat,7,3,3);
                sqlite3VdbeLoadString(v,4," of index ");
                sqlite3VdbeGoto(v,jmp5 - 1);
                sqlite3VdbeJumpHere(v,jmp7);
              }

              // Any indexed columns with non-BINARY collations must still hold
              //the exact same text value as the table.
              label6 = 0;
              for (kk = 0; kk < (pIdx->nKeyCol | 0); kk++) {
                if (pIdx->azColl[kk] == sqlite3StrBINARY) {
                  continue;
                }
                if (label6 == 0) {
                  label6 = sqlite3VdbeMakeLabel(pParse);
                }
                sqlite3VdbeAddOp3(v,OP_Column,iIdxCur + j2,kk,3);
                sqlite3VdbeAddOp3(v,OP_Ne,3,label6,r1 + kk);
              }
              if (label6) {
                I64 jmp6 = sqlite3VdbeAddOp0(v,OP_Goto);
                sqlite3VdbeResolveLabel(v,label6);
                sqlite3VdbeLoadString(v,3,"row ");
                sqlite3VdbeAddOp3(v,OP_Concat,7,3,3);
                sqlite3VdbeLoadString(v,4," values differ from index ");
                sqlite3VdbeGoto(v,jmp5 - 1);
                sqlite3VdbeJumpHere(v,jmp6);
              }

              // For UNIQUE indexes, verify that only one entry exists with the
              //current key.  The entry is unique if (1) any column is NULL
              //or (2) the next entry has a different key
              if (pIdx->onError != 0) {
                I64 uniqOk = sqlite3VdbeMakeLabel(pParse);
                for (kk = 0; kk < (pIdx->nKeyCol | 0); kk++) {
                  iCol = pIdx->aiColumn[kk];
                  //assert( iCol!=XN_ROWID && iCol<pTab->nCol );
                  if (iCol >= 0 && pTab->aCol[iCol].notNull) {
                    continue;
                  }
                  sqlite3VdbeAddOp2(v,OP_IsNull,r1 + kk,uniqOk);
                }
                jmp6 = sqlite3VdbeAddOp1(v,OP_Next,iIdxCur + j2);
                sqlite3VdbeGoto(v,uniqOk);
                sqlite3VdbeJumpHere(v,jmp6);
                sqlite3VdbeAddOp4Int(v,OP_IdxGT,iIdxCur + j2,uniqOk,r1,pIdx->nKeyCol);
                sqlite3VdbeLoadString(v,3,"non-unique entry in index ");
                sqlite3VdbeGoto(v,jmp5);
                sqlite3VdbeResolveLabel(v,uniqOk);
              }
              sqlite3VdbeJumpHere(v,jmp4);
              sqlite3ResolvePartIdxLabel(pParse,jmp32);
            }
          }
          sqlite3VdbeAddOp2(v,OP_Next,iDataCur,loopTop);
          sqlite3VdbeJumpHere(v,loopTop - 1);
          if (regPartCnt) {
            // Report any partial index whose size differs from its row count.
            //The per-row checks above find missing entries, so this finds
            //the surplus ones.
            //assert( !isQuick );
            sqlite3VdbeLoadString(v,2,"wrong # of entries in index ");
            for (j2 = 0,iPart = 0,pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext,j2++) {
              if (pIdx->pPartIdxWhere == 0) {
                continue;
              }
              addr = sqlite3VdbeAddOp3(v,OP_Eq,regPartCnt + iPart,0,regIdxCnt + j2);
              sqlite3VdbeLoadString(v,4,pIdx->zName);
              sqlite3VdbeAddOp3(v,OP_Concat,4,2,3);
              integrityCheckResultRow(v,0,-1);
              sqlite3VdbeJumpHere(v,addr);
              iPart++;
            }
            //assert( iPart==nPartIdx );
            sqlite3ReleaseTempRange(pParse,regPartCnt,nPartIdx);
          }
          if (pPk) {
            sqlite3ReleaseTempRange(pParse,r2,pPk->nKeyCol);
          }
        }

      }
      {
        aOp = sqlite3VdbeAddOpList(v,7*sizeof(CVdbeOpList)/sizeof(CVdbeOpList),
            sqlite3Pragma_endCode,sqlite3Pragma_iLn2);
        if (aOp) {
          aOp[0].p2 = 1 - mxErr;
          aOp[2].p4type = P4_STATIC;
          aOp[2].p4.z = "ok";
          aOp[5].p4type = P4_STATIC;
          aOp[5].p4.z = sqlite3ErrStr(SQLITE_CORRUPT);
        }
        sqlite3VdbeChangeP3(v,0,sqlite3VdbeCurrentAddr(v) - 2);
      }
    }
    break;
    // SQLITE_OMIT_INTEGRITY_CHECK

    // SQLITE_OMIT_UTF16

    //  PRAGMA [schema.]schema_version
    //  PRAGMA [schema.]schema_version = <integer>

    //  PRAGMA [schema.]user_version
    //  PRAGMA [schema.]user_version = <integer>

    //  PRAGMA [schema.]freelist_count

    //  PRAGMA [schema.]data_version

    //  PRAGMA [schema.]application_id
    //  PRAGMA [schema.]application_id = <integer>

    //The pragma's schema_version and user_version are used to set or get
    //the value of the schema-version and user-version, respectively. Both
    //the schema-version and the user-version are 32-bit signed integers
    //stored in the database header.

    //The schema-cookie is usually only manipulated internally by SQLite. It
    //is incremented by SQLite whenever the database schema is modified (by
    //creating or dropping a table or index). The schema version is used by
    //SQLite each time a query is executed to ensure that the internal cache
    //of the schema used when compiling the SQL query matches the schema of
    //the database against which the compiled query is actually executed.
    //Subverting this mechanism by using "PRAGMA schema_version" to modify
    //the schema-version is potentially dangerous and may lead to program
    //crashes or database corruption. Use with caution!

    //The user-version is not used internally by SQLite. It may be used by
    //applications for any purpose.
    case PragTyp_HEADER_VALUE:
    {
      I64 iCookie = SqI32(pPragma->iArg);  //Which cookie to read or write
      sqlite3VdbeUsesBtree(v,iDb);
      if (zRight && (pPragma->mPragFlg & PragFlg_ReadOnly) == 0) {
        // Write the specified cookie value
        aOp = sqlite3VdbeAddOpList(v,2*sizeof(CVdbeOpList)/sizeof(CVdbeOpList),
            sqlite3Pragma_setCookie,0);
        if (0) {
          break;
        }
        aOp[0].p1 = iDb;
        aOp[1].p1 = iDb;
        aOp[1].p2 = iCookie;
        aOp[1].p3 = sqlite3Atoi(zRight);
        aOp[1].p5 = 1;
        if (iCookie == BTREE_SCHEMA_VERSION && (db->flags & SQLITE_Defensive) != 0) {
          // Do not allow the use of PRAGMA schema_version=VALUE in defensive
          //mode.  Change the OP_SetCookie opcode into a no-op.
          aOp[1].opcode = OP_Noop;
        }
      } else {
        // Read the specified cookie value
        aOp = sqlite3VdbeAddOpList(v,3*sizeof(CVdbeOpList)/sizeof(CVdbeOpList),
            sqlite3Pragma_readCookie,0);
        if (0) {
          break;
        }
        aOp[0].p1 = iDb;
        aOp[1].p1 = iDb;
        aOp[1].p3 = iCookie;
        sqlite3VdbeReusable(v);
      }
    }
    break;
    // SQLITE_OMIT_SCHEMA_VERSION_PRAGMAS

    // SQLITE_OMIT_COMPILEOPTION_DIAGS

    // PRAGMA shrink_memory

    //IMPLEMENTATION-OF: R-23445-46109 This pragma causes the database
    //connection on which it is invoked to free up as much memory as it
    //can, by calling sqlite3_db_release_memory().
    case PragTyp_SHRINK_MEMORY:
    {
      sqi_sqlite3_db_release_memory(db);
      break;
    }

    // PRAGMA optimize
    // PRAGMA optimize(MASK)
    // PRAGMA schema.optimize
    // PRAGMA schema.optimize(MASK)

    //Attempt to optimize the database.  All schemas are optimized in the first
    //two forms, and only the specified schema is optimized in the latter two.

    //The details of optimizations performed by this pragma are expected
    //to change and improve over time.  Applications should anticipate that
    //this pragma will perform new optimizations in future releases.

    //The optional argument is a bitmask of optimizations to perform:

    //   0x00001    Debugging mode.  Do not actually perform any optimizations
    //              but instead return one line of text for each optimization
    //              that would have been done.  Off by default.

    //   0x00002    Run ANALYZE on tables that might benefit.  On by default.
    //              See below for additional information.

    //   0x00010    Run all ANALYZE operations using an analysis_limit that
    //              is the lessor of the current analysis_limit and the
    //              SQLITE_DEFAULT_OPTIMIZE_LIMIT compile-time option.
    //              The default value of SQLITE_DEFAULT_OPTIMIZE_LIMIT is
    //              currently (2024-02-19) set to 2000, which is such that
    //              the worst case run-time for PRAGMA optimize on a 100MB
    //              database will usually be less than 100 milliseconds on
    //              a RaspberryPI-4 class machine.  On by default.

    //   0x10000    Look at tables to see if they need to be reanalyzed
    //              due to growth or shrinkage even if they have not been
    //              queried during the current connection.  Off by default.

    //The default MASK is and always shall be 0x0fffe.  In the current
    //implementation, the default mask only covers the 0x00002 optimization,
    //though additional optimizations that are covered by 0x0fffe might be
    //added in the future.  Optimizations that are off by default and must
    //be explicitly requested have masks of 0x10000 or greater.

    //DETERMINATION OF WHEN TO RUN ANALYZE

    //In the current implementation, a table is analyzed if only if all of
    //the following are true:

    //(1) MASK bit 0x00002 is set.

    //(2) The table is an ordinary table, not a virtual table or view.

    //(3) The table name does not begin with "sqlite_".

    //(4) One or more of the following is true:
    //     (4a) The 0x10000 MASK bit is set.
    //     (4b) One or more indexes on the table lacks an entry
    //          in the sqlite_stat1 table.
    //     (4c) The query planner used sqlite_stat1-style statistics for one
    //          or more indexes of the table at some point during the lifetime
    //          of the current connection.

    //(5) One or more of the following is true:
    //     (5a) One or more indexes on the table lacks an entry
    //          in the sqlite_stat1 table.  (Same as 4a)
    //     (5b) The number of rows in the table has increased or decreased by
    //          10-fold.  In other words, the current size of the table is
    //          10 times larger than the size in sqlite_stat1 or else the
    //          current size is less than 1/10th the size in sqlite_stat1.

    //The rules for when tables are analyzed are likely to change in
    //future releases.  Future versions of SQLite might accept a string
    //literal argument to this pragma that contains a mnemonic description
    //of the options rather than a bitmap.
    case PragTyp_OPTIMIZE:
    {
      I64 iDbLast;  //Loop termination point for the schema loop
      I64 iTabCur;  //Cursor for a table whose size needs checking  //Loop over tables of a schema
      CSchema *pSchema;  //The current schema  //A table in the schema  //An index of the table
      I64 szThreshold;  //Size threshold above which reanalysis needed
      U8 *zSubSql;  //SQL statement for the OP_SqlExec opcode
      I64 opMask;  //Mask of operations to perform
      I64 nLimit;  //Analysis limit to use
      I64 nCheck = 0;  //Number of tables to be optimized
      I64 nBtree = 0;  //Number of btrees to scan
      I64 nIndex;  //Number of indexes on the current table

      if (zRight) {
        opMask = sqlite3Atoi(zRight) & 0xFFFFFFFF;
        if ((opMask & 0x02) == 0) {
          break;
        }
      } else {
        opMask = 0xfffe;
      }
      if ((opMask & 0x10) == 0) {
        nLimit = 0;
      } else if (db->nAnalysisLimit > 0 && db->nAnalysisLimit < SQLITE_DEFAULT_OPTIMIZE_LIMIT) {
        nLimit = 0;
      } else {
        nLimit = SQLITE_DEFAULT_OPTIMIZE_LIMIT;
      }
      iTabCur = pParse->nTab++;
      if (zDb) {
        iDbLast = iDb;
      } else {
        iDbLast = db->nDb - 1;
      }
      for (; iDb <= iDbLast; iDb++) {
        if (iDb == 1) {
          continue;
        }
        sqlite3CodeVerifySchema(pParse,iDb);
        pSchema = db->aDb[iDb].pSchema;
        for (k2 = pSchema->tblHash.first; k2; k2 = k2->next) {
          pTab = k2->data(CTable *);

          // This only works for ordinary tables
          if (!(pTab->eTabType == 0)) {
            continue;
          }

          // Do not scan system tables
          if (0 == sqlite3_strnicmp(pTab->zName,"sqlite_",7)) {
            continue;
          }

          // Find the size of the table as last recorded in sqlite_stat1.
          //If any index is unanalyzed, then the threshold is -1 to
          //indicate a new, unanalyzed index
          szThreshold = pTab->nRowLogEst;
          nIndex = 0;
          for (pIdx = pTab->pIndex; pIdx; pIdx = pIdx->pNext) {
            nIndex++;
            if (!pIdx->hasStat1) {
              szThreshold = -1;  //Always analyze if any index lacks statistics
            }
          }

          // If table pTab has not been used in a way that would benefit from
          //having analysis statistics during the current session, then skip it,
          //unless the 0x10000 MASK bit is set.
          if ((pTab->tabFlags & TF_MaybeReanalyze) != 0) {
            // Check for size change if stat1 has been used for a query
          } else if (opMask & 0x10000) {
            // Check for size change if 0x10000 is set
          } else if (pTab->pIndex != 0 && szThreshold < 0) {
            // Do analysis if unanalyzed indexes exists
          } else {
            // Otherwise, we can skip this table
            continue;
          }

          nCheck++;
          if (nCheck == 2) {
            // If ANALYZE might be invoked two or more times, hold a write
            //transaction for efficiency
            sqlite3BeginWriteOperation(pParse,0,iDb);
          }
          nBtree += nIndex + 1;

          // Reanalyze if the table is 10 times larger or smaller than
          //the last analysis.  Unconditional reanalysis if there are
          //unanalyzed indexes.
          sqlite3OpenTable(pParse,iTabCur,iDb,pTab,OP_OpenRead);
          if (szThreshold >= 0) {
            I64 iRange = 33;  //10x size change
            if (szThreshold >= iRange) {
              sq_t9 = szThreshold - iRange;
            } else {
              sq_t9 = -1;
            }
            sqlite3VdbeAddOp4Int(v,OP_IfSizeBetween,iTabCur,
                SqI32((((sqlite3VdbeCurrentAddr(v) + 2) & 0xFFFFFFFF) + (opMask & 1)) & 0xFFFFFFFF),
                    sq_t9,szThreshold + iRange);
          } else {
            sqlite3VdbeAddOp2(v,OP_Rewind,iTabCur,
                SqI32((((sqlite3VdbeCurrentAddr(v) + 2) & 0xFFFFFFFF) + (opMask & 1)) & 0xFFFFFFFF));
          }
          zSubSql = sqlite3MPrintf(db,"ANALYZE \"%w\".\"%w\"",db->aDb[iDb].zDbSName,pTab->zName);
          if (opMask & 0x01) {
            r1 = sqlite3GetTempReg(pParse);
            sqlite3VdbeAddOp4(v,OP_String8,0,r1,0,zSubSql,P4_DYNAMIC);
            sqlite3VdbeAddOp2(v,OP_ResultRow,r1,1);
          } else {
            if (nLimit) {
              sq_t10 = 0x02;
            } else {
              sq_t10 = 0;
            }
            sqlite3VdbeAddOp4(v,OP_SqlExec,sq_t10,nLimit,0,zSubSql,P4_DYNAMIC);
          }
        }
      }
      sqlite3VdbeAddOp0(v,OP_Expire);

      // In a schema with a large number of tables and indexes, scale back
      //the analysis_limit to avoid excess run-time in the worst case.
      if (!db->mallocFailed && nLimit > 0 && nBtree > 100) {
        I64 iEnd;
        nLimit = 100*nLimit/nBtree;
        if (nLimit < 100) {
          nLimit = 100;
        }
        aOp = sqlite3VdbeGetOp(v,0);
        iEnd = sqlite3VdbeCurrentAddr(v);
        for (iAddr = 0; iAddr < iEnd; iAddr++) {
          if (aOp[iAddr].opcode == OP_SqlExec) {
            aOp[iAddr].p2 = nLimit;
          }
        }
      }
      break;
    }

    //  PRAGMA busy_timeout
    //  PRAGMA busy_timeout = N

    //Call sqlite3_busy_timeout(db, N).  Return the current timeout value
    //if one is set.  If no busy handler or a different busy handler is set
    //then 0 is returned.  Setting the busy_timeout to 0 or negative
    //disables the timeout.
    //case PragTyp_BUSY_TIMEOUT
    default:
    {
      I32 n2 = 0;
      //assert( pPragma->ePragTyp==PragTyp_BUSY_TIMEOUT );
      if (zRight && sqlite3GetInt32(zRight,&n2)) {
        sqlite3_busy_timeout(db,n2);
      }
      returnSingleInt(v,db->busyTimeout);
      break;
    }

    //  PRAGMA soft_heap_limit
    //  PRAGMA soft_heap_limit = N

    //IMPLEMENTATION-OF: R-26343-45930 This pragma invokes the
    //sqlite3_soft_heap_limit64() interface with the argument N, if N is
    //specified and is a non-negative integer.
    //IMPLEMENTATION-OF: R-64451-07163 The soft_heap_limit pragma always
    //returns the same integer that would be returned by the
    //sqlite3_soft_heap_limit64(-1) C-language function.
    case PragTyp_SOFT_HEAP_LIMIT:
    {
      I64 N;
      if (zRight && sqlite3DecOrHexToI64(zRight,&N) == SQLITE_OK) {
        sqlite3_soft_heap_limit64(N);
      }
      returnSingleInt(v,sqlite3_soft_heap_limit64(-1));
      break;
    }

    //  PRAGMA hard_heap_limit
    //  PRAGMA hard_heap_limit = N

    //Invoke sqlite3_hard_heap_limit64() to query or set the hard heap
    //limit.  The hard heap limit can be activated or lowered by this
    //pragma, but not raised or deactivated.  Only the
    //sqlite3_hard_heap_limit64() C-language API can raise or deactivate
    //the hard heap limit.  This allows an application to set a heap limit
    //constraint that cannot be relaxed by an untrusted SQL script.
    case PragTyp_HARD_HEAP_LIMIT:
    {
      if (zRight && sqlite3DecOrHexToI64(zRight,&N) == SQLITE_OK) {
        I64 iPrior = sqlite3_hard_heap_limit64(-1);
        if (N > 0 && (iPrior == 0 || iPrior > N)) {
          sqlite3_hard_heap_limit64(N);
        }
      }
      returnSingleInt(v,sqlite3_hard_heap_limit64(-1));
      break;
    }

    //  PRAGMA threads
    //  PRAGMA threads = N

    //Configure the maximum number of worker threads.  Return the new
    //maximum, which might be less than requested.
    case PragTyp_THREADS:
    {
      if (zRight && sqlite3DecOrHexToI64(zRight,&N) == SQLITE_OK && N >= 0) {
        sqlite3_limit(db,SQLITE_LIMIT_WORKER_THREADS,N & 0x7fffffff);
      }
      returnSingleInt(v,sqlite3_limit(db,SQLITE_LIMIT_WORKER_THREADS,-1));
      break;
    }

    //  PRAGMA analysis_limit
    //  PRAGMA analysis_limit = N

    //Configure the maximum number of rows that ANALYZE will examine
    //in each index that it looks at.  Return the new limit.
    case PragTyp_ANALYSIS_LIMIT:
    {
      if (zRight && sqlite3DecOrHexToI64(zRight,&N) == SQLITE_OK && N >= 0) {
        db->nAnalysisLimit = N & 0x7fffffff;
      }
      returnSingleInt(v,db->nAnalysisLimit);  //IMP: R-57594-65522
      break;
    }

  }  //End of the PRAGMA switch

  // The following block is a no-op unless SQLITE_DEBUG is defined. Its only
  //purpose is to execute assert() statements to verify that if the
  //PragFlg_NoColumns1 flag is set and the caller specified an argument
  //to the PRAGMA, the implementation has not added any OP_ResultRow
  //instructions to the VM.
  if ((pPragma->mPragFlg & PragFlg_NoColumns1) && zRight) {
  }

pragma_out:
  sqlite3DbFree(db,zLeft);
  sqlite3DbFree(db,zRight);
}
;;

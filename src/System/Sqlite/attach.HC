//attach.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CFuncDef sqlite3Attach_attach_func;
CFuncDef sqlite3Detach_detach_func;

//Resolve an expression that was part of an ATTACH or DETACH statement. This
//is slightly different from resolving a normal SQL expression, because simple
//identifiers are treated as strings, not possible column names or aliases.
//i.e. if the parser sees:
//    ATTACH DATABASE abc AS def
//it treats the two expressions as literal strings 'abc' and 'def' instead of
//looking for columns of the same name.
//This only applies to the root node of pExpr, so the statement:
//    ATTACH DATABASE abc||def AS 'db2'
//will fail because neither abc or def can be resolved.
I32 resolveAttachExpr(CNameContext *pName, CExpr *pExpr)
{
  I64 rc = SQLITE_OK;
  if (pExpr) {
    if (pExpr->op != SQTK_ID) {
      rc = sqlite3ResolveExprNames(pName,pExpr);
    } else {
      pExpr->op = SQTK_STRING;
    }
  }
  return rc;
}

//Return true if zName points to a name that may be used to refer to
//database iDb attached to handle db.
I32 sqlite3DbIsNamed(Csqlite3 *db, I32 iDb, U8 *zName)
{
  I64 sq_t1;
  if (sqlite3StrICmp(db->aDb[iDb].zDbSName,zName) == 0 || (iDb == 0 && sqlite3StrICmp("main",
      zName) == 0)) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}

//If any TEMP triggers reference schema pSchema, move those triggers to
//reference the TEMP schema itself.
U0 detachTempTriggers(Csqlite3 *db, CSchema *pSchema)
{
  CHashElem *pEntry;
  //assert( db->aDb[1].pSchema );
  pEntry = db->aDb[1].pSchema->trigHash.first;
  while (pEntry) {
    CTrigger *pTrig = pEntry->data(CTrigger *);
    if (pTrig->pTabSchema == pSchema) {
      pTrig->pTabSchema = pTrig->pSchema;
    }
    pEntry = pEntry->next;
  }
}

//An SQL user-function registered to do the work of an ATTACH statement. The
//three arguments to the function come directly from an attach statement:
//    ATTACH DATABASE x AS y KEY z
//    SELECT sqlite_attach(x, y, z)
//If the optional "KEY z" syntax is omitted, an SQL NULL is passed as the
//third argument.
//If the db->init.reopenMemdb flags is set, then instead of attaching a
//new database, close the database on db->init.iDb and reopen it as an
//empty MemDB.
U0 attachFunc(Csqlite3_context *context, I32 NotUsed, CMem **argv_)
{
  I64 i;
  I64 rc = 0;
  Csqlite3 *db = sqlite3_context_db_handle(context);
  U8 *zName;
  U8 *zFile;
  U8 *zPath = 0;
  U8 *zErr = 0;
  U32 flags;
  CDb *aNew;  //New array of Db pointers
  CDb *pNew = 0;  //Db object for the newly attached database
  U8 *zErrDyn = 0;
  Csqlite3_vfs *pVfs;

  zFile = sqlite3_value_text(argv_[0]);
  zName = sqlite3_value_text(argv_[1]);
  if (zFile == 0) {
    zFile = "";
  }
  if (zName == 0) {
    zName = "";
  }

  if (0) {
    // This is not a real ATTACH.  Instead, this routine is being called
    //from sqlite3_deserialize() to close database db->init.iDb and
    //reopen it as a MemDB
    CBtree *pNewBt = 0;

    pNew = &db->aDb[db->init.iDb];
    //assert( pNew->pBt!=0 );
    if (sqlite3BtreeTxnState(pNew->pBt) != SQLITE_TXN_NONE || sqlite3BtreeIsInBackup(pNew->pBt)) {
      rc = SQLITE_BUSY;
      goto attach_error;
    }

    pVfs = sqlite3_vfs_find("memdb");
    if (pVfs == 0) {
      return;
    }
    rc = sqlite3BtreeOpen(pVfs,"x\x00",db,&pNewBt,0,SQLITE_OPEN_MAIN_DB);
    if (rc == SQLITE_OK) {
      CSchema *pNewSchema = sqlite3SchemaGet(db,pNewBt);
      if (pNewSchema) {
        // Both the Btree and the new Schema were allocated successfully.
        //Close the old db and update the aDb[] slot with the new memdb
        //values.
        detachTempTriggers(db,pNew->pSchema);
        sqlite3BtreeClose(pNew->pBt);
        pNew->pBt = pNewBt;
        pNew->pSchema = pNewSchema;
        if (db->init.iDb == 0) {
          // Clear all eponymous virtual table instances, as they are holding
          //pointers to the schema object just freed by sqlite3BtreeClose()
        }
        sqlite3ExpirePreparedStatements(db,1);
      } else {
        sqlite3BtreeClose(pNewBt);
        rc = SQLITE_NOMEM;
      }
    }
    if (rc) {
      goto attach_error;
    }
  } else {
    // This is a real ATTACH

    //Check for the following errors:

    //    * Too many attached databases,
    //    * Transaction currently open
    //    * Specified database name already being used.
    if (db->nDb >= db->aLimit[SQLITE_LIMIT_ATTACHED] + 2) {
      zErrDyn = sqlite3MPrintf(db,"too many attached databases - max %d",
          db->aLimit[SQLITE_LIMIT_ATTACHED]);
      goto attach_error;
    }
    for (i = 0; i < db->nDb; i++) {
      //assert( zName );
      if (sqlite3DbIsNamed(db,i,zName)) {
        zErrDyn = sqlite3MPrintf(db,"database %s is already in use",zName);
        goto attach_error;
      }
    }

    // Allocate the new entry in the db->aDb[] array and initialize the schema
    //hash tables.
    if (db->aDb == db->aDbStatic) {
      aNew = sqlite3DbMallocRawNN(db,sizeof(CDb)*3);
      if (aNew == 0) {
        return;
      }
      MemCpy(aNew,db->aDb,sizeof(CDb)*2);
    } else {
      aNew = sqlite3DbRealloc(db,db->aDb,sizeof(CDb)*(1 + db->nDb));
      if (aNew == 0) {
        return;
      }
    }
    db->aDb = aNew;
    pNew = &db->aDb[db->nDb];
    MemSet(pNew,0,sizeof(CDb));

    // Open the database file. If the btree is successfully opened, use
    //it to obtain the database schema. At this point the schema may
    //or may not be initialized.
    flags = db->openFlags;
    rc = sqlite3ParseUri(db->pVfs->zName,zFile,&flags,&pVfs,&zPath,&zErr);
    if (rc != SQLITE_OK) {
      if (rc == SQLITE_NOMEM) {
        sqlite3OomFault(db);
      }
      sqlite3_result_error(context,zErr,-1);
      sqlite3_free(zErr);
      return;
    }
    if ((db->flags & SQLITE_AttachWrite) == 0) {
      flags &= ~(SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE);
      flags |= SQLITE_OPEN_READONLY;
    } else if ((db->flags & SQLITE_AttachCreate) == 0) {
      flags &= -5;
    }
    //assert( pVfs );
    flags |= SQLITE_OPEN_MAIN_DB;
    rc = sqlite3BtreeOpen(pVfs,zPath,db,&pNew->pBt,0,SqI32(flags));
    db->nDb++;
    pNew->zDbSName = sqlite3DbStrDup(db,zName);
  }
  db->noSharedCache = 0;
  if (rc == SQLITE_CONSTRAINT) {
    rc = SQLITE_ERROR;
    zErrDyn = sqlite3MPrintf(db,"database is already attached");
  } else if (rc == SQLITE_OK) {
    CPager *pPager;
    pNew->pSchema = sqlite3SchemaGet(db,pNew->pBt);
    if (!pNew->pSchema) {
      rc = SQLITE_NOMEM_BKPT;
    } else if (pNew->pSchema->file_format && pNew->pSchema->enc != db->enc) {
      zErrDyn = sqlite3MPrintf(db,"attached databases must use the same text encoding as main database");
      rc = SQLITE_ERROR;
    }
    pPager = sqlite3BtreePager(pNew->pBt);
    sqlite3PagerLockingMode(pPager,db->dfltLockMode);
    sqlite3BtreeSecureDelete(pNew->pBt,sqlite3BtreeSecureDelete(db->aDb[0].pBt,-1));
    sqlite3BtreeSetPagerFlags(pNew->pBt,PAGER_SYNCHRONOUS_FULL | (db->flags & PAGER_FLAGS_MASK));
  }
  pNew->safety_level = SQLITE_DEFAULT_SYNCHRONOUS + 1;
  if (rc == SQLITE_OK && pNew->zDbSName == 0) {
    rc = SQLITE_NOMEM_BKPT;
  }
  sqlite3_free_filename(zPath);

  // If the file was opened successfully, read the schema for the new database.
  //If this fails, or if opening the file failed, then close the file and
  //remove the entry from the db->aDb[] array. i.e. put everything back the
  //way we found it.
  if (rc == SQLITE_OK) {
    db->init.iDb = 0;
    db->mDbFlags &= -17;

    if (!0) {
      rc = sqlite3Init(db,&zErrDyn);
    }
    //assert( zErrDyn==0 || rc!=SQLITE_OK );
  }
  if (rc) {
    if (!0) {
      I64 iDb = db->nDb - 1;
      //assert( iDb>=2 );
      if (db->aDb[iDb].pBt) {
        sqlite3BtreeClose(db->aDb[iDb].pBt);
        db->aDb[iDb].pBt = 0;
        db->aDb[iDb].pSchema = 0;
      }
      sqlite3ResetAllSchemasOfConnection(db);
      db->nDb = iDb;
      if (rc == SQLITE_NOMEM || rc == SQLITE_IOERR_NOMEM) {
        sqlite3OomFault(db);
        sqlite3DbFree(db,zErrDyn);
        zErrDyn = sqlite3MPrintf(db,"out of memory");
      } else if (zErrDyn == 0) {
        zErrDyn = sqlite3MPrintf(db,"unable to open database: %s",zFile);
      }
    }
    goto attach_error;
  }

  return;

attach_error:
  // Return an error if we get here
  if (zErrDyn) {
    sqlite3_result_error(context,zErrDyn,-1);
    sqlite3DbFree(db,zErrDyn);
  }
  if (rc) {
    sqlite3_result_error_code(context,rc);
  }
  no_warn NotUsed;
}

//An SQL user-function registered to do the work of an DETACH statement. The
//three arguments to the function come directly from a detach statement:
//    DETACH DATABASE x
//    SELECT sqlite_detach(x)
U0 detachFunc(Csqlite3_context *context, I32 NotUsed, CMem **argv_)
{
  U8 *zName = sqlite3_value_text(argv_[0]);
  Csqlite3 *db = sqlite3_context_db_handle(context);
  I64 i;
  CDb *pDb = 0;
  U8 zErr[128];

  if (zName == 0) {
    zName = "";
  }
  for (i = 0; i < db->nDb; i++) {
    pDb = &db->aDb[i];
    if (pDb->pBt == 0) {
      continue;
    }
    if (sqlite3DbIsNamed(db,i,zName)) {
      break;
    }
  }

  if (i >= db->nDb) {
    sqlite3_snprintf(128,zErr,"no such database: %s",zName);
    goto detach_error;
  }
  if (i < 2) {
    sqlite3_snprintf(128,zErr,"cannot detach database %s",zName);
    goto detach_error;
  }
  if (sqlite3BtreeTxnState(pDb->pBt) != SQLITE_TXN_NONE || sqlite3BtreeIsInBackup(pDb->pBt)) {
    sqlite3_snprintf(128,zErr,"database %s is locked",zName);
    goto detach_error;
  }

  detachTempTriggers(db,pDb->pSchema);
  sqlite3BtreeClose(pDb->pBt);
  pDb->pBt = 0;
  pDb->pSchema = 0;
  sqlite3CollapseDatabaseArray(db);
  return;

detach_error:
  sqlite3_result_error(context,zErr,-1);
  no_warn NotUsed;
}

//This procedure generates VDBE code for a single invocation of either the
//sqlite_detach() or sqlite_attach() SQL user functions.
U0 codeAttach(CParse *pParse, I32 type, CFuncDef *pFunc, CExpr *pAuthArg, CExpr *pFilename,
    CExpr *pDbname, CExpr *pKey)
{
  I64 rc;
  CNameContext sName;
  CVdbe *v;
  Csqlite3 *db = pParse->db;
  I64 regArgs;

  if (SQLITE_OK != sqlite3ReadSchema(pParse)) {
    goto attach_end;
  }

  if (pParse->nErr) {
    goto attach_end;
  }
  MemSet(&sName,0,sizeof(CNameContext));
  sName.pParse = pParse;

  if (SQLITE_OK != resolveAttachExpr(&sName,pFilename) || SQLITE_OK != resolveAttachExpr(&sName,
      pDbname) || SQLITE_OK != resolveAttachExpr(&sName,pKey)) {
    goto attach_end;
  }

  // SQLITE_OMIT_AUTHORIZATION

  v = sqlite3GetVdbe(pParse);
  regArgs = sqlite3GetTempRange(pParse,4);
  sqlite3ExprCode(pParse,pFilename,regArgs);
  sqlite3ExprCode(pParse,pDbname,regArgs + 1);
  sqlite3ExprCode(pParse,pKey,regArgs + 2);

  //assert( v || db->mallocFailed );
  if (v) {
    sqlite3VdbeAddFunctionCall(pParse,0,regArgs + 3 - pFunc->nArg,regArgs + 3,pFunc->nArg,pFunc,0);
    // Code an OP_Expire. For an ATTACH statement, set P1 to true (expire this
    //statement only). For DETACH, set it to false (expire all existing
    //statements).
    sqlite3VdbeAddOp1(v,OP_Expire,type == SQLITE_ATTACH);
  }

attach_end:
  sqlite3ExprDelete(db,pFilename);
  sqlite3ExprDelete(db,pDbname);
  sqlite3ExprDelete(db,pKey);
  no_warn pAuthArg,rc;
}

//Called by the parser to compile a DETACH statement.
//    DETACH pDbname
U0 sqlite3Detach(CParse *pParse, CExpr *pDbname)
{
  codeAttach(pParse,SQLITE_DETACH,&sqlite3Detach_detach_func,pDbname,0,0,pDbname);
}

//Called by the parser to compile an ATTACH statement.
//    ATTACH p AS pDbname KEY pKey
U0 sqlite3Attach(CParse *pParse, CExpr *p, CExpr *pDbname, CExpr *pKey)
{
  codeAttach(pParse,SQLITE_ATTACH,&sqlite3Attach_attach_func,p,p,pDbname,pKey);
}

//Expression callback used by sqlite3FixAAAA() routines.
I32 fixExprCb(CWalker *p, CExpr *pExpr)
{
  CDbFixer *pFix = p->u.pFix;
  if (!pFix->bTemp) {
    pExpr->flags |= 0x40000000;
  }
  if (pExpr->op == SQTK_VARIABLE) {
    if (pFix->pParse->db->init.busy) {
      pExpr->op = SQTK_NULL;
    } else {
      sqlite3ErrorMsg(pFix->pParse,"%s cannot use variables",pFix->zType);
      return WRC_Abort;
    }
  }
  return WRC_Continue;
}

//Select callback used by sqlite3FixAAAA() routines.
I32 fixSelectCb(CWalker *p, CSelect *pSelect)
{
  CDbFixer *pFix = p->u.pFix;
  I64 i;
  CSrcItem *pItem;
  Csqlite3 *db = pFix->pParse->db;
  I64 iDb = sqlite3FindDbName(db,pFix->zDb);
  CSrcList *pList = pSelect->pSrc;

  if (pList == 0) {
    return WRC_Continue;
  }
  for (i = 0,pItem = pList->a; i < pList->nSrc; i++,pItem++) {
    if (pFix->bTemp == 0 && pItem->fg.isSubquery == 0) {
      if (pItem->fg.fixedSchema == 0 && pItem->u4.zDatabase != 0) {
        if (iDb != sqlite3FindDbName(db,pItem->u4.zDatabase)) {
          sqlite3ErrorMsg(pFix->pParse,"%s %T cannot reference objects in database %s",pFix->zType,
              pFix->pName,pItem->u4.zDatabase);
          return WRC_Abort;
        }
        sqlite3DbFree(db,pItem->u4.zDatabase);
        pItem->fg.notCte = 1;
        pItem->fg.hadSchema = 1;
      }
      pItem->u4.pSchema = pFix->pSchema;
      pItem->fg.fromDDL = 1;
      pItem->fg.fixedSchema = 1;
    }
    if (pList->a[i].fg.isUsing == 0 && sqlite3WalkExpr(&pFix->w,pList->a[i].u3.pOn)) {
      return WRC_Abort;
    }
  }
  if (pSelect->pWith) {
    for (i = 0; i < pSelect->pWith->nCte; i++) {
      if (sqlite3WalkSelect(p,pSelect->pWith->a[i].pSelect)) {
        return WRC_Abort;
      }
    }
  }
  return WRC_Continue;
}

//Initialize a DbFixer structure.  This routine must be called prior
//to passing the structure to one of the sqliteFixAAAA() routines below.
U0 sqlite3FixInit(CDbFixer *pFix, CParse *pParse, I32 iDb, U8 *zType, CToken *pName)
{
  Csqlite3 *db = pParse->db;
  //assert( db->nDb>iDb );
  pFix->pParse = pParse;
  pFix->zDb = db->aDb[iDb].zDbSName;
  pFix->pSchema = db->aDb[iDb].pSchema;
  pFix->zType = zType;
  pFix->pName = pName;
  pFix->bTemp = iDb == 1;
  pFix->w.pParse = pParse;
  pFix->w.xExprCallback = &fixExprCb;
  pFix->w.xSelectCallback = &fixSelectCb;
  pFix->w.xSelectCallback2 = &sqlite3WalkWinDefnDummyCallback;
  pFix->w.walkerDepth = 0;
  pFix->w.eCode = 0;
  pFix->w.u.pFix = pFix;
}

//The following set of routines walk through the parse tree and assign
//a specific database to all table references where the database name
//was left unspecified in the original SQL statement.  The pFix structure
//must have been initialized by a prior call to sqlite3FixInit().
//These routines are used to make sure that an index, trigger, or
//view in one database does not refer to objects in a different database.
//(Exception: indices, triggers, and views in the TEMP database are
//allowed to refer to anything.)  If a reference is explicitly made
//to an object in a different database, an error message is added to
//pParse->zErrMsg and these routines return non-zero.  If everything
//checks out, these routines return 0.
I32 sqlite3FixSrcList(CDbFixer *pFix, CSrcList *pList)
{
  I64 res = 0;
  if (pList) {
    CSelect s;
    MemSet(&s,0,sizeof(CSelect));
    s.pSrc = pList;
    res = sqlite3WalkSelect(&pFix->w,&s);
  }
  return res;
}

I32 sqlite3FixSelect(CDbFixer *pFix, CSelect *pSelect)
{
  return sqlite3WalkSelect(&pFix->w,pSelect);
}

I32 sqlite3FixExpr(CDbFixer *pFix, CExpr *pExpr)
{
  return sqlite3WalkExpr(&pFix->w,pExpr);
}

I32 sqlite3FixTriggerStep(CDbFixer *pFix, CTriggerStep *pStep)
{
  while (pStep) {
    if (sqlite3WalkSelect(&pFix->w,pStep->pSelect) || sqlite3WalkExpr(&pFix->w,pStep->pWhere) ||
        sqlite3WalkExprList(&pFix->w,pStep->pExprList) || sqlite3FixSrcList(pFix,pStep->pSrc)) {
      return 1;
    }
    {
      CUpsert *pUp;
      for (pUp = pStep->pUpsert; pUp; pUp = pUp->pNextUpsert) {
        if (sqlite3WalkExprList(&pFix->w,pUp->pUpsertTarget) || sqlite3WalkExpr(&pFix->w,
            pUp->pUpsertTargetWhere) || sqlite3WalkExprList(&pFix->w,pUp->pUpsertSet) ||
                sqlite3WalkExpr(&pFix->w,pUp->pUpsertWhere)) {
          return 1;
        }
      }
    }
    pStep = pStep->pNext;
  }

  return 0;
}
;;

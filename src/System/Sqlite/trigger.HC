//trigger.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Delete a linked list of TriggerStep structures.
U0 sqlite3DeleteTriggerStep(Csqlite3 *db, CTriggerStep *pTriggerStep)
{
  while (pTriggerStep) {
    CTriggerStep *pTmp = pTriggerStep;
    pTriggerStep = pTriggerStep->pNext;

    sqlite3ExprDelete(db,pTmp->pWhere);
    sqlite3ExprListDelete(db,pTmp->pExprList);
    sqlite3SelectDelete(db,pTmp->pSelect);
    sqlite3IdListDelete(db,pTmp->pIdList);
    sqlite3UpsertDelete(db,pTmp->pUpsert);
    sqlite3SrcListDelete(db,pTmp->pSrc);
    sqlite3DbFree(db,pTmp->zSpan);

    sqlite3DbFree(db,pTmp);
  }
}

//Given table pTab, return a list of all the triggers attached to
//the table. The list is connected by Trigger.pNext pointers.
//All of the triggers on pTab that are in the same database as pTab
//are already attached to pTab->pTrigger.  But there might be additional
//triggers on pTab in the TEMP schema.  This routine prepends all
//TEMP triggers on pTab to the beginning of the pTab->pTrigger list
//and returns the combined list.
//To state it another way:  This routine returns a list of all triggers
//that fire off of pTab.  The list will include any TEMP triggers on
//pTab as well as the triggers lised in pTab->pTrigger.
CTrigger *sqlite3TriggerList(CParse *pParse, CTable *pTab)
{
  CSchema *pTmpSchema;  //Schema of the pTab table
  CTrigger *pList;  //List of triggers to return
  CHashElem *p;  //Loop variable for TEMP triggers
  CParse *pTop;  //Top-level parse context
  CTrigger *pRetTrig = 0;  //RETURNING trigger for this statement

  //assert( pParse->disableTriggers==0 );
  if (pParse->pToplevel) {
    pTop = pParse->pToplevel;
  } else {
    pTop = pParse;
  }
  if (pTop->bReturning && pTop->u1.d.pReturning) {
    pRetTrig = &pTop->u1.d.pReturning->retTrig;
  }
  pTmpSchema = pParse->db->aDb[1].pSchema;
  p = pTmpSchema->trigHash.first;
  pList = pTab->pTrigger;
  while (p) {
    CTrigger *pTrig = p->data(CTrigger *);
    if (pTrig->bReturning) {
      // RETURNING triggers are added below
    } else if (pTrig->pTabSchema == pTab->pSchema && 0 == sqlite3_stricmp(pTrig->table,
        pTab->zName) && pTrig->pTabSchema != pTmpSchema) {
      pTrig->pNext = pList;
      pList = pTrig;
    }
    p = p->next;
  }

  // Put the RETURNING trigger for this statement, if any, at the head of
  //the list.  TEMP triggers are shared by all statements on the connection,
  //so a TEMP trigger must never point to a RETURNING trigger, which is
  //private to one statement.  Otherwise a nested prepare on the same
  //table, such as from a virtual table xBestIndex method, could relink
  //the TEMP triggers and corrupt the list of this statement.
  if (pRetTrig) {
    if (pRetTrig->op == SQTK_RETURNING) {
      //assert( pParse==pTop );
      //assert( !pParse->isCreate );
      pRetTrig->table = pTab->zName;
      pRetTrig->pTabSchema = pTab->pSchema;
    }
    if (pRetTrig->pTabSchema == pTab->pSchema && 0 == sqlite3StrICmp(pRetTrig->table,pTab->zName)) {
      pRetTrig->pNext = pList;
      pList = pRetTrig;
    }
  }

  return pList;
}

//This is called by the parser when it sees a CREATE TRIGGER statement
//up to the point of the BEGIN before the trigger actions.  A Trigger
//structure is generated based on the information available and stored
//in pParse->pNewTrigger.  After the trigger actions have been parsed, the
//sqlite3FinishTrigger() function is called to complete the trigger
//construction process.
U0 sqlite3BeginTrigger(CParse *pParse, CToken *pName1, CToken *pName2, I32 tr_tm, I32 op,
    CIdList *pColumns, CSrcList *pTableName, CExpr *pWhen, I32 isTemp, I32 noErr)
{
  U8 *sq_t1;
  I64 sq_t2;
  CTrigger *pTrigger = 0;  //The new trigger
  CTable *pTab;  //Table that the trigger fires off of
  U8 *zName = 0;  //Name of the trigger
  Csqlite3 *db = pParse->db;  //The database connection
  I64 iDb;  //The database to store the trigger in
  CToken *pName;  //The unqualified db name
  CDbFixer sFix;  //State vector for the DB fixer

  //assert( pName1!=0 );  //pName1->z might be NULL, but not pName1 itself
  //assert( pName2!=0 );
  //assert( op==TK_INSERT || op==TK_UPDATE || op==TK_DELETE );
  //assert( op>0 && op<0xff );
  if (isTemp) {
    // If TEMP was specified, then the trigger name may not be qualified.
    if (pName2->n > 0) {
      sqlite3ErrorMsg(pParse,"temporary trigger may not have qualified name");
      goto trigger_cleanup;
    }
    iDb = 1;
    pName = pName1;
  } else {
    // Figure out the db that the trigger will be created in
    iDb = sqlite3TwoPartName(pParse,pName1,pName2,&pName);
    if (iDb < 0) {
      goto trigger_cleanup;
    }
  }
  if (!pTableName || db->mallocFailed) {
    goto trigger_cleanup;
  }

  // A long-standing parser bug is that this syntax was allowed:

  //   CREATE TRIGGER attached.demo AFTER INSERT ON attached.tab ....
  //                                                ^^^^^^^^

  //To maintain backwards compatibility, ignore the database
  //name on pTableName if we are reparsing out of the schema table
  if (db->init.busy && iDb != 1) {
    //assert( pTableName->a[0].fg.fixedSchema==0 );
    //assert( pTableName->a[0].fg.isSubquery==0 );
    sqlite3DbFree(db,pTableName->a[0].u4.zDatabase);
    pTableName->a[0].u4.zDatabase = 0;
  }

  // If the trigger name was unqualified, and the table is a temp table,
  //then set iDb to 1 to create the trigger in the temporary database.
  //If sqlite3SrcListLookup() returns 0, indicating the table does not
  //exist, the error is caught by the block below.

  //Do not do this if ALTER TABLE is reparsing an existing trigger. In
  //that case iDb is already set correctly.
  if (!IN_RENAME_OBJECT) {
    pTab = sqlite3SrcListLookup(pParse,pTableName);
    if (db->init.busy == 0 && pName2->n == 0 && pTab && pTab->pSchema == db->aDb[1].pSchema) {
      iDb = 1;
    }
  }

  // Ensure the table name matches database name and that the table exists
  if (db->mallocFailed) {
    goto trigger_cleanup;
  }
  //assert( pTableName->nSrc==1 );
  sqlite3FixInit(&sFix,pParse,iDb,"trigger",pName);
  if (sqlite3FixSrcList(&sFix,pTableName)) {
    goto trigger_cleanup;
  }
  pTab = sqlite3SrcListLookup(pParse,pTableName);
  if (!pTab) {
    // The table does not exist.
    goto trigger_orphan_error;
  }
  if (0) {
    sqlite3ErrorMsg(pParse,"cannot create triggers on virtual tables");
    goto trigger_orphan_error;
  }
  if ((pTab->tabFlags & TF_Shadow) != 0 && sqlite3ReadOnlyShadowTables(db)) {
    sqlite3ErrorMsg(pParse,"cannot create triggers on shadow tables");
    goto trigger_orphan_error;
  }

  // Check that the trigger name is not reserved and that no trigger of the
  //specified name exists
  zName = sqlite3NameFromToken(db,pName);
  if (zName == 0) {
    //assert( db->mallocFailed );
    goto trigger_cleanup;
  }
  if (sqlite3CheckObjectName(pParse,zName,"trigger",pTab->zName,db->aDb[iDb].zDbSName)) {
    goto trigger_cleanup;
  }
  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
  if (!IN_RENAME_OBJECT) {
    if (sqlite3HashFind(&db->aDb[iDb].pSchema->trigHash,zName)) {
      if (!noErr) {
        sqlite3ErrorMsg(pParse,"trigger %T already exists",pName);
      } else if (db->init.busy) {
        sqlite3ErrorMsg(pParse,"");  //Err msg generated by corruptSchema()
      } else {
        sqlite3CodeVerifySchema(pParse,iDb);
      }
      goto trigger_cleanup;
    }
  }

  // NB: The SQLITE_ALLOW_TRIGGERS_ON_SYSTEM_TABLES compile-time option is
  //experimental and unsupported. Do not use it unless understand the
  //implications and you cannot get by without this capability.
  // Experimental
  // Do not create a trigger on a system table
  if (sqlite3_strnicmp(pTab->zName,"sqlite_",7) == 0) {
    sqlite3ErrorMsg(pParse,"cannot create trigger on system table");
    goto trigger_cleanup;
  }

  // INSTEAD of triggers are only for views and views only support INSTEAD
  //of triggers.
  if (pTab->eTabType == 2 && tr_tm != SQTK_INSTEAD) {
    if (tr_tm == SQTK_BEFORE) {
      sq_t1 = "BEFORE";
    } else {
      sq_t1 = "AFTER";
    }
    sqlite3ErrorMsg(pParse,"cannot create %s trigger on view: %S",sq_t1,pTableName->a);
    goto trigger_orphan_error;
  }
  if (!(pTab->eTabType == 2) && tr_tm == SQTK_INSTEAD) {
    sqlite3ErrorMsg(pParse,"cannot create INSTEAD OF trigger on table: %S",pTableName->a);
    goto trigger_orphan_error;
  }

  // INSTEAD OF triggers can only appear on views and BEFORE triggers
  //cannot appear on views.  So we might as well translate every
  //INSTEAD OF trigger into a BEFORE trigger.  It simplifies code
  //elsewhere.
  if (tr_tm == SQTK_INSTEAD) {
    tr_tm = SQTK_BEFORE;
  }

  // Build the Trigger object
  pTrigger = sqlite3DbMallocZero(db,sizeof(CTrigger))(CTrigger *);
  if (pTrigger == 0) {
    goto trigger_cleanup;
  }
  pTrigger->zName = zName;
  zName = 0;
  pTrigger->table = sqlite3DbStrDup(db,pTableName->a[0].zName);
  pTrigger->pSchema = db->aDb[iDb].pSchema;
  pTrigger->pTabSchema = pTab->pSchema;
  pTrigger->op = op & 0xFF;
  if (tr_tm == SQTK_BEFORE) {
    sq_t2 = TRIGGER_BEFORE;
  } else {
    sq_t2 = TRIGGER_AFTER;
  }
  pTrigger->tr_tm = sq_t2;
  if (IN_RENAME_OBJECT) {
    sqlite3RenameTokenRemap(pParse,pTrigger->table,pTableName->a[0].zName);
    pTrigger->pWhen = pWhen;
    pWhen = 0;
  } else {
    pTrigger->pWhen = sqlite3ExprDup(db,pWhen,EXPRDUP_REDUCE);
  }
  pTrigger->pColumns = pColumns;
  pColumns = 0;
  //assert( pParse->pNewTrigger==0 );
  pParse->pNewTrigger = pTrigger;

trigger_cleanup:
  sqlite3DbFree(db,zName);
  sqlite3SrcListDelete(db,pTableName);
  sqlite3IdListDelete(db,pColumns);
  sqlite3ExprDelete(db,pWhen);
  if (!pParse->pNewTrigger) {
    sqlite3DeleteTrigger(db,pTrigger);
  } else {
    //assert( pParse->pNewTrigger==pTrigger );
  }
  return;

trigger_orphan_error:
  if (db->init.iDb == 1) {
    // Ticket #3810.
    //Normally, whenever a table is dropped, all associated triggers are
    //dropped too.  But if a TEMP trigger is created on a non-TEMP table
    //and the table is dropped by a different database connection, the
    //trigger is not visible to the database connection that does the
    //drop so the trigger cannot be dropped.  This results in an
    //"orphaned trigger" - a trigger whose associated table is missing.

    //2020-11-05 see also https://sqlite.org/forum/forumpost/157dc791df
    db->init.orphanTrigger = 1;
  }
  goto trigger_cleanup;
}

//This routine is called after all of the trigger actions have been parsed
//in order to complete the process of building the trigger.
U0 sqlite3FinishTrigger(CParse *pParse, CTriggerStep *pStepList, CToken *pAll)
{
  U8 *sq_t1;
  CTrigger *pTrig = pParse->pNewTrigger;  //Trigger being finished
  U8 *zName;  //Name of trigger
  Csqlite3 *db = pParse->db;  //The database
  CDbFixer sFix;  //Fixer object
  I64 iDb;  //Database containing the trigger
  CToken nameToken;  //Trigger name for error reporting
  I64 n;  //Number of steps

  pParse->pNewTrigger = 0;
  if (pParse->nErr || !pTrig) {
    goto triggerfinish_cleanup;
  }
  zName = pTrig->zName;
  iDb = sqlite3SchemaToIndex(pParse->db,pTrig->pSchema);
  //assert( iDb>=00 && iDb<db->nDb );
  pTrig->step_list = pStepList;
  pTrig->nSelect = pParse->nSelect;
  for (n = 0; pStepList; n++) {
    pStepList->pTrig = pTrig;
    pStepList = pStepList->pNext;
  }
  if (n > pParse->db->aLimit[SQLITE_LIMIT_TRIGGER_STEPS]) {
    sqlite3ErrorMsg(pParse,"trigger \"%w\" contains too many steps",zName);
    goto triggerfinish_cleanup;
  }
  sqlite3TokenInit(&nameToken,pTrig->zName);
  sqlite3FixInit(&sFix,pParse,iDb,"trigger",&nameToken);
  if (sqlite3FixTriggerStep(&sFix,pTrig->step_list) || sqlite3FixExpr(&sFix,pTrig->pWhen)) {
    goto triggerfinish_cleanup;
  }

  // if we are not initializing,
  //build the sqlite_schema entry
  if (!db->init.busy) {
    CVdbe *v;
    U8 *z;

    // If this is a new CREATE TABLE statement, and if shadow tables
    //are read-only, and the trigger makes a change to a shadow table,
    //then raise an error - do not allow the trigger to be created.
    //The targets of a TEMP trigger may be in any schema, so check all
    //of them in that case.
    if (sqlite3ReadOnlyShadowTables(db)) {
      CTriggerStep *pStep;
      U8 *zDb;
      if (iDb == 1) {
        sq_t1 = 0;
      } else {
        sq_t1 = db->aDb[iDb].zDbSName;
      }
      zDb = sq_t1;
      for (pStep = pTrig->step_list; pStep; pStep = pStep->pNext) {
        if (pStep->pSrc != 0 && 0) {
          sqlite3ErrorMsg(pParse,"trigger \"%s\" may not write to shadow table \"%s\"",pTrig->zName,
              pStep->pSrc->a[0].zName);
          goto triggerfinish_cleanup;
        }
      }
    }

    // Make an entry in the sqlite_schema table
    v = sqlite3GetVdbe(pParse);
    if (v == 0) {
      goto triggerfinish_cleanup;
    }
    sqlite3BeginWriteOperation(pParse,0,iDb);
    z = sqlite3DbStrNDup(db,pAll->z,pAll->n);
    sqlite3NestedParse(pParse,"INSERT INTO %Q.sqlite_master VALUES('trigger',%Q,%Q,0,'CREATE TRIGGER %q')",db->aDb[iDb].zDbSName,zName,pTrig->table,z);
    sqlite3DbFree(db,z);
    sqlite3ChangeCookie(pParse,iDb);
    sqlite3VdbeAddParseSchemaOp(v,iDb,sqlite3MPrintf(db,"type='trigger' AND name='%q'",zName),0);
  }

  if (db->init.busy) {
    CTrigger *pLink = pTrig;
    CSqHash *pHash = &db->aDb[iDb].pSchema->trigHash;
    //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
    //assert( pLink!=0 );
    pTrig = sqlite3HashInsert(pHash,zName,pTrig);
    if (pTrig) {
      sqlite3OomFault(db);
    } else if (pLink->pSchema == pLink->pTabSchema) {
      CTable *pTab;
      pTab = sqlite3HashFind(&pLink->pTabSchema->tblHash,pLink->table);
      //assert( pTab!=0 );
      pLink->pNext = pTab->pTrigger;
      pTab->pTrigger = pLink;
    }
  }

triggerfinish_cleanup:
  sqlite3DeleteTrigger(db,pTrig);
  //assert( IN_RENAME_OBJECT || !pParse->pNewTrigger );
  sqlite3DeleteTriggerStep(db,pStepList);
}

//Duplicate a range of text from an SQL statement, then convert all
//whitespace characters into ordinary space characters.
U8 *triggerSpanDup(Csqlite3 *db, U8 *zStart, U8 *zEnd)
{
  U8 *z = sqlite3DbSpanDup(db,zStart,zEnd);
  I64 i;
  if (z) {
    for (i = 0; z[i]; i++) {
      if (sqlite3CtypeMap[z[i]] & 1) {
        z[i] = ' ';
      }
    }
  }
  return z;
}

//Turn a SELECT statement (that the pSelect parameter points to) into
//a trigger step.  Return a pointer to a TriggerStep structure.
//The parser calls this routine when it finds a SELECT statement in
//body of a TRIGGER.
CTriggerStep *sqlite3TriggerSelectStep(Csqlite3 *db, CSelect *pSelect, U8 *zStart, U8 *zEnd)
{
  CTriggerStep *pTriggerStep = sqlite3DbMallocZero(db,sizeof(CTriggerStep));
  if (pTriggerStep == 0) {
    sqlite3SelectDelete(db,pSelect);
    return 0;
  }
  pTriggerStep->op = SQTK_SELECT;
  pTriggerStep->pSelect = pSelect;
  pTriggerStep->orconf = OE_Default;
  pTriggerStep->zSpan = triggerSpanDup(db,zStart,zEnd);
  return pTriggerStep;
}

//Allocate space to hold a new trigger step.  The allocated space
//holds both the TriggerStep object and the TriggerStep.target.z string.
//If an OOM error occurs, NULL is returned and db->mallocFailed is set.
CTriggerStep *triggerStepAllocate(CParse *pParse, U8 op, CSrcList *pTabList, U8 *zStart, U8 *zEnd)
{
  CTrigger *pNew = pParse->pNewTrigger;
  Csqlite3 *db = pParse->db;
  CTriggerStep *pTriggerStep = 0;

  if (pParse->nErr == 0) {
    if (pNew && pNew->pSchema != db->aDb[1].pSchema && pTabList->a[0].u4.zDatabase) {
      sqlite3ErrorMsg(pParse,"qualified table names are not allowed on INSERT, UPDATE, and DELETE statements within triggers");
    } else {
      pTriggerStep = sqlite3DbMallocZero(db,sizeof(CTriggerStep));
      if (pTriggerStep) {
        pTriggerStep->pSrc = sqlite3SrcListDup(db,pTabList,EXPRDUP_REDUCE);
        pTriggerStep->op = op;
        pTriggerStep->zSpan = triggerSpanDup(db,zStart,zEnd);
        if (pTriggerStep->pSrc && IN_RENAME_OBJECT) {
          sqlite3RenameTokenRemap(pParse,pTriggerStep->pSrc->a[0].zName,pTabList->a[0].zName);
        }
      }
    }
  }

  sqlite3SrcListDelete(db,pTabList);
  return pTriggerStep;
}

//Build a trigger step out of an INSERT statement.  Return a pointer
//to the new trigger step.
//The parser calls this routine when it sees an INSERT inside the
//body of a trigger.
CTriggerStep *sqlite3TriggerInsertStep(CParse *pParse, CSrcList *pTabList, CIdList *pColumn,
    CSelect *pSelect, U8 orconf, CUpsert *pUpsert, U8 *zStart, U8 *zEnd)
{
  Csqlite3 *db = pParse->db;
  CTriggerStep *pTriggerStep;

  //assert(pSelect != 0 || db->mallocFailed);

  pTriggerStep = triggerStepAllocate(pParse,SQTK_INSERT,pTabList,zStart,zEnd);
  if (pTriggerStep) {
    if (IN_RENAME_OBJECT) {
      pTriggerStep->pSelect = pSelect;
      pSelect = 0;
    } else {
      pTriggerStep->pSelect = sqlite3SelectDup(db,pSelect,EXPRDUP_REDUCE);
    }
    pTriggerStep->pIdList = pColumn;
    pTriggerStep->pUpsert = pUpsert;
    pTriggerStep->orconf = orconf;
    if (pUpsert) {
      sqlite3HasExplicitNulls(pParse,pUpsert->pUpsertTarget);
    }
  } else {
    sqlite3IdListDelete(db,pColumn);
    sqlite3UpsertDelete(db,pUpsert);
  }
  sqlite3SelectDelete(db,pSelect);

  return pTriggerStep;
}

//Construct a trigger step that implements an UPDATE statement and return
//a pointer to that trigger step.  The parser calls this routine when it
//sees an UPDATE statement inside the body of a CREATE TRIGGER.
CTriggerStep *sqlite3TriggerUpdateStep(CParse *pParse, CSrcList *pTabList, CSrcList *pFrom,
    CExprList *pEList, CExpr *pWhere, U8 orconf, U8 *zStart, U8 *zEnd)
{
  Csqlite3 *db = pParse->db;
  CTriggerStep *pTriggerStep;

  pTriggerStep = triggerStepAllocate(pParse,SQTK_UPDATE,pTabList,zStart,zEnd);
  if (pTriggerStep) {
    CSrcList *pFromDup = 0;
    if (IN_RENAME_OBJECT) {
      pTriggerStep->pExprList = pEList;
      pTriggerStep->pWhere = pWhere;
      pFromDup = pFrom;
      pEList = 0;
      pWhere = 0;
      pFrom = 0;
    } else {
      pTriggerStep->pExprList = sqlite3ExprListDup(db,pEList,EXPRDUP_REDUCE);
      pTriggerStep->pWhere = sqlite3ExprDup(db,pWhere,EXPRDUP_REDUCE);
      pFromDup = sqlite3SrcListDup(db,pFrom,EXPRDUP_REDUCE);
    }
    pTriggerStep->orconf = orconf;

    if (pFromDup && !IN_RENAME_OBJECT) {
      CSelect *pSub;
      CToken as;
      as.z = 0;
      as.n = 0;
      pSub = sqlite3SelectNew(pParse,0,pFromDup,0,0,0,0,SF_NestedFrom,0);
      pFromDup = sqlite3SrcListAppendFromTerm(pParse,0,0,0,&as,pSub,0);
    }
    if (pFromDup && pTriggerStep->pSrc) {
      pTriggerStep->pSrc = sqlite3SrcListAppendList(pParse,pTriggerStep->pSrc,pFromDup);
    } else {
      sqlite3SrcListDelete(db,pFromDup);
    }
  }
  sqlite3ExprListDelete(db,pEList);
  sqlite3ExprDelete(db,pWhere);
  sqlite3SrcListDelete(db,pFrom);
  return pTriggerStep;
}

//Construct a trigger step that implements a DELETE statement and return
//a pointer to that trigger step.  The parser calls this routine when it
//sees a DELETE statement inside the body of a CREATE TRIGGER.
CTriggerStep *sqlite3TriggerDeleteStep(CParse *pParse, CSrcList *pTabList, CExpr *pWhere,
    U8 *zStart, U8 *zEnd)
{
  Csqlite3 *db = pParse->db;
  CTriggerStep *pTriggerStep;

  pTriggerStep = triggerStepAllocate(pParse,SQTK_DELETE,pTabList,zStart,zEnd);
  if (pTriggerStep) {
    if (IN_RENAME_OBJECT) {
      pTriggerStep->pWhere = pWhere;
      pWhere = 0;
    } else {
      pTriggerStep->pWhere = sqlite3ExprDup(db,pWhere,EXPRDUP_REDUCE);
    }
    pTriggerStep->orconf = OE_Default;
  }
  sqlite3ExprDelete(db,pWhere);
  return pTriggerStep;
}

//Recursively delete a Trigger structure
U0 sqlite3DeleteTrigger(Csqlite3 *db, CTrigger *pTrigger)
{
  if (pTrigger == 0 || pTrigger->bReturning) {
    return;
  }
  sqlite3DeleteTriggerStep(db,pTrigger->step_list);
  sqlite3DbFree(db,pTrigger->zName);
  sqlite3DbFree(db,pTrigger->table);
  sqlite3ExprDelete(db,pTrigger->pWhen);
  sqlite3IdListDelete(db,pTrigger->pColumns);
  sqlite3DbFree(db,pTrigger);
}

//This function is called to drop a trigger from the database schema.
//This may be called directly from the parser and therefore identifies
//the trigger by name.  The sqlite3DropTriggerPtr() routine does the
//same job as this routine except it takes a pointer to the trigger
//instead of the trigger name.
U0 sqlite3DropTrigger(CParse *pParse, CSrcList *pName, I32 noErr)
{
  I64 sq_t1;
  CTrigger *pTrigger = 0;
  I64 i;
  U8 *zDb;
  U8 *zName;
  Csqlite3 *db = pParse->db;

  if (db->mallocFailed) {
    goto drop_trigger_cleanup;
  }
  if (SQLITE_OK != sqlite3ReadSchema(pParse)) {
    goto drop_trigger_cleanup;
  }

  //assert( pName->nSrc==1 );
  //assert( pName->a[0].fg.fixedSchema==0 && pName->a[0].fg.isSubquery==0 );
  zDb = pName->a[0].u4.zDatabase;
  zName = pName->a[0].zName;
  //assert( zDb!=0 || sqlite3BtreeHoldsAllMutexes(db) );
  for (i = OMIT_TEMPDB; i < db->nDb; i++) {
    I64 j;
    if (i < 2) {
      sq_t1 = i ^ 1;
    } else {
      sq_t1 = i;
    }
    j = sq_t1;  //Search TEMP before MAIN
    if (zDb && sqlite3DbIsNamed(db,j,zDb) == 0) {
      continue;
    }
    //assert( sqlite3SchemaMutexHeld(db, j, 0) );
    pTrigger = sqlite3HashFind(&db->aDb[j].pSchema->trigHash,zName);
    if (pTrigger) {
      break;
    }
  }
  if (!pTrigger) {
    if (!noErr) {
      sqlite3ErrorMsg(pParse,"no such trigger: %S",pName->a);
    } else {
      sqlite3CodeVerifyNamedSchema(pParse,zDb);
    }
    pParse->checkSchema = 1;
    goto drop_trigger_cleanup;
  }
  sqlite3DropTriggerPtr(pParse,pTrigger);

drop_trigger_cleanup:
  sqlite3SrcListDelete(db,pName);
}

//Return a pointer to the Table structure for the table that a trigger
//is set on.
CTable *tableOfTrigger(CTrigger *pTrigger)
{
  return sqlite3HashFind(&pTrigger->pTabSchema->tblHash,pTrigger->table);
}

//Drop a trigger given a pointer to that trigger.
U0 sqlite3DropTriggerPtr(CParse *pParse, CTrigger *pTrigger)
{
  CTable *pTable;
  CVdbe *v;
  Csqlite3 *db = pParse->db;
  I64 iDb;

  iDb = sqlite3SchemaToIndex(pParse->db,pTrigger->pSchema);
  //assert( iDb>=0 && iDb<db->nDb );
  pTable = tableOfTrigger(pTrigger);
  //assert( (pTable && pTable->pSchema==pTrigger->pSchema) || iDb==1 );

  // Generate code to destroy the database record of the trigger.
  if ((v = sqlite3GetVdbe(pParse)) != 0) {
    sqlite3NestedParse(pParse,"DELETE FROM %Q.sqlite_master WHERE name=%Q AND type='trigger'",
        db->aDb[iDb].zDbSName,pTrigger->zName);
    sqlite3ChangeCookie(pParse,iDb);
    sqlite3VdbeAddOp4(v,OP_DropTrigger,iDb,0,0,pTrigger->zName,0);
  }
}

//Remove a trigger from the hash tables of the sqlite* pointer.
U0 sqlite3UnlinkAndDeleteTrigger(Csqlite3 *db, I32 iDb, U8 *zName)
{
  CTrigger *pTrigger;
  CSqHash *pHash;

  //assert( sqlite3SchemaMutexHeld(db, iDb, 0) );
  pHash = &db->aDb[iDb].pSchema->trigHash;
  pTrigger = sqlite3HashInsert(pHash,zName,0);
  if (pTrigger) {
    if (pTrigger->pSchema == pTrigger->pTabSchema) {
      CTable *pTab = tableOfTrigger(pTrigger);
      if (pTab) {
        CTrigger **pp;
        for (pp = &pTab->pTrigger; *pp; pp = &(*pp)->pNext) {
          if (*pp == pTrigger) {
            *pp = (*pp)->pNext;
            break;
          }
        }
      }
    }
    sqlite3DeleteTrigger(db,pTrigger);
    db->mDbFlags |= DBFLAG_SchemaChange;
  }
}

//pEList is the SET clause of an UPDATE statement.  Each entry
//in pEList is of the format <id>=<expr>.  If any of the entries
//in pEList have an <id> which matches an identifier in pIdList,
//then return TRUE.  If pIdList==NULL, then it is considered a
//wildcard that matches anything.  Likewise if pEList==NULL then
//it matches anything so always return true.  Return false only
//if there is no match.
I32 checkColumnOverlap(CIdList *pIdList, CExprList *pEList)
{
  I64 e;
  if (pIdList == 0 || pEList == 0) {
    return 1;
  }
  for (e = 0; e < pEList->nExpr; e++) {
    if (sqlite3IdListIndex(pIdList,pEList->a[e].zEName) >= 0) {
      return 1;
    }
  }
  return 0;
}

//Return true if any TEMP triggers exist
I32 tempTriggersExist(Csqlite3 *db)
{
  if (db->aDb[1].pSchema == 0) {
    return 0;
  }
  if (db->aDb[1].pSchema->trigHash.first == 0) {
    return 0;
  }
  return 1;
}

//Return a list of all triggers on table pTab if there exists at least
//one trigger that must be fired when an operation of type 'op' is
//performed on the table, and, if that operation is an UPDATE, if at
//least one of the columns in pChanges is being modified.
CTrigger *triggersReallyExist(CParse *pParse, CTable *pTab, I32 op, CExprList *pChanges, I32 *pMask)
{
  U8 *sq_t1;
  I64 mask = 0;
  CTrigger *pList = 0;
  CTrigger *p;

  pList = sqlite3TriggerList(pParse,pTab);
  //assert( pList==0 || IsVirtual(pTab)==0
  //           || (pList->bReturning && pList->pNext==0) );
  if (pList != 0) {
    p = pList;
    if ((pParse->db->flags & SQLITE_EnableTrigger) == 0 && pTab->pTrigger != 0 &&
        sqlite3SchemaToIndex(pParse->db,pTab->pTrigger->pSchema) != 1) {
      // The SQLITE_DBCONFIG_ENABLE_TRIGGER setting is off.  That means that
      //only TEMP triggers are allowed.  Truncate the pList so that it
      //includes only TEMP triggers
      if (pList == pTab->pTrigger) {
        pList = 0;
        goto exit_triggers_exist;
      }
      while (p->pNext && p->pNext != pTab->pTrigger) {
        p = p->pNext;
      }
      p->pNext = 0;
      p = pList;
    }
    do {
      if ((p->op | 0) == op && checkColumnOverlap(p->pColumns,pChanges)) {
        mask |= p->tr_tm;
      } else if (p->op == SQTK_RETURNING) {
        // The first time a RETURNING trigger is seen, the "op" value tells
        //us what time of trigger it should be.
        //assert( sqlite3IsToplevel(pParse) );
        p->op = op;
        if (0) {
          if (op != SQTK_INSERT) {
            if (op == SQTK_DELETE) {
              sq_t1 = "DELETE";
            } else {
              sq_t1 = "UPDATE";
            }
            sqlite3ErrorMsg(pParse,"%s RETURNING is not available on virtual tables",sq_t1);
          }
          p->tr_tm = TRIGGER_BEFORE;
        } else {
          p->tr_tm = TRIGGER_AFTER;
        }
        mask |= p->tr_tm;
      } else if (p->bReturning && p->op == SQTK_INSERT && op == SQTK_UPDATE &&
          pParse->pToplevel == 0) {
        // Also fire a RETURNING trigger for an UPSERT
        mask |= p->tr_tm;
      }
      p = p->pNext;
    } while (p);
  }
exit_triggers_exist:
  if (pMask) {
    *pMask = mask;
  }
  if (mask) {
    return pList;
  }
  return 0;
}

CTrigger *sqlite3TriggersExist(CParse *pParse, CTable *pTab, I32 op, CExprList *pChanges,
    I32 *pMask)
{
  //assert( pTab!=0 );
  if ((pTab->pTrigger == 0 && !tempTriggersExist(pParse->db)) || pParse->disableTriggers) {
    if (pMask) {
      *pMask = 0;
    }
    return 0;
  }
  return triggersReallyExist(pParse,pTab,op,pChanges,pMask);
}

//Return true if the pExpr term from the RETURNING clause argument
//list is of the form "*".  Raise an error if the terms if of the
//form "table.*".
I32 isAsteriskTerm(CParse *pParse, CExpr *pTerm)
{
  //assert( pTerm!=0 );
  if (pTerm->op == SQTK_ASTERISK) {
    return 1;
  }
  if (pTerm->op != SQTK_DOT) {
    return 0;
  }
  //assert( pTerm->pRight!=0 );
  //assert( pTerm->pLeft!=0 );
  if (pTerm->pRight->op != SQTK_ASTERISK) {
    return 0;
  }
  sqlite3ErrorMsg(pParse,"RETURNING may not use \"TABLE.*\" wildcards");
  return 1;
}

// The input list pList is the list of result set terms from a RETURNING
//clause.  The table that we are returning from is pTab.
//This routine makes a copy of the pList, and at the same time expands
//any "*" wildcards to be the complete set of columns from pTab.
CExprList *sqlite3ExpandReturning(CParse *pParse, CExprList *pList, CTable *pTab)
{
  CExprList *pNew = 0;
  Csqlite3 *db = pParse->db;
  I64 i;

  for (i = 0; i < pList->nExpr; i++) {
    CExpr *pOldExpr = pList->a[i].pExpr;
    if (pOldExpr == 0) {
      continue;
    }
    if (isAsteriskTerm(pParse,pOldExpr)) {
      I64 jj;
      for (jj = 0; jj < pTab->nCol; jj++) {
        CExpr *pNewExpr;
        if (0) {
          continue;
        }
        pNewExpr = sqlite3Expr(db,SQTK_ID,pTab->aCol[jj].zCnName);
        pNew = sqlite3ExprListAppend(pParse,pNew,pNewExpr);
        if (!db->mallocFailed) {
          CExprList_item *pItem = &pNew->a[pNew->nExpr - 1];
          pItem->zEName = sqlite3DbStrDup(db,pTab->aCol[jj].zCnName);
          pItem->fg.eEName = ENAME_NAME;
        }
      }
    } else {
      pNewExpr = sqlite3ExprDup(db,pOldExpr,0);
      pNew = sqlite3ExprListAppend(pParse,pNew,pNewExpr);
      if (!db->mallocFailed && pList->a[i].zEName != 0) {
        pItem = &pNew->a[pNew->nExpr - 1];
        pItem->zEName = sqlite3DbStrDup(db,pList->a[i].zEName);
        pItem->fg.eEName = pList->a[i].fg.eEName;
      }
    }
  }
  return pNew;
}

// If the Expr node is a subquery or an EXISTS operator or an IN operator that
//uses a subquery, and if the subquery is SF_Correlated, then mark the
//expression as EP_VarSelect.
I32 sqlite3ReturningSubqueryVarSelect(CWalker *NotUsed, CExpr *pExpr)
{
  if ((pExpr->flags & 4096) != 0 && (pExpr->x.pSelect->selFlags & SF_Correlated) != 0) {
    pExpr->flags |= 64;
  }
  no_warn NotUsed;
  return WRC_Continue;
}

//If the SELECT directly references the table pWalker->u.pTab, then do
//two things:
//   (1) Mark the SELECT as as SF_Correlated.
//   (2) Set pWalker->eCode to non-zero so that the caller will know
//       that (1) has happened.
I32 sqlite3ReturningSubqueryCorrelated1(CWalker *pWalker, CSelect *pSelect)
{
  I64 i;
  CSrcList *pSrc;
  //assert( pSelect!=0 );
  pSrc = pSelect->pSrc;
  //assert( pSrc!=0 );
  for (i = 0; i < pSrc->nSrc; i++) {
    if (pSrc->a[i].pSTab == pWalker->u.pTab) {
      pSelect->selFlags |= SF_Correlated;
      pWalker->eCode = 1;
      break;
    }
  }
  return WRC_Continue;
}

//Mark the SELECT as SF_Correlated if it, or any subquery nested inside
//it, references the table pWalker->u.pTab.  This way, an outer subquery
//that merely contains a correlated subquery is not treated as constant.
I32 sqlite3ReturningSubqueryCorrelated(CWalker *pWalker, CSelect *pSelect)
{
  CWalker w2;
  MemCpy(&w2,pWalker,sizeof(CWalker));
  w2.eCode = 0;
  w2.xSelectCallback = &sqlite3ReturningSubqueryCorrelated1;
  sqlite3WalkSelect(&w2,pSelect);
  if (w2.eCode) {
    pSelect->selFlags |= SF_Correlated;
    pWalker->eCode = 1;
  }
  return WRC_Continue;
}

//Scan the expression list that is the argument to RETURNING looking
//for subqueries that depend on the table which is being modified in the
//statement that is hosting the RETURNING clause (pTab).  Mark all such
//subqueries as SF_Correlated.  If the subqueries are part of an
//expression, mark the expression as EP_VarSelect.
//https://sqlite.org/forum/forumpost/2c83569ce8945d39
U0 sqlite3ProcessReturningSubqueries(CExprList *pEList, CTable *pTab)
{
  CWalker w;
  MemSet(&w,0,sizeof(CWalker));
  w.xExprCallback = &sqlite3ExprWalkNoop;
  w.xSelectCallback = &sqlite3ReturningSubqueryCorrelated;
  w.u.pTab = pTab;
  sqlite3WalkExprList(&w,pEList);
  if (w.eCode) {
    w.xExprCallback = &sqlite3ReturningSubqueryVarSelect;
    w.xSelectCallback = &sqlite3SelectWalkNoop;
    sqlite3WalkExprList(&w,pEList);
  }
}

//Generate code for the RETURNING trigger.  Unlike other triggers
//that invoke a subprogram in the bytecode, the code for RETURNING
//is generated in-line.
U0 codeReturningTrigger(CParse *pParse, CTrigger *pTrigger, CTable *pTab, I32 regIn)
{
  CVdbe *v = pParse->pVdbe;
  Csqlite3 *db = pParse->db;
  CExprList *pNew;
  CReturning *pReturning;
  CSelect sSelect;
  CSrcList *pFrom;
  CcodeReturningTrigger_uSrc uSrc;

  //assert( v!=0 );
  if (!pParse->bReturning) {
    // This RETURNING trigger must be for a different statement as
    //this statement lacks a RETURNING clause.
    return;
  }
  //assert( db->pParse==pParse );
  //assert( !pParse->isCreate );
  pReturning = pParse->u1.d.pReturning;
  if (pTrigger != &pReturning->retTrig) {
    // This RETURNING trigger is for a different statement
    return;
  }
  MemSet(&sSelect,0,sizeof(CSelect));
  MemSet(&uSrc,0,sizeof(CcodeReturningTrigger_uSrc));
  pFrom = &uSrc.sSrc;
  sSelect.pEList = sqlite3ExprListDup(db,pReturning->pReturnEL,0);
  sSelect.pSrc = pFrom;
  pFrom->nSrc = 1;
  pFrom->a[0].pSTab = pTab;
  pFrom->a[0].zName = pTab->zName;  //tag-20240424-1
  pFrom->a[0].iCursor = -1;
  sqlite3SelectPrep(pParse,&sSelect,0);
  if (pParse->nErr == 0) {
    //assert( db->mallocFailed==0 );
    sqlite3GenerateColumnNames(pParse,&sSelect);
  }
  sqlite3ExprListDelete(db,sSelect.pEList);
  pNew = sqlite3ExpandReturning(pParse,pReturning->pReturnEL,pTab);
  if (pParse->nErr == 0) {
    CNameContext sNC;
    MemSet(&sNC,0,sizeof(CNameContext));
    if (pReturning->nRetCol == 0) {
      pReturning->nRetCol = pNew->nExpr;
      pReturning->iRetCur = pParse->nTab++;
    }
    sNC.pParse = pParse;
    sNC.uNC.iBaseReg = regIn;
    sNC.ncFlags = NC_UBaseReg;
    pParse->eTriggerOp = pTrigger->op;
    pParse->pTriggerTab = pTab;
    if (sqlite3ResolveExprListNames(&sNC,pNew) == SQLITE_OK && !db->mallocFailed) {
      I64 i;
      I64 nCol = pNew->nExpr;
      I64 reg_ = pParse->nMem + 1;
      sqlite3ProcessReturningSubqueries(pNew,pTab);
      pParse->nMem += nCol + 2;
      pReturning->iRetReg = reg_;
      for (i = 0; i < nCol; i++) {
        CExpr *pCol = pNew->a[i].pExpr;
        //assert( pCol!=0 );  //Due to !db->mallocFailed ~9 lines above
        sqlite3ExprCodeFactorable(pParse,pCol,reg_ + i);
        if (sqlite3ExprAffinity(pCol) == SQLITE_AFF_REAL) {
          sqlite3VdbeAddOp1(v,OP_RealAffinity,reg_ + i);
        }
      }
      sqlite3VdbeAddOp3(v,OP_MakeRecord,reg_,i,reg_ + i);
      sqlite3VdbeAddOp2(v,OP_NewRowid,pReturning->iRetCur,reg_ + i + 1);
      sqlite3VdbeAddOp3(v,OP_Insert,pReturning->iRetCur,reg_ + i,reg_ + i + 1);
    }
  }
  sqlite3ExprListDelete(db,pNew);
  pParse->eTriggerOp = 0;
  pParse->pTriggerTab = 0;
}

//Generate VDBE code for the statements inside the body of a single
//trigger.
I32 codeTriggerProgram(CParse *pParse, CTriggerStep *pStepList, I32 orconf)
{
  I64 sq_t1;
  CTriggerStep *pStep;
  CVdbe *v = pParse->pVdbe;
  Csqlite3 *db = pParse->db;

  //assert( pParse->pTriggerTab && pParse->pToplevel );
  //assert( pStepList );
  //assert( v!=0 );
  for (pStep = pStepList; pStep; pStep = pStep->pNext) {
    // Figure out the ON CONFLICT policy that will be used for this step
    //of the trigger program. If the statement that caused this trigger
    //to fire had an explicit ON CONFLICT, then use it. Otherwise, use
    //the ON CONFLICT policy that was specified as part of the trigger
    //step statement. Example:

    //  CREATE TRIGGER AFTER INSERT ON t1 BEGIN;
    //    INSERT OR REPLACE INTO t2 VALUES(new.a, new.b);
    //  END;

    //  INSERT INTO t1 ... ;            -- insert into t2 uses REPLACE policy
    //  INSERT OR IGNORE INTO t1 ... ;  -- insert into t2 uses IGNORE policy
    if (orconf == OE_Default) {
      sq_t1 = pStep->orconf;
    } else {
      sq_t1 = orconf & 0xFF;
    }
    pParse->eOrconf = sq_t1;
    //assert( pParse->okConstFactor==0 );

    switch (pStep->op) {
      case SQTK_UPDATE:
      {
        sqlite3Update(pParse,sqlite3SrcListDup(db,pStep->pSrc,0),sqlite3ExprListDup(db,
            pStep->pExprList,0),sqlite3ExprDup(db,pStep->pWhere,0),pParse->eOrconf,0,0,0);
        sqlite3VdbeAddOp0(v,OP_ResetCount);
        break;
      }
      case SQTK_INSERT:
      {
        sqlite3Insert(pParse,sqlite3SrcListDup(db,pStep->pSrc,0),sqlite3SelectDup(db,pStep->pSelect,
            0),sqlite3IdListDup(db,pStep->pIdList),pParse->eOrconf,sqlite3UpsertDup(db,
                pStep->pUpsert));
        sqlite3VdbeAddOp0(v,OP_ResetCount);
        break;
      }
      case SQTK_DELETE:
      {
        sqlite3DeleteFrom(pParse,sqlite3SrcListDup(db,pStep->pSrc,0),sqlite3ExprDup(db,
            pStep->pWhere,0),0,0);
        sqlite3VdbeAddOp0(v,OP_ResetCount);
        break;
      }
      default:
      //assert( pStep->op==TK_SELECT );
      {
        CSelectDest sDest;
        CSelect *pSelect = sqlite3SelectDup(db,pStep->pSelect,0);
        sqlite3SelectDestInit(&sDest,SRT_Discard,0);
        sqlite3Select(pParse,pSelect,&sDest);
        sqlite3SelectDelete(db,pSelect);
        break;
      }
    }
  }

  return 0;
}

//Parse context structure pFrom has just been used to create a sub-vdbe
//(trigger program). If an error has occurred, transfer error information
//from pFrom to pTo.
U0 transferParseError(CParse *pTo, CParse *pFrom)
{
  //assert( pFrom->zErrMsg==0 || pFrom->nErr );
  //assert( pTo->zErrMsg==0 || pTo->nErr );
  if (pTo->nErr == 0) {
    pTo->zErrMsg = pFrom->zErrMsg;
    pTo->nErr = pFrom->nErr;
    pTo->rc = pFrom->rc;
  } else {
    sqlite3DbFree(pFrom->db,pFrom->zErrMsg);
  }
}

//Create and populate a new TriggerPrg object with a sub-program
//implementing trigger pTrigger with ON CONFLICT policy orconf.
CTriggerPrg *codeRowTrigger(CParse *pParse, CTrigger *pTrigger, CTable *pTab, I32 orconf)
{
  if (SqStackLow) {
    sqlite3ErrorMsg(pParse,SQ_TOO_DEEP);
    return 0;
  }
  CParse *pTop;  //Top level Parse object
  Csqlite3 *db = pParse->db;  //Database handle
  CTriggerPrg *pPrg;  //Value to return
  CExpr *pWhen = 0;  //Duplicate of trigger WHEN expression
  CVdbe *v;  //Temporary VM
  CNameContext sNC;  //Name context for sub-vdbe
  CSubProgram *pProgram = 0;  //Sub-vdbe for trigger program
  I64 iEndTrigger = 0;  //Label to jump to if WHEN is false
  CParse sSubParse;  //Parse context for sub-vdbe
  I64 nDepth;  //Trigger depth

  // Ensure that triggers are not chained too deep.  This test is linear
  //in the chaining depth, but sensible code ought not be chaining
  //triggers excessively, so that shouldn't be a problem.
  pTop = pParse;
  for (nDepth = 0; pTop->pOuterParse; pTop = pTop->pOuterParse,nDepth++) {
  }
  if (nDepth >= db->aLimit[SQLITE_LIMIT_TRIGGER_DEPTH]) {
    sqlite3ErrorMsg(pParse,"triggers nested too deep");
    return 0;
  }

  if (pParse->pToplevel) {
    pTop = pParse->pToplevel;
  } else {
    pTop = pParse;
  }
  //assert( pTrigger->zName==0 || pTab==tableOfTrigger(pTrigger) );
  //assert( pTop->pVdbe );

  // Allocate the TriggerPrg and SubProgram objects. To ensure that they
  //are freed if an error occurs, link them into the Parse.pTriggerPrg
  //list of the top-level Parse object sooner rather than later.
  pPrg = sqlite3DbMallocZero(db,sizeof(CTriggerPrg));
  if (!pPrg) {
    return 0;
  }
  pPrg->pNext = pTop->pTriggerPrg;
  pTop->pTriggerPrg = pPrg;
  pPrg->pProgram = pProgram = sqlite3DbMallocZero(db,sizeof(CSubProgram));
  if (!pProgram) {
    return 0;
  }
  sqlite3VdbeLinkSubProgram(pTop->pVdbe,pProgram);
  pPrg->pTrigger = pTrigger;
  pPrg->orconf = orconf;
  pPrg->aColmask[0] = 0xffffffff;
  pPrg->aColmask[1] = 0xffffffff;

  // Allocate and populate a new Parse context to use for coding the
  //trigger sub-program.
  sqlite3ParseObjectInit(&sSubParse,db);
  MemSet(&sNC,0,sizeof(CNameContext));
  sNC.pParse = &sSubParse;
  sSubParse.pTriggerTab = pTab;
  sSubParse.pToplevel = pTop;
  sSubParse.pTrigCoded = pTrigger;
  sSubParse.nSelect = pTrigger->nSelect;
  sSubParse.zAuthContext = pTrigger->zName;
  sSubParse.eTriggerOp = pTrigger->op;
  sSubParse.nQueryLoop = pParse->nQueryLoop;
  sSubParse.prepFlags = pParse->prepFlags;
  sSubParse.oldmask = 0;
  sSubParse.newmask = 0;

  v = sqlite3GetVdbe(&sSubParse);
  if (v) {
    // If one was specified, code the WHEN clause. If it evaluates to false
    //(or NULL) the sub-vdbe is immediately halted by jumping to the
    //OP_Halt inserted at the end of the program.
    if (pTrigger->pWhen) {
      pWhen = sqlite3ExprDup(db,pTrigger->pWhen,0);
      if (db->mallocFailed == 0 && SQLITE_OK == sqlite3ResolveExprNames(&sNC,pWhen)) {
        iEndTrigger = sqlite3VdbeMakeLabel(&sSubParse);
        sqlite3ExprIfFalse(&sSubParse,pWhen,iEndTrigger,SQLITE_JUMPIFNULL);
      }
      sqlite3ExprDelete(db,pWhen);
    }

    // Code the trigger program into the sub-vdbe.
    codeTriggerProgram(&sSubParse,pTrigger->step_list,orconf);

    // Insert an OP_Halt at the end of the sub-program.
    if (iEndTrigger) {
      sqlite3VdbeResolveLabel(v,iEndTrigger);
    }
    sqlite3VdbeAddOp0(v,OP_Halt);
    transferParseError(pParse,&sSubParse);

    if (pParse->nErr == 0) {
      //assert( db->mallocFailed==0 );
      pProgram->aOp = sqlite3VdbeTakeOpArray(v,&pProgram->nOp,&pTop->nMaxArg);
    }
    pProgram->nMem = sSubParse.nMem;
    pProgram->nCsr = sSubParse.nTab;
    pProgram->token = pTrigger(U8 *);
    pPrg->aColmask[0] = sSubParse.oldmask;
    pPrg->aColmask[1] = sSubParse.newmask;
    sqlite3VdbeDelete(v);
  } else {
    transferParseError(pParse,&sSubParse);
  }

  //assert( !sSubParse.pTriggerPrg && !sSubParse.nMaxArg );
  sqlite3ParseObjectReset(&sSubParse);
  return pPrg;
}

//Return a pointer to a TriggerPrg object containing the sub-program for
//trigger pTrigger with default ON CONFLICT algorithm orconf. If no such
//TriggerPrg object exists, a new object is allocated and populated before
//being returned.
CTriggerPrg *getRowTrigger(CParse *pParse, CTrigger *pTrigger, CTable *pTab, I32 orconf)
{
  CParse *sq_t1;
  CParse *pRoot;
  if (pParse->pToplevel) {
    sq_t1 = pParse->pToplevel;
  } else {
    sq_t1 = pParse;
  }
  pRoot = sq_t1;
  CTriggerPrg *pPrg;

  //assert( pTrigger->zName==0 || pTab==tableOfTrigger(pTrigger) );

  // It may be that this trigger has already been coded (or is in the
  //process of being coded). If this is the case, then an entry with
  //a matching TriggerPrg.pTrigger field will be present somewhere
  //in the Parse.pTriggerPrg list. Search for such an entry.
  for (pPrg = pRoot->pTriggerPrg; pPrg && (pPrg->pTrigger != pTrigger ||
      pPrg->orconf != orconf); pPrg = pPrg->pNext) {
  }

  // If an existing TriggerPrg could not be located, create a new one.
  if (!pPrg) {
    pPrg = codeRowTrigger(pParse,pTrigger,pTab,orconf);
    pParse->db->errByteOffset = -1;
  } else {
    // Check if this trigger is being called recursively. If it is, then
    //the VM might hit the trigger nesting limit.
    CParse *p;
    for (p = pParse; p; p = p->pOuterParse) {
      if (pTrigger == p->pTrigCoded) {
        sqlite3MayAbort(pParse);
      }
    }
  }

  return pPrg;
}

//Generate code for the trigger program associated with trigger p on
//table pTab. The reg, orconf and ignoreJump parameters passed to this
//function are the same as those described in the header function for
//sqlite3CodeRowTrigger()
U0 sqlite3CodeRowTriggerDirect(CParse *pParse, CTrigger *p, CTable *pTab, I32 reg_, I32 orconf,
    I32 ignoreJump)
{
  I64 sq_t1;
  CVdbe *v = sqlite3GetVdbe(pParse);  //Main VM
  CTriggerPrg *pPrg;
  pPrg = getRowTrigger(pParse,p,pTab,orconf);
  //assert( pPrg || pParse->nErr );

  // Code the OP_Program opcode in the parent VDBE. P4 of the OP_Program
  //is a pointer to the sub-vdbe containing the trigger program.
  if (pPrg) {
    I64 bRecursive;
    if (p->zName && 0 == (pParse->db->flags & SQLITE_RecTriggers)) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    bRecursive = sq_t1;

    sqlite3VdbeAddOp4(v,OP_Program,reg_,ignoreJump,SqI32(++pParse->nMem),pPrg->pProgram(U8 *),
        P4_SUBPROGRAM);

    // Set the P5 operand of the OP_Program instruction to non-zero if
    //recursive invocation of this trigger program is disallowed. Recursive
    //invocation is disallowed if (a) the sub-program is really a trigger,
    //not a foreign key action, and (b) the flag to enable recursive triggers
    //is clear.
    sqlite3VdbeChangeP5(v,bRecursive & 0xFFFF);
  }
}

//This is called to code the required FOR EACH ROW triggers for an operation
//on table pTab. The operation to code triggers for (INSERT, UPDATE or DELETE)
//is given by the op parameter. The tr_tm parameter determines whether the
//BEFORE or AFTER triggers are coded. If the operation is an UPDATE, then
//parameter pChanges is passed the list of columns being modified.
//If there are no triggers that fire at the specified time for the specified
//operation on pTab, this function is a no-op.
//The reg argument is the address of the first in an array of registers
//that contain the values substituted for the new.* and old.* references
//in the trigger program. If N is the number of columns in table pTab
//(a copy of pTab->nCol), then registers are populated as follows:
//  Register       Contains
//  ------------------------------------------------------
//  reg+0          OLD.rowid
//  reg+1          OLD.* value of left-most column of pTab
//  ...            ...
//  reg+N          OLD.* value of right-most column of pTab
//  reg+N+1        NEW.rowid
//  reg+N+2        NEW.* value of left-most column of pTab
//  ...            ...
//  reg+N+N+1      NEW.* value of right-most column of pTab
//For ON DELETE triggers, the registers containing the NEW.* values will
//never be accessed by the trigger program, so they are not allocated or
//populated by the caller (there is no data to populate them with anyway).
//Similarly, for ON INSERT triggers the values stored in the OLD.* registers
//are never accessed, and so are not allocated by the caller. So, for an
//ON INSERT trigger, the value passed to this function as parameter reg
//is not a readable register, although registers (reg+N) through
//(reg+N+N+1) are.
//Parameter orconf is the default conflict resolution algorithm for the
//trigger program to use (REPLACE, IGNORE etc.). Parameter ignoreJump
//is the instruction that control should jump to if a trigger program
//raises an IGNORE exception.
U0 sqlite3CodeRowTrigger(CParse *pParse, CTrigger *pTrigger, I32 op, CExprList *pChanges, I32 tr_tm,
    CTable *pTab, I32 reg_, I32 orconf, I32 ignoreJump)
{
  CTrigger *p;  //Used to iterate through pTrigger list

  //assert( op==TK_UPDATE || op==TK_INSERT || op==TK_DELETE );
  //assert( tr_tm==TRIGGER_BEFORE || tr_tm==TRIGGER_AFTER );
  //assert( (op==TK_UPDATE)==(pChanges!=0) );

  for (p = pTrigger; p; p = p->pNext) {
    // Sanity checking:  The schema for the trigger and for the table are
    //always defined.  The trigger must be in the same schema as the table
    //or else it must be a TEMP trigger.
    //assert( p->pSchema!=0 );
    //assert( p->pTabSchema!=0 );
    //assert( p->pSchema==p->pTabSchema
    //         || p->pSchema==pParse->db->aDb[1].pSchema );

    // Determine whether we should code this trigger.  One of two choices:
    //  1. The trigger is an exact match to the current DML statement
    //  2. This is a RETURNING trigger for INSERT but we are currently
    //     doing the UPDATE part of an UPSERT.
    if (((p->op | 0) == op || (p->bReturning && p->op == SQTK_INSERT && op == SQTK_UPDATE)) &&
        (p->tr_tm | 0) == tr_tm && checkColumnOverlap(p->pColumns,pChanges)) {
      if (!p->bReturning) {
        sqlite3CodeRowTriggerDirect(pParse,p,pTab,reg_,orconf,ignoreJump);
      } else if (pParse->pToplevel == 0) {
        codeReturningTrigger(pParse,p,pTab,reg_);
      }
    }
  }
}

//Triggers may access values stored in the old.* or new.* pseudo-table.
//This function returns a 32-bit bitmask indicating which columns of the
//old.* or new.* tables actually are used by triggers. This information
//may be used by the caller, for example, to avoid having to load the entire
//old.* record into memory when executing an UPDATE or DELETE command.
//Bit 0 of the returned mask is set if the left-most column of the
//table may be accessed using an [old|new].<col> reference. Bit 1 is set if
//the second leftmost column value is required, and so on. If there
//are more than 32 columns in the table, and at least one of the columns
//with an index greater than 32 may be accessed, 0xffffffff is returned.
//It is not possible to determine if the old.rowid or new.rowid column is
//accessed by triggers. The caller must always assume that it is.
//Parameter isNew must be either 1 or 0. If it is 0, then the mask returned
//applies to the old.* table. If 1, the new.* table.
//Parameter tr_tm must be a mask with one or both of the TRIGGER_BEFORE
//and TRIGGER_AFTER bits set. Values accessed by BEFORE triggers are only
//included in the returned mask if the TRIGGER_BEFORE bit is set in the
//tr_tm parameter. Similarly, values accessed by AFTER triggers are only
//included in the returned mask if the TRIGGER_AFTER bit is set in tr_tm.
U32 sqlite3TriggerColmask(CParse *pParse, CTrigger *pTrigger, CExprList *pChanges, I32 isNew,
    I32 tr_tm, CTable *pTab, I32 orconf)
{
  I64 sq_t1;
  I64 op;
  if (pChanges) {
    sq_t1 = SQTK_UPDATE;
  } else {
    sq_t1 = SQTK_DELETE;
  }
  op = sq_t1;
  U32 noreg mask = 0;
  CTrigger *p;

  //assert( isNew==1 || isNew==0 );
  if (pTab->eTabType == 2) {
    return 0xffffffff;
  }
  for (p = pTrigger; p; p = p->pNext) {
    if ((p->op | 0) == op && (tr_tm & p->tr_tm) && checkColumnOverlap(p->pColumns,pChanges)) {
      if (p->bReturning) {
        mask = 0xffffffff;
      } else {
        CTriggerPrg *pPrg;
        pPrg = getRowTrigger(pParse,p,pTab,orconf);
        if (pPrg) {
          mask |= pPrg->aColmask[isNew];
        }
      }
    }
  }

  return mask;
}
;;

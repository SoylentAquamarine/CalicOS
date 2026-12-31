//legacy.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//Execute SQL code.  Return one of the SQLITE_ success/failure
//codes.  Also write an error message into memory obtained from
//malloc() and make *pzErrMsg point to that message.
//If the SQL is a query, then for each row in the query result
//the xCallback() function is called.  pArg becomes the first
//argument to xCallback().  If xCallback=NULL then no callback
//is invoked, even for queries.
I32 sqi_sqlite3_exec(Csqlite3 *db, U8 *zSql, I32 (*xCallback)(U8 *p0,I32 p1,U8 **p2,U8 **p3),
    U8 *pArg, U8 **pzErrMsg)
{
  I64 rc = SQLITE_OK;  //Return code
  U8 *zLeftover;  //Tail of unprocessed SQL
  Csqlite3_stmt *pStmt = 0;  //The current SQL statement
  U8 **azCols = 0;  //Names of result columns
  I64 callbackIsInit;  //True if callback data is initialized

  if (!sqlite3SafetyCheckOk(db)) {
    return sqlite3MisuseError(145970);
  }
  if (zSql == 0) {
    zSql = "";
  }

  sqlite3Error(db,SQLITE_OK);
  while (rc == SQLITE_OK && zSql[0]) {
    I64 nCol = 0;
    U8 **azVals = 0;

    pStmt = 0;
    rc = sqi_sqlite3_prepare_v2(db,zSql,-1,&pStmt,&zLeftover);
    //assert( rc==SQLITE_OK || pStmt==0 );
    if (rc != SQLITE_OK) {
      continue;
    }
    if (!pStmt) {
      // this happens for a comment or white-space
      zSql = zLeftover;
      continue;
    }
    callbackIsInit = 0;

    while (1) {
      I64 i;
      rc = sqi_sqlite3_step(pStmt);

      // Invoke the callback function if required
      if (xCallback && (SQLITE_ROW == rc || (SQLITE_DONE == rc && !callbackIsInit &&
          (db->flags & SQLITE_NullCallback)))) {
        if (!callbackIsInit) {
          nCol = sqlite3_column_count(pStmt);
          azCols = sqlite3DbMallocRaw(db,(2*nCol + 1)*8);
          if (azCols == 0) {
            goto exec_out;
          }
          for (i = 0; i < nCol; i++) {
            azCols[i] = sqlite3_column_name(pStmt,i);
            // sqlite3VdbeSetColName() installs column names as UTF8
            //strings so there is no way for sqlite3_column_name() to fail.
            //assert( azCols[i]!=0 );
          }
          callbackIsInit = 1;
        }
        if (rc == SQLITE_ROW) {
          azVals = &azCols[nCol];
          for (i = 0; i < nCol; i++) {
            azVals[i] = sqlite3_column_text(pStmt,i);
            if (!azVals[i] && sqlite3_column_type(pStmt,i) != SQLITE_NULL) {
              sqlite3OomFault(db);
              goto exec_out;
            }
          }
          azVals[i] = 0;
        }
        if (xCallback(pArg,nCol,azVals,azCols)) {
          // EVIDENCE-OF: R-38229-40159 If the callback function to
          //sqlite3_exec() returns non-zero, then sqlite3_exec() will
          //return SQLITE_ABORT.
          rc = SQLITE_ABORT;
          sqlite3VdbeFinalize(pStmt(CVdbe *));
          pStmt = 0;
          sqlite3Error(db,SQLITE_ABORT);
          goto exec_out;
        }
      }

      if (rc != SQLITE_ROW) {
        rc = sqlite3VdbeFinalize(pStmt(CVdbe *));
        pStmt = 0;
        zSql = zLeftover;
        while (sqlite3CtypeMap[zSql[0]] & 1) {
          zSql++;
        }
        break;
      }
    }

    sqlite3DbFree(db,azCols);
    azCols = 0;
  }

exec_out:
  if (pStmt) {
    sqlite3VdbeFinalize(pStmt(CVdbe *));
  }
  sqlite3DbFree(db,azCols);

  rc = sqlite3ApiExit(db,rc);
  if (rc != SQLITE_OK && pzErrMsg) {
    *pzErrMsg = sqlite3DbStrDup(0,sqlite3_errmsg(db));
    if (*pzErrMsg == 0) {
      rc = SQLITE_NOMEM_BKPT;
      sqlite3Error(db,SQLITE_NOMEM);
    }
  } else if (pzErrMsg) {
    *pzErrMsg = 0;
  }

  //assert( (rc&db->errMask)==rc );
  return rc;
}
;;

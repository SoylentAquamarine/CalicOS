//loadext.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

Csqlite3AutoExtList sqlite3Autoext;

//Register a statically linked extension that is automatically
//loaded by every new database connection.
I32 sqlite3_auto_extension(U0 (*xInit)())
{
  I64 rc = SQLITE_OK;

  {
    U32 noreg i;

    ;
    for (i = 0; i < sqlite3Autoext.nExt; i++) {
      if (sqlite3Autoext.aExt[i] == xInit) {
        break;
      }
    }
    if (i == sqlite3Autoext.nExt) {
      U64 nByte = ((sqlite3Autoext.nExt + 1) & 0xFFFFFFFF)*sizeof(U8 *);
      U8 **aNew;
      aNew = sqlite3_realloc64(sqlite3Autoext.aExt,nByte);
      if (aNew == 0) {
        rc = SQLITE_NOMEM_BKPT;
      } else {
        sqlite3Autoext.aExt = aNew;
        sqlite3Autoext.aExt[sqlite3Autoext.nExt] = xInit;
        sqlite3Autoext.nExt++;
      }
    }
    //assert( (rc&0xff)==rc );
    return rc;
  }
}

//Cancel a prior call to sqlite3_auto_extension.  Remove xInit from the
//set of routines that is invoked for each new database connection, if it
//is currently on the list.  If xInit is not on the list, then this
//routine is a no-op.
//Return 1 if xInit was found on the list and removed.  Return 0 if xInit
//was not on the list.
I32 sqlite3_cancel_auto_extension(U0 (*xInit)())
{
  I64 n = 0;

  {
    I64 i;
    ;

    for (i = SqI32(sqlite3Autoext.nExt) - 1; i >= 0; i--) {
      if (sqlite3Autoext.aExt[i] == xInit) {
        sqlite3Autoext.nExt--;
        sqlite3Autoext.aExt[i] = sqlite3Autoext.aExt[sqlite3Autoext.nExt];
        n++;
        break;
      }
    }
  }
  return n;
}

//Reset the automatic extension loading mechanism.
U0 sqlite3_reset_auto_extension()
{
  {
    ;
    sqlite3_free(sqlite3Autoext.aExt);
    sqlite3Autoext.aExt = 0;
    sqlite3Autoext.nExt = 0;
  }
}

//Load all automatic extensions.
//If anything goes wrong, set an error in the database connection.
U0 sqlite3AutoLoadExtensions(Csqlite3 *db)
{
  U32 noreg i;
  I64 go = 1;
  I64 rc;
  I32 (*xInit)(Csqlite3 *p0,U8 **p1,Csqlite3_api_routines *p2);

  ;
  if (sqlite3Autoext.nExt == 0) {
    // Common case: early out without every having to acquire a mutex
    return;
  }
  for (i = 0; go; i++) {
    U8 *zErrmsg;

    Csqlite3_api_routines *pThunk = 0;

    if (i >= sqlite3Autoext.nExt) {
      xInit = 0;
      go = 0;
    } else {
      xInit = sqlite3Autoext.aExt[i];
    }
    zErrmsg = 0;
    if (xInit && (rc = xInit(db,&zErrmsg,pThunk)) != 0) {
      sqlite3ErrorWithMsg(db,rc,"automatic extension loading failed: %s",zErrmsg);
      go = 0;
    }
    sqlite3_free(zErrmsg);
  }
}
;;

//main.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

I32 aHardLimit[16]=
{
 SQLITE_MAX_LENGTH,SQLITE_MAX_SQL_LENGTH,SQLITE_MAX_COLUMN,100,SQLITE_MAX_COMPOUND_SELECT,
 SQLITE_MAX_VDBE_OP,SQLITE_MAX_FUNCTION_ARG,SQLITE_MAX_ATTACHED,SQLITE_MAX_LIKE_PATTERN_LENGTH,
 SQLITE_MAX_VARIABLE_NUMBER,SQLITE_MAX_TRIGGER_DEPTH,SQLITE_MAX_WORKER_THREADS,
 SQLITE_MAX_PARSER_DEPTH,SQLITE_MAX_SCHEMA,SQLITE_MAX_TRIGGER_STEPS,SQLITE_MAX_CTES};
U8 *sqlite3BuiltinExtensions[1];
U8 *sqlite3ErrStr_aMsg[29]=
{
 "not an error","SQL logic error",0,"access permission denied","query aborted",
 "database is locked","database table is locked","out of memory",
 "attempt to write a readonly database","interrupted","disk I/O error",
 "database disk image is malformed","unknown operation","database or disk is full",
 "unable to open database file","locking protocol",0,"database schema has changed",
 "string or blob too big","constraint failed","datatype mismatch",
 "bad parameter or other API misuse",0,"authorization denied",0,"column index out of range",
 "file is not a database","notification message","warning message"};
COpenMode sqlite3ParseUri_aCacheMode[3];
COpenMode sqlite3ParseUri_aOpenMode[5];
U64 sqlite3_config_mAnytimeConfigOption;
U8 *sqlite3_data_directory;
Csqlite3_db_config_aFlagOp sqlite3_db_config_aFlagOp[21];
U8 *sqlite3_temp_directory;
U8 sqliteDefaultBusyCallback_delays[12]=
{
 1,2,5,10,15,20,25,25,25,50,50,100};
U8 sqliteDefaultBusyCallback_totals[12]=
{
 0,1,3,8,18,33,53,78,103,128,178,228};

//This is an extension initializer that is a no-op and always
//succeeds, except that it fails if the fault-simulation is set
//to 500.
I32 sqlite3TestExtInit(Csqlite3 *db)
{
  no_warn db;
  return sqlite3FaultSim(500);
}

// IMPLEMENTATION-OF: R-53536-42575 The sqlite3_libversion() function returns
//a pointer to the to the sqlite3_version[] string constant.
U8 *sqlite3_libversion()
{
  return sqlite3_version;
}

// IMPLEMENTATION-OF: R-35210-63508 The sqlite3_libversion_number() function
//returns an integer equal to SQLITE_VERSION_NUMBER.
I32 sqlite3_libversion_number()
{
  return SQLITE_VERSION_NUMBER;
}

// IMPLEMENTATION-OF: R-20790-14025 The sqlite3_threadsafe() function returns
//zero if and only if SQLite was compiled with mutexing code omitted due to
//the SQLITE_THREADSAFE compile-time option being set to 0.
I32 sqlite3_threadsafe()
{
  return 0;
}

//Initialize SQLite.
//The sqlite3_initialize() routine must be called to initialize the
//memory allocation, VFS, and mutex subsystems prior to doing any
//serious work.  As long as you do not compile with SQLITE_OMIT_AUTOINIT
//this routine will be called automatically by key routines such as
//sqlite3_open().
//This routine is a no-op except on its very first call for the process,
//or for the first call after a call to sqlite3_shutdown.  Most calls
//to sqlite3_initialize() are, in fact, no-ops.  For that reason, the
//routine is broken into two pieces:
//    sqlite3Initialize()     Does the actual work of initialization
//    sqlite3_initialize()    Checks to see if initialization is needed
//                            and invokes sqlite3Initialize() if it is.
//The sqlite3_initialize() interface is called frequently, but
//sqlite3Initialize() runs rarely.  The function is broken up this way
//to avoid wasting CPU cycles with unnecessary stack setup for local
//variables in cases where it is not needed.
//The first thread to call sqlite3_initialize() runs the initialization to
//completion. If subsequent threads call sqlite3_initialize() before the first
//thread has finished the initialization process, then the subsequent
//threads must block until the first thread finishes with the initialization.
//The first thread might call this routine recursively.  Recursive
//calls to this routine should not block, of course.  Otherwise the
//initialization process would never complete.
//Let X be the first thread to enter sqlite3_initialize().  Let Y be some
//other thread.  While the initial invocation of sqlite3_initialize() by X
//is incomplete, it is required that:
//   *  Calls to sqlite3_initialize() from Y must block until the outer-most
//      call by X completes.
//   *  Recursive calls to sqlite3_initialize() from thread X return
//      immediately without blocking.
I32 sqlite3Initialize()
{
  // The main static mutex
  I64 rc;  //Result code

  // If the following assert() fails on some obscure processor/compiler
  //combination to warn that SQLite has been mis-compiled.  If you hit
  //this assert(), that means you need to recompile with the
  //-DSQLITE_PTRSIZE=n compile-time option to set the correct pointer size.
  //assert( SQLITE_PTRSIZE==sizeof(char*) );

  // Make sure the mutex subsystem is initialized.  If unable to
  //initialize the mutex subsystem, return early with the error.
  //If the system is so sick that we are unable to allocate a mutex,
  //there is not much SQLite is going to be able to do.

  //The mutex subsystem must take care of serializing its own
  //initialization.
  rc = 0;
  if (rc) {
    return rc;
  }

  // Initialize the malloc() system and the recursive pInitMutex mutex.
  //This operation is protected by the STATIC_MAIN mutex.  Note that
  //MutexAlloc() is called for a static mutex prior to initializing the
  //malloc subsystem - this implies that the allocation of a static
  //mutex must not require support from the malloc subsystem.
  sqlite3Config.isMutexInit = 1;
  if (!sqlite3Config.isMallocInit) {
    rc = sqlite3MallocInit();
  }
  if (rc == SQLITE_OK) {
    sqlite3Config.isMallocInit = 1;
    if (!sqlite3Config.pInitMutex) {
      sqlite3Config.pInitMutex = 8;
      if (sqlite3Config.bCoreMutex && !sqlite3Config.pInitMutex) {
        rc = SQLITE_NOMEM_BKPT;
      }
    }
  }
  if (rc == SQLITE_OK) {
    sqlite3Config.nRefInitMutex++;
  }

  // If rc is not SQLITE_OK at this point, then either the malloc
  //subsystem could not be initialized or the system failed to allocate
  //the pInitMutex mutex. Return an error in either case.
  if (rc != SQLITE_OK) {
    return rc;
  }

  // Do the rest of the initialization under the recursive mutex so
  //that we will be able to handle recursive calls into
  //sqlite3_initialize().  The recursive calls normally come through
  //sqlite3_os_init() when it invokes sqlite3_vfs_register(), but other
  //recursive calls might also be possible.

  //IMPLEMENTATION-OF: R-00140-37445 SQLite automatically serializes calls
  //to the xInit method, so the xInit method need not be threadsafe.

  //The following mutex is what serializes access to the appdef pcache xInit
  //methods.  The sqlite3_pcache_methods.xInit() all is embedded in the
  //call to sqlite3PcacheInitialize().
  if (sqlite3Config.isInit == 0 && sqlite3Config.inProgress == 0) {
    sqlite3Config.inProgress = 1;

    MemSet(&sqlite3BuiltinFunctions,0,sizeof(CFuncDefHash));
    sqlite3RegisterBuiltinFunctions();
    if (sqlite3Config.isPCacheInit == 0) {
      rc = sqlite3PcacheInitialize();
    }
    if (rc == SQLITE_OK) {
      sqlite3Config.isPCacheInit = 1;
      rc = sqlite3OsInit();
    }

    if (rc == SQLITE_OK) {
      sqlite3PCacheBufferSetup(sqlite3Config.pPage,sqlite3Config.szPage,sqlite3Config.nPage);

    }
    if (rc == SQLITE_OK) {
      sqlite3Config.isInit = 1;

    }
    sqlite3Config.inProgress = 0;
  }

  // Go back under the static mutex and clean up the recursive
  //mutex to prevent a resource leak.
  sqlite3Config.nRefInitMutex--;
  if (sqlite3Config.nRefInitMutex <= 0) {
    //assert( sqlite3GlobalConfig.nRefInitMutex==0 );
    sqlite3Config.pInitMutex = 0;
  }

  // The following is just a sanity check to make sure SQLite has
  //been compiled correctly.  It is important to run this code, but
  //we don't want to run it too often and soak up CPU cycles for no
  //reason.  So we run it once during initialization.

  // Do extra initialization steps requested by the SQLITE_EXTRA_INIT
  //compile-time option.

  return rc;
}

I32 sqi_sqlite3_initialize()
{
  // If this build does not support writable static data (WSD) natively
  //then we have to invoke the (application-supplied) WSD initialization
  //routine before doing anything else.

  if (sqlite3Config.isInit) {
    // SQLite has already been initialized.  Fast early-out.
    return SQLITE_OK;
  } else {
    // Invoke sqlite3Initialize() to do the actual work.
    return sqlite3Initialize();
  }
}

//Undo the effects of sqlite3_initialize().  Must not be called while
//there are outstanding database connections or memory allocations or
//while any part of SQLite is otherwise in use in any thread.  This
//routine is not threadsafe.  But it is safe to invoke this routine
//on when SQLite is already shut down.  If SQLite is already shut down
//when this routine is invoked, then this routine is a harmless no-op.
I32 sqi_sqlite3_shutdown()
{
  if (sqlite3Config.isInit) {
    sqlite3_os_end();
    sqlite3_reset_auto_extension();
    sqlite3Config.isInit = 0;
  }
  if (sqlite3Config.isPCacheInit) {
    sqlite3PcacheShutdown();
    sqlite3Config.isPCacheInit = 0;
  }
  if (sqlite3Config.isMallocInit) {
    sqlite3MallocEnd();
    sqlite3Config.isMallocInit = 0;

    // The heap subsystem has now been shutdown and these values are supposed
    //to be NULL or point to memory that was obtained from sqlite3_malloc(),
    //which would rely on that heap subsystem; therefore, make sure these
    //values cannot refer to heap memory that was just invalidated when the
    //heap subsystem was shutdown.  This is only done if the current call to
    //this function resulted in the heap subsystem actually being shutdown.
    sqlite3_data_directory = 0;
    sqlite3_temp_directory = 0;
  }
  if (sqlite3Config.isMutexInit) {
    sqlite3Config.isMutexInit = 0;
  }

  return SQLITE_OK;
}

//This API allows applications to modify the global configuration of
//the SQLite library at run-time.
//This routine should only be called when there are no outstanding
//database connections or memory allocations.  This routine is not
//threadsafe.  Failure to heed these warnings can lead to unpredictable
//behavior.
I32 sqlite3_config(I32 op, ...)
{
  I64 *ap;
  I64 rc = SQLITE_OK;

  // sqlite3_config() normally returns SQLITE_MISUSE if it is invoked while
  //the SQLite library is in use.  Except, a few selected opcodes
  //are allowed.
  if (sqlite3Config.isInit) {
    if (op < 0 || op > 63 || ((1 << op) & sqlite3_config_mAnytimeConfigOption) == 0) {
      return sqlite3MisuseError(193083);
    }
  }

  ap = argv;
  switch (op) {
    // Mutex configuration options are only available in a threadsafe
    //compile.

    case SQLITE_CONFIG_MALLOC:
    {
      // EVIDENCE-OF: R-55594-21030 The SQLITE_CONFIG_MALLOC option takes a
      //single argument which is a pointer to an instance of the
      //sqlite3_mem_methods structure. The argument specifies alternative
      //low-level memory allocation routines to be used in place of the memory
      //allocation routines built into SQLite.
      MemCpy(&sqlite3Config.m,*SqPtr(ap++)(Csqlite3_mem_methods **),sizeof(Csqlite3_mem_methods));
      break;
    }
    case SQLITE_CONFIG_GETMALLOC:
    {
      // EVIDENCE-OF: R-51213-46414 The SQLITE_CONFIG_GETMALLOC option takes a
      //single argument which is a pointer to an instance of the
      //sqlite3_mem_methods structure. The sqlite3_mem_methods structure is
      //filled with the currently defined memory allocation routines.
      if (sqlite3Config.m.xMalloc == 0) {
        sqlite3MemSetDefault();
      }
      MemCpy(*SqPtr(ap++)(Csqlite3_mem_methods **),&sqlite3Config.m,sizeof(Csqlite3_mem_methods));
      break;
    }
    case SQLITE_CONFIG_MEMSTATUS:
    {
      //assert( !sqlite3GlobalConfig.isInit );  //Cannot change at runtime
      // EVIDENCE-OF: R-61275-35157 The SQLITE_CONFIG_MEMSTATUS option takes
      //single argument of type int, interpreted as a boolean, which enables
      //or disables the collection of memory allocation statistics.
      sqlite3Config.bMemstat = *SqPtr(ap++)(I32 *);
      break;
    }
    case SQLITE_CONFIG_SMALL_MALLOC:
    {
      sqlite3Config.bSmallMalloc = *SqPtr(ap++)(I32 *) != 0;
      break;
    }
    case SQLITE_CONFIG_PAGECACHE:
    {
      // EVIDENCE-OF: R-18761-36601 There are three arguments to
      //SQLITE_CONFIG_PAGECACHE: A pointer to 8-byte aligned memory (pMem),
      //the size of each page cache line (sz), and the number of cache lines
      //(N).
      sqlite3Config.pPage = *SqPtr(ap++)(U8 **);
      sqlite3Config.szPage = *SqPtr(ap++)(I32 *);
      sqlite3Config.nPage = *SqPtr(ap++)(I32 *);
      break;
    }
    case SQLITE_CONFIG_PCACHE_HDRSZ:
    {
      // EVIDENCE-OF: R-39100-27317 The SQLITE_CONFIG_PCACHE_HDRSZ option takes
      //a single parameter which is a pointer to an integer and writes into
      //that integer the number of extra bytes per page required for each page
      //in SQLITE_CONFIG_PAGECACHE.
      **SqPtr(ap++)(I32 **) = sqlite3HeaderSizeBtree() + sqlite3HeaderSizePcache() + sqlite3HeaderSizePcache1();
      break;
    }

    case SQLITE_CONFIG_PCACHE:
    {
      // no-op
      break;
    }
    case SQLITE_CONFIG_GETPCACHE:
    {
      // now an error
      rc = SQLITE_ERROR;
      break;
    }

    case SQLITE_CONFIG_PCACHE2:
    {
      // EVIDENCE-OF: R-63325-48378 The SQLITE_CONFIG_PCACHE2 option takes a
      //single argument which is a pointer to an sqlite3_pcache_methods2
      //object. This object specifies the interface to a custom page cache
      //implementation.
      MemCpy(&sqlite3Config.pcache2,*SqPtr(ap++)(Csqlite3_pcache_methods2 **),
          sizeof(Csqlite3_pcache_methods2));
      break;
    }
    case SQLITE_CONFIG_GETPCACHE2:
    {
      // EVIDENCE-OF: R-22035-46182 The SQLITE_CONFIG_GETPCACHE2 option takes a
      //single argument which is a pointer to an sqlite3_pcache_methods2
      //object. SQLite copies of the current page cache implementation into
      //that object.
      if (sqlite3Config.pcache2.xInit == 0) {
        sqlite3PCacheSetDefault();
      }
      MemCpy(*SqPtr(ap++)(Csqlite3_pcache_methods2 **),&sqlite3Config.pcache2,
          sizeof(Csqlite3_pcache_methods2));
      break;
    }

    // EVIDENCE-OF: R-06626-12911 The SQLITE_CONFIG_HEAP option is only
    //available if SQLite is compiled with either SQLITE_ENABLE_MEMSYS3 or
    //SQLITE_ENABLE_MEMSYS5 and returns SQLITE_ERROR if invoked otherwise.

    case SQLITE_CONFIG_LOOKASIDE:
    {
      sqlite3Config.szLookaside = *SqPtr(ap++)(I32 *);
      sqlite3Config.nLookaside = *SqPtr(ap++)(I32 *);
      break;
    }

    // Record a pointer to the logger function and its first argument.
    //The default is NULL.  Logging is disabled if the function pointer is
    //NULL.
    case SQLITE_CONFIG_LOG:
    {
      // MSVC is picky about pulling func ptrs from va lists.
      //http://support.microsoft.com/kb/47961
      //sqlite3GlobalConfig.xLog = va_arg(ap, void(*)(void*,int,const char*));
      U0 (*xLog)(U8 *p0,I32 p1,U8 *p2);
      xLog = *SqPtr(ap++)(U8 **);
      U8 *pLogArg = *SqPtr(ap++)(U8 **);
      sqlite3Config.xLog = xLog;
      sqlite3Config.pLogArg = pLogArg;
      break;
    }

    // EVIDENCE-OF: R-55548-33817 The compile-time setting for URI filenames
    //can be changed at start-time using the
    //sqlite3_config(SQLITE_CONFIG_URI,1) or
    //sqlite3_config(SQLITE_CONFIG_URI,0) configuration calls.
    case SQLITE_CONFIG_URI:
    {
      // EVIDENCE-OF: R-25451-61125 The SQLITE_CONFIG_URI option takes a single
      //argument of type int. If non-zero, then URI handling is globally
      //enabled. If the parameter is zero, then URI handling is globally
      //disabled.
      I64 bOpenUri = *SqPtr(ap++)(I32 *);
      sqlite3Config.bOpenUri = bOpenUri & 0xFF;
      break;
    }

    case SQLITE_CONFIG_COVERING_INDEX_SCAN:
    {
      // EVIDENCE-OF: R-36592-02772 The SQLITE_CONFIG_COVERING_INDEX_SCAN
      //option takes a single integer argument which is interpreted as a
      //boolean in order to enable or disable the use of covering indices for
      //full table scans in the query optimizer.
      sqlite3Config.bUseCis = *SqPtr(ap++)(I32 *);
      break;
    }

    case SQLITE_CONFIG_MMAP_SIZE:
    {
      // EVIDENCE-OF: R-58063-38258 SQLITE_CONFIG_MMAP_SIZE takes two 64-bit
      //integer (sqlite3_int64) values that are the default mmap size limit
      //(the default setting for PRAGMA mmap_size) and the maximum allowed
      //mmap size limit.
      I64 szMmap = *ap++;
      I64 mxMmap = *ap++;
      // EVIDENCE-OF: R-53367-43190 If either argument to this option is
      //negative, then that argument is changed to its compile-time default.

      //EVIDENCE-OF: R-34993-45031 The maximum allowed mmap size will be
      //silently truncated if necessary so that it does not exceed the
      //compile-time maximum mmap size set by the SQLITE_MAX_MMAP_SIZE
      //compile-time option.
      if (mxMmap < 0 || mxMmap > 0) {
        mxMmap = 0;
      }
      if (szMmap < 0) {
        szMmap = SQLITE_DEFAULT_MMAP_SIZE;
      }
      if (szMmap > mxMmap) {
        szMmap = mxMmap;
      }
      sqlite3Config.mxMmap = mxMmap;
      sqlite3Config.szMmap = szMmap;
      break;
    }

    case SQLITE_CONFIG_PMASZ:
    {
      sqlite3Config.szPma = *SqPtr(ap++)(U32 *);
      break;
    }

    case SQLITE_CONFIG_STMTJRNL_SPILL:
    {
      sqlite3Config.nStmtSpill = *SqPtr(ap++)(I32 *);
      break;
    }

    // SQLITE_ENABLE_SORTER_REFERENCES

    // SQLITE_OMIT_DESERIALIZE

    case SQLITE_CONFIG_ROWID_IN_VIEW:
    {
      I32 *pVal = *SqPtr(ap++)(I32 **);

      *pVal = 0;
      break;
    }

    default:
    {
      rc = SQLITE_ERROR;
      break;
    }
  }
  no_warn argc;
  return rc;
}

//Set up the lookaside buffers for a database connection.
//Return SQLITE_OK on success.
//If lookaside is already active, return SQLITE_BUSY.
//The sz parameter is the number of bytes in each lookaside slot.
//The cnt parameter is the number of slots.  If pBuf is NULL the
//space for the lookaside memory is obtained from sqlite3_malloc()
//or similar.  If pBuf is not NULL then it is sz*cnt bytes of memory
//to use for the lookaside memory.
I32 setupLookaside(Csqlite3 *db, U8 *pBuf, I32 sz, I32 cnt)
{
  // SQLITE_OMIT_LOOKASIDE
  no_warn db,pBuf,sz,cnt;
  return SQLITE_OK;
}

//Return the mutex associated with a database connection.
Csqlite3_mutex *sqlite3_db_mutex(Csqlite3 *db)
{
  return db->mutex;
}

//Free up as much memory as we can from the given database
//connection.
I32 sqi_sqlite3_db_release_memory(Csqlite3 *db)
{
  I64 i;

  for (i = 0; i < db->nDb; i++) {
    CBtree *pBt = db->aDb[i].pBt;
    if (pBt) {
      CPager *pPager = sqlite3BtreePager(pBt);
      sqlite3PagerShrink(pPager);
    }
  }
  return SQLITE_OK;
}

//Flush any dirty pages in the pager-cache for any attached database
//to disk.
I32 sqi_sqlite3_db_cacheflush(Csqlite3 *db)
{
  I64 i;
  I64 rc = SQLITE_OK;
  I64 bSeenBusy = 0;

  for (i = 0; rc == SQLITE_OK && i < db->nDb; i++) {
    CBtree *pBt = db->aDb[i].pBt;
    if (pBt && sqlite3BtreeTxnState(pBt) == SQLITE_TXN_WRITE) {
      CPager *pPager = sqlite3BtreePager(pBt);
      rc = sqlite3PagerFlush(pPager);
      if (rc == SQLITE_BUSY) {
        bSeenBusy = 1;
        rc = SQLITE_OK;
      }
    }
  }
  if (rc == SQLITE_OK && bSeenBusy) {
    return SQLITE_BUSY;
  }
  return rc;
}

//Configuration settings for an individual database connection
I32 sqlite3_db_config(Csqlite3 *db, I32 op, ...)
{
  I64 *ap;
  I64 rc = SQLITE_ERROR;

  ap = argv;
  switch (op) {
    case SQLITE_DBCONFIG_MAINDBNAME:
    {
      // IMP: R-06824-28531
      // IMP: R-36257-52125
      db->aDb[0].zDbSName = *SqPtr(ap++)(U8 **);
      rc = SQLITE_OK;
      break;
    }
    case SQLITE_DBCONFIG_LOOKASIDE:
    {
      U8 *pBuf = *SqPtr(ap++)(U8 **);  //IMP: R-26835-10964
      I64 sz = *SqPtr(ap++)(I32 *);  //IMP: R-47871-25994
      I64 cnt = *SqPtr(ap++)(I32 *);  //IMP: R-04460-53386
      rc = setupLookaside(db,pBuf,sz,cnt);
      break;
    }
    case SQLITE_DBCONFIG_FP_DIGITS:
    {
      // Deliberate no-op as of 2026-11-20, as changing the float->text
      //algorithm can cause stale indexes in schemas that misuse
      //floating point values.  SQLITE_TESTCTRL_FP_DIGITS is provided
      //as an alternative, for testing purposes only.
      break;
    }
    default:
    {
      U32 noreg i;
      for (i = 0; i < 21*sizeof(Csqlite3_db_config_aFlagOp)/sizeof(Csqlite3_db_config_aFlagOp); i++) {
        if (sqlite3_db_config_aFlagOp[i].op == op) {
          I64 onoff = *SqPtr(ap++)(I32 *);
          I32 *pRes = *SqPtr(ap++)(I32 **);
          U64 oldFlags = db->flags;
          if (onoff > 0) {
            db->flags |= sqlite3_db_config_aFlagOp[i].mask;
          } else if (onoff == 0) {
            db->flags &= ~sqlite3_db_config_aFlagOp[i].mask;
          }
          if (oldFlags != db->flags) {
            sqlite3ExpirePreparedStatements(db,0);
          }
          if (pRes) {
            *pRes = (db->flags & sqlite3_db_config_aFlagOp[i].mask) != 0;
          }
          rc = SQLITE_OK;
          break;
        }
      }
      break;
    }
  }
  no_warn argc;
  return rc;
}

//This is the default collating function named "BINARY" which is always
//available.
I32 sqlite3BinaryCompare(U8 *NotUsed, I32 nKey1, U8 *pKey1, I32 nKey2, U8 *pKey2)
{
  I64 rc;
  I64 n;
  if (nKey1 < nKey2) {
    n = nKey1;
  } else {
    n = nKey2;
  }
  // EVIDENCE-OF: R-65033-28449 The built-in BINARY collation compares
  //strings byte by byte using the memcmp() function from the standard C
  //library.
  //assert( pKey1 && pKey2 );
  rc = SqMemCmp(pKey1,pKey2,n);
  if (rc == 0) {
    rc = nKey1 - nKey2;
  }
  no_warn NotUsed;
  return rc;
}

//This is the collating function named "RTRIM" which is always
//available.  Ignore trailing spaces.
I32 rtrimCollFunc(U8 *pUser, I32 nKey1, U8 *pKey1, I32 nKey2, U8 *pKey2)
{
  U8 *pK1 = pKey1;
  U8 *pK2 = pKey2;
  while (nKey1 && pK1[nKey1 - 1] == ' ') {
    nKey1--;
  }
  while (nKey2 && pK2[nKey2 - 1] == ' ') {
    nKey2--;
  }
  return sqlite3BinaryCompare(pUser,nKey1,pKey1,nKey2,pKey2);
}

//Another built-in collating sequence: NOCASE.
//This collating sequence is intended to be used for "case independent
//comparison". SQLite's knowledge of upper and lower case equivalents
//extends only to the 26 characters used in the English language.
//At the moment there is only a UTF-8 implementation.
I32 nocaseCollatingFunc(U8 *NotUsed, I32 nKey1, U8 *pKey1, I32 nKey2, U8 *pKey2)
{
  I64 sq_t1;
  I64 r;
  if (nKey1 < nKey2) {
    sq_t1 = nKey1;
  } else {
    sq_t1 = nKey2;
  }
  r = sqlite3_strnicmp(pKey1,pKey2,sq_t1);
  if (0 == r) {
    r = nKey1 - nKey2;
  }
  no_warn NotUsed;
  return r;
}

//Return the ROWID of the most recent insert
I64 sqlite3_last_insert_rowid(Csqlite3 *db)
{
  I64 iRet;

  iRet = db->lastRowid;
  return iRet;
}

//Set the value returned by the sqlite3_last_insert_rowid() API function.
U0 sqlite3_set_last_insert_rowid(Csqlite3 *db, I64 iRowid)
{
  db->lastRowid = iRowid;
}

//Return the number of changes in the most recently executed DML
//statement.
I64 sqlite3_changes64(Csqlite3 *db)
{
  I64 iRet;

  iRet = db->nChange;
  return iRet;
}

I32 sqlite3_changes(Csqlite3 *db)
{
  return SqI32(sqlite3_changes64(db));
}

//Return the number of changes since the database handle was opened.
I64 sqlite3_total_changes64(Csqlite3 *db)
{
  I64 iRet;

  iRet = db->nTotalChange;
  return iRet;
}

I32 sqlite3_total_changes(Csqlite3 *db)
{
  return SqI32(sqlite3_total_changes64(db));
}

//Close all open savepoints. This function only manipulates fields of the
//database handle object, it does not close any savepoints that may be open
//at the b-tree/pager level.
U0 sqlite3CloseSavepoints(Csqlite3 *db)
{
  while (db->pSavepoint) {
    CSavepoint *pTmp = db->pSavepoint;
    db->pSavepoint = pTmp->pNext;
    sqlite3DbFree(db,pTmp);
  }
  db->nSavepoint = 0;
  db->nStatement = 0;
  db->isTransactionSavepoint = 0;
}

//Invoke the destructor function associated with FuncDef p, if any. Except,
//if this is not the last copy of the function, do not invoke it. Multiple
//copies of a single function are created when create_function() is called
//with SQLITE_ANY as the encoding.
U0 functionDestroy(Csqlite3 *db, CFuncDef *p)
{
  CFuncDestructor *pDestructor;
  //assert( (p->funcFlags & SQLITE_FUNC_BUILTIN)==0 );
  pDestructor = p->u.pDestructor;
  if (pDestructor) {
    pDestructor->nRef--;
    if (pDestructor->nRef == 0) {
      pDestructor->xDestroy(pDestructor->pUserData);
      sqlite3DbFree(db,pDestructor);
    }
  }
}

//Disconnect all sqlite3_vtab objects that belong to database connection
//db. This is called when db is being closed.
U0 disconnectAllVtab(Csqlite3 *db)
{
  no_warn db;
}

//Return TRUE if database connection db has unfinalized prepared
//statements or unfinished sqlite3_backup objects.
I32 connectionIsBusy(Csqlite3 *db)
{
  I64 j;
  //assert( sqlite3_mutex_held(db->mutex) );
  if (db->pVdbe) {
    return 1;
  }
  for (j = 0; j < db->nDb; j++) {
    CBtree *pBt = db->aDb[j].pBt;
    if (pBt && sqlite3BtreeIsInBackup(pBt)) {
      return 1;
    }
  }
  return 0;
}

//Close an existing SQLite database
I32 sqlite3Close(Csqlite3 *db, I32 forceZombie)
{
  if (!db) {
    // EVIDENCE-OF: R-63257-11740 Calling sqlite3_close() or
    //sqlite3_close_v2() with a NULL pointer argument is a harmless no-op.
    return SQLITE_OK;
  }
  if (!sqlite3SafetyCheckSickOrOk(db)) {
    return sqlite3MisuseError(193921);
  }

  if (db->mTrace & SQLITE_TRACE_CLOSE) {
    db->trace.xV2(SQLITE_TRACE_CLOSE,db->pTraceArg,db,0);
  }

  // Force xDisconnect calls on all virtual tables
  disconnectAllVtab(db);

  // If a transaction is open, the disconnectAllVtab() call above
  //will not have called the xDisconnect() method on any virtual
  //tables in the db->aVTrans[] array. The following sqlite3VtabRollback()
  //call will do so. We need to do this before the check for active
  //SQL statements below, as the v-table implementation may be storing
  //some prepared statements internally.

  // Legacy behavior (sqlite3_close() behavior) is to return
  //SQLITE_BUSY if the connection can not be closed immediately.
  if (!forceZombie && connectionIsBusy(db)) {
    sqlite3ErrorWithMsg(db,SQLITE_BUSY,
        "unable to close due to unfinalized statements or unfinished backups");
    return SQLITE_BUSY;
  }

  while (db->pDbData) {
    CDbClientData *p = db->pDbData;
    db->pDbData = p->pNext;
    //assert( p->pData!=0 );
    if (p->xDestructor) {
      p->xDestructor(p->pData);
    }
    sqlite3_free(p);
  }

  // Convert the connection into a zombie and then close it.
  db->eOpenState = SQLITE_STATE_ZOMBIE;
  sqlite3LeaveMutexAndCloseZombie(db);
  return SQLITE_OK;
}

//Return the transaction state for a single databse, or the maximum
//transaction state over all attached databases if zSchema is null.
I32 sqlite3_txn_state(Csqlite3 *db, U8 *zSchema)
{
  I64 sq_t1;
  I64 iDb;
  I64 nDb;
  I64 iTxn = -1;

  if (zSchema) {
    nDb = iDb = sqlite3FindDbName(db,zSchema);
    if (iDb < 0) {
      nDb--;
    }
  } else {
    iDb = 0;
    nDb = db->nDb - 1;
  }
  for (; iDb <= nDb; iDb++) {
    CBtree *pBt = db->aDb[iDb].pBt;
    I64 x;
    if (pBt != 0) {
      sq_t1 = sqlite3BtreeTxnState(pBt);
    } else {
      sq_t1 = SQLITE_TXN_NONE;
    }
    x = sq_t1;
    if (x > iTxn) {
      iTxn = x;
    }
  }
  return iTxn;
}

//Two variations on the public interface for closing a database
//connection. The sqlite3_close() version returns SQLITE_BUSY and
//leaves the connection open if there are unfinalized prepared
//statements or unfinished sqlite3_backups.  The sqlite3_close_v2()
//version forces the connection to become a zombie if there are
//unclosed resources, and arranges for deallocation when the last
//prepare statement or sqlite3_backup closes.
I32 sqi_sqlite3_close(Csqlite3 *db)
{
  return sqlite3Close(db,0);
}

I32 sqi_sqlite3_close_v2(Csqlite3 *db)
{
  return sqlite3Close(db,1);
}

//Close the mutex on database connection db.
//Furthermore, if database connection db is a zombie (meaning that there
//has been a prior call to sqlite3_close(db) or sqlite3_close_v2(db)) and
//every sqlite3_stmt has now been finalized and every sqlite3_backup has
//finished, then free all resources.
U0 sqlite3LeaveMutexAndCloseZombie(Csqlite3 *db)
{
  CHashElem *i;  //Hash table iterator
  I64 j;

  // If there are outstanding sqlite3_stmt or sqlite3_backup objects
  //or if the connection has not yet been closed by sqlite3_close_v2(),
  //then just leave the mutex and return.
  if (db->eOpenState != SQLITE_STATE_ZOMBIE || connectionIsBusy(db)) {
    return;
  }

  // If we reach this point, it means that the database connection has
  //closed all sqlite3_stmt and sqlite3_backup objects and has been
  //passed to sqlite3_close (meaning that it is a zombie).  Therefore,
  //go ahead and free all resources.

  // If a transaction is open, roll it back. This also ensures that if
  //any database schemas have been modified by an uncommitted transaction
  //they are reset. And that the required b-tree mutex is held to make
  //the pager rollback and schema reset an atomic operation.
  sqlite3RollbackAll(db,SQLITE_OK);

  // Free any outstanding Savepoint structures.
  sqlite3CloseSavepoints(db);

  // Close all database connections
  for (j = 0; j < db->nDb; j++) {
    CDb *pDb = &db->aDb[j];
    if (pDb->pBt) {
      sqlite3BtreeClose(pDb->pBt);
      pDb->pBt = 0;
      if (j != 1) {
        pDb->pSchema = 0;
      }
    }
  }
  // Clear the TEMP schema separately and last
  if (db->aDb[1].pSchema) {
    sqlite3SchemaClear(db->aDb[1].pSchema);
    //assert( db->aDb[1].pSchema->trigHash.count==0 );
  }

  // Free up the array of auxiliary databases
  sqlite3CollapseDatabaseArray(db);
  //assert( db->nDb<=2 );
  //assert( db->aDb==db->aDbStatic );

  // Tell the code in notify.c that the connection no longer holds any
  //locks and does not require any further unlock-notify callbacks.

  for (i = db->aFunc.first; i; i = i->next) {
    CFuncDef *pNext;
    CFuncDef *p;
    p = i->data;
    do {
      functionDestroy(db,p);
      pNext = p->pNext;
      sqlite3DbFree(db,p);
      p = pNext;
    } while (p);
  }
  sqlite3HashClear(&db->aFunc);
  for (i = db->aCollSeq.first; i; i = i->next) {
    CCollSeq *pColl = i->data(CCollSeq *);
    // Invoke any destructors registered for collation sequence user data.
    for (j = 0; j < 3; j++) {
      if (pColl[j].xDel) {
        pColl[j].xDel(pColl[j].pUser);
      }
    }
    sqlite3DbFree(db,pColl);
  }
  sqlite3HashClear(&db->aCollSeq);

  sqlite3Error(db,SQLITE_OK);  //Deallocates any cached error strings.
  sqlite3ValueFree(db->pErr);

  db->eOpenState = SQLITE_STATE_ERROR;

  // The temp-database schema is allocated differently from the other schema
  //objects (using sqliteMalloc() directly, instead of sqlite3BtreeSchema()).
  //So it needs to be freed here. Todo: Why not roll the temp schema into
  //the same sqliteMalloc() as the one that allocates the database
  //structure?
  sqlite3DbFree(db,db->aDb[1].pSchema);
  if (db->xAutovacDestr) {
    db->xAutovacDestr(db->pAutovacPagesArg);
  }
  db->eOpenState = SQLITE_STATE_CLOSED;
  //assert( sqlite3LookasideUsed(db,0)==0 );
  if (db->lookaside.bMalloced) {
    sqlite3_free(db->lookaside.pStart);
  }
  sqlite3_free(db);
}

//Rollback all database files.  If tripCode is not SQLITE_OK, then
//any write cursors are invalidated ("tripped" - as in "tripping a circuit
//breaker") and made to return tripCode if there are any further
//attempts to use that cursor.  Read cursors remain open and valid
//but are "saved" in case the table pages are moved around.
U0 sqlite3RollbackAll(Csqlite3 *db, I32 tripCode)
{
  I64 sq_t1;
  I64 i;
  I64 inTrans = 0;
  I64 schemaChange;
  //assert( sqlite3_mutex_held(db->mutex) );
  sqlite3BeginBenignMalloc();

  // Obtain all b-tree mutexes before making any calls to BtreeRollback().
  //This is important in case the transaction being rolled back has
  //modified the database schema. If the b-tree mutexes are not taken
  //here, then another shared-cache connection might sneak in between
  //the database rollback and schema reset, which can cause false
  //corruption reports in some cases.
  if ((db->mDbFlags & DBFLAG_SchemaChange) != 0 && db->init.busy == 0) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  schemaChange = sq_t1;

  for (i = 0; i < db->nDb; i++) {
    CBtree *p = db->aDb[i].pBt;
    if (p) {
      if (sqlite3BtreeTxnState(p) == SQLITE_TXN_WRITE) {
        inTrans = 1;
      }
      sqlite3BtreeRollback(p,tripCode,!schemaChange);
    }
  }
  sqlite3EndBenignMalloc();

  if (schemaChange) {
    sqlite3ExpirePreparedStatements(db,0);
    sqlite3ResetAllSchemasOfConnection(db);
  }

  // Any deferred constraint violations have now been resolved.
  db->nDeferredCons = 0;
  db->nDeferredImmCons = 0;
  db->flags &= ~(SQLITE_DeferFKs | SQLITE_CorruptRdOnly);

  // If one has been configured, invoke the rollback-hook callback
  if (db->xRollbackCallback && (inTrans || !db->autoCommit)) {
    db->xRollbackCallback(db->pRollbackArg);
  }
}

//Return a static string that describes the kind of error specified in the
//argument.
U8 *sqlite3ErrStr(I32 rc)
{
  U8 *zErr = "unknown error";
  switch (rc) {
    case SQLITE_ABORT_ROLLBACK:
    {
      zErr = "abort due to ROLLBACK";
      break;
    }
    case SQLITE_ROW:
    {
      zErr = "another row available";
      break;
    }
    case SQLITE_DONE:
    {
      zErr = "no more rows available";
      break;
    }
    default:
    {
      rc &= 0xff;
      if (rc >= 0 && rc < 29*sizeof(U8 *)/sizeof(U8 *) && sqlite3ErrStr_aMsg[rc] != 0) {
        zErr = sqlite3ErrStr_aMsg[rc];
      }
      break;
    }
  }
  return zErr;
}

//This routine implements a busy callback that sleeps and tries
//again until a timeout value is reached.  The timeout value is
//an integer number of milliseconds passed in as the first
//argument.
//Return non-zero to retry the lock.  Return zero to stop trying
//and cause SQLite to return SQLITE_BUSY.
I32 sqliteDefaultBusyCallback(U8 *ptr, I32 count)
{
  // This case is for systems that have support for sleeping for fractions of
  //a second.  Examples:  All windows systems, unix systems with nanosleep()
  Csqlite3 *db = ptr(Csqlite3 *);
  I64 tmout = db->busyTimeout;
  I64 delay;
  I64 prior;

  //assert( count>=0 );
  if (count < NDELAY) {
    delay = sqliteDefaultBusyCallback_delays[count];
    prior = sqliteDefaultBusyCallback_totals[count];
  } else {
    delay = sqliteDefaultBusyCallback_delays[NDELAY - 1];
    prior = sqliteDefaultBusyCallback_totals[NDELAY - 1] + delay*(count - (NDELAY - 1));
  }
  if (prior + delay > tmout) {
    delay = tmout - prior;
    if (delay <= 0) {
      return 0;
    }
  }
  sqlite3OsSleep(db->pVfs,delay*1000);
  return 1;

}

//Invoke the given busy handler.
//This routine is called when an operation failed to acquire a
//lock on VFS file pFile.
//If this routine returns non-zero, the lock is retried.  If it
//returns 0, the operation aborts with an SQLITE_BUSY error.
I32 sqlite3InvokeBusyHandler(CBusyHandler *p)
{
  I64 rc;
  if (p->xBusyHandler == 0 || p->nBusy < 0) {
    return 0;
  }
  rc = p->xBusyHandler(p->pBusyArg,p->nBusy);
  if (rc == 0) {
    p->nBusy = -1;
  } else {
    p->nBusy++;
  }
  return rc;
}

//This routine sets the busy callback for an Sqlite database to the
//given callback function with the given argument.
I32 sqlite3_busy_handler(Csqlite3 *db, I32 (*xBusy)(U8 *p0,I32 p1), U8 *pArg)
{
  db->busyHandler.xBusyHandler = xBusy;
  db->busyHandler.pBusyArg = pArg;
  db->busyHandler.nBusy = 0;
  db->busyTimeout = 0;

  return SQLITE_OK;
}

//This routine installs a default busy handler that waits for the
//specified number of milliseconds before returning 0.
I32 sqlite3_busy_timeout(Csqlite3 *db, I32 ms)
{
  if (ms > 0) {
    sqlite3_busy_handler(db,&sqliteDefaultBusyCallback,db(U8 *));
    db->busyTimeout = ms;

  } else {
    sqlite3_busy_handler(db,0,0);
  }
  return SQLITE_OK;
}

//Set the setlk timeout value.
I32 sqlite3_setlk_timeout(Csqlite3 *db, I32 ms, I32 flags)
{
  if (ms < -1) {
    return SQLITE_RANGE;
  }

  no_warn db,flags;
  return SQLITE_OK;
}

//Cause any pending operation to stop at its earliest opportunity.
U0 sqlite3_interrupt(Csqlite3 *db)
{
  db->u1.isInterrupted = 1;
}

//Return true or false depending on whether or not an interrupt is
//pending on connection db.
I32 sqlite3_is_interrupted(Csqlite3 *db)
{
  return db->u1.isInterrupted != 0;
}

//This function is exactly the same as sqlite3_create_function(), except
//that it is designed to be called by internal code. The difference is
//that if a malloc() fails in sqlite3_create_function(), an error code
//is returned and the mallocFailed flag cleared.
I32 sqlite3CreateFunc(Csqlite3 *db, U8 *zFunctionName, I32 nArg, I32 enc, U8 *pUserData,
    U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1,
        CMem **p2), U0 (*xFinal)(Csqlite3_context *p0), U0 (*xValue)(Csqlite3_context *p0),
            U0 (*xInverse)(Csqlite3_context *p0,I32 p1,CMem **p2), CFuncDestructor *pDestructor)
{
  CFuncDef *p;
  I64 extraFlags;

  //assert( sqlite3_mutex_held(db->mutex) );
  //assert( xValue==0 || xSFunc==0 );
  if (zFunctionName == 0 || (xSFunc != 0 && xFinal != 0) || (xFinal == 0) != (xStep == 0) ||
      (xValue == 0) != (xInverse == 0) || (nArg < -1 || nArg > SQLITE_MAX_FUNCTION_ARG) ||
          255 < sqlite3Strlen30(zFunctionName)) {
    return sqlite3MisuseError(194621);
  }

  //assert( SQLITE_FUNC_CONSTANT==SQLITE_DETERMINISTIC );
  //assert( SQLITE_FUNC_DIRECT==SQLITE_DIRECTONLY );
  extraFlags = enc & (SQLITE_DETERMINISTIC | SQLITE_DIRECTONLY | SQLITE_SUBTYPE | SQLITE_INNOCUOUS | SQLITE_RESULT_SUBTYPE | SQLITE_SELFORDER1);
  enc &= SQLITE_FUNC_ENCMASK | SQLITE_ANY;

  // The SQLITE_INNOCUOUS flag is the same bit as SQLITE_FUNC_UNSAFE.  But
  //the meaning is inverted.  So flip the bit.
  //assert( SQLITE_FUNC_UNSAFE==SQLITE_INNOCUOUS );
  extraFlags ^= SQLITE_FUNC_UNSAFE;  //tag-20230109-1

  enc = SQLITE_UTF8;

  // Check if an existing function is being overridden or deleted. If so,
  //and there are active VMs, then return SQLITE_BUSY. If a function
  //is being overridden/deleted but there are no active VMs, allow the
  //operation to continue but invalidate all precompiled statements.
  p = sqlite3FindFunction(db,zFunctionName,nArg,enc & 0xFF,0);
  if (p && (p->funcFlags & SQLITE_FUNC_ENCMASK) == (enc & 0xFFFFFFFF) && p->nArg == nArg) {
    if (db->nVdbeActive) {
      sqlite3ErrorWithMsg(db,SQLITE_BUSY,
          "unable to delete/modify user-function due to active statements");
      //assert( !db->mallocFailed || db->nVdbeExec>0 );
      return SQLITE_BUSY;
    } else {
      sqlite3ExpirePreparedStatements(db,0);
    }
  } else if (xSFunc == 0 && xFinal == 0) {
    // Trying to delete a function that does not exist.  This is a no-op.
    //https://sqlite.org/forum/forumpost/726219164b
    return SQLITE_OK;
  }

  p = sqlite3FindFunction(db,zFunctionName,nArg,enc & 0xFF,1);
  //assert(p || db->mallocFailed);
  if (!p) {
    return SQLITE_NOMEM_BKPT;
  }

  // If an older version of the function with a configured destructor is
  //being replaced invoke the destructor function here.
  functionDestroy(db,p);

  if (pDestructor) {
    pDestructor->nRef++;
  }
  p->u.pDestructor = pDestructor;
  p->funcFlags = (p->funcFlags & SQLITE_FUNC_ENCMASK) | (extraFlags & 0xFFFFFFFF);
  if (xSFunc) {
    p->xSFunc = xSFunc;
  } else {
    p->xSFunc = xStep;
  }
  p->xFinalize = xFinal;
  p->xValue = xValue;
  p->xInverse = xInverse;
  p->pUserData = pUserData;
  p->nArg = nArg & 0xFFFF;
  return SQLITE_OK;
}

//Worker function used by utf-8 APIs that create new functions:
//   sqlite3_create_function()
//   sqlite3_create_function_v2()
//   sqlite3_create_window_function()
I32 createFunctionApi(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p,
    U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1,
        CMem **p2), U0 (*xFinal)(Csqlite3_context *p0), U0 (*xValue)(Csqlite3_context *p0),
            U0 (*xInverse)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xDestroy)(U8 *p0))
{
  I64 rc = SQLITE_ERROR;
  CFuncDestructor *pArg = 0;

  if (xDestroy) {
    pArg = sqlite3Malloc(sizeof(CFuncDestructor))(CFuncDestructor *);
    if (!pArg) {
      sqlite3OomFault(db);
      xDestroy(p);
      goto out;
    }
    pArg->nRef = 0;
    pArg->xDestroy = xDestroy;
    pArg->pUserData = p;
  }
  rc = sqlite3CreateFunc(db,zFunc,nArg,enc,p,xSFunc,xStep,xFinal,xValue,xInverse,pArg);
  if (pArg && pArg->nRef == 0) {
    //assert( rc!=SQLITE_OK || (xStep==0 && xFinal==0) );
    xDestroy(p);
    sqlite3_free(pArg);
  }

out:
  rc = sqlite3ApiExit(db,rc);
  return rc;
}

//Create new user functions.
I32 sqlite3_create_function(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p,
    U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1,
        CMem **p2), U0 (*xFinal)(Csqlite3_context *p0))
{
  return createFunctionApi(db,zFunc,nArg,enc,p,xSFunc,xStep,xFinal,0,0,0);
}

I32 sqlite3_create_function_v2(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p,
    U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1,
        CMem **p2), U0 (*xFinal)(Csqlite3_context *p0), U0 (*xDestroy)(U8 *p0))
{
  return createFunctionApi(db,zFunc,nArg,enc,p,xSFunc,xStep,xFinal,0,0,xDestroy);
}

I32 sqlite3_create_window_function(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p,
    U0 (*xStep)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xFinal)(Csqlite3_context *p0),
        U0 (*xValue)(Csqlite3_context *p0), U0 (*xInverse)(Csqlite3_context *p0,I32 p1,CMem **p2),
            U0 (*xDestroy)(U8 *p0))
{
  return createFunctionApi(db,zFunc,nArg,enc,p,0,xStep,xFinal,xValue,xInverse,xDestroy);
}

//The following is the implementation of an SQL function that always
//fails with an error message stating that the function is used in the
//wrong context.  The sqlite3_overload_function() API might construct
//SQL function that use this routine so that the functions will exist
//for name resolution but are actually overloaded by the xFindFunction
//method of virtual tables.
U0 sqlite3InvalidFunction(Csqlite3_context *context, I32 NotUsed, CMem **NotUsed2)
{
  U8 *zName = sqlite3_user_data(context);
  U8 *zErr;
  zErr = sqlite3_mprintf("unable to use function %s in the requested context",zName);
  sqlite3_result_error(context,zErr,-1);
  sqlite3_free(zErr);
  no_warn NotUsed,NotUsed2;
}

//Declare that a function has been overloaded by a virtual table.
//If the function already exists as a regular global function, then
//this routine is a no-op.  If the function does not exist, then create
//a new one that always throws a run-time error.
//When virtual tables intend to provide an overloaded function, they
//should call this routine to make sure the global function exists.
//A global function must exist in order for name resolution to work
//properly.
I32 sqlite3_overload_function(Csqlite3 *db, U8 *zName, I32 nArg)
{
  I64 rc;
  U8 *zCopy;

  rc = sqlite3FindFunction(db,zName,nArg,SQLITE_UTF8,0) != 0;
  if (rc) {
    return SQLITE_OK;
  }
  zCopy = sqlite3_mprintf("%s",zName);
  if (zCopy == 0) {
    return SQLITE_NOMEM;
  }
  return sqlite3_create_function_v2(db,zName,nArg,SQLITE_UTF8,zCopy,&sqlite3InvalidFunction,0,0,
      &sqlite3_free);
}

//Register a function to be invoked when a transaction commits.
//If the invoked function returns non-zero, then the commit becomes a
//rollback.
U8 *sqlite3_commit_hook(Csqlite3 *db, I32 (*xCallback)(U8 *p0), U8 *pArg)
{
  U8 *pOld;

  pOld = db->pCommitArg;
  db->xCommitCallback = xCallback;
  db->pCommitArg = pArg;
  return pOld;
}

//Register a callback to be invoked each time a row is updated,
//inserted or deleted using this database connection.
U8 *sqlite3_update_hook(Csqlite3 *db, U0 (*xCallback)(U8 *p0,I32 p1,U8 *p2,U8 *p3,I64 p4), U8 *pArg)
{
  U8 *pRet;

  pRet = db->pUpdateArg;
  db->xUpdateCallback = xCallback;
  db->pUpdateArg = pArg;
  return pRet;
}

//Register a callback to be invoked each time a transaction is rolled
//back by this database connection.
U8 *sqlite3_rollback_hook(Csqlite3 *db, U0 (*xCallback)(U8 *p0), U8 *pArg)
{
  U8 *pRet;

  pRet = db->pRollbackArg;
  db->xRollbackCallback = xCallback;
  db->pRollbackArg = pArg;
  return pRet;
}

//Register a function to be invoked prior to each autovacuum that
//determines the number of pages to vacuum.
I32 sqlite3_autovacuum_pages(Csqlite3 *db, U32 (*xCallback)(U8 *p0,U8 *p1,U32 p2,U32 p3,U32 p4),
    U8 *pArg, U0 (*xDestructor)(U8 *p0))
{
  if (db->xAutovacDestr) {
    db->xAutovacDestr(db->pAutovacPagesArg);
  }
  db->xAutovacPages = xCallback;
  db->pAutovacPagesArg = pArg;
  db->xAutovacDestr = xDestructor;
  return SQLITE_OK;
}

//Configure an sqlite3_wal_hook() callback to automatically checkpoint
//a database after committing a transaction if there are nFrame or
//more frames in the log file. Passing zero or a negative value as the
//nFrame parameter disables automatic checkpoints entirely.
//The callback registered by this function replaces any existing callback
//registered using sqlite3_wal_hook(). Likewise, registering a callback
//using sqlite3_wal_hook() disables the automatic checkpoint mechanism
//configured by this function.
I32 sqlite3_wal_autocheckpoint(Csqlite3 *db, I32 nFrame)
{
  no_warn db,nFrame;
  return SQLITE_OK;
}

//Register a callback to be invoked each time a transaction is written
//into the write-ahead-log by this database connection.
U8 *sqlite3_wal_hook(Csqlite3 *db, I32 (*xCallback)(U8 *p0,Csqlite3 *p1,U8 *p2,I32 p3), U8 *pArg)
{
  no_warn db,xCallback,pArg;
  return 0;
}

//Checkpoint database zDb.
I32 sqlite3_wal_checkpoint_v2(Csqlite3 *db, U8 *zDb, I32 eMode, I32 *pnLog, I32 *pnCkpt)
{
  return SQLITE_OK;

  no_warn db,zDb,eMode,pnLog,pnCkpt;
}

//Checkpoint database zDb. If zDb is NULL, or if the buffer zDb points
//to contains a zero-length string, all attached databases are
//checkpointed.
I32 sqlite3_wal_checkpoint(Csqlite3 *db, U8 *zDb)
{
  // EVIDENCE-OF: R-41613-20553 The sqlite3_wal_checkpoint(D,X) is equivalent to
  //sqlite3_wal_checkpoint_v2(D,X,SQLITE_CHECKPOINT_PASSIVE,0,0).
  return sqlite3_wal_checkpoint_v2(db,zDb,SQLITE_CHECKPOINT_PASSIVE,0,0);
}

//This function returns true if main-memory should be used instead of
//a temporary file for transient pager files and statement journals.
//The value returned depends on the value of db->temp_store (runtime
//parameter) and the compile time value of SQLITE_TEMP_STORE. The
//following table describes the relationship between these two values
//and this functions return value.
//  SQLITE_TEMP_STORE     db->temp_store     Location of temporary database
//  -----------------     --------------     ------------------------------
//  0                     any                file      (return 0)
//  1                     1                  file      (return 0)
//  1                     2                  memory    (return 1)
//  1                     0                  file      (return 0)
//  2                     1                  file      (return 0)
//  2                     2                  memory    (return 1)
//  2                     0                  memory    (return 1)
//  3                     any                memory    (return 1)
I32 sqlite3TempInMemory(Csqlite3 *db)
{
  return 1;

  no_warn db;
}

//Return UTF-8 encoded English language explanation of the most recent
//error.
U8 *sqlite3_errmsg(Csqlite3 *db)
{
  U8 *z;
  if (!db) {
    return sqlite3ErrStr(SQLITE_NOMEM_BKPT);
  }
  if (!sqlite3SafetyCheckSickOrOk(db)) {
    return sqlite3ErrStr(sqlite3MisuseError(195382));
  }
  if (db->mallocFailed) {
    z = sqlite3ErrStr(SQLITE_NOMEM_BKPT);
  } else {
    if (db->errCode) {
      z = sqlite3_value_text(db->pErr);
    } else {
      z = 0;
    }
    //assert( !db->mallocFailed );
    if (z == 0) {
      z = sqlite3ErrStr(db->errCode);
    }
  }
  return z;
}

//Set the error code and error message associated with the database handle.
//This routine is intended to be called by outside extensions (ex: the
//Session extension). Internal logic should invoke sqlite3Error() or
//sqlite3ErrorWithMsg() directly.
I32 sqlite3_set_errmsg(Csqlite3 *db, I32 errcode, U8 *zMsg)
{
  I64 rc = SQLITE_OK;
  if (!sqlite3SafetyCheckOk(db)) {
    return sqlite3MisuseError(195409);
  }
  if (zMsg) {
    sqlite3ErrorWithMsg(db,errcode,"%s",zMsg);
  } else {
    sqlite3Error(db,errcode);
  }
  rc = sqlite3ApiExit(db,rc);
  return rc;
}

//Return the byte offset of the most recent error
I32 sqlite3_error_offset(Csqlite3 *db)
{
  I64 iOffset = -1;
  if (db && sqlite3SafetyCheckSickOrOk(db)) {
    if (db->errCode) {
      iOffset = db->errByteOffset;
    }
  }
  return iOffset;
}

//Return the most recent error code generated by an SQLite routine. If NULL is
//passed to this function, we assume a malloc() failed during sqlite3_open().
I32 sqlite3_errcode(Csqlite3 *db)
{
  I64 iRet;
  if (!db) {
    return SQLITE_NOMEM_BKPT;
  }
  if (!sqlite3SafetyCheckSickOrOk(db)) {
    return sqlite3MisuseError(195488);
  }
  if (db->mallocFailed) {
    iRet = SQLITE_NOMEM_BKPT;
  } else {
    iRet = db->errCode & db->errMask;
  }
  return iRet;
}

I32 sqlite3_extended_errcode(Csqlite3 *db)
{
  I64 iRet;
  if (!db) {
    return SQLITE_NOMEM_BKPT;
  }
  if (!sqlite3SafetyCheckSickOrOk(db)) {
    return sqlite3MisuseError(195503);
  }
  if (db->mallocFailed) {
    iRet = SQLITE_NOMEM_BKPT;
  } else {
    iRet = db->errCode;
  }
  return iRet;
}

I32 sqlite3_system_errno(Csqlite3 *db)
{
  I64 iRet = 0;
  if (db) {
    iRet = db->iSysErrno;
  }
  return iRet;
}

//Return a string that describes the kind of error specified in the
//argument.  For now, this simply calls the internal sqlite3ErrStr()
//function.
U8 *sqlite3_errstr(I32 rc)
{
  return sqlite3ErrStr(rc);
}

//Create a new collating function for database "db".  The name is zName
//and the encoding is enc.
I32 createCollation(Csqlite3 *db, U8 *zName, U8 enc, U8 *pCtx, I32 (*xCompare)(U8 *p0,I32 p1,U8 *p2,
    I32 p3,U8 *p4), U0 (*xDel)(U8 *p0))
{
  CCollSeq *pColl;
  I64 enc2;

  //assert( sqlite3_mutex_held(db->mutex) );

  // If SQLITE_UTF16 is specified as the encoding type, transform this
  //to one of SQLITE_UTF16LE or SQLITE_UTF16BE using the
  //SQLITE_UTF16NATIVE macro. SQLITE_UTF16 is not used internally.
  enc2 = enc;
  if (enc2 == SQLITE_UTF16 || enc2 == SQLITE_UTF16_ALIGNED) {
    enc2 = SQLITE_UTF16NATIVE;
  }
  if (enc2 < SQLITE_UTF8 || enc2 > SQLITE_UTF16BE) {
    return sqlite3MisuseError(195561);
  }

  // Check if this call is removing or replacing an existing collation
  //sequence. If so, and there are active VMs, return busy. If there
  //are no active VMs, invalidate any pre-compiled statements.
  pColl = sqlite3FindCollSeq(db,enc2 & 0xFF,zName,0);
  if (pColl && pColl->xCmp) {
    if (db->nVdbeActive) {
      sqlite3ErrorWithMsg(db,SQLITE_BUSY,
          "unable to delete/modify collation sequence due to active statements");
      return SQLITE_BUSY;
    }
    sqlite3ExpirePreparedStatements(db,0);

    // If collation sequence pColl was created directly by a call to
    //sqlite3_create_collation, and not generated by synthCollSeq(),
    //then any copies made by synthCollSeq() need to be invalidated.
    //Also, collation destructor - CollSeq.xDel() - function may need
    //to be called.
    if ((pColl->enc & -9) == enc2) {
      CCollSeq *aColl = sqlite3HashFind(&db->aCollSeq,zName);
      I64 j;
      for (j = 0; j < 3; j++) {
        CCollSeq *p = &aColl[j];
        if (p->enc == pColl->enc) {
          if (p->xDel) {
            p->xDel(p->pUser);
          }
          p->xCmp = 0;
        }
      }
    }
  }

  pColl = sqlite3FindCollSeq(db,enc2 & 0xFF,zName,1);
  if (pColl == 0) {
    return SQLITE_NOMEM_BKPT;
  }
  pColl->xCmp = xCompare;
  pColl->pUser = pCtx;
  pColl->xDel = xDel;
  pColl->enc = (enc2 | (enc & SQLITE_UTF16_ALIGNED)) & 0xFF;
  sqlite3Error(db,SQLITE_OK);
  return SQLITE_OK;
}

//Change the value of a limit.  Report the old value.
//If an invalid limit index is supplied, report -1.
//Make no changes but still report the old value if the
//new limit is negative.
//A new lower limit does not shrink existing constructs.
//It merely prevents new constructs that exceed the limit
//from forming.
I32 sqlite3_limit(Csqlite3 *db, I32 limitId, I32 newLimit)
{
  I64 oldLimit;

  // EVIDENCE-OF: R-30189-54097 For each limit category SQLITE_LIMIT_NAME
  //there is a hard upper bound set at compile-time by a C preprocessor
  //macro called SQLITE_MAX_NAME. (The "_LIMIT_" in the name is changed to
  //"_MAX_".)
  //assert( aHardLimit[SQLITE_LIMIT_LENGTH]==SQLITE_MAX_LENGTH );
  //assert( aHardLimit[SQLITE_LIMIT_SQL_LENGTH]==SQLITE_MAX_SQL_LENGTH );
  //assert( aHardLimit[SQLITE_LIMIT_COLUMN]==SQLITE_MAX_COLUMN );
  //assert( aHardLimit[SQLITE_LIMIT_EXPR_DEPTH]==SQLITE_MAX_EXPR_DEPTH );
  //assert( aHardLimit[SQLITE_LIMIT_PARSER_DEPTH]==SQLITE_MAX_PARSER_DEPTH );
  //assert( aHardLimit[SQLITE_LIMIT_COMPOUND_SELECT]==SQLITE_MAX_COMPOUND_SELECT);
  //assert( aHardLimit[SQLITE_LIMIT_VDBE_OP]==SQLITE_MAX_VDBE_OP );
  //assert( aHardLimit[SQLITE_LIMIT_FUNCTION_ARG]==SQLITE_MAX_FUNCTION_ARG );
  //assert( aHardLimit[SQLITE_LIMIT_ATTACHED]==SQLITE_MAX_ATTACHED );
  //assert( aHardLimit[SQLITE_LIMIT_LIKE_PATTERN_LENGTH]==
  //                                               SQLITE_MAX_LIKE_PATTERN_LENGTH );
  //assert( aHardLimit[SQLITE_LIMIT_VARIABLE_NUMBER]==SQLITE_MAX_VARIABLE_NUMBER);
  //assert( aHardLimit[SQLITE_LIMIT_TRIGGER_DEPTH]==SQLITE_MAX_TRIGGER_DEPTH );
  //assert( aHardLimit[SQLITE_LIMIT_WORKER_THREADS]==SQLITE_MAX_WORKER_THREADS );
  //assert( aHardLimit[SQLITE_LIMIT_SCHEMA]==SQLITE_MAX_SCHEMA );
  //assert( aHardLimit[SQLITE_LIMIT_TRIGGER_STEPS]==SQLITE_MAX_TRIGGER_STEPS );
  //assert( aHardLimit[SQLITE_LIMIT_CTES]==SQLITE_MAX_CTES );
  //assert( SQLITE_LIMIT_CTES==(SQLITE_N_LIMIT-1) );

  if (limitId < 0 || limitId >= SQLITE_N_LIMIT) {
    return -1;
  }
  oldLimit = db->aLimit[limitId];
  if (newLimit >= 0) {
    // IMP: R-52476-28732
    if (newLimit > aHardLimit[limitId]) {
      newLimit = aHardLimit[limitId];  //IMP: R-51463-25634
    } else if (newLimit < SQLITE_MIN_LENGTH && limitId == SQLITE_LIMIT_LENGTH) {
      newLimit = SQLITE_MIN_LENGTH;
    }
    db->aLimit[limitId] = newLimit;
  }
  return oldLimit;  //IMP: R-53341-35419
}

//This function is used to parse both URIs and non-URI filenames passed by the
//user to API functions sqlite3_open() or sqlite3_open_v2(), and for database
//URIs specified as part of ATTACH statements.
//The first argument to this function is the name of the VFS to use (or
//a NULL to signify the default VFS) if the URI does not contain a "vfs=xxx"
//query parameter. The second argument contains the URI (or non-URI filename)
//itself. When this function is called the *pFlags variable should contain
//the default flags to open the database handle with. The value stored in
//*pFlags may be updated before returning if the URI filename contains
//"cache=xxx" or "mode=xxx" query parameters.
//If successful, SQLITE_OK is returned. In this case *ppVfs is set to point to
//the VFS that should be used to open the database file. *pzFile is set to
//point to a buffer containing the name of the file to open.  The value
//stored in *pzFile is a database name acceptable to sqlite3_uri_parameter()
//and is in the same format as names created using sqlite3_create_filename().
//The caller must invoke sqlite3_free_filename() (not sqlite3_free()!) on
//the value returned in *pzFile to avoid a memory leak.
//If an error occurs, then an SQLite error code is returned and *pzErrMsg
//may be set to point to a buffer containing an English language error
//message. It is the responsibility of the caller to eventually release
//this buffer by calling sqlite3_free().
I32 sqlite3ParseUri(U8 *zDefaultVfs, U8 *zUri, U32 *pFlags, Csqlite3_vfs **ppVfs, U8 **pzFile,
    U8 **pzErrMsg)
{
  I64 rc = SQLITE_OK;
  U32 noreg flags = *pFlags;
  U8 *zVfs = zDefaultVfs;
  U8 *zFile;
  I64 c;
  I64 nUri = SqStrLen(zUri);

  //assert( *pzErrMsg==0 );

  if (((flags & SQLITE_OPEN_URI) || sqlite3Config.bOpenUri) && nUri >= 5 && SqMemCmp(zUri,"file:",
      5) == 0) {
    // IMP: R-57884-37496
    U8 *zOpt;
    I64 eState;  //Parser state when parsing URI
    I64 iIn;  //Input character index
    I64 iOut = 0;  //Output character index
    U64 nByte = nUri + 8;  //Bytes of space to allocate

    // Make sure the SQLITE_OPEN_URI flag is set to indicate to the VFS xOpen
    //method that there may be extra parameters following the file-name.
    flags |= SQLITE_OPEN_URI;

    for (iIn = 0; iIn < nUri; iIn++) {
      nByte += zUri[iIn] == '&';
    }
    zFile = sqlite3_malloc64(nByte);
    if (!zFile) {
      return SQLITE_NOMEM_BKPT;
    }

    MemSet(zFile,0,4);  //4-byte of 0x00 is the start of DB name marker
    zFile += 4;

    iIn = 5;

    // Discard the scheme and authority segments of the URI.
    if (zUri[5] == '/' && zUri[6] == '/') {
      iIn = 7;
      while (zUri[iIn] && zUri[iIn] != '/') {
        iIn++;
      }
      if (iIn != 7 && (iIn != 16 || SqMemCmp("localhost",&zUri[7],9))) {
        *pzErrMsg = sqlite3_mprintf("invalid uri authority: %.*s",SqI32(iIn - 7),&zUri[7]);
        rc = SQLITE_ERROR;
        goto parse_uri_out;
      }
    }

    // Copy the filename and any query parameters into the zFile buffer.
    //Decode %HH escape codes along the way.

    //Within this loop, variable eState may be set to 0, 1 or 2, depending
    //on the parsing context. As follows:

    //  0: Parsing file-name.
    //  1: Parsing name section of a name=value query parameter.
    //  2: Parsing value section of a name=value query parameter.
    eState = 0;
    while ((c = zUri[iIn]) != 0 && c != '#') {
      iIn++;
      if (c == '%' && (sqlite3CtypeMap[zUri[iIn]] & 8) && (sqlite3CtypeMap[zUri[iIn + 1]] & 8)) {
        I64 octet = sqlite3HexToInt(zUri[iIn++]) << 4;
        octet += sqlite3HexToInt(zUri[iIn++]);

        //assert( octet>=0 && octet<256 );
        if (octet == 0) {
          // This branch is taken when "%00" appears within the URI. In this
          //case we ignore all text in the remainder of the path, name or
          //value currently being parsed. So ignore the current character
          //and skip to the next "?", "=" or "&", as appropriate.
          while ((c = zUri[iIn]) != 0 && c != '#' && (eState != 0 || c != '?') && (eState != 1 ||
              (c != '=' && c != '&')) && (eState != 2 || c != '&')) {
            iIn++;
          }
          continue;

        }
        c = octet & 0xFF;
      } else if (eState == 1 && (c == '&' || c == '=')) {
        if (zFile[iOut - 1] == 0) {
          // An empty option name. Ignore this option altogether.
          while (zUri[iIn] && zUri[iIn] != '#' && zUri[iIn - 1] != '&') {
            iIn++;
          }
          continue;
        }
        if (c == '&') {
          zFile[iOut++] = '\0';
        } else {
          eState = 2;
        }
        c = 0;
      } else if ((eState == 0 && c == '?') || (eState == 2 && c == '&')) {
        c = 0;
        eState = 1;
      }
      zFile[iOut++] = c;
    }
    if (eState == 1) {
      zFile[iOut++] = '\0';
    }
    MemSet(zFile + iOut,0,4);  //end-of-options + empty journal filenames

    // Check if there were any options specified that should be interpreted
    //here. Options that are interpreted here include "vfs" and those that
    //correspond to flags that may be passed to the sqlite3_open_v2()
    //method.
    zOpt = &zFile[SqStrLen(zFile) + 1];
    while (zOpt[0]) {
      I64 nOpt = SqStrLen(zOpt);
      U8 *zVal = &zOpt[nOpt + 1];
      I64 nVal = SqStrLen(zVal);

      if (nOpt == 3 && SqMemCmp("vfs",zOpt,3) == 0) {
        zVfs = zVal;
      } else {
        COpenMode *aMode = 0;
        U8 *zModeType = 0;
        I64 mask = 0;
        I64 limit = 0;

        if (nOpt == 5 && SqMemCmp("cache",zOpt,5) == 0) {
          mask = SQLITE_OPEN_SHAREDCACHE | SQLITE_OPEN_PRIVATECACHE;
          aMode = sqlite3ParseUri_aCacheMode;
          limit = mask;
          zModeType = "cache";
        }
        if (nOpt == 4 && SqMemCmp("mode",zOpt,4) == 0) {
          mask = SQLITE_OPEN_READONLY | SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_MEMORY;
          aMode = sqlite3ParseUri_aOpenMode;
          limit = SqI32(mask & 0xFFFFFFFF & flags);
          zModeType = "access";
        }

        if (aMode) {
          I64 i;
          I64 mode = 0;
          for (i = 0; aMode[i].z; i++) {
            U8 *z = aMode[i].z;
            if (nVal == SqI64(SqStrLen(z)) && 0 == SqMemCmp(zVal,z,nVal)) {
              mode = aMode[i].mode;
              break;
            }
          }
          if (mode == 0) {
            *pzErrMsg = sqlite3_mprintf("no such %s mode: %s",zModeType,zVal);
            rc = SQLITE_ERROR;
            goto parse_uri_out;
          }
          if ((mode & -129) > limit) {
            *pzErrMsg = sqlite3_mprintf("%s mode not allowed: %s",zModeType,zVal);
            rc = SQLITE_PERM;
            goto parse_uri_out;
          }
          flags = (flags & (~mask & 0xFFFFFFFF)) | (mode & 0xFFFFFFFF);
        }
      }

      zOpt = &zVal[nVal + 1];
    }

  } else {
    zFile = sqlite3_malloc64(nUri + 8);
    if (!zFile) {
      return SQLITE_NOMEM_BKPT;
    }
    MemSet(zFile,0,4);
    zFile += 4;
    if (nUri) {
      MemCpy(zFile,zUri,nUri);
    }
    MemSet(zFile + nUri,0,4);
    flags &= -65;
  }

  *ppVfs = sqlite3_vfs_find(zVfs);
  if (*ppVfs == 0) {
    *pzErrMsg = sqlite3_mprintf("no such vfs: %s",zVfs);
    rc = SQLITE_ERROR;
  }
parse_uri_out:
  if (rc != SQLITE_OK) {
    sqlite3_free_filename(zFile);
    zFile = 0;
  }
  *pFlags = flags;
  *pzFile = zFile;
  return rc;
}

//This routine does the core work of extracting URI parameters from a
//database filename for the sqlite3_uri_parameter() interface.
U8 *uriParameter(U8 *zFilename, U8 *zParam)
{
  zFilename += sqlite3Strlen30(zFilename) + 1;
  while (zFilename != 0 && zFilename[0]) {
    I64 x = SqStrCmp(zFilename,zParam);
    zFilename += sqlite3Strlen30(zFilename) + 1;
    if (x == 0) {
      return zFilename;
    }
    zFilename += sqlite3Strlen30(zFilename) + 1;
  }
  return 0;
}

//This routine does the work of opening a database on behalf of
//sqlite3_open() and sqlite3_open16(). The database filename "zFilename"
//is UTF-8 encoded.
I32 openDatabase(U8 *zFilename, Csqlite3 **ppDb, U32 noreg flags, U8 *zVfs)
{
  I64 sq_t1;
  U8 *sq_t2;
  I32 (*sq_t3)(Csqlite3 *p0);
  Csqlite3 *db;  //Store allocated handle here
  I64 rc;  //Return code
  I64 isThreadsafe;  //True for threadsafe connections
  U8 *zOpen = 0;  //Filename argument to pass to BtreeOpen()
  U8 *zErrMsg = 0;  //Error message from sqlite3ParseUri()
  I64 i;  //Loop counter

  *ppDb = 0;

  if (sqlite3Config.bCoreMutex == 0) {
    isThreadsafe = 0;
  } else if (flags & SQLITE_OPEN_NOMUTEX) {
    isThreadsafe = 0;
  } else if (flags & SQLITE_OPEN_FULLMUTEX) {
    isThreadsafe = 1;
  } else {
    isThreadsafe = sqlite3Config.bFullMutex;
  }

  if (flags & SQLITE_OPEN_PRIVATECACHE) {
    flags &= -131073;
  } else if (sqlite3Config.sharedCacheEnabled) {
    flags |= SQLITE_OPEN_SHAREDCACHE;
  }

  // Remove harmful bits from the flags parameter

  //The SQLITE_OPEN_NOMUTEX and SQLITE_OPEN_FULLMUTEX flags were
  //dealt with in the previous code block.  Besides these, the only
  //valid input flags for sqlite3_open_v2() are SQLITE_OPEN_READONLY,
  //SQLITE_OPEN_READWRITE, SQLITE_OPEN_CREATE, SQLITE_OPEN_SHAREDCACHE,
  //SQLITE_OPEN_PRIVATECACHE, SQLITE_OPEN_EXRESCODE, and some reserved
  //bits.  Silently mask off all other flags.
  flags &= ~(SQLITE_OPEN_DELETEONCLOSE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_MAIN_DB | SQLITE_OPEN_TEMP_DB | SQLITE_OPEN_TRANSIENT_DB | SQLITE_OPEN_MAIN_JOURNAL | SQLITE_OPEN_TEMP_JOURNAL | SQLITE_OPEN_SUBJOURNAL | SQLITE_OPEN_SUPER_JOURNAL | SQLITE_OPEN_NOMUTEX | SQLITE_OPEN_FULLMUTEX | SQLITE_OPEN_WAL);

  // Allocate the sqlite data structure
  db = sqlite3MallocZero(sizeof(Csqlite3));
  if (db == 0) {
    goto opendb_out;
  }
  if (isThreadsafe) {
    db->mutex = 8;
    if (db->mutex == 0) {
      sqlite3_free(db);
      db = 0;
      goto opendb_out;
    }
    if (isThreadsafe == 0) {
    }
  }
  if ((flags & SQLITE_OPEN_EXRESCODE) != 0) {
    sq_t1 = 0xffffffff;
  } else {
    sq_t1 = 0xff;
  }
  db->errMask = sq_t1;
  db->nDb = 2;
  db->eOpenState = SQLITE_STATE_BUSY;
  db->aDb = db->aDbStatic;
  db->lookaside.bDisable = 1;
  db->lookaside.sz = 0;
  db->nFpDigit = 17;

  //assert( sizeof(db->aLimit)==sizeof(aHardLimit) );
  MemCpy(db->aLimit,aHardLimit,16*4);
  db->aLimit[SQLITE_LIMIT_WORKER_THREADS] = SQLITE_DEFAULT_WORKER_THREADS;
  db->autoCommit = 1;
  db->nextAutovac = -1;
  db->szMmap = sqlite3Config.szMmap;
  db->nextPagesize = 0;
  db->init.azInit = sqlite3StdType;  //Any array of string ptrs will do

  db->flags |= SQLITE_ShortColNames | SQLITE_EnableTrigger | SQLITE_EnableView | SQLITE_CacheSpill | SQLITE_AttachCreate | SQLITE_AttachWrite | SQLITE_Comments | SQLITE_TrustedSchema | SQLITE_DqsDML | SQLITE_DqsDDL | SQLITE_AutoIndex;

  sqlite3HashInit(&db->aCollSeq);

  // Add the default collation sequence BINARY. BINARY works for both UTF-8
  //and UTF-16, so add a version for each to avoid any unnecessary
  //conversions. The only error that can occur here is a malloc() failure.

  //EVIDENCE-OF: R-52786-44878 SQLite defines three built-in collating
  //functions:
  createCollation(db,sqlite3StrBINARY,SQLITE_UTF8,0,&sqlite3BinaryCompare,0);
  createCollation(db,sqlite3StrBINARY,SQLITE_UTF16BE,0,&sqlite3BinaryCompare,0);
  createCollation(db,sqlite3StrBINARY,SQLITE_UTF16LE,0,&sqlite3BinaryCompare,0);
  createCollation(db,"NOCASE",SQLITE_UTF8,0,&nocaseCollatingFunc,0);
  createCollation(db,"RTRIM",SQLITE_UTF8,0,&rtrimCollFunc,0);
  if (db->mallocFailed) {
    goto opendb_out;
  }

  // SQLITE_OS_UNIX && defined(SQLITE_OS_KV_OPTIONAL)

  // Parse the filename/URI argument

  //Only allow sensible combinations of bits in the flags argument.
  //Throw an error if any non-sense combination is used.  If we
  //do not block illegal combinations here, it could trigger
  //assert() statements in deeper layers.  Sensible combinations
  //are:

  // 1:  SQLITE_OPEN_READONLY
  // 2:  SQLITE_OPEN_READWRITE
  // 6:  SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE
  db->openFlags = flags;
  //assert( SQLITE_OPEN_READONLY  == 0x01 );
  //assert( SQLITE_OPEN_READWRITE == 0x02 );
  //assert( SQLITE_OPEN_CREATE    == 0x04 );  //READONLY  //READWRITE  //READWRITE | CREATE
  if (((1 << (flags & 7)) & 0x46) == 0) {
    rc = sqlite3MisuseError(196256);  //IMP: R-18321-05872
  } else {
    if (zFilename == 0) {
      zFilename = ":memory:";
    }
    rc = sqlite3ParseUri(zVfs,zFilename,&flags,&db->pVfs,&zOpen,&zErrMsg);
  }
  if (rc != SQLITE_OK) {
    if (rc == SQLITE_NOMEM) {
      sqlite3OomFault(db);
    }
    if (zErrMsg) {
      sq_t2 = "%s";
    } else {
      sq_t2 = 0;
    }
    sqlite3ErrorWithMsg(db,rc,sq_t2,zErrMsg);
    sqlite3_free(zErrMsg);
    goto opendb_out;
  }
  //assert( db->pVfs!=0 );

  // Open the backend database driver
  rc = sqlite3BtreeOpen(db->pVfs,zOpen,db,&db->aDb[0].pBt,0,SqI32(flags | SQLITE_OPEN_MAIN_DB));
  if (rc != SQLITE_OK) {
    if (rc == SQLITE_IOERR_NOMEM) {
      rc = SQLITE_NOMEM_BKPT;
    }
    sqlite3Error(db,rc);
    goto opendb_out;
  }
  db->aDb[0].pSchema = sqlite3SchemaGet(db,db->aDb[0].pBt);
  if (!db->mallocFailed) {
    sqlite3SetTextEncoding(db,db->aDb[0].pSchema->enc);
  }
  db->aDb[1].pSchema = sqlite3SchemaGet(db,0);

  // The default safety_level for the main database is FULL; for the temp
  //database it is OFF. This matches the pager layer defaults.
  db->aDb[0].zDbSName = "main";
  db->aDb[0].safety_level = SQLITE_DEFAULT_SYNCHRONOUS + 1;
  db->aDb[1].zDbSName = "temp";
  db->aDb[1].safety_level = PAGER_SYNCHRONOUS_OFF;

  db->eOpenState = SQLITE_STATE_OPEN;
  if (db->mallocFailed) {
    goto opendb_out;
  }

  // Register all built-in functions, but do not attempt to read the
  //database schema yet. This is delayed until the first time the database
  //is accessed.
  sqlite3Error(db,SQLITE_OK);
  sqlite3RegisterPerConnectionBuiltinFunctions(db);
  rc = sqlite3_errcode(db);

  // Load compiled-in extensions
  for (i = 0; rc == SQLITE_OK && i < 1*sizeof(U8 *)/sizeof(U8 *); i++) {
    sq_t3 = sqlite3BuiltinExtensions[i];
    rc = sq_t3(db);
  }

  // Load automatic extensions - extensions that have been registered
  //using the sqlite3_automatic_extension() API.
  if (rc == SQLITE_OK) {
    sqlite3AutoLoadExtensions(db);
    rc = sqlite3_errcode(db);
    if (rc != SQLITE_OK) {
      goto opendb_out;
    }
  }

  // -DSQLITE_DEFAULT_LOCKING_MODE=1 makes EXCLUSIVE the default locking
  //mode.  -DSQLITE_DEFAULT_LOCKING_MODE=0 make NORMAL the default locking
  //mode.  Doing nothing at all also makes NORMAL the default.

  if (rc) {
    sqlite3Error(db,rc);
  }

  // Enable the lookaside-malloc subsystem
  setupLookaside(db,0,sqlite3Config.szLookaside,sqlite3Config.nLookaside);

  sqlite3_wal_autocheckpoint(db,SQLITE_DEFAULT_WAL_AUTOCHECKPOINT);

opendb_out:
  if (db) {
    //assert( db->mutex!=0 || isThreadsafe==0
    //           || sqlite3GlobalConfig.bFullMutex==0 );
  }
  rc = sqlite3_errcode(db);
  //assert( db!=0 || (rc&0xff)==SQLITE_NOMEM );
  if ((rc & 0xff) == SQLITE_NOMEM) {
    sqi_sqlite3_close(db);
    db = 0;
  } else if (rc != SQLITE_OK) {
    db->eOpenState = SQLITE_STATE_SICK;
  }
  *ppDb = db;

  sqlite3_free_filename(zOpen);
  return rc;
}

//Open a new database handle.
I32 sqi_sqlite3_open(U8 *zFilename, Csqlite3 **ppDb)
{
  return openDatabase(zFilename,ppDb,SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE,0);
}

I32 sqi_sqlite3_open_v2(U8 *filename, Csqlite3 **ppDb, I32 flags, U8 *zVfs)
{
  return openDatabase(filename,ppDb,flags & 0xFFFFFFFF,zVfs);
}

//Register a new collation sequence with the database handle db.
I32 sqlite3_create_collation(Csqlite3 *db, U8 *zName, I32 enc, U8 *pCtx, I32 (*xCompare)(U8 *p0,
    I32 p1,U8 *p2,I32 p3,U8 *p4))
{
  return sqlite3_create_collation_v2(db,zName,enc,pCtx,xCompare,0);
}

//Register a new collation sequence with the database handle db.
I32 sqlite3_create_collation_v2(Csqlite3 *db, U8 *zName, I32 enc, U8 *pCtx, I32 (*xCompare)(U8 *p0,
    I32 p1,U8 *p2,I32 p3,U8 *p4), U0 (*xDel)(U8 *p0))
{
  I64 rc;

  //assert( !db->mallocFailed );
  rc = createCollation(db,zName,enc & 0xFF,pCtx,xCompare,xDel);
  rc = sqlite3ApiExit(db,rc);
  return rc;
}

//Register a collation sequence factory callback with the database handle
//db. Replace any previously installed collation sequence factory.
I32 sqlite3_collation_needed(Csqlite3 *db, U8 *pCollNeededArg, U0 (*xCollNeeded)(U8 *p0,
    Csqlite3 *p1,I32 p2,U8 *p3))
{
  db->xCollNeeded = xCollNeeded;
  db->xCollNeeded16 = 0;
  db->pCollNeededArg = pCollNeededArg;
  return SQLITE_OK;
}

//Find existing client data.
U8 *sqlite3_get_clientdata(Csqlite3 *db, U8 *zName)
{
  CDbClientData *p;

  for (p = db->pDbData; p; p = p->pNext) {
    if (SqStrCmp(p->zName,zName) == 0) {
      U8 *pResult = p->pData;
      return pResult;
    }
  }
  return 0;
}

//Add new client data to a database connection.
I32 sqlite3_set_clientdata(Csqlite3 *db, U8 *zName, U8 *pData, U0 (*xDestructor)(U8 *p0))
{
  CDbClientData *p;
  CDbClientData **pp;
  pp = &db->pDbData;
  for (p = db->pDbData; p && SqStrCmp(p->zName,zName); p = p->pNext) {
    pp = &p->pNext;
  }
  if (p) {
    //assert( p->pData!=0 );
    if (p->xDestructor) {
      p->xDestructor(p->pData);
    }
    if (pData == 0) {
      *pp = p->pNext;
      sqlite3_free(p);
      return SQLITE_OK;
    }
  } else if (pData == 0) {
    return SQLITE_OK;
  } else {
    U64 n = SqStrLen(zName);
    p = sqlite3_malloc64(offset(CDbClientData.zName) + (n + 1));
    if (p == 0) {
      if (xDestructor) {
        xDestructor(pData);
      }
      return SQLITE_NOMEM;
    }
    MemCpy(p->zName,zName,n + 1);
    p->pNext = db->pDbData;
    db->pDbData = p;
  }
  p->pData = pData;
  p->xDestructor = xDestructor;
  return SQLITE_OK;
}

//Test to see whether or not the database connection is in autocommit
//mode.  Return TRUE if it is and FALSE if not.  Autocommit mode is on
//by default.  Autocommit is disabled by a BEGIN statement and reenabled
//by the next COMMIT or ROLLBACK.
I32 sqlite3_get_autocommit(Csqlite3 *db)
{
  I64 iRet;

  iRet = db->autoCommit;
  return iRet;
}

//The following routines are substitutes for constants SQLITE_CORRUPT,
//SQLITE_MISUSE, SQLITE_CANTOPEN, SQLITE_NOMEM and possibly other error
//constants.  They serve two purposes:
//  1.  Serve as a convenient place to set a breakpoint in a debugger
//      to detect when version error conditions occurs.
//  2.  Invoke sqlite3_log() to provide the source code location where
//      a low-level error is first detected.
I32 sqlite3ReportError(I32 iErr, I32 lineno, U8 *zType)
{
  sqlite3_log(iErr,"%s at line %d of [%.10s]",zType,lineno,20 + sqlite3_sourceid());
  return iErr;
}

I32 sqlite3CorruptError(I32 lineno)
{
  return sqlite3ReportError(SQLITE_CORRUPT,lineno,"database corruption");
}

I32 sqlite3MisuseError(I32 lineno)
{
  return sqlite3ReportError(SQLITE_MISUSE,lineno,"misuse");
}

I32 sqlite3CantopenError(I32 lineno)
{
  return sqlite3ReportError(SQLITE_CANTOPEN,lineno,"cannot open file");
}

//Return meta information about a specific column of a database table.
//See comment in sqlite3.h (sqlite.h.in) for details.
I32 sqi_sqlite3_table_column_metadata(Csqlite3 *db, U8 *zDbName, U8 *zTableName, U8 *zColumnName,
    U8 **pzDataType, U8 **pzCollSeq, I32 *pNotNull, I32 *pPrimaryKey, I32 *pAutoinc)
{
  I64 sq_t1;
  U8 *sq_t2;
  I64 rc;
  U8 *zErrMsg = 0;
  CTable *pTab = 0;
  CColumn *pCol = 0;
  I64 iCol = 0;
  U8 *zDataType = 0;
  U8 *zCollSeq = 0;
  I64 notnull = 0;
  I64 primarykey = 0;
  I64 autoinc = 0;

  // Ensure the database schema has been loaded
  rc = sqlite3Init(db,&zErrMsg);
  if (SQLITE_OK != rc) {
    goto error_out;
  }

  // Locate the table in question
  pTab = sqlite3FindTable(db,zTableName,zDbName);
  if (!pTab || pTab->eTabType == 2) {
    pTab = 0;
    goto error_out;
  }

  // Find the column for which info is requested
  if (zColumnName == 0) {
    // Query for existence of table only
  } else {
    iCol = sqlite3ColumnIndex(pTab,zColumnName);
    if (iCol >= 0) {
      pCol = &pTab->aCol[iCol];
    } else if ((pTab->tabFlags & 128) == 0 && sqlite3IsRowid(zColumnName)) {
      iCol = pTab->iPKey;
      if (iCol >= 0) {
        pCol = &pTab->aCol[iCol];
      } else {
        pCol = 0;
      }
    } else {
      pTab = 0;
      goto error_out;
    }
  }

  // The following block stores the meta information that will be returned
  //to the caller in local variables zDataType, zCollSeq, notnull, primarykey
  //and autoinc. At this point there are two possibilities:

  //    1. The specified column name was rowid", "oid" or "_rowid_"
  //       and there is no explicitly declared IPK column.

  //    2. The table is not a view and the column name identified an
  //       explicitly declared column. Copy meta information from *pCol.
  if (pCol) {
    zDataType = sqlite3ColumnType(pCol,0);
    zCollSeq = sqlite3ColumnColl(pCol);
    notnull = pCol->notNull != 0;
    primarykey = (pCol->colFlags & COLFLAG_PRIMKEY) != 0;
    if (pTab->iPKey == iCol && (pTab->tabFlags & TF_Autoincrement) != 0) {
      sq_t1 = 1;
    } else {
      sq_t1 = 0;
    }
    autoinc = sq_t1;
  } else {
    zDataType = "INTEGER";
    primarykey = 1;
  }
  if (!zCollSeq) {
    zCollSeq = sqlite3StrBINARY;
  }

error_out:

  // Whether the function call succeeded or failed, set the output parameters
  //to whatever their local counterparts contain. If an error did occur,
  //this has the effect of zeroing all output parameters.
  if (pzDataType) {
    *pzDataType = zDataType;
  }
  if (pzCollSeq) {
    *pzCollSeq = zCollSeq;
  }
  if (pNotNull) {
    *pNotNull = notnull;
  }
  if (pPrimaryKey) {
    *pPrimaryKey = primarykey;
  }
  if (pAutoinc) {
    *pAutoinc = autoinc;
  }

  if (SQLITE_OK == rc && !pTab) {
    sqlite3DbFree(db,zErrMsg);
    zErrMsg = sqlite3MPrintf(db,"no such table column: %s.%s",zTableName,zColumnName);
    rc = SQLITE_ERROR;
  }
  if (zErrMsg) {
    sq_t2 = "%s";
  } else {
    sq_t2 = 0;
  }
  sqlite3ErrorWithMsg(db,rc,sq_t2,zErrMsg);
  sqlite3DbFree(db,zErrMsg);
  rc = sqlite3ApiExit(db,rc);
  return rc;
}

//Sleep for a little while.  Return the amount of time slept.
I32 sqlite3_sleep(I32 ms)
{
  Csqlite3_vfs *pVfs;
  I64 rc;
  pVfs = sqlite3_vfs_find(0);
  if (pVfs == 0) {
    return 0;
  }

  // This function works in milliseconds, but the underlying OsSleep()
  //API uses microseconds. Hence the range limitation and the "*1000".
  if (ms < 0) {
    ms = 0;
  } else if (ms > 2147483) {
    ms = 2147483;  //Maximum sleep time of 35 minutes and 47.484 seconds
  }
  rc = sqlite3OsSleep(pVfs,ms*1000)/1000;
  return rc;
}

//Enable or disable the extended result codes.
I32 sqlite3_extended_result_codes(Csqlite3 *db, I32 onoff)
{
  I64 sq_t1;

  if (onoff) {
    sq_t1 = 0xffffffff;
  } else {
    sq_t1 = 0xff;
  }
  db->errMask = sq_t1;
  return SQLITE_OK;
}

//Invoke the xFileControl method on a particular database.
I32 sqi_sqlite3_file_control(Csqlite3 *db, U8 *zDbName, I32 op, U8 *pArg)
{
  I64 rc = SQLITE_ERROR;
  CBtree *pBtree;

  pBtree = sqlite3DbNameToBtree(db,zDbName);
  if (pBtree) {
    CPager *pPager;
    Csqlite3_file *fd;
    pPager = sqlite3BtreePager(pBtree);
    //assert( pPager!=0 );
    fd = sqlite3PagerFile(pPager);
    //assert( fd!=0 );
    if (op == SQLITE_FCNTL_FILE_POINTER) {
      *pArg(Csqlite3_file **) = fd;
      rc = SQLITE_OK;
    } else if (op == SQLITE_FCNTL_VFS_POINTER) {
      *pArg(Csqlite3_vfs **) = sqlite3PagerVfs(pPager);
      rc = SQLITE_OK;
    } else if (op == SQLITE_FCNTL_JOURNAL_POINTER) {
      *pArg(Csqlite3_file **) = sqlite3PagerJrnlFile(pPager);
      rc = SQLITE_OK;
    } else if (op == SQLITE_FCNTL_DATA_VERSION) {
      *pArg(U32 *) = sqlite3PagerDataVersion(pPager);
      rc = SQLITE_OK;
    } else if (op == SQLITE_FCNTL_RESERVE_BYTES) {
      I64 iNew = *pArg(I32 *);
      *pArg(I32 *) = sqlite3BtreeGetRequestedReserve(pBtree);
      if (iNew >= 0 && iNew <= 255) {
        sqlite3BtreeSetPageSize(pBtree,0,iNew,0);
      }
      rc = SQLITE_OK;
    } else if (op == SQLITE_FCNTL_RESET_CACHE) {
      sqlite3BtreeClearCache(pBtree);
      rc = SQLITE_OK;
    } else {
      I64 nSave = db->busyHandler.nBusy;
      rc = sqlite3OsFileControl(fd,op,pArg);
      db->busyHandler.nBusy = nSave;
    }
  }
  return rc;
}

//Interface to the testing logic.
I32 sqlite3_test_control(I32 op, ...)
{
  I64 rc = 0;

  I64 *ap;
  ap = argv;
  switch (op) {
    //Save the current state of the PRNG.
    case SQLITE_TESTCTRL_PRNG_SAVE:
    {
      sqlite3PrngSaveState();
      break;
    }

    //Restore the state of the PRNG to the last state saved using
    //PRNG_SAVE.  If PRNG_SAVE has never before been called, then
    //this verb acts like PRNG_RESET.
    case SQLITE_TESTCTRL_PRNG_RESTORE:
    {
      sqlite3PrngRestoreState();
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_PRNG_SEED, int x, sqlite3 *db);

    //Control the seed for the pseudo-random number generator (PRNG) that
    //is built into SQLite.  Cases:

    //   x!=0 && db!=0       Seed the PRNG to the current value of the
    //                       schema cookie in the main database for db, or
    //                       x if the schema cookie is zero.  This case
    //                       is convenient to use with database fuzzers
    //                       as it allows the fuzzer some control over the
    //                       the PRNG seed.

    //   x!=0 && db==0       Seed the PRNG to the value of x.

    //   x==0 && db==0       Revert to default behavior of using the
    //                       xRandomness method on the primary VFS.

    //This test-control also resets the PRNG so that the new seed will
    //be used for the next call to sqlite3_randomness().
    case SQLITE_TESTCTRL_PRNG_SEED:
    {
      I64 x = *SqPtr(ap++)(I32 *);
      I64 y;
      Csqlite3 *db = *SqPtr(ap++)(Csqlite3 **);
      //assert( db==0 || db->aDb[0].pSchema!=0 );
      if (db && (y = db->aDb[0].pSchema->schema_cookie) != 0) {
        x = y;
      }
      sqlite3Config.iPrngSeed = x;
      sqlite3_randomness(0,0);
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_FK_NO_ACTION, sqlite3 *db, int b);

    //If b is true, then activate the SQLITE_FkNoAction setting.  If b is
    //false then clear that setting.  If the SQLITE_FkNoAction setting is
    //enabled, all foreign key ON DELETE and ON UPDATE actions behave as if
    //they were NO ACTION, regardless of how they are defined.

    //NB:  One must usually run "PRAGMA writable_schema=RESET" after
    //using this test-control, before it will take full effect.  failing
    //to reset the schema can result in some unexpected behavior.
    case SQLITE_TESTCTRL_FK_NO_ACTION:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      I64 b = *SqPtr(ap++)(I32 *);
      if (b) {
        db->flags |= SQLITE_FkNoAction;
      } else {
        db->flags &= 0xFFFFFFF7FFFFFFFF;
      }
      break;
    }

    // sqlite3_test_control(BITVEC_TEST, size, program)

    //Run a test against a Bitvec object of size.  The program argument
    //is an array of integers that defines the test.  Return -1 on a
    //memory allocation error, 0 on success, or non-zero for an error.
    //See the sqlite3BitvecBuiltinTest() for additional information.
    case SQLITE_TESTCTRL_BITVEC_TEST:
    {
      I64 sz = *SqPtr(ap++)(I32 *);
      I32 *aProg = *SqPtr(ap++)(I32 **);
      rc = sqlite3BitvecBuiltinTest(sz,aProg);
      break;
    }

    // sqlite3_test_control(FAULT_INSTALL, xCallback)

    //Arrange to invoke xCallback() whenever sqlite3FaultSim() is called,
    //if xCallback is not NULL.

    //As a test of the fault simulator mechanism itself, sqlite3FaultSim(0)
    //is called immediately after installing the new callback and the return
    //value from sqlite3FaultSim(0) becomes the return from
    //sqlite3_test_control().
    case SQLITE_TESTCTRL_FAULT_INSTALL:
    {
      // A bug in MSVC prevents it from understanding pointers to functions
      //types in the second argument to va_arg().  Work around the problem
      //using a typedef.
      //http://support.microsoft.com/kb/47961  <-- dead hyperlink
      //Search at http://web.archive.org/ to find the 2015-03-16 archive
      //of the link above to see the original text.
      //sqlite3GlobalConfig.xTestCallback = va_arg(ap, int(*)(int));
      sqlite3Config.xTestCallback = *SqPtr(ap++)(U8 **);
      rc = sqlite3FaultSim(0);
      break;
    }

    // sqlite3_test_control(BENIGN_MALLOC_HOOKS, xBegin, xEnd)

    //Register hooks to call to indicate which malloc() failures
    //are benign.
    case SQLITE_TESTCTRL_BENIGN_MALLOC_HOOKS:
    {
      U0 (*xBenignBegin)();
      U0 (*xBenignEnd)();
      xBenignBegin = *SqPtr(ap++)(U8 **);
      xBenignEnd = *SqPtr(ap++)(U8 **);
      sqlite3BenignMallocHooks(xBenignBegin,xBenignEnd);
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_PENDING_BYTE, unsigned int X)

    //Set the PENDING byte to the value in the argument, if X>0.
    //Make no changes if X==0.  Return the value of the pending byte
    //as it existing before this routine was called.

    //IMPORTANT:  Changing the PENDING byte from 0x40000000 results in
    //an incompatible database file format.  Changing the PENDING byte
    //while any database connection is open results in undefined and
    //deleterious behavior.
    case SQLITE_TESTCTRL_PENDING_BYTE:
    {
      rc = sqlite3PendingByte;
      {
        I64 newVal = *SqPtr(ap++)(U32 *);
        if (newVal) {
          sqlite3PendingByte = newVal;
        }
      }
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_ASSERT, int X)

    //This action provides a run-time test to see whether or not
    //assert() was enabled at compile-time.  If X is true and assert()
    //is enabled, then the return value is true.  If X is true and
    //assert() is disabled, then the return value is zero.  If X is
    //false and assert() is enabled, then the assertion fires and the
    //process aborts.  If X is false and assert() is disabled, then the
    //return value is zero.
    case SQLITE_TESTCTRL_ASSERT:
    {
      x = 0;
      //assert(   (x = va_arg(ap,int))!=0 );
      rc = x;

      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_ALWAYS, int X)

    //This action provides a run-time test to see how the ALWAYS and
    //NEVER macros were defined at compile-time.

    //The return value is ALWAYS(X) if X is true, or 0 if X is false.

    //The recommended test is X==2.  If the return value is 2, that means
    //ALWAYS() and NEVER() are both no-op pass-through macros, which is the
    //default setting.  If the return value is 1, then ALWAYS() is either
    //hard-coded to true or else it asserts if its argument is false.
    //The first behavior (hard-coded to true) is the case if
    //SQLITE_TESTCTRL_ASSERT shows that assert() is disabled and the second
    //behavior (assert if the argument to ALWAYS() is false) is the case if
    //SQLITE_TESTCTRL_ASSERT shows that assert() is enabled.

    //The run-time test procedure might look something like this:

    //   if( sqlite3_test_control(SQLITE_TESTCTRL_ALWAYS, 2)==2 ){
    //     // ALWAYS() and NEVER() are no-op pass-through macros
    //   }else if( sqlite3_test_control(SQLITE_TESTCTRL_ASSERT, 1) ){
    //     // ALWAYS(x) asserts that x is true. NEVER(x) asserts x is false.
    //   }else{
    //     // ALWAYS(x) is a constant 1.  NEVER(x) is a constant 0.
    //   }
    case SQLITE_TESTCTRL_ALWAYS:
    {
      x = *SqPtr(ap++)(I32 *);
      if (x) {
        rc = x;
      } else {
        rc = 0;
      }
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_BYTEORDER);

    //The integer returned reveals the byte-order of the computer on which
    //SQLite is running:

    //      1     big-endian,    determined at run-time
    //     10     little-endian, determined at run-time
    // 432101     big-endian,    determined at compile-time
    // 123410     little-endian, determined at compile-time
    case SQLITE_TESTCTRL_BYTEORDER:
    {
      rc = SQLITE_BYTEORDER*100 + SQLITE_LITTLEENDIAN*10 + SQLITE_BIGENDIAN;
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_OPTIMIZATIONS, sqlite3 *db, u64 N)

    //Enable or disable various optimizations for testing purposes.  The
    //argument N is a bitmask of optimizations to be disabled.  For normal
    //operation N should be 0.  The idea is that a test program (like the
    //SQL Logic Test or SLT test module) can run the same SQL multiple times
    //with various optimizations disabled to verify that the same answer
    //is obtained in every case.
    case SQLITE_TESTCTRL_OPTIMIZATIONS:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      db->dbOptFlags = *SqPtr(ap++)(U64 *);
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_GETOPT, sqlite3 *db, u64 *N)

    //Write the current optimization settings into *N.  A zero bit means that
    //the optimization is on, and a 1 bit means that the optimization is off.
    case SQLITE_TESTCTRL_GETOPT:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      U64 *pN = *SqPtr(ap++)(U64 **);
      *pN = db->dbOptFlags;
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_LOCALTIME_FAULT, onoff, xAlt);

    //If parameter onoff is 1, subsequent calls to localtime() fail.
    //If 2, then invoke xAlt() instead of localtime().  If 0, normal
    //processing.

    //xAlt arguments are void pointers, but they really want to be:

    //   int xAlt(const time_t*, struct tm*);

    //xAlt should write results in to struct tm object of its 2nd argument
    //and return zero on success, or return non-zero on failure.
    case SQLITE_TESTCTRL_LOCALTIME_FAULT:
    {
      sqlite3Config.bLocaltimeFault = *SqPtr(ap++)(I32 *);
      if (sqlite3Config.bLocaltimeFault == 2) {
        sqlite3Config.xAltLocaltime = *SqPtr(ap++)(U8 **);
      } else {
        sqlite3Config.xAltLocaltime = 0;
      }
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_INTERNAL_FUNCTIONS, sqlite3*);

    //Toggle the ability to use internal functions on or off for
    //the database connection given in the argument.
    case SQLITE_TESTCTRL_INTERNAL_FUNCTIONS:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      db->mDbFlags ^= DBFLAG_InternalFunc;
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_NEVER_CORRUPT, int);

    //Set or clear a flag that indicates that the database file is always well-
    //formed and never corrupt.  This flag is clear by default, indicating that
    //database files might have arbitrary corruption.  Setting the flag during
    //testing causes certain assert() statements in the code to be activated
    //that demonstrate invariants on well-formed database files.
    case SQLITE_TESTCTRL_NEVER_CORRUPT:
    {
      sqlite3Config.neverCorrupt = *SqPtr(ap++)(I32 *);
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_EXTRA_SCHEMA_CHECKS, int);

    //Set or clear a flag that causes SQLite to verify that type, name,
    //and tbl_name fields of the sqlite_schema table.  This is normally
    //on, but it is sometimes useful to turn it off for testing.

    //2020-07-22:  Disabling EXTRA_SCHEMA_CHECKS also disables the
    //verification of rootpage numbers when parsing the schema.  This
    //is useful to make it easier to reach strange internal error states
    //during testing.  The EXTRA_SCHEMA_CHECKS setting is always enabled
    //in production.
    case SQLITE_TESTCTRL_EXTRA_SCHEMA_CHECKS:
    {
      sqlite3Config.bExtraSchemaChecks = *SqPtr(ap++)(I32 *);
      break;
    }

    // Set the threshold at which OP_Once counters reset back to zero.
    //By default this is 0x7ffffffe (over 2 billion), but that value is
    //too big to test in a reasonable amount of time, so this control is
    //provided to set a small and easily reachable reset value.
    case SQLITE_TESTCTRL_ONCE_RESET_THRESHOLD:
    {
      sqlite3Config.iOnceResetThreshold = *SqPtr(ap++)(I32 *);
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_VDBE_COVERAGE, xCallback, ptr);

    //Set the VDBE coverage callback function to xCallback with context
    //pointer ptr.
    case SQLITE_TESTCTRL_VDBE_COVERAGE:
    {
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_SORTER_MMAP, db, nMax);
    case SQLITE_TESTCTRL_SORTER_MMAP:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      db->nMaxSorterMmap = *SqPtr(ap++)(I32 *);
      break;
    }

    //   sqlite3_test_control(SQLITE_TESTCTRL_ISINIT);

    //Return SQLITE_OK if SQLite has been initialized and SQLITE_ERROR if
    //not.
    case SQLITE_TESTCTRL_ISINIT:
    {
      if (sqlite3Config.isInit == 0) {
        rc = SQLITE_ERROR;
      }
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_IMPOSTER, db, dbName, mode, tnum);

    //This test control is used to create imposter tables.  "db" is a pointer
    //to the database connection.  dbName is the database name (ex: "main" or
    //"temp") which will receive the imposter.  "mode" turns imposter mode on
    //or off.  mode==0 means imposter mode is off.  mode==1 means imposter mode
    //is on.  mode==2 means imposter mode is on but results in an imposter
    //table that is read-only unless writable_schema is on.  "tnum" is the
    //root page of the b-tree to which the imposter table should connect.

    //Enable imposter mode only when the schema has already been parsed.  Then
    //run a single CREATE TABLE statement to construct the imposter table in
    //the parsed schema.  Then turn imposter mode back off again.

    //If onOff==0 and tnum>0 then reset the schema for all databases, causing
    //the schema to be reparsed the next time it is needed.  This has the
    //effect of erasing all imposter tables.
    case SQLITE_TESTCTRL_IMPOSTER:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      I64 iDb;
      iDb = sqlite3FindDbName(db,*SqPtr(ap++)(U8 **));
      if (iDb >= 0) {
        db->init.iDb = iDb;
        db->init.imposterTable = *SqPtr(ap++)(I32 *) & 0xFFFFFFFF & 0x3;
        db->init.busy = db->init.imposterTable;
        db->init.newTnum = *SqPtr(ap++)(I32 *);
        if (db->init.busy == 0 && db->init.newTnum > 0) {
          sqlite3ResetAllSchemasOfConnection(db);
        }
      }
      break;
    }

    // defined(YYCOVERAGE)

    //  sqlite3_test_control(SQLITE_TESTCTRL_RESULT_INTREAL, sqlite3_context*);

    //This test-control causes the most recent sqlite3_result_int64() value
    //to be interpreted as a MEM_IntReal instead of as an MEM_Int.  Normally,
    //MEM_IntReal values only arise during an INSERT operation of integer
    //values into a REAL column, so they can be challenging to test.  This
    //test-control enables us to write an intreal() SQL function that can
    //inject an intreal() value at arbitrary places in an SQL statement,
    //for testing purposes.
    case SQLITE_TESTCTRL_RESULT_INTREAL:
    {
      Csqlite3_context *pCtx = *SqPtr(ap++)(Csqlite3_context **);
      sqlite3ResultIntReal(pCtx);
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_SEEK_COUNT,
    //   sqlite3 *db,    // Database connection
    //   u64 *pnSeek     // Write seek count here
    // );

    //This test-control queries the seek-counter on the "main" database
    //file.  The seek-counter is written into *pnSeek and is then reset.
    //The seek-count is only available if compiled with SQLITE_DEBUG.
    case SQLITE_TESTCTRL_SEEK_COUNT:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      U64 *pn = *SqPtr(ap++)(U64 **);
      *pn = 0;  //Silence harmless unused variable warning
      break;
    }

    //  sqlite3_test_control(SQLITE_TESTCTRL_TRACEFLAGS, op, ptr)

    // "ptr" is a pointer to a u32.

    //  op==0       Store the current sqlite3TreeTrace in *ptr
    //  op==1       Set sqlite3TreeTrace to the value *ptr
    //  op==2       Store the current sqlite3WhereTrace in *ptr
    //  op==3       Set sqlite3WhereTrace to the value *ptr
    case SQLITE_TESTCTRL_TRACEFLAGS:
    {
      I64 opTrace = *SqPtr(ap++)(I32 *);
      U32 *ptr = *SqPtr(ap++)(U32 **);
      switch (opTrace) {
        case 0:
        *ptr = sqlite3TreeTrace;
        break;
        case 1:
        sqlite3TreeTrace = *ptr;
        break;
        case 2:
        *ptr = sqlite3WhereTrace;
        break;
        case 3:
        sqlite3WhereTrace = *ptr;
        break;
      }
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_LOGEST,
    //     double fIn,     // Input value
    //     int *pLogEst,   // sqlite3LogEstFromDouble(fIn)
    //     u64 *pInt,      // sqlite3LogEstToInt(*pLogEst)
    //     int *pLogEst2   // sqlite3LogEst(*pInt)
    //);

    //Test access for the LogEst conversion routines.
    case SQLITE_TESTCTRL_LOGEST:
    {
      F64 rIn = *SqPtr(ap++)(F64 *);
      I64 rLogEst = sqlite3LogEstFromDouble(rIn);
      I32 *pI1 = *SqPtr(ap++)(I32 **);
      U64 *pU64 = *SqPtr(ap++)(U64 **);
      I32 *pI2 = *SqPtr(ap++)(I32 **);
      *pI1 = rLogEst;
      *pU64 = sqlite3LogEstToInt(rLogEst);
      *pI2 = sqlite3LogEst(*pU64);
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_ATOF, const char *z, double *p);

    //Test access to the sqlite3AtoF() routine.
    case SQLITE_TESTCTRL_ATOF:
    {
      U8 *z = *SqPtr(ap++)(U8 **);
      F64 *pR = *SqPtr(ap++)(F64 **);
      rc = sqlite3AtoF(z,pR);
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_ATOF, sqlite3 *db, int iDb)

    //Test access to the sqlite3ExpireStmtsUsingSchema() routine.  All
    //prepared statements associated with database connection db and that
    //use schema iDb (0==main, 1==temp, etc.) are marked as expired.
    //Or if iDb is exactly -1, then expire all prepared statements.

    //If iDb is out of range, this test-control is a harmless no-op.
    case SQLITE_TESTCTRL_EXPIRE_STMTS:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      iDb = *SqPtr(ap++)(I32 *);
      //assert( db!=0 );
      if (iDb >= 0 && iDb < db->nDb) {
        sqlite3ExpireStmtsUsingSchema(db,iDb,0);
      } else if (iDb == -1) {
        sqlite3ExpirePreparedStatements(db,0);
      }
      rc = SQLITE_OK;
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_JSON_SELFCHECK, &onOff);

    //Activate or deactivate validation of JSONB that is generated from
    //text.  Off by default, as the validation is slow.  Validation is
    //only available if compiled using SQLITE_DEBUG.

    //If onOff is initially 1, then turn it on.  If onOff is initially
    //off, turn it off.  If onOff is initially -1, then change onOff
    //to be the current setting.
    case SQLITE_TESTCTRL_JSON_SELFCHECK:
    {
      break;
    }

    // sqlite3_test_control(SQLITE_TESTCTRL_FP_DIGITS,db,nIn,pnOut)

    //Change the number of digits of precision used for float->text
    //conversions for database connection db to nIn (range 4..23).
    //If nIn is out of range, make no changes.
    //If pnOut is not NULL, write value after changes into *pnOut.

    //This replaces SQLITE_DBCONFIG_FP_DIGITS as of 2026-11-20.
    case SQLITE_TESTCTRL_FP_DIGITS:
    {
      db = *SqPtr(ap++)(Csqlite3 **);
      I64 nIn = *SqPtr(ap++)(I32 *);
      I32 *pOut = *SqPtr(ap++)(I32 **);
      if (db && nIn > 3 && nIn < 24) {
        db->nFpDigit = nIn & 0xFF;
      }
      if (pOut) {
        if (db) {
          *pOut = db->nFpDigit;
        } else {
          *pOut = 0;
        }
      }
      break;
    }
  }
  // SQLITE_UNTESTABLE
  no_warn argc;
  return rc;
}

//The Pager stores the Database filename, Journal filename, and WAL filename
//consecutively in memory, in that order.  The database filename is prefixed
//by four zero bytes.  Locate the start of the database filename by searching
//backwards for the first byte following four consecutive zero bytes.
//This only works if the filename passed in was obtained from the Pager.
U8 *databaseName(U8 *zName)
{
  while (zName[-1] != 0 || zName[-2] != 0 || zName[-3] != 0 || zName[-4] != 0) {
    zName--;
  }
  return zName;
}

//Append text z[] to the end of p[].  Return a pointer to the first
//character after then zero terminator on the new text in p[].
U8 *appendText(U8 *p, U8 *z)
{
  U64 n = SqStrLen(z);
  MemCpy(p,z,n + 1);
  return p + n + 1;
}

//Allocate memory to hold names for a database, journal file, WAL file,
//and query parameters.  The pointer returned is valid for use by
//sqlite3_filename_database() and sqlite3_uri_parameter() and related
//functions.
//Memory layout must be compatible with that generated by the pager
//and expected by sqlite3_uri_parameter() and databaseName().
U8 *sqlite3_create_filename(U8 *zDatabase, U8 *zJournal, U8 *zWal, I32 nParam, U8 **azParam)
{
  I64 nByte;
  I64 i;
  U8 *pResult;
  U8 *p;
  nByte = SqStrLen(zDatabase) + SqStrLen(zJournal) + SqStrLen(zWal) + 10;
  for (i = 0; i < nParam*2; i++) {
    nByte += SqStrLen(azParam[i]) + 1;
  }
  pResult = p = sqlite3_malloc64(nByte);
  if (p == 0) {
    return 0;
  }
  MemSet(p,0,4);
  p += 4;
  p = appendText(p,zDatabase);
  for (i = 0; i < nParam*2; i++) {
    p = appendText(p,azParam[i]);
  }
  *p++ = 0;
  p = appendText(p,zJournal);
  p = appendText(p,zWal);
  *p++ = 0;
  *p++ = 0;
  //assert( (sqlite3_int64)(p - pResult)==nByte );
  return pResult + 4;
}

//Free memory obtained from sqlite3_create_filename().  It is a severe
//error to call this routine with any parameter other than a pointer
//previously obtained from sqlite3_create_filename() or a NULL pointer.
U0 sqlite3_free_filename(U8 *p)
{
  if (p == 0) {
    return;
  }
  p = databaseName(p);
  sqlite3_free(p - 4);
}

//This is a utility routine, useful to VFS implementations, that checks
//to see if a database file was a URI that contained a specific query
//parameter, and if so obtains the value of the query parameter.
//The zFilename argument is the filename pointer passed into the xOpen()
//method of a VFS implementation.  The zParam argument is the name of the
//query parameter we seek.  This routine returns the value of the zParam
//parameter if it exists.  If the parameter does not exist, this routine
//returns a NULL pointer.
U8 *sqlite3_uri_parameter(U8 *zFilename, U8 *zParam)
{
  if (zFilename == 0 || zParam == 0) {
    return 0;
  }
  zFilename = databaseName(zFilename);
  return uriParameter(zFilename,zParam);
}

//Return a pointer to the name of Nth query parameter of the filename.
U8 *sqlite3_uri_key(U8 *zFilename, I32 N)
{
  if (zFilename == 0 || N < 0) {
    return 0;
  }
  zFilename = databaseName(zFilename);
  zFilename += sqlite3Strlen30(zFilename) + 1;
  while (zFilename && zFilename[0] && N-- > 0) {
    zFilename += sqlite3Strlen30(zFilename) + 1;
    zFilename += sqlite3Strlen30(zFilename) + 1;
  }
  if (zFilename[0]) {
    return zFilename;
  }
  return 0;
}

//Return a boolean value for a query parameter.
I32 sqlite3_uri_boolean(U8 *zFilename, U8 *zParam, I32 bDflt)
{
  U8 *z = sqlite3_uri_parameter(zFilename,zParam);
  bDflt = bDflt != 0;
  if (z) {
    return sqlite3GetBoolean(z,bDflt & 0xFF);
  }
  return bDflt;
}

//Return a 64-bit integer value for a query parameter.
I64 sqlite3_uri_int64(U8 *zFilename, U8 *zParam, I64 bDflt)
{
  U8 *z = sqlite3_uri_parameter(zFilename,zParam);
  I64 v;
  if (z && sqlite3DecOrHexToI64(z,&v) == 0) {
    bDflt = v;
  }
  return bDflt;
}

//Translate a filename that was handed to a VFS routine into the corresponding
//database, journal, or WAL file.
//It is an error to pass this routine a filename string that was not
//passed into the VFS from the SQLite core.  Doing so is similar to
//passing free() a pointer that was not obtained from malloc() - it is
//an error that we cannot easily detect but that will likely cause memory
//corruption.
U8 *sqlite3_filename_database(U8 *zFilename)
{
  if (zFilename == 0) {
    return 0;
  }
  return databaseName(zFilename);
}

U8 *sqlite3_filename_journal(U8 *zFilename)
{
  if (zFilename == 0) {
    return 0;
  }
  zFilename = databaseName(zFilename);
  zFilename += sqlite3Strlen30(zFilename) + 1;
  while (zFilename && zFilename[0]) {
    zFilename += sqlite3Strlen30(zFilename) + 1;
    zFilename += sqlite3Strlen30(zFilename) + 1;
  }
  return zFilename + 1;
}

U8 *sqlite3_filename_wal(U8 *zFilename)
{
  return 0;

  no_warn zFilename;
}

//Return the Btree pointer identified by zDbName.  Return NULL if not found.
CBtree *sqlite3DbNameToBtree(Csqlite3 *db, U8 *zDbName)
{
  I64 sq_t1;
  I64 iDb;
  if (zDbName) {
    sq_t1 = sqlite3FindDbName(db,zDbName);
  } else {
    sq_t1 = 0;
  }
  iDb = sq_t1;
  if (iDb < 0) {
    return 0;
  }
  return db->aDb[iDb].pBt;
}

//Return the name of the N-th database schema.  Return NULL if N is out
//of range.
U8 *sqlite3_db_name(Csqlite3 *db, I32 N)
{
  U8 *zRet = 0;

  if (N >= 0 && N < db->nDb) {
    zRet = db->aDb[N].zDbSName;
  }
  return zRet;
}

//Return the filename of the database associated with a database
//connection.
U8 *sqlite3_db_filename(Csqlite3 *db, U8 *zDbName)
{
  CBtree *pBt;

  pBt = sqlite3DbNameToBtree(db,zDbName);
  if (pBt) {
    return sqlite3BtreeGetFilename(pBt);
  }
  return 0;
}

//Return 1 if database is read-only or 0 if read/write.  Return -1 if
//no such database exists.
I32 sqlite3_db_readonly(Csqlite3 *db, U8 *zDbName)
{
  CBtree *pBt;

  pBt = sqlite3DbNameToBtree(db,zDbName);
  if (pBt) {
    return sqlite3BtreeIsReadonly(pBt);
  }
  return -1;
}
;;

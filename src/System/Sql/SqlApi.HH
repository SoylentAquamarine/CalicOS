//SqlApi.HH - made by tools/tests/sqlite/make_api.py from src/System/Sqlite. Don't edit.
//
//The public functions and constants of SQLite, under the original's names, so its own
//documentation applies. SqlLoad() includes this file once, in the Adam task, where every task
//sees it. Programs must NOT include it or declare the functions again: a second extern of the
//same name binds to nothing. The classes are only named here; Sqlite.HH has their insides.

extern class CMem;
extern class Csqlite3;
extern class Csqlite3_backup;
extern class Csqlite3_context;
extern class Csqlite3_file;
extern class Csqlite3_mutex;
extern class Csqlite3_stmt;
extern class Csqlite3_str;
extern class Csqlite3_vfs;

#define SQLITE_ABORT 4
#define SQLITE_ABORT_ROLLBACK 516
#define SQLITE_AUTH 23
#define SQLITE_AUTH_USER 279
#define SQLITE_BLOB 4
#define SQLITE_BUSY 5
#define SQLITE_BUSY_RECOVERY 261
#define SQLITE_BUSY_SNAPSHOT 517
#define SQLITE_BUSY_TIMEOUT 773
#define SQLITE_CANTOPEN 14
#define SQLITE_CANTOPEN_BKPT 65199
#define SQLITE_CANTOPEN_CONVPATH 1038
#define SQLITE_CANTOPEN_DIRTYWAL 1294
#define SQLITE_CANTOPEN_FULLPATH 782
#define SQLITE_CANTOPEN_ISDIR 526
#define SQLITE_CANTOPEN_NOTEMPDIR 270
#define SQLITE_CANTOPEN_SYMLINK 1550
#define SQLITE_CONFIG_COVERING_INDEX_SCAN 20
#define SQLITE_CONFIG_GETMALLOC 5
#define SQLITE_CONFIG_GETMUTEX 11
#define SQLITE_CONFIG_GETPCACHE 15
#define SQLITE_CONFIG_GETPCACHE2 19
#define SQLITE_CONFIG_HEAP 8
#define SQLITE_CONFIG_LOG 16
#define SQLITE_CONFIG_LOOKASIDE 13
#define SQLITE_CONFIG_MALLOC 4
#define SQLITE_CONFIG_MEMDB_MAXSIZE 29
#define SQLITE_CONFIG_MEMSTATUS 9
#define SQLITE_CONFIG_MMAP_SIZE 22
#define SQLITE_CONFIG_MULTITHREAD 2
#define SQLITE_CONFIG_MUTEX 10
#define SQLITE_CONFIG_PAGECACHE 7
#define SQLITE_CONFIG_PCACHE 14
#define SQLITE_CONFIG_PCACHE2 18
#define SQLITE_CONFIG_PCACHE_HDRSZ 24
#define SQLITE_CONFIG_PMASZ 25
#define SQLITE_CONFIG_ROWID_IN_VIEW 30
#define SQLITE_CONFIG_SCRATCH 6
#define SQLITE_CONFIG_SERIALIZED 3
#define SQLITE_CONFIG_SINGLETHREAD 1
#define SQLITE_CONFIG_SMALL_MALLOC 27
#define SQLITE_CONFIG_SORTERREF_SIZE 28
#define SQLITE_CONFIG_SQLLOG 21
#define SQLITE_CONFIG_STMTJRNL_SPILL 26
#define SQLITE_CONFIG_URI 17
#define SQLITE_CONFIG_WIN32_HEAPSIZE 23
#define SQLITE_CONSTRAINT 19
#define SQLITE_CONSTRAINT_CHECK 275
#define SQLITE_CONSTRAINT_COMMITHOOK 531
#define SQLITE_CONSTRAINT_DATATYPE 3091
#define SQLITE_CONSTRAINT_FOREIGNKEY 787
#define SQLITE_CONSTRAINT_FUNCTION 1043
#define SQLITE_CONSTRAINT_NOTNULL 1299
#define SQLITE_CONSTRAINT_PINNED 2835
#define SQLITE_CONSTRAINT_PRIMARYKEY 1555
#define SQLITE_CONSTRAINT_ROWID 2579
#define SQLITE_CONSTRAINT_TRIGGER 1811
#define SQLITE_CONSTRAINT_UNIQUE 2067
#define SQLITE_CONSTRAINT_VTAB 2323
#define SQLITE_CORRUPT 11
#define SQLITE_CORRUPT_BKPT 65941
#define SQLITE_CORRUPT_INDEX 779
#define SQLITE_CORRUPT_SEQUENCE 523
#define SQLITE_CORRUPT_VTAB 267
#define SQLITE_DBCONFIG_DEFENSIVE 1010
#define SQLITE_DBCONFIG_DQS_DDL 1014
#define SQLITE_DBCONFIG_DQS_DML 1013
#define SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE 1020
#define SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE 1021
#define SQLITE_DBCONFIG_ENABLE_COMMENTS 1022
#define SQLITE_DBCONFIG_ENABLE_FKEY 1002
#define SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER 1004
#define SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION 1005
#define SQLITE_DBCONFIG_ENABLE_QPSG 1007
#define SQLITE_DBCONFIG_ENABLE_TRIGGER 1003
#define SQLITE_DBCONFIG_ENABLE_VIEW 1015
#define SQLITE_DBCONFIG_FP_DIGITS 1023
#define SQLITE_DBCONFIG_LEGACY_ALTER_TABLE 1012
#define SQLITE_DBCONFIG_LEGACY_FILE_FORMAT 1016
#define SQLITE_DBCONFIG_LOOKASIDE 1001
#define SQLITE_DBCONFIG_MAINDBNAME 1000
#define SQLITE_DBCONFIG_MAX 1024
#define SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE 1006
#define SQLITE_DBCONFIG_RESET_DATABASE 1009
#define SQLITE_DBCONFIG_REVERSE_SCANORDER 1019
#define SQLITE_DBCONFIG_STMT_SCANSTATUS 1018
#define SQLITE_DBCONFIG_TRIGGER_EQP 1008
#define SQLITE_DBCONFIG_TRUSTED_SCHEMA 1017
#define SQLITE_DBCONFIG_VDBE_TRACE 1024
#define SQLITE_DBCONFIG_WRITABLE_SCHEMA 1011
#define SQLITE_DBSTATUS_CACHE_HIT 7
#define SQLITE_DBSTATUS_CACHE_MISS 8
#define SQLITE_DBSTATUS_CACHE_SPILL 12
#define SQLITE_DBSTATUS_CACHE_USED 1
#define SQLITE_DBSTATUS_CACHE_USED_SHARED 11
#define SQLITE_DBSTATUS_CACHE_WRITE 9
#define SQLITE_DBSTATUS_DEFERRED_FKS 10
#define SQLITE_DBSTATUS_LOOKASIDE_HIT 4
#define SQLITE_DBSTATUS_LOOKASIDE_MISS_FULL 6
#define SQLITE_DBSTATUS_LOOKASIDE_MISS_SIZE 5
#define SQLITE_DBSTATUS_LOOKASIDE_USED 0
#define SQLITE_DBSTATUS_MAX 13
#define SQLITE_DBSTATUS_SCHEMA_USED 2
#define SQLITE_DBSTATUS_STMT_USED 3
#define SQLITE_DBSTATUS_TEMPBUF_SPILL 13
#define SQLITE_DETERMINISTIC 2048
#define SQLITE_DIRECTONLY 524288
#define SQLITE_DONE 101
#define SQLITE_EMPTY 16
#define SQLITE_ERROR 1
#define SQLITE_ERROR_KEY 1281
#define SQLITE_ERROR_MISSING_COLLSEQ 257
#define SQLITE_ERROR_RESERVESIZE 1025
#define SQLITE_ERROR_RETRY 513
#define SQLITE_ERROR_SNAPSHOT 769
#define SQLITE_ERROR_UNABLE 1537
#define SQLITE_FLOAT 2
#define SQLITE_FORMAT 24
#define SQLITE_FULL 13
#define SQLITE_INNOCUOUS 0x200000
#define SQLITE_INTEGER 1
#define SQLITE_INTERNAL 2
#define SQLITE_INTERRUPT 9
#define SQLITE_IOERR 10
#define SQLITE_IOERR_ACCESS 3338
#define SQLITE_IOERR_AUTH 7178
#define SQLITE_IOERR_BADKEY 8970
#define SQLITE_IOERR_BEGIN_ATOMIC 7434
#define SQLITE_IOERR_BLOCKED 2826
#define SQLITE_IOERR_CHECKRESERVEDLOCK 3594
#define SQLITE_IOERR_CLOSE 4106
#define SQLITE_IOERR_CODEC 9226
#define SQLITE_IOERR_COMMIT_ATOMIC 7690
#define SQLITE_IOERR_CONVPATH 6666
#define SQLITE_IOERR_CORRUPTFS 8458
#define SQLITE_IOERR_DATA 8202
#define SQLITE_IOERR_DELETE 2570
#define SQLITE_IOERR_DELETE_NOENT 5898
#define SQLITE_IOERR_DIR_CLOSE 4362
#define SQLITE_IOERR_DIR_FSYNC 1290
#define SQLITE_IOERR_FSTAT 1802
#define SQLITE_IOERR_FSYNC 1034
#define SQLITE_IOERR_GETTEMPPATH 6410
#define SQLITE_IOERR_IN_PAGE 8714
#define SQLITE_IOERR_LOCK 3850
#define SQLITE_IOERR_MMAP 6154
#define SQLITE_IOERR_NOMEM 3082
#define SQLITE_IOERR_NOMEM_BKPT 3082
#define SQLITE_IOERR_RDLOCK 2314
#define SQLITE_IOERR_READ 266
#define SQLITE_IOERR_ROLLBACK_ATOMIC 7946
#define SQLITE_IOERR_SEEK 5642
#define SQLITE_IOERR_SHMLOCK 5130
#define SQLITE_IOERR_SHMMAP 5386
#define SQLITE_IOERR_SHMOPEN 4618
#define SQLITE_IOERR_SHMSIZE 4874
#define SQLITE_IOERR_SHORT_READ 522
#define SQLITE_IOERR_TRUNCATE 1546
#define SQLITE_IOERR_UNLOCK 2058
#define SQLITE_IOERR_VNODE 6922
#define SQLITE_IOERR_WRITE 778
#define SQLITE_LIMIT_ATTACHED 7
#define SQLITE_LIMIT_COLUMN 2
#define SQLITE_LIMIT_COMPOUND_SELECT 4
#define SQLITE_LIMIT_CTES 15
#define SQLITE_LIMIT_EXPR_DEPTH 3
#define SQLITE_LIMIT_FUNCTION_ARG 6
#define SQLITE_LIMIT_LENGTH 0
#define SQLITE_LIMIT_LIKE_PATTERN_LENGTH 8
#define SQLITE_LIMIT_PARSER_DEPTH 12
#define SQLITE_LIMIT_SCHEMA 13
#define SQLITE_LIMIT_SQL_LENGTH 1
#define SQLITE_LIMIT_TRIGGER_DEPTH 10
#define SQLITE_LIMIT_TRIGGER_STEPS 14
#define SQLITE_LIMIT_VARIABLE_NUMBER 9
#define SQLITE_LIMIT_VDBE_OP 5
#define SQLITE_LIMIT_WORKER_THREADS 11
#define SQLITE_LOCKED 6
#define SQLITE_LOCKED_SHAREDCACHE 262
#define SQLITE_LOCKED_VTAB 518
#define SQLITE_MISMATCH 20
#define SQLITE_MISUSE 21
#define SQLITE_MISUSE_BKPT 25673
#define SQLITE_NOLFS 22
#define SQLITE_NOMEM 7
#define SQLITE_NOMEM_BKPT 7
#define SQLITE_NOTADB 26
#define SQLITE_NOTFOUND 12
#define SQLITE_NOTICE 27
#define SQLITE_NOTICE_RBU 795
#define SQLITE_NOTICE_RECOVER_ROLLBACK 539
#define SQLITE_NOTICE_RECOVER_WAL 283
#define SQLITE_NULL 5
#define SQLITE_OK 0
#define SQLITE_OK_LOAD_PERMANENTLY 256
#define SQLITE_OK_SYMLINK 512
#define SQLITE_OPEN_AUTOPROXY 32
#define SQLITE_OPEN_CREATE 4
#define SQLITE_OPEN_DELETEONCLOSE 8
#define SQLITE_OPEN_EXCLUSIVE 16
#define SQLITE_OPEN_EXRESCODE 0x2000000
#define SQLITE_OPEN_FULLMUTEX 65536
#define SQLITE_OPEN_MAIN_DB 256
#define SQLITE_OPEN_MAIN_JOURNAL 2048
#define SQLITE_OPEN_MASTER_JOURNAL 16384
#define SQLITE_OPEN_MEMORY 128
#define SQLITE_OPEN_NOFOLLOW 0x1000000
#define SQLITE_OPEN_NOMUTEX 32768
#define SQLITE_OPEN_PRIVATECACHE 262144
#define SQLITE_OPEN_READONLY 1
#define SQLITE_OPEN_READWRITE 2
#define SQLITE_OPEN_SHAREDCACHE 131072
#define SQLITE_OPEN_SUBJOURNAL 8192
#define SQLITE_OPEN_SUPER_JOURNAL 16384
#define SQLITE_OPEN_TEMP_DB 512
#define SQLITE_OPEN_TEMP_JOURNAL 4096
#define SQLITE_OPEN_TRANSIENT_DB 1024
#define SQLITE_OPEN_URI 64
#define SQLITE_OPEN_WAL 524288
#define SQLITE_PERM 3
#define SQLITE_PREPARE_DONT_LOG 16
#define SQLITE_PREPARE_FROM_DDL 32
#define SQLITE_PREPARE_MASK 63
#define SQLITE_PREPARE_NORMALIZE 2
#define SQLITE_PREPARE_NO_VTAB 4
#define SQLITE_PREPARE_PERSISTENT 1
#define SQLITE_PREPARE_SAVESQL 128
#define SQLITE_PROTOCOL 15
#define SQLITE_RANGE 25
#define SQLITE_READONLY 8
#define SQLITE_READONLY_CANTINIT 1288
#define SQLITE_READONLY_CANTLOCK 520
#define SQLITE_READONLY_DBMOVED 1032
#define SQLITE_READONLY_DIRECTORY 1544
#define SQLITE_READONLY_RECOVERY 264
#define SQLITE_READONLY_ROLLBACK 776
#define SQLITE_ROW 100
#define SQLITE_SCHEMA 17
#define SQLITE_STATIC 0
#define SQLITE_STATUS_MALLOC_COUNT 9
#define SQLITE_STATUS_MALLOC_SIZE 5
#define SQLITE_STATUS_MEMORY_USED 0
#define SQLITE_STATUS_PAGECACHE_OVERFLOW 2
#define SQLITE_STATUS_PAGECACHE_SIZE 7
#define SQLITE_STATUS_PAGECACHE_USED 1
#define SQLITE_STATUS_PARSER_STACK 6
#define SQLITE_STATUS_SCRATCH_OVERFLOW 4
#define SQLITE_STATUS_SCRATCH_SIZE 8
#define SQLITE_STATUS_SCRATCH_USED 3
#define SQLITE_STMTSTATUS_AUTOINDEX 3
#define SQLITE_STMTSTATUS_FILTER_HIT 8
#define SQLITE_STMTSTATUS_FILTER_MISS 7
#define SQLITE_STMTSTATUS_FULLSCAN_STEP 1
#define SQLITE_STMTSTATUS_MEMUSED 99
#define SQLITE_STMTSTATUS_REPREPARE 5
#define SQLITE_STMTSTATUS_RUN 6
#define SQLITE_STMTSTATUS_SORT 2
#define SQLITE_STMTSTATUS_VM_STEP 4
#define SQLITE_TEXT 3
#define SQLITE_TOOBIG 18
#define SQLITE_TRANSIENT (-1)
#define SQLITE_TXN_NONE 0
#define SQLITE_TXN_READ 1
#define SQLITE_TXN_WRITE 2
#define SQLITE_UTF8 1
#define SQLITE_UTF8_ZT 16
#define SQLITE_WARNING 28
#define SQLITE_WARNING_AUTOINDEX 284

extern U0 SqInitTables();
extern U8 *sqlite3_aggregate_context(Csqlite3_context *p, I32 nByte);
extern I32 sqlite3_auto_extension(U0 (*xInit)());
extern I32 sqlite3_autovacuum_pages(Csqlite3 *db, U32 (*xCallback)(U8 *p0,U8 *p1,U32 p2,U32 p3,U32 p4), U8 *pArg, U0 (*xDestructor)(U8 *p0));
extern I32 sqlite3_backup_finish(Csqlite3_backup *p);
extern Csqlite3_backup *sqlite3_backup_init(Csqlite3 *pDestDb, U8 *zDestDb, Csqlite3 *pSrcDb, U8 *zSrcDb);
extern I32 sqlite3_backup_pagecount(Csqlite3_backup *p);
extern I32 sqlite3_backup_remaining(Csqlite3_backup *p);
extern I32 sqlite3_backup_step(Csqlite3_backup *p, I32 nPage);
extern I32 sqlite3_bind_blob(Csqlite3_stmt *pStmt, I32 i, U8 *zData, I32 nData, U0 (*xDel)(U8 *p0));
extern I32 sqlite3_bind_blob64(Csqlite3_stmt *pStmt, I32 i, U8 *zData, U64 nData, U0 (*xDel)(U8 *p0));
extern I32 sqlite3_bind_double(Csqlite3_stmt *pStmt, I32 i, F64 rValue);
extern I32 sqlite3_bind_int(Csqlite3_stmt *p, I32 i, I32 iValue);
extern I32 sqlite3_bind_int64(Csqlite3_stmt *pStmt, I32 i, I64 iValue);
extern I32 sqlite3_bind_null(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_bind_parameter_count(Csqlite3_stmt *pStmt);
extern I32 sqlite3_bind_parameter_index(Csqlite3_stmt *pStmt, U8 *zName);
extern U8 *sqlite3_bind_parameter_name(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_bind_pointer(Csqlite3_stmt *pStmt, I32 i, U8 *pPtr, U8 *zPTtype, U0 (*xDestructor)(U8 *p0));
extern I32 sqlite3_bind_text(Csqlite3_stmt *pStmt, I32 i, U8 *zData, I32 nData, U0 (*xDel)(U8 *p0));
extern I32 sqlite3_bind_text64(Csqlite3_stmt *pStmt, I32 i, U8 *zData, U64 nData, U0 (*xDel)(U8 *p0), U8 enc);
extern I32 sqlite3_bind_value(Csqlite3_stmt *pStmt, I32 i, CMem *pValue);
extern I32 sqlite3_bind_zeroblob(Csqlite3_stmt *pStmt, I32 i, I32 n);
extern I32 sqlite3_bind_zeroblob64(Csqlite3_stmt *pStmt, I32 i, U64 n);
extern I32 sqlite3_busy_handler(Csqlite3 *db, I32 (*xBusy)(U8 *p0,I32 p1), U8 *pArg);
extern I32 sqlite3_busy_timeout(Csqlite3 *db, I32 ms);
extern I32 sqlite3_cancel_auto_extension(U0 (*xInit)());
extern I32 sqlite3_changes(Csqlite3 *db);
extern I64 sqlite3_changes64(Csqlite3 *db);
extern I32 sqlite3_clear_bindings(Csqlite3_stmt *pStmt);
extern I32 sqlite3_close(Csqlite3 *db);
extern I32 sqlite3_close_v2(Csqlite3 *db);
extern I32 sqlite3_collation_needed(Csqlite3 *db, U8 *pCollNeededArg, U0 (*xCollNeeded)(U8 *p0, Csqlite3 *p1,I32 p2,U8 *p3));
extern U8 *sqlite3_column_blob(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_column_bytes(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_column_bytes16(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_column_count(Csqlite3_stmt *pStmt);
extern U8 *sqlite3_column_decltype(Csqlite3_stmt *pStmt, I32 N);
extern F64 sqlite3_column_double(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_column_int(Csqlite3_stmt *pStmt, I32 i);
extern I64 sqlite3_column_int64(Csqlite3_stmt *pStmt, I32 i);
extern U8 *sqlite3_column_name(Csqlite3_stmt *pStmt, I32 N);
extern U8 *sqlite3_column_text(Csqlite3_stmt *pStmt, I32 i);
extern I32 sqlite3_column_type(Csqlite3_stmt *pStmt, I32 i);
extern CMem *sqlite3_column_value(Csqlite3_stmt *pStmt, I32 i);
extern U8 *sqlite3_commit_hook(Csqlite3 *db, I32 (*xCallback)(U8 *p0), U8 *pArg);
extern I32 sqlite3_config(I32 op, ...);
extern Csqlite3 *sqlite3_context_db_handle(Csqlite3_context *p);
extern I32 sqlite3_create_collation(Csqlite3 *db, U8 *zName, I32 enc, U8 *pCtx, I32 (*xCompare)(U8 *p0, I32 p1,U8 *p2,I32 p3,U8 *p4));
extern I32 sqlite3_create_collation_v2(Csqlite3 *db, U8 *zName, I32 enc, U8 *pCtx, I32 (*xCompare)(U8 *p0, I32 p1,U8 *p2,I32 p3,U8 *p4), U0 (*xDel)(U8 *p0));
extern U8 *sqlite3_create_filename(U8 *zDatabase, U8 *zJournal, U8 *zWal, I32 nParam, U8 **azParam);
extern I32 sqlite3_create_function(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p, U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1, CMem **p2), U0 (*xFinal)(Csqlite3_context *p0));
extern I32 sqlite3_create_function_v2(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p, U0 (*xSFunc)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xStep)(Csqlite3_context *p0,I32 p1, CMem **p2), U0 (*xFinal)(Csqlite3_context *p0), U0 (*xDestroy)(U8 *p0));
extern I32 sqlite3_create_window_function(Csqlite3 *db, U8 *zFunc, I32 nArg, I32 enc, U8 *p, U0 (*xStep)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xFinal)(Csqlite3_context *p0), U0 (*xValue)(Csqlite3_context *p0), U0 (*xInverse)(Csqlite3_context *p0,I32 p1,CMem **p2), U0 (*xDestroy)(U8 *p0));
extern I32 sqlite3_data_count(Csqlite3_stmt *pStmt);
extern Csqlite3_file *sqlite3_database_file_object(U8 *zName);
extern I32 sqlite3_db_cacheflush(Csqlite3 *db);
extern I32 sqlite3_db_config(Csqlite3 *db, I32 op, ...);
extern U8 *sqlite3_db_filename(Csqlite3 *db, U8 *zDbName);
extern Csqlite3 *sqlite3_db_handle(Csqlite3_stmt *pStmt);
extern Csqlite3_mutex *sqlite3_db_mutex(Csqlite3 *db);
extern U8 *sqlite3_db_name(Csqlite3 *db, I32 N);
extern I32 sqlite3_db_readonly(Csqlite3 *db, U8 *zDbName);
extern I32 sqlite3_db_release_memory(Csqlite3 *db);
extern I32 sqlite3_db_status(Csqlite3 *db, I32 op, I32 *pCurrent, I32 *pHighwtr, I32 resetFlag);
extern I32 sqlite3_db_status64(Csqlite3 *db, I32 op, I64 *pCurrent, I64 *pHighwtr, I32 resetFlag);
extern I32 sqlite3_errcode(Csqlite3 *db);
extern U8 *sqlite3_errmsg(Csqlite3 *db);
extern I32 sqlite3_error_offset(Csqlite3 *db);
extern U8 *sqlite3_errstr(I32 rc);
extern I32 sqlite3_exec(Csqlite3 *db, U8 *zSql, I32 (*xCallback)(U8 *p0,I32 p1,U8 **p2,U8 **p3), U8 *pArg, U8 **pzErrMsg);
extern U8 *sqlite3_expanded_sql(Csqlite3_stmt *pStmt);
extern I32 sqlite3_extended_errcode(Csqlite3 *db);
extern I32 sqlite3_extended_result_codes(Csqlite3 *db, I32 onoff);
extern I32 sqlite3_file_control(Csqlite3 *db, U8 *zDbName, I32 op, U8 *pArg);
extern U8 *sqlite3_filename_database(U8 *zFilename);
extern U8 *sqlite3_filename_journal(U8 *zFilename);
extern U8 *sqlite3_filename_wal(U8 *zFilename);
extern I32 sqlite3_finalize(Csqlite3_stmt *pStmt);
extern U0 sqlite3_free(U8 *p);
extern U0 sqlite3_free_filename(U8 *p);
extern I32 sqlite3_get_autocommit(Csqlite3 *db);
extern U8 *sqlite3_get_auxdata(Csqlite3_context *pCtx, I32 iArg);
extern U8 *sqlite3_get_clientdata(Csqlite3 *db, U8 *zName);
extern I64 sqlite3_hard_heap_limit64(I64 n);
extern I32 sqlite3_initialize();
extern U0 sqlite3_interrupt(Csqlite3 *db);
extern I32 sqlite3_is_interrupted(Csqlite3 *db);
extern I32 sqlite3_keyword_check(U8 *zName, I32 nName);
extern I32 sqlite3_keyword_count();
extern I32 sqlite3_keyword_name(I32 i, U8 **pzName, I32 *pnName);
extern I64 sqlite3_last_insert_rowid(Csqlite3 *db);
extern U8 *sqlite3_libversion();
extern I32 sqlite3_libversion_number();
extern I32 sqlite3_limit(Csqlite3 *db, I32 limitId, I32 newLimit);
extern U0 sqlite3_log(I32 iErrCode, U8 *zFormat, ...);
extern U8 *sqlite3_malloc(I32 n);
extern U8 *sqlite3_malloc64(U64 n);
extern I64 sqlite3_memory_highwater(I32 resetFlag);
extern I64 sqlite3_memory_used();
extern U8 *sqlite3_mprintf(U8 *zFormat, ...);
extern U64 sqlite3_msize(U8 *p);
extern Csqlite3_stmt *sqlite3_next_stmt(Csqlite3 *pDb, Csqlite3_stmt *pStmt);
extern I32 sqlite3_open(U8 *zFilename, Csqlite3 **ppDb);
extern I32 sqlite3_open_v2(U8 *filename, Csqlite3 **ppDb, I32 flags, U8 *zVfs);
extern I32 sqlite3_os_end();
extern I32 sqlite3_os_init();
extern I32 sqlite3_overload_function(Csqlite3 *db, U8 *zName, I32 nArg);
extern I32 sqlite3_prepare(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail);
extern I32 sqlite3_prepare_v2(Csqlite3 *db, U8 *zSql, I32 nBytes, Csqlite3_stmt **ppStmt, U8 **pzTail);
extern I32 sqlite3_prepare_v3(Csqlite3 *db, U8 *zSql, I32 nBytes, U32 prepFlags, Csqlite3_stmt **ppStmt, U8 **pzTail);
extern U0 sqlite3_randomness(I32 N, U8 *pBuf);
extern U8 *sqlite3_realloc(U8 *pOld, I32 n);
extern U8 *sqlite3_realloc64(U8 *pOld, U64 n);
extern I32 sqlite3_release_memory(I32 n);
extern I32 sqlite3_reset(Csqlite3_stmt *pStmt);
extern U0 sqlite3_reset_auto_extension();
extern U0 sqlite3_result_blob(Csqlite3_context *pCtx, U8 *z, I32 n, U0 (*xDel)(U8 *p0));
extern U0 sqlite3_result_blob64(Csqlite3_context *pCtx, U8 *z, U64 n, U0 (*xDel)(U8 *p0));
extern U0 sqlite3_result_double(Csqlite3_context *pCtx, F64 rVal);
extern U0 sqlite3_result_error(Csqlite3_context *pCtx, U8 *z, I32 n);
extern U0 sqlite3_result_error_code(Csqlite3_context *pCtx, I32 errCode);
extern U0 sqlite3_result_error_nomem(Csqlite3_context *pCtx);
extern U0 sqlite3_result_error_toobig(Csqlite3_context *pCtx);
extern U0 sqlite3_result_int(Csqlite3_context *pCtx, I32 iVal);
extern U0 sqlite3_result_int64(Csqlite3_context *pCtx, I64 iVal);
extern U0 sqlite3_result_null(Csqlite3_context *pCtx);
extern U0 sqlite3_result_pointer(Csqlite3_context *pCtx, U8 *pPtr, U8 *zPType, U0 (*xDestructor)(U8 *p0));
extern U0 sqlite3_result_str(Csqlite3_context *pCtx, Csqlite3_str *pStr, I32 eOwn);
extern U0 sqlite3_result_subtype(Csqlite3_context *pCtx, U32 eSubtype);
extern U0 sqlite3_result_text(Csqlite3_context *pCtx, U8 *z, I32 n, U0 (*xDel)(U8 *p0));
extern U0 sqlite3_result_text64(Csqlite3_context *pCtx, U8 *z, U64 n, U0 (*xDel)(U8 *p0), U8 enc);
extern U0 sqlite3_result_value(Csqlite3_context *pCtx, CMem *pValue);
extern U0 sqlite3_result_zeroblob(Csqlite3_context *pCtx, I32 n);
extern I32 sqlite3_result_zeroblob64(Csqlite3_context *pCtx, U64 n);
extern U8 *sqlite3_rollback_hook(Csqlite3 *db, U0 (*xCallback)(U8 *p0), U8 *pArg);
extern U0 sqlite3_set_auxdata(Csqlite3_context *pCtx, I32 iArg, U8 *pAux, U0 (*xDelete)(U8 *p0));
extern I32 sqlite3_set_clientdata(Csqlite3 *db, U8 *zName, U8 *pData, U0 (*xDestructor)(U8 *p0));
extern I32 sqlite3_set_errmsg(Csqlite3 *db, I32 errcode, U8 *zMsg);
extern U0 sqlite3_set_last_insert_rowid(Csqlite3 *db, I64 iRowid);
extern I32 sqlite3_setlk_timeout(Csqlite3 *db, I32 ms, I32 flags);
extern I32 sqlite3_shutdown();
extern I32 sqlite3_sleep(I32 ms);
extern U8 *sqlite3_snprintf(I32 n, U8 *zBuf, U8 *zFormat, ...);
extern U0 sqlite3_soft_heap_limit(I32 n);
extern I64 sqlite3_soft_heap_limit64(I64 n);
extern U8 *sqlite3_sourceid();
extern U8 *sqlite3_sql(Csqlite3_stmt *pStmt);
extern I32 sqlite3_status(I32 op, I32 *pCurrent, I32 *pHighwater, I32 resetFlag);
extern I32 sqlite3_status64(I32 op, I64 *pCurrent, I64 *pHighwater, I32 resetFlag);
extern I32 sqlite3_step(Csqlite3_stmt *pStmt);
extern I32 sqlite3_stmt_busy(Csqlite3_stmt *pStmt);
extern I32 sqlite3_stmt_explain(Csqlite3_stmt *pStmt, I32 eMode);
extern I32 sqlite3_stmt_isexplain(Csqlite3_stmt *pStmt);
extern I32 sqlite3_stmt_readonly(Csqlite3_stmt *pStmt);
extern I32 sqlite3_stmt_status(Csqlite3_stmt *pStmt, I32 op, I32 resetFlag);
extern U0 sqlite3_str_append(Csqlite3_str *p, U8 *z, I32 N);
extern U0 sqlite3_str_appendall(Csqlite3_str *p, U8 *z);
extern U0 sqlite3_str_appendchar(Csqlite3_str *p, I32 N, U8 c);
extern U0 sqlite3_str_appendf(Csqlite3_str *p, U8 *zFormat, ...);
extern I32 sqlite3_str_errcode(Csqlite3_str *p);
extern U8 *sqlite3_str_finish(Csqlite3_str *p);
extern U0 sqlite3_str_free(Csqlite3_str *p);
extern I32 sqlite3_str_length(Csqlite3_str *p);
extern Csqlite3_str *sqlite3_str_new(Csqlite3 *db);
extern U0 sqlite3_str_reset(Csqlite3_str *p);
extern U0 sqlite3_str_truncate(Csqlite3_str *p, I32 N);
extern U8 *sqlite3_str_value(Csqlite3_str *p);
extern U0 sqlite3_str_vappendf(Csqlite3_str *pAccum, U8 *fmt, I64 *ap);
extern I32 sqlite3_strglob(U8 *zGlobPattern, U8 *zString);
extern I32 sqlite3_stricmp(U8 *zLeft, U8 *zRight);
extern I32 sqlite3_strlike(U8 *zPattern, U8 *zStr, U32 esc);
extern I32 sqlite3_strnicmp(U8 *zLeft, U8 *zRight, I32 N);
extern I32 sqlite3_system_errno(Csqlite3 *db);
extern I32 sqlite3_table_column_metadata(Csqlite3 *db, U8 *zDbName, U8 *zTableName, U8 *zColumnName, U8 **pzDataType, U8 **pzCollSeq, I32 *pNotNull, I32 *pPrimaryKey, I32 *pAutoinc);
extern I32 sqlite3_test_control(I32 op, ...);
extern I32 sqlite3_threadsafe();
extern I32 sqlite3_total_changes(Csqlite3 *db);
extern I64 sqlite3_total_changes64(Csqlite3 *db);
extern I32 sqlite3_txn_state(Csqlite3 *db, U8 *zSchema);
extern U8 *sqlite3_update_hook(Csqlite3 *db, U0 (*xCallback)(U8 *p0,I32 p1,U8 *p2,U8 *p3,I64 p4), U8 *pArg);
extern I32 sqlite3_uri_boolean(U8 *zFilename, U8 *zParam, I32 bDflt);
extern I64 sqlite3_uri_int64(U8 *zFilename, U8 *zParam, I64 bDflt);
extern U8 *sqlite3_uri_key(U8 *zFilename, I32 N);
extern U8 *sqlite3_uri_parameter(U8 *zFilename, U8 *zParam);
extern U8 *sqlite3_user_data(Csqlite3_context *p);
extern U8 *sqlite3_value_blob(CMem *pVal);
extern I32 sqlite3_value_bytes(CMem *pVal);
extern I32 sqlite3_value_bytes16(CMem *pVal);
extern F64 sqlite3_value_double(CMem *pVal);
extern CMem *sqlite3_value_dup(CMem *pOrig);
extern I32 sqlite3_value_encoding(CMem *pVal);
extern U0 sqlite3_value_free(CMem *pOld);
extern I32 sqlite3_value_frombind(CMem *pVal);
extern I32 sqlite3_value_int(CMem *pVal);
extern I64 sqlite3_value_int64(CMem *pVal);
extern I32 sqlite3_value_nochange(CMem *pVal);
extern I32 sqlite3_value_numeric_type(CMem *pVal);
extern U8 *sqlite3_value_pointer(CMem *pVal, U8 *zPType);
extern U32 sqlite3_value_subtype(CMem *pVal);
extern U8 *sqlite3_value_text(CMem *pVal);
extern I32 sqlite3_value_type(CMem *pVal);
extern Csqlite3_vfs *sqlite3_vfs_find(U8 *zVfs);
extern I32 sqlite3_vfs_register(Csqlite3_vfs *pVfs, I32 makeDflt);
extern I32 sqlite3_vfs_unregister(Csqlite3_vfs *pVfs);
extern U8 *sqlite3_vmprintf(U8 *zFormat, I64 *ap);
extern U8 *sqlite3_vsnprintf(I32 n, U8 *zBuf, U8 *zFormat, I64 *ap);
extern I32 sqlite3_vtab_in_first(CMem *pVal, CMem **ppOut);
extern I32 sqlite3_vtab_in_next(CMem *pVal, CMem **ppOut);
extern I32 sqlite3_vtab_nochange(Csqlite3_context *p);
extern I32 sqlite3_wal_autocheckpoint(Csqlite3 *db, I32 nFrame);
extern I32 sqlite3_wal_checkpoint(Csqlite3 *db, U8 *zDb);
extern I32 sqlite3_wal_checkpoint_v2(Csqlite3 *db, U8 *zDb, I32 eMode, I32 *pnLog, I32 *pnCkpt);
extern U8 *sqlite3_wal_hook(Csqlite3 *db, I32 (*xCallback)(U8 *p0,Csqlite3 *p1,U8 *p2,I32 p3), U8 *pArg);

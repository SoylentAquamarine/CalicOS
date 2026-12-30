//Init.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U0 SqInit_MemJournalMethods()
{
  MemSet(&MemJournalMethods,0,sizeof(Csqlite3_io_methods));
  MemJournalMethods.iVersion = 1;
  MemJournalMethods.xClose = &memjrnlClose;
  MemJournalMethods.xRead = &memjrnlRead;
  MemJournalMethods.xWrite = &memjrnlWrite;
  MemJournalMethods.xTruncate = &memjrnlTruncate;
  MemJournalMethods.xSync = &memjrnlSync;
  MemJournalMethods.xFileSize = &memjrnlFileSize;
}

U0 SqInit_aPragmaName()
{
  MemSet(aPragmaName,0,60*sizeof(CPragmaName));
  aPragmaName[0].zName = "analysis_limit";
  aPragmaName[0].ePragTyp = PragTyp_ANALYSIS_LIMIT;
  aPragmaName[0].mPragFlg = PragFlg_Result0;
  aPragmaName[1].zName = "application_id";
  aPragmaName[1].ePragTyp = PragTyp_HEADER_VALUE;
  aPragmaName[1].mPragFlg = PragFlg_NoColumns1 | PragFlg_Result0;
  aPragmaName[1].iArg = BTREE_APPLICATION_ID;
  aPragmaName[2].zName = "auto_vacuum";
  aPragmaName[2].ePragTyp = PragTyp_AUTO_VACUUM;
  aPragmaName[2].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq | PragFlg_NoColumns1;
  aPragmaName[3].zName = "automatic_index";
  aPragmaName[3].ePragTyp = PragTyp_FLAG;
  aPragmaName[3].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[3].iArg = SQLITE_AutoIndex;
  aPragmaName[4].zName = "busy_timeout";
  aPragmaName[4].ePragTyp = PragTyp_BUSY_TIMEOUT;
  aPragmaName[4].mPragFlg = PragFlg_Result0;
  aPragmaName[4].iPragCName = 56;
  aPragmaName[4].nPragCName = 1;
  aPragmaName[5].zName = "cache_size";
  aPragmaName[5].ePragTyp = PragTyp_CACHE_SIZE;
  aPragmaName[5].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq | PragFlg_NoColumns1;
  aPragmaName[6].zName = "cache_spill";
  aPragmaName[6].ePragTyp = PragTyp_CACHE_SPILL;
  aPragmaName[6].mPragFlg = PragFlg_Result0 | PragFlg_SchemaReq | PragFlg_NoColumns1;
  aPragmaName[7].zName = "case_sensitive_like";
  aPragmaName[7].ePragTyp = PragTyp_CASE_SENSITIVE_LIKE;
  aPragmaName[7].mPragFlg = PragFlg_NoColumns;
  aPragmaName[8].zName = "cell_size_check";
  aPragmaName[8].ePragTyp = PragTyp_FLAG;
  aPragmaName[8].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[8].iArg = SQLITE_CellSizeCk;
  aPragmaName[9].zName = "checkpoint_fullfsync";
  aPragmaName[9].ePragTyp = PragTyp_FLAG;
  aPragmaName[9].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[9].iArg = SQLITE_CkptFullFSync;
  aPragmaName[10].zName = "collation_list";
  aPragmaName[10].ePragTyp = PragTyp_COLLATION_LIST;
  aPragmaName[10].mPragFlg = PragFlg_Result0;
  aPragmaName[10].iPragCName = 33;
  aPragmaName[10].nPragCName = 2;
  aPragmaName[11].zName = "count_changes";
  aPragmaName[11].ePragTyp = PragTyp_FLAG;
  aPragmaName[11].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[11].iArg = SQLITE_CountRows;
  aPragmaName[12].zName = "data_version";
  aPragmaName[12].ePragTyp = PragTyp_HEADER_VALUE;
  aPragmaName[12].mPragFlg = PragFlg_ReadOnly | PragFlg_Result0;
  aPragmaName[12].iArg = BTREE_DATA_VERSION;
  aPragmaName[13].zName = "database_list";
  aPragmaName[13].ePragTyp = PragTyp_DATABASE_LIST;
  aPragmaName[13].mPragFlg = PragFlg_Result0;
  aPragmaName[13].iPragCName = 50;
  aPragmaName[13].nPragCName = 3;
  aPragmaName[14].zName = "defer_foreign_keys";
  aPragmaName[14].ePragTyp = PragTyp_FLAG;
  aPragmaName[14].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[14].iArg = SQLITE_DeferFKs;
  aPragmaName[15].zName = "empty_result_callbacks";
  aPragmaName[15].ePragTyp = PragTyp_FLAG;
  aPragmaName[15].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[15].iArg = SQLITE_NullCallback;
  aPragmaName[16].zName = "foreign_key_check";
  aPragmaName[16].ePragTyp = PragTyp_FOREIGN_KEY_CHECK;
  aPragmaName[16].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[16].iPragCName = 43;
  aPragmaName[16].nPragCName = 4;
  aPragmaName[17].zName = "foreign_key_list";
  aPragmaName[17].ePragTyp = PragTyp_FOREIGN_KEY_LIST;
  aPragmaName[17].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[17].nPragCName = 8;
  aPragmaName[18].zName = "foreign_keys";
  aPragmaName[18].ePragTyp = PragTyp_FLAG;
  aPragmaName[18].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[18].iArg = SQLITE_ForeignKeys;
  aPragmaName[19].zName = "freelist_count";
  aPragmaName[19].ePragTyp = PragTyp_HEADER_VALUE;
  aPragmaName[19].mPragFlg = PragFlg_ReadOnly | PragFlg_Result0;
  aPragmaName[20].zName = "full_column_names";
  aPragmaName[20].ePragTyp = PragTyp_FLAG;
  aPragmaName[20].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[20].iArg = SQLITE_FullColNames;
  aPragmaName[21].zName = "fullfsync";
  aPragmaName[21].ePragTyp = PragTyp_FLAG;
  aPragmaName[21].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[21].iArg = SQLITE_FullFSync;
  aPragmaName[22].zName = "function_list";
  aPragmaName[22].ePragTyp = PragTyp_FUNCTION_LIST;
  aPragmaName[22].mPragFlg = PragFlg_Result0;
  aPragmaName[22].iPragCName = 15;
  aPragmaName[22].nPragCName = 6;
  aPragmaName[23].zName = "hard_heap_limit";
  aPragmaName[23].ePragTyp = PragTyp_HARD_HEAP_LIMIT;
  aPragmaName[23].mPragFlg = PragFlg_Result0;
  aPragmaName[24].zName = "ignore_check_constraints";
  aPragmaName[24].ePragTyp = PragTyp_FLAG;
  aPragmaName[24].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[24].iArg = SQLITE_IgnoreChecks;
  aPragmaName[25].zName = "incremental_vacuum";
  aPragmaName[25].ePragTyp = PragTyp_INCREMENTAL_VACUUM;
  aPragmaName[25].mPragFlg = PragFlg_NeedSchema | PragFlg_NoColumns;
  aPragmaName[26].zName = "index_info";
  aPragmaName[26].ePragTyp = PragTyp_INDEX_INFO;
  aPragmaName[26].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[26].iPragCName = 27;
  aPragmaName[26].nPragCName = 3;
  aPragmaName[27].zName = "index_list";
  aPragmaName[27].ePragTyp = PragTyp_INDEX_LIST;
  aPragmaName[27].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[27].iPragCName = 33;
  aPragmaName[27].nPragCName = 5;
  aPragmaName[28].zName = "index_xinfo";
  aPragmaName[28].ePragTyp = PragTyp_INDEX_INFO;
  aPragmaName[28].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[28].iPragCName = 27;
  aPragmaName[28].nPragCName = 6;
  aPragmaName[28].iArg = 1;
  aPragmaName[29].zName = "integrity_check";
  aPragmaName[29].ePragTyp = PragTyp_INTEGRITY_CHECK;
  aPragmaName[29].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[30].zName = "journal_mode";
  aPragmaName[30].ePragTyp = PragTyp_JOURNAL_MODE;
  aPragmaName[30].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq;
  aPragmaName[31].zName = "journal_size_limit";
  aPragmaName[31].ePragTyp = PragTyp_JOURNAL_SIZE_LIMIT;
  aPragmaName[31].mPragFlg = PragFlg_Result0 | PragFlg_SchemaReq;
  aPragmaName[32].zName = "legacy_alter_table";
  aPragmaName[32].ePragTyp = PragTyp_FLAG;
  aPragmaName[32].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[32].iArg = SQLITE_LegacyAlter;
  aPragmaName[33].zName = "locking_mode";
  aPragmaName[33].ePragTyp = PragTyp_LOCKING_MODE;
  aPragmaName[33].mPragFlg = PragFlg_Result0 | PragFlg_SchemaReq;
  aPragmaName[34].zName = "max_page_count";
  aPragmaName[34].ePragTyp = PragTyp_PAGE_COUNT;
  aPragmaName[34].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq;
  aPragmaName[35].zName = "mmap_size";
  aPragmaName[35].ePragTyp = PragTyp_MMAP_SIZE;
  aPragmaName[36].zName = "optimize";
  aPragmaName[36].ePragTyp = PragTyp_OPTIMIZE;
  aPragmaName[36].mPragFlg = PragFlg_Result1 | PragFlg_NeedSchema;
  aPragmaName[37].zName = "page_count";
  aPragmaName[37].ePragTyp = PragTyp_PAGE_COUNT;
  aPragmaName[37].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq;
  aPragmaName[38].zName = "page_size";
  aPragmaName[38].ePragTyp = PragTyp_PAGE_SIZE;
  aPragmaName[38].mPragFlg = PragFlg_Result0 | PragFlg_SchemaReq | PragFlg_NoColumns1;
  aPragmaName[39].zName = "pragma_list";
  aPragmaName[39].ePragTyp = PragTyp_PRAGMA_LIST;
  aPragmaName[39].mPragFlg = PragFlg_Result0;
  aPragmaName[39].iPragCName = 9;
  aPragmaName[39].nPragCName = 1;
  aPragmaName[40].zName = "query_only";
  aPragmaName[40].ePragTyp = PragTyp_FLAG;
  aPragmaName[40].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[40].iArg = SQLITE_QueryOnly;
  aPragmaName[41].zName = "quick_check";
  aPragmaName[41].ePragTyp = PragTyp_INTEGRITY_CHECK;
  aPragmaName[41].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[42].zName = "read_uncommitted";
  aPragmaName[42].ePragTyp = PragTyp_FLAG;
  aPragmaName[42].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[42].iArg = SQLITE_ReadUncommit;
  aPragmaName[43].zName = "recursive_triggers";
  aPragmaName[43].ePragTyp = PragTyp_FLAG;
  aPragmaName[43].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[43].iArg = SQLITE_RecTriggers;
  aPragmaName[44].zName = "reverse_unordered_selects";
  aPragmaName[44].ePragTyp = PragTyp_FLAG;
  aPragmaName[44].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[44].iArg = SQLITE_ReverseOrder;
  aPragmaName[45].zName = "schema_version";
  aPragmaName[45].ePragTyp = PragTyp_HEADER_VALUE;
  aPragmaName[45].mPragFlg = PragFlg_NoColumns1 | PragFlg_Result0;
  aPragmaName[45].iArg = BTREE_SCHEMA_VERSION;
  aPragmaName[46].zName = "secure_delete";
  aPragmaName[46].ePragTyp = PragTyp_SECURE_DELETE;
  aPragmaName[46].mPragFlg = PragFlg_Result0;
  aPragmaName[47].zName = "short_column_names";
  aPragmaName[47].ePragTyp = PragTyp_FLAG;
  aPragmaName[47].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[47].iArg = SQLITE_ShortColNames;
  aPragmaName[48].zName = "shrink_memory";
  aPragmaName[48].ePragTyp = PragTyp_SHRINK_MEMORY;
  aPragmaName[48].mPragFlg = PragFlg_NoColumns;
  aPragmaName[49].zName = "soft_heap_limit";
  aPragmaName[49].ePragTyp = PragTyp_SOFT_HEAP_LIMIT;
  aPragmaName[49].mPragFlg = PragFlg_Result0;
  aPragmaName[50].zName = "synchronous";
  aPragmaName[50].ePragTyp = PragTyp_SYNCHRONOUS;
  aPragmaName[50].mPragFlg = PragFlg_NeedSchema | PragFlg_Result0 | PragFlg_SchemaReq | PragFlg_NoColumns1;
  aPragmaName[51].zName = "table_info";
  aPragmaName[51].ePragTyp = PragTyp_TABLE_INFO;
  aPragmaName[51].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[51].iPragCName = 8;
  aPragmaName[51].nPragCName = 6;
  aPragmaName[52].zName = "table_list";
  aPragmaName[52].ePragTyp = PragTyp_TABLE_LIST;
  aPragmaName[52].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1;
  aPragmaName[52].iPragCName = 21;
  aPragmaName[52].nPragCName = 6;
  aPragmaName[53].zName = "table_xinfo";
  aPragmaName[53].ePragTyp = PragTyp_TABLE_INFO;
  aPragmaName[53].mPragFlg = PragFlg_NeedSchema | PragFlg_Result1 | PragFlg_SchemaOpt;
  aPragmaName[53].iPragCName = 8;
  aPragmaName[53].nPragCName = 7;
  aPragmaName[53].iArg = 1;
  aPragmaName[54].zName = "temp_store";
  aPragmaName[54].ePragTyp = PragTyp_TEMP_STORE;
  aPragmaName[54].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[55].zName = "temp_store_directory";
  aPragmaName[55].ePragTyp = PragTyp_TEMP_STORE_DIRECTORY;
  aPragmaName[55].mPragFlg = PragFlg_NoColumns1;
  aPragmaName[56].zName = "threads";
  aPragmaName[56].ePragTyp = PragTyp_THREADS;
  aPragmaName[56].mPragFlg = PragFlg_Result0;
  aPragmaName[57].zName = "trusted_schema";
  aPragmaName[57].ePragTyp = PragTyp_FLAG;
  aPragmaName[57].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[57].iArg = SQLITE_TrustedSchema;
  aPragmaName[58].zName = "user_version";
  aPragmaName[58].ePragTyp = PragTyp_HEADER_VALUE;
  aPragmaName[58].mPragFlg = PragFlg_NoColumns1 | PragFlg_Result0;
  aPragmaName[58].iArg = BTREE_USER_VERSION;
  aPragmaName[59].zName = "writable_schema";
  aPragmaName[59].ePragTyp = PragTyp_FLAG;
  aPragmaName[59].mPragFlg = PragFlg_Result0 | PragFlg_NoColumns1;
  aPragmaName[59].iArg = SQLITE_WriteSchema | SQLITE_NoSchemaError;
}

U0 SqInit_aXformType()
{
  MemSet(aXformType,0,6*sizeof(CSqAnon26681));
  aXformType[0].nName = 6;
  MemCpy(aXformType[0].zName,"second",7);
  aXformType[0].rLimit = 464269992787968.0;
  aXformType[0].rXform = 1.0;
  aXformType[1].nName = 6;
  MemCpy(aXformType[1].zName,"minute",7);
  aXformType[1].rLimit = 7737900007424.0;
  aXformType[1].rXform = 60.0;
  aXformType[2].nName = 4;
  MemCpy(aXformType[2].zName,"hour",5);
  aXformType[2].rLimit = 128969998336.0;
  aXformType[2].rXform = 3600.0;
  aXformType[3].nName = 3;
  MemCpy(aXformType[3].zName,"day",4);
  aXformType[3].rLimit = 5373485.0;
  aXformType[3].rXform = 86400.0;
  aXformType[4].nName = 5;
  MemCpy(aXformType[4].zName,"month",6);
  aXformType[4].rLimit = 176546.0;
  aXformType[4].rXform = 2592000.0;
  aXformType[5].nName = 4;
  MemCpy(aXformType[5].zName,"year",5);
  aXformType[5].rLimit = 14713.0;
  aXformType[5].rXform = 31536000.0;
}

U0 SqInit_autoIncrementEnd_autoIncEnd()
{
  MemSet(autoIncrementEnd_autoIncEnd,0,5*sizeof(CVdbeOpList));
  autoIncrementEnd_autoIncEnd[0].opcode = OP_NotNull;
  autoIncrementEnd_autoIncEnd[0].p2 = 2;
  autoIncrementEnd_autoIncEnd[1].opcode = OP_NewRowid;
  autoIncrementEnd_autoIncEnd[2].opcode = OP_MakeRecord;
  autoIncrementEnd_autoIncEnd[2].p2 = 2;
  autoIncrementEnd_autoIncEnd[3].opcode = OP_Insert;
  autoIncrementEnd_autoIncEnd[4].opcode = OP_Close;
}

U0 SqInit_autoIncrementEnd_iLn()
{
  MemSet(&autoIncrementEnd_iLn,0,4);
}

U0 SqInit_columnNullValue_nullMem()
{
  MemSet(&columnNullValue_nullMem,0,sizeof(CMem));
  columnNullValue_nullMem.flags = MEM_Null;
}

U0 SqInit_findElementWithHash_nullElement()
{
  MemSet(&findElementWithHash_nullElement,0,sizeof(CHashElem));
}

U0 SqInit_fkParentChildEq_tNumeric()
{
  MemSet(&fkParentChildEq_tNumeric,0,sizeof(CToken));
  fkParentChildEq_tNumeric.z = "NUMERIC";
  fkParentChildEq_tNumeric.n = 7;
}

U0 SqInit_fmtinfo()
{
  MemSet(fmtinfo,0,25*sizeof(Cet_info));
  fmtinfo[0].fmttype = 'd';
  fmtinfo[0].base = 10;
  fmtinfo[0].flags = 1;
  fmtinfo[0].type = etDECIMAL;
  fmtinfo[1].fmttype = 'e';
  fmtinfo[1].flags = 1;
  fmtinfo[1].type = etEXP;
  fmtinfo[1].charset = 30;
  fmtinfo[2].fmttype = 'f';
  fmtinfo[2].flags = 1;
  fmtinfo[2].type = etFLOAT;
  fmtinfo[3].fmttype = 'g';
  fmtinfo[3].flags = 1;
  fmtinfo[3].type = etGENERIC;
  fmtinfo[3].charset = 30;
  fmtinfo[4].fmttype = 'j';
  fmtinfo[4].type = etESCAPE_j;
  fmtinfo[5].fmttype = 'i';
  fmtinfo[5].base = 10;
  fmtinfo[5].flags = 1;
  fmtinfo[5].type = etDECIMAL;
  fmtinfo[6].fmttype = 'Q';
  fmtinfo[6].flags = 2;
  fmtinfo[6].type = etESCAPE_Q;
  fmtinfo[6].iNxt = 4;
  fmtinfo[7].fmttype = 'p';
  fmtinfo[7].base = 16;
  fmtinfo[7].flags = 8;
  fmtinfo[7].type = etPOINTER;
  fmtinfo[7].prefix = 1;
  fmtinfo[8].fmttype = 'S';
  fmtinfo[8].type = etSRCITEM;
  fmtinfo[9].fmttype = 'T';
  fmtinfo[9].type = etTOKEN;
  fmtinfo[10].fmttype = 'n';
  fmtinfo[10].type = etSIZE;
  fmtinfo[11].fmttype = 'o';
  fmtinfo[11].base = 8;
  fmtinfo[11].flags = 4;
  fmtinfo[11].prefix = 2;
  fmtinfo[12].fmttype = '%';
  fmtinfo[12].type = etPERCENT;
  fmtinfo[12].iNxt = 7;
  fmtinfo[13].fmttype = 'q';
  fmtinfo[13].flags = 2;
  fmtinfo[13].type = etESCAPE_q;
  fmtinfo[13].iNxt = 16;
  fmtinfo[14].fmttype = 'r';
  fmtinfo[14].base = 10;
  fmtinfo[14].flags = 1;
  fmtinfo[14].type = etORDINAL;
  fmtinfo[15].fmttype = 's';
  fmtinfo[15].flags = 2;
  fmtinfo[15].type = etSTRING;
  fmtinfo[16].fmttype = 'X';
  fmtinfo[16].base = 16;
  fmtinfo[16].flags = 8;
  fmtinfo[16].prefix = 4;
  fmtinfo[17].fmttype = 'u';
  fmtinfo[17].base = 10;
  fmtinfo[17].type = etDECIMAL;
  fmtinfo[18].fmttype = 'w';
  fmtinfo[18].flags = 2;
  fmtinfo[18].type = etESCAPE_w;
  fmtinfo[19].fmttype = 'E';
  fmtinfo[19].flags = 1;
  fmtinfo[19].type = etEXP;
  fmtinfo[19].charset = 14;
  fmtinfo[19].iNxt = 18;
  fmtinfo[20].fmttype = 'x';
  fmtinfo[20].base = 16;
  fmtinfo[20].flags = 8;
  fmtinfo[20].charset = 16;
  fmtinfo[20].prefix = 1;
  fmtinfo[21].fmttype = 'G';
  fmtinfo[21].flags = 1;
  fmtinfo[21].type = etGENERIC;
  fmtinfo[21].charset = 14;
  fmtinfo[22].fmttype = 'z';
  fmtinfo[22].flags = 4;
  fmtinfo[22].type = etDYNSTRING;
  fmtinfo[23].fmttype = 'J';
  fmtinfo[23].type = etESCAPE_J;
  fmtinfo[24].fmttype = 'c';
  fmtinfo[24].type = etCHARX;
  fmtinfo[24].iNxt = 23;
}

U0 SqInit_globInfo()
{
  MemSet(&globInfo,0,sizeof(CcompareInfo));
  globInfo.matchAll = '*';
  globInfo.matchOne = '?';
  globInfo.matchSet = '[';
}

U0 SqInit_likeInfoAlt()
{
  MemSet(&likeInfoAlt,0,sizeof(CcompareInfo));
  likeInfoAlt.matchAll = '%';
  likeInfoAlt.matchOne = '_';
}

U0 SqInit_likeInfoNorm()
{
  MemSet(&likeInfoNorm,0,sizeof(CcompareInfo));
  likeInfoNorm.matchAll = '%';
  likeInfoNorm.matchOne = '_';
  likeInfoNorm.noCase = 1;
}

U0 SqInit_mem0()
{
  MemSet(&mem0,0,sizeof(CMem0Global));
}

U0 SqInit_openStatTable_aTable()
{
  MemSet(openStatTable_aTable,0,3*sizeof(CopenStatTable_aTable));
  openStatTable_aTable[0].zName = "sqlite_stat1";
  openStatTable_aTable[0].zCols = "tbl,idx,stat";
  openStatTable_aTable[1].zName = "sqlite_stat4";
  openStatTable_aTable[2].zName = "sqlite_stat3";
}

U0 SqInit_pcache1_g()
{
  MemSet(&pcache1_g,0,sizeof(CPCacheGlobal));
}

U0 SqInit_sqlite3Attach_attach_func()
{
  MemSet(&sqlite3Attach_attach_func,0,sizeof(CFuncDef));
  sqlite3Attach_attach_func.nArg = 3;
  sqlite3Attach_attach_func.funcFlags = SQLITE_UTF8;
  sqlite3Attach_attach_func.xSFunc = &attachFunc;
  sqlite3Attach_attach_func.zName = "sqlite_attach";
}

U0 SqInit_sqlite3Autoext()
{
  MemSet(&sqlite3Autoext,0,sizeof(Csqlite3AutoExtList));
}

U0 SqInit_sqlite3AutoincrementBegin_autoInc()
{
  MemSet(sqlite3AutoincrementBegin_autoInc,0,12*sizeof(CVdbeOpList));
  sqlite3AutoincrementBegin_autoInc[0].opcode = OP_Null;
  sqlite3AutoincrementBegin_autoInc[1].opcode = OP_Rewind;
  sqlite3AutoincrementBegin_autoInc[1].p2 = 10;
  sqlite3AutoincrementBegin_autoInc[2].opcode = OP_Column;
  sqlite3AutoincrementBegin_autoInc[3].opcode = OP_Ne;
  sqlite3AutoincrementBegin_autoInc[3].p2 = 9;
  sqlite3AutoincrementBegin_autoInc[4].opcode = OP_Rowid;
  sqlite3AutoincrementBegin_autoInc[5].opcode = OP_Column;
  sqlite3AutoincrementBegin_autoInc[5].p2 = 1;
  sqlite3AutoincrementBegin_autoInc[6].opcode = OP_AddImm;
  sqlite3AutoincrementBegin_autoInc[7].opcode = OP_Copy;
  sqlite3AutoincrementBegin_autoInc[8].opcode = OP_Goto;
  sqlite3AutoincrementBegin_autoInc[8].p2 = 11;
  sqlite3AutoincrementBegin_autoInc[9].opcode = OP_Next;
  sqlite3AutoincrementBegin_autoInc[9].p2 = 2;
  sqlite3AutoincrementBegin_autoInc[10].opcode = OP_Integer;
  sqlite3AutoincrementBegin_autoInc[11].opcode = OP_Close;
}

U0 SqInit_sqlite3AutoincrementBegin_iLn()
{
  MemSet(&sqlite3AutoincrementBegin_iLn,0,4);
}

U0 SqInit_sqlite3BtreeFakeValidCursor_fakeCursor()
{
  MemSet(&sqlite3BtreeFakeValidCursor_fakeCursor,0,1);
}

U0 SqInit_sqlite3BuiltinExtensions()
{
  MemSet(sqlite3BuiltinExtensions,0,1*sizeof(U8 *));
  sqlite3BuiltinExtensions[0] = &sqlite3TestExtInit;
}

U0 SqInit_sqlite3BuiltinFunctions()
{
  MemSet(&sqlite3BuiltinFunctions,0,sizeof(CFuncDefHash));
}

U0 SqInit_sqlite3Config()
{
  MemSet(&sqlite3Config,0,sizeof(CSqlite3Config));
  sqlite3Config.bCoreMutex = 1;
  sqlite3Config.bFullMutex = 0 == 1;
  sqlite3Config.bUseCis = SQLITE_ALLOW_COVERING_INDEX_SCAN;
  sqlite3Config.bExtraSchemaChecks = 1;
  sqlite3Config.mxStrlen = 0x7ffffffe;
  sqlite3Config.szLookaside = SQLITE_DEFAULT_LOOKASIDE;
  sqlite3Config.nLookaside = 40;
  sqlite3Config.nStmtSpill = SQLITE_STMTJRNL_SPILL;
  sqlite3Config.nPage = SQLITE_DEFAULT_PCACHE_INITSZ;
  sqlite3Config.szPma = SQLITE_SORTER_PMASZ;
  sqlite3Config.iOnceResetThreshold = 0x7ffffffe;
  sqlite3Config.szSorterRef = SQLITE_DEFAULT_SORTERREF_SIZE;
}

U0 SqInit_sqlite3Detach_detach_func()
{
  MemSet(&sqlite3Detach_detach_func,0,sizeof(CFuncDef));
  sqlite3Detach_detach_func.nArg = 1;
  sqlite3Detach_detach_func.funcFlags = SQLITE_UTF8;
  sqlite3Detach_detach_func.xSFunc = &detachFunc;
  sqlite3Detach_detach_func.zName = "sqlite_detach";
}

U0 SqInit_sqlite3DigitPairs()
{
  MemSet(&sqlite3DigitPairs,0,sizeof(CSqAnon39055));
  MemCpy(sqlite3DigitPairs.a,"00010203040506070809101112131415161718192021222324252627282930313233343536373839404142434445464748495051525354555657585960616263646566676869707172737475767778798081828384858687888990919293949596979899",201);
}

U0 SqInit_sqlite3ExprIsLikeOperator_aOp()
{
  MemSet(sqlite3ExprIsLikeOperator_aOp,0,4*sizeof(Csqlite3ExprIsLikeOperator_aOp));
  sqlite3ExprIsLikeOperator_aOp[0].zOp = "match";
  sqlite3ExprIsLikeOperator_aOp[0].eOp = SQLITE_INDEX_CONSTRAINT_MATCH;
  sqlite3ExprIsLikeOperator_aOp[1].zOp = "glob";
  sqlite3ExprIsLikeOperator_aOp[1].eOp = SQLITE_INDEX_CONSTRAINT_GLOB;
  sqlite3ExprIsLikeOperator_aOp[2].zOp = "like";
  sqlite3ExprIsLikeOperator_aOp[2].eOp = SQLITE_INDEX_CONSTRAINT_LIKE;
  sqlite3ExprIsLikeOperator_aOp[3].zOp = "regexp";
  sqlite3ExprIsLikeOperator_aOp[3].eOp = SQLITE_INDEX_CONSTRAINT_REGEXP;
}

U0 SqInit_sqlite3Hooks()
{
  MemSet(&sqlite3Hooks,0,sizeof(CBenignMallocHooks));
}

U0 SqInit_sqlite3JoinType_aKeyword()
{
  MemSet(sqlite3JoinType_aKeyword,0,7*sizeof(Csqlite3JoinType_aKeyword));
  sqlite3JoinType_aKeyword[0].nChar = 7;
  sqlite3JoinType_aKeyword[0].code = JT_NATURAL;
  sqlite3JoinType_aKeyword[1].i = 6;
  sqlite3JoinType_aKeyword[1].nChar = 4;
  sqlite3JoinType_aKeyword[1].code = JT_LEFT | JT_OUTER;
  sqlite3JoinType_aKeyword[2].i = 10;
  sqlite3JoinType_aKeyword[2].nChar = 5;
  sqlite3JoinType_aKeyword[2].code = JT_OUTER;
  sqlite3JoinType_aKeyword[3].i = 14;
  sqlite3JoinType_aKeyword[3].nChar = 5;
  sqlite3JoinType_aKeyword[3].code = JT_RIGHT | JT_OUTER;
  sqlite3JoinType_aKeyword[4].i = 19;
  sqlite3JoinType_aKeyword[4].nChar = 4;
  sqlite3JoinType_aKeyword[4].code = JT_LEFT | JT_RIGHT | JT_OUTER;
  sqlite3JoinType_aKeyword[5].i = 23;
  sqlite3JoinType_aKeyword[5].nChar = 5;
  sqlite3JoinType_aKeyword[5].code = JT_INNER;
  sqlite3JoinType_aKeyword[6].i = 28;
  sqlite3JoinType_aKeyword[6].nChar = 5;
  sqlite3JoinType_aKeyword[6].code = JT_INNER | JT_CROSS;
}

U0 SqInit_sqlite3MemSetDefault_defaultMethods()
{
  MemSet(&sqlite3MemSetDefault_defaultMethods,0,sizeof(Csqlite3_mem_methods));
  sqlite3MemSetDefault_defaultMethods.xMalloc = &sqlite3MemMalloc;
  sqlite3MemSetDefault_defaultMethods.xFree = &sqlite3MemFree;
  sqlite3MemSetDefault_defaultMethods.xRealloc = &sqlite3MemRealloc;
  sqlite3MemSetDefault_defaultMethods.xSize = &sqlite3MemSize;
  sqlite3MemSetDefault_defaultMethods.xRoundup = &sqlite3MemRoundup;
  sqlite3MemSetDefault_defaultMethods.xInit = &sqlite3MemInit;
  sqlite3MemSetDefault_defaultMethods.xShutdown = &sqlite3MemShutdown;
}

U0 SqInit_sqlite3OomStr()
{
  MemSet(&sqlite3OomStr,0,sizeof(Csqlite3_str));
  sqlite3OomStr.accError = SQLITE_NOMEM;
}

U0 SqInit_sqlite3OpenTempDatabase_flags()
{
  MemSet(&sqlite3OpenTempDatabase_flags,0,4);
  sqlite3OpenTempDatabase_flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_DELETEONCLOSE | SQLITE_OPEN_TEMP_DB;
}

U0 SqInit_sqlite3PCacheSetDefault_defaultMethods()
{
  MemSet(&sqlite3PCacheSetDefault_defaultMethods,0,sizeof(Csqlite3_pcache_methods2));
  sqlite3PCacheSetDefault_defaultMethods.iVersion = 1;
  sqlite3PCacheSetDefault_defaultMethods.xInit = &pcache1Init;
  sqlite3PCacheSetDefault_defaultMethods.xShutdown = &pcache1Shutdown;
  sqlite3PCacheSetDefault_defaultMethods.xCreate = &pcache1Create;
  sqlite3PCacheSetDefault_defaultMethods.xCachesize = &pcache1Cachesize;
  sqlite3PCacheSetDefault_defaultMethods.xPagecount = &pcache1Pagecount;
  sqlite3PCacheSetDefault_defaultMethods.xFetch = &pcache1Fetch;
  sqlite3PCacheSetDefault_defaultMethods.xUnpin = &pcache1Unpin;
  sqlite3PCacheSetDefault_defaultMethods.xRekey = &pcache1Rekey;
  sqlite3PCacheSetDefault_defaultMethods.xTruncate = &pcache1Truncate;
  sqlite3PCacheSetDefault_defaultMethods.xDestroy = &pcache1Destroy;
  sqlite3PCacheSetDefault_defaultMethods.xShrink = &pcache1Shrink;
}

U0 SqInit_sqlite3ParseUri_aCacheMode()
{
  MemSet(sqlite3ParseUri_aCacheMode,0,3*sizeof(COpenMode));
  sqlite3ParseUri_aCacheMode[0].z = "shared";
  sqlite3ParseUri_aCacheMode[0].mode = SQLITE_OPEN_SHAREDCACHE;
  sqlite3ParseUri_aCacheMode[1].z = "private";
  sqlite3ParseUri_aCacheMode[1].mode = SQLITE_OPEN_PRIVATECACHE;
}

U0 SqInit_sqlite3ParseUri_aOpenMode()
{
  MemSet(sqlite3ParseUri_aOpenMode,0,5*sizeof(COpenMode));
  sqlite3ParseUri_aOpenMode[0].z = "ro";
  sqlite3ParseUri_aOpenMode[0].mode = SQLITE_OPEN_READONLY;
  sqlite3ParseUri_aOpenMode[1].z = "rw";
  sqlite3ParseUri_aOpenMode[1].mode = SQLITE_OPEN_READWRITE;
  sqlite3ParseUri_aOpenMode[2].z = "rwc";
  sqlite3ParseUri_aOpenMode[2].mode = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE;
  sqlite3ParseUri_aOpenMode[3].z = "memory";
  sqlite3ParseUri_aOpenMode[3].mode = SQLITE_OPEN_MEMORY;
}

U0 SqInit_sqlite3PendingByte()
{
  MemSet(&sqlite3PendingByte,0,4);
  sqlite3PendingByte = 0x40000000;
}

U0 SqInit_sqlite3Pragma_endCode()
{
  MemSet(sqlite3Pragma_endCode,0,7*sizeof(CVdbeOpList));
  sqlite3Pragma_endCode[0].opcode = OP_AddImm;
  sqlite3Pragma_endCode[0].p1 = 1;
  sqlite3Pragma_endCode[1].opcode = OP_IfNotZero;
  sqlite3Pragma_endCode[1].p1 = 1;
  sqlite3Pragma_endCode[1].p2 = 4;
  sqlite3Pragma_endCode[2].opcode = OP_String8;
  sqlite3Pragma_endCode[2].p2 = 3;
  sqlite3Pragma_endCode[3].opcode = OP_ResultRow;
  sqlite3Pragma_endCode[3].p1 = 3;
  sqlite3Pragma_endCode[3].p2 = 1;
  sqlite3Pragma_endCode[4].opcode = OP_Halt;
  sqlite3Pragma_endCode[5].opcode = OP_String8;
  sqlite3Pragma_endCode[5].p2 = 3;
  sqlite3Pragma_endCode[6].opcode = OP_Goto;
  sqlite3Pragma_endCode[6].p2 = 3;
}

U0 SqInit_sqlite3Pragma_iLn()
{
  MemSet(&sqlite3Pragma_iLn,0,4);
}

U0 SqInit_sqlite3Pragma_iLn2()
{
  MemSet(&sqlite3Pragma_iLn2,0,4);
}

U0 SqInit_sqlite3Pragma_readCookie()
{
  MemSet(sqlite3Pragma_readCookie,0,3*sizeof(CVdbeOpList));
  sqlite3Pragma_readCookie[0].opcode = OP_Transaction;
  sqlite3Pragma_readCookie[1].opcode = OP_ReadCookie;
  sqlite3Pragma_readCookie[1].p2 = 1;
  sqlite3Pragma_readCookie[2].opcode = OP_ResultRow;
  sqlite3Pragma_readCookie[2].p1 = 1;
  sqlite3Pragma_readCookie[2].p2 = 1;
}

U0 SqInit_sqlite3Pragma_setCookie()
{
  MemSet(sqlite3Pragma_setCookie,0,2*sizeof(CVdbeOpList));
  sqlite3Pragma_setCookie[0].opcode = OP_Transaction;
  sqlite3Pragma_setCookie[0].p2 = 1;
  sqlite3Pragma_setCookie[1].opcode = OP_SetCookie;
}

U0 SqInit_sqlite3Pragma_setMeta6()
{
  MemSet(sqlite3Pragma_setMeta6,0,5*sizeof(CVdbeOpList));
  sqlite3Pragma_setMeta6[0].opcode = OP_Transaction;
  sqlite3Pragma_setMeta6[0].p2 = 1;
  sqlite3Pragma_setMeta6[1].opcode = OP_ReadCookie;
  sqlite3Pragma_setMeta6[1].p2 = 1;
  sqlite3Pragma_setMeta6[1].p3 = BTREE_LARGEST_ROOT_PAGE;
  sqlite3Pragma_setMeta6[2].opcode = OP_If;
  sqlite3Pragma_setMeta6[2].p1 = 1;
  sqlite3Pragma_setMeta6[3].opcode = OP_Halt;
  sqlite3Pragma_setMeta6[3].p2 = OE_Abort;
  sqlite3Pragma_setMeta6[4].opcode = OP_SetCookie;
  sqlite3Pragma_setMeta6[4].p2 = BTREE_INCR_VACUUM;
}

U0 SqInit_sqlite3Prng()
{
  MemSet(&sqlite3Prng,0,sizeof(Csqlite3PrngType));
}

U0 SqInit_sqlite3ProcessJoin_tkCoalesce()
{
  MemSet(&sqlite3ProcessJoin_tkCoalesce,0,sizeof(CToken));
  sqlite3ProcessJoin_tkCoalesce.z = "coalesce";
  sqlite3ProcessJoin_tkCoalesce.n = 8;
}

U0 SqInit_sqlite3RegisterBuiltinFunctions_aBuiltinFunc()
{
  MemSet(sqlite3RegisterBuiltinFunctions_aBuiltinFunc,0,70*sizeof(CFuncDef));
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[0].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[0].funcFlags = 0x800000 | 1 | 262144 | 16384 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[0].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[0].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[0].zName = "implies_nonnull_row";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[1].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[1].funcFlags = 0x800000 | 1 | 262144 | 16384 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[1].pUserData = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[1].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[1].zName = "expr_compare";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[2].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[2].funcFlags = 0x800000 | 1 | 262144 | 16384 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[2].pUserData = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[2].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[2].zName = "expr_implies_expr";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[3].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[3].funcFlags = 0x800000 | 1 | 262144 | 16384 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[3].pUserData = 4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[3].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[3].zName = "affinity";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[4].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[4].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 1024;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[4].pUserData = 99;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[4].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[4].zName = "unlikely";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[5].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[5].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 1024;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[5].pUserData = 99;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[5].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[5].zName = "likelihood";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[6].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[6].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 1024;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[6].pUserData = 99;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[6].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[6].zName = "likely";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[7].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[7].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[7].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[7].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[7].zName = "ltrim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[8].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[8].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[8].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[8].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[8].zName = "ltrim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[9].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[9].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[9].pUserData = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[9].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[9].zName = "rtrim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[10].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[10].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[10].pUserData = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[10].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[10].zName = "rtrim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[11].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[11].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[11].pUserData = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[11].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[11].zName = "trim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[12].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[12].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[12].pUserData = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[12].xSFunc = &trimFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[12].zName = "trim";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[13].nArg = -3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[13].funcFlags = 0x800000 | 2048 | 1 | (1*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[13].xSFunc = &minmaxFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[13].zName = "min";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].funcFlags = 0x800000 | 1 | (1*32) | 4096 | 0x8000000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].xSFunc = &minmaxStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].xFinalize = &minMaxFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].xValue = &minMaxValue;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[14].zName = "min";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[15].nArg = -3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[15].funcFlags = 0x800000 | 2048 | 1 | (1*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[15].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[15].xSFunc = &minmaxFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[15].zName = "max";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].funcFlags = 0x800000 | 1 | (1*32) | 4096 | 0x8000000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].xSFunc = &minmaxStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].xFinalize = &minMaxFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].xValue = &minMaxValue;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[16].zName = "max";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[17].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[17].funcFlags = 0x800000 | 2048 | 1 | (0*32) | 128;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[17].xSFunc = &typeofFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[17].zName = "typeof";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[18].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[18].funcFlags = 0x800000 | 2048 | 1 | (0*32) | 128 | 0x100000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[18].xSFunc = &subtypeFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[18].zName = "subtype";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[19].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[19].funcFlags = 0x800000 | 2048 | 1 | (0*32) | 64;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[19].xSFunc = &lengthFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[19].zName = "length";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[20].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[20].funcFlags = 0x800000 | 2048 | 1 | (0*32) | 192;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[20].xSFunc = &bytelengthFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[20].zName = "octet_length";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[21].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[21].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[21].xSFunc = &instrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[21].zName = "instr";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[22].nArg = -1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[22].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[22].xSFunc = &printfFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[22].zName = "printf";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[23].nArg = -1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[23].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[23].xSFunc = &printfFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[23].zName = "format";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[24].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[24].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[24].xSFunc = &unicodeFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[24].zName = "unicode";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[25].nArg = -1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[25].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[25].xSFunc = &charFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[25].zName = "char";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[26].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[26].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[26].xSFunc = &absFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[26].zName = "abs";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[27].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[27].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[27].xSFunc = &roundFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[27].zName = "round";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[28].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[28].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[28].xSFunc = &roundFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[28].zName = "round";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[29].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[29].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[29].xSFunc = &upperFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[29].zName = "upper";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[30].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[30].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[30].xSFunc = &lowerFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[30].zName = "lower";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[31].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[31].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[31].xSFunc = &hexFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[31].zName = "hex";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[32].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[32].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[32].xSFunc = &unhexFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[32].zName = "unhex";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[33].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[33].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[33].xSFunc = &unhexFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[33].zName = "unhex";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[34].nArg = -3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[34].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[34].xSFunc = &concatFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[34].zName = "concat";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[35].nArg = -4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[35].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[35].xSFunc = &concatwsFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[35].zName = "concat_ws";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[36].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[36].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[36].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[36].zName = "ifnull";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[37].funcFlags = 0x800000 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[37].xSFunc = &randomFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[37].zName = "random";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[38].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[38].funcFlags = 0x800000 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[38].xSFunc = &randomBlob;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[38].zName = "randomblob";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[39].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[39].funcFlags = 0x800000 | 2048 | 1 | (1*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[39].xSFunc = &nullifFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[39].zName = "nullif";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[40].funcFlags = 0x800000 | 8192 | 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[40].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[40].zName = "sqlite_version";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[41].funcFlags = 0x800000 | 8192 | 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[41].xSFunc = &sourceidFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[41].zName = "sqlite_source_id";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[42].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[42].funcFlags = 0x800000 | 1 | 524288 | 0x200000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[42].xSFunc = &errlogFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[42].zName = "sqlite_log";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[43].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[43].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[43].xSFunc = &unistrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[43].zName = "unistr";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[44].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[44].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[44].xSFunc = &quoteFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[44].zName = "quote";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[45].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[45].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[45].pUserData = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[45].xSFunc = &quoteFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[45].zName = "unistr_quote";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[46].funcFlags = 0x800000 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[46].xSFunc = &last_insert_rowid;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[46].zName = "last_insert_rowid";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[47].funcFlags = 0x800000 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[47].xSFunc = &changes;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[47].zName = "changes";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[48].funcFlags = 0x800000 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[48].xSFunc = &total_changes;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[48].zName = "total_changes";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[49].nArg = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[49].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[49].xSFunc = &replaceFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[49].zName = "replace";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[50].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[50].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[50].xSFunc = &zeroblobFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[50].zName = "zeroblob";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[51].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[51].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[51].xSFunc = &substrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[51].zName = "substr";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[52].nArg = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[52].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[52].xSFunc = &substrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[52].zName = "substr";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[53].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[53].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[53].xSFunc = &substrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[53].zName = "substring";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[54].nArg = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[54].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[54].xSFunc = &substrFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[54].zName = "substring";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].xSFunc = &sumStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].xFinalize = &sumFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].xValue = &sumFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].xInverse = &sumInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[55].zName = "sum";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].xSFunc = &sumStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].xFinalize = &totalFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].xValue = &totalFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].xInverse = &sumInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[56].zName = "total";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].xSFunc = &sumStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].xFinalize = &avgFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].xValue = &avgFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].xInverse = &sumInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[57].zName = "avg";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].funcFlags = 0x800000 | 1 | (0*32) | 256 | 0x8000000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].xSFunc = &countStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].xFinalize = &countFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].xValue = &countFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].xInverse = &countInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[58].zName = "count";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].funcFlags = 0x800000 | 1 | (0*32) | 0x8000000;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].xSFunc = &countStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].xFinalize = &countFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].xValue = &countFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].xInverse = &countInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[59].zName = "count";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].xSFunc = &groupConcatStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].xFinalize = &groupConcatFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].xValue = &groupConcatValue;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].xInverse = &groupConcatInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[60].zName = "group_concat";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].xSFunc = &groupConcatStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].xFinalize = &groupConcatFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].xValue = &groupConcatValue;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].xInverse = &groupConcatInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[61].zName = "group_concat";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].funcFlags = 0x800000 | 1 | (0*32) | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].xSFunc = &groupConcatStep;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].xFinalize = &groupConcatFinalize;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].xValue = &groupConcatValue;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].xInverse = &groupConcatInverse;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[62].zName = "string_agg";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[63].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[63].funcFlags = 0x800000 | 2048 | 1 | 4 | 8;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[63].pUserData = (&globInfo)(U8 *);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[63].xSFunc = &likeFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[63].zName = "glob";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[64].nArg = 2;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[64].funcFlags = 0x800000 | 2048 | 1 | 4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[64].pUserData = (&likeInfoNorm)(U8 *);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[64].xSFunc = &likeFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[64].zName = "like";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[65].nArg = 3;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[65].funcFlags = 0x800000 | 2048 | 1 | 4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[65].pUserData = (&likeInfoNorm)(U8 *);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[65].xSFunc = &likeFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[65].zName = "like";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[66].nArg = 1;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[66].funcFlags = 0x800000 | 2048 | 1 | (0*32);
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[66].xSFunc = &signFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[66].zName = "sign";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[67].nArg = -4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[67].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[67].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[67].zName = "coalesce";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[68].nArg = -4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[68].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[68].pUserData = 5;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[68].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[68].zName = "iif";
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[69].nArg = -4;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[69].funcFlags = 0x800000 | 1 | 0x400000 | 2048 | 0;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[69].pUserData = 5;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[69].xSFunc = &versionFunc;
  sqlite3RegisterBuiltinFunctions_aBuiltinFunc[69].zName = "if";
}

U0 SqInit_sqlite3RegisterDateTimeFunctions_aDateTimeFuncs()
{
  MemSet(sqlite3RegisterDateTimeFunctions_aDateTimeFuncs,0,10*sizeof(CFuncDef));
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[0].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[0].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[0].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[0].xSFunc = &juliandayFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[0].zName = "julianday";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[1].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[1].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[1].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[1].xSFunc = &unixepochFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[1].zName = "unixepoch";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[2].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[2].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[2].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[2].xSFunc = &dateFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[2].zName = "date";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[3].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[3].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[3].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[3].xSFunc = &timeFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[3].zName = "time";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[4].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[4].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[4].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[4].xSFunc = &datetimeFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[4].zName = "datetime";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[5].nArg = -1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[5].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[5].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[5].xSFunc = &strftimeFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[5].zName = "strftime";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[6].nArg = 2;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[6].funcFlags = 0x800000 | 8192 | 1 | 2048;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[6].pUserData = (&sqlite3Config)(U8 *);
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[6].xSFunc = &timediffFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[6].zName = "timediff";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[7].funcFlags = 0x800000 | 8192 | 1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[7].xSFunc = &ctimeFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[7].zName = "current_time";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[8].funcFlags = 0x800000 | 8192 | 1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[8].xSFunc = &ctimestampFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[8].zName = "current_timestamp";
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[9].funcFlags = 0x800000 | 8192 | 1;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[9].xSFunc = &cdateFunc;
  sqlite3RegisterDateTimeFunctions_aDateTimeFuncs[9].zName = "current_date";
}

U0 SqInit_sqlite3SavedPrng()
{
  MemSet(&sqlite3SavedPrng,0,sizeof(Csqlite3PrngType));
}

U0 SqInit_sqlite3Stat()
{
  MemSet(&sqlite3Stat,0,sizeof(Csqlite3StatType));
}

U0 SqInit_sqlite3TreeTrace()
{
  MemSet(&sqlite3TreeTrace,0,4);
}

U0 SqInit_sqlite3VdbeExec_aFlag()
{
  MemSet(sqlite3VdbeExec_aFlag,0,2*2);
  sqlite3VdbeExec_aFlag[0] = MEM_Blob;
  sqlite3VdbeExec_aFlag[1] = MEM_Str | MEM_Term;
}

U0 SqInit_sqlite3VdbeExec_vfsFlags()
{
  MemSet(&sqlite3VdbeExec_vfsFlags,0,4);
  sqlite3VdbeExec_vfsFlags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_EXCLUSIVE | SQLITE_OPEN_DELETEONCLOSE | SQLITE_OPEN_TRANSIENT_DB;
}

U0 SqInit_sqlite3VdbeGetOp_dummy()
{
  MemSet(&sqlite3VdbeGetOp_dummy,0,sizeof(CVdbeOp));
}

U0 SqInit_sqlite3VdbeSerialGet_aFlag()
{
  MemSet(sqlite3VdbeSerialGet_aFlag,0,2*2);
  sqlite3VdbeSerialGet_aFlag[0] = MEM_Blob | MEM_Ephem;
  sqlite3VdbeSerialGet_aFlag[1] = MEM_Str | MEM_Ephem;
}

U0 SqInit_sqlite3WhereTrace()
{
  MemSet(&sqlite3WhereTrace,0,4);
}

U0 SqInit_sqlite3WindowFunctions_aWindowFuncs()
{
  MemSet(sqlite3WindowFunctions_aWindowFuncs,0,15*sizeof(CFuncDef));
  sqlite3WindowFunctions_aWindowFuncs[0].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[0].xSFunc = &row_numberStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[0].xFinalize = &row_numberValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[0].xValue = &row_numberValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[0].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[0].zName = row_numberName;
  sqlite3WindowFunctions_aWindowFuncs[1].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[1].xSFunc = &dense_rankStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[1].xFinalize = &dense_rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[1].xValue = &dense_rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[1].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[1].zName = dense_rankName;
  sqlite3WindowFunctions_aWindowFuncs[2].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[2].xSFunc = &rankStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[2].xFinalize = &rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[2].xValue = &rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[2].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[2].zName = rankName;
  sqlite3WindowFunctions_aWindowFuncs[3].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[3].xSFunc = &percent_rankStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[3].xFinalize = &percent_rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[3].xValue = &percent_rankValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[3].xInverse = &percent_rankInvFunc;
  sqlite3WindowFunctions_aWindowFuncs[3].zName = percent_rankName;
  sqlite3WindowFunctions_aWindowFuncs[4].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[4].xSFunc = &cume_distStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[4].xFinalize = &cume_distValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[4].xValue = &cume_distValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[4].xInverse = &cume_distInvFunc;
  sqlite3WindowFunctions_aWindowFuncs[4].zName = cume_distName;
  sqlite3WindowFunctions_aWindowFuncs[5].nArg = 1;
  sqlite3WindowFunctions_aWindowFuncs[5].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[5].xSFunc = &ntileStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[5].xFinalize = &ntileValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[5].xValue = &ntileValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[5].xInverse = &ntileInvFunc;
  sqlite3WindowFunctions_aWindowFuncs[5].zName = ntileName;
  sqlite3WindowFunctions_aWindowFuncs[6].nArg = 1;
  sqlite3WindowFunctions_aWindowFuncs[6].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[6].xSFunc = &last_valueStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[6].xFinalize = &last_valueFinalizeFunc;
  sqlite3WindowFunctions_aWindowFuncs[6].xValue = &last_valueValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[6].xInverse = &last_valueInvFunc;
  sqlite3WindowFunctions_aWindowFuncs[6].zName = last_valueName;
  sqlite3WindowFunctions_aWindowFuncs[7].nArg = 2;
  sqlite3WindowFunctions_aWindowFuncs[7].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[7].xSFunc = &nth_valueStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[7].xFinalize = &nth_valueFinalizeFunc;
  sqlite3WindowFunctions_aWindowFuncs[7].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[7].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[7].zName = nth_valueName;
  sqlite3WindowFunctions_aWindowFuncs[8].nArg = 1;
  sqlite3WindowFunctions_aWindowFuncs[8].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[8].xSFunc = &first_valueStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[8].xFinalize = &first_valueFinalizeFunc;
  sqlite3WindowFunctions_aWindowFuncs[8].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[8].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[8].zName = first_valueName;
  sqlite3WindowFunctions_aWindowFuncs[9].nArg = 1;
  sqlite3WindowFunctions_aWindowFuncs[9].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[9].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[9].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[9].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[9].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[9].zName = leadName;
  sqlite3WindowFunctions_aWindowFuncs[10].nArg = 2;
  sqlite3WindowFunctions_aWindowFuncs[10].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[10].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[10].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[10].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[10].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[10].zName = leadName;
  sqlite3WindowFunctions_aWindowFuncs[11].nArg = 3;
  sqlite3WindowFunctions_aWindowFuncs[11].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[11].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[11].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[11].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[11].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[11].zName = leadName;
  sqlite3WindowFunctions_aWindowFuncs[12].nArg = 1;
  sqlite3WindowFunctions_aWindowFuncs[12].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[12].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[12].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[12].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[12].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[12].zName = lagName;
  sqlite3WindowFunctions_aWindowFuncs[13].nArg = 2;
  sqlite3WindowFunctions_aWindowFuncs[13].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[13].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[13].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[13].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[13].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[13].zName = lagName;
  sqlite3WindowFunctions_aWindowFuncs[14].nArg = 3;
  sqlite3WindowFunctions_aWindowFuncs[14].funcFlags = 0x800000 | 1 | 65536 | 0;
  sqlite3WindowFunctions_aWindowFuncs[14].xSFunc = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[14].xFinalize = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[14].xValue = &noopValueFunc;
  sqlite3WindowFunctions_aWindowFuncs[14].xInverse = &noopStepFunc;
  sqlite3WindowFunctions_aWindowFuncs[14].zName = lagName;
}

U0 SqInit_sqlite3_config_mAnytimeConfigOption()
{
  MemSet(&sqlite3_config_mAnytimeConfigOption,0,8);
  sqlite3_config_mAnytimeConfigOption = 0 | (1 << 16) | (1 << 24);
}

U0 SqInit_sqlite3_data_directory()
{
  MemSet(&sqlite3_data_directory,0,sizeof(U8 *));
}

U0 SqInit_sqlite3_db_config_aFlagOp()
{
  MemSet(sqlite3_db_config_aFlagOp,0,21*sizeof(Csqlite3_db_config_aFlagOp));
  sqlite3_db_config_aFlagOp[0].op = SQLITE_DBCONFIG_ENABLE_FKEY;
  sqlite3_db_config_aFlagOp[0].mask = SQLITE_ForeignKeys;
  sqlite3_db_config_aFlagOp[1].op = SQLITE_DBCONFIG_ENABLE_TRIGGER;
  sqlite3_db_config_aFlagOp[1].mask = SQLITE_EnableTrigger;
  sqlite3_db_config_aFlagOp[2].op = SQLITE_DBCONFIG_ENABLE_VIEW;
  sqlite3_db_config_aFlagOp[2].mask = SQLITE_EnableView;
  sqlite3_db_config_aFlagOp[3].op = SQLITE_DBCONFIG_ENABLE_FTS3_TOKENIZER;
  sqlite3_db_config_aFlagOp[3].mask = SQLITE_Fts3Tokenizer;
  sqlite3_db_config_aFlagOp[4].op = SQLITE_DBCONFIG_ENABLE_LOAD_EXTENSION;
  sqlite3_db_config_aFlagOp[4].mask = SQLITE_LoadExtension;
  sqlite3_db_config_aFlagOp[5].op = SQLITE_DBCONFIG_NO_CKPT_ON_CLOSE;
  sqlite3_db_config_aFlagOp[5].mask = SQLITE_NoCkptOnClose;
  sqlite3_db_config_aFlagOp[6].op = SQLITE_DBCONFIG_ENABLE_QPSG;
  sqlite3_db_config_aFlagOp[6].mask = SQLITE_EnableQPSG;
  sqlite3_db_config_aFlagOp[7].op = SQLITE_DBCONFIG_TRIGGER_EQP;
  sqlite3_db_config_aFlagOp[7].mask = SQLITE_TriggerEQP;
  sqlite3_db_config_aFlagOp[8].op = SQLITE_DBCONFIG_RESET_DATABASE;
  sqlite3_db_config_aFlagOp[8].mask = SQLITE_ResetDatabase;
  sqlite3_db_config_aFlagOp[9].op = SQLITE_DBCONFIG_DEFENSIVE;
  sqlite3_db_config_aFlagOp[9].mask = SQLITE_Defensive;
  sqlite3_db_config_aFlagOp[10].op = SQLITE_DBCONFIG_WRITABLE_SCHEMA;
  sqlite3_db_config_aFlagOp[10].mask = SQLITE_WriteSchema | SQLITE_NoSchemaError;
  sqlite3_db_config_aFlagOp[11].op = SQLITE_DBCONFIG_LEGACY_ALTER_TABLE;
  sqlite3_db_config_aFlagOp[11].mask = SQLITE_LegacyAlter;
  sqlite3_db_config_aFlagOp[12].op = SQLITE_DBCONFIG_DQS_DDL;
  sqlite3_db_config_aFlagOp[12].mask = SQLITE_DqsDDL;
  sqlite3_db_config_aFlagOp[13].op = SQLITE_DBCONFIG_DQS_DML;
  sqlite3_db_config_aFlagOp[13].mask = SQLITE_DqsDML;
  sqlite3_db_config_aFlagOp[14].op = SQLITE_DBCONFIG_LEGACY_FILE_FORMAT;
  sqlite3_db_config_aFlagOp[14].mask = SQLITE_LegacyFileFmt;
  sqlite3_db_config_aFlagOp[15].op = SQLITE_DBCONFIG_TRUSTED_SCHEMA;
  sqlite3_db_config_aFlagOp[15].mask = SQLITE_TrustedSchema;
  sqlite3_db_config_aFlagOp[16].op = SQLITE_DBCONFIG_STMT_SCANSTATUS;
  sqlite3_db_config_aFlagOp[16].mask = SQLITE_StmtScanStatus;
  sqlite3_db_config_aFlagOp[17].op = SQLITE_DBCONFIG_REVERSE_SCANORDER;
  sqlite3_db_config_aFlagOp[17].mask = SQLITE_ReverseOrder;
  sqlite3_db_config_aFlagOp[18].op = SQLITE_DBCONFIG_ENABLE_ATTACH_CREATE;
  sqlite3_db_config_aFlagOp[18].mask = SQLITE_AttachCreate;
  sqlite3_db_config_aFlagOp[19].op = SQLITE_DBCONFIG_ENABLE_ATTACH_WRITE;
  sqlite3_db_config_aFlagOp[19].mask = SQLITE_AttachWrite;
  sqlite3_db_config_aFlagOp[20].op = SQLITE_DBCONFIG_ENABLE_COMMENTS;
  sqlite3_db_config_aFlagOp[20].mask = SQLITE_Comments;
}

U0 SqInit_sqlite3_temp_directory()
{
  MemSet(&sqlite3_temp_directory,0,sizeof(U8 *));
}

U0 SqInit_sqlite3aEQb()
{
  MemSet(&sqlite3aEQb,0,sizeof(U8 *));
  sqlite3aEQb = &sqlite3UpperToLower[256 + 6 - OP_Ne];
}

U0 SqInit_sqlite3aGTb()
{
  MemSet(&sqlite3aGTb,0,sizeof(U8 *));
  sqlite3aGTb = &sqlite3UpperToLower[256 + 12 - OP_Ne];
}

U0 SqInit_sqlite3aLTb()
{
  MemSet(&sqlite3aLTb,0,sizeof(U8 *));
  sqlite3aLTb = &sqlite3UpperToLower[256 - OP_Ne];
}

U0 SqInit_statGetFuncdef()
{
  MemSet(&statGetFuncdef,0,sizeof(CFuncDef));
  statGetFuncdef.nArg = 1 + IsStat4;
  statGetFuncdef.funcFlags = SQLITE_UTF8;
  statGetFuncdef.xSFunc = &statGet;
  statGetFuncdef.zName = "stat_get";
}

U0 SqInit_statInitFuncdef()
{
  MemSet(&statInitFuncdef,0,sizeof(CFuncDef));
  statInitFuncdef.nArg = 4;
  statInitFuncdef.funcFlags = SQLITE_UTF8;
  statInitFuncdef.xSFunc = &statInit;
  statInitFuncdef.zName = "stat_init";
}

U0 SqInit_statPushFuncdef()
{
  MemSet(&statPushFuncdef,0,sizeof(CFuncDef));
  statPushFuncdef.nArg = 2 + IsStat4;
  statPushFuncdef.funcFlags = SQLITE_UTF8;
  statPushFuncdef.xSFunc = &statPush;
  statPushFuncdef.zName = "stat_push";
}

U0 SqInit_syncJournal_zerobyte()
{
  MemSet(&syncJournal_zerobyte,0,1);
}

U0 SqInit_vfsList()
{
  MemSet(&vfsList,0,sizeof(U8 *));
}

U0 SqInit_zeroItem()
{
  MemSet(&zeroItem,0,sizeof(CExprList_item));
}

U0 SqInitAddr0()
{
  sq_fn_getPageError=&getPageError;
  sq_fn_getPageNormal=&getPageNormal;
  sq_fn_sqlite3BinaryCompare=&sqlite3BinaryCompare;
  sq_fn_sqlite3ExprIfFalse=&sqlite3ExprIfFalse;
  sq_fn_sqlite3ExprIfTrue=&sqlite3ExprIfTrue;
  sq_fn_sqlite3ExprListDeleteGeneric=&sqlite3ExprListDeleteGeneric;
  sq_fn_sqlite3InitCallback=&sqlite3InitCallback;
  sq_fn_sqlite3RowSetClear=&sqlite3RowSetClear;
  sq_fn_sqlite3SelectPopWith=&sqlite3SelectPopWith;
}

U0 SqInitTables()
{//Once, before anything else of the database is used.
  SqInitAddr0;
  SqInit_MemJournalMethods;
  SqInit_aPragmaName;
  SqInit_aXformType;
  SqInit_autoIncrementEnd_autoIncEnd;
  SqInit_autoIncrementEnd_iLn;
  SqInit_columnNullValue_nullMem;
  SqInit_findElementWithHash_nullElement;
  SqInit_fkParentChildEq_tNumeric;
  SqInit_fmtinfo;
  SqInit_globInfo;
  SqInit_likeInfoAlt;
  SqInit_likeInfoNorm;
  SqInit_mem0;
  SqInit_openStatTable_aTable;
  SqInit_pcache1_g;
  SqInit_sqlite3Attach_attach_func;
  SqInit_sqlite3Autoext;
  SqInit_sqlite3AutoincrementBegin_autoInc;
  SqInit_sqlite3AutoincrementBegin_iLn;
  SqInit_sqlite3BtreeFakeValidCursor_fakeCursor;
  SqInit_sqlite3BuiltinExtensions;
  SqInit_sqlite3BuiltinFunctions;
  SqInit_sqlite3Config;
  SqInit_sqlite3Detach_detach_func;
  SqInit_sqlite3DigitPairs;
  SqInit_sqlite3ExprIsLikeOperator_aOp;
  SqInit_sqlite3Hooks;
  SqInit_sqlite3JoinType_aKeyword;
  SqInit_sqlite3MemSetDefault_defaultMethods;
  SqInit_sqlite3OomStr;
  SqInit_sqlite3OpenTempDatabase_flags;
  SqInit_sqlite3PCacheSetDefault_defaultMethods;
  SqInit_sqlite3ParseUri_aCacheMode;
  SqInit_sqlite3ParseUri_aOpenMode;
  SqInit_sqlite3PendingByte;
  SqInit_sqlite3Pragma_endCode;
  SqInit_sqlite3Pragma_iLn;
  SqInit_sqlite3Pragma_iLn2;
  SqInit_sqlite3Pragma_readCookie;
  SqInit_sqlite3Pragma_setCookie;
  SqInit_sqlite3Pragma_setMeta6;
  SqInit_sqlite3Prng;
  SqInit_sqlite3ProcessJoin_tkCoalesce;
  SqInit_sqlite3RegisterBuiltinFunctions_aBuiltinFunc;
  SqInit_sqlite3RegisterDateTimeFunctions_aDateTimeFuncs;
  SqInit_sqlite3SavedPrng;
  SqInit_sqlite3Stat;
  SqInit_sqlite3TreeTrace;
  SqInit_sqlite3VdbeExec_aFlag;
  SqInit_sqlite3VdbeExec_vfsFlags;
  SqInit_sqlite3VdbeGetOp_dummy;
  SqInit_sqlite3VdbeSerialGet_aFlag;
  SqInit_sqlite3WhereTrace;
  SqInit_sqlite3WindowFunctions_aWindowFuncs;
  SqInit_sqlite3_config_mAnytimeConfigOption;
  SqInit_sqlite3_data_directory;
  SqInit_sqlite3_db_config_aFlagOp;
  SqInit_sqlite3_temp_directory;
  SqInit_sqlite3aEQb;
  SqInit_sqlite3aGTb;
  SqInit_sqlite3aLTb;
  SqInit_statGetFuncdef;
  SqInit_statInitFuncdef;
  SqInit_statPushFuncdef;
  SqInit_syncJournal_zerobyte;
  SqInit_vfsList;
  SqInit_zeroItem;
}
;;

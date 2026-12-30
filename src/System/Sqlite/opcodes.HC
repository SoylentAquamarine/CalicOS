//opcodes.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

U8 *sqlite3OpcodeName_azName[194]=
{
 "Savepoint","AutoCommit","Transaction","Checkpoint","JournalMode","Vacuum","VFilter","VUpdate",
 "Init","Goto","Gosub","InitCoroutine","Yield","MustBeInt","Jump","Once","If","IfNot","IsType",
 "Not","IfNullRow","SeekLT","SeekLE","SeekGE","SeekGT","IfNoHope","NoConflict","NotFound",
 "Found","SeekRowid","NotExists","Last","IfSizeBetween","SorterSort","Sort","Rewind","IfEmpty",
 "SorterNext","Prev","Next","IdxLE","IdxGT","IdxLT","Or","And","IdxGE","IFindKey","RowSetRead",
 "RowSetTest","Program","FkIfZero","IsNull","NotNull","Ne","Eq","Gt","Le","Lt","Ge","ElseEq",
 "IfPos","IfNotZero","DecrJumpZero","IncrVacuum","VNext","Filter","PureFunc","Function",
 "Return","EndCoroutine","HaltIfNull","Halt","Integer","Int64","String","BeginSubrtn","Null",
 "SoftNull","Blob","Variable","Move","Copy","SCopy","IntCopy","FkCheck","ResultRow","CollSeq",
 "AddImm","RealAffinity","Cast","Permutation","Compare","IsTrue","ZeroOrNull","Offset","Column",
 "TypeCheck","Affinity","MakeRecord","Count","ReadCookie","SetCookie","ReopenIdx","BitAnd",
 "BitOr","ShiftLeft","ShiftRight","Add","Subtract","Multiply","Divide","Remainder","Concat",
 "OpenRead","OpenWrite","BitNot","OpenDup","OpenAutoindex","String8","OpenEphemeral",
 "SorterOpen","SequenceTest","OpenPseudo","Close","ColumnsUsed","SeekScan","SeekHit","Sequence",
 "NewRowid","Insert","RowCell","Delete","ResetCount","SorterCompare","SorterData","RowData",
 "Rowid","Stale","NullRow","SeekEnd","IdxInsert","SorterInsert","IdxDelete","DeferredSeek",
 "IdxRowid","FinishSeek","Destroy","DbLock","NoWriter","Clear","ResetSorter","CreateBtree",
 "SqlExec","ParseSchema","Real","LoadAnalysis","DropTable","DropIndex","DropTrigger",
 "IntegrityCk","RowSetAdd","Param","FkCounter","MemMax","OffsetLimit","AggInverse","AggStep",
 "AggStep1","AggValue","AggFinal","Expire","CursorLock","CursorUnlock","TableLock","VBegin",
 "VCreate","VDestroy","VOpen","VCheck","VInitIn","VColumn","VRename","Pagecount","MaxPgcnt",
 "ClrSubtype","GetSubtype","SetSubtype","FilterAdd","Trace","CursorHint","ReleaseReg","Noop",
 "Explain","Abortable"};

U8 *sqlite3OpcodeName(I32 i)
{
  return sqlite3OpcodeName_azName[i];
}
;;

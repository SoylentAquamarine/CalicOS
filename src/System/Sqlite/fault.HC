//fault.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

CBenignMallocHooks sqlite3Hooks;

//Register hooks to call when sqlite3BeginBenignMalloc() and
//sqlite3EndBenignMalloc() are called, respectively.
U0 sqlite3BenignMallocHooks(U0 (*xBenignBegin)(), U0 (*xBenignEnd)())
{
  ;
  sqlite3Hooks.xBenignBegin = xBenignBegin;
  sqlite3Hooks.xBenignEnd = xBenignEnd;
}

//This (sqlite3EndBenignMalloc()) is called by SQLite code to indicate that
//subsequent malloc failures are benign. A call to sqlite3EndBenignMalloc()
//indicates that subsequent malloc failures are non-benign.
U0 sqlite3BeginBenignMalloc()
{
  ;
  if (sqlite3Hooks.xBenignBegin) {
    sqlite3Hooks.xBenignBegin();
  }
}

U0 sqlite3EndBenignMalloc()
{
  ;
  if (sqlite3Hooks.xBenignEnd) {
    sqlite3Hooks.xBenignEnd();
  }
}
;;

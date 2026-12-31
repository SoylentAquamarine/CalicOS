//MakeSqlite.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

//#include this file to use the database: it loads Sqlite.BIN.Z, compiling it first if it
//isn't there. Delete Sqlite.BIN.Z after changing a source file. A program then gives each
//function it calls one extern, with the classes and constants of Sqlite.HH.
//The loaded names belong to the task that included this; a second include is not guarded.
Cd(__DIR__);;
if (!FileFind("Sqlite.BIN.Z"))
  Cmp("Sqlite",,"Sqlite");
Load("Sqlite");
extern U0 SqInitTables();
SqInitTables;  //the variables whose starting values are set by code
;;

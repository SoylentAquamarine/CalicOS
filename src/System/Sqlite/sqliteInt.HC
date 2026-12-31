//sqliteInt.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.

I32 sqlite3IsBinary(CCollSeq *p)
{
  I64 sq_t1;
  //assert( p==0 || p->xCmp!=sqlite3BinaryCompare
  //       || strcmp(p->zName,"BINARY")==0 );
  if (p == 0 || p->xCmp == sq_fn_sqlite3BinaryCompare) {
    sq_t1 = 1;
  } else {
    sq_t1 = 0;
  }
  return sq_t1;
}
;;

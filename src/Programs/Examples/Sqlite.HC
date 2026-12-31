//Sqlite.HC - a database from a program. More in $LK,"SQLite",A="FI:::/System/Help/Sqlite.DD"$.
//
//The public functions have the original's names, so SQLite's own documentation applies.

SqlLoad;	//on a line of its own: the sqlite3_ names are there from the next line on

U0 FruitText(U8 *fmt,U8 *from_database)
{//Never print text from a database as it is: a dollar sign in it starts a command.
  U8 *safe=SqlSafe(from_database);
  "" fmt,safe;
  Free(safe);
}

Bool FruitDo(Csqlite3 *db,U8 *sql)
{//Run statements that give no rows. Says what went wrong.
  if (sqlite3_exec(db,sql,NULL,NULL,NULL)) {
    FruitText("Error: %s\n",sqlite3_errmsg(db));
    return FALSE;
  }
  return TRUE;
}

U0 FruitAdd(Csqlite3_stmt *st,U8 *name,I64 count)
{//Values go in with sqlite3_bind_, not by building the statement's text.
  sqlite3_bind_text(st,1,name,-1,SQLITE_TRANSIENT);
  sqlite3_bind_int64(st,2,count);
  if (sqlite3_step(st)!=SQLITE_DONE)
    "Could not add a row.\n";
  sqlite3_reset(st);
}

U0 Fruit()
{
  Csqlite3 *db=NULL;
  Csqlite3_stmt *st=NULL;
  if (sqlite3_open("~/Fruit.db",&db)) {
    FruitText("Can't open: %s\n",sqlite3_errmsg(db));
    sqlite3_close(db);		//also after a failed open
    return;
  }
  FruitDo(db,"DROP TABLE IF EXISTS fruit;"
	"CREATE TABLE fruit(name TEXT, count INTEGER)");

  //Many inserts go between BEGIN and COMMIT: far faster, and all or nothing.
  FruitDo(db,"BEGIN");
  if (!sqlite3_prepare_v2(db,"INSERT INTO fruit VALUES(?1,?2)",-1,&st,NULL)) {
    FruitAdd(st,"apple",3);
    FruitAdd(st,"pear",12);
    FruitAdd(st,"plum",7);
  }
  sqlite3_finalize(st);
  FruitDo(db,"COMMIT");

  st=NULL;
  if (!sqlite3_prepare_v2(db,"SELECT name,count FROM fruit ORDER BY count",-1,&st,NULL))
    while (sqlite3_step(st)==SQLITE_ROW) {
      FruitText("%s: ",sqlite3_column_text(st,0));
      "%d\n",sqlite3_column_int64(st,1);
    }
  sqlite3_finalize(st);
  sqlite3_close(db);
}

Fruit;

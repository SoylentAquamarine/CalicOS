//Shell.HC - step 17, the batch half of shell.py: what needs no keyboard. shell.py puts the
//SQL files in C:/Temp and checks the files this leaves there. Cases.HC, made by shell.py, holds
//the statements taken from the help page, the guide and the example.

I64 ts_boot_adam=TaskMemUsed(adam_task);
I64 ts_before=HashFind("sqlite3_open",Fs->hash_table,HTG_ALL)!=NULL;
U8 *ts_log=StrNew("");

U0 TsLog(U8 *fmt,...)
{
  U8 *a=StrPrintJoin(NULL,fmt,argc,argv),*b=MStrPrint("%s%s\n",ts_log,a);
  Free(a);
  Free(ts_log);
  ts_log=b;
  FileWrite("C:/Temp/Log.TXT",ts_log,StrLen(ts_log));
}

U0 TsSave(U8 *file)
{
  I64 size;
  U8 *p=DocSave(DocPut,&size);
  FileWrite(file,p,size);
  Free(p);
}

I64 ts_t=cnts.jiffies;
SqlLoad(FALSE);		//as the help page does it for allocation counts, before any use
TsLog("first_ms %d",cnts.jiffies-ts_t);
TsLog("loaded_before %d",ts_before);
TsLog("adam_boot %d",ts_boot_adam);
TsLog("adam_added %d",TaskMemUsed(adam_task)-ts_boot_adam);

#include "C:/Temp/Cases.HC";

U0 TsSql(U8 *db,U8 *name)
{//The file name.sql through Sql(); what it prints goes to name.DD.
  U8 *in=MStrPrint("C:/Temp/%s.sql",name),*out=MStrPrint("C:/Temp/%s.DD",name),*sql;
  I64 rc,size;
  sql=FileRead(in,&size);
  DocClear;
  rc=Sql(db,sql);
  TsSave(out);
  TsLog("rc_%s %d",name,rc);
  Free(sql);
  Free(in);
  Free(out);
}

TsSql("C:/Temp/h.db","hostile");
TsSql("C:/Temp/s.db","shell");
TsSql("C:/Temp/e.db","errors");
TsSql("C:/Temp/e.db","errors2");
TsSql("C:/Temp/Linux.db","linux");
TsSql("C:/Temp/plain.txt","notadb");
TsSql("C:/NoSuch/x.db","nodir");
TsSql(NULL,"memory");

//A second window at the same file: one copy of SQLite, so its locks hold.
TsSql("C:/Temp/lock.db","lock1");
U0 TsBusy()
{
  Csqlite3 *db=NULL;
  I64 rc;
  sqlite3_open("C:/Temp/lock.db",&db);
  sqlite3_exec(db,"BEGIN IMMEDIATE",NULL,NULL,NULL);
  TsSql("C:/Temp/lock.db","lock2");
  sqlite3_exec(db,"ROLLBACK",NULL,NULL,NULL);
  sqlite3_close(db);
}
TsBusy;

//Closing a window in the middle of a transaction.
U0 TsKill(U8 *what,U8 *statement,I64 wait)
{
  CTask *t=User;
  Sleep(1000);
  XTalk(t,"Sql(\"C:/Temp/k.db\");\n");
  Sleep(1000);
  XTalk(t,"BEGIN;\n");
  XTalk(t,"INSERT INTO t VALUES(2);\n");
  Sleep(1500);
  TsLog("%s_journal_open %d",what,FileFind("C:/Temp/k.db-journal"));
  if (statement) {
    XTalk(t,"%s\n",statement);
    Sleep(wait);
  }
  Kill(t,FALSE);
  Sleep(3000);
  TsLog("%s_dead %d",what,!TaskValidate(t));
  TsLog("%s_journal_after %d",what,FileFind("C:/Temp/k.db-journal"));
}
TsSql("C:/Temp/k.db","kill0");
TsKill("idle",NULL,0);
TsSql("C:/Temp/k.db","kill1");
//Killed while rows are coming: inside SQLite or between two of its calls.
TsKill("busy","WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g) SELECT x FROM g;",300);
TsSql("C:/Temp/k.db","kill2");

//Loaded once: asking again costs nothing and says nothing.
ts_t=cnts.jiffies;
DocClear;
SqlLoad;
TsSave("C:/Temp/again.DD");
TsLog("again_ms %d",cnts.jiffies-ts_t);

//The stamp: the compiled file is made again only when a source changes.
DocClear;
TsLog("same %d",SqlCompile);
TsSave("C:/Temp/same.DD");
FileWrite("C:/System/Sqlite/Zz.HC","//x\n",4);
DocClear;
TsLog("changed %d",SqlCompile);
TsSave("C:/Temp/changed.DD");
Del("C:/System/Sqlite/Zz.HC");
TsLog("restored %d",SqlCompile);	//the typed run takes this file over
TsLog("END");

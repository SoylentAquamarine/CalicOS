//FullDisk.HC - step 16 (full.py full): a real disk that fills up, E: of 8 MB.
#include "C:/Temp/Full"

#define FD_DB	"E:/full.db"

U8 *fd_pad;		//8 MB of zeros for the filler

U0 FdFill(I64 keep)
{//E:/filler takes what is free but keep bytes. FD_FREE: what the empty disk holds (full.py).
  CDirEntry de;
  I64 pad=FD_FREE-keep;
  Del("E:/filler",FALSE,FALSE,FALSE);
  if (FileFind(FD_DB,&de))
    pad-=(de.size+1023)&~1023;
  if (pad<=0)
    return;
  try
    FileWrite("E:/filler",fd_pad,Min(pad,0x800000));
  catch {
    TOut("the filler did not fit\n");
    Fs->catch_except=TRUE;
  }
}

U0 FdFresh(Csqlite3 **db,I64 page,U8 *mode)
{
  U8 *s;
  Del(FD_DB,FALSE,FALSE,FALSE);
  Del("E:/full.db-journal",FALSE,FALSE,FALSE);
  FuCheck(!sqlite3_open(FD_DB,db),"open");
  s=MStrPrint("PRAGMA page_size=%d; PRAGMA journal_mode=%s; PRAGMA cache_size=10;"
      "CREATE TABLE t(a INTEGER PRIMARY KEY, b, c); CREATE INDEX tb ON t(b);"
      "WITH RECURSIVE g(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM g WHERE x<300) "
      "INSERT INTO t SELECT x, x%%7, printf('%%.*c', 500, 'k') FROM g",page,mode);
  FuCheck(!FuExec(*db,s),"start data");
  Free(s);
}

U0 FdChain(U8 *name,U8 *what)
{//The file holds as many clusters as its size needs, no more.
  CDirEntry de;
  CDrv *dv=Let2Drv(*name);
  I64 c,n=0,need;
  if (!FileFind(name,&de))
    return;
  Free(de.full_name);
  need=(de.size+dv->spc*512-1)/(dv->spc*512);
  for (c=de.clus;2<=c && c<dv->fat_limit && n<100000;c=ClusNumNext(dv,c,1))
    n++;
  FuCheck(n==need,what);
  if (n!=need)
    TOut("  %s: %d bytes, %d clusters, needs %d (%s)\n",name,de.size,n,need,what);
}

U0 FdAfter(Csqlite3 **db,I64 want,U8 *what,I64 rc)
{//After a statement that did not fit: the error, the old data, on this connection and a new one.
  FuCheck(rc==SQLITE_FULL,what);
  if (rc!=SQLITE_FULL)
    TOut("  %s gave %d\n",what,rc);
  if (!sqlite3_get_autocommit(*db))
    FuExec(*db,"ROLLBACK");
  FuCheck(FuSound(*db),what);
  FuCheck(FuState(*db)==want,what);
  FuCheck(!sqlite3_close(*db),"close");
  FdChain(FD_DB,what);
  FuCheck(!sqlite3_open(FD_DB,db),"open again");
  FuCheck(FuSound(*db),what);
  FuCheck(FuState(*db)==want,what);
}

#define FD_GROW	"WITH RECURSIVE g(x) AS (SELECT 1000 UNION ALL SELECT x+1 FROM g WHERE x<%d) " \
		"INSERT INTO t SELECT x, x%%7, zeroblob(%d) FROM g"

U0 FdMain()
{
  Csqlite3 *db=NULL;
  I64 i,want,rc,commits,free_k,sweeps=0,points=0;
  U8 *s,*modes[4];
  modes[0]="delete";
  modes[1]="truncate";
  modes[2]="persist";
  modes[3]="memory";
  sqlite3_initialize;

  //1. commit after commit until the disk is full
  FdFresh(&db,1024,"delete");
  commits=0;
  do {
    want=FuState(db);
    s=MStrPrint("BEGIN; INSERT INTO t(b,c) SELECT b, c FROM t LIMIT 700; COMMIT");
    rc=FuExec(db,s);
    Free(s);
    commits++;
  } while (!rc && commits<100);
  TOut("filled after %d commits\n",commits-1);
  FdAfter(&db,want,"commit until full",rc);
  //rows deleted leave room inside the file. A DELETE needs a journal first, for every page it changes:
  //a small one fits, for a large one there may be no room. Then the journal in memory is the way out.
  FuCheck(!FuExec(db,"DELETE FROM t WHERE a=5"),"delete one row on a full disk");	//A small journal fits
  rc=FuExec(db,"DELETE FROM t WHERE a%2");
  TOut("delete on the full disk: %d\n",rc);
  FuCheck(rc==SQLITE_OK || rc==SQLITE_FULL,"delete on a full disk");
  if (rc) {
    FuCheck(FuSound(db),"sound after the delete that did not fit");
    FuCheck(!FuExec(db,"PRAGMA journal_mode=memory; DELETE FROM t WHERE a%2"),
	"delete with the journal in memory");
  }
  FuCheck(!FuExec(db,"INSERT INTO t(b,c) VALUES(1,'after')"),"insert after");
  FuCheck(FuSound(db),"sound after");
  FuCheck(!sqlite3_close(db),"close");

  //2. one statement far too large, with every journal mode (memory: nothing on the disk)
  for (i=0;i<4;i++) {
    FdFresh(&db,512+512*(i&1),modes[i]);
    want=FuState(db);
    s=MStrPrint(FD_GROW,4000,4000);
    rc=FuExec(db,s);
    Free(s);
    FdAfter(&db,want,modes[i],rc);
    FuCheck(!sqlite3_close(db),"close");
  }

  //3. the free space varied: the disk fills at another call each time (a journal being made,
  //   growing, the database growing, the commit)
  fd_pad=CAlloc(0x800000);
  for (i=0;i<60;i++) {
    Del("E:/filler",FALSE,FALSE,FALSE);
    FdFresh(&db,512<<(i%3),modes[i%3]);
    free_k=i*14;			//KB to leave free: 0..826
    FdFill(free_k*1024);
    want=FuState(db);
    rc=FuExec(db,"BEGIN; UPDATE t SET b=b+1, c=c||c; INSERT INTO t(b,c) SELECT b,c FROM t; COMMIT");
    if (rc) {
      points++;
      FdAfter(&db,want,"sweep",rc);
    } else
      FuCheck(FuSound(db),"sweep that fitted");
    FuCheck(!sqlite3_close(db),"close");
    sweeps++;
  }
  TOut("free space varied %d times, %d of them filled the disk\n",sweeps,points);
  Del("E:/filler",FALSE,FALSE,FALSE);

  //4. VACUUM and CREATE INDEX without room
  FdFresh(&db,1024,"delete");
  s=MStrPrint(FD_GROW,3600,1000);
  FuCheck(!FuExec(db,s),"2.6 MB more");
  Free(s);
  want=FuState(db);
  FdFill(200*1024);
  FdAfter(&db,want,"vacuum",FuExec(db,"VACUUM"));
  FdAfter(&db,want,"create index",FuExec(db,"CREATE INDEX tc ON t(c, b)"));
  Del("E:/filler",FALSE,FALSE,FALSE);
  FuCheck(!FuExec(db,"VACUUM"),"vacuum with room");
  FuCheck(FuSound(db),"sound after vacuum");
  FuCheck(!sqlite3_close(db),"close");

  //5. two databases in one transaction (a super-journal), the second one does not fit
  Del("E:/two.db",FALSE,FALSE,FALSE);
  FdFresh(&db,1024,"delete");
  FuCheck(!FuExec(db,"ATTACH 'E:/two.db' AS two; CREATE TABLE two.u(x)"),"attach");
  want=FuState(db);
  rc=FuExec(db,"BEGIN; UPDATE t SET b=b+1; INSERT INTO two.u SELECT zeroblob(40000) FROM t; COMMIT");
  FuCheck(rc==SQLITE_FULL,"two files");
  if (!sqlite3_get_autocommit(db))
    FuExec(db,"ROLLBACK");
  FuCheck(FuSound(db),"two: main");
  FuCheck(FuSound(db,"two"),"two: second");
  FuCheck(FuState(db)==want,"two: data");
  FuCheck(FuNum(db,"SELECT count(*) FROM two.u")==0,"two: rows");
  FuCheck(!sqlite3_close(db),"close");
  FdChain(FD_DB,"two: main");
  FdChain("E:/two.db","two: second");
}

TStart("C:/Temp/Ops.TXT");
FdMain;
TOut("checks %d bad %d\nEND\n",fu_checks,fu_bad);
TSave("C:/Temp/Test.TXT");

//Pager.HC - step 10, the pager on the operating system layer (pager.py): a script of calls of
//the pager's own functions. A VFS in front of ours writes down every call that changes something
//and can "die" after a chosen number of them, which leaves the disk as a stopped machine would.
//The host runs the same script on the original's pager and compares line by line.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"
#include "C:/Temp/VfsShim"

#define PG_N	4		//pagers
#define PG_EXTRA 16

CPager *pg_p[PG_N];
CPgHdr *pg_one[PG_N];
I64 pg_size[PG_N];
U8 *pg_name[PG_N];
Bool pg_bad[PG_N];		//a change failed: a B-tree would now roll back, not commit

//---- the pager's callbacks

U0 PgReinit(CPgHdr *p)
{//A page was read back from the journal: the B-tree would look at it again.
  no_warn p;
}

I32 PgBusy(U8 *arg)
{//Don't wait for a lock.
  no_warn arg;
  return 0;
}

//---- commands

I64 OtFiles()
{//Files the operating system layer holds open.
  CSqNode *n=sq_os_nodes;
  I64 count=0;
  while (n) {
    count++;
    n=n->next;
  }
  return count;
}

I64 PgPage(I64 i,I64 pgno,CPgHdr **page)
{
  *page=NULL;
  return sqlite3PagerGet(pg_p[i],pgno,page,0);
}

U0 PgOpen(I64 i)
{//NEW i path pagesize journalmode sync cache vfsflags
  U8 name[256],*z;
  I64 mode,sync,cache,flags,rc;
  U32 size;
  TWord(name);
  size=TNum;
  mode=TNum;
  sync=TNum;
  cache=TNum;
  flags=TNum;
  Free(pg_name[i]);
  z=CAlloc(StrLen(name)+8);		//the pager reads parameters behind the name
  StrCpy(z,name);
  pg_name[i]=z;
  pg_one[i]=NULL;
  rc=sqlite3PagerOpen(&sh_vfs,&pg_p[i],z,PG_EXTRA,0,flags,&PgReinit);
  if (rc) {
    pg_p[i]=NULL;
    TOut("%d\n",rc);
    return;
  }
  sqlite3PagerSetBusyHandler(pg_p[i],&PgBusy,NULL);
  rc=sqlite3PagerSetPagesize(pg_p[i],&size,-1);
  pg_size[i]=size;
  sqlite3PagerSetFlags(pg_p[i],sync);
  sqlite3PagerSetCachesize(pg_p[i],cache);
  mode=sqlite3PagerSetJournalMode(pg_p[i],mode);
  TOut("%d %d %d %d\n",rc,size,mode,sqlite3PagerIsreadonly(pg_p[i]));
}

U0 PgClose(I64 i)
{
  if (pg_one[i])
    sqlite3PagerUnrefPageOne(pg_one[i]);
  pg_one[i]=NULL;
  if (pg_p[i])
    TOut("%d\n",sqlite3PagerClose(pg_p[i],NULL));
  else
    TOut("-\n");
  pg_p[i]=NULL;
}

U0 PgHashFile(U8 *name)
{
  U8 *d;
  I64 size=0;
  CDirEntry de;
  if (FileFind(name,&de,FUF_JUST_FILES)) {
    Free(de.full_name);
    d=FileRead(name,&size);
    TOut("%d %X\n",size,THash(d,size));
    Free(d);
  } else
    TOut("none\n");
}

U0 PgCopy(U8 *from,U8 *to)
{
  U8 *d;
  I64 size=0;
  CDirEntry de;
  if (FileFind(to,&de,FUF_JUST_FILES)) {
    Free(de.full_name);
    Del(to,FALSE,FALSE,FALSE);
  }
  if (FileFind(from,&de,FUF_JUST_FILES)) {
    Free(de.full_name);
    d=FileRead(from,&size);
    FileWrite(to,d,size);
    Free(d);
  }
  TOut("%d\n",size);
}

U0 PgLine(U8 *cmd)
{
  U8 a[256],b[256],hex[2048],*data;
  I64 i,pgno,off,n,rc,rc2,k,from,to,hits;
  CPgHdr *page;
  U32 count;
  if (!StrCmp(cmd,"SAY")) {		//a word to the host now, over the serial port
    TWord(a);
    TWord(b);
    SqSerial("SQ-%s %s\n",a,b);
  } else if (!StrCmp(cmd,"NEW"))
    PgOpen(TNum);
  else if (!StrCmp(cmd,"X"))
    PgClose(TNum);
  else if (!StrCmp(cmd,"CP")) {
    TWord(a);
    TWord(b);
    PgCopy(a,b);
  } else if (!StrCmp(cmd,"H")) {
    TWord(a);
    PgHashFile(a);
  } else if (!StrCmp(cmd,"DIE")) {	//DIE after torn
    sh_left=TNum;
    sh_torn=TNum;
    sh_dead=FALSE;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"REVIVE")) {
    sh_left=-1;
    TOut("%d\n",sh_dead);
    sh_dead=FALSE;
  } else if (!StrCmp(cmd,"RS")) {
    sqlite3_randomness(0,NULL);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"TRACE")) {
    sh_trace=TNum;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"RO")) {	//make a drive read only
    TWord(a);
    Let2BlkDev(*a)->flags|=BDF_READ_ONLY;
    TOut("ok\n");
  } else {
    i=TNum;
    if (!pg_p[i]) {
      TOut("closed\n");
      return;
    }
    if (!StrCmp(cmd,"L")) {		//shared lock, and page 1 held as the B-tree holds it
      rc=sqlite3PagerSharedLock(pg_p[i]);
      count=0;
      if (!rc && !pg_one[i])
	rc=PgPage(i,1,&pg_one[i]);
      if (!rc)
	sqlite3PagerPagecount(pg_p[i],&count);
      TOut("%d %d\n",rc,count);
    } else if (!StrCmp(cmd,"U")) {	//let page 1 go: the pager unlocks
      if (pg_one[i])
	sqlite3PagerUnrefPageOne(pg_one[i]);
      pg_one[i]=NULL;
      TOut("ok\n");
    } else if (!StrCmp(cmd,"B")) {
      k=TNum;
      pg_bad[i]=FALSE;
      TOut("%d\n",sqlite3PagerBegin(pg_p[i],k,0));
    } else if (!StrCmp(cmd,"SO")) {	//SO i n: savepoints up to n
      n=TNum;
      TOut("%d\n",sqlite3PagerOpenSavepoint(pg_p[i],n));
    } else if (!StrCmp(cmd,"SP")) {	//SP i op index: 1 release, 2 roll back
      k=TNum;
      n=TNum;
      TOut("%d\n",sqlite3PagerSavepoint(pg_p[i],k,n));
    } else if (!StrCmp(cmd,"XL")) {
      TOut("%d\n",sqlite3PagerExclusiveLock(pg_p[i]));
    } else if (!StrCmp(cmd,"P")) {	//P i pgno offset hexbytes
      pgno=TNum;
      off=TNum;
      TWord(hex);
      rc=PgPage(i,pgno,&page);
      if (!rc) {
	rc=sqlite3PagerWrite(page);
	if (!rc) {
	  data=sqlite3PagerGetData(page);
	  for (k=0;hex[2*k];k++) {
	    from=hex[2*k]-'0';
	    to=hex[2*k+1]-'0';
	    if (from>9)
	      from-='A'-'0'-10;
	    if (to>9)
	      to-='A'-'0'-10;
	    data[off+k]=from*16+to;
	  }
	}
	sqlite3PagerUnref(page);
      }
      if (rc)
	pg_bad[i]=TRUE;
      TOut("%d\n",rc);
    } else if (!StrCmp(cmd,"F")) {	//F i pgno seed: the whole page a pattern
      pgno=TNum;
      n=TNum;
      rc=PgPage(i,pgno,&page);
      if (!rc) {
	rc=sqlite3PagerWrite(page);
	if (!rc)
	  TPattern(sqlite3PagerGetData(page),pg_size[i],n);
	sqlite3PagerUnref(page);
      }
      if (rc)
	pg_bad[i]=TRUE;
      TOut("%d\n",rc);
    } else if (!StrCmp(cmd,"A")) {	//A i pgno from to: runs of 8 equal letters changed
      pgno=TNum;
      from=TNum;
      to=TNum;
      hits=0;
      rc=PgPage(i,pgno,&page);
      if (!rc) {
	data=sqlite3PagerGetData(page);
	off=0;
	while (off+8<=pg_size[i] && !rc) {
	  for (k=0;k<8 && data[off+k]==from;k++);
	  if (k==8) {
	    if (!hits)
	      rc=sqlite3PagerWrite(page);
	    if (!rc) {
	      MemSet(data+off,to,8);
	      hits++;
	    }
	    off+=8;
	  } else
	    off++;
	}
	sqlite3PagerUnref(page);
      }
      if (rc)
	pg_bad[i]=TRUE;
      TOut("%d %d\n",rc,hits);
    } else if (!StrCmp(cmd,"G")) {
      pgno=TNum;
      rc=PgPage(i,pgno,&page);
      if (!rc) {
	TOut("%d %X\n",rc,THash(sqlite3PagerGetData(page),pg_size[i]));
	sqlite3PagerUnref(page);
      } else
	TOut("%d\n",rc);
    } else if (!StrCmp(cmd,"N")) {
      count=0;
      sqlite3PagerPagecount(pg_p[i],&count);
      TOut("%d\n",count);
    } else if (!StrCmp(cmd,"T")) {
      n=TNum;
      sqlite3PagerTruncateImage(pg_p[i],n);
      TOut("ok\n");
    } else if (!StrCmp(cmd,"C")) {
      if (pg_bad[i]) {
	TOut("skip\n");
	return;
      }
      rc=sqlite3PagerCommitPhaseOne(pg_p[i],NULL,0);
      rc2=-1;
      if (!rc)
	rc2=sqlite3PagerCommitPhaseTwo(pg_p[i]);
      TOut("%d %d\n",rc,rc2);
    } else if (!StrCmp(cmd,"R")) {
      TOut("%d\n",sqlite3PagerRollback(pg_p[i]));
    } else
      TOut("?? %s\n",cmd);
  }
}

U0 PgMain()
{
  U8 cmd[256];
  I64 before=0,n=0,i,depth;
  U8 *lo,*hi,*low;
  CTaskStk *stk=Fs->stk;
  for (i=0;i<PG_N;i++) {
    pg_p[i]=NULL;
    pg_one[i]=NULL;
    pg_name[i]=NULL;
  }
  SqInitTables;
  i=sqlite3_initialize;
  ShInit;
  TStart("C:/Temp/Ops.TXT");
  TOut("# init %d\n",i);
  //paint the free part of the stack
  lo=&stk->stk_base;
  hi=lo+stk->stk_size;
  MemSet(lo,0xA5,GetRSP-lo-0x200);
  while (*t_in) {
    if (TWord(cmd)) {
      if (!StrCmp(cmd,"MEMBASE")) {
	before=TUsed;
	TOut("ok\n");
      } else if (!StrCmp(cmd,"MEM"))
	TOut("# mem %d %d\n",TUsed-before,OtFiles);
      else
	PgLine(cmd);
    }
    TEndLine;
    n++;
    if (!(n%500))
      SqSerial("cmd %d\n",n);
  }
  low=lo;
  while (low<hi && *low==0xA5)
    low++;
  depth=hi-low;
  TOut("# stack %d of %d\n",depth,stk->stk_size);
  TOut("END %d\n",n);
  TSave("C:/Temp/Test.TXT");
}

PgMain;

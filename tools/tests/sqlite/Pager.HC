//Pager.HC - step 10, the pager on the operating system layer (pager.py): a script of calls of
//the pager's own functions. A VFS in front of ours writes down every call that changes something
//and can "die" after a chosen number of them, which leaves the disk as a stopped machine would.
//The host runs the same script on the original's pager and compares line by line.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"

#define PG_N	4		//pagers
#define PG_EXTRA 16

class CShim
{
  Csqlite3_file base;
  Csqlite3_file *real;		//ours, behind this structure
  I64 kind;			//'D' database, 'J' journal, '?' other
};

Csqlite3_io_methods sh_io;
Csqlite3_vfs sh_vfs;
I64 sh_left,sh_torn,sh_dead,sh_trace,sh_ops;

CPager *pg_p[PG_N];
CPgHdr *pg_one[PG_N];
I64 pg_size[PG_N];
U8 *pg_name[PG_N];
Bool pg_bad[PG_N];		//a change failed: a B-tree would now roll back, not commit

U0 ShNote(U8 *fmt,...)
{
  U8 *s;
  if (!sh_trace)
    return;
  s=StrPrintJoin(NULL,fmt,argc,argv);
  TOut("t %s\n",s);
  Free(s);
}

Bool ShAlive()
{//One more call that changes the disk. FALSE from the chosen one on.
  if (sh_dead)
    return FALSE;
  sh_ops++;
  if (sh_left>=0) {
    if (!sh_left) {
      sh_dead=TRUE;
      return FALSE;
    }
    sh_left--;
  }
  return TRUE;
}

I32 ShClose(Csqlite3_file *f)
{
  CShim *s=f(CShim *);
  I64 rc;
  ShNote("c %c",s->kind);
  rc=s->real->pMethods->xClose(s->real);
  s->base.pMethods=NULL;
  return rc;
}

I32 ShRead(Csqlite3_file *f,U8 *buf,I32 amt,I64 pos)
{
  CShim *s=f(CShim *);
  return s->real->pMethods->xRead(s->real,buf,amt,pos);
}

I32 ShWrite(Csqlite3_file *f,U8 *buf,I32 amt,I64 pos)
{
  CShim *s=f(CShim *);
  Bool was=sh_dead;
  if (!ShAlive) {
    if (!was && sh_torn && amt>1)	//the machine stopped in the middle of this write
      s->real->pMethods->xWrite(s->real,buf,amt/2,pos);
    return SQLITE_IOERR_WRITE;
  }
  ShNote("w %c %d %d %X",s->kind,pos,amt,THash(buf,amt));
  return s->real->pMethods->xWrite(s->real,buf,amt,pos);
}

I32 ShTruncate(Csqlite3_file *f,I64 size)
{
  CShim *s=f(CShim *);
  if (!ShAlive)
    return SQLITE_IOERR_TRUNCATE;
  ShNote("t %c %d",s->kind,size);
  return s->real->pMethods->xTruncate(s->real,size);
}

I32 ShSync(Csqlite3_file *f,I32 flags)
{
  CShim *s=f(CShim *);
  if (!ShAlive)
    return SQLITE_IOERR_FSYNC;
  ShNote("s %c %d",s->kind,flags);
  return s->real->pMethods->xSync(s->real,flags);
}

I32 ShFileSize(Csqlite3_file *f,I64 *size)
{
  CShim *s=f(CShim *);
  return s->real->pMethods->xFileSize(s->real,size);
}

I32 ShLock(Csqlite3_file *f,I32 level)
{
  CShim *s=f(CShim *);
  I64 rc=s->real->pMethods->xLock(s->real,level);
  ShNote("l %c %d %d",s->kind,level,rc);
  return rc;
}

I32 ShUnlock(Csqlite3_file *f,I32 level)
{
  CShim *s=f(CShim *);
  I64 rc=s->real->pMethods->xUnlock(s->real,level);
  ShNote("u %c %d %d",s->kind,level,rc);
  return rc;
}

I32 ShCheck(Csqlite3_file *f,I32 *res)
{
  CShim *s=f(CShim *);
  return s->real->pMethods->xCheckReservedLock(s->real,res);
}

I32 ShControl(Csqlite3_file *f,I32 op,U8 *arg)
{
  no_warn f,op,arg;
  return SQLITE_NOTFOUND;
}

I32 ShSector(Csqlite3_file *f)
{
  CShim *s=f(CShim *);
  return s->real->pMethods->xSectorSize(s->real);
}

I32 ShDevice(Csqlite3_file *f)
{
  CShim *s=f(CShim *);
  return s->real->pMethods->xDeviceCharacteristics(s->real);
}

I32 ShOpen(Csqlite3_vfs *vfs,U8 *name,Csqlite3_file *f,I32 flags,I32 *out)
{
  CShim *s=f(CShim *);
  I64 rc;
  U8 *mem=f;
  no_warn vfs;
  s->base.pMethods=NULL;
  s->real=mem+sizeof(CShim);
  s->kind='?';
  if (flags&SQLITE_OPEN_MAIN_DB)
    s->kind='D';
  if (flags&SQLITE_OPEN_MAIN_JOURNAL)
    s->kind='J';
  if (sh_dead && flags&SQLITE_OPEN_CREATE && s->kind!='D')
    return SQLITE_CANTOPEN;
  rc=sq_os_vfs.xOpen(&sq_os_vfs,name,s->real,flags,out);
  ShNote("o %c %X %d",s->kind,flags,rc);
  if (s->real->pMethods)
    s->base.pMethods=&sh_io;
  return rc;
}

I32 ShDelete(Csqlite3_vfs *vfs,U8 *name,I32 dir_sync)
{
  no_warn vfs;
  if (!ShAlive)
    return SQLITE_IOERR_DELETE;
  ShNote("d %s %d",name,dir_sync);
  return sq_os_vfs.xDelete(&sq_os_vfs,name,dir_sync);
}

I32 ShAccess(Csqlite3_vfs *vfs,U8 *name,I32 flags,I32 *res)
{
  I64 rc;
  no_warn vfs;
  rc=sq_os_vfs.xAccess(&sq_os_vfs,name,flags,res);
  ShNote("a %s %d",name,*res);
  return rc;
}

I32 ShFull(Csqlite3_vfs *vfs,U8 *name,I32 size,U8 *out)
{
  no_warn vfs;
  return sq_os_vfs.xFullPathname(&sq_os_vfs,name,size,out);
}

I32 ShRandomness(Csqlite3_vfs *vfs,I32 n,U8 *out)
{//The same "random" bytes on both sides: then journals can be compared byte for byte.
  I64 i;
  no_warn vfs;
  for (i=0;i<n;i++)
    out[i]=i*7+3;
  return n;
}

U0 ShInit()
{
  sh_left=-1;
  sh_torn=sh_dead=sh_ops=0;
  sh_trace=TRUE;
  MemSet(&sh_io,0,sizeof(Csqlite3_io_methods));
  sh_io.iVersion=1;
  sh_io.xClose=&ShClose;
  sh_io.xRead=&ShRead;
  sh_io.xWrite=&ShWrite;
  sh_io.xTruncate=&ShTruncate;
  sh_io.xSync=&ShSync;
  sh_io.xFileSize=&ShFileSize;
  sh_io.xLock=&ShLock;
  sh_io.xUnlock=&ShUnlock;
  sh_io.xCheckReservedLock=&ShCheck;
  sh_io.xFileControl=&ShControl;
  sh_io.xSectorSize=&ShSector;
  sh_io.xDeviceCharacteristics=&ShDevice;
  MemCpy(&sh_vfs,&sq_os_vfs,sizeof(Csqlite3_vfs));
  sh_vfs.zName="test";
  sh_vfs.pNext=NULL;
  sh_vfs.szOsFile=sizeof(CShim)+sq_os_vfs.szOsFile;
  sh_vfs.xOpen=&ShOpen;
  sh_vfs.xDelete=&ShDelete;
  sh_vfs.xAccess=&ShAccess;
  sh_vfs.xFullPathname=&ShFull;
  sh_vfs.xRandomness=&ShRandomness;
  sqlite3_vfs_register(&sh_vfs,1);	//the default: SQLite's random numbers come from it
}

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

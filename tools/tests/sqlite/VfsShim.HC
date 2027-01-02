//VfsShim.HC - a VFS in front of CalicOS's own that writes down every call that changes something,
//can "die" after a chosen number of them (which leaves the disk as a stopped machine would) and
//gives the same "random" bytes every time. Used by Pager.HC (step 10) and Btree.HC (step 11).
//The job includes C:/Temp/Sq/Files and TLib first, and calls ShInit after sqlite3_initialize.

class CShim
{
  Csqlite3_file base;
  Csqlite3_file *real;		//ours, behind this structure
  I64 kind;			//'D' database, 'J' journal, '?' other
};

Csqlite3_io_methods sh_io;
Csqlite3_vfs sh_vfs;
I64 sh_left,sh_torn,sh_dead,sh_trace,sh_ops;
I64 sh_seed=3;			//what the "random" bytes start from
U0 (*sh_power)()=NULL;		//called when the machine stops: a power cut, not only a stop (Power.HC)
I64 sh_fkind,sh_fn=-1,sh_frc,sh_fsticky;	//one kind of call that fails (Stress.HC)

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
      if (sh_power)
	(*sh_power)();
      return FALSE;
    }
    sh_left--;
  }
  return TRUE;
}

I64 ShFault(I64 kind)
{//The result code this call is to fail with, or 0.
  if (sh_fn<0 || kind!=sh_fkind)
    return 0;
  if (sh_fn) {
    sh_fn--;
    return 0;
  }
  if (!sh_fsticky)
    sh_fn=-1;
  return sh_frc;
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
  if (ShFault('r'))
    return sh_frc;
  return s->real->pMethods->xRead(s->real,buf,amt,pos);
}

I32 ShWrite(Csqlite3_file *f,U8 *buf,I32 amt,I64 pos)
{
  CShim *s=f(CShim *);
  Bool was=sh_dead;
  if (ShFault('w'))
    return sh_frc;
  if (!ShAlive) {
    if (!was && sh_torn && !sh_power && amt>1)	//the machine stopped in the middle of this write
      s->real->pMethods->xWrite(s->real,buf,amt/2,pos);
    return SQLITE_IOERR_WRITE;
  }
  ShNote("w %c %d %d %X",s->kind,pos,amt,THash(buf,amt));
  return s->real->pMethods->xWrite(s->real,buf,amt,pos);
}

I32 ShTruncate(Csqlite3_file *f,I64 size)
{
  CShim *s=f(CShim *);
  if (ShFault('t'))
    return sh_frc;
  if (!ShAlive)
    return SQLITE_IOERR_TRUNCATE;
  ShNote("t %c %d",s->kind,size);
  return s->real->pMethods->xTruncate(s->real,size);
}

I32 ShSync(Csqlite3_file *f,I32 flags)
{
  CShim *s=f(CShim *);
  if (ShFault('s'))
    return sh_frc;
  if (!ShAlive)
    return SQLITE_IOERR_FSYNC;
  ShNote("s %c %d",s->kind,flags);
  return s->real->pMethods->xSync(s->real,flags);
}

I32 ShFileSize(Csqlite3_file *f,I64 *size)
{
  CShim *s=f(CShim *);
  if (ShFault('z'))
    return sh_frc;
  return s->real->pMethods->xFileSize(s->real,size);
}

I32 ShLock(Csqlite3_file *f,I32 level)
{
  CShim *s=f(CShim *);
  I64 rc;
  if (ShFault('l'))
    return sh_frc;
  rc=s->real->pMethods->xLock(s->real,level);
  ShNote("l %c %d %d",s->kind,level,rc);
  return rc;
}

I32 ShUnlock(Csqlite3_file *f,I32 level)
{
  CShim *s=f(CShim *);
  I64 rc;
  if (ShFault('u'))
    return sh_frc;
  rc=s->real->pMethods->xUnlock(s->real,level);
  ShNote("u %c %d %d",s->kind,level,rc);
  return rc;
}

I32 ShCheck(Csqlite3_file *f,I32 *res)
{
  CShim *s=f(CShim *);
  if (ShFault('k'))
    return sh_frc;
  return s->real->pMethods->xCheckReservedLock(s->real,res);
}

I32 ShControl(Csqlite3_file *f,I32 op,U8 *arg)
{
  CShim *s=f(CShim *);
  if (sh_dead)
    return SQLITE_NOTFOUND;
  return s->real->pMethods->xFileControl(s->real,op,arg);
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
  if (ShFault('o'))
    return sh_frc;
  rc=sq_os_vfs.xOpen(&sq_os_vfs,name,s->real,flags,out);
  ShNote("o %c %X %d",s->kind,flags,rc);
  if (s->real->pMethods)
    s->base.pMethods=&sh_io;
  return rc;
}

I32 ShDelete(Csqlite3_vfs *vfs,U8 *name,I32 dir_sync)
{
  no_warn vfs;
  if (ShFault('d'))
    return sh_frc;
  if (!ShAlive)
    return SQLITE_IOERR_DELETE;
  ShNote("d %s %d",name,dir_sync);
  return sq_os_vfs.xDelete(&sq_os_vfs,name,dir_sync);
}

I32 ShAccess(Csqlite3_vfs *vfs,U8 *name,I32 flags,I32 *res)
{
  I64 rc;
  no_warn vfs;
  if (ShFault('a'))
    return sh_frc;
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
    out[i]=i*7+sh_seed;
  return n;
}

U0 ShInit()
{
  sh_left=sh_fn=-1;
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
;;

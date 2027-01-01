//os_calicos.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.
//This file is a copy of tools/sqlite-translate/runtime/os_calicos.HC, which is
//written by hand: change it there.

//os_calicos.HC - SQLite's operating system layer for CalicOS (its "VFS"). Written by hand: there
//is no original. It has the shape of SQLite's own example test_demovfs.c, and behaves as
//os_unix.c does where a program could tell the difference.
//
//Files are read and written through the kernel's cluster and block functions, not FOpen():
//that gives any byte position, an exact size and a directory entry we decide about.
//
//  - Small writes are held back in memory and go out together, up to SQOS_HOLD bytes that lie
//    side by side (see "writes held back" below). They are on the disk when xSync returns.
//    Every block write then goes straight to the disk; the SATA (AHCI) and NVMe drivers flush
//    the disk's write cache after each. USB and old IDE disks have no flush: see the limits below.
//  - The directory entry (size, first cluster) is written together with the data it covers,
//    after it.
//  - Shortening a file gives back the clusters behind its new end, after its smaller size is on
//    the disk (FAT32ShortenClus).
//  - Only FAT32/16/12 can be written. RedSea, exFAT, ext, HFS+, ISO and read-only disks are
//    opened read-only.
//  - Locks are a list in memory: they work between the connections of one loaded SQLite, not
//    between two programs that loaded it separately, and other programs don't see them.
//
//NOTHING HERE SURVIVES A POWER CUT FOR CERTAIN. FAT has no journal of its own: a cut while a
//file grows or is deleted can leave lost clusters, or a damaged directory or FAT.
//
//  - Tasks: one lock of the layer's own lets one task at a time into the methods that touch
//    files or locks. A task that ends or is killed without closing has its handles closed and
//    its locks given back when another task next opens, deletes or locks a file.
//
//  - Ctrl-Alt-C: the FAT functions that write lock it themselves and unlock it again, which
//    would throw a waiting one from inside. SqBreakHold stands before each of them.
//  - Names are found without regard to capitals, as FAT does: the database's, the journal's.
//
//What can go wrong besides: another program that deletes or rewrites an open database.

#define SQOS_MAX_SIZE	0xFFFFFFFF	//FAT's largest file
#define SQOS_PATH	512
#define SQOS_HOLD	0x20000		//most bytes held back for one file
#define SQOS_UNIX_JD_MS	210866760000000	//1 January 1970 as a Julian day, in milliseconds

class CSqRef
{//One open handle of a node. On the home heap: it outlives the handle's task.
  CSqRef *next;
  CTask *task;			//who opened it
  I64 task_num;
  U8 *handle;			//the CSqFile, only compared: its memory may be gone
  I64 lock,flags;
};

class CSqNode
{//One open file, shared by all its handles: size, clusters and locks.
  CSqNode *next;
  CDrv *dv;
  U8 *full;			//"C:/Dir/name", as the name is on the disk
  CDirEntry de;			//FAT: the directory entry
  CFile *rf;			//read-only drives are read through this
  I64 ro;
  I64 size;			//with what is held back
  I64 dsize;			//on the disk: what the directory entry says
  I64 base_len;			//of the database's name in full: a journal has it in front
  U8 *hold;			//writes held back: hold_len bytes for position hold_pos
  I64 hold_pos,hold_len;
  I64 dclus;			//and its first cluster there
  Bool kept;			//no handle is left, but its last write failed: tried again
  Bool temp;			//deleted when closed: nobody looks at it after a power cut
  U32 *clus;			//FAT: the whole cluster chain
  I64 nclus,cap;
  CSqRef *users;		//one for each handle
  I64 nshared;
  U8 *reserved,*pending,*exclusive; //the handle that holds that lock
  I64 gone;			//deleted while open
  U8 bounce[BLK_SIZE];		//for the parts of blocks
};

class CSqFile
{//What SQLite calls a file handle. sqlite3_file must come first.
  Csqlite3_file base;
  CSqNode *node;
  I64 lock;			//SQLITE_LOCK_NONE .. EXCLUSIVE
  I64 flags;			//of xOpen
  CSqRef *ref;
};

CSqNode *sq_os_nodes=NULL;
CSqNode *sq_os_held=NULL;	//the one file, temporary ones aside, that holds back writes
Csqlite3_io_methods sq_os_io;
Csqlite3_vfs sq_os_vfs;

//The task that loaded this code. Its memory lives at least as long as these variables, so the
//list of open files is kept there and not in the memory of whichever task opened a file first.
CTask *sq_os_home=Fs;

CTask *sq_os_owner=NULL;	//who is in the layer
I64 sq_os_owner_num=0,sq_os_depth=0,sq_os_guard=0;

Bool SqOsAlive(CTask *task,I64 task_num)
{//A dead task's record is cleared, and its memory may hold a new task by now.
  return TaskValidate(task) && task->task_num==task_num;
}

U0 SqOsEnter()
{//One task at a time: FAT calls and disk waits give the processor away, and nodes, their
 //cluster lists and bounce blocks are shared. A task may enter again. A task that was killed
 //inside does not leave the layer shut.
  Bool in=FALSE;
  SqBreakHold;
  while (!in) {
    while (LBts(&sq_os_guard,0))
      Yield;
    if (sq_os_depth && sq_os_owner==Fs && sq_os_owner_num==Fs->task_num) {
      sq_os_depth++;
      in=TRUE;
    } else if (!sq_os_depth || !SqOsAlive(sq_os_owner,sq_os_owner_num)) {
      sq_os_owner=Fs;
      sq_os_owner_num=Fs->task_num;
      sq_os_depth=1;
      in=TRUE;
    }
    LBtr(&sq_os_guard,0);
    if (!in)
      Yield;
  }
}

U0 SqOsLeave()
{
  sq_os_depth--;
}

I64 SqOsErr(I64 rc)
{//In a catch: the exception stops here. What SQLite is told.
  Fs->catch_except=TRUE;
  //A Ctrl-Alt-C that got through to a FAT call: the method fails, the break is not lost.
  if (Fs->except_ch=='Break')
    LBts(&Fs->task_flags,TASKf_PENDING_BREAK);
  if (Fs->except_ch=='OutMem')
    return SQLITE_IOERR_NOMEM;
  return rc;
}

//---- clusters and blocks

U0 SqOsPush(CSqNode *n,I64 c)
{
  U32 *p;
  I64 cap;
  if (n->nclus>=n->cap) {
    cap=n->cap*2+16;
    p=MAlloc(cap*sizeof(U32),sq_os_home);
    MemCpy(p,n->clus,n->nclus*sizeof(U32));
    Free(n->clus);
    n->clus=p;
    n->cap=cap;
  }
  n->clus[n->nclus]=c;
  n->nclus++;
}

U0 SqOsChain(CSqNode *n,I64 c)
{//Append the chain that starts at cluster c.
  I64 limit=n->dv->fat_limit;
  while (2<=c && c<limit) {
    SqOsPush(n,c);
    if (n->nclus>limit)
      throw('SqIO');		//a chain with a loop
    c=ClusNumNext(n->dv,c,1);
  }
}

I64 SqOsGrow(CSqNode *n,I64 need)
{//Make the chain `need` clusters long. The kernel checks that all are free before it takes
 //one, so a full disk leaves the file as it was.
  I64 c=0,first=0,rc=SQLITE_OK;
  if (n->nclus)
    c=n->clus[n->nclus-1];
  try {
    SqBreakHold;
    first=ClusAlloc(n->dv,c,need-n->nclus,FALSE);
  } catch {
    if (Fs->except_ch=='Drv')
      rc=SqOsErr(SQLITE_FULL);
    else
      rc=SqOsErr(SQLITE_IOERR_WRITE);
  }
  if (rc==SQLITE_OK) {
    SqOsChain(n,first);
    if (n->nclus<need)
      return SQLITE_FULL;
    n->de.clus=n->clus[0];
  }
  return rc;
}

U0 SqOsBlocks(CSqNode *n,U8 *buf,I64 blk,I64 cnt,Bool wr)
{//Read or write whole blocks of the file. Neighbouring clusters go out as one transfer.
  I64 spc=n->dv->spc,i,off,run,lba;
  Bool ok;
  while (cnt>0) {
    i=blk/spc;
    off=blk%spc;
    if (i>=n->nclus)
      throw('SqIO');
    run=spc-off;
    while (run<cnt && i+1<n->nclus && n->clus[i+1]==n->clus[i]+1) {
      i++;
      run+=spc;
    }
    if (run>cnt)
      run=cnt;
    lba=Clus2Blk(n->dv,n->clus[blk/spc])+off;
    if (wr)
      ok=BlkWrite(n->dv,buf,lba,run);
    else
      ok=BlkRead(n->dv,buf,lba,run);
    if (!ok)
      throw('SqIO');
    buf+=run*BLK_SIZE;
    blk+=run;
    cnt-=run;
  }
}

U0 SqOsOneBlock(CSqNode *n,U8 *buf,I64 blk,Bool wr)
{//A single block, for either kind of node.
  if (n->ro) {
    if (!FBlkRead(n->rf,buf,blk,1))
      throw('SqIO');
  } else
    SqOsBlocks(n,buf,blk,1,wr);
}

U0 SqOsCopy(CSqNode *n,U8 *buf,I64 len,I64 pos,Bool wr)
{//len bytes at byte position pos, all inside the clusters. Parts of blocks are read, changed
 //and written back.
  I64 off,part,cnt;
  off=pos%BLK_SIZE;
  if (off && len>0) {
    part=BLK_SIZE-off;
    if (part>len)
      part=len;
    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);
    if (wr) {
      MemCpy(n->bounce+off,buf,part);
      SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,TRUE);
    } else
      MemCpy(buf,n->bounce+off,part);
    buf+=part;
    pos+=part;
    len-=part;
  }
  cnt=len/BLK_SIZE;
  if (cnt>0) {
    if (n->ro) {
      if (!FBlkRead(n->rf,buf,pos/BLK_SIZE,cnt))
	throw('SqIO');
    } else
      SqOsBlocks(n,buf,pos/BLK_SIZE,cnt,wr);
    buf+=cnt*BLK_SIZE;
    pos+=cnt*BLK_SIZE;
    len-=cnt*BLK_SIZE;
  }
  if (len>0) {
    SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,FALSE);
    if (wr) {
      MemCpy(n->bounce,buf,len);
      SqOsOneBlock(n,n->bounce,pos/BLK_SIZE,TRUE);
    } else
      MemCpy(buf,n->bounce,len);
  }
}

U0 SqOsZero(CSqNode *n,I64 from,I64 to)
{//Clear the bytes [from,to). New clusters hold whatever was on the disk before.
  U8 *z=CAlloc(32768);
  I64 part;
  try {
    while (from<to) {
      part=to-from;
      if (part>32768)
	part=32768;
      SqOsCopy(n,z,part,from,TRUE);
      from+=part;
    }
  } catch
    Free(z);
  Free(z);
}

U0 SqOsEntry(CSqNode *n)
{//Write the directory entry: name, size, first cluster.
  CDirContext *d;
  Bool ok=FALSE;
  d=DirContextNew(n->full);
  if (!d)
    throw('SqIO');
  n->de.size=n->dsize;
  n->de.datetime=Now;
  try {
    SqBreakHold;
    ok=DirNew(d->dv,Fs->cur_dir,&n->de,FALSE);
  } catch
    DirContextDel(d);
  DirContextDel(d);
  if (!ok)
    throw('SqIO');
  n->dclus=n->de.clus;
}

I64 SqOsClusters(CSqNode *n,I64 size)
{
  I64 bytes=n->dv->spc*BLK_SIZE;
  return (size+bytes-1)/bytes;
}

//---- reading, writing, the size

I64 SqOsReadAt(CSqNode *n,U8 *buf,I64 amt,I64 pos)
{
  I64 got=n->size-pos,from,to,end;
  if (got>amt)
    got=amt;
  if (got<0)
    got=0;
  end=pos+got;
  if (got && !(n->hold_len && n->hold_pos<=pos && end<=n->hold_pos+n->hold_len)) {
    to=end;
    if (to>n->dsize)		//the rest is held back
      to=n->dsize;
    if (to>pos)
      SqOsCopy(n,buf,to-pos,pos,FALSE);
  }
  if (got && n->hold_len) {	//what is held back is newer than the disk
    from=pos;
    if (from<n->hold_pos)
      from=n->hold_pos;
    to=end;
    if (to>n->hold_pos+n->hold_len)
      to=n->hold_pos+n->hold_len;
    if (from<to)
      MemCpy(buf+(from-pos),n->hold+(from-n->hold_pos),to-from);
  }
  if (got<amt) {		//SQLite relies on the zeros
    MemSet(buf+got,0,amt-got);
    return SQLITE_IOERR_SHORT_READ;
  }
  return SQLITE_OK;
}

I64 SqOsResize(CSqNode *n,U8 *buf,I64 amt,I64 pos)
{//Write amt bytes at pos to the disk (amt 0: only extend the file to pos).
  I64 end=pos+amt,rc,need,old,old_all;
  need=SqOsClusters(n,end);
  if (need>n->nclus) {
    rc=SqOsGrow(n,need);
    if (rc!=SQLITE_OK)
      return rc;
  }
  if (pos>n->dsize)
    SqOsZero(n,n->dsize,pos);
  if (amt)
    SqOsCopy(n,buf,amt,pos,TRUE);
  if (end>n->dsize) {
    old=n->dsize;
    old_all=n->size;
    n->dsize=end;
    if (end>n->size)
      n->size=end;
    try
      SqOsEntry(n);		//after the data: the entry never covers unwritten bytes
    catch {
      n->dsize=old;		//not on the disk, so a retry must write it again
      n->size=old_all;
    }
  }
  return SQLITE_OK;
}

//---- writes held back
//
//SQLite writes a rollback journal in pieces of 4, 4096 and 4 bytes, and the pages of a commit
//one by one. Each of them on its own costs a read, up to four disk commands with their flushes,
//and the directory entry again. So a file's writes are collected as long as they lie side by
//side, and go out as one.
//
//What must stay true, for a power cut, a killed machine and a killed task:
//
//  - xSync leaves nothing behind. SQLite counts on that and on nothing earlier.
//  - More than SQLite asks for: writes reach the disk in the order they were made, over all
//    files that outlive their program. Only one of these files holds something back at a time
//    (sq_os_held): before another is written, shortened or deleted, the first goes out. So the
//    disk never has a changed database page without the journal before it, and never lacks a
//    journal whose changes are not all there, even with PRAGMA synchronous=OFF. Temporary files
//    don't count: they are worthless after a stop.
//  - Nothing is held back once the file's lock goes down, or at the end of a transaction with
//    synchronous=OFF (SQLITE_FCNTL_SYNC): other programs see the file as it is, and an error
//    comes while the journal is still there. If that write fails the lock goes down all the same
//    (an owner that is gone could never give it back), but nobody gets a new one before it is done.
//    Except when a hot journal is there: then a lock is given, as the rollback needs one. It cuts
//    off what had no room, and that is the only way out when the disk is full.
//  - What can't be written stays held back and is tried again, and the call that wanted it gone
//    fails (not when that call was for another database). Until then reads give it from memory,
//    also after the last handle is closed or its task was killed. Not a journal's: it was never
//    synced, so no change of the database counts on it, and it would stand in the rollback's way.

I64 SqOsFlush(CSqNode *n)
{//Write out what a file holds back.
  I64 rc=SQLITE_OK;
  if (n->hold_len)
    rc=SqOsResize(n,n->hold,n->hold_len,n->hold_pos);
  if (rc==SQLITE_OK) {
    n->hold_len=0;
    if (sq_os_held==n)
      sq_os_held=NULL;
  }
  return rc;
}

I64 SqOsBase(U8 *full)
{//The length of the database's name in the name of one of its journals. Only for journals: a
 //database may itself be called "x-journal".
  U8 *p=StrLastOcc(full,"-");
  if (p && (!StrICmp(p,"-journal") || !StrNICmp(p,"-mj",3)))
    return p-full;
  return StrLen(full);
}

Bool SqOsSameDb(CSqNode *n,U8 *full,I64 len)
{//A database and its journals belong together: the first len letters of full.
  return n->base_len==len && !StrNICmp(n->full,full,len);
}

I64 SqOsFlushDb(U8 *full,I64 len,U8 *except,I64 err)
{//What the files of one database hold back goes out. except: not this one, or NULL.
  CSqNode *n=sq_os_nodes;
  I64 rc=SQLITE_OK;
  Bool skip;
  while (n && rc==SQLITE_OK) {
    skip=FALSE;
    if (except) {
      if (!StrICmp(n->full,except))
	skip=TRUE;
    }
    if (!skip && n->hold_len && !n->temp && SqOsSameDb(n,full,len))
      try
	rc=SqOsFlush(n);
      catch
	rc=SqOsErr(err);
    n=n->next;
  }
  return rc;
}

I64 SqOsOthers(U8 *full,I64 len)
{//Before the file of that name changes on the disk: what another file holds back is older and
 //goes first. len: of its database's name. If it can't: for a file of the same database that is
 //an error, or the database could change without its journal. Another database must not suffer:
 //its work goes on, and the file that failed keeps what it holds and says so at its own next
 //write or sync.
  CSqNode *h=sq_os_held;
  I64 rc=SQLITE_OK;
  if (h && StrICmp(h->full,full)) {
    try
      rc=SqOsFlush(h);
    catch
      rc=SqOsErr(SQLITE_IOERR_WRITE);
    if (rc!=SQLITE_OK && !SqOsSameDb(h,full,len)) {
      sq_os_held=NULL;
      rc=SQLITE_OK;
    }
  }
  if (rc==SQLITE_OK)		//one that failed before, of this database: it still goes first
    rc=SqOsFlushDb(full,len,full,SQLITE_IOERR_WRITE);
  return rc;
}

I64 SqOsPut(CSqNode *n,U8 *buf,I64 amt,I64 pos)
{//xWrite: hold it back if it touches what is held back already, or begin anew.
  I64 rc=SQLITE_OK,end=pos+amt;
  if (end>SQOS_MAX_SIZE)
    return SQLITE_FULL;
  if (!n->temp)
    rc=SqOsOthers(n->full,n->base_len);
  if (rc!=SQLITE_OK)
    return rc;
  if (n->hold_len && (pos<n->hold_pos || pos>n->hold_pos+n->hold_len ||
	end>n->hold_pos+SQOS_HOLD || amt>=SQOS_HOLD)) {
    rc=SqOsFlush(n);
    if (rc!=SQLITE_OK)
      return rc;
  }
  if (amt>=SQOS_HOLD || pos>n->size)	//large, or it leaves a gap to be cleared
    return SqOsResize(n,buf,amt,pos);
  if (!n->hold) {
    try
      n->hold=MAlloc(SQOS_HOLD,sq_os_home);
    catch
      SqOsErr(0);
    if (!n->hold)		//no memory: slowly, then
      return SqOsResize(n,buf,amt,pos);
  }
  if (!n->hold_len)
    n->hold_pos=pos;
  MemCpy(n->hold+(pos-n->hold_pos),buf,amt);
  if (end>n->hold_pos+n->hold_len)
    n->hold_len=end-n->hold_pos;
  if (end>n->size)
    n->size=end;
  if (!n->temp)
    sq_os_held=n;
  return SQLITE_OK;
}

I64 SqOsTruncateTo(CSqNode *n,I64 size)
{//If the directory entry can't be written, memory keeps what the disk has: a retry must not
 //report success while the old journal is still there.
  I64 rc=SQLITE_OK,old_size=n->size,old_dsize=n->dsize,old_hold=n->hold_len,old_clus,old_nclus,keep;
  if (size>SQOS_MAX_SIZE)
    return SQLITE_FULL;
  if (!n->temp)
    rc=SqOsOthers(n->full,n->base_len);
  if (rc!=SQLITE_OK)
    return rc;
  if (size>n->size) {
    rc=SqOsFlush(n);
    if (rc!=SQLITE_OK)
      return rc;
    return SqOsResize(n,NULL,0,size);
  }
  if (size<n->size) {
    n->size=size;
    if (n->hold_len && size<n->hold_pos+n->hold_len) {	//what lies behind the new end is forgotten
      n->hold_len=0;
      if (size>n->hold_pos)
	n->hold_len=size-n->hold_pos;
    }
    if (size<n->dsize) {
      old_clus=n->de.clus;
      old_nclus=n->nclus;
      n->dsize=size;
      if (!size) {		//all clusters can go: first the entry, then the chain
	n->de.clus=0;
	n->nclus=0;
      }
      try
	SqOsEntry(n);
      catch {
	n->size=old_size;
	n->dsize=old_dsize;
	n->hold_len=old_hold;
	n->de.clus=old_clus;
	n->nclus=old_nclus;
      }
      if (!size) {
	if (old_clus)
	  FAT32FreeClus(n->dv,old_clus);
      } else {//What is behind the new end is free again. The list first: if this fails, they are only lost
	keep=SqOsClusters(n,size);
	if (keep<n->nclus)
	  n->nclus=keep;
	SqBreakHold;
	FAT32ShortenClus(n->dv,n->de.clus,keep);
      }
    }
    if (!n->hold_len && sq_os_held==n)
      sq_os_held=NULL;
  }
  return SQLITE_OK;
}

I32 SqOsRead(Csqlite3_file *f,U8 *buf,I32 amt,I64 pos)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  if (p->node->gone || amt<0 || pos<0)
    return SQLITE_IOERR_READ;
  SqOsEnter;
  try
    rc=SqOsReadAt(p->node,buf,amt,pos);
  catch
    rc=SqOsErr(SQLITE_IOERR_READ);
  SqOsLeave;
  return rc;
}

I32 SqOsWrite(Csqlite3_file *f,U8 *buf,I32 amt,I64 pos)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  if (p->node->ro)
    return SQLITE_READONLY;
  if (p->flags&SQLITE_OPEN_READONLY || p->node->gone || amt<0 || pos<0)
    return SQLITE_IOERR_WRITE;	//read-only: as os_unix.c, whose write() fails
  if (!amt)
    return SQLITE_OK;
  SqOsEnter;
  try
    rc=SqOsPut(p->node,buf,amt,pos);
  catch
    rc=SqOsErr(SQLITE_IOERR_WRITE);
  SqOsLeave;
  return rc;
}

I32 SqOsTruncate(Csqlite3_file *f,I64 size)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  if (p->node->ro)
    return SQLITE_READONLY;
  if (p->flags&SQLITE_OPEN_READONLY || p->node->gone || size<0)
    return SQLITE_IOERR_TRUNCATE;
  SqOsEnter;
  try
    rc=SqOsTruncateTo(p->node,size);
  catch
    rc=SqOsErr(SQLITE_IOERR_TRUNCATE);
  SqOsLeave;
  return rc;
}

I32 SqOsSync(Csqlite3_file *f,I32 flags)
{//What is held back goes out, with its directory entry. The disk's driver flushes after each
 //write, where it can.
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  no_warn flags;
  if (p->node->gone)
    return SQLITE_IOERR_FSYNC;
  SqOsEnter;
  try
    rc=SqOsFlush(p->node);
  catch
    rc=SqOsErr(SQLITE_IOERR_FSYNC);
  SqOsLeave;
  return rc;
}

I32 SqOsFileSize(Csqlite3_file *f,I64 *size)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  SqOsEnter;			//another task may be half way through a change that fails yet
  *size=p->node->size;
  if (p->node->gone)
    rc=SQLITE_IOERR_FSTAT;
  SqOsLeave;
  return rc;
}

I64 SqOsFlushAll(CSqNode *n,I64 err)
{//This file, and whatever other holds something back. err: the result code for a failure.
  I64 rc=SQLITE_OK;
  SqOsEnter;
  try
    rc=SqOsFlush(n);
  catch
    rc=SqOsErr(err);
  if (rc==SQLITE_OK && !n->temp)
    rc=SqOsOthers(n->full,n->base_len);
  SqOsLeave;
  return rc;
}

I32 SqOsFileControl(Csqlite3_file *f,I32 op,U8 *arg)
{
  CSqFile *p=f(CSqFile *);
  I64 rc;
  no_warn arg;
  //The pager sends these at the end of every transaction, also when it will not call xSync
  //(synchronous=OFF): before the journal goes, and after.
  if (op==SQLITE_FCNTL_SYNC || op==SQLITE_FCNTL_COMMIT_PHASETWO) {
    rc=SqOsFlushAll(p->node,SQLITE_IOERR_FSYNC);
    if (rc!=SQLITE_OK)
      return rc;
  }
  return SQLITE_NOTFOUND;
}

I32 SqOsSectorSize(Csqlite3_file *f)
{
  no_warn f;
  return BLK_SIZE;
}

I32 SqOsDeviceCharacteristics(Csqlite3_file *f)
{//As os_unix.c by default: writing a range does not damage bytes outside it (a block is
 //rewritten with the bytes it held). Gives the journal the same header size as on the host.
  no_warn f;
  return SQLITE_IOCAP_POWERSAFE_OVERWRITE;
}

//---- names

U8 *SqOsLeaf(U8 *full)
{
  U8 *p=full,*leaf=full;
  while (*p) {
    if (*p=='/')
      leaf=p+1;
    p++;
  }
  return leaf;
}

Bool SqOsNameOk(U8 *full,I64 longest)
{//'!' must be refused: Del() reads it as "every file but this one". .Z names are compressed
 //files to CalicOS.
  U8 *leaf=SqOsLeaf(full);
  I64 n=StrLen(leaf);
  if (!n || n>longest || !FileNameChk(leaf))
    return FALSE;
  if (StrOcc(leaf,'!'))
    return FALSE;
  if (n>=2 && leaf[n-2]=='.' && (leaf[n-1]=='Z' || leaf[n-1]=='z'))
    return FALSE;
  if (!StrCmp(leaf,".") || !StrCmp(leaf,".."))
    return FALSE;
  return TRUE;
}

CDrv *SqOsDrv(U8 *full)
{
  return Let2Drv(*full,FALSE);
}

Bool SqOsReadOnly(CDrv *dv)
{
  if (dv->fs_type!=FSt_FAT32 ||
	dv->bd->flags&BDF_READ_ONLY && !(dv->bd->flags&BDF_READ_ONLY_OVERRIDE))
    return TRUE;
  return FALSE;
}

U8 *SqOsCase(U8 *full)
{//FAT finds names without regard to capitals: the name as it is on the disk, or full if there is
 //no such file. MAlloc'd.
  CDirEntry de;
  CDrv *dv=SqOsDrv(full);
  U8 *res=StrNew(full),*leaf=SqOsLeaf(res);
  if (dv && dv->fs_type==FSt_FAT32 && FileFind(full,&de)) {
    if (StrLen(de.name)==StrLen(leaf) && !StrICmp(de.name,leaf))
      StrCpy(leaf,de.name);
    Free(de.full_name);
  }
  return res;
}

CSqNode *SqOsFindNode(U8 *full)
{
  CSqNode *n=sq_os_nodes;
  while (n) {
    if (!n->gone) {
      if (n->dv->fs_type==FSt_FAT32) {
	if (!StrICmp(n->full,full))
	  return n;
      } else if (!StrCmp(n->full,full))
	return n;
    }
    n=n->next;
  }
  return NULL;
}

U0 SqOsUnlink(CSqNode *n)
{//Out of the list.
  CSqNode *m;
  if (sq_os_nodes==n)
    sq_os_nodes=n->next;
  else {
    m=sq_os_nodes;
    while (m && m->next!=n)
      m=m->next;
    if (m)
      m->next=n->next;
  }
  n->next=NULL;
}

U0 SqOsFreeNode(CSqNode *n)
{
  if (sq_os_held==n)
    sq_os_held=NULL;
  if (n->rf)
    FClose(n->rf);
  Free(n->hold);
  Free(n->clus);
  Free(n->full);
  Free(n);
}

U0 SqOsOpenHome(CSqNode *n)
{//FOpen() takes its memory from the calling task and has no argument for another, so the open
 //file is copied. (Changing the task's heap round the call would also move what FOpen()
 //allocates for the task itself, such as its current directory.)
  CFile *f=FOpen(n->full,"r"),*res;
  I64 size;
  if (!f)
    return;
  res=CAlloc(sizeof(CFile),sq_os_home);
  MemCpy(res,f,sizeof(CFile));
  if (f->de.full_name)
    res->de.full_name=StrNew(f->de.full_name,sq_os_home);
  if (f->clus_buf) {
    size=f->dv->spc<<BLK_SIZE_BITS;
    res->clus_buf=MAlloc(size,sq_os_home);
    MemCpy(res->clus_buf,f->clus_buf,size);
  }
  FClose(f);
  n->rf=res;
}

I64 SqOsLoad(CSqNode *n,I64 flags)
{//Find or make the file of a new node.
  CDirEntry de;
  I64 found;
  found=FileFind(n->full,&de,FUF_JUST_FILES);
  if (found) {
    Free(de.full_name);
    de.full_name=NULL;
    if (flags&SQLITE_OPEN_EXCLUSIVE)
      return SQLITE_CANTOPEN;
  } else {
    if (n->ro || !(flags&SQLITE_OPEN_CREATE))
      return SQLITE_CANTOPEN;
    if (FileFind(n->full,&de)) { //a directory of that name
      Free(de.full_name);
      return SQLITE_CANTOPEN_ISDIR;
    }
  }
  if (found) {
    MemCpy(&n->de,&de,sizeof(CDirEntry));
    n->size=n->dsize=de.size;
    n->dclus=de.clus;
    if (n->ro) {
      SqOsOpenHome(n);
      if (!n->rf)
	return SQLITE_CANTOPEN;
    } else {
      SqOsChain(n,de.clus);
      if (n->nclus<SqOsClusters(n,n->size))
	return SQLITE_IOERR_CORRUPTFS;	//the chain is shorter than the file
    }
  } else {
    MemSet(&n->de,0,sizeof(CDirEntry));
    StrCpy(n->de.name,SqOsLeaf(n->full));
    SqOsEntry(n);
  }
  return SQLITE_OK;
}

U8 *SqOsTempName()
{//For files SQLite gives no name, deleted when closed.
  CDirEntry de;
  if (FileFind("::/Tmp",&de))
    Free(de.full_name);
  else
    DirMk("::/Tmp");
  return MStrPrint("::/Tmp/SqT%016X",RandU64);
}

I64 SqOsDeleteIt(U8 *name,Bool temp=FALSE)
{
  CSqNode *n;
  CDirEntry de;
  CDrv *dv=SqOsDrv(name);
  U8 *full;
  Bool failed=FALSE,gone=TRUE;
  I64 rc=SQLITE_OK;
  if (!dv || !SqOsNameOk(name,CDIR_FILENAME_LEN-1) || SqOsReadOnly(dv))
    return SQLITE_IOERR_DELETE;
  full=SqOsCase(name);
  if (!FileFind(full,&de,FUF_JUST_FILES)) {
    Free(full);
    return SQLITE_IOERR_DELETE_NOENT;
  }
  Free(de.full_name);
  n=SqOsFindNode(full);
  if (!temp)
    rc=SqOsOthers(full,SqOsBase(full));	//the changes a journal protects must be there before it goes
  if (rc!=SQLITE_OK) {
    Free(full);
    return rc;
  }
  try {
    SqBreakHold;
    if (Del(full,FALSE,FALSE,FALSE)<1)
      failed=TRUE;
  } catch {
    SqOsErr(0);
    failed=TRUE;
  }
  if (failed) {
    rc=SQLITE_IOERR_DELETE;
    //Is the entry still there? If it can't be told, the clusters count as freed.
    try {
      if (FileFind(full,&de,FUF_JUST_FILES)) {
	Free(de.full_name);
	gone=FALSE;
      }
    } catch
      SqOsErr(0);
  }
  if (n && gone) {		//its clusters are free now: the handles must not use them
    n->gone=TRUE;
    n->nclus=0;
    n->size=n->dsize=0;
    n->hold_len=0;
    if (sq_os_held==n)
      sq_os_held=NULL;
    if (!n->users) {		//it was only kept for its last write
      SqOsUnlink(n);
      SqOsFreeNode(n);
    }
  }
  Free(full);
  return rc;
}

Bool SqOsSame(CSqNode *n)
{//Is the file on the disk still the one we left there? If the disk can't say: yes.
  CDirEntry de;
  Bool res=FALSE;
  try {
    if (FileFind(n->full,&de,FUF_JUST_FILES)) {
      Free(de.full_name);
      if (de.clus==n->dclus && de.size==n->dsize)
	res=TRUE;
    }
  } catch {
    SqOsErr(0);
    res=TRUE;
  }
  return res;
}

I64 SqOsRelease(CSqNode *n,I64 flags)
{//The last handle of a node is gone. A task that was killed left what it held back: it goes out.
 //If that fails the node stays, with what it holds, for the next who opens the file or for
 //SqOsReap, which tries again. Unless somebody else has replaced the file since.
  U8 *gone_name=NULL;
  I64 rc=SQLITE_OK;
  if (n->kept && !SqOsSame(n))
    n->hold_len=0;
  if (flags&SQLITE_OPEN_DELETEONCLOSE && !n->gone && !n->ro)
    gone_name=StrNew(n->full);
  else
    try
      rc=SqOsFlush(n);
    catch
      rc=SqOsErr(SQLITE_IOERR_CLOSE);
  if (rc!=SQLITE_OK && n->hold_len && !n->temp && n->base_len==StrLen(n->full)) {
    n->kept=TRUE;
    return rc;
  }
  SqOsUnlink(n);
  SqOsFreeNode(n);
  if (gone_name)
    SqOsDeleteIt(gone_name,TRUE);
  Free(gone_name);
  return rc;
}

U0 SqOsDrop(CSqNode *n,CSqRef *r)
{//Forget one handle, and the locks it held.
  CSqRef *q;
  if (n->reserved==r->handle)
    n->reserved=NULL;
  if (n->pending==r->handle)
    n->pending=NULL;
  if (n->exclusive==r->handle)
    n->exclusive=NULL;
  if (r->lock>=SQLITE_LOCK_SHARED)
    n->nshared--;
  if (n->users==r)
    n->users=r->next;
  else {
    q=n->users;
    while (q->next!=r)
      q=q->next;
    q->next=r->next;
  }
  Free(r);
}

U0 SqOsReap()
{//Close the handles of tasks that ended without closing them.
  CSqNode *n=sq_os_nodes,*next;
  CSqRef *r,*rn;
  I64 flags;
  while (n) {
    next=n->next;
    r=n->users;
    flags=0;
    while (r) {
      rn=r->next;
      if (!SqOsAlive(r->task,r->task_num)) {
	flags=r->flags;
	SqOsDrop(n,r);
      }
      r=rn;
    }
    if (!n->users)
      SqOsRelease(n,flags);
    n=next;
  }
}

I64 SqOsOpenIt(U8 *name,CSqFile *p,I64 flags)
{
  CSqNode *n;
  CSqRef *r;
  CDrv *dv;
  U8 *full=FileNameAbs(name),*real;
  I64 rc=SQLITE_OK,longest=CDIR_FILENAME_LEN-1;
  if (flags&SQLITE_OPEN_MAIN_DB)
    longest=29;			//so that "-journal" still fits
  dv=SqOsDrv(full);
  if (!dv || !SqOsNameOk(full,longest)) {
    Free(full);
    return SQLITE_CANTOPEN;
  }
  real=SqOsCase(full);
  Free(full);
  full=real;
  SqOsReap;
  n=SqOsFindNode(full);
  if (n) {
    Free(full);
    if (flags&SQLITE_OPEN_EXCLUSIVE)
      return SQLITE_CANTOPEN;
  } else {
    n=CAlloc(sizeof(CSqNode),sq_os_home);
    n->dv=dv;
    n->full=StrNew(full,sq_os_home);
    Free(full);
    n->base_len=StrLen(n->full);
    if (flags&(SQLITE_OPEN_MAIN_JOURNAL|SQLITE_OPEN_SUPER_JOURNAL))
      n->base_len=SqOsBase(n->full);
    n->ro=SqOsReadOnly(dv);
    n->temp=ToBool(flags&SQLITE_OPEN_DELETEONCLOSE);
    try
      rc=SqOsLoad(n,flags);
    catch {
      SqOsFreeNode(n);
    }
    if (rc!=SQLITE_OK) {
      SqOsFreeNode(n);
      return rc;
    }
    n->next=sq_os_nodes;
    sq_os_nodes=n;
  }
  r=CAlloc(sizeof(CSqRef),sq_os_home);
  r->task=Fs;
  r->task_num=Fs->task_num;
  r->handle=p;
  r->flags=flags;
  r->next=n->users;
  n->users=r;
  n->kept=FALSE;
  p->ref=r;
  p->node=n;
  p->flags=flags;
  return SQLITE_OK;
}

//---- locks, with the meaning os_unix.c gives them inside one process

I64 SqOsLockIt(CSqFile *p,I64 want)
{
  CSqNode *n=p->node;
  U8 *me=p;
  if (p->lock>=want)
    return SQLITE_OK;
  if (want==SQLITE_LOCK_SHARED) {
    if (n->pending || n->exclusive)
      return SQLITE_BUSY;
    n->nshared++;
    p->lock=SQLITE_LOCK_SHARED;
    return SQLITE_OK;
  }
  if (p->lock<SQLITE_LOCK_SHARED)
    return SQLITE_BUSY;
  //one writer: no one else may hold RESERVED or more
  if (n->reserved && n->reserved!=me || n->pending && n->pending!=me ||
	n->exclusive && n->exclusive!=me)
    return SQLITE_BUSY;
  if (want==SQLITE_LOCK_RESERVED) {
    n->reserved=me;
    p->lock=SQLITE_LOCK_RESERVED;
    return SQLITE_OK;
  }
  n->pending=me;		//no new readers from here on
  p->lock=SQLITE_LOCK_PENDING;
  if (n->nshared>1)
    return SQLITE_BUSY;		//readers left: the caller tries again
  n->exclusive=me;
  p->lock=SQLITE_LOCK_EXCLUSIVE;
  return SQLITE_OK;
}

I64 SqOsUnlockIt(CSqFile *p,I64 level)
{//Down to SHARED or NONE.
  CSqNode *n=p->node;
  U8 *me=p;
  if (p->lock<=level)
    return SQLITE_OK;
  if (n->reserved==me)
    n->reserved=NULL;
  if (n->pending==me)
    n->pending=NULL;
  if (n->exclusive==me)
    n->exclusive=NULL;
  if (level==SQLITE_LOCK_NONE)
    n->nshared--;
  p->lock=level;
  return SQLITE_OK;
}

Bool SqOsHot(CSqNode *n)
{//Is there a journal for this database that SQLite will roll back? Its first byte isn't 0.
  CDirEntry de;
  CSqNode *j;
  U8 *s=MStrPrint("%s-journal",n->full),*full,*buf=NULL;
  Bool res=FALSE;
  try {
    full=SqOsCase(s);
    Free(s);
    s=full;
    j=SqOsFindNode(s);
    buf=CAlloc(BLK_SIZE);
    if (j) {
      SqOsReadAt(j,buf,1,0);
      res=ToBool(*buf);
    } else if (!n->ro && FileFind(s,&de,FUF_JUST_FILES)) {
      Free(de.full_name);
      if (de.size>0 && BlkRead(n->dv,buf,Clus2Blk(n->dv,de.clus),1))
	res=ToBool(*buf);
    }
  } catch {
    SqOsErr(0);
    res=FALSE;
  }
  Free(buf);
  Free(s);
  return res;
}

I32 SqOsLock(Csqlite3_file *f,I32 want)
{
  CSqFile *p=f(CSqFile *);
  CSqNode *n=p->node;
  I64 rc=SQLITE_OK;
  SqOsEnter;
  try {
    SqOsReap;			//an ended task's locks
    if (p->lock==SQLITE_LOCK_NONE && !n->reserved && !n->pending && !n->exclusive) {
      rc=SqOsFlushDb(n->full,n->base_len,NULL,SQLITE_IOERR_LOCK);	//left by a writer whose unlock failed
      if (rc!=SQLITE_OK && SqOsHot(n))	//its journal undoes it, and needs the lock for that
	rc=SQLITE_OK;
    }
    if (rc==SQLITE_OK)
      rc=SqOsLockIt(p,want);
  } catch
    rc=SqOsErr(SQLITE_IOERR_LOCK);
  p->ref->lock=p->lock;
  SqOsLeave;
  return rc;
}

I32 SqOsUnlock(Csqlite3_file *f,I32 level)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  SqOsEnter;
  if (p->lock>SQLITE_LOCK_SHARED)
    rc=SqOsFlushAll(p->node,SQLITE_IOERR_UNLOCK);	//before anyone else may read the file, or its journal
  SqOsUnlockIt(p,level);
  p->ref->lock=p->lock;
  SqOsLeave;
  return rc;
}

I32 SqOsCheckReservedLock(Csqlite3_file *f,I32 *res)
{
  CSqFile *p=f(CSqFile *);
  I64 rc=SQLITE_OK;
  *res=FALSE;
  SqOsEnter;
  try
    SqOsReap;
  catch
    rc=SqOsErr(SQLITE_IOERR_CHECKRESERVEDLOCK);
  if (p->node->reserved || p->node->pending || p->node->exclusive)
    *res=TRUE;
  SqOsLeave;
  return rc;
}

I32 SqOsClose(Csqlite3_file *f)
{
  CSqFile *p=f(CSqFile *);
  CSqNode *n=p->node;
  I64 rc=SQLITE_OK,rc2;
  if (!n)
    return SQLITE_OK;
  SqOsEnter;
  try {
    rc=SqOsUnlock(f,SQLITE_LOCK_NONE);	//the first error is the one to report
    SqOsDrop(n,p->ref);
    if (!n->users) {
      rc2=SqOsRelease(n,p->flags);
      if (rc==SQLITE_OK)
	rc=rc2;
    }
  } catch
    rc=SqOsErr(SQLITE_IOERR_CLOSE);
  SqOsLeave;
  p->node=NULL;
  p->ref=NULL;
  p->base.pMethods=NULL;
  return rc;
}

//---- the VFS itself

I32 SqOsOpen(Csqlite3_vfs *vfs,U8 *name,Csqlite3_file *f,I32 flags,I32 *out_flags)
{
  CSqFile *p=f(CSqFile *);
  U8 *temp=NULL;
  I64 rc=SQLITE_OK,fl=flags;
  Bool old_silent;
  no_warn vfs;
  MemSet(p,0,sizeof(CSqFile));	//pMethods stays 0 if the open fails: no xClose then
  old_silent=Silent;
  SqOsEnter;
  try {
    if (!name) {
      temp=SqOsTempName;
      name=temp;
      fl|=SQLITE_OPEN_DELETEONCLOSE;
    }
    rc=SqOsOpenIt(name,p,fl);
  } catch
    rc=SqOsErr(SQLITE_CANTOPEN);
  SqOsLeave;
  Silent(old_silent);
  Free(temp);
  if (rc==SQLITE_OK) {
    if (p->node->ro) {
      fl&=~(SQLITE_OPEN_READWRITE|SQLITE_OPEN_CREATE);
      fl|=SQLITE_OPEN_READONLY;
    }
    if (out_flags)
      *out_flags=fl;
    p->base.pMethods=&sq_os_io;
  }
  return rc;
}

I32 SqOsDelete(Csqlite3_vfs *vfs,U8 *name,I32 dir_sync)
{
  U8 *full=NULL;
  I64 rc=SQLITE_OK;
  Bool old_silent;
  no_warn vfs,dir_sync;	//the directory is on the disk when Del() returns
  old_silent=Silent;
  SqOsEnter;
  try {
    full=FileNameAbs(name);
    SqOsReap;
    rc=SqOsDeleteIt(full);
  } catch
    rc=SqOsErr(SQLITE_IOERR_DELETE);
  SqOsLeave;
  Silent(old_silent);
  Free(full);
  return rc;
}

I64 SqOsAccessIt(U8 *full,I64 flags)
{
  CDirEntry de;
  CDrv *dv=SqOsDrv(full);
  CSqNode *n;
  U8 *real;
  Bool found;
  if (!dv)
    return FALSE;
  real=SqOsCase(full);		//a journal in other capitals must be found
  found=FileFind(real,&de,FUF_JUST_FILES);
  n=SqOsFindNode(real);
  Free(real);
  if (!found)
    return FALSE;
  Free(de.full_name);
  if (n && n->size>de.size)	//open, and its first bytes are held back
    de.size=n->size;
  if (flags==SQLITE_ACCESS_EXISTS)
    return de.size>0;		//as os_unix.c: an empty file is no file (a hot journal)
  if (flags==SQLITE_ACCESS_READWRITE)
    return !SqOsReadOnly(dv);
  return TRUE;
}

I32 SqOsAccess(Csqlite3_vfs *vfs,U8 *name,I32 flags,I32 *res)
{
  U8 *full=NULL;
  I64 rc=SQLITE_OK,found=FALSE;
  Bool old_silent;
  no_warn vfs;
  old_silent=Silent;
  try {
    full=FileNameAbs(name);
    found=SqOsAccessIt(full,flags);
  } catch
    rc=SqOsErr(SQLITE_IOERR_ACCESS);
  Silent(old_silent);
  Free(full);
  *res=found;
  return rc;
}

I64 SqOsFullIt(U8 *name,I64 size,U8 *out)
{
  U8 *full=FileNameAbs(name),*real=NULL;
  I64 rc=SQLITE_CANTOPEN;
  if (SqOsDrv(full) && SqOsNameOk(full,29) && StrLen(full)<size) {
    real=SqOsCase(full);
    StrCpy(out,real);
    rc=SQLITE_OK;
  }
  Free(real);
  Free(full);
  return rc;
}

I32 SqOsFullPathname(Csqlite3_vfs *vfs,U8 *name,I32 size,U8 *out)
{//The full name of a database. Names over 29 letters and .Z names are refused here.
  I64 rc=SQLITE_CANTOPEN;
  Bool old_silent;
  no_warn vfs;
  if (!name || !*name)
    return SQLITE_CANTOPEN;
  old_silent=Silent;
  try
    rc=SqOsFullIt(name,size,out);
  catch
    rc=SqOsErr(SQLITE_CANTOPEN);
  Silent(old_silent);
  return rc;
}

I32 SqOsRandomness(Csqlite3_vfs *vfs,I32 n,U8 *out)
{
  I64 i;
  no_warn vfs;
  for (i=0;i<n;i++)
    out[i]=RandU64>>24;
  return n;
}

I32 SqOsSleep(Csqlite3_vfs *vfs,I32 us)
{
  no_warn vfs;
  Sleep((us+999)/1000);
  return us;
}

I64 SqOsUnixMs()
{//Milliseconds since 1970, UTC. CalicOS keeps local time; the zone and the summer time rule
 //are those of Settings > Date and time (see overrides/osLocaltime.HC).
  CDateStruct ds;
  CDate now=Now,epoch;
  Ctm tm;
  I64 ms,local,t;
  MemSet(&ds,0,sizeof(CDateStruct));
  ds.year=1970;
  ds.mon=1;
  ds.day_of_mon=1;
  epoch=Struct2Date(&ds);
  ms=now.time;
  ms=(ms*86400000)>>32;
  ms+=(now.date-epoch.date)*86400000;
  local=ms/1000;
  ms-=SetNum("time_zone",-300,-720,840)*60000;
  if (SetNum("summer_time",1,0,1)) {
    t=ms/1000-3600;
    if (!osLocaltime(&t,&tm) && tm.tm_hour==local/3600%24 && tm.tm_min==local/60%60)
      ms-=3600000;
  }
  return ms;
}

I32 SqOsCurrentTimeInt64(Csqlite3_vfs *vfs,I64 *out)
{//Julian day in milliseconds.
  no_warn vfs;
  *out=SqOsUnixMs+SQOS_UNIX_JD_MS;
  return SQLITE_OK;
}

I32 SqOsCurrentTime(Csqlite3_vfs *vfs,F64 *out)
{
  F64 ms=SqOsUnixMs+SQOS_UNIX_JD_MS;
  no_warn vfs;
  *out=ms/86400000;
  return SQLITE_OK;
}

I32 sqlite3_os_init()
{//Called by sqlite3_initialize(): make this layer the default one.
  MemSet(&sq_os_io,0,sizeof(Csqlite3_io_methods));
  sq_os_io.iVersion=1;
  sq_os_io.xClose=&SqOsClose;
  sq_os_io.xRead=&SqOsRead;
  sq_os_io.xWrite=&SqOsWrite;
  sq_os_io.xTruncate=&SqOsTruncate;
  sq_os_io.xSync=&SqOsSync;
  sq_os_io.xFileSize=&SqOsFileSize;
  sq_os_io.xLock=&SqOsLock;
  sq_os_io.xUnlock=&SqOsUnlock;
  sq_os_io.xCheckReservedLock=&SqOsCheckReservedLock;
  sq_os_io.xFileControl=&SqOsFileControl;
  sq_os_io.xSectorSize=&SqOsSectorSize;
  sq_os_io.xDeviceCharacteristics=&SqOsDeviceCharacteristics;
  MemSet(&sq_os_vfs,0,sizeof(Csqlite3_vfs));
  sq_os_vfs.iVersion=2;
  sq_os_vfs.szOsFile=sizeof(CSqFile);
  sq_os_vfs.mxPathname=SQOS_PATH;
  sq_os_vfs.zName="calicos";
  sq_os_vfs.xOpen=&SqOsOpen;
  sq_os_vfs.xDelete=&SqOsDelete;
  sq_os_vfs.xAccess=&SqOsAccess;
  sq_os_vfs.xFullPathname=&SqOsFullPathname;
  sq_os_vfs.xRandomness=&SqOsRandomness;
  sq_os_vfs.xSleep=&SqOsSleep;
  sq_os_vfs.xCurrentTime=&SqOsCurrentTime;
  sq_os_vfs.xCurrentTimeInt64=&SqOsCurrentTimeInt64;
  return sqlite3_vfs_register(&sq_os_vfs,1);
}

I32 sqlite3_os_end()
{//Open files and their locks stay: close the databases first.
  sqlite3_vfs_unregister(&sq_os_vfs);
  return SQLITE_OK;
}
;;

//OsTest.HC - step 10, the operating system layer alone (os_layer.py): a script of calls of the
//VFS methods, one line of results for each. The host does the same to plain files and compares.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"

#define OT_HANDLES	16
#define OT_BUF		0x400000

U8 *ot_buf;
Csqlite3_file *ot_f[OT_HANDLES];

U8 *OtFresh()
{
  return CAlloc(sq_os_vfs.szOsFile);
}

I64 OtNodes()
{//Files the layer holds open.
  CSqNode *n=sq_os_nodes;
  I64 count=0;
  while (n) {
    count++;
    n=n->next;
  }
  return count;
}

Bool OtOpen(I64 h)
{//A handle whose open failed has no methods: calling one would fault.
  return ot_f[h] && ot_f[h]->pMethods;
}

#ifdef SQ_TEST_FAULTS	//os_layer.py --faults has put the switches into the layer
#define OT_TASKS	4
CTask *ot_task[OT_TASKS];
U8 *ot_order[OT_TASKS];		//the command a second task is to run
U8 **ot_junk=NULL;
#define OT_JUNK		4000

extern U0 OtLine(U8 *cmd);

U0 OtChild(U8 *arg)
{
  I64 k=arg;
  U8 cmd[256],*line;
  while (TRUE) {
    while (!ot_order[k])
      Sleep(1);
    line=ot_order[k];
    if (!StrCmp(line,"EXIT"))
      break;
    t_in=line;
    TWord(cmd);
    OtLine(cmd);		//takes its words before it first gives the CPU away
    ot_order[k]=NULL;
    Free(line);
  }
}

U0 OtWait(I64 k)
{
  while (ot_order[k])
    Sleep(1);
}

U8 *StrNewMem(U8 *p,I64 n)
{
  U8 *res=CAlloc(n+1);
  MemCpy(res,p,n);
  return res;
}

U8 *OtRest()
{//The rest of this line, copied.
  I64 n=0;
  while (*t_in==' ')
    t_in++;
  while (t_in[n] && t_in[n]!='\n')
    n++;
  return StrNewMem(t_in,n);
}

Bool OtFault(U8 *cmd)
{//The commands of --faults. FALSE if it is none of them.
  I64 k,i,h,pos,len,seed,rc,j;
  U8 *back,*buf;
  Csqlite3_file *f;
  if (!StrCmp(cmd,"FAILENTRY"))
    sq_t_fail_entry=TNum;
  else if (!StrCmp(cmd,"FAILDEL"))
    sq_t_fail_del=TNum;
  else if (!StrCmp(cmd,"SLOW"))
    sq_t_slow=TNum;
  else if (!StrCmp(cmd,"SPAWN")) {
    k=TNum;
    ot_order[k]=NULL;
    ot_task[k]=Spawn(&OtChild,k,"sq child");
  } else if (!StrCmp(cmd,"IN") || !StrCmp(cmd,"GO")) {	//IN waits, GO does not
    k=TNum;
    buf=OtRest;
    TEndLine;			//the other task moves t_in
    back=t_in;
    ot_order[k]=buf;
    if (*cmd=='I')
      OtWait(k);
    t_in=back-1;
  } else if (!StrCmp(cmd,"WAIT")) {
    k=TNum;
    back=t_in;
    OtWait(k);
    t_in=back;
  } else if (!StrCmp(cmd,"END") || !StrCmp(cmd,"KILL")) {
    k=TNum;
    back=t_in;
    if (*cmd=='E')
      ot_order[k]="EXIT";
    else
      Kill(ot_task[k]);
    while (TaskValidate(ot_task[k]))
      Sleep(1);
    Sleep(20);
    ot_order[k]=NULL;
    t_in=back;
  } else if (!StrCmp(cmd,"PAUSE")) {
    k=TNum;
    back=t_in;
    Sleep(k);
    t_in=back;
  } else if (!StrCmp(cmd,"DROP")) {	//a handle that was in the memory of an ended task
    ot_f[TNum]=NULL;
  } else if (!StrCmp(cmd,"JUNK")) {	//overwrite whatever an ended task left free
    if (!ot_junk)
      ot_junk=CAlloc(OT_JUNK*sizeof(U8 *));
    for (i=0;i<OT_JUNK;i++) {
      Free(ot_junk[i]);
      j=32<<(i%8);
      ot_junk[i]=MAlloc(j);
      MemSet(ot_junk[i],0xA5,j);
    }
  } else if (!StrCmp(cmd,"WA")) {	//WA handle pos len seed: write what RC looks for
    h=TNum;
    pos=TNum;
    len=TNum;
    seed=TNum;
    f=ot_f[h];
    buf=CAlloc(pos+len);
    TPattern(buf,pos+len,seed);
    TOut("%d\n",f->pMethods->xWrite(f,buf+pos,len,pos));
    Free(buf);
  } else if (!StrCmp(cmd,"RC")) {	//RC handle pos len seed: are these the bytes of the pattern?
    h=TNum;
    pos=TNum;
    len=TNum;
    seed=TNum;
    f=ot_f[h];
    buf=CAlloc(len);
    rc=f->pMethods->xRead(f,buf,len,pos);
    k=TRUE;
    for (i=0;i<len;i++) {
      j=pos+i;
      if (buf[i]!=(seed*7+j*13+(j>>8)*31+(j>>16))&0xFF)
	k=FALSE;
    }
    Free(buf);
    TOut("%d %d\n",rc,k);
  } else
    return FALSE;
  return TRUE;
}
#endif

U0 OtLine(U8 *cmd)
{
  U8 name[256],full[600];
  I64 h,pos,len,seed,rc,i;
  I64 size;
  I32 out,res;
  Csqlite3_file *f;
  if (!StrCmp(cmd,"WA") || !StrCmp(cmd,"RC") || StrLen(cmd)==1 && StrOcc("RWTSYLUK",*cmd)) {
    pos=0;
    while (t_in[pos]==' ')
      pos++;
    if (!OtOpen(t_in[pos]-'0')) {
      TOut("not open\n");
      return;
    }
  }
#ifdef SQ_TEST_FAULTS
  if (OtFault(cmd))
    return;
#endif
  if (!StrCmp(cmd,"O")) {		//O handle flags path
    h=TNum;
    seed=TNum;
    TWord(name);
    Free(ot_f[h]);
    ot_f[h]=OtFresh;
    out=0;
    rc=sq_os_vfs.xOpen(&sq_os_vfs,name,ot_f[h],seed,&out);
    if (rc)
      TOut("%d\n",rc);
    else
      TOut("%d %d\n",rc,out&(SQLITE_OPEN_READONLY|SQLITE_OPEN_READWRITE));
  } else if (!StrCmp(cmd,"C")) {
    h=TNum;
    f=ot_f[h];
    if (f && f->pMethods)
      rc=f->pMethods->xClose(f);
    else
      rc=-1;
    TOut("%d\n",rc);
  } else if (!StrCmp(cmd,"R")) {	//R handle pos len
    h=TNum;
    pos=TNum;
    len=TNum;
    f=ot_f[h];
    MemSet(ot_buf,0xA5,len+16);
    rc=f->pMethods->xRead(f,ot_buf,len,pos);
    //the 16 bytes behind must be untouched
    for (i=len;i<len+16;i++)
      if (ot_buf[i]!=0xA5)
	rc=-99;
    TOut("%d %X\n",rc,THash(ot_buf,len));
  } else if (!StrCmp(cmd,"W")) {	//W handle pos len seed
    h=TNum;
    pos=TNum;
    len=TNum;
    seed=TNum;
    f=ot_f[h];
    TPattern(ot_buf,len,seed);
    TOut("%d\n",f->pMethods->xWrite(f,ot_buf,len,pos));
  } else if (!StrCmp(cmd,"T")) {
    h=TNum;
    pos=TNum;
    f=ot_f[h];
    TOut("%d\n",f->pMethods->xTruncate(f,pos));
  } else if (!StrCmp(cmd,"S")) {
    h=TNum;
    f=ot_f[h];
    size=-1;
    rc=f->pMethods->xFileSize(f,&size);
    TOut("%d %d\n",rc,size);
  } else if (!StrCmp(cmd,"Y")) {
    h=TNum;
    f=ot_f[h];
    TOut("%d\n",f->pMethods->xSync(f,SQLITE_SYNC_NORMAL));
  } else if (!StrCmp(cmd,"L") || !StrCmp(cmd,"U")) {
    h=TNum;
    len=TNum;
    f=ot_f[h];
    if (*cmd=='L')
      rc=f->pMethods->xLock(f,len);
    else
      rc=f->pMethods->xUnlock(f,len);
    TOut("%d\n",rc);
  } else if (!StrCmp(cmd,"K")) {
    h=TNum;
    f=ot_f[h];
    res=-1;
    rc=f->pMethods->xCheckReservedLock(f,&res);
    TOut("%d %d\n",rc,res);
  } else if (!StrCmp(cmd,"D")) {
    TWord(name);
    TOut("%d\n",sq_os_vfs.xDelete(&sq_os_vfs,name,0));
  } else if (!StrCmp(cmd,"A")) {	//A flags path
    len=TNum;
    TWord(name);
    res=-1;
    rc=sq_os_vfs.xAccess(&sq_os_vfs,name,len,&res);
    TOut("%d %d\n",rc,res);
  } else if (!StrCmp(cmd,"F")) {	//F path
    TWord(name);
    *full=0;
    rc=sq_os_vfs.xFullPathname(&sq_os_vfs,name,512,full);
    TOut("%d %s\n",rc,full);
  } else if (!StrCmp(cmd,"DS")) {	//DS path: the size the disk has, without what is held back
    CDirEntry de;
    TWord(name);
    size=-1;
    if (FileFind(name,&de,FUF_JUST_FILES)) {
      size=de.size;
      Free(de.full_name);
    }
    TOut("%d\n",size);
  } else if (!StrCmp(cmd,"N")) {	//open files
    TOut("%d\n",OtNodes);
  } else if (!StrCmp(cmd,"DRIVE")) {	//what the job sees of a drive
    TWord(name);
    TOut("%d %d\n",Let2Drv(*name)->fs_type,Let2Drv(*name)->spc);
  } else if (!StrCmp(cmd,"LOCKDRV")) {	//make a drive read-only, as a switch on a card would
    TWord(name);
    Let2BlkDev(*name)->flags|=BDF_READ_ONLY;
    TOut("0\n");
  } else if (!StrCmp(cmd,"MK")) {	//MK path len seed: a file made with the kernel's own call
    TWord(name);
    len=TNum;
    seed=TNum;
    TPattern(ot_buf,len,seed);
    FileWrite(name,ot_buf,len);
    TOut("0\n");
  } else if (!StrCmp(cmd,"CD")) {
    TWord(name);
    Cd(name);
    TOut("0\n");
  } else if (!StrCmp(cmd,"CLOCK")) {
    pos=0;
    rc=sq_os_vfs.xCurrentTimeInt64(&sq_os_vfs,&pos);
    TOut("%d %d\n",rc,pos);
  } else if (!StrCmp(cmd,"SLEEP")) {
    len=TNum;
    size=cnts.jiffies;
    rc=sq_os_vfs.xSleep(&sq_os_vfs,len);
    TOut("%d %d\n",rc,(cnts.jiffies-size)*1000/JIFFY_FREQ);
  } else if (!StrCmp(cmd,"RAND")) {
    MemSet(ot_buf,0,4096);
    rc=sq_os_vfs.xRandomness(&sq_os_vfs,4096,ot_buf);
    pos=0;				//bits set: about half of 32768
    for (i=0;i<4096*8;i++)
      pos+=Bt(ot_buf,i);
    TOut("%d %d\n",rc,pos);
  } else if (!StrCmp(cmd,"MARK")) {
    TOut("MARK %s\n",TWord(name));
  } else
    TOut("?? %s\n",cmd);
}

U0 OtMain()
{
  U8 cmd[256];
  I64 before,n=0,i;
  SqInitTables;
  ot_buf=MAlloc(OT_BUF+16);
  for (i=0;i<OT_HANDLES;i++)
    ot_f[i]=NULL;
  TStart("C:/Temp/Ops.TXT");
  "init %d\n",sqlite3_initialize;
  DirMk("C:/Temp/adir");	//before counting: the kernel keeps memory for this
  before=TUsed;
  while (*t_in) {
    if (TWord(cmd))
      OtLine(cmd);
    TEndLine;
    n++;
    if (!(n%200))
      SqSerial("cmd %d\n",n);
  }
  for (i=0;i<OT_HANDLES;i++)
    if (ot_f[i]) {
      if (ot_f[i]->pMethods)
	ot_f[i]->pMethods->xClose(ot_f[i]);
      Free(ot_f[i]);
      ot_f[i]=NULL;
    }
#ifdef SQ_TEST_FAULTS
  if (ot_junk) {
    for (i=0;i<OT_JUNK;i++)
      Free(ot_junk[i]);
    Free(ot_junk);
    ot_junk=NULL;
  }
#endif
  TOut("END %d %d %d\n",n,OtNodes,TUsed-before);
  TSave("C:/Temp/Test.TXT");
}

OtMain;

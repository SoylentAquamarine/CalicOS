//NewSys.HC - once, on a version without the updater: put the new system beside the one that runs.
//NsGo(1): fetch every file to C:/SystemB and C:/KernelB.BIN.C, checked on the way, then read all back.
//NsGo(2): the new start-up loader, the old one stays as .OLD. NsGo(3): ask for one try of B at the next start.
//The system that runs, Home, etc, Users, Logs, Programs and Games are not touched. NsRep shows how it goes.
#include "C:/System/Boot/SlotRec"
#define NS_CHUNK	0x10000
class CNsRow
{
  CNsRow *next;
  U8 name[200],sha[32];
  I64 size;
};
U8 ns_msg[512],ns_host[32],ns_id[16];
I64 ns_busy,ns_done,ns_num,ns_bad,ns_all;
CNsRow *ns_rows;
ns_msg[0]=0;StrCpy(ns_host,"NS_HOST");MemSet(ns_id,0,16);ns_busy=0;ns_done=0;ns_num=0;ns_bad=0;ns_all=0;ns_rows=NULL;

U0 NsRep()
{
  "NS busy %d files %d of %d bad %d all %d: %s\n",ns_busy,ns_done,ns_num,ns_bad,ns_all,ns_msg;
}

Bool NsFail(U8 *what,U8 *name="")
{
  ns_bad++;
  StrPrint(ns_msg,"FAILED: %s %s",what,name);
  return FALSE;
}

Bool NsTake(I64 h,U8 *d,I64 n)
{
  I64 got=0,k;
  while (got<n) {
    k=TCPRecv(h,d+got,n-got);
    if (k<1) return FALSE;
    got+=k;
  }
  return TRUE;
}

U0 NsDirs(U8 *name)
{
  U8 *st=StrNew(name),*s=st+3;
  while (*s) {
    if (*s=='/') {
      *s=0;
      if (!FileFind(st,,FUF_JUST_DIRS)) DirMk(st);
      *s='/';
    }
    s++;
  }
  Free(st);
}

Bool NsSame(U8 *name,I64 size,U8 *sha,U8 *buf)
{//Is the file on the disk right?
  CFile *f;
  CSha256 c;
  U8 h[32];
  I64 left=size,k;
  Bool ok;
  if (!FileFind(name)) return FALSE;
  if (!(f=FOpen(name,"r"))) return FALSE;
  ok=f->de.size==size;
  Sha256Init(&c);
  while (ok && left>0) {
    k=MinI64(left,NS_CHUNK);
    ok=FBlkRead(f,buf,,(k+BLK_SIZE-1)>>BLK_SIZE_BITS);
    Sha256Upd(&c,buf,k);
    left-=k;
  }
  Sha256Fin(&c,h);
  FClose(f);
  return ok && !MemCmp(h,sha,32);
}

Bool NsFile(I64 h,CNsRow *r,U8 *buf)
{//Take one file from the server and write it as it is, in pieces.
  CFile *f=NULL;
  CSha256 c;
  U8 sha[32];
  I64 left=r->size,k,blks;
  Bool ok=TRUE;
  NsDirs(r->name);
  if (!left) return FileWrite(r->name,buf,0)!=0;
  if (!(f=FOpen(r->name,"w",(left+BLK_SIZE-1)>>BLK_SIZE_BITS))) return NsFail("can't write",r->name);
  Sha256Init(&c);
  while (ok && left>0) {
    k=MinI64(left,NS_CHUNK);
    blks=(k+BLK_SIZE-1)>>BLK_SIZE_BITS;
    MemSet(buf+(blks-1)*BLK_SIZE,0,BLK_SIZE);
    ok=NsTake(h,buf,k);
    Sha256Upd(&c,buf,k);
    if (ok) ok=FBlkWrite(f,buf,,blks);
    left-=k;
  }
  Sha256Fin(&c,sha);
  f->de.size=r->size;
  FClose(f);
  if (!ok) return NsFail("the connection or the disk stopped at",r->name);
  if (MemCmp(sha,r->sha,32)) return NsFail("wrong contents",r->name);
  return TRUE;
}

Bool NsFetch()
{
  U8 head[56],*buf=MAlloc(NS_CHUNK),*b=NULL,sha[32],*p;
  CNsRow *r,*last=NULL;
  I64 h,n,i;
  Bool ok=FALSE;
  h=TCPConnect(ns_host,8766);
  if (h<0) {
    Free(buf);
    return NsFail("no connection");
  }
  //The list: 8 letters, its size, its SHA-256; then name, size and SHA-256 of each file
  if (NsTake(h,head,48) && !MemCmp(head,"CALNEW01",8) && 0<*(head+8)(I64 *)<1000000) {
    n=*(head+8)(I64 *);
    b=MAlloc(n);
    if (NsTake(h,b,n)) {
      Sha256(b,n,sha);
      ok=!MemCmp(sha,head+16,32);
    }
  }
  if (!ok) NsFail("the list is damaged");
  else {
    MemCpy(ns_id,b,16);
    ns_num=*(b+16)(I64 *);
    p=b+24;
    ns_rows=NULL;
    for (i=0;i<ns_num;i++) {
      r=CAlloc(sizeof(CNsRow));
      StrCpy(r->name,p);
      r->size=*(p+200)(I64 *);
      MemCpy(r->sha,p+208,32);
      if (last) last->next=r;
      else ns_rows=r;
      last=r;
      p+=240;
      if (StrNCmp(r->name,"C:/SystemB/",11) && StrCmp(r->name,"C:/KernelB.BIN.C") &&
	    StrCmp(r->name,"C:/Temp/Loader.NEW")) ok=NsFail("a place that isn't allowed:",r->name);
    }
    r=ns_rows;
    while (r && ok) {
      StrPrint(ns_msg,"writing %s",r->name);
      ok=NsFile(h,r,buf);
      ns_done++;
      r=r->next;
    }
  }
  TCPClose(h);
  Free(b);
  if (ok) {
    DskCacheInvalidate(Let2Drv('C'));	//Read it all back from the disk, not from memory
    ns_done=0;
    r=ns_rows;
    while (r && ok) {
      StrPrint(ns_msg,"reading back %s",r->name);
      if (!NsSame(r->name,r->size,r->sha,buf)) ok=NsFail("wrong on the disk:",r->name);
      else ns_done++;
      r=r->next;
    }
  }
  Free(buf);
  if (ok) {
    ns_all=1;
    StrPrint(ns_msg,"all %d files are right",ns_num);
  }
  return ok;
}

Bool NsLdrPut(U8 *to,U8 *old,U8 *b,I64 n)
{
  U8 *c;
  I64 m=0;
  Bool ok;
  if (!FileFind(old)) {//The first old one stays, whatever happens later
    if (Copy(to,old)!=1) return NsFail("can't keep the old loader as",old);
  }
  FileWrite(to,b,n);
  DskCacheInvalidate(Let2Drv('C'));
  c=FileRead(to,&m);
  ok=c && m==n && !MemCmp(b,c,n);
  Free(c);
  if (!ok) {
    Copy(old,to);
    return NsFail("the loader is wrong on the disk, the old one was put back:",to);
  }
  return TRUE;
}

Bool NsLoader()
{
  I64 n=0;
  U8 *b;
  Bool ok;
  if (!ns_all) return NsFail("first NsGo(1)");
  b=FileRead("C:/Temp/Loader.NEW",&n);
  ok=b && n>10000 && b[0]=='M' && b[1]=='Z';
  if (!ok) NsFail("no new loader");
  if (ok) ok=NsLdrPut("C:/EFI/BOOT/BOOTX64.EFI","C:/EFI/BOOT/BOOTX64.B4B",b,n);
  if (ok && FileFind("C:/System/Library/CoreServices/boot.efi"))
    ok=NsLdrPut("C:/System/Library/CoreServices/boot.efi","C:/System/Library/CoreServices/boot.b4b",b,n);
  Free(b);
  if (ok) {
    ns_all=2;
    StrCpy(ns_msg,"the new loader is in place");
  }
  return ok;
}

Bool NsPut(CDrv *dv,U8 *b,I64 action,I64 slot,U8 *id)
{//One change of the record. b: 4 blocks. Only the older copy is written.
  U32 serial;
  I64 which,at;
  BlkRead(dv,b,dv->drv_offset,1);
  if (b[14]!=32 || b[15]) return NsFail("this disk has no room for the record");
  serial=*(b+67)(U32 *);
  DskCacheInvalidate(Let2Drv('C'));
  BlkRead(dv,b+512,dv->drv_offset+SR_FIRST,1);
  BlkRead(dv,b+1024,dv->drv_offset+SR_SECOND,1);
  if (!SlotNext(b+512,b+1024,serial,action,slot,id,b+1536)) return NsFail("the record doesn't allow it");
  which=SlotOverwrite(b+512,b+1024,serial);
  at=dv->drv_offset+SR_FIRST;
  if (which==SR_RIGHT) at=dv->drv_offset+SR_SECOND;
  BlkWrite(dv,b+1536,at,1);
  DskCacheInvalidate(Let2Drv('C'));
  MemSet(b,0,512);
  BlkRead(dv,b,at,1);
  if (MemCmp(b,b+1536,512)) return NsFail("the record wasn't written");
  return TRUE;
}

Bool NsWant()
{
  CDrv *dv=Let2Drv('C');
  U8 *b,id[16],*note="The network worked before the update\n";
  I64 which;
  Bool ok=TRUE;
  if (ns_all!=2) return NsFail("first NsGo(1) and NsGo(2)");
  b=CAlloc(4*512);
  FileWrite("C:/Logs/UpdateNet.TXT",note,StrLen(note));
  MemSet(id,0,16);
  StrCpy(id,"before-updater");
  BlkRead(dv,b,dv->drv_offset,1);
  BlkRead(dv,b+512,dv->drv_offset+SR_FIRST,1);
  BlkRead(dv,b+1024,dv->drv_offset+SR_SECOND,1);
  which=SlotChoose(b+512,b+1024,*(b+67)(U32 *));
  if (which==SR_LEGACY) ok=NsPut(dv,b,SR_INIT,SR_A,id);
  if (ok) ok=NsPut(dv,b,SR_WANT,SR_B,ns_id);
  Free(b);
  if (ok) {
    ns_all=3;
    StrCpy(ns_msg,"the next start tries the new system once");
  }
  return ok;
}

U0 NsTask(I64 what)
{
  ns_bad=ns_done=0;
  try {
    if (what==1) NsFetch;
    else if (what==2) NsLoader;
    else if (what==3) NsWant;
  } catch {
    Fs->catch_except=TRUE;
    ns_bad++;
    CatPrint(ns_msg," EXCEPTION %c",Fs->except_ch);
  }
  ns_busy=0;
}

U0 NsGo(I64 what)
{
  if (!ns_busy) {
    ns_busy=what;
    Spawn(&NsTask,what,"NewSys");
  }
}
"NewSys ready\n";

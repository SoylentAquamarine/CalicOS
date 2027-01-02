#!/usr/bin/env python3
"""Hardware tests for a real computer, over SSH, with nobody at it (docs/VERSIONS.md):
  python3 -B tools/hw_test.py HOST [--only NAME ...] [--out FOLDER] [--watchdog | --no-watchdog]

HOST is a name in ~/.ssh/config. Tests, in this order:
  restarts  three restarts: desktop, disk, network and SSH are back each time, and a file is still right
  update    which of the two systems is active, and whether its trial is finished
  numbers   memory in use after the start, size of the system, a compile time
  devices   the list of devices and their drivers
  clock     the clock's speed and time, compared with this computer
  cpu       every processor works something out, all at once
  sound     the driver is loaded and the card takes a second of silence
  memory    a ring 3 program with 384 MB, and the memory is free again afterwards
  storage   files written, read back from the disk, copied and deleted; the file check (it only reads)
  sqlite    a database: create, fill, query, delete

Each says pass, fail, or "not tested, because". Results: hwtest-NAME.json and hwtest-NAME.txt in FOLDER
(default: build/hwtest), without addresses. The program ends with 1 when a test failed.

What it does to the computer: all its files are in C:/Temp/HwTest, removed at the end. It never formats, never
writes to a disk except through files, and leaves USB alone. With a USB stick in, it doesn't restart, except with --stick-stays. SQLite
is loaded as when a person first uses it: it stays in memory until the next restart, and its compiled file
stays in System/Sqlite.

The watchdog (only the HP has one: on for the host "templeos", else say --watchdog) is armed before each test in
an SSH command of its own and stopped afterwards. Not for restarts and update: they only read the system's state,
write one file and restart, and a watchdog that runs on could cut a start short. If the computer hangs, it restarts by itself. Without one,
somebody has to switch it off and on. Ctrl-C here asks the test there to stop, tidies up and stops the watchdog.
If this program is killed outright while the watchdog runs, the computer restarts once, by itself.
"""
import argparse
import datetime
import json
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HERE = "C:/Temp/HwTest"
NAMES = {"templeos": "HP", "templemac": "MacBook"}  # Never the host's address in the results
WATCHDOG = {"templeos"}
SEEN = "HWT-END"
BACK_WITHIN = 480  # Seconds for a restart
PERSON = {"heard": "whether anything is heard needs a person", "mouse and keyboard": "they need a person"}

# ---- What runs on the computer. Calico C: no "continue", no ?:, and a dollar sign starts a document command.

TIDY = r'''
U0 HwtTidy()
{//Only its own folder, for good, not into the Recycle Bin. Never a mask without the folder in front
  if (FileFind("C:/Temp/HwTest/Many",,FUF_JUST_DIRS)) {
    Del("C:/Temp/HwTest/Many/*",FALSE,FALSE,FALSE);
    Del("C:/Temp/HwTest/Many",FALSE,TRUE,FALSE);
  }
  if (FileFind("C:/Temp/HwTest",,FUF_JUST_DIRS)) {
    Del("C:/Temp/HwTest/*",FALSE,FALSE,FALSE);
    Del("C:/Temp/HwTest",FALSE,TRUE,FALSE);
  }
}
'''
PATTERN = r'''
U0 HwtFill(I64 *p,I64 size,I64 seed)
{//size: whole I64s
  I64 i,n=size>>3;
  for (i=0;i<n;i++) p[i]=(i+seed)*0x5851F42D4C957F2D+seed;
}
Bool HwtSame(I64 *p,I64 size,I64 seed)
{
  I64 i,n=size>>3;
  for (i=0;i<n;i++)
    if (p[i]!=(i+seed)*0x5851F42D4C957F2D+seed) return FALSE;
  return TRUE;
}
'''
# Looks kernel functions up by name: undeclared, they are addresses. StartTime.TXT is the start-up time that the
# desktop measured. It is written again only when it changed by more than a tenth
LOOK = PATTERN + r'''
I64 HwtFun(U8 *name)
{
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return 0;
}
U0 HwtLook()
{
  I64 (*trying)(),(*flags)(),(*info)(U8 *rec),used,all,which=-1,t=-1,f=-1,usb=UsbLet,stick=0,kept=-1,size=0,took=0;
  U8 rec[512],*b;
  trying=HwtFun("SlotTrying");
  flags=HwtFun("SlotFlags");
  info=HwtFun("SlotInfo");
  MemSet(rec,0,512);
  if (info) which=(*info)(rec);
  if (trying) t=(*trying)();
  if (flags) f=(*flags)();
  used=sys_code_bp->used_u8s;
  all=sys_code_bp->alloced_u8s;
  if (sys_high_bp) {
    used+=sys_high_bp->used_u8s;
    all+=sys_high_bp->alloced_u8s;
  }
  if (usb && Let2Drv('C')->bd==Let2Drv(usb)->bd) stick=1;
  if (FileFind("C:/Temp/HwTest/Keep.BIN")) {
    kept=0;
    if (b=FileRead("C:/Temp/HwTest/Keep.BIN",&size))
      if (size==0x100000 && HwtSame(b,size,77)) kept=1;
    Free(b);
  }
  if (FileFind("::/etc/StartTime.TXT") && (b=FileRead("::/etc/StartTime.TXT"))) {
    took=Str2I64(b);
    Free(b);
  }
  "HWT up=%d desktop=%d net=%d took=%d used=%d all=%d",ToI64(tS*1000),desktop_drawn,net.up && net.ip,took,used,all;
  " usb=%d stick=%d boot=%d which=%d active=%d state=%d trying=%d second=%d kept=%d",
	usb!=0,stick,blkdev.boot_drv_let,which,rec[20],rec[22],t,f>>3&1,kept;
  " version=%s build=%s compiled=%D ",HwtFun("calicos_ver"),HwtFun("calicos_build"),sys_compile_time;
  "HWT-END\n";
}
HwtLook;'''
VERSION_MISSING = "(null)"
KEEP = TIDY + PATTERN + r'''
U0 HwtKeep()
{
  U8 *b=MAlloc(0x100000);
  HwtTidy;
  DirMk("C:/Temp");
  DirMk("C:/Temp/HwTest");
  HwtFill(b,0x100000,77);
  FileWrite("C:/Temp/HwTest/Keep.BIN",b,0x100000);
  Free(b);
  "HWT-END\n";
}
HwtKeep;'''
PREPARE = TIDY + r'''
U0 HwtPut(U8 *h,I64 at)
{//Hex, to byte "at" of the program's file. The same piece twice does no harm
  I64 n=StrLen(h)/2,i,old=0,a,b;
  U8 *p=NULL,*o;
  if (at) p=FileRead("C:/Temp/HwTest/Run.HC",&old);
  if (old>at) old=at;
  o=MAlloc(old+n+1);
  if (p) MemCpy(o,p,old);
  for (i=0;i<n;i++) {
    a=h[2*i]-0x30;
    b=h[2*i+1]-0x30;
    if (a>9) a-=0x27;
    if (b>9) b-=0x27;
    o[old+i]=a<<4|b;
  }
  FileWrite("C:/Temp/HwTest/Run.HC",o,old+n);
  Free(p);
  Free(o);
  "HWT-END\n";
}
U0 HwtSum()
{
  I64 n,i,s=0;
  U8 *b=FileRead("C:/Temp/HwTest/Run.HC",&n);
  for (i=0;i<n;i++) s=(s*31+b[i])&0xFFFFFFFF;
  Free(b);
  "HWT size=%d sum=%d HWT-END\n",n,s;
}
U0 HwtGo(I64)
{//In a task of its own: it goes on when the connection closes, and all it allocated goes when it ends
  try
    ExeFile("C:/Temp/HwTest/Run.HC");
  catch
    Fs->catch_except=TRUE;
  if (FileFind("C:/Temp/HwTest",,FUF_JUST_DIRS)) FileWrite("C:/Temp/HwTest/End.TXT","end",3);
}
HwtTidy;
DirMk("C:/Temp");
DirMk("C:/Temp/HwTest");
"HWT-END\n";'''
# Twice does no harm: the first one leaves a file
START = r'''if (!FileFind("C:/Temp/HwTest/Begun.TXT")) {FileWrite("C:/Temp/HwTest/Begun.TXT","yes",3);Spawn(&HwtGo,NULL,"HwTest");} "HWT-END\n";'''
ASK = r'''U0 HwtAsk()
{
  U8 *b=NULL;
  I64 ended=FileFind("C:/Temp/HwTest/End.TXT");
  if (FileFind("C:/Temp/HwTest/Out.TXT")) b=FileRead("C:/Temp/HwTest/Out.TXT");
  "HWT ended=%d up=%d\n",ended!=0,ToI64(tS);
  if (b) "%s",b;
  Free(b);
  "HWT-END\n";
}
HwtAsk;'''
STOP = r'''if (FileFind("C:/Temp/HwTest",,FUF_JUST_DIRS)) FileWrite("C:/Temp/HwTest/Stop.TXT","stop",4); "HWT-END\n";'''
KILL = r'''U0 HwtKill()
{
  CTask *t=adam_task->next_task,*next;
  I64 n=0,i=0;
  while (t!=adam_task && i++<1000) {
    next=t->next_task;
    if (!StrCmp(t->task_name,"HwTest")) {
      Kill(t,FALSE);
      n++;
    }
    t=next;
  }
  Sleep(1000);
  "HWT killed=%d HWT-END\n",n;
}
HwtKill;'''
CLEAN = TIDY + r'''HwtTidy; "HWT there=%d HWT-END\n",FileFind("C:/Temp/HwTest",,FUF_JUST_DIRS)!=0;'''

COMMON = PATTERN + r'''
U8 *hwt_out=CAlloc(0x10000);
U0 HwtSay(U8 *fmt,...)
{//A line of the result: name=value
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv);
  if (StrLen(hwt_out)+StrLen(b)<0xF000) CatPrint(hwt_out,"%s\n",b);
  Free(b);
  FileWrite("C:/Temp/HwTest/Out.TXT",hwt_out,StrLen(hwt_out));
}
U0 HwtTurn()
{//Between two steps: were we asked to stop?
  if (FileFind("C:/Temp/HwTest/Stop.TXT")) {
    HwtSay("bad=stopped from outside");
    throw('HwtStop');
  }
}
U0 HwtNeed(Bool ok,U8 *what)
{
  if (!ok) HwtSay("bad=%s",what);
}
I64 HwtMs(F64 from) {return ToI64((tS-from)*1000);}
U0 HwtForget() {DskCacheInvalidate(Let2Drv('C'));}	//Read from the disk next time, not from memory
CDoc *hwt_doc=DocNew(,Fs);
Fs->put_doc=Fs->display_doc=hwt_doc;	//What the system's own functions print
Raw(OFF);	//Into the document, not into the system log
'''

STORAGE = COMMON + r'''
I64 hwt_free=-1,hwt_clus=0,hwt_bad=0;
I64 HwtCheck()
{//The file check. It only reads. Again if files changed while it ran
  I64 i,res=-1;
  U8 *st,*p;
  for (i=0;i<3 && res;i++) {
    HwtTurn;
    if (i) Sleep(3000);
    DocClear(hwt_doc);
    res=DiskCheck('C');
    st=DocSave(hwt_doc);
    if (p=StrFind(" clusters of ",st)) hwt_clus=Str2I64(p+13);
    if (p=StrFind(" bytes, ",st)) hwt_free=Str2I64(p+8);
    Free(st);
  }
  return res;
}
Bool HwtIs(U8 *name,I64 size,I64 seed)
{
  I64 n=-1;
  U8 *b;
  Bool ok=FALSE;
  if (!FileFind(name,,FUF_JUST_FILES)) return FALSE;
  b=FileRead(name,&n);
  if (n==size && (!size || b && HwtSame(b,size&~7,seed))) ok=TRUE;
  if (ok && size&7 && b[size-1]!=((size+seed)&0xFF)) ok=FALSE;
  Free(b);
  return ok;
}
Bool HwtPut1(U8 *name,I64 size,I64 seed)
{
  U8 *b=CAlloc(size+16);
  Bool ok;
  HwtFill(b,size&~7,seed);
  if (size&7) b[size-1]=size+seed;
  ok=FileWrite(name,b,size)!=0;
  Free(b);
  return ok;
}
U0 HwtStorage()
{
  I64 p,i,size=64<<20,was,n,sizes[9],ok;
  U8 name[STR_LEN],*b;
  CDirEntry *all,*de;
  F64 t;
  sizes[0]=1;sizes[1]=511;sizes[2]=512;sizes[3]=513;sizes[4]=4095;sizes[5]=4096;sizes[6]=4097;sizes[7]=65536;sizes[8]=70001;
  t=tS;
  p=HwtCheck;
  HwtSay("check_before=%d",p);
  HwtSay("check_ms=%d",HwtMs(t));
  if (p>0) HwtSay("bad=the file check found %d problems before anything was written",p);
  if (p<0) HwtSay("bad=the file check couldn't be completed");
  was=hwt_free;
  if (was<0 || !hwt_clus) {
    HwtSay("bad=the free space isn't known, nothing was written");
    return;
  }
  HwtSay("free_mb=%d",(was*hwt_clus)>>20);
  while (size>1<<20 && size*3>was*hwt_clus) size>>=1;
  if (size*3>was*hwt_clus) {
    HwtSay("bad=the disk is nearly full, nothing was written");
    return;
  }
  //Large
  HwtSay("large_bytes=%d",size);
  b=MAlloc(size);
  HwtFill(b,size,1);
  t=tS;
  ok=FileWrite("C:/Temp/HwTest/Large.BIN",b,size)!=0;
  HwtSay("large_write_ms=%d",HwtMs(t));
  HwtNeed(ok,"the large file can't be written");
  Free(b);
  HwtTurn;
  HwtForget;
  t=tS;
  b=FileRead("C:/Temp/HwTest/Large.BIN",&n);
  HwtSay("large_read_ms=%d",HwtMs(t));
  HwtNeed(b && n==size && HwtSame(b,size,1),"the large file isn't what was written");
  Free(b);
  HwtTurn;
  t=tS;
  ok=Copy("C:/Temp/HwTest/Large.BIN","C:/Temp/HwTest/Copy.BIN");
  HwtSay("large_copy_ms=%d",HwtMs(t));
  HwtForget;
  HwtNeed(ok && HwtIs("C:/Temp/HwTest/Copy.BIN",size,1),"the copy of the large file is wrong");
  HwtNeed(Del("C:/Temp/HwTest/Large.BIN",FALSE,FALSE,FALSE)==1 && !FileFind("C:/Temp/HwTest/Large.BIN"),"the large file can't be deleted");
  HwtForget;
  HwtNeed(HwtIs("C:/Temp/HwTest/Copy.BIN",size,1),"deleting the file changed its copy");
  Del("C:/Temp/HwTest/Copy.BIN",FALSE,FALSE,FALSE);
  HwtTurn;
  //Small, around the sizes where a sector and a cluster end; then shorter over longer
  ok=TRUE;
  for (i=0;i<9;i++) {
    StrPrint(name,"C:/Temp/HwTest/Small%d.BIN",i);
    if (!HwtPut1(name,sizes[i],i)) ok=FALSE;
  }
  HwtForget;
  for (i=0;i<9;i++) {
    StrPrint(name,"C:/Temp/HwTest/Small%d.BIN",i);
    if (!HwtIs(name,sizes[i],i)) ok=FALSE;
  }
  HwtNeed(ok,"a small file isn't what was written");
  HwtPut1("C:/Temp/HwTest/Small8.BIN",777,50);
  HwtForget;
  HwtNeed(HwtIs("C:/Temp/HwTest/Small8.BIN",777,50),"a shorter file over a longer one is wrong");
  HwtTurn;
  //Many
  DirMk("C:/Temp/HwTest/Many");
  ok=TRUE;
  t=tS;
  for (i=0;i<300;i++) {
    StrPrint(name,"C:/Temp/HwTest/Many/File%d.BIN",i);
    if (!HwtPut1(name,i*37+1,i)) ok=FALSE;
    if (!(i&31)) HwtTurn;
  }
  HwtSay("many=300");
  HwtSay("many_write_ms=%d",HwtMs(t));
  HwtForget;
  t=tS;
  for (i=0;i<300;i++) {
    StrPrint(name,"C:/Temp/HwTest/Many/File%d.BIN",i);
    if (!HwtIs(name,i*37+1,i)) ok=FALSE;
  }
  HwtSay("many_read_ms=%d",HwtMs(t));
  HwtNeed(ok,"one of many files isn't what was written");
  HwtTurn;
  n=0;
  all=FilesFind("C:/Temp/HwTest/Many/*",FUF_JUST_FILES);
  for (de=all;de;de=de->next) n++;
  DirTreeDel(all);
  HwtNeed(n==300,"the folder doesn't list 300 files");
  HwtNeed(Del("C:/Temp/HwTest/Many/*",FALSE,FALSE,FALSE)==300,"not all of the many files can be deleted");
  Del("C:/Temp/HwTest/Many",FALSE,TRUE,FALSE);
  Del("C:/Temp/HwTest/Small*",FALSE,FALSE,FALSE);
  HwtNeed(!FileFind("C:/Temp/HwTest/Many"),"the folder can't be deleted");
  HwtForget;
  p=HwtCheck;
  HwtSay("check_after=%d",p);
  if (p) HwtSay("bad=the file check says %d afterwards",p);
  HwtSay("clusters_less_free=%d",was-hwt_free);
  HwtNeed(was-hwt_free<64,"not all of the space is free again");	//Logs may grow meanwhile
  HwtSay("done=1");
}
HwtStorage;
'''

R3_PROGRAM = r'''I64 *a[3],i,j,wrong=0,got=0;
for (i=0;i<3;i++) {
  a[i]=NULL;
  try a[i]=MAlloc(0x8000000);
  catch Fs->catch_except=TRUE;
  if (a[i]) {
    got++;
    for (j=0;j<0x1000000;j+=64) a[i][j]=(&a[i][j])(I64)^0x55;
  }
}
for (i=0;i<3;i++)
  if (a[i])
    for (j=0;j<0x1000000;j+=64)
      if (a[i][j]!=((&a[i][j])(I64)^0x55)) wrong++;
R3Sys(R3S_SLEEP,500);
"got=%d wrong=%d\n",got,wrong;
'''
MEMORY = COMMON + r'''
I64 HwtUsed()
{
  I64 n=sys_code_bp->used_u8s;
  if (sys_high_bp) n+=sys_high_bp->used_u8s;
  return n;
}
U0 HwtMemory()
{
  I64 i,free=0,was,most,left,code=-1;
  U8 *st="@R3@",*p;
  CR3Proc *r;
  if (sys_high_bp) free=sys_high_bp->alloced_u8s-sys_high_bp->used_u8s;
  HwtSay("high_free_mb=%d",free>>20);
  if (free<512<<20) {
    HwtSay("skip=a program gets more than 256 MB only from memory above 2 GB, and %d MB are free there",free>>20);
    return;
  }
  FileWrite("C:/Temp/HwTest/Big.HC",st,StrLen(st));
  if (R3Make("C:/Temp/HwTest/Big.HC","C:/Temp/HwTest/Big")) {
    HwtSay("bad=the program for ring 3 doesn't compile");
    return;
  }
  Sleep(500);
  was=most=HwtUsed;
  r=R3SpawnFile("C:/Temp/HwTest/Big.BIN.Z","HwTestR3");
  if (!r) {
    HwtSay("bad=the program can't start in ring 3");
    return;
  }
  for (i=0;i<6000 && !r->done;i++) {
    most=MaxI64(most,HwtUsed);
    Sleep(10);
  }
  if (!r->done) {
    R3Stop(r);
    HwtSay("bad=the program didn't end within a minute");
  }
  for (i=0;i<500 && !r->done;i++) Sleep(10);
  if (!r->done) return;
  if (p=StrFind("got=",r->out)) HwtSay("got_mb=%d",Str2I64(p+4)*128);
  if (!StrFind("got=3 wrong=0",r->out)) HwtSay("bad=the program didn't get 384 MB, or found something else in it");
  if (r->fvec>=0) HwtSay("bad=the program was stopped by fault %d",r->fvec);
  R3Wait(r,2000,FALSE);
  for (i=0;i<50 && HwtUsed-was>4<<20;i++) Sleep(100);
  left=HwtUsed-was;
  HwtSay("most_mb=%d",(most-was)>>20);
  HwtSay("left_kb=%d",left/1024);
  HwtNeed(most-was>=384<<20,"the program ran, but the memory in use never grew by 384 MB");
  HwtNeed(left<=4<<20,"the memory isn't free again");
  HwtSay("done=1");
}
HwtMemory;
'''.replace("@R3@", R3_PROGRAM.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n"))

SQLITE = COMMON + r'''
F64 hwt_t=tS;
SqlLoad;
HwtSay("load_ms=%d",HwtMs(hwt_t));
Csqlite3 *hwt_db=NULL;
I64 HwtSql(U8 *st) {return sqlite3_exec(hwt_db,st,NULL,NULL,NULL);}
I64 HwtOne(U8 *st)
{//The first number of the answer
  Csqlite3_stmt *s=NULL;
  I64 res=-1;
  if (!sqlite3_prepare_v2(hwt_db,st,-1,&s,NULL) && sqlite3_step(s)==SQLITE_ROW) res=sqlite3_column_int64(s,0);
  sqlite3_finalize(s);
  return res;
}
Bool HwtWhole()
{//The integrity check says "ok", and nothing else
  Csqlite3_stmt *s=NULL;
  U8 *st;
  Bool ok=FALSE;
  if (!sqlite3_prepare_v2(hwt_db,"PRAGMA integrity_check",-1,&s,NULL) && sqlite3_step(s)==SQLITE_ROW)
    if (st=sqlite3_column_text(s,0))
      if (!StrCmp(st,"ok")) ok=TRUE;
  sqlite3_finalize(s);
  return ok;
}
U0 HwtSqlite()
{
  F64 t=tS;
  Bool ok;
  I64 n;
  HwtNeed(!sqlite3_open("C:/Temp/HwTest/Test.db",&hwt_db),"the database can't be opened");
  ok=!HwtSql("CREATE TABLE t(id INTEGER PRIMARY KEY,k INTEGER,name TEXT);CREATE INDEX tk ON t(k);");
  HwtSay("create_ms=%d",HwtMs(t));
  HwtNeed(ok,"the table can't be made");
  HwtTurn;
  t=tS;
  ok=!HwtSql("BEGIN;WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<20000) "
	"INSERT INTO t SELECT x,x*7%1000,'row '||x FROM c;COMMIT;");
  HwtSay("rows=20000");
  HwtSay("fill_ms=%d",HwtMs(t));
  HwtNeed(ok,"the table can't be filled");
  sqlite3_close(hwt_db);
  hwt_db=NULL;
  HwtTurn;
  HwtForget;
  HwtNeed(!sqlite3_open("C:/Temp/HwTest/Test.db",&hwt_db),"the database can't be opened again");
  t=tS;
  n=HwtOne("SELECT count(*) FROM t");
  HwtNeed(n==20000,"the number of rows is wrong");
  n=HwtOne("SELECT sum(id) FROM t WHERE k=7");	//1, 1001, ... 19001
  HwtNeed(n==190020,"the answer through the index is wrong");
  n=HwtOne("SELECT count(*) FROM t WHERE name='row '||id");
  HwtNeed(n==20000,"the texts are wrong");
  HwtSay("query_ms=%d",HwtMs(t));
  HwtNeed(HwtWhole,"the integrity check isn't clean");
  t=tS;
  HwtNeed(!HwtSql("DELETE FROM t WHERE k<500") && HwtOne("SELECT count(*) FROM t")==10000,"deleting rows went wrong");
  sqlite3_close(hwt_db);
  hwt_db=NULL;
  HwtNeed(Del("C:/Temp/HwTest/Test.db",FALSE,FALSE,FALSE)==1 && !FileFind("C:/Temp/HwTest/Test.db"),"the database can't be deleted");
  HwtSay("delete_ms=%d",HwtMs(t));
  HwtSay("done=1");
}
HwtSqlite;
'''

CPU = COMMON + r'''
I64 hwt_sum[MP_PROCESSORS_NUM],hwt_on[MP_PROCESSORS_NUM],hwt_took[MP_PROCESSORS_NUM],hwt_ready[MP_PROCESSORS_NUM];
I64 HwtWork()
{
  I64 i,s=1;
  for (i=0;i<20000000;i++) {
    s=s*0x5851F42D4C957F2D+i;
    if (!(i&0xFFFF)) Yield;	//The network goes on
  }
  return s;
}
U0 HwtWorker(I64 i)
{
  F64 t=tS;
  hwt_on[i]=Gs->num;
  hwt_sum[i]=HwtWork;
  hwt_took[i]=HwtMs(t);
  hwt_ready[i]=1;
}
U0 HwtCpu()
{
  I64 i,n=0,want=HwtWork;
  F64 t=tS;
  MemSet(hwt_ready,0,sizeof(hwt_ready));
  HwtSay("processors=%d",mp_cnt);
  for (i=0;i<mp_cnt;i++) Spawn(&HwtWorker,i,"HwTestCpu",i);
  while (n<mp_cnt && tS-t<60) {
    Sleep(10);
    for (i=n=0;i<mp_cnt;i++) n+=hwt_ready[i];
  }
  for (i=0;i<mp_cnt;i++)
    if (!hwt_ready[i]) HwtSay("bad=processor %d did no work within a minute",i);
    else {
      HwtSay("cpu%d_ms=%d",i,hwt_took[i]);
      if (hwt_on[i]!=i) HwtSay("bad=the work for processor %d ran on %d",i,hwt_on[i]);
      if (hwt_sum[i]!=want) HwtSay("bad=processor %d got a wrong answer",i);
    }
  HwtSay("done=1");
  if (n<mp_cnt) {//It may still start: its program must not go away. Until the next restart
    FileWrite("C:/Temp/HwTest/End.TXT","end",3);
    while (TRUE) Sleep(1000);
  }
  Sleep(200);	//The last one is on its way out
}
HwtCpu;
'''

SOUND = COMMON + r'''
U0 HwtSound()
{
  CHwDev *hw;
  I64 cards=0,n,was,i;
  I16 *pcm;
  CSoundStream *s;
  for (hw=hw_dev_head.next;hw!=&hw_dev_head;hw=hw->next)
    if (hw->base_code==4 && hw->sub_code!=0) cards++;
  HwtSay("cards=%d",cards);
  if (!sound_dev) {
    if (cards) HwtSay("bad=there is a sound card, and no driver runs it");
    else HwtSay("skip=this computer has no sound card that was found");
    return;
  }
  HwtSay("driver=%s",sound_dev->driver->name);
  pcm=CAlloc(44100*4);	//Silence
  s=SoundStreamNew(65536);
  if (!s) {
    HwtSay("skip=all voices are in use");
    return;
  }
  was=sound_blks;
  n=SoundPut(s,pcm,44100);
  HwtSay("frames_taken=%d",n);
  HwtNeed(n==44100,"the driver didn't take a second of sound");
  for (i=0;i<300 && s->out<s->in;i++) Sleep(10);
  HwtSay("frames_played=%d",s->out);
  HwtSay("played_ms=%d",i*10);
  HwtNeed(s->out==44100,"the card didn't play a second of silence within three");
  HwtNeed(sound_blks>was,"nothing was sent to the card");
  SoundStreamDel(s);
  HwtSay("done=1");
}
HwtSound;
'''

DEVICES = COMMON + r'''
U0 HwtDevices()
{
  CHwDev *hw;
  U8 *d;
  for (hw=hw_dev_head.next;hw!=&hw_dev_head;hw=hw->next) {
    d="-";
    if (hw->driver) d=hw->driver->name;
    if (hw->bus_type==HW_BUS_PCI)
      HwtSay("device=%04X:%04X|%s|%02X%02X|%s",hw->vendor,hw->dev_id,HwClassName(hw->base_code),hw->base_code,hw->sub_code,d);
    else HwtSay("device=ISA|Card|-|%s",d);
  }
  if (net.hw && net.hw->driver) HwtSay("network=%s",net.hw->driver->name);
  else HwtSay("bad=no driver runs the network card");
  HwtSay("done=1");
}
HwtDevices;
'''

NUMBERS = COMMON + r'''
I64 hwt_files=0,hwt_bytes=0;
U0 HwtTree(CDirEntry *de)
{
  while (de) {
    if (de->attr&RS_ATTR_DIR) HwtTree(de->sub);
    else {
      hwt_files++;
      hwt_bytes+=de->size;
    }
    de=de->next;
  }
}
U0 HwtNumbers()
{
  CDirEntry *all=FilesFind("::/System/*",FUF_RECURSE);
  F64 t;
  I64 n;
  HwtTree(all);
  DirTreeDel(all);
  HwtSay("system_files=%d",hwt_files);
  HwtSay("system_bytes=%d",hwt_bytes);
  HwtTurn;
  t=tS;
  n=Cmp("::/System/Compiler/Compiler",NULL,"C:/Temp/HwTest/Compiler");
  HwtSay("compile_ms=%d",HwtMs(t));
  HwtNeed(FileFind("C:/Temp/HwTest/Compiler.BIN.Z"),"the compiled file isn't there");
  if (n) HwtSay("bad=the compiler finds %d errors in itself",n);
  HwtSay("done=1");
}
HwtNumbers;
'''

WD_ARM = 'ExeFile("C:/Home/Wdt.HC");WdtArm(%d);WdtRep;'
WD_STOP = 'ExeFile("C:/Home/Wdt.HC");WdtStop;WdtRep;'


class Gone(Exception):
    """The computer doesn't answer any more."""


class Skip(Exception):
    """Not tested, because."""


class Computer:
    def __init__(self, host, config=None):
        self.host, self.took, self.dog, self.missed = host, (0, 0), False, 0
        self.ssh = ["ssh", "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10"]
        if config:
            self.ssh += ["-F", str(config)]

    def once(self, code, wait=60):
        """Its answer, or None. ssh gives 255 when the connection failed, usually before anything ran:
        so everything that is sent here may run twice."""
        began = time.time()
        try:
            r = subprocess.run([*self.ssh, self.host, code], capture_output=True, timeout=wait)
        except subprocess.TimeoutExpired:
            self.missed += 1
            return None
        self.took = began, time.time()
        self.missed += r.returncode == 255
        return None if r.returncode == 255 else r.stdout.decode("latin-1").replace("\r", "")

    def say(self, code, tries=8, need=SEEN):
        """Its answer, which must hold NEED. Gone when it doesn't answer; RuntimeError when it answers something else."""
        said = None
        for i in range(tries):
            new = self.once(code)
            if new is not None:
                said = new
                if need in said:
                    return said.split(SEEN)[0]
            time.sleep(min(2 + i, 6))
        if said is None:
            raise Gone("it doesn't answer over SSH")
        raise RuntimeError("an unexpected answer: " + " ".join(said.split())[:200])

    def look(self, tries=8):
        said = self.say(LOOK, tries)
        return pairs(said[said.index("HWT ") + 4:])

    def watchdog(self, seconds):
        """Arm it (0: stop it), in a command of its own. False: it didn't work, or C:/Home/Wdt.HC isn't there."""
        try:
            said = self.say(WD_ARM % seconds if seconds else WD_STOP, 4, "Watchdog control")
        except RuntimeError:
            return False
        runs = re.search(r"\(run (\d)", said)
        ok = runs and runs[1] == ("1" if seconds else "0")
        if ok:
            self.dog = bool(seconds)
        return ok


STICK_STAYS = "--stick-stays" in sys.argv   # the computer starts from its own disk anyway


def pairs(text):
    """a=1 b=x y -> {"a": 1, "b": "x y"}"""
    found = {}
    for name, value in re.findall(r"(\w+)=(.*?)(?= \w+=|\s*$)", text.strip(), re.S):
        found[name] = int(value) if re.fullmatch(r"-?\d+", value) else value.strip()
    return found


def lines(text):
    """The result file: name=value lines -> {name: value}, and the lists of bad and device."""
    values, bad, devices = {}, [], []
    for line in text.splitlines():
        name, eq, value = line.partition("=")
        if not eq or not re.fullmatch(r"\w+", name):
            continue
        if name == "bad":
            bad.append(value)
        elif name == "device":
            devices.append(value.split("|"))
        else:
            values[name] = int(value) if re.fullmatch(r"-?\d+", value) else value
    if devices:
        values["devices"] = devices
    return values, bad


def tell(text):
    print(time.strftime("%H:%M:%S ") + text, flush=True)


def work(pc, program, limit):
    """Send PROGRAM, start it as a task there, wait for its result, tidy up. Returns (values, bad)."""
    try:
        return worked(pc, program, limit)
    except (KeyboardInterrupt, RuntimeError):
        halt(pc)
        raise


def worked(pc, program, limit):
    data = program.encode("latin-1")
    pc.say(PREPARE)
    for at in range(0, len(data), 2000):
        pc.say(f'HwtPut("{data[at:at + 2000].hex()}",{at});')
    want = 0
    for b in data:
        want = (want * 31 + b) & 0xFFFFFFFF
    there = pairs(pc.say("HwtSum;").replace("HWT ", ""))
    if (there.get("size"), there.get("sum")) != (len(data), want):
        raise RuntimeError("the program didn't arrive as it was sent")
    began = time.time()
    pc.say(START)
    tell(f"  it runs there now, for at most {limit} s")
    end, said = began + limit, ""
    while True:
        time.sleep(3)
        try:
            said = pc.say(ASK, 3)
        except Gone:
            if time.time() > end:
                raise
            said = ""
        up = re.search(r"HWT ended=\d up=(\d+)", said)
        if up and int(up[1]) < pc.took[0] - began - 5:  # It started after the test did
            values, bad = lines(said)
            tidy(pc)
            return values, bad + ["the computer restarted by itself during the test"]
        if "HWT ended=1" in said:
            break
        if time.time() > end:
            values, bad = lines(said)
            return values, bad + [f"it wasn't done after {limit} s" + ("" if halt(pc) else ", and had to be ended by force")]
    values, bad = lines(said)
    if not bad and "done" not in values and "skip" not in values:
        bad.append("it ended before it was done" + ("" if values else ", and said nothing: does it compile there?"))
    values.pop("done", None)
    tidy(pc)
    return values, bad


def halt(pc):
    """Ask the test there to stop, end its task if it doesn't, and tidy up. False: it had to be ended by force,
    perhaps in the middle of writing a file."""
    tell("asking the test there to stop")
    pc.say(STOP)
    for _ in range(10):
        time.sleep(3)
        if "HWT ended=1" in pc.say(ASK):
            tidy(pc)
            return True
    alone = "killed=0" in pc.say(KILL)
    if not alone:
        tell("it had to be ended by force: run the storage test, its file check would see what was left")
    tidy(pc)
    return alone


def tidy(pc):
    if "there=0" not in pc.say(CLEAN):
        tell(f"{HERE} could not be removed")


# ---- The tests. Each returns (values, bad) or raises Skip.

def restarts(pc, seen):
    now = pc.look()
    if now["usb"] and not STICK_STAYS:
        raise Skip("a USB stick is in it, and it might start from that")
    pc.say(KEEP)
    values, bad = {"restarts": []}, []
    for i in range(3):
        for _ in range(3):  # When the connection failed, nothing ran
            began = time.time()
            pc.once('Spawn(&Reboot,NULL,"Reboot");', 15)
            back = away(pc, began)
            if back:
                break
        else:
            bad.append(f"restart {i + 1}: it didn't restart")
            break
        values["restarts"].append(back)
        for ok, what in ((back["desktop"], "the desktop"), (back["disk"], "the disk, or a file written before,"),
                         (back["network"], "the network")):
            if not ok:
                bad.append(f"restart {i + 1}: {what} isn't back")
        tell(f"restart {i + 1}: SSH after {back['ssh_s']} s, start-up {back['start_ms']} ms")
        if bad:
            break
    tidy(pc)
    return values, bad


def away(pc, began):
    """After asking for a restart: what the computer says once it is back. None: it never went."""
    first, old = 0, 0
    while time.time() - began < BACK_WITHIN:
        time.sleep(2)
        try:
            now = pc.look(1)
        except (Gone, RuntimeError):
            continue
        if now["up"] > (pc.took[1] - began)*1000 + 1000:  # Up for longer than that: still the old start
            old += 1
            if old > 8:
                return None
            continue
        first = first or pc.took[1]
        good = now["desktop"] and now["net"] and now["kept"] == 1
        if good or time.time() - first > 60:  # SSH can be there before the desktop
            return {"ssh_s": round(first - began, 1), "start_ms": now["took"] or None, "desktop": bool(now["desktop"]),
                    "network": bool(now["net"]), "disk": now["kept"] == 1, "used": now["used"], "used_at_ms": now["up"]}
    raise Gone(f"it didn't come back within {BACK_WITHIN} s after a restart")


def update(pc, seen):
    now = pc.look()
    if now["which"] == 2:
        raise Skip("this computer has only one system and was never updated")
    if now["which"] == -1:
        raise Skip("this disk can't hold two systems")
    if now["which"] not in (0, 1):
        return {}, ["the record of the two systems is damaged"]
    runs = "AB"[now["second"]]
    values = {"active": " AB"[now["active"]], "runs": runs, "state": ("settled", "wanted", "being tried")[now["state"]]}
    bad = []
    if now["state"]:
        bad.append("the trial isn't finished")
    elif values["active"] != runs:
        bad.append(f"{values['active']} is active, but {runs} runs")
    return values, bad


def clock(pc, seen):
    """Both ask for the time twice. How long the way takes isn't known, so each has a span."""
    code = 'HwtNow;'
    pc.say(r'''U0 HwtNow()
{
  CDateStruct d;
  I64 up=ToI64(tS*1000);
  Date2Struct(&d,Now);
  "HWT up=%d year=%d mon=%d day=%d hour=%d min=%d sec=%d HWT-END\n",up,d.year,d.mon,d.day_of_mon,d.hour,d.min,d.sec;
}
"HWT-END\n";''')
    asked = []
    for wait in (0, 40):
        time.sleep(wait)
        said = pairs(pc.say(code).replace("HWT ", ""))
        date = datetime.datetime(*(said[k] for k in ("year", "mon", "day", "hour", "min", "sec")))
        asked.append((*pc.took, said["up"]/1000, date))
    (a0, a1, up1, date1), (b0, b1, up2, date2) = asked
    low, high = b0 - a1, b1 - a0
    counted, shown = up2 - up1, (date2 - date1).total_seconds()
    off = (date2 - datetime.datetime.fromtimestamp((b0 + b1)/2)).total_seconds()
    values = {"here_s": round((low + high)/2, 1), "counted_s": round(counted, 1), "clock_s": shown, "off_s": round(off)}
    bad = []
    if not low*0.98 - 0.2 <= counted <= high*1.02 + 0.2:
        bad.append(f"it counts {counted:.1f} s while {low:.1f} to {high:.1f} s pass")
    if not low*0.98 - 1.5 <= shown <= high*1.02 + 1.5:
        bad.append(f"its clock moves {shown:.0f} s while {low:.1f} to {high:.1f} s pass")
    if abs(off) > 60:
        bad.append(f"its clock is {off:.0f} s away from the clock here")
    return values, bad


def numbers(pc, seen):
    now = pc.look()
    first = (seen.get("restarts") or [{}])[-1]
    values, bad = work(pc, NUMBERS, 600)
    values.update(start_ms=first.get("start_ms") or now["took"] or None, used=first.get("used", now["used"]),
                  all=now["all"], used_at_ms=first.get("used_at_ms", now["up"]))
    return values, bad


def job(program, limit):
    return lambda pc, seen: work(pc, program, limit)


TESTS = {  # name: (function, seconds for the watchdog; 0: it isn't armed)
    "restarts": (restarts, 0), "update": (update, 0), "numbers": (numbers, 600), "devices": (job(DEVICES, 60), 60),
    "clock": (clock, 120), "cpu": (job(CPU, 120), 120), "sound": (job(SOUND, 60), 60),
    "memory": (job(MEMORY, 180), 180), "storage": (job(STORAGE, 900), 900), "sqlite": (job(SQLITE, 600), 600)}


def ready(pc):
    """The first look. Waits for a trial to end: a restart during it would bring the old system back."""
    end = time.time() + 240
    while True:
        now = pc.look()
        # Settled: "trying" may stay until the next start. Not trying: a new system waits for the next start
        if not now["state"] or now["trying"] <= 0 or time.time() > end:
            return now
        tell("a new system is on trial, waiting for its end")
        time.sleep(15)


def run(pc, names, dog, seen, results):
    """Fill RESULTS. After an unanswered call the rest isn't tested."""
    gone = ""
    first = ready(pc)
    seen["first"] = first
    stop = ""
    if first["boot"] != ord("C") or first["stick"]:
        stop = "it didn't start from its own disk C"
    elif first["state"]:
        stop = "a new system is waiting for its trial, or on it"
    for name in TESTS:
        if name not in names:
            results[name] = ("not tested", "it wasn't asked for", {})
            continue
        function, seconds = TESTS[name]
        if gone or stop and name != "update":
            results[name] = ("not tested", gone or stop, {})
            continue
        tell(name)
        values, bad, began, pc.missed = {}, [], time.time(), 0
        try:
            if dog and seconds and not pc.watchdog(seconds + 300):
                raise Skip("the watchdog can't be armed. Is C:/Home/Wdt.HC there?")
            values, bad = function(pc, seen)
            skip = values.pop("skip", None)
            if skip and not bad:
                raise Skip(skip)
            results[name] = ("fail" if bad else "pass", "; ".join(bad), values)
        except Skip as why:
            results[name] = ("not tested", str(why), values)
        except Gone as why:
            results[name] = ("fail", str(why), values)
            gone = "the computer stopped answering during " + name
            if pc.dog:
                tell("it doesn't answer. The watchdog should restart it")
                if returned(pc, seconds + 300):
                    results[name] = ("fail", "the computer stopped answering. The watchdog restarted it", values)
                    gone = ""
        except (RuntimeError, KeyError, ValueError, IndexError) as why:
            text = str(why) if isinstance(why, RuntimeError) else f"an answer that wasn't understood ({why!r})"
            try:
                if name != "restarts" and pc.look()["up"]/1000 < pc.took[0] - began - 5:
                    text = "the computer restarted by itself during the test"
            except (Gone, RuntimeError):
                pass
            results[name] = ("fail", text, values)
        except KeyboardInterrupt:
            results[name] = ("not tested", "it was stopped by hand", values)
            if name == "restarts":  # The others tidied up by themselves
                try:
                    tidy(pc)
                except (Gone, RuntimeError):
                    tell(f"{HERE} may still be there")
            for other in names:
                results.setdefault(other, ("not tested", "it was stopped by hand", {}))
            raise
        finally:
            if pc.dog and not gone:
                still(pc)
        if name == "restarts":
            seen["restarts"] = values.get("restarts")
        if values:  # After restarts some attempts have to fail
            values.update(test_s=round(time.time() - began), ssh_failed=pc.missed)
        tell(f"{name}: {results[name][0]} {results[name][1]}")


def still(pc):
    try:
        if not pc.watchdog(0):
            tell("THE WATCHDOG STILL RUNS: the computer will restart")
    except (Gone, RuntimeError) as why:
        tell(f"THE WATCHDOG MAY STILL RUN ({why}): the computer will restart")


def returned(pc, seconds):
    end = time.time() + seconds + BACK_WITHIN
    while time.time() < end:
        time.sleep(5)
        try:
            pc.look(1)
        except (Gone, RuntimeError):
            continue
        pc.dog = False
        try:
            tidy(pc)
        except (Gone, RuntimeError):
            pass
        return True
    return False


def speed(size, ms):
    return f"{size/ms*1000/1e6:.0f} MB/s" if size and ms else "not measured"


def seconds(ms):
    return "not measured" if ms is None else f"{ms/1000:.1f} s"


def words(name, v):
    """What a test found, short."""
    try:
        if name == "restarts":
            return "SSH after " + ", ".join(f"{r['ssh_s']:.0f}" for r in v["restarts"]) + " s; start-up " + \
                ", ".join(seconds(r["start_ms"]) for r in v["restarts"])
        if name == "update":
            return f"system {v['active']} is active, {v['state']}"
        if name == "numbers":
            return "see below"
        if name == "devices":
            with_driver = [d for d in v["devices"] if d[-1] != "-"]
            return f"{len(v['devices'])} found, {len(with_driver)} with a driver of their own; network {v['network']}"
        if name == "clock":
            return f"counts {v['counted_s']} s in {v['here_s']} s; {v['off_s']} s away from the clock here"
        if name == "cpu":
            return f"{v['processors']} processors, {v['cpu0_ms']} ms on the first"
        if name == "sound":
            return f"{v['driver']}, one second of silence played"
        if name == "memory":
            return f"a program used {v['most_mb']} MB; {v['left_kb']} KB more in use afterwards"
        if name == "storage":
            return (f"{v['large_bytes'] >> 20} MB file, 300 files in {seconds(v['many_write_ms'])}; "
                    f"file check: {v['check_after']} problems")
        if name == "sqlite":
            return f"20,000 rows filled in {seconds(v['fill_ms'])}, queries {seconds(v['query_ms'])}"
    except (KeyError, TypeError, IndexError):
        pass
    return ""


def table(label, first, results, date):
    n, s = (results.get(k, ("", "", {}))[2] for k in ("numbers", "storage"))
    system = f"CalicOS {first.get('version', '?')}{first.get('build', '')}"
    rows = [("Test", "Result", "What")]
    for name, (result, why, values) in results.items():
        rows.append((name, result, f"because {why}" if result == "not tested" else why or words(name, values)))
    rows += [(k, "not tested", "because " + why) for k, why in PERSON.items()]
    numbers_ = [("Number", "", "")]
    if n:
        numbers_ += [("start-up time", seconds(n.get("start_ms")), "to the desktop, as the system noted it, to within a tenth"),
                     ("memory in use", f"{n['used'] >> 20} MB of {n['all'] >> 20}", f"{seconds(n['used_at_ms'])} after the start"),
                     ("size of the system", f"{n.get('system_bytes', 0)/1e6:.1f} MB", f"{n.get('system_files', 0)} files in System"),
                     ("compile time", seconds(n.get("compile_ms")), "the compiler compiles itself")]
    if s:
        size = s.get("large_bytes")
        numbers_ += [("write speed", speed(size, s.get("large_write_ms")), "one large file"),
                     ("read speed", speed(size, s.get("large_read_ms")), "the same file, from the disk and not from memory")]
    text = f"{label}, {system}, compiled {first.get('compiled', '?')}, tested {date}\n\n"
    for block in (rows, numbers_ if len(numbers_) > 1 else []):
        if block:
            wide = [max(len(r[i]) for r in block) for i in (0, 1)]
            for i, r in enumerate(block):
                text += f"{r[0]:<{wide[0]}}  {r[1]:<{wide[1]}}  {r[2]}".rstrip() + "\n"
                if not i:
                    text += "-"*(sum(wide) + 6) + "\n"
            text += "\n"
    devices = results.get("devices", ("", "", {}))[2].get("devices")
    if devices:
        text += "Devices (-: no driver of its own; the kernel runs disks and USB itself)\n"
        text += "".join(f"  {d[0]:<10} {d[1]:<7} {d[-1]}\n" for d in devices)
    return text


def no_address(text):
    """Network addresses never go into the results, whoever wrote them."""
    text = re.sub(r"\b\d{1,3}(\.\d{1,3}){3}\b", "(address)", text)
    return re.sub(r"\b[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}\b", "(address)", text)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("host")
    p.add_argument("--only", nargs="+", choices=list(TESTS), metavar="NAME", help=", ".join(TESTS))
    p.add_argument("--stick-stays", action="store_true",
        help="restart although a USB stick is in: the computer is known to start from its disk")
    p.add_argument("--out", type=Path, default=ROOT / "build/hwtest")
    p.add_argument("--name", help="what the results call this computer")
    p.add_argument("--watchdog", action=argparse.BooleanOptionalAction, help="the AMD watchdog of the HP")
    p.add_argument("--ssh-config", type=Path, help="another file than ~/.ssh/config")
    a = p.parse_args()
    dog = a.host in WATCHDOG if a.watchdog is None else a.watchdog
    label = a.name or NAMES.get(a.host, "computer")
    if not re.fullmatch(r"[\w -]+", label):
        p.error("--name: only letters, digits, blanks and -")
    signal.signal(signal.SIGTERM, signal.default_int_handler)  # Tidies up like Ctrl-C
    pc, seen, results = Computer(a.host, a.ssh_config), {}, {}
    names, stopped = a.only or list(TESTS), False
    tell(f"{label}, watchdog {'on' if dog else 'off'}")
    try:
        run(pc, names, dog, seen, results)
    except Gone as why:
        print(f"{label}: {why}. Nothing was tested.")
        return 1
    except KeyboardInterrupt:
        stopped = True
    first = seen.get("first", {})
    if first.get("version") in (None, VERSION_MISSING):
        first["version"] = "?"
    results = {n: results.get(n, ("not tested", "it was stopped by hand", {})) for n in TESTS}
    date = datetime.date.today().isoformat()
    a.out.mkdir(parents=True, exist_ok=True)
    text = no_address(table(label, first, results, date))
    data = {"computer": label, "version": first.get("version"), "build": first.get("build", ""),
            "compiled": first.get("compiled"), "date": date, "watchdog": dog,
            "tests": {n: {"result": r, "why": why, **({"values": v} if v else {})} for n, (r, why, v) in results.items()}}
    data["tests"].update({k: {"result": "not tested", "why": why} for k, why in PERSON.items()})
    file = a.out / f"hwtest-{label.replace(' ', '-')}"
    file.with_suffix(".txt").write_text(text)
    file.with_suffix(".json").write_text(no_address(json.dumps(data, indent=1)) + "\n")
    print("\n" + text + f"\n{file}.txt and .json")
    return int(stopped or any(r[0] == "fail" for r in results.values()))


if __name__ == "__main__":
    sys.exit(main())

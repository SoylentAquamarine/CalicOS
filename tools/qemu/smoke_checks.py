"""The checks tools/qemu/smoke.py runs inside CalicOS, as Calico C.

A check is a name and the body of a U0 function. It passes if the body returns, and fails if it
throws: SmNeed(condition,"what") throws with a reason. A body that hangs or faults into the
debugger is caught by the runner's time limit.

Calico C: '$' starts a DolDoc command even in comments, there is no 'continue', and functions
are defined before use.
"""

# Helpers every script starts with. Output is one line per event on COM1:
#   SMOKE|START   SMOKE|BEGIN|name   SMOKE|PASS|name   SMOKE|FAIL|name|reason   SMOKE|DONE
PRELUDE = r'''// Made by tools/qemu/smoke.py for one test run.
U0 SmSerial(U8 *fmt,...)
{//Text to COM1, which QEMU writes to the file the runner reads.
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*s=b;
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
  Free(b);
}

SmSerial("\nSMOKE|START\n");

U8 sm_why[256];

U0 SmNeed(Bool ok,U8 *what,I64 n=0)
{//The check fails with reason 'what' (may use one %d for n) unless ok.
  if (!ok) {
    StrPrint(sm_why,what,n);
    throw('Smoke');
  }
}

U0 SmRun(U8 *name,U0 (*fn)())
{//One check. An exception ends this check only.
  SmSerial("SMOKE|BEGIN|%s\n",name);
  sm_why[0]=0;
  try {
    (*fn)();
    SmSerial("SMOKE|PASS|%s\n",name);
  } catch {
    if (!sm_why[0])
      StrPrint(sm_why,"exception %c",Fs->except_ch);
    SmSerial("SMOKE|FAIL|%s|%s\n",name,sm_why);
    Fs->catch_except=TRUE;
  }
}

U8 *SmPath(U8 *dir,U8 *name)
{
  return MStrPrint("%s/%s",dir,name);
}

U0 SmText(U8 *file,U8 *want)
{//The file holds exactly the text want.
  I64 size=0;
  U8 *buf=FileRead(file,&size);
  SmNeed(buf!=NULL,"a file cannot be read");
  SmNeed(size==StrLen(want),"wrong file size %d",size);
  SmNeed(!MemCmp(buf,want,size),"wrong file contents");
  Free(buf);
}

U0 SmBytes(U8 *file,I64 n,I64 seed)
{//The file holds n bytes, byte i = (i+seed)&255.
  I64 i,size=0;
  U8 *buf=FileRead(file,&size);
  SmNeed(buf!=NULL,"a file cannot be read");
  SmNeed(size==n,"wrong file size %d",size);
  for (i=0;i<n;i++)
    SmNeed(buf[i]==((i+seed)&255),"wrong byte at %d",i);
  Free(buf);
}

U0 SmPut(U8 *file,I64 n,I64 seed)
{
  I64 i;
  U8 *buf=MAlloc(n);
  for (i=0;i<n;i++)
    buf[i]=(i+seed)&255;
  SmNeed(FileWrite(file,buf,n)!=0,"write failed");
  Free(buf);
}

U0 SmFileOps(U8 *dir)
{//Write, read, overwrite, rename and delete in directory dir (made if missing).
  U8 *a=SmPath(dir,"Smoke long name A.bin"),*b=SmPath(dir,"SmokeB.bin");
  DirMk(dir);
  SmPut(a,70000,1);	//Several clusters
  SmBytes(a,70000,1);
  SmPut(a,3000,7);	//Overwrite with a shorter file
  SmBytes(a,3000,7);
  SmNeed(Move(a,b),"rename failed");
  SmNeed(!FileFind(a),"the old name is still there after rename");
  SmBytes(b,3000,7);
  SmNeed(Del(b)==1,"delete did not delete one file");
  SmNeed(!FileFind(b),"the file is still there after delete");
  Free(a);
  Free(b);
}

U8 *SmScreen()
{//This terminal's text, to look at what a report printed. Free() it.
  I64 size=0;
  U8 *doc=DocSave(DocPut(Fs),&size),*res=CAlloc(size+1);
  MemCpy(res,doc,size);
  Free(doc);
  return res;
}
'''

# Every start-up part must have compiled: one that doesn't is only missing, and the desktop comes up
# without it. The second half makes sure that an error would have been seen.
STARTUP = r'''
  U8 *st=SysLogTxt,*p,*bad="I64 SmokeBad() {return no_such_name;}\n";
  SmNeed(!StrMatch("Compile error",st),"a start-up part doesn't compile, see the system log");
  Free(st);
  FileWrite("C:/Temp/SmokeBad.HC",bad,StrLen(bad));
  try
    ExeFile("C:/Temp/SmokeBad.HC");
  catch
    Fs->catch_except=TRUE;
  st=SysLogTxt;
  p=StrMatch("SmokeBad.HC",st);
  Free(st);
  SmNeed(p!=NULL,"a compile error isn't in the system log");
'''

FILES_C = 'SmFileOps("C:/Temp/Smoke");'

# The fixture is tools/tests/make_fat_images.sh's fat-mbr.img: one FAT12 and three FAT16.
_FAT = r'''
  I64 l,found=0;
  CDrv *dv;
  U8 *root=NULL,*p;
  for (l='E';l<='Z';l++)
    if ((dv=Let2Drv(l,FALSE)) && dv->fat_bits==BITS) {
      p=MStrPrint("%c:/subdir/chain.bin",l);
      if (FileFind(p)) {
	found++;
	if (!root)
	  root=MStrPrint("%c:",l);
      }
      Free(p);
    }
  SmNeed(found==COUNT,"found %d volumes of this width",found);
  SmText(SmPath(root,"hello.txt"),"hello from mtools\r\n");
  SmText(SmPath(root,"Long Name Across Sectors.txt"),"hello from mtools\r\n");
  SmBytes(SmPath(root,"subdir/chain.bin"),409600,0);
  SmFileOps(SmPath(root,"work"));
  SmPut(SmPath(root,"KEEP.BIN"),5000,3); //The runner reads this on the host
'''
FAT12 = _FAT.replace('BITS', '12').replace('COUNT', '1')
FAT16 = _FAT.replace('BITS', '16').replace('COUNT', '3')

ISO = r'''
  I64 l;
  CDrv *dv;
  U8 *root=NULL;
  for (l='E';l<='Z' && !root;l++)
    if ((dv=Let2Drv(l,FALSE)) && (dv->fs_type&FSG_TYPE_MASK)==FSt_ISO9660)
      root=MStrPrint("%c:",l);
  SmNeed(root!=NULL,"no ISO 9660 drive");
  SmText(SmPath(root,"README.TXT"),"CalicOS optical test\n");
  SmText(SmPath(root,"Mixed Case/A long file name exceeding thirty seven bytes.txt"),
	"long name works\n");
  SmText(SmPath(root,"ITEM100.TXT"),"100\n");
'''

# The runner's ext disk has ext2, ext3 and ext4 partitions in that order, from
# tools/tests/make_ext_images.sh. The driver is read-only, so changes must be refused.
_EXT = r'''
  I64 l,found=0,i,size=0;
  CDrv *dv;
  U8 *root=NULL,*hello,*other;
  U32 *big;
  for (l='E';l<='Z';l++)
    if ((dv=Let2Drv(l,FALSE)) && dv->ext_blocks) {
      if (found==INDEX)
	root=MStrPrint("%c:",l);
      found++;
    }
  SmNeed(found==3,"found %d ext volumes, not 3",found);
  hello=SmPath(root,"hello.txt");
  other=SmPath(root,"other.txt");
  SmText(hello,"CalicOS ext test\n");
  SmText(SmPath(root,"index/item400"),"400\n");
  big=FileRead(SmPath(root,"big.bin"),&size);
  SmNeed(big && size==8192*1024,"big.bin has size %d",size);
  for (i=0;i<8192*256;i++)
    SmNeed(big[i]==i/256,"big.bin wrong in block %d",i/256);
  Free(big);
  SmNeed(!FileWrite(other,"x",1),"a write to ext was accepted");
  SmNeed(!FileWrite(hello,"x",1),"an overwrite on ext was accepted");
  SmNeed(!Move(hello,other),"a rename on ext was accepted");
  SmNeed(!Del(hello),"a delete on ext was accepted");
  SmNeed(!FileFind(other),"a new file appeared on ext");
  SmText(hello,"CalicOS ext test\n");
'''
EXT2, EXT3, EXT4 = (_EXT.replace('INDEX', str(i)) for i in range(3))

# The script disk is FAT12 and the boot disk's EFI partition FAT16, so the file system names
# alone prove nothing: look for the fixture's partitions by their start and size.
DISKREP = r'''
  U8 *s;
  DocClear;
  DiskRep;
  s=SmScreen;
  SmNeed(StrFind("Disk 0 ",s)!=NULL,"DiskRep lists no disk 0");
  SmNeed(StrFind("FAT32",s)!=NULL,"DiskRep shows no FAT32");
  SmNeed(StrFind("start 2048 size 2880 (1 MiB) FAT12",s)!=NULL,
	"DiskRep misses the FAT12 test partition");
  SmNeed(StrFind("start 6144 size 32768 (16 MiB) FAT16",s)!=NULL,
	"DiskRep misses the first FAT16 test partition");
  SmNeed(StrFind("ISO9660",s)!=NULL,"DiskRep shows no ISO9660");
  Free(s);
'''

MEMREP = 'MemRep;'
DRVREP = 'DrvRep;'

# The kernel sets let_to_drv[i]=&drvs[i] with its own sizeof(CDrv). A program compiled against
# other system files than the kernel was built from has another size. Y: and Z: are unused.
CDRV_SIZE = r'''
  I64 n=blkdev.let_to_drv[25](U8 *)-blkdev.let_to_drv[24](U8 *);
  SmNeed(n==sizeof(CDrv),"the kernel spaces drives %d bytes apart: not this sizeof(CDrv)",n);
'''

# A line break in a window's title once froze the whole screen (typing 1+1; in a new terminal).
# With that fault this check never ends, so it shows up as a time limit.
TITLE = r'''
  U8 old[STR_LEN];
  I64 src=Fs->title_src,n;
  MemCpy(old,Fs->task_title,STR_LEN);
  Fs->title_src=TTS_LOCKED_CONST;
  StrCpy(Fs->task_title,"1+1;\n\x7F\xFF");
  Sleep(1000);
  n=winmgr.updates;
  Sleep(1000);
  n=winmgr.updates-n;
  MemCpy(Fs->task_title,old,STR_LEN);
  Fs->title_src=src;
  SmNeed(n>5,"the screen was drawn only %d times in a second",n);
'''

# The desktop's menus are drawn in front of the windows. On 30 Dec 2026 their text was missing,
# because the smooth lettering skipped every place that has a window over it.
TEXT_FRONT = r'''
  I64 i,k,x=(Fs->pix_left+Fs->pix_right)/2,y=(Fs->pix_top+Fs->pix_bottom)/2,n[2];
  CTask *task=sys_winmgr_task->next_task,*t=NULL;
  CDC *dc;
  U8 *old,*b=gr.dc2->body;
  Refresh(2,TRUE);
  while (task!=sys_winmgr_task) {
    if (task!=Fs && Bt(&task->display_flags,DISPLAYf_SHOW) && WinInside(x,y,task) &&
	  WinInside(x+40,y+16,task) && IsPixCovered0(task,x,y) && IsPixCovered0(task,x+40,y+16))
      t=task;
    task=task->next_task;
  }
  SmNeed(t!=NULL,"no window behind this one");
  old=MAlloc(GR_WIDTH*GR_HEIGHT);
  for (k=0;k<2;k++) {
    MemCpy(old,b,GR_WIDTH*GR_HEIGHT);
    dc=DCAlias(gr.dc2,t);
    if (k) dc->flags|=DCF_ON_TOP;
    GrSmooth(dc,x-t->pix_left-t->scroll_x,y-t->pix_top-t->scroll_y,"Test",LTRED);
    DCDel(dc);
    n[k]=0;
    for (i=0;i<GR_WIDTH*GR_HEIGHT;i++)
      if (old[i]!=b[i]) n[k]++;
    MemCpy(b,old,GR_WIDTH*GR_HEIGHT);
  }
  Free(old);
  SmNeed(!n[0],"covered text was drawn over a window: %d dots",n[0]);
  SmNeed(n[1]>50,"text in front of the windows is missing: %d dots",n[1]);
'''

# The console: old and new system messages, above a line that is being typed, which stays whole.
CONSOLE = r'''
  I64 i,n1=0,n2=0,pos=0,last=0,typed=0;
  U8 *st,*t,*typing="1234+";
  CDoc *doc;
  CDocEntry *e;
  SysLog("SmokeOld $$ 1\n");
  Console;
  SmNeed(ConValid,"the console did not open");
  Sleep(1500);
  for (i=0;typing[i];i++)
    TaskMsg(con_task,0,MSG_KEY_DOWN,typing[i],0,0);
  Sleep(500);
  SysLog("SmokeNew $$ %d\n",2);
  Sleep(2000);
  TaskMsg(con_task,0,MSG_KEY_DOWN,'1',0,0);
  TaskMsg(con_task,0,MSG_KEY_DOWN,CH_SPACE,0,0);
  Sleep(500);
  doc=DocPut(con_task);
  SmNeed(doc!=NULL,"the console has no document");
  DocLock(doc);
  for (e=doc->head.next;e!=doc;e=e->next) {
    pos++;
    if (e->de_flags&DOCEF_TAG && e->tag) {
      if (StrMatch("SmokeOld $$ 1",e->tag)) {n1++; last=pos;}
      if (StrMatch("SmokeNew $$ 2",e->tag)) {n2++; last=pos;}
      if (StrMatch("1234+1",e->tag)) typed=pos;
    }
  }
  DocUnlock(doc);
  SmNeed(n1==1,"the old message is there %d times",n1);
  SmNeed(n2==1,"the new message is there %d times",n2);
  SmNeed(typed>last,"the typed line is not below the messages: %d",typed-last);
  Console;
  Kill(con_task);
  SmNeed(!ConValid,"the console did not close");
'''

# FAT: names that differ only in capitals are one file, also when moving (which copies, then deletes).
FAT_NAMES = r'''
  U8 *b;
  I64 n=0;
  CDirEntry de;
  DirMk("C:/Temp/Smoke");
  DelTree("C:/Temp/Smoke/Fn");
  DirMk("C:/Temp/Smoke/Fn");
  FileWrite("C:/Temp/Smoke/Fn/A.DB","one",3);
  FileWrite("C:/Temp/Smoke/Fn/a.db","two!",4);
  FileWrite("C:/Temp/Smoke/Fn/Long name.txt","three",5);
  FileWrite("C:/Temp/Smoke/Fn/LONG NAME.TXT","four",4);
  Cd("C:/Temp/Smoke/Fn");
  CDirEntry *l=FilesFind("*"),*e;
  for (e=l;e;e=e->next)
    if (!(e->attr&RS_ATTR_DIR)) n++;
  DirTreeDel(l);
  Cd("C:/Home");
  SmNeed(n==2,"%d files instead of 2",n);
  b=FileRead("c:/temp/smoke/fn/a.Db",&n);
  SmNeed(b && n==4 && !MemCmp(b,"two!",4),"the second text did not replace the first: %d",n);
  Free(b);
  SmNeed(FileFind("C:/Temp/Smoke/Fn/a.db",&de),"not found by other capitals");
  SmNeed(!StrCmp(de.name,"A.DB"),"the name changed: %s",de.name);
  Free(de.full_name);
  SmNeed(!Copy("C:/Temp/Smoke/Fn/A.DB","C:/Temp/Smoke/Fn/a.db"),"copied onto itself");
  SmNeed(Move("C:/Temp/Smoke/Fn/A.DB","C:/Temp/Smoke/Fn/a.db"),"capitals not changed");
  SmNeed(FileFind("C:/Temp/Smoke/Fn/A.DB",&de),"the file is gone after changing its capitals");
  SmNeed(!StrCmp(de.name,"a.db") && de.size==4,"after the change: %s",de.name);
  Free(de.full_name);
  SmNeed(!FileFind("C:/Temp/Smoke/Fn/CaseRename.TMP"),"the in-between file is still there");
  SmNeed(!DirMk("C:/Temp/Smoke/fn"),"a second folder with other capitals");
  DelTree("C:/Temp/Smoke/Fn");
'''

# A read of the FAT that fails must not leave the old block under the new block's number: clusters
# in use would be given out again. The FAT is moved out of the disk for one read.
FAT_READ_FAILS = r'''
  CDrv *dv=Let2Drv('C');
  I64 old,want=256,threw=FALSE,a=0,b=0;
  //Two clusters whose entries are at the same place in FAT blocks 1 and 2, and differ
  while (want<384 && a==b) {
    want++;
    a=ClusNumNext(dv,want);
    b=ClusNumNext(dv,want-128);		//leaves block 1 in memory
  }
  SmNeed(a!=b,"blocks 1 and 2 of the FAT are the same up to %d",want);
  old=dv->fat1;
  dv->fat1=0x7FFFFFFF0000;
  try
    ClusNumNext(dv,want);
  catch {
    threw=TRUE;
    Fs->catch_except=TRUE;
  }
  dv->fat1=old;
  SmNeed(threw,"the read did not fail, so nothing was tested%d",0);
  b=ClusNumNext(dv,want);
  SmNeed(a==b,"after a failed read the old block is used: %X",b);
'''

# A % in a file name is only a %.
PERCENT_NAMES = r'''
  U8 *st;
  CDirEntry de;
  DirMk("C:/Temp/Smoke");
  st=FileNameAbs("C:/Temp/Smoke/a%%%%b%%d.txt");
  SmNeed(!StrCmp(st,"C:/Temp/Smoke/a%%%%b%%d.txt"),"full name: %s",st);
  Free(st);
  FileWrite("C:/Temp/Smoke/a%%%%b.txt","one",3);
  FileWrite("C:/Temp/Smoke/a%%b.txt","three",5);
  SmNeed(FileFind("C:/Temp/Smoke/a%%%%b.txt",&de) && de.size==3,"size %d instead of 3",de.size);
  Free(de.full_name);
  Del("C:/Temp/Smoke/a%%%%b.txt");
  Del("C:/Temp/Smoke/a%%b.txt");
'''

EFI_HELLO = r'''
  I64 size=0;
  U8 *exe;
  DirMk("C:/Temp/Smoke");
  SmNeed(!EfiCompile("::/System/Boot/UEFI/Hello.HC","C:/Temp/Smoke/Hello.EFI"),
	"Hello did not compile");
  exe=FileRead("C:/Temp/Smoke/Hello.EFI",&size);
  SmNeed(exe && size>512 && exe[0]=='M' && exe[1]=='Z',"Hello.EFI is not a PE file");
  Free(exe);
'''

# Reject.HC calls a kernel function from firmware code: the compiler must refuse it.
EFI_REJECT = r'''
  DirMk("C:/Temp/Smoke");
  SmNeed(EfiCompile("::/System/Boot/UEFI/Reject.HC","C:/Temp/Smoke/Reject.EFI")!=0,
	"Reject compiled");
  SmNeed(!FileFind("C:/Temp/Smoke/Reject.EFI"),"Reject wrote a file");
'''

# C: and D: must be the two FAT32 partitions of the USB stick, and usable.
USB_DRIVES = r'''
  I64 l;
  CDrv *dv;
  U8 model[41],*p;
  for (l='C';l<='D';l++) {
    dv=Let2Drv(l,FALSE);
    SmNeed(dv && dv->fs_type==FSt_FAT32,"drive %c is not mounted",l);
    SmNeed(!StrCmp(DiskBus(dv->bd,model),"USB"),"drive %c is not on USB",l);
    p=MStrPrint("%c:/Kernel.BIN.C",l);
    SmNeed(FileFind(p),"no kernel on drive %c",l);
    Free(p);
    p=MStrPrint("%c:/Temp/Smoke",l);
    SmFileOps(p);
    Free(p);
  }
'''

# xHCI speed numbers: 3 is USB 2 high speed, 4 SuperSpeed. UsbRep prints them per device.
USB_SPEED = r'''
  U8 *s;
  DocClear;
  UsbRep;
  s=SmScreen;
  SmNeed(StrFind("speed SPEED ",s)!=NULL,"no USB device at speed SPEED");
  Free(s);
'''

SELFTEST_PASS = 'SmNeed(TRUE,"never");'
SELFTEST_FAIL = 'SmNeed(FALSE,"deliberate failure (%d)",42);'
SELFTEST_HANG = 'while (TRUE)\n    Sleep(100);'


def script(checks):
    """The whole Calico C file for [(name, body), ...]."""
    out = [PRELUDE]
    for i, (_, body) in enumerate(checks):
        out.append('U0 SmCheck%d()\n{\n  %s\n}\n' % (i, body.strip()))
    for i, (name, _) in enumerate(checks):
        out.append('SmRun("%s",&SmCheck%d);\n' % (name, i))
    out.append('SmSerial("SMOKE|DONE\\n");\n;;\n')
    return ''.join(out)

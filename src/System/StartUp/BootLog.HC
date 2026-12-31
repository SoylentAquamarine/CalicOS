//Boot log: runs in the Adam task (via Once.HC) so the writer task lives on.
//Writes USB log, drives and mouse state to Logs/BootLog.TXT on the USB stick, else on C:
//only (never the NVMe): at boot, then every 10 s, but only when something changed.
//After boot the BootLog task is the only writer: FAT32 has no journal, and the stick is
//where we look after a crash, so it is written as rarely as possible and never by two tasks.

U8 *boot_net_txt=NULL;	//Filled in by NetBoot.HC once the network is loaded
U8 *boot_log_last=NULL;	//What was last written, without the uptime line
U8 *boot_run_msg=NULL;	//Set by a RunOnce.HC (below): its progress, kept in the log
U8 *boot_pci_txt=NULL;	//PCI devices, made once: what a new machine needs drivers for

U8 *BootPciTxt()
{//Every PCI function with its BARs; for SATA (AHCI) controllers also the ports' state.
  I64 b,d,f,i,id,cls,bar,n=0;
  U32 *h;
  U8 *s=CAlloc(16384);
  CatPrint(s,"PCI:\n");
  for (b=0;b<256;b++)
    for (d=0;d<32;d++)
      for (f=0;f<8;f++) {
	id=PCIReadU32(b,d,f,0);
	if ((id&0xFFFF)!=0xFFFF && n<64 && StrLen(s)<15000) {
	  n++;
	  cls=PCIReadU32(b,d,f,8)>>8;
	  CatPrint(s,"  %02X:%02X.%d %04X:%04X class %06X BARs",b,d,f,id&0xFFFF,id>>16,cls);
	  for (i=0;i<6;i++)
	    CatPrint(s," %X",PCIReadU32(b,d,f,0x10+4*i));
	  CatPrint(s,"\n");
	  bar=PCIReadU32(b,d,f,0x10);
	  if ((cls>>8)==0x0200 && (id&0xFFFF)==0x10DE && bar && !(bar&1) && dev.uncached_alias) {
	    h=dev.uncached_alias+(bar&~0xF);	//NVIDIA (nForce) Ethernet: its registers, for a driver
	    for (i=0;i<128;i++) {
	      if (!(i&7)) CatPrint(s,"    %03X:",i*4);
	      CatPrint(s," %08X",h[i]);
	      if ((i&7)==7) CatPrint(s,"\n");
	    }
	  }
	  bar=PCIReadU32(b,d,f,0x24)&~0xF;
	  if (cls==0x010601 && bar && dev.uncached_alias) {
	    h=dev.uncached_alias+bar;
	    CatPrint(s,"    AHCI CAP %08X GHC %08X PI %08X\n",h[0],h[1],h[3]);
	    for (i=0;i<32;i++)
	      if (h[3]&(1<<i))
		CatPrint(s,"    port %d SSTS %08X SIG %08X CMD %08X\n",
		      i,h[(0x100+0x80*i+0x28)/4],h[(0x100+0x80*i+0x24)/4],h[(0x100+0x80*i+0x18)/4]);
	  }
	}
	if (!f && !(PCIReadU8(b,d,0,0xE)&0x80))
	  f=8;	//Not multi-function
      }
  return s;
}

CTask *boot_once_task=NULL;	//The boot shell that runs Once.HC (Once.HC sets it)

U0 BootDocTail(U8 *s,U8 *title,CTask *task)
{//The end of a task's text: errors from loading the drivers and network land there.
  I64 n,i,j;
  U8 *d;
  if (!task || !TaskValidate(task) || !task->put_doc)
    return;
  try {
    d=DocSave(task->put_doc,&n);
    i=n-1500;
    if (i<0) i=0;
    CatPrint(s,"%s says:\n",title);
    j=StrLen(s);
    for (;i<n;i++)
      if (d[i]=='\n' || d[i]>=32 && d[i]<127)
	s[j++]=d[i];
    s[j++]='\n';
    s[j]=0;
    Free(d);
  } catch
    Fs->catch_except=TRUE;
}

U0 BootAdamTail(U8 *s)
{//Every task's window (at most 20): Adam first, then the boot shell and the rest.
  CTask *t=adam_task;
  I64 k=0;
  do {
    BootDocTail(s,t->task_name,t);
    t=t->next_task;
  } while (t!=adam_task && ++k<20);
}

U0 BootLogSave()
{
  I64 i,l=UsbLet;
  U8 *s,*f,*name,*dir,*t=UsbLogTxt;
  U8 *startup=NULL;
  CDrv *dv;
  CHashGlblVar *sv;
  if (l && l!='C') {	//A stick we didn't start from: only if it has a Logs folder already.
    dir=MStrPrint("%c:/Logs",l);	//Never write to somebody's own stick unasked.
    try {
      if (!FileFind(dir,,FUF_JUST_DIRS))
	l=0;
    } catch {	//Pulled out while we look: that stopped the whole system in the debugger
      Fs->catch_except=TRUE;
      l=0;
    }
    Free(dir);
  }
  if (!l)	//No stick (a disk install, a VM): the boot drive
    l='C';
  if (blkdev.drvs[l-'A'].ext_blocks || blkdev.drvs[l-'A'].hfs_blocks) return; //Read-only USB or boot volume
  //Snapshot first. More output can arrive while the log is being assembled.
  if (gr_boot[2]) {
    i=StrLen(gr_boot[2]);
    startup=CAlloc(i+1);
    MemCpy(startup,gr_boot[2],i);
  } else
    startup=StrNew("");
  s=CAlloc(StrLen(startup)+StrLen(t)+8192+16384+40000);
  CatPrint(s,"%s\nDrives:\n",t);
  for (i=0;i<26;i++) {
    dv=&blkdev.drvs[i];
    if (dv->dv_signature==DRV_SIGNATURE_VAL)
      CatPrint(s,"  %c: fs %d bd type %d offset %X size %X\n",
	    'A'+i,dv->fs_type,dv->bd->type,dv->drv_offset,dv->size);
  }
  CatPrint(s,"Home: %s\n",blkdev.home_dir);
  CatPrint(s,"Mouse: installed %d pkt %d pos %d,%d bttns %d%d%d\n",
	ms_hard.installed,ms_hard.pkt_size,ms.pos.x,ms.pos.y,
	ms_hard.bttns[0],ms_hard.bttns[1],ms_hard.bttns[2]);
  if (boot_net_txt)
    CatPrint(s,"%s",boot_net_txt);
  if ((sv=HashFind("scsi_diag",adam_task->hash_table,HTT_GLBL_VAR)) && *sv->data_addr(U8 *))
    CatPrint(s,"SCSI: %s\n",sv->data_addr);	//By name: drivers load after this file
  if (boot_run_msg)
    CatPrint(s,"RunOnce: %s\n",boot_run_msg);
  CatPrint(s,"Start-up output:\n%s\n",startup);
  Free(startup);
  BootAdamTail(s);
  if (!boot_pci_txt)
    boot_pci_txt=BootPciTxt;
  CatPrint(s,"%s",boot_pci_txt);
  if (boot_log_last && !StrCmp(boot_log_last,s)) {	//Nothing new: leave the stick alone
    Free(s);
    return;
  }
  f=MStrPrint("CalicOS boot log, mode %d, %d CPU(s), uptime %.1fs\n\n%s",
	sys_boot_blk,mp_cnt,tS,s);
  name=MStrPrint("%c:/Logs/BootLog.TXT",l);
  dir=MStrPrint("%c:/Logs",l);
  try {
    if (!FileFind(dir))
      DirMk(dir);
    FileWrite(name,f,StrLen(f));
  }
  catch
    Fs->catch_except=TRUE;
  Free(name);
  Free(dir);
  Free(f);
  Free(boot_log_last);
  boot_log_last=s;
}

U0 BootLogLater(I64 dummy=0)
{//Every 10 s, for as long as CalicOS runs: if it dies, the log shows what came just before.
  I64 i;
  Bool starting=gr_boot[1];
  no_warn dummy;
  while (TRUE) {
    if (starting) {
      for (i=0;i<100 && gr_boot[1];i++) Sleep(100);
      starting=gr_boot[1];
    } else
      Sleep(10000);
    try
      BootLogSave;
    catch
      Fs->catch_except=TRUE;	//No memory just now: again in 10 s. It stopped the whole system
  }
}

//C:/Home/RunOnce.HC, if there is one, runs once: renamed first, so it never runs twice, even
//if it hangs. For jobs on a machine nobody can reach over the network (installing a laptop).
if (FileFind("C:/Home/RunOnce.HC")) {
  Copy("C:/Home/RunOnce.HC","C:/Home/RunOnce.DONE");
  Del("C:/Home/RunOnce.HC");
  if (!FileFind("C:/Home/RunOnce.HC"))
    ExeFile("C:/Home/RunOnce.DONE");
}
BootLogSave;
Spawn(&BootLogLater,NULL,"BootLog");

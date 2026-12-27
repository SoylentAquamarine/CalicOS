//Boot log: runs in the Adam task (via Once.HC) so the writer task lives on.
//Writes USB log, drives and mouse state to BootLog.TXT on the USB stick
//only (never the NVMe): at boot, then every 10 s, but only when something changed.
//After boot the BootLog task is the only writer: FAT32 has no journal, and the stick is
//where we look after a crash, so it is written as rarely as possible and never by two tasks.

U8 *boot_net_txt=NULL;	//Filled in by NetBoot.HC once the network is loaded
U8 *boot_log_last=NULL;	//What was last written, without the uptime line

U0 BootLogSave()
{
  I64 i,l=UsbLet;
  U8 *s,*f,*name,*t=UsbLogTxt;
  CDrv *dv;
  if (!l) return;
  s=CAlloc(StrLen(t)+8192);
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
  if (boot_log_last && !StrCmp(boot_log_last,s)) {	//Nothing new: leave the stick alone
    Free(s);
    return;
  }
  f=MStrPrint("TempleOS boot log, mode %d, %d CPU(s), uptime %.1fs\n\n%s",
	sys_boot_blk,mp_cnt,tS,s);
  name=MStrPrint("%c:/BootLog.TXT",l);
  try
    FileWrite(name,f,StrLen(f));
  catch
    Fs->catch_except=TRUE;
  Free(name);
  Free(f);
  Free(boot_log_last);
  boot_log_last=s;
}

U0 BootLogLater(I64 dummy=0)
{//Every 10 s, for as long as TempleOS runs: if it dies, the log shows what came just before.
  no_warn dummy;
  while (TRUE) {
    Sleep(10000);
    BootLogSave;
  }
}

BootLogSave;
Spawn(&BootLogLater,NULL,"BootLog");

//NvInstall.HC - put TempleOS on the HP's NVMe: copy the USB stick we booted from to the
//NVMe, block for block, from block 0 to the end of the stick's last partition. On the way the
//kernel's boot tag (TEMPLEOS-ON- then USB!) becomes ...NVME, so a kernel loaded from the
//NVMe mounts the NVMe first as C (see DskNVMe.HC, BootOnNVMe).
//
//ERASES the start of the NVMe. Run from the stick, over SSH:
//  ExeFile("C:/Home/NvInstall.HC");                (its own line: a line is compiled first)
//  NvInstall;                                      (starts a task, returns at once)
//  NvInstallRep;                                   (progress; "done" or "FAILED" at the end)
//Then reboot and pick the NVMe in the BIOS boot menu (F9).

#define NVI_CHUNK	128		//Blocks per step: 64 KB
#define NVI_TAG_LEN	16

I64 nvi_done=0,nvi_total=0,nvi_tags=0,nvi_bad=0,nvi_checked=0;
Bool nvi_busy=FALSE,nvi_ok=FALSE;
F64 nvi_t0=0;
U8 nvi_msg[256];
nvi_msg[0]=0;

I64 NvISym(U8 *name)
{//Address of a kernel function. The kernel's disk transports have no prototypes for us.
  CHashExport *e=HashFind(name,Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (e)
    return e->val;
  return 0;
}

Bool (*nvi_usb)(U8 *buf,I64 blk,I64 cnt,Bool wr)=NvISym("UsbXfer");
Bool (*nvi_nvk)(U8 *buf,I64 blk,I64 cnt,Bool wr)=NvISym("NVKXfer");
Bool (*nvi_onnvme)()=NvISym("BootOnNVMe");
I64 *nvi_nvk_blks=NvISym("nvk_blks");	//Size of the NVMe. Known even when it has no partitions

CBlkDev *NvIFind(Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr))
{//The block device whose transport is cb.
  I64 i;
  for (i=0;i<BLKDEVS_NUM;i++)
    if (blkdev.blkdevs[i].bd_signature==BD_SIGNATURE_VAL && blkdev.blkdevs[i].RAM_dsk==cb)
      return &blkdev.blkdevs[i];
  return NULL;
}

I64 NvITag(U8 *buf,I64 n)
{//Change every boot tag in n bytes. Returns how many.
  I64 i,res=0;
  for (i=0;i<=n-NVI_TAG_LEN;i++)
    //Written in two pieces, so this file itself is not a match when it is copied
    if (buf[i]=='T' && !MemCmp(buf+i,"TEMPLEOS-ON-",12) && !MemCmp(buf+i+12,"USB!",4)) {
      MemCpy(buf+i+12,"NVME",4);
      res++;
    }
  return res;
}

Bool NvIStep(CBlkDev *src,CBlkDev *dst,U8 *buf,U8 *chk,I64 blk,I64 n,Bool verify)
{//Copy n blocks at blk. Each device is locked only for its own transfer.
  Bool ok;
  BlkDevLock(src);
  ok=(*nvi_usb)(buf,blk,n,FALSE);
  BlkDevUnlock(src);
  if (!ok) {
    StrPrint(nvi_msg,"reading the stick failed at block %d",blk);
    return FALSE;
  }
  nvi_tags+=NvITag(buf,n*BLK_SIZE);
  if (dst)				//A blank NVMe has no block device yet
    BlkDevLock(dst);
  ok=(*nvi_nvk)(buf,blk,n,TRUE);
  if (ok && verify) {
    ok=(*nvi_nvk)(chk,blk,n,FALSE);
    nvi_checked+=n;
    if (ok && MemCmp(buf,chk,n*BLK_SIZE))
      nvi_bad++;
  }
  if (dst)
    BlkDevUnlock(dst);
  if (!ok) {
    StrPrint(nvi_msg,"writing the NVMe failed at block %d",blk);
    return FALSE;
  }
  return TRUE;
}

U0 NvInstallTask(I64 dummy=0)
{
  CBlkDev *src=NvIFind(nvi_usb),*dst=NvIFind(nvi_nvk);
  CMasterBoot mbr;
  U8 *buf=MAlloc(NVI_CHUNK*BLK_SIZE),*chk=MAlloc(NVI_CHUNK*BLK_SIZE);
  I64 i,n,end=0,step=0;
  no_warn dummy;
  nvi_ok=FALSE;
  nvi_done=nvi_tags=nvi_bad=nvi_checked=0;
  nvi_t0=tS;
  if (!nvi_usb || !nvi_nvk || !nvi_onnvme || !nvi_nvk_blks) {
    StrPrint(nvi_msg,"this kernel has no NVMe install support");
    goto nvi_end;
  }
  if (!src || *nvi_nvk_blks<=0) {
    StrPrint(nvi_msg,"stick %X, NVMe blocks %d: both needed",src,*nvi_nvk_blks);
    goto nvi_end;
  }
  BlkDevLock(src);
  i=(*nvi_usb)(&mbr,0,1,FALSE);
  BlkDevUnlock(src);
  if (!i || mbr.signature!=0xAA55) {
    StrPrint(nvi_msg,"no partition table on the stick");
    goto nvi_end;
  }
  for (i=0;i<4;i++)
    if (mbr.p[i].type && mbr.p[i].offset+mbr.p[i].size>end)
      end=mbr.p[i].offset+mbr.p[i].size;
  if (end<1024 || end>*nvi_nvk_blks) {
    StrPrint(nvi_msg,"stick ends at block %d, NVMe has %d: refused",end,*nvi_nvk_blks);
    goto nvi_end;
  }
  nvi_total=end;
  StrPrint(nvi_msg,"copying %d blocks (%d MB)",end,end>>11);
  //The first chunk (block 0: the partition table) last, so an unfinished copy does not look
  //like a TempleOS disk.
  nvi_done=NVI_CHUNK;
  while (nvi_done<end) {
    n=end-nvi_done;
    if (n>NVI_CHUNK)
      n=NVI_CHUNK;
    if (!NvIStep(src,dst,buf,chk,nvi_done,n,!(step++&15)))
      goto nvi_end;
    nvi_done+=n;
    Yield;
  }
  n=NVI_CHUNK;
  if (n>end)
    n=end;
  if (!NvIStep(src,dst,buf,chk,0,n,TRUE))
    goto nvi_end;
  if (nvi_bad)
    StrPrint(nvi_msg,"FAILED: %d chunks read back different",nvi_bad);
  else if (nvi_tags<1)
    StrPrint(nvi_msg,"FAILED: no boot tag found (kernel without BootOnNVMe?)");
  else {
    nvi_ok=TRUE;
    StrPrint(nvi_msg,"done: %d blocks in %d s, %d tags changed, %d blocks verified",
	  end,ToI64(tS-nvi_t0),nvi_tags,nvi_checked);
  }
nvi_end:
  Free(buf);
  Free(chk);
  nvi_busy=FALSE;
}

public U0 NvInstall()
{//Start the copy in its own task. ERASES the start of the NVMe.
  if (nvi_busy) {
    "Already running\n";
    return;
  }
  nvi_busy=TRUE;
  StrPrint(nvi_msg,"starting");
  Spawn(&NvInstallTask,NULL,"NvInstall");
  "Started. NvInstallRep; shows progress.\n";
}

public U0 NvInstallRep()
{//Progress of NvInstall.
  I64 s=ToI64(tS-nvi_t0);
  "%s\n",nvi_msg;
  if (!nvi_total)
    "busy %d, ok %d\n",nvi_busy,nvi_ok;
  else
    "%d of %d blocks (%d%%), %d s, tags %d, verified %d, bad %d, busy %d, ok %d\n",
	  nvi_done,nvi_total,nvi_done*100/nvi_total,s,nvi_tags,nvi_checked,nvi_bad,
	  nvi_busy,nvi_ok;
}

public U0 NvInstallWhere()
{//Which disk is C? After booting from the NVMe it should be the NVMe.
  CBlkDev *c=Let2BlkDev('C',FALSE);
  if (!nvi_onnvme) {
    "This kernel has no NVMe install support\n";
    return;
  }
  "Kernel loaded from the NVMe: %d\n",(*nvi_onnvme)();
  if (c)
    "C is the NVMe: %d\n",c->RAM_dsk==nvi_nvk;
}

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
//Where NvRelayout puts TempleOS: the NVMe (NvRelayout) or the only SATA disk (SataRelayout).
Bool (*nvi_dst)(U8 *buf,I64 blk,I64 cnt,Bool wr)=nvi_nvk;
I64 nvi_dst_blks=0;
U8 nvi_dst_tag[5]="NVME";
Bool (*nvi_onsata)()=NvISym("BootOnSata");
Bool (*nvi_ahci0)(U8 *buf,I64 blk,I64 cnt,Bool wr)=NvISym("AhciXfer0");
I64 (*nvi_ahci_blks)(I64 k)=NvISym("AhciBlks");
I64 *nvi_ahci_cnt=NvISym("ahci_cnt");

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
      MemCpy(buf+i+12,nvi_dst_tag,4);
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

//================================ New layout: C 27 GB, D 1 GB, EFI 32 MB, data (the rest)
//NvRelayout writes a new partition table on the NVMe, formats the partitions with TempleOS's
//own FAT32 formatter, copies the stick's C and D onto them file by file, marks their kernels,
//and copies the stick's EFI partition (block for block, kernel marked). ERASES the NVMe.
//Run from the stick, like NvInstall:  ExeFile(...);  then  NvRelayout;  then  NvInstallRep;
//After a reboot from the NVMe: C 27 GB, D 1 GB, E the data partition.
//
//Order, so a run that stops halfway never leaves a disk the firmware tries to boot:
// 1. block 0 of the NVMe is zeroed first: no partition table, so the firmware skips the NVMe
//    (legacy and UEFI) and boots the stick;
// 2. format, copy, mark the kernels;
// 3. the legacy boot chain is rebuilt for the new places. TempleOS's three boot stages find
//    each other by block number (MBR -> BootMHD2.BIN.C -> partition boot record ->
//    Kernel.BIN.C), and a file copy moves everything. BootHDIns and BootMHDIns can't be used:
//    they only talk to ATA disks. So their steps are done here through the NVMe transport;
// 4. the EFI partition, block for block;
// 5. the partition table last, read back and compared.

#define NVR_C_BLKS	52733952	//27 GB, a multiple of 2048 (1 MB)
#define NVR_D_BLKS	1951744		//1 GB
#define NVR_EFI_BLKS	65536		//32 MB
#define NVR_ALIGN	2048
#define NVR_BOOT_DIR	"0000Boot"	//Where BootMHDIns keeps stage 2 and the old MBR

U8 NvIFreeLet(U8 l)
{//First drive letter from l on that nobody uses.
  while (l<='Z' && blkdev.drvs[l-'A'].dv_signature==DRV_SIGNATURE_VAL)
    l++;
  return l;
}

U0 NvIPut(U8 *mbr,I64 i,I64 type,I64 start,I64 size,Bool active)
{//One partition table entry, LBA only.
  U8 *e=mbr+446+16*i;
  MemSet(e,0,16);
  e[0]=active*0x80;
  e[1]=0xFE; e[2]=0xFF; e[3]=0xFF;
  e[4]=type;
  e[5]=0xFE; e[6]=0xFF; e[7]=0xFF;
  *(e+8)(U32 *)=start;
  *(e+12)(U32 *)=size;
}

CDrv *NvIDrv(CBlkDev *bd,U8 l,I64 start,I64 size,I64 num)
{//Register a drive letter for a new, unformatted partition.
  CDrv *dv=DrvMakeFreeSlot(l);
  dv->bd=bd;
  dv->drv_offset=start;
  dv->size=size;
  dv->prt_num=num;
  dv->fs_type=FSt_FAT32;
  dv->dv_signature=DRV_SIGNATURE_VAL;
  return dv;
}

I64 NvITagFile(U8 *name)
{//Mark one kernel file. Returns tags changed.
  I64 size,n;
  U8 *b=FileRead(name,&size);
  if (!b)
    return 0;
  if (n=NvITag(b,size))
    FileWrite(name,b,size);
  Free(b);
  return n;
}

I64 NvIFileBlk(U8 *name,I64 *_size=NULL)
{//Disk block where a file starts, or 0. name begins with "X:/". Only for .C files: TempleOS
//keeps those in one piece (FileAttr: RS_ATTR_CONTIGUOUS), which the boot loaders rely on.
  CDirEntry de;
  I64 res;
  if (!FileFind(name,&de,FUF_JUST_FILES))
    return 0;
  res=Clus2Blk(Let2Drv(*name),de.clus);
  if (_size)
    *_size=de.size;
  Free(de.full_name);
  return res;
}

Bool NvIBootRec(U8 l)
{//BootHDIns's last step for drive l: its partition boot record loads its Kernel.BIN.C.
  CDrv *dv=Let2Drv(l,FALSE);
  CFAT32Boot br;
  U8 name[32];
  I64 i,size,blk;
  StrPrint(name,"%C:/Kernel.BIN.C",l);
  if (!dv || !(blk=NvIFileBlk(name,&size)))
    return FALSE;
  if (!BlkRead(dv,&br,dv->drv_offset,1))
    return FALSE;
  br.jump_and_nop[0]=OC_JMP_REL8;
  br.jump_and_nop[1]=offset(CFAT32Boot.code)-2;
  br.jump_and_nop[2]=OC_NOP;
  *BHD_BLK_CNT(U16 *)=(size+BLK_SIZE-1)>>BLK_SIZE_BITS;
  *BHD_DAP_BLK(I64 *)=blk;
  for (i=0;i<BHD_END-BHD_CODE;i++)
    br.code[i]=BHD_CODE(U8 *)[i];
  for (;i<sizeof(CFAT32Boot.code);i++)
    br.code[i]=0;
  return BlkWrite(dv,&br,dv->drv_offset,1);
}

I64 NvIStage2(U8 lc,I64 sc,I64 sd,I64 c0,I64 d0)
{//The stick's boot menu (stage 2, copied to lc:) lists the stick's partitions by block.
//Point each entry at the same partition on the NVMe, keeping the menu and its numbering.
//sc, sd: where the stick's C and D start. Returns where stage 2 now starts, 0 on failure.
  U8 name[64],old_name[64],new_name[64];
  I64 size,i,v,*a,old_mbr,new_mbr;
  U8 *b;
  StrPrint(name,"%C:/" NVR_BOOT_DIR "/BootMHD2.BIN.C",lc);
  StrPrint(old_name,"C:/" NVR_BOOT_DIR "/OldMBR.BIN.C");
  StrPrint(new_name,"%C:/" NVR_BOOT_DIR "/OldMBR.BIN.C",lc);
  old_mbr=NvIFileBlk(old_name);
  new_mbr=NvIFileBlk(new_name);
  if (!(b=FileRead(name,&size)))
    return 0;
  if (size!=BMHD2_END-BMHD2_START) {
    Free(b);
    return 0;
  }
  a=b+(BMHD2_BLK_ARRAY-BMHD2_START);
  for (i=0;i<8;i++) {
    v=a[i];
    if (v) {
      if (v==sc)
	a[i]=c0;
      else if (v==sd)
	a[i]=d0;
      else if (old_mbr && v==old_mbr && new_mbr)
	a[i]=new_mbr;
      else {
	Free(b);
	return 0;	//An entry we can't place: better no legacy boot than a wrong one
      }
    }
  }
  FileWrite(name,b,size);
  Free(b);
  return NvIFileBlk(name);
}

U0 NvRelayoutRun()
{
  CBlkDev *src=NvIFind(nvi_usb),*bd=NvIFind(nvi_dst);
  CMasterBoot mbr,zero,back;
  CDrv *sdc,*sdd;
  U8 *buf=MAlloc(NVI_CHUNK*BLK_SIZE),*chk=MAlloc(NVI_CHUNK*BLK_SIZE),lc,ld,lg,cs[32],ds[32],*mc;
  I64 i,n,c0,d0,e0,g0,gs,efi_src=0,blks,s2,s2_size;
  if (!nvi_usb || !nvi_dst || !nvi_onnvme || !nvi_dst_blks) {
    StrPrint(nvi_msg,"this kernel has no NVMe install support");
    goto nvr_end;
  }
  if ((*nvi_onnvme)() || (nvi_onsata && (*nvi_onsata)()) || !src || Let2BlkDev('C')!=src) {
    StrPrint(nvi_msg,"boot from the stick first (C must be the stick)");
    goto nvr_end;
  }
  sdc=Let2Drv('C',FALSE);
  sdd=Let2Drv('D',FALSE);
  if (!sdc || !sdd || sdd->bd!=src) {
    StrPrint(nvi_msg,"the stick needs drives C and D");
    goto nvr_end;
  }
  blks=nvi_dst_blks;
  if (blks>0xFFFFFFFF) {		//MBR entries hold 32-bit block numbers
    StrPrint(nvi_msg,"NVMe over 2 TB: an MBR can't describe it");
    goto nvr_end;
  }
  c0=NVR_ALIGN;
  d0=c0+NVR_C_BLKS;
  e0=d0+NVR_D_BLKS;
  g0=e0+NVR_EFI_BLKS;
  gs=(blks-g0)&~(NVR_ALIGN-1);
  if (gs<NVR_ALIGN*1024) {
    StrPrint(nvi_msg,"NVMe too small: %d blocks",blks);
    goto nvr_end;
  }
  //The stick's partition table: boot code to keep, and where its EFI partition is.
  BlkDevLock(src);
  i=(*nvi_usb)(&mbr,0,1,FALSE);
  BlkDevUnlock(src);
  if (!i || mbr.signature!=0xAA55) {
    StrPrint(nvi_msg,"no partition table on the stick");
    goto nvr_end;
  }
  for (i=0;i<4;i++)
    if (mbr.p[i].type==0xEF && mbr.p[i].size==NVR_EFI_BLKS)
      efi_src=mbr.p[i].offset;
  if (!efi_src) {
    StrPrint(nvi_msg,"the stick has no 32 MB EFI partition");
    goto nvr_end;
  }
  //Forget the NVMe's old drives and their cached blocks; no read cache while we work.
  //Two passes: DskCacheInvalidate re-initializes the disk, which looks up its first drive
  //letter, so no drive may be gone yet while any is still being invalidated.
  if (bd) {
    for (i=0;i<DRVS_NUM;i++)
      if (blkdev.drvs[i].dv_signature==DRV_SIGNATURE_VAL && blkdev.drvs[i].bd==bd)
	DskCacheInvalidate(&blkdev.drvs[i]);
    for (i=0;i<DRVS_NUM;i++)
      if (blkdev.drvs[i].dv_signature==DRV_SIGNATURE_VAL && blkdev.drvs[i].bd==bd)
	DrvDel(&blkdev.drvs[i]);
  } else {//A blank NVMe: no block device yet. Make one, as the kernel would.
    for (i=0;i<BLKDEVS_NUM;i++)
      if (blkdev.blkdevs[i].bd_signature!=BD_SIGNATURE_VAL) {
	bd=&blkdev.blkdevs[i];
	break;
      }
    if (!bd) {
      StrPrint(nvi_msg,"no free block device slot");
      goto nvr_end;
    }
    MemSet(bd,0,sizeof(CBlkDev));
    bd->type=6;				//BDT_NVME
    bd->blk_size=BLK_SIZE;
    bd->max_blk=blks-1;
    bd->RAM_dsk=nvi_dst;
    bd->bd_signature=BD_SIGNATURE_VAL;
  }
  bd->flags&=~BDF_READ_CACHE;
  //1. No partition table: until step 5 the firmware won't try to boot the NVMe.
  MemSet(&zero,0,BLK_SIZE);
  BlkDevLock(bd);
  i=(*nvi_dst)(&zero,0,1,TRUE);
  BlkDevUnlock(bd);
  if (!i) {
    StrPrint(nvi_msg,"FAILED: clearing block 0 of the NVMe");
    goto nvr_end;
  }
  //2. Format, copy, mark.
  lc=NvIFreeLet('L');
  bd->first_drv_let=lc;
  ld=NvIFreeLet(lc+1);
  lg=NvIFreeLet(ld+1);
  StrPrint(nvi_msg,"formatting %C: %C: %C:",lc,ld,lg);
  NvIDrv(bd,lc,c0,NVR_C_BLKS,0);
  NvIDrv(bd,ld,d0,NVR_D_BLKS,1);
  NvIDrv(bd,lg,g0,gs,3);
  Fmt(lc,TRUE,FALSE,FSt_FAT32);
  Fmt(ld,TRUE,FALSE,FSt_FAT32);
  Fmt(lg,TRUE,FALSE,FSt_FAT32);
  StrPrint(cs,"%C:/",lc);
  StrPrint(ds,"%C:/",ld);
  StrPrint(nvi_msg,"copying C: to %s",cs);
  n=CopyTree("C:/",cs);
  StrPrint(nvi_msg,"copying D: to %s",ds);
  n+=CopyTree("D:/",ds);
  StrPrint(cs,"%C:/Kernel.BIN.C",lc);
  StrPrint(ds,"%C:/Kernel.BIN.C",ld);
  if (!FileFind(cs) || !FileFind(ds)) {
    StrPrint(nvi_msg,"FAILED: format or copy (%d files copied, no Kernel.BIN.C on %C: or %C:)",
	  n,lc,ld);
    goto nvr_end;
  }
  nvi_tags=NvITagFile(cs)+NvITagFile(ds);
  if (nvi_tags<2) {
    StrPrint(nvi_msg,"FAILED: only %d of the 2 copied kernels marked",nvi_tags);
    goto nvr_end;
  }
  //3. Legacy boot chain. Boot records after the kernels are marked: marking rewrites them.
  StrPrint(nvi_msg,"boot records");
  if (!NvIBootRec(lc) || !NvIBootRec(ld)) {
    StrPrint(nvi_msg,"FAILED: writing the partition boot records");
    goto nvr_end;
  }
  if (!(s2=NvIStage2(lc,sdc->drv_offset,sdd->drv_offset,c0,d0))) {
    StrPrint(nvi_msg,"FAILED: boot menu (stage 2) on %C: missing or not understood",lc);
    goto nvr_end;
  }
  s2_size=BMHD2_END-BMHD2_START;
  mc=&mbr;
  mc+=offset(CMasterBoot.code);		//The stage 1 code, as BootMHDIns put it there
  *(mc+(BMHD_BLK_CNT-BMHD_CODE))(U16 *)=(s2_size+BLK_SIZE-1)>>BLK_SIZE_BITS;
  *(mc+(BMHD_DAP_BLK-BMHD_CODE))(I64 *)=s2;
  //4. EFI partition, block for block.
  StrPrint(nvi_msg,"copying the EFI partition");
  nvi_total=NVR_EFI_BLKS;
  for (nvi_done=0;nvi_done<NVR_EFI_BLKS;nvi_done+=NVI_CHUNK) {
    BlkDevLock(src);
    i=(*nvi_usb)(buf,efi_src+nvi_done,NVI_CHUNK,FALSE);
    BlkDevUnlock(src);
    nvi_tags+=NvITag(buf,NVI_CHUNK*BLK_SIZE);
    BlkDevLock(bd);
    if (i)
      i=(*nvi_dst)(buf,e0+nvi_done,NVI_CHUNK,TRUE);
    if (i)
      i=(*nvi_dst)(chk,e0+nvi_done,NVI_CHUNK,FALSE);
    BlkDevUnlock(bd);
    if (!i || MemCmp(buf,chk,NVI_CHUNK*BLK_SIZE)) {
      StrPrint(nvi_msg,"FAILED: EFI partition copy at block %d",nvi_done);
      goto nvr_end;
    }
    nvi_checked+=NVI_CHUNK;
  }
  if (nvi_tags<3) {
    StrPrint(nvi_msg,"FAILED: only %d of 3 kernels marked (%d files copied)",nvi_tags,n);
    goto nvr_end;
  }
  //5. The partition table, last: the stick's boot code (now pointing at the NVMe's stage 2)
  //and four entries.
  NvIPut(&mbr,0,0x0C,c0,NVR_C_BLKS,TRUE);
  NvIPut(&mbr,1,0x0C,d0,NVR_D_BLKS,FALSE);
  NvIPut(&mbr,2,0xEF,e0,NVR_EFI_BLKS,FALSE);
  NvIPut(&mbr,3,0x0C,g0,gs,FALSE);
  mbr.signature=0xAA55;
  BlkDevLock(bd);
  i=(*nvi_dst)(&mbr,0,1,TRUE);
  if (i)
    i=(*nvi_dst)(&back,0,1,FALSE);
  BlkDevUnlock(bd);
  if (!i || MemCmp(&mbr,&back,BLK_SIZE)) {
    StrPrint(nvi_msg,"FAILED: writing the partition table");
    goto nvr_end;
  }
  nvi_ok=TRUE;
  StrPrint(nvi_msg,"done: %d files copied, %d kernels marked, %C: %d MB, %C: %d MB, "
	"%C: %d MB, legacy and UEFI boot, in %d s",n,nvi_tags,lc,NVR_C_BLKS>>11,ld,
	NVR_D_BLKS>>11,lg,gs>>11,ToI64(tS-nvi_t0));
nvr_end:
  //On failure block 0 stays zero (if step 1 ran): the NVMe doesn't boot, the stick does.
  Free(buf);
  Free(chk);
}

U0 NvRelayoutTask(I64 dummy=0)
{//An exception must not leave NvInstallRep saying "busy" for ever: catch it and say FAILED.
  U8 was[256];
  no_warn dummy;
  Silent;
  nvi_ok=FALSE;
  nvi_done=nvi_tags=nvi_bad=nvi_checked=nvi_total=0;
  nvi_t0=tS;
  try
    NvRelayoutRun;
  catch {
    Fs->catch_except=TRUE;
    nvi_ok=FALSE;
    StrCpy(was,nvi_msg);
    StrPrint(nvi_msg,"FAILED: exception '%c' during \"%s\" (block 0 of the NVMe is zero "
	  "if the format had started: the stick still boots)",Fs->except_ch,was);
  }
  nvi_busy=FALSE;
}

public U0 NvRelayout()
{//New NVMe layout in its own task: C 27 GB, D 1 GB, EFI, data. ERASES the NVMe.
  if (nvi_busy) {
    "Already running\n";
    return;
  }
  nvi_dst=nvi_nvk;
  nvi_dst_blks=0;
  if (nvi_nvk_blks)
    nvi_dst_blks=*nvi_nvk_blks;
  StrCpy(nvi_dst_tag,"NVME");
  nvi_busy=TRUE;
  StrPrint(nvi_msg,"starting");
  Spawn(&NvRelayoutTask,NULL,"NvRelayout");
  "Started. NvInstallRep; shows progress.\n";
}

public U0 SataRelayout()
{//The same layout on the only SATA disk (a laptop's): C 27 GB, D 1 GB, EFI, data. ERASES it.
//Its kernels are marked ...SATA: loaded from that disk, the kernel mounts it first, as C.
  if (nvi_busy) {
    "Already running\n";
    return;
  }
  if (!nvi_ahci0 || !nvi_ahci_blks || !nvi_ahci_cnt || !nvi_onsata) {
    StrPrint(nvi_msg,"FAILED: this kernel has no SATA install support");
    "%s\n",nvi_msg;
    return;
  }
  if (*nvi_ahci_cnt!=1) {
    StrPrint(nvi_msg,"FAILED: %d SATA disks (this needs exactly one)",*nvi_ahci_cnt);
    "%s\n",nvi_msg;
    return;
  }
  nvi_dst=nvi_ahci0;
  nvi_dst_blks=(*nvi_ahci_blks)(0);
  StrCpy(nvi_dst_tag,"SATA");
  nvi_busy=TRUE;
  StrPrint(nvi_msg,"starting (SATA disk, %d MB)",nvi_dst_blks>>11);
  Spawn(&NvRelayoutTask,NULL,"SataRelayout");
  "Started. NvInstallRep; shows progress.\n";
}

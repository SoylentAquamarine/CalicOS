//MacInstall.HC - install CalicOS on a Mac's only SATA disk as ONE partition. ERASES the disk.
//
//WHY THIS LAYOUT: a Mac's firmware boots BIOS mode (Boot Camp) from any disk whose MBR has
//real entries or boot code, and the kernel crashes in BIOS mode on the 2009 MacBook Pro. A disk
//laid out like a Mac's own (protective MBR, GPT, a FAT32 EFI system partition holding
//\EFI\BOOT\BOOTX64.EFI), plus a root mach_kernel and System/Library/CoreServices (boot.efi,
//SystemVersion.plist) so the firmware sees a Mac system disk, is booted in EFI mode with nothing
//pressed. A Mac that had macOS needs one NVRAM reset (Cmd+Option+P+R at power-on) afterwards:
//its stale startup-disk settings otherwise send it hunting (white screen) to "No bootable device".
//
//WHAT IT MAKES: one 20 GB FAT32 partition at block 2048, GPT type "EFI system partition".
//It is C: (the kernel mounts a FAT32 one of that type, see src/System/Kernel/BlkDev/DskAhci.HC) and holds the
//loader, the kernel marked ...SATA, and everything else from the stick's C:. The rest of the
//disk is left empty. No D:, no legacy boot chain.
//
//USE (booted from the stick, which must be C:), each on its own line:
//  #include "::/System/Install/NvInstall.HC"
//  #include "::/System/Install/MacInstall.HC"
//  MacInstall;      then  NvInstallRep;  until it says done or FAILED.
//The partition table is written LAST: if anything fails before, the disk has no table and
//the stick still boots.

#define MI_C_START	2048
#define MI_C_BLKS	(20*1024*2048)	//20 GB

//On-disk GUID bytes of the EFI system partition type, C12A7328-F81F-11D2-BA4B-00A0C93EC93B.
U8 *mi_name="CalicOS";
U8 *mi_plist="<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<plist version=\"1.0\">\n<dict>\n"
	"\t<key>ProductBuildVersion</key>\n\t<string></string>\n"
	"\t<key>ProductName</key>\n\t<string>Linux</string>\n"
	"\t<key>ProductVersion</key>\n\t<string>CalicOS</string>\n</dict>\n</plist>\n";
U8 mi_esp[16]={0x28,0x73,0x2A,0xC1,0x1F,0xF8,0xD2,0x11,0xBA,0x4B,0x00,0xA0,0xC9,0x3E,0xC9,0x3B};

I64 MiCrc(U8 *b,I64 n)
{//CRC-32 (the zip/GPT one), bit by bit: only 16 KB to do.
  I64 i,j,c=0xFFFFFFFF;
  for (i=0;i<n;i++) {
    c^=b[i];
    for (j=0;j<8;j++)
      if (c&1)
	c=(c>>1)^0xEDB88320;
      else
	c>>=1;
  }
  return c^0xFFFFFFFF;
}

U0 MiGuid(U8 *g)
{//A random (version 4) GUID.
  *g(U64 *)=RandU64^GetTSC;
  *(g+8)(U64 *)=RandU64^(GetTSC<<17);
  g[7]=(g[7]&0x0F)|0x40;
  g[8]=(g[8]&0x3F)|0x80;
}

U0 MiHdr(U8 *h,I64 cur,I64 alt,I64 elba,I64 blks,U8 *disk_guid,I64 ecrc)
{//One GPT header (block cur), with its CRC.
  MemSet(h,0,BLK_SIZE);
  MemCpy(h,"EFI PART",8);
  *(h+8)(U32 *)=0x10000;
  *(h+12)(U32 *)=92;
  *(h+24)(I64 *)=cur;
  *(h+32)(I64 *)=alt;
  *(h+40)(I64 *)=34;
  *(h+48)(I64 *)=blks-34;
  MemCpy(h+56,disk_guid,16);
  *(h+72)(I64 *)=elba;
  *(h+80)(U32 *)=128;
  *(h+84)(U32 *)=128;
  *(h+88)(U32 *)=ecrc;
  *(h+16)(U32 *)=MiCrc(h,92);
}

Bool MiWr(U8 *b,I64 blk,I64 cnt,U8 *chk,CBlkDev *bd)
{//Write and read back.
  Bool ok;
  BlkDevLock(bd);
  ok=(*nvi_dst)(b,blk,cnt,TRUE) && (*nvi_dst)(chk,blk,cnt,FALSE) && !MemCmp(b,chk,cnt*BLK_SIZE);
  BlkDevUnlock(bd);
  return ok;
}

U0 MacInstallRun()
{
  CBlkDev *src=NvIFind(nvi_usb),*bd=NvIFind(nvi_dst);
  U8 *ent=CAlloc(32*BLK_SIZE),*hdr=CAlloc(BLK_SIZE),*mbr=CAlloc(BLK_SIZE),
	*chk=CAlloc(32*BLK_SIZE),*zero=CAlloc(34*BLK_SIZE),*chk2=CAlloc(34*BLK_SIZE),
	dg[16],cs[80],cs2[80],lc;
  I64 i,n,blks=nvi_dst_blks,ecrc;
  if (!src || Let2BlkDev('C')!=src) {
    StrPrint(nvi_msg,"FAILED: boot from the stick first (C must be the stick)");
    goto mi_end;
  }
  if (blks<MI_C_START+MI_C_BLKS+34 || blks>0xFFFFFFFF) {
    StrPrint(nvi_msg,"FAILED: disk is %d blocks (needs over 20 GB, under 2 TB)",blks);
    goto mi_end;
  }
  if (bd) {
    NvIForget(bd);
  } else {
    for (i=0;i<BLKDEVS_NUM;i++)
      if (blkdev.blkdevs[i].bd_signature!=BD_SIGNATURE_VAL) {
	bd=&blkdev.blkdevs[i];
	break;
      }
    if (!bd) {
      StrPrint(nvi_msg,"FAILED: no free block device slot");
      goto mi_end;
    }
    MemSet(bd,0,sizeof(CBlkDev));
    bd->type=6;				//BDT_NVME, as the kernel's AHCI code uses
    bd->blk_size=BLK_SIZE;
    bd->max_blk=blks-1;
    bd->RAM_dsk=nvi_dst;
    bd->bd_signature=BD_SIGNATURE_VAL;
  }
  bd->flags&=~BDF_READ_CACHE;
  //1. Wipe both partition table areas: the old MBR, GPT and backup GPT are gone.
  StrPrint(nvi_msg,"wiping the partition tables");
  nvi_erased=TRUE;
  if (!MiWr(zero,0,34,chk2,bd) || !MiWr(zero,blks-34,34,chk2,bd)) {
    StrPrint(nvi_msg,"FAILED: wiping the partition tables");
    goto mi_end;
  }
  //2. Format the one partition and copy the stick's C: onto it.
  lc=NvIFreeLet('L');
  bd->first_drv_let=lc;
  StrPrint(nvi_msg,"formatting %C: (20 GB)",lc);
  NvIDrv(bd,lc,MI_C_START,MI_C_BLKS,0);
  Fmt(lc,TRUE,FALSE,FSt_FAT32);
  StrPrint(cs,"%C:/",lc);
  StrPrint(nvi_msg,"copying C: to %s",cs);
  n=CopyTree("C:/",cs);
  if (copy_tree_errs) {
    StrPrint(nvi_msg,"FAILED: %d files or folders could not be copied (%d were)",
	  copy_tree_errs,n);
    goto mi_end;
  }
  BootFilePath(cs,lc,"Kernel.BIN.C");
  if (!FileFind(cs)) {
    StrPrint(nvi_msg,"FAILED: %d files copied, no %s",n,cs);
    goto mi_end;
  }
  StrPrint(cs,"%C:/EFI/BOOT/BOOTX64.EFI",lc);
  if (!FileFind(cs)) {
    StrPrint(nvi_msg,"FAILED: %d files copied, no %s",n,cs);
    goto mi_end;
  }
  //The firmware's unattended startup looks for a Mac system disk: a root mach_kernel (any
  //content) and System/Library/CoreServices with SystemVersion.plist and boot.efi.
  StrPrint(cs,"%C:/System",lc);
  DirMk(cs);
  StrPrint(cs,"%C:/System/Library",lc);
  DirMk(cs);
  StrPrint(cs,"%C:/System/Library/CoreServices",lc);
  DirMk(cs);
  StrPrint(cs,"%C:/mach_kernel",lc);
  i=FileWrite(cs,"This file is required for booting\n",34);
  StrPrint(cs,"%C:/System/Library/CoreServices/SystemVersion.plist",lc);
  if (!i || !FileWrite(cs,mi_plist,StrLen(mi_plist))) {
    StrPrint(nvi_msg,"FAILED: writing the files a Mac looks for");
    goto mi_end;
  }
  StrPrint(cs,"%C:/EFI/BOOT/BOOTX64.EFI",lc);
  StrPrint(cs2,"%C:/System/Library/CoreServices/boot.efi",lc);
  if (Copy(cs,cs2)!=1 || !FileFind(cs2)) {
    StrPrint(nvi_msg,"FAILED: no %s",cs2);
    goto mi_end;
  }
  BootFilePath(cs,lc,"Kernel.BIN.C");
  nvi_tags=NvITagFile(cs);
  if (nvi_tags<1) {
    StrPrint(nvi_msg,"FAILED: the copied kernel was not marked");
    goto mi_end;
  }
  //3. GPT: one entry. Backup copy at the end, then the primary.
  StrPrint(nvi_msg,"writing the GPT");
  MiGuid(dg);
  MemCpy(ent,mi_esp,16);
  MiGuid(ent+16);
  *(ent+32)(I64 *)=MI_C_START;
  *(ent+40)(I64 *)=MI_C_START+MI_C_BLKS-1;
  for (i=0;i<7;i++)			//Name: "CalicOS" in UTF-16
    *(ent+56+2*i)(U16 *)=mi_name[i];
  ecrc=MiCrc(ent,32*BLK_SIZE);
  MiHdr(hdr,blks-1,1,blks-33,blks,dg,ecrc);
  if (!MiWr(ent,blks-33,32,chk,bd) || !MiWr(hdr,blks-1,1,chk,bd)) {
    StrPrint(nvi_msg,"FAILED: writing the backup GPT");
    goto mi_end;
  }
  MiHdr(hdr,1,blks-1,2,blks,dg,ecrc);
  if (!MiWr(ent,2,32,chk,bd) || !MiWr(hdr,1,1,chk,bd)) {
    StrPrint(nvi_msg,"FAILED: writing the GPT");
    goto mi_end;
  }
  //4. Protective MBR, last: one 0xEE entry over the whole disk, no boot code.
  MemSet(mbr,0,BLK_SIZE);
  MiGuid(dg);				//A fresh random number: 4 bytes of it are the disk signature
  MemCpy(mbr+440,dg,4);
  mbr[446+2]=2;
  mbr[446+4]=0xEE;
  mbr[446+5]=0xFE;
  mbr[446+6]=0xFF;
  mbr[446+7]=0xFF;
  *(mbr+446+8)(U32 *)=1;
  *(mbr+446+12)(U32 *)=blks-1;
  mbr[510]=0x55;
  mbr[511]=0xAA;
  if (!MiWr(mbr,0,1,chk,bd)) {
    StrPrint(nvi_msg,"FAILED: writing the protective MBR");
    goto mi_end;
  }
  nvi_ok=TRUE;
  StrPrint(nvi_msg,"done: %d files copied, kernel marked, one 20 GB partition (%C:), GPT, "
	"EFI boot, in %d s",n,lc,ToI64(tS-nvi_t0));
mi_end:
  Free(ent);
  Free(hdr);
  Free(mbr);
  Free(chk);
  Free(zero);
  Free(chk2);
}

U0 MacInstallTask(I64 dummy=0)
{
  U8 was[256];
  no_warn dummy;
  CBlkDev *bd;
  Silent;
  nvi_ok=nvi_erased=FALSE;
  nvi_done=nvi_tags=nvi_bad=nvi_checked=nvi_total=0;
  nvi_t0=tS;
  try
    MacInstallRun;
  catch {
    Fs->catch_except=TRUE;
    nvi_ok=FALSE;
    StrCpy(was,nvi_msg);
    StrPrint(nvi_msg,"FAILED: exception '%c' during \"%s\"",Fs->except_ch,was);
  }
  if (!nvi_ok && nvi_erased && (bd=NvIFind(nvi_dst)))
    try		//Its half-made drive must not stay around with a letter
      NvIForget(bd);
    catch
      Fs->catch_except=TRUE;
  nvi_busy=FALSE;
}

public U0 MacInstall()
{//ERASES the only SATA disk: one 20 GB FAT32 EFI partition, GPT, boots in EFI mode.
  if (nvi_busy) {
    "Already running\n";
    return;
  }
  if (!nvi_ahci0 || !nvi_ahci_blks || !nvi_ahci_cnt) {
    StrPrint(nvi_msg,"FAILED: this kernel has no SATA support");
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
  Spawn(&MacInstallTask,NULL,"MacInstall");
  "Started. NvInstallRep; shows progress.\n";
}

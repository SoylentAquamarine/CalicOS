U0 BlkDevLockFwdingSet(CBlkDev *bd)
{  //If two blkdevs on same controller, use just one lock
  CBlkDev *bd1;
  I64 i;
  switch (bd->type) {
    case BDT_RAM:
      break;
    case BDT_ISO_FILE_READ:
    case BDT_ISO_FILE_WRITE:
      bd->lock_fwding=Let2BlkDev(*bd->file_dsk_name);
      break;
    case BDT_ATA:
    case BDT_ATAPI:
      for (i=0;i<BLKDEVS_NUM;i++) {
	bd1=&blkdev.blkdevs[i];
	if (bd1->bd_signature==BD_SIGNATURE_VAL && bd!=bd1 &&
	      (bd1->type==BDT_ATAPI || bd1->type==BDT_ATA) &&
	      bd1->base0==bd->base0) {
	  bd->lock_fwding=bd1;
	  break;
	}
      }
      break;
  }
}

#define EBR_MAX	64
Bool NextEBR(CBlkDev *bd,I64 *current,I64 *base,I64 link,I64 *seen,I64 *cnt)
{//The next table in a chain of extended partitions. The first link is from the start of the disk,
//the others from the first table. A chain may go back on the disk (a partition made later in a gap),
//but a table that was seen before means a circle. seen has room for EBR_MAX.
  I64 next=link,i;
  if (!link) return FALSE;
  if (*base==INVALID_CLUS) *base=link;
  else next+=*base;
  if (next>bd->max_blk || *cnt>=EBR_MAX) return FALSE;
  for (i=0;i<*cnt;i++)
    if (seen[i]==next) return FALSE;
  seen[*cnt]=next;
  *cnt=*cnt+1;
  *current=next;
  return TRUE;
}

I64 BlkDevAdd(CBlkDev *bd,I64 prt_num=I64_MIN,
	Bool whole_drv,Bool make_free)
{//It will mount just one partition of prt_num>=0.
//When repartitioing whole drive, whole_drv=TRUE.
  I64 i,j,ext_base,offset,res=0,num=0,seen[EBR_MAX],seen_cnt=0;
  CDrv *dv;
  CRedSeaBoot br;
  CMasterBoot mbr;
  Bool keep_disk=FALSE;

  bd->bd_signature=BD_SIGNATURE_VAL;
  if (make_free)
    dv=DrvMakeFreeSlot(bd->first_drv_let);
  else
    dv=DrvMakeFreeSlot(DrvNextFreeLet(bd->first_drv_let));
  dv->bd=bd;
  dv->drv_offset=bd->drv_offset;
  dv->size=bd->max_blk+1-bd->drv_offset;
  switch (bd->type) {
    case BDT_RAM:
    case BDT_ISO_FILE_READ:
    case BDT_ISO_FILE_WRITE:
      dv->dv_signature=DRV_SIGNATURE_VAL;
      dv->prt_num=num;
      dv->fs_type=FSt_REDSEA;
//This is to force creation of a RAM
      //drive during boot, so it is probably
      //MAlloced to the same addr and can
      //be assumed to be already formatted.
      //If this line is removed, RAM Drives
      //will be alloced on a just-in-time
      //basis.
      if (BlkDevInit(bd))
	res++;
      else
	dv->dv_signature=0;
      break;
    case BDT_ATA:
      dv->dv_signature=DRV_SIGNATURE_VAL; //Temporarily validate
      if (!BlkDevInit(bd))
	dv->dv_signature=0; //Revoke validation
      else {
	dv->dv_signature=0; //Revoke validation
        keep_disk=TRUE;
	if (whole_drv) {
	  dv->dv_signature=DRV_SIGNATURE_VAL;
	  dv->prt_num=num;
	  res++;
	  dv->fs_type=FSt_REDSEA;
	  dv->size=bd->max_blk+1-bd->drv_offset;
//The following read is a test read.
	  //if it hangs, the drive is not supported.
	  ATAReadBlks(bd,&mbr,0,1);
	  break;
	}
	offset=0;
	ext_base=INVALID_CLUS;
	while (prt_num<0 || num<=prt_num) {
	  ATAReadBlks(bd,&mbr,offset,1);
	  if (mbr.signature!=0xAA55)
	    break;
          if (!offset && FATBits(&mbr,bd->max_blk+1)) {
            dv->dv_signature=DRV_SIGNATURE_VAL;
            dv->size=bd->max_blk+1;
            dv->drv_offset=0;
            dv->fs_type=FSt_FAT32;
            FAT32Init(dv);
            res++;
            break;
          }
	  j=-1;
	  for (i=0;i<4 && (prt_num<0 || num<=prt_num);i++) {
	    if (mbr.p[i].type) {
	      if (make_free)
		dv=DrvMakeFreeSlot(bd->first_drv_let+res);
	      else
		dv=DrvMakeFreeSlot(DrvNextFreeLet(bd->first_drv_let+res));
	      dv->bd=bd;
	      dv->drv_offset=mbr.p[i].offset+offset;
	      dv->size	=mbr.p[i].size;
	      switch (mbr.p[i].type) {
		case MBR_PT_REDSEA:
		  dv->dv_signature=DRV_SIGNATURE_VAL;
		  dv->prt_num=num;
		  res++;
		  dv->fs_type=FSt_REDSEA;
		  RedSeaInit(dv);
		  break;
		case MBR_PT_FAT12:
		case MBR_PT_FAT16a:
		case MBR_PT_FAT16b:
		case MBR_PT_FAT16c:
		case MBR_PT_FAT32a:
		case MBR_PT_FAT32b:
		case MBR_PT_FAT32c:
		case MBR_PT_FAT32d:
		case MBR_PT_FAT32e:
		case MBR_PT_FAT32f:
		  ATAReadBlks(bd,&br,dv->drv_offset,1);
		  dv->dv_signature=DRV_SIGNATURE_VAL;
		  dv->prt_num=num;
		  res++;
		  if (br.signature==MBR_PT_REDSEA) {
		    dv->fs_type=FSt_REDSEA;
		    RedSeaInit(dv);
		  } else {
		    dv->fs_type=FSt_FAT32;
		    FAT32Init(dv);
		  }
		  break;
		case MBR_PT_NTFS:
		  dv->dv_signature=DRV_SIGNATURE_VAL;
		  dv->prt_num=num;
		  res++;
		  dv->fs_type=FSt_NTFS;
                  if (EXFAT_ENABLE && dv->drv_offset>=0 && dv->size>=24 &&
                        dv->size-1<=bd->max_blk-dv->drv_offset) {
                    ATAReadBlks(bd,&br,dv->drv_offset,1);
                    if (!MemCmp((&br)(U8 *)+3,"EXFAT   ",8) && !ExFatInit(dv))
                      dv->fs_type=FSt_UNKNOWN;
                  }
		  break;
		case 5:
		case 15:
		  j=i;
		  break;
		default:
		  dv->dv_signature=DRV_SIGNATURE_VAL;
		  dv->prt_num=num;
		  res++;
		  dv->fs_type=FSt_UNKNOWN;
	      }
	      num++;
	    }
	  }
	  if (Let2BlkDevType(bd->first_drv_let+res)!=bd->type)
	    break;
	  if (j<0)
	    break;
	  if (!NextEBR(bd,&offset,&ext_base,mbr.p[j].offset,seen,&seen_cnt)) break;
	}
      }
      break;
    case BDT_ATAPI:
      dv->dv_signature=DRV_SIGNATURE_VAL;
      dv->prt_num=num;
      res++;
      dv->fs_type=FSt_ISO9660; //Start with this
      dv->size=0;
      break;
  }
  if (res || keep_disk)
    BlkDevLockFwdingSet(bd);
  else
    BlkDevDel(bd);
  return res;
}

Bool DrvEnable(U8 drv_let,Bool val)
{//Can unmount or remount, but not mount the first time.
  CDrv *dv;
  if (dv=Let2Drv(drv_let,FALSE))
    return !LBEqu(&dv->fs_type,FStf_DISABLE,!val);
  else
    return FALSE;
}

I64 SysGetI64()
{
  U8 st[STR_LEN];
  GetS(st,STR_LEN,FALSE);
  return Str2I64(st,16);
}

Bool GetBaseUnit(CBlkDev *bd)
{
  I64 ch;
  Bool probe;
  #exe {
    if (kernel_cfg->opts[CFG_DONT_PROBE])
      StreamPrint("probe=FALSE;");
    else
      StreamPrint("probe=TRUE;");
  };
  if (!probe || !BootDVDProbeAll(bd)) {
    "\nDon't worry.  This is not a product\n"
	  "registration.	CalicOS just needs the\n"
	  "I/O port numbers for the CD/DVD.\n"
	  "\nRetry the ports above or check Windows\n"
	  "system information under I/O ports for\n"
	  "'IDE', 'ATA' or 'SATA'.\n"
	  "In Linux, use 'lspci -v' for ports.\n"
	  "\n\nEnter 4-digit hex I/O Port number.\n"
	  "CD/DVD I/O Port Base0: 0x";
    bd->base0=SysGetI64;
    bd->base1=0;
    bd->unit =0;
    if (bd->base0) {
      "\nUnit (0 or 1): ";
      do ch=GetChar(,FALSE);
      while (!('0'<=ch<='1'));
      '' ch;
      bd->unit=ch-'0';
      blkdev.dvd_boot_is_good=BootDVDProbe(bd);
      return TRUE;
    } else {
      blkdev.dvd_boot_is_good=FALSE;
      return FALSE;
    }
  }
  return FALSE;
}

U0 AtaMoveOff()
{//Loaded from SATA or NVMe: the build's kernel config mounted an IDE disk as C:, which is
//ours (seen in VirtualBox with a disk on its IDE controller). Give such disks I: on instead.
  I64 i,base0,base1,unit;
  CBlkDev *bd,*nb;
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    if (bd->bd_signature==BD_SIGNATURE_VAL && bd->type==BDT_ATA && bd->first_drv_let<'I') {
      base0=bd->base0;
      base1=bd->base1;
      unit=bd->unit;
      BlkDevDel(bd);
      nb=BlkDevNextFreeSlot('I',BDT_ATA);
      nb->base0=base0;
      nb->base1=base1;
      nb->unit=unit;
      BlkDevAdd(nb,,FALSE,FALSE);
    }
  }
}

Bool BootDrvThere()
{//Is there the drive that this kernel starts from?
  return blkdev.drvs[blkdev.boot_drv_let-'A'].dv_signature==DRV_SIGNATURE_VAL;
}

U0 BlkDevsInitAll()
{
  CBlkDev *bd;
  I64 i;
  blkdev.blkdevs=CAlloc(sizeof(CBlkDev)*BLKDEVS_NUM);
  blkdev.drvs=CAlloc(sizeof(CDrv)*DRVS_NUM);
  for (i=0;i<DRVS_NUM;i++)
    blkdev.let_to_drv[i]=&blkdev.drvs[i];
  #exe {
    if (kernel_cfg->opts[CFG_MOUNT_IDE_AUTO])
      StreamPrint("MountIDEAuto;");
    StreamPrint("#exe {Option(OPTf_WARN_PAREN,OFF);}");
    StreamDoc(kernel_cfg->add_dev);
    StreamPrint("#exe {Option(OPTf_WARN_PAREN,ON);}");
  };
//Safe mode (3) mounts only the disk it was loaded from, and USB sticks. All, if that one isn't found.
  if (BootOnSata || BootOnNVMe)
    AtaMoveOff;
  if (BootOnSata) {
    ahci_let0='C'; //We were loaded from a SATA disk: it is C, the stick comes after
    AhciMountAll;
  }
  if (BootOnNVMe)
    NVKMountAll; //We were loaded from the NVMe: it is C, the stick comes after
  StartTxt("its own disk. Next: USB");
  UsbMountAll; //Otherwise the stick we booted from takes C and D
  if (sys_boot_blk!=3 && !BootOnNVMe)
    NVKMountAll;
  if (sys_boot_blk!=3) {
    //An untagged internal image may still need C after a data stick moved to L.
    if (blkdev.drvs['C'-'A'].dv_signature!=DRV_SIGNATURE_VAL) ahci_let0='C';
    AhciMountAll;
  } else if (!BootDrvThere) {
    //The kernel has no mark of the disk it is on (an image that no installer put there), or the marked
    //disk isn't found. Without a drive there is no way back at all, so look on every kind of disk.
    "Safe mode: the start-up disk isn't where it should be. Looking on all disks.\n";
    if (blkdev.drvs['C'-'A'].dv_signature!=DRV_SIGNATURE_VAL) ahci_let0='C';
    AhciMountAll;
    if (!BootDrvThere && !BootOnNVMe)
      NVKMountAll;
  }
  if (!BootDrvThere && !boot_lost)
    MountIDEAuto;	//An old controller, or a virtual machine's IDE. Its first disk becomes C
  if (!BootDrvThere && boot_lost) {//Last, so that it can be read
    BootReveal; //The start-up picture would cover it
    "\n\nCalicOS can't read the partition it was started from, so it stops here.\n"
	  "Nothing was written to another one. Look at the disk and its cable, then start again.\n";
    SysHlt;
  }
}

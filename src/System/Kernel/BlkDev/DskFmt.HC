Bool DrvTypeSet(U8 drv_let,I64 type=FSt_REDSEA)
{//Very dangerous
  I64 i,j,ext_base,offset,cur_type;
  CMasterBoot mbr;
  CBlkDev *bd;
  CDrv *dv=Let2Drv(drv_let);
  drv_let=Let2Let(drv_let);
  bd=Let2BlkDev(drv_let);
  switch (bd->type) {
    case BDT_NVME: return type==FSt_FAT32;
    case BDT_ATA:
      offset=0;
      ext_base=INVALID_CLUS;
      while (TRUE) {
	ATAReadBlks(bd,&mbr,offset,1);
	j=-1;
	for (i=0;i<4;i++) {
	  cur_type=mbr.p[i].type;
	  if (cur_type) {
	    if (cur_type==5 || cur_type==15)
	      j=i;
	    else {
	      if (offset+mbr.p[i].offset==dv->drv_offset &&
                  mbr.p[i].size==dv->size && mbr.signature==0xAA55) {
		switch (type) {
		  case FSt_FAT12:
                    mbr.p[i].type=MBR_PT_FAT12;
                    break;
                  case FSt_FAT16:
                    mbr.p[i].type=MBR_PT_FAT16c;
                    if (dv->size<65536) mbr.p[i].type=MBR_PT_FAT16a;
                    break;
                  case FSt_REDSEA:
		    mbr.p[i].type=MBR_PT_REDSEA;
		    break;
		  case FSt_FAT32:
		    mbr.p[i].type=MBR_PT_FAT32a;
		    break;
		  default:
		    throw('Drv');
		}
		if (type!=FSt_FAT12 && type!=FSt_FAT16) mbr.p[i].active=0x80;
		ATAWriteBlks(bd,&mbr,offset,1);
		return TRUE;
	      }
	    }
	  }
	}
	if (j<0)
	  break;
	if (!mbr.p[j].offset)
	  break;
	if (ext_base==INVALID_CLUS) {
	  offset=mbr.p[j].offset;
	  ext_base=offset;
	} else
	  offset=mbr.p[j].offset+ext_base;
      }
      break;
  }
  return FALSE;
}

Bool FATSmallType(CDrv *dv,I64 bits)
{//No partition table on a superfloppy. Match both bounds before editing an MBR.
  CMasterBoot mbr;
  CBlkDev *bd=dv->bd;
  Bool (*xfer)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  I64 i,pt=MBR_PT_FAT12;
  if (bd->flags&BDF_READ_ONLY && !(bd->flags&BDF_READ_ONLY_OVERRIDE))
    return FALSE;
  if (!dv->drv_offset) return TRUE;
  if (bits==16) {
    pt=MBR_PT_FAT16c;
    if (dv->size<65536) pt=MBR_PT_FAT16a;
  }
  if (bd->type==BDT_ATA)
    return DrvTypeSet(dv->drv_let,bits);
  xfer=bd->RAM_dsk;
  if (!xfer || !(*xfer)(&mbr,0,1,FALSE) || mbr.signature!=0xAA55) return FALSE;
  for (i=0;i<4;i++)
    if (mbr.p[i].offset==dv->drv_offset && mbr.p[i].size==dv->size &&
        mbr.p[i].type && mbr.p[i].type!=0xEE) {
      if (mbr.p[i].type==pt) return TRUE;
      mbr.p[i].type=pt;
      return (*xfer)(&mbr,0,1,TRUE);
    }
  return FALSE;
}

U0 FATSmallFmt(CDrv *dv,I64 bits,Bool quick)
{
  CFAT32Boot br;
  U8 *b=&br,fat[BLK_SIZE];
  I64 s=1,f=9,n=dv->size,clear,clusters;
  Bool unlock;
  if (n<1 || n>0xFFFFFFFF || bits==12 && n!=2880) {
    PrintErr("FAT12 needs 2880 sectors. Check drive size.\n");
    return;
  }
  MemSet(&br,0,BLK_SIZE);
  MemSet(fat,0,BLK_SIZE);
  b[0]=0xEB; b[1]=0x3C; b[2]=0x90;
  MemCpy(b+3,"MSDOS5.0",8);
  br.bytes_per_sect=BLK_SIZE;
  br.reserved_sects=1;
  br.copies_of_fat=2;
  br.hidden_sects=dv->drv_offset;
  if (n<65536)
    br.old_sects_in_drv=n;
  else
    br.sects=n;
  br.signature=0xAA55;
  b[38]=0x29;
  b[39](U32)=RandU32;
  MemCpy(b+43,"NO NAME    ",11);
  if (bits==12) {
    br.media_desc=0xF0;
    br.max_root_dir_entries=224;
    br.sects_per_track=18;
    br.num_heads=2;
    MemCpy(b+54,"FAT12   ",8);
  } else {
    br.media_desc=0xF8;
    br.max_root_dir_entries=512;
    br.sects_per_track=63;
    br.num_heads=255;
    b[36]=0x80;
    MemCpy(b+54,"FAT16   ",8);
    fat[3]=0xFF;
    //One reserved sector, 32 root sectors, 256 entries per FAT sector.
    while (s<=64) {
      f=(n-33+2*s+256*s+1)/(256*s+2);
      clusters=(n-33-2*f)/s;
      if (clusters<0xFFEE) break;
      s*=2;
    }
  }
  br.sects_per_clus=s;
  br.old_sects_per_fat=f;
  if (s>64 || FATBits(&br,n)!=bits) {
    PrintErr("Volume size unsuitable for FAT%d\n",bits);
    return;
  }
  fat[0]=br.media_desc;
  fat[1]=fat[2]=0xFF;
  clear=n;
  if (quick) clear=1+2*f+br.max_root_dir_entries/16;
  try {
    unlock=DrvLock(dv);
    if (FATSmallType(dv,bits)) {
      BlkWriteZero(dv,dv->drv_offset,clear);
      BlkWrite(dv,fat,dv->drv_offset+1,1);
      BlkWrite(dv,fat,dv->drv_offset+1+f,1);
      BlkWrite(dv,&br,dv->drv_offset,1);
      FAT32Init(dv);
    } else
      PrintErr("Cannot match FAT partition to drive\n");
    if (unlock) DrvUnlock(dv);
  } catch
    if (unlock) DrvUnlock(dv);
}

U0 Fmt(I64 drv_let,Bool quick=TRUE,Bool confirm=TRUE,I64 type=FSt_FAT32)
{//Format hard drive or RAM drive.
//$BK,1$Warning:$BK,0$ Destroys all prev info.
  //quick=FALSE means fill entire drive with zeros.
  //Choose FSt_FAT12, FSt_FAT16, $LK,"FSt_FAT32",A="MN:FSt_FAT32"$ or $LK,"FSt_REDSEA",A="MN:FSt_REDSEA"$.
  //You don't format a CD/DVD with this.
  CDrv *dv=Let2Drv(drv_let);
  Bool old_silent=IsSilent;
  I64 id=DrvId(drv_let);
  if (dv && DrvReadOnlyFS(dv)) return;
  if (confirm && !AreYouSure)
    return;
  if (id!=DrvId(drv_let)) {//The stick was swapped while the question stood there
    PrintErr("Another disk has this drive letter now. Nothing was formatted.\n");
    return;
  }
  if (!dv)  {
    PrintErr("Invalid Drive\n");
    return;
  }
  switch (type) {
    case FSt_FAT12:
    case FSt_FAT16:
      if (dv->bd->type!=BDT_ATA && dv->bd->type!=BDT_NVME) {
        PrintErr("FAT formatting needs a disk volume\n");
        return;
      }
      FATSmallFmt(dv,type,quick);
      DskCacheInvalidate(dv);
      Drv(drv_let);
      break;
    case FSt_FAT32:
      if (dv->bd->type==BDT_ATA || dv->bd->type==BDT_NVME) {
	Silent;
	Drv(drv_let);
	Silent(old_silent);
	FAT32Fmt(drv_let,quick);
	DskCacheInvalidate(Let2Drv(drv_let));
	Drv(drv_let);
	break;
      }
      "Using RedSea File System.\n";
    case FSt_REDSEA:
      Silent;
      Drv(drv_let);
      Silent(old_silent);
      RedSeaFmt(drv_let,quick);
      DskCacheInvalidate(Let2Drv(drv_let));
      Drv(drv_let);
      break;
    default:
      PrintErr("File System Not Supported\n");
  }
}

Bool DrvLock(CDrv *dv)
{//Make this task have exclusive access to drv & BlkDev.
  CBlkDev *bd,*ctrl;
  Bool acquired;
  DrvChk(dv);
  bd=dv->bd;
  acquired=BlkDevLock(bd);
  if (!Bt(&dv->locked_flags,DVlf_LOCKED) || dv->owning_task!=Fs) {
    while (LBts(&dv->locked_flags,DVlf_LOCKED))
      Yield;
    if (dv->dv_signature!=DRV_SIGNATURE_VAL || dv->bd!=bd) {//Unplugged while we waited
      LBtr(&dv->locked_flags,DVlf_LOCKED);
      if (acquired) BlkDevUnlock(bd);
      throw('Drv');
    }
//Count only distinct drives. A direct outer BlkDevLock keeps its own release.
    ctrl=bd;
    while (ctrl->lock_fwding) ctrl=ctrl->lock_fwding;
    if (acquired || ctrl->drv_locks) ctrl->drv_locks++;
    dv->owning_task=Fs;
    return TRUE;
  } else
    return FALSE;
}

Bool DrvUnlock(CDrv *dv,Bool rst=FALSE)
{//Release exclusive lock on access to drv & BlkDev. No exception if it is gone, see BlkDevUnlock.
  CBlkDev *ctrl;
  if (!DrvChk(dv,FALSE))
    return FALSE;
  if (Bt(&dv->locked_flags,DVlf_LOCKED) && dv->owning_task==Fs) {
    ctrl=dv->bd;
    while (ctrl->lock_fwding) ctrl=ctrl->lock_fwding;
    dv->owning_task=NULL;
    LBtr(&dv->locked_flags,DVlf_LOCKED);
    if (ctrl->owning_task==Fs && ctrl->drv_locks && !--ctrl->drv_locks)
      BlkDevUnlock(ctrl,rst);
    Yield; //Prevent deadlock
    return TRUE;
  } else
    return FALSE;
}

U0 DrvsRelease()
{//When task dies, release all owned drvs.
  I64 i;
  CDrv *dv;
  for (i=0;i<DRVS_NUM;i++) {
    dv=&blkdev.drvs[i];
    if (dv->owning_task==Fs && dv->dv_signature==DRV_SIGNATURE_VAL)
      DrvUnlock(dv,TRUE);
  }
}

I64 drv_ids[DRVS_NUM],drv_id_last=0;

public I64 DrvId(U8 drv_let=0)
{//A number for what is behind a drive letter now, 0 if nothing. When a stick is swapped the
//letter stays and this changes: compare it before and after asking somebody a question.
  I64 i;
  CDrv *dv=Let2Drv(drv_let,FALSE);
  if (dv)
    for (i=0;i<DRVS_NUM;i++)
      if (dv==&blkdev.drvs[i])
	return drv_ids[i];
  return 0;
}

CDrv *DrvMakeFreeSlot(U8 drv_let)
{//Make a slot free for a new drv, like during $LK,"Mount",A="MN:Mount"$().
//!!! drv_let is not a $LK,"remapped",A="MN:DrvMap"$ drv.
  I64 i=Let2Let(drv_let)-'A';
  CDrv *res;
  if (!(0<=i<DRVS_NUM))
    throw('Drv');
  res=&blkdev.drvs[i];
  MemSet(res,0,sizeof(CDrv));
  res->drv_let='A'+i;
  drv_ids[i]=++drv_id_last;
  return res;
}

U8 DrvNextFreeLet(U8 first_drv_let='C')
{//Locate free slot for new drv, like during $LK,"Mount",A="MN:Mount"$().
//!!! first_drv_let is not a $LK,"remapped",A="MN:DrvMap"$ drv.
  I64 i=Let2Let(first_drv_let)-'A',type=Let2BlkDevType(first_drv_let);
  if (!(0<=i<DRVS_NUM))
    throw('Drv');
  do
    if (blkdev.drvs[i].dv_signature!=DRV_SIGNATURE_VAL) {
      if (Let2BlkDevType(i+'A')!=type)
	throw('Drv');
      else
	return i+'A';
    }
  while (++i<DRVS_NUM);
  throw('Drv');
  return 0; //Never gets here.
}

U0 DrvDel(CDrv *dv)
{//Delete drv
  if ((dv->fs_type&FSG_TYPE_MASK)==FSt_REDSEA && dv->next_free)
    RedSeaFreeFreeLst(dv);
  Free(dv->cur_fat_blk);
  Free(dv->fis);
  MemSet(dv,0,sizeof(CDrv));
}

U0 DrvBlkDevDel(CBlkDev *bd)
{//Delete drv's of BlkDev
  I64 i;
  CDrv *dv;
  for (i=0;i<DRVS_NUM;i++) {
    dv=&blkdev.drvs[i];
    if (dv->bd==bd)
      DrvDel(dv);
  }
}

U0 DrvFATBlkAlloc(CDrv *dv)
{
  DrvChk(dv);
  Free(dv->cur_fat_blk);
  dv->cur_fat_blk=AMAlloc(BLK_SIZE);
  dv->cur_fat_blk_num=0;
  dv->fat_blk_dirty=0;
  BlkRead(dv,dv->cur_fat_blk,dv->fat1,1);
}

U0 DrvFATBlkClean(CDrv *dv,I64 fat_sel=3)
{//Write the block of the table that is in memory. Like all BlkWriteLater wrote it is only safe after
//DrvFlush, or the next BlkWrite. Where two blocks need an order, the caller puts a DrvFlush between.
//If the disk refuses, it is closed for writing, as after a failed flush, and the block is forgotten: it
//would stand in the way of every later read, and those must go on.
  CBlkDev *bd=dv->bd;
  if ((dv->fs_type==FSt_FAT32 || dv->fs_type==FSt_REDSEA) &&
       Bt(&dv->fat_blk_dirty,0)) {
    try {
      if (dv->fat1==dv->fat2) {
	BlkWriteLater(dv,dv->cur_fat_blk,dv->fat1+dv->cur_fat_blk_num,1);
	LBtr(&dv->fat_blk_dirty,0);
      } else {
	if (fat_sel==3 || !fat_sel)
	  BlkWriteLater(dv,dv->cur_fat_blk,dv->fat1+dv->cur_fat_blk_num,1);
	if (fat_sel==3 || fat_sel==1) {
	  BlkWriteLater(dv,dv->cur_fat_blk,dv->fat2+dv->cur_fat_blk_num,1);
	  LBtr(&dv->fat_blk_dirty,0);
	}
      }
    } catch
      if (Fs->except_ch=='NvIO' || Fs->except_ch=='BlkDev') {
	if (!(bd->flags&BDF_FLUSH_FAILED)) {
	  bd->flags|=BDF_FLUSH_FAILED;
	  LogPut(LP_FILES,LL_ERROR,"Drive %C: its table of files couldn't be written. Nothing more is written to this disk",Drv2Let(dv));
	}
	LBtr(&dv->fat_blk_dirty,0);
	dv->cur_fat_blk_num=-1;
      }
  }
}

U0 DrvFATBlkSet(CDrv *dv,I64 c,I64 fat_sel=3)
{
  I64 fat_blk_num;
  if (c==INVALID_CLUS)
    throw('Drv');
  switch (dv->fs_type) {
    case FSt_FAT32:
      fat_blk_num=(c*dv->fat_bits)>>(BLK_SIZE_BITS+3);
      break;
    case FSt_REDSEA:
      fat_blk_num=(c-dv->data_area)>>(BLK_SIZE_BITS+3);
      break;
    default:
      throw('Drv');
  }
  if (fat_blk_num!=dv->cur_fat_blk_num) {
    try
      DrvFATBlkClean(dv,fat_sel);
    catch	//The disk is closed for writing now: a program that writes hears that at its next write, one that reads goes on
      if (dv->bd->flags&BDF_FLUSH_FAILED && !Bt(&dv->fat_blk_dirty,0)) Fs->catch_except=TRUE;
    //No block's number until the read worked. If it throws, the old block must not pass for the
    //new one: the next file would get clusters that are in use.
    dv->cur_fat_blk_num=-1;
    if (fat_sel==3 || !fat_sel)
      BlkRead(dv,dv->cur_fat_blk,dv->fat1+fat_blk_num,1);
    else
      BlkRead(dv,dv->cur_fat_blk,dv->fat2+fat_blk_num,1);
    dv->cur_fat_blk_num=fat_blk_num;
  }
}

CDrv *DrvChk(CDrv *dv,Bool except=TRUE)
{//Check for valid drv. Throw exception.
  if (!dv || dv->dv_signature!=DRV_SIGNATURE_VAL) {
    if (except)
      throw('Drv');
    else
      return NULL;
  } else
    return dv;
}

U8 Drv2Let(CDrv *dv=NULL)
{//Drv ptr to Drv letter.
  if (!dv)
    dv=Fs->cur_dv;
  DrvChk(dv);
  return dv->drv_let;
}

U8 Let2Let(U8 drv_let=0)
{//Drv letter to Drv letter.
  if (!drv_let)
    drv_let=Drv2Let(Fs->cur_dv);
  else if (drv_let==':')
    drv_let=blkdev.boot_drv_let;
  else if (drv_let=='~')
    drv_let=*blkdev.home_dir;
  return ToUpper(drv_let);
}

I64 Let2BlkDevType(U8 drv_let)
{//Drv letter to BlkDev Type. drv_let=0 not allowed. See $LK,"BDT_NULL",A="MN:BDT_NULL"$.
  drv_let=Let2Let(drv_let);
  if ('A'<=drv_let<='B')
    return BDT_RAM;
  if ('C'<=drv_let<='L')
    return BDT_ATA;
  if ('M'<=drv_let<='P')
    return BDT_ISO_FILE_READ;
  if ('Q'<=drv_let<='S')
    return BDT_ISO_FILE_WRITE;
  if ('T'<=drv_let<='Z')
    return BDT_ATAPI;
  return BDT_NULL;
}

CDrv *Let2Drv(U8 drv_let=0,Bool except=TRUE)
{//Drv letter to Drv ptr.
  CDrv *dv;
  if (!drv_let)
    dv=Fs->cur_dv;
  else {
    drv_let=Let2Let(drv_let);
    if (!('A'<=drv_let<='Z')) {
      if (except)
	throw('Drv');
      else
	return NULL;
    }
    dv=blkdev.let_to_drv[drv_let-'A'];
  }
  return DrvChk(dv,except);
}

Bool DrvReadOnlyFS(CDrv *dv)
{
  return (dv->fs_type==FSt_FAT32 && dv->fat_no_mirror) || dv->ext_blocks || dv->hfs_blocks ||
	(dv->fs_type&FSG_TYPE_MASK)==FSt_EXFAT;
}

CBlkDev *DrvIsWritable(U8 drv_let=0,Bool except=FALSE)
{//Is drive writable?
  CBlkDev *bd;
  if (!(bd=Let2BlkDev(drv_let,except)) || bd->flags & (BDF_READ_ONLY|BDF_FLUSH_FAILED) ||
        DrvReadOnlyFS(Let2Drv(drv_let))) {
    if (except)
      throw('Drv');
    else
      return NULL;
  } else
    return bd;
}

U0 DskCacheInvalidate(CDrv *dv)
{//Needed for removable media. Called by $LK,"DskChg",A="MN:DskChg"$().
  Bool unlock;
  CBlkDev *bd=dv->bd;
  DrvChk(dv);
  try {
    unlock=DrvLock(dv);
    BlkDevInit(bd);
    if (bd->flags & BDF_READ_CACHE)
      DskCacheInvalidate2(dv);
    if (bd->type==BDT_ATAPI && !(bd->flags & BDF_READ_ONLY_OVERRIDE))
      ISOInit(dv,(32767/bd->blk_size+1)*bd->blk_size>>BLK_SIZE_BITS);
    if (unlock)
      DrvUnlock(dv);
  } catch
    if (unlock)
      DrvUnlock(dv);
}

U0 DskChg(U8 drv_let=0)
{//Change disk. (Needed for removable media.)
  CDrv *dv=Let2Drv(drv_let);
  CBlkDev *bd=dv->bd;
  if (!(bd->flags&BDF_INITIALIZED))
    BlkDevInit(bd);
  else if (bd->flags&BDF_REMOVABLE) {
    if (bd->type==BDT_ATAPI)
      ATAInit(bd); //TODO: This is a kludge for QEMU?
    DskCacheInvalidate(dv);
  }
  Drv(drv_let);
  RedSeaFreeFreeLst(dv);
}

Bool DrvMap(U8 drv_let,CDrv *dv)
{//Make drive letter map to another.
  drv_let=Let2Let(drv_let);
  if ('A'<=drv_let<='Z') {
    blkdev.let_to_drv[drv_let-'A']=dv;
    dv->drv_let=drv_let;
    return TRUE;
  } else
    return FALSE;
}

U0 CurDirSet(U8 *path)
{//If allocation throws, a directory context still needs the old pointer to be valid.
  U8 *copy=StrNew(path);
  Free(Fs->cur_dir);
  Fs->cur_dir=copy;
}

Bool Drv(U8 drv_let)
{//Change drive.  You can set drive with $LK,"Cd",A="MN:Cd"$() as well.
  CDrv *dv=Let2Drv(drv_let);
  CBlkDev *bd;
  bd=BlkDevChk(dv->bd);
  if (Bt(&dv->fs_type,FStf_DISABLE)) return FALSE;
  if (dv!=Fs->cur_dv) {
    if (bd->flags & BDF_REMOVABLE && !(bd->flags & BDF_INITIALIZED))
      DskChg(Drv2Let(dv));
    if (bd->type==BDT_RAM ||
	bd->type==BDT_ISO_FILE_READ || bd->type==BDT_ISO_FILE_WRITE)
      BlkDevInit(bd);
  }
  Fs->cur_dv=dv;
  CurDirSet("/");
  switch (dv->fs_type) {
    case FSt_REDSEA:
    case FSt_ISO9660:
    case FSt_EXT:
    case FSt_HFS:
    case FSt_EXFAT:
    case FSt_FAT32:
      return TRUE;
    default:
      PrintErr("File System Not Supported\n");
      return FALSE;
  }
}

U8 *DrvSerialNum(U8 drv_let=0)
{//20 bytes max.
  CBlkDev *bd=Let2BlkDev(drv_let);
  U16 *st,*res=NULL;
  I64 i;
  if (bd->dev_id_record) {
    st=CAlloc(20+1);
    for (i=0;i<10;i++)
      st[i]=EndianU16(bd->dev_id_record[10+i]);
    res=MStrUtil(st,SUF_REM_LEADING|SUF_REM_TRAILING);
    Free(st);
  }
  return res;
}

U8 *DrvModelNum(U8 drv_let=0)
{//40 bytes max.
  CBlkDev *bd=Let2BlkDev(drv_let);
  U16 *st,*res=NULL;
  I64 i;
  if (bd->dev_id_record) {
    st=CAlloc(40+1);
    for (i=0;i<20;i++)
      st[i]=EndianU16(bd->dev_id_record[27+i]);
    res=MStrUtil(st,SUF_REM_LEADING|SUF_REM_TRAILING);
    Free(st);
  }
  return res;
}

U8 blkdev_text_attr[BDT_TYPES_NUM+1]={BLACK,LTCYAN,WHITE,LTGREEN,LTRED,LTBLUE,LTCYAN};
U8 drv_text_attr[3]={BLACK,BLUE,RED};

U8 DrvTextAttrGet(U8 drv_let=0)
{//Get color of drive.
  drv_let=Let2Let(drv_let);
  if ('A'<=drv_let<='Z')
    return blkdev_text_attr[Let2BlkDevType(drv_let)]<<4|
	  drv_text_attr[drv_let%sizeof(drv_text_attr)];
  else
    return BLACK<<4|WHITE;
}

U0 DrvRep()
{//Drive report.
  CDrv *dv;
  CBlkDev *bd;
  I64 ch,i,drv_let,attr;
  U8 *st;
  "\nDefined Drives:\n";
  for (i=0,dv=blkdev.drvs;i<DRVS_NUM;i++,dv++) {
    if (dv->dv_signature==DRV_SIGNATURE_VAL) {
      bd=dv->bd;
      drv_let=Drv2Let(dv);
      if (Bt(&dv->fs_type,FStf_DISABLE))
	ch='-';
      else if (drv_let==blkdev.boot_drv_let)
	ch=':';
      else
	ch='+';
      attr=DrvTextAttrGet(drv_let);
      "$$FG,%d$$$$BG,%d$$%C ",attr&15,attr>>4,drv_let;
      if ((dv->fs_type&FSG_TYPE_MASK)==FSt_FAT32 && dv->fat_bits)
        "FAT%-5d ",dv->fat_bits;
      else if ((dv->fs_type&FSG_TYPE_MASK)==FSt_ISO9660 && dv->iso_mode==3)
        "UDF      ";
      else
        "%-8Z ",dv->fs_type&FSG_TYPE_MASK,"ST_DRV_TYPES";
      "%-10Z %04X %04X %02X\n",bd->type,"ST_BLKDEV_TYPES",
            bd->base0,bd->base1,bd->unit;
      if (st=DrvModelNum(drv_let)) {
	"   Model# :%Q\n",st;
	Free(st);
      }
      if (st=DrvSerialNum(drv_let)) {
	"   Serial#:%Q\n",st;
	Free(st);
      }
      if (bd->type==BDT_ISO_FILE_READ || bd->type==BDT_ISO_FILE_WRITE)
	"   File=\"%Q\"\n",bd->file_dsk_name;
      "   %016X-%016X\n$$FG$$$$BG$$",dv->drv_offset,dv->drv_offset+dv->size-1;
    }
  }
  "Home Dir:\"%Q\"\n",blkdev.home_dir;
}

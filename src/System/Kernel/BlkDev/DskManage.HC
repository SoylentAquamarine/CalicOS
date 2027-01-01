//Raw inspection never initializes a drive (RAM initialization may format it).
public I64 DiskBlocks(CBlkDev *bd)
{//An unopened ATAPI slot has a placeholder max_blk.
  I64 last,bytes;
  if (bd->flags&BDF_EJECTED) return 0;
  if (bd->type!=BDT_ATAPI) return bd->max_blk+1;
  last=ATAPIReadCapacity(bd,&bytes);
  if (bytes!=DVD_BLK_SIZE || last<=0) return 0;
  return (last+1)*4;
}

public Bool DiskRead(CBlkDev *bd,U8 *buf,I64 blk,I64 cnt=1)
{
  Bool (*read_cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  U8 dvd[DVD_BLK_SIZE];
  CDrv *back;
  Bool ok=FALSE,unlock=FALSE;
  if (!BlkDevChk(bd,FALSE) || bd->flags&BDF_EJECTED || blk<0 || cnt<1 || cnt>32 ||
        blk>bd->max_blk || cnt-1>bd->max_blk-blk)
    return FALSE;
  try {
    unlock=BlkDevLock(bd);
    switch (bd->type) {
      case BDT_NVME:
        read_cb=bd->RAM_dsk;
        if (read_cb)
          ok=(*read_cb)(buf,blk,cnt,FALSE);
        break;
      case BDT_RAM:
        if (bd->RAM_dsk) {
          MemCpy(buf,bd->RAM_dsk+blk*512,cnt*512);
          ok=TRUE;
        }
        break;
      case BDT_ATA:
        if (bd->blk_size==512) {
          ATAReadBlks(bd,buf,blk,cnt);
          ok=TRUE;
        }
        break;
      case BDT_ATAPI:
        if (bd->blk_size==DVD_BLK_SIZE && cnt==1 &&
              ATAPIReadBlks2(bd,DskNow+8,dvd,blk/4,1,TRUE)) {
          MemCpy(buf,dvd+(blk%4)*512,512);
          ok=TRUE;
        }
        break;
      case BDT_ISO_FILE_READ:
      case BDT_ISO_FILE_WRITE:
        if (bd->file_dsk && bd->file_dsk->flags&FF_CONTIGUOUS &&
              !(bd->file_dsk->dv->fs_type==FSt_ISO9660 && bd->file_dsk->dv->iso_mode==3)) {
          back=bd->file_dsk->dv;
          ok=DiskRead(back->bd,buf,Clus2Blk(back,bd->file_dsk->de.clus)+blk,cnt);
        }
        break;
    }
  } catch {
    Fs->catch_except=TRUE;
    ok=FALSE;
  }
  if (unlock) BlkDevUnlock(bd);
  return ok;
}

public U8 *DiskBus(CBlkDev *bd,U8 *model)
{//Caller supplies 41 bytes.
  I64 i;
  MemSet(model,0,41);
  if (bd->dev_id_record)
    for (i=0;i<40;i++)
      model[i]=bd->dev_id_record(U8 *)[54+(i^1)];
  switch (bd->type) {
    case BDT_ATA: return "IDE";
    case BDT_ATAPI: return "ATAPI";
    case BDT_RAM: return "RAM";
    case BDT_NVME:
      if (bd->RAM_dsk==&UsbXfer) {
        if (usb_stor) StrCpy(model,usb_stor->model);
        return "USB";
      }
      if (bd->RAM_dsk==&NVKXfer) {
        StrCpy(model,nvk_model);
        return "NVMe";
      }
      if (bd->unit<AHCI_MAX)
        StrCpy(model,ahci_disk[bd->unit].model);
      return "SATA/AHCI";
  }
  return "ISO file";
}

public U8 DiskAttach(CBlkDev *bd,I64 num,I64 start,I64 size,I64 type)
{//Only for a validated volume on a registered physical disk.
  CDrv *dv;
  I64 i;
  U8 l=NVKNextLet('C');
  for (i=0;i<DRVS_NUM;i++) {
    dv=&blkdev.drvs[i];
    if (dv->dv_signature==DRV_SIGNATURE_VAL && dv->bd==bd &&
          start<dv->drv_offset+dv->size && dv->drv_offset<start+size &&
          ((dv->fs_type&FSG_TYPE_MASK)==FSt_REDSEA ||
           (dv->fs_type&FSG_TYPE_MASK)==FSt_FAT32 ||
           (dv->fs_type&FSG_TYPE_MASK)==FSt_EXT ||
           (dv->fs_type&FSG_TYPE_MASK)==FSt_HFS ||
           (dv->fs_type&FSG_TYPE_MASK)==FSt_EXFAT))
      return 0;
  }
  if (!l || !BlkDevChk(bd,FALSE) || bd->flags&BDF_EJECTED || start<0 || size<1 ||
        size-1>bd->max_blk-start || (bd->type!=BDT_NVME && bd->type!=BDT_ATA) ||
        (type!=FSt_REDSEA && type!=FSt_FAT32 && type!=FSt_EXT && type!=FSt_HFS &&
         type!=FSt_EXFAT))
    return 0;
  dv=DrvMakeFreeSlot(l);
  dv->bd=bd;
  dv->drv_offset=start;
  dv->size=size;
  dv->prt_num=num;
  dv->dv_signature=DRV_SIGNATURE_VAL;
  if (!bd->first_drv_let || !Let2Drv(bd->first_drv_let,FALSE) ||
        Let2Drv(bd->first_drv_let)->bd!=bd)
    bd->first_drv_let=l;
  if (bd->type==BDT_NVME && bd->RAM_dsk==&UsbXfer) usb_let=bd->first_drv_let;
  try {
    if (type==FSt_REDSEA)
      RedSeaInit(dv);
    else if (type==FSt_HFS) {
      if (!HfsInit(dv)) throw('Drv');
    } else if (type==FSt_EXFAT) {
      if (!ExFatInit(dv)) throw('Drv');
    } else if (type==FSt_EXT) {
      if (!ExtInit(dv)) throw('Drv');
    } else {
      FAT32Init(dv);
      if (dv->fs_type!=FSt_FAT32) throw('Drv');
    }
  } catch {
    Fs->catch_except=TRUE;
    DskCacheInvalidate2(dv);
    DrvDel(dv);
    l=0;
  }
  return l;
}

Bool DiskAhci(CBlkDev *bd)
{//SCSI also uses BDT_NVME. Only flush the unit its callback addresses.
  if (bd->unit>=ahci_cnt) return FALSE;
  switch (bd->unit) {
    case 0: return bd->RAM_dsk==&AhciXfer0;
    case 1: return bd->RAM_dsk==&AhciXfer1;
    case 2: return bd->RAM_dsk==&AhciXfer2;
    case 3: return bd->RAM_dsk==&AhciXfer3;
  }
  return FALSE;
}

public U8 disk_why[80]="";	//Why DiskOffline said no, for people

Bool DiskSync2(CBlkDev *bd,Bool eject)
{
  U8 cmd[16];
  Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  Bool ok=FALSE;
  switch (bd->type) {
    case BDT_NVME:
      if (bd->RAM_dsk==&UsbXfer) {
        UsbLock;
        try {
          if (usb_stor && !usb_stor->dead) ok=UsbFlush(usb_stor);
          MemSet(cmd,0,16);
          if (ok && eject) {
            cmd[0]=0x1B; //START STOP UNIT, LoEj. All is written, so a stick that says no may come out too
            cmd[4]=2;
            if (!UsbScsi(usb_stor,cmd,6,0,FALSE)) UsbLog("USB disk: it doesn't know eject\n");
          }
        } catch
          UsbUnlock;	//Or no USB disk could be used any more
        UsbUnlock;
        return ok;
      }
      if (bd->RAM_dsk==&NVKXfer)
        return NVKFlush;
      if (!DiskAhci(bd)) {//SCSI, virtio, SD cards: their drivers say that they flush with TRUE
        if (!(bd->flags&BDF_LATER)) return FALSE;
        cb=bd->RAM_dsk;
        return (*cb)(NULL,0,0,TRUE);
      }
      if (ahci_disk[bd->unit].optical) return TRUE;
      return AhciFlush(&ahci_disk[bd->unit]);
    case BDT_ATA:
      try {
        ATAFlush(bd);
        ok=TRUE;
      } catch
        if (Fs->except_ch=='BlkDev') Fs->catch_except=TRUE;
      return ok;
    case BDT_ISO_FILE_READ:
    case BDT_ISO_FILE_WRITE:
      DrvFlush(bd->file_dsk->dv);
      break;
    case BDT_ATAPI:
      if (!(bd->flags&BDF_READ_ONLY) && !ATAPISync(bd)) return FALSE;
      if (eject) {
        OutU8(bd->base0+ATAR0_SEL,0xE0|bd->unit<<4);
        ATACmd(bd,ATA_PACKET);
        return ATAPIWritePktWord(bd,DskNow+10,0x1B00,0,0x200,0,0,0) &&
              ATAWaitNotBUSY(bd,DskNow+10) && !(InU8(bd->base0+ATAR0_STAT)&ATAS_ERR);
      }
      break;
  }
  return TRUE;
}

Bool DiskSync(CBlkDev *bd,Bool eject)
{//The disk puts down for good all it was given. Caller has the BlkDev lock. If it failed at that once,
//a later try that works proves nothing: see DrvFlush.
  Bool ok=FALSE;
  if (bd->flags&BDF_FLUSH_FAILED) return FALSE;
  try
    ok=DiskSync2(bd,eject);
  catch
    if (Fs->except_ch!='Break') bd->flags|=BDF_FLUSH_FAILED;
  if (ok) bd->flags&=~BDF_UNFLUSHED;
  else if (bd->type==BDT_ATA || bd->type==BDT_NVME && bd->flags&BDF_LATER)
    bd->flags|=BDF_FLUSH_FAILED;	//Not for a disc that stays in, or a driver that has no flush
  return ok;
}

Bool BlkDevWrite(CBlkDev *bd,U8 *buf,I64 blk,I64 cnt)
{//Blocks of the whole disk, past the partitions' bounds: a partition table, a start program. What was written
//before is on the disk first, and these when it returns TRUE. A disk that fails at it is closed for writing,
//as in DrvFlush.
  Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  Bool ok=FALSE,unlock=BlkDevLock(bd);
  try {
    if (!(bd->flags&BDF_READ_ONLY && !(bd->flags&BDF_READ_ONLY_OVERRIDE)) && !(bd->flags&BDF_FLUSH_FAILED) &&
	  (!(bd->flags&BDF_UNFLUSHED) || DiskSync(bd,FALSE))) {
      if (bd->type==BDT_ATA) {
	bd->flags|=BDF_UNFLUSHED;
	ATAWriteBlks(bd,buf,blk,cnt);
	ok=DiskSync(bd,FALSE);
      } else if (bd->type==BDT_NVME && (cb=bd->RAM_dsk)) {
	if (bd->flags&BDF_LATER) {
	  bd->flags|=BDF_UNFLUSHED;
	  if ((*cb)(buf,blk,cnt,2)) ok=DiskSync(bd,FALSE);
	} else
	  ok=(*cb)(buf,blk,cnt,TRUE);
      }
    }
  } catch
    if (unlock) BlkDevUnlock(bd);
  if (unlock) BlkDevUnlock(bd);
  return ok;
}

public Bool DiskOffline(U8 l,Bool eject=FALSE)
{//Keep letters reserved for Mount. Eject applies to every sibling.
  CDrv *dv=Let2Drv(l,FALSE),*d;
  CBlkDev *bd;
  I64 i;
  Bool ok=FALSE;
  StrCpy(disk_why,"It isn't there any more");
  if (!dv) return FALSE;
  bd=dv->bd;
  if (bd->flags&BDF_EJECTED) return FALSE;
  StrCpy(disk_why,"This drive can't be ejected");
  if (eject && bd->type!=BDT_ATAPI &&
        (bd->type!=BDT_NVME || bd->RAM_dsk!=&UsbXfer))
    return FALSE;
  for (i=0;i<DRVS_NUM;i++) {
    d=&blkdev.drvs[i];
    if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd && (eject || d==dv) &&
          (d==Fs->cur_dv || Drv2Let(d)==blkdev.boot_drv_let || d->owning_task)) {
      if (Drv2Let(d)==blkdev.boot_drv_let) StrCpy(disk_why,"CalicOS runs from it");
      else if (d->owning_task && TaskValidate(d->owning_task))
        StrPrint(disk_why,"In use by %.40s",d->owning_task->task_name);
      else StrCpy(disk_why,"A folder on it is open here");
      return FALSE;
    }
  }
  for (i=0;i<BLKDEVS_NUM;i++)
    if (blkdev.blkdevs[i].bd_signature==BD_SIGNATURE_VAL &&
          blkdev.blkdevs[i].lock_fwding==bd && blkdev.blkdevs[i].file_dsk) {
      StrCpy(disk_why,"A disk image on it is mounted");
      return FALSE;
    }
  StrCpy(disk_why,"It doesn't answer. Don't pull it yet");
  if (bd->flags&BDF_FLUSH_FAILED)
    StrCpy(disk_why,"It failed while writing. What was saved last may be missing on it");
  if (!BlkDevLock(bd)) return FALSE;
  try {
    for (i=0;i<DRVS_NUM;i++) {
      d=&blkdev.drvs[i];
      if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd && (eject || d==dv))
        if (Bt(&d->fat_blk_dirty,0)) {
          DrvFATBlkClean(d);
          //A nested BlkWrite can release the controller lock.
          BlkDevLock(bd);
          if (Bt(&d->fat_blk_dirty,0)) throw('Drv');
        }
    }
    //Recheck after any nested write released the lock.
    for (i=0;i<DRVS_NUM;i++) {
      d=&blkdev.drvs[i];
      if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd && (eject || d==dv) &&
            (d->owning_task || Bt(&d->fat_blk_dirty,0)))
        throw('Drv');
    }
    if (ok=DiskSync(bd,eject)) {
      *disk_why=0;
      if (eject) bd->flags|=BDF_EJECTED;
      for (i=0;i<DRVS_NUM;i++) {
        d=&blkdev.drvs[i];
        if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd && (eject || d==dv)) {
          LBts(&d->fs_type,FStf_DISABLE);
          DskCacheInvalidate2(d);
        }
      }
    }
  } catch {
    Fs->catch_except=TRUE;
    ok=FALSE;
  }
  BlkDevUnlock(bd);
  //The file manager expects unmounting an image to close its backing file.
  if (ok && (bd->type==BDT_ISO_FILE_READ || bd->type==BDT_ISO_FILE_WRITE))
    BlkDevDel(bd);
  return ok;
}

//Caller holds the controller lock across validation and all table writes.
public Bool DiskTableReady(CBlkDev *bd)
{
  CBlkDev *controller=bd,*b;
  CDrv *d;
  I64 i;
  while (controller->lock_fwding) controller=controller->lock_fwding;
  //Refuse before the first write if we cannot flush this transport.
  if (bd->type==BDT_NVME && bd->RAM_dsk!=&UsbXfer &&
        bd->RAM_dsk!=&NVKXfer && !DiskAhci(bd)) return FALSE;
  if (controller->owning_task!=Fs || bd->blk_size!=512 ||
        bd->flags&(BDF_READ_ONLY|BDF_EJECTED|BDF_INIT_IN_PROGRESS|BDF_FLUSH_FAILED) ||
        (bd->type!=BDT_ATA && bd->type!=BDT_NVME)) return FALSE;
  for (i=0;i<BLKDEVS_NUM;i++) {
    b=&blkdev.blkdevs[i];
    if (b->bd_signature==BD_SIGNATURE_VAL && b->file_dsk && b->lock_fwding==bd)
      return FALSE;
  }
  for (i=0;i<DRVS_NUM;i++) {
    d=&blkdev.drvs[i];
    if (d->bd==bd && (d==Fs->cur_dv || d->owning_task ||
          d==Let2Drv(blkdev.boot_drv_let,FALSE) ||
          (blkdev.home_dir && d==Let2Drv('~',FALSE)) ||
          Bt(&d->fat_blk_dirty,0) ||
          (d->fs_type && !Bt(&d->fs_type,FStf_DISABLE))))
      return FALSE;
  }
  return TRUE;
}

public Bool DiskTableWrite(CBlkDev *bd,U8 *buf,I64 blk,I64 cnt,U8 *check)
{//Flush before advancing to the next copy. Caller catches transport errors.
  Bool (*xfer)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  if (!DiskTableReady(bd) || blk<0 || cnt<1 || cnt>32 ||
        blk>bd->max_blk || cnt-1>bd->max_blk-blk) return FALSE;
  if (bd->type==BDT_ATA)
    ATAWriteBlks(bd,buf,blk,cnt);
  else {
    xfer=bd->RAM_dsk;
    bd->flags|=BDF_UNFLUSHED;
    if (!xfer || !(*xfer)(buf,blk,cnt,2)) return FALSE;	//DiskSync flushes
  }
  if (!DiskSync(bd,FALSE) || !DiskRead(bd,check,blk,cnt)) return FALSE;
  return !MemCmp(buf,check,cnt*512);
}

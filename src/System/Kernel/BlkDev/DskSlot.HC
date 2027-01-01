//Two systems on C (docs/UPDATE-SWAP.md): the kernel's part. The loader chose the system and,
//for a try, wrote "started" in the record. The kernel shows that system's folder as /System
//and, when the try is judged (StartUp/SlotWatch.HC), writes the verdict.
#include "../../Boot/SlotRec"

U0 SlotStart()
{//Before anything is read from /System.
  if (!(SlotFlags&8)) return;
  SlotUse(blkdev.boot_drv_let,TRUE);
  "Second system: /System is SystemB\n";
}

I64 SlotTrying()
{//The system that runs is a try: 1 A, 2 B. 0: no try.
  I64 f=SlotFlags;
  if (!(f&16)) return 0;
  if (f&8) return SR_B;
  return SR_A;
}

Bool SlotLoaderOk()
{//Does the loader that started us follow the record? An older one would never try an update.
//BIOS start-up isn't supported by the updater yet.
  U32 *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  return f[0]=='TEFI' && f[1]&32;
}

CDrv *SlotDrv()
{//The drive with the two systems, NULL if it can't have them.
  CDrv *dv=Let2Drv(blkdev.boot_drv_let,FALSE);
  if (!dv || dv->fs_type!=FSt_FAT32 || dv->bd->type!=BDT_NVME)
    return NULL;	//SATA, NVMe and USB all have this type
  return dv;
}

I64 SlotLoad(CDrv *dv,U8 *b,U32 *_serial)
{//Read both copies from the disk to b+512 and b+1024. b is 4 blocks. Returns SlotChoose, or -1.
  CBlkDev *bd=dv->bd;
  if (!DiskRead(bd,b,dv->drv_offset) || b[14]!=32 || b[15] ||
	!DiskRead(bd,b+BLK_SIZE,dv->drv_offset+SR_FIRST) ||
	!DiskRead(bd,b+2*BLK_SIZE,dv->drv_offset+SR_SECOND)) return -1;
  *_serial=*(b+67)(U32 *);
  return SlotChoose(b+BLK_SIZE,b+2*BLK_SIZE,*_serial);
}

I64 SlotInfo(U8 *rec)
{//Copy the record that counts to rec, 512 bytes. Returns SR_LEFT or SR_RIGHT, SR_LEGACY for
//none yet, SR_DAMAGED, or -1 if this disk can't have one.
  CDrv *dv=SlotDrv;
  U8 *b;
  U32 serial;
  I64 which=-1;
  Bool unlock=FALSE;
  MemSet(rec,0,BLK_SIZE);
  if (!dv) return -1;
  b=CAlloc(4*BLK_SIZE);
  try {
    unlock=BlkDevLock(dv->bd);
    which=SlotLoad(dv,b,&serial);
  } catch {
    Fs->catch_except=TRUE;
    which=-1;
  }
  if (unlock) BlkDevUnlock(dv->bd);
  if (which==SR_LEFT || which==SR_RIGHT)
    MemCpy(rec,b+(1+which)*BLK_SIZE,BLK_SIZE);
  Free(b);
  return which;
}

Bool SlotDo(I64 action,I64 slot=0,U8 *id=NULL)
{//Change the record: only the older copy is written, then flushed and read back from the disk.
//FALSE: not allowed now, or not written for certain. SUCCESS and FAIL: only for the try that
//runs, not for one from another start.
  CDrv *dv=SlotDrv;
  CBlkDev *bd;
  Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  U8 *b,*l,*r,*out,*p;
  I64 which,at;
  U32 serial;
  Bool res=FALSE,unlock=FALSE,ok=TRUE;
  if (!dv) return FALSE;
  bd=dv->bd;
  b=CAlloc(4*BLK_SIZE);
  l=b+BLK_SIZE;
  r=l+BLK_SIZE;
  out=r+BLK_SIZE;
  try {
    unlock=BlkDevLock(bd);
    DrvFlush(dv);	//The record speaks of files that must be there
    which=SlotLoad(dv,b,&serial);
    if (which<0 || which==SR_DAMAGED) ok=FALSE;
    if (action==SR_SUCCESS || action==SR_FAIL) {
      p=l;
      if (which==SR_RIGHT) p=r;
      if (!SlotTrying || which==SR_LEGACY || p[SR_OFF_STATE]!=SR_STARTED ||
	    p[SR_OFF_TRIAL]!=SlotTrying) ok=FALSE;
    }
    if (ok && SlotNext(l,r,serial,action,slot,id,out)) {
      which=SlotOverwrite(l,r,serial);
      at=dv->drv_offset+SR_FIRST;
      if (which==SR_RIGHT) at=dv->drv_offset+SR_SECOND;
      cb=bd->RAM_dsk;
      bd->flags|=BDF_UNFLUSHED;
      if ((*cb)(out,at,1,2) && DiskSync(bd,FALSE) && DiskRead(bd,b,at) &&
	    !MemCmp(b,out,BLK_SIZE))
	res=TRUE;
    }
  } catch {
    Fs->catch_except=TRUE;
    res=FALSE;
  }
  if (unlock) BlkDevUnlock(bd);
  Free(b);
  return res;
}

Bool SlotVerdict(Bool good)
{//The try worked, or not. FALSE: not written, and the next start takes the old system.
  if (good) return SlotDo(SR_SUCCESS);
  return SlotDo(SR_FAIL);
}

Bool slot_unsure=FALSE;	//SlotFlush has said it

Bool SlotFlush()
{//Everything written so far is on the disk itself. Or the disk is a stick that can't confirm it: that is TRUE too,
//or nothing could be updated on it. bd->flags&BDF_FLUSH_UNSURE tells the two apart, and the log says it once.
  CDrv *dv=SlotDrv;
  Bool res=FALSE,unlock=FALSE;
  if (!dv) return FALSE;
  try {
    unlock=BlkDevLock(dv->bd);
    res=DiskSync(dv->bd,FALSE);
    if (res && dv->bd->flags&BDF_FLUSH_UNSURE && !slot_unsure) {
      slot_unsure=TRUE;
      LogPut(LP_FILES,LL_WARNING,"Drive %C doesn't confirm a flush: nobody knows whether an update's files are on it for good",Drv2Let(dv));
    }
  } catch {
    Fs->catch_except=TRUE;
    res=FALSE;
  }
  if (unlock) BlkDevUnlock(dv->bd);
  return res;
}

U8 SlotEfiMount()
{//A letter for the volume the loader reads kernels from. On a disk with an ordinary partition
//table that is the EFI partition, which has no letter: it gets one until SlotEfiDone. On a GPT
//disk it is C itself. 0: none found.
  CDrv *c=SlotDrv,*dv;
  CMasterBoot mbr;
  I64 i;
  U8 l='L';
  if (!c || !DiskRead(c->bd,&mbr,0) || mbr.signature!=0xAA55) return 0;
  if (mbr.p[0].type==0xEE) return blkdev.boot_drv_let;
  for (i=0;i<4;i++)
    if (mbr.p[i].type==0xEF && mbr.p[i].offset &&
	  mbr.p[i].offset+mbr.p[i].size<=c->bd->max_blk+1) {
      while (l<='Z' && (blkdev.drvs[l-'A'].dv_signature==DRV_SIGNATURE_VAL ||
	    blkdev.let_to_drv[l-'A']!=&blkdev.drvs[l-'A'])) l++;
      if (l>'Z') return 0;
      dv=DrvMakeFreeSlot(l);
      dv->bd=c->bd;
      dv->drv_offset=mbr.p[i].offset;
      dv->size=mbr.p[i].size;
      dv->prt_num=i;
      dv->fs_type=FSt_FAT32;
      dv->dv_signature=DRV_SIGNATURE_VAL;
      FAT32Init(dv);
      if (dv->fs_type==FSt_FAT32) return l;
      DskCacheInvalidate(dv);
      DrvDel(dv);
      //The HP has an old FAT16 one, and its firmware starts the loader on C. The caller knows
      //that the loader that ran follows the record (SlotLoaderOk), and only C's can be that new
      if (FileFind("::/EFI/BOOT/BOOTX64.EFI")) return blkdev.boot_drv_let;
      return 0;
    }
  return 0;
}

U0 SlotEfiDone(U8 l)
{
  CDrv *dv;
  if (!l || l==blkdev.boot_drv_let) return;
  dv=Let2Drv(l);
  DskCacheInvalidate(dv);
  DrvDel(dv);
}

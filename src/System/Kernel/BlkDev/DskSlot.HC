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

Bool SlotVerdict(Bool good)
{//The try worked, or not. FALSE: not written, and the next start takes the old system.
  CDrv *dv=Let2Drv(blkdev.boot_drv_let,FALSE);
  CBlkDev *bd;
  Bool (*cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  U8 *b,*l,*r,*out,*p;
  I64 which,action=SR_FAIL,at;
  U32 serial;
  Bool res=FALSE,unlock=FALSE;
  if (!SlotTrying || !dv || dv->fs_type!=FSt_FAT32) return FALSE;
  bd=dv->bd;
  if (bd->type!=BDT_NVME) return FALSE;	//SATA, NVMe and USB all have this type
  if (good) action=SR_SUCCESS;
  b=CAlloc(4*BLK_SIZE);
  l=b+BLK_SIZE;
  r=l+BLK_SIZE;
  out=r+BLK_SIZE;
  try {
    unlock=BlkDevLock(bd);
    if (DiskRead(bd,b,dv->drv_offset) && b[14]==32 && !b[15] &&
	  DiskRead(bd,l,dv->drv_offset+SR_FIRST) &&
	  DiskRead(bd,r,dv->drv_offset+SR_SECOND)) {
      serial=*(b+67)(U32 *);
      which=SlotChoose(l,r,serial);
      if (which==SR_LEFT || which==SR_RIGHT) {
	p=l;
	if (which==SR_RIGHT) p=r;
//Only this try: not one from another start.
	if (p[SR_OFF_STATE]==SR_STARTED && p[SR_OFF_TRIAL]==SlotTrying &&
	      SlotNext(l,r,serial,action,0,NULL,out)) {
	  which=SlotOverwrite(l,r,serial);
	  at=dv->drv_offset+SR_FIRST;
	  if (which==SR_RIGHT) at=dv->drv_offset+SR_SECOND;
	  cb=bd->RAM_dsk;
	  if ((*cb)(out,at,1,TRUE) && DiskSync(bd,FALSE) && DiskRead(bd,b,at) &&
		!MemCmp(b,out,BLK_SIZE))
	    res=TRUE;
	}
      }
    }
  } catch {
    Fs->catch_except=TRUE;
    res=FALSE;
  }
  if (unlock) BlkDevUnlock(bd);
  Free(b);
  return res;
}

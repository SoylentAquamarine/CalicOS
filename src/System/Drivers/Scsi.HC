#help_index "Devices;Disk"
//Scsi.HC - SCSI disks behind any SCSI host adapter driver (VirtioScsi.HC, LsiMpt.HC,
//BusLogic.HC): capacity, block reads and writes, and mounting their partitions.
//
//A host adapter driver finds its disks and calls ScsiDiskAdd with a function that runs one
//SCSI command. The disk then becomes a callback block device, the same kind the kernel uses
//for AHCI, NVMe and USB disks (type BDT_NVME, the transport in RAM_dsk), and its FAT32 or
//RedSea partitions get drive letters from L up, after the kernel's own disks.
//Polled, one command at a time, 512-byte blocks only. Disks are found once, at load.

#define SCSI_MAX	4	//Disks, over all adapters
#define SCSI_CHUNK	128	//Blocks per command: 64 KiB

public class CScsiDisk
{
  //Run one command. Data in (read) or out (write) of len bytes. TRUE if the disk said GOOD.
  Bool	(*cmd)(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr);
  I64	hba,target,lun,blks;
  U8	*name;
  Bool	failed,no_sync;	//no_sync: it doesn't know the flush command
  U8	*sense;		//Where its adapter puts the reasons for an error, see ScsiNoSuch. NULL: nowhere
};

CScsiDisk scsi_disk[SCSI_MAX];
MemSet(scsi_disk,0,sizeof(scsi_disk));	//Globals are not zeroed by the compiler
I64 scsi_cnt=0;
U8 scsi_diag[256];
*scsi_diag=0;

//Kernel helpers from DskNVMe.HC, found by name: the kernel exports them as symbols only.
CHashExport *scsi_h1=HashFind("NVKNextLet",Fs->hash_table,HTT_EXPORT_SYS_SYM),
	*scsi_h2=HashFind("NVKDrvAdd",Fs->hash_table,HTT_EXPORT_SYS_SYM);
U8 (*scsi_next_let)(U8 l)=NULL;
CDrv *(*scsi_drv_add)(CBlkDev *bd,U8 l,I64 offset,I64 size,I64 num,I64 pt)=NULL;
if (scsi_h1 && scsi_h2) {
  scsi_next_let=scsi_h1->val;
  scsi_drv_add=scsi_h2->val;
}

U0 ScsiNote(U8 *fmt,...)
{//Add a line to scsi_diag, which the boot log shows.
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  if (StrLen(scsi_diag)+StrLen(s)<250)
    CatPrint(scsi_diag,"%s; ",s);
  Free(s);
}

Bool ScsiNoSuch(CScsiDisk *d)
{//Did the last command fail because the disk doesn't know it? Key 5, code 0x20, in one of two formats.
//No answer, a reset or no reason at all is something else.
  U8 *s=d->sense;
  if (!s) return FALSE;
  switch (s[0]&0x7F) {
    case 0x70:
    case 0x71: return (s[2]&15)==5 && s[12]==0x20 && !s[13];
    case 0x72:
    case 0x73: return (s[1]&15)==5 && s[2]==0x20 && !s[3];
  }
  return FALSE;
}

Bool ScsiNotDone(CScsiDisk *d)
{//Did it only say that it didn't carry out the command? "Not ready yet" (2) and "something changed" (6).
//But "I was reset" (6, code 0x29) means that its memory may be empty, and "aborted" (11) can come in the
//middle: QEMU says it when the write to its own disk failed.
  U8 *s=d->sense;
  I64 key,code;
  if (!s) return FALSE;
  switch (s[0]&0x7F) {
    case 0x70:
    case 0x71:
      key=s[2]&15;
      code=s[12];
      break;
    case 0x72:
    case 0x73:
      key=s[1]&15;
      code=s[2];
      break;
    default:
      return FALSE;
  }
  return key==2 || key==6 && code!=0x29;
}

Bool ScsiFlush(CScsiDisk *d)
{//Have the disk write down what it still keeps in its own memory, else a power cut loses it. After an error
//it may have lost some of that, and a second flush that works would hide it: see ScsiNotDone.
  U8 cdb[10];
  I64 i;
  if (d->no_sync) return TRUE;
  MemSet(cdb,0,10);
  cdb[0]=0x35;				//SYNCHRONIZE CACHE(10)
  for (i=0;i<3;i++) {
    if (d->sense) MemSet(d->sense,0,18);	//Nothing old
    if ((*d->cmd)(d,cdb,10,NULL,0,FALSE)) return TRUE;
    if (!ScsiNotDone(d)) return FALSE;
  }
  return FALSE;
}

Bool ScsiXfer(CScsiDisk *d,U8 *buf,I64 blk,I64 cnt,Bool wr)
{//Block transport: READ(10) or WRITE(10), 64 KiB at a time. Called under the BlkDev lock.
//wr: TRUE write and flush, 2 only write, see BlkWriteLater in the kernel.
  U8 cdb[10];
  I64 n;
  if (d->failed || blk<0 || cnt<0 || blk+cnt>d->blks)
    return FALSE;
  while (cnt>0) {
    n=cnt;
    if (n>SCSI_CHUNK)
      n=SCSI_CHUNK;
    MemSet(cdb,0,10);
    cdb[0]=0x28;
    if (wr)
      cdb[0]=0x2A;
    cdb[2]=blk>>24;
    cdb[3]=blk>>16;
    cdb[4]=blk>>8;
    cdb[5]=blk;
    cdb[7]=n>>8;
    cdb[8]=n;
    if (!(*d->cmd)(d,cdb,10,buf,n*BLK_SIZE,ToBool(wr))) {
      d->failed=TRUE;			//Stop: a broken disk must not be written to
      return FALSE;
    }
    buf+=n*BLK_SIZE;
    blk+=n;
    cnt-=n;
  }
  if (wr==TRUE) return ScsiFlush(d);
  return TRUE;
}

Bool ScsiXfer0(U8 *buf,I64 blk,I64 cnt,Bool wr) {return ScsiXfer(&scsi_disk[0],buf,blk,cnt,wr);}
Bool ScsiXfer1(U8 *buf,I64 blk,I64 cnt,Bool wr) {return ScsiXfer(&scsi_disk[1],buf,blk,cnt,wr);}
Bool ScsiXfer2(U8 *buf,I64 blk,I64 cnt,Bool wr) {return ScsiXfer(&scsi_disk[2],buf,blk,cnt,wr);}
Bool ScsiXfer3(U8 *buf,I64 blk,I64 cnt,Bool wr) {return ScsiXfer(&scsi_disk[3],buf,blk,cnt,wr);}

//GPT partition types, as stored on disk: basic data, and EFI system (mounted if FAT32)
U8 scsi_gpt_basic[16]={0xA2,0xA0,0xD0,0xEB,0xE5,0xB9,0x33,0x44,0x87,0xC0,0x68,0xB6,0xB7,0x26,0x99,0xC7};
U8 scsi_gpt_esp[16]={0x28,0x73,0x2A,0xC1,0x1F,0xF8,0xD2,0x11,0xBA,0x4B,0x00,0xA0,0xC9,0x3E,0xC9,0x3B};

I64 ScsiMount(I64 k)
{//Mount disk k's FAT32 and RedSea partitions, MBR or GPT, as AhciMountDisk does.
  CScsiDisk *d=&scsi_disk[k];
  CMasterBoot mbr;
  CBlkDev *bd=NULL;
  I64 i,pt,res=0,fl,ll;
  U8 l=(*scsi_next_let)('L'),*g,*e;
  if (!l || !ScsiXfer(d,&mbr,0,1,FALSE) || mbr.signature!=0xAA55)
    return 0;
  for (i=0;i<BLKDEVS_NUM;i++)
    if (blkdev.blkdevs[i].bd_signature!=BD_SIGNATURE_VAL) {
      bd=&blkdev.blkdevs[i];
      break;
    }
  if (!bd)
    return 0;
  MemSet(bd,0,sizeof(CBlkDev));
  bd->first_drv_let=l;
  bd->type=6;				//BDT_NVME: a callback block device
  bd->flags=BDF_READ_CACHE|BDF_LATER;
  bd->blk_size=BLK_SIZE;
  bd->max_blk=d->blks-1;
  switch (k) {
    case 0: bd->RAM_dsk=&ScsiXfer0; break;
    case 1: bd->RAM_dsk=&ScsiXfer1; break;
    case 2: bd->RAM_dsk=&ScsiXfer2; break;
    default: bd->RAM_dsk=&ScsiXfer3;
  }
  bd->bd_signature=BD_SIGNATURE_VAL;
  for (i=0;i<4 && l;i++) {
    pt=mbr.p[i].type;
    if ((pt==MBR_PT_REDSEA || pt==MBR_PT_FAT12 || pt==MBR_PT_FAT16a ||
          pt==MBR_PT_FAT16b || pt==MBR_PT_FAT16c || pt==MBR_PT_FAT32a || pt==MBR_PT_FAT32b ||
	  pt==MBR_PT_FAT32c || pt==MBR_PT_FAT32d || pt==MBR_PT_FAT32e ||
	  pt==MBR_PT_FAT32f) && mbr.p[i].offset &&
	  mbr.p[i].offset+mbr.p[i].size<=d->blks) {
      if ((*scsi_drv_add)(bd,l,mbr.p[i].offset,mbr.p[i].size,i,pt)) {
	res++;
	l=(*scsi_next_let)(l+1);
      }
    }
  }
  if (!res && mbr.p[0].type==0xEE && (g=CAlloc(BLK_SIZE*6))) {
    if (ScsiXfer(d,g,1,5,FALSE) && !MemCmp(g,"EFI PART",8) && *(g+72)(I64 *)==2)
      for (i=0;i<16 && l;i++) {
	e=g+BLK_SIZE+i*128;
	fl=*(e+32)(I64 *);
	ll=*(e+40)(I64 *);
	if (fl>0 && ll>=fl && ll<d->blks && (!MemCmp(e,scsi_gpt_basic,16) ||
	      (!MemCmp(e,scsi_gpt_esp,16) && ScsiXfer(d,g+BLK_SIZE*5,fl,1,FALSE) &&
	      !MemCmp(g+BLK_SIZE*5+0x52,"FAT32",5)))) {
	  if ((*scsi_drv_add)(bd,l,fl,ll-fl+1,i,0)) {
	    res++;
	    l=(*scsi_next_let)(l+1);
	  }
	}
      }
    Free(g);
  }
  if (!res)
    bd->bd_signature=0;
  return res;
}

public I64 ScsiDiskAdd(Bool (*cmd)(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr),
	I64 hba,I64 target,I64 lun,U8 *name)
{//Called by host adapter drivers for each target that may be a disk. Returns the number of
//partitions mounted, or -1 if it is not a usable disk.
  CScsiDisk *d;
  U8 cdb[10],*b;
  I64 i,last,bs;
  if (scsi_cnt>=SCSI_MAX || !scsi_next_let || !scsi_drv_add)
    return -1;
  d=&scsi_disk[scsi_cnt];
  MemSet(d,0,sizeof(CScsiDisk));
  d->cmd=cmd;
  d->hba=hba;
  d->target=target;
  d->lun=lun;
  d->name=name;
  b=CAlloc(BLK_SIZE);
  MemSet(cdb,0,10);			//TEST UNIT READY, a few times: the first may report a reset
  for (i=0;i<4 && !(*cmd)(d,cdb,6,NULL,0,FALSE);i++);
  MemSet(cdb,0,10);
  cdb[0]=0x12;				//INQUIRY: peripheral type 0 is a disk
  cdb[4]=36;
  if (!(*cmd)(d,cdb,6,b,36,FALSE) || (b[0]&0x1F)) {
    Free(b);
    return -1;
  }
  MemSet(cdb,0,10);
  cdb[0]=0x25;				//READ CAPACITY(10)
  if (!(*cmd)(d,cdb,10,b,8,FALSE)) {
    Free(b);
    return -1;
  }
  last=(b[0]<<24)|(b[1]<<16)|(b[2]<<8)|b[3];
  bs=(b[4]<<24)|(b[5]<<16)|(b[6]<<8)|b[7];
  Free(b);
  if (bs!=BLK_SIZE || !last || last==0xFFFFFFFF) {
    ScsiNote("%s target %d: blocks of %d bytes, not used",name,target,bs);
    return -1;
  }
  d->blks=last+1;
  if (!ScsiFlush(d)) {
    if (ScsiNoSuch(d)) {
      d->no_sync=TRUE;
      ScsiNote("%s target %d: no flush command",name,target);
    } else				//It is asked again with each save, which fails if it still can't
      ScsiNote("%s target %d: the flush command fails",name,target);
  }
  scsi_cnt++;
  i=ScsiMount(scsi_cnt-1);
  ScsiNote("%s target %d: %d blocks, %d partition(s) mounted",name,target,d->blks,i);
  return i;
}

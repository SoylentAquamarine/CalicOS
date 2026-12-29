#define BDT_NVME 6
U0 V4RedSeaInit(CDrv *dv){no_warn dv;}
U0 V4FAT32Init(CDrv *dv){no_warn dv;}
CDrv *V4DrvMakeFreeSlot(U8 l){no_warn l;return NULL;}
U8 V4NVKNextLet(U8 l){return l;}
//DskAhci.HC: SATA disks on AHCI controllers, for the kernel_overlay.py kernel.
//TempleOS itself drives only IDE (legacy ATA ports); nearly every PC since
//about 2008 runs its SATA ports in AHCI mode, and Macs always do.
//Each disk is a BDT_NVME-style callback block device (the transport sits in
//the RAM_dsk field). Polled, no interrupts, one command at a time in slot 0,
//LBA48 DMA, 512-byte logical sectors only. Caller buffers go through a
//64 KiB bounce buffer. Up to V4AHCI_MAX disks, mounted after NVMe and USB,
//with letters from L up, so the drives the system booted from keep theirs.

#define V4AHCI_MAX	4
#define V4AHCI_SECTS	128	//per command: the bounce buffer

class V4CAhciDisk
{
  U8 *port,*mem,*buf;
  I64 blks,bus,pdev,fun,num;
  Bool failed;
};

V4CAhciDisk V4ahci_disk[V4AHCI_MAX];
I64 V4ahci_cnt=0;

Bool V4AhciWait(U8 *p,I64 off,I64 mask,I64 want,F64 secs)
{//Counted, not timed, like XWait: works before the timers do.
  I64 n=secs*10000;
  while (n-->0) {
    if ((*(p+off)(U32 *)&mask)==want)
      return TRUE;
    Busy(100);
  }
  return FALSE;
}

Bool V4AhciCmd(V4CAhciDisk *a,I64 cmd,I64 lba,I64 cnt,Bool wr,I64 bytes)
{//One ATA command in slot 0, data in a->buf.
  U8 *p=a->port,*t=a->mem+0x800,*f=t;
  U32 *h=a->mem,*prd=t+0x80;
  I64 n;
  if (a->failed) return FALSE;
  if (!V4AhciWait(p,0x20,0x88,0,1.0)) {//BSY, DRQ
    "AHCI disk %d busy\n",a->num;
    a->failed=TRUE;
    return FALSE;
  }
  MemSet(t,0,0x90);
  f[0]=0x27; //Register FIS, host to device
  f[1]=0x80;
  f[2]=cmd;
  f[4]=lba; f[5]=lba>>8; f[6]=lba>>16;
  f[7]=0x40; //LBA mode
  f[8]=lba>>24; f[9]=lba>>32; f[10]=lba>>40;
  f[12]=cnt; f[13]=cnt>>8;
  h[0]=5;
  if (wr) h[0]|=1<<6;
  h[1]=0;
  if (bytes) {
    h[0]|=1<<16;
    prd[0]=a->buf(I64)&0xFFFFFFFF;
    prd[1]=a->buf(I64)>>32;
    prd[2]=0;
    prd[3]=bytes-1;
  }
  h[2]=t(I64)&0xFFFFFFFF;
  h[3]=t(I64)>>32;
  *(p+0x10)(U32 *)=0xFFFFFFFF; //Clear the interrupt status
  *(p+0x38)(U32 *)=1; //Issue slot 0
  n=50000; //5 s
  while (n-->0) {
    if (*(p+0x10)(U32 *)&(1<<30) || *(p+0x20)(U32 *)&1) {
      "AHCI disk %d error, TFD %X\n",a->num,*(p+0x20)(U32 *);
      a->failed=TRUE;
      return FALSE;
    }
    if (!(*(p+0x38)(U32 *)&1))
      return TRUE;
    Busy(100);
  }
  "AHCI disk %d timeout\n",a->num;
  a->failed=TRUE;
  return FALSE;
}

Bool V4AhciXfer(V4CAhciDisk *a,U8 *buf,I64 blk,I64 cnt,Bool wr)
{//Block transport. Called under the BlkDev lock.
  I64 n,cmd=0x25; //READ DMA EXT
  if (wr) cmd=0x35; //WRITE DMA EXT
  if (a->failed || blk<0 || cnt<0 || blk+cnt>a->blks)
    return FALSE;
  while (cnt>0) {
    n=cnt;
    if (n>V4AHCI_SECTS) n=V4AHCI_SECTS;
    if (wr) MemCpy(a->buf,buf,n<<BLK_SIZE_BITS);
    if (!V4AhciCmd(a,cmd,blk,n,wr,n<<BLK_SIZE_BITS))
      return FALSE;
    if (!wr) MemCpy(buf,a->buf,n<<BLK_SIZE_BITS);
    buf+=n<<BLK_SIZE_BITS;
    blk+=n;
    cnt-=n;
  }
  if (wr) V4AhciCmd(a,0xEA,0,0,FALSE,0); //FLUSH CACHE EXT
  return TRUE;
}

//The block layer's callback has no device argument: one per disk.
Bool V4AhciXfer0(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  return V4AhciXfer(&V4ahci_disk[0],buf,blk,cnt,wr);
}
Bool V4AhciXfer1(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  return V4AhciXfer(&V4ahci_disk[1],buf,blk,cnt,wr);
}
Bool V4AhciXfer2(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  return V4AhciXfer(&V4ahci_disk[2],buf,blk,cnt,wr);
}
Bool V4AhciXfer3(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  return V4AhciXfer(&V4ahci_disk[3],buf,blk,cnt,wr);
}

Bool V4AhciPortStart(V4CAhciDisk *a)
{
  U8 *p=a->port;
  U16 *id;
  U32 *r=p;
  I64 c=r[6];
  if (c&0xC011) {//Running (ST, FRE, CR, FR): stop it first
    r[6]=c&~1;
    if (!V4AhciWait(p,0x18,1<<15,0,0.5)) return FALSE;
    r[6]=r[6]&~0x10;
    if (!V4AhciWait(p,0x18,1<<14,0,0.5)) return FALSE;
  }
  a->mem=CAllocAligned(0x1000,0x1000);
  a->buf=CAllocAligned(V4AHCI_SECTS*BLK_SIZE,0x1000);
  r[0]=a->mem(I64)&0xFFFFFFFF;
  r[1]=a->mem(I64)>>32;
  r[2]=(a->mem+0x400)(I64)&0xFFFFFFFF;
  r[3]=(a->mem+0x400)(I64)>>32;
  r[12]=0xFFFFFFFF; //Clear SERR
  r[4]=0xFFFFFFFF;
  r[5]=0; //No interrupts
  r[6]=r[6]|0x10; //FIS receive on
  if (!V4AhciWait(p,0x20,0x88,0,1.0)) return FALSE;
  r[6]=r[6]|1; //Start
  MemSet(a->buf,0,512);
  if (!V4AhciCmd(a,0xEC,0,0,FALSE,512)) //IDENTIFY DEVICE
    return FALSE;
  id=a->buf;
  if (id[83]&(1<<10))
    a->blks=id[100]|id[101]<<16|id[102]<<32|id[103]<<48;
  else
    a->blks=id[60]|id[61]<<16;
  if ((id[106]&0xC000)==0x4000 && id[106]&(1<<12)) {
    "AHCI disk %d: sectors larger than 512 bytes, unsupported\n",a->num;
    return FALSE;
  }
  return a->blks>0;
}

U0 V4AhciHba(I64 b,I64 dv,I64 f)
{//Take one controller, start every port with an ATA disk on it.
  I64 bar,i,ports_impl,n=0;
  U8 *abar,*p;
  U32 *g;
  V4CAhciDisk *a;
  bar=PCIReadU32(b,dv,f,0x24)&~0xF;
  "AHCI %02X:%02X.%d ABAR %X\n",b,dv,f,bar;
  if (!bar || !(abar=MmioMap(bar,0x1100)))
    return;
  g=abar;
  PCIWriteU16(b,dv,f,4,PCIReadU16(b,dv,f,4)|6);
  if (g[9]&1) {//BIOS/OS handoff
    g[10]=g[10]|2;
    while (n++<200 && g[10]&1)
      Busy(10000);
    Busy(25000);
    n=0;
    while (n++<200 && g[10]&0x10)
      Busy(10000);
  }
  g[1]=g[1]|(1<<31); //AHCI mode
  g[1]=g[1]&~2; //No interrupts
  ports_impl=g[3];
  for (i=0;i<32 && V4ahci_cnt<V4AHCI_MAX;i++)
    if (ports_impl&(1<<i)) {
      p=abar+0x100+i*0x80;
      if ((*(p+0x28)(U32 *)&0xF)==3 && *(p+0x24)(U32 *)==0x101) {
	a=&V4ahci_disk[V4ahci_cnt];
	MemSet(a,0,sizeof(V4CAhciDisk));
	a->port=p; a->bus=b; a->pdev=dv; a->fun=f; a->num=V4ahci_cnt;
	if (V4AhciPortStart(a)) {
	  "AHCI disk %d: port %d, %d blocks\n",a->num,i,a->blks;
	  V4ahci_cnt++;
	} else
	  "AHCI port %d: disk did not start\n",i;
      }
    }
}

CDrv *V4AhciDrvAdd(CBlkDev *bd,V4CAhciDisk *a,U8 l,I64 offset,I64 size,I64 num,I64 pt)
{
  CDrv *dv=V4DrvMakeFreeSlot(l);
  CRedSeaBoot br;
  dv->bd=bd;
  dv->drv_offset=offset;
  dv->size=size;
  dv->prt_num=num;
  dv->dv_signature=DRV_SIGNATURE_VAL;
  V4AhciXfer(a,&br,offset,1,FALSE);
  if (pt==MBR_PT_REDSEA || br.signature==MBR_PT_REDSEA) {
    dv->fs_type=FSt_REDSEA;
    V4RedSeaInit(dv);
  } else {
    dv->fs_type=FSt_FAT32;
    V4FAT32Init(dv);
  }
  "AHCI %C: offset %d size %d\n",l,offset,size;
  return dv;
}

I64 V4AhciMountDisk(I64 k)
{
  V4CAhciDisk *a=&V4ahci_disk[k];
  CMasterBoot mbr;
  CBlkDev *bd=NULL;
  I64 i,pt,res=0;
  U8 l=V4NVKNextLet('L');
  if (!l || !V4AhciXfer(a,&mbr,0,1,FALSE) || mbr.signature!=0xAA55)
    return 0;
  for (i=0;i<BLKDEVS_NUM;i++)
    if (blkdev.blkdevs[i].bd_signature!=BD_SIGNATURE_VAL) {
      bd=&blkdev.blkdevs[i];
      break;
    }
  if (!bd) return 0;
  MemSet(bd,0,sizeof(CBlkDev));
  bd->first_drv_let=l;
  bd->type=BDT_NVME;
  bd->flags=BDF_READ_CACHE;
  bd->blk_size=BLK_SIZE;
  bd->max_blk=a->blks-1;
  switch (k) {
    case 0: bd->RAM_dsk=&V4AhciXfer0; break;
    case 1: bd->RAM_dsk=&V4AhciXfer1; break;
    case 2: bd->RAM_dsk=&V4AhciXfer2; break;
    default: bd->RAM_dsk=&V4AhciXfer3;
  }
  bd->bd_signature=BD_SIGNATURE_VAL;
  for (i=0;i<4 && l;i++) {
    pt=mbr.p[i].type;
    if ((pt==MBR_PT_REDSEA || pt==MBR_PT_FAT32a || pt==MBR_PT_FAT32b ||
	  pt==MBR_PT_FAT32c || pt==MBR_PT_FAT32d || pt==MBR_PT_FAT32e ||
	  pt==MBR_PT_FAT32f) && mbr.p[i].offset &&
	  mbr.p[i].offset+mbr.p[i].size<=a->blks) {
      V4AhciDrvAdd(bd,a,l,mbr.p[i].offset,mbr.p[i].size,i,pt);
      res++;
      l=V4NVKNextLet(l+1);
    }
  }
  if (!res)
    bd->bd_signature=0;
  return res;
}

I64 V4AhciMountAll()
{//Start every AHCI controller, mount FAT32/RedSea partitions of its disks.
  I64 b,dv,f,k,res=0;
  try {
    for (b=0;b<256;b++)
      for (dv=0;dv<32;dv++)
	for (f=0;f<8;f++)
	  if (V4ahci_cnt<V4AHCI_MAX && PCIReadU16(b,dv,f,0)!=0xFFFF &&
		PCIReadU32(b,dv,f,8)>>8==0x010601)
	    V4AhciHba(b,dv,f);
    for (k=0;k<V4ahci_cnt;k++)
      res+=V4AhciMountDisk(k);
  } catch {
    "AHCI mount failed\n";
    Fs->catch_except=TRUE;
  }
  return res;
}

U0 V4AhciRep()
{//Report SATA disks.
  I64 k;
  V4CAhciDisk *a;
  for (k=0;k<V4ahci_cnt;k++) {
    a=&V4ahci_disk[k];
    "AHCI disk %d: %02X:%02X.%d %d blocks failed %d\n",k,a->bus,a->pdev,a->fun,
	  a->blks,a->failed;
  }
}

I64 V4AhciBlks(I64 k)
{//Size of SATA disk k in blocks, 0 if none.
  if (k<0 || k>=V4ahci_cnt) return 0;
  return V4ahci_disk[k].blks;
}

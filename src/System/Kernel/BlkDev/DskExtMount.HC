//Linux filesystem data (0FC63DAF-8483-4772-8E79-3D69D8477DE4).
U8 ext_gpt_linux[16]={0xAF,0x3D,0xC6,0x0F,0x83,0x84,0x72,0x47,0x8E,0x79,0x3D,0x69,0xD8,0x47,0x7D,0xE4};

//Standard GPT array at LBA 2. Read at most the first 16 entries.
I64 DiskGptRead(CBlkDev *bd,U8 *g)
{
  Bool (*xfer)(U8 *buf,I64 blk,I64 cnt,Bool wr);
  I64 n;
  xfer=bd->RAM_dsk;
  if (bd->max_blk<5 || !(*xfer)(g,1,5,FALSE) ||
        MemCmp(g,"EFI PART",8) || *(g+72)(I64 *)!=2 ||
        *(g+84)(U32 *)!=128) return 0;
  n=*(g+80)(U32 *);
  if (n>16) n=16;
  return n;
}

U8 *BootPart()
{//The GPT's own number (16 bytes) of the partition our loader was started from. NULL: an older loader, the
//BIOS, or a disk with the old kind of partition table. This partition is C, whatever else there is.
  U32 *p=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	45*sizeof(CMemE820);
  if (p[0]=='PART') return p+1;
  return NULL;
}

I64 BootPartFind(CBlkDev *bd,I64 *_first=NULL,I64 *_size=NULL)
{//Is that partition on this disk? Its place in the table, or -1.
  U8 *boot=BootPart,*g,*e;
  I64 i,n,first,last,res=-1;
  if (!boot) return -1;
  g=CAlloc(5*BLK_SIZE);
  n=DiskGptRead(bd,g);
  for (i=0;i<n && res<0;i++) {
    e=g+BLK_SIZE+i*128;
    first=*(e+32)(I64 *);
    last=*(e+40)(I64 *);
    if (!MemCmp(e+16,boot,16) && first>0 && last>=first && last<=bd->max_blk) {
      res=i;
      if (_first) *_first=first;
      if (_size) *_size=last-first+1;
    }
  }
  Free(g);
  return res;
}

I64 BootPlace()
{//Where the loader's disk is, as the firmware calls it: bits 0-1 1 SATA, 2 NVMe, then port (5), function (3) and
//device (5) on its bus. 0: an older loader, or something else. A copied disk has the same number in its GPT
  U32 *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  if (!BootPart || f[0]!='TEFI') return 0;
  return f[1]>>16&0x7FFF;
}

I64 BootKind()
{
  return BootPlace&3;
}

U0 BootLost()
{
  boot_lost=TRUE;
  "The partition this system was started from can't be read. No other one takes its place.\n";
}

CDrv *ExtDrvAdd(CBlkDev *bd,U8 l,I64 offset,I64 size,I64 num)
{
  CDrv *dv;
  Bool ok=FALSE;
  if (!l || offset<0 || size<4 || size-1>bd->max_blk-offset)
    return NULL;
  dv=DrvMakeFreeSlot(l);
  dv->bd=bd;
  dv->drv_offset=offset;
  dv->size=size;
  dv->prt_num=num;
  dv->dv_signature=DRV_SIGNATURE_VAL;
  try
    ok=ExtInit(dv);
  catch
    Fs->catch_except=TRUE;
  if (!ok) {
    DskCacheInvalidate(dv);
    dv->dv_signature=0;
    return NULL;
  }
  "%C: ext read-only, offset %d size %d\n",l,offset,size;
  return dv;
}

I64 ExtMountDisk(CBlkDev *bd,CMasterBoot *mbr,I64 native_cnt)
{//NVMe and USB have already assigned their boot and other native letters.
  U8 l=NVKNextLet('L'),*g,*e;
  I64 i,n,first,last,res=0;
  if (!l) return 0;
  if (!native_cnt) bd->first_drv_let=l;
  if (mbr->signature!=0xAA55) {
    if (ExtDrvAdd(bd,l,0,bd->max_blk+1,0)) return 1;
    return 0;
  }
  for (i=0;i<4 && l;i++)
    if (mbr->p[i].type==0x83 && mbr->p[i].offset &&
          ExtDrvAdd(bd,l,mbr->p[i].offset,mbr->p[i].size,i)) {
      res++;
      l=NVKNextLet(l+1);
    }
  if (!res && mbr->p[0].type==0xEE) {
    g=CAlloc(5*BLK_SIZE);
    n=DiskGptRead(bd,g);
    for (i=0;i<n && l;i++) {
      e=g+BLK_SIZE+i*128;
      first=*(e+32)(I64 *);
      last=*(e+40)(I64 *);
      if (!MemCmp(e,ext_gpt_linux,16) && first>0 && last>=first &&
            last<=bd->max_blk && ExtDrvAdd(bd,l,first,last-first+1,i)) {
        res++;
        l=NVKNextLet(l+1);
      }
    }
    Free(g);
  }
  return res;
}

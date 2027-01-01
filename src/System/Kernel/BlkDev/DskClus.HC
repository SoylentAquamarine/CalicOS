I64 ClusNumNext(CDrv *dv,I64 c,I64 cnt=1)
{//Return next cnt'th clus in chain.
  Bool unlock;
  DrvChk(dv);
  if (cnt<=0) return c;
  try {
    unlock=DrvLock(dv);
    switch (dv->fs_type) {
      case FSt_ISO9660:
      case FSt_REDSEA:
	c+=cnt;
	break;
      case FSt_FAT32:
	while (cnt-->0 && FATDataClus(dv,c)) {
	  c=FATEntry(dv,c);
	}
	if (!(FATDataClus(dv,c)))
	  c=INVALID_CLUS;
	break;
      default:
	throw('Drv');
    }
    if (unlock)
      DrvUnlock(dv);
  } catch
    if (unlock)
      DrvUnlock(dv);
  return c;
}

I64 Clus2Blk(CDrv *dv,I64 c)
{//Drv clus num to blk num.
  DrvChk(dv);
  switch (dv->fs_type) {
    case FSt_REDSEA:
      return c;
    case FSt_ISO9660:
    case FSt_FAT32:
      if (c==1 && dv->root_blks) return dv->data_area+2*dv->spc-dv->root_blks;
      if (!FATDataClus(dv,c)) throw('Drv');
      return dv->data_area+c*dv->spc;
    default:
      throw('Drv');
  }
}

#define CLUS_RUN_BLKS	128	//Most blocks ClusBlkRead and ClusBlkWrite join, 64 KB

I64 ClusBlkRead(CDrv *dv,U8 *buf,I64 c,I64 blks)
{//Accepts blk count, so padding on last clus is not read.
  I64 i,c1;
  Bool unlock;
  DrvChk(dv);
  if (blks<=0) return c;
  try {
    unlock=DrvLock(dv);
    switch (dv->fs_type) {
      case FSt_ISO9660:
        BlkRead(dv,buf,c*dv->spc,blks);
        c+=(blks+dv->spc-1)/dv->spc;
        break;
      case FSt_REDSEA:
	BlkRead(dv,buf,c,blks);
	c+=blks;
	break;
      case FSt_FAT32:
	while (blks && FATDataClus(dv,c)) {
//Neighbouring clusters in one go: one at a time is slow with small clusters.
	  c1=c;
	  i=0;
	  do {
	    i+=dv->spc;
	    c=ClusNumNext(dv,c,1);
	  } while (i<blks && i<CLUS_RUN_BLKS && c==c1+i/dv->spc &&
		FATDataClus(dv,c));
	  if (i>blks)
	    i=blks;
	  BlkRead(dv,buf,dv->data_area+c1*dv->spc,i);
	  buf+=i<<BLK_SIZE_BITS;
	  blks-=i;
	}
	if (blks)
	  throw('Drv');
	break;
      default:
	throw('Drv');
    }
    if (unlock)
      DrvUnlock(dv);
  } catch
    if (unlock)
      DrvUnlock(dv);
  return c;
}

I64 ClusRead(CDrv *dv,U8 *buf,I64 c,I64 cnt)
{//Read clus cnt from drv to buf.
  return ClusBlkRead(dv,buf,c,cnt*dv->spc);
}

I64 ClusBlkWriteLater(CDrv *dv,U8 *buf,I64 c,I64 blks)
{//Accepts blk count, so padding on last clus is not written. Not safe on the disk before DrvFlush.
  I64 i,c1;
  Bool unlock;
  DrvChk(dv);
  if (blks<=0) return c;
  try {
    unlock=DrvLock(dv);
    switch (dv->fs_type) {
      case FSt_REDSEA:
	BlkWriteLater(dv,buf,c,blks);
	c=0;
	break;
      case FSt_FAT32:
	while (blks) {
	  if (!(FATDataClus(dv,c)))
	    throw('Drv');
	  c1=c;
	  i=0;
	  do {
	    i+=dv->spc;
	    c=ClusNumNext(dv,c);
	  } while (i<blks && i<CLUS_RUN_BLKS && c==c1+i/dv->spc &&
		FATDataClus(dv,c));
	  if (i>blks)
	    i=blks;
	  BlkWriteLater(dv,buf,dv->data_area+c1*dv->spc,i);
	  buf+=i<<BLK_SIZE_BITS;
	  blks-=i;
	}
	break;
      default:
	throw('Drv');
    }
    if (unlock)
      DrvUnlock(dv);
  } catch
    if (unlock)
      DrvUnlock(dv);
  return c;
}

I64 ClusBlkWrite(CDrv *dv,U8 *buf,I64 c,I64 blks)
{//It is on the disk when this returns, after all that was written before.
  DrvFlush(dv);
  c=ClusBlkWriteLater(dv,buf,c,blks);
  DrvFlush(dv);
  return c;
}

I64 ClusWrite(CDrv *dv,U8 *buf,I64 c,I64 cnt)
{//Write clus cnt from buf to drv.
  return ClusBlkWrite(dv,buf,c,cnt*dv->spc);
}

U0 ClusFileWrite(CDrv *dv,U8 *buf,I64 c,I64 size)
{//A whole file's bytes. Disks take whole blocks: the last one is filled up with zeros. Written straight
//from buf, up to 511 bytes of whatever lies after it in memory would end up on the disk.
  I64 n=size>>BLK_SIZE_BITS,left=size&(BLK_SIZE-1),blk=c+n;
  U8 *last;
  ClusBlkWriteLater(dv,buf,c,n);
  if (left) {
    if (dv->fs_type==FSt_FAT32)
      blk=Clus2Blk(dv,ClusNumNext(dv,c,n/dv->spc))+n%dv->spc;
    last=CAlloc(BLK_SIZE);
    MemCpy(last,buf+(n<<BLK_SIZE_BITS),left);
    BlkWriteLater(dv,last,blk,1);
    Free(last);
  }
  DrvFlush(dv);	//Whole, before a name leads to it
}

I64 ClusAlloc(CDrv *dv,I64 c=0,I64 cnt=1,Bool contiguous=FALSE)
{//Alloc clus cnt into chain.
//c=0 means first clus in chain
  DrvChk(dv);
  if (cnt<=0) return c;
  switch (dv->fs_type) {
    case FSt_REDSEA:
      return RedSeaAllocClus(dv,cnt);
    case FSt_FAT32:
      if (contiguous) {
	if (c) throw('File');
	return FAT32AllocContiguousClus(dv,cnt);
      } else
	return FAT32AllocClus(dv,c,cnt);
    default:
      throw('Drv');
  }
}

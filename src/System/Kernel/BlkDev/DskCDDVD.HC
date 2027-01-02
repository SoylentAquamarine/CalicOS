Bool ISOProbe(CDrv *dv,I64 blk,U8 *buf)
{//ISO addresses are 2048-byte sectors even on a file-backed device.
  CBlkDev *bd=dv->bd;
  CISOPriDesc *iso=buf;
  I64 i,root=0,joliet=0,size=0,offset=19*4,limit=bd->max_blk+1;
  if (bd->type==BDT_ATAPI) limit=I64_MAX;
  dv->fs_type=FSt_ISO9660;
  dv->spc=4;
  dv->iso_mode=0;
  dv->data_area=dv->root_clus=dv->drv_offset=bd->drv_offset=0;
  for (i=0;i<64 && blk+4<=limit;i++,blk+=4) {
    dv->size=blk+4;
    if (!BlkRead(dv,buf,blk,4) || MemCmp(buf+1,"CD001",5))
      return FALSE;
    if (iso->type==ISOT_TERMINATOR) break;
    if (iso->type==ISOT_BOOT_RECORD)
      offset=22*4;
    if (iso->type==ISOT_SUPPLEMENTARY_DESC &&
          !MemCmp(iso->publisher_id,"TempleOS RedSea",16)) {
      dv->size=iso->vol_space_size.little*4;
      if (dv->size<=offset || dv->size>limit) return FALSE;
      bd->drv_offset=dv->drv_offset=offset;
      dv->size-=offset;
      dv->fs_type=FSt_REDSEA;
      if (!RedSeaValidate(bd->first_drv_let)) return FALSE;
      RedSeaInit(dv);
      return TRUE;
    }
    //CISOPriDesc has the historical RedSea root at 152. ECMA-119 uses 156.
    if (iso->version==1 && iso->log_block_size.little==DVD_BLK_SIZE &&
          buf[156]>=34 && buf[181]&2) {
      if (iso->type==ISOT_PRI_VOL_DESC) {
        size=iso->vol_space_size.little*4;
        root=buf[158](U32)+buf[157];
      }
      if (iso->type==ISOT_SUPPLEMENTARY_DESC && buf[88]=='%' &&
            buf[89]=='/' && StrOcc("@CE",buf[90]))
        joliet=buf[158](U32)+buf[157];
    }
  }
  if (iso->type!=ISOT_TERMINATOR || size>limit || size<blk+4 ||
        !root || root>=size/4)
    return FALSE;
  dv->size=size;
  if (!BlkRead(dv,buf,root*4,4)) return FALSE;
  //Rock Ridge preserves case and longer names on dual-tree discs.
  if (buf[0]>=41 && !MemCmp(buf+34,"SP",2) && buf[36]==7 &&
        buf[37]==1 && buf[38]==0xBE && buf[39]==0xEF && !buf[40])
    dv->iso_mode=2;
  else if (joliet && joliet<size/4) {
    dv->iso_mode=1;
    root=joliet;
  }
  dv->root_clus=root;
  return TRUE;
}

Bool ISOInit(CDrv *dv,I64 blk)
{
  U8 *buf=CAlloc(DVD_BLK_SIZE);
  Bool unlock=DrvLock(dv),res=FALSE;
  try {
    //A newly mounted image can reuse a previous drive slot and cache keys.
    if (dv->bd->flags&BDF_READ_CACHE) DskCacheInvalidate2(dv);
    res=ISOProbe(dv,blk,buf);
    //UDF only when there is no ISO 9660 tree, so bridge discs read as before.
    if (!res) res=UDFProbe(dv,buf);
  } catch {
    Free(buf);
    if (unlock) DrvUnlock(dv);
  }
  Free(buf);
  if (!res) {
    dv->fs_type=FSt_UNKNOWN;
    dv->drv_offset=dv->bd->drv_offset=dv->root_clus=0;
  }
  if (unlock) DrvUnlock(dv);
  return res;
}

U0 DVDImageRead(U8 dvd_drv_let,U8 *out_name)
{//Read entire CD/DVD image into ISO file.
  CDrv *dv=Let2Drv(dvd_drv_let);
  CBlkDev *bd=dv->bd;
  U8 *buf=MAlloc(COPY_BUF_BLKS<<BLK_SIZE_BITS),
	*out_name2=ExtDft(out_name,"ISO");
  CFile *f=FOpen(out_name2,"w");
  I64 n,spc=bd->blk_size>>BLK_SIZE_BITS,blk=0,cnt,retry;
  BlkDevInit(bd);
  if (bd->type!=BDT_ATAPI)
    throw('BlkDev');
  if (!out_name)
    out_name=blkdev.dft_iso_filename;
  cnt=CeilU64(dv->size,spc);
  while (cnt>0) {
    if (cnt>COPY_BUF_BLKS)
      n=COPY_BUF_BLKS;
    else
      n=cnt;
    if (n>bd->max_reads)
      n=bd->max_reads;

    retry=4;
    while (--retry)
      if (ATAPIReadBlks2(bd,DskNow+7.0+0.004*n/spc,buf,blk/spc,n/spc,TRUE))
//n is 0x800 if max_reads.  Up to 8 additional seconds
	break;

    if (!retry)
      ATAPIReadBlks2(bd,0,buf,blk/spc,n/spc,TRUE);

    FBlkWrite(f,buf,blk,n);
    cnt-=n;
    blk+=n;
  }
  FClose(f);
  Free(buf);
  Free(out_name2);
}

class CDualBuf
{
  U8 *buf0,*buf1;
  I64 in_buf,out_buf,cnt;
  U8 *filename;
  CBlkDev *dvd_bd;
};

U0 DVDImageWriteTask(CDualBuf *d)
{
  U8 *buf;
  I64 n,blk=0,cnt=d->cnt;
  CFile *f;
  if (FileAttr(d->filename)&RS_ATTR_CONTIGUOUS)
    f=FOpen(d->filename,"rc");
  else
    f=FOpen(d->filename,"r");
  while (cnt>0) {
    if (cnt>COPY_BUF_BLKS)
      n=COPY_BUF_BLKS;
    else
      n=cnt;
    if (n>d->dvd_bd->max_writes)
      n=d->dvd_bd->max_writes;
    if (d->in_buf&1)
      buf=d->buf1;
    else
      buf=d->buf0;
    while (d->in_buf>d->out_buf+1)
      Yield;
    FBlkRead(f,buf,blk,n);
    d->in_buf++;
    cnt-=n;
    blk+=n;
  }
  FClose(f);
}

U0 DVDImageWrite(U8 dvd_drv_let,U8 *in_name=NULL,I64 media_type=MT_DVD)
{//Write CD/DVD ISO file to disk.
  CDualBuf *d=CAlloc(sizeof(CDualBuf));
  U8 *buf,*in_name2,*in_name3;
  I64 i,n,spc,blk=0,cnt;
  CDrv *dv=Let2Drv(dvd_drv_let);
  CBlkDev *bd=dv->bd,*bd2;
  CTask *task;
  CFile *f;

  if (!in_name)
    in_name=blkdev.dft_iso_filename;
  in_name3=ExtDft(in_name,"ISO");
  in_name2=FileNameAbs(in_name3);
  f=FOpen(in_name2,"r");
  if (!f) {
    Free(d);
    return;
  }
  cnt=(FSize(f)+BLK_SIZE-1)>>BLK_SIZE_BITS;
  FClose(f);
  if (bd->type!=BDT_ATAPI)
    throw('BlkDev');
  bd2=Let2BlkDev(*in_name2);
  while (bd2->lock_fwding)
    bd2=bd2->lock_fwding;  //If two blkdevs on same controller, use one lock
  if ((bd2->type==BDT_ATA || bd2->type==BDT_ATAPI) &&
	bd2->base0==bd->base0) {
    PrintErr("Can't burn CD/DVD on same ATA controller as file.\n\n");
    throw('BlkDev');
  }

  bd->flags|=BDF_READ_ONLY_OVERRIDE;
  BlkDevInit(bd);
  spc=bd->blk_size>>BLK_SIZE_BITS;
  if (dv->size<cnt)
    dv->size=cnt;

  d->filename=in_name2;
  d->dvd_bd=bd;
  d->buf0=MAlloc(COPY_BUF_BLKS<<BLK_SIZE_BITS);
  d->buf1=MAlloc(COPY_BUF_BLKS<<BLK_SIZE_BITS);
  d->cnt=cnt;

  task=Spawn(&DVDImageWriteTask,d,"Write CD/DVD");
  while (d->in_buf<=d->out_buf)
    Yield;

  BlkDevLock(bd);
  ATAPIWaitReady(bd,0);

  progress1=0; progress1_max=cnt;
  StrCpy(progress1_desc,"Writing");
  while (cnt>0) {
    if (cnt>COPY_BUF_BLKS)
      n=COPY_BUF_BLKS;
    else
      n=cnt;
    if (n>bd->max_writes)
      n=bd->max_writes;
    if (d->out_buf&1)
      buf=d->buf1;
    else
      buf=d->buf0;
    while (d->in_buf<=d->out_buf)
      Yield;
    ATAPIWriteBlks(bd,buf,blk/spc,(n+spc-1)/spc);
    d->out_buf++;
    cnt-=n;
    blk+=n;
    progress1+=n;
  }
  ATAPISync(bd);

  progress1=0; progress1_max=2;
  StrCpy(progress1_desc,"Closing");
  for (i=0;i<2;i++) {
    ATAPIClose(bd,0x100,i); //Close tracks
    progress1++;
  }

  ATAPISync(bd);

  ATAPIClose(bd,0x200); //close disk
  ATAPISync(bd);
  if (media_type==MT_DVD) {
    ATAPIClose(bd,0x300);
    ATAPISync(bd);
  }

  *progress1_desc=0;
  progress1=progress1_max=0;

  bd->flags&=~BDF_READ_ONLY_OVERRIDE;
  BlkDevUnlock(bd);
  Free(d->buf0);
  Free(d->buf1);
  Free(in_name2);
  Free(in_name3);
  Free(d);
}

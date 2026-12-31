//The BPB gives sector counts relative to the volume. The type string is optional.
I64 FATBits(CFAT32Boot *b,I64 size,I64 *_cnt=NULL)
{
  I64 n=b->old_sects_in_drv,f=b->old_sects_per_fat,s=b->sects_per_clus,
      r=b->max_root_dir_entries,bits;
  if (!n) n=b->sects;
  if (!f) f=b->sects_per_fat;
  if (b->signature!=0xAA55 || b->bytes_per_sect!=BLK_SIZE ||
      !s || s&(s-1) || !b->reserved_sects || !(1<=b->copies_of_fat<=2) ||
      !f || n>size)
    return 0;
  n=(n-b->reserved_sects-f*b->copies_of_fat-(r+15)/16)/s;
  if (n<1 || n>0x0FFFFFEE) return 0;
  if (n<4085)
    bits=12;
  else if (n<65525)
    bits=16;
  else
    bits=32;
  if ((n+2)*bits>f*BLK_SIZE*8) return 0;
  if (bits==32) {
    if (b->flags&0x80 && (b->flags&15)>=b->copies_of_fat) return 0;
    if (r || b->old_sects_per_fat || !(2<=b->root_clus<n+2)) return 0;
  } else if (!r || r&15 || !b->old_sects_per_fat)
    return 0;
  if (_cnt) *_cnt=n;
  return bits;
}

Bool FATDataClus(CDrv *dv,I64 c)
{
  return 2<=c<dv->fat_limit;
}

//Caller holds the drive lock. -1 reads, other values replace the entry.
//FAT12 shares a nibble with its neighbour and can cross a cache boundary.
I64 FATEntry(CDrv *dv,I64 c,I64 val=-1)
{
  I64 pos,old,word,shift;
  U8 *p;
  if (!FATDataClus(dv,c) || val>=0 && dv->fat_no_mirror) throw('Drv');
  DrvFATBlkSet(dv,c);
  if (dv->fat_bits==32) {
    pos=c&127;
    old=dv->cur_fat_blk[pos];
    if (val>=0) {
      dv->cur_fat_blk[pos]=(old&0xF0000000)|(val&0x0FFFFFFF);
      LBts(&dv->fat_blk_dirty,0);
    }
    return old&0x0FFFFFFF;
  }
  p=dv->cur_fat_blk;
  if (dv->fat_bits==16) {
    pos=(c&255)*2;
    old=p[pos](U16);
    if (val>=0) {
      p[pos](U16)=val;
      LBts(&dv->fat_blk_dirty,0);
    }
    return old;
  }
  pos=(c+c/2)&511;
  shift=(c&1)*4;
  word=p[pos];
  if (pos==511) DrvFATBlkSet(dv,c+1);
  word|=p[(pos+1)&511]<<8;
  old=(word>>shift)&0xFFF;
  if (val>=0) {
    word=(word&~(0xFFF<<shift))|((val&0xFFF)<<shift);
    p[(pos+1)&511]=word>>8;
    LBts(&dv->fat_blk_dirty,0);
    if (pos==511) DrvFATBlkSet(dv,c);
    p[pos]=word;
    LBts(&dv->fat_blk_dirty,0);
  }
  return old;
}

I64 FATEntryRead(CDrv *dv,I64 c)
{//Caller holds the drive lock.
  return FATEntry(dv,c);
}

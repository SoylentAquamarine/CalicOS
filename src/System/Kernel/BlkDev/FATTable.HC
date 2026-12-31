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

I64 FAT12Split(CDrv *dv,I64 shift,I64 val)
{//Byte 511 and byte 0 of the following sector form one packed word.
//Keep the two sectors together through each copy. A cut inside one copy
//can still tear the word. Refuse a mismatched link instead of following it.
  U8 pair[2*BLK_SIZE],mirror[2*BLK_SIZE];
  I64 blk=dv->cur_fat_blk_num,old,word;
  DrvFATBlkClean(dv);
  BlkRead(dv,pair,dv->fat1+blk,2);
  word=pair[511](U16);
  old=(word>>shift)&0xFFF;
  if (dv->fat1!=dv->fat2) {
    BlkRead(dv,mirror,dv->fat2+blk,2);
    if (((mirror[511](U16)>>shift)&0xFFF)!=old) throw('Drv');
  }
  if (val>=0) {
    pair[511](U16)=(word&~(0xFFF<<shift))|((val&0xFFF)<<shift);
    dv->cur_fat_blk_num=-1; //Even on an error, reload before using either half.
    BlkWrite(dv,pair,dv->fat1+blk,2);
    if (dv->fat1!=dv->fat2) {
      mirror[511](U16)=(mirror[511](U16)&~(0xFFF<<shift))|((val&0xFFF)<<shift);
      BlkWrite(dv,mirror,dv->fat2+blk,2);
    }
  }
  return old;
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
  if (pos==511) return FAT12Split(dv,shift,val);
  word=p[pos](U16);
  old=(word>>shift)&0xFFF;
  if (val>=0) {
    p[pos](U16)=(word&~(0xFFF<<shift))|((val&0xFFF)<<shift);
    LBts(&dv->fat_blk_dirty,0);
  }
  return old;
}

I64 FATEntryRead(CDrv *dv,I64 c)
{//Caller holds the drive lock.
  return FATEntry(dv,c);
}

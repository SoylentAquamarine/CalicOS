#help_index "File/Cmd Line (Typically)"
//GPT 1.0 layout used by MacInstall and sgdisk. Keep both copies in
//memory until validation has finished, including the comparison of arrays.
class CPartTable
{
  CMasterBoot m;
  U8 h[512],back[512],entries[16384],other[16384];
};

//MiCrc and MiGuid from System/Install/MacInstall.HC
I64 PartCRC(U8 *b,I64 n)
{//CRC-32 (the zip/GPT one), bit by bit: only 16 KB to do.
  I64 i,j,c=0xFFFFFFFF;
  for (i=0;i<n;i++) {
    c^=b[i];
    for (j=0;j<8;j++)
      if (c&1)
	c=(c>>1)^0xEDB88320;
      else
	c>>=1;
  }
  return c^0xFFFFFFFF;
}

U0 PartGuid(U8 *g)
{//A random (version 4) GUID.
  *g(U64 *)=RandU64^GetTSC;
  *(g+8)(U64 *)=RandU64^(GetTSC<<17);
  g[7]=(g[7]&0x0F)|0x40;
  g[8]=(g[8]&0x3F)|0x80;
}

Bool PartHeader(CBlkDev *bd,U8 *h,U8 *entries,I64 cur,I64 alt)
{
  I64 last=bd->max_blk,table=*(h+72)(I64 *),crc,calc,array_crc;
  I64 lo=*(h+40)(I64 *),hi=*(h+48)(I64 *);
  "GPT header %d alternate %d usable %d..%d array %d (%d x %d)\n",
        cur,*(h+32)(I64 *),lo,hi,table,*(h+80)(U32 *),*(h+84)(U32 *);
  if (MemCmp(h,"EFI PART",8) || *(h+8)(U32 *)!=0x10000 ||
        *(h+12)(U32 *)!=92 || *(h+20)(U32 *) || *(h+24)(I64 *)!=cur ||
        *(h+32)(I64 *)!=alt || !(34<=lo<=hi<=last-33) ||
        *(h+80)(U32 *)!=128 || *(h+84)(U32 *)!=128 ||
        (cur==1 && !(2<=table<=lo-32)) ||
        (cur!=1 && !(hi<table<=last-32))) {
    "Invalid or unsupported GPT geometry\n";
    return FALSE;
  }
  crc=*(h+16)(U32 *);
  *(h+16)(U32 *)=0;
  calc=PartCRC(h,92);
  *(h+16)(U32 *)=crc;
  " header CRC %08X computed %08X\n",crc,calc;
  if (!DiskRead(bd,entries,table,32)) {
    "Cannot read GPT entries\n";
    return FALSE;
  }
  array_crc=PartCRC(entries,16384);
  " entries CRC %08X computed %08X\n",*(h+88)(U32 *),array_crc;
  return crc==calc && array_crc==*(h+88)(U32 *);
}

Bool PartCopy(CBlkDev *bd,U8 *h,U8 *entries,U8 *check)
{
  *(h+88)(U32 *)=PartCRC(entries,16384);
  *(h+16)(U32 *)=0;
  *(h+16)(U32 *)=PartCRC(h,92);
  //Not "return a && b": that would write the header even after the entries failed.
  if (!DiskTableWrite(bd,entries,*(h+72)(I64 *),32,check)) return FALSE;
  return DiskTableWrite(bd,h,*(h+24)(I64 *),1,check);
}

U0 PartType(U8 *e,I64 type)
{//GUID fields in disk byte order.
  switch (type) {
    case 0xEF: //EFI system
      *e(U64 *)=0x11D2F81FC12A7328;
      *(e+8)(U64 *)=0x3BC93EC9A0004BBA;
      break;
    case 0x83: //Linux filesystem
      *e(U64 *)=0x477284830FC63DAF;
      *(e+8)(U64 *)=0xE47D47D8693D798E;
      break;
    case 7: //Microsoft basic data
      *e(U64 *)=0x4433B9E5EBD0A0A2;
      *(e+8)(U64 *)=0xC79926B7B668C087;
      break;
  }
  PartGuid(e+16);
}

Bool PartStart(CBlkDev *bd,CPartTable *t,Bool gpt,Bool confirm)
{//Empty partition table on a blank disk. Any data in the first or last MiB means not blank.
  I64 i,j,blk,last=bd->max_blk,*q=t->other;
  CMasterBoot *m=&t->m;
  CMBRPrt *p=&m->p[0];
  U8 *h;
  if (last<8191 || (!gpt && last>0xFFFFFFFF)) {
    "Disk too small, or too large for MBR\n";
    return FALSE;
  }
  for (i=0;i<128;i++) {
    if (i<64) blk=i*32;
    else blk=last+1-(128-i)*32;
    if (!DiskRead(bd,t->other,blk,32)) {
      "Cannot read block %d\n",blk;
      return FALSE;
    }
    for (j=0;j<2048;j++)
      if (q[j]) {
	"Refused: not blank, data at block %d\n",blk+j/64;
	return FALSE;
      }
  }
  if (!DiskTableReady(bd)) {
    "Refused: mounted, system, busy or read-only disk\n";
    return FALSE;
  }
  if (gpt) "Blank disk. Write an empty GPT\n";
  else "Blank disk. Write an empty MBR\n";
  if (!confirm) {
    "Dry run, no writes\n";
    return TRUE;
  }
  m->signature=0xAA55;
  m->media_id=RandU32|1;
  if (gpt) {
    p->type=0xEE;
    p->start_cyl=2;
    p->end_head=0xFF;
    p->end_cyl=0xFFFF;
    p->offset=1;
    p->size=MinI64(last,0xFFFFFFFF);
    h=t->h;
    MemCpy(h,"EFI PART",8);
    *(h+8)(U32 *)=0x10000;
    *(h+12)(U32 *)=92;
    *(h+24)(I64 *)=1;
    *(h+32)(I64 *)=last;
    *(h+40)(I64 *)=34;
    *(h+48)(I64 *)=last-33;
    PartGuid(h+56);
    *(h+72)(I64 *)=2;
    *(h+80)(U32 *)=128;
    *(h+84)(U32 *)=128;
    MemCpy(t->back,h,512);
    h=t->back;
    *(h+24)(I64 *)=last;
    *(h+32)(I64 *)=1;
    *(h+72)(I64 *)=last-32;
    if (!PartCopy(bd,t->back,t->entries,t->other) ||
	  !PartCopy(bd,t->h,t->entries,t->other)) return FALSE;
  }
  return DiskTableWrite(bd,m,0,1,t->other);
}

Bool PartPlan(CBlkDev *bd,CPartTable *t,I64 op,I64 start,I64 size,I64 type,
              I64 num,Bool confirm)
{//op: 0 inspect, 1 create, 2 delete
  I64 i,j,last=bd->max_blk,lo=1,hi=MinI64(last,0xFFFFFFFF),count=4;
  I64 a,b,slot=-1,first[128],end[128],protect=0,used=0;
  U8 *h=t->h,*back=t->back,*e;
  CMasterBoot *m=&t->m;
  CMBRPrt *p;
  CDrv *d,*sibling;
  CDiskVolume v;
  Bool gpt,primary,backup,valid=TRUE;
  if (!DiskRead(bd,m,0) || !DiskRead(bd,h,1) || !DiskRead(bd,back,last)) {
    "Cannot read partition sectors\n";
    return FALSE;
  }
  "MBR signature %04X disk ID %08X\n",m->signature,m->media_id;
  for (i=0;i<4;i++) {
    p=&m->p[i];
    if (p->type) {
      used++;
      if (p->type==0xEE) protect++;
      " MBR %d type %02X active %02X start %d size %d\n",
            i+1,p->type,p->active,p->offset,p->size;
      if (DiskExtended(p->type)) {
        "Extended partitions are inspection only\n";
        valid=FALSE;
      }
      if (p->active && p->active!=0x80) valid=FALSE;
    } else if (*p(I64 *) || *(p(U8 *)+8)(I64 *)) valid=FALSE;
  }
  gpt=protect || !MemCmp(h,"EFI PART",8) || !MemCmp(back,"EFI PART",8);
  if (m->signature!=0xAA55) valid=FALSE;
  if (gpt) {
    primary=PartHeader(bd,h,t->entries,1,last);
    backup=PartHeader(bd,back,t->other,last,1);
    if (!primary || !backup || MemCmp(h+40,back+40,32) ||
          MemCmp(t->entries,t->other,16384)) {
      "GPT copies invalid or inconsistent\n";
      return FALSE;
    }
    "Both GPT copies verified, disk GUID ";
    DiskPrintGUID(h+56);
    "\n";
    if (!*(h+56)(I64 *) && !*(h+64)(I64 *)) valid=FALSE;
    if (protect!=1 || used!=1 || m->p[0].type!=0xEE ||
          m->p[0].offset!=1 || m->p[0].size!=hi || m->p[0].active) {
      "Invalid or hybrid protective MBR\n";
      valid=FALSE;
    }
    lo=*(h+40)(I64 *);
    hi=*(h+48)(I64 *);
    count=128;
  } else {
    MemSet(&v,0,sizeof(CDiskVolume));
    v.size=last+1;
    if (DiskBoot(m,&v)) {
      "Whole-disk filesystem detected\n";
      return FALSE;
    }
  }
  for (i=0;i<count;i++) {
    a=b=0;
    if (gpt) {
      e=t->entries+i*128;
      if (*e(I64 *) || *(e+8)(I64 *)) {
        a=*(e+32)(I64 *);
        b=*(e+40)(I64 *);
        " GPT %d ",i+1;
        DiskGUID(e);
        " ID ";
        DiskPrintGUID(e+16);
        for (j=0;j<i;j++)
          if (first[j] && !MemCmp(e+16,t->entries+128*j+16,16)) valid=FALSE;
        " start %d end %d size %d flags %X\n",a,b,b-a+1,*(e+48)(I64 *);
        if (!*(e+16)(I64 *) && !*(e+24)(I64 *)) valid=FALSE;
        if (!a) valid=FALSE;
      }
    } else if (m->p[i].type) {
      a=m->p[i].offset;
      b=a+m->p[i].size-1;
      if (!a) valid=FALSE;
    }
    first[i]=a;
    end[i]=b;
    if (a) {
      if (!(lo<=a<=b<=hi)) valid=FALSE;
      for (j=0;j<i;j++)
        if (first[j] && a<=end[j] && first[j]<=b) valid=FALSE;
    } else if (slot<0) slot=i;
  }
  if (!valid) {
    "Invalid or unsupported partition table, refusing edits\n";
    return FALSE;
  }
  if (!op) return TRUE;
  if (!DiskTableReady(bd)) {
    "Refused: mounted, system, busy or read-only disk\n";
    return FALSE;
  }
  if (op==1) {
    if (slot<0 || start<lo || start>hi || size<=0 || size-1>hi-start ||
          !(1<=type<=255) || DiskExtended(type) || type==0xEE ||
          (gpt && type!=7 && type!=0x83 && type!=0xEF)) {
      "No slot, bad extent or unsupported type\n";
      return FALSE;
    }
    for (i=0;i<count;i++)
      if (first[i] && start<=end[i] && first[i]<=start+size-1) {
        "Overlap with partition %d\n",i+1;
        return FALSE;
      }
    "Create %d type %02X start %d size %d\n",slot+1,type,start,size;
  } else {
    if (!(1<=num<=count) || !first[num-1]) {
      "No such partition\n";
      return FALSE;
    }
    slot=num-1;
    "Delete %d start %d size %d\n",num,first[slot],end[slot]-first[slot]+1;
  }
  if (gpt) "Rewrite backup GPT, primary GPT and protective MBR\n";
  else "Rewrite MBR\n";
  if (!confirm) {
    "Dry run, no writes\n";
    return TRUE;
  }
  if (op==2) {
    d=DiskLetter(bd,first[slot]);
    if (d) {
      //BlkDevInit resolves this letter even on an initialized disk.
      if (bd->first_drv_let && Let2Drv(bd->first_drv_let,FALSE)==d) {
        bd->first_drv_let=0;
        for (i='A';i<='Z';i++) {
          sibling=Let2Drv(i,FALSE);
          if (sibling && sibling!=d && sibling->bd==bd) {
            bd->first_drv_let=i;
            break;
          }
        }
      }
      DrvDel(d); //Never re-enable a deleted partition by letter.
    }
  }
  if (gpt) {
    e=t->entries+slot*128;
    MemSet(e,0,128);
    if (op==1) {
      PartType(e,type);
      *(e+32)(I64 *)=start;
      *(e+40)(I64 *)=start+size-1;
    }
    if (!PartCopy(bd,back,t->entries,t->other) ||
          !PartCopy(bd,h,t->entries,t->other)) return FALSE;
    //Refresh protective CHS fields, retaining disk ID and boot code.
    p=&m->p[0];
    p->start_head=0;
    p->start_cyl=2;
    p->end_head=0xFF;
    p->end_cyl=0xFFFF;
  } else {
    p=&m->p[slot];
    MemSet(p,0,16);
    if (op==1) {
      p->start_head=p->end_head=0xFE;
      p->start_cyl=p->end_cyl=0xFFFF;
      p->type=type;
      p->offset=start;
      p->size=size;
    }
  }
  return DiskTableWrite(bd,m,0,1,t->other);
}

Bool PartRun(I64 disk,I64 op,I64 start,I64 size,I64 type,I64 num,Bool confirm)
{
  CBlkDev *bd;
  CPartTable *t=NULL;
  Bool ok=FALSE;
  if (!(0<=disk<BLKDEVS_NUM)) return FALSE;
  bd=&blkdev.blkdevs[disk];
  if (!BlkDevChk(bd,FALSE) || bd->max_blk<2 || bd->blk_size!=512 ||
        bd->flags&BDF_EJECTED || !BlkDevLock(bd)) return FALSE;
  try {
    t=CAlloc(sizeof(CPartTable));
    "Disk %d last block %d\n",disk,bd->max_blk;
    if (op==3) ok=PartStart(bd,t,type,confirm);
    else ok=PartPlan(bd,t,op,start,size,type,num,confirm);
  } catch {
    Fs->catch_except=TRUE;
  }
  BlkDevUnlock(bd);
  Free(t);
  if (confirm && !ok) "Edit failed. Check PartRep before further use.\n";
  return ok;
}

public Bool PartRep(I64 disk)
{
  return PartRun(disk,0,0,0,0,0,FALSE);
}

public Bool PartNew(I64 disk,I64 start,I64 size,I64 type,Bool confirm=FALSE)
{
  return PartRun(disk,1,start,size,type,0,confirm);
}

public Bool PartDel(I64 disk,I64 num,Bool confirm=FALSE)
{
  return PartRun(disk,2,0,0,0,num,confirm);
}

public Bool PartInit(I64 disk,Bool gpt=TRUE,Bool confirm=FALSE)
{//Set up a completely blank disk: GPT, or MBR with gpt=FALSE. Never touches a disk with data.
  return PartRun(disk,3,0,0,gpt,0,confirm);
}

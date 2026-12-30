#help_index "File/Cmd Line (Typically);Cmd Line (Typically)"
//All offsets and lengths are in 512-byte blocks. Never run filesystem
//initialization or change the driver's current FAT sector while reporting.
class CDiskVolume
{
  I64 start,size,type,fat,clusters,spc,bits; //bits: FAT entry width
};

U8 DiskChar(I64 c)
{
  if (32<=c<=126 && c!=36) return c;
  return '?';
}

U8 *DiskBoot(U8 *b,CDiskVolume *v)
{
  I64 n,fat,spc,root,info,res,total;
  if (!MemCmp(b+3,"EXFAT   ",8)) return "exFAT";
  if (!MemCmp(b+3,"NTFS    ",8)) return "NTFS";
  if (*(b+510)(U16 *)!=0xAA55) return NULL;
  if (b[3]==MBR_PT_REDSEA) {
    n=*(b+16)(I64 *);
    root=*(b+24)(I64 *);
    fat=*(b+32)(I64 *);
    if (2<n<=v->size && fat==(n+4095)/4096 &&
          v->start+fat<root<v->start+n) {
      v->type=FSt_REDSEA;
      v->fat=v->start+1;
      v->clusters=n-fat;
      v->spc=1;
      return "RedSea";
    }
  }
  spc=b[13];
  res=*(b+14)(U16 *);
  total=*(b+32)(U32 *);
  fat=*(b+36)(U32 *);
  root=*(b+44)(U32 *);
  info=*(b+48)(U16 *);
  if (*(b+11)(U16 *)==512 && spc && !(spc&(spc-1)) && b[16]==2 &&
        !*(b+17)(U16 *) && !*(b+22)(U16 *) && fat && 0<info<res &&
        res+2*fat<total<=v->size) {
    n=(total-res-2*fat)/spc;
    if (2<=root<n+2 && n+2<=fat*128 && n<0x0FFFFFF5) {
      v->size=total;
      v->type=FSt_FAT32;
      v->fat=v->start+res;
      v->clusters=n;
      v->spc=spc;
      v->bits=32;
      return "FAT32";
    }
  }
  if (!MemCmp(b+82,"FAT32   ",8)) return "FAT32";
  //Old DOS volumes can have no type string. Classify by data clusters.
  fat=*(b+22)(U16 *);
  root=*(b+17)(U16 *);
  if (*(b+19)(U16 *)) total=*(b+19)(U16 *);
  if (*(b+11)(U16 *)==512 && spc && !(spc&(spc-1)) && res && fat &&
        root && 1<=b[16]<=2 && total<=v->size) {
    n=(total-res-b[16]*fat-(root+15)/16)/spc;
    if (0<n<65525) {
      if (n<4085) v->bits=12;
      else v->bits=16;
      if ((n+2)*v->bits<=fat*4096) {
	v->type=FSt_FAT32; //One driver for all three widths
	v->fat=v->start+res;
	v->clusters=n;
	v->spc=spc;
      }
      if (v->bits==12) return "FAT12";
      return "FAT16";
    }
  }
  if (!MemCmp(b+54,"FAT12   ",8)) return "FAT12";
  if (!MemCmp(b+54,"FAT16   ",8)) return "FAT16";
  return NULL;
}

U8 *DiskSuper(U8 *b)
{//Superblock at byte 1024.
  if (!MemCmp(b,"BD",2)) return "HFS";
  if (!MemCmp(b,"H+",2) || !MemCmp(b,"HX",2)) return "HFS+";
  if (*(b+56)(U16 *)==0xEF53) {
    if ((*(b+96)(U32 *)&0x2C0) || (*(b+100)(U32 *)&0x78)) return "ext4";
    if (*(b+92)(U32 *)&4) return "ext3";
    return "ext2";
  }
  return NULL;
}

U8 *DiskProbe(CBlkDev *bd,CDiskVolume *v)
{
  U8 b[512],*s;
  if (!DiskRead(bd,b,v->start)) return "unreadable";
  if (s=DiskBoot(b,v)) {
    if (EXFAT_ENABLE && !StrCmp(s,"exFAT")) {
      v->type=FSt_EXFAT;
      return "exFAT (experimental, read-only)";
    }
    return s;
  }
  if (v->size>2 && DiskRead(bd,b,v->start+2) && (s=DiskSuper(b))) {
    if (!MemCmp(s,"ext",3)) v->type=FSt_EXT;
    if (!StrCmp(s,"HFS+")) v->type=FSt_HFS;
    return s;
  }
  if (v->size>64 && DiskRead(bd,b,v->start+64) && !MemCmp(b+1,"CD001",5))
    return "ISO9660";
  return "unknown";
}

I64 DiskFreeBlocks(CBlkDev *bd,CDiskVolume *v)
{//Count on-disk allocation bits/entries, including a partial final sector.
  I64 i,j,n,left=v->clusters,free=0,blk=v->fat,per=128,skip=2;
  U8 *buf;
  U32 *p;
  if (!v->type || v->type==FSt_EXT || v->type==FSt_HFS || v->type==FSt_EXFAT ||
        bd->type==BDT_ATAPI) return -1;
  if (v->bits==12 || v->bits==16) {//At most 256 blocks: read the whole table
    n=((left+2)*v->bits+4095)/4096;
    buf=CAlloc(n*512+8);
    for (i=0;i<n;i+=32)
      if (!DiskRead(bd,buf+i*512,blk+i,MinI64(32,n-i))) {
	Free(buf);
	return -1;
      }
    for (i=2;i<left+2;i++) {
      j=*(buf+i*v->bits/8)(U16 *);
      if (v->bits==12) {
	if (i&1) j>>=4;
	else j&=0xFFF;
      }
      if (!j) free++;
    }
    Free(buf);
    return free*v->spc;
  }
  if (v->type==FSt_REDSEA) {
    per=4096;
    skip=0;
  }
  buf=MAlloc(32*512);
  while (left>0) {
    n=MinI64(32,(left+skip+per-1)/per);
    if (!DiskRead(bd,buf,blk,n)) {
      Free(buf);
      return -1;
    }
    p=buf;
    j=MinI64(left,n*per-skip);
    if (v->type==FSt_REDSEA) {
      for (i=0;i+64<=j;i+=64)
        free+=64-BCnt(*(buf+i/8)(I64 *));
      for (;i<j;i++)
        if (!Bt(buf,i)) free++;
    } else
      for (i=0;i<j;i++)
        if (!(p[i+skip]&0x0FFFFFFF)) free++;
    left-=j;
    skip=0;
    blk+=n;
  }
  Free(buf);
  return free*v->spc;
}

CDrv *DiskLetter(CBlkDev *bd,I64 start)
{
  I64 i;
  CDrv *d;
  for (i=0;i<DRVS_NUM;i++) {
    d=&blkdev.drvs[i];
    if (d->dv_signature==DRV_SIGNATURE_VAL && d->bd==bd && d->drv_offset==start)
      return d;
  }
  return NULL;
}

U8 DiskVolume(CBlkDev *bd,I64 num,I64 start,I64 size,I64 want)
{//want=-1 reports. Otherwise only the selected volume can be attached.
  CDiskVolume v;
  CDrv *d;
  U8 *s,l;
  I64 free;
  if (want>=0 && want!=num) return 0;
  if (start<0 || size<=0 || size-1>bd->max_blk-start) {
    if (want<0) " invalid extent\n";
    return 0;
  }
  MemSet(&v,0,sizeof(CDiskVolume));
  v.start=start;
  v.size=size;
  s=DiskProbe(bd,&v);
  d=DiskLetter(bd,start);
  if (want>=0) {
    if (!v.type || bd->flags&BDF_EJECTED) return 0;
    if (!d) return DiskAttach(bd,num,start,v.size,v.type);
    if ((d->fs_type&FSG_TYPE_MASK)!=v.type) return 0;
    l=Drv2Let(d);
    DrvEnable(l,TRUE);
    return l;
  }
  " start %d size %d (%d MiB) %s ",start,size,size/2048,s;
  if (d) {
    "%C: ",Drv2Let(d);
    if (v.type && d->fs_type==v.type)
      "mounted";
    else
      "unmounted";
  } else
    "unmounted";
  free=DiskFreeBlocks(bd,&v);
  if (free>=0) " free %d blocks\n",free;
  else " free n/a\n";
  return 0;
}

U0 DiskPrintGUID(U8 *e)
{
  I64 i;
  "%08X-%04X-%04X-%02X%02X-",*e(U32 *),*(e+4)(U16 *),*(e+6)(U16 *),e[8],e[9];
  for (i=10;i<16;i++) "%02X",e[i];
}

U0 DiskGUID(U8 *e)
{
  I64 i;
  U8 name[37];
  for (i=0;i<36 && *(e+56+2*i)(U16 *);i++)
    name[i]=DiskChar(*(e+56+2*i)(U16 *));
  name[i]=0;
  DiskPrintGUID(e);
  " %s",name;
}

U8 DiskGPT(CBlkDev *bd,U8 *h,I64 want)
{
  I64 table=*(h+72)(I64 *),count=*(h+80)(U32 *),stride=*(h+84)(U32 *);
  I64 lo=*(h+40)(I64 *),hi=*(h+48)(I64 *),i,first,last,blk=-1;
  U8 b[512],*e;
  if (*(h+12)(U32 *)<92 || *(h+12)(U32 *)>512 || *(h+24)(I64 *)!=1 ||
        table<2 || !count || count>16384 || stride<128 || stride>4096 ||
        stride&(stride-1) || lo<2 || lo>hi || hi>=bd->max_blk ||
        table>lo-(count*stride+511)/512) {
    "Invalid or unsupported GPT\n";
    return 0;
  }
  for (i=0;i<count;i++) {
    if (blk!=table+i*stride/512) {
      blk=table+i*stride/512;
      if (!DiskRead(bd,b,blk)) {
        "Unreadable GPT entries\n";
        return 0;
      }
    }
    e=b+(i*stride%512);
    if (*e(I64 *) || *(e+8)(I64 *)) {
      first=*(e+32)(I64 *);
      last=*(e+40)(I64 *);
      if (want<0) {
        "  GPT %d ",i+1;
        DiskGUID(e);
      }
      if (lo<=first<=last<=hi) {
        if (want==i+1) return DiskVolume(bd,i+1,first,last-first+1,want);
        if (want<0) DiskVolume(bd,i+1,first,last-first+1,want);
      } else if (want<0) " invalid extent\n";
    }
  }
  return 0;
}

Bool DiskExtended(I64 pt)
{
  return pt==5 || pt==15 || pt==0x85;
}

U8 DiskMBR(CBlkDev *bd,CMasterBoot *m,I64 want)
{
  I64 hops=0,i,base=0,end=0,cur=0,next,num=5,start,size,pt,found=0;
  do {
    next=0;
    for (i=0;i<4;i++) {
      pt=m->p[i].type;
      start=m->p[i].offset;
      size=m->p[i].size;
      if (pt && start && size) {
        found++;
        if (DiskExtended(pt)) {
          if (!cur && start+size<=bd->max_blk+1) {
            base=start;
            end=start+size;
            next=base;
            if (want<0) "  MBR %d type %02X extended start %d size %d\n",i+1,pt,start,size;
          } else if (cur && cur<base+start<end)
            next=base+start;
        } else {
          if (!cur) num=i+1;
          if (want<0) "  MBR %d type %02X",num,pt;
          if (cur && cur+start+size>end) size=0;
          if (want==num) return DiskVolume(bd,num,cur+start,size,want);
          if (want<0) DiskVolume(bd,num,cur+start,size,want);
          num++;
        }
      }
    }
    if (!cur) num=5;
    cur=next;
  } while (cur && ++hops<=256 && num<261 && DiskRead(bd,m,cur) && m->signature==0xAA55);
  if (!found) {
    if (want<0) "  whole 0";
    return DiskVolume(bd,0,0,bd->max_blk+1,want);
  }
  return 0;
}

U8 DiskScan(CBlkDev *bd,I64 want,I64 blocks=0)
{
  CMasterBoot m;
  U8 h[512];
  CDiskVolume v;
  if (bd->flags&BDF_EJECTED) {
    "  ejected\n";
    return 0;
  }
  if (bd->type==BDT_ATAPI || bd->type==BDT_ISO_FILE_READ || bd->type==BDT_ISO_FILE_WRITE) {
    if (want<0 && blocks) {
      "  image";
      DiskVolume(bd,0,0,blocks,want);
      if (bd->drv_offset) {
        "  embedded";
        DiskVolume(bd,0,bd->drv_offset,blocks-bd->drv_offset,want);
      }
    }
    return 0;
  }
  if (!DiskRead(bd,&m,0)) {
    "  unreadable\n";
    return 0;
  }
  if (bd->max_blk>=1 && DiskRead(bd,h,1) && !MemCmp(h,"EFI PART",8))
    return DiskGPT(bd,h,want);
  MemSet(&v,0,sizeof(CDiskVolume));
  v.size=bd->max_blk+1;
  if (m.signature==0xAA55 && !DiskBoot(&m,&v))
    return DiskMBR(bd,&m,want);
  if (want<0) "  whole 0";
  return DiskVolume(bd,0,0,v.size,want);
}

public U0 DiskRep()
{//Report registered devices, including those without drive letters.
  I64 i,j,blocks;
  CBlkDev *bd;
  U8 model[41],*bus;
  "Disk numbers and partition numbers for Mount(disk,partition)\n"
  "Start, size and free space in 512-byte blocks\n";
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    if (bd->bd_signature==BD_SIGNATURE_VAL) {
      bus=DiskBus(bd,model);
      for (j=0;model[j];j++) model[j]=DiskChar(model[j]);
      blocks=DiskBlocks(bd);
      "Disk %d %s ",i,bus;
      if (*model) "%s ",model;
      if (blocks) "%d blocks (%d MiB)\n",blocks,blocks/2048;
      else "no media or capacity unavailable\n";
      DiskScan(bd,-1,blocks);
    }
  }
}

U0 CDate2Dos(U16 *t,U16 *d,CDate cdt)
{
  CDateStruct ds;
  Date2Struct(&ds,cdt);
  *d=ds.day_of_mon+(ds.mon+(ds.year-1980)<<4)<<5;
  *t=ds.sec>>1+(ds.min+ds.hour<<6)<<5;
}

CDate Dos2CDate(U16 t,U16 d)
{
  CDateStruct ds;
  MemSet(&ds,0,sizeof(CDateStruct));
  ds.day_of_mon=d&0x1F; d=d>>5;
  ds.mon=d&0xF;
  ds.year=d>>4+1980;
  ds.sec=(t&0x1F)*2; t=t>>5;
  ds.min=t&0x3F;
  ds.hour=t>>6;
  return Struct2Date(&ds);
}

U0 FAT32Init(CDrv *dv)
{
  CFAT32Boot br32;
  Bool unlock;
  I64 cnt,f,c;
  try {
    unlock=DrvLock(dv);
    BlkRead(dv,&br32,dv->drv_offset,1);
    dv->fat_bits=FATBits(&br32,dv->size,&cnt);
    if (!dv->fat_bits) {
      dv->fs_type=FSt_UNKNOWN;
    } else {
      dv->fs_type=FSt_FAT32;
      dv->fat_limit=cnt+2;
      if (dv->fat_bits==12 && dv->fat_limit>0xFF0) dv->fat_limit=0xFF0;
      if (dv->fat_bits==16 && dv->fat_limit>0xFFF0) dv->fat_limit=0xFFF0;
      f=br32.old_sects_per_fat;
      if (!f) f=br32.sects_per_fat;
      dv->fat1=dv->drv_offset+br32.reserved_sects;
      dv->fat2=dv->fat1+(br32.copies_of_fat-1)*f;
      dv->spc=br32.sects_per_clus;
      dv->root_blks=br32.max_root_dir_entries/16;
      dv->data_area=dv->fat2+f+dv->root_blks-2*dv->spc;
      dv->root_clus=1; //In-memory fixed root, never a data cluster.
      dv->file_system_info_sect=0;
//With mirroring disabled only the selected copy is authoritative.
      dv->fat_no_mirror=0;
      if (dv->fat_bits==32 && br32.flags&0x80) {
        dv->fat_no_mirror=TRUE;
        if (br32.flags&1) dv->fat1=dv->fat2;
      }
      DrvFATBlkAlloc(dv);
      //Check split words before any ordinary sector flush can copy a torn
      //half over the intact mirror. Leave a disagreement for disk repair.
      if (dv->fat_bits==12 && dv->fat1!=dv->fat2) {
        try {
          for (c=2;c<dv->fat_limit;c++)
            if (((c+c/2)&511)==511) FATEntryRead(dv,c);
        } catch {
          Fs->catch_except=TRUE;
          dv->fs_type=FSt_UNKNOWN;
        }
      }
      Free(dv->fis);
      dv->fis=AMAlloc(BLK_SIZE);
      MemSet(dv->fis,0,BLK_SIZE);
      if (dv->fat_bits==32) {
        dv->root_clus=br32.root_clus;
        if (0<br32.file_system_info_sect<br32.reserved_sects) {
          dv->file_system_info_sect=dv->drv_offset+br32.file_system_info_sect;
          BlkRead(dv,dv->fis,dv->file_system_info_sect,1);
//Never overwrite a reserved sector just because the BPB points to it.
          if (dv->fis->signature1!=0x41615252 || dv->fis->signature2!=0x61417272 ||
                dv->fis->signature3!=0xAA550000) {
            dv->file_system_info_sect=0;
            MemSet(dv->fis,0,BLK_SIZE);
          }
        }
      }
    }
    if (unlock)
      DrvUnlock(dv);
  } catch
    if (unlock)
      DrvUnlock(dv);
}

U0 FAT32Fmt(U8 drv_let,Bool quick=TRUE)
{
  CFAT32Boot *br=CAlloc(BLK_SIZE);
  CFAT32FileInfoSect *fis=CAlloc(BLK_SIZE);
  CDrv *dv=Let2Drv(drv_let);
  I64 i,l;
  if (DrvReadOnlyFS(dv)) {
    Free(br);
    Free(fis);
    return;
  }
  try {
    DrvLock(dv);
    br->jump_and_nop[0]=OC_JMP_REL8;
    br->jump_and_nop[1]=offset(CFAT32Boot.code)-2;
    br->jump_and_nop[2]=OC_NOP;
    br->oem_name[0](I64)='MSWIN4.1';
    br->bytes_per_sect=BLK_SIZE;
    if	  (dv->size<= 500000)
      br->sects_per_clus=1;
    else if (dv->size<=2000000)
      br->sects_per_clus=2;
    else if (dv->size<=6000000)
      br->sects_per_clus=4;
    else if (dv->size<=12000000)
      br->sects_per_clus=8;
    else if (dv->size<=33000000)
      br->sects_per_clus=16;
    else if (dv->size<=67000000)
      br->sects_per_clus=32;
    else
      br->sects_per_clus=64;

    br->reserved_sects=32;
    br->copies_of_fat=2;
    br->media_desc=0xF8;
    br->sects=dv->size;
    l=(br->sects/br->sects_per_clus+129)/128;
    br->sects_per_fat=l;
    br->root_clus=2;
    br->file_system_info_sect=1;
    br->log_drv_num=0x80;
    br->ext_signature=0x29;
    br->serial_num=RandU32;
    MemCpy(br->vol_name,"NO NAME    ",11);
    br->fat_name[0](I64)='FAT32   ';
    br->signature=0xAA55;
    if (dv->size>0xFFFFFFFF || FATBits(br,dv->size)!=32) {
      PrintErr("Volume size unsuitable for FAT32\n");
      DrvUnlock(dv);
      Free(br);
      Free(fis);
      return;
    }
    if (dv->drv_offset) DrvTypeSet(drv_let,FSt_FAT32);
    fis->signature1='RRaA';
    fis->signature2='rrAa';
    fis->free_clus=-1;
    fis->most_recently_alloced=0;
    fis->signature3=0xAA550000;

    if (quick)
      i=br->reserved_sects+2*l+4*br->sects_per_clus;
    else
      i=dv->size;
    BlkWriteZero(dv,dv->drv_offset,i);

    BlkWrite(dv,fis,dv->drv_offset+br->file_system_info_sect,1);
    BlkWrite(dv,br,dv->drv_offset,1);
    MemSet(fis,0,BLK_SIZE);
    fis(U32 *)[0]=0x0FFFFFF8;
    fis(U32 *)[1]=fis(U32 *)[2]=0x0FFFFFFF;
    BlkWrite(dv,fis,dv->drv_offset+br->reserved_sects,1);
    BlkWrite(dv,fis,dv->drv_offset+br->reserved_sects+l,1);
    FAT32Init(dv);
    DrvUnlock(dv);
  } catch
    DrvUnlock(dv);
  Free(br);
  Free(fis);
}

Bool FATNameTo(U8 *dst,U8 *src)
{
  I64 i;
  MemSet(dst,CH_SPACE,11);
  if (!FileNameChk(src))
    return FALSE;
  if (!StrCmp(src,"..")) {
    *dst='.';
    dst[1]='.';
    return TRUE;
  } else if (!StrCmp(src,".")) {
    *dst='.';
    return TRUE;
  }
  i=0;
  while (*src && *src!='.') {
    if (i<8 && *src!=' ') dst[i++]=ToUpper(*src);
    src++;
  }
  if (!i) dst[0]='_';
  i=8;
  while (*src) {
    if (*src=='.') {
      i=8;
      MemSet(dst+8,CH_SPACE,3);
    } else if (i<11 && *src!=' ')
      dst[i++]=ToUpper(*src);
    src++;
  }
  for (i=0;i<11;i++)
    if (StrOcc("+,;=[]",dst[i])) dst[i]='_';
  if (*dst==0xE5) *dst=5;	//E5 in the first place means deleted. FAT's rule: write 05
  return TRUE;
}

I64 FATNameXSum(U8 *src)
{
  I64 i,res=0;
  for (i=0;i<11;i++)
    if (res&1)
      res.u8[0]=0x80+res>>1+*src++;
    else
      res.u8[0]=res>>1+*src++;
  return res;
}

Bool FATFromName(U8 *dst,U8 *src)
{
  I64 i,j,k=0;
  for (j=7;j>=0 && src[j]==CH_SPACE;j--);
  for(i=0;i<=j;i++)
    dst[k++]=src[i];
  if (*src==5) *dst=0xE5;
  for (j=10;j>=8 && src[j]==CH_SPACE;j--);
  if (*src!='.' && j!=7)
    dst[k++]='.';
  for(i=8;i<=j;i++)
    dst[k++]=src[i];
  dst[k++]=0;
  return FileNameChk(dst);
}

U8 fat_long_name_map[13]={
  offset(CFAT32DirEntryLong.name1),
  offset(CFAT32DirEntryLong.name1)+2,
  offset(CFAT32DirEntryLong.name1)+4,
  offset(CFAT32DirEntryLong.name1)+6,
  offset(CFAT32DirEntryLong.name1)+8,
  offset(CFAT32DirEntryLong.name2),
  offset(CFAT32DirEntryLong.name2)+2,
  offset(CFAT32DirEntryLong.name2)+4,
  offset(CFAT32DirEntryLong.name2)+6,
  offset(CFAT32DirEntryLong.name2)+8,
  offset(CFAT32DirEntryLong.name2)+10,
  offset(CFAT32DirEntryLong.name3),
  offset(CFAT32DirEntryLong.name3)+2
};

Bool DirLongNameFill(CDirEntry *tmpde,CFAT32DirEntryLong *de,I64 *xsum)
{
  I64 i;
  U8 *ptr=de;
  if (de->ord&0x40) {
    MemSet(tmpde,0,sizeof(CDirEntry));
    *xsum=de->xsum;
  } else if (de->type || de->zero || de->xsum!=*xsum) {
    MemSet(tmpde,0,sizeof(CDirEntry));
    *xsum=-1;
    return FALSE;
  }
  i=((de->ord&0x3F)-1)*13;
  if (i<0 || i>=CDIR_FILENAME_LEN-1) {
    *xsum=-1;
    return FALSE;
  }
  for (;i<CDIR_FILENAME_LEN-1;i++) {
//A letter has 16 bits, ours have 8. Cut to 8, a Russian name can become "/" or that of another
//file, and deleting it deletes what isn't meant. Use the short name.
    if (ptr[fat_long_name_map[i%13]+1]) {
      MemSet(tmpde,0,sizeof(CDirEntry));
      *xsum=-1;
      return FALSE;
    }
    if (!(tmpde->name[i]=ptr[fat_long_name_map[i%13]])) return TRUE; //0xFFFF filler follows
    if (i%13==12) return TRUE;
  }
  if (ptr[fat_long_name_map[i%13]] || ptr[fat_long_name_map[i%13]+1]) {//Too long for CDirEntry: use the short name
    MemSet(tmpde,0,sizeof(CDirEntry));
    *xsum=-1;
    return FALSE;
  }
  return TRUE;
}

Bool FATNameSafe(U8 *st)
{//A name from the disk. "/" and ".." would lead to another folder, "~" to Home, and Cd drops
//spaces at both ends: deleting such a folder would delete another one.
  if (!FileNameChk(st) || !StrCmp(st,".") || !StrCmp(st,"..") || !StrCmp(st,"~") || *st==CH_SPACE ||
	st[StrLen(st)-1]==CH_SPACE) return FALSE;
  return TRUE;
}

Bool FAT32CDirFill(CDirEntry *tmpde,
	CFAT32DirEntry *de,CDate _local_time_offset)
{
  Bool res,ext=FALSE;
  U8 *ptr;
  if (*tmpde->name && !FATNameSafe(tmpde->name)) MemSet(tmpde->name,0,CDIR_FILENAME_LEN); //Use the short one
  if (*tmpde->name)
    res=TRUE;
  else {
    res=FATFromName(tmpde->name,de->name);
    if (!StrCmp(tmpde->name,"~")) StrCpy(tmpde->name,"(tilde) ~"); //9 letters: no other file's short name
    //Windows, Linux and mtools keep an all-lowercase short name ("etc", "readme.txt") as
    //capitals plus a flag: 0x08 lowercase name, 0x10 lowercase extension.
    if (de->NTres&0x18)
      for (ptr=tmpde->name;*ptr;ptr++) {
	if (*ptr=='.' && ptr!=tmpde->name)
	  ext=TRUE;
	else if ('A'<=*ptr<='Z' && (ext && de->NTres&0x10 || !ext && de->NTres&0x08))
	  *ptr+='a'-'A';
      }
  }
  tmpde->clus=de->clus_lo+de->clus_hi<<16;
  tmpde->size=de->size;
  tmpde->attr=de->attr;
  tmpde->datetime=Dos2CDate(de->WrtTime,de->WrtDate)-_local_time_offset;
  return res;
}

Bool FATNameLost(U8 *short_name,U8 *name)
{//Is the short name another one than name, by more than capitals? Then a file can really be called like that.
  U8 buf[16];
  FATFromName(buf,short_name);
  return StrICmp(buf,name)!=0;
}

U0 FATTailSet(U8 *dst,U8 *base,I64 n)
{//ABCDEFGH becomes ABCDEF~1
  I64 i,j;
  MemCpy(dst,base,11);
  for (i=7;n && i;i--) {
    dst[i]='0'+n%10;
    n/=10;
  }
  dst[i]='~';
  for (j=0;j<i;j++)
    if (dst[j]==CH_SPACE) dst[j]='_';
}

I64 FATTail(U8 *src,U8 *base)
{//The number, if src is what FATTailSet makes of base. Else 0.
  I64 i,n=0,m=1;
  U8 buf[11];
  for (i=7;i>1 && '0'<=src[i]<='9';i--) {
    n+=(src[i]-'0')*m;
    m*=10;
  }
  if (!n || src[i]!='~') return 0;
  FATTailSet(buf,base,n);
  if (MemCmp(buf,src,11)) return 0;
  return n;
}

Bool FAT32DirFill(CFAT32DirEntry *de,
	CDirEntry *tmpde,I64 *_de_cnt,CDate _local_time_offset,Bool long_name=FALSE)
{//Up to three long-name slots followed by the short entry. long_name: also if the short one is enough.
  I64 de_cnt=0,i,j,l,len=StrLen(tmpde->name);
  U8 dname[16],short_name[11],*ptr;
  CFAT32DirEntryLong *ld=de;
  if (!FATNameTo(short_name,tmpde->name)) return FALSE;
  FATFromName(dname,short_name);
  if (long_name || StrCmp(dname,tmpde->name)) de_cnt=(len+12)/13;
  MemSet(de,0,(de_cnt+1)*sizeof(CFAT32DirEntry));
  for (i=0;i<de_cnt;i++) {
    ptr=&ld[i];
    ld[i].attr=RS_ATTR_LONG_NAME;
    ld[i].xsum=FATNameXSum(short_name);
    ld[i].ord=de_cnt-i;
    if (!i) ld[i].ord|=0x40;
    for (j=0;j<13;j++) {
      l=(de_cnt-i-1)*13+j;
      if (l>len)
        ptr[fat_long_name_map[j]](U16)=0xFFFF;
      else
        ptr[fat_long_name_map[j]]=tmpde->name[l];
    }
  }
  MemCpy(de[de_cnt].name,short_name,11);
  de[de_cnt].clus_lo=tmpde->clus.u16[0];
  de[de_cnt].clus_hi=tmpde->clus.u16[1];
  if (!(tmpde->attr&RS_ATTR_DIR))
    de[de_cnt].size=tmpde->size;
  de[de_cnt].attr=tmpde->attr;
  if (!tmpde->datetime)
    tmpde->datetime=Now;
  CDate2Dos(&de[de_cnt].WrtTime,&de[de_cnt].WrtDate,
	tmpde->datetime+_local_time_offset);
  if (_de_cnt)
    *_de_cnt=de_cnt+1;
  return TRUE;
}

I64 FATReadAhead(CDrv *dv,I64 fast,I64 next)
{//Two links for each one read. A meeting before end of chain means a loop.
  if (fast!=INVALID_CLUS) {
    fast=ClusNumNext(dv,fast,2);
    if (fast!=INVALID_CLUS && fast==next) throw('Drv');
  }
  return fast;
}

//One sector at a time, including the last (possibly full) sector of a
//fixed root. Only subdirectories and the FAT32 root can extend a chain.
class CFATCursor
{
  I64 c,blk,left,remaining,fast;
  CFAT32DirEntry de[16];
};

U0 FATDirStart(CDrv *dv,CFATCursor *d,I64 c)
{
  d->fast=d->c=c;
  d->blk=Clus2Blk(dv,c);
  d->left=dv->spc;
  if (c==1) d->left=dv->root_blks;
  d->remaining=dv->fat_limit;
  BlkRead(dv,d->de,d->blk,1);
}

U0 FATDirDots(CDrv *dv,CFAT32DirEntry *buf,I64 first,I64 parent)
{//Both entries must be in the initial write. The root parent is encoded as zero.
  CDirEntry de;
  MemSet(&de,0,sizeof(CDirEntry));
  de.attr=RS_ATTR_DIR;
  de.datetime=Now;
  *de.name='.';
  de.clus=first;
  FAT32DirFill(buf,&de,NULL,dv->fat32_local_time_offset);
  de.name[1]='.';
  if (parent==dv->root_clus) parent=0;
  de.clus=parent;
  FAT32DirFill(&buf[1],&de,NULL,dv->fat32_local_time_offset);
}

Bool FATDirNext(CDrv *dv,CFATCursor *d,Bool grow=FALSE)
{
  I64 c;
  if (d->left>1) {
    d->left--;
    d->blk++;
  } else {
    if (d->c==1) return FALSE;
    if (--d->remaining<=0) throw('Drv');
    c=ClusNumNext(dv,d->c);
    d->fast=FATReadAhead(dv,d->fast,c);
    if (c==INVALID_CLUS) {
      if (!grow) return FALSE;
//Empty it before it's linked, or a power cut leaves old data in the folder. BlkWriteZero flushes.
      c=ClusAlloc(dv,0,1);
      BlkWriteZero(dv,Clus2Blk(dv,c),dv->spc);
      FATEntry(dv,d->c,c);
      DrvFATBlkClean(dv);
    }
    d->c=c;
    d->blk=Clus2Blk(dv,c);
    d->left=dv->spc;
  }
  BlkRead(dv,d->de,d->blk,1);
  return TRUE;
}

//Two systems on C (docs/UPDATE-SWAP.md): folder System is A, folder SystemB is B. While B
//runs, the name System in C's root folder means SystemB, for everything that looks a name
//up: paths, Cd and #include. SystemA always means the real folder System, for the updater.
//A list of the root folder shows the names as they are on the disk.
//There is one Logs folder, in the real folder System, for both: the log of a failed trial of B
//must be there when A is back (docs/LOGGING.md). So Logs in SystemB means that one while B runs.
CDrv *slot_dv=NULL;	//The drive with the two systems, NULL if there is only one
Bool slot_b=FALSE;	//B is the one that runs

U0 SlotUse(U8 drv_let,Bool b)
{//From here on DRV_LET's System is A, or B.
  slot_b=b;
  slot_dv=Let2Drv(drv_let);
}

U0 SlotName(U8 *dname)
{//DNAME is looked for in slot_dv's root folder.
  if (!StrICmp(dname,"SystemA"))
    StrCpy(dname,"System");
  else if (slot_b && !StrICmp(dname,"System"))
    StrCpy(dname,"SystemB");
}

extern Bool FATLookup(CDrv *dv,I64 cur_dir_clus,
        U8 *name,CDirEntry *_res,I64 fuf_flags,I64 *slot);

I64 SlotLogs(I64 cur_dir_clus)
{//Logs is looked for in a folder of slot_dv while B runs. In which folder is it?
  CDirEntry de;
  if (FATLookup(slot_dv,slot_dv->root_clus,"SystemB",&de,FUF_JUST_DIRS,NULL) &&
	de.clus==cur_dir_clus &&
	FATLookup(slot_dv,slot_dv->root_clus,"SystemA",&de,FUF_JUST_DIRS,NULL))
    return de.clus;
  return cur_dir_clus;
}

Bool FATLookup(CDrv *dv,I64 cur_dir_clus,
        U8 *name,CDirEntry *_res,I64 fuf_flags,I64 *slot)
{//$LK,"FUF_JUST_DIRS",A="MN:FUF_JUST_DIRS"$, $LK,"FUF_JUST_FILES",A="MN:FUF_JUST_FILES"$
//FAT keeps capitals but doesn't tell them apart: without an exact match, a name with other
//capitals is the file. _res has the name as it is on the disk.
  Bool res=FALSE,unlock,other=FALSE;
  CFATCursor d;
  CDirEntry other_de;
  CFAT32DirEntry *buf=d.de;
  I64 xsum=0,attr,cur_dir_entry;
  U8 dname[CDIR_FILENAME_LEN],ch;
  CDirEntry long_name;
  if (fuf_flags&~FUG_FILE_FIND)
    throw('FUF');
  MemSet(_res,0,sizeof(CDirEntry));
  MemSet(&long_name,0,sizeof(CDirEntry));
  DrvChk(dv);
  if (dv->fs_type!=FSt_FAT32)
    PrintErr("Not FAT Drv\n");
  else if (!CFileNameTo(dname,name))
    PrintErr("Invalid FileName: \"%Q\".\n",name);
  else {
    if (slot_dv && dv==slot_dv && cur_dir_clus==dv->root_clus)
      SlotName(dname);
    else if (slot_b && dv==slot_dv && !StrICmp(dname,"Logs"))
      cur_dir_clus=SlotLogs(cur_dir_clus);
    try {
      unlock=DrvLock(dv);
      FATDirStart(dv,&d,cur_dir_clus);
      cur_dir_entry=0;
      while (ch=*buf[cur_dir_entry].name) {
	attr=buf[cur_dir_entry].attr;
	if (ch!=0xE5) {
	  if (attr&RS_ATTR_LONG_NAME_MASK==RS_ATTR_LONG_NAME)
	    DirLongNameFill(&long_name,&buf[cur_dir_entry],&xsum);
	  else {
	    if (!(attr&RS_ATTR_VOL_ID)) {
	      if (xsum==FATNameXSum(buf[cur_dir_entry].name))
		MemCpy(_res,&long_name,sizeof(CDirEntry));
	      else
		MemSet(_res,0,sizeof(CDirEntry));
	      if (!(fuf_flags&FUF_JUST_DIRS && !(attr & RS_ATTR_DIR)) &&
		    !(fuf_flags&FUF_JUST_FILES && attr & RS_ATTR_DIR) &&
		    FAT32CDirFill(_res,&buf[cur_dir_entry],
		    dv->fat32_local_time_offset) &&
		    !StrICmp(dname,_res->name)) {
		if (dv->root_blks) _res->clus=buf[cur_dir_entry].clus_lo;
                if (slot && (!other || !StrCmp(dname,_res->name)))
                  *slot=(d.blk-dv->drv_offset)*16+cur_dir_entry;
		if (!StrCmp(dname,_res->name)) {
		  res=TRUE;
		  goto fff_done;
		}
		if (!other) {
		  MemCpy(&other_de,_res,sizeof(CDirEntry));
		  other=TRUE;
		}
	      }
	    }
	    MemSet(&long_name,0,sizeof(CDirEntry));
	  }
	} else
	  MemSet(&long_name,0,sizeof(CDirEntry));
	if (++cur_dir_entry==16) {
          if (!FATDirNext(dv,&d)) break;
          cur_dir_entry=0;
        }
      }
      if (other) {
	MemCpy(_res,&other_de,sizeof(CDirEntry));
	res=TRUE;
      } else
	MemSet(_res,0,sizeof(CDirEntry));
fff_done:
      if (unlock)
	DrvUnlock(dv);
    } catch
      if (unlock)
	DrvUnlock(dv);
  }
  return res;
}

Bool FAT32FileFind(CDrv *dv,I64 cur_dir_clus,
        U8 *name,CDirEntry *_res,I64 fuf_flags=0)
{
  return FATLookup(dv,cur_dir_clus,name,_res,fuf_flags,NULL);
}

Bool FAT32Hide(CDrv *dv,U8 *cur_dir,U8 *name,Bool on)
{//Only this one bit of the entry changes. Not its date either.
  CDirEntry de;
  CFAT32DirEntry sector[16],*e;
  I64 slot,blk,c;
  Bool res=FALSE,unlock=FALSE;
  if (dv->fat_no_mirror) return FALSE;
  try {
    unlock=DrvLock(dv);
    c=Name2DirClus(dv,cur_dir);
    if (FATLookup(dv,c,name,&de,0,&slot)) {
      blk=dv->drv_offset+slot/16;
      BlkRead(dv,sector,blk,1);
      e=&sector[slot&15];
      if (ToBool(e->attr&RS_ATTR_HIDDEN)!=on) {
	e->attr^=RS_ATTR_HIDDEN;
	BlkWrite(dv,sector,blk,1);
      }
      res=TRUE;
    }
    if (unlock) DrvUnlock(dv);
  } catch
    if (unlock) DrvUnlock(dv);
  return res;
}

U8 *FAT32FileRead(CDrv *dv,U8 *cur_dir,U8 *filename,I64 *_size,I64 *_attr)
{
  U8 *buf=NULL;
  CDirEntry de;
  I64 c,blk_cnt,cur_dir_clus,fast,left;
  Bool unlock=FALSE;
  DrvChk(dv);
  *_size=0;
  *_attr=0;
  if (dv->fs_type!=FSt_FAT32)
    PrintErr("Not FAT Drv\n");
  else
    try {
      unlock=DrvLock(dv);
      cur_dir_clus=Name2DirClus(dv,cur_dir);
      if (FAT32FileFind(dv,cur_dir_clus,filename,&de,FUF_JUST_FILES)) {
	blk_cnt=(de.size+BLK_SIZE-1)>>BLK_SIZE_BITS;
//Validate before allocating from an untrusted size. Empty files need no cluster.
        if (blk_cnt>(dv->fat_limit-2)*dv->spc) throw('Drv');
        fast=c=de.clus;
        for (left=blk_cnt;left>0;left-=dv->spc) {
          if (!FATDataClus(dv,c)) throw('Drv');
          c=ClusNumNext(dv,c);
          fast=FATReadAhead(dv,fast,c);
        }
        buf=MAlloc((blk_cnt<<BLK_SIZE_BITS)+1);
        if (blk_cnt) ClusBlkRead(dv,buf,de.clus,blk_cnt);
	buf[de.size]=0; //Terminate
	*_size=de.size;
	*_attr=FileAttr(de.name,de.attr);
      }
      if (unlock) DrvUnlock(dv);
    } catch {
      if (unlock) DrvUnlock(dv);
      Free(buf);
    }
  return buf;
}

Bool FAT32Cd(U8 *name,I64 cur_dir_clus)
{
  CDirEntry de;
  if (Fs->cur_dv->fs_type!=FSt_FAT32)
    PrintErr("Not FAT Drv\n");
  else if (FAT32FileFind(Fs->cur_dv,cur_dir_clus,name,&de,FUF_JUST_DIRS))
    return TRUE;
  else
    PrintErr("File not found: \"%Q\".\n",name);
  return FALSE;
}

U0 FATCountForget(CDrv *dv)
{//FSInfo's number of free clusters can't be kept right in a power cut. "Unknown" must be on the disk
//before the table changes. Once for each drive that another system wrote to: it stays unknown.
  I64 old=dv->fis->free_clus;
  if (!dv->file_system_info_sect || old==0xFFFFFFFF) return;
  dv->fis->free_clus=-1;
  try
    BlkWrite(dv,dv->fis,dv->file_system_info_sect,1);
  catch
    dv->fis->free_clus=old;	//The next change tries it again
}

U0 FAT32FreeClus(CDrv *dv,I64 c)
{//No name may lead to these clusters any more, on the disk. Without a flush: what a power cut takes
//from this is lost room, and no file. That is so on purpose, for new chains too (FATReserve), as each flush
//costs time on a stick: after a cut, chains that no name leads to may end in free clusters, and there the two
//copies of the table may differ. For every chain with a name both copies are right, as far as its data go.
  Bool unlock,unlock_break;
  DrvChk(dv);
  if (dv->fat_no_mirror) return;
  if (dv->fs_type!=FSt_FAT32 || !FATDataClus(dv,c)) return;
  try {
    unlock_break=BreakLock;
    unlock=DrvLock(dv);
    FATCountForget(dv);
    while (FATDataClus(dv,c))
      c=FATEntry(dv,c,0);
    DrvFATBlkClean(dv);
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  } catch {
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  }
}

Bool FAT32ShortenClus(CDrv *dv,I64 c,I64 keep)
{//A file that starts at c keeps its first clusters, the rest is free again. TRUE if there was a rest.
//First write the smaller size into the file's entry: a power cut in between then leaves a
//chain that is too long, never a file with a piece missing.
  I64 next=0;
  Bool unlock,unlock_break;
  DrvChk(dv);
  if (dv->fat_no_mirror || dv->fs_type!=FSt_FAT32 || keep<1) return FALSE;
  try {
    unlock_break=BreakLock;
    unlock=DrvLock(dv);
    while (--keep && FATDataClus(dv,c))
      c=FATEntry(dv,c);
    if (FATDataClus(dv,c)) {
      next=FATEntry(dv,c);
      if (FATDataClus(dv,next)) {
	FATEntry(dv,c,0x0FFFFFFF);
	DrvFATBlkClean(dv);
	DrvFlush(dv);	//The new end is on the disk before anything is free
	FAT32FreeClus(dv,next);
      } else
	next=0;
    }
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  } catch {
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  }
  return next!=0;
}

public Bool DrvRoom(U8 drv_let,I64 blks)
{//Are this many blocks free? It stops counting when there are enough: on most drives after a moment.
//A full, large drive takes long, so the drive is free for others in between. TRUE: also if it can't tell.
  CDrv *dv=Let2Drv(drv_let,FALSE);
  I64 i=2,j,n;
  Bool unlock;
  if (!dv || dv->fs_type!=FSt_FAT32) return TRUE;
  blks=(blks+dv->spc-1)/dv->spc;
  j=dv->fis->most_recently_alloced+1;
  while (i<dv->fat_limit && blks>0) {
    unlock=FALSE;
    try {
      unlock=DrvLock(dv);
      for (n=0;n<4096 && i<dv->fat_limit && blks>0;n++) {
	if (!FATDataClus(dv,j)) j=2;
	if (!FATEntry(dv,j++)) blks--;
	i++;
      }
      if (unlock) DrvUnlock(dv);
    } catch
      if (unlock) DrvUnlock(dv);
    Yield;
  }
  return blks<=0;
}

I64 FATBlkOf(CDrv *dv,I64 c)
{//Which block of the table holds cluster c's link?
  return (c*dv->fat_bits)>>(BLK_SIZE_BITS+3);
}

I64 FATReserve(CDrv *dv,I64 c,I64 cnt,Bool contiguous)
{//Check capacity before touching the chain. Never wrap a contiguous run.
  I64 start,j,i,found=0,first=0,next=0x0FFFFFFF;
  U32 *chain;
  Bool unlock,unlock_break;
  if (dv->fat_no_mirror) throw('Drv');
  if (cnt<=0) return 0x0FFFFFFF;
  if (cnt>dv->fat_limit-2) throw('Drv');
  chain=MAlloc(cnt*sizeof(U32));
  try {
    unlock_break=BreakLock;
    unlock=DrvLock(dv);
    start=dv->fis->most_recently_alloced+1;
    if (contiguous || !FATDataClus(dv,start)) start=2;
    j=start;
    for (i=2;i<dv->fat_limit && found<cnt;i++) {
      if (!FATEntry(dv,j))
        found++;
      else if (contiguous)
        found=0;
      j++;
      if (j==dv->fat_limit && !contiguous) j=2;
    }
    if (found<cnt) throw('Drv');
    FATCountForget(dv);
    if (contiguous) start=j-cnt;
    j=start;
    i=0;
    while (i<cnt) {
      if (!FATEntry(dv,j))
        chain[i++]=j;
      if (++j==dv->fat_limit) j=2;
    }
    first=chain[0];
//Backwards, and the old end last. The FAT goes to the disk sector by sector, so
//the other way round a power cut can leave a link to a cluster that is still free.
//A new chain has no name yet, so its sectors need no order. A chain that exists does.
    for (i=cnt-1;i>=0;i--) {
      FATEntry(dv,chain[i],next);
      next=chain[i];
    }
    if (c) {
      for (i=0;i<cnt && dv->fat_bits!=12 && FATBlkOf(dv,chain[i])==FATBlkOf(dv,c);i++);
      if (i<cnt) {//Not all in one block. What is in the same one as the old end goes out together with it
	if (dv->fat_bits==12 || FATBlkOf(dv,c)!=dv->cur_fat_blk_num) DrvFATBlkClean(dv);
	DrvFlush(dv);
      }
      FATEntry(dv,c,first);
    }
    DrvFATBlkClean(dv);
    dv->fis->most_recently_alloced=chain[cnt-1];
    if (dv->file_system_info_sect)
      BlkWriteLater(dv,dv->fis,dv->file_system_info_sect,1);
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  } catch {
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
    Free(chain);
  }
  Free(chain);
  return first;
}

I64 FAT32AllocClus(CDrv *dv,I64 c,I64 cnt)
{
  return FATReserve(dv,c,cnt,FALSE);
}

I64 FAT32AllocContiguousClus(CDrv *dv,I64 cnt)
{
  return FATReserve(dv,0,cnt,TRUE);
}

//During a move each short entry points to the other. Use an impossible
//creation fraction (valid values are 0..199) and a volume-relative sector.
//CalicOS normally leaves creation time blank. Modification time stays intact.
U0 FATMoveMark(CFAT32DirEntry *e,I64 slot)
{
  e->CrtTimeTenth=0xE0|(slot&15);
  e->CrtTime(U32)=slot/16;
}

Bool FATMoveShared(CDrv *dv,CFAT32DirEntry *e)
{//Called under the drive lock before deleting, replacing or moving again.
  CFAT32DirEntry sector[16],*peer;
  I64 blk=e->CrtTime(U32);
  if (e->CrtTimeTenth>>4!=14 || blk>=dv->size) return FALSE;
  BlkRead(dv,sector,dv->drv_offset+blk,1);
  peer=&sector[e->CrtTimeTenth&15];
  return *peer->name && *peer->name!=0xE5 && !(peer->attr&RS_ATTR_VOL_ID) &&
         peer->clus_lo==e->clus_lo && peer->clus_hi==e->clus_hi;
}

Bool FAT32DirNew(CDrv *dv,U8 *cur_dir,CDirEntry *tmpde,Bool free_old_chain,Bool keep=FALSE,Bool later=FALSE)
{//keep: tmpde's clusters belong to a file that exists. Don't free them if this fails. So do they without
//free_old_chain. later: if only size and time of a file change, it waits for the caller's DrvFlush.
  CFATCursor d;
  CFAT32DirEntry de[4],*e,sector[16];
  CFAT32DirEntryLong *ld=de;
  I64 i,j,n,run,blks[4],slots[4],xsum,c,old,alias=0,most,other_blk=0,other_slot=0;
  U8 base[11];
  Bool unlock,unlock_break,end,collision,extend,written=FALSE,own=FALSE,mine=free_old_chain && !keep;
  CDirEntry name;
  if (dv->fat_no_mirror) return FALSE;
  if (!FAT32DirFill(de,tmpde,&n,dv->fat32_local_time_offset))
    throw('File');
  MemCpy(base,de[n-1].name,11);
  //A long name's short one has a number, always. Without it, it would be the name of another file.
  if (FATNameLost(base,tmpde->name)) {
    FATTailSet(de[n-1].name,base,++alias);
    for (i=0;i<n-1;i++) ld[i].xsum=FATNameXSum(de[n-1].name);
  }
  if (!(tmpde->attr&RS_ATTR_DIR) && tmpde->size>0xFFFFFFFF) {
    if (mine) FAT32FreeClus(dv,tmpde->clus);
    PrintErr("Too large for FAT: 4 GB or more\n");
    return FALSE;
  }
  try {
    unlock_break=BreakLock;
    unlock=DrvLock(dv);
    c=Name2DirClus(dv,cur_dir);
    do {
      FATDirStart(dv,&d,c);
      run=xsum=most=0;
      extend=collision=end=FALSE;
      MemSet(&name,0,sizeof(CDirEntry));
      do {
        for (i=0;i<16;i++) {
          e=&d.de[i];
          if (!*e->name) end=TRUE;
          if (end || *e->name==0xE5) {
            if (run<n) {
              if (end) extend=TRUE;
              blks[run]=d.blk;
              slots[run++]=i;
            }
            MemSet(&name,0,sizeof(CDirEntry));
          } else {
            if (run<n) run=0;
            if ((e->attr&RS_ATTR_LONG_NAME_MASK)==RS_ATTR_LONG_NAME)
              DirLongNameFill(&name,e,&xsum);
            else {
              if (!(e->attr&RS_ATTR_VOL_ID)) {//The drive's own name is no file
                if (!MemCmp(e->name,de[n-1].name,11)) collision=TRUE;
                most=MaxI64(most,FATTail(e->name,base));
              }
              if (xsum!=FATNameXSum(e->name)) MemSet(&name,0,sizeof(CDirEntry));
              if (!(e->attr&RS_ATTR_VOL_ID) &&
                  FAT32CDirFill(&name,e,dv->fat32_local_time_offset) &&
                  !StrICmp(name.name,tmpde->name)) {
                if (StrCmp(name.name,tmpde->name)) {
                  //Other capitals: the same file for FAT, but look for an exact match first.
                  if (!other_blk) {
                    other_blk=d.blk;
                    other_slot=i;
                  }
                  goto new_next;
                }
new_replace:
                if (keep) goto new_done; //Never overwrite a racing destination.
                if ((e->attr^de[n-1].attr)&RS_ATTR_DIR) {//Never a file for a folder, or the reverse
                  if (mine && e->clus_lo+e->clus_hi<<16!=tmpde->clus)
                    FAT32FreeClus(dv,tmpde->clus);
                  PrintErr("A folder or file of that name is there already\n");
                  goto new_done;
                }
                //Keep the existing name, alias, checksum and NT lowercase flags.
                old=e->clus_lo+e->clus_hi<<16;
                if (dv->root_blks) old=e->clus_lo;
                if (free_old_chain && old!=tmpde->clus && FATMoveShared(dv,e))
                  free_old_chain=FALSE;
                e->clus_lo=de[n-1].clus_lo;
                e->clus_hi=de[n-1].clus_hi;
                e->size=de[n-1].size;
                e->attr=de[n-1].attr|e->attr&RS_ATTR_HIDDEN;	//Saving doesn't show it again: FileHide does
                e->WrtTime=de[n-1].WrtTime;
                e->WrtDate=de[n-1].WrtDate;
                if (later && old==tmpde->clus)
                  BlkWriteLater(dv,d.de,d.blk,1);
                else
                  BlkWrite(dv,d.de,d.blk,1);
                if (free_old_chain && old!=tmpde->clus) FAT32FreeClus(dv,old);
                written=TRUE;
                goto new_done;
              }
new_next:
              MemSet(&name,0,sizeof(CDirEntry));
            }
          }
        }
      } while (!end && FATDirNext(dv,&d));
      if (other_blk) {
        d.blk=other_blk;
        BlkRead(dv,d.de,d.blk,1);
        e=&d.de[other_slot];
        goto new_replace;
      }
      if (collision) {
        if (n==1) //On a disk from before: this name is the short one of a long name. Write it as a long one too.
          FAT32DirFill(de,tmpde,&n,dv->fat32_local_time_offset,TRUE);
        if (most<999999) alias=most+1; //None has that, so this is the last time through
        else if (++alias>999999) {
          if (mine) FAT32FreeClus(dv,tmpde->clus);
          PrintErr("Short name already in use\n");
          goto new_done;
        }
        FATTailSet(de[n-1].name,base,alias);
        for (i=0;i<n-1;i++) ld[i].xsum=FATNameXSum(de[n-1].name);
      }
    } while (collision);
    if (run<n) {
      own=mine;	//The folder can't grow on a full disk: give the file's room back
      if (!FATDirNext(dv,&d,TRUE)) {
        own=FALSE;
        if (mine) FAT32FreeClus(dv,tmpde->clus);
        PrintErr("FAT root directory full\n");
        goto new_done;
      }
      own=FALSE;
      extend=TRUE;
      for (i=0;run<n;i++) {
        blks[run]=d.blk;
        slots[run++]=i;
      }
    }
    //Bytes following a zero entry need not be empty. Move the terminator
    //before making the new slots visible, without growing a full directory.
    if (extend) {
      //A long name may expose the next sector before its short entry
      //is written. Hide stale bytes there while the first sector changes.
      if (blks[0]!=blks[n-1] && *d.de[0].name) {
        *d.de[0].name=0;
        BlkWrite(dv,d.de,d.blk,1);
      }
      i=slots[n-1]+1;
      if (i==16 && FATDirNext(dv,&d)) i=0;
      if (i<16 && *d.de[i].name) {
        *d.de[i].name=0;
        BlkWrite(dv,d.de,d.blk,1);
      }
    }
    if (keep && tmpde->clus) {
      //Mark the source first. A cut before publication leaves just that
      //name. Once both are visible, either can safely be removed first.
      i=tmpde->user_data;
      j=dv->drv_offset+i/16;
      BlkRead(dv,sector,j,1);
      e=&sector[i&15];
      if (FATMoveShared(dv,e)) goto new_done;
      tmpde->user_data2=(blks[n-1]-dv->drv_offset)*16+slots[n-1];
      FATMoveMark(e,tmpde->user_data2);
      BlkWrite(dv,sector,j,1);
      FATMoveMark(&de[n-1],i);
    }
    i=0;
    while (i<n) {
      j=blks[i];
      BlkRead(dv,sector,j,1);
      do {
        MemCpy(&sector[slots[i]],&de[i],sizeof(CFAT32DirEntry));
        i++;
      } while (i<n && blks[i]==j);
      BlkWrite(dv,sector,j,1);
    }
    written=TRUE;
new_done:
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  } catch {
    if (own) {
      own=FALSE;	//Once: an exception in here runs it again
      FAT32FreeClus(dv,tmpde->clus);
    }
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  }
  return written;
}

I64 FAT32FilesDel(CDrv *dv,U8 *cur_dir,U8 *files_find_mask,I64 fuf_flags,
                     Bool del_dir,Bool print_msg,Bool keep=FALSE)
{//keep: remove only the names. Another entry has the clusters now.
  CFATCursor d;
  CFAT32DirEntry *e,prev[16];
  CFAT32DirEntryLong *le;
  I64 i,j,k,res=0,xsum=0,sum=0,last=0,last2=0,parts=0,all=0,n,gone[16];
  Bool unlock_break,unlock,end=FALSE;
  CDirEntry name;
  if (dv->fat_no_mirror) return 0;
  MemSet(&name,0,sizeof(CDirEntry));
  try {
    unlock_break=BreakLock;
    unlock=DrvLock(dv);
    FATDirStart(dv,&d,Name2DirClus(dv,cur_dir));
    do {
      n=0;	//Names of this sector that go
      for (i=0;i<16;i++) {
        e=&d.de[i];
        if (!*e->name) {
          end=TRUE;
          break;
        }
        if (*e->name!=0xE5 && (e->attr&RS_ATTR_LONG_NAME_MASK)==RS_ATTR_LONG_NAME) {
//Also of a long name we can't show: its parts go too. They count only if none is missing.
          le=e;
          if (le->ord&0x40) {
            parts=1;
            all=le->ord&0x3F;
            sum=le->xsum;
          } else if (parts && le->xsum==sum && le->ord==all-parts)
            parts++;
          else
            parts=0;
          DirLongNameFill(&name,e,&xsum);
        } else {
          if (xsum!=FATNameXSum(e->name)) MemSet(&name,0,sizeof(CDirEntry));
          if (parts!=all || parts>20 || sum!=FATNameXSum(e->name)) parts=0;
          if (*e->name!=0xE5 && *e->name!='.' && !(e->attr&RS_ATTR_VOL_ID) &&
              (del_dir || !(e->attr&RS_ATTR_DIR)) &&
              FAT32CDirFill(&name,e,dv->fat32_local_time_offset) &&
              ((keep && !StrCmp(name.name,files_find_mask)) ||
               (!keep && FilesFindMatch(name.name,files_find_mask,fuf_flags)))) {
            if (!(e->attr&RS_ATTR_DIR)) res++;
            if (print_msg) "Del %Q\n",name.name;
            k=parts-i;	//So many lie in the sectors before: 20 parts can reach over two
            if (k>16 && last2) {
              BlkRead(dv,prev,last2,1);
              for (j=1;j<=k-16;j++) *prev[16-j].name=0xE5;
              BlkWrite(dv,prev,last2,1);
            }
            if (k>0 && last) {
              BlkRead(dv,prev,last,1);
              for (j=1;j<=k && j<=16;j++) *prev[16-j].name=0xE5;
              BlkWrite(dv,prev,last,1);
            }
            for (j=0;j<=parts && j<=i;j++) *d.de[i-j].name=0xE5;
            gone[n++]=i;
          }
          parts=0;
          MemSet(&name,0,sizeof(CDirEntry));
        }
      }
      if (n) {
        BlkWrite(dv,d.de,d.blk,1);	//First all the names of this sector, then what they had
        if (!keep)
          for (i=0;i<n;i++) {
            e=&d.de[gone[i]];
            j=e->clus_lo;
            if (!dv->root_blks) j|=e->clus_hi<<16;
            if (!FATMoveShared(dv,e)) FAT32FreeClus(dv,j);	//Two names of one file: the second finds it free
          }
      }
      last2=last;
      last=d.blk;
    } while (!end && FATDirNext(dv,&d));
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  } catch {
    if (unlock) DrvUnlock(dv);
    if (unlock_break) BreakUnlock;
  }
  return res;
}

I64 FAT32FileWrite(CDrv *dv,U8 *cur_dir,U8 *name,U8 *buf,I64 size,
	CDate cdt,I64 attr)
{
  CDirEntry de;
  I64 c=0,blk_cnt;
  Bool contiguous;
  if (dv->fat_no_mirror) return 0;
  MemSet(&de,0,sizeof(CDirEntry));
  if (size<0) size=0;
  if (dv->fs_type!=FSt_FAT32)
    PrintErr("Not FAT Drv\n");
  else if (!CFileNameTo(de.name,name))
    PrintErr("Invalid FileName: \"%Q\".\n",name);
  else {
    if (FAT32FileFind(dv,Name2DirClus(dv,cur_dir),name,&de,FUF_JUST_DIRS))
      return 0;
    if (attr&RS_ATTR_DIR && FAT32FileFind(dv,Name2DirClus(dv,cur_dir),name,&de))
      return 0;
    CFileNameTo(de.name,name);
    if (attr & RS_ATTR_CONTIGUOUS)
      contiguous=TRUE;
    else
      contiguous=FALSE;
    de.size=size;
    if (blk_cnt=(size+BLK_SIZE-1)>>BLK_SIZE_BITS)
      c=ClusAlloc(dv,0,(blk_cnt+dv->spc-1)/dv->spc,contiguous);
    else
      c=0x0FFFFFFF;
    if (blk_cnt) de.clus=c;
    else de.clus=0;
    de.attr=attr;
    de.datetime=cdt;
    if (blk_cnt) {
      if (attr&RS_ATTR_DIR && !(attr&RS_ATTR_COMPRESSED))
        FATDirDots(dv,buf,c,Name2DirClus(dv,cur_dir));
      try
        ClusFileWrite(dv,buf,c,size);
      catch
        if (de.clus) {//Once: an exception in here runs it again
          de.clus=0;
          FAT32FreeClus(dv,c);
        }
    }
    if (!FAT32DirNew(dv,cur_dir,&de,TRUE)) return 0;
  }
  return c;
}

Bool FATDots(U8 *name)
{//The folder itself or the one above, not one called ".git"
  return !StrCmp(name,".") || !StrCmp(name,"..");
}

CDirEntry *FAT32FilesFind(U8 *files_find_mask,
	I64 fuf_flags,CDirEntry *parent=NULL,I64 *_dir_size=NULL,I64 first=0)
{
  Bool unlock=FALSE;
  CDrv *dv=Fs->cur_dv;
  CFATCursor d;
  CFAT32DirEntry *buf=d.de;
  I64 attr,xsum=0,dir_size=0,sub_dir_size,
	cur_dir_clus,cur_dir_entry;
  U8 ch;
  CDirEntry *res=NULL,*tmpde,long_name;
  if (fuf_flags&~FUG_FILES_FIND)
    throw('FUF');
  try {
    MemSet(&long_name,0,sizeof(CDirEntry));
    unlock=DrvLock(dv);
    cur_dir_clus=Name2DirClus(dv,Fs->cur_dir);
    if (!parent) first=cur_dir_clus;
    FATDirStart(dv,&d,cur_dir_clus);
    dir_size+=BLK_SIZE;
    cur_dir_entry=0;
    while (ch=*buf[cur_dir_entry].name) {
      attr=buf[cur_dir_entry].attr;
      if (ch!=0xE5) {
	if (attr&RS_ATTR_LONG_NAME_MASK==RS_ATTR_LONG_NAME)
	  DirLongNameFill(&long_name,&buf[cur_dir_entry],&xsum);
	else {
	  if (!(attr&RS_ATTR_VOL_ID)) {
	    tmpde=MAlloc(sizeof(CDirEntry));
	    if (xsum==FATNameXSum(buf[cur_dir_entry].name))
	      MemCpy(tmpde,&long_name,sizeof(CDirEntry));
	    else
	      MemSet(tmpde,0,sizeof(CDirEntry));
	    if (FAT32CDirFill(tmpde,&buf[cur_dir_entry],
		  dv->fat32_local_time_offset)) {
	      if (dv->root_blks) tmpde->clus=buf[cur_dir_entry].clus_lo;
              tmpde->parent=parent;
	      if (Bt(&fuf_flags,FUf_RECURSE) && attr&RS_ATTR_DIR &&
		    !FATDots(tmpde->name)) {
		tmpde->next=res;
		res=tmpde;
		tmpde->full_name=DirNameAbs(tmpde->name);
		if (unlock) {
		  unlock=FALSE;
		  DrvUnlock(dv);
		}
		if (!DirOnPath(parent,first,tmpde->clus) && Cd(tmpde->name)) {
		  tmpde->sub=FAT32FilesFind(files_find_mask,fuf_flags,
			tmpde,&sub_dir_size,first);
		  tmpde->size=sub_dir_size;
		  Cd("..");
		}
		unlock=DrvLock(dv);
	      } else {
		tmpde->full_name=FileNameAbs(tmpde->name);
		if ((attr&RS_ATTR_DIR || !Bt(&fuf_flags,FUf_JUST_DIRS)) &&
		      !(Bt(&fuf_flags,FUf_RECURSE) &&
		      FATDots(tmpde->name) && attr&RS_ATTR_DIR) &&
		      FilesFindMatch(tmpde->full_name,files_find_mask,
		      fuf_flags)) {
		  tmpde->next=res;
		  res=tmpde;
		} else
		  DirEntryDel(tmpde);
	      }
	    } else
	      DirEntryDel(tmpde);
	  }
	  MemSet(&long_name,0,sizeof(CDirEntry));
	}
      } else
	MemSet(&long_name,0,sizeof(CDirEntry));
      if (++cur_dir_entry==16) {
        if (!FATDirNext(dv,&d)) break;
        cur_dir_entry=0;
        dir_size+=BLK_SIZE;
      }
    }
    if (unlock) DrvUnlock(dv);
  } catch
    if (unlock) DrvUnlock(dv);
  if (_dir_size)
    *_dir_size=dir_size;
  return res;
}

Bool FAT32MkDir(CDrv *dv,U8 *cur_dir,U8 *name,I64 entry_cnt)
{
  I64 c,size=CeilU64((entry_cnt+2)<<FAT32_ENTRIES_BITS,dv->spc<<BLK_SIZE_BITS);
  U8 *buf=CAlloc(size);
  Bool unlock_break=FALSE;
  try {
    unlock_break=BreakLock;
    //A directory named with a compression suffix still needs raw slots.
    c=FAT32FileWrite(dv,cur_dir,name,buf,size,Now,RS_ATTR_DIR);
    if (unlock_break) BreakUnlock;
  } catch {
    if (unlock_break) BreakUnlock;
    Free(buf);
  }
  Free(buf);
  return ToBool(c);
}

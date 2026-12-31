Bool CopySingleZ(U8 *f1,U8 *f2) //Just one file
{
  U8 *file_buf=NULL;
  I64 size,attr=0,c;
  CDirEntry de;
  if (FileFind(f1,&de,FUF_JUST_FILES)) {
    Free(de.full_name);
    file_buf=FileRead(f1,&size,&attr);
    attr=FileAttr(f2,attr);
    if (file_buf) {
      "Copying %s to %s\n",f1,f2;
      c=FileWrite(f2,file_buf,size,de.datetime,attr);
      Free(file_buf);
      return ToBool(c);
    } else
      PrintErr("File not found: \"%s\".\n",f1);
  } else
    PrintErr("File not found: \"%s\".\n",f1);
  return FALSE;
}

public Bool FileSame(U8 *f1,U8 *f2)
{//Do two names mean the same file? On FAT, names that differ only in capitals do.
//Whoever copies and then deletes the original must ask this first.
  U8 *a=FileNameAbs(f1),*b=FileNameAbs(f2);
  CDrv *dv;
  Bool res=FALSE;
  if (!StrCmp(a,b))
    res=TRUE;
  else if (!StrICmp(a,b) && (dv=Let2Drv(*a,FALSE)) && dv->fs_type==FSt_FAT32)
    res=TRUE;
  Free(a);
  Free(b);
  return res;
}

public U8 *FileCaseTmp(U8 *f)
{//The name to go by when only the capitals of f change: in the same folder. Free it.
  U8 *a=FileNameAbs(f),*res;
  StrLastRem(a,"/");
  res=MStrPrint("%s/CaseRename.TMP",a);
  Free(a);
  return res;
}

#define COPY_BUF_BLKS	0x80
Bool CopySingle(U8 *f1,U8 *f2) //Just one file
{//A file that is already called f2 stays until the copy is complete.
  U8 *buf,*flags;
  I64 cnt,n,size,attr1=FileAttr(f1),attr2=FileAttr(f2);
  CFile *in_file=NULL,*out_file=NULL,*tmpf;
  Bool ok=FALSE;
  if (FileSame(f1,f2)) //onto self?
    return FALSE;
  if (attr1!=attr2)
    return CopySingleZ(f1,f2);
  buf=MAlloc(COPY_BUF_BLKS<<BLK_SIZE_BITS);
  try {
    flags="r";
    if (attr1 & RS_ATTR_CONTIGUOUS) flags="rc";
    if (in_file=FOpen(f1,flags)) {
      size=FSize(in_file);
      cnt=(size+BLK_SIZE-1)>>BLK_SIZE_BITS;
      flags="ws";
      if (attr2 & RS_ATTR_CONTIGUOUS) flags="wcs";
      if (out_file=FOpen(f2,flags,cnt)) {
	"Copying %s to %s\n",f1,f2;
	ok=TRUE;
	while (cnt>0 && ok) {
	  n=cnt;
	  if (n>COPY_BUF_BLKS) n=COPY_BUF_BLKS;
	  if (!FBlkRead(in_file,buf,FFB_NEXT_BLK,n) || !FBlkWrite(out_file,buf,FFB_NEXT_BLK,n)) {
	    PrintErr("Not copied, a read or write failed: \"%s\".\n",f1);
	    ok=FALSE;
	  }
	  cnt-=n;
	}
	out_file->flags|=FF_USE_OLD_DATETIME;
	out_file->de.datetime=in_file->de.datetime;
	out_file->de.size=size;
	out_file->de.attr=FileAttr(f2,in_file->de.attr);
	tmpf=out_file;
	out_file=NULL;	//Whatever happens in there, it isn't ours any more
	if (ok) FClose(tmpf);
	else FDiscard(tmpf);
      } else
	PrintErr("File not found: \"%s\".\n",f2);
      tmpf=in_file;
      in_file=NULL;
      FClose(tmpf);
    } else
      PrintErr("File not found: \"%s\".\n",f1);
  } catch {//Each only once: an exception in here runs all of this again
    tmpf=buf(CFile *);
    buf=NULL;
    Free(tmpf);
    tmpf=in_file;
    in_file=NULL;
    FClose(tmpf);
    tmpf=out_file;
    out_file=NULL;
    FDiscard(tmpf);
  }
  Free(buf);
  return ok;
}

I64 Del(U8 *files_find_mask,Bool make_mask=FALSE,
	Bool del_dir=FALSE,Bool print_msg=TRUE)
{//Delete files.
  I64 res=0;
  CDirContext *dirc;
  if (dirc=DirContextNew(files_find_mask,make_mask)) {
    try {
      switch (dirc->dv->fs_type) {
        case FSt_REDSEA:
	  res=RedSeaFilesDel(dirc->dv,Fs->cur_dir,dirc->mask,
	        0,del_dir,print_msg);
	  break;
        case FSt_FAT32:
	  res=FAT32FilesDel(dirc->dv,Fs->cur_dir,dirc->mask,
	        0,del_dir,print_msg);
	  break;
        default:
	  PrintErr("File System Not Supported\n");
      }
    } catch {
      DirContextPop(&dirc);
    }
    DirContextPop(&dirc);
  }
  return res;
}

public Bool FileUnname(U8 *name)
{//Remove a file's or folder's name from a FAT drive and leave its clusters alone, because another
//name has them. To delete a file use Del.
  CDirContext *dirc;
  CDirEntry de;
  Bool res=FALSE;
  if (!FileFind(name,&de)) return FALSE;
  Free(de.full_name);
  if (dirc=DirContextNew(name)) {
    try {
      if (dirc->dv->fs_type==FSt_FAT32) {
        FAT32FilesDel(dirc->dv,Fs->cur_dir,de.name,0,TRUE,FALSE,TRUE);
        res=TRUE;
      }
    } catch {
      DirContextPop(&dirc);
    }
    DirContextPop(&dirc);
  }
  if (res && FileFind(name)) res=FALSE;
  return res;
}

public Bool FileMove(U8 *src,U8 *dst)
{//Move or rename a file or folder on one FAT drive without copying it. dst must not exist.
//The new name is written before the old one goes: after a power cut the file has its old name,
//its new one, or both with the same first cluster. Then FileUnname one of them.
  U8 *a=FileNameAbs(src),*b=FileNameAbs(dst),*leaf;
  CFAT32DirEntry sector[16];
  CDirContext *dirc;
  CDirEntry de;
  I64 parent,blk,n=StrLen(a);
  Bool res=FALSE;
  de.full_name=NULL;
//Into itself: nothing would lead to the folder any more.
  if (!StrNICmp(a,b,n) && b[n]=='/')
    PrintErr("A folder can't go into itself: \"%s\".\n",a);
  else if (*a==*b && !FileFind(b) && FileFind(a,&de)) {
    leaf=StrLastOcc(b,"/")+1;
    if (StrLen(leaf)<CDIR_FILENAME_LEN && FileNameChk(leaf) && (dirc=DirContextNew(b))) {
      try {
        if (dirc->dv->fs_type==FSt_FAT32) {
	  MemSet(de.name,0,CDIR_FILENAME_LEN);
	  StrCpy(de.name,leaf);
	  res=FAT32DirNew(dirc->dv,Fs->cur_dir,&de,FALSE,TRUE);
	  if (res && de.attr&RS_ATTR_DIR) {//".." of a folder names its new parent; the root is 0
	    parent=Name2DirClus(dirc->dv,Fs->cur_dir);
	    if (parent==dirc->dv->root_clus) parent=0;
	    blk=Clus2Blk(dirc->dv,de.clus);
	    BlkRead(dirc->dv,sector,blk,1);
	    if (sector[1].name[0]=='.' && sector[1].name[1]=='.') {
	      sector[1].clus_lo=parent.u16[0];
	      sector[1].clus_hi=parent.u16[1];
	      BlkWrite(dirc->dv,sector,blk,1);
	    }
	  }
        }
      } catch {
        if (dirc) {
          DirContextPop(&dirc);
          Free(de.full_name);
          Free(a);
          Free(b);
        }
      }
      DirContextPop(&dirc);
    }
    if (res) res=FileUnname(a);
  }
  Free(de.full_name);
  Free(a);
  Free(b);
  return res;
}

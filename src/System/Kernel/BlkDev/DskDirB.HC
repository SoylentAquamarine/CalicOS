U0 HomeSet(U8 *dirname)
{//Change home directory.
  dirname=DirNameAbs(dirname);
  Free(blkdev.home_dir);
  blkdev.home_dir=AStrNew(dirname);
  Free(dirname);
}

Bool Cd(U8 *dirname=NULL,Bool make_dirs=FALSE)
{//Change directory. Optionally, make directories, too.
  I64 maxlen,cur_dir_clus=0;
  U8 *chg_to_buf,*new_cur_dir,*buf;
  CDrv *dv;
  CDirEntry iso_de;
  Bool res=TRUE;
  if (!dirname)
    dirname="~";
  else if (!*dirname)
    return TRUE;
  if (dirname[1]==':') {
    if (*dirname==':') {
      if (Fs->cur_dv!=Let2Drv(':') && !Drv(*dirname))
	return FALSE;
    } else if (Fs->cur_dv!=Let2Drv(*dirname) && !Drv(*dirname))
      return FALSE;
    dirname+=2;
  }
  if (*dirname=='/' || !*dirname || !Fs->cur_dir) {
    CurDirSet("/");
    if (*dirname=='/')
      dirname++;
  }
  chg_to_buf=MStrUtil(dirname,
	SUF_REM_LEADING|SUF_REM_TRAILING|SUF_REM_CTRL_CHARS);
  maxlen=StrLen(Fs->cur_dir)+1+StrLen(chg_to_buf)+1;
  new_cur_dir=MAlloc(maxlen);
  buf=MAlloc(maxlen);
  StrCpy(new_cur_dir,Fs->cur_dir);
  while (*chg_to_buf && res) {
    StrFirstRem(chg_to_buf,"/",buf);
    if (!*buf)
      StrCpy(new_cur_dir,"/");
    else if (!StrCmp(buf,"..")) {
      StrLastRem(new_cur_dir,"/");
      if (!*new_cur_dir)
	StrCpy(new_cur_dir,"/");
    } else if (!StrCmp(buf,"~")) {
      Free(new_cur_dir);
      new_cur_dir=MAlloc(StrLen(blkdev.home_dir+2)+1+StrLen(chg_to_buf)+1);
      StrCpy(new_cur_dir,blkdev.home_dir+2);
      if (Fs->cur_dv!=Let2Drv('~') && !Drv('~'))
	return FALSE;
    } else if (StrCmp(buf,".") && *buf) {
      dv=Fs->cur_dv;
      cur_dir_clus=Name2DirClus(dv,new_cur_dir);
      switch (dv->fs_type) {
	case FSt_REDSEA:
	  res=RedSeaCd(buf,cur_dir_clus);
	  break;
        case FSt_ISO9660:
          res=ISOFileFind(dv,cur_dir_clus,buf,&iso_de,FUF_JUST_DIRS);
          break;
	case FSt_EXT:
	  res=ExtFileFind(dv,cur_dir_clus,buf,NULL,FUF_JUST_DIRS);
	  break;
	case FSt_HFS:
	  res=HfsFileFind(dv,cur_dir_clus,buf,NULL,FUF_JUST_DIRS);
	  break;
	case FSt_EXFAT:
	  res=ExFatFileFind(dv,cur_dir_clus,buf,NULL,FUF_JUST_DIRS);
	  break;
	case FSt_FAT32:
	  res=FAT32Cd(buf,cur_dir_clus);
	  break;
	default:
	  PrintErr("File System Not Supported\n");
	  res=FALSE;
      }
      if (!res && make_dirs) {
	CurDirSet(new_cur_dir);
	res=DirMk(buf);
      }
      if (res) {
	if (StrCmp(new_cur_dir,"/"))
	  CatPrint(new_cur_dir,"/");
	CatPrint(new_cur_dir,"%s",buf);
      }
    }
  }
  CurDirSet(new_cur_dir);
  Free(buf);
  Free(chg_to_buf);
  Free(new_cur_dir);
  return res;
}

Bool IsDir(U8 *dir_name)
{//Is a str a valid, existing Dir?
  U8 *mask=MStrPrint("%s/*",dir_name);
  Bool res,old_silent=Silent;
  CDirContext *dirc;
  if (dirc=DirContextNew(mask)) {
    DirContextDel(dirc);
    res=TRUE;
  } else
    res=FALSE;
  Free(mask);
  Silent(old_silent);
  return res;
}

I64 Dir(U8 *files_find_mask,Bool full)
{//List directory. Hidden files are only counted, unless full, or files_find_mask is a name
//without * and ?.
  CDirEntry *tmpde1=NULL,*tmpde2;
  U8 *st,*display;
  CDateStruct ds;
  I64 csize=0xFFFF,c=0xFFFF,res=0,hidden=0;
  Bool all=full;
  if (!StrOcc(files_find_mask,'*') && !StrOcc(files_find_mask,'?')) all=TRUE;
  tmpde1=FilesFind(files_find_mask);
  if (!(st=DirCur))
    PrintErr("Invalid Drive\n");
  else {
    if (tmpde1) {
      Free(st);
      st=MAllocIdent(tmpde1->full_name);
      StrLastRem(st,"/");
      if (!st[2])
	StrCpy(st+2,"/");
//Find max columns
      tmpde2=tmpde1;
      while (tmpde2) {
	if (tmpde2->size>csize)
	  csize=tmpde2->size;
	if (tmpde2->clus>c)
	  c=tmpde2->clus;
	tmpde2=tmpde2->next;
      }
      csize=Bsr(csize)/4+1;
      c=Bsr(c)/4+1;

      "$$MA,T=\"Directory\",LM=\"PopUpCd;Dir;\n\"$$ of %Q\n",st;
      if (full)
	"__DATE__ __TIME__ %*ts %*ts\n",
	      csize,"SIZE",c,"BLK";
      else
	"DATE_ TIME_ %*ts\n",csize,"SIZE";
      while (tmpde1) {
	tmpde2=tmpde1->next;
	res++;
	if (tmpde1->attr&RS_ATTR_HIDDEN && !all) {
	  hidden++;
	  goto dir_next;
	}
	if (full)
	  "%D %T %0*tX %0*tX ",tmpde1->datetime,tmpde1->datetime,
		csize,tmpde1->size,c,tmpde1->clus;
	else {
	  Date2Struct(&ds,tmpde1->datetime+local_time_offset);
	  "%02d/%02d %02d:%02d %0*tX ",ds.mon,ds.day_of_mon,ds.hour,ds.min,
		csize,tmpde1->size;
	}
	display=tmpde1->name;
	if (Let2Drv(*tmpde1->full_name)->fs_type==FSt_EXT ||
              Let2Drv(*tmpde1->full_name)->fs_type==FSt_HFS ||
              Let2Drv(*tmpde1->full_name)->fs_type==FSt_EXFAT ||
	      Let2Drv(*tmpde1->full_name)->fs_type==FSt_ISO9660)
	  display=StrLastOcc(tmpde1->full_name,"/")+1;
	if (tmpde1->attr & RS_ATTR_SYMLINK) "[link] ";
	if (tmpde1->attr & RS_ATTR_DIR)
	  PutDirLink(display,tmpde1->full_name);
	else
	  PutFileLink(display,tmpde1->full_name);
	'\n';
dir_next:
	DirEntryDel(tmpde1);
	tmpde1=tmpde2;
      }
      if (hidden) "%d hidden. Dir(\"*\",TRUE); shows them.\n",hidden;
    } else
      "No matching entries\n";
    Free(st);
  }
  return res;
}

Bool DirMk1(U8 *filename,I64 entry_cnt)
{//Make directory. $LK,"Cd",A="MN:Cd"$() can also make directories.
//entry_cnt is for preallocating dir blks, leave it zero if you like.
  U8 *name;
  CDirContext *dirc;
  Bool res=FALSE;
  if (FileFind(filename,,FUF_JUST_DIRS))
    return FALSE;
  if (dirc=DirContextNew(filename)) {
    if (*dirc->mask) {
      if (!FileNameChk(dirc->mask))
	PrintErr("Invalid FileName: \"%Q\".\n",dirc->mask);
      else {
	"Make Directory:%Q\n",filename;
	name=MStrUtil(dirc->mask,
	      SUF_REM_LEADING|SUF_REM_TRAILING|SUF_REM_CTRL_CHARS);
	try
	  switch (dirc->dv->fs_type) {
	    case FSt_REDSEA:
	      res=RedSeaMkDir(dirc->dv,Fs->cur_dir,name,entry_cnt);
	      break;
	    case FSt_FAT32:
	      res=FAT32MkDir(dirc->dv,Fs->cur_dir,name,entry_cnt);
	      break;
	    default:
	      PrintErr("File System Not Supported\n");
	  }
	catch {
	  if (!Bt(&sys_run_level,RLf_ONCE_USER) && (Fs->except_ch=='NvIO' || Fs->except_ch=='BlkDev')) {
//During the start a disk that can't be written must not stop it. StartOS.HC makes /Temp
	    LogPut(LP_FILES,LL_ERROR,"The folder %s couldn't be made",filename);
	    Fs->catch_except=TRUE;
	    res=FALSE;
	  } else {
	    Free(name);
	    DirContextDel(dirc);
	  }
	}
	Free(name);
      }
    }
    DirContextDel(dirc);
  }
  return res;
}

Bool DirMk(U8 *filename,I64 entry_cnt=0)
{//Make directory. A task isn't ended in the middle of it: see DskOpIn
  Bool res=FALSE;
  Bool in=FALSE;
  try {
    DskOpIn;
    in=TRUE;
    res=DirMk1(filename,entry_cnt);
  } catch
    if (in) {
      in=FALSE;
      DskOpOut;
    }
  DskOpOut;
  return res;
}

U8 *FileRead(U8 *filename,I64 *_size=NULL,I64 *_attr=NULL)
{//Read whole file from disk.
  CHashGeneric *tmph;
  U8 *absname,*altname,*curname,*res=NULL;
  I64 i,size=0,attr=0;
  CDirContext *dirc;
  CArcCompress *arc;
  absname=FileNameAbs(filename);
  altname=ToggleZorNotZ(absname);
  if ((tmph=HashFind(absname,adam_task->hash_table,HTT_FILE))||
	(tmph=HashFind(altname,adam_task->hash_table,HTT_FILE))) {
    size=tmph->user_data1;
    res=MAlloc(size+1);
    MemCpy(res,tmph->user_data0,size);
    res[size]=0; //Terminate
    attr=FileAttr(tmph->str,attr);
  } else {
    for (i=0;i<2 && !res;i++) {//Try name, then altname
      if (!i)
	curname=absname;
      else
	curname=altname;
      if (dirc=DirContextNew(curname)) {
	try {
	  switch (dirc->dv->fs_type) {
	    case FSt_REDSEA:
	      res=RedSeaFileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	      break;
	    case FSt_ISO9660:
	      res=ISOFileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	      break;
	    case FSt_EXT:
	      res=ExtFileRead(dirc->dv,dirc->mask,&size,&attr);
	      break;
	    case FSt_HFS:
	      res=HfsFileRead(dirc->dv,dirc->mask,&size,&attr);
	      break;
	    case FSt_EXFAT:
	      res=ExFatFileRead(dirc->dv,dirc->mask,&size,&attr);
	      break;
	    case FSt_FAT32:
	      res=FAT32FileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	      break;
	    default:
	      PrintErr("File System Not Supported\n");
	  }
	} catch {
	  if (dirc) {
	    DirContextPop(&dirc);
	    Free(absname);
	    Free(altname);
	  }
	}
	DirContextPop(&dirc);
      }
    }

    //Search parent directories.
    for (i=0;i<2 && !res;i++) {//Try name, then altname
      if (!i)
	curname=absname;
      else
	curname=altname;
      if (dirc=DirContextNew(curname)) {
	try {
	  while (!res && StrCmp(Fs->cur_dir,"/")) {
	    Cd("..");
	    switch (Fs->cur_dv->fs_type) {
	      case FSt_REDSEA:
	        res=RedSeaFileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	        break;
	      case FSt_ISO9660:
	        res=ISOFileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	      break;
	      case FSt_EXT:
	        res=ExtFileRead(dirc->dv,dirc->mask,&size,&attr);
	        break;
	      case FSt_HFS:
	        res=HfsFileRead(dirc->dv,dirc->mask,&size,&attr);
	      break;
	      case FSt_EXFAT:
	        res=ExFatFileRead(dirc->dv,dirc->mask,&size,&attr);
	        break;
	      case FSt_FAT32:
	        res=FAT32FileRead(dirc->dv,Fs->cur_dir,dirc->mask,&size,&attr);
	        break;
	      default:
	        PrintErr("File System Not Supported\n");
	    }
	  }
	} catch {
	  if (dirc) {
	    DirContextPop(&dirc);
	    Free(absname);
	    Free(altname);
	  }
	}
	DirContextPop(&dirc);
      }
    }
    if (!res)
      PrintErr("File not found: \"%Q\".\n",filename);
    if (res && attr & RS_ATTR_RESIDENT)
      HashGenericAdd(curname,HTT_FILE,AMAllocIdent(res),size,0,adam_task);
  }
  if (res && attr & RS_ATTR_COMPRESSED) {
    arc=res;
    res=NULL;
    try {
      if (!(sizeof(CArcCompress)<=size && arc->compressed_size<=size)) throw('Compress');
      size=arc->expanded_size;
      res=ExpandBuf(arc);
    } catch {
      if (Fs->except_ch=='Compress') {
	LogPut(LP_FILES,LL_ERROR,"%s is damaged and can't be unpacked",absname);
	PrintErr("This file is damaged and can't be unpacked:\n%Q\n",absname);
	if (!Bt(&sys_run_level,RLf_COMPILER)) {//A part of the compiler. Nothing can run without it, the debugger neither
	  "\nCalicOS can't start without this file.\n";
	  while (TRUE) Yield;
	}
      }
      Free(arc);
      Free(absname);
      Free(altname);
    }
    Free(arc);
  }
  if (_attr) *_attr=attr;
  if (_size) *_size=size;
  Free(absname);
  Free(altname);
  return res;
}

I64 FileWrite1(U8 *filename,U8 *fbuf,I64 size,CDate cdt,I64 attr)
{
  I64 c=0;
  CHashGeneric *tmph;
  CDirContext *dirc;
  U8 *fbuf2=NULL,*absname=FileNameAbs(filename);
  if (dirc=DirContextNew(filename,FALSE,TRUE)) {
    if (DrvReadOnlyFS(dirc->dv)) {
      DirContextPop(&dirc);
      Free(absname);
      return 0;
    }
    try {
      attr=FileAttr(dirc->mask,attr);
      if (attr&RS_ATTR_COMPRESSED) {
        fbuf=CompressBuf(fbuf,size);
        size=fbuf(CArcCompress *)->compressed_size;
        fbuf2=fbuf;
      } else
        fbuf2=NULL;
      if (!cdt) cdt=Now;
      switch (dirc->dv->fs_type) {
        case FSt_REDSEA:
	  c=RedSeaFileWrite(dirc->dv,Fs->cur_dir,dirc->mask,fbuf,size,cdt,attr);
	  break;
        case FSt_FAT32:
	  c=FAT32FileWrite(dirc->dv,Fs->cur_dir,dirc->mask,fbuf,size,cdt,attr);
	  break;
        default:
	  PrintErr("File System Not Supported\n");
      }
      if (!c)
        attr&=~RS_ATTR_RESIDENT;	//Not saved: don't keep it in memory as if it were
      if (tmph=HashFind(absname,adam_task->hash_table,HTT_FILE)) {
        if (attr & RS_ATTR_RESIDENT) {
	  Free(tmph->user_data0);
	  tmph->user_data0=AMAllocIdent(fbuf);
	  tmph->user_data1=size;
        } else
	  HashRemDel(tmph,adam_task->hash_table);
      } else if (attr & RS_ATTR_RESIDENT)
        HashGenericAdd(absname,HTT_FILE,AMAllocIdent(fbuf),size,0,adam_task);
    } catch {
      if (dirc) {
        DirContextPop(&dirc);
        Free(absname);
        Free(fbuf2);
      }
    }
    DirContextPop(&dirc);
    Free(fbuf2);
  }
  Free(absname);
  return c;
}

I64 FileWrite(U8 *filename,U8 *fbuf,I64 size,CDate cdt=0,I64 attr=0)
{//Write whole file to disk.
//A task that is to be ended goes on until this is through: see TaskEnd in KTask.HC. Ctrl-Alt-C waits too.
  I64 c=0;
  CTask *task=Fs;
  Bool in=FALSE;	//This call is in the counts
  try {	//The counting is inside: making the handler can fail too, and then nothing is counted
    while (!in) {
      if (!task->fs_wr) {
	if (Bt(&task->task_flags,TASKf_KILL_TASK)) Yield;	//It is to be ended: here, not in the file
	task->fs_wr_end=0;
      }
      task->fs_wr++;
      lock fs_writes++;
      in=TRUE;
      //Counted first and asked then: who shuts the door and then finds the count at 0 has
      //nobody inside. A write inside another one (fs_wr>1) never waits: the outer one is counted
      if (task->fs_wr==1 && fs_shut) {
	if ((*fs_shut)()) {	//Shut for this task: out of the counts, wait, ask again
	  in=FALSE;
	  task->fs_wr--;
	  lock fs_writes--;
	  Sleep(50);
	}
      }
    }
    c=FileWrite1(filename,fbuf,size,cdt,attr);
  } catch {	//And the exception goes on to the caller
    if (in && task->fs_wr>0) {	//0: TaskEnd took it out, its time was over, and then the task's task_end_cb threw
      task->fs_wr--;
      lock fs_writes--;
      BreakLate;
    }
  }
  if (task->fs_wr>0) {
    task->fs_wr--;
    lock fs_writes--;
  }
  if (!task->fs_wr && Bt(&task->task_flags,TASKf_KILL_TASK)) Yield;	//Its end waited for this
  BreakLate;
  return c;
}

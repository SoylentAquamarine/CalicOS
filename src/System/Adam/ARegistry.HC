#help_index "Registry"
#define REGISTRY_FILENAME "~/Registry.HC.Z"
#define REGISTRY_KEPT_MAX 3
U8 *registry_damaged_st=NULL;	//What StartUp/DiskWatch.HC says in a window, once
CDoc *sys_registry_doc=NULL;
I64 sys_msg_flags[1]={0};
F64 registry_version;

U8 *RegKeep(U8 *name)
{//Puts a damaged registry aside. Returns where, or NULL. The first ones stay: after them only the last one is replaced
  I64 i=1;
  U8 *st2,*st=FileNameAbs("~/RegistryDamaged.HC.Z");
  Bool ok=FALSE;
  try {
    while (i<REGISTRY_KEPT_MAX && FileFind(st)) {
      Free(st);
      st2=MStrPrint("~/RegistryDamaged%d.HC.Z",++i);
      st=FileNameAbs(st2);
      Free(st2);
    }
    if (DrvIsWritable(*name)) ok=CopySingle(name,st);
  } catch
    Fs->catch_except=TRUE;
  if (ok) return st;
  Free(st);
  return NULL;
}

Bool RegCache()
{
  Bool old_silent,bad=FALSE;
  U8 *st,*kept=NULL;
  if (!sys_registry_doc) {
    old_silent=Silent;
    try
      sys_registry_doc=DocRead(REGISTRY_FILENAME);
    catch
      if (Fs->except_ch=='Compress') {
	Fs->catch_except=TRUE;
	bad=TRUE;
      }
    if (bad) {//A new one is begun. What is left of the old one is kept: RegSave would write over it
      sys_registry_doc=DocNew;
      st=FileNameAbs(REGISTRY_FILENAME);
      StrCpy(sys_registry_doc->filename.name,st);
      kept=RegKeep(st);
      Free(st);
    }
    Silent(old_silent);
    if (bad) {
      if (kept) st=MStrPrint("The old one is kept in %s",kept);
      else st=StrNew("The old one couldn't be kept");
      LogPut(LP_SETTINGS,LL_ERROR,"The registry was damaged and a new one is begun. %s",st);
      "The registry was damaged and a new one is begun. %s\n",st;
      Free(st);
      if (kept) st=MStrPrint("The old file is kept in\n%s\n",kept);
      else st=StrNew("The old file couldn't be kept.\n");
      registry_damaged_st=MStrPrint("Your settings were damaged. CalicOS starts with\nthe usual ones.\n\n%s",st);
      Free(st);
      Free(kept);
    }
    return FALSE;
  } else
    return TRUE;
}

Bool RegSave()
{//During the start a disk that can't be written must not stop it: the registry stays in memory then. Later the
//program that wanted to save something hears of it.
  Bool res=FALSE;
  if (DrvIsWritable(*sys_registry_doc->filename.name))
    try
      res=DocWrite(sys_registry_doc);
    catch
      if (!Bt(&sys_run_level,RLf_ONCE_USER)) {
	LogPut(LP_FILES,LL_ERROR,"The registry couldn't be saved");
	Fs->catch_except=TRUE;
      }
  return res;
}

public Bool RegDft(U8 *path,U8 *val,Bool is_adam_entry=FALSE)
{//Add code doc tree branch to registry.
  Bool res,unlock_doc;
  RegCache;
  unlock_doc=DocLock(sys_registry_doc);
  if (!DocTreeFind(sys_registry_doc,path)) {
    DocTreeMake(sys_registry_doc,path);
    DocPrint(sys_registry_doc,"%s",val);
    if (is_adam_entry) {
      if (Fs==adam_task)
	ExePrint("%s",val);
      else
	Adam("%s",val);
    }
    RegSave;
    res=FALSE;
  } else
    res=TRUE;
  if (unlock_doc)
    DocUnlock(sys_registry_doc);
  return res;
}

public I64 RegExe(U8 *path)
{//Execute doc tree branch in registry.
  RegCache;
  return DocTreeExe(sys_registry_doc,path);
}

public Bool RegWrite(U8 *path,U8 *fmt,...)
{//Rewrite doc tree branch in registry.
  Bool res;
  RegCache;
  res=DocTreeWriteJoin(sys_registry_doc,path,FALSE,fmt,argc,argv);
  RegSave;
  return res;
}

public I64 RegCnt(U8 *path)
{//Tree branch cnt in registry.
  I64 res=0;
  CDocEntry *tree_branch,*start_indent,*end_indent;
  Bool unlock_doc=DocLock(sys_registry_doc);
  if (DocTreeFind(sys_registry_doc,path,
	&tree_branch,&start_indent,&end_indent)) {
    end_indent=end_indent->next;
    while (start_indent!=end_indent) {
      res++;
      start_indent=start_indent->next;
    }
  }
  if (unlock_doc)
    DocUnlock(sys_registry_doc);
  return res;
}

public Bool RegAppend(U8 *path,U8 *fmt,...)
{//Append to doc tree branch in registry.
  Bool res;
  RegCache;
  res=DocTreeAppendJoin(sys_registry_doc,path,FALSE,fmt,argc,argv);
  RegSave;
  return res;
}
 
public Bool OneTimePopUp(U8 *_flags,I64 flag_num,U8 *msg)
{//See $LK,"::/Games/X-Caliber/X-Caliber.HC"$.
  Bool res=FALSE;
  CDoc *doc=DocNew;
  CDocEntry *doc_e;
  if (!Bt(_flags,flag_num)) {
    if (msg) DocPrint(doc,"%s",msg);
    doc_e=DocPrint(doc,"\n$$CB,\"Do not show this msg again.\",LE=1$$");
    DocPrint(doc,"$$CM+CX,0,4$$$$BT,\"OKAY\",LE=1$$\n");
    if (PopUpMenu(doc)==1 && doc_e->de_flags&DOCEF_CHECKED_COLLAPSED) {
      LBts(_flags,flag_num);
      res=TRUE;
    }
    DocDel(doc);
  }
  return res;
}

U0 RegOneTimePopUp(I64 flag_num,U8 *msg)
{//You're not supposed to make system pop-up flags, only me.
  if (OneTimePopUp(sys_msg_flags,flag_num,msg))
    RegWrite("Adam/SysMsgFlags","sys_msg_flags[0]=0x%X;\n",
	  sys_msg_flags[0]);
}

U0 RegInit()
{
  U8 buf[STR_LEN];
  Bool version_present;
  RegDft("Adam/SysMsgFlags","sys_msg_flags[0]=0;\n",TRUE);
  StrPrint(buf,"registry_version=%4.3f;\n",sys_os_version);
  version_present=RegDft("Adam/SysRegVer",buf,TRUE);
  RegExe("Adam");
  if (registry_version!=sys_os_version) {
    RegWrite("Adam/SysRegVer",buf);
    RegExe("Adam");
  }
}

#help_index "Boot/Once;Registry/Once"
#help_file "::/System/Help/Once"

public U0 AOnceFlush()
{//Flush AOnce() buf.
  RegWrite("Once/Adam","");
}

public U0 OnceFlush()
{//Flush Once() buf.
  RegWrite("Once/User","");
}

public U0 AOnce(U8 *fmt,...)
{//Add Adam code to $LK,"~/Registry.HC"$, executed next boot.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  if (!Bt(&sys_run_level,RLf_ONCE_ADAM))
    AOnceFlush;
  RegAppend("Once/Adam","%s\n",buf);
  Free(buf);
}

public U0 Once(U8 *fmt,...)
{//Add User code to $LK,"~/Registry.HC"$, executed next boot.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  if (!Bt(&sys_run_level,RLf_ONCE_USER))
    OnceFlush;
  RegAppend("Once/User","%s\n",buf);
  Free(buf);
}

public U0 AOnceDrv(U8 drv_let=0,U8 *fmt,...)
{//Add Adam code to drv $LK,"~/Registry.HC"$, executed next boot.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  I64 old_drv_let=*sys_registry_doc->filename.name;
  if (drv_let)
    *sys_registry_doc->filename.name=drv_let;
  if (!Bt(&sys_run_level,RLf_ONCE_ADAM))
    AOnceFlush;
  RegAppend("Once/Adam","%s\n",buf);
  Free(buf);
  *sys_registry_doc->filename.name=old_drv_let;
}

public U0 OnceDrv(U8 drv_let=0,U8 *fmt,...)
{//Add User code to drv $LK,"~/Registry.HC"$, executed next boot.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  I64 old_drv_let=*sys_registry_doc->filename.name;
  if (drv_let)
    *sys_registry_doc->filename.name=drv_let;
  if (!Bt(&sys_run_level,RLf_ONCE_USER))
    OnceFlush;
  RegAppend("Once/User","%s\n",buf);
  Free(buf);
  *sys_registry_doc->filename.name=old_drv_let;
}

public U0 OnceExe()
{//Execute Once code. Call goes in $LK,"~/Once.HC"$.
  try {

    RegDft("Once/Adam","");
    if (RegCnt("Once/Adam")>2) {
      Adam("RegExe(\"Once/Adam\");");
      AOnceFlush;
    }
    LBts(&sys_run_level,RLf_ONCE_ADAM);

    RegDft("Once/User","");
    if (RegCnt("Once/User")>2) {
      RegExe("Once/User");
      OnceFlush;
    }
    LBts(&sys_run_level,RLf_ONCE_USER);

  } catch {
    AOnceFlush;
    LBts(&sys_run_level,RLf_ONCE_ADAM);
    OnceFlush;
    LBts(&sys_run_level,RLf_ONCE_USER);
  }
}

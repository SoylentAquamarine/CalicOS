//Shared by the tree manager and Files. Both pass absolute paths.
Bool FMCanWrite(U8 *path)
{
  CDrv *dv=Let2Drv(*path,FALSE);
  return dv && (dv->fs_type==FSt_REDSEA || dv->fs_type==FSt_FAT32) &&
	!(dv->bd->flags&BDF_READ_ONLY);
}

Bool FMWriteCheck(U8 *path)
{
  if (FMCanWrite(path)) return TRUE;
  PopUpOk("Read-only or unavailable drive.");
  return FALSE;
}

U8 *FMJoin(U8 *dir,U8 *name)
{
  if (dir[StrLen(dir)-1]=='/')
    return MStrPrint("%s%s",dir,name);
  return MStrPrint("%s/%s",dir,name);
}

Bool FMConfirm(U8 *verb,U8 *path)
{
  U8 *safe=MStrUtil(path,SUF_SAFE_DOLLAR),*msg=MStrPrint("%s %s?\n",verb,safe);
  Bool ok=PopUpCancelOk(msg);
  Free(msg);
  Free(safe);
  return ok;
}

Bool FMLeafOK(U8 *name)
{//Del takes a mask. Never let one name select multiple objects.
  return FileNameChk(name) && StrCmp(name,".") && StrCmp(name,"..") &&
	*name!='!' && *name!=' ' && name[StrLen(name)-1]!=' ' &&
	!StrFirstOcc(name,";*?/:");
}

Bool FMEqualFiles(U8 *src,U8 *dst)
{//CopySingle doesn't report every block I/O failure. Read back before removing a source.
  I64 n=0,m=0;
  U8 *a=FileRead(src,&n),*b=FileRead(dst,&m);
  Bool ok=a && b && n==m && !MemCmp(a,b,n);
  Free(a);
  Free(b);
  return ok;
}

Bool FMCopyEntry(U8 *src,U8 *dst,Bool dir,Bool verify)
{
  CDirEntry *head,*p;
  U8 *mask,*child;
  Bool ok;
  if (FileFind(dst)) {
    if (dir!=ToBool(FileFind(dst,,FUF_JUST_DIRS))) {
      PopUpOk("A file and a folder cannot replace each other.");
      return FALSE;
    }
    if (dir) {
      if (!FMConfirm("Merge into",dst)) return FALSE;
    } else if (!FMConfirm("Overwrite",dst)) return FALSE;
  } else if (dir && !DirMk(dst))
    return FALSE;
  if (!dir)
    return CopySingle(src,dst) && (!verify || FMEqualFiles(src,dst));

  mask=FMJoin(src,"*");
  head=p=FilesFind(mask);
  Free(mask);
  ok=TRUE;
  while (p && ok) {
    child=FMJoin(dst,p->name);
    ok=FMLeafOK(p->name) && FMCopyEntry(p->full_name,child,
	  ToBool(p->attr&RS_ATTR_DIR),verify);
    Free(child);
    p=p->next;
  }
  DirTreeDel(head);
  return ok;
}

Bool FMRemoveCopied(U8 *src,U8 *dst,Bool dir)
{//Recheck before removal. A fresh DelTree could also delete newly arrived files.
  CDirEntry *head,*p;
  U8 *mask,*child;
  Bool ok=TRUE;
  if (dir) {
    if (!FileFind(dst,,FUF_JUST_DIRS)) return FALSE;
    mask=FMJoin(src,"*");
    head=p=FilesFind(mask);
    Free(mask);
    while (p && ok) {
      child=FMJoin(dst,p->name);
      ok=FMLeafOK(p->name) && FMRemoveCopied(p->full_name,child,
	    ToBool(p->attr&RS_ATTR_DIR));
      Free(child);
      p=p->next;
    }
    DirTreeDel(head);
  } else
    ok=FMEqualFiles(src,dst);
  return ok && Del(src,FALSE,dir) && !FileFind(src);
}

Bool FMTransfer(U8 *src,U8 *dst,Bool move)
{
  I64 n=StrLen(src);
  Bool ok,dir,old;
  if (!FMWriteCheck(src) || !FMWriteCheck(dst)) return FALSE;
  if (n<=3 || StrOcc(src,';') || StrOcc(dst,';') || !FMLeafOK(StrLastOcc(src,"/")+1) ||
	!FMLeafOK(StrLastOcc(dst,"/")+1) || !FileFind(src) ||
	(!StrNICmp(src,dst,n) && (!dst[n] || dst[n]=='/'))) {
    PopUpOk("Choose a different name or destination outside the source.");
    return FALSE;
  }
  dir=FileFind(src,,FUF_JUST_DIRS);
  old=Silent;
  ok=FMCopyEntry(src,dst,dir,move);
  if (ok && move)
    ok=FMRemoveCopied(src,dst,dir);
  Silent(old);
  if (!ok) PopUpOk("Transfer incomplete. Check both locations.");
  return ok;
}

U0 FMRemove(U8 *path,Bool dir)
{
  Bool old;
  if (StrLen(path)<=3 || StrOcc(path,';') || !FMWriteCheck(path)) return;
  if (!FMLeafOK(StrLastOcc(path,"/")+1)) {
    PopUpOk("Unsafe deletion mask.");
    return;
  }
  if (FMConfirm("Delete",path)) {
    old=Silent;
    if (dir) DelTree(path);
    else Del(path);
    Silent(old);
    if (FileFind(path)) PopUpOk("Could not remove the entire selection.");
  }
}

U0 FMNameDialog(U8 *dir,CDirEntry *source=NULL)
{
  CEdFileName fn;
  U8 *dst;
  if (!FMWriteCheck(dir)) return;
  *fn.name=0;
  if (source) StrCpy(fn.name,source->name);
  if (DocForm(&fn) && *fn.name) {
    if (!FMLeafOK(fn.name)) {
      PopUpOk("Enter a single valid name.");
      return;
    }
    dst=FMJoin(dir,fn.name);
    if (source) {
      if (StrCmp(source->name,fn.name))
	FMTransfer(source->full_name,dst,TRUE);
    } else if (FileFind(dst) || !DirMk(dst))
      PopUpOk("Cannot create folder. Check the name and free space.");
    Free(dst);
  }
}

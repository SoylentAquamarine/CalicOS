//ShellLib.HC - what a command line in ring 3 has besides the usual functions: looking at files
U8 *DirCur(CTask *task=NULL,CTask *mem_task=NULL)
{//The folder that names without a drive start from. Free it
  CR3File io;
  no_warn task,mem_task;
  MemSet(&io,0,sizeof(CR3File));
  io.size=512;
  io.buf=CAlloc(512);
  R3Sys(R3S_FILE,R3F_CWD,"",&io);
  return io.buf;
}

Bool ShMatch(U8 *st,U8 *mask)
{//* is anything, ? one letter. Large and small are the same
  while (*mask) {
    if (*mask=='*') {
      while (*mask=='*') mask++;
      if (!*mask) return TRUE;
      for (;*st;st++)
	if (ShMatch(st,mask)) return TRUE;
      return FALSE;
    }
    if (!*st || *mask!='?' && ToUpper(*mask)!=ToUpper(*st)) return FALSE;
    mask++;
    st++;
  }
  return !*st;
}

U8 *ShShow(U8 *st)
{//With every $$ twice, so nothing in a file is taken for a command. Free it
  U8 *res,*s,*d;
  I64 n=0;
  for (s=st;*s;s++)
    if (*s=='$$') n++;
  res=d=MAlloc(s-st+n+1);
  for (s=st;*s;s++) {
    if (*s=='$$') *d++='$$';
    if (*s>=' ' || *s=='\n' || *s=='\t') *d++=*s;
    else if (*s!='\r') *d++='.';
  }
  *d=0;
  return res;
}

I64 Dir(U8 *files_find_mask="*",Bool full=FALSE)
{//What is in a folder: Dir; Dir("Music"); Dir("*.HC");
  U8 *name=files_find_mask,*dir=StrNew(files_find_mask),*mask="*",*list,*st,*end,*path,*show;
  I64 n=0,hidden=0;
  CDirEntry de;
  if (!StrCmp(name,"*")) *dir=0;
  if (StrOcc(name,'*') || StrOcc(name,'?')) {
    if (st=StrLastOcc(dir,"/")) {
      mask=StrNew(st+1);
      st[1]=0;
    } else {
      mask=StrNew(dir);
      *dir=0;
    }
  }
  list=FileNames(dir);
  for (st=list;*st;st=end) {
    for (end=st;*end && *end!='\n';end++);
    if (*end) *end++=0;
    path=StrNew(st);
    if (StrLen(path) && path[StrLen(path)-1]=='/') path[StrLen(path)-1]=0;
    if (ShMatch(path,mask)) {
      n++;
      show=ShShow(path);
      Free(path);
      if (*dir && dir[StrLen(dir)-1]!='/') path=MStrPrint("%s/%s",dir,st);
      else path=MStrPrint("%s%s",dir,st);
      if (path[StrLen(path)-1]=='/') path[StrLen(path)-1]=0;
      if (FileFind(path,&de)) {
	if (de.attr&RS_ATTR_HIDDEN && !full) hidden++;
	else if (de.attr&RS_ATTR_DIR) "%D %T            $$BLUE$$%s/$$FG$$\n",de.datetime,de.datetime,show;
	else "%D %T %10d %s\n",de.datetime,de.datetime,de.size,show;
	Free(de.full_name);
      } else
	"%28s%s\n","",show;
      Free(show);
    }
    Free(path);
  }
  if (hidden) "%d hidden. Dir(\"*\",TRUE); shows them.\n",hidden;
  if (!n) "Nothing there.\n";
  Free(list);
  Free(dir);
  return n;
}

U0 Type(U8 *name)
{//Show a file as text
  I64 size;
  U8 *st=FileRead(name,&size),*show;
  if (!st) {
    show=ShShow(name);
    "$$RED$$There is no file \"%s\" to show.$$FG$$\n",show;
  } else {
    if (size>100000) {
      st[100000]=0;
      "$$RED$$Only the start of it: it has %d bytes.$$FG$$\n",size;
    }
    show=ShShow(st);
    "%s\n",show;
    Free(st);
  }
  Free(show);
}
Bool Copy(U8 *from,U8 *to=".")
{//One file, to a name or into a folder. The system asks you first
  CR3File io;
  MemSet(&io,0,sizeof(CR3File));
  io.buf=to;
  return R3Sys(R3S_FILE,R3F_COPY,from,&io)==TRUE;
}

Bool Move(U8 *from,U8 *to)
{//The same, and the old one goes
  CR3File io;
  MemSet(&io,0,sizeof(CR3File));
  io.buf=to;
  return R3Sys(R3S_FILE,R3F_MOVE,from,&io)==TRUE;
}
;

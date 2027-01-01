//OldDisks.HC - opens an old computer's disk image like a folder, and copies its files to Documents.
//The image is never changed, and nothing in Documents is ever overwritten. It runs in ring 3: it has the
//image's number, not its name's place, and the new folder is made by the system after a question.

public Bool OldDiskIs(U8 *name)
{
  U8 *ext=StrLastOcc(name,".");
  if (!ext) return FALSE;
  if (!StrICmp(ext,".ATR")) return TRUE;
  if (!StrICmp(ext,".XFD")) return TRUE;
  return FALSE;
}

U0 ODBase(U8 *dst,U8 *file)
{//The image's own name, without folder and ending. dst: 32 bytes
  U8 *st=StrLastOcc(file,"/"),*dot;
  I64 i=0;
  if (st) st++;
  else st=file;
  dot=StrLastOcc(st,".");
  while (*st && st!=dot && i<28) {
    if (*st==CH_SPACE || *st!='~' && Bt(char_bmp_filename,*st)) dst[i++]=*st;
    else dst[i++]='_';
    st++;
  }
  while (i && (dst[i-1]==CH_SPACE || dst[i-1]=='.')) i--;
  dst[i]=0;
  if (!i || *dst=='.') StrCpy(dst,"Disk");
}

U0 ODLog(CAtOut *log,U8 *disk,CAtFile *f,U8 *what)
{//A line for the list of what went wrong. f NULL: the whole disk
  U8 *st;
  if (f) st=MStrPrint("%s: %s%s: %s\n",disk,f->path,f->name,what);
  else st=MStrPrint("%s: %s\n",disk,what);
  AtPut(log,st);
  Free(st);
}

I64 ODCopy(CAtDisk *d,I64 to,U8 *dir,U8 *name,CAtOut *log)
{//All files of one disk into the new folder to. dir: "", or the folder in it for this disk, with its /. name: the disk's. How many
  U8 *st,*text;
  I64 size,res=0;
  CAtFile *f;
  if (*d->why) ODLog(log,name,NULL,d->why);
  for (f=d->files;f;f=f->next) {
    st=MStrPrint("%s%s%s",dir,f->path,f->name);
    if (*f->err) ODLog(log,name,f,f->err);
    if (f->dir) {
      text=MStrPrint("%s/",st);
      PickPut(to,text);
      Free(text);
    } else {
      if (!f->size) ODLog(log,name,f,"empty, not copied");
      else if (!PickPut(to,st,f->data,f->size)) ODLog(log,name,f,"could not be written. Is the disk full?");
      else res++;
      if (text=ODReadable(f,&size)) {
	Free(st);
	if (StrFirstOcc(f->name,".")) st=MStrPrint("%s%s%s.TXT",dir,f->path,f->name);
	else st=MStrPrint("%s%s%s-text.TXT",dir,f->path,f->name);
	if (!PickPut(to,st,text,size)) ODLog(log,name,f,"no readable copy could be written");
	Free(text);
      }
    }
    Free(st);
  }
  return res;
}

U0 ODLogSave(I64 to,CAtOut *log)
{
  if (log->n) PickPut(to,"Not copied.TXT",log->st,log->n);
  Free(log->st);
}

CAtDisk *ODOpen(I64 num)
{
  I64 size;
  U8 *buf=PickRead(num,&size);
  return AtOpen(buf,size);
}

U0 ODCopyAll(I64 folder,I64 to,I64 *_disks,I64 *_bad)
{//Every image in a folder, each to a folder of its own in the new one
  CAtDisk *d;
  CAtOut log;
  U8 *names=PickNames(folder),*st,*end,name[32],*dir;
  I64 num,n;
  MemSet(&log,0,sizeof(CAtOut));
  *_disks=*_bad=0;
  for (st=names;*st;st=end) {
    for (end=st;*end && *end!='\n';end++);
    if (*end) *end++=0;
    if (OldDiskIs(st)) {
      *_disks+=1;
      num=PickIn(folder,st);
      d=ODOpen(num);
      PickClose(num);
      if (!d->kind || d->bad) *_bad+=1;
      if (!d->kind) ODLog(&log,st,NULL,d->why);
      else {
	ODBase(name,st);
	dir=MStrPrint("%s/",name);
	for (n=2;n<1000 && !PickPut(to,dir);n++) {	//There is one with that name already
	  Free(dir);
	  dir=MStrPrint("%s-%d/",name,n);
	}
	ODCopy(d,to,dir,name,&log);
	Free(dir);
      }
      AtDel(d);
    }
  }
  Free(names);
  ODLogSave(to,&log);
}

U0 ODShow(U8 *title,U8 *text,I64 size)
{//Plain: what looks like a command in it is only text
  U8 *buf=MAlloc(0x8001),*dst=buf;
  I64 i;
  WinTitle(title);
  DocClear;
  for (i=0;i<size;i++) {
    if (text[i]=='$$') *dst++='$$';	//Two stand for one
    *dst++=text[i];
    if (dst-buf>0x7FF0 || i==size-1) {
      *dst=0;
      R3Puts(buf);
      dst=buf;
    }
  }
  View(TRUE);
  DocClear;
  Free(buf);
}

U0 ODView(CAtFile *f)
{
  U8 *text;
  I64 size;
  if (text=ODReadable(f,&size)) {
    ODShow(f->name,text,size);
    Free(text);
  } else
    PopUpOk("This is a program or data, not text.\nIt can be copied to Documents as it is.");
}

U0 ODDone(I64 to,U8 *msg)
{//It is copied: say so, and offer to open the folder
  if (!R3Pick(msg,NULL,"Open the folder\nClose\n")) PickShow(to);
}

U8 *ODList(CAtDisk *d)
{//One line for each thing that can be done, then one for each file. Free it
  CAtFile *f;
  CAtOut out;
  U8 *st;
  MemSet(&out,0,sizeof(CAtOut));
  if (d->kind) AtPut(&out,"Copy everything to Documents\n");
  AtPut(&out,"Copy all disks in this folder to Documents\n\t\n");
  for (f=d->files;f;f=f->next) {
    if (f->dir) st=MStrPrint("\t  %s%s/\t  %s\n",f->path,f->name,f->err);
    else st=MStrPrint("%s%s\t  %d bytes\t  %s\n",f->path,f->name,f->size,f->err);
    AtPut(&out,st);
    Free(st);
  }
  return out.st;
}

public U0 OldDisk(I64 file)
{//The window: what is on this disk. file: its number
  CAtDisk *d;
  CAtFile *f;
  CAtOut log;
  U8 name[32],full[STR_LEN],*head,*list,*st;
  I64 n,bad,res,to,all;
  PickInfo(file,full);
  ODBase(name,full);
  DocClear;
  d=ODOpen(file);
  if (d->kind) {
    head=MStrPrint("Atari disk, %d files",d->n);
    if (*d->why) {
      st=MStrPrint("%s\n%s",head,d->why);
      Free(head);
      head=st;
    }
    if (d->bad) {
      st=MStrPrint("%s, $$RED$$%d not whole$$FG$$",head,d->bad);
      Free(head);
      head=st;
    }
    st=MStrPrint("%s\n\n",head);
    Free(head);
    head=st;
  } else
    head=MStrPrint("%s\n\n",d->why);
  list=ODList(d);
  do {
    WinTitle(name);
    res=R3Pick(head,NULL,list);
    all=0;
    if (d->kind) all=1;
    if (res==all || !res) {
      if (res==all) n=PickAround(file);
      else n=file;
      if (n) {
	if (res==all) to=PickNew("Old disks");
	else to=PickNew(name);
	if (to) {
	  if (res==all) {
	    ODCopyAll(n,to,&n,&bad);
	    st=MStrPrint("\n %d disks looked at. %d could not be read, or not all of it.\n\n",n,bad);
	  } else {
	    MemSet(&log,0,sizeof(CAtOut));
	    n=ODCopy(d,to,"",name,&log);
	    ODLogSave(to,&log);
	    st=MStrPrint("\n %d files copied. %d were not whole.\n\n",n,d->bad);
	  }
	  ODDone(to,st);
	  Free(st);
	}
      }
    } else if (res>all+1) {
      f=d->files;
      for (n=all+2;f && n<res;n++) f=f->next;
      if (f && !f->dir) ODView(f);
    }
  } while (res>=0);
  Free(head);
  Free(list);
  AtDel(d);
}

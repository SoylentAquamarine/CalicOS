//OldDisks.HC - opens an old computer's disk image like a folder, and copies its files to Documents.
//The image is never changed, and nothing in Documents is ever overwritten.

#define OD_DOCS		"::/Documents"
#define OD_COPY		1000001
#define OD_ALL		1000002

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
    if (*st==CH_SPACE || Bt(char_bmp_filename,*st)) dst[i++]=*st;
    else dst[i++]='_';
    st++;
  }
  while (i && (dst[i-1]==CH_SPACE || dst[i-1]=='.')) i--;
  dst[i]=0;
  if (!i || *dst=='.') StrCpy(dst,"Disk");
}

U8 *ODFree(U8 *folder,U8 *name)
{//folder/name, or name-2 and so on: one that isn't there yet. Free it.
  U8 *res=MStrPrint("%s/%s",folder,name);
  I64 n=1;
  while (FileFind(res)) {
    Free(res);
    res=MStrPrint("%s/%s-%d",folder,name,++n);
  }
  return res;
}

U8 *ODReadable(CAtFile *f,I64 *_size)
{
  U8 *res=AtBasicOf(f->data,f->size,_size);
  if (!res) res=AtTextOf(f->data,f->size,_size);
  return res;
}

U0 ODLog(CAtOut *log,U8 *disk,CAtFile *f,U8 *what)
{//A line for the list of what went wrong. f NULL: the whole disk
  U8 *st;
  if (f) st=MStrPrint("%s: %s%s: %s\n",disk,f->path,f->name,what);
  else st=MStrPrint("%s: %s\n",disk,what);
  AtPut(log,st);
  Free(st);
}

U8 *ODCopy(CAtDisk *d,U8 *docs,U8 *file,CAtOut *log)
{//All files of one disk into a new folder of docs. Gives the folder's name; free it.
  U8 name[32],*dir,*st,*text;
  I64 size;
  CAtFile *f;
  ODBase(name,file);
  dir=ODFree(docs,name);
  DirMk(dir);
  if (*d->why) ODLog(log,name,NULL,d->why);
  for (f=d->files;f;f=f->next) {
    st=MStrPrint("%s/%s%s",dir,f->path,f->name);
    if (*f->err) ODLog(log,name,f,f->err);
    if (f->dir) DirMk(st);
    else {
      if (!f->size) ODLog(log,name,f,"empty, not copied");
      else if (!FileWrite(st,f->data,f->size)) ODLog(log,name,f,"could not be written. Is the disk full?");
      if (text=ODReadable(f,&size)) {
	Free(st);
	if (StrFirstOcc(f->name,".")) st=MStrPrint("%s/%s%s.TXT",dir,f->path,f->name);
	else st=MStrPrint("%s/%s%s-text.TXT",dir,f->path,f->name);
	if (!FileWrite(st,text,size)) ODLog(log,name,f,"no readable copy could be written");
	Free(text);
      }
    }
    Free(st);
  }
  return dir;
}

U0 ODLogSave(U8 *dir,CAtOut *log)
{
  U8 *st;
  if (log->n) {
    st=MStrPrint("%s/Not copied.TXT",dir);
    FileWrite(st,log->st,log->n);
    Free(st);
  }
  Free(log->st);
}

public U8 *OldDisksCopy(U8 *folder,U8 *docs,I64 *_disks,I64 *_bad)
{//Every image in a folder, each to a folder of its own. Gives the folder they are in; free it.
  CDirEntry *list,*de;
  CAtDisk *d;
  CAtOut log;
  U8 *st=MStrPrint("%s/*",folder),*where;
  MemSet(&log,0,sizeof(CAtOut));
  *_disks=*_bad=0;
  list=FilesFind(st);
  Free(st);
  where=ODFree(docs,"Old disks");
  DirMk(where);
  for (de=list;de;de=de->next)
    if (!(de->attr&RS_ATTR_DIR) && OldDiskIs(de->name)) {
      *_disks+=1;
      d=AtOpen(de->full_name);
      if (!d->kind || d->bad) *_bad+=1;
      if (!d->kind) ODLog(&log,de->name,NULL,d->why);
      else Free(ODCopy(d,where,de->full_name,&log));
      AtDel(d);
    }
  DirTreeDel(list);
  ODLogSave(where,&log);
  return where;
}

U0 ODShow(U8 *title,U8 *text,I64 size)
{//Plain: what looks like a command in it is only text
  CDoc *doc=DocNew,*old_put=Fs->put_doc,*old_show=Fs->display_doc;
  doc->flags|=DOCF_PLAIN_TEXT;
  DocLoad(doc,text,size);
  WinTitle(title);
  Fs->put_doc=Fs->display_doc=doc;
  ViewOnly;
  Fs->put_doc=old_put;
  Fs->display_doc=old_show;
  DocDel(doc);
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

U0 ODDone(U8 *dir,U8 *msg)
{//It is copied: say so, and offer to open the folder
  U8 *look;
  if (PopUp2("Open the folder",1,"Close",0,msg)>0) {
    look=WinNewLook;
    User("WinBorder(ON);WinTitle(\"Files\");%sDocClear;Explorer(\"%Q\");Exit;\n",look,dir);
    Free(look);
  }
}

public U0 OldDisk(U8 *file)
{//The window: what is on this disk
  CAtDisk *d;
  CAtFile *f;
  CAtOut log;
  CDoc *doc;
  U8 name[32],*dir,*st;
  I64 i,n,bad,res;
  Bool old;
  ODBase(name,file);
  DocClear;
  d=AtOpen(file);
  do {
    WinTitle(name);
    doc=DocNew;
    doc->flags|=DOCF_FORM|DOCF_ESC_CANCELS;
    if (d->kind) {
      DocPrint(doc,"Atari disk, %d files",d->n);
      if (*d->why) DocPrint(doc,"\n%s",d->why);
      if (d->bad) DocPrint(doc,", $$RED$$%d not whole$$FG$$",d->bad);
      DocPrint(doc,"\n\n$$MU,\"Copy everything to Documents\",LE=%d,RE=%d$$\n",OD_COPY,OD_COPY);
    } else
      DocPrint(doc,"%s\n\n",d->why);
    DocPrint(doc,"$$MU,\"Copy all disks in this folder to Documents\",LE=%d,RE=%d$$\n\n",OD_ALL,OD_ALL);
    i=0;
    for (f=d->files;f;f=f->next) {
      i++;
      if (f->dir) {
        DocPrint(doc,"  %s%s/",f->path,f->name);
        if (*f->err) DocPrint(doc,"  $$RED$$%s$$FG$$",f->err);
        DocPrint(doc,"\n");
      } else {
	DocPrint(doc,"$$MU,\"%s%s\",LE=%d,RE=%d$$  %d bytes",f->path,f->name,i,i,f->size);
	if (*f->err) DocPrint(doc,"  $$RED$$%s$$FG$$",f->err);
	DocPrint(doc,"\n");
      }
    }
    res=DocMenu(doc);
    DocDel(doc);
    if (res==OD_COPY || res==OD_ALL) {
      old=Silent;			//Each new folder would say so
      if (!FileFind(OD_DOCS)) DirMk(OD_DOCS);
      if (res==OD_COPY) {
	MemSet(&log,0,sizeof(CAtOut));
	dir=ODCopy(d,OD_DOCS,file,&log);
	ODLogSave(dir,&log);
	st=MStrPrint("\n %d files copied. %d were not whole.\n",d->n,d->bad);
      } else {
	st=StrNew(file);
	StrLastRem(st,"/");
	dir=OldDisksCopy(st,OD_DOCS,&n,&bad);
	Free(st);
	st=MStrPrint("\n %d disks looked at. %d could not be read, or not all of it.\n",n,bad);
      }
      Silent(old);
      ODDone(dir,st);
      Free(st);
      Free(dir);
    } else if (1<=res<=i) {
      n=1;
      f=d->files;
      while (n<res) {
	f=f->next;
	n++;
      }
      ODView(f);
    }
  } while (res!=DOCM_CANCEL);
  AtDel(d);
}

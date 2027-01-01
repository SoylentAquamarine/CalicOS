//Parts.HC - a program that takes in more sources while it runs: levels, computer players, songs
//(docs/ring3/README.md, "More sources while it runs"). Its source names the folders:
//	#needs parts "Players" "the players that come with it"	a folder beside its source
//	#needs parts "~/MyGame" "players you wrote"		the person's, only ~/ and the program's own folder name
//Such a source gets no more rights than the program has. But a person's yes belongs to exactly the
//sources they said yes to. So what lies in the first kind of folder counts in the checksum, and only
//what was there at the start is taken. One from the second kind is a stranger: a program that was
//allowed something can't have it, and with it a program is allowed nothing more until its next start.
#define R3_PART_SIZE	0x100000	//One source
#define R3_PARTS_SIZE	0x800000	//All those that count in the checksum
#define R3_PARTS_TAKE	500
#define R3_PARTS_LOST	0x2000000	//32 MB, then no more parts in this run

Bool R3PartsWanted(U8 *src)
{//Does the source that is started have a line #needs parts? Its names are kept then, for what comes later.
//This is only the quick look at what is usual: R3App asks the compiler too
  U8 *buf,*st;
  Bool res=FALSE;
  if (!FileFind(src,,FUF_Z_OR_NOT_Z) || !(buf=FileRead(src))) return FALSE;
  for (st=buf;*st && !res;) {
    if (!StrNCmp(st,"#needs parts",12)) res=TRUE;
    while (*st && *st!='\n') st++;
    if (*st) st++;
  }
  Free(buf);
  return res;
}

#define R3_TMP_DIR	"~/Ring3/Tmp"	//Only what compiling makes is in here, so nothing of the person's can be deleted
#define R3_TMP_NAME	"~/Ring3/Tmp/%X"	//The task's address

I64 R3TmpTask(U8 *name)
{//The task that made this file: its address, then _L or _P or neither, then .PRJ or .BIN. 0: it isn't one of these
  U8 *st=name;
  I64 res;
  while ('0'<=*st<='9' || 'A'<=*st<='F') st++;
  if (st==name || st-name>16) return 0;
  res=Str2I64(name,16);
  if (!StrNCmp(st,"_L",2) || !StrNCmp(st,"_P",2)) st+=2;
  if (StrCmp(st,".PRJ") && StrCmp(st,".PRJ.Z") && StrCmp(st,".BIN") && StrCmp(st,".BIN.Z")) return 0;
  return res;
}

U0 R3TmpClean()
{//What was left when a task was ended while it compiled. Before compiling: the folder is there then. Also what
//has this task's own address: one that was ended had it before. FAT gives X_P.PRJ the short name X.PRJ, so
//with that one left X.PRJ can't be made, and no program would start in this window
  CDirEntry *list,*d;
  I64 n;
  R3DirMk("~/Ring3");
  R3DirMk(R3_TMP_DIR);
  list=FilesFind(R3_TMP_DIR "/*");
  for (d=list;d;d=d->next)
    if (!(d->attr&RS_ATTR_DIR) && (n=R3TmpTask(d->name)) && (n==Fs || !TaskValidate(n))) R3DelSafe(d->full_name);
  DirTreeDel(list);
}

Bool R3PartsNoted(CCmpNote *n)
{//Did the compiler find a #needs parts, however it is written?
  for (;n;n=n->next)
    if (n->type==1 && !StrNCmp(n->name,"parts ",6)) return TRUE;
  return FALSE;
}

U8 *R3PartsFolder(CR3Win *w,U8 *name,Bool *_own)
{//Where a folder with this name is, if the source asks for it. NULL if not. *_own: it lies beside the source
  CCmpNote *n;
  U8 *res=NULL,*home;
  if (!w->parts) return NULL;
  for (n=w->notes;n && !(n->type==1 && !StrNCmp(n->name,"parts ",6) && !StrCmp(n->name+6,name));n=n->next);
  if (!n) return NULL;
  if (*name=='~') {//Only the one with the program's name, and only for a program on C: anyone can make a folder on a stick
    *_own=FALSE;
    home=MStrPrint("~%s",StrLastOcc(w->parts,"/"));
    if (!StrNICmp(w->parts,"C:/",3) && !StrICmp(home,name)) res=R3FolderAbs(name);
    Free(home);
  } else if (*name && R3NameOk(name) && name[StrLen(name)-1]!='/') {
    *_own=TRUE;
    res=MStrPrint("%s/%s",w->parts,name);
  }
  return res;
}

U8 *R3PartBare(U8 *file)
{//A source's name without .HC or .HC.Z, or NULL if it isn't one. Free it
  U8 *res=StrNew(file);
  I64 n;
  n=StrLen(res);
  if (n>2 && !StrICmp(res+n-2,".Z")) res[n-=2]=0;
  if (n>3 && !StrICmp(res+n-3,".HC")) {
    res[n-3]=0;
    if (R3NameOk(res)) return res;
  }
  Free(res);
  return NULL;
}

Bool R3PartFits(CDirEntry *d)
{//No more than 1 MB, also when it is unpacked
  return !(d->attr&RS_ATTR_DIR) && d->size<=R3_PART_SIZE && 0<=R3FileLen(d->full_name,d->size)<=R3_PART_SIZE;
}

U0 R3PartsAdd(U8 *buf,I64 size,I64 *_n,U8 *dir,U8 *part)
{//One more name for the list: not twice, and none that is too long to be asked for
  I64 n=StrLen(part);
  U8 *st=buf;
  if (StrLen(dir)+n+1>=R3F_NAME_MAX || *_n+n+2>size) return;
  while (*st) {
    if (!StrNICmp(st,part,n) && st[n]=='\n') return;
    while (*st++!='\n');
  }
  StrPrint(buf+*_n,"%s\n",part);
  *_n+=n+1;
}

U8 *R3PartOf(CDirEntry *d)
{
  if (d->attr&RS_ATTR_DIR) return NULL;
  return R3PartBare(d->name);
}

CDirEntry *R3PartsFind(U8 *dir)
{
  CDirEntry *res;
  U8 *mask;
  if (!FileFind(dir,,FUF_JUST_DIRS)) return NULL;
  mask=MStrPrint("%s/*",dir);
  res=FilesFind(mask);
  Free(mask);
  return res;
}

U0 R3PartsTake(CR3Win *w)
{//At the start, before the checksum: remember every source in the folders beside the program's
  CCmpNote *n,*last,*new,*at,*first=NULL;
  CDirEntry *list,*d;
  U8 *dir,*name,*buf;
  I64 size,all=0,cnt=0;
  Bool own;
  if (!(last=w->notes)) return;
  while (last->next) last=last->next;
  for (n=w->notes;n;n=n->next)
    if (n->type==1 && !StrNCmp(n->name,"parts ",6) && (dir=R3PartsFolder(w,n->name+6,&own))) {
      if (own) {
	list=R3PartsFind(dir);
	for (d=list;d;d=d->next)
	  if (cnt<R3_PARTS_TAKE && R3PartFits(d) && (name=R3PartOf(d))) {
	    if (buf=FileRead(d->full_name,&size)) {
	      if (size<=R3_PART_SIZE && all+size<=R3_PARTS_SIZE) {
		all+=size;
		cnt++;
		new=CAlloc(sizeof(CCmpNote));
		new->name=MStrPrint("%s/%s.HC.Z",dir,name);	//As the compiler calls it
		new->size=size;
		new->text=buf;
		//By name: the order on the disk must not matter
		if (!first || StrICmp(new->name,first->name)<0) {
		  new->next=first;
		  first=new;
		} else {
		  for (at=first;at->next && StrICmp(at->next->name,new->name)<=0;at=at->next);
		  new->next=at->next;
		  at->next=new;
		}
	      } else
		Free(buf);
	    }
	    Free(name);
	  }
	DirTreeDel(list);
      }
      Free(dir);
    }
  last->next=first;
}

Bool R3NotesFit(CCmpNote *n)
{//What the compiler took in: nothing in it above the size for one
  for (;n;n=n->next)
    if (!n->type && n->size>R3_PART_SIZE) return FALSE;
  return TRUE;
}

Bool R3PartsSame(CCmpNote *got,CCmpNote *have)
{//Is every source that was taken in the same, letter by letter, as when the program started?
  CCmpNote *n;
  I64 i,j;
  for (;got;got=got->next)
    if (!got->type) {
      i=StrLen(got->name);
      if (i>2 && !StrICmp(got->name+i-2,".Z")) i-=2;
      for (n=have;n;n=n->next)
	if (!n->type && n->size==got->size) {
	  j=StrLen(n->name);
	  if (j>2 && !StrICmp(n->name+j-2,".Z")) j-=2;
	  if (i==j && !StrNICmp(n->name,got->name,i) && !MemCmp(n->text,got->text,n->size)) break;
	}
      if (!n) return FALSE;
    }
  return TRUE;
}

I64 R3PartList(CR3Proc *p,I64 name,I64 user)
{//The names in one of its folders: how many bytes, or below 0
  CR3Win *w=p->win;
  CR3File io;
  CDirEntry *list,*d;
  CCmpNote *note;
  U8 *st,*dir=NULL,*buf,*part;
  I64 res=R3_EFAULT,n;
  Bool own;
  if (!R3UserOk(p,user,sizeof(CR3File))) return R3_EFAULT;
  MemCpy(&io,user,sizeof(CR3File));
  if (!(0<io.size<=0x10000) || !R3UserOk(p,io.buf,io.size,TRUE)) return R3_EFAULT;
  if (!(st=R3Copy(p,name,R3F_NAME_MAX))) return R3_EFAULT;
  if (dir=R3PartsFolder(w,st,&own)) {
    if (!own && w->held) res=R3_EACCES;	//It could tell others what is there
    else {
      buf=CAlloc(io.size);
      res=0;
      if (own) {//Only what was there at the start can be used
	n=StrLen(dir);
	for (note=w->notes;note;note=note->next)
	  if (!note->type && !StrNICmp(note->name,dir,n) && note->name[n]=='/' && !StrOcc(note->name+n+1,'/') &&
		(part=R3PartBare(note->name+n+1))) {
	    R3PartsAdd(buf,io.size,&res,st,part);
	    Free(part);
	  }
      } else {
	w->strange=TRUE;
	list=R3PartsFind(dir);
	for (d=list;d;d=d->next)
	  if (R3PartFits(d) && (part=R3PartOf(d))) {
	    R3PartsAdd(buf,io.size,&res,st,part);
	    Free(part);
	  }
	DirTreeDel(list);
      }
      R3Arm(p);
      MemCpy(io.buf,buf,res+1);
      Free(buf);
    }
    Free(dir);
  } else
    res=R3_EACCES;
  Free(st);
  return res;
}

I64 R3NamesOpen(CHashTable *t)
{//How many classes and functions are only announced in these and older names
  I64 i,res=0;
  CHashClass *c;
  for (;t && t!=cmp.asm_hash;t=t->next)
    for (i=0;i<=t->mask;i++)
      for (c=t->body[i];c;c=c->next)
	if (c->type&(HTT_CLASS|HTT_FUN) && Bt(&c->flags,Cf_EXTERN)) res++;
  return res;
}

U0 R3NamesBack(CHashTable *old,I64 open)
{//Forget the names of a source that was compiled but isn't there. open: what R3NamesOpen said before it. If
//it filled in an older class, that one points to classes of this source now: then its names stay in memory
  CHashTable *t;
  Bool del=R3NamesOpen(old)==open;
  while ((t=Fs->cmp_names) && t!=old && t!=cmp.asm_hash) {
    Fs->cmp_names=t->next;
    if (del) HashTableDel(t);
  }
}

I64 R3PartLoad(CR3Proc *p,I64 user)
{//Compile one more source and put it behind the program. Where its statements start, or 0, or why not
  CR3Win *w=p->win;
  CCmpNote *notes=NULL;
  CDirEntry de;
  CHashTable *names=Fs->cmp_names;
  U8 *st,*leaf,*dir=NULL,*file=NULL,*line=NULL,*out=NULL,*bin=NULL;
  I64 i,res=0,base=p->img_next,used=Fs->data_heap->used_u8s,open;
  Bool own,stop=FALSE;
  w->part=w->part_end=0;
  if (!p->syms) return R3_EACCES;
  if (w->loaded>=R3_PARTS_MAX || w->lost>R3_PARTS_LOST) return R3_ENOMEM;
  if (!(st=R3Copy(p,user,R3F_NAME_MAX))) return R3_EFAULT;
  open=R3NamesOpen(names);
  try {
    if (leaf=StrLastOcc(st,"/")) {
      *leaf++=0;
      dir=R3PartsFolder(w,st,&own);
    }
    if (!dir || !*leaf || !R3NameOk(leaf)) res=R3_EACCES;
    else if (!own && w->held) {
      "$$RED$$This program was allowed something, so it can't take in %Q too. Start it again.$$FG$$\n",leaf;
      res=R3_EACCES;
    } else {
      if (!own) w->strange=TRUE;
      file=MStrPrint("%s/%s.HC",dir,leaf);
      if (!FileFind(file,&de,FUF_Z_OR_NOT_Z)) "$$RED$$There is no %Q.$$FG$$\n",file;
      else {
	i=R3PartFits(&de);
	Free(de.full_name);
	if (!i) "$$RED$$%Q can't be used.$$FG$$\n",file;
	else {
	  out=MStrPrint(R3_TMP_NAME "_P",Fs);
	  bin=MStrPrint("%s.BIN.Z",out);
	  line=MStrPrint("#include \"%$$Q\"",file);
	  Fs->cmp_keep=p->kstk;	//See CmpDeep
	  Fs->except_ch=0;
	  if (own) res=R3MakeLine(line,w->parts,out,&notes);
	  else res=R3MakeLine(line,dir,out,&notes);
	  Fs->cmp_keep=TRUE;
	  stop=Fs->except_ch=='Break';	//Ctrl-Alt-C while it was compiled: that is for the program, not for the part
	  if (res) res=0;
	  else if (!R3NotesFit(notes)) "$$RED$$%Q includes something that is too big.$$FG$$\n",file;
	  else if (own && !R3PartsSame(notes,w->notes)) {//What the compiler really took in, not what is there now
	    "$$RED$$%Q was changed after the program started. Start it again.$$FG$$\n",file;
	    res=R3_EACCES;
	  } else {
	    res=R3LoadMore(p,bin);
	    if (res==-1) res=0;
	    if (res) {
	      w->loaded++;
	      w->part=base;
	      w->part_end=p->img_next;
	      w->part_names=Fs->cmp_names;
	    } else
	      "$$RED$$There is no room for %Q, or nothing in it.$$FG$$\n",file;
	  }
	}
      }
    }
  } catch {	//Here it ends. What goes on is below, when all is given back
    stop=Fs->except_ch=='Break';
    R3Caught(TRUE);
    Fs->cmp_keep=TRUE;
    res=R3_EIO;
  }
  if (!w->part) R3NamesBack(names,open);
  if (bin) R3DelSafe(bin);
  R3NotesDel(notes);
  Free(line);
  Free(bin);
  Free(out);
  Free(file);
  Free(dir);
  Free(st);
  if (!w->part) {
    w->lost+=MaxI64(Fs->data_heap->used_u8s-used,0);
    if (w->lost>R3_PARTS_LOST) "$$RED$$Too many mistakes: start the program again before it takes in more.$$FG$$\n";
  }
  if (stop) throw('Break');	//See R3Here
  return res;
}

I64 R3Part(CR3Proc *p,I64 what,I64 name,I64 user)
{
  CR3Win *w=p->win;
  CHashExport *ex;
  U8 *st;
  I64 res=0;
  switch (what) {
    case R3P_LIST: return R3PartList(p,name,user);
    case R3P_LOAD: return R3PartLoad(p,name);
    case R3P_FUN:	//Only from the last one: an older one may have the same names
      if (!(st=R3Copy(p,name,64))) return R3_EFAULT;
      if (w->part && HashSingleTableFind(st,w->part_names,HTT_FUN) && (ex=HashFind(st,p->syms,HTT_EXPORT_SYS_SYM)) && w->part<=ex->val<w->part_end) res=ex->val;
      Free(st);
      return res;
  }
  return R3_ENOSYS;
}
;

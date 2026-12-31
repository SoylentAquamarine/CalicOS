//The Recycle Bin: deletions from Files and standalone commands. Included by FileActions.HC.
//Each FAT drive has a hidden folder RecycleBin. A deleted file or folder is only renamed into it,
//as "12-Letter.DD", so it needs no space, and two of the same name both stay. List.TXT has a line
//for each: number, time as a number, time to read | where it was. The line is written first.
//A power cut during the rename leaves the file in its old place, in the bin, or with both names
//for the same data: BinRepair then takes the name in the bin away, before anything else happens.
#define BIN_DIR	"RecycleBin"
#define BIN_OK		0
#define BIN_NO_FAT	1	//Not a FAT drive
#define BIN_FAILED	2	//Full or damaged

I64 bin_count=0;	//In all the bins, for the desktop's picture

Bool BinMove(U8 *src,U8 *dst)
{//FileMove. The build's first stage compiles this on the seed kernel, which doesn't have it.
  Bool (*move)(U8 *src,U8 *dst);
  if (!(move=FMKernelFun("FileMove"))) return FALSE;
  return (*move)(src,dst);
}

Bool BinUnname(U8 *name)
{
  Bool (*unname)(U8 *name);
  if (!(unname=FMKernelFun("FileUnname"))) return FALSE;
  return (*unname)(name);
}

Bool BinDrive(I64 let)
{//Can this drive have a bin?
  CDrv *dv=Let2Drv(let,FALSE);
  if (dv && dv->fs_type==FSt_FAT32 && !Bt(&dv->fs_type,FStf_DISABLE) &&
	DrvIsWritable(let)!=NULL) return TRUE;
  return FALSE;
}

Bool BinHas(I64 let)
{
  U8 name[32];
  if (!BinDrive(let)) return FALSE;
  StrPrint(name,"%c:/%s",let,BIN_DIR);
  return FileFind(name,,FUF_JUST_DIRS);
}

U8 *BinList(I64 let)
{//The text of the list, or NULL. Free it.
  U8 name[48];
  StrPrint(name,"%c:/%s/List.TXT",let,BIN_DIR);
  if (!FileFind(name)) return NULL;
  return FileRead(name);
}

U8 *BinLine(U8 *list,I64 num,CDate *_when=NULL)
{//Where number num was, without the drive letter, from the last line for it. NULL if none. Free it.
  U8 *s=list,*e,*t,*res=NULL;
  I64 n;
  if (_when) *_when=0;
  while (s && *s) {
    e=s;
    while (*e && *e!='\n') e++;
    n=Str2I64(s,10,&t);
    if (n==num && t>s) {
      if (_when) *_when=Str2I64(t,10);
      while (t<e && *t!='|') t++;
      if (t+2<e) {
	Free(res);
	res=MAlloc(e-t-1);
	MemCpy(res,t+2,e-t-2);
	res[e-t-2]=0;
      }
    }
    if (*e) e++;
    s=e;
  }
  return res;
}

CDirEntry *BinRead(I64 let)
{//What is in one drive's bin, as a list like FilesFind's. full_name: the file in the bin.
//name and user_data: what it was called and where it was. datetime: when it was deleted.
//Free it with BinFree.
  CDirEntry *head,**link=&head,*p;
  U8 *list,mask[48],*s,*was;
  I64 num;
  CDate when;
  if (!BinHas(let)) return NULL;
  StrPrint(mask,"%c:/%s/*",let,BIN_DIR);
  head=FMChildren(mask);
  list=BinList(let);
  while (p=*link) {
    num=Str2I64(p->name,10,&s);
    if (s==p->name || *s!='-') {	//List.TXT, or not ours
      *link=p->next;
      DirEntryDel(p);
    } else {
      p->user_data2=num;
      if (was=BinLine(list,num,&when)) {
	p->user_data=MStrPrint("%c:%s",let,was);
	Free(was);
      } else	//The list is lost: back to the top of the drive, under the name it has here
	p->user_data=MStrPrint("%c:/%s",let,s+1);
      if (when) p->datetime=when;
      s=StrLastOcc(p->user_data,"/")+1;
      if (StrLen(s)<CDIR_FILENAME_LEN) StrCpy(p->name,s);
      link=&p->next;
    }
  }
  Free(list);
  return head;
}

U0 BinFree(CDirEntry *head)
{
  CDirEntry *p;
  for (p=head;p;p=p->next) {
    Free(p->user_data);
    p->user_data=0;
  }
  DirTreeDel(head);
}

U0 BinRepair(I64 let)
{//Finish what a power cut interrupted: two names for the same data. Deleting one would free the
//space under the other, so take the name in the bin away and leave the file in its old place.
  CDirEntry *head=BinRead(let),*p,de;
  for (p=head;p;p=p->next)
    if ((p->size || p->attr&RS_ATTR_DIR) && FileFind(p->user_data,&de)) {
      Free(de.full_name);
      if (de.clus==p->clus) BinUnname(p->full_name);
    }
  BinFree(head);
}

Bool BinListSave(I64 let,I64 num=0,U8 *path=NULL)
{//Write the list again with only what is in the bin, and with number num, about to come from path.
  CDirEntry *head=BinRead(let),*p;
  U8 *st=StrNew(""),*st2,name[48];
  I64 n;
  Bool res=FALSE;
  for (p=head;p;p=p->next) {
    st2=MStrPrint("%s%d %d %D %T | %s\n",st,p->user_data2,p->datetime,p->datetime,p->datetime,
	  p->user_data+2);
    Free(st);
    st=st2;
  }
  if (path) {
    st2=MStrPrint("%s%d %d %D %T | %s\n",st,num,Now,Now,Now,path+2);
    Free(st);
    st=st2;
  }
  BinFree(head);
  StrPrint(name,"%c:/%s/List.TXT",let,BIN_DIR);
  n=StrLen(st);
  if (n) {
    FileWrite(name,st,n);
    st2=FileRead(name);	//A full drive isn't always reported
    if (st2) res=!StrCmp(st,st2);
    Free(st2);
  } else {
    if (FileFind(name)) Del(name,,,FALSE);
    res=TRUE;
  }
  Free(st);
  return res;
}

U0 BinCount(Bool repair=FALSE)
{//Look in all the bins again, for the desktop's picture. repair: at the start, and for a new stick.
  I64 let,n=0;
  CDirEntry *head;
  Bool old=Silent;
  for (let='A';let<='Z';let++)
    try {
      if (repair) BinRepair(let);
      head=BinRead(let);
      n+=LinkedLstCnt(head);
      BinFree(head);
    } catch	//A stick pulled out just now
      Fs->catch_except=TRUE;
  Silent(old);
  bin_count=n;
}

I64 BinThrow(U8 *path)
{//Put a file or folder, absolute path, into its drive's bin. BIN_OK or why not: then it is
//still in its place.
  CDirEntry *head,*p,de;
  I64 let=*path,num=1,over,res=BIN_FAILED;
  U8 dir[32],pre[32],*stored,*leaf=StrLastOcc(path,"/")+1;
  Bool old;
  if (!BinDrive(let)) return BIN_NO_FAT;
  old=Silent;
  try {
    StrPrint(dir,"%c:/%s",let,BIN_DIR);
    if (!FileFind(dir,,FUF_JUST_DIRS) && DirMk(dir) && FileFind(dir,&de,FUF_JUST_DIRS)) {
      Free(de.full_name);
      de.attr|=RS_ATTR_HIDDEN;
      DirNew(Let2Drv(let),"/",&de,FALSE);
    }
    if (FileFind(dir,,FUF_JUST_DIRS)) {
      BinRepair(let);
      head=BinRead(let);
      for (p=head;p;p=p->next)
	if (p->user_data2>=num) num=p->user_data2+1;
      BinFree(head);
      StrPrint(pre,"%d-",num);
      over=StrLen(pre)+StrLen(leaf)-(CDIR_FILENAME_LEN-1);
      if (over>0) leaf+=over;	//Too long with the number: its end says what kind of file it is
      stored=MStrPrint("%s/%d-%s",dir,num,leaf);
      if (BinListSave(let,num,path) && BinMove(path,stored)) res=BIN_OK;
      Free(stored);
    }
  } catch {
    Fs->catch_except=TRUE;
    res=BIN_FAILED;
  }
  Silent(old);
  if (res==BIN_FAILED && !FileFind(path)) res=BIN_OK;	//It did go
  BinCount;
  return res;
}

Bool BinBack(CDirEntry *p)
{//Put one back where it was. A file there by now stays: this one gets another name.
  U8 *dst=StrNew(p->user_data),*dir,*s,*dot,*part;
  I64 i;
  Bool res=FALSE,old=Silent;
  BinRepair(*p->full_name);
  if (!FileFind(p->full_name)) res=TRUE;	//It was in its old place too
  else {
    dir=StrNew(dst);	//Its folder may be gone: make it again, one level after the other
    *StrLastOcc(dir,"/")=0;
    for (s=dir+3;StrLen(dir)>3;s++)
      if (*s=='/' || !*s) {
	i=*s;
	*s=0;
	if (!FileFind(dir,,FUF_JUST_DIRS)) DirMk(dir);
	*s=i;
	if (!i) break;
      }
    for (i=2;FileFind(dst) && i<1000;i++) {
      part=StrNew(StrLastOcc(p->user_data,"/")+1);
      s="";
      dot=StrFirstOcc(part,".");
      if (dot && dot!=part) {
	s=p->user_data+StrLen(p->user_data)-StrLen(dot);
	*dot=0;
      }
      if (StrLen(part)+StrLen(s)+5>CDIR_FILENAME_LEN)
	part[MaxI64(1,CDIR_FILENAME_LEN-5-StrLen(s))]=0;
      Free(dst);
      dst=MStrPrint("%s/%s-%d%s",dir,part,i,s);
      Free(part);
    }
    Free(dir);
    res=BinMove(p->full_name,dst);
    if (res) BinListSave(*p->full_name);
  }
  Silent(old);
  BinCount;
  if (!res) PopUpOk("Could not put it back. It is still in the Recycle Bin.");
  else if (StrCmp(dst,p->user_data)) {
    s=MStrUtil(dst,SUF_SAFE_DOLLAR);
    part=MStrPrint("Another one is there now. This one is\n%s\n",s);
    PopUpOk(part);
    Free(part);
    Free(s);
  }
  Free(dst);
  return res;
}

Bool BinDel(CDirEntry *p)
{//Delete one for good. BinRepair must have been before this.
  Bool old=Silent;
  if (p->attr&RS_ATTR_DIR) DelTree(p->full_name);
  else Del(p->full_name);
  Silent(old);
  return !FileFind(p->full_name);
}

U0 BinEmpty()
{
  CDirEntry *head,*p;
  I64 let,bad=0;
  for (let='A';let<='Z';let++)
    if (BinHas(let)) {
      BinRepair(let);
      head=BinRead(let);
      for (p=head;p;p=p->next)
	if (!BinDel(p)) bad++;
      BinFree(head);
      BinListSave(let);
    }
  BinCount;
  if (bad) PopUpOk("Not everything could be deleted.");
}

Bool BinSystem(U8 *path)
{//Does this computer need it to start? Ask before that goes, even into the bin.
  U8 *sys=FileNameAbs("::/System");
  I64 n=StrLen(sys);
  Bool res=FALSE;
  if (*path==*sys && StrOcc(path,'/')==1) res=TRUE;	//At the top of its drive
  if (!StrNICmp(path,sys,n) && (!path[n] || path[n]=='/')) res=TRUE;
  Free(sys);
  return res;
}

U0 BinDeletePath(Bool remote,Bool tree,Bool good,U8 *path,U8 *safe)
{//One exact name. Never hand a mask to the permanent delete functions here.
  U8 *how="DelGood";
  I64 why,n=StrLen(BIN_DIR);
  Bool ask=tree;
  if (tree) how="DelTreeGood";
  if (StrLen(path)<=3 || StrFirstOcc(path,";*?") ||
        !FMLeafOK(StrLastOcc(path,"/")+1)) {
    "ERROR: Give one exact file or folder name.\n";
    return;
  }
  if (!StrNICmp(path+3,BIN_DIR,n) && (!path[3+n] || path[3+n]=='/')) {
    "ERROR: Use the Recycle Bin window to remove items from it.\n";
    return;
  }
  if (!FileFind(path) || tree!=ToBool(FileFind(path,,FUF_JUST_DIRS))) {
    "ERROR: Check the name. Use Del for a file or DelTree for a folder.\n";
    return;
  }
  if (!good) {
    if (!BinDrive(*path)) why=BIN_NO_FAT;
    else {
      if (BinSystem(path)) {
        if (remote) {
          "ERROR: System path needs confirmation. Use the local prompt.\n";
          return;
        }
        "The system may need %s. Move to the Recycle Bin ",safe;
        if (!YorN) return;
      }
      why=BinThrow(path);
    }
    if (why==BIN_OK) {
      "%s is in the Recycle Bin. Choose Put back to restore it.\n",safe;
      return;
    }
    if (why==BIN_NO_FAT) "This drive has no Recycle Bin. ";
    else "The Recycle Bin could not take this item. ";
    if (remote) {
      "ERROR: Use %s with the same name to delete for good.\n",how;
      return;
    }
    ask=TRUE;
  }
  if (ask && !remote) {
    "Delete %s for good ",safe;
    if (!YorN) return;
  }
  if (!FMCanWrite(path)) "ERROR: Drive is not writable.\n";
  else {
    if (tree) DelTree(path);
    else Del(path);
    if (FileFind(path)) "ERROR: Could not delete everything requested.\n";
  }
}

U0 BinDeleteMask(Bool remote,Bool good,U8 *mask,U8 *safe)
{//Del("*.TXT"): every file that matches. Folders stay, as with Del in a program.
  CDirEntry *head,*p;
  I64 n=0,done=0,why=BIN_OK,len=StrLen(BIN_DIR);
  if (StrOcc(mask,';')) {
    "ERROR: Give one name, * and ? are allowed.\n";
    return;
  }
  if (!StrNICmp(mask+3,BIN_DIR,len) && mask[3+len]=='/') {
    "ERROR: Use the Recycle Bin window to remove items from it.\n";
    return;
  }
  head=FilesFind(mask,FUF_JUST_FILES);
  for (p=head;p;p=p->next) {
    n++;
    if (BinSystem(p->full_name)) why=BIN_FAILED;
  }
  if (!n) "ERROR: No matching files.\n";
  else if (why!=BIN_OK && remote)
    "ERROR: System files need confirmation. Use the local prompt.\n";
  else {
    if (why!=BIN_OK) {
      "The system may need some of these %d files. Delete %s ",n,safe;
      if (YorN) why=BIN_OK;
    }
    if (why==BIN_OK && !good) {
      if (!BinDrive(*mask)) why=BIN_NO_FAT;
      for (p=head;p && why==BIN_OK;p=p->next) {
	why=BinThrow(p->full_name);
	if (why==BIN_OK) done++;
      }
      if (done) "%d of %d files are in the Recycle Bin. Choose Put back to restore them.\n",done,n;
      if (why!=BIN_OK) {
	if (why==BIN_NO_FAT) "This drive has no Recycle Bin. ";
	else "The Recycle Bin could not take the rest. ";
	if (remote) "ERROR: Use DelGood with the same name to delete for good.\n";
	else {
	  "Delete %d files for good ",n-done;
	  if (YorN) Del(mask);
	}
      }
    } else if (why==BIN_OK) {
      if (FMCanWrite(mask)) Del(mask);
      else "ERROR: Drive is not writable.\n";
    }
  }
  DirTreeDel(head);
}

public U0 BinDelete(Bool remote,Bool tree,Bool good,U8 *name)
{
  U8 *path=FileNameAbs(name),*safe;
  *path=ToUpper(*path);
  safe=MStrUtil(path,SUF_SAFE_DOLLAR);
  try {
    if (!tree && StrFirstOcc(path,"*?"))
      BinDeleteMask(remote,good,path,safe);
    else
      BinDeletePath(remote,tree,good,path,safe);
  } catch {
    Free(safe);
    Free(path);
  }
  Free(safe);
  Free(path);
}

U8 *BinSkipSpace(U8 *s)
{
  while (*s && Bt(char_bmp_white_space,*s)) s++;
  return s;
}

public U8 *BinCommand(U8 *line,Bool remote)
{//Return replacement source or NULL. Only a complete, single call with one literal.
 //Leave the literal to the compiler so quoting and escapes have their usual meaning.
  U8 *s=BinSkipSpace(line),*literal,*end,*arg,*res;
  Bool tree=FALSE,good=FALSE;
  if (StrNCmp(s,"Del",3)) return NULL;
  s+=3;
  if (!StrNCmp(s,"Tree",4)) {
    tree=TRUE;
    s+=4;
  }
  if (!StrNCmp(s,"Good",4)) {
    good=TRUE;
    s+=4;
  }
  s=BinSkipSpace(s);
  if (*s!='(') return NULL;
  literal=s=BinSkipSpace(s+1);
  if (*s!='"') return NULL;
  s++;
  while (*s && *s!='"') {
    if (*s=='\\' && s[1]) s++;
    s++;
  }
  if (!*s) return NULL;
  end=s+1;
  s=BinSkipSpace(end);
  if (*s!=')') return NULL;
  s=BinSkipSpace(s+1);
  if (*s!=';') return NULL;
  while (*s==';') s=BinSkipSpace(s+1); //CmdLinePmt adds a lookahead semicolon.
  if (*s) {
    if (s[0]!='/' || s[1]!='/') return NULL;
    s=StrFirstOcc(s,"\r\n");
    if (s && *BinSkipSpace(s)) return NULL;
  }
  arg=StrNew(literal);
  arg[end-literal]=0;
  res=MStrPrint("BinDelete(%d,%d,%d,%s);;\n",remote,tree,good,arg);
  Free(arg);
  return res;
}

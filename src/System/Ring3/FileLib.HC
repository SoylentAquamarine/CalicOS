//FileLib.HC - files, for programs in ring 3. A program has one folder, ~/Ring3/Files/NAME, and can see
//nothing outside it. Whatever comes before its own name in a path is left out: ~/Span/Game.DATA and
//C:/Home/Span/Game.DATA are the same file of Span's.
U8 *ExtDft(U8 *filename,U8 *extension)
{//With this ending, if it has none. Free it
  U8 *st=StrLastOcc(filename,"/");
  if (!st) st=filename;
  if (StrOcc(st,'.')) return StrNew(filename);
  return MStrPrint("%s.%s",filename,extension);
}
I64 FileStatus(U8 *filename)
{//As FileFind, but a negative result distinguishes refused access from a missing file.
  CR3File io;
  MemSet(&io,0,sizeof(CR3File));
  return R3Sys(R3S_FILE,R3F_FIND,filename,&io);
}
Bool FileFind(U8 *filename,CDirEntry *_de=NULL,I64 fuf_flags=0)
{//Is there such a file, or folder? If you pass _de, you must Free(_de->full_name)
  CR3File io;
  U8 *st;
  MemSet(&io,0,sizeof(CR3File));
  if (R3Sys(R3S_FILE,R3F_FIND,filename,&io)!=TRUE) return FALSE;
  if (fuf_flags&FUF_JUST_DIRS && !(io.attr&RS_ATTR_DIR)) return FALSE;
  if (fuf_flags&FUF_JUST_FILES && io.attr&RS_ATTR_DIR) return FALSE;
  if (_de) {
    MemSet(_de,0,sizeof(CDirEntry));
    _de->size=io.size;
    _de->attr=io.attr;
    _de->datetime=io.date;
    _de->full_name=StrNew(filename);
    if (st=StrLastOcc(filename,"/")) st++;
    else st=filename;
    MemCpy(_de->name,st,MinI64(StrLen(st),CDIR_FILENAME_LEN-1));
  }
  return TRUE;
}
U8 *FileRead(U8 *filename,I64 *_size=NULL,I64 *_attr=NULL)
{//A whole file, with a zero behind it. NULL if there is none, or if it is larger than 16 MB
  CR3File io;
  U8 *res;
  I64 size,n,i;
  if (_size) *_size=0;
  if (_attr) *_attr=0;
  MemSet(&io,0,sizeof(CR3File));
  size=R3Sys(R3S_FILE,R3F_READ,filename,&io);	//How large is it really? One in .Z is larger than on the disk
  for (i=0;i<8 && 0<=size<=R3F_SIZE_MAX;i++) {
    res=MAlloc(size+1);
    io.buf=res;
    io.size=size;
    n=R3Sys(R3S_FILE,R3F_READ,filename,&io);
    if (0<=n<=size) {
      res[n]=0;
      if (_size) *_size=n;
      if (_attr && R3Sys(R3S_FILE,R3F_FIND,filename,&io)==TRUE) *_attr=io.attr;
      return res;
    }
    Free(res);
    size=n;	//Someone else wrote it in between, and now it is longer. Or it is gone
  }
  return NULL;
}
I64 FileWrite(U8 *filename,U8 *fbuf,I64 size,CDate cdt=0,I64 attr=0)
{//A whole file. Folders on the way are made. FALSE if it can't
  CR3File io;
  no_warn cdt,attr;
  MemSet(&io,0,sizeof(CR3File));
  io.buf=fbuf;
  io.size=size;
  return R3Sys(R3S_FILE,R3F_WRITE,filename,&io)==TRUE;
}
I64 Del(U8 *files_find_mask,Bool make_mask=FALSE,Bool del_dir=FALSE,Bool print_msg=TRUE)
{//One file. How many went
  CR3File io;
  no_warn make_mask,del_dir,print_msg;
  MemSet(&io,0,sizeof(CR3File));
  return R3Sys(R3S_FILE,R3F_DEL,files_find_mask,&io)>0;
}
Bool DirMk(U8 *filename,I64 entry_cnt=0)
{//Folders come by themselves with the first file in them
  no_warn filename,entry_cnt;
  return TRUE;
}
Bool Silent(Bool val=ON)
{//Nothing here talks about files anyway
  no_warn val;
  return OFF;
}
//More sources while the program runs. A line #needs parts "Players" "why" names the folder: see Parts.HC
U8 *PartNames(U8 *dir)
{//The sources in such a folder, one a line, without .HC. Free it
  CR3File io;
  MemSet(&io,0,sizeof(CR3File));
  io.size=0x10000;
  io.buf=CAlloc(io.size);
  if (R3Sys(R3S_PART,R3P_LIST,dir,&io)<0) *io.buf=0;
  return io.buf;
}
Bool PartLoad(U8 *name)
{//"Players/Easy": compile it and run its statements. It knows the program's names. FALSE if it can't be used
  I64 (*start)(),res=R3Sys(R3S_PART,R3P_LOAD,name);
  if (res>-0x1000) return FALSE;	//A program's addresses lie far below 0
  start=res;
  (*start)();
  return TRUE;
}
U8 *PartFun(U8 *name)
{//The address of a function of the last one, or NULL. Each can have its own with the same name
  I64 res=R3Sys(R3S_PART,R3P_FUN,name);
  if (res>-0x1000) return NULL;
  return res;
}
U8 *FileNames(U8 *dir="")
{//The names in a folder of its own, one a line, a / behind a folder's. Free it
  CR3File io;
  io.size=0x10000;
  io.buf=CAlloc(io.size);
  if (R3Sys(R3S_FILE,R3F_LIST,dir,&io)<0) *io.buf=0;
  return io.buf;
}
;

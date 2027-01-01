//PickLib.HC - files outside a program's own folder, for programs in ring 3: the person picks them in a window of
//the system, and the program gets a number. 0: nothing was picked, or it can't be asked now. The program's
//other tasks go on while the window is open. See Ring3/Picked.HC
I64 PickSys(I64 what,I64 num=0,U8 *name=NULL,U8 *buf=NULL,I64 size=0)
{
  CR3Picked io;
  MemSet(&io,0,sizeof(CR3Picked));
  io.name=name;
  io.buf=buf;
  io.size=size;
  return R3Sys(R3S_PICKED,what,num,&io);
}
I64 PickAsk(I64 what,I64 num,U8 *name=NULL)
{
  I64 res;
  if (PickSys(what,num,name)) return 0;
  while ((res=PickSys(R3K_ANSWER))==R3K_WAIT) Sleep(20);
  if (res<0) return 0;
  return res;
}
I64 PickFile(I64 near=0)
{//A file to read. near: begin in the folder of this one
  return PickAsk(R3K_ASK_FILE,near);
}
I64 PickFolder(I64 near=0)
{//A folder: PickNames lists it, PickIn gives a number for one of its files
  return PickAsk(R3K_ASK_DIR,near);
}
I64 PickAround(I64 file)
{//The folder that this file is in
  return PickAsk(R3K_ASK_AROUND,file);
}
I64 PickSave(U8 *name,I64 near=0)
{//Where to save. The system asks before it replaces a file, so PickWrite doesn't
  return PickAsk(R3K_ASK_SAVE,near,name);
}
I64 PickNew(U8 *name)
{//A new folder in C:/Documents. With PickPut new files go into it, nothing in it can be changed or read
  return PickAsk(R3K_ASK_NEW,0,name);
}
Bool PickInfo(I64 num,U8 *name=NULL,I64 *_size=NULL)
{//Is it still there? name: STR_LEN bytes, for its name without the folder. That one is given in any case
  CR3Picked io;
  U8 buf[STR_LEN];
  I64 res;
  if (!name) name=buf;
  *name=0;
  MemSet(&io,0,sizeof(CR3Picked));
  io.buf=name;
  io.size=STR_LEN;
  res=R3Sys(R3S_PICKED,R3K_INFO,num,&io);
  if (res<0) return FALSE;
  if (_size) *_size=io.size;
  return res;
}
U8 *PickRead(I64 num,I64 *_size=NULL)
{//All of it, with a zero behind it. NULL if it can't be read. Free it
  U8 *res,name[STR_LEN];
  I64 size,n;
  if (_size) *_size=0;
  if (!PickInfo(num,name,&size)) return NULL;
  n=StrLen(name);
  if (n>2 && !StrICmp(name+n-2,".Z") && (size=PickSys(R3K_READ,num))<0) return NULL;	//Larger than on the disk
  if (size>R3K_SIZE_MAX) return NULL;
  res=MAlloc(size+1);
  n=PickSys(R3K_READ,num,,res,size);
  if (n<0) {
    Free(res);
    return NULL;
  }
  size=MinI64(size,n);
  res[size]=0;
  if (_size) *_size=size;
  return res;
}
Bool PickWrite(I64 num,U8 *buf,I64 size)
{//The whole file
  return PickSys(R3K_WRITE,num,,buf,size)==1;
}
U8 *PickNames(I64 folder)
{//The names in it, one a line, a / behind a folder's. Free it
  U8 *buf=CAlloc(0x100000);
  if (PickSys(R3K_LIST,folder,,buf,0x100000)<0) *buf=0;
  return buf;
}
I64 PickIn(I64 folder,U8 *name)
{//The number of a file that lies right in it. 0 if it can't be had
  I64 res=PickSys(R3K_SUB,folder,name);
  if (res<0) return 0;
  return res;
}
Bool PickPut(I64 folder,U8 *name,U8 *buf=NULL,I64 size=0)
{//A new file in a new folder. Folders on the way are made. With a / at the end it is only a folder
  return PickSys(R3K_PUT,folder,name,buf,size)==1;
}
U0 PickClose(I64 num)
{//Give the number back. It is no longer remembered either
  PickSys(R3K_CLOSE,num);
}
I64 PickGiven()
{//The next file that the person opened with this program in Files, or 0
  I64 res=PickSys(R3K_GIVEN);
  if (res<0) return 0;
  return res;
}
I64 PickKept(I64 after=0)
{//What this program remembers from earlier: the next one after this number, or 0
  I64 res=PickSys(R3K_NEXT,after);
  if (res<0) return 0;
  return res;
}
Bool PickKeep(I64 num,Bool on=TRUE)
{//Remember it for the next start, or no longer. PickKeepSave writes it down
  return !PickSys(R3K_KEEP,num,,,on);
}
Bool PickKeepSave()
{
  return PickSys(R3K_KEPT)==1;
}
Bool PickOnlyOne()
{//TRUE: this program is open in another window already. That one is in front now, and gets what this was opened with
  return PickSys(R3K_ONE)==1;
}
U0 PickShow(I64 folder)
{//Show the new folder in Files
  PickSys(R3K_SHOW,folder);
}
;

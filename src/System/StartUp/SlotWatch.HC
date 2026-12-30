//A new system that is being tried (docs/UPDATE-SWAP.md) reports in after two minutes. If it
//can't, the computer restarts, and the loader takes the old system.
#define SLOT_WAIT	120	//Seconds

Bool slot_bad=FALSE;	//The desktop or the start log failed

I64 SlotFun(U8 *name)
{//The seed kernel, which runs the build's first stage, doesn't have these functions.
  CHashExport *e=HashFind(name,Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return 0;
}

Bool SlotDiskOk()
{
  U8 *b,*txt=MStrPrint("Try of a new system, %D %T\n",Now,Now);
  Bool res=FALSE;
  try {
    FileWrite("::/Logs/UpdateTry.TXT",txt,StrLen(txt));
    DskChg(':');	//Read it from the disk, not from memory
    b=FileRead("::/Logs/UpdateTry.TXT");
    if (b && !StrCmp(b,txt)) res=TRUE;
    Free(b);
  } catch
    Fs->catch_except=TRUE;
  Free(txt);
  return res;
}

U0 SlotDogStop()
{//The loader armed AMD's watchdog, if there is one: see LdrDogArm.
  U32 *w;
  if (PCIReadU32(0,0x14,0,0)==0x790B1022) {
    w=MmioMap(0xFEB00000,8);
    if (w[0]!=0xFFFFFFFF && !(w[0]&8)) w[0]=w[0]&~3;
  }
}

U0 SlotWatchTask(I64)
{
  Bool (*verdict)(Bool good);
  U8 *why=NULL;
  F64 end=tS+SLOT_WAIT;
  verdict=SlotFun("SlotVerdict");
  while (tS<end) Sleep(500);
  if (slot_bad || !desktop_drawn) why="the desktop didn't start";
  else if (!SlotDiskOk) why="the disk can't be written";
  if (!why && (*verdict)(TRUE)) {
    SlotDogStop;
    SysLog("Update: the new system works and stays\n");
    return;
  }
  if (!why) why="the result couldn't be saved";
  SysLog("Update: back to the old system, %s\n",why);
  (*verdict)(FALSE);
  Sleep(2000);
  Reboot;
}

U0 SlotWatch()
{
  I64 (*trying)();
  trying=SlotFun("SlotTrying");
  if (trying && (*trying)()) {
    SysLog("Update: trying the new system\n");
    Spawn(&SlotWatchTask,NULL,"Update");
  }
}

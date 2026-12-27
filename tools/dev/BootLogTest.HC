//BootLogTest.HC - for tools/qemu-dev.sh: BootLog.TXT is written, an unchanged state is not
//written again, a changed one is, and the BootLog and NetBoot tasks both run.
//  tools/qemu-dev.sh tools/dev/BootLogTest.HC
U8 *blt_o=CAlloc(16384),blt_name[32];
I64 blt_l=UsbLet;
CTask *blt_t;
Sleep(25000);				//Let the network come up and the BootLog task run
StrPrint(blt_name,"%c:/BootLog.TXT",blt_l);
CatPrint(blt_o,"UsbLet %c, BootLog.TXT exists %d (want 1)\n",blt_l,FileFind(blt_name));
BootLogSave;				//Now on disk: the current state
Del(blt_name);
BootLogSave;				//Same state: must not write
CatPrint(blt_o,"unchanged save after Del: exists %d (want 0)\n",FileFind(blt_name));
boot_log_last[0]='#';			//Pretend something changed
BootLogSave;
CatPrint(blt_o,"changed save: exists %d (want 1)\n",FileFind(blt_name));
blt_t=adam_task;
do {
  if (!StrCmp(blt_t->task_name,"BootLog") || !StrCmp(blt_t->task_name,"NetBoot"))
    CatPrint(blt_o,"task running: %s\n",blt_t->task_name);
  blt_t=blt_t->next_task;
} while (blt_t!=adam_task);
CatPrint(blt_o,"log has network note: %d (want 1)\n",
      StrMatch("Network:",FileRead(blt_name))!=NULL);
FileWrite("C:/Home/Dev/Out.TXT",blt_o,StrLen(blt_o));

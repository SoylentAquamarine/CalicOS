//The name System follows the running system (docs/UPDATE-SWAP.md). Makes C:/SystemB on a test disk: only in QEMU.
U0 SlotSay(U8 *what,Bool ok)
{
  if (ok) "ok   %s\n",what; else "FAIL %s\n",what;
}

Bool SlotHas(U8 *name,U8 *want)
{
  I64 size;
  U8 *b=FileRead(name,&size);
  Bool res=FALSE;
  if (b && !StrCmp(b,want)) res=TRUE;
  Free(b);
  return res;
}

U0 SlotAliasT()
{
  CHashExport *h=HashFind("SlotUse",adam_task->hash_table,HTG_ALL_SYMS);
  U0 (*use)(U8 drv_let,Bool b);
  CDirEntry de;
  I64 n;
  if (!h) {
    "FAIL no SlotUse\n";
    return;
  }
  use=h->val;
  n=CopyTree("C:/System","C:/SystemB");
  SlotSay("copied without errors",n>400 && !copy_tree_errs);
  FileWrite("C:/System/Which.TXT","A",2);
  FileWrite("C:/SystemB/Which.TXT","B",2);
  FileWrite("C:/SystemB/Which.HC","\"ok   #include reads B\\n\";",26);
  FileWrite("C:/System/Which.HC","\"FAIL #include reads A\\n\";",26);
  SlotSay("before: System is A",SlotHas("C:/System/Which.TXT","A"));
  (*use)('C',TRUE);
  SlotSay("System is B",SlotHas("C:/System/Which.TXT","B"));
  SlotSay("::/system is B",SlotHas("::/system/Which.TXT","B"));
  SlotSay("SystemB is B",SlotHas("C:/SystemB/Which.TXT","B"));
  SlotSay("SystemA is A",SlotHas("C:/SystemA/Which.TXT","A"));
  Cd("C:/System/Kernel");
  SlotSay("up from a folder",SlotHas("../Which.TXT","B"));
  Cd("C:/Home");
  SlotSay("a folder called System elsewhere is itself",DirMk("C:/Temp/System") &&
	FileWrite("C:/Temp/System/Which.TXT","T",2) && SlotHas("C:/Temp/System/Which.TXT","T"));
  SlotSay("D has its own",!FileFind("D:/System/Which.TXT") && FileFind("D:/System/Kernel",&de,FUF_JUST_DIRS));
  FileWrite("C:/System/New.TXT","N",2);
  SlotSay("a new file lands in B",SlotHas("C:/SystemB/New.TXT","N") && !FileFind("C:/SystemA/New.TXT"));
  ExeFile("C:/System/Which.HC");
  (*use)('C',FALSE);
  SlotSay("back: System is A",SlotHas("C:/System/Which.TXT","A"));
  "done\n";
}
SlotAliasT;

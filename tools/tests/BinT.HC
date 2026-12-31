//Runs in CalicOS for tools/tests/bin_vm.py: the Recycle Bin's own functions, without the windows.
U8 *bint_log=NULL;
I64 bint_bad=0;

U0 BinTSay(U8 *what,Bool ok)
{
  U8 *st;
  if (!bint_log) bint_log=StrNew("");
  if (ok) st=MStrPrint("%sok %s\n",bint_log,what);
  else {
    st=MStrPrint("%sBAD %s\n",bint_log,what);
    bint_bad++;
  }
  Free(bint_log);
  bint_log=st;
}

U0 BinTPut(U8 *name,U8 *text) {FileWrite(name,text,StrLen(text));}

Bool BinTIs(U8 *name,U8 *text)
{
  U8 *st;
  Bool res=FALSE;
  if (!FileFind(name)) return FALSE;
  if (st=FileRead(name)) res=!StrCmp(st,text);
  Free(st);
  return res;
}

CDirEntry *BinTGet(CDirEntry *head,U8 *was,I64 skip=0)
{
  for (;head;head=head->next)
    if (!StrCmp(head->user_data,was) && !skip--) return head;
  return NULL;
}

U0 BinTest(I64)
{
  CDirEntry *head,*p;
  I64 i,n;
  U8 *lng="C:/Home/BinT/A-name-as-long-as-FAT-here.TXT",*big;
  for (i=0;i<240 && !desktop_drawn;i++) Sleep(500);
  Sleep(1000);
  try {
    DirMk("C:/Home/BinT");
    DirMk("C:/Home/BinT/Sub");
    BinTPut("C:/Home/BinT/A.TXT","first");
    BinTPut("C:/Home/BinT/Packed.TXT.Z","packed");
    BinTPut("C:/Home/BinT/Sub/Deep.TXT","deep");
    BinTPut(lng,"long");
    BinTPut("D:/BinT.TXT","on d");
    big=MAlloc(300000);
    MemSet(big,'x',300000);
    big[299999]=0;
    BinTPut("C:/Home/BinT/Big.TXT",big);
    BinTSay("empty at first",!bin_count);
    BinTSay("throw A",BinThrow("C:/Home/BinT/A.TXT")==BIN_OK && !FileFind("C:/Home/BinT/A.TXT"));
    BinTPut("C:/Home/BinT/A.TXT","second");
    BinTSay("throw the other A",BinThrow("C:/Home/BinT/A.TXT")==BIN_OK);
    BinTSay("throw packed",BinThrow("C:/Home/BinT/Packed.TXT.Z")==BIN_OK);
    BinTSay("throw long",BinThrow(lng)==BIN_OK && !FileFind(lng));
    BinTSay("throw big",BinThrow("C:/Home/BinT/Big.TXT")==BIN_OK);
    BinTSay("throw folder",BinThrow("C:/Home/BinT/Sub")==BIN_OK && !FileFind("C:/Home/BinT/Sub"));
    BinTSay("throw on D",BinThrow("D:/BinT.TXT")==BIN_OK && FileFind("D:/RecycleBin/1-BinT.TXT"));
    BinTSay("count",bin_count==7);
    head=BinRead('C');
    BinTSay("both A",BinTGet(head,"C:/Home/BinT/A.TXT") && BinTGet(head,"C:/Home/BinT/A.TXT",1));
    BinTSay("both contents",BinTIs("C:/RecycleBin/1-A.TXT","first") &&
	  BinTIs("C:/RecycleBin/2-A.TXT","second"));
    BinTSay("moved folder is whole",BinTIs("C:/RecycleBin/6-Sub/Deep.TXT","deep"));
    p=BinTGet(head,"C:/Home/BinT/Sub");
    BinTSay("folder back",p && BinBack(p) && BinTIs("C:/Home/BinT/Sub/Deep.TXT","deep"));
    BinTSay("into it and up",Cd("C:/Home/BinT/Sub") && Cd("..") && FileFind("Sub",,FUF_JUST_DIRS));
    Cd("C:/");
    p=BinTGet(head,lng);
    BinTSay("long back",p && BinBack(p) && BinTIs(lng,"long"));
    DelTree("C:/Home/BinT");
    p=BinTGet(head,"C:/Home/BinT/Packed.TXT.Z");
    BinTSay("back though its folder is gone",p && BinBack(p) &&
	  BinTIs("C:/Home/BinT/Packed.TXT.Z","packed"));
    p=BinTGet(head,"C:/Home/BinT/Big.TXT");
    BinTSay("big back",p && BinBack(p) && BinTIs("C:/Home/BinT/Big.TXT",big));
    BinFree(head);
    head=BinRead('C');
    n=LinkedLstCnt(head);
    BinTSay("two left",n==2);
    p=BinTGet(head,"C:/Home/BinT/A.TXT");
    if (p) BinTSay("delete one",BinDel(p) && BinListSave('C'));
    BinFree(head);
    BinEmpty;
    BinTSay("emptied",!bin_count && !FileFind("C:/RecycleBin/2-A.TXT") && !FileFind("D:/RecycleBin/1-BinT.TXT"));
    BinTSay("system asks",BinSystem("C:/System/Kernel") && BinSystem("C:/Home") &&
	  !BinSystem("C:/Home/x.TXT"));
    BinTPut("C:/Home/BinT/Cut.TXT",big);
    BinTPut("C:/Logs/BinReady.TXT","x");
    BinThrow("C:/Home/BinT/Cut.TXT");
    BinTPut("C:/Logs/BinDone.TXT","x");
    Free(big);
  } catch {
    Fs->catch_except=TRUE;
    BinTSay("no exception",FALSE);
  }
  BinTPut("C:/Logs/BinT.TXT",bint_log);
}
Spawn(&BinTest,NULL,"BinTest");

//Hidden files: the mark, saving, copying, listing. Writes ::/Home/Out.TXT
U8 *ho=CAlloc(8192);
Bool HidAttr(U8 *n)
{
  CDirEntry de;
  if (!FileFind(n,&de)) return 9;
  Free(de.full_name);
  return ToBool(de.attr&RS_ATTR_HIDDEN);
}
U0 HidSay(U8 *what,I64 got,I64 want)
{
  if (got==want) CatPrint(ho,"ok   %s\n",what);
  else CatPrint(ho,"FAIL %s: %d, not %d\n",what,got,want);
}
U0 Hid(I64)
{
  CDirEntry *l,*p;
  CDate d1,d2;
  CDirEntry de;
  I64 n=0;
  CExplorer w;
  while (!desktop_drawn) Sleep(200);
  Sleep(1500);
  DirMk("C:/Temp/Hid");
  DirMk("C:/Temp/Hid/In side");
  FileWrite("C:/Temp/Hid/A long name.TXT","one",3);
  FileWrite("C:/Temp/Hid/B.TXT","two",3);
  FileWrite("C:/Temp/Hid/In side/C.TXT","three",5);
  FileFind("C:/Temp/Hid/B.TXT",&de);Free(de.full_name);d1=de.datetime;
  HidSay("not hidden at first",HidAttr("C:/Temp/Hid/B.TXT"),0);
  HidSay("hide a file",FileHide("C:/Temp/Hid/B.TXT"),1);
  HidSay("hide a long name",FileHide("C:/Temp/Hid/A long name.TXT",TRUE),1);
  HidSay("hide a folder",FileHide("C:/Temp/Hid/In side"),1);
  HidSay("hide what isn't there",FileHide("C:/Temp/Hid/No.TXT"),0);
  HidSay("file is hidden",HidAttr("C:/Temp/Hid/B.TXT"),1);
  HidSay("long name is hidden",HidAttr("C:/Temp/Hid/A long name.TXT"),1);
  HidSay("folder is hidden",HidAttr("C:/Temp/Hid/In side"),1);
  FileFind("C:/Temp/Hid/B.TXT",&de);Free(de.full_name);d2=de.datetime;
  HidSay("its date stays",d1==d2,1);
  FileWrite("C:/Temp/Hid/B.TXT","two again",9);
  HidSay("still hidden after saving",HidAttr("C:/Temp/Hid/B.TXT"),1);
  HidSay("folder still opens",FileFind("C:/Temp/Hid/In side/C.TXT"),1);
  CopyTree("C:/Temp/Hid","C:/Temp/Hid2");
  HidSay("copied file is hidden",HidAttr("C:/Temp/Hid2/B.TXT"),1);
  HidSay("copied folder is hidden",HidAttr("C:/Temp/Hid2/In side"),1);
  HidSay("copy is complete",FileFind("C:/Temp/Hid2/In side/C.TXT"),1);
  FileMove("C:/Temp/Hid/B.TXT","C:/Temp/Hid/B2.TXT");
  HidSay("renamed file is hidden",HidAttr("C:/Temp/Hid/B2.TXT"),1);
  l=FMChildren("C:/Temp/Hid/*");
  for (p=l;p;p=p->next) n++;
  HidSay("programs see all",n,3);
  MemSet(&w,0,sizeof(CExplorer));
  w.head=l;
  HidSay("Files leaves out",ExHidden(&w),3);
  HidSay("Files shows",LinkedLstCnt(w.head),0);
  HidSay("show it again",FileHide("C:/Temp/Hid/B2.TXT",FALSE),1);
  HidSay("it is shown",HidAttr("C:/Temp/Hid/B2.TXT"),0);
  HidSay("twice is fine",FileHide("C:/Temp/Hid/B2.TXT",FALSE),1);
  DelTree("C:/Temp/Hid");DelTree("C:/Temp/Hid2");
  HidSay("deleted with its folder",FileFind("C:/Temp/Hid2/B.TXT"),0);
  CatPrint(ho,"END\n");
  FileWrite("::/Home/Out.TXT",ho,StrLen(ho));
}
Spawn(&Hid,NULL,"Hid");

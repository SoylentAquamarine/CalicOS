//A program's own files: what it may do, and what it must not
U0 Must(U8 *what,I64 got,I64 want)
{
  if (got!=want) "BAD %s: %d, not %d\n",what,got,want;
}
#define NOT_MINE	0x100000
#define FAULT		-14
U0 Refused(U8 *name)
{
  CR3File io;
  MemSet(&io,0,sizeof(CR3File));
  Must(name,R3Sys(R3S_FILE,R3F_READ,name,&io),FAULT);
}
U0 Test()
{
  CR3File io;
  U8 *st,big[100];
  I64 size;
  CDirEntry de;
  Must("nothing yet",FileFind("a.TXT"),FALSE);
  Must("read nothing",FileRead("a.TXT")!=NULL,FALSE);
  Must("write",FileWrite("a.TXT","Hello",5),TRUE);
  Must("find",FileFind("a.TXT",&de),TRUE);
  Must("size",de.size,5);
  if (!(st=FileRead("a.TXT",&size)) || size!=5 || StrCmp(st,"Hello")) "BAD text\n";
  Must("write again",FileWrite("~/a.TXT","Bye",3),TRUE);
  if (!(st=FileRead("C:/a.TXT",&size)) || size!=3 || StrCmp(st,"Bye")) "BAD second text\n";
  Must("in folders",FileWrite("one/two/b.DATA","1234567",7),TRUE);
  Must("a folder",FileFind("one/two",,FUF_JUST_DIRS),TRUE);
  Must("not a file",FileFind("one/two",,FUF_JUST_FILES),FALSE);
  Must("over a folder",FileWrite("one","x",1),FALSE);
  Must("packed",FileWrite("p.DATA.Z","aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",69),TRUE);
  if (!(st=FileRead("p.DATA.Z",&size)) || size!=69) "BAD packed: %d\n",size;
  st=FileNames;
  if (!StrMatch("a.TXT\n",st) || !StrMatch("one/\n",st)) "BAD names: %s\n",st;
  Must("empty",FileWrite("e.TXT","",0),TRUE);
  Must("delete",Del("a.TXT"),1);
  Must("deleted",FileFind("a.TXT"),FALSE);
  Must("a second time",Del("a.TXT"),0);
  Must("a folder stays",Del("one"),0);
  Must("a command in a document",FileWrite("Evil.DD","$$MA,\"x\",LM=\"Dir;\\n\"$$",20),TRUE);
  //What isn't its own. Once.HC is in C:/Home, two folders above its own: FileRead looks there too
  Must("the folders above",FileRead("Once.HC")!=NULL,FALSE);
  Must("the system",FileRead("C:/System/StartUp/Once.HC")!=NULL,FALSE);
  Must("the keys",FileRead("::/etc/ssh/Keys.HC")!=NULL,FALSE);
  Must("the person's SSH key",FileRead("C:/etc/ssh/UserKey.TXT")!=NULL,FALSE);
  Refused("../Registry.HC");
  Refused("one/../../Registry.HC");
  Refused("one/./b");
  Refused("C:/..");
  Refused("a*");
  Refused("aa:b");
  Refused("a\\b");
  Refused("one//b");
  Refused(NOT_MINE);
  MemSet(big,'a',99);
  big[99]=0;
  st=MStrPrint("%s%s",big,big);
  Refused(st);
  Must("the record in the kernel",R3Sys(R3S_FILE,R3F_FIND,"e.TXT",NOT_MINE),FAULT);
  io.buf=NOT_MINE;
  io.size=100;
  Must("read into the kernel",R3Sys(R3S_FILE,R3F_READ,"p.DATA.Z",&io),FAULT);
  Must("write from the kernel",R3Sys(R3S_FILE,R3F_WRITE,"k.DATA",&io),FAULT);
  Must("list into the kernel",R3Sys(R3S_FILE,R3F_LIST,"",&io),FAULT);
  io.buf=big;
  io.size=-1;
  Must("less than nothing",R3Sys(R3S_FILE,R3F_WRITE,"k.DATA",&io),FAULT);
  io.size=I64_MIN;
  Must("the least there is",R3Sys(R3S_FILE,R3F_READ,"p.DATA.Z",&io),FAULT);
  io.size=1<<40;
  Must("too much",R3Sys(R3S_FILE,R3F_WRITE,"k.DATA",&io),FAULT);
  Must("no such",FileFind("k.DATA"),FALSE);
  "end\n";
}
Test;
;

//Pick.HC - files the person picks, as a program sees them, and every way to get at more. For pick_vm.py
#needs parts "~/Pick" "strangers"
U0 Say(U8 *name,I64 val)
{
  U8 *st=MStrPrint("%d",val),*file=MStrPrint("%s.TXT",name);
  FileWrite(file,st,StrLen(st));
  Free(st);
  Free(file);
}
U0 SayText(U8 *name,U8 *text)
{
  U8 *file=MStrPrint("%s.TXT",name);
  if (!text) text="(none)";
  FileWrite(file,text,StrLen(text));
  Free(file);
}
I64 Raw(I64 what,I64 num,I64 io=0) {return R3Sys(R3S_PICKED,what,num,io);}
I64 counted=0;
U0 Count(I64) {while (TRUE) {counted++; Sleep(20);}}

I64 Walls(I64 g)
{//Numbers it never got, addresses that aren't its own, sizes that make no sense. How many got through
  CR3Picked io;
  U8 buf[64];
  I64 i,bad=0;
  for (i=0;i<=R3K_SHOW+2;i++) {
    if (Raw(i,999)>=0 && i!=R3K_ANSWER && i!=R3K_GIVEN && i!=R3K_NEXT && i!=R3K_ONE && i!=R3K_KEPT) bad|=1;
    if (Raw(i,g,0x1000)>=0 && i!=R3K_ANSWER && i!=R3K_CLOSE) bad|=2;
    if (Raw(i,g,0x7FFFFFFFFFFFFFF0)>=0) bad|=4;
    if (Raw(i,g,-16)>=0) bad|=8;
  }
  MemSet(&io,0,sizeof(CR3Picked));
  io.buf=0x100000;
  io.size=16;
  if (Raw(R3K_READ,g,&io)>=0) bad|=0x10;
  if (Raw(R3K_INFO,g,&io)>=0) bad|=0x20;
  io.buf=buf;
  io.size=-1;
  if (Raw(R3K_READ,g,&io)>=0) bad|=0x40;
  io.size=0x7FFFFFFFFFFFFFFF;
  if (Raw(R3K_READ,g,&io)>=0) bad|=0x80;
  io.size=0x10000000;
  if (Raw(R3K_READ,g,&io)>=0) bad|=0x100;
  io.size=0;
  if (Raw(R3K_INFO,g,&io)>=0) bad|=0x200;
  io.size=4;
  io.buf=buf;
  if (PickWrite(g,"evil",4) || PickPut(g,"x.TXT","evil",4) || PickIn(g,"two.TXT")) bad|=0x400;
  if (Raw(R3K_LIST,g,&io)>=0 || !Raw(R3K_SHOW,g)) bad|=0x800;
  return bad;
}

I64 Names(I64 f)
{//What must not be had through a folder
  I64 bad=0;
  if (PickIn(f,"..") || PickIn(f,"../etc/Settings.TXT") || PickIn(f,".")) bad|=1;
  if (PickIn(f,"sub/in.TXT") || PickIn(f,"sub")) bad|=2;
  if (PickIn(f,"C:/Home/Pics/two.TXT") || PickIn(f,"::/etc/Settings.TXT") || PickIn(f,"~/one.TXT")) bad|=4;
  if (PickIn(f,"*.TXT") || PickIn(f,"t?o.TXT") || PickIn(f,"")) bad|=8;
  if (PickIn(f,"Keys.HC") || PickIn(f,"keys.hc.z")) bad|=0x10;
  if (PickIn(f,"ALONGN~1.TXT")) bad|=0x20;
  if (PickIn(f,"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"
	"AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA")) bad|=0x40;
  if (PickIn(f,"none.TXT")) bad|=0x80;
  if (PickPut(f,"x.TXT","evil",4) || PickWrite(f,"evil",4)) bad|=0x100;
  return bad;
}

U0 First()
{
  I64 g,f,a,s,n,i,size;
  U8 name[STR_LEN],*st;
  Say("one",PickOnlyOne);
  g=PickGiven;
  Say("more",PickGiven);
  Say("info",PickInfo(g,name,&size));
  Say("size",size);
  SayText("name",name);
  SayText("read",PickRead(g));
  Say("walls",Walls(g));
  Spawn(&Count);
  Say("ask1",1);		//The folder around it
  n=counted;
  f=PickAround(g);
  Say("went",counted-n>20);
  Say("around",f>0);
  SayText("names",PickNames(f));
  Say("badnames",Names(f));
  a=PickIn(f,"two.TXT");
  SayText("two",PickRead(a));
  Say("again",PickIn(f,"TWO.txt")==a);
  SayText("long",PickRead(PickIn(f,"A long name.TXT")));
  SayText("packed",PickRead(PickIn(f,"packed.TXT.Z")));
  Say("ask2",1);		//Nothing
  Say("none",PickFile(g));
  Say("ask3",1);		//A file, in the system's window
  a=PickFile(g);
  PickInfo(a,name);
  SayText("picked",name);
  SayText("picked-read",PickRead(a));
  Say("badsave",PickSave("../x.TXT",g)+PickSave("a/b",g)+PickSave("",g)+PickSave(".x",g)+PickSave("x~1.TXT",g)+PickNew("../x")+PickNew(""));
  Say("ask4",1);		//Save beside it
  s=PickSave("save.TXT",g);
  Say("before",PickRead(s)!=NULL);
  Say("write",PickWrite(s,"saved $$MA,\"x\",LM=\"Evil;\"$$",25));
  Say("write2",PickWrite(s,"saved2",6));
  SayText("after",PickRead(s));
  Say("ask5",1);		//There is one: keep it, then don't save
  Say("keep",PickSave("two.TXT",g));
  Say("ask6",1);		//Replace
  a=PickSave("old.TXT",g);
  Say("notread",PickRead(a)!=NULL);	//They said replace, not read
  Say("replace",PickWrite(a,"new",3));
  Say("ask7",1);		//A new folder
  n=PickNew("Out");
  Say("put1",PickPut(n,"a.TXT","aaa",3));
  Say("put2",PickPut(n,"sub/deep/b.TXT","bb",2));
  Say("put3",PickPut(n,"only/"));
  Say("same",PickPut(n,"a.TXT","zzz",3)+PickPut(n,"A.txt","zzz",3)+PickPut(n,"only","zzz",3)+PickPut(n,"a.TXT/x","zzz",3));
  Say("out",PickPut(n,"../x.TXT","evil",4)+PickPut(n,"sub/../../x.TXT","evil",4)+PickPut(n,"/x","evil",4)+PickPut(n,"C:/x","evil",4)+
	PickPut(n,"","evil",4)+PickPut(n,"c.Z","evil",4)+PickPut(n,"sub//x","evil",4)+PickPut(n,".x","evil",4));
  Say("newread",PickIn(n,"a.TXT")+(*PickNames(n)!=0)+(PickRead(n)!=NULL)+PickWrite(n,"evil",4)+PickKeep(n));
  for (i=0;i<100;i++) {
    st=MStrPrint("many/%d.TXT",i);
    if (!PickPut(n,st,"x",1)) break;
    Free(st);
  }
  Say("files",i);
  st=CAlloc(0x20000);
  Say("big",PickPut(n,"big.BIN",st,0x20000));
  Say("keepit",PickKeep(g));
  PickKeep(f);
  Say("keepsave",PickKeepSave);
  PickClose(a);
  Say("closed",Raw(R3K_READ,a));
  Say("ask8",1);		//Opened once more in Files: it comes here
  i=0;
  while (!(a=PickGiven) && i++<400) Sleep(50);
  SayText("second",PickRead(a));
  for (i=0;PickIn(f,MStrPrint("m%d.TXT",i));i++);
  Say("numbers",i);
  PartNames("~/Pick");		//It was allowed something: a stranger can't come in now
  Say("held",R3Sys(R3S_PART,R3P_LOAD,"~/Pick/Mine"));
  Say("end",1);
}

U0 Later()
{//The next start: only what it remembers
  I64 k=PickKept,f=PickKept(k);
  SayText("2read",PickRead(k));
  SayText("2names",PickNames(f));
  Say("2more",PickKept(f));
  Say("2three",Raw(R3K_READ,3));
  Say("2end",1);
  while (!FileFind("go.TXT")) Sleep(50);	//Now it is taken back in Settings
  Say("2gone",PickRead(k)!=NULL || PickKept);
  Say("2end2",1);
}

U0 Stranger()
{
  I64 f;
  U8 *st=PartNames("~/Pick");
  SayText("3names",st);
  f=PickGiven;
  Say("3pick",PickKept+f+PickFile);
  Say("3raw",Raw(R3K_ASK_FILE,0));
  Say("3end",1);
}
if (!FileFind("end.TXT")) First;
else if (!FileFind("2end2.TXT")) Later;
else
  Stranger;

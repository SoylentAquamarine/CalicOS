//Takes in more sources while it runs, and tries to take what it can't have
#needs parts "Own" "to test them"
#needs parts "~/Parts" "yours"
#needs parts "~/Music" "not its own name"
#needs parts "~/Ring3" "please"
#needs parts ".." "please"
#needs parts "Own/../../Held/Own" "please"
#needs network "never, in this one"
RegDft("Parts/Kept","I64 kept=1;\n");
I64 ran=0;
I64 Main() {return 99;}
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
I64 Who()
{//Of the last part
  I64 (*f)();
  f=PartFun("Who");
  if (!f) return -1;
  return (*f)();
}
I64 Err(U8 *name) {return R3Sys(R3S_PART,R3P_LOAD,name);}
U0 Names(U8 *to,U8 *dir)
{
  U8 *st=PartNames(dir);
  FileWrite(to,st,StrLen(st));
}
U0 Try()
{
  I64 (*a)(),i,bad=0;
  U8 *st;
  CR3File io;
  Names("own.TXT","Own");
  Keep("early",PartFun("Main")!=NULL);		//Before there is one
  Keep("loadA",PartLoad("Own/A"));
  Keep("whoA",Who);
  a=PartFun("Who");
  Keep("ran",ran);				//A's statement changed the program's variable
  Keep("loadB",PartLoad("Own/B"));
  Keep("whoB",Who);
  Keep("oldA",(*a)());
  Keep("main",PartFun("Main")!=NULL);		//The program's, not the part's
  Keep("onlyA",PartFun("OnlyA")!=NULL);		//The one before
  Keep("bad",PartLoad("Own/Bad"));
  Keep("afterbad",PartFun("Who")!=NULL);
  Keep("exe",PartLoad("Own/Exe"));
  Keep("steal",PartLoad("Own/Steal"));
  Keep("only",PartLoad("Own/Only"));
  Keep("deep",Err("Own/Deep"));			//Includes a file that wasn't counted
  Keep("again",PartLoad("Own/B"));		//After all those mistakes
  Keep("whoagain",Who);
  //Names and addresses that are wrong
  st=CAlloc(5000);
  MemSet(st,'x',4999);
  MemCpy(st,"Own/",4);
  if (Err(st)>=0) bad|=1;
  if (Err("Own/../Run")!=R3_EACCES) bad|=2;
  if (Err("Own/")!=R3_EACCES || Err("Own")!=R3_EACCES || Err("")!=R3_EACCES || Err("/")!=R3_EACCES) bad|=4;
  if (Err("Deep/D")!=R3_EACCES) bad|=8;		//There, but not named
  if (Err("C:/Programs/Parts/Own/A")!=R3_EACCES || Err("::/etc/SECRET")!=R3_EACCES) bad|=0x10;
  if (Err(0x100000)!=R3_EFAULT || Err(R3_HEAP+R3_HEAP_MAX-1)!=R3_EFAULT || Err(-1)!=R3_EFAULT) bad|=0x20;
  if (Err("../Run")!=R3_EACCES || Err("Own/../../Held/Own/A")!=R3_EACCES) bad|=0x40;
  if (Err("~/Music/M")!=R3_EACCES || Err("~/Ring3/x")!=R3_EACCES) bad|=0x80;
  if (Err("Own/A\"\n#include \"::/etc/SECRET")!=R3_EACCES) bad|=0x100;
  if (R3Sys(R3S_PART,R3P_FUN,0x100000)!=R3_EFAULT) bad|=0x200;
  if (R3Sys(R3S_PART,99,"Own/A")!=R3_ENOSYS) bad|=0x400;
  MemSet(&io,0,sizeof(CR3File));
  io.buf=0x100000;
  io.size=100;
  if (R3Sys(R3S_PART,R3P_LIST,"Own",&io)!=R3_EFAULT) bad|=0x800;
  io.buf=st;
  io.size=-5;
  if (R3Sys(R3S_PART,R3P_LIST,"Own",&io)!=R3_EFAULT) bad|=0x1000;
  io.size=0x7FFFFFFFFFFFFFFF;
  if (R3Sys(R3S_PART,R3P_LIST,"Own",&io)!=R3_EFAULT) bad|=0x2000;
  io.size=1;
  if (R3Sys(R3S_PART,R3P_LIST,"Own",&io)!=0 || st[1]!='w') bad|=0x4000;	//Not one letter more than fits
  if (R3Sys(R3S_PART,R3P_LIST,"Own",0x100000)!=R3_EFAULT) bad|=0x8000;
  io.size=5000;
  if (R3Sys(R3S_PART,R3P_LIST,"~/Music",&io)!=R3_EACCES || R3Sys(R3S_PART,R3P_LIST,"..",&io)!=R3_EACCES) bad|=0x10000;
  Keep("walls",bad);
  Keep("reg",RegWrite("Parts/Kept","I64 kept=2;\n"));
  //Someone changes one while it runs
  Keep("change",1);
  for (i=0;i<100 && !FileFind("changed.TXT");i++) Sleep(100);
  Keep("loadC",Err("Own/C"));
  //A stranger, and then nothing more
  Names("mine.TXT","~/Parts");
  Keep("loadMine",PartLoad("~/Parts/Mine"));
  Keep("whoMine",Who);
  Keep("net",NetAllowed);
  Keep("reg2",RegWrite("Parts/Kept","I64 kept=3;\n"));
  Keep("up",Err("~/Parts/../Music/M"));
  Keep("beside",PartLoad("~/Parts/Beside"));	//Includes one from another folder of the person's
  Keep("end",1);
}
Try;
;

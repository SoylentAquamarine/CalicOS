//Parts that can't be used: what is listed, what is found in them, and what they cost
#needs  parts	"Own" "two blanks and a tab: for the compiler it is the same"
#include "Needs"	//The other one is in there
extern class LkOuter;
I64 ran=0;
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Names(U8 *to,U8 *dir)
{
  U8 *st=PartNames(dir);
  FileWrite(to,st,StrLen(st));
}
U0 Mark(U8 *name)
{//The test writes down how much memory is used now
  U8 *st;
  I64 i;
  FileWrite("mark.TXT",name,StrLen(name));
  st=MStrPrint("%s-ok.TXT",name);
  for (i=0;i<200 && !FileFind(st);i++) Sleep(50);
}
U0 Times(U8 *part,I64 n)
{
  while (n-->0) PartLoad(part);
}
U0 Try()
{
  I64 i,res=0;
  I64 (*use)();
  Names("own.TXT","Own");
  Keep("var",PartLoad("Own/Var"));
  Keep("varfun",PartFun("thing")!=NULL);	//A variable is no function
  Keep("varwho",PartFun("Who")!=NULL);
  Keep("long",PartLoad("Own/Long"));		//Compiles, but there is no room for so many statements
  Mark("ghost");
  Keep("small",PartLoad("Own/Small"));		//It lies where Long would have been
  Keep("ghost",PartFun("Ghost")!=NULL);
  Times("Own/Bad",5);
  Keep("use",PartLoad("Own/Use")!=NULL);	//It has a class that Long filled in
  use=PartFun("Use");
  res=0;
  if (use) res=(*use)();
  Keep("used",res);
  Times("Own/Long",5);
  Mark("m0");
  Times("Own/Bad",50);
  Mark("m1");
  Times("Own/Long",20);
  Mark("m2");
  Names("mine.TXT","~/Leak");
  Keep("big",PartLoad("~/Leak/Big"));
  Keep("includes",PartLoad("~/Leak/Includes"));
  Keep("mineok",PartLoad("~/Leak/Mine"));
  for (i=0;i<100 && (res=R3Sys(R3S_PART,R3P_LOAD,"Own/Much"))!=R3_ENOMEM;i++);
  Keep("mistakes",i);
  Keep("nomore",res);
  Mark("m3");
  Keep("end",1);
}
Try;
;

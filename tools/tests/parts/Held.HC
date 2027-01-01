//The network and strange sources never come together. What it does depends on the run
#needs network "to test it"
#needs parts "Own" "to test them"
#needs parts "~/Held" "yours"
U0 Keep(I64 run,U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%d-%s.TXT",run,name);
  FileWrite(to,st,StrLen(st));
}
U0 Try()
{
  I64 run=1;
  U8 *st;
  if (st=FileRead("run.TXT")) run=Str2I64(st)+1;
  st=MStrPrint("%d",run);
  FileWrite("run.TXT",st,StrLen(st));
  if (run==2) {	//Always allowed by now, but first a stranger
    Keep(run,"mine",PartLoad("~/Held/Mine"));
    Keep(run,"net",NetAllowed);
    return;
  }
  Keep(run,"net",NetAllowed);
  st=PartNames("~/Held");
  Keep(run,"names",StrLen(st));
  Keep(run,"mine",R3Sys(R3S_PART,R3P_LOAD,"~/Held/Mine"));
  Keep(run,"own",PartLoad("Own/A"));
}
Try;
;

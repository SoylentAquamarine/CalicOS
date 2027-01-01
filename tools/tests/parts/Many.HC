//More and more of them, until the system says no
#needs parts "Own" "to test them"
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U0 Try()
{
  I64 n=0;
  while (n<200 && PartLoad("Own/A")) n++;
  Keep("many.TXT",n);
  Keep("why.TXT",R3Sys(R3S_PART,R3P_LOAD,"Own/A"));
}
I64 ran=0;
Try;
;

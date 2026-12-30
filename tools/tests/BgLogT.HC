//Output of a task without a window goes to the system log, not onto the screen (KeyDev.HC).
//Run at a terminal or over SSH: ExeFile("BgLogT.HC"); the last line says PASS or FAIL.
U0 BgT(I64 n)
{
  I64 i;
  for (i=0;i<20;i++) {
    "bgtest %d ",n;
    Yield;
    PutChars('line');	//One character at a time
    " %d $$FG,4$$red$$FG$$ 5$$$$\n",i;
    Sleep(5);
  }
}
I64 bg_pos=0;
Free(SysLogSince(&bg_pos));
Spawn(&BgT,1,"BgT1");Spawn(&BgT,2,"BgT2");
Sleep(1500);
U0 BgCheck()
{
  U8 *s=SysLogSince(&bg_pos),*p;
  I64 i,n,bad=0;
  for (n=1;n<3;n++)
    for (i=0;i<20;i++) {
      p=MStrPrint(" %d red 5",i);
      if (!StrMatch(p,s)) bad++;
      Free(p);
    }
  if (!StrMatch("bgtest 1",s) || !StrMatch("bgtest 2",s) || StrMatch("FG",s)) bad++;
  if (bad) "%s\nFAIL %d\n",s,bad;
  else "PASS\n";
  Free(s);
}
BgCheck;

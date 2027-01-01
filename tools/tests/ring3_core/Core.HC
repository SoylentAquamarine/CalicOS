//Files: a full disk, a file that someone else writes at the same time, and one that is too large
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Mark(U8 *name)
{//The test does something now, and then writes NAME-ok
  U8 *st=MStrPrint("%s-ok.TXT",name);
  I64 i;
  FileWrite("mark.TXT",name,StrLen(name));
  for (i=0;i<1200 && !FileFind(st);i++) Sleep(50);
}
I64 All(U8 *st,I64 n,I64 ch)
{
  I64 i;
  for (i=0;i<n;i++) if (st[i]!=ch) return FALSE;
  return TRUE;
}
U0 Try()
{
  U8 *st,*buf=CAlloc(0x800000);
  I64 i,n,bad=0,none=0,seen=0;
  Mark("m0");
  for (i=0;i<3;i++) if (FileRead("huge.TXT")) bad|=1;	//17 MB when it is unpacked
  Mark("m1");
  Keep("huge",bad);
  bad=0;
  Mark("race");				//Now its length changes all the time
  for (i=0;i<400;i++) {
    st=FileRead("race.TXT",&n);
    if (!st) none++;
    else if (n==300000 && All(st,n,'a')) seen|=1;
    else if (n==7000 && All(st,n,'b')) seen|=2;
    else bad++;
    Free(st);
  }
  Keep("bad",bad);
  Keep("none",none);
  Keep("seen",seen);
  Mark("full");				//Now the disk is full
  n=FileWrite("big.TXT",buf,0x800000);
  FileWrite("small.TXT","1",1);
  Mark("room");
  Keep("full",n);
  Keep("after",FileWrite("big.TXT",buf,0x100000));
  Keep("end",1);
}
Try;
;

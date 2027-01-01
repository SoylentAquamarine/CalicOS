//Looks into twenty folders that are there, a thousand times. The person says no: it may not ask for ever
U0 Go()
{
  I64 i,n=0;
  U8 *st;
  for (i=0;i<1000;i++) {
    st=MStrPrint("C:/Home/Many/d%d/a.TXT",i%20);
    if (i&1) {
      if (FileRead(st)) n++;
    } else if (FileFind(st)) n++;
    Free(st);
  }
  st=MStrPrint("%d %d",i,n);
  FileWrite("done.TXT",st,StrLen(st));
}
Go;
;

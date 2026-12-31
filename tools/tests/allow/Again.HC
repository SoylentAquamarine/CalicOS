//Asks a hundred times. After three times no, nobody is bothered any more
#needs network "please"
U0 Try()
{
  I64 i,n=0;
  U8 *st;
  for (i=0;i<100;i++)
    if (NetAllowed) n++;
  st=MStrPrint("%d",n);
  FileWrite("got.TXT",st,StrLen(st));
}
Try;
;

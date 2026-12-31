//Doesn't say that it needs the network: nobody is asked
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
Keep("connect.TXT",TCPConnect("10.0.2.2",PORT));
;

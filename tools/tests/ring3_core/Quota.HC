//Its folder is nearly full (the test makes a file look large). Two of these run at the same time
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Try()
{
  U8 *buf=CAlloc(0x100000);
  I64 i,both=0,had=0;
  Bool a=!FileFind("first.TXT");
  F64 t0;
  if (a) {
    Keep("first",1);
    Keep("more",FileWrite("new.DAT",buf,0x100000));	//There is no room for it
    Keep("same",FileWrite("old.DAT",buf,0x100000));	//As large as it is
    Keep("less",FileWrite("old.DAT",buf,1));
    Keep("ready",1);
  } else {
    while (!FileFind("ready.TXT")) Sleep(20);
  }
  t0=tS;			//Now a little less than 1 MB is free: room for one of 700 KB
  for (i=0;tS-t0<8;i++) {
    if (a) {
      if (FileWrite("a.DAT",buf,700000)) {
	had++;
	if (FileFind("b.DAT")) both++;
	Del("a.DAT");
      }
    } else if (FileWrite("b.DAT",buf,700000)) {
      had++;
      if (FileFind("a.DAT")) both++;
      Del("b.DAT");
    }
    Sleep(1+(i&3));
  }
  if (a) {
    Keep("aboth",both);
    Keep("ahad",had);
  } else {
    Keep("bboth",both);
    Keep("bhad",had);
  }
}
Try;
;

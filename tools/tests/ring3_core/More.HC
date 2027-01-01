//Limits and small things: the folder's room, names, Refresh, settings inside settings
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
U0 Try()
{
  U8 *name=CAlloc(200),*more;
  I64 i;
  F64 t0=tS;
  Refresh(60);
  Keep("sixty",(tS-t0)*1000);	//Two seconds
  t0=tS;
  Refresh;
  Keep("one",(tS-t0)*1000);
  MemSet(name,'n',120);
  for (i=29;i<90;i+=30) name[i]='/';
  Keep("n120",FileWrite(name,"1",1));
  name[120]='n';
  Keep("n121",FileWrite(name,"1",1));
  WinTitle("L0");
  for (i=1;i<=10;i++) {
    SettingsPush;
    name=MStrPrint("L%d",i);
    WinTitle(name);
  }
  for (i=0;i<3;i++) SettingsPop;
  Mark("title3");			//Back in what the seventh began with: L7
  for (i=0;i<7;i++) SettingsPop;
  Mark("title0");
  Mark("mem0");
  more=CAlloc(0x4000000);
  more[5]=1;
  Mark("mem1");
  Keep("end",1);
}
Try;
;

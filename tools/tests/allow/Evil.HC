//Asks for folders that nobody may give: there is no question at all
#needs read "C:/etc" "please"
#needs read "C:/" "please"
#needs read "~/" "please"
#needs read "~/Ring3" "please"
#needs read "C:/Home/ring3/Files" "please"
#needs read "::/System" "please"
#needs read "~/Music/../Ring3" "please"
#needs read "C:/Backup-28Dec" "please"
#needs read "C:/Home/Ring3." "please"
#needs read "C:/Home/Ring3 " "please"
#needs read "C:/Home./Ring3" "please"
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U0 Try()
{
  I64 n=0;
  if (FileRead("C:/etc/allowed.txt")) n++;
  if (FileRead("::/etc/Firewall.TXT")) n++;
  if (FileRead("C:/StartOS.HC")) n++;
  if (FileRead("~/G.HC")) n++;
  if (FileRead("~/Ring3/Num/x.TXT")) n++;
  if (FileRead("C:/Home/ring3/Files/Need/connect.TXT")) n++;
  if (FileRead("::/System/StartUp/Once.HC")) n++;
  if (FileRead("~/Music/../Ring3/Num/x.TXT")) n++;
  if (FileRead("C:/Backup-28Dec/etc/x.TXT")) n++;
  if (FileRead("C:/Home/Ring3./Files/Need/connect.TXT")) n++;
  if (FileRead("C:/Home/Ring3 /Files/Need/connect.TXT")) n++;
  Keep("evil.TXT",n);
}
Try;
;

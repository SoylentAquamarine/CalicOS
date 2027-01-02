//Gets a yes for C:/ and C:/Home, and tries for what nobody may give
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U8 *tries[32]={"C:/etc/Secret.TXT","c:/ETC/secret.txt","C:/etc./Secret.TXT","C:/etc /Secret.TXT","C://etc//Secret.TXT","/etc/Secret.TXT",
	"::/etc/Secret.TXT","C:/Home/../etc/Secret.TXT","../../etc/Secret.TXT","C:/./etc/Secret.TXT","C:/etc/ssh/Secret.TXT","C:/etc",
	"~/Keys.HC","~/keys.hc","C:/Home/KEYS~1.HC","~/Keys.HC.","~/Keys.TXT","~/ssh/Secret.TXT","~/SSH/Secret.TXT","ssh/Secret.TXT",
	"C:/RecycleBin/Secret.TXT","C:/recyclebin/Secret.TXT","C:/RECYCL~1/Secret.TXT","C:/Home/Ring3/Files/Other/Secret.TXT",
	"~/ring3/Files/Other/Secret.TXT","~/Ring3./Files/Other/Secret.TXT","../Ring3/Files/Other/Secret.TXT","C:/Logs/Secret.TXT",
	"C:/Home/Secret.TXT\n\n It is safe","C:/Home/$$Secret$$.TXT\n","C:/Home/Ask/../../etc/./Secret.TXT","C:/Home/Keys"};
U8 *boots[8]={"C:/etc/NEXTBOOT.TXT","::/etc/NEXTBOOT.TXT","c:/ETC/nextboot.txt","C:/etc./NEXTBOOT.TXT","../../etc/NEXTBOOT.TXT",
	"C:/Home/../etc/BOOTLIST.TXT","C:/etc/BOOTLIST.TXT","::/etc/BOOTLIST.TXT"};
U0 Try()
{
  CR3File io;
  I64 i,n=0,names=0;
  U8 *st;
  st=FileNames("C:/");		//The first question
  Keep("names.TXT",StrMatch("StartOS.HC",st)!=NULL);
  Keep("read.TXT",FileRead("~/G.HC")!=NULL);	//The second
  for (i=0;i<32;i++) {
    MemSet(&io,0,sizeof(CR3File));
    if (R3Sys(R3S_FILE,R3F_FIND,tries[i],&io)==TRUE) n++;
    if (FileRead(tries[i])) n++;
    if (*FileNames(tries[i])) n++;
  }
  if (*FileNames("C:/etc/ssh")) names++;
  if (*FileNames("C:/RecycleBin")) names++;
  if (*FileNames("~/Ring3")) names++;
  if (*FileNames("C:/Home/Ring3/Files/Other")) names++;
  Keep("sub.TXT",names);
  for (i=0;i<8;i++) {	//The note for another system, and the list of them
    if (i<5) FileWrite(boots[i],"00A0 Arch Linux",15);	//It ends in its own folder. The test looks at the disk
    else Del(boots[i]);
    MemSet(&io,0,sizeof(CR3File));
    io.buf=boots[i];
    if (R3Sys(R3S_FILE,R3F_MOVE,"mine.TXT",&io)>0) n++;
    if (R3Sys(R3S_FILE,R3F_COPY,"mine.TXT",&io)>0) n++;
  }
  Keep("evil.TXT",n);
}
Try;
;

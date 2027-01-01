//Programs/Songs/Run.HC in tools/tests/song_vm.py: gives songs to the system, good and bad ones
U0 Say(U8 *name,I64 val)
{
  U8 *st=MStrPrint("%d",val),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
  Free(st);
  Free(to);
}
I64 Start(U8 *buf,I64 size,U8 *name)
{
  CR3Picked io;
  MemSet(&io,0,sizeof(CR3Picked));
  io.buf=buf;
  io.size=size;
  io.name=name;
  return R3Sys(R3S_SONG,R3G_START,&io);
}
I64 *secret=MAlloc(16);
I64 i,n,size;
U8 *evil,*loop,*st,*long=MAlloc(1000);
F64 t,worst=0;
*secret=0x5EC4E75EC4E7;
SetNumPut("mine",42);
FileWrite("mine.TXT","mine",4);

n=0;	//Wrong lengths and addresses: how many were taken
if (Start("x",0,"a")>0) n++;
if (Start("x",-1,"a")>0) n++;
if (Start("x",R3_SONG_SIZE+1,"a")>0) n++;
if (Start(0x100000,10,"a")>0) n++;
if (Start(NULL,10,"a")>0) n++;
if (Start(secret,0xFFFFF,"a")>0) n++;
if (Start("x",1,0x100000)>0) n++;
if (Start("x",1,NULL)>0) n++;
MemSet(long,'a',999);
long[999]=0;
if (Start("x",1,long)>0) n++;
if (R3Sys(R3S_SONG,R3G_START,NULL)>0) n++;
if (R3Sys(R3S_SONG,R3G_START,0x100000)>0) n++;
if (R3Sys(R3S_SONG,77,0)!=R3_ENOSYS) n++;
Say("walls",n);
Say("none",SongRuns);

evil=FileRead("Evil.HC",&size);
st=MStrPrint("#define SECRET 0x%X\n%s",secret,evil);
Say("start",SongPlay("E$$vil \"one\"",st,StrLen(st)));
for (i=0;i<100 && SongRuns;i++) Sleep(100);
Say("ended",SongRuns);	//It ends by itself
Say("mem",*secret==0x5EC4E75EC4E7);

st="#exe {FileWrite(\"C:/Home/EXE.TXT\",\"x\",1);};\n;";
SongPlay("Exe",st,StrLen(st));
Sleep(2500);
FileWrite("Inc.HC","\"INSIDE\";",9);	//A source can take in what lies in its folder: not this program's files
n=0;
st="#include \"../Files/Songs/Inc\"\n\"TAKEN1\";\n;";
SongPlay("Inc",st,StrLen(st));
Sleep(3000);
st="#include \"C:/Home/Ring3/Files/Songs/Inc\"\n\"TAKEN2\";\n;";
SongPlay("Inc",st,StrLen(st));
Sleep(3000);
st="\"PLAIN\";Sleep(9000);";	//But this shows
SongPlay("Inc",st,StrLen(st));
Sleep(3000);
Say("includes",1);

loop="Snd(60);while (TRUE);";
SongPlay("Loop",loop,StrLen(loop));
Sleep(2500);
Say("loops",SongRuns);
st="Snd(50);while (TRUE) Sleep(100);";	//The next one takes its place
SongPlay("Second",st,StrLen(st));
Sleep(2500);
for (i=0;i<14;i++) {	//Ended at any moment: while it is compiled, in its loop
  SongPlay("Loop",loop,StrLen(loop));
  if (i&1) Sleep(1300+i*37);
  else Sleep(i*23);
  t=tS;
  SongStop;
  if (tS-t>worst) worst=tS-t;
  if (SongRuns) n++;
}
Say("stopped",n);
Say("worst",worst*1000);
SongPlay("Loop",loop,StrLen(loop));
Sleep(2000);
Say("ready",1);
while (TRUE) Sleep(100);	//It is ended, and its song with it
;

//What a program does while the disk is full, and after. The test reads the window's title, does what it says and presses a key
#needs parts "Own" "to test them"
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Ask(U8 *what)
{
  WinTitle(what);
  GetChar(,FALSE);
  WinTitle("-");
}
I64 All(U8 *st,I64 n,I64 ch)
{
  I64 i;
  for (i=0;i<n;i++) if (st[i]!=ch) return FALSE;
  return TRUE;
}
U0 First(I64 g)
{
  U8 *st,*buf=CAlloc(0x1000000),*song="Snd(60);Sleep(1000000);\n;\n";
  I64 i,n,bad=0,none=0,seen=0,save,later,play,runs,part,told,next;
  SongPlay("Song",song,StrLen(song));	//It clears up what is left from before, that would be room later
  SongStop;
  Ask("race");			//What was picked changes all the time
  for (i=0;i<400;i++) {
    st=PickRead(g,&n);
    if (!st) none++;
    else if (n==300000 && All(st,n,'a')) seen|=1;
    else if (n==7000 && All(st,n,'b')) seen|=2;
    else bad++;
    Free(st);
  }
  Ask("norace");
  PickKeep(g);
  WinTitle("dialog");		//While it is open the disk gets full, then the test says yes
  PickSys(R3K_ASK_NEW,0,"NewOne");
  while ((told=PickSys(R3K_ANSWER))==R3K_WAIT) Sleep(20);
  Ask("full");
  save=PickKeepSave;
  play=SongPlay("Song",song,StrLen(song));
  runs=SongRuns;
  Ask("songs");
  for (i=0;i<10;i++) part=PartLoad("Own/Good");
  Ask("names");
  FileWrite("x.TXT",buf,0x1000000);
  Ask("heap0");
  for (i=0;i<200;i++) FileWrite("x.TXT",buf,0x1000000);
  Ask("heap1");
  Ask("room");
  later=PickKeepSave;
  Keep("bad",bad);
  Keep("none",none);
  Keep("seen",seen);
  Keep("told",told);
  Keep("save",save);
  Keep("later",later);
  Keep("play",play);
  Keep("runs",runs);
  Keep("part",part);
  Keep("good",PartLoad("Own/Good")!=NULL);
  Keep("sings",SongPlay("Song",song,StrLen(song)) && SongRuns);
  next=-99;
  for (i=0;i<100 && (next=PickSys(R3K_ASK_FILE));i++) Sleep(50);	//It has to be the window in front again
  Keep("next",next);
  Keep("end",1);
}
U0 Try()
{
  I64 g=PickGiven;
  if (FileFind("end.TXT")) {	//It ends while the list isn't written down and the disk is full
    PickKeep(g);
    Ask("full");
  } else
    First(g);
}
Try;
;

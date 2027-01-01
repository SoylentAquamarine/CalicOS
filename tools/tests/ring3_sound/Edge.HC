//A stream that runs empty on purpose, one that someone else stopped, and no sound card
I16 *pcm=CAlloc(4*4096);
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Try()
{
  CSoundStream *t;
  I64 i,n;
  if (FileFind("nocard.TXT")) {	//The second time there is none
    t=SoundStreamNew;
    Keep("none",t!=NULL);
    return;
  }
  if (!(t=SoundStreamNew)) return;
  SoundPut(t,pcm,4096);
  Sleep(500);			//The card finds it empty before the program can say that this was all
  SoundLast(t);
  SoundGet(t);
  Keep("last",n=t->gaps);
  SoundFlush(t);		//Another song
  SoundPut(t,pcm,4096);
  Sleep(500);
  SoundPut(t,pcm,4096);
  Sleep(500);
  SoundGet(t);
  Keep("again",t->gaps-n);	//This is one
  SoundStreamDel(t);
  t=SoundStreamNew;
  SoundPut(t,pcm,4096);
  FileWrite("off.TXT","x",1);	//The test stops all sounds now
  for (i=0;i<200 && !FileFind("offok.TXT");i++) Sleep(50);
  Keep("put",SoundPut(t,pcm,1024));
  Keep("there",t->here);
}
Try;
;

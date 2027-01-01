//Plays a tone it makes itself, and tries what a program must not do with sound
I16 *pcm;
I64 phase=0;
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n),*to=MStrPrint("%s.TXT",name);
  FileWrite(to,st,StrLen(st));
}
U0 Tone(I64 frames,I64 half)
{//Square wave: half is how many frames up, and as many down
  I64 i;
  for (i=0;i<frames;i++,phase++) {
    if (phase/half&1) pcm[i*2]=pcm[i*2+1]=8000;
    else pcm[i*2]=pcm[i*2+1]=-8000;
  }
}
U0 Try()
{
  CSoundStream *t;
  I64 i,n,bad=0,a,b;
  pcm=CAlloc(4*65536);
  //Without a stream
  for (i=1;i<8;i++)
    if (R3Sys(R3S_SOUND,i,pcm,16)!=R3_EACCES) bad|=1;
  //Sizes that are wrong
  if (R3Sys(R3S_SOUND,R3O_OPEN,0)!=R3_EFAULT || R3Sys(R3S_SOUND,R3O_OPEN,1000)!=R3_EFAULT
	|| R3Sys(R3S_SOUND,R3O_OPEN,-1024)!=R3_EFAULT || R3Sys(R3S_SOUND,R3O_OPEN,131072)!=R3_EFAULT
	|| R3Sys(R3S_SOUND,R3O_OPEN,0x8000000000000000)!=R3_EFAULT) bad|=2;
  t=SoundStreamNew(32768);
  Keep("open",t!=NULL);
  if (!t) return;
  Keep("card",t->card);
  SoundPause(t,TRUE);
  if (R3Sys(R3S_SOUND,R3O_PUT,pcm,0)!=R3_EFAULT || R3Sys(R3S_SOUND,R3O_PUT,pcm,-1)!=R3_EFAULT
	|| R3Sys(R3S_SOUND,R3O_PUT,pcm,0x4000000000000001)!=R3_EFAULT) bad|=4;
  if (R3Sys(R3S_SOUND,R3O_PUT,0x100000,16)!=R3_EFAULT || R3Sys(R3S_SOUND,R3O_PUT,-16,16)!=R3_EFAULT
	|| R3Sys(R3S_SOUND,R3O_PUT,R3_HEAP+R3_HEAP_MAX-16,16)!=R3_EFAULT) bad|=8;
  if (R3Sys(R3S_SOUND,R3O_STATE,0x100000)!=R3_EFAULT || R3Sys(R3S_SOUND,R3O_STATE,-1)!=R3_EFAULT) bad|=0x10;
  if (R3Sys(R3S_SOUND,99,0)!=R3_ENOSYS || R3Sys(R3S_SOUND,-1,0)!=R3_ENOSYS) bad|=0x20;
  SoundGet(t);
  if (t->in || t->out) bad|=0x40;			//Nothing of all that went in
  n=SoundPut(t,pcm,65536);
  if (n!=32768 || SoundRoom(t) || SoundPut(t,pcm,100)) bad|=0x80;	//Only as much as fits
  Sleep(300);
  SoundGet(t);
  if (t->out) bad|=0x100;				//Paused
  SoundFlush(t);
  if (SoundRoom(t)!=32768) bad|=0x200;
  R3Sys(R3S_SOUND,R3O_VOL,-5);
  R3Sys(R3S_SOUND,R3O_VOL,1<<40);
  SoundVol(t,256);
  Keep("walls",bad);
  //Two seconds of 441 Hz
  a=t->in;
  SoundPause(t,FALSE);
  for (i=0;i<88200;) {
    if (SoundRoom(t)>=2048) {
      Tone(2048,50);
      i+=SoundPut(t,pcm,2048);
    } else
      Sleep(10);
  }
  SoundLast(t);
  for (i=0;i<300 && SoundGet(t) && t->out<t->in;i++) Sleep(10);
  Keep("played",t->out-a);
  Keep("gaps",t->gaps);
  Keep("here",t->here);
  SoundStreamDel(t);
  Keep("closed",R3Sys(R3S_SOUND,R3O_PUT,pcm,16));	//After closing
  b=0;
  for (i=0;i<50;i++) if (SoundStreamNew(65536)) b++;	//Each new one ends the old one
  Keep("many",b);
}
Try;
;

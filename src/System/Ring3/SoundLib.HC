//SoundLib.HC - sound that is made while it plays, for programs in ring 3. The names are the system's
//own (Drivers/Sound.HC). A program has one stream; a new one ends the old one.
#define SND_RATE	44100
class CSoundStream
{
  I64	in,out,		//Frames put in and played since the start. SoundGet brings them up to date
	size,gaps;
  Bool	here,		//FALSE: another program stopped all sounds, and nothing fits any more. Then take a new one
	card;		//There is a sound card
};
CSoundStream r3_stream;
Bool SoundGet(CSoundStream *t)
{//Where it is now. FALSE: it isn't there any more
  CR3Sound st;
  t->here=FALSE;
  if (R3Sys(R3S_SOUND,R3O_STATE,&st)) return FALSE;
  t->in=st.in;
  t->out=st.out;
  t->size=st.size;
  t->gaps=st.gaps;
  t->here=st.here;
  t->card=st.card;
  return t->here;
}
U0 SoundVol(CSoundStream *t,I64 vol)
{//0-256
  no_warn t;
  R3Sys(R3S_SOUND,R3O_VOL,vol);
}
Bool SoundCard()
{//Is there a sound card?
  return R3Sys(R3S_SOUND,R3O_OPEN,0)!=R3_ENODEV;
}
CSoundStream *SoundStreamNew(I64 frames=32768,I64 vol=256)
{//frames: how much fits, a power of two from 1024 to 65536. NULL: no sound card (see SoundCard), or too
//many programs are playing
  if (R3Sys(R3S_SOUND,R3O_OPEN,frames)) return NULL;
  SoundVol(&r3_stream,vol);
  SoundGet(&r3_stream);
  return &r3_stream;
}
I64 SoundRoom(CSoundStream *t)
{//How many frames can be put in now
  if (!SoundGet(t)) return 0;
  return t->size-(t->in-t->out);
}
I64 SoundPut(CSoundStream *t,I16 *pcm,I64 frames)
{//Signed 16-bit, left and right, 44100 a second. Returns how many frames fitted. 0: full, or not t->here
  I64 n;
  if (frames<=0) return 0;
  n=R3Sys(R3S_SOUND,R3O_PUT,pcm,MinI64(frames,65536));
  if (n==R3_EACCES) t->here=FALSE;
  if (n<0) return 0;
  t->in+=n;
  return n;
}
U0 SoundFlush(CSoundStream *t)
{//Throw away what hasn't been played
  R3Sys(R3S_SOUND,R3O_FLUSH);
  SoundGet(t);
}
U0 SoundPause(CSoundStream *t,Bool on)
{
  no_warn t;
  R3Sys(R3S_SOUND,R3O_PAUSE,on);
}
U0 SoundLast(CSoundStream *t,Bool on=TRUE)
{//Nothing comes after what is in it now: when it runs empty, that is no gap. SoundFlush takes it back
  no_warn t;
  R3Sys(R3S_SOUND,R3O_LAST,on);
}
U0 SoundStreamDel(CSoundStream *t)
{
  if (!t) return;
  R3Sys(R3S_SOUND,R3O_CLOSE);
  t->here=FALSE;
}

#help_index "Sound;Devices"
//Sound for any card: a small mixer, and a few functions for programs to call.
//A card's driver calls SoundFill() from its interrupt whenever it needs more samples.
//Everything in SoundFill() is integer math, because interrupts don't save the FPU.

#define SND_RATE		44100
#define SND_VOICES	8

#define SND_OFF		0
#define SND_SINE		1
#define SND_SQUARE	2
#define SND_PCM		3	//Recorded sound: signed 16-bit, stereo, SND_RATE
#define SND_DRY		1
#define SND_DRY_OK	2
#define SND_STREAM	4	//The same, handed over in pieces while it plays

public class CSoundStream
{//The program only changes in, the interrupt only changes out: no lock is needed
  I16	*ring;
  I64	size,		//in frames, a power of two
	in,out,		//Frames put in and played since the start
	gaps;		//Times the card found it empty in the middle
  I64	voice;
  Bool	pause,ending,	//ending: empty is the end, not a gap
	dry,		//SND_DRY: it ran empty. That is a gap if more comes. SND_DRY_OK: as it should be
	pad[5];
  CTask	*task;		//When this task is gone the sound stops at once. NULL: nobody's
  I64	task_num;
};

public class CSoundVoice
{
  I64	type,
	phase,step,	//Position in a wave, as a 32-bit fraction
	vol;		//0-256
  I16	*pcm;
  I64	pos,frames;
  Bool	loop;
  CSoundStream *stream;
};

CSoundVoice sound_voices[SND_VOICES];
I16 sound_sine[1024];
CHwDev *sound_dev=NULL;
public I64 sound_volume=100;	//0-100, for everything together. Set in SoundWin.HC.
public Bool sound_mute=FALSE;	//Silent, and the volume stays for later
public I64 sound_blks=0; //Blocks sent to the card so far

#define SND_RECENT	4096		//frames, a power of two
I16 *sound_recent=ACAlloc(SND_RECENT*4);	//What was sent to the card last, before the volume
I64 sound_recent_n=0;

U0 SoundFill(I16 *dst,I64 frames)
{//Mix all voices into dst. Called from interrupts.
  I64 i,l,r,s,volume=sound_volume;
  CSoundVoice *v;
  CSoundStream *t;
  if (sound_mute) volume=0;
  v=sound_voices;
  for (i=0;i<SND_VOICES;i++,v++)
    if (v->type==SND_STREAM && (t=v->stream) && t->task && (!TaskValidate(t->task) || t->task->task_num!=t->task_num))
      v->type=SND_OFF;		//Its memory is given back later (Ring3/Stream.HC)
  while (frames--) {
    l=r=0;
    v=sound_voices;
    for (i=0;i<SND_VOICES;i++,v++) {
      if (v->type==SND_PCM) {
	l+=(v->pcm[v->pos*2]*v->vol)>>8;
	r+=(v->pcm[v->pos*2+1]*v->vol)>>8;
	if (++v->pos>=v->frames) {
	  v->pos=0;
	  if (!v->loop)
	    v->type=SND_OFF;
	}
      } else if (v->type==SND_STREAM) {
	t=v->stream;
	if (!t->pause)
	  if (t->out<t->in) {
	    s=t->out&(t->size-1);
	    l+=(t->ring[s*2]*v->vol)>>8;
	    r+=(t->ring[s*2+1]*v->vol)>>8;
	    if (t->dry==SND_DRY && t->out) t->gaps++;	//Only now: the program may say too late that it was the end
	    t->out++;
	    t->dry=FALSE;
	  } else if (t->ending)
	    t->dry=SND_DRY_OK;
	  else if (!t->dry)
	    t->dry=SND_DRY;
      } else if (v->type) {
	if (v->type==SND_SINE)
	  s=sound_sine[v->phase>>22];
	else if (v->phase&0x80000000)
	  s=-32767;
	else
	  s=32767;
	s=(s*v->vol)>>8; //In Calico C >> comes before *
	l+=s;
	r+=s;
	v->phase=(v->phase+v->step)&0xFFFFFFFF;
      }
    }
    s=(sound_recent_n++&(SND_RECENT-1))*2;
    sound_recent[s]=ClampI64(l,-32768,32767);
    sound_recent[s+1]=ClampI64(r,-32768,32767);
    *dst++=ClampI64((l*volume)/100,-32768,32767);
    *dst++=ClampI64((r*volume)/100,-32768,32767);
  }
  sound_blks++;
}

I64 SoundVoiceFree()
{
  I64 i;
  for (i=0;i<SND_VOICES;i++)
    if (!sound_voices[i].type)
      return i;
  return -1;
}

public I64 SoundTone(F64 freq,I64 type=SND_SINE,I64 vol=64)
{//Start a tone. Returns its voice number for SoundOff(), or -1 if all are busy.
  I64 i=SoundVoiceFree;
  CSoundVoice *v;
  if (i>=0) {
    v=&sound_voices[i];
    v->phase=0;
    v->step=freq*4294967296.0/SND_RATE;
    v->vol=vol;
    v->type=type; //Last, because the interrupt looks at it
  }
  return i;
}

public I64 SoundPlay(I16 *pcm,I64 frames,Bool loop=FALSE,I64 vol=256)
{//Play a recorded sound. Keep pcm in memory until it ends.
  I64 i=SoundVoiceFree;
  CSoundVoice *v;
  if (i>=0 && frames>0) {
    v=&sound_voices[i];
    v->pcm=pcm;
    v->pos=0;
    v->frames=frames;
    v->loop=loop;
    v->vol=vol;
    v->type=SND_PCM;
  }
  return i;
}

public CSoundStream *SoundStreamNew(I64 frames=32768,I64 vol=256)
{//For sound that is made or read while it plays. Fill it with SoundPut(), end with SoundStreamDel().
//frames: how much fits, a power of two. NULL: all voices are busy.
  I64 i,flags;
  CSoundStream *t;
  if (frames<1024 || frames&(frames-1)) return NULL;
  t=ACAlloc(sizeof(CSoundStream));
  t->ring=ACAlloc(frames*4);
  t->size=frames;
  flags=GetRFlags;
  CLI
  i=SoundVoiceFree;
  if (i>=0) {
    t->voice=i;
    sound_voices[i].stream=t;
    sound_voices[i].vol=vol;
    sound_voices[i].type=SND_STREAM;
  }
  SetRFlags(flags);
  if (i<0) {
    Free(t->ring);
    Free(t);
    return NULL;
  }
  return t;
}

public I64 SoundRoom(CSoundStream *t)
{//How many frames can be put in now
  return t->size-(t->in-t->out);
}

public I64 SoundPut(CSoundStream *t,I16 *pcm,I64 frames)
{//Add sound: signed 16-bit, left and right, 44100 a second. Returns how many frames fitted.
  I64 n=MinI64(frames,SoundRoom(t)),i=t->in&(t->size-1),first=MinI64(n,t->size-i);
  if (n<=0) return 0;
  MemCpy(t->ring+i*2,pcm,first*4);
  MemCpy(t->ring,pcm+first*2,(n-first)*4);
  t->in+=n;			//Last: from here the interrupt may play it
  return n;
}

public U0 SoundFlush(CSoundStream *t)
{//Throw away what hasn't been played, for another song or place
  I64 flags=GetRFlags;
  CLI
  t->out=t->in;
  t->dry=SND_DRY_OK;		//Not a gap
  t->ending=FALSE;		//That was the last of the song before
  SetRFlags(flags);
}

public U0 SoundStreamDel(CSoundStream *t)
{
  I64 flags;
  CSoundVoice *v;
  if (!t) return;
  v=&sound_voices[t->voice];
  flags=GetRFlags;
  CLI
  if (v->type==SND_STREAM && v->stream==t) v->type=SND_OFF; //SoundOff() may have given it away
  SetRFlags(flags);
  Free(t->ring);
  Free(t);
}

public I64 SoundRecent(I16 *dst,I64 frames)
{//Copy the last frames sent to the card, for pictures that move with the music.
  I64 i,j=sound_recent_n-frames;
  if (frames>SND_RECENT || j<0) return 0;
  for (i=0;i<frames;i++,j++)
    dst(U32 *)[i]=sound_recent(U32 *)[j&(SND_RECENT-1)];
  return frames;
}

public U0 SoundOff(I64 voice=-1)
{//Stop one voice, or all of them.
  I64 i;
  if (voice<0)
    for (i=0;i<SND_VOICES;i++)
      sound_voices[i].type=SND_OFF;
  else if (voice<SND_VOICES)
    sound_voices[voice].type=SND_OFF;
}

public U0 SoundStop()
{//Stop all sounds and the sound card.
  SoundOff;
  if (sound_dev) {
    (*sound_dev->driver->snd_stop)(sound_dev);
    sound_dev=NULL;
  }
}

public Bool SoundStart()
{//Start the first sound card that has a driver.
  CHwDev *hw=hw_dev_head.next;
  SoundStop;
  while (hw!=&hw_dev_head) {
    if (hw->driver && hw->driver->snd_start && (*hw->driver->snd_start)(hw)) {
      sound_dev=hw;
      return TRUE;
    }
    hw=hw->next;
  }
  return FALSE;
}

U0 SoundInit()
{
  I64 i;
  for (i=0;i<1024;i++)
    sound_sine[i]=32767.0*Sin(2*pi*i/1024);
  MemSet(sound_voices,0,sizeof(sound_voices));
}
SoundInit;

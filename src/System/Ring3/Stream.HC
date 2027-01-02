//Stream.HC - sound that a program in ring 3 makes while it plays: music, film (docs/ring3/README.md, "Sound")
//A program has one stream, so there is no number to guess. The samples are copied into the system's
//memory, and only the system's memory is played. It needs no question, like the beeps.
#define R3_SOUNDS	4	//Of the mixer's eight places: the others stay for the system
#define R3_SOUND_MAX	65536	//Frames in one, a second and a half: 256 KB
class CR3Stream
{
  CTask	*task;
  I64	task_num;
  CSoundStream *t;
};
CR3Stream r3_sounds[R3_SOUNDS];
MemSet(r3_sounds,0,sizeof(r3_sounds));

U0 R3SoundEnd(CTask *task)
{//Give back what this task has, and what tasks left that are gone. SoundFill silenced those already
  CR3Stream *s;
  CSoundStream *t;
  I64 i;
  for (i=0;i<R3_SOUNDS;i++) {
    s=&r3_sounds[i];
    if (s->task && (s->task==task || !TaskValidate(s->task) || s->task->task_num!=s->task_num)) {
      t=s->t;
      s->t=NULL;
      s->task=NULL;
      SoundStreamDel(t);
    }
  }
}

I64 R3SoundOpen(I64 frames)
{
  CR3Stream *s=NULL;
  CSoundStream *t;
  I64 i,flags;
  if (!sound_dev) return R3_ENODEV;	//Nobody would take the samples out, and the program would wait for ever
  if (!(1024<=frames<=R3_SOUND_MAX) || frames&(frames-1)) return R3_EFAULT;
  R3SoundEnd(Fs);	//Its old one, if it had one
  for (i=0;i<R3_SOUNDS && !s;i++)
    if (!r3_sounds[i].task) s=&r3_sounds[i];
  if (!s) return R3_ENOMEM;
  flags=GetRFlags;
  CLI	//If this task is ended in between, nobody would know whose it is
  try
    t=SoundStreamNew(frames);
  catch {	//No room. Else the program would end with interrupts off
    t=NULL;
    Fs->catch_except=TRUE;
  }
  if (t) {
    t->task_num=Fs->task_num;
    t->task=Fs;		//From here SoundFill looks whether it is still there
    s->t=t;
    s->task_num=Fs->task_num;
    s->task=Fs;
  }
  SetRFlags(flags);
  if (!t) return R3_ENOMEM;
  return 0;
}

I64 R3Sound(CR3Proc *p,I64 what,I64 a,I64 b)
{
  CR3Stream *s=NULL;
  CSoundStream *t;
  CSoundVoice *v;
  CR3Sound *st;
  I64 i;
  Bool here;
  if (Gs->num) return R3_ENOSYS;	//The mixer runs on processor 0, and CLI stops only that one
  if (what==R3O_OPEN) return R3SoundOpen(a);
  for (i=0;i<R3_SOUNDS && !s;i++)
    if (r3_sounds[i].task==Fs && r3_sounds[i].task_num==Fs->task_num) s=&r3_sounds[i];
  if (!s) return R3_EACCES;
  t=s->t;
  v=&sound_voices[t->voice];
  here=v->type==SND_STREAM && v->stream==t;	//FALSE: someone stopped all sounds
  switch (what) {
    case R3O_PUT:	//(samples,frames)
      if (!(0<b<=R3_SOUND_MAX)) return R3_EFAULT;
      if (!here) return R3_EACCES;	//Nobody would hear it. Without a sound card it is never here
      R3Arm(p);
      if (!R3UserOk(p,a,b*4)) return R3_EFAULT;
      return SoundPut(t,a,b);	//Copies each once
    case R3O_STATE:	//(CR3Sound *)
      R3Arm(p);
      if (!R3UserOk(p,a,sizeof(CR3Sound),TRUE)) return R3_EFAULT;
      st=a;
      st->in=t->in;
      st->out=t->out;
      st->size=t->size;
      st->gaps=t->gaps;
      st->here=here;
      st->card=sound_dev!=NULL;
      return 0;
    case R3O_FLUSH:
      SoundFlush(t);
      return 0;
    case R3O_PAUSE:
      t->pause=a!=0;
      return 0;
    case R3O_LAST:
      t->ending=a!=0;
      return 0;
    case R3O_VOL:
      if (here) v->vol=ClampI64(a,0,256);
      return 0;
    case R3O_CLOSE:
      R3SoundEnd(Fs);
      return 0;
  }
  return R3_ENOSYS;
}
;

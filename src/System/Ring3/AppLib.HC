//AppLib.HC - for programs in ring 3: sprites, physics, music, menus, settings. Mostly the system's own
//sources, compiled into the program.
import U8 *Color2Str(U8 *buf,CColorROPU32 c);
#include "::/System/Adam/Gr/SpriteNew"
#include "::/System/Adam/Gr/GrSpritePlot"

CWinMgrGlbls winmgr;
winmgr.fps=WINMGR_FPS;
#include "::/System/Adam/AMathODE"
U0 R3Odes()
{//What moves by itself, before each picture
  CTask *t=adam_task;
  winmgr.updates++;
  winmgr.ode_time=0;
  do {
    ODEsUpdate(t);
    t=t->next_task;
  } while (t!=adam_task);
  winmgr.last_ode_time=winmgr.ode_time;
}
fp_r3_odes=&R3Odes;

F64 Ona2Freq(I8 ona)
{//Ona=60 is 440.0Hz
  if (!ona) return 0;
  return 440.0/32*2.0`(ona/12.0);
}
I8 Freq2Ona(F64 freq)
{
  if (freq>0) return ClampI64(12*Log2(32.0/440.0*freq),1,I8_MAX);
  return 0;
}
U0 SndRst()
{
  Snd;
}
#include "::/System/Adam/ASnd"

Bool Blink(F64 Hz=2.5)
{//TRUE, then FALSE, then TRUE, so many times a second
  if (!Hz) return 0;
  R3State;
  return ToI64(cnts.jiffies*2*Hz/JIFFY_FREQ)&1;
}
I64 ScanChar()
{
  I64 ch=0;
  if (ScanKey(&ch)) return ch;
  return 0;
}
I64 GetChar(I64 *_scan_code=NULL,Bool echo=TRUE,Bool raw_cursor=FALSE)
{//Wait for a key that is a letter
  I64 ch;
  no_warn raw_cursor;
  do ch=GetKey(_scan_code);
  while (!ch);
  if (echo) PutChars(ch);
  return ch;
}
I64 PressAKey()
{
  "Press a key to continue\n";
  return GetChar(,FALSE);
}
U0 MsSet(I64 x=I64_MAX,I64 y=I64_MAX,I64 z=I64_MAX,I64 l=I64_MAX,I64 r=I64_MAX)
{//Move the pointer, inside the window
  no_warn z,l,r;
  if (x==I64_MAX) x=ms.pos.x;
  if (y==I64_MAX) y=ms.pos.y;
  R3Sys(R3S_WIN,R3W_MOUSE,x,y);
  R3State;
}

Bool DocCursor(Bool show=OFF,CDoc *doc=NULL)
{
  no_warn doc;
  return R3Sys(R3S_WIN,R3W_CURSOR,show);
}
Bool AutoComplete(Bool val=OFF)
{
  return R3Sys(R3S_WIN,R3W_WORDS,val);
}
CMenu *MenuPush(U8 *st)
{
  R3Sys(R3S_WIN,R3W_MENU,st);
  return NULL;
}
U0 MenuPop()
{
  R3Sys(R3S_WIN,R3W_MENU_POP);
}
Bool PopUpOk(U8 *header=NULL,U8 *footer=NULL)
{
  U8 *st;
  Bool res;
  if (!header) header="";
  if (!footer) footer="";
  st=MStrPrint("%s%s",header,footer);
  res=R3Sys(R3S_WIN,R3W_OK,st,StrLen(st));
  Free(st);
  return res;
}

CTaskSettings *SettingsPush(CTask *task=NULL,I64 flags=0)
{
  CTaskSettings *s=CAlloc(sizeof(CTaskSettings));
  no_warn task,flags;
  s->draw_it=Fs->draw_it;
  s->task_end_cb=Fs->task_end_cb;
  if (s->song_task=Fs->song_task) Suspend(s->song_task);
  if (s->animate_task=Fs->animate_task) Suspend(s->animate_task);
  Fs->song_task=Fs->animate_task=NULL;
  s->next=Fs->next_settings;
  Fs->next_settings=s;
  R3Sys(R3S_WIN,R3W_PUSH);
  return s;
}
U0 SettingsPop(CTask *task=NULL,I64 flags=0)
{
  CTaskSettings *s=Fs->next_settings;
  no_warn task,flags;
  if (!s) return;
  Fs->next_settings=s->next;
  Fs->draw_it=s->draw_it;
  Fs->task_end_cb=s->task_end_cb;
  if (Fs->animate_task) Kill(Fs->animate_task);
  if (Fs->animate_task=s->animate_task) Suspend(s->animate_task,FALSE);
  if (Fs->song_task) Kill(Fs->song_task);
  if (Fs->song_task=s->song_task) Suspend(s->song_task,FALSE);
  Free(s);
  Snd;
  R3Sys(R3S_WIN,R3W_POP);
  R3State;
}

Bool RegDft(U8 *path,U8 *val,Bool is_adam_entry=FALSE)
{//R3Make has put the setting in front of the program
  no_warn path,val,is_adam_entry;
  return TRUE;
}
I64 RegExe(U8 *path)
{
  no_warn path;
  return 0;
}
Bool RegWrite(U8 *path,U8 *fmt,...)
{//Keep a setting until the next time
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv);
  Bool res=!R3Sys(R3S_REG,path,st);
  Free(st);
  return res;
}
;

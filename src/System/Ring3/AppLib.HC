//AppLib.HC - for programs in ring 3: sprites, physics, music, menus, settings. Mostly the system's own
//sources, compiled into the program.
import U8 *Color2Str(U8 *buf,CColorROPU32 c);
#include "::/System/Adam/Gr/SpriteNew"
#include "::/System/Adam/Gr/GrSpritePlot"
#include "::/System/Adam/Gr/SpriteTrans"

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
  R3Time;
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
{//Move the pointer, inside the window; z is the wheel
  no_warn l,r;
  if (x==I64_MAX) x=ms.pos.x;
  if (y==I64_MAX) y=ms.pos.y;
  if (z==I64_MAX) z=ms.pos.z;
  R3Sys(R3S_WIN,R3W_MOUSE,(x&0xFFFF)|(y&0xFFFF)<<16,z);
  R3State;
}

Bool DocCursor(Bool show=OFF,CDoc *doc=NULL)
{
  no_warn doc;
  return R3Sys(R3S_WIN,R3W_CURSOR,show);
}
Bool DocScroll(Bool show=OFF,CDoc *doc=NULL)
{//A window has its scroll bars when it needs them
  no_warn show,doc;
  return TRUE;
}
U0 TaskDerivedValsUpdate(CTask *task=NULL,Bool update_z_buf=TRUE)
{//How large is the window now?
  no_warn task,update_z_buf;
  R3State;
}
Bool AutoComplete(Bool val=OFF)
{
  return R3Sys(R3S_WIN,R3W_WORDS,val);
}
Bool Cd(U8 *dirname=NULL,Bool make_dirs=FALSE)
{//In a program only for the #includes behind it, and those were found when it was compiled
  CR3File io;
  no_warn make_dirs;
  if (!dirname) dirname="~";
  return R3Sys(R3S_FILE,R3F_CD,dirname,&io)!=0;	//Below 0: it isn't a command line
}
CMenu *MenuPush(U8 *st)
{
  R3Sys(R3S_WIN,R3W_MENU,st);
  return NULL;
}
CMenuEntry r3_menu_entry;
CMenuEntry *MenuEntryFind(CMenu *haystack_menu,U8 *needle_full_name)
{//The menu is the system's: a mark set here doesn't show. MenuMark does that
  no_warn haystack_menu,needle_full_name;
  return &r3_menu_entry;
}
Bool MenuMark(U8 *name,Bool on)
{//The mark at an entry of its menu: "Song/Record"
  return R3Sys(R3S_WIN,R3W_MARK,name,on)==TRUE;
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
U8 *r3_nums=NULL;	//Its saved numbers: "name=number", one a line
U8 *R3NumFind(U8 *name)
{//The line of this number, or NULL
  U8 *st;
  I64 n=StrLen(name);
  if (!r3_nums) {
    r3_nums=CAlloc(R3_NUMS_MAX);
    R3Sys(R3S_WIN,R3W_NUMS,r3_nums);
  }
  for (st=r3_nums;*st;) {
    if (!StrNCmp(st,name,n) && st[n]=='=') return st;
    while (*st && *st!='\n') st++;
    if (*st) st++;
  }
  return NULL;
}
I64 SetNum(U8 *name,I64 dft,I64 lo=I64_MIN,I64 hi=I64_MAX)
{//A saved number, or dft if there is none or it is outside lo to hi. They are the program's own
  U8 *st=R3NumFind(name);
  I64 i;
  if (!st) return dft;
  i=Str2I64(st+StrLen(name)+1);
  if (lo<=i<=hi) return i;
  return dft;
}
U0 SetNumPut(U8 *name,I64 val)
{//Change a number and save them all
  U8 *st=R3NumFind(name),*end,*buf;
  if (st) {
    for (end=st;*end && *end!='\n';end++);
    if (*end) end++;
    StrCpy(st,end);
  }
  buf=MStrPrint("%s%s=%d\n",r3_nums,name,val);
  if (StrLen(buf)<R3_NUMS_MAX) StrCpy(r3_nums,buf);
  Free(buf);
  R3Sys(R3S_WIN,R3W_NUMS_PUT,r3_nums);
}
Bool OneTimePopUp(U8 *_flags,I64 flag_num,U8 *msg)
{//A message, until its box "Do not show this msg again" is ticked
  if (Bt(_flags,flag_num) || R3Sys(R3S_WIN,R3W_ONCE,msg,StrLen(msg))!=TRUE) return FALSE;
  LBts(_flags,flag_num);
  return TRUE;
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
  s->pad[0]=!R3Sys(R3S_WIN,R3W_PUSH);	//The window keeps its own too, but only 8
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
  Snd;
  if (s->pad[0]) R3Sys(R3S_WIN,R3W_POP);
  Free(s);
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

//Letters at fixed places. Only inside draw_it: they go into the picture made each time
Bool TextChar(CTask *task,Bool allow_border=FALSE,I64 x,I64 y,I64 d)
{//d: the letter, and above it the letter's color and the background's
  CDC *dc=gr.dc2;
  no_warn task,allow_border;
  if (!(0<=x<=Fs->win_right) || !(0<=y<=Fs->win_bottom)) return FALSE;
  dc->color=d>>12&15;
  GrRect(dc,x*FONT_WIDTH,y*FONT_HEIGHT,FONT_WIDTH,FONT_HEIGHT);
  dc->color=d>>8&15;
  GrPutChar(dc,x*FONT_WIDTH,y*FONT_HEIGHT,d&255);
  return TRUE;
}
Bool TextLenStr(CTask *task,I64 x,I64 y,I64 len,I64 attr,U8 *s)
{
  I64 i;
  for (i=0;i<len;i++)
    TextChar(task,FALSE,x+i,y,attr&~255|s[i]);
  return TRUE;
}
Bool TextLenAttrStr(CTask *task,I64 x,I64 y,I64 len,U32 *_attr)
{
  I64 i;
  for (i=0;i<len;i++)
    TextChar(task,FALSE,x+i,y,_attr[i]);
  return TRUE;
}
Bool TextLenAttr(CTask *task,I64 x,I64 y,I64 len,I64 attr)
{
  I64 i;
  for (i=0;i<len;i++)
    TextChar(task,FALSE,x+i,y,attr);
  return TRUE;
}
U0 TextPrint(CTask *task,I64 x,I64 y,I64 attr,U8 *fmt,...)
{
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  TextLenStr(task,x,y,StrLen(buf),attr<<8,buf);
  Free(buf);
}

I64 R3Pick(U8 *header,U8 *footer,U8 *lines)
{//Which line was chosen, or below 0
  U8 *st;
  I64 res;
  if (!header) header="";
  if (!footer) footer="";
  st=MStrPrint("%s%s",header,footer);
  res=R3Sys(R3S_PICK,st,lines,StrLen(lines));
  Free(st);
  return res;
}
I64 PopUpRangeI64(I64 lo,I64 hi,I64 step=1,U8 *header=NULL,U8 *footer=NULL)
{//Choose a number
  U8 *st=MAlloc(24*501),*dst=st;
  I64 i,n=0;
  *st=0;
  for (i=lo;i<=hi && n<500;i+=step,n++) {
    StrPrint(dst,"%d\n",i);
    dst+=StrLen(dst);
  }
  i=R3Pick(header,footer,st);
  Free(st);
  if (i<0) return i;
  return lo+i*step;
}
F64 PopUpRangeF64(F64 lo,F64 hi,F64 step,U8 *fmt="%9.4f",U8 *header=NULL,U8 *footer=NULL)
{
  U8 *st=MAlloc(80*501),*dst=st;
  I64 i,n=0;
  F64 d;
  *st=0;
  for (d=lo;d<=hi && n<500;d+=step,n++) {
    StrPrint(dst,fmt,d);
    CatPrint(dst,"\n");
    dst+=StrLen(dst);
  }
  i=R3Pick(header,footer,st);
  Free(st);
  if (i<0) return i;
  return lo+i*step;
}
F64 PopUpRangeF64Exp(F64 lo,F64 hi,F64 factor,U8 *fmt="%9.4f",U8 *header=NULL,U8 *footer=NULL)
{
  U8 *st=MAlloc(80*501),*dst=st;
  I64 i,n=0;
  F64 d;
  *st=0;
  for (d=lo;d<=hi && n<500;d*=factor,n++) {
    StrPrint(dst,fmt,d);
    CatPrint(dst,"\n");
    dst+=StrLen(dst);
  }
  i=R3Pick(header,footer,st);
  Free(st);
  if (i<0) return i;
  for (d=lo;i>0;i--) d*=factor;
  return d;
}
Bool View(Bool top=FALSE)
{//The person reads the text in the window, until Esc or Shift-Esc. FALSE for the second. It begins with the end, or the top
  return R3Sys(R3S_WIN,R3W_VIEW,top)==TRUE;
}
U0 DocTop(CDoc *doc=NULL)
{//The text in its window is the system's, and always shows its end
  no_warn doc;
}
U0 DocMax(CTask *task=NULL)
{//Nothing but text is in the way
  no_warn task;
}
U0 DocBottom(CDoc *doc=NULL)
{
  no_warn doc;
}
#include "::/System/Ring3/AskLib"
#include "::/System/Ring3/NetLib"
#include "::/System/Ring3/SoundLib"
#include "::/System/Ring3/PickLib"
#include "::/System/Adam/Ctrls/CtrlsBttn"
//A song: a source that runs as a program of its own, without any rights, in a small window. See Song.HC
Bool SongPlay(U8 *name,U8 *buf,I64 size)
{//The one that played before ends
  CR3Picked io;
  MemSet(&io,0,sizeof(CR3Picked));
  io.buf=buf;
  io.size=size;
  io.name=name;
  return R3Sys(R3S_SONG,R3G_START,&io)==TRUE;
}
U0 SongStop()
{
  R3Sys(R3S_SONG,R3G_STOP);
}
Bool SongRuns()
{
  return R3Sys(R3S_SONG,R3G_RUNS)==TRUE;
}
;

U8 *DictRecord(I64 index)
{//One word and all its tagged strings. Leave an extra terminator at the block boundary.
  U8 *buf=CAlloc(2*ACD_BLK_SIZE+2);
  if (R3Sys(R3S_WIN,R3W_DICT,buf,index)>0) return buf;
  Free(buf);
  return NULL;
}

Bool DocMesh(CSpriteMeshU8s *mesh)
{//Put a copyable mesh in the window's document
  I64 size=sizeof(CSpriteMeshU8s)+mesh->vertex_cnt*sizeof(CD3I32)+mesh->tri_cnt*sizeof(CMeshTri)+1;
  return R3Sys(R3S_WIN,R3W_MESH,mesh,size)==TRUE;
}

I64 PopUpColorLighting(U8 *header=NULL)
{
  I64 i,j,k;
  U8 *lines=CAlloc(4096),*side,*range;
  for (j=0;j<4;j++) {
    side="Single";
    if (j&1) side="Double";
    range="Full";
    k=8;
    if (j&2) {
      range="Half";
      k=16;
    }
    for (i=0;i<k;i++)
      StrPrint(lines+StrLen(lines),"%s-sided %s-range %Z\n",side,range,i,"ST_COLORS");
  }
  i=R3Pick(header,"Choose lighting and color\n",lines);
  Free(lines);
  if (i<0) return -1;
  if (i<8) return i;
  if (i<16) return ROPF_TWO_SIDED+i-8;
  if (i<32) return ROPF_HALF_RANGE_COLOR+i-16;
  return ROPF_TWO_SIDED+ROPF_HALF_RANGE_COLOR+i-32;
}
;

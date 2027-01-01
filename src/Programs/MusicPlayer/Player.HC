//Player.HC - the music player's window and its list.
//
//Two tasks. MupTask makes the sound, a little ahead of time, and is the only one that touches the song.
//The window's task draws and listens to keys and the mouse, and only leaves wishes: want, seek, pause.
//So the music goes on while the window waits for an answer, such as which folder to add.

#define MUP_MAX		500		//Songs in the list
#define MUP_CHUNK	2048

#define MUP_PREV	1
#define MUP_PLAY	2
#define MUP_NEXT	3
#define MUP_REPEAT	4
#define MUP_SEEK	5
#define MUP_VOL		6
#define MUP_ADD		7
#define MUP_FOLDER	8
#define MUP_REMOVE	9
#define MUP_BAR		10
#define MUP_ROW		100		//And up: a line of the list

#define MUP_TOP		126		//Where the list starts
#define MUP_LINE	18

class CPlayer
{
  U8	*list[MUP_MAX];		//Their names
  I64	num[MUP_MAX];		//The system's numbers for them: the person picked them
  I64	n,cur,sel,top,		//Songs, the playing one or -1, the chosen one, the first one shown
	want,seek,		//Wishes: a song's number, a place in frames. -1: none
	base,len,		//Where the song started in the stream; its length in frames
	vol,t_vol,fails,wheel,down;	//down: the button being pressed
  CMod	*mod;
  CSoundStream *t;
  I16	*buf;
  CTask	*win;
  Bool	no_card,playing,pause,ended,repeat,quit,done,cur_gone,pad;
  U8	name[STR_LEN],msg[STR_LEN];
};

Bool MupIsSong(U8 *file)
{
  U8 *e=StrLastOcc(file,".");
  if (!e) return FALSE;
  return !StrICmp(e,".MOD");
}

I64 MupRows(CTask *task)
{
  return MaxI64(1,(task->pix_height-MUP_TOP-36)/MUP_LINE);
}

U0 MupShow(CPlayer *p,I64 i)
{//Choose line i, and move the list so that it can be seen
  I64 rows=MupRows(p->win);
  p->sel=ClampI64(i,0,MaxI64(0,p->n-1));
  if (p->sel<p->top) p->top=p->sel;
  if (p->sel>=p->top+rows) p->top=p->sel-rows+1;
}

I64 MupAdd(CPlayer *p,I64 num)
{//Its place in the list. Each song is there once: the same file has the same number. -1: full
  I64 i;
  U8 name[STR_LEN];
  for (i=0;i<p->n;i++)
    if (p->num[i]==num) return i;
  if (p->n>=MUP_MAX) {
    StrCpy(p->msg,"The list is full");
    return -1;
  }
  PickInfo(num,name);
  p->num[p->n]=num;
  p->list[p->n]=StrNew(name);
  return p->n++;
}

U0 MupSave(CPlayer *p)
{//The system remembers the songs, and gives numbers for them at the next start
  I64 i;
  Bool ok=TRUE;
  for (i=0;i<p->n;i++)
    if (!PickKeep(p->num[i])) ok=FALSE;
  if (!PickKeepSave || !ok) StrCpy(p->msg,"The list can't be saved");
}

U0 MupLoad(CPlayer *p)
{
  I64 num=0;
  while (num=PickKept(num)) MupAdd(p,num);
}

U0 MupRemove(CPlayer *p,I64 i)
{
  U8 *st;
  if (!(0<=i<p->n)) return;
  st=p->list[i];
  PickClose(p->num[i]);
  p->n--;
  MemCpy(&p->list[i],&p->list[i+1],(p->n-i)*8);	//Goes up, so the overlap is no problem
  MemCpy(&p->num[i],&p->num[i+1],(p->n-i)*8);
  Free(st);
  if (i==p->cur) p->cur_gone=TRUE;	//It plays on. The next one is now in its place
  if (i<=p->cur) p->cur--;
  if (i==p->want) p->want=-1;		//Asked for, not started yet
  else if (i<p->want) p->want--;
  MupShow(p,p->sel);
  MupSave(p);
}

I64 MupAddFolder(CPlayer *p,I64 folder)
{//Every song in a folder. Returns how many it found, -1 if not all had room.
  U8 *names=PickNames(folder),*st,*end;
  I64 n=0,num;
  for (st=names;*st && n>=0;st=end) {
    for (end=st;*end && *end!='\n';end++);
    if (*end) *end++=0;
    if (MupIsSong(st) && (num=PickIn(folder,st))) {
      if (MupAdd(p,num)<0) {
	PickClose(num);
	n=-1;
      } else
	n++;
    }
  }
  Free(names);
  if (n) MupSave(p);
  return n;
}

//---------------------------------------------------------------- The sound's task

I64 MupPos(CPlayer *p)
{//What is being heard now, in frames from the start of the song
  if (!p->mod || !p->t) return 0;
  return ClampI64(p->t->out-p->base,0,p->len);
}

U0 MupClose(CPlayer *p)
{
  if (p->t) SoundFlush(p->t);
  ModDel(p->mod);
  p->mod=NULL;
  p->len=0;
}

Bool MupStream(CPlayer *p)
{//Our place in the mixer. Another program may have stopped all sounds: then take a new one
  I64 pos;
  if (p->t) {
    if (SoundGet(p->t)) {
      if (p->vol!=p->t_vol) SoundVol(p->t,p->vol*256/100);
      p->t_vol=p->vol;
      return TRUE;
    }
    pos=MupPos(p);
    SoundStreamDel(p->t);
    p->t=NULL;
    if (p->mod && p->seek<0) p->seek=pos;
  }
  p->t=SoundStreamNew(32768,p->vol*256/100);
  p->t_vol=p->vol;
  if (!p->t) StrCpy(p->msg,"Too many programs are playing");
  else if (p->mod && p->seek<0) p->seek=0;
  return p->t!=NULL;
}

U0 MupStop(CPlayer *p)
{//Nothing more to play. The mixer has only eight places: give ours back
  p->playing=FALSE;
  MupClose(p);
  SoundStreamDel(p->t);
  p->t=NULL;
}

U0 MupOpen(CPlayer *p,I64 i)
{//Song number i, from its beginning
  U8 *src;
  I64 size=0,num;
  MupClose(p);
  p->seek=-1;
  if (!(0<=i<p->n)) {
    MupStop(p);
    return;
  }
  p->cur=i;
  p->cur_gone=FALSE;
  num=p->num[i];
  StrCpy(p->name,p->list[i]);
  *p->msg=0;
  if (!PickInfo(num,,&size)) StrCpy(p->msg,"This file isn't there");
  else if (size>R3K_SIZE_MAX) StrCpy(p->msg,"Too long for a song");
  else {
    if (!(src=PickRead(num,&size))) StrCpy(p->msg,"This file can't be read");
    else if (!(p->mod=ModOpen(src,size))) StrCpy(p->msg,"This is no MOD song");
    Free(src);
  }
  if (!p->mod) {			//Try the next one, but not around in a circle for ever
    if (p->want>=0) return;		//Another one was chosen meanwhile
    if (++p->fails<p->n) {
      if (p->cur+1<p->n) p->want=p->cur+1;
      else if (p->repeat) p->want=0;
    }
    if (p->want<0) MupStop(p);
    return;
  }
  p->fails=0;
  if (*p->mod->title) StrCpy(p->name,p->mod->title);
  p->len=ModLength(p->mod);
  p->seek=0;
  p->playing=TRUE;
}

U0 MupFill(CPlayer *p)
{//Keep the stream full
  CSoundStream *t;
  I64 n;
  if (!p->mod || !p->playing || !MupStream(p)) return;
  t=p->t;
  if (p->seek>=0) {
    n=ClampI64(p->seek,0,p->len);
    p->seek=-1;
    SoundFlush(t);
    ModStart(p->mod);
    ModMake(p->mod,NULL,n);
    p->base=t->in-n;
    p->ended=FALSE;
    SoundLast(t,FALSE);
  }
  SoundPause(t,p->pause);
  while (!p->ended && SoundRoom(t)>=MUP_CHUNK) {
    n=MinI64(MUP_CHUNK,p->len-(t->in-p->base));	//len: a song without an end stops after an hour
    if (n>0) n=ModMake(p->mod,p->buf,n);
    if (n>0) SoundPut(t,p->buf,n);
    else {
      p->ended=TRUE;
      SoundLast(t);
    }
  }
  if (p->ended && !p->pause && t->out>=t->in) {	//All of it was heard
    if (p->cur+1<p->n) p->want=p->cur+1;
    else if (p->repeat && p->n) p->want=0;
    else MupStop(p);
  }
}

U0 MupTask(CPlayer *p)
{
  I64 i,num,look=0;
  while (!p->quit) {
    if (cnts.jiffies>=look) {
      look=cnts.jiffies+JIFFY_FREQ/10;
      if (num=PickGiven) {			//Opened in Files. The last one plays
	while (num) {
	  if ((i=MupAdd(p,num))>=0) {
	    p->fails=0;
	    p->pause=FALSE;
	    p->want=i;
	    MupShow(p,i);
	  }
	  num=PickGiven;
	}
	MupSave(p);
      }
    }
    if (p->want>=0) {
      i=p->want;
      p->want=-1;
      MupOpen(p,i);
    }
    MupFill(p);
    Sleep(15);
  }
  MupClose(p);
  SoundStreamDel(p->t);
  p->t=NULL;
  p->done=TRUE;
}

//---------------------------------------------------------------- The window

U0 MupDigit(CDC *dc,I64 x,I64 y,I64 d,I64 c)
{//A large digit of seven bars, 16 wide and 30 high
  U8 *bars="\x77\x24\x5D\x6D\x2E\x6B\x7B\x25\x7F\x6F";
  I64 b=bars[d];
  if (b&1) WFBox(dc,x+3,y,10,4,c);
  if (b&2) WFBox(dc,x,y+2,4,12,c);
  if (b&4) WFBox(dc,x+12,y+2,4,12,c);
  if (b&8) WFBox(dc,x+3,y+13,10,4,c);
  if (b&0x10) WFBox(dc,x,y+16,4,12,c);
  if (b&0x20) WFBox(dc,x+12,y+16,4,12,c);
  if (b&0x40) WFBox(dc,x+3,y+26,10,4,c);
}

U0 MupTime(CDC *dc,I64 x,I64 y,I64 secs,I64 c)
{
  I64 m=MinI64(secs/60,99);
  secs%=60;
  if (m>9) MupDigit(dc,x,y,m/10,c);
  MupDigit(dc,x+20,y,m%10,c);
  WFBox(dc,x+41,y+8,4,4,c);
  WFBox(dc,x+41,y+19,4,4,c);
  MupDigit(dc,x+50,y,secs/10,c);
  MupDigit(dc,x+70,y,secs%10,c);
}

U0 MupTri(CDC *dc,I64 x,I64 y,I64 h,Bool right,I64 c)
{//A triangle, h high and half as wide
  I64 i,w;
  for (i=0;i<h;i++) {
    w=MinI64(i,h-1-i)+1;
    if (right) WFBox(dc,x,y+i,w,1,c);
    else WFBox(dc,x+(h+1)/2-w,y+i,w,1,c);
  }
}

U0 MupBtn(CDC *dc,I64 x,I64 y,I64 w,Bool down,U8 *st=NULL)
{
  WFBox(dc,x,y,w,26,TH_BUTTON);
  WFBevel(dc,x,y,w,26,down);
  if (st) WFPrint(dc,x+MaxI64(4,(w-GrSmoothLen(st,FALSE))/2),y+5,st,w-6);
}

I64 MupVolX(I64 w)
{
  return MaxI64(214,w-118);
}

U0 MupDraw(CTask *task,CDC *dc)
{
  CPlayer *p=task->user_data;
  I64 i,c,x,y,n,w=task->pix_width,h=task->pix_height,rows=MupRows(task),pos,lh;
  U8 st[STR_LEN];
  if (!p) return;
  if (task==sys_focus_task && ms.pos.z!=p->wheel) p->top+=(ms.pos.z-p->wheel)*2;
  p->wheel=ms.pos.z;
  p->top=ClampI64(p->top,0,MaxI64(0,p->n-rows));
  pos=MupPos(p);
  WFBox(dc,0,0,w,h,TH_BUTTON);
//The display
  WFBox(dc,6,6,w-12,54,TH_SELECT);
  WFBevel(dc,6,6,w-12,54,TRUE);
  MupTime(dc,14,18,pos/SND_RATE,TH_SELECT_TEXT);
  if (*p->name) {
    n=0;
    if (GrSmoothLen(p->name,FALSE)>w-132) {	//Too long: it rolls by
      n=ToI64(tS*4)%(StrLen(p->name)+8)-8;
      if (n<0) n=0;
    }
    WFPrint(dc,116,12,p->name+n,w-128,TH_SELECT_TEXT);
  } else
    WFPrint(dc,116,12,"Music",w-128,TH_SELECT_TEXT);
  if (p->no_card) StrCpy(st,"No sound card found");
  else if (*p->msg) StrCpy(st,p->msg);
  else if (p->mod && p->pause) StrCpy(st,"Paused");
  else if (p->mod && p->cur_gone) StrCpy(st,"No longer in the list");
  else if (p->mod) StrPrint(st,"%d of %d, %d:%02d",p->cur+1,p->n,p->len/SND_RATE/60,p->len/SND_RATE%60);
  else if (p->n==1) StrCpy(st,"1 song");
  else if (p->n) StrPrint(st,"%d songs",p->n);
  else StrCpy(st,"Add songs to begin");
  WFPrint(dc,116,34,st,w-128,TH_SELECT_TEXT);
//Where in the song
  WFBox(dc,8,68,w-16,10,TH_SHADOW);
  WFBevel(dc,8,68,w-16,10,TRUE);
  if (p->len) {
    x=8+(w-26)*pos/p->len;
    WFBox(dc,9,69,x-8,8,TH_SELECT);
    WFBox(dc,x,66,10,14,TH_BUTTON);
    WFBevel(dc,x,66,10,14);
  }
//Buttons
  c=TH_BUTTON_TEXT;
  y=88;
  MupBtn(dc,8,y,34,p->down==MUP_PREV);
  WFBox(dc,17,y+7,3,12,c);
  MupTri(dc,22,y+7,13,FALSE,c);
  MupBtn(dc,46,y,44,p->down==MUP_PLAY);
  if (p->mod && p->playing && !p->pause) {
    WFBox(dc,61,y+6,5,14,c);
    WFBox(dc,70,y+6,5,14,c);
  } else
    MupTri(dc,64,y+5,16,TRUE,c);
  MupBtn(dc,94,y,34,p->down==MUP_NEXT);
  MupTri(dc,104,y+7,13,TRUE,c);
  WFBox(dc,113,y+7,3,12,c);
  MupBtn(dc,136,y,64,p->repeat || p->down==MUP_REPEAT,"Repeat");
//Volume: a wedge
  x=MupVolX(w);
  n=w-10-x;
  for (i=0;i<n;i++) {
    lh=2+i*18/MaxI64(n,1);
    if (i<n*p->vol/100) WFBox(dc,x+i,y+23-lh,1,lh,TH_SELECT);
    else WFBox(dc,x+i,y+23-lh,1,lh,TH_SHADOW);
  }
  WFBox(dc,x+(n-6)*p->vol/100,y+2,6,22,TH_BUTTON);
  WFBevel(dc,x+(n-6)*p->vol/100,y+2,6,22);
//The list
  WFBox(dc,8,MUP_TOP-2,w-16,rows*MUP_LINE+4,TH_WINDOW);
  WFBevel(dc,8,MUP_TOP-2,w-16,rows*MUP_LINE+4,TRUE);
  for (i=0;i<rows && p->top+i<p->n;i++) {
    n=p->top+i;
    y=MUP_TOP+i*MUP_LINE;
    c=TH_WINDOW_TEXT;
    if (n==p->sel) {
      WFBox(dc,9,y,w-32,MUP_LINE,TH_SELECT);
      c=TH_SELECT_TEXT;
    }
    if (n==p->cur && !p->cur_gone && p->mod) MupTri(dc,13,y+4,10,TRUE,c);
    WFPrint(dc,24,y+1,p->list[n],w-52,c);
  }
  lh=rows*MUP_LINE;
  WFBox(dc,w-23,MUP_TOP-1,14,lh+2,TH_SCROLLBAR);
  if (p->n>rows) {
    n=MaxI64(16,lh*rows/p->n);
    y=MUP_TOP+(lh-n)*p->top/(p->n-rows);
    WFBox(dc,w-23,y,14,n,TH_BUTTON);
    WFBevel(dc,w-23,y,14,n);
  }
  y=h-30;
  MupBtn(dc,8,y,86,p->down==MUP_ADD,"Add song");
  MupBtn(dc,98,y,96,p->down==MUP_FOLDER,"Add folder");
  MupBtn(dc,198,y,76,p->down==MUP_REMOVE,"Remove");
}

I64 MupHit(CPlayer *p,I64 x,I64 y)
{//What is at this place in the window
  I64 w=Fs->pix_width,h=Fs->pix_height,rows=MupRows(Fs),i;
  if (64<=y<84 && 6<=x<w-6) return MUP_SEEK;
  if (88<=y<114) {
    if (8<=x<42) return MUP_PREV;
    if (46<=x<90) return MUP_PLAY;
    if (94<=x<128) return MUP_NEXT;
    if (136<=x<200) return MUP_REPEAT;
    if (x>=MupVolX(w)-6) return MUP_VOL;
  }
  if (MUP_TOP<=y<MUP_TOP+rows*MUP_LINE) {
    if (w-24<=x<w-8) return MUP_BAR;
    i=p->top+(y-MUP_TOP)/MUP_LINE;
    if (8<=x<w-24 && i<p->n) return MUP_ROW+i;
  }
  if (h-30<=y<h-4) {
    if (8<=x<94) return MUP_ADD;
    if (98<=x<194) return MUP_FOLDER;
    if (198<=x<274) return MUP_REMOVE;
  }
  return 0;
}

U0 MupGo(CPlayer *p,I64 i)
{//Play song i
  if (!(0<=i<p->n)) return;
  p->fails=0;
  p->pause=FALSE;
  p->want=i;
  MupShow(p,i);
}

U0 MupDo(CPlayer *p,I64 what)
{
  U8 name[STR_LEN];
  I64 n,f,near=0;
  if (p->sel<p->n) near=p->num[p->sel];	//Look for more in the chosen song's folder
  switch (what) {
    case MUP_PREV:			//Back to its beginning, or right at the beginning the one before
      n=p->cur-1;
      if (p->cur_gone) n++;		//The one before has taken its number
      if (p->mod && (MupPos(p)>3*SND_RATE || n<0)) p->seek=0;
      else MupGo(p,n);
      break;
    case MUP_PLAY:
      if (p->mod && p->playing) p->pause=!p->pause;
      else MupGo(p,p->sel);
      break;
    case MUP_NEXT:
      if (p->cur+1<p->n) MupGo(p,p->cur+1);
      else if (p->repeat) MupGo(p,0);
      break;
    case MUP_REPEAT:
      p->repeat=!p->repeat;
      SetNumPut("music_repeat",p->repeat);
      break;
    case MUP_ADD:
      if (f=PickFile(near)) {
	PickInfo(f,name);
	if (!MupIsSong(name)) {
	  StrCpy(p->msg,"Only .MOD songs so far");
	  PickClose(f);
	} else {
	  *p->msg=0;
	  n=MupAdd(p,f);
	  if (n>=0) {
	    MupShow(p,n);
	    MupSave(p);
	  }
	}
      } else
	*p->msg=0;
      break;
    case MUP_FOLDER:
      *p->msg=0;
      if (f=PickFolder(near)) {
	n=p->n;
	if (!MupAddFolder(p,f)) StrCpy(p->msg,"No songs in that folder");
	else if (p->n>n) MupShow(p,n);
	PickClose(f);
      }
      break;
    case MUP_REMOVE:
      MupRemove(p,p->sel);
      break;
  }
}

U0 MupDrag(CPlayer *p,I64 what)
{//Until the mouse button is let go
  I64 x,y,w,lh=MupRows(Fs)*MUP_LINE;
  do {
    w=Fs->pix_width;
    x=ms.pos.x-Fs->pix_left;
    y=ms.pos.y-Fs->pix_top;
    if (what==MUP_VOL) p->vol=ClampI64((x-MupVolX(w)-3)*100/MaxI64(1,w-16-MupVolX(w)),0,100);
    else if (what==MUP_BAR) p->top=ClampI64((y-MUP_TOP)*p->n/lh-MupRows(Fs)/2,0,MaxI64(0,p->n-MupRows(Fs)));
    Sleep(15);
  } while (ms.lb);
  if (what==MUP_SEEK && p->mod) p->seek=ClampI64((x-13)*p->len/MaxI64(1,w-26),0,p->len);
  if (what==MUP_VOL) SetNumPut("music_volume",p->vol);
}

Bool MupKey(CPlayer *p,I64 ch,I64 sc)
{//FALSE: close
  switch (ch) {
    case CH_ESC:
    case CH_SHIFT_ESC:
      return FALSE;
    case ' ':
      MupDo(p,MUP_PLAY);
      break;
    case '\n':
      MupGo(p,p->sel);
      break;
    case 'p':
    case 'P':
      MupDo(p,MUP_PREV);
      break;
    case 'n':
    case 'N':
      MupDo(p,MUP_NEXT);
      break;
    case 'r':
    case 'R':
      MupDo(p,MUP_REPEAT);
      break;
    case 'a':
    case 'A':
      MupDo(p,MUP_ADD);
      break;
    case 'f':
    case 'F':
      MupDo(p,MUP_FOLDER);
      break;
    case '+':
    case '=':
    case '-':
      if (ch=='-') p->vol=MaxI64(0,p->vol-5);
      else p->vol=MinI64(100,p->vol+5);
      SetNumPut("music_volume",p->vol);
      break;
    case 0:
      switch (sc.u8[0]) {
	case SC_CURSOR_UP:
	  MupShow(p,p->sel-1);
	  break;
	case SC_CURSOR_DOWN:
	  MupShow(p,p->sel+1);
	  break;
	case SC_PAGE_UP:
	  MupShow(p,p->sel-MupRows(Fs));
	  break;
	case SC_PAGE_DOWN:
	  MupShow(p,p->sel+MupRows(Fs));
	  break;
	case SC_HOME:
	  MupShow(p,0);
	  break;
	case SC_END:
	  MupShow(p,p->n-1);
	  break;
	case SC_CURSOR_LEFT:
	  if (p->mod) p->seek=MaxI64(0,MupPos(p)-10*SND_RATE);
	  break;
	case SC_CURSOR_RIGHT:
	  if (p->mod) p->seek=MinI64(p->len,MupPos(p)+10*SND_RATE);
	  break;
	case SC_DELETE:
	  MupDo(p,MUP_REMOVE);
	  break;
      }
      break;
  }
  return TRUE;
}

public U0 MusicPlayer()
{//Plays MOD songs. A second one brings the first to the front.
  CPlayer *p;
  I64 i,a1,a2,msg;
  Bool go=TRUE;
  if (PickOnlyOne) return;
  p=CAlloc(sizeof(CPlayer));
  p->win=Fs;
  p->cur=p->want=p->seek=-1;
  p->vol=SetNum("music_volume",80,0,100);
  p->repeat=SetNum("music_repeat",0,0,1);
  p->buf=CAlloc(MUP_CHUNK*4);
  p->wheel=ms.pos.z;
  SettingsPush;
  AutoComplete;
  WinBorder(ON);
  WinTallNew;
  WinTitle("Music");
  DocCursor;
  DocClear;
  DocScroll;
  WinSize(19,60,5,46);
  if (p->t=SoundStreamNew(1024)) {	//Only to ask whether there is a sound card
    p->no_card=!p->t->card;
    SoundStreamDel(p->t);
    p->t=NULL;
  }
  MupLoad(p);
  Fs->user_data=p;
  Fs->draw_it=&MupDraw;
  R3Sys(R3S_WIN,R3W_CLICKS,ON);	//Else a double-click is Esc
  Spawn(&MupTask,p,"Music sound",,Fs);
  try {
    while (go) {
      msg=GetMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_UP|1<<MSG_MS_L_D_DOWN|1<<MSG_MS_L_D_UP);
      switch (msg) {
	case MSG_KEY_DOWN:
	  go=MupKey(p,a1,a2);
	  break;
	case MSG_MS_L_DOWN:
	  i=MupHit(p,a1,a2);
	  if (i>=MUP_ROW) p->sel=i-MUP_ROW;
	  else if (i==MUP_SEEK || i==MUP_VOL || i==MUP_BAR) MupDrag(p,i);
	  else p->down=i;
	  break;
	case MSG_MS_L_D_DOWN:
	  i=MupHit(p,a1,a2);
	  if (i>=MUP_ROW) MupGo(p,i-MUP_ROW);
	  else if (i==MUP_SEEK || i==MUP_VOL || i==MUP_BAR) MupDrag(p,i);
	  else p->down=i;
	  break;
	case MSG_MS_L_UP:
	case MSG_MS_L_D_UP:
	  i=p->down;
	  p->down=0;
	  if (i && i==MupHit(p,a1,a2)) {
	    MupDo(p,i);
	  }
	  break;
      }
    }
  } catch
    Fs->catch_except=TRUE;
  p->quit=TRUE;
  while (!p->done) Sleep(10);
  Fs->draw_it=NULL;
  Refresh;
  Fs->user_data=0;
  for (i=0;i<p->n;i++) Free(p->list[i]);
  Free(p->buf);
  Free(p);
  SettingsPop;
}

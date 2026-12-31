//Host.HC - a program in ring 3 that has a window: the system's side (docs/ring3/README.md)
//
//The program runs in the task of the window it was started in. It draws in its own memory and hands
//over the finished picture (R3S_FRAME); the window manager shows our copy of it. Nothing of the
//program is ever called from here, and every address it gives is checked. After anything that may
//give up the turn, R3Arm comes before its memory is touched: another program's may be in place.

class CR3Win
{
  CDC	*dc;		//The last picture
  Bool	sound;		//It left a note on
};

U0 R3DrawIt(CTask *task,CDC *dc)
{//The window manager wants the window's contents
  CR3Proc *p=task->r3_proc;
  CR3Win *w;
  if (p && (w=p->win) && w->dc)
    GrBlot(dc,-task->scroll_x,-task->scroll_y,w->dc);
}

Bool R3Cmd(U8 *st,I64 len)
{//May a program's text hold this document command? Only colors and the like: others could run code
  U8 buf[32];
  I64 i,n=0;
  if (!(0<len<32)) return FALSE;
  for (i=0;i<len;i++) {
    if (!('A'<=st[i]<='Z') && !('0'<=st[i]<='9') && st[i]!=',' && st[i]!='+' && st[i]!='-')
      return FALSE;
    if (st[i]==',' && !n) n=i;
  }
  if (!n) n=len;
  MemCpy(buf,st,n);
  buf[n]=0;
  return LstMatch(buf,"BLACK\0BLUE\0GREEN\0CYAN\0RED\0PURPLE\0BROWN\0LTGRAY\0DKGRAY\0LTBLUE\0LTGREEN\0LTCYAN\0"
	"LTRED\0LTPURPLE\0YELLOW\0WHITE\0FG\0BG\0UL\0IV\0BK\0ID\0")>=0;
}

I64 R3Text(CR3Proc *p,I64 buf,I64 len)
{//Its text, into the window
  U8 *st,*dst,*d;
  I64 i=0,j;
  if (!(0<=len<=0x10000)) return R3_EFAULT;
  st=MAlloc(len+1);
  dst=d=MAlloc(len*2+1);
  R3Arm(p);
  if (!R3UserOk(p,buf,len)) {
    Free(st);
    Free(dst);
    return R3_EFAULT;
  }
  MemCpy(st,buf,len);
  st[len]=0;
  while (i<len) {
    if (st[i]=='$$') {
      if (st[i+1]=='$$') {//Two stand for one
	*d++='$$';
	*d++='$$';
	i+=2;
      } else {
	for (j=i+1;j<len && st[j]!='$$';j++);
	if (j<len && R3Cmd(st+i+1,j-i-1)) {
	  MemCpy(d,st+i,j-i+1);
	  d+=j-i+1;
	  i=j+1;
	} else {
	  *d++='$$';
	  *d++='$$';
	  i++;
	}
      }
    } else {
      if (st[i]) *d++=st[i];
      i++;
    }
  }
  *d=0;
  "%s",dst;
  Free(st);
  Free(dst);
  return len;
}

I64 R3Frame(CR3Proc *p,I64 user)
{//Show its picture at the next refresh, and tell it about the window and the mouse
  CR3Win *w=p->win;
  CR3Io io;
  CDC *dc;
  I64 y;
  if (!R3UserOk(p,user,sizeof(CR3Io),TRUE)) return R3_EFAULT;
  MemCpy(&io,user,sizeof(CR3Io));
  if (io.buf) {
    if (!(0<io.w<=GR_WIDTH) || !(0<io.h<=GR_HEIGHT) || !(io.w<=io.stride<=0x4000) ||
	  !R3UserOk(p,io.buf,io.stride*io.h))
      return R3_EFAULT;
    if (!w->dc || w->dc->width!=io.w || w->dc->height!=io.h) {
      dc=DCNew(io.w,io.h);
      DCDel(w->dc);
      w->dc=dc;
      R3Arm(p);
    }
    for (y=0;y<io.h;y++)
      MemCpy(w->dc->body+y*w->dc->width_internal,io.buf+y*io.stride,io.w);
    Refresh;
  }
  io.win_w=Fs->pix_right-Fs->pix_left+1;
  io.win_h=Fs->pix_bottom-Fs->pix_top+1;
  io.ms_x=ms.pos.x-Fs->pix_left;
  io.ms_y=ms.pos.y-Fs->pix_top;
  io.ms_z=ms.pos.z;
  io.focus=Fs==sys_focus_task;
  io.lb=io.focus && ms.lb;	//Clicks and keys meant for others are none of its business
  io.rb=io.focus && ms.rb;
  if (io.focus)
    MemCpy(io.keys,kbd.down_bitmap,sizeof(io.keys));
  else
    MemSet(io.keys,0,sizeof(io.keys));
  io.time=tS;
  io.jiffies=cnts.jiffies;
  io.now=Now;
  R3Arm(p);
  MemCpy(user,&io,sizeof(CR3Io));
  return 0;
}

I64 R3GetMsg(CR3Proc *p,I64 mask,I64 wait,I64 user)
{//Its next key, click and so on
  I64 res,args[2];
  if (!R3UserOk(p,user,16,TRUE)) return R3_EFAULT;
  args[0]=args[1]=0;
  if (wait)
    res=GetMsg(&args[0],&args[1],mask);
  else
    res=ScanMsg(&args[0],&args[1],mask);
  R3Arm(p);
  MemCpy(user,args,16);
  return res;
}

U0 R3Str(CR3Proc *p,I64 user,U8 *st,I64 size)
{//A line of its text, for a title or a file's name
  I64 i=0;
  while (i<size-1 && R3UserOk(p,user+i,1) && *(user+i)(U8 *)) {
    st[i]=*(user+i)(U8 *);
    if (st[i]<CH_SPACE || st[i]=='$$') st[i]=CH_SPACE;
    i++;
  }
  st[i]=0;
}

Bool R3Help(CR3Proc *p,I64 user)
{//Help on This Program, in its window's menu. Only pages that came with the system: pages can run code
  U8 st[STR_LEN];
  if (!user) {
    ProgHelp;
    return TRUE;
  }
  R3Str(p,user,st,STR_LEN);
  if (StrFind("..",st) || StrLen(st)<4 || StrCmp(st+StrLen(st)-3,".DD") ||
	StrNICmp(st+1,":/Games/",8) && StrNICmp(st+1,":/Programs/",11))
    return FALSE;
  ProgHelp(st);
  return TRUE;
}

I64 R3HostSys(CR3Proc *p,I64 *f)
{//The system calls of a program with a window. f[0]: number, f[3] f[2] f[1]: what it gave
  CR3Win *w=p->win;
  U8 st[64];
  switch (f[0]) {
    case 1:
      if (f[3]!=1 && f[3]!=2) return R3_EBADF;
      return R3Text(p,f[2],f[1]);
    case R3S_FRAME:
      return R3Frame(p,f[3]);
    case R3S_MSG:
      return R3GetMsg(p,f[3],f[2],f[1]);
    case R3S_SND:
      w->sound=f[3]!=0;
      Snd(f[3]);
      return 0;
    case R3S_SLEEP:
      if (f[3]>0) Sleep(MinI64(f[3],3600000));
      return 0;
    case R3S_WIN:
      switch (f[3]) {
	case R3W_MAX:	 WinMax; return 0;
	case R3W_TITLE:	 R3Str(p,f[2],st,64); WinTitle(st); return 0;
	case R3W_HELP:	 return R3Help(p,f[2]);
	case R3W_CLEAR:	 DocClear; return 0;
	case R3W_HORZ:	 return WinHorz(ClampI64(f[2],0,TEXT_COLS-1),ClampI64(f[1],0,TEXT_COLS-1));
	case R3W_VERT:	 return WinVert(ClampI64(f[2],0,TEXT_ROWS-1),ClampI64(f[1],0,TEXT_ROWS-1));
	case R3W_BORDER: return WinBorder(f[2]!=0);
      }
  }
  return R3_ENOSYS;
}
fp_r3_sys=&R3HostSys;

public I64 R3App(U8 *src)
{//Compile a Calico C program and run it in ring 3, in this window. Its result, or R3_FAULTED.
  U8 *out=MStrPrint("~/R3_%X",Fs),*bin=MStrPrint("%s.BIN.Z",out);
  CR3Proc *p=NULL;
  CR3Win *w;
  U0 (*old_draw)(CTask *task,CDC *dc);
  I64 res=R3_FAULTED;
  if (!R3Make(src,out)) {
    p=R3Load(bin);
    if (!p) "It can't start in ring 3: %s\n",src;
  }
  Del(bin,FALSE,FALSE,FALSE);
  if (p) {
    w=CAlloc(sizeof(CR3Win));
    p->win=w;
    old_draw=Fs->draw_it;
    Fs->draw_it=&R3DrawIt;
    res=R3Here(p);
    Fs->draw_it=old_draw;
    if (w->sound) Snd;
    ProgHelp;
    if (p->out_len)
      "$$RED$$%Q$$FG$$",p->out;
    if (p->fvec>=0)
      "$$RED$$The program was stopped: fault %d at %X, address %X.$$FG$$\n",p->fvec,p->frip,p->cr2;
    DCDel(w->dc);
    R3ProcFree(p);
    Free(w);
  }
  Free(out);
  Free(bin);
  return res;
}
;

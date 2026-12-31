//Host.HC - a program in ring 3 that has a window: the system's side (docs/ring3/README.md)
//
//The program runs in the task of the window it was started in. It draws in its own memory and hands
//over the finished picture (R3S_FRAME); the window manager shows our copy of it. Nothing of the
//program is ever called from here, and every address it gives is checked. After anything that may
//give up the turn, R3Arm comes before its memory is touched: another program's may be in place.

class CR3Win
{
  CDC	*dc;		//The last picture
  U32	*full;		//The full color of its dots that are TC_MARK, or NULL
  U8	*regs;		//The settings it may keep, as a list
  U8	*nums;		//The file with its saved numbers, or NULL
  I64	menus,pushed;
  Bool	sound;		//It left a note on
};

U0 R3DrawIt(CTask *task,CDC *dc)
{//The window manager wants the window's contents
  CR3Proc *p=task->r3_proc;
  CR3Win *w;
  U8 *src;
  I64 x,y,x1;
  if (p && (w=p->win) && w->dc) {
    GrBlot(dc,-task->scroll_x,-task->scroll_y,w->dc);
    if (w->full)
      for (y=0;y<w->dc->height;y++) {
	src=w->dc->body+y*w->dc->width_internal;
	for (x=0;x<w->dc->width;x=x1) {
	  while (x<w->dc->width && src[x]!=TC_MARK) x++;
	  for (x1=x;x1<w->dc->width && src[x1]==TC_MARK;x1++);
	  if (x1>x)
	    Gr32Span(dc,x-task->scroll_x,y-task->scroll_y,x1-x,w->full+y*w->dc->width+x,0);
	}
      }
  }
}

#define R3_COLORS "BLACK\0BLUE\0GREEN\0CYAN\0RED\0PURPLE\0BROWN\0LTGRAY\0DKGRAY\0LTBLUE\0LTGREEN\0" \
	"LTCYAN\0LTRED\0LTPURPLE\0YELLOW\0WHITE\0"
Bool R3Cmd(U8 *st,I64 len)
{//May a program's text hold this document command? Only colors and the like. The document works out
//what follows a comma as Calico C, in ring 0: only numbers and names of colors may be there
  U8 buf[32],*w,*next;
  I64 i,num;
  if (!(0<len<32)) return FALSE;
  MemCpy(buf,st,len);
  buf[len]=0;
  for (w=buf,num=0;w;w=next,num++) {
    for (next=w;*next && *next!=',';next++);
    if (*next) *next++=0;
    else next=NULL;
    if (!num) {
      if (LstMatch(w,R3_COLORS "FG\0BG\0FD\0BD\0UL\0IV\0BK\0ID\0WW\0",LMF_EXACT)<0) return FALSE;
    } else if (LstMatch(w,R3_COLORS,LMF_EXACT)<0) {
      i=0;
      if (w[i]=='-') i++;
      if (!w[i]) return FALSE;
      for (;w[i];i++)
	if (!('0'<=w[i]<='9')) return FALSE;
    }
  }
  return TRUE;
}

U8 *R3Clean(CR3Proc *p,I64 buf,I64 len)
{//A copy of its text that a document can take: only colors as commands. NULL if it isn't its own
  U8 *st,*dst,*d;
  I64 i=0,j;
  if (!(0<=len<=0x10000)) return NULL;
  st=MAlloc(len+1);
  dst=d=MAlloc(len*2+1);
  R3Arm(p);
  if (!R3UserOk(p,buf,len)) {
    Free(st);
    Free(dst);
    return NULL;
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
  Free(st);
  return dst;
}

I64 R3Text(CR3Proc *p,I64 buf,I64 len)
{//Its text, into the window
  U8 *st=R3Clean(p,buf,len);
  if (!st) return R3_EFAULT;
  "%s",st;
  Free(st);
  return len;
}

U8 *R3Copy(CR3Proc *p,I64 user,I64 max)
{//Text of its own that ends with a zero, max letters or fewer. NULL if it isn't
  U8 *st=MAlloc(max+1);
  I64 i=0;
  R3Arm(p);
  while (i<max && R3UserOk(p,user+i,1)) {
    if (!(st[i]=*(user+i)(U8 *))) return st;
    i++;
  }
  Free(st);
  return NULL;
}

Bool R3MenuOk(U8 *st)
{//The menu's maker works out what is between the parentheses as Calico C, in ring 0. Only names of
//keys and messages, numbers and letters may be there
  U8 *w;
  I64 n,depth=0;
  Bool in=FALSE;
  while (*st) {
    if ('A'<=*st<='Z' || 'a'<=*st<='z' || *st=='_') {
      w=st;
      while ('A'<=*st<='Z' || 'a'<=*st<='z' || *st=='_' || '0'<=*st<='9') st++;
      n=st-w;
      if (n>31) return FALSE;
      if (in && StrNCmp(w,"MSG_",4) && StrNCmp(w,"SC_",3) && StrNCmp(w,"SCF_",4) &&
	    StrNCmp(w,"CH_",3))
	return FALSE;
    } else if ('0'<=*st<='9') {
      if (!in) return FALSE;
      while ('0'<=*st<='9' || 'A'<=*st<='F' || 'a'<=*st<='f' || *st=='x') st++;
    } else if (*st=='\'') {//A letter as a number
      if (!in || !st[1]) return FALSE;
      if (st[1]=='\\') st++;
      if (!st[1] || st[2]!='\'') return FALSE;
      st+=3;
    } else {
      switch (*st++) {
	case CH_SPACE:
	case '\n':
	case '\t':
	  break;
	case '(':
	  if (in) return FALSE;
	  in=TRUE;
	  break;
	case ')':
	  if (!in) return FALSE;
	  in=FALSE;
	  break;
	case '{':
	  if (in || ++depth>4) return FALSE;
	  break;
	case '}':
	  if (in || --depth<0) return FALSE;
	  break;
	case ';':
	  if (in) return FALSE;
	  break;
	case ',':
	case '+':
	case '-':
	case '|':
	  if (!in) return FALSE;
	  break;
	default:
	  return FALSE;
      }
    }
  }
  return !in && !depth;
}

I64 R3Menu(CR3Proc *p,I64 user)
{
  CR3Win *w=p->win;
  U8 *st;
  I64 res=R3_EFAULT;
  if (w->menus<8 && (st=R3Copy(p,user,4096))) {
    if (R3MenuOk(st) && MenuPush(st)) {
      w->menus++;
      res=0;
    }
    Free(st);
  }
  return res;
}

I64 R3Reg(CR3Proc *p,I64 path,I64 val)
{//Keep a setting, such as a best score. R3Make puts it in front of the program the next time
  CR3Win *w=p->win;
  U8 *st,*txt,*name;
  I64 res=R3_EFAULT;
  if (st=R3Copy(p,path,64)) {
    if (w->regs && LstMatch(st,w->regs,LMF_EXACT)>=0 && (txt=R3Copy(p,val,1000))) {
      name=R3RegFile(st);
      DirMk("~/Ring3");
      if (FileWrite(name,txt,StrLen(txt))) res=0;
      Free(name);
      Free(txt);
    }
    Free(st);
  }
  return res;
}

U8 *R3NumsFile(U8 *src)
{//The file for the numbers that this program saves with SetNumPut. It can reach no other
  U8 *abs=FileNameAbs(src),*st,*res;
  if (StrFind(".HC",abs)) *StrFind(".HC",abs)=0;
  for (st=abs+3;*st;st++)
    if (!('A'<=*st<='Z') && !('a'<=*st<='z') && !('0'<=*st<='9')) *st='-';
  res=MStrPrint("~/Ring3/Num/%s.TXT",abs+3);
  Free(abs);
  return res;
}

U8 *R3NumsOld(U8 *file)
{//The scores that these two saved among the system's settings, when they still ran in ring 0
  U8 *pre=NULL,*buf,*st,*end,*res=StrNew(""),*tmp;
  if (StrFind("Games-Solitaire-",file)) pre="sol_";
  else if (StrFind("Games-Minesweeper-",file)) pre="mines_";
  if (pre && FileFind("::/etc/Settings.TXT") && (buf=FileRead("::/etc/Settings.TXT"))) {
    for (st=buf;*st;st=end) {
      for (end=st;*end && *end!='\n';end++);
      if (*end) *end++=0;
      if (!StrNCmp(st,pre,StrLen(pre))) {
	tmp=MStrPrint("%s%s\n",res,st);
	Free(res);
	res=tmp;
      }
    }
    Free(buf);
  }
  return res;
}

I64 R3Nums(CR3Proc *p,I64 user,Bool put)
{//The numbers it saves: "name=number", one a line. It works with them itself
  CR3Win *w=p->win;
  U8 *st,*s;
  I64 res=R3_EFAULT;
  if (!w->nums) return R3_EFAULT;
  if (put) {
    if (!(st=R3Copy(p,user,R3_NUMS_MAX))) return R3_EFAULT;
    for (s=st;*s;s++)
      if (!('A'<=*s<='Z') && !('a'<=*s<='z') && !('0'<=*s<='9') && *s!='_' && *s!='-' && *s!='=' && *s!='\n') break;
    if (!*s) {
      DirMk("~/Ring3");
      DirMk("~/Ring3/Num");
      if (FileWrite(w->nums,st,StrLen(st))) res=0;
    }
  } else {
    if (!FileFind(w->nums) || !(st=FileRead(w->nums))) st=R3NumsOld(w->nums);
    if (StrLen(st)>=R3_NUMS_MAX) st[R3_NUMS_MAX-1]=0;
    R3Arm(p);
    if (R3UserOk(p,user,R3_NUMS_MAX,TRUE)) {
      StrCpy(user,st);
      res=0;
    }
  }
  Free(st);
  return res;
}

I64 R3Frame(CR3Proc *p,I64 user)
{//Show its picture at the next refresh, and tell it about the window and the mouse
  CR3Win *w=p->win;
  CR3Io io;
  CDC *dc;
  U8 *row;
  U32 *full;
  I64 x,y;
  if (!R3UserOk(p,user,sizeof(CR3Io),TRUE)) return R3_EFAULT;
  MemCpy(&io,user,sizeof(CR3Io));
  p->draws=io.draws!=0;
  if (0<io.attr<=0xFF) Fs->text_attr=io.attr;
  if (io.buf) {
    if (!(0<io.w<=GR_WIDTH) || !(0<io.h<=GR_HEIGHT) || !(io.w<=io.stride<=0x4000) ||
	  !R3UserOk(p,io.buf,io.stride*io.h) ||
	  io.full && !R3UserOk(p,io.full,GR_WIDTH*sizeof(U32)*io.h))
      return R3_EFAULT;
    if (!w->dc || w->dc->width!=io.w || w->dc->height!=io.h) {
      dc=DCNew(io.w,io.h);
      full=w->full;
      w->full=NULL;
      Free(full);
      DCDel(w->dc);
      w->dc=dc;
      R3Arm(p);
    }
    if (io.full && !w->full) {
      w->full=CAlloc(io.w*io.h*sizeof(U32));
      R3Arm(p);
    }
    for (y=0;y<io.h;y++) {
      row=w->dc->body+y*w->dc->width_internal;
      MemCpy(row,io.buf+y*io.stride,io.w);
      if (io.full)
	MemCpy(w->full+y*io.w,io.full+y*GR_WIDTH,io.w*sizeof(U32));
      else if (!w->full)
	for (x=0;x<io.w;x++)	//It would show what was on the screen there before
	  if (row[x]==TC_MARK) row[x]=BLACK;
    }
    if (!io.nowait) Refresh;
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
  io.attr=Fs->text_attr;
  io.now=Now;
  io.color=Gr32On;
  for (x=y=0;x<TH_NUM;x++) y=y*31+th_rgb[x];
  io.theme=y;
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

I64 R3Pick(CR3Proc *p,I64 header,I64 lines,I64 len)
{//Choose one of its lines
  U8 *head=R3Copy(p,header,4096),*st,*line,*end;
  CDoc *doc;
  I64 i=0,res=R3_EFAULT;
  if (head) {
    i=StrLen(head);
    Free(head);
    head=R3Clean(p,header,i);
    i=0;
  }
  if (head && 0<len<=0x8000) {
    st=CAlloc(len+1);
    R3Arm(p);
    if (R3UserOk(p,lines,len)) {
      MemCpy(st,lines,len);
      doc=DocNew;
      DocPrint(doc,"%s",head);
      DocPrint(doc,"$$LTBLUE$$");
      for (line=st;*line && i<500;line=end) {
	for (end=line;*end && *end!='\n';end++)
	  if (*end<CH_SPACE || *end=='"' || *end=='$$') *end=CH_SPACE;
	if (*end) *end++=0;
	DocPrint(doc,"$$MU,\"%s\",LE=%d$$\n",line,i++);
      }
      res=PopUpMenu(doc);
      DocDel(doc);
      if (!(0<=res<i)) res=-1;
    }
    Free(st);
  }
  Free(head);
  return res;
}

I64 R3HostSys(CR3Proc *p,I64 *f)
{//The system calls of a program with a window. f[0]: number, f[3] f[2] f[1]: what it gave
  CR3Win *w=p->win;
  U8 st[64],*title;
  I64 res,once,x,y;
  switch (f[0]) {
    case 1:
      if (f[3]!=1 && f[3]!=2) return R3_EBADF;
      return R3Text(p,f[2],f[1]);
    case R3S_FRAME:
      return R3Frame(p,f[3]);
    case R3S_MSG:
      return R3GetMsg(p,f[3],f[2],f[1]);
    case R3S_TIME:
      return cnts.jiffies;
    case R3S_PICK:
      return R3Pick(p,f[3],f[2],f[1]);
    case R3S_REG:
      return R3Reg(p,f[3],f[2]);
    case R3S_SND:
      w->sound=f[3]!=0;
      Snd(f[3]);
      return 0;
    case R3S_SLEEP:
      if (f[3]>0) Sleep(MinI64(f[3],1000));
      return 0;
    case R3S_WIN:
      switch (f[3]) {
	case R3W_MAX:	 WinMax; return 0;
	case R3W_TITLE:	 R3Str(p,f[2],st,64); WinTitle(st); return 0;
	case R3W_HELP:	 return R3Help(p,f[2]);
	case R3W_CLEAR:	 DocClear; return 0;
	case R3W_CURSOR: return DocCursor(f[2]!=0);
	case R3W_WORDS:	 return AutoComplete(f[2]!=0);
	case R3W_PUSH:
	  if (w->pushed>=8) return R3_EFAULT;
	  SettingsPush;
	  w->pushed++;
	  return 0;
	case R3W_POP:
	  if (!w->pushed) return R3_EFAULT;
	  SettingsPop;
	  w->pushed--;
	  return 0;
	case R3W_MENU:	 return R3Menu(p,f[2]);
	case R3W_MENU_POP:
	  if (!w->menus) return R3_EFAULT;
	  MenuPop;
	  w->menus--;
	  return 0;
	case R3W_OK:
	  if (!(title=R3Clean(p,f[2],f[1]))) return R3_EFAULT;
	  res=PopUpOk(title);
	  Free(title);
	  return res;
	case R3W_TALL:	 WinTallNew; return 0;
	case R3W_SIZE:
	  x=ClampI64(f[2].u16[0],0,79);
	  y=ClampI64(f[2].u16[2],0,59);
	  WinSize(x,ClampI64(f[2].u16[1],x,79),y,ClampI64(f[2].u16[3],y,59));
	  return 0;
	case R3W_ASK:
	  if (!R3UserOk(p,f[2],R3_ASK_MAX,TRUE)) return R3_EFAULT;
	  title=GetStr;
	  if (StrLen(title)>=R3_ASK_MAX) title[R3_ASK_MAX-1]=0;
	  R3Arm(p);
	  StrCpy(f[2],title);
	  Free(title);
	  return 0;
	case R3W_NUMS:	 return R3Nums(p,f[2],FALSE);
	case R3W_NUMS_PUT: return R3Nums(p,f[2],TRUE);
	case R3W_THEME:
	  if (!R3UserOk(p,f[2],TH_NUM*sizeof(U32),TRUE)) return R3_EFAULT;
	  MemCpy(f[2],th_rgb,TH_NUM*sizeof(U32));
	  return 0;
	case R3W_ONCE:
	  if (!(title=R3Clean(p,f[2],f[1]))) return R3_EFAULT;
	  once=0;
	  res=OneTimePopUp(&once,0,title);
	  Free(title);
	  return res;
	case R3W_MOUSE:
	  if (Fs==sys_focus_task)
	    MsSet(Fs->pix_left+ClampI64(f[2].i16[0],0,Fs->pix_right-Fs->pix_left),
		  Fs->pix_top+ClampI64(f[2].i16[1],0,Fs->pix_bottom-Fs->pix_top),
		  ClampI64(f[1],-10000,10000));
	  return 0;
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
  U8 *regs=NULL;
  I64 res=R3_FAULTED;
  if (!R3Make(src,out,&regs)) {
    p=R3Load(bin);
    if (!p) "It can't start in ring 3: %s\n",src;
  }
  Del(bin,FALSE,FALSE,FALSE);
  if (p) {
    w=CAlloc(sizeof(CR3Win));
    p->win=w;
    w->regs=regs;
    w->nums=R3NumsFile(src);
    SettingsPush;	//However it ends, the window is as it was
    old_draw=Fs->draw_it;
    Fs->draw_it=&R3DrawIt;
    res=R3Here(p);
    while (w->menus--) MenuPop;
    while (w->pushed--) SettingsPop;
    Fs->draw_it=old_draw;
    SettingsPop;
    if (w->sound) Snd;
    ProgHelp;
    if (p->out_len)
      "$$RED$$%Q$$FG$$",p->out;
    if (p->fvec>=0)
      "$$RED$$The program was stopped: fault %d at %X, address %X.$$FG$$\n",p->fvec,p->frip,p->cr2;
    DCDel(w->dc);
    Free(w->full);
    Free(w->nums);
    R3ProcFree(p);
    Free(w);
  }
  Free(regs);
  Free(out);
  Free(bin);
  return res;
}
;

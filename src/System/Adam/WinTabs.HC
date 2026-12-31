//WinTabs.HC - tabs in the title bar of the standard window. Part of WinMgr.HC.
//
//A tab is a whole window: a task of its own, with its own menus. The windows of one group share a
//place on the screen, and one of them shows. So a program that stops, or crashes, takes only its
//own tab with it, and any program can be in a tab without knowing.
//
//WinTabs() gives the current window tabs, with a + for another terminal. WinTabJoin() puts the
//current window beside another one.

#define WT_MAX		32	//Tabs, in all windows together
#define WT_W		140	//A tab's width at most; they get narrower to fit
#define WT_X		28	//The first one starts here, right of the menu button
#define WT_ADD_W	20	//The +

class CWinTab
{
  CTask	*task;
  I64	num,grp,		//task_num: the address may be used again by another task
	l,r,t,b;		//Where it was when it last showed
  F64	when;			//and when that was
  U8	*file;			//For Develop.HC: the file in it. In Adam's memory
  Bool	on,plus,pad[6];		//Showing (or minimised); what its + does: WT_*
};
#define WT_NO_ADD	0
#define WT_TERMINAL	1	//The + opens a terminal
#define WT_DEVELOP	2	//The + offers a new program, a file or a terminal
U0 (*wt_add_fp)(CTask *with)=NULL;	//Set by Develop.HC
U0 (*wt_keep_fp)(CDoc *doc,Bool closed)=NULL;	//The same: the editor opened or closed a file
Bool (*wt_run_fp)(U8 *file)=NULL;	//The same: F5 in the editor. FALSE: not its window
CWinTab wt[WT_MAX];
I64 wt_n=0,wt_grp=0;		//The array has no gaps: a tab's place is its order

I64 WTFind(CTask *task)
{//Its number in wt, or -1
  I64 i;
  for (i=0;i<wt_n;i++)
    if (wt[i].task==task && wt[i].num==task->task_num) return i;
  return -1;
}

Bool WTDevelop()
{//Is this task a tab of a development window?
  I64 i=WTFind(Fs);
  if (i>=0 && wt[i].plus==WT_DEVELOP) return TRUE;
  return FALSE;
}

I64 WTCount(I64 grp)
{
  I64 i,n=0;
  for (i=0;i<wt_n;i++)
    if (wt[i].grp==grp) n++;
  return n;
}

I64 WTNth(I64 grp,I64 n)
{//The group's tab n, from the left. -1: none
  I64 i;
  for (i=0;i<wt_n;i++)
    if (wt[i].grp==grp && !n--) return i;
  return -1;
}

U0 WTPlace(I64 i)
{//Remember where it is
  CTask *task=wt[i].task;
  wt[i].l=task->win_left;
  wt[i].r=task->win_right;
  wt[i].t=task->win_top;
  wt[i].b=task->win_bottom;
}

U0 WTShow(I64 i)
{//Show tab i, in the place of the one that shows now
  CTask *task;
  I64 j,k;
  if (!(0<=i<wt_n)) return;
  task=wt[i].task;
  if (!TaskValidate(task)) return;
  for (j=0;j<wt_n;j++)
    if (j!=i && wt[j].grp==wt[i].grp && wt[j].on) {
      wt[j].on=FALSE;
      if (TaskValidate(wt[j].task)) {
	WTPlace(j);
	LBtr(&wt[j].task->display_flags,DISPLAYf_SHOW);
      }
      for (k=0;k<WF_MAX_N;k++) {
	if (wf_max_task[k]==wt[j].task) wf_max_task[k]=task;	//Full size stays full size
	if (wf_min_task[k]==wt[j].task) wf_min_task[k]=NULL;
      }
      wt[i].l=wt[j].l;
      wt[i].r=wt[j].r;
      wt[i].t=wt[j].t;
      wt[i].b=wt[j].b;
    }
  WinHorz(wt[i].l,wt[i].r,task);
  WinVert(wt[i].t,wt[i].b,task);
  wt[i].on=TRUE;
  wt[i].when=tS;
  LBts(&task->display_flags,DISPLAYf_SHOW);
  WinToTop(task);
  LBts(&sys_semas[SEMA_UPDATE_WIN_Z_BUF],0);
}

U0 WTStep(I64 i,I64 step)
{//The tab beside tab i, around the ends
  I64 k=0,g=wt[i].grp,n=WTCount(g);
  while (WTNth(g,k)!=i) k++;
  WTShow(WTNth(g,(k+step+n)%n));
}

Bool WTMinimised(CTask *task)
{
  I64 k;
  for (k=0;k<WF_MAX_N;k++)
    if (wf_min_task[k]==task) return TRUE;
  return FALSE;
}

U0 WTTick()
{//Once for each picture, in the window manager. A tab whose task is gone leaves; if it showed, the
//one used before it takes its place.
  I64 i=0,j,k,old_flags;
  CWinTab gone;
  Bool live,shows;
  while (i<wt_n) {
    live=FALSE;
    if (TaskValidate(wt[i].task))
      if (wt[i].task->task_num==wt[i].num) live=TRUE;
    if (live) {
      shows=Bt(&wt[i].task->display_flags,DISPLAYf_SHOW);
      if (shows && !wt[i].on) WTShow(i);	//Something else brought it up
      else if (shows) WTPlace(i);
      else if (wt[i].on && !WTMinimised(wt[i].task)) wt[i].on=FALSE;
      i++;
    } else {
      MemCpy(&gone,&wt[i],sizeof(CWinTab));
      old_flags=GetRFlags;
      CLI
      for (j=i;j<wt_n-1;j++)
	MemCpy(&wt[j],&wt[j+1],sizeof(CWinTab));
      wt_n--;
      SetRFlags(old_flags);
      Free(gone.file);
      if (gone.on) {
	k=-1;
	for (j=0;j<wt_n;j++)
	  if (wt[j].grp==gone.grp && (k<0 || wt[j].when>wt[k].when)) k=j;
	if (k>=0) {
	  wt[k].l=gone.l;
	  wt[k].r=gone.r;
	  wt[k].t=gone.t;
	  wt[k].b=gone.b;
	  WTShow(k);
	}
      }
    }
  }
}

Bool WTAdd(CTask *task,I64 grp,I64 plus)
{
  CWinTab *w;
  I64 old_flags=GetRFlags;
  Bool res=FALSE;
  CLI
  if (wt_n<WT_MAX && WTFind(task)<0) {
    w=&wt[wt_n];
    MemSet(w,0,sizeof(CWinTab));
    w->task=task;
    w->num=task->task_num;
    w->grp=grp;
    w->plus=plus;
    w->when=tS;
    WTPlace(wt_n++);
    res=TRUE;
  }
  SetRFlags(old_flags);
  return res;
}

public Bool WinTabs(I64 kind=WT_TERMINAL)
{//The current window gets tabs: itself, and a + for more. kind: WT_*
  if (!WTAdd(Fs,++wt_grp,kind)) return FALSE;
  wt[WTFind(Fs)].on=TRUE;
  return TRUE;
}

public Bool WinTabJoin(CTask *with)
{//The current window becomes a tab in the window of task "with", and shows.
  I64 i;
  if (!TaskValidate(with) || with==Fs) return FALSE;
  i=WTFind(with);
  if (i<0) {			//It had none
    if (!WTAdd(with,++wt_grp,WT_NO_ADD)) return FALSE;
    i=WTFind(with);
    wt[i].on=TRUE;
  }
  if (!WTAdd(Fs,wt[i].grp,wt[i].plus)) return FALSE;
  WTShow(WTFind(Fs));
  return TRUE;
}

U0 WTNew(CTask *with)
{//A task of its own: the window manager can't wait. Another terminal, in the same folder.
  U8 *look=WinNewLook,*dir=NULL;
  try {
    if (TaskValidate(with) && with->cur_dir && with->cur_dv)
      dir=MStrPrint("%C:%s",Drv2Let(with->cur_dv),with->cur_dir);
    else
      dir=StrNew("::/Home");
    User("WinBorder(ON);WinTitle(\"Terminal\");%sWinTabJoin(0x%X);DocClear;Cd(\"%s\");\n",look,with,dir);
  } catch
    Fs->catch_except=TRUE;
  Free(dir);
  Free(look);
}

U0 WTClose(CTask *task)
{//Ask it to end, as its close button would
  if (!TaskValidate(task)) return;
  if (DocPut(task))
    TaskMsg(task,0,MSG_KEY_DOWN,CH_SHIFT_ESC,0,0);
  else
    Kill(task,FALSE);
}

I64 WTWidth(I64 i,I64 w)
{//Of one tab, in a frame w wide
  return MinI64(WT_W,(w-WT_X-WF_BTNS_W-WT_ADD_W-24)/WTCount(wt[i].grp));
}

Bool WTShown(I64 i)
{//Are there tabs to draw?
  if (i<0) return FALSE;
  if (wt[i].plus) return TRUE;
  return WTCount(wt[i].grp)>1;
}

U0 WTDraw(CDC *dc,I64 i,I64 w,I64 text,I64 back)
{//The tabs, in place of the title. Tab i shows.
  I64 k,j,x,tw=WTWidth(i,w),n=WTCount(wt[i].grp),c,room;
  U8 st[STR_LEN];
  for (k=0;k<n;k++) {
    j=WTNth(wt[i].grp,k);
    x=WT_X+k*tw;
    room=tw-12;
    if (j==i) {
      WFBox(dc,x,3,tw-2,18,TH_BUTTON);
      WFBox(dc,x,3,tw-2,1,TH_LIGHT);
      WFBox(dc,x,3,1,18,TH_LIGHT);
      WFBox(dc,x+tw-3,4,1,17,TH_SHADOW);
      c=TH_BUTTON_TEXT;
      if (tw>=56) {			//Its x
	room-=14;
	dc->color=ThC(TH_BUTTON_TEXT);
	GrLine(dc,x+tw-15,8,x+tw-8,15);
	GrLine(dc,x+tw-8,8,x+tw-15,15);
      }
    } else {
      WFBox(dc,x,5,tw-2,16,back);
      WFBox(dc,x+tw-3,7,1,11,text);
      c=text;
    }
    if (TaskValidate(wt[j].task) && room>8) {
      MemCpy(st,wt[j].task->task_title,STR_LEN);
      st[STR_LEN-1]=0;
      st[GrSmoothFit(st,room)]=0;
      GrSmooth(dc,x+6,4,st,c);
    }
  }
  if (wt[i].plus) {
    x=WT_X+n*tw+4;
    WFBox(dc,x+2,11,10,2,text);
    WFBox(dc,x+6,7,2,10,text);
  }
}

I64 WTHit(I64 i,I64 x,I64 w)
{//What is at x in the title bar: WFH_TAB and up, WFH_TAB_X, WFH_TAB_ADD, or WFH_TITLE
  I64 k,tw=WTWidth(i,w),n=WTCount(wt[i].grp);
  if (x<WT_X || tw<1) return WFH_TITLE;
  k=(x-WT_X)/tw;
  if (k<n) {
    if (WTNth(wt[i].grp,k)==i && tw>=56 && x>=WT_X+(k+1)*tw-18) return WFH_TAB_X;
    return WFH_TAB+k;
  }
  if (wt[i].plus && x<WT_X+n*tw+WT_ADD_W) return WFH_TAB_ADD;
  return WFH_TITLE;
}

Bool WTKey(I64 sc)
{//Ctrl+Tab: the next tab; with Shift the one before. The key isn't passed on.
  I64 i,step=1;
  if (sc.u8[0]!=SC_TAB || !(sc&SCF_CTRL) || sc&SCF_ALT || !TaskValidate(sys_focus_task)) return FALSE;
  i=WTFind(sys_focus_task);
  if (i<0) return FALSE;
  if (WTCount(wt[i].grp)<2) return FALSE;
  if (sc&SCF_SHIFT) step=-1;
  if (!(sc&SCF_KEY_UP)) WTStep(i,step);
  return TRUE;
}

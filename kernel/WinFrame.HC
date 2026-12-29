//CalicOS standard window frame (ROADMAP item 10). Every window with a border gets, in place of
//TempleOS's one-row text border: a title bar with a menu button and minimise, maximise and
//close buttons, a menu row (File, Tools, Help) and a status bar. The window's own text area and
//everything in it are untouched: the frame only uses rows outside it (wf_top above, wf_bot
//below, which WinZBufFill gives to the window) and is drawn before the window's controls, so
//scroll bars and the like stay on top and keep working. What TempleOS writes into the border
//rows (the document's name, Line and Col) is read back from the text layer and shown in the
//status bar, so nothing it reported is lost. Inserted into Adam/WinMgr.HC by kernel_overlay.py.

#define WFH_NONE	0
#define WFH_SYS		1	//the menu button left of the title: what TempleOS's MENU did
#define WFH_TITLE	2
#define WFH_MIN		3
#define WFH_MAX		4
#define WFH_CLOSE	5
#define WFH_FILE	6
#define WFH_TOOLS	7
#define WFH_HELP	8
#define WFH_LEFT	9
#define WFH_RIGHT	10
#define WFH_BOTTOM	11
#define WFH_SIZE	12

#define WF_MAX_N	16
#define WF_TITLE_H	23	//title bar, pixels from the frame's top; the menu row is below it
#define WF_BTN_W	21	//minimise, maximise and close buttons
#define WF_BTN_H	15
#define WF_BTN_STEP	23
#define WF_BTNS_W	(3*WF_BTN_STEP)
CTask *wf_max_task[WF_MAX_N];	//maximised windows and where they were before
I64 wf_max_l[WF_MAX_N],wf_max_r[WF_MAX_N],wf_max_t[WF_MAX_N],wf_max_b[WF_MAX_N];

CTask *wf_dbl_task=NULL;	//last title bar press, for double-clicks
F64 wf_dbl_t=0;
CTask *wf_min_task[WF_MAX_N];	//minimised windows, for the desktop's taskbar
U0 (*wf_scroll_init_fp)(CTask *task)=NULL;	//WinScrollsInit, set by Adam/Ctrls/CtrlsA.HC
U0 (*wf_options_fp)(U8 *data)=NULL;	//Tools > Options, set by Settings/WinOptions.HC

Bool WinFramed(CTask *task)
{
  return win_frame_fp && !Bt(&task->display_flags,DISPLAYf_NO_BORDER);
}

U0 WFBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 c)
{
  dc->color=c;
  GrRect(dc,x,y,w,h);
}

U0 WFBevel(CDC *dc,I64 x,I64 y,I64 w,I64 h,Bool down=FALSE)
{
  I64 a=WHITE,b=BLACK;
  if (down) {
    a=DKGRAY;
    b=WHITE;
  }
  WFBox(dc,x,y,w,1,a);
  WFBox(dc,x,y,1,h,a);
  WFBox(dc,x,y+h-1,w,1,b);
  WFBox(dc,x+w-1,y,1,h,b);
}

U0 WFRowTxt(U8 *buf,I64 max,I64 row,I64 l,I64 r)
{//The letters TempleOS wrote in one border row, without the border lines.
  I64 i,n=0;
  U8 c;
  Bool sp=TRUE;
  if (0<=row<TEXT_ROWS)
    for (i=l;i<=r && n<max-2;i++)
      if (0<=i<TEXT_COLS) {
	c=gr.text_base[row*TEXT_COLS+i]&0xFF;
	if (32<c<127) {
	  buf[n++]=c;
	  sp=FALSE;
	} else if (!sp) {
	  buf[n++]=' ';
	  sp=TRUE;
	}
      }
  while (n && buf[n-1]==' ')
    n--;
  buf[n]=0;
}

U0 WFCut(U8 *buf,U8 *word)
{//Take a word TempleOS draws in its border (MENU, [X]) out of buf.
  U8 *p=StrMatch(word,buf);
  if (p)
    StrCpy(p,p+StrLen(word));
}

U0 WFPrint(CDC *dc,I64 x,I64 y,U8 *s,I64 max_chars)
{
  U8 buf[STR_LEN];
  I64 i=0;
  if (max_chars<=0) return;
  if (max_chars>STR_LEN-1) max_chars=STR_LEN-1;
  while (i<max_chars && s[i]) {
    buf[i]=s[i];
    i++;
  }
  buf[i]=0;
  GrPrint(dc,x,y,"%s",buf);
}

Bool WFHasCtrl(CTask *task,I64 type)
{//(CtrlFindUnique is compiled after the window manager.)
  CCtrl *c=task->next_ctrl;
  while (c!=&task->next_ctrl) {
    if (c->type==type) return TRUE;
    c=c->next;
  }
  return FALSE;
}

U0 WinFrameDraw(CTask *task)
{//Called by GrUpdateTaskWin for each bordered window, 30 times a second.
  CDC *dc;
  I64 pl,pr,pt,pb,sx,sy,w,h,c,bx,i,y0;
  I64 old_flags=GetRFlags;
  U8 st[STR_LEN],top[STR_LEN];
  pt=task->win_top;	//Room for the frame: on screen, above the desktop's taskbar (4 rows).
  pb=task->win_bottom;
  if (pt<wf_top || pb>TEXT_ROWS-5-wf_bot) {
    if (pt<wf_top) {
      pb+=wf_top-pt;
      pt=wf_top;
    }
    if (pb>TEXT_ROWS-5-wf_bot) {
      pt-=pb-(TEXT_ROWS-5-wf_bot);
      pb=TEXT_ROWS-5-wf_bot;
      if (pt<wf_top) pt=wf_top;
    }
    WinVert(pt,pb,task);
    return;	//drawn at the new place next time
  }
  if (wf_scroll_init_fp && DocPut(task) && !WFHasCtrl(task,CTRLT_WIN_VSCROLL))
    (*wf_scroll_init_fp)(task);	//Scroll bars for every window showing a document
  WFRowTxt(st,STR_LEN,task->win_bottom+1,task->win_left,task->win_right);
  WFRowTxt(top,STR_LEN,task->win_top-1,task->win_left,task->win_right);
  WFCut(top,"MENU");
  WFCut(top,"[X]");
  if (*top && StrLen(st)+StrLen(top)+3<STR_LEN) {
    if (*st) CatPrint(st,"   ");
    CatPrint(st,"%s",top);
  }
  CLI	//The frame is drawn with the window's pixel box widened to the frame's:
  pl=task->pix_left;	//no-one may change it in between.
  pr=task->pix_right;
  pt=task->pix_top;
  pb=task->pix_bottom;
  sx=task->scroll_x;
  sy=task->scroll_y;
  task->pix_left=pl-FONT_WIDTH;
  task->pix_right=pr+FONT_WIDTH;
  task->pix_top=pt-wf_top*FONT_HEIGHT;
  task->pix_bottom=pb+wf_bot*FONT_HEIGHT;
  task->scroll_x=0;
  task->scroll_y=0;
  w=task->pix_right-task->pix_left+1;
  h=task->pix_bottom-task->pix_top+1;
  dc=DCAlias(gr.dc2,task);

  WFBox(dc,0,0,w,wf_top*FONT_HEIGHT,LTGRAY);
  WFBox(dc,0,h-wf_bot*FONT_HEIGHT,w,wf_bot*FONT_HEIGHT,LTGRAY);
  WFBox(dc,0,0,FONT_WIDTH,h,LTGRAY);
  WFBox(dc,w-FONT_WIDTH,0,FONT_WIDTH,h,LTGRAY);
  WFBevel(dc,0,0,w,h);
  WFBevel(dc,FONT_WIDTH-1,wf_top*FONT_HEIGHT-1,w-2*FONT_WIDTH+2,
	h-(wf_top+wf_bot)*FONT_HEIGHT+2,TRUE);

  if (task==sys_focus_task) c=BLUE;
  else c=DKGRAY;
  WFBox(dc,3,3,w-6,18,c);	//title bar; buttons 21x15 (Steve, 29 Dec: 50% bigger)
  WFBox(dc,5,4,18,15,LTGRAY);	//menu button
  WFBevel(dc,5,4,18,15);
  for (i=0;i<3;i++)
    WFBox(dc,9,7+i*4,10,2,BLACK);
  dc->color=WHITE;
  WFPrint(dc,28,8,task->task_title,(w-28-WF_BTNS_W)/FONT_WIDTH);
  for (i=0;i<3;i++) {		//minimise, maximise, close
    bx=w-4-(3-i)*WF_BTN_STEP;
    WFBox(dc,bx,4,WF_BTN_W,WF_BTN_H,LTGRAY);
    WFBevel(dc,bx,4,WF_BTN_W,WF_BTN_H);
    if (i==0)
      WFBox(dc,bx+6,14,9,3,BLACK);
    else if (i==1) {
      WFBox(dc,bx+5,7,11,3,BLACK);
      WFBox(dc,bx+5,7,1,10,BLACK);
      WFBox(dc,bx+15,7,1,10,BLACK);
      WFBox(dc,bx+5,16,11,1,BLACK);
    } else {
      dc->color=BLACK;
      GrLine(dc,bx+6,7,bx+14,15);
      GrLine(dc,bx+7,7,bx+15,15);
      GrLine(dc,bx+14,7,bx+6,15);
      GrLine(dc,bx+15,7,bx+7,15);
    }
  }
  dc->color=BLACK;		//menu row
  GrPrint(dc,12,WF_TITLE_H+1,"File");
  GrPrint(dc,56,WF_TITLE_H+1,"Tools");
  GrPrint(dc,108,WF_TITLE_H+1,"Help");

  if (WFHasCtrl(task,CTRLT_WIN_VSCROLL)) {	//track for TempleOS's scroll thumb
    WFBox(dc,w-FONT_WIDTH,wf_top*FONT_HEIGHT,FONT_WIDTH,h-(wf_top+wf_bot)*FONT_HEIGHT,LTGRAY);
    WFBevel(dc,w-FONT_WIDTH,wf_top*FONT_HEIGHT,FONT_WIDTH,h-(wf_top+wf_bot)*FONT_HEIGHT,TRUE);
  }
  y0=h-wf_bot*FONT_HEIGHT;	//status bar
  WFBevel(dc,4,y0+2,w-8,13,TRUE);
  dc->color=BLACK;
  WFPrint(dc,8,y0+5,st,(w-16)/FONT_WIDTH);

  DCDel(dc);
  task->pix_left=pl;
  task->pix_right=pr;
  task->pix_top=pt;
  task->pix_bottom=pb;
  task->scroll_x=sx;
  task->scroll_y=sy;
  SetRFlags(old_flags);
}

I64 WinFrameHit(CTask *task,I64 x,I64 y)
{//What part of task's frame pixel (x,y) is on: WFH_*.
  I64 l,t,w,h;
  if (!WinFramed(task)) return WFH_NONE;
  l=task->pix_left-FONT_WIDTH;
  t=task->pix_top-wf_top*FONT_HEIGHT;
  w=task->pix_right+FONT_WIDTH-l+1;
  h=task->pix_bottom+wf_bot*FONT_HEIGHT-t+1;
  x-=l;
  y-=t;
  if (!(0<=x<w && 0<=y<h)) return WFH_NONE;
  if (y<WF_TITLE_H) {
    if (x>=w-4-WF_BTNS_W && 4<=y<4+WF_BTN_H) return WFH_MIN+(x-(w-4-WF_BTNS_W))/WF_BTN_STEP;
    if (x<24 && 4<=y<4+WF_BTN_H) return WFH_SYS;
    return WFH_TITLE;
  }
  if (y<wf_top*FONT_HEIGHT) {
    if (8<=x<48) return WFH_FILE;
    if (52<=x<100) return WFH_TOOLS;
    if (104<=x<144) return WFH_HELP;
    return WFH_NONE;
  }
  if (y>=h-wf_bot*FONT_HEIGHT) {
    if (x>=w-16) return WFH_SIZE;
    return WFH_BOTTOM;
  }
  if (x<FONT_WIDTH) return WFH_LEFT;
  if (x>=w-FONT_WIDTH) return WFH_RIGHT;
  return WFH_NONE;
}

Bool WinFrameInside(I64 x,I64 y,CTask *task)
{//WinInside, counting the frame's rows.
  if (WinFramed(task) && TaskValidate(task) && Bt(&task->display_flags,DISPLAYf_SHOW))
    return task->pix_left-FONT_WIDTH<=x<=task->pix_right+FONT_WIDTH &&
	  task->pix_top-wf_top*FONT_HEIGHT<=y<=task->pix_bottom+wf_bot*FONT_HEIGHT;
  return WinInside(x,y,task,FONT_WIDTH);
}

U0 WinFrameMax(CTask *task)
{//Maximise, or put back. The desktop's taskbar is the bottom 4 rows.
  I64 i,f=-1;
  for (i=0;i<WF_MAX_N;i++)
    if (wf_max_task[i]==task) f=i;
  if (f>=0) {
    wf_max_task[f]=NULL;
    WinHorz(wf_max_l[f],wf_max_r[f],task);
    WinVert(wf_max_t[f],wf_max_b[f],task);
  } else {
    for (i=WF_MAX_N-1;i>=0;i--)
      if (!wf_max_task[i] || !TaskValidate(wf_max_task[i])) f=i;
    if (f<0) f=0;
    wf_max_task[f]=task;
    wf_max_l[f]=task->win_left;
    wf_max_r[f]=task->win_right;
    wf_max_t[f]=task->win_top;
    wf_max_b[f]=task->win_bottom;
    WinHorz(1,TEXT_COLS-2,task);
    WinVert(wf_top,TEXT_ROWS-5-wf_bot,task);
  }
  WinToTop(task);
}

Bool WinFrameMinimised(CTask *task)
{
  I64 i;
  for (i=0;i<WF_MAX_N;i++)
    if (wf_min_task[i]==task) return TRUE;
  return FALSE;
}

U0 WinFrameRestore(CTask *task)
{//Show a window again (it may be minimised) and put it in front.
  I64 i;
  for (i=0;i<WF_MAX_N;i++)
    if (wf_min_task[i]==task) wf_min_task[i]=NULL;
  if (TaskValidate(task)) {
    LBts(&task->display_flags,DISPLAYf_SHOW);
    WinToTop(task);
    LBts(&sys_semas[SEMA_UPDATE_WIN_Z_BUF],0);
  }
}

Bool WinFrameClick(CTask *task,I64 h)
{//A click (button released) on part h of the frame. TRUE if it was used.
  I64 i,f=-1;
  switch (h) {
    case WFH_SYS:
    case WFH_FILE:	//For now File opens the menu TempleOS had under MENU.
      TaskMsg(task,0,MSG_KEY_DOWN,CH_CTRLM,0x43200000432,0);
      return TRUE;
    case WFH_CLOSE:
      if (DocPut(task))
	TaskMsg(task,0,MSG_KEY_DOWN,CH_SHIFT_ESC,0,0);
      else
	Kill(task,FALSE);
      return TRUE;
    case WFH_MAX:
      WinFrameMax(task);
      return TRUE;
    case WFH_MIN:	//Hidden; the desktop's taskbar brings it back (WinFrameRestore).
      for (i=WF_MAX_N-1;i>=0;i--)
	if (!wf_min_task[i] || !TaskValidate(wf_min_task[i])) f=i;
      if (f<0) f=0;
      wf_min_task[f]=task;
      LBtr(&task->display_flags,DISPLAYf_SHOW);
      LBts(&sys_semas[SEMA_UPDATE_WIN_Z_BUF],0);
      return TRUE;
    case WFH_HELP:
      TaskMsg(task,0,MSG_KEY_DOWN,0,SC_F1,0);
      return TRUE;
    case WFH_TOOLS:	//For now Tools opens Options for this window (Settings/WinOptions.HC).
      if (wf_options_fp)
	Spawn(wf_options_fp,task,"Window options");
      return TRUE;
  }
  return FALSE;
}

Bool WinFrameDrag(CTask *task,I64 h)
{//Mouse button pressed on part h of the frame: move or size the window while it is held.
//TRUE if h is a button, which then acts when the mouse button is let go.
  I64 x=ms.pos_text.x-task->win_left,y=ms.pos_text.y-task->win_top,t;
  if (h==WFH_SYS || WFH_MIN<=h<=WFH_HELP)
    return TRUE;
  if (h==WFH_TITLE) {//Double-click: maximise, or put back, as in Windows
    if (task==wf_dbl_task && tS-wf_dbl_t<ms.dbl_time) {
      wf_dbl_task=NULL;
      WinFrameMax(task);
      while (ms.lb) WinMgrSleep;
      return FALSE;
    }
    wf_dbl_task=task;
    wf_dbl_t=tS;
  }
  WinToTop(task);
  while (ms.lb && TaskValidate(task)) {
    if (h==WFH_TITLE || h==WFH_LEFT) {
      t=ms.pos_text.y-y;
      if (t<wf_top) t=wf_top;
      WinHorz(ms.pos_text.x-x,task->win_width-1+ms.pos_text.x-x,task);
      WinVert(t,task->win_height-1+t,task);
    } else if (h==WFH_RIGHT)
      WinHorz(task->win_left,ms.pos_text.x-1,task);
    else if (h==WFH_BOTTOM)
      WinVert(task->win_top,ms.pos_text.y-wf_bot,task);
    else if (h==WFH_SIZE) {
      WinHorz(task->win_left,ms.pos_text.x-1,task);
      WinVert(task->win_top,ms.pos_text.y-wf_bot,task);
    }
    WinMgrSleep;
  }
  return FALSE;
}

wf_top=4;	//title bar 2 rows, menu row 2 rows
wf_bot=2;	//status bar
win_frame_fp=&WinFrameDraw;

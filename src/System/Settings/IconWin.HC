#help_index "Settings"
//IconWin.HC - a window with pictures to double-click. Settings and Hardware both use it.
//
//Fill in a list of CIcon and a CIconWin, then call IconWinRun(). It uses the current window
//until ESC, and adapts to its width. It can be used inside itself: Settings opens Hardware.
//
//The draw functions (pic, status) run in the window manager's task many times a second. Keep them
//short, and never wait or print in them.

#define ICW_W		120	//One icon takes this much room
#define ICW_H		90
#define ICW_HEAD	24	//Title bar
#define ICW_FOOT	36

public class CIcon
{
  U8	*name,*info;		//info: the line at the bottom. May be NULL.
  U0	(*pic)(CDC *dc,I64 x,I64 y,I64 data);	//Picture, 64 by 40
  U0	(*status)(U8 *st,I64 data);		//Text below the name, at most 14 characters. NULL: none
  U0	(*open)(I64 data);			//Double-click
  I64	data;			//For the functions above
};

public class CIconWin
{
  U8	*title;
  CIcon *icons;
  I64	num,sel,cols;
  Bool	(*key)(CIconWin *w,I64 ch);	//Other keys. NULL: none
  I64	first;		//First row shown, for the scroll bar
  Bool	reveal;		//Scroll to the chosen icon
};

//While a picture is drawn on a full-colour screen, its boxes are shaded: top and bottom colour
//for each of the 16 colours.
Bool icw_shade=FALSE;
U32 icw_top[COLORS_NUM]={0x3A4450,0x4C7FE0,0x3FB84E,0x4FC3D6,0xE0604F,0xC060C8,0xC98A3C,
  0xE6EBF0,0x7E8894,0x7FB2FF,0x8FF09A,0xA8ECFF,0xFF9A8C,0xF5A0F5,0xFFF0A0,0xFFFFFF};
U32 icw_bottom[COLORS_NUM]={0x10151C,0x1B3F9A,0x15752A,0x16788C,0x9A1C10,0x7A2484,0x7A4A12,
  0xB4BEC8,0x4A535E,0x2F6FD8,0x35B84A,0x4FB4DC,0xD8402E,0xC04CC4,0xF0C030,0xE2E8EF};

public U0 IcwBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 color)
{//Draw a filled box.
  if (icw_shade && 0<=color<COLORS_NUM)
    Gr32VGrad(dc,x,y,w,h,icw_top[color],icw_bottom[color]);
  else
    WFBox(dc,x,y,w,h,color);
}

U0 IcwText(CDC *dc,I64 x,I64 y,U8 *st,I64 color)
{//Centered in one icon's room, cut off if it's too long.
  I64 w=MinI64(GrSmoothLen(st,FALSE),ICW_W-4);
  WFPrint(dc,x+(ICW_W-w)/2,y-4,st,w,color);
}

I64 IcwLeft(CTask *task,CIconWin *w)
{//Left edge, so that the icons sit in the middle
  return (task->pix_width-w->cols*ICW_W)/2;
}

U0 IcwLayout(CTask *task,CIconWin *w)
{//Columns and scroll bar for the window's size.
  CWinScroll *s=&task->vert_scroll;
  I64 rows=MaxI64(1,(task->pix_height-ICW_HEAD-ICW_FOOT)/ICW_H),row;
  w->cols=MaxI64(1,task->pix_width/ICW_W);
  s->min=0;
  s->max=MaxI64(0,(w->num+w->cols-1)/w->cols-rows);
  if (LBtr(&s->flags,WSSf_SET_TO_POS))
    w->first=s->pos;
  if (w->reveal) {
    row=w->sel/w->cols;
    w->first=MinI64(row,MaxI64(w->first,row-rows+1));
    w->reveal=FALSE;
  }
  s->pos=w->first=MaxI64(0,MinI64(w->first,s->max));
}

U0 IcwDraw(CTask *task,CDC *dc)
{
  CIconWin *w=task->user_data;
  CIcon *c;
  I64 i,x,y,pw=task->pix_width,ph=task->pix_height,left,ink,paper;
  U8 st[64];
  if (!w)
    return;
  IcwLayout(task,w);
  left=IcwLeft(task,w);
  IcwBox(dc,0,0,pw,ph,TH_WINDOW);
  IcwBox(dc,0,0,pw,ICW_HEAD-4,TH_TITLE);
  GrSmooth(dc,8,2,w->title,TH_TITLE_TEXT);
  for (i=w->first*w->cols;i<w->num;i++) {
    c=&w->icons[i];
    x=left+(i%w->cols)*ICW_W;
    y=ICW_HEAD+(i/w->cols-w->first)*ICW_H;
    if (i==w->sel) {
      IcwBox(dc,x+3,y,ICW_W-6,ICW_H-4,TH_SELECT);
      IcwBox(dc,x+5,y+2,ICW_W-10,ICW_H-8,TH_BUTTON);
      ink=TH_BUTTON_TEXT;
      paper=TH_BUTTON;
    } else {
      ink=TH_WINDOW_TEXT;
      paper=TH_WINDOW;
    }
    icw_shade=Gr32On;
    (*c->pic)(dc,x+(ICW_W-64)/2,y+8,c->data);
    icw_shade=FALSE;
    IcwText(dc,x,y+54,c->name,ink);
    if (c->status) {
      *st=0;
      (*c->status)(st,c->data);
      IcwText(dc,x,y+70,st,ThInk(BLUE,paper,ink));
    }
  }
  WFBox(dc,0,ph-ICW_FOOT,pw,ICW_FOOT,TH_BUTTON);
  WFBevel(dc,0,ph-ICW_FOOT,pw,ICW_FOOT);
  if (0<=w->sel<w->num && w->icons[w->sel].info)
    WFPrint(dc,6,ph-ICW_FOOT+2,w->icons[w->sel].info,pw-12);
  WFPrint(dc,6,ph-ICW_FOOT+18,"Double-click: open   Esc: close",pw-12,TH_GRAY_TEXT);
}

U0 IcwOpen(CIconWin *w)
{//The page opens inside this same window (Steve, 29 Dec 2026: not in a window of its own),
//so the icons are put away while it runs and come back after.
  U8 *old_draw=Fs->draw_it;
  I64 old_data=Fs->user_data;
  if (0<=w->sel<w->num && w->icons[w->sel].open) {
    Fs->draw_it=NULL;
    WinTallNew;
    DocScroll(ON);
    DocClear;
    try
      (*w->icons[w->sel].open)(w->icons[w->sel].data);
    catch
      Fs->catch_except=TRUE;
    DocClear;
    DocCursor;
    DocScroll;
    LBtr(&Fs->vert_scroll.flags,WSSf_SET_TO_POS);
    Fs->user_data=old_data;
    Fs->draw_it=old_draw;
  }
}

public U0 IconWinRun(CIconWin *w)
{//Show the window until ESC. Mouse, or arrows and ENTER.
  I64 a1,a2,msg,sc,i,old_data=Fs->user_data;
  Bool quit=FALSE,old_scroll;
  w->cols=1;
  w->first=0;
  w->reveal=TRUE;
  SettingsPush;
  AutoComplete;
  DocCursor;
  DocClear;
  old_scroll=DocScroll;
  LBtr(&Fs->vert_scroll.flags,WSSf_SET_TO_POS);
  Fs->user_data=w;
  Fs->draw_it=&IcwDraw;
  try {
    while (!quit) {
      msg=GetMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_D_DOWN);
      switch (msg) {
	case MSG_MS_L_DOWN:
	case MSG_MS_L_D_DOWN:
	  i=-1;
	  a1-=IcwLeft(Fs,w);
	  if (ICW_HEAD<=a2<Fs->pix_height-ICW_FOOT && 0<=a1<w->cols*ICW_W)
	    i=((a2-ICW_HEAD)/ICW_H+w->first)*w->cols+a1/ICW_W;
	  if (0<=i<w->num) {
	    w->sel=i;
	    if (msg==MSG_MS_L_D_DOWN) {
	      IcwOpen(w);
	      FlushMsgs;
	    }
	  }
	  break;
	case MSG_KEY_DOWN:
	  sc=a2.u8[0];
	  switch (a1) {
	    case CH_ESC:
	    case CH_SHIFT_ESC:
	      quit=TRUE;
	      break;
	    case '\n':
	      IcwOpen(w);
	      break;
	    case 0:
	      i=w->sel;
	      if (sc==SC_CURSOR_RIGHT)
		i++;
	      else if (sc==SC_CURSOR_LEFT)
		i--;
	      else if (sc==SC_CURSOR_DOWN)
		i+=w->cols;
	      else if (sc==SC_CURSOR_UP)
		i-=w->cols;
	      if (0<=i<w->num) {
		w->sel=i;
		w->reveal=TRUE;
	      }
	      break;
	    default:
	      if (w->key)
		(*w->key)(w,a1);
	  }
	  break;
      }
    }
  } catch
    Fs->catch_except=TRUE;		//CTRL-ALT-C also closes it
  Fs->draw_it=NULL;
  Fs->user_data=old_data;
  DocScroll(old_scroll);
  SettingsPop;
}

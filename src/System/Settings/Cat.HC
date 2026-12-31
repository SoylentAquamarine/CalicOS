//Cat.HC - the desktop cat: a small calico that runs after the pointer, climbs onto windows, sits
//on their edge, purrs, falls asleep, and falls when its window goes away.
//
//It only watches: it never takes a click or a key, so whatever is under it works as always. One
//click on its icon beside the clock sends it away. Control Panel > Desktop cat brings it back.
//
//CatDraw runs in the window manager's task, called by the desktop (CDTopDraw in
//Desktop/Classic.HC). It looks at the windows once a picture and draws about 200 small boxes.

//What it is doing
#define CATD_REST	0	//Sits, purrs, sleeps
#define CATD_RUN	1
#define CATD_CLIMB	2
#define CATD_FALL	3

#define CAT_NOTHING	1000000	//Nothing to stand on

class CCatPlace
{//A window's outside edges
  I64	l,r,t,b;
};

Bool cat_on=FALSE;
F64 cat_x=60,cat_y=0,cat_vx=0,cat_vy=0;	//Between its feet
F64 cat_last=0,cat_since=0;		//When it last moved; since when it rests
I64 cat_do=CATD_FALL,cat_dir=1,cat_size=1;
I64 cat_ms_x=0,cat_ms_y=0;		//The pointer when it fell asleep
CTask *cat_wall=NULL;			//The window it climbs
Bool cat_lift=FALSE;			//The Start menu is open: it stands on that too
I64 cat_lift_l=0,cat_lift_r=0,cat_lift_t=0;

Bool CatLift(I64 l,I64 r,I64 t)
{//The desktop says where the open Start menu is. TRUE: the cat is on it or on its way up, so it
//is drawn after the menu.
  cat_lift=TRUE;
  cat_lift_l=l;
  cat_lift_r=r;
  cat_lift_t=t;
  return cat_on && l<=cat_x<r && cat_y>=t;
}

Bool CatPlace(CTask *task,CCatPlace *p)
{//A window it can climb: with a frame, shown, and room for a cat on top
  if (!TaskValidate(task) || !Bt(&task->display_flags,DISPLAYf_SHOW))
    return FALSE;
  if (!WinFramed(task))
    return FALSE;
  p->l=(task->win_left-1)*FONT_WIDTH;
  p->r=(task->win_right+1+wf_rgt)*FONT_WIDTH;
  p->t=(task->win_top-wf_top)*FONT_HEIGHT;
  p->b=(task->win_bottom+1+wf_bot)*FONT_HEIGHT;
  return p->t>=WinAreaTop*FONT_HEIGHT+20*cat_size;
}

Bool CatHidden(CTask *task,I64 x,I64 y)
{//Is this point of a window behind another one? Later in the list is in front.
  CCatPlace p;
  task=task->next_task;
  while (task!=sys_winmgr_task) {
    if (TaskValidate(task) && Bt(&task->display_flags,DISPLAYf_SHOW) && WinFramed(task)) {
      CatPlace(task,&p);
      if (p.l<=x<p.r && p.t<=y<p.b)
	return TRUE;
    }
    task=task->next_task;
  }
  return FALSE;
}

I64 CatGround(I64 x,I64 y,CTask **_on=NULL)
{//The first thing to stand on at or below y
  I64 best=(WinAreaBot+1)*FONT_HEIGHT;
  CTask *task=sys_winmgr_task->next_task,*on=NULL;
  CCatPlace p;
  if (!desk_side)
    best=WinAreaBot*FONT_HEIGHT+FONT_HEIGHT-1;
  while (task!=sys_winmgr_task) {
    if (CatPlace(task,&p) && p.l<=x<p.r && y<=p.t<best && !CatHidden(task,x,p.t)) {
      best=p.t;
      on=task;
    }
    task=task->next_task;
  }
  if (cat_lift && cat_lift_l<=x<cat_lift_r && y<=cat_lift_t<best) {
    best=cat_lift_t;
    on=NULL;
  }
  if (_on)
    *_on=on;
  return best;
}

CTask *CatLedge(I64 x,I64 y,CTask *not)
{//The window to climb for a pointer at x,y: it is in it or near its top edge, which is higher than
//the cat.
  CTask *task=sys_winmgr_task->next_task,*best=NULL;
  CCatPlace p;
  I64 d,least=CAT_NOTHING;
  while (task!=sys_winmgr_task) {
    if (task!=not && CatPlace(task,&p) && p.t<cat_y-20*cat_size && p.l-30<=x<p.r+30 &&
	  !CatHidden(task,ClampI64(x,p.l,p.r-1),p.t)) {
      d=AbsI64(p.t-y);
      if (d<least && (p.t<=y<p.b || d<AbsI64(cat_y-y))) {	//Or the pointer is in that window
	least=d;
	best=task;
      }
    }
    task=task->next_task;
  }
  return best;
}

U0 CatRest()
{
  if (cat_do!=CATD_REST) {
    cat_do=CATD_REST;
    cat_since=tS;
  }
}

U0 CatStep(F64 dt)
{
  I64 goal=ms.pos.x,left=WinAreaLeft*FONT_WIDTH+20*cat_size,ground,away,half=16*cat_size,
	right=(WinAreaRight+1)*FONT_WIDTH-20*cat_size,s=cat_size;
  CTask *on,*up;
  CCatPlace p;
  Bool climb=FALSE,wall;
  if (cat_lift && cat_lift_l<=cat_x<cat_lift_r && cat_y>=cat_lift_t) {
    if (cat_y>cat_lift_t) {		//Up with the menu, in a quarter of a second
      cat_do=CATD_FALL;
      cat_vx=cat_vy=0;
      cat_y-=4*(WinAreaBot*FONT_HEIGHT-cat_lift_t)*dt;
    }
    if (cat_y<=cat_lift_t) {		//There it waits: beside the menu it would hide words
      cat_y=cat_lift_t;
      CatRest;
    }
    return;
  }
  if (cat_do==CATD_CLIMB) {
    if (!CatPlace(cat_wall,&p)) {
      cat_do=CATD_FALL;			//Closed, or moved to where it can't go
      cat_vx=cat_vy=0;
      return;
    }
    away=p.l-half;
    if (cat_dir<0)
      away=p.r+half;
    if (Abs(cat_x-away)>12*s) {		//The window was moved from under its paws
      cat_do=CATD_FALL;
      cat_vx=cat_vy=0;
      return;
    }
    cat_x=away;
    if (cat_y>p.b)			//Below the window: it leaps up to it
      cat_y-=320*s*dt;
    else
      cat_y-=110*s*dt;
    if (cat_y<=p.t) {
      cat_y=p.t;
      cat_x+=cat_dir*(half+4*s);
      cat_do=CATD_RUN;
    }
    return;
  }
  if (cat_do==CATD_FALL) {
    ground=CatGround(cat_x,cat_y);
    cat_vy=Min(cat_vy+900*s*dt,700*s);
    cat_y+=cat_vy*dt;
    cat_x=Clamp(cat_x+cat_vx*dt,left,right);
    if (cat_y>=ground) {
      cat_y=ground;
      CatRest;
    }
    return;
  }
  ground=CatGround(cat_x,cat_y-3,&on);
  if (ground>cat_y+3) {			//Nothing under it any more
    cat_do=CATD_FALL;
    cat_vy=0;
    cat_vx=0;
    if (goal!=ToI64(cat_x))
      cat_vx=cat_dir*60*s;
    return;
  }
  cat_y=ground;
  if (ms.pos.y<cat_y-60*s && (up=CatLedge(ms.pos.x,ms.pos.y,on))) {
    CatPlace(up,&p);			//Up at the nearest side with room for it
    away=p.l-half;
    if (away<left || p.r+half<=right && AbsI64(p.r+half-cat_x)<AbsI64(away-cat_x))
      away=p.r+half;
    if (left<=away<=right) {
      wall=!on;				//From the top of another window only if that reaches there
      if (on)
	wall=CatGround(away,cat_y-3)<=cat_y+3;
      goal=away;
      climb=wall;
    }
  } else if (on && ms.pos.y>cat_y+40*s) {	//The pointer is lower: down if it is beside the window
    CatPlace(on,&p);
    if (goal<p.l)
      goal=p.l-half;
    else if (goal>=p.r)
      goal=p.r+half;
  }
  goal=ClampI64(goal,left,right);
  away=AbsI64(goal-cat_x);
  if (climb && away<8*s) {
    cat_wall=up;
    cat_dir=1;
    if (goal>=p.r)
      cat_dir=-1;
    cat_do=CATD_CLIMB;
    return;
  }
  if (cat_do==CATD_REST) {
    if (tS-cat_since>15) {		//Asleep: only a real move wakes it
      if (AbsI64(ms.pos.x-cat_ms_x)+AbsI64(ms.pos.y-cat_ms_y)<80*s)
	return;
      cat_since=tS;
    } else {
      cat_ms_x=ms.pos.x;
      cat_ms_y=ms.pos.y;
    }
    if (away<44*s && !climb)
      return;
    cat_do=CATD_RUN;
  }
  if (away<14*s && !climb) {
    CatRest;
    return;
  }
  cat_dir=1;
  if (goal<cat_x)
    cat_dir=-1;
  cat_x+=cat_dir*Min(190*s*dt,away);
}

U0 CatBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 ch)
{
  I64 c=BLACK;
  U32 rgb=0x2B2B2E;
  switch (ch) {
    case 'w': c=WHITE; rgb=0xFFFFFF; break;
    case 'o': c=BROWN; rgb=0xE58A3C; break;
    case 'b': rgb=0x3C3C42; break;
    case 'p': c=LTRED; rgb=0xE88A8A; break;
  }
  if (Gr32On)
    Gr32Rect(dc,x,y,w,h,rgb);
  else
    WFBox(dc,x,y,w,h,c);
}

U0 CatPose(CDC *dc,I64 pose,I64 cx,I64 feet,I64 dir,I64 s)
{//dir -1: looking left
  I64 i,j,n,w=40,h=28,x;
  U8 *row,ch;
  if (pose>=CAT_CLIMB) {
    w=28;
    h=40;
  }
  for (j=0;j<h;j++) {
    row=cat_art[pose]+j*w;
    for (i=0;i<w;i+=n) {
      ch=row[i];
      n=1;
      while (i+n<w && row[i+n]==ch)
	n++;
      if (ch!='.') {
	x=i-w/2;
	if (dir<0)
	  x=-x-n;
	CatBox(dc,cx+x*s,feet+(j-h+2)*s,n*s,s,ch);
      }
    }
  }
}

U0 CatDraw(CDC *dc)
{
  F64 now=tS,dt=now-cat_last,rest;
  I64 pose,beat=now*8,n;
  U8 *say=NULL;
  if (!cat_on)
    return;
  cat_size=1;
  if (GR_HEIGHT>=900)
    cat_size=2;
  if (dt>0.1)				//The first time, or something held the screen up
    dt=0.1;
  cat_last=now;
  CatStep(dt);
  rest=now-cat_since;
  switch (cat_do) {
    case CATD_RUN:
      pose=CAT_RUN+(beat&1);
      break;
    case CATD_CLIMB:
      pose=CAT_CLIMB+(beat&1);
      break;
    case CATD_FALL:
      pose=CAT_RUN;
      break;
    default:
      if (rest<0.4)
	pose=CAT_STAND;
      else if (rest<4) {
	pose=CAT_SIT;
	if (beat%12<3)
	  pose=CAT_WAG;
      } else if (rest<15) {
	pose=CAT_PURR;
	if (beat%16<8)
	  say="prrr";
      } else {
	pose=CAT_SLEEP+(beat/8&1);
	say="z";
	if (beat/8&1)
	  say="zz";
      }
  }
  if (cat_do==CATD_CLIMB)		//Its paws are at the right of the picture, on the wall
    CatPose(dc,pose,ToI64(cat_x)+cat_dir*2*cat_size,ToI64(cat_y)+12*cat_size,cat_dir,cat_size);
  else
    CatPose(dc,pose,ToI64(cat_x),ToI64(cat_y),cat_dir,cat_size);
  if (say) {
    n=ToI64(cat_y)-42*cat_size;
    if (n>0)
      GrSmooth(dc,ToI64(cat_x)+cat_dir*10*cat_size-6,n,say,ThDeskInk,FALSE,ThDeskInk(TRUE));
  }
}

//================================ On, off

U0 CatSet(Bool on)
{
  if (on && !cat_on) {			//It comes from above
    cat_x=ms.pos.x;
    cat_y=(WinAreaTop+1)*FONT_HEIGHT;
    cat_do=CATD_FALL;
    cat_vx=cat_vy=0;
    cat_last=tS;
  }
  cat_on=on;
}

Bool CatThere() {return cat_on;}
U0 CatTip(U8 *st) {StrCpy(st,"Desktop cat: click to send it away");}
U0 CatAway()
{
  CatSet(FALSE);
  SetNumPut("cat",0);
}

U0 CatIcon(CDC *dc,I64 x,I64 y)
{//A paw, 18 by 16
  IcwBox(dc,x+5,y+8,8,6,TH_BUTTON_TEXT);
  IcwBox(dc,x+4,y+10,10,3,TH_BUTTON_TEXT);
  IcwBox(dc,x+1,y+6,3,4,TH_BUTTON_TEXT);
  IcwBox(dc,x+5,y+2,3,4,TH_BUTTON_TEXT);
  IcwBox(dc,x+10,y+2,3,4,TH_BUTTON_TEXT);
  IcwBox(dc,x+14,y+6,3,4,TH_BUTTON_TEXT);
}

U0 CatPic(CDC *dc,I64 x,I64 y,I64)
{
  CatPose(dc,CAT_SIT,x+34,y+36,1,1);
}

U0 CatStatus(U8 *st,I64)
{
  StrCpy(st,"away");
  if (cat_on)
    StrCpy(st,"here");
}

U0 CatOpen(I64)
{
  CDoc *doc;
  I64 choice;
  U8 *st,*go;
  do {
    st="away";
    go="Call it";
    if (cat_on) {
      st="here";
      go="Send it away";
    }
    doc=SetMenu("Desktop cat","The cat is %s.\n\nIt runs after the pointer, climbs onto windows and sleeps.\n"
	  "It never gets in the way: clicks go to what is under it.\n",st);
    DocPrint(doc,"$$MU,\"%s\",LE=1$$\n",go);
    choice=SetMenuRun(doc);
    if (choice==1) {
      CatSet(!cat_on);
      SetNumPut("cat",cat_on);
    }
  } while (choice>0);
}

U0 CatInit()
{
  CTrayIcon *t=TrayAdd("Desktop cat");
  if (t) {
    t->pic=&CatIcon;
    t->tip=&CatTip;
    t->save=&CatAway;		//No page and no panel: a click calls this
    t->there=&CatThere;
  }
  CatSet(SetNum("cat",1,0,1));	//On, but whoever sent it away has a 0 saved
}
CatInit;
SettingAdd("Desktop cat","A small calico that runs after the pointer",&CatPic,&CatOpen,&CatStatus);

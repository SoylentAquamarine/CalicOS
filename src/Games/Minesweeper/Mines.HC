#help_index "Games"
//Mines.HC - Minesweeper. Start it with Run.HC.
//
//Left button: open. Right button: flag. Click an open number that has all its flags: open the
//rest around it. The first click is always safe: the mines are laid after it, away from it.
//
//The rules are at the top and don't draw anything, so that a test can play without a window
//(tools/tests/games/MinesTest.HC). MinesDraw runs in the window manager's task: it only looks.

#define MN_MAX		480	//Largest field, 30 by 16
#define MN_HEAD		44	//Counters and the cat
#define MN_FOOT		32	//Sizes and the best time

#define MN_NEW		0	//No mines laid yet
#define MN_PLAY		1
#define MN_LOST		2
#define MN_WON		3

#define MN_CLOSED	0
#define MN_FLAG		1
#define MN_OPEN		2

class CMines
{
  I64	size,w,h,mines,state,opened,flags,hit;
  I64	cur;		//Chosen with the keyboard, -1: none
  I64	secs,best;
  F64	start;
  Bool	press;		//The button is down on the field: the cat holds its breath
  U8	mine[MN_MAX],look[MN_MAX],near[MN_MAX];
};

I64 mn_w[3]={9,16,30};
I64 mn_h[3]={9,16,16};
I64 mn_mines[3]={10,40,99};
U8 *mn_names[3]={"Small","Medium","Large"};
U8 *mn_best[3]={"mines_small","mines_medium","mines_large"};

U0 MinesNew(CMines *m,I64 size)
{
  MemSet(m,0,sizeof(CMines));
  m->size=size;
  m->w=mn_w[size];
  m->h=mn_h[size];
  m->mines=mn_mines[size];
  m->hit=m->cur=-1;
}

I64 MinesAround(CMines *m,I64 i,I64 *list)
{//The fields next to field i: up to 8.
  I64 x=i%m->w,y=i/m->w,dx,dy,n=0;
  for (dy=-1;dy<=1;dy++)
    for (dx=-1;dx<=1;dx++)
      if ((dx || dy) && 0<=x+dx<m->w && 0<=y+dy<m->h)
	list[n++]=(y+dy)*m->w+x+dx;
  return n;
}

U0 MinesLay(CMines *m,I64 first)
{//Not at the first click or next to it.
  I64 left=m->mines,i,j,n,list[8],all=m->w*m->h;
  Bool ok;
  n=MinesAround(m,first,list);
  while (left) {
    i=RandU32%all;
    ok=i!=first && !m->mine[i];
    for (j=0;j<n;j++)
      if (list[j]==i)
	ok=FALSE;
    if (ok) {
      m->mine[i]=1;
      left--;
    }
  }
  for (i=0;i<all;i++) {
    n=MinesAround(m,i,list);
    for (j=0;j<n;j++)
      m->near[i]+=m->mine[list[j]];
  }
  m->start=tS;
  m->state=MN_PLAY;
}

U0 MinesOpen(CMines *m,I64 i)
{//Open field i, and all around it when it touches no mine, and so on.
  I64 todo[MN_MAX],n=0,j,k,list[8],all=m->w*m->h;
  if (m->state>MN_PLAY || m->look[i])
    return;
  if (m->state==MN_NEW)
    MinesLay(m,i);
  if (m->mine[i]) {
    m->hit=i;
    m->state=MN_LOST;
    return;
  }
  m->look[i]=MN_OPEN;
  m->opened++;
  todo[n++]=i;
  while (n) {
    i=todo[--n];
    if (!m->near[i]) {
      k=MinesAround(m,i,list);
      for (j=0;j<k;j++)
	if (!m->look[list[j]]) {
	  m->look[list[j]]=MN_OPEN;	//Marked before it waits, so each waits once
	  m->opened++;
	  todo[n++]=list[j];
	}
    }
  }
  if (m->opened==all-m->mines) {
    m->state=MN_WON;
    for (j=0;j<all;j++)
      if (m->mine[j])
	m->look[j]=MN_FLAG;
    m->flags=m->mines;
  }
}

U0 MinesFlag(CMines *m,I64 i)
{
  if (m->state>MN_PLAY)
    return;
  if (m->look[i]==MN_CLOSED) {
    m->look[i]=MN_FLAG;
    m->flags++;
  } else if (m->look[i]==MN_FLAG) {
    m->look[i]=MN_CLOSED;
    m->flags--;
  }
}

U0 MinesClick(CMines *m,I64 i)
{//Open it. An open number with all its flags: open the others around it.
  I64 j,n,list[8],flags=0;
  if (m->look[i]==MN_OPEN) {
    n=MinesAround(m,i,list);
    for (j=0;j<n;j++)
      if (m->look[list[j]]==MN_FLAG)
	flags++;
    if (m->near[i] && flags==m->near[i])
      for (j=0;j<n;j++)
	MinesOpen(m,list[j]);
  } else
    MinesOpen(m,i);
}

//************************************ Pictures
//One letter a dot: k black, w white, o orange, p pink, r red, g gray. A dot is a space.
U8 *mn_cat=
  "..kk........kk.."
  ".kook......kwwk."
  ".koook....kwwwk."
  ".kooookkkkwwwwk."
  ".koooowwwwwwwwk."
  "kooooowwwwwwwwwk"
  "koookowwwwkwwwwk"
  "koookowwwwkwwwwk"
  "koooowwwwwwwwwwk"
  "kwwwwwwppwwwwwwk"
  "kwwwwwkwwkwwwwwk"
  ".kwwwwwkkwwwwwk."
  "..kwwwwwwwwwwk.."
  "...kkkkkkkkkk...";
U8 *mn_mine=
  "................"
  ".......kk......."
  "...k.kkkkkk.k..."
  "....kkkkkkkk...."
  "...kkwwkkkkkk..."
  "...kkwwkkkkkk..."
  "..kkkkkkkkkkkk.."
  "..kkkkkkkkkkkk.."
  "...kkkkkkkkkk..."
  "...kkkkkkkkkk..."
  "....kkkkkkkk...."
  "...k.kkkkkk.k..."
  ".......kk......."
  "................";
U8 *mn_flag=
  "................"
  ".......kk......."
  "....orrrk......."
  "..rrrrrrk......."
  ".rrrrrrrk......."
  "..rrrrrrk......."
  "....rrrrk......."
  "........k......."
  "........k......."
  "........k......."
  "......kkkkk....."
  "....kkkkkkkkk..."
  "....kkkkkkkkk..."
  "................";

U0 MinesDots(CDC *dc,I64 x,I64 y,U8 *art,I64 scale)
{//16 by 14 dots
  I64 i,j,n,c;
  U32 rgb;
  for (j=0;j<14;j++)
    for (i=0;i<16;i+=n) {
      n=1;
      while (i+n<16 && art[j*16+i+n]==art[j*16+i])
	n++;
      switch (art[j*16+i]) {
	case 'k': c=BLACK;   rgb=0x2B2B2E; break;
	case 'w': c=WHITE;   rgb=0xFFFFFF; break;
	case 'o': c=BROWN;   rgb=0xE58A3C; break;
	case 'p': c=LTRED;   rgb=0xE88A8A; break;
	case 'r': c=RED;     rgb=0xD03020; break;
	case 'g': c=DKGRAY;  rgb=0x808080; break;
	default: c=-1;
      }
      if (c>=0) {
	if (Gr32On)
	  Gr32Rect(dc,x+i*scale,y+j*scale,n*scale,scale,rgb);
	else
	  WFBox(dc,x+i*scale,y+j*scale,n*scale,scale,c);
      }
    }
}

U0 MinesCat(CDC *dc,I64 x,I64 y,CMines *m)
{//Eyes and mouth follow the game.
  MinesDots(dc,x,y,mn_cat,2);
  if (m->state==MN_LOST) {		//Eyes shut tight, mouth down
    WFBox(dc,x+6,y+12,8,2,BLACK);
    WFBox(dc,x+18,y+12,8,2,BLACK);
    WFBox(dc,x+12,y+20,8,2,WHITE);
    WFBox(dc,x+14,y+20,4,2,BLACK);
    WFBox(dc,x+12,y+22,2,2,BLACK);
    WFBox(dc,x+18,y+22,2,2,BLACK);
    WFBox(dc,x+14,y+22,4,2,WHITE);
  } else if (m->state==MN_WON) {	//Sunglasses
    WFBox(dc,x+2,y+10,28,2,BLACK);
    WFBox(dc,x+4,y+12,10,6,BLACK);
    WFBox(dc,x+18,y+12,10,6,BLACK);
  } else if (m->press) {		//Wide eyes
    WFBox(dc,x+6,y+10,6,8,WHITE);
    WFBox(dc,x+8,y+12,2,4,BLACK);
    WFBox(dc,x+20,y+10,6,8,WHITE);
    WFBox(dc,x+22,y+12,2,4,BLACK);
  }
}

//************************************ The window
I64 MinesCell(CTask *task,CMines *m)
{//How large a field is: they grow with the window.
  return ClampI64(MinI64((task->pix_width-8)/m->w,(task->pix_height-MN_HEAD-MN_FOOT-8)/m->h),12,40);
}

I64 MinesX(CTask *task,CMines *m)
{
  return (task->pix_width-m->w*MinesCell(task,m))/2;
}

I64 MinesY(CTask *task,CMines *m)
{
  return MN_HEAD+(task->pix_height-MN_HEAD-MN_FOOT-m->h*MinesCell(task,m))/2;
}

I64 MinesAt(CTask *task,CMines *m,I64 x,I64 y)
{//The field at a place in the window. -1: none.
  I64 c=MinesCell(task,m);
  x-=MinesX(task,m);
  y-=MinesY(task,m);
  if (0<=x<m->w*c && 0<=y<m->h*c)
    return y/c*m->w+x/c;
  return -1;
}

U0 MinesCount(CDC *dc,I64 x,I64 n)
{//Red figures on black
  U8 st[8];
  StrPrint(st,"%03d",ClampI64(n,-99,999));
  WFBox(dc,x,8,52,28,BLACK);
  WFBevel(dc,x,8,52,28,TRUE);
  GrSmooth(dc,x+(52-GrSmoothLen(st))/2,14,st,LTRED);
}

I64 MinesSizeX(I64 i)
{//The size buttons at the bottom
  return 6+i*70;
}

U0 MinesField(CDC *dc,CMines *m,I64 i,I64 x,I64 y,I64 c)
{
  I64 look=m->look[i],ink=TH_BUTTON_TEXT,s=c/16;
  U8 *art=NULL,st[2];
  if (!s)
    s=1;
  if (look==MN_OPEN || m->state==MN_LOST && m->mine[i] && look!=MN_FLAG) {
    if (i==m->hit)
      WFBox(dc,x,y,c,c,RED);
    else
      WFBox(dc,x,y,c,c,TH_WINDOW);
    WFBox(dc,x,y,c,1,TH_SHADOW);
    WFBox(dc,x,y,1,c,TH_SHADOW);
    if (m->mine[i])
      art=mn_mine;
    else if (m->near[i]) {
      switch (m->near[i]) {
	case 1: ink=BLUE; break;
	case 2: ink=GREEN; break;
	case 3: ink=RED; break;
	case 4: ink=PURPLE; break;
	case 5: ink=BROWN; break;
	case 6: ink=CYAN; break;
	default: ink=TH_WINDOW_TEXT;
      }
      st[0]='0'+m->near[i];
      st[1]=0;
      GrSmooth(dc,x+(c-GrSmoothLen(st))/2,y+(c-16)/2,st,ThInk(ink,TH_WINDOW,TH_WINDOW_TEXT));
    }
  } else {
    WFBox(dc,x,y,c,c,TH_BUTTON);
    WFBevel(dc,x,y,c,c);
    if (look==MN_FLAG)
      art=mn_flag;
  }
  if (art)
    MinesDots(dc,x+(c-16*s)/2,y+(c-14*s)/2,art,s);
  if (look==MN_FLAG && m->state==MN_LOST && !m->mine[i]) {	//A wrong flag
    WFBox(dc,x+3,y+c/2-1,c-6,3,RED);
  }
  if (i==m->cur) {
    WFBox(dc,x+1,y+1,c-2,2,TH_SELECT);
    WFBox(dc,x+1,y+c-3,c-2,2,TH_SELECT);
    WFBox(dc,x+1,y+1,2,c-2,TH_SELECT);
    WFBox(dc,x+c-3,y+1,2,c-2,TH_SELECT);
  }
}

U0 MinesDraw(CTask *task,CDC *dc)
{
  CMines *m=task->user_data;
  I64 i,x,y,c,pw=task->pix_width,ph=task->pix_height,left,secs;
  U8 st[64];
  if (!m)
    return;
  c=MinesCell(task,m);
  x=MinesX(task,m);
  y=MinesY(task,m);
  WFBox(dc,0,0,pw,ph,TH_BUTTON);
  secs=m->secs;
  if (m->state==MN_PLAY)
    secs=tS-m->start;
  MinesCount(dc,8,m->mines-m->flags);
  MinesCount(dc,pw-60,secs);
  left=(pw-40)/2;
  WFBox(dc,left,3,40,36,TH_BUTTON);
  WFBevel(dc,left,3,40,36);
  MinesCat(dc,left+4,7,m);
  WFBevel(dc,x-2,y-2,m->w*c+4,m->h*c+4,TRUE);
  for (i=0;i<m->w*m->h;i++)
    MinesField(dc,m,i,x+i%m->w*c,y+i/m->w*c,c);
  for (i=0;i<3;i++) {
    WFBevel(dc,MinesSizeX(i),ph-26,66,22,i==m->size);
    WFPrint(dc,MinesSizeX(i)+(66-GrSmoothLen(mn_names[i],FALSE))/2,ph-23,mn_names[i],66);
  }
  *st=0;
  if (m->best)
    StrPrint(st,"Best %d s",m->best);
  WFPrint(dc,222,ph-23,st,MaxI64(0,pw-226),TH_GRAY_TEXT);
}

U0 MinesStart(CMines *m,I64 size,Bool place=TRUE)
{//A new game. place: also give the window the size for it.
  I64 cols,rows,c=24;
  MinesNew(m,size);
  m->best=SetNum(mn_best[size],0,0,999);
  if (place) {
    if (size==1)
      c=20;
    if (size==2)
      c=18;
    cols=MaxI64(mn_w[size]*c+16,310)/8;
    rows=(mn_h[size]*c+MN_HEAD+MN_FOOT+12)/8;
    WinSize((78-cols)/2,(78-cols)/2+cols,MaxI64(3,(52-rows)/2),MaxI64(3,(52-rows)/2)+rows);
    SetNumPut("mines_size",size);
  }
}

U0 MinesDone(CMines *m)
{//Just ended: the time stands still. A best time is kept.
  m->secs=ClampI64(ToI64(tS-m->start),1,999);
  if (m->state==MN_WON && (!m->best || m->secs<m->best)) {
    m->best=m->secs;
    SetNumPut(mn_best[m->size],m->secs);
  }
}

public U0 Minesweeper()
{
  CMines *m=CAlloc(sizeof(CMines));
  I64 a1,a2,msg,i,sc,x,y,was;
  Bool quit=FALSE;
  SettingsPush;
  AutoComplete;
  WinBorder(ON);
  WinTallNew;
  WinTitle("Minesweeper");
  DocCursor;
  DocClear;
  DocScroll;
  MinesStart(m,SetNum("mines_size",0,0,2));
  Fs->user_data=m;
  Fs->draw_it=&MinesDraw;
  try {
    while (!quit) {
      msg=GetMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_D_DOWN|
	    1<<MSG_MS_L_UP|1<<MSG_MS_L_D_UP|1<<MSG_MS_R_DOWN|1<<MSG_MS_R_D_DOWN);
      was=m->state;
      switch (msg) {
	case MSG_MS_L_DOWN:
	case MSG_MS_L_D_DOWN:
	  m->cur=-1;
	  m->press=m->state<=MN_PLAY && MinesAt(Fs,m,a1,a2)>=0;
	  x=a1-(Fs->pix_width-40)/2;
	  if (0<=x<40 && 3<=a2<39)
	    MinesStart(m,m->size,FALSE);
	  y=a2-Fs->pix_height+26;
	  if (0<=y<22)
	    for (i=0;i<3;i++)
	      if (0<=a1-MinesSizeX(i)<66) {
		MinesStart(m,i);
		break;
	      }
	  break;
	case MSG_MS_L_UP:
	case MSG_MS_L_D_UP:
	  if (m->press) {
	    m->press=FALSE;
	    if ((i=MinesAt(Fs,m,a1,a2))>=0)
	      MinesClick(m,i);
	  }
	  break;
	case MSG_MS_R_DOWN:
	case MSG_MS_R_D_DOWN:
	  if ((i=MinesAt(Fs,m,a1,a2))>=0)
	    MinesFlag(m,i);
	  break;
	case MSG_KEY_DOWN:
	  sc=a2.u8[0];
	  switch (a1) {
	    case CH_ESC:
	    case CH_SHIFT_ESC:
	      quit=TRUE;
	      break;
	    case 'n':
	    case 'N':
	      MinesStart(m,m->size,FALSE);
	      break;
	    case '1':
	    case '2':
	    case '3':
	      MinesStart(m,a1-'1');
	      break;
	    case ' ':
	    case '\n':
	      if (m->cur>=0)
		MinesClick(m,m->cur);
	      break;
	    case 'f':
	    case 'F':
	      if (m->cur>=0)
		MinesFlag(m,m->cur);
	      break;
	    case 0:
	      if (sc==SC_CURSOR_RIGHT || sc==SC_CURSOR_LEFT || sc==SC_CURSOR_UP ||
		    sc==SC_CURSOR_DOWN) {
		if (m->cur<0)
		  m->cur=m->h/2*m->w+m->w/2;
		else {
		  x=m->cur%m->w;
		  y=m->cur/m->w;
		  if (sc==SC_CURSOR_RIGHT) x++;
		  if (sc==SC_CURSOR_LEFT) x--;
		  if (sc==SC_CURSOR_DOWN) y++;
		  if (sc==SC_CURSOR_UP) y--;
		  if (0<=x<m->w && 0<=y<m->h)
		    m->cur=y*m->w+x;
		}
	      }
	      break;
	  }
	  break;
      }
      if (was<=MN_PLAY && m->state>MN_PLAY)
	MinesDone(m);
    }
  } catch
    Fs->catch_except=TRUE;		//CTRL-ALT-C also closes it
  Fs->draw_it=NULL;
  Fs->user_data=0;
  Free(m);
  SettingsPop;
}

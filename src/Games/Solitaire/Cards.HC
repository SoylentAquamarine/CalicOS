#help_index "Games"
//Cards.HC - Solitaire (Klondike). Start it with Run.HC.
//
//Drag cards, double-click to put one away, right-click to put all away that can go. Undo as far
//back as you like. One or three cards at a time.
//
//The rules come first and don't draw anything, so that a test can play without a window
//(tools/tests/games/CardsTest.HC). SolDraw runs in the window manager's task: it only looks.

#define SO_STOCK	0
#define SO_WASTE	1
#define SO_HOME		2	//2 to 5: put away, ace to king
#define SO_ROW		6	//6 to 12: the seven rows
#define SO_PILES	13
#define SO_UP		0x40	//Face up. The rest of the byte: suit*13+rank
#define SO_UNDO		400
#define SO_FOOT		32

class CSolPile
{
  U8	n,card[52];
};

class CSolTable
{
  CSolPile p[SO_PILES];
  U8	fan,pad;		//How many of the waste's top cards lie side by side
};

class CSol
{
  CSolTable t;
  CSolTable *undo;
  I64	undo_n,three,moves,secs,wins;
  F64	start;
  Bool	won;
  I64	from,at,grab_x,grab_y;	//Being dragged: from which pile, which card and up. from -1: none
  CDC	*trail;			//The cards jumping about at the end
};

I64 SolRank(I64 c) {return (c&63)%13;}
I64 SolSuit(I64 c) {return (c&63)/13;}	//Spades, hearts, clubs, diamonds: odd ones are red

U0 SolDeal(CSol *s,I64 three)
{
  U8 deck[52];
  I64 i,j,k,c;
  CSolPile *p;
  MemSet(&s->t,0,sizeof(CSolTable));
  s->undo_n=s->moves=s->secs=0;
  s->three=three;
  s->won=FALSE;
  s->from=-1;
  s->start=0;
  for (i=0;i<52;i++)
    deck[i]=i;
  for (i=51;i>0;i--) {
    j=RandU32%(i+1);
    c=deck[i];
    deck[i]=deck[j];
    deck[j]=c;
  }
  k=0;
  for (i=0;i<7;i++) {
    p=&s->t.p[SO_ROW+i];
    for (j=0;j<=i;j++)
      p->card[p->n++]=deck[k++];
    p->card[p->n-1]|=SO_UP;
  }
  p=&s->t.p[SO_STOCK];
  while (k<52)
    p->card[p->n++]=deck[k++];
}

U0 SolKeep(CSol *s)
{//Before each move: remember the table.
  if (s->undo_n==SO_UNDO) {
    MemCpy(s->undo,s->undo+1,(SO_UNDO-1)*sizeof(CSolTable));
    s->undo_n--;
  }
  MemCpy(s->undo+s->undo_n,&s->t,sizeof(CSolTable));
  s->undo_n++;
  s->moves++;
  if (!s->start)
    s->start=tS;
}

U0 SolUndo(CSol *s)
{
  if (s->undo_n && !s->won) {
    s->undo_n--;
    MemCpy(&s->t,s->undo+s->undo_n,sizeof(CSolTable));
    s->moves++;
  }
}

U0 SolNext(CSol *s)
{//Turn one or three cards of the stock over, or put the waste back.
  CSolPile *a=&s->t.p[SO_STOCK],*b=&s->t.p[SO_WASTE];
  I64 n=1;
  if (s->won || !a->n && !b->n)
    return;
  SolKeep(s);
  s->t.fan=0;
  if (a->n) {
    if (s->three)
      n=3;
    while (n-- && a->n) {
      b->card[b->n++]=a->card[--a->n]|SO_UP;
      s->t.fan++;
    }
  } else
    while (b->n)
      a->card[a->n++]=b->card[--b->n]&63;
}

Bool SolCanTake(CSol *s,I64 from,I64 at)
{//May card "at" of a pile, and those on it, be picked up?
  CSolPile *p=&s->t.p[from];
  if (s->won || from==SO_STOCK || !(0<=at<p->n) || !(p->card[at]&SO_UP))
    return FALSE;
  return from>=SO_ROW || at==p->n-1;	//In a row, face-up cards always follow each other
}

Bool SolCanPut(CSol *s,I64 from,I64 at,I64 to)
{
  CSolPile *p=&s->t.p[from],*q=&s->t.p[to];
  I64 c,d;
  if (from==to || !SolCanTake(s,from,at))
    return FALSE;
  c=p->card[at];
  if (q->n)
    d=q->card[q->n-1];
  if (to>=SO_ROW) {
    if (!q->n)
      return SolRank(c)==12;
    return d&SO_UP && SolRank(d)==SolRank(c)+1 && (SolSuit(c)^SolSuit(d))&1;
  }
  if (to==SO_HOME+SolSuit(c) && at==p->n-1)	//Each suit has its own place
    return SolRank(c)==q->n;
  return FALSE;
}

Bool SolPut(CSol *s,I64 from,I64 at,I64 to)
{//Move the card and those on it. The card below is turned over.
  CSolPile *p=&s->t.p[from],*q=&s->t.p[to];
  I64 i,n;
  if (!SolCanPut(s,from,at,to))
    return FALSE;
  SolKeep(s);
  n=p->n;
  for (i=at;i<n;i++)
    q->card[q->n++]=p->card[i];
  p->n=at;
  if (from==SO_WASTE && s->t.fan>1)
    s->t.fan--;
  if (from>=SO_ROW && p->n)
    p->card[p->n-1]|=SO_UP;
  n=0;
  for (i=SO_HOME;i<SO_ROW;i++)
    n+=s->t.p[i].n;
  if (n==52)
    s->won=TRUE;
  return TRUE;
}

Bool SolAway(CSol *s,I64 from)
{//Put the top card of a pile away, if it can go.
  I64 i;
  for (i=SO_HOME;i<SO_ROW;i++)
    if (SolPut(s,from,s->t.p[from].n-1,i))
      return TRUE;
  return FALSE;
}

U0 SolAllAway(CSol *s)
{
  I64 i;
  Bool more=TRUE;
  while (more) {
    more=FALSE;
    for (i=SO_WASTE;i<SO_PILES;i++)
      if ((i==SO_WASTE || i>=SO_ROW) && SolAway(s,i))
	more=TRUE;
  }
}

//************************************ Pictures
//10 by 10 dots
U8 *so_suit[4]={
  "....xx...."
  "...xxxx..."
  "..xxxxxx.."
  ".xxxxxxxx."
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  ".xx.xx.xx."
  "....xx...."
  "...xxxx...",
  ".xxx..xxx."
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  ".xxxxxxxx."
  "..xxxxxx.."
  "...xxxx..."
  "....xx...."
  "..........",
  "...xxxx..."
  "...xxxx..."
  "...xxxx..."
  ".xx.xx.xx."
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  ".xx.xx.xx."
  "....xx...."
  "....xx...."
  "...xxxx...",
  "....xx...."
  "...xxxx..."
  "..xxxxxx.."
  ".xxxxxxxx."
  "xxxxxxxxxx"
  "xxxxxxxxxx"
  ".xxxxxxxx."
  "..xxxxxx.."
  "...xxxx..."
  "....xx...."};
//The calico of the card backs and court cards, 16 by 14. k ink, w white, o orange, p pink
U8 *so_cat=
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
//What king, queen and jack wear, 16 by 5. y gold, r red, b blue
U8 *so_hat[3]={
  "................"
  "......bbbbb....."
  "....bbbbbbbbb..."
  "...bbbbbbbbbbbb."
  "................",
  "................"
  "..rrr..rrr......"
  "..rrrrrrrr......"
  "..rrr..rrr......"
  "................",
  "...y...yy...y..."
  "...yy.yyyy.yy..."
  "...yyyyyyyyyy..."
  "...yryybbyyry..."
  "...yyyyyyyyyy..."};
U8 *so_rank[13]={"A","2","3","4","5","6","7","8","9","10","J","Q","K"};

U0 SolBox(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 ch,Bool plain)
{//plain: into a picture in memory, 16 colors
  I64 c=BLACK;
  U32 rgb=0x2B2B2E;
  switch (ch) {
    case 'w': c=WHITE; rgb=0xFFFFFF; break;
    case 'o': c=BROWN; rgb=0xE58A3C; break;
    case 'p': c=LTRED; rgb=0xE88A8A; break;
    case 'r': c=RED; rgb=0xC8281E; break;
    case 'y': c=YELLOW; rgb=0xF0C030; break;
    case 'b': c=BLUE; rgb=0x2F5FC0; break;
    case 'g': c=GREEN; rgb=0x1F7A46; break;
    case 'd': c=DKGRAY; rgb=0x176038; break;
    case 'c': c=LTGRAY; rgb=0xFFF6E7; break;
  }
  if (!plain && Gr32On)
    Gr32Rect(dc,x,y,w,h,rgb);
  else {
    dc->color=c;
    GrRect(dc,x,y,w,h);
  }
}

U0 SolDots(CDC *dc,I64 x,I64 y,U8 *art,I64 w,I64 h,I64 size,I64 ink,Bool plain)
{//W by h dots of the picture on size pixels wide. ink: for the x dots
  I64 i,j,n,c,x0,y0;
  for (j=0;j<h;j++) {
    y0=j*size/w;
    for (i=0;i<w;i+=n) {
      n=1;
      while (i+n<w && art[j*w+i+n]==art[j*w+i])
	n++;
      c=art[j*w+i];
      if (c=='x')
	c=ink;
      x0=i*size/w;
      if (c!='.')
	SolBox(dc,x+x0,y+y0,(i+n)*size/w-x0,(j+1)*size/w-y0,c,plain);
    }
  }
}

U0 SolCard(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 c,Bool plain=FALSE)
{
  I64 r=SolRank(c),suit=SolSuit(c),ink='k',col=BLACK,size,n;
  if (suit&1) {
    ink='r';
    col=RED;
  }
  SolBox(dc,x+2,y,w-4,h,'k',plain);
  SolBox(dc,x,y+2,w,h-4,'k',plain);
  SolBox(dc,x+1,y+1,w-2,h-2,'k',plain);
  if (!(c&SO_UP)) {			//The back
    SolBox(dc,x+2,y+1,w-4,h-2,'c',plain);
    SolBox(dc,x+1,y+2,w-2,h-4,'c',plain);
    SolBox(dc,x+4,y+4,w-8,h-8,'o',plain);
    SolBox(dc,x+6,y+6,w-12,h-12,'c',plain);
    size=w*5/8;
    SolDots(dc,x+(w-size)/2,y+(h-size*14/16)/2,so_cat,16,14,size,'k',plain);
    return;
  }
  SolBox(dc,x+2,y+1,w-4,h-2,'w',plain);
  SolBox(dc,x+1,y+2,w-2,h-4,'w',plain);
  if (plain) {
    dc->color=col;
    GrPrint(dc,x+5,y+5,"%s",so_rank[r]);
  } else
    GrSmooth(dc,x+5,y+2,so_rank[r],col);
  n=10;
  if (w>=80)
    n=15;
  SolDots(dc,x+w-n-5,y+5,so_suit[suit],10,10,n,ink,plain);
  if (r>=10) {				//Jack, queen and king are cats
    size=w*5/8;
    n=y+h-size*14/16-size*2/16-4;
    SolDots(dc,x+(w-size)/2,n,so_cat,16,14,size,'k',plain);
    SolDots(dc,x+(w-size)/2,n-size*3/16,so_hat[r-10],16,5,size,'k',plain);
  } else {
    size=w/2;
    SolDots(dc,x+(w-size)/2,y+(h+16-size)/2,so_suit[suit],10,10,size,ink,plain);
  }
}

//************************************ Where everything is
class CSolPlace
{
  I64	w,h,gap,x0,y0,row_y,bottom;
};

U0 SolPlaces(CTask *task,CSolPlace *g)
{//The cards grow with the window.
  g->w=ClampI64(MinI64(task->pix_width/7*7/8,(task->pix_height-SO_FOOT)/5),36,120);
  g->h=g->w*11/8;
  g->gap=MaxI64(4,MinI64(24,(task->pix_width-7*g->w)/8));
  g->x0=(task->pix_width-7*g->w-6*g->gap)/2;
  g->y0=8;
  g->row_y=g->y0+g->h+12;
  g->bottom=task->pix_height-SO_FOOT-4;
}

U0 SolSpot(CSol *s,CSolPlace *g,I64 pile,I64 i,I64 *_x,I64 *_y)
{//Where card i of a pile is, or where the pile starts.
  CSolPile *p=&s->t.p[pile];
  I64 k,col=0,x=0,y=g->y0,up,down,ups=0,len,room;
  if (pile==SO_WASTE) {
    col=1;
    k=MinI64(s->t.fan,p->n);
    if (k>1 && i>p->n-k)
      x=(i-(p->n-k))*16;
  } else if (SO_HOME<=pile<SO_ROW)
    col=pile-SO_HOME+3;
  else if (pile>=SO_ROW) {
    col=pile-SO_ROW;
    y=g->row_y;
    for (k=0;k<p->n;k++)
      if (p->card[k]&SO_UP)
	ups++;
    up=20;
    if (g->h>120)
      up=26;
    down=8;
    len=(p->n-ups)*down+MaxI64(0,ups-1)*up;
    room=g->bottom-g->row_y-g->h;
    if (len>room && len>0) {		//A long row moves together
      down=MaxI64(3,down*room/len);
      up=MaxI64(6,(room-(p->n-ups)*down)/MaxI64(1,ups-1));
    }
    for (k=0;k<i;k++)
      if (p->card[k]&SO_UP)
	y+=up;
      else
	y+=down;
  }
  *_x=g->x0+col*(g->w+g->gap)+x;
  *_y=y;
}

I64 SolAt(CSol *s,CSolPlace *g,I64 x,I64 y,I64 *_i)
{//Which pile and card is at a place? -1: none. *_i is -1 for an empty pile.
  I64 pile,i,cx,cy;
  for (pile=0;pile<SO_PILES;pile++) {
    for (i=s->t.p[pile].n-1;i>=0;i--) {
      SolSpot(s,g,pile,i,&cx,&cy);
      if (cx<=x<cx+g->w && cy<=y<cy+g->h) {
	*_i=i;
	return pile;
      }
      if (pile<SO_ROW)
	break;				//Only the top card
    }
    if (!s->t.p[pile].n) {
      SolSpot(s,g,pile,0,&cx,&cy);
      if (cx<=x<cx+g->w && cy<=y<cy+g->h) {
	*_i=-1;
	return pile;
      }
    }
  }
  return -1;
}

I64 SolDrop(CSol *s,CSolPlace *g,I64 x,I64 y)
{//The best pile for the dragged card with its corner at x,y. -1: none.
  I64 pile,cx,cy,over,w,h,i,best=-1,most=0;
  for (pile=SO_HOME;pile<SO_PILES;pile++)
    if (SolCanPut(s,s->from,s->at,pile)) {
      SolSpot(s,g,pile,MaxI64(0,s->t.p[pile].n-1),&cx,&cy);
      if (pile<SO_ROW)			//Dropped on another suit's place: it is meant for its own
	for (i=0;i<4;i++) {
	  SolSpot(s,g,SO_HOME+i,0,&over,&cy);
	  if (AbsI64(x-over)<AbsI64(x-cx))
	    cx=over;
	}
      w=g->w-AbsI64(x-cx);
      h=g->h-AbsI64(y-cy);
      if (pile>=SO_ROW && y>cy)		//Anywhere below a row counts too
	h=g->h;
      if (w>0 && h>0) {
	over=w*h;
	if (over>most) {
	  most=over;
	  best=pile;
	}
      }
    }
  return best;
}

U8 *so_button[4]={"New","Undo","One card","Three cards"};
I64 so_button_x[4]={6,60,122,206};
I64 so_button_w[4]={50,58,80,100};

U0 SolDraw(CTask *task,CDC *dc)
{
  CSol *s=task->user_data;
  CSolPlace g;
  CSolPile *p;
  I64 pile,i,x,y,pw=task->pix_width,ph=task->pix_height,from,at,n,secs;
  U8 st[64];
  if (!s)
    return;
  SolPlaces(task,&g);
  SolBox(dc,0,0,pw,ph-SO_FOOT,'g',FALSE);
  if (s->trail)
    GrBlot(dc,0,0,s->trail);
  else {
    from=s->from;
    at=s->at;
    if (!ms.lb)
      from=-1;
    for (pile=0;pile<SO_PILES;pile++) {
      p=&s->t.p[pile];
      n=p->n;
      if (pile==from)
	n=at;
      i=0;
      if (pile<SO_ROW)			//Only what can be seen
	i=MaxI64(0,n-4);
      if (!n) {
	SolSpot(s,&g,pile,0,&x,&y);
	SolBox(dc,x,y,g.w,g.h,'d',FALSE);
	SolBox(dc,x+2,y+2,g.w-4,g.h-4,'g',FALSE);
	if (SO_HOME<=pile<SO_ROW)
	  SolDots(dc,x+g.w/4,y+(g.h-g.w/2)/2,so_suit[pile-SO_HOME],10,10,g.w/2,'d',FALSE);
      }
      for (;i<n;i++) {
	SolSpot(s,&g,pile,i,&x,&y);
	SolCard(dc,x,y,g.w,g.h,p->card[i]);
      }
    }
    if (from>=0) {
      p=&s->t.p[from];
      SolSpot(s,&g,from,at,&x,&y);
      x=ms.pos.x-task->pix_left-s->grab_x-x;
      y=ms.pos.y-task->pix_top-s->grab_y-y;
      for (i=at;i<p->n;i++) {
	SolSpot(s,&g,from,i,&n,&secs);
	SolCard(dc,x+n,y+secs,g.w,g.h,p->card[i]);
      }
    }
  }
  WFBox(dc,0,ph-SO_FOOT,pw,SO_FOOT,TH_BUTTON);
  for (i=0;i<4;i++) {
    WFBevel(dc,so_button_x[i],ph-27,so_button_w[i],22,i==2+s->three);
    WFPrint(dc,so_button_x[i]+(so_button_w[i]-GrSmoothLen(so_button[i],FALSE))/2,ph-24,so_button[i],
	  so_button_w[i]);
  }
  secs=s->secs;
  if (s->start && !s->won)
    secs=tS-s->start;
  StrPrint(st,"%d moves   %d:%02d",s->moves,secs/60,secs%60);
  if (s->won)
    StrPrint(st,"You won! %d:%02d   Won so far: %d",secs/60,secs%60,s->wins);
  WFPrint(dc,316,ph-24,st,MaxI64(0,pw-320),TH_GRAY_TEXT);
}

//************************************ Playing
Bool SolDance(CSol *s)
{//The cards jump off the piles, kings first, and leave a trail. TRUE: a key or click ended it.
  CSolPlace g;
  CDC *dc;
  I64 rank,k,c,x,y,a1,a2,w,h,steps=0;
  F64 fx,fy,vx,vy;
  Bool stop=FALSE;
  SolPlaces(Fs,&g);
  w=Fs->pix_width;
  h=Fs->pix_height-SO_FOOT;
  dc=DCNew(w,h);
  dc->color=GREEN;
  GrRect(dc,0,0,w,h);
  for (k=0;k<4;k++) {
    SolSpot(s,&g,SO_HOME+k,0,&x,&y);
    SolCard(dc,x,y,g.w,g.h,s->t.p[SO_HOME+k].card[12],TRUE);
  }
  s->trail=dc;
  for (rank=12;rank>=0 && !stop;rank--)
    for (k=0;k<4 && !stop;k++) {
      c=s->t.p[SO_HOME+k].card[rank];
      SolSpot(s,&g,SO_HOME+k,0,&x,&y);
      if (rank)				//The next one is under it
	SolCard(dc,x,y,g.w,g.h,s->t.p[SO_HOME+k].card[rank-1],TRUE);
      fx=x;
      fy=y;
      vx=2+RandU32%5;
      if (RandU32&1)
	vx=-vx;
      vy=-(RandU32%6);
      while (-g.w<fx<w && !stop) {
	fx+=vx;
	vy+=0.6;
	fy+=vy;
	if (fy>h-g.h) {
	  fy=h-g.h;
	  vy=-vy*0.8;
	}
	SolCard(dc,ToI64(fx),ToI64(fy),g.w,g.h,c,TRUE);
	if (!(++steps&1))
	  Sleep(12);
	if (ScanMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_D_DOWN))
	  stop=TRUE;
      }
    }
  s->trail=NULL;
  DCDel(dc);
  return stop;
}

U0 SolNew(CSol *s,I64 three)
{
  SolDeal(s,three);
  s->wins=SetNum("sol_wins",0,0);
}

public U0 Solitaire()
{
  CSol *s=CAlloc(sizeof(CSol));
  CSolPlace g;
  I64 a1,a2,msg,i,pile,x,y,to;
  Bool quit=FALSE;
  s->undo=CAlloc(SO_UNDO*sizeof(CSolTable));
  SettingsPush;
  AutoComplete;
  WinBorder(ON);
  WinTallNew;
  WinTitle("Solitaire");
  DocCursor;
  DocClear;
  DocScroll;
  WinSize(5,73,3,51);
  SolNew(s,SetNum("sol_three",0,0,1));
  Fs->user_data=s;
  Fs->draw_it=&SolDraw;
  try {
    while (!quit) {
      msg=GetMsg(&a1,&a2,1<<MSG_KEY_DOWN|1<<MSG_MS_L_DOWN|1<<MSG_MS_L_D_DOWN|
	    1<<MSG_MS_L_UP|1<<MSG_MS_L_D_UP|1<<MSG_MS_R_DOWN|1<<MSG_MS_R_D_DOWN);
      SolPlaces(Fs,&g);
      switch (msg) {
	case MSG_MS_L_DOWN:
	case MSG_MS_L_D_DOWN:
	  s->from=-1;
	  y=a2-Fs->pix_height+27;
	  if (y>=0) {
	    if (y<22)
	      for (i=0;i<4;i++)
		if (0<=a1-so_button_x[i]<so_button_w[i]) {
		  if (i==1)
		    SolUndo(s);
		  else {
		    if (i>1)
		      SetNumPut("sol_three",i-2);
		    SolNew(s,SetNum("sol_three",0,0,1));
		  }
		  break;
		}
	    break;
	  }
	  pile=SolAt(s,&g,a1,a2,&i);
	  if (pile==SO_STOCK)
	    SolNext(s);
	  else if (pile>=0 && i>=0) {
	    if (msg==MSG_MS_L_D_DOWN && i==s->t.p[pile].n-1 && SolAway(s,pile))
	      break;
	    if (SolCanTake(s,pile,i)) {
	      SolSpot(s,&g,pile,i,&x,&y);
	      s->at=i;
	      s->grab_x=a1-x;
	      s->grab_y=a2-y;
	      s->from=pile;
	    }
	  }
	  break;
	case MSG_MS_L_UP:
	case MSG_MS_L_D_UP:
	  if (s->from>=0) {
	    to=SolDrop(s,&g,a1-s->grab_x,a2-s->grab_y);
	    if (to>=0)
	      SolPut(s,s->from,s->at,to);
	    s->from=-1;
	  }
	  break;
	case MSG_MS_R_DOWN:
	case MSG_MS_R_D_DOWN:
	  s->from=-1;
	  SolAllAway(s);
	  break;
	case MSG_KEY_DOWN:
	  s->from=-1;
	  switch (a1) {
	    case CH_ESC:
	    case CH_SHIFT_ESC:
	      quit=TRUE;
	      break;
	    case 'n':
	    case 'N':
	      SolNew(s,s->three);
	      break;
	    case 'u':
	    case 'U':
	    case CH_CTRLZ:
	    case CH_BACKSPACE:
	      SolUndo(s);
	      break;
	    case ' ':
	      SolNext(s);
	      break;
	    case 'a':
	    case 'A':
	      SolAllAway(s);
	      break;
	  }
	  break;
      }
      if (s->won && s->start) {		//Once: start is cleared
	s->secs=tS-s->start;
	s->start=0;
	s->wins++;
	SetNumPut("sol_wins",s->wins);
	SolDance(s);
	FlushMsgs;
      }
    }
  } catch
    Fs->catch_except=TRUE;		//CTRL-ALT-C also closes it
  Fs->draw_it=NULL;
  Fs->user_data=0;
  if (s->trail)
    DCDel(s->trail);
  Free(s->undo);
  Free(s);
  SettingsPop;
}

#help_index "Network;Network/SSH"
//SshTerm.HC - a text screen as Linux programs expect it (VT100, xterm), for the SSH client.
//
//WHAT COMES IN IS HOSTILE until proven otherwise. The other computer sends letters and commands
//(escape sequences) that move the cursor, choose colours, clear parts and so on. Here:
// - every number is cut to 0..VT_NUM_MAX when it is read, and to the screen when it is used;
// - every cell is written by VtPut or VtFill, and both check their place;
// - titles, clipboard, printing, files and all other long strings are read past and forgotten;
// - an answer (where is the cursor? what are you?) holds only numbers of our own;
// - nothing goes through DolDoc: the picture is drawn dot by dot, so a dollar sign is a letter.
//
//The screen is 16 colours. Colours of 256 and 16 million become the nearest of them.
//A CELL: bits 0-11 the picture (0-255 our font, then VTG_*), 12-15 letter, 16-19 background,
//20 underlined, 21 right half of a wide letter.

#define VT_COLS_MAX	240
#define VT_ROWS_MAX	140
#define VT_BACK		1000		//Lines kept that scrolled off the top
#define VT_NUM_MAX	9999
#define VT_PARS		32
#define VT_OUT		256		//Room for answers at first
#define VT_OUT_MAX	0x400000	//Never more. SshcRoom stops the other side long before

#define VTG_OWN		0x100		//vt_own[]
#define VTG_BRAILLE	0x200		//+ 8 bits, one per dot
#define VTG_LOWER	0x300		//+ 1-7: filled from below, in eighths
#define VTG_LEFT	0x308		//+ 1-7: filled from the left
#define VTG_QUARTER	0x310		//+ 1 top left, 2 top right, 4 bottom left, 8 bottom right

#define VTC_UNDER	0x100000
#define VTC_WIDE2	0x200000

#define VTS_TEXT	0		//States of the reader
#define VTS_ESC		1
#define VTS_ESC_MORE	2		//ESC ( and so on: one letter follows
#define VTS_CSI		3
#define VTS_CSI_BAD	4		//Read past it
#define VTS_STRING	5

class CVtPen
{//What ESC 7 remembers
  I64	x,y,fg,bg;		//Colours: -1 is the standard one
  Bool	bold,dim,inv,under,origin,line[2];
  I64	set;			//Which of the two letter sets
  Bool	wrap;			//Only in what is kept: CVt.wrap
};

class CVt
{
  I64	cols,rows,top,bot;	//top..bot: the part that scrolls
  CVtPen pen,kept[2];
  I64	attr;			//The pen's colours as bits of a cell
  Bool	wrap,			//The last column is filled: the next letter goes to a new line
	no_wrap,insert,hidden,app_keys,paste,lf_cr,tall,dirty,all,focus;
  I64	alt;			//1: the second screen, without history
  I64	first_y;		//The cursor's row when the first screen was left
  U32	*scr[2],*back,*shown;
  I64	back_at,back_n,view;	//view: how many lines we look back
  U8	tabs[VT_COLS_MAX];

  I64	state,pars,par[VT_PARS],colon,mark,more;	//The command being read
  I64	u_left,u_val,u_min,last;
  U8	*out;			//Answers to send: from out_at to out_n
  I64	out_at,out_n,out_max;
  CDC	*dc;
};

U16 vt_437[128]={	//Our font's letters 128-255 in Unicode
  0xC7,0xFC,0xE9,0xE2,0xE4,0xE0,0xE5,0xE7,0xEA,0xEB,0xE8,0xEF,0xEE,0xEC,0xC4,0xC5,
  0xC9,0xE6,0xC6,0xF4,0xF6,0xF2,0xFB,0xF9,0xFF,0xD6,0xDC,0xA2,0xA3,0xA5,0x20A7,0x192,
  0xE1,0xED,0xF3,0xFA,0xF1,0xD1,0xAA,0xBA,0xBF,0x2310,0xAC,0xBD,0xBC,0xA1,0xAB,0xBB,
  0x2591,0x2592,0x2593,0x2502,0x2524,0x2561,0x2562,0x2556,
  0x2555,0x2563,0x2551,0x2557,0x255D,0x255C,0x255B,0x2510,
  0x2514,0x2534,0x252C,0x251C,0x2500,0x253C,0x255E,0x255F,
  0x255A,0x2554,0x2569,0x2566,0x2560,0x2550,0x256C,0x2567,
  0x2568,0x2564,0x2565,0x2559,0x2558,0x2552,0x2553,0x256B,
  0x256A,0x2518,0x250C,0x2588,0x2584,0x258C,0x2590,0x2580,
  0x3B1,0xDF,0x393,0x3C0,0x3A3,0x3C3,0xB5,0x3C4,0x3A6,0x398,0x3A9,0x3B4,0x221E,0x3C6,0x3B5,0x2229,
  0x2261,0xB1,0x2265,0x2264,0x2320,0x2321,0xF7,0x2248,0xB0,0x2219,0xB7,0x221A,0x207F,0xB2,0x25A0,0xA0};

//Letters that the font doesn't have, without their accents: U+00C0 to U+00FF
U8 *vt_plain="AAAAAAACEEEEIIIIDNOOOOOxOUUUUYTsaaaaaaaceeeeiiiidnooooo/ouuuuyty";

//Pictures of our own, 8x8, one byte a row, left dot in bit 0
#define VTG_OWN_N	16
U64 vt_own[VTG_OWN_N]={
  0x0049490000000000,	//0  ...
  0x00003C7E7E7E3C00,	//1  a filled circle
  0x00003C4242423C00,	//2  an empty circle
  0x0000060E1C386040,	//3  (not used)
  0x00000C1830180C00,	//4  > as a prompt
  0x000008047F040800,	//5  arrow left
  0x001010107C381000,	//6  arrow up
  0x000010207F201000,	//7  arrow right
  0x0010387C10101000,	//8  arrow down
  0x00007E3C3C181800,	//9  triangle up
  0x000018183C3C7E00,	//10 triangle down
  0x0002061E3E1E0602,	//11 triangle right
  0x004060787C786040,	//12 triangle left
  0x00060F1B30604000,	//13 tick
  0x0042241818244200,	//14 cross
  0x00082A1C7F1C2A08};	//15 star
U16 vt_own_of[36]={	//Unicode, picture
  0x2026,0,0x25CF,1,0x2B24,1,0x23FA,1,0x25CB,2,0x25EF,2,0x276F,4,0x203A,4,0x2190,5,0x2191,6,0x2192,7,
  0x2193,8,0x25B2,9,0x25BC,10,0x25B6,11,0x25C0,12,0x2713,13,0x2714,13};

I64 vt_rgb[16]={	//Our 16 colours
  0x000000,0x0000AA,0x00AA00,0x00AAAA,0xAA0000,0xAA00AA,0xAA5500,0xAAAAAA,
  0x555555,0x5555FF,0x55FF55,0x55FFFF,0xFF5555,0xFF55FF,0xFFFF55,0xFFFFFF};

//================================ Letters

I64 VtLine(I64 u)
{//Lines and corners, U+2500 to U+257F, that the font has only in another form
  I64 i=u-0x2500;
  U8 *odd="/\\X";
  if (i<4) {
    if (i<2) return 196;
    return 179;
  }
  if (i<12) {
    if ((i>>1)&1) return 179;	//Dashed: two across, two upright, and again
    return 196;
  }
  if (i<16) return 218;
  if (i<20) return 191;
  if (i<24) return 192;
  if (i<28) return 217;
  if (i<36) return 195;
  if (i<44) return 180;
  if (i<52) return 194;
  if (i<60) return 193;
  if (i<76) return 197;
  if (i<78) return 196;
  if (i<80) return 179;
  switch (i) {
    case 0x6D: return 218;
    case 0x6E: return 191;
    case 0x6F: return 217;
    case 0x70: return 192;
  }
  if (0x71<=i<=0x73) return odd[i-0x71];
  if (i&1) return 179;
  return 196;
}

I64 VtGlyphOf(I64 u)
{//The picture for a letter of Unicode. '?' for what we don't have.
  I64 i;
  U8 *quarter="\x04\x08\x01\x0D\x09\x07\x0B\x02\x06\x0E";
  if (u<128) return u;
  for (i=0;i<128;i++)
    if (vt_437[i]==u) return i+128;
  for (i=0;i<36;i+=2)
    if (vt_own_of[i]==u) return VTG_OWN+vt_own_of[i+1];
  if (0xC0<=u<=0xFF) return vt_plain[u-0xC0];
  if (0x2500<=u<=0x257F) return VtLine(u);
  if (0x2581<=u<=0x2587) return VTG_LOWER+u-0x2580;
  if (0x2589<=u<=0x258F) return VTG_LEFT+0x2590-u;
  if (0x2596<=u<=0x259F) return VTG_QUARTER+quarter[u-0x2596];
  if (0x2800<=u<=0x28FF) return VTG_BRAILLE+u-0x2800;
  if (0x2720<=u<=0x274B) return VTG_OWN+15;	//Stars and flowers
  if (0x2010<=u<=0x2013 || u==0x2212 || u==0xAD || u==0xAF) return '-';
  if (u==0x2014 || u==0x2015) return 196;
  switch (u) {
    case 0x2018:
    case 0x2019:
    case 0x2032:
    case 0xB4:	 return '\'';
    case 0x201A:
    case 0xB8:	 return ',';
    case 0x201C:
    case 0x201D:
    case 0x201E:
    case 0x2033:
    case 0xA8:	 return '"';
    case 0x2039: return '<';
    case 0x2022: return 249;
    case 0x25BD: return 'v';	//htop's sign for the sorted column
    case 0x25B3: return '^';
    case 0x3B2:	 return 225;	//Greek beta: the sharp s looks like it
    case 0x20AC: return 'E';
    case 0xA9:	 return 'c';
    case 0xAE:	 return 'r';
    case 0xA6:	 return '|';
    case 0xB3:	 return '3';
    case 0xB9:	 return '1';
    case 0xB6:	 return 'P';
    case 0xA7:	 return 'S';
    case 0xD7:	 return 'x';
    case 0x23BF: return 192;	//Claude Code draws its answers with this one
    case 0x25AA:
    case 0x25FC:
    case 0x25FE: return 254;
    case 0x25B8:
    case 0x25BA:
    case 0x23F5: return VTG_OWN+11;
    case 0x25C2:
    case 0x25C4: return VTG_OWN+12;
    case 0x25B4: return VTG_OWN+9;
    case 0x25BE: return VTG_OWN+10;
    case 0x2717:
    case 0x2718: return VTG_OWN+14;
  }
  if (0x2000<=u<=0x200A || u==0x202F || u==0x3000) return CH_SPACE;
  return '?';
}

U32 vt_wide[60]={	//From, to: letters two cells wide
  0x1100,0x115F,0x231A,0x231B,0x23E9,0x23EC,0x23F0,0x23F0,0x23F3,0x23F3,0x25FD,0x25FE,
  0x2614,0x2615,0x2648,0x2653,0x267F,0x267F,0x2693,0x2693,0x26A1,0x26A1,0x26AA,0x26AB,
  0x26BD,0x26BE,0x26C4,0x26C5,0x26CE,0x26CE,0x26D4,0x26D4,0x26EA,0x26EA,0x26F2,0x26F5,
  0x26FA,0x26FD,0x2705,0x2705,0x270A,0x270B,0x2728,0x2728,0x274C,0x274C,0x2753,0x2757,
  0x2795,0x2797,0x2B1B,0x2B1C,0x2E80,0x303E,0x3041,0xA4CF,0xAC00,0xD7A3,0xF900,0xFAFF};

I64 VtWidth(I64 u)
{//0, 1 or 2 cells. The other computer counts the same way, or its lines would shift.
  I64 i;
  if (u<0x300) return 1;
  if (u<=0x36F || 0x200B<=u<=0x200F || 0x20D0<=u<=0x20FF || 0xFE00<=u<=0xFE0F || u==0x2060 ||
	u==0xFEFF || 0xE0100<=u<=0xE01EF) return 0;
  for (i=0;i<60;i+=2)
    if (vt_wide[i]<=u<=vt_wide[i+1]) return 2;
  if (0xFE30<=u<=0xFE6F || 0xFF00<=u<=0xFF60 || 0xFFE0<=u<=0xFFE6 || 0x1F300<=u<=0x1F64F ||
	0x1F680<=u<=0x1F6FF || 0x1F900<=u<=0x1F9FF || 0x20000<=u<=0x3FFFD) return 2;
  return 1;
}

Bool VtDot(I64 g,I64 x,I64 y)
{//One dot of a picture that is worked out. y 0-15.
  I64 bit;
  if (g>=VTG_QUARTER) return Bt(&g,(x>>2)+(y>>3)*2);
  if (g>=VTG_LEFT) return x<g-VTG_LEFT;
  if (g>=VTG_LOWER) return y>=16-(g-VTG_LOWER)*2;
  if ((x&3)==0 || (x&3)==3 || (y&3)==0 || (y&3)==3) return FALSE;	//Dots of 2x2
  bit=y>>2;
  if (x>>2) {
    if (bit==3) bit=7;
    else bit+=3;
  } else if (bit==3)
    bit=6;
  return Bt(&g,bit);
}

U0 VtGlyph(I64 g,Bool tall,U64 *a,U64 *b)
{//Its dots. Tall: a is the upper half, b the lower.
  I64 x,y;
  U64 k;
  U8 *s=&k;
  *a=*b=0;
  if (g<VTG_OWN) {
    if (tall) {
      *a=gr.tall_font[g*2];
      *b=gr.tall_font[g*2+1];
    } else
      *a=text.font[g];
  } else if (g<VTG_OWN+VTG_OWN_N) {
    k=vt_own[g-VTG_OWN];
    if (tall)
      for (y=0;y<4;y++) {
	a->u8[y*2]=a->u8[y*2+1]=s[y];
	b->u8[y*2]=b->u8[y*2+1]=s[y+4];
      }
    else
      *a=k;
  } else
    for (y=0;y<16;y++)
      for (x=0;x<8;x++)
	if (VtDot(g,x,y)) {
	  if (!tall) Bts(a,(y>>1)*8+x);
	  else if (y<8) Bts(a,y*8+x);
	  else Bts(b,(y-8)*8+x);
	}
}

//================================ Colours

I64 VtAnsi(I64 i)
{//The order of Linux (red is 1, blue is 4) to ours
  return (i&10)|((i&1)<<2)|((i&4)>>2);
}

I64 VtNear(I64 r,I64 g,I64 b)
{//The nearest of our 16 colours
  I64 i,d,best=0,least=I64_MAX,dr,dg,db;
  r=MinI64(r,255); g=MinI64(g,255); b=MinI64(b,255);
  for (i=0;i<16;i++) {
    dr=r-((vt_rgb[i]>>16)&255);
    dg=g-((vt_rgb[i]>>8)&255);
    db=b-(vt_rgb[i]&255);
    d=(dr*dr)+(dg*dg)+(db*db);
    if (d<least) {
      least=d;
      best=i;
    }
  }
  return best;
}

I64 VtLevel(I64 n)
{
  if (!n) return 0;
  return 55+(n*40);
}

I64 Vt256(I64 i)
{
  if (i<16) return VtAnsi(i);
  if (i>255) return 7;
  if (i>=232) {
    i=8+((i-232)*10);
    return VtNear(i,i,i);
  }
  i-=16;
  return VtNear(VtLevel(i/36),VtLevel((i/6)%6),VtLevel(i%6));
}

U0 VtAttr(CVt *v)
{//The pen changed
  CVtPen *p=&v->pen;
  I64 fg=p->fg,bg=p->bg,t;
  if (fg<0) fg=LTGRAY;
  if (bg<0) bg=BLACK;
  if (p->bold && fg<8) fg+=8;
  if (p->dim) {
    if (fg==LTGRAY) fg=DKGRAY;
    else if (fg>8) fg-=8;
  }
  if (p->inv) {
    t=fg;
    fg=bg;
    bg=t;
  }
  if (fg==bg) {			//Two colours became the same one of ours: keep it readable
    if (bg==LTGRAY || bg>8) fg=BLACK;
    else fg=LTGRAY;
  }
  v->attr=(fg<<12)|(bg<<16);
  if (p->under) v->attr|=VTC_UNDER;
}

U0 VtPenNew(CVtPen *p)
{
  MemSet(p,0,sizeof(CVtPen));
  p->fg=p->bg=-1;
}

//================================ The cells

U0 VtPut(CVt *v,I64 x,I64 y,I64 cell)
{
  if (0<=x<v->cols && 0<=y<v->rows)
    v->scr[v->alt][(y*v->cols)+x]=cell;
  v->dirty=TRUE;
}

I64 VtGet(CVt *v,I64 x,I64 y)
{
  if (0<=x<v->cols && 0<=y<v->rows)
    return v->scr[v->alt][(y*v->cols)+x];
  return CH_SPACE;
}

U0 VtFill(CVt *v,I64 y,I64 x0,I64 x1)
{//Empty cells x0 up to, not including, x1, in the pen's background
  I64 x,cell=CH_SPACE|(LTGRAY<<12)|(v->attr&0xF0000);
  if ((v->attr&0xF0000)==(LTGRAY<<16)) cell=CH_SPACE|(v->attr&0xF0000);
  for (x=MaxI64(x0,0);x<MinI64(x1,v->cols);x++)
    VtPut(v,x,y,cell);
}

U0 VtRowCopy(CVt *v,I64 to,I64 from)
{
  if (0<=to<v->rows && 0<=from<v->rows)
    MemCpy(v->scr[v->alt]+to*v->cols,v->scr[v->alt]+from*v->cols,v->cols*sizeof(U32));
}

U0 VtKeep(CVt *v,I64 y)
{//A line leaves the top of the first screen: into the history
  U32 *d=v->back+v->back_at*VT_COLS_MAX;
  I64 x;
  for (x=0;x<VT_COLS_MAX;x++)
    d[x]=CH_SPACE|(LTGRAY<<12);
  MemCpy(d,v->scr[0]+y*v->cols,v->cols*sizeof(U32));
  v->back_at=(v->back_at+1)%VT_BACK;
  if (v->back_n<VT_BACK) v->back_n++;
  if (v->view) v->view=MinI64(v->view+1,v->back_n);	//Stay with what is being read
}

U0 VtUp(CVt *v,I64 top,I64 bot,I64 n)
{//Lines top to bot move up by n
  I64 y;
  if (top<0 || bot>=v->rows || top>bot) return;
  n=ClampI64(n,0,bot-top+1);
  if (!top && !v->alt)
    for (y=0;y<n;y++)
      VtKeep(v,y);
  for (y=top;y+n<=bot;y++)
    VtRowCopy(v,y,y+n);
  for (y=bot-n+1;y<=bot;y++)
    VtFill(v,y,0,v->cols);
}

U0 VtDown(CVt *v,I64 top,I64 bot,I64 n)
{
  I64 y;
  if (top<0 || bot>=v->rows || top>bot) return;
  n=ClampI64(n,0,bot-top+1);
  for (y=bot;y-n>=top;y--)
    VtRowCopy(v,y,y-n);
  for (y=top;y<top+n;y++)
    VtFill(v,y,0,v->cols);
}

U0 VtGo(CVt *v,I64 x,I64 y)
{//Inside the screen, whatever was asked
  v->pen.x=ClampI64(x,0,v->cols-1);
  v->pen.y=ClampI64(y,0,v->rows-1);
  v->wrap=FALSE;
  v->dirty=TRUE;
}

U0 VtGoRow(CVt *v,I64 x,I64 y)
{//A row that counts from the top of the scrolling part, if the program asked for that
  if (v->pen.origin)
    VtGo(v,x,ClampI64(y+v->top,v->top,v->bot));
  else
    VtGo(v,x,y);
}

U0 VtLF(CVt *v)
{
  if (v->pen.y==v->bot)
    VtUp(v,v->top,v->bot,1);
  else if (v->pen.y<v->rows-1)
    v->pen.y++;
  v->wrap=FALSE;
  v->dirty=TRUE;
}

U0 VtRLF(CVt *v)
{
  if (v->pen.y==v->top)
    VtDown(v,v->top,v->bot,1);
  else if (v->pen.y>0)
    v->pen.y--;
  v->wrap=FALSE;
  v->dirty=TRUE;
}

U0 VtInsert(CVt *v,I64 n)
{//Room for n cells at the cursor
  I64 x;
  n=ClampI64(n,0,v->cols-v->pen.x);
  for (x=v->cols-1;x-n>=v->pen.x;x--)
    VtPut(v,x,v->pen.y,VtGet(v,x-n,v->pen.y));
  VtFill(v,v->pen.y,v->pen.x,v->pen.x+n);
}

U0 VtDelete(CVt *v,I64 n)
{
  I64 x;
  n=ClampI64(n,0,v->cols-v->pen.x);
  for (x=v->pen.x;x+n<v->cols;x++)
    VtPut(v,x,v->pen.y,VtGet(v,x+n,v->pen.y));
  VtFill(v,v->pen.y,v->cols-n,v->cols);
}

U0 VtChar(CVt *v,I64 u)
{//One letter at the cursor
  I64 w=VtWidth(u),g;
  U8 *line="*\xB1    \xF8\xF1  \xD9\xBF\xDA\xC0\xC5\xC4\xC4\xC4__\xC3\xB4\xC1\xC2\xB3\xF3\xF2\xE3#\x9C\xFA";
  if (!w) return;		//An accent for the letter before: we have no picture for that
  if (v->pen.line[v->pen.set&1] && 0x60<=u<=0x7E)
    g=line[u-0x60];		//The VT100's own set of lines
  else
    g=VtGlyphOf(u);
  if (v->wrap && !v->no_wrap || w==2 && v->pen.x==v->cols-1 && !v->no_wrap) {
    v->pen.x=0;
    VtLF(v);
  }
  if (v->insert) VtInsert(v,w);
  VtPut(v,v->pen.x,v->pen.y,g|v->attr);
  if (w==2) VtPut(v,v->pen.x+1,v->pen.y,CH_SPACE|v->attr|VTC_WIDE2);
  v->wrap=v->pen.x+w>=v->cols;
  v->pen.x=MinI64(v->pen.x+w,v->cols-1);
  v->last=u;
}

//================================ Commands

I64 VtPar(CVt *v,I64 i,I64 dft)
{//A number of the command. Missing or 0: the usual one.
  if (i<=v->pars && v->par[i]) return v->par[i];
  return dft;
}

U0 VtSay(CVt *v,U8 *st)
{//An answer
  I64 n=StrLen(st),had=v->out_n-v->out_at;
  U8 *more;
  if (v->out_n+n>v->out_max) {
    if (had+n>VT_OUT_MAX) return;	//Nobody collects them
    v->out_max=MaxI64(VT_OUT,2*(had+n));
    more=MAlloc(v->out_max);
    if (had) MemCpy(more,v->out+v->out_at,had);
    Free(v->out);
    v->out=more;
    v->out_at=0;
    v->out_n=had;
  }
  MemCpy(v->out+v->out_n,st,n);
  v->out_n+=n;
}

U0 VtScreen(CVt *v,I64 alt,Bool clear)
{//The first screen or the second
  I64 y;
  if (alt && !v->alt) v->first_y=v->pen.y;
  v->alt=alt;
  v->view=0;
  if (clear)
    for (y=0;y<v->rows;y++)
      VtFill(v,y,0,v->cols);
  v->dirty=TRUE;
}

U0 VtSave(CVt *v)
{
  MemCpy(&v->kept[v->alt],&v->pen,sizeof(CVtPen));
  v->kept[v->alt].wrap=v->wrap;
}

U0 VtRestore(CVt *v)
{
  MemCpy(&v->pen,&v->kept[v->alt],sizeof(CVtPen));
  VtGo(v,v->pen.x,v->pen.y);	//The screen may be smaller now
  v->wrap=v->pen.wrap && v->pen.x==v->cols-1;
  VtAttr(v);
}

U0 VtReset(CVt *v)
{
  I64 i;
  VtPenNew(&v->pen);
  VtPenNew(&v->kept[0]);
  VtPenNew(&v->kept[1]);
  VtAttr(v);
  v->top=0;
  v->bot=v->rows-1;
  v->wrap=v->no_wrap=v->insert=v->hidden=v->app_keys=v->paste=v->lf_cr=FALSE;
  v->state=VTS_TEXT;
  v->u_left=v->last=0;
  for (i=0;i<VT_COLS_MAX;i++)
    v->tabs[i]=!(i&7);
  VtScreen(v,1,TRUE);
  VtScreen(v,0,TRUE);
}

U0 VtMode(CVt *v,Bool on)
{
  I64 i;
  for (i=0;i<=v->pars;i++)
    if (v->mark=='?')
      switch (v->par[i]) {
	case 1:	   v->app_keys=on; break;
	case 6:
	  v->pen.origin=on;
	  VtGoRow(v,0,0);
	  break;
	case 7:	   v->no_wrap=!on; break;
	case 25:
	  v->hidden=!on;
	  v->dirty=TRUE;
	  break;
	case 47:
	case 1047:
	  VtScreen(v,on,FALSE);
	  break;
	case 1048:
	  if (on) VtSave(v);
	  else VtRestore(v);
	  break;
	case 1049:
	  if (on) {
	    if (!v->alt) VtSave(v);
	    VtScreen(v,1,TRUE);
	  } else if (v->alt) {
	    VtScreen(v,0,FALSE);
	    VtRestore(v);
	  }
	  break;
	case 2004: v->paste=on; break;
      }
    else if (!v->mark) {
      if (v->par[i]==4) v->insert=on;
      else if (v->par[i]==20) v->lf_cr=on;
    }
}

U0 VtColor(CVt *v)
{//Colours and underlining: ESC [ ... m
  CVtPen *p=&v->pen;
  I64 i=0,j,a,m,c;
  while (i<=v->pars) {
    a=v->par[i];
    j=i+1;
    while (j<=v->pars && Bt(&v->colon,j))	//4:3 and 38:2::1:2:3 belong together
      j++;
    if (a==38 || a==48 || a==58) {
      c=-2;
      m=0;
      if (i<v->pars) m=v->par[i+1];
      if (j>i+1) {
	if (m==5 && j-i>=3) c=Vt256(v->par[j-1]);
	else if (m==2 && j-i>=5) c=VtNear(v->par[j-3],v->par[j-2],v->par[j-1]);
      } else if (m==5) {
	if (i+2<=v->pars) c=Vt256(v->par[i+2]);
	j=i+3;
      } else if (m==2) {
	if (i+4<=v->pars) c=VtNear(v->par[i+2],v->par[i+3],v->par[i+4]);
	j=i+5;
      } else
	j=v->pars+1;		//Unknown: the rest can't be understood either
      if (c>=0) {
	if (a==38) p->fg=c;
	else if (a==48) p->bg=c;
      }
    } else if (30<=a<=37) p->fg=VtAnsi(a-30);
    else if (40<=a<=47) p->bg=VtAnsi(a-40);
    else if (90<=a<=97) p->fg=VtAnsi(a-90+8);
    else if (100<=a<=107) p->bg=VtAnsi(a-100+8);
    else
      switch (a) {
	case 0:
	  p->fg=p->bg=-1;
	  p->bold=p->dim=p->inv=p->under=FALSE;
	  break;
	case 1:	 p->bold=TRUE; break;
	case 2:	 p->dim=TRUE; break;
	case 4:
	  p->under=TRUE;
	  if (j>i+1 && !v->par[i+1]) p->under=FALSE;	//4:0 is none
	  break;
	case 7:	 p->inv=TRUE; break;
	case 21: p->under=TRUE; break;
	case 22: p->bold=p->dim=FALSE; break;
	case 24: p->under=FALSE; break;
	case 27: p->inv=FALSE; break;
	case 39: p->fg=-1; break;
	case 49: p->bg=-1; break;
      }
    i=j;
  }
  VtAttr(v);
}

U0 VtErase(CVt *v,I64 what)
{//ESC [ J
  I64 y,from=0,to=v->rows;
  switch (what) {
    case 0:
      VtFill(v,v->pen.y,v->pen.x,v->cols);
      from=v->pen.y+1;
      break;
    case 1:
      VtFill(v,v->pen.y,0,v->pen.x+1);
      to=v->pen.y;
      break;
    case 2: break;
    case 3:
      v->back_n=v->back_at=v->view=0;
      v->dirty=TRUE;
      return;
    default:
      return;
  }
  for (y=from;y<to;y++)
    VtFill(v,y,0,v->cols);
}

U0 VtTab(CVt *v,I64 n)
{//n stops to the right, or left if n is below 0
  I64 x=v->pen.x,d=1;
  if (n<0) {
    d=-1;
    n=-n;
  }
  n=MinI64(n,VT_COLS_MAX);
  while (n-->0) {
    x+=d;
    while (0<x<v->cols-1 && !v->tabs[x])
      x+=d;
    x=ClampI64(x,0,v->cols-1);
  }
  VtGo(v,x,v->pen.y);
}

U0 VtCsi(CVt *v,I64 ch)
{//A whole command ESC [ numbers ch
  I64 n=VtPar(v,0,1),x=v->pen.x,y=v->pen.y,i,lo,hi;
  U8 st[64];
  if (v->more) {
    if (v->more=='!' && ch=='p') {	//Soft reset
      VtPenNew(&v->pen);
      v->pen.x=x;
      v->pen.y=y;
      VtAttr(v);
      v->top=0;
      v->bot=v->rows-1;
      v->no_wrap=v->insert=v->hidden=v->app_keys=FALSE;
      v->dirty=TRUE;
    } else if (v->more==0x24 && ch=='p' && v->mark=='?') {	//Do you have this mode?
      StrPrint(st,"\x1B[?%d;0%cy",v->par[0],0x24);
      VtSay(v,st);
    }
    return;
  }
  if (v->mark && ch!='h' && ch!='l' && ch!='c' && ch!='J' && ch!='K' && ch!='n')
    return;
  lo=0;				//Up and down stop at the scrolling part, when they start inside
  hi=v->rows-1;
  if (y>=v->top) lo=v->top;
  if (y<=v->bot) hi=v->bot;
  switch (ch) {
    case 'A': VtGo(v,x,MaxI64(y-n,lo)); break;
    case 'e':
    case 'B': VtGo(v,x,MinI64(y+n,hi)); break;
    case 'a':
    case 'C': VtGo(v,x+n,y); break;
    case 'D': VtGo(v,x-n,y); break;
    case 'E': VtGo(v,0,MinI64(y+n,hi)); break;
    case 'F': VtGo(v,0,MaxI64(y-n,lo)); break;
    case '`':
    case 'G': VtGo(v,n-1,y); break;
    case 'd': VtGoRow(v,x,n-1); break;
    case 'f':
    case 'H': VtGoRow(v,VtPar(v,1,1)-1,n-1); break;
    case 'I': VtTab(v,n); break;
    case 'Z': VtTab(v,-n); break;
    case 'J': VtErase(v,v->par[0]); break;
    case 'K':
      switch (v->par[0]) {
	case 0: VtFill(v,y,x,v->cols); break;
	case 1: VtFill(v,y,0,x+1); break;
	case 2: VtFill(v,y,0,v->cols); break;
      }
      break;
    case 'L':
      if (v->top<=y<=v->bot) {
	VtDown(v,y,v->bot,n);
	VtGo(v,0,y);
      }
      break;
    case 'M':
      if (v->top<=y<=v->bot) {
	n=MinI64(n,v->bot-y+1);
	for (i=y;i+n<=v->bot;i++)	//Not VtUp: these lines are gone, not history
	  VtRowCopy(v,i,i+n);
	for (i=v->bot-n+1;i<=v->bot;i++)
	  VtFill(v,i,0,v->cols);
	VtGo(v,0,y);
      }
      break;
    case 'P': VtDelete(v,n); break;
    case '@': VtInsert(v,n); break;
    case 'X': VtFill(v,y,x,x+n); break;
    case 'S': VtUp(v,v->top,v->bot,n); break;
    case 'T': VtDown(v,v->top,v->bot,n); break;
    case 'b':
      if (v->last>=CH_SPACE)
	for (i=MinI64(n,v->cols);i>0;i--)	//One line is plenty
	  VtChar(v,v->last);
      break;
    case 'g':
      if (v->par[0]==3) MemSet(v->tabs,0,VT_COLS_MAX);
      else if (!v->par[0]) v->tabs[x]=FALSE;
      break;
    case 'h': VtMode(v,TRUE); break;
    case 'l': VtMode(v,FALSE); break;
    case 'm': VtColor(v); break;
    case 'r':
      lo=n-1;
      hi=VtPar(v,1,v->rows)-1;
      hi=MinI64(hi,v->rows-1);
      if (0<=lo<hi) {
	v->top=lo;
	v->bot=hi;
	VtGoRow(v,0,0);
      }
      break;
    case 's': VtSave(v); break;
    case 'u': VtRestore(v); break;
    case 'n':
      if (!v->mark && v->par[0]==5) VtSay(v,"\x1B[0n");
      else if (!v->mark && v->par[0]==6) {
	if (v->pen.origin) y-=v->top;
	StrPrint(st,"\x1B[%d;%dR",y+1,x+1);
	VtSay(v,st);
      }
      break;
    case 'c':
      if (!v->par[0]) {
	if (!v->mark) VtSay(v,"\x1B[?6c");		//A VT102
	else if (v->mark=='>') VtSay(v,"\x1B[>0;0;0c");
      }
      break;
  }
}

U0 VtEsc(CVt *v,I64 ch)
{//ESC and one letter
  v->state=VTS_TEXT;
  switch (ch) {
    case '[':
      v->state=VTS_CSI;
      v->pars=v->colon=v->mark=v->more=0;
      MemSet(v->par,0,sizeof(I64)*VT_PARS);
      break;
    case ']':
    case 'P':
    case 'X':
    case '^':
    case '_': v->state=VTS_STRING; break;
    case '(':
    case ')':
    case '*':
    case '+':
    case '#':
    case '%':
    case CH_SPACE:
      v->more=ch;
      v->state=VTS_ESC_MORE;
      break;
    case '7': VtSave(v); break;
    case '8': VtRestore(v); break;
    case 'D': VtLF(v); break;
    case 'M': VtRLF(v); break;
    case 'E':
      v->pen.x=0;
      VtLF(v);
      break;
    case 'H': v->tabs[v->pen.x]=TRUE; break;
    case 'c': VtReset(v); break;
  }
}

U0 VtCtrl(CVt *v,I64 ch)
{
  switch (ch) {
    case 8:
      if (v->pen.x) VtGo(v,v->pen.x-1,v->pen.y);
      break;
    case 9: VtTab(v,1); break;
    case 10:
    case 11:
    case 12:
      if (v->lf_cr) v->pen.x=0;
      VtLF(v);
      break;
    case 13: VtGo(v,0,v->pen.y); break;
    case 14: v->pen.set=1; break;
    case 15: v->pen.set=0; break;
  }
}

U0 VtText(CVt *v,I64 ch)
{//A byte of text: UTF-8, checked strictly. What makes no sense shows as "?".
  if (ch<0x80) {
    if (v->u_left) {
      v->u_left=0;
      VtChar(v,'?');
    }
    if (ch!=0x7F) VtChar(v,ch);
  } else if (ch<0xC0) {
    if (!v->u_left)
      VtChar(v,'?');
    else {
      v->u_val=(v->u_val<<6)|(ch&0x3F);
      if (!--v->u_left) {
	if (v->u_val<v->u_min || v->u_val>0x10FFFF || 0xD800<=v->u_val<=0xDFFF)
	  VtChar(v,'?');
	else if (v->u_val>=0xA0)
	  VtChar(v,v->u_val);
      }
    }
  } else {
    if (v->u_left) VtChar(v,'?');
    v->u_left=0;
    if (0xC2<=ch<=0xDF) {
      v->u_left=1;
      v->u_val=ch&0x1F;
      v->u_min=0x80;
    } else if (0xE0<=ch<=0xEF) {
      v->u_left=2;
      v->u_val=ch&0x0F;
      v->u_min=0x800;
    } else if (0xF0<=ch<=0xF4) {
      v->u_left=3;
      v->u_val=ch&7;
      v->u_min=0x10000;
    } else
      VtChar(v,'?');
  }
}

U0 VtByte(CVt *v,I64 ch)
{
  if (ch==CH_ESC) {
    v->state=VTS_ESC;
    v->u_left=0;
    return;
  }
  if (ch==0x18 || ch==0x1A) {		//Forget the command
    v->state=VTS_TEXT;
    return;
  }
  if (v->state==VTS_STRING) {
    if (ch==7) v->state=VTS_TEXT;
    return;
  }
  if (ch<CH_SPACE) {
    VtCtrl(v,ch);
    return;
  }
  switch (v->state) {
    case VTS_TEXT: VtText(v,ch); break;
    case VTS_ESC:  VtEsc(v,ch); break;
    case VTS_ESC_MORE:
      if (v->more=='(') v->pen.line[0]=ch=='0';
      else if (v->more==')') v->pen.line[1]=ch=='0';
      v->state=VTS_TEXT;
      break;
    case VTS_CSI:
      if ('0'<=ch<='9')
	v->par[v->pars]=MinI64((v->par[v->pars]*10)+ch-'0',VT_NUM_MAX);
      else if (ch==';' || ch==':') {
	if (v->pars<VT_PARS-1) {
	  v->pars++;
	  if (ch==':') Bts(&v->colon,v->pars);
	} else
	  v->state=VTS_CSI_BAD;
      } else if ('<'<=ch<='?')
	v->mark=ch;
      else if (ch<'0')
	v->more=ch;
      else if (0x40<=ch<=0x7E) {
	v->state=VTS_TEXT;
	VtCsi(v,ch);
      } else
	v->state=VTS_CSI_BAD;
      break;
    case VTS_CSI_BAD:
      if (0x40<=ch<=0x7E) v->state=VTS_TEXT;
      break;
  }
}

public U0 VtFeed(CVt *v,U8 *d,I64 n)
{//Bytes from the other computer. Few bytes can mean much work: the other tasks get their turns.
  I64 t0=cnts.jiffies;
  while (n-->0) {
    VtByte(v,*d++);
    if (!(n&63) && cnts.jiffies-t0>JIFFY_FREQ/100) {
      Yield;
      t0=cnts.jiffies;
    }
  }
}

//================================ Size, making and ending

U0 VtSize(CVt *v,I64 cols,I64 rows,Bool tall)
{//A new size. What was there stays at the top left. The cursor's line stays on the screen.
  U32 *grid[2],*shown,*old;
  I64 i,x,y,shift[2];
  CDC *dc,*old_dc;
  cols=ClampI64(cols,2,VT_COLS_MAX);
  rows=ClampI64(rows,2,VT_ROWS_MAX);
  shift[0]=shift[1]=0;		//Each screen by its own cursor
  shift[v->alt]=MaxI64(0,v->pen.y-(rows-1));
  if (v->alt) shift[0]=MaxI64(0,v->first_y-(rows-1));
  if (v->scr[0])
    for (y=0;y<shift[0];y++)
      VtKeep(v,y);
  for (i=0;i<2;i++) {
    grid[i]=MAlloc(cols*rows*sizeof(U32));
    for (y=0;y<rows;y++)
      for (x=0;x<cols;x++)
	if (v->scr[i] && x<v->cols && y+shift[i]<v->rows)
	  grid[i][(y*cols)+x]=v->scr[i][((y+shift[i])*v->cols)+x];
	else
	  grid[i][(y*cols)+x]=CH_SPACE|(LTGRAY<<12);
  }
  shown=MAlloc(cols*rows*sizeof(U32));
  if (tall) y=16;
  else y=8;
  dc=DCNew(cols*8,rows*y);
  old_dc=v->dc;			//Nothing sleeps from here on, so nobody sees half of it
  v->dc=dc;
  for (i=0;i<2;i++) {
    old=v->scr[i];
    v->scr[i]=grid[i];
    Free(old);
  }
  old=v->shown;
  v->shown=shown;
  Free(old);
  v->cols=cols;
  v->rows=rows;
  v->tall=tall;
  v->top=0;
  v->bot=rows-1;
  v->all=TRUE;
  v->view=0;
  for (i=0;i<2;i++)
    v->kept[i].y=MaxI64(0,v->kept[i].y-shift[i]);
  v->first_y-=shift[0];
  VtGo(v,v->pen.x,v->pen.y-shift[v->alt]);
  if (old_dc) DCDel(old_dc);
}

public CVt *VtNew(I64 cols,I64 rows,Bool tall=FALSE)
{
  CVt *v=CAlloc(sizeof(CVt));
  v->back=CAlloc(VT_BACK*VT_COLS_MAX*sizeof(U32));
  v->focus=TRUE;
  VtSize(v,cols,rows,tall);
  VtReset(v);
  return v;
}

public U0 VtDel(CVt *v)
{
  if (!v) return;
  if (v->dc) DCDel(v->dc);
  Free(v->scr[0]);
  Free(v->scr[1]);
  Free(v->back);
  Free(v->shown);
  Free(v->out);
  Free(v);
}

//================================ The picture

I64 VtShow(CVt *v,I64 x,I64 y)
{//The cell to show there, from the history if we look back
  I64 i,cell;
  if (v->view && !v->alt) {
    i=v->back_n-v->view+y;
    if (i<v->back_n)
      return v->back[((v->back_at+VT_BACK-v->back_n+i)%VT_BACK*VT_COLS_MAX)+x];
    return v->scr[0][((i-v->back_n)*v->cols)+x];
  }
  cell=VtGet(v,x,y);
  if (x==v->pen.x && y==v->pen.y && !v->hidden && v->focus)
    cell=(cell&~0xFF000)|((cell>>4)&0xF000)|((cell&0xF000)<<4);	//The cursor: colours swapped
  return cell;
}

public U0 VtPaint(CVt *v)
{//Draw the cells that changed
  I64 x,y,i,j,cell,fg,bg,w=v->dc->width_internal,h=8;
  U64 a,b;
  U8 *d;
  if (v->tall) h=16;
  for (y=0;y<v->rows;y++)
    for (x=0;x<v->cols;x++) {
      cell=VtShow(v,x,y);
      if (v->all || v->shown[(y*v->cols)+x]!=cell) {
	v->shown[(y*v->cols)+x]=cell;
	VtGlyph(cell&0xFFF,v->tall,&a,&b);
	if (cell&VTC_UNDER) {
	  if (v->tall) b.u8[6]=0xFF;
	  else a.u8[7]=0xFF;
	}
	fg=(cell>>12)&15;
	bg=(cell>>16)&15;
	d=v->dc->body+(((y*h)*w)+(x*8));
	for (i=0;i<h;i++) {
	  j=a.u8[i&7];
	  if (i>=8) j=b.u8[i&7];
	  if (j&1) d[0]=fg; else d[0]=bg;
	  if (j&2) d[1]=fg; else d[1]=bg;
	  if (j&4) d[2]=fg; else d[2]=bg;
	  if (j&8) d[3]=fg; else d[3]=bg;
	  if (j&16) d[4]=fg; else d[4]=bg;
	  if (j&32) d[5]=fg; else d[5]=bg;
	  if (j&64) d[6]=fg; else d[6]=bg;
	  if (j&128) d[7]=fg; else d[7]=bg;
	  d+=w;
	}
      }
    }
  v->all=v->dirty=FALSE;
}

//================================ Keys

U8 vt_fkeys[12]={11,12,13,14,15,17,18,19,20,21,23,24};	//F1-F12, as in ESC [ 15 ~

I64 VtKey(CVt *v,I64 ch,I64 sc,U8 *dst)
{//A key as the bytes that Linux programs know. dst: 16 bytes. Returns how many.
  I64 k=sc.u8[0],m=1,n=0,b;
  U8 *cur="ABCDHF",*fun="PQRS";
  if (sc&SCF_SHIFT) m+=1;
  if (sc&SCF_ALT) m+=2;
  if (sc&SCF_CTRL) m+=4;
  b=-1;
  switch (k) {
    case SC_CURSOR_UP:	  b=0; break;
    case SC_CURSOR_DOWN:  b=1; break;
    case SC_CURSOR_RIGHT: b=2; break;
    case SC_CURSOR_LEFT:  b=3; break;
    case SC_HOME:	  b=4; break;
    case SC_END:	  b=5; break;
  }
  if (b>=0) {
    if (m>1) StrPrint(dst,"\x1B[1;%d%c",m,cur[b]);
    else if (v->app_keys) StrPrint(dst,"\x1BO%c",cur[b]);
    else StrPrint(dst,"\x1B[%c",cur[b]);
    return StrLen(dst);
  }
  switch (k) {
    case SC_INS:	b=2; break;
    case SC_DELETE:	b=3; break;
    case SC_PAGE_UP:	b=5; break;
    case SC_PAGE_DOWN:	b=6; break;
  }
  if (SC_F1<=k<=SC_F10) b=vt_fkeys[k-SC_F1];
  else if (k==SC_F11) b=vt_fkeys[10];
  else if (k==SC_F12) b=vt_fkeys[11];
  if (11<=b<=14) {
    if (m>1) StrPrint(dst,"\x1B[1;%d%c",m,fun[b-11]);
    else StrPrint(dst,"\x1BO%c",fun[b-11]);
    return StrLen(dst);
  }
  if (b>=0) {
    if (m>1) StrPrint(dst,"\x1B[%d;%d~",b,m);
    else StrPrint(dst,"\x1B[%d~",b);
    return StrLen(dst);
  }
  if (k==SC_TAB && sc&SCF_SHIFT) {
    StrCpy(dst,"\x1B[Z");
    return 3;
  }
  if (!ch) return 0;
  if (ch==CH_SHIFT_ESC || k==SC_ESC) {
    dst[0]=CH_ESC;
    return 1;
  }
  if (sc&SCF_ALT) dst[n++]=CH_ESC;
  if (ch=='\n' && k==SC_ENTER) b=13;
  else if (k==SC_BACKSPACE) b=0x7F;
  else if (sc&SCF_CTRL) {
    b=ScanCode2Char(k);			//The key without Ctrl
    if ('a'<=b<='z') b-=96;
    else
      switch (b) {
	case '[':  b=27; break;
	case '\\': b=28; break;
	case ']':  b=29; break;
	case '6':  b=30; break;
	case '/':
	case '-':  b=31; break;
	case '2':
	case CH_SPACE: b=0; break;
      }
  } else if (ch==CH_SHIFT_SPACE)
    b=CH_SPACE;
  else
    b=ch;
  if (b<0 || b>=0x80) return 0;
  dst[n++]=b;
  return n;
}

//Theme colors: what a part of the system is for, not which of the 16 colors it has.
//TH_TITLE and the others can stand wherever the windows and the desktop take a color number:
//ThRect, WFBox, CDBox, GrSmooth, GrSmall. For anything else ThC gives the nearest of the 16.
//The values come from Settings/Theme.HC. Included by GrDisp.HC.
#define TH_FIRST	0x100
#define TH_DESKTOP	0x100
#define TH_WORKSPACE	0x101
#define TH_WINDOW	0x102
#define TH_WINDOW_TEXT	0x103
#define TH_MENU		0x104
#define TH_MENU_TEXT	0x105
#define TH_TITLE	0x106
#define TH_TITLE_I	0x107	//_I: of a window that isn't in front
#define TH_TITLE_TEXT	0x108
#define TH_BORDER	0x109
#define TH_BORDER_I	0x10A
#define TH_FRAME	0x10B	//The thin dark lines
#define TH_SCROLLBAR	0x10C
#define TH_BUTTON	0x10D	//Also the taskbar and the toolbars
#define TH_SHADOW	0x10E
#define TH_BUTTON_TEXT	0x10F
#define TH_GRAY_TEXT	0x110
#define TH_SELECT	0x111
#define TH_SELECT_TEXT	0x112
#define TH_TITLE_I_TEXT	0x113
#define TH_LIGHT	0x114
#define TH_PATTERN	0x115	//The dots on the desktop
#define TH_NUM		22
#define TH_SAMPLE	TH_NUM	//Added to one of the above: the color in the Themes page's sample

extern I64 GrRect(CDC *dc=gr.dc,I64 x,I64 y,I64 w,I64 h);

U32 th_dft[TH_NUM]={//CalicOS
  0x00AAAA,0xFFFFFF,0xFFFFFF,0x000000,0xAAAAAA,0x000000,0x0000AA,0x555555,0xFFFFFF,0xAAAAAA,
  0xAAAAAA,0x000000,0xAAAAAA,0xAAAAAA,0x555555,0x000000,0x555555,0x0000AA,0xFFFFFF,0xFFFFFF,0xFFFFFF,0x000000};
U32 th_rgb[2*TH_NUM];
I64 th_near[2*TH_NUM];	//Nearest of the 16 standard colors
Bool th_exact[2*TH_NUM];	//It is that color: draw it the ordinary, fast way

I64 th_attr=WHITE<<4|BLUE;	//Background and letters of text windows, two of the 16
U64 th_pat[2]={0,0};	//8 rows of 8 dots; the second for the sample. 0: none
Bool th_custom=FALSE;	//Other colors than CalicOS's

public U0 ThemeSet(U32 *rgb,Bool sample=FALSE)
{//Put a theme's colors to work, 0xRRGGBB, at once: everything is drawn again many times a second.
  I64 i,j;
  Bool other=FALSE;
  for (i=0;i<TH_NUM;i++) {
    j=i+sample*TH_SAMPLE;
    if (rgb[i]!=th_dft[i]) other=TRUE;
    th_near[j]=Gr32Near(rgb[i]);
    th_exact[j]=gr32_std[th_near[j]]==rgb[i];
    th_rgb[j]=rgb[i];
  }
  if (!sample) th_custom=other;
}
ThemeSet(th_dft);
ThemeSet(th_dft,TRUE);

public I64 ThC(I64 c)
{//One of the 16 colors for c, for drawing that knows no other.
  if (c<TH_FIRST) return c;
  return th_near[c-TH_FIRST];
}

I64 ThExact(I64 c)
{//c itself, or the ordinary color if it is the same.
  if (c>=TH_FIRST && th_exact[c-TH_FIRST]) return th_near[c-TH_FIRST];
  return c;
}

I64 ThLight(I64 c)
{//0 to 2550: how light a color is to the eye
  U32 v;
  if (c<TH_FIRST) v=gr32_std[c&15];
  else v=th_rgb[c-TH_FIRST];
  return (v>>16&0xFF)*3+(v>>8&0xFF)*6+(v&0xFF);
}

public I64 ThDeskInk(Bool shadow=FALSE)
{//Names on the desktop: white with a black shadow, or the other way round on a light one.
  Bool light=ThLight(TH_DESKTOP)>1500;
  if (light!=shadow) return BLACK;
  return WHITE;
}

public I64 ThInk(I64 ink,I64 paper,I64 other)
{//ink if it can be read on paper, else the theme's own text color for it.
  I64 d=ThLight(ink)-ThLight(paper);
  if (d<0) d=-d;
  if (d<700) return other;
  return ink;
}

public U0 ThRect(CDC *dc,I64 x,I64 y,I64 w,I64 h,I64 c)
{//Filled box in color c, one of the 16 or TH_*.
  CTask *task=dc->win_task;
  I64 i,j,x1,y1,xe,ye,l,r,t,b,vv,*qq;
  U8 *p;
  U32 *q,v;
  c=ThExact(c);
  if (c<TH_FIRST || !(dc->flags&DCF_SCRN_BITMAP) || !task || !Gr32On) {
    dc->color=ThC(c);
    GrRect(dc,x,y,w,h);
    return;
  }
  if (!TaskValidate(task) || !Bt(&task->display_flags,DISPLAYf_SHOW)) return;
  v=th_rgb[c-TH_FIRST];
  vv=v;
  vv|=vv<<32;
  x+=task->pix_left+task->scroll_x;
  y+=task->pix_top+task->scroll_y;
  l=MaxI64(0,task->pix_left);
  r=MinI64(GR_WIDTH-1,task->pix_right);
  t=MaxI64(0,task->pix_top);
  b=MinI64(GR_HEIGHT-1,task->pix_bottom);
  x1=MinI64(x+w-1,r);
  y1=MinI64(y+h-1,b);
  l=MaxI64(l,x);
  for (y=MaxI64(y,t);y<=y1;y=ye+1) {//A text cell at a time: a window above covers all of it or none
    ye=MinI64(y|7,y1);
    for (x=l;x<=x1;x=xe+1) {
      xe=MinI64(x|7,x1);
      if (dc->flags&DCF_ON_TOP || !IsPixCovered0(task,x,y))
	for (j=y;j<=ye;j++) {
	  p=dc->body+j*dc->width_internal;
	  q=gr32+j*GR_WIDTH;
	  if (xe-x==7) {	//A whole cell: most of the desktop
	    qq=p+x;
	    *qq=0x8080808080808080;	//TC_MARK 8 times
	    qq=q+x;
	    for (i=0;i<4;i++)
	      if (qq[i]!=vv) {
		qq[i]=vv;
		gr32_dirty[j]=1;
	      }
	  } else for (i=x;i<=xe;i++) {
	    p[i]=TC_MARK;
	    if (q[i]!=v) {
	      q[i]=v;
	      gr32_dirty[j]=1;
	    }
	  }
	}
    }
  }
}

public U0 ThPattern(CDC *dc,I64 x,I64 y,I64 w,I64 h,Bool sample=FALSE)
{//The desktop's pattern over a box, 8 by 8 dots again and again.
  CTask *task=dc->win_task;
  U64 pat=th_pat[sample];
  I64 i,j,x1,y1,xe,ye,b,c=TH_PATTERN-TH_FIRST+sample*TH_SAMPLE;
  U8 *p;
  U32 *q,v=th_rgb[c];
  Bool on=Gr32On;
  if (!pat || !(dc->flags&DCF_SCRN_BITMAP) || !task || !TaskValidate(task) ||
	!Bt(&task->display_flags,DISPLAYf_SHOW)) return;
  c=th_near[c];
  x+=task->pix_left+task->scroll_x;
  y+=task->pix_top+task->scroll_y;
  x1=MinI64(x+w-1,MinI64(GR_WIDTH-1,task->pix_right));
  y1=MinI64(y+h-1,MinI64(GR_HEIGHT-1,task->pix_bottom));
  w=MaxI64(x,MaxI64(0,task->pix_left));
  for (y=MaxI64(y,MaxI64(0,task->pix_top));y<=y1;y=ye+1) {
    ye=MinI64(y|7,y1);
    for (x=w;x<=x1;x=xe+1) {
      xe=MinI64(x|7,x1);
      if (dc->flags&DCF_ON_TOP || !IsPixCovered0(task,x,y))
	for (j=y;j<=ye;j++)
	  if (b=pat.u8[j&7]) {
	    p=dc->body+j*dc->width_internal;
	    q=gr32+j*GR_WIDTH;
	    for (i=x;i<=xe;i++)
	      if (Bt(&b,7-(i&7))) {
		if (on) {
		  p[i]=TC_MARK;
		  if (q[i]!=v) {
		    q[i]=v;
		    gr32_dirty[j]=1;
		  }
		} else
		  p[i]=c;
	      }
	  }
    }
  }
}

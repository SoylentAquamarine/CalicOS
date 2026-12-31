//Gr32.HC - drawing in full colour, for the system's screen (GrDisp.HC) and for programs in ring 3, which
//compile it over a layer of their own (Ring3/GrLib.HC). Gr32On, gr32, gr32_dirty and TC_MARK come before it.

//************************************ Full-colour drawing
//For new programs. Coordinates are a window's, as for GrRect(). On a full-colour screen the
//colour is shown as it is; on VGA the nearest of the 16 standard colours is used instead.
//Only the screen gets full colour: on a DC of your own these draw the nearest colour too.

U32 gr32_std[COLORS_NUM]={0x000000,0x0000AA,0x00AA00,0x00AAAA,0xAA0000,0xAA00AA,0xAA5500,
  0xAAAAAA,0x555555,0x5555FF,0x55FF55,0x55FFFF,0xFF5555,0xFF55FF,0xFFFF55,0xFFFFFF};

public I64 Gr32Near(U32 rgb)
{//The nearest of the 16 standard colours.
  I64 i,d,dr,dg,db,best=0,best_d=I64_MAX;
  for (i=0;i<COLORS_NUM;i++) {
    dr=(rgb>>16&0xFF)-(gr32_std[i]>>16&0xFF);
    dg=(rgb>>8&0xFF)-(gr32_std[i]>>8&0xFF);
    db=(rgb&0xFF)-(gr32_std[i]&0xFF);
    d=dr*dr*3+dg*dg*4+db*db*2;
    if (d<best_d) {
      best_d=d;
      best=i;
    }
  }
  return best;
}

public U32 Gr32Mix(U32 a,U32 b,I64 n,I64 d)
{//The colour n/d of the way from a to b.
  I64 r,g,bl;
  if (d<=0) return a;
  r=(a>>16&0xFF)+((b>>16&0xFF)-(a>>16&0xFF))*n/d;
  g=(a>>8&0xFF)+((b>>8&0xFF)-(a>>8&0xFF))*n/d;
  bl=(a&0xFF)+((b&0xFF)-(a&0xFF))*n/d;
  return r<<16|g<<8|bl;
}

U0 Gr32Span(CDC *dc,I64 x,I64 y,I64 w,U32 *cols,U32 rgb)
{//One row: w pixels from (x,y) in window coordinates, colours from cols, or all rgb.
  CTask *task=dc->win_task;
  I64 i,x1,l=0,r=dc->width-1,t=0,b=dc->height-1,near=-1;
  U8 *p;
  U32 *q,v;
  Bool scrn=dc->flags&DCF_SCRN_BITMAP && task,on,cov=FALSE,chg=FALSE,
	under=scrn && !(dc->flags&DCF_ON_TOP);	//Menus of the desktop are in front of windows
  if (scrn) {
    if (!TaskValidate(task) || !Bt(&task->display_flags,DISPLAYf_SHOW))
      return;
    x+=task->pix_left+task->scroll_x;
    y+=task->pix_top+task->scroll_y;
    l=MaxI64(0,task->pix_left);
    r=MinI64(GR_WIDTH-1,task->pix_right);
    t=MaxI64(0,task->pix_top);
    b=MinI64(GR_HEIGHT-1,task->pix_bottom);
  }
  if (y<t || y>b) return;
  x1=x+w-1;
  if (x<l) {
    if (cols) cols+=l-x;
    x=l;
  }
  if (x1>r) x1=r;
  on=scrn && Gr32On;
  p=dc->body+y*dc->width_internal;
  if (on) q=gr32+y*GR_WIDTH;
  for (i=x;i<=x1;i++) {
    if (cols)
      v=*cols++;
    else
      v=rgb;
    if (under && (i==x || !(i&7)))	//Covered by a window above? The same for each text cell.
      cov=IsPixCovered0(task,i,y);
    if (!cov) {
      if (on) {
	p[i]=TC_MARK;
	if (q[i]!=v) {
	  q[i]=v;
	  chg=TRUE;
	}
      } else {
	if (cols || near<0) near=Gr32Near(v);
	p[i]=near;
      }
    }
  }
  if (chg) gr32_dirty[y]=1;
}

public U0 Gr32Rect(CDC *dc,I64 x,I64 y,I64 w,I64 h,U32 rgb)
{//Rectangle in one colour, 0xRRGGBB.
  I64 j;
  for (j=0;j<h;j++)
    Gr32Span(dc,x,y+j,w,NULL,rgb);
}

public U0 Gr32Plot(CDC *dc,I64 x,I64 y,U32 rgb)
{
  Gr32Span(dc,x,y,1,NULL,rgb);
}

public U0 Gr32VGrad(CDC *dc,I64 x,I64 y,I64 w,I64 h,U32 top,U32 bottom)
{//Rectangle shading from top's colour to bottom's.
  I64 j;
  for (j=0;j<h;j++)
    Gr32Span(dc,x,y+j,w,NULL,Gr32Mix(top,bottom,j,h-1));
}

public U0 Gr32HGrad(CDC *dc,I64 x,I64 y,I64 w,I64 h,U32 left,U32 right)
{//Rectangle shading from left's colour to right's.
  I64 i,j;
  U32 *row=MAlloc(w*sizeof(U32));
  for (i=0;i<w;i++)
    row[i]=Gr32Mix(left,right,i,w-1);
  for (j=0;j<h;j++)
    Gr32Span(dc,x,y+j,w,row,0);
  Free(row);
}

public U0 Gr32Blot(CDC *dc,I64 x,I64 y,I64 w,I64 h,U32 *img)
{//A w x h picture, 0xRRGGBB pixels row by row.
  I64 j;
  for (j=0;j<h;j++)
    Gr32Span(dc,x,y+j,w,img+j*w,0);
}

U32 Gr32At(I64 c,U32 full)
{//0xRRGGBB of a screen pixel: c is its 8-bit value, full what gr32 has there.
  CBGR48 bgr;
  if (c==TC_MARK) return full;
  bgr=efi_bgr[c&(COLORS_NUM-1)];
  return bgr.r>>8<<16|bgr.g>>8<<8|bgr.b>>8;
}

U8 gr_shade_grays[4]={WHITE,LTGRAY,DKGRAY,BLACK};
#include "::/System/Adam/Gr/GrTheme"

U0 GrShadeSpan(CDC *dc,I64 x,I64 y,I64 w,U8 *cov,U8 *sh,I64 c,I64 sc,Bool gray)
{//One row of smooth text (GrFont.HC). cov: how much of each pixel colour c covers, 0 to 3.
//sh: the same for the shadow in colour sc, or NULL. gray: without full colour, use the grays.
  CTask *task=dc->win_task;
  I64 i,k,m,x0=x,x1,l=0,r=dc->width-1,t=0,b=dc->height-1;
  U8 *p;
  U32 *q,v;
  U32 crgb=0,srgb=0;	//Theme colours, see GrTheme.HC
  Bool ct=FALSE,st=FALSE;
  Bool scrn=dc->flags&DCF_SCRN_BITMAP && task,on,cov_up=FALSE,first=TRUE,chg=FALSE,
	under=scrn && !(dc->flags&DCF_ON_TOP);
  if (scrn) {
    if (!TaskValidate(task) || !Bt(&task->display_flags,DISPLAYf_SHOW))
      return;
    x0=x+=task->pix_left+task->scroll_x;
    y+=task->pix_top+task->scroll_y;
    l=MaxI64(0,task->pix_left);
    r=MinI64(GR_WIDTH-1,task->pix_right);
    t=MaxI64(0,task->pix_top);
    b=MinI64(GR_HEIGHT-1,task->pix_bottom);
  }
  if (y<t || y>b) return;
  x1=MinI64(x+w-1,r);
  x=MaxI64(x,l);
  on=scrn && Gr32On;
  c=ThExact(c);
  if (c>=TH_FIRST) {
    ct=on;
    crgb=th_rgb[c-TH_FIRST];
    c=ThC(c);
  }
  if (sh) {
    sc=ThExact(sc);
    if (sc>=TH_FIRST) {
      st=on;
      srgb=th_rgb[sc-TH_FIRST];
      sc=ThC(sc);
    }
  }
  if (on) {
    if (!ct) crgb=Gr32At(c,0);
    if (sh && !st) srgb=Gr32At(sc,0);
  }
  p=dc->body+y*dc->width_internal;
  if (on) q=gr32+y*GR_WIDTH;
  for (i=x;i<=x1;i++) {
    if (under && (first || !(i&7)))
      cov_up=IsPixCovered0(task,i,y);
    first=FALSE;
    k=cov[i-x0];
    m=0;
    if (sh) m=sh[i-x0];
    if (!cov_up && (k || m)) {
      if (k==3 && !ct)
	p[i]=c;
      else if (!k && m==3 && !st)
	p[i]=sc;
      else if (on) {
	v=Gr32At(p[i],q[i]);
	if (m) v=Gr32Mix(v,srgb,m,3);
	if (k) v=Gr32Mix(v,crgb,k,3);
	p[i]=TC_MARK;
	if (q[i]!=v) {
	  q[i]=v;
	  chg=TRUE;
	}
      } else if (gray)
	p[i]=gr_shade_grays[k];
      else if (k==2)
	p[i]=c;
      else if (m>=2)
	p[i]=sc;
    }
  }
  if (chg) gr32_dirty[y]=1;
}
;

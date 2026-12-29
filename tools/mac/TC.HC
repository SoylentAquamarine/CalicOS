//Full colour (video step 4). A screen pixel whose 8-bit value is TC_MARK shows gr32's colour
//there, 0xRRGGBB. Anything drawn over it later in the frame (a window on top, text, the pointer)
//writes an ordinary colour, so overlapping just works. Old programs never see TC_MARK.
#define TC_MARK	0x80
public U32 *gr32=NULL;
U8 *gr32_dirty=NULL;	//Rows of gr32 changed since the last update

gr32=CAlloc(GR_WIDTH*GR_HEIGHT*sizeof(U32));
gr32_dirty=CAlloc(GR_HEIGHT);
U0 EfiFbUpdate3()
{//8-bit gr.dc2 -> 32-bit framebuffer, enlarged to fill the screen (shape kept) and centred.
//Each drawing pixel covers screen columns efi_cx[x]..efi_cx[x+1]-1 and rows
//efi_ry[y]..efi_ry[y+1]-1. Only pixels that changed since the last update are written, and 8 unchanged pixels
//are skipped with one compare (video step 5).
  I64 x,y,i,j,c,y0,y1,x0,x1,pitch=efi_fb->pitch*4;
  U8 *src,*cache=efi_cache,*row;
  U32 v,*p,*t;
  Bool dirty;
  if (LBtr(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0))
    EfiFbFlush;
  for (y=0;y<GR_HEIGHT;y++) {
    src=gr.dc2->body+y*gr.dc2->width_internal;
    y0=efi_ry[y];
    y1=efi_ry[y+1];
    row=efi_fb_base+y0*pitch;
    dirty=gr32_dirty[y];
    gr32_dirty[y]=0;
    t=gr32+y*GR_WIDTH;
    for (x=0;x<GR_WIDTH;x++) {
      if (!dirty && !(x&7) && *src(U64 *)==*cache(U64 *)) {	//8 unchanged pixels: skip them
	src+=8;
	cache+=8;
	x+=7;
      } else {
	c=*src++;
	if (c!=TC_MARK)
	  c&=COLORS_NUM-1;
	if (*cache!=c || c==TC_MARK && dirty) {
	  *cache=c;
	  if (c==TC_MARK) {
	    v=t[x];
	    if (!efi_fb->format)	//Red, green, blue in memory
	      v=v>>16&0xFF|v&0xFF00|(v&0xFF)<<16;
	  } else
	    v=efi_pal[c];
	  x0=efi_cx[x];
	  x1=efi_cx[x+1];
	  for (j=y0;j<y1;j++) {
	    p=row+(j-y0)*pitch;
	    for (i=x0;i<x1;i++)
	      p[i]=v;
	  }
	}
	cache++;
      }
    }
  }
}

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

public Bool Gr32On()
{//TRUE if the screen shows full colour.
  return disp_drv==&disp_fb && gr32;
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
  Bool scrn=dc->flags&DCF_SCRN_BITMAP && task,on,cov=FALSE,chg=FALSE;
  if (scrn) {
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
    if (scrn && (i==x || !(i&7)))	//Covered by a window above? The same for each text cell.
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

"tc loaded\n";

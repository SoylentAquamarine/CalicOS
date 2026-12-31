//Display drivers: part 1 of the video design in docs/VIDEO.md.
//A display driver says "here is my screen, its size, and how to show the picture on it".
//The graphics layer (Adam/Gr) draws into gr.dc2, GR_WIDTH x GR_HEIGHT with 16 colours, and
//GrUpdateScrn hands it to the driver in disp_drv. Nothing else touches the screen hardware.
//Drivers today: the UEFI framebuffer (disp_fb) and plain VGA (disp_vga, upstream code,
//filled in by GrScrn.HC). A chip driver later fills in its own CDispDrv and sets disp_drv;
//if it fails it sets disp_drv back to disp_fb.
//Copied to C:/System/Adam/Gr/GrDisp.HC by the build, included from MakeGr.

public class CDispDrv
{
  U8 *name;
  I64 width,height; //The real screen, in pixels
  U0 (*update)(); //Show gr.dc2. Called about 30 times a second by GrUpdateScrn
  U0 (*flush)(); //The next update redraws every pixel
  U0 (*pal_set)(I64 color_num,CBGR48 bgr48); //NULL: VGA's own palette code
  CBGR48 (*pal_get)(I64 color_num);
};
public CDispDrv disp_fb,disp_vga,*disp_drv=NULL;

public I64 GrScrnW()
{//Width of the picture programs draw. Ask here; don't assume 640.
  return GR_WIDTH;
}

public I64 GrScrnH()
{//Height of the picture programs draw.
  return GR_HEIGHT;
}

//The bootstrap kernel has no splash state. Give it the ordinary display path.
I64 gr_boot_none[3]={0,0,0};
public I64 *gr_boot=gr_boot_none;
CHashExport *gr_boot_sym=HashFind("boot_screen",adam_task->hash_table,HTT_EXPORT_SYS_SYM);;
if (gr_boot_sym) gr_boot=gr_boot_sym->val;;

public Bool desktop_drawn=FALSE;	//By the desktop itself: BootDesktopReady is also called when it fails

I64 boot_took=0;	//Thousandths of a second to the first desktop, behind the picture all the way

public U0 BootDesktopReady()
{//Called at the end of the first desktop draw, before the driver presents that frame.
  if (gr_boot[1]) {
    if (gr_boot[0] && desktop_drawn) boot_took=cnts.jiffies*1000/JIFFY_FREQ;
    gr_boot[1]=0;
    gr_boot[0]=0;
    VGAFlush;
  }
}

//************************************ UEFI framebuffer
//Left by the UEFI loader (tools/uefi/loader.c) after the kernel's E820 table.
class CEfiFb
{
  U32 sig,mode;
  U8 *fb;
  U32 width,height,pitch,format;
};
public CEfiFb *efi_fb=NULL;
public U8 *efi_fb_base=NULL,*efi_cache=NULL;
public I64 efi_scale=1,efi_x0=0,efi_y0=0,efi_w=GR_WIDTH,efi_h=GR_HEIGHT;
I32 efi_cx[GR_WIDTH+1],efi_ry[GR_HEIGHT+1]; //Where each drawing column and row starts on screen
U32 efi_pal[COLORS_NUM];
CBGR48 efi_bgr[COLORS_NUM];

//Full colour (video step 4). A screen pixel whose 8-bit value is TC_MARK shows gr32's colour
//there, 0xRRGGBB. Anything drawn over it later in the frame (a window on top, text, the pointer)
//writes an ordinary colour, so overlapping just works. Old programs never see TC_MARK.
#define TC_MARK	0x80
public U32 *gr32=NULL;
U8 *gr32_dirty=NULL;	//Rows of gr32 changed since the last update
U32 *gr32_shown=NULL;	//What is on the screen. Layers drawn over each other change gr32 in every
			//frame, but the picture stays the same

extern U8 *MmioMap(I64 phys,I64 size); //Kernel, DskNVMe.HC

U0 EfiFbFlush()
{
  MemSet(efi_cache,0xFF,GR_WIDTH*GR_HEIGHT);
}

Bool efi_first_frame=TRUE;

I64 EfiFbSame(I64 *_src,I64 *_cache,I64 n,I64 marks)
{//How many groups of 8 pixels, up to n, are unchanged? One with a bit of marks set is not
//counted. Pointers must not be in R12 or R13: the compiler can't use those for them.
  I64 reg RSI *src=_src,reg RDI *cache=_cache,reg R12 i=0,reg R13 c;
  while (i<n) {
    c=*src++;
    if (c!=*cache++ || c&marks)
      break;
    i++;
  }
  return i;
}

U0 EfiFbUpdate()
{//8-bit gr.dc2 -> 32-bit framebuffer, enlarged to fill the screen (shape kept) and centred.
//Each drawing pixel covers screen columns efi_cx[x]..efi_cx[x+1]-1 and rows
//efi_ry[y]..efi_ry[y+1]-1. Only pixels that changed since the last update are written, and 8 unchanged pixels
//are skipped with one compare (video step 5).
  I64 x,y,i,j,c,y0,y1,x0,x1,pitch=efi_fb->pitch*4,marks;
  U8 *src,*cache=efi_cache,*row;
  U32 v,*p,*t,*shown;
  I64 *a,*b;	//Two full-colour pixels at a time
  Bool dirty,same;
  if (efi_first_frame) {
    efi_first_frame=FALSE;
    //Only clear the letterbox. The first full update replaces the picture itself.
    for (y=0;y<efi_fb->height;y++) {
      row=efi_fb_base+y*pitch;
      if (y<efi_y0 || y>=efi_y0+efi_h)
	MemSet(row,0,pitch);
      else {
	if (efi_x0) MemSet(row,0,efi_x0*4);
	x=efi_x0+efi_w;
	if (x<efi_fb->width) MemSet(row+x*4,0,(efi_fb->width-x)*4);
      }
    }
  }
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
    shown=gr32_shown+y*GR_WIDTH;
    marks=0;
    if (dirty) marks=0x8080808080808080;	//TC_MARK 8 times: gr32 must be compared too
    for (x=0;x<GR_WIDTH;x++) {
      if (!(x&7)) {
	i=EfiFbSame(src,cache,(GR_WIDTH-x)>>3,marks)<<3;
	src+=i;
	cache+=i;
	x+=i;
	if (x>=GR_WIDTH) break;
      }
      same=FALSE;
      if (dirty && !(x&7) && *src(I64 *)==*cache(I64 *)) {	//Full colour: is it the same one?
	a=t+x;
	b=shown+x;
	if (*a==*b && a[1]==b[1] && a[2]==b[2] && a[3]==b[3])
	  same=TRUE;
      }
      if (same) {
	src+=8;
	cache+=8;
	x+=7;
      } else {
	c=*src++;
	if (c!=TC_MARK)
	  c&=COLORS_NUM-1;
	if (*cache!=c || c==TC_MARK && t[x]!=shown[x]) {
	  *cache=c;
	  if (c==TC_MARK) {
	    v=shown[x]=t[x];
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

U0 EfiFbFit(I64 sw,I64 sh)
{//Largest 4:3 picture that fits sw x sh, centred: fills the screen's height on wide screens.
  I64 i;
  efi_h=sh;
  efi_w=sh*GR_WIDTH/GR_HEIGHT;
  if (efi_w>sw) {
    efi_w=sw;
    efi_h=sw*GR_HEIGHT/GR_WIDTH;
  }
  efi_x0=(sw-efi_w)/2;
  efi_y0=(sh-efi_h)/2;
  efi_scale=efi_w/GR_WIDTH;
  for (i=0;i<=GR_WIDTH;i++)
    efi_cx[i]=efi_x0+i*efi_w/GR_WIDTH;
  for (i=0;i<=GR_HEIGHT;i++)
    efi_ry[i]=efi_y0+i*efi_h/GR_HEIGHT;
}

U0 EfiFbPalSet(I64 color_num,CBGR48 bgr48)
{
  I64 r,g,b;
  color_num&=COLORS_NUM-1;
  efi_bgr[color_num]=bgr48;
  r=bgr48.r>>8;
  g=bgr48.g>>8;
  b=bgr48.b>>8;
  if (efi_fb->format) //Blue, green, red
    efi_pal[color_num]=b|g<<8|r<<16;
  else //Red, green, blue
    efi_pal[color_num]=r|g<<8|b<<16;
  EfiFbFlush;
}

CBGR48 EfiFbPalGet(I64 color_num)
{
  return efi_bgr[color_num&(COLORS_NUM-1)];
}

Bool EfiFbInit()
{//TRUE if the loader left a framebuffer we can use.
  CEfiFb *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  if (f->sig!='TEFI' || f->width<GR_WIDTH || f->height<GR_HEIGHT) return FALSE;
  EfiFbFit(f->width,f->height);
  efi_fb_base=MmioMap(f->fb(I64),f->pitch*f->height*4);
  if (!efi_fb_base) return FALSE;
  efi_cache=MAlloc(GR_WIDTH*GR_HEIGHT);
  gr32=CAlloc(GR_WIDTH*GR_HEIGHT*sizeof(U32));
  gr32_shown=CAlloc(GR_WIDTH*GR_HEIGHT*sizeof(U32));
  gr32_dirty=CAlloc(GR_HEIGHT);
  EfiFbFlush;
  efi_fb=f;
  disp_fb.name="UEFI framebuffer";
  disp_fb.width=f->width;
  disp_fb.height=f->height;
  disp_fb.update=&EfiFbUpdate;
  disp_fb.flush=&EfiFbFlush;
  disp_fb.pal_set=&EfiFbPalSet;
  disp_fb.pal_get=&EfiFbPalGet;
  return TRUE;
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
#include "GrTheme"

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

U0 DispInit()
{//Choose the display driver. VGA's update is filled in by GrScrn.HC.
  MemSet(&disp_fb,0,sizeof(CDispDrv));
  MemSet(&disp_vga,0,sizeof(CDispDrv));
  disp_vga.name="VGA";
  disp_vga.width=GR_WIDTH;
  disp_vga.height=GR_HEIGHT;
  if (EfiFbInit)
    disp_drv=&disp_fb;
  else
    disp_drv=&disp_vga;
}
DispInit;

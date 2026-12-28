//Display drivers: part 1 of the video design in docs/VIDEO.md.
//A display driver says "here is my screen, its size, and how to show the picture on it".
//The graphics layer (Adam/Gr) draws into gr.dc2, GR_WIDTH x GR_HEIGHT with 16 colours, and
//GrUpdateScrn hands it to the driver in disp_drv. Nothing else touches the screen hardware.
//Drivers today: the UEFI framebuffer (disp_fb) and plain VGA (disp_vga, upstream code,
//filled in by GrScrn.HC). A chip driver later fills in its own CDispDrv and sets disp_drv;
//if it fails it sets disp_drv back to disp_fb.
//Copied to C:/Adam/Gr/GrDisp.HC by the build (kernel/kernel_overlay.py), included from MakeGr.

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

extern U8 *MmioMap(I64 phys,I64 size); //Kernel, DskNVMe.HC

U0 EfiFbFlush()
{
  MemSet(efi_cache,0xFF,GR_WIDTH*GR_HEIGHT);
}

U0 EfiFbUpdate()
{//8-bit gr.dc2 -> 32-bit framebuffer, enlarged to fill the screen (shape kept) and centred.
//Each drawing pixel covers screen columns efi_cx[x]..efi_cx[x+1]-1 and rows
//efi_ry[y]..efi_ry[y+1]-1. Only pixels that changed since the last update are written, and 8 unchanged pixels
//are skipped with one compare (video step 5).
  I64 x,y,i,j,c,y0,y1,x0,x1,pitch=efi_fb->pitch*4;
  U8 *src,*cache=efi_cache,*row;
  U32 v,*p;
  if (LBtr(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0))
    EfiFbFlush;
  for (y=0;y<GR_HEIGHT;y++) {
    src=gr.dc2->body+y*gr.dc2->width_internal;
    y0=efi_ry[y];
    y1=efi_ry[y+1];
    row=efi_fb_base+y0*pitch;
    for (x=0;x<GR_WIDTH;x++) {
      if (!(x&7) && *src(U64 *)==*cache(U64 *)) {	//8 unchanged pixels: skip them
	src+=8;
	cache+=8;
	x+=7;
      } else {
	c=*src++&(COLORS_NUM-1);
	if (*cache!=c) {
	  *cache=c;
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
  EfiFbFlush;
  MemSetU32(efi_fb_base,0,f->pitch*f->height);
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

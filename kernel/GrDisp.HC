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
public I64 efi_scale=1,efi_x0=0,efi_y0=0;
U32 efi_pal[COLORS_NUM];
CBGR48 efi_bgr[COLORS_NUM];

extern U8 *MmioMap(I64 phys,I64 size); //Kernel, DskNVMe.HC

U0 EfiFbFlush()
{
  MemSet(efi_cache,0xFF,GR_WIDTH*GR_HEIGHT);
}

U0 EfiFbUpdate()
{//8-bit gr.dc2 -> 32-bit framebuffer, enlarged by a whole number and centred.
//Only pixels that changed since the last update are written (efi_cache).
  I64 x,y,i,j,s=efi_scale,pitch=efi_fb->pitch*4,c;
  U8 *src,*cache=efi_cache,*row;
  U32 v,*p;
  if (LBtr(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0))
    EfiFbFlush;
  for (y=0;y<GR_HEIGHT;y++) {
    src=gr.dc2->body+y*gr.dc2->width_internal;
    row=efi_fb_base+(efi_y0+y*s)*pitch+efi_x0*4;
    for (x=0;x<GR_WIDTH;x++) {
      c=*src++&(COLORS_NUM-1);
      if (*cache!=c) {
	*cache=c;
	v=efi_pal[c];
	if (s==1)
	  *(row+x*4)(U32 *)=v;
	else
	  for (j=0;j<s;j++) {
	    p=row+j*pitch+x*s*4;
	    for (i=0;i<s;i++)
	      p[i]=v;
	  }
      }
      cache++;
    }
  }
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
  I64 sx,sy;
  if (f->sig!='TEFI' || f->width<GR_WIDTH || f->height<GR_HEIGHT) return FALSE;
  sx=f->width/GR_WIDTH;
  sy=f->height/GR_HEIGHT;
  efi_scale=sx;
  if (sy<efi_scale) efi_scale=sy;
  efi_x0=(f->width-GR_WIDTH*efi_scale)/2;
  efi_y0=(f->height-GR_HEIGHT*efi_scale)/2;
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

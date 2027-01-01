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
  U0 (*rows)(I64 r0,I64 r1); //Show rows r0 up to r1-1 of gr.dc2 now. NULL: only whole pictures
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
  U32 width,height,pitch,format,draw_w,draw_h;	//draw_: the size asked for, 0 if none
};
public CEfiFb *efi_fb=NULL;
public U8 *efi_fb_base=NULL,*efi_cache=NULL;
public I64 efi_scale=1,efi_x0=0,efi_y0=0,efi_w=GR_WIDTH,efi_h=GR_HEIGHT;
I32 efi_cx[GR_WIDTH+1],efi_ry[GR_HEIGHT+1]; //Where each drawing column and row starts on screen
U32 *efi_line=NULL;	//One row of the screen, as it is put together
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
public extern U0 SysLog(U8 *fmt,...); //Kernel, Log.HC. Declared here only, for all: a second time binds to nothing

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

asm {
_SCRN_COPY::
//Dots from ordinary memory to the screen, from left to right, 8 bytes at a time. A whole
//stretch in one go: on the HP 640x480 dots take 3 ms this way (7 ms with 4 bytes a write), and took 124 ms
//dot by dot, the old way. The screen is never read. Not 16 bytes: the kernel leaves SSE switched off (CR4 bit 9), and tasks don't keep its registers.
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RSI,U64 SF_ARG2[RBP]
	MOV	RCX,U64 SF_ARG3[RBP]
	CMP	RCX,1
	JL	@@20
	TEST	RDI,4
	JZ	@@05
	MOV	EAX,U32 [RSI]
	MOV	U32 [RDI],EAX
	ADD	RSI,4
	ADD	RDI,4
	DEC	RCX
@@05:	CMP	RCX,2
	JL	@@10
	MOV	RAX,U64 [RSI]
	MOV	U64 [RDI],RAX
	ADD	RSI,8
	ADD	RDI,8
	SUB	RCX,2
	JMP	@@05
@@10:	CMP	RCX,1
	JL	@@20
	MOV	EAX,U32 [RSI]
	MOV	U32 [RDI],EAX
@@20:	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
_SCRN_ROW8::	//U32 *dst,U8 *src,U32 *pal: 8 dots of the 16 colours, looked up, to ordinary memory
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	MOV	RDI,U64 SF_ARG1[RBP]
	MOV	RAX,U64 SF_ARG2[RBP]
	MOV	RSI,U64 SF_ARG3[RBP]
	MOV	RAX,U64 [RAX]
	MOV	RCX,8
@@05:	MOV	RDX,RAX
	AND	RDX,15
	MOV	EDX,U32 [RSI+RDX*4]
	MOV	U32 [RDI],EDX
	SHR	RAX,8
	ADD	RDI,4
	DEC	RCX
	JNZ	@@05
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	24
_SCRN_DONE::	//What was written is on its way to the screen before anything after this (SFENCE)
	DU8	0x0F,0xAE,0xF8;
	RET
}
_extern _SCRN_ROW8 U0 ScrnRow8(U32 *dst,U8 *src,U32 *pal);
_extern _SCRN_DONE U0 ScrnDone();
_extern _SCRN_COPY U0 ScrnCopy(U32 *dst,U32 *src,I64 dots);

U0 EfiFbPut(I64 first,I64 last,I64 y)
{//A stretch of row y of the picture, from efi_line to the screen: its groups of 8 pixels from the first
//changed pixel to the last. The ends are moved out to a multiple of 2 dots, as far as efi_line goes:
//one large write instead of a small one.
  I64 x0=efi_cx[first],x1=efi_cx[last+1],i;
  if (x0&~1>=efi_cx[first&~7]) x0&=~1;
  if ((x1+1)&~1<=efi_cx[(last&~7)+8]) x1=(x1+1)&~1;
  for (i=efi_ry[y];i<efi_ry[y+1];i++)
    ScrnCopy(efi_fb_base(U32 *)+i*efi_fb->pitch+x0,efi_line+x0,x1-x0);
}

U0 EfiFbRows(I64 r0,I64 r1)
{//Rows r0 to r1-1: 8-bit gr.dc2 -> 32-bit framebuffer, enlarged to fill the screen (shape kept) and centred.
//Each drawing pixel covers screen columns efi_cx[x]..efi_cx[x+1]-1 and rows
//efi_ry[y]..efi_ry[y+1]-1. Groups of 8 unchanged pixels are skipped with one compare (video step 5). The
//others are put together in efi_line, as the screen wants them, and each unbroken stretch of them goes to
//the screen in one go, from its first changed pixel to its last.
  I64 x,y,i,k,c,x1,marks,first,last;
  U8 *src,*cache=efi_cache+r0*GR_WIDTH,*row;
  U32 v,*t,*shown;
  I64 *a,*b;	//Two full-colour pixels at a time
  Bool dirty,same,put,plain=efi_w==GR_WIDTH;	//plain: a drawing dot is a screen dot
  if (efi_first_frame) {
    efi_first_frame=FALSE;
    //Only clear the letterbox. The first full update replaces the picture itself.
    for (y=0;y<efi_fb->height;y++) {
      row=efi_fb_base+y*efi_fb->pitch*4;
      if (y<efi_y0 || y>=efi_y0+efi_h)
	MemSet(row,0,efi_fb->pitch*4);
      else {
	if (efi_x0) MemSet(row,0,efi_x0*4);
	x=efi_x0+efi_w;
	if (x<efi_fb->width) MemSet(row+x*4,0,(efi_fb->width-x)*4);
      }
    }
  }
  if (LBtr(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0))
    EfiFbFlush;
  for (y=r0;y<r1;y++) {
    src=gr.dc2->body+y*gr.dc2->width_internal;
    dirty=gr32_dirty[y];
    gr32_dirty[y]=0;
    t=gr32+y*GR_WIDTH;
    shown=gr32_shown+y*GR_WIDTH;
    marks=0;
    if (dirty) marks=0x8080808080808080;	//TC_MARK 8 times: gr32 must be compared too
    first=-1;	//No stretch open
    last=0;
    x=0;
    while (x<GR_WIDTH) {	//Widths are whole letters: 8 dots
      i=EfiFbSame(src,cache,(GR_WIDTH-x)>>3,marks)<<3;
      if (i) {
	if (first>=0) {
	  EfiFbPut(first,last,y);
	  first=-1;
	}
	src+=i;
	cache+=i;
	x+=i;
      }
      if (x<GR_WIDTH) {
	same=FALSE;
	if (dirty && *src(I64 *)==*cache(I64 *)) {	//Full colour: is it the same one?
	  a=t+x;
	  b=shown+x;
	  if (*a==*b && a[1]==b[1] && a[2]==b[2] && a[3]==b[3])
	    same=TRUE;
	}
	put=FALSE;
	c=*src(I64 *);
	if (plain && !(c&0x8080808080808080)) {	//8 dots of the 16 colours, all at once: a large picture is mostly these
	  c&=0x0F0F0F0F0F0F0F0F;
	  if (*cache(I64 *)!=c) {
	    *cache(I64 *)=c;
	    ScrnRow8(efi_line+efi_x0+x,src,efi_pal);
	    if (first<0) first=x;
	    last=x+7;
	    put=TRUE;
	  }
	} else if (!same)
	  for (k=x;k<x+8;k++) {
	    c=src[k-x];
	    if (c!=TC_MARK)
	      c&=COLORS_NUM-1;
	    if (cache[k-x]!=c || c==TC_MARK && t[k]!=shown[k]) {
	      cache[k-x]=c;
	      if (c==TC_MARK) shown[k]=t[k];
	      if (first<0) first=k;
	      last=k;
	      put=TRUE;
	    }
	    if (c==TC_MARK) {
	      v=t[k];
	      if (!efi_fb->format)	//Red, green, blue in memory
		v=v>>16&0xFF|v&0xFF00|(v&0xFF)<<16;
	    } else
	      v=efi_pal[c];
	    x1=efi_cx[k+1];
	    for (i=efi_cx[k];i<x1;i++)
	      efi_line[i]=v;
	  }
	if (!put && first>=0) {
	  EfiFbPut(first,last,y);
	  first=-1;
	}
	src+=8;
	cache+=8;
	x+=8;
      }
    }
    if (first>=0) EfiFbPut(first,last,y);
  }
  ScrnDone;
}

public F64 efi_full_s=0;	//Seconds the last complete picture took: how fast this screen's memory is

U0 EfiFbUpdate()
{
  Bool full=Bt(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0);
  F64 t0=tS;
  EfiFbRows(0,GR_HEIGHT);
  if (full) efi_full_s=tS-t0;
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

#include "FbWc"

Bool EfiFbInit()
{//TRUE if the loader left a framebuffer we can use.
  CEfiFb *f=(mem_boot_base&0xFFFFFFFF)+offset(CKernel.mem_E820)-sizeof(CBinFile)+
	46*sizeof(CMemE820);
  U8 *wc;
  if (f->sig!='TEFI' || f->width<GR_WIDTH || f->height<GR_HEIGHT) return FALSE;
  EfiFbFit(f->width,f->height);
  efi_fb_base=MmioMap(f->fb(I64),f->pitch*f->height*4);
  if (!efi_fb_base) return FALSE;
  if (wc=FwStart(f->fb(I64),f->pitch*f->height*4)) efi_fb_base=wc;
  SysLog("Screen: write combining %s\n",fw_why);
  efi_cache=MAlloc(GR_WIDTH*GR_HEIGHT);
  efi_line=CAlloc(f->width*sizeof(U32));
  gr32=CAlloc(GR_WIDTH*GR_HEIGHT*sizeof(U32));
  gr32_shown=CAlloc(GR_WIDTH*GR_HEIGHT*sizeof(U32));
  gr32_dirty=CAlloc(GR_HEIGHT);
  EfiFbFlush;
  efi_fb=f;
  disp_fb.name="UEFI framebuffer";
  disp_fb.width=f->width;
  disp_fb.height=f->height;
  disp_fb.update=&EfiFbUpdate;
  disp_fb.rows=&EfiFbRows;
  disp_fb.flush=&EfiFbFlush;
  disp_fb.pal_set=&EfiFbPalSet;
  disp_fb.pal_get=&EfiFbPalGet;
  return TRUE;
}

public Bool Gr32On()
{//TRUE if the screen shows full colour.
  return disp_drv==&disp_fb && gr32;
}

#include "Gr32"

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

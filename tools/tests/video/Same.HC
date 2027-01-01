//Same.HC - is every dot on the screen the one it should be? For video_vm.py, in QEMU only: it reads the
//screen's memory, which is very slow on a real computer. It knows nothing of how GrDisp.HC writes.
U32 *vs_want=MAlloc(efi_fb->width*4);
I64 vs_x,vs_y,vs_got,vs_should,vs_checks=0;

Bool VsSame()
{//No turn for anyone in here
  I64 x,y,sx,sy,c,v,pw,ph,x0,y0,from,to;
  U32 *scr;
  //The same fit as in EfiFbFit, worked out again: the largest picture of this shape, in the middle
  ph=efi_fb->height;
  pw=ph*GR_WIDTH/GR_HEIGHT;
  if (pw>efi_fb->width) {
    pw=efi_fb->width;
    ph=pw*GR_HEIGHT/GR_WIDTH;
  }
  x0=(efi_fb->width-pw)/2;
  y0=(efi_fb->height-ph)/2;
  vs_checks++;
  for (y=-1;y<=GR_HEIGHT;y++) {
    MemSet(vs_want,0,efi_fb->width*4);
    if (y<0) {
      from=0;
      to=y0;
    } else if (y==GR_HEIGHT) {
      from=y0+ph;
      to=efi_fb->height;
    } else {
      from=y0+y*ph/GR_HEIGHT;
      to=y0+(y+1)*ph/GR_HEIGHT;
      for (x=0;x<GR_WIDTH;x++) {
	c=gr.dc2->body[y*gr.dc2->width_internal+x];
	if (c==0x80) {
	  v=gr32[y*GR_WIDTH+x];
	  if (!efi_fb->format) v=(v>>16&0xFF)|(v&0xFF00)|(v&0xFF)<<16;
	} else
	  v=efi_pal[c&15];
	for (sx=x0+x*pw/GR_WIDTH;sx<x0+(x+1)*pw/GR_WIDTH;sx++) vs_want[sx]=v;
      }
    }
    for (sy=from;sy<to;sy++) {
      scr=efi_fb_base+sy*efi_fb->pitch*4;
      if (MemCmp(scr,vs_want,efi_fb->width*4))
	for (sx=0;sx<efi_fb->width;sx++)
	  if (scr[sx]!=vs_want[sx]) {
	    vs_x=sx;
	    vs_y=sy;
	    vs_got=scr[sx];
	    vs_should=vs_want[sx];
	    return FALSE;
	  }
    }
  }
  return TRUE;
}

U0 VsChange(I64 what)
{//Something else in the picture
  I64 i,n,x,y,x1,y1,c,w=gr.dc2->width_internal;
  U8 *b=gr.dc2->body;
  x=RandU32%GR_WIDTH;
  y=RandU32%GR_HEIGHT;
  x1=MinI64(GR_WIDTH,x+1+RandU32%200);
  y1=MinI64(GR_HEIGHT,y+1+RandU32%100);
  c=RandU16&15;
  switch (what) {
    case 0:	//A box
      for (;y<y1;y++) MemSet(b+y*w+x,c,x1-x);
      break;
    case 1:	//Single dots
      for (i=0;i<300;i++) b[RandU32%GR_HEIGHT*w+RandU32%GR_WIDTH]=RandU16&15;
      break;
    case 2:	//Anything a program could leave there, also bits that don't count, and the mark
      for (;y<y1;y++) for (i=x;i<x1;i++) b[y*w+i]=RandU16;
      for (i=0;i<GR_HEIGHT;i++) gr32_dirty[i]=1;
      break;
    case 3:	//Full colour
      for (;y<y1;y++) {
	for (i=x;i<x1;i++) {
	  b[y*w+i]=0x80;
	  gr32[y*GR_WIDTH+i]=RandU32&0xFFFFFF;
	}
	gr32_dirty[y]=1;
      }
      break;
    case 4:	//Another colour where there is full colour already, one dot here and there
      for (i=0;i<2000;i++) {
	n=RandU32%(GR_WIDTH*GR_HEIGHT);
	gr32[n]=RandU32&0xFFFFFF;
	gr32_dirty[n/GR_WIDTH]=1;
      }
      break;
    case 5:	//The first and last dots of rows
      for (i=y;i<y1;i++) b[i*w]=b[i*w+GR_WIDTH-1]=c;
      break;
    case 6:	//Nothing
      break;
    case 7:	//A whole row, and every second dot of another
      MemSet(b+y*w,c,GR_WIDTH);
      y=GR_HEIGHT-1-y;
      for (i=0;i<GR_WIDTH;i+=2) b[y*w+i]=c;
      break;
  }
}

U0 VsSay(U8 *name,I64 bad)
{
  "%s: %d wrong of %d",name,bad,vs_checks;
  if (bad) ", last at %d,%d: %X, should be %X",vs_x,vs_y,vs_got,vs_should;
  "\n";
  vs_checks=0;
}

U0 VsRandom(I64 rounds)
{
  I64 i,k,bad=0,r0;
  for (i=0;i<rounds;i++) {
    for (k=RandU16%3;k>=0;k--) VsChange(RandU16%8);
    if (i%11==5) VGAFlush;
    if (i%5==4) {	//In pieces, as the pointer does it
      r0=RandU32%GR_HEIGHT;
      (*disp_drv->rows)(r0,GR_HEIGHT);
      (*disp_drv->rows)(0,r0);
    } else
      (*disp_drv->update)();
    if (!VsSame) bad++;
    if (i%7==6) Sleep(40);	//The window manager paints the real picture again
  }
  VsSay("random",bad);
}

U0 VsLook(I64 *bad)
{//The picture as the window manager left it
  do Yield;
  while (Bt(&sys_semas[SEMA_REFRESH_IN_PROGRESS],0));
  if (!VsSame) *bad+=1;
}

U0 VsDesktop()
{//The pointer, windows that open, move and close, and a program that ends
  I64 i,bad=0,moves=wm_ptr_moves;
  CTask *t;
  for (i=0;i<150;i++) {
    MsSet(RandU32%GR_WIDTH,RandU32%GR_HEIGHT);
    Sleep(RandU16%30);
    VsLook(&bad);
  }
  "moved between two pictures: %d\n",wm_ptr_moves-moves;
  VsSay("pointer",bad);
  bad=0;
  for (i=0;i<8;i++) {
    t=User("WinTallNew;DocMax;Dir(\"C:/System\");\n");
    Sleep(300);
    VsLook(&bad);
    WinHorz(5+i,45+i,t);
    Sleep(60);
    VsLook(&bad);
    Kill(t);
    Sleep(200);
    VsLook(&bad);
  }
  VsSay("windows",bad);
}

U0 VsHold(I64 ms)
{//Nothing else runs on this processor, so the picture stays
  I64 t=cnts.jiffies+ms;
  while (cnts.jiffies<t) PAUSE
}

U0 VsTwice()
{//For two pictures from outside: as it is, and with everything written again
  VsHold(2500);
  VGAFlush;
  (*disp_drv->update)();
  VsHold(3500);
}
;

U0 EfiFbUpdate2()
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


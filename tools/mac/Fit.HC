I32 fit_cx[GR_WIDTH+1],fit_ry[GR_HEIGHT+1];
U0 FitUpdate()
{
  I64 x,y,i,j,c,y0,y1,x0,x1,pitch=efi_fb->pitch*4;
  U8 *src,*cache=efi_cache,*row;
  U32 v,*p;
  if (LBtr(&sys_semas[SEMA_FLUSH_VGA_IMAGE],0))
    EfiFbFlush;
  for (y=0;y<GR_HEIGHT;y++) {
    src=gr.dc2->body+y*gr.dc2->width_internal;
    y0=fit_ry[y];
    y1=fit_ry[y+1];
    row=efi_fb_base+y0*pitch;
    for (x=0;x<GR_WIDTH;x++) {
      c=*src++&(COLORS_NUM-1);
      if (*cache!=c) {
	*cache=c;
	v=efi_pal[c];
	x0=fit_cx[x];
	x1=fit_cx[x+1];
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
U0 FitOn()
{
  I64 i,sw=efi_fb->width,sh=efi_fb->height,w,h,x0,y0;
  h=sh;
  w=sh*GR_WIDTH/GR_HEIGHT;
  if (w>sw) {
    w=sw;
    h=sw*GR_HEIGHT/GR_WIDTH;
  }
  x0=(sw-w)/2;
  y0=(sh-h)/2;
  for (i=0;i<=GR_WIDTH;i++)
    fit_cx[i]=x0+i*w/GR_WIDTH;
  for (i=0;i<=GR_HEIGHT;i++)
    fit_ry[i]=y0+i*h/GR_HEIGHT;
  MemSetU32(efi_fb_base,0,efi_fb->pitch*sh);
  EfiFbFlush;
  disp_fb.update=&FitUpdate;
}
FitOn;

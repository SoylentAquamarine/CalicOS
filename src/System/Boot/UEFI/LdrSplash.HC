// CalicOS loader: the start-up picture for menu choice 1.
//
// It hides the text, which goes on in the log. A key, a held Shift key or
// 30 seconds bring the text back. If anything is missing (GOP, a timer) the
// text simply stays. Needs SplashArt.HC.
#define SPLASH_W        240
#define SPLASH_H        207
#define SPLASH_CHARS    33 //"press a key to watch the start-up"
#define EVT_TIMER_SIGNAL 0x80000200 //EVT_TIMER|EVT_NOTIFY_SIGNAL
#define TPL_CALLBACK    8
#define TIMER_PERIODIC  1

U64i LdrWatchWanted()
{//1 if a key was pressed or a Shift key is held. Takes the key.
  CLdr *l=LDR;
  CEfiTextIn *in=l->st->ConIn;
  CEfiInputKey key;
  CEfiKeyData data;
  if (l->key_ex) {
    LdrFill(&data,0,sizeof(CEfiKeyData));
    if (!(*l->key_ex->read)(l->key_ex,&data))
      return 1;
    // Bit 31: the shift state is valid. Bits 0 and 1: right and left Shift.
    if (data.shift&0x80000000 && data.shift&3)
      return 1;
  }
  return !(*in->ReadKeyStroke)(in,&key);
}

U0 efiapi LdrSplashPoll(EFI_EVENT event,U8 *context)
{//Called by the firmware ten times a second while the picture is there.
  CLdr *l=LDR;
  if (l->covered) {
    l->ticks++;
    if (l->ticks>=300)
      LdrReveal;
    else if (LdrWatchWanted)
      LdrReveal;
  }
}

U32i LdrPixel(U32i rgb,U64i format)
{//0xRRGGBB for the framebuffer: format 1 has blue in the low byte, 0 red.
  if (format)
    return rgb;
  return (rgb&0xFF00)|((rgb&255)<<16)|(rgb>>16);
}

U0 LdrSplashDraw()
{
  CLdr *l=LDR;
  CLdrEfiInfo *f=&l->inf;
  U32i *fb=f->fb,*run=SPLASH_ART,color,*line;
  U8 *glyph=SPLASH_PROMPT;
  U64i w=f->width,h=f->height,p=f->pitch,scale=1,i,j,k,n,x,y,x0,y0,pos=0;
  if (h>=800 && w>=800)
    scale=2;
  color=LdrPixel(0xFFF6E7,f->format);
  n=p*h;
  for (i=0;i<n;i++)
    fb[i]=color;
  // The picture: runs with the length in the high byte, RGB below it.
  x0=(w-SPLASH_W*scale)/2;
  y0=(h-SPLASH_H*scale)/2;
  while (pos<SPLASH_W*SPLASH_H) {
    color=LdrPixel(*run&0xFFFFFF,f->format);
    for (n=*run>>24;n;n--) {
      x=x0+(pos%SPLASH_W)*scale;
      y=y0+(pos/SPLASH_W)*scale;
      for (j=0;j<scale;j++) {
        line=fb+(y+j)*p+x;
        for (k=0;k<scale;k++)
          line[k]=color;
      }
      pos++;
    }
    run++;
  }
  // The line below it, 8x16 glyphs with the leftmost pixel in bit 7.
  color=LdrPixel(0x2B2B2E,f->format);
  x0=(w-SPLASH_CHARS*8*scale)/2;
  y0=h-36*scale;
  for (i=0;i<SPLASH_CHARS;i++)
    for (y=0;y<16*scale;y++)
      for (x=0;x<8*scale;x++)
        if (glyph[i*16+y/scale]&(128>>(x/scale)))
          fb[(y0+y)*p+x0+i*8*scale+x]=color;
}

U0 LdrSplash()
{//Cover the screen, if that is safe and nobody asked for the text.
  CLdr *l=LDR;
  CLdrEfiInfo *f=&l->inf;
  U64i pixels=f->pitch;
  U0 efiapi (*poll)(EFI_EVENT event,U8 *context);
  pixels*=f->height;
  // The framebuffer must be below 4 GB, all of it.
  if (!f->sig || !f->fb || f->pitch<f->width || f->fb>=0x100000000)
    return;
  if (pixels>(0x100000000-f->fb)/4)
    return;
  if ((*l->bs->HandleProtocol)(l->st->ConsoleInHandle,EFI_GUID_TEXT_IN_EX,
        &l->key_ex))
    l->key_ex=0;
  if (LdrWatchWanted)
    return;
  poll=&LdrSplashPoll;
  if ((*l->bs->CreateEvent)(EVT_TIMER_SIGNAL,TPL_CALLBACK,poll,0,&l->timer)) {
    l->timer=0;
    return;
  }
  if ((*l->bs->SetTimer)(l->timer,TIMER_PERIODIC,1000000)) //In 100 ns: 0.1 s
    return;
  LdrSplashDraw;
  l->covered=1;
}

U0 LdrSplashEnd()
{//Before leaving boot services: no callback may come after this. A last look
 //at the keyboard, then tell the kernel whether the picture is still there.
  CLdr *l=LDR;
  if (l->timer) {
    (*l->bs->CloseEvent)(l->timer);
    l->timer=0;
  }
  LdrSplashPoll(0,0);
  if (l->covered)
    l->inf.mode|=LDRm_SPLASH;
}

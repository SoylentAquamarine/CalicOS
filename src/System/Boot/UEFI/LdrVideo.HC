// CalicOS loader: which screen size to use, and the GOP framebuffer.
//
// \VIDEO.TXT (optional): "1440x900" asks for that size, "scaled" keeps
// 640x480 drawing enlarged to the screen, "1920x1080/2" asks for that size with
// everything twice as large. Without it: the screen's own size (LdrOwn.HC). \VIDEONEW.TXT is a size to try
// once: it is read and deleted, and the system asks whether to keep it. If
// the screen never comes up the next start uses \VIDEO.TXT again.
#define LDR_NO_MODE     0xFFFFFFFF

U64i LdrIsDigit(U64i c)
{
  return '0'<=c && c<='9';
}

U0 LdrVideoParse(U8 *b)
{//B ends with a zero. Anything else than the two forms is ignored.
  CLdr *l=LDR;
  U32i w=0,h=0;
  if (*b=='s')
    l->want_scaled=1;
  else {
    while (LdrIsDigit(*b)) {
      w=w*10+*b-'0';
      b++;
    }
    if (*b=='x') {
      b++;
      while (LdrIsDigit(*b)) {
        h=h*10+*b-'0';
        b++;
      }
      if (w>=640 && h>=480) {
        l->want_w=w;
        l->want_h=h;
        if (*b=='/' && b[1]=='2' && w>=1280 && h>=960)
          l->draw_div=2;
      }
    }
  }
}

U0 LdrVideoRead()
{
  CLdr *l=LDR;
  CEfiFile *f;
  U8 b[32];
  U64i n=31,s;
  if (l->video_forced)
    return;
  if (!l->no_trials && !LdrOpen(&f,L"\\VIDEONEW.TXT",EFI_FILE_RW)) {
    if ((*f->Read)(f,&n,b))
      n=0;
    if (!(*f->Delete)(f))
      l->want_trial=1;
  }
  if (!l->want_trial) {
    // Also when it is still there: a bad size would be tried forever.
    n=31;
    s=LdrOpen(&f,L"\\VIDEO.TXT",EFI_FILE_READ);
    if (s==EFI_NOT_FOUND)
      l->want_own=l->own_ok;
    if (s)
      return;
    if ((*f->Read)(f,&n,b))
      n=0;
    (*f->Close)(f);
  }
  b[n]=0;
  LdrVideoParse(b);
}

U64i LdrModeInfo(CEfiGop *g,U64i m,CEfiGopInfo **mi)
{//1 if the firmware describes mode M.
  U64i n;
  return !(*g->QueryMode)(g,m,&n,mi);
}

U0 LdrModeList(CEfiGop *g)
{
  CEfiGopInfo *mi;
  U64i m;
  LdrPuts(L"GOP modes (current ");
  LdrPutDec(g->Mode->Mode);
  LdrPuts(L"):");
  for (m=0;m<g->Mode->MaxMode && m<40;m++)
    if (LdrModeInfo(g,m,&mi)) {
      LdrPuts(L" ");
      LdrPutDec(mi->HorizontalResolution);
      LdrPuts(L"x");
      LdrPutDec(mi->VerticalResolution);
      LdrPuts(L"/");
      LdrPutDec(mi->PixelFormat);
    }
  LdrPuts(L"\n");
}

#include "::/System/Boot/UEFI/LdrOwn.HC"

U64i LdrModePick(CEfiGop *g)
{//The mode to set, or LDR_NO_MODE to leave the current one.
 //Only formats 0 (RGBX) and 1 (BGRX): the kernel draws in no others.
  CLdr *l=LDR;
  CEfiGopInfo *mi;
  U64i m,best=LDR_NO_MODE,area=0xFFFFFFFFFFFFFFFF,a;
  if (l->want_own)
    best=LdrOwnPick(g);
  if (best!=LDR_NO_MODE)
    return best;
  if (l->want_w) {
    // The smallest mode that holds the size asked for. The kernel draws at
    // that size and enlarges the picture.
    for (m=0;m<g->Mode->MaxMode;m++)
      if (LdrModeInfo(g,m,&mi)) {
        a=mi->HorizontalResolution;
        a*=mi->VerticalResolution;
        if (mi->PixelFormat<=1 && mi->HorizontalResolution>=l->want_w &&
              mi->VerticalResolution>=l->want_h && a<area) {
          best=m;
          area=a;
        }
      }
  } else
    for (m=0;m<g->Mode->MaxMode && best==LDR_NO_MODE;m++)
      if (LdrModeInfo(g,m,&mi))
        if (mi->PixelFormat<=1 && mi->HorizontalResolution==640 &&
              mi->VerticalResolution==480)
          best=m;
  return best;
}

U0 LdrVideoSet()
{//Fill l->inf. Its sig stays 0 if the kernel can't draw through GOP.
  CLdr *l=LDR;
  CLdrEfiInfo *inf=&l->inf;
  CEfiGop *g;
  CEfiGopInfo *mi;
  U64i best;
  LdrFill(inf,0,sizeof(CLdrEfiInfo));
  if ((*l->bs->LocateProtocol)(EFI_GUID_GOP,0,&g)) {
    LdrPuts(L"No GOP framebuffer.\n");
    return;
  }
  LdrModeList(g);
  best=LdrModePick(g);
  if (best!=LDR_NO_MODE && best!=g->Mode->Mode)
    //On failure the current mode is still described
    if ((*g->SetMode)(g,best) && l->want_own) {
      LdrPuts(L"That size failed.\n");
      l->want_own=0;
      l->want_w=0;
      l->want_h=0;
      l->draw_div=0;
      best=LdrModePick(g); //640x480, as when a size can't be known
      if (best!=LDR_NO_MODE && best!=g->Mode->Mode)
        (*g->SetMode)(g,best);
    }
  mi=g->Mode->Info;
  if (mi->PixelFormat>1 || mi->HorizontalResolution<640 ||
        mi->VerticalResolution<480) {
    LdrPuts(L"GOP mode not usable.\n");
    return;
  }
  inf->sig=LDR_SIG;
  if (l->want_scaled)
    inf->mode|=LDRm_SCALED;
  if (l->want_trial)
    inf->mode|=LDRm_TRIAL;
  inf->draw_w=l->want_w;
  inf->draw_h=l->want_h;
  if (l->draw_div) {
    inf->draw_w=l->want_w/l->draw_div;
    inf->draw_h=l->want_h/l->draw_div;
  }
  inf->fb=g->Mode->FrameBufferBase;
  inf->width=mi->HorizontalResolution;
  inf->height=mi->VerticalResolution;
  inf->pitch=mi->PixelsPerScanLine; //In pixels, can be more than the width
  inf->format=mi->PixelFormat;
  LdrPuts(L"Using ");
  LdrPutDec(inf->width);
  LdrPuts(L"x");
  LdrPutDec(inf->height);
  LdrPuts(L" pitch ");
  LdrPutDec(inf->pitch);
  LdrPuts(L" format ");
  LdrPutDec(inf->format);
  LdrPuts(L" at ");
  LdrPutHex(inf->fb);
  LdrPuts(L"\n");
}

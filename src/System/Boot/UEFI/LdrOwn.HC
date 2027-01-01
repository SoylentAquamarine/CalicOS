// CalicOS loader: the screen's own size, used when nobody has chosen one: no
// \VIDEO.TXT, and number 1 in the menu.
//
// The monitor says which size it is made for, in its EDID. The firmware passes
// that on in one of two protocols, or not at all. Then the size that the
// firmware itself had set when it started the loader is the best hint: it may
// be smaller than the screen's own, but a picture was there.
#define LDR_OWN_MAX_W   1920 //GrSizeInit in the kernel draws no larger picture
#define LDR_OWN_MAX_H   1200
#define LDR_EDID_TIMING 54   //The first timing is the size the monitor prefers

class CEfiEdid
{//EFI_EDID_ACTIVE_PROTOCOL and EFI_EDID_DISCOVERED_PROTOCOL
  U32i size,pad;
  U8 *edid;
};

asm {
        ALIGN   8,0
EFI_GUID_EDID_ACTIVE::
        DU32    0xBD8C1056;
        DU16    0x9F36,0x44EC;
        DU8     0x92,0xA8,0xA6,0x33,0x7F,0x81,0x79,0x86;
EFI_GUID_EDID_FOUND::
        DU32    0x1C0C34F6;
        DU16    0xD380,0x41FA;
        DU8     0xA0,0x49,0x8A,0xD0,0x6C,0x1A,0x66,0xAA;
}

U0 LdrOwnHint()
{//First thing in the loader, before anything can change the mode.
  CLdr *l=LDR;
  CEfiGop *g;
  CEfiGopInfo *mi;
  if (!(*l->bs->LocateProtocol)(EFI_GUID_GOP,0,&g)) {
    mi=g->Mode->Info;
    if (mi) {
      l->own_w=mi->HorizontalResolution;
      l->own_h=mi->VerticalResolution;
    }
  }
}

U64i LdrEdidSize(CEfiEdid *e,U32i *w,U32i *h)
{//1 if these are sound data of a monitor with a usable size.
  U8 *b=e->edid,*t;
  U64i i,sum=0;
  if (e->size<128 || !b)
    return 0;
  for (i=0;i<128;i++)
    sum+=b[i];
  if (sum&255 || b[0] || b[7])
    return 0;
  for (i=1;i<7;i++)
    if (b[i]!=0xFF)
      return 0;
  t=b+LDR_EDID_TIMING;
  if (!t[0] && !t[1]) //No timing but a text
    return 0;
  if (t[17]&0x80) //Interlaced: half the height
    return 0;
  *w=t[2]+((t[4]&0xF0)<<4);
  *h=t[5]+((t[7]&0xF0)<<4);
  return *w>=640 && *h>=480;
}

U64i LdrEdidOf(EFI_HANDLE handle,U32i *w,U32i *h)
{
  CLdr *l=LDR;
  CEfiEdid *e;
  if (!(*l->bs->HandleProtocol)(handle,EFI_GUID_EDID_ACTIVE,&e))
    if (LdrEdidSize(e,w,h))
      return 1;
  if (!(*l->bs->HandleProtocol)(handle,EFI_GUID_EDID_FOUND,&e))
    if (LdrEdidSize(e,w,h))
      return 1;
  return 0;
}

U0 LdrOwnMonitor(CEfiGop *g)
{//Put the monitor's size over the hint. The monitor of the screen we draw on
 //counts. Some firmware gives us a screen that stands for all of them and has
 //no monitor itself: then the only monitor there is. With two, none.
  CLdr *l=LDR;
  EFI_HANDLE *list;
  CEfiGop *of;
  U64i n=0,i,found=0,done=0;
  U32i w=0,h=0,w1,h1;
  if ((*l->bs->LocateHandleBuffer)(2,EFI_GUID_GOP,0,&n,&list)) //2: by protocol
    return;
  for (i=0;i<n && !done;i++)
    if (LdrEdidOf(list[i],&w1,&h1)) {
      found++;
      w=w1;
      h=h1;
      if (!(*l->bs->HandleProtocol)(list[i],EFI_GUID_GOP,&of))
        if (of==g)
          done=1;
    }
  (*l->bs->FreePool)(list);
  if (done || found==1) {
    l->own_w=w;
    l->own_h=h;
    l->own_edid=1;
  }
}

U64i LdrOwnPick(CEfiGop *g)
{//The mode for the screen's own size, or LDR_NO_MODE. A screen larger than the
 //largest picture gets the largest smaller mode of its shape: the monitor
 //enlarges that, and there is less to draw. If there is none, its own mode
 //with a picture of half the size, or a third, drawn larger.
  CLdr *l=LDR;
  CEfiGopInfo *mi;
  U64i m,w,h,best=LDR_NO_MODE,area=0,own=LDR_NO_MODE,x,y,d;
  LdrOwnMonitor(g);
  w=l->own_w;
  h=l->own_h;
  if (w<640 || h<480)
    return LDR_NO_MODE;
  LdrPuts(L"Screen's own size ");
  LdrPutDec(w);
  LdrPuts(L"x");
  LdrPutDec(h);
  if (l->own_edid)
    LdrPuts(L", from the monitor\n");
  else
    LdrPuts(L", from the firmware\n");
  for (m=0;m<g->Mode->MaxMode;m++)
    if (LdrModeInfo(g,m,&mi)) {
      x=mi->HorizontalResolution;
      y=mi->VerticalResolution;
      if (mi->PixelFormat<=1 && x>=640 && y>=480 && x<=w && y<=h) {
        if (x==w && y==h && own==LDR_NO_MODE)
          own=m;
        d=x*h;
        if (d>y*w)
          d=d-y*w;
        else
          d=y*w-d;
        // The same shape, give or take a hundredth: 1366x768 is 16:9 too
        if (x<=LDR_OWN_MAX_W && y<=LDR_OWN_MAX_H && d*100<=y*w && x*y>area) {
          best=m;
          area=x*y;
        }
      }
    }
  if (own!=LDR_NO_MODE) {
    if (w<=LDR_OWN_MAX_W && h<=LDR_OWN_MAX_H)
      return own;
    if (best==LDR_NO_MODE) {
      d=2;
      while (w/d>LDR_OWN_MAX_W || h/d>LDR_OWN_MAX_H)
        d++;
      if (w/d>=640 && h/d>=480) {
        l->want_w=w;
        l->want_h=h;
        l->draw_div=d;
        best=own;
      }
    }
  }
  return best;
}

// CalicOS loader: the screen's own size, used when nobody has chosen one: no
// \VIDEO.TXT, and number 1 in the menu.
//
// The monitor says which size it is made for, in its EDID. The firmware passes
// that on in one of two protocols, or not at all. Then the size that the
// firmware itself had set when it started the loader is the best hint: it may
// be smaller than the screen's own, but a picture was there.
//
// A large picture on slow screen memory makes a computer hard to use. So the
// loader measures, and a size is taken only if all of it can be written in
// LDR_OWN_TIME. If not even a smaller one can, it is 640x480. A whole new picture
// is rare, only what changes is written. And this is the time without write
// combining, which the kernel switches on later (Adam/Gr/FbWc.HC). The HP:
// 3840x2160 about 70 ms here, 9 ms with it (1 January 2027).
#define LDR_OWN_MAX_W   1920 //GrSizeInit in the kernel draws no larger picture
#define LDR_OWN_MAX_H   1200
#define LDR_OWN_TIME    100  //Milliseconds one full picture may take
#define LDR_OWN_TRY     65536 //Dots written to find out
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

U64i LdrOwnDots(CEfiGop *g)
{//How many dots can be written in LDR_OWN_TIME? 0 if that can't be measured.
 //The kernel leaves it to the processor's range registers how the screen is
 //written, and so does the firmware: what is fast here is fast there.
 //It paints over the top of the menu, which goes away next anyway.
  CLdr *l=LDR;
  CLdrCalls *c=l->calls;
  U64i t0,t1,t2,ms,at=g->Mode->FrameBufferBase,color=0x00FFF6E700FFF6E7;
  if (!at || at&7 || g->Mode->FrameBufferSize<LDR_OWN_TRY*4 ||
        g->Mode->Info->PixelFormat>2)
    return 0;
  if (!g->Mode->Info->PixelFormat)
    color=0x00E7F6FF00E7F6FF;
  t0=(*c->ticks)();
  (*l->bs->Stall)(2000);
  t1=(*c->ticks)();
  ms=(t1-t0)/2; //Ticks in a millisecond
  (*c->fill8)(at,LDR_OWN_TRY/2,color);
  t2=(*c->ticks)();
  if (!ms || t2<=t1 || t1<=t0)
    return 0;
  return LDR_OWN_TRY*LDR_OWN_TIME*ms/(t2-t1);
}

U64i LdrOwnPick(CEfiGop *g)
{//The mode for the screen's own size, or LDR_NO_MODE. In this order, each only
 //if it is fast enough:
 // 1. the screen's own size, if CalicOS can draw that large a picture
 // 2. the largest smaller mode of the same shape: the monitor enlarges it
 // 3. its own mode with a picture of half the size, or a third, drawn larger
 // 4. the largest smaller mode of any shape, such as 640x480 has too
  CLdr *l=LDR;
  CEfiGopInfo *mi;
  U64i m,w,h,x,y,d,dots,own=LDR_NO_MODE,same=LDR_NO_MODE,any=LDR_NO_MODE,
        same_area=0,any_area=0;
  LdrOwnMonitor(g);
  w=l->own_w;
  h=l->own_h;
  if (w<640 || h<480)
    return LDR_NO_MODE;
  dots=LdrOwnDots(g);
  LdrPuts(L"Screen's own size ");
  LdrPutDec(w);
  LdrPuts(L"x");
  LdrPutDec(h);
  if (l->own_edid)
    LdrPuts(L", from the monitor; ");
  else
    LdrPuts(L", from the firmware; ");
  LdrPutDec(dots/1000);
  LdrPuts(L" thousand dots in ");
  LdrPutDec(LDR_OWN_TIME);
  LdrPuts(L" ms\n");
  for (m=0;m<g->Mode->MaxMode;m++)
    if (LdrModeInfo(g,m,&mi)) {
      x=mi->HorizontalResolution;
      y=mi->VerticalResolution;
      if (mi->PixelFormat<=1 && x>=640 && y>=480 && x<=w && y<=h &&
            x*y<=dots) {
        if (x==w && y==h && own==LDR_NO_MODE)
          own=m;
        if (x<=LDR_OWN_MAX_W && y<=LDR_OWN_MAX_H) {
          d=x*h;
          if (d>y*w)
            d=d-y*w;
          else
            d=y*w-d;
          // The same shape, give or take a hundredth: 1366x768 is 16:9 too
          if (d*100<=y*w && x*y>same_area) {
            same=m;
            same_area=x*y;
          }
          if (x*y>any_area) {
            any=m;
            any_area=x*y;
          }
        }
      }
    }
  if (own!=LDR_NO_MODE && w<=LDR_OWN_MAX_W && h<=LDR_OWN_MAX_H)
    return own;
  if (same!=LDR_NO_MODE)
    return same;
  if (own!=LDR_NO_MODE) {
    d=2;
    while (w/d>LDR_OWN_MAX_W || h/d>LDR_OWN_MAX_H)
      d++;
    if (w/d>=640 && h/d>=480) {
      l->want_w=w;
      l->want_h=h;
      l->draw_div=d;
      return own;
    }
  }
  return any;
}

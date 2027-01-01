// CalicOS loader: leave the firmware and start the kernel.
//
// Order matters. Everything that can fail is done and checked first, with the
// firmware still there to show a message. LdrExit is the border: after it no
// firmware call, so no text either, only squares drawn in the framebuffer.
#define LDR_STACK_BELOW 0x10000 //How much stack we may use below stack_at
#define LDR_STACK_ABOVE 0x1000
#define LDR_EXIT_TRIES  4
#define LDR_WHITE       0xFFFFFF
#define LDR_GREEN       0x00FF00
#define LDR_RED         0xFF0000

U64i LdrInLow(U64i lo,U64i hi)
{//1 if some of LO to HI is in the memory the kernel wants zeroed.
  return lo<LDR_LOW_CLEAR_END && hi>LDR_LOW_CLEAR;
}

CHAR16 *LdrPlacesCheck()
{//The loader works on until its last instruction, so none of its memory may be
 //cleared or written over before that. LdrMapAlloc and LdrKernelRead have
 //looked at their own buffers. Returns like LdrKernelRead.
  CLdr *l=LDR;
  U64i stack=l->stack_at-LDR_STACK_BELOW;
  l->bad=l->self_lo;
  if (LdrInLow(l->self_lo,l->self_hi))
    return L"loader image in low 16 MB";
  // The kernel is copied to low memory only if it couldn't be read there.
  // Otherwise that memory is ours already, so nothing else is in it.
  if (l->staged && l->self_lo<LDR_LOW_END)
    return L"loader image below 0x97000";
  l->bad=l->stack_at;
  if (l->stack_at<LDR_STACK_BELOW ||
        LdrInLow(stack,l->stack_at+LDR_STACK_ABOVE))
    return L"loader stack in low 16 MB";
  if (l->staged && stack<LDR_LOW_END)
    return L"loader stack below 0x97000";
  l->bad=l->map;
  if (l->staged && l->map<LDR_LOW_END)
    return L"map buffer below 0x97000";
  return 0;
}

U64i LdrTop()
{//End of all memory we use after leaving, at least 4 GB. Devices are below 4 GB.
  CLdr *l=LDR;
  CLdrEfiInfo *f=&l->inf;
  U64i top=0x100000000,e;
  if (l->self_hi>top)
    top=l->self_hi;
  e=l->stack_at+LDR_STACK_ABOVE;
  if (e>top)
    top=e;
  e=l->map+l->map_cap;
  if (e>top)
    top=e;
  e=l->kernel_at+l->kernel_size;
  if (e>top)
    top=e;
  if (f->sig) {
    e=f->pitch;
    e*=f->height;
    e=f->fb+e*4;
    if (e>top)
      top=e;
  }
  return top;
}

CHAR16 *LdrTablesBuild(U64i top)
{//Page tables of our own: every address up to TOP is itself. The firmware's may
 //be in the memory that is cleared, seen as a reset on a 2009 MacBook Pro.
 //2 MB pages, as not every processor has 1 GB ones. Returns like LdrKernelRead.
  CLdr *l=LDR;
  U64i gb=top>>30,at=0xFFFFFFFF,s,i,*pml4,*pdpt,*pd;
  if (top&0x3FFFFFFF)
    gb++;
  if (gb<4)
    gb=4;
  l->bad=top;
  if (gb>512) //One entry of the top table. The C loader would go on and crash
    return L"memory above 512 GB";
  if (s=(*l->bs->AllocatePages)(EFI_ALLOCATE_MAX,EFI_LOADER_DATA,2+gb,&at)) {
    l->bad=s;
    return L"page tables";
  }
  l->bad=at;
  if (LdrInLow(at,at+(2+gb)*4096))
    return L"page tables in low 16 MB";
  if (l->staged && at<LDR_LOW_END)
    return L"page tables below 0x97000";
  pml4=at;
  pdpt=pml4+512;
  pd=pdpt+512;
  LdrFill(pml4,0,(2+gb)*4096);
  pml4[0]=pdpt(U64i)|3; //Present, writable
  for (i=0;i<gb;i++)
    pdpt[i]=(pd+i*512)(U64i)|3;
  for (i=0;i<gb*512;i++)
    pd[i]=(i<<21)|0x83; //The same, and 2 MB
  l->tables=at;
  return 0;
}

U0 LdrMark(U64i slot,U32i rgb)
{//A square of 24x24 at the top right, SLOT 0 outermost. For computers that show
 //nothing else.
  CLdr *l=LDR;
  CLdrEfiInfo *f=&l->inf;
  U32i *fb=f->fb;
  U64i x,y,at,color=LdrPixel(rgb,f->format);
  if (!f->sig || f->width<64+slot*32)
    return;
  for (y=16;y<40;y++) {
    at=y*f->pitch+f->width-40-slot*32;
    for (x=0;x<24;x++)
      fb[at+x]=color;
  }
}

U0 LdrMarkText(U64i slot,U32i rgb)
{//A mark for the text screen. The start-up picture stays as it is.
  if (!LDR->covered)
    LdrMark(slot,rgb);
}

U0 LdrExit()
{//Leave the firmware. It refuses if its memory map has changed since we got it,
 //as a timer of its own can do at any time: then get it again. After the first
 //try only these two calls are allowed, so there is no way back and no text.
  CLdr *l=LDR;
  U64i i,s;
  for (i=0;i<LDR_EXIT_TRIES;i++) {
    if (s=LdrMapGet) {
      if (!i)
        LdrFail(L"memory map",s);
      i=LDR_EXIT_TRIES;
    } else if (!(*l->bs->ExitBootServices)(l->image,l->map_key))
      return;
  }
  LdrMark(0,LDR_RED); //Also over the picture: nothing else will be seen
  (*l->calls->halt)();
}

// PCI configuration through ports CF8 and CFC, which every PC has.
#define LDR_PCI_ADDR    0xCF8
#define LDR_PCI_DATA    0xCFC

U32i LdrPciAddr(U64i b,U64i d,U64i f,U64i o)
{
  return 0x80000000|(b<<16)|(d<<11)|(f<<8)|(o&0xFC);
}

U32i LdrPciRead(U64i b,U64i d,U64i f,U64i o)
{
  CLdrCalls *calls=LDR->calls;
  (*calls->out32)(LDR_PCI_ADDR,LdrPciAddr(b,d,f,o));
  return (*calls->in32)(LDR_PCI_DATA);
}

U0 LdrPciWrite(U64i b,U64i d,U64i f,U64i o,U32i v)
{
  CLdrCalls *calls=LDR->calls;
  (*calls->out32)(LDR_PCI_ADDR,LdrPciAddr(b,d,f,o));
  (*calls->out32)(LDR_PCI_DATA,v);
}

U0 LdrDmaOff()
{//Older firmware, Apple's too, leaves USB 1.1 and 2.0 controllers and NVIDIA's
 //network chip running. They would write into memory the kernel uses. Turn off
 //their bus mastering. The kernel's drivers turn it on again.
 //xHCI and Realtek's chips (they have a management function) are left alone.
  U64i b,d,f,id,vendor,kind;
  for (b=0;b<256;b++)
    for (d=0;d<32;d++)
      for (f=0;f<8;f++) {
        id=LdrPciRead(b,d,f,0);
        vendor=id&0xFFFF;
        if (vendor!=0xFFFF && vendor!=0x10EC) {
          kind=LdrPciRead(b,d,f,8)>>8;
          // UHCI, OHCI, EHCI. The upper half of the command register is the
          // status: zeros there change nothing.
          if (kind==0x0C0300 || kind==0x0C0310 || kind==0x0C0320 ||
                vendor==0x10DE && kind>>8==0x0200)
            LdrPciWrite(b,d,f,4,LdrPciRead(b,d,f,4)&0xFFFB);
        }
      }
}

// The watchdog in AMD's chipset, as in tools/hp/Wdt.HC. Control register bits:
// 0 run, 1 fired (write 1 to clear), 2 power off instead of reset, 3 disabled
// by the firmware, 7 start counting. The count in seconds is in the next one.
#define LDR_DOG         0xFEB00000
#define LDR_DOG_SMBUS   0x790B1022 //Device 0:14.0 on computers that have it

// The watchdog in Intel's chipsets (TCO), 16-bit ports. Counts in steps of 0.6 s, twice: the
// first time it only says so, the second time it resets. System/StartUp/SlotWatch.HC stops it.
#define LDR_TCO_RLD     0x00
#define LDR_TCO_STS1    0x04
#define LDR_TCO_STS2    0x06
#define LDR_TCO_CNT     0x08
#define LDR_TCO_TMR     0x12
#define LDR_TCO_HALT    0x800
#define LDR_TCO_KEEP    0xFEFF //Bit 8 is cleared by writing 1: don't

U64i LdrTcoFind()
{//Its port, 0 if there is none or it can't reset. It is halted then.
  CLdrCalls *calls=LDR->calls;
  U64i at,v;
  U32i r;
  if ((LdrPciRead(0,31,4,0)&0xFFFF)==0x8086 && LdrPciRead(0,31,4,8)>>16==0x0C05) {
    // Since 2015 the SMBus device says where it is.
    if (!(LdrPciRead(0,31,4,0x54)&0x100))
      return 0;
    at=LdrPciRead(0,31,4,0x50)&0xFFE0;
    if (!at)
      return 0;
    // Since about 2018 bit 0 forbids the reset. The chipsets before keep that bit in a hidden
    // device, and this one can't be changed: then we can't know and leave it alone.
    v=(*calls->in16)(at+LDR_TCO_CNT)&LDR_TCO_KEEP|LDR_TCO_HALT;
    (*calls->out16)(at+LDR_TCO_CNT,v|1);
    if (!((*calls->in16)(at+LDR_TCO_CNT)&1))
      return 0;
    (*calls->out16)(at+LDR_TCO_CNT,v&0xFFFE);
    if ((*calls->in16)(at+LDR_TCO_CNT)&1)
      return 0;
    return at;
  }
  // 2004 to 2014: beside the power management ports, and a bit in the chipset's own registers.
  if ((LdrPciRead(0,31,0,0)&0xFFFF)!=0x8086 || LdrPciRead(0,31,0,8)>>16!=0x0601)
    return 0;
  r=LdrPciRead(0,31,0,0xF0);
  at=LdrPciRead(0,31,0,0x40)&0xFF80;
  if (r==0xFFFFFFFF || !(r&1) || !at || !(LdrPciRead(0,31,0,0x44)&0x80))
    return 0;
  r=(r&0xFFFFC000)+0x3410;
  v=(*calls->read32)(r);
  if (v==0xFFFFFFFF)
    return 0;
  at+=0x60;
  (*calls->out16)(at+LDR_TCO_CNT,
        (*calls->in16)(at+LDR_TCO_CNT)&LDR_TCO_KEEP|LDR_TCO_HALT);
  (*calls->write32)(r,v&~0x20);
  if ((*calls->read32)(r)&0x20)
    return 0;
  return at;
}

U64i LdrTcoArm(U64i seconds)
{
  CLdrCalls *calls=LDR->calls;
  U64i at=LdrTcoFind,n=seconds*5/6,v; //Half the time in steps of 0.6 s
  if (!at)
    return 0;
  if (n>0x3FF)
    n=0x3FF;
  (*calls->out16)(at+LDR_TCO_STS1,8); //Clears "fired", then the second one
  (*calls->out16)(at+LDR_TCO_STS2,2);
  v=(*calls->in16)(at+LDR_TCO_TMR)&0xFC00|n;
  (*calls->out16)(at+LDR_TCO_TMR,v);
  if ((*calls->in16)(at+LDR_TCO_TMR)!=v)
    return 0;
  (*calls->out16)(at+LDR_TCO_RLD,1);
  v=(*calls->in16)(at+LDR_TCO_CNT)&LDR_TCO_KEEP&~LDR_TCO_HALT;
  (*calls->out16)(at+LDR_TCO_CNT,v);
  return !((*calls->in16)(at+LDR_TCO_CNT)&LDR_TCO_HALT);
}

U64i LdrDogArm(U64i seconds)
{//Reset the computer in SECONDS, unless the kernel stops it. For \TRYNEW: if
 //the new kernel hangs, the reset leads back to the old one.
  CLdrCalls *calls=LDR->calls;
  U32i v;
  if (LdrPciRead(0,0x14,0,0)!=LDR_DOG_SMBUS)
    return LdrTcoArm(seconds);
  v=(*calls->read32)(LDR_DOG);
  if (v==0xFFFFFFFF || v&8)
    return 0;
  (*calls->write32)(LDR_DOG,v); //Clears "fired"
  v=(*calls->read32)(LDR_DOG)&0xFFFFFFF9;
  (*calls->write32)(LDR_DOG,v&0xFFFFFFFE);
  (*calls->write32)(LDR_DOG+4,seconds);
  (*calls->write32)(LDR_DOG,v|1);
  (*calls->write32)(LDR_DOG,v|0x81); //A write of its own, or it won't count
  v=(*calls->read32)(LDR_DOG);
  return v!=0xFFFFFFFF && (v&9)==1;
}

U0 LdrStart(U64i mode,U64i trying)
{//After LdrExit. Doesn't return.
  CLdr *l=LDR;
  CLdrCalls *calls=l->calls;
  U8 *k=LDR_KERNEL_AT,*from=LDR_SWITCH,*end=LDR_SWITCH_END;
  (*calls->own_tables)(l->tables); //Interrupts off as well
  LdrMarkText(1,LDR_WHITE);
  if (l->staged)
    LdrCopy(k,l->kernel_at,l->kernel_size);
  LdrDmaOff;
  if (trying)
    LdrDogArm(300);
  LdrHandoff(k,mode,l->map,l->map_size,l->map_stride);
  // The firmware's old page tables and data are here. The kernel expects zeros,
  // as after a BIOS start, for its own tables and its first memory pool.
  LdrFill(LDR_LOW_CLEAR,0,l->low_top-LDR_LOW_CLEAR);
  LdrMarkText(0,LDR_GREEN);
  LdrCopy(LDR_SWITCH_AT,from,end-from);
  (*calls->enter)(k+LDRK_GDT_PTR,l->entry);
}

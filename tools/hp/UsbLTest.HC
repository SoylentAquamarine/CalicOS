#define V3USB_HC_MAX	4
#define V3USB_DEV_MAX	16
#define V3USB_TRBS	64

#define V3USBK_STOR	1
#define V3USBK_KBD	2
#define V3USBK_MS		3

class V3CUsbRing
{
  U32 *trb;
  I64 idx,cyc;
};

class V3CXhci
{
  U8 *cap,*op,*rt,*db;
  I64 bus,pdev,fun,ports,slots,csz;
  U64 *dcbaa;
  V3CUsbRing cmd;
  U32 *evt,*erst;
  I64 evt_idx,evt_cyc;
};

class V3CUsbLHc
{//An EHCI, OHCI or UHCI controller (DskUsbL.HC).
  I64 type,bus,pdev,fun,ports,io,next_addr,ncc;
  U8 *op;
  U32 *frames,*async,*periodic,*hcca,*ctl_ed,*bulk_ed,*intr_ed;
};

class V3CUsbDev
{
  V3CXhci *hc;
  I64 slot,port,speed,kind,iface,cfg;
  U8 *in_ctx,*out_ctx,*ctl,*buf;
  V3CUsbRing ep0,bin,bout,intr,ms;
  I64 dci_in,dci_out,dci_intr,ep_in,ep_out,tag,blks,dci_ms,ms_iface;
  U8 last[8];
  I64 rpt_key;
  Bool halted,ms_halted;
  F64 rpt_time;
//EHCI, OHCI, UHCI devices only (hc is NULL then):
  V3CUsbLHc *lhc;
  I64 addr,mps0,tt_hub,tt_port,mps_in,mps_out,mps_intr,mps_ms,ep_intr,ep_ms;
  I64 tog_in,tog_out,tog_intr,tog_ms,n_pool;
  U32 *q_ctl,*q_in,*q_out,*q_intr,*q_ms,*t_intr,*t_ms,*t_pool;
};

V3CXhci *V3usb_hc=NULL;
V3CUsbDev *V3usb_dev=NULL,*V3usb_stor=NULL;
I64 V3usb_hc_cnt=0,V3usb_dev_cnt=0,V3usb_lock=0;
U32 V3usb_ev[4];
Bool V3usb_raw=FALSE; //During boot: print straight to the screen
#define V3USB_LOG_SIZE	0x8000
U8 *V3usb_log=NULL; //Copy of every V3UsbLog line, saved to the stick at boot
I64 V3usb_log_len=0,V3usb_let=0;

U0 V3UsbLog(U8 *fmt,...)
{
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n=StrLen(buf);
  if (!V3usb_log) V3usb_log=CAlloc(V3USB_LOG_SIZE);
  if (V3usb_log_len+n<V3USB_LOG_SIZE-1) {
    MemCpy(V3usb_log+V3usb_log_len,buf,n);
    V3usb_log_len+=n;
    V3usb_log[V3usb_log_len]=0;
  }
  if (V3usb_raw)
    RawPrint(0,"%s",buf);
  else
    Print("%s",buf);
  Free(buf);
}

//HID usage to PS/2 set 1 scan code. 0x100 means an 0xE0 prefix.
U16 V3usb_kmap[0x66]={
0,0,0,0,0x1E,0x30,0x2E,0x20,0x12,0x21,0x22,0x23,0x17,0x24,0x25,0x26,
0x32,0x31,0x18,0x19,0x10,0x13,0x1F,0x14,0x16,0x2F,0x11,0x2D,0x15,0x2C,0x02,0x03,
0x04,0x05,0x06,0x07,0x08,0x09,0x0A,0x0B,0x1C,0x01,0x0E,0x0F,0x39,0x0C,0x0D,0x1A,
0x1B,0x2B,0x2B,0x27,0x28,0x29,0x33,0x34,0x35,0x3A,0x3B,0x3C,0x3D,0x3E,0x3F,0x40,
0x41,0x42,0x43,0x44,0x57,0x58,0x137,0x46,0,0x152,0x147,0x149,0x153,0x14F,0x151,0x14D,
0x14B,0x150,0x148,0x45,0x135,0x37,0x4A,0x4E,0x11C,0x4F,0x50,0x51,0x4B,0x4C,0x4D,0x47,
0x48,0x49,0x52,0x53,0x56,0x15D};
//Modifier bits 0-7: LCtrl LShift LAlt LGui RCtrl RShift RAlt RGui
U16 V3usb_mmap[8]={0x1D,0x2A,0x38,0x15B,0x11D,0x36,0x138,0x15C};

U32 V3XRd(U8 *p,I64 off)
{
  return *(p+off)(U32 *);
}

U0 V3XWr(U8 *p,I64 off,U32 v)
{
  *(p+off)(U32 *)=v;
}

U0 V3XWr64(U8 *p,I64 off,I64 v)
{
  V3XWr(p,off,v&0xFFFFFFFF);
  V3XWr(p,off+4,v>>32);
}

Bool V3XWait(U8 *p,I64 off,I64 mask,I64 want,F64 secs)
{//Counted, not timed: Busy() works before the timers do.
  I64 n=secs*10000;
  while (n-->0) {
    if ((V3XRd(p,off)&mask)==want)
      return TRUE;
    Busy(100);
  }
  return FALSE;
}

U0 V3RingInit(V3CUsbRing *r)
{
  U32 *l;
  r->trb=CAllocAligned(V3USB_TRBS*16,64);
  r->idx=0;
  r->cyc=1;
  l=r->trb+(V3USB_TRBS-1)*4;
  l[0]=r->trb(I64)&0xFFFFFFFF;
  l[1]=r->trb(I64)>>32;
  l[2]=0;
  l[3]=6<<10|2; //Link TRB, toggle cycle
}

U0 V3RingPut(V3CUsbRing *r,I64 d0,I64 d1,I64 d2,I64 d3)
{
  U32 *t=r->trb+r->idx*4,*l;
  t[0]=d0;
  t[1]=d1;
  t[2]=d2;
  t[3]=(d3&~1)|r->cyc;
  r->idx++;
  if (r->idx==V3USB_TRBS-1) {
    l=r->trb+r->idx*4;
    l[3]=(l[3]&~1)|r->cyc;
    r->cyc^=1;
    r->idx=0;
  }
}

U0 V3RingRoom(V3CUsbRing *r,I64 n)
{//Keep a TD from straddling the link TRB: pad with No-Op TRBs.
  while (r->idx+n>V3USB_TRBS-1)
    V3RingPut(r,0,0,0,8<<10);
}

U0 V3UsbLock()
{
  while (LBts(&V3usb_lock,0))
    Yield;
}

U0 V3UsbUnlock()
{
  LBtr(&V3usb_lock,0);
}

U0 V3UsbKey(I64 code,Bool up)
{
  if (!code || !kbd.fifo2) return;
  PUSHFD
  CLI
  if (code&0x100)
    FifoU8Ins(kbd.fifo2,0xE0);
  if (up)
    FifoU8Ins(kbd.fifo2,(code&0x7F)|0x80);
  else
    FifoU8Ins(kbd.fifo2,code&0x7F);
  kbd.timestamp=GetTSC;
  POPFD
}

I64 V3UsbKCode(I64 u)
{
  if (u<0x66)
    return V3usb_kmap[u];
  return 0;
}

U0 V3UsbKbdRep(V3CUsbDev *d,U8 *r)
{
  I64 i,j;
  Bool f;
  if (r[2]==1) return; //Rollover error
  for (i=0;i<8;i++)
    if (r[0]&(1<<i)!=d->last[0]&(1<<i))
      V3UsbKey(V3usb_mmap[i],!(r[0]&(1<<i)));
  for (i=2;i<8;i++)
    if (d->last[i]) {
      f=FALSE;
      for (j=2;j<8;j++)
	if (r[j]==d->last[i]) f=TRUE;
      if (!f) {
	V3UsbKey(V3UsbKCode(d->last[i]),TRUE);
	if (d->rpt_key==d->last[i]) d->rpt_key=0;
      }
    }
  for (i=2;i<8;i++)
    if (r[i]) {
      f=FALSE;
      for (j=2;j<8;j++)
	if (d->last[j]==r[i]) f=TRUE;
      if (!f) {
	V3UsbKey(V3UsbKCode(r[i]),FALSE);
	d->rpt_key=r[i];
	d->rpt_time=tS+0.5;
      }
    }
  MemCpy(d->last,r,8);
}

U0 V3UsbIntrQue(V3CUsbDev *d)
{
  V3RingPut(&d->intr,(d->ctl+128)(I64)&0xFFFFFFFF,(d->ctl+128)(I64)>>32,8,
	1<<10|1<<5);
  V3XWr(d->hc->db,d->slot*4,d->dci_intr);
}

U0 V3UsbMsQue(V3CUsbDev *d)
{
  V3RingPut(&d->ms,(d->ctl+192)(I64)&0xFFFFFFFF,(d->ctl+192)(I64)>>32,8,
	1<<10|1<<5);
  V3XWr(d->hc->db,d->slot*4,d->dci_ms);
}

I64 V3UsbS8(I64 b)
{
  if (b&0x80) return b-256;
  return b;
}

U0 V3UsbMsRep(U8 *r,I64 n)
{//Boot mouse report -> one 4-byte PS/2 IntelliMouse packet for MsHardHndlr.
  I64 dx,dy,dz=0,b0;
  if (n<3 || !ms_hard.fifo2) return;
  dx=V3UsbS8(r[1]);
  dy=-V3UsbS8(r[2]); //PS/2 y points up
  if (n>=4) dz=-V3UsbS8(r[3]);
  if (dz<-8) dz=-8;
  if (dz>7) dz=7;
  b0=8|r[0]&7;
  if (dx<0) b0|=0x10;
  if (dy<0) b0|=0x20;
  PUSHFD
  CLI
  ms_hard.pkt_size=4;
  ms_hard.has_wheel=TRUE;
  ms_hard.has_ext_bttns=TRUE;
  ms_hard.installed=TRUE;
  ms_hard.timestamp=GetTSC;
  FifoU8Ins(ms_hard.fifo2,b0);
  FifoU8Ins(ms_hard.fifo2,dx&0xFF);
  FifoU8Ins(ms_hard.fifo2,dy&0xFF);
  FifoU8Ins(ms_hard.fifo2,dz&15|(r[0]&0x18)<<1);
  POPFD
}

//DskUsbL.HC: EHCI (USB 2.0), OHCI and UHCI (USB 1.1) host controllers, and
//USB hubs, for the kernel_overlay.py kernel. Included from DskUsb.HC, which has
//the device side (disk, keyboard, mouse) and the xHCI controller.
//Same model as the xHCI code: polled, no interrupts, devices are found once at
//boot. Transfers run one at a time under V3usb_lock; only keyboard and mouse
//reports stay queued, and UsbPoll collects them.
//TempleOS maps memory 1:1 and its heap is below 4 GB, which OHCI and UHCI
//need (32-bit DMA only), so heap addresses go to the controller as they are.
//EHCI hands full and low speed devices on its root ports to its OHCI or UHCI
//companions; behind a high speed hub they use split transactions instead.
//Speeds are numbered as in xHCI: 1 full, 2 low, 3 high.

#define V3LHC_EHCI	1
#define V3LHC_OHCI	2
#define V3LHC_UHCI	3
#define V3LHC_MAX		8
#define V3L_POOL_CTL	80	//TDs: control transfers (UHCI: one per packet)
#define V3L_POOL_STOR	1100	//UHCI disk: 64 KiB in 64-byte packets

V3CUsbLHc *V3usb_lhc=NULL;
I64 V3usb_lhc_cnt=0;
Bool (*V3l_stor_init)(V3CUsbDev *d)=NULL; //UsbStorInit, defined after this file

U32 *V3LAlloc(I64 size,I64 align)
{
  return CAllocAligned(size,align);
}

I64 V3LPhys(U8 *p)
{//Heap addresses are physical; NULL is the terminate value 1 in every list here.
  if (!p) return 1;
  return p(I64)&0xFFFFFFFF;
}

//************************************ EHCI
//QH dwords: 0 link, 1 characteristics, 2 capabilities, 3 current qTD,
//4-11 overlay (4 next qTD, 5 alternate, 6 token, 7-11 buffers), 12-16 high buffers.
//qTD dwords: 0 next, 1 alternate, 2 token, 3-7 buffers, 8-12 high buffers.

U0 V3ETdSet(U32 *t,U32 *next,I64 pid,U8 *buf,I64 len,I64 tog)
{
  I64 i,p;
  p=buf(I64);
  t[0]=V3LPhys(next);
  t[1]=1;
  t[3]=p;
  p&=~0xFFF;
  for (i=1;i<5;i++)
    t[3+i]=p+i*0x1000;
  for (i=8;i<13;i++)
    t[i]=0;
  t[2]=0x80|(pid<<8)|(3<<10)|(len<<16)|(tog<<31);
}

U32 *V3EQhNew(V3CUsbLHc *h,V3CUsbDev *d,I64 ep,I64 mps,Bool ctl,Bool intr)
{
  U32 *q=V3LAlloc(128,64);
  I64 eps_=2;
  if (d->speed==1) eps_=0;
  if (d->speed==2) eps_=1;
  q[1]=d->addr|(ep<<8)|(eps_<<12)|(mps<<16);
  if (ctl) {
    q[1]|=1<<14; //Data toggle from the qTD
    if (eps_!=2) q[1]|=1<<27;
  }
  q[2]=1<<30;
  if (eps_!=2) q[2]|=(d->tt_hub<<16)|(d->tt_port<<23);
  if (intr) {
    q[2]|=1; //Start in microframe 0
    if (eps_!=2) q[2]|=0x1C<<8; //Complete splits in microframes 2-4
  }
  q[4]=1;
  q[5]=1;
  q[6]=0;
  if (intr) {
    q[0]=h->periodic[0];
    h->periodic[0]=V3LPhys(q)|2;
  } else {
    q[0]=h->async[0];
    h->async[0]=V3LPhys(q)|2;
  }
  return q;
}

Bool V3ERun(U32 *q,U32 *first,U32 *last,F64 secs)
{//Start a qTD chain on an idle QH and wait for it.
  I64 n=secs*10000;
  q[6]&=0x80000000; //Keep the data toggle, clear the status
  q[4]=V3LPhys(first);
  while (n-->0) {
    if (q[6]&0x40 || last[2]&0x40)
      return FALSE;
    if (!(last[2]&0x80))
      return TRUE;
    Busy(100);
  }
  V3UsbLog("EHCI transfer timeout, token %08X\n",last[2]);
  q[4]=1;
  q[6]&=~0x80;
  return FALSE;
}

Bool V3ECtl(V3CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
{
  U32 *t0=d->t_pool,*t1=t0+16,*t2=t0+32,*nx=t2;
  I64 pid=0,spid=1;
  if (in) pid=1;
  if (len) {
    nx=t1;
    if (in) spid=0;
    V3ETdSet(t1,t2,pid,b,len,1);
  }
  V3ETdSet(t2,NULL,spid,NULL,0,1);
  V3ETdSet(t0,nx,2,s,8,0);
  return V3ERun(d->q_ctl,t0,t2,3.0);
}

Bool V3EBulk(V3CUsbDev *d,Bool in,U8 *buf,I64 len)
{//qTDs of 16 KiB: d->buf is 64 KiB aligned.
  U32 *t,*q=d->q_out;
  I64 i,n=(len+0x3FFF)/0x4000,l,pid=0;
  if (!n) n=1;
  if (in) {
    q=d->q_in;
    pid=1;
  }
  for (i=0;i<n;i++) {
    t=d->t_pool+i*16;
    l=len-i*0x4000;
    if (l>0x4000) l=0x4000;
    if (i+1<n)
      V3ETdSet(t,t+16,pid,buf+i*0x4000,l,0);
    else
      V3ETdSet(t,NULL,pid,buf+i*0x4000,l,0);
  }
  return V3ERun(q,d->t_pool,d->t_pool+(n-1)*16,5.0);
}

U0 V3EIntrQue(U32 *q,U32 *t,U8 *buf,I64 len)
{
  V3ETdSet(t,NULL,1,buf,len,0);
  q[6]&=0x80000000;
  q[4]=V3LPhys(t);
}

I64 V3EIntrDone(U32 *t,I64 len)
{//-1 still waiting, -2 failed, else bytes received.
  I64 tok=t[2];
  if (tok&0x80) return -1;
  if (tok&0x40) return -2;
  return len-(tok>>16&0x7FFF);
}

Bool V3EhciInit(V3CUsbLHc *h)
{
  I64 bar,v,x,n,i;
  U8 *cap;
  bar=PCIReadU32(h->bus,h->pdev,h->fun,0x10)&~0xF;
  V3UsbLog("EHCI %02X:%02X.%d BAR %X\n",h->bus,h->pdev,h->fun,bar);
  if (!bar || !(cap=MmioMap(bar,0x1000)))
    return FALSE;
  PCIWriteU16(h->bus,h->pdev,h->fun,4,PCIReadU16(h->bus,h->pdev,h->fun,4)|6);
  h->op=cap+(V3XRd(cap,0)&0xFF);
  v=V3XRd(cap,4);
  h->ports=v&15;
  h->ncc=v>>12&15;
//Take it from the BIOS: USB legacy support capability in PCI config space.
  x=V3XRd(cap,8)>>8&0xFF;
  n=0;
  while (x>=0x40 && n++<16) {
    v=PCIReadU32(h->bus,h->pdev,h->fun,x);
    if ((v&0xFF)==1) {
      if (v&(1<<16)) {
	PCIWriteU8(h->bus,h->pdev,h->fun,x+3,1);
	for (i=0;i<10000 && PCIReadU32(h->bus,h->pdev,h->fun,x)&(1<<16);i++)
	  Busy(100);
	if (i==10000) V3UsbLog("EHCI BIOS did not let go\n");
      }
      PCIWriteU32(h->bus,h->pdev,h->fun,x+4,0xE0000000);
      break;
    }
    x=v>>8&0xFF;
  }
  V3XWr(h->op,0,0);
  if (!V3XWait(h->op,4,1<<12,1<<12,1.0)) {
    V3UsbLog("EHCI will not halt\n");
    return FALSE;
  }
  V3XWr(h->op,0,2);
  if (!V3XWait(h->op,0,2,0,1.0)) {
    V3UsbLog("EHCI reset failed\n");
    return FALSE;
  }
  h->async=V3LAlloc(128,64); //Head of the async ring: never executes
  h->async[0]=V3LPhys(h->async)|2;
  h->async[1]=1<<15;
  h->async[4]=1;
  h->async[5]=1;
  h->async[6]=0x40;
  h->periodic=V3LAlloc(128,64); //Every frame starts here: never executes
  h->periodic[0]=1;
  h->periodic[4]=1;
  h->periodic[5]=1;
  h->periodic[6]=0x40;
  h->frames=V3LAlloc(4096,4096);
  for (i=0;i<1024;i++)
    h->frames[i]=V3LPhys(h->periodic)|2;
  V3XWr(h->op,8,0);
  V3XWr(h->op,0x10,0);
  V3XWr(h->op,0x14,V3LPhys(h->frames));
  V3XWr(h->op,0x18,V3LPhys(h->async));
  V3XWr(h->op,0,0x80000|0x30|1); //Run, periodic and async schedules on
  if (!V3XWait(h->op,4,1<<12,0,1.0)) {
    V3UsbLog("EHCI will not run\n");
    return FALSE;
  }
  V3XWr(h->op,0x40,1); //Route every port to EHCI
  Busy(5000);
  for (i=0;i<h->ports;i++) {
    v=V3XRd(h->op,0x44+i*4);
    V3XWr(h->op,0x44+i*4,(v&~0x2E)|0x1000); //Port power
  }
  V3UsbLog("EHCI ports %d, companions %d\n",h->ports,h->ncc);
  return TRUE;
}

I64 V3EPortReset(V3CUsbLHc *h,I64 p)
{//High speed: 3. Full and low speed go to the companion: 0.
  I64 off=0x44+p*4,v=V3XRd(h->op,off);
  if (!(v&1)) return 0;
  V3UsbLog("EHCI port %d: PORTSC %08X\n",p+1,v);
  if ((v>>10&3)==1) {
    V3XWr(h->op,off,(v&~0x2E)|0x2000);
    return 0;
  }
  v&=~0x2E;
  V3XWr(h->op,off,v|0x100);
  Busy(50000);
  V3XWr(h->op,off,v&~0x100);
  V3XWait(h->op,off,0x100,0,0.1);
  Busy(5000);
  v=V3XRd(h->op,off);
  if (v&4) return 3;
  V3XWr(h->op,off,(v&~0x2E)|0x2000);
  return 0;
}

//************************************ OHCI
//ED dwords: 0 flags, 1 tail TD, 2 head TD (bit 0 halted, bit 1 toggle), 3 next ED.
//TD dwords: 0 flags, 1 current buffer, 2 next TD, 3 buffer end.
//An ED's queue ends with an unused tail TD; the queue is empty when head==tail.

U0 V3OTdSet(U32 *t,U32 *next,I64 dp,U8 *buf,I64 len,I64 tog)
{//dp 0 SETUP, 1 OUT, 2 IN. tog 0 from the ED, 2 DATA0, 3 DATA1.
  t[0]=(0xF<<28)|(tog<<24)|(7<<21)|(dp<<19)|(1<<18);
  if (len) {
    t[1]=buf(I64);
    t[3]=buf(I64)+len-1;
  } else {
    t[1]=0;
    t[3]=0;
  }
  t[2]=V3LPhys(next);
}

U32 *V3OEdNew(V3CUsbLHc *h,V3CUsbDev *d,I64 ep,I64 mps,U32 *list)
{
  U32 *e=V3LAlloc(16,16),*tail=V3LAlloc(32,32);
  e[0]=d->addr|(ep<<7)|(mps<<16);
  if (d->speed==2) e[0]|=1<<13;
  e[1]=V3LPhys(tail);
  e[2]=V3LPhys(tail);
  e[3]=list[3];
  list[3]=V3LPhys(e);
  return e;
}

U0 V3OStart(U32 *e,U32 *first)
{//Hand an idle ED a TD chain that ends at its tail TD.
  e[0]|=1<<14;
  e[2]=V3LPhys(first)|(e[2]&2);
  e[0]&=~(1<<14);
}

Bool V3ORun(V3CUsbLHc *h,U32 *e,U32 *first,I64 kick,F64 secs)
{
  I64 n=secs*10000;
  V3OStart(e,first);
  V3XWr(h->op,8,kick);
  while (n-->0) {
    if (e[2]&1) {
      e[2]=e[1]|(e[2]&2); //Drop what is left, clear the halt
      return FALSE;
    }
    if ((e[2]&~0xF)==e[1])
      return TRUE;
    Busy(100);
  }
  V3UsbLog("OHCI transfer timeout\n");
  e[0]|=1<<14;
  Busy(2000);
  e[2]=e[1]|(e[2]&2);
  e[0]&=~(1<<14);
  return FALSE;
}

Bool V3OCtl(V3CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
{
  U32 *t0=d->t_pool,*t1=t0+8,*t2=t0+16,*nx=t2,*tail;
  I64 dp=1,sdp=2;
  tail=d->q_ctl[1](U32 *);
  if (in) dp=2;
  if (len) {
    nx=t1;
    if (in) sdp=1;
    V3OTdSet(t1,t2,dp,b,len,3);
  }
  V3OTdSet(t2,tail,sdp,NULL,0,3);
  V3OTdSet(t0,nx,0,s,8,2);
  return V3ORun(d->lhc,d->q_ctl,t0,2,3.0);
}

Bool V3OBulk(V3CUsbDev *d,Bool in,U8 *buf,I64 len)
{//TDs of 4 KiB: d->buf is 64 KiB aligned.
  U32 *e=d->q_out,*t,*tail;
  I64 i,n=(len+0xFFF)/0x1000,l,dp=1;
  if (!n) n=1;
  if (in) {
    e=d->q_in;
    dp=2;
  }
  tail=e[1](U32 *);
  for (i=0;i<n;i++) {
    t=d->t_pool+i*8;
    l=len-i*0x1000;
    if (l>0x1000) l=0x1000;
    if (i+1<n)
      V3OTdSet(t,t+8,dp,buf+i*0x1000,l,0);
    else
      V3OTdSet(t,tail,dp,buf+i*0x1000,l,0);
  }
  return V3ORun(d->lhc,e,d->t_pool,4,5.0);
}

U0 V3OIntrQue(U32 *e,U32 *t,U8 *buf,I64 len)
{
  V3OTdSet(t,e[1](U32 *),2,buf,len,0);
  V3OStart(e,t);
}

I64 V3OIntrDone(U32 *e,U32 *t,U8 *buf,I64 len)
{
  if (e[2]&1) {
    e[2]=e[1]|(e[2]&2);
    return -2;
  }
  if ((e[2]&~0xF)!=e[1]) return -1;
  if (t[0]>>28) return -2;
  if (!t[1]) return len;
  return t[1]-buf(I64);
}

Bool V3OhciInit(V3CUsbLHc *h)
{
  I64 bar,fi,i,v;
  bar=PCIReadU32(h->bus,h->pdev,h->fun,0x10)&~0xF;
  V3UsbLog("OHCI %02X:%02X.%d BAR %X\n",h->bus,h->pdev,h->fun,bar);
  if (!bar || !(h->op=MmioMap(bar,0x1000)))
    return FALSE;
  PCIWriteU16(h->bus,h->pdev,h->fun,4,PCIReadU16(h->bus,h->pdev,h->fun,4)|6);
  if (V3XRd(h->op,4)&0x100) {//The BIOS (SMM) owns it: ask for it
    V3XWr(h->op,8,8);
    if (!V3XWait(h->op,4,0x100,0,1.0))
      V3UsbLog("OHCI BIOS did not let go\n");
  }
  V3XWr(h->op,0x14,0xC000007F); //No interrupts
  fi=V3XRd(h->op,0x34)&0x3FFF;
  if (!fi) fi=0x2EDF;
  V3XWr(h->op,8,1);
  if (!V3XWait(h->op,8,1,0,0.1)) {
    V3UsbLog("OHCI reset failed\n");
    return FALSE;
  }
//Suspended now: must be made operational within 2 ms.
  h->hcca=V3LAlloc(256,256);
  h->ctl_ed=V3LAlloc(16,16);
  h->bulk_ed=V3LAlloc(16,16);
  h->intr_ed=V3LAlloc(16,16);
  h->ctl_ed[0]=1<<14; //Skip: list heads only
  h->bulk_ed[0]=1<<14;
  h->intr_ed[0]=1<<14;
  for (i=0;i<32;i++)
    h->hcca[i]=V3LPhys(h->intr_ed);
  V3XWr(h->op,0x18,V3LPhys(h->hcca));
  V3XWr(h->op,0x20,V3LPhys(h->ctl_ed));
  V3XWr(h->op,0x28,V3LPhys(h->bulk_ed));
  v=(V3XRd(h->op,0x34)&0x80000000)^0x80000000;
  V3XWr(h->op,0x34,v|(((fi-210)*6/7)<<16)|fi);
  V3XWr(h->op,0x40,fi*9/10);
  V3XWr(h->op,4,0x80|0x30|4|3); //Operational; bulk, control, periodic lists
  V3XWr(h->op,0xC,0xFFFFFFFF);
  V3XWr(h->op,0x50,0x10000); //Power the ports
  v=V3XRd(h->op,0x48);
  h->ports=v&0xFF;
  if (h->ports>15) h->ports=15;
  for (i=0;i<h->ports;i++)
    V3XWr(h->op,0x54+i*4,0x100);
  Busy((v>>24&0xFF)*2000+20000);
  V3UsbLog("OHCI ports %d\n",h->ports);
  return TRUE;
}

I64 V3OPortReset(V3CUsbLHc *h,I64 p)
{//Full speed 1, low speed 2, nothing 0.
  I64 off=0x54+p*4,v=V3XRd(h->op,off);
  if (!(v&1)) return 0;
  V3UsbLog("OHCI port %d: status %08X\n",p+1,v);
  V3XWr(h->op,off,0x10);
  V3XWait(h->op,off,0x100000,0x100000,0.5);
  V3XWr(h->op,off,0x1F0000); //Clear the change bits
  Busy(20000);
  v=V3XRd(h->op,off);
  if (!(v&2)) return 0;
  if (v&0x200) return 2;
  return 1;
}

//************************************ UHCI
//QH dwords: 0 next (bit 1 QH), 1 element. TD dwords: 0 next (bit 2 depth
//first), 1 control and status, 2 token, 3 buffer. One TD per packet, and
//the data toggles are ours to keep.

U0 V3UTdSet(U32 *t,U32 *next,V3CUsbDev *d,I64 ep,I64 pid,I64 tog,U8 *buf,I64 len)
{
  I64 ml=0x7FF;
  if (len) ml=len-1;
  if (next)
    t[0]=V3LPhys(next)|4;
  else
    t[0]=1;
  t[1]=(1<<23)|(3<<27);
  if (pid==0x69) t[1]|=1<<29; //Stop the queue on a short packet
  if (d->speed==2) t[1]|=1<<26;
  t[2]=pid|(d->addr<<8)|(ep<<15)|(tog<<19)|(ml<<21);
  t[3]=buf(I64);
}

I64 V3UWait(U32 *q,U32 *t,I64 n,F64 secs,Bool *_short)
{//Run TDs t[0..n) on q. Returns how many packets went through, -1 on failure.
  I64 i,s,c=secs*10000;
  *_short=FALSE;
  q[1]=V3LPhys(t);
  while (c-->0) {
    for (i=0;i<n;i++) {
      s=t[i*8+1];
      if (s&0x800000) goto uw_wait;
      if (s&0x760000) {
	q[1]=1;
	return -1;
      }
      if ((t[i*8+2]&0xFF)==0x69 && ((s+1)&0x7FF)<(((t[i*8+2]>>21)+1)&0x7FF)) {
	*_short=TRUE;
	q[1]=1;
	return i+1;
      }
    }
    q[1]=1;
    return n;
uw_wait:
    Busy(100);
  }
  V3UsbLog("UHCI transfer timeout\n");
  q[1]=1;
  return -1;
}

Bool V3UCtl(V3CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
{
  U32 *t=d->t_pool;
  I64 n=1,i,l,pid=0xE1,spid=0x69,tog=1,mps=d->mps0;
  Bool sh;
  if (in) {
    pid=0x69;
    spid=0xE1;
  }
  if (!len) spid=0x69;
  for (i=0;i<len;i+=mps) {
    l=len-i;
    if (l>mps) l=mps;
    V3UTdSet(t+n*8,t+(n+1)*8,d,0,pid,tog,b+i,l);
    tog^=1;
    n++;
  }
  V3UTdSet(t+n*8,NULL,d,0,spid,1,NULL,0);
  V3UTdSet(t,t+8,d,0,0x2D,0,s,8);
  i=V3UWait(d->lhc->async,t,n+1,3.0,&sh);
  if (i<0) return FALSE;
  if (sh) //A short IN stops the queue: still owe the status stage
    return V3UWait(d->lhc->async,t+n*8,1,3.0,&sh)==1;
  return TRUE;
}

Bool V3UBulk(V3CUsbDev *d,Bool in,U8 *buf,I64 len)
{
  U32 *t=d->t_pool;
  I64 n=0,i,l,pid=0xE1,ep=d->ep_out&15,mps=d->mps_out,*tg=&d->tog_out,tog;
  Bool sh;
  if (in) {
    pid=0x69;
    ep=d->ep_in&15;
    mps=d->mps_in;
    tg=&d->tog_in;
  }
  tog=*tg;
  for (i=0;i<len && n+1<d->n_pool;i+=mps) {
    l=len-i;
    if (l>mps) l=mps;
    V3UTdSet(t+n*8,t+(n+1)*8,d,ep,pid,tog,buf+i,l);
    tog^=1;
    n++;
  }
  if (!n) return TRUE;
  t[(n-1)*8]=1;
  i=V3UWait(d->lhc->async,t,n,5.0,&sh);
  if (i<0) return FALSE;
  *tg^=i&1;
  return TRUE;
}

U0 V3UIntrQue(V3CUsbDev *d,U32 *q,U32 *t,I64 ep,I64 tog,U8 *buf,I64 len)
{
  V3UTdSet(t,NULL,d,ep&15,0x69,tog,buf,len);
  q[1]=V3LPhys(t);
}

I64 V3UIntrDone(U32 *t)
{
  I64 s=t[1];
  if (s&0x800000) return -1;
  if (s&0x760000) return -2;
  return (s+1)&0x7FF;
}

U32 *V3UQhNew(V3CUsbLHc *h)
{//An interrupt QH, first in every frame.
  U32 *q=V3LAlloc(16,16);
  q[1]=1;
  q[0]=h->periodic[0];
  h->periodic[0]=V3LPhys(q)|2;
  return q;
}

Bool V3UhciInit(V3CUsbLHc *h)
{
  I64 i,v;
  h->io=PCIReadU32(h->bus,h->pdev,h->fun,0x20)&~3;
  V3UsbLog("UHCI %02X:%02X.%d I/O %X\n",h->bus,h->pdev,h->fun,h->io);
  if (!h->io || h->io>0xFFFF)
    return FALSE;
  PCIWriteU16(h->bus,h->pdev,h->fun,4,PCIReadU16(h->bus,h->pdev,h->fun,4)|5);
  PCIWriteU16(h->bus,h->pdev,h->fun,0xC0,0x8F00); //BIOS keyboard emulation off
  OutU16(h->io,4); //Global reset
  Busy(50000);
  OutU16(h->io,0);
  Busy(10000);
  OutU16(h->io,2);
  for (i=0;i<1000 && InU16(h->io)&2;i++)
    Busy(100);
  OutU16(h->io+4,0);
  OutU16(h->io+2,0x3F);
  h->async=V3LAlloc(16,16); //Control and bulk: one transfer at a time
  h->async[0]=1;
  h->async[1]=1;
  h->periodic=V3LAlloc(16,16); //Interrupt QHs hang off this one
  h->periodic[0]=V3LPhys(h->async)|2;
  h->periodic[1]=1;
  h->frames=V3LAlloc(4096,4096);
  for (i=0;i<1024;i++)
    h->frames[i]=V3LPhys(h->periodic)|2;
  OutU32(h->io+8,V3LPhys(h->frames));
  OutU16(h->io+6,0);
  OutU8(h->io+0xC,0x40);
  OutU16(h->io,0xC1); //Run, configured, 64-byte packets
  h->ports=0;
  while (h->ports<8) {
    v=InU16(h->io+0x10+h->ports*2);
    if (v==0xFFFF || !(v&0x80)) break;
    h->ports++;
  }
  V3UsbLog("UHCI ports %d\n",h->ports);
  return TRUE;
}

I64 V3UPortReset(V3CUsbLHc *h,I64 p)
{
  I64 off=h->io+0x10+p*2,v=InU16(off),i;
  if (!(v&1)) return 0;
  V3UsbLog("UHCI port %d: status %04X\n",p+1,v);
  OutU16(off,0x200);
  Busy(58000);
  OutU16(off,0);
  Busy(1000);
  for (i=0;i<10;i++) {
    v=InU16(off);
    if (!(v&1) || v&4) break;
    OutU16(off,0xE);
    Busy(10000);
  }
  v=InU16(off);
  if (!(v&4)) return 0;
  if (v&0x100) return 2;
  return 1;
}

//************************************ Any of the three

Bool V3LCtl(V3CUsbDev *d,I64 rt,I64 req,I64 val,I64 idx,I64 len,U8 *buf)
{//Control transfer on endpoint 0. Data goes through d->ctl+512, len<=512.
  U8 *s=d->ctl+448,*b=d->ctl+512;
  Bool res,in=FALSE;
  if (rt&0x80) in=TRUE;
  s[0]=rt; s[1]=req; s[2]=val; s[3]=val>>8;
  s[4]=idx; s[5]=idx>>8; s[6]=len; s[7]=len>>8;
  if (len && !in) MemCpy(b,buf,len);
  switch (d->lhc->type) {
    case V3LHC_EHCI: res=V3ECtl(d,s,b,len,in); break;
    case V3LHC_OHCI: res=V3OCtl(d,s,b,len,in); break;
    default:       res=V3UCtl(d,s,b,len,in);
  }
  if (res && len && in) MemCpy(buf,b,len);
  return res;
}

U0 V3LHaltClear(V3CUsbDev *d,Bool in)
{//After a stall: clear it on the device, then reset our side and the toggle.
  I64 ep=d->ep_out;
  if (in) ep=d->ep_in;
  V3LCtl(d,2,1,0,ep,0,NULL);
  switch (d->lhc->type) {
    case V3LHC_EHCI:
      if (in) {
	d->q_in[4]=1; d->q_in[6]=0;
      } else {
	d->q_out[4]=1; d->q_out[6]=0;
      }
      break;
    case V3LHC_OHCI:
      if (in)
	d->q_in[2]=d->q_in[1];
      else
	d->q_out[2]=d->q_out[1];
      break;
    default:
      if (in)
	d->tog_in=0;
      else
	d->tog_out=0;
  }
}

Bool V3LBulk(V3CUsbDev *d,Bool in,U8 *buf,I64 len)
{
  Bool res;
  switch (d->lhc->type) {
    case V3LHC_EHCI: res=V3EBulk(d,in,buf,len); break;
    case V3LHC_OHCI: res=V3OBulk(d,in,buf,len); break;
    default:       res=V3UBulk(d,in,buf,len);
  }
  if (!res) V3LHaltClear(d,in);
  return res;
}

I64 V3LIntrLen(I64 mps)
{
  if (mps>8) return 8;
  return mps;
}

U0 V3LIntrQue(V3CUsbDev *d,Bool ms)
{
  U32 *q=d->q_intr,*t=d->t_intr;
  U8 *buf=d->ctl+128;
  I64 len=V3LIntrLen(d->mps_intr),ep=d->ep_intr,tog=d->tog_intr;
  if (ms) {
    q=d->q_ms; t=d->t_ms; buf=d->ctl+192;
    len=V3LIntrLen(d->mps_ms); ep=d->ep_ms; tog=d->tog_ms;
  }
  switch (d->lhc->type) {
    case V3LHC_EHCI: V3EIntrQue(q,t,buf,len); break;
    case V3LHC_OHCI: V3OIntrQue(q,t,buf,len); break;
    default:       V3UIntrQue(d,q,t,ep,tog,buf,len);
  }
}

I64 V3LIntrDone(V3CUsbDev *d,Bool ms)
{//-1 still waiting, -2 failed, else bytes received.
  U32 *q=d->q_intr,*t=d->t_intr;
  U8 *buf=d->ctl+128;
  I64 len=V3LIntrLen(d->mps_intr),n;
  if (ms) {
    q=d->q_ms; t=d->t_ms; buf=d->ctl+192; len=V3LIntrLen(d->mps_ms);
  }
  switch (d->lhc->type) {
    case V3LHC_EHCI: return V3EIntrDone(t,len);
    case V3LHC_OHCI: return V3OIntrDone(q,t,buf,len);
    default:
      n=V3UIntrDone(t);
      if (n>=0) {
	if (ms)
	  d->tog_ms^=1;
	else
	  d->tog_intr^=1;
      }
      return n;
  }
}

U0 V3LPoll()
{//From UsbPoll, under V3usb_lock: keyboard and mouse reports, key repeat.
  I64 i,n;
  V3CUsbDev *d;
  for (i=0;i<V3usb_dev_cnt;i++) {
    d=&V3usb_dev[i];
    if (d->lhc) {
      if (d->ep_intr) {
	n=V3LIntrDone(d,FALSE);
	if (n!=-1) {
	  if (n>=8) V3UsbKbdRep(d,d->ctl+128);
	  V3LIntrQue(d,FALSE);
	}
	if (d->rpt_key && tS>d->rpt_time) {
	  V3UsbKey(V3UsbKCode(d->rpt_key),FALSE);
	  d->rpt_time=tS+0.033;
	}
      }
      if (d->ep_ms) {
	n=V3LIntrDone(d,TRUE);
	if (n!=-1) {
	  if (n>=3) V3UsbMsRep(d->ctl+192,n);
	  V3LIntrQue(d,TRUE);
	}
      }
    }
  }
}

U32 *V3LEpNew(V3CUsbDev *d,I64 ep,I64 mps,I64 kind)
{//kind 0 control, 1 bulk, 2 interrupt. UHCI: only interrupt endpoints get a QH.
  V3CUsbLHc *h=d->lhc;
  switch (h->type) {
    case V3LHC_EHCI:
      return V3EQhNew(h,d,ep&15,mps,kind==0,kind==2);
    case V3LHC_OHCI:
      if (kind==0) return V3OEdNew(h,d,0,mps,h->ctl_ed);
      if (kind==1) return V3OEdNew(h,d,ep&15,mps,h->bulk_ed);
      return V3OEdNew(h,d,ep&15,mps,h->intr_ed);
  }
  if (kind==2) return V3UQhNew(h);
  return NULL;
}

Bool V3LCfgEps(V3CUsbDev *d,U8 *c,I64 len)
{//Pick a disk interface, or boot keyboard and/or boot mouse interfaces.
  I64 i=0,cls,sub,pro,a,mps,typ,cur=0;
  while (i+2<=len && c[i]) {
    if (c[i+1]==4) {
      cls=c[i+5]; sub=c[i+6]; pro=c[i+7];
      cur=0;
      if (c[i+3]) {//Alternate setting: skip
      } else if (cls==8 && sub==6 && pro==0x50) {
	if (!d->kind && !d->ep_intr && !d->ep_ms) {
	  d->kind=V3USBK_STOR; d->iface=c[i+2]; cur=V3USBK_STOR;
	}
      } else if (cls==3 && sub==1 && d->kind!=V3USBK_STOR) {
	if (pro==1 && !d->ep_intr) {
	  d->iface=c[i+2]; cur=V3USBK_KBD;
	} else if (pro==2 && !d->ep_ms) {
	  d->ms_iface=c[i+2]; cur=V3USBK_MS;
	}
      }
    } else if (c[i+1]==5 && cur) {
      a=c[i+2];
      mps=(c[i+4]|(c[i+5]<<8))&0x7FF;
      typ=c[i+3]&3;
      if (typ==2 && cur==V3USBK_STOR) {
	if (a&0x80) {
	  d->ep_in=a; d->mps_in=mps;
	} else {
	  d->ep_out=a; d->mps_out=mps;
	}
      } else if (typ==3 && a&0x80) {
	if (cur==V3USBK_KBD && !d->ep_intr) {
	  d->ep_intr=a; d->mps_intr=mps;
	} else if (cur==V3USBK_MS && !d->ep_ms) {
	  d->ep_ms=a; d->mps_ms=mps;
	}
      }
    }
    i+=c[i];
  }
  if (d->kind==V3USBK_STOR && (!d->ep_in || !d->ep_out)) d->kind=0;
  if (!d->kind) {
    if (d->ep_intr)
      d->kind=V3USBK_KBD;
    else if (d->ep_ms)
      d->kind=V3USBK_MS;
  }
  return d->kind!=0;
}

U0 V3LPoolNew(V3CUsbDev *d,I64 n)
{
  d->n_pool=n;
  d->t_pool=V3LAlloc(n*64,64);
}

extern Bool V3LAttach(V3CUsbLHc *h,I64 speed,I64 tt_hub,I64 tt_port,I64 depth);

U0 V3LHub(V3CUsbDev *u,I64 depth)
{//Power, reset and attach whatever is on a hub's ports.
  U8 hd[16];
  I64 n,p,i,st,sp,pwr,tth,ttp;
  if (depth>5) return;
  if (!V3LCtl(u,0xA0,6,0x2900,0,8,hd)) {
    V3UsbLog("USB hub: no hub descriptor\n");
    return;
  }
  n=hd[2];
  pwr=hd[5]*2;
  V3UsbLog("USB hub %d: %d ports\n",u->addr,n);
  for (p=1;p<=n;p++)
    V3LCtl(u,0x23,3,8,p,0,NULL); //Port power
  Busy((pwr+100)*1000);
  for (p=1;p<=n;p++) {
    st=0;
    if (V3LCtl(u,0xA3,0,0,p,4,hd))
      st=hd[0]|(hd[1]<<8);
    if (st&1) {
      V3LCtl(u,0x23,3,4,p,0,NULL); //Port reset
      for (i=0;i<50;i++) {
	Busy(10000);
	if (V3LCtl(u,0xA3,0,0,p,4,hd)) {
	  st=hd[0]|(hd[1]<<8);
	  if (!(st&0x10)) break;
	}
      }
      V3LCtl(u,0x23,1,20,p,0,NULL); //Clear reset change
      V3LCtl(u,0x23,1,16,p,0,NULL); //Clear connect change
      if (st&2) {
	Busy(20000);
	sp=1;
	if (st&0x200)
	  sp=2;
	else if (st&0x400)
	  sp=3;
	tth=u->tt_hub;
	ttp=u->tt_port;
	if (u->speed==3 && sp!=3) {//This hub's transaction translator
	  tth=u->addr;
	  ttp=p;
	}
	V3UsbLog("USB hub %d port %d: speed %d\n",u->addr,p,sp);
	V3LAttach(u->lhc,sp,tth,ttp,depth+1);
      }
    }
  }
}

Bool V3LAttach(V3CUsbLHc *h,I64 speed,I64 tt_hub,I64 tt_port,I64 depth)
{
  V3CUsbDev *d,*u;
  I64 len,addr,i;
  U8 desc[512];
  Bool hub=FALSE;
  if (V3usb_dev_cnt>=V3USB_DEV_MAX) return FALSE;
  if (h->next_addr>127) return FALSE;
  d=&V3usb_dev[V3usb_dev_cnt];
  MemSet(d,0,sizeof(V3CUsbDev));
  d->lhc=h;
  d->speed=speed;
  d->tt_hub=tt_hub;
  d->tt_port=tt_port;
  d->ctl=V3LAlloc(1024,64);
  V3LPoolNew(d,V3L_POOL_CTL);
  d->mps0=8;
  if (speed==3) d->mps0=64;
  d->q_ctl=V3LEpNew(d,0,d->mps0,0);
  if (!V3LCtl(d,0x80,6,0x100,0,8,desc)) {
    V3UsbLog("USB speed %d: no descriptor\n",speed);
    return FALSE;
  }
  if (desc[7]) d->mps0=desc[7];
  addr=h->next_addr++;
  if (!V3LCtl(d,0,5,addr,0,0,NULL)) {
    V3UsbLog("USB speed %d: set address failed\n",speed);
    return FALSE;
  }
  Busy(10000);
  d->addr=addr;
  d->q_ctl=V3LEpNew(d,0,d->mps0,0);
  if (!V3LCtl(d,0x80,6,0x100,0,18,desc)) return FALSE;
  if (desc[4]==9) hub=TRUE;
  V3UsbLog("USB %d: class %d, id %04X:%04X, EP0 %d bytes\n",addr,desc[4],
	desc[8]|(desc[9]<<8),desc[10]|(desc[11]<<8),d->mps0);
  if (!V3LCtl(d,0x80,6,0x200,0,9,desc)) return FALSE;
  len=desc[2]|(desc[3]<<8);
  if (len>512) len=512;
  if (!V3LCtl(d,0x80,6,0x200,0,len,desc)) return FALSE;
  d->cfg=desc[5];
  for (i=0;i+8<len;i+=desc[i]) {
    if (desc[i+1]==4 && desc[i+5]==9) hub=TRUE;
    if (!desc[i]) break;
  }
  if (hub) {
    if (!V3LCtl(d,0,9,d->cfg,0,0,NULL)) return FALSE;
    u=MAlloc(sizeof(V3CUsbDev)); //Keep it: this slot is for the next device
    MemCpy(u,d,sizeof(V3CUsbDev));
    V3LHub(u,depth);
    return TRUE;
  }
  if (!V3LCfgEps(d,desc,len)) {
    V3UsbLog("USB %d: not a disk, keyboard or mouse\n",addr);
    return FALSE;
  }
  if (d->kind==V3USBK_STOR) {
    d->q_in=V3LEpNew(d,d->ep_in,d->mps_in,1);
    d->q_out=V3LEpNew(d,d->ep_out,d->mps_out,1);
    if (h->type==V3LHC_UHCI) V3LPoolNew(d,V3L_POOL_STOR);
  }
  if (d->ep_intr) {
    d->q_intr=V3LEpNew(d,d->ep_intr,d->mps_intr,2);
    d->t_intr=V3LAlloc(64,64);
  }
  if (d->ep_ms) {
    d->q_ms=V3LEpNew(d,d->ep_ms,d->mps_ms,2);
    d->t_ms=V3LAlloc(64,64);
  }
  V3UsbLog("USB %d: kind %d, set config\n",addr,d->kind);
  if (!V3LCtl(d,0,9,d->cfg,0,0,NULL)) return FALSE;
  V3usb_dev_cnt++;
  if (d->ep_intr) {
    V3LCtl(d,0x21,0x0B,0,d->iface,0,NULL); //Boot protocol
    V3LCtl(d,0x21,0x0A,0,d->iface,0,NULL); //No idle reports
    V3UsbLog("USB keyboard %d\n",addr);
    V3LIntrQue(d,FALSE);
  }
  if (d->ep_ms) {
    V3LCtl(d,0x21,0x0B,0,d->ms_iface,0,NULL);
    V3LCtl(d,0x21,0x0A,0,d->ms_iface,0,NULL);
    V3UsbLog("USB mouse %d\n",addr);
    V3LIntrQue(d,TRUE);
  }
  if (d->kind==V3USBK_STOR && !V3usb_stor && V3l_stor_init) {
    if ((*V3l_stor_init)(d))
      V3usb_stor=d;
  }
  return TRUE;
}

Bool V3LSkip(I64 b,I64 dv,I64 f)
{//Realtek network chips' remote management USB function: no real ports.
  I64 id=PCIReadU32(b,dv,f,0);
  return (id&0xFFFF)==0x10EC;
}

U0 V3LScan(I64 cls,I64 type)
{
  I64 b,dv,f,p,sp,first=V3usb_lhc_cnt;
  V3CUsbLHc *h;
  Bool ok;
  for (b=0;b<256;b++)
    for (dv=0;dv<32;dv++)
      for (f=0;f<8;f++)
	if (V3usb_lhc_cnt<V3LHC_MAX && PCIReadU16(b,dv,f,0)!=0xFFFF &&
	      PCIReadU32(b,dv,f,8)>>8==cls && !V3LSkip(b,dv,f)) {
	  h=&V3usb_lhc[V3usb_lhc_cnt];
	  MemSet(h,0,sizeof(V3CUsbLHc));
	  h->type=type; h->bus=b; h->pdev=dv; h->fun=f;
	  h->next_addr=1;
	  ok=FALSE;
	  try {
	    switch (type) {
	      case V3LHC_EHCI: ok=V3EhciInit(h); break;
	      case V3LHC_OHCI: ok=V3OhciInit(h); break;
	      default:       ok=V3UhciInit(h);
	    }
	  } catch {
	    V3UsbLog("USB controller %02X:%02X.%d failed\n",b,dv,f);
	    Fs->catch_except=TRUE;
	  }
	  if (ok) V3usb_lhc_cnt++;
	}
  if (V3usb_lhc_cnt==first) return;
  Busy(100000);
  for (b=first;b<V3usb_lhc_cnt;b++) {
    h=&V3usb_lhc[b];
    for (p=0;p<h->ports;p++) {
      sp=0;
      switch (type) {
	case V3LHC_EHCI: sp=V3EPortReset(h,p); break;
	case V3LHC_OHCI: sp=V3OPortReset(h,p); break;
	default:       sp=V3UPortReset(h,p);
      }
      if (sp) V3LAttach(h,sp,0,0,0);
    }
  }
}

U0 V3LInit()
{//EHCI first: it gives its full and low speed devices to the companions.
  V3usb_lhc=CAlloc(V3LHC_MAX*sizeof(V3CUsbLHc));
  V3LScan(0x0C0320,V3LHC_EHCI);
  V3LScan(0x0C0310,V3LHC_OHCI);
  V3LScan(0x0C0300,V3LHC_UHCI);
}

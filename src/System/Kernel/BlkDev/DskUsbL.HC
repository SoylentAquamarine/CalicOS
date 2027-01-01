//DskUsbL.HC: EHCI (USB 2.0), OHCI and UHCI (USB 1.1) host controllers, and
//USB hubs. Included from DskUsb.HC, which has
//the device side (disk, keyboard, mouse) and the xHCI controller.
//Same model as the xHCI code: polled, no interrupts. Devices are found at boot
//and by UsbHotPlug (DskUsb.HC). Transfers run one at a time under usb_lock; only keyboard and mouse
//reports stay queued, and UsbPoll collects them.
//CalicOS maps memory 1:1 and its heap is below 4 GB, which OHCI and UHCI
//need (32-bit DMA only), so heap addresses go to the controller as they are.
//EHCI hands full and low speed devices on its root ports to its OHCI or UHCI
//companions; behind a high speed hub they use split transactions instead.
//Speeds are numbered as in xHCI: 1 full, 2 low, 3 high.

#define LHC_EHCI	1
#define LHC_OHCI	2
#define LHC_UHCI	3
#define LHC_MAX		8
#define L_POOL_CTL	80	//TDs: control transfers (UHCI: one per packet)
#define L_POOL_STOR	1100	//UHCI disk: 64 KiB in 64-byte packets
#define TP_LEN		512	//Apple trackpad report: header and up to 16 fingers (LTpRaw)

CUsbLHc *usb_lhc=NULL;
I64 usb_lhc_cnt=0;
Bool (*l_stor_init)(CUsbDev *d)=NULL; //UsbStorInit, defined after this file

U32 *LAlloc(I64 size,I64 align)
{
//From the code heap, always below 2 GiB: these controllers have 32-bit addresses.
  return CAllocAligned(size,align,Fs->code_heap);
}

I64 LPhys(U8 *p)
{//Heap addresses are physical; NULL is the terminate value 1 in every list here.
  if (!p) return 1;
  return p(I64)&0xFFFFFFFF;
}

//************************************ The root ports, for UsbHotPlug

#define LP_ON		1	//Something is plugged in
#define LP_WORKS	2	//The port is enabled. The controller ends that when the device is pulled
#define LP_CHANGED	4
#define LP_LENT		8	//EHCI: a companion has this port now

I64 LPortRd(CUsbLHc *h,I64 p)
{//One read, nothing is changed. -1: the controller doesn't answer (all ones).
  I64 v,on=1,works=4,changed=2,res=0;
  switch (h->type) {
    case LHC_EHCI:
      v=XRd(h->op,0x44+p*4);
      if (v==0xFFFFFFFF) return -1;
      if (v&0x2000) {
	res=LP_LENT;
	on=0;
	works=0;
      }
      break;
    case LHC_OHCI:
      v=XRd(h->op,0x54+p*4);
      if (v==0xFFFFFFFF) return -1;
      works=2;
      changed=0x10000;
      break;
    default:
      v=InU16(h->io+0x10+p*2);
      if (v==0xFFFF) return -1;
  }
  if (v&on) res|=LP_ON;
  if (v&works) res|=LP_WORKS;
  if (v&changed) res|=LP_CHANGED;
  return res;
}

U0 LPortSeen(CUsbLHc *h,I64 p)
{//Clear "connection changed" and nothing else. Its bit is cleared by writing 1, and the other bits
//of that kind are written 0. "Enabled" is written as it was read: 0 would turn the port off.
  I64 off;
  switch (h->type) {
    case LHC_EHCI:
      off=0x44+p*4;
      XWr(h->op,off,XRd(h->op,off)&~0x2A|2);
      break;
    case LHC_OHCI:	//Here only the bits written 1 count
      XWr(h->op,0x54+p*4,0x10000);
      break;
    default:
      off=h->io+0x10+p*2;
      OutU16(off,InU16(off)&0x1004|2);
  }
}

Bool LHere(CUsbDev *d)
{//Is the root port it hangs on still connected?
  I64 v=LPortRd(d->lhc,d->port);
  return v>=0 && v&LP_ON;
}

Bool LHubSays(CUsbDev *d)
{//As XHubSays: did a hub on the way to d tell of a change on that port? Only a look at its message in
//memory. UsbHubLook takes it.
  CUsbDev *u;
  I64 n;
  Bool done;
  for (n=0;n<8 && d && d->up;n++) {
    u=d->up;
    if (u->q_intr && u->t_intr && !u->hub_off) {
      switch (u->lhc->type) {
	case LHC_EHCI: done=!(u->t_intr[2]&0x80); break;
	case LHC_OHCI: done=(u->q_intr[2]&~0xF)==u->q_intr[1]; break;
	default:       done=!(u->t_intr[1]&0x800000);
      }
      if (done && u->ctl[128+(d->up_port>>3)]&(1<<(d->up_port&7))) return TRUE;
    }
    d=u;
  }
  return FALSE;
}

Bool LGone(CUsbDev *d,F64 *_cut)
{//Asked while a transfer waits: was it pulled out? Once its root port is empty, nothing more comes. When
//its hub tells of a change it has a quarter of a second left: it may end without an error.
  if (!LHere(d)) return TRUE;
  if (LHubSays(d)) {
    if (!*_cut) *_cut=tS+0.25;
    else if (tS>*_cut) return TRUE;
  }
  return FALSE;
}

I64 LFrameNum(CUsbLHc *h)
{//The controller's own count of frames (1 ms each), 11 bits
  switch (h->type) {
    case LHC_EHCI: return XRd(h->op,0xC)>>3&0x7FF;
    case LHC_OHCI: return XRd(h->op,0x3C)&0x7FF;
  }
  return InU16(h->io+6)&0x7FF;
}

Bool LFrames(CUsbLHc *h,I64 n)
{//Wait until the controller itself has gone n frames further. A fixed wait isn't enough: one that is
//late would still be at work on something that was taken away. FALSE: it stands still.
  I64 i,f=LFrameNum(h);
  for (i=0;i<1000;i++) {
    if (((LFrameNum(h)-f)&0x7FF)>=n) return TRUE;
    Busy(100);
  }
  return FALSE;
}

I64 LAddrNew(CUsbLHc *h,I64 port,CUsbDev *up,I64 up_port)
{//A free USB address, 0 if there is none. It belongs to the root port, or to the hub's port, until that
//is unplugged: a device we can't use keeps its address too.
  I64 n,a;
  for (n=0;n<127;n++) {
    a=h->next_addr;
    if (++h->next_addr>127) h->next_addr=1;
    if (!h->addr_port[a]) {
      h->addr_port[a]=port+1;
      h->addr_hub[a]=0;
      h->addr_up[a]=up_port;
      if (up) h->addr_hub[a]=up->addr;
      return a;
    }
  }
  return 0;
}

U0 LAddrsFree(CUsbLHc *h,I64 port)
{
  I64 a;
  for (a=1;a<128;a++)
    if (h->addr_port[a]==port+1) h->addr_port[a]=0;
}

U0 LAddrsHub(CUsbDev *u,I64 up_port=0)
{//A port of hub u is empty, or u itself is gone (0). What was attached there and had an address of its own
//goes the same way in UsbTakeAway, before anything new comes.
  I64 a;
  CUsbLHc *h=u->lhc;
  for (a=1;a<128;a++)
    if (h->addr_port[a] && h->addr_hub[a]==u->addr && (!up_port || h->addr_up[a]==up_port))
      h->addr_port[a]=0;
}

//************************************ EHCI
//QH dwords: 0 link, 1 characteristics, 2 capabilities, 3 current qTD,
//4-11 overlay (4 next qTD, 5 alternate, 6 token, 7-11 buffers), 12-16 high buffers.
//qTD dwords: 0 next, 1 alternate, 2 token, 3-7 buffers, 8-12 high buffers.

U0 ETdSet(U32 *t,U32 *next,I64 pid,U8 *buf,I64 len,I64 tog)
{
  I64 i,p;
  p=buf(I64);
  t[0]=LPhys(next);
  t[1]=1;
  t[3]=p;
  p&=~0xFFF;
  for (i=1;i<5;i++)
    t[3+i]=p+i*0x1000;
  for (i=8;i<13;i++)
    t[i]=0;
  t[2]=0x80|(pid<<8)|(3<<10)|(len<<16)|(tog<<31);
}

U32 *EQhNew(CUsbLHc *h,CUsbDev *d,I64 ep,I64 mps,Bool ctl,Bool intr)
{
  U32 *q=LAlloc(128,128); //Not across a page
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
    h->periodic[0]=LPhys(q)|2;
  } else {
    q[0]=h->async[0];
    h->async[0]=LPhys(q)|2;
  }
  return q;
}

Bool ERun(CUsbDev *d,U32 *q,U32 *first,U32 *last,F64 secs,Bool bulk=FALSE)
{//Start a qTD chain on an idle QH and wait for it. bulk: a short packet ends the chain early.
  I64 n=secs*10000;
  U32 *t;
  U8 *op=d->lhc->op;
  Bool here=TRUE;
  F64 end=UsbWaitEnd(secs),cut=0;
  q[6]&=0x80000000; //Keep the data toggle, clear the status
  q[5]=1;
  q[4]=LPhys(first);
  while (n-->0) {
    if (q[6]&0x40 || last[2]&0x40)
      return FALSE;
    if (!(last[2]&0x80))
      return TRUE;
    if (bulk)
      for (t=first;t!=last;t+=16)
	if (!(t[2]&0x80) && t[2]>>16&0x7FFF)
	  return TRUE;
    if (end && LGone(d,&cut)) {	//Pulled out: nothing more comes
      here=FALSE;
      break;
    }
    if (!UsbPause(end,&n)) break;
  }
  if (here) UsbLog("EHCI transfer timeout, token %08X\n",last[2]);
  usb_l_timeout=TRUE;
//The controller may be working on it right now: stop its list before changing the queue.
  XWr(op,0,XRd(op,0)&~0x20);
  XWait(op,4,0x8000,0,0.05);
  q[4]=1;
  q[5]=1;
  q[6]&=~0x80;
  XWr(op,0,XRd(op,0)|0x20);
  XWait(op,4,0x8000,0x8000,0.05);
  return FALSE;
}

Bool ECtl(CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
{
  U32 *t0=d->t_pool,*t1=t0+16,*t2=t0+32,*nx=t2;
  I64 pid=0,spid=1;
  if (in) pid=1;
  if (len) {
    nx=t1;
    if (in) spid=0;
    ETdSet(t1,t2,pid,b,len,1);
  }
  ETdSet(t2,NULL,spid,NULL,0,1);
  ETdSet(t0,nx,2,s,8,0);
  return ERun(d,d->q_ctl,t0,t2,3.0);
}

Bool EBulk(CUsbDev *d,Bool in,U8 *buf,I64 len)
{//qTDs of 16 KiB: d->buf is 64 KiB aligned. After a short packet the controller would go on
//with the next qTD and put the disk's status there as data: e_stop, which never runs, ends it.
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
      ETdSet(t,t+16,pid,buf+i*0x4000,l,0);
    else
      ETdSet(t,NULL,pid,buf+i*0x4000,l,0);
    if (in) t[1]=LPhys(d->lhc->e_stop);
  }
  if (!ERun(d,q,d->t_pool,d->t_pool+(n-1)*16,5.0,TRUE))
    return FALSE;
  for (i=0;i<n;i++)
    usb_left+=d->t_pool[i*16+2]>>16&0x7FFF;
  return TRUE;
}

U0 EIntrQue(U32 *q,U32 *t,U8 *buf,I64 len)
{
  ETdSet(t,NULL,1,buf,len,0);
  t[14]=FALSE;	//Ours, behind what the controller uses: see LQueHolds
  q[6]&=0x80000000;
  q[4]=LPhys(t);
}

Bool LQueHolds(U32 *ours)
{//The TD is done, but the queue hasn't let go of it. TRUE: wait. It has 10 ms from the first look on.
//ours[0]: when that was, if ours[1].
  if (!ours[1]) {
    ours[0]=cnts.jiffies;
    ours[1]=TRUE;
    return TRUE;
  }
  return (cnts.jiffies-ours[0])&0xFFFFFFFF<10*JIFFY_FREQ/1000;
}

I64 EIntrDone(U32 *q,U32 *t,I64 len)
{//-1 still waiting, -2 failed, else bytes received.
//The controller finishes the TD first and its own copy in the queue after that. Who queues the next
//one in between has it overwritten, and the keyboard is silent for ever (seen in QEMU). So wait until
//the queue has let go of it, 10 ms at most.
  I64 tok=t[2];
  if (tok&0x80) return -1;
  if (!(q[4]&1) || q[6]&0x80)
    if (LQueHolds(t+13)) return -1;
  if (tok&0x40) return -2;
  return len-(tok>>16&0x7FFF);
}

Bool EhciInit(CUsbLHc *h)
{
  I64 bar,v,x,n,i;
  U8 *cap;
  bar=PCIReadU32(h->bus,h->pdev,h->fun,0x10)&~0xF;
  UsbLog("EHCI %02X:%02X.%d BAR %X\n",h->bus,h->pdev,h->fun,bar);
  if (!bar || !(cap=MmioMap(bar,0x1000)))
    return FALSE;
  PCIWriteU16(h->bus,h->pdev,h->fun,4,PCIReadU16(h->bus,h->pdev,h->fun,4)|6);
  h->op=cap+(XRd(cap,0)&0xFF);
  v=XRd(cap,4);
  h->ports=v&15;
  h->ncc=v>>12&15;
//Take it from the BIOS: USB legacy support capability in PCI config space.
  x=XRd(cap,8)>>8&0xFF;
  n=0;
  while (x>=0x40 && n++<16) {
    v=PCIReadU32(h->bus,h->pdev,h->fun,x);
    if ((v&0xFF)==1) {
      if (v&(1<<16)) {
	PCIWriteU8(h->bus,h->pdev,h->fun,x+3,1);
	for (i=0;i<10000 && PCIReadU32(h->bus,h->pdev,h->fun,x)&(1<<16);i++)
	  Busy(100);
	if (i==10000) UsbLog("EHCI BIOS did not let go\n");
      }
      PCIWriteU32(h->bus,h->pdev,h->fun,x+4,0xE0000000);
      break;
    }
    x=v>>8&0xFF;
  }
  XWr(h->op,0,0);
  if (!XWait(h->op,4,1<<12,1<<12,1.0)) {
    UsbLog("EHCI will not halt\n");
    return FALSE;
  }
  XWr(h->op,0,2);
  if (!XWait(h->op,0,2,0,1.0)) {
    UsbLog("EHCI reset failed\n");
    return FALSE;
  }
  h->e_stop=LAlloc(64,64);
  h->e_stop[0]=1;
  h->e_stop[1]=1;
  h->e_stop[2]=0x40; //Halted
  h->async=LAlloc(128,128); //Head of the async ring: never executes
  h->async[0]=LPhys(h->async)|2;
  h->async[1]=1<<15;
  h->async[4]=1;
  h->async[5]=1;
  h->async[6]=0x40;
  h->periodic=LAlloc(128,128); //Every frame starts here: never executes
  h->periodic[0]=1;
  h->periodic[4]=1;
  h->periodic[5]=1;
  h->periodic[6]=0x40;
  h->frames=LAlloc(4096,4096);
  for (i=0;i<1024;i++)
    h->frames[i]=LPhys(h->periodic)|2;
  XWr(h->op,8,0);
  XWr(h->op,0x10,0);
  XWr(h->op,0x14,LPhys(h->frames));
  XWr(h->op,0x18,LPhys(h->async));
  XWr(h->op,0,0x80000|0x30|1); //Run, periodic and async schedules on
  if (!XWait(h->op,4,1<<12,0,1.0)) {
    UsbLog("EHCI will not run\n");
    return FALSE;
  }
  XWr(h->op,0x40,1); //Route every port to EHCI
  Busy(5000);
  for (i=0;i<h->ports;i++) {
    v=XRd(h->op,0x44+i*4);
    XWr(h->op,0x44+i*4,(v&~0x2E)|0x1000); //Port power
  }
  UsbLog("EHCI ports %d, companions %d\n",h->ports,h->ncc);
  return TRUE;
}

I64 EPortReset(CUsbLHc *h,I64 p)
{//High speed: 3. Full and low speed go to the companion: 0.
  I64 off=0x44+p*4,v=XRd(h->op,off);
  if (!(v&1)) return 0;
  UsbLog("EHCI port %d: PORTSC %08X\n",p+1,v);
  if ((v>>10&3)==1) {
    XWr(h->op,off,(v&~0x2E)|0x2000);
    return 0;
  }
  v&=~0x2E;
  XWr(h->op,off,v|0x100);
  UsbRest(50);
  //End the reset from a fresh read, keeping "enabled" (bit 2): VirtualBox sets it at once,
  //and writing it as 0 turns the port off again. The change bits (1, 3, 5) are written 0.
  XWr(h->op,off,XRd(h->op,off)&~0x12A);
  XRest(h->op,off,0x100,0,0.1);
  UsbRest(5);
  v=XRd(h->op,off);
  if (v&4) return 3;
  XWr(h->op,off,(v&~0x2E)|0x2000);
  return 0;
}

//************************************ OHCI
//ED dwords: 0 flags, 1 tail TD, 2 head TD (bit 0 halted, bit 1 toggle), 3 next ED.
//TD dwords: 0 flags, 1 current buffer, 2 next TD, 3 buffer end.
//An ED's queue ends with an unused tail TD; the queue is empty when head==tail.

U0 OTdSet(U32 *t,U32 *next,I64 dp,U8 *buf,I64 len,I64 tog)
{//dp 0 SETUP, 1 OUT, 2 IN. tog 0 from the ED, 2 DATA0, 3 DATA1.
  t[0]=(0xF<<28)|(tog<<24)|(7<<21)|(dp<<19)|(1<<18);
  if (len) {
    t[1]=buf(I64);
    t[3]=buf(I64)+len-1;
  } else {
    t[1]=0;
    t[3]=0;
  }
  t[2]=LPhys(next);
}

U32 *OEdNew(CUsbLHc *h,CUsbDev *d,I64 ep,I64 mps,U32 *list)
{
  U32 *e=LAlloc(16,16),*tail=LAlloc(32,32);
  e[0]=d->addr|(ep<<7)|(mps<<16);
  if (d->speed==2) e[0]|=1<<13;
  e[1]=LPhys(tail);
  e[2]=LPhys(tail);
  e[3]=list[3];
  list[3]=LPhys(e);
  return e;
}

U0 OStart(U32 *e,U32 *first)
{//Hand an idle ED a TD chain that ends at its tail TD.
  e[0]|=1<<14;
  e[2]=LPhys(first)|(e[2]&2);
  e[0]&=~(1<<14);
}

Bool ORun(CUsbDev *d,U32 *e,U32 *first,I64 kick,F64 secs)
{
  I64 n=secs*10000;
  CUsbLHc *h=d->lhc;
  Bool here=TRUE;
  F64 end=UsbWaitEnd(secs),cut=0;
  OStart(e,first);
  XWr(h->op,8,kick);
  while (n-->0) {
    if (e[2]&1) {
      e[2]=e[1]|(e[2]&2); //Drop what is left, clear the halt
      return FALSE;
    }
    if ((e[2]&~0xF)==e[1])
      return TRUE;
    if (end && LGone(d,&cut)) {
      here=FALSE;
      break;
    }
    if (!UsbPause(end,&n)) break;
  }
  if (here) UsbLog("OHCI transfer timeout\n");
  usb_l_timeout=TRUE;
  e[0]|=1<<14;	//Skip this queue. The controller must have seen that before its TDs go
  if (!LFrames(h,3)) UsbLog("OHCI: the controller stands still\n");
  e[2]=e[1]|(e[2]&2);
  e[0]&=~(1<<14);
  return FALSE;
}

Bool OCtl(CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
{
  U32 *t0=d->t_pool,*t1=t0+8,*t2=t0+16,*nx=t2,*tail;
  I64 dp=1,sdp=2;
  tail=d->q_ctl[1](U32 *);
  if (in) dp=2;
  if (len) {
    nx=t1;
    if (in) sdp=1;
    OTdSet(t1,t2,dp,b,len,3);
  }
  OTdSet(t2,tail,sdp,NULL,0,3);
  OTdSet(t0,nx,0,s,8,2);
  return ORun(d,d->q_ctl,t0,2,3.0);
}

Bool OBulk(CUsbDev *d,Bool in,U8 *buf,I64 len)
{//TDs of 4 KiB: d->buf is 64 KiB aligned.
  U32 *e=d->q_out,*t,*tail;
  I64 i,n=(len+0xFFF)/0x1000,l,dp=1;
  if (!n) n=1;
  if (in) {
    e=d->q_in;
    dp=2;
  }
  tail=e[1](U32 *);
  if (!in && d->mps_out && len>32*d->mps_out) {
//Not more than 32 packets at a time to the disk. The controller may do them all within one frame, and
//QEMU's takes more for a list without an end and stops for good, keyboard and mouse included.
    for (i=0;i<len;i+=l) {
      l=MinI64(len-i,32*d->mps_out);
      OTdSet(d->t_pool,tail,dp,buf+i,l,0);
      if (!ORun(d,e,d->t_pool,4,5.0))
	return FALSE;
    }
    return TRUE;
  }
  for (i=0;i<n;i++) {
    t=d->t_pool+i*8;
    l=len-i*0x1000;
    if (l>0x1000) l=0x1000;
    if (i+1<n) {
      OTdSet(t,t+8,dp,buf+i*0x1000,l,0);
      t[0]&=~(1<<18); //A short packet stops here, or the status would land in the next TD
    } else
      OTdSet(t,tail,dp,buf+i*0x1000,l,0);
  }
  if (!ORun(d,e,d->t_pool,4,5.0))
    return FALSE;
  if (len && t[1])
    usb_left=t[3]-t[1]+1;
  return TRUE;
}

U0 OIntrQue(U32 *e,U32 *t,U8 *buf,I64 len)
{
  OTdSet(t,e[1](U32 *),2,buf,len,0);
  OStart(e,t);
}

I64 OIntrDone(U32 *e,U32 *t,U8 *buf,I64 len)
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

Bool OhciInit(CUsbLHc *h)
{
  I64 bar,fi,i,v;
  bar=PCIReadU32(h->bus,h->pdev,h->fun,0x10)&~0xF;
  UsbLog("OHCI %02X:%02X.%d BAR %X\n",h->bus,h->pdev,h->fun,bar);
  if (!bar || !(h->op=MmioMap(bar,0x1000)))
    return FALSE;
  PCIWriteU16(h->bus,h->pdev,h->fun,4,PCIReadU16(h->bus,h->pdev,h->fun,4)|6);
  if (XRd(h->op,4)&0x100) {//The BIOS (SMM) owns it: ask for it
    XWr(h->op,8,8);
    if (!XWait(h->op,4,0x100,0,1.0))
      UsbLog("OHCI BIOS did not let go\n");
  }
  XWr(h->op,0x14,0xC000007F); //No interrupts
  fi=XRd(h->op,0x34)&0x3FFF;
  if (!fi) fi=0x2EDF;
  XWr(h->op,8,1);
  if (!XWait(h->op,8,1,0,0.1)) {
    UsbLog("OHCI reset failed\n");
    return FALSE;
  }
//Suspended now: must be made operational within 2 ms.
  h->hcca=LAlloc(256,256);
  h->ctl_ed=LAlloc(16,16);
  h->bulk_ed=LAlloc(16,16);
  h->intr_ed=LAlloc(16,16);
  h->ctl_ed[0]=1<<14; //Skip: list heads only
  h->bulk_ed[0]=1<<14;
  h->intr_ed[0]=1<<14;
  for (i=0;i<32;i++)
    h->hcca[i]=LPhys(h->intr_ed);
  XWr(h->op,0x18,LPhys(h->hcca));
  XWr(h->op,0x20,LPhys(h->ctl_ed));
  XWr(h->op,0x28,LPhys(h->bulk_ed));
  v=(XRd(h->op,0x34)&0x80000000)^0x80000000;
  XWr(h->op,0x34,v|(((fi-210)*6/7)<<16)|fi);
  XWr(h->op,0x40,fi*9/10);
  XWr(h->op,4,0x80|0x30|4|3); //Operational; bulk, control, periodic lists
  XWr(h->op,0xC,0xFFFFFFFF);
  XWr(h->op,0x50,0x10000); //Power the ports
  v=XRd(h->op,0x48);
  h->ports=v&0xFF;
  if (h->ports>15) h->ports=15;
  for (i=0;i<h->ports;i++)
    XWr(h->op,0x54+i*4,0x100);
  Busy((v>>24&0xFF)*2000+20000);
  UsbLog("OHCI ports %d\n",h->ports);
  return TRUE;
}

I64 OPortReset(CUsbLHc *h,I64 p)
{//Full speed 1, low speed 2, nothing 0.
  I64 off=0x54+p*4,v=XRd(h->op,off);
  if (!(v&1)) return 0;
  UsbLog("OHCI port %d: status %08X\n",p+1,v);
  XWr(h->op,off,0x10);
  XRest(h->op,off,0x100000,0x100000,0.5);
  XWr(h->op,off,0x1F0000); //Clear the change bits
  UsbRest(20);
  v=XRd(h->op,off);
  if (!(v&2)) return 0;
  if (v&0x200) return 2;
  return 1;
}

//************************************ UHCI
//QH dwords: 0 next (bit 1 QH), 1 element. TD dwords: 0 next (bit 2 depth
//first), 1 control and status, 2 token, 3 buffer. One TD per packet, and
//the data toggles are ours to keep.

U0 UTdSet(U32 *t,U32 *next,CUsbDev *d,I64 ep,I64 pid,I64 tog,U8 *buf,I64 len)
{
  I64 ml=0x7FF;
  if (len) ml=len-1;
  if (next)
    t[0]=LPhys(next)|4;
  else
    t[0]=1;
  t[1]=(1<<23)|(3<<27);
  if (pid==0x69) t[1]|=1<<29; //Stop the queue on a short packet
  if (d->speed==2) t[1]|=1<<26;
  t[2]=pid|(d->addr<<8)|(ep<<15)|(tog<<19)|(ml<<21);
  t[3]=buf(I64);
}

I64 UWait(CUsbDev *d,U32 *t,I64 n,F64 secs,Bool *_short)
{//Run TDs t[0..n) on the controller's queue. Returns how many packets went through, -1 on failure.
  I64 i,s,c=secs*10000;
  U32 *q=d->lhc->async;
  Bool here=TRUE;
  F64 end=UsbWaitEnd(secs),cut=0;
  *_short=FALSE;
  q[1]=LPhys(t);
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
    if (end && LGone(d,&cut)) {
      here=FALSE;
      break;
    }
    if (!UsbPause(end,&c)) break;
  }
  if (here) UsbLog("UHCI transfer timeout\n");
  usb_l_timeout=TRUE;
  q[1]=1;
  LFrames(d->lhc,2);	//It may be working on a TD in this frame
  return -1;
}

Bool UCtl(CUsbDev *d,U8 *s,U8 *b,I64 len,Bool in)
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
    UTdSet(t+n*8,t+(n+1)*8,d,0,pid,tog,b+i,l);
    tog^=1;
    n++;
  }
  UTdSet(t+n*8,NULL,d,0,spid,1,NULL,0);
  UTdSet(t,t+8,d,0,0x2D,0,s,8);
  i=UWait(d,t,n+1,3.0,&sh);
  if (i<0) return FALSE;
  if (sh) //A short IN stops the queue: still owe the status stage
    return UWait(d,t+n*8,1,3.0,&sh)==1;
  return TRUE;
}

Bool UBulk(CUsbDev *d,Bool in,U8 *buf,I64 len)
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
    UTdSet(t+n*8,t+(n+1)*8,d,ep,pid,tog,buf+i,l);
    tog^=1;
    n++;
  }
  if (!n) return TRUE;
  t[(n-1)*8]=1;
  i=UWait(d,t,n,5.0,&sh);
  if (i<0) return FALSE;
  *tg^=i&1;
  usb_left=len;
  for (n=0;n<i;n++)
    usb_left-=(t[n*8+1]+1)&0x7FF;
  return TRUE;
}

U0 UIntrQue(CUsbDev *d,U32 *q,U32 *t,I64 ep,I64 tog,U8 *buf,I64 len)
{
  UTdSet(t,NULL,d,ep&15,0x69,tog,buf,len);
  t[5]=FALSE;	//Ours: the controller uses four. See LQueHolds
  q[1]=LPhys(t);
}

I64 UIntrDone(U32 *q,U32 *t)
{//As EIntrDone: the queue lets go of the TD a moment after the TD is done.
  I64 s=t[1];
  if (s&0x800000) return -1;
  if (!(q[1]&1))
    if (LQueHolds(t+4)) return -1;
  if (s&0x760000) return -2;
  return (s+1)&0x7FF;
}

U32 *UQhNew(CUsbLHc *h)
{//An interrupt QH, first in every frame.
  U32 *q=LAlloc(16,16);
  q[1]=1;
  q[0]=h->periodic[0];
  h->periodic[0]=LPhys(q)|2;
  return q;
}

Bool UhciInit(CUsbLHc *h)
{
  I64 i,v;
  h->io=PCIReadU32(h->bus,h->pdev,h->fun,0x20)&~3;
  UsbLog("UHCI %02X:%02X.%d I/O %X\n",h->bus,h->pdev,h->fun,h->io);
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
  h->async=LAlloc(16,16); //Control and bulk: one transfer at a time
  h->async[0]=1;
  h->async[1]=1;
  h->periodic=LAlloc(16,16); //Interrupt QHs hang off this one
  h->periodic[0]=LPhys(h->async)|2;
  h->periodic[1]=1;
  h->frames=LAlloc(4096,4096);
  for (i=0;i<1024;i++)
    h->frames[i]=LPhys(h->periodic)|2;
  OutU32(h->io+8,LPhys(h->frames));
  OutU16(h->io+6,0);
  OutU8(h->io+0xC,0x40);
  OutU16(h->io,0xC1); //Run, configured, 64-byte packets
  h->ports=0;
  while (h->ports<8) {
    v=InU16(h->io+0x10+h->ports*2);
    if (v==0xFFFF || !(v&0x80)) break;
    h->ports++;
  }
  UsbLog("UHCI ports %d\n",h->ports);
  return TRUE;
}

I64 UPortReset(CUsbLHc *h,I64 p)
{
  I64 off=h->io+0x10+p*2,v=InU16(off),i;
  if (!(v&1)) return 0;
  UsbLog("UHCI port %d: status %04X\n",p+1,v);
  OutU16(off,0x200);
  UsbRest(58);
  OutU16(off,0);
  Busy(1000);
  for (i=0;i<10;i++) {
    v=InU16(off);
    if (!(v&1) || v&4) break;
    OutU16(off,0xE);
    UsbRest(10);
  }
  v=InU16(off);
  if (!(v&4)) return 0;
  if (v&0x100) return 2;
  return 1;
}

//************************************ Any of the three

Bool LCtl(CUsbDev *d,I64 rt,I64 req,I64 val,I64 idx,I64 len,U8 *buf)
{//Control transfer on endpoint 0. Data goes through d->ctl+512, len<=512.
  U8 *s=d->ctl+448,*b=d->ctl+512;
  Bool res,in=FALSE;
  if (rt&0x80) in=TRUE;
  s[0]=rt; s[1]=req; s[2]=val; s[3]=val>>8;
  s[4]=idx; s[5]=idx>>8; s[6]=len; s[7]=len>>8;
  if (len && !in) MemCpy(b,buf,len);
  switch (d->lhc->type) {
    case LHC_EHCI: res=ECtl(d,s,b,len,in); break;
    case LHC_OHCI: res=OCtl(d,s,b,len,in); break;
    default:       res=UCtl(d,s,b,len,in);
  }
  if (res && len && in) MemCpy(buf,b,len);
  return res;
}

U0 LHaltClear(CUsbDev *d,Bool in)
{//After a stall: clear it on the device, then reset our side and the toggle.
  I64 ep=d->ep_out;
  if (in) ep=d->ep_in;
  LCtl(d,2,1,0,ep,0,NULL);
  switch (d->lhc->type) {
    case LHC_EHCI:
      if (in) {
	d->q_in[4]=1; d->q_in[6]=0;
      } else {
	d->q_out[4]=1; d->q_out[6]=0;
      }
      break;
    case LHC_OHCI:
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

Bool LBulk(CUsbDev *d,Bool in,U8 *buf,I64 len)
{
  Bool res;
  usb_l_timeout=FALSE;
  switch (d->lhc->type) {
    case LHC_EHCI: res=EBulk(d,in,buf,len); break;
    case LHC_OHCI: res=OBulk(d,in,buf,len); break;
    default:       res=UBulk(d,in,buf,len);
  }
  if (!res) LHaltClear(d,in);
  if (usb_l_timeout)
    d->timeouts++; //See UsbXfer
  else if (res)
    d->timeouts=0;
  return res;
}

I64 LIntrLen(I64 mps)
{
  if (mps>8) return 8;
  return mps;
}

I64 LMsLen(CUsbDev *d)
{//Game controllers and tablets send longer messages than mice. d->ctl has room for 64 there.
  if (d->ms_abs) return MinI64(d->mps_ms,64);
  return LIntrLen(d->mps_ms);
}

U0 LIntrQue(CUsbDev *d,Bool ms)
{
  U32 *q=d->q_intr,*t=d->t_intr;
  U8 *buf=d->ctl+128;
  I64 len=LIntrLen(d->mps_intr),ep=d->ep_intr,tog=d->tog_intr;
  if (ms) {
    q=d->q_ms; t=d->t_ms; buf=d->ctl+192;
    len=LMsLen(d); ep=d->ep_ms; tog=d->tog_ms;
    if (d->tp_on) {
      buf=d->tp_buf; len=TP_LEN;
    }
  }
  if (d->hub_n) MemSet(buf,0,8);	//LHubSays reads it
  switch (d->lhc->type) {
    case LHC_EHCI: EIntrQue(q,t,buf,len); break;
    case LHC_OHCI: OIntrQue(q,t,buf,len); break;
    default:       UIntrQue(d,q,t,ep,tog,buf,len);
  }
}

I64 LIntrDone(CUsbDev *d,Bool ms)
{//-1 still waiting, -2 failed, else bytes received.
  U32 *q=d->q_intr,*t=d->t_intr;
  U8 *buf=d->ctl+128;
  I64 len=LIntrLen(d->mps_intr),n;
  if (ms) {
    q=d->q_ms; t=d->t_ms; buf=d->ctl+192; len=LMsLen(d);
    if (d->tp_on) {
      buf=d->tp_buf; len=TP_LEN;
    }
  }
  switch (d->lhc->type) {
    case LHC_EHCI: return EIntrDone(q,t,len);
    case LHC_OHCI: return OIntrDone(q,t,buf,len);
    default:
      n=UIntrDone(q,t);
      if (n>=0) {
	if (ms)
	  d->tog_ms^=1;
	else
	  d->tog_intr^=1;
      }
      return n;
  }
}

//************************************ Apple trackpad
//The MacBook and MacBook Pro trackpads of 2008-2009 (Apple "Wellspring" 2, 3, 4 and 4A) work
//as a plain boot mouse until they are switched to their own touch mode. Then they send the
//fingers instead: one finger moves the pointer, two scroll, the pad's press is the button.
//Layout as in Linux's bcm5974 driver, its type 2: a 30-byte header with the button in byte 15,
//then 28 bytes a finger (absolute x at 2, y at 4, touch size at 16; y grows upwards).
#define TP_HEAD		30
#define TP_FSIZE	28
//The pad of the 2009 MacBook Pro has about 91 units a millimeter. A slow finger moves the pointer
//5 pixels a millimeter, a quick one 23, so a swipe goes across the screen.
#define TP_SLOW		18.0	//Pad units a pixel, up to 2.3 units a millisecond (25 mm a second)
#define TP_FAST		4.0	//from 27 units a millisecond (300 mm a second)
#define TP_START	28	//Units until a finger that was put down, or pressed, moves the pointer
#define TP_SCROLL	120	//Pad units a wheel step

Bool LTpIs(I64 id)
{
  if (id>>16!=0x05AC) return FALSE;
  switch (id&0xFFFF) {
    case 0x0230: case 0x0231: case 0x0232:	//Wellspring 2
    case 0x0236: case 0x0237: case 0x0238:	//Wellspring 3: MacBook Pro 5,1
    case 0x023F: case 0x0240: case 0x0241:	//Wellspring 4
    case 0x0242: case 0x0243: case 0x0244:	//Wellspring 4A
      return TRUE;
  }
  return FALSE;
}

I64 TpS16(U8 *p)
{
  I64 v=p[0]|(p[1]<<8);
  if (v&0x8000) v-=0x10000;
  return v;
}

I64 TpClamp(I64 v)
{
  if (v>127) return 127;
  if (v<-127) return -127;
  return v;
}

U0 TpPoint(CUsbDev *d,I64 nf,I64 dx,I64 dy,I64 b)
{//One finger moves the pointer. tp_fx and tp_fy count what a new finger moved before it starts.
  I64 n,t=cnts.jiffies-d->tp_t;
  F64 v,a,g;
  d->tp_t=cnts.jiffies;
  if (nf!=1 || b!=d->tp_b) {	//Lifted, scrolling, or the pad's button: pressing it moves the finger
    d->tp_b=b;
    d->tp_fx=d->tp_fy=0;
    d->tp_v=d->tp_mx=d->tp_my=0;
    return;
  }
  if (AbsI64(d->tp_fx)+AbsI64(d->tp_fy)<TP_START) {
    d->tp_fx+=dx;
    d->tp_fy+=dy;
    n=AbsI64(d->tp_fx)+AbsI64(d->tp_fy);
    if (n<TP_START) return;
    dx=d->tp_fx*(n-TP_START)/n;	//What goes beyond it counts at once
    dy=d->tp_fy*(n-TP_START)/n;
  }
  t=ClampI64(t,4,50);
  v=Sqrt(dx*dx+dy*dy)/t;
  d->tp_v=(d->tp_v+v)/2;
  g=Clamp((d->tp_v-2.3)/(27-2.3),0,1);	//0 slow, 1 fast
  a=Clamp(0.4+2*g,0,1);			//A slow finger trembles: take 0.4 of the new and 0.6 of the old
  d->tp_mx=a*dx+(1-a)*d->tp_mx;
  d->tp_my=a*dy+(1-a)*d->tp_my;
  g=1/TP_SLOW+g*(1/TP_FAST-1/TP_SLOW);
  MsMove(d->tp_mx*g*ms_pad_speed,-d->tp_my*g*ms_pad_speed);	//The pad's y points up
}

U0 TpRep(CUsbDev *d,U8 *r,I64 n)
{//One touch report -> a boot mouse report for UsbMsRep.
  I64 i,nf=0,x=0,y=0,dx=0,dy=0,dz=0;
  U8 *f,m[4];
  if (n<TP_HEAD) return;
  for (i=TP_HEAD;i+TP_FSIZE<=n;i+=TP_FSIZE) {
    f=r+i;
    if (TpS16(f+16)>0) {
      x+=TpS16(f+2);
      y+=TpS16(f+4);
      nf++;
    }
  }
  if (nf) {
    x/=nf;
    y/=nf;
    if (nf==d->tp_nf) {
      dx=x-d->tp_ax;
      dy=y-d->tp_ay;
    }
  }
  d->tp_nf=nf; d->tp_ax=x; d->tp_ay=y;
  if (nf>=2) {//Two fingers scroll, as on the Mac: fingers up, the page moves up
    d->tp_sy+=dy;
    dz=d->tp_sy/TP_SCROLL;
    d->tp_sy-=dz*TP_SCROLL;
    dx=0; dy=0;
  } else
    d->tp_sy=0;
  m[0]=0;
  if (r[15]) m[0]=1;
  TpPoint(d,nf,dx,dy,m[0]);
  m[1]=m[2]=0;
  m[3]=TpClamp(-dz);
  UsbMsRep(m,4);
}

Bool LTpMode(CUsbDev *d)
{//Touch mode on. A switch the pad gets while it still has a mouse report to deliver is ignored,
//and it stays a mouse. From mouse mode, a pause and then the switch works (Linux does the same).
  U8 b[8];
  if (!LCtl(d,0xA1,1,0x300,0,8,b)) return FALSE;
  b[0]=8;
  if (!LCtl(d,0x21,9,0x300,0,8,b)) return FALSE;
  Busy(2000);
  b[0]=1;
  return LCtl(d,0x21,9,0x300,0,8,b);
}

U0 LTpAgain(CUsbDev *d,I64 n)
{//Every report has n bytes; 8 is a mouse report, so the pad isn't in touch mode. Switch again, at
//most once a second. After five in a row that didn't help, leave it: a failed one takes seconds.
//Not while another transfer is under way (UsbPause): the next report asks again.
  if (usb_polling==2) return;
  if (n>=TP_HEAD) d->tp_tries=0;
  else if (n==8 && d->tp_tries<5 && tS>d->tp_time+1) {
    d->tp_tries++;
    if (LTpMode(d)) UsbLog("Trackpad: was a mouse, touch mode again\n");
    else UsbLog("Trackpad: touch mode refused\n");
    d->tp_time=tS;
  }
}

#define TB_LEN		8
U0 LTpMouseQue(CUsbDev *d)
{
  if (d->lhc->type==LHC_EHCI)
    EIntrQue(d->tb_q,d->tb_t,d->tb_buf,TB_LEN);
  else
    OIntrQue(d->tb_q,d->tb_t,d->tb_buf,TB_LEN);
}

U0 LTpMouse(CUsbDev *d)
{//The pad's mouse channel must be read in touch mode too. One mouse message left waiting there and
//the pad ignores every switch to touch mode; until a switch works, the movements come there.
  I64 n;
  U8 *r=d->tb_buf;
  if (!d->tb_q) return;
  if (d->lhc->type==LHC_EHCI)
    n=EIntrDone(d->tb_q,d->tb_t,TB_LEN);
  else
    n=OIntrDone(d->tb_q,d->tb_t,r,TB_LEN);
  if (n==-1) return;
  if (n>=3) {
    if (d->tb_n++<3)
      UsbLog("Trackpad: mouse channel, %d bytes: %02X %02X %02X %02X\n",n,r[0],r[1],r[2],r[3]);
    UsbMsRep(r,n);
  }
  LTpMouseQue(d);	//Before the switch: nothing may be left waiting
  if (n>=3) LTpAgain(d,8);
}

U0 LTpMsRep(CUsbDev *d,U8 *r)
{//A mouse message on the touch channel: 2, buttons, x, y. The movement only counts while the mouse
//channel is silent, or it would count twice.
  U8 m[4];
  if (d->tp_n8++<3)
    UsbLog("Trackpad: touch channel, 8 bytes: %02X %02X %02X %02X\n",r[0],r[1],r[2],r[3]);
  if (r[0]!=2) return;
  m[0]=r[1]&7;
  m[1]=0; m[2]=0; m[3]=0;
  if (!d->tb_n) {
    m[1]=r[2]; m[2]=r[3];
  }
  UsbMsRep(m,4);
}

U0 LPoll()
{//From UsbPoll, under usb_lock: keyboard and mouse reports, key repeat.
  I64 i,n;
  CUsbDev *d;
  for (i=0;i<usb_dev_cnt;i++) {
    d=&usb_dev[i];
    if (d->lhc && !d->gone) {
      if (d->ep_intr) {
	n=LIntrDone(d,FALSE);
	if (n!=-1) {
	  if (n>=8) UsbKbdRep(d,d->ctl+128);
	  LIntrQue(d,FALSE);
	}
	if (d->rpt_key && tS>d->rpt_time) {
	  UsbKey(UsbKCode(d->rpt_key),FALSE);
	  d->rpt_time=tS+0.033;
	}
      }
      if (d->ep_ms) {
	n=LIntrDone(d,TRUE);
	if (n!=-1) {
	  if (d->tp_on) {
	    if (n>=0) {
	      if (n==8) LTpMsRep(d,d->tp_buf);
	      TpRep(d,d->tp_buf,n);
	      LTpAgain(d,n);
	    }
	  } else if (d->ms_abs)
	    UsbAbsRep(d,d->ctl+192,n);
	  else if (n>=3)
	    UsbMsRep(d->ctl+192,n);
	  LIntrQue(d,TRUE);
	}
	if (d->tp_on) LTpMouse(d);
      }
    }
  }
}

U32 *LEpNew(CUsbDev *d,I64 ep,I64 mps,I64 kind)
{//kind 0 control, 1 bulk, 2 interrupt. UHCI: only interrupt endpoints get a QH.
  CUsbLHc *h=d->lhc;
  switch (h->type) {
    case LHC_EHCI:
      return EQhNew(h,d,ep&15,mps,kind==0,kind==2);
    case LHC_OHCI:
      if (kind==0) return OEdNew(h,d,0,mps,h->ctl_ed);
      if (kind==1) return OEdNew(h,d,ep&15,mps,h->bulk_ed);
      return OEdNew(h,d,ep&15,mps,h->intr_ed);
  }
  if (kind==2) return UQhNew(h);
  return NULL;
}

Bool LTpRaw(CUsbDev *d,U8 *c,I64 len)
{//Switch an Apple trackpad to its touch mode: feature report 0x300 on interface 0, byte 0
//is 1 for touch mode (8 is the mouse mode), as bcm5974 does. FALSE leaves it a boot mouse.
  U8 b[8];
  I64 i,cls=-1,sub=-1,ifc=-1,ep=0,mps=0,tp_if=0;
  if (!LTpIs(d->id)) return FALSE;
  for (i=0;i+2<=len && c[i];i+=c[i]) {//The touch reports come on the HID interface that
    if (c[i+1]==4) {//is not a boot device (MacBook Pro 5,1: interface 1, endpoint 81)
      cls=c[i+5]; sub=c[i+6]; ifc=c[i+2];
      UsbLog("Trackpad: interface %d class %d/%d/%d\n",c[i+2],c[i+5],c[i+6],c[i+7]);
    }
    if (c[i+1]==5) {
      UsbLog("Trackpad:   endpoint %X type %d size %d\n",c[i+2],c[i+3]&3,c[i+4]|(c[i+5]<<8));
      if (!ep && cls==3 && !sub && (c[i+3]&3)==3 && (c[i+2]&0x80)) {
	ep=c[i+2]; mps=(c[i+4]|(c[i+5]<<8))&0x7FF;
	tp_if=ifc;
      }
    }
  }
  if (d->lhc->type==LHC_UHCI) {
    UsbLog("Trackpad: on UHCI, stays a mouse\n");
    return FALSE;
  }
  if (!ep) {
    UsbLog("Trackpad: no touch endpoint, stays a mouse\n");
    return FALSE;
  }
  if (!LCtl(d,0xA1,1,0x300,0,8,b)) {
    UsbLog("Trackpad: mode report not read, stays a mouse\n");
    return FALSE;
  }
  UsbLog("Trackpad: mode %02X %02X %02X %02X\n",b[0],b[1],b[2],b[3]);
  if (!LTpMode(d)) {
    UsbLog("Trackpad: touch mode refused, stays a mouse\n");
    return FALSE;
  }
  d->tp_buf=LAlloc(TP_LEN,TP_LEN);
  if (d->q_ms && d->ep_ms!=ep) {//Go on reading the mouse channel, see LTpMouse
    LCtl(d,0x21,0x0B,0,d->ms_iface,0,NULL); //Boot protocol
    LCtl(d,0x21,0x0A,0,d->ms_iface,0,NULL);
    d->tb_q=d->q_ms;
    d->tb_t=LAlloc(64,64);
    d->tb_buf=LAlloc(64,64);
    LTpMouseQue(d);
  }
  d->ms_iface=tp_if;
  d->ep_ms=ep;			//From now on read the touch endpoint instead of the mouse one
  d->mps_ms=mps;
  d->tog_ms=0;
  d->q_ms=LEpNew(d,ep,mps,2);
  d->tp_on=TRUE;
  UsbLog("Trackpad %04X: touch mode, endpoint %X\n",d->id&0xFFFF,ep);
  return TRUE;
}

Bool LCfgEps(CUsbDev *d,U8 *c,I64 len)
{//Pick a disk interface, or boot keyboard and/or boot mouse interfaces.
  I64 i=0,cls,sub,pro,a,mps,typ,cur=0;
  while (i+2<=len && c[i]) {
    if (c[i+1]==4) {
      cls=c[i+5]; sub=c[i+6]; pro=c[i+7];
      cur=0;
      if (c[i+3]) {//Alternate setting: skip
      } else if (cls==8 && sub==6 && pro==0x50) {
	if (!d->kind && !d->ep_intr && !d->ep_ms) {
	  d->kind=USBK_STOR; d->iface=c[i+2]; cur=USBK_STOR;
	}
      } else if (cls==3 && sub==1 && d->kind!=USBK_STOR) {
	if (pro==1 && !d->ep_intr) {
	  d->iface=c[i+2]; cur=USBK_KBD;
	} else if (pro==2 && (!d->ep_ms || d->ms_abs)) {
	  //A boot mouse wins over a tablet guess (Apple's keyboard and trackpad device has both)
	  d->ep_ms=0;
	  d->ms_iface=c[i+2]; cur=USBK_MS; d->ms_abs=FALSE;
	}
      } else if (cls==3 && !sub && !d->ep_ms && d->kind!=USBK_STOR) {
	d->ms_iface=c[i+2]; cur=USBK_MS; d->ms_abs=TRUE; //Maybe a tablet: checked after config
      }
    } else if (c[i+1]==5 && cur) {
      a=c[i+2];
      mps=(c[i+4]|(c[i+5]<<8))&0x7FF;
      typ=c[i+3]&3;
      if (typ==2 && cur==USBK_STOR) {
	if (a&0x80) {
	  d->ep_in=a; d->mps_in=mps;
	} else {
	  d->ep_out=a; d->mps_out=mps;
	}
      } else if (typ==3 && a&0x80) {
	if (cur==USBK_KBD && !d->ep_intr) {
	  d->ep_intr=a; d->mps_intr=mps;
	} else if (cur==USBK_MS && !d->ep_ms) {
	  d->ep_ms=a; d->mps_ms=mps;
	}
      }
    }
    i+=c[i];
  }
  if (d->kind==USBK_STOR && (!d->ep_in || !d->ep_out)) d->kind=0;
  if (!d->kind) {
    if (d->ep_intr)
      d->kind=USBK_KBD;
    else if (d->ep_ms)
      d->kind=USBK_MS;
  }
  return d->kind!=0;
}

U0 LPoolNew(CUsbDev *d,I64 n)
{
  d->n_pool=n;
  d->t_pool=LAlloc(n*64,64);
}

Bool LUnlink(U32 *list,U32 *q,I64 next)
{//Take a queue out of a list the controller walks; next is the dword that links. FALSE: not found.
  I64 n,v;
  U32 *p=list;
  if (!q) return FALSE;
  for (n=0;n<256;n++) {
    v=p[next]&~0xF;
    if (v==LPhys(q)) {
      p[next]=q[next];
      return TRUE;
    }
    if (p[next]&1 || !v || v==LPhys(list)) return FALSE;
    p=v(U32 *);
  }
  return FALSE;
}

U0 LEdFree(U32 *e)
{//An OHCI queue and the unused TD at its end
  if (!e) return;
  Free((e[1]&~0xF)(U8 *));
  Free(e);
}

U0 LDevFree(CUsbDev *d)
{//A device is gone: take its queues out of the controller's lists, wait until the controller can't
//be reading them any more, then give the memory back. No transfer is under way (usb_lock).
//The lists of keyboards and mice go on running all the time.
  CUsbLHc *h=d->lhc;
  U8 *op=h->op;
  Bool ok=TRUE;
  PadGone(d);
  switch (h->type) {
    case LHC_EHCI:	//Only a stopped list may lose a queue without asking the controller each time
      XWr(op,0,XRd(op,0)&~0x20);
      ok=XWait(op,4,0x8000,0,0.05);
      if (ok) {
	LUnlink(h->async,d->q_ctl,0);
	LUnlink(h->async,d->q_old,0);
	LUnlink(h->async,d->q_in,0);
	LUnlink(h->async,d->q_out,0);
      }
      XWr(op,0,XRd(op,0)|0x20);
      XWait(op,4,0x8000,0x8000,0.05);
      break;
    case LHC_OHCI:	//Stop the control and bulk lists; that counts from the next frame (1 ms)
      XWr(op,4,XRd(op,4)&~0x30);
      ok=LFrames(h,3);	//Not UsbRest: that may want a control transfer
      LUnlink(h->ctl_ed,d->q_ctl,3);
      LUnlink(h->ctl_ed,d->q_old,3);
      LUnlink(h->bulk_ed,d->q_in,3);
      LUnlink(h->bulk_ed,d->q_out,3);
      XWr(op,0x24,0);	//Where it stood in each list
      XWr(op,0x2C,0);
      XWr(op,4,XRd(op,4)|0x30);
      LUnlink(h->intr_ed,d->q_intr,3);
      LUnlink(h->intr_ed,d->q_ms,3);
      LUnlink(h->intr_ed,d->tb_q,3);
      break;
  }
  if (h->type!=LHC_OHCI) {
    LUnlink(h->periodic,d->q_intr,0);
    LUnlink(h->periodic,d->q_ms,0);
    LUnlink(h->periodic,d->tb_q,0);
  }
  UsbRest(3);		//The frame it may still be in, and some
  if (!LFrames(h,2)) ok=FALSE;
  if (!ok) {
    UsbLog("USB: the controller doesn't let go; the memory of the pulled device stays taken\n");
    return;
  }
  if (h->type==LHC_OHCI) {
    LEdFree(d->q_ctl);
    LEdFree(d->q_old);
    LEdFree(d->q_in);
    LEdFree(d->q_out);
    LEdFree(d->q_intr);
    LEdFree(d->q_ms);
    LEdFree(d->tb_q);
  } else {
    Free(d->q_ctl);
    Free(d->q_old);
    Free(d->q_in);
    Free(d->q_out);
    Free(d->q_intr);
    Free(d->q_ms);
    Free(d->tb_q);
  }
  Free(d->t_intr);
  Free(d->t_ms);
  Free(d->tb_t);
  Free(d->tb_buf);
  Free(d->tp_buf);
  Free(d->t_pool);
  Free(d->t_old);
  Free(d->ctl);
  Free(d->buf);
  d->q_ctl=NULL; d->q_old=NULL; d->q_in=NULL; d->q_out=NULL; d->q_intr=NULL; d->q_ms=NULL;
  d->tb_q=NULL; d->t_intr=NULL; d->t_ms=NULL; d->tb_t=NULL; d->tb_buf=NULL; d->tp_buf=NULL;
  d->t_pool=NULL; d->t_old=NULL; d->ctl=NULL; d->buf=NULL;
}

Bool l_mute=FALSE;	//Set by LAttach: the new device didn't answer at all, see LPlug

extern Bool LAttach(CUsbLHc *h,I64 speed,I64 tt_hub,I64 tt_port,I64 depth,I64 port,CUsbDev *up,
	I64 up_port);

U0 LHubPort(CUsbDev *u,I64 p)
{//Reset and attach what is on port p of hub u, if anything.
  U8 hd[16];
  I64 i,st=0,sp,tth,ttp;
  if (LCtl(u,0xA3,0,0,p,4,hd))
    st=hd[0]|(hd[1]<<8);
  if (!(st&1)) return;
  LCtl(u,0x23,3,4,p,0,NULL); //Port reset
  for (i=0;i<50;i++) {
    UsbRest(10);
    if (LCtl(u,0xA3,0,0,p,4,hd)) {
      st=hd[0]|(hd[1]<<8);
      if (!(st&0x10)) break;
    } else if (UsbCanYield) return;	//The hub itself was pulled out
  }
  LCtl(u,0x23,1,20,p,0,NULL); //Clear reset change
  LCtl(u,0x23,1,16,p,0,NULL); //Clear connect change
  u->ctl[128+(p>>3)]&=~(1<<(p&7));	//If the hub told of it, that was us: see LHubSays
  if (st&2) {
    UsbRest(20);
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
    UsbLog("USB hub %d port %d: speed %d\n",u->addr,p,sp);
    LAttach(u->lhc,sp,tth,ttp,u->hub_tier+1,u->port,u,p);
  }
}

U0 LHub(CUsbDev *u,I64 depth)
{//Power, reset and attach whatever is on a hub's ports.
  U8 hd[16];
  I64 n,p,pwr;
  if (depth>5) return;
  if (!LCtl(u,0xA0,6,0x2900,0,8,hd)) {
    UsbLog("USB hub: no hub descriptor\n");
    return;
  }
  n=hd[2];
  pwr=hd[5]*2;
  u->hub_n=MinI64(n,15);
  u->hub_tier=depth;
  UsbLog("USB hub %d: %d ports\n",u->addr,n);
  for (p=1;p<=n;p++)
    LCtl(u,0x23,3,8,p,0,NULL); //Port power
  UsbRest(pwr+100);
  for (p=1;p<=n;p++)
    LHubPort(u,p);
}

Bool LAttach(CUsbLHc *h,I64 speed,I64 tt_hub,I64 tt_port,I64 depth,I64 port,CUsbDev *up,
	I64 up_port)
{//A device on root port "port", or on port up_port of hub up.
  CUsbDev *d,*u;
  I64 len,addr,i;
  U8 desc[512];
  Bool hub=FALSE,reuse;
  for (i=0;i<usb_dev_cnt;i++)	//An unplugged device's entry is free again
    if (usb_dev[i].gone) break;
  reuse=i<usb_dev_cnt;
  if (!reuse && usb_dev_cnt>=USB_DEV_MAX) return FALSE;
  if (!(addr=LAddrNew(h,port,up,up_port))) {
    UsbLog("USB: no address left on this controller\n");
    return FALSE;
  }
  d=&usb_dev[i];
  MemSet(d,0,sizeof(CUsbDev));
  d->gone=TRUE;		//Until it works: LPoll leaves it alone
  d->lhc=h;
  d->port=port;
  d->up=up;
  d->up_port=up_port;
  d->speed=speed;
  d->tt_hub=tt_hub;
  d->tt_port=tt_port;
  d->ctl=LAlloc(1024,1024);
  LPoolNew(d,L_POOL_CTL);
  d->mps0=8;
  if (speed==3) d->mps0=64;
  d->q_ctl=LEpNew(d,0,d->mps0,0);
  if (!LCtl(d,0x80,6,0x100,0,8,desc)) {
    UsbLog("USB speed %d: no descriptor\n",speed);
    h->addr_port[addr]=0;
    l_mute=TRUE;
    goto la_fail;
  }
  if (desc[7]) d->mps0=desc[7];
  if (!LCtl(d,0,5,addr,0,0,NULL)) {
    UsbLog("USB speed %d: set address failed\n",speed);
    l_mute=TRUE;
    goto la_fail;
  }
  UsbRest(10);
  d->addr=addr;
  d->q_old=d->q_ctl;	//Stays in the list, idle. LDevFree takes both
  d->q_ctl=LEpNew(d,0,d->mps0,0);
  if (!LCtl(d,0x80,6,0x100,0,18,desc)) goto la_fail;
  if (desc[4]==9) hub=TRUE;
  d->id=(desc[8]|(desc[9]<<8))<<16|desc[10]|(desc[11]<<8);
  UsbLog("USB %d: class %d, id %04X:%04X, EP0 %d bytes\n",addr,desc[4],
	desc[8]|(desc[9]<<8),desc[10]|(desc[11]<<8),d->mps0);
  if (!LCtl(d,0x80,6,0x200,0,9,desc)) goto la_fail;
  len=desc[2]|(desc[3]<<8);
  if (len>512) len=512;
  if (!LCtl(d,0x80,6,0x200,0,len,desc)) goto la_fail;
  d->cfg=desc[5];
  for (i=0;i+8<len;i+=desc[i]) {
    if (desc[i+1]==4 && desc[i+5]==9) hub=TRUE;
    if (!desc[i]) break;
  }
  if (hub) {
    if (!LCtl(d,0,9,d->cfg,0,0,NULL)) goto la_fail;
    u=MAlloc(sizeof(CUsbDev)); //Keep it: this slot is for the next device
    MemCpy(u,d,sizeof(CUsbDev));
    u->gone=FALSE;
    UsbHubEp(u,desc,len);
    UsbHubAdd(u);
    LHub(u,depth);
    return TRUE;
  }
  if (!LCfgEps(d,desc,len)) {
    UsbLog("USB %d: not a disk, keyboard or mouse\n",addr);
    goto la_fail;
  }
  if (d->kind==USBK_STOR) {
    d->q_in=LEpNew(d,d->ep_in,d->mps_in,1);
    d->q_out=LEpNew(d,d->ep_out,d->mps_out,1);
    if (h->type==LHC_UHCI) {
      d->t_old=d->t_pool;
      LPoolNew(d,L_POOL_STOR);
    }
  }
  if (d->ep_intr) {
    d->q_intr=LEpNew(d,d->ep_intr,d->mps_intr,2);
    d->t_intr=LAlloc(64,64);
  }
  if (d->ep_ms) {
    d->q_ms=LEpNew(d,d->ep_ms,d->mps_ms,2);
    d->t_ms=LAlloc(64,64);
  }
  UsbLog("USB %d: kind %d, set config\n",addr,d->kind);
  if (!LCtl(d,0,9,d->cfg,0,0,NULL)) goto la_fail;
  if (d->ep_intr) {
    LCtl(d,0x21,0x0B,0,d->iface,0,NULL); //Boot protocol
    LCtl(d,0x21,0x0A,0,d->iface,0,NULL); //No idle reports
    UsbLog("USB keyboard %d\n",addr);
    LIntrQue(d,FALSE);
  }
  if (d->ep_ms && d->ms_abs && !UsbTabSetup(d,&LCtl)) {
    UsbLog("USB %d: HID device, not a pointer or game controller we know\n",addr);
    d->ep_ms=0;
  }
  if (d->ep_ms && !d->ms_abs)
    LTpRaw(d,desc,len);
  if (d->ep_ms) {
    if (!d->ms_abs && !d->tp_on)
      LCtl(d,0x21,0x0B,0,d->ms_iface,0,NULL); //Boot protocol: mice only
    LCtl(d,0x21,0x0A,0,d->ms_iface,0,NULL);
    if (d->pad)
      UsbLog("USB game controller %d\n",addr);
    else if (d->ms_abs)
      UsbLog("USB tablet %d\n",addr);
    else
      UsbLog("USB mouse %d\n",addr);
    LIntrQue(d,TRUE);
  }
  if (d->kind==USBK_STOR && !usb_stor && l_stor_init) {
    if ((*l_stor_init)(d))
      usb_stor=d;
  }
  d->gone=FALSE;
  if (!reuse) usb_dev_cnt++;
  return TRUE;
la_fail:
//At start-up its queues stay in the lists, idle, as they always have. Later on that would add up.
  if (UsbCanYield) LDevFree(d);
  return FALSE;
}

I64 LPortReset(CUsbLHc *h,I64 p)
{//The speed of what is there now, 0 if nothing usable (EHCI: or it went to a companion).
  switch (h->type) {
    case LHC_EHCI: return EPortReset(h,p);
    case LHC_OHCI: return OPortReset(h,p);
  }
  return UPortReset(h,p);
}

U0 LPlug(CUsbLHc *h,I64 p)
{//Something was plugged into a root port, some time in the last half second.
  I64 i,v,sp;
  UsbRest(200);		//Let the contacts settle
  for (i=0;i<2;i++) {	//One that doesn't answer gets a second reset, no more
    v=LPortRd(h,p);
    if (v<0 || !(v&LP_ON)) return;
    l_mute=FALSE;
    if (sp=LPortReset(h,p)) {
      if (LAttach(h,sp,0,0,0,p,NULL,0) || !l_mute) return;
    } else if (h->type==LHC_EHCI) {
      if (!h->ncc)
	UsbLog("EHCI port %d: a slow device, and this controller has no helper for those\n",p+1);
      return;
    }
    UsbRest(100);
  }
}

Bool LSkip(I64 b,I64 dv,I64 f)
{//Realtek network chips' remote management USB function: no real ports.
  I64 id=PCIReadU32(b,dv,f,0);
  return (id&0xFFFF)==0x10EC;
}

U0 LScan(I64 cls,I64 type)
{
  I64 b,dv,f,p,sp,first=usb_lhc_cnt;
  CUsbLHc *h;
  Bool ok;
  for (b=0;b<256;b++)
    for (dv=0;dv<32;dv++)
      for (f=0;f<8;f++)
	if (usb_lhc_cnt<LHC_MAX && PCIReadU16(b,dv,f,0)!=0xFFFF &&
	      PCIReadU32(b,dv,f,8)>>8==cls && !LSkip(b,dv,f)) {
	  h=&usb_lhc[usb_lhc_cnt];
	  MemSet(h,0,sizeof(CUsbLHc));
	  h->type=type; h->bus=b; h->pdev=dv; h->fun=f;
	  h->next_addr=1;
	  ok=FALSE;
	  try {
	    switch (type) {
	      case LHC_EHCI: ok=EhciInit(h); break;
	      case LHC_OHCI: ok=OhciInit(h); break;
	      default:       ok=UhciInit(h);
	    }
	  } catch {
	    UsbLog("USB controller %02X:%02X.%d failed\n",b,dv,f);
	    Fs->catch_except=TRUE;
	  }
	  if (ok) usb_lhc_cnt++;
	}
  if (usb_lhc_cnt==first) return;
  Busy(100000);
  for (b=first;b<usb_lhc_cnt;b++) {
    h=&usb_lhc[b];
    for (p=0;p<h->ports;p++) {
      sp=LPortReset(h,p);
      if (sp) LAttach(h,sp,0,0,0,p,NULL,0);
    }
  }
}

U0 LInit()
{//EHCI first: it gives its full and low speed devices to the companions.
  usb_lhc=CAlloc(LHC_MAX*sizeof(CUsbLHc));
  LScan(0x0C0320,LHC_EHCI);
  LScan(0x0C0310,LHC_OHCI);
  LScan(0x0C0300,LHC_UHCI);
}

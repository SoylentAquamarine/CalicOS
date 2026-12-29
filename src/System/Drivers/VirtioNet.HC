#help_index "Devices;Network"
//VirtioNet.HC - the virtio network card of VirtualBox, QEMU and KVM: "legacy" virtio over
//I/O ports, PCI 1AF4:1000.
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: there are no card registers for frames. Each direction has a "virtqueue"
//in our memory: a table of buffers (descriptors), an "available" ring where we list buffers
//for the card, and a "used" ring where the card lists the ones it finished, with the length.
//Every frame starts with a 10-byte virtio header, all zero when sending. Layout and names are
//from the OASIS "Virtual I/O Device (VIRTIO)" specification, section "Legacy Interface".
//
//SAFETY, as E1000.HC: the card writes only into the receive buffers set up in VirtioNetStart;
//a frame is copied out before it is looked at, and the length the card reports is checked
//against the buffer; no interrupts; after VirtioNetStop (a reset) the card stops using memory.

#define VIO_FEATURES	0	//Ports from the I/O range
#define VIO_GUEST_FEAT	4
#define VIO_Q_PFN	8	//Queue address / 4096
#define VIO_Q_SIZE	12
#define VIO_Q_SEL	14
#define VIO_Q_NOTIFY	16
#define VIO_STATUS	18
#define VIO_ISR		19
#define VIO_MAC		20	//Device config without MSI-X: the card's address

#define VIO_F_MAC	0x20	//Feature: the card has its own address
#define VIO_HDR		10	//virtio_net_hdr without merged buffers
#define VIO_BUF		2048
#define VIO_FRAME_MAX	1514
#define VIO_QMAX	256	//We use at most this many entries of each queue

class CVioDesc
{
  I64	addr;
  U32	len;
  U16	flags,next;	//flags bit 1: the card writes this buffer
};

class CVioQ
{//One virtqueue as we keep it.
  I64	size;		//Entries, as the card says
  CVioDesc *desc;
  U16	*avail;		//flags, idx, ring[size]
  U16	*used;		//flags, idx, then {U32 id, U32 len}[size]
  U8	*buf;
  I64	last_used;	//How far we have read the used ring
};

CVioQ vio_q[2];		//0 receive, 1 send
I64 vio_tx_free;
MemSet(vio_q,0,sizeof(vio_q));	//Globals are not zeroed by the compiler

Bool VioQSetup(CHwDev *hw,I64 n)
{//Make queue n in memory and tell the card where it is. Legacy layout: descriptors and the
//available ring, then from the next 4096 bytes the used ring.
  CVioQ *q=&vio_q[n];
  I64 size,a,u,i;
  U8 *mem;
  OutU16(hw->io+VIO_Q_SEL,n);
  size=InU16(hw->io+VIO_Q_SIZE);
  if (!size || size>32768)
    return FALSE;
  a=size*sizeof(CVioDesc)+6+2*size;
  u=(a+4095)&~4095;
  if (!q->desc) {	//The code heap is below 2 GB: real addresses the card can reach
    mem=CAllocAligned(u+((6+8*size+4095)&~4095),4096,adam_task->code_heap);
    q->desc=mem;
    q->avail=mem+size*sizeof(CVioDesc);
    q->used=mem+u;
    q->buf=CAllocAligned(VIO_QMAX*VIO_BUF,16,adam_task->code_heap);
  } else
    MemSet(q->desc,0,u+((6+8*size+4095)&~4095));
  q->size=size;
  q->last_used=0;
  for (i=0;i<size && i<VIO_QMAX;i++) {
    q->desc[i].addr=q->buf+i*VIO_BUF;
    q->desc[i].len=VIO_BUF;
    q->desc[i].flags=0;
    if (!n)
      q->desc[i].flags=2;		//Receive buffers: the card writes them
  }
  OutU32(hw->io+VIO_Q_PFN,q->desc(I64)>>12);
  return TRUE;
}

I64 VioQUsed(CVioQ *q)
{//Entries the card finished that we have not read yet.
  return (q->used[1]-q->last_used)&0xFFFF;
}

U0 VioDMA(CHwDev *hw,Bool on)
{//Bit 0: its ports. Bit 2: may it read and write memory.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|1;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

Bool VirtioNetProbe(CHwDev *hw)
{//Reads only. Legacy cards are 1AF4:1000 to 103F, a network card has PCI class 2.
  I64 i,m=0;
  U8 b[6];
  if (!(hw->bar[0]&1) || !hw->io || hw->base_code!=2)
    return FALSE;
  if (!(InU32(hw->io+VIO_FEATURES)&VIO_F_MAC))
    return FALSE;			//No address of its own: we would have to make one up
  for (i=0;i<6;i++)
    b[i]=InU8(hw->io+VIO_MAC+i);
  for (i=0;i<6;i++)
    m=(m<<8)|b[i];
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[1],b[2],b[3],b[4],b[5]);
  return TRUE;
}

U0 VirtioNetStop(CHwDev *hw)
{
  VioDMA(hw,TRUE);
  OutU8(hw->io+VIO_STATUS,0);		//Reset: the card forgets the queues
  Sleep(10);
  VioDMA(hw,FALSE);
}

Bool VirtioNetStart(CHwDev *hw)
{
  CVioQ *q;
  I64 i,n;
  VirtioNetStop(hw);
  VioDMA(hw,TRUE);
  OutU8(hw->io+VIO_STATUS,1);		//ACKNOWLEDGE
  OutU8(hw->io+VIO_STATUS,3);		//DRIVER
  OutU32(hw->io+VIO_GUEST_FEAT,VIO_F_MAC);	//Nothing else: plain frames, plain header
  if (!VioQSetup(hw,0) || !VioQSetup(hw,1)) {
    OutU8(hw->io+VIO_STATUS,0x80);	//FAILED
    VirtioNetStop(hw);
    return FALSE;
  }
  q=&vio_q[0];				//Every receive buffer goes to the card
  n=q->size;
  if (n>VIO_QMAX)
    n=VIO_QMAX;
  for (i=0;i<n;i++)
    q->avail[2+i]=i;
  q->avail[1]=n;
  vio_tx_free=vio_q[1].size;
  if (vio_tx_free>VIO_QMAX)
    vio_tx_free=VIO_QMAX;
  OutU8(hw->io+VIO_STATUS,7);		//DRIVER_OK
  OutU16(hw->io+VIO_Q_NOTIFY,0);
  return TRUE;
}

Bool VirtioNetSend(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or every send buffer is still the card's.
  CVioQ *q=&vio_q[1];
  I64 n=q->size,i,slot;
  if (n>VIO_QMAX)
    n=VIO_QMAX;
  if (size<14 || size>VIO_FRAME_MAX)
    return FALSE;
  i=VioQUsed(q);			//Buffers the card is done with are free again
  q->last_used=(q->last_used+i)&0xFFFF;
  vio_tx_free+=i;
  if (vio_tx_free<1)
    return FALSE;
  slot=q->avail[1]%n;			//Buffers are used in turn, so the next is free
  MemSet(q->buf+slot*VIO_BUF,0,VIO_HDR);
  MemCpy(q->buf+slot*VIO_BUF+VIO_HDR,buf,size);
  q->desc[slot].len=VIO_HDR+size;
  q->avail[2+(q->avail[1]%q->size)]=slot;
  q->avail[1]=q->avail[1]+1;		//Set last: hands it to the card
  vio_tx_free--;
  OutU16(hw->io+VIO_Q_NOTIFY,1);
  return TRUE;
}

I64 VirtioNetRecv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CVioQ *q=&vio_q[0];
  I64 res=-1,id,len,n=q->size;
  U32 *e;
  if (n>VIO_QMAX)
    n=VIO_QMAX;
  if (!VioQUsed(q))
    return 0;
  e=q->used(U8 *)+4+8*(q->last_used%q->size);
  id=e[0];				//Read once. Check and use the same numbers.
  len=e[1];
  q->last_used=(q->last_used+1)&0xFFFF;
  if (id<n) {
    len-=VIO_HDR;
    if (len>=14 && len<=VIO_FRAME_MAX && len<=max) {
      MemCpy(dst,q->buf+id*VIO_BUF+VIO_HDR,len);
      res=len;
    }
    q->desc[id].len=VIO_BUF;		//Give the buffer back to the card
    q->desc[id].flags=2;
    q->avail[2+(q->avail[1]%q->size)]=id;
    q->avail[1]=q->avail[1]+1;
    OutU16(hw->io+VIO_Q_NOTIFY,0);
  }
  return res;
}

U0 VirtioNetAdd()
{
  CHwDriver *d=HwDriverAdd("VirtioNet",HW_BUS_PCI,&VirtioNetProbe,0x1AF4,0x1000);
  d->net_start=&VirtioNetStart;
  d->net_stop=&VirtioNetStop;
  d->net_send=&VirtioNetSend;
  d->net_recv=&VirtioNetRecv;
}
VirtioNetAdd;

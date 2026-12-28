#help_index "Devices;Network"
//RTL8139.HC - Realtek RTL8139 Fast Ethernet, PCI 10EC:8139. Very common in older computers
//and add-in cards, and in QEMU ("rtl8139").
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: registers sit behind I/O ports. Receiving: the card writes every frame
//into one ring buffer (8 KB here), each with a 4-byte header (status, length), and moves on;
//we read from our place and tell the card how far we got (CAPR). Sending: four fixed slots
//used in turn; we put a frame in a slot's buffer, write its address and then its length,
//which starts it. Names are from Realtek's RTL8139C data sheet.
//
//SAFETY, as E1000.HC: the card writes only into the receive ring set up in RTL8139Start;
//frames are copied out before they are looked at, and the length is checked; no interrupts;
//after RTL8139Stop the card is reset and may not touch memory.

#define R39_IDR		0x00	//Its address, 6 bytes
#define R39_TSD		0x10	//Send status of slot 0-3, 4 bytes each
#define R39_TSAD	0x20	//Send buffer address of slot 0-3
#define R39_RBSTART	0x30	//Receive ring address
#define R39_CR		0x37	//Command
#define R39_CAPR	0x38	//How far we have read, minus 16
#define R39_IMR		0x3C
#define R39_ISR		0x3E
#define R39_TCR		0x40
#define R39_RCR		0x44
#define R39_CONFIG1	0x52

#define R39_CR_RST	0x10
#define R39_CR_RE	0x08
#define R39_CR_TE	0x04
#define R39_CR_BUFE	0x01	//The receive ring is empty

#define R39_RING	8192
#define R39_RING_ALLOC	(R39_RING+16+1536)	//With WRAP the card may write past the end
#define R39_BUF		1536
#define R39_FRAME_MAX	1514

U8 *r39_ring=NULL,*r39_tx_buf=NULL;
I64 r39_rx_pos,r39_tx_pos;

U0 RTL8139DMA(CHwDev *hw,Bool on)
{//May the card read and write memory? Bit 2 of the PCI command register. Bit 0: its ports.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|1;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

Bool RTL8139Probe(CHwDev *hw)
{//Reads only: the card's address.
  I64 i,m=0;
  U8 b[6];
  if (!(hw->bar[0]&1) || !hw->io)
    return FALSE;			//Not an I/O range
  RTL8139DMA(hw,FALSE);			//Ports only
  for (i=0;i<6;i++)
    b[i]=InU8(hw->io+R39_IDR+i);
  for (i=0;i<6;i++)
    m=(m<<8)|b[i];
  if (!m || m==0xFFFFFFFFFFFF)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[1],b[2],b[3],b[4],b[5]);
  return TRUE;
}

U0 RTL8139Stop(CHwDev *hw)
{//Reset, and no more access to memory.
  I64 i;
  RTL8139DMA(hw,TRUE);			//Ports on, to reach the card at all
  OutU8(hw->io+R39_CR,R39_CR_RST);
  for (i=0;i<100 && InU8(hw->io+R39_CR)&R39_CR_RST;i++)
    Sleep(1);
  OutU16(hw->io+R39_IMR,0);
  RTL8139DMA(hw,FALSE);
}

Bool RTL8139Start(CHwDev *hw)
{
  I64 i;
  RTL8139Stop(hw);
  if (!r39_ring) {			//The code heap is below 2 GB: real 32-bit addresses
    r39_ring=CAllocAligned(R39_RING_ALLOC,16,adam_task->code_heap);
    r39_tx_buf=CAllocAligned(4*R39_BUF,16,adam_task->code_heap);
  }
  MemSet(r39_ring,0,R39_RING_ALLOC);
  r39_rx_pos=r39_tx_pos=0;
  RTL8139DMA(hw,TRUE);
  OutU8(hw->io+R39_CONFIG1,0);		//Wake it (LWAKE and LWPTN off)
  OutU8(hw->io+R39_CR,R39_CR_RST);
  for (i=0;i<100 && InU8(hw->io+R39_CR)&R39_CR_RST;i++)
    Sleep(1);
  if (i==100) {
    RTL8139Stop(hw);
    return FALSE;
  }
  OutU32(hw->io+R39_RBSTART,r39_ring);
  for (i=0;i<4;i++)
    OutU32(hw->io+R39_TSAD+4*i,r39_tx_buf+i*R39_BUF);
  OutU16(hw->io+R39_IMR,0);		//No interrupts: we poll
  OutU16(hw->io+R39_ISR,0xFFFF);
  OutU8(hw->io+R39_CR,R39_CR_RE|R39_CR_TE);
  //Receive: our address, broadcast and group frames (AB, AM, APM); 8 KB ring (RBLEN 0);
  //WRAP: a frame at the end runs on past it, not round to the start; DMA burst unlimited.
  OutU32(hw->io+R39_RCR,0x0E|0x80|7<<8);
  OutU32(hw->io+R39_TCR,6<<8);		//Send DMA burst 1024 bytes
  OutU16(hw->io+R39_CAPR,(r39_rx_pos-16)&0xFFFF);
  return TRUE;
}

Bool RTL8139Send(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the slot is still busy.
  I64 tsd,len=size;
  if (size<14 || size>R39_FRAME_MAX)
    return FALSE;
  tsd=InU32(hw->io+R39_TSD+4*r39_tx_pos);
  if (!(tsd&0x2000))			//OWN: set when the card is done with the slot
    if (tsd&0x1FFF)			//A slot never used yet has no length either
      return FALSE;
  if (len<60)
    len=60;				//Pad short frames
  MemSet(r39_tx_buf+r39_tx_pos*R39_BUF,0,len);
  MemCpy(r39_tx_buf+r39_tx_pos*R39_BUF,buf,size);
  OutU32(hw->io+R39_TSD+4*r39_tx_pos,len);	//Length, OWN cleared: the card sends it
  r39_tx_pos=(r39_tx_pos+1)&3;
  return TRUE;
}

I64 RTL8139Recv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  I64 st,len,res=-1;
  if (InU8(hw->io+R39_CR)&R39_CR_BUFE)
    return 0;
  st=*(r39_ring+r39_rx_pos)(U16 *);	//Read once
  len=*(r39_ring+r39_rx_pos+2)(U16 *);
  if (len==0xFFF0)
    return 0;				//The card is still writing this one
  if (!(st&1) || len<18 || len>R39_FRAME_MAX+4) {
    RTL8139Start(hw);			//The ring is out of step: start again
    return -1;
  }
  len-=4;				//The card includes the 4 check bytes
  if (len<=max) {
    MemCpy(dst,r39_ring+r39_rx_pos+4,len);
    res=len;
  }
  r39_rx_pos=(r39_rx_pos+len+4+4+3)&~3;	//Header, frame, check bytes; 4-byte steps
  r39_rx_pos%=R39_RING;
  OutU16(hw->io+R39_CAPR,(r39_rx_pos-16)&0xFFFF);
  OutU16(hw->io+R39_ISR,0x15);		//Clear "received", "overflow", "FIFO overflow"
  return res;
}

U0 RTL8139Add()
{
  CHwDriver *d=HwDriverAdd("RTL8139",HW_BUS_PCI,&RTL8139Probe,0x10EC,0x8139);
  d->net_start=&RTL8139Start;
  d->net_stop=&RTL8139Stop;
  d->net_send=&RTL8139Send;
  d->net_recv=&RTL8139Recv;
}
RTL8139Add;

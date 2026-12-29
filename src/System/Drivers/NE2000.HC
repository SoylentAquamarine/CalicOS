#help_index "Devices;Network"
//NE2000.HC - NE2000-compatible PCI cards: Realtek RTL8029 (10EC:8029), the most common one,
//and clones by Winbond, VIA, Compex and others. All built round National's DP8390.
//Also in QEMU ("ne2k_pci").
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: the card has its own 16 KB of memory, which we reach only through the
//"remote DMA" port: set an address and a count, then read or write 16-bit words at the data
//port. Pages 0x40-0x45 hold the frame being sent; pages 0x46-0x7F are the receive ring. The
//card never touches our memory. Names are from National's DP8390D data sheet.
//
//SAFETY: the card can't reach our memory at all (it has no bus mastering); lengths from the
//card are checked before anything is copied.

#define NE_CR		0x00	//Command: page select, remote DMA, start/stop, send
#define NE_PSTART	0x01	//Page 0
#define NE_PSTOP	0x02
#define NE_BNRY		0x03
#define NE_TPSR		0x04
#define NE_TBCR0	0x05
#define NE_TBCR1	0x06
#define NE_ISR		0x07
#define NE_RSAR0	0x08
#define NE_RSAR1	0x09
#define NE_RBCR0	0x0A
#define NE_RBCR1	0x0B
#define NE_RCR		0x0C
#define NE_TCR		0x0D
#define NE_DCR		0x0E
#define NE_IMR		0x0F
#define NE_PAR		0x01	//Page 1: our address, 6 bytes
#define NE_CURR		0x07	//Page 1: where the card writes the next frame
#define NE_MAR		0x08	//Page 1: group address filter, 8 bytes
#define NE_DATA		0x10
#define NE_RESET	0x1F

#define NE_TX_PAGE	0x40
#define NE_RX_START	0x46
#define NE_RX_STOP	0x80
#define NE_FRAME_MAX	1514

U0 Ne2kRemote(CHwDev *hw,I64 addr,I64 n,I64 cmd)
{//Set up a remote DMA of n bytes at the card's address addr. cmd: 0x0A read, 0x12 write.
  OutU8(hw->io+NE_RBCR0,n&0xFF);
  OutU8(hw->io+NE_RBCR1,n>>8);
  OutU8(hw->io+NE_RSAR0,addr&0xFF);
  OutU8(hw->io+NE_RSAR1,addr>>8);
  OutU8(hw->io+NE_CR,cmd);
}

U0 Ne2kDmaDone(CHwDev *hw)
{//Wait for "remote DMA complete" and clear it.
  I64 i;
  for (i=0;i<10000 && !(InU8(hw->io+NE_ISR)&0x40);i++)
    Busy(1);
  OutU8(hw->io+NE_ISR,0x40);
}

U0 Ne2kRead(CHwDev *hw,I64 addr,U8 *dst,I64 n)
{//Copy n bytes from the card's memory. The card wraps round the receive ring by itself.
  I64 i,w,m=(n+1)&~1;
  Ne2kRemote(hw,addr,m,0x0A);
  for (i=0;i<m;i+=2) {
    w=InU16(hw->io+NE_DATA);
    dst[i]=w&0xFF;
    if (i+1<n)				//Never past the end of dst
      dst[i+1]=w>>8;
  }
  Ne2kDmaDone(hw);
}

Bool Ne2kReset(CHwDev *hw)
{
  I64 i;
  OutU8(hw->io+NE_RESET,InU8(hw->io+NE_RESET));
  for (i=0;i<100 && !(InU8(hw->io+NE_ISR)&0x80);i++)
    Sleep(1);
  OutU8(hw->io+NE_ISR,0xFF);
  OutU8(hw->io+NE_CR,0x21);		//Page 0, stop, no remote DMA
  OutU8(hw->io+NE_DCR,0x49);		//16-bit words, normal mode, FIFO 8 bytes
  OutU8(hw->io+NE_RBCR0,0);
  OutU8(hw->io+NE_RBCR1,0);
  OutU8(hw->io+NE_IMR,0);		//No interrupts: we poll
  return i<100;
}

Bool Ne2kProbe(CHwDev *hw)
{//Reads only: the card's address, from the first words of its address PROM.
  I64 i,m=0;
  U8 b[32];
  if (!hw->io || !Ne2kReset(hw))
    return FALSE;
  Ne2kRead(hw,0,b,32);			//Each PROM byte comes doubled in word mode
  for (i=0;i<6;i++)
    m=(m<<8)|b[i*2];
  if (!m || m==0xFFFFFFFFFFFF)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[2],b[4],b[6],b[8],b[10]);
  return TRUE;
}

U0 Ne2kStop(CHwDev *hw)
{
  OutU8(hw->io+NE_CR,0x21);
  OutU8(hw->io+NE_IMR,0);
}

Bool Ne2kStart(CHwDev *hw)
{
  I64 i;
  if (!Ne2kReset(hw))
    return FALSE;
  OutU8(hw->io+NE_RCR,0x20);		//Only watch while we set up
  OutU8(hw->io+NE_TCR,0x02);		//Loopback while we set up
  OutU8(hw->io+NE_TPSR,NE_TX_PAGE);
  OutU8(hw->io+NE_PSTART,NE_RX_START);
  OutU8(hw->io+NE_PSTOP,NE_RX_STOP);
  OutU8(hw->io+NE_BNRY,NE_RX_START);
  OutU8(hw->io+NE_CR,0x61);		//Page 1
  for (i=0;i<6;i++)
    OutU8(hw->io+NE_PAR+i,(hw->mac>>((5-i)*8))&0xFF);
  for (i=0;i<8;i++)
    OutU8(hw->io+NE_MAR+i,0);		//No group addresses
  OutU8(hw->io+NE_CURR,NE_RX_START+1);
  OutU8(hw->io+NE_CR,0x22);		//Page 0, start
  OutU8(hw->io+NE_ISR,0xFF);
  OutU8(hw->io+NE_TCR,0);		//Normal sending
  OutU8(hw->io+NE_RCR,0x04);		//Our address and broadcast
  return TRUE;
}

Bool Ne2kSend(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame: copy it into the card, then tell the card to send it.
  I64 i,n=size,w;
  if (size<14 || size>NE_FRAME_MAX || InU8(hw->io+NE_CR)&0x04)
    return FALSE;			//Bad size, or the last frame is still going out
  if (n<60)
    n=60;				//Pad short frames
  n=(n+1)&~1;
  Ne2kRemote(hw,NE_TX_PAGE<<8,n,0x12);
  for (i=0;i<n;i+=2) {
    w=0;
    if (i<size) w=buf[i];
    if (i+1<size) w|=buf[i+1]<<8;
    OutU16(hw->io+NE_DATA,w);
  }
  Ne2kDmaDone(hw);
  OutU8(hw->io+NE_TPSR,NE_TX_PAGE);
  OutU8(hw->io+NE_TBCR0,n&0xFF);
  OutU8(hw->io+NE_TBCR1,n>>8);
  OutU8(hw->io+NE_CR,0x26);		//Send
  return TRUE;
}

I64 Ne2kRecv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  I64 curr,pg,next,len,res=-1;
  U8 hdr[4];
  if (InU8(hw->io+NE_ISR)&0x10) {	//The ring overflowed: start again
    Ne2kStart(hw);
    return -1;
  }
  OutU8(hw->io+NE_CR,0x62);		//Page 1, to read CURR
  curr=InU8(hw->io+NE_CURR);
  OutU8(hw->io+NE_CR,0x22);
  pg=InU8(hw->io+NE_BNRY)+1;
  if (pg>=NE_RX_STOP)
    pg=NE_RX_START;
  if (pg==curr)
    return 0;
  Ne2kRead(hw,pg<<8,hdr,4);		//Status, next page, length with this header
  next=hdr[1];
  len=(hdr[2]|hdr[3]<<8)-4;
  if (next<NE_RX_START || next>=NE_RX_STOP || len<14 || len>NE_FRAME_MAX+4) {
    Ne2kStart(hw);			//The ring is out of step: start again
    return -1;
  }
  if (hdr[0]&1 && len<=max) {		//Received without errors
    Ne2kRead(hw,(pg<<8)+4,dst,len);
    res=len;
  }
  pg=next-1;
  if (pg<NE_RX_START)
    pg=NE_RX_STOP-1;
  OutU8(hw->io+NE_BNRY,pg);
  OutU8(hw->io+NE_ISR,0x05);		//Clear "received" and "receive error"
  return res;
}

U0 Ne2kAdd(I64 vendor,I64 dev_id)
{
  CHwDriver *d=HwDriverAdd("NE2000",HW_BUS_PCI,&Ne2kProbe,vendor,dev_id);
  d->net_start=&Ne2kStart;
  d->net_stop=&Ne2kStop;
  d->net_send=&Ne2kSend;
  d->net_recv=&Ne2kRecv;
}
Ne2kAdd(0x10EC,0x8029);	//Realtek RTL8029 (QEMU's ne2k_pci)
Ne2kAdd(0x1050,0x0940);	//Winbond 89C940
Ne2kAdd(0x1050,0x5A5A);	//Winbond W89C940F
Ne2kAdd(0x11F6,0x1401);	//Compex RL2000
Ne2kAdd(0x8E2E,0x3000);	//KTI ET32P2
Ne2kAdd(0x4A14,0x5000);	//NetVin NV5000SC
Ne2kAdd(0x1106,0x0926);	//VIA 82C926
Ne2kAdd(0x10BD,0x0E34);	//SureCom NE34

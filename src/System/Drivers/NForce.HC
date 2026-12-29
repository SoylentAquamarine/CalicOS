#help_index "Devices;Network"
//NForce.HC - NVIDIA nForce Ethernet (MCP79, PCI 10de:0ab0-0ab3): the 2009 MacBook Pro's port.
//
//WHAT IT DOES: the same four jobs as E1000.HC and RTL8168.HC: start, stop, send one frame,
//collect one frame. Nothing about what is inside a frame; that is network/'s job.
//
//HOW THE CHIP WORKS: two rings of 16-byte entries ("extended" descriptors: buffer address high,
//low, a VLAN word we leave 0, then flags and length). An entry with its top flag bit set belongs
//to the chip: AVAIL on receive (a free buffer), VALID on send (a frame to go). The chip clears it
//when done. The ring sizes are in a register, so there is no end-of-ring mark.
//
//SAFETY, the same rules as the other two drivers:
// - The chip writes only to the receive buffers we give it in NForceStart().
// - A received frame is COPIED out before anyone looks at it.
// - No interrupts: the interrupt mask stays 0, we look at the rings when asked.
// - After NForceStop() send and receive are off and the chip may not touch memory.
//
//Registers are memory addresses from bar[0] (32-bit, below 4 GB on the Mac), reached through
//TempleOS's uncached view. Register names, bits and the order of the start-up steps follow the
//chip's register map as documented by the Linux forcedeth driver; the code is our own.
//Apple's firmware leaves the address registers in the "correct" order (forcedeth:
//DEV_HAS_CORRECT_MACADDR) and the PHY at address 1. NOT YET TESTED ON HARDWARE.

#define NF_IRQ_STATUS	0x000
#define NF_IRQ_MASK	0x004
#define NF_SETUP6	0x008	//"Unknown setup register 6": 3 when running
#define NF_MAC_RESET	0x034
#define NF_MISC1	0x080	//0x3B0F3C always, bit 1: half duplex
#define NF_TX_CTL	0x084	//Bit 0: send on
#define NF_TX_STATUS	0x088	//Bit 0: busy
#define NF_FILTER	0x08C	//0x7F0000 always; 0x80 everyone; 0x20 our own address
#define NF_OFFLOAD	0x090	//Receive buffer size
#define NF_RX_CTL	0x094	//Bit 0: receive on
#define NF_RX_STATUS	0x098	//Bit 0: busy
#define NF_TX_DEFER	0x0A0
#define NF_RX_DEFER	0x0A4
#define NF_MAC_A	0x0A8	//Address bytes 0-3, byte 0 lowest
#define NF_MAC_B	0x0AC	//Address bytes 4-5
#define NF_MCAST_A	0x0B0
#define NF_MCAST_B	0x0B4
#define NF_MCMASK_A	0x0B8
#define NF_MCMASK_B	0x0BC
#define NF_PHY_IF	0x0C0	//Bit 28: RGMII. 0x100 half, 1: 100 Mbit/s, 2: 1000 Mbit/s
#define NF_TX_RING	0x100
#define NF_RX_RING	0x104
#define NF_RING_SIZES	0x108	//(receive entries-1)<<16 | (send entries-1)
#define NF_LINK_SPEED	0x110	//0x10000 | 50 (1000), 100 (100) or 1000 (10)
#define NF_SETUP5	0x130	//Bit 31: ready after a reset
#define NF_TXRX_CTL	0x144	//Kick 1, bit 2 4, reset 0x10; descriptor format bits
#define NF_TX_RING_HI	0x148
#define NF_RX_RING_HI	0x14C
#define NF_MII_STATUS	0x180
#define NF_MII_MASK	0x184
#define NF_ADAPTER	0x188	//PHY address <<24, 0x40000 PHY valid, 0x100000 running
#define NF_MII_SPEED	0x18C
#define NF_MII_CTL	0x190	//0x8000 busy, 0x400 write, PHY address <<5 | register
#define NF_MII_DATA	0x194
#define NF_POWER2	0x600

#define NF_TXRX_DESC3	0x00C02200	//Extended descriptors, as Linux uses on this chip
#define NF_TX_VALID	0x80000000
#define NF_TX_LAST	0x20000000
#define NF_RX_AVAIL	0x80000000
#define NF_RX_ERROR	0x40000000
#define NF_RX_GOOD	0x20000000	//"Descriptor valid": a whole frame
#define NF_LEN_MASK	0x3FFF

#define NF_NUM		32	//Entries in each ring
#define NF_BUF		2048	//Bytes for each buffer
#define NF_FRAME_MAX	1514

class CNfDesc
{
  U32 addr_hi,addr_lo,vlan,flags;
};

CNfDesc *nf_rx=NULL,*nf_tx=NULL;
U8 *nf_rx_buf=NULL,*nf_tx_buf=NULL;
I64 nf_rx_pos,nf_tx_pos,nf_phy=1,nf_rx_got=0,nf_rx_bad=0,nf_speed=0;
Bool nf_full=TRUE;
U8 nf_diag[256];		//What happened at the last start, for the boot log
nf_diag[0]=0;			//Calico C does not clear global arrays: "not started"

U32 NForceRd(CHwDev *hw,I64 rg)
{
  return *(dev.uncached_alias+(hw->bar[0]&0xFFFFFFF0)+rg)(U32 *);
}

U0 NForceWr(CHwDev *hw,I64 rg,I64 val)
{
  *(dev.uncached_alias+(hw->bar[0]&0xFFFFFFF0)+rg)(U32 *)=val;
  NForceRd(hw,NF_IRQ_STATUS);		//Push the write out (forcedeth: pci_push)
}

U0 NForceFlush(U8 *a,I64 n)
{//As on the HP: push shared memory out of the cache both ways.
  I64 i;
  for (i=a(I64)&~63;i<a(I64)+n;i+=64)
    CLFlush(i(U8 *));
}

I64 NForceMii(CHwDev *hw,I64 rg,I64 val=-1)
{//Read (val -1) or write a PHY register. Returns the value read, or -1.
  I64 i;
  NForceWr(hw,NF_MII_STATUS,7);
  if (NForceRd(hw,NF_MII_CTL)&0x8000) {
    NForceWr(hw,NF_MII_CTL,0x8000);
    Busy(50);
  }
  if (val>=0) {
    NForceWr(hw,NF_MII_DATA,val);
    NForceWr(hw,NF_MII_CTL,nf_phy<<5|rg|0x400);
  } else
    NForceWr(hw,NF_MII_CTL,nf_phy<<5|rg);
  for (i=0;i<1000 && NForceRd(hw,NF_MII_CTL)&0x8000;i++)
    Busy(10);
  if (i==1000)
    return -1;
  if (val>=0)
    return val;
  if (NForceRd(hw,NF_MII_STATUS)&1)
    return -1;
  return NForceRd(hw,NF_MII_DATA)&0xFFFF;
}

U0 NForceDMA(CHwDev *hw,Bool on)
{//May the chip read and write memory? Bit 2 of the PCI command register (bit 1: registers).
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|2;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

Bool NForceProbe(CHwDev *hw)
{//Is this a chip we can use? Reads only, apart from switching its registers on.
  I64 a,b,i;
  U8 m[6];
  if (hw->bar[0]&1 || !(hw->bar[0]&0xFFFFFFF0) || hw->bar[0]&4)
    return FALSE;			//Need a 32-bit memory window
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|2);
  a=NForceRd(hw,NF_MAC_A);
  b=NForceRd(hw,NF_MAC_B);
  for (i=0;i<4;i++)
    m[i]=a>>(8*i);
  m[4]=b;
  m[5]=b>>8;
  if (!(m[0]|m[1]|m[2]|m[3]|m[4]|m[5]) || m[0]&1)
    return FALSE;			//No usable address
  hw->mac=0;
  for (i=0;i<6;i++)
    hw->mac=hw->mac<<8|m[i];
  i=(NForceRd(hw,NF_ADAPTER)>>24)&31;
  if (i)
    nf_phy=i;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",m[0],m[1],m[2],m[3],m[4],m[5]);
  return TRUE;
}

U0 NForceStop(CHwDev *hw)
{//Send and receive off, no interrupts, no more access to memory.
  I64 i;
  NForceWr(hw,NF_IRQ_MASK,0);
  NForceWr(hw,NF_RX_CTL,NForceRd(hw,NF_RX_CTL)&~1);
  NForceWr(hw,NF_TX_CTL,NForceRd(hw,NF_TX_CTL)&~1);
  for (i=0;i<100 && (NForceRd(hw,NF_RX_STATUS)|NForceRd(hw,NF_TX_STATUS))&1;i++)
    Sleep(1);
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3|4|0x10);	//Reset the rings
  Busy(10);
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3|4);
  NForceWr(hw,NF_IRQ_STATUS,0xFFFFFFFF);
  NForceDMA(hw,FALSE);
}

Bool NForceLink(CHwDev *hw)
{//Wait for the cable, then set the chip to the speed the PHY agreed. FALSE: no link.
  I64 i,bmsr=0,adv,lpa,c1000,s1000,ph;
  for (i=0;i<4000;i++) {
    bmsr=NForceMii(hw,1);		//Link bit latches low: read twice
    bmsr=NForceMii(hw,1);
    if (bmsr>=0 && bmsr&4)
      break;
    if (i==1500) {			//Firmware may leave it powered down: power up, agree again
      NForceMii(hw,0,0x1200);
    }
    Sleep(1);
  }
  if (bmsr<0 || !(bmsr&4))
    return FALSE;
  adv=NForceMii(hw,4);
  lpa=NForceMii(hw,5);
  c1000=NForceMii(hw,9);
  s1000=NForceMii(hw,10);
  nf_full=TRUE;
  if (c1000>=0 && s1000>=0 && c1000&0x200 && s1000&0x800)
    nf_speed=1000;
  else if (c1000>=0 && s1000>=0 && c1000&0x100 && s1000&0x400) {
    nf_speed=1000;
    nf_full=FALSE;
  } else {
    i=adv&lpa;
    if (i&0x100)
      nf_speed=100;
    else if (i&0x80) {
      nf_speed=100;
      nf_full=FALSE;
    } else if (i&0x40)
      nf_speed=10;
    else {
      nf_speed=10;
      nf_full=FALSE;
    }
  }
  ph=NForceRd(hw,NF_PHY_IF)&~0x103;
  if (!nf_full)
    ph|=0x100;
  if (nf_speed==100)
    ph|=1;
  if (nf_speed==1000)
    ph|=2;
  NForceWr(hw,NF_PHY_IF,ph);
  if (ph&0x10000000) {			//RGMII, as on the Mac
    if (nf_speed==1000)
      NForceWr(hw,NF_TX_DEFER,0x14050F);
    else
      NForceWr(hw,NF_TX_DEFER,0x16070F);
  } else
    NForceWr(hw,NF_TX_DEFER,0x15050F);
  if (nf_full)
    NForceWr(hw,NF_MISC1,0x3B0F3C);
  else
    NForceWr(hw,NF_MISC1,0x3B0F3E);
  switch (nf_speed) {
    case 1000: NForceWr(hw,NF_LINK_SPEED,0x10000|50); break;
    case 100:  NForceWr(hw,NF_LINK_SPEED,0x10000|100); break;
    default:   NForceWr(hw,NF_LINK_SPEED,0x10000|1000);
  }
  return TRUE;
}

Bool NForceStart(CHwDev *hw)
{
  I64 i,a,b;
  NForceStop(hw);
  if (!nf_rx) {
    //The code heap is below 2 GB. Memory addresses are real addresses in TempleOS.
    nf_rx=CAllocAligned(NF_NUM*sizeof(CNfDesc),0x1000,adam_task->code_heap);
    nf_tx=CAllocAligned(NF_NUM*sizeof(CNfDesc),0x1000,adam_task->code_heap);
    nf_rx_buf=CAllocAligned(NF_NUM*NF_BUF,0x1000,adam_task->code_heap);
    nf_tx_buf=CAllocAligned(NF_NUM*NF_BUF,0x1000,adam_task->code_heap);
  }
  for (i=0;i<NF_NUM;i++) {
    nf_rx[i].addr_hi=0;
    nf_rx[i].addr_lo=(nf_rx_buf+i*NF_BUF)(I64);
    nf_rx[i].vlan=0;
    nf_rx[i].flags=NF_RX_AVAIL|NF_BUF;
    nf_tx[i].addr_hi=0;
    nf_tx[i].addr_lo=(nf_tx_buf+i*NF_BUF)(I64);
    nf_tx[i].vlan=0;
    nf_tx[i].flags=0;			//Free
  }
  nf_rx_pos=nf_tx_pos=0;
  NForceFlush(nf_rx,NF_NUM*sizeof(CNfDesc));
  NForceFlush(nf_tx,NF_NUM*sizeof(CNfDesc));
  NForceFlush(nf_rx_buf,NF_NUM*NF_BUF);
  NForceFlush(nf_tx_buf,NF_NUM*NF_BUF);

  NForceWr(hw,NF_POWER2,NForceRd(hw,NF_POWER2)&~0x0F15);	//Power up (forcedeth: POWERUP_MASK)
  NForceDMA(hw,TRUE);
  //MAC reset, keeping the address, as forcedeth does on chips with power control.
  a=NForceRd(hw,NF_MAC_A);
  b=NForceRd(hw,NF_MAC_B);
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3|4|0x10);
  NForceWr(hw,NF_MAC_RESET,0xF3);
  Busy(64);
  NForceWr(hw,NF_MAC_RESET,0);
  Busy(64);
  NForceWr(hw,NF_MAC_A,a);
  NForceWr(hw,NF_MAC_B,b);
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3|4);
  NForceWr(hw,NF_SETUP6,0);
  //Rings
  NForceWr(hw,NF_RX_RING,nf_rx(I64)&0xFFFFFFFF);
  NForceWr(hw,NF_RX_RING_HI,nf_rx(I64)>>32);
  NForceWr(hw,NF_TX_RING,nf_tx(I64)&0xFFFFFFFF);
  NForceWr(hw,NF_TX_RING_HI,nf_tx(I64)>>32);
  NForceWr(hw,NF_RING_SIZES,(NF_NUM-1)<<16|(NF_NUM-1));
  NForceWr(hw,NF_LINK_SPEED,0x10000|1000);	//10 Mbit/s until the PHY says
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3);
  for (i=0;i<100 && !(NForceRd(hw,NF_SETUP5)&0x80000000);i++)
    Busy(5);
  NForceWr(hw,NF_MII_MASK,0);
  NForceWr(hw,NF_IRQ_STATUS,0xFFFFFFFF);
  NForceWr(hw,NF_MII_STATUS,0xF);
  NForceWr(hw,NF_MISC1,0x3B0F3C);
  NForceWr(hw,NF_TX_STATUS,NForceRd(hw,NF_TX_STATUS));
  NForceWr(hw,NF_FILTER,0x7F0000|0x80);		//Everyone; network/ sorts out what is ours
  NForceWr(hw,NF_OFFLOAD,NF_BUF);
  NForceWr(hw,NF_RX_STATUS,NForceRd(hw,NF_RX_STATUS));
  NForceWr(hw,NF_RX_DEFER,0x16);		//forcedeth's default
  NForceWr(hw,NF_SETUP6,3);
  NForceWr(hw,NF_ADAPTER,nf_phy<<24|0x40000|0x100000);
  NForceWr(hw,NF_MII_SPEED,0x100|5);
  NForceWr(hw,NF_MCAST_A,0xFFFFFFFF);		//Every group address, broadcast included
  NForceWr(hw,NF_MCAST_B,0xFFFF);
  NForceWr(hw,NF_MCMASK_A,0xFFFFFFFF);
  NForceWr(hw,NF_MCMASK_B,0xFFFF);
  NForceWr(hw,NF_IRQ_MASK,0);			//No interrupts
  i=NForceLink(hw);
  StrPrint(nf_diag,"bar %X phy %d BMCR %04X BMSR %04X speed %d full %d, PHY_IF %08X SETUP5 %08X",
	hw->bar[0],nf_phy,NForceMii(hw,0),NForceMii(hw,1),nf_speed,
	nf_full,NForceRd(hw,NF_PHY_IF),NForceRd(hw,NF_SETUP5));
  if (!i) {				//No cable
    NForceStop(hw);
    return FALSE;
  }
  NForceWr(hw,NF_RX_CTL,NForceRd(hw,NF_RX_CTL)|1);
  NForceWr(hw,NF_TX_CTL,NForceRd(hw,NF_TX_CTL)|1);
  return TRUE;
}

Bool NForceSend(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the chip still owns this entry.
  CNfDesc *t=&nf_tx[nf_tx_pos];
  U8 *b=nf_tx_buf+nf_tx_pos*NF_BUF;
  NForceFlush(t,sizeof(CNfDesc));
  if (size<14 || size>NF_FRAME_MAX || t->flags&NF_TX_VALID)
    return FALSE;
  MemCpy(b,buf,size);
  if (size<60) {			//Pad short frames ourselves
    MemSet(b+size,0,60-size);
    size=60;
  }
  NForceFlush(b,size);
  t->flags=NF_TX_VALID|NF_TX_LAST|(size-1);
  NForceFlush(t,sizeof(CNfDesc));
  nf_tx_pos=(nf_tx_pos+1)%NF_NUM;
  NForceWr(hw,NF_TXRX_CTL,NF_TXRX_DESC3|1);	//Kick
  return TRUE;
}

I64 NForceRecv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CNfDesc *r=&nf_rx[nf_rx_pos];
  I64 f,len,res=-1;
  NForceFlush(r,sizeof(CNfDesc));
  f=r->flags;
  if (f&NF_RX_AVAIL)
    return 0;
  NForceWr(hw,NF_IRQ_STATUS,NForceRd(hw,NF_IRQ_STATUS));	//Nothing stays latched
  len=f&NF_LEN_MASK;
  NForceFlush(nf_rx_buf+nf_rx_pos*NF_BUF,NF_BUF);
  if (f&NF_RX_GOOD && !(f&NF_RX_ERROR) && len>=14 && len<=NF_FRAME_MAX+4 && len<=max) {
    if (len>NF_FRAME_MAX)
      len=NF_FRAME_MAX;
    MemCpy(dst,nf_rx_buf+nf_rx_pos*NF_BUF,len);
    res=len;
    nf_rx_got++;
  } else
    nf_rx_bad++;
  r->flags=NF_RX_AVAIL|NF_BUF;		//Give this buffer back to the chip
  NForceFlush(r,sizeof(CNfDesc));
  nf_rx_pos=(nf_rx_pos+1)%NF_NUM;
  return res;
}

U0 NForceStatus(CHwDev *hw,U8 *st)
{//For the Hardware window.
  I64 bmsr=NForceMii(hw,1);
  bmsr=NForceMii(hw,1);
  if (bmsr>=0 && bmsr&4)
    StrPrint(st,"%s, cable connected, %d Mbit/s",hw->note,nf_speed);
  else
    StrPrint(st,"%s, no cable",hw->note);
}

U0 NForceAdd(I64 dev_id)
{
  CHwDriver *d=HwDriverAdd("NForce",HW_BUS_PCI,&NForceProbe,0x10DE,dev_id);
  d->net_start=&NForceStart;
  d->net_stop=&NForceStop;
  d->net_send=&NForceSend;
  d->net_recv=&NForceRecv;
  d->status=&NForceStatus;
}
NForceAdd(0x0AB0);	//MCP79: the 2009 MacBook Pro
NForceAdd(0x0AB1);
NForceAdd(0x0AB2);
NForceAdd(0x0AB3);

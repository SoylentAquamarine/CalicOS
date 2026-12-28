#help_index "Devices;Network"
//Tulip.HC - DEC "Tulip" Ethernet: 21140 (1011:0009), the "Legacy Network Adapter" of Hyper-V
//and many 1990s cards, and 21143 (1011:0019), QEMU's "tulip".
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: 16 control registers (CSRs), 8 ports apart. Two rings of 16-byte
//descriptors, one for receiving and one for sending, each owned by the card while bit 31 of
//its first word is set. The card only takes frames for addresses given to it in a "setup
//frame", sent like any frame. The card's own address is in a serial ROM read through CSR9.
//Names are from Digital's 21143 hardware reference manual.
//
//SAFETY, as E1000.HC: the card writes only into the receive buffers set up in TulipStart;
//frames are copied out before they are looked at, and the length is checked; no interrupts;
//after TulipStop the card is reset and may not touch memory.

#define TLP_CSR0	0x00
#define TLP_CSR1	0x08
#define TLP_CSR2	0x10
#define TLP_CSR3	0x18
#define TLP_CSR4	0x20
#define TLP_CSR5	0x28
#define TLP_CSR6	0x30
#define TLP_CSR7	0x38
#define TLP_CSR9	0x48
#define TLP_NUM		16
#define TLP_BUF		1536
#define TLP_FRAME_MAX	1514
#define TLP_OWN		0x80000000

#define TLP_ROM_SR	0x800	//CSR9: serial ROM selected
#define TLP_ROM_RD	0x4000	//CSR9: read
#define TLP_ROM_CS	1
#define TLP_ROM_CLK	2
#define TLP_ROM_DI	4
#define TLP_ROM_DO	8

class CTulipDesc
{
  U32	status,ctl,buf1,buf2;
};

CTulipDesc *tlp_rx=NULL,*tlp_tx=NULL;
U8 *tlp_rx_buf=NULL,*tlp_tx_buf=NULL;
I64 tlp_rx_pos,tlp_tx_pos;

U0 TulipDMA(CHwDev *hw,Bool on)
{//May the card read and write memory? Bit 2 of the PCI command register. Bit 0: its ports.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|1;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

U0 TulipRomOut(CHwDev *hw,I64 v)
{
  OutU32(hw->io+TLP_CSR9,TLP_ROM_SR|TLP_ROM_RD|v);
  Busy(2);
}

I64 TulipRomRead(CHwDev *hw,I64 addr,I64 bits)
{//One 16-bit word of the serial ROM (a 93C46 has 6 address bits, a 93C66 8).
  I64 i,b,v=0,cmd=6<<bits|addr;		//Start bit 1, read opcode 10, the address
  TulipRomOut(hw,0);
  TulipRomOut(hw,TLP_ROM_CS);
  for (i=bits+2;i>=0;i--) {
    b=TLP_ROM_CS;
    if (cmd>>i&1)
      b|=TLP_ROM_DI;
    TulipRomOut(hw,b);
    TulipRomOut(hw,b|TLP_ROM_CLK);
    TulipRomOut(hw,b);
  }
  for (i=0;i<16;i++) {
    TulipRomOut(hw,TLP_ROM_CS|TLP_ROM_CLK);
    v=v<<1|ToBool(InU32(hw->io+TLP_CSR9)&TLP_ROM_DO);
    TulipRomOut(hw,TLP_ROM_CS);
  }
  TulipRomOut(hw,0);
  return v;
}

Bool TulipProbe(CHwDev *hw)
{//Reads only: the card's address, at byte 20 of the serial ROM (the 21140 and 21143 format).
  I64 i,m=0,w,bits;
  U8 b[6];
  if (!hw->io)
    return FALSE;
  TulipDMA(hw,FALSE);			//Ports only
  for (bits=6;bits<=8;bits+=2) {	//93C46, else 93C66
    for (i=0;i<3;i++) {
      w=TulipRomRead(hw,10+i,bits);
      b[i*2]=w&0xFF;
      b[i*2+1]=w>>8;
    }
    m=0;
    for (i=0;i<6;i++)
      m=(m<<8)|b[i];
    if (m && m!=0xFFFFFFFFFFFF && !(b[0]&1))	//Not a group address either
      break;
  }
  if (!m || m==0xFFFFFFFFFFFF || b[0]&1)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[1],b[2],b[3],b[4],b[5]);
  return TRUE;
}

U0 TulipStop(CHwDev *hw)
{//Reset, and no more access to memory.
  TulipDMA(hw,TRUE);			//Ports on, to reach the card at all
  OutU32(hw->io+TLP_CSR6,0);		//Stop sending and receiving
  OutU32(hw->io+TLP_CSR0,1);		//Software reset
  Busy(100);
  OutU32(hw->io+TLP_CSR7,0);		//No interrupts
  TulipDMA(hw,FALSE);
}

Bool TulipStart(CHwDev *hw)
{
  I64 i,j;
  U32 *f;
  TulipStop(hw);
  if (!tlp_rx) {			//The code heap is below 2 GB: real 32-bit addresses
    tlp_rx=CAllocAligned(TLP_NUM*sizeof(CTulipDesc),16,adam_task->code_heap);
    tlp_tx=CAllocAligned(TLP_NUM*sizeof(CTulipDesc),16,adam_task->code_heap);
    tlp_rx_buf=CAllocAligned(TLP_NUM*TLP_BUF,16,adam_task->code_heap);
    tlp_tx_buf=CAllocAligned(TLP_NUM*TLP_BUF,16,adam_task->code_heap);
  }
  for (i=0;i<TLP_NUM;i++) {
    tlp_rx[i].buf1=tlp_rx_buf+i*TLP_BUF;
    tlp_rx[i].buf2=0;
    tlp_rx[i].ctl=TLP_BUF;
    tlp_rx[i].status=TLP_OWN;		//Belongs to the card
    tlp_tx[i].buf1=tlp_tx_buf+i*TLP_BUF;
    tlp_tx[i].buf2=0;
    tlp_tx[i].ctl=0;
    tlp_tx[i].status=0;
  }
  tlp_rx[TLP_NUM-1].ctl|=1<<25;		//End of ring
  tlp_tx[TLP_NUM-1].ctl|=1<<25;
  tlp_rx_pos=tlp_tx_pos=0;
  TulipDMA(hw,TRUE);
  OutU32(hw->io+TLP_CSR0,0);		//Bus mode: plain
  OutU32(hw->io+TLP_CSR3,tlp_rx);
  OutU32(hw->io+TLP_CSR4,tlp_tx);
  OutU32(hw->io+TLP_CSR7,0);
  OutU32(hw->io+TLP_CSR5,0xFFFFFFFF);	//Clear old status
  //Start sending and receiving: whole frames only (store and forward), full duplex
  OutU32(hw->io+TLP_CSR6,1<<21|1<<9|1<<13|1<<1);
  //The setup frame: 16 addresses of 3 words each; the card uses the low 16 bits of each word.
  //Ours, then broadcast, then ours again in the unused places.
  f=tlp_tx_buf;
  MemSet(f,0,192);
  for (j=0;j<16;j++)
    for (i=0;i<3;i++)
      if (j==1)
	f[j*3+i]=0xFFFF;
      else
	f[j*3+i]=(hw->mac>>(40-i*16))&0xFF|((hw->mac>>(32-i*16))&0xFF)<<8;
  tlp_tx[0].ctl=192|1<<27|tlp_tx[0].ctl&(1<<25);	//Setup frame
  tlp_tx[0].status=TLP_OWN;
  OutU32(hw->io+TLP_CSR1,1);		//Look at the send ring now
  for (i=0;i<1000 && tlp_tx[0].status&TLP_OWN;i++)
    Sleep(1);
  tlp_tx_pos=1;
  return !(tlp_tx[0].status&TLP_OWN);
}

Bool TulipSend(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the card still owns the next descriptor.
  CTulipDesc *t=&tlp_tx[tlp_tx_pos];
  if (size<14 || size>TLP_FRAME_MAX || t->status&TLP_OWN)
    return FALSE;
  MemCpy(tlp_tx_buf+tlp_tx_pos*TLP_BUF,buf,size);
  t->ctl=size|1<<30|1<<29|t->ctl&(1<<25);	//First and last part of the frame
  t->status=TLP_OWN;			//Set last: hands it to the card
  tlp_tx_pos=(tlp_tx_pos+1)%TLP_NUM;
  OutU32(hw->io+TLP_CSR1,1);
  return TRUE;
}

I64 TulipRecv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CTulipDesc *r=&tlp_rx[tlp_rx_pos];
  I64 st=r->status,len,res=-1;		//Read once
  if (st&TLP_OWN)
    return 0;
  len=((st>>16)&0x3FFF)-4;		//The card includes the 4 check bytes
  if (!(st&0x8000) && (st&0x300)==0x300 && len>=14 && len<=TLP_FRAME_MAX && len<=max) {
    MemCpy(dst,tlp_rx_buf+tlp_rx_pos*TLP_BUF,len);
    res=len;
  }
  r->status=TLP_OWN;			//Give it back to the card
  tlp_rx_pos=(tlp_rx_pos+1)%TLP_NUM;
  OutU32(hw->io+TLP_CSR2,1);		//In case it had stopped for lack of room
  return res;
}

U0 TulipAdd(I64 dev_id)
{
  CHwDriver *d=HwDriverAdd("Tulip",HW_BUS_PCI,&TulipProbe,0x1011,dev_id);
  d->net_start=&TulipStart;
  d->net_stop=&TulipStop;
  d->net_send=&TulipSend;
  d->net_recv=&TulipRecv;
}
TulipAdd(0x0009);	//21140, 21140A: Hyper-V's Legacy Network Adapter
TulipAdd(0x0019);	//21142, 21143: QEMU

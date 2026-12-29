#help_index "Devices;Network"
//Vmxnet3.HC - VMware's paravirtual network card, PCI 15AD:07B0: the card VMware gives most
//virtual machines, also in QEMU ("vmxnet3").
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: two memory ranges: BAR0 has the doorbells (how far we have filled the
//send and receive rings), BAR1 the setup registers. Setup is one block in our memory, the
//"driver shared" area, that says where every ring is; we give its address and say ACTIVATE.
//Each ring entry belongs to whichever side has the matching "generation" bit, which flips
//every time a ring wraps round. One send queue and one receive queue, polled, no interrupts.
//Layout from VMware's vmxnet3_defs.h (in Linux) and QEMU's vmxnet3.c.
//
//SAFETY, as E1000.HC: the card writes only into the receive buffers, the completion rings and
//the shared area set up here; frames are copied out and their length checked; after
//Vmxnet3Stop the card is reset and may not touch memory.

#define VMX_N		32	//Entries in the send ring and in each receive ring
#define VMX_BUF		1536
#define VMX_FRAME_MAX	1514

//BAR1
#define VMX_VRRS	0x00
#define VMX_UVRS	0x08
#define VMX_DSAL	0x10
#define VMX_DSAH	0x18
#define VMX_CMD		0x20
#define VMX_MACL	0x28
#define VMX_MACH	0x30
//BAR0
#define VMX_IMR		0x000
#define VMX_TXPROD	0x600
#define VMX_RXPROD	0x800

#define VMX_ACTIVATE	0xCAFE0000
#define VMX_QUIESCE	0xCAFE0001
#define VMX_RESET	0xCAFE0002
#define VMX_RX_MODE	0xCAFE0003

class CVmxDesc
{
  U32	w[4];
};

U8 *vmx_pt=NULL,*vmx_vd=NULL,*vmx_shared=NULL,*vmx_qd;	//Globals aren't zeroed by themselves
CVmxDesc *vmx_tx,*vmx_txc,*vmx_rx,*vmx_rx1,*vmx_rxc;
U8 *vmx_tx_buf,*vmx_rx_buf,*vmx_data;
I64 vmx_tx_pos,vmx_tx_gen,vmx_tx_busy,vmx_txc_pos,vmx_txc_gen,
	vmx_rx_pos,vmx_rx_gen,vmx_rxc_pos,vmx_rxc_gen;

U0 VmxWr(U8 *b,I64 r,I64 v) {*(b+r)(U32 *)=v;}
U32 VmxRd(U8 *b,I64 r) {return *(b+r)(U32 *);}

I64 VmxBar(CHwDev *hw,I64 i)
{//Address of memory range i; 0 if it is not one.
  I64 a=hw->bar[i];
  if (a&1)
    return 0;
  if ((a&6)==4 && i<5)
    return a&~0xF|hw->bar[i+1]<<32;
  return a&~0xF;
}

Bool Vmxnet3Probe(CHwDev *hw)
{//Reads only: the card's address.
  I64 i,m=0,lo,hi,b0=VmxBar(hw,0),b1;
  if ((hw->bar[0]&6)==4)
    b1=VmxBar(hw,2);
  else
    b1=VmxBar(hw,1);
  if (!b0 || !b1)
    return FALSE;
  vmx_pt=MmioMap(b0,0x1000);
  vmx_vd=MmioMap(b1,0x1000);
  if (!vmx_pt || !vmx_vd)
    return FALSE;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|2);
  lo=VmxRd(vmx_vd,VMX_MACL);
  hi=VmxRd(vmx_vd,VMX_MACH);
  for (i=0;i<4;i++)
    m=m<<8|(lo>>(i*8))&0xFF;
  m=m<<8|hi&0xFF;
  m=m<<8|(hi>>8)&0xFF;
  if (!m || m==0xFFFFFFFFFFFF)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",
	m>>40&0xFF,m>>32&0xFF,m>>24&0xFF,m>>16&0xFF,m>>8&0xFF,m&0xFF);
  return TRUE;
}

U0 VmxDMA(CHwDev *hw,Bool on)
{//May the card read and write memory? Bit 2 of the PCI command register. Bit 1: its registers.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|2;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

U0 Vmxnet3Stop(CHwDev *hw)
{
  if (!vmx_vd)
    return;
  VmxWr(vmx_vd,VMX_CMD,VMX_QUIESCE);
  VmxWr(vmx_vd,VMX_CMD,VMX_RESET);
  VmxDMA(hw,FALSE);
}

U0 VmxRxGive(I64 i)
{//Hand receive buffer i to the card.
  vmx_rx[i].w[0]=vmx_rx_buf+i*VMX_BUF;
  vmx_rx[i].w[1]=0;
  vmx_rx[i].w[3]=0;
  vmx_rx[i].w[2]=VMX_BUF|vmx_rx_gen<<31;	//Last: the generation bit gives it away
}

Bool Vmxnet3Start(CHwDev *hw)
{
  I64 i;
  U8 *s,*q;
  if (!vmx_vd)
    return FALSE;
  Vmxnet3Stop(hw);
  if (!vmx_shared) {			//The code heap is below 2 GB: real 32-bit addresses
    vmx_shared=CAllocAligned(1024,64,adam_task->code_heap);
    vmx_qd=CAllocAligned(512,128,adam_task->code_heap);
    vmx_tx=CAllocAligned(VMX_N*16,512,adam_task->code_heap);
    vmx_txc=CAllocAligned(VMX_N*16,512,adam_task->code_heap);
    vmx_rx=CAllocAligned(VMX_N*16,512,adam_task->code_heap);
    vmx_rx1=CAllocAligned(VMX_N*16,512,adam_task->code_heap);
    vmx_rxc=CAllocAligned(2*VMX_N*16,512,adam_task->code_heap);
    vmx_data=CAllocAligned(VMX_N*128,128,adam_task->code_heap);
    vmx_tx_buf=CAllocAligned(VMX_N*VMX_BUF,64,adam_task->code_heap);
    vmx_rx_buf=CAllocAligned(VMX_N*VMX_BUF,64,adam_task->code_heap);
  }
  s=vmx_shared;
  q=vmx_qd;
  MemSet(s,0,1024);
  MemSet(q,0,512);
  MemSet(vmx_tx,0,VMX_N*16);
  MemSet(vmx_txc,0,VMX_N*16);
  MemSet(vmx_rx,0,VMX_N*16);
  MemSet(vmx_rx1,0,VMX_N*16);		//The second receive ring stays empty: never needed
  MemSet(vmx_rxc,0,2*VMX_N*16);
  if (VmxRd(vmx_vd,VMX_VRRS)&1)		//Use version 1 of the card and of UPT
    VmxWr(vmx_vd,VMX_VRRS,1);
  else
    return FALSE;
  if (VmxRd(vmx_vd,VMX_UVRS)&1)
    VmxWr(vmx_vd,VMX_UVRS,1);
  //The driver shared area
  *(s+0)(U32 *)=0xBABEFEE1;		//Magic
  *(s+8)(U32 *)=1;			//Driver version
  *(s+12)(U32 *)=2|5<<2;		//64-bit, "other" operating system
  *(s+16)(U32 *)=1;			//Card version we use
  *(s+20)(U32 *)=1;			//UPT version we use
  *(s+40)(I64 *)=q;			//Queue descriptions
  *(s+52)(U32 *)=512;
  *(s+56)(U32 *)=1500;			//MTU
  *(s+60)(U16 *)=1;			//Receive pieces for one frame
  *(s+62)(U8 *)=1;			//Send queues
  *(s+63)(U8 *)=1;			//Receive queues
  *(s+80)(U8 *)=1;			//Interrupts: mask by themselves
  *(s+81)(U8 *)=1;			//One
  *(s+108)(U32 *)=1;			//All off: we poll
  *(s+120)(U32 *)=1|4;			//Take frames for our address and broadcast
  //Send queue description
  *(q+16)(I64 *)=vmx_tx;
  *(q+24)(I64 *)=vmx_data;
  *(q+32)(I64 *)=vmx_txc;
  *(q+56)(U32 *)=VMX_N;
  *(q+60)(U32 *)=VMX_N;
  *(q+64)(U32 *)=VMX_N;
  //Receive queue description, after it
  *(q+256+16)(I64 *)=vmx_rx;
  *(q+256+24)(I64 *)=vmx_rx1;
  *(q+256+32)(I64 *)=vmx_rxc;
  *(q+256+56)(U32 *)=VMX_N;
  *(q+256+60)(U32 *)=VMX_N;
  *(q+256+64)(U32 *)=2*VMX_N;
  vmx_tx_pos=vmx_txc_pos=vmx_rx_pos=vmx_rxc_pos=vmx_tx_busy=0;
  vmx_tx_gen=vmx_txc_gen=vmx_rx_gen=vmx_rxc_gen=1;
  for (i=0;i<VMX_N;i++)
    VmxRxGive(i);
  vmx_rx_gen=0;				//The next round of the ring
  VmxDMA(hw,TRUE);
  VmxWr(vmx_vd,VMX_DSAL,s);
  VmxWr(vmx_vd,VMX_DSAH,0);
  VmxWr(vmx_vd,VMX_CMD,VMX_ACTIVATE);
  if (VmxRd(vmx_vd,VMX_CMD)) {		//0 means it worked
    VmxDMA(hw,FALSE);
    return FALSE;
  }
  VmxWr(vmx_vd,VMX_CMD,VMX_RX_MODE);
  VmxWr(vmx_pt,VMX_IMR,1);		//Interrupt 0 masked
  VmxWr(vmx_pt,VMX_RXPROD,0);
  return TRUE;
}

U0 VmxTxDone()
{//Count the frames the card has finished sending.
  while (vmx_txc[vmx_txc_pos].w[3]>>31==vmx_txc_gen) {
    if (vmx_tx_busy)
      vmx_tx_busy--;
    if (++vmx_txc_pos==VMX_N) {
      vmx_txc_pos=0;
      vmx_txc_gen^=1;
    }
  }
}

Bool Vmxnet3Send(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the ring is full.
  CVmxDesc *t;
  no_warn hw;
  if (size<14 || size>VMX_FRAME_MAX || !vmx_shared)
    return FALSE;
  VmxTxDone;
  if (vmx_tx_busy>=VMX_N-1)
    return FALSE;
  t=&vmx_tx[vmx_tx_pos];
  MemCpy(vmx_tx_buf+vmx_tx_pos*VMX_BUF,buf,size);
  t->w[0]=vmx_tx_buf+vmx_tx_pos*VMX_BUF;
  t->w[1]=0;
  t->w[3]=1<<12|1<<13;			//End of the frame; report when sent
  t->w[2]=size|vmx_tx_gen<<14;		//Last: the generation bit gives it away
  vmx_tx_busy++;
  if (++vmx_tx_pos==VMX_N) {
    vmx_tx_pos=0;
    vmx_tx_gen^=1;
  }
  VmxWr(vmx_pt,VMX_TXPROD,vmx_tx_pos);
  return TRUE;
}

I64 Vmxnet3Recv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CVmxDesc *c;
  I64 w0,w2,idx,len,res=-1;
  no_warn hw;
  if (!vmx_shared)
    return 0;
  c=&vmx_rxc[vmx_rxc_pos];
  if (c->w[3]>>31!=vmx_rxc_gen)
    return 0;
  w0=c->w[0];				//Read once
  w2=c->w[2];
  idx=w0&0xFFF;
  len=w2&0x3FFF;
  if (!(w0>>16&0x3FF) && idx<VMX_N && w0&0xC000==0xC000 && !(w2&0x4000) &&
	len>=14 && len<=VMX_FRAME_MAX && len<=max) {
    MemCpy(dst,vmx_rx_buf+idx*VMX_BUF,len);
    res=len;
  }
  if (++vmx_rxc_pos==2*VMX_N) {
    vmx_rxc_pos=0;
    vmx_rxc_gen^=1;
  }
  VmxRxGive(vmx_rx_pos);		//The card uses its ring in order: give the next one back
  if (++vmx_rx_pos==VMX_N) {
    vmx_rx_pos=0;
    vmx_rx_gen^=1;
  }
  VmxWr(vmx_pt,VMX_RXPROD,vmx_rx_pos);
  return res;
}

CHwDriver *vmx_drv=HwDriverAdd("Vmxnet3",HW_BUS_PCI,&Vmxnet3Probe,0x15AD,0x07B0);
vmx_drv->net_start=&Vmxnet3Start;
vmx_drv->net_stop=&Vmxnet3Stop;
vmx_drv->net_send=&Vmxnet3Send;
vmx_drv->net_recv=&Vmxnet3Recv;

#help_index "Devices;Network"
//PCnet.HC - AMD PCnet-PCI II (Am79C970A) and PCnet-FAST III (Am79C973), PCI 1022:2000.
//VirtualBox's default network card for many guests, also in QEMU ("pcnet") and VMware.
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: registers sit behind two I/O ports: write a register number to RAP,
//then read or write it at RDP (CSRs) or BDP (BCRs). We use 32-bit descriptors (software
//style 2). An "init block" in memory tells the card its address and where the two rings
//of descriptors are. A descriptor belongs to the card while its OWN bit (15) is set.
//
//SAFETY, as E1000.HC: the card writes only into the receive buffers set up in PCnetStart;
//frames are copied out before they are looked at; no interrupts; after PCnetStop the card
//is stopped and may not touch memory. Names are from AMD's Am79C973 data sheet.

#define PCN_RDP		0x10	//16-bit I/O mode (the mode after reset)
#define PCN_RAP		0x12
#define PCN_RESET	0x14	//Reading it resets the card
#define PCN_BDP		0x16

#define PCN_NUM		32	//Entries in each ring: 2^5, so the init block says 5
#define PCN_LOG		5
#define PCN_BUF		1536
#define PCN_FRAME_MAX	1514

#define PCN_OWN		0x8000
#define PCN_ERR		0x4000
#define PCN_STP		0x0200	//First part of a frame
#define PCN_ENP		0x0100	//Last part of a frame

class CPCnetDesc
{//Receive and send descriptors have the same shape in software style 2.
  U32	addr;
  U16	bcnt;		//Minus the buffer size, top 4 bits set
  U16	status;
  U32	mcnt;		//Receive: frame size in bits 0-11
  U32	res;
};

class CPCnetInit
{//Init block, software style 2
  U16	mode;
  U8	rlen,tlen;	//Ring sizes: log2 in the top 4 bits
  U8	mac[6];
  U16	res;
  U8	ladrf[8];	//Group addresses: none
  U32	rdra,tdra;	//Ring addresses
};

CPCnetDesc *pcn_rx=NULL,*pcn_tx=NULL;
CPCnetInit *pcn_init=NULL;
U8 *pcn_rx_buf=NULL,*pcn_tx_buf=NULL;
I64 pcn_rx_pos,pcn_tx_pos;

I64 PCnetCsrRd(CHwDev *hw,I64 n)
{
  OutU16(hw->io+PCN_RAP,n);
  return InU16(hw->io+PCN_RDP);
}

U0 PCnetCsrWr(CHwDev *hw,I64 n,I64 v)
{
  OutU16(hw->io+PCN_RAP,n);
  OutU16(hw->io+PCN_RDP,v);
}

U0 PCnetBcrWr(CHwDev *hw,I64 n,I64 v)
{
  OutU16(hw->io+PCN_RAP,n);
  OutU16(hw->io+PCN_BDP,v);
}

U0 PCnetDMA(CHwDev *hw,Bool on)
{//May the card read and write memory? Bit 2 of the PCI command register. Bit 0: its ports.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|1;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

Bool PCnetProbe(CHwDev *hw)
{//Reads only: the card's address from its address PROM, the first 6 ports.
  I64 i,m=0;
  U8 b[6];
  if (!(hw->bar[0]&1) || !hw->io)
    return FALSE;			//Not an I/O range
  for (i=0;i<6;i++)
    b[i]=InU8(hw->io+i);
  for (i=0;i<6;i++)
    m=(m<<8)|b[i];
  if (!m || m==0xFFFFFFFFFFFF)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[1],b[2],b[3],b[4],b[5]);
  return TRUE;
}

U0 PCnetStop(CHwDev *hw)
{//Stop, reset, and no more access to memory.
  PCnetDMA(hw,TRUE);			//Ports on, to reach the card at all
  PCnetCsrWr(hw,0,4);			//STOP
  Sleep(10);
  InU16(hw->io+PCN_RESET);
  Sleep(10);
  PCnetDMA(hw,FALSE);
}

Bool PCnetStart(CHwDev *hw)
{
  I64 i;
  PCnetStop(hw);
  if (!pcn_rx) {			//The code heap is below 2 GB: real 32-bit addresses
    pcn_rx=CAllocAligned(PCN_NUM*sizeof(CPCnetDesc),16,adam_task->code_heap);
    pcn_tx=CAllocAligned(PCN_NUM*sizeof(CPCnetDesc),16,adam_task->code_heap);
    pcn_init=CAllocAligned(sizeof(CPCnetInit),16,adam_task->code_heap);
    pcn_rx_buf=CAllocAligned(PCN_NUM*PCN_BUF,16,adam_task->code_heap);
    pcn_tx_buf=CAllocAligned(PCN_NUM*PCN_BUF,16,adam_task->code_heap);
  }
  MemSet(pcn_tx,0,PCN_NUM*sizeof(CPCnetDesc));
  for (i=0;i<PCN_NUM;i++) {
    pcn_rx[i].addr=pcn_rx_buf+i*PCN_BUF;
    pcn_rx[i].bcnt=((-PCN_BUF)&0x0FFF)|0xF000;
    pcn_rx[i].mcnt=0;
    pcn_rx[i].res=0;
    pcn_rx[i].status=PCN_OWN;		//Belongs to the card
    pcn_tx[i].addr=pcn_tx_buf+i*PCN_BUF;
  }
  pcn_rx_pos=pcn_tx_pos=0;
  MemSet(pcn_init,0,sizeof(CPCnetInit));
  pcn_init->mode=0;			//Normal: our address and broadcast, no spying
  pcn_init->rlen=PCN_LOG<<4;
  pcn_init->tlen=PCN_LOG<<4;
  for (i=0;i<6;i++)
    pcn_init->mac[i]=(hw->mac>>((5-i)*8))&0xFF;
  pcn_init->rdra=pcn_rx;
  pcn_init->tdra=pcn_tx;

  PCnetDMA(hw,TRUE);
  PCnetBcrWr(hw,20,2);			//Software style 2: 32-bit descriptors and init block
  PCnetCsrWr(hw,1,pcn_init&0xFFFF);
  PCnetCsrWr(hw,2,(pcn_init>>16)&0xFFFF);
  PCnetCsrWr(hw,3,0x5F00);		//Every interrupt masked: we poll
  PCnetCsrWr(hw,4,0x0915|0x0800);	//Pad short frames to 64 bytes
  PCnetCsrWr(hw,0,1);			//INIT: the card reads the init block
  for (i=0;i<1000 && !(PCnetCsrRd(hw,0)&0x100);i++)
    Sleep(1);
  if (i==1000) {
    PCnetStop(hw);
    return FALSE;
  }
  PCnetCsrWr(hw,0,0x0102);		//Clear "init done", START. Interrupts stay off.
  for (i=0;i<1000 && (PCnetCsrRd(hw,0)&0x30)!=0x30;i++)
    Sleep(1);				//Receiver and sender on
  if (i==1000) {
    PCnetStop(hw);
    return FALSE;
  }
  return TRUE;
}

Bool PCnetSend(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the card still owns the next descriptor.
  CPCnetDesc *t=&pcn_tx[pcn_tx_pos];
  if (size<14 || size>PCN_FRAME_MAX || t->status&PCN_OWN)
    return FALSE;
  MemCpy(pcn_tx_buf+pcn_tx_pos*PCN_BUF,buf,size);
  t->bcnt=((-size)&0x0FFF)|0xF000;
  t->mcnt=0;
  t->status=PCN_OWN|PCN_STP|PCN_ENP;	//Set last: hands it to the card
  pcn_tx_pos=(pcn_tx_pos+1)%PCN_NUM;
  PCnetCsrWr(hw,0,0x0008);		//TDMD: look at the send ring now
  return TRUE;
}

I64 PCnetRecv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CPCnetDesc *r=&pcn_rx[pcn_rx_pos];
  I64 res=-1,st=r->status,len;
  no_warn hw;
  if (st&PCN_OWN)
    return 0;
  len=(r->mcnt&0xFFF)-4;		//Read once. The card includes the 4 check bytes.
  if (!(st&PCN_ERR) && (st&(PCN_STP|PCN_ENP))==(PCN_STP|PCN_ENP) &&
	len>=14 && len<=PCN_FRAME_MAX && len<=max) {
    MemCpy(dst,pcn_rx_buf+pcn_rx_pos*PCN_BUF,len);
    res=len;
  }
  r->mcnt=0;
  r->bcnt=((-PCN_BUF)&0x0FFF)|0xF000;
  r->status=PCN_OWN;			//Give it back to the card
  pcn_rx_pos=(pcn_rx_pos+1)%PCN_NUM;
  return res;
}

U0 PCnetAdd()
{
  CHwDriver *d=HwDriverAdd("PCnet",HW_BUS_PCI,&PCnetProbe,0x1022,0x2000);
  d->net_start=&PCnetStart;
  d->net_stop=&PCnetStop;
  d->net_send=&PCnetSend;
  d->net_recv=&PCnetRecv;
}
PCnetAdd;

#help_index "Devices;Network"
//E100.HC - Intel 8255x Fast Ethernet (82557, 82558, 82559, 82550, 82551, 82562): the
//"EtherExpress PRO/100" family, on many boards and cards from 1997 to about 2005, and in
//QEMU ("i82557b", "i82559er" and the other eepro100 models).
//
//WHAT IT DOES: finds the card, starts and stops it, sends one frame, collects one frame,
//the same four jobs as E1000.HC.
//
//HOW THE CARD WORKS: the System Control Block (SCB) is a few I/O ports: status, command, a
//pointer, and PORT for a reset. The card has two units. The command unit (CU) runs command
//blocks we put in memory: set our address, configure, send a frame. The receive unit (RU)
//writes frames into receive frame descriptors (RFDs), a ring we set up. Both use simplified
//mode: the frame is inside the block, with no separate buffer lists. The card's address is
//in a small serial EEPROM, read by toggling bits. Names are from Intel's "8255x 10/100 Mbps
//Ethernet Controller Family Open Source Software Developer Manual".
//
//SAFETY, as E1000.HC: the card writes only into the receive ring and the command block set
//up here; frames are copied out before they are looked at, and the length is checked; no
//interrupts; after E100Stop the card is reset and may not touch memory.

#define E1H_STATUS	0x00	//SCB status word
#define E1H_CMD		0x02	//SCB command byte
#define E1H_MASK	0x03	//SCB interrupt mask byte
#define E1H_PTR		0x04	//SCB general pointer
#define E1H_PORT	0x08
#define E1H_EEPROM	0x0E

#define E1H_EESK	1	//EEPROM clock
#define E1H_EECS	2	//EEPROM chip select
#define E1H_EEDI	4	//Data to the EEPROM
#define E1H_EEDO	8	//Data from the EEPROM

#define E1H_CU_START	0x10
#define E1H_CU_BASE	0x60
#define E1H_RU_START	0x01
#define E1H_RU_BASE	0x06

#define E1H_C		0x8000	//Status: complete
#define E1H_OK		0x2000	//Status: no error
#define E1H_EL		0x8000	//Command: last in the list

#define E1H_NUM		16	//Receive frame descriptors
#define E1H_DATA	1536
#define E1H_FRAME_MAX	1514

class CE1hRfd
{//Receive frame descriptor, simplified mode: the frame follows it.
  U16	status,cmd;
  U32	link,rbd;
  U16	count,size;	//count: bits 0-13 the frame's length, 15 the card is done
  U8	data[E1H_DATA];
};

class CE1hCb
{//Command block. For a transmit command, simplified mode: the frame follows.
  U16	status,cmd;
  U32	link;
  U32	tbd;		//Transmit: 0xFFFFFFFF, no buffer list
  U16	count;		//Transmit: length, bit 15 "the whole frame is here"
  U8	thresh,tbd_num;
  U8	data[E1H_DATA];
};

CE1hRfd *e1h_rfd=NULL;
CE1hCb *e1h_cb=NULL;
I64 e1h_pos;

U0 E100DMA(CHwDev *hw,Bool on)
{//May the card read and write memory? Bit 2 of the PCI command register. Bit 0: its ports.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4)|1;
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

Bool E100CmdWait(CHwDev *hw)
{//The card takes a command by clearing the command byte.
  I64 i;
  for (i=0;i<10000;i++) {
    if (!InU8(hw->io+E1H_CMD))
      return TRUE;
    Busy(10);
  }
  return FALSE;
}

Bool E100Cmd(CHwDev *hw,I64 cmd,I64 ptr)
{
  if (!E100CmdWait(hw))
    return FALSE;
  OutU32(hw->io+E1H_PTR,ptr);
  OutU8(hw->io+E1H_CMD,cmd);
  return E100CmdWait(hw);
}

U0 E100EeOut(CHwDev *hw,I64 v)
{
  OutU16(hw->io+E1H_EEPROM,v);
  Busy(4);
}

I64 E100EeRead(CHwDev *hw,I64 addr,I64 *_bits)
{//One 16-bit word of the EEPROM. *_bits: address width, found on the first read (when 0)
//by watching for the EEPROM's "dummy zero" after the last address bit.
  I64 i,v=0,b,cmd,n=*_bits;
  if (!n)
    n=8;
  E100EeOut(hw,E1H_EECS);
  cmd=6<<n|addr;			//Read: start bit 1, opcode 10, then the address
  for (i=n+2;i>=0;i--) {
    b=E1H_EECS;
    if (cmd>>i&1)
      b|=E1H_EEDI;
    E100EeOut(hw,b);
    E100EeOut(hw,b|E1H_EESK);
    E100EeOut(hw,b);
    if (i<n && !*_bits && !(InU16(hw->io+E1H_EEPROM)&E1H_EEDO)) {
      *_bits=n-i;			//The dummy zero came early: a shorter address
      break;
    }
  }
  if (!*_bits)
    *_bits=n;
  for (i=0;i<16;i++) {
    E100EeOut(hw,E1H_EECS|E1H_EESK);
    v=v<<1|ToBool(InU16(hw->io+E1H_EEPROM)&E1H_EEDO);
    E100EeOut(hw,E1H_EECS);
  }
  E100EeOut(hw,0);
  return v;
}

Bool E100Probe(CHwDev *hw)
{//Reads only: the card's address from the EEPROM, words 0-2.
  I64 i,m=0,w,bits=0;
  U8 b[6];
  if (!hw->io)
    return FALSE;			//No I/O range
  E100DMA(hw,FALSE);			//Ports only
  E100EeRead(hw,0,&bits);		//Finds the address width
  for (i=0;i<3;i++) {
    w=E100EeRead(hw,i,&bits);
    b[i*2]=w&0xFF;
    b[i*2+1]=w>>8;
  }
  for (i=0;i<6;i++)
    m=(m<<8)|b[i];
  if (!m || m==0xFFFFFFFFFFFF)
    return FALSE;
  hw->mac=m;
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",b[0],b[1],b[2],b[3],b[4],b[5]);
  return TRUE;
}

U0 E100Stop(CHwDev *hw)
{//Reset, and no more access to memory.
  E100DMA(hw,TRUE);			//Ports on, to reach the card at all
  OutU32(hw->io+E1H_PORT,0);		//Software reset
  Busy(20);
  OutU8(hw->io+E1H_MASK,1);		//Every interrupt masked
  E100DMA(hw,FALSE);
}

Bool E100Run(CHwDev *hw)
{//Run the one command block e1h_cb and wait until it is done.
  I64 i;
  e1h_cb->status=0;
  e1h_cb->cmd|=E1H_EL;
  e1h_cb->link=e1h_cb;
  if (!E100Cmd(hw,E1H_CU_START,e1h_cb))
    return FALSE;
  for (i=0;i<100000 && !(e1h_cb->status&E1H_C);i++)
    Busy(1);
  return (e1h_cb->status&(E1H_C|E1H_OK))==(E1H_C|E1H_OK);
}

U8 e1h_config[22]={22,0x08,0,0,0,0,0x32,0x03,0x01,0,0x2E,0,0x60,0,0xF2,0x48,0,0x40,
	0xF2,0x80,0x3F,0x05};

Bool E100Start(CHwDev *hw)
{
  I64 i;
  U8 *p;
  E100Stop(hw);
  if (!e1h_rfd) {			//The code heap is below 2 GB: real 32-bit addresses
    e1h_rfd=CAllocAligned(E1H_NUM*sizeof(CE1hRfd),16,adam_task->code_heap);
    e1h_cb=CAllocAligned(sizeof(CE1hCb),16,adam_task->code_heap);
  }
  MemSet(e1h_rfd,0,E1H_NUM*sizeof(CE1hRfd));
  for (i=0;i<E1H_NUM;i++) {
    e1h_rfd[i].link=&e1h_rfd[(i+1)%E1H_NUM];
    e1h_rfd[i].rbd=0xFFFFFFFF;
    e1h_rfd[i].size=E1H_DATA;
  }
  e1h_rfd[E1H_NUM-1].cmd=E1H_EL;	//The card stops before the one we read next
  e1h_pos=0;
  E100DMA(hw,TRUE);
  OutU8(hw->io+E1H_MASK,1);
  if (!E100Cmd(hw,E1H_CU_BASE,0) || !E100Cmd(hw,E1H_RU_BASE,0))
    goto fail;				//Addresses are plain physical addresses
  MemSet(e1h_cb,0,sizeof(CE1hCb));
  e1h_cb->cmd=1;			//Individual address setup
  p=&e1h_cb->tbd;
  for (i=0;i<6;i++)
    p[i]=(hw->mac>>((5-i)*8))&0xFF;
  if (!E100Run(hw))
    goto fail;
  MemSet(e1h_cb,0,sizeof(CE1hCb));
  e1h_cb->cmd=2;			//Configure
  MemCpy(&e1h_cb->tbd,e1h_config,22);
  if (!E100Run(hw))
    goto fail;
  if (!E100Cmd(hw,E1H_RU_START,e1h_rfd))
    goto fail;
  return TRUE;
fail:
  E100Stop(hw);
  return FALSE;
}

Bool E100Send(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame and wait for it: one command block, used once at a time.
  if (size<14 || size>E1H_FRAME_MAX)
    return FALSE;
  if (e1h_cb->cmd && !(e1h_cb->status&E1H_C))
    return FALSE;			//The last one is still going
  MemSet(e1h_cb,0,16);
  e1h_cb->cmd=4;			//Transmit, simplified mode
  e1h_cb->tbd=0xFFFFFFFF;
  e1h_cb->count=size|0x8000;
  e1h_cb->thresh=0xE0;			//Start sending after 224*8 bytes are in
  MemCpy(e1h_cb->data,buf,size);
  return E100Run(hw);
}

I64 E100Recv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CE1hRfd *r=&e1h_rfd[e1h_pos];
  I64 st=r->status,len=r->count&0x3FFF,res=-1;	//Read once
  if (!(st&E1H_C)) {
    if (((InU16(hw->io+E1H_STATUS)>>2)&15)==2)	//The RU ran out of room: start it again
      E100Cmd(hw,E1H_RU_START,r);
    return 0;
  }
  if (st&E1H_OK && len>=14 && len<=E1H_FRAME_MAX && len<=max) {
    MemCpy(dst,r->data,len);
    res=len;
  }
  r->status=0;
  r->count=0;
  r->cmd=E1H_EL;			//This one is now the end of the ring,
  e1h_rfd[(e1h_pos+E1H_NUM-1)%E1H_NUM].cmd=0;	//and the one before it no longer
  e1h_pos=(e1h_pos+1)%E1H_NUM;
  return res;
}

U0 E100Add(I64 dev_id)
{
  CHwDriver *d=HwDriverAdd("E100",HW_BUS_PCI,&E100Probe,0x8086,dev_id);
  d->net_start=&E100Start;
  d->net_stop=&E100Stop;
  d->net_send=&E100Send;
  d->net_recv=&E100Recv;
}
E100Add(0x1229);	//82557, 82558, 82559, 82550, 82551 (and QEMU's i82557a-c, i82558a/b,
			//i82559a-c, i82550, i82551, i82801)
E100Add(0x1209);	//82559ER (QEMU's i82559er)
E100Add(0x1030);	//82559 on boards (InBusiness)
E100Add(0x2449);	//82562EM (ICH2)
E100Add(0x1039);	//82562 (ICH4)
E100Add(0x103A);
E100Add(0x1050);	//82562EZ (ICH5)
E100Add(0x1059);	//82551QM
E100Add(0x1064);	//82562 (ICH6)
E100Add(0x1092);	//82562 (ICH7)
E100Add(0x27DC);

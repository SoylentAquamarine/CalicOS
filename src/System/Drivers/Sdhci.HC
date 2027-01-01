#help_index "Devices;Disk"
//Sdhci.HC - SD card readers that follow the SD Host Controller standard (PCI class 08 05):
//most PCI and built-in laptop readers, and QEMU's "sdhci-pci". The card goes to Scsi.HC.
//
//HOW IT WORKS: one card in slot 0. The card is woken up the standard way (CMD0, CMD8, ACMD41,
//CMD2, CMD3), its size read from its CSD, and it is selected. Blocks are moved by the
//processor through the controller's 4-byte data port, no DMA: slow, but the controller never
//touches our memory. Scsi.HC's SCSI commands are answered here, as in VirtioBlk.HC. From the
//SD Host Controller Simplified Specification 3.00 and the SD Physical Layer Specification.
//
//SAFETY: no DMA and no interrupts; lengths are checked against the card's size.

#define SDH_BLKSIZE	0x04
#define SDH_BLKCNT	0x06
#define SDH_ARG		0x08
#define SDH_MODE	0x0C
#define SDH_CMD		0x0E
#define SDH_RESP	0x10
#define SDH_DATA	0x20
#define SDH_STATE	0x24
#define SDH_POWER	0x29
#define SDH_CLOCK	0x2C
#define SDH_TIMEOUT	0x2E
#define SDH_RESET	0x2F
#define SDH_INT		0x30	//Normal status (low half), error status (high half)
#define SDH_INT_EN	0x34
#define SDH_SIG_EN	0x38
#define SDH_CAPS	0x40
#define SDH_VER		0xFE

//Response kinds, with their check bits, for the command register
#define SDH_R0		0x00	//None
#define SDH_R2		0x09	//136 bits, CRC
#define SDH_R3		0x02	//48 bits, no checks
#define SDH_R1		0x1A	//48 bits, CRC and index
#define SDH_R1B		0x1B	//48 bits with busy

U8 *sdh_reg=NULL;
I64 sdh_rca,sdh_blks=0,sdh_base_mhz,sdh_ver;
Bool sdh_hc;			//High capacity: addressed in blocks, not bytes
U8 *sdh_bounce=NULL;

U32 SdhRd(I64 r) {return *(sdh_reg+r)(U32 *);}
U0 SdhWr(I64 r,I64 v) {*(sdh_reg+r)(U32 *)=v;}
U16 SdhRd16(I64 r) {return *(sdh_reg+r)(U16 *);}
U0 SdhWr16(I64 r,I64 v) {*(sdh_reg+r)(U16 *)=v;}
U0 SdhWr8(I64 r,I64 v) {*(sdh_reg+r)(U8 *)=v;}

Bool SdhWait(I64 bits,I64 ms)
{//Wait for status bits; FALSE on an error or after ms. Clears what it waited for.
  I64 i,st;
  for (i=0;i<ms*10;i++) {
    st=SdhRd(SDH_INT);
    if (st&0x8000) {			//Error
      SdhWr(SDH_INT,st);
      return FALSE;
    }
    if (st&bits) {
      SdhWr(SDH_INT,st&bits);
      return TRUE;
    }
    Busy(100);
  }
  return FALSE;
}

Bool SdhSend(I64 idx,I64 arg,I64 resp,I64 data=0)
{//One command; data: 0x20 if a block transfer follows.
  I64 i;
  for (i=0;i<10000 && SdhRd(SDH_STATE)&3;i++)	//Command and data lines free
    Busy(100);
  SdhWr(SDH_INT,0xFFFFFFFF);
  SdhWr(SDH_ARG,arg);
  SdhWr16(SDH_CMD,idx<<8|data|resp);
  if (!SdhWait(1,1000))
    return FALSE;
  if (resp==SDH_R1B)
    SdhWait(2,1000);			//Busy over
  return TRUE;
}

U0 SdhClock(I64 khz)
{//Set the card clock: base clock / (2 x divider).
  I64 div=0,c;
  SdhWr16(SDH_CLOCK,0);
  if (sdh_base_mhz*1000>khz) {
    div=(sdh_base_mhz*1000+2*khz-1)/(2*khz);
    if (sdh_ver<2) {			//Older controllers: powers of 2 only
      c=1;
      while (c<div) c<<=1;
      div=c;
    }
    if (div>0xFF && sdh_ver<2) div=0x80;
    if (div>0x3FF) div=0x3FF;
  }
  c=(div&0xFF)<<8|(div>>8&3)<<6|1;	//Internal clock on
  SdhWr16(SDH_CLOCK,c);
  for (div=0;div<1000 && !(SdhRd16(SDH_CLOCK)&2);div++)	//Stable
    Busy(100);
  SdhWr16(SDH_CLOCK,c|4);		//Card clock on
  Busy(1000);
}

Bool SdhXfer(I64 blk,I64 n,Bool wr)
{//Move n blocks between the card and sdh_bounce.
  I64 i,j;
  U32 *p=sdh_bounce;
  SdhWr16(SDH_BLKSIZE,BLK_SIZE);
  SdhWr16(SDH_BLKCNT,n);
  if (wr)				//Block count on; several blocks: stop by itself (CMD12)
    SdhWr16(SDH_MODE,2|4*ToBool(n>1)|0x20*ToBool(n>1));
  else
    SdhWr16(SDH_MODE,2|4*ToBool(n>1)|0x20*ToBool(n>1)|0x10);	//...from the card
  if (!sdh_hc)
    blk*=BLK_SIZE;
  if (wr) {
    if (n>1) i=25; else i=24;
  } else {
    if (n>1) i=18; else i=17;
  }
  if (!SdhSend(i,blk,SDH_R1,0x20))
    return FALSE;
  for (i=0;i<n;i++) {
    if (wr) {
      if (!SdhWait(0x10,1000)) return FALSE;	//Room to write
      for (j=0;j<BLK_SIZE/4;j++)
	SdhWr(SDH_DATA,*p++);
    } else {
      if (!SdhWait(0x20,1000)) return FALSE;	//Data to read
      for (j=0;j<BLK_SIZE/4;j++)
	*p++=SdhRd(SDH_DATA);
    }
  }
  return SdhWait(2,2000);		//Transfer complete
}

Bool SdhciCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{//The SCSI commands Scsi.HC sends, answered for the SD card.
  I64 blk,n;
  no_warn d,cdb_len;
  switch (cdb[0]) {
    case 0x35:				//SYNCHRONIZE CACHE: SdhXfer waits until the card has stored it
    case 0x00:				//TEST UNIT READY
      return TRUE;
    case 0x12:				//INQUIRY: a disk (type 0)
      if (len<36)
	return FALSE;
      MemSet(buf,0,36);
      buf[2]=5;
      buf[4]=31;
      MemCpy(buf+8,"SD      SD card         ",24);
      return TRUE;
    case 0x25:				//READ CAPACITY(10)
      if (len<8)
	return FALSE;
      blk=sdh_blks-1;
      buf[0]=blk>>24; buf[1]=blk>>16; buf[2]=blk>>8; buf[3]=blk;
      buf[4]=0; buf[5]=0; buf[6]=BLK_SIZE>>8; buf[7]=BLK_SIZE&0xFF;
      return TRUE;
    case 0x28:				//READ(10)
    case 0x2A:				//WRITE(10)
      blk=cdb[2]<<24|cdb[3]<<16|cdb[4]<<8|cdb[5];
      n=cdb[7]<<8|cdb[8];
      if (!n || n*BLK_SIZE!=len || len>SCSI_CHUNK*BLK_SIZE || blk+n>sdh_blks)
	return FALSE;
      if (wr)
	MemCpy(sdh_bounce,buf,len);
      if (!SdhXfer(blk,n,wr))
	return FALSE;
      if (!wr)
	MemCpy(buf,sdh_bounce,len);
      return TRUE;
  }
  return FALSE;
}

Bool SdhCardInit()
{//Wake the card up, learn its size, select it.
  I64 i,ocr,lo,hi,c_size,mult,bl;
  SdhSend(0,0,SDH_R0);			//GO_IDLE
  Busy(2000);
  SdhSend(8,0x1AA,SDH_R1);		//SEND_IF_COND: fails on old cards, that's fine
  for (i=0;i<100;i++) {			//ACMD41 until the card is ready, up to 1 s
    if (!SdhSend(55,0,SDH_R1)) return FALSE;
    if (!SdhSend(41,0x40FF8000,SDH_R3)) return FALSE;
    ocr=SdhRd(SDH_RESP);
    if (ocr&0x80000000)
      break;
    Sleep(10);
  }
  if (!(ocr&0x80000000))
    return FALSE;
  sdh_hc=ToBool(ocr&0x40000000);
  if (!SdhSend(2,0,SDH_R2)) return FALSE;	//ALL_SEND_CID
  if (!SdhSend(3,0,SDH_R1)) return FALSE;	//SEND_RELATIVE_ADDR
  sdh_rca=SdhRd(SDH_RESP)>>16;
  if (!SdhSend(9,sdh_rca<<16,SDH_R2)) return FALSE;	//SEND_CSD
  lo=SdhRd(SDH_RESP)|SdhRd(SDH_RESP+4)<<32;	//CSD bits 8-71, as bits 0-63
  hi=SdhRd(SDH_RESP+8)|SdhRd(SDH_RESP+12)<<32;	//CSD bits 72-127, as bits 0-55
  if (hi>>54&3) {				//CSD_STRUCTURE (bits 126-127) 1: version 2. C_SIZE, CSD bits 48-69
    c_size=lo>>40&0x3FFFFF;
    sdh_blks=(c_size+1)*1024;
  } else {					//Version 1
    c_size=(lo>>54|hi<<10)&0xFFF;		//CSD bits 62-73
    mult=lo>>39&7;				//CSD bits 47-49
    bl=hi>>8&0xF;				//CSD bits 80-83
    sdh_blks=((c_size+1)<<(mult+2+bl))/BLK_SIZE;
  }
  if (!SdhSend(7,sdh_rca<<16,SDH_R1B)) return FALSE;	//SELECT
  if (!sdh_hc)
    SdhSend(16,BLK_SIZE,SDH_R1);		//SET_BLOCKLEN
  SdhClock(25000);			//Normal speed
  return sdh_blks>0;
}

U0 SdhciInit(CHwDev *hw)
{
  I64 a=hw->bar[0],i;
  if (a&1 || !(a&~0xF)) {
    ScsiNote("SD reader: no memory range");
    return;
  }
  a&=~0xF;
  if ((hw->bar[0]&6)==4)
    a|=hw->bar[1]<<32;
  if (!(sdh_reg=MmioMap(a,0x100)))
    return;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|2);
  sdh_ver=SdhRd16(SDH_VER)&0xFF;
  SdhWr8(SDH_RESET,1);			//Reset everything
  for (i=0;i<1000 && *(sdh_reg+SDH_RESET)(U8 *)&1;i++)
    Busy(100);
  if (sdh_ver>=2)
    sdh_base_mhz=SdhRd(SDH_CAPS)>>8&0xFF;
  else
    sdh_base_mhz=SdhRd(SDH_CAPS)>>8&0x3F;
  if (!sdh_base_mhz)
    sdh_base_mhz=50;
  SdhWr(SDH_INT_EN,0xFFFFFFFF);		//See every status...
  SdhWr(SDH_SIG_EN,0);			//...but no interrupts
  SdhWr8(SDH_TIMEOUT,0x0E);
  if (!(SdhRd(SDH_STATE)&0x10000)) {
    ScsiNote("SD reader: no card");
    StrCpy(hw->note,"SD reader, empty");
    return;
  }
  SdhWr8(SDH_POWER,0x0F);		//3.3 V on
  Sleep(10);
  SdhClock(400);			//Slow, to wake the card up
  if (!sdh_bounce)
    sdh_bounce=MAlloc(SCSI_CHUNK*BLK_SIZE);
  if (!SdhCardInit()) {
    ScsiNote("SD reader: the card didn't answer");
    StrCpy(hw->note,"SD reader, card not working");
    return;
  }
  StrPrint(hw->note,"SD reader, card of %d MB",sdh_blks/2048);
  ScsiDiskAdd(&SdhciCmd,0,0,0,"SD card");
}

U0 SdhciFind()
{//The first SD reader, PCI class 08 05. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI &&
	  PCIReadU8(hw->bus,hw->dev,hw->fun,0x0B)==8 &&
	  PCIReadU8(hw->bus,hw->dev,hw->fun,0x0A)==5) {
      SdhciInit(hw);
      return;
    }
    hw=hw->next;
  }
}

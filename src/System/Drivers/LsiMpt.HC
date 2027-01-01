#help_index "Devices;Disk"
//LsiMpt.HC - LSI Logic Fusion-MPT SCSI host adapters: 53C1030 (parallel SCSI, 1000:0030) and
//SAS1068 (1000:0054), both in VirtualBox ("LsiLogic", "LsiLogicSas") and VMware. Their disks
//go to Scsi.HC.
//
//HOW IT WORKS: setup messages go through the "doorbell" register, one 32-bit word at a time,
//with the answer coming back 16 bits at a time (the handshake). Once the adapter is
//operational, a SCSI command is a message frame in our memory: we write its address to the
//request FIFO, and the adapter writes either the frame's context (all went well) or the
//address of a reply frame (something to report) to the reply FIFO. Names are from the
//LSI "Fusion-MPT Message Passing Interface" headers (mpi.h, mpi_ioc.h, mpi_init.h).
//
//SAFETY: the adapter writes only into the reply frames, the sense buffer and the bounce
//buffer set up here. Data is copied between the bounce buffer and the caller's buffer.

#define MPT_DOORBELL	0x00
#define MPT_HIS		0x30	//Host interrupt status: bit 0 doorbell, bit 31 adapter busy with it
#define MPT_HIM		0x34
#define MPT_REQ_FIFO	0x40
#define MPT_REPLY_FIFO	0x44

#define MPT_REPLIES	8
#define MPT_FRAME	128
#define MPT_BOUNCE	(SCSI_CHUNK*BLK_SIZE)

I64 mpt_io;
U8 *mpt_req=NULL,*mpt_reply=NULL,*mpt_sense=NULL,*mpt_bounce=NULL;
U32 mpt_ctx=1;
U8 *mpt_name="LSI";

U32 MptRd(I64 r) {return InU32(mpt_io+r);}
U0 MptWr(I64 r,I64 v) {OutU32(mpt_io+r,v);}

Bool MptWaitHis(I64 mask,I64 want)
{//Wait up to about a second for (HIS&mask)==want.
  I64 n;
  for (n=0;n<100000;n++) {
    if ((MptRd(MPT_HIS)&mask)==want)
      return TRUE;
    Busy(10);
  }
  return FALSE;
}

Bool MptHandshake(U32 *msg,I64 dwords,U16 *reply,I64 max_words)
{//Send one message through the doorbell and collect the answer. FALSE if the adapter stops.
  I64 i,n;
  MptWr(MPT_HIS,0);
  MptWr(MPT_DOORBELL,(0x42<<24)|(dwords<<16));	//MPI_FUNCTION_HANDSHAKE
  if (!MptWaitHis(1,1))
    return FALSE;
  MptWr(MPT_HIS,0);
  if (!MptWaitHis(0x80000000,0))
    return FALSE;
  for (i=0;i<dwords;i++) {
    MptWr(MPT_DOORBELL,msg[i]);
    if (!MptWaitHis(0x80000000,0))
      return FALSE;
  }
  n=2;					//Answer: 16 bits at a time; its length is in word 1
  for (i=0;i<n;i++) {
    if (!MptWaitHis(1,1))
      return FALSE;
    if (i<max_words)
      reply[i]=MptRd(MPT_DOORBELL)&0xFFFF;
    MptWr(MPT_HIS,0);
    if (i==1)
      n=2*((reply[1]&0xFF)<<0);		//MsgLength in 32-bit words, low byte of word 1
    if (i==1 && !n)
      n=2;
  }
  if (MptWaitHis(1,1))			//The adapter's last doorbell: done
    MptWr(MPT_HIS,0);
  return TRUE;
}

I64 MptState() {return MptRd(MPT_DOORBELL)>>28;}	//0 reset, 1 ready, 2 operational, 4 fault

Bool MptReady()
{//Get the adapter to the ready state: a message unit reset if a BIOS left it running.
  I64 i;
  if (MptState()!=1) {
    MptWr(MPT_DOORBELL,0x40<<24);	//MPI_FUNCTION_IOC_MESSAGE_UNIT_RESET
    for (i=0;i<1000 && MptState()!=1;i++)
      Sleep(1);
  }
  return MptState()==1;
}

Bool MptCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{//One SCSI command through the request FIFO.
  U8 *f=mpt_req,*r;
  I64 n,v,fl;
  if (len>MPT_BOUNCE || cdb_len>16)
    return FALSE;
  MemSet(f,0,MPT_FRAME);
  f[0]=d->target;
  f[1]=0;				//Bus
  f[3]=0x00;				//MPI_FUNCTION_SCSI_IO_REQUEST
  f[4]=cdb_len;
  f[5]=32;				//Sense buffer length
  mpt_ctx=(mpt_ctx+1)&0x3FFFFFFF;
  if (!mpt_ctx)
    mpt_ctx=1;
  *(f+8)(U32 *)=mpt_ctx;
  f[13]=d->lun;				//LUN, single level
  v=0;
  if (len) {
    v=0x02000000;			//Read
    if (wr)
      v=0x01000000;			//Write
  }
  *(f+0x14)(U32 *)=v;			//Control: direction, simple queue tag
  MemCpy(f+0x18,cdb,cdb_len);
  *(f+0x28)(U32 *)=len;
  *(f+0x2C)(U32 *)=mpt_sense;
  d->sense=mpt_sense;
  fl=0xD1;				//Simple element, last, end of buffer, end of list
  if (wr)
    fl|=0x04;				//Host to adapter
  *(f+0x30)(U32 *)=(fl<<24)|len;
  *(f+0x34)(U32 *)=mpt_bounce;
  if (wr && len)
    MemCpy(mpt_bounce,buf,len);
  MptWr(MPT_REQ_FIFO,f);
  for (n=0;n<2000000;n++) {
    v=MptRd(MPT_REPLY_FIFO);
    if (v!=0xFFFFFFFF)
      break;
    Busy(1);
  }
  if (v==0xFFFFFFFF)
    return FALSE;			//No answer in about 2 s
  if (v&0x80000000) {			//Address reply: look at the status
    r=(v<<1)&0xFFFFFFFF;
    n=(*(r+0x0E)(U16 *))&0x7FFF;		//IOCStatus
    fl=r[0x0C];				//SCSI status
    MptWr(MPT_REPLY_FIFO,r);		//Give the reply frame back
    if ((n && n!=0x0045) || fl)		//0x45: data underrun, fine for INQUIRY
      return FALSE;
  } else if (v!=mpt_ctx)
    return FALSE;
  if (!wr && len)
    MemCpy(buf,mpt_bounce,len);
  return TRUE;
}

U0 MptInit(CHwDev *hw)
{
  U32 msg[16];
  U16 rep[64];
  U8 *m=msg;
  I64 i;
  mpt_io=hw->bar[0]&0xFFFC;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|5);
  if (!MptReady()) {
    ScsiNote("%s: not ready (state %d)",mpt_name,MptState());
    return;
  }
  MptWr(MPT_HIM,0xFFFFFFFF);		//No interrupts: we poll
  if (!mpt_req) {			//Memory below 2 GB, which the adapter can reach
    mpt_req=CAllocAligned(MPT_FRAME,16,adam_task->code_heap);
    mpt_reply=CAllocAligned(MPT_REPLIES*MPT_FRAME,16,adam_task->code_heap);
    mpt_sense=CAllocAligned(64,16,adam_task->code_heap);
    mpt_bounce=CAllocAligned(MPT_BOUNCE,16,adam_task->code_heap);
  }
  MemSet(msg,0,sizeof(msg));		//IOC_INIT
  m[0]=4;				//Who: host driver
  m[3]=0x02;				//MPI_FUNCTION_IOC_INIT
  m[5]=16;				//Max devices
  m[6]=1;				//Max buses
  *(m+0x0C)(U16 *)=MPT_FRAME;		//Reply frame size
  *(m+0x28)(U16 *)=0x0105;		//MPI version 1.5
  if (!MptHandshake(msg,11,rep,64) || (rep[7]&0x7FFF)) {	//IOCStatus in the reply
    ScsiNote("%s: IOC_INIT failed (status %X)",mpt_name,rep[7]);
    return;
  }
  for (i=0;i<1000 && MptState()!=2;i++)
    Sleep(1);
  if (MptState()!=2) {
    ScsiNote("%s: not operational (state %d)",mpt_name,MptState());
    return;
  }
  for (i=0;i<MPT_REPLIES;i++)		//Free reply frames for the adapter
    MptWr(MPT_REPLY_FIFO,mpt_reply+i*MPT_FRAME);
  MemSet(msg,0,sizeof(msg));		//PORT_ENABLE, port 0
  m[3]=0x06;
  MptHandshake(msg,3,rep,64);
  for (i=0;i<8;i++)
    ScsiDiskAdd(&MptCmd,0,i,0,mpt_name);
}

U0 LsiMptFind()
{//The first LSI Fusion-MPT adapter, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->vendor==0x1000 &&
	  (hw->dev_id==0x0030 || hw->dev_id==0x0054)) {
      if (!(hw->bar[0]&1)) {
	ScsiNote("LSI: no I/O range");
	return;
      }
      mpt_name="LSI SPI";
      if (hw->dev_id==0x0054)
	mpt_name="LSI SAS";
      StrCpy(hw->note,"SCSI adapter");
      MptInit(hw);
      return;
    }
    hw=hw->next;
  }
}

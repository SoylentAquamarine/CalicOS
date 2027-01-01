#help_index "Devices;Disk"
//MegaRaid.HC - LSI MegaRAID SAS controllers with the "MFI" firmware interface: SAS 1078
//(1000:0060, QEMU's "megasas") and SAS 2108 (1000:0078, QEMU's "megasas-gen2"). Its disks
//go to Scsi.HC.
//
//HOW IT WORKS: each command is a 64-byte "frame" in our memory. Writing the frame's address to
//the inbound queue port hands it to the firmware; the firmware writes its status into the
//frame when done, which we poll for (frames say "don't post a reply"). The controller is
//reached through its I/O ports, which mirror its memory registers. Disks are its logical
//drives, sent SCSI commands. From LSI's MFI interface (Linux's megaraid_sas.h, FreeBSD's
//mfireg.h) and QEMU's megasas.c.
//
//SAFETY: the controller writes only into the frames, the sense buffer, the reply queue and the
//bounce buffer set up here; data is copied between the bounce buffer and the caller's buffer,
//checked against the length.

#define MFI_IQP		0x40	//Inbound queue port
#define MFI_OMSK	0x34	//Outbound interrupt mask
#define MFI_OMSG0	0xB0	//Firmware state

#define MFI_CMD_INIT	0x00
#define MFI_CMD_LD_SCSI	0x03

#define MFI_NO_REPLY	0x0001	//Frame flags
#define MFI_DIR_WRITE	0x0008
#define MFI_DIR_READ	0x0010

#define MRS_BOUNCE	(SCSI_CHUNK*BLK_SIZE)

I64 mrs_io=0,mrs_ctx=0;
U8 *mrs_frame=NULL,*mrs_sense,*mrs_qinfo,*mrs_reply,*mrs_bounce;

Bool MrsPost(I64 timeout_ms)
{//Hand the frame to the firmware and wait for its status. TRUE if it is 0, OK.
  I64 i;
  *(mrs_frame+2)(U8 *)=0xFF;		//Status: not done
  *(mrs_frame+8)(I64 *)=++mrs_ctx;	//Context: a different number each time
  OutU32(mrs_io+MFI_IQP,mrs_frame);	//Address, no extra frames
  for (i=0;i<timeout_ms*10 && *(mrs_frame+2)(U8 *)==0xFF;i++)
    Busy(100);
  return !*(mrs_frame+2)(U8 *);
}

Bool MrsCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{
  U8 *f=mrs_frame;
  if (len>MRS_BOUNCE || cdb_len>16)
    return FALSE;
  MemSet(f,0,64);
  f[0]=MFI_CMD_LD_SCSI;
  f[1]=96;				//Sense buffer size
  f[4]=d->target;
  f[5]=d->lun;
  f[6]=cdb_len;
  *(f+24)(U32 *)=mrs_sense;
  d->sense=mrs_sense;
  MemCpy(f+32,cdb,cdb_len);
  if (len) {
    f[7]=1;				//One piece of memory
    *(f+20)(U32 *)=len;
    *(f+48)(U32 *)=mrs_bounce;		//32-bit list: address, length
    *(f+52)(U32 *)=len;
    if (wr) {
      MemCpy(mrs_bounce,buf,len);
      *(f+16)(U16 *)=MFI_NO_REPLY|MFI_DIR_WRITE;
    } else
      *(f+16)(U16 *)=MFI_NO_REPLY|MFI_DIR_READ;
  } else
    *(f+16)(U16 *)=MFI_NO_REPLY;
  if (!MrsPost(10000))
    return FALSE;
  if (!wr && len)
    MemCpy(buf,mrs_bounce,len);
  return TRUE;
}

U0 MegaRaidInit(CHwDev *hw)
{
  I64 i,st;
  U8 *f;
  if (!hw->io) {
    ScsiNote("MegaRAID: no I/O ports");
    return;
  }
  mrs_io=hw->io;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|5);
  for (i=0;i<100;i++) {			//Wait for the firmware to be ready
    st=InU32(mrs_io+MFI_OMSG0)&0xF0000000;
    if (st==0xB0000000)
      break;
    Sleep(50);
  }
  if (st!=0xB0000000) {
    ScsiNote("MegaRAID: firmware not ready, state %08X",InU32(mrs_io+MFI_OMSG0));
    return;
  }
  OutU32(mrs_io+MFI_OMSK,0xFFFFFFFF);	//No interrupts: we poll
  if (!mrs_frame) {			//Below 2 GB: the controller can reach it
    mrs_frame=CAllocAligned(64,64,adam_task->code_heap);
    mrs_sense=CAllocAligned(128,64,adam_task->code_heap);
    mrs_qinfo=CAllocAligned(64,64,adam_task->code_heap);
    mrs_reply=CAllocAligned(4096,64,adam_task->code_heap);
    mrs_bounce=CAllocAligned(MRS_BOUNCE,64,adam_task->code_heap);
  }
  //INIT: tell the firmware where its reply queue is. Unused, since no frame asks for a
  //reply, but the firmware expects one.
  MemSet(mrs_qinfo,0,64);
  MemSet(mrs_reply,0,4096);
  *(mrs_qinfo+4)(U32 *)=64;		//Reply queue entries
  *(mrs_qinfo+8)(U32 *)=mrs_reply+16;	//The queue
  *(mrs_qinfo+16)(U32 *)=mrs_reply;	//Producer index
  *(mrs_qinfo+24)(U32 *)=mrs_reply+8;	//Consumer index
  f=mrs_frame;
  MemSet(f,0,64);
  f[0]=MFI_CMD_INIT;
  *(f+16)(U16 *)=MFI_NO_REPLY;
  *(f+20)(U32 *)=32;
  *(f+24)(U32 *)=mrs_qinfo;
  if (!MrsPost(5000)) {
    ScsiNote("MegaRAID: firmware refused INIT, status %02X",f[2]);
    return;
  }
  StrCpy(hw->note,"RAID controller");
  for (i=0;i<8;i++)
    ScsiDiskAdd(&MrsCmd,0,i,0,"MegaRAID");
}

U0 MegaRaidFind()
{//The first MegaRAID controller, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->vendor==0x1000 &&
	  (hw->dev_id==0x0060 || hw->dev_id==0x0078 || hw->dev_id==0x0079)) {
      MegaRaidInit(hw);
      return;
    }
    hw=hw->next;
  }
}

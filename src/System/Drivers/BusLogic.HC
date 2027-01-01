#help_index "Devices;Disk"
//BusLogic.HC - BusLogic MultiMaster SCSI host adapters (BT-958, 104B:1040), as in VirtualBox
//("BusLogic"). Its disks go to Scsi.HC.
//
//HOW IT WORKS: commands to the adapter itself go byte by byte through its command port, with
//answers through the data port. A SCSI command is a "CCB" in our memory. We put the CCB's
//address in an outgoing mailbox, tell the adapter to look, and wait until it fills in the
//incoming mailbox. Port and structure layout from the Linux BusLogic driver (BusLogic.h).
//
//SAFETY: the adapter writes only into the mailboxes, the CCB, the sense buffer and the bounce
//buffer set up here. Data is copied between the bounce buffer and the caller's buffer.

#define BL_CTRL		0	//Write: bit 7 hard reset, bit 5 interrupt reset
#define BL_STATUS	0	//Read: bit 7 diagnosing, bit 4 ready, bit 3 command port busy,
				//bit 2 data waiting, bit 0 invalid command
#define BL_CMD		1	//Write: command and its bytes. Read: answer bytes
#define BL_INTR		2	//Read: bit 2 command complete
#define BL_BOUNCE	(SCSI_CHUNK*BLK_SIZE)

I64 bl_io;
U8 *bl_mbox=NULL,*bl_ccb=NULL,*bl_sense=NULL,*bl_bounce=NULL;

Bool BlWait(I64 port,I64 mask,I64 want)
{//Wait up to about a second for (port&mask)==want.
  I64 n;
  for (n=0;n<100000;n++) {
    if ((InU8(bl_io+port)&mask)==want)
      return TRUE;
    Busy(10);
  }
  return FALSE;
}

Bool BlCommand(U8 *out,I64 n_out,U8 *in,I64 n_in)
{//One adapter command: bytes out, answer bytes in, then wait for "complete".
  I64 i;
  for (i=0;i<n_out;i++) {
    if (!BlWait(BL_STATUS,0x08,0))
      return FALSE;
    OutU8(bl_io+BL_CMD,out[i]);
  }
  for (i=0;i<n_in;i++) {
    if (!BlWait(BL_STATUS,0x04,0x04))
      return FALSE;
    in[i]=InU8(bl_io+BL_CMD);
  }
  if (!BlWait(BL_INTR,0x04,0x04))
    return FALSE;
  i=InU8(bl_io+BL_STATUS)&1;		//Invalid command?
  OutU8(bl_io+BL_CTRL,0x20);		//Interrupt reset
  return !i;
}

Bool BlCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{//One SCSI command through the mailboxes.
  U8 *c=bl_ccb,go=0x02;
  I64 n,st,ha,dev;
  if (len>BL_BOUNCE || cdb_len>12)
    return FALSE;
  MemSet(c,0,40);
  c[0]=0x00;				//Initiator CCB, one data buffer
  c[1]=0x18;				//No data
  if (len) {
    c[1]=0x08;				//Data in
    if (wr)
      c[1]=0x10;			//Data out
  }
  c[2]=cdb_len;
  c[3]=14;				//Sense bytes
  *(c+4)(U32 *)=len;
  *(c+8)(U32 *)=bl_bounce;
  c[16]=d->target;
  c[17]=d->lun&7;
  MemCpy(c+18,cdb,cdb_len);
  *(c+36)(U32 *)=bl_sense;
  d->sense=bl_sense;
  if (wr && len)
    MemCpy(bl_bounce,buf,len);
  MemSet(bl_mbox+8,0,8);		//Incoming mailbox: free
  *(bl_mbox)(U32 *)=c;			//Outgoing mailbox: this CCB, action "start"
  bl_mbox[7]=1;
  if (!BlWait(BL_STATUS,0x08,0))	//"Start mailbox command": look at the mailboxes.
    return FALSE;			//It raises no "command complete": don't wait for one.
  OutU8(bl_io+BL_CMD,go);
  for (n=0;n<2000000 && !bl_mbox[15];n++)
    Busy(1);
  st=bl_mbox[15];			//Completion code: 1 fine, 4 finished with an error
  ha=bl_mbox[12];
  dev=bl_mbox[13];
  OutU8(bl_io+BL_CTRL,0x20);
  if (!st)
    return FALSE;			//No answer in about 2 s
  if (st!=1 && !(st==4 && (!ha || (ha==0x12 && !wr)) && !dev))
    return FALSE;			//0x12: data underrun, fine for reads such as INQUIRY
  if (!wr && len)
    MemCpy(buf,bl_bounce,len);
  return TRUE;
}

U0 BusLogicInit(CHwDev *hw)
{
  U8 cmd[8];
  I64 i;
  bl_io=hw->bar[0]&0xFFFC;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|5);
  OutU8(bl_io+BL_CTRL,0x80);		//Hard reset
  Sleep(10);
  if (!BlWait(BL_STATUS,0x90,0x10)) {	//Diagnosis over, ready
    ScsiNote("BusLogic: not ready (status %X)",InU8(bl_io+BL_STATUS));
    return;
  }
  if (!bl_mbox) {			//Memory below 2 GB, which the adapter can reach
    bl_mbox=CAllocAligned(16,16,adam_task->code_heap);
    bl_ccb=CAllocAligned(64,16,adam_task->code_heap);
    bl_sense=CAllocAligned(32,16,adam_task->code_heap);
    bl_bounce=CAllocAligned(BL_BOUNCE,16,adam_task->code_heap);
  }
  MemSet(bl_mbox,0,16);
  cmd[0]=0x81;				//Initialize extended mailbox: 1 out, 1 in
  cmd[1]=1;
  *(cmd+2)(U32 *)=bl_mbox;
  if (!BlCommand(cmd,6,NULL,0)) {
    ScsiNote("BusLogic: mailbox setup refused");
    return;
  }
  for (i=0;i<7;i++)			//Target 7 is the adapter itself
    ScsiDiskAdd(&BlCmd,0,i,0,"BusLogic");
}

U0 BusLogicFind()
{//The first BusLogic adapter, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->vendor==0x104B && hw->dev_id==0x1040) {
      if (hw->bar[0]&1) {
	StrCpy(hw->note,"SCSI adapter");
	BusLogicInit(hw);
      } else
	ScsiNote("BusLogic: no I/O range");
      return;
    }
    hw=hw->next;
  }
}

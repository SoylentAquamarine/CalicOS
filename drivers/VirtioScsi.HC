#help_index "Devices;Disk"
//VirtioScsi.HC - the virtio SCSI host adapter of VirtualBox and QEMU, virtio 1.0 ("modern")
//over PCI memory, 1AF4:1048. Its disks go to Scsi.HC.
//
//HOW IT WORKS: the adapter's registers are in PCI memory ranges that "vendor capabilities" in
//its PCI config space point to: common setup, the doorbell ("notify"), and its own settings.
//Each SCSI command is a chain of three or four buffers in the request virtqueue: the request
//header with the command (CDB), the data going out if any, the response with the SCSI status,
//and the data coming in if any. We add one chain, ring the doorbell, and wait until the
//adapter puts it in the used ring. From the OASIS "Virtual I/O Device (VIRTIO) Version 1.x".
//
//SAFETY: the adapter writes only into the response and the bounce buffer, both set up here;
//data is copied between the bounce buffer and the caller's buffer, checked against the length.

#define VS_QN		16	//Entries in our request queue
#define VS_BOUNCE	(SCSI_CHUNK*BLK_SIZE)

class CVsDesc
{
  I64	addr;
  U32	len;
  U16	flags,next;	//flags: 1 more follows, 2 the device writes this buffer
};

U8 *vs_common=NULL,*vs_notify=NULL,*vs_devcfg=NULL;
I64 vs_notify_mul,vs_cdb_size,vs_sense_size,vs_last_used,vs_timeouts=0;
CVsDesc *vs_desc=NULL;
U16 *vs_avail=NULL,*vs_used=NULL;
U8 *vs_req=NULL,*vs_resp=NULL,*vs_bounce=NULL;

U8 *VsBar(CHwDev *hw,I64 bar,I64 off)
{//Address of a register in a memory BAR; 64-bit BARs take their top half from the next one.
  I64 a=hw->bar[bar]&~0xF;
  if (hw->bar[bar]&1)
    return NULL;			//An I/O range: not for modern virtio
  if ((hw->bar[bar]&6)==4 && bar<5)
    a|=hw->bar[bar+1]<<32;
  if (a>=0x100000000)
    return NULL;			//Above 4 GB: not mapped here
  return dev.uncached_alias+a+off;
}

Bool VsCaps(CHwDev *hw)
{//Walk the PCI capability list for the virtio register ranges.
  I64 p,n=0,type,bar,off;
  if (!(PCIReadU16(hw->bus,hw->dev,hw->fun,6)&0x10))
    return FALSE;			//No capability list
  p=PCIReadU8(hw->bus,hw->dev,hw->fun,0x34)&0xFC;
  while (p && n++<48) {
    if (PCIReadU8(hw->bus,hw->dev,hw->fun,p)==9) {	//Vendor: virtio
      type=PCIReadU8(hw->bus,hw->dev,hw->fun,p+3);
      bar=PCIReadU8(hw->bus,hw->dev,hw->fun,p+4);
      off=PCIReadU32(hw->bus,hw->dev,hw->fun,p+8);
      if (bar<6)
	switch (type) {
	  case 1: vs_common=VsBar(hw,bar,off); break;
	  case 2:
	    vs_notify=VsBar(hw,bar,off);
	    vs_notify_mul=PCIReadU32(hw->bus,hw->dev,hw->fun,p+16);
	    break;
	  case 4: vs_devcfg=VsBar(hw,bar,off); break;
	}
    }
    p=PCIReadU8(hw->bus,hw->dev,hw->fun,p+1)&0xFC;
  }
  return vs_common && vs_notify && vs_devcfg;
}

U0 VsStatus(I64 s) {*(vs_common+20)(U8 *)=s;}

Bool VirtioScsiCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{
  I64 n=0,i,id,rlen=4+4+2+1+1+vs_sense_size;
  U16 qn_off;
  if (len>VS_BOUNCE || cdb_len>vs_cdb_size)
    return FALSE;
  MemSet(vs_req,0,64);			//Request header
  vs_req[0]=1;				//LUN address format
  vs_req[1]=d->target;
  vs_req[2]=0x40|((d->lun>>8)&0x3F);
  vs_req[3]=d->lun&0xFF;
  MemCpy(vs_req+19,cdb,cdb_len);	//After lun[8], id, task_attr, prio, crn
  MemSet(vs_resp,0xFF,rlen);
  vs_desc[0].addr=vs_req;
  vs_desc[0].len=19+vs_cdb_size;
  vs_desc[0].flags=1;
  vs_desc[0].next=1;
  i=1;
  if (wr && len) {
    MemCpy(vs_bounce,buf,len);
    vs_desc[1].addr=vs_bounce;
    vs_desc[1].len=len;
    vs_desc[1].flags=1;
    vs_desc[1].next=2;
    i=2;
  }
  vs_desc[i].addr=vs_resp;
  vs_desc[i].len=rlen;
  vs_desc[i].flags=2;
  if (!wr && len) {
    vs_desc[i].flags=3;
    vs_desc[i].next=i+1;
    vs_desc[i+1].addr=vs_bounce;
    vs_desc[i+1].len=len;
    vs_desc[i+1].flags=2;
  }
  vs_avail[2+(vs_avail[1]%VS_QN)]=0;	//The chain starts at descriptor 0
  vs_avail[1]=vs_avail[1]+1;
  *(vs_common+22)(U16 *)=2;		//Queue 2: the first request queue
  qn_off=*(vs_common+30)(U16 *);
  *(vs_notify+qn_off*vs_notify_mul)(U16 *)=2;
  while (vs_used[1]==vs_last_used && n++<200000)
    Busy(1);
  if (vs_used[1]==vs_last_used) {	//No answer in 0.2 s
    if (!vs_timeouts++)
      ScsiNote("virtio-scsi: no answer (status %X, queue on %d, avail %d)",
	    *(vs_common+20)(U8 *),*(vs_common+28)(U16 *),vs_avail[1]);
    return FALSE;
  }
  id=*(vs_used(U8 *)+4+8*(vs_last_used%VS_QN))(U32 *);
  vs_last_used=(vs_last_used+1)&0xFFFF;
  if (id)
    return FALSE;
  if (vs_resp[11] || vs_resp[10])	//response (VIRTIO_SCSI_S_OK is 0), SCSI status (GOOD)
    return FALSE;
  if (!wr && len)
    MemCpy(buf,vs_bounce,len);
  return TRUE;
}

Bool VirtioScsiProbe(CHwDev *hw)
{
  return VsCaps(hw);
}

U0 VirtioScsiInit(CHwDev *hw)
{//Start the adapter and look for disks on targets 0-7, LUN 0.
  I64 i,max_t;
  U8 *mem;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|6);
  VsStatus(0);				//Reset
  for (i=0;i<1000 && *(vs_common+20)(U8 *);i++)
    Sleep(1);
  VsStatus(1);
  VsStatus(3);
  *(vs_common+8)(U32 *)=0;		//Features 0-31: none
  *(vs_common+12)(U32 *)=0;
  *(vs_common+8)(U32 *)=1;		//Features 32-63: VERSION_1 only
  *(vs_common+12)(U32 *)=1;
  VsStatus(11);				//FEATURES_OK
  if (!(*(vs_common+20)(U8 *)&8)) {
    ScsiNote("virtio-scsi: features refused");
    return;
  }
  vs_cdb_size=*(vs_devcfg+24)(U32 *);
  vs_sense_size=*(vs_devcfg+20)(U32 *);
  max_t=*(vs_devcfg+30)(U16 *);
  if (vs_cdb_size<10 || vs_cdb_size>32 || vs_sense_size>96) {
    ScsiNote("virtio-scsi: cdb %d sense %d",vs_cdb_size,vs_sense_size);
    return;
  }
  *(vs_common+22)(U16 *)=2;		//Request queue 0 is queue 2
  if (*(vs_common+24)(U16 *)<VS_QN) {
    ScsiNote("virtio-scsi: queue too small");
    return;
  }
  *(vs_common+24)(U16 *)=VS_QN;
  if (!vs_desc) {			//Memory below 2 GB, which the adapter can reach
    mem=CAllocAligned(4096,4096,adam_task->code_heap);
    vs_desc=mem;
    vs_avail=mem+1024;
    vs_used=mem+2048;
    vs_req=CAllocAligned(64,16,adam_task->code_heap);
    vs_resp=CAllocAligned(128,16,adam_task->code_heap);
    vs_bounce=CAllocAligned(VS_BOUNCE,16,adam_task->code_heap);
  }
  vs_last_used=0;
  *(vs_common+32)(U32 *)=vs_desc;	//64-bit addresses as two 32-bit writes
  *(vs_common+36)(U32 *)=0;
  *(vs_common+40)(U32 *)=vs_avail;
  *(vs_common+44)(U32 *)=0;
  *(vs_common+48)(U32 *)=vs_used;
  *(vs_common+52)(U32 *)=0;
  *(vs_common+28)(U16 *)=1;		//Enable the queue
  VsStatus(15);				//DRIVER_OK
  if (max_t>7)
    max_t=7;
  for (i=0;i<=max_t;i++)
    ScsiDiskAdd(&VirtioScsiCmd,0,i,0,"virtio-scsi");
}

U0 VirtioScsiFind()
{//The first virtio SCSI adapter, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->vendor==0x1AF4 && hw->dev_id==0x1048) {
      if (VirtioScsiProbe(hw)) {
	StrCpy(hw->note,"SCSI adapter");
	VirtioScsiInit(hw);
      } else
	ScsiNote("virtio-scsi: registers not found");
      return;
    }
    hw=hw->next;
  }
}

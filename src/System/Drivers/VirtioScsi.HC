#help_index "Devices;Disk"
//VirtioScsi.HC - the virtio SCSI host adapter of VirtualBox and QEMU, virtio 1.0 ("modern")
//over PCI memory, 1AF4:1048 (or 1004, QEMU's transitional one). Its disks go to Scsi.HC.
//
//HOW IT WORKS: the register setup is in VirtioPci.HC.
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

CVio vs;
I64 vs_cdb_size,vs_sense_size,vs_last_used,vs_timeouts=0;
CVsDesc *vs_desc=NULL;
U16 *vs_avail=NULL,*vs_used=NULL;
U8 *vs_req=NULL,*vs_resp=NULL,*vs_bounce=NULL;

Bool VirtioScsiCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{
  I64 n=0,i,id,rlen=4+4+2+1+1+vs_sense_size;
  if (len>VS_BOUNCE || cdb_len>vs_cdb_size)
    return FALSE;
  MemSet(vs_req,0,64);			//Request header
  vs_req[0]=1;				//LUN address format
  vs_req[1]=d->target;
  vs_req[2]=0x40|((d->lun>>8)&0x3F);
  vs_req[3]=d->lun&0xFF;
  MemCpy(vs_req+19,cdb,cdb_len);	//After lun[8], id, task_attr, prio, crn
  MemSet(vs_resp,0xFF,rlen);
  d->sense=vs_resp+12;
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
  VioNotify(&vs,2);			//Queue 2: the first request queue
  while (vs_used[1]==vs_last_used && n++<200000)
    Busy(1);
  if (vs_used[1]==vs_last_used) {	//No answer in 0.2 s
    if (!vs_timeouts++)
      ScsiNote("virtio-scsi: no answer (status %X, queue on %d, avail %d)",
	    VioStatusGet(&vs),*(vs.common+28)(U16 *),vs_avail[1]);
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
  return VioCaps(hw,&vs);
}

U0 VirtioScsiInit(CHwDev *hw)
{//Start the adapter and look for disks on targets 0-7, LUN 0.
  I64 i,max_t;
  U8 *mem;
  if (!VioStart(hw,&vs)) {
    ScsiNote("virtio-scsi: features refused");
    return;
  }
  vs_cdb_size=*(vs.devcfg+24)(U32 *);
  vs_sense_size=*(vs.devcfg+20)(U32 *);
  max_t=*(vs.devcfg+30)(U16 *);
  if (vs_cdb_size<10 || vs_cdb_size>32 || vs_sense_size>96) {
    ScsiNote("virtio-scsi: cdb %d sense %d",vs_cdb_size,vs_sense_size);
    return;
  }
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
  if (!VioQueue(&vs,2,VS_QN,vs_desc,vs_avail,vs_used)) {	//Request queue 0 is queue 2
    ScsiNote("virtio-scsi: queue too small");
    return;
  }
  VioStatus(&vs,15);				//DRIVER_OK
  if (max_t>7)
    max_t=7;
  for (i=0;i<=max_t;i++)
    ScsiDiskAdd(&VirtioScsiCmd,0,i,0,"virtio-scsi");
}

U0 VirtioScsiFind()
{//The first virtio SCSI adapter, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (VioModern(hw,0x1004,0x1048)) {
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

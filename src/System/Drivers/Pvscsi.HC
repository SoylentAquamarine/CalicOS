#help_index "Devices;Disk"
//Pvscsi.HC - VMware's paravirtual SCSI adapter, PCI 15AD:07C0: VMware's fastest disk
//controller, also in QEMU ("pvscsi"). Its disks go to Scsi.HC.
//
//HOW IT WORKS: registers in a memory range: a command register for setup, and "kick" doorbells.
//In our memory: a state page with ring positions, a request ring (128 bytes an entry) and a
//completion ring (32 bytes an entry), one page each. Each SCSI command is one request entry
//with the CDB and one data buffer; we kick the adapter and wait for its completion entry.
//From VMware's pvscsi interface (Linux's vmw_pvscsi.h) and QEMU's pvscsi.c.
//
//SAFETY: the adapter writes only into the completion ring, the state page and the bounce
//buffer, all set up here; data is copied between the bounce buffer and the caller's buffer,
//checked against the length.

#define PVS_COMMAND	0x0000
#define PVS_CMD_DATA	0x0004
#define PVS_CMD_STATUS	0x0008
#define PVS_INTR_MASK	0x2010
#define PVS_KICK_NON_RW	0x3014
#define PVS_KICK_RW	0x4018

#define PVS_CMD_RESET	1
#define PVS_CMD_RINGS	3

#define PVS_REQ_N	32	//One page of 128-byte requests
#define PVS_CMP_N	128	//One page of 32-byte completions
#define PVS_BOUNCE	(SCSI_CHUNK*BLK_SIZE)

class CPvsReq
{
  I64	context,data_addr,data_len,sense_addr;
  U32	sense_len,flags;
  U8	cdb[16],cdb_len,lun[8],tag,bus,target,vcpu,unused[59];
};

class CPvsCmp
{
  I64	context,data_len;
  U32	sense_len;
  U16	host_status,scsi_status;
  U32	pad[2];
};

class CPvsState
{
  U32	req_prod,req_cons,req_log2,cmp_prod,cmp_cons,cmp_log2;
};

U8 *pvs_reg=NULL;
CPvsState *pvs_state=NULL;
CPvsReq *pvs_req=NULL;
CPvsCmp *pvs_cmp=NULL;
U8 *pvs_bounce=NULL,*pvs_sense=NULL;

U0 PvsWr(I64 r,I64 v) {*(pvs_reg+r)(U32 *)=v;}
U32 PvsRd(I64 r) {return *(pvs_reg+r)(U32 *);}

U0 PvsCmd(I64 cmd,U32 *data,I64 words)
{//A setup command: its number, then its data one 32-bit word at a time.
  I64 i;
  PvsWr(PVS_COMMAND,cmd);
  for (i=0;i<words;i++)
    PvsWr(PVS_CMD_DATA,data[i]);
}

Bool PvsScsiCmd(CScsiDisk *d,U8 *cdb,I64 cdb_len,U8 *buf,I64 len,Bool wr)
{
  CPvsReq *r;
  CPvsCmp *c;
  I64 n=0,rw=FALSE,ok;
  if (len>PVS_BOUNCE || cdb_len>16)
    return FALSE;
  r=&pvs_req[pvs_state->req_prod%PVS_REQ_N];
  MemSet(r,0,sizeof(CPvsReq));
  r->context=pvs_state->req_prod+1;
  r->target=d->target;
  r->lun[1]=d->lun;
  MemCpy(r->cdb,cdb,cdb_len);
  r->cdb_len=cdb_len;
  r->sense_addr=pvs_sense;
  d->sense=pvs_sense;
  r->sense_len=96;
  if (len) {
    if (wr) {
      MemCpy(pvs_bounce,buf,len);
      r->flags=1<<4;			//To the device
    } else
      r->flags=1<<3;			//To us
    r->data_addr=pvs_bounce;
    r->data_len=len;
  } else
    r->flags=1<<2;			//No data
  if (cdb[0]==0x28 || cdb[0]==0x2A)
    rw=TRUE;
  pvs_state->req_prod=pvs_state->req_prod+1;
  if (rw)
    PvsWr(PVS_KICK_RW,0);
  else
    PvsWr(PVS_KICK_NON_RW,0);
  while (pvs_state->cmp_prod==pvs_state->cmp_cons && n++<2000000)
    Busy(1);
  if (pvs_state->cmp_prod==pvs_state->cmp_cons) {
    ScsiNote("pvscsi: no answer");
    return FALSE;
  }
  c=&pvs_cmp[pvs_state->cmp_cons%PVS_CMP_N];
  ok=!c->host_status && !c->scsi_status;	//Read before the entry is handed back
  pvs_state->cmp_cons=pvs_state->cmp_cons+1;
  if (!ok)
    return FALSE;
  if (!wr && len)
    MemCpy(buf,pvs_bounce,len);
  return TRUE;
}

U0 PvscsiInit(CHwDev *hw)
{//Start the adapter and look for disks on targets 0-7, LUN 0.
  I64 i,a=hw->bar[0]&~0xF;
  U32 rings[2+2+2*32+2*32];		//struct PVSCSICmdDescSetupRings
  if (hw->bar[0]&1 || !a) {
    ScsiNote("pvscsi: no memory range");
    return;
  }
  if ((hw->bar[0]&6)==4)
    a|=hw->bar[1]<<32;
  if (!(pvs_reg=MmioMap(a,0x8000))) {
    ScsiNote("pvscsi: registers not mapped");
    return;
  }
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|6);
  if (!pvs_state) {			//Pages below 2 GB, which the adapter can reach
    pvs_state=CAllocAligned(4096,4096,adam_task->code_heap);
    pvs_req=CAllocAligned(4096,4096,adam_task->code_heap);
    pvs_cmp=CAllocAligned(4096,4096,adam_task->code_heap);
    pvs_sense=CAllocAligned(128,16,adam_task->code_heap);
    pvs_bounce=CAllocAligned(PVS_BOUNCE,16,adam_task->code_heap);
  }
  MemSet(pvs_state,0,4096);
  MemSet(pvs_req,0,4096);
  MemSet(pvs_cmp,0,4096);
  PvsWr(PVS_INTR_MASK,0);		//No interrupts: we poll
  PvsCmd(PVS_CMD_RESET,NULL,0);
  Sleep(10);
  MemSet(rings,0,sizeof(rings));
  rings[0]=1;				//Request ring: one page
  rings[1]=1;				//Completion ring: one page
  rings[2]=pvs_state>>12;		//Page numbers (64-bit, low half first)
  rings[4]=pvs_req>>12;
  rings[4+64]=pvs_cmp>>12;
  PvsCmd(PVS_CMD_RINGS,rings,sizeof(rings)/4);
  if (pvs_state->req_log2!=5 && pvs_state->req_log2)
    ScsiNote("pvscsi: request ring of 2^%d",pvs_state->req_log2);
  StrCpy(hw->note,"SCSI adapter");
  for (i=0;i<8;i++)
    if (i!=7)				//7 is usually the adapter itself
      ScsiDiskAdd(&PvsScsiCmd,0,i,0,"pvscsi");
}

U0 PvscsiFind()
{//The first pvscsi adapter, if any. Called from MakeDrivers after HwScan.
  CHwDev *hw=hw_dev_head.next;
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->vendor==0x15AD && hw->dev_id==0x07C0) {
      PvscsiInit(hw);
      return;
    }
    hw=hw->next;
  }
}

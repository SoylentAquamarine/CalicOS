#help_index "Devices"
//VirtioPci.HC - what every virtio 1.0 ("modern") PCI device shares: finding its register
//ranges, starting it, and setting up a queue. Used by VirtioScsi.HC and VirtioBlk.HC.
//From the OASIS "Virtual I/O Device (VIRTIO) Version 1.x", section 4.1.
//
//The registers are in PCI memory ranges that "vendor capabilities" in the PCI config space
//point to: common setup, the doorbell ("notify") and the device's own settings. UEFI often
//puts these 64-bit ranges above 4 GB (QEMU does), so they are mapped with MmioMap.

class CVio
{
  U8	*common,*notify,*devcfg;
  I64	notify_mul,features;
  U8	*bar_map[6];
};

U8 *VioBar(CHwDev *hw,CVio *v,I64 bar,I64 off)
{//Address of a register in a memory BAR; 64-bit BARs take their top half from the next one.
  I64 a=hw->bar[bar]&~0xF;
  if (hw->bar[bar]&1)
    return NULL;			//An I/O range: not for modern virtio
  if ((hw->bar[bar]&6)==4 && bar<5)
    a|=hw->bar[bar+1]<<32;
  if (!a)
    return NULL;
  if (!v->bar_map[bar])
    v->bar_map[bar]=MmioMap(a,0x4000);
  if (!v->bar_map[bar])
    return NULL;
  return v->bar_map[bar]+off;
}

public Bool VioCaps(CHwDev *hw,CVio *v)
{//Walk the PCI capability list for the virtio register ranges.
  I64 p,n=0,type,bar,off;
  MemSet(v,0,sizeof(CVio));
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
	  case 1: v->common=VioBar(hw,v,bar,off); break;
	  case 2:
	    v->notify=VioBar(hw,v,bar,off);
	    v->notify_mul=PCIReadU32(hw->bus,hw->dev,hw->fun,p+16);
	    break;
	  case 4: v->devcfg=VioBar(hw,v,bar,off); break;
	}
    }
    p=PCIReadU8(hw->bus,hw->dev,hw->fun,p+1)&0xFC;
  }
  return v->common && v->notify && v->devcfg;
}

public U0 VioStatus(CVio *v,I64 s) {*(v->common+20)(U8 *)=s;}
public I64 VioStatusGet(CVio *v) {return *(v->common+20)(U8 *);}

public Bool VioStart(CHwDev *hw,CVio *v,I64 want=0)
{//Reset the device and agree on VERSION_1, and on those of the features in want (bits 0-31) that it offers.
//Those are in v->features then. TRUE if the device accepted.
  I64 i;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,PCIReadU16(hw->bus,hw->dev,hw->fun,4)|6);
  VioStatus(v,0);			//Reset
  for (i=0;i<1000 && VioStatusGet(v);i++)
    Sleep(1);
  VioStatus(v,1);			//ACKNOWLEDGE
  VioStatus(v,3);			//DRIVER
  *(v->common)(U32 *)=0;		//What it offers, 0-31
  v->features=*(v->common+4)(U32 *)&want;
  *(v->common+8)(U32 *)=0;		//What we take of those
  *(v->common+12)(U32 *)=v->features;
  *(v->common+8)(U32 *)=1;		//Features 32-63: VERSION_1 only
  *(v->common+12)(U32 *)=1;
  VioStatus(v,11);			//FEATURES_OK
  return ToBool(VioStatusGet(v)&8);
}

public Bool VioQueue(CVio *v,I64 q,I64 size,U8 *desc,U8 *avail,U8 *used)
{//Give queue q its three rings (below 4 GB) and turn it on. FALSE if the queue is too small.
  *(v->common+22)(U16 *)=q;
  if (*(v->common+24)(U16 *)<size)
    return FALSE;
  *(v->common+24)(U16 *)=size;
  *(v->common+32)(U32 *)=desc;		//64-bit addresses as two 32-bit writes:
  *(v->common+36)(U32 *)=0;		//some devices ignore one 64-bit write
  *(v->common+40)(U32 *)=avail;
  *(v->common+44)(U32 *)=0;
  *(v->common+48)(U32 *)=used;
  *(v->common+52)(U32 *)=0;
  *(v->common+28)(U16 *)=1;		//Enable the queue
  return TRUE;
}

public U0 VioNotify(CVio *v,I64 q)
{//Ring queue q's doorbell.
  U16 off;
  *(v->common+22)(U16 *)=q;
  off=*(v->common+30)(U16 *);
  *(v->notify+off*v->notify_mul)(U16 *)=q;
}

public Bool VioModern(CHwDev *hw,I64 transitional_id,I64 modern_id)
{//TRUE for a virtio PCI device of this kind, either ID: transitional devices (QEMU's default)
//also have the modern register ranges.
  return hw->bus_type==HW_BUS_PCI && hw->vendor==0x1AF4 &&
	(hw->dev_id==transitional_id || hw->dev_id==modern_id);
}

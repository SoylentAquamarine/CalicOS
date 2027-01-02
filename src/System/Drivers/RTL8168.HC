#help_index "Devices;Network"
//RTL8168.HC - Realtek RTL8111/8168 gigabit network chip (HP EliteDesk 705 G4: RTL8168ep,
//PCI 10ec:8168 rev 0e, XID 502).
//
//WHAT IT DOES: the same four jobs as E1000.HC: start, stop, send one frame, collect one frame.
//It knows nothing about what is inside a frame. That is the job of network/.
//
//HOW THE CHIP WORKS: like the Intel card, it uses two rings of 16-byte entries in memory, one
//for receiving and one for sending. Each entry has an OWN bit. While OWN is set the entry
//belongs to the chip; the chip clears it when the buffer is filled (receive) or sent (send).
//The last entry has EOR set, so the chip wraps back to the first.
//
//SAFETY, the same rules as E1000.HC:
// - The chip writes only to buffers we put in the receive ring in RTL8168Start().
// - A received frame is COPIED out before anyone looks at it.
// - No interrupts. The interrupt mask stays 0.
// - After RTL8168Stop() the chip is reset and may not touch memory.
//
//Registers are reached through the chip's I/O port range (the first PCI range that is ports),
//so 64-bit memory windows don't matter. Register names and bits follow Realtek's RTL8111/8168
//datasheets and the Linux r8169 driver.
//
//THE START doesn't trust what it finds. Another system may have run the card before us, and a
//warm restart resets neither the PHY nor the management controller of the 8168ep. After Linux
//the cable's link is still down when we start, and the HP's card then lost "receive and send on"
//(CMD was 00 later). So we wake the card and the PHY, reset the card twice as Linux does, and
//look at CMD again once the link is up, and once a second from then on.

#define RTL_IDR0	0x00	//Card address, 6 bytes
#define RTL_MAR0	0x08	//Group address filter, 8 bytes
#define RTL_TNPDS	0x20	//Send ring address, 64-bit
#define RTL_CMD		0x37	//Bit 4: reset. Bit 3: receive on. Bit 2: send on.
#define RTL_TPPOLL	0x38	//Bit 6: look at the send ring now
#define RTL_IMR		0x3C	//Interrupt mask, 16-bit
#define RTL_ISR		0x3E	//Interrupt status, 16-bit. Write 1s to clear.
#define RTL_TCR		0x40	//Send settings
#define RTL_RCR		0x44	//Receive settings
#define RTL_9346	0x50	//0xC0 unlocks the settings registers, 0 locks them
#define RTL_PHYAR	0x60	//PHY access: bit 31 write/done, bits 16-20 register, 0-15 data
#define RTL_PHYSTAT	0x6C	//Bit 1: cable connected and link up
#define RTL_RMS		0xDA	//Longest frame to receive, 16-bit
#define RTL_RDSAR	0xE4	//Receive ring address, 64-bit
#define RTL_ETTHR	0xEC	//Early send threshold
#define RTL_CPCMD	0xE0	//C+ command, 16-bit
#define RTL_ERIDR	0x70	//Extended register access: data
#define RTL_ERIAR	0x74	//Extended register access: command
#define RTL_OCPDR	0xB0	//MAC OCP access
#define RTL_MCU		0xD3	//Bit 7: the management controller (DASH) owns the MAC. 5,4: FIFOs empty
#define RTL_MISC	0xF0	//Bit 19: receive gated
#define RTL_IBCR0	0xF8
#define RTL_IBCR2	0xF9
#define RTL_IBISR0	0xFB
#define RTL_ERI_OOB	0x20000	//ERI type: the management controller
#define RTL_ERI_EXGMAC	0

#define RTL_OWN		0x80000000
#define RTL_EOR		0x40000000
#define RTL_FS		0x20000000
#define RTL_LS		0x10000000
#define RTL_RX_ERR	0x00200000	//Receive: some error in this frame

#define RTL_NUM		32	//Entries in each ring
#define RTL_BUF		2048	//Bytes for each buffer
#define RTL_FRAME_MAX	1514

class CRtlDesc
{//One ring entry. The layout is fixed by the chip.
  U32	opts1,opts2;
  I64	addr;
};

CRtlDesc *rtl_rx=NULL,*rtl_tx=NULL;
U8 *rtl_rx_buf=NULL,*rtl_tx_buf=NULL;
I64 rtl_rx_pos,rtl_tx_pos;
I64 rtl_isr_seen=0,rtl_rx_got=0,rtl_dump_n=0;
U8 rtl_dump[1024];			//The first frames received, for the boot log
rtl_dump[0]=0;
I64 rtl_bmcr=-1;			//PHY control register as we found it
Bool rtl_reset_ok=FALSE;
I64 rtl_check_at=0,rtl_lost=0,rtl_rescues=0;	//See RTL8168Check
U8 rtl_diag[512];	//What happened at the last start, for the boot log
rtl_diag[0]=0;		//Calico C doesn't clear global arrays: "not started"

I64 RTL8168PhyRead(CHwDev *hw,I64 rg)
{//-1 if the PHY doesn't answer
  I64 i,v;
  OutU32(hw->io+RTL_PHYAR,(rg&0x1F)<<16);
  for (i=0;i<100;i++) {
    Busy(25);
    v=InU32(hw->io+RTL_PHYAR);
    if (v&0x80000000)
      return v&0xFFFF;
  }
  return -1;
}

//======== RTL8168ep (the HP): its management controller (DASH) must hand the MAC over.
//Order and values from Linux r8169_main.c: rtl_hw_initialize, rtl8168ep_driver_start,
//rtl_hw_start_8168ep. Linux does this; without it the HP received but never got an address.

U0 RTL8168EriWrite(CHwDev *hw,I64 addr,I64 mask,I64 val,I64 type)
{//mask: which of the 4 bytes, bits 0-3
  I64 i;
  OutU32(hw->io+RTL_ERIDR,val);
  OutU32(hw->io+RTL_ERIAR,0x80000000|type|(mask&15)<<12|addr);
  for (i=0;i<100 && InU32(hw->io+RTL_ERIAR)&0x80000000;i++)
    Busy(100);
}

I64 RTL8168EriRead(CHwDev *hw,I64 addr,I64 type)
{
  I64 i;
  OutU32(hw->io+RTL_ERIAR,type|0xF000|addr);
  for (i=0;i<100;i++) {
    if (InU32(hw->io+RTL_ERIAR)&0x80000000)
      return InU32(hw->io+RTL_ERIDR);
    Busy(100);
  }
  return 0xFFFFFFFF;
}

I64 RTL8168OcpRead(CHwDev *hw,I64 rg)
{
  OutU32(hw->io+RTL_OCPDR,rg<<15);
  return InU32(hw->io+RTL_OCPDR)&0xFFFF;
}

U0 RTL8168OcpModify(CHwDev *hw,I64 rg,I64 clear,I64 set)
{
  I64 d=RTL8168OcpRead(hw,rg);
  OutU32(hw->io+RTL_OCPDR,0x80000000|rg<<15|((d&~clear)|set)&0xFFFF);
}

U0 RTL8168Wait(CHwDev *hw,I64 port,I64 bit,Bool high,I64 tries,I64 us)
{//Wait for a bit in an 8-bit (port<0x100) register
  I64 i;
  for (i=0;i<tries;i++) {
    if (!(InU8(hw->io+port)&bit)==!high)
      return;
    Busy(us);
  }
}

I64 RTL8168Xid(CHwDev *hw)
{//Which chip of the family
  return InU32(hw->io+RTL_TCR)>>20&0x7CF;
}

Bool RTL8168IsEp(CHwDev *hw)
{
  return RTL8168Xid(hw)==0x502;
}

Bool RTL8168IsG(CHwDev *hw)
{//8168g, 8168gu, 8411b, 8168h, 8168m: receive gate and FIFOs as in the 8168ep, no controller
  I64 x=RTL8168Xid(hw);
  return x==0x4C0 || x==0x509 || x==0x5C8 || x==0x540 || x==0x541 || x==0x6C0;
}

Bool RTL8168IsF(CHwDev *hw)
{//8168e-vl, 8168f, 8411: they know "the management controller owns the MAC" too
  I64 x=RTL8168Xid(hw);
  return x&0x7C8==0x2C8 || x==0x480 || x==0x481 || x&0x7C8==0x488;
}

U0 RTL8168StopCmac(CHwDev *hw)
{
  OutU8(hw->io+RTL_IBCR2,InU8(hw->io+RTL_IBCR2)&~1);
  RTL8168Wait(hw,RTL_IBISR0,0x20,TRUE,2000,25);
  OutU8(hw->io+RTL_IBISR0,InU8(hw->io+RTL_IBISR0)|0x20);
  OutU8(hw->io+RTL_IBCR0,InU8(hw->io+RTL_IBCR0)&~1);
}

U8 rtl_ep_note[128];
rtl_ep_note[0]=0;

U0 RTL8168Gate(CHwDev *hw)
{//Linux rtl_enable_rxdvgate: nothing comes in while we change things; wait for empty FIFOs
  I64 i;
  OutU32(hw->io+RTL_MISC,InU32(hw->io+RTL_MISC)|1<<19);
  Busy(2000);
  for (i=0;i<42 && !(InU32(hw->io+RTL_TCR)&1<<11);i++)
    Busy(100);
  for (i=0;i<42 && InU8(hw->io+RTL_MCU)&0x30!=0x30;i++)
    Busy(100);
}

Bool RTL8168Reset(CHwDev *hw)
{//FALSE if the chip didn't finish
  I64 i;
  OutU8(hw->io+RTL_CMD,0x10);
  for (i=0;i<1000;i++) {
    if (!(InU8(hw->io+RTL_CMD)&0x10))
      return TRUE;
    Busy(100);
  }
  return FALSE;
}

U0 RTL8168Init(CHwDev *hw)
{//Linux rtl_hw_initialize and rtl_hw_reset: take the card over, whoever had it before
  I64 i,dash=0,mcu0=InU8(hw->io+RTL_MCU);
  Bool ep=RTL8168IsEp(hw);
  if (!ep && !RTL8168IsG(hw))
    return;
  if (ep) {
    dash=RTL8168EriRead(hw,0x128,RTL_ERI_OOB)&1;
    RTL8168StopCmac(hw);
  }
  //rtl_hw_init_8168g
  RTL8168Gate(hw);
  OutU8(hw->io+RTL_CMD,InU8(hw->io+RTL_CMD)&~0x0C);
  Busy(1000);
  OutU8(hw->io+RTL_MCU,InU8(hw->io+RTL_MCU)&~0x80);	//Not the management controller's any more
  RTL8168OcpModify(hw,0xE8DE,1<<14,0);
  RTL8168Wait(hw,RTL_MCU,2,TRUE,42,100);
  RTL8168OcpModify(hw,0xE8DE,0,1<<15);
  RTL8168Wait(hw,RTL_MCU,2,TRUE,42,100);
  RTL8168Reset(hw);
  if (ep) {
    //rtl8168ep_driver_start: tell the DASH firmware that a driver runs the card now. Linux told
    //it "driver stopped" when it shut down.
    RTL8168EriWrite(hw,0x180,1,5,RTL_ERI_OOB);
    RTL8168EriWrite(hw,0x30,1,RTL8168EriRead(hw,0x30,RTL_ERI_OOB)|1,RTL_ERI_OOB);
    if (dash)
      for (i=0;i<10000 && !(RTL8168EriRead(hw,0x124,RTL_ERI_OOB)&1);i++)
	Busy(30);
    StrPrint(rtl_ep_note,"8168ep: DASH %d, MCU %02X->%02X, MISC %08X",
	  dash,mcu0,InU8(hw->io+RTL_MCU),InU32(hw->io+RTL_MISC));
  } else
    StrPrint(rtl_ep_note,"XID %03X, MCU %02X->%02X",
	  RTL8168Xid(hw),mcu0,InU8(hw->io+RTL_MCU));
}

U0 RTL8168EpStart(CHwDev *hw)
{//rtl_hw_start_8168ep, the parts that matter: FIFO sizes, receive un-gated
  I64 i;
  RTL8168StopCmac(hw);
  RTL8168EriWrite(hw,0xC8,15,0x08<<16|0x02,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xE8,15,0x10<<16|0x06,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xCC,15,0x2F,RTL_ERI_EXGMAC);	//Pause thresholds
  RTL8168EriWrite(hw,0xD0,15,0x5F,RTL_ERI_EXGMAC);
  i=RTL8168EriRead(hw,0xDC,RTL_ERI_EXGMAC);		//Reset the packet filter
  RTL8168EriWrite(hw,0xDC,15,i&~1,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xDC,15,i|1,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0x5F0,3,0x4F87,RTL_ERI_EXGMAC);
  OutU32(hw->io+RTL_MISC,InU32(hw->io+RTL_MISC)&~(1<<19));
  RTL8168EriWrite(hw,0xC0,3,0,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xB8,3,0,RTL_ERI_EXGMAC);
  i=RTL8168EriRead(hw,0x2FC,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0x2FC,1,i&~6|1,RTL_ERI_EXGMAC);
}

I64 RTL8168EphyRead(CHwDev *hw,I64 rg)
{//The chip's own PCI Express PHY
  I64 i,v;
  OutU32(hw->io+0x80,(rg&0x1F)<<16);
  for (i=0;i<100;i++) {
    v=InU32(hw->io+0x80);
    if (v&0x80000000)
      return v&0xFFFF;
    Busy(10);
  }
  return 0;
}

U0 RTL8168EphyWrite(CHwDev *hw,I64 rg,I64 val)
{
  I64 i;
  OutU32(hw->io+0x80,0x80000000|(rg&0x1F)<<16|val&0xFFFF);
  for (i=0;i<100 && InU32(hw->io+0x80)&0x80000000;i++)
    Busy(10);
}

U0 RTL8168EphyFix(CHwDev *hw,I64 rg,I64 clear,I64 set)
{
  RTL8168EphyWrite(hw,rg,RTL8168EphyRead(hw,rg)&~clear|set);
}

U0 RTL8168EpPcie(CHwDev *hw)
{//Linux rtl_hw_aspm_clkreq_enable(false) and rtl_hw_start_8168ep_3: PCI Express side.
//Needs the config registers unlocked.
  OutU8(hw->io+0x56,InU8(hw->io+0x56)&~1);	//Config5: ASPM off
  OutU8(hw->io+0x53,InU8(hw->io+0x53)&~0x80);	//Config2: clock request off
  RTL8168EphyFix(hw,0x00,0x0000,0x0080);
  RTL8168EphyFix(hw,0x0D,0x0100,0x0200);
  RTL8168EphyFix(hw,0x19,0x8021,0x0000);
  RTL8168EphyFix(hw,0x1E,0x0000,0x2000);
  OutU8(hw->io+0xD0,InU8(hw->io+0xD0)&~0xC0);	//DLLPR: PFM_EN, TX_10M_PS_EN off
  OutU8(hw->io+0xF2,InU8(hw->io+0xF2)&~0x40);	//MISC_1: PFM_D3COLD_EN off
  OutU8(hw->io+0x54,InU8(hw->io+0x54)&~2);	//Config3: Rdy_to_L23 off
  RTL8168OcpModify(hw,0xD3E2,0x0FFF,0x0271);
  RTL8168OcpModify(hw,0xD3E4,0x00FF,0x0000);
  RTL8168OcpModify(hw,0xE860,0x0000,0x0080);
}

U0 RTL8168GStart(CHwDev *hw)
{//What rtl_hw_start_8168g and rtl_hw_start_8168h_1 have in common, and the small differences.
//Linux also tunes the PCI Express PHY for each version. Not done here. NOT TESTED ON HARDWARE.
//Needs the config registers unlocked.
  I64 i,x=RTL8168Xid(hw);
  OutU8(hw->io+0x56,InU8(hw->io+0x56)&~1);	//Config5: ASPM off
  OutU8(hw->io+0x53,InU8(hw->io+0x53)&~0x80);	//Config2: clock request off
  RTL8168EriWrite(hw,0xC8,15,0x08<<16|0x02,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xE8,15,0x10<<16|0x06,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xCC,1,0x38,RTL_ERI_EXGMAC);	//Pause thresholds
  RTL8168EriWrite(hw,0xD0,1,0x48,RTL_ERI_EXGMAC);
  i=RTL8168EriRead(hw,0xDC,RTL_ERI_EXGMAC);		//Reset the packet filter
  RTL8168EriWrite(hw,0xDC,15,i&~1,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xDC,15,i|1,RTL_ERI_EXGMAC);
  if (x==0x540 || x==0x541 || x==0x6C0) {	//8168h, 8168m
    RTL8168EriWrite(hw,0x5F0,3,0x4F87,RTL_ERI_EXGMAC);
    OutU8(hw->io+0xD0,InU8(hw->io+0xD0)&~0xC0);	//DLLPR: PFM_EN, TX_10M_PS_EN off
    OutU8(hw->io+0xF2,InU8(hw->io+0xF2)&~0x40);	//MISC_1: PFM_D3COLD_EN off
  } else {
    RTL8168EriWrite(hw,0x2F8,3,0x1D8F,RTL_ERI_EXGMAC);
    i=RTL8168EriRead(hw,0x2FC,RTL_ERI_EXGMAC);
    RTL8168EriWrite(hw,0x2FC,15,i&~6|1,RTL_ERI_EXGMAC);
  }
  OutU32(hw->io+RTL_MISC,InU32(hw->io+RTL_MISC)&~(1<<19));	//Receive gate open
  RTL8168EriWrite(hw,0xC0,3,0,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0xB8,3,0,RTL_ERI_EXGMAC);
  i=RTL8168EriRead(hw,0x1B0,RTL_ERI_EXGMAC);
  RTL8168EriWrite(hw,0x1B0,15,i&~0x1000,RTL_ERI_EXGMAC);
  OutU8(hw->io+0x54,InU8(hw->io+0x54)&~2);	//Config3: Rdy_to_L23 off
}

U0 RTL8168PhyWrite(CHwDev *hw,I64 rg,I64 val)
{
  I64 i;
  OutU32(hw->io+RTL_PHYAR,0x80000000|(rg&0x1F)<<16|val&0xFFFF);
  for (i=0;i<100 && InU32(hw->io+RTL_PHYAR)&0x80000000;i++)
    Busy(25);
}

U0 RTL8168DMA(CHwDev *hw,Bool on)
{//May the chip read and write memory? Bit 2 of the PCI command register.
  I64 cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4);
  if (on)
    cmd|=4;
  else
    cmd&=~4;
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

//On the HP the chip's memory reads and writes are NOT kept in step with the processor's cache:
//it read our "free" marks late (receive stopped after one lap) and we read old zeros instead
//of frames. So every entry and buffer the chip shares is pushed out of the cache by hand:
//after we write it, so the chip sees it, and before we read it, so we see the chip's.
U0 RTL8168Flush(U8 *a,I64 n)
{
  I64 i;
  for (i=a(I64)&~63;i<a(I64)+n;i+=64)
    CLFlush(i(U8 *));
}

I64 rtl_devctl=-1;			//PCIe Device Control before and after, for the boot log
I64 rtl_devctl2=-1,rtl_linkctl=-1,rtl_linkctl2=-1;
I64 rtl_pmcsr=-1;			//Power state the card was found in: bits 0-1, 0 is fully on

U0 RTL8168Power(CHwDev *hw)
{//Fully on (D0), with the PCI settings it had. A sleeping card (D3) answers to nothing else,
//and may forget its addresses when it wakes.
  I64 cap,i,c,cmd,bar[6];
  if (!(PCIReadU16(hw->bus,hw->dev,hw->fun,6)&0x10))	//No capability list
    return;
  cap=PCIReadU8(hw->bus,hw->dev,hw->fun,0x34)&0xFC;
  for (i=0;i<48 && cap>=0x40 && PCIReadU8(hw->bus,hw->dev,hw->fun,cap)!=1;i++)
    cap=PCIReadU8(hw->bus,hw->dev,hw->fun,cap+1)&0xFC;
  if (i==48 || cap<0x40)
    return;
  c=PCIReadU16(hw->bus,hw->dev,hw->fun,cap+4);
  if (rtl_pmcsr<0)
    rtl_pmcsr=c;
  if (!(c&3))
    return;
  cmd=PCIReadU16(hw->bus,hw->dev,hw->fun,4);
  for (i=0;i<6;i++)
    bar[i]=PCIReadU32(hw->bus,hw->dev,hw->fun,0x10+4*i);
  PCIWriteU16(hw->bus,hw->dev,hw->fun,cap+4,c&~0x0103|0x8000);	//D0, no wake signal
  Busy(20000);				//The PCI standard asks for 10 ms
  for (i=0;i<6;i++)
    PCIWriteU32(hw->bus,hw->dev,hw->fun,0x10+4*i,bar[i]);
  PCIWriteU16(hw->bus,hw->dev,hw->fun,4,cmd);
}

U0 RTL8168Snoop(CHwDev *hw)
{//The HP's card wrote received frames with PCIe "no snoop": past the processor's cache, so
//CalicOS read old zeros instead of the frame. Turn that off: bit 11 of Device Control in
//the PCI Express capability (id 0x10). Relaxed ordering (bit 4) off too.
  I64 cap,i,c;
  if (!(PCIReadU16(hw->bus,hw->dev,hw->fun,6)&0x10))	//No capability list
    return;
  cap=PCIReadU8(hw->bus,hw->dev,hw->fun,0x34)&0xFC;
  for (i=0;i<48 && cap>=0x40;i++) {
    if (PCIReadU8(hw->bus,hw->dev,hw->fun,cap)==0x10) {
      c=PCIReadU16(hw->bus,hw->dev,hw->fun,cap+8);
      rtl_devctl=c;
      PCIWriteU16(hw->bus,hw->dev,hw->fun,cap+8,c&~0x0810);
      rtl_devctl2=PCIReadU16(hw->bus,hw->dev,hw->fun,cap+8);
      //Link Control: link power saving (ASPM L0s/L1) off. Linux turns it off for setup too.
      c=PCIReadU16(hw->bus,hw->dev,hw->fun,cap+0x10);
      rtl_linkctl=c;
      PCIWriteU16(hw->bus,hw->dev,hw->fun,cap+0x10,c&~3);
      rtl_linkctl2=PCIReadU16(hw->bus,hw->dev,hw->fun,cap+0x10);
      return;
    }
    cap=PCIReadU8(hw->bus,hw->dev,hw->fun,cap+1)&0xFC;
  }
}

Bool RTL8168Probe(CHwDev *hw)
{//Is this a chip we can use? Reads only, but for switching the card and its ports on.
  I64 i;
  U8 m[6];
  if (!hw->io)
    return FALSE;			//No port range
  RTL8168Power(hw);
  i=PCIReadU16(hw->bus,hw->dev,hw->fun,4);
  if (!(i&1))	//UEFI firmware may leave the ports switched off. Switch them on.
    PCIWriteU16(hw->bus,hw->dev,hw->fun,4,i|1);
  for (i=0;i<6;i++)
    m[i]=InU8(hw->io+RTL_IDR0+i);
  if (!(m[0]|m[1]|m[2]|m[3]|m[4]|m[5]) || m[0]&1)
    return FALSE;			//No usable address
  hw->mac=0;
  for (i=0;i<6;i++)
    hw->mac=hw->mac<<8|m[i];
  StrPrint(hw->note,"%02X:%02X:%02X:%02X:%02X:%02X",m[0],m[1],m[2],m[3],m[4],m[5]);
  return TRUE;
}

U0 RTL8168Stop(CHwDev *hw)
{//Everything off, and no more access to memory.
  I64 i;
  OutU16(hw->io+RTL_IMR,0);
  OutU8(hw->io+RTL_CMD,0);
  Sleep(10);				//Let a transfer that is under way finish
  OutU8(hw->io+RTL_CMD,0x10);		//Reset
  for (i=0;i<100 && InU8(hw->io+RTL_CMD)&0x10;i++)
    Sleep(1);
  OutU16(hw->io+RTL_IMR,0);
  OutU16(hw->io+RTL_ISR,0xFFFF);
  RTL8168DMA(hw,FALSE);
}

U0 RTL8168PhyWake(CHwDev *hw)
{//The PHY keeps its settings through a warm restart. Linux puts it to sleep when it stops, and
//may leave it offering only slow speeds. Untouched if all is well: a new agreement takes seconds.
  I64 c,adv,gig;
  RTL8168PhyWrite(hw,0x1F,0);		//Page 0
  c=RTL8168PhyRead(hw,0);
  adv=RTL8168PhyRead(hw,4);
  gig=RTL8168PhyRead(hw,9);
  if (c<0 || adv<0 || gig<0)
    return;
  rtl_bmcr=c;
  if (c&0x0800) {			//Asleep
    RTL8168PhyWrite(hw,0,c&~0x0800);
    Sleep(20);
  }
  if (c&0x0C00 || !(c&0x1000) || adv&0x01E0!=0x01E0 || !(gig&0x0200)) {
    RTL8168PhyWrite(hw,4,adv|0x01E1);	//10 and 100 Mbit
    RTL8168PhyWrite(hw,9,gig|0x0200);	//1000 Mbit
    RTL8168PhyWrite(hw,0,0x1200);	//Agree on a speed again
  }
}

U0 RTL8168HwStart(CHwDev *hw)
{//Empty rings, a reset, every setting, receive and send on: Linux rtl8169_cleanup and
//rtl_hw_start. Doesn't touch the PHY, so the link stays. No Sleep: nobody sends in between.
  I64 i;
  Bool g=RTL8168IsEp(hw) || RTL8168IsG(hw);
  OutU16(hw->io+RTL_IMR,0);
  OutU32(hw->io+RTL_RCR,InU32(hw->io+RTL_RCR)&~0x3F);	//Accept nothing
  if (g)
    RTL8168Gate(hw);
  rtl_reset_ok=RTL8168Reset(hw);
  for (i=0;i<RTL_NUM;i++) {
    rtl_rx[i].addr=rtl_rx_buf+i*RTL_BUF;
    rtl_rx[i].opts2=0;
    rtl_rx[i].opts1=RTL_OWN|RTL_BUF;
    rtl_tx[i].addr=rtl_tx_buf+i*RTL_BUF;
    rtl_tx[i].opts2=0;
    rtl_tx[i].opts1=0;			//Free
  }
  rtl_rx[RTL_NUM-1].opts1|=RTL_EOR;
  rtl_tx[RTL_NUM-1].opts1=RTL_EOR;
  rtl_rx_pos=rtl_tx_pos=0;
  RTL8168Flush(rtl_rx,RTL_NUM*sizeof(CRtlDesc));
  RTL8168Flush(rtl_tx,RTL_NUM*sizeof(CRtlDesc));
  RTL8168Flush(rtl_rx_buf,RTL_NUM*RTL_BUF);
  RTL8168Flush(rtl_tx_buf,RTL_NUM*RTL_BUF);

  OutU8(hw->io+RTL_9346,0xC0);		//Unlock
  OutU16(hw->io+RTL_CPCMD,InU16(hw->io+RTL_CPCMD));
  if (RTL8168IsEp(hw)) {
    RTL8168EpPcie(hw);
    RTL8168EpStart(hw);
  } else if (g)
    RTL8168GStart(hw);
  else if (RTL8168IsF(hw))
    OutU8(hw->io+RTL_MCU,InU8(hw->io+RTL_MCU)&~0x80);
  if (g)	//What may wake the PCI Express link. Linux clears this when it stops.
    RTL8168OcpModify(hw,0xC0AC,0,0x1F80);
  OutU16(hw->io+RTL_RMS,RTL_BUF);
  OutU8(hw->io+RTL_ETTHR,0x27);		//Linux: EarlySize for 8168e-vl and later
  //High half first: Linux's "magic spell". Writing the low half may take the address in.
  OutU32(hw->io+RTL_TNPDS+4,rtl_tx(I64)>>32);
  OutU32(hw->io+RTL_TNPDS,rtl_tx(I64)&0xFFFFFFFF);
  OutU32(hw->io+RTL_RDSAR+4,rtl_rx(I64)>>32);
  OutU32(hw->io+RTL_RDSAR,rtl_rx(I64)&0xFFFFFFFF);
  OutU16(hw->io+0xE2,0);		//IntrMitigate: Linux turns it off
  OutU8(hw->io+RTL_9346,0);		//Lock
  InU8(hw->io+RTL_CMD);			//All of that has arrived before we go on
  OutU8(hw->io+RTL_CMD,0x0C);		//Receive and send on
  //Normal gap between frames, unlimited DMA bursts, automatic send FIFO.
  OutU32(hw->io+RTL_TCR,0x03000780);
  //Unlimited DMA bursts, no early receive, our own address and "everyone". No groups.
  OutU32(hw->io+RTL_MAR0+4,0);
  OutU32(hw->io+RTL_MAR0,0);
  OutU32(hw->io+RTL_RCR,0x0000CF0A);
  OutU16(hw->io+RTL_IMR,0);		//No interrupts
  OutU16(hw->io+RTL_ISR,0xFFFF);
}

Bool RTL8168IsOn(CHwDev *hw)
{//Are receive and send still on? 0xFF: the card is gone, nothing we can do here.
  I64 c=InU8(hw->io+RTL_CMD);
  return c==0xFF || c&0x0C==0x0C;
}

Bool RTL8168Start(CHwDev *hw)
{
  I64 i,tries,set,link;
  RTL8168Power(hw);
  RTL8168Stop(hw);
  if (!rtl_rx) {
    //The code heap is below 2 GB. Memory addresses are real addresses in CalicOS.
    rtl_rx=CAllocAligned(RTL_NUM*sizeof(CRtlDesc),0x1000,adam_task->code_heap);
    rtl_tx=CAllocAligned(RTL_NUM*sizeof(CRtlDesc),0x1000,adam_task->code_heap);
    rtl_rx_buf=CAllocAligned(RTL_NUM*RTL_BUF,0x1000,adam_task->code_heap);
    rtl_tx_buf=CAllocAligned(RTL_NUM*RTL_BUF,0x1000,adam_task->code_heap);
  }
  RTL8168Snoop(hw);
  RTL8168Init(hw);
  RTL8168PhyWake(hw);
  RTL8168DMA(hw,TRUE);
  RTL8168HwStart(hw);
  set=InU8(hw->io+RTL_CMD);
  //A real cable can take a few seconds to agree on a speed.
  for (i=0;i<3000 && !(InU8(hw->io+RTL_PHYSTAT)&2);i++)
    Sleep(1);
  if (i==3000) {//Still nothing: page 0, power up, agree again
    RTL8168PhyWrite(hw,0x1F,0);
    RTL8168PhyWrite(hw,0,0x1200);
    for (i=0;i<8000 && !(InU8(hw->io+RTL_PHYSTAT)&2);i++)
      Sleep(1);
    i+=3000;
  }
  Sleep(20);
  link=InU8(hw->io+RTL_CMD);
  //Seen on the HP after Linux: with the link up, receive and send were off again.
  for (tries=0;tries<3 && InU8(hw->io+RTL_PHYSTAT)&2 && !RTL8168IsOn(hw);tries++) {
    RTL8168HwStart(hw);
    Sleep(20);
  }
  StrPrint(rtl_diag,"io %X TCR %08X CMD %02X PHYSTAT %02X BMCR %04X BMSR %04X wait %d ms; "
	"found PM %04X BMCR %04X; CMD set %02X, with link %02X, %d more starts, reset ok %d",
	hw->io,InU32(hw->io+RTL_TCR),InU8(hw->io+RTL_CMD),InU8(hw->io+RTL_PHYSTAT),
	RTL8168PhyRead(hw,0),RTL8168PhyRead(hw,1),i,
	rtl_pmcsr&0xFFFF,rtl_bmcr&0xFFFF,set,link,tries,rtl_reset_ok);
  if (!(InU8(hw->io+RTL_PHYSTAT)&2)) {	//No cable
    RTL8168Stop(hw);
    return FALSE;
  }
  rtl_lost=0;
  rtl_check_at=cnts.jiffies+JIFFY_FREQ;
  return TRUE;
}

Bool RTL8168Send(CHwDev *hw,U8 *buf,I64 size)
{//Send one frame. FALSE if it can't be sent or the chip still owns this entry.
  CRtlDesc *t=&rtl_tx[rtl_tx_pos];
  U8 *b=rtl_tx_buf+rtl_tx_pos*RTL_BUF;
  I64 eor;
  RTL8168Flush(t,sizeof(CRtlDesc));
  eor=t->opts1&RTL_EOR;
  if (size<14 || size>RTL_FRAME_MAX || t->opts1&RTL_OWN)
    return FALSE;
  MemCpy(b,buf,size);
  if (size<60) {			//Pad short frames ourselves
    MemSet(b+size,0,60-size);
    size=60;
  }
  RTL8168Flush(b,size);
  t->opts2=0;
  t->opts1=RTL_OWN|RTL_FS|RTL_LS|eor|size;
  RTL8168Flush(t,sizeof(CRtlDesc));
  rtl_tx_pos=(rtl_tx_pos+1)%RTL_NUM;
  OutU8(hw->io+RTL_TPPOLL,0x40);	//Go
  return TRUE;
}

I64 rtl_rx_restarts=0;

U0 RTL8168RxRestart(CHwDev *hw)
{//The chip said "no free entries" (it can stop for good after that on the HP) and we have
//taken everything: receive off, every entry back to the chip from the start, receive on.
  I64 i;
  OutU8(hw->io+RTL_CMD,0x04);		//Send only
  Busy(100);
  for (i=0;i<RTL_NUM;i++) {
    rtl_rx[i].opts2=0;
    rtl_rx[i].opts1=RTL_OWN|RTL_BUF;
  }
  rtl_rx[RTL_NUM-1].opts1|=RTL_EOR;
  RTL8168Flush(rtl_rx,RTL_NUM*sizeof(CRtlDesc));
  rtl_rx_pos=0;
  OutU32(hw->io+RTL_RDSAR+4,rtl_rx(I64)>>32);
  OutU32(hw->io+RTL_RDSAR,rtl_rx(I64)&0xFFFFFFFF);
  OutU8(hw->io+RTL_CMD,0x0C);
  rtl_rx_restarts++;
}

Bool RTL8168Check(CHwDev *hw)
{//Once a second: did the card switch receive and send off by itself? Then start it again.
//TRUE if it was started again. After 10 times in a row without success: once a minute.
  rtl_check_at=cnts.jiffies+JIFFY_FREQ;
  if (!(InU8(hw->io+RTL_PHYSTAT)&2))	//No cable. Look again when it is back.
    return FALSE;
  if (RTL8168IsOn(hw)) {
    rtl_lost=0;
    return FALSE;
  }
  RTL8168HwStart(hw);
  rtl_rescues++;
  if (++rtl_lost>=10)
    rtl_check_at=cnts.jiffies+60*JIFFY_FREQ;
  return TRUE;
}

I64 RTL8168Recv(CHwDev *hw,U8 *dst,I64 max)
{//Collect one frame. Returns its size, 0 if none is waiting, or -1 if one was thrown away.
  CRtlDesc *r=&rtl_rx[rtl_rx_pos];
  I64 j,len2,res=-1,o,len,isr;
  if (cnts.jiffies>=rtl_check_at && RTL8168Check(hw))
    return 0;
  isr=InU16(hw->io+RTL_ISR);		//Read once. Check and use the same value.
  RTL8168Flush(r,sizeof(CRtlDesc));
  o=r->opts1;
  if (isr) {				//Acknowledge, as Linux does, so nothing stays latched
    rtl_isr_seen|=isr;
    OutU16(hw->io+RTL_ISR,isr);
  }
  if (o&RTL_OWN) {
    if (isr&0x10)			//No free entries, and we have caught up
      RTL8168RxRestart(hw);
    return 0;
  }
  len=(o&0x3FFF)-4;			//The chip counts the 4 check bytes
  RTL8168Flush(rtl_rx_buf+rtl_rx_pos*RTL_BUF,RTL_BUF);
  if (rtl_dump_n<8) {
    len2=0;
    while (len2<RTL_BUF && !rtl_rx_buf[rtl_rx_pos*RTL_BUF+len2])
      len2++;
    CatPrint(rtl_dump,"    #%d %08X data@%d:",rtl_rx_pos,o,len2);
    for (j=0;j<30;j++)
      CatPrint(rtl_dump,"%02X",rtl_rx_buf[rtl_rx_pos*RTL_BUF+j]);
    CatPrint(rtl_dump,"\n");
    rtl_dump_n++;
  }
  if (o&RTL_FS && o&RTL_LS && !(o&RTL_RX_ERR) &&
	len>=14 && len<=RTL_FRAME_MAX && len<=max) {
    MemCpy(dst,rtl_rx_buf+rtl_rx_pos*RTL_BUF,len);
    res=len;
    rtl_rx_got++;
  }
  r->opts2=0;
  r->opts1=RTL_OWN|o&RTL_EOR|RTL_BUF;	//Give this buffer back to the chip
  RTL8168Flush(r,sizeof(CRtlDesc));
  rtl_rx_pos=(rtl_rx_pos+1)%RTL_NUM;
  return res;
}

U0 RTL8168Live(CHwDev *hw,U8 *st)
{//For the boot log: is sending working? Entries the chip still owns, interrupt status.
  I64 i,own=0,rown=0;
  if (rtl_rx) {
    RTL8168Flush(rtl_rx,RTL_NUM*sizeof(CRtlDesc));
    RTL8168Flush(rtl_tx,RTL_NUM*sizeof(CRtlDesc));
    RTL8168Flush(rtl_rx_buf,RTL_NUM*RTL_BUF);
  }
  for (i=0;i<RTL_NUM;i++) {
    if (rtl_tx && rtl_tx[i].opts1&RTL_OWN)
      own++;
    if (rtl_rx && rtl_rx[i].opts1&RTL_OWN)
      rown++;
  }
  StrPrint(st,"PCIe DevCtl %04X->%04X LinkCtl %04X->%04X; MISC %08X; %s; ISR now %04X ever %04X MCU %02X CMD %02X PHYSTAT %02X RCR %08X; "
	"send pos %d, %d owned by chip; receive pos %d (%08X), %d owned by chip, %d good, %d restarts, %d rescues",
	rtl_devctl,rtl_devctl2,rtl_linkctl&0xFFFF,rtl_linkctl2&0xFFFF,InU32(hw->io+RTL_MISC),rtl_ep_note,InU16(hw->io+RTL_ISR),rtl_isr_seen,InU8(hw->io+RTL_MCU),InU8(hw->io+RTL_CMD),
	InU8(hw->io+RTL_PHYSTAT),InU32(hw->io+RTL_RCR),rtl_tx_pos,own,rtl_rx_pos,
	rtl_rx[rtl_rx_pos].opts1,rown,rtl_rx_got,rtl_rx_restarts,rtl_rescues);
  CatPrint(st,"\n  slots with data:");
  for (i=0;i<RTL_NUM;i++) {
    for (rown=0;rown<64 && !rtl_rx_buf[i*RTL_BUF+rown];rown++);
    if (rown<64)
      CatPrint(st," %d",i);
  }
}

U0 RTL8168Status(CHwDev *hw,U8 *st)
{//For the Hardware window.
  if (InU8(hw->io+RTL_PHYSTAT)&2)
    StrPrint(st,"%s, cable connected",hw->note);
  else
    StrPrint(st,"%s, no cable",hw->note);
}

U0 RTL8168Add(I64 dev_id)
{
  CHwDriver *d=HwDriverAdd("RTL8168",HW_BUS_PCI,&RTL8168Probe,0x10EC,dev_id);
  d->net_start=&RTL8168Start;
  d->net_stop=&RTL8168Stop;
  d->net_send=&RTL8168Send;
  d->net_recv=&RTL8168Recv;
  d->status=&RTL8168Status;
}
RTL8168Add(0x8168);	//RTL8111/8168 family, including the HP's RTL8168ep

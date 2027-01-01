//HdaLook.HC - what the HD Audio card is doing. It only reads: PCI configuration space, the card's
//registers through the driver's own mapping, and the rings and lists that the driver keeps.
//No wait without a limit: it takes about a second. Run it over SSH, it prints to the screen:
//  #include "C:/Temp/HdaLook.HC"
//Needs the driver HDA to be loaded (hda_sd not 0). It may run as often as needed.

U0 HdaLookPci(CHwDev *hw)
{
  I64 i;
  "PCI %04X:%04X command %04X status %04X subsystem %08X\n",hw->vendor,hw->dev_id,
	PCIReadU16(hw->bus,hw->dev,hw->fun,4),PCIReadU16(hw->bus,hw->dev,hw->fun,6),
	PCIReadU32(hw->bus,hw->dev,hw->fun,0x2C);
  "PCI traffic class 44=%02X, coherent 4C=%02X (output) 4D=%02X (input) 4E=%02X (all)\n",
	PCIReadU8(hw->bus,hw->dev,hw->fun,0x44),PCIReadU8(hw->bus,hw->dev,hw->fun,0x4C),
	PCIReadU8(hw->bus,hw->dev,hw->fun,0x4D),PCIReadU8(hw->bus,hw->dev,hw->fun,0x4E);
  for (i=0;i<0x100;i+=4) {
    if (!(i&0x1F)) "PCI %02X:",i;
    " %08X",PCIReadU32(hw->bus,hw->dev,hw->fun,i);
    if ((i&0x1F)==0x1C) "\n";
  }
}

U0 HdaLookRegs()
{
  I64 i;
  "GCAP %04X GCTL %08X STATESTS %04X INTCTL %08X INTSTS %08X SSYNC %08X DPLBASE %08X\n",
	HdaRd16(0),HdaRd32(8),HdaRd16(0xE),HdaRd32(0x20),HdaRd32(0x24),HdaRd32(0x38),HdaRd32(0x70);
  "CORB base %08X %08X WP %04X RP %04X CTL %02X STS %02X SIZE %02X\n",
	HdaRd32(0x40),HdaRd32(0x44),HdaRd16(0x48),HdaRd16(0x4A),HdaRd8(0x4C),HdaRd8(0x4D),HdaRd8(0x4E);
  "RIRB base %08X %08X WP %04X CTL %02X STS %02X SIZE %02X, driver read up to %d\n",
	HdaRd32(0x50),HdaRd32(0x54),HdaRd16(0x58),HdaRd8(0x5C),HdaRd8(0x5D),HdaRd8(0x5E),hda_rirb_rp;
  "Stream at %X: CTL %02X %02X %02X STS %02X CBL %d LVI %d FIFO %d FMT %04X list %08X %08X\n",
	hda_sd-hda_mmio,hda_sd[0],hda_sd[1],hda_sd[2],hda_sd[3],*(hda_sd+8)(U32 *),*(hda_sd+0xC)(U16 *),
	*(hda_sd+0x10)(U16 *),*(hda_sd+0x12)(U16 *),*(hda_sd+0x18)(U32 *),*(hda_sd+0x1C)(U32 *);
  "Our list at %X:",hda_bdl;
  for (i=0;i<2;i++) " [%X, %d bytes, %d]",hda_bdl[i].addr,hda_bdl[i].len,hda_bdl[i].ioc;
  "\nOur buffer at %X\n",hda_buf;
}

U0 HdaLookMoves()
{//Position, link clock and blocks, ten times in half a second
  I64 i;
  "Feeder task: %d (1: alive)\n",hda_task && TaskValidate(hda_task);
  for (i=0;i<10;i++) {
    "%2d: position %6d  clock %08X  blocks %d  STS %02X\n",i,*(hda_sd+4)(U32 *),HdaRd32(0x30),
	  sound_blks,hda_sd[3];
    Sleep(50);
  }
}

U0 HdaLookAnswers()
{//Each command to the codec and its answer, as they still stand in memory. At most 255.
//Command: codec (1 digit), node (2), verb and value (5). Answer: 8 digits, then flags and codec.
  I64 i,n=0;
  for (i=1;i<256;i++)
    if (hda_corb[i] || hda_rirb[i]) {
      "%02X %08X=%08X/%02X",i,hda_corb[i],hda_rirb[i]&0xFFFFFFFF,hda_rirb[i]>>32&0xFF;
      if (++n&3) "  ";
      else "\n";
    }
  "\n%d commands\n",n;
}

U0 HdaLook()
{
  CHwDev *hw;
  for (hw=hw_dev_head.next;hw!=&hw_dev_head;hw=hw->next)
    if (hw->base_code==4 && hw->sub_code==3) {
      HdaLookPci(hw);
      if (hw==sound_dev) "This one is in use\n";
    }
  "Driver says: %s\n",hda_diag;
  if (hda_mmio && hda_sd && hda_bdl) {
    HdaLookRegs;
    HdaLookMoves;
    HdaLookAnswers;
  } else
    "The driver HDA has no stream\n";
  "HDALOOK-END\n";
}
HdaLook;

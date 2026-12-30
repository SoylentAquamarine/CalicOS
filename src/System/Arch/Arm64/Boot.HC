/*Start of an ARM64 image. Include it first: the header must be the first bytes
of the file. The header is the one from the Linux ARM64 boot protocol, because
QEMU's -kernel and most ARM64 boot loaders know it. They load the image at a
multiple of 2 MB plus text_offset and pass the address of the device tree in
X0. Here that is 0x40200000 on QEMU's virt board, whose memory starts at
0x40000000. The memory below the image is the stack.

Start then runs straight on into the first function, BootMain, with its frame
as if it had been called with the device tree as its argument.*/
asm {
	DU32	0x14000010,0;		//B to 0x40
	DU64	0x200000;		//text_offset
	DU64	0x400000;		//Memory needed from there
	DU64	2;			//Little endian, 4 KB pages
	DU64	0,0,0;
	DU32	0x644D5241,0;		//Magic: ARM, 0x64
	DU32	0x10FFFE01;		//ADR X1, 0x40 back
	DU32	0x9100003F;		//MOV SP,X1
	DU32	0xD2A00601;		//MOVZ X1,#0x30,LSL #16
	DU32	0xD5181041;		//MSR CPACR_EL1,X1: allow F64 instructions
	DU32	0xD5033FDF;		//ISB
	DU32	0xD280001E;		//MOVZ X30,#0: nothing to return to
	DU32	0xD10043FF;		//SUB SP,SP,#16
	DU32	0xF90003E0;		//STR X0,[SP]
}

extern U0 Main(U8 *fdt);
extern U0 MmuOn();

U0 BootMain(U8 *fdt)
{
  MmuOn;
  Main(fdt);
  while (TRUE)
    asm {DU32 A64_WFI;}
}

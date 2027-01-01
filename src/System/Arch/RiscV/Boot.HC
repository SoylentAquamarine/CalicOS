/*Start of a RISC-V image. Include it first: the header must be the first bytes
of the file. The header is the one from the Linux RISC-V boot protocol, because
QEMU's -kernel and most RISC-V boot loaders know it. The firmware (OpenSBI)
loads the image 2 MB above the start of memory, 0x80200000 on QEMU's virt
board, and starts it in supervisor mode with the number of the processor in a0
and the address of the device tree in a1.

The firmware itself lies below the image, so the stack is put 2 MB above the
start of the image. An image must stay well below that size.

Start then runs straight on into the first function, BootMain, with its frame
as if it had been called with the device tree as its argument.*/
asm {
	DU32	0x0400006F,0;		//j 64
	DU64	0x200000;		//Load it 2 MB above the start of memory
	DU64	0x400000;		//Memory needed from there
	DU64	0;			//Little endian
	DU32	2,0;			//Header version 0.2
	DU64	0;
	DU64	0x5643534952;		//Magic: RISCV
	DU32	0x05435352,0;		//Magic: RSC, 5
	DU32	0x00200117;		//auipc sp,0x200
	DU32	0x000022B7;		//lui t0,2
	DU32	0x1002A073;		//csrs sstatus,t0
	DU32	0x00000093;		//addi ra,zero,0
	DU32	0xFF010113;		//addi sp,sp,-16
	DU32	0x00B13023;		//sd a1,0(sp)
}

extern U0 Main(U8 *fdt);

U0 BootMain(U8 *fdt)
{//csrs above switches the F64 registers on. ra is 0: nothing to return to.
  Main(fdt);
  while (TRUE)
    asm {DU32 RVW_WFI;}
}

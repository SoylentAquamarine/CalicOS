/*QEMU's virt board: memory map, serial port, power. Addresses from QEMU's
documentation of the board. Another board gets its own file like this one.*/

#define VIRT_UART	0x09000000	//PL011
#define UART_DR		0x00
#define UART_FR		0x18
#define UART_FR_TXFF	0x20	//No room to send
#define PSCI_OFF	0x84000008

U8 mmu_space[0x2000];	//Room for a table of 4096 bytes at a multiple of 4096

U0 SetMair(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_MAIR;}
}

U0 SetTcr(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_TCR;}
}

U0 SetTtbr0(I64 *table)
{
  asm {DU32 A64_ARG0,A64_SET_TTBR0,A64_DSB,A64_TLBI,A64_DSB,A64_ISB;}
}

I64 GetSctlr()
{
  asm {DU32 A64_GET_SCTLR;}
}

U0 SetSctlr(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_SCTLR,A64_ISB;}
}

I64 GetEl()
{
  asm {DU32 A64_GET_EL;}
}

U0 MmuOn()
{/*Every address stays the same. It is needed early: without it all memory
counts as device memory, where a value must lie at a multiple of its size.
Calico C classes are packed, so theirs often don't.
Blocks of 1 GB: the first is devices, the next three are memory.*/
  I64 i,*table=(mmu_space+0xFFF)(I64)&~0xFFF;
  for (i=0;i<512;i++)
    table[i]=0;
  table[0]=0x0060000000000401;		//Device, never run code there
  for (i=1;i<4;i++)
    table[i]=i<<30|0x705;		//Memory, shared between processors
  SetMair(0xFF04);			//0: device, 1: cached memory
  SetTcr(0x200803519);			//39-bit addresses, 4 KB pages
  SetTtbr0(table);
  SetSctlr(GetSctlr|0x1005);		//MMU, data and instruction cache
}

U0 PutChar(U8 ch)
{
  U32 *fr=VIRT_UART+UART_FR,*dr=VIRT_UART+UART_DR;
  while (*fr&UART_FR_TXFF);
  *dr=ch;
}

U0 Psci(I64 what)
{//The firmware's power functions
  asm {DU32 A64_ARG0,A64_HVC;}
}

U0 PowerOff()
{
  Psci(PSCI_OFF);
}

U0 PutS(U8 *st)
{
  while (*st) {
    if (*st=='\n')
      PutChar('\r');
    PutChar(*st++);
  }
}

U0 PutHex(U64 i)
{
  I64 k,d;
  for (k=60;k>=0;k-=4) {
    d=i>>k&15;
    if (d>9)
      PutChar('A'+d-10);
    else
      PutChar('0'+d);
  }
}

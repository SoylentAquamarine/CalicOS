/*QEMU's virt board for RISC-V: serial port and power. The address is from
QEMU's documentation of the board. Another board gets its own file like this
one.*/

#define VIRT_UART	0x10000000	//16550
#define UART_LSR	5		//Line status
#define UART_LSR_THRE	0x20		//Ready for a character

U0 PutChar(U8 ch)
{
  U8 *u=VIRT_UART;
  while (!(u[UART_LSR]&UART_LSR_THRE));
  *u=ch;
}

U0 PowerOff()
{//SBI system reset: a0=0 switch off, a1=0 no reason
  asm {DU32 RVW_A0_ZERO,RVW_A1_ZERO,RVW_A6_ZERO,RVW_SBI_RESET1,RVW_SBI_RESET2,
	RVW_ECALL;}
}

U0 PutS(U8 *st)
{
  while (*st) {
    if (*st=='\n')
      PutChar('\r');
    PutChar(*st++);
  }
}

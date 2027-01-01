//LangTest on x86-64, into a file. tools/tests/riscv_vm.py compares it with
//RISC-V's. After LangX86.HC of the ARM64 port (branch arm64/start).
U8 *tx_buf=MAlloc(0x10000);
I64 tx_len=0;

U0 TPut(U8 ch)
{
  if (tx_len<0x10000)
    tx_buf[tx_len++]=ch;
}

#include "C:/Temp/LangTest"

LangTest;
FileWrite("C:/Temp/LangX86.TXT",tx_buf,tx_len);
Free(tx_buf);;

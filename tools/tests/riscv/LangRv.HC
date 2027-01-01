//LangTest on RISC-V. tools/tests/riscv_vm.py compares it with LangX86.HC.
//After LangArm.HC of the ARM64 port (branch arm64/start).
#include "::/System/Arch/RiscV/Rv.HH"
#include "::/System/Arch/RiscV/Boot"
#include "::/System/Arch/RiscV/Virt"

U0 TPut(U8 ch)
{
  PutChar(ch);
}

#include "C:/Temp/LangTest"

U0 Main(U8 *fdt)
{
  LangTest;
  PowerOff;
}

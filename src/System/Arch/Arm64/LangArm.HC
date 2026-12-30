//LangTest on ARM64. tools/arm64/run.sh compares it with LangX86.HC.
#include "::/System/Arch/Arm64/A64.HH"
#include "::/System/Arch/Arm64/Boot"
#include "::/System/Arch/Arm64/Virt"

U0 TPut(U8 ch)
{
  PutChar(ch);
}

#include "::/System/Arch/Arm64/LangTest"

U0 Main(U8 *fdt)
{
  LangTest;
  PowerOff;
}

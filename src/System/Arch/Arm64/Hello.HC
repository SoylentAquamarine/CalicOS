//The smallest ARM64 program: A64Compile("::/System/Arch/Arm64/Hello","A64.BIN");
#include "::/System/Arch/Arm64/A64.HH"
#include "::/System/Arch/Arm64/Boot"
#include "::/System/Arch/Arm64/Virt"

U0 Main(U8 *fdt)
{
  PutS("Hello from Calico C on ARM64\n");
  PutS("Exception level ");
  PutHex(GetEl>>2);
  PutS("\nDevice tree at ");
  PutHex(fdt);
  PutS("\n");
  PowerOff;
}

/*The first CalicOS program for RISC-V: RvHello; makes C:/Temp/RvHello.IMG
from the text in Hello.TXT with the compiler's RISC-V assembler (RvAsmFile in
::/System/Compiler/RiscV.HC). Start the image on Linux with
  qemu-system-riscv64 -machine virt -bios default -nographic -kernel RvHello.IMG
See docs/riscv/PLAN.md.*/

I64 RvHello(U8 *out="C:/Temp/RvHello.IMG",
	U8 *src="::/System/Arch/RiscV/Hello.TXT")
{//Returns zero on success.
  U8 *s=FileRead(src);
  I64 res=1;
  if (s) {
    res=RvAsmFile(s,out);
    Free(s);
  } else
    PrintErr("No file %s\n",src);
  return res;
}

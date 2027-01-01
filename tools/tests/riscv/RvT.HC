//RvT.HC - the part of tools/tests/riscv_vm.py that runs in CalicOS. It assembles every case of
//C:/Temp/RvCases.TXT with the RISC-V assembler and writes the words to C:/Temp/RvOut.BIN: for
//each case the number of mistakes and the number of words, 32 bits each, then the words.
#include "C:/Temp/RiscV.HC"
#include "C:/Temp/Hello.HC"

U0 RvT()
{
  U8 *all,*s,*e,*out,*o;
  I64 size,errs,cnt,n=0,bad=0;
  U32 *w;
  all=FileRead("C:/Temp/RvCases.TXT",&size);
  if (!all) {
    "RVT no cases\n";
    return;
  }
  out=MAlloc(size*12+0x10000);
  o=out;
  s=all;
  while (*s) {
    e=StrFind("\n====\n",s);
    if (e)
      *e=0;
    errs=RvAsmBuf(s,0x80200000,&w,&cnt,TRUE);
    if (errs)
      bad++;
    *o(I32 *)=errs;
    o+=4;
    *o(I32 *)=cnt;
    o+=4;
    MemCpy(o,w,cnt*4);
    o+=cnt*4;
    Free(w);
    n++;
    if (e)
      s=e+6;
    else
      s+=StrLen(s);
  }
  FileWrite("C:/Temp/RvOut.BIN",out,o-out);
  Free(out);
  Free(all);
  "RVT cases %d refused %d\n",n,bad;
  //What a person sees for a mistake
  RvAsmBuf("nop\naddi a0,a0,5000\n j nowhere\n",0,&w,&cnt);
  "RVT hello %d\n",RvHello("C:/Temp/RvHello.IMG","C:/Temp/Hello.TXT");
  "RVT end\n";
}

RvT;

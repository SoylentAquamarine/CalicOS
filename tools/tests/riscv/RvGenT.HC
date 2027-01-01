//RvGenT.HC - tools/tests/riscv_vm.py runs it in CalicOS after RvT.HC. It makes a small program
//with the pieces of the code generator (Compiler/RiscVGen.HC) and writes it to C:/Temp/RvGen.IMG.
//The test then runs the image in tools/riscv/rvsim.py and looks at the registers.
#include "C:/Temp/RiscVGen.HC"

U0 RvGenProg(CRv *rv,I64 *lb)
{
  RvLi(rv,RVR_SP,0x80300000);
  RvLi(rv,9,1000);			//s1
  RvLi(rv,18,7);			//s2
  RvInt(rv,IC_MUL,FALSE,19,9,18);	//s3=7000
  RvAddImm(rv,19,19,100000);		//s3=107000=0x1A1F8, through t0
  RvExt(rv,RT_U8,20,19);		//s4=248
  RvExt(rv,RT_I8,21,19);		//s5=-8
  RvExt(rv,RT_U16,22,19);		//s6=41464
  RvExt(rv,RT_I16,23,19);		//s7=-24072
  RvMem(rv,TRUE,RT_I32,19,RVR_SP,-4000);	//A far store, through t0
  RvMem(rv,FALSE,RT_U8,24,RVR_SP,-3999);	//s8=0xA1
  RvSet(rv,RVC_LT,25,21,20);		//s9=1: -8<248
  RvSet(rv,RVC_GEU,26,21,20);		//s10=1: as unsigned -8 is large
  RvBranch(rv,RVC_NE,25,26,lb[0]);	//Not taken
  RvCall(rv,lb[1]);
  lb[0]=RvHere(rv);
  RvLi(rv,17,0x53525354);		//SBI: switch off
  RvLi(rv,16,0);
  RvLi(rv,10,0);
  RvLi(rv,11,0);
  RvOp(rv,0x73);
  lb[1]=RvHere(rv);
  RvEnter(rv,32,2);
  RvLi(rv,9,5);
  RvLi(rv,18,6);
  RvInt(rv,IC_ADD,FALSE,27,9,18);	//s11=11; s1 and s2 come back as they were
  RvLeave(rv,32,2);
}

U0 RvGenT()
{
  CRv *rv=CAlloc(sizeof(CRv));
  I64 lb[2],n;
  lb[0]=lb[1]=0;
  rv->base=0x80200000;
  rv->max_cnt=64;
  rv->buf=MAlloc(rv->max_cnt*sizeof(U32));
  RvGenProg(rv,lb);
  n=rv->cnt;
  rv->cnt=0;
  rv->final=TRUE;
  RvGenProg(rv,lb);
  "RVT gen %d %d\n",rv->errs,rv->cnt-n;
  if (!rv->errs && rv->cnt==n)
    FileWrite("C:/Temp/RvGen.IMG",rv->buf,rv->cnt*4);
  Free(rv->buf);
  Free(rv);
}

RvGenT;

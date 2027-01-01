/*RISC-V code generator, first layer: the pieces RvFun will be made of. See
docs/riscv/BACKEND.md. Each writes a few instructions into a CRv (RiscV.HC):
moving and adding, cutting a value to its type, loads and stores, whole-number
arithmetic, comparisons as a value and as a branch, calls, and the frame of a
function. They are the RISC-V twins of A64Mov, A64AddImm, A64Ext, A64Mem,
A64Int, A64Branch, A64Enter and A64Leave of the ARM64 back end.

Not part of the compiler yet: Compiler.PRJ doesn't include this file, so it
changes nothing in what is built. Include it after RiscV.HC to try it.

t0 (x5) is the work register of these pieces. A mistake (a target too far,
a type that can't be loaded) is counted in rv->errs with rv->why set.*/

//Comparisons: the number is funct3 of the branch; the opposite is number^1
#define RVC_EQ		0
#define RVC_NE		1
#define RVC_LT		4
#define RVC_GE		5
#define RVC_LTU		6
#define RVC_GEU		7

#define RV_ADD		0x00000033
#define RV_SUB		0x40000033
#define RV_SLL		0x00001033
#define RV_SLT		0x00002033
#define RV_SLTU		0x00003033
#define RV_XOR		0x00004033
#define RV_SRL		0x00005033
#define RV_SRA		0x40005033
#define RV_OR		0x00006033
#define RV_AND		0x00007033
#define RV_MUL		0x02000033
#define RV_DIV		0x02004033
#define RV_DIVU		0x02005033
#define RV_REM		0x02006033
#define RV_REMU		0x02007033
#define RV_SLTIU	0x00003013
#define RV_XORI		0x00004013
#define RV_ANDI		0x00007013
#define RV_SRLI		0x00005013
#define RV_SRAI		0x40005013
#define RV_LOAD		0x00000003
#define RV_STORE	0x00000023
#define RV_BRANCH	0x00000063
#define RV_STK_REGS	11	//s1 to s11

U0 RvBad(CRv *rv,U8 *why)
{
  rv->errs++;
  rv->why=why;
}

I64 RvSReg(I64 n)
{//The register of the value at depth n of the expression stack: s1, then
//s2 to s11, which are x9 and x18 to x27. -1: too deep.
  if (!n)
    return 9;
  if (n<0 || n>=RV_STK_REGS)
    return -1;
  return 17+n;
}

U0 RvR3(CRv *rv,I64 w,I64 rd,I64 rs1,I64 rs2=0)
{//The usual places of three registers
  RvOp(rv,w|rd<<7|rs1<<15|rs2<<20);
}

U0 RvRI(CRv *rv,I64 w,I64 rd,I64 rs1,I64 imm)
{//Two registers and a number of 12 bits; the caller knows it fits
  RvOp(rv,w|(imm&0xFFF)<<20|rd<<7|rs1<<15);
}

U0 RvMov(CRv *rv,I64 rd,I64 rs)
{
  if (rd!=rs)
    RvRI(rv,RV_ADDI,rd,rs,0);
}

U0 RvAddImm(CRv *rv,I64 rd,I64 rs,I64 i)
{//rd=rs+i. Uses t0 for a large i, so rs mustn't be t0 then.
  if (i>=-2048 && i<=2047) {
    if (i || rd!=rs)
      RvRI(rv,RV_ADDI,rd,rs,i);
  } else {
    RvLi(rv,RVR_T0,i);
    RvR3(rv,RV_ADD,rd,rs,RVR_T0);
  }
}

U0 RvExt(CRv *rv,I64 raw,I64 rd,I64 rs)
{//Widen the low part of a register to 64 bits, as its type says
  I64 n=0;
  switch (raw) {
    case RT_U8:
      RvRI(rv,RV_ANDI,rd,rs,0xFF);
      return;
    case RT_I32:
      RvRI(rv,RV_ADDIW,rd,rs,0);
      return;
    case RT_I8:
      n=56;
      break;
    case RT_I16:
    case RT_U16:
      n=48;
      break;
    case RT_U32:
      n=32;
      break;
  }
  if (!n)
    RvMov(rv,rd,rs);
  else {
    RvRI(rv,RV_SLLI,rd,rs,n);
    if (raw&RTF_UNSIGNED)
      RvRI(rv,RV_SRLI,rd,rd,n);
    else
      RvRI(rv,RV_SRAI,rd,rd,n);
  }
}

U0 RvMem(CRv *rv,Bool store,I64 raw,I64 rt,I64 rn,I64 off)
{/*Load rt from rn+off or store it there, with the type's width. A load
widens to 64 bits. Uses t0 for a large off, so rt mustn't be t0 in a store.*/
  I64 size=3;
  if (raw<RT_I8 || raw==RT_F32 || raw==RT_UF32) {
    RvBad(rv,"this type can't be loaded or stored");
    return;
  }
  if (raw<RT_I64)
    size=raw>>1-2;
  if (off<-2048 || off>2047) {
    RvLi(rv,RVR_T0,off);
    RvR3(rv,RV_ADD,RVR_T0,rn,RVR_T0);
    rn=RVR_T0;
    off=0;
  }
  if (store)
    RvOp(rv,RV_STORE|size<<12|(off>>5&0x7F)<<25|(off&31)<<7|rt<<20|rn<<15);
  else {
    if (size<3 && raw&RTF_UNSIGNED)
      size|=4;
    RvRI(rv,RV_LOAD|size<<12,rt,rn,off);
  }
}

U0 RvInt(CRv *rv,I64 code,Bool uns,I64 rd,I64 rn,I64 rm)
{//rd=rn op rm on 64 bits. Dividing by zero gives -1 and no exception.
  switch (code) {
    case IC_SHL: RvR3(rv,RV_SLL,rd,rn,rm); break;
    case IC_SHR:
      if (uns)
	RvR3(rv,RV_SRL,rd,rn,rm);
      else
	RvR3(rv,RV_SRA,rd,rn,rm);
      break;
    case IC_MUL: RvR3(rv,RV_MUL,rd,rn,rm); break;
    case IC_DIV:
      if (uns)
	RvR3(rv,RV_DIVU,rd,rn,rm);
      else
	RvR3(rv,RV_DIV,rd,rn,rm);
      break;
    case IC_MOD:
      if (uns)
	RvR3(rv,RV_REMU,rd,rn,rm);
      else
	RvR3(rv,RV_REM,rd,rn,rm);
      break;
    case IC_AND: RvR3(rv,RV_AND,rd,rn,rm); break;
    case IC_OR:  RvR3(rv,RV_OR,rd,rn,rm); break;
    case IC_XOR: RvR3(rv,RV_XOR,rd,rn,rm); break;
    case IC_ADD: RvR3(rv,RV_ADD,rd,rn,rm); break;
    case IC_SUB: RvR3(rv,RV_SUB,rd,rn,rm); break;
    default: RvBad(rv,"this arithmetic is missing");
  }
}

U0 RvSet(CRv *rv,I64 cond,I64 rd,I64 rs1,I64 rs2)
{//rd=1 if rs1 cond rs2, else 0. rd may be one of them.
  switch (cond) {
    case RVC_EQ:
    case RVC_NE:
      RvR3(rv,RV_XOR,rd,rs1,rs2);
      if (cond==RVC_EQ)
	RvRI(rv,RV_SLTIU,rd,rd,1);
      else
	RvR3(rv,RV_SLTU,rd,RVR_ZERO,rd);
      break;
    case RVC_LT:
    case RVC_GE:
      RvR3(rv,RV_SLT,rd,rs1,rs2);
      break;
    default:
      RvR3(rv,RV_SLTU,rd,rs1,rs2);
  }
  if (cond==RVC_GE || cond==RVC_GEU)
    RvRI(rv,RV_XORI,rd,rd,1);
}

U0 RvJump(CRv *rv,I64 target,I64 rd=RVR_ZERO)
{//jal to an address in the module, 1 MB either way. Before the final pass
//the target isn't known and only the size counts.
  I64 w=RV_JAL|rd<<7;
  if (rv->final) {
    w=RvEncJ(w,target-RvHere(rv));
    if (w<0) {
      RvBad(rv,"a jump is longer than 1 MB");
      w=RV_JAL;
    }
  }
  RvOp(rv,w);
}

U0 RvBranch(CRv *rv,I64 cond,I64 rs1,I64 rs2,I64 target)
{/*Go to target if rs1 cond rs2. A branch itself reaches only 4 KB, so this
is the opposite branch over a jal: always two words, whatever the distance.*/
  RvOp(rv,RV_BRANCH|(cond^1)<<12|rs1<<15|rs2<<20|8<<7);
  RvJump(rv,target);
}

U0 RvCall(CRv *rv,I64 target)
{//Call an address in the module: auipc and jalr, 2 GB either way
  I64 w=RV_AUIPC|RVR_RA<<7,w2=RV_JALR|RVR_RA<<15|RVR_RA<<7;
  if (rv->final) {
    w=RvEncPair(w,w2,target-RvHere(rv),&w2);
    if (w<0) {
      RvBad(rv,"a call is longer than 2 GB");
      w=RV_AUIPC;
    }
  }
  RvOp(rv,w);
  RvOp(rv,w2);
}

U0 RvCallReg(CRv *rv,I64 r)
{//Call the address in a register
  RvOp(rv,RV_JALR|RVR_RA<<7|r<<15);
}

U0 RvEnter(CRv *rv,I64 frame,I64 saved)
{/*Start of a function. Afterwards: s0+16+8*i is argument i, s0+8 the return
address, s0 the caller's s0, as on x86-64 from RBP. frame: bytes below s0, a
multiple of 16, with room for the saved registers at its low end.*/
  I64 i;
  RvRI(rv,RV_ADDI,RVR_SP,RVR_SP,-16);
  RvMem(rv,TRUE,RT_I64,RVR_RA,RVR_SP,8);
  RvMem(rv,TRUE,RT_I64,RVR_S0,RVR_SP,0);
  RvMov(rv,RVR_S0,RVR_SP);
  RvAddImm(rv,RVR_SP,RVR_SP,-frame);
  for (i=0;i<saved;i++)
    RvMem(rv,TRUE,RT_I64,RvSReg(i),RVR_SP,i*8);
}

U0 RvLeave(CRv *rv,I64 frame,I64 saved)
{//End of a function. sp may be lower than at RvEnter's end.
  I64 i;
  if (saved)
    RvAddImm(rv,RVR_SP,RVR_S0,-frame);
  for (i=0;i<saved;i++)
    RvMem(rv,FALSE,RT_I64,RvSReg(i),RVR_SP,i*8);
  RvMov(rv,RVR_SP,RVR_S0);
  RvMem(rv,FALSE,RT_I64,RVR_S0,RVR_SP,0);
  RvMem(rv,FALSE,RT_I64,RVR_RA,RVR_SP,8);
  RvRI(rv,RV_ADDI,RVR_SP,RVR_SP,16);
  RvOp(rv,RV_JALR|RVR_RA<<15);
}

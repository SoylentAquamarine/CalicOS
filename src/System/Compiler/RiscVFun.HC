/*RISC-V code generator, second layer: RvFun makes one function from the
intermediate code, as A64Fun of the ARM64 back end does. See
docs/riscv/BACKEND.md. It takes the code after OptPass012 has run twice, walks
it three times (how many registers, how long, final) and stores the words in
the module.

Not part of the compiler yet: Compiler.PRJ doesn't include this file and no
shared compiler file calls it. tools/tests/riscv/RvDrive.HC drives it for the
tests. Include it after RiscV.HC and RiscVGen.HC.

Registers: s1 to s11 hold the expression, s0 is the frame, tp the task (Fs).
a0 is the result. a1 to a5, t1 and t2 are work registers of one intermediate
code; t0 belongs to the pieces in RiscVGen.HC. F64 values live in ordinary
registers and go through ft0 to ft3 for arithmetic, as on ARM64.

Rules that must hold here (the reading review of the x86 compiler, 1 January
2027, found them broken there):
- A small variable is loaded and stored with its own width and nothing
  beside it is touched, also for |=, &= and ^= with one bit.
- Arithmetic is always on 64 bits. A value loaded from a small variable is
  widened with its sign first, so a bit outside the variable tests right.
- The result of = and of op= is the whole value, also what doesn't fit into
  the variable (Calico C 0.14). ++b and --b give what is in the variable.
- A shift by a constant is by that constant, 0 too.
- % and %= of signed values are the remainder, never a mask.
- f++ and f-- give the old value.*/

#define RVR_T1		6
#define RVR_T2		7
#define RVR_A1		11
#define RVR_A2		12
#define RVR_A3		13
#define RVR_A4		14
#define RVR_A5		15

//After each: the instruction with all registers 0, which test_riscv.py
//assembles again to check the number.
#define RVF_TO_D	0xF2000053	//fmv.d.x f0,x0
#define RVF_FROM_D	0xE2000053	//fmv.x.d x0,f0
#define RVF_ADD		0x02007053	//fadd.d f0,f0,f0
#define RVF_SUB		0x0A007053	//fsub.d f0,f0,f0
#define RVF_MUL		0x12007053	//fmul.d f0,f0,f0
#define RVF_DIV		0x1A007053	//fdiv.d f0,f0,f0
#define RVF_SQRT	0x5A007053	//fsqrt.d f0,f0
#define RVF_SGNJ	0x22000053	//fsgnj.d f0,f0,f0
#define RVF_SGNJN	0x22001053	//fsgnjn.d f0,f0,f0
#define RVF_SGNJX	0x22002053	//fsgnjx.d f0,f0,f0
#define RVF_LE		0xA2000053	//fle.d x0,f0,f0
#define RVF_LT		0xA2001053	//flt.d x0,f0,f0
#define RVF_TO_I	0xC2201053	//fcvt.l.d x0,f0,rtz
#define RVF_FROM_I	0xD2207053	//fcvt.d.l f0,x0
#define RVF_NMSUB	0x0200704B	//fnmsub.d f0,f0,f0,f0
#define RVA_LR_W	0x1600202F	//lr.w.aqrl x0,(x0)
#define RVA_SC_W	0x1E00202F	//sc.w.aqrl x0,x0,(x0)
#define RVA_XOR_W	0x2600202F	//amoxor.w.aqrl x0,x0,(x0)
#define RVA_OR_W	0x4600202F	//amoor.w.aqrl x0,x0,(x0)
#define RVA_AND_W	0x6600202F	//amoand.w.aqrl x0,x0,(x0)
#define RV_RDTIME	0xC0102573	//rdtime x10
#define RV_GET_SSTATUS	0x10002573	//csrr x10,sstatus
#define RV_SET_SSTATUS	0x10001073	//csrw sstatus,x0
#define RV_SLLR		0x00001033	//sll x0,x0,x0
#define RV_SRLR		0x00005033	//srl x0,x0,x0

U0 RvCheck(CRvGen *g)
{//Stop the compiler if a piece counted a mistake
  if (g->rv->errs) {
    PrintErr("RISC-V: %s\n",g->rv->why);
    LexExcept(g->cc,"RISC-V code generator at ");
  }
}

U0 RvStop(CRvGen *g,U8 *why)
{
  RvBad(g->rv,why);
  RvCheck(g);
}

U0 RvAdr(CRvGen *g,I64 rd,I64 target)
{/*The address of a place in the module: auipc and addi, 2 GB either way.
Only the distance counts, so nothing needs patching when the module is
loaded.*/
  CRv *rv=g->rv;
  I64 w=RV_AUIPC|rd<<7,w2=RV_ADDI|rd<<15|rd<<7;
  if (rv->final) {
    w=RvEncPair(w,w2,target-RvHere(rv),&w2);
    if (w<0) {
      RvBad(rv,"an address is further than 2 GB");
      w=RV_AUIPC;
    }
  }
  RvOp(rv,w);
  RvOp(rv,w2);
}

I64 RvLabelAddr(CRvGen *g,CCodeMisc *lb)
{
  lb=OptLabelFwd(lb);
  if (g->rv->final && lb->addr==INVALID_PTR)
    RvBad(g->rv,"a label has no place");
  return lb->addr;
}

U0 RvLabelJump(CRvGen *g,CCodeMisc *lb)
{
  RvJump(g->rv,RvLabelAddr(g,lb));
}

U0 RvLabelBranch(CRvGen *g,I64 cond,I64 rs1,I64 rs2,CCodeMisc *lb)
{
  RvBranch(g->rv,cond,rs1,rs2,RvLabelAddr(g,lb));
}

U0 RvOver(CRv *rv,I64 cond,I64 rs1,I64 rs2,I64 n=1)
{//If rs1 cond rs2, jump over the next n instructions
  RvOp(rv,RvEncB(RV_BRANCH|cond<<12|rs1<<15|rs2<<20,(n+1)*4));
}

U0 RvBack(CRv *rv,I64 cond,I64 rs1,I64 rs2,I64 loop)
{//If rs1 cond rs2, go back to instruction number loop of this function
  RvOp(rv,RvEncB(RV_BRANCH|cond<<12|rs1<<15|rs2<<20,(loop-rv->cnt)*4));
}

//**** F64

U0 RvToD(CRv *rv,I64 d,I64 r)
{//F64 values live in ordinary registers, as on x86-64
  RvOp(rv,RVF_TO_D|r<<15|d<<7);
}

U0 RvFromD(CRv *rv,I64 r,I64 d)
{
  RvOp(rv,RVF_FROM_D|d<<15|r<<7);
}

U0 RvF3(CRv *rv,I64 w,I64 rd,I64 rs1,I64 rs2=0)
{
  RvOp(rv,w|rd<<7|rs1<<15|rs2<<20);
}

U0 RvFlt(CRvGen *g,I64 code)
{/*ft0=ft0 op ft1. MOD uses ft2, ft3 and t1. It is the rest of a division cut
towards zero and has the sign of the first number, also when it is zero, as on
x86-64. It is wrong when the quotient doesn't fit into 63 bits.*/
  CRv *rv=g->rv;
  switch (code) {
    case IC_MUL: RvF3(rv,RVF_MUL,0,0,1); break;
    case IC_DIV: RvF3(rv,RVF_DIV,0,0,1); break;
    case IC_ADD: RvF3(rv,RVF_ADD,0,0,1); break;
    case IC_SUB: RvF3(rv,RVF_SUB,0,0,1); break;
    case IC_MOD:
      RvF3(rv,RVF_SGNJ,3,0,0);
      RvF3(rv,RVF_DIV,2,0,1);
      RvF3(rv,RVF_TO_I,RVR_T1,2);
      RvF3(rv,RVF_FROM_I,2,RVR_T1);
      RvOp(rv,RVF_NMSUB|0<<27|1<<20|2<<15|0<<7); //ft0=ft0-ft2*ft1
      RvF3(rv,RVF_SGNJ,0,0,3);
      break;
    default: RvStop(g,"this F64 arithmetic is missing");
  }
}

Bool RvIsF64(CIntermediateCode *ic)
{
  if (ic->ic_flags&ICF_USE_F64)
    return TRUE;
  return CmpRawType(ic->ic_class)==RT_F64;
}

Bool RvUns(CIntermediateCode *ic)
{
  if (ic->ic_flags&ICF_USE_UNSIGNED)
    return TRUE;
  return ToBool(ic->ic_class->raw_type&RTF_UNSIGNED);
}

//**** Arithmetic

U0 RvBinary(CRvGen *g,CIntermediateCode *ic)
{
  CRv *rv=g->rv;
  I64 i=g->top-2,code=ic->ic_code,rn,rm;
  CRvVal *v1,*v2;
  Bool done=FALSE;
  if (i<0) {
    RvStop(g,"the expression stack is empty");
    return;
  }
  v1=&g->v[i];
  v2=v1+1;
  if (RvIsF64(ic) && (code==IC_ADD || IC_MUL<=code<=IC_MOD || code==IC_SUB)) {
    RvToD(rv,0,RvValReg(g,i));
    RvToD(rv,1,RvValReg(g,i+1));
    RvFlt(g,code);
    RvFromD(rv,RvHome(g,i),0);
    done=TRUE;
  } else if (code==IC_ADD || code==IC_SUB) {
    if (code==IC_ADD && v1->kind==RVV_IMM) {
      if (v2->kind==RVV_FP) {
	v1->kind=RVV_FP;
	v1->val+=v2->val;
	done=TRUE;
      } else if (v2->kind==RVV_REG) {
	RvAddImm(rv,RvHome(g,i),RvValReg(g,i+1),v1->val);
	v1->kind=RVV_REG;
	done=TRUE;
      }
    } else if (v2->kind==RVV_IMM && v2->val!=I64_MIN) {
      if (code==IC_SUB)
	v2->val=-v2->val;
      if (v1->kind==RVV_FP)
	v1->val+=v2->val;
      else {
	rn=RvValReg(g,i);
	RvAddImm(rv,rn,rn,v2->val);
      }
      done=TRUE;
    }
  }
  if (!done) {
    rn=RvValReg(g,i);
    rm=RvValReg(g,i+1);
    RvInt(rv,code,RvUns(ic),rn,rn,rm);
  }
  RvDrop(g,1);
}

U0 RvShiftConst(CRvGen *g,CIntermediateCode *ic)
{//By the constant as it is, 0 too. 64 and more count from 0 again, as on x86-64.
  I64 r=RvValReg(g,g->top-1),s=ic->ic_data&63;
  if (ic->ic_code==IC_SHL_CONST)
    RvRI(g->rv,RV_SLLI,r,r,s);
  else if (RvUns(ic))
    RvRI(g->rv,RV_SRLI,r,r,s);
  else
    RvRI(g->rv,RV_SRAI,r,r,s);
}

I64 RvCmp(CRvGen *g,CIntermediateCode *ic,I64 op,I64 *_r1,I64 *_r2)
{/*Compare the top two values. Returns the condition, and in *_r1 and *_r2
the two registers it is about. op is 0 to 5, in the order of IC_EQU_EQU. As on
x86-64, == and != of F64 compare the bits. The others of F64 are false when one
side is not a number. Uses t1.*/
  CRv *rv=g->rv;
  I64 i=g->top-2,rn,rm,w,cond;
  Bool keep=FALSE,flt=FALSE;
  if (ic->ic_flags&ICF_PUSH_CMP || IC_BR_EQU_EQU2<=ic->ic_code<=IC_BR_LESS_EQU2)
    keep=TRUE;
  if (ic->ic_flags&ICF_USE_F64 && op>=2)
    flt=TRUE;
  rn=RvValReg(g,i);
  if (keep || flt)
    rm=RvValReg(g,i+1);
  else
    rm=RvValZ(g,i+1);
  if (keep)
    g->cmp_r=rm;
  if (flt) {
    RvToD(rv,0,rn);
    RvToD(rv,1,rm);
    switch (op) {
      case 2: w=RVF_LT|0<<15|1<<20; break;
      case 3: w=RVF_LE|1<<15|0<<20; break;
      case 4: w=RVF_LT|1<<15|0<<20; break;
      default: w=RVF_LE|0<<15|1<<20;
    }
    RvOp(rv,w|RVR_T1<<7);
    *_r1=RVR_T1;
    *_r2=RVR_ZERO;
    return RVC_NE;
  }
  *_r1=rn;
  *_r2=rm;
  switch (op) {
    case 0: return RVC_EQ;
    case 1: return RVC_NE;
    case 2: cond=RVC_LT; break;
    case 3: cond=RVC_GE; break;
    case 4:
      cond=RVC_LT;
      *_r1=rm;
      *_r2=rn;
      break;
    default:
      cond=RVC_GE;
      *_r1=rm;
      *_r2=rn;
  }
  if (ic->ic_flags&ICF_USE_UNSIGNED)
    cond+=2;
  return cond;
}

U0 RvBool(CRvGen *g,I64 code)
{//&&, || and ^^ as a value. Both sides have run already, as on x86-64.
  CRv *rv=g->rv;
  I64 i=g->top-2,rn=RvValReg(g,i),rm=RvValReg(g,i+1);
  RvR3(rv,RV_SLTU,RVR_A1,RVR_ZERO,rn);
  RvR3(rv,RV_SLTU,RVR_A2,RVR_ZERO,rm);
  switch (code) {
    case IC_AND_AND: RvR3(rv,RV_AND,rn,RVR_A1,RVR_A2); break;
    case IC_OR_OR:   RvR3(rv,RV_OR,rn,RVR_A1,RVR_A2); break;
    default:	     RvR3(rv,RV_XOR,rn,RVR_A1,RVR_A2);
  }
  RvDrop(g,1);
}

//**** Changing memory

I64 RvStepSize(CHashClass *c)
{//How much ++ adds
  if (c->ptr_stars_cnt)
    return (c-1)->size;
  return 1;
}

U0 RvChange(CRvGen *g,CIntermediateCode *ic,I64 i,I64 code,I64 step,Bool post)
{/*Value i is an address. *address op= value i+1, or += step when code is 0.
The result, before or after the change, replaces value i. The variable is read
and written with its own width. Uses a1 to a4.
With lock: only for variables of 4 or 8 bytes, at a multiple of their size.*/
  CRv *rv=g->rv;
  CHashClass *c=OptClassFwd(ic->ic_class);
  I64 raw=c->raw_type,off,rn,rval=0,loop=0,wide=0;
  Bool lock=ToBool(ic->ic_flags&ICF_LOCK),flt=FALSE;
  if (raw==RT_F64)
    flt=TRUE;
  else if (code && ic->ic_flags&ICF_USE_F64)
    flt=TRUE;
  if (code)
    rval=RvValReg(g,i+1);
  rn=RvValAddr(g,i,&off);
  if (lock) {
    if (raw>=RT_I64)
      wide=0x1000;	//lr.d and sc.d
    else if (raw<RT_I32) {
      RvStop(g,"lock on a variable of 1 or 2 bytes is not there yet");
      return;
    }
    RvAddImm(rv,RVR_A3,rn,off);
    loop=rv->cnt;
    RvOp(rv,RVA_LR_W|wide|RVR_A1<<7|RVR_A3<<15);
    if (raw==RT_U32)
      RvExt(rv,raw,RVR_A1,RVR_A1);
  } else
    RvMem(rv,FALSE,raw,RVR_A1,rn,off);
  if (flt) {
    if (raw==RT_F64)
      RvToD(rv,0,RVR_A1);
    else
      RvF3(rv,RVF_FROM_I,0,RVR_A1);
    if (code)
      RvToD(rv,1,rval);
    else {
      RvRI(rv,RV_ADDI,RVR_A2,RVR_ZERO,1);
      RvF3(rv,RVF_FROM_I,1,RVR_A2);	//1.0
      if (step<0)
	code=IC_SUB;
      else
	code=IC_ADD;
    }
    RvFlt(g,code);
    if (raw==RT_F64)
      RvFromD(rv,RVR_A2,0);
    else
      RvF3(rv,RVF_TO_I,RVR_A2,0);
  } else if (code)
    RvInt(rv,code,RvUns(ic),RVR_A2,RVR_A1,rval);
  else
    RvAddImm(rv,RVR_A2,RVR_A1,step);
  if (lock) {
    RvOp(rv,RVA_SC_W|wide|RVR_A4<<7|RVR_A3<<15|RVR_A2<<20);
    RvBack(rv,RVC_NE,RVR_A4,RVR_ZERO,loop);
  } else
    RvMem(rv,TRUE,raw,RVR_A2,rn,off);
  if (post)
    RvValRes(g,i,RVR_A1);
  else if (code)	//Calico C 0.14: the whole value, also what doesn't fit
    RvValRes(g,i,RVR_A2);
  else {		//++b and --b: what is in the variable afterwards
    RvExt(rv,raw,RvHome(g,i),RVR_A2);
    g->v[i].kind=RVV_REG;
  }
}

U0 RvPtrStep(CRvGen *g,I64 i,I64 step,I64 raw,Bool store,I64 rval)
{//*p++ : value i is the address of p. Uses a1 and a2.
  CRv *rv=g->rv;
  I64 off,rn=RvValAddr(g,i,&off);
  RvMem(rv,FALSE,RT_I64,RVR_A1,rn,off);
  RvAddImm(rv,RVR_A2,RVR_A1,step);
  RvMem(rv,TRUE,RT_I64,RVR_A2,rn,off);
  if (store)
    RvMem(rv,TRUE,raw,rval,RVR_A1,0);
  else {
    RvMem(rv,FALSE,raw,RvHome(g,i),RVR_A1,0);
    g->v[i].kind=RVV_REG;
  }
}

U0 RvAssign(CRvGen *g,CIntermediateCode *ic)
{//The value of the assignment is what was assigned, whole (Calico C 0.14).
  CRv *rv=g->rv;
  I64 i=g->top-2,rval,off,rn,step,raw=CmpRawType(ic->ic_class);
  if (i<0) {
    RvStop(g,"the expression stack is empty");
    return;
  }
  rval=RvValZ(g,i+1);
  if (ic->ic_code==IC_ASSIGN) {
    rn=RvValAddr(g,i,&off);
    RvMem(rv,TRUE,raw,rval,rn,off);
  } else {
    step=(ic->t.class2-1)->size;
    if (ic->ic_code==IC_ASSIGN_MM)
      step=-step;
    RvPtrStep(g,i,step,raw,TRUE,rval);
  }
  if (rval==RVR_ZERO) {
    g->v[i].kind=RVV_IMM;
    g->v[i].val=0;
  } else
    RvValRes(g,i,rval);
  RvDrop(g,1);
}

U0 RvBit(CRvGen *g,I64 code,Bool lock)
{/*Bt and its family: a0 is the old bit. Without lock one byte at a time, so
the bit field needs no alignment. With lock: on the 4 bytes at a multiple of 4
that hold the bit, in one instruction. Uses a1 to a5.*/
  CRv *rv=g->rv;
  I64 rp=RvValReg(g,g->top-1),ri=RvValReg(g,g->top-2);
  if (code==IC_BT)
    lock=FALSE;
  RvRI(rv,RV_SRAI,RVR_A1,ri,3);		//a1=address of the byte
  RvR3(rv,RV_ADD,RVR_A1,RVR_A1,rp);
  RvRI(rv,RV_ANDI,RVR_A2,ri,7);		//a2=number of the bit in it
  if (lock) {
    RvRI(rv,RV_ANDI,RVR_A4,RVR_A1,3);
    RvRI(rv,RV_ANDI,RVR_A1,RVR_A1,-4);
    RvRI(rv,RV_SLLI,RVR_A4,RVR_A4,3);
    RvR3(rv,RV_ADD,RVR_A2,RVR_A2,RVR_A4);
  }
  if (code!=IC_BT) {
    RvRI(rv,RV_ADDI,RVR_A5,RVR_ZERO,1);
    RvR3(rv,RV_SLLR,RVR_A5,RVR_A5,RVR_A2);
    if (code==IC_BTR)
      RvRI(rv,RV_XORI,RVR_A5,RVR_A5,-1);
  }
  if (lock) {
    switch (code) {
      case IC_BTS: RvOp(rv,RVA_OR_W|RVR_A3<<7|RVR_A1<<15|RVR_A5<<20); break;
      case IC_BTR: RvOp(rv,RVA_AND_W|RVR_A3<<7|RVR_A1<<15|RVR_A5<<20); break;
      default:	   RvOp(rv,RVA_XOR_W|RVR_A3<<7|RVR_A1<<15|RVR_A5<<20);
    }
  } else {
    RvMem(rv,FALSE,RT_U8,RVR_A3,RVR_A1,0);
    if (code!=IC_BT) {
      switch (code) {
	case IC_BTS: RvR3(rv,RV_OR,RVR_A0,RVR_A3,RVR_A5); break;
	case IC_BTR: RvR3(rv,RV_AND,RVR_A0,RVR_A3,RVR_A5); break;
	default:     RvR3(rv,RV_XOR,RVR_A0,RVR_A3,RVR_A5);
      }
      RvMem(rv,TRUE,RT_U8,RVR_A0,RVR_A1,0);
    }
  }
  RvR3(rv,RV_SRLR,RVR_A0,RVR_A3,RVR_A2);
  RvRI(rv,RV_ANDI,RVR_A0,RVR_A0,1);
  RvDrop(g,2);
}

//**** Functions the compiler makes itself. The arguments were pushed last
//one first.

Bool RvIntern(CRvGen *g,CIntermediateCode *ic)
{//The result is in a0. FALSE: not one of these.
  CRv *rv=g->rv;
  I64 i=g->top-1,code=ic->ic_code,r,r2,raw;
  switch (code) {
    case IC_BT:
    case IC_BTS:
    case IC_BTR:
    case IC_BTC:
      RvBit(g,code,ToBool(ic->ic_flags&ICF_LOCK));
      break;
    case IC_LBTS: RvBit(g,IC_BTS,TRUE); break;
    case IC_LBTR: RvBit(g,IC_BTR,TRUE); break;
    case IC_LBTC: RvBit(g,IC_BTC,TRUE); break;
    case IC_BSF: //-1 for 0. RV64GC has no instruction that counts: a loop.
      r=RvValReg(g,i);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_ZERO,-1);
      RvOver(rv,RVC_EQ,r,RVR_ZERO,7);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_ZERO,0);
      RvRI(rv,RV_ADDI,RVR_A1,r,0);
      RvRI(rv,RV_ANDI,RVR_A2,RVR_A1,1);	//Here again
      RvOver(rv,RVC_NE,RVR_A2,RVR_ZERO,3);
      RvRI(rv,RV_SRLI,RVR_A1,RVR_A1,1);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_A0,1);
      RvOp(rv,RvEncJ(RV_JAL,-16));
      RvDrop(g,1);
      break;
    case IC_BSR: //-1 for 0
      r=RvValReg(g,i);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_ZERO,-1);
      RvRI(rv,RV_ADDI,RVR_A1,r,0);
      RvOver(rv,RVC_EQ,RVR_A1,RVR_ZERO,3);	//Here again
      RvRI(rv,RV_SRLI,RVR_A1,RVR_A1,1);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_A0,1);
      RvOp(rv,RvEncJ(RV_JAL,-12));
      RvDrop(g,1);
      break;
    case IC_STRLEN:
      r=RvValReg(g,i);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_ZERO,0);
      RvR3(rv,RV_ADD,RVR_A1,r,RVR_A0);		//Here again
      RvMem(rv,FALSE,RT_U8,RVR_A1,RVR_A1,0);
      RvOver(rv,RVC_EQ,RVR_A1,RVR_ZERO,2);
      RvRI(rv,RV_ADDI,RVR_A0,RVR_A0,1);
      RvOp(rv,RvEncJ(RV_JAL,-16));
      RvDrop(g,1);
      break;
    case IC_QUE_INIT:
      r=RvValReg(g,i);
      RvMem(rv,TRUE,RT_I64,r,r,0);
      RvMem(rv,TRUE,RT_I64,r,r,8);
      RvDrop(g,1);
      break;
    case IC_QUE_INS:
      r=RvValReg(g,i);			//Entry
      r2=RvValReg(g,i-1);		//Goes after this one
      RvMem(rv,FALSE,RT_I64,RVR_A1,r2,0);
      RvMem(rv,TRUE,RT_I64,r,r2,0);
      RvMem(rv,TRUE,RT_I64,RVR_A1,r,0);
      RvMem(rv,TRUE,RT_I64,r2,r,8);
      RvMem(rv,TRUE,RT_I64,r,RVR_A1,8);
      RvDrop(g,2);
      break;
    case IC_QUE_INS_REV:
      r=RvValReg(g,i);
      r2=RvValReg(g,i-1);		//Goes before this one
      RvMem(rv,FALSE,RT_I64,RVR_A1,r2,8);
      RvMem(rv,TRUE,RT_I64,r,RVR_A1,0);
      RvMem(rv,TRUE,RT_I64,r2,r,0);
      RvMem(rv,TRUE,RT_I64,RVR_A1,r,8);
      RvMem(rv,TRUE,RT_I64,r,r2,8);
      RvDrop(g,2);
      break;
    case IC_QUE_REM:
      r=RvValReg(g,i);
      RvMem(rv,FALSE,RT_I64,RVR_A1,r,0);
      RvMem(rv,FALSE,RT_I64,RVR_A2,r,8);
      RvMem(rv,TRUE,RT_I64,RVR_A1,RVR_A2,0);
      RvMem(rv,TRUE,RT_I64,RVR_A2,RVR_A1,8);
      RvDrop(g,1);
      break;
    case IC_TO_I64:	//Cut towards zero. Too large: the largest number.
      RvToD(rv,0,RvValReg(g,i));
      RvF3(rv,RVF_TO_I,RVR_A0,0);
      RvDrop(g,1);
      break;
    case IC_TO_F64:
      RvF3(rv,RVF_FROM_I,0,RvValReg(g,i));
      RvFromD(rv,RVR_A0,0);
      RvDrop(g,1);
      break;
    case IC_TO_BOOL:
      RvR3(rv,RV_SLTU,RVR_A0,RVR_ZERO,RvValReg(g,i));
      RvDrop(g,1);
      break;
    case IC_TOUPPER:
      r=RvValReg(g,i);
      RvRI(rv,RV_ADDI,RVR_A1,r,-'a');
      RvRI(rv,RV_ADDI,RVR_A0,r,0);
      RvRI(rv,RV_SLTIU,RVR_A1,RVR_A1,26);
      RvOver(rv,RVC_EQ,RVR_A1,RVR_ZERO);
      RvRI(rv,RV_ADDI,RVR_A0,r,-32);
      RvDrop(g,1);
      break;
    case IC_ABS_I64:
      r=RvValReg(g,i);
      RvRI(rv,RV_SRAI,RVR_A1,r,63);
      RvR3(rv,RV_XOR,RVR_A0,r,RVR_A1);
      RvR3(rv,RV_SUB,RVR_A0,RVR_A0,RVR_A1);
      RvDrop(g,1);
      break;
    case IC_SIGN_I64:
      r=RvValReg(g,i);
      RvR3(rv,RV_SLT,RVR_A1,RVR_ZERO,r);
      RvR3(rv,RV_SLT,RVR_A2,r,RVR_ZERO);
      RvR3(rv,RV_SUB,RVR_A0,RVR_A1,RVR_A2);
      RvDrop(g,1);
      break;
    case IC_MIN_I64:
    case IC_MAX_I64:
    case IC_MIN_U64:
    case IC_MAX_U64:
      r=RvValReg(g,i);
      r2=RvValReg(g,i-1);
      RvRI(rv,RV_ADDI,RVR_A0,r,0);
      switch (code) {	//Keep r if ...
	case IC_MIN_I64: RvOver(rv,RVC_GE,r2,r); break;
	case IC_MAX_I64: RvOver(rv,RVC_GE,r,r2); break;
	case IC_MIN_U64: RvOver(rv,RVC_GEU,r2,r); break;
	default:	 RvOver(rv,RVC_GEU,r,r2);
      }
      RvRI(rv,RV_ADDI,RVR_A0,r2,0);
      RvDrop(g,2);
      break;
    case IC_MOD_U64: //ModU64(&q,d): q/=d, returns the rest
      r=RvValReg(g,i);
      r2=RvValReg(g,i-1);
      RvMem(rv,FALSE,RT_U64,RVR_A1,r,0);
      RvR3(rv,RV_DIVU,RVR_A2,RVR_A1,r2);
      RvMem(rv,TRUE,RT_U64,RVR_A2,r,0);
      RvR3(rv,RV_REMU,RVR_A0,RVR_A1,r2);
      RvDrop(g,2);
      break;
    case IC_SQR_I64:
    case IC_SQR_U64:
      r=RvValReg(g,i);
      RvR3(rv,RV_MUL,RVR_A0,r,r);
      RvDrop(g,1);
      break;
    case IC_SWAP_U8:
    case IC_SWAP_U16:
    case IC_SWAP_U32:
    case IC_SWAP_I64:
      switch (code) {
	case IC_SWAP_U8:  raw=RT_U8;  break;
	case IC_SWAP_U16: raw=RT_U16; break;
	case IC_SWAP_U32: raw=RT_U32; break;
	default: raw=RT_I64;
      }
      r=RvValReg(g,i);
      r2=RvValReg(g,i-1);
      RvMem(rv,FALSE,raw,RVR_A1,r,0);
      RvMem(rv,FALSE,raw,RVR_A2,r2,0);
      RvMem(rv,TRUE,raw,RVR_A2,r,0);
      RvMem(rv,TRUE,raw,RVR_A1,r2,0);
      RvDrop(g,2);
      break;
    case IC_RDTSC:
      RvOp(rv,RV_RDTIME);
      break;
    case IC_GET_RFLAGS:		//The interrupt switch is in sstatus
      RvOp(rv,RV_GET_SSTATUS);
      break;
    case IC_SET_RFLAGS:
      RvOp(rv,RV_SET_SSTATUS|RvValReg(g,i)<<15);
      RvDrop(g,1);
      break;
    case IC_FS:	     RvMov(rv,RVR_A0,RVR_TP); break;	//The task
    case IC_GET_RBP: RvMov(rv,RVR_A0,RVR_S0); break;
    case IC_GET_RSP: RvMov(rv,RVR_A0,RVR_SP); break;
    case IC_SET_RSP:
      RvMov(rv,RVR_SP,RvValReg(g,i));
      RvDrop(g,1);
      break;
    case IC_GET_RAX: break;
    default:
      return FALSE;
  }
  return TRUE;
}

U0 RvFltFun(CRvGen *g,I64 code)
{
  CRv *rv=g->rv;
  I64 r=RvValReg(g,g->top-1);
  RvToD(rv,0,r);
  switch (code) {
    case IC_SQR:  RvF3(rv,RVF_MUL,0,0,0); break;
    case IC_ABS:  RvF3(rv,RVF_SGNJX,0,0,0); break;
    case IC_SQRT: RvF3(rv,RVF_SQRT,0,0); break;
    default:
      RvStop(g,"RISC-V has no instruction for this function");
  }
  RvFromD(rv,r,0);
}

//**** Calls, switches, the frame

U0 RvCallStart(CRvGen *g,CIntermediateCode *ic)
{//Look ahead for the size of the arguments and make room for them.
  CRvCall *c=&g->c[g->calls];
  I64 depth=1,indirect=0;
  if (g->calls>=RV_CALLS) {
    RvStop(g,"calls are nested too deep");
    return;
  }
  g->calls++;
  c->args=c->cnt=0;
  c->depth=g->top;
  while (depth) {
    ic=ic->next;
    switch (ic->ic_code) {
      case IC_CALL_START: depth++; break;
      case IC_CALL_END:
      case IC_CALL_END2: depth--; break;
      case IC_CALL_INDIRECT:
	if (depth==1)
	  indirect=8;	//The address of the function counts as an argument.
	break;
      case IC_ADD_RSP:
      case IC_ADD_RSP1:
	if (depth==1)
	  c->args+=ic->ic_data;
	break;
      case IC_END:
	RvStop(g,"a call has no end");
	return;
    }
  }
  c->args-=indirect;
  c->size=(c->args+15)&~15;
  RvAddImm(g->rv,RVR_SP,RVR_SP,-c->size);
}

U0 RvStoreArg(CRvGen *g)
{//The value on top is the next argument of the innermost call.
  CRvCall *c;
  Bool bad=FALSE;
  if (g->calls<1)
    bad=TRUE;
  else {
    c=&g->c[g->calls-1];
    if (g->top-1!=c->depth+c->cnt || c->cnt*8>=c->args)
      bad=TRUE;
  }
  if (bad) {
    RvStop(g,"arguments are out of order");
    return;
  }
  RvMem(g->rv,TRUE,RT_I64,RvValZ(g,g->top-1),RVR_SP,c->args-8*(c->cnt+1));
  c->cnt++;
  g->v[g->top-1].kind=RVV_ARG;
}

U0 RvCallEnd(CRvGen *g,CIntermediateCode *ic,Bool has_res)
{
  CRvCall *c;
  if (g->calls<1) {
    RvStop(g,"a call has no start");
    return;
  }
  c=&g->c[--g->calls];
  RvAddImm(g->rv,RVR_SP,RVR_SP,c->size);
  if (g->top!=c->depth && g->top!=c->depth-1) //-1: address of the function
    RvStop(g,"arguments are left over");
  if (has_res) {
    RvPush(g,RVV_REG);
    do ic=ic->next;
    while (ic->ic_code==IC_NOP1);
    if (ic->ic_code!=IC_END_EXP)
      RvMov(g->rv,RvHome(g,g->top-1),RVR_A0);
  }
}

U0 RvSwitch(CRvGen *g,CIntermediateCode *ic)
{/*A table follows the jump. Each entry is the distance of a case from the
first instruction here, in 32 bits. Uses a1 and t2.*/
  CRv *rv=g->rv;
  I64 i,first,r=RvValReg(g,g->top-2);
  CCodeMisc *jt=ic->ic_data;
  if (ic->ic_code==IC_SWITCH)
    RvLabelBranch(g,RVC_GEU,r,RvValReg(g,g->top-1),jt->dft);
  first=RvHere(rv);
  RvOp(rv,RV_AUIPC|RVR_A1<<7);
  RvRI(rv,RV_SLLI,RVR_T2,r,2);
  RvR3(rv,RV_ADD,RVR_T2,RVR_T2,RVR_A1);
  RvMem(rv,FALSE,RT_I32,RVR_T2,RVR_T2,24);
  RvR3(rv,RV_ADD,RVR_A1,RVR_A1,RVR_T2);
  RvOp(rv,RV_JALR|RVR_A1<<15);
  for (i=0;i<jt->range;i++)
    RvOp(rv,(RvLabelAddr(g,jt->jmp_table[i])-first)&0xFFFFFFFF);
  RvDrop(g,2);
}

U0 RvFunEnter(CRvGen *g,CIntermediateCode *ic)
{
  g->frame=((ic->ic_data+15)&~15)+((g->saved*8+15)&~15);
  RvEnter(g->rv,g->frame,g->saved);
}

U0 RvInsWords(CRvGen *g,CIntermediateCode *ic)
{//asm {DU32 ...;} inside a function
  CAOT *t=ic->ic_data;
  I64 i;
  Bool bad=FALSE;
  if (t->aot_U8s&3 || t->abss)
    bad=TRUE;
  else if (t->next_ie!=&t->next_ie)
    bad=TRUE;
  if (bad) {
    RvStop(g,"asm in a function can only be DU32 constants");
    return;
  }
  for (i=0;i<t->aot_U8s;i+=4)
    RvOp(g->rv,*(t->buf+i)(U32 *));
}

U0 RvConvert(CRvGen *g,CIntermediateCode *ic)
{//The parser asked for the other kind of number.
  CRv *rv=g->rv;
  I64 i=g->top-1,r;
  CRvVal *v;
  if (!(ic->ic_flags&(ICF_RES_TO_F64|ICF_RES_TO_INT)))
    return;
  if (i<0) {
    RvStop(g,"the expression stack is empty");
    return;
  }
  v=&g->v[i];
  if (v->kind==RVV_IMM) {
    if (ic->ic_flags&ICF_RES_TO_F64)
      v->val(F64)=ToF64(v->val);
    else
      v->val=ToI64(v->val(F64));
  } else {
    r=RvValReg(g,i);
    if (ic->ic_flags&ICF_RES_TO_F64) {
      RvF3(rv,RVF_FROM_I,0,r);
      RvFromD(rv,r,0);
    } else {
      RvToD(rv,0,r);
      RvF3(rv,RVF_TO_I,r,0);
    }
  }
}

U0 RvOne(CRvGen *g,CIntermediateCode *ic)
{//One intermediate code
  CRv *rv=g->rv;
  I64 code=ic->ic_code,i=g->top-1,r,r2,off,step;
  CIntermediateCode *next;
  CCodeMisc *lb;
  CExternUsage *u;
  CHashFun *f;
  Bool has_res=ToBool(intermediate_code_table[code].res_cnt);
  switch (code) {
    case IC_NOP1:
    case IC_NOP2:		//Keeps the function's address, see IC_SET_RAX.
    case IC_PUSH_REGS:
      break;
    case IC_CALL_START:
      RvCallStart(g,ic);
      break;
    case IC_CALL_END:
      RvCallEnd(g,ic,TRUE);
      break;
    case IC_CALL_END2:
      RvCallEnd(g,ic,FALSE);
      break;
    case IC_ADD_RSP:
    case IC_ADD_RSP1:
      RvDrop(g,ic->ic_data>>3);
      break;
    case IC_CALL:
      RvCall(rv,ic->ic_data);
      break;
    case IC_CALL_EXTERN:
      /*A function without a place yet. Its list gets the address of the two
      words; who joins the module writes auipc and jalr there (RvCallFill).
      A function that calls itself knows its place.*/
      f=ic->ic_data;
      if (f==g->cc->htc.fun)
	RvCall(rv,f->exe_addr);
      else {
	if (rv->final) {
	  u=CAlloc(sizeof(CExternUsage));
	  u->rip=RvHere(rv);
	  u->next=f->ext_lst;
	  f->ext_lst=u;
	}
	RvOp(rv,RV_AUIPC|RVR_RA<<7);
	RvOp(rv,RV_JALR|RVR_RA<<15|RVR_RA<<7);
      }
      break;
    case IC_CALL_INDIRECT:
      if (g->calls<1)
	RvStop(g,"a call has no start");
      else
	RvCallReg(rv,RvValReg(g,g->c[g->calls-1].depth-1));
      break;
    case IC_SET_RAX:
      next=ic->next;
      while (next->ic_code==IC_NOP1)
	next=next->next;
      if (next->ic_code!=IC_NOP2) {
	RvMov(rv,RVR_A0,RvValReg(g,i));
	RvDrop(g,1);
      }
      break;
    case IC_END_EXP:
      RvDrop(g,1);
      break;
    case IC_LABEL:
      if (g->top || g->calls)
	RvStop(g,"values are left at a label");
      lb=ic->ic_data;
      if (lb->type==CMT_ASM_LABEL)
	RvStop(g,"no asm labels in functions");
      lb->addr=RvHere(rv);
      break;
    case IC_JMP:
      RvLabelJump(g,ic->ic_data);
      break;
    case IC_SUB_CALL:		//The start part of a switch
      RvRI(rv,RV_ADDI,RVR_SP,RVR_SP,-16);
      RvOp(rv,RV_AUIPC|RVR_T1<<7);
      RvRI(rv,RV_ADDI,RVR_T1,RVR_T1,16);	//The word after the jump
      RvMem(rv,TRUE,RT_I64,RVR_T1,RVR_SP,0);
      RvLabelJump(g,ic->ic_data);
      break;
    case IC_RET:
      RvMem(rv,FALSE,RT_I64,RVR_T1,RVR_SP,0);
      RvRI(rv,RV_ADDI,RVR_SP,RVR_SP,16);
      RvOp(rv,RV_JALR|RVR_T1<<15);
      break;
    case IC_ENTER:
      RvFunEnter(g,ic);
      break;
    case IC_LEAVE:
      RvLeave(rv,g->frame,g->saved);
      break;
    case IC_RETURN_VAL:
      if (i>=0 && g->v[i].kind==RVV_IMM)
	RvLi(rv,RVR_A0,g->v[i].val);
      else
	RvMov(rv,RVR_A0,RvValReg(g,i));
      RvDrop(g,1);
      break;
    case IC_RETURN_VAL2:
      break;
    case IC_SWITCH:
    case IC_NOBOUND_SWITCH:
      RvSwitch(g,ic);
      break;
    case IC_ASM:
      RvInsWords(g,ic);
      break;

    case IC_IMM_I64:
    case IC_IMM_F64:
    case IC_SIZEOF:
    case IC_TYPE:
      RvPush(g,RVV_IMM,ic->ic_data);
      break;
    case IC_RBP:
      RvPush(g,RVV_FP);
      break;
    case IC_MOV_FS:		//Fs->member in one step: OptPass012 joins it
      RvPush(g,RVV_REG);
      RvMem(rv,FALSE,CmpRawType(ic->ic_class),RvHome(g,g->top-1),RVR_TP,
	    ic->ic_data);
      break;
    case IC_STR_CONST:
      lb=ic->ic_data;
      RvPush(g,RVV_REG);
      RvAdr(g,RvHome(g,g->top-1),lb->addr);
      break;
    case IC_ABS_ADDR:
      RvPush(g,RVV_REG);
      RvAdr(g,RvHome(g,g->top-1),ic->ic_data);
      break;
    case IC_RIP:
      RvPush(g,RVV_REG);
      RvAdr(g,RvHome(g,g->top-1),RvHere(rv));
      break;
    case IC_PUSH_CMP:
      RvPush(g,RVV_REG);
      RvMov(rv,RvHome(g,g->top-1),g->cmp_r);
      break;

    case IC_HOLYC_TYPECAST:
    case IC_ADDR:
      break;
    case IC_COM:
      r=RvValReg(g,i);
      RvRI(rv,RV_XORI,r,r,-1);
      break;
    case IC_NOT:
      r=RvValReg(g,i);
      RvRI(rv,RV_SLTIU,r,r,1);
      break;
    case IC_UNARY_MINUS:
      r=RvValReg(g,i);
      if (RvIsF64(ic)) {
	RvToD(rv,0,r);
	RvF3(rv,RVF_SGNJN,0,0,0);
	RvFromD(rv,r,0);
      } else
	RvR3(rv,RV_SUB,r,RVR_ZERO,r);
      break;
    case IC_DEREF:
      r=RvValAddr(g,i,&off);
      RvMem(rv,FALSE,CmpRawType(ic->ic_class),RvHome(g,i),r,off);
      if (i>=0)
	g->v[i].kind=RVV_REG;
      break;
    case IC_DEREF_PP:
      RvPtrStep(g,i,ic->ic_class->size,CmpRawType(ic->ic_class),FALSE,0);
      break;
    case IC_DEREF_MM:
      RvPtrStep(g,i,-ic->ic_class->size,CmpRawType(ic->ic_class),FALSE,0);
      break;
    case IC__PP:
      RvChange(g,ic,i,0,RvStepSize(ic->ic_class),TRUE);
      break;
    case IC__MM:
      RvChange(g,ic,i,0,-RvStepSize(ic->ic_class),TRUE);
      break;
    case IC_PP_:
      RvChange(g,ic,i,0,RvStepSize(ic->ic_class),FALSE);
      break;
    case IC_MM_:
      RvChange(g,ic,i,0,-RvStepSize(ic->ic_class),FALSE);
      break;
    case IC_SHL:
    case IC_SHR:
    case IC_MUL ... IC_SUB:
      RvBinary(g,ic);
      break;
    case IC_SHL_CONST:
    case IC_SHR_CONST:
      RvShiftConst(g,ic);
      break;
    case IC_EQU_EQU ... IC_LESS_EQU:
      off=RvCmp(g,ic,code-IC_EQU_EQU,&r,&r2);
      RvSet(rv,off,RvHome(g,g->top-2),r,r2);
      if (g->top>=2)
	g->v[g->top-2].kind=RVV_REG;
      RvDrop(g,1);
      break;
    case IC_AND_AND:
    case IC_OR_OR:
    case IC_XOR_XOR:
      RvBool(g,code);
      break;
    case IC_ASSIGN:
    case IC_ASSIGN_PP:
    case IC_ASSIGN_MM:
      RvAssign(g,ic);
      break;
    case IC_SHL_EQU ... IC_SUB_EQU:
      switch (code) {
	case IC_SHL_EQU: r=IC_SHL; break;
	case IC_SHR_EQU: r=IC_SHR; break;
	case IC_MUL_EQU: r=IC_MUL; break;
	case IC_DIV_EQU: r=IC_DIV; break;
	case IC_MOD_EQU: r=IC_MOD; break;
	case IC_AND_EQU: r=IC_AND; break;
	case IC_OR_EQU:  r=IC_OR;  break;
	case IC_XOR_EQU: r=IC_XOR; break;
	case IC_ADD_EQU: r=IC_ADD; break;
	default: r=IC_SUB;
      }
      RvChange(g,ic,i-1,r,0,FALSE);
      RvDrop(g,1);
      break;

    case IC_BR_ZERO:
    case IC_BR_NOT_ZERO:
      if (i>=0 && g->v[i].kind==RVV_IMM) {	//while (TRUE)
	if ((!g->v[i].val)==(code==IC_BR_ZERO))
	  RvLabelJump(g,ic->ic_data);
      } else if (code==IC_BR_ZERO)
	RvLabelBranch(g,RVC_EQ,RvValReg(g,i),RVR_ZERO,ic->ic_data);
      else
	RvLabelBranch(g,RVC_NE,RvValReg(g,i),RVR_ZERO,ic->ic_data);
      RvDrop(g,1);
      break;
    case IC_BR_EQU_EQU ... IC_BR_LESS_EQU:
      off=RvCmp(g,ic,code-IC_BR_EQU_EQU,&r,&r2);
      RvLabelBranch(g,off,r,r2,ic->ic_data);
      RvDrop(g,2);
      break;
    case IC_BR_EQU_EQU2 ... IC_BR_LESS_EQU2:
      off=RvCmp(g,ic,code-IC_BR_EQU_EQU2,&r,&r2);
      RvLabelBranch(g,off,r,r2,ic->ic_data);
      RvMov(rv,RvHome(g,g->top-2),g->cmp_r);
      if (g->top>=2)
	g->v[g->top-2].kind=RVV_REG;
      RvDrop(g,1);
      break;
    case IC_BR_AND_ZERO:
    case IC_BR_AND_NOT_ZERO:	//On 64 bits, whatever size the two sides had
      r=RvValReg(g,i-1);
      RvR3(rv,RV_AND,RVR_T1,r,RvValReg(g,i));
      if (code==IC_BR_AND_ZERO)
	RvLabelBranch(g,RVC_EQ,RVR_T1,RVR_ZERO,ic->ic_data);
      else
	RvLabelBranch(g,RVC_NE,RVR_T1,RVR_ZERO,ic->ic_data);
      RvDrop(g,2);
      break;
    case IC_BR_MM_ZERO:
    case IC_BR_MM_NOT_ZERO:
      RvChange(g,ic,i,0,-RvStepSize(ic->ic_class),FALSE);
      if (code==IC_BR_MM_ZERO)
	RvLabelBranch(g,RVC_EQ,RvValReg(g,i),RVR_ZERO,ic->ic_data);
      else
	RvLabelBranch(g,RVC_NE,RvValReg(g,i),RVR_ZERO,ic->ic_data);
      RvDrop(g,1);
      break;
    case IC_BR_BT ... IC_BR_NOT_BTC:
      step=code-IC_BR_BT;
      RvBit(g,IC_BT+(step&3),ToBool(ic->ic_flags&ICF_LOCK));
      if (step<4)
	RvLabelBranch(g,RVC_NE,RVR_A0,RVR_ZERO,ic->ic_data);
      else
	RvLabelBranch(g,RVC_EQ,RVR_A0,RVR_ZERO,ic->ic_data);
      break;
    case IC_SQR ... IC_ATAN:
      RvFltFun(g,code);
      break;
    default:
      if (!RvIntern(g,ic)) {
	PrintErr("Not on RISC-V yet: %s\n",intermediate_code_table[code].name);
	RvStop(g,"an intermediate code is missing");
      }
      has_res=FALSE;
  }
  if (has_res || IC_BR_EQU_EQU2<=code<=IC_BR_LESS_EQU2)
    RvConvert(g,ic);
  if (ic->ic_flags&ICF_PUSH_RES && code!=IC_NOP1)
    RvStoreArg(g);
  RvCheck(g);
}

U0 RvFunPass(CRvGen *g)
{
  CRv *rv=g->rv;
  CIntermediateCode *ic;
  CCodeMisc *lb;
  I64 i;
  U32 *s;
  rv->cnt=0;
  g->top=g->calls=g->regs=0;
  for (ic=g->cc->coc.coc_head.next;ic->ic_code;ic=ic->next)
    RvOne(g,ic);
  for (lb=g->cc->coc.coc_next_misc;lb!=&g->cc->coc.coc_next_misc;lb=lb->next)
    if (lb->type==CMT_STR_CONST) {
      lb->addr=RvHere(rv);
      s=CAlloc((lb->st_len+3)&~3);
      MemCpy(s,lb->str,lb->st_len);
      for (i=0;i<(lb->st_len+3)>>2;i++)
	RvOp(rv,s[i]);
      Free(s);
    }
}

U0 RvFun(CCmpCtrl *cc)
{/*Compile the function just parsed and store it in the module. The parser
calls this in place of the x86-64 passes, once it has a switch for RISC-V.*/
  CRvGen *g;
  CRv *rv;
  CHashFun *f=cc->htc.fun;
  CIntermediateCode *ic,*prev;
  I64 i,n;
  if (Bt(&f->flags,Ff_INTERRUPT))
    LexExcept(cc,"No interrupt functions on RISC-V yet at ");
  while (cc->aotc->rip&7)
    AOTStoreCodeU8(cc,0);
  f->exe_addr=cc->aotc->rip;
  f->type|=HTF_EXPORT|HTF_RESOLVE;
  cc->pass=0;
  COCHeaderPut(cc,1,TRUE);
  OptPass012(cc);
  COCHeaderPut(cc,2,TRUE);
  OptPass012(cc);
  //Pass 3 does this for x86-64: the result gets the function's kind of number.
  for (ic=cc->coc.coc_head.next;ic->ic_code;ic=ic->next)
    if (ic->ic_code==IC_RETURN_VAL && ic->ic_class) {
      if (prev=OptLag2(ic)) {
	if (ic->ic_class->raw_type==RT_F64) {
	  if (prev->ic_class->raw_type!=RT_F64)
	    prev->ic_flags|=ICF_RES_TO_F64;
	} else if (prev->ic_class->raw_type==RT_F64)
	  prev->ic_flags|=ICF_RES_TO_INT;
      }
    }

  g=CAlloc(sizeof(CRvGen));
  rv=CAlloc(sizeof(CRv));
  g->rv=rv;
  g->cc=cc;
  rv->base=cc->aotc->rip;
  rv->max_cnt=256;
  rv->buf=MAlloc(rv->max_cnt*sizeof(U32));
  try {
    RvFunPass(g);
    g->saved=g->regs;
    RvFunPass(g);
    n=rv->cnt;
    rv->final=TRUE;
    RvFunPass(g);
    if (rv->cnt!=n || g->regs!=g->saved)
      LexExcept(cc,"RISC-V passes differ at ");
    for (i=0;i<n;i++)
      AOTStoreCodeU32(cc,rv->buf[i]);
  } catch {	//Goes on to the compiler's own catch
    Free(rv->buf);
    Free(rv);
    Free(g);
  }
  Free(rv->buf);
  Free(rv);
  Free(g);
  COCDel(cc,&cc->coc);
}

U0 RvCallFill(CCmpCtrl *cc,CHashFun *f)
{/*Write the calls to f that were made before it had a place, and empty its
list. Only one that has a place now. Who joins the module does this for every
function, before AOTGlblsResolve: that one would write x86-64 distances.*/
  CExternUsage *u=f->ext_lst,*next;
  I64 w,w2;
  if (Bt(&f->flags,Cf_EXTERN))
    return;
  while (u) {
    next=u->next;
    w=RvEncPair(RV_AUIPC|RVR_RA<<7,RV_JALR|RVR_RA<<15|RVR_RA<<7,
	  f->exe_addr-u->rip,&w2);
    if (w<0)
      LexExcept(cc,"RISC-V call longer than 2 GB at ");
    AOTStoreCodeU8At(cc,u->rip,w.u8[0],w.u8[1],w.u8[2],w.u8[3],
	  w2.u8[0],w2.u8[1],w2.u8[2],w2.u8[3]);
    Free(u);
    u=next;
  }
  f->ext_lst=NULL;
}

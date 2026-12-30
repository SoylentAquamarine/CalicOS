/*The ARM64 back end: turns the intermediate code of one function into AArch64
machine code. See docs/ARM64.md.

The parser and OptPass012 are shared with x86-64. The x86 passes 3 to 9 aren't
used: they choose x86 registers and address forms. Here every value on the
expression stack has its own register, X19 and up, by its depth. A function
that is called saves those, so nothing has to be saved around a call.
Constants and addresses of local variables wait on the stack without a
register until they are used.

Frame, the same offsets as on x86-64, so PrsVarLst needn't know:
  X29+16+8*i  argument i, always 8 bytes, argc and argv after the fixed ones
  X29+8       return address, X29+0 the caller's X29
  below X29   local variables, then the saved X19 and up
SP is always a multiple of 16. The caller removes the arguments. The result
is in X0. X0 to X17 may be changed by a call. X18 isn't used.

Only the addresses in the code change between passes, never its size, so:
pass 1 finds how many registers are needed, pass 2 where the labels are, and
pass 3 is final.
*/

#define A64_REGS	10	//X19 to X28
#define A64_VALS	256
#define A64_CALLS	32
#define A64_ZR		31	//Zero register, or SP, depending on the instruction
#define A64_FP		29

//Where a value on the expression stack is
#define A64V_REG	0	//In its own register
#define A64V_IMM	1	//Constant val
#define A64V_FP		2	//Address X29+val
#define A64V_ARG	3	//Stored as an argument of a call that comes later

//Condition codes
#define A64C_EQ		0
#define A64C_NE		1
#define A64C_HS		2
#define A64C_LO		3
#define A64C_MI		4
#define A64C_HI		8
#define A64C_LS		9
#define A64C_GE		10
#define A64C_LT		11
#define A64C_GT		12
#define A64C_LE		13

class CA64Val
{
  I64	kind,val,r;	//r: index of its register, 0 is X19
};

class CA64Call
{
  I64	args,	//Bytes of arguments
	size,	//The same, rounded up to 16
	cnt,	//Arguments stored so far
	depth;	//Values on the stack before the arguments
};

class CA64
{
  CCmpCtrl *cc;
  U32	*buf;
  I64	cnt,max_cnt,	//Instructions in buf
	rip,		//Offset in the module of buf[0]
	regs,		//Registers needed, found while going
	saved,		//Registers saved in this pass
	frame,		//Bytes below X29
	top,calls,
	cmp_r;		//The register of a comparison's second value, for a<b<c
  Bool	final;
  CA64Val v[A64_VALS];
  CA64Call c[A64_CALLS];
};

U0 A64Op(CA64 *a,I64 op)
{//Store one instruction
  U32 *b;
  if (a->cnt==a->max_cnt) {
    b=MAlloc(a->max_cnt*2*sizeof(U32));
    MemCpy(b,a->buf,a->max_cnt*sizeof(U32));
    Free(a->buf);
    a->buf=b;
    a->max_cnt*=2;
  }
  a->buf[a->cnt++]=op;
}

U0 A64R3(CA64 *a,I64 op,I64 rd,I64 rn,I64 rm=0)
{//The usual places of three registers
  A64Op(a,op|rm<<16|rn<<5|rd);
}

I64 A64Here(CA64 *a)
{
  return a->rip+a->cnt*4;
}

U0 A64Mov(CA64 *a,I64 rd,I64 rm)
{
  if (rd!=rm)
    A64Op(a,0xAA0003E0|rm<<16|rd);
}

U0 A64Imm(CA64 *a,I64 rd,I64 i)
{//Constant: MOVZ or MOVN, then a MOVK for each other 16 bits
  I64 k,h,zeros=0,ones=0,skip=0;
  Bool first=TRUE;
  for (k=0;k<4;k++) {
    if (!i.u16[k]) zeros++;
    if (i.u16[k]==0xFFFF) ones++;
  }
  if (ones>zeros)
    skip=0xFFFF;
  for (k=0;k<4;k++) {
    h=i.u16[k];
    if (h!=skip) {
      if (!first)
	A64Op(a,0xF2800000|k<<21|h<<5|rd);
      else if (skip)
	A64Op(a,0x92800000|k<<21|(h^0xFFFF)<<5|rd);
      else
	A64Op(a,0xD2800000|k<<21|h<<5|rd);
      first=FALSE;
    }
  }
  if (first) {
    if (skip)
      A64Op(a,0x92800000|rd);
    else
      A64Op(a,0xD2800000|rd);
  }
}

U0 A64AddImm(CA64 *a,I64 rd,I64 rn,I64 i)
{//rd=rn+i. 31 is SP here. Uses X16 for a large i.
  I64 op=0x91000000,j=i;
  if (i<0) {
    op=0xD1000000;
    j=-i;
  }
  if (!i) {
    if (rd!=rn)
      A64R3(a,op,rd,rn);
  } else if (0<j<0x1000)
    A64Op(a,op|j<<10|rn<<5|rd);
  else if (0<j<0x1000000) {
    A64Op(a,op|0x400000|(j>>12)<<10|rn<<5|rd);
    if (j&0xFFF)
      A64Op(a,op|(j&0xFFF)<<10|rd<<5|rd);
  } else {
    A64Imm(a,16,i);
    A64R3(a,0x8B206000,rd,rn,16);
  }
}

U0 A64Adr(CA64 *a,I64 rd,I64 target)
{/*Address of a place in the module: ADRP and ADD. The module is loaded at a
multiple of 4096, so only the distance matters and nothing needs patching.*/
  I64 d;
  if (!a->final)
    target=A64Here(a);
  d=target>>12-A64Here(a)>>12;
  if (!(-0x100000<=d<0x100000))
    LexExcept(a->cc,"ARM64 address out of range at ");
  A64Op(a,0x90000000|(d&3)<<29|(d>>2&0x7FFFF)<<5|rd);
  A64Op(a,0x91000000|(target&0xFFF)<<10|rd<<5|rd);
}

U0 A64Branch(CA64 *a,I64 op,I64 target,Bool is_far)
{//is_far: B and BL have room for 26 bits, conditional ones for 19.
  I64 d=0,lim=0x40000;
  if (a->final) {
    d=target-A64Here(a);
    if (d&3)
      LexExcept(a->cc,"ARM64 branch to an odd address at ");
    d>>=2;
  }
  if (is_far)
    lim=0x2000000;
  if (!(-lim<=d<lim))
    LexExcept(a->cc,"ARM64 branch out of range at ");
  if (is_far)
    A64Op(a,op|d&0x3FFFFFF);
  else
    A64Op(a,op|(d&0x7FFFF)<<5);
}

U0 A64Label(CA64 *a,I64 op,CCodeMisc *lb,Bool is_far)
{//Branch to a label
  lb=OptLabelFwd(lb);
  if (a->final && lb->addr==INVALID_PTR)
    LexExcept(a->cc,"ARM64 label without a place at ");
  A64Branch(a,op,lb->addr,is_far);
}

U0 A64CSet(CA64 *a,I64 rd,I64 cond)
{//rd=1 if the condition is true, else 0
  A64Op(a,0x9A9F07E0|(cond^1)<<12|rd);
}

U0 A64Ext(CA64 *a,I64 raw,I64 rd,I64 rn)
{//Widen the low part of a register to 64 bits
  switch (raw) {
    case RT_I8:  A64R3(a,0x93401C00,rd,rn); break;
    case RT_U8:  A64R3(a,0x53001C00,rd,rn); break;
    case RT_I16: A64R3(a,0x93403C00,rd,rn); break;
    case RT_U16: A64R3(a,0x53003C00,rd,rn); break;
    case RT_I32: A64R3(a,0x93407C00,rd,rn); break;
    case RT_U32: A64Op(a,0x2A0003E0|rn<<16|rd); break;
    default:     A64Mov(a,rd,rn);
  }
}

I64 A64Size(CA64 *a,I64 raw)
{//0 to 3: 1, 2, 4 or 8 bytes
  if (raw<RT_I8 || raw==RT_F32 || raw==RT_UF32)
    LexExcept(a->cc,"ARM64 can't load or store this type at ");
  if (raw>=RT_I64)
    return 3;
  return raw>>1-2;
}

U0 A64Mem(CA64 *a,Bool store,I64 raw,I64 rt,I64 rn,I64 off)
{//Load or store with the type's width. Loads widen to 64 bits. May use X16.
  I64 size=A64Size(a,raw),op;
  if (store)
    op=0;
  else if (size==3 || raw&RTF_UNSIGNED)
    op=0x400000;
  else
    op=0x800000;
  op|=0x38000000|size<<30|rt;
  if (!(-256<=off<256) && (off&(1<<size-1) || !(0<=off<0x1000<<size))) {
    A64AddImm(a,16,rn,off);
    rn=16;
    off=0;
  }
  if (off>=0 && !(off&(1<<size-1)))
    op|=0x01000000|off>>size<<10;
  else
    op|=(off&0x1FF)<<12;
  A64Op(a,op|rn<<5);
}

//The expression stack

I64 A64Home(CA64 *a,I64 i)
{
  I64 r;
  if (i<0)
    LexExcept(a->cc,"ARM64 expression stack empty at ");
  r=a->v[i].r;
  if (r>=A64_REGS)
    LexExcept(a->cc,"Expression too deep for ARM64 at ");
  if (r>=a->regs)
    a->regs=r+1;
  return 19+r;
}

U0 A64Push(CA64 *a,I64 kind,I64 val=0)
{
  CA64Val *v=&a->v[a->top];
  if (a->top>=A64_VALS)
    LexExcept(a->cc,"Expression too long for ARM64 at ");
  v->kind=kind;
  v->val=val;
  v->r=0;
  if (a->top) {
    v->r=(v-1)->r;
    if ((v-1)->kind!=A64V_ARG)
      v->r++;
  }
  a->top++;
}

I64 A64Reg(CA64 *a,I64 i)
{//Make sure value i is in its register
  I64 r=A64Home(a,i);
  CA64Val *v=&a->v[i];
  switch (v->kind) {
    case A64V_IMM: A64Imm(a,r,v->val); break;
    case A64V_FP:  A64AddImm(a,r,A64_FP,v->val); break;
    case A64V_ARG: LexExcept(a->cc,"ARM64 argument used twice at ");
  }
  v->kind=A64V_REG;
  return r;
}

I64 A64RegZ(CA64 *a,I64 i)
{//The same, but the zero register for a zero. Not where 31 means SP.
  if (a->v[i].kind==A64V_IMM && !a->v[i].val)
    return A64_ZR;
  return A64Reg(a,i);
}

I64 A64Addr(CA64 *a,I64 i,I64 *_off)
{//Value i as an address: returns the base register
  if (i<0)
    LexExcept(a->cc,"ARM64 expression stack empty at ");
  if (a->v[i].kind==A64V_FP) {
    *_off=a->v[i].val;
    return A64_FP;
  }
  *_off=0;
  return A64Reg(a,i);
}

U0 A64Res(CA64 *a,I64 i,I64 r)
{//Value i is now what register r holds
  A64Mov(a,A64Home(a,i),r);
  a->v[i].kind=A64V_REG;
}

U0 A64Drop(CA64 *a,I64 n)
{
  a->top-=n;
  if (a->top<0)
    LexExcept(a->cc,"ARM64 expression stack empty at ");
}

//Arithmetic

U0 A64Int(CA64 *a,I64 code,Bool uns,I64 rd,I64 rn,I64 rm)
{//rd=rn op rm. MOD uses X17.
  switch (code) {
    case IC_SHL: A64R3(a,0x9AC02000,rd,rn,rm); break;
    case IC_SHR:
      if (uns)
	A64R3(a,0x9AC02400,rd,rn,rm);
      else
	A64R3(a,0x9AC02800,rd,rn,rm);
      break;
    case IC_MUL: A64R3(a,0x9B007C00,rd,rn,rm); break;
    case IC_DIV:
      if (uns)
	A64R3(a,0x9AC00800,rd,rn,rm);
      else
	A64R3(a,0x9AC00C00,rd,rn,rm);
      break;
    case IC_MOD:
      A64Int(a,IC_DIV,uns,17,rn,rm);
      A64Op(a,0x9B008000|rm<<16|rn<<10|17<<5|rd); //rd=rn-X17*rm
      break;
    case IC_AND: A64R3(a,0x8A000000,rd,rn,rm); break;
    case IC_OR:  A64R3(a,0xAA000000,rd,rn,rm); break;
    case IC_XOR: A64R3(a,0xCA000000,rd,rn,rm); break;
    case IC_ADD: A64R3(a,0x8B000000,rd,rn,rm); break;
    case IC_SUB: A64R3(a,0xCB000000,rd,rn,rm); break;
    default: LexExcept(a->cc,"ARM64 arithmetic missing at ");
  }
}

U0 A64Flt(CA64 *a,I64 code)
{/*D0=D0 op D1. MOD uses D2, X16 and X17, and isn't exact when D0/D1 is very
large or almost a whole number.*/
  switch (code) {
    case IC_MUL: A64R3(a,0x1E600800,0,0,1); break;
    case IC_DIV: A64R3(a,0x1E601800,0,0,1); break;
    case IC_ADD: A64R3(a,0x1E602800,0,0,1); break;
    case IC_SUB: A64R3(a,0x1E603800,0,0,1); break;
    case IC_MOD:
      A64R3(a,0x1E601800,2,0,1);
      A64R3(a,0x1E65C000,2,2);
      A64Op(a,0x9E660010);		//FMOV X16,D0
      A64Op(a,0x1F408000|1<<16|2<<5); //D0=D0-D2*D1
      A64Op(a,0x92410210);		//Only the sign. The result gets it, also
      A64Op(a,0x1E60C000);		//a zero, as on x86-64.
      A64Op(a,0x9E660011);		//FMOV X17,D0
      A64Op(a,0xAA100231);
      A64Op(a,0x9E670220);		//FMOV D0,X17
      break;
    default: LexExcept(a->cc,"ARM64 F64 arithmetic missing at ");
  }
}

U0 A64ToD(CA64 *a,I64 d,I64 r)
{//F64 values live in ordinary registers, as on x86-64
  A64R3(a,0x9E670000,d,r);
}

U0 A64FromD(CA64 *a,I64 r,I64 d)
{
  A64R3(a,0x9E660000,r,d);
}

Bool A64IsF64(CIntermediateCode *ic)
{
  return ic->ic_flags&ICF_USE_F64 || CmpRawType(ic->ic_class)==RT_F64;
}

Bool A64Uns(CIntermediateCode *ic)
{
  return ic->ic_class->raw_type&RTF_UNSIGNED || ic->ic_flags&ICF_USE_UNSIGNED;
}

U0 A64Binary(CA64 *a,CIntermediateCode *ic)
{
  I64 i=a->top-2,code=ic->ic_code,rn,rm;
  CA64Val *v1=&a->v[i],*v2=v1+1;
  Bool done=FALSE;
  if (i<0)
    LexExcept(a->cc,"ARM64 expression stack empty at ");
  if (A64IsF64(ic) && (code==IC_ADD || IC_MUL<=code<=IC_MOD || code==IC_SUB)) {
    A64ToD(a,0,A64Reg(a,i));
    A64ToD(a,1,A64Reg(a,i+1));
    A64Flt(a,code);
    A64FromD(a,A64Home(a,i),0);
    done=TRUE;
  } else if (code==IC_ADD || code==IC_SUB) {
    if (code==IC_ADD && v1->kind==A64V_IMM) {
      if (v2->kind==A64V_FP) {
	v1->kind=A64V_FP;
	v1->val+=v2->val;
	done=TRUE;
      } else if (v2->kind==A64V_REG) {
	A64AddImm(a,A64Home(a,i),A64Reg(a,i+1),v1->val);
	v1->kind=A64V_REG;
	done=TRUE;
      }
    } else if (v2->kind==A64V_IMM && v2->val!=I64_MIN) {
      if (code==IC_SUB)
	v2->val=-v2->val;
      if (v1->kind==A64V_FP)
	v1->val+=v2->val;
      else {
	rn=A64Reg(a,i);
	A64AddImm(a,rn,rn,v2->val);
      }
      done=TRUE;
    }
  }
  if (!done) {
    rn=A64Reg(a,i);
    rm=A64Reg(a,i+1);
    A64Int(a,code,A64Uns(ic),rn,rn,rm);
  }
  A64Drop(a,1);
}

U0 A64ShiftConst(CA64 *a,CIntermediateCode *ic)
{
  I64 r=A64Reg(a,a->top-1),s=ic->ic_data&63;
  if (ic->ic_code==IC_SHL_CONST)
    A64R3(a,0xD3400000|((64-s)&63)<<16|(63-s)<<10,r,r);
  else if (A64Uns(ic))
    A64R3(a,0xD340FC00|s<<16,r,r);
  else
    A64R3(a,0x9340FC00|s<<16,r,r);
}

I64 A64Cmp(CA64 *a,CIntermediateCode *ic,I64 op)
{/*Compare the top two values and return the condition code. op is 0 to 5, in
the order of IC_EQU_EQU. As on x86-64, == and != of F64 compare the bits.*/
  I64 i=a->top-2,rn,j;
  CA64Val *v=&a->v[i+1];
  rn=A64Reg(a,i);
  if (ic->ic_flags&ICF_USE_F64 && op>=2) {
    a->cmp_r=A64Reg(a,i+1);
    A64ToD(a,0,rn);
    A64ToD(a,1,a->cmp_r);
    A64Op(a,0x1E612000); //FCMP D0,D1
    switch (op) {
      case 2: return A64C_MI;
      case 3: return A64C_GE;
      case 4: return A64C_GT;
    }
    return A64C_LS;
  }
  j=v->val;
  if (v->kind==A64V_IMM && 0<=j<0x1000)
    A64Op(a,0xF100001F|j<<10|rn<<5);
  else if (v->kind==A64V_IMM && -0x1000<j<0)
    A64Op(a,0xB100001F|-j<<10|rn<<5);
  else
    A64R3(a,0xEB000000,A64_ZR,rn,A64Reg(a,i+1));
  if (ic->ic_flags&ICF_PUSH_CMP || IC_BR_EQU_EQU2<=ic->ic_code<=IC_BR_LESS_EQU2)
    a->cmp_r=A64Reg(a,i+1); //MOV doesn't change the flags
  if (ic->ic_flags&ICF_USE_UNSIGNED)
    switch (op) {
      case 2: return A64C_LO;
      case 3: return A64C_HS;
      case 4: return A64C_HI;
      case 5: return A64C_LS;
    }
  switch (op) {
    case 0: return A64C_EQ;
    case 1: return A64C_NE;
    case 2: return A64C_LT;
    case 3: return A64C_GE;
    case 4: return A64C_GT;
  }
  return A64C_LE;
}

U0 A64Bool(CA64 *a,I64 code)
{//&&, || and ^^ as a value. Both sides have run already, as on x86-64.
  I64 i=a->top-2,rn=A64Reg(a,i),rm=A64Reg(a,i+1);
  A64R3(a,0xF1000000,A64_ZR,rn);
  if (code==IC_XOR_XOR) {
    A64CSet(a,1,A64C_NE);
    A64R3(a,0xF1000000,A64_ZR,rm);
    A64CSet(a,2,A64C_NE);
    A64R3(a,0xCA000000,rn,1,2);
  } else {
    if (code==IC_AND_AND)
      A64Op(a,0xFA401804|rm<<5);	//CCMP rm,#0,#4,NE
    else
      A64Op(a,0xFA400800|rm<<5);	//CCMP rm,#0,#0,EQ
    A64CSet(a,rn,A64C_NE);
  }
  A64Drop(a,1);
}

//Changing memory

U0 A64LockIn(CA64 *a,I64 raw,I64 rt,I64 rn)
{//LDAXR
  A64R3(a,0x085FFC00|A64Size(a,raw)<<30,rt,rn);
}

U0 A64LockOut(CA64 *a,I64 raw,I64 rt,I64 rn,I64 loop)
{//STLXR, again from instruction loop if another processor was faster. Uses X4.
  A64R3(a,0x0800FC00|A64Size(a,raw)<<30,rt,rn,4);
  A64Op(a,0x35000000|((loop-a->cnt)&0x7FFFF)<<5|4);
  A64Op(a,0xD5033BBF);	//DMB ISH
}

I64 A64StepSize(CHashClass *c)
{//How much ++ adds
  if (c->ptr_stars_cnt)
    return (c-1)->size;
  return 1;
}

U0 A64Change(CA64 *a,CIntermediateCode *ic,I64 i,I64 code,I64 step,Bool post)
{/*Value i is an address. *address op= value i+1, or += step when code is 0.
The result, before or after the change, replaces value i. Uses X1 to X4.*/
  CHashClass *c=OptClassFwd(ic->ic_class);
  I64 raw=c->raw_type,off,rn,rv,loop=0;
  Bool lock=ToBool(ic->ic_flags&ICF_LOCK),
	flt=raw==RT_F64 || code && ic->ic_flags&ICF_USE_F64;
  if (code)
    rv=A64Reg(a,i+1);
  rn=A64Addr(a,i,&off);
  if (lock) {
    A64AddImm(a,3,rn,off);
    loop=a->cnt;
    A64LockIn(a,raw,1,3);
    if (A64Size(a,raw)<3)
      A64Ext(a,raw,1,1);
  } else
    A64Mem(a,FALSE,raw,1,rn,off);
  if (flt) {
    if (raw==RT_F64)
      A64ToD(a,0,1);
    else
      A64R3(a,0x9E620000,0,1);	//SCVTF D0,X1
    if (code)
      A64ToD(a,1,rv);
    else {
      A64Op(a,0x1E6E1001);	//FMOV D1,#1.0
      if (step<0)
	code=IC_SUB;
      else
	code=IC_ADD;
    }
    A64Flt(a,code);
    if (raw==RT_F64)
      A64FromD(a,2,0);
    else
      A64R3(a,0x9E780000,2,0);	//FCVTZS X2,D0
  } else if (code)
    A64Int(a,code,A64Uns(ic),2,1,rv);
  else
    A64AddImm(a,2,1,step);
  if (lock)
    A64LockOut(a,raw,2,3,loop);
  else
    A64Mem(a,TRUE,raw,2,rn,off);
  if (post)
    A64Res(a,i,1);
  else {
    A64Ext(a,raw,A64Home(a,i),2);
    a->v[i].kind=A64V_REG;
  }
}

U0 A64PtrStep(CA64 *a,I64 i,I64 step,I64 raw,Bool store,I64 rv)
{//*p++ : value i is the address of p. Uses X1 and X2.
  I64 off,rn=A64Addr(a,i,&off);
  A64Mem(a,FALSE,RT_I64,1,rn,off);
  A64AddImm(a,2,1,step);
  A64Mem(a,TRUE,RT_I64,2,rn,off);
  if (store)
    A64Mem(a,TRUE,raw,rv,1,0);
  else {
    A64Mem(a,FALSE,raw,A64Home(a,i),1,0);
    a->v[i].kind=A64V_REG;
  }
}

U0 A64Assign(CA64 *a,CIntermediateCode *ic)
{
  I64 i=a->top-2,rv=A64RegZ(a,i+1),off,rn,step,raw=CmpRawType(ic->ic_class);
  if (ic->ic_code==IC_ASSIGN) {
    rn=A64Addr(a,i,&off);
    A64Mem(a,TRUE,raw,rv,rn,off);
  } else {
    step=(ic->t.class2-1)->size;
    if (ic->ic_code==IC_ASSIGN_MM)
      step=-step;
    A64PtrStep(a,i,step,raw,TRUE,rv);
  }
  if (rv==A64_ZR) {
    a->v[i].kind=A64V_IMM;
    a->v[i].val=0;
  } else
    A64Res(a,i,rv);
  A64Drop(a,1);
}

U0 A64Bit(CA64 *a,I64 code,Bool lock)
{/*Bt and its family: X0 is the old bit. One byte at a time, so the bit field
needs no alignment. Uses X1 to X5.*/
  I64 rp=A64Reg(a,a->top-1),ri=A64Reg(a,a->top-2),loop;
  A64R3(a,0x9343FC00,1,ri);	//X1=bit/8, signed
  A64R3(a,0x8B000000,1,rp,1);
  A64R3(a,0x92400800,2,ri);	//X2=bit&7
  if (code!=IC_BT) {
    A64Imm(a,5,1);
    A64R3(a,0x9AC02000,5,5,2);
  }
  loop=a->cnt;
  if (lock)
    A64LockIn(a,RT_U8,3,1);
  else
    A64Mem(a,FALSE,RT_U8,3,1,0);
  if (code!=IC_BT) {
    switch (code) {
      case IC_BTS: A64R3(a,0xAA000000,0,3,5); break;
      case IC_BTR: A64R3(a,0x8A200000,0,3,5); break;
      case IC_BTC: A64R3(a,0xCA000000,0,3,5); break;
    }
    if (lock)
      A64LockOut(a,RT_U8,0,1,loop);
    else
      A64Mem(a,TRUE,RT_U8,0,1,0);
  }
  A64R3(a,0x9AC02400,0,3,2);
  A64R3(a,0x92400000,0,0);	//AND X0,X0,#1
  A64Drop(a,2);
}

//Functions the compiler makes itself. The arguments were pushed last one first.

Bool A64Intern(CA64 *a,CIntermediateCode *ic)
{//The result is in X0. FALSE: not one of these.
  I64 i=a->top-1,code=ic->ic_code,r,r2,raw;
  switch (code) {
    case IC_BT:
    case IC_BTS:
    case IC_BTR:
    case IC_BTC:
      A64Bit(a,code,ToBool(ic->ic_flags&ICF_LOCK));
      break;
    case IC_LBTS: A64Bit(a,IC_BTS,TRUE); break;
    case IC_LBTR: A64Bit(a,IC_BTR,TRUE); break;
    case IC_LBTC: A64Bit(a,IC_BTC,TRUE); break;
    case IC_BSF: //-1 for 0
      r=A64Reg(a,i);
      A64R3(a,0xDAC00000,0,r);		//RBIT
      A64R3(a,0xDAC01000,0,0);		//CLZ
      A64R3(a,0xF1000000,A64_ZR,r);
      A64Op(a,0xDA9F0000|A64C_NE<<12);	//CSINV X0,X0,XZR,NE
      A64Drop(a,1);
      break;
    case IC_BSR: //63-CLZ, so -1 for 0
      A64R3(a,0xDAC01000,0,A64Reg(a,i));
      A64Imm(a,1,63);
      A64R3(a,0xCB000000,0,1,0);
      A64Drop(a,1);
      break;
    case IC_STRLEN:
      r=A64Reg(a,i);
      A64Imm(a,0,0);
      A64R3(a,0x38606800,1,r);		//LDRB W1,[r,X0]
      A64Op(a,0x34000061);		//CBZ W1, 3 on
      A64Op(a,0x91000400);		//ADD X0,X0,#1
      A64Op(a,0x17FFFFFD);		//B 3 back
      A64Drop(a,1);
      break;
    case IC_QUE_INIT:
      r=A64Reg(a,i);
      A64Mem(a,TRUE,RT_I64,r,r,0);
      A64Mem(a,TRUE,RT_I64,r,r,8);
      A64Drop(a,1);
      break;
    case IC_QUE_INS:
      r=A64Reg(a,i);			//Entry
      r2=A64Reg(a,i-1);			//Goes after this one
      A64Mem(a,FALSE,RT_I64,1,r2,0);
      A64Mem(a,TRUE,RT_I64,r,r2,0);
      A64Mem(a,TRUE,RT_I64,1,r,0);
      A64Mem(a,TRUE,RT_I64,r2,r,8);
      A64Mem(a,TRUE,RT_I64,r,1,8);
      A64Drop(a,2);
      break;
    case IC_QUE_INS_REV:
      r=A64Reg(a,i);
      r2=A64Reg(a,i-1);			//Goes before this one
      A64Mem(a,FALSE,RT_I64,1,r2,8);
      A64Mem(a,TRUE,RT_I64,r,1,0);
      A64Mem(a,TRUE,RT_I64,r2,r,0);
      A64Mem(a,TRUE,RT_I64,1,r,8);
      A64Mem(a,TRUE,RT_I64,r,r2,8);
      A64Drop(a,2);
      break;
    case IC_QUE_REM:
      r=A64Reg(a,i);
      A64Mem(a,FALSE,RT_I64,1,r,0);
      A64Mem(a,FALSE,RT_I64,2,r,8);
      A64Mem(a,TRUE,RT_I64,1,2,0);
      A64Mem(a,TRUE,RT_I64,2,1,8);
      A64Drop(a,1);
      break;
    case IC_TO_I64:
      A64ToD(a,0,A64Reg(a,i));
      A64R3(a,0x9E780000,0,0);
      A64Drop(a,1);
      break;
    case IC_TO_F64:
      A64R3(a,0x9E620000,0,A64Reg(a,i));
      A64FromD(a,0,0);
      A64Drop(a,1);
      break;
    case IC_TO_BOOL:
      A64R3(a,0xF1000000,A64_ZR,A64Reg(a,i));
      A64CSet(a,0,A64C_NE);
      A64Drop(a,1);
      break;
    case IC_TOUPPER:
      r=A64Reg(a,i);
      A64AddImm(a,1,r,-'a');
      A64AddImm(a,2,r,-32);
      A64Op(a,0xF100001F|25<<10|1<<5);
      A64R3(a,0x9A800000|A64C_LS<<12,0,2,r);
      A64Drop(a,1);
      break;
    case IC_ABS_I64:
      r=A64Reg(a,i);
      A64R3(a,0xF1000000,A64_ZR,r);
      A64R3(a,0xDA800400|A64C_GE<<12,0,r,r);	//CSNEG
      A64Drop(a,1);
      break;
    case IC_SIGN_I64:
      A64R3(a,0xF1000000,A64_ZR,A64Reg(a,i));
      A64CSet(a,0,A64C_GT);
      A64Op(a,0xDA9F0000|A64C_GE<<12);		//CSINV X0,X0,XZR,GE
      A64Drop(a,1);
      break;
    case IC_MIN_I64:
    case IC_MAX_I64:
    case IC_MIN_U64:
    case IC_MAX_U64:
      r=A64Reg(a,i);
      r2=A64Reg(a,i-1);
      A64R3(a,0xEB000000,A64_ZR,r,r2);
      switch (code) {
	case IC_MIN_I64: raw=A64C_LT; break;
	case IC_MAX_I64: raw=A64C_GT; break;
	case IC_MIN_U64: raw=A64C_LO; break;
	default: raw=A64C_HI;
      }
      A64R3(a,0x9A800000|raw<<12,0,r,r2);	//CSEL
      A64Drop(a,2);
      break;
    case IC_MOD_U64: //ModU64(&q,d): q/=d, returns the rest
      r=A64Reg(a,i);
      r2=A64Reg(a,i-1);
      A64Mem(a,FALSE,RT_U64,1,r,0);
      A64R3(a,0x9AC00800,2,1,r2);
      A64Mem(a,TRUE,RT_U64,2,r,0);
      A64Op(a,0x9B008000|r2<<16|1<<10|2<<5);	//X0=X1-X2*r2
      A64Drop(a,2);
      break;
    case IC_SQR_I64:
    case IC_SQR_U64:
      r=A64Reg(a,i);
      A64R3(a,0x9B007C00,0,r,r);
      A64Drop(a,1);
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
      r=A64Reg(a,i);
      r2=A64Reg(a,i-1);
      A64Mem(a,FALSE,raw,1,r,0);
      A64Mem(a,FALSE,raw,2,r2,0);
      A64Mem(a,TRUE,raw,2,r,0);
      A64Mem(a,TRUE,raw,1,r2,0);
      A64Drop(a,2);
      break;
    case IC_RDTSC:
      A64Op(a,0xD5033FDF);	//ISB
      A64Op(a,0xD53BE040);	//MRS X0,CNTVCT_EL0
      break;
    case IC_GET_RFLAGS:		//The interrupt masks
      A64Op(a,0xD53B4220);	//MRS X0,DAIF
      break;
    case IC_SET_RFLAGS:
      A64Op(a,0xD51B4220|A64Reg(a,i));
      A64Drop(a,1);
      break;
    case IC_GET_RBP: A64Mov(a,0,A64_FP); break;
    case IC_GET_RSP: A64Op(a,0x910003E0); break;
    case IC_SET_RSP:
      A64Op(a,0x9100001F|A64Reg(a,i)<<5);
      A64Drop(a,1);
      break;
    case IC_GET_RAX: break;
    default:
      return FALSE;
  }
  return TRUE;
}

U0 A64FltFun(CA64 *a,I64 code)
{
  I64 r=A64Reg(a,a->top-1);
  A64ToD(a,0,r);
  switch (code) {
    case IC_SQR:  A64Op(a,0x1E600800); break;
    case IC_ABS:  A64Op(a,0x1E60C000); break;
    case IC_SQRT: A64Op(a,0x1E61C000); break;
    default:
      LexExcept(a->cc,"ARM64 has no instruction for this function at ");
  }
  A64FromD(a,r,0);
}

//Calls, switches, the frame

U0 A64CallStart(CA64 *a,CIntermediateCode *ic)
{//Look ahead for the size of the arguments and make room for them.
  CA64Call *c=&a->c[a->calls];
  I64 depth=1,indirect=0;
  if (a->calls>=A64_CALLS)
    LexExcept(a->cc,"Calls nested too deep for ARM64 at ");
  a->calls++;
  c->args=c->cnt=0;
  c->depth=a->top;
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
	LexExcept(a->cc,"ARM64 call without an end at ");
    }
  }
  c->args-=indirect;
  c->size=(c->args+15)&~15;
  A64AddImm(a,A64_ZR,A64_ZR,-c->size);
}

U0 A64StoreArg(CA64 *a)
{//The value on top is the next argument of the innermost call.
  CA64Call *c=&a->c[a->calls-1];
  if (a->calls<1 || a->top-1!=c->depth+c->cnt || c->cnt*8>=c->args)
    LexExcept(a->cc,"ARM64 arguments out of order at ");
  A64Mem(a,TRUE,RT_I64,A64RegZ(a,a->top-1),A64_ZR,c->args-8*(c->cnt+1));
  c->cnt++;
  a->v[a->top-1].kind=A64V_ARG;
}

U0 A64CallEnd(CA64 *a,CIntermediateCode *ic,Bool has_res)
{
  CA64Call *c;
  if (a->calls<1)
    LexExcept(a->cc,"ARM64 call without a start at ");
  c=&a->c[--a->calls];
  A64AddImm(a,A64_ZR,A64_ZR,c->size);
  if (a->top!=c->depth && a->top!=c->depth-1) //-1: address of the function
    LexExcept(a->cc,"ARM64 arguments left over at ");
  if (has_res) {
    A64Push(a,A64V_REG);
    do ic=ic->next;
    while (ic->ic_code==IC_NOP1);
    if (ic->ic_code!=IC_END_EXP)
      A64Mov(a,A64Home(a,a->top-1),0);
  }
}

U0 A64Switch(CA64 *a,CIntermediateCode *ic)
{//A table of distances from itself follows the branch.
  I64 i,table,r=A64Reg(a,a->top-2);
  CCodeMisc *jt=ic->ic_data,*lb;
  CA64Val *v=&a->v[a->top-1];
  if (ic->ic_code==IC_SWITCH) {
    if (v->kind==A64V_IMM && 0<=v->val<0x1000)
      A64Op(a,0xF100001F|v->val<<10|r<<5);
    else
      A64R3(a,0xEB000000,A64_ZR,r,A64Reg(a,a->top-1));
    A64Label(a,0x54000000|A64C_HS,jt->dft,FALSE);
  }
  A64Op(a,0x10000090);			//ADR X16,table
  A64R3(a,0xB8A07800,17,16,r);		//LDRSW X17,[X16,r,LSL #2]
  A64Op(a,0x8B110210);			//ADD X16,X16,X17
  A64Op(a,0xD61F0200);			//BR X16
  table=A64Here(a);
  for (i=0;i<jt->range;i++) {
    lb=OptLabelFwd(jt->jmp_table[i]);
    if (a->final && lb->addr==INVALID_PTR)
      LexExcept(a->cc,"ARM64 label without a place at ");
    A64Op(a,lb->addr-table);
  }
  A64Drop(a,2);
}

U0 A64Enter(CA64 *a,CIntermediateCode *ic)
{
  I64 i;
  a->frame=(ic->ic_data+15)&~15+(a->saved*8+15)&~15;
  A64Op(a,0xA9BF7BFD);	//STP X29,X30,[SP,#-16]!
  A64Op(a,0x910003FD);	//MOV X29,SP
  A64AddImm(a,A64_ZR,A64_ZR,-a->frame);
  for (i=0;i<a->saved;i++)
    A64Mem(a,TRUE,RT_I64,19+i,A64_ZR,i*8);
}

U0 A64Leave(CA64 *a)
{//SP can be lower here: return from inside a switch's start and end.
  I64 i;
  if (a->saved)
    A64AddImm(a,A64_ZR,A64_FP,-a->frame);
  for (i=0;i<a->saved;i++)
    A64Mem(a,FALSE,RT_I64,19+i,A64_ZR,i*8);
  A64Op(a,0x910003BF);	//MOV SP,X29
  A64Op(a,0xA8C17BFD);	//LDP X29,X30,[SP],#16
  A64Op(a,0xD65F03C0);	//RET
}

U0 A64InsWords(CA64 *a,CIntermediateCode *ic)
{//asm {DU32 ...;} inside a function
  CAOT *t=ic->ic_data;
  I64 i;
  if (t->aot_U8s&3 || t->abss || t->next_ie!=&t->next_ie)
    LexExcept(a->cc,"ARM64 asm in a function can only be DU32 constants at ");
  for (i=0;i<t->aot_U8s;i+=4)
    A64Op(a,*(t->buf+i)(U32 *));
}

U0 A64Convert(CA64 *a,CIntermediateCode *ic)
{//The parser asked for the other kind of number.
  I64 i=a->top-1,r;
  CA64Val *v=&a->v[i];
  if (!(ic->ic_flags&(ICF_RES_TO_F64|ICF_RES_TO_INT)))
    return;
  if (v->kind==A64V_IMM) {
    if (ic->ic_flags&ICF_RES_TO_F64)
      v->val(F64)=ToF64(v->val);
    else
      v->val=ToI64(v->val(F64));
  } else {
    r=A64Reg(a,i);
    if (ic->ic_flags&ICF_RES_TO_F64) {
      A64R3(a,0x9E620000,0,r);
      A64FromD(a,r,0);
    } else {
      A64ToD(a,0,r);
      A64R3(a,0x9E780000,r,0);
    }
  }
}

U0 A64One(CA64 *a,CIntermediateCode *ic)
{//One intermediate code
  I64 code=ic->ic_code,i=a->top-1,r,off,step;
  CIntermediateCode *next;
  CCodeMisc *lb;
  CExternUsage *u;
  Bool has_res=ToBool(intermediate_code_table[code].res_cnt);
  switch (code) {
    case IC_NOP1:
    case IC_NOP2:		//Keeps the function's address, see IC_SET_RAX.
    case IC_PUSH_REGS:
      break;
    case IC_CALL_START:
      A64CallStart(a,ic);
      break;
    case IC_CALL_END:
      A64CallEnd(a,ic,TRUE);
      break;
    case IC_CALL_END2:
      A64CallEnd(a,ic,FALSE);
      break;
    case IC_ADD_RSP:
    case IC_ADD_RSP1:
      A64Drop(a,ic->ic_data>>3);
      break;
    case IC_CALL:
      A64Branch(a,0x94000000,ic->ic_data,TRUE);
      break;
    case IC_CALL_EXTERN:	//AOTGlblsResolve fills it in.
      if (a->final) {
	u=CAlloc(sizeof(CExternUsage));
	u->rip=A64Here(a);
	u->next=ic->ic_data(CHashFun *)->ext_lst;
	ic->ic_data(CHashFun *)->ext_lst=u;
      }
      A64Op(a,0x94000000);
      break;
    case IC_CALL_INDIRECT:
      if (a->calls<1)
	LexExcept(a->cc,"ARM64 call without a start at ");
      A64R3(a,0xD63F0000,0,A64Reg(a,a->c[a->calls-1].depth-1));
      break;
    case IC_SET_RAX:
      next=ic->next;
      while (next->ic_code==IC_NOP1)
	next=next->next;
      if (next->ic_code!=IC_NOP2) {
	A64Mov(a,0,A64Reg(a,i));
	A64Drop(a,1);
      }
      break;
    case IC_END_EXP:
      A64Drop(a,1);
      break;
    case IC_LABEL:
      if (a->top || a->calls)
	LexExcept(a->cc,"ARM64 values left at a label at ");
      lb=ic->ic_data;
      if (lb->type==CMT_ASM_LABEL)
	LexExcept(a->cc,"ARM64 has no asm labels in functions at ");
      lb->addr=A64Here(a);
      break;
    case IC_JMP:
      A64Label(a,0x14000000,ic->ic_data,TRUE);
      break;
    case IC_SUB_CALL:		//The start part of a switch
      A64Op(a,0x10000070);	//ADR X16, 3 on
      A64Op(a,0xF81F0FF0);	//STR X16,[SP,#-16]!
      A64Label(a,0x14000000,ic->ic_data,TRUE);
      break;
    case IC_RET:
      A64Op(a,0xF84107F0);	//LDR X16,[SP],#16
      A64Op(a,0xD61F0200);	//BR X16
      break;
    case IC_ENTER:
      A64Enter(a,ic);
      break;
    case IC_LEAVE:
      A64Leave(a);
      break;
    case IC_RETURN_VAL:
      if (a->v[i].kind==A64V_IMM)
	A64Imm(a,0,a->v[i].val);
      else
	A64Mov(a,0,A64Reg(a,i));
      A64Drop(a,1);
      break;
    case IC_RETURN_VAL2:
      break;
    case IC_SWITCH:
    case IC_NOBOUND_SWITCH:
      A64Switch(a,ic);
      break;
    case IC_ASM:
      A64InsWords(a,ic);
      break;

    case IC_IMM_I64:
    case IC_IMM_F64:
    case IC_SIZEOF:
    case IC_TYPE:
      A64Push(a,A64V_IMM,ic->ic_data);
      break;
    case IC_RBP:
      A64Push(a,A64V_FP);
      break;
    case IC_STR_CONST:
      lb=ic->ic_data;
      A64Push(a,A64V_REG);
      A64Adr(a,A64Home(a,a->top-1),lb->addr);
      break;
    case IC_ABS_ADDR:
      A64Push(a,A64V_REG);
      A64Adr(a,A64Home(a,a->top-1),ic->ic_data);
      break;
    case IC_RIP:
      A64Push(a,A64V_REG);
      A64Adr(a,A64Home(a,a->top-1),A64Here(a));
      break;
    case IC_PUSH_CMP:
      A64Push(a,A64V_REG);
      A64Mov(a,A64Home(a,a->top-1),a->cmp_r);
      break;

    case IC_HOLYC_TYPECAST:
    case IC_ADDR:
      break;
    case IC_COM:
      r=A64Reg(a,i);
      A64Op(a,0xAA2003E0|r<<16|r);
      break;
    case IC_NOT:
      r=A64Reg(a,i);
      A64R3(a,0xF1000000,A64_ZR,r);
      A64CSet(a,r,A64C_EQ);
      break;
    case IC_UNARY_MINUS:
      r=A64Reg(a,i);
      if (A64IsF64(ic)) {
	A64ToD(a,0,r);
	A64Op(a,0x1E614000);	//FNEG D0,D0
	A64FromD(a,r,0);
      } else
	A64Op(a,0xCB0003E0|r<<16|r);
      break;
    case IC_DEREF:
      r=A64Addr(a,i,&off);
      A64Mem(a,FALSE,CmpRawType(ic->ic_class),A64Home(a,i),r,off);
      a->v[i].kind=A64V_REG;
      break;
    case IC_DEREF_PP:
      A64PtrStep(a,i,ic->ic_class->size,CmpRawType(ic->ic_class),FALSE,0);
      break;
    case IC_DEREF_MM:
      A64PtrStep(a,i,-ic->ic_class->size,CmpRawType(ic->ic_class),FALSE,0);
      break;
    case IC__PP:
      A64Change(a,ic,i,0,A64StepSize(ic->ic_class),TRUE);
      break;
    case IC__MM:
      A64Change(a,ic,i,0,-A64StepSize(ic->ic_class),TRUE);
      break;
    case IC_PP_:
      A64Change(a,ic,i,0,A64StepSize(ic->ic_class),FALSE);
      break;
    case IC_MM_:
      A64Change(a,ic,i,0,-A64StepSize(ic->ic_class),FALSE);
      break;
    case IC_SHL:
    case IC_SHR:
    case IC_MUL ... IC_SUB:
      A64Binary(a,ic);
      break;
    case IC_SHL_CONST:
    case IC_SHR_CONST:
      A64ShiftConst(a,ic);
      break;
    case IC_EQU_EQU ... IC_LESS_EQU:
      off=A64Cmp(a,ic,code-IC_EQU_EQU);
      A64CSet(a,A64Home(a,a->top-2),off);
      A64Drop(a,1);
      break;
    case IC_AND_AND:
    case IC_OR_OR:
    case IC_XOR_XOR:
      A64Bool(a,code);
      break;
    case IC_ASSIGN:
    case IC_ASSIGN_PP:
    case IC_ASSIGN_MM:
      A64Assign(a,ic);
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
      A64Change(a,ic,i-1,r,0,FALSE);
      A64Drop(a,1);
      break;

    case IC_BR_ZERO:
    case IC_BR_NOT_ZERO:
      if (a->v[i].kind==A64V_IMM) {	//while (TRUE)
	if ((!a->v[i].val)==(code==IC_BR_ZERO))
	  A64Label(a,0x14000000,ic->ic_data,TRUE);
      } else
	A64Label(a,0xB4000000|(code-IC_BR_ZERO)<<24|A64Reg(a,i),
	      ic->ic_data,FALSE);
      A64Drop(a,1);
      break;
    case IC_BR_EQU_EQU ... IC_BR_LESS_EQU:
      off=A64Cmp(a,ic,code-IC_BR_EQU_EQU);
      A64Label(a,0x54000000|off,ic->ic_data,FALSE);
      A64Drop(a,2);
      break;
    case IC_BR_EQU_EQU2 ... IC_BR_LESS_EQU2:
      off=A64Cmp(a,ic,code-IC_BR_EQU_EQU2);
      A64Label(a,0x54000000|off,ic->ic_data,FALSE);
      A64Mov(a,A64Home(a,a->top-2),a->cmp_r);
      a->v[a->top-2].kind=A64V_REG;
      A64Drop(a,1);
      break;
    case IC_BR_AND_ZERO:
    case IC_BR_AND_NOT_ZERO:
      r=A64Reg(a,i-1);
      A64R3(a,0xEA000000,A64_ZR,r,A64Reg(a,i));	//TST
      A64Label(a,0x54000000|(code-IC_BR_AND_ZERO),ic->ic_data,FALSE);
      A64Drop(a,2);
      break;
    case IC_BR_MM_ZERO:
    case IC_BR_MM_NOT_ZERO:
      A64Change(a,ic,i,0,-A64StepSize(ic->ic_class),FALSE);
      A64Label(a,0xB4000000|(code-IC_BR_MM_ZERO)<<24|A64Reg(a,i),
	    ic->ic_data,FALSE);
      A64Drop(a,1);
      break;
    case IC_BR_BT ... IC_BR_NOT_BTC:
      step=code-IC_BR_BT;
      A64Bit(a,IC_BT+(step&3),ToBool(ic->ic_flags&ICF_LOCK));
      if (step<4)
	A64Label(a,0xB5000000,ic->ic_data,FALSE);
      else
	A64Label(a,0xB4000000,ic->ic_data,FALSE);
      break;
    case IC_SQR ... IC_ATAN:
      A64FltFun(a,code);
      break;
    default:
      if (!A64Intern(a,ic)) {
	PrintErr("Not on ARM64 yet: %s\n",intermediate_code_table[code].name);
	LexExcept(a->cc,"Not on ARM64 yet at ");
      }
      has_res=FALSE;
  }
  if (has_res || IC_BR_EQU_EQU2<=code<=IC_BR_LESS_EQU2)
    A64Convert(a,ic);
  if (ic->ic_flags&ICF_PUSH_RES && code!=IC_NOP1)
    A64StoreArg(a);
}

U0 A64Pass(CA64 *a)
{
  CIntermediateCode *ic;
  CCodeMisc *lb;
  I64 i;
  U32 *s;
  a->cnt=a->top=a->calls=a->regs=0;
  for (ic=a->cc->coc.coc_head.next;ic->ic_code;ic=ic->next)
    A64One(a,ic);
  for (lb=a->cc->coc.coc_next_misc;lb!=&a->cc->coc.coc_next_misc;lb=lb->next)
    if (lb->type==CMT_STR_CONST) {
      lb->addr=A64Here(a);
      s=CAlloc((lb->st_len+3)&~3);
      MemCpy(s,lb->str,lb->st_len);
      for (i=0;i<(lb->st_len+3)>>2;i++)
	A64Op(a,s[i]);
      Free(s);
    }
}

U0 A64Fun(CCmpCtrl *cc)
{//Compile the function just parsed and store it in the module.
  CA64 *a;
  CHashFun *f=cc->htc.fun;
  CIntermediateCode *ic,*prev;
  CCodeMisc *lb;
  I64 i,n;
  if (Bt(&f->flags,Ff_INTERRUPT))
    LexExcept(cc,"No interrupt functions on ARM64 yet at ");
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
    if (ic->ic_code==IC_RETURN_VAL && ic->ic_class && (prev=OptLag2(ic))) {
      if (ic->ic_class->raw_type==RT_F64) {
	if (prev->ic_class->raw_type!=RT_F64)
	  prev->ic_flags|=ICF_RES_TO_F64;
      } else if (prev->ic_class->raw_type==RT_F64)
	prev->ic_flags|=ICF_RES_TO_INT;
    }

  a=CAlloc(sizeof(CA64));
  a->cc=cc;
  a->rip=cc->aotc->rip;
  a->max_cnt=256;
  a->buf=MAlloc(a->max_cnt*sizeof(U32));
  A64Pass(a);
  a->saved=a->regs;
  A64Pass(a);
  n=a->cnt;
  a->final=TRUE;
  A64Pass(a);
  if (a->cnt!=n || a->regs!=a->saved)
    LexExcept(cc,"ARM64 passes differ at ");
  for (i=0;i<n;i++)
    AOTStoreCodeU32(cc,a->buf[i]);
  Free(a->buf);
  Free(a);
  COCDel(cc,&cc->coc);
}

I64 A64Compile(U8 *project,U8 *output,I64 base=0x40200000)
{/*Compile a project to a plain memory image for ARM64. Its first bytes must
be the asm header, see ::/System/Arch/Arm64/Boot.HC. base is the address it is
loaded at, a multiple of 4096: only pointers in data depend on it.
Returns zero on success.*/
  CCmpCtrl *cc=CmpCtrlNew(MStrPrint("#include \"%s\"",project),
	CCF_AOT_COMPILE|CCF_ARM64);
  CAOT *a;
  CAOTImportExport *e,*next;
  CAOTAbsAddr *f;
  I64 res=1;
  QueIns(cc,Fs->last_cc);
  a=CmpJoin(cc,CMPF_LEX_FIRST);
  QueRem(cc);
  if (a) {
    if (!cc->error_cnt && !(base&4095)) {
      res=0;
      if (a->org!=INVALID_PTR || a->heap_glbls)
	res=1;
      for (e=a->next_ie;e!=&a->next_ie;e=e->next)
	if (e->type==IET_MAIN) {
	  PrintErr("ARM64: code outside a function at %X\n",e->rip);
	  res=1;
	} else if (e->type!=IET_REL32_EXPORT) {
	  PrintErr("ARM64: undefined %s\n",e->str);
	  res=1;
	} else if (!res)
	  Print("%08X %s\n",base+e->rip,e->str);
      for (f=a->abss;f;f=f->next)
	if (f->type==AAT_ADD_U64)
	  *(a->buf+f->rip)(I64 *)+=base;
	else {
	  PrintErr("ARM64: 32-bit address at %X\n",f->rip);
	  res=1;
	}
      if (!res && !FileWrite(output,a->buf,a->aot_U8s))
	res=1;
    }
    for (e=a->next_ie;e!=&a->next_ie;e=next) {
      next=e->next;
      Free(e->src_link);
      Free(e->str);
      Free(e);
    }
    LinkedLstDel(a->abss);
    Free(a->buf);
    QueDel(a);
    Free(a);
  }
  CmpCtrlDel(cc);
  if (res)
    PrintErr("ARM64 compile or write failed: %s\n",project);
  return res;
}

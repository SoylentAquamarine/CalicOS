/*RISC-V (RV64) for the Calico C compiler: the instruction encoder and a small
assembler. See docs/riscv/PLAN.md. This is the first part of the RISC-V back
end; the code generator (RvFun) comes on top of it.

Nothing here is used when x86-64 code is compiled. The flag that will choose
this back end is CCF_RISCV=0x40000000000, beside CCF_EFI (CompilerA.HH).

Every instruction is one 32-bit word. The short 16-bit forms (C) are never
written, so the size of code never depends on a distance.

The assembler reads text, one instruction a line:
  loop:	addi	a0,a0,-1	# a comment, also after //
	bnez	a0,loop
	ld	ra,8(sp)
	.word	0x1234		.dword, and .asciz "text\n" too
Registers: x0 to x31 and f0 to f31, or their usual names (zero ra sp gp tp
t0-t6 s0-s11 fp a0-a7, ft0-ft11 fs0-fs11 fa0-fa7). A branch or jump goes to a
label, or to a number: the distance in bytes from the instruction itself.
It knows RV64I, M, A, D (F64 only), Zicsr, Zifencei, the supervisor
instructions and the usual short names (li, la, mv, call, ret, beqz ...).

The table below has a line for each form: name, operands, the fixed bits.
Letters in the operands:
  d s t   whole-number register into bits 7, 15, 20     D S T   F64 register
  V       F64 register into bits 15 and 20
  j       number -2048 to 2047 into bits 20             q   the same, for a store
  > <     shift distance 0 to 63, 0 to 31               u   number of 20 bits
  p a     target of a branch (4 KB), of jal (1 MB)      Z   number 0 to 31 into bits 15
  E       control register, name or number
  m n     rounding, may be left out: then "dyn" (m) or 0 (n)
  I       any 64-bit number: li                         A C  target of la, call (2 GB)
  w W     .word, .dword
*/

#define RV_NAME		32	//Longest name of a label, with its zero
#define RV_LINE		256
#define RV_LABELS	512

#define RV_ROUND "rne rtz rdn rup rmm - - dyn"

//The fixed bits of the instructions the compiler itself writes
#define RV_LUI		0x00000037
#define RV_AUIPC	0x00000017
#define RV_JAL		0x0000006F
#define RV_JALR		0x00000067
#define RV_ADDI		0x00000013
#define RV_SLLI		0x00001013
#define RV_ADDIW	0x0000001B

//Registers by number
#define RVR_ZERO	0
#define RVR_RA		1
#define RVR_SP		2
#define RVR_TP		4
#define RVR_T0		5
#define RVR_S0		8
#define RVR_S1		9
#define RVR_A0		10

class CRvLabel
{
  U8	name[RV_NAME];
  I64	addr;
};

class CRv
{
  U32	*buf;
  I64	cnt,max_cnt,	//Words in buf
	base,		//Address of buf[0]
	errs,labels;
  U8	*why;		//What was wrong with the last line
  Bool	final,quiet;
  CRvLabel *lb;
};

U8 *RvTab(I64 i)
{//Part i of the instruction table, NULL after the last
  switch (i) {
    case 0: return //RV32I
	  "lui d,u 37\nauipc d,u 17\njal d,a 6F\njal a EF\n"
	  "jalr d,j(s) 67\njalr s E7\n"
	  "beq s,t,p 63\nbne s,t,p 1063\nblt s,t,p 4063\nbge s,t,p 5063\n"
	  "bltu s,t,p 6063\nbgeu s,t,p 7063\n"
	  "lb d,j(s) 3\nlh d,j(s) 1003\nlw d,j(s) 2003\nlbu d,j(s) 4003\n"
	  "lhu d,j(s) 5003\n"
	  "sb t,q(s) 23\nsh t,q(s) 1023\nsw t,q(s) 2023\n"
	  "addi d,s,j 13\nslti d,s,j 2013\nsltiu d,s,j 3013\nxori d,s,j 4013\n"
	  "ori d,s,j 6013\nandi d,s,j 7013\n"
	  "slli d,s,> 1013\nsrli d,s,> 5013\nsrai d,s,> 40005013\n"
	  "add d,s,t 33\nsub d,s,t 40000033\nsll d,s,t 1033\nslt d,s,t 2033\n"
	  "sltu d,s,t 3033\nxor d,s,t 4033\nsrl d,s,t 5033\nsra d,s,t 40005033\n"
	  "or d,s,t 6033\nand d,s,t 7033\n"
	  "fence - FF0000F\necall - 73\nebreak - 100073\n";
    case 1: return //RV64I, M
	  "lwu d,j(s) 6003\nld d,j(s) 3003\nsd t,q(s) 3023\n"
	  "addiw d,s,j 1B\nslliw d,s,< 101B\nsrliw d,s,< 501B\n"
	  "sraiw d,s,< 4000501B\n"
	  "addw d,s,t 3B\nsubw d,s,t 4000003B\nsllw d,s,t 103B\n"
	  "srlw d,s,t 503B\nsraw d,s,t 4000503B\n"
	  "mul d,s,t 2000033\nmulh d,s,t 2001033\nmulhsu d,s,t 2002033\n"
	  "mulhu d,s,t 2003033\ndiv d,s,t 2004033\ndivu d,s,t 2005033\n"
	  "rem d,s,t 2006033\nremu d,s,t 2007033\n"
	  "mulw d,s,t 200003B\ndivw d,s,t 200403B\ndivuw d,s,t 200503B\n"
	  "remw d,s,t 200603B\nremuw d,s,t 200703B\n";
    case 2: return //Zicsr, Zifencei, supervisor and machine
	  "csrrw d,E,s 1073\ncsrrs d,E,s 2073\ncsrrc d,E,s 3073\n"
	  "csrrwi d,E,Z 5073\ncsrrsi d,E,Z 6073\ncsrrci d,E,Z 7073\n"
	  "csrr d,E 2073\ncsrw E,s 1073\ncsrs E,s 2073\ncsrc E,s 3073\n"
	  "csrwi E,Z 5073\ncsrsi E,Z 6073\ncsrci E,Z 7073\n"
	  "fence.i - 100F\nsret - 10200073\nmret - 30200073\n"
	  "wfi - 10500073\nsfence.vma s,t 12000073\n";
    case 3: return //A: bits 27 and up say which, bits 12 to 14 the size
	  "lr.w d,(s) 1000202F\nsc.w d,t,(s) 1800202F\n"
	  "amoswap.w d,t,(s) 800202F\namoadd.w d,t,(s) 202F\n"
	  "amoxor.w d,t,(s) 2000202F\namoand.w d,t,(s) 6000202F\n"
	  "amoor.w d,t,(s) 4000202F\namomin.w d,t,(s) 8000202F\n"
	  "amomax.w d,t,(s) A000202F\namominu.w d,t,(s) C000202F\n"
	  "amomaxu.w d,t,(s) E000202F\n"
	  "lr.d d,(s) 1000302F\nsc.d d,t,(s) 1800302F\n"
	  "amoswap.d d,t,(s) 800302F\namoadd.d d,t,(s) 302F\n"
	  "amoxor.d d,t,(s) 2000302F\namoand.d d,t,(s) 6000302F\n"
	  "amoor.d d,t,(s) 4000302F\namomin.d d,t,(s) 8000302F\n"
	  "amomax.d d,t,(s) A000302F\namominu.d d,t,(s) C000302F\n"
	  "amomaxu.d d,t,(s) E000302F\n";
    case 4: return //D
	  "fld D,j(s) 3007\nfsd T,q(s) 3027\n"
	  "fadd.d D,S,Tm 2000053\nfsub.d D,S,Tm A000053\n"
	  "fmul.d D,S,Tm 12000053\nfdiv.d D,S,Tm 1A000053\n"
	  "fsqrt.d D,Sm 5A000053\n"
	  "fsgnj.d D,S,T 22000053\nfsgnjn.d D,S,T 22001053\n"
	  "fsgnjx.d D,S,T 22002053\nfmin.d D,S,T 2A000053\n"
	  "fmax.d D,S,T 2A001053\n"
	  "fmv.d D,V 22000053\nfneg.d D,V 22001053\nfabs.d D,V 22002053\n"
	  "feq.d d,S,T A2002053\nflt.d d,S,T A2001053\nfle.d d,S,T A2000053\n"
	  "fclass.d d,S E2001053\n"
	  "fcvt.w.d d,Sm C2000053\nfcvt.wu.d d,Sm C2100053\n"
	  "fcvt.l.d d,Sm C2200053\nfcvt.lu.d d,Sm C2300053\n"
	  "fcvt.d.w D,sn D2000053\nfcvt.d.wu D,sn D2100053\n"
	  "fcvt.d.l D,sm D2200053\nfcvt.d.lu D,sm D2300053\n"
	  "fmv.x.d d,S E2000053\nfmv.d.x D,s F2000053\n";
    case 5: return //Short names
	  "nop - 13\nret - 8067\nli d,I 0\nla d,A 0\ncall C 0\n"
	  "mv d,s 13\nnot d,s FFF04013\nneg d,t 40000033\nnegw d,t 4000003B\n"
	  "sext.w d,s 1B\nseqz d,s 103013\nsnez d,t 3033\nsltz d,s 2033\n"
	  "sgtz d,t 2033\n"
	  "j a 6F\njr s 67\n"
	  "beqz s,p 63\nbnez s,p 1063\nbgez s,p 5063\nbltz s,p 4063\n"
	  "blez t,p 5063\nbgtz t,p 4063\n"
	  "bgt t,s,p 4063\nble t,s,p 5063\nbgtu t,s,p 6063\nbleu t,s,p 7063\n"
	  ".word w 0\n.dword W 0\n";
  }
  return NULL;
}

U8 *RvXNames()
{//Whole-number registers, x0 first
  return "zero ra sp gp tp t0 t1 t2 s0 s1 a0 a1 a2 a3 a4 a5 a6 a7 "
	"s2 s3 s4 s5 s6 s7 s8 s9 s10 s11 t3 t4 t5 t6";
}

U8 *RvFNames()
{//F64 registers, f0 first
  return "ft0 ft1 ft2 ft3 ft4 ft5 ft6 ft7 fs0 fs1 fa0 fa1 fa2 fa3 fa4 fa5 "
	"fa6 fa7 fs2 fs3 fs4 fs5 fs6 fs7 fs8 fs9 fs10 fs11 ft8 ft9 ft10 ft11";
}

U8 *RvCsrTab()
{//Names of control registers with their numbers
  return "fflags 1 frm 2 fcsr 3 cycle C00 time C01 instret C02 "
	"sstatus 100 sie 104 stvec 105 scounteren 106 sscratch 140 "
	"sepc 141 scause 142 stval 143 sip 144 satp 180 "
	"mstatus 300 misa 301 medeleg 302 mideleg 303 mie 304 mtvec 305 "
	"mcounteren 306 mscratch 340 mepc 341 mcause 342 mtval 343 mip 344 "
	"mvendorid F11 marchid F12 mimpid F13 mhartid F14 ";
}

//**** The encoder: each gives the word, or -1 if a number doesn't fit

I64 RvEncI(I64 w,I64 imm)
{//A number of 12 bits with sign in bits 20 to 31
  if (imm<-2048 || imm>2047)
    return -1;
  return w|(imm&0xFFF)<<20;
}

I64 RvEncS(I64 w,I64 imm)
{//The same number as a store has it: bits 25 to 31 and 7 to 11
  if (imm<-2048 || imm>2047)
    return -1;
  return w|(imm>>5&0x7F)<<25|(imm&31)<<7;
}

I64 RvEncB(I64 w,I64 off)
{//Distance of a branch: even, -4096 to 4094
  if (off&1 || off<-4096 || off>4094)
    return -1;
  return w|(off>>12&1)<<31|(off>>5&63)<<25|(off>>1&15)<<8|(off>>11&1)<<7;
}

I64 RvEncJ(I64 w,I64 off)
{//Distance of jal: even, 1 MB either way
  if (off&1 || off<-0x100000 || off>0xFFFFE)
    return -1;
  return w|(off>>20&1)<<31|(off>>1&0x3FF)<<21|(off>>11&1)<<20|
	(off>>12&0xFF)<<12;
}

I64 RvEncPair(I64 w1,I64 w2,I64 off,I64 *_second)
{/*Two instructions that reach 2 GB either way: w1 (auipc or lui) gets the
upper 20 bits, w2 the lower 12 in bits 20 and up (addi, jalr, a load).*/
  I64 lo=off&0xFFF;
  if (lo&0x800)
    lo-=0x1000;
  if (off-lo<-0x80000000 || off-lo>0x7FFFFFFF)
    return -1;
  *_second=w2|(lo&0xFFF)<<20;
  return w1|((off-lo)>>12&0xFFFFF)<<12;
}

U0 RvOp(CRv *rv,I64 w)
{//Store one word
  U32 *b;
  if (rv->cnt==rv->max_cnt) {
    b=MAlloc(rv->max_cnt*2*sizeof(U32));
    MemCpy(b,rv->buf,rv->max_cnt*sizeof(U32));
    Free(rv->buf);
    rv->buf=b;
    rv->max_cnt*=2;
  }
  rv->buf[rv->cnt++]=w;
}

I64 RvHere(CRv *rv)
{//The address of the next word
  return rv->base+rv->cnt*4;
}

U0 RvLi(CRv *rv,I64 rd,I64 v)
{/*rd=v in 1 to 8 instructions; how many depends on v only. 32 bits: lui and
addiw. More: the upper part first, shifted left, then the lowest 12 bits.*/
  I64 lo=v&0xFFF,hi,sh=12;
  if (lo&0x800)
    lo-=0x1000;
  if (v>=-0x80000000 && v<=0x7FFFFFFF) {
    hi=(v-lo)>>12&0xFFFFF;
    if (hi) {
      RvOp(rv,RV_LUI|hi<<12|rd<<7);
      if (lo)
	RvOp(rv,RV_ADDIW|(lo&0xFFF)<<20|rd<<15|rd<<7);
    } else
      RvOp(rv,RV_ADDI|(lo&0xFFF)<<20|rd<<7);
  } else {
    hi=(v-lo)>>12;	//v-lo may wrap past the largest number: that is wanted
    while (!(hi&1)) {
      hi>>=1;
      sh++;
    }
    RvLi(rv,rd,hi);
    RvOp(rv,RV_SLLI|sh<<20|rd<<15|rd<<7);
    if (lo)
      RvOp(rv,RV_ADDI|(lo&0xFFF)<<20|rd<<15|rd<<7);
  }
}

//**** The assembler

Bool RvIsWord(I64 ch)
{//A character of a name or number
  if (ch>='a' && ch<='z' || ch>='A' && ch<='Z' || ch>='0' && ch<='9' ||
	ch=='_' || ch=='.')
    return TRUE;
  return FALSE;
}

U8 *RvSkip(U8 *s)
{//Past spaces
  while (*s==CH_SPACE || *s=='\t' || *s=='\r')
    s++;
  return s;
}

I64 RvWord(U8 *s,U8 *dst)
{//Copy the name at s to dst. Returns its length; 0: none or too long.
  I64 n=0;
  while (RvIsWord(s[n])) {
    if (n==RV_NAME-1) {
      *dst=0;
      return 0;
    }
    dst[n]=s[n];
    n++;
  }
  dst[n]=0;
  return n;
}

I64 RvLstFind(U8 *lst,U8 *name)
{//Which word of lst, words with a space between, is name? -1: none
  I64 i=0,n=StrLen(name);
  while (n && *lst) {
    if (!StrNCmp(lst,name,n)) {
      if (lst[n]==CH_SPACE || !lst[n])
	return i;
    }
    while (*lst && *lst!=CH_SPACE)
      lst++;
    if (*lst)
      lst++;
    i++;
  }
  return -1;
}

I64 RvNum(U8 **_s,I64 *_v)
{/*A number at *_s: decimal or 0x, a minus in front allowed. Returns 0: no
number; 1: it is in *_v; 2: the same, but it is 2 to the power 63 or more
and *_v holds its 64 bits. Moves *_s past it.*/
  U8 *s=*_s;
  I64 v=0,d,n=0,res=1;
  Bool neg=FALSE;
  if (*s=='-') {
    neg=TRUE;
    s++;
  }
  if (*s=='0' && (s[1]=='x' || s[1]=='X')) {
    s+=2;
    while (RvIsWord(*s)) {
      d=*s++;
      if (d>='0' && d<='9')
	d-='0';
      else if (d>='a' && d<='f')
	d-='a'-10;
      else if (d>='A' && d<='F')
	d-='A'-10;
      else
	return 0;
      if (v>>60&15)
	return 0;
      v=v<<4|d;
      n++;
    }
  } else
    while (RvIsWord(*s)) {
      d=*s++;
      if (d<'0' || d>'9')
	return 0;
      d-='0';
      if (v<0 || v>0x1999999999999999 || v==0x1999999999999999 && d>5)
	return 0;
      v=v*10+d;
      n++;
    }
  if (!n)
    return 0;
  if (neg) {
    if (v<0 && v!=I64_MIN)
      return 0;
    v=-v;
  } else if (v<0)
    res=2;
  *_s=s;
  *_v=v;
  return res;
}

I64 RvReg(U8 **_s,Bool f)
{//The register named at *_s, 0 to 31, or -1. f: an F64 register.
  U8 b[RV_NAME],*s=*_s;
  I64 n=RvWord(s,b),r,c='x';
  if (f) {
    r=RvLstFind(RvFNames,b);
    c='f';
  } else {
    r=RvLstFind(RvXNames,b);
    if (r<0 && !StrCmp(b,"fp"))
      r=8;
  }
  if (r<0 && b[0]==c && b[1]>='0' && b[1]<='9') {
    if (n==2)
      r=b[1]-'0';
    else if (n==3 && b[1]!='0' && b[2]>='0' && b[2]<='9') {
      r=(b[1]-'0')*10+b[2]-'0';
      if (r>31)
	r=-1;
    }
  }
  if (r>=0)
    *_s=s+n;
  return r;
}

I64 RvCsr(U8 **_s)
{//A control register at *_s: its number, or -1
  U8 b[RV_NAME],*s=*_s,*t=RvCsrTab;
  I64 n=RvWord(s,b),v;
  if (!n)
    return -1;
  if (b[0]<'0' || b[0]>'9') {
    while (*t) {
      if (!StrNCmp(t,b,n)) {
	if (t[n]==CH_SPACE) {
	  t+=n+1;
	  v=0;
	  while (*t!=CH_SPACE) {
	    if (*t<='9')
	      v=v<<4+*t-'0';
	    else
	      v=v<<4+*t-'A'+10;
	    t++;
	  }
	  *_s=s+n;
	  return v;
	}
      }
      while (*t!=CH_SPACE)	//Past the name, then past the number
	t++;
      t++;
      while (*t!=CH_SPACE)
	t++;
      t++;
    }
    return -1;
  }
  if (RvNum(&s,&v)!=1 || v<0 || v>4095)
    return -1;
  *_s=s;
  return v;
}

Bool RvTarget(CRv *rv,U8 **_s,I64 pc,I64 *_off)
{//A label or a number at *_s: the distance from pc
  U8 b[RV_NAME],*s=*_s;
  I64 i,n;
  if (*s=='-' || *s>='0' && *s<='9') {
    if (RvNum(&s,_off)!=1) {
      rv->why="that is no number";
      return FALSE;
    }
    *_s=s;
    return TRUE;
  }
  n=RvWord(s,b);
  if (!n) {
    rv->why="a label or a distance is missing";
    return FALSE;
  }
  *_s=s+n;
  *_off=0;
  if (!rv->final)	//First pass: only the size counts
    return TRUE;
  for (i=0;i<rv->labels;i++)
    if (!StrCmp(rv->lb[i].name,b)) {
      *_off=rv->lb[i].addr-pc;
      return TRUE;
    }
  rv->why="there is no such label";
  return FALSE;
}

Bool RvOperands(CRv *rv,U8 *p,U8 *s,I64 w,I64 pc)
{/*Read the operands at s as the letters at p say, put them into the word w
and store the instruction. FALSE: they don't fit this form, rv->why says why
and nothing is stored.*/
  I64 r,v,k,kind=0,w2=-1,rd=0,off;
  U8 b[RV_NAME];
  rv->why="the operands don't fit the instruction";
  if (*p=='-')
    p++;
  while (*p) {
    s=RvSkip(s);
    switch (*p) {
      case 'd':
      case 's':
      case 't':
      case 'D':
      case 'S':
      case 'T':
      case 'V':
	if (*p<'a' || *p=='V')
	  r=RvReg(&s,TRUE);
	else
	  r=RvReg(&s,FALSE);
	if (r<0)
	  return FALSE;
	switch (*p) {
	  case 'd':
	  case 'D':
	    rd=r;
	    w|=r<<7;
	    break;
	  case 's':
	  case 'S':
	    w|=r<<15;
	    break;
	  case 't':
	  case 'T':
	    w|=r<<20;
	    break;
	  case 'V':
	    w|=r<<15|r<<20;
	    break;
	}
	break;
      case 'j':
      case 'q':
	v=0;
	if (*s!='(' || p[1]!='(') {
	  if (RvNum(&s,&v)!=1)
	    return FALSE;
	}
	if (*p=='j')
	  w=RvEncI(w,v);
	else
	  w=RvEncS(w,v);
	if (w<0) {
	  rv->why="the number doesn't fit in 12 bits";
	  return FALSE;
	}
	break;
      case '>':
      case '<':
      case 'Z':
      case 'u':
	if (RvNum(&s,&v)!=1)
	  return FALSE;
	k=31;
	if (*p=='>')
	  k=63;
	else if (*p=='u')
	  k=0xFFFFF;
	if (v<0 || v>k) {
	  rv->why="the number is too large or negative";
	  return FALSE;
	}
	if (*p=='Z')
	  w|=v<<15;
	else if (*p=='u')
	  w|=v<<12;
	else
	  w|=v<<20;
	break;
      case 'E':
	v=RvCsr(&s);
	if (v<0) {
	  rv->why="that is no control register";
	  return FALSE;
	}
	w|=v<<20;
	break;
      case 'm':
      case 'n':
	v=7;
	if (*p=='n')
	  v=0;
	if (*s) {
	  if (*s!=',')
	    return FALSE;
	  s=RvSkip(s+1);
	  k=RvWord(s,b);
	  v=RvLstFind(RV_ROUND,b);
	  if (v<0 || b[0]=='-') {
	    rv->why="that is no rounding mode";
	    return FALSE;
	  }
	  s+=k;
	}
	w|=v<<12;
	break;
      case 'p':
      case 'a':
      case 'A':
      case 'C':
	if (!RvTarget(rv,&s,pc,&off))
	  return FALSE;
	switch (*p) {
	  case 'p':
	    w=RvEncB(w,off);
	    break;
	  case 'a':
	    w=RvEncJ(w,off);
	    break;
	  case 'A':
	    w=RvEncPair(RV_AUIPC|rd<<7,RV_ADDI|rd<<15|rd<<7,off,&w2);
	    break;
	  case 'C':
	    w=RvEncPair(RV_AUIPC|RVR_RA<<7,RV_JALR|RVR_RA<<15|RVR_RA<<7,
		  off,&w2);
	    break;
	}
	if (w<0) {
	  rv->why="the target is too far away, or at an odd distance";
	  return FALSE;
	}
	break;
      case 'I':
      case 'W':
	if (!RvNum(&s,&v)) {
	  rv->why="that is no number of 64 bits";
	  return FALSE;
	}
	kind=*p;
	break;
      case 'w':
	if (RvNum(&s,&v)!=1 || v<-0x80000000 || v>0xFFFFFFFF) {
	  rv->why="that is no number of 32 bits";
	  return FALSE;
	}
	w=v&0xFFFFFFFF;
	break;
      default:	//A comma or a bracket
	if (*s!=*p)
	  return FALSE;
	s++;
    }
    p++;
  }
  if (*RvSkip(s))
    return FALSE;
  if (kind=='I')
    RvLi(rv,rd,v);
  else if (kind=='W') {
    RvOp(rv,v&0xFFFFFFFF);
    RvOp(rv,v>>32&0xFFFFFFFF);
  } else {
    RvOp(rv,w);
    if (w2>=0)
      RvOp(rv,w2);
  }
  return TRUE;
}

Bool RvIns(CRv *rv,U8 *name,U8 *ops)
{//One instruction: try each form the table has under this name.
  I64 g=0,n=StrLen(name),w,d;
  U8 *t,pat[16],*q;
  rv->why="there is no such instruction";
  while (t=RvTab(g++))
    while (*t) {
      if (!StrNCmp(t,name,n)) {
	if (t[n]==CH_SPACE) {
	  t+=n+1;
	  q=pat;
	  while (*t!=CH_SPACE)
	    *q++=*t++;
	  *q=0;
	  t++;
	  w=0;
	  while (*t!='\n') {
	    d=*t++;
	    if (d<='9')
	      w=w<<4+d-'0';
	    else
	      w=w<<4+d-'A'+10;
	  }
	  if (RvOperands(rv,pat,ops,w,RvHere(rv)))
	    return TRUE;
	}
      }
      while (*t!='\n')
	t++;
      t++;
    }
  return FALSE;
}

Bool RvText(CRv *rv,U8 *s)
{//.asciz "text": the characters, a zero, and zeros up to a multiple of 4.
//Only \n is special. The text ends at the last quote of the line.
  U8 *e,*b,*d;
  I64 i,n;
  rv->why=".asciz wants a text in quotes";
  s=RvSkip(s);
  if (*s!='"')
    return FALSE;
  s++;
  e=s+StrLen(s);
  while (e>s && *RvSkip(e-1)==0)	//Spaces after the last quote
    e--;
  e--;
  if (e<s || *e!='"')
    return FALSE;
  b=CAlloc(e-s+8);
  d=b;
  while (s<e)
    if (*s=='\\' && s[1]=='n') {
      *d++='\n';
      s+=2;
    } else
      *d++=*s++;
  n=(d-b+4)>>2;
  for (i=0;i<n;i++)
    RvOp(rv,b[i*4]|b[i*4+1]<<8|b[i*4+2]<<16|b[i*4+3]<<24);
  Free(b);
  return TRUE;
}

U0 RvErr(CRv *rv,I64 ln,Bool always=FALSE)
{//Count a mistake. The first pass leaves that to the final one.
  if (rv->final || always) {
    rv->errs++;
    if (!rv->quiet)
      PrintErr("RISC-V line %d: %s\n",ln,rv->why);
  }
}

U0 RvLine(CRv *rv,U8 *s,I64 ln)
{//One line of text
  U8 name[RV_NAME],*q;
  I64 i,n;
  s=RvSkip(s);
  n=RvWord(s,name);
  if (n && s[n]==':') {
    if (!rv->final) {
      for (i=0;i<rv->labels;i++)
	if (!StrCmp(rv->lb[i].name,name)) {
	  rv->why="this label is there twice";
	  RvErr(rv,ln,TRUE);
	}
      if (rv->labels==RV_LABELS) {
	rv->why="too many labels";
	RvErr(rv,ln,TRUE);
      } else {
	StrCpy(rv->lb[rv->labels].name,name);
	rv->lb[rv->labels++].addr=RvHere(rv);
      }
    }
    s=RvSkip(s+n+1);
    n=RvWord(s,name);
  }
  if (n && !StrCmp(name,".asciz")) {
    if (RvText(rv,s+n))
      return;
    //No text in quotes: goes on as an unknown instruction.
  }
  for (q=s;*q;q++)
    if (*q=='#' || *q=='/' && q[1]=='/') {
      *q=0;
      break;
    }
  n=RvWord(s,name);
  if (!n) {
    if (*RvSkip(s)) {
      rv->why="that is no instruction";
      RvErr(rv,ln);
    }
    return;
  }
  q=s+n;
  if (*q && RvSkip(q)==q) {	//Something glued to the name
    rv->why="that is no instruction";
    RvErr(rv,ln);
    return;
  }
  if (!RvIns(rv,name,RvSkip(q)))
    RvErr(rv,ln);
}

U0 RvPass(CRv *rv,U8 *src,Bool final)
{
  U8 line[RV_LINE];
  I64 n,ln=0;
  Bool big;
  rv->cnt=0;
  rv->final=final;
  while (*src) {
    ln++;
    n=0;
    big=FALSE;
    while (*src && *src!='\n') {
      if (n<RV_LINE-1)
	line[n++]=*src;
      else
	big=TRUE;
      src++;
    }
    if (*src)
      src++;
    line[n]=0;
    if (big) {
      rv->why="the line is too long";
      RvErr(rv,ln);
    } else
      RvLine(rv,line,ln);
  }
}

public I64 RvAsmBuf(U8 *src,I64 base,U32 **_words,I64 *_cnt,Bool quiet=FALSE)
{/*Assemble RISC-V text for the address base. *_words gets the 32-bit words
(Free them) and *_cnt how many. Returns the number of mistakes; then there
are no words. Each mistake is printed with its line unless quiet.*/
  CRv *rv=CAlloc(sizeof(CRv));
  I64 n,res;
  rv->base=base;
  rv->quiet=quiet;
  rv->max_cnt=64;
  rv->buf=MAlloc(rv->max_cnt*sizeof(U32));
  rv->lb=MAlloc(RV_LABELS*sizeof(CRvLabel));
  RvPass(rv,src,FALSE);
  n=rv->cnt;
  RvPass(rv,src,TRUE);
  if (!rv->errs && rv->cnt!=n) {
    rv->why="the two passes differ";
    RvErr(rv,0);
  }
  res=rv->errs;
  if (res) {
    Free(rv->buf);
    *_words=NULL;
    *_cnt=0;
  } else {
    *_words=rv->buf;
    *_cnt=rv->cnt;
  }
  Free(rv->lb);
  Free(rv);
  return res;
}

public I64 RvAsmFile(U8 *src,U8 *filename,I64 base=0x80200000)
{/*Assemble RISC-V text and write the words to a file: a plain memory image
for the address base. 0x80200000 is where QEMU's virt board and OpenSBI put
a kernel. Returns zero on success.*/
  U32 *w;
  I64 cnt,res=RvAsmBuf(src,base,&w,&cnt);
  if (!res) {
    if (!FileWrite(filename,w,cnt*4))
      res=1;
    Free(w);
  }
  if (res)
    PrintErr("RISC-V: nothing written to %s\n",filename);
  return res;
}

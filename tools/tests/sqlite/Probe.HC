//Probe.HC - the language probe of docs/SQLITE-CALICO-C.md step 5. Run by probe.sh.
//
//Each check asks one thing section 3 of the plan assumes. "want" is what a straight
//translation of the C, or the plan as first written, needs; "got" is what Calico C does. DIFF
//is not a failure of the probe: the plan was wrong or the converter must write it differently.
//
//Results, 30 December 2026, QEMU/KVM on the ThinkStation, image of branch sqlite/calico-c
//after step 4: 249 checks, 49 DIFF, and two runs of the tables (in a Cmp file 6 entries wrong).
//
// Q   question                              result
// 1   signed against unsigned               In COMPARISONS only, an operand typed U8, U16 or
//                                           U32 (field, element, *p, narrow local, function
//                                           result) makes it unsigned, so -1<x is false.
//                                           / % >> * stay signed. x+1 is signed, x+0 is not
//                                           (folded away). Fixes that work: (x|0), (x&0xFFFF).
// 2   casts                                 (value)(I32) does nothing. field(I64) reads 8
//                                           BYTES at the field. SqI32(x) and masks work.
// 3   32-bit wrap                           Stored values wrap, also in U32 parameters. NOT
//                                           wrapped: U32 register locals, the value of
//                                           (u32+=n), function RESULTS of U8/I32/U32.
// 4   nested unions, struct copy            A union declared on its own and used as a member
//                                           type works. "union X {..} u;" inside a class and
//                                           struct assignment are refused; use MemCpy. A
//                                           structure PASSED BY VALUE arrives wrong, silently.
// 5   arrays at the end, sizeof, offset     a[1] and z[0] work, no padding. sizeof(member) and
//                                           offset(C.a.b) work too.
// 6   pointer arithmetic                    As in C, also the difference of two pointers.
// 7   switch, loops, initialisers           A case inside { }, if or for is refused. for(;;) is
//                                           refused. Refused: local {..} initialiser, a[]={..},
//                                           fewer values than places or members.
// 8   ... functions                         Work, also through pointers and passed on. Read a
//                                           double as *(&argv[n])(F64 *), never argv(F64 *).
// 9   function pointers                     Work. Arrays of them can't be declared (use a
//                                           one-member class). A function pointer can't take a
//                                           postfix cast. &F before F is compiled, in code: ok.
// 10  names                                 Same local twice: refused. reg is refused; end,
//                                           start and offset work as names.
// 11  x87 at 53 bits                        Default word 0x37F gives 24 of 24 chosen cases a
//                                           wrong last bit; 0x27F none. Kept per task across
//                                           Yield, Sleep, throw; other tasks don't see it.
// 12  other F64                             NaN compares wrongly. U64<->F64 is signed. MANY
//                                           LITERALS ARE WRONG: 122.1, 1.0e10, 365.25 are off,
//                                           "e+" is misread, 9223372036854775808.0 is 0.
// 13  tables in memory                      Right, except that a function compiled AFTER the
//                                           table gets a wrong address, silently (13b).
// 13b the same with Cmp                     Refused: "Can't take addr of extern fun".
// 14  tables in a file made by Cmp          FUNCTION ADDRESSES ARE NOT RELOCATED (the table
//                                           holds the offset: calling it hangs), nor is a bare
//                                           array name. &x, &a[0], strings are right, and so
//                                           is an address stored by code.
//
//Big.HC (made by big.py): one function, a switch with all the cases. At all three sizes it
//gives the answer the generator computed, in memory and from a file made by Cmp.
//
// lines  cases locals gotos | in memory: s  held MB  code KB | Cmp: s  peak MB  BIN KB
//  1000     22     33    44 |        0.010      3.8       15 | 0.11-0.23   0.9      19
//  3000     67    100   133 |        0.037     11.2       52 | 0.26-0.63   1.5      57
//  9000    200    300   400 |        0.22      33.6      257 | 0.66-0.80   2.9     171
//(Two runs; the machine is shared. Cmp's time includes 0.06 s for the kernel headers. "held MB": taken from the system's block
//pool and still held by the task afterwards.)

U8 pr_out[0x10000];
I64 pr_n=0,pr_diff=0;

U0 PrSave()
{//After every section, so a crash leaves the results up to there.
  FileWrite("C:/Temp/Test.TXT",pr_out,StrLen(pr_out));
}

U0 PrSec(U8 *title)
{
  CatPrint(pr_out,"\n== %s\n",title);
  SqSerial("PR %s\n",title);
  PrSave;
}

U0 Q(U8 *id,U8 *what,I64 want,I64 got)
{
  pr_n++;
  if (want==got)
    CatPrint(pr_out,"%s OK   %s: %d\n",id,what,got);
  else {
    pr_diff++;
    CatPrint(pr_out,"%s DIFF %s: want %d, got %d\n",id,what,want,got);
  }
}

#define PR_REFUSED (-777777)

I64 PrRun(U8 *src)
{//Compile and run source text; the value of its last statement, or PR_REFUSED. Used for
 //things that may not compile, which would otherwise take this whole file with them.
  CCmpCtrl *cc=CmpCtrlNew(src,CCF_DONT_FREE_BUF);
  I64 res=0,type;
  U8 *mc;
  QueIns(cc,Fs->last_cc);
  try {
    Lex(cc);
    while (cc->token) {
      mc=LexStmt2Bin(cc,&type);
      if (mc!=INVALID_PTR) {
	res=Call(mc);
	Free(mc);
      }
    }
  } catch {
    res=PR_REFUSED;
    Fs->catch_except=TRUE;
  }
  QueRem(cc);
  return res;
}

//------------------------------------------------------------------- 1. signed and unsigned
class CPrNum
{
  U8 u8;
  I8 i8;
  U16 u16;
  I16 i16;
  U32 u32;
  I32 i32;
  I64 i64;
  U64 u64;
};
CPrNum pr_num;

I64 PrSqS(I64 x)
{//A value read through this is signed 64 bits.
  return x;
}

U8 pr_u8a[4]={5,5,5,5};
U16 PrRetU16() {return 5;}
I64 PrTopU64() {U64 *q=&pr_num.u64; *q=0x8000000000000000; return pr_num.u64>>63;}
I64 PrU32All() {pr_num.u32=0xFFFFFFFF; return pr_num.u32;}
I64 PrCmpReg() {U8 r=5; I64 m=-1; return m<r;}
I64 PrRegOr() {U8 r=5; I64 m=-1; if (m<(r|0)) return TRUE; return FALSE;}
I64 PrBranch() {I64 m=-1; if (m<(pr_num.u8&0xFF)) return TRUE; return FALSE;}
I64 PrMixU32() {I64 u=5,i=-1; return (i&0xFFFFFFFF)>u;}
I64 PrMixU64() {U64 u=5; I64 i=-1; return i>u;}

U0 PrSigned()
{
  CPrNum *p=&pr_num;
  I64 m1=-1,m7=-7;
  I32 n1;
  I32 *pn=&n1;	//n1 lives in memory
  U8 *pz=pr_u8a;
  p->u8=5; p->u16=5; p->u32=5; p->i32=-1; p->i64=-1;
  *pn=-1;
  PrSec("1 signed against unsigned");
  Q("1.1","I64 -1 < U8 field 5",TRUE,m1<p->u8);
  Q("1.2","I64 -1 < U16 field 5",TRUE,m1<p->u16);
  Q("1.3","I64 -1 < U32 field 5",TRUE,m1<p->u32);
  Q("1.4","I32 field -1 < U16 field 5",TRUE,p->i32<p->u16);
  Q("1.5","I32 local in memory -1 < U16 field 5",TRUE,n1<p->u16);
  Q("1.6","U16 field 5 > I64 -1",TRUE,p->u16>m1);
  Q("1.7","-1 (literal) < U16 field",TRUE,-1<p->u16);
  Q("1.8","I64 -1 < U16 field + 1",TRUE,m1<p->u16+1);
  Q("1.9","I64 -1 < U16 field - U8 field",TRUE,m1<p->u16-p->u8);
  Q("1.10","-7 / U8 field 5",-1,m7/p->u8);
  Q("1.11","-7 % U16 field 5",-2,m7%p->u16);
  Q("1.12","(I64 -7 >> 1) with U16 field shift",-4,m7>>(p->u16-4));
  Q("1.13","-7 * U16 field",-35,m7*p->u16);
  Q("1.14","(U16 field - 7) / 2",-1,(p->u16-7)/2);
  Q("1.15","(U16 field - 7) < 0",TRUE,(p->u16-7)<0);
  Q("1.16","-7 / U8 field after an I64 local",-1,m7/PrSqS(p->u8));
  PrSec("1b fixes for signed against unsigned");
  Q("1.17","fix (p->u16+0): -1 < it",TRUE,m1<(p->u16+0));
  Q("1.18","fix (p->u8+0): -7 / it",-1,m7/(p->u8+0));
  Q("1.19","fix p->u16(I64): -1 < it",TRUE,m1<p->u16(I64));
  Q("1.20","fix (p->u16)(I64): -1 < it",TRUE,m1<(p->u16)(I64));
  Q("1.21","fix SqS(p->u16): -1 < it",TRUE,m1<PrSqS(p->u16));
  p->u64=5;
  Q("1.22","I64 -1 < U64 field (C: false)",FALSE,m1<p->u64);
  Q("1.23","I64 -1 < I32 field 5",TRUE,m1<p->i64+6);
  p->u32=5; p->u64=5;
  Q("1.24","I32 field -1 > U32 field 5 (C: true)",TRUE,p->i32>p->u32);
  Q("1.25","-7 / U32 field 5, -7 an I64",-1,m7/p->u32);
  Q("1.26","-7 / U64 field (C: huge)",0x3333333333333331,m7/p->u64);
  Q("1.27","I64 -1 >> 60 next to nothing unsigned",-1,m1>>60);
  Q("1.28","U64 field >> 63 of its top bit",1,PrTopU64);
  Q("1.29","-1 == U32 field 0xFFFFFFFF (C: I64 false)",FALSE,m1==PrU32All);
  Q("1.30","I64 -1 < U8 local in a register",TRUE,PrCmpReg);
  Q("1.31","I64 -1 < U16 function result",TRUE,m1<PrRetU16);
  Q("1.32","I64 -1 < U8 array element",TRUE,m1<pr_u8a[1]);
  Q("1.33","I64 -1 < a byte through U8 *",TRUE,m1<*pz);
  Q("1.34","I64 -1 < sizeof",TRUE,m1<sizeof(CPrNum));
  Q("1.35","I64 -1 < U8 field | 0",TRUE,m1<(p->u8|0));
  Q("1.36","I64 -1 < U8 field & 0xFF",TRUE,m1<(p->u8&0xFF));
  Q("1.38","fix &0xFFFF: -1 < U16 array element",TRUE,m1<(pr_u8a[1]&0xFF));
  Q("1.39","fix &0xFFFF: -1 < U16 function result",TRUE,m1<(PrRetU16&0xFFFF));
  Q("1.40","fix &0xFFFFFFFF: -1 < U32 field",TRUE,m1<(p->u32&0xFFFFFFFF));
  Q("1.41","fix &0xFF: -1 < byte through U8 *",TRUE,m1<(*pz&0xFF));
  Q("1.42","fix |0 on a U32 field",TRUE,m1<(p->u32|0));
  Q("1.43","fix &0xFF inside an if, as a branch",TRUE,PrBranch);
  p->u8=200; p->i8=1; p->u16=5; p->i16=7; p->u32=9;
  Q("1.44","p->u16(I64) reads the field only, not 8 bytes",5,p->u16(I64));
  Q("1.45","(p->u8)(I64) reads the field only",200,(p->u8)(I64));
  //C converts an int beside an unsigned int to unsigned. With U32 locals made I64:
  Q("1.46","C: (u32)-1 > u32 5; I64 locals need the mask",TRUE,PrMixU32);
  Q("1.47","I64 -1 > U64 local (C: true)",TRUE,PrMixU64);
  p->u8=5; p->u16=5; p->u32=5;
  Q("1.48","fix |0 on a difference: -1 < (U16-U8 field)|0",TRUE,m1<((p->u16-p->u8)|0));
  Q("1.49","fix |0 keeps a negative difference: (U8 field-7)|0",-2,(p->u8-7)|0);
  Q("1.50","fix |0 on a U8 register local, in an if",TRUE,PrRegOr);
  Q("1.37","range: 0 <= U8 field < 10 with brackets",TRUE,(0<=p->u8)&&(p->u8<10));
}

//------------------------------------------------------------------- 2. casts
I64 SqI32(I64 x) {return x<<32>>32;}
I64 SqI16(I64 x) {return x<<48>>48;}
I64 SqI8(I64 x)  {return x<<56>>56;}

U0 PrCasts()
{
  I64 big=0x1FFFFFFFF,v=0x123456789,w=-1;
  I64 *pv;
  F64 f=-2.7,g;
  I64 t;
  PrSec("2 casts");
  Q("2.1","(value)(I32) makes 32 signed bits",-1,(big)(I32));
  Q("2.2","(value)(U32) makes 32 bits",0xFFFFFFFF,(big)(U32));
  Q("2.3","(value)(U8)",0xFF,(big)(U8));
  Q("2.4","(value+0)(I32)",-1,(big+0)(I32));
  Q("2.5","variable(I32) reads 4 bytes",0x23456789,v(I32));
  Q("2.6","variable(U16) reads 2 bytes",0x6789,v(U16));
  Q("2.7","SqI32(0x1FFFFFFFF)",-1,SqI32(big));
  Q("2.8","SqI32(0x7FFFFFFF)",0x7FFFFFFF,SqI32(0x7FFFFFFF));
  Q("2.9","SqI16(0x18000)",-32768,SqI16(0x18000));
  Q("2.10","SqI8(0x1FF)",-1,SqI8(0x1FF));
  Q("2.11","inline x<<32>>32",-1,big<<32>>32);
  Q("2.12","inline (x<<32)>>32 in a sum",9,((big<<32)>>32)+10);
  Q("2.13","mask: big&0xFF",0xFF,big&0xFF);
  t=f;
  Q("2.14","I64 = F64 -2.7 truncates like C",-2,t);
  Q("2.15","ToI64(-2.7)",-2,ToI64(f));
  Q("2.16","ToI64(2.7)",2,ToI64(2.7));
  g=w;
  Q("2.17","F64 = I64 -1",TRUE,g==-1.0);
  t=0x7FFFFFFFFFFFFC00;
  g=t;
  t=g;
  Q("2.18","I64 to F64 and back, near the top",0x7FFFFFFFFFFFFC00,t);
  pv=&v;
  Q("2.19","x(U8*) pointer cast then index",0x89,pv(U8 *)[0]);
  Q("2.21","integer literal 9223372036854775807",0x7FFFFFFFFFFFFFFF,9223372036854775807);
  Q("2.22","integer literal 18446744073709551615 is all ones",-1,18446744073709551615);
  Q("2.23","integer literal 1234567890123456789",0x112210F47DE98115,1234567890123456789);
  Q("2.20","*(&v)(U32 *)",0x23456789,*(&v)(U32 *));
}

//------------------------------------------------------------------- 3. 32-bit wrap
class CPrW
{
  U32 a,b;
  I32 s;
  U8 c;
  U16 d;
};
CPrW pr_w;

U32 PrRetU32(I64 x) {return x;}
I32 PrRetI32(I64 x) {return x;}
U8  PrRetU8(I64 x)  {return x;}
I64 PrParU32(U32 x) {return x;}
I64 PrParI32(I32 x) {return x;}
I64 PrParU8(U8 x)   {return x;}
I64 PrParI32Mem(I32 x) {I32 *p=&x; return *p;}

U0 PrWrap()
{
  CPrW *p=&pr_w;
  U32 r;		//Goes into a register: warns, and keeps 64 bits
  U32 m;
  U32 *pm=&m;		//m is in memory
  I64 h,t,k;
  I32 n;
  I32 *pn=&n;
  PrSec("3 wrap of 32 bits");
  r=0xFFFFFFFF;
  r++;
  Q("3.1","U32 local in a register keeps 64 bits (assumed)",0x100000000,r);
  *pm=0xFFFFFFFF;
  m++;
  Q("3.2","U32 local with address taken wraps",0,m);
  p->a=0xFFFFFFFF; p->b=2;
  t=p->a+p->b;
  Q("3.3","U32 field + U32 field as a value is not wrapped",0x100000001,t);
  p->a+=p->b;
  Q("3.4","U32 field += wraps in memory",1,p->a);
  p->a=0xFFFFFFFF;
  Q("3.5","(U32 field += 2) as a value",1,(p->a+=2));
  p->a=0xFFFFFFFF;
  Q("3.6","++U32 field as a value",0,++p->a);
  p->c=255;
  Q("3.7","++U8 field as a value",0,++p->c);
  p->c=0;
  Q("3.8","(U8 field = 257) as a value (C: 1)",1,(p->c=257));
  Q("3.9","U8 field after = 257",1,p->c);
  p->d=0xFFFF;
  p->d++;
  Q("3.10","U16 field ++ wraps",0,p->d);
  p->s=0xFFFFFFFF;
  Q("3.11","I32 field reads back signed",-1,p->s);
  p->s=0x7FFFFFFF;
  p->s++;
  Q("3.12","I32 field wraps",-0x80000000,p->s);
  *pn=0xFFFFFFFF;
  Q("3.13","I32 local in memory reads back signed",-1,n);
  h=0x9e3779b1;
  h=h*0x9e3779b1&0xFFFFFFFF;
  Q("3.14","h*K&0xFFFFFFFF, no brackets needed",(0x9e3779b1*0x9e3779b1)&0xFFFFFFFF,h);
  k=0xFFFFFFFF;
  k=k*k&0xFFFFFFFF;
  Q("3.15","product over 64 bits still has the low 32 right",1,k);
  k=5;
  Q("3.16","(~k)&0xFFFFFFFF",0xFFFFFFFA,(~k)&0xFFFFFFFF);
  Q("3.17","(-k)&0xFFFFFFFF",0xFFFFFFFB,(-k)&0xFFFFFFFF);
  Q("3.18","U32 function result is cut to 32 bits (C)",1,PrRetU32(0x100000001));
  Q("3.19","I32 function result is signed 32 bits (C)",-1,PrRetI32(0xFFFFFFFF));
  Q("3.20","U8 function result is cut (C)",1,PrRetU8(0x101));
  Q("3.21","U32 parameter is cut (C)",1,PrParU32(0x100000001));
  Q("3.22","I32 parameter is signed 32 bits (C)",-1,PrParI32(0xFFFFFFFF));
  Q("3.23","U8 parameter is cut (C)",1,PrParU8(0x101));
  Q("3.24","I32 parameter with address taken",-1,PrParI32Mem(0xFFFFFFFF));
  t=-8;
  Q("3.25","I64 >> is arithmetic",-4,t>>1);
  p->s=-8;
  Q("3.26","I32 field >> 1",-4,p->s>>1);
  p->a=0x80000000;
  Q("3.27","U32 field >> 31",1,p->a>>31);
}

//------------------------------------------------------------------- 4. unions, struct copy
union CPrU
{
  I64 i;
  F64 r;
  U8 *z;
  I32 n;
};

class CPrSub
{
  I32 iAddr,regRet;
};

union CPrU2
{
  U8 *pTab;
  CPrSub sub;
  I64 all;
};

class CPrMem
{
  CPrU u;
  CPrU2 y;
  U16 flags;
  U8 enc;
};

U0 PrUnions()
{
  CPrMem m,m2;
  CPrMem *pMem=&m,*p2=&m2;
  CPrMem am[2];
  PrSec("4 nested unions, struct copy, local classes");
  MemSet(&m,0,sizeof(CPrMem));
  pMem->u.i=42;
  Q("4.1","pMem->u.i",42,pMem->u.i);
  pMem->u.r=1.0;
  Q("4.2","u.i sees the bits of u.r",0x3FF0000000000000,pMem->u.i);
  pMem->y.sub.iAddr=7;
  pMem->y.sub.regRet=9;
  Q("4.3","class inside a union",0x900000007,pMem->y.all);
  Q("4.4","sizeof(CPrU)",8,sizeof(CPrU));
  Q("4.5","sizeof(CPrMem), no padding",19,sizeof(CPrMem));
  pMem->u.i=5;
  *(&pMem->u.i)(U64 *)+=3;
  Q("4.6","*(&p->u.i)(U64*) += 3",8,pMem->u.i);
  MemCpy(p2,pMem,sizeof(CPrMem));
  Q("4.7","MemCpy as struct copy",8,p2->u.i);
  m.u.i=11;
  Q("4.8","local class, dot",11,m.u.i);
  am[1].u.i=13;
  Q("4.9","local array of classes",13,am[1].u.i);
  p2->flags=0;
  Q("4.10","struct assignment *p2=*pMem",PR_REFUSED,
	PrRun("CPrMem pr_a,pr_b; CPrMem *pr_pa=&pr_a,*pr_pb=&pr_b; pr_pa->u.i=3; "
	      "*pr_pb=*pr_pa; pr_pb->u.i;"));
  Q("4.11","struct assignment a=b",PR_REFUSED,
	PrRun("U0 PrBad1() {CPrMem a,b; a.u.i=1; b=a;} 1;"));
  Q("4.14","structure parameter by value: the callee sees all members",12,
	PrRun("class CPrW2 {I64 a,b;}; I64 PrW3(CPrW2 v) {return v.a*10+v.b;} "
	      "I64 PrW4() {CPrW2 x; x.a=1; x.b=2; return PrW3(x);} PrW4;"));
  Q("4.12","anonymous union inside a class",12,
	PrRun("class CPrAn { union { I64 i; F64 r; } I32 k; }; CPrAn pr_an; pr_an.i=12; pr_an.i;"));
  Q("4.13","union declared as member type by name",4,
	PrRun("class CPrAn2 { union CPrAnU { I32 i; U8 b; } u; }; CPrAn2 pr_an2; pr_an2.u.i=4; "
	      "pr_an2.u.i;"));
}

//------------------------------------------------------------------- 5. arrays at the end
class CPrFlex
{
  I64 n;
  I32 a[1];
};

class CPrFlex0
{
  I64 n;
  U8 z[0];
};

class CPrPad
{
  U8 a;
  I64 b;
  U16 c;
};

extern class CPrNode;	//A plain "class CPrNode;" is refused

class CPrList
{
  CPrNode *head;
};

class CPrNode
{
  CPrList *list;
  CPrNode *next;
  I64 v;
};

U0 PrArrays()
{
  CPrFlex *f=CAlloc(sizeof(CPrFlex)+9*sizeof(I32));
  CPrFlex0 *z=CAlloc(sizeof(CPrFlex0)+10);
  CPrPad *ap;
  CPrList l;
  CPrNode n1,n2;
  I64 i,s=0;
  PrSec("5 arrays at the end of a class, sizeof, offset");
  for (i=0;i<10;i++)
    f->a[i]=i;
  for (i=0;i<10;i++)
    s+=f->a[i];
  Q("5.1","index past a[1]",45,s);
  Q("5.2","sizeof with a[1]",12,sizeof(CPrFlex));
  Q("5.3","offset(CPrFlex.a)",8,offset(CPrFlex.a));
  Q("5.4","sizeof with z[0]",8,sizeof(CPrFlex0));
  StrCpy(z->z,"abc");
  Q("5.5","z[0] member used as string",3,StrLen(z->z));
  Q("5.6","&p->z is p+8",8,z->z-z(U8 *));
  Q("5.7","no padding: U8,I64,U16",11,sizeof(CPrPad));
  Q("5.8","offset of the I64 after a U8",1,offset(CPrPad.b));
  Q("5.9","sizeof(U8 *)",8,PrRun("sizeof(U8 *);"));
  Q("5.10","sizeof(I32)",4,PrRun("sizeof(I32);"));
  Q("5.11","sizeof of a local array",PR_REFUSED,PrRun("I64 pr_arr[5]; sizeof(pr_arr);"));
  Q("5.12","offset two levels (CPrMem.y.sub)",PR_REFUSED,PrRun("offset(CPrMem.y.sub);"));
  Q("5.13","sizeof of a member",PR_REFUSED,PrRun("sizeof(CPrPad.b);"));
  l.head=&n1; n1.list=&l; n1.next=&n2; n2.v=6;
  Q("5.14","classes that point at each other",6,l.head->next->v);
  ap=CAlloc(3*sizeof(CPrPad));
  ap[2].b=5;
  Q("5.15","array of an odd-sized class",5,ap[2].b);
  Free(ap);
  Free(f);
  Free(z);
}

//------------------------------------------------------------------- 6. pointers
class CPrOdd
{
  I64 a;
  U8 b;
  U16 c;
};
CPrOdd pr_odd[8];
I32 pr_i32[8];

U0 PrPointers()
{
  CPrOdd *p=pr_odd,*q;
  I32 *a=pr_i32,*b;
  I64 *x;
  PrSec("6 pointer arithmetic");
  q=p+3;
  Q("6.1","struct pointer + 3, bytes",33,q(U8 *)-p(U8 *));
  Q("6.2","struct pointer - struct pointer (C: 3)",3,q-p);
  b=&a[5];
  Q("6.3","I32 pointer - I32 pointer (C: 5)",5,b-a);
  b=a;
  b+=2;
  Q("6.4","I32* += 2 moves 8 bytes",8,b(U8 *)-a(U8 *));
  b++;
  Q("6.5","I32* ++",12,b(U8 *)-a(U8 *));
  Q("6.6","pointer compare",TRUE,b>a);
  Q("6.7","b-1 scaled",8,(b-1)(U8 *)-a(U8 *));
  q=p;
  q++;
  Q("6.8","struct pointer ++",11,q(U8 *)-p(U8 *));
  x=NULL;
  Q("6.9","NULL test",TRUE,!x);
}

//------------------------------------------------------------------- 7. statements
I64 PrSw(I64 x)
{
  I64 r=0;
  switch (x) {
    case 1:
      r+=1;	//falls through
    case 2:
      r+=10;
      break;
    case 3:
    default:
      r+=100;
      break;
    case -3:
      r=33;
      break;
  }
  return r;
}

I64 PrKeys(I64 x)
{
  switch (x) {
    case 0:  return 1;
    case 'a': return 2;
    case 1000: return 3;
    case 60000: return 4;
  }
  return 9;
}

I64 PrZero() {return 17;}

U0 PrStmts()
{
  I64 i,j,k,c,n;
  U8 *z,buf[16];
  I64 *pres=&n;
  PrSec("7 statements and expressions kept as they are");
  Q("7.1","switch fall through",11,PrSw(1));
  Q("7.2","case with break",10,PrSw(2));
  Q("7.3","case then default",100,PrSw(3));
  Q("7.4","default, value below the table",100,PrSw(-100));
  Q("7.5","default, value above",100,PrSw(100));
  Q("7.6","case inside an if block",1005,
	PrRun("I64 PrS1(I64 x) {I64 r=0; switch (x) {case 4: if (r==0) {r=5; case 5: r+=1000;} "
	      "break;} return r;} PrS1(4);"));
  Q("7.7","case inside plain braces",2,
	PrRun("I64 PrS2(I64 x) {I64 r=0; switch (x) {case 1: {r++; case 2: r++;} break;} return r;} "
	      "PrS2(1);"));
  Q("7.8","case inside a for in a switch",22,
	PrRun("I64 PrS3() {I64 r=0; switch (0) {case 0: for (r=0;r<3;r++) {case 1: r+=10;} break;} "
	      "return r;} PrS3;"));
  Q("7.8b","a goto into a block, as the replacement",1005,
	PrRun("I64 PrS4(I64 x) {I64 r=0; switch (x) {case 4: if (r==0) {r=5; in_5: r+=1000;} "
	      "break; case 5: goto in_5;} return r;} PrS4(4);"));
  Q("7.8c","two cases before one block",7,
	PrRun("I64 PrS5() {I64 r=0; switch (2) {case 1: case 2: {r=7;} break;} return r;} PrS5;"));
  Q("7.9","negative case",33,PrSw(-3));
  Q("7.10","sparse cases",9,PrKeys(500));
  Q("7.11","sparse cases hit",4,PrKeys(60000));
  Q("7.12","case span over 65535",PR_REFUSED,
	PrRun("I64 PrWide(I64 x) {switch (x) {case 0: return 1; case 100000: return 2;} return 3;} "
	      "PrWide(100000)*1000000-777777000000-777777+PrWide(100000);"));
  StrCpy(buf,"hello");
  z=buf; n=0;
  while ((c=*z++)!=0)
    n+=c;
  Q("7.13","while ((c=*z++)!=0)",532,n);
  if ((k=PrZero())!=17)
    k=0;
  Q("7.14","if ((k=F())!=17)",17,k);
  for (i=0,j=10;i<j;i++,j--)
    ;
  Q("7.15","comma in for",505,i*100+j);
  *pres=0;
  *pres=(i=j=k=4)+1;
  Q("7.16","a=b=c chain",5,n);
  i=0;
  do {i++;} while (0);
  Q("7.17","do while (0)",1,i);
  for (;TRUE;) {
    if (++i>5)
      break;
  }
  Q("7.18","for (;TRUE;)",6,i);
  Q("7.18b","for (;;) with no condition",PR_REFUSED,
	PrRun("I64 PrF1() {I64 i=0; for (;;) {if (++i>5) break;} return i;} PrF1;"));
  Q("7.18c","for without a step",5,
	PrRun("I64 PrF2() {I64 i; for (i=0;i<5;) i++; return i;} PrF2;"));
  Q("7.18d","for without an init",5,
	PrRun("I64 PrF3() {I64 i=0; for (;i<5;i++) ; return i;} PrF3;"));
  Q("7.19","a comparison in brackets then compared",FALSE,(1<5)<0);
  i=5;
  Q("7.20","(i==5)==1",TRUE,(i==5)==1);
  Q("7.21","function name without () is a call, not its address",17,PrZero);
  Q("7.22","&F is not zero",TRUE,&PrZero!=NULL);
  Q("7.23","-7/2 truncates to zero",-3,-7/2);
  Q("7.24","-7%2",-1,-7%2);
  Q("7.25","'$$' is one dollar",36,'$$');
  Q("7.26","string with $$ has one dollar",1,StrLen("$$"));
  Q("7.27","escapes",5,StrLen("a\tb\"\\"));
  Q("7.28","adjacent strings join",4,StrLen("ab" "cd"));
  Q("7.29","'\\0' and '\\n'",10,'\0'+'\n');
  Q("7.30","U8 char is unsigned",200,buf[0]-buf[0]+200);
  Q("7.31","! of a number",0,!5);
  Q("7.32","local array initialiser",PR_REFUSED,
	PrRun("U0 PrBad2() {I64 a[3]={1,2,3};} 1;"));
  Q("7.33","scalar local initialiser from expression",35,
	PrRun("I64 PrIni() {I64 a=PrZero()*2+1; return a;} PrIni;"));
  Q("7.36","fewer values than a class has members",PR_REFUSED,
	PrRun("class CPrF {I64 a,b;}; CPrF pr_f={1}; 1;"));
  Q("7.37","U8 array from a string, U8 a[8]=\"abc\"",3,
	PrRun("U8 pr_sa[8]=\"abc\"; StrLen(pr_sa);"));
  Q("7.34","array size left to the values, U8 a[]={..}",PR_REFUSED,
	PrRun("U8 pr_open[]={1,2,3}; 1;"));
  Q("7.35","fewer values than the array holds",6,
	PrRun("I64 pr_few[5]={1,2,3}; pr_few[0]+pr_few[1]+pr_few[2]+pr_few[3]+pr_few[4];"));
}

//------------------------------------------------------------------- 8. ... functions
I64 PrSum(I64 first,...)
{
  I64 i,s=first;
  for (i=0;i<argc;i++)
    s=s*10+argv[i];
  return s;
}

F64 PrSumF(...)
{//va_arg(ap,double): the slot holds the F64's bits.
  I64 i;
  F64 s=0,*fa=argv;	//Never argv(F64 *): that reads argv[0] as the pointer and faults
  for (i=0;i<argc;i++)
    s+=fa[i];
  return s;
}

I64 PrVSum(I64 n,I64 *ap)
{//Stands for a v-function that gets a va_list.
  I64 i,s=0;
  for (i=0;i<n;i++)
    s=s*10+ap[i];
  return s;
}

I64 PrFwdVa(U8 *fmt,...)
{
  return PrVSum(argc,argv)+*fmt*1000000;
}

I64 PrMixed(...)
{
  I64 n=0,x,y;
  U8 *s;
  x=argv[n++];
  s=argv[n++];
  y=argv[n++];
  return x*100+StrLen(s)*10+y;
}

U0 PrVarargs()
{
  I64 (*fp)(I64 first,...);
  I32 m1;
  I32 *pm=&m1;
  U32 big;
  U32 *pb=&big;
  PrSec("8 ... functions");
  *pm=-1;
  *pb=0xFFFFFFFF;
  Q("8.1","no extra arguments",7,PrSum(7));
  Q("8.2","three extra",7123,PrSum(7,1,2,3));
  Q("8.3","F64 through argv, read with an F64 pointer",TRUE,PrSumF(1.5,2.25,-0.5)==3.25);
  Q("8.3b","F64 through argv, *(&argv[n])(F64 *)",TRUE,
	PrRun("I64 PrV1(...) {I64 n=1; return *(&argv[n])(F64 *)==2.5;} PrV1(1,2.5);"));
  Q("8.4","pass argc, argv on",'x'*1000000+456,PrFwdVa("x",4,5,6));
  Q("8.5","string among numbers",437,PrMixed(4,"abc",7));
  Q("8.6","I32 variable -1 arrives signed",9,PrSum(1,m1));
  Q("8.7","U32 variable arrives unsigned",10+0xFFFFFFFF,PrSum(1,big));
  fp=&PrSum;
  Q("8.8","... through a function pointer",745,(*fp)(7,4,5));
  Q("8.9","... through a function pointer, short form",745,fp(7,4,5));
}

//------------------------------------------------------------------- 9. function pointers
class CPrVfs
{
  I64 (*xAdd)(I64 a,I64 b);
  U0 (*xDel)(U8 *p);
  U8 *aFn[3];	//An array of function pointers can't be declared (9.3b)
  U8 *(*xName)(I64 n);
};

I64 PrAdd(I64 a,I64 b) {return a+b;}
I64 PrSub(I64 a,I64 b) {return a-b;}
U8 *PrName(I64 n) {if (n) return "yes"; return "no";}
I64 PrApply(I64 (*f)(I64 a,I64 b),I64 x) {return f(x,2);}

extern I64 PrLaterFn(I64 x);
extern I64 PrOdd2(I64 n);
I64 PrEven2(I64 n) {if (!n) return 1; return PrOdd2(n-1);}
I64 PrOdd2(I64 n)  {if (!n) return 0; return PrEven2(n-1);}

I64 PrUseLater()
{//The address of a function that is declared but not yet compiled, taken in code.
  I64 (*f)(I64 x);
  f=&PrLaterFn;
  return f(4);
}

I64 PrLaterFn(I64 x) {return x*3;}

U0 PrFunPtrs()
{
  CPrVfs v;
  CPrVfs *p=&v;
  I64 (*fp)(I64 a,I64 b);
  U8 *any;
  PrSec("9 function pointers");
  p->xAdd=&PrAdd;
  p->aFn[0]=&PrAdd;
  p->aFn[2]=&PrSub;
  p->xName=&PrName;
  p->xDel=&Free;
  Q("9.1","p->x(a,b)",5,p->xAdd(2,3));
  Q("9.2","(*p->x)(a,b)",5,(*p->xAdd)(2,3));
  fp=p->aFn[2];
  Q("9.3","replacement: U8 *a[] and a typed pointer",-1,fp(2,3));
  Q("9.3b","declaring an array of function pointers",PR_REFUSED,
	PrRun("class CPrA1 {I64 (*aFn[3])(I64 a);}; 1;"));
  Q("9.3c","declaring a local array of function pointers",PR_REFUSED,
	PrRun("U0 PrA2() {I64 (*af[2])(I64 a);} 1;"));
  Q("9.4","replacement: array of a one-member class",-1,
	PrRun("class CPrFn {I64 (*f)(I64 a,I64 b);}; CPrFn pr_fns[3]; pr_fns[2].f=&PrSub; "
	      "pr_fns[2].f(2,3);"));
  Q("9.4b","(U8 * variable)(I64)(...) cast to a function",PR_REFUSED,
	PrRun("U8 *pr_any=&PrAdd; pr_any(I64 (*)(I64 a,I64 b))(2,3);"));
  Q("9.5","function pointer parameter",3,PrApply(&PrSub,5));
  Q("9.6","pointer returning U8 *",3,StrLen(p->xName(1)));
  p->xDel(MAlloc(8));
  any=&PrAdd;
  p->xAdd=any;
  Q("9.7","from a U8 * variable",9,p->xAdd(4,5));
  Q("9.8","compare two function pointers",TRUE,p->aFn[0]==&PrAdd);
  Q("9.9","(x != 0) test",TRUE,p->xDel!=NULL);
  p->xDel=-1;
  Q("9.10","SQLITE_TRANSIENT: pointer -1 compares",TRUE,p->xDel==-1);
  p->xDel=NULL;
  Q("9.11","NULL function pointer is false",TRUE,!p->xDel);
  Q("9.12","mutual recursion through extern",1,PrEven2(8));
  Q("9.13","&F taken in code before F is compiled",12,PrUseLater);
  Q("9.14","a second extern of the same function",PR_REFUSED,
	PrRun("extern I64 PrTwice(); extern I64 PrTwice(); I64 PrCall() {return PrTwice;} "
	      "I64 PrTwice() {return 5;} PrCall;"));
}

//------------------------------------------------------------------- 10. names
U0 PrNames()
{
  PrSec("10 names and locals");
  Q("10.1","same local twice, same type",PR_REFUSED,
	PrRun("U0 PrD1() {{I64 q; q=1;} {I64 q; q=2;}} 1;"));
  Q("10.2","same local twice, other type",PR_REFUSED,
	PrRun("U0 PrD2() {{I64 q; q=1;} {U8 *q; q=NULL;}} 1;"));
  Q("10.3","declaration in a nested block, used after it",3,
	PrRun("I64 PrD3() {if (1) {I64 q; q=3;} return q;} PrD3;"));
  Q("10.4","local named end",PR_REFUSED,PrRun("I64 PrD4() {I64 end=1; return end;} PrD4;"));
  Q("10.5","local named start",PR_REFUSED,PrRun("I64 PrD5() {I64 start=1; return start;} PrD5;"));
  Q("10.6","local named offset",PR_REFUSED,PrRun("I64 PrD6() {I64 offset=1; return offset;} PrD6;"));
  Q("10.7","local named reg",PR_REFUSED,PrRun("I64 PrD7() {I64 reg=1; return reg;} PrD7;"));
  Q("10.8","local named end_",1,PrRun("I64 PrD8() {I64 end_=1; return end_;} PrD8;"));
  Q("10.9","member named end",PR_REFUSED,PrRun("class CPrD9 {I64 end;}; CPrD9 pr_d9; pr_d9.end=1;"));
  Q("10.10","member named offset",PR_REFUSED,
	PrRun("class CPrD10 {I64 offset;}; CPrD10 pr_d10; pr_d10.offset=1;"));
  Q("10.11","local with the name of a function (MinI64)",4,
	PrRun("I64 PrD11() {I64 MinI64=4; return MinI64;} PrD11;"));
  Q("10.12","label and local with one name",PR_REFUSED,
	PrRun("I64 PrD12() {I64 q=1; goto q; q: return q;} PrD12;"));
  Q("10.13","labels with the same name in two functions",2,
	PrRun("I64 PrD13() {goto out; out: return 1;} I64 PrD14() {goto out; out: return 1;} "
	      "PrD13+PrD14;"));
  Q("10.15","'end=' as a statement directly in a switch",PR_REFUSED,
	PrRun("I64 PrD15() {I64 end=0; switch (0) {case 0: end=5; break;} return end;} PrD15;"));
  Q("10.16","'start=' as a statement directly in a switch",PR_REFUSED,
	PrRun("I64 PrD16() {I64 start=0; switch (0) {case 0: start=5; break;} return start;} PrD16;"));
  Q("10.17","offset in an expression",12,
	PrRun("I64 PrD17() {I64 offset=11; return offset+1;} PrD17;"));
  Q("10.14","$$ in a // comment is harmless",1,PrRun("//a $$ b\n1;"));
}

//------------------------------------------------------------------- 11. x87 at 53 bits
#include "C:/Temp/Fpu.HC"

U0 PrFpu()
{//Fpu.HC is made by probe.sh: operands whose 80-bit result rounds differently when stored.
  CTask *t;
  I64 bad;
  U16 cw0=PrGetCW;
  PrSec("11 x87 at 53 bits");
  Q("11.1","control word of this task at start",0x37F,cw0);
  bad=PrFpuBad;
  Q("11.2","wrong last bits with the default word (double rounding)",0,bad);
  PrSetCW(0x27F);
  bad=PrFpuBad;
  Q("11.3","wrong last bits with word 0x27F",0,bad);
  Q("11.4","word still set",0x27F,PrGetCW);
  Sleep(50);
  Q("11.5","word still set after Sleep",0x27F,PrGetCW);
  pr_b_on=1; pr_b_rounds=0; pr_b_bad=0; pr_b_done=0;
  t=Spawn(&PrFpuOther,NULL,"Fpu other",Gs->num);	//The same core, so they take turns
  bad=0;
  while (pr_b_rounds<200) {
    bad+=PrFpuBad;
    Yield;
  }
  pr_b_on=0;
  while (!pr_b_done)
    Sleep(5);
  Q("11.6","our results wrong while another task runs",0,bad);
  Q("11.7","other task (default word) saw its own word changed",0,pr_b_bad);
  Q("11.8","a new task starts with the default word",0x37F,pr_b_first);
  Q("11.9","our word after it all",0x27F,PrGetCW);
  try {
    PrSetCW(0x27F);
    throw('Pr');
  } catch
    Fs->catch_except=TRUE;
  Q("11.10","word kept across throw and catch",0x27F,PrGetCW);
  PrSetCW(cw0);
  Q("11.11","old word restored",0x37F,PrGetCW);
}

//------------------------------------------------------------------- 12. F64 others
F64 SqU64ToF64(U64 u)
{//U64 to F64 as C does it, also from 2^63 up.
  F64 f;
  I64 i;
  if (u<0x8000000000000000) {
    i=u;
    f=i;
  } else {
    i=u>>1|u&1;
    f=i;
    f*=2;
  }
  return f;
}

U64 SqF64ToU64(F64 f)
{
  I64 i;
  if (f<SqF(PR_F_2P63)) {
    i=f;
    return i;
  }
  f-=SqF(PR_F_2P63);
  i=f;
  return i+0x8000000000000000;
}

I64 SqIsNaN(F64 f)
{//As the original: look at the bits, never compare.
  I64 *p=&f;
  return (*p&0x7FF0000000000000)==0x7FF0000000000000 && (*p&0xFFFFFFFFFFFFF)!=0;
}

U0 PrFloat()
{//PrLitBad is in Fpu.HC.
  F64 nan,a,b;
  I64 *bits=&nan;
  U64 u=0x8000000000000400;
  PrSec("12 other F64");
  *bits=0x7FF8000000000000;
  Q("12.1","NaN != NaN",TRUE,nan!=nan);
  Q("12.2","NaN == NaN is false",FALSE,nan==nan);
  Q("12.3","NaN < 1 is false",FALSE,nan<1.0);
  a=u;
  Q("12.4","U64 over 2^63 to F64 is positive",TRUE,a>0);
  a=SqF(PR_F_93E17);
  u=a;
  Q("12.5","F64 9.3e18 to U64",9300000000000000000,u);
  b=-0.0;
  bits=&b;
  Q("12.6","-0.0 keeps its sign",0x8000000000000000,*bits);
  u=0x8000000000000400;
  Q("12.10","F64 literals with many digits have the right bits (count wrong)",0,PrLitBad);
  Q("12.7","fix: SqU64ToF64 is positive",TRUE,SqU64ToF64(u)>0);
  Q("12.8","fix: SqF64ToU64(SqF(PR_F_93E17))",9300000000000000000,SqF64ToU64(SqF(PR_F_93E17)));
  Q("12.9","fix: NaN found by its bits",TRUE,SqIsNaN(nan));
}

//------------------------------------------------------------------- 13. tables
//JIT first, then the same source compiled to a file and loaded.
#include "C:/Temp/ProbeTab.HC"

U0 PrTables()
{
  I64 err;
  PrSec("13 tables, compiled in memory");
  PtRun(pr_out,"13m");
  PrSec("13b a table naming a function that is compiled later");
  Q("13b.1","compiled in memory: the table holds the right address",TRUE,PrRun(
	"extern I64 PrFwd(); class CPrT {I64 (*x)();}; CPrT pr_t={&PrFwd}; I64 PrFwd() {return 1;} "
	"I64 PrFwdAt() {U8 *p=&PrFwd; return pr_t.x==p;} PrFwdAt;"));
  //The same compiled to a file. Cmp needs no headers for types it doesn't use.
  U8 *src="class CPrU {U8 *x;};\nextern U0 PrFwdA();\nCPrU pr_u={&PrFwdA};\nU0 PrFwdA() {}\n";
  FileWrite("C:/Temp/ProbeE.HC",src,StrLen(src));
  Q("13b.2","compiled with Cmp: refused (errors)",TRUE,
	Cmp("C:/Temp/ProbeE.HC",,"C:/Temp/ProbeE")>0);
  PrSec("14 tables, compiled with Cmp and loaded");
  err=Cmp("C:/Temp/ProbeTabA.HC",,"C:/Temp/ProbeTabA");
  Q("14.0","Cmp errors",0,err);
  PrSave;
  if (!err) {
    Load("C:/Temp/ProbeTabA");
    //The loaded names have no types: each needs one extern (no label, no underscore).
    Q("14.1","table entries wrong in the loaded file (one extern, then call)",0,
	  PrRun("extern I64 PtaRun(U8 *out,U8 *tag); PtaRun(pr_out,\"14a\");"));
  }
}

U0 PrMain()
{
  PrSigned;
  PrCasts;
  PrWrap;
  PrUnions;
  PrArrays;
  PrPointers;
  PrStmts;
  PrVarargs;
  PrFunPtrs;
  PrNames;
  PrFpu;
  PrFloat;
  PrTables;
  CatPrint(pr_out,"\n%d checks, %d DIFF\nPROBE-END\n",pr_n,pr_diff);
  PrSave;
}

PrMain;;

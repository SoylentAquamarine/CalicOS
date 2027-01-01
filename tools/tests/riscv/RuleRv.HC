/*Rules the RISC-V code generator must keep, with results that are known
beforehand. Most are the cases of the reading review of the x86-64 compiler of
1 January 2027, where x86-64 gave a wrong result; so they can't be compared
with x86-64, and tools/tests/riscv_vm.py holds the right results. It says for
each name what is expected. Lines that start with "fe" depend on the part of
the compiler both processors share (OptPass012).*/
#include "::/System/Arch/RiscV/Rv.HH"
#include "::/System/Arch/RiscV/Boot"
#include "::/System/Arch/RiscV/Virt"

class CTwo
{
  U8	a,b;
};

U32 r_words[2];

U0 T(U8 *name,U64 i)
{
  I64 k,d;
  PutS(name);
  PutChar(' ');
  for (k=60;k>=0;k-=4) {
    d=i>>k&15;
    if (d>9)
      PutChar('A'+d-10);
    else
      PutChar('0'+d);
  }
  PutChar('\n');
}

U0 TF(U8 *name,F64 d)
{//The bits of an F64
  T(name,d(I64));
}

//One bit outside a small variable leaves its neighbour alone
I64 R1a() {CTwo c; c.a=0; c.b=0; c.a|=0x100; return c.b;}
I64 R1b() {CTwo c; c.a=0; c.b=1; c.a&=~0x100; return c.b;}
I64 R1c() {r_words[0]=0; r_words[1]=0; r_words[0]|=0x100000000; return r_words[1];}
I64 R1d() {CTwo c; c.a=0x0F; c.b=0x55; c.a|=0x80; c.a&=~1; c.a^=2; return c.a<<8|c.b;}
I64 R1e() {CTwo c,*p=&c; c.a=0; c.b=0; p->a^=0x100; return c.b;}
//A bit outside a small variable is tested on the widened value
I64 R2a() {CTwo c; c.a=0; c.b=1; if (c.a&0x100) return 1; return 0;}
I64 R2b() {U32 x=1; if (x&0x100000000) return 1; return 0;}
I64 R2c() {I8 b=-1; if (b&0x100) return 1; return 0;}
//A shift by 0
I64 R3a() {I64 a=1,b=5; return a+(b<<0);}
I64 R3b(I64 x,I64 n) {return (x<<0)+(x>>0)+(x<<n)+(x>>n);}
//% and %= of a negative number
I64 R4a() {I64 x=-5; x%=8; return x;}
I64 R4b() {I64 x=-5; x%=7; return x;}
I64 R4c(I64 x) {return x%8;}
I64 R4d(I64 x) {return x/8;}
I64 R5a() {I64 i=5,a; a=i*1.0; return a;}
I64 R5b(I64 i) {return i*1.0;}
I64 R6a(I64 x) {return x<<32<<32;}
U64 R6b(U64 x) {return x>>40>>40;}
//A signed small value and a mask
I64 R7a() {I8 a=-1; I64 m=0x100; if (a&m) return 1; return 0;}
I64 R7b() {I8 b=-1; if (b&~0xFF) return 1; return 0;}
I64 R7c() {I32 x=-1; if (x&0xFF00000000) return 1; return 0;}
I64 R8() {I32 v=-5,*p=&v; I64 a=(*p|=0x10000); return a;}
//Bit operations keep the upper half of a 64-bit variable
I64 R11a(I64 x) {I64 v=x; v&=~1; return v;}
I64 R11b() {I64 v=-1; v&=~0x80; if (v&1) v+=2; return v;}
I64 R11c(I64 x) {I64 v=x; v|=0x80000000; return v;}
I64 R11d(I64 x) {I64 v=x; v^=1; return v;}
F64 R12(F64 *p) {F64 h; *p=1.5; h=(*p+=2.5); return h;}
F64 R13a() {F64 f=2; return f++*10;}
I64 R13b() {F64 f=2; I64 i; i=f++; return i;}
I64 R13c() {F64 f=2; I64 i; i=f--; return f;}
//The result of an assignment is the whole value (Calico C 0.14)
I64 R14a() {U8 b=0xF0; I64 a=(b+=0x20); return a;}
I64 R14b() {U8 b=0xF0; I64 a=(b+=0x20); return b;}
I64 R14c() {U8 b=0xFF; I64 a=++b; return a;}
I64 R14d() {I16 i1; I64 j1; j1=i1=0x12345678; return j1;}
I64 R14e() {I16 i1; I64 j1; j1=i1=0x12345678; return i1;}
I64 R14f() {U8 b=1; if (b<256) return 1; return 0;}
I64 R14g() {U8 b=1; if (b==257) return 1; return 0;}
//Small values are loaded with their sign
I64 R15a() {I8 a=-2; U8 b=0xFE; I16 c=-2; U16 d=0xFFFE; return a+b+c+d;}
I64 R15b() {I32 a=-2; U32 b=0xFFFFFFFE; return a+b;}
I64 R15c() {I32 a=0x7FFFFFFF; a++; return a;}
I64 R15d() {U32 a=0xFFFFFFFF; a++; return a;}
//Unsigned and signed: shifts, division, comparison
I64 R16a(I64 x) {return x>>4;}
U64 R16b(U64 x) {return x>>4;}
U64 R16c(U64 x,U64 y) {return x/y;}
I64 R16d(I64 x,I64 y) {return x/y;}
I64 R16e(U64 x,U64 y) {return x<y;}
I64 R16f(I64 x,I64 y) {return x<y;}

//lock on 4 bytes, signed and unsigned, and with another operator
I64 R17a() {I32 x=-5; lock x+=3; return x;}
I64 R17b() {U32 u=0xFFFFFFFF; lock u+=2; return u;}
I64 R17c() {I64 x=5; lock x<<=4; return x;}
I64 R18(I64 i)
{//A switch without a check of its bounds
  I64 r=0;
  switch [i] {
    case 0: r=10; break;
    case 1: r=11;
    case 2: r+=5; break;
    case 3: r=13; break;
  }
  return r;
}
I64 R19a() {return Bsf(0x8000000000000000);}
I64 R19b(I64 x) {return Bsr(x);}
I64 R19c() {return Bsf(0x100);}
F64 R19d(F64 a,F64 b) {return a%b;}
I64 R19e(F64 a) {return ToI64(a);}	//Too large: the largest number on RISC-V
I64 R19f(F64 a) {return 1.0<a<=2.5;}
I64 R19g(I64 a) {return a*0x123456789ABCDEF+0x7FFFFFFFFFFFFFFF;}

//A loop and an if whose ends are more than 4 KB apart: a branch by itself doesn't reach that far
#define R20_1	x=x*3+i; y^=x>>3;
#define R20_8	R20_1 R20_1 R20_1 R20_1 R20_1 R20_1 R20_1 R20_1
#define R20_64	R20_8 R20_8 R20_8 R20_8 R20_8 R20_8 R20_8 R20_8
#define R20_512	R20_64 R20_64 R20_64 R20_64 R20_64 R20_64 R20_64 R20_64
I64 R20(I64 n)
{
  I64 i,x=1,y=0;
  for (i=0;i<n;i++) {
    if (i&1) {
      R20_512
    } else {
      R20_64
    }
  }
  return x^y;
}

//Fs is the register tp. Fs->member is read in one step; written, and Fs alone, the long way
class CRTask
{
  I64	a;
  I32	b;
  U8	c;
};
_intern 0x15 CRTask *Fs();
CRTask r_task;

U0 RSetTp(CRTask *t)
{
  asm {DU32 RVW_ARG0,RVW_SET_TP;}
}

I64 R21a() {r_task.a=0x1122334455667788; r_task.b=-7; r_task.c=0xEE; return Fs->a+Fs->b+Fs->c;}
I64 R21b() {Fs->b=5; return r_task.b;}
I64 R21c() {CRTask *t=Fs; return t==&r_task;}

U0 Main(U8 *fdt)
{
  F64 f;
  T("r1a",R1a); T("r1b",R1b); T("r1c",R1c); T("r1d",R1d); T("r1e",R1e);
  T("r2a",R2a); T("r2b",R2b); T("r2c",R2c);
  T("r3a",R3a); T("r3b",R3b(0x100,0));
  T("fe4a",R4a); T("r4b",R4b); T("r4c",R4c(-5)); T("r4d",R4d(-17));
  T("fe5a",R5a); T("fe5b",R5b(5));
  T("fe6a",R6a(3)); T("fe6b",R6b(-1));
  T("r7a",R7a); T("r7b",R7b); T("r7c",R7c); T("r8",R8);
  T("r11a",R11a(0x123456789ABCDE01)); T("r11b",R11b);
  T("r11c",R11c(0x100000000)); T("r11d",R11d(-1));
  TF("r12",R12(&f)); TF("r12p",f);
  TF("r13a",R13a); T("r13b",R13b); T("r13c",R13c);
  T("r14a",R14a); T("r14b",R14b); T("r14c",R14c); T("r14d",R14d);
  T("r14e",R14e); T("r14f",R14f); T("r14g",R14g);
  T("r15a",R15a); T("r15b",R15b); T("r15c",R15c); T("r15d",R15d);
  T("r16a",R16a(-256)); T("r16b",R16b(-256)); T("r16c",R16c(-256,16));
  T("r16d",R16d(-256,16)); T("r16e",R16e(-1,1)); T("r16f",R16f(-1,1));
  T("r17a",R17a); T("r17b",R17b); T("r17c",R17c);
  T("r18a",R18(1)); T("r18b",R18(3)); T("r18c",R18(0));
  T("r19a",R19a); T("r19b",R19b(-1)); T("r19c",R19c);
  TF("r19d",R19d(-7.5,2.0)); T("r19e",R19e(1e30)); T("r19f",R19f(2.5));
  T("r19f2",R19f(1.0)); T("r19g",R19g(3));
  T("r20",R20(3));
  RSetTp(&r_task);
  T("r21a",R21a); T("r21b",R21b); T("r21c",R21c);
  PutS("done\n");
  PowerOff;
}

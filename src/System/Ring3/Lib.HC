//Lib.HC - what a Calico C program in ring 3 has: the usual functions, by asking the system.
//R3Make compiles it in front of every program. Only R3Sys reaches the kernel. The text, math and
//exception sources are the kernel's own, compiled into the program. A function that is declared but
//not here ends the program when it is called, with its name.
#include "::/System/Kernel/KernelA.HH"
#include "::/System/Kernel/KMathA"
#include "::/System/Kernel/KUtils"
#include "::/System/Compiler/CompilerA.HH"
#include "::/System/Ring3/LibSys"
#include "::/System/Kernel/KernelB.HH"
asm {
_MALLOC::
	JMP	I32 &R3MAlloc
_FREE::
	JMP	I32 &R3Free
_MSIZE::
_MSIZE2::
	JMP	I32 &R3MSize
_YIELD::
	JMP	I32 &R3Yield
}
extern U0 Print(U8 *fmt,...);
extern U0 PutChars(U64 ch);
extern U0 PutS(U8 *st);
extern U0 throw(I64 ch=0,Bool no_log=FALSE);
extern I64 GetS(U8 *buf,I64 size,Bool allow_ext=TRUE);
extern U8 *CatPrint(U8 *_dst,U8 *fmt,...);
extern U8 *StrPrint(U8 *dst,U8 *fmt,...);
extern U8 *MStrPrint(U8 *fmt,...);
#include "::/System/Kernel/StrA"
#include "::/System/Kernel/KHashA"
#include "::/System/Kernel/KernelC.HH"
asm {
_R3_SYS::	//Linux's registers: number RAX, then RDI RSI RDX
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RSI
	PUSH	RDI
	PUSH	R11
	MOV	RAX,U64 SF_ARG1[RBP]
	MOV	RDI,U64 SF_ARG2[RBP]
	MOV	RSI,U64 SF_ARG3[RBP]
	MOV	RDX,U64 SF_ARG4[RBP]
	DU8	0x0F,0x05;
	POP	R11
	POP	RDI
	POP	RSI
	POP	RBP
	RET1	32
}
public _extern _R3_SYS I64 R3Sys(I64 num,I64 a=0,I64 b=0,I64 c=0);

U0 R3Exit(I64 code=0)
{//End the program
  R3Sys(60,code);
}

U0 R3Yield()
{//Give the others a turn
  R3Sys(24);
}

U0 R3Puts(U8 *st)
{//Text to the program's output
  U8 *end=st;
  while (*end) end++;
  R3Sys(1,1,st,end-st);
}

//Memory. A free piece is kept in a list by its size: 16 to 2048 bytes in powers of two, larger
//ones as they are.
class CR3Mem
{
  CR3Mem *next;
  I64	size;	//Usable bytes. In front of what MAlloc gives
};
CR3Mem *r3_free[9];
U8 *r3_pool;
I64 r3_pool_left;

U8 *R3MAlloc(I64 size,CTask *mem_task)
{
  no_warn mem_task;
  I64 i=0,n=16,need;
  CR3Mem *m,**prev;
  if (size<0) throw('OutMem');
  while (i<8 && n<size) {
    n<<=1;
    i++;
  }
  if (i==8) n=(size+15)&~15;
  prev=&r3_free[i];
  while (m=*prev) {
    if (m->size>=n) {//Only the list of large ones holds different sizes
      *prev=m->next;
      return m(U8 *)+sizeof(CR3Mem);
    }
    prev=&m->next;
  }
  need=n+sizeof(CR3Mem);
  if (need>r3_pool_left) {
    if (need>=0x10000) {
      m=R3Sys(R3S_MEM,need);
      if (m(I64)<0) throw('OutMem');
      m->size=n;
      return m(U8 *)+sizeof(CR3Mem);
    }
    r3_pool=R3Sys(R3S_MEM,0x40000);
    if (r3_pool(I64)<0) {
      r3_pool_left=0;
      throw('OutMem');
    }
    r3_pool_left=0x40000;
  }
  m=r3_pool;
  r3_pool+=need;
  r3_pool_left-=need;
  m->size=n;
  return m(U8 *)+sizeof(CR3Mem);
}

U0 R3Free(U8 *a)
{
  CR3Mem *m=a-sizeof(CR3Mem);
  I64 i=0,n=16;
  if (!a) return;
  while (i<8 && n<m->size) {
    n<<=1;
    i++;
  }
  m->next=r3_free[i];
  r3_free[i]=m;
}

I64 R3MSize(U8 *a)
{
  CR3Mem *m=a-sizeof(CR3Mem);
  if (!a) return 0;
  return m->size;
}

U0 AdamLog(U8 *fmt,...)
{//The exceptions' log
  no_warn fmt,argc,argv;
}
U8 *Caller(I64 num=1)
{//Who called, num levels up
  U8 **ptr=GetRBP;
  while (num-->=0 && ptr)
    if (num>=0) ptr=*ptr;
  if (ptr) return ptr[1];
  return NULL;
}
Bool Raw(Bool val)
{
  no_warn val;
  return FALSE;
}
U0 BootReveal()
{
}
U0 Panic(U8 *msg=NULL,I64 msg_num=0,Bool panic=TRUE)
{
  no_warn msg_num,panic;
  R3Puts("Ended: ");
  R3Puts(msg);
  R3Puts("\n");
  R3Exit(1);
}

#include "::/System/Kernel/KMathB"
#include "::/System/Kernel/KDataTypes"
#include "::/System/Kernel/StrPrint"
#include "::/System/Kernel/KExcept"
#include "::/System/Kernel/QSort"

U0 PutS(U8 *st)
{
  R3Puts(st);
}
U0 PutChars(U64 ch)
{//Up to 8 letters
  U8 buf[9];
  *buf(U64 *)=ch;
  buf[8]=0;
  R3Puts(buf);
}
U0 Print(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv);
  R3Puts(st);
  Free(st);
}
;

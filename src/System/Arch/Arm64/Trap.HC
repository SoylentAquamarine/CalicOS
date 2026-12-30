/*Exceptions and interrupts on ARM64. The processor jumps into a table of 16
places, 0x80 bytes each, at a multiple of 0x800. TrapInit writes that table.
Every entry saves all registers on the stack as a CA64Regs and calls Trap.
Trap returns the registers to go on with: the same ones, or another task's.
So switching tasks needs no code of its own.

Interrupts are off while Trap runs.*/

class CA64Regs
{
  I64	x[31],		//X29 is the frame, X30 the return address
	pc,flags,	//ELR and SPSR
	sp;		//Before the exception. Only to look at
  F64	d[4];		//Compiled code uses D0 to D2.
};			//304 bytes

#define TRAP_SYNC	4	//Fault, BRK or SVC in the kernel
#define TRAP_IRQ	5
#define ESR_SVC		0x15
#define ESR_BRK		0x3C

#define TRAP_FLAGS	5	//SPSR of a new task: kernel, own SP, interrupts on

U8 trap_space[0x1800];	//Room for the table and the common part
I64 trap_expect=0;	//Faults a test wants: note it and skip the instruction
I64 trap_esr=0,trap_far=0;

extern CA64Regs *IrqDo(CA64Regs *r);	//The board's interrupts
extern CA64Regs *TaskNext(CA64Regs *r);

I64 GetEsr()
{
  asm {DU32 A64_GET_ESR;}
}

I64 GetFar()
{
  asm {DU32 A64_GET_FAR;}
}

U0 SetVbar(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_VBAR,A64_ISB;}
}

U0 CacheLineClean(I64 addr)
{
  asm {DU32 A64_ARG0,A64_DC_CVAU;}
}

U0 CodeSync(U8 *code,I64 size)
{//New instructions were written: make sure the processor sees them.
  I64 i;
  for (i=0;i<size;i+=16)
    CacheLineClean(code+i);
  asm {DU32 A64_DSB,A64_IC_IALLU,A64_DSB,A64_ISB;}
}

U0 IrqOn()
{
  asm {DU32 A64_IRQ_ON;}
}

U0 IrqOff()
{
  asm {DU32 A64_IRQ_OFF;}
}

U0 TrapDump(CA64Regs *r,I64 kind)
{
  I64 i;
  PutS("\nException "); PutHex(kind);
  PutS(" ESR "); PutHex(GetEsr);
  PutS(" address "); PutHex(GetFar);
  PutS("\nPC "); PutHex(r->pc);
  PutS(" flags "); PutHex(r->flags);
  PutS(" SP "); PutHex(r->sp);
  for (i=0;i<31;i++) {
    if (!(i&3))
      PutChar('\n');
    PutS("X"); PutChar('0'+i/10); PutChar('0'+i%10); PutChar(' ');
    PutHex(r->x[i]); PutChar(' ');
  }
  PutChar('\n');
}

CA64Regs *Trap(CA64Regs *r,I64 kind)
{
  I64 why;
  if (kind==TRAP_IRQ)
    return IrqDo(r);
  if (kind==TRAP_SYNC) {
    why=GetEsr>>26&0x3F;
    if (why==ESR_SVC)		//Yield. PC is already after it.
      return TaskNext(r);
    if (trap_expect) {
      trap_expect--;
      trap_esr=GetEsr;
      trap_far=GetFar;
      r->pc+=4;
      return r;
    }
  }
  TrapDump(r,kind);
  PowerOff;
  return r;
}

U32 *TrapPairs(U32 *c,I64 op)
{//STP or LDP of X0 to X29, two at a time
  I64 i;
  for (i=0;i<30;i+=2)
    *c++=op|i<<15|(i+1)<<10|31<<5|i;
  return c;
}

U0 TrapInit()
{//See the top of this file. X2 to X4 are free once they are saved.
  U32 *t=((trap_space+0x7FF)(I64)&~0x7FF),*c,*common=t+0x200;
  I64 i,f=&Trap;
  for (i=0;i<16;i++) {
    c=t+i*32;
    *c++=0xD104C3FF;		//SUB SP,SP,#304
    c=TrapPairs(c,0xA9000000);
    *c++=0xD5384022;		//MRS X2,ELR_EL1
    *c++=0xD5384003;		//MRS X3,SPSR_EL1
    *c++=0xA90F0BFE;		//STP X30,X2,[SP,#240]
    *c++=0x9104C3E4;		//ADD X4,SP,#304
    *c++=0xA91013E3;		//STP X3,X4,[SP,#256]
    *c++=0x6D1107E0;		//STP D0,D1,[SP,#272]
    *c++=0x6D120FE2;		//STP D2,D3,[SP,#288]
    *c++=0x910003E0;		//MOV X0,SP
    *c++=0xD2800001|i<<5;	//MOVZ X1,#i
    *c=0x14000000|(common-c);	//B common
  }
  c=common;
  *c++=0xA9BF07E0;		//STP X0,X1,[SP,#-16]!: the two arguments
  for (i=0;i<4;i++)		//X16=&Trap
    *c++=0xF2800010|i<<21|f.u16[i]<<5;
  *c++=0xD63F0200;		//BLR X16
  *c++=0x9100001F;		//MOV SP,X0
  *c++=0xA94F0BFE;		//LDP X30,X2,[SP,#240]
  *c++=0xF94083E3;		//LDR X3,[SP,#256]
  *c++=0xD5184022;		//MSR ELR_EL1,X2
  *c++=0xD5184003;		//MSR SPSR_EL1,X3
  *c++=0x6D5107E0;		//LDP D0,D1,[SP,#272]
  *c++=0x6D520FE2;		//LDP D2,D3,[SP,#288]
  c=TrapPairs(c,0xA9400000);
  *c++=0x9104C3FF;		//ADD SP,SP,#304
  *c++=0xD69F03E0;		//ERET
  CodeSync(t,(c-t)*4);
  SetVbar(t);
}

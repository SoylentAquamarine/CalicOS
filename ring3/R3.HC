//R3.HC - ring 3 prototype, loaded at run time (docs/PROTECTION.md, steps 2 to 6).
//Each program runs in a task of its own; several can run at once. Once it works it moves into
//the kernel.
//
//  Address space: a top-level page table of its own. Entry 0 (the kernel, all of memory, ring 0
//    only since step 1) is shared; entry 1 (512 GB up) is the program's: code at R3_BASE,
//    read-only, and a stack at the top of the first 2 MB, writable. Nothing else is open to it.
//  System calls: the syscall instruction, Linux x86-64 numbers and registers. write (1) to
//    fd 1 or 2 and exit (60). Anything else returns -ENOSYS.
//  Faults in ring 3 (divide, bad instruction, protection, page) end the program, not the system.
//  Preemption: a timer tick that lands in ring 3 makes the program give up its turn. The kernel's
//    own timer handler always resumes in ring 0 (it returns through the task switcher), so it is
//    never allowed to return to ring 3 code directly: it would run the program in ring 0.
//
//syscall and sysret load fixed segment numbers, 8 bytes apart. CalicOS's table spaces entries 16
//bytes apart and leaves the second half of each empty, so two halves are filled here:
//  0x48 ring 0 data (syscall: CS 0x40 = cs64, SS 0x48)
//  0x78 ring 3 code (sysret: SS 0x68+8 = 0x70 = ds_ring3, CS 0x68+16 = 0x78)
//On entry from ring 3 no register is free, so the user stack pointer is parked for a moment in
//the running task's CTask.rsp, which holds nothing while a task runs (Yield and the timer fill
//it when the task is switched out).

#define R3_BASE		0x8000000000	//512 GB: top-level entry 1
#define R3_SIZE		0x200000	//One page table: 2 MB
#define R3_STK_PAGES	4
#define R3_KSTK		0x10000
#define R3_OUT		4096
#define R3_US		0x73		//Ring 3 data, as a selector
#define R3_UC		0x7B		//Ring 3 code
#define R3_ENOSYS	(-38)
#define R3_EFAULT	(-14)
#define R3_EBADF	(-9)

class CR3Proc
{
  I64	ret_rsp,kstk_top,cr3,ustk,entry,
	code,fvec,frip,cr2,stop,done,detached,ticks,calls,out_len;
  U8	*kstk,*blk;
  CTask	*task;
  U8	out[R3_OUT+1];
};

I64 r3_inited=0,r3_kcr3,r3_old0,r3_old6,r3_old13,r3_old14,r3_old_timer;

//Who was running at each timer tick, per processor: the last 1024 ticks (TaskMgr.HC)
#define R3_TCPUS	16
#define R3_MAXP		64
I64 r3_tpos[R3_TCPUS];
CTask *r3_tbuf[R3_TCPUS*1024];
CR3Proc *r3_procs[R3_MAXP];	//Live ring 3 programs

U0 R3Sample()
{//From the timer interrupt
  I64 c=Gs->num;
  if (c<R3_TCPUS)
    r3_tbuf[c<<10+(r3_tpos[c]++&1023)]=Fs;
}

asm {
_R3_GET_CR3::
	DU8	0x0F,0x20,0xD8;		//MOV RAX,CR3
	RET
_R3_SET_CR3::
	PUSH	RBP
	MOV	RBP,RSP
	MOV	RAX,U64 SF_ARG1[RBP]
	DU8	0x0F,0x22,0xD8;		//MOV CR3,RAX
	POP	RBP
	RET1	8
_R3_RDMSR::
	PUSH	RBP
	MOV	RBP,RSP
	MOV	RCX,U64 SF_ARG1[RBP]
	DU8	0x0F,0x32;		//RDMSR
	SHL	RDX,32
	MOV	EAX,EAX
	OR	RAX,RDX
	POP	RBP
	RET1	8
_R3_GO::	//U0 R3Go(CR3Proc *p): into ring 3; returns when the program ends
	PUSH	RBP
	MOV	RBP,RSP
	MOV	RAX,U64 SF_ARG1[RBP]
	PUSH	RBX
	PUSH	RSI
	PUSH	RDI
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	MOV	U64 CR3Proc.ret_rsp[RAX],RSP
	CLI
	PUSH	U32 R3_US
	PUSH	U64 CR3Proc.ustk[RAX]
	PUSH	U32 0x202
	PUSH	U32 R3_UC
	PUSH	U64 CR3Proc.entry[RAX]
	XOR	RAX,RAX			//Nothing of the kernel's in its registers
	XOR	RBX,RBX
	XOR	RCX,RCX
	XOR	RDX,RDX
	XOR	RSI,RSI
	XOR	RDI,RDI
	XOR	RBP,RBP
	XOR	R8,R8
	XOR	R9,R9
	XOR	R10,R10
	XOR	R11,R11
	XOR	R12,R12
	XOR	R13,R13
	XOR	R14,R14
	XOR	R15,R15
	IRET
_R3_BACK::
	POP	R15
	POP	R14
	POP	R13
	POP	R12
	POP	RDI
	POP	RSI
	POP	RBX
	POP	RBP
	STI
	RET1	8
_R3_LEAVE::	//U0 R3Leave(CR3Proc *p): back to R3Go's caller, on its stack. Never returns.
	CLI
	MOV	RAX,U64 8[RSP]
	MOV	RSP,U64 CR3Proc.ret_rsp[RAX]
	JMP	I32 _R3_BACK
}
_extern _R3_GET_CR3 I64 R3GetCr3();
_extern _R3_SET_CR3 U0 R3SetCr3(I64 v);
_extern _R3_RDMSR I64 R3RdMsr(I64 msr);
_extern _R3_LEAVE U0 R3Leave(CR3Proc *p);
_extern _R3_GO U0 R3Go(CR3Proc *p);

U0 R3Arm(CR3Proc *p)
{//Before going back to ring 3: its page tables, and its kernel stack for the next entry
  R3SetCr3(p->cr3);
  Gs->tss->rsp0=p->kstk_top;
}

I64 R3Write(CR3Proc *p,I64 fd,I64 buf,I64 len)
{//Linux write(2), into the program's output. The buffer must lie inside the program's memory.
  if (fd!=1 && fd!=2) return R3_EBADF;
  if (len<0 || len>R3_OUT) return R3_EFAULT;
  if (buf<R3_BASE || buf+len>R3_BASE+R3_SIZE) return R3_EFAULT;
  if (p->out_len+len>R3_OUT) len=R3_OUT-p->out_len;
  MemCpy(p->out+p->out_len,buf,len);
  p->out_len+=len;
  p->out[p->out_len]=0;
  return len;
}

I64 R3Sys(I64 *f)
{//f: rax rdx rsi rdi r8 r9 r10 ... as pushed by R3_SYSCALL
  CR3Proc *p=Fs->user_data;
  I64 res=R3_ENOSYS;
  p->calls++;
  switch (f[0]) {
    case 1:
      res=R3Write(p,f[3],f[2],f[1]);
      break;
    case 60:
    case 231:	//exit_group
      p->code=f[3];
      R3Leave(p);
  }
  if (p->stop) {
    p->code=-2;
    R3Leave(p);
  }
  R3Arm(p);
  return res;
}

U0 R3Preempt()
{//A timer tick landed in ring 3: give the others a turn
  CR3Proc *p=Fs->user_data;
  p->ticks++;
  if (p->stop) {
    p->code=-2;
    R3Leave(p);
  }
  Yield;
  R3Arm(p);
}

asm {
R3_SYSCALL::	//syscall lands here: ring 0, interrupts off, still on the program's stack
	DU8	0x64,0x48,0x89,0x24,0x25;	//MOV FS:[CTask.rsp],RSP
	DU32	CTask.rsp;
	DU8	0x65,0x48,0x8B,0x24,0x25;	//MOV RSP,GS:[CCPU.tss]
	DU32	CCPU.tss;
	MOV	RSP,U64 CTSS.rsp0[RSP]
	DU8	0x64,0xFF,0x34,0x25;		//PUSH FS:[CTask.rsp]
	DU32	CTask.rsp;
	PUSH	R11
	PUSH	RCX
	PUSH	RBP
	PUSH	RBX
	PUSH	R15
	PUSH	R14
	PUSH	R13
	PUSH	R12
	PUSH	R10
	PUSH	R9
	PUSH	R8
	PUSH	RDI
	PUSH	RSI
	PUSH	RDX
	PUSH	RAX
	MOV	RAX,RSP
	STI
	PUSH	RAX
	CALL	&R3Sys
	CLI
	MOV	U64 [RSP],RAX
	POP	RAX
	POP	RDX
	POP	RSI
	POP	RDI
	POP	R8
	POP	R9
	POP	R10
	POP	R12
	POP	R13
	POP	R14
	POP	R15
	POP	RBX
	POP	RBP
	POP	RCX
	POP	R11
	POP	RSP
	DU8	0x48,0x0F,0x07;		//SYSRETQ

R3_TIMER::	//Timer tick. Note who was running, then: from ring 0, the kernel's handler as before.
	PUSH	RAX
	PUSH	RBX
	PUSH	RCX
	PUSH	RDX
	PUSH	RSI
	PUSH	RDI
	PUSH	RBP
	PUSH	R8
	PUSH	R9
	PUSH	R10
	PUSH	R11
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	CALL	&R3Sample
	POP	R15
	POP	R14
	POP	R13
	POP	R12
	POP	R11
	POP	R10
	POP	R9
	POP	R8
	POP	RBP
	POP	RDI
	POP	RSI
	POP	RDX
	POP	RCX
	POP	RBX
	POP	RAX
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old_timer]
	RET
@@05:	PUSH	RAX			//From ring 3: run the kernel's handler on a ring 0 frame
	MOV	RAX,RSP			//that resumes at R3_TIMER_BACK, then give up the turn.
	PUSH	U32 CGDT.ds
	PUSH	RAX
	PUSHFD
	PUSH	U32 CGDT.cs64
	LEA	RAX,[R3_TIMER_BACK]
	PUSH	RAX
	PUSH	U64 [&r3_old_timer]
	RET
R3_TIMER_BACK::
	POP	RAX
	PUSH	RAX
	PUSH	RBX
	PUSH	RCX
	PUSH	RDX
	PUSH	RSI
	PUSH	RDI
	PUSH	RBP
	PUSH	R8
	PUSH	R9
	PUSH	R10
	PUSH	R11
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	STI
	CALL	&R3Preempt
	CLI
	POP	R15
	POP	R14
	POP	R13
	POP	R12
	POP	R11
	POP	R10
	POP	R9
	POP	R8
	POP	RBP
	POP	RDI
	POP	RSI
	POP	RDX
	POP	RCX
	POP	RBX
	POP	RAX
	IRET

R3_FAULT::	//RAX=the program, from ring 3. Ends it.
	MOV	RBX,RAX
	DU8	0x0F,0x20,0xD0;		//MOV RAX,CR2
	MOV	U64 CR3Proc.cr2[RBX],RAX
	MOV	U64 CR3Proc.code[RBX],-1
	MOV	RSP,U64 CR3Proc.ret_rsp[RBX]
	JMP	I32 _R3_BACK

R3_F0::	//Divide error, no error code
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old0]
	RET
@@05:	XOR	RAX,RAX
	MOV	RAX,FS:CTask.addr[RAX]
	MOV	RAX,U64 CTask.user_data[RAX]
	MOV	U64 CR3Proc.fvec[RAX],0
	MOV	RBX,U64 [RSP]
	MOV	U64 CR3Proc.frip[RAX],RBX
	JMP	I32 R3_FAULT

R3_F6::	//Invalid opcode, no error code
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old6]
	RET
@@05:	XOR	RAX,RAX
	MOV	RAX,FS:CTask.addr[RAX]
	MOV	RAX,U64 CTask.user_data[RAX]
	MOV	U64 CR3Proc.fvec[RAX],6
	MOV	RBX,U64 [RSP]
	MOV	U64 CR3Proc.frip[RAX],RBX
	JMP	I32 R3_FAULT

R3_F13::	//General protection, error code
	TEST	U8 16[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old13]
	RET
@@05:	XOR	RAX,RAX
	MOV	RAX,FS:CTask.addr[RAX]
	MOV	RAX,U64 CTask.user_data[RAX]
	MOV	U64 CR3Proc.fvec[RAX],13
	MOV	RBX,U64 8[RSP]
	MOV	U64 CR3Proc.frip[RAX],RBX
	JMP	I32 R3_FAULT

R3_F14::	//Page fault, error code
	TEST	U8 16[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old14]
	RET
@@05:	XOR	RAX,RAX
	MOV	RAX,FS:CTask.addr[RAX]
	MOV	RAX,U64 CTask.user_data[RAX]
	MOV	U64 CR3Proc.fvec[RAX],14
	MOV	RBX,U64 8[RSP]
	MOV	U64 CR3Proc.frip[RAX],RBX
	JMP	I32 R3_FAULT
}

U0 R3CpuInit()
{//This processor: syscall on, where it lands, which segments, which flags it clears
  SetMSR(IA32_EFER,R3RdMsr(IA32_EFER)|1);		//SCE
  SetMSR(0xC0000081,0x0068<<48|0x0040<<32);		//STAR
  SetMSR(0xC0000082,R3_SYSCALL);			//LSTAR
  SetMSR(0xC0000084,0x40700);				//FMASK: IF TF DF AC
}

Bool R3Init()
{//Once: the two segment halves, and the fault and timer handlers (shared by all processors)
  if (r3_inited) return TRUE;
  r3_kcr3=R3GetCr3&~0xFFF;
  if (r3_kcr3(I64 *)[1]) {
    "R3: kernel uses top-level entry 1\n";
    return FALSE;
  }
  *((&sys_gdt)(U8 *)+0x48)(U64 *)=0x00CF92000000FFFF;	//Ring 0 data
  *((&sys_gdt)(U8 *)+0x78)(U64 *)=0x0020FA0000000000;	//Ring 3 code, 64-bit
  r3_old0 =IntEntrySet(0,R3_F0);
  r3_old6 =IntEntrySet(6,R3_F6);
  r3_old13=IntEntrySet(13,R3_F13);
  r3_old14=IntEntrySet(14,R3_F14);
  r3_old_timer=IntEntrySet(I_TIMER,R3_TIMER);
  r3_inited=1;
  return TRUE;
}

U0 R3ProcAdd(CR3Proc *p)
{
  I64 i;
  for (i=0;i<R3_MAXP;i++)
    if (!LBts(&r3_procs[i],63)) {	//Bit 63 claims the slot; never set in a real pointer
      r3_procs[i]=p;
      return;
    }
}

U0 R3ProcDel(CR3Proc *p)
{
  I64 i;
  for (i=0;i<R3_MAXP;i++)
    if (r3_procs[i]==p)
      r3_procs[i]=NULL;
}

CR3Proc *R3ProcFind(CTask *t)
{//The ring 3 program running in task t, or NULL
  I64 i;
  CR3Proc *p;
  for (i=0;i<R3_MAXP;i++) {
    p=r3_procs[i];
    if (p && !Bt(&p,63) && p->task==t)
      return p;
  }
  return NULL;
}

U0 R3TaskMain(CR3Proc *p)
{
  Fs->user_data=p;
  R3CpuInit;
  R3Arm(p);
  R3Go(p);
  R3SetCr3(r3_kcr3);
  R3ProcDel(p);
  Gs->tss->rsp0=Gs->tss->st0(U8 *)+MSize(Gs->tss->st0);
  if (p->detached) {	//Nobody waits for it: free it here
    Free(p->kstk);
    Free(p->blk);
    Free(p);
  } else
    p->done=TRUE;
}

CR3Proc *R3Spawn(U8 *code,I64 len,U8 *name="Ring3",I64 cpu=-1,Bool detach=FALSE)
{//Start len bytes of machine code in ring 3, in a new task. R3Wait for its end, unless detached.
  CR3Proc *p;
  I64 *pml4,*pml3,*pml2,*pt,i;
  U8 *pg;
  if (len<1 || len>0x1000 || !R3Init) return NULL;
  p=CAlloc(sizeof(CR3Proc),adam_task);
  //All its pages from one block, 4 KB aligned: 4 tables, code, stack. (Freeing pages from
  //MAllocAligned faulted in the kernel after a program had run.)
  p->blk=MAlloc((5+R3_STK_PAGES+1)<<12,adam_task);
  pg=(p->blk+0xFFF)&~0xFFF;
  MemSet(pg,0,(5+R3_STK_PAGES)<<12);
  pml4=pg;
  pml3=pg+0x1000;
  pml2=pg+0x2000;
  pt=pg+0x3000;
  MemCpy(pml4,r3_kcr3(U8 *),0x1000);
  pml4[1]=pml3(I64)|7;
  pml3[0]=pml2(I64)|7;
  pml2[0]=pt(I64)|7;
  MemCpy(pg+0x4000,code,len);
  pt[0]=(pg+0x4000)(I64)|5;			//Code: present, ring 3, read-only
  for (i=0;i<R3_STK_PAGES;i++)
    pt[511-i]=(pg+(5+i)<<12)(I64)|7;		//Stack: present, writable, ring 3
  p->kstk=MAlloc(R3_KSTK,adam_task);
  p->kstk_top=(p->kstk+R3_KSTK)&~15;
  p->cr3=pml4;
  p->ustk=R3_BASE+R3_SIZE;
  p->entry=R3_BASE;
  p->fvec=-1;
  p->detached=detach;
  R3ProcAdd(p);			//Before it can start, and so end
  p->task=Spawn(&R3TaskMain,p,name,cpu);
  return p;
}

U0 R3Stop(CR3Proc *p)
{//Ends it at its next system call or timer tick
  p->stop=1;
}

I64 R3Wait(CR3Proc *p,I64 ms=0,Bool show=TRUE)
{//Wait for the end (ms=0: for ever), show its output, free it. Its exit code, -1 after a
//fault, -2 when stopped, -3 if still running after ms (then it is left running).
  F64 t0=tS;
  I64 res;
  if (!p) return -1;
  while (!p->done) {
    if (ms && (tS-t0)*1000>ms) return -3;
    Sleep(1);
  }
  if (show && p->out_len)
    "%s",p->out;
  if (show && p->fvec>=0)
    "R3: program stopped by fault %d at %X (address %X)\n",p->fvec,p->frip,p->cr2;
  res=p->code;
  Free(p->kstk);
  Free(p->blk);
  Free(p);
  return res;
}

I64 R3Run(U8 *code,I64 len)
{//Run it and wait for the end
  return R3Wait(R3Spawn(code,len));
}

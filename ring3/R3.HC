//R3.HC - ring 3 prototype, loaded at run time (docs/PROTECTION.md, steps 2 to 5).
//One program at a time, in the task that calls R3Run. Once it works it moves into the kernel.
//
//  Address space: a top-level page table of its own. Entry 0 (the kernel, all of memory, ring 0
//    only since step 1) is shared; entry 1 (512 GB up) is the program's: code at R3_BASE,
//    read-only, and a stack at the top of the first 2 MB, writable. Nothing else is open to it.
//  System calls: the syscall instruction, Linux x86-64 numbers and registers. write (1) to
//    fd 1 or 2 and exit (60). Anything else returns -ENOSYS.
//  Faults in ring 3 (divide, bad instruction, protection, page) end the program, not the system.
//
//syscall and sysret load fixed segment numbers, 8 bytes apart. CalicOS's table spaces entries 16
//bytes apart and leaves the second half of each empty, so two halves are filled here:
//  0x48 ring 0 data (syscall: CS 0x40 = cs64, SS 0x48)
//  0x78 ring 3 code (sysret: SS 0x68+8 = 0x70 = ds_ring3, CS 0x68+16 = 0x78)

#define R3_BASE		0x8000000000	//512 GB: top-level entry 1
#define R3_SIZE		0x200000	//One page table: 2 MB
#define R3_STK_PAGES	4
#define R3_KSTK		0x10000
#define R3_US		0x73		//Ring 3 data, as a selector
#define R3_UC		0x7B		//Ring 3 code
#define R3_ENOSYS	(-38)
#define R3_EFAULT	(-14)
#define R3_EBADF	(-9)

I64 r3_busy=0,r3_kstk,r3_ursp,r3_ret_rsp,r3_exiting,r3_code,
	r3_fvec,r3_frip,r3_cr2,r3_ustk,r3_entry,
	r3_old0,r3_old6,r3_old13,r3_old14;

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
}
_extern _R3_GET_CR3 I64 R3GetCr3();
_extern _R3_SET_CR3 U0 R3SetCr3(I64 v);
_extern _R3_RDMSR I64 R3RdMsr(I64 msr);

I64 R3Write(I64 fd,I64 buf,I64 len)
{//Linux write(2), to this task's window. The buffer must lie inside the program's memory.
  U8 *k;
  if (fd!=1 && fd!=2) return R3_EBADF;
  if (len<0 || len>4096) return R3_EFAULT;
  if (buf<R3_BASE || buf+len>R3_BASE+R3_SIZE) return R3_EFAULT;
  k=MAlloc(len+1);
  MemCpy(k,buf,len);	//Copy first: the program can't change it while it's used
  k[len]=0;
  "%s",k;
  Free(k);
  return len;
}

I64 R3Sys(I64 *f)
{//f: rax rdx rsi rdi r8 r9 r10 ... as pushed by R3_SYSCALL
  switch (f[0]) {
    case 1:
      return R3Write(f[3],f[2],f[1]);
    case 60:
    case 231:	//exit_group
      r3_code=f[3];
      r3_exiting=1;
      return 0;
  }
  return R3_ENOSYS;
}

asm {
R3_SYSCALL::	//syscall lands here: ring 0, interrupts off, still on the program's stack
	MOV	U64 [&r3_ursp],RSP
	MOV	RSP,U64 [&r3_kstk]
	PUSH	U64 [&r3_ursp]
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
	CMP	U64 [&r3_exiting],0
	JNE	I32 R3_LEAVE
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

R3_LEAVE::	//Back to R3Go's caller, in ring 0, on its own stack
	MOV	RSP,U64 [&r3_ret_rsp]
	JMP	I32 _R3_BACK

R3_FAULT::
	DU8	0x0F,0x20,0xD0;		//MOV RAX,CR2
	MOV	U64 [&r3_cr2],RAX
	MOV	U64 [&r3_exiting],1
	MOV	U64 [&r3_code],-1
	JMP	I32 R3_LEAVE

R3_F0::	//Divide error, no error code
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old0]
	RET
@@05:	MOV	U64 [&r3_fvec],0
	MOV	RAX,U64 [RSP]
	MOV	U64 [&r3_frip],RAX
	JMP	I32 R3_FAULT

R3_F6::	//Invalid opcode, no error code
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old6]
	RET
@@05:	MOV	U64 [&r3_fvec],6
	MOV	RAX,U64 [RSP]
	MOV	U64 [&r3_frip],RAX
	JMP	I32 R3_FAULT

R3_F13::	//General protection, error code
	TEST	U8 16[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old13]
	RET
@@05:	MOV	U64 [&r3_fvec],13
	MOV	RAX,U64 8[RSP]
	MOV	U64 [&r3_frip],RAX
	JMP	I32 R3_FAULT

R3_F14::	//Page fault, error code
	TEST	U8 16[RSP],3
	JNZ	@@05
	PUSH	U64 [&r3_old14]
	RET
@@05:	MOV	U64 [&r3_fvec],14
	MOV	RAX,U64 8[RSP]
	MOV	U64 [&r3_frip],RAX
	JMP	I32 R3_FAULT

_R3_GO::	//U0 R3Go(): into ring 3 at r3_entry; returns when the program ends
	PUSH	RBP
	PUSH	RBX
	PUSH	RSI
	PUSH	RDI
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	MOV	U64 [&r3_ret_rsp],RSP
	CLI
	PUSH	U32 R3_US
	PUSH	U64 [&r3_ustk]
	PUSH	U32 0x202
	PUSH	U32 R3_UC
	PUSH	U64 [&r3_entry]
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
	RET
}
_extern _R3_GO U0 R3Go();

U0 R3GdtFill()
{//The two halves syscall and sysret need (see the top)
  *((&sys_gdt)(U8 *)+0x48)(U64 *)=0x00CF92000000FFFF;	//Ring 0 data
  *((&sys_gdt)(U8 *)+0x78)(U64 *)=0x0020FA0000000000;	//Ring 3 code, 64-bit
}

U0 R3CpuInit()
{//This processor: syscall on, where it lands, which segments, which flags it clears
  SetMSR(IA32_EFER,R3RdMsr(IA32_EFER)|1);		//SCE
  SetMSR(0xC0000081,0x0068<<48|0x0040<<32);		//STAR
  SetMSR(0xC0000082,R3_SYSCALL);			//LSTAR
  SetMSR(0xC0000084,0x40700);				//FMASK: IF TF DF AC
}

I64 R3Run(U8 *code,I64 len)
{//Run len bytes of machine code in ring 3. Returns its exit code, or -1 after a fault.
  I64 *pml4,*pml3,*pml2,*pt,kcr3,old_rsp0,i,res;
  U8 *cpage,*kstk,*blk,*pg;
  if (len<1 || len>0x1000) return -1;
  if (LBts(&r3_busy,0)) {
    "R3: another ring 3 program is running\n";
    return -1;
  }
  kcr3=R3GetCr3&~0xFFF;
  if (kcr3(I64 *)[1]) {
    "R3: kernel uses top-level entry 1\n";
    LBtr(&r3_busy,0);
    return -1;
  }
  //All its pages from one block, 4 KB aligned: 4 tables, code, stack
  blk=MAlloc((5+R3_STK_PAGES+1)<<12,adam_task);
  pg=(blk+0xFFF)&~0xFFF;
  MemSet(pg,0,(5+R3_STK_PAGES)<<12);
  pml4=pg;
  pml3=pg+0x1000;
  pml2=pg+0x2000;
  pt=pg+0x3000;
  cpage=pg+0x4000;
  MemCpy(pml4,kcr3(U8 *),0x1000);
  pml4[1]=pml3(I64)|7;
  pml3[0]=pml2(I64)|7;
  pml2[0]=pt(I64)|7;
  MemCpy(cpage,code,len);
  pt[0]=cpage(I64)|5;				//Code: present, ring 3, read-only
  for (i=0;i<R3_STK_PAGES;i++) {
    pt[511-i]=(pg+(5+i)<<12)(I64)|7;			//Stack: present, writable, ring 3
  }
  kstk=MAlloc(R3_KSTK,adam_task);
  r3_kstk=(kstk+R3_KSTK)&~15;
  r3_ustk=R3_BASE+R3_SIZE;
  r3_entry=R3_BASE;
  r3_exiting=0;
  r3_fvec=-1;
  r3_code=0;
  R3GdtFill;
  R3CpuInit;
  r3_old0 =IntEntrySet(0,R3_F0);
  r3_old6 =IntEntrySet(6,R3_F6);
  r3_old13=IntEntrySet(13,R3_F13);
  r3_old14=IntEntrySet(14,R3_F14);
  old_rsp0=Gs->tss->rsp0;
  Gs->tss->rsp0=r3_kstk;
  R3SetCr3(pml4);
  R3Go;
  R3SetCr3(kcr3);
  Gs->tss->rsp0=old_rsp0;
  IntEntrySet(14,r3_old14);
  IntEntrySet(13,r3_old13);
  IntEntrySet(6,r3_old6);
  IntEntrySet(0,r3_old0);
  res=r3_code;
  if (r3_fvec>=0)
    "R3: program stopped by fault %d at %X (address %X)\n",r3_fvec,r3_frip,r3_cr2;
  Free(kstk);
  Free(blk);
  LBtr(&r3_busy,0);
  return res;
}

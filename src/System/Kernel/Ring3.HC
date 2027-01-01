//Ring3.HC - programs in ring 3 (docs/PROTECTION.md, steps 2 to 8; docs/ring3/README.md).
//Each program runs in a task of its own; several can run at once.
//
//  Address space: a top-level page table of its own. Entry 0 (the kernel, all of memory, ring 0
//    only) is shared; entry 1 (512 GB up) is the program's: code at R3_BASE, read-only, and a
//    stack at the top of the first 2 MB, writable. Nothing else is open to it.
//  System calls: the syscall instruction, Linux x86-64 numbers and registers. write (1) to
//    fd 1 or 2 and exit (60, 231). Anything else returns -ENOSYS.
//  Faults in ring 3 end the program, not the system.
//  Preemption: a timer tick that lands in ring 3 makes the program give up its turn. IRQ_TIMER
//    always resumes in ring 0 (it returns through the task switcher), so it is never allowed to
//    return to ring 3 code directly: it would run the program in ring 0.
//  The end from outside: Kill of its task works at any time. TaskEnd calls R3TaskEnded.
//
//syscall and sysret load fixed segment numbers, 8 bytes apart. The segment table spaces entries
//16 bytes apart and leaves the second half of each empty, so two halves are filled here:
//  0x48 ring 0 data (syscall: CS 0x40 = cs64, SS 0x48)
//  0x78 ring 3 code (sysret: SS 0x6B+8 = 0x73 = ds_ring3, CS 0x6B+16 = 0x7B, both with ring 3 in them)

class CR3Cpu	//Per processor, reached through SWAPGS on syscall
{
  I64	ursp,ktop,pad[6];
};
CR3Cpu *r3_cpus;		//MP_PROCESSORS_NUM of them
I64 r3_kcr3;			//The kernel's page tables
I64 r3_nx;	//No-execute bit for the program's data pages, when the processor has it

U0 R3Sample()
{//From IRQ_TIMER: note who was running, for the task manager
  I64 c=Gs->num;
  if (r3_tbuf && c<R3_TCPUS)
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
	PUSH	R10		//Calico C keeps variables there as well
	PUSH	R11
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	MOV	U64 CR3Proc.ret_rsp[RAX],RSP
	MOV	RCX,U64 CR3Proc.kstk_top[RAX]	//Clean floating point
	MOV	RCX,U64 40[RCX]
	FXRSTOR	U64 [RCX]
	CLI
	PUSH	U32 R3_US
	PUSH	U64 CR3Proc.ustk[RAX]
	PUSH	U32 0x202
	PUSH	U32 R3_UC
	PUSH	U64 CR3Proc.entry[RAX]
	MOV	RAX,U64 CR3Proc.kstk_top[RAX]	//Its FS base: 0, or its task record
	MOV	RAX,U64 16[RAX]
	MOV	RDX,RAX
	SHR	RDX,32
	MOV	ECX,0xC0000100
	DU8	0x0F,0x30;		//WRMSR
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
	POP	R11
	POP	R10
	POP	RDI
	POP	RSI
	POP	RBX
	POP	RBP
	STI
	RET1	8
_R3_NX_OK::	//I64 R3NxOk(): 1 if the processor has no-execute pages
	PUSH	RBX
	MOV	EAX,0x80000001
	CPUID
	MOV	EAX,EDX
	SHR	EAX,20
	AND	EAX,1
	POP	RBX
	RET
_R3_LEAVE::	//U0 R3Leave(CR3Proc *p): back to R3Go's caller, on its stack. Never returns.
	CLI
	MOV	RAX,U64 8[RSP]
	MOV	RSP,U64 CR3Proc.ret_rsp[RAX]
	JMP	I8 _R3_BACK
}
_extern _R3_GET_CR3 I64 R3GetCr3();
_extern _R3_SET_CR3 U0 R3SetCr3(I64 v);
_extern _R3_RDMSR I64 R3RdMsr(I64 msr);
_extern _R3_LEAVE U0 R3Leave(CR3Proc *p);
_extern _R3_GO U0 R3Go(CR3Proc *p);
_extern _R3_NX_OK I64 R3NxOk();

U0 R3Arm(CR3Proc *p)
{//Before going back to ring 3: its page tables, and its kernel stack for the next entry. Above
//the stack's top, for entries from ring 3 to set things back from (R3_FIXBASES): the task, the
//processor, the program's own FS base, the processor's scratch block, and (set by R3Spawn) where
//the program's floating-point state goes and a clean one.
  I64 *top=p->kstk_top,c=Gs->num;
  R3SetCr3(p->cr3);
  Gs->tss->rsp0=top;
  top[0]=Fs;
  top[1]=Gs;
  top[3]=&r3_cpus[c];
  r3_cpus[c].ktop=top;
}

U0 R3Disarm()
{//This processor: the kernel's own page tables and interrupt stack
  R3SetCr3(r3_kcr3);
  Gs->tss->rsp0=Gs->tss->st0(U8 *)+MSize(Gs->tss->st0);
}

I64 R3Page(CR3Proc *p,I64 va)
{//The page table entry of an address, 0 if the program can't reach it
  I64 l,e,*t=p->cr3;
  for (l=39;l>=12;l-=9) {
    e=t[va>>l&511];
    if (e&R3_PG_USER!=R3_PG_USER) return 0;	//The kernel's are closed to ring 3
    t=e&0xFFFFFFFFFF000;
  }
  return e;
}

Bool R3UserOk(CR3Proc *p,I64 buf,I64 len,Bool write=FALSE)
{//Is every byte of it the program's own memory (and writable by it)? A page that isn't there
//would be a fault in the kernel.
  I64 va,need=R3_PG_USER,img=R3_IMG;
  if (write) need=R3_PG_WRITE;
  if (!(0<=len<=R3_HEAP_MAX)) return FALSE;
  if (!(R3_BASE<=buf<=R3_HEAP+R3_HEAP_MAX-len) && !(img<=buf<=img+R3_IMG_MAX-len))
    return FALSE;
  if (len)
    for (va=buf&~0xFFF;va<buf+len;va+=0x1000)
      if (R3Page(p,va)&need!=need)
	return FALSE;
  return TRUE;
}

U0 R3BlockFree(CR3Proc *p)
{//The last one
  CMemBlk *m;
  PUSHFD
  CLI	//A task can be ended between any two instructions: the list has to be right at each of them
  m=p->blks;
  p->blks=*(m+1)(CMemBlk **);
  p->blk_cnt--;
  p->mem-=m->pags<<MEM_PAG_BITS;
  if (m(I64)>=0x80000000) MemPagFree(m,sys_high_bp);
  else MemPagFree(m);
  POPFD
}

U8 *R3Block(CR3Proc *p,I64 pages,Bool high=FALSE)
{//Zeroed whole pages, freed with the program. Never the last of the memory: the system would stop.
//high: from above 2 GB. The blocks are a chain: the address of the one before stands behind the
//allocator's head, where there is always room before the first whole page. So at no moment is there
//memory that R3ProcFree doesn't know of, and no list that has to grow
  U8 *b;
  CMemBlk *m;
  I64 i,n;
  CBlkPool *bp=sys_code_bp;
  if (high) bp=sys_high_bp;
  PUSHFD
  CLI
  //The pool itself keeps the reserve: it knows how much it rounds up, and other processors take some too
  if (m=MemPagAlloc((pages+1)<<(12-MEM_PAG_BITS),bp,R3_MEM_KEEP)) {
    *(m+1)(CMemBlk **)=p->blks;
    p->blks=m;
    p->blk_cnt++;
    p->mem+=m->pags<<MEM_PAG_BITS;
  }
  POPFD
  if (!m) throw('OutMem');
  b=(m(I64)+sizeof(CMemBlk)+sizeof(U8 *)+0xFFF)&~0xFFF;
  for (i=0;i<pages<<12;i+=n) {//A gigabyte takes a while: the others get their turn in between
    if (i) Yield;
    n=MinI64(pages<<12-i,0x1000000);
    MemSet(b+i,0,n);
  }
  return b;
}

I64 *R3Table(CR3Proc *p,I64 va)
{//The last table on the way to an address. It makes the ones that are missing
  I64 l,*t=p->cr3,*e;
  for (l=39;l>12;l-=9) {
    e=&t[va>>l&511];
    if (!(*e&1)) *e=R3Block(p,1)(I64)|R3_PG_WRITE;
    t=*e&0xFFFFFFFFFF000;
  }
  return t;
}

U0 R3Map(CR3Proc *p,I64 va,U8 *mem,I64 pages,I64 flags)
{//Open whole pages to the program at va
  I64 *t;
  while (pages-->0) {
    t=R3Table(p,va);
    t[va>>12&511]=mem(I64)|flags;
    va+=0x1000;
    mem+=0x1000;
  }
}

I64 R3Mem(CR3Proc *p,I64 size)
{//More memory for the program: its address there. It gets it all back at its end.
  I64 pages=(size+0xFFF)>>12,res=R3_HEAP+p->heap,i,n,first=-1,*t;
  U8 *b;
  Bool high=FALSE;
  if (!(0<size<=R3_HEAP_MAX-p->heap)) return R3_ENOMEM;
  //Parts of 16 MB: the allocator rounds up to a power of two, and half of a large block was lost
  if (sys_high_bp && sys_high_bp->alloced_u8s-sys_high_bp->used_u8s-pages<<12-0x2000000>=R3_MEM_KEEP) high=TRUE;
  if (!high && p->heap+pages<<12>R3_HEAP_LOW) return R3_ENOMEM;
  try {
    for (i=0;i<pages;i+=512)	//All tables first, then only the memory itself can be refused
      R3Table(p,res+i<<12);
    R3Table(p,res+(pages-1)<<12);
    first=p->blk_cnt;
    for (i=0;i<pages;i+=n) {
      n=MinI64(pages-i,0xFFF);	//R3Block takes one more
      b=R3Block(p,n,high);
      R3Map(p,res+i<<12,b,n,R3_PG_WRITE|r3_nx);
    }
    p->heap+=pages<<12;
  } catch {
    if (Fs->except_ch!='Break') Fs->catch_except=TRUE;	//That one ends the program: see R3Here
    if (first>=0) {//All or nothing. The tables stay for the next request
      for (i=0;i<pages;i++) {
	t=R3Table(p,res+i<<12);
	t[(res+i<<12)>>12&511]=0;
      }
      R3SetCr3(R3GetCr3);	//The processor forgets them too
      while (p->blk_cnt>first) R3BlockFree(p);
    }
    res=R3_ENOMEM;
  }
  return res;
}

I64 R3Write(CR3Proc *p,I64 fd,I64 buf,I64 len)
{//Linux write(2), into the program's output.
  if (fd!=1 && fd!=2) return R3_EBADF;
  if (len>R3_OUT || !R3UserOk(p,buf,len)) return R3_EFAULT;
  if (p->out_len+len>R3_OUT) len=R3_OUT-p->out_len;
  MemCpy(p->out+p->out_len,buf,len);
  p->out_len+=len;
  p->out[p->out_len]=0;
  return len;
}

U0 R3Tell(CR3Proc *p,U8 *st)
{//The system's own words in the program's output
  while (*st && p->out_len<R3_OUT)
    p->out[p->out_len++]=*st++;
  p->out[p->out_len]=0;
}

I64 R3Sys(I64 *f)
{//f: rax rdx rsi rdi r8 r9 r10 ... as pushed by R3_SYSCALL
  CR3Proc *p=Fs->r3_proc;
  I64 res=R3_ENOSYS,i;
  U8 log_txt[LOG_PROG_TEXT+8];
  p->calls++;
  switch (f[0]) {
    case 1:
      if (p->win && fp_r3_sys)
	res=(*fp_r3_sys)(p,f);
      else
	res=R3Write(p,f[3],f[2],f[1]);
      break;
    case 24:	//sched_yield
      Yield;
      res=0;
      break;
    case R3S_MISSING:	//It called a function that its library doesn't have
      R3Tell(p,"Not there for programs in ring 3 yet: ");
      if (0<=f[3]<p->tab_len)
	R3Tell(p,p->tab+f[3]);
      R3Tell(p,"\n");
      p->code=R3_NOT_THERE;
      R3Leave(p);
    case R3S_FS:
      if (R3UserOk(p,f[3],sizeof(CTask),TRUE)) {
	p->kstk_top(I64 *)[2]=f[3];
	res=0;
      } else
	res=R3_EFAULT;
      break;
    case R3S_MEM:
      res=R3Mem(p,f[3]);
      break;
    case R3S_LOG:
      i=ClampI64(f[2],0,LOG_PROG_TEXT);
      if (R3UserOk(p,f[3],i)) {
	MemCpy(log_txt,f[3],i);
	res=LogProgram(p,log_txt,i);
      } else
	res=R3_EFAULT;
      break;
    case 60:
    case 231:	//exit_group
      p->code=f[3];
      if (R3_NOT_THERE<=p->code<=R3_FAULTED) p->code&=0xFF;	//Those mean something else, see R3Wait
      R3Leave(p);
    default:
      if (p->win && fp_r3_sys)
	res=(*fp_r3_sys)(p,f);
      else if (f[0]==R3S_TIME)
	res=cnts.jiffies;
      else if (f[0]==R3S_SLEEP) {
	if (f[3]>0) Sleep(MinI64(f[3],1000));
	res=0;
      }
  }
  if (p->stop) {
    p->code=R3_STOPPED;
    R3Leave(p);
  }
  R3Arm(p);
  return res;
}

U0 R3Preempt()
{//A timer tick landed in ring 3: give the others a turn
  CR3Proc *p=Fs->r3_proc;
  p->ticks++;
  if (p->stop) {
    p->code=R3_STOPPED;
    R3Leave(p);
  }
  Yield;
  R3Arm(p);
}

asm {
//Entries from ring 3 can't trust FS or GS: the program can load either. Each one first sets
//them back from the slots above the program's kernel stack (see R3Arm), RBX pointing there.
//The same goes for the floating-point state: with its exceptions turned on or its registers
//full, an interrupt handler's own arithmetic would fault or go wrong. So it is swapped too.
R3_FIXBASES::	//RBX=top of the program's kernel stack. Uses RAX RCX RDX.
	CLD			//An interrupt or fault leaves the program's direction, and the kernel's copies would run backwards
	MOV	ECX,0xC0000100		//FS base: keep the program's, set the task's
	DU8	0x0F,0x32;		//RDMSR
	SHL	RDX,32
	MOV	EAX,EAX
	OR	RAX,RDX
	MOV	U64 16[RBX],RAX
	MOV	RAX,U64 [RBX]
	MOV	RDX,RAX
	SHR	RDX,32
	DU8	0x0F,0x30;		//WRMSR
	MOV	ECX,0xC0000101		//GS base: the processor
	MOV	RAX,U64 8[RBX]
	MOV	RDX,RAX
	SHR	RDX,32
	DU8	0x0F,0x30;
	MOV	ECX,0xC0000102		//The base SWAPGS brings in on the next syscall
	MOV	RAX,U64 24[RBX]
	MOV	RDX,RAX
	SHR	RDX,32
	DU8	0x0F,0x30;
	MOV	RAX,U64 32[RBX]		//Floating point: keep the program's, set a clean one
	FXSAVE	U64 [RAX]
	MOV	RAX,U64 40[RBX]
	FXRSTOR	U64 [RAX]
	RET
R3_USERFS::	//RBX=top of the program's kernel stack: its own FS base and floating point back,
//just before leaving. Uses RAX RCX RDX.
	MOV	RAX,U64 32[RBX]
	FXRSTOR	U64 [RAX]
	MOV	ECX,0xC0000100
	MOV	RAX,U64 16[RBX]
	MOV	RDX,RAX
	SHR	RDX,32
	DU8	0x0F,0x30;
	RET

R3_SYSCALL::	//syscall lands here: ring 0, interrupts off, still on the program's stack
	DU8	0x0F,0x01,0xF8;			//SWAPGS: GS = this processor's CR3Cpu
	DU8	0x65,0x48,0x89,0x24,0x25,0,0,0,0;	//MOV GS:[0],RSP	(ursp)
	DU8	0x65,0x48,0x8B,0x24,0x25,8,0,0,0;	//MOV RSP,GS:[8]	(ktop)
	DU8	0x65,0xFF,0x34,0x25,0,0,0,0;		//PUSH GS:[0]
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
	LEA	RBX,128[RSP]
	CALL	R3_FIXBASES
	MOV	RAX,RSP
	STI
	PUSH	RAX
	CALL	&R3Sys
	CLI
	MOV	U64 [RSP],RAX
	LEA	RBX,128[RSP]
	CALL	R3_USERFS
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

R3_TIMER::	//Timer tick. From ring 0: straight to the kernel's handler.
	TEST	U8 8[RSP],3
	JNZ	@@05
	PUSH	U64 [R3_ORIG+I_TIMER*8]
	RET
@@05:
	PUSH	RAX
	PUSH	RCX
	PUSH	RDX
	PUSH	RBX
	LEA	RBX,72[RSP]
	CALL	R3_FIXBASES
	POP	RBX
	POP	RDX
	POP	RCX
	POP	RAX
	PUSH	RAX			//Run the kernel's handler on a ring 0 frame that resumes
	MOV	RAX,RSP			//at R3_TIMER_BACK, then give up the turn. (Its own return
	PUSH	U32 CGDT.ds		//goes through the task switcher, in ring 0: never let it
	PUSH	RAX			//return to ring 3 code.)
	PUSHFD
	PUSH	U32 CGDT.cs64
	LEA	RAX,[R3_TIMER_BACK]
	PUSH	RAX
	PUSH	U64 [R3_ORIG+I_TIMER*8]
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
	PUSH	RAX
	PUSH	RCX
	PUSH	RDX
	PUSH	RBX
	LEA	RBX,72[RSP]
	CALL	R3_USERFS
	POP	RBX
	POP	RDX
	POP	RCX
	POP	RAX
	IRET

R3_ENTRY::	//Every other vector, from ring 3, via its stub: [vector][error code?][frame]
	PUSH	RAX
	PUSH	RCX
	PUSH	RDX
	PUSH	RBX
	MOV	RAX,U64 32[RSP]
	LEA	RBX,80[RSP]		//Top of the kernel stack, if no error code
	CMP	RAX,32
	JAE	@@05
	MOV	RDX,0x60227D00		//Exceptions with an error code: 8 10-14 17 21 29 30
	MOV	RCX,RAX
	SHR	RDX,CL
	TEST	RDX,1
	JZ	@@05
	ADD	RBX,8
@@05:	CALL	R3_FIXBASES
	MOV	RAX,U64 32[RSP]
	CMP	RAX,32
	JB	I8 R3_EXC
	SHL	RAX,3			//An interrupt: its own handler, on a ring 0 frame
	LEA	RCX,[R3_ORIG]
	ADD	RAX,RCX
	MOV	RAX,U64 [RAX]
	MOV	U64 32[RSP],RAX
	POP	RBX
	POP	RDX
	POP	RCX
	POP	RAX
	PUSH	RAX
	MOV	RAX,RSP
	PUSH	U32 CGDT.ds
	PUSH	RAX
	PUSHFD
	PUSH	U32 CGDT.cs64
	LEA	RAX,[R3_IRQ_BACK]
	PUSH	RAX
	MOV	RAX,U64 48[RSP]
	PUSH	RAX
	RET
R3_IRQ_BACK::
	POP	RAX
	ADD	RSP,8
	PUSH	RAX
	PUSH	RCX
	PUSH	RDX
	PUSH	RBX
	LEA	RBX,72[RSP]
	CALL	R3_USERFS
	POP	RBX
	POP	RDX
	POP	RCX
	POP	RAX
	IRET

R3_EXC::	//A processor exception in ring 3 (RAX=vector, RBX=stack top): end the program
	CMP	RAX,13		//CLI and STI do nothing there: its tasks take turns by themselves
	JNE	@@15
	MOV	RDX,U64 -40[RBX]
	MOV	RAX,RDX		//It may have jumped where no address can be: reading there is a fault in the kernel
	SAR	RAX,47		//0 or -1 is an address. Compiled programs lie in the top half: -1
	INC	RAX
	CMP	RAX,1
	JA	@@15
	MOV	AL,U8 [RDX]
	CMP	AL,0xFA
	JE	@@10
	CMP	AL,0xFB
	JNE	@@15
@@10:	INC	U64 -40[RBX]
	CALL	R3_USERFS
	POP	RBX
	POP	RDX
	POP	RCX
	POP	RAX
	ADD	RSP,16
	IRET
@@15:	MOV	RAX,U64 32[RSP]
	XOR	RCX,RCX
	MOV	RCX,FS:CTask.addr[RCX]
	MOV	RCX,U64 CTask.r3_proc[RCX]
	MOV	U64 CR3Proc.fvec[RCX],RAX
	SUB	RBX,40
	MOV	RDX,U64 [RBX]
	MOV	U64 CR3Proc.frip[RCX],RDX
	MOV	RBX,RCX
	DU8	0x0F,0x20,0xD0;		//MOV RAX,CR2
	MOV	U64 CR3Proc.cr2[RBX],RAX
	MOV	U64 CR3Proc.code[RBX],-1
	MOV	RSP,U64 CR3Proc.ret_rsp[RBX]
	JMP	I32 _R3_BACK
}

U0 R3CpuInit()
{//This processor: syscall on, where it lands, which segments, which flags it clears
  if (r3_nx)
    SetMSR(IA32_EFER,R3RdMsr(IA32_EFER)|1|1<<11);	//SCE, NXE
  else
    SetMSR(IA32_EFER,R3RdMsr(IA32_EFER)|1);		//SCE
  //STAR. 0x6B and not 0x68: AMD's sysret takes the lowest two bits of SS from here, Intel's sets them itself.
  //Without them the next interrupt's IRET back to the program faulted in the kernel, with the program's FS
  SetMSR(0xC0000081,0x006B<<48|0x0040<<32);
  SetMSR(0xC0000082,R3_SYSCALL);			//LSTAR
  SetMSR(0xC0000084,0x44700);	//FMASK: IF TF DF NT AC. With NT set, the next IRET of the task switcher would be a fault
  //CSTAR (0xC0000083) isn't set: only 32-bit code gets there, and the segment table has none for ring 3
  SetMSR(0xC0000102,&r3_cpus[Gs->num]);		//KERNEL_GS_BASE, for SWAPGS on syscall
}

U0 R3StubsInit()
{//A stub in front of every vector but the NMI and the timer. From ring 0 it jumps straight to
//the vector's own handler; from ring 3 it pushes the vector number and goes to R3_ENTRY.
//IntEntrySet keeps the stubs in place for handlers set later.
//  test byte [rsp+8 or 16],3 / jnz +6 / jmp [orig] / push vector / jmp [R3_ENTRY] / orig / entry
  I64 v,e,errs=0x60227D00;	//Exceptions with an error code: 8 10-14 17 21 29 30
  U8 *b,*stubs=MAlloc(256*R3_STUB,adam_task);
  for (v=0;v<256;v++) {
    b=stubs+v*R3_STUB;
    e=v<32 && Bt(&errs,v);
    b[0]=0xF6; b[1]=0x44; b[2]=0x24; b[3]=8+8*e; b[4]=3;
    b[5]=0x75; b[6]=6;
    b[7]=0xFF; b[8]=0x25; *(b+9)(U32 *)=R3_STUB_ORIG-13;
    b[13]=0x68; *(b+14)(U32 *)=v;
    b[18]=0xFF; b[19]=0x25; *(b+20)(U32 *)=R3_STUB_ORIG+8-24;
    r3_orig[v]=IntEntryGet(v);
    *(b+R3_STUB_ORIG)(U64 *)=r3_orig[v];
    *(b+R3_STUB_ORIG+8)(U64 *)=R3_ENTRY;
  }
  r3_timer_entry=R3_TIMER;
  r3_stubs=stubs;		//From here on IntEntrySet goes through them
  for (v=0;v<256;v++)
    if (v!=I_NMI)
      IntEntrySet(v,r3_orig[v]);
}

U0 R3Init()
{//Once, from KMain, before the other processors start: the two segment halves and the stubs.
//Not in safe mode: there interrupts go straight to their handlers and R3Spawn returns NULL.
  I64 *kcr3=R3GetCr3&~0xFFF;
  r3_tbuf=CAlloc(R3_TCPUS*1024*sizeof(CTask *),adam_task);
  MemMapSay;	//Here because the start log is open by now
  if (sys_boot_blk==3)
    return;
  if (kcr3[1] || kcr3[511]) {
    "Ring 3: no programs on this computer. Memory ends at %X and the kernel maps up to %X,\n",mem_physical_space,mem_mapped_space;
    "but programs need the addresses from 8000000000 (512 GB) on. Memory may end at 492 GB at most\n";
    return;
  }
  r3_cpus=CAlloc(MP_PROCESSORS_NUM*sizeof(CR3Cpu),adam_task);
  *((&sys_gdt)(U8 *)+0x48)(U64 *)=0x00CF92000000FFFF;	//Ring 0 data
  *((&sys_gdt)(U8 *)+0x78)(U64 *)=0x0020FA0000000000;	//Ring 3 code, 64-bit
  if (R3NxOk) r3_nx=1<<63;
  r3_kcr3=kcr3;
  R3StubsInit;
}

U0 R3ProcFree(CR3Proc *p)
{
  Free(p->kstk);
  while (p->blk_cnt>0) R3BlockFree(p);
  Free(p->tab);
  Free(p->tab_old);
  HashTableDel(p->syms);
  Free(p);
}

U0 R3TaskMain(CR3Proc *p)
{
  Fs->r3_proc=p;
  p->task=Fs;
  R3CpuInit;
  R3Arm(p);
  R3Go(p);
  PUSHFD
  CLI	//A timer tick here could end this task (Kill) with nobody left who knows of p
  R3Disarm;
  Fs->r3_proc=NULL;
  if (p->detached)	//Nobody waits for it: free it here
    R3ProcFree(p);
  else
    p->done=TRUE;
  POPFD
}

I64 R3Here(CR3Proc *p)
{//Run a loaded program in this task, for one with a window. Its result; p is still there. Ctrl-Alt-C
//ends it: that is an exception in this task, whatever it was doing.
  p->task=Fs;
  p->detached=TRUE;	//If this task is ended, TaskDel frees p
  Fs->r3_proc=p;
  R3CpuInit;
  try {
    R3Arm(p);
    R3Go(p);
  } catch {
    p->code=R3_STOPPED;
    Fs->catch_except=TRUE;
  }
  PUSHFD
  CLI
  R3Disarm;
  Fs->r3_proc=NULL;
  POPFD
  return p->code;
}

U0 R3TaskEnded(CTask *task)
{//From TaskEnd, interrupts off: a task was ended from outside. If it ran a ring 3 program, this
//processor may still have the program's page tables loaded and be on its kernel stack, so they
//are freed later: by TaskDel, or by R3Wait after the same delay.
  CR3Proc *p=task->r3_proc;
  if (!p && task->rip==&R3TaskMain)	//Ended before it ever ran: still on its stack
    p=task->r3_proc=task->rsp(I64 *)[1];
  if (p) {
    R3Disarm;
    if (!p->detached) {
      task->r3_proc=NULL;
      p->code=R3_KILLED;
      p->free_jiffy=cnts.jiffies+DYING_JIFFIES;
      p->done=TRUE;
    }
  }
}

CR3Proc *R3ProcNew(I64 stk_pages)
{//A program's address space with nothing but a stack, and what the kernel keeps for it. If there is no
//room, all of it is freed and the exception goes on to the caller
  CR3Proc *p=CAlloc(sizeof(CR3Proc),adam_task);
  U8 *pg;
  try {
    p->cr3=R3Block(p,1);
    MemCpy(p->cr3,r3_kcr3,0x1000);
    R3Map(p,R3_BASE+R3_SIZE-stk_pages<<12,R3Block(p,stk_pages),stk_pages,R3_PG_WRITE|r3_nx);
    pg=R3Block(p,1);			//Not open to the program
    MemCpy(pg+0x800,SYS_FIXED_AREA+offset(CSysFixedArea.init_fpu_mmx),sizeof(CFPU));
    p->kstk=MAlloc(R3_KSTK,adam_task);
    p->kstk_top=(p->kstk+R3_KSTK-64)&~15;	//Room above it for R3Arm's slots
    p->kstk_top(I64 *)[2]=0;		//The program's FS base
    p->kstk_top(I64 *)[4]=pg;		//Its floating-point state
    p->kstk_top(I64 *)[5]=pg+0x800;	//A clean one
    p->ustk=R3_BASE+R3_SIZE;
    p->fvec=-1;
  } catch {
    if (p) {
      R3ProcFree(p);
      p=NULL;
    }
  }
  return p;
}

CR3Proc *R3Start(CR3Proc *p,U8 *name,I64 cpu,Bool detach)
{//NULL if there is no room for the task
  p->detached=detach;
  try
    Spawn(&R3TaskMain,p,name,cpu);
  catch
    if (Fs->except_ch=='OutMem') {//Any other could come when the task is there already
      if (p) R3ProcFree(p);
      p=NULL;
      Fs->catch_except=TRUE;
    }
  if (p && !detach)
    while (!p->task && !p->done)
      Yield;
  return p;
}

CR3Proc *R3Spawn(U8 *code,I64 len,U8 *name="Ring3",I64 cpu=-1,Bool detach=FALSE)
{//Start len bytes of machine code in ring 3, in a new task. NULL if it can't. R3Wait for its
//end, unless detached: then it may be gone already, so only compare the result with NULL.
  CR3Proc *p=NULL;
  U8 *pg;
  if (len<1 || len>0x1000 || !r3_stubs) return NULL;
  try {
    p=R3ProcNew(R3_STK_PAGES);
    pg=R3Block(p,1);
    MemCpy(pg,code,len);
    R3Map(p,R3_BASE,pg,1,R3_PG_USER);	//Read-only
    p->entry=R3_BASE;
  } catch {
    if (p) R3ProcFree(p);	//Nobody else knows of it
    p=NULL;
    if (Fs->except_ch!='Break') Fs->catch_except=TRUE;
  }
  if (!p) return NULL;
  return R3Start(p,name,cpu,detach);
}

I64 R3Patch(CR3Proc *p,U8 *img,I64 len,U8 *src,U8 *end,I64 base,Bool more)
{//The table behind a compiled program: addresses to correct, and where its statements start. The
//file can hold anything, so nothing outside it or the program's own memory is touched. It goes to
//base. more: it comes to a running program and returns to it. Where it starts, or 0
  I64 i,j,type,off,missing=0,at=CeilU64(len,0x1000),tab0=p->tab_len;
  U8 *st,*tab=src,*b,*b0,*b1,*m,*m1;
  CHashExport *ex;
  b=CAlloc(tab0+end-src+1,adam_task);	//For the names of what is missing
  if (p->tab) MemCpy(b,p->tab,tab0);
  MemCpy(b+tab0,src,end-src);
  PUSHFD
  CLI	//At no moment may p->tab be one that was freed
  p->tab_old=p->tab;	//R3LoadMore frees it, or R3LoadUndo takes it back
  p->tab=b;
  p->tab_len=tab0+end-src;
  POPFD
  m=b0=R3Block(p,R3_START_PAGES);	//Half for its statements, half for missing functions
  m1=b=b0+R3_START_PAGES<<11;
  b1=b0+R3_START_PAGES<<12;
  while (TRUE) {
    if (src>=end) return 0;
    if (!(type=*src++)) break;
    if (src+5>end) return 0;
    i=*src(U32 *)++;
    st=src;
    while (src<end && *src) src++;
    if (src++>=end) return 0;
    if (IET_REL_I0<=type<=IET_IMM_I64) {
      if (*st && p->syms && (ex=HashFind(st,p->syms,HTT_EXPORT_SYS_SYM)))
	missing=ex->val;	//An earlier module has it
      else if (*st) {//mov edi,where its name is  mov eax,R3S_MISSING  syscall
	if (b>b1-24) return 0;
	missing=b-b0+base+at;
	*b++=0xBF;
	*b(U32 *)++=tab0+st-tab;
	*b++=0xB8;
	*b(U32 *)++=R3S_MISSING;
	*b(U16 *)++=0x050F;
      } else if (!missing)
	return 0;
      if (type==IET_REL_I32) {
	if (i+4>len) return 0;
	*(img+i)(U32 *)=missing-(base+i)-4;
      } else if (type==IET_IMM_U32) {
	if (i+4>len) return 0;
	*(img+i)(U32 *)=missing;
      } else if (type==IET_IMM_I64) {
	if (i+8>len) return 0;
	*(img+i)(I64 *)=missing;
      } else
	return 0;
    } else if (type==IET_ABS_ADDR64) {
      if (src+i*4>end) return 0;
      for (j=0;j<i;j++) {
	off=*src(U32 *)++;
	if (off+8>len) return 0;
	*(img+off)(I64 *)+=base;
      }
    } else if (type==IET_ABS_ADDR) {
      if (src+i*4>end) return 0;
      for (j=0;j<i;j++) {
	off=*src(U32 *)++;
	if (off+4>len) return 0;
	*(img+off)(U32 *)+=base;
      }
    } else if (type==IET_MAIN) {//mov rax,address  call rax
      if (i>=len || m>m1-24) return 0;
      *m(U16 *)++=0xB848;
      *m(I64 *)++=base+i;
      *m(U16 *)++=0xD0FF;
    } else if (!(IET_REL32_EXPORT<=type<=IET_IMM64_EXPORT))
      return 0;
    else if (p->syms && *st && type==IET_REL32_EXPORT) {
      if (i>=len) return 0;	//Only what lies in it
      ex=CAlloc(sizeof(CHashExport),adam_task);
      ex->str=StrNew(st,adam_task);
      ex->type=HTT_EXPORT_SYS_SYM;
      ex->val=base+i;
      HashAdd(ex,p->syms);
    }
  }
  if (more)
    *m=0xC3;			//ret
  else {
    *m(U16 *)++=0xFF31;		//xor edi,edi  mov eax,60  syscall: exit(0)
    *m++=0xB8;
    *m(U32 *)++=60;
    *m(U16 *)++=0x050F;
  }
  R3Map(p,base+at,b0,R3_START_PAGES,R3_PG_USER);
  p->img_next=base+at+R3_START_PAGES<<12;
  return base+at;
}

CR3Proc *R3Load(U8 *filename,Bool more=FALSE)
{//A program that R3Make compiled, ready to run. NULL if it can't. more: R3LoadMore can add to it
  CR3Proc *p=NULL;
  CBinFile *bfh;
  CTask *task;
  U8 *img;
  I64 size,len;
  Bool ok=FALSE;
  if (!r3_stubs || !(bfh=FileRead(filename,&size))) return NULL;
  try {
    if (size>sizeof(CBinFile) && bfh->bin_signature==BIN_SIGNATURE_VAL && bfh->org==INVALID_PTR) {
      len=bfh->patch_table_offset-sizeof(CBinFile);
      if (0<len<=size-sizeof(CBinFile) && len<=R3_IMG_MAX/2) {
	p=R3ProcNew(R3_CSTK_PAGES);
	img=R3Block(p,(len+0xFFF)>>12);
	MemCpy(img,bfh(U8 *)+sizeof(CBinFile),len);
	if (more) p->syms=HashTableNew(4096,adam_task);
	if (p->entry=R3Patch(p,img,len,bfh(U8 *)+bfh->patch_table_offset,bfh(U8 *)+size,R3_IMG,FALSE)) {
	  ok=TRUE;
	  //Its variables lie between its functions, so it may write here as well
	  R3Map(p,R3_IMG,img,(len+0xFFF)>>12,R3_PG_WRITE);
	  task=R3Block(p,(sizeof(CTask)+0xFFF)>>12);
	  R3Map(p,R3_TASK,task,(sizeof(CTask)+0xFFF)>>12,R3_PG_WRITE|r3_nx);
	  R3Map(p,R3_DC,R3Block(p,1),1,R3_PG_WRITE|r3_nx);
	  task->addr=R3_TASK;
	  task->task_signature=TASK_SIGNATURE_VAL;
	  task->next_except=task->last_except=R3_TASK+offset(CTask.next_except);
	  p->kstk_top(I64 *)[2]=R3_TASK;
	}
      }
    }
  } catch {
    Fs->catch_except=TRUE;
    ok=FALSE;
  }
  Free(bfh);
  if (!ok) {
    if (p) R3ProcFree(p);
    return NULL;
  }
  return p;
}

U0 R3LoadUndo(CR3Proc *p,I64 base,I64 blks,I64 tab_len)
{//A module that couldn't be taken in: its names and its memory go. It wasn't open to the program yet
  I64 i;
  U8 *m;
  CHashExport *ex;
  CHash **prev;
  for (i=0;i<=p->syms->mask;i++) {
    prev=&p->syms->body[i];
    while (ex=*prev)
      if (ex->val>=base) {	//All those before lie below it
	*prev=ex->next;
	HashDel(ex);
      } else
	prev=&ex->next;
  }
  PUSHFD
  CLI
  m=NULL;
  if (p->tab_old) {//The larger one goes too
    m=p->tab;
    p->tab=p->tab_old;
    p->tab_old=NULL;
  }
  p->tab_len=tab_len;
  POPFD
  Free(m);
  while (p->blk_cnt>blks) R3BlockFree(p);
}

I64 R3LoadMore(CR3Proc *p,U8 *filename)
{//Another module for a program that runs, from its own task while the kernel answers it. Where it starts,
//0 if it doesn't fit, -1 if it is empty. It is mapped only when all of it is right. The caller does R3Arm afterwards
  CBinFile *bfh;
  U8 *img,*old;
  I64 size,len,base=p->img_next,res=0,i,n,blks=-1,tab_len=p->tab_len;
  if (!p->syms || !(bfh=FileRead(filename,&size))) return 0;
  try {
    if (size>sizeof(CBinFile) && bfh->bin_signature==BIN_SIGNATURE_VAL && bfh->org==INVALID_PTR) {
      len=bfh->patch_table_offset-sizeof(CBinFile);
      if (!len) res=-1;
      else if (0<len<=size-sizeof(CBinFile) && base+len+(R3_START_PAGES+1)<<12-R3_IMG<=R3_IMG_MAX) {
	n=(len+0xFFF)>>12+R3_START_PAGES;
	for (i=0;i<n;i+=512)	//All tables first, they stay: then R3Map has nothing to ask for
	  R3Table(p,base+i<<12);
	R3Table(p,base+(n-1)<<12);
	blks=p->blk_cnt;
	img=R3Block(p,(len+0xFFF)>>12);
	MemCpy(img,bfh(U8 *)+sizeof(CBinFile),len);
	if (res=R3Patch(p,img,len,bfh(U8 *)+bfh->patch_table_offset,bfh(U8 *)+size,base,TRUE))
	  R3Map(p,base,img,(len+0xFFF)>>12,R3_PG_WRITE);
      }
    }
    if (!res && blks>=0) R3LoadUndo(p,base,blks,tab_len);
    old=p->tab_old;
    p->tab_old=NULL;
    Free(old);
  } catch {
    if (Fs->except_ch!='Break') Fs->catch_except=TRUE;
    else Free(bfh);	//It goes on to the program's end
    if (blks>=0) R3LoadUndo(p,base,blks,tab_len);
    res=0;
  }
  Free(bfh);
  return res;
}

CR3Proc *R3SpawnFile(U8 *filename,U8 *name=NULL,I64 cpu=-1,Bool detach=FALSE)
{//Start a program that R3Make compiled, in ring 3, without a window. The rest is as in R3Spawn.
  CR3Proc *p=R3Load(filename);
  if (!p) return NULL;
  if (!name) name="Ring3";
  return R3Start(p,name,cpu,detach);
}

U0 R3Stop(CR3Proc *p)
{//Ends it at its next system call or timer tick
  p->stop=TRUE;
}

I64 R3Wait(CR3Proc *p,I64 ms=0,Bool show=TRUE)
{//Wait for the end (ms=0: for ever), show its output, free it. Its exit code, or R3_FAULTED,
//R3_STOPPED, R3_KILLED; R3_RUNNING if still running after ms (then it is left running).
  F64 t0=tS;
  I64 res,i,ch;
  if (!p) return R3_FAULTED;
  while (!p->done) {
    if (ms && (tS-t0)*1000>ms) return R3_RUNNING;
    Sleep(1);
  }
  while (cnts.jiffies<p->free_jiffy)
    Sleep(1);
  if (show)
    for (i=0;i<p->out_len;i++) {
      ch=p->out[i];
      if (ch=='$$' && !IsRaw) "$$$$";	//Its text, not commands for the document
      else if (ch=='\n' || ch=='\t' || ch>=CH_SPACE && ch!=127) "%c",ch;
      else "%c",'.';
    }
  if (show && p->fvec>=0)
    "Ring 3: program stopped by fault %d at %X (address %X)\n",p->fvec,p->frip,p->cr2;
  res=p->code;
  R3ProcFree(p);
  return res;
}

I64 R3Run(U8 *code,I64 len)
{//Run it and wait for the end
  return R3Wait(R3Spawn(code,len));
}

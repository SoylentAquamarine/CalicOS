//Ring3Test.HC - ring 3, step 1 (docs/PROTECTION.md): can ring 3 still use kernel memory?
//Based on TempleOS's Ring3 demo (Programs/Examples/Lectures/Ring3.HC). It goes into ring 3 on the
//kernel's own code and counts in kernel memory, then comes back through a fault. Both the general
//protection fault (13) and the page fault (14) are caught here, so nothing reaches the debugger.
//  Kernel memory open to ring 3 (TempleOS):  the count goes up by 2 (once in ring 3, once back).
//  Closed (CalicOS since step 1):           by 1. Ring 3 can't even run the kernel's code: the
//                                           first instruction is a page fault, and we come back.
//Run: ExeFile("...Ring3Test.HC"); then Ring3Test; prints "ring 3 test: +N (open|closed)".
U8 *r3t_old_stk,*r3t_new_rip;

asm {
R3T_TO_RING0::	//Fault handler while the test runs: back to ring 0 where we left
	INC	U64 [SYS_PROGRESS1]
	PUSH	U32 CGDT.ds
	MOV	RAX,U64 [&r3t_old_stk]
	PUSH	RAX
	PUSH	U32 0
	PUSH	U32 CGDT.cs64
	MOV	RAX,U64 [&r3t_new_rip]
	PUSH	RAX
	IRET
}

I64 Ring3Test()
{
  U8 *old_gp,*old_pf;
  I64 before=progress1,n;
  CLI
  old_gp=IntEntrySet(0x0D,R3T_TO_RING0,IDTET_TRAP,0);
  old_pf=IntEntrySet(0x0E,R3T_TO_RING0,IDTET_TRAP,0);
  TSSBusy(Gs->tss->tr_ring3,OFF);
  SetRAX(Gs->tss->tr_ring3+3);
  LTR	AX
  asm {
    MOV	U64 [&r3t_old_stk],RSP
    LEA	RAX,[R3T_BACK]
    MOV	U64 [&r3t_new_rip],RAX
    MOV	AX,CGDT.ds_ring3+3
    MOV	DS,AX
    MOV	ES,AX
    PUSH	U32 CGDT.ds_ring3+3
    PUSH	U64 [&r3t_old_stk]
    PUSH	U32 0
    PUSH	U32 CGDT.cs64_ring3+3
    LEA	RAX,[R3T_START]
    PUSH	RAX
    IRET
R3T_START:
    INC	U64 [SYS_PROGRESS1]	//Ring 3 writing kernel memory
    CLI				//Not allowed in ring 3: fault 13
R3T_BACK:
    MOV	AX,CGDT.ds
    MOV	DS,AX
    MOV	ES,AX
  }
  TSSBusy(Gs->tss->tr,OFF);
  SetRAX(Gs->tss->tr);
  LTR	AX
  IntEntrySet(0x0E,old_pf,IDTET_IRQ,0);
  IntEntrySet(0x0D,old_gp,IDTET_IRQ,0);
  STI
  n=progress1-before;
  if (n==1)
    "ring 3 test: +%d (closed)\n",n;
  else
    "ring 3 test: +%d (open)\n",n;
  return n;
}

//R3Test.HC - test programs for ring 3 (Kernel/Ring3.HC), written by hand in machine code.
//Adam("#include \"::/System/Ring3/R3Test\""); then R3TestEvery;
//Each line: what it does, and what R3Run should give back.

//hello: write(1,"hello from ring 3\n",18); exit(42)                      -> prints, 42
U8 r3t_hello[54]={0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//read kernel memory: mov rax,[0x100000]                                  -> fault 14
U8 r3t_kread[8]={0x48,0x8B,0x04,0x25,0x00,0x00,0x10,0x00};
//cli; sti; cli do nothing: pushfq; pop rdi; exit(the interrupt flag)      -> 1, still on
U8 r3t_cli[18]={0xFA,0xFB,0xFA, 0x9C,0x5F, 0xC1,0xEF,9, 0x83,0xE7,1, 0xB8,60,0,0,0, 0x0F,0x05};
//hlt (ring 0 only)                                                       -> fault 13
U8 r3t_hlt[1]={0xF4};
//ud2                                                                     -> fault 6
U8 r3t_ud2[2]={0x0F,0x0B};
//xor ecx,ecx; div ecx                                                    -> fault 0
U8 r3t_div0[4]={0x31,0xC9,0xF7,0xF1};
//write(1,0x100000,5) (kernel address); exit(result) (mov rdi,rax)       -> -14
U8 r3t_badptr[32]={0xBF,1,0,0,0, 0xBE,0x00,0x00,0x10,0x00, 0xBA,5,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0x48,0x89,0xC7, 0xB8,60,0,0,0, 0x0F,0x05};
//mov rax,0x8000000000; mov byte [rax],1 (its own code is read-only)      -> fault 14
U8 r3t_codewr[13]={0x48,0xB8,0,0,0,0,0x80,0,0,0, 0xC6,0x00,0x01};
//syscall 999; exit(result)                                               -> -38
U8 r3t_nosys[17]={0xB8,0xE7,0x03,0,0, 0x0F,0x05, 0x48,0x89,0xC7, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3T(U8 *name,U8 *code,I64 len,I64 want)
{
  I64 r=R3Run(code,len);
  if (r==want)
    "R3T %-8s ok   (%d)\n",name,r;
  else
    "R3T %-8s FAIL (got %d, want %d)\n",name,r,want;
}

U0 R3TestAll()
{
  R3T("hello",r3t_hello,sizeof(r3t_hello),42);
  R3T("kread",r3t_kread,sizeof(r3t_kread),-1);
  R3T("cli",r3t_cli,sizeof(r3t_cli),1);
  R3T("hlt",r3t_hlt,sizeof(r3t_hlt),-1);
  R3T("ud2",r3t_ud2,sizeof(r3t_ud2),-1);
  R3T("div0",r3t_div0,sizeof(r3t_div0),-1);
  R3T("badptr",r3t_badptr,sizeof(r3t_badptr),-14);
  R3T("codewr",r3t_codewr,sizeof(r3t_codewr),-1);
  R3T("nosys",r3t_nosys,sizeof(r3t_nosys),-38);
  "R3T done\n";
}

//spin: a jump to itself (loops for ever, never makes a system call)
U8 r3t_spin[2]={0xEB,0xFE};

U0 R3TestSpin()
{//Without preemption the Sleep below never returns on this processor
  CR3Proc *p=R3Spawn(r3t_spin,sizeof(r3t_spin),"Spin",Gs->num);
  I64 t,r;
  Sleep(300);
  t=p->ticks;
  R3Stop(p);
  r=R3Wait(p,2000);
  if (r==-2 && t>0)
    "R3T spin     ok   (stopped, %d ticks taken from it)\n",t;
  else
    "R3T spin     FAIL (got %d, %d ticks)\n",r,t;
}

U0 R3TestThree()
{//Three programs at once on this processor
  CR3Proc *a=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello1",Gs->num),
	*b=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello2",Gs->num),
	*c=R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello3",Gs->num);
  I64 r=R3Wait(a,2000)+R3Wait(b,2000)+R3Wait(c,2000);
  if (r==126)
    "R3T three    ok\n";
  else
    "R3T three    FAIL (sum %d)\n",r;
}

U0 R3TestMore()
{
  R3TestSpin;
  R3TestThree;
  "R3T more done\n";
}

//Hostile: load FS and GS with the ring 3 data segment (their bases become 0), count down 2^28
//(timer ticks land meanwhile), then hello                                -> prints, 42
U8 r3t_fsbad[70]={0xB8,0x73,0,0,0, 0x8E,0xE0, 0x8E,0xE8, 0xB9,0,0,0,0x10, 0xE2,0xFE,
	0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//FS and GS broken, then ud2                                              -> fault 6
U8 r3t_fsud2[11]={0xB8,0x73,0,0,0, 0x8E,0xE0, 0x8E,0xE8, 0x0F,0x0B};
//Trap flag on (single step)                                              -> fault 1
U8 r3t_tf[12]={0x9C, 0x48,0x81,0x0C,0x24,0x00,0x01,0x00,0x00, 0x9D, 0x90,0x90};
//int3 (its gate is ring 0 only)                                          -> fault 13
U8 r3t_int3[1]={0xCC};

U0 R3TestHostile()
{
  R3T("fsbad",r3t_fsbad,sizeof(r3t_fsbad),42);
  R3T("fsud2",r3t_fsud2,sizeof(r3t_fsud2),-1);
  R3T("tf",r3t_tf,sizeof(r3t_tf),-1);
  R3T("int3",r3t_int3,sizeof(r3t_int3),-1);
  "R3T hostile done\n";
}

//Run code on its stack: sub rsp,16; mov byte [rsp],0xC3 (ret); call rsp; exit(7)
//No-execute stack -> fault 14. (Without it the ret runs and the result is 7.)
U8 r3t_stkexec[22]={0x48,0x83,0xEC,0x10, 0xC6,0x04,0x24,0xC3, 0xFF,0xD4,
	0xBF,7,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3TestNx()
{
  "r3_nx %d\n",r3_nx!=0;
  R3T("stkexec",r3t_stkexec,sizeof(r3t_stkexec),-1);
}

//write(1,buffer,length); exit(result), the buffer and length filled in: a gap in the program's
//memory, the end of the stack and past it, an address that wraps around   -> -14 each
U8 r3t_wr[37]={0xBF,1,0,0,0, 0x48,0xBE,0,0,0,0,0,0,0,0, 0xBA,0,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0x48,0x89,0xC7, 0xB8,60,0,0,0, 0x0F,0x05};
//Floating point (x87; the kernel doesn't turn SSE on): every exception on, the registers filled
//and one more, so an error is waiting; count down through timer ticks, then hello -> prints, 42
U8 r3t_fpbad[84]={0x6A,0, 0xD9,0x2C,0x24, 0xD9,0xEE, 0xD9,0xEE, 0xD9,0xEE, 0xD9,0xEE,
	0xD9,0xEE, 0xD9,0xEE, 0xD9,0xEE, 0xD9,0xEE, 0xD9,0xE8, 0xB9,0,0,0,0x10, 0xE2,0xFE,
	0x48,0x8D,0x35,0x1D,0,0,0, 0xBF,1,0,0,0, 0xBA,18,0,0,0, 0xB8,1,0,0,0, 0x0F,0x05,
	0xBF,42,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05,
	'h','e','l','l','o',' ','f','r','o','m',' ','r','i','n','g',' ','3','\n'};
//Pi survives a system call: exit(pi as a whole number)                    -> 3
U8 r3t_fpkeep[24]={0xD9,0xEB, 0xB8,0xE7,0x03,0,0, 0x0F,0x05, 0x6A,0, 0xDF,0x3C,0x24,
	0x8B,0x3C,0x24, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3TWr(U8 *name,I64 buf,I64 len)
{
  *(r3t_wr+7)(I64 *)=buf;
  *(r3t_wr+16)(U32 *)=len;
  R3T(name,r3t_wr,sizeof(r3t_wr),-14);
}

U0 R3TestPtr()
{
  R3TWr("gap",R3_BASE+0x100000,5);
  R3TWr("edge",R3_BASE+0xFFE,5);
  R3TWr("past",R3_BASE+R3_SIZE-2,5);
  R3TWr("wrap",0x7FFFFFFFFFFFFFFF,4096);
  "R3T ptr done\n";
}

U0 R3TestFp()
{
  R3T("fpbad",r3t_fpbad,sizeof(r3t_fpbad),42);
  R3T("fpkeep",r3t_fpkeep,sizeof(r3t_fpkeep),3);
  "R3T fp done\n";
}

U0 R3TestKill()
{//Endless programs ended from outside, some before they ever ran, on every processor; then new
//programs in the memory they leave
  CR3Proc *p[32];
  I64 i,j,ok=0,mem;
  for (j=0;j<4;j++) {
    if (j==1) mem=TaskMemAlloced(adam_task);
    for (i=0;i<32;i++)
      p[i]=R3Spawn(r3t_spin,sizeof(r3t_spin),"Spin",i%mp_cnt);
    Sleep(50);
    for (i=0;i<32;i++)
      Kill(p[i]->task,FALSE);
    for (i=0;i<32;i++)
      if (R3Wait(p[i],5000)==R3_KILLED) ok++;
    for (i=0;i<8;i++)
      if (R3Wait(R3Spawn(r3t_hello,sizeof(r3t_hello),"Hello",i%mp_cnt),5000,FALSE)==42) ok++;
  }
  if (ok==4*40)
    "R3T kill     ok   (Adam's memory %d KB, then %d KB)\n",
	  mem/1024,TaskMemAlloced(adam_task)/1024;
  else
    "R3T kill     FAIL (%d of %d)\n",ok,4*40;
}

U0 R3TestDetach()
{//Nobody waits: they free themselves, ended or finished
  I64 i,n=0;
  CTask *t,*t0;
  for (i=0;i<8;i++) {
    R3Spawn(r3t_hello,sizeof(r3t_hello),"R3Det",Gs->num,TRUE);
    R3Spawn(r3t_spin,sizeof(r3t_spin),"R3Det",Gs->num,TRUE);
  }
  Sleep(50);
  t0=t=Gs->seth_task;
  do {
    if (!StrCmp(t->task_name,"R3Det")) {
      n++;
      Kill(t,FALSE);
    }
    t=t->next_task;
  } while (t!=t0);
  Sleep(1000);
  if (n==8)
    "R3T detach   ok\n";
  else
    "R3T detach   FAIL (%d left running, want 8)\n",n;
}

//What the kernel may not take over from a program. Each of these is a way in:
//std; ud2: the direction of copies, backwards, and then a fault           -> fault 6
U8 r3t_std[3]={0xFD,0x0F,0x0B};
//mov rax,0x800000000000; jmp rax: where no address can be                 -> a fault
U8 r3t_nowhere[12]={0x48,0xB8,0,0,0,0,0,0x80,0,0, 0xFF,0xE0};
//pushfq; or dword [rsp],0x4000; popfq: the flag NT, then sched_yield, then exit(7). An IRET with it is a fault -> 7
U8 r3t_nt[28]={0x9C, 0x81,0x0C,0x24,0,0x40,0,0, 0x9D, 0xB8,24,0,0,0, 0x0F,0x05,
	0xBF,7,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05};

U0 R3TestFlags()
{
  CR3Proc *(*make)(I64 pages);
  U8 *(*block)(CR3Proc *p,I64 pages,Bool high);
  U0 (*map)(CR3Proc *p,I64 va,U8 *mem,I64 pages,I64 flags);
  CR3Proc *p;
  U8 *pg;
  I64 flags;
  make=HashFind("R3ProcNew",adam_task->hash_table,HTT_EXPORT_SYS_SYM)(CHashExport *)->val;
  block=HashFind("R3Block",adam_task->hash_table,HTT_EXPORT_SYS_SYM)(CHashExport *)->val;
  map=HashFind("R3Map",adam_task->hash_table,HTT_EXPORT_SYS_SYM)(CHashExport *)->val;
  p=(*make)(1);
  pg=(*block)(p,1,FALSE);
  MemCpy(pg,r3t_std,sizeof(r3t_std));
  (*map)(p,R3_BASE,pg,1,R3_PG_USER);
  p->entry=R3_BASE;
  R3Here(p);		//In this task: its flags are seen afterwards
  flags=GetRFlags;
  MemSet(pg,0,8);	//Puts it right again
  if (p->fvec==6 && !(flags&0x400)) "R3T std      ok\n";
  else "R3T std      FAIL (fault %d, flags %X)\n",p->fvec,flags;
  p->done=TRUE;
  R3Wait(p,1000,FALSE);
  R3T("nowhere",r3t_nowhere,sizeof(r3t_nowhere),-1);
  R3T("nt",r3t_nt,sizeof(r3t_nt),7);
  "R3T flags done\n";
}

U0 R3TestEvery()
{
  R3TestAll;
  R3TestMore;
  R3TestHostile;
  R3TestNx;
  R3TestPtr;
  R3TestFp;
  R3TestKill;
  R3TestDetach;
  R3TestFlags;
  "R3T every test done\n";
}

//Ring3Step.HC - which step of a ring 3 program stops the HP? (docs/KNOWN-PROBLEMS.md, 89)
//One step per SSH command, the watchdog before it. See tools/hp/README.md. It needs C:/Home/HighMem.HC too.
//
//  R3Step(1);  to R3Step(12);
//
//Before each step a line goes to C:/Home/HighMem.TXT and is read back from the disk. Everything is done by the
//kernel's own functions. The programs are a few bytes of machine code, and each gives back 7 at its end.
#include "C:/Home/HighMem"

#define R3X_END		0xBF,7,0,0,0, 0xB8,60,0,0,0, 0x0F,0x05	//exit(7)
#define R3X_SYS		0xB8,24,0,0,0, 0x0F,0x05		//sched_yield: a system call that does nothing
#define R3X_LONG	0xB9,0,0,0,0x20, 0xE2,0xFE		//count down from 2^29: timer ticks land in it
//memory(1 MB), then one byte of it is written and read
#define R3X_MEM		0xBF,0,0,0x10,0, 0xB8,0,0x10,0,0, 0x0F,0x05, 0xC6,0x00,1, 0x8A,0x00

U8 r3x_end[12]={R3X_END};
U8 r3x_long[19]={R3X_LONG,R3X_END};
U8 r3x_cli[13]={0xFA,R3X_END};
U8 r3x_sys[19]={R3X_SYS,R3X_END};
U8 r3x_mem[29]={R3X_MEM,R3X_END};
U8 r3x_syscli[20]={R3X_SYS,0xFA,R3X_END};
U8 r3x_syslong[26]={R3X_SYS,R3X_LONG,R3X_END};

I64 R3xFun(U8 *name)
{//A function of the kernel that its header doesn't name
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (!e) {
    HmSay("%s isn't there",name);
    throw('R3xFun');
  }
  return e->val;
}

U0 R3xRun(I64 n,U8 *what,U8 *code,I64 len,I64 cpu)
{
  CR3Proc *p;
  I64 res,ticks;
  HmSay("step %d: %s, processor %d",n,what,cpu);
  if (!(p=R3Spawn(code,len,"R3Step",cpu))) {
    HmSay("step %d: it can't start",n);
    return;
  }
  while (!p->done) Sleep(1);
  ticks=p->ticks;
  res=R3Wait(p,0,FALSE);
  if (res==7) HmSay("step %d: done, %d timer ticks in it",n,ticks);
  else HmSay("step %d: WRONG, it gave back %d",n,res);
}

U0 R3Step(I64 n)
{
  CR3Proc *p,*(*make)(I64 stk_pages);
  U0 (*load)(I64 v);
  I64 (*now)(),old;
  try {
    switch (n) {
      case 1:
	HmSay("step 1: compile a program, don't start it");
	FileWrite("C:/Home/HmR3.HC","\"hello\\n\";\n",10);
	if (R3Make("C:/Home/HmR3.HC","C:/Home/HmR3")) HmSay("step 1: WRONG, it doesn't compile");
	else HmSay("step 1: done");
	break;
      case 2:
	HmSay("step 2: make a program's page tables and give them back");
	make=R3xFun("R3ProcNew");
	p=(*make)(4);
	if (p) {
	  R3ProcFree(p);
	  HmSay("step 2: done");
	} else HmSay("step 2: WRONG, no memory");
	break;
      case 3:
	HmSay("step 3: load a program's page tables and at once the kernel's again, interrupts off");
	make=R3xFun("R3ProcNew");
	load=R3xFun("_R3_SET_CR3");
	now=R3xFun("_R3_GET_CR3");
	if (p=(*make)(4)) {
	  PUSHFD
	  CLI
	  old=(*now)();
	  (*load)(p->cr3);
	  (*load)(old);
	  POPFD
	  R3ProcFree(p);
	  HmSay("step 3: done");
	} else HmSay("step 3: WRONG, no memory");
	break;
      case 4: R3xRun(4,"into ring 3, and end with the first system call",r3x_end,sizeof(r3x_end),Gs->num); break;
      case 5: R3xRun(5,"timer ticks, no system call before them",r3x_long,sizeof(r3x_long),Gs->num); break;
      case 6: R3xRun(6,"CLI, no system call before it",r3x_cli,sizeof(r3x_cli),Gs->num); break;
      case 7: R3xRun(7,"a system call and back",r3x_sys,sizeof(r3x_sys),Gs->num); break;
      case 8: R3xRun(8,"1 MB of memory, from above 2 GB",r3x_mem,sizeof(r3x_mem),Gs->num); break;
      case 9: R3xRun(9,"steps 4 and 7 on another processor",r3x_sys,sizeof(r3x_sys),mp_cnt-1); break;
      case 10: R3xRun(10,"CLI AFTER a system call",r3x_syscli,sizeof(r3x_syscli),Gs->num); break;
      case 11: R3xRun(11,"timer ticks AFTER a system call",r3x_syslong,sizeof(r3x_syslong),Gs->num); break;
      case 12: R3xRun(12,"timer ticks AFTER a system call, on another processor",r3x_syslong,sizeof(r3x_syslong),mp_cnt-1); break;
      default: "Steps 1 to 12\n";
    }
  } catch
    Fs->catch_except=TRUE;
}

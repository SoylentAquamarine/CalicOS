//Exceptions, interrupts, timer, memory size and tasks on ARM64. The last line
//says PASS or FAIL.
#include "::/System/Arch/Arm64/A64.HH"
#include "::/System/Arch/Arm64/Boot"
#include "::/System/Arch/Arm64/Virt"
#include "::/System/Arch/Arm64/Trap"
#include "::/System/Arch/Arm64/Task"
#include "::/System/Arch/Arm64/VirtIrq"
#include "::/System/Arch/Arm64/Fdt"

#define TASKS	3
I64 bad=0,cnt[TASKS],sums[TASKS],turns[8],turn=0;
F64 flts[TASKS];
Bool stop=FALSE;
CA64Task tasks[TASKS],yt[2];
U8 stks[TASKS*TASK_STK],ystk[2*TASK_STK];

U0 Check(U8 *name,Bool ok)
{
  if (ok)
    PutS("ok   ");
  else {
    PutS("FAIL ");
    bad++;
  }
  PutS(name);
  PutS("\n");
}

U0 Worker(I64 n)
{//Never gives up the processor. Uses whole and F64 numbers all the time.
  I64 i=0;
  F64 f=0;
  while (!stop) {
    i++;
    f+=n+0.5;
    cnt[n]=i;
  }
  flts[n]=f-i*(n+0.5);	//0 if no other task disturbed the registers
  sums[n]=n*100+7;
}

U0 Polite(I64 n)
{//Takes turns with Yield
  I64 i;
  for (i=0;i<4;i++) {
    turns[turn++]=n;
    Yield;
  }
}

U0 Main(U8 *fdt)
{
  I64 i,base=0,size=0,t,x=5;
  F64 f=1.25;
  U8 *far=0x8000000000;		//Outside the 4 GB that are mapped
  Bool ok;
  TrapInit;
  Check("device tree",FdtMem(fdt,&base,&size));
  PutS("     memory "); PutHex(base); PutS(" size "); PutHex(size); PutS("\n");
  Check("memory size",base==0x40000000 && size==0x20000000);

  trap_expect=1;
  asm {DU32 A64_BRK;}
  Check("BRK comes back",!trap_expect && (trap_esr>>26&0x3F)==ESR_BRK);
  Check("registers kept",x==5 && f==1.25);
  trap_expect=1;
  i=*far;
  Check("fault on a bad address",!trap_expect && trap_far==far);

  TaskInit;
  TaskNew(&yt[0],ystk,&Polite,1,1);
  TaskNew(&yt[1],ystk+TASK_STK,&Polite,2,2);
  for (i=0;i<6;i++)
    Yield;
  ok=turn==8 && yt[0].dead && yt[1].dead;
  for (i=0;i<8;i++)
    if (turns[i]!=1+(i&1))
      ok=FALSE;
  Check("two tasks take turns",ok);

  GicInit;
  TimerInit(100);
  for (i=0;i<TASKS;i++)
    TaskNew(&tasks[i],stks+i*TASK_STK,&Worker,i,i+10);
  t=GetTSC;
  IrqOn;
  while (irq_ticks<60)
    asm {DU32 A64_WFI;}
  t=GetTSC-t;
  Check("timer about 100 a second",
	t>GetCntFrq*55/100 && t<GetCntFrq*90/100);
  ok=TRUE;
  for (i=0;i<TASKS;i++)
    if (cnt[i]<1000)
      ok=FALSE;
  Check("every busy task ran",ok);
  stop=TRUE;
  t=irq_ticks+20;
  while (irq_ticks<t)
    asm {DU32 A64_WFI;}
  ok=TRUE;
  for (i=0;i<TASKS;i++)
    if (!tasks[i].dead || sums[i]!=i*100+7 || flts[i]!=0.0)
      ok=FALSE;
  Check("tasks ended, their numbers right",ok);
  Check("no unknown interrupts",!irq_other);
  if (bad)
    PutS("SYSTEST FAIL\n");
  else
    PutS("SYSTEST PASS\n");
  PowerOff;
}

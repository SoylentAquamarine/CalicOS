/*Interrupts and the timer on QEMU's virt board: a GIC version 2 and the
processor's own virtual timer, interrupt 27.*/

#define GICD		0x08000000
#define GICC		0x08010000
#define IRQ_TIMER	27
#define IRQ_NONE	1020	//This and above: nothing to do

I64 irq_ticks=0,irq_other=0,timer_step=0;

I64 GetCntFrq()
{
  asm {DU32 A64_GET_CNTFRQ;}
}

U0 SetCntVal(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_CNTVAL;}
}

U0 SetCntCtl(I64 i)
{
  asm {DU32 A64_ARG0,A64_SET_CNTCTL,A64_ISB;}
}

U0 RegSet(I64 addr,U32 val)
{
  *addr(U32 *)=val;
}

I64 RegGet(I64 addr)
{
  return *addr(U32 *);
}

U0 GicInit()
{
  RegSet(GICD,1);		//Hand out interrupts
  RegSet(GICC+4,0xFF);		//Of every priority
  RegSet(GICC,1);
}

U0 TimerInit(I64 hz)
{
  timer_step=GetCntFrq/hz;
  SetCntVal(timer_step);
  SetCntCtl(1);
  RegSet(GICD+0x100,1<<IRQ_TIMER);
}

CA64Regs *IrqDo(CA64Regs *r)
{
  I64 ack=RegGet(GICC+0xC),n=ack&0x3FF;
  if (n>=IRQ_NONE)
    return r;
  if (n==IRQ_TIMER) {
    irq_ticks++;
    SetCntVal(timer_step);
    r=TaskNext(r);
  } else
    irq_other++;
  RegSet(GICC+0x10,ack);	//Done
  return r;
}

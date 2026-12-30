/*Tasks on ARM64, the smallest set that shows the contract works: a task is a
stack and a CA64Regs on it. The timer switches between them, or Yield does.
Not the kernel's CTask yet.*/

#define TASK_STK	0x4000

class CA64Task
{
  CA64Task *next,*last;
  CA64Regs *r;		//Where it stopped
  I64	num;
  Bool	dead;
};

CA64Task task_main,*task_cur=NULL;

CA64Regs *TaskNext(CA64Regs *r)
{//Called by Trap with interrupts off: remember this task and choose the next.
  if (!task_cur)
    return r;
  task_cur->r=r;
  do task_cur=task_cur->next;
  while (task_cur->dead);
  return task_cur->r;
}

U0 Yield()
{
  asm {DU32 A64_SVC;}
}

U0 TaskEnd()
{//A task's function returns to here.
  task_cur->dead=TRUE;	//task_main never ends, so there is always another.
  while (TRUE)
    Yield;
}

U0 TaskInit()
{
  QueInit(&task_main);
  task_main.dead=FALSE;
  task_main.num=0;
  task_cur=&task_main;
}

U0 TaskNew(CA64Task *t,U8 *stk,U0 (*f)(I64 arg),I64 arg,I64 num)
{/*stk has TASK_STK bytes. The first switch to it "returns" to the start of f,
which finds its argument on top of the stack.*/
  I64 i,*top=(stk+TASK_STK)(I64)&~15,flags;
  CA64Regs *r;
  top-=2;
  top[0]=arg;
  r=top(U8 *)-sizeof(CA64Regs);
  for (i=0;i<31;i++)
    r->x[i]=0;
  r->x[30]=&TaskEnd;
  r->pc=f;
  r->flags=TRAP_FLAGS;
  t->r=r;
  t->num=num;
  t->dead=FALSE;
  flags=GetRFlags;
  IrqOff;
  QueInsRev(t,&task_main);
  SetRFlags(flags);
}

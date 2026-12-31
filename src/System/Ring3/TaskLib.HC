//TaskLib.HC - a program's own tasks in ring 3. They take turns when one waits (Sleep, Yield, Refresh,
//GetMsg), as tasks in the system do. The system sees one task.
class CR3Thr
{
  CTask t;		//First: FS points here while it runs
  U0	(*fp)(U8 *data);
  U8	*data,*stk;
};
#define R3THR_STK	0x10000
#define R3FRAMES_NUM	32
class CR3FrameV
{
  CTask *task;
  U8	*name;
  I64	val;
};
CR3FrameV r3_frames[R3FRAMES_NUM];
CR3Thr *r3_dead;	//Its memory can go when another one runs
I64 r3_thr_num;

asm {
_R3_SWITCH::	//(from,to): keep this task's registers on its stack, go on with the other's
	PUSH	RBP
	MOV	RBP,RSP
	PUSH	RBX
	PUSH	RSI
	PUSH	RDI
	PUSH	R10
	PUSH	R11
	PUSH	R12
	PUSH	R13
	PUSH	R14
	PUSH	R15
	MOV	R8,U64 SF_ARG1[RBP]
	MOV	R9,U64 SF_ARG2[RBP]
	MOV	U64 CTask.rsp[R8],RSP
	MOV	RDI,R9
	MOV	RAX,R3S_FS
	DU8	0x0F,0x05;
	MOV	RSP,U64 CTask.rsp[R9]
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
	RET1	16
}
_extern _R3_SWITCH U0 R3Switch(CTask *from,CTask *to);
U0 R3Time()
{
  cnts.jiffies=R3Sys(R3S_TIME);
}
extern U0 Exit();

U0 (*fp_r3_picture)(Bool nowait)=NULL;	//GrLib: shows what the program draws
I64 r3_picture_at=0;

Bool TaskValidate(CTask *task)
{
  CTask *t=adam_task;
  do {
    if (t==task) return TRUE;
    t=t->next_task;
  } while (t!=adam_task);
  return FALSE;
}

Bool R3Ready(CTask *t)
{
  return !Bt(&t->task_flags,TASKf_SUSPENDED) && t->wake_jiffy<=cnts.jiffies ||
	Bt(&t->task_flags,TASKf_KILL_TASK);
}

U0 R3Next()
{//The next task that has something to do, perhaps this one again
  CTask *t,*me=Fs;
  I64 wake;
  R3Time;
  while (TRUE) {
    //The window manager redraws a window 30 times a second whatever its program does. So here
    if (fp_r3_picture && cnts.jiffies>=r3_picture_at)
      (*fp_r3_picture)(TRUE);
    t=me;
    wake=I64_MAX;
    do {
      t=t->next_task;
      if (R3Ready(t)) {
	if (t!=me) R3Switch(me,t);
	if (r3_dead && r3_dead!=Fs) {
	  Free(r3_dead->stk);
	  Free(r3_dead);
	  r3_dead=NULL;
	}
	if (LBtr(&Fs->task_flags,TASKf_KILL_TASK)) Exit;
	return;
      }
      if (!Bt(&t->task_flags,TASKf_SUSPENDED)) wake=MinI64(wake,t->wake_jiffy);
    } while (t!=me);
    R3Sys(R3S_SLEEP,ClampI64((wake-cnts.jiffies)*1000/JIFFY_FREQ,1,50));
    R3Time;
  }
}

U0 Yield()
{
  Fs->wake_jiffy=0;
  if (Fs->next_task==Fs) R3Yield;
  R3Next;
}
U0 SleepUntil(I64 wake_jiffy)
{
  Fs->wake_jiffy=wake_jiffy;
  R3Next;
}
U0 Sleep(I64 mS)
{
  if (mS<=0)
    Yield;
  else {
    R3Time;
    SleepUntil(cnts.jiffies+mS*JIFFY_FREQ/1000);
  }
}

Bool IsSuspended(CTask *task=NULL)
{
  if (!task) task=Fs;
  return Bt(&task->task_flags,TASKf_SUSPENDED);
}
Bool Suspend(CTask *task=NULL,Bool state=TRUE)
{
  Bool res;
  if (!task) task=Fs;
  if (!TaskValidate(task)) return FALSE;
  res=LBEqu(&task->task_flags,TASKf_SUSPENDED,state);
  if (state && task==Fs) R3Next;
  return res;
}
Bool Kill(CTask *task,Bool wait=TRUE,Bool just_break=FALSE)
{
  no_warn just_break;
  if (!TaskValidate(task)) return FALSE;
  if (task==Fs) Exit;
  LBts(&task->task_flags,TASKf_KILL_TASK);
  if (wait)
    while (TaskValidate(task)) Yield;
  return TRUE;
}
U0 Exit()
{//This task ends, and those it started. The first one: the program
  U0 (*cb)();
  CTask *t,*me=Fs;
  I64 i;
  if (cb=me->task_end_cb) {
    me->task_end_cb=NULL;
    (*cb)();	//Usually calls Exit itself
  }
  if (me==adam_task) R3Exit;
  t=adam_task;
  do {
    if (t->parent_task==me) LBts(&t->task_flags,TASKf_KILL_TASK);
    t=t->next_task;
  } while (t!=adam_task);
  for (i=0;i<R3FRAMES_NUM;i++)
    if (r3_frames[i].task==me) r3_frames[i].task=NULL;
  t=me->next_task;
  me->last_task->next_task=t;
  t->last_task=me->last_task;
  if (r3_dead) {
    Free(r3_dead->stk);
    Free(r3_dead);
  }
  r3_dead=me;
  while (!R3Ready(t)) {
    t=t->next_task;
    if (t==me->next_task) {
      R3Sys(R3S_SLEEP,1);
      R3Time;
    }
  }
  R3Switch(me,t);
}
U0 R3ThrStart()
{//Where a new task begins
  CR3Thr *t=Fs;
  if (!LBtr(&Fs->task_flags,TASKf_KILL_TASK))
    (*t->fp)(t->data);
  Exit;
}

CTask *Spawn(U0 (*fp_addr)(U8 *data),U8 *data=NULL,U8 *task_name=NULL,I64 target_cpu=-1,
	CTask *parent=NULL,I64 stk_size=0,I64 flags=0)
{
  CR3Thr *t=CAlloc(sizeof(CR3Thr));
  CTask *c=t;
  I64 *sp;
  no_warn target_cpu,flags;
  if (stk_size<R3THR_STK) stk_size=R3THR_STK;
  t->stk=MAlloc(stk_size);
  t->fp=fp_addr;
  t->data=data;
  MemCpy(c,adam_task,sizeof(CTask));
  c->addr=c;
  c->next_except=c->last_except=&c->next_except;
  c->next_ode=c->last_ode=&c->next_ode;
  QueInit(&c->next_ctrl);
  c->last_ode_time=0;
  c->task_flags=0;
  c->wake_jiffy=0;
  c->draw_it=NULL;
  c->task_end_cb=NULL;
  c->song_task=c->animate_task=NULL;
  c->next_settings=NULL;
  c->except_ch=0;
  c->task_num=++r3_thr_num;
  if (parent) c->parent_task=parent;
  else c->parent_task=adam_task;
  if (!task_name) task_name="Unnamed Task";
  MemSet(c->task_name,0,TASK_NAME_LEN);
  MemCpy(c->task_name,task_name,MinI64(StrLen(task_name),TASK_NAME_LEN-1));
  sp=(t->stk+stk_size-64)&~15;
  sp-=11;		//As R3Switch leaves it: ten registers and where to go on
  MemSet(sp,0,11*8);
  sp[10]=&R3ThrStart;
  c->rsp=sp;
  c->next_task=adam_task;
  c->last_task=adam_task->last_task;
  adam_task->last_task->next_task=c;
  adam_task->last_task=c;
  return c;
}

I64 BirthWait(CTask **_task,I64 task_num=-1)
{
  while (!*_task || task_num!=-1 && (*_task)->task_num==task_num) Yield;
  return (*_task)->task_num;
}
U0 DeathWait(CTask **_task,Bool send_exit=FALSE)
{
  if (send_exit && *_task) Kill(*_task,FALSE);
  while (*_task && TaskValidate(*_task)) Yield;
}

I64 R3FrameFind(U8 *name,CTask *task)
{
  I64 i;
  if (!task) task=Fs;
  for (i=0;i<R3FRAMES_NUM;i++)
    if (r3_frames[i].task==task && !StrCmp(r3_frames[i].name,name)) return i;
  return -1;
}
I64 FramePtr(U8 *name,CTask *task=NULL)
{//A variable of a task, by name
  I64 i=R3FrameFind(name,task);
  if (i<0) return 0;
  return r3_frames[i].val;
}
CHashGeneric *FramePtrAdd(U8 *name,I64 val=0,CTask *task=NULL)
{
  I64 i;
  if (!task) task=Fs;
  for (i=0;i<R3FRAMES_NUM;i++)
    if (!r3_frames[i].task) {
      r3_frames[i].task=task;
      r3_frames[i].name=name;
      r3_frames[i].val=val;
      return NULL;
    }
  throw('FramePtr');
  return NULL;
}
I64 FramePtrSet(U8 *name,I64 val,CTask *task=NULL)
{
  I64 i=R3FrameFind(name,task),res;
  if (i<0) return 0;
  res=r3_frames[i].val;
  r3_frames[i].val=val;
  return res;
}
I64 FramePtrDel(U8 *name,CTask *task=NULL)
{
  I64 i=R3FrameFind(name,task);
  if (i<0) return 0;
  r3_frames[i].task=NULL;
  return r3_frames[i].val;
}
I64 r3_job_res;
CJob *JobQue(I64 (*fp_addr)(U8 *data),U8 *data=NULL,I64 target_cpu=1,I64 flags=0,
	I64 job_code=0,U8 *aux_str=NULL,I64 aux1=0,I64 aux2=0)
{//Work for another processor: done here, at once
  no_warn target_cpu,flags,job_code,aux_str,aux1,aux2;
  r3_job_res=(*fp_addr)(data);
  return NULL;
}
I64 JobResGet(CJob *rqst=NULL)
{
  no_warn rqst;
  return r3_job_res;
}
;

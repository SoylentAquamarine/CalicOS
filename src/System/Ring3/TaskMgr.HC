//TaskMgr.HC - task manager (docs/PROTECTION.md, step 7). The tick samples come from the
//kernel (Kernel/Ring3.HC).
//Every task on every processor: its processor, name, ring, share of its processor over the last
//1024 timer ticks, and memory. Up/Down chooses, E ends the chosen task, Esc closes.
//Ending: a ring 3 program always ends at its next tick or system call. An old ring 0 task is
//asked to end, as Ctrl-Alt-X does; one stuck with interrupts off can't be reached. The system's
//own tasks (Adam, each processor's main and idle task, the window manager) can't be ended here.

#define TM_MAX	256
CTask *tm_task[TM_MAX];
I64 tm_cpu[TM_MAX],tm_n;

I64 TMShare(CTask *t,I64 c)
{//Ticks out of the last 1024 on processor c that t was running, in tenths of a percent
  I64 i,n=0;
  if (c>=R3_TCPUS || !r3_tbuf) return -1;
  for (i=0;i<1024;i++)
    if (r3_tbuf[c<<10+i]==t)
      n++;
  return n*1000/1024;
}

U0 TMAdd(CTask *t,I64 c)
{
  if (tm_n<TM_MAX) {
    tm_task[tm_n]=t;
    tm_cpu[tm_n]=c;
    tm_n++;
  }
}

U0 TMCollect()
{
  I64 c,guard;
  CTask *t,*t0;
  tm_n=0;
  for (c=0;c<mp_cnt;c++) {
    t0=t=cpu_structs[c].seth_task;
    guard=0;
    do {
      TMAdd(t,c);
      t=t->next_task;
    } while (t!=t0 && ++guard<TM_MAX);
    if (cpu_structs[c].idle_task)
      TMAdd(cpu_structs[c].idle_task,c);
  }
}

Bool TMSystemTask(CTask *t)
{
  I64 c;
  if (t==adam_task || t==sys_winmgr_task) return TRUE;
  for (c=0;c<mp_cnt;c++)
    if (t==cpu_structs[c].seth_task || t==cpu_structs[c].idle_task)
      return TRUE;
  return FALSE;
}

I64 TMMem(CTask *t)
{//With the memory of its program in ring 3: that isn't in the task's own heaps
  CR3Proc *p=t->r3_proc;
  I64 res=TaskMemAlloced(t);
  if (p) res+=p->mem;
  return res;
}

U0 TMDraw(I64 sel)
{
  I64 i,sh;
  CTask *t;
  U8 name[24];
  DocClear;
  "$$WW,0$$$$LTBLUE$$CPU Task                   Ring   CPU%%  Memory$$FG$$\n";
  for (i=0;i<tm_n;i++) {
    t=tm_task[i];
    if (TaskValidate(t)) {
      MemSet(name,0,24);
      MemCpy(name,t->task_name,22);
      if (t==cpu_structs[tm_cpu[i]].idle_task)
        StrCpy(name,"(idle)");
      sh=TMShare(t,tm_cpu[i]);
      if (i==sel) "$$BG,LTCYAN$$";
      "%2d  %-22s  %d  %3d.%d%%  %6dK",tm_cpu[i],name,
	  3*(t->r3_proc!=NULL),sh/10,sh%10,TMMem(t)/1024;
      if (i==sel) "$$BG$$";
    }
    "\n";
  }
  "\n$$LTBLUE$$Up/Down: choose   E: end the chosen task   Esc: close$$FG$$\n";
}

U0 TMEnd(CTask *t)
{
  if (!TaskValidate(t) || t==Fs || TMSystemTask(t)) {
    Beep;
    return;
  }
  Kill(t,FALSE);
}

public U0 TaskMgr()
{
  I64 sel=0,ch,sc,i;
  Bool quit=FALSE,redraw;
  while (!quit) {
    TMCollect;
    if (sel>=tm_n) sel=tm_n-1;
    if (sel<0) sel=0;
    TMDraw(sel);
    redraw=FALSE;
    for (i=0;i<10 && !quit && !redraw;i++) {
      while (ScanKey(&ch,&sc)) {
        redraw=TRUE;
        if (ch==CH_ESC || ch==CH_SHIFT_ESC)
          quit=TRUE;
        else if (ch=='e' || ch=='E')
          TMEnd(tm_task[sel]);
        else if (!ch && sc.u8[0]==SC_CURSOR_UP && sel>0)
          sel--;
        else if (!ch && sc.u8[0]==SC_CURSOR_DOWN && sel<tm_n-1)
          sel++;
      }
      if (!redraw)
        Sleep(100);
    }
  }
  DocClear;
}

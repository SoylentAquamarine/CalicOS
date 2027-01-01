#help_index "Shutdown"
//ShutDown.HC - the one way to switch CalicOS off or restart it. See docs/SHUTDOWN.md.
//
//  ShutDown(SD_OFF);			//Switch off, after the wait set in the Control Panel (5 s)
//  ShutDown(SD_RESTART,0,"my program");	//Restart without a wait
//
//Everything that restarts or switches off comes through here: the Start menu, the power button,
//Ctrl-Alt-Del, the updater, and Reboot itself (the kernel's Reboot calls SdReboot below), so SSH
//and old programs too. The order:
// 1 A line in the log: who asked, and for what.
// 2 At the desktop: the screen dims, and a box counts down. Cancel or Esc stops it, Now or Enter
//   goes on at once. Windows with text that isn't saved are named, and then nothing counts down.
// 3 Programs end: unsaved text of the development windows is kept aside, each window is asked
//   to close, ring 3 programs are stopped, and what is left after its time is ended. The SSH
//   server stops listening and tells a session in one line.
// 4 The disks: every disk is locked in turn, so a write that is running finishes and no new one
//   begins; what is held back is written, and each disk empties its own cache. Then the log
//   stops, with its line "Clean stop".
// 5 Only then the reset, or the power goes off (Power.HC).
//Each step has a time limit. What was skipped for its limit is in the log and in the box.
//
//This file is part of Adam, so it is there in every kind of start. What is loaded later (SSH,
//the settings, the desktop) is looked up by name when it is needed.

#define SD_OFF		0
#define SD_RESTART	1
#define SD_HOW		0xFF
#define SDF_PERSON	0x100	//A person asked at this computer: unsaved text is shown even without a wait

#define SDS_IDLE	0
#define SDS_BOX		1	//The box waits: it counts down, or names what isn't saved
#define SDS_DOWN	2	//Going down, no way back
#define SDS_SAFE	3	//"It's now safe to turn off your computer"

//The limits, in milliseconds
#define SD_MS_KEEP	1500	//Unsaved text kept aside
#define SD_MS_ASK	3000	//Windows close by themselves
#define SD_MS_R3	1000	//Ring 3 programs after their stop flag
#define SD_MS_LOCK	5000	//All disks locked before what is left is ended
#define SD_MS_KILL	2000	//Ended tasks are gone
#define SD_MS_SSH	1000	//An SSH session is told
#define SD_MS_SSH_OUT	200	//And its last line leaves the computer
#define SD_MS_DISK	5000	//One disk written out
#define SD_MS_DISKS	12000	//All disks together
#define SD_MS_HOLD	1000	//One disk locked for the end

#define SD_T_MAX	128
#define SD_BLOCK_MAX	4

I64 sd_busy=0;			//Bit 0: a shutdown is asked for or running
I64 sd_state=SDS_IDLE;
I64 sd_how=0,sd_secs=0,sd_left=0,sd_sel=0;
Bool sd_person=FALSE,sd_ui=FALSE,sd_blocked=FALSE;
U8 sd_who[64],sd_step[96],sd_skip[160],sd_done[160];	//sd_done: what the steps did, for one line in the log
CTask *sd_task=NULL,*sd_asker=NULL;
I64 sd_asker_num=0;
CTask *sd_t[SD_T_MAX];
I64 sd_tnum[SD_T_MAX],sd_tn=0;
U8 sd_block[SD_BLOCK_MAX][40];
I64 sd_block_n=0,sd_block_more=0;
CTask *sd_block_t[SD_BLOCK_MAX];
public I64 sd_count=0;		//How many shutdowns were begun and cancelled since the start

//What the desktop had in front of the windows, while the box is there
CTask *sd_old_task=NULL;
U0 (*sd_old_draw)(CDC *dc)=NULL;
Bool (*sd_old_hit)(I64 x,I64 y)=NULL;
Bool (*sd_old_keys)(Bool toggle)=NULL;

U8 *SdKernel(U8 *name)
{//A function or value of the kernel that is in no header. NULL on an older kernel
  CHashExport *e=HashFind(name,adam_task->hash_table,HTT_EXPORT_SYS_SYM);
  if (e) return e->val;
  return NULL;
}

U8 *SdVar(U8 *name)
{//A global of something that is loaded after Adam, or NULL. The desktop's own are in its task
  CHashGlblVar *v;
  CTask *t=adam_task;
  if (sd_ui) {
    if (TaskValidate(sd_old_task)) t=sd_old_task;
  } else if (TaskValidate(wmTopTask)) t=wmTopTask;
  v=HashFind(name,t->hash_table,HTT_GLBL_VAR);
  if (!v && t!=adam_task) v=HashFind(name,adam_task->hash_table,HTT_GLBL_VAR);
  if (v) return v->data_addr;
  return NULL;
}

U8 *SdFun(U8 *name)
{//The same for a function
  CHashFun *f=HashFind(name,adam_task->hash_table,HTT_FUN);
  if (f) {
    if (!Bt(&f->flags,Cf_EXTERN)) return f->exe_addr;
  }
  return NULL;
}

I64 SdSet(U8 *name,I64 dft,I64 lo,I64 hi)
{//A saved setting (Settings/Settings.HC), or dft before that is loaded
  I64 (*num)(U8 *name,I64 dft,I64 lo,I64 hi);
  num=SdFun("SetNum");
  if (num) return (*num)(name,dft,lo,hi);
  return dft;
}

U8 *SdWord()
{
  if (sd_how==SD_RESTART) return "Restart";
  return "Power off";
}

U0 SdSkip(U8 *what)
{//A step gave up at its limit, or couldn't be done
  LogPut(LP_START,LL_WARNING,"Shutdown: skipped: %s",what);
  if (StrLen(sd_skip)+StrLen(what)+3<sizeof(sd_skip)) {
    if (*sd_skip) CatPrint(sd_skip,", ");
    CatPrint(sd_skip,"%s",what);
  }
}

U0 SdStep(U8 *what)
{
  StrCpy(sd_step,what);
  LogPut(LP_START,LL_DETAIL,"Shutdown: %s",what);
}

//------------------------------- the box

#define SD_W	440
#define SD_H	196

Bool SdDesk()
{//Is there a desktop to show the box on?
  if (!Bt(&sys_run_level,RLf_VGA) || !desktop_drawn) return FALSE;
  if (sd_ui) return TRUE;
  return wmTopDraw && TaskValidate(wmTopTask);
}

U0 SdBtn(CDC *dc,I64 x,I64 y,I64 w,U8 *st,Bool sel)
{
  ThRect(dc,x,y,w,28,TH_FRAME);
  ThRect(dc,x,y,w-1,27,TH_LIGHT);
  ThRect(dc,x+1,y+1,w-2,26,TH_SHADOW);
  ThRect(dc,x+2,y+2,w-4,24,TH_BUTTON);
  if (sel) {	//The one Enter takes
    ThRect(dc,x+5,y+5,w-10,1,TH_BUTTON_TEXT);
    ThRect(dc,x+5,y+22,w-10,1,TH_BUTTON_TEXT);
    ThRect(dc,x+5,y+5,1,18,TH_BUTTON_TEXT);
    ThRect(dc,x+w-6,y+5,1,18,TH_BUTTON_TEXT);
  }
  GrSmooth(dc,x+(w-GrSmoothLen(st,FALSE))/2,y+6,st,TH_BUTTON_TEXT,FALSE);
}

I64 SdBtnX(I64 i)
{//Two buttons, 150 wide
  return (GR_WIDTH-SD_W)/2+SD_W/2-158+i*166;
}

I64 SdBtnY()
{
  return (GR_HEIGHT-SD_H)/2+SD_H-44;
}

U0 SdDim(CDC *dc)
{//Every second dot black, in both kinds of screen
  I64 x,y;
  U8 *p;
  for (y=0;y<GR_HEIGHT;y++) {
    p=dc->body+y*dc->width_internal;
    for (x=y&1;x<GR_WIDTH;x+=2) p[x]=BLACK;
  }
}

U0 SdDraw(CDC *dc)
{//In the window manager's task, in front of all windows
  I64 i,x=(GR_WIDTH-SD_W)/2,y=(GR_HEIGHT-SD_H)/2;
  U8 st[200];
  if (sd_state==SDS_SAFE) {
    ThRect(dc,0,0,GR_WIDTH,GR_HEIGHT,BLACK);
    GrSmooth(dc,(GR_WIDTH-GrSmoothLen("It's now safe to turn off"))/2,GR_HEIGHT/2-24,
	  "It's now safe to turn off",BROWN);
    GrSmooth(dc,(GR_WIDTH-GrSmoothLen("your computer."))/2,GR_HEIGHT/2+4,"your computer.",BROWN);
    return;
  }
  if (sd_old_draw && TaskValidate(sd_old_task)) {
    wmTopTask=sd_old_task;	//The desktop's own things, drawn as they were
    (*sd_old_draw)(dc);
    wmTopTask=sd_task;
  }
  if (sd_state==SDS_IDLE) return;
  SdDim(dc);
  ThRect(dc,x,y,SD_W,SD_H,TH_FRAME);
  ThRect(dc,x,y,SD_W-1,SD_H-1,TH_LIGHT);
  ThRect(dc,x+1,y+1,SD_W-2,SD_H-2,TH_SHADOW);
  ThRect(dc,x+2,y+2,SD_W-4,SD_H-4,TH_BUTTON);
  ThRect(dc,x+3,y+3,SD_W-6,22,TH_TITLE);
  if (sd_how==SD_RESTART) GrSmooth(dc,x+9,y+6,"Restarting CalicOS",TH_TITLE_TEXT);
  else GrSmooth(dc,x+9,y+6,"Shutting down CalicOS",TH_TITLE_TEXT);
  if (sd_state==SDS_BOX) {
    if (sd_blocked) {
      GrSmooth(dc,x+20,y+36,"Text in these windows isn't saved:",TH_BUTTON_TEXT,FALSE);
      for (i=0;i<sd_block_n;i++)
	GrSmooth(dc,x+36,y+58+i*18,sd_block[i],TH_BUTTON_TEXT);
      if (sd_block_more) {
	StrPrint(st,"and %d more",sd_block_more);
	GrSmooth(dc,x+250,y+58+(SD_BLOCK_MAX-1)*18,st,TH_BUTTON_TEXT,FALSE);
      }
      GrSmooth(dc,x+20,y+132,"Cancel to save it. It is lost if you go on.",TH_BUTTON_TEXT,FALSE);
      SdBtn(dc,SdBtnX(0),SdBtnY,150,"Cancel",sd_sel==0);
      if (sd_how==SD_RESTART) SdBtn(dc,SdBtnX(1),SdBtnY,150,"Restart anyway",sd_sel==1);
      else SdBtn(dc,SdBtnX(1),SdBtnY,150,"Shut down anyway",sd_sel==1);
    } else {
      i=(sd_left+999)/1000;
      if (sd_how==SD_RESTART) StrPrint(st,"CalicOS restarts in %d second",i);
      else StrPrint(st,"CalicOS shuts down in %d second",i);
      if (i!=1) CatPrint(st,"s");
      CatPrint(st,".");
      GrSmooth(dc,x+20,y+52,st,TH_BUTTON_TEXT);
      GrSmooth(dc,x+20,y+84,"Programs are asked to close first.",TH_BUTTON_TEXT,FALSE);
      GrSmooth(dc,x+20,y+104,"Esc cancels, Enter goes on now.",TH_BUTTON_TEXT,FALSE);
      if (sd_how==SD_RESTART) SdBtn(dc,SdBtnX(0),SdBtnY,150,"Restart now",sd_sel==0);
      else SdBtn(dc,SdBtnX(0),SdBtnY,150,"Shut down now",sd_sel==0);
      SdBtn(dc,SdBtnX(1),SdBtnY,150,"Cancel",sd_sel==1);
    }
  } else {
    GrSmooth(dc,x+20,y+52,"Please wait.",TH_BUTTON_TEXT);
    GrSmooth(dc,x+20,y+84,sd_step,TH_BUTTON_TEXT,FALSE);
    if (*sd_skip) {
      GrSmooth(dc,x+20,y+116,"Skipped, it took too long:",TH_BUTTON_TEXT,FALSE);
      i=GrSmoothFit(sd_skip,SD_W-40,FALSE);
      MemCpy(st,sd_skip,i);
      st[i]=0;
      GrSmooth(dc,x+20,y+136,st,TH_BUTTON_TEXT,FALSE);
    }
  }
}

Bool SdHit(I64,I64)
{//The whole screen is the box's while it shows
  return TRUE;
}

Bool SdKeys(Bool)
{
  return TRUE;
}

U0 SdUiOn()
{
  if (sd_ui || !SdDesk) return;
  sd_old_task=wmTopTask;
  sd_old_draw=wmTopDraw;
  sd_old_hit=wmTopHit;
  sd_old_keys=wmTopKeys;
  PUSHFD
  CLI
  wmTopTask=Fs;
  wmTopDraw=&SdDraw;
  wmTopHit=&SdHit;
  wmTopKeys=&SdKeys;
  sd_ui=TRUE;
  POPFD
}

U0 SdUiOff()
{
  if (!sd_ui) return;
  PUSHFD
  CLI
  sd_ui=FALSE;
  wmTopDraw=sd_old_draw;
  wmTopHit=sd_old_hit;
  wmTopKeys=sd_old_keys;
  wmTopTask=sd_old_task;
  POPFD
}

I64 SdBoxRun()
{//The box until somebody chooses or the time is over. 1: go on. 0: cancelled
  I64 a1,a2,t0=cnts.jiffies,res=-1,i,x,y;
  Bool lb=ms.lb,down=FALSE;
  sd_sel=0;	//Enter takes the first button: Cancel when text isn't saved, else "now"
  while (ScanMsg(&a1,&a2,1<<MSG_KEY_DOWN));	//Keys from before
  while (res<0) {
    if (!sd_blocked) {
      sd_left=sd_secs*1000-(cnts.jiffies-t0);
      if (sd_left<=0) res=1;
    }
    while (res<0 && ScanMsg(&a1,&a2,1<<MSG_KEY_DOWN)) {
      if (a1==CH_ESC || a1==CH_SHIFT_ESC) res=0;
      else if (a1=='\n' || a1==13 || a1==CH_SPACE) {
	if (sd_blocked) res=sd_sel;
	else res=!sd_sel;
      } else if (a1=='\t' || a2.u8[0]==SC_CURSOR_LEFT || a2.u8[0]==SC_CURSOR_RIGHT)
	sd_sel=!sd_sel;
    }
    if (ms.lb && !lb) down=TRUE;
    if (!ms.lb && lb && down && res<0) {	//A click: pressed and let go while the box was there
      x=ms.pos.x;
      y=ms.pos.y;
      for (i=0;i<2;i++)
	if (SdBtnX(i)<=x<SdBtnX(i)+150 && SdBtnY<=y<SdBtnY+28) {
	  if (sd_blocked) res=i;
	  else res=!i;
	}
    }
    lb=ms.lb;
    if (res<0) Sleep(20);
  }
  return res;
}

//------------------------------- the programs

Bool SdSystemTask(CTask *t)
{//Never ended here
  I64 c;
  if (t==adam_task || t==sys_winmgr_task || t==Fs || t==sd_old_task) return TRUE;
  for (c=0;c<mp_cnt;c++)
    if (t==cpu_structs[c].seth_task || t==cpu_structs[c].idle_task)
      return TRUE;
  return FALSE;
}

Bool SdIsWin(CTask *t)
{//As the taskbar sees it
  if (Bt(&t->display_flags,DISPLAYf_NO_BORDER)) return FALSE;
  if (Bt(&t->display_flags,DISPLAYf_SHOW)) return TRUE;
  return WinFrameMinimised(t);
}

U0 SdCollect()
{//Every task with a window, and every ring 3 program
  I64 c,guard;
  CTask *t,*t0;
  sd_tn=0;
  for (c=0;c<mp_cnt;c++) {
    PUSHFD
    CLI
    t0=t=cpu_structs[c].seth_task;
    guard=0;
    do {
      if (TaskValidate(t)) {
	if (!SdSystemTask(t) && t!=sd_asker) {
	  if ((SdIsWin(t) || t->r3_proc) && sd_tn<SD_T_MAX) {
	    sd_t[sd_tn]=t;
	    sd_tnum[sd_tn++]=t->task_num;
	  }
	}
	t=t->next_task;
      } else
	t=t0;
    } while (t!=t0 && ++guard<4096);
    POPFD
  }
}

Bool SdAlive(I64 i)
{
  CTask *t=sd_t[i];
  if (!TaskValidate(t)) return FALSE;
  return t->task_num==sd_tnum[i];
}

I64 SdAliveCnt()
{
  I64 i,n=0;
  for (i=0;i<sd_tn;i++)
    if (SdAlive(i)) n++;
  return n;
}

Bool SdWaitGone(I64 ms)
{//Until every collected task has ended. FALSE: some are left after ms
  I64 end=cnts.jiffies+ms;
  while (SdAliveCnt) {
    if (cnts.jiffies>=end) return FALSE;
    Sleep(20);
  }
  return TRUE;
}

Bool SdTaskUnsaved(CTask *t)
{//Does its editor hold text that differs from the file?
  CDoc *doc;
  Bool res=FALSE,unlock;
  if (!TaskValidate(t)) return FALSE;
  doc=DocPut(t);
  if (!doc) return FALSE;
  if (doc->doc_signature!=DOC_SIGNATURE_VAL || doc->desc!='Edit') return FALSE;
  if (!doc->undo_cnt && !(doc->flags&DOCF_UNDO_DIRTY)) return FALSE;
  try {
    unlock=DocLock(doc);
    res=DocUnsaved(doc);
    if (unlock) DocUnlock(doc);
  } catch {
    Fs->catch_except=TRUE;
    res=TRUE;	//Can't tell: better asked once too often
  }
  return res;
}

U0 SdUnsaved()
{//Which windows have text that isn't saved: sd_block
  I64 i,j,n;
  sd_block_n=sd_block_more=0;
  SdCollect;
  for (i=0;i<sd_tn;i++)
    if (SdAlive(i)) {
      if (SdTaskUnsaved(sd_t[i])) {
	if (sd_block_n<SD_BLOCK_MAX) {
	  sd_block_t[sd_block_n]=sd_t[i];
	  MemSet(sd_block[sd_block_n],0,40);
	  n=MinI64(39,StrLen(sd_t[i]->task_title));
	  MemCpy(sd_block[sd_block_n],sd_t[i]->task_title,n);
	  for (j=0;j<n;j++)
	    if (sd_block[sd_block_n][j]<32 || sd_block[sd_block_n][j]>126) sd_block[sd_block_n][j]=' ';
	  sd_block_n++;
	} else
	  sd_block_more++;
      }
    }
}

Bool SdIsBlocker(CTask *t)
{
  I64 i;
  for (i=0;i<sd_block_n;i++)
    if (sd_block_t[i]==t) return TRUE;
  return FALSE;
}

Bool SdBdTry(CBlkDev *bd,I64 ms)
{//BlkDevLock with a limit. TRUE: this task has the disk, and nobody is in the middle of a write to it
  I64 end=cnts.jiffies+ms;
  while (bd->lock_fwding) bd=bd->lock_fwding;
  if (Bt(&bd->locked_flags,BDlf_LOCKED) && bd->owning_task==Fs) return TRUE;
  while (LBts(&bd->locked_flags,BDlf_LOCKED)) {
    if (cnts.jiffies>=end) return FALSE;
    Yield;
  }
  bd->drv_locks=0;
  bd->owning_task=Fs;
  return TRUE;
}

Bool SdBdUse(CBlkDev *bd)
{//A disk that can hold something unwritten
  if (bd->bd_signature!=BD_SIGNATURE_VAL) return FALSE;
  if (bd->flags&(BDF_READ_ONLY|BDF_EJECTED) || !(bd->flags&BDF_INITIALIZED)) return FALSE;
  return bd->type!=BDT_NULL && bd->type!=BDT_RAM && bd->type!=BDT_ISO_FILE_READ &&
	bd->type!=BDT_ISO_FILE_WRITE;
}

I64 SdLockAll(I64 ms,Bool say)
{//Every disk, for this task. How many couldn't be had in ms together
  I64 i,bad=0,end=cnts.jiffies+ms,left;
  CBlkDev *bd;
  U8 st[64];
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    if (SdBdUse(bd)) {
      left=MaxI64(50,end-cnts.jiffies);
      if (!SdBdTry(bd,left)) {
	bad++;
	if (say) {
	  StrPrint(st,"disk %C is busy",bd->first_drv_let);
	  SdSkip(st);
	}
      }
    }
  }
  return bad;
}

U0 SdUnlockAll()
{
  I64 i;
  CBlkDev *bd;
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    if (bd->bd_signature==BD_SIGNATURE_VAL) {
      while (bd->lock_fwding) bd=bd->lock_fwding;
      if (Bt(&bd->locked_flags,BDlf_LOCKED) && bd->owning_task==Fs)
	try
	  BlkDevUnlock(bd);
	catch
	  Fs->catch_except=TRUE;
    }
  }
}

Bool sd_kill[SD_T_MAX];
Bool sd_gate=FALSE;	//Programs that are being ended begin no new file

U0 SdGate()
{//From the kernel's FileWrite, before its first step, in the writer's task. A program that is
//being ended, or a task it started, stays here: so it is never ended between two steps of a write.
  CTask *t=Fs;
  I64 i,guard=0;
  if (!sd_gate) return;
  while (t && t!=adam_task && guard++<16) {
    for (i=0;i<sd_tn;i++)
      if (sd_t[i]==t && sd_tnum[i]==t->task_num)
	while (TRUE) Sleep(1000);
    t=t->parent_task;
  }
}


U0 SdKill(Bool blockers)
{//End what is left of the collected tasks; blockers: only the windows with unsaved text.
//With every disk locked nobody is in the middle of a file: a write that runs finishes first.
  I64 i,end,n,*writes=SdKernel("fs_writes");
  CTask *t;
  U8 st[96];
  SdStep("waiting for writes to finish");
  sd_gate=TRUE;
  if (writes) {
    end=cnts.jiffies+SD_MS_LOCK;
    while (*writes>0 && cnts.jiffies<end) Sleep(10);
    if (*writes>0) SdSkip("a file that is still being written");
  }
  SdLockAll(SD_MS_LOCK,TRUE);
  SdStep("programs that are left are ended");
  for (i=0;i<sd_tn;i++) {
    sd_kill[i]=FALSE;
    if (SdAlive(i)) {
      t=sd_t[i];
      if (!blockers || SdIsBlocker(t)) {
	if (!blockers) {
	  MemSet(st,0,96);
	  StrPrint(st,"Shutdown: ended without its answer: ");
	  MemCpy(st+StrLen(st),t->task_title,40);
	  LogPut(LP_START,LL_WARNING,"%s",st);
	}
	sd_kill[i]=TRUE;
	Kill(t,FALSE);
      }
    }
  }
  end=cnts.jiffies+SD_MS_KILL;
  do {
    n=0;
    for (i=0;i<sd_tn;i++)
      if (sd_kill[i] && SdAlive(i)) n++;
    if (n) Sleep(20);
  } while (n && cnts.jiffies<end);
  if (n) {
    StrPrint(st,"%d programs that don't end",n);
    SdSkip(st);
  }
  SdUnlockAll;
  sd_gate=FALSE;	//What is left of them stays where it is; the log and the rest may write
}

U0 SdPrograms()
{
  I64 i,n,r3=0,forced=0;
  CTask *t;
  CR3Proc *p;
  Bool keep=FALSE;
  SdStep("programs are asked to close");
  //Unsaved text of development windows goes aside, and comes back at the next start (Develop.HC)
  for (i=0;i<wt_n;i++)
    if (wt[i].plus==WT_DEVELOP && wt[i].file && TaskValidate(wt[i].task)) {
      if (*wt[i].file!='*' && SdIsBlocker(wt[i].task)) {
	TaskExe(wt[i].task,NULL,"DevKeepNow;",1<<JOBf_FREE_ON_COMPLETE);
	keep=TRUE;
      }
    }
  if (keep) Sleep(SD_MS_KEEP);
  SdCollect;
  n=sd_tn;
  if (sd_block_n) {	//Asked to close they would ask a question that nobody answers
    SdKill(TRUE);
    SdCollect;
  }
  for (i=0;i<sd_tn;i++)
    if (SdAlive(i)) {
      t=sd_t[i];
      if (SdIsWin(t))
	TaskMsg(t,0,MSG_KEY_DOWN,CH_SHIFT_ESC,0,0);	//As its close button does
      else if (p=t->r3_proc)
	R3Stop(p);
    }
  if (!SdWaitGone(SD_MS_ASK)) {
    for (i=0;i<sd_tn;i++)
      if (SdAlive(i)) {
	if (p=sd_t[i]->r3_proc) {	//Ends it at its next tick or system call
	  R3Stop(p);
	  r3++;
	}
      }
    if (r3) SdWaitGone(SD_MS_R3);
    forced=SdAliveCnt;
    if (forced) SdKill(FALSE);
  }
  t=sd_asker;	//It waits in ShutDown. Ended too, so that what it has open is closed
  if (TaskValidate(t)) {
    if (t->task_num==sd_asker_num && !SdSystemTask(t) && SdIsWin(t)) {
      Kill(t,FALSE);
      Sleep(50);
    }
  }
  CatPrint(sd_done,"%d programs closed",n);
  if (r3) CatPrint(sd_done,", %d in ring 3 stopped",r3);
  if (forced) CatPrint(sd_done,", %d ended without their answer",forced);
}

U0 SdNetwork()
{//SSH: no new logins, and a session hears of it in one line (Network/Ssh/Ssh.HC)
  Bool *down=SdVar("ssh_down"),*on=SdVar("ssh_on");
  I64 *cur=SdVar("ssh_cur"),end;
  Bool was=FALSE;
  CTask **task=SdVar("ssh_task");
  U0 (*stop)();
  stop=SdFun("SshStop");
  if (!on || !stop) return;
  if (!*on) return;
  SdStep("the SSH server stops");
  if (down) *down=TRUE;
  (*stop)();
  CatPrint(sd_done,", SSH stopped");
  if (cur && task) {
    end=cnts.jiffies+SD_MS_SSH;
    if (*cur) was=TRUE;
    while (*cur && *task!=sd_asker && cnts.jiffies<end) Sleep(20);
    if (*cur && *task!=sd_asker) SdSkip("an SSH session that is busy");
    else if (was) Sleep(SD_MS_SSH_OUT);	//Its last line is handed to the network: let it leave
  }
}

U0 SdDatabases()
{//A database closes when its window's task ends (Sql/SqlShell.HC, SqlTaskEnd). What is open now
//belongs to a task that didn't end. SQLite wrote each finished change to the disk already.
  I64 *shells=SdVar("sql_shells");
  if (shells) {
    if (*shells) SdSkip("a database that is still open");
  }
}

//------------------------------- the disks

class CSdDisk
{
  CBlkDev *bd;
  I64	state;	//0: waits for the disk. 1: writing. 2: done. 3: failed
  Bool	sync_only,pad[7];
};
CSdDisk sd_disk[BLKDEVS_NUM];

U0 SdDiskTask(CSdDisk *d)
{//One disk: what is held back is written, then the disk empties its own cache. In a task of its
//own, so that a disk that doesn't answer can be left behind.
  CBlkDev *bd=d->bd;
  CDrv *dv;
  I64 i;
  Bool ok=TRUE,unlock=FALSE;
  Bool (*sync)(CBlkDev *bd,Bool eject);
  U0 (*clean)(CDrv *dv,I64 fat_sel);
  sync=SdKernel("DiskSync");
  clean=SdKernel("DrvFATBlkClean");
  try {
    if (!d->sync_only) {
      unlock=BlkDevLock(bd);
      d->state=1;
      for (i=0;i<DRVS_NUM;i++) {
	dv=&blkdev.drvs[i];
	if (dv->dv_signature==DRV_SIGNATURE_VAL && dv->bd==bd && clean) {
	  if (Bt(&dv->fat_blk_dirty,0)) {
	    (*clean)(dv,3);
	    BlkDevLock(bd);	//A write inside can give the lock back
	  }
	}
      }
    }
    d->state=1;
    if (sync) ok=(*sync)(bd,FALSE);
  } catch {
    Fs->catch_except=TRUE;
    ok=FALSE;
  }
  if (unlock)
    try
      BlkDevUnlock(bd);
    catch
      Fs->catch_except=TRUE;
  if (ok) d->state=2;
  else d->state=3;
}

U0 SdDisks(Bool sync_only)
{//Every disk in turn, SD_MS_DISK each and SD_MS_DISKS together
  I64 i,end,all=cnts.jiffies+SD_MS_DISKS,n=0;
  CBlkDev *bd;
  CSdDisk *d;
  U8 st[64];
  if (!sync_only) CatPrint(sd_done,", disks written out:");
  for (i=0;i<BLKDEVS_NUM;i++) {
    bd=&blkdev.blkdevs[i];
    d=&sd_disk[i];
    if (SdBdUse(bd) && !(sync_only && d->state!=2)) {
      d->bd=bd;
      d->state=0;
      d->sync_only=sync_only;
      if (!sync_only) {
	StrPrint(st,"disk %C is written out",bd->first_drv_let);
	SdStep(st);
      }
      Spawn(&SdDiskTask,d,"ShutDown disk");
      end=MinI64(all,cnts.jiffies+SD_MS_DISK);
      while (d->state<2 && cnts.jiffies<end) Sleep(5);
      if (d->state!=2) {
	if (d->state==3) StrPrint(st,"disk %C: its cache couldn't be emptied",bd->first_drv_let);
	else if (d->state==1) StrPrint(st,"disk %C doesn't answer",bd->first_drv_let);
	else StrPrint(st,"disk %C is busy",bd->first_drv_let);
	if (sync_only) {	//The log has stopped: only the box can say it
	  if (StrLen(sd_skip)+StrLen(st)+3<sizeof(sd_skip)) {
	    if (*sd_skip) CatPrint(sd_skip,", ");
	    CatPrint(sd_skip,"%s",st);
	  }
	} else
	  SdSkip(st);
      } else {
	n++;
	if (!sync_only && StrLen(sd_done)<150) CatPrint(sd_done," %C",bd->first_drv_let);
      }
    }
  }
  if (!sync_only && !n) CatPrint(sd_done," none");
}

U0 SdEnd()
{//The last step. Never comes back
  U0 (*now)();
  now=SdKernel("RebootNow");
  if (sd_how==SD_RESTART) {
    if (now) (*now)();
    Reboot;	//An older kernel: its Reboot is the bare reset
  }
  PowerOff;
  //Still on: this computer can't be switched off from here
  sd_state=SDS_SAFE;
  if (sd_ui) gr.fp_draw_ms=NULL;
  else AdamLog("\nIt's now safe to turn off your computer.\n");
  while (TRUE) Sleep(1000);
}

U0 SdDown()
{//Steps 3 to 5. Each in its own try: a fault in one must not keep the computer on
  I64 t0=cnts.jiffies;
  sd_state=SDS_DOWN;
  *sd_skip=0;
  *sd_done=0;
  LogPut(LP_START,LL_NOTE,"Shutdown begins: %s",SdWord);
  try SdPrograms;
  catch {Fs->catch_except=TRUE; SdSkip("ending the programs (a fault)");}
  try SdNetwork;
  catch {Fs->catch_except=TRUE; SdSkip("stopping the network services (a fault)");}
  try SdDatabases;
  catch Fs->catch_except=TRUE;
  try SdDisks(FALSE);
  catch {Fs->catch_except=TRUE; SdSkip("writing out the disks (a fault)");}
  if (*sd_skip) LogPut(LP_START,LL_WARNING,"Shutdown steps: %s; %d ms; skipped: %s",sd_done,cnts.jiffies-t0,sd_skip);
  else LogPut(LP_START,LL_NOTE,"Shutdown steps: %s; %d ms; nothing skipped",sd_done,cnts.jiffies-t0);
  StrCpy(sd_step,"the log stops");
  LogStop;	//Its line "Clean stop", and the start after this one knows. 3 s at most
  StrCpy(sd_step,"the disks are closed");
  try {
    SdLockAll(SD_MS_HOLD,FALSE);	//From here nothing is written by anybody
    SdDisks(TRUE);
  } catch
    Fs->catch_except=TRUE;
  if (sd_how==SD_RESTART) StrCpy(sd_step,"restarting");
  else StrCpy(sd_step,"switching off");
  if (sd_ui && *sd_skip) Sleep(1500);	//Long enough to read what was skipped
  SdEnd;
}

U0 SdTask(I64)
{
  I64 go=1;
  Bool box;
  try {
    LogPut(LP_START,LL_NOTE,"%s asked for by %s, wait %d s",SdWord,sd_who,sd_secs);
    sd_blocked=FALSE;
    sd_block_n=0;
    if (SdDesk) {
      if (sd_secs>0 || sd_person) {
	SdUiOn;
	SdUnsaved;
	sd_blocked=sd_block_n>0;
      }
      box=sd_secs>0 || sd_blocked;
      if (box) {
	sd_state=SDS_BOX;
	go=SdBoxRun;
	if (go && sd_blocked)
	  LogPut(LP_START,LL_WARNING,"Shutdown: going on with unsaved text in %d windows",sd_block_n+sd_block_more);
      }
      if (go) SdUiOn;	//The steps show in the box, also without a wait
    } else if (sd_secs>0)
      LogPut(LP_START,LL_DETAIL,"Shutdown: nobody is at a desktop, no wait");
    if (!sd_blocked) {
      SdUnsaved;	//Nobody was asked: it is at least in the log
      if (sd_block_n)
	LogPut(LP_START,LL_WARNING,"Shutdown: unsaved text in %d windows, first: %s",sd_block_n+sd_block_more,sd_block[0]);
    }
  } catch {
    Fs->catch_except=TRUE;
    go=1;
  }
  if (!go) {
    LogPut(LP_START,LL_NOTE,"%s cancelled at the desktop",SdWord);
    SdUiOff;
    sd_state=SDS_IDLE;
    sd_count++;
    sd_task=NULL;
    LBtr(&sd_busy,0);
    return;
  }
  sd_state=SDS_DOWN;
  SdDown;
}

public Bool ShutDown(I64 how=SD_OFF,I64 secs=-1,U8 *who=NULL)
{//Switch off (SD_OFF) or restart (SD_RESTART), the orderly way. secs: how long the box at the
//desktop waits for Cancel, -1: as set in the Control Panel, 0: no wait. who: for the log.
//Add SDF_PERSON to how when a person asked at this computer and secs is 0.
//It comes back only when the person cancelled (FALSE). A second call while one runs waits with it.
  I64 i,n;
  if (IsDbgMode || !(GetRFlags&RFLAGG_NORMAL)) return FALSE;
  if (Fs==sd_task) return FALSE;
  if (LBts(&sd_busy,0)) {
    if (Fs==sys_winmgr_task || Fs==sd_old_task && sd_ui) return FALSE;
    n=sd_count;
    while (Bt(&sd_busy,0) && n==sd_count) Sleep(50);
    return FALSE;
  }
  sd_how=how&SD_HOW;
  if (sd_how!=SD_RESTART) sd_how=SD_OFF;
  sd_person=ToBool(how&SDF_PERSON);
  if (secs<0) secs=SdSet("shut_secs",5,0,30);
  sd_secs=ClampI64(secs,0,30);
  if (!who) who=Fs->task_name;
  MemSet(sd_who,0,sizeof(sd_who));
  n=MinI64(sizeof(sd_who)-1,StrLen(who));
  MemCpy(sd_who,who,n);
  for (i=0;i<n;i++)
    if (sd_who[i]<32 || sd_who[i]>126) sd_who[i]=' ';
  sd_asker=Fs;
  sd_asker_num=Fs->task_num;
  sd_state=SDS_IDLE;
  n=sd_count;
  if (Gs->num) sd_task=Spawn(&SdTask,NULL,"ShutDown",0);	//Beside the window manager
  else sd_task=Spawn(&SdTask,NULL,"ShutDown");
  if (Fs==sys_winmgr_task) return FALSE;	//It draws the box: it can't wait for it
  while (Bt(&sd_busy,0) && n==sd_count) Sleep(50);
  return FALSE;
}

Bool SdReboot()
{//From the kernel's Reboot: everything that calls it takes the orderly way, without a wait.
//TRUE: the shutdown runs, and this task has to go on working for it. Else it never comes back.
  U8 who[64];
  I64 *ran=SdVar("ssh_run_at");
  U8 **cap=SdVar("ssh_cap");
  CTask **ssh=SdVar("ssh_task");
  Bool is_ssh=FALSE;
  if (ssh) {
    if (*ssh==Fs) is_ssh=TRUE;
  }
  if (cap) {
    if (*cap) is_ssh=TRUE;
  }
  if (ran) {
    if (*ran && cnts.jiffies-*ran<3000) is_ssh=TRUE;	//Spawn(&Reboot,..), sent a moment ago
  }
  MemSet(who,0,64);
  if (is_ssh) StrPrint(who,"SSH (task ");
  else StrPrint(who,"a program (task ");
  MemCpy(who+StrLen(who),Fs->task_name,30);
  CatPrint(who,")");
  while (TRUE) {
    ShutDown(SD_RESTART,0,who);
    if (Fs==sys_winmgr_task || Fs==sd_task) return TRUE;
    Sleep(200);	//Somebody cancelled another shutdown that this one waited with: ask again
  }
}

//------------------------------- Ctrl-Alt-Del, the power button, the dark screen

I64 sd_idle_at=0,sd_idle_x=0,sd_idle_y=0,sd_idle_key=0;
Bool sd_dark=FALSE;
U0 (*sd_old_final)(CDC *dc)=NULL;
CTask *sd_watch=NULL;

U0 SdFinal(CDC *dc)
{//The last step of each picture. Nobody touched the computer for the time set: all black
  if (sd_dark && sd_state==SDS_IDLE) {
    dc->color=BLACK;
    GrRect(dc,0,0,GR_WIDTH,GR_HEIGHT);
    return;
  }
  if (sd_old_final) (*sd_old_final)(dc);
}

U0 SdButton()
{//A short press of the power button, by the setting "power_button": 0 off, 1 restart, 2 ask, 3 nothing
  I64 what=SdSet("power_button",0,0,3);
  Bool *ask=SdVar("cdShut");
  I64 *sel=SdVar("sdSel");
  LogPut(LP_START,LL_DETAIL,"The power button was pressed");
  if (what==3) return;
  if (what==2 && ask && sel && SdDesk) {	//The Start menu's own question
    *sel=0;
    *ask=TRUE;
    return;
  }
  if (what==1) ShutDown(SD_RESTART,-1,"the power button");
  else ShutDown(SD_OFF,-1,"the power button");
}

U0 SdWatchTask(I64)
{//Five times a second: was Ctrl-Alt-Del pressed, or the power button? And how long has nobody
//touched anything?
  I64 *key=SdKernel("shut_key"),min,i;
  Bool btn=FALSE,tried=FALSE,moved;
  for (i=0;i<100 && !desktop_drawn;i++) Sleep(200);	//The settings are loaded by then
  Sleep(1000);
  sd_idle_at=cnts.jiffies;
  while (TRUE) {
    Sleep(200);
    try {
      //The power button. Safe mode leaves ACPI alone until something is switched off, and so
      //does the setting "do nothing": the way to keep CalicOS from the power hardware
      if (!tried && sys_boot_blk!=3) {
	if (SdSet("power_button",0,0,3)!=3) {
	  tried=TRUE;
	  btn=PowerButtonOn;
	  LogPut(LP_START,LL_DETAIL,"Power: %s, button watched: %d",acpi.how,btn);
	}
      }
      if (key) {
	if (Bt(key,0) && !Bt(&sd_busy,0)) {
	  ShutDown(SD_RESTART,-1,"Ctrl-Alt-Del");
	  LBtr(key,0);	//Cancelled: the next press asks again
	}
      }
      if (btn) {
	if (PowerButton && !Bt(&sd_busy,0)) SdButton;
      }
      moved=ms.pos.x!=sd_idle_x || ms.pos.y!=sd_idle_y || ms.lb || ms.rb ||
	    kbd.timestamp!=sd_idle_key;
      if (moved) {
	sd_idle_x=ms.pos.x;
	sd_idle_y=ms.pos.y;
	sd_idle_key=kbd.timestamp;
	sd_idle_at=cnts.jiffies;
	sd_dark=FALSE;
      } else {
	min=SdSet("blank_minutes",0,0,120);
	if (min && cnts.jiffies-sd_idle_at>=min*60000) sd_dark=TRUE;
      }
    } catch
      Fs->catch_except=TRUE;
  }
}

U0 SdInit()
{//Reboot comes through here from now on, if this kernel knows how (a build's first stage runs
//on an older one)
  U8 **fp=SdKernel("shut_fp"),**gate=SdKernel("fs_gate");
  if (fp && SdKernel("RebootNow")) {
    *fp=&SdReboot;
    if (gate) *gate=&SdGate;
    sd_old_final=gr.fp_final_scrn_update;
    gr.fp_final_scrn_update=&SdFinal;
    sd_watch=Spawn(&SdWatchTask,NULL,"Power");
  }
}
SdInit;

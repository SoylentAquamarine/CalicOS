//This is executed by the Adam task at boot.
//See $LK,"Adam Start-up",A="FF:::/System/Kernel/KMain.HC,\"StartOS"$.

#help_index "Compiler/Directive"
public extern I8i Option(I64i num,I8i val);
Option(0,0); //(0,0)=EchoOff   (0,1)=EchoOn

#include "/System/Kernel/KernelA.HH"
#include "/System/Compiler/CompilerA.HH"
#include "/System/Kernel/KernelB.HH"
#include "/System/Kernel/KernelC.HH"
#include "/System/Compiler/CompilerB.HH"

Option(OPTf_WARN_PAREN,ON);
Option(OPTf_WARN_DUP_TYPES,ON);
HashTablePurge(adam_task->hash_table);

#include "/System/Adam/MakeAdam"

//Dbg("Type 'G;'");
DocTermNew;
WinVert(2,10);

sys_winmgr_task=Spawn(&WinMgrTask,NULL,"Window Mgr");
Fs->win_inhibit=WIG_TASK_DFT-WIF_SELF_BORDER
	-WIF_SELF_GRAB_SCROLL-WIF_SELF_CTRLS;
LBts(&Fs->display_flags,DISPLAYf_CHILDREN_NOT_ON_TOP);
LBts(&Fs->display_flags,DISPLAYf_SHOW);
RegInit;
LBts(&sys_run_level,RLf_REGISTRY);
if (!ins_reg.registered)
  InsUnreg;

WallPaperInit;

if (DrvIsWritable)
  try
    DirMk("/Temp"); //Good to have a Tmp
  catch
    Fs->catch_except=TRUE;	//The disk can't be written. Start without

Option(OPTf_WARN_PAREN,OFF);
Option(OPTf_WARN_DUP_TYPES,OFF);
LBts(&sys_run_level,RLf_HOME);

#help_index ""
#include "~/MakeHome"

//The offline build (tools/build.sh) puts its in-system steps here for one start-up.
if (FileFind("::/Temp/SelfBuild.HC"))
  ExeFile("::/Temp/SelfBuild.HC");

//After this file, the Adam task enters $LK,"server mode",A="HI:Job"$.

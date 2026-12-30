//Run.HC - the in-system part of tools/tests/sqlite/vm.sh, which copies it to
//C:/Temp/SelfBuild.HC; StartOS.HC runs it at start-up. It runs C:/Temp/Job.HC in a terminal of
//its own, saves the terminal's text to C:/Temp/Job.DD and reports on COM1. Same way as
//tools/SelfBuild.HC.

I64 sq_done=0;

U0 SqSerial(U8 *fmt,...)
{//Text to COM1; QEMU writes it to a file vm.sh reads. Jobs may call it too.
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*s=b;
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
  Free(b);
}

U0 SqDone()
{//Typed by us after the job. Runs even if the job didn't compile.
  sq_done=1;
}

U0 SqTitle(CTask *t)
{//Give a terminal a title that never changes. Needed: a command line shorter than 10
  //characters puts its newline in the window's title, and the desktop's taskbar (CDTaskBtns,
  //System/Desktop/Classic.HC) then draws outside its font and hangs the whole system.
  Sleep(500);			//Let the terminal reach its prompt
  t->title_src=TTS_LOCKED_CONST;
  StrCpy(t->task_title,"Job");
}

U0 SqRun(I64)
{
  CTask *t;
  U8 *log;
  I64 size;
  Sleep(2000);			//Let start-up finish
  SqSerial("SQ-START\n");
  t=User;
  SqTitle(t);
  XTalk(t,"#include \"C:/Temp/Job.HC\";\n");
  //SqDone is typed only once the terminal is back at its prompt: after a compile error it
  //throws away whatever was typed ahead.
  Sleep(1000);
  TaskWait(t,TRUE);
  XTalk(t,"SqDone;\n");
  //No time limit here: vm.sh has it, and takes a screenshot.
  while (!sq_done && TaskValidate(t))
    Sleep(100);
  Sleep(500);			//Let the terminal finish printing
  if (TaskValidate(t) && DocPut(t)) {
    log=DocSave(DocPut(t),&size);
    FileWrite("C:/Temp/Job.DD",log,size);
    Free(log);
  }
  if (TaskValidate(t))
    Kill(t);
  Sleep(1000);
  SqSerial("SQ-DONE %d\n",sq_done);
}

Spawn(&SqRun,NULL,"Job runner");;

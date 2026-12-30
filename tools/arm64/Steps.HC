//Steps.HC - the in-system part of tools/arm64/run.sh, which copies it to C:/Temp/SelfBuild.HC
//with A64_STEP set. StartOS.HC runs it at start-up. Step 1 compiles the compiler. Step 2, with
//that compiler running, makes the ARM64 programs and the x86-64 half of the language test.

#define AS_LIMIT	(1200-900*(A64_STEP-1))	//Tenths of a second: 120 s, then 30 s

I64 as_step=0;

U0 AsSerial(U8 *fmt,...)
{//Text to COM1; QEMU writes it to a file run.sh reads.
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*s=b;
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
  Free(b);
}

U0 AsDone(I64 k)
{//Called by the terminal at the end of its typed input.
  as_step=k;
}

Bool AsRun(U8 *cmds,I64 k,U8 *out)
{//Type commands in a terminal of its own. Its text goes to COM1. out: the file they make.
  CTask *t=User;
  U8 *cmd=MStrPrint("%sAsDone(%d);\n",cmds,k),*log;
  I64 n=0;
  Del(out);
  XTalk(t,cmd);
  Free(cmd);
  while (as_step!=k && n++<AS_LIMIT)	//An error drops the rest of the typed input.
    Sleep(100);
  Sleep(300);
  if (TaskValidate(t) && DocPut(t)) {
    log=DocSave(DocPut(t));
    AsSerial("%s\n",log);
    Free(log);
  }
  if (TaskValidate(t))
    Kill(t);
  AsSerial("ARM64-STEP %s %d\n",out,as_step==k && FileFind(out));
  return as_step==k && FileFind(out);
}

U0 ArmSteps(I64)
{
  I64 n=0;
  Sleep(2000);
  if (A64_STEP==1) {
    AsRun("Cd(\"C:/System/Compiler\");\nCmp(\"Compiler\",\"C:/Temp/Compiler\",\"C:/Temp/CompilerNew.BIN\");\n",
	  1,"C:/Temp/CompilerNew.BIN");
  } else {
    n+=AsRun("A64Compile(\"C:/System/Arch/Arm64/Hello\",\"C:/Temp/Hello.IMG\");\n",1,"C:/Temp/Hello.IMG");
    n+=AsRun("A64Compile(\"C:/System/Arch/Arm64/LangArm\",\"C:/Temp/LangArm.IMG\");\n",2,"C:/Temp/LangArm.IMG");
    n+=AsRun("A64Compile(\"C:/System/Arch/Arm64/SysTest\",\"C:/Temp/SysTest.IMG\");\n",4,"C:/Temp/SysTest.IMG");
    n+=AsRun("#include \"C:/System/Arch/Arm64/LangX86\"\n",3,"C:/Temp/LangX86.TXT");
  }
  Sleep(1500);
  AsSerial("ARM64-END %d\n",n);
}

Spawn(&ArmSteps,,"ARM64 steps");;

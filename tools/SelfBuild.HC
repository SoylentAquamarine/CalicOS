//SelfBuild.HC - the in-system part of the offline build (tools/build.sh). The build copies
//this file to C:/Temp/SelfBuild.HC; StartOS.HC runs it at start-up. It recompiles the compiler
//and both kernels from the source on the disk with TempleOS's own installer (BootHDIns: C the
//standard kernel, D the safe one), installs the boot menu (BootMHDIns), keeps each terminal's
//text in C:/Logs, reports on COM1 for the build computer, and deletes itself.

I64 sb_step=0;

U0 SbSerial(U8 *fmt,...)
{//Text to COM1; QEMU writes it to a file the build reads.
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*s=b;
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
  Free(b);
}

U0 SbDone(I64 k)
{//Called by the terminal at the end of its typed input.
  sb_step=k;
}

Bool SbInstall(U8 drv,U8 *answers,I64 k)
{//BootHDIns(drv) in a terminal of its own, answering the kernel's questions.
  CTask *t;
  U8 *cmd,*log,kern[32];
  I64 n=0,size;
  StrPrint(kern,"%C:/Kernel.BIN.C",drv);
  Del(kern);
  t=User;
  cmd=MStrPrint("BootHDIns('%C');\n%sSbDone(%d);\n",drv,answers,k);
  XTalk(t,cmd);
  Free(cmd);
  while (sb_step!=k && n++<6000) {	//At most 10 minutes
    Sleep(100);
    if (!(n%300))
      SbSerial("SELFBUILD-WAIT %C %d s\n",drv,n/10);
  }
  Sleep(500);
  StrPrint(kern,"C:/Logs/SelfBuild%C.DD",drv);
  if (TaskValidate(t) && DocPut(t)) {//The terminal's text, as a file (DocWrite would ask)
    log=DocSave(DocPut(t),&size);
    FileWrite(kern,log,size);
    Free(log);
  }
  if (TaskValidate(t))
    Kill(t);
  StrPrint(kern,"%C:/Kernel.BIN.C",drv);
  return sb_step==k && FileFind(kern);
}

U0 SelfBuild(I64)
{
  Bool c,d,m=FALSE;
  Sleep(3000);
  DirMk("C:/Logs");
  SbSerial("SELFBUILD-START\n");
  //SSH keys, if the build has them: it can't make etc itself (see tools/build.sh).
  if (FileFind("C:/Temp/SshKeys.HC")) {
    DirMk("C:/etc"); DirMk("C:/etc/ssh"); DirMk("D:/etc"); DirMk("D:/etc/ssh");
    Copy("C:/Temp/SshKeys.HC","C:/etc/ssh/Keys.HC");
    Copy("C:/Temp/SshKeys.HC","D:/etc/ssh/Keys.HC");
    Del("C:/Temp/SshKeys.HC");
    SbSerial("SELFBUILD-KEYS %d\n",FileFind("C:/etc/ssh/Keys.HC"));
  }
  //Kernel set-up answers: boot drive (current), RAM drive B (MAlloc, 0x20000 blocks), no other
  //mounts (CalicOS's own driver mounts SATA, NVMe and USB disks at start-up), disk cache
  //(default), options (C: none; D: safe mode, text and one CPU).
  c=SbInstall('C',"\nB\n0x20000\n\n\n\n",1);
  SbSerial("SELFBUILD-C %d\n",c);
  d=SbInstall('D',"\nB\n0x20000\n\n\nTextMode\nNoMP\n\n",2);
  SbSerial("SELFBUILD-D %d\n",d);
  if (c && d)
    m=BootMHDIns('C');
  SbSerial("SELFBUILD-MBR %d\n",m);
  Del("C:/Temp/SelfBuild.HC");
  Sleep(2000);
  SbSerial("SELFBUILD-DONE %d\n",c && d && m);
}

Spawn(&SelfBuild,NULL,"Self build");

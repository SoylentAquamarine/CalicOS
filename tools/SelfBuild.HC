//SelfBuild.HC - the in-system part of the offline build (tools/build.sh). The build copies
//this file to C:/Temp/SelfBuild.HC; StartOS.HC runs it at start-up. It recompiles the compiler
//and both kernels from the source on the disk with CalicOS's own installer (BootHDIns: C the
//standard kernel, D the safe one), installs the boot menu (BootMHDIns) and compiles the UEFI
//loader to C:/Temp/BOOTX64.EFI, where tools/build.sh takes it. It keeps each terminal's text in
//C:/Logs, reports on COM1 for the build computer, and deletes itself.
//The running compiler does all this, so stage 1 compiles everything with bootstrap/'s compiler.

#define SB_LOADER	"C:/Temp/BOOTX64.EFI"

I64 sb_step=0,sb_ldr=1;	//sb_ldr: EfiCompile's result, 0 is good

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

U0 SbLoaderDone(I64 result)
{//On the same line as EfiCompile: a compile error makes the terminal forget the lines after it.
  sb_ldr=result;
  SbDone(3);
}

Bool SbRun(U8 *cmd,U8 *name,I64 k)
{//Type CMD, which calls SbDone(K) at its end, in a terminal. FALSE if it didn't get that far.
  CTask *t=User;
  U8 *log,file[64];
  I64 n=0,size;
  XTalk(t,cmd);
  while (sb_step!=k && n++<6000) {	//At most 10 minutes
    Sleep(100);
    if (!(n%300))
      SbSerial("SELFBUILD-WAIT %s %d s\n",name,n/10);
  }
  Sleep(500);
  StrPrint(file,"C:/Logs/SelfBuild%s.DD",name);
  if (TaskValidate(t) && DocPut(t)) {//The terminal's text, as a file (DocWrite would ask)
    log=DocSave(DocPut(t),&size);
    FileWrite(file,log,size);
    Free(log);
  }
  if (TaskValidate(t))
    Kill(t);
  return sb_step==k;
}

Bool SbInstall(U8 drv,U8 *answers,I64 k)
{//BootHDIns(drv) in a terminal of its own, answering the kernel's questions.
  U8 *cmd,kern[32],name[8];
  Bool ok;
  StrPrint(kern,"%C:/Kernel.BIN.C",drv);
  Del(kern);
  StrPrint(name,"%C",drv);
  cmd=MStrPrint("BootHDIns('%C');\n%sSbDone(%d);\n",drv,answers,k);
  ok=SbRun(cmd,name,k);
  Free(cmd);
  return ok && FileFind(kern);
}

I64 SbCrc(U8 *b,I64 n)
{//CRC-32 as zlib has it: the build computer checks that it reads the same file.
  I64 i,j,c=0xFFFFFFFF;
  for (i=0;i<n;i++) {
    c^=b[i];
    for (j=0;j<8;j++)
      if (c&1)
        c=(c>>1)^0xEDB88320;
      else
        c>>=1;
  }
  return c^0xFFFFFFFF;
}

Bool SbLoader()
{//Compile the UEFI loader and report its size and CRC. An old file must not pass for the new one.
  U8 *b=NULL;
  I64 size=0,crc=0;
  Bool ok=FALSE;
  sb_ldr=1;
  if (FileFind(SB_LOADER))
    Del(SB_LOADER);
  if (FileFind(SB_LOADER))
    SbSerial("SELFBUILD-NOTE the old loader can't be deleted\n");
  else if (SbRun("SbLoaderDone(EfiCompile(\"C:/System/Boot/UEFI/Loader.HC\",\"C:/Temp/BOOTX64.EFI\",\"efi_main\"));\n",
        "Loader",3) && !sb_ldr && FileFind(SB_LOADER))
    b=FileRead(SB_LOADER,&size);
  if (b) {
    crc=SbCrc(b,size);
    Free(b);
    ok=size>0;
  }
  SbSerial("SELFBUILD-LOADER %d %d %08X\n",ok,size,crc);
  return ok;
}

U0 SelfBuild(I64)
{
  Bool c,d,m=FALSE,l=FALSE;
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
  if (m)
    l=SbLoader;
  Del("C:/Temp/SelfBuild.HC");
  Sleep(2000);
  SbSerial("SELFBUILD-DONE %d\n",c && d && m && l);
}

Spawn(&SelfBuild,NULL,"Self build");

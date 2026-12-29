OnceExe;
//The settings moved from C:/Home to ::/etc on 28 Dec 2026 (docs/FILE-LAYOUT.md). A machine
//updated from an older system still has them in the old place: copy each over once, before
//anything reads it. The old files stay where they are, as a spare.
U0 OnceMoveSetting(U8 *old,U8 *new)
{
  if (FileFind(old) && !FileFind(new))
    Copy(old,new);
}
DirMk("::/etc");
DirMk("::/etc/ssh");
DirMk("::/Logs");
OnceMoveSetting("::/Home/FwRules.TXT","::/etc/Firewall.TXT");
OnceMoveSetting("::/Home/NetCfg.TXT","::/etc/Network.TXT");
OnceMoveSetting("::/Home/Settings.TXT","::/etc/Settings.TXT");
OnceMoveSetting("::/Home/Ssh/Keys.HC","::/etc/ssh/Keys.HC");
//Kernel USB/NVMe reports, callable at the prompt.
Adam("public extern U0 UsbRep();public extern U0 NVKRep();"
      "public extern U8 *UsbLogTxt();public extern I64 UsbLet();"
      "public extern U0 SysLog(U8 *fmt,...);public extern U8 *SysLogTxt();"); //System log

try {
  Adam("ExeFile(\"::/System/StartUp/BootLog.HC\");");
  Adam("boot_once_task=0x%X;",Fs);
} catch
  Fs->catch_except=TRUE;
//Boot menu digit, passed by BootMHD2/BootHD in sys_boot_blk.
switch (sys_boot_blk) {
  case 2:
    "\nCommand line mode. Drivers are not loaded.\n"
	  "Type Help; for help.\n";
    break;
  case 3:
    "\nSAFE MODE: text screen, 1 CPU, 128 MB, no NVMe, no drivers.\n";
    break;
  default:
    //The start-up screen (BootLogoDraw, HomeSys.HC) covers this window. SHIFT held shows the
    //messages instead, and so does anything going wrong.
    if (Bt(kbd.down_bitmap,SC_SHIFT))
      Fs->draw_it=NULL;
    Adam("#include \"::/System/Drivers/MakeDrivers\";"
	  "#include \"::/System/Network/MakeNetAll\";");
    try
      Adam("ExeFile(\"::/System/StartUp/NetBoot.HC\");");
    catch
      Fs->catch_except=TRUE;
    //Ring 3 programs and the task manager (docs/PROTECTION.md). After the drivers and the
    //network: it puts a stub in front of every interrupt vector already set.
    try
      Adam("#include \"::/System/Ring3/R3\";#include \"::/System/Ring3/TaskMgr\";R3Init;");
    catch
      Fs->catch_except=TRUE;
    //USB hot-plug: a stick plugged in gets a drive letter, one pulled out loses it.
    try
      Spawn(&UsbWatch,NULL,"USB");
    catch
      Fs->catch_except=TRUE;
    try
      ExeFile("::/System/Desktop/Classic.HC");
    catch {
      Fs->draw_it=NULL;
      "\nThe desktop couldn't start. This is a terminal: type Help; for help.\n";
      PutExcept;
      Fs->catch_except=TRUE;
    }
    Fs->draw_it=NULL;	//The desktop was closed: show the terminal
}

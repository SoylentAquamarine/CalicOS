OnceExe;
//Kernel USB/NVMe reports, callable at the prompt.
Adam("public extern U0 UsbRep();public extern U0 NVKRep();"
      "public extern U8 *UsbLogTxt();public extern I64 UsbLet();");

try {
  Adam("ExeFile(\"%s/BootLog.HC\");",blkdev.home_dir);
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
    Adam("#include \"C:/Home/Drivers/MakeDrivers\";"
	  "#include \"C:/Home/Net/MakeNetAll\";");
    try
      Adam("ExeFile(\"%s/NetBoot.HC\");",blkdev.home_dir);
    catch
      Fs->catch_except=TRUE;
    try
      ExeFile("~/Classic.HC");
    catch {
      Fs->draw_it=NULL;
      "\nThe desktop couldn't start. This is a terminal: type Help; for help.\n";
      PutExcept;
      Fs->catch_except=TRUE;
    }
    Fs->draw_it=NULL;	//The desktop was closed: show the terminal
}

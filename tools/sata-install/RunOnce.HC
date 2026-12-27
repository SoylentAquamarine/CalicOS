//RunOnce.HC - put TempleOS on this laptop's only SATA disk. ERASES THAT DISK.
//Copy it, with tools/nvme-install/NvInstall.HC, to C:/Home on the stick; boot the laptop from
//the stick. BootLog.HC runs it once (renamed RunOnce.DONE first). Progress: the "RunOnce:" line
//of BootLog.TXT on the stick, and a window at the end. Then boot from the disk.

#include "C:/Home/NvInstall.HC"

boot_run_msg=nvi_msg;
SataRelayout;

U0 RunOnceWatch(I64 dummy=0)
{//Say how it ended, on screen: the laptop has no network to ask.
  no_warn dummy;
  Sleep(2000);
  while (nvi_busy)
    Sleep(1000);
  PopUpOk(nvi_msg);
}
Spawn(&RunOnceWatch,NULL,"RunOnceWatch");

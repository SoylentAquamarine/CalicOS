//Copy to the stick as C:/Home/RunOnce.HC: at the next boot from the stick, BootLog.HC runs it
//once. It erases the only SATA disk and installs CalicOS as one 20 GB EFI partition
//(MacInstall.HC), then shows the result.
#include "C:/Home/NvInstall.HC"
#include "C:/Home/MacInstall.HC"
boot_run_msg=nvi_msg;
MacInstall;
U0 RunOnceWatch(I64 dummy=0){ no_warn dummy; Sleep(2000); while (nvi_busy) Sleep(1000); PopUpOk(nvi_msg); }
Spawn(&RunOnceWatch,NULL,"RunOnceWatch");

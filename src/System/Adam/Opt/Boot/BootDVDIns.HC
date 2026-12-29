//See $LK,"Install Documentation",A="FI:::/System/Help/Install.DD"$.
//Study my account examples: $LK,"Cfg Strs",A="FL:::/Programs/Examples/AcctExample/CalicOS/CalicOSCfg.HC,1"$, $LK,"Update Funs",A="FL:::/Programs/Examples/AcctExample/CalicOS/CalicOSDistro.HC,1"$

#include "BootDVD"
#include "DskISORedSea"

#help_index "Install"

#define KERNEL_BIN_C	"Kernel.BIN.C"
#define BOOT_DIR	"/0000Boot"
#define BOOT_DIR_KERNEL_BIN_C	BOOT_DIR "/0000" KERNEL_BIN_C

U0 MakeAll()
{
  if (Cmp("/System/Compiler/Compiler","Compiler",,':'))
    throw;
  if (Cmp("/System/Kernel/Kernel","Kernel",,':'))
    throw;
}

public U0 BootDVDIns(U8 drv_let=0)
{//See $LK,"::/System/Install/DoDistro.HC"$.
  try {
    if (!Drv(drv_let))
      throw;
    MakeAll;
    Move("/System/Kernel/Kernel.BIN.Z",BOOT_DIR_KERNEL_BIN_C);
  } catch {
    PutExcept;
    Beep;
  }
}

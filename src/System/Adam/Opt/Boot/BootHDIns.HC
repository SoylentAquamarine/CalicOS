//See $LK,"Install Documentation",A="FI:::/System/Help/Install.DD"$.
//Study my account examples: $LK,"Cfg Strs",A="FL:::/Programs/Examples/AcctExample/CalicOS/CalicOSCfg.HC,1"$, $LK,"Update Funs",A="FL:::/Programs/Examples/AcctExample/CalicOS/CalicOSDistro.HC,1"$

#include "BootHD"
#include "::/System/Boot/BootPath"

#help_index "Install"

#define KERNEL_BIN_C	"Kernel.BIN.C"

U0 MakeAll()
{
  if (Cmp("/System/Compiler/Compiler","Compiler",,':'))
    throw;
  if (Cmp("/System/Kernel/Kernel","Kernel",,':'))
    throw;
}

public U0 BootHDIns(U8 drv_let=0)
{//$LK,"MakeAll",A="MN:MakeAll"$ and install new boot-loader.
  CDrv *dv;
  U8 path[32];
  CFAT32Boot br;
  CDirEntry de;
  I64 i;
  try {
    if (!Drv(drv_let))
      throw;
    dv=Fs->cur_dv;
    MakeAll;
    switch (dv->bd->type) { //Callback disks can occupy ISO letters.
      case BDT_RAM:
      case BDT_ATA:
      case 6:	//BDT_NVME (defined in the kernel, not visible here): CalicOS's AHCI, NVMe and USB disks (Kernel/BlkDev/DskBlkDev.HC)
	BootFilePath(path,Drv2Let(dv),KERNEL_BIN_C);
	if (!Move("/System/Kernel/Kernel.BIN.Z",path) ||
	      FileFind("/System/Kernel/Kernel.BIN.Z") || !FileFind(path,&de,FUF_JUST_FILES))
	  "Could not move Kernel.BIN.C\n";
	else {
	  Free(de.full_name);
	  "Modifying partition boot record.\n";
	  BlkRead(dv,&br,dv->drv_offset,1);
	  br.jump_and_nop[0]=OC_JMP_REL8;
	  br.jump_and_nop[1]=offset(CFAT32Boot.code)-2;
#assert offset(CFAT32Boot.code)>=offset(CRedSeaBoot.code)
	  br.jump_and_nop[2]=OC_NOP;
	  *BHD_BLK_CNT(U16 *)=(de.size+BLK_SIZE-1)>>BLK_SIZE_BITS;
	  *BHD_DAP_BLK(I64 *)=Clus2Blk(dv,de.clus);
	  for (i=0;i<BHD_END-BHD_CODE;i++)
	    br.code[i]=BHD_CODE(U8 *)[i];
#assert sizeof(CFAT32Boot.code)>=BHD_END-BHD_CODE
	  for (;i<sizeof(CFAT32Boot.code);i++)
	    br.code[i]=0;
	  BlkWrite(dv,&br,dv->drv_offset,1);
	}
	break;
      default:
	throw;
    }
  } catch {
    PutExcept;
    Beep;
  }
}

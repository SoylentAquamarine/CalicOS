#help_index "Misc/CalicOS/Cfg"

#define SLOP	BLK_SIZE

U0 CalicOSDbgDistro1()
{
  CBinFile *bfh=mem_boot_base-sizeof(CBinFile);
  bfh(I64)+=bfh->file_size-1;
  DefinePrint("CALICOS_DBG_DISTRO","0x%X",
	CeilI64(SYS_KERNEL_END+SLOP,BLK_SIZE));
  DefinePrint("CALICOS_DBG_DISTRO_END",  "0x%X",FloorI64(
	(BOOT_RAM_LIMIT-(BOOT_STK_SIZE+DVD_BOOT_LOADER_SIZE))>>4<<4-
	(bfh(I64)-SYS_KERNEL_END)-SLOP,BLK_SIZE));
  DefinePrint("CFG_DBG_DISTRO_FILE","\"/Temp/DbgDistro.BIN.Z\"");
} CalicOSDbgDistro1;

U0 CalicOSDbgDistro2()
{
  DefinePrint("CFG_DBG_DISTRO","\"a0x%X\n0x%X\n\"",CALICOS_DBG_DISTRO,
	(CALICOS_DBG_DISTRO_END-CALICOS_DBG_DISTRO)/BLK_SIZE);
  DefinePrint("CFG_DBG_DISTRO_START","\"0x%X\"",CALICOS_DBG_DISTRO);
} CalicOSDbgDistro2;

U0 CalicOSInit()
{
  switch (INS_REG_MACHINE_NUM) {
    case 1: //TAD Native Machine
      DefinePrint("CFG_RAM_DRVS",
	    "\"B\nScale2Mem(2048,0x100000,4*1024*1024*1024)\n\"");
      DefinePrint("CFG_HARD_DRVS","\"C\ns0xFE00\n0xFE10\n0\"");
      DefinePrint("CFG_DVD_DRVS","\"Ts0x1F0\n1\"");
      DefinePrint("CFG_DSK_CACHE","\"Scale2Mem(0x80000,0x8000000)\n\"");
      DefinePrint("CALICOS_HDS","\"CD\"");
      DefinePrint("CALICOS_MASTER_BOOT_DRVS","\"C\"");
      break;
    default:
      DefinePrint("CFG_RAM_DRVS",
	    "\"B\nScale2Mem(2048,0x100000,4*1024*1024*1024)\n\"");
      DefinePrint("CFG_HARD_DRVS","\"\"");
      DefinePrint("CFG_DVD_DRVS","\"\"");
      DefinePrint("CFG_DSK_CACHE","\"Scale2Mem(0x80000,0x8000000)\n\"");
      DefinePrint("CALICOS_HDS","\"CD\"");
      DefinePrint("CALICOS_MASTER_BOOT_DRVS","\"C\"");
  }
} CalicOSInit;

#define CALICOS_ISO_NAME	"B:/CALICOS_Distro.ISO.C"
#define CALICOS_DISTRO_DIR	"B:/Distro"
#define CFG_OPTS	"StaffMode\nMountIDEAuto\nCT\n"
#define CFG_DBG_OPTS	"StaffMode\nMountIDEAuto\nCT"\
			"HeapInit\n130\nMemInit\n131\nVarInit\n132\n\n"
#define CFG_DBGZ_OPTS	"StaffMode\nMountIDEAuto\nCT"\
			"HeapInit\n0\nMemInit\n0\nVarInit\n0\n\n"
#define CALICOS_CFG		"\n" CFG_RAM_DRVS CFG_DVD_DRVS CFG_HARD_DRVS "\n"\
			CFG_DSK_CACHE CFG_OPTS
#define CALICOS_DVD_CFG	"TB\n0x20000\nT \n\n\nStaffMode\nMountIDEAuto\nCT\n"
#define CALICOS_DVD_DBG_CFG "A" CFG_DBG_DISTRO\
			"B\nScale2Mem(2048,0x40000)\n\n\n"\
			"NoMP\nTextMode\nDontProbe\nDbgDistro\n"\
			"C:" CFG_DBG_DISTRO_FILE "\n"\
			CFG_DBG_DISTRO_START "\n\n"

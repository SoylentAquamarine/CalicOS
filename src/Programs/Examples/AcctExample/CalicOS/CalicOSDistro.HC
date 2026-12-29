//The CFG defines are $LK,"~/CalicOS/CalicOSCfg.HC",A="FI:::/Programs/Examples/AcctExample/CalicOS/CalicOSCfg.HC"$.

#help_index "Misc/CalicOS/Distro"

#define MAKE_LITE	1
#define MAKE_DBG	0
#define MAKE_STAFF	1

public U8 CalicOSGetDrv()
{//Pmt for drv let.
  I64 res;
  "Drive (%s):",CALICOS_HDS;
  res=Let2Let(GetChar);
  '\n';
  return res;
}

public U0 CalicOSBootHDIns(U8 drv_let=0)
{//Make Compiler and Kernel. Reinstall Kernel.
  drv_let=Let2Let(drv_let);
  In(CALICOS_CFG);
  BootHDIns(drv_let);
  if (StrOcc(CALICOS_MASTER_BOOT_DRVS,drv_let))
    BootMHDIns(drv_let);
}

public U0 CalicOSCopyDrv(U8 src,U8 dst)
{//Fmt dst and copy entire drv.
  U8 buf_s[STR_LEN],buf_d[STR_LEN];
  src=Let2Let(src);
  dst=Let2Let(dst);

  if (dst=='D')
    Fmt(dst,,FALSE,FSt_FAT32);
  else
    Fmt(dst,,FALSE,FSt_REDSEA);

  StrPrint(buf_s,"%c:/",src);
  StrPrint(buf_d,"%c:/",dst);
  CopyTree(buf_s,buf_d);

  DocClear;
  Drv(dst);
  CalicOSBootHDIns(dst);
}

public U0 CalicOSPmtAndCopyDrv()
{//Pmt for drv lets. Then, Fmt dst and copy entire drv.
   I64 src,dst;
  "$$RED$$\nCopy Src Drive:\n$$FG$$";
  src=CalicOSGetDrv;
  "$$RED$$\nCopy Dst Drive:\n$$FG$$";
  dst=CalicOSGetDrv;
  CalicOSCopyDrv(src,dst);
}

U0 DistroPrep()
{
  AOnceFlush; //Don't want in Registry
  OnceFlush;

  Del("/Home/Demo*");
  DelTree("/Home/*Tmp.DD.Z");

  DelTree("/Temp");
  DirMk("/Temp");
  DirMk("/Temp/ScrnShots");

  Touch("/PersonalMenu.DD.Z","+T");
  Touch("/Home/PersonalMenu.DD.Z","+T");

  DelTree("/Programs/Examples/AcctExample");
  CopyTree("/Home","/Programs/Examples/AcctExample");
  DelTree("/Programs/Examples/AcctExample/TAD");
  DelTree("/Programs/Examples/AcctExample/Sup1");
  DelTree("/Programs/Examples/AcctExample/Sup2");
  DelTree("/Programs/Examples/AcctExample/Sup3");
  Del("/Programs/Examples/AcctExample/Test*");
  if (FileFind("~/Sup1/Sup1Utils/SortHeaders.HC.Z"))
    ExeFile("~/Sup1/Sup1Utils/SortHeaders.HC.Z");

  CursorRem("/*");
  DelTree("/Programs/Examples/*.BI*");
  S2T("/*","+r+S");
  DocOpt("/*","+R");
  Move(ACD_DEF_FILENAME,ACD_DEF_FILENAME_Z);
}

U0 DbgDistroFilePrep()
{
  CBlkDev *bd;
  if (!Let2Drv('A',FALSE)) {
    In(CFG_DBG_DISTRO "\n");
    Mount;
  }
  bd=Let2BlkDev('A');
  Fmt('A',,FALSE,FSt_REDSEA);

  DirMk("A:/System/Compiler");
  Copy("C:/System/Compiler/Compiler.BIN.Z",	"A:/System/Compiler");
  Copy("C:/System/Compiler/OpCodes.DD.Z",	"A:/System/Compiler");
  Copy("C:/System/Compiler/CompilerA.HH.Z",	"A:/System/Compiler");
  Copy("C:/System/Compiler/CompilerB.HH.Z",	"A:/System/Compiler");

  DirMk("A:/System/Kernel");
  Copy("C:/System/Kernel/*.HH*",		"A:/System/Kernel");
  CopyTree("C:/System/Kernel/BlkDev",		"A:/System/Kernel/BlkDev");

  Copy("C:/Home/Sup1/Sup1Distro/DbgStartOS.HC.Z","A:/StartOS.HC.Z");

  DirMk("A:/System/Adam");
  Copy("C:/Home/Sup1/Sup1Distro/DbgMakeAdam.HC.Z","A:/System/Adam/MakeAdam.HC.Z");
  Copy("C:/Home/Sup1/Sup1Distro/DbgMount.HC.Z","A:/System/Adam");
  Copy("C:/System/Adam/AExts.HC.Z",	"A:/System/Adam");
  Copy("C:/System/Adam/AMath.HC.Z",	"A:/System/Adam");
  Copy("C:/System/Adam/Training.HC.Z","A:/System/Adam");
  Copy("C:/System/Adam/AMem.HC.Z",	"A:/System/Adam");
  Copy("C:/System/Adam/TaskRep.HC.Z",	"A:/System/Adam");

  FileWrite("C:" CFG_DBG_DISTRO_FILE,
	bd->RAM_dsk,(bd->max_blk+1)<<BLK_SIZE_BITS);
}


U0 StdDistroPrep()
{
  Drv('C');
  DistroPrep;
  In(STD_DISTRO_DVD_CFG);
  BootDVDIns('C');
  Fmt('B',,FALSE,FSt_REDSEA);
  DelTree(CALICOS_DISTRO_DIR);
  CopyTree("C:/",CALICOS_DISTRO_DIR "/");
  DelTree(CALICOS_DISTRO_DIR "/Home");
  DirMk(CALICOS_DISTRO_DIR "/Home");
  Del(CALICOS_DISTRO_DIR "/" KERNEL_BIN_C);
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/OldMBR.BIN.C");
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/BootMHD2.BIN.C");
}
U0 MakeStdDistro()
{
  StdDistroPrep;
  RedSeaISO(CALICOS_ISO_NAME,CALICOS_DISTRO_DIR,CALICOS_DISTRO_DIR BOOT_DIR_KERNEL_BIN_C);
  DefinePrint("DD_CALICOSCD_SIZE",
	"Download $TX,"CalicOS V0.1.0",D="DD_OS_NAME_VERSION"$ - Standard Distro (%0.1fMB)",
	0.1*(10*Size(CALICOS_ISO_NAME,"+s")/1024/1024));
  Drv('C');
}

U0 LiteDistroPrep()
{
  Drv('C');
  DistroPrep;
  In(STD_DISTRO_DVD_CFG);
  BootDVDIns('C');
  Fmt('B',,FALSE,FSt_REDSEA);
  DelTree(CALICOS_DISTRO_DIR);
  CopyTree("C:/",CALICOS_DISTRO_DIR "/");
  DelTree(CALICOS_DISTRO_DIR "/Home");
  DirMk(CALICOS_DISTRO_DIR "/Home");
  DelTree(CALICOS_DISTRO_DIR "/Programs");
  DelTree(CALICOS_DISTRO_DIR "/Programs/Examples");
  Copy(CALICOS_DISTRO_DIR "/Games/Talons.HC.Z",CALICOS_DISTRO_DIR "/Home");
  Del(CALICOS_DISTRO_DIR "/" KERNEL_BIN_C);
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/OldMBR.BIN.C");
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/BootMHD2.BIN.C");
  Del(CALICOS_DISTRO_DIR "/System/Adam/AutoComplete/ACDefs.DATA.Z");
  Del(CALICOS_DISTRO_DIR "/System/Adam/AutoComplete/ACWords.DATA.Z");
  Del(CALICOS_DISTRO_DIR "/System/Bible.TXT.Z");
}
U0 MakeLiteDistro()
{
  LiteDistroPrep;
  RedSeaISO(CALICOS_ISO_NAME,CALICOS_DISTRO_DIR,CALICOS_DISTRO_DIR BOOT_DIR_KERNEL_BIN_C);
  DefinePrint("DD_CALICOSCD_SIZE",
	"Download $TX,"CalicOS V0.1.0",D="DD_OS_NAME_VERSION"$ - Standard Distro (%0.1fMB)",
	0.1*(10*Size(CALICOS_ISO_NAME,"+s")/1024/1024));
  Drv('C');
}

U0 DbgDistroPrep()
{
  Drv('C');
  DistroPrep;
  DbgDistroFilePrep;
  In(CALICOS_DVD_DBG_CFG);
  BootDVDIns('C');
  Fmt('B',,FALSE,FSt_REDSEA);
  DelTree(CALICOS_DISTRO_DIR);
  CopyTree("C:/",CALICOS_DISTRO_DIR "/");
  DelTree(CALICOS_DISTRO_DIR "/Home");
  DirMk(CALICOS_DISTRO_DIR "/Home");
  Del(CALICOS_DISTRO_DIR "/" KERNEL_BIN_C);
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/OldMBR.BIN.C");
  Del(CALICOS_DISTRO_DIR BOOT_DIR "/BootMHD2.BIN.C");
}
U0 MakeDbgDistro()
{
  DbgDistroPrep;
  RedSeaISO(CALICOS_ISO_NAME,CALICOS_DISTRO_DIR,CALICOS_DISTRO_DIR BOOT_DIR_KERNEL_BIN_C);
  DefinePrint("DD_CALICOS_DBG_SIZE",
	"Download $TX,"CalicOS V0.1.0",D="DD_OS_NAME_VERSION"$ - Debug Distro (%0.1fMB)",
	0.1*(10*Size(CALICOS_ISO_NAME,"+s")/1024/1024));
  Drv('C');
}

U0 StaffDistroPrep()
{
  Drv('C');
  DistroPrep;
  In(CALICOS_DVD_CFG);
  BootDVDIns('C');
  Fmt('B',,FALSE,FSt_REDSEA);
  DelTree(CALICOS_DISTRO_DIR);
  CopyTree("C:/",CALICOS_DISTRO_DIR "/");
  DelTree(CALICOS_DISTRO_DIR "/Home/Sup1");
  DelTree(CALICOS_DISTRO_DIR "/Home/Sup2");
  DelTree(CALICOS_DISTRO_DIR "/Home/Sup3");
  Del(CALICOS_DISTRO_DIR "/" KERNEL_BIN_C);
}
U0 MakeStaffDistro()
{
  StaffDistroPrep;
  RedSeaISO(CALICOS_ISO_NAME,CALICOS_DISTRO_DIR,CALICOS_DISTRO_DIR BOOT_DIR_KERNEL_BIN_C);
  DefinePrint("DD_CALICOS_STAFF_SIZE",
	"Download $TX,"CalicOS V0.1.0",D="DD_OS_NAME_VERSION"$ - T.S. Company Internal Distro (%0.1fMB)",
	0.1*(10*Size(CALICOS_ISO_NAME,"+s")/1024/1024));
  Drv('C');
}

I64 UpdateLineCnts()
{
  I64 res;

  DocClear;
  Drv('C');
  DistroPrep;

  Cd("C:/");
  DelTree("B:/CalicOS/CalicOS");
  CopyTree("C:/Home","B:/CalicOS/CalicOS");
  DelTree("C:/Home");

  DocMax;
  DocClear;
  res=LineRep("C:/*","-r")+LineRep("C:/System/Adam/*")+
	LineRep("C:/System/Compiler/*","-S+$$")+LineRep("C:/System/Kernel/*");
  CopyTree("B:/CalicOS/CalicOS","C:/Home");
  DelTree("B:/CalicOS/CalicOS");

  DocTreeFWrite("C:/System/Adam/ADefine.HC.Z","LineRep",
	"DefinePrint(\"DD_CALICOS_LOC\",\"%,d\");\n",res);
  DefinePrint("DD_CALICOS_LOC","%,d",res);

  "Total LOC:%12,d\n\n",res;
  return res;
}

U0 UpdateISODocDefines()
{
  try {
    DefinePrint("DD_CALICOSCD_SIZE",
	  "Download $TX,"CalicOS V0.1.0",D="DD_OS_NAME_VERSION"$ - Standard Distro (%0.1fMB)",
	  0.1*(10*Size("D:/Downloads/CALICOS_Distro.ISO","+s")/1024/1024));
    DefinePrint("DD_CALICOSCD_K_SIZE",
	  "%dKB",Size("D:/Downloads/CALICOS_Distro.ISO","+s")/1024);
  } catch
    Fs->catch_except=TRUE;
}
UpdateISODocDefines;


I64 calicos_progress;
F64 calicos_progress_t0;

U0 CalicOSProgress(U8 *st)
{
  U8 buf[STR_LEN];
  progress4=calicos_progress;
  progress3_max=1;
  *progress4_desc=0;
  progress4_max=9+MAKE_LITE+MAKE_DBG+MAKE_STAFF;
  progress4_t0=calicos_progress_t0;
  StrPrint(buf,"%d. %s",++progress4,st);
  "$$PURPLE$$$$TX+CX,\"%s\"$$$$FG$$\n",buf;
  StrCpy(progress3_desc,buf);
  calicos_progress=progress4;
}

U0 CalicOSRegen2()
{
  I64 slash_home=0;
  SettingsPush; //See $LK,"SettingsPush",A="MN:SettingsPush"$
  calicos_progress=-1;
  calicos_progress_t0=tS;
  RegExe("CalicOS/CalicOSRegen");

  CalicOSProgress("DskChk All");
  AutoComplete;
  WinBorder;
  WinMax;
  DskChkAll;

  CalicOSProgress("Update Line Cnts");
  UpdateLineCnts;

  CalicOSProgress("Copy C to D");
  CalicOSCopyDrv('C','D');

  CalicOSProgress("Make Standard Distro ISO");
  MakeStdDistro;
  DocClear;
  Move(CALICOS_ISO_NAME,"D:/Downloads/CALICOS_Distro.ISO");

  CalicOSProgress("Make Supplemental1 ISO");
  RedSeaISO("D:/Downloads/TOS_Supplemental1","C:/Home/Sup1");

  CalicOSProgress("Make Supplemental2 ISO");
  RedSeaISO("D:/Downloads/TOS_Supplemental2","C:/Home/Sup2");

  CalicOSProgress("Make Supplemental3 ISO");
  RedSeaISO("D:/Downloads/TOS_Supplemental3","C:/Home/Sup3");

#if MAKE_LITE
  CalicOSProgress("Make Lite Distro ISO");
  MakeLiteDistro;
  DocClear;
  Move(CALICOS_ISO_NAME,"D:/Downloads/CALICOS_Lite.ISO");
#endif
#if MAKE_DBG
  CalicOSProgress("Make Dbg Distro ISO");
  MakeDbgDistro;
  DocClear;
  Move(CALICOS_ISO_NAME,"D:/Downloads/CALICOS_Dbg.ISO");
#endif
#if MAKE_STAFF
  CalicOSProgress("Make Staff Distro ISO");
  MakeStaffDistro;
  DocClear;
  Move(CALICOS_ISO_NAME,"D:/Downloads/CALICOS_Staff.ISO");
#endif

  UpdateISODocDefines;
  Cd("C:/");
  DocClear;

  CalicOSProgress("Check for Long Lines");
  if (LongLines)
    throw;

  DocClear;
  CalicOSProgress("Check for Broken DolDoc Links");
  if (LinkChk)
    throw;

  CalicOSProgress("Find /Home");
  slash_home=F2("/Home","-i+la");

  CalicOSProgress("DskChk All");
  Drv('C');
  DskChkAll;

  CalicOSProgress("Done");
  SettingsPop;
  "F2(\"/Home\") Cnt\t:%d\n",slash_home;
  "Elapsed Time\t:%5.3fs\n",tS-progress4_t0;
  ProgressBarsRst("CalicOS/CalicOSRegen");
}

public U0 CalicOSPreRegen()
{//Copy bins from D:/Home/Sup1 to C:/Home/Sup1
  Copy("D:/Home/" INS_REG_PERSONAL_INITIALS "/*",
	"C:/Home/" INS_REG_PERSONAL_INITIALS);
  DelTree("C:/Home/Sup1/Sup1Bin");
  CopyTree("D:/Home/Sup1/Sup1Bin","C:/Home/Sup1/Sup1Bin");
  Copy("D:/Home/Sup1/Sup1CodeScraps/Comm/TOSSocket*",
	"C:/Home/Sup1/Sup1CodeScraps/Comm");
  DelTree("C:/Downloads/Linux");
  CopyTree("D:/Downloads/Linux","C:/Downloads/Linux");
}

public U0 CalicOSRegen()
{//Generate distro ISO's
  CalicOSBootHDIns('C');
  Once("CalicOSRegen2;");
  BootRAM("C:/System/Kernel/" KERNEL_BIN_C); //Boot to load $LK,"CALICOS_CFG",A="PF:::/Programs/Examples/AcctExample/CalicOS/CalicOSCfg.HC,CALICOS_CFG"$.
}

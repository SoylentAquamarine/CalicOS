#exe {Cd(__DIR__);};
#include "DskStrA"
#include "DskCache"
#include "DskATA"
#include "DskATAId"
#include "DskBlkDev"
#include "DskDrv"
#include "DskBlk"
#include "FATTable"
#include "DskClus"
#include "DskStrB"
#include "SysLog"
#include "DskNVMe"
#include "DskUsb"
#include "DskAhci"
#include "DskAddDev"
#include "DskDirA"
#include "FileSysExt"
#include "FileSysHfs"
#include "FileSysRedSea"
#include "FileSysFAT"
#if EXFAT_ENABLE
#include "FileSysExFat"
#else
Bool ExFatInit(CDrv *dv) {return FALSE;}
Bool ExFatRead(CDrv *dv,CDirEntry *de,U8 *dst,I64 pos,I64 cnt) {return FALSE;}
Bool ExFatFileFind(CDrv *dv,I64 dir,U8 *name,CDirEntry *_de,I64 flags)
{return FALSE;}
CDirEntry *ExFatFilesFind(CDrv *dv,U8 *mask,I64 flags) {return NULL;}
U8 *ExFatFileRead(CDrv *dv,U8 *name,I64 *size,I64 *attr) {return NULL;}
#endif
#include "DskDirContext"
#include "FileSysUDF"
#include "FileSysISO"
#include "DskFind"
#include "DskDirB"
#include "DskFile"
#include "DskCFile"
#include "DskCopy"
#include "DskCDDVD"
#include "DskFmt"
#include "DskManage"
#include "DskSlot"
#exe {Cd("..");};

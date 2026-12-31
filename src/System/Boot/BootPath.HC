//Also compiled into the kernel. Stage one runs the desktop on an older kernel.
#ifndef BOOT_PATH_INCLUDED
#define BOOT_PATH_INCLUDED 1
#define BOOTm_DIR 64 //CLdrEfiInfo.mode, LDRm_BOOT_DIR
U8 *BootFilePath(U8 *path,U8 l,U8 *name,I64 boot=-1)
{//Use an existing Boot copy first unless the caller knows the location.
//An explicit choice needs no current drive or directory during early USB startup.
  if (boot) {
    StrPrint(path,"%C:/Boot/%s",l,name);
    if (boot>0 || FileFind(path,,FUF_JUST_FILES))
      return path;
  }
  StrPrint(path,"%C:/%s",l,name);
  return path;
}
#endif

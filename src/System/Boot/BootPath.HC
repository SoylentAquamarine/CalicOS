//Also compiled into the kernel. Stage one runs the desktop on an older kernel.
#ifndef BOOT_PATH_INCLUDED
#define BOOT_PATH_INCLUDED 1
#define BOOTm_LAYOUT 64 //CLdrEfiInfo.mode, LDRm_LAYOUT

Bool BootFilePath(U8 *path,U8 l,U8 *name,I64 *_dir=NULL)
{//Return TRUE for layout 1. Read only the first block, never search parents.
  CDirEntry de;
  U8 b[BLK_SIZE];
  I64 n;
  Bool found=FALSE,marked=FALSE;
  CDrv *dv;
#ifdef BOOT_EARLY_USB
  //No current drive yet. Return the selected directory cluster as well.
  dv=&blkdev.drvs[l-'A'];
  *_dir=dv->root_clus;
  if (FAT32FileFind(dv,dv->root_clus,"Boot",&de,FUF_JUST_DIRS)) {
    *_dir=de.clus;
    Free(de.full_name);
    found=FAT32FileFind(dv,*_dir,"LAYOUT.TXT",&de,FUF_JUST_FILES);
  }
#else
  dv=Let2Drv(l);
  StrPrint(path,"%C:/Boot/LAYOUT.TXT",l);
  found=FileFind(path,&de,FUF_JUST_FILES);
#endif
  if (found) {
    Free(de.full_name);
    n=de.size;
    if (n>=21 && BlkRead(dv,b,Clus2Blk(dv,de.clus),1) &&
          !MemCmp(b,"CalicOS boot layout 1",21) &&
          (n==21 || b[21]==10 || (n>=23 && b[21]==13 && b[22]==10)))
      marked=TRUE;
  }
  if (marked)
    StrPrint(path,"%C:/Boot/%s",l,name);
  else {
    if (_dir) *_dir=dv->root_clus;
    StrPrint(path,"%C:/%s",l,name);
  }
  return marked;
}

#ifndef BOOT_EARLY_USB
U8 *BootRead(U8 *path,I64 *_size=NULL)
{//FileRead also searches parent directories. FOpen uses only this path.
  CFile *f=FOpen(path,"r");
  I64 size,blocks;
  U8 *b=NULL;
  if (f) {
    size=FSize(f);
    blocks=(size+BLK_SIZE-1)>>BLK_SIZE_BITS;
    if (blocks) {
      b=MAlloc(blocks*BLK_SIZE+1);
      if (FBlkRead(f,b,,blocks)) {
        b[size]=0;
        if (_size) *_size=size;
      } else {
        Free(b);
        b=NULL;
      }
    }
    FClose(f);
  }
  return b;
}
#endif
#endif

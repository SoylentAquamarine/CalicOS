// The CalicOS UEFI loader in Calico C, up to milestone M5 of
// docs/CALICO-C-UEFI.md: everything before ExitBootServices. It asks, chooses
// the video mode, shows the picture, reads the kernel, prepares what the kernel
// is told, saves \TOSLOAD.TXT and returns to the firmware. It does not start
// CalicOS yet: images still use the C loader, tools/uefi/loader.c.
//
// EfiCompile("::/System/Boot/UEFI/Loader.HC","::/Temp/Loader.EFI","efi_main");
//
// Like the C loader it changes the boot list of the computer it runs on, except
// when started from a removable disk. Try it in a virtual machine.
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LayoutCheck.HC"
#include "::/System/Boot/UEFI/SplashArt.HC"
#include "::/System/Boot/UEFI/LdrKernel.HH"
#include "::/System/Boot/UEFI/LdrState.HC"
#include "::/System/Boot/UEFI/LdrText.HC"
#include "::/System/Boot/UEFI/LdrFiles.HC"
#include "::/System/Boot/UEFI/LdrVideo.HC"
#include "::/System/Boot/UEFI/LdrSplash.HC"
#include "::/System/Boot/UEFI/LdrVars.HC"
#include "::/System/Boot/UEFI/LdrKernel.HC"
#include "::/System/Boot/UEFI/LdrMap.HC"

U0 LdrM5End(U64i mode,U64i trying)
{//Stands in for M6. Make what the kernel would be told in a copy, from a
 //fresh map, and say where it is, so that a test can read it from memory.
 //On the screen only. Then give everything back to the firmware.
  CLdr *l=LDR;
  U8 *b=&l->inf;
  U64i i,copy=0xFFFFFFFF,pages=(l->kernel_size+0xFFF)>>12;
  // Leave the picture for 3 s, as a slow disk would, so that a key can still
  // ask for the text.
  for (i=0;i<30 && l->covered;i++)
    (*l->bs->Stall)(100000);
  LdrSplashEnd;
  l->covered=0;
  if (i=(*l->bs->AllocatePages)(EFI_ALLOCATE_MAX,EFI_LOADER_DATA,pages,&copy))
    LdrFail(L"copy of the kernel",i);
  if (i=LdrMapGet)
    LdrFail(L"memory map",i);
  LdrCopy(copy,l->kernel_at,l->kernel_size);
  LdrHandoff(copy,mode,l->map,l->map_size,l->map_stride);
  LdrPuts(L"\nM5 END menu ");
  LdrPutDec(mode);
  LdrPuts(L" new ");
  LdrPutDec(trying);
  LdrPuts(L" size ");
  LdrPutDec(l->kernel_size);
  LdrPuts(L" info");
  for (i=0;i<sizeof(CLdrEfiInfo);i+=8) {
    LdrPuts(L" ");
    LdrPutHex(*(b+i)(U64i *));
  }
  LdrPuts(L"\nkernel ");
  LdrPutHex(l->kernel_at);
  LdrPuts(L" entry ");
  LdrPutHex(l->entry);
  LdrPuts(L"\ncopy ");
  LdrPutHex(copy);
  LdrPuts(L" map ");
  LdrPutHex(l->map);
  LdrPuts(L"\nsize ");
  LdrPutDec(l->map_size);
  LdrPuts(L" stride ");
  LdrPutDec(l->map_stride);
  LdrPuts(L"\nBack to the firmware in 3 s.\n");
  (*l->bs->Stall)(3000000);
  (*l->bs->FreePages)(copy,pages);
  (*l->bs->FreePages)(l->map,(l->map_cap+0xFFF)>>12);
  if (l->staged)
    (*l->bs->FreePages)(l->kernel_at,pages);
  else
    (*l->bs->FreePages)(LDR_LOW_AT,
          (LDR_KERNEL_AT+l->kernel_size-LDR_LOW_AT+0xFFF)>>12);
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CEfiFile *kernel;
  CHAR16 *bad;
  U64i mode,trying,top;
  l->st=st;
  l->bs=st->BootServices;
  l->rt=st->RuntimeServices;
  l->image=image;
  (*l->bs->SetWatchdogTimer)(0,0,0,0); //Or it resets the computer after 5 min
  LdrTextMode;
  l->stack_at=&mode;
  if (!(*l->bs->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self)) {
    l->self_lo=self->ImageBase;
    l->self_hi=l->self_lo+self->ImageSize;
  }
  LdrAppleClear;
  LdrBootList;
  mode=LdrMenu;
  if (mode>=4) { //640x480 drawing, whatever \VIDEO.TXT says
    l->want_scaled=1;
    l->video_forced=1;
    if (mode==4)
      mode=3;
    else
      mode=1;
  }
  LdrOpenRoot;
  LdrVideoRead;
  l->quiet=mode==1; //No flash of text before the picture
  LdrVideoSet;
  l->quiet=0;
  if (mode==1) {
    LdrSplash;
    if (!l->covered) { //Asked for the text, or no safe way to cover it
      l->covered=1;
      LdrReveal;
    }
  }
  LdrWho;
  trying=LdrTryNew;
  LdrPuts(L"\nLoading kernel...\n");
  kernel=LdrKernelOpen(trying);
  if (bad=LdrKernelRead(kernel))
    LdrFail(bad,l->bad);
  (*kernel->Close)(kernel);
  if (bad=LdrKernelCheck(l->kernel_at))
    LdrFail(bad,l->bad);
  if (bad=LdrMapAlloc)
    LdrFail(bad,l->bad);
  if (!LdrMapGet) { //For the log. The kernel gets the last one before the exit
    if (l->map_stride<sizeof(CEfiMemory))
      LdrFail(L"memory map entry too short",l->map_stride);
    top=LdrMapBuild(l->map,l->map_size,l->map_stride,l->kernel_at);
    LdrMapLog(l->kernel_at,top);
  }
  LdrLogSave;
  LdrM5End(mode,trying);
  return EFI_SUCCESS;
}

#include "::/System/Boot/UEFI/Sections.HC"

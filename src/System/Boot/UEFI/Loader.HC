// The CalicOS UEFI loader in Calico C, up to milestone M4 of
// docs/CALICO-C-UEFI.md: everything visible before ExitBootServices. It asks,
// chooses the video mode, shows the picture, looks for the kernel, saves
// \TOSLOAD.TXT and returns to the firmware. It does not start CalicOS yet:
// images still use the C loader, tools/uefi/loader.c.
//
// EfiCompile("::/System/Boot/UEFI/Loader.HC","::/Temp/Loader.EFI","efi_main");
//
// Like the C loader it changes the boot list of the computer it runs on, except
// when started from a removable disk. Try it in a virtual machine.
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LayoutCheck.HC"
#include "::/System/Boot/UEFI/SplashArt.HC"
#include "::/System/Boot/UEFI/LdrState.HC"
#include "::/System/Boot/UEFI/LdrText.HC"
#include "::/System/Boot/UEFI/LdrFiles.HC"
#include "::/System/Boot/UEFI/LdrVideo.HC"
#include "::/System/Boot/UEFI/LdrSplash.HC"
#include "::/System/Boot/UEFI/LdrVars.HC"

U0 LdrM4End(U64i mode,U64i trying)
{//Stands in for M5 and M6. Show what they would get, on the screen only:
 //the log must stay the same as the C loader's. Then time to read it.
  CLdr *l=LDR;
  U8 *b=&l->inf;
  U64i i;
  // Leave the picture for 3 s, as a slow disk would, so that a key can still
  // ask for the text.
  for (i=0;i<30 && l->covered;i++)
    (*l->bs->Stall)(100000);
  LdrSplashEnd;
  l->covered=0;
  LdrPuts(L"\nM4 END menu ");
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
  LdrPuts(L"\nBack to the firmware in 3 s.\n");
  (*l->bs->Stall)(3000000);
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CLdr *l=LDR;
  CEfiLoadedImage *self;
  CEfiFile *kernel;
  U64i mode,trying;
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
  (*kernel->Close)(kernel);
  LdrLogSave;
  LdrM4End(mode,trying);
  return EFI_SUCCESS;
}

#include "::/System/Boot/UEFI/Sections.HC"

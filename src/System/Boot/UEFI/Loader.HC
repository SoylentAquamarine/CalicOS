// First piece of the loader in Calico C: the text output smoke test of
// docs/CALICO-C-UEFI.md, M3. The clang-built loader.c still starts CalicOS.
// EfiCompile("::/System/Boot/UEFI/Loader.HC","::/Temp/Loader.EFI","efi_main");
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LayoutCheck.HC"

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CEfiTextOut *out=st->ConOut;
  return (*out->OutputString)(out,L"Hello from Loader.HC\r\n");
}

#include "::/System/Boot/UEFI/Sections.HC"

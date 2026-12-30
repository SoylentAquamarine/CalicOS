// The smallest program with EFI.HH and an L string: the text output smoke
// test of docs/CALICO-C-UEFI.md, M3. The loader itself is Loader.HC.
// EfiCompile("::/System/Boot/UEFI/HelloWide.HC","::/Temp/HelloW.EFI","efi_main");
#include "::/System/Boot/UEFI/EFI.HH"
#include "::/System/Boot/UEFI/LayoutCheck.HC"

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CEfiTextOut *out=st->ConOut;
  return (*out->OutputString)(out,L"Hello from HelloWide.HC\r\n");
}

#include "::/System/Boot/UEFI/Sections.HC"

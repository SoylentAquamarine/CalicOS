// Pointers that cross a 4 KB page. The firmware must relocate them too.
//
// EfiCompile("::/System/Boot/UEFI/Crossing.HC","::/Temp/Crossing.EFI","efi_main");
//
// Below are 8 pairs of pages. Pair I has a pointer at byte 4088+I, so all but
// the first go on in the second page, with 1 to 7 of their bytes. Prints
// "Crossing OK", or the number of the bad pair. Needs a computer with less than
// 5 GB, where the image can't stay at the address the file asks for.
#include "::/System/Boot/UEFI/EFI.HH"
#define CROSS_PAIRS     8

asm {
        ALIGN   8,0
CROSS_DATA::
CROSS_0:   DU64    0x1000;
CROSS_1:   DU64    0x1001;
CROSS_2:   DU64    0x1002;
CROSS_3:   DU64    0x1003;
CROSS_4:   DU64    0x1004;
CROSS_5:   DU64    0x1005;
CROSS_6:   DU64    0x1006;
CROSS_7:   DU64    0x1007;
        ALIGN   4096,0x90
CROSS_AT::
        DU8     4088 DUP(0x90);
        DU64    CROSS_0;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4089 DUP(0x90);
        DU64    CROSS_1;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4090 DUP(0x90);
        DU64    CROSS_2;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4091 DUP(0x90);
        DU64    CROSS_3;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4092 DUP(0x90);
        DU64    CROSS_4;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4093 DUP(0x90);
        DU64    CROSS_5;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4094 DUP(0x90);
        DU64    CROSS_6;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4095 DUP(0x90);
        DU64    CROSS_7;
        DU8     0x90;
        ALIGN   4096,0x90
}

U64i CrossBad()
{//0 if all is well, else the pair's number, from 1.
  U8 *page=CROSS_AT,*at;
  U64i i,*data=CROSS_DATA,*p;
  for (i=0;i<CROSS_PAIRS;i++) {
    at=page+4088+i;
    p=*at(U64i **);
    // Compare the address first: a wrong one may not be readable.
    if (p!=data+i || *p!=0x1000+i)
      return i+1;
    if (at[-1]!=0x90 || at[8]!=0x90) //The bytes around it are untouched
      return i+1;
    page+=8192;
  }
  return 0;
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  CEfiTextOut *out=st->ConOut;
  CHAR16 fail[]=L"Crossing FAIL ?\r\n";
  CEfiLoadedImage *self;
  U64i bad=CrossBad;
  if ((*st->BootServices->HandleProtocol)(image,EFI_GUID_LOADED_IMAGE,&self))
    bad=9;
  else if (self->ImageBase==0x140000000)
    bad=10; //Where it wanted to be: nothing was relocated, so nothing tested
  if (bad) {
    fail[14]='0'+bad; //10 is ':'
    (*out->OutputString)(out,fail);
    return EFI_ABORTED;
  }
  return (*out->OutputString)(out,L"Crossing OK\r\n");
}

#include "::/System/Boot/UEFI/Sections.HC"

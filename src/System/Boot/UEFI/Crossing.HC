// Pointers that cross a 4 KB page. The firmware must relocate them too.
//
// EfiCompile("::/System/Boot/UEFI/Crossing.HC","::/Temp/Crossing.EFI","efi_main");
//
// Below are 8 pairs of pages. Pair I has a pointer at byte 4088+I, so all but
// the first go on in the second page, with 1 to 7 of their bytes. Prints
// "Crossing OK", or the number of the bad pair.
#include "::/System/Boot/UEFI/EFI.HH"
#define CROSS_PAIRS     8

asm {
        ALIGN   8,0
CROSS_DATA::
        DU64    0x1000,0x1001,0x1002,0x1003,0x1004,0x1005,0x1006,0x1007;
        ALIGN   4096,0x90
CROSS_AT::
        DU8     4088 DUP(0x90);
        DU64    CROSS_DATA+0;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4089 DUP(0x90);
        DU64    CROSS_DATA+8;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4090 DUP(0x90);
        DU64    CROSS_DATA+16;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4091 DUP(0x90);
        DU64    CROSS_DATA+24;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4092 DUP(0x90);
        DU64    CROSS_DATA+32;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4093 DUP(0x90);
        DU64    CROSS_DATA+40;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4094 DUP(0x90);
        DU64    CROSS_DATA+48;
        DU8     0x90;
        ALIGN   4096,0x90
        DU8     4095 DUP(0x90);
        DU64    CROSS_DATA+56;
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
  U64i bad=CrossBad;
  if (bad) {
    fail[14]='0'+bad;
    (*out->OutputString)(out,fail);
    return EFI_ABORTED;
  }
  return (*out->OutputString)(out,L"Crossing OK\r\n");
}

#include "::/System/Boot/UEFI/Sections.HC"

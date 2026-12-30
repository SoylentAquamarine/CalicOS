// M2 uses the compiler's primitive types without importing the kernel.
class CEfiText
{
  U8 *Reset;
  U64i efiapi (*OutputString)(CEfiText *self,U16i *text);
};

class CEfiBoot
{
  U8 reserved[56];
  U64i efiapi (*GetMemoryMap)(U64i *size,U8 *map,U64i *key,
        U64i *stride,U32i *version);
};

class CEfiSystem
{
  U8 reserved[64];
  CEfiText *ConOut;
  U8 padding[24];
  CEfiBoot *BootServices;
};

// Forward reference to the relocated message slot in .data.
asm {
EFI_MESSAGE::
        DU64    EFI_RW;
}

U64i efiapi EFI_MAIN(U8 *image,CEfiSystem *st)
{
  CEfiBoot *boot=st->BootServices;
  CEfiText *console=st->ConOut;
  U64i bytes=0,key,stride,status;
  U32i version;
  U16i **slot;
  status=(*boot->GetMemoryMap)(&bytes,0,&key,&stride,&version);
  if (status!=0x8000000000000005 || !bytes)
    return 0x8000000000000007;
  slot=*EFI_MESSAGE(U16i ***);
  return (*console->OutputString)(console,*slot);
}

#include "::/System/Boot/UEFI/Support.HC"
asm {
        ALIGN   4096,0
EFI_RO::
        DU16    'H','e','l','l','o',' ','C','a','l','i','c','O','S',13,10,0;
        ALIGN   4096,0
EFI_RW::
        DU64    EFI_RO;
EFI_BSS::
        DU8     1024 DUP(0);
}

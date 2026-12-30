asm {
EFI_MAIN::
        SUB     RSP,40
        MOV     RCX,U64 64[RDX]
        MOV     RDX,U64 [EFI_RW]
        CALL    U64 8[RCX]
        ADD     RSP,40
        RET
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

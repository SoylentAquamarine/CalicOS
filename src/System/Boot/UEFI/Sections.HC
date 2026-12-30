// Include last. L strings go in .rdata, between EFI_RO and the ALIGN.
// A project that keeps variables at EFI_BSS defines EFI_BSS_SIZE before this.
#ifndef EFI_BSS_SIZE
#define EFI_BSS_SIZE 1024
#endif
asm {
        ALIGN   4096,0
EFI_RO::
        DU64    0; //Never empty, also without L strings
        ALIGN   4096,0
EFI_RW::
        DU64    EFI_RO; //The writer wants one absolute pointer
EFI_BSS::
        DU8     EFI_BSS_SIZE DUP(0);
}

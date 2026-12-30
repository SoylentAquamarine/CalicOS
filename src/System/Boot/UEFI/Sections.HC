// Include last. L strings go in .rdata, between EFI_RO and the ALIGN.
asm {
        ALIGN   4096,0
EFI_RO::
        DU64    0; //Never empty, also without L strings
        ALIGN   4096,0
EFI_RW::
        DU64    EFI_RO; //The writer wants one absolute pointer
EFI_BSS::
        DU8     1024 DUP(0);
}

// Test only: the assembler forms an EFI project needs to go from 64 to 32 bits.
// Never run. tools/tests/efi_m6.py compares the bytes with what they should be.
#include "::/System/Boot/UEFI/EFI.HH"
asm {
FORMS_64::
        MOV     DS,AX
        MOV     ES,AX
        MOV     SS,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     AX,CS
        MOV     AX,DS
        MOV     U16 [RCX],SS
        MOV_RAX_CR0
        MOV_RAX_CR3
        MOV_CR3_RAX
        MOV_RAX_CR4
        SGDT    U64 8[RCX]
        SIDT    U64 18[RCX]
        LGDT    U32 [RCX]
        LIDT    U32 [RCX]
        IN      EAX,DX
        OUT     DX,EAX
        CLI
        STI
        HLT
        RDMSR
        WRMSR
        PUSH    0x30
        LEA     RCX,U64 [FORMS_64]
        LEA     RAX,U64 [FORMS_32]
        PUSH    RAX
        REX
        RETF
USE32
FORMS_32::
        MOV     AX,0x60
        MOV     DS,AX
        MOV     ES,AX
        MOV     SS,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV     AX,CS
        MOV_EAX_CR0
        MOV_CR0_EAX
        MOV_CR3_EAX
        MOV_CR4_EAX
        AND     EAX,0x7FFFFFFF
        AND     EAX,0xFFFFFEFF
        MOV     ECX,0xC0000080
        RDMSR
        WRMSR
        MOV     ESP,0x7000
        MOV     EDX,U32 4[ESI]
        LGDT    U32 [ECX]
        JMP     FORMS_NEAR
        CALL    FORMS_64
FORMS_NEAR:
        PUSH    U32 0x20
        PUSH    ESI
        RETF
FORMS_END::
}

EFI_STATUS efiapi efi_main(EFI_HANDLE image,CEfiSystem *st)
{
  return EFI_SUCCESS;
}

#include "::/System/Boot/UEFI/Sections.HC"

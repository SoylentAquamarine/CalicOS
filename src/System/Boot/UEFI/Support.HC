// Leaf helpers. Only volatile registers, no stack or direction flag changes.
asm {
// RCX destination, RDX source, R8 byte count. Also handles struct copies.
EFI_MOVE::
        TEST    R8,R8
        JZ      EFI_MOVE_DONE
        CMP     RCX,RDX
        JA      EFI_BACK
EFI_FWD:
        MOV     AL,U8 [RDX]
        MOV     U8 [RCX],AL
        INC     RDX
        INC     RCX
        DEC     R8
        JNZ     EFI_FWD
        RET
EFI_BACK:
        DEC     R8
        MOV     AL,U8 [RDX+R8]
        MOV     U8 [RCX+R8],AL
        JNZ     EFI_BACK
EFI_MOVE_DONE:
        RET

// RCX destination, DL byte, R8 byte count.
EFI_FILL::
        TEST    R8,R8
        JZ      EFI_FILLED
EFI_FILL_NEXT:
        DEC     R8
        MOV     U8 [RCX+R8],DL
        JNZ     EFI_FILL_NEXT
EFI_FILLED:
        RET

// RCX points past a 21-word buffer, RDX unsigned value, R8 radix 10 or 16.
// RAX returns first digit of zero-terminated U16 string.
EFI_UINT::
        MOV     RAX,RDX
        SUB     RCX,2
        MOV     U16 [RCX],0
EFI_DIGIT:
        XOR     EDX,EDX
        DIV     R8
        CMP     DL,10
        JB      EFI_NUM
        ADD     DL,7
EFI_NUM:
        ADD     DL,48
        SUB     RCX,2
        MOV     U16 [RCX],DX
        TEST    RAX,RAX
        JNZ     EFI_DIGIT
        MOV     RAX,RCX
        RET
}

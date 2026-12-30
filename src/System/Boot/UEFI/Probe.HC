// Boot with entry EFI_PROBE. Only a successful round trip reaches Hello.
asm {
EFI_PROBE::
        PUSH    RBX
        PUSH    R12
        PUSH    R13
        PUSH    R14
        PUSH    R15
        SUB     RSP,64
        // MOVDQU [RSP+48],XMM15
        DU8     0xF3,0x44,0x0F,0x7F,0x7C,0x24,0x30;
        MOV     R14,RCX
        MOV     R15,RDX
        MOV     R13,RSP
        LEA     R12,U64 [EFI_CALLBACKS]
        MOV     RBX,0x12345678
        // MOVQ XMM15,RBX
        DU8     0x66,0x4C,0x0F,0x6E,0xFB;
EFI_ROUND:
        MOV     RCX,1
        MOV     RDX,2
        MOV     R8,3
        MOV     R9,4
        MOV     U64 32[RSP],5
        MOV     U64 40[RSP],6
        CALL    U64 [R12]
        CMP     RSP,R13
        JNE     EFI_FAILED
        CMP     RBX,0x12345678
        JNE     EFI_FAILED
        // MOVQ RCX,XMM15
        DU8     0x66,0x4C,0x0F,0x7E,0xF9;
        CMP     RCX,RBX
        JNE     EFI_FAILED
        MOV     RCX,0x8000000000000005
        CMP     RAX,RCX
        JNE     EFI_FAILED
        ADD     R12,8
        LEA     RCX,U64 [EFI_TARGETS]
        CMP     R12,RCX
        JNE     EFI_ROUND
        MOV     RCX,R14
        MOV     RDX,R15
        CALL    EFI_MAIN
        JMP     EFI_FINISH
EFI_FAILED:
        MOV     RAX,0x8000000000000007
EFI_FINISH:
        // MOVDQU XMM15,[RSP+48]
        DU8     0xF3,0x44,0x0F,0x6F,0x7C,0x24,0x30;
        ADD     RSP,64
        POP     R15
        POP     R14
        POP     R13
        POP     R12
        POP     RBX
        RET

EFI_CALLBACKS::
        DU64    Round0,Round1,Round2,Round3,Round4,Round5,Round6;
EFI_TARGETS::
        DU64    Check0,Check1,Check2,Check3,Check4,Check5,Check6;

Check6:
        CMP     U64 48[RSP],6
        JNE     CheckFail
Check5:
        CMP     U64 40[RSP],5
        JNE     CheckFail
Check4:
        CMP     R9,4
        JNE     CheckFail
Check3:
        CMP     R8,3
        JNE     CheckFail
Check2:
        CMP     RDX,2
        JNE     CheckFail
Check1:
        CMP     RCX,1
        JNE     CheckFail
Check0:
        MOV     RAX,RSP
        AND     RAX,15
        CMP     RAX,8
        JNE     CheckFail
        MOV     U64 8[RSP],-1
        MOV     U64 16[RSP],-1
        MOV     U64 24[RSP],-1
        MOV     U64 32[RSP],-1
        XOR     RCX,RCX
        XOR     RDX,RDX
        XOR     R8,R8
        XOR     R9,R9
        XOR     R10,R10
        XOR     R11,R11
        MOV     RAX,0x8000000000000005
        RET
CheckFail:
        XOR     RAX,RAX
        RET
}

class CChecks
{
  U64i efiapi (*c0)();
  U64i efiapi (*c1)(U64i a);
  U64i efiapi (*c2)(U64i a,U64i b);
  U64i efiapi (*c3)(U64i a,U64i b,U64i c);
  U64i efiapi (*c4)(U64i a,U64i b,U64i c,U64i d);
  U64i efiapi (*c5)(U64i a,U64i b,U64i c,U64i d,U64i e);
  U64i efiapi (*c6)(U64i a,U64i b,U64i c,U64i d,U64i e,U64i f);
};

U64i efiapi Round0()
{
  CChecks *p=EFI_TARGETS;
  return (*p->c0)();
}

U64i efiapi Round1(U64i a)
{
  CChecks *p=EFI_TARGETS;
  U64i efiapi (*check)(U64i x);
  check=p->c1;
  return (*check)(a);
}

U64i efiapi Round2(U64i a,U64i b)
{
  CChecks *p=EFI_TARGETS;
  U64i reg R10 left=17,reg R11 right=23;
  U64i status;
  status=(*p->c2)(a++,b++);
  if (left!=17 || right!=23 || a!=2 || b!=3)
    return 0;
  return status;
}

U64i efiapi Round3(U64i a,U64i b,U64i c)
{
  CChecks *p=EFI_TARGETS;
  return (*p->c3)(a,b,c);
}

U64i efiapi Round4(U64i a,U64i b,U64i c,U64i d)
{
  CChecks *p=EFI_TARGETS;
  return (*p->c4)(a,b,c,d);
}

U64i efiapi Round5(U64i a,U64i b,U64i c,U64i d,U64i e)
{
  CChecks *p=EFI_TARGETS;
  return (*p->c5)(a,b,c,d,e);
}

I8 efiapi Narrow(U8 x)
{
  return x;
}

U64i efiapi Round6(U64i a,U64i b,U64i c,U64i d,U64i e,U64i f)
{
  CChecks *p=EFI_TARGETS;
  if (Narrow(511)!=-1)
    return 0;
  return (*p->c6)(a,b,c,d,e,f+((*p->c0)()!=0x8000000000000005));
}

#include "::/System/Boot/UEFI/Hello.HC"

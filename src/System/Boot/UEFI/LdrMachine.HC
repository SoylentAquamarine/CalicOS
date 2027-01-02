// CalicOS loader: assembler routines for the hardware, and the code that
// takes the processor from 64 to 32 bits. Calico C reference: tramp.S and the
// __asm__ lines in tools/uefi/loader.c.
//
// The compiler can't look into these routines, so it neither moves nor joins
// what they read and write. They keep to the firmware's calling convention:
// arguments in RCX and RDX, and only RAX, RCX and RDX change. LDR_CALLS holds
// their addresses, see LdrState.HC. Needs LdrKernel.HH.
#define LDR_SWITCH_AT   0x1000  //Where LDR_SWITCH runs
#define LDR_SWITCH_STACK 0x7000 //Its stack, down from here

asm {
LDR_HALT: //For good. Interrupts stay as they are
        HLT
        JMP     LDR_HALT
LDR_IN32: //Port
        MOV     EDX,ECX
        IN      EAX,DX
        RET
LDR_OUT32: //Port, value
        MOV     EAX,EDX
        MOV     EDX,ECX
        OUT     DX,EAX
        RET
LDR_IN16: //Port
        MOV     EDX,ECX
        XOR     EAX,EAX
        IN      AX,DX
        RET
LDR_OUT16: //Port, value
        MOV     EAX,EDX
        MOV     EDX,ECX
        OUT     DX,AX
        RET
LDR_READ32: //Address of a device register
        MOV     EAX,U32 [RCX]
        RET
LDR_WRITE32: //Address, value
        MOV     U32 [RCX],EDX
        RET
LDR_CPU_TABLES: //CLdrCpu to fill in
        MOV_RAX_CR3
        MOV     U64 [RCX],RAX
        SGDT    U64 8[RCX]
        SIDT    U64 18[RCX]
        RET
LDR_OWN_TABLES: //PML4
        CLI
        MOV     RAX,RCX
        MOV_CR3_RAX
        RET
LDR_TICKS: //The processor's clock
        DU8     0x0F,0x31;      //RDTSC
        SHL     RDX,32
        OR      RAX,RDX
        RET
LDR_FILL8: //Address, number of 8 bytes, two dots: fill, 8 bytes at a time, as
        //the kernel writes the screen
        MOV     U64 [RCX],R8
        ADD     RCX,8
        DEC     RDX
        JNZ     LDR_FILL8
        DU8     0x0F,0xAE,0xF8; //SFENCE: nothing may still be on its way
        RET
LDR_ENTER: //GDTR, entry: both go on to LDR_SWITCH, which was copied before
        MOV     EAX,LDR_SWITCH_AT
        JMP     RAX
        ALIGN   16,0x90

// As KStart16 would leave the processor. Runs from a copy at LDR_SWITCH_AT, so
// it must reach nothing outside itself and hold no address.
// RCX: the kernel's GDTR. EDX: CORE0_32BIT_INIT, counted from SYS_KERNEL.
LDR_SWITCH::
        CLI
        MOV     ESP,LDR_SWITCH_STACK
        MOV     ESI,EDX         //Kept until the last jump
        LGDT    U32 [RCX]
        PUSH    LDRK_CS32
        LEA     RAX,U64 [LDR_SWITCH32]
        PUSH    RAX
        REX                     //RETF with 8-byte values
        RETF
USE32
LDR_SWITCH32:
        MOV     AX,LDRK_DS
        MOV     DS,AX
        MOV     ES,AX
        MOV     SS,AX
        MOV     FS,AX
        MOV     GS,AX
        MOV_EAX_CR0             //Paging off: this leaves long mode
        AND     EAX,0x7FFFFFFF
        MOV_CR0_EAX
        MOV     ECX,0xC0000080  //EFER: long mode not enabled either
        RDMSR
        AND     EAX,0xFFFFFEFF
        WRMSR
        XOR     EAX,EAX
        MOV_CR4_EAX
        MOV_CR3_EAX
        MOV     ESP,LDR_SWITCH_STACK
        PUSH    U32 LDRK_BOOT_CS //Its base is SYS_KERNEL
        PUSH    ESI
        RETF
LDR_SWITCH_END::
USE64
        ALIGN   8,0
LDR_CALLS::
        DU64    LDR_HALT,LDR_IN32,LDR_OUT32,LDR_READ32,LDR_WRITE32;
        DU64    LDR_CPU_TABLES,LDR_OWN_TABLES,LDR_ENTER;
        DU64    LDR_TICKS,LDR_FILL8;
        DU64    LDR_IN16,LDR_OUT16;
}

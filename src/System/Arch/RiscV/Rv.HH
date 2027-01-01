/*What every RISC-V program starts with: the types KernelA.HH gives x86-64
programs, the functions the compiler makes itself, and the instructions that
have no Calico C form, as words for asm {DU32 ...;}. In such an asm a0 to a7
and t0 to t6 may be used. The first argument is at 16(s0). a0 is the result.

The ARM64 port has the same file as A64.HH; the two are joined later.
tools/tests/test_riscv.py checks the numbers here: the IC_ codes against
Compiler/CompilerA.HH and each word against its instruction.*/

#define NULL	0
#define TRUE	1
#define FALSE	0
#define I64_MIN (-0x8000000000000000)
#define I64_MAX 0x7FFFFFFFFFFFFFFF

U16i union U16
{
  I8i	i8[2];
  U8i	u8[2];
};

I16i union I16
{
  I8i	i8[2];
  U8i	u8[2];
};

U32i union U32
{
  I8i	i8[4];
  U8i	u8[4];
  I16	i16[2];
  U16	u16[2];
};

I32i union I32
{
  I8i	i8[4];
  U8i	u8[4];
  I16	i16[2];
  U16	u16[2];
};

U64i union U64
{
  I8i	i8[8];
  U8i	u8[8];
  I16	i16[4];
  U16	u16[4];
  I32	i32[2];
  U32	u32[2];
};

I64i union I64
{
  I8i	i8[8];
  U8i	u8[8];
  I16	i16[4];
  U16	u16[4];
  I32	i32[2];
  U32	u32[2];
};

class CQue
{
  CQue *next,*last;
};

//The numbers are the IC_ codes in Compiler/CompilerA.HH.
_intern 0x7E I64 Bsf(I64 bit_field_val);
_intern 0x7F I64 Bsr(I64 bit_field_val);
_intern 0x77 Bool Bt(U8 *bit_field,I64 bit_num);
_intern 0x78 Bool Bts(U8 *bit_field,I64 bit_num);
_intern 0x79 Bool Btr(U8 *bit_field,I64 bit_num);
_intern 0x7A Bool Btc(U8 *bit_field,I64 bit_num);
_intern 0x7B Bool LBts(U8 *bit_field,I64 bit_num);
_intern 0x7C Bool LBtr(U8 *bit_field,I64 bit_num);
_intern 0x7D Bool LBtc(U8 *bit_field,I64 bit_num);
_intern 0x80 U0 QueInit(CQue *head);
_intern 0x81 U0 QueIns(CQue *entry,CQue *pred);
_intern 0x82 U0 QueInsRev(CQue *entry,CQue *succ);
_intern 0x83 U0 QueRem(CQue *entry);
_intern 0x84 I64 StrLen(U8 *st);
_intern 0x1E I64 ToUpper(U8 ch);
_intern 0x1B I64 ToI64(F64 d);
_intern 0x1C F64 ToF64(I64 i);
_intern 0x1D Bool ToBool(I64 i);
_intern 0xA5 U0 SwapU8(U8 *d1,U8 *d2);
_intern 0xA6 U0 SwapU16(U16 *d1,U16 *d2);
_intern 0xA7 U0 SwapU32(U32 *d1,U32 *d2);
_intern 0xA8 U0 SwapI64(I64 *d1,I64 *d2);
_intern 0xA9 I64 AbsI64(I64 i);
_intern 0xAA I64 SignI64(I64 i);
_intern 0xAB I64 MinI64(I64 n1,I64 n2);
_intern 0xAC U64 MinU64(U64 n1,U64 n2);
_intern 0xAD I64 MaxI64(I64 n1,I64 n2);
_intern 0xAE U64 MaxU64(U64 n1,U64 n2);
_intern 0xAF U64 ModU64(U64 *q,U64 d);
_intern 0xB0 I64 SqrI64(I64 i);
_intern 0xB1 U64 SqrU64(U64 i);
_intern 0xB2 F64 Sqr(F64 d);
_intern 0xB3 F64 Abs(F64 d);
_intern 0xB4 F64 Sqrt(F64 d);
_intern 0x6C I64 GetRFlags();	//sstatus, with the interrupt switch
_intern 0x6E U0 SetRFlags(I64 d);
_intern 0x71 U8 *GetRBP();	//s0
_intern 0x73 U8 *GetRSP();
_intern 0x76 I64 GetTSC();	//The time counter

//Words for asm {DU32 ...;}
#define RVW_ARG0	0x01043503	//ld a0,16(s0)
#define RVW_ARG1	0x01843583	//ld a1,24(s0)
#define RVW_ARG2	0x02043603	//ld a2,32(s0)
#define RVW_SET_TP	0x00050213	//addi tp,a0,0
#define RVW_ECALL	0x00000073	//ecall
#define RVW_WFI		0x10500073	//wfi
#define RVW_FENCE_I	0x0000100F	//fence.i
#define RVW_A0_ZERO	0x00000513	//addi a0,zero,0
#define RVW_A1_ZERO	0x00000593	//addi a1,zero,0
#define RVW_A6_ZERO	0x00000813	//addi a6,zero,0
#define RVW_SBI_RESET1	0x535258B7	//lui a7,0x53525
#define RVW_SBI_RESET2	0x35488893	//addi a7,a7,0x354

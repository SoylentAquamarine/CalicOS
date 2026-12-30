/*What every ARM64 program starts with: the types KernelA.HH gives x86-64
programs, the functions the compiler makes itself, and the instructions that
have no Calico C form, as words for asm {DU32 ...;}. In such an asm X0 to X17
may be used. The first argument is at [X29,#16]. X0 is the result.*/

#define NULL	0
#define TRUE	1
#define FALSE	0
#define I64_MIN (-0x8000000000000000)
#define I64_MAX 0x7FFFFFFFFFFFFFFF

U16i union U16
{
  I8i i8[2];
  U8i u8[2];
};
I16i union I16
{
  I8i i8[2];
  U8i u8[2];
};
U32i union U32
{
  I8i i8[4];
  U8i u8[4];
  I16 i16[2];
  U16 u16[2];
};
I32i union I32
{
  I8i i8[4];
  U8i u8[4];
  I16 i16[2];
  U16 u16[2];
};
U64i union U64
{
  I8i i8[8];
  U8i u8[8];
  I16 i16[4];
  U16 u16[4];
  I32 i32[2];
  U32 u32[2];
};
I64i union I64
{
  I8i i8[8];
  U8i u8[8];
  I16 i16[4];
  U16 u16[4];
  I32 i32[2];
  U32 u32[2];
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
class CQue
{
  CQue *next,*last;
};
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
_intern 0x6C I64 GetRFlags();	//Interrupt masks, DAIF
_intern 0x6E U0 SetRFlags(I64 d);
_intern 0x71 U8 *GetRBP();	//X29
_intern 0x73 U8 *GetRSP();
_intern 0x76 I64 GetTSC();	//Generic timer, CNTVCT_EL0

#define A64_ARG0	0xF9400BA0	//LDR X0,[X29,#16]
#define A64_WFI		0xD503207F
#define A64_ISB		0xD5033FDF
#define A64_DSB		0xD5033B9F	//DSB ISH
#define A64_HVC		0xD4000002	//HVC #0
#define A64_TLBI	0xD508871F	//TLBI VMALLE1
#define A64_GET_EL	0xD5384240	//MRS X0,CurrentEL
#define A64_GET_SCTLR	0xD5381000
#define A64_SET_SCTLR	0xD5181000
#define A64_SET_MAIR	0xD518A200
#define A64_SET_TCR	0xD5182040
#define A64_SET_TTBR0	0xD5182000

#define A64_GET_ESR	0xD5385200	//Why an exception happened
#define A64_GET_FAR	0xD5386000	//The address that caused it
#define A64_SET_VBAR	0xD518C000
#define A64_DC_CVAU	0xD50B7B20	//Write the cache line at X0 to memory
#define A64_IC_IALLU	0xD508751F	//Forget cached instructions
#define A64_SVC		0xD4000001	//SVC #0
#define A64_BRK		0xD4200000	//BRK #0
#define A64_IRQ_ON	0xD50342FF	//MSR DAIFCLR,#2
#define A64_IRQ_OFF	0xD50342DF	//MSR DAIFSET,#2
#define A64_GET_CNTFRQ	0xD53BE000	//Ticks of the timer in a second
#define A64_SET_CNTVAL	0xD51BE300	//CNTV_TVAL_EL0: ticks until the interrupt
#define A64_SET_CNTCTL	0xD51BE320	//CNTV_CTL_EL0: 1 is on

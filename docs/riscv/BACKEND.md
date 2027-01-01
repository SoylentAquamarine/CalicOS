# RISC-V code generator: the design on paper (milestone 3)

Not written yet. This is the plan for `RvFun`, made by reading the ARM64 back end (`Compiler/Arm64.HC` on branch
`arm64/start`, 1,385 lines). The ARM64 port's first lesson was to finish the design before the code. `RvFun` is a
port of `A64Fun`, function by function: the structure stays, the instructions change. Read `Arm64.HC` beside this.

Everything below the line "Different on RISC-V" is where a plain translation would go wrong.

## The same as ARM64

- Entry: `PrsFun` (`PrsStmt.HC`) calls `RvFun(cc)` where it calls `A64Fun(cc)` on that branch, when the flags have
  `CCF_AOT_COMPILE` and `CCF_RISCV`. `RvFun` runs `OptPass012` twice, marks F64 results
  (`ICF_RES_TO_F64`/`ICF_RES_TO_INT` before `IC_RETURN_VAL`), then walks the intermediate code three times:
  pass 1 finds how many registers are needed, pass 2 where the labels are, pass 3 is final. The three passes
  must give the same number of words, or it is an error
- The expression stack: each value has a kind (in its register, a constant, frame pointer plus a number, stored
  as an argument). Constants and frame addresses wait without a register until they are used
- The frame has x86-64's offsets: argument *i* at `s0+16+8*i`, return address at `s0+8`, the caller's `s0` at
  `s0+0`, locals below, then the saved registers. `sp` is always a multiple of 16
- Calls: `IC_CALL_START` looks ahead for the size of the arguments and lowers `sp` once; each argument is stored
  at its place; `IC_CALL_END` raises `sp`. The result comes back in `a0`
- Text constants follow the function's code, filled to a multiple of 4 bytes
- `RvCompile(project,output,base)` is `A64Compile` with another flag: undefined functions and code outside
  functions are errors, 64-bit addresses in data get `base` added, the file is a plain image
- Refused at first, with an error: `Sin`, `Cos`, `Tan`, `ATan`, `Ln`, `Exp` and the power operator on F64, F32,
  `interrupt` functions, `Gs`, port I/O, x86 `asm`, global variables on the heap
- The test: the ARM64 language test (`LangTest.HC`, 415 results), compiled by the x86-64 compiler and by `RvFun`.
  The two lists must be the same. Break a copy on purpose first

## Registers

| Use | ARM64 | RISC-V |
|---|---|---|
| Expression stack, value at depth *n* | X19+*n*, 10 of them | `s1`, then `s2` to `s11`: x9, x18 to x27, **11 of them, not in one row of numbers** (a small table, not `19+r`) |
| Frame pointer | X29 | `s0` (x8) |
| Return address | X30 | `ra` (x1) |
| Work registers inside one step | X16, X17 | `t0`, `t1`, `t2` (x5 to x7) |
| Result, SBI arguments | X0 | `a0` (x10) |
| F64 work | D0, D1 | `ft0`, `ft1` |
| Zero | X31 in some instructions, which is SP in others | `zero` (x0) always. No `A64RegZ` care needed |
| Current task (`Fs`) | TPIDR_EL1 | `tp` (x4) |

## Function by function

| `Arm64.HC` | RISC-V (`RiscV.HC`), with what it writes |
|---|---|
| `A64Op`, `A64Here` | `RvOp`, `RvHere`: done |
| `A64Imm` | `RvLi`: done and tested. 1 to 8 words; the count depends on the number only |
| `A64Mov` | `addi rd,rs,0` unless the same |
| `A64AddImm` | `addi` for -2048 to 2047; else `RvLi t0` and `add` |
| `A64Adr` (address in the module) | `auipc`+`addi` with `RvEncPair`: done. Reaches 2 GB. The image needn't be loaded at a multiple of 4096 |
| `A64Branch`, `A64Label` | See "Branches" below |
| `A64CSet` | Gone: comparisons give 0 or 1 directly (`slt`, `sltu`, `seqz`, `snez`) |
| `A64Ext` (cut a value to its type) | I8: `slli 56`, `srai 56`. U8: `andi 0xFF`. I16: `slli 48`, `srai 48`. U16: `slli 48`, `srli 48`. I32: `addiw rd,rs,0`. U32: `slli 32`, `srli 32` |
| `A64Mem` | `lb lbu lh lhu lw lwu ld`, `sb sh sw sd`, distance -2048 to 2047; else the address through `t0` |
| `A64Home`, `A64Push`, `A64Reg`, `A64Addr`, `A64Res`, `A64Drop` | The same code; only the register table differs |
| `A64Int` | `add sub mul div divu rem remu sll srl sra and or xor`. `rem` exists: no second register as for ARM64's MOD |
| `A64Flt`, `A64ToD`, `A64FromD` | `fmv.d.x`, `fmv.x.d` between the stack's registers and `ft0`/`ft1`; `fadd.d fsub.d fmul.d fdiv.d`, `fsgnjn.d` for minus, `fsqrt.d`. F64 `%` as on ARM64 (divide, cut, multiply, subtract) |
| `A64Cmp`, `A64Bool` | See "Comparisons" |
| `A64Change` (`++`, `+=` and friends), `A64PtrStep`, `A64Assign` | The same shape: load, work, cut to the type, store |
| `A64LockIn`, `A64LockOut`, `A64Bit` | See "Locked steps" |
| `A64Intern` (built-in functions) | The same list. `MemCpy`, `MemSet`, `StrLen` and friends as small loops. `Fs` is `mv rd,tp` |
| `A64CallStart`, `A64StoreArg`, `A64CallEnd` | The same. The call itself: `auipc ra`+`jalr ra` (two words, 2 GB), or `jalr ra,0(r)` through a pointer |
| `A64Switch` | See "Switch" |
| `A64Enter` | `addi sp,sp,-16`; `sd ra,8(sp)`; `sd s0,0(sp)`; `addi s0,sp,0`; lower `sp` by the frame; `sd` each used `s` register |
| `A64Leave` | `sp` = `s0` less the frame when registers were saved; `ld` them; `addi sp,s0,0`; `ld s0,0(sp)`; `ld ra,8(sp)`; `addi sp,sp,16`; `ret` |
| `A64InsWords` (`asm {DU32 ...}` in a function) | The same at first; then `asm` lines go to `RvAsm` |
| `A64Convert` | `fcvt.d.l` and `fcvt.l.d ...,rtz` |
| `AsmResolve.HC`: patch of a call to a function defined later | **Two words** are patched, not one: `RvEncPair(auipc ra, jalr ra, distance)` |

## Different on RISC-V

**Branches.** A conditional branch reaches only 4 KB either way (ARM64: 1 MB), `jal` 1 MB (ARM64: 128 MB). Many
CalicOS functions are longer than 4 KB. So that no size depends on a distance, the first version writes every
jump to a label as two words: the opposite condition over a `jal` (`bge a,b,+8`; `jal zero,label`), and a plain
`jal zero,label` for an unconditional one. A function longer than 1 MB is an error. Later a pass can shorten
branches that are near; then pass 2 must run until nothing changes.

**Comparisons.** There is no flags register. `A64Cmp` returns a condition for a later instruction; `RvCmp`
returns an instruction and two registers. As a branch: `beq bne blt bge bltu bgeu`, with the operands swapped for
"greater" and "less or equal". As a value: `slt`/`sltu` (swapped, or followed by `xori 1`), `xor` then
`seqz`/`snez` for equal and not equal. F64: `feq.d`, `flt.d`, `fle.d` give 0 or 1 in a work register, then
`bnez`/`beqz`. With a value that isn't a number (NaN) all three give 0. What x86-64 Calico C gives there hasn't
been looked up: the language test must have such cases and will show. Calico C's chains (`a<b<c`) keep the middle value's
register in `cmp_r`, as on ARM64.

**Switch.** The table holds 32-bit distances from the `auipc`:

    bgeu  r,limit -> default      (two words, as every branch)
    auipc t0,0
    slli  t1,r,2
    add   t1,t1,t0
    lw    t1,24(t1)               the table starts 24 bytes after the auipc
    add   t0,t0,t1
    jalr  zero,0(t0)
    .word label0-auipc, label1-auipc, ...

**Locked steps and bits.** ARM64 has exclusive loads and stores for 1, 2, 4 and 8 bytes. RISC-V's `lr`/`sc` and
the `amo` instructions exist for 4 and 8 bytes only, **and the address must be a multiple of 4 or 8**. So:
- `LBts`, `LBtr`, `LBtc` on bit *n* at address *p*: work on the 64-bit word at `(p+n/8)&~7`, bit
  `(n+8*p)&63` counted from there; `amoor.d`, `amoand.d` or `amoxor.d` with the mask; the old bit is the result
- `lock` on `I64`/`U64`: `amoadd.d` and the others where the address is a multiple of 8; on `I32`: `amoadd.w`
- `lock` on 1 or 2 bytes, or at an odd address: an `lr.d`/`sc.d` loop on the word around it with a mask. The
  kernel uses this rarely; it can be refused with an error first, and the refusals counted
- Without `lock`, `Bts` and friends are plain load, change, store

**Division.** By zero gives -1 (remainder: the first number) and no exception; the smallest number divided by -1
gives itself. x86-64 raises an exception in both cases. ARM64 gives 0 for the first. Code that counts on the
exception needs a test in front, and the language test will differ from x86-64 exactly there, as it does on ARM64.

**F64 to a whole number.** `fcvt.l.d` gives the largest or smallest number when the value doesn't fit, x86-64
gives the smallest. Another place where the lists may differ.

**Small variables.** As on ARM64, a value of `U8` to `I32` is cut to its size after each step. x86-64 Calico C
doesn't always do that for a variable in a register.

**New code in memory.** After writing code and before running it: `fence.i`. Not needed for `RvCompile`
(the image is loaded by the boot firmware), needed from milestone 6 on.

**32-bit values** live in registers with their sign extended (`addiw` and the `w` forms do that by themselves).
An unsigned 32-bit value must be widened with `slli 32`, `srli 32` before it is used as 64 bits.

## As built: `RiscVFun.HC` (1 Jan 2027)

`RvFun` is written after the tables above. Where it differs from them, this section counts.

- **Work registers of one step:** `a1` to `a5`, `t1`, `t2`; `t0` belongs to the pieces in `RiscVGen.HC` (far
  loads and stores, large numbers); F64 work in `ft0` to `ft3`
- **Switch:** as above, with `a1` and `t2` in place of `t0` and `t1`
- **Locked bits** (`LBts`, `LBtr`, `LBtc`, and `lock Bts(...)`): one `amoor.w`, `amoand.w` or `amoxor.w` on the
  4 bytes at a multiple of 4 that hold the bit. 4 bytes, not 8, so that a bit field of 4 bytes at the end of a
  page is safe. **`lock` on a variable:** an `lr`/`sc` loop, for 4 and 8 bytes only, and the variable must lie
  at a multiple of its size (the processor refuses it otherwise). 1 and 2 bytes are refused by the compiler
- **`Bsf`, `Bsr`:** RV64GC has no counting instruction. A loop of four instructions for each bit; -1 for zero
- **The result of `=` and of `+=` and friends is the whole value** (Calico C 0.14), also what doesn't fit into
  the variable. `++b` and `--b` give what is in the variable afterwards. The ARM64 port cuts all of these to the
  variable's size: when the two are joined, ARM64 follows 0.14
- **F64 `%`:** divide, cut towards zero through a whole number, multiply and subtract in one rounding
  (`fnmsub.d`), then the sign of the first number. Wrong when the quotient doesn't fit into 63 bits
- **F64 comparisons:** `==` and `!=` compare the bits, as on x86-64. The others are false when one side is not
  a number (x86-64: true, the reading review of 1 January says)
- **Division by zero** gives -1 and no exception. Not decided: a test in front of each division that stops the
  program, as x86-64 does by itself
- **A function that is called before it has a place** (`extern`, or one that follows): `RvFun` writes two empty
  words and notes their address in the function's list, as the ARM64 port does. `RvCallFill` writes `auipc` and
  `jalr` there. Today the test driver calls it; later the hook in `AsmResolve.HC` does. A function that calls
  itself needs none of this
- **The rules of the reading review** (`RiscVFun.HC` lists them at its top): they hold by construction, because
  every load widens to 64 bits, every store has the variable's width, and all arithmetic is on 64 bits.
  `tools/tests/riscv/RuleRv.HC` checks them with results known beforehand

## Hooks in shared compiler files (none made yet)

| File | Change | Note |
|---|---|---|
| `CompilerA.HH` | `#define CCF_RISCV 0x40000000000` after `CCF_EFI` | ARM64 adds `CCF_ARM64` on the line before: merge by hand |
| `PrsStmt.HC`, `PrsFun` | `if (AOT && RISCV) RvFun(cc); else ...` | Same place as ARM64's hook |
| `AsmResolve.HC` | The two-word patch of forward calls; an undefined function is an error | Same place as ARM64's |
| `Asm.HC`, `PrsAsmBlk` | In a RISC-V project: hand the lines to `RvAsm`; an x86 instruction is an error | Same place as ARM64's |
| `Compiler.PRJ` | `RiscV.HC` must move in front of `PrsStmt`, or `RvFun` gets an `extern` line | Today it is the last line |

Each of these is inside `if (cc->flags&CCF_RISCV)`, so x86-64 code stays the same; prove it again with
`tools/tests/codegen/run.sh` (PROGRESS.md, step 4, says how, and which four places that test always lists).

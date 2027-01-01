# RISC-V port: progress

Branch `claude/riscv`, worktree `~/Projects/cl-riscv`. The plan is [PLAN.md](PLAN.md). Newest entry first.
Another session can go on from "Next" below.

## Now (1 Jan 2027, 10:40)

- **Done:** the plan (PLAN.md), the code generator's design (BACKEND.md), the assembler in the compiler
  (`Compiler/RiscV.HC`), a hello image, the first layer of the code generator (`Compiler/RiscVGen.HC`, not in the
  compiler yet), and the tests (`tools/tests/test_riscv.py` on Linux, `tools/tests/riscv_vm.py` in CalicOS)
- **x86-64:** code compared and the same (step 4, on `main` at ecce84b). A full two-stage build of this branch
  (83560a6) passed and started its desktop. `main` was merged after that (step 5); **the comparison and the full
  build haven't been repeated on the merged tree.** The merge changed no file of this branch but the changelog
- **Not tested:** anything in QEMU for RISC-V (not installed) or on a real RISC-V processor
- **Needs Steve:** `sudo pacman -S qemu-system-riscv qemu-system-riscv-firmware`; then
  `~/bin/vmslot run python3 -B tools/tests/riscv_vm.py IMAGE` runs the hello image there by itself
- **Next:**
  1. With QEMU: the hello must print its two lines and switch off. If not, that comes first
  2. `RvFun` after BACKEND.md on top of `RiscVGen.HC`: the expression stack (`A64Home`, `A64Push`, `A64Reg`),
     then `A64One`'s cases in the order of the language test. F64, locked steps and `switch` last
  3. The hooks in shared compiler files (BACKEND.md, last table), each inside `if (cc->flags&CCF_RISCV)`; then
     the x86-64 comparison again with `tools/tests/codegen` (`bash` in front of the scripts; take a new base from
     the merged `main` for both sides; the four places in step 4 are always listed)
  4. The language test (`LangTest.HC` of the ARM64 branch) must move to a shared place first: ask the main session

## Log

**1 Jan 2027, step 6 (10:51). The expression stack.**
- `RiscVGen.HC` got `CRvGen`, `RvHome`, `RvPush`, `RvValReg`, `RvValZ`, `RvValAddr`, `RvValRes`, `RvDrop`: the
  twins of `A64Home` to `A64Drop`. Constants and frame addresses wait without a register
- Run once in CalicOS and the small machine: `local=40+2` was stored as 42, three registers counted, the stack
  empty at the end. **That same run failed another check, by a mistake in the test program, not in the pieces:**
  the expression was three deep and the test function saved only two registers, so `s3` came back changed.
  (`RvFun` will save as many as pass 1 counted.) The test program now saves three, and checks the zero register
  by writing 42 first. **The corrected test had not run when this was written: all places were taken.** Run
  `~/bin/vmslot run python3 -B tools/tests/riscv_vm.py build/calicos-83560a6.raw` first thing next time


**1 Jan 2027, step 5. `main` merged, and the first layer of the code generator.**
- Merged `main` (202b16b) on the main session's word: it has the compiler repairs in `OptPass4.HC`, `BackA/B/C`
  and others. One conflict, in the compiler changelog; both entries kept
- `src/System/Compiler/RiscVGen.HC` (about 270 lines): `RvMov`, `RvAddImm`, `RvExt` (cut to a type), `RvMem`
  (loads and stores of every width, far ones through `t0`), `RvInt` (arithmetic), `RvSet` and `RvBranch`
  (comparisons as a value and as a branch of fixed size), `RvJump`, `RvCall`, `RvCallReg`, `RvEnter`, `RvLeave`
  (the frame with x86-64's offsets), `RvSReg` (the 11 stack registers). **Not in `Compiler.PRJ`, no shared
  compiler file touched**, so what a build makes is unchanged
- Test: `tools/tests/riscv/RvGenT.HC` makes a program of these pieces in CalicOS (a far add, four cuts, a far
  store and a byte load, two comparisons, a branch, a call into a function with a frame that changes and restores
  two saved registers). The image runs in `rvsim.py`; 11 registers and `sp` must hold the expected numbers.
  **Passed on the first run**, on the image built from this branch (which also shows that image starts and works)
- *The test of the test:* with `RvLeave` reading the saved registers from 8 bytes too high, the test fails
  (`s1` and `s2` come back as 7 and 0). Restored


**1 Jan 2027, step 4. In the compiler, and x86-64 unchanged.**
- `Compiler.PRJ` includes `RiscV.HC` as its last line; `CompilerB.HH` declares `RvAsmBuf` and `RvAsmFile` at its
  end. No other compiler file is touched, and no x86 code path calls into `RiscV.HC`
- **The compiler still builds itself.** `tools/tests/codegen/newcc.sh` on the image of 8d4e8ff: compiler from
  `main`'s sources (ecce84b) 131,858 bytes packed; from this branch 139,163 (7,305 more). Both: 0 errors, 9
  warnings (the same 9), and the second and third generation are the same file
- **The x86-64 code is the same.** `tools/tests/codegen/run.sh` with `FULL=1`, old compiler (A, `main` at ecce84b)
  against new (B, this branch), both run on the same image, so the base is the same on both sides:
  - the kernel compiled by A and by B: the same bytes but for 4 bytes of compile time
  - the compiler compiled by A and by B (the image's sources): the same file
  - 497 program files, 5,025 functions, 2,483,693 bytes of code: the same, after 53,190 addresses that only moved
  - 4 places are listed as different: `WinFrameDrag` (in `WinMgr.HC`, and again in `MakeAdam.HC`) and `R3Net` (in
    `Host.HC` and `Allow.HC`), 3 bytes each, inside an address. **They are not from this change:** the control run,
    compiler A against compiler A with its code moved by 1 MB (`PAD=1000000`), lists exactly the same 4 places, and
    so does A against the image's own compiler. The comparison can't read two forms of a moved address there:
    `wf_dbl_task=NULL` (the variable isn't where the dump's list of symbols has it) and `lea r8,[rsi-address]`
  - *For the main session:* `run.sh`'s own text says base against base with `PAD` must give no difference. With
    this image it gives these 4. That is a gap in `tools/tests/codegen/compare.py`, not looked into further here
- *What went wrong:* the scripts in `tools/tests/codegen` aren't executable (`bash script` works). One run was
  refused because two other `sq-` machines were running; it left an old serial file that looked like a result.
  Repeated. The first dumps had signed up with the worktree's older `tools/vmslot.sh`; stopped and done again with
  `~/bin/vmslot` when the main session said so
- *Note from the main session (1 Jan):* a repair in `OptPass4.HC` (known problem 95) is coming on `claude/assign`
  and changes x86 code where it was wrong. This comparison is not touched by it, because both sides were built
  from the same `main`. **After merging a `main` that has the repair, take a new base for both sides.** This
  branch doesn't touch `OptPass4.HC`


**1 Jan 2027, step 3. The assembler in Calico C, and the hello program.**
- `src/System/Compiler/RiscV.HC` (about 800 lines): encoders for the six instruction layouts, `RvLi` (any
  64-bit number in 1 to 8 instructions), and a two-pass text assembler with labels. One table line for each form.
  RV64I, M, A, D, Zicsr, Zifencei, supervisor instructions, the usual short names. Public: `RvAsmBuf`, `RvAsmFile`
- `src/System/Arch/RiscV/Hello.TXT` and `Hello.HC`: a 360-byte image with the Linux RISC-V boot header. It prints
  one line through SBI (debug console, or the old putchar where that is missing) and one straight to the 16550
  serial port, then switches off through SBI
- `tools/tests/riscv_vm.py` with `tools/tests/riscv/RvT.HC`: CalicOS in QEMU (x86-64) compiles `RiscV.HC` from the
  tree and assembles all test lines. **First run: all passed.** 2,196 cases give the same words as the second
  assembler, 295 are refused by both, 0 wrong, of 2,491. The hello image is byte for byte the second
  assembler's, and prints both lines in the small machine with the new and the old SBI console
- *The test of the test:* because it passed at once, two places were broken on purpose (the fixed bits of `sraw`,
  one bit of the branch distance). The test then failed with 88 wrong cases and a hello that doesn't run. Restored
- **Not tested: QEMU for RISC-V and any real RISC-V processor.** The test says so in its output and runs the
  QEMU part by itself once `qemu-system-riscv64` exists
- *Decisions:* the assembler reads text (its own small reader), not the compiler's tokens, so that it can be
  tested alone; `asm {}` blocks of a RISC-V project will hand it their lines (milestone 2). Only 4-byte
  instructions. A number as a branch target is a distance, as in LLVM. Limits: 255 characters a line, 31 a name,
  512 labels
- *Unrelated, seen on the way:* `tools.tests.test_smoke` fails one check on `main` too (a `$` in the text made by
  `tools/qemu/smoke.py`). Not touched


**1 Jan 2027, step 2. The tools on Linux, before any Calico C.**
- `tools/riscv/rvref.py`: a second assembler in Python, written from the specification's tables
- `tools/riscv/rvsim.py`: a small RV64IM machine in Python that answers SBI calls, to run boot programs without QEMU
- `tools/riscv/rvcases.py`: 2,488 test lines (1,312 single instructions, 881 other lines that must assemble, 295
  that must be refused) and three programs with labels
- `tools/tests/test_riscv.py`: 8 tests, all pass. 41 instruction words worked out by hand; **LLVM's assembler
  (`llvm-mc` 23.1, already installed) gives the same word for all 1,312 single instructions** and the same bytes
  for four whole programs; every `li` puts the right number in the register when run
- *Found on the way:* LLVM writes `lui`+`addi` where we write `lui`+`addiw` for some numbers. Both give the right
  number; the test runs ours. For `fcvt.d.w` and `fcvt.d.wu` the rounding field has no meaning; LLVM writes 0
  there, and so do we
- *The test of the test:* a hello image with one instruction changed (`sub` to `add`) doesn't print the lines

**1 Jan 2027, step 1. Read, then planned.**
- Read AGENTS.md, the rules for side jobs, the separation plan, and the ARM64 port (branch `arm64/start`, its
  `docs/ARM64.md`, `Arm64.HC`, `tools/arm64/run.sh`). ARM64 is **not in main**; this port uses the same split
- `qemu-system-riscv64` is **not installed**. Arch packages: `qemu-system-riscv` and `qemu-system-riscv-firmware`
  (found with `pacman -Ss`; not installed by the agent)
- Counted what depends on the processor (PLAN.md section 2)

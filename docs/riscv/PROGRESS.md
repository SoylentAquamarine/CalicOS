# RISC-V port: progress

Branch `claude/riscv`, worktree `~/Projects/cl-riscv`. The plan is [PLAN.md](PLAN.md). Newest entry first.
Another session can go on from "Next" below.

## Now (1 Jan 2027, 12:15)

- **Done:** the plan (PLAN.md), the design (BACKEND.md), the assembler in the compiler (`Compiler/RiscV.HC`), a hello
  image, and **the code generator: `RvFun` makes whole functions** (`Compiler/RiscVGen.HC` and `RiscVFun.HC`; neither
  is in the compiler yet, and no shared compiler file calls them)
- **Seen working** (in CalicOS on x86-64, which compiles for RISC-V; the result run in the small machine
  `tools/riscv/rvsim.py`): the ARM64 port's language test prints the same 415 lines as on x86-64; 61 of 61 rules
  with known results are right; 6,470 of the x86-64 compiler's 6,610 assignment tests are right and the other
  140 don't apply (step 7)
- **x86-64:** no shared compiler file changed since step 4. The comparison and the full build haven't been
  repeated on the tree with `main` merged (step 5)
- **Not tested:** anything in QEMU for RISC-V (not installed) or on a real RISC-V processor. The small machine is
  my own program: it and the code generator could share a wrong idea of an instruction. LLVM's assembler checks
  the numbers of the instructions, not what they do
- **Needs Steve:** `sudo pacman -S qemu-system-riscv qemu-system-riscv-firmware`; then
  `~/bin/vmslot run python3 -B tools/tests/riscv_vm.py IMAGE` runs the hello image there by itself. (The images
  of the language test are not started in QEMU by the test yet: next step 1)
- **Next:**
  1. With QEMU: the hello, then `LangRv.IMG` and `RuleRv.IMG` there (add them to `riscv_qemu()` in the test).
     If QEMU disagrees with the small machine, that comes first
  2. When the repairs of `OptPass012`, `OptPass3`, `OptPass4`, `BackB`, `BackC` (job `claude/ccfix3`) are in
     `main`: merge, then the hooks in shared compiler files (BACKEND.md, last table), each inside
     `if (cc->flags&CCF_RISCV)`. `RiscVGen.HC` and `RiscVFun.HC` go into `Compiler.PRJ`, `RvCompile` moves from
     the test driver into the compiler, `tools/tests/riscv/RvDrive.HC` is deleted. Then the x86-64 comparison
     with `tools/tests/codegen` (`bash` in front of the scripts; a new base from the merged `main` for both
     sides; the four places in step 4 are always listed). The five "fe" rules of step 7 must be right then
  3. What `RvFun` doesn't know yet: `lock` on 1 and 2 bytes, `Gs`,
     `try`/`catch` (`IC_GET_LABEL`), the power operator, interrupt functions, `asm` with RISC-V instructions
     inside a Calico C file (`RvAsm` is there, the hook isn't), ports (`InU8`: none on RISC-V)
  4. Milestone 3 of PLAN.md: traps and the timer through SBI, then memory (Sv39)
  5. Join with the ARM64 port: `Rv.HH` and `A64.HH` share their first half, `LangTest.HC` is the same file twice

## Log

**1 Jan 2027, step 7 (10:55 to 12:15). `RvFun`: whole functions, and the first proof.**
- `src/System/Compiler/RiscVFun.HC` (about 1,000 lines), after `A64Fun` of the ARM64 port and BACKEND.md:
  arithmetic, F64, comparisons and chains, assignments, `++` and `+=`, bit functions, the built-in functions,
  calls (also through a pointer, with many arguments, with `...`), `switch` with `start:`/`end:`, the frame. The
  section "As built" in BACKEND.md says where it differs from the design and from ARM64
- **No shared compiler file is touched.** Until the parser has its switch, `tools/tests/riscv/RvDrive.HC` stands
  in for it in the tests: it reads a project one statement at a time and hands each function to `RvFun`. It
  reaches the compiler's own functions (`PrsType`, `PrsStmt`, `OptPass012`, ...) through `extern` lines
- New for a RISC-V program: `src/System/Arch/RiscV/Rv.HH` (types, built-in functions, instructions as words),
  `Boot.HC` (the boot header, stack 8 MB above the image, F64 registers switched on), `Virt.HC` (serial port,
  power off through SBI)
- The small machine learned the F64 and atomic instructions the generator uses. It stops if a program uses F64
  with the F64 registers switched off, as hardware would
- **Tests on Linux** (`python3 -B -m unittest tools.tests.test_riscv`, 12 tests, all pass): new are every
  instruction written as a number in `RiscVFun.HC`, `Rv.HH` and `Boot.HC` against LLVM's assembler (and the second
  assembler where it knows the instruction); the IC_ numbers in `Rv.HH` against `CompilerA.HH`; the small
  machine's new instructions on a program with known results
- **Run 1 in CalicOS:** the corrected test of step 6 passed (pieces: all 11 registers and `sp` as expected;
  expression stack: the local holds 42 and 0). The new part failed, and the driver's own check said why: "54
  functions, 4 of them for RISC-V". The compiler's `PrsStmt` goes on from one declaration to the next by itself,
  so most functions went to the x86-64 passes. The driver now handles each kind of statement itself. The test
  script also printed "all passed" in spite of the failed checks: corrected
- **Run 2 in CalicOS** (image `calicos-83560a6`, the driver and `RvFun` compiled there from this tree):
  - **The language test of the ARM64 port** (`tools/tests/riscv/LangTest.HC`, copied without a change from
    `arm64/start` at 5730d00; the file says so): compiled for RISC-V, run in the small machine (836,356
    instructions), it printed **the same 415 lines as the same source on x86-64**
  - **The rules** (`tools/tests/riscv/RuleRv.HC`): cases of the reading review of the x86-64 compiler, where x86-64
    was wrong, so the right results are written in the test. **43 of 43 right**: one bit outside a small
    variable, bit tests on small and signed values, shift by 0, `%` of a negative number, the upper half of a
    64-bit variable, `h=(*p+=x)` with F64, `f++`, the whole value as the result of an assignment
  - **5 more rules depend on `OptPass012`, which both processors share, and all 5 are wrong**, exactly as the
    review found on x86-64: `x%=8` of -5 gives 3, `a=i*1.0` gives the bits of 5.0, `x<<32<<32` gives `x`,
    `x>>40>>40` gives `x>>16`. The test lists them and doesn't count them. They must turn right by themselves
    when the repair of `OptPass012` is merged
  - The 6,610 assignment tests of the x86-64 compiler (`tools/tests/codegen/assign.py`, Calico C 0.14) in a frame
    for RISC-V didn't compile: the frame lacked `AgSave`. Added; run 3 tries again
- **Runs 3 and 4 in CalicOS** (same image, 11:50 and 12:00):
  - Rules: 18 more cases for paths the first programs didn't reach (`lock` on 4 bytes, `switch` without a check
    of its bounds, `Bsf`/`Bsr` at both ends, F64 `%`, `ToI64` of a number too large, a loop whose ends are more
    than 4 KB apart, `Fs->member` read in one step). **61 of 61 right**
  - **Compiling the language test twice gives the same file** (18,884 bytes)
  - **The assignment tests of the x86-64 compiler** (`tools/tests/codegen/assign.py`, made for Calico C 0.14: the
    result of `=`, `+=`, `++` with every size, place and use; neighbours of the variable checked), in a frame
    that prints through the serial port: `AssignMem` **4,380 of 4,380**, `AssignLoc` **1,339 of 1,339**,
    `AssignMore` **751 right; 140 set apart**. The 140 read a small register variable as 8 bytes (`b(I64)`,
    with `U8 reg b`). On RISC-V every local is in memory, where the other 7 bytes aren't the variable's. The
    test generator leaves the same cases out of its file for x86-64 with all variables in memory. Among the 751
    are the 12 comparisons of a small variable in memory with a constant, which x86-64 gets wrong (its "known
    problem 96")
  - **LLVM's disassembler knows every instruction that ran** in the small machine: 4,185 different words, none
    unknown. This checks that the generator's output is RISC-V, not that it does the right thing
  - Run 3 failed first on the frame (it didn't call the first group). The frame now checks its own count
- The test has a break-on-purpose mode (`riscv_vm.py IMAGE break`): two
  faults are put into a copy of `RiscVFun.HC` (a signed shift made unsigned; `+=` stores 8 bytes into any
  variable). **Run 6: the checks failed as they should**: the rules program stopped on a wild address, the
  language test differed in 1 line of 415 (`shrc`), `AssignMem` had 400 or more of 4,380 wrong, `AssignLoc` and
  `AssignMore` stopped on a wild address. The checks that don't look at results stayed green. The run's last
  line still said "wrong", because it allowed fewer failed checks than came; corrected, not run again
- **Run 5** (12:15, the tree as committed): all of the above again in one run, "all passed"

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

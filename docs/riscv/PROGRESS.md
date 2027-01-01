# RISC-V port: progress

Branch `claude/riscv`, worktree `~/Projects/cl-riscv`. The plan is [PLAN.md](PLAN.md). Newest entry first.
Another session can go on from "Next" below.

## Now

(filled in at the end of each step)

## Log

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

# RISC-V port: progress

Branch `claude/riscv`, worktree `~/Projects/cl-riscv`. The plan is [PLAN.md](PLAN.md). Newest entry first.
Another session can go on from "Next" below.

## Now

(filled in at the end of each step)

## Log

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

# RISC-V port: progress

Branch `claude/riscv`, worktree `~/Projects/cl-riscv`. The plan is [PLAN.md](PLAN.md). Newest entry first.
Another session can go on from "Next" below.

## Now

(filled in at the end of each step)

## Log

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

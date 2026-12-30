# Progress: ARM64 port

Branch `arm64/start`. Design, audit and limits: `docs/ARM64.md` on that branch. Done by the main Claude session (Opus), not by a subagent.

**Rules from Steve (30 Dec):** own worktree, follow the architecture separation plan, Calico C only (no C, no ELF), test in QEMU, stay off main, the roadmap and files other jobs use.

## Now (30 Dec 2026, 01:30)

- **Works:** CalicOS's own compiler makes ARM64 programs. They start on QEMU's `virt` board with a serial port and the MMU on. A language test gives the same 415 results as on x86-64
- **Running:** a full two-stage x86-64 build of the branch, to show that nothing else changed. Stage 1 has passed
- **Next:** exceptions, interrupts and timer, then memory and tasks
- **Not there yet:** interrupts, tasks, disk, screen, `Sin` and similar, an ARM64 assembler, any real ARM64 computer. Phase 3 of the plan (splitting the x86-64 kernel) hasn't started

## Log

**30 Dec, 01:21. First version committed** (c813742). New: `Compiler/Arm64.HC`, 1385 lines; `System/Arch/Arm64`; `tools/arm64/run.sh`, which rebuilds the compiler, makes the programs and compares, in 40 s.
- *How it went:* the design was finished on paper by reading the compiler before any code was written. The compiler then built on the first try and the first ARM64 program ran on its first start
- *Real bug found by the comparison:* one. The F64 remainder lost the sign of a zero. Fixed
- *Caught before the first run:* eight lines written with C's operator order instead of Calico C's
- *Mistakes in the test itself:* four. A function pointer variable with a starting value, a name (`pi`) already in use, a cast on an array, and a `return` inside a switch's `start` part, which the manual forbids. Three of them stopped or crashed the x86-64 side
- *Time lost:* the runner waited 2 minutes after each error. Now 30 s, with a screenshot
- *Difference found and kept:* a small variable in a register isn't cut to its size on x86-64. ARM64 always cuts it

**30 Dec, about 01:05. Started.** Worktree made; QEMU for ARM64 and its firmware installed on the ThinkStation.

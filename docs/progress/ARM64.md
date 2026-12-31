# Progress: ARM64 port

Branch `arm64/start`. Design, audit and limits: `docs/ARM64.md` on that branch. Done by the main Claude session (Opus), not by a subagent.

**Rules from Steve (30 Dec):** own worktree, follow the architecture separation plan, Calico C only (no C, no ELF), test in QEMU, stay off main, the roadmap and files other jobs use.

## Now (31 Dec 2026, 09:44)

- **Paused** since 30 December, behind the core OS work. Nothing below has changed since then. Steve allows the merge into `main` once its tests and the start-up checks pass
- **Works, in QEMU:** CalicOS's own compiler makes ARM64 programs; serial port, MMU, exceptions, interrupts, timer, memory size from the board, and tasks that the timer switches. The language test gives the same 415 results as on x86-64
- **x86-64 is unharmed:** the full two-stage build of the first version (c813742) passed and reached the desktop. The compiler hasn't changed since
- **Next:** the kernel's own memory and task code, compiled for both processors. That starts phase 3 (splitting shared from x86-64 code) and changes kernel files, so it has to be timed around the other jobs
- **Not there yet:** disk, screen, several processors, `Sin` and similar, an ARM64 assembler, any real ARM64 computer

## Log

**30 Dec, 01:33. Exceptions, interrupts, timer and tasks** (cac5c91 and the commit after it). A new test, `SysTest.HC`, with ten checks.
- *How it went:* passed on its first run, which was suspicious, so one instruction in a copy was broken on purpose
- *Mistake by Claude:* the document already said "the test fails when a register is restored wrongly" and was pushed before the result was read. The broken copy had in fact passed. Corrected in the next commit
- *Why it passed:* QEMU interrupts only between blocks of instructions, never in the middle of a calculation. With one-instruction blocks both broken copies fail and the good one passes. The runner now always does it that way
- *Lesson:* break it on purpose before trusting a new test, and read the result before writing it down

**30 Dec, 01:30. Full x86-64 build of the branch passed**, both stages.

**30 Dec, 01:21. First version committed** (c813742). New: `Compiler/Arm64.HC`, 1385 lines; `System/Arch/Arm64`; `tools/arm64/run.sh`, which rebuilds the compiler, makes the programs and compares, in 40 s.
- *How it went:* the design was finished on paper by reading the compiler before any code was written. The compiler then built on the first try and the first ARM64 program ran on its first start
- *Real bug found by the comparison:* one. The F64 remainder lost the sign of a zero. Fixed
- *Caught before the first run:* eight lines written with C's operator order instead of Calico C's
- *Mistakes in the test itself:* four. A function pointer variable with a starting value, a name (`pi`) already in use, a cast on an array, and a `return` inside a switch's `start` part, which the manual forbids. Three of them stopped or crashed the x86-64 side
- *Time lost:* the runner waited 2 minutes after each error. Now 30 s, with a screenshot
- *Difference found and kept:* a small variable in a register isn't cut to its size on x86-64. ARM64 always cuts it

**30 Dec, about 01:05. Started.** Worktree made; QEMU for ARM64 and its firmware installed on the ThinkStation.

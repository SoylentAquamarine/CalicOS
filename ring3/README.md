# Ring 3 prototype

`R3.HC` runs a small program in ring 3, loaded at run time with no kernel change beyond step 1
(see [docs/PROTECTION.md](../docs/PROTECTION.md)). `R3Test.HC` holds test programs written by hand
in machine code.

```
ExeFile("R3.HC"); ExeFile("R3Test.HC"); R3TestAll;
```

Each program runs in a task of its own (`R3Spawn`, `R3Wait`, `R3Stop`; `R3Run` does both).
Several can run at once. What it does:

- **Its own address space.** A top-level page table of its own. Entry 0, the kernel and all of
  memory, is shared but closed to ring 3. Entry 1 (512 GB up) is the program's: its code,
  read-only, at 512 GB, and 16 KB of stack at the top of the first 2 MB.
- **System calls** through `syscall`, Linux's x86-64 numbers and registers: `write` to fd 1 or 2
  (the buffer is checked and copied first) and `exit`. Anything else returns `-ENOSYS`.
- **Faults end the program, not the system:** divide by zero, a bad instruction, a protection
  fault or a page fault in ring 3 returns -1 from `R3Run`, with a message.
- **Preemption:** a timer tick that lands in ring 3 makes the program give up its turn, so a
  program that loops for ever doesn't hold up its processor. Old ring 0 programs still take turns
  as before.
- **A hole closed on the way:** the kernel's timer handler always resumes the interrupted code
  through the task switcher, which uses the ring 0 code segment. A tick landing in ring 3 would
  have carried on running the program in ring 0. The timer is now wrapped: from ring 3 it runs the
  kernel's handler on a ring 0 frame, then gives up the turn and goes back to ring 3 itself.
- On entry from ring 3 no register is free, so the program's stack pointer is parked for a moment
  in the running task's `CTask.rsp`, which holds nothing while a task runs.
- `syscall` and `sysret` load fixed segment numbers 8 bytes apart. The kernel's segment table
  spaces its entries 16 bytes apart, with the second half of each empty, so two of those halves
  are filled: 0x48 (ring 0 data) and 0x78 (ring 3 code).

Tested in QEMU, 28 December 2026: all 10 tests pass (`R3TestAll; R3TestMore;`).

| Test | Program | Result |
|---|---|---|
| hello | writes a line, exits with 42 | printed, 42 |
| kread | reads kernel memory | page fault, ended |
| cli | turns interrupts off | protection fault, ended |
| ud2 | an invalid instruction | ended |
| div0 | divides by zero | ended |
| badptr | asks write to print kernel memory | -14 (EFAULT), nothing printed |
| codewr | writes to its own code | page fault, ended |
| nosys | an unknown system call | -38 (ENOSYS) |
| spin | loops for ever, on the same processor as the test | 291 ticks taken from it in 0.3 s, the test kept running, stopped on request |
| three | three hello programs at once | all three print and exit with 42 |

Found on the way: a `$` in a comment hides the rest of a source file (TempleOS files are DolDoc
documents, where `$` starts a command). Freeing pages from `MAllocAligned` faulted in the kernel after a program had
run, so all of a program's pages now come from one block, freed once.

## Task manager

`TaskMgr.HC`, run with `TaskMgr;` in a terminal (load all three files into Adam first, so its
handlers and names outlive the task that loaded them:
`Adam("#include \"R3.HC\"\n#include \"R3Test.HC\"\n#include \"TaskMgr.HC\"\n");`).
Every task on every processor, refreshed each second: processor, name, ring, share of its
processor over the last 1024 timer ticks (the timer wrapper notes who was running at each tick),
and memory. Up/Down chooses, E ends the chosen task, Esc closes. A ring 3 program always stops; an
old ring 0 task is asked to end, as Ctrl-Alt-X does. The system's own tasks can't be ended there.

Tested in QEMU: a looping ring 3 program shows as ring 3, 100% of processor 1, and E ends it.
It also showed an unnamed task using 97% of processor 0 while the desktop sits idle: to look into.

Not yet: the real machines, `FS`/`GS` safety against a hostile
program, no-execute pages, a program killed from outside (its pages are kept, not freed, so its
page tables can't be reused while still loaded). Then into the kernel.

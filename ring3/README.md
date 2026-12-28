# Ring 3 prototype

`R3.HC` runs a small program in ring 3, loaded at run time with no kernel change beyond step 1
(see [docs/PROTECTION.md](../docs/PROTECTION.md)). `R3Test.HC` holds test programs written by hand
in machine code.

```
ExeFile("R3.HC"); ExeFile("R3Test.HC"); R3TestAll;
```

What it does, for one program at a time, in the task that calls `R3Run(code,len)`:

- **Its own address space.** A top-level page table of its own. Entry 0, the kernel and all of
  memory, is shared but closed to ring 3. Entry 1 (512 GB up) is the program's: its code,
  read-only, at 512 GB, and 16 KB of stack at the top of the first 2 MB.
- **System calls** through `syscall`, Linux's x86-64 numbers and registers: `write` to fd 1 or 2
  (the buffer is checked and copied first) and `exit`. Anything else returns `-ENOSYS`.
- **Faults end the program, not the system:** divide by zero, a bad instruction, a protection
  fault or a page fault in ring 3 returns -1 from `R3Run`, with a message.
- `syscall` and `sysret` load fixed segment numbers 8 bytes apart. The kernel's segment table
  spaces its entries 16 bytes apart, with the second half of each empty, so two of those halves
  are filled: 0x48 (ring 0 data) and 0x78 (ring 3 code).

Tested in QEMU, 28 December 2026: all 8 tests pass, twice running.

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

Found on the way: freeing pages from `MAllocAligned` faulted in the kernel after a program had
run, so all of a program's pages now come from one block, freed once.

Not yet: one program per task with several at once, preemption (step 6), the task manager,
other processors, `FS`/`GS` safety against a hostile program, no-execute pages. Then into the
kernel.

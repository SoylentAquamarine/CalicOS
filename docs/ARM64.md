# ARM64 port

Started 30 December 2026 on branch `arm64/start`. It follows [ARCHITECTURE-SEPARATION.md](ARCHITECTURE-SEPARATION.md). Everything in the system is Calico C: no C, no ELF, no assembler from outside. LLVM's tools were used on Linux only to check instruction numbers.

## State

| Phase | State |
|---|---|
| 1. Audit | First version, below |
| 2. Contracts | Draft, below |
| 3. Split x86-64 along those lines | Not started. Needs changes in files other jobs use, so it waits for a good moment |
| 4. ARM64 on a virtual board | Compiler makes ARM64 programs; they start in QEMU with serial port, MMU, exceptions, interrupts, timer, memory size and tasks that the timer switches. Next: the shared kernel's memory and tasks |
| 5. Shared programs | Not started |

**Tested:** `tools/arm64/run.sh BASE.raw`, 40 seconds. CalicOS in a virtual PC compiles its own compiler, then two ARM64 programs; QEMU's `virt` board (Cortex-A72) starts them. The language test, `src/System/Arch/Arm64/LangTest.HC`, prints 415 results, the same on both.
`SysTest.HC` checks the rest: a wanted fault comes back, registers survive, two tasks take turns with `Yield`, three busy ones share the processor by timer with whole and F64 numbers intact. Two copies with a register restored from the wrong place (D0, and X30 with the return address) fail it, as they should. That only works with QEMU's `one-insn-per-tb=on`: normally QEMU interrupts only between blocks of instructions, and the copy with the wrong D0 passed. The full two-stage x86-64 build of the branch passed too (first version, c813742).
**Not tested:** any real ARM64 computer, several processors, the `lock` forms with more than one.

## Using it

At the prompt: `A64Compile("::/System/Arch/Arm64/Hello","C:/Temp/Hello.IMG");`
On Linux: `qemu-system-aarch64 -M virt -cpu cortex-a72 -m 512 -nographic -kernel Hello.IMG`

An ARM64 project includes `A64.HH` (types, built-in functions, words for system instructions), then `Boot` (must come first of the code), then a board file such as `Virt`. It knows nothing of the running x86-64 system: undefined functions are an error, and so is code outside functions.

## The compiler

`Compiler/Arm64.HC` is a new back end behind the existing parser and first optimiser pass. The hooks: `PrsStmt.HC` (one `if`), `AsmResolve.HC` (forward calls), `Asm.HC` (refuse x86 instructions), the flag `CCF_ARM64`. Constant expressions still run as x86 code, because the compiler itself runs there. The top of the file explains registers and frames.

Different from x86-64:
- A small variable (`U8` to `I32`) always wraps at its own size. On x86-64 one that lives in a register keeps 64 bits until it is stored, so `U8 a=255; ++a` can give 256 there. Programs that count on that are unsafe on x86-64 too
- `%` with F64 isn't exact when the quotient is very large or almost whole
- Dividing by zero gives 0 instead of an exception, and so does `%` by zero give the first number. The kernel must add a check if we want the exception

Refused for now, with an error: `Sin`, `Cos`, `Tan`, `ATan` and `` ` `` on F64 (x86-64 has instructions for these, ARM64 needs functions), F32, `interrupt` functions, `Fs` and `Gs`, port I/O, x86 `asm`, global variables on the heap. `asm {DU32 ...;}` works, for system instructions.

It makes simple code: no variables in registers, no removal of repeated work.

## The files

| `System/Arch/Arm64/` | What | Contract |
|---|---|---|
| `Boot.HC` | Image header, first instructions | Boot handoff |
| `Virt.HC`, `VirtIrq.HC` | The board: serial port, memory map, power, GIC, timer | Device memory, interrupts, time |
| `Trap.HC` | Exception table, saves and restores all registers | Interrupts, tasks |
| `Task.HC` | Smallest possible tasks, to prove the above. Will be replaced by the kernel's | Tasks |
| `Fdt.HC` | Device tree: memory | Boot handoff |

`Trap` returns the registers to go on with, so a task switch is only choosing another set. Interrupts are off inside it.

## Audit

Lines in each part that depend on the processor or the PC (30 December 2026; one line can count twice):

| Part | Lines | `asm` blocks | Port I/O | PCI | Interrupts | Paging | x87 | `Fs`/`Gs` | Class |
|---|---|---|---|---|---|---|---|---|---|
| Kernel | 17,631 | 20 | 95 | | 136 | 8 | 128 | 222 | Mixed: the main work |
| Kernel/BlkDev | 11,286 | 0 | 124 | 39 | | | | | File systems portable; disks are drivers |
| Kernel/Mem | | 2 | | | | 5 | | | Mixed |
| Kernel/SerialDev | | 0 | 19 | | 10 | | | | Platform |
| Drivers | 6,598 | 0 | 263 | 66 | 24 | | | | Drivers |
| Compiler | 19,130 | 9 | | | | | 57 | | Parser portable; Back*, Asm, UAsm and passes 3 to 9 are x86-64 |
| Adam/Gr | | 2 | 22 | | | | | | Portable except the VGA update |
| Programs | | 24 | 16 | | | | | | Portable except teaching examples about the PC |
| DolDoc, Desktop, Network, Games | | 0 | 0 | | | | | a few | Portable |

`Fs` is the current task and `Gs` the current processor, everywhere. On ARM64 the natural places are TPIDR_EL1 and a field of the task.

Files with `asm`. **Processor:** KStart16, KStart32, KStart64, KInts, KExcept, Sched, KTask, MultiProc, PageTables, Ring3, KEnd, GrAsm, GrTextBase, the compiler's Templates. **Speed only, can become plain Calico C on ARM64:** StrA, KHashA, KMathA, MAllocFree, Compress, KUtils. **PC platform:** PCIBIOS, Keyboard, the BootHD, BootMHD, BootDVD and BootRAM loaders.

**Regression tests we already have:** `tools/build.sh` in two stages with its desktop check, `tools/qemu/sweep.sh`, `System/Ring3/R3Test`, the network and storage tests, and now `tools/arm64/run.sh`.

## Contracts (draft)

What the shared part may ask of a processor or a board. Each becomes one header, with one file for x86-64 and one for ARM64.

| Contract | Asks for | x86-64 today | ARM64 plan |
|---|---|---|---|
| Boot handoff | Memory map, screen, start of the system | `BIOS_INFO`, UEFI loader's block | The same block, filled from the device tree or UEFI |
| Memory | Map a page with rights, cached or device; flush | CR3, PAT, `INVLPG` | TTBR0/1, MAIR, `TLBI` |
| Tasks | Save, restore, new task's first frame, current task | `_TASK_CONTEXT_RESTORE`, `Fs` | X19 to X30, SP, TPIDR_EL1 |
| Interrupts | On, off and restore; hand out by number; end | `RFLAGS`, IDT, PIC and APIC | DAIF, vectors, GIC |
| Order of memory | Locked bit and add; barriers | `LOCK`, strong order | Exclusives with acquire and release, `DMB`. Code that relies on x86's order needs a barrier |
| Time | Counter, its rate, wake-up | TSC, HPET, PIT | Generic timer |
| Device memory | Read and write a register of a given width | Ports and memory | Memory only. PCI ports are a window in memory |
| DMA | Address for the device; before and after | Nothing to do | Cache clean and invalidate on some boards |

## Next steps

1. The memory allocator and tasks from the kernel, compiled for both processors. This is the first file split between shared and x86-64 code, so it needs a moment when no other job changes those files
2. An AArch64 assembler in Calico C, for the few places that need it
3. virtio disk, then a file system, then network
4. Several processors

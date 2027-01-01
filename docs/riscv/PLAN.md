# RISC-V port: the plan

Started 1 January 2027 on branch `claude/riscv`. Steve asked: "get RISC-V support underway on its own branch".
This file is the plan. What is done and what failed is in [PROGRESS.md](PROGRESS.md).

The port follows [ARCHITECTURE-SEPARATION.md](../ARCHITECTURE-SEPARATION.md) and the rules Steve gave the ARM64 port:
everything in the system is Calico C (no C, no ELF, no assembler from outside), x86-64 keeps working unchanged,
tests run in QEMU, and the work stays off `main` and off the files other jobs use.

## 1. What the ARM64 port did, and what we reuse

The ARM64 port is on branch `arm64/start` (worktree `CalicOS-arm64`, four commits, paused since 30 December 2026).
**It is not in `main`.** Its design is in `docs/ARM64.md` on that branch. What it has:

- `Compiler/Arm64.HC` (1385 lines): a second back end behind the shared parser and the first optimiser pass
  (`OptPass012`). It is chosen by one flag, `CCF_ARM64`, at three small hooks: `PrsStmt.HC` (one `if` at the end of
  a function), `AsmResolve.HC` (calls to functions defined later), `Asm.HC` (x86 instructions are refused)
- `A64Compile(project,output,base)`: the x86-64 system compiles a project to a plain memory image
- `System/Arch/Arm64/`: boot header, serial port, MMU, exceptions, interrupts, timer, device tree, small tasks
- `tools/arm64/run.sh`: CalicOS in a virtual PC builds the compiler and the ARM64 programs, QEMU's ARM64 board
  starts them, and a language test must print the same 415 results on both processors
- an audit and a table of eight contracts (boot handoff, memory, tasks, interrupts, order of memory, time,
  device memory, DMA)

What it learned, and we take over:

1. Read the compiler and finish the design on paper first. Its first program then ran on the first start
2. Break a new test on purpose before trusting it. Its system test passed with a wrong register until QEMU was
   told to allow an interrupt after every instruction (`-accel tcg,one-insn-per-tb=on`)
3. Simple code first: each value of the expression stack gets its own saved register. No clever register choice
4. The frame has the same offsets as on x86-64, so the parser needn't know the processor
5. Constant expressions still run as x86 code while compiling, because the compiler itself runs on x86-64
6. Dividing by zero gives no exception on ARM64. The same is true on RISC-V. `Sin`, `Cos` and friends are x87
   instructions on x86-64 and need Calico C functions elsewhere: both ports need the same ones

**RISC-V uses the same split, not a second one:**

| Thing | ARM64 (its branch) | RISC-V (this branch) |
|---|---|---|
| Back end | `Compiler/Arm64.HC` | `Compiler/RiscV.HC` |
| Flag | `CCF_ARM64` = 0x20000000000 | `CCF_RISCV` = 0x40000000000 (kept free for it) |
| Compile a project | `A64Compile` | `RvCompile` (milestone 3) |
| Programs for the board | `System/Arch/Arm64/` | `System/Arch/RiscV/` |
| Test runner | `tools/arm64/run.sh` | `tools/tests/riscv_vm.py` (in CalicOS) and `tools/tests/test_riscv.py` (on Linux) |
| Document | `docs/ARM64.md` | `docs/riscv/` |
| Contracts | the eight in `docs/ARM64.md` | the same eight, a RISC-V column below |

**How both ports share one split without merging ARM64 here.** This branch starts from `main` and doesn't contain
ARM64. It changes two shared compiler files so far, both only at their end (`Compiler.PRJ`, one line;
`CompilerB.HH`, three lines), so the two branches can be merged in either order. When the second one comes in, these steps join them (small, and best done by whoever merges):

1. One hook, not two: in `PrsStmt.HC` the line `if (AOT && ARM64) A64Fun(cc)` becomes a choice between `A64Fun`
   and `RvFun`. The same in `AsmResolve.HC` (the call instruction that is patched) and in `Asm.HC`
2. `A64Compile` and `RvCompile` are the same function but for the flag and the message: make one, with two names
3. Shared files move out of `Arch/Arm64` into `Arch/Common`: the types header (`A64.HH`, the part that isn't
   ARM64), the device tree reader (`Fdt.HC`), the language test (`LangTest.HC`) and the system test's checks.
   RISC-V will then run **the same** language test file, and its 415 results are the proof for milestone 3
4. The Calico C versions of the files that are all x86 assembly (section 2) are written once and used by both

Until then this branch copies nothing from `arm64/start`. Where it needs one of the shared files, it says so in
PROGRESS.md and waits or asks.

## 2. What depends on the processor or the PC today

Counted on 1 January 2027 in `src/` (main at ecce84b). "asm" is lines inside `asm {}` blocks: 7,323 lines in 55
files. Port I/O (`InU8`, `OutU8` and so on) is used 614 times, PCI configuration 154 times, and 1,628 lines use
`Fs` (the current task, in the x86 FS register) or `Gs` (the current processor).

| Part | Files | Lines | What must be done for RISC-V |
|---|---|---|---|
| **Compiler, x86-64 only** | | **about 11,200** | |
| Code generator | `BackLib`, `BackA`, `BackB`, `BackC`, `BackFA`, `BackFB` | 4,121 | A RISC-V back end instead (section 4) |
| Passes that choose x86 registers and address forms | `OptPass3`, `4`, `5`, `6`, `OptPass789A` | 2,771 | Not used, as on ARM64 |
| Assembler | `Asm`, `AsmInit`, `AsmLib`, `AsmResolve`, `OpCodes.DD` | 3,103 | A RISC-V assembler (started: `RiscV.HC`) |
| Disassembler | `UAsm` | 682 | Later, for the debugger |
| Code pieces in assembly | `Templates.HC` | 512 | Written again for RISC-V |
| **Compiler, shared** | `Lex`, `LexLib`, `Prs*`, `OptPass012`, `OptLib`, `CMain`, `CInit`, `CHash`, `CExcept`, `CMisc`, `Efi*` | about 8,700 | Unchanged. `CMisc` has 37 lines of asm |
| **Kernel start** | `KStart16`, `KStart32`, `KStart64` | 432, all asm | New: `Arch/RiscV/Boot.HC`. No 16 and 32-bit steps |
| **Interrupts and exceptions** | `KInts` (247), `KExcept` (200) | 447 | `stvec`, `scause`, PLIC. Contract: interrupts |
| **Task switch** | `Sched` (325, 228 asm), `KTask` (549, 46 asm) | 874 | Save and restore `s0`-`s11`, `ra`, `sp`, F64 registers. Contract: tasks |
| **Ring 3 and system calls** | `Kernel/Ring3.HC` (1,008, 343 asm), `System/Ring3/` (4,910, 3 files with asm) | 5,918 | U-mode, `ecall`, `sret`. After the kernel runs. Another job works there now |
| **Page tables** | `Mem/PageTables.HC` (206, 197 asm) | 206 | Sv39 tables. Contract: memory |
| **Several processors, per-CPU data** | `MultiProc.HC` (389) | 389 | SBI "HSM" calls start the others; `tp` holds the task |
| **Timers and clock** | PIT, HPET, TSC and CMOS clock in `KMisc`, `KDate`, `KInts` | part of 770 | SBI timer or `stimecmp`, `time` counter, Goldfish clock |
| **Shutdown, reset** | `KEnd.HC` (239) | 239 | SBI system reset. Another job works there now |
| **All assembly, only for speed** | `KMathA` (648), `KUtils` (471), `StrA`+`StrAsm` (687), `KHashA` (265), `Mem/MAllocFree` (382 asm), `Compress` (95 asm) | about 2,550 | Plain Calico C versions, shared with ARM64. `KMathA` uses x87 |
| **PC platform** | `PCIBIOS` (247), `SerialDev/` keyboard and mouse (1,317), BIOS loaders in `Adam/Opt/Boot` (1,029) | about 2,600 | Not used. Device tree instead of BIOS and ACPI tables |
| **Boot path** | UEFI loader `Boot/UEFI` (3,793, Calico C since M7, built by `EfiCompile`; makes an x86-64 PE file), `mach_kernel` for the MacBook | 3,793 | SBI start first (section 3). UEFI for RISC-V later |
| **Disks** | `Kernel/BlkDev` (13,799, 129 port I/O uses) | 13,799 | File systems are portable. ATA, AHCI, NVMe need PCI: virtio block first |
| **Drivers** | `Drivers/` (7,022, 294 port I/O uses) | 7,022 | Network, sound, USB cards of PCs. virtio network first; PCI on `virt` later |
| **Screen** | `Adam/Gr` (`GrAsm` 398 asm, `GrTextBase` 308 asm, 20 VGA port uses) | about 730 | Calico C versions of the drawing loops; ramfb or virtio-gpu |
| DolDoc, desktop, network stack, programs, games | | | Portable; 24 example programs teach x86 assembly and stay x86 |

The UEFI loader of x86-64 is Calico C today: `EfiCompile` in `Compiler/Efi.HC` writes the PE file, and no C compiler
is needed for a build (`docs/CALICO-C-UEFI.md`). So "no C, no ELF" already holds for x86-64, and this port adds
nothing that breaks it.

## 3. The RISC-V target

**First machine: QEMU's `virt` board, one RV64GC processor, 512 MB.** Every RISC-V tool knows it, and its devices
are simple and documented.

| Question | Choice | Why |
|---|---|---|
| Processor | RV64GC: the 64-bit base with M (multiply), A (atomics), F and D (floating point), C (short instructions) | The profile every board that can run a desktop system has. **Our compiler emits no short (C) instructions**: all are 4 bytes, which keeps sizes fixed between passes. A GC processor runs such code as it is |
| Mode | The kernel runs in S-mode (supervisor). OpenSBI runs below it in M-mode | This is how every board starts a system. The kernel needs no board-specific M-mode code: console, timer, reset and starting other processors are SBI calls |
| Start | **QEMU `-bios default -kernel Image`**: OpenSBI jumps to a plain image at 0x80200000 with the processor number in `a0` and the device tree address in `a1` | No PE file, no firmware services, no file system needed for the first steps. The image starts with the 64-byte header of the Linux RISC-V boot protocol, as the ARM64 port did with its header, so U-Boot and edk2 on real boards can load the same file |
| UEFI start | Later (milestone 9) | `EfiCompile` would need a RISC-V PE writer and the loader a RISC-V build. That is only useful once there is a kernel to load. A real board with UEFI may make it worth it |
| Paging | **Sv39** (three levels, 512 GB) | Every RV64 processor with an MMU has Sv39; Sv48 and Sv57 are optional and many real boards lack them. CalicOS maps memory one to one, and 512 GB is enough for that. The tables have the same shape as x86-64's, one level less. Sv48 can be turned on later by a test at start-up |
| Console | SBI debug console first, then the NS16550 serial port at 0x10000000 | The SBI call works before anything is set up; the 16550 is the same chip as the PC's COM1, so `CommPutS` style code can be shared |
| Interrupts | PLIC (the board's interrupt controller) for devices; timer and software interrupts come straight from the processor | Named in the device tree. AIA, the newer one, isn't needed |
| Timer | SBI `set_timer` and the `time` counter; the `Sstc` register `stimecmp` where the processor has it | Works everywhere. CLINT is M-mode's and not ours to touch |
| Disk, network | virtio-mmio block and network | The simplest real devices there are: a handful of registers and one queue format. `virt` has eight slots for them. The same drivers serve the ARM64 port |
| Screen, keys | ramfb first (a plain frame buffer set up through fw_cfg), then virtio-gpu; virtio keyboard and tablet | ramfb needs about 50 lines. The desktop comes late |
| Hardware list | The device tree (FDT) OpenSBI passes on. No ACPI, no BIOS, no PCI scan at first | `virt` has PCI too (ECAM at 0x30000000): with it the existing NVMe, AHCI and e1000 drivers become usable later |
| Power off, restart | SBI system reset | |

## 4. The biggest piece: a RISC-V back end for Calico C

The compiler has a shared front (lexer, parser, `OptPass012`: types and constant folding) that ends in
*intermediate code*: a list of about 150 kinds of small steps (`IC_ADD`, `IC_DEREF`, `IC_CALL`, `IC_BR_LESS`, ...)
that work on an expression stack. Passes 3 to 9 turn that into x86-64 code. The ARM64 back end takes the list
after `OptPass012` and writes ARM64 code directly. The RISC-V back end does the same.

**Registers**

| Register | Use |
|---|---|
| `s1` to `s11` (x9, x18-x27) | The expression stack: the value at depth *n* lives in register *n*. A called function saves the ones it uses, so nothing is saved around a call. Deeper expressions are an error first, spilled to the frame later |
| `s0` (x8) | Frame pointer |
| `sp` | Stack, always a multiple of 16 |
| `ra` | Return address |
| `a0` | Result. Also the F64 result, as its 64 bits, the way x86-64 Calico C returns it in RAX |
| `a0`-`a7`, `t0`-`t6` | Free inside one step; a call may change them |
| `ft0`-`ft7` | F64 work registers inside one step. F64 values on the expression stack stay in `s` registers as bits (`fmv.d.x`, `fmv.x.d`), so one kind of stack is enough |
| `tp` (x4) | The current task: what `Fs` is on x86-64 |
| `gp` (x3) | Not used. (The current processor, `Gs`, is a field of the task or `sscratch`) |

**Calling convention: CalicOS's own, the same as on x86-64 and ARM64.** All arguments are on the stack, 8 bytes
each, the first at the lowest address, `argc` and `argv` after the fixed ones; the caller removes them. Frame:
`s0+16+8*i` is argument *i*, `s0+8` the return address, `s0+0` the caller's `s0`, locals below. These are the
offsets x86-64 uses from RBP, so `PrsVarLst` stays as it is. The standard RISC-V convention (arguments in `a0`-`a7`)
is used only where we call outside: SBI calls, and later UEFI. Those go through a few lines of assembly.

**How intermediate code becomes RV64**

- Whole numbers: `add`, `sub`, `mul`, `div`, `rem` and the shifts work on 64 bits as Calico C wants. Small types
  (`U8` to `I32`) are cut to size after each step, with `slli`/`srai` or `srli` pairs, or the `w` forms for 32
  bits. ARM64 does the same. (x86-64 Calico C doesn't always: see `docs/ARM64.md` on that branch)
- Comparisons: RISC-V has no flags register. `IC_BR_LESS` and friends become one `blt`, `bge`, `bltu`, `bgeu`,
  `beq` or `bne`. A comparison used as a value becomes `slt`, `sltu`, or `xor` + `seqz`/`snez`. Calico C's chains
  (`a<b<c`) keep the middle value in its register
- A branch reaches 4 KB, `jal` 1 MB. So that sizes never change between passes, every branch to a label is
  written as the opposite branch over a `jal` (8 bytes) in the first version. Calls are `auipc`+`jalr` (2 GB)
- Constants: `lui`+`addiw` for 32 bits, and up to 8 instructions for 64 bits (`RvLi`, done and tested)
- Memory: `lb`/`lbu`/`lh`/`lhu`/`lw`/`lwu`/`ld` and `sb`/`sh`/`sw`/`sd` with a 12-bit distance; larger
  distances through `t0`
- F64: `fadd.d` and so on, on `ft` registers. To whole numbers with `fcvt.l.d ...,rtz` (towards zero, as C).
  `Sqrt` is `fsqrt.d`. `Sin`, `Cos`, `Tan`, `ATan`, `Ln`, `Exp` and the power operator need Calico C functions
- Locked steps (`lock`, `LBts`): `amoor.d`, `amoand.d`, `amoadd.d`, and `lr.d`/`sc.d` loops
- Dividing by zero gives -1 and no exception on RISC-V. The kernel adds a test where CalicOS wants the exception
- After code is written to memory it must be announced with `fence.i` (and an SBI call for other processors)
  before it is run. CalicOS compiles everything it runs, so this belongs in the loader and in the JIT's last step

**How the system is compiled: two steps, as for ARM64**

1. *Cross.* The x86-64 CalicOS has the RISC-V back end in its compiler. `RvCompile("Kernel.PRJ","Image")` gives a
   plain image. It is started in QEMU. All tests until the kernel runs are made this way
2. *Native.* The compiler is itself a Calico C project. Compiled by step 1 it becomes a RISC-V program that emits
   RISC-V code, and CalicOS on RISC-V compiles its own programs at start-up, as it does on the PC. For this the
   x86-only files of the compiler (section 2) must be left out of the RISC-V build, which is phase 3 of the
   separation plan

`asm {}` blocks in a RISC-V project are read by the RISC-V assembler (`RvAsm`) in place of the x86 one.

## 5. The contracts, with a RISC-V column

The ARM64 port's draft (`docs/ARM64.md`, "Contracts") is taken as it is. Only the last column is new.

| Contract | Asks for | x86-64 today | RISC-V plan |
|---|---|---|---|
| Boot handoff | Memory map, screen, start of the system | `BIOS_INFO`, UEFI loader's block | The same block, filled from the device tree (`a1`) |
| Memory | Map a page with rights, cached or device; flush | CR3, PAT, `INVLPG` | `satp` (Sv39), `sfence.vma` |
| Tasks | Save, restore, a new task's first frame, current task | `_TASK_CONTEXT_RESTORE`, `Fs` | `s0`-`s11`, `ra`, `sp`, `fs0`-`fs11`, `fcsr`; `tp` |
| Interrupts | On, off and restore; hand out by number; end | `RFLAGS`, IDT, PIC and APIC | `sstatus.SIE`, `stvec`, `scause`, PLIC claim and complete |
| Order of memory | Locked bit and add; barriers | `LOCK`, strong order | AMO instructions, `lr`/`sc`; `fence`. Weak order, as ARM64 |
| Time | Counter, its rate, wake-up | TSC, HPET, PIT | `time` counter, rate from the device tree, SBI timer |
| Device memory | Read and write a register of a given width | Ports and memory | Memory only. PCI ports are a window in memory |
| DMA | Address for the device; before and after | Nothing to do | Nothing on `virt`; some real boards need cache calls |

## 6. Milestones

Each one ends with a test that stops by itself. Sizes are rough guesses from what the same step took on ARM64.
"Session" means one working session of an agent, a few hours.

| # | Milestone | What proves it | Size |
|---|---|---|---|
| 0 | **Plan, tools, instruction encoder and assembler** (`Compiler/RiscV.HC`) | Every instruction form gives the same 32 bits as a second assembler written from the specification, and as LLVM's; x86-64 output unchanged | This session. See PROGRESS.md |
| 1 | **First start in QEMU**: a program made by `RvAsm` prints one line through SBI and switches off | `tools/tests/riscv_vm.py` starts it with `qemu-system-riscv64` and reads the two lines. Until QEMU is installed: the same image in `tools/riscv/rvsim.py` | Program done; QEMU run needs the package |
| 2 | **Assembler in the compiler**: `asm {}` blocks of a RISC-V project; `RvCompile` writes an image from `asm` and data only | A boot header and a hello in a `.HC` file, started in QEMU | 1 session, about 300 lines |
| 3 | **Code generator**: `RvFun`, the RISC-V twin of `Arm64.HC` | The shared language test prints the same 415 results as on x86-64; compiling twice gives the same file | 2-3 sessions, about 1,500 lines. The biggest single piece |
| 4 | **Bare board**: traps, timer interrupt, PLIC, memory size from the device tree, Sv39 on, small tasks switched by the timer | The ARM64 system test's ten checks, run with one instruction per block; copies with one register restored wrongly must fail | 1-2 sessions, about 700 lines |
| 5 | **Kernel split (phase 3 of the separation plan), together with ARM64**: memory allocator, tasks, hash tables, strings, printing compiled for both; Calico C versions of the all-assembly files | The x86-64 build is unchanged where files only moved, and passes all its tests where code changed; the kernel's own allocator and tasks run on RISC-V | Large: 4-6 sessions, and it changes kernel files, so the main session must pick the time |
| 6 | **The compiler on RISC-V**: CalicOS compiles and runs a typed line on the serial console | The language test compiled *on* RISC-V gives the 415 results | 2-3 sessions |
| 7 | **Disk and files**: virtio block, FAT and RedSea; start-up from a disk image; virtio network | The storage tests on a virtio disk; `Ping` | 2-3 sessions |
| 8 | **Screen and desktop**: ramfb or virtio-gpu, virtio keys and pointer | Screenshot of the desktop; the start-up checks | 2-3 sessions |
| 9 | **More**: several processors (SBI HSM), ring 3 (U-mode), UEFI start, one real board | Their own tests | Open. Needs Steve's choice of a board |

## 7. Decisions that are Steve's

1. **Install QEMU for RISC-V** on the ThinkStation (not done by the agent: it needs root):
   `sudo pacman -S qemu-system-riscv qemu-system-riscv-firmware`
2. **Sv39** (recommended, section 3) or Sv48
3. **SBI start** (recommended) or UEFI first
4. **A real board, and which**: nothing is needed before milestone 9. A board with RV64GC, an MMU and a serial port
   header is enough for a start (for example a VisionFive 2 or a Milk-V board); a screen on real hardware is a
   driver project of its own
5. **When ARM64 and RISC-V meet in `main`**: the four joining steps in section 1

## 8. Sources

- The RISC-V Instruction Set Manual, Volume I: Unprivileged Architecture, and Volume II: Privileged Architecture
  (ratified versions): <https://riscv.org/specifications/ratified/>, source at <https://github.com/riscv/riscv-isa-manual>
- RISC-V Supervisor Binary Interface Specification (SBI): <https://github.com/riscv-non-isa/riscv-sbi-doc>
- RISC-V assembly programmer's manual (names of registers and pseudo-instructions):
  <https://github.com/riscv-non-isa/riscv-asm-manual>
- QEMU's `virt` board for RISC-V: <https://www.qemu.org/docs/master/system/riscv/virt.html>
- OpenSBI: <https://github.com/riscv-software-src/opensbi>
- The Linux RISC-V boot image header: <https://docs.kernel.org/arch/riscv/boot-image-header.html>
- Virtual I/O Device (virtio) specification 1.2, section 4.2 "Virtio Over MMIO":
  <https://docs.oasis-open.org/virtio/virtio/v1.2/virtio-v1.2.html>

None of these was downloaded or copied into the repository. The encodings in `tools/riscv/rvref.py` and
`RiscV.HC` were written from the specification's tables as the author knows them, then compared with LLVM's
assembler (`llvm-mc`, already on the ThinkStation), which agrees (PROGRESS.md has the numbers).

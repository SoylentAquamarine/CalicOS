# The command line in ring 3

Plan, 31 December 2026. Nothing of this is built yet. It is step 5 of [Old programs without a legacy mode](../PROTECTION.md#old-programs-without-a-legacy-mode).

**What must stay:** you type a line of Calico C and it runs. A variable, a function or a class from one line is there on the next. `#include "File"` works. Up-arrow, completion and help work as now.

## How

**One program that stays.** Each command line window has one ring 3 program: the library and a loop that waits. It keeps its memory until the window closes.

**Each line is a small module.** The compiler, in ring 0, makes it as it makes a program today, with nothing run while it compiles (`OPTf_NO_EXE`). The loader puts it behind the last one in the same program, and the loop calls it.

**Names from earlier lines.**
- *For the compiler:* the list of names (functions, variables, classes, defines) of everything compiled for this window is kept, in ring 0. For a new line, the functions and variables in it count as `import`
- *For the loader:* today it skips the names a module offers, and a missing name ends the program when it is called. New: it keeps a list of offered names with their addresses, for each program, and fills in what a new module misses. Every address it takes is checked to lie inside that program's own image

**A mistake doesn't close the window.** A fault or Ctrl-Alt-C ends the line, not the program: the loop starts again with the memory as it is.

**The library once.** The same way of keeping names could later let every program start without compiling the library again. Not measured yet.

## What a line may do

What any ring 3 program may do, with a person who types in the place of a source file:

| You type | How |
|---|---|
| Sums, your own functions, drawing, sound | In ring 3, as now in programs |
| `Dir`, `Cd`, `Type`, `Find` | New calls that only read. Not `Ring3`, keys or passwords |
| `Ed`, `Copy`, `Move`, `Del` | The system does it, after it has shown what will change. The window asks, not the program: a line that was pasted can't answer for the person |
| `Settings`, `Files` and other windows | The system opens them by name, from a fixed list |
| Drivers, disks, ports, assembler for the hardware | Only in a ring 0 command line |

**The ring 0 command line stays**, and looks different, for the Owner. Until there are accounts (13) both are open to whoever sits at the computer, and the ring 0 one stays what opens by itself. Changing that is Steve's decision.

## Order

1. [ ] The loader: a second module in a running program, names from the first. Test with two files, and with damaged ones
2. [ ] The compiler: keep the names of a window from line to line
3. [ ] The loop and the window: type, run, print, go on after a mistake
4. [ ] `#include`, completion, help
5. [ ] Reading folders and files, then changing them
6. [ ] The compiler for programs that compile while they run (To The Front): the same modules
7. [ ] Attack it

## To find out first

- How long a line takes from Enter to the answer. A program compiles the whole library each time; a line must not
- Whether the compiler's list of names can be kept whole between two compilations. It belongs to the task that compiles and is thrown away at the end

# The command line in ring 3

**The usual one since 1 January 2027** (Steve's decision): Start > Terminal, Ctrl-Alt-T, a new tab and the terminal of the development window. It is step 5 of [Old programs without a legacy mode](../PROTECTION.md#old-programs-without-a-legacy-mode).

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

**The ring 0 command line stays**: Start > System > Terminal with full rights, Ctrl-Alt-Shift-T, or `TermFull;`. It asks first, No in front, and is black on yellow with its own title. Until there are accounts (13) it is open to whoever sits at the computer.

**Where ring 3 isn't running** (safe mode, no room for it in the address space) the ring 0 one opens by itself and says so. If ring 3 runs but the command line can't start, the question comes.

**Unchanged:** SSH, the debugger, the start files, the console window, and the prompt that is left when a program ends. All ring 0.

## What the system does for a typed line

`Ring3/Term.HC` reads a line before the compiler gets it. If it has nothing but commands from its list, with plain text in quotes, the system carries them out. Nothing of the line is compiled in ring 0. Anything else is compiled for ring 3 as before.

| Commands | Notes |
|---|---|
| `Dir` `Cd` `Type` `Find` `F` `FD` | `Dir` has links. `Type` shows documents and pictures. `Find` leaves out keys |
| `Del` `DelTree`, and both with `Good` | Into the Recycle Bin, or for good. One question, with the number of files |
| `DirMk` `Rename` `Move` `Copy` `CopyTree` | `*` and `?` work. Folders with keys in them aren't copied |
| `Ed` `Plain` `Settings` `Files` `FileMgr` `Hardware` `TaskMgr` `PacketView` `Develop` `Console` `Ssh` `R3App` `Reboot` | Each in a window of its own |
| `MemRep` `TaskRep` `NetRep` `ConnRep` `DrvRep` `DiskRep` `UsbRep` `CPURep` `RpComputer` `RpMemory` `RpUsb` `LogShow` `LogReport` `dmesg` `NetPing` `TraceRoute` | As text |
| `TermFull` `Help` `Man` `Guide` `KeyMap` `View` | |

- **A program can't reach this.** There is no system call for it: only a line from the keyboard gets there. A name that you made yourself goes before the list
- **A change asks**, with whole paths. `DirMk` doesn't: it takes nothing away
- **Files right in `C:/Home`** can be changed now, but no source, and none of the start files. On a stick or a second disk also those at the top, unless a system is on it
- `FileWrite` from ring 3 asks for each file outside `~/Ring3/Files/CommandLine`
- **Several lines:** it asks on while a bracket or comment is open, after a function's first line, and after `else`, `do`, `try`. An `else` on a line of its own after a finished `if` is too late
- **Something that isn't there** is named, with the terminal that has it

Still missing: variables and functions of one's own from the Home files, `Sql()`, replacing text in many files (`R`, `RD`), drives and partitions, `Kill`. They need the one with full rights.

## F5, Run and `R3App`

A source runs in ring 3 unless it is in `C:/System` or `C:/Programs/Examples`, at the top of `C:`, or a start file (`ProgSystem` in `DocPopUp.HC`). If it doesn't compile for ring 3, or calls something that isn't there, it says why, and the question for full rights comes. A program that looks for files of yours outside its own folder, `~/Ring3/Files/NAME`, makes the system ask (`AskRead.HC`, README). If the answer is no: when it ends, the system says which file it didn't find, where it looked, whether there is one where a program with full rights would look, and how to go on. It also says where the files are that it wrote. What it made isn't there any more at the prompt afterwards.

Still ring 0: the compile check in the editor, Adam Include (Shift-F5).

## Order

1. [x] The loader: a second module in a running program, names from the first (`R3LoadMore`). Not tested with damaged files yet
2. [x] The compiler: keep the names of a window from line to line (`cmp_keep`, `CmpNamesKeep`). Test: `tools/tests/shell_vm.py`, 40 lines
3. [x] The loop and the window: type, run, print the answer as the ordinary one does (`ans` too), go on after a mistake. An exception, a fault, a missing function or Ctrl-Alt-C ends only its line; the program's memory stays as it was. If even the loop crashes before it gets a line, the window's program ends
4. [x] `#include` works, from the folder it is in and those below. **Completion** offers the names made in the window first, then the
   system's, but not functions that a program in ring 3 doesn't have. **Help:** F1 as everywhere; `Help;` and `Man("Dir");`, alone on
   a line, open the page or the source. The system reads these two itself (`R3HelpLine` in `Host.HC`): a program can't open them.
   For a name that only the system has, `Man` says so. Tested in QEMU (`tools/tests/shell_vm.py`)
5. [x] Reading folders and files, then changing them. Never `etc`, `ssh` or `Keys.…`, on any drive: keys and passwords are there. The system asks each time, with whole paths, No first. It never asks, and refuses, for the system's folders, `C:/Programs`, `C:/Games` and other programs' data
6. [x] The compiler for programs that compile while they run (To The Front): the same modules ([how](README.md#more-sources-while-it-runs))
7. [ ] Attack it

## Found out

- **How long a line takes:** about 6 ms, and 0.2 s to open the window (QEMU on the ThinkStation, 31 December 2026)
- **The compiler's names** can be kept: each line has its own table in front of the older ones. A function made again is a new one for the lines after it; lines before it go on with the old one

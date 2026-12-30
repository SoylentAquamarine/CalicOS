# The safe swap: how an update takes the place of the old system

Step 2 of the [update manager](UPDATES.md). A design, 30 December 2026. Nothing is built yet. The layout needs Steve's choice (at the end).

## Why not renames

The first idea was to build the new system beside the old one and then rename four things. A review on 30 December threw it out. Checked in the source:

- CalicOS can't rename a folder. `Move` copies a file and deletes the old one (`Adam/ABlkDev/ADskA.HC`)
- The UEFI loader reads the kernel from its own partition, not from C (`Boot/UEFI/LdrFiles.HC`)
- The kernel loads the compiler from `/System`, and the compiler compiles everything else. With the folder missing, the code that would repair it can't run (`Kernel/KMain.HC`)
- BIOS start-up reads the kernel by block number, not by name (`Adam/Opt/Boot/BootHDIns.HC`)

So power lost between two renames leaves a computer that doesn't start.

## Two systems, side by side

There are always two places for a system, **A** and **B**. One is in use. An update fills the other, and then a small record says which one to start. Nothing is ever renamed or moved.

- A place holds everything that belongs together: kernel, compiler, `System`, and the start-up files that change with it
- The kernel shows the one it was started from as `/System`, so nothing else in CalicOS has to know
- Settings, `Home`, `Users`, `Logs` and programs stay where they are, on C
- D, the rescue copy, stays by itself

## The record

One disk block, kept twice, in two fixed places that no file uses. It has: a number that goes up, which system is in use, which one is being tried, how far the try is, and a checksum.

- To change it, only the **older** copy is written, then flushed and read back from the disk itself. The other copy stays good whatever happens
- To read it, take the good copy with the highest number. If neither is good: the rescue copy
- The UEFI loader, the BIOS start-up and the kernel all follow the same rules. The loader tells the kernel which system it chose

| The record says | The next start |
|---|---|
| A is in use | Starts A |
| A in use, try B | First writes "B was tried", checks that it is on the disk, then starts B |
| A in use, B was tried | B never reported in. Starts A |
| B is in use, A before it | Starts B. "Go back" chooses A |

B reports in after two minutes with a working desktop, a disk that can be written, and the network if it was there before. The watchdog runs until then. A computer without a watchdog needs its power button once if B hangs, and then starts A.

**Found on the way:** the loader says "watchdog armed" before it tries, even when there is none it can use. And `BootDesktopReady` also runs when the desktop failed, so it can't be the only sign that all is well.

## Testing

A tool records every block written during an update, then makes the disk as it would be if the power had gone after each one, and starts it. Each time it must start A or B, complete, with kernel, compiler and system of the same version. The same for power lost while going back, and for disks that lose what wasn't flushed.

## Order

1. [ ] The power-cut test tool
2. [ ] The record: reading and writing it, with tests
3. [ ] The kernel shows the chosen system as `/System`
4. [ ] UEFI loader: choose, mark the try, tell the kernel
5. [ ] BIOS start-up: the same
6. [ ] Reporting in, going back, the button
7. [ ] The installers make the new layout

## For Steve

Where do A and B go?

| | Two partitions of their own | Two folders on C |
|---|---|---|
| A fault or lost power while filling B | Can't touch A | Can damage C's file table, and so A too |
| HP and MacBook | Need a new install, which erases the disk | No new install |
| Size | About 1 GB each | About 40 MB each |

Suggested: two partitions of their own.

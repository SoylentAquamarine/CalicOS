# The safe swap: how an update takes the place of the old system

Step 2 of the [update manager](UPDATES.md). A design, 30 December 2026. Nothing is built yet. Steve chose the layout on 30 December: two folders on C.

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

1. [x] The power-cut test tool (`tools/tests/power_cut.py`, 30 December 2026)
2. [ ] The record: reading and writing it, with tests
3. [ ] The kernel shows the chosen system as `/System`
4. [ ] UEFI loader: choose, mark the try, tell the kernel
5. [ ] BIOS start-up: the same
6. [ ] Reporting in, going back, the button
7. [ ] The installers make the new layout

## Where A and B go

**Decided by Steve, 30 December 2026: two folders on C.**

| | Two folders on C | Two partitions of their own |
|---|---|---|
| Power lost while filling B | A untouched in all 2,301 cuts tested (below) | Can't touch A |
| A disk or a CalicOS fault that ruins C's file table | Both are gone; D, the rescue copy, still starts | A may survive |
| HP and MacBook | No new install | A new install, which erases the disk |
| Space | About 40 MB each | About 1 GB each |

Partitions were suggested first, on 30 December, because a cut might ruin C's file table. Then it was measured, in QEMU with a SATA disk:

- *Saving, replacing and deleting files:* all 1,865 moments checked. No file damaged. Left behind: lost space, the two copies of the file table differing for a moment, twice a piece of a name
- *Copying the whole system folder:* 2,301 of 11,505 moments checked. Everything damaged was in the new copy, which an update that didn't finish throws away

Not tested yet: a disk that loses writes it hadn't finished, NVMe and USB, and real hardware.

**To repair first,** both found by this test: a new folder is listed before its contents are on the disk, and a growing folder can be linked to a cluster that isn't reserved yet. The second can hit any folder.

# Progress: main roadmap work

## Now (30 Dec 2026, 02:08)

- **The HP's start from the stick wasn't a real test:** the kernel came from the stick, but the system files came from an older CalicOS on a second USB disk. That also caused the Memory crash. See the log. The stick has to be started again with the other USB disk unplugged; ring 3 tests there (item 9) still to do
- **To fix:** the kernel must use the disk it was started from, also with several USB disks. Today it takes the first one it finds
- **Waiting for a usage limit:** five Codex jobs resume at 03:15: UEFI loader step M3 (partly done), automatic tests, UDF discs, FAT check, packet viewer
- **Next here:** the rest of item 10 (standard window), then the new items 10a (video without chip drivers) and 10b (finish the renaming)
- **10b has a clash to avoid:** it changes compiler and help files that the ARM64, SQLite and UEFI jobs are changing now. Plan: the parts no branch touches first, the rest when those are merged. Merging needs Steve's word
- **Not tested:** ring 3 and the new windows on the HP and the MacBook; the installer; most games' help pages; drag and drop in Files

## Log

**30 Dec, 02:08. Fixed: CalicOS now uses the USB disk it was started from** (0159a7c). New stick written and read back.
- *Test in QEMU:* an image of 28 December and the new one plugged in together, both port orders, USB 2 and USB 3. The new system files are used each time; the memory report, which crashed before, was seen working in three. The fourth (old disk first, USB 2) started late in that test; ten more starts of it all reached the desktop, in 24 to 28 s
- *The late start:* 1 of 15. The virtual PC's firmware waited until a key was pressed, before our loader ran. Not a fault of CalicOS as far as we can see; cause unknown
- *Limit:* two disks with the same build look the same to the kernel; then the first is used. Only one USB disk gets drive letters, so the other isn't shown
- *Not tested yet:* on the HP itself, and with one USB 2 and one USB 3 disk together
- *Roadmap merged:* 16a decided by Steve: no application runs in ring 0, no legacy mode, no exceptions

**30 Dec, 01:55. Both USB bugs: one fixed, one being built.**
- *USB 3 start:* fixed and tested in QEMU with a USB 3 and a USB 2 stick. Not tried on a real USB 3 stick
- *The HP's crash is now reproduced in QEMU,* with an image of 28 December on the first USB port and the new one started from the second: same address (DB48), same registers, same warnings
- *Fix written:* with more than one USB disk, the kernel takes the one whose `Kernel.BIN.C` has its own compile time. That is how the original TempleOS recognised its DVD. Being built, not tested yet

**30 Dec, 01:48. The HP's Memory crash: cause found.** Mixed versions, not a fault in the report or the drive table.
- *What happened:* the HP has two USB disks: Steve's stick, and a 248 GB USB 3 disk with a CalicOS from 28 December. The loader took the kernel from the stick. The kernel then used the first USB disk it found as C, and that was the other one. So a new kernel ran with old system files, the old Memory report among them
- *Why it crashed:* the kernel's drive record (`CDrv`) grew from A0 to F0 bytes on 29 December. The old report still stepped through the table by A0. Calculated: it counts two blocks, then takes drive D's partition number, 1, as an address. That is the photo, number for number
- *How it was found:* the stick came back with no start-up log, only the loader's lines. The HP, back on its own disk, lists the second USB disk, and its `KernelA.HH` has the short record
- *Correction to the entry below:* the drive table was not damaged
- *Consequence:* nothing seen on the HP in that start says anything about the new version, except that its kernel starts
- *Plan:* the kernel looks for the disk whose `Kernel.BIN.C` is the one now running, and uses that one. In Calico C. Test in QEMU with two USB disks, new and old, in both orders. Started, see above


**30 Dec, 01:45. The HP's Memory crash: place found, cause not yet.** By the main session, from the registers in Steve's photo.
- *Where:* `DrvsSize` in `MemRep.HC`, on drive **E**. Checked against its machine code: RSI is the drive counter (4 = E) and RDI the sum so far. 19E8 for the drive table plus two blocks of 210 is 1E08, exactly the photo's value. So `cur_fat_blk` or `fis` of drive E holds 1. The guesses from the source (jobs, symbol tables, TRUE in a pointer) are ruled out or not needed
- *What it means:* the report isn't at fault. Something damaged the table of drives, or filled it in wrongly. It may matter elsewhere, so the check in `MemRep` stays as it is
- *Not reproduced yet:* the same stick image, started from USB 2 by UEFI next to a copy of the HP's NVMe disk, has right tables and a working report. The copy is from 26 December
- *A different bug found on the way:* started from a **USB 3** stick, CalicOS thinks half a second later that the stick was pulled out and put back. C and D disappear, come back as N and O, and start-up ends in the debugger. The port's "changed" flag wasn't cleared at start-up. Fixed in `DskUsb.HC`, being built; not tested yet. The HP's stick is USB 2, so this is **not** shown to be the HP's crash
- *Learnt:* QEMU can start the real stick image from USB under UEFI. Earlier notes said it couldn't, so USB starts had only been tested as SATA disks, and this bug was missed
- *Needed from the HP:* the drive table, and the start-up log that CalicOS writes on the stick

**30 Dec, about 01:33. Found on the HP: Start > System > Memory ends in the debugger.** Reported by Steve with a photo; written down and traced in the source by the planning chat. Not fixed. The stick was started without installing.

```
Fault:0x0E Page Fault        Err Code:00000000
RIP:0000DB48:&MSize2+0x000F  RSP:0307B790
Fault Addr:FFFFFFFFFFFFFFF9
MOV  U64 RAX,U64 F8[RBX]

RAX 0000000000000000   RCX 000000000000000B   RDX 000000000324B028
RBX 0000000000000001   RSP 000000000307B790   RBP 000000000307B790
RSI 0000000000000004   RDI 0000000000001E08   R8  0000000000000000
R9  0000000000000000   R10 00000000000081F0   R11 00000000001006B8
R12 00000000000081F0   R13 0000000000000008   R14 0000000000100700
R15 00000000090A2328
```

- *What it means:* `MSize2` was asked for the size of a heap object at address **1**. It lets 0 through, but reads 8 bytes before anything else: 1 - 8 = the fault address. So some pointer that the report walks over holds 1, not an address
- *Where from:* the menu runs `MemRep;PressAKey;` (`System/Desktop/Classic.HC`). `MemRep` (`System/Adam/Opt/Utils/MemRep.HC`) calls `MSize2` on many things: tasks, symbol tables, documents, drives, screen buffers. Which one isn't known yet: the photo doesn't show the caller
- *To find it:* at the debugger's prompt, `CallerRep(0x307B790);` lists the callers (the number is RBP above). Or run `MemRep;` in QEMU, and with an NVMe disk if it doesn't happen without one
- *A guess, not checked:* a 1 is what `&&`, `||` or `TRUE` gives when it lands in a pointer
- *Also on the screen, before the crash:* unneeded-bracket warnings (`ParenWarning`) for `Gr32Mix`, `GrDisp.HC` line 201, many times over, and an unused variable `mem_task` in `DocLinkFile`. Harmless, but they fill the log
- *Afterwards:* `MemRep` should get a test of its own in the automatic tests. It is already in `Tests/OSTestSuite.HC`

**30 Dec, 01:32. Roadmap merged again** (7a3d460). New from Steve: 10b finish the renaming, 16a every program in ring 3 without a legacy mode, and a simple fresh install with everything on the network off.

**30 Dec, 01:27. Progress files started.** Steve asked for them. The log begins here; earlier work is in the commit messages.

**30 Dec, 01:12. Roadmap pulled** (b586a5a). New from Steve: item 10a, one list of programs to convert, a list of programs to write (Atari 2600 first). Drivers for particular graphics chips are on hold.

**30 Dec, about 01:10. USB stick for the HP made.** From main 1b345a0, a one-stage build. In QEMU it reached the desktop in 10 s with BIOS and 16 s with UEFI, and every ring 3 test passed with both. Written in 56 s, read back, checksum the same. Not yet started on the HP.

# Progress: main roadmap work

## Now (30 Dec 2026, 01:30)

- **The HP starts from the USB stick** (Steve, 30 Dec, about 01:30): splash screen seen, desktop reached. Start > System > Memory crashes it; see the log. Ring 3 tests there (item 9) still to do
- **Waiting for a usage limit:** five Codex jobs resume at 03:15: UEFI loader step M3 (partly done), automatic tests, UDF discs, FAT check, packet viewer
- **Next here:** the rest of item 10 (standard window), then the new items 10a (video without chip drivers) and 10b (finish the renaming)
- **10b has a clash to avoid:** it changes compiler and help files that the ARM64, SQLite and UEFI jobs are changing now. Plan: the parts no branch touches first, the rest when those are merged. Merging needs Steve's word
- **Not tested:** ring 3 and the new windows on the HP and the MacBook; the installer; most games' help pages; drag and drop in Files

## Log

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

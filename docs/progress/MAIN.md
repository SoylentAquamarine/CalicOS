# Progress: main roadmap work

## Now (30 Dec 2026, 01:30)

- **Waiting for Steve:** start the HP from the USB stick, without installing. Then ring 3 tests there (item 9)
- **Waiting for a usage limit:** five Codex jobs resume at 03:15: UEFI loader step M3 (partly done), automatic tests, UDF discs, FAT check, packet viewer
- **Next here:** the rest of item 10 (standard window), then the new items 10a (video without chip drivers) and 10b (finish the renaming)
- **10b has a clash to avoid:** it changes compiler and help files that the ARM64, SQLite and UEFI jobs are changing now. Plan: the parts no branch touches first, the rest when those are merged. Merging needs Steve's word
- **Not tested:** ring 3 and the new windows on the HP and the MacBook; the installer; most games' help pages; drag and drop in Files

## Log

**30 Dec, 01:32. Roadmap merged again** (7a3d460). New from Steve: 10b finish the renaming, 16a every program in ring 3 without a legacy mode, and a simple fresh install with everything on the network off.

**30 Dec, 01:27. Progress files started.** Steve asked for them. The log begins here; earlier work is in the commit messages.

**30 Dec, 01:12. Roadmap pulled** (b586a5a). New from Steve: item 10a, one list of programs to convert, a list of programs to write (Atari 2600 first). Drivers for particular graphics chips are on hold.

**30 Dec, about 01:10. USB stick for the HP made.** From main 1b345a0, a one-stage build. In QEMU it reached the desktop in 10 s with BIOS and 16 s with UEFI, and every ring 3 test passed with both. Written in 56 s, read back, checksum the same. Not yet started on the HP.

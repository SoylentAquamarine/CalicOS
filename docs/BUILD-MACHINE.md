# The build machine (ThinkStation)

A Lenovo ThinkStation P310 that Steve handed over on 28 December 2026 for building and testing
CalicOS: Xeon E3-1225 v5 (4 cores, VT-x), 23 GB RAM, one 2 TB hard disk, Wi-Fi. Arch Linux on the
whole disk.

Work locally as `steve` in `~/Projects/CalicOS` or a separate Git worktree. Run `tools/build.sh` from the checkout root. Keep images in `~/images`. See [Build](BUILD.md) and [QEMU tests](QEMU-SWEEP.md).

## Set-up and tuning (28 December 2026)

- Up to date (`pacman -Syu`). VirtualBox 7.2 with DKMS modules, QEMU, clang/lld (the old C loader, for tests),
  dosfstools, mtools, xorriso, socat, and everyday tools (htop, tmux, git, jq, ripgrep, ncdu...).
- Processor: performance governor (`cpupower`, at every start).
- Disk: BFQ scheduler for spinning disks, root mounted `noatime`. Its head parking can't be
  changed (APM not supported).
- Memory: 8 GB compressed swap in RAM (zram, zstd).
- Logs capped at 500 MB; pacman downloads 10 at a time; package cache trimmed weekly
  (`paccache.timer`); mirror list refreshed weekly (`reflector.timer`).

**The disk is old:** about 73,000 powered-on hours and 169,000 head parks (SMART healthy, no bad
sectors, 28 Dec 2026). Keep nothing on it that can't be rebuilt from git.

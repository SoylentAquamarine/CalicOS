# The build machine (ThinkStation)

A Lenovo ThinkStation P310 that Steve handed over on 28 December 2026 for building and testing
CalicOS: Xeon E3-1225 v5 (4 cores, VT-x), 23 GB RAM, one 2 TB hard disk, Wi-Fi. Arch Linux on the
whole disk, set up by Claude.

## Reaching it

- `ssh thinkbuild` (user `steve`, builds and tests) or `ssh lenovo` (root), key only, no passwords
  over the network. Both names are in the Windows PC's `~/.ssh/config`.
- Its address comes from the router (10.0.0.13 at the moment) and has changed once. If it
  times out, find port 22 on 10.0.0.x and update `HostName` in `~/.ssh/config`.
- It joins the home Wi-Fi by itself (iwd, systemd-networkd). It starts from its disk; with a USB
  stick in, the firmware starts the stick first. A "system fan" warning at power-on needs F1.

## What is where

| Path | What |
|---|---|
| `/home/steve/Projects/templeos` | The image build, same layout as on linuxbox: `upstream/` (TempleOS 5.03 sources), `baseline.raw`, `vm/` (VirtualBox VMs TempleStorage and TempleHP) |
| `/home/steve/Projects/templeos/qsweep` | QEMU tests: `sweep.sh`, `base.raw`, one folder per run |

## Using it

- Image build: `tools/build-image.sh`, run on the ThinkStation itself (`BH=thinkbuild` is the
  default and points at localhost here). About 12 minutes since 28 Dec 2026 (was 22): each
  typed step waits for a marker on the build VM's serial port (`tools/Mk.HC`, log
  `/tmp/ts-com1.log`) instead of a fixed time. The boots still wait a fixed 70-90 s each.
  Result in `~/images/build`; finished images are kept in `~/images`.
- QEMU tests: `qsweep/sweep.sh start|stop LABEL`, KVM. The ring 3 tests use it.
- VirtualBox and KVM share the processor: KVM only takes VT-x while a QEMU machine runs
  (`kvm enable_virt_at_load=0`), so don't run a QEMU test during an image build.

## Set-up and tuning (28 December 2026)

- Up to date (`pacman -Syu`). VirtualBox 7.2 with DKMS modules, QEMU, clang/lld (boot loader),
  dosfstools, mtools, xorriso, socat, and everyday tools (htop, tmux, git, jq, ripgrep, ncdu...).
- Processor: performance governor (`cpupower`, at every start).
- Disk: BFQ scheduler for spinning disks, root mounted `noatime`. Its head parking can't be
  changed (APM not supported).
- Memory: 8 GB compressed swap in RAM (zram, zstd).
- Logs capped at 500 MB; pacman downloads 10 at a time; package cache trimmed weekly
  (`paccache.timer`); mirror list refreshed weekly (`reflector.timer`).

**The disk is old:** about 73,000 powered-on hours and 169,000 head parks (SMART healthy, no bad
sectors, 28 Dec 2026). Keep nothing on it that can't be rebuilt from git.

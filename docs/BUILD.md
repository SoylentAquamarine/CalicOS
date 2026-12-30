# Building CalicOS

CalicOS builds from this repository alone, with no network and no other project's files.

```
tools/build.sh
```

The result is `build/calicos-<revision>.raw`, a whole-disk image: write it to a USB stick with
`tools/write-stick.ps1` (Windows) or `dd` (Linux), or start it in QEMU.

## Host tools

A Linux computer with these packages (Arch names; other distributions have the same tools):

| Tool | Package | Used for |
|---|---|---|
| bash, coreutils, git | base | the script |
| python3, python-pillow | python, python-pillow | packing files, the disk layout, checking the screen |
| mcopy, mmd | mtools | copying files onto the FAT partitions |
| mkfs.fat | dosfstools | making the partitions |
| qemu-system-x86_64 with KVM | qemu-full (or qemu-base) | running the system while it compiles itself |
| OVMF | edk2-ovmf | UEFI firmware for QEMU (`/usr/share/edk2/x64`; set `FW=` if elsewhere) |
| clang, lld-link | clang, lld | the UEFI loader (`tools/uefi/loader.c`) |

Nothing else is downloaded or read from outside the repository.

## What the build does

1. Compiles the UEFI loader with clang.
2. Makes the disk on the host: MBR, C and D (FAT32) and an EFI partition, the layout the HP and
   the MacBook use. Copies `src/` to C and D, packing the files `src/PACKED.TXT` names
   (`tools/calicos_compress.py`, byte-identical to TempleOS's packing). Adds the bootstrap compiler
   and kernel from `bootstrap/`.
3. **Stage 1:** starts the disk in QEMU (no network card). At start-up the system runs
   `C:/Temp/SelfBuild.HC` (`tools/SelfBuild.HC`): it recompiles the compiler and both kernels
   (C standard, D safe mode) from the source on the disk with its own installer, installs the
   boot menu, and reports on the serial port.
4. **Stage 2:** starts the kernel and compiler built in stage 1, which build everything again.
   So the finished system comes from `src/`, not from the bootstrap binaries.
5. Starts the finished disk and checks that the desktop appears.

Work files and screenshots are in `build/work-<revision>/`; each stage's compile output is in
the image's `C:/Logs/SelfBuildC.DD` and `SelfBuildD.DD`.

## Why there is a bootstrap

Calico C is compiled by the Calico C compiler, which runs only inside CalicOS. So a build has
to start from a compiler that already works: `bootstrap/Compiler.BIN` and
`bootstrap/Kernel.BIN.C`, made by CalicOS's own build (see `bootstrap/README.md`). The build
replaces both with ones compiled from `src/`. Updating the bootstrap is only needed when the
compiler changes in a way the old one can't compile.

## SSH keys

Images have no SSH keys unless you ask: `KEYS=1 tools/build.sh` puts `ssh/Keys.HC` (made by
`tools/ssh-keys.py`, git-ignored, secret) into the image as `etc/ssh/Keys.HC`. Never share an
image built with KEYS=1.

## Without git

`tools/build.sh` also runs from a plain copy of the files (no `.git`): the build is then named
`src`, or `REV=name tools/build.sh`.

## Write a USB stick on the ThinkStation

Identify the removable device with `lsblk -o PATH,SIZE,MODEL,TRAN,MOUNTPOINTS` and unmount its partitions. Replace both placeholders below. The command erases the entire target disk. Verify its model and size before running it.

```sh
sudo dd if=build/calicos-REV.raw of=/dev/sdX bs=4M conv=fsync status=progress
```

## Verified builds

| Date | Commit | How | Result |
|---|---|---|---|
| 29 Dec 2026 | 0bf9897 | Fresh `git clone` from GitHub, `unshare -rn tools/build.sh` (no network device at all) on the ThinkStation (Arch) | Stage 1 and 2 passed; desktop in QEMU. Image SHA-256 843f6394780cb1fa56badc0cb5b1e2a700ff8f1fb3d7713b0f236a8d5ace104c |
| 29 Dec 2026 | bd9a1c6 | `tools/build.sh` on the ThinkStation: FAT12/16, ISO 9660, ext, disk manager, packet capture, EfiCompile | Stage 1 and 2 passed; desktop and each feature tried in QEMU. Image SHA-256 1099856adca2a78fa069b7eac8598d7ac998055267f0a21cc17e40f501e3f6af |

Stage 2's compiler and kernel differ from stage 1's (stage 1 is compiled by the bootstrap
compiler); whether a third stage reproduces stage 2 byte for byte is not checked yet.

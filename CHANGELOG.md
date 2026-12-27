# Changelog

## 2026-12-26 (evening) � RTL8168 receive fixed, SSH to the HP, TempleOS installed on the NVMe

- RTL8168ep (HP): receive works and SSH reaches the HP in legacy and UEFI mode. The MAC is taken over from the DASH controller in Linux order, with a reset after it. The interrupt status is acknowledged, and receive restarts after "no free entries". PCIe no-snoop is off, and shared rings are flushed from the cache. The boot log has short card diagnostics and is saved every 10 s.
- NVMe install: `tools/nvme-install/NvInstall.HC` copies the stick to the NVMe over SSH. It marks the NVMe's kernels, and a marked kernel mounts the NVMe first as C, even with the stick in (`BootOnNVMe`, DskNVMe.HC). `tools/uefi/add-esp.sh` adds an EFI System Partition to every image. `tools/nvme-install/qemu-nvme-test.sh` rehearses the whole thing in QEMU.
- Done on the HP: install took 149 s, all blocks were verified, and it boots from the NVMe under UEFI with C on the NVMe. Fixed address 10.0.0.240 (`Home/NetCfg.TXT`).
- `ssh-keys.py` keeps the HP's address. Notification beep for permission prompts (user settings).

## 2026-12-26 — UEFI boot, network at boot, SSH server

### UEFI

- New UEFI loader (`tools/uefi`): boots the same stick on UEFI machines. The desktop is drawn on the firmware's framebuffer. PCI is reached through I/O ports, and device registers above 4 GB are mapped. Low memory is cleared, and kept clear of firmware areas. Tested in QEMU with OVMF, then on the HP: desktop, mouse and keyboard work.

### Network

- The network starts by itself at boot (`desktop/NetBoot.HC`), and the result goes into `BootLog.TXT`.
- The fence now also allows the home network 10.0.0.x. Nothing past the router.
- RTL8168 (the HP's chip): switches its I/O ports on and wakes the PHY if UEFI left them off. Records chip and link state for the boot log. Still untested on the HP.
- TCP can accept calls now, off until `TCPListen(port)`: one port, only from our own network, at most 2 half-open.

### SSH server

- New `ssh/`: SHA-256/512, X25519, Ed25519, ChaCha20-Poly1305 in HolyC, all checked against Python's `cryptography`. An SSH server with key-only login. OpenSSH logs in and runs HolyC. See [ssh/README.md](ssh/README.md).
- `tools/ssh-keys.py` makes the keys outside the repository and sets up `ssh templeos`.
- `tools/qemu-dev.sh` runs HolyC files in QEMU without a rebuild, and records the Adam task's messages.

## 2026-12-25 — NVMe storage on VirtualBox

### Verified in TempleOS

- Compared all six PCI BARs from the hardware scan with two live configuration reads. The controller registers use BAR0. The earlier port value came from BAR2. Read controller capabilities through the uncached alias.
- Added a standalone HolyC test for polled NVMe queues. Identified one 128 MiB namespace with 512-byte logical blocks. Verified 40 reads including both boundaries. Wrote a pattern to one zero sector on the disposable disk, flushed, compared every byte, restored zeros and verified the restoration.
- Replaced unsupported conditional expressions in the PCI report with numeric decode and bus-master flags. Refreshed the CD after swapping diagnostic images.

See [test procedure and screenshots](tools/nvme-test/README.md). The standalone experiment is separate from the packaged detection driver.

### In progress

- Prepared an isolated storage VM with a cloned IDE system disk and a fresh NVMe test disk. The controller BAR differs between VMs. Use the actual configuration for each run.
- Stock block dispatch has no NVMe case. Stock Fmt selects FAT32 only for ATA. Kernel integration, filesystem mounting, persistence and disk utilities require separate verification. NVMe boot remains out of scope.

### Kernel integration checkpoint

- Added an experimental block dispatch and FAT32 format path for a disposable clone. The kernel compiled without warnings or errors. IDE reboot stopped in the debugger during ATAPI setup. No FAT32 mount or file test has passed yet.
- Added the [developer checkpoint](docs/NVME_HANDOFF.md), build and fault screenshots, and a separate reusable reset guide. Model selection now comes first.
- Recovered the IDE boot on TempleStorage. The fault came from an empty CD/DVD port answer at install time. Booted stock drive D, reinstalled C with the upstream VM-installer answers through XTalk (probe 1 HD, probe 2 DVD) with 0 errors and 0 warnings. The patched kernel now boots from C, and C, D and T mount correctly ([screenshot](tools/nvme-test/st14.png)).
- Connected NVMe to the block layer as drive L ([NvBlk.HC](tools/nvme-test/NvBlk.HC)). On the disposable scratch disk, a FAT32 format and mount passed, along with create, growth, copy, rename, subdirectory and delete, and DskChk with 0 errors. The data persisted across a hard power-off (verified from the host) and a cold boot (remounted and compared in the guest). TempleOS 5.03 has no defragmentation tool. Linux fsck.fat rejects TempleOS-formatted FAT32 volumes, ATA ones included. NVMe boot is still deferred.
- Wrote a legacy-BIOS TempleOS boot stick for the HP EliteDesk: the TempleStorage image's boot loader, C and D, plus the Arch installer restored on a third partition. It was verified against the image. The HP's internal drive was not touched. This is a boot test only: TempleOS cannot read the HP's disks after start-up until the kernel can read NVMe during boot.

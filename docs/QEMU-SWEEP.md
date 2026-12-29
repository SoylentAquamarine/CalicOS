# QEMU hardware sweep: results

Tested 28 December 2026 with QEMU 11.0.1: machine q35, UEFI (OVMF), 2 CPUs, 2 GB, booting from the AHCI disk. The image was the CalicOS build 5ba6937 with the SATA-marked kernel. The CPU was emulated (TCG), because KVM can't run while a VirtualBox VM is running. The script is [tools/qemu/sweep.sh](../tools/qemu/sweep.sh), and the VirtualBox results are in [VBOX-SWEEP.md](VBOX-SWEEP.md).

**First, every device was looked at:** does CalicOS see it, and does a driver take it? Then the ones without a driver get one, a few at a time, most useful first.

**Passing in QEMU doesn't prove a driver on a real card.**

## Network

Each card was then tried as the only card: "Works (SSH)" means the address came from DHCP and SSH ran a command through that card.

| QEMU device | Card | PCI ID | Driver | Result |
|---|---|---|---|---|
| e1000 | Intel 82540EM | 8086:100E | `E1000.HC` | Works (SSH) |
| e1000-82545em | Intel 82545EM | 8086:100F | `E1000.HC` | Works (SSH) |
| e1000e | Intel 82574L | 8086:10D3 | `E1000.HC` | Works (SSH) |
| e1000-82544gc | Intel 82544GC | 8086:100C | `E1000.HC` (ID added) | Works (SSH) |
| pcnet | AMD PCnet | 1022:2000 | `PCnet.HC` | Works (SSH) |
| virtio-net-pci | virtio network | 1AF4:1000 | `VirtioNet.HC` | Works (SSH) |
| rtl8139 | Realtek RTL8139 | 10EC:8139 | `RTL8139.HC` (new) | Works (SSH) |
| ne2k_pci | NE2000 (Realtek 8029) | 10EC:8029 | `NE2000.HC` (new) | Works (SSH) |
| i82557b, i82559er, i82550, i82562 (eepro100) | Intel 8255x | 8086:1229, 8086:1209 | `E100.HC` (new) | Works (SSH) |
| tulip | DEC 21143 | 1011:0019 | `Tulip.HC` (new) | Works (SSH). The same driver takes the 21140, Hyper-V's Legacy Network Adapter (not tested) |
| vmxnet3 | VMware vmxnet3 | 15AD:07B0 | `Vmxnet3.HC` (new) | Works (SSH). VMware's own card, so it should work there too (not tested) |
| igb | Intel 82576 | 8086:10C9 | `E1000.HC` | Works (SSH). It needed Intel's "advanced" list entries, queue 0 switched on, and the PHY told to negotiate (QEMU's trace showed the link never came up). The same path is used for I350, I210 and I211 (not tested) |

## Sound

| QEMU device | PCI ID | Driver | Result |
|---|---|---|---|
| AC97 | 8086:2415 | `AC97.HC` | Found |
| intel-hda (ICH6) | 8086:2668 | `HDA.HC` | Found |
| ich9-intel-hda | 8086:293E | `HDA.HC` | Found |
| sb16 | ISA | `SB16.HC` | Found (v4.05) |
| ES1370 | 1274:5000 | `ES1370.HC` (new) | Plays in real time: 43 blocks of 2048 frames in 2 s at 44.1 kHz |
| virtio-sound-pci | 1AF4:1059 | `VirtioSnd.HC` (new) | Works: 87 blocks of 1024 frames in 2 s (44.1 kHz), and a 440 Hz tone recorded through QEMU's WAV output measured 440 Hz |
| cs4231a, gus | ISA | none | Not seen, no driver |

QEMU was given no sound output, so playing wasn't checked. It was checked in VirtualBox.

## Disks

Each controller had one disk with a FAT32 partition and a test file. "Works" means the partition got a drive letter and the file was read back; for the new drivers, a file was also written and read back.

| QEMU device | PCI ID | Driver | Result |
|---|---|---|---|
| AHCI (q35's own), boot disk | 8086:2922 | kernel `DskAhci.HC` | Works: C: |
| AHCI, a second disk | 8086:2922 | kernel `DskAhci.HC` | Works: E: |
| nvme | 1B36:0010 | kernel `DskNVMe.HC` | Works: L: |
| mptsas1068 | 1000:0054 | `LsiMpt.HC` + `Scsi.HC` | Works: L: |
| virtio-blk-pci (old and new kind) | 1AF4:1001, 1AF4:1042 | `VirtioBlk.HC` + `Scsi.HC` (new) | Works: L:, written and read back |
| virtio-scsi-pci (old and new kind) | 1AF4:1004, 1AF4:1048 | `VirtioScsi.HC` + `Scsi.HC` | Works after a fix: L:, written and read back |
| megasas, megasas-gen2 | 1000:0060, 1000:0079 | `MegaRaid.HC` (new) | Works on both: mounted as L:, read; on gen2 a 70 KB write read back the same |
| lsi53c895a | 1000:0012 | none | No driver |
| am53c974 | 1022:2020 | none | No driver |
| pvscsi | 15AD:07C0 | `Pvscsi.HC` (new) | Works: mounted as L:, read, and a 70 KB write read back the same. VMware's own controller, so it should work there too (not tested) |
| sdhci-pci with an SD card | 1B36:0007 | `Sdhci.HC` (new) | Works: a 64 MB card (standard capacity) and a 4 GB card (high capacity), sizes exact, file read, 70 KB write read back the same. Any reader of PCI class 08 05 is tried |

**The virtio-scsi fix.** QEMU's UEFI puts virtio's 64-bit register ranges above 4 GB, and the driver gave up there. The setup that all modern virtio devices share is now in `src/System/Drivers/VirtioPci.HC`, which maps such ranges with the kernel's `MmioMap`. It also accepts the "transitional" IDs QEMU uses by default.

## USB

Each controller had a USB keyboard, mouse, tablet and memory stick.

| Controller | Keyboard, mouse | Tablet | Memory stick |
|---|---|---|---|
| piix3-usb-uhci (USB 1.1) | Works | | Works: L:, file read |
| ich9-usb-uhci1 (USB 1.1) | Works | | Works: L:, file read |
| pci-ohci (USB 1.1) | Works | | Works: L:, file read |
| usb-ehci (USB 2) | Works | | Works: L:, file read |
| qemu-xhci (USB 3) | Works | Found | Works: L:, file read |
| nec-usb-xhci (USB 3) | Found | Found | |
| qemu-xhci with a usb-hub: keyboard, mouse and stick behind it | Works | | Works: L:, file read (new: hubs on xHCI) |
| qemu-xhci, a hub behind a hub: keyboard and stick two hubs deep | Works | | Works: L:, file read (kernel e5b4688) |
| usb-uas on xHCI (USB attached SCSI) | | | Not recognised: QEMU's offers only UAS. Real UAS drives also offer bulk-only mode as their first setting, which CalicOS uses (alternate settings are skipped), so they should work at bulk-only speed. A UAS driver would only make them faster |
| usb-wacom-tablet on xHCI | Found as a mouse | | |


## Screen

Every card was the only display, with UEFI.

| QEMU device | PCI ID | Result |
|---|---|---|
| VGA (standard) | 1234:1111 | Starts: firmware framebuffer |
| bochs-display | 1234:1111 | Starts |
| cirrus-vga | 1013:00B8 | Starts |
| qxl-vga | 1B36:0100 | Starts |
| virtio-vga, virtio-gpu-pci | 1AF4:1050 | Starts |
| vmware-svga | 15AD:0405 | Starts |
| ramfb | | Starts |
| ati-vga | 1002:5046 | Starts |

None has a chip driver yet. That is step 6 of [VIDEO.md](VIDEO.md).

## Input

| QEMU device | Result |
|---|---|
| PS/2 keyboard and mouse (i8042) | Works |
| virtio-keyboard, virtio-mouse (1AF4:1052) | Works with `VirtioInput.HC` (new): keys and clicks sent through QEMU's monitor arrived (19 events), and a 40,30 move moved the pointer by 40,30 |
| virtio-tablet (1AF4:1052) | Found by `VirtioInput.HC`. Moving it needs a VM with a window, as with VirtualBox's tablet |
| vmmouse (`-machine vmport=on`) | Works as a plain PS/2 mouse. The earlier failure was QEMU's: on q35 `-device vmmouse` is refused, the machine option is needed. Its absolute mode (VMware mouse integration, through the VMware backdoor port) is not used: it would need a change to the kernel's PS/2 mouse code |

## To do, most useful first

1. ~~RTL8139~~: done.
2. ~~USB hubs on xHCI~~: done for USB 2 and 1.1 hubs, up to 5 deep. USB 3 hubs are still to do: QEMU has none, so they need a real one, on the HP.
3. ~~Intel 8255x~~ and ~~igb~~: done.
4. ~~ES1370~~ and ~~virtio-sound~~: done.
5. **LSI 53C895A**, **AM53C974**. (~~pvscsi~~, ~~MegaRAID~~ and ~~SD cards~~: done.)
6. ~~NE2000~~, ~~virtio input~~, ~~Tulip~~ and ~~vmxnet3~~: done.

## Run on the ThinkStation

From the checkout root, substitute the actual image filename. Install socat and the build dependencies. The stop step uses sudo for read-only access to the overlay via /dev/nbd1. Check that this device is free. Run one test at a time and stop it before replacing the base.

```sh
sh tools/qemu/sweep.sh base build/calicos-REV.raw
sh tools/qemu/sweep.sh start intel -- -device e1000,netdev=net0
# Inspect the guest, then collect the screen and logs
sh tools/qemu/sweep.sh stop intel
```

Results go in `~/images/qsweep/intel/`. For SSH, build privately with KEYS=1 and use `ssh -p 2240 templeos-qemu`.

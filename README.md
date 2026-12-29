[Roadmap](ROADMAP.md) | [Changelog](CHANGELOG.md) | [Video plan](docs/VIDEO.md) | [VirtualBox drivers](docs/VBOX-SWEEP.md)

# CalicOS

CalicOS is a 64-bit operating system based on TempleOS 5.03. Version 0.1.0.

Website: https://soylentaquamarine.github.io/CalicOS/

TempleOS was written by Terry A. Davis: a complete system with its own language (HolyC, which CalicOS continues as Calico C), compiler, file system, editor and graphics, which he released into the public domain. CalicOS keeps what makes it TempleOS (HolyC everywhere, the whole system small enough to read) and adds what it needs to run on today's computers and networks.

## What it does today

- **Runs on real computers:** an HP EliteDesk 705 G4 (from its NVMe disk) and a 2009 MacBook Pro (from its internal disk, starting by itself). It also runs in VirtualBox and QEMU.
- **Starts on UEFI and old BIOS machines.** Its own UEFI loader, with a boot menu: standard desktop, command line, safe mode, and a plain 640x480 screen.
- **Disks:** SATA (AHCI), NVMe, IDE, USB sticks, SD cards, MegaRAID, VMware pvscsi, LSI, BusLogic and virtio adapters. FAT32 and TempleOS's own RedSea.
- **USB 1.1, 2 and 3:** keyboards, mice, tablets and memory sticks, also behind hubs (USB 2 and 1.1 hubs, up to 5 deep). Sticks can be plugged in and pulled out while it runs (xHCI root ports so far); a stick pulled during a read no longer freezes the system.
- **Network:** Intel (8255x, E1000 family, 82576/I350/I210), Realtek (RTL8139 and RTL8168), NE2000, DEC Tulip, VMware vmxnet3, NVIDIA nForce, AMD PCnet and virtio cards. Automatic addresses, name lookups, ping, TCP.
- **SSH server** written in Calico C, with key-only login. Its encryption is checked against Python's `cryptography`.
- **Sound:** Sound Blaster 16, Ensoniq AudioPCI (ES1370), AC97, Intel HD Audio and virtio sound.
- **Desktop:** a classic desktop with a taskbar and a Start menu (with a calico cat), a Control Panel, and a manual with the specifications. A standard window frame for every program is being built (title bar with minimise, maximise and close, File / Tools / Help, scroll bars, status bar).
- **System log:** drivers and services write to a log (Start > System > Messages), not over the desktop.
- **TempleOS's programs and games** run with their pictures: 39 files with broken pictures in the source copy are repaired at build time from the original TempleOS 5.03 disc (`tools/fix_pictures.py`).
- **Screen:** a display driver layer, being built up to higher resolutions and full colour. See [docs/VIDEO.md](docs/VIDEO.md).
- **Drivers for every device VirtualBox offers**, with the results and a guide to adding a driver in [docs/VBOX-SWEEP.md](docs/VBOX-SWEEP.md). QEMU's devices are being worked through the same way: [docs/QEMU-SWEEP.md](docs/QEMU-SWEEP.md).

Next on the [roadmap](ROADMAP.md): the standard window everywhere (item 10), a file explorer, a splash screen, then higher resolutions, memory protection (ring 3 has started) and accounts. The folder layout is done ([docs/FILE-LAYOUT.md](docs/FILE-LAYOUT.md)).

## Hardware compatibility

| Machine | Status |
|---|---|
| HP EliteDesk 705 G4 (AMD Ryzen) | Starts from NVMe. Network (Realtek), USB and screen work. No Wi-Fi |
| MacBook Pro 15", mid 2009 | Starts by itself from its disk. Network (nForce), USB, keyboard, trackpad (press to click) and screen work. No Wi-Fi |
| VirtualBox 7.2 | Every device works except the floppy |
| QEMU 11 | The common devices work. Others are being added |

Every part of every machine, with its ID and driver: [docs/HARDWARE.md](docs/HARDWARE.md).

## How the repository works

The repository holds only CalicOS's own code. Changes to the TempleOS kernel are generated from the upstream source at build time ([kernel/](kernel/README.md)), so it contains no copy of the TempleOS source or disc image.

| Path | What it is |
|---|---|
| [kernel/](kernel/README.md) | Kernel changes, applied to the upstream source at build time |
| [drivers/](drivers/) | Hardware drivers: network, sound, SCSI, display settings |
| [desktop/](desktop/) | The classic desktop and start-up |
| [settings/](settings/README.md) | The Settings folder |
| [network/](network/README.md), [ssh/](ssh/README.md) | Network stack and SSH server |
| [tools/](tools/) | Build, install and test scripts. `tools/build-image.sh` makes a bootable image; `tools/uefi/` is the UEFI loader |
| [docs/](docs/) | Plans, test results and notes on how TempleOS works ([ANALYSIS.md](docs/ANALYSIS.md)) |
| [ROADMAP.md](ROADMAP.md) | What comes next, in order |
| [CONTRIBUTING.md](CONTRIBUTING.md) | How changes are made, tested and undone |

## Credits

- TempleOS by Terry A. Davis: https://templeos.org/
- Source used for the build: https://github.com/cia-foundation/TempleOS (commit `c26482b`); pictures in 39 of its files are taken from the original TempleOS 5.03 disc from templeos.org
- Other borrowed pieces and their licences: [THIRD-PARTY.md](THIRD-PARTY.md). Notices: [NOTICE.md](NOTICE.md).

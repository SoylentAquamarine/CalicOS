# More drivers, without owning the hardware

Asked for by Steve, 30 December 2026: fill out the drivers for our own computers and for the devices most computers have, mark the untested ones as **experimental**, and let the logs tell us whether they work. A side job, next to the numbered roadmap.

## The lists we can use

| List | What it tells | Terms |
|---|---|---|
| [pci.ids](https://pci-ids.ucw.cz/) | The name of every known PCI device: 2,527 makers and 22,165 devices (27 December 2026) | GPL 2 or later, or BSD 3-clause. We take BSD |
| [usb.ids](http://www.linux-usb.org/usb-ids.html) | The same for USB | Not checked yet |
| [DevicePopulation](https://github.com/linuxhw/DevicePopulation) | **How often each device was seen** in the computers of Linux users. From March 2023, so the newest are missing | CC BY 4.0 |

These say what a device is **called**, not how to talk to it. For that, in this order:

1. the maker's own manual, where there is one
2. a driver under a free licence, to translate or to learn from. **OpenBSD's** are the best source: small, readable, and those below are under its ISC-style licence or BSD, both allowed for us. Keep the copyright notice in our file and add a row to [THIRD-PARTY.md](../../THIRD-PARTY.md)
3. Linux's drivers are GPL 2. Read them to understand a device, but don't copy or translate them into CalicOS

**One driver, many devices.** Devices that follow a common standard need no list at all: AHCI, NVMe, xHCI, HD Audio, SD readers. That is why disks, USB and sound already work on computers nobody tried. Network cards have no such standard, so that is where the work is.

## Where we stand

`python3 tools/driver_coverage.py` compares our drivers with the seen devices. On 30 December 2026: **our drivers accept 65% of the wired network cards seen.** Accepting isn't the same as tested.

## Order

Most computers helped for the least work first. The percentages are of all wired cards seen.

| | Driver | Adds | Learn from | Can be tested in |
|---|---|---|---|---|
| 1 | Realtek RTL810xE (10EC:8136), 100 Mbit. Close to our `RTL8168.HC` | 8.5% | `ic/re.c` | Real only |
| 2 | The older Intel cards missing from `E1000.HC`, mostly 8256x | up to 4.9%, with 6 | Intel's manuals, `if_em` | Real only |
| 3 | Atheros and Killer (1969:...), several families | 7.3% | `pci/if_alc.c` and `if_ale.c`, `if_age.c` | Real only |
| 4 | Broadcom NetXtreme and NetLink (14E4:...) | 5.9% | `pci/if_bge.c` | Real only |
| 5 | **USB network adapters:** the standard kind (CDC), then Realtek 8152/8153 and ASIX. A cheap adapter then helps any computer | | `usb/if_cdce.c`, `if_ure.c`, `if_axen.c` | QEMU has the standard kind (`usb-net`) |
| 6 | **2.5 gigabit:** Realtek 8125 and Intel I225, I226. More common now than in the 2023 numbers | 2.4% | `pci/if_rge.c`, `if_igc.c` | Real only |
| 7 | **USB sound,** also headsets | | `usb/uaudio.c` | QEMU `usb-audio` |
| 8 | Marvell Yukon, NVIDIA MCP61 | 2.3%, 0.9% | `pci/if_msk.c`; our `NForce.HC` | Real only |
| 9 | Newer laptop touchpads (I2C) | | `i2c/ihidev.c`, `hid/hidmt.c` | Real only |
| 10 | Realtek card readers | | `pci/rtsx_pci.c` | Real only |
| 11 | UFS storage, virtual random numbers (`virtio-rng`) | | `ic/ufshci.c` | QEMU |

1 to 4, 6 and 8 together would bring the wired cards to roughly 95%. Check each number again with the tool. TPM is in [ENCRYPTION.md](../ENCRYPTION.md). Drivers for graphics chips stay on hold (Steve, 30 December 2026).

**Our own computers.** Still without a driver: Wi-Fi in the HP (Intel 9260) and the MacBook (Broadcom BCM4322), Bluetooth, FireWire. The HP's sound isn't in [HARDWARE.md](../HARDWARE.md): try it.

## Everything else in a computer

Steve, 30 December 2026: the other hardware too, and which way to go. Counted in the same list. Where a standard exists, one driver covers nearly everything, so the work is in making that one driver good, not in adding more.

| What | Today | What is missing |
|---|---|---|
| **Screen** | About every PC with UEFI, through the firmware | Changing the size while running, speed. Chip drivers are on hold |
| **Disks** | About 94% of the controllers follow a standard we have: AHCI, IDE, NVMe | **Intel's RAID mode**, below. NVMe drives that use 4096-byte blocks |
| **USB** | All four kinds of controller | USB 3 hubs. What is plugged in counts too: next table |
| **Sound** | HD Audio, nearly every PC since 2005. The driver starts on any of them | **It picks one output and stays there.** See below. Newer Intel laptops with a separate sound processor need another driver |
| **Card readers** | Standard SD readers | Realtek's own kind, almost all of the others. Item 10 above |
| **Keyboard and touchpad** | PS/2 and USB | Touchpads, and some keyboards, on I2C. They need ACPI, below |
| **Wired network** | 65% | The table above |
| **Wi-Fi** | 0% | Below |

**1. Intel's RAID mode: most gain for little work.** Many office PCs and laptops, Dell above all, come with the disk in "RAID" or "RST" mode, even with one disk. CalicOS then sees no disk.

- [ ] The older kind (8086:2822, 282A, 2826, about 60% of the RAID controllers seen) is an ordinary AHCI controller under another class number. `DskAhci.HC` looks only for class 01 06 01. Accept these as well. **Reading only at first,** and never write to a disk that belongs to a real RAID set
- [ ] The newer kind, Intel VMD (8086:9A0B, 467F and others), hides NVMe drives behind a second PCI bus. A small driver of its own; FreeBSD has one (`sys/dev/vmd/vmd.c`, BSD 2-clause). Until then the installer says which firmware setting to change

**2. Sound that comes out of the right place.** On the HD Audio driver we have:

- [ ] Look at every codec and every controller, not the first that answers. The first is often the one for the TV cable
- [ ] Notice when headphones are plugged in, and switch
- [ ] Let the person choose the output, in Control Panel > Sound
- [ ] Microphone and recording

**3. ACPI, the piece under many others.** The firmware's own description of the computer. CalicOS reads only its simple tables. The rest is a small program that has to be interpreted. With it come: proper switch-off, sleep, battery level, the lid, laptop brightness, and where the I2C touchpad is. **For a laptop as the main computer this matters more than any single driver.** Large; the language is documented, and OpenBSD and ACPICA (BSD licence) have interpreters to learn from

**4. USB things, in one go.** A USB device says which class it is, so a driver for a class covers every maker:

| Class | Gives | State |
|---|---|---|
| Keyboard, mouse, tablet | | Works |
| Storage | Sticks, disks | Works |
| Hub | | USB 2. USB 3 to do |
| Game controllers (HID) | **The Atari emulator and the games** | **Written, experimental:** [GAME-CONTROLLERS.md](../GAME-CONTROLLERS.md). Tried in QEMU only. Xbox controllers have their own way |
| Network (CDC) | Adapters, and a phone's shared connection | Item 5 above |
| Sound | Headsets, speakers | Item 7 above |
| Printer | With the printing system | Later |
| Camera (UVC) | | Later |
| Bluetooth adapters | With Bluetooth | Later |

## What stops CalicOS from starting at all

Worth more than any driver, because nothing else can be tried until it starts.

- [ ] **Secure Boot.** Nearly every PC since about 2012 has it, usually switched on, and then it refuses our loader, because it isn't signed by a key the PC knows. **For now: switch it off, or add our key to the computer** ([how that works](https://www.rodsbooks.com/efi-bootloaders/secureboot.html)). The start page for testers has to say how. Getting a signature that every PC accepts means an examination through Microsoft, with [strict rules](https://techcommunity.microsoft.com/blog/hardware-dev-center/updated-microsoft-uefi-signing-requirements/1062916). Not now
- [ ] **A warning for people with Windows:** changing Secure Boot can make Windows ask for the BitLocker recovery key. They must have that key **before** they change anything
- [ ] Computers with 32-bit UEFI, some cheap tablets and the oldest Intel Macs. Needs a second loader. Low
- [ ] Try the stick in many virtual computers at every build: BIOS and UEFI, 1 to 32 processors, 2 GB to 64 GB of memory, with and without each controller

## The order over everything

1. The safety net: experimental mark, hardware report, start without experimental drivers
2. Instructions for Secure Boot, with the BitLocker warning
3. Intel's RAID mode, older kind
4. Realtek 8136, then the other wired cards
5. Sound: all outputs, headphones
6. USB network adapters and game controllers
7. Intel VMD, 2.5 gigabit, card readers
8. ACPI
9. Touchpads
10. Wi-Fi, by itself, beside the others

## Wi-Fi: a project of its own

Two halves: the radio driver, and everything above it: finding networks, joining, and WPA2 and WPA3 encryption. The second half is written once.

- **Start with Intel**, 47% of the Wi-Fi seen. OpenBSD's `if_iwm.c` covers the HP's 9260 and its relatives, about 19%; `if_iwx.c` covers the newer ones. About 12,000 lines each, so this is large
- **It can be tested here:** the HP has the 9260
- Intel's cards need a file from Intel (firmware), loaded into the card at start. It can't be written in Calico C. **Steve decides** whether CalicOS may carry such files, and its licence must be read first
- QEMU has no Wi-Fi card, so everything needs the real thing

## Experimental drivers

- [ ] A driver is **experimental** until someone has seen it work on the real device. Its line in the source says so, and so do the log and the hardware list
- [ ] The normal choice is to load it only when no tested driver wants the device. A start-up choice, "without experimental drivers", for when one hangs the computer
- [ ] **It can't lock a computer.** Before it starts, the driver's name is written to the disk; when it is up, that is cleared. If the name is still there at the next start, that driver is skipped and the log says so
- [ ] **Never experimental with someone's files:** a new disk or card reader driver only reads, until it has passed the write tests
- [ ] Off for everyone from the Control Panel's hardware page, one by one

## The hardware report

So that a computer we have never seen can tell us what happened.

- [ ] One text file, `HWREPORT.TXT`, made at every start on the stick or in `C:/Logs`
- [ ] For every device: its numbers, its name, the driver, experimental or not, and how far it got: seen, taken, started, works. For a failure the step and the registers
- [ ] The last lines before a hang are kept, because each step is written before it is tried
- [ ] The computer's maker and model, processor, memory, firmware, CalicOS version
- [ ] **Nothing private:** no serial numbers, no network card addresses, no names, no Wi-Fi names, no files. On someone else's computer it is never sent by itself: they look at it and send it
- [ ] From Steve's own computers Claude Code fetches it over SSH, as it does now with the start-up log
- [ ] A small program in `tools/` that collects many reports and says which drivers worked where. A driver seen working twice, on real devices, stops being experimental

## Reports from other people

Steve, 30 December 2026: people try CalicOS on their own hardware, and the reports come back to him, through GitHub or something like it.

**The way that needs nothing new:** a form on GitHub, "Hardware report".

1. They start CalicOS from the stick, without installing. Their own disks stay untouched
2. CalicOS writes `HWREPORT.TXT` on the stick and says so, with the address of the form and a QR code of it for a phone
3. Back in their own system they open the form, drop the file in and tick what they saw working: screen, keyboard, mouse, sound, network
4. `tools/` collects the forms into one table, "seen on", in [HARDWARE.md](../HARDWARE.md)

- [ ] The form: `.github/ISSUE_TEMPLATE/`. It says that what is sent is public
- [ ] The QR code, drawn by CalicOS. It holds only the address, because a report is too long for one
- [ ] Someone without a GitHub account needs another way, such as an email address made for this. **Steve decides.** Not his own address
- [ ] Later, a Send button in CalicOS itself, once there is TLS (16). It shows the report first and asks. **No GitHub key inside CalicOS:** anyone could take it out and use it. So it needs a small receiver of our own in between, that only accepts reports
- [ ] Reports come from strangers: read them as text, never run or trust what is in them

**Before asking people:** the start from the stick must leave their computer as it was. Check that nothing is written to the internal disks or to the firmware's start list, on several virtual computers and on ours.

## Also

- [ ] Replace the old list of names (`Help/PCIDevices.DD`, 9,400 lines, with many mistakes) with one made from pci.ids, and give it to the hardware window

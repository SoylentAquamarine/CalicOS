# Hardware compatibility

What CalicOS has been run on, and which parts of each machine work. Real computers first, then virtual machines. **Keep this list up to date:** a new driver, or a new machine tried, gets a line here.

- **Works:** tested by doing what a person would do: SSH over the card, sound playing, a file read back from the disk.
- **Found:** the driver starts and talks to the device, but the full test hasn't been done.
- **No driver:** CalicOS sees the device but can't use it yet.

## Real computers

### HP EliteDesk 705 G4 (AMD Ryzen)

Starts by itself from its NVMe disk (UEFI, with CalicOS's own loader). SSH address 10.0.0.240.

| Part | Device | ID | Driver | Result |
|---|---|---|---|---|
| Disk | SK hynix BC501 NVMe | | kernel `DskNVMe.HC` | Works: C:, D: and E: on it |
| Network | Realtek RTL8111/8168 Gigabit | 10EC:8168 | `RTL8168.HC` | Works |
| Wi-Fi | Intel Wireless-AC 9260 | 8086:2526 | none | No driver |
| USB | 3 xHCI (USB 3) controllers | | kernel `DskUsb.HC` | Works: keyboard, mouse, USB sticks |
| Screen | AMD Radeon Vega (in the processor) | | firmware framebuffer (UEFI) | Works. No chip driver |

### Apple MacBook Pro 15", mid 2009 (NVIDIA MCP79)

Starts by itself from its internal disk (UEFI: `System/Library/CoreServices/boot.efi` is CalicOS's loader). SSH address 10.0.0.241.

| Part | Device | ID | Driver | Result |
|---|---|---|---|---|
| Disk | NVIDIA MCP79 AHCI (SATA) | 10DE:0AB9 | kernel `DskAhci.HC` | Works: C: |
| Network | NVIDIA nForce MCP79 Ethernet | 10DE:0AB0 | `NForce.HC` | Works |
| Wi-Fi | Broadcom BCM4322 | 14E4:432B | none | No driver |
| USB | MCP79 OHCI (USB 1.1) and EHCI (USB 2) | 10DE:0AA5-0AA9 | kernel `DskUsb.HC`, `DskUsbL.HC` | Works |
| Keyboard and trackpad | Apple internal, USB | 05AC:0236 | USB boot keyboard and mouse | Works. Pressing the pad clicks. Tapping doesn't yet |
| Card reader | Apple SD card reader, USB | 05AC:8403 | USB disk | Found. Not tested with a card in it |
| Camera, IR receiver, Bluetooth | Apple USB devices | 05AC:8507, 8242, 8213 | none | No driver |
| Sound | NVIDIA MCP79 HD Audio | 10DE:0AC0 | `HDA.HC` | Found. Playing not checked |
| FireWire | LSI FW643 | 11C1:5901 | none | No driver |
| Screen | GeForce 9400M and 9600M GT | 10DE:0863, 10DE:0647 | firmware framebuffer (UEFI GOP), 1440x900 | Works. No chip driver |

## Virtual machines

### VirtualBox 7.2

Every device VirtualBox offers has been tried. The full table, and how to add a driver, are in [VBOX-SWEEP.md](VBOX-SWEEP.md).

| Kind | Works |
|---|---|
| Screen | VBoxVGA, VMSVGA, VBoxSVGA (firmware framebuffer or VGA, UEFI and BIOS) |
| Network | PCnet-PCI II, PCnet-FAST III, Intel 82540EM, 82543GC, 82545EM, virtio-net |
| Sound | Intel HD Audio, AC97, Sound Blaster 16 |
| Disk | AHCI, NVMe, PIIX3/PIIX4/ICH6 IDE, virtio-scsi, LSI Logic, LSI Logic SAS, BusLogic |
| USB | OHCI, EHCI, xHCI: keyboard, mouse, tablet, multi-touch (as a tablet), disk |
| Not yet | Floppy (needs FAT12) |

### QEMU 11

Every device has been looked at. The full table is in [QEMU-SWEEP.md](QEMU-SWEEP.md).

| Kind | Works | No driver yet |
|---|---|---|
| Screen | VGA, bochs-display, cirrus, qxl, virtio-vga/gpu, vmware-svga, ramfb, ati-vga (firmware framebuffer) | |
| Network | e1000, 82544GC, 82545EM, e1000e, eepro100 (8255x), rtl8139, ne2k_pci, tulip, pcnet, vmxnet3, virtio-net, igb (82576) | |
| Sound | AC97, intel-hda, ich9-intel-hda, sb16, ES1370, virtio-sound | cs4231a, gus |
| Disk | AHCI, NVMe, LSI SAS1068, VMware pvscsi, MegaRAID, SD cards (SDHCI), virtio-blk, virtio-scsi | LSI 53C895A, AM53C974 |
| USB | UHCI, OHCI, EHCI, xHCI: keyboard, mouse, tablet, stick, also behind a USB 2 hub | USB 3 hubs, UAS |
| Input | PS/2, virtio keyboard and mouse (tablet found) | |

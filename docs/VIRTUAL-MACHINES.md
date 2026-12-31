# CalicOS in any virtual machine

Steve, 30 December 2026: anybody should be able to put this USB stick in any type of virtual machine and have it work. Not strange, hand-built machines: **the standard settings each program chooses by itself.** For the beta this may be how most people first try CalicOS, and it leaves their own computer alone.

**"Works" means:** it starts, shows the desktop, and keyboard, mouse, disk, network and sound do their job.

## Where we are

| Program | State | What is missing |
|---|---|---|
| QEMU, and what is built on it: Proxmox, virt-manager, GNOME Boxes, UTM | **Tested in QEMU,** almost every card it offers: [QEMU-SWEEP.md](QEMU-SWEEP.md) | Try the others once with their own standard settings |
| VirtualBox | **Tested:** [VBOX-SWEEP.md](VBOX-SWEEP.md) | Repeat with today's version |
| VMware Workstation, Fusion, ESXi | Most drivers are written, tried only in QEMU. **Never started in VMware itself** | Below |
| Hyper-V, generation 1 | Should work: old-style devices, and `Tulip.HC` has its network card. Never tried | A try. People must choose the *Legacy* network adapter |
| **Hyper-V, generation 2** | **Can't work yet.** It has none of the old devices: disk, network, keyboard and mouse all go over Microsoft's own VMBus | The largest job here, below |
| Parallels, on Intel Macs | Never tried | A try, then see |
| Xen, bhyve | Never tried | Low. Xen can imitate ordinary hardware, bhyve uses virtio, NVMe and AHCI, which we have |

**Macs with Apple's own chips** run virtual machines for ARM only, so they need the [ARM64 version](progress/ARM64.md). UTM can imitate a PC there, slowly.

## VMware

VMware gives each machine some of these. Its own device numbers start with 15AD.

| Device | Driver |
|---|---|
| Network: vmxnet3 (07B0) | `Vmxnet3.HC`, works in QEMU |
| Network: Intel e1000, e1000e, AMD PCnet | Have |
| Disk: pvscsi (07C0) | `Pvscsi.HC`, works in QEMU |
| Disk: LSI Logic, LSI SAS, BusLogic, IDE | Have |
| Disk: AHCI (07E0), NVMe (07F0) | Have: ours take any maker's. VMware's not tried |
| USB: UHCI, EHCI, xHCI (0774, 0770, 0778, 0779) | Have, VMware's not tried |
| Sound: HD Audio (1977) | `HDA.HC` takes any maker's. Plays in QEMU (intel-hda) since 30 December; not tried in VMware |
| **Sound: Ensoniq ES1371** (1274:1371) | **Missing.** `ES1370.HC` is for its older relative. FreeBSD's `es137x.c` covers both. Small job |
| **Screen: SVGA II** (0405, 0406) | Works through the firmware's screen. Its own driver would add new sizes without a restart, and faster updates |
| **Mouse without capturing it** (`vmmouse`) | In, 30 December 2026: `Kernel/SerialDev/Mouse.HC`. Tried in QEMU, which imitates it; VMware itself still to try |
| Old vmxnet (0720), VMCI, shared RDMA | Leave out |

- [ ] **ES1371 sound**
- [x] **Free mouse pointer** (`vmmouse`), 30 December 2026, tried in QEMU, not yet in VMware. QEMU imitates it with `-machine vmport=on`, so it can be tested
- [ ] **SVGA II screen.** VMware published how it works, and its register file is under GPL 2 **or MIT**: we use it under MIT. QEMU and VirtualBox have the same screen, so one driver serves three programs. **Chip drivers are on hold ([VIDEO.md](VIDEO.md)): this one is for virtual machines only, and Steve asked for it with "all of the VMware drivers"**
- [ ] A start in VMware itself, with its standard choices. It is free to use since November 2024

## Hyper-V, generation 2

Comes with the Pro versions of Windows. Everything goes over **VMBus**, a set of shared memory rings between Windows and the guest.

- [ ] VMBus itself: finding it, its rings, its interrupts
- [ ] Keyboard and mouse
- [ ] Disk (`storvsc`): it is SCSI inside, so `Scsi.HC` can sit on top
- [ ] Network (`netvsc`)
- [ ] Clock and a clean switch-off

*Source:* FreeBSD's `sys/dev/hyperv`, made partly by Microsoft, under a BSD licence. About 28,000 lines in all; we need a small part. The start itself goes through the firmware, so the loader and the cats should appear without any of this. It starts with Secure Boot **on**, which has to be switched off for us.

*Testing:* QEMU can't imitate these devices. It needs Windows Pro. Until then: experimental.

## Getting the stick into the machine

Not every program can start from a USB stick, Hyper-V not at all. So offer the same system in a form each one opens directly. `qemu-img` makes them from our image:

| For | File |
|---|---|
| VMware | `.vmdk` |
| VirtualBox | `.vdi` or `.vmdk` |
| Hyper-V | `.vhdx` |
| QEMU, Proxmox, UTM | `.qcow2` |
| Everything | `.iso`, with the [live disc](LIVE-ISO-DEPLOYMENT.md). **The best single answer:** every program starts from one |

- [ ] The build makes these files, and starts each one once in QEMU
- [ ] A page for people: one short list of clicks per program. For a real stick in VMware: set the machine to UEFI, connect the stick, choose *EFI USB Device*
- [ ] A new machine often has an empty disk. CalicOS must say so nicely, and never write to it unasked
- [ ] Look at the processor's "running in a virtual machine" sign once at the start, note the program's name in the hardware report, and never behave worse because of it

## Order

1. VMware and Hyper-V generation 1: try what we have. Costs little, and may just work
2. ES1371, the free mouse pointer, the ready-made files
3. The live disc
4. SVGA II screen
5. Hyper-V generation 2

**Finished when** someone who has never seen CalicOS makes a new machine in each program, changes nothing but what our page says, and gets a working desktop.

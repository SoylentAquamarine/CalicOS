# Live ISO and deployment strategy

## Target
Distribute CalicOS as a bootable hybrid ISO supporting live USB and optical media, with BIOS and UEFI boot on supported x86-64 hardware. The live environment is the operating system itself, not a separate installer. Preserve its usefulness for development, diagnostics, recovery and demonstrations.

## Deployment model
- Boot directly into the working live system.
- Offer a native Calico C transfer-to-disk utility from within that environment.
- Detect supported storage devices, show capacity and existing partitions, and require explicit destination selection and confirmation before destructive changes.
- Support a dedicated-disk installation first; defer dual-boot and complex partition resizing.
- Transfer the same tested OS files to the target filesystem, configure the appropriate bootloader and boot metadata, and verify copied files.
- Preserve optional modules as selectable components without requiring a separate installer distribution.
- Reboot and verify independent operation from the internal disk with the live media removed.

## Build and testing
Reuse the existing live USB build and boot paths. Produce a reproducible hybrid ISO with version metadata and checksum; verify USB and optical boot separately. Test BIOS/UEFI, NVMe and supported USB/storage hardware in VMs and on physical machines. Test interrupted transfers, insufficient capacity, incorrect destination selection and recovery. Never silently overwrite existing disks.

## Principles
One live image, one operating system, minimal deployment logic. Avoid maintaining a second installer OS or a separate package-based installation pipeline. Keep the live image independently useful and retain native Calico C deployment tooling. Study Puppy Linux's frugal deployment model as a reference, without requiring its filesystem layout or Linux dependencies.

Status: design target; implementation and hybrid ISO validation remain pending.

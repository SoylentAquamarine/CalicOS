# Scripts that ran on the MacBook Pro

Calico C scripts written during development and run on the MacBook Pro (`C:/Home`). Tools for
development and installing, not part of the system itself (that is `src/`). Copied byte for
byte from the Mac on 29 December 2026 so no work lives only on a machine.

| File | What it is |
|---|---|
| MacInstall.HC | Install CalicOS on a Mac's only SATA disk as one partition (erases the disk); explains the layout the firmware needs |
| Mbr.HC | Read the internal disk's MBR; clear its active flags |
| NvInstall.HC | The Mac's copy of the NVMe installer (differs from tools/hp/NvInstall.HC) |
| TC.HC, TCDemo.HC | Full colour (video step 4): the 32-bit layer and a demo |
| Fit.HC, Upd2.HC | Framebuffer update that enlarges the 640x480 drawing to fill the screen |
| CTest.HC | Desktop font table test |
| HdaLook.HC | Prints the state of the HD Audio card and what the codec answered. Only reads. Written 31 December, tried in QEMU, not yet on the Mac |
| HdaTry.HC | Tries another HDA.HC until the next restart. The same |
| FwUndo.HC | Put back the network files saved as .OLD (Mac version) |

The Mac's firmware starts `System/Library/CoreServices/boot.efi` (our loader) and needs
`mach_kernel` and `SystemVersion.plist` beside it; those two are in `src/`, and the build puts
the loader there.

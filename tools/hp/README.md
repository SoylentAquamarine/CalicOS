# Scripts that ran on the HP

Calico C scripts written during development and run on the HP (copied with `tools/calicos-put.sh`
to `C:/Home`). They are tools for development and installing, not part of the system itself
(that is `src/`). Copied byte for byte from the HP's `C:/Home` on 29 December 2026 so no work
lives only on a machine.

| File | What it is |
|---|---|
| Wdt.HC | The AMD chipset watchdog: arm it before testing new code, stop it after |
| EspTool.HC | Read and write blocks of the NVMe's EFI partition (CalicOS can't mount FAT16), for tools/hp/esp-update.sh |
| NvInstall.HC | Install CalicOS on the HP's NVMe: copies the USB stick block for block |
| HpUpd.HC | Bring the NVMe (L:) up to the stick's system (C:), keeping L:'s own settings |
| ApTrap.HC | Test for application-processor start-up traps |
| Beat.HC | Network heartbeat to linuxbox, for finding drops and freezes (temporary, 28 Dec) |
| NetBoot.HC | Older copy of the network start-up (now `src/System/StartUp`) |
| FwUndo.HC | Put back the network files saved as .OLD |
| AbT.HC, AhciTest.HC, DiagTest.HC, PciT1.HC, PciT2.HC, TailT.HC, UsbLTest.HC | One-off hardware and compile tests |

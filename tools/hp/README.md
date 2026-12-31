# Scripts that ran on the HP

Calico C scripts written during development and run on the HP (copied with `tools/calicos-put.sh`
to `C:/Home`). They are tools for development and installing, not part of the system itself
(that is `src/`). Originally copied from the HP's `C:/Home` on 29 December 2026 so no work
lives only on a machine.

| File | What it is |
|---|---|
| Wdt.HC | The AMD chipset watchdog: arm it before testing new code, stop it after |
| EspTool.HC | Read and write blocks of the NVMe's EFI partition (CalicOS can't mount FAT16) |
| NvInstall.HC | Install CalicOS on the HP's NVMe: copies the USB stick block for block |
| HpUpd.HC | Bring the NVMe (L:) up to the stick's system (C:), keeping L:'s own settings |
| ApTrap.HC | Test for application-processor start-up traps |
| Beat.HC | Network heartbeat to the configured test receiver, for finding drops and freezes (temporary, 28 Dec) |
| NetBoot.HC | Older copy of the network start-up (now `src/System/StartUp`) |
| FwUndo.HC | Put back the network files saved as .OLD |
| HighMem.HC | Which memory above 2 GB makes the HP restart (known problem 89)? Small steps, each address on the disk before it is touched. The order is below |
| AbT.HC, AhciTest.HC, DiagTest.HC, PciT1.HC, PciT2.HC, TailT.HC, UsbLTest.HC | One-off hardware and compile tests |

## HighMem.HC, step by step

Put it on the HP with `tools/calicos-put.sh tools/hp/HighMem.HC C:/Home/HighMem.HC`. Each step is an SSH command of its own. Before each one arm the watchdog in its own command (`ExeFile("C:/Home/Wdt.HC"); WdtArm(300);`), after each one stop it (`WdtStop;`). Go on only when the last line says "done, 0 wrong" or "ended with 0". After a restart don't go on: read the end of `C:/Home/HighMem.TXT` first.

1. `ExeFile("C:/Home/HighMem.HC"); HmNew; HmLook;` It only looks. Write down where the disk cache is.
2. `ExeFile("C:/Home/HighMem.HC"); HmTouch(16,1);` One MB, right below the disk cache. Then `HmTouch(16,16);`
3. `HmTouch(32,16);`, then 48, 64 and so on in steps of 16 up to 400. Each one touches the next 16 MB down. That covers the memory of the test that failed.
4. `HmRing3(4);`, then 16, 64, 128, 256 and 384. If step 3 passed and this restarts the HP, it isn't the memory itself but what ring 3 adds.
5. If all of it passed: the test "memory" of `tools/hw_test.py`, three times.

Afterwards delete `HighMem.TXT`, `HmR3.HC` and `HmR3.BIN.Z` in `C:/Home`.

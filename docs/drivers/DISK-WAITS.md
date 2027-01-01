# How the disk drivers wait

SATA and NVMe wait with `DskRest` (Kernel/BlkDev/DskNVMe.HC). It adds up its own steps, and the timer's ticks while
other tasks run. It doesn't ask the clock `tS`. At the end of the time the driver looks at the disk once more.

Why: on the MacBook a good disk was closed for writing at 1717.986 s after the start, because of one odd value of the
clock. The lower half of its 25 MHz counter starts again every 171.799 s, the tenth time at 1717.987 s.
`HPET()` now reads the counter in halves, and `SysTimerRead` no longer goes back. `tools/tests/clock_vm.py` tests all this.

## To do

- **IDE** (DskATA.HC) and **USB** (DskUsb.HC, DskUsbL.HC) still end their waits with `tS>end`. One clock value that is too
  high would end a wait too early. They rely on the repaired clock until they count in the same way.

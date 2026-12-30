# DiskCheck tests

Needs dosfstools, mtools and Python 3.

```sh
python3 -B -m unittest tools.tests.test_diskcheck
python3 -B tools/tests/test_diskcheck.py --make /tmp/diskcheck
```

The first command builds every fixture and checks that `fsck.fat -n` is silent on the clean
volumes and speaks up on each damaged one. The second writes `diskcheck.img`, one MBR partition
holding 71 volumes (FAT12, FAT16, FAT32: clean and one kind of damage each), and the guest
script `DiskCheckTest.HC`.

To run it in QEMU (2.5 GB sparse disk; use a disposable copy of a SATA-tagged build):

1. Copy `DiskCheckTest.HC` to `::/Temp/SelfBuild.HC` on the copy's C: partition (sector 63).
2. Note `sha256sum diskcheck.img`.
3. Start QEMU (q35) with the copy on `ide.0` and `diskcheck.img`, format raw, writable, on
   `ide.1`, with `-serial file:serial.txt`. Wait for `DT-DONE` and stop QEMU.
4. The hash must be unchanged.
5. `python3 -B tools/tests/test_diskcheck.py --report /tmp/diskcheck serial.txt` compares each
   volume's result, expected message and write count (`blkdev.write_cnt`).

The serial text also has checks of the system drive before and after writing files to it, the
task heap around 20 repeated runs (`DT-HEAP`), Esc, a RAM drive and a missing drive.

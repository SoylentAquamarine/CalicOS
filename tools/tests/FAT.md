# FAT guest checks

Run from the repository root with dosfstools, mtools and Python 3 installed.

```sh
python3 -B -m unittest tools.tests.test_fat_images
tools/tests/make_fat_images.sh /tmp/calico-fat
```

Use a new output directory. On a Q35 machine with a SATA-marked CalicOS boot disk on ide.0 (as in tools/qemu/sweep.sh), append these arguments to QEMU.

```sh
-drive file=/tmp/calico-fat/fat-mbr.img,format=raw,if=none,id=fattest,cache=writethrough -device ide-hd,drive=fattest,bus=ide.1
```

Expect four additional letters for IDs 01, 04, 06 and 0E, in order. Check the AHCI log. With C and D on the boot disk, the expected first test letter is E. Confirm offsets 2048, 6144, 38912 and 104448 and sizes 2880, 32768, 65536 and 65536 sectors. Repeat on each test letter, replacing E below.

```c
Drv('E');
Dir;
Type("hello.txt");
Type("Long Name Across Sectors.txt");
Copy("subdir/chain.bin","CHECK.BIN");
Del("subdir/chain.bin",FALSE);
DirMk("work");
Cd("work");
FileWrite("New notes.txt","hello",5);
FileWrite("New notes.txt","again",5);
Move("New notes.txt","old.txt");
Type("old.txt");
Del("old.txt",FALSE);
Cd("..");
Del("Long Name Across Sectors.txt",FALSE);
Dir;
```

Expect two greetings and then `again`. Reboot to verify persistence. Shut down QEMU before checking the disk on the host.

```sh
cd /tmp/calico-fat
for pair in 2048:2880 6144:32768 38912:65536 104448:65536; do
    dd if=fat-mbr.img of=part.img bs=512 skip="${pair%:*}" count="${pair#*:}" status=none
    fsck.fat -n part.img || exit 1
    mtype -i part.img ::CHECK.BIN | cmp - chain.bin || exit 1
done
```

For format tests, substitute fat12.img or fat16.img for fat-mbr.img on ide.1 in separate runs. Verify the scratch letter with Dir and check the size. **The following commands erase the selected volume.** Use only the matching command and accept the prompt.

```c
Fmt('E',TRUE,TRUE,FSt_FAT12);
Fmt('E',TRUE,TRUE,FSt_FAT16);
```

Run `DirMk("work"); FileWrite("work/test.txt","hello",5);`, reboot and read it back with `Type("E:/work/test.txt");`. After shutdown run `fsck.fat -vn fat12.img` and `fsck.fat -vn fat16.img`. Also smoke-test FAT32 on a disposable boot overlay and RedSea on a RAM drive.

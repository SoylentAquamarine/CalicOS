# Run CalicOS on the ThinkStation

[Build the disk](BUILD.md) first. The build boots the finished system and saves screenshots in its work directory.

For an additional USB boot test, run `bash tools/uefi/qemu-uefi-test.sh build/calicos-REV.raw` with the actual image name. This uses socat and QEMU with no network card. Look under `~/images/uefi-*` for screenshots and logs.

Use the [hardware sweep](QEMU-SWEEP.md) to test individual devices on a disposable overlay.

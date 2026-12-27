# Kernel changes

Everything here goes into the kernel that boots. Nothing else in the repository changes the kernel.

| File | What |
|---|---|
| `kernel_overlay.py` | Makes the changed kernel files from the upstream 5.03 source: `python3 kernel_overlay.py upstream ovl`. Each edit asserts that the text it replaces appears exactly once, so a different upstream stops the build instead of producing a half-patched kernel. |
| `DskNVMe.HC` | NVMe in the kernel: finds the controller, polled queues, block device type 6 (`BDT_NVME`), mounts its FAT32 partitions. `BootOnNVMe` makes a kernel loaded from the NVMe mount it as C. |
| `DskUsb.HC` | USB mass storage in the kernel (the boot stick). |

`tools/build-image.sh` copies these to linuxbox and runs the overlay. The NVMe and USB transports are called through a function pointer kept in the block device's `RAM_dsk` field, which only RAM disks use otherwise; that keeps the change to the kernel's dispatch small.

Known workaround: `kernel_overlay.py` turns multicore off in every kernel because of an unexplained fault on the HP. See the comment there.

Test material from the NVMe bring-up (standalone tests, screenshots) stays in `tools/nvme-test/`.

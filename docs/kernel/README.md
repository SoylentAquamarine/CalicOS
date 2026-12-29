# Kernel

Edit [the kernel](../../src/System/Kernel) directly. Storage drivers live in [BlkDev](../../src/System/Kernel/BlkDev). The [window manager](../../src/System/Adam/WinMgr.HC) and [display code](../../src/System/Adam/Gr/GrDisp.HC) belong to Adam.

Rebuild with `tools/build.sh`. See [NVMe boot](../boot/NVME_BOOT.md) and the [archived bring-up tests](../../legacy/tools/nvme-test/README.md).

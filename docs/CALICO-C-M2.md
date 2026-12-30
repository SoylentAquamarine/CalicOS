# Testing typed EFI calls

Run `python3 -m unittest tools.tests.test_efiapi` from the repository root.
This checks the host decoder with synthetic bytes. It does not run the compiler.

Follow [M1 build and run](CALICO-C-M1.md#build-and-run) through the first
QEMU invocation. Use a newly built image on the q35 SATA disk, with a
disposable OVMF variable store. Keep the shell variables for extraction.
Enter each command separately in CalicOS, using fresh output files.

```c
EfiCompile("::/System/Boot/UEFI/HelloAsm.HC","::/Temp/Asm.EFI");
EfiCompile("::/System/Boot/UEFI/Hello.HC","::/Temp/Hello.EFI");
EfiCompile("::/System/Boot/UEFI/Probe.HC","::/Temp/Probe.EFI","EFI_PROBE");
EfiCompile("::/System/Boot/UEFI/BadAbi.HC","::/Temp/BadAbi.EFI");
EfiCompile("::/System/Boot/UEFI/Reject.HC","::/Temp/Reject.EFI");
```

Expect zero for the first three. BadAbi must diagnose the native function
assigned to an efiapi pointer. Reject must diagnose undefined Print. Neither
should write a file. Close the VM after writes finish.

```sh
export MTOOLS_SKIP_CHECK=1
for name in Asm Hello Probe; do
  mcopy -i "$work/guest.raw@@$((63*512))" "::/Temp/$name.EFI" "$work/$name.EFI"
done
python3 tools/check_pe.py --hello "$work/Asm.EFI"
python3 tools/check_pe.py --hello "$work/Hello.EFI"
python3 tools/check_pe.py "$work/Probe.EFI"
```

The typed Hello checker expects a pointer to EFI_RW followed by adapters
for five and two arguments, then the two-argument entry wrapper. The entry
RVA moves past the adapters. All three checks simulate rebasing twice.

Boot each image from a separate scratch FAT directory. Close each VM after
return to the boot manager.

```sh
for name in Asm Hello Probe; do
  mkdir -p "$work/$name/EFI/BOOT"
  cp "$work/$name.EFI" "$work/$name/EFI/BOOT/BOOTX64.EFI"
  cp "$fw/OVMF_VARS.4m.fd" "$work/$name.fd"
  TMPDIR="$work" qemu-system-x86_64 -machine q35 -m 256 -nic none \
    -drive if=pflash,format=raw,readonly=on,file="$fw/OVMF_CODE.4m.fd" \
    -drive if=pflash,format=raw,file="$work/$name.fd" \
    -drive format=raw,file=fat:rw:"$work/$name" -serial file:"$work/$name.log"
  grep -a 'Hello CalicOS' "$work/$name.log"
done
```

Typed Hello prints only after GetMemoryMap returns EFI_BUFFER_TOO_SMALL
with a nonzero required size. Probe first calls seven generated entries
from assembly. Each body calls back into assembly, which checks arguments
and alignment, overwrites all four home slots, clears volatile registers
and returns a status with bit 63 set. The probe checks RSP, RBX, XMM15,
native R10/R11 locals, side effects, nested calls and narrow results.
It calls typed Hello only after all checks pass. Entry wrappers require
the firmware's normal x64 floating-point context for FXSAVE64/FXRSTOR64.

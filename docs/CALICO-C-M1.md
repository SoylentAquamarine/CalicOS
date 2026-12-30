# EfiCompile and the M1 firmware test

EfiCompile(project,output,entry) takes one trusted Calico C translation
unit. The optional entry defaults to EFI_MAIN. On success it prints exported
label RVAs, writes the named file and returns zero. Use a fresh output name
for failure tests because an earlier file can remain.

[HelloAsm.HC](../src/System/Boot/UEFI/HelloAsm.HC) demonstrates the layout.
Use top-level x64 asm blocks and compile-time directives. Export the entry
and the three boundary labels with double colons. Start code at offset zero,
align EFI_RO and EFI_RW to 4096 with zero fill and reserve zeros from
EFI_BSS through the end. The writer omits those zeros from the file except
for sector padding. Use a label with an optional integer addend for a
reference. Put absolute pointers in DU64 slots within one page. At least
one pointer and a nonempty BSS are required. Use RIP-relative loads for
data. [Support.HC](../src/System/Boot/UEFI/Support.HC) documents register
arguments for local move, fill and unsigned formatting routines.

The assembler records references at emission. Page boundaries are already
fixed when it resolves forward references, so the same RVA bias applies to
the instruction and its target. The writer consumes CAOT before native
serialization. In the M1 fixture the native optimizer only evaluates assembly expressions.
There are no runtime C functions, jump tables or compiler-generated calls
in this fixture. As with other assembly, review raw bytes, numeric constants
and register-indirect calls yourself. This is not a sandbox.

## Build and run

From a clean checkout on the ThinkStation, use the normal offline two-stage
build. Check both SELFBUILD-DONE results, compiler and kernel comparisons
and the desktop test. Boot a writable scratch copy of the finished image
with the new compiler. Keep this shell open for extraction.

```sh
tools/build.sh
work=$(mktemp -d)
fw=${FW:-/usr/share/edk2/x64}
cp "build/calicos-$(git rev-parse --short HEAD).raw" "$work/guest.raw"
cp "$fw/OVMF_VARS.4m.fd" "$work/guest.fd"
qemu-system-x86_64 -machine q35 -accel kvm -smp 2 -m 2048 -nic none \
  -drive if=pflash,format=raw,readonly=on,file="$fw/OVMF_CODE.4m.fd" \
  -drive if=pflash,format=raw,file="$work/guest.fd" \
  -drive if=none,id=d0,format=raw,cache=writethrough,file="$work/guest.raw" \
  -device ide-hd,drive=d0,bus=ide.0
```

In the standard C drive session type each line separately.

```c
EfiCompile("::/System/Boot/UEFI/HelloAsm.HC","::/Temp/Hello.EFI");
EfiCompile("::/System/Boot/UEFI/Reject.HC","::/Temp/Reject.EFI");
```

Expect EFI_MAIN at 1000 hex and C:/Temp/Hello.EFI. The second call
must diagnose undefined Print and leave no Reject.EFI. After writes finish,
close the guest and extract from the build script's C partition at sector 63.
Only the scratch ESP directory goes into the second VM.

```sh
export MTOOLS_SKIP_CHECK=1
mcopy -i "$work/guest.raw@@$((63*512))" ::/Temp/Hello.EFI "$work/Hello.EFI"
python3 tools/check_pe.py --hello "$work/Hello.EFI"
mkdir -p "$work/esp/EFI/BOOT"
cp "$work/Hello.EFI" "$work/esp/EFI/BOOT/BOOTX64.EFI"
cp "$fw/OVMF_VARS.4m.fd" "$work/hello.fd"
TMPDIR="$work" qemu-system-x86_64 -machine q35 -m 256 -nic none \
  -drive if=pflash,format=raw,readonly=on,file="$fw/OVMF_CODE.4m.fd" \
  -drive if=pflash,format=raw,file="$work/hello.fd" \
  -drive format=raw,file=fat:rw:"$work/esp" -serial file:"$work/hello.log"
grep -aE 'Hello CalicOS|BootManagerMenuApp' "$work/hello.log"
```

The checker expects one DIR64, 1024 BSS bytes, and successful loads at
0x200000 and 0x140000000. OVMF should print Hello CalicOS and return
to the boot manager. Close the second VM to inspect the serial log.

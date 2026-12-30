# Testing firmware strings and EFI.HH

`L"..."`, [EFI.HH](../src/System/Boot/UEFI/EFI.HH) and the GUIDs of
[M3](CALICO-C-UEFI.md#m3-firmware-data-and-source). How to use them is in the
[help page](../src/System/Help/EfiApi.DD).

## Host checks

```sh
python3 -m unittest tools.tests.test_efi_layout tools.tests.test_efi_wide tools.tests.test_efiapi
```

test_efi_layout works out every size, offset and GUID from `tools/uefi/efi.h` and
`loader.c`, and compares them with the checked-in `efi_layout.json`, with EFI.HH and
with the #asserts in LayoutCheck.HC. After a deliberate change of the C files run
`python3 tools/tests/test_efi_layout.py --write` and correct EFI.HH by hand.

## Everything in QEMU, about a minute

```sh
tools/build.sh
python3 tools/tests/efi_vm.py build/calicos-$(git rev-parse --short HEAD).raw
```

It works on a copy in `build/vm/efi`. One VM compiles all M1, M2 and M3 examples and
14 small sources that must be refused with the right message. The host checks the EFI
files, then OVMF runs each good one, which must print its text and return.

## By hand

In CalicOS started from the new image:

```c
EfiCompile("::/System/Boot/UEFI/HelloWide.HC","::/Temp/HelloW.EFI","efi_main");
EfiCompile("::/System/Boot/UEFI/WideTest.HC","::/Temp/Wide.EFI");
EfiCompile("::/System/Boot/UEFI/BadWide.HC","::/Temp/BadWide.EFI");
EfiCompile("::/System/Boot/UEFI/BadArray.HC","::/Temp/BadArr.EFI");
```

The first two return zero. BadWide says "Invalid Unicode scalar", BadArray "UTF-16
array needs room for terminator", and neither writes a file. Extract the files as in
[M2](CALICO-C-M2.md), then:

```sh
python3 tools/check_pe.py --wide 'Hello from HelloWide.HC\r\n' "$work/HelloW.EFI"
python3 tools/check_pe.py --wide 'M3 OK\r\n' --wide BootCurrent "$work/Wide.EFI"
```

`--wide` requires the string in .rdata at an even address, with a RIP-relative LEA to
it. Run each as `EFI/BOOT/BOOTX64.EFI` with the OVMF command from M2. HelloWide
(Loader.HC until M4) prints "Hello from HelloWide.HC". WideTest prints "M3 OK", or "M3 FAIL" and the letter of the
failed check in [WideTest.HC](../src/System/Boot/UEFI/WideTest.HC): strings and
arrays, GUID bytes, opening `\EFI\BOOT\BOOTX64.EFI` through LoadedImage and SimpleFS,
the memory map by its stride, and GetVariable. It expects the 256 MB VM.

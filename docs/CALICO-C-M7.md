# The build with our own loader, and its test

With [M7](CALICO-C-UEFI.md#m7-break-the-offline-bootstrap-cycle) `tools/build.sh` compiles the UEFI loader
from [Loader.HC](../src/System/Boot/UEFI/Loader.HC) with CalicOS's own compiler, inside the build's QEMU
stages. A normal build uses no C compiler and no lld. [BUILD.md](BUILD.md#which-stage-compiles-what-with-what)
says which stage compiles what with what.

| File | What it does |
|---|---|
| `bootstrap/BOOTX64.EFI` | Seed: starts stage 1. Compiled by CalicOS. [How to make it again](../bootstrap/README.md) |
| `tools/SelfBuild.HC` | In each stage, after compiler and kernels: compile the loader to `C:/Temp/BOOTX64.EFI`, report size and CRC |
| `tools/loader_file.py` | On the host: checks the seed, takes the new loader, reads the finished image back, renews `bootstrap/` |
| `tools/uefi/build.sh` | The old C loader, for `LOADER=c` and the comparison tests |

## When a new loader counts

1. The host deletes any `C:/Temp/BOOTX64.EFI` before the stage starts. SelfBuild.HC does it again.
2. EfiCompile reports success and the file is there. Otherwise there is no `SELFBUILD-DONE 1`.
3. Size and CRC on the disk are those CalicOS reported in this very stage.
4. `tools/check_pe.py` accepts headers, sections, relocations and length, and it is our loader. A loader made
   by clang is refused here.

Then it goes on the EFI partition and starts the next stage. At the end it goes on C: too. The build lists every
`.EFI` file in the finished image and compares each with the loader of the last stage. It also compares
`mach_kernel` and `SystemVersion.plist`, which a Mac looks for, with `src/`. `boot.efi` is made by the
installer, from C:'s copy.

**The same file each time.** The loader has no date, revision or address of the build in it. Stage 1, stage 2, a
second build from the first one's files, and a compile in the finished image all gave the same 103,936 bytes.

## Test

```sh
python3 tools/tests/efi_m7.py build/calicos-REV.raw             # about 4 minutes, one VM of 2 GB at a time
python3 -B -m unittest tools.tests.test_loader_file             # damaged files, one second, no VM
```

`efi_m7.py` stops the computer at the kernel's first instruction. It then compares all the loader's code in
memory with the file in the image, so it can't be another loader. TOSLOAD.TXT doesn't tell: both loaders write
the same text.

30 Dec 2026, images 27af601 and 4772788, full builds with stand-ins for clang, lld and gcc in PATH that fail and leave a
note when called (none was called):

| Test | Result |
|---|---|
| smoke.py, with BIOS starts | 19 of 19 |
| efi_vm.py, ccfix_vm.py | all passed |
| efi_m4.py, efi_m5.py, efi_m6.py against the C loader | 49, 134 and 141 passed |
| efi_m7.py: SATA, NVMe, USB, both installers | 11 of 11 |
| Another full build, from bootstrap files made of 27af601 | good, the same loader and compiler. smoke.py 19 of 19 |
| `STAGE2=0` with `REV=` and `OUT=`, from a copy without git | good, the same loader, starts from USB |
| `LOADER=c` | good, starts from SATA and USB with the C loader |

To see that the memory comparison means something, it was given the C loader's file, our file with one byte
changed, and a disk that started with the C loader. It noticed each.

**Deliberate damage, in real builds:** a syntax error in Loader.HC with an old, good loader already in C:/Temp
(stops in stage 1 with file and line), a loader cut off after CalicOS reported it (stops, wrong size), one
changed byte in `bootstrap/` (stops at once). None left an image.

## Found on the way

The installer didn't compile: a variable in `src/System/Install/Install.HC` was called `ans`, which is a
macro of the system. It is renamed. Now both kinds of installation work in QEMU.

## Not tested

- The HP and the MacBook, or any other real computer. That is [M8](CALICO-C-UEFI.md#m8-hardware-parity-and-retirement).
- Apple's firmware starting `boot.efi`. Only that the file is there and is the right one.
- A build with `KEYS=1`.
- A build on a computer without clang and lld. Programs with their names that only fail stood in for them.

# What the kernel is told, and its test

[M5](CALICO-C-UEFI.md#m5-prepare-the-handoff-without-switching-modes) reads the kernel and
prepares everything it needs to know, in Calico C. Then the loader returns to the firmware:
it doesn't start CalicOS yet. Images still start with `tools/uefi/loader.c`.

| File in `src/System/Boot/UEFI` | Contents |
|---|---|
| LdrKernel.HH | Addresses, and the places in Kernel.BIN.C the loader reads or writes |
| LdrKernel.HC | Reading the kernel, to 0x7C00 or a buffer above 16 MB, and checking it |
| LdrMap.HC | The memory map as E820 and E801 tables, and `LdrHandoff`, the rest |

`LdrMapBuild` and `LdrHandoff` call no firmware, so M6 can use them after ExitBootServices.
They take the kernel's address, so they also work on a copy.

`tools/check_kernel.py` compares the offsets in LdrKernel.HH and loader.c with KernelA.HH
and KStart32.HC, then checks a built kernel. `tools/build.sh` runs it on each build.

## Different from the C loader

- It also refuses a kernel that is too short, shorter than its own header says, or has its MEM_
  variables or patch table past the end. The C loader doesn't look.
- A memory map with entries shorter than 40 bytes is refused.
- Two extra lines in the log, only when memory is left out: more than 256 ranges in the map,
  or more than 45 separate usable pieces.

## Left for M6

- `LdrM5End` in Loader.HC is temporary. It makes the handoff in a copy of the kernel, says
  where that is and gives the memory back. M6 replaces it, and must call `LdrSplashEnd` just
  before the last map.
- Page tables, and the log lines "CR3 ... GDT ... IDT", "Own page tables at" and "Map buffer".
- Checks that the loader's image and stack aren't in memory that is cleared or written over.
  M5 checks only its two buffers.
- The final GetMemoryMap and ExitBootServices with retries. After them: CR3, moving a staged
  kernel (`l->staged`, `l->kernel_at`) to 0x7C00, `LdrHandoff` with the final map, clearing
  1 MB to `l->low_top`.
- The white and green markers, USB and network DMA off, the watchdog. The log says "watchdog
  armed" after TRYNEW, but nothing is armed.
- The switch to 32 bits and the jump to `l->entry`.

## Test

```sh
python3 tools/tests/efi_m5.py build/calicos-$(git rev-parse --short HEAD).raw
```

About a minute and a half. `--again` skips the compile. `--host` runs only the C side, in a
second, without a VM.

**Without firmware.** The test cuts the C loader's functions, and the lines of its `efi_main`
that fill in the kernel, out of `tools/uefi/loader.c` and compiles them for the PC. If that
text changes shape the test stops. [HandTest.HC](../tools/tests/uefi/HandTest.HC) has the
loader's own LdrKernel.HC and LdrMap.HC and runs under OVMF. Both get the same file with 126
cases and must agree on every byte of the kernel afterwards, the log, each AllocatePages and
Read with its arguments, and the error text and number. The cases:

- maps like Apple's, 40 to 120 ranges, half of them shuffled; entries of 40 to 256 bytes;
  holes; more than 256 ranges; more than 45 usable pieces; every memory type; limits at 1 MB,
  16 MB and 4 GB; 40 maps of random nonsense
- the map in a TOSLOAD.TXT the C loader wrote in QEMU, which must give the same text again
- low memory taken, so that the kernel is staged; a staging buffer too low, too high or refused
- damaged kernels, and jumps at the first and last places that count

Results are also checked against rules in the test itself: usable memory is exactly the
firmware's, sorted, with a zero entry at the end, and nothing else in the kernel changed.

**Both real loaders** then start under OVMF, six times each, once with low memory taken. The C
loader's kernel stops at its first instruction. It must be equal to the Calico C loader's copy
except for the memory tables, because the two maps differ a little. The map the Calico C
loader used is read from its memory and given to the C functions, which must give its
copy exactly.

30 Dec 2026, image 73efae1 (full two-stage build): all 134 checks passed in 75 s. While
writing the test, 14 deliberate mistakes in LdrMap.HC and LdrKernel.HC, one at a time, were
each caught by at least one of the cases without firmware.

## Not tested

- Real firmware. There is no memory map from the MacBook in the repository, so the Apple maps
  are made up. A TOSLOAD.TXT from it would be a good addition.
- Firmware that refuses the map buffer or puts it below 16 MB, and maps that change between
  two calls.

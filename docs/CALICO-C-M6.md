# Leaving the firmware and starting the kernel, and its test

With [M6](CALICO-C-UEFI.md#m6-exit-and-enter-core0_32bit_init) the Calico C loader starts CalicOS
by itself. Images still start with `tools/uefi/loader.c`. Putting the new loader in them is M7.

| File in `src/System/Boot/UEFI` | Contents |
|---|---|
| LdrExit.HC | Checks, page tables, ExitBootServices, marks, USB and network DMA off, watchdog, start |
| LdrMachine.HC | Assembler: ports, device registers, CR3, and the switch from 64 to 32 bits |

From the log to the kernel, in this order:

1. Save TOSLOAD.TXT, end the start-up picture's timer (`LdrSplashEnd`).
2. Get the memory map and call ExitBootServices, up to four times. The firmware refuses if the map
   changed in between. After the first try no other firmware call is made.
3. Interrupts off, our own page tables, white mark.
4. Move the kernel to 0x7C00 if it had to be read elsewhere.
5. Turn off bus mastering for UHCI, OHCI, EHCI and NVIDIA Ethernet. After TRYNEW arm the AMD
   watchdog for 300 s.
6. Tell the kernel what it needs to know, from the last map. Clear 1 MB to `low_top`. Green mark.
7. Copy the switch to 0x1000 and jump there.

`LdrStart` reaches the hardware only through `l->calls`, so a test can put its own routines there.

## Different from the C loader

- It also stops, with a message, if the page tables are below 0x97000 when the kernel is going to be
  moved there, if the stack is in the first 64 KB, or if the screen or anything else it uses is above
  512 GB. The C loader doesn't look and would crash.
- "loader below 0x97000" now says which part: image, stack, map buffer or page tables.
- If ExitBootServices fails four times it draws a red square at the top right and halts. The C loader
  prints a message, but by then the firmware may be partly shut down.

## Changed in the assembler

EFI projects may use `USE32` and move segment registers (`MOV DS,AX`). Memory through FS or GS,
`USE16` and 32-bit addresses of labels are still refused.

## Test

```sh
python3 tools/tests/efi_m6.py build/calicos-$(git rev-parse --short HEAD).raw
```

About three and a half minutes. `--again` skips the compile, `--only entry,try-new` runs some parts.
It works on copies in `build/vm/efi-m6`.

| Part | What must hold |
|---|---|
| asm | The assembler's bytes, disassembled, are the instructions meant. The switch has the same ones as tramp.S, 64-bit and 32-bit half, and no relocation inside |
| made-up | 122 cases without real hardware, see below |
| entry..., stale-1, stale-3 | Both loaders run until the kernel's first instruction. Registers and memory from 0 to `low_top` are equal, also after a run with old data in all of the memory that must be cleared |
| stale-4 | Four refusals: red mark, halted, no further firmware call |
| steps | Single steps from 0x1000 through both far returns, both loaders |
| watchdog | The real routines after TRYNEW, on an AMD device made up by QEMU's debugger port |
| devices | USB controllers on two buses: every PCI access of both loaders recorded and equal |
| desktop, desktop-staged | A copy of the image reaches the desktop, also with low memory taken |
| try-new | The new kernel reaches the desktop once. After a reset the old one does |

**The made-up cases** run the C loader's own text, cut out of `tools/uefi/loader.c` and not changed,
as a Linux program. Its port instructions and accesses to the watchdog fault there, and the test
stands in for the devices. [ExitTest.HC](../tools/tests/uefi/ExitTest.HC) runs the Calico C functions
on the same cases under OVMF. Order, address and value of each access must be equal, and so must the
checks, page tables, firmware calls and marks. Each result is also compared with rules written in the
test itself. Among the devices are NVIDIA USB and Ethernet, Realtek, xHCI, and the watchdog in 15
states.

**Equal at the kernel's first instruction** are all registers QEMU shows except EBX, EBP and EDI.
Those hold what each compiler left there, and the kernel's start doesn't read them. In memory only
these may differ: the kernel's memory tables, because the two loaders' maps differ a little
([M5](CALICO-C-M5.md) checks them), and the switch at 0x1000, which has a few instructions in
another encoding.

**Which loader ran?** The image has it twice, on C: and on the EFI partition, and OVMF takes C:'s. The
test replaces both. When the kernel starts it compares the loader's code in memory with the file, and
the kernel's with the one expected.

30 Dec 2026, image 0c49b4a (full two-stage build): all 141 checks passed in 203 s. While writing the
test, 25 deliberate mistakes in LdrExit.HC and LdrMachine.HC were tried one at a time. Two were not
noticed at first (one byte not cleared, a watchdog that stays "fired"). Cases for them were added, and
now each of the 25 is caught.

## Not tested

- Real hardware. DMA off and the watchdog have only seen made-up and QEMU's devices. No test shows
  that the AMD watchdog resets the HP after this loader armed it, or that the MacBook's
  controllers stop.
- Apple's firmware, and firmware with its page tables in the memory that is cleared.
- Memory or a screen above 4 GB in a real start. The page tables for it are checked by reading them.
- Firmware that runs with 5-level page tables. Neither loader supports it.

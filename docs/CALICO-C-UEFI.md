# Building the x64 EFI loader in Calico C

Design, 29 Dec 2026. Each milestone ends with a test. M1 to M7 are done: images start with
[Loader.HC](../src/System/Boot/UEFI/Loader.HC), and a build needs no C compiler. The old
[C loader](../tools/uefi/loader.c), its [definitions](../tools/uefi/efi.h) and
[trampoline](../tools/uefi/tramp.S) stay for the comparison tests and `LOADER=c` until M8.
Follow [Growing Calico C](CALICO-C.md) for compatibility, tests, examples and
help. Record each compiler change in the [changelog](CALICO-C-CHANGELOG.md).

The compiler runs in CalicOS. Only the resulting EFI application runs under
firmware. Keep the interactive compiler, native modules, BIOS boot and
`Kernel.BIN.C` unchanged. In `src/System/Compiler/CMain.HC` the native AOT
writer emits a 32-byte `CBinFile`, code/data and a patch table. See
`KernelA.HH` for `BIN_SIGNATURE_VAL` (`'TOSB'`) and `KLoad.HC` for loading.
Firmware cannot resolve those patches. The EFI file loads the native kernel
as data and enters its existing 32-bit startup code.

## M1. A freestanding Hello

Add an explicit AOT driver such as `ExeEfi(project,output,entry)` beside the
native writer. Start with one translation unit, an assembled entry stub,
a U16 array and a relocated pointer to it. The stub receives the system
table in RDX, subtracts 40 from entry RSP, loads ConOut from table +64 into
RCX, puts the message address in RDX, calls [RCX+8], restores RSP and
returns status. This tests the writer independently of new syntax.

- Capture section, offset, width, target and addend at emission in the AOT
  buffer and assembler fixup paths (`AsmResolve.HC`, `OptPass789A.HC`).
  Resolve local symbols after layout, before native patch serialization.
  Keep a map of source labels to RVAs for debugging.
- Write MZ with e_lfanew pointing to PE signature, AMD64 COFF (0x8664,
  executable, large-address aware, relocations retained), PE32+ optional
  header (0x20b), subsystem 10, entry RVA and a 64 KiB aligned preferred
  image base. Use 512-byte file and 4096-byte section alignment. Round
  SizeOfHeaders and SizeOfImage respectively. Zero timestamp and padding.
- Emit RX .text, R .rdata, RW .data with a zero-filled virtual tail for
  globals, and readable discardable .reloc. Record raw offsets/sizes and
  virtual addresses/sizes separately. Zero unused directories including
  imports. Set the base relocation directory RVA and exact byte length.
- Patch rel32 as target plus addend minus next instruction RVA, checking
  range. For absolute pointers store preferred VA plus addend and group
  DIR64 sites by 4 KiB page. Each block has page RVA, block size and
  16-bit type/offset entries padded with ABSOLUTE zeros to four bytes.
  Reject absolute 32-bit image references. Audit immediate address loads,
  jump tables and static pointers, including references folded by optimizers.
- Limit resolution to the project and built-in operations. Reject kernel
  addresses even when the running compiler knows them, unresolved imports,
  task/FS/GS dependencies, exception helpers and implicit top-level runtime
  statements. Allow compile-time directives. Supply local overlap-safe move,
  fill, struct copy and decimal/hex formatting. Check emitted helper calls,
  stack usage and unsigned high-bit arithmetic. No CRT, probes or red zone.

**Pass** an independent host Python header/section check, simulate rebasing
at two addresses (one above 4 GiB), check pointer and BSS contents, and reject
a fixture calling a kernel routine. Boot a scratch ESP under x64 OVMF, capture
Hello and verify return to firmware. Run native compiler and kernel builds too.

## M2. Typed Microsoft x64 calls

Native fixed arguments occupy eight-byte stack slots, first at RBP+16
after the frame setup. `PrsStmt.HC` selects Ff_RET1 for eligible non-variadic
functions. `OptPass789A.HC` emits pushes, direct and indirect calls, integer
results in RAX and normally RET with arg_cnt times eight bytes of cleanup
for those functions. Check argpop/noargpop and variadic exceptions. Changing
RET alone would still leave the arguments in the wrong places.

Add an opt-in `efiapi` function type flag in declarators (`PrsVar.HC`,
`PrsStmt.HC`), retain it on fields, pointers and calls through `PrsExp.HC`
and optimization. Diagnose mismatched assignments. Initially support only
fixed integer/pointer signatures and void or scalar returns. Generate adapter
stubs so internal functions keep native frames.

- Outbound adapters save the target and evaluated arguments once, protect
  native live registers, align RSP to 16 before CALL and reserve 32 bytes
  of home space plus stack arguments and padding. Load RCX, RDX, R8, R9
  in order, with argument five at pre-call RSP+32. Respect declared widths.
  Treat RAX, RCX, RDX, R8–R11 and XMM0–5 as volatile. Restore the caller's
  stack and pass through RAX including EFI_STATUS bit 63.
- Inbound entry saves RBX, RBP, RDI, RSI, R12–R15 and XMM6–15 across the
  native body, marshals image and table from RCX/RDX to native slots and
  restores the original stack for plain RET. For longer signatures read
  argument five at entry RSP+40. Preserve required control state and clear DF.

**Pass** assembly probes in both directions with zero through six arguments,
nested indirect calls, overwritten home space, register sentinels, stack
alignment and error status. Replace the Hello stub and call GetMemoryMap
with five arguments, checking the returned buffer size.

## M3. Firmware data and source

In EFI mode teach `Lex.HC` and the expression and initializer paths to
recognize adjacent L and quote. Decode ASCII and explicit Unicode escapes,
emit little-endian UTF-16 code units with a final zero, two-byte alignment
and surrogate pairs for supplementary characters. Reject invalid scalars.
Keep firmware names within the supported UCS-2 subset. Preserve ordinary
byte strings. Test embedded zeros, escaping, array size including terminator
and copying into writable arrays. Store literal pointers in read-only data.

Use a small `EFI.HH` with primitive aliases (U16i for CHAR16, U64i for
UINTN/status), classes and explicit padding. Avoid importing KernelB/C.
Use constant aggregate initializers or aligned byte arrays for GUIDs.
Check the LoadedImage GUID begins `A1 31 1B 5B 62 95 D2 11` in hex,
then the final eight bytes in source order. Verify all GUIDs against efi.h
and loader.c. No new GUID keyword is needed.

Proposed smoke test (since M4 `src/System/Boot/UEFI/HelloWide.HC`), using the new qualifier
and aliases from EFI.HH (only the first two output slots shown):

```c
#include "EFI.HH"

class CTextOut
{
  U0 *Reset;
  U64 efiapi (*OutputString)(CTextOut *self,U16 *text);
};

U64 efiapi efi_main(U0 *image,CSystemTable *st)
{
  CTextOut *out=st->ConOut;
  return (*out->OutputString)(out,L"Hello\r\n");
}
```

**Pass** size and offset assertions for every accessed field against a
checked-in manifest derived from efi.h. Include padding after U32 before
pointers, unused protocol slots, GUID size 16, BootServices at 96 in the
system table, memory descriptor PhysicalStart at 8 and GetVariable/SetVariable
at runtime slots 9/11. Walk maps by returned descriptor stride. Keep kernel
records packed separately (20-byte E820, 40-byte EFI info, 10-byte GDTR).
Open a known UTF-16 path via LoadedImage and SimpleFS under OVMF.

## M4. Port everything visible before exit

Split the project into console/menu, files, video and boot-variable modules.
Disable the firmware boot timer, try ConsoleControl text mode before clearing
ConOut (Apple EFI 1.10), record firmware revision, image bounds and RSP.
Keep the five-second menu, Enter default and 4/5 overrides mapping to 3/1
with scaled drawing. Preserve CRLF output, bounded 16 KiB log, best-effort
root TOSLOAD.TXT replacement and failure diagnostics.

Use the image's own volume. Delete TRYNEW successfully before trying
KernelNew.BIN.C and fall back if it cannot open. Consume VIDEONEW.TXT once
only on successful deletion. Handle VIDEO.TXT, scaled mode, smallest fitting
RGBX/BGRX GOP mode, 640x480 preference, current mode fallback and no GOP.
Pass pitch in pixels, framebuffer, format, drawing size and trial/scaled bits.

Separate variable policy from I/O. Reproduce Apple-only clearing of
efi-boot-device, efi-boot-device-data, BootCampHD and efi-boot-next.
The boot list differs by firmware since 30 December 2026 (loader.c,
uefi_bootorder): on Apple firmware BootOrder becomes the single entry 0080, as
before. Elsewhere a removable disk changes nothing at all, and a fixed disk puts
0080 first and keeps every other entry in its order. An unreadable list is left
alone. Preserve the active option, terminated CalicOS label, partition plus file
device path and comparison before rewriting Boot0080. Bound node lengths and buffers.

**Pass** a return-before-exit build against disposable OVMF VARS and FAT
copies. Compare logs, option bytes and file effects with C across all menu
choices, missing files, failed deletion, unsupported video and a second boot.
Use mock variable services for Apple cases and denied writes.

## M5. Prepare the handoff without switching modes

- Bound file reads and all offsets against kernel size and 0x97000 minus
  0x2000 headroom. Reserve pages from 0x1000 through the image at 0x7C00.
  Force the Apple allocation failure path too. Stage at or above 16 MiB
  below 4 GiB and defer the move until after exit.
- Validate the GDT sentinel and scan from SYS_KERNEL (file +32) for
  KStart16's 66 EA far jump to selector 0x20. Validate the segment-relative
  target and aligned ten zero memory variables before setting the memory
  initialization flag and zero value. Compare offsets with KernelA.HH and
  KStart32.HC on each build. Reject truncated or mismatched kernels.
- Translate loader, boot services and conventional pages to usable RAM,
  ACPI reclaim/NVS to 3/4, unusable to 5, other memory to reserved, skipping
  MMIO. Sort and merge touching like ranges. Fit 45 by combining neighboring
  reserved classes then dropping small nonusable ranges while retaining
  physical top. Never bridge a hole with usable RAM. Test the C limits
  (256 input ranges and all-usable overflow) and report any truncation.
  Leave a zero terminator and EFI info in slots 46–47. Compute E801 from
  contiguous RAM at 1 MiB up to 16 MiB and capped 64 KiB blocks above it.
- Prepare boot source 3, menu digit, run flags, boot base 0x7C20, patch
  address 0x7C00 plus patch offset, physical top, PCI count 256, boot
  data/code descriptor bases and GDTR. Use a scratch copy for comparison.

**Pass** identical handoff bytes for captured C fixtures and synthetic
fragmented Apple maps, variable strides, holes and forced staging. Compare
the same input map in both implementations since live allocations differ.

## M6. Exit and enter CORE0_32BIT_INIT

Use Calico C assembler blocks for RSP, CR3, SGDT/SIDT diagnostics, HLT,
CLI, port I/O and ordered watchdog MMIO. Treat hardware access and CR3
writes as compiler barriers. Build private 2 MiB identity mappings before
exit, covering at least 4 GiB plus image, stack, buffers and framebuffer.
Reject coverage beyond one 512 GiB PML4 slot. Keep tables and map buffer
below 4 GiB. Check every live region against the low copy and clearing
ranges. Firmware tables can occupy the very RAM about to be erased.

Save logs before the final map. Allow 16 KiB slack and up to four fresh
GetMemoryMap/ExitBootServices pairs, with no intervening allocation or
printing. After the first exit attempt restrict retries to map and exit,
halting locally on terminal failure. After success make no firmware calls.
Disable interrupts, load private CR3, draw the white marker and move any
staged kernel. Via CF8/CFC disable bus mastering for UHCI/OHCI/EHCI and
NVIDIA Ethernet, leaving xHCI and Realtek alone. On trial boots preserve
the AMD 790B1022 and enable checks and 300-second FCH reset sequence.
Apply M5 using the final map, clear only [1 MiB, low_top), finish the GDT
and video block and draw green.

Assemble a bounded USE64/USE32 block with local labels, copied to 0x1000.
Verify RIP-relative LEA and far return encodings in Asm.HC and OpCodes.DD,
adding missing forms with byte tests. No external references or PE fixups
inside the copied span. Enter via an explicit register stub with RCX pointing
to GDTR and EDX holding the entry offset. Set ESP to 0x7000, save EDX in ESI,
LGDT and far-return via 0x30 to flat compatibility code. Load data selectors
0x60, clear CR0.PG then EFER.LME, zero CR4 and CR3, reset ESP and far-return
via 0x20 to ESI. The segment already supplies the kernel base.

**Pass** disassemble each half in its own mode and compare with tramp.S.
Single-step a disposable QEMU guest through both far returns, check registers
and kernel serial output, inject a stale map key and boot normal and forced
staging paths to the desktop. Check the recovery kernel after a trial.

## M7. Break the offline bootstrap cycle

Done, 30 Dec 2026: [how it works and its tests](CALICO-C-M7.md), [which stage compiles
what](BUILD.md#which-stage-compiles-what-with-what). This was the plan:

tools/build.sh needed BOOTX64.EFI on the ESP before stage 1 could run.
The running seed compiler also predated the EFI writer. Keep compiler changes
buildable in the old dialect. During transition use the current C loader to
boot once, rebuild the compiler, reboot into it and produce the first tested
Calico C loader. Promote that loader and matching compiler/kernel together
under bootstrap/ with source revision, hashes and regeneration instructions.
The seed EFI file is a build input only. No clang-built seed remains.

1. Stage the seed ESP with SATA-tagged kernel. Keep Loader.HC and its project
   under src/System/Boot/UEFI. In tools/SelfBuild.HC invoke the running
   EFI-capable compiler after the C/D installs. Write a fresh temporary
   C:/Temp/BOOTX64.EFI, validate it and require success for SELFBUILD-DONE 1.
2. After QEMU stops, extract and check the PE, archive by stage, remove the
   temporary output and replace the ESP loader alongside the rebuilt SATA
   kernel. Stage 2 now runs stage 1's compiler and loader. Repeat extraction
   and installation before the desktop test. Fail on stale or missing output.
3. Preserve STAGE2=0 using stage 1's product. After the test on a disk copy,
   restore the USB kernel tag and copy the last guest-built loader to
   C:/EFI/BOOT/BOOTX64.EFI for installers. Creating that path early can
   divert firmware from the ESP.

**Pass** build offline in both modes. Compare stage hashes and investigate
differences, verify the ESP and installer copy match the last extracted file,
and prove a failed guest compile stops packaging. Repeat from a clean checkout.

## M8. Hardware parity and retirement

Run tools/uefi/qemu-uefi-test.sh on a USB-tagged scratch image for menu and
desktop screenshots, serial and boot logs. Compare C and Calico C on the
same OVMF configuration with separate fresh variable stores. Include the
normal build's SATA desktop check and BIOS regression tests.

For separately authorized hardware tests verify the target before writing,
keep known-good recovery media and back up boot settings before NVRAM tests.
Arm the HP watchdog **before running new code**. The later TRYNEW watchdog
cannot protect initial loader execution. Check normal and one-shot recovery,
graphics and xHCI. On the Mac test locally, never issue USB control transfers
over SSH. Check visible Apple EFI 1.10 console, low-memory staging, fragmented
maps, DMA shutdown, graphics, TOSLOAD.TXT and subsequent unattended boot.

**Pass** record results for both machines. Then retire loader.c, efi.h, tramp.S,
splash.h and tools/uefi/build.sh, and with them `LOADER=c` in tools/build.sh. The
comparison tests efi_m4.py, efi_m5.py and efi_m6.py, test_efi_layout.py and
check_kernel.py read those files: decide first which of their checks stay, and keep
the C loader's results they need as fixtures. Audit add-esp.sh. Remove what
[BUILD.md](BUILD.md) still says about clang and lld. Repeat the network-disabled build
on a computer with neither tool installed and boot the result.

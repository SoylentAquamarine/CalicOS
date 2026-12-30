# Calico C language and compiler changelog

## Calico C 0.6 (30 Dec 2026): a warning for && and || used as values

- **What changed.** A new compiler option, `OPTf_WARN_AND_OR_VALUE` (0x14, off by default),
  warns where `&&` or `||` is used as a value: `return p && p->x;` runs both sides. In `if`,
  `while` and `for` conditions they stop early as before, and there is no warning.
- **Why.** Code translated from C expects stopping early everywhere
  ([plan](SQLITE-CALICO-C.md) 1.3). Changing what the operators do stays a separate item.
- **Compatibility.** With the option off nothing changes, and it never changes the code made
  ([safety test](../tools/tests/codegen/run.sh)). No structure or binary format changes. A
  source that names the option needs the new `KernelA.HH`.
- **Test** [AndOrWarn.HC](../tools/tests/codegen/AndOrWarn.HC), run with
  [lang.sh](../tools/tests/codegen/lang.sh); help in
  [Options.DD](../src/System/Help/Options.DD).

## Calico C 0.5 (30 Dec 2026): continue

- **What changed.** `continue` is a statement: it goes to the next round of the nearest `for`
  (its step runs first), `while` or `do`. Allowed inside `if`, braces and `switch`; refused
  where `break` is (`try`, `catch`, `lock`, the shared code after `start:`) and outside loops.
- **Why.** Reading loops in the SQLite translation need it ([plan](SQLITE-CALICO-C.md) 1.2).
- **Compatibility.** `continue` is now a keyword. No source in `src/` used the word as a name.
  Code without it compiles to the same instructions
  ([safety test](../tools/tests/codegen/run.sh)). Binaries are unchanged. The compiler and
  kernel sources do not use it, so the bootstrap compiler still builds them; anything that
  does use it needs a system built from this source.
- **Test** [Continue.HC](../tools/tests/codegen/Continue.HC), run with
  [lang.sh](../tools/tests/codegen/lang.sh); help in
  [HolyC.DD](../src/System/Help/HolyC.DD).

## Calico C 0.4 (30 Dec 2026, M3 EFI preview)

- In [EfiCompile](../src/System/Help/EfiApi.DD) projects `L"..."` is a UTF-16
  string: ASCII and escapes (`\xHH`, `\uHHHH`, `\UHHHHHHHH`), surrogate pairs
  above FFFF, a final zero, two-byte alignment. As a pointer it goes in the
  read-only section, without a relocation. `U16i a[]=L"..."` and `U16i a[N]=L"..."`
  make writable local copies. `sizeof(L"...")` counts bytes with the final zero.
  Lone surrogates, values above 10FFFF, unknown escapes, other source characters
  and arrays without room for the final zero are errors.
- A failed `#assert` is an error in these projects. Elsewhere it stays a warning.
- [EFI.HH](../src/System/Boot/UEFI/EFI.HH) has the firmware tables, protocols and
  GUIDs the loader uses. [LayoutCheck.HC](../src/System/Boot/UEFI/LayoutCheck.HC)
  asserts each size and offset against `tools/uefi/efi.h` and `loader.c`. It aliases
  CHAR16, UINTN and EFI_STATUS. The design's example also used U64 and U16, but
  a #define of those would break the assembler's own U64 and U16.
- [Loader](../src/System/Boot/UEFI/Loader.HC) and
  [WideTest](../src/System/Boot/UEFI/WideTest.HC) must run,
  [BadWide](../src/System/Boot/UEFI/BadWide.HC) and
  [BadArray](../src/System/Boot/UEFI/BadArray.HC) must be refused.
  [Tests and results](CALICO-C-M3.md).
- Any other initializer for a local array is now an error in these projects. It
  used to store a pointer in the first element.
- Compiler bug fixed, old and in all code: PrsArrayDims (`PrsVar.HC`) multiplied
  a word of its caller's stack by each array size, there a saved register. It did no
  harm until M3 moved PrsVarLst's `union_base` to that register, which gave wrong
  offsets in unions with arrays.
- Outside EfiCompile nothing changes: `L"..."` stays an identifier and a string,
  and the output is the same. No seed replacement or source change is needed.

## Calico C 0.3 (29 Dec 2026, M2 EFI preview)

- [EfiCompile](../src/System/Help/EfiApi.DD) accepts classes, functions and
  the contextual `efiapi` qualifier for fixed integer and pointer calls.
  Generated Microsoft x64 adapters let native bodies call firmware and
  receive callbacks. Typed assignment mismatches are errors.
- [Hello](../src/System/Boot/UEFI/Hello.HC) queries GetMemoryMap before
  OutputString. [BadAbi](../src/System/Boot/UEFI/BadAbi.HC) must fail.
  The M1 assembly example remains available as HelloAsm.HC.
  [Test instructions](CALICO-C-M2.md) cover both examples and the
  [zero through six argument probes](../src/System/Boot/UEFI/Probe.HC).
  All five were tried on 29 Dec 2026: compiled in QEMU by the stage 2 system, the
  three good ones ran under OVMF, the two bad ones were refused. Not tried on real
  firmware.
- Native source, binaries, kernel records and seed inputs are unchanged.
  Rebuild and reboot into the new compiler before compiling M2 source.
  Existing assembly projects require no migration.

## Calico C 0.2 (29 Dec 2026, M1 EFI preview)

- Added [EfiCompile](CALICO-C-M1.md) for a freestanding x64 assembly
  translation unit. It writes PE32+ sections and DIR64 relocations so
  firmware can run [Hello](../src/System/Boot/UEFI/HelloAsm.HC) without
  the native module loader.
- Existing syntax, native output format and calling conventions are
  unchanged. Build with the existing seed and boot the rebuilt compiler
  and kernel before using the new command. No seed replacement is needed.
- [Guest and OVMF test](CALICO-C-M1.md#build-and-run) includes the
  [kernel-call rejection fixture](../src/System/Boot/UEFI/Reject.HC)
  and [host checker](../tools/check_pe.py). On 29 Dec 2026 the compiler running
  in QEMU produced Hello.EFI, OVMF ran it, and Reject.HC was refused. Not tried
  on real firmware.

## Calico C 0.1 (29 Dec 2026): forked from TempleOS 5.03 HolyC

- **What changed.** The language is named Calico C. The compiler lives in
  `src/System/Compiler/` with project includes under `/System`. The postfix
  cast diagnostic in `PrsExp.HC` and the opcode note in `OpCodes.DD` now say
  CalicOS. These changes follow the system directory layout and rename.
- **Compatibility.** Update hard-coded compiler paths and checks for the old
  diagnostic text. No change to syntax, semantics, calling convention or binary
  format was found in the recorded fork history. The kernel still checks
  `'TOSB'`.
- **Evidence.** The source import (`43cc18c`) already had the new layout.
  [The archived scripts](../legacy/README.md), particularly
  `legacy/tools/relayout.py`, explain the move. The only subsequent compiler
  commit through this entry (`dbc5185`) changed the two strings above.
  This history does not establish byte identity with an upstream distribution.

0.1 records the fork baseline. The planned additions in [Growing Calico C](CALICO-C.md)
and the [EFI target](CALICO-C-UEFI.md) are tracked separately from shipped changes.

## How to record a change

For every compiler or language change, add a dated entry above the previous
one in the same commit. Give the version, what changed, why, and compatibility
for existing source, binaries and the bootstrap compiler. Include any migration
step and link the regression test, example and help page where applicable.

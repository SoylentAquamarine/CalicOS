# Calico C language and compiler changelog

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

0.1 records the fork baseline. The 1.x plans in [Growing Calico C](CALICO-C.md)
and the [EFI target](CALICO-C-UEFI.md) are tracked separately from shipped changes.

## How to record a change

For every compiler or language change, add a dated entry above the previous
one in the same commit. Give the version, what changed, why, and compatibility
for existing source, binaries and the bootstrap compiler. Include any migration
step and link the regression test, example and help page where applicable.

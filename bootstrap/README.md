# Bootstrap binaries

The Calico C compiler runs only inside CalicOS, so building CalicOS has to start from a compiler
and kernel that already work. `tools/build.sh` starts these in QEMU and uses them once, to compile
the real compiler and kernels from `src/` (stage 1); stage 2 then rebuilds everything with those.

| File | What | SHA-256 |
|---|---|---|
| `Kernel.BIN.C` | CalicOS kernel, old disk tag TEMPLEOS-ON-USB! (`tools/build.sh` handles both TEMPLEOS-ON- and CALICOS-DEV-) | 21617168ccd7b7cc652a234cb954c833466b6ee8edc807c47377b50c1d2cc88f |
| `Compiler.BIN` | Calico C compiler (stored unpacked; the build packs it) | bd94da9cb20a2da5186df9d0a3440f7f9f9ed3a1d7f9f531d67e3f68f084b0df |

Origin: the image built from repo commit 835cae7 (templeos-598fa56) on 29 December 2026, the
same build `src/` was taken from. Kernel from its EFI partition, compiler from
`C:/System/Compiler/Compiler.BIN.Z`. Both were compiled from TempleOS 5.03 sources with the
CalicOS changes of that time.

Replace them with a newer build's kernel and compiler only when needed (for example when the
compiler's source changes in a way the old compiler can't compile), and update this table.

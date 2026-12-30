# Bootstrap files

The Calico C compiler runs only inside CalicOS, so building CalicOS has to start from a loader, a kernel
and a compiler that already work. `tools/build.sh` starts these in QEMU and uses them once, to compile the
real ones from `src/` (stage 1). Stage 2 then rebuilds everything with those.

| File | What |
|---|---|
| `BOOTX64.EFI` | UEFI loader, compiled from `src/System/Boot/UEFI/Loader.HC` by CalicOS |
| `Kernel.BIN.C` | Kernel, disk tag CALICOS-DEV-USB! |
| `Compiler.BIN` | Calico C compiler, unpacked (the build packs it) |
| `SHA256SUMS` | Their hashes, and the source revision. The build stops if a file differs |

All three were compiled by CalicOS from the source of c7e838d, 30 December 2026. Kernel and compiler are from
that revision's two-stage build. Its stages still started with the C loader, but nothing in these files is
from it. That CalicOS then compiled the loader, and the image with all three was tested. A build made from
these files compiles the same loader, byte for byte.

## Make them again

Only needed when `src/` uses something the bootstrap compiler doesn't have (see
[BUILD.md](../docs/BUILD.md#which-stage-compiles-what-with-what)), or to check them.

1. Commit, then `tools/build.sh`. Both stages: not with `STAGE2=0`, and never with `KEYS=1`.
2. Test that image: `tools/qemu/smoke.py`, `tools/tests/efi_vm.py`, `tools/tests/efi_m7.py`.
3. `python3 tools/loader_file.py promote build/calicos-REV.raw` takes the three files out, checks them and
   writes `SHA256SUMS`.
4. `tools/build.sh` again, now from the new files. Commit `bootstrap/` only if that works.

If the seed loader itself is unusable: `LOADER=c tools/build.sh` (needs clang and lld) starts without it, and
`promote build/calicos-REV-loaderc.raw build/work-REV-loaderc/BOOTX64-stage2.EFI` takes the Calico C loader
that build compiled.

Each renewal adds about half a megabyte to the repository for good, so don't do it without a reason.

#!/bin/bash
# build.sh [OUT.EFI]: compile the old C loader (loader.c, tramp.S). Images use the Calico C loader in
# src/System/Boot/UEFI; this one is for tools/build.sh LOADER=c and for the comparison tests
# (tools/tests/efi_m4.py, efi_m5.py, efi_m6.py). The only thing in this repository that needs lld.
set -e
out=$(realpath "${1:-$(dirname "$0")/BOOTX64.EFI}")
cd "$(dirname "$0")"
for t in clang lld-link; do
  command -v $t >/dev/null || { echo "The C loader needs clang and lld, and $t is missing. The default Calico C loader needs neither." >&2; exit 2; }
done
clang -target x86_64-unknown-windows -ffreestanding -fno-stack-protector -fshort-wchar \
  -mno-red-zone -mno-stack-arg-probe -fno-builtin -O2 -nostdlib \
  -fuse-ld=lld-link -Wl,-subsystem:efi_application -Wl,-entry:efi_main -Wl,/Brepro \
  -o "$out" loader.c tramp.S

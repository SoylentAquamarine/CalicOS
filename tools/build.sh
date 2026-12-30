#!/bin/bash
# Build a bootable CalicOS disk image from this repository alone, offline (ROADMAP priority one).
#
#   tools/build.sh                 # result: $OUT/calicos-<rev>.raw (default OUT=build/)
#
# Inputs, all in the repository: src/ (the system), bootstrap/ (a kernel and compiler to start
# the compiler with), tools/uefi/ (the UEFI loader), tools/SelfBuild.HC, tools/calicos_compress.py.
# Host tools (docs/BUILD.md): bash, python3, mtools, dosfstools (mkfs.fat), qemu-system-x86_64,
# OVMF (edk2), clang and lld. No network is used; QEMU runs with no network card.
#
# Steps:
#  1. Build the UEFI loader (clang).
#  2. Make the disk: an MBR with C (FAT32), D (FAT32) and an EFI partition, as the HP and the
#     MacBook have it. Copy src/ to C and D, packing the files src/PACKED.TXT names. Put the
#     bootstrap compiler on C and D, the bootstrap kernel and the loader on the EFI partition.
#  3. Start the disk in QEMU. C:/Temp/SelfBuild.HC (from tools/) recompiles the compiler and
#     both kernels from src/ with the system's own installer, installs the boot menu, and
#     reports on the serial port.
#  4. Stage 2: start the kernel and compiler just built, and build everything again with them,
#     so the result comes from the source, not from the bootstrap binaries.
#  5. Put the new kernel on the EFI partition, start the finished disk, and check the desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
if git rev-parse --git-dir >/dev/null 2>&1; then
  REV=$(git rev-parse --short HEAD)
  [ -z "$(git status --porcelain)" ] || REV=$REV-dirty
else
  REV=${REV:-src}  # a copy without git history: set REV= to name the build
fi
OUT=${OUT:-$PWD/build}
W=$OUT/work-$REV
FW=${FW:-/usr/share/edk2/x64}
STAGE2=${STAGE2:-1}
IMG=$W/disk.raw
export MTOOLS_SKIP_CHECK=1

for t in python3 mcopy mmd mkfs.fat qemu-system-x86_64 clang lld-link; do
  command -v $t >/dev/null || { echo "missing host tool: $t (see docs/BUILD.md)"; exit 1; }
done
[ -f $FW/OVMF_CODE.4m.fd ] || { echo "missing OVMF in $FW (see docs/BUILD.md)"; exit 1; }
rm -rf "$W"; mkdir -p "$W"
echo "== CalicOS $REV: building in $W"

# Partitions, in 512-byte sectors (the layout of the disks on the HP and the MacBook)
# C and D 150 MB each (image 349 MB): room for the system and saved files on a live stick. The
# installers size the internal disk's partitions themselves.
C_START=63;     C_SIZE=307200
D_START=307326; D_SIZE=307200
E_START=616448; E_SIZE=65536

echo "== 1. UEFI loader"
# The loader writes into the kernel at fixed places. Stop here if the sources don't agree on them.
python3 -I tools/check_kernel.py
clang -target x86_64-unknown-windows -ffreestanding -fno-stack-protector -fshort-wchar \
  -mno-red-zone -mno-stack-arg-probe -fno-builtin -O2 -nostdlib \
  -fuse-ld=lld-link -Wl,-subsystem:efi_application -Wl,-entry:efi_main -Wl,/Brepro \
  -o "$W/BOOTX64.EFI" tools/uefi/loader.c tools/uefi/tramp.S 2>"$W/loader.log" \
  || { cat "$W/loader.log"; exit 1; }

echo "== 2. disk"
# The tree as it goes on the disk: packed where src/PACKED.TXT says, the revision stamped in,
# the bootstrap compiler, the in-system build step, and this computer's SSH keys if there are.
python3 -I - "$W/tree" "$REV" <<'EOF'
import os, shutil, sys
sys.path.insert(0, 'tools')
from calicos_compress import compress
dst, rev = sys.argv[1], sys.argv[2]
packed = {l.strip() for l in open('src/PACKED.TXT') if l.strip() and not l.startswith('#')}
n = 0
for dp, dn, fn in os.walk('src'):
    for f in fn:
        rel = os.path.relpath(os.path.join(dp, f), 'src').replace(os.sep, '/')
        if rel == 'PACKED.TXT':
            continue
        b = open(os.path.join(dp, f), 'rb').read()
        if rel == 'System/Kernel/BlkDev/DskNVMe.HC':
            assert b.count(b'"KREV-dev"') == 1
            b = b.replace(b'"KREV-dev"', ('"KREV-%s"' % rev).encode())
        name = rel
        if rel in packed:
            b = compress(b)
            name += '.Z'
        p = os.path.join(dst, name)
        os.makedirs(os.path.dirname(p), exist_ok=True)
        open(p, 'wb').write(b)
        n += 1
open(os.path.join(dst, '..', 'Compiler.BIN.Z'), 'wb').write(
    compress(open('bootstrap/Compiler.BIN', 'rb').read()))
print(n, 'files')
EOF
mkdir -p "$W/tree/Temp"
# SSH keys (ssh/Keys.HC, secret, git-ignored) only when asked: KEYS=1. SelfBuild.HC moves them
# from Temp to etc/ssh (an all-lowercase name like "etc" can't be made correctly from here).
if [ "${KEYS:-0}" = 1 ]; then
  [ -f ssh/Keys.HC ] || { echo "KEYS=1 but no ssh/Keys.HC (tools/ssh-keys.py makes it)"; exit 1; }
  cp ssh/Keys.HC "$W/tree/Temp/SshKeys.HC"; echo "   with this computer's SSH keys (KEYS=1)"
fi
cp tools/SelfBuild.HC "$W/tree/Temp/SelfBuild.HC"

# The kernel is tagged with the kind of disk it starts from; QEMU's disk is SATA.
# retag IN SUFFIX OUT: the kernel's 16-byte boot-disk tag gets SUFFIX (USB!, SATA, NVME). Kernels
# built before the rebrand (bootstrap/) say TEMPLEOS-ON-, newer ones CALICOS-DEV-.
retag() { python3 -I -c "
import sys; d = open(sys.argv[1], 'rb').read()
hits = [(d.find(a), a) for a in (b'CALICOS-DEV-', b'TEMPLEOS-ON-') if d.count(a) == 1]
assert len(hits) == 1, 'no single disk tag'
i, a = hits[0]
open(sys.argv[3], 'wb').write(d[:i] + a + sys.argv[2].encode() + d[i + 16:])" "$1" "$2" "$3"; }

python3 -I - "$IMG" $C_START $C_SIZE $D_START $D_SIZE $E_START $E_SIZE <<'EOF'
import struct, sys
out = sys.argv[1]; a = list(map(int, sys.argv[2:]))
parts = [(0x80, 0x0B, a[0], a[1]), (0x80, 0x0B, a[2], a[3]), (0, 0xEF, a[4], a[5])]
mbr = bytearray(512)
for i, (boot, typ, start, size) in enumerate(parts):
    struct.pack_into('<BBBBBBBBII', mbr, 446 + 16 * i, boot, 0xFE, 0xFF, 0xFF, typ, 0xFE, 0xFF, 0xFF, start, size)
mbr[510:512] = b'\x55\xaa'
with open(out, 'wb') as f:
    f.write(mbr); f.truncate((a[4] + a[5]) * 512)
EOF
mkfs.fat -F 32 -s 4 -R 32 -n CALICOS  -C "$W/c.part" $((C_SIZE/2)) >/dev/null
mkfs.fat -F 32 -s 4 -R 32 -n CALICOSD -C "$W/d.part" $((D_SIZE/2)) >/dev/null
mkfs.fat -F 16 -n CALICOSEFI -C "$W/e.part" $((E_SIZE/2)) >/dev/null
# The bootstrap kernel corrupts the preceding directory cluster when deleting
# a split long name. Put the compiler first so all its entries fit together.
for part in "$W/c.part" "$W/d.part"; do
  mmd -i "$part" ::/System ::/System/Compiler
  mcopy -i "$part" "$W/Compiler.BIN.Z" ::/System/Compiler/
done
(cd "$W/tree" && mcopy -s -i "$W/c.part" ./* ::/ && rm -rf Temp && mcopy -s -i "$W/d.part" ./* ::/)
mmd -i "$W/e.part" ::/EFI ::/EFI/BOOT
mcopy -i "$W/e.part" "$W/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
retag bootstrap/Kernel.BIN.C SATA "$W/kseed.bin"
mcopy -i "$W/e.part" "$W/kseed.bin" ::/Kernel.BIN.C
for p in c:$C_START d:$D_START e:$E_START; do
  dd if="$W/${p%%:*}.part" of="$IMG" bs=512 seek=${p#*:} conv=notrunc status=none
done
rm -f "$W"/?.part

# qemu_run LABEL MINUTES: start the disk headless with no network; returns when the serial port
# says SELFBUILD-DONE (or after MINUTES). Screenshot in $W/LABEL.png, serial text in LABEL.serial.
# cache=unsafe: QEMU doesn't push every write out to the PC's disk. This disk is thrown away if anything
# goes wrong, and the next step reads the same file. With writethrough on a slow, busy hard disk,
# stage 1 sometimes stood still at "Uncompressing Dictionary" (30 Dec 2026).
qemu_run() {
  local label=$1 mins=$2 i
  cp $FW/OVMF_VARS.4m.fd "$W/vars.fd"; rm -f "$W/$label.serial" "$W/mon.sock"
  qemu-system-x86_64 -machine q35 -accel kvm -smp 2 -m 2048 \
    -drive if=pflash,format=raw,readonly=on,file=$FW/OVMF_CODE.4m.fd \
    -drive if=pflash,format=raw,file="$W/vars.fd" \
    -drive id=d0,if=none,format=raw,file="$IMG",cache=unsafe -device ide-hd,drive=d0,bus=ide.0 \
    -nic none -display none -serial file:"$W/$label.serial" \
    -monitor unix:"$W/mon.sock",server,nowait -daemonize -pidfile "$W/qemu.pid"
  local qpid; qpid=$(cat "$W/qemu.pid")
  for ((i=0;i<mins*12;i++)); do
    sleep 5
    grep -aq "SELFBUILD-DONE" "$W/$label.serial" 2>/dev/null && break
    # QEMU once sat for 16 minutes in the firmware until something used its monitor: use it now and then.
    if ((i%6==5)); then
      python3 -I -c "
import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.settimeout(3); s.connect(sys.argv[1])
s.send(b'info status\n'); time.sleep(0.5); s.recv(4096)" "$W/mon.sock" 2>/dev/null || true
    fi
  done
  echo "screendump $W/$label.ppm" | python3 -I -c "
import socket,sys; s=socket.socket(socket.AF_UNIX); s.connect(sys.argv[1]); s.send(sys.stdin.read().encode()+b'\n')
import time; time.sleep(2); s.send(b'quit\n'); time.sleep(2)" "$W/mon.sock" || true
  # The next stage opens the same disk: QEMU must really be gone first.
  for ((i=0;i<30;i++)); do kill -0 "$qpid" 2>/dev/null || break; sleep 1; done
  kill "$qpid" 2>/dev/null && sleep 3; kill -9 "$qpid" 2>/dev/null || true
  while kill -0 "$qpid" 2>/dev/null; do sleep 1; done
  python3 -I -c "from PIL import Image; import sys; Image.open(sys.argv[1]).save(sys.argv[2])" \
    "$W/$label.ppm" "$W/$label.png" 2>/dev/null || true
  grep -a "SELFBUILD" "$W/$label.serial" || true
}

new_kernel_on_esp() { # the kernel the last stage built, tagged for QEMU's SATA disk
  mcopy -n -i "$IMG@@$((C_START*512))" ::/Kernel.BIN.C "$W/knew.bin"
  retag "$W/knew.bin" SATA "$W/knew-sata.bin"
  mcopy -o -i "$IMG@@$((E_START*512))" "$W/knew-sata.bin" ::/Kernel.BIN.C
}

echo "== 3. stage 1: the bootstrap kernel and compiler build the system from src/"
qemu_run stage1 25
grep -aq "SELFBUILD-DONE 1" "$W/stage1.serial" || { echo "stage 1 failed: see $W (stage1.png, C:/Logs/SelfBuild*.DD)"; exit 1; }
mcopy -n -i "$IMG@@$((C_START*512))" ::/System/Compiler/Compiler.BIN.Z "$W/compiler1.Z"
mcopy -n -i "$IMG@@$((C_START*512))" ::/Kernel.BIN.C "$W/kernel1.bin"
new_kernel_on_esp

if [ "$STAGE2" = 1 ]; then
  echo "== 4. stage 2: the system just built builds itself again"
  mcopy -i "$IMG@@$((C_START*512))" tools/SelfBuild.HC ::/Temp/SelfBuild.HC
  qemu_run stage2 25
  grep -aq "SELFBUILD-DONE 1" "$W/stage2.serial" || { echo "stage 2 failed: see $W"; exit 1; }
  mcopy -n -i "$IMG@@$((C_START*512))" ::/System/Compiler/Compiler.BIN.Z "$W/compiler2.Z"
  mcopy -n -i "$IMG@@$((C_START*512))" ::/Kernel.BIN.C "$W/kernel2.bin"
  cmp -s "$W/compiler1.Z" "$W/compiler2.Z" && echo "compiler: stage 2 = stage 1" || echo "compiler: stage 2 differs from stage 1"
  cmp -s "$W/kernel1.bin" "$W/kernel2.bin" && echo "kernel: stage 2 = stage 1" || echo "kernel: stage 2 differs from stage 1"
  new_kernel_on_esp
fi

echo "== 5. start the finished disk"
cp "$IMG" "$W/test.raw"; IMG0=$IMG; IMG=$W/test.raw
qemu_run test 2 >/dev/null
IMG=$IMG0
python3 -I tools/qemu/desktop.py "$W/test.png" || { echo "the desktop did not come up: see $W/test.png"; exit 1; }

# The finished disk carries the kernel tagged for a USB stick, as images always have; write
# it with tools/write-stick.ps1 or dd.
mcopy -n -i "$IMG@@$((C_START*512))" ::/Kernel.BIN.C "$W/kfinal.bin"
python3 -I tools/check_kernel.py "$W/kfinal.bin"
mcopy -o -i "$IMG@@$((E_START*512))" "$W/kfinal.bin" ::/Kernel.BIN.C
# The installers copy the loader from C. Only now: with it on C earlier, the firmware would start
# it there, where the self-build had not yet made a kernel.
mmd -i "$IMG@@$((C_START*512))" ::/EFI ::/EFI/BOOT
mcopy -i "$IMG@@$((C_START*512))" "$W/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
mv "$IMG" "$OUT/calicos-$REV.raw"
echo "== done: $OUT/calicos-$REV.raw  (screens: $W/*.png)"

#!/bin/sh
# QEMU hardware sweep: one device per run, on the ThinkStation. See docs/QEMU-SWEEP.md.
#   sh sweep.sh base IMAGE.raw            make the base disk: the image with the SATA-marked kernel
#   sh sweep.sh start LABEL -- [qemu args...]   boot it headless with those devices added
#   sh sweep.sh stop LABEL                screenshot, power off, copy the boot log out
# Each run writes to its own overlay over the base disk, so the base never changes. Results go
# to ~/images/qsweep/LABEL/. The machine is q35 with UEFI, 2 CPUs and 2 GB, booting
# from AHCI. SSH: host port 2240 goes to the guest's port 22 when the run has a network card
# on the "net0" netdev, e.g. -device e1000,netdev=net0 (the address range 10.77.0.0/24 is the one
# the CalicOS firewall lets in). Nothing on the host is changed but those folders.
set -e
TOP=~/images/qsweep
BASE=$TOP/base.raw
FW=${FW:-/usr/share/edk2/x64}
cmd=$1; shift
case $cmd in
base)
  mkdir -p "$TOP"
  cp "$1" "$BASE"
  kernel=$TOP/kernel.bin
  for sector in 63 4194304; do
    disk="$BASE@@$((sector*512))"
    mcopy -o -i "$disk" ::/Kernel.BIN.C "$kernel"
    python3 - "$kernel" <<'PYTHON'
from pathlib import Path
import sys
p = Path(sys.argv[1])
data = p.read_bytes()
if b'CALICOS-DEV-USB!' not in data and b'CALICOS-DEV-SATA' not in data:
    sys.exit("Missing CalicOS boot tag")
p.write_bytes(data.replace(b'CALICOS-DEV-USB!', b'CALICOS-DEV-SATA'))
PYTHON
    mcopy -o -i "$disk" "$kernel" ::/Kernel.BIN.C
  done
  rm -f "$kernel"
  ;;
start)
  LABEL=$1; shift; [ "$1" = "--" ] && shift
  OUT=$TOP/$LABEL; mkdir -p "$OUT"
  for p in "$TOP"/*/qemu.pid; do	# one run at a time: they share the SSH port
    if [ -f "$p" ] && kill -0 "$(cat "$p")" 2>/dev/null; then echo "Stop the current sweep first" >&2; exit 1; fi
  done; sleep 1
  rm -f "$OUT/disk.qcow2" "$OUT/vars.fd"
  qemu-img create -q -f qcow2 -b "$BASE" -F raw "$OUT/disk.qcow2"
  cp "$FW/OVMF_VARS.4m.fd" "$OUT/vars.fd"
  echo "$*" > "$OUT/args.txt"
  # KVM can't run while a VirtualBox VM is running: then QEMU emulates the CPU (slower)
  if qemu-system-x86_64 -accel kvm -machine none -display none -S -daemonize -pidfile "$OUT/kvm.pid" 2>/dev/null; then
    kill "$(cat "$OUT/kvm.pid")"; ACC="-accel kvm -cpu host"
  else ACC="-accel tcg -cpu max"; fi
  echo "$ACC" > "$OUT/accel.txt"
  qemu-system-x86_64 -machine q35 $ACC -smp 2 -m 2048 \
    -drive if=pflash,format=raw,readonly=on,file=$FW/OVMF_CODE.4m.fd \
    -drive if=pflash,format=raw,file="$OUT/vars.fd" \
    -drive id=boot,if=none,format=qcow2,file="$OUT/disk.qcow2",cache=writethrough \
    -device ide-hd,drive=boot,bus=ide.0 \
    -netdev user,id=net0,net=10.77.0.0/24,hostfwd=tcp:127.0.0.1:2240-:22 \
    -display none -monitor unix:"$OUT/mon.sock",server,nowait \
    -daemonize -pidfile "$OUT/qemu.pid" "$@"
  echo "started $LABEL"
  ;;
stop)
  LABEL=$1; OUT=$TOP/$LABEL
  echo "screendump $OUT/screen.ppm" | socat - UNIX-CONNECT:"$OUT/mon.sock" >/dev/null 2>&1 || true
  sleep 1
  echo quit | socat - UNIX-CONNECT:"$OUT/mon.sock" >/dev/null 2>&1 || true
  sleep 2
  [ -f "$OUT/screen.ppm" ] && python3 -c "
from PIL import Image; Image.open('$OUT/screen.ppm').save('$OUT/screen.png')" 2>/dev/null && rm -f "$OUT/screen.ppm"
  sudo modprobe nbd max_part=8
  sudo qemu-nbd -r -c /dev/nbd1 -f qcow2 "$OUT/disk.qcow2"; sleep 1
  MNT=$(mktemp -d)
  sudo mount -o ro /dev/nbd1p1 "$MNT"
  for f in Logs/BootLog.TXT TOSLOAD.TXT; do [ -f "$MNT/$f" ] && tr -d '\r' < "$MNT/$f" > "$OUT/${f##*/}"; done
  sudo umount "$MNT"; rmdir "$MNT"; sudo qemu-nbd -d /dev/nbd1 >/dev/null
  rm -f "$OUT/disk.qcow2" "$OUT/vars.fd" "$OUT/mon.sock"
  echo "$OUT"
  ;;
esac

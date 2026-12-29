#!/bin/bash
# Boot the supplied build as USB in local QEMU and capture the menu and desktop.
set -euo pipefail
img=${1:?usage: qemu-uefi-test.sh IMAGE.raw [menu-key] [seconds]}
fw=${FW:-/usr/share/edk2/x64}
out=${OUT:-$HOME/images}
mkdir -p "$out"
work=$(mktemp -d "$out/uefi-XXXXXX")
cp "$img" "$work/usb.raw"
cp "$fw/OVMF_VARS.4m.fd" "$work/vars.fd"
cd "$work"
qemu-system-x86_64 -accel tcg -cpu qemu64,vendor=GenuineIntel -m 4097 -smp 4 \
  -drive if=pflash,format=raw,readonly=on,file="$fw/OVMF_CODE.4m.fd" \
  -drive if=pflash,format=raw,file=vars.fd -display none -monitor unix:mon.sock,server,nowait \
  -device qemu-xhci,id=xhci -drive if=none,id=stick,file=usb.raw,format=raw \
  -device usb-storage,bus=xhci.0,drive=stick,bootindex=1 -nic none -serial file:serial.log \
  -debugcon file:ovmf.log -global isa-debugcon.iobase=0x402 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true' EXIT
mon() { echo "$1" | socat - UNIX-CONNECT:mon.sock >/dev/null; }
sleep 14
mon 'screendump menu.png -f png'
mon "sendkey ${2:-1}"
sleep "${3:-150}"
mon 'screendump boot.png -f png'
mon quit
wait "$pid"
trap - EXIT
echo "Results in $PWD"
mtype -i usb.raw@@32256 ::/Logs/BootLog.TXT || true

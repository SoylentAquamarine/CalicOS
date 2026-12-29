#!/bin/sh
# VirtualBox hardware sweep: one hardware setting per run, on the Linux box.
#   sh sweep.sh VM LABEL WAIT -- [VBoxManage modifyvm args...] [-- storage command...]
# Applies the modifyvm args, boots the VM headless, waits WAIT seconds, saves a screenshot,
# powers it off, and copies C:/BootLog.TXT and C:/TOSLOAD.TXT out of its disk into
# ~/Projects/templeos/sweep/LABEL/. The VM's disk must be a VDI on SATA port 0 (C: at
# block 63, the CalicOS image layout). Nothing on the host is changed but that folder.
set -e
VM=$1; LABEL=$2; WAIT=$3; shift 3
[ "$1" = "--" ] && shift
OUT=~/Projects/templeos/sweep/$LABEL
mkdir -p "$OUT"
VBoxManage controlvm "$VM" poweroff >/dev/null 2>&1 || true
sleep 2
[ $# -gt 0 ] && VBoxManage modifyvm "$VM" "$@"
VBoxManage showvminfo "$VM" --machinereadable > "$OUT/vminfo.txt"
VBoxManage startvm "$VM" --type headless >/dev/null
sleep "$WAIT"
VBoxManage controlvm "$VM" screenshotpng "$OUT/screen.png" || true
VBoxManage controlvm "$VM" poweroff >/dev/null 2>&1 || true
sleep 3
DISK=$(sed -n 's/^"SATA-0-0"="\(.*\)"$/\1/p' "$OUT/vminfo.txt")
RAW=/tmp/sweep-$$.raw
VBoxManage clonemedium disk "$DISK" "$RAW" --format RAW >/dev/null
MNT=/tmp/sweep-mnt-$$
mkdir -p "$MNT"
sudo mount -o loop,ro,offset=32256,sizelimit=$((0x201C84*512)) "$RAW" "$MNT"
for f in BootLog.TXT TOSLOAD.TXT; do
  [ -f "$MNT/$f" ] && tr -d '\r' < "$MNT/$f" > "$OUT/$f"
done
sudo umount "$MNT"; rmdir "$MNT"
VBoxManage closemedium disk "$RAW" >/dev/null 2>&1 || true
rm -f "$RAW"
echo "$OUT"

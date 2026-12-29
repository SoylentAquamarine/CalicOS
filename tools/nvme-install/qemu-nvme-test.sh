#!/bin/bash
# Rehearse the NVMe install in QEMU (UEFI/OVMF) on linuxbox, the way the HP will do it:
#  1. boot from a USB stick (copy of img.raw + NvInstall.HC) with a blank 3 GB NVMe (stick gets the EFI partition, tools/uefi/add-esp.sh) attached,
#     run NvInstall over SSH and wait for "done";
#  2. boot again from the NVMe with the stick still plugged in and check that C is the NVMe.
# RELAYOUT=1 NVSIZE=128G: then also NvRelayout (C 27 GB, D 1 GB, EFI, data) before step 2, and
#  step 3: boot the NVMe once more with legacy BIOS (SeaBIOS), no stick, to prove the rebuilt
#  MBR -> stage 2 -> boot record -> kernel chain.
# Run from the repo root in Git Bash after tools/build-image.sh.
set -euo pipefail
R=Projects/templeos
ssh() { command ssh -o BatchMode=yes linuxbox "$@"; }
tssh() { command ssh -o BatchMode=yes -o ConnectTimeout=20 templeos-qemu "$@"; }
command scp -q tools/nvme-install/NvInstall.HC linuxbox:/tmp/NvInstall.HC

boot() { # boot BOOTDEV [legacy]: stick or nvme; legacy = SeaBIOS instead of OVMF, and no stick
  local FWO='-drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/x64/OVMF_CODE.4m.fd -drive if=pflash,format=raw,file=/tmp/nv-vars.fd'
  local STO='-device qemu-xhci,id=xhci -drive if=none,id=stick,file=$HOME/Projects/templeos/nvtest/stick.raw,format=raw -device usb-storage,bus=xhci.0,drive=stick$SB'
  [ "${2:-}" = legacy ] && { FWO=; STO=; }
  ssh "cd ~/$R; [ -f /tmp/qm.pid ] && kill \$(cat /tmp/qm.pid) 2>/dev/null; sleep 1; rm -f /tmp/qm.sock
SB=; NB=; [ $1 = stick ] && SB=,bootindex=1; [ $1 = nvme ] && NB=,bootindex=1
qemu-system-x86_64 -accel kvm -accel tcg -cpu max -m 2048 \
  $FWO \
  -pidfile /tmp/qm.pid -display none -monitor unix:/tmp/qm.sock,server,nowait -daemonize \
  $STO \
  -drive if=none,id=nv,file=\$HOME/Projects/templeos/nvtest/nvme.raw,format=raw -device nvme,drive=nv,serial=TEMPLENV\$NB \
  -netdev user,id=n0,net=10.0.0.0/24,dhcpstart=10.0.0.50,hostfwd=tcp::2222-:22 -device e1000,netdev=n0
sleep 14; echo 'sendkey 1' | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null"
}
wait_ssh() {
  for i in $(seq 1 60); do tssh 'Print("up\n");' 2>/dev/null | grep -q up && return 0; sleep 10; done
  echo "no SSH"; return 1
}

echo "== prepare stick (img.raw + NvInstall.HC) and a blank NVMe"
ssh "cd ~/$R; cp img.raw \$HOME/Projects/templeos/nvtest/stick.raw; sh uefi/add-esp.sh \$HOME/Projects/templeos/nvtest/stick.raw uefi/BOOTX64.EFI; truncate -s 0 \$HOME/Projects/templeos/nvtest/nvme.raw; truncate -s ${NVSIZE:-3G} \$HOME/Projects/templeos/nvtest/nvme.raw
cp /usr/share/OVMF/x64/OVMF_VARS.4m.fd /tmp/nv-vars.fd
sudo mkdir -p /mnt/nv; sudo mount -o loop,offset=32256 \$HOME/Projects/templeos/nvtest/stick.raw /mnt/nv
sudo cp /tmp/NvInstall.HC /mnt/nv/Home/NvInstall.HC; sudo umount /mnt/nv"

echo "== 1. boot from the stick, install"
boot stick
wait_ssh
tssh 'DrvRep;' | head -20
tssh 'ExeFile("C:/Home/NvInstall.HC");'	#Separate: a line is compiled before it runs
tssh 'NvInstall;'
for i in $(seq 1 120); do
  r=$(tssh 'NvInstallRep;' 2>/dev/null || true)
  echo "$r" | tail -1
  echo "$r" | grep -q "busy 0" && break
  sleep 15
done
echo "$r" | grep -q "^done" || { echo "INSTALL FAILED"; exit 1; }

if [ "${RELAYOUT:-0}" = 1 ]; then
  echo "== 1b. boot from the stick again, new layout (NvRelayout)"
  ssh "echo quit | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null; sleep 2"
  boot stick
  wait_ssh
  tssh 'ExeFile("C:/Home/NvInstall.HC");'
  tssh 'NvRelayout;'
  for i in $(seq 1 120); do
    r=$(tssh 'NvInstallRep;' 2>/dev/null || true)
    echo "$r" | head -1
    echo "$r" | grep -q "busy 0" && break
    sleep 15
  done
  echo "$r" | grep -q "^done" || { echo "RELAYOUT FAILED"; exit 1; }
fi

echo "== 2. boot from the NVMe, stick still in"
ssh "echo quit | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null; sleep 2"
boot nvme
wait_ssh
tssh 'ExeFile("C:/Home/NvInstall.HC");'
tssh 'NvInstallWhere; DrvRep;' | head -24

if [ "${RELAYOUT:-0}" = 1 ]; then
  echo "== 3. legacy BIOS boot from the NVMe alone"
  ssh "echo quit | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null; sleep 2"
  boot nvme legacy
  wait_ssh || { echo "LEGACY BOOT FAILED"; exit 1; }
  tssh 'ExeFile("C:/Home/NvInstall.HC");'
  tssh 'NvInstallWhere; DrvRep;' | head -24
fi
ssh "echo quit | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null"

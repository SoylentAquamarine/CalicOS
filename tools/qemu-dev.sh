#!/bin/bash
# Run Calico C files inside TempleOS in QEMU on linuxbox, without typing and without a rebuild.
#   tools/qemu-dev.sh RUN.HC [more files...]
# Copies the last built image (linuxbox ~/Projects/templeos/img.raw) to dev.raw, puts the files
# in C:/Home/Dev/, and makes NetBoot.HC run Dev/RUN.HC at boot (in Adam, network loaded).
# RUN.HC should write C:/Home/Dev/Out.TXT and then C:/Home/Dev/Done.TXT. Out.TXT is printed.
# UEFI boot, Intel e1000 card on a 10.0.0.x QEMU network, host port 2222 -> TempleOS 22.
# WAIT=seconds (default 400). KEEP=1 leaves QEMU running afterwards (ssh -p 2222 on linuxbox).
set -e
cd "$(git rev-parse --show-toplevel)"
R=Projects/templeos; RUN=$(basename "$1")
ssh -o BatchMode=yes linuxbox "mkdir -p ~/$R/dev ~/$R/devnet ~/$R/devdrv ~/$R/devssh && rm -f ~/$R/dev/* ~/$R/devnet/* ~/$R/devdrv/* ~/$R/devssh/*"
scp -q "$@" linuxbox:$R/dev/
python tools/ssh-keys.py >/dev/null
scp -q network/*.HC linuxbox:$R/devnet/; scp -q drivers/*.HC linuxbox:$R/devdrv/; scp -q ssh/*.HC linuxbox:$R/devssh/
scp -q desktop/NetBoot.HC desktop/BootLog.HC tools/dev/DevPre.HC tools/dev/DevPost.HC linuxbox:$R/dev/
ssh -o BatchMode=yes linuxbox "bash -s" <<SH
set -e
cd ~/$R
[ -f /tmp/qm.pid ] && kill \$(cat /tmp/qm.pid) 2>/dev/null || true; sleep 1; rm -f /tmp/qm.sock
cp img.raw dev.raw
sudo mkdir -p /mnt/dv; sudo mount -o loop,offset=32256 dev.raw /mnt/dv
sudo mkdir -p /mnt/dv/Home/Dev; sudo cp dev/* /mnt/dv/Home/Dev/
sudo mkdir -p /mnt/dv/Home/Ssh; sudo cp devnet/* /mnt/dv/Home/Net/; sudo cp devdrv/* /mnt/dv/Home/Drivers/; sudo cp devssh/* /mnt/dv/Home/Ssh/   # working tree, not the build
sudo cp dev/NetBoot.HC dev/BootLog.HC /mnt/dv/Home/
sed "s/DEV_RUN/$RUN/g" dev/DevPost.HC > /tmp/devpost.HC
cat /mnt/dv/Home/NetBoot.HC /tmp/devpost.HC | sudo tee /mnt/dv/Home/NetBoot.HC.new >/dev/null
sudo mv /mnt/dv/Home/NetBoot.HC.new /mnt/dv/Home/NetBoot.HC
cat dev/DevPre.HC /mnt/dv/Home/BootLog.HC | sudo tee /mnt/dv/Home/BootLog.HC.new >/dev/null   # records from before drivers and network load
sudo mv /mnt/dv/Home/BootLog.HC.new /mnt/dv/Home/BootLog.HC
sudo umount /mnt/dv
ACC=kvm; pgrep -f VBoxHeadless >/dev/null && ACC=tcg
cp /usr/share/OVMF/x64/OVMF_VARS.4m.fd /tmp/dev-vars.fd
qemu-system-x86_64 -accel \$ACC -cpu max -m 4097 -smp 1 \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/OVMF/x64/OVMF_CODE.4m.fd \
  -drive if=pflash,format=raw,file=/tmp/dev-vars.fd \
  -pidfile /tmp/qm.pid -display none -monitor unix:/tmp/qm.sock,server,nowait -daemonize \
  -device qemu-xhci,id=xhci -drive if=none,id=stick,file=\$HOME/$R/dev.raw,format=raw \
  -device usb-storage,bus=xhci.0,drive=stick,bootindex=1 \
  -netdev user,id=n0,net=10.0.0.0/24,dhcpstart=10.0.0.50,hostfwd=tcp::2222-:22 -device e1000,netdev=n0
echo "qemu (\$ACC) started"
sleep 10; echo "sendkey 1" | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null
for i in \$(seq 1 \$((${WAIT:-400}/10))); do
  sleep 10
  sudo mount -o ro,loop,offset=32256 dev.raw /mnt/dv 2>/dev/null || continue
  if [ -f /mnt/dv/Home/Dev/Done.TXT ] || { [ \$i -ge \$((${WAIT:-400}/10)) ] && echo "== NOT DONE"; }; then echo "== Out.TXT"; cat /mnt/dv/Home/Dev/Out.TXT 2>/dev/null || true; echo; echo "== Log.TXT (Adam)"; tr -d '\r' < /mnt/dv/Home/Dev/Log.TXT 2>/dev/null | tail -c 3000 || true; echo; sudo umount /mnt/dv; echo "== done after \$((i*10)) s"; break; fi
  sudo umount /mnt/dv
done
echo "screendump /tmp/dev.png -f png" | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null; sleep 1
[ "${KEEP:-0}" = 1 ] || { echo quit | socat - UNIX-CONNECT:/tmp/qm.sock >/dev/null; }
SH
scp -q linuxbox:/tmp/dev.png ~/templeos-images/dev.png && echo "screen: ~/templeos-images/dev.png"

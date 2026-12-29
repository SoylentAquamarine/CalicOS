#!/bin/bash
# Boot the built image (legacy BIOS) from a USB stick on EHCI, OHCI or UHCI in QEMU on
# linuxbox, then print BootLog.TXT (it holds the kernel's USB log) and save a screenshot.
#   tools/usb-test/qemu-usb-test.sh CONFIG [seconds] [image-on-linuxbox]
# CONFIG:
#   ehci  ICH9 style: stick on EHCI (high speed), keyboard and mouse handed to UHCI companions
#   mac   EHCI with OHCI companions, as on a 2009 MacBook Pro (NVIDIA MCP79)
#   ohci  OHCI only: stick on a root port, keyboard and mouse behind a hub
#   uhci  UHCI only: the same
# Run from the repo root in Git Bash after tools/build-image.sh.
set -euo pipefail
CFG=${1:?config: ehci, mac, ohci or uhci}
WAIT=${2:-240}
IMG=${3:-Projects/templeos/img.raw}
OUT=${OUT:-$HOME/templeos-images}
case $CFG in
  ehci) DEV='-device ich9-usb-ehci1,id=ehci,addr=1d.7,multifunction=on
    -device ich9-usb-uhci1,masterbus=ehci.0,firstport=0,addr=1d.0,multifunction=on
    -device ich9-usb-uhci2,masterbus=ehci.0,firstport=2,addr=1d.1,multifunction=on
    -device ich9-usb-uhci3,masterbus=ehci.0,firstport=4,addr=1d.2,multifunction=on
    -device usb-storage,bus=ehci.0,port=1,drive=stick,bootindex=1
    -device usb-kbd,bus=ehci.0,port=3 -device usb-mouse,bus=ehci.0,port=5' ;;
  mac) DEV='-device ich9-usb-ehci1,id=ehci,addr=1d.7,multifunction=on
    -device pci-ohci,id=ohci1,masterbus=ehci.0,firstport=0,num-ports=3,addr=1d.0,multifunction=on
    -device pci-ohci,id=ohci2,masterbus=ehci.0,firstport=3,num-ports=3,addr=1d.1,multifunction=on
    -device usb-storage,bus=ehci.0,port=1,drive=stick,bootindex=1
    -device usb-kbd,bus=ehci.0,port=4,usb_version=1 -device usb-mouse,bus=ehci.0,port=5,usb_version=1' ;;
  ohci) DEV='-device pci-ohci,id=ohci
    -device usb-storage,bus=ohci.0,port=1,drive=stick,bootindex=1
    -device usb-hub,bus=ohci.0,port=2
    -device usb-kbd,bus=ohci.0,port=2.1 -device usb-mouse,bus=ohci.0,port=2.2' ;;
  uhci) DEV='-device piix3-usb-uhci,id=uhci
    -device usb-storage,bus=uhci.0,port=1,drive=stick,bootindex=1
    -device usb-hub,bus=uhci.0,port=2
    -device usb-kbd,bus=uhci.0,port=2.1 -device usb-mouse,bus=uhci.0,port=2.2' ;;
  *) echo "unknown config $CFG"; exit 1 ;;
esac
DEV=$(echo $DEV)
# NOKBD=1: no USB keyboard or mouse, so QEMU's keystrokes go to the PS/2 keyboard
[ "${NOKBD:-0}" = 1 ] && DEV=$(echo "$DEV" | sed -E 's/-device usb-(kbd|mouse)[^ ]*//g')
command scp -q tools/usb-test/qtype.py linuxbox:/tmp/qtype.py
command ssh -o BatchMode=yes linuxbox "set -e
[ -f /tmp/qu.pid ] && kill \$(cat /tmp/qu.pid) 2>/dev/null; sleep 1; rm -f /tmp/qu.sock /tmp/qu.pid
cp ~/$IMG ~/Projects/templeos/usbtest.raw
qemu-system-x86_64 -accel tcg -cpu max -m 2048 -smp 2 -display none \
  -pidfile /tmp/qu.pid -monitor unix:/tmp/qu.sock,server,nowait -daemonize \
  -drive if=none,id=stick,file=\$HOME/Projects/templeos/usbtest.raw,format=raw $DEV
mon() { echo \"\$1\" | socat - UNIX-CONNECT:/tmp/qu.sock >/dev/null; }
sleep 14; mon 'sendkey 1'
sleep $WAIT
# KTEST=1: type through the USB keyboard; the command leaves C:/KbdOk.TXT if it arrived
[ \"${KTEST:-0}\" = 1 ] && { python3 /tmp/qtype.py /tmp/qu.sock 'n\\n'; sleep 5; python3 /tmp/qtype.py /tmp/qu.sock 'FileWrite(\"C:/KbdOk.TXT\",\"ok\",2);\\n'; sleep 15; }
mon 'screendump /tmp/qu.png -f png'
# If it stopped in the debugger (no boot drive), print the USB log there.
python3 /tmp/qtype.py /tmp/qu.sock '\\n\"%s\",UsbLogTxt;\\n'; sleep 8; mon 'screendump /tmp/qu-log.png -f png'
mon quit; sleep 2
sudo mkdir -p /mnt/ut; sudo mount -o ro,loop,offset=32256 \$HOME/Projects/templeos/usbtest.raw /mnt/ut
cat /mnt/ut/BootLog.TXT 2>/dev/null || echo 'no BootLog.TXT: the kernel did not reach the desktop on this stick'
[ -f /mnt/ut/KbdOk.TXT ] && echo 'KEYBOARD TEST: typed command ran' || echo 'keyboard test: no C:/KbdOk.TXT'
sudo umount /mnt/ut"
command scp -q linuxbox:/tmp/qu.png "$OUT/usb-$CFG.png" && echo "screen: $OUT/usb-$CFG.png"
command scp -q linuxbox:/tmp/qu-log.png "$OUT/usb-$CFG-log.png" && echo "log screen: $OUT/usb-$CFG-log.png"

#!/bin/bash
# Build the bootable TempleOS image from a clean main, in one pass.
# Run from the repo root, on the ThinkStation itself (or in Git Bash on a Windows PC):
#   tools/build-image.sh            # plain kernels (no beeps)
#   DIAG=1 tools/build-image.sh     # diagnostic HP kernels (beep ladder)
# Result: $OUT/templeos-<commit>.raw, then run tools/write-stick.ps1 elevated.
# Uses VirtualBox VMs TempleStorage (build) and TempleHP (SATA+NVMe test) on the build machine:
# BH=thinkbuild (default: the ThinkStation, see docs/BUILD-MACHINE.md; on the ThinkStation
# itself the name points at localhost) or BH=linuxbox (the Arch laptop).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
DIAG=${DIAG:-0}
OUT=${OUT:-$HOME/images/build}
R=Projects/templeos
BH=${BH:-thinkbuild}
# Fonts for the reader: Windows' Arial when there, else Liberation Sans (same letter widths).
FONT=${FONT:-C:/Windows/Fonts/arial.ttf}; FONTB=${FONTB:-C:/Windows/Fonts/arialbd.ttf}
[ -f "$FONT" ] || { FONT=/usr/share/fonts/liberation/LiberationSans-Regular.ttf; FONTB=/usr/share/fonts/liberation/LiberationSans-Bold.ttf; }
mkdir -p "$OUT"

[ "$(git branch --show-current)" = main ] || { echo "not on main"; exit 1; }
python tools/ssh-keys.py >/dev/null	#ssh/Keys.HC: secret, git-ignored, only in the image
[ -z "$(git status --porcelain)" ] || { echo "uncommitted changes: commit first"; exit 1; }
REV=$(git rev-parse --short HEAD)
echo "== building from main $REV (DIAG=$DIAG)"

ssh() { command ssh -o BatchMode=yes $BH "$@"; }
type_line() { # type_line WAIT  (line on stdin), screenshot to $OUT/last.png
  # Waits for the line's Mk marker on the VM's serial port (tools/tstype.sh, tools/Mk.HC),
  # at most 3 x WAIT. K is unique per call, so an old marker in the log can't match.
  ssh "sh ~/$R/tstype.sh $1 $(date +%s%N | cut -c7-16)" && command scp -q $BH:/tmp/tsx.png "$OUT/last.png"
}
mk_load() { # after each boot of TempleStorage: Mk into Adam, so every task has it
  printf '%s' 'DskChg(84);Adam("#include \"T:/Mk\"");' | ssh "sh ~/$R/tstype.sh 5"
}

echo "== 1. kernel overlay"
command scp -q tools/tstype.sh tools/remove_features.py tools/relayout.py kernel/kernel_overlay.py kernel/SysLog.HC kernel/DskNVMe.HC kernel/DskUsb.HC kernel/DskUsbL.HC kernel/DskAhci.HC kernel/GrDisp.HC kernel/WinFrame.HC \
  tools/fix_pictures.py tools/redsea_iso.py tools/redsea_extract.py $BH:$R/
# The pictures in 39 files of the TempleOS copy are broken; take them from the original 5.03 disc
# (ORIG_ISO on the build machine). Changes the upstream tree in place, once; see fix_pictures.py.
ssh "cd ~/$R && python3 fix_pictures.py upstream ${ORIG_ISO:-~/images/orig/TempleOS.ISO} | tail -1"
ssh "mkdir -p ~/$R/uefi"; command scp -q tools/uefi/efi.h tools/uefi/loader.c tools/uefi/tramp.S tools/uefi/build.sh $BH:$R/uefi/
ssh "cd ~/$R && rm -rf ovl && DIAG=$DIAG REV=$REV python3 kernel_overlay.py upstream ovl >/dev/null"
# CalicOS: the oracle ("God") features and the Bible come out (docs/TERMS_AUDIT.md, removal plan).
# Its changed files join the overlay; RemoveC/RemoveD put them in place after staging (step 3).
ssh "cd ~/$R && rm -rf rmout && python3 remove_features.py upstream rmout && cp rmout/* ovl/"
rm -rf "$OUT/ovl"; command scp -q -r $BH:$R/ovl "$OUT/ovl"
cp tools/Mk.HC "$OUT/ovl/"	#On the disc only: the build's step marker, see type_line
# CalicOS folder layout, step 2 (docs/FILE-LAYOUT.md): TempleOS's own folders move (Kernel to
# System/Kernel, Apps to Programs and Games...), every path to them rewritten. Applied in step 6.
ssh "cd ~/$R && rm -rf rt rnew && python3 remove_features.py upstream rt --tree >/dev/null && python3 relayout.py rt ovl rnew && rm -rf rt"
rm -rf "$OUT/rnew"; command scp -q -r $BH:$R/rnew "$OUT/rnew"

echo "== 2. one disc: overlay + desktop + drivers + network"
# The Manual (desktop reader and System/Help/Welcome.DD) is CalicOS's own, help/Welcome.DD
cp help/Welcome.DD "$OUT/Welcome.DD"; cp help/*.DD "$OUT/rnew/System/Help/"; for f in help/*.DD; do rm -f "$OUT/rnew/System/Help/$(basename $f).Z"; done	#CalicOS pages replace TempleOS ones (Start.DD: the terminal banner)
python tools/build_reader.py "$FONT" "$OUT/Welcome.DD" "$OUT/main.ISO" \
  --bold "$FONTB" --main-source . --extra "$OUT/ovl" --new "$OUT/rnew"
command scp -q "$OUT/main.ISO" $BH:$R/main.ISO

echo "== 3. restore build disk from baseline, boot, stage overlay"
ssh "cd ~/$R; VBoxManage controlvm TempleHP poweroff >/dev/null 2>&1; VBoxManage controlvm TempleStorage poweroff >/dev/null 2>&1; sleep 3
VBoxManage modifyvm TempleStorage --uart1 0x3F8 4 --uartmode1 file /tmp/ts-com1.log; rm -f /tmp/ts-com1.log
VBoxManage storageattach TempleStorage --storagectl IDE --port 0 --device 0 --medium none
VBoxManage closemedium disk vm/TempleStorage/system.vdi --delete >/dev/null 2>&1
VBoxManage convertfromraw baseline.raw vm/TempleStorage/system.vdi --format VDI >/dev/null
VBoxManage storageattach TempleStorage --storagectl IDE --port 0 --device 0 --type hdd --medium ~/$R/vm/TempleStorage/system.vdi
VBoxManage storageattach TempleStorage --storagectl IDE --port 1 --device 0 --type dvddrive --medium ~/$R/main.ISO
VBoxManage startvm TempleStorage --type headless >/dev/null; sleep 6
VBoxManage controlvm TempleStorage keyboardputstring 1; sleep 70
VBoxManage controlvm TempleStorage keyboardputstring n; sleep 2"
mk_load
printf '%s' 'DocClear;DskChg(84);#include "T:/StageC"' | type_line 6
printf '%s' '#include "T:/StageD"' | type_line 6
printf '%s' '#include "T:/RemoveC"' | type_line 10
printf '%s' '#include "T:/RemoveD"' | type_line 10

echo "== 4. install desktop, drivers, network on C and D"
for D in C D; do
  # The folder layout, docs/FILE-LAYOUT.md: System (code), etc (settings), Logs
  printf '%s' "CopyTree(\"T:/System\",\"$D:/System\");" | type_line 12
  printf '%s' "CopyTree(\"T:/etc\",\"$D:/etc\");DirMk(\"$D:/Logs\");" | type_line 4
done

[ "${STOP:-}" = 4 ] && { echo "stopped after step 4"; exit 0; }

echo "== 5. reboot: Adam compiles the new boot loaders at startup"
ssh "V=TempleStorage; VBoxManage controlvm \$V reset; sleep 6; VBoxManage controlvm \$V keyboardputstring 1; sleep 75
VBoxManage controlvm \$V keyboardputstring n; sleep 2"
mk_load

echo "== 6. folder layout step 2 on C and D, then kernels: C standard (graphics, all CPUs), D safe (text, 1 CPU); boot menu"
# The old folders go and the new ones come in. From here until the kernels are installed the VM
# must not restart: the kernel on the disk still looks for /Compiler, which is gone.
printf '%s' 'DocClear;#include "T:/RelayoutC"' | type_line 300
cp "$OUT/last.png" "$OUT/relayout-C.png"
printf '%s' 'DocClear;#include "T:/RelayoutD"' | type_line 300
cp "$OUT/last.png" "$OUT/relayout-D.png"
# The installer running in Adam was compiled from the old paths: each terminal loads the new
# one, made by relayout.py as RelayoutBootHDIns (see there why it can't be BootHDIns itself).
BOOTINS='#include \"T:/RelayoutBoot\"\n'
printf '%s' 'DocClear;CTask *st=User;XTalk(st,"'"$BOOTINS"'RelayoutBootHDIns(67);\n\nB\n0x20000\nC\np1\nTp2\n\n\n\nMk(@MK@);\n");' | type_line 100
cp "$OUT/last.png" "$OUT/kernel-C.png"
printf '%s' 'DocClear;CTask *st2=User;XTalk(st2,"'"$BOOTINS"'RelayoutBootHDIns(68);\n\nB\n0x20000\nC\np1\nTp2\n\n\nTextMode\nNoMP\n\nMk(@MK@);\n");' | type_line 100
cp "$OUT/last.png" "$OUT/kernel-D.png"
printf '%s' 'DocClear;BootMHDIns(67);' | type_line 10
cp "$OUT/last.png" "$OUT/menu-ins.png"
for D in C D; do
  printf '%s' "Copy(\"T:/Home/Once.HC\",\"$D:/Home/Once.HC.Z\");" | type_line 4
done

echo "== 6b. boot each menu option"
for o in 1 2 3; do
  ssh "V=TempleStorage; VBoxManage controlvm \$V reset; sleep 6; VBoxManage controlvm \$V screenshotpng /tmp/menu.png; VBoxManage controlvm \$V keyboardputstring $o; sleep 90; VBoxManage controlvm \$V screenshotpng /tmp/opt$o.png"
  command scp -q $BH:/tmp/opt$o.png "$OUT/option$o.png"
done
command scp -q $BH:/tmp/menu.png "$OUT/menu.png"
cp "$OUT/option1.png" "$OUT/desktop.png"

echo "== 7. export image"
command scp -q tools/uefi/add-esp.sh $BH:$R/uefi/
ssh "cd ~/$R; VBoxManage controlvm TempleStorage poweroff >/dev/null 2>&1; sleep 3; rm -f img.raw
VBoxManage clonemedium disk vm/TempleStorage/system.vdi ~/$R/img.raw --format RAW >/dev/null 2>&1
# UEFI boot: EFI/BOOT/BOOTX64.EFI on partition C (LBA 63)
sh uefi/build.sh >/dev/null; sudo mkdir -p /mnt/u; sudo mount -o loop,offset=32256 img.raw /mnt/u
sudo mkdir -p /mnt/u/EFI/BOOT; sudo cp uefi/BOOTX64.EFI /mnt/u/EFI/BOOT/; sudo umount /mnt/u
sh uefi/add-esp.sh img.raw uefi/BOOTX64.EFI >/dev/null	# EFI System Partition for the HP's NVMe
sha256sum img.raw" | tee "$OUT/templeos-$REV.sha256"

echo "== 7b. check the image: the typed steps above have fixed waits and no answers, so look"
# A slow VM makes a typed line land in the wrong place without any error. Here every file the
# steps should have made must exist and not be empty, on C and on D, or the build stops.
ssh "cd ~/$R; sudo mkdir -p /mnt/chk; miss=
dstart=\$(sfdisk -d img.raw | sed -n 's/^img.raw2 *: *start= *\\([0-9]*\\).*/\\1/p')
for P in C:63 D:\$dstart; do
  L=\${P%%:*}; O=\${P#*:}
  sudo mount -o loop,ro,offset=\$((O*512)) img.raw /mnt/chk || { echo \"cannot mount \$L\"; exit 1; }
  for f in Kernel.BIN.C Home/Once.HC.Z System/StartUp/Once.HC System/StartUp/NetBoot.HC System/StartUp/BootLog.HC \\
	System/Desktop/Classic.HC System/Drivers/MakeDrivers.HC System/Network/MakeNet.HC \\
	System/Settings/MakeSettings.HC System/Network/Ssh/MakeSsh.HC etc/ssh/Keys.HC; do
    [ -s /mnt/chk/\$f ] || miss=\"\$miss \$L:/\$f\"
  done
  grep -q KREV-$REV /mnt/chk/Kernel.BIN.C || miss=\"\$miss \$L:/Kernel.BIN.C(not built from $REV: compile failed?)\"
  for f in Adam/God Misc/Bible.TXT.Z Doc/God.DD.Z System/Adam/God System/Help/God.DD.Z Kernel Compiler Adam Doc Apps Demo Misc; do [ -e /mnt/chk/\$f ] && miss=\"\$miss \$L:/\$f(should be gone)\"; done
  for f in System/Kernel/Kernel.PRJ.Z System/Compiler/Compiler.BIN.Z System/Adam/MakeAdam.HC.Z System/Help/HelpIndex.DD.Z Games/KeepAway Programs/CalicoMusic StartOS.HC.Z System/Ring3; do [ -e /mnt/chk/\$f ] || miss=\"\$miss \$L:/\$f(layout step 2)\"; done
  [ \$L = C ] && for f in 0000Boot/BootMHD2.BIN.C EFI/BOOT/BOOTX64.EFI; do [ -s /mnt/chk/\$f ] || miss=\"\$miss C:/\$f\"; done
  sudo umount /mnt/chk
done
[ -z \"\$miss\" ] || { echo \"MISSING FROM IMAGE:\$miss\"; exit 1; }
echo 'image contents ok'"

echo "== 8. boot test in TempleHP (no IDE, SATA + NVMe like the HP)"
ssh "cd ~/$R; V=TempleHP; VBoxManage storageattach \$V --storagectl SATA --port 0 --device 0 --medium none
VBoxManage closemedium disk vm/TempleHP/key.vdi --delete >/dev/null 2>&1
VBoxManage convertfromraw img.raw vm/TempleHP/key.vdi --format VDI >/dev/null
VBoxManage storageattach \$V --storagectl SATA --port 0 --device 0 --type hdd --medium ~/$R/vm/TempleHP/key.vdi
# The NVMe disk becomes C (as on the HP), so it gets the new system too: an old one there
# stopped this test at \"File not found: System\" after the folder layout changed.
VBoxManage storageattach \$V --storagectl NVMe --port 0 --device 0 --medium none
VBoxManage closemedium disk vm/TempleHP/nvme.vdi --delete >/dev/null 2>&1
VBoxManage convertfromraw img.raw vm/TempleHP/nvme.vdi --format VDI >/dev/null
VBoxManage storageattach \$V --storagectl NVMe --port 0 --device 0 --type hdd --medium ~/$R/vm/TempleHP/nvme.vdi
VBoxManage startvm \$V --type headless >/dev/null; sleep 6; VBoxManage controlvm \$V keyboardputstring 1; sleep 75
VBoxManage controlvm \$V screenshotpng /tmp/hp.png; VBoxManage controlvm \$V poweroff" >/dev/null 2>&1
command scp -q $BH:/tmp/hp.png "$OUT/templehp.png"

echo "== 9. download"
ssh "cd ~/$R && gzip -1 -c img.raw" | python -c "import gzip,shutil,sys;shutil.copyfileobj(gzip.GzipFile(fileobj=sys.stdin.buffer),open(sys.argv[1],'wb'),16<<20)" "$OUT/templeos-$REV.raw"
python -c "import hashlib,sys;h=hashlib.sha256();f=open(sys.argv[1],'rb');[h.update(b) for b in iter(lambda:f.read(16<<20),b'')];print(h.hexdigest())" "$OUT/templeos-$REV.raw"
echo "== done: $OUT/templeos-$REV.raw  (check kernel-C/D.png, desktop.png, templehp.png)"

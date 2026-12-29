#!/bin/sh
# Add an EFI System Partition (type 0xEF, 32 MB, FAT16) to a CalicOS image, after its last
# partition, as MBR entry 3. It holds \EFI\BOOT\BOOTX64.EFI and a copy of \Kernel.BIN.C from
# partition C, because the loader loads the kernel from its own volume. CalicOS ignores type
# 0xEF, so C and D stay as they are. HP firmware boots an internal disk only from such a
# partition. Run on the ThinkStation:  sh add-esp.sh IMAGE BOOTX64.EFI
set -eu
IMG=$1; EFI=$2
python3 - "$IMG" <<'EOF'
import struct, sys
f = open(sys.argv[1], 'r+b'); mbr = bytearray(f.read(512))
assert mbr[510:512] == b'\x55\xaa'
ents = [struct.unpack_from('<BBBBBBBBII', mbr, 446 + 16 * i) for i in range(4)]
if any(e[4] == 0xEF for e in ents):
    sys.exit('already has an EFI partition')
assert ents[2][4] == 0 and ents[3][4] == 0, 'entry 3 or 4 in use'
end = max(e[8] + e[9] for e in ents if e[4])
start = (end + 2047) // 2048 * 2048          # 1 MiB aligned
size = 65536                                  # 32 MiB: room for FAT16
struct.pack_into('<BBBBBBBBII', mbr, 446 + 32, 0, 0xFE, 0xFF, 0xFF, 0xEF, 0xFE, 0xFF, 0xFF, start, size)
f.seek(0); f.write(mbr)
f.truncate(max(f.seek(0, 2), (start + size) * 512)); f.close()
print(start, size)
EOF
set -- $(python3 -c "
import struct,sys;m=open('$IMG','rb').read(512);e=struct.unpack_from('<BBBBBBBBII',m,446+32);print(e[8],e[9])")
START=$1; SIZE=$2
dd if=/dev/zero of="$IMG" bs=512 seek="$START" count="$SIZE" conv=notrunc status=none
K=$(mktemp)
sudo mkdir -p /mnt/esp /mnt/espc
sudo mount -o ro,loop,offset=32256 "$IMG" /mnt/espc	#Kernel out first: Linux refuses
sudo cp /mnt/espc/Kernel.BIN.C "$K"			#overlapping loop devices of one file
sudo umount /mnt/espc
L=$(sudo losetup -f --show -o $((START*512)) --sizelimit $((SIZE*512)) "$IMG")
sudo mkfs.vfat -F 16 -n TEMPLEEFI "$L" >/dev/null
sudo mount "$L" /mnt/esp
sudo mkdir -p /mnt/esp/EFI/BOOT
sudo cp "$EFI" /mnt/esp/EFI/BOOT/BOOTX64.EFI
sudo cp "$K" /mnt/esp/Kernel.BIN.C
sudo umount /mnt/esp; sudo losetup -d "$L"; rm -f "$K"
echo "EFI partition at block $START, $SIZE blocks"

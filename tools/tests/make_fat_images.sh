#!/usr/bin/env bash
# Usage: tools/tests/make_fat_images.sh NEW_DIRECTORY
# Requires dosfstools, mtools and Python 3. Only creates regular files.
set -euo pipefail
mkdir -- "${1:?supply a new output directory}"
cd -- "$1"
printf 'hello from mtools\r\n' > hello.txt
python3 - <<'PY'
from pathlib import Path
Path("chain.bin").write_bytes(bytes(range(256)) * 1600)
PY
for bits in 12 16; do
    size=1440
    if [[ $bits == 16 ]]; then size=32768; fi
    img=fat$bits.img
    mkfs.fat -F "$bits" -n "TEST$bits" -C "$img" "$size"
    # The label and fourteen short names leave slot 15 for the first LFN.
    for i in {01..14}; do
        mcopy -i "$img" hello.txt "::F$i.TXT"
    done
    mcopy -i "$img" hello.txt '::Long Name Across Sectors.txt'
    mcopy -i "$img" hello.txt ::hello.txt
    mmd -i "$img" ::subdir
    mcopy -i "$img" chain.bin ::subdir/chain.bin
    fsck.fat -n "$img"
done
python3 - <<'PY'
from pathlib import Path
import struct

mbr = bytearray(512)
mbr[510:] = b'\x55\xaa'
start = 2048
with open("fat-mbr.img", "xb") as disk:
    for index, kind in enumerate((1, 4, 6, 14)):
        data = bytearray(Path("fat12.img" if kind == 1 else "fat16.img").read_bytes())
        if kind == 4:
            # Use a <32 MiB FAT16 partition for the original 0x04 ID.
            del data[16 * 1024 * 1024:]
            struct.pack_into("<H", data, 19, len(data) // 512)
            struct.pack_into("<I", data, 32, 0)
        struct.pack_into("<I", data, 28, start)
        count = len(data) // 512
        struct.pack_into("<4xB3xII", mbr, 446 + index * 16, kind, start, count)
        disk.seek(start * 512)
        disk.write(data)
        start += (count + 2047) // 2048 * 2048
    disk.seek(0)
    disk.write(mbr)
PY

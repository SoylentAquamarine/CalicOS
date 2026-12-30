#!/usr/bin/env bash
set -euo pipefail
out=$(mktemp -d "${TMPDIR:-/tmp}/calicos-ext.XXXXXXXX")
tree=$out/tree
mkdir -p "$tree/one/two/three/four" "$tree/index"
printf 'CalicOS ext test\n' > "$tree/hello.txt"
cp "$tree/hello.txt" "$tree/one/two/three/four/a-long-filename-beyond-the-native-directory-entry-limit.txt"
ln -s hello.txt "$tree/link"
ln -s one/two/three/four/a-long-filename-beyond-the-native-directory-entry-limit.txt "$tree/long-link"
for i in {1..400}; do echo "$i" > "$tree/index/item$i"; done
python3 - "$tree" <<'PY'
import sys
from pathlib import Path
root = Path(sys.argv[1])
with (root/'big.bin').open('wb') as f:
    for i in range(8192):
        f.write(i.to_bytes(4, 'little') * 256)
with (root/'sparse.bin').open('wb') as f:
    for i in range(12):
        f.seek(i * 16384)
        f.write(b'x')
    f.seek(2**32)
    f.write(b'end')
PY
for fs in ext2 ext3 ext4; do
    bs=1024
    if [[ $fs == ext4 ]]; then bs=4096; fi
    img=$out/$fs.img
    truncate -s 64M "$img"
    mke2fs -q -t "$fs" -b "$bs" -g 4096 -N 1024 -d "$tree" "$img"
    e2fsck -fyD "$img" > "$out/$fs.log" || [[ $? == 1 ]]
    python3 "$(dirname "$0")/ext_reference.py" "$img" "$tree" > "$out/$fs.list"
done
python3 "$(dirname "$0")/ext_partitions.py" "$out"
echo "$out"

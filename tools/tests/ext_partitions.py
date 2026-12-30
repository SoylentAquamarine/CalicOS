"""Wrap make_ext_images.sh fixtures for NVMe, USB and AHCI boot tests."""
import shutil
import struct
import subprocess
import sys
from pathlib import Path
from uuid import UUID

LINUX = UUID("0fc63daf-8483-4772-8e79-3d69d8477de4").bytes_le
SECTOR = 512


def candidates(data, sectors):
    """Reference scan of sector zero and the first five GPT sectors."""
    if data[510:512] != b'\x55\xaa':
        return [(0, sectors)]
    parts = []
    for i in range(4):
        kind, start, size = struct.unpack_from('<B3xII', data, 450 + 16*i)
        if kind == 0x83 and start and size >= 4 and start + size <= sectors:
            parts.append((start, size))
    if parts or data[450] != 0xee or data[512:520] != b'EFI PART':
        return parts
    table, count, width = struct.unpack_from('<QII', data, 512 + 72)
    if table == 2 and width == 128:
        for i in range(min(count, 16)):
            guid, first, last = struct.unpack_from('<16s16xQQ', data, 1024 + i*128)
            if guid == LINUX and 0 < first <= last - 3 and last < sectors:
                parts.append((first, last - first + 1))
    return parts


def make(root, gpt):
    source = root / ('ext4.img' if gpt else 'ext3.img')
    disk = root / ('gpt.img' if gpt else 'mbr.img')
    size = source.stat().st_size // SECTOR
    start = 4096
    fat = start + size
    sectors = fat + 131072
    if gpt:
        layout = f'label: gpt\n16 : start={start}, size={size}, type={UUID(bytes_le=LINUX)}\n'
    else:
        # Blank Linux partition fails ExtInit. FAT32 after ext must get a letter first.
        layout = (f'label: dos\n2048,2048,83\n{start},{size},83\n{fat},131072,c\n')
    with disk.open('xb') as f:
        f.truncate(sectors * SECTOR)
    subprocess.run(['sfdisk', '--quiet', str(disk)], input=layout, text=True, check=True)
    if not gpt:
        subprocess.run(['mkfs.fat', '-F', '32', '--offset', str(fat), str(disk)],
                       stdout=subprocess.DEVNULL, check=True)
    with disk.open('r+b') as f, source.open('rb') as src:
        assert candidates(src.read(3072), size) == [(0, size)]
        src.seek(0)
        f.seek(start * SECTOR)
        shutil.copyfileobj(src, f)
        f.seek(0)
        data = bytearray(f.read(3072))
        parts = candidates(data, sectors)
        assert parts == ([] if gpt else [(2048, 2048)]) + [(start, size)]
        for offset, length in parts:
            f.seek(offset * SECTOR + 1024 + 56)
            assert (f.read(2) == b'\x53\xef') == (offset == start)
        if gpt:
            for pos, value in [(512, 0), (512+72, 3), (512+80, 15),
                               (512+84, 64), (1024+15*128, 0)]:
                bad = data.copy()
                bad[pos] = value
                assert not candidates(bad, sectors)
            struct.pack_into('<Q', data, 1024+15*128+40, sectors)
            assert not candidates(data, sectors)
        else:
            struct.pack_into('<I', data, 450+16+8, 0xffffffff)
            assert candidates(data, sectors) == [(2048, 2048)]


if __name__ == '__main__':
    for is_gpt in (False, True):
        make(Path(sys.argv[1]), is_gpt)

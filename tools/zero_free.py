#!/usr/bin/env python3
"""Fill what no file uses in an image's FAT partitions with zeros: free clusters, the end of each
file's last cluster, and the names of deleted files.

  python3 -I tools/zero_free.py IMAGE

What was deleted stays readable otherwise. The files themselves don't change."""
import struct
import sys


def tidy(f, start):
    f.seek(start * 512)
    b = f.read(512)
    size, spc, reserved, fats, roots = struct.unpack_from("<HBHBH", b, 11)
    if size != 512 or not spc or b[510:] != b"\x55\xaa":
        sys.exit(f"no FAT file system at sector {start}")
    fat_len = struct.unpack_from("<H", b, 22)[0] or struct.unpack_from("<I", b, 36)[0]
    total = struct.unpack_from("<H", b, 19)[0] or struct.unpack_from("<I", b, 32)[0]
    root_at = start + reserved + fats * fat_len
    data = root_at + (roots * 32 + 511) // 512
    count = (total - (data - start)) // spc
    f.seek((start + reserved) * 512)
    raw = f.read(fat_len * 512)
    if count >= 65525:
        fat = [x & 0xFFFFFFF for x in struct.unpack(f"<{len(raw) // 4}I", raw)]
        end = 0xFFFFFF8
    elif count >= 4085:
        fat = list(struct.unpack(f"<{len(raw) // 2}H", raw))
        end = 0xFFF8
    else:
        sys.exit("FAT12 is not supported")
    unit = spc * 512

    def where(c):
        return data * 512 + (c - 2) * unit

    def chain(c):
        seen = set()
        while 2 <= c < end:
            if c in seen or c >= count + 2:
                sys.exit(f"damaged file system at sector {start}")
            seen.add(c)
            yield c
            c = fat[c]

    freed = names = 0
    for c in range(2, count + 2):
        if not fat[c]:
            f.seek(where(c))
            if any(f.read(unit)):
                f.seek(where(c))
                f.write(bytes(unit))
                freed += 1
    first = struct.unpack_from("<I", b, 44)[0] if count >= 65525 else 0
    todo = [[(where(c), unit) for c in chain(first)] if first else [(root_at * 512, roots * 32)]]
    while todo:
        done = False
        for at, length in todo.pop():
            f.seek(at)
            block = bytearray(f.read(length))
            old = bytes(block)
            for i in range(0, length, 32):
                e = block[i:i + 32]
                if done or not e[0]:
                    done = True         # Nothing counts after the first empty entry
                    block[i:i + 32] = bytes(32)
                elif e[0] == 0xE5:
                    block[i:i + 32] = b"\xe5" + bytes(31)
                elif e[11] != 0x0F and not e[11] & 8 and e[0] != 0x2E:
                    c = struct.unpack_from("<H", e, 26)[0]
                    if count >= 65525:
                        c |= struct.unpack_from("<H", e, 20)[0] << 16
                    n = struct.unpack_from("<I", e, 28)[0]
                    if e[11] & 16:
                        todo.append([(where(x), unit) for x in chain(c)])
                    elif c:
                        for k, x in enumerate(chain(c)):
                            used = min(unit, max(0, n - k * unit))
                            if used < unit:
                                f.seek(where(x) + used)
                                f.write(bytes(unit - used))
            if bytes(block) != old:
                f.seek(at)
                f.write(block)
                names += 1
    return freed, names


def main():
    with open(sys.argv[1], "r+b") as f:
        mbr = f.read(512)
        for i in range(4):
            kind, start = mbr[446 + 16 * i + 4], struct.unpack_from("<I", mbr, 446 + 16 * i + 8)[0]
            if kind:
                freed, names = tidy(f, start)
                print(f"   partition {i + 1}: {freed} old clusters and {names} folder blocks cleaned")


if __name__ == "__main__":
    main()

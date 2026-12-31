#!/usr/bin/env python3
"""Fill what no file uses in an image's FAT partitions with zeros: free clusters, the end of each
file's last cluster, and the names of deleted files.

  python3 -I tools/zero_free.py IMAGE

What was deleted stays readable otherwise. The files themselves don't change. Everything is checked
before the first write: a file system with any fault is refused and stays as it is."""
import struct
import sys


def bad(start, why):
    sys.exit(f"file system at sector {start}: {why}. Nothing in it was changed.")


def plan(f, start, length):
    """Check the whole file system. Gives what to clear: (place, number of bytes), and folder blocks to rewrite."""
    f.seek(start * 512)
    b = f.read(512)
    if len(b) < 512 or b[510:] != b"\x55\xaa":
        bad(start, "no FAT file system")
    size, spc, reserved, fats, roots = struct.unpack_from("<HBHBH", b, 11)
    if size != 512 or not spc or not reserved or fats not in (1, 2):
        bad(start, "a kind this tool doesn't know")
    short, long = struct.unpack_from("<H", b, 22)[0], struct.unpack_from("<I", b, 36)[0]
    wide = not short
    fat_len = short or long
    total = struct.unpack_from("<H", b, 19)[0] or struct.unpack_from("<I", b, 32)[0]
    root_at = start + reserved + fats * fat_len
    data = root_at + (roots * 32 + 511) // 512
    count = (total - (data - start)) // spc
    if total > length:
        bad(start, "longer than its partition")
    if wide != (count >= 65525) or count < 4085 or wide == bool(roots):
        bad(start, "FAT16 or FAT32? Its numbers disagree")
    if wide and struct.unpack_from("<H", b, 40)[0] & 0x80:
        bad(start, "its two tables aren't kept the same")
    width, form, end = (4, "I", 0xFFFFFF8) if wide else (2, "H", 0xFFF8)
    if fat_len * 512 < (count + 2) * width:
        bad(start, "its table is too short")
    f.seek((start + reserved) * 512)
    tables = [f.read(fat_len * 512)[:(count + 2) * width] for _ in range(fats)]
    fat = list(struct.unpack(f"<{count + 2}{form}", tables[0]))
    if wide:
        fat = [x & 0xFFFFFFF for x in fat]
    if any(t[2 * width:] != tables[0][2 * width:] for t in tables):
        bad(start, "its two tables differ")
    unit, owned = spc * 512, set()

    def where(c):
        return data * 512 + (c - 2) * unit

    def chain(c, what):
        out = []
        while c < end:
            if not 2 <= c < count + 2 or c in owned:
                bad(start, f"damaged chain in {what}")
            owned.add(c)
            out.append(c)
            c = fat[c]
        return out

    clear, blocks = [], []
    if wide:
        first = [(where(c), unit) for c in chain(struct.unpack_from("<I", b, 44)[0], "the root folder")]
    else:
        first = [(root_at * 512, roots * 32)]
    todo = [first]
    while todo:
        done = False
        for at, n in todo.pop():
            f.seek(at)
            old = f.read(n)
            block = bytearray(old)
            for i in range(0, n, 32):
                e = old[i:i + 32]
                if done or not e[0]:
                    done = True         # Nothing counts after the first empty entry
                    block[i:i + 32] = bytes(32)
                elif e[0] == 0xE5:
                    block[i:i + 32] = b"\xe5" + bytes(31)
                elif e[11] != 0x0F and not e[11] & 8 and e[0] != 0x2E:
                    name = e[:11].decode("latin-1")
                    c = struct.unpack_from("<H", e, 26)[0]
                    if wide:
                        c |= struct.unpack_from("<H", e, 20)[0] << 16
                    size = struct.unpack_from("<I", e, 28)[0]
                    if e[11] & 16:
                        todo.append([(where(x), unit) for x in chain(c, name)])
                        continue
                    used = chain(c, name) if c else []
                    if len(used) != (size + unit - 1) // unit:
                        bad(start, f"the size of {name} doesn't fit its chain")
                    if size % unit:
                        clear.append((where(used[-1]) + size % unit, unit - size % unit))
            if block != old:
                blocks.append((at, bytes(block)))
    lost = [c for c in range(2, count + 2) if fat[c] and c not in owned and fat[c] != (0xFFFFFF7 if wide else 0xFFF7)]
    if lost:
        bad(start, f"{len(lost)} clusters belong to no file")
    clear += [(where(c), unit) for c in range(2, count + 2) if not fat[c]]
    return clear, blocks


def tidy(f, clear, blocks):
    n = 0
    for at, length in clear:
        f.seek(at)
        if any(f.read(length)):
            f.seek(at)
            f.write(bytes(length))
            n += 1
    for at, block in blocks:
        f.seek(at)
        f.write(block)
    return n


def main():
    with open(sys.argv[1], "r+b") as f:
        mbr = f.read(512)
        end = f.seek(0, 2) // 512
        todo = []
        for i in range(4):
            start, length = struct.unpack_from("<II", mbr, 446 + 16 * i + 8)
            if mbr[446 + 16 * i + 4]:
                if start + length > end or any(start < a + b and a < start + length for _, a, b, _ in todo):
                    sys.exit(f"partition {i + 1} overlaps or ends outside of the image. Nothing was changed.")
                todo.append((i + 1, start, length, plan(f, start, length)))
        for number, _, _, (clear, blocks) in todo:
            print(f"   partition {number}: {tidy(f, clear, blocks)} old pieces and {len(blocks)} folder blocks cleaned")


if __name__ == "__main__":
    main()

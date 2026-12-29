#!/usr/bin/env python3
"""Repair the pictures (sprites) in the TempleOS source copy we build from.

  fix_pictures.py UPSTREAM_DIR TempleOS.ISO

In the cia-foundation/TempleOS copy, 39 files that carry pictures after their text have bytes
missing in the picture data: TempleOS then can't find the pictures ("Bin Not Found") and
programs like Psalmody and most games fail. The original TempleOS 5.03 disc has them intact.
For each file whose picture data doesn't parse, or lacks a picture its text uses, this keeps
the file's text and takes the picture data from the same file on the disc. A file is changed
only if the result parses and has every picture its text uses. Running it again changes
nothing. Changed files are listed; files it can't repair are listed and left as they are.
"""
import re, struct, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import redsea_iso, redsea_extract  # noqa: E402


def split(d):
    i = d.find(b"\0")
    return (d, None) if i < 0 else (d[:i], d[i + 1:])


def pictures_ok(text, bins):
    nums, p = set(), 0
    while p + 16 <= len(bins):
        num, _flags, size, _use = struct.unpack_from("<IIII", bins, p)
        p += 16 + size
        if p > len(bins):
            return False
        nums.add(num)
    if p != len(bins):
        return False
    want = {int(x) for x in re.findall(rb"BI=(\d+)", text)}
    return want <= nums


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    up = Path(sys.argv[1])
    img = open(sys.argv[2], "rb").read()
    root = struct.unpack_from("<3xB4xqqqq", img, redsea_iso.START * redsea_iso.BLK)[3]
    disc = {name: (b, size) for name, attr, b, size in redsea_iso.walk(img, root)}
    fixed = failed = 0
    for f in sorted(list(up.rglob("*.HC")) + list(up.rglob("*.DD"))):
        text, bins = split(f.read_bytes())
        if bins is None or pictures_ok(text, bins):
            continue
        rel = f.relative_to(up).as_posix()
        good = None
        for name in (rel + ".Z", rel):
            if name in disc:
                b, size = disc[name]
                raw = img[b * redsea_iso.BLK:b * redsea_iso.BLK + size]
                good = redsea_extract.expand(raw) if name.endswith(".Z") else raw
                break
        if good is None:
            print(f"not on the disc: {rel}")
            failed += 1
            continue
        _, good_bins = split(good)
        if good_bins is None or not pictures_ok(text, good_bins):
            print(f"disc copy doesn't fit: {rel}")
            failed += 1
            continue
        f.write_bytes(text + b"\0" + good_bins)
        print(f"repaired: {rel}")
        fixed += 1
    print(f"{fixed} repaired, {failed} not repaired")


if __name__ == "__main__":
    main()

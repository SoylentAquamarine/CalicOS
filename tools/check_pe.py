#!/usr/bin/env python3
"""Validate Calico C M1 PE32+ EFI images without executing guest code."""
import argparse
from pathlib import Path
import re
import struct


def require(ok, message):
    if not ok:
        raise ValueError(message)


def align(n, unit):
    return (n + unit - 1) & -unit


def check(data, hello=False):
    def read(fmt, offset):
        return struct.unpack_from("<" + fmt, data, offset)

    pe, = read("I", 60)
    require(data[:2] == b"MZ" and pe >= 64 and data[pe:pe+4] == b"PE\0\0",
            "invalid DOS or PE signature")
    require(read("HHIIIHH", pe+4) == (0x8664, 4, 0, 0, 0, 240, 0x22),
            "unexpected AMD64 COFF header")
    opt = pe + 24
    code, init, bss, entry, first, base, page, sector = read("5IQII", opt+4)
    size, headers = read("II", opt+56)
    require(read("H", opt) == (0x20b,) and read("H", opt+68) == (10,),
            "expected PE32+ EFI application")
    require((page, sector) == (4096, 512) and base % 65536 == 0 and
            base + size <= 1 << 64, "invalid alignment or image base")
    end = opt + 240 + 4*40
    require(headers == align(end, sector) and not any(data[end:headers]),
            "incorrect SizeOfHeaders or nonzero padding")
    require(read("I", opt+108) == (16,), "invalid directory count")
    for i in range(16):
        pair = read("II", opt+112+8*i)
        if i == 5:
            directory = pair
        else:
            require(pair == (0, 0), f"unexpected directory {i}")

    sections = []
    pos, rva = headers, align(headers, page)
    for i, (name, flags) in enumerate(((b".text", 0x60000020),
                                       (b".rdata", 0x40000040),
                                       (b".data", 0xc0000040),
                                       (b".reloc", 0x42000040))):
        label, vs, va, raw, off, extra, attr = read("8s4I12sI", opt+240+i*40)
        require(label == name.ljust(8, b"\0") and flags == attr and not any(extra),
                f"bad section header for {name!r}")
        require(va == rva and off == pos and vs and raw and raw % sector == 0
                and off+raw <= len(data), f"bad section extent for {name!r}")
        used = vs - (bss if i == 2 else 0)
        require(used > 0 and raw == align(used, sector)
                and not any(data[off+used:off+raw]), f"bad padding or size for {name!r}")
        sections.append((va, vs, off, used))
        pos += raw
        rva += align(vs, page)
    text, ro, rw, reloc = sections
    require(size == rva and pos == len(data) and size <= 128 << 20,
            "incorrect or excessive image/file size")
    require(first == text[0] <= entry < first+text[1] and code == ro[2]-text[2]
            and init == pos-ro[2] and bss, "invalid entry or size totals")
    require(directory == reloc[:2], "base relocation directory mismatch")

    image = bytearray(size)
    image[:headers] = data[:headers]
    for va, vs, off, used in sections:
        image[va:va+used] = data[off:off+used]
    sites = {}
    pages = set()
    cursor, length = directory
    limit = cursor + length
    while cursor < limit:
        block, span = struct.unpack_from("<II", image, cursor)
        require(block % page == 0 and block not in pages and span >= 12 and
                span % 4 == 0 and cursor+span <= limit, "invalid relocation block")
        pages.add(block)
        for p in range(cursor+8, cursor+span, 2):
            item, = struct.unpack_from("<H", image, p)
            if item == 0:
                require(p+2 == cursor+span, "misplaced ABSOLUTE padding")
            else:
                site = block + (item & 4095)
                require(item >> 12 == 10 and site+8 <= block+page and
                        any(v <= site <= v+u-8 for v, _, _, u in sections[:3]),
                        "invalid DIR64 site or type")
                target = struct.unpack_from("<Q", image, site)[0] - base
                require(any(v <= target < v+s for v, s, _, _ in sections[:3]),
                        "pointer outside project")
                require(site not in sites, "duplicate relocation")
                sites[site] = target
        cursor += span
    ordered = sorted(sites)
    require(sites and all(b-a >= 8 for a, b in zip(ordered, ordered[1:])),
            "missing or overlapping relocations")
    if hello:
        # The assembler can choose short or full immediates/displacements.
        stub = re.match(
            rb"\x48(?:\x83\xec\x28|\x81\xec\x28\0\0\0)"
            rb"\x48\x8b(?:\x4a\x40|\x8a\x40\0\0\0)"
            rb"\x48\x8b\x15(.{4})"
            rb"\x48?\xff(?:\x51\x08|\x91\x08\0\0\0)"
            rb"\x48(?:\x83\xc4\x28|\x81\xc4\x28\0\0\0)\xc3",
            image[entry:entry+40], re.DOTALL)
        require(stub and entry + stub.end(1) + struct.unpack("<i", stub[1])[0] == rw[0],
                "unexpected Hello stub or wrong RIP-relative pointer load")
        require(ordered == [rw[0]], "unexpected Hello relocation sites")
    for address in (0x200000, 0x140000000):
        loaded = image.copy()
        for site, target in sites.items():
            old, = struct.unpack_from("<Q", loaded, site)
            struct.pack_into("<Q", loaded, site, old + address - base)
            require(struct.unpack_from("<Q", loaded, site)[0] == address+target,
                    "rebase failed")
        require(not any(loaded[rw[0]+rw[3]:rw[0]+rw[1]]), "nonzero BSS")
        if hello:
            msg = "Hello CalicOS\r\n\0".encode("utf-16le")
            ptr = struct.unpack_from("<Q", loaded, rw[0])[0] - address
            require(ptr == ro[0] and loaded[ptr:ptr+len(msg)] == msg and
                    rw[3] == 8 and bss == 1024, "incorrect Hello pointer, text or BSS")
    return f"AMD64 EFI entry {entry:#x}, {len(sites)} DIR64, {bss} BSS bytes, both rebases OK"


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    parser.add_argument("--hello", action="store_true", help="also verify Hello.HC data")
    args = parser.parse_args()
    try:
        print(check(args.file.read_bytes(), args.hello))
    except (ValueError, struct.error, OSError) as error:
        parser.exit(1, f"{args.file}: {error}\n")

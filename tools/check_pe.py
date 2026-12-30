#!/usr/bin/env python3
"""Validate Calico C PE32+ EFI images without executing guest code."""
import argparse
from pathlib import Path
import re
import struct


def require(ok, message):
    if not ok:
        raise ValueError(message)


def align(n, unit):
    return (n + unit - 1) & -unit


def check_typed_hello(before, entry):
    """Decode the two indirect call frames and EFI_MAIN's native call."""
    start = bytes.fromhex("55 4889e5 4152 4153 4883e4f0 4881ec")
    end = bytes.fromhex("fc 488d65f0 415b 415a 5d c2")
    pos = 8  # EFI_MESSAGE
    for count in (5, 2):
        slots = count * 8
        expected = start + struct.pack("<I", align(max(32, slots), 16))
        for i, reg in enumerate(("4889c1", "4889c2", "4989c0", "4989c1",
                                 "4889842420000000")[:count]):
            expected += bytes.fromhex("488b85") + struct.pack("<I", 16 + 8*i)
            expected += bytes.fromhex(reg)
        expected += bytes.fromhex("fc ff95") + struct.pack("<I", 16 + slots)
        expected += end + struct.pack("<H", slots)
        require(before.startswith(expected, pos), f"bad {count}-argument adapter")
        pos += len(expected)
    require(pos == len(before), "unexpected data before EFI_MAIN")
    save = bytes.fromhex("fc 55 4889e5 53 57 56 4154 4155 4156 4157 "
                         "4881ec08020000 480fae0424 4881ec10000000 "
                         "4889c8 4889842400000000 4889d0 4889842408000000 e8")
    restore = bytes.fromhex("480fae0c24 4881c408020000 415f 415e 415d 415c "
                            "5e 5f 5b 5d fc c3")
    require(entry.startswith(save + struct.pack("<i", len(restore)) + restore),
            "invalid EFI_MAIN frame or native body offset")


def check_wide(image, text, ro, wide):
    """Each string must be in .rdata, two-byte aligned, zero-terminated and the target
    of a RIP-relative LEA in .text. Returns the addresses found."""
    code = bytes(image[text[0]:text[0]+text[1]])
    targets = {}
    for m in re.finditer(rb"(?=[\x48\x4c]\x8d[\x05\x0d\x15\x1d\x25\x2d\x35\x3d](.{4}))",
                         code, re.DOTALL):
        site = text[0] + m.start(1)
        targets[site + 4 + struct.unpack("<i", m[1])[0]] = site
    found = {}
    for string in wide:
        raw = (string + "\0").encode("utf-16le")
        require(len(raw) < 6 or raw not in code, f"{string!r} is in .text")
        at = [i for i in range(ro[0], ro[0]+ro[3]-len(raw)+1, 2)
              if image[i:i+len(raw)] == raw and i in targets]
        require(at, f"no LEA to an aligned {string!r} in .rdata")
        found[string] = at[0]
    return found


def check(data, hello=False, wide=()):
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
                # The 8 bytes may go on in the next page, but not in the next section.
                require(item >> 12 == 10 and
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
    if hello and image[entry] == 0xfc:
        check_typed_hello(image[first:entry], image[entry:ro[0]])
        require(sites.get(first) == rw[0] and sites.get(rw[0]) == ro[0],
                "bad Hello message indirection")
    elif hello:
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
    check_wide(image, text, ro, wide)
    for address in (0x200000, 0x240000000):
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
    crossing = sum(site % page > page - 8 for site in sites)
    return (f"AMD64 EFI entry {entry:#x}, {len(sites)} DIR64 ({crossing} across pages), "
            f"{bss} BSS bytes, both rebases OK")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    parser.add_argument("--hello", action="store_true", help="also verify Hello.HC data")
    parser.add_argument("--wide", action="append", default=[], metavar="TEXT",
                        help="require this L string in .rdata; Python escapes, repeatable")
    args = parser.parse_args()
    wide = [w.encode("ascii").decode("unicode_escape") for w in args.wide]
    try:
        print(check(args.file.read_bytes(), args.hello, wide))
    except (ValueError, struct.error, OSError) as error:
        parser.exit(1, f"{args.file}: {error}\n")

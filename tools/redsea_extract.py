#!/usr/bin/env python3
"""Copy files out of a TempleOS RedSea disc image, uncompressing .Z files.

  redsea_extract.py IMAGE.ISO OUT_DIR PATH...      (PATH as on the disc, e.g. Adam/AMouse.HC.Z)

The uncompressing follows Kernel/Compress.HC (ArcExpandBuf, ArcEntryGet, ArcCtrlNew): LZW with
7- or 8-bit symbols and codes up to 12 bits, reusing table entries that start no chain once the
table is full. Used to repair the files whose pictures are broken in the cia-foundation/TempleOS
copy we build from (see tools/fix_pictures.py).
"""
import struct, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import redsea_iso  # noqa: E402  (walk, START, BLK)

BITS_MAX = 12
CT_NONE, CT_7_BIT, CT_8_BIT = 1, 2, 3


def expand(arc: bytes) -> bytes:
    csize, esize, ctype = struct.unpack_from("<qqB", arc, 0)
    if ctype == CT_NONE:
        return arc[17:17 + esize]
    if ctype not in (CT_7_BIT, CT_8_BIT):
        raise ValueError(f"compression type {ctype}")
    min_bits = 7 if ctype == CT_7_BIT else 8
    mte = 1 << min_bits
    n = 1 << BITS_MAX
    basecode, ch, nxt = [0] * n, [0] * n, [None] * n
    head = [None] * n                    # c->hash: first entry whose prefix is this code
    st = dict(free_idx=mte, next_bits=min_bits + 1, free_limit=1 << (min_bits + 1),
              used=True, cur=None, next_e=None, cur_bits=0)

    def entry_get():
        if not st["used"]:
            return
        i = st["free_idx"]
        st["used"] = False
        st["cur"] = st["next_e"]
        st["cur_bits"] = st["next_bits"]
        if st["next_bits"] < BITS_MAX:
            st["next_e"] = i
            i += 1
            if i == st["free_limit"]:
                st["next_bits"] += 1
                st["free_limit"] = 1 << st["next_bits"]
        else:
            while True:
                i += 1
                if i == st["free_limit"]:
                    i = mte
                if head[i] is None:
                    break
            st["next_e"] = i
            b = basecode[i]              # take entry i out of its prefix's chain
            if head[b] == i:
                head[b] = nxt[i]
            else:
                p = head[b]
                while p is not None:
                    if nxt[p] == i:
                        nxt[p] = nxt[i]
                        break
                    p = nxt[p]
        st["free_idx"] = i

    entry_get()                          # ArcCtrlNew
    st["used"] = True

    src = arc + b"\0" * 8
    src_size = csize * 8
    pos = 17 * 8

    def bits(p, k):
        v = int.from_bytes(src[p >> 3:(p >> 3) + 4], "little")
        return (v >> (p & 7)) & ((1 << k) - 1)

    out = bytearray()
    k = st["next_bits"]
    last = bits(pos, k)
    pos += k
    out.append(last)
    entry_get()
    last_ch = last
    while len(out) < esize and pos + st["next_bits"] <= src_size:
        k = st["next_bits"]
        code0 = bits(pos, k)
        pos += k
        stack = []
        if st["cur"] == code0:
            stack.append(last_ch)
            code = last
        else:
            code = code0
        while code >= mte:
            stack.append(ch[code])
            code = basecode[code]
        stack.append(code)
        last_ch = code
        st["used"] = True
        t = st["cur"]
        basecode[t] = last
        ch[t] = last_ch
        nxt[t] = head[last]
        head[last] = t
        entry_get()
        out.extend(reversed(stack))
        last = code0
    return bytes(out[:esize])


def main():
    if len(sys.argv) < 4:
        sys.exit(__doc__)
    img = open(sys.argv[1], "rb").read()
    _, _, _, root, _ = struct.unpack_from("<3xB4xqqqq", img, redsea_iso.START * redsea_iso.BLK)
    files = {name: (b, size) for name, attr, b, size in redsea_iso.walk(img, root)}
    out = Path(sys.argv[2])
    for path in sys.argv[3:]:
        b, size = files[path]
        data = img[b * redsea_iso.BLK:b * redsea_iso.BLK + size]
        name = path
        if path.endswith(".Z"):
            data = expand(data)
            name = path[:-2]
        dest = out / name
        dest.parent.mkdir(parents=True, exist_ok=True)
        dest.write_bytes(data)
        print(f"{len(data):8} {name}")


if __name__ == "__main__":
    main()

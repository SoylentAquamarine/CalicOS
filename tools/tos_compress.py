#!/usr/bin/env python3
"""TempleOS file packing (.Z files), on the build computer.

  tos_compress.py pack IN OUT       pack IN as TempleOS's CompressBuf does
  tos_compress.py unpack IN OUT     unpack a .Z file

A port of Kernel/Compress.HC (CompressBuf, ArcCompressBuf, ArcEntryGet, ArcCtrlNew,
ArcFinishCompression): LZW with 7- or 8-bit symbols, codes up to 12 bits, and table entries
that start no chain reused once the table is full. The output is byte for byte what TempleOS
writes, checked against every packed file of a built image. Unpacking: redsea_extract.expand.
"""
import struct, sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from redsea_extract import expand  # noqa: E402,F401

BITS_MAX = 12
CT_NONE, CT_7_BIT, CT_8_BIT = 1, 2, 3
HEAD = 17                           # CArcCompress: I64 compressed_size, I64 expanded_size, U8 type


def compress(src: bytes) -> bytes:
    size = len(src)
    ctype = CT_8_BIT if any(b & 0x80 for b in src) else CT_7_BIT
    min_bits = 7 if ctype == CT_7_BIT else 8
    mte = 1 << min_bits
    n = 1 << BITS_MAX
    basecode, chs, nxt = [0] * n, [0] * n, [None] * n
    head = [None] * n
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
            b = basecode[i]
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

    entry_get()                     # ArcCtrlNew
    st["used"] = True

    dst_size = (size + HEAD) << 3
    acc = 0                         # output bits, as one big integer
    pos = HEAD << 3

    def put(v):
        nonlocal acc
        acc |= v << pos

    sp = 0
    ok = True
    if size:
        bc = src[sp]; sp += 1
        while sp < size and pos + st["cur_bits"] <= dst_size:
            entry_get()
            while True:
                if sp >= size:
                    break
                c = src[sp]; sp += 1
                t = head[bc]
                found = False
                while t is not None:
                    if chs[t] == c:
                        bc = t
                        found = True
                        break
                    t = nxt[t]
                if found:
                    continue
                put(bc)
                pos += st["cur_bits"]
                st["used"] = True
                t = st["cur"]
                basecode[t] = bc
                chs[t] = c
                nxt[t] = head[bc]
                head[bc] = t
                bc = c
                break
        # ArcFinishCompression
        if pos + st["cur_bits"] <= dst_size:
            put(bc)
            pos += st["next_bits"]
        else:
            ok = False
    else:
        ok = False
    if ok and sp == size:
        out_len = (pos + 7) >> 3
        body = acc.to_bytes(out_len + 8, "little")[:out_len]
        b = bytearray(body)
        struct.pack_into("<qqB", b, 0, out_len, size, ctype)
        return bytes(b)
    return struct.pack("<qqB", size + HEAD, size, CT_NONE) + src


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in ("pack", "unpack"):
        sys.exit(__doc__)
    data = Path(sys.argv[2]).read_bytes()
    Path(sys.argv[3]).write_bytes(compress(data) if sys.argv[1] == "pack" else expand(data))


if __name__ == "__main__":
    main()

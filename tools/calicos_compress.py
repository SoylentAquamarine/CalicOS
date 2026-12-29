#!/usr/bin/env python3
"""CalicOS file packing (.Z files), on the build computer.

  calicos_compress.py pack IN OUT       pack IN as CalicOS's CompressBuf does
  calicos_compress.py unpack IN OUT     unpack a .Z file

A port of Kernel/Compress.HC (CompressBuf, ArcCompressBuf, ArcEntryGet, ArcCtrlNew,
ArcFinishCompression): LZW with 7- or 8-bit symbols, codes up to 12 bits, and table entries
that start no chain reused once the table is full. The output is byte for byte what CalicOS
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
    ctype = CT_7_BIT if src.isascii() else CT_8_BIT
    first = 128 if ctype == CT_7_BIT else 256
    limit = 1 << BITS_MAX
    codes = {}                      # (prefix << 8 | byte) -> code
    keys = [None] * limit
    children = [0] * limit

    # ArcCtrlNew reserves the first slot. ArcEntryGet reserves another
    # before each phrase, so a recycled code is already gone during lookup.
    pending = first
    cursor = first + 1
    next_bits = first.bit_length()
    width = next_bits
    out = bytearray(HEAD)
    append = out.append
    acc = bits = 0
    sp = 1
    if size:
        prefix = src[0]
        while sp < size:
            slot = pending
            width = next_bits
            if width < BITS_MAX:
                pending = cursor
                cursor += 1
                if cursor == 1 << width:
                    next_bits += 1
            else:
                # At 12 bits CalicOS advances *before* testing a slot.
                while True:
                    cursor += 1
                    if cursor == limit:
                        cursor = first
                    if not children[cursor]:
                        break
                pending = cursor
                old = keys[pending]
                if old is not None:
                    del codes[old]
                    children[old >> 8] -= 1

            while sp < size:
                c = src[sp]
                sp += 1
                key = (prefix << 8) | c
                match = codes.get(key)
                if match is None:
                    break
                prefix = match
            else:
                break

            codes[key] = slot
            keys[slot] = key
            children[prefix] += 1
            acc |= prefix << bits
            bits += width
            while bits >= 8:
                append(acc & 255)
                acc >>= 8
                bits -= 8
            prefix = c
            if len(out) >= size + HEAD:
                break

        # ArcFinishCompression checks the current width but advances
        # by the next width, which can add a padding byte at a boundary.
        if (len(out) << 3) + bits + width <= (size + HEAD) << 3:
            acc |= prefix << bits
            for _ in range((bits + next_bits + 7) >> 3):
                append(acc & 255)
                acc >>= 8
            struct.pack_into("<qqB", out, 0, len(out), size, ctype)
            return bytes(out)
    return struct.pack("<qqB", size + HEAD, size, CT_NONE) + src


def main():
    if len(sys.argv) != 4 or sys.argv[1] not in ("pack", "unpack"):
        sys.exit(__doc__)
    data = Path(sys.argv[2]).read_bytes()
    Path(sys.argv[3]).write_bytes(compress(data) if sys.argv[1] == "pack" else expand(data))


if __name__ == "__main__":
    main()

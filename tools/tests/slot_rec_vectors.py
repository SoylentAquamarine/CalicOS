"""Cases for System/Boot/SlotRec.HC, worked out by slot_rec.py: python3 -m tools.tests.slot_rec_vectors OUT [COUNT]

SlotRecT.HC runs them inside CalicOS. Each case is 2048 bytes: left, right, then
serial, action, slot, build given (4 bytes each) and the build ID, and the answers:
choose, overwrite, boot, next worked (4 bytes each), and the next record at 1536.
"""
import random
import sys
from pathlib import Path
from struct import pack
from tools.tests import slot_rec as s


def cases(count, seed=1):
    rng = random.Random(seed)
    serial = 0xFEDCBA98
    pair = [s.ZERO, s.ZERO]
    for n in range(count):
        if not rng.randrange(40):
            pair, serial = [s.ZERO, s.ZERO], rng.getrandbits(32)
        shown = list(pair)
        kind = rng.randrange(6)
        side = rng.randrange(2)
        if kind == 0:  # one bit wrong
            b = bytearray(shown[side])
            b[rng.randrange(512)] ^= 1 << rng.randrange(8)
            shown[side] = bytes(b)
        elif kind == 1:  # a write cut short
            cut = rng.randrange(513)
            shown[side] = shown[1-side][:cut] + shown[side][cut:]
        elif kind == 2:  # any fields, good checksum
            b = bytearray(shown[side])
            pos = rng.choice([0, 4, 8, 15, 16, 20, 21, 22, 23, 24, 28, 44, 60, 507])
            b[pos] = rng.choice([0, 1, 2, 3, 0x7F, 0x80, 0xFF])
            if not rng.randrange(4):
                b[8:16] = pack("<Q", rng.choice([2**63-1, 2**63, 2**64-4, 2**64-3, 2**64-2, 2**64-1]))
            b[508:] = pack("<I", s.crc32(b[:508]))
            shown[side] = bytes(b)
        action = rng.randrange(1, 8)
        slot, build = s.NONE, None
        if action in (s.INIT, s.WANT):
            slot = s.A if action == s.INIT else rng.choice([s.A, s.B])
            build = bytes(rng.getrandbits(8) for _ in range(16))
        if not rng.randrange(20):
            slot = rng.randrange(4)
        out = s.next_record(shown, serial, action, slot, build)
        yield b"".join([shown[0], shown[1], pack("<4I", serial, action, slot, build is not None),
                        (build or bytes(16)),
                        pack("<4I", s.choose(shown, serial), s.overwrite(shown, serial),
                             s.boot(shown, serial), out is not None)]).ljust(1536, b"\0") + (
                                 out or bytes(512))
        if kind > 2 and out:
            pair[s.overwrite(pair, serial)] = out


if __name__ == "__main__":
    data = list(cases(int(sys.argv[2]) if len(sys.argv) > 2 else 3000))
    Path(sys.argv[1]).write_bytes(b"".join(data))
    print(len(data), "cases,", sum(d[1068] for d in data), "with a next record")

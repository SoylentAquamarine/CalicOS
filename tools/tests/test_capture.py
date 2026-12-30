"""Run with unittest, or pass an exported CalicOS .pcap to check it."""
from pathlib import Path
import struct
import sys
import unittest


def check_capture(data, most=128):
    """most: the ring holds 128 frames, the Packet Viewer saves up to 512."""
    header = struct.pack("<IHHIIII", 0xA1B2C3D4, 2, 4, 0, 0, 2048, 1)
    if not data.startswith(header):
        raise ValueError("unexpected PCAP header")
    pos, count, previous = 24, 0, (0, 0)
    while pos < len(data):
        if count >= most or len(data) - pos < 16:
            raise ValueError("invalid record count or short record header")
        sec, us, size, wire = struct.unpack_from("<IIII", data, pos)
        pos += 16
        if us >= 1000000 or (sec, us) < previous:
            raise ValueError("invalid timestamp or ring order")
        if not 0 < size <= 2048 or size != wire or pos + size > len(data):
            raise ValueError("bad frame length")
        previous = sec, us
        pos += size
        count += 1
    return count


class CaptureTest(unittest.TestCase):
    header = bytes.fromhex("d4c3b2a1 02000400 00000000 00000000 00080000 01000000")

    def test_limits(self):
        record = struct.pack("<IIII", 1, 999999, 15, 15) + bytes(15)
        for n in (0, 1, 128):
            self.assertEqual(check_capture(self.header + record * n), n)
        for tail in (record * 129, record[:-1], record[:8],
                     record + struct.pack("<IIII", 1, 0, 1, 1) + b"x",
                     struct.pack("<IIII", 1, 1000000, 1, 1) + b"x",
                     struct.pack("<IIII", 1, 0, 1, 2) + b"x"):
            with self.assertRaises(ValueError):
                check_capture(self.header + tail)
        with self.assertRaises(ValueError):
            check_capture(self.header[::-1])


if __name__ == "__main__":
    if len(sys.argv) == 2 and not sys.argv[1].startswith("-"):
        print(check_capture(Path(sys.argv[1]).read_bytes(), 512), "frames")
    else:
        unittest.main()

"""The --wide check of tools/check_pe.py, on synthetic sections."""
import unittest

from tools.check_pe import check_wide

TEXT, RO = (4096, 4096), (8192, 4096, 0, 4096)


def image(string, at=8200, lea=b"\x48\x8d\x0d", target=None):
    buf = bytearray(12288)
    raw = (string + "\0").encode("utf-16le")
    buf[at:at+len(raw)] = raw
    buf[4100:4103] = lea
    buf[4103:4107] = ((target or at) - 4107).to_bytes(4, "little", signed=True)
    return buf


class Wide(unittest.TestCase):
    def test_good(self):
        for lea in (b"\x48\x8d\x05", b"\x4c\x8d\x05", b"\x48\x8d\x35"):
            for s in ("", "Hello\r\n", "a\0b", "\u00e9\U0001f600"):
                self.assertEqual(check_wide(image(s, lea=lea), TEXT, RO, [s]), {s: 8200})

    def test_bad(self):
        cases = {"odd address": image("Hello", 8201), "wrong target": image("Hello", target=8202),
                 "in .text": image("Hello", 4200), "other text": image("Help"),
                 "no terminator": image("Hello!"), "MOV, not LEA": image("Hello", lea=b"\x48\x8b\x0d"),
                 "high part first": image("Hello".encode("utf-16be").decode("utf-16le"))}
        for name, buf in cases.items():
            with self.subTest(name), self.assertRaises(ValueError):
                check_wide(buf, TEXT, RO, ["Hello"])


if __name__ == "__main__":
    unittest.main()

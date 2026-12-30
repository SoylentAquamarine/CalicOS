"""Independent byte fixtures for the typed Hello PE checker."""
import unittest

from tools.check_pe import check_typed_hello


def outbound(count):
    code = bytearray.fromhex("55 4889e5 4152 4153 4883e4f0 4881ec")
    code += (48 if count == 5 else 32).to_bytes(4, "little")
    code += bytes.fromhex("488b8510000000 4889c1 488b8518000000 4889c2")
    if count == 5:
        code += bytes.fromhex("488b8520000000 4989c0 488b8528000000 4989c1 "
                              "488b8530000000 4889842420000000")
    code += bytes.fromhex("fc ff95") + (16 + 8*count).to_bytes(4, "little")
    code += bytes.fromhex("fc 488d65f0 415b 415a 5d c2") + bytes([8*count, 0])
    return code


class Frames(unittest.TestCase):
    def test_layout(self):
        calls = bytearray(8) + outbound(5) + outbound(2)
        main = bytearray.fromhex(
            "fc554889e55357564154415541564157 4881ec08020000 480fae0424 "
            "4881ec10000000 4889c84889842400000000 4889d04889842408000000 "
            "e81a000000 480fae0c24 4881c408020000 415f415e415d415c 5e5f5b5dfcc3")
        check_typed_hello(calls, main)
        for buf in (calls, main):
            for i in range(8 if buf is calls else 0, len(buf)):
                with self.subTest(offset=i):
                    buf[i] ^= 1
                    with self.assertRaises(ValueError):
                        check_typed_hello(calls, main)
                    buf[i] ^= 1

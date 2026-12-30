"""Host reference for NetIDS.HC. No guest compiler or live network needed."""
from ipaddress import IPv4Address
from pathlib import Path
import re
import struct
import unittest

ROOT = Path(__file__).resolve().parents[2]
PROTOCOLS = {"tcp": 6, "udp": 17, "icmp": 1, "any": None}


def rules(text):
    if len(text.encode()) > 4096 or "\0" in text:
        raise ValueError
    result = []
    for line in text.split("\n"):
        line = line.removesuffix("\r")
        if len(line.encode()) > 160 or "\r" in line:
            raise ValueError
        line = line.lstrip(" \t")
        if line and not line.startswith("#"):
            proto, src, sp, dst, dp, content, msg = re.split("[ \t]+", line, maxsplit=6)
            if proto not in PROTOCOLS or len(result) == 16:
                raise ValueError
            if not re.fullmatch(r"[ -~]{1,64}", msg) or "$" in msg:
                raise ValueError
            if proto == "icmp" and (sp != "any" or dp != "any"):
                raise ValueError
            for addr in (src, dst):
                if addr != "any" and not int(IPv4Address(addr)):
                    raise ValueError
            for port in (sp, dp):
                if port != "any" and (not re.fullmatch("[1-9][0-9]*", port)
                                      or int(port) > 65535):
                    raise ValueError
            if content != "-" and not re.fullmatch("([a-fA-F0-9]{2}){1,32}", content):
                raise ValueError
            result.append((PROTOCOLS[proto], (src, sp, dst, dp),
                           b"" if content == "-" else bytes.fromhex(content), msg))
    return result


def checksum(data):
    data += bytes(len(data) % 2)
    total = sum(x for x, in struct.iter_unpack("!H", data))
    while total >> 16:
        total = (total >> 16) + (total & 65535)
    return struct.pack("!H", total ^ 65535)


def frame(proto, payload=b""):
    ips = bytes.fromhex("0a4d0002 0a4d0003")
    if proto == 6:
        body = struct.pack("!HHIIHHHH", 1234, 22, 1, 1, 0x5018, 512, 0, 0) + payload
        pseudo = ips + struct.pack("!HH", proto, len(body))
        body = body[:16] + checksum(pseudo + body) + body[18:]
    elif proto == 17:
        body = struct.pack("!HHHH", 53, 1234, 8 + len(payload), 0) + payload
    else:
        body = b"\x08" + bytes(7) + payload
        body = body[:2] + checksum(body) + body[4:]
    ip = struct.pack("!BBHHHBBH", 0x45, 0, 20 + len(body), 1, 0, 64, proto, 0) + ips
    return (bytes.fromhex("020000000003 020000000002 0800") +
            ip[:10] + checksum(ip) + ips + body)


def match(table, packet):
    # Decode the fixed-header fixture subset. Never search Ethernet padding.
    if not 42 <= len(packet) <= 2048 or packet[12:15] != b"\x08\x00E":
        return None
    ip = packet[14:34]
    end = 14 + int.from_bytes(ip[2:4], "big")
    if end > len(packet) or checksum(ip) != bytes(2) or int.from_bytes(ip[6:8], "big") & 0xbfff:
        return None
    body = packet[34:end]
    proto = ip[9]
    if len(body) < 8 or proto not in (1, 6, 17):
        return None
    sp, dp, size = struct.unpack_from("!HHH", body)
    offset = 8
    if proto == 1:
        sp = dp = 0
        if checksum(body) != bytes(2):
            return None
    elif not sp or not dp:
        return None
    elif proto == 17:
        if size != len(body):
            return None
    else:
        if len(body) < 20:
            return None
        offset = (body[12] >> 4) * 4
        pseudo = ip[12:] + struct.pack("!HH", proto, len(body))
        if not 20 <= offset <= len(body) or checksum(pseudo + body) != bytes(2):
            return None
    fields = str(IPv4Address(ip[12:16])), str(sp), str(IPv4Address(ip[16:])), str(dp)
    for kind, wanted, content, message in table:
        if kind in (None, proto) and content in body[offset:offset+256]:
            if all(a in ("any", b) for a, b in zip(wanted, fields)):
                return message
    return None


class IdsTest(unittest.TestCase):
    def test_examples(self):
        help_text = (ROOT / "src/System/Help/IDS.DD").read_text()
        sample = help_text.split("$FG,2$# proto")[1].split("$FG$")[0]
        table = rules("# proto" + sample)
        source = (ROOT / "src/System/Network/NetIDS.HC").read_text()
        for line in sample.splitlines()[1:3]:
            self.assertIn('"' + line + r'\n"', source)
        self.assertEqual(match(table, frame(1)), "ICMP traffic")
        self.assertEqual(match(table, frame(6, b"SSH-2.0")), "SSH client banner")
        self.assertEqual(match(table, frame(17, b"\0\1")), "DNS bytes")
        self.assertIsNone(match(table, frame(6, b"ssh-")))

    def test_invalid(self):
        base = "tcp any any any 22 - note"
        self.assertEqual(len(rules((base + "\r\n") * 16)), 16)
        for bad in ("", "00", "65536", "-1", "22a", "022"):
            with self.assertRaises(ValueError):
                rules(base.replace("22", bad))
        for bad in ("abc", "xx", "FF" * 33):
            with self.assertRaises(ValueError):
                rules(base.replace("-", bad))
        for bad in (base.replace("tcp", "icmp"), base.replace("tcp", "arp"),
                    base.replace("any", "0.0.0.0"), base.replace("any", "1.2.3.256"),
                    base[:-4], base + "$", base + "\0", base + "x"*61,
                    (base + "\n")*17, "#"*161, "#\n"*2049):
            with self.assertRaises(ValueError):
                rules(bad)

    def test_binary_and_bounds(self):
        rule = "udp 10.77.0.2 53 10.77.0.3 1234 00fF first"
        table = rules(rule + "\nany any any any any - second")
        packet = frame(17, b"x"*254 + b"\x00\xff")
        self.assertEqual(match(table, packet), "first")
        self.assertEqual(match(table, frame(17, b"x"*255 + b"\0\xff")), "second")
        self.assertEqual(match(table, frame(17) + b"\0\xff"), "second")
        for field in ("10.77.0.2", "10.77.0.3", "53", "1234"):
            self.assertIsNone(match(rules(rule.replace(field, field+"1")), packet))
        for n in range(len(packet)):
            self.assertIsNone(match(table, packet[:n]))
        self.assertIsNone(match(table, packet + bytes(2048)))
        self.assertIsNone(match(table, packet[:24] + bytes(2) + packet[26:]))


if __name__ == "__main__":
    unittest.main()

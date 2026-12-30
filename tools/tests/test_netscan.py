"""Passive filter reference. --guest prints matching CalicOS checks for QEMU."""
from ipaddress import IPv4Network
import re
import sys
import unittest

LOCAL = IPv4Network("10.77.0.0/24")
HOSTS = ("10.77.0.2", "10.77.0.0/24", "10.77.0.128/25", "10.77.0.2/32")
BAD_HOSTS = ("", "10.77.0.02", "10.77.0.1/24", "10.77.0.0/23",
             "10.77.0.0/024", "10.77.0.0/33", "10.77.1.1", "10.77.0.256")
PORTS = ("1", "65535", "1-65535", "22-22", "80-443")
BAD_PORTS = ("", "0", "01", "65536", "80-", "-1", "80-79", "1-2-3",
             "80,443", "1-65536", " 22", "22 ")


def valid(host, ports):
    if host is not None:
        if "/" in host and not re.fullmatch(r".+/(2[4-9]|3[0-2])", host):
            return False
        try:
            if not IPv4Network(host).subnet_of(LOCAL):
                return False
        except ValueError:
            return False
    if ports is None:
        return True
    if not re.fullmatch(r"[1-9][0-9]{0,4}(-[1-9][0-9]{0,4})?", ports):
        return False
    parts = ports.split("-")
    return int(parts[0]) <= int(parts[-1]) <= 65535


class FilterTest(unittest.TestCase):
    def test_hosts(self):
        for host in HOSTS + BAD_HOSTS:
            self.assertEqual(valid(host, None), host in HOSTS, host)

    def test_ports(self):
        for ports in PORTS + BAD_PORTS:
            self.assertEqual(valid(None, ports), ports in PORTS, ports)

    def test_combined(self):
        self.assertTrue(valid(HOSTS[2], PORTS[2]))
        self.assertFalse(valid(HOSTS[2], BAD_PORTS[1]))


if __name__ == "__main__":
    if sys.argv[1:] == ["--guest"]:
        print("CNetScanResult snap;")
        cases = [(h, None) for h in HOSTS + BAD_HOSTS]
        cases += [(None, p) for p in PORTS + BAD_PORTS]
        cases += [(HOSTS[2], PORTS[2]), (HOSTS[2], BAD_PORTS[1])]
        for i, (host, ports) in enumerate(cases):
            args = ",".join("NULL" if s is None else f'"{s}"' for s in (host, ports))
            expected = int(valid(host, ports))
            print(f'if (NetScanRead(&snap,{args})!={expected}) "FAIL {i}\\n";')
    else:
        unittest.main()

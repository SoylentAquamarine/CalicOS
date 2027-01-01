"""Run with python3 -B -m unittest tools.tests.test_usb_fault_stick."""

import io
import struct
import tempfile
import unittest
from pathlib import Path

if __package__:
    from .usb_fault_stick import Fault, Stick
else:
    from usb_fault_stick import Fault, Stick

pack = struct.pack
TAG = 0x12345678
RAW = bytes(range(256)) * 16


class Peer:
    """Independent wire encoder. Deliver fragmented frames to the real parser."""

    def __init__(self, image, rules, wide=True, speed='high'):
        self.queue = []
        self.now = 0
        self.log = io.StringIO()
        self.device = Stick(image, self.queue.append, speed, list(map(Fault.parse, rules)),
                            self.log, 2, lambda: self.now)
        self.header = struct.Struct('<III')
        self.ident = 0
        assert self.pop(0) == pack('<64sI', b'CalicOS fault stick', 114)
        self.send(0, pack('<64sI', b'fake', 114 if wide else 18))
        if wide:
            self.header = struct.Struct('<IIQ')
            self.ident = 2**40
        self.bulk_header = struct.Struct('<BBHIH' if wide else '<BBHI')
        self.attach()

    def attach(self):
        self.interfaces = self.pop(4, 0)
        self.eps = self.pop(5, 0)
        self.device_info = self.pop(1, 0)

    def send(self, kind, body=b'', ident=None):
        if ident is None:
            self.ident += 1
            ident = self.ident
        packet = self.header.pack(kind, len(body), ident) + body
        for part in (packet[:9], packet[9:15], packet[15:]):
            self.device.receive(part)

    def pop(self, kind, ident=None):
        frame = self.queue.pop(0)
        body = frame[self.header.size:]
        assert self.header.unpack_from(frame) == (kind, len(body), self.ident if ident is None else ident)
        return body

    def control(self, typ, req, val=0, idx=0, length=0):
        ep = typ & 128
        self.send(100, pack('<4BHHH', ep, req, typ, 0, val, idx, length))
        reply = self.pop(100)
        assert reply[:10] == pack('<4BHHH', ep, req, typ, 0, val, idx, len(reply)-10)
        return reply[10:]

    def clear(self, ep):
        self.control(2, 1, idx=ep)

    def bulk(self, arg, status=0, wait=True):
        incoming = isinstance(arg, int)
        ep = 129 if incoming else 2
        n = arg if incoming else len(arg)
        head = pack('<BBHI', ep, 0, n & 65535, 0)
        if self.bulk_header.size == 10:
            head += pack('<H', n >> 16)
        self.send(101, head if incoming else head + arg)
        if wait:
            return self.result(ep, status, n)

    def result(self, ep=129, status=0, n=0):
        reply = self.pop(101)
        data = reply[self.bulk_header.size:]
        expected = len(data) if ep == 129 or status else n
        assert self.bulk_header.unpack_from(reply)[:4] == (ep, status, expected & 65535, 0)
        if self.bulk_header.size == 10:
            assert self.bulk_header.unpack_from(reply)[4] == expected >> 16
        return data

    def command(self, op=40, block=1, count=2, status=0, size=None):
        cdb = pack('>BBIxHx', op, 0, block, count)
        if size is None:
            size = count * 512
        else:
            cdb = bytes([op, 0, 0, 0, size, 0]).ljust(10 if op in (37, 53) else 6, b'\0')
        self.bulk(pack('<4sIIBBB16s', b'USBC', TAG, size, 0 if op == 42 else 128,
                       0, len(cdb), cdb), status)

    def advance(self, seconds):
        self.now += seconds
        self.device.tick()


def csw(residue=0, status=0, tag=TAG):
    return pack('<4sIIB', b'USBS', tag, residue, status)


class Tests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name) / 'disk.raw'
        self.path.write_bytes(RAW)

    def tearDown(self):
        self.assertEqual(self.path.read_bytes(), RAW)

    def peer(self, *rules, **kwargs):
        image = self.path.open('rb')
        self.addCleanup(image.close)
        return Peer(image, rules, **kwargs)

    def test_protocol(self):
        for wide, speed, packet in [(False, 'full', 64), (True, 'high', 512)]:
            p = self.peer(wide=wide, speed=speed)
            self.assertEqual(len(p.interfaces), 132)
            self.assertEqual(p.interfaces[36::32], bytes([8, 6, 80]))
            self.assertEqual(len(p.eps), 160)
            self.assertEqual(p.device_info[0], 2 if wide else 1)
            self.assertEqual(p.control(128, 6, 256, length=18)[2:4], b'\0\2')
            desc = p.control(128, 6, 512, length=255)
            for index in (2, 17):
                self.assertEqual(p.eps[index], 2)
                self.assertEqual(struct.unpack_from('<H', p.eps, 96+2*index)[0], packet)
            self.assertEqual(desc[22:24], pack('<H', packet))
            self.assertEqual(p.control(161, 254, length=1), b'\0')
            for kind, body in [(6, b'\1'), (7, b''), (9, bytes(2)), (10, bytes(1))]:
                p.send(kind, body)
                self.assertEqual(p.pop(8 if kind < 9 else 11), b'\0\1' if kind < 9 else bytes(3))
            p.send(3)
            p.send(7)
            self.assertEqual(p.pop(8), bytes(2))
            p.command()
            self.assertEqual(p.bulk(1024), RAW[512:1536])
            self.assertEqual(p.bulk(13), csw())

    def test_scsi(self):
        p = self.peer()
        for op, size in [(0, 0), (27, 0), (53, 0), (18, 36), (26, 4), (37, 8)]:
            p.command(op, size=size)
            if size:
                data = p.bulk(size)
                self.assertEqual(len(data), size)
                if op == 37:
                    self.assertEqual(data, pack('>II', 7, 512))
            self.assertEqual(p.bulk(13), csw())
        for op, asc in [(255, 32), (40, 33)]:
            if op == 40:
                p.command(block=7)
                self.assertEqual(p.bulk(1024), b'')
            else:
                p.command(op, size=0)
            self.assertEqual(p.bulk(13), csw(1024 if op == 40 else 0, 1))
            p.command(3, size=18)
            sense = p.bulk(18)
            self.assertEqual((sense[2], sense[12]), (5, asc))
            self.assertEqual(p.bulk(13), csw())

    def test_short_reads(self):
        for name in ('short-read', 'residue-only'):
            p = self.peer(name)
            p.command()
            self.assertEqual(p.bulk(1024), RAW[512:1024] + (bytes(512) if name == 'residue-only' else b''))
            self.assertEqual(p.bulk(13), csw(512))

    def test_split_short_read(self):
        p = self.peer('short-read')
        p.command()
        self.assertEqual(p.bulk(512), RAW[512:1024])
        self.assertEqual(p.bulk(512), b'')
        self.assertEqual(p.bulk(13), csw(512))

    def test_large_transfer(self):
        p = Peer(io.BytesIO(RAW * 32), [])
        p.command(block=0, count=256)
        self.assertEqual(p.bulk(131072), RAW * 32)
        self.assertEqual(p.bulk(13), csw())

    def test_recovery(self):
        for name, expected in [('short-csw', csw()[:12]), ('wrong-tag', csw(tag=TAG ^ 1)),
                               ('phase-error', csw(status=2))]:
            p = self.peer(name)
            p.command()
            p.bulk(1024)
            self.assertEqual(p.bulk(13), expected)
            p.clear(129)
            p.clear(2)
            p.command(status=4)
            p.control(33, 255)
            p.command(status=4)
            p.clear(2)
            p.command(status=4)
            p.clear(129)
            p.command()
            p.bulk(1024)
            self.assertEqual(p.bulk(13), csw())

    def test_retry_csw(self):
        for name, status in [('empty-csw', 0), ('stall-csw', 4)]:
            p = self.peer(name)
            p.command()
            p.bulk(1024)
            self.assertEqual(p.bulk(13, status), b'')
            self.assertEqual(p.bulk(13), csw())

    def test_data_errors(self):
        for name, status in [('stall-data', 4), ('babble', 6)]:
            p = self.peer(name)
            p.command()
            p.bulk(1024, status)
            if status == 4:
                p.bulk(13, 4)
                p.clear(129)
            self.assertEqual(p.bulk(13), csw(1024, 1))

    def test_delay(self):
        for cancel in (False, True):
            p = self.peer('late-data')
            p.command()
            p.bulk(1024, wait=False)
            p.advance(4.99)
            self.assertFalse(p.queue)
            if cancel:
                p.send(21, ident=p.ident)
                p.result(status=1)
            p.advance(1)
            if not cancel:
                self.assertEqual(p.result(), RAW[512:1536])
                self.assertEqual(p.bulk(13), csw())
            self.assertFalse(p.queue)

    def test_unplug(self):
        p = self.peer('unplug')
        p.command()
        p.bulk(1024, wait=False)
        self.assertEqual(p.pop(2, 0), b'')
        p.advance(1)
        self.assertFalse(p.queue)
        p.advance(1)
        p.attach()
        p.command()
        p.bulk(1024)
        self.assertEqual(p.bulk(13), csw())

    def test_writes_and_rules(self):
        p = self.peer('short-write:after=1:times=2:block=1', 'empty-csw:after=4')
        for i, block in enumerate([1, 2, 1, 1, 1]):
            p.command(42, block, 1)
            p.bulk(bytes([i])*128)
            p.bulk(bytes([i])*384)
            if i == 4:
                self.assertEqual(p.bulk(13), b'')
            self.assertEqual(p.bulk(13), csw(256 if i in (2, 3) else 0))
            dumped = io.BytesIO()
            p.device.dump(dumped)
            self.assertEqual(dumped.getvalue()[512:1024], bytes([i if block == 1 else 0])*256 +
                             bytes([4 if i == 4 else 0])*256)
        self.assertEqual(len(p.log.getvalue().splitlines()), 8)
        p.command()
        self.assertEqual(p.bulk(1024), bytes([4])*512 + bytes([1])*512)
        self.assertEqual(p.bulk(13), csw())

    def sense_of(self, p, op=0):
        """The sense key and code after OP failed, or None."""
        p.command(op, size=0)
        if p.bulk(13) == csw():
            return None
        p.command(3, size=18)
        data = p.bulk(18)
        p.bulk(13)
        return data[2], data[12]

    def test_not_ready(self):
        p = self.peer()
        p.device.again = 2.5
        p.send(3)
        self.assertIsNone(self.sense_of(p))  # Nothing was read yet
        p.command()
        p.bulk(1024)
        p.bulk(13)
        p.send(3)
        self.assertEqual(self.sense_of(p), (2, 4))
        p.advance(2.6)
        self.assertIsNone(self.sense_of(p))
        p.device.empty = True
        self.assertEqual(self.sense_of(p), (2, 0x3A))


if __name__ == '__main__':
    unittest.main()

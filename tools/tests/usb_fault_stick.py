r"""Fault-injecting USB BOT disk. Start QEMU first, adding these options:

  -device qemu-xhci,id=u -chardev socket,id=r,path=stick.sock,server=on,wait=off \
  -device usb-redir,chardev=r,bus=u.0

  python3 tools/tests/usb_fault_stick.py stick.sock disk.raw --speed high \
      --fault wrong-tag:after=3 --log stick.log --dump result.raw

For EHCI replace qemu-xhci with usb-ehci (high speed). For OHCI use
pci-ohci and for UHCI piix3-usb-uhci, both with --speed full.
Each rule skips 'after' reads/writes, then fires 'times' times (default
one) on a matching starting block. First eligible rule wins per command.
Dump creates a new merged raw image on exit. Stop with SIGTERM.
"""

import argparse
import os
import select
import signal
import socket
import struct
import sys
import time
from dataclasses import dataclass

pack = struct.pack
HELLO, CONNECT, DISCONNECT, RESET, INTERFACE, EP = range(6)
SET_CONFIG, GET_CONFIG, CONFIG, SET_ALT, GET_ALT, ALT = range(6, 12)
CANCEL, CONTROL, BULK = 21, 100, 101
CANCELLED, STALL, BABBLE = 1, 4, 6
VERSION, MAX_PACKET, ID64, LENGTH32 = 2, 16, 32, 64
CAPS = VERSION | MAX_PACKET | ID64 | LENGTH32
IN, OUT = 0x81, 2
BLOCK = 512
NAMES = {0: 'TEST UNIT READY', 3: 'REQUEST SENSE', 18: 'INQUIRY',
         26: 'MODE SENSE(6)', 27: 'START STOP UNIT', 37: 'READ CAPACITY(10)',
         40: 'READ(10)', 42: 'WRITE(10)', 53: 'SYNCHRONIZE CACHE'}
FAULTS = ('short-read residue-only short-csw empty-csw wrong-tag phase-error '
          'stall-data stall-csw late-data babble short-write unplug').split()


@dataclass
class Fault:
    name: str
    after: int = 0
    times: int = 1
    block: int = None

    @classmethod
    def parse(cls, spec):
        name, *parts = spec.split(':')
        args = {}
        for part in parts:
            key, _, value = part.partition('=')
            if key not in ('after', 'times', 'block') or key in args:
                raise ValueError(spec)
            args[key] = int(value, 0)
            if args[key] < 0:
                raise ValueError(spec)
        if name not in FAULTS:
            raise ValueError(spec)
        return cls(name, **args)


class Wire:
    # The hello itself always uses the narrow header. Stream reads may
    # split a header or contain several packets across the width change.
    def __init__(self):
        self.buf = bytearray()
        self.header = struct.Struct('<III')
        self.bulk = struct.Struct('<BBHI')
        self.caps = 0

    def negotiate(self, hello):
        if len(hello) < 64:
            raise ValueError('short hello')
        self.caps = int.from_bytes(hello[64:68], 'little') & CAPS
        if self.caps & ID64:
            self.header = struct.Struct('<IIQ')
        if self.caps & LENGTH32:
            self.bulk = struct.Struct('<BBHIH')

    def frame(self, kind, ident, body=b''):
        return self.header.pack(kind, len(body), ident) + body

    def feed(self, data):
        self.buf.extend(data)
        while len(self.buf) >= self.header.size:
            kind, size, ident = self.header.unpack_from(self.buf)
            if size > 34 << 20:
                raise ValueError('oversized usbredir packet')
            end = self.header.size + size
            if len(self.buf) < end:
                break
            body = bytes(self.buf[self.header.size:end])
            del self.buf[:end]
            yield kind, ident, body


class Stick:
    def __init__(self, image, send, speed='high', faults=(), log=None,
                 replug_after=None, clock=time.monotonic):
        self.image, self.send, self.clock = image, send, clock
        size = image.seek(0, 2)
        if size % BLOCK or not 1 <= size // BLOCK <= 2**32:
            raise ValueError('expected 1 to 2^32 whole sectors')
        self.blocks = size // BLOCK
        self.overlay = {}
        self.kept = {}          # What a power cut can't take any more, see FLUSH
        self.speed, self.packet = (2, 512) if speed == 'high' else (1, 64)
        self.rules, self.log, self.replug = faults, log, replug_after
        self.commands = self.injected = self.rw = 0
        self.wire = Wire()
        self.online = False
        self.reconnect = None
        self.reset()
        self.emit(HELLO, 0, pack('<64sI', b'CalicOS fault stick', CAPS))

    def emit(self, kind, ident, body=b''):
        self.send(self.wire.frame(kind, ident, body))

    def reset(self):
        self.resets = getattr(self, 'resets', -2) + 1  # Two come before the first port reset: here and in attach()
        if self.again and self.rw:
            self.ready = self.clock() + self.again
        self.config = 0
        self.sense = (0, 0)
        self.halted = set()
        self.recovery = False
        self.pending = {}
        self.stage = 'cbw'

    def attach(self):
        self.ready = self.clock() + self.slow
        self.reset()
        self.online = True
        self.reconnect = None
        # QEMU needs interface and endpoint arrays before device_connect.
        self.emit(INTERFACE, 0, pack('<I32s32s32s32s', 1, b'', b'\x08', b'\x06', b'P'))
        types = bytearray([255] * 32)
        types[0] = types[16] = 0
        types[17] = types[2] = 2
        eps = types + bytes(64)
        if self.wire.caps & MAX_PACKET:
            sizes = [0] * 32
            sizes[0] = sizes[16] = 64
            sizes[17] = sizes[2] = self.packet
            eps += pack('<32H', *sizes)
        self.emit(EP, 0, eps)
        dev = pack('<4BHH', self.speed, 0, 0, 0, 0xcafe, 0x4001)
        if self.wire.caps & VERSION:
            dev += pack('<H', 0x100)
        self.emit(CONNECT, 0, dev)

    def descriptor(self, value):
        if value == 0x100:
            return pack('<BBH4BHHH4B', 18, 1, 0x200, 0, 0, 0, 64,
                        0xcafe, 0x4001, 0x100, 0, 0, 0, 1)
        if value == 0x200:
            return (bytes([9, 2, 32, 0, 1, 1, 0, 128, 50, 9, 4, 0, 0, 2, 8, 6, 80, 0])
                    + b''.join(pack('<BBBBHB', 7, 5, ep, 2, self.packet, 0)
                               for ep in (IN, OUT)))
        if value == 0x300:
            return b'\x04\x03\x09\x04'

    def control(self, ident, body):
        ep, req, typ, _, val, idx, length = struct.unpack_from('<4BHHH', body)
        data = None
        if (typ, req) == (128, 6):
            data = self.descriptor(val)
        elif (typ, req, val, idx, length) == (161, 254, 0, 0, 1):
            data = b'\0'
        elif (typ, req, val, idx, length) == (33, 255, 0, 0, 0):
            # A class reset preserves endpoint halts. Clears sent before
            # reset cannot count towards the mandatory recovery sequence.
            self.stage = 'cbw'
            self.pending.clear()
            self.silent = self.flush == 'dead' and self.silent
            if self.recovery:
                self.halted.update((IN, OUT))
            self.recovery = False
            data = b''
        elif (typ, req, val, length) == (2, 1, 0, 0) and idx in (IN, OUT):
            self.halted.discard(idx)
            data = b''
        elif typ in (128, 129, 130) and req == 0:
            data = pack('<H', typ == 130 and idx in self.halted)
        if self.resets < self.deaf:
            data = None
        status = STALL if data is None else 0
        data = (data or b'')[:length]
        self.emit(CONTROL, ident, pack('<4BHHH', ep, req, typ, status, val, idx, len(data)) + data)

    def receive(self, data):
        for kind, ident, body in self.wire.feed(data):
            if kind == HELLO:
                self.wire.negotiate(body)
                self.attach()
            elif not self.online:
                pass
            elif kind == RESET:
                self.reset()
            elif kind in (SET_CONFIG, GET_CONFIG):
                bad = kind == SET_CONFIG and body not in (b'\0', b'\1')
                if kind == SET_CONFIG and not bad:
                    self.config = body[0]
                self.emit(CONFIG, ident, bytes([STALL if bad else 0, self.config]))
            elif kind in (SET_ALT, GET_ALT):
                bad = any(body)
                self.emit(ALT, ident, bytes([STALL if bad else 0, body[0], 0]))
            elif kind == CONTROL:
                self.control(ident, body)
            elif kind == BULK:
                if self.pending:
                    self.pending[ident] = body
                else:
                    self.transfer(ident, body)
            elif kind == CANCEL and ident in self.pending:
                self.reply(ident, self.pending.pop(ident), CANCELLED)

    def tick(self):
        if self.reconnect is not None and self.clock() >= self.reconnect:
            self.attach()
        while self.online and self.pending and self.clock() >= self.deadline:
            ident = next(iter(self.pending))
            self.transfer(ident, self.pending.pop(ident))

    def reply(self, ident, body, status=0, data=b'', accepted=0):
        ep, _, _, stream, *_ = self.wire.bulk.unpack_from(body)
        n = len(data) + accepted
        high = [n >> 16] if self.wire.caps & LENGTH32 else []
        self.emit(BULK, ident, self.wire.bulk.pack(ep, status, n & 65535, stream, *high) + data)

    def record(self, action):
        if self.log:
            print(f'{time.time():.6f} {NAMES.get(self.op, hex(self.op))} block={self.lba} '
                  f'count={self.count} tag={self.tag:#x} {action}', file=self.log, flush=True)

    def choose(self):
        self.rw += 1
        for rule in self.rules:
            if self.rw <= rule.after or not rule.times or rule.block not in (None, self.lba):
                continue
            if rule.name in ('short-read', 'residue-only') and self.op != 40:
                continue
            if rule.name == 'short-write' and self.op != 42:
                continue
            rule.times -= 1
            self.injected += 1
            self.record('fault=' + rule.name)
            return rule.name

    # What the stick answers to SYNCHRONIZE CACHE: (sense key, code, how often), or a word: hang once and then
    # live on, or never answer anything again. With -desc in the other of the two formats for sense data.
    FLUSH = {'yes': None, 'no': (5, 0x20, 0), 'nosense': (0, 0, 0), 'error': (3, 0x0C, 0), 'hardware': (4, 0x44, 0),
             'attention': (6, 0x29, 1), 'busy': (2, 4, 0), 'aborted': (11, 0x47, 0), 'aborted-once': (11, 0x47, 1),
             'no-desc': (5, 0x20, 0), 'busy-desc': (2, 4, 0), 'error-desc': (3, 0x11, 0), 'short': (5, 0x20, 0),
             'hang': 'hang', 'dead': 'dead',
             # These answer the first four (when it is mounted, and one file on a new drive) as they should, so they know the command: what comes later is a failure
             'late-hang': 'hang', 'late-nosense': (0, 0, 0),
             # Once only, and then all is well again: what it had taken before is lost all the same
             'late-attention': (6, 0x29, 5), 'late-aborted': (11, 0x47, 5),
             'slow': 'slow'}        # The first time it has something to put down it works 8 seconds on it, and answers nothing meanwhile
    # These have no memory of their own to lose. On the others a write is safe after the next good flush, not before
    SAFE = 'yes', 'no', 'no-desc', 'short', 'nosense', 'hang', 'busy', 'busy-desc', 'aborted'
    flush = 'yes'
    slow = 0  # Seconds after it is plugged in until it is ready, as a disk that has to start turning
    again = 0  # The same after each reset, once something was read from it: a BIOS has started from it
    empty = False  # A card reader without a card
    deaf = 0  # It answers nothing until it was reset that often
    ready = 0
    flushes = 0
    busy = 0
    silent = False

    def fail(self, asc, key=5):
        self.status = 1
        self.sense = key, asc

    def command(self, cbw):
        sig, self.tag, self.length, flags, lun, n, cdb = struct.unpack('<4sIIBBB16s', cbw)
        if sig != b'USBC' or lun or not 1 <= n <= 16 or flags & 127:
            return False
        self.commands += 1
        self.op = op = cdb[0]
        self.lba, self.count = struct.unpack_from('>IxH', cdb, 2) if op in (40, 42) else (0, 0)
        self.record(f'bytes={self.length} direction={"in" if flags else "out"}')
        self.status = self.offset = 0
        self.data = bytearray()
        self.fault = None
        self.direction = IN if flags else OUT
        self.stage = 'data' if self.length else 'csw'
        if n < (10 if op in (37, 40, 42, 53) else 6):
            self.fail(0x24)
        elif op in (0, 37, 40, 42) and self.empty:
            self.fail(0x3A, 2)
        elif op in (0, 37, 40, 42) and self.clock() < self.ready:
            self.fail(4, 2)
        elif op == 18:
            self.data = (bytes([0, 128, 4, 2, 31, 0, 0, 0]) +
                         b'CalicOS Fault Stick     0001')[:cdb[4]]
        elif op == 3:
            key, asc = self.sense
            self.data = bytes([112, 0, key, 0, 0, 0, 0, 10, 0, 0, 0, 0, asc, 0, 0, 0, 0, 0])[:cdb[4]]
            if self.flush.endswith('-desc'):
                self.data = bytes([114, key, asc, 0, 0, 0, 0, 0])
            elif self.flush == 'short' and self.flushes:
                self.data = self.data[:3]
            self.sense = (0, 0)
        elif op == 26:
            self.data = bytes([3, 0, 0, 0])[:cdb[4]]
        elif op == 37:
            self.data = pack('>II', self.blocks - 1, BLOCK)
        elif op in (40, 42):
            if self.length != self.count * BLOCK or (self.length and bool(flags) != (op == 40)):
                self.status = 2
                self.stage = 'csw'
                if self.length:
                    self.halted.add(self.direction)
            elif self.lba + self.count > self.blocks:
                self.fail(0x21)
            elif self.length:
                self.fault = self.choose()
                if op == 40:
                    self.image.seek(self.lba * BLOCK)
                    self.data = bytearray(self.image.read(self.length))
                    for i in range(self.count):
                        if self.lba + i in self.overlay:
                            self.data[i*BLOCK:(i+1)*BLOCK] = self.overlay[self.lba + i]
                    half = self.length // 2
                    if self.fault == 'short-read':
                        del self.data[half:]
                    elif self.fault == 'residue-only':
                        self.data[half:] = bytes(half)
        elif op == 53 and self.FLUSH[self.flush]:
            self.flushes += 1
            what = self.FLUSH[self.flush]
            if self.flush.startswith('late-') and self.flushes <= 4:
                self.kept.update(self.overlay)
            elif what == 'slow':
                if self.overlay and not self.kept:
                    self.busy = self.clock() + 8
                self.kept.update(self.overlay)
            elif what == 'dead' and not self.overlay:
                pass  # It dies with the first thing it should put down
            elif isinstance(what, str):
                self.silent = True
            elif not what[2] or self.flushes <= what[2]:
                self.fail(what[1], what[0])
            else:
                self.kept.update(self.overlay)
        elif op not in (0, 27, 53):
            self.fail(0x20)
        # A bogus OUT direction on an inquiry must never reach store().
        if op != 42 and self.length and not flags and not self.status:
            self.status = 2
            self.stage = 'csw'
            self.halted.add(OUT)
        if op != 42:
            self.data = self.data[:self.length]
        self.residue = self.length
        return True

    def store(self):
        # An odd sector count can leave a torn sector. Preserve its tail.
        end = self.length // 2 if self.fault == 'short-write' else self.length
        for pos in range(0, end, BLOCK):
            block = self.lba + pos // BLOCK
            chunk = self.data[pos:min(end, pos + BLOCK)]
            if len(chunk) < BLOCK:
                old = self.overlay.get(block)
                if old is None:
                    self.image.seek(block * BLOCK)
                    old = self.image.read(BLOCK)
                chunk += old[len(chunk):]
            self.overlay[block] = bytes(chunk)
        self.residue = self.length - end

    def transfer(self, ident, body):
        ep, _, low, _, *high = self.wire.bulk.unpack_from(body)
        length = low + ((high or [0])[0] << 16)
        payload = body[self.wire.bulk.size:]
        if self.silent:
            self.pending[ident] = body
            self.deadline = float('inf')
            return
        if self.clock() < self.busy:
            self.pending[ident] = body
            self.deadline = self.busy
            return
        if self.recovery or ep in self.halted or ep not in (IN, OUT):
            return self.reply(ident, body, STALL)
        if self.stage == 'cbw':
            if self.halted:
                return self.reply(ident, body, STALL)
            if ep != OUT or length != 31 or len(payload) != 31 or not self.command(payload):
                self.recovery = True
                return self.reply(ident, body, STALL)
            return self.reply(ident, body, accepted=31)
        if self.stage == 'data':
            if ep != self.direction or (ep == OUT and (len(payload) != length or
                                                       self.offset + length > self.length)):
                self.status = 2
                self.stage = 'csw'
                self.halted.add(ep)
                return self.reply(ident, body, STALL)
            if self.fault == 'late-data':
                self.fault = None
                self.pending[ident] = body
                self.deadline = self.clock() + 5
                return
            if self.fault == 'unplug':
                self.online = False
                self.pending.clear()
                self.emit(DISCONNECT, 0)
                if self.replug is not None:
                    self.reconnect = self.clock() + self.replug
                return
            if self.fault in ('stall-data', 'babble') or (self.status and ep == OUT):
                self.stage = 'csw'
                if not self.status:
                    self.fail(0x44, 4)
                if self.fault == 'babble':
                    return self.reply(ident, body, BABBLE)
                self.halted.add(ep)
                return self.reply(ident, body, STALL)
            if ep == OUT:
                self.data.extend(payload)
                self.offset += length
                if self.offset == self.length:
                    self.store()
                    self.stage = 'csw'
                return self.reply(ident, body, accepted=length)
            chunk = self.data[self.offset:self.offset + length]
            self.offset += len(chunk)
            self.residue -= len(chunk)
            # A short transfer ending on a full request boundary needs a
            # terminating ZLP on the next IN, or the host consumes the CSW.
            if len(chunk) < length or self.offset == self.length:
                self.stage = 'csw'
            return self.reply(ident, body, data=chunk)

        if ep != IN:
            self.recovery = True
            return self.reply(ident, body, STALL)
        if self.fault in ('empty-csw', 'stall-csw'):
            stall = self.fault == 'stall-csw'
            self.fault = None
            return self.reply(ident, body, STALL if stall else 0)
        if self.fault == 'residue-only':
            self.residue = self.length // 2
        if self.fault == 'phase-error':
            self.status = 2
        tag = self.tag ^ (self.fault == 'wrong-tag')
        csw = pack('<4sIIB', b'USBS', tag, self.residue, self.status)
        if self.fault == 'short-csw':
            csw = csw[:12]
        self.recovery = self.status == 2 or tag != self.tag or min(length, len(csw)) < 13
        self.stage = 'cbw'
        self.reply(ident, body, data=csw[:length])

    def dump(self, dest):
        self.image.seek(0)
        while chunk := self.image.read(1 << 20):  # Empty parts stay holes: that is most of a new stick
            if any(chunk):
                dest.write(chunk)
            else:
                dest.seek(len(chunk), os.SEEK_CUR)
        dest.truncate()
        for block, data in (self.overlay if self.flush in self.SAFE else self.kept).items():
            dest.seek(block * BLOCK)
            dest.write(data)


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('socket')
    parser.add_argument('image')
    parser.add_argument('--speed', choices=['full', 'high'], default='high')
    parser.add_argument('--fault', action='append', type=Fault.parse, default=[], help=', '.join(FAULTS))
    parser.add_argument('--slow', type=float, default=0, help='seconds until it is ready')
    parser.add_argument('--again', type=float, default=0, help='the same after a reset, once it was read from')
    parser.add_argument('--deaf', type=int, default=0, help='port resets until it answers')
    parser.add_argument('--empty', action='store_true', help='a card reader without a card')
    parser.add_argument('--flush', choices=Stick.FLUSH, default='yes')
    parser.add_argument('--log')
    parser.add_argument('--dump')
    parser.add_argument('--replug-after', type=float)
    args = parser.parse_args()
    if args.log and os.path.exists(args.log) and os.path.samefile(args.image, args.log):
        parser.error('log aliases image')
    stopping = False

    def stop(*_):
        nonlocal stopping
        stopping = True

    signal.signal(signal.SIGTERM, stop)
    with open(args.image, 'rb') as image, socket.socket(socket.AF_UNIX) as sock:
        sock.settimeout(5)
        sock.connect(args.socket)
        log = open(args.log, 'a') if args.log else None
        stick = Stick(image, sock.sendall, args.speed, args.fault, log, args.replug_after)
        stick.flush = args.flush
        stick.slow, stick.again, stick.empty, stick.deaf = args.slow, args.again, args.empty, args.deaf
        try:
            while not stopping:
                if select.select([sock], [], [], 0.05)[0]:
                    data = sock.recv(65536)
                    if not data:
                        break
                    stick.receive(data)
                stick.tick()
        finally:
            print(f'{stick.commands} commands, {stick.injected} faults, '
                  f'{len(stick.overlay)} modified blocks', file=sys.stderr)
            if log:
                log.close()
            if args.dump:
                with open(args.dump, 'xb') as dest:
                    stick.dump(dest)


if __name__ == '__main__':
    main()

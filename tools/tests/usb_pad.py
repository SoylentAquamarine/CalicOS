#!/usr/bin/env python3
"""A pretended USB game controller for QEMU, to test src/System/Kernel/BlkDev/UsbPad.HC.

It speaks the usbredir protocol, so QEMU sees it as a real device that was plugged in:

  tools/tests/usb_pad.py --port 7001 --kind daptor &
  qemu-system-x86_64 ... -chardev socket,id=pad,host=127.0.0.1,port=7001 \\
      -device usb-redir,chardev=pad

Lines on standard input or on --control PORT set the state: "x y buttons", x and y as -1, 0, 1 or a
fraction, buttons as numbers with commas between or "-". Example: "-1 0 1,3".

Kinds: daptor  2 axes and 12 buttons, as adapters for Atari controllers have (our own description)
       pad     sticks, a hat and 12 buttons, with a message number, 16-bit axes with a sign
       two     two joysticks in one device, message numbers 1 and 2
"""
import argparse, socket, struct, sys, threading, time

def axes(uses, size, lo, hi):
    d = b'\x05\x01'
    for u in uses: d += bytes([0x09, u])
    if size == 8: d += bytes([0x15, lo & 255, 0x26]) + struct.pack('<h', hi)
    else: d += b'\x16' + struct.pack('<h', lo) + b'\x26' + struct.pack('<h', hi)
    return d + bytes([0x75, size, 0x95, len(uses), 0x81, 0x02])

def buttons(n):
    pad = -n % 8
    d = bytes([0x05, 9, 0x19, 1, 0x29, n, 0x15, 0, 0x25, 1, 0x75, 1, 0x95, n, 0x81, 2])
    return d + (bytes([0x75, pad, 0x95, 1, 0x81, 3]) if pad else b'')

HAT = bytes([0x05, 1, 0x09, 0x39, 0x15, 0, 0x25, 7, 0x35, 0, 0x46, 0x3B, 1, 0x65, 0x14, 0x75, 4, 0x95, 1, 0x81, 0x42,
             0x65, 0, 0x75, 4, 0x95, 1, 0x81, 3])
HEAD = lambda use: bytes([0x05, 1, 0x09, use, 0xA1, 1])
KINDS = {
    'daptor': (HEAD(4) + axes((0x30, 0x31), 8, 0, 255) + buttons(12) + b'\xC0', b'Pretend 2600 adapter', 0x1209, 0x0001),
    'pad': (HEAD(5) + b'\x85\x01' + axes((0x30, 0x31, 0x33, 0x34), 16, -32768, 32767) + HAT + buttons(12) + b'\xC0',
            b'Pretend gamepad', 0x1209, 0x0002),
    'two': (HEAD(4) + b'\x85\x01' + axes((0x30, 0x31), 8, 0, 255) + buttons(4) + b'\xC0' +
            HEAD(4) + b'\x85\x02' + axes((0x30, 0x31), 8, 0, 255) + buttons(4) + b'\xC0', b'Pretend double', 0x1209, 0x0003),
}

class Pad:
    def __init__(self, kind, speed):
        self.kind, self.speed = kind, speed
        self.rd, self.name, self.vid, self.pid = KINDS[kind]
        self.state = (0.0, 0.0, 0)
        self.running = False
        self.log = []

    def reports(self):
        x, y, b = self.state
        u8 = lambda v: max(0, min(255, round(128 + v * 127.5)))
        s16 = lambda v: max(-32768, min(32767, round(v * 32767)))
        if self.kind == 'daptor': return [struct.pack('<BBH', u8(x), u8(y), b)]
        if self.kind == 'pad':  # The left stick rests: x and y move the hat, the right stick mirrors them
            hat = {(0, -1): 0, (1, -1): 1, (1, 0): 2, (1, 1): 3, (0, 1): 4, (-1, 1): 5, (-1, 0): 6, (-1, -1): 7}
            h = hat.get((round(x), round(y)), 8)
            return [struct.pack('<B4hBH', 1, 0, 0, s16(x), s16(y), h, b)]
        return [struct.pack('<BBBB', 1, u8(x), u8(y), b & 15), struct.pack('<BBBB', 2, u8(-x), u8(-y), b >> 4 & 15)]

    def device(self):
        return struct.pack('<BBHBBBBHHHBBBB', 18, 1, 0x110, 0, 0, 0, 8, self.vid, self.pid, 0x100, 0, 1, 0, 1)

    def config(self):
        body = struct.pack('<9B', 9, 4, 0, 0, 1, 3, 0, 0, 0)
        body += self.hid() + struct.pack('<BBBBHB', 7, 5, 0x81, 3, 64 if self.kind == 'pad' else 8, 8 if self.speed < 2 else 4)
        return struct.pack('<BBHBBBBB', 9, 2, 9 + len(body), 1, 1, 0, 0x80, 50) + body

    def hid(self):
        return struct.pack('<BBHBBBH', 9, 0x21, 0x111, 0, 1, 0x22, len(self.rd))

    def control(self, rt, req, val, idx, n):
        """Answer to a control request, None for a stall."""
        if req == 6 and rt & 0x80:
            t = val >> 8
            d = {1: self.device(), 2: self.config(), 0x21: self.hid(), 0x22: self.rd}.get(t)
            if t == 3:
                d = b'\x04\x03\x09\x04' if not val & 255 else \
                    bytes([2 + 2 * len(self.name), 3]) + self.name.decode().encode('utf-16le')
            return d[:n] if d is not None else None
        if rt == 0x21 and req == 0x0A: return b''  # Set idle
        if rt & 0x60 == 0: return b''
        return None

    def serve(self, c):
        lock = threading.Lock()
        def send(t, ident, data):
            with lock: c.sendall(struct.pack('<IIQ' if t else '<III', t, len(data), ident) + data)
        def need(n):
            b = b''
            while len(b) < n:
                k = c.recv(n - len(b))
                if not k: raise EOFError
                b += k
            return b
        send(0, 0, b'usb_pad.py'.ljust(64, b'\0') + struct.pack('<I', 1 << 1 | 1 << 4 | 1 << 5 | 1 << 6))  # 5: 64-bit numbers after the hello; QEMU's xHCI wants 4 to 6
        def beat():
            ident, last = 0, None
            while self.alive:
                r = self.reports()
                if self.running and r != last:
                    for x in r:
                        send(103, ident, struct.pack('<BBH', 0x81, 0, len(x)) + x); ident += 1
                    last = r
                time.sleep(.008)
        self.alive, hello = True, False
        threading.Thread(target=beat, daemon=True).start()
        try:
            while True:
                t, n, ident = struct.unpack('<IIQ', need(16)) if hello else struct.unpack('<III', need(12))
                hello = True
                d = need(n)
                if t == 0:  # Hello: describe the device, then plug it in
                    typ = [255] * 32; typ[0] = typ[16] = 0; typ[17] = 3
                    iv = [0] * 32; iv[17] = 8
                    mps = [0] * 32; mps[0] = mps[16] = 8; mps[17] = 64 if self.kind == 'pad' else 8
                    send(5, 0, bytes(typ) + bytes(iv) + bytes(32) + struct.pack('<32H', *mps))
                    send(4, 0, struct.pack('<I', 1) + bytes(32) + bytes([3]).ljust(32, b'\0') + bytes(64))
                    send(1, 0, struct.pack('<BBBBHHH', self.speed, 0, 0, 0, self.vid, self.pid, 0x100))
                elif t == 6: send(8, ident, bytes([0, d[0]]))
                elif t == 7: send(8, ident, bytes([0, 1]))
                elif t == 9: send(11, ident, bytes([0, d[0], d[1]]))
                elif t == 15: self.running = True; send(17, ident, bytes([0, d[0]]))
                elif t == 16: self.running = False; send(17, ident, bytes([0, d[0]]))
                elif t == 100:
                    ep, req, rt, st, val, idx, ln = struct.unpack('<BBBBHHH', d[:10])
                    a = self.control(rt, req, val, idx, ln)
                    self.log.append((rt, req, val, idx, ln, None if a is None else len(a)))
                    print('control %02X %02X %04X %04X len %d -> %s' % self.log[-1], file=sys.stderr, flush=True)
                    if a is None: send(100, ident, struct.pack('<BBBBHHH', ep, req, rt, 3, val, idx, 0))
                    else: send(100, ident, struct.pack('<BBBBHHH', ep, req, rt, 0, val, idx, len(a) if rt & 0x80 else ln) + (a if rt & 0x80 else b''))
        except (EOFError, OSError):
            self.alive = False

    def command(self, line):
        f = line.split()
        if len(f) != 3: return
        b = 0
        if f[2] != '-':
            for k in f[2].split(','): b |= 1 << int(k) - 1
        self.state = (float(f[0]), float(f[1]), b)

def main():
    a = argparse.ArgumentParser(); a.add_argument('--port', type=int, default=7001); a.add_argument('--control', type=int)
    a.add_argument('--kind', choices=KINDS, default='daptor'); a.add_argument('--speed', type=int, default=1, help='0 low, 1 full')
    a = a.parse_args(); p = Pad(a.kind, a.speed)
    def control():
        s = socket.create_server(('127.0.0.1', a.control))
        while True:
            c, _ = s.accept()
            for l in c.makefile(): p.command(l)
    if a.control: threading.Thread(target=control, daemon=True).start()
    else: threading.Thread(target=lambda: [p.command(l) for l in sys.stdin], daemon=True).start()
    s = socket.create_server(('127.0.0.1', a.port))
    while True:
        c, _ = s.accept(); c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1); p.serve(c)

if __name__ == '__main__': main()

"""An SSH server for tests that breaks the rules on purpose. Written for ssh_client_vm.py.

It speaks just enough SSH (RFC 4253, 4252, 4254, OpenSSH's chacha20-poly1305) for a client to get as far
as a chosen point, and then does the wrong thing named in FAULTS. With the name "good" it does nothing
wrong. It listens on this computer's loopback address only, and never starts a program.
"""
import hashlib
import os
import socket
import struct
import threading
import time

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms
from cryptography.hazmat.primitives.poly1305 import Poly1305

VERSION = b"SSH-2.0-BadServer"
PASSWORD = b"a test: $pass$ word"
KEX = b"curve25519-sha256,kex-strict-s-v00@openssh.com"
CIPHER = b"chacha20-poly1305@openssh.com"


def u32(n):
    return struct.pack(">I", n & 0xFFFFFFFF)


def st(b):
    return u32(len(b)) + b


def mpint(b):
    b = b.lstrip(b"\0")
    return st(b"\0" + b if b and b[0] & 0x80 else b)


def chacha(key, seq, block, data):
    nonce = struct.pack("<Q", block) + struct.pack(">Q", seq)
    return Cipher(algorithms.ChaCha20(key, nonce), None).encryptor().update(data)


class Gone(Exception):
    pass


class Peer:
    """One connection."""

    def __init__(self, sock, host, fault):
        self.s, self.host, self.fault = sock, host, fault
        self.k_in = self.k_out = None
        self.seq_in = self.seq_out = 0
        self.sid = None
        self.user = self.password = None
        self.key_ok = False

    def take(self, n):
        out = b""
        while len(out) < n:
            part = self.s.recv(n - len(out))
            if not part:
                raise Gone
            out += part
        return out

    def hold(self):
        """Say nothing more, until the client goes."""
        while True:
            self.take(1)

    def recv(self):
        if self.k_in:
            head = self.take(4)
            size = struct.unpack(">I", chacha(self.k_in[32:], self.seq_in, 0, head))[0]
            body, tag = self.take(size), self.take(16)
            Poly1305.verify_tag(chacha(self.k_in[:32], self.seq_in, 0, bytes(32)), head + body, tag)
            body = chacha(self.k_in[:32], self.seq_in, 1, body)
        else:
            size = struct.unpack(">I", self.take(4))[0]
            body = self.take(size)
        self.seq_in += 1
        return body[1:size - body[0]]

    def send(self, payload, pad=None, size=None, spoil=False):
        over = 0 if self.k_out else 4
        n = 8 - (1 + over + len(payload)) % 8
        n += 8 if n < 4 else 0
        body = bytes([n if pad is None else pad]) + payload + bytes(n)
        head = u32(len(body) if size is None else size)
        if self.k_out:
            head = chacha(self.k_out[32:], self.seq_out, 0, head)
            body = chacha(self.k_out[:32], self.seq_out, 1, body)
            tag = Poly1305.generate_tag(chacha(self.k_out[:32], self.seq_out, 0, bytes(32)), head + body)
            body += bytes([tag[0] ^ 1]) + tag[1:] if spoil else tag
        self.s.sendall(head + body)
        self.seq_out += 1

    def kexinit(self):
        kex, cipher, comp, more = KEX, CIPHER, b"none", b""
        host = b"ssh-ed25519"
        if self.fault == "no strict exchange":
            kex = b"curve25519-sha256"
        elif self.fault == "old methods":
            kex = b"diffie-hellman-group1-sha1,kex-strict-s-v00@openssh.com"
        elif self.fault == "old cipher":
            cipher = b"aes128-cbc,3des-cbc"
        elif self.fault == "rsa only":
            host = b"rsa-sha2-256"
        elif self.fault == "names that end too early":
            return b"\x14" + bytes(16) + st(kex) + u32(500) + b"ssh-ed25519"
        elif self.fault == "a name longer than memory":
            return b"\x14" + bytes(16) + st(kex) + u32(0xFFFFFFF0) + b"ssh-ed25519"
        elif self.fault == "more after the end":
            more = b"extra"
        elif self.fault == "8000 letters of names":
            kex = b"x" * 9000 + b"," + KEX
        return (b"\x14" + os.urandom(16) + st(kex) + st(host) + st(cipher)*2 + st(b"hmac-sha2-256")*2 +
                st(comp)*2 + st(b"")*2 + b"\0" + u32(0) + more)

    def kex(self, theirs):
        f = self.fault
        first = self.sid is None
        mine = self.kexinit()
        self.send(mine)
        i_c = self.recv() if theirs is None else theirs
        while i_c[0] in (93, 94, 96):                    # sent before the client saw our wish for new keys
            i_c = self.recv()
        assert i_c[0] == 20
        if first and f == "a packet slipped in":         # what the Terrapin attack does
            self.send(b"\x02" + st(b"hello"))
        q_c = self.recv()
        assert q_c[0] == 30
        q_c = q_c[5:37]
        eph = X25519PrivateKey.generate()
        q_s = eph.public_key().public_bytes_raw()
        k = mpint(eph.exchange(X25519PublicKey.from_public_bytes(q_c)))
        if f == "a value without a secret":
            q_s, k = bytes(32), mpint(bytes(32))
        if f == "a value of 31 bytes":
            q_s = q_s[:31]
        host = self.host
        if not first and f == "another host key later":
            host = Ed25519PrivateKey.generate()
        pub = host.public_key().public_bytes_raw()
        k_s = st(b"ssh-ed25519") + st(pub)
        if f == "a host key of 5 bytes":
            k_s = st(b"ssh-ed25519") + st(b"12345")
        h = hashlib.sha256(st(self.v_c) + st(VERSION) + st(i_c) + st(mine) + st(k_s) + st(q_c) + st(q_s) + k).digest()
        sig = host.sign(h if f != "a signature of something else" else bytes(32))
        if f == "somebody else's host key":              # shows a known key, but can't sign with it
            sig = Ed25519PrivateKey.generate().sign(h)
        self.send(b"\x1f" + st(k_s) + st(q_s) + st(st(b"ssh-ed25519") + st(sig)))
        self.sid = self.sid or h
        if f == "no new keys":
            self.send(b"\x5e" + u32(0) + st(b"plain text"))
        self.send(b"\x15")

        def keys(letter):
            a = hashlib.sha256(k + h + letter + self.sid).digest()
            return a + hashlib.sha256(k + h + a).digest()
        self.k_out = keys(b"D")
        self.seq_out = 0
        assert self.recv() == b"\x15"
        self.k_in = keys(b"C")
        self.seq_in = 0

    def talk(self):
        f, s = self.fault, self.s
        if f == "silence":
            self.hold()
        if f == "lines without an end":
            for _ in range(20000):
                s.sendall(b"Welcome!\r\n")
            time.sleep(1)
            return
        if f == "one endless line":
            s.sendall(b"SSH-2.0-" + b"A"*100000)
            time.sleep(1)
            return
        s.sendall(b"Hello.\r\n" + (b"SSH-1.5-Old" if f == "SSH 1" else VERSION) + b"\r\n")
        line = b""
        while not line.endswith(b"\n"):
            line += self.take(1)
        self.v_c = line.strip()
        if f == "a packet of 4 GB":
            s.sendall(b"\xff\xff\xff\xff" + bytes(100))
            time.sleep(1)
            return
        if f == "an empty packet":
            s.sendall(bytes(100))
            time.sleep(1)
            return
        if f == "more padding than packet":
            self.send(self.kexinit(), pad=255, size=100)
            time.sleep(1)
            return
        self.kex(None)
        if f == "a spoiled seal":
            self.recv()
            self.send(b"\x06" + st(b"ssh-userauth"), spoil=True)
            time.sleep(1)
            return
        if f == "a sealed packet of 4 GB":
            self.recv()
            self.send(b"\x06" + st(b"ssh-userauth"), size=0xFFFFFFFF)
            time.sleep(1)
            return
        assert self.recv()[:1] == b"\x05"
        if f == "messages that mean nothing":
            while True:
                self.send(b"\x02" + st(b"nothing"))
                time.sleep(.01)
        if f == "yes before the question":
            self.send(b"\x34")
        self.send(b"\x06" + st(b"ssh-userauth"))
        if f == "a banner with commands":
            self.send(b"\x35" + st(b'$WW,FileWrite("::/Home/EVIL.TXT","x",1)$') + st(b""))
        while not self.login():
            pass
        self.channel()

    def login(self):
        r = self.recv()
        assert r[0] == 50
        fields, at = [], 1
        for _ in range(3):
            n = struct.unpack(">I", r[at:at+4])[0]
            fields.append(r[at+4:at+4+n])
            at += 4 + n
        self.user, how = fields[0], fields[2]
        good = False
        if how == b"publickey" and self.fault != "password only":
            blob = r[at+1+4+11+4:][:51]
            sig = r[-64:]
            try:
                Ed25519PublicKey.from_public_bytes(blob[-32:]).verify(sig, st(self.sid) + r[:-(4 + 4 + 11 + 4 + 64)])
                good = self.key_ok = True
            except InvalidSignature:
                pass
        elif how == b"password":
            n = struct.unpack(">I", r[at+1:at+5])[0]
            self.password = r[at+5:at+5+n]
            good = self.password == PASSWORD
        self.send(b"\x34" if good else b"\x33" + st(b"publickey,password") + b"\0")
        return good

    def data(self, d):
        for i in range(0, len(d), 30000):
            while self.window < 30000:
                self.event()
            self.send(b"\x5e" + u32(0) + st(d[i:i+30000]))
            self.window -= len(d[i:i+30000])

    def event(self):
        """One message of the client."""
        r = self.recv()
        if r[0] == 93:
            self.window += struct.unpack(">I", r[5:9])[0]
        elif r[0] == 20:
            self.kex(r)
        elif r[0] == 94:
            self.got += r[9:]
        elif r[0] == 80:                                 # are you still there?
            self.pings = getattr(self, "pings", 0) + 1
            self.send(b"\x52")
        elif r[0] == 98:
            n = struct.unpack(">I", r[5:9])[0]
            kind, rest = r[9:9+n], r[9+n:]
            self.asked.append((kind, rest[1:]))
            if rest[0]:
                self.send(b"\x63" + u32(0))
        elif r[0] in (96, 97, 1):
            self.asked.append((r[0], b""))
            if r[0] != 96:
                raise Gone
        return r

    def end(self, code=0):
        self.send(b"\x62" + u32(0) + st(b"exit-status") + b"\0" + u32(code))
        self.send(b"\x60" + u32(0))
        self.send(b"\x61" + u32(0))
        while True:
            self.event()

    def channel(self):
        f = self.fault
        r = self.recv()
        assert r[0] == 90
        n = 5 + 7
        _, self.window, self.most = struct.unpack(">III", r[n:n+12])
        self.got, self.asked = b"", []
        if f == "no channel":
            self.send(b"\x5c" + u32(0) + u32(1) + st(b"$RED$no$FG$ \x1b[31m") + st(b""))
            time.sleep(1)
            return
        if f == "another channel's number":
            self.send(b"\x5b" + u32(5) + u32(7) + u32(1 << 20) + u32(32768))
        elif f == "a channel for packets of nothing":
            self.send(b"\x5b" + u32(0) + u32(7) + u32(1 << 20) + u32(0))
        else:
            self.send(b"\x5b" + u32(0) + u32(7) + u32(1 << 20) + u32(32768))
        # "send" as the client numbers it: we answer to its channel 0, it to ours, 7
        self.send_yes = b"\x63" + u32(0)
        while True:
            r = self.recv()
            if r[0] != 98:
                continue
            n = struct.unpack(">I", r[5:9])[0]
            kind = r[9:9+n]
            if r[9+n]:
                self.send(self.send_yes)
            self.asked.append((kind, r[10+n:]))
            if kind in (b"exec", b"shell"):
                break
        self.program()

    def program(self):
        f = self.fault
        if f == "data for another channel":
            self.send(b"\x5e" + u32(9) + st(b"hello"))
        elif f == "a length past the packet":
            self.send(b"\x5e" + u32(0) + u32(60000) + b"hello")
        elif f == "a piece that is too large":
            self.send(b"\x5e" + u32(0) + st(b"x"*34000))
        elif f == "data after the end":
            self.send(b"\x60" + u32(0))
            self.data(b"hello")
        elif f == "a channel to us":
            self.send(b"\x5a" + st(b"x11") + u32(3) + u32(1 << 20) + u32(32768))
        elif f == "an unknown message":
            self.send(b"\xc8hello")
        elif f == "an empty message":
            self.send(b"")
        elif f == "a window past 32 bits":
            for _ in range(5):
                self.send(b"\x5d" + u32(0) + u32(0xFFFFFFFF))
            self.data(b"still here\n")
            self.end()
        elif f == "commands for the document":
            self.data(b'$WW,FileWrite("::/Home/EVIL.TXT","x",1)$ $MA,"x",LM="Bad;"$ costs $5 %s %d %n\n'
                      b"\x1b]52;c;aGVsbG8=\x07\x1b]0;title\x07\x1b[31mred\x1b[0m \xe2\x94\x80 \xff\xfe \x01\x04\x16end\n")
            self.end(3)
        elif f == "a file without a size":
            self.data(b"hello\nworld")
            self.end()
        elif f == "a file of 99 GB":
            self.data(b"99000000000\n" + b"x"*1000)
            self.end()
        elif f == "a file with more":
            self.data(b"10\n" + b"x"*20)
            self.end()
        elif f == "a file with less":
            self.data(b"10\n" + b"x"*5)
            self.end()
        elif f == "another host key later":
            self.kex(None)
            self.data(b"must not be shown\n")
            self.end()
        elif f == "new keys often":
            for i in range(12):
                self.data(b"part %d\n" % i)
                self.kex(None)
            self.end()
        elif f == "a packet that stops halfway":
            self.s.sendall(chacha(self.k_out[32:], self.seq_out, 0, u32(1000)) + b"x")
            self.hold()
        elif f == "hangs up with commands":
            self.send(b"\x01" + u32(2) + st(b'$WW,FileWrite("::/Home/EVIL.TXT","x",1)$ \x1b[31m bye') + st(b""))
        elif f == "output without an end":
            while True:
                self.data(b"All work and no play makes Jack a dull boy.\n" * 600)
        elif f == "colours without an end":
            while True:
                self.data(b"\x1b[31m" * 5000)
        elif callable(getattr(self, "play", None)):
            self.play(self)
        else:
            self.data(b"answer to " + self.asked[-1][1][4:] + b"\n")
            self.end(5)
        while True:
            self.event()


class Server:
    """Listens on a port of its own. Set .fault before each connection; .last is what happened."""

    def __init__(self):
        self.host = Ed25519PrivateKey.generate()
        self.ear = socket.create_server(("127.0.0.1", 0))
        self.port = self.ear.getsockname()[1]
        self.fault, self.play, self.last, self.error = "good", None, None, None
        threading.Thread(target=self.run, daemon=True).start()

    def run(self):
        while True:
            try:
                sock, _ = self.ear.accept()
            except OSError:
                return
            sock.settimeout(120)
            self.last, self.error = Peer(sock, self.host, self.fault), None
            self.last.play = self.play
            try:
                self.last.talk()
            except (Gone, ConnectionError, TimeoutError) as e:
                self.error = e
            except Exception as e:  # a mistake of the client's, or of this server: the test prints it
                self.error = e
            finally:
                sock.close()


# name, part of the message that CalicOS must show. Order: how far the connection gets.
FAULTS = [
    ("lines without an end", "no SSH at that address"),
    ("one endless line", "no SSH at that address"),
    ("SSH 1", "old SSH that isn't safe"),
    ("a packet of 4 GB", "something wrong"),
    ("an empty packet", "something wrong"),
    ("more padding than packet", "something wrong"),
    ("no strict exchange", "strict key exchange"),
    ("old methods", "curve25519-sha256 is missing"),
    ("old cipher", "chacha20-poly1305@openssh.com is missing"),
    ("rsa only", "ssh-ed25519 key is missing"),
    ("names that end too early", "damaged"),
    ("a name longer than memory", "damaged"),
    ("more after the end", "damaged"),
    ("8000 letters of names", "too long"),
    ("a packet slipped in", "something wrong"),
    ("a value without a secret", "gives no secret"),
    ("a value of 31 bytes", "damaged"),
    ("a host key of 5 bytes", "host key of another kind"),
    ("a signature of something else", "doesn't own the key"),
    ("somebody else's host key", "doesn't own the key"),
    ("no new keys", "no switch to the new keys"),
    ("a spoiled seal", "damaged"),
    ("a sealed packet of 4 GB", "damaged"),
    ("yes before the question", "no login service"),
    ("no channel", "opens no channel: .RED.no.FG. .[31m"),
    ("another channel's number", "no answer to opening a channel"),
    ("a channel for packets of nothing", "too small"),
    ("data for another channel", "doesn't fit"),
    ("a length past the packet", "no room for"),
    ("a piece that is too large", "no room for"),
    ("data after the end", "no room for"),
    ("a channel to us", "doesn't fit"),
    ("an unknown message", "doesn't fit"),
    ("an empty message", "something wrong"),
    ("another host key later", "another host key"),
    ("hangs up with commands", "hung up: .WW,FileWrite"),
    ("output without an end", "without an end"),
    ("colours without an end", "without an end"),
    ("messages that mean nothing", "doesn't answer"),
]

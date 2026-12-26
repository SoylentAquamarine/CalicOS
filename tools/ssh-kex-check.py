"""Checks TempleOS's SSH key exchange step by step. python tools/ssh-kex-check.py HOST PORT
(through linuxbox: run it there, or forward a port). Prints where the exchange hash goes wrong."""
import socket, struct, sys, os, hashlib
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey, X25519PublicKey
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from cryptography.hazmat.primitives import serialization as ser

def sstr(b): return struct.pack(">I", len(b)) + b
def mpint(b):
    b = b.lstrip(b"\0")
    if b and b[0] & 0x80: b = b"\0" + b
    return sstr(b)
s = socket.create_connection((sys.argv[1], int(sys.argv[2])), timeout=60)
f = s.makefile("rb")
vc = b"SSH-2.0-KexCheck_1.0"
s.sendall(vc + b"\r\n")
vs = f.readline().rstrip(b"\r\n")
print("server version", vs)
def recv():
    n = struct.unpack(">I", f.read(4))[0]; d = f.read(n); return d[1:n - d[0]]
def send(p):
    pad = 8 - (5 + len(p)) % 8
    if pad < 4: pad += 8
    s.sendall(struct.pack(">IB", 1 + len(p) + pad, pad) + p + os.urandom(pad))
names = [b"curve25519-sha256", b"ssh-ed25519", b"chacha20-poly1305@openssh.com", b"chacha20-poly1305@openssh.com",
         b"hmac-sha2-256", b"hmac-sha2-256", b"none", b"none", b"", b""]
ic = bytes([20]) + os.urandom(16) + b"".join(sstr(n) for n in names) + b"\0" + b"\0\0\0\0"
send(ic)
is_ = recv(); print("server KEXINIT", len(is_), "bytes")
eph = X25519PrivateKey.generate()
qc = eph.public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw)
send(bytes([30]) + sstr(qc))
r = recv(); assert r[0] == 31, r[0]
p = 1
def take():
    global p
    n = struct.unpack(">I", r[p:p + 4])[0]; v = r[p + 4:p + 4 + n]; p += 4 + n; return v
ks, qs, sigb = take(), take(), take()
hostpk = ks[-32:]; sig = sigb[-64:]
k = eph.exchange(X25519PublicKey.from_public_bytes(qs))
h = hashlib.sha256(sstr(vc) + sstr(vs) + sstr(ic) + sstr(is_) + sstr(ks) + sstr(qc) + sstr(qs) + mpint(k)).digest()
print("K_S", ks.hex()); print("Q_S", qs.hex()); print("K", k.hex()); print("H", h.hex())
try:
    Ed25519PublicKey.from_public_bytes(hostpk).verify(sig, h); print("SIGNATURE OK over H")
except Exception:
    print("signature BAD over H")
    for name, msg in (("K", k), ("Q_S", qs), ("Q_C", qc)):
        try: Ed25519PublicKey.from_public_bytes(hostpk).verify(sig, msg); print("  ...but it verifies over", name)
        except Exception: pass

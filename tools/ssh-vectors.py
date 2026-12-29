"""Expected results for src/System/Network/Ssh/CryptoTest.HC, from Python's cryptography library.
Usage: python tools/ssh-vectors.py OUT.TXT   (Out.TXT written by CryptoTest.HC). Prints ok/FAIL."""
import sys, hashlib
from cryptography.hazmat.primitives.asymmetric.x25519 import X25519PrivateKey
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms
from cryptography.hazmat.primitives import poly1305, serialization as ser

def fill(n, seed): return bytes((i*seed+seed*3+1) & 0xFF for i in range(n))
raw = lambda k: k.public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw)
e = {}
m = fill(1000, 7)
e["sha256_empty"] = hashlib.sha256(b"").digest(); e["sha256_abc"] = hashlib.sha256(b"abc").digest()
e["sha256_1000"] = hashlib.sha256(m).digest(); e["sha256_119"] = hashlib.sha256(m[:119]).digest()
e["sha512_empty"] = hashlib.sha512(b"").digest(); e["sha512_abc"] = hashlib.sha512(b"abc").digest()
e["sha512_1000"] = hashlib.sha512(m).digest(); e["sha512_239"] = hashlib.sha512(m[:239]).digest()
a = X25519PrivateKey.from_private_bytes(fill(32, 5)); b = X25519PrivateKey.from_private_bytes(fill(32, 9))
e["x25519_pub1"] = raw(a.public_key()); e["x25519_pub2"] = raw(b.public_key())
e["x25519_shared"] = a.exchange(b.public_key())
k = Ed25519PrivateKey.from_private_bytes(fill(32, 11))
e["ed_pub"] = raw(k.public_key()); e["ed_sig"] = k.sign(fill(100, 13))
e["ed_verify_good"] = "1"; e["ed_verify_bad"] = "0"
c = Cipher(algorithms.ChaCha20(fill(32, 17), (1).to_bytes(8, "little") + fill(8, 19)), None).encryptor()
e["chacha_150"] = c.update(fill(150, 23))
pk = fill(32, 29); pm = fill(100, 31)
e["poly_100"] = poly1305.Poly1305.generate_tag(pk, pm); e["poly_32"] = poly1305.Poly1305.generate_tag(pk, pm[:32])
e["poly_0"] = poly1305.Poly1305.generate_tag(pk, b""); e["poly_ff"] = poly1305.Poly1305.generate_tag(pk, b"\xff"*100)

got = {}
for line in open(sys.argv[1]):
    p = line.split()
    if len(p) == 2: got[p[0]] = p[1]
    elif p: print(line.strip())
bad = 0
for n, v in e.items():
    want = v if isinstance(v, str) else v.hex().upper()
    ok = got.get(n) == want
    bad += not ok
    print(("ok   " if ok else "FAIL ") + n + ("" if ok else "\n  want %s\n  got  %s" % (want, got.get(n))))
for n in got:
    if n.startswith("time"): print(n, got[n])
sys.exit(1 if bad else 0)

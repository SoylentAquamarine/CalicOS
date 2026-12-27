"""Keys for TempleOS's SSH server. Private keys never go in the repository.
  python tools/ssh-keys.py [--ip 10.0.0.X]
Makes, once: ~/.ssh/id_ed25519_templeos (this PC's key for logging in) and
~/templeos-images/keys/templeos_host (TempleOS's own key). Writes ssh/Keys.HC (git-ignored) for the
build, and adds 'templeos' (the HP, needs --ip) and 'templeos-qemu' (QEMU on linuxbox, port 2222)
to ~/.ssh/config and known_hosts, so 'ssh templeos' just works."""
import argparse, base64, os, re, subprocess
from pathlib import Path
from cryptography.hazmat.primitives import serialization as ser

home = Path.home()
access = home / ".ssh/id_ed25519_templeos"
hostkey = home / "templeos-images/keys/templeos_host"
extra = home / "templeos-images/keys/authorized.pub"   # optional: more public keys, one per line

ap = argparse.ArgumentParser()
ap.add_argument("--ip", help="the HP's address on the home network")
a = ap.parse_args()

for k, c in ((access, "templeos-access"), (hostkey, "templeos-host")):
    if not k.exists():
        k.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", c, "-f", str(k)], check=True)
        print("made", k)

def pub_raw(line):
    blob = base64.b64decode(line.split()[1])
    assert blob[4:15] == b"ssh-ed25519" and len(blob) == 51, "only ed25519 keys"
    return blob[-32:]

seed = ser.load_ssh_private_key(hostkey.read_bytes(), None).private_bytes(
    ser.Encoding.Raw, ser.PrivateFormat.Raw, ser.NoEncryption())
pubs = [Path(str(access) + ".pub").read_text().strip()]
if extra.exists():
    pubs += [l.strip() for l in extra.read_text().splitlines() if l.strip().startswith("ssh-ed25519")]
hx = lambda b: ",".join("0x%02X" % x for x in b)
keys = b"".join(pub_raw(p) for p in pubs)
Path("ssh/Keys.HC").write_text(
    "//Keys.HC - made by tools/ssh-keys.py. SECRET: never commit, never publish.\n"
    "U8 ssh_host_seed[32]={%s};\nI64 ssh_auth_num=%d;\nU8 ssh_auth_keys[%d]={%s};\n"
    % (hx(seed), len(pubs), len(keys), hx(keys)), newline="\n")
print("wrote ssh/Keys.HC with", len(pubs), "allowed key(s)")

hostpub = Path(str(hostkey) + ".pub").read_text().split()
kh = home / ".ssh/known_hosts"
khtext = kh.read_text() if kh.exists() else ""
line = "templeos %s %s\n" % (hostpub[0], hostpub[1])
if line not in khtext:
    khtext = "".join(l + "\n" for l in khtext.splitlines() if not l.startswith("templeos ")) + line
    kh.write_text(khtext)
    print("known_hosts: templeos")

cfg = home / ".ssh/config"
text = cfg.read_text() if cfg.exists() else ""
if not a.ip:	#Keep the HP's address from the last run
    m = re.search(r"Host templeos\n\s*HostName (\S+)", text)
    if m:
        a.ip = m.group(1)
text = re.sub(r"\n*# templeos-begin.*?# templeos-end\n?", "\n", text, flags=re.S).rstrip() + "\n"
block = "\n# templeos-begin (tools/ssh-keys.py)\n"
if a.ip:
    block += ("Host templeos\n    HostName %s\n    User temple\n    HostKeyAlias templeos\n"
              "    IdentityFile ~/.ssh/id_ed25519_templeos\n    IdentitiesOnly yes\n    WarnWeakCrypto no-pq-kex\n" % a.ip)
block += ("Host templeos-qemu\n    HostName localhost\n    Port 2222\n    User temple\n    ProxyJump linuxbox\n"
          "    HostKeyAlias templeos\n    IdentityFile ~/.ssh/id_ed25519_templeos\n    IdentitiesOnly yes\n"
          "    WarnWeakCrypto no-pq-kex\n# templeos-end\n")
cfg.write_text(text + block)
print("ssh config: templeos-qemu" + (", templeos -> " + a.ip if a.ip else ""))

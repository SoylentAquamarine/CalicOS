"""Finds TempleOS on the home network: asks every 10.0.0.x on port 22 for its SSH banner.
  python tools/find-templeos.py [--setup]    --setup also runs ssh-keys.py --ip <found>"""
import socket, sys, subprocess, concurrent.futures as cf

def probe(ip):
    try:
        with socket.create_connection((ip, 22), timeout=1.5) as s:
            s.settimeout(3)
            return ip, s.recv(64).decode("ascii", "replace").strip()
    except OSError:
        return ip, None

with cf.ThreadPoolExecutor(64) as ex:
    hits = [(ip, b) for ip, b in ex.map(probe, ["10.0.0.%d" % i for i in range(1, 255)]) if b and "TempleOS" in b]
for ip, b in hits:
    print(ip, b)
if not hits:
    sys.exit("TempleOS not found on 10.0.0.x")
if "--setup" in sys.argv:
    subprocess.run([sys.executable, "tools/ssh-keys.py", "--ip", hits[0][0]], check=True)

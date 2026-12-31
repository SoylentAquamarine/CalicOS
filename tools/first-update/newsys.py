#!/usr/bin/env python3
"""newsys.py pack IMAGE UPDATE_DIR TAG OUT | newsys.py serve OUT ADDRESS PORT
Pack: the new system for a computer without the updater (NewSys.HC), with the ID of the signed update in UPDATE_DIR."""
import hashlib, json, os, socket, struct, subprocess, sys
from pathlib import Path
def pack(img, upd, tag, out):
    upd = Path(upd); man = (upd / 'manifest.json').read_bytes(); files = json.loads(man)['files']
    env = dict(os.environ, MTOOLS_SKIP_CHECK='1')
    cat = lambda n: subprocess.run(['mtype', '-i', img + '@@32256', '::/' + n], check=True, env=env, stdout=subprocess.PIPE).stdout
    rows = []
    for n, r in sorted(files.items()):
        b = (upd / 'files' / n).read_bytes(); assert hashlib.sha256(b).hexdigest() == r['sha256'], n
        assert 'keys.hc' not in n.lower(), n
        if n.startswith('System/'): rows.append(('C:/SystemB/' + n[7:], b))
        if n == 'Kernel.BIN.C':
            assert b.count(b'CALICOS-DEV-') == 1 == b.count(b'CALICOS-DEV-USB!') and tag in ('NVME', 'SATA')
            rows.append(('C:/KernelB.BIN.C', b.replace(b'CALICOS-DEV-USB!', b'CALICOS-DEV-' + tag.encode())))
    ldr = cat('EFI/BOOT/BOOTX64.EFI'); assert ldr[:2] == b'MZ'; rows.append(('C:/Temp/Loader.NEW', ldr))
    body = hashlib.sha256(man).digest()[:16] + struct.pack('<Q', len(rows))
    for n, b in rows:
        assert len(n) < 190; body += n.encode().ljust(200, b'\0') + struct.pack('<Q', len(b)) + hashlib.sha256(b).digest()
    Path(out).write_bytes(b'CALNEW01' + struct.pack('<Q', len(body)) + hashlib.sha256(body).digest() + body + b''.join(b for _, b in rows))
    print(out, len(rows), 'files', Path(out).stat().st_size, 'bytes, loader', len(ldr), 'id', hashlib.sha256(man).hexdigest()[:16])
def serve(out, address, port):
    b = Path(out).read_bytes(); s = socket.socket(); s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1); s.bind((address, int(port))); s.listen(2)
    while True:
        c, a = s.accept(); c.settimeout(300)
        try: c.sendall(b); c.shutdown(1); c.recv(1); print('sent to', a[0], flush=True)
        except OSError as e: print(a[0], e, flush=True)
        c.close()
{'pack': pack, 'serve': serve}[sys.argv[1]](*sys.argv[2:])

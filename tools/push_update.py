#!/usr/bin/env python3
"""Update CalicOS computers over the network, without a stick:
  python3 -B tools/push_update.py IMAGE --key KEY --version 0.1.1 [--hosts templeos templemac] [--address OURS] [--look]

Packs and signs IMAGE, serves it, and lets each host's own updater (System/Update) build the new version
beside the one that runs. Then the host restarts and tries it once. It stays only if desktop, disk and network
work for two minutes. Otherwise the host goes back by itself. One host after the other: the next one starts only when
the one before kept its new version. Hosts are names in ~/.ssh/config. --look: only say what each one runs.
"""
import argparse
import datetime
import re
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
LOOK = r'''U0 PuLook()
{
  CHashExport *e=HashFind("SlotTrying",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  I64 (*trying)();
  U8 rec[512];
  I64 (*info)(U8 *rec);
  CBlkPool *bp=sys_code_bp;
  trying=NULL;
  if (e) trying=e->val;
  e=HashFind("SlotInfo",Fs->hash_table,HTT_EXPORT_SYS_SYM);
  if (!e || !trying) {"PU old\n";return;}
  info=e->val;
  (*info)(rec);
  "PU up %d used %d of %d MB net %d active %d state %d trying %d\n",ToI64(tS),bp->used_u8s>>20,bp->alloced_u8s>>20,net.up,rec[20],rec[22],(*trying)();
}
PuLook;'''
START = r'''FileWrite("::/etc/Update.TXT","%s",%d);
U0 PuGo(I64)
{
  U8 *st;
  Del("::/Logs/Push.TXT",FALSE);  // Permanent cleanup, including on older hosts.
  if (UpdInstall) st=StrNew("ready"); else st=MStrPrint("no: %%s",upd.err);
  FileWrite("::/Logs/Push.TXT",st,StrLen(st));
  Free(st);
}
Spawn(&PuGo,NULL,"Push");'''
TEXT = r'''U8 *pt=NULL;if (FileFind("::/Logs/Push.TXT")) pt=FileRead("::/Logs/Push.TXT");if (pt) "PU said %s\n",pt; else "PU busy %d of %d\n",upd.done,upd.bytes;'''


def ssh(host, code, tries=6):
    """Its answer. ssh gives 255 when the connection failed, then nothing ran."""
    for i in range(tries):
        try:
            r = subprocess.run(["ssh", "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", host, code],
                               capture_output=True, timeout=60)
            if r.returncode != 255:
                return r.stdout.decode(errors="replace")
        except subprocess.TimeoutExpired:
            pass
        time.sleep(3)
    return ""


def look(host, tries=6):
    m = re.search(r"PU (.*)", ssh(host, LOOK, tries))
    return m[1] if m else "no answer"


def update(host, address, port):
    before = look(host)
    print(f"{host}: {before}", flush=True)
    m = re.search(r"active (\d) state (\d)", before)
    if not m or m[2] != "0":
        return "not ready for an update"
    ask = f"{address} {port}"
    # In Adam's name space, where the updater is loaded, so it goes on when this connection closes
    ssh(host, START % (ask + r"\n", len(ask) + 1))
    end, said = time.time() + 1200, ""
    while time.time() < end and not said:
        time.sleep(5)
        m = re.search(r"PU said (.*)", ssh(host, TEXT))
        said = m[1].strip() if m else ""
    print(f"{host}: {said or 'no result after 20 minutes'}", flush=True)
    if said != "ready":
        return said or "no result"
    active = re.search(r"active (\d)", before)[1]
    ssh(host, 'Spawn(&Reboot,NULL,"Reboot");', 1)
    time.sleep(20)
    end = time.time() + 480
    while time.time() < end:
        now = look(host, 1)
        m = re.search(r"active (\d) state (\d)", now)
        if m and m[2] == "0":
            print(f"{host}: {now}", flush=True)
            return "" if m[1] != active else "went back to the old version"
        time.sleep(8)
    return "didn't answer within 8 minutes after the restart"


def own_address():
    """This computer's address in the home network. It changes, so it is looked up; nothing is sent."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("10.0.0.240", 9))
            return s.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path, nargs="?")
    p.add_argument("--key", type=Path)
    p.add_argument("--version")
    p.add_argument("--hosts", nargs="+", default=["templeos", "templemac"])
    p.add_argument("--address", default=own_address(), help="this computer's address, as the machines see it")
    p.add_argument("--port", type=int, default=8770)
    p.add_argument("--look", action="store_true")
    a = p.parse_args()
    if a.look:
        for h in a.hosts:
            print(f"{h}: {look(h)}")
        return 0
    if not (a.image and a.key and a.version):
        p.error("IMAGE, --key and --version are needed")
    with tempfile.TemporaryDirectory() as d:
        subprocess.run([sys.executable, "-B", ROOT / "tools/make_update.py", "make", a.image, f"{d}/update", "--key", a.key,
                        "--version", a.version, "--date", datetime.date.today().isoformat(), "--allow-missing-notes"],
                       check=True)
        log = open(Path.home() / "upd/push-server.txt", "w")  # Its errors once went nowhere, and "refused" was all we knew
        server = subprocess.Popen([sys.executable, "-B", ROOT / "tools/update_server.py", f"{d}/update",
                                   "--address", a.address, "--port", str(a.port)], stdout=log, stderr=log)
        # It looks at every file before it listens. On a busy computer that took longer than the second
        # we once waited, and the machine was refused.
        begun, up = time.time(), False
        while not up and server.poll() is None and time.time() < begun + 120:
            try:
                socket.create_connection((a.address, a.port), 2).close()
                up = True
            except OSError:
                time.sleep(0.2)
        if not up:
            print(f"the update server didn't start, see {log.name}")
            server.kill()
            server.wait()
            return 1
        print(f"the update server answers after {time.time() - begun:.1f} s", flush=True)
        try:
            for h in a.hosts:
                if why := update(h, a.address, a.port):
                    print(f"{h}: FAILED, {why}. The others were not touched.")
                    return 1
        finally:
            if server.poll() is not None:
                print(f"the update server had stopped by itself, see {log.name}")
            server.kill()
            server.wait()
    print("all updated")
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""CalicOS's own SSH server in QEMU, called by OpenSSH: python3 -B tools/tests/ssh_server_vm.py IMAGE [--inject]

The keys are made for this run, in build/ssh_server. ssh/Keys.HC, ~/.ssh and the real keys are not used. The
server listens inside QEMU only; a port of this computer's loopback leads to it.
"""
import base64
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

from cryptography.hazmat.primitives import serialization as ser

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests.ssh_guest import Guest  # noqa: E402

FAILED = []


def say(ok, what, more=""):
    print("ok  " if ok else "FAIL", what, "" if ok else str(more)[-700:], flush=True)
    if not ok:
        FAILED.append(what)


def keys_file(folder):
    """What tools/ssh-keys.py makes, from keys of our own."""
    for name in ("host", "user", "stranger"):
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "test", "-f", folder / name], check=True)
    seed = ser.load_ssh_private_key((folder / "host").read_bytes(), None).private_bytes(
        ser.Encoding.Raw, ser.PrivateFormat.Raw, ser.NoEncryption())
    pub = base64.b64decode((folder / "user.pub").read_text().split()[1])[-32:]
    (folder / "known").write_text("calicos " + " ".join((folder / "host.pub").read_text().split()[:2]) + "\n")

    def numbers(b):
        return ",".join(f"0x{c:02X}" for c in b)
    return (f"U8 ssh_host_seed[32]={{{numbers(seed)}}};\nI64 ssh_auth_num=1;\n"
            f"U8 ssh_auth_keys[32]={{{numbers(pub)}}};\n").encode()


def main():
    image = Path(sys.argv[1]).resolve()
    folder = ROOT / "build/ssh_server"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    with socket.create_server(("127.0.0.1", 0)) as s:
        port = s.getsockname()[1]
    guest = Guest(image, folder, "--inject" in sys.argv, extra=[("etc/ssh/Keys.HC", keys_file(folder))],
                  nic=f"user,model=e1000,hostfwd=tcp:127.0.0.1:{port}-:22")

    def ssh(*command, key="user", text=None, seconds=60, more=()):
        return subprocess.run(
            ["ssh", "-F", "none", "-p", str(port), "-i", folder / key, "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none",
             "-o", f"UserKnownHostsFile={folder}/known", "-o", "GlobalKnownHostsFile=none", "-o", "HostKeyAlias=calicos",
             "-o", "StrictHostKeyChecking=yes", "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", *more, "temple@127.0.0.1",
             *command], input=text, capture_output=True, text=True, timeout=seconds, encoding="latin-1")

    try:
        log = guest.log()
        say("Compile error" not in log, "no compile errors at the start", log)
        for _ in range(60):                 # loaded early, listening late
            if "ssh-ok" in (r := ssh('"ssh-ok\\n";')).stdout:
                break
            time.sleep(1)
        say("ssh-ok" in r.stdout and r.returncode == 0, "OpenSSH logs in and runs Calico C", r)
        r = subprocess.run([sys.executable, "-B", ROOT / "tools/ssh-kex-check.py", "127.0.0.1", str(port)],
                           capture_output=True, text=True, timeout=60)
        say("SIGNATURE OK over H" in r.stdout, "ssh-kex-check.py: the key exchange, step by step", r)
        r = ssh('"no\\n";', key="stranger")
        say(r.returncode == 255 and "no\n" not in r.stdout and "denied" in r.stderr.lower(), "another key is refused", r)
        r = ssh('"a\\n";throw(\'Bad\');')
        say(r.returncode == 1 and "a\n" in r.stdout, "an exception gives exit code 1", r)
        r = ssh('I64 x=;')
        say(r.returncode == 1 and "rror" in r.stdout + r.stderr, "a compile error gives exit code 1", r)
        t = time.time()
        r = ssh('I64 i;for (i=0;i<3000;i++) "line %d of many\\n",i;')
        say(r.returncode == 0 and all(f"line {i} of many\n" in r.stdout.replace("\r", "") for i in (0, 1500, 2999)),
            f"3000 lines of answer in {time.time()-t:.1f} s", r)
        r = ssh(text='I64 y=6*7;\n"y is %d\\n",y;\n\x04')
        say("y is 42" in r.stdout, "a prompt that keeps its variables", r)
        for cipher in ("aes256-ctr",):
            r = ssh('"no\\n";', more=("-c", cipher))
            say(r.returncode == 255 and "no\n" not in r.stdout, f"{cipher} is refused", r)
        r = ssh('"again\\n";', more=("-o", "RekeyLimit=1K"))
        print("note a client that wants new keys at once:", r.returncode, (r.stdout + r.stderr).strip()[:200])
        r = ssh('"still\\n";')
        say("still" in r.stdout, "and it still works afterwards", r)
        # both directions at once: the client's SshRun must not have replaced the server's
        with socket.create_connection(("127.0.0.1", port), timeout=20) as s:  # a stranger's name for their program
            s.sendall(b"SSH-2.0-$RED$x$FG$ \x1b[31m\r\n")
            s.recv(100)
            time.sleep(1)
        r = ssh('SshRep;')
        say("client SSH-2.0-.RED.x.FG. .[31m" in r.stdout, "commands for the document in the log are only text", r)
        say(r.returncode == 0 and len(r.stdout) > 20, "SshRep", r)
        guest.do('ExeFile("::/System/Network/Ssh/CryptoTest.HC");')
        out = guest.ask('rb=FileRead("C:/Home/Dev/Out.TXT");')
        (folder / "Out.TXT").write_text(out)
        r = subprocess.run([sys.executable, "-B", ROOT / "tools/ssh-vectors.py", folder / "Out.TXT"], capture_output=True, text=True)
        n = len(re.findall("^ok ", r.stdout, re.M))
        say("FAIL" not in r.stdout and n >= 20, f"ssh-vectors.py: {n} results of the arithmetic", r.stdout)
    finally:
        guest.stop()
        (folder / "disk.raw").unlink(missing_ok=True)
    print(f"{len(FAILED)} failed" if FAILED else "all passed")
    return bool(FAILED)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Hand test jobs to the CalicOS computers that have the test worker switched on (docs/BUILD.md, "The test worker").

  worker.py setup NAME HOST IP         make a computer known; prints its etc/Worker.TXT (HOST: its name for ssh and onbox)
  worker.py serve                      answer the computers, until ended
  worker.py add FILE... [--for NAME] [--limit 120] [--harmless] [--run FILE] [--kind ring0|ring3|restart] [--name TEXT]
  worker.py list [-n 20]               the newest jobs and the computers
  worker.py show NUMBER                all about one job, with its output
  worker.py hold NAME|all              give no more jobs to it, and wait until the one that runs has ended
  worker.py release NAME|all

ring0: compiled and run with full rights. ring3: behind the walls, as a person's own program; a FILE.TXT is typed there
line by line. restart: only that.
The first FILE is run unless --run says otherwise. A job without --harmless only goes to a computer with a watchdog.
While a job runs on a computer its lock of ~/bin/onbox is taken; while somebody else has that, it gets no job.
A job is handed out once. If nothing is heard of it, it ends as "no answer".
Everything is in ~/.calicos-worker: the private key (only for this), the computers, a folder for each job.
"""
import argparse
import fcntl
import hashlib
import json
import os
import re
import shutil
import socket
import sys
import threading
import time
from pathlib import Path

from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
from cryptography.hazmat.primitives.serialization import Encoding, PublicFormat

HOME = Path(os.environ.get("WORKER_DIR", Path.home() / ".calicos-worker"))
LOCKS = Path(os.environ.get("WORKER_LOCKS", Path.home() / ".vmslots"))
PORT = 8771
NAME = re.compile(r"[A-Za-z0-9_-][A-Za-z0-9_.-]{0,36}")
KINDS = ("ring0", "ring3", "restart")
AFTER = 420        # seconds after its limit in which a job may still be reported: a restart takes a while
OUT_MAX = 0x40000


def own_address():
    """This computer's address in the home network, on its way out. It changes, so it is looked up; nothing is sent."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        try:
            s.connect(("192.0.2.1", 9))
            return s.getsockname()[0]
        except OSError:
            return "127.0.0.1"


def write(path, text):
    new = path.with_name(path.name + ".new")
    new.write_text(text)
    new.replace(path)


def private_key():
    path = HOME / "key"
    if not path.exists():
        HOME.mkdir(mode=0o700, parents=True, exist_ok=True)
        fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
        with os.fdopen(fd, "wb") as f:
            f.write(Ed25519PrivateKey.generate().private_bytes_raw())
    if path.stat().st_mode & 0o77:
        sys.exit(f"{path} must belong to you alone: chmod 600")
    return Ed25519PrivateKey.from_private_bytes(path.read_bytes())


def public_hex():
    return private_key().public_key().public_bytes(Encoding.Raw, PublicFormat.Raw).hex()


def computers():
    try:
        return json.loads((HOME / "computers.json").read_text())
    except FileNotFoundError:
        return {}


def jobs():
    """Number and folder of every job, in order."""
    return sorted((int(p.name), p) for p in (HOME / "jobs").glob("*") if p.name.isdigit())


def load(folder):
    return json.loads((folder / "job.json").read_text())


def all_jobs():
    """Number, folder and job of each. Somebody may delete one at any moment, also between two steps of this."""
    for number, folder in jobs():
        try:
            yield number, folder, load(folder)
        except FileNotFoundError:
            pass


def plain(text, most):
    """Text from another computer, perhaps from a program there: nothing that a terminal would obey."""
    return "".join(x if x.isprintable() and x < "\x7f" or x in "\n\t" else "." for x in text[:most])


def save(folder, job):
    write(folder / "job.json", json.dumps(job, indent=1))


def add(files, kind="ring0", limit=120, harmless=False, target=None, run=None, title=None):
    """files: paths, or (name, bytes). Returns the job's number."""
    data = [f if isinstance(f, tuple) else (Path(f).name, Path(f).read_bytes()) for f in files]
    if kind not in KINDS or not 1 <= limit <= 600:
        raise ValueError("no such kind, or a limit that isn't 1 to 600")
    if kind == "restart":
        data, run, harmless = [], "none", True
    elif not data:
        raise ValueError("a job needs a file")
    names = [n for n, _ in data]
    run = run or names[0]
    if len(names) > 64 or len({n.lower() for n in names}) != len(names) or not all(map(NAME.fullmatch, [*names, run])):
        raise ValueError("at most 64 files, each with a plain name of its own of 37 letters at most")
    if kind != "restart" and run not in names:
        raise ValueError(f"{run} isn't among the files")
    if target and target not in computers():
        raise ValueError(f"no computer {target}: see setup")
    top = HOME / "jobs"
    top.mkdir(parents=True, exist_ok=True)
    with open(HOME / "add.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        last = HOME / "last-number"     # never one that was there before, also when old jobs were deleted
        number = max([n for n, _ in jobs()] + [int(last.read_text()) if last.exists() else 0]) + 1
        write(last, str(number))
        new = top / "new"
        shutil.rmtree(new, ignore_errors=True)
        (new / "files").mkdir(parents=True)
        for n, d in data:
            (new / "files" / n).write_bytes(d)
        save(new, {"number": number, "title": title or run, "kind": kind, "limit": limit, "harmless": harmless, "for": target,
                   "run": run, "files": names, "state": "waiting", "added": time.time()})
        new.rename(top / str(number))
    return number


class Server:
    def __init__(self, address, port):
        self.key = private_key()
        self.lock = threading.Lock()
        self.held = {}          # computer: the open lock file
        self.seen = {}
        self.ear = socket.create_server((address, port))
        for _, _, job in all_jobs():
            if job["state"] == "running":       # this server was started again meanwhile
                self.take(job["on"], job["number"])
        threading.Thread(target=self.watch, daemon=True).start()

    def say(self, text):
        print(time.strftime("%H:%M:%S"), text, flush=True)

    def take(self, name, number):
        """The lock of onbox. False: somebody else uses the computer."""
        if name in self.held:
            return True
        host = computers()[name]["host"]
        f = open(LOCKS / f"box-{host}.lock", "a")
        try:
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            f.close()
            return False
        (LOCKS / f"box-{host}.who").write_text(f"test worker, job {number}, since {time.strftime('%H:%M')}\n")
        self.held[name] = f
        return True

    def free(self, name):
        f = self.held.pop(name, None)
        if f:
            (LOCKS / f"box-{computers()[name]['host']}.who").unlink(missing_ok=True)
            f.close()

    def running(self, name=None):
        for _, folder, job in reversed(list(all_jobs())):
            if job["state"] == "running" and name in (None, job["on"]):
                yield folder, job

    def watch(self):
        """Jobs that nobody will ever report"""
        while True:
            time.sleep(5)
            with self.lock:
                try:
                    self.late()
                except (OSError, ValueError) as e:      # This thread must live: it gives the computers free again
                    self.say(f"looking for late jobs: {type(e).__name__}: {e}")

    def late(self):
        for folder, job in self.running():
            if time.time() > job["given"] + job["limit"] + AFTER:
                self.ended(folder, job, "no answer")

    def ended(self, folder, job, how):
        job.update(state="done", how=how, ended=time.time())
        try:
            save(folder, job)
        except FileNotFoundError:       # Deleted meanwhile: the computer is free all the same
            pass
        self.free(job["on"])
        self.say(f"{job['on']}: job {job['number']} ({job['title']}): {how}")

    def next(self, c, name, nonce, dog, build):
        for folder, job in self.running(name):  # it asks for another one, so it isn't working on that
            self.ended(folder, job, "refused, or the computer forgot it")
        if (HOME / f"hold-{name}").exists():
            return c.sendall(b"NONE 15\n")
        for number, folder, job in all_jobs():
            if job["state"] != "waiting" or job["for"] not in (None, name) or not (job["harmless"] or dog):
                continue
            if not self.take(name, number):
                return c.sendall(b"NONE 15\n")
            data = [(n, (folder / "files" / n).read_bytes()) for n in job["files"]]
            head = f"CalicOS-Job-1\nanswer {nonce}\nfor {name}\nnumber {number}\nkind {job['kind']}\nlimit {job['limit']}\n" \
                   f"harmless {int(job['harmless'])}\nrun {job['run']}\nfiles {len(data)}\n"
            head += "".join(f"file {n} {len(d)} {hashlib.sha256(d).hexdigest()}\n" for n, d in data) + "end\n"
            head = head.encode()
            # Before it is sent: whatever happens now, it is never handed out again
            job.update(state="running", on=name, given=time.time(), build=build)
            save(folder, job)
            self.say(f"{name}: job {number} ({job['title']}) goes out")
            return c.sendall(b"JOB %d\n" % len(head) + self.key.sign(head) + head + b"".join(d for _, d in data))
        return c.sendall(b"NONE 15\n")

    def done(self, c, read, name, number, ms, out, note, build, how):
        if max(out, note) > OUT_MAX:
            return None
        out, note = read(out), read(note)
        folder = HOME / "jobs" / str(number)
        try:
            job = load(folder)
        except FileNotFoundError:
            job = {}
        if job.get("on") == name:               # also one that was given up before
            (folder / "out.txt").write_bytes(out)
            if note:
                (folder / "note.txt").write_bytes(note)
            job.update(ms=ms, build=build)
            self.ended(folder, job, plain(how, 200))
        return c.sendall(b"OK\n")

    def says(self, c, name, text):
        """It asks for no jobs, and why: a pause isn't a hang. Forgotten as soon as it asks again"""
        text = "".join(x for x in text if " " <= x <= "~")[:120].removeprefix("Waiting: ").rstrip(".")
        mark = HOME / f"says-{name}"
        if not mark.exists() or load_says(name)[0] != text:
            write(mark, json.dumps([text, time.time()]))
            self.say(f"{name}: {text}")
        return c.sendall(b"OK\n")

    def answer(self, c, ip):
        with c:
            c.settimeout(30)
            f = c.makefile("rb")

            def read(n):
                data = f.read(n)
                if len(data) != n:
                    raise OSError("the connection broke off")
                return data
            try:
                line = f.readline(1000).decode("latin-1").rstrip("\n")
                word, name, *rest = line.split(" ")
                if computers().get(name, {}).get("ip") != ip:
                    return self.say(f"{ip} isn't known as {name[:40]!r}")
                # Its output first: one slow computer mustn't keep the other waiting
                if word == "DONE":
                    number, ms, out, note, build = *map(int, rest[:4]), rest[4]
                    if max(out, note) > OUT_MAX:
                        return None
                    data = [read(out), read(note)]
                with self.lock:
                    self.seen[name] = time.time()
                    (HOME / f"seen-{name}").touch()
                    if word == "SAYS":
                        self.says(c, name, " ".join(rest[1:]))
                    elif word == "NEXT":
                        (HOME / f"says-{name}").unlink(missing_ok=True)
                        self.next(c, name, rest[0], rest[1] == "1", rest[2])
                    elif word == "DONE":
                        self.done(c, lambda n: data.pop(0), name, number, ms, out, note, build, " ".join(rest[5:]))
            except (OSError, ValueError, IndexError) as e:
                self.say(f"{ip}: {e}")

    def run(self):
        while True:
            c, (ip, _) = self.ear.accept()
            threading.Thread(target=self.answer, args=(c, ip), daemon=True).start()


def load_says(name):
    """What it said about its pause, and since when"""
    try:
        return json.loads((HOME / f"says-{name}").read_text())
    except FileNotFoundError:
        return None, 0


def row(job):
    when = time.strftime("%d %b %H:%M", time.localtime(job.get("given", job["added"])))
    took = f" {job['ms'] / 1000:.1f} s" if "ms" in job else ""
    return f"{job['number']:6} {when}  {job.get('on') or job['for'] or 'any':8} {job['title'][:34]:34} {job.get('how', job['state'])}{took}"


def hold(names, on):
    for name in names:
        mark = HOME / f"hold-{name}"
        if on:
            mark.touch()
        else:
            mark.unlink(missing_ok=True)
    while on and (left := [j for _, _, j in all_jobs() if j["state"] == "running" and j["on"] in names]):
        print("waiting for:", row(left[0]), flush=True)
        time.sleep(3)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = p.add_subparsers(dest="what", required=True)
    s = sub.add_parser("setup")
    s.add_argument("name")
    s.add_argument("host")
    s.add_argument("ip")
    s = sub.add_parser("serve")
    s.add_argument("--address", default=own_address())
    s.add_argument("--port", type=int, default=PORT)
    s = sub.add_parser("add")
    s.add_argument("files", nargs="*")
    s.add_argument("--for", dest="target")
    s.add_argument("--limit", type=int, default=120)
    s.add_argument("--harmless", action="store_true")
    s.add_argument("--run")
    s.add_argument("--kind", choices=KINDS, default="ring0")
    s.add_argument("--name")
    s = sub.add_parser("list")
    s.add_argument("-n", type=int, default=20)
    s = sub.add_parser("show")
    s.add_argument("number", type=int)
    for what in ("hold", "release"):
        sub.add_parser(what).add_argument("name")
    a = p.parse_args()
    if a.what == "setup":
        if not re.fullmatch(r"[a-z0-9-]{1,31}", a.name):
            p.error("NAME: small letters, digits and -")
        key = public_hex()
        write(HOME / "computers.json", json.dumps({**computers(), a.name: {"host": a.host, "ip": a.ip}}, indent=1))
        print(f"address {own_address()} {PORT}\nname {a.name}\nkey {key}\non")
    elif a.what == "serve":
        server = Server(a.address, a.port)
        server.say(f"on {a.address}:{a.port}")
        server.run()
    elif a.what == "add":
        print(add(a.files, a.kind, a.limit, a.harmless, a.target, a.run, a.name))
    elif a.what == "list":
        for name, c in computers().items():
            seen = HOME / f"seen-{name}"
            ago = f"{time.time() - seen.stat().st_mtime:.0f} s ago" if seen.exists() else "never"
            text, since = load_says(name)
            pause = f"{text}, paused since {time.strftime('%H:%M', time.localtime(since))}, " if text else ""
            print(f"{name}: {c['host']} {c['ip']}, {pause}heard {ago}{', held' if (HOME / f'hold-{name}').exists() else ''}")
        for _, _, job in list(all_jobs())[-a.n:]:
            print(row(job))
    elif a.what == "show":
        folder = HOME / "jobs" / str(a.number)
        print((folder / "job.json").read_text())
        for n in ("out.txt", "note.txt"):
            if (folder / n).exists():
                print(f"--- {n}\n{plain((folder / n).read_text('latin-1'), None)}")
    else:
        names = list(computers()) if a.name == "all" else [a.name]
        if a.name not in computers() and a.name != "all":
            p.error("no such computer")
        hold(names, a.what == "hold")


if __name__ == "__main__":
    try:
        main()
    except ValueError as e:
        sys.exit(f"worker.py: {e}")

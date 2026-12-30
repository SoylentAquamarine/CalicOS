"""Record with qemu-args BASE OVERLAY LOG --bus sata (q35), nvme or usb.
This creates both new files and prints shell-quoted QEMU arguments. Stop
recording cleanly before reading. Use the same immutable raw BASE throughout.
Cuts N+K complete N entries then K sectors of the next write. Discard reads
as zero in this model. Only flush and FUA flags actually logged are honored.
The format has no checksum, so silent data damage cannot be detected.
"""

import argparse
from collections import deque
import concurrent.futures
import json
import math
import os
from pathlib import Path
import random
import shlex
import shutil
import signal
import struct
import subprocess
import sys
import tempfile
import threading
import time
from typing import NamedTuple

BLOCK = 512
MAGIC = 0x6A736677736872
FLUSH, FUA, DISCARD, MARK, METADATA = 1, 2, 4, 8, 16
FLAGS = {FLUSH: "flush", FUA: "FUA", DISCARD: "discard", MARK: "mark",
         METADATA: "metadata"}
CHUNK = 1024 * 1024
ZEROES = bytes(CHUNK)
DEVICES = {
    "sata": ["ide-hd,bus=ide.0,drive=pcdisk"],
    "nvme": ["nvme,serial=powercut,drive=pcdisk"],
    "usb": ["qemu-xhci,id=pcusb", "usb-storage,bus=pcusb.0,drive=pcdisk"],
}


def disk_size(base):
    size = base.stat().st_size
    if not base.is_file() or not size or size % BLOCK:
        raise ValueError("base must be a nonempty sector-aligned raw file")
    return size


def qemu_args(base, overlay, log, bus):
    """Reserve fresh paths exclusively so neither input nor old logs get reset."""
    disk_size(base)
    base = base.resolve()
    overlay = overlay.absolute()
    log = log.absolute()
    overlay.touch(exist_ok=False)
    try:
        log.touch(exist_ok=False)
        try:
            subprocess.run(["qemu-img", "create", "-q", "-f", "qcow2",
                            "-F", "raw", "-b", str(base), str(overlay)],
                           check=True, timeout=15)
        except BaseException:
            log.unlink(missing_ok=True)
            raise
    except BaseException:
        overlay.unlink(missing_ok=True)
        raise

    # JSON preserves spaces and commas. Put the filter above qcow2 so
    # guest writes are recorded without qcow2 allocation metadata.
    # no-flush: the guest's flushes are logged, but this computer's own disk
    # need not be waited for each time. That made a recording 100 times slower.
    graph = {"driver": "blklogwrites", "node-name": "pcdisk",
             "log-sector-size": BLOCK, "log-super-update-interval": 1,
             "log": {"driver": "file", "filename": str(log),
                     "cache": {"no-flush": True}},
             "file": {"driver": "qcow2", "discard": "unmap",
                      "file": {"driver": "file", "filename": str(overlay),
                               "cache": {"no-flush": True}},
                      "backing": {"driver": "raw", "read-only": True,
                                  "file": {"driver": "file", "filename": str(base)}}},
             "discard": "unmap"}
    args = ["-blockdev", json.dumps(graph)]
    for device in DEVICES[bus]:
        args.extend(["-device", device])
    return args


class Entry(NamedTuple):
    sector: int
    blocks: int
    flags: int
    offset: int

    @property
    def write(self):
        return self.blocks and not self.flags & (DISCARD | MARK)


def read_log(path, size=None):
    """Index only headers. Payloads can be much larger than memory."""
    entries = []
    with path.open("rb") as f:
        length = os.fstat(f.fileno()).st_size
        if length < BLOCK:
            raise ValueError("truncated superblock")
        magic, version, count, unit = struct.unpack("<QQQI", f.read(28))
        if magic != MAGIC or version != 1:
            raise ValueError("bad dm-log-writes magic or version")
        if unit != BLOCK:
            raise ValueError(f"unsupported sector size {unit}, expected 512")
        offset = BLOCK
        for i in range(count):
            where = f"entry {i+1} at byte {offset}"
            f.seek(offset)
            header = f.read(BLOCK)
            if len(header) != BLOCK:
                raise ValueError(f"{where}: truncated header")
            sector, blocks, flags, extra = struct.unpack_from("<4Q", header)
            offset += BLOCK
            entry = Entry(sector, blocks, flags, offset)
            if flags & ~sum(FLAGS):
                raise ValueError(f"{where}: unknown flags {flags:#x}")
            # Marks carry text inside the header. Discards describe a range
            # but consume no payload sectors.
            if flags & MARK:
                if flags != MARK or blocks or extra > BLOCK - 32:
                    raise ValueError(f"{where}: invalid mark")
            elif extra or (not blocks and flags != FLUSH):
                raise ValueError(f"{where}: invalid count or data length")
            if blocks and (sector + blocks > 2**64 or
                           size is not None and (sector + blocks) * BLOCK > size):
                raise ValueError(f"{where}: range outside disk")
            if entry.write:
                offset += BLOCK * blocks
                if offset > length:
                    raise ValueError(f"{where}: truncated write payload")
            entries.append(entry)
        if length != offset:
            raise ValueError(f"unexpected trailing data after {count} entries")
    return entries


class Cut(NamedTuple):
    n: int
    blocks: int = 0

    def __str__(self):
        return f"{self.n}+{self.blocks}" if self.blocks else str(self.n)

    def validate(self, entries):
        if not 0 <= self.n <= len(entries):
            raise ValueError(f"entry count out of range: {self}")
        if self.blocks and (self.n == len(entries) or not entries[self.n].write
                            or not 0 < self.blocks < entries[self.n].blocks):
            raise ValueError(f"cut must be inside a write: {self}")


def points(entries):
    for i, entry in enumerate(entries):
        if entry.write and entry.blocks > 1:
            yield Cut(i, 1)
            if entry.blocks // 2 > 1:
                yield Cut(i, entry.blocks // 2)
        yield Cut(i + 1)


def copy_bytes(source, target, length, sparse=False, stop=None):
    while length:
        if stop is not None and stop.is_set():
            raise InterruptedError("cancelled")
        amount = min(length, CHUNK)
        data = source.read(amount) if source else bytes(amount)
        if len(data) != amount:
            raise ValueError("input truncated during replay")
        # Only skip zeroes while copying into an empty image. A zero
        # write or discard must overwrite any previous data at that LBA.
        if sparse and data == ZEROES[:amount]:
            target.seek(amount, 1)
        else:
            target.write(data)
        length -= amount


def make(base, log, entries, cut, out, seed=None, stop=None):
    cut.validate(entries)
    rng = random.Random(seed)
    durable = next((i for i in range(cut.n - 1, -1, -1)
                    if entries[i].flags & FLUSH), -1)
    with base.open("rb") as src, log.open("rb") as records:
        size = disk_size(base)
        dest = out.open("xb")
        try:
            with dest:
                copy_bytes(src, dest, size, sparse=True, stop=stop)
                dest.truncate(size)
                for i in range(cut.n + bool(cut.blocks)):
                    entry = entries[i]
                    blocks = cut.blocks if i == cut.n else entry.blocks
                    if not blocks:
                        continue
                    if seed is not None and i > durable and entry.write and not (
                            entry.flags & FUA) and rng.getrandbits(1):
                        continue
                    dest.seek(entry.sector * BLOCK)
                    records.seek(entry.offset)
                    copy_bytes(records if entry.write else None, dest,
                               blocks * BLOCK, stop=stop)
        except BaseException:
            out.unlink(missing_ok=True)
            raise


def check(command, disk, timeout, stop):
    # A private process group covers child processes too. Keep output on
    # disk to avoid a pipe deadlock or unbounded memory use by a noisy check.
    argv = [arg.replace("{disk}", str(disk)) for arg in command]
    with tempfile.TemporaryFile(dir=disk.parent) as output:
        proc = subprocess.Popen(argv, start_new_session=True, stdin=subprocess.DEVNULL,
                                stdout=output, stderr=subprocess.STDOUT)
        deadline = time.monotonic() + timeout
        try:
            while proc.poll() is None:
                left = deadline - time.monotonic()
                if left <= 0 or stop.wait(min(left, .05)):
                    break
        finally:
            try:
                os.killpg(proc.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            timed_out = proc.returncode is None
            proc.wait(timeout=5)
        if timed_out or proc.returncode:
            output.seek(max(0, os.fstat(output.fileno()).st_size - 8192))
            tail = output.read().decode(errors="replace").splitlines()[-10:]
            return "\n".join(["timeout" if timed_out else f"exit {proc.returncode}", *tail])


def run(args, entries, cuts):
    command = shlex.split(args.check)
    if not command or "{disk}" not in args.check:
        raise ValueError("--check needs a command with {disk}")
    if not math.isfinite(args.timeout) or args.timeout <= 0 or args.jobs < 1:
        raise ValueError("jobs and timeout must be positive")
    work = args.work.resolve()
    work.mkdir(parents=True, exist_ok=True)
    needed = min(len(cuts), args.jobs) * disk_size(args.base)
    if shutil.disk_usage(work).free < needed:
        raise ValueError(f"insufficient space in {work}, need {needed} bytes")
    stop = threading.Event()

    def test(cut):
        if stop.is_set():
            return
        try:
            with tempfile.TemporaryDirectory(dir=work, prefix="powercut-") as directory:
                disk = Path(directory) / "disk.raw"
                make(args.base, args.log, entries, cut, disk, args.drop_unflushed, stop)
                if not stop.is_set():
                    return check(command, disk, args.timeout, stop)
        except (OSError, ValueError, subprocess.SubprocessError) as exc:
            return str(exc)

    failures = 0
    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        try:
            # Bound queued futures too, even for logs with millions of cuts.
            pending = deque()
            remaining = iter(cuts)
            for _ in range(min(args.jobs, len(cuts))):
                pending.append(pool.submit(test, next(remaining)))
            for cut in cuts:
                error = pending.popleft().result()
                following = next(remaining, None)
                if following is not None:
                    pending.append(pool.submit(test, following))
                if error:
                    failures += 1
                    print(f"FAIL {cut} {error}", flush=True)
        finally:
            # Signal workers before the executor waits for them on Ctrl-C.
            stop.set()
    print(f"{len(cuts)} checks, {failures} failed")
    return int(bool(failures))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(required=True, dest="action")
    for name in ("qemu-args", "list", "points", "make", "run"):
        p = commands.add_parser(name)
        if name in ("qemu-args", "make", "run"):
            p.add_argument("base", type=Path)
        if name == "qemu-args":
            p.add_argument("overlay", type=Path)
            p.add_argument("--bus", choices=DEVICES, default="sata")
        p.add_argument("log", type=Path)
        if name in ("points", "run"):
            p.add_argument("--every", type=int, default=1, help="keep every Nth cut starting at the first")
        if name in ("make", "run"):
            p.add_argument("--drop-unflushed", type=int, metavar="SEED")
        if name == "make":
            p.add_argument("n", type=int)
            p.add_argument("out", type=Path)
            p.add_argument("--blocks", type=int, default=0)
        if name == "run":
            p.add_argument("--work", type=Path, required=True)
            p.add_argument("--jobs", type=int, default=1)
            p.add_argument("--timeout", type=float, default=60, help="seconds per check")
            p.add_argument("--check", required=True, help="quoted command containing {disk}")
            p.add_argument("--points", nargs="+", metavar="N[+K]")
    args = parser.parse_args()
    try:
        if args.action == "qemu-args":
            print(shlex.join(qemu_args(args.base, args.overlay, args.log, args.bus)))
            return
        entries = read_log(args.log, disk_size(args.base) if hasattr(args, "base") else None)
        if args.action == "list":
            print("number sector blocks flags")
            for n, e in enumerate(entries, 1):
                flags = [label for bit, label in FLAGS.items() if bit & e.flags]
                print(n, e.sector, e.blocks, ",".join(flags) or "write")
        elif args.action == "make":
            make(args.base, args.log, entries, Cut(args.n, args.blocks),
                 args.out, args.drop_unflushed)
        else:
            if args.every < 1:
                raise ValueError("--every must be positive")
            if args.action == "run" and args.points:
                cuts = [Cut(*map(int, token.split("+", 1))) for token in args.points]
                for cut in cuts:
                    cut.validate(entries)
            else:
                cuts = points(entries)
            cuts = [cut for i, cut in enumerate(cuts) if i % args.every == 0]
            if args.action == "run":
                return run(args, entries, cuts)
            for cut in cuts:
                print(cut)
    except (OSError, ValueError, subprocess.SubprocessError) as exc:
        parser.error(str(exc))
    except KeyboardInterrupt:
        return 130


if __name__ == "__main__":
    sys.exit(main())

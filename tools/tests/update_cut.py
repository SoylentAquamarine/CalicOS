#!/usr/bin/env python3
"""A power cut at any moment of an update, in QEMU: python3 -B tools/tests/update_cut.py build/calicos-REV.raw

System A fetches an update into B, tries it, and B stays. Then B updates A the same way. Every write is
recorded. Afterwards the disk is put together again as it was at many moments. Each time the system that
the loader would start next, and for a try also the one to fall back to, must be whole: its record, both
copies of its kernel and every file. It uses a key of its own, which goes into a copy of the image.
QEMU's SATA disk; the loader itself is tested by efi_slot.py. Only cuts between and inside writes that
arrive in order: the SATA and NVMe drivers flush after each.
"""
import argparse
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey  # noqa: E402
from cryptography.hazmat.primitives import serialization as ser  # noqa: E402
from tools.tests import power_cut as pc, slot_rec as sr, slot_vm as sv, update_vm as uv  # noqa: E402

SEED = bytes(range(32))


def own_key(image, out):
    """The copy trusts the test's key."""
    shutil.copyfile(image, out)
    c = f"{out}@@{sv.C*512}"
    name = "::/System/Update/Update.HC"
    text = sv.run("mtype", "-i", c, name)
    pub = Ed25519PrivateKey.from_private_bytes(SEED).public_key().public_bytes(ser.Encoding.Raw, ser.PublicFormat.Raw)
    new, n = re.subn(rb"(U8 upd_key\[32\]=\{)[^}]*", lambda m: m[1] + b",".join(b"%d" % x for x in pub), text)
    if n != 1:
        raise RuntimeError("Update.HC has changed: no place for the key")
    sv.run("mcopy", "-o", "-i", c, "-", name, data=new)


def recorded(raw, log):
    """slot_vm's machine, with a log of what it writes to its disk."""
    real = subprocess.Popen
    graph = {"driver": "blklogwrites", "node-name": "d", "log-sector-size": 512, "log-super-update-interval": 1,
             "log": {"driver": "file", "filename": str(log), "cache": {"no-flush": True}},
             "file": {"driver": "raw", "file": {"driver": "file", "filename": str(raw), "cache": {"no-flush": True}}}}

    def start(args, *rest, **more):
        if args[0] == "qemu-system-x86_64":
            at = next(i for i, a in enumerate(args) if a.startswith("id=d,"))
            args = args[:at - 1] + ["-blockdev", json.dumps(graph)] + args[at + 1:]
        return real(args, *rest, **more)
    return mock.patch.object(sv.subprocess, "Popen", start)


def plan(raw):
    """(system the loader starts, system to fall back to or None)"""
    serial, pair = sv.record(raw)
    which = sr.choose(pair, serial)
    if which == sr.LEGACY:
        return "A", None
    if which > sr.RIGHT:
        return None, None
    p = pair[which]
    active, state = "?AB"[p[sr.OFF_ACTIVE]], p[sr.OFF_STATE]
    if state == 1:
        return "AB"[active == "A"], active
    return active, None


def whole(raw, folder, slot, want, kernel):
    """What is wrong with this system. Its own files may be the old or the new version's."""
    top, name = {"A": ("System", "Kernel.BIN.C"), "B": ("SystemB", "KernelB.BIN.C")}[slot]
    wrong = [f"{name} at {at}" for at in (sv.C, sv.ESP) if uv.get(raw, name, at) != kernel]
    have = uv.tree(raw, folder, top)
    if have not in want[slot]:
        near = min(want[slot], key=lambda w: len(have.items() ^ w.items()))
        names = sorted({n for n, _ in have.items() ^ near.items()})
        wrong.append(f"{len(names)} files of {top}, such as {names[:3]}")
    return wrong


def replay(label, before, log, folder, want, kernel, moments, bad):
    entries = pc.read_log(log)
    view = folder / "view.raw"
    shutil.copyfile(before, view)
    records = {sv.C + sr.FIRST, sv.C + sr.SECOND}
    stop = {n for n, e in enumerate(entries) if e.write and e.sector in records}
    stop |= {n - 1 for n in stop} | {n + 1 for n in stop}
    stop |= {len(entries)*i//moments for i in range(moments)} | {len(entries) - 1}
    seen, failed = {}, 0
    with log.open("rb") as data, view.open("r+b") as disk:
        for n, e in enumerate(entries):
            if not e.blocks:  # A flush
                if n in stop:
                    disk.flush()
                    failed += look(label, n, view, folder, want, kernel, seen, bad)
                continue
            data.seek(e.offset)
            piece = data.read(e.blocks*512) if e.write else bytes(e.blocks*512)
            disk.seek(e.sector*512)
            if n in stop and e.blocks > 1:   # The power goes in the middle of this write
                disk.write(piece[:e.blocks//2*512])
                disk.flush()
                failed += look(label, f"{n}, half", view, folder, want, kernel, seen, bad)
                disk.seek(e.sector*512)
            disk.write(piece)
            if n in stop:
                disk.flush()
                failed += look(label, n, view, folder, want, kernel, seen, bad)
    view.unlink()
    print(f"{label}: {len(entries)} records, cut {sum(seen.values())} times, {failed} bad. Next start: {seen}", flush=True)


def look(label, n, view, folder, want, kernel, seen, bad):
    first, second = plan(view)
    key = f"{first} (else {second})" if second else str(first)
    seen[key] = seen.get(key, 0) + 1
    wrong = ["the record is damaged"] if not first else []
    for slot in filter(None, (first, second)):
        wrong += [f"{slot}: {w}" for w in whole(view, folder, slot, want, kernel)]
    if wrong:
        bad.append(f"{label}, after write {n}, next start {key}: {'; '.join(wrong)}")
    return bool(wrong)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("image", type=Path)
    parser.add_argument("--moments", type=int, default=60, help="cuts for each update, besides those around the record")
    parser.add_argument("--keep", action="store_true")
    args = parser.parse_args()
    folder = ROOT / "build/updatecut"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    image, raw, before, bad = folder / "image.raw", folder / "disk.raw", folder / "before.raw", []
    own_key(args.image, image)
    with tempfile.TemporaryDirectory() as d:
        key = Path(d) / "test.key"
        key.write_bytes(SEED)
        uv.package(image, key, "999.0.0", folder / "one")
        uv.package(image, key, "999.0.1", folder / "two")
    new = uv.tree(image, folder, "System")
    sv.tagged(image, raw)
    kernel = uv.get(raw, "Kernel.BIN.C")
    want = {"A": [], "B": []}
    for run, (old, other, top, where) in enumerate((("A", "B", "System", "one"), ("B", "A", "SystemB", "two"))):
        label, log = f"{old} to {other}", folder / f"log{run}"
        uv.spoil(raw, top)
        uv.ask(raw, top, "update")
        want[old], want[other] = [uv.tree(raw, folder, top)], [new]
        shutil.copyfile(raw, before)
        log.touch()
        with recorded(raw, log):
            uv.step(label, bad, raw, folder, folder / where, 1500, lambda s, w: s == (other, "settled"))
        if sv.state(raw) != (other, "settled"):
            bad.append(f"{label}: the update didn't come to its end")
            break
        # The new system's own changes to its folder after it has started are not part of the update
        replay(label, before, log, folder, want, kernel, args.moments, bad)
        log.unlink()
    for line in bad[:20]:
        print("FAIL", line)
    print("FAILED" if bad else "all passed")
    if not args.keep and not bad:
        shutil.rmtree(folder)
    return int(bool(bad))


if __name__ == "__main__":
    sys.exit(main())

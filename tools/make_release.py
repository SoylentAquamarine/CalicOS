#!/usr/bin/env python3
"""Make the files for a release page, in a folder on this computer. Nothing is uploaded.

  make_release.py IMAGE VERSION [--out FOLDER] [--private FILE]

Writes to FOLDER (default build/release-VERSION, must not exist yet):

  calicos-VERSION.img.xz         the image, compressed
  calicos-VERSION.img.xz.sha256  its checksum
  RELEASE.md                     the text for the release page

It refuses, and writes nothing, when
  - the source has changes that are not committed, or src/ is not what the image was built from
  - the image, CHANGELOG.md and docs/VERSIONS.md don't all have VERSION, or a test in
    docs/VERSIONS.md isn't "Passed"
  - tools/release_check.py finds something

An upload can't be taken back. There is no upload function here on purpose: it waits for a person.
"""
import argparse
import hashlib
import lzma
import mmap
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tools"))
import release_check  # noqa: E402

SAID = re.compile(rb"CalicOS V?(\d+\.\d+\.\d+)")
BLOCK = 1 << 20


class Refused(Exception):
    pass


def git(*args):
    done = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    if done.returncode:
        raise Refused(f"git {args[0]}: {done.stderr.strip()}")
    return done.stdout.strip()


def changes(text, version):
    """The change log's part for this version, without its heading."""
    m = re.search(rf"^## (?:CalicOS )?\[?{re.escape(version)}\]?(?![\w.])[^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
    if not m:
        raise Refused(f"CHANGELOG.md has no part '## {version}'")
    if "known problems" not in m[1].lower():
        raise Refused(f"CHANGELOG.md says nothing about known problems in {version}")
    return m[1].strip()


def tested(text, version, rev):
    """[(where, result)] from the table 'What each version was tested on'."""
    part = text.partition("## What each version was tested on")[2].partition("\n## ")[0]
    rows = [[c.strip() for c in line.strip().strip("|").split("|")]
            for line in part.splitlines() if line.startswith("|")]
    mine = [r for r in rows[2:] if re.match(rf"{re.escape(version)}(?![\w.])", r[0])]
    mine = [r for r in mine if not re.search(r"\bbuild\b", r[0])]
    if len(mine) != 1 or len(mine[0]) != len(rows[0]):
        raise Refused(f"docs/VERSIONS.md has no single row for {version} (a build is not a version)")
    row = mine[0]
    if not any(rev.startswith(w) or w.startswith(rev) for w in re.findall(r"\b[0-9a-f]{7,40}\b", row[0])):
        raise Refused(f"docs/VERSIONS.md names another commit for {version} than the image, {rev}")
    results = list(zip(rows[0][2:], row[2:]))
    for where, result in results:
        if not result.lower().startswith("passed"):
            raise Refused(f"docs/VERSIONS.md: {where} is not 'Passed' for {version}")
    return results


def facts(image, version):
    """Everything that can be checked quickly. Returns (full commit, change log part, tests)."""
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise Refused("the version must be three numbers, such as 0.1.5")
    if git("status", "--porcelain"):
        raise Refused("the source has changes that are not committed")
    with open(image, "rb") as f, mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as m:
        vols = release_check.volumes(m)
        said, rev = release_check.stamp(vols)
        if said != version:
            raise Refused(f"the image says {said}, not {version}")
        if not re.fullmatch(r"[0-9a-f]{7,40}", rev):
            raise Refused(f"the image is not from one commit: {rev}")
        for v in vols:
            for name, (_, _, b) in v.files.items():
                if name.startswith("Logs/"):
                    continue  # the check stops for logs
                if name.lower().endswith(".z"):
                    b = release_check.unpack(b) or b
                for other in set(SAID.findall(b)) - {version.encode()}:
                    raise Refused(f"{v.name}/{name} says CalicOS {other.decode()}, not {version}")
    commit = git("rev-parse", "--verify", rev + "^{commit}")
    if git("diff", "--name-only", commit, "HEAD", "--", "src", "bootstrap"):
        raise Refused(f"src/ or bootstrap/ changed since the image was built from {rev}")
    log = changes((ROOT / "CHANGELOG.md").read_text(errors="replace"), version)
    return commit, log, tested((ROOT / "docs/VERSIONS.md").read_text(), version, rev)


def digest(f):
    h = hashlib.sha256()
    while b := f.read(BLOCK):
        h.update(b)
    return h.hexdigest()


def pack(image, folder, version):
    """Compress, write the checksum, and unpack once to compare. Returns (archive, its SHA-256)."""
    archive = folder / f"calicos-{version}.img.xz"
    before = hashlib.sha256()
    with open(image, "rb") as src, lzma.open(archive, "wb", preset=6) as out:
        while b := src.read(BLOCK):
            before.update(b)
            out.write(b)
    with lzma.open(archive) as f:
        if digest(f) != before.hexdigest():
            raise Refused("the archive doesn't unpack to the image")
    with open(archive, "rb") as f:
        total = digest(f)
    (folder / (archive.name + ".sha256")).write_text(f"{total}  {archive.name}\n")
    return archive, total


def page(version, commit, log, tests, archive, total, size):
    """The text of the release page."""
    results = "\n".join(f"- **{where}:** {result}" for where, result in tests)
    return f"""# CalicOS {version}

CalicOS is a small operating system of its own, based on TempleOS 5.03 by Terry A. Davis. This is a
picture of a whole USB stick. A PC can start from the stick. The computer's own disk isn't touched,
unless you install CalicOS on it.

**It is young.** Don't use it for anything you can't lose. **Writing it to a stick erases everything on that stick.**

| | |
|---|---|
| File | `{archive.name}`, {archive.stat().st_size / 1e6:.0f} MB. Unpacked {size / 1e6:.0f} MB |
| SHA-256 | `{total}` |
| Made from | commit `{commit}` |

## What is new, and known problems

{log}

## What it was tested on

{results}

Other computers: not tested.

## How to write it to a stick

1. Look what is on the stick and save what you need. **All of it will be gone.**
2. Check the file. Windows: `certutil -hashfile {archive.name} SHA256`. Linux: `sha256sum {archive.name}`. The number must be the one above
3. Write it with one of these:
   - **Rufus** (Windows): choose the stick, then the file, and Start. If Rufus asks, take "DD image"
   - **Etcher** (Windows, macOS, Linux): choose the file, then the stick, then Flash
   - **dd** (Linux): find the stick with `lsblk`. `sdX` stands for its name. A wrong name erases another disk
     `xz -dc {archive.name} | sudo dd of=/dev/sdX bs=4M conv=fsync status=progress`
4. Restart the computer and choose the stick in its start menu. Secure Boot has to be off. **If the computer has Windows, find its BitLocker recovery key before you change that:** Windows may ask for it afterwards

Windows may say afterwards that the stick has to be formatted. Say no.
"""


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("version")
    p.add_argument("--out", type=Path)
    p.add_argument("--private", type=Path, default=release_check.PRIVATE)
    a = p.parse_args()
    out = a.out or ROOT / f"build/release-{a.version}"
    try:
        if out.exists():
            raise Refused(f"{out} is there already")
        commit, log, tests = facts(a.image, a.version)
        if release_check.check(a.image, a.private):
            raise Refused("the check found something in the image")
        out.parent.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=out.parent) as tmp:
            made = Path(tmp) / "release"
            made.mkdir()
            archive, total = pack(a.image, made, a.version)
            (made / "RELEASE.md").write_text(page(a.version, commit, log, tests, archive, total,
                                                  a.image.stat().st_size))
            shutil.move(made, out)
        print(f"ready in {out}. Nothing was uploaded.")
    except (Refused, release_check.CannotCheck, OSError, ValueError) as e:
        print(f"no release made: {e}", file=sys.stderr)
        sys.exit(1)


if __name__ == "__main__":
    main()

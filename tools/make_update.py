#!/usr/bin/env python3
"""Pack or verify a development update. See docs/UPDATES.md for the format."""
import argparse
import datetime
import hashlib
import json
import re
import stat
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey, Ed25519PublicKey

if __package__:
    from .calicos_compress import expand
else:
    from calicos_compress import expand

ROOT = Path(__file__).resolve().parents[1]
LOADER = "EFI/BOOT/BOOTX64.EFI"
STARTUP = {"HomeKeyPlugIns.HC", "HomeLocalize.HC", "HomeSys.HC", "HomeWrappers.HC",
           "MakeHome.HC", "Once.HC", "StartOS.HC", "mach_kernel", "Kernel.BIN.C"}
REQUIRED = {"Kernel.BIN.C", "System/Compiler/Compiler.BIN.Z", "StartOS.HC.Z"}
MANIFEST = "manifest.json"
SIGNATURE = "manifest.sig"


def require(ok, message):
    if not ok:
        raise ValueError(message)


def input_path(path):
    real = path.resolve(strict=True)
    require(not real.is_relative_to((Path.home() / "images/keys").resolve())
            and not real.as_posix().lower().endswith("/ssh/keys.hc"), "reserved input")
    require(stat.S_ISREG(path.lstat().st_mode), "expected regular input file")
    return real


def read_input(path, private=False):
    real = input_path(path)
    if private:
        # Include linked checkouts and symlink targets. A hard link could hide a repo copy.
        for name in (path.absolute(), real):
            require(not name.is_relative_to(ROOT) and
                    not any((p / ".git").is_file() or (p / ".git/HEAD").is_file() for p in name.parents),
                    "signing key must be outside repositories")
        require(real.stat().st_nlink == 1, "linked signing key")
    return real.read_bytes()


def encode(obj):
    return (json.dumps(obj, sort_keys=True, separators=(",", ":")) + "\n").encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def version(value):
    require(isinstance(value, str) and re.fullmatch(r"(?:0|[1-9][0-9]*)(?:\.(?:0|[1-9][0-9]*)){2}", value),
            "expected major.minor.patch")
    return tuple(map(int, value.split(".")))


def part(path):
    # Reject aliases before any path is handed to mtools or joined to the output.
    pieces = path.split("/")
    require(all(re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_. -]*", p) and
                not p.endswith((".", " ")) for p in pieces), "unsafe path")
    if path == LOADER:
        return "Loader"
    if path.removesuffix(".Z") in STARTUP or path.startswith("System/"):
        return "System"
    if len(pieces) >= 2 and pieces[0] in ("Programs", "Games", "Tools"):
        return "/".join(pieces[:2])
    raise ValueError("unmanaged path")


def mtools(command, image, sector, name):
    return subprocess.run([command, "-i", f"{image}@@{sector * 512}", *name],
                          check=True, stdout=subprocess.PIPE, timeout=15).stdout


def image_files(image, loader):
    # List both system and rescue partitions before reading any file bodies.
    image = input_path(image)
    names = []
    for sector in (63, 307326):
        listing = mtools("mdir", image, sector, ["-a", "-b", "-s", "::/"]).decode()
        for line in listing.splitlines():
            require(line.startswith("::/"), "unexpected FAT listing")
            path = line[3:]
            require(path.lower().removesuffix(".z") not in
                    ("etc/ssh/keys.hc", "temp/sshkeys.hc"), "image contains SSH keys")
            if sector == 63 and not path.endswith("/"):
                names.append(path)
    require(LOADER in names and REQUIRED.issubset(names) and "Temp/SelfBuild.HC" not in names,
            "expected finished build")
    for path in sorted(names):
        managed = (path.startswith(("System/", "Programs/", "Games/", "Tools/")) or
                   path.removesuffix(".Z") in STARTUP)
        if (loader and path == LOADER) or (not loader and managed):
            part(path)
            data = mtools("mtype", image, 63, ["::/" + path])
            if loader:
                require(data == mtools("mtype", image, 616448, ["::/" + LOADER]),
                        "loader copies differ")
            yield path, data


def headers(path, data):
    # Only expand enough for the two opening comment lines. Hash the original bytes.
    if path.lower().endswith(".z"):
        size = struct.unpack_from("<q", data, 8)[0]
        data = expand(data[:8] + struct.pack("<q", min(size, 2048)) + data[16:])
    result = {}
    for line in data[:2048].splitlines()[:2]:
        match = re.fullmatch(rb"\s*(?://\s*)?What (it is|changed):\s*(.+)", line, re.I)
        if match:
            field = "what" if match[1].lower() == b"it is" else "change"
            result[field] = match[2].decode().strip()
    return result


def regular(path):
    require(stat.S_ISREG(path.lstat().st_mode) and path.stat().st_nlink == 1,
            "expected unlinked regular file")


def validate(doc):
    require(set(doc) == {"format", "track", "version", "date", "scope", "base", "files", "removed"}
            and doc["format"] == "CalicOS-1" and doc["track"] == "development"
            and doc["scope"] in ("system", "loader"), "bad manifest")
    version(doc["version"])
    require(datetime.date.fromisoformat(doc["date"]).isoformat() == doc["date"], "bad date")
    base = doc["base"]
    require(base is None or re.fullmatch("[0-9a-f]{64}", base), "bad base")
    files, removed = doc["files"], doc["removed"]
    require(isinstance(files, dict) and isinstance(removed, dict) and
            not files.keys() & removed.keys() and (base or not removed), "bad inventory")
    loader = doc["scope"] == "loader"
    require(set(files) == {LOADER} if loader else REQUIRED.issubset(files), "incomplete inventory")
    seen = {}
    for name in [*files, *removed]:
        group = part(name)
        require((group == "Loader") == loader, "mixed loader update")
        # A case-only rename would also remove the replacement on FAT.
        require(seen.setdefault(name.lower(), Path(name)) == Path(name), "case collision")
        if name in removed:
            require(isinstance(removed[name], str) and len(removed[name].splitlines()) <= 1,
                    "bad removal note")
            continue
        # FAT folds case. Reject conflicting directory spellings and file/dir collisions.
        for p in Path(name).parents:
            require(str(p) not in files, "file used as directory")
            require(seen.setdefault(str(p).lower(), p) == p, "case collision")
        row = files[name]
        require(set(row) == {"part", "size", "sha256", "what", "change", "send"}
                and row["part"] == group and type(row["size"]) is int and row["size"] >= 0
                and re.fullmatch("[0-9a-f]{64}", row["sha256"])
                and type(row["send"]) is bool and (base or row["send"])
                and all(isinstance(row[k], str) and len(row[k].splitlines()) <= 1
                        for k in ("what", "change")), "bad file record")


def signed(path, public):
    raw = read_input(path)
    try:
        public.verify(read_input(path.with_name(SIGNATURE)), raw)
    except InvalidSignature:
        raise ValueError("invalid manifest signature") from None
    doc = json.loads(raw)
    require(encode(doc) == raw, "noncanonical manifest")
    validate(doc)
    return doc, digest(raw)


def check_base(doc, previous, public):
    if previous:
        old, fingerprint = signed(previous, public)
        require(old["scope"] == doc["scope"] and version(old["version"]) < version(doc["version"]),
                "wrong scope or version did not increase")
        require(doc["base"] == fingerprint, "wrong base manifest")
        before = old["files"]
        require(set(doc["removed"]) == before.keys() - doc["files"].keys(), "wrong removals")
        for path, row in doc["files"].items():
            prior = before.get(path, {})
            require(row["send"] == (prior.get("sha256") != row["sha256"]),
                    "incorrect delta")
            if not row["send"]:
                require(row["size"] == prior["size"], "unchanged file size differs")


def verify(directory, public, previous=None):
    require(stat.S_ISDIR(directory.lstat().st_mode), "expected directory")
    doc, _ = signed(directory / MANIFEST, public)
    check_base(doc, previous, public)
    expected = {MANIFEST: None, SIGNATURE: None}
    for path, row in doc["files"].items():
        if row["send"]:
            expected["files/" + path] = row
    dirs = {str(p) for name in expected for p in Path(name).parents}

    def walk(folder):
        for child in folder.iterdir():
            name = child.relative_to(directory).as_posix()
            if stat.S_ISDIR(child.lstat().st_mode):
                require(name in dirs, "unexpected directory")
                walk(child)
            else:
                regular(child)
                require(name in expected, "unexpected file")
                row = expected.pop(name)
                if row:
                    require(child.stat().st_size == row["size"] and
                            digest(child.read_bytes()) == row["sha256"], "bad payload " + name)
    walk(directory)
    require(not expected, "missing payload")
    return doc


def pack(args):
    key = Ed25519PrivateKey.from_private_bytes(read_input(args.key, private=True))
    public = key.public_key()
    old, base = signed(args.previous, public) if args.previous else ({"files": {}}, None)
    notes = json.loads(read_input(args.notes)) if args.notes else {}
    require(isinstance(notes, dict), "notes must be an object")
    rows = {}
    doc = dict(format="CalicOS-1", track="development", version=args.version, date=args.date,
               scope="loader" if args.loader else "system", base=base, files=rows, removed={})
    require(not args.directory.exists() and not args.directory.is_symlink(), "output already exists")
    # Stage alongside the destination. Never publish a partly written or unchecked package.
    with tempfile.TemporaryDirectory(dir=args.directory.parent) as tmp:
        out = Path(tmp) / "update"
        out.mkdir()
        for path, data in image_files(args.image, args.loader):
            group = part(path)
            require(path not in rows, "duplicate image path")
            prior = old["files"].get(path, {})
            sha = digest(data)
            send = prior.get("sha256") != sha
            words = headers(path, data) if send else {"what": prior["what"]}
            extra = notes.pop(path, {})
            require(isinstance(extra, dict) and extra.keys() <= {"what", "change"}, "bad notes")
            words.update(extra)
            rows[path] = dict(part=group, size=len(data), sha256=sha, send=send,
                              what=words.get("what", ""), change=words.get("change", ""))
            if send:
                target = out / "files" / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(data)
        for path in old["files"].keys() - rows.keys():
            extra = notes.pop(path, {})
            require(isinstance(extra, dict) and extra.keys() <= {"change"}, "bad removal note")
            doc["removed"][path] = extra.get("change", "")
        require(not notes, "unknown notes path")
        validate(doc)
        check_base(doc, args.previous, public)
        missing = sum(not r["what"].strip() for r in rows.values())
        changes = sum(not r["change"].strip() for r in rows.values() if r["send"])
        changes += sum(not note.strip() for note in doc["removed"].values())
        print(f"Missing descriptions {missing}, missing change notes {changes}", file=sys.stderr)
        require(args.allow_missing_notes or not (missing or changes), "missing notes")
        raw = encode(doc)
        (out / MANIFEST).write_bytes(raw)
        (out / SIGNATURE).write_bytes(key.sign(raw))
        verify(out, public, args.previous)
        out.rename(args.directory)
    return doc


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    make = modes.add_parser("make")
    make.add_argument("image", type=Path)
    make.add_argument("--key", required=True, type=Path)
    make.add_argument("--version", required=True)
    make.add_argument("--date", required=True)
    make.add_argument("--notes", type=Path)
    make.add_argument("--allow-missing-notes", action="store_true")
    make.add_argument("--loader", action="store_true")
    check = modes.add_parser("verify")
    check.add_argument("--public-key", required=True, type=Path)
    for command in (make, check):
        command.add_argument("directory", type=Path)
        command.add_argument("--previous", type=Path)
    args = parser.parse_args()
    try:
        if args.mode == "make":
            doc = pack(args)
        else:
            public = Ed25519PublicKey.from_public_bytes(read_input(args.public_key))
            doc = verify(args.directory, public, args.previous)
        print(doc["scope"], doc["version"], len(doc["files"]), "files,",
              sum(r["send"] for r in doc["files"].values()), "sent,", len(doc["removed"]), "removed")
    except (OSError, ValueError, TypeError, KeyError, struct.error, subprocess.SubprocessError) as exc:
        parser.exit(1, f"update failed: {exc}\n")


if __name__ == "__main__":
    main()

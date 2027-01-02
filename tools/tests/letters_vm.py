#!/usr/bin/env python3
"""Drive letters after an update: python3 -B tools/tests/letters_vm.py IMAGE OLD_IMAGE

The newer loader tells the kernel which GPT partition is C. Nobody's D may become another letter by that. Three SATA disks:
C, data, another system's EFI partition (FAT32), more data and a Linux; an EFI partition and data; data with an old
partition table. Started with OLD_IMAGE (from before), with IMAGE's kernel under OLD_IMAGE's loader, and with IMAGE.
"""
import re
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import beside_vm as bv  # noqa: E402

W = ROOT / "build/letters"
bv.WORK, bv.BIG, bv.SMALL, bv.VARS = W, W / "first.raw", W / "second.raw", W / "vars.fd"
THIRD = W / "third.raw"
run, say, tool, GIB = bv.run, bv.say, bv.tool, bv.GIB
BASIC = "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7"
SHOW = ('I64 l;CDrv *d;U8 *w,*b;for (l=\'C\';l<=\'S\';l++) {d=Let2Drv(l,FALSE);if (d) {w=MStrPrint("%c:/WHO.TXT",l);'
        'if (FileFind(w)) {b=FileRead(w);"LET %c %s\\n",l,b;} else "LET %c other\\n",l;}}')


def disk(path, size, parts):
    with open(path, "wb") as f:
        f.truncate(size)
    run("sfdisk", "-q", path, data="\n".join(["label: gpt"] + [", ".join(([f"size={s >> 9}"] if s else []) + [f"type={k}"]) for _, k, s in parts]).encode())
    for n, (name, kind, _) in enumerate(parts, 1):
        p = tool.Disk(path).parts[n]
        if kind == tool.LINUX:
            run("mke2fs", "-q", "-t", "ext4", "-E", f"offset={p['start'] * 512}", path, f"{p['size'] // 2}k")
        else:
            fat(path, p["start"], p["size"], name)


def fat(path, start, size, name):
    run("mkfs.fat", "-F", "32", "-R", "32", f"--offset={start}", path, size // 2)
    run("mcopy", "-i", f"{path}@@{start * 512}", "-", "::/WHO.TXT", data=name.encode())


def files(image, folder):
    tool.fetch(tool.source_of(image), folder)
    for p in Path(folder).rglob("Kernel*.BIN.C"):
        p.write_bytes(re.sub(tool.TAG + b"(?:USB!|SATA|NVME)", tool.TAG + b"SATA", p.read_bytes()))
    (folder / "etc/ssh").mkdir(parents=True, exist_ok=True)
    (folder / "etc/ssh/Keys.HC").write_bytes(KEYS)


def letters(name, folder, loader):
    disk(bv.BIG, 6 * GIB, [("C", BASIC, 3 * GIB), ("data", BASIC, GIB // 2), ("efi", tool.ESP, GIB // 2), ("more", BASIC, GIB // 2), ("linux", tool.LINUX, None)])
    disk(bv.SMALL, 2 * GIB, [("efi2", tool.ESP, GIB // 2), ("two", BASIC, None)])
    with open(THIRD, "wb") as f:
        f.truncate(GIB)
    run("sfdisk", "-q", THIRD, data=b"label: dos\nstart=2048, type=c\n")
    fat(THIRD, 2048, (GIB >> 9) - 2048, "three")
    d = tool.Disk(bv.BIG)
    run("mcopy", "-s", "-m", "-b", "-i", d.fat(1), *sorted(folder.iterdir()), "::/")
    run("mcopy", "-o", "-i", d.fat(1), loader / "EFI/BOOT/BOOTX64.EFI", "::/EFI/BOOT/BOOTX64.EFI")
    shutil.copyfile(bv.FW / "OVMF_VARS.4m.fd", bv.VARS)
    bv.set_var("Boot00C0", bv.option("CalicOS", d, 1, "\\EFI\\BOOT\\BOOTX64.EFI"))
    bv.set_var("BootNext", b"\xC0\0")
    port = bv.free_port()
    with bv.Vm(port, extra=("-drive", f"id=t,if=none,format=raw,cache=unsafe,file={THIRD}", "-device", "ide-hd,drive=t,bus=ide.3")) as vm:
        if not say(bv.up(vm, port), f"{name}: it starts", vm.text()[-500:]):
            vm.evidence(name.split()[0])
            return {}
        res = dict((w, x) for x, w in re.findall(r"LET (\w) (\w+)", bv.ssh(port, SHOW)))
    print("     " + ", ".join(f"{x} {w}" for w, x in sorted(res.items(), key=lambda i: i[1])), flush=True)
    return res


def main():
    global KEYS
    new, old = (Path(x).resolve() for x in sys.argv[1:3])
    shutil.rmtree(W, ignore_errors=True)
    (W / "keys").mkdir(parents=True)
    KEYS = bv.keys_file(W / "keys")
    files(new, W / "new")
    files(old, W / "old")
    was = letters("before", W / "old", W / "old")
    half = letters("new kernel, old loader", W / "new", W / "old")
    now = letters("new", W / "new", W / "new")
    say(was.get("C") == "C" and was.get("data") == "D" and len(was) >= 6, "before: C and D as expected", was)
    for name in ("C", "data", "more", "two", "three"):
        say(was.get(name) == half.get(name) == now.get(name) and name in was, f"{name} keeps its letter", (was.get(name), half.get(name), now.get(name)))
    say("efi" not in now and "efi2" not in now and not {was.get("efi"), was.get("efi2")} & set(now.values()),
        "other systems' EFI partitions have no letter now, and nobody has their old ones", now)
    print(f"{len(bv.FAILED)} failed" if bv.FAILED else "all passed")
    return bool(bv.FAILED)


if __name__ == "__main__":
    sys.exit(main())

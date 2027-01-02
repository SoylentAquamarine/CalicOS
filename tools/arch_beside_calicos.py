#!/usr/bin/env python3
"""Arch Linux beside CalicOS, in the place of drive E, over SSH from a computer that runs the Arch stick.

  arch_beside_calicos.py check   HOST ...      reads only: is it the right computer, disk and partitions?
  arch_beside_calicos.py install HOST ...      check, save to --backup here, then (with --yes) install
  arch_beside_calicos.py verify  HOST ...      C, D and the EFI partition against the checksums in --backup
  arch_beside_calicos.py start   HOST          one start of Arch (BootNext). From the stick or from Arch itself
  arch_beside_calicos.py undo    HOST ...      E as it was, an empty drive; Arch and its boot entry are gone

For a disk as tools/nvme-install/NvInstall.HC lays it out (NvRelayout): MBR, C 27 GB, D 1 GB, EFI 32 MB, E the rest.
E's entry becomes an extended partition with a FAT (Arch's kernel, 1 GB) and an ext4. Written are only E's place,
16 bytes of the partition table and one new boot entry, which is not in the boot order. So CalicOS stays what the
computer starts: after a restart, a power cut, or a hang once Arch's watchdog runs. Arch never mounts C, D or the
EFI partition and opens them read-only.
"""
import argparse
import getpass
import hashlib
import json
import os
import shlex
import struct
import subprocess
import sys
import time
from pathlib import Path

S = 512
C0, CN, DN, EN, ALIGN = 2048, 52733952, 1951744, 65536, 2048      # NvInstall.HC: NVR_*
BOOT = 2097152                                                    # Arch's FAT: 1 GB
KEEP = 131072                                                     # of E, 64 MB: its FATs and its empty root
FOLDER = Path("/root/calicos-arch")
# What tools/fleet.py asks of a computer, and what a computer needs to run
PACKAGES = ("base linux linux-firmware amd-ucode intel-ucode mkinitcpio systemd-ukify openssh sudo efibootmgr "
            "qemu-full edk2-ovmf python python-pillow python-cryptography python-numpy mtools dosfstools exfatprogs "
            "e2fsprogs rsync zstd xorriso git").split()
MIRROR = "Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch\n"


class No(Exception):
    pass


def run(*cmd, data=None, ok=True, show=False):
    r = subprocess.run([str(c) for c in cmd], input=data, stdout=None if show else subprocess.PIPE,
                       stderr=None if show else subprocess.PIPE)
    if ok and r.returncode:
        raise No(f"{' '.join(map(str, cmd))[:200]}: {(r.stderr or b'').decode(errors='replace')[-600:]}")
    return (r.stdout or b"").decode(errors="replace")


# ------------------------------------------------ on the other computer

def layout(sectors):
    e0 = C0 + CN + DN
    g0 = e0 + EN
    return [(0x0C, C0, CN), (0x0C, C0 + CN, DN), (0xEF, e0, EN), (0x0C, g0, (sectors - g0) & ~(ALIGN - 1))]


def read(path, at, n):
    with open(path, "rb") as f:
        f.seek(at * S)
        return f.read(n * S)


def write(path, at, data):
    with open(path, "r+b") as f:
        f.seek(at * S)
        f.write(data)
        f.flush()
        os.fsync(f.fileno())
    if read(path, at, len(data) // S) != data:
        raise No(f"what was written at {at} reads back different")


def table(mbr):
    return [(mbr[i+4], *struct.unpack_from("<II", mbr, i+8)) for i in range(446, 510, 16)]


def part(disk, n):
    return f"{disk}p{n}" if disk[-1].isdigit() else f"{disk}{n}"


def find(a):
    """The disk. Everything that isn't as expected stops it here."""
    name = Path("/sys/class/dmi/id/product_name").read_text().strip()
    if a.model not in name:
        raise No(f"this computer is a '{name}', not a '{a.model}'")
    if not Path("/sys/firmware/efi/efivars").is_dir():
        raise No("not started by UEFI")
    disks = []
    for d in Path("/sys/block").iterdir():
        model = (d / "device/model").read_text().strip() if (d / "device/model").exists() else ""
        if not d.name.startswith(("loop", "zram", "sr")) and a.disk_model in model and int((d / "size").read_text()) == a.sectors:
            disks.append((f"/dev/{d.name}", model))
    if len(disks) != 1:
        raise No(f"{len(disks)} disks are a '{a.disk_model}' with {a.sectors} sectors: {run('lsblk', '-dno', 'NAME,SIZE,MODEL')}")
    disk, model = disks[0]
    mbr = read(disk, 0, 1)
    want, got = layout(a.sectors), table(mbr)
    if mbr[510:] != b"\x55\xaa" or got[:3] != want[:3]:
        raise No(f"{disk}: C, D and EFI are not where they should be: {got}")
    arch = got[3] == (0x0F, *want[3][1:])
    if not arch and got[3] != want[3]:
        raise No(f"{disk}: E is not where it should be: {got[3]}")
    print(f"{name}: {disk} {model}, {a.sectors} sectors, C, D and EFI in their places, {'Arch is in E' if arch else 'E is a FAT'}")
    return disk, mbr, want, arch


def files_in(disk, n):
    """Names on a FAT, mounted read-only from a read-only device. None: it can't be read."""
    at = Path("/run/calicos-look")
    at.mkdir(exist_ok=True)
    node = part(disk, n)
    run("blockdev", "--setro", node)
    try:
        if subprocess.run(["mount", "-t", "vfat", "-o", "ro", node, at], capture_output=True).returncode:
            return None
        try:
            return sorted(p.relative_to(at).as_posix() for p in at.rglob("*") if p.is_file())
        finally:
            run("umount", at)
    finally:
        if n == 4:
            run("blockdev", "--setrw", node)


def sums(disk, want):
    """C, D, EFI, and what is between them. E's entry in the table is left out."""
    res = {}
    with open(disk, "rb", buffering=0) as f:
        os.posix_fadvise(f.fileno(), 0, 0, os.POSIX_FADV_DONTNEED)
        for name, start, size in (("table", 0, C0), *((k, s, n) for k, (_, s, n) in zip(("C", "D", "EFI"), want))):
            h, left, first = hashlib.sha256(), size * S, name == "table"
            f.seek(start * S)
            while left:
                b = f.read(min(left, 1 << 23))
                if not b:
                    raise No("the disk ends too early")
                left -= len(b)
                if first:
                    b, first = b[:494] + b[510:], False
                h.update(b)
            res[name] = h.hexdigest()
    return res


def here_check(a):
    disk, mbr, want, arch = find(a)
    if str(disk) in run("findmnt", "-rno", "SOURCE"):
        if a.step == "install":
            raise No(f"{disk} is in use here")
    c = files_in(disk, 1)
    if not c or not any(p.endswith("Kernel.BIN.C") for p in c):
        raise No("there is no CalicOS on C")
    print(f"C has {len(c)} files and a CalicOS kernel")
    if not arch:
        e = files_in(disk, 4)
        n = -1 if e is None else len(e)
        print(f"E {'cannot be read' if e is None else f'has {n} files'}", *(e or [])[:20], sep="\n  ")
        if n != a.erase_files:
            raise No(f"E would be erased. Look at it first, then say --erase-files {n}")
    flags = Path("/proc/cpuinfo").read_text().split()
    print("Virtual machines:", "yes" if Path("/dev/kvm").exists() else
          "the processor can, but it's off in the firmware" if "svm" in flags or "vmx" in flags else "NO: the processor doesn't offer them (off in the firmware?)")
    return disk, mbr, want, arch


def here_save(a):
    disk, mbr, want, arch = here_check(a)
    if arch:
        raise No("Arch is there already")
    FOLDER.mkdir(exist_ok=True)
    (FOLDER / "table.sfdisk").write_text(run("sfdisk", "-d", disk))
    (FOLDER / "first-2048-sectors").write_bytes(read(disk, 0, C0))
    (FOLDER / "efi-partition").write_bytes(read(disk, want[2][1], EN))
    (FOLDER / "e-first-64M").write_bytes(read(disk, want[3][1], KEEP))
    (FOLDER / "efibootmgr").write_text(run("efibootmgr", "-v"))
    run("tar", "-C", "/sys/firmware/efi/efivars", "-cf", FOLDER / "boot-variables.tar",
        *(p.name for p in Path("/sys/firmware/efi/efivars").glob("Boot*")))
    print("checksums of C, D and EFI ...", flush=True)
    (FOLDER / "before.json").write_text(json.dumps(sums(disk, want)))
    names = sorted(p.name for p in FOLDER.iterdir() if p.name != "SHA256")
    (FOLDER / "SHA256").write_text("".join(f"{hashlib.sha256((FOLDER / n).read_bytes()).hexdigest()}  {n}\n" for n in names))


def variable(name):
    p = Path(f"/sys/firmware/efi/efivars/{name}-8be4df61-93ca-11d2-aa0d-00e098032b8c")
    return p, (p.read_bytes()[4:] if p.exists() else None)


def nodes(path):
    at = 0
    while at + 4 <= len(path):
        n, = struct.unpack_from("<H", path, at + 2)
        if n < 4:
            return
        yield path[at:at+n]
        at += n


def boot_entry(disk, mbr, want):
    """A boot entry for Arch's kernel, not in the boot order. The disk's own place is taken from CalicOS's entry,
    and then as EDK2 counts: the first partition within the fourth."""
    ours = None
    for p in Path("/sys/firmware/efi/efivars").glob("Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-*"):
        b = p.read_bytes()[4:]
        n, = struct.unpack_from("<H", b, 4)
        text = next(i for i in range(6, len(b), 2) if b[i:i+2] == b"\0\0") + 2
        if b[6:text-2].decode("utf-16-le") == "Arch Linux":
            p.unlink()
            continue
        path = list(nodes(b[text:text+n]))
        for i, x in enumerate(path):
            if i and x[:2] == b"\x04\x01" and struct.unpack_from("<Q", x, 8)[0] == want[2][1]:
                ours = b"".join(path[:i])
    start = want[3][1]
    sign = mbr[440:444] + bytes(12)

    def hd(n, at, size):
        return struct.pack("<BBHIQQ", 4, 1, 42, n, at, size) + sign + b"\x01\x01"
    name = "\\EFI\\Linux\\arch.efi\0".encode("utf-16-le")
    path = ours + hd(4, start, want[3][2]) + hd(1, start + ALIGN, BOOT) if ours else hd(5, start + ALIGN, BOOT)
    path += struct.pack("<BBH", 4, 4, 4 + len(name)) + name + b"\x7f\xff\x04\x00"
    option = struct.pack("<IH", 1, len(path)) + "Arch Linux\0".encode("utf-16-le") + path
    number = next(n for n in range(0xA0, 0x200) if not variable(f"Boot{n:04X}")[0].exists())
    p, _ = variable(f"Boot{number:04X}")
    p.write_bytes(struct.pack("<I", 7) + option)
    if variable(f"Boot{number:04X}")[1] != option:
        raise No("the firmware didn't keep the boot entry")
    print(f"boot entry Boot{number:04X}, {'with the place of the disk' if ours else 'short: CalicOS has no full entry here'}")


def here_install(a):
    disk, mbr, want, arch = here_check(a)
    if arch:
        raise No("Arch is there already")
    if hashlib.sha256((FOLDER / "SHA256").read_bytes()).hexdigest() != a.saved:
        raise No("what was saved isn't what arrived")
    order = variable("BootOrder")[1]
    for host in ("geo.mirror.pkgbuild.com",):
        run("curl", "-sfI", "-m", "20", "-o", "/dev/null", f"https://{host}/core/os/x86_64/core.db")
    start, size = want[3][1:]
    boot, root = start + ALIGN, start + ALIGN + BOOT + ALIGN
    root_n = start + size - root

    def entry(kind, at, n):
        return struct.pack("<B3sB3sII", 0, b"\xfe\xff\xff", kind, b"\xfe\xff\xff", at, n)

    def ebr(one, two=bytes(16)):
        return bytes(446) + one + two + bytes(32) + b"\x55\xaa"
    write(disk, root - ALIGN, ebr(entry(0x83, ALIGN, root_n)))
    write(disk, start, ebr(entry(0xEF, ALIGN, BOOT), entry(0x05, root - ALIGN - start, root_n + ALIGN)))
    new = bytearray(mbr)
    new[494:510] = entry(0x0F, start, size)
    write(disk, 0, bytes(new))
    run("blockdev", "--rereadpt", disk)
    run("udevadm", "settle")
    for n, at, count in ((5, boot, BOOT), (6, root, root_n)):
        got = Path(f"/sys/class/block/{Path(part(disk, n)).name}")
        if (int((got / "start").read_text()), int((got / "size").read_text())) != (at, count):
            raise No(f"partition {n} is not where it should be")
    for n in (1, 2, 3):
        run("blockdev", "--setro", part(disk, n))
    run("mkfs.fat", "-F", "32", "-n", "ARCHBOOT", part(disk, 5))
    run("mkfs.ext4", "-qF", "-L", "arch", part(disk, 6))
    print("E's place is Arch's now. Packages ...", flush=True)
    m = Path("/mnt")
    run("mount", part(disk, 6), m)
    (m / "boot").mkdir()
    run("mount", "-o", "umask=0077", part(disk, 5), m / "boot")
    run("systemctl", "stop", "reflector.service", ok=False)
    for _ in range(150):
        if subprocess.run(["systemctl", "is-active", "-q", "pacman-init.service"]).returncode == 0:
            break
        time.sleep(2)
    Path("/etc/pacman.d/mirrorlist").write_text(MIRROR)
    uuid = run("blkid", "-s", "UUID", "-o", "value", part(disk, 6)).strip()
    fat = run("blkid", "-s", "UUID", "-o", "value", part(disk, 5)).strip()
    files = {
        "etc/fstab": f"UUID={uuid} / ext4 rw,relatime 0 1\nUUID={fat} /boot vfat rw,umask=0077 0 2\n",
        "etc/kernel/cmdline": f"root=UUID={uuid} rw panic=30\n",
        "etc/mkinitcpio.d/linux.preset": "ALL_kver=/boot/vmlinuz-linux\nPRESETS=(default)\ndefault_uki=/boot/EFI/Linux/arch.efi\n",
        "etc/vconsole.conf": "KEYMAP=us\n",
        "etc/hostname": a.hostname + "\n",
        "etc/locale.conf": "LANG=C.UTF-8\n",
        "etc/systemd/network/20-wired.network": "[Match]\nType=ether\nKind=!*\n\n[Network]\nDHCP=yes\n",
        "etc/ssh/sshd_config.d/00-key-only.conf": "PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin prohibit-password\n",
        "etc/systemd/system.conf.d/watchdog.conf": "[Manager]\nRuntimeWatchdogSec=60\nRebootWatchdogSec=180\n",
        # CalicOS's own partitions: nobody here writes to them
        "etc/udev/rules.d/10-calicos.rules": "".join(
            f'SUBSYSTEM=="block", ENV{{DEVTYPE}}=="partition", ATTR{{start}}=="{s}", ATTR{{size}}=="{n}", '
            f'ENV{{UDISKS_IGNORE}}="1", RUN+="/usr/bin/blockdev --setro $devnode"\n' for _, s, n in want[:3]),
    }
    for name, text in files.items():
        (m / name).parent.mkdir(parents=True, exist_ok=True)
        (m / name).write_text(text)
    (m / "boot/EFI/Linux").mkdir(parents=True)
    run("pacstrap", "-K", m, *(a.packages.split(",") if a.packages else PACKAGES), show=True)
    for name, text in files.items():            # a package may bring its own
        (m / name).write_text(text)
    run("arch-chroot", m, "mkinitcpio", "-P")
    run("arch-chroot", m, "useradd", "-m", a.user)
    run("arch-chroot", m, "ssh-keygen", "-A")
    for home, who in (("root", "root"), (f"home/{a.user}", a.user)):
        (m / home / ".ssh").mkdir(mode=0o700, exist_ok=True)
        (m / home / ".ssh/authorized_keys").write_text(a.key + "\n")
        run("arch-chroot", m, "chown", "-R", f"{who}:", f"/{home}/.ssh")
    run("arch-chroot", m, "systemctl", "enable", "sshd", "systemd-networkd", "systemd-resolved", "systemd-timesyncd")
    run("arch-chroot", m, "systemctl", "mask", "sleep.target", "suspend.target", "hibernate.target", "hybrid-sleep.target")
    run("arch-chroot", m, "systemctl", "set-default", "multi-user.target")
    link = m / "etc/resolv.conf"
    link.unlink(missing_ok=True)
    link.symlink_to("../run/systemd/resolve/stub-resolv.conf")
    if (m / "boot/EFI/Linux/arch.efi").read_bytes()[:2] != b"MZ":
        raise No("there is no kernel for the firmware")
    print("HOSTKEY", " ".join((m / "etc/ssh/ssh_host_ed25519_key.pub").read_text().split()[:2]))
    run("umount", "-R", m)
    boot_entry(disk, mbr, want)
    if variable("BootOrder")[1] != order:
        raise No("the firmware changed its boot order. Look at it before a restart")
    same(disk, want)


def same(disk, want):
    print("checksums again ...", flush=True)
    now, was = sums(disk, want), json.loads((FOLDER / "before.json").read_text())
    if now != was:
        raise No(f"CHANGED: {[k for k in was if was[k] != now[k]]}")
    print("C, D, EFI and the rest of the first 2048 sectors: not a byte has changed")


def here_verify(a):
    disk, _, want, _ = find(a)
    same(disk, want)


def here_start(a):
    for p in Path("/sys/firmware/efi/efivars").glob("Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-*"):
        b = p.read_bytes()[10:]
        if b.startswith("Arch Linux\0".encode("utf-16-le")):
            n = p.name[4:8]
            variable("BootNext")[0].write_bytes(struct.pack("<IH", 7, int(n, 16)))
            print(f"The next start is Arch (Boot{n}), once. Restarting")
            subprocess.run(["systemd-run", "--on-active=2", "systemctl", "reboot"], capture_output=True, check=True)
            return
    raise No("there is no boot entry for Arch")


def here_undo(a):
    disk, mbr, want, arch = find(a)
    if not arch:
        raise No("there is no Arch in E")
    if disk in run("findmnt", "-rno", "SOURCE"):
        raise No("Arch is running or mounted. Start the stick for this")
    first = (FOLDER / "first-2048-sectors").read_bytes()
    if table(first) != want or first[:494] != mbr[:494]:
        raise No("what was saved is of another disk")
    write(disk, want[3][1], (FOLDER / "e-first-64M").read_bytes())
    write(disk, 0, first[:S])
    for p in Path("/sys/firmware/efi/efivars").glob("Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-*"):
        if p.read_bytes()[10:].startswith("Arch Linux\0".encode("utf-16-le")):
            p.unlink()
    run("blockdev", "--rereadpt", disk)
    print("E is the drive it was")
    same(disk, want)


# ------------------------------------------------ on this computer

class Far:
    def __init__(self, a):
        self.options, self.host = shlex.split(a.ssh), a.host

    def ssh(self, command, **kw):
        return subprocess.run(["ssh", *self.options, self.host, command], **kw)

    def step(self, step, a, **more):
        words = {"model": a.model, "disk-model": a.disk_model, "sectors": a.sectors, "erase-files": a.erase_files, "hostname": a.hostname,
                 "user": a.user, "packages": a.packages, **more}
        command = f"python3 -B {FOLDER}.py {step} here " + " ".join(f"--{k} {shlex.quote(str(v))}" for k, v in words.items())
        text = []
        with subprocess.Popen(["ssh", *self.options, self.host, command], stdout=subprocess.PIPE, text=True, errors="replace") as p:
            for line in p.stdout:
                print(line, end="", flush=True)
                text.append(line)
        if p.returncode:
            raise No(f"{step} stopped")
        return "".join(text)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("step", choices=("check", "install", "verify", "start", "undo", "save"))
    p.add_argument("host", help="as ssh knows it, for instance root@10.0.0.240")
    p.add_argument("--model", default="EliteDesk 705 G4", help="part of the computer's name")
    p.add_argument("--disk-model", default="BC501", help="part of the disk's model")
    p.add_argument("--sectors", type=int, default=250069680, help="the disk's size")
    p.add_argument("--erase-files", type=int, default=0, help="how many files on E may go (-1: E can't be read)")
    p.add_argument("--backup", type=Path, help="folder here for what is saved")
    p.add_argument("--key", default="", help="file with the public SSH key that may log in")
    p.add_argument("--hostname", default="hp")
    p.add_argument("--user", default=getpass.getuser())
    p.add_argument("--packages", default="", help="instead of the usual ones, with commas")
    p.add_argument("--ssh", default="", help="more words for ssh")
    p.add_argument("--yes", action="store_true")
    p.add_argument("--saved", default="", help=argparse.SUPPRESS)
    a = p.parse_args()
    if a.host == "here":
        {"check": here_check, "save": here_save, "install": here_install, "verify": here_verify, "start": here_start, "undo": here_undo}[a.step](a)
        return
    far = Far(a)
    far.ssh(f"umask 077; cat > {FOLDER}.py", input=Path(__file__).read_bytes(), check=True)
    if a.step in ("check", "start"):
        far.step(a.step, a)
        return
    if not a.backup:
        raise No("--backup FOLDER is needed")
    if a.step == "install":
        key = " ".join(Path(a.key).read_text().split()[:2]) if a.key else ""
        if not key.startswith("ssh-"):
            raise No("--key FILE.pub is needed")
        if a.backup.exists() and any(a.backup.iterdir()):
            raise No(f"{a.backup} isn't empty")
        far.step("save", a)
        a.backup.mkdir(parents=True, exist_ok=True)
        with (a.backup / "saved.tar").open("wb") as f:
            far.ssh(f"tar -C {FOLDER} -c .", stdout=f, check=True)
        run("tar", "-C", a.backup, "-xf", a.backup / "saved.tar")
        (a.backup / "saved.tar").unlink()
        run("sh", "-c", 'cd "$1" && sha256sum -c --quiet SHA256', "-", a.backup)
        print(f"saved here in {a.backup}, and compared")
        if not a.yes:
            print("Nothing has been changed there. With --yes, E becomes Arch.")
            return
        text = far.step("install", a, key=key, saved=hashlib.sha256((a.backup / "SHA256").read_bytes()).hexdigest())
        host = next(x for x in text.splitlines() if x.startswith("HOSTKEY "))
        (a.backup / "arch-host-key.pub").write_text(host[8:] + "\n")
        return
    far.ssh(f"umask 077; mkdir -p {FOLDER}", check=True)
    names = ("before.json", "SHA256") if a.step == "verify" else ("before.json", "SHA256", "first-2048-sectors", "e-first-64M")
    run("sh", "-c", 'cd "$1" && sha256sum -c --quiet SHA256', "-", a.backup)
    tar = subprocess.run(["tar", "-C", a.backup, "-c", *names], stdout=subprocess.PIPE, check=True).stdout
    far.ssh(f"tar -C {FOLDER} -x", input=tar, check=True)
    if a.step == "undo" and not a.yes:
        print("Arch and all its files would go. With --yes it happens.")
        return
    far.step(a.step, a)


if __name__ == "__main__":
    try:
        main()
    except No as e:
        sys.exit(f"STOPPED: {e}")
    except subprocess.CalledProcessError as e:
        sys.exit(f"STOPPED: {e}")

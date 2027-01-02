#!/usr/bin/env python3
"""Arch Linux beside CalicOS, in the place of drive E, over SSH from a computer that runs the Arch stick.

  arch_beside_calicos.py check   HOST ...      reads only: is it the right computer, disk and partitions?
  arch_beside_calicos.py install HOST ...      check, save to --backup here, then (with --yes) install
  arch_beside_calicos.py verify  HOST ...      C, D and the EFI partition against the checksums in --backup
  arch_beside_calicos.py start   HOST          one start of Arch (BootNext). From the stick or from Arch itself
  arch_beside_calicos.py settle  HOST          in Arch itself, once: /ram for tests, journal in memory, the clock as
                                               CalicOS keeps it. Nothing that is there is removed
  arch_beside_calicos.py undo    HOST ...      E as it was, an empty drive; Arch and its boot entry are gone

For a disk as tools/nvme-install/NvInstall.HC lays it out (NvRelayout): MBR, C 27 GB, D 1 GB, EFI 32 MB, E the rest.
All four entries are used, so E's keeps its place and becomes type 83 with one ext4: all of Arch, its kernel too.
GRUB is one file, EFI/ARCH/grubx64.efi, on the EFI partition. Written are E's place, one byte of the partition
table, that file, and one boot entry that is not in the boot order. So CalicOS stays what the computer starts: after
a restart, a power cut, a kernel that can't be loaded, a crash, or a hang once Arch's watchdog runs. Arch never
mounts C, D or the EFI partition and opens them read-only.
"""
import argparse
import getpass
import hashlib
import json
import os
import pwd
import shlex
import struct
import subprocess
import sys
import time
from pathlib import Path

S = 512
C0, CN, DN, EN, ALIGN = 2048, 52733952, 1951744, 65536, 2048      # NvInstall.HC: NVR_*
KEEP = 131072                                                     # of E, 64 MB: its FATs and its empty root
FOLDER = Path("/root/calicos-arch")
# What tools/fleet.py asks of a computer, and what a computer needs to run
PACKAGES = ("base linux linux-firmware amd-ucode intel-ucode mkinitcpio grub openssh sudo efibootmgr "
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
    if str(path).startswith("/dev/"):       # udev reads the table again now, and the partitions' names are away meanwhile
        run("udevadm", "settle")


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
    arch = got[3] == (0x83, *want[3][1:])
    if not arch and got[3] != want[3]:
        raise No(f"{disk}: E is not where it should be: {got[3]}")
    print(f"{name}: {disk} {model}, {a.sectors} sectors, C, D and EFI in their places, {'Arch is in E' if arch else 'E is a FAT'}")
    return disk, mbr, want, arch


class Look:
    """A FAT, mounted read-only from a read-only device. With: its folder, or None if it can't be read."""
    at = Path("/run/calicos-look")

    def __init__(self, disk, n):
        self.node, self.n = part(disk, n), n

    def __enter__(self):
        self.at.mkdir(exist_ok=True)
        run("blockdev", "--setro", self.node)
        self.ok = not subprocess.run(["mount", "-t", "vfat", "-o", "ro", self.node, self.at], capture_output=True).returncode
        return self.at if self.ok else None

    def __exit__(self, *_):
        if self.ok:
            run("umount", self.at)
        if self.n == 4:
            run("blockdev", "--setrw", self.node)


def files_in(disk, n):
    with Look(disk, n) as at:
        return at and sorted(p.relative_to(at).as_posix() for p in at.rglob("*") if p.is_file())


def sums(disk, want):
    """C, D, what is before them, and the EFI partition's files but for ours. E's entry in the table is left out."""
    res = {}
    with open(disk, "rb", buffering=0) as f:
        os.posix_fadvise(f.fileno(), 0, 0, os.POSIX_FADV_DONTNEED)
        for name, start, size in (("table", 0, C0), *((k, s, n) for k, (_, s, n) in zip(("C", "D"), want))):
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
    with Look(disk, 3) as at:
        if not at:
            raise No("the EFI partition can't be read")
        h = hashlib.sha256()
        for p in sorted(at.rglob("*")):
            name = p.relative_to(at).as_posix()
            if not name.upper().startswith("EFI/ARCH"):
                h.update(f"{name}\0{hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else ''}\n".encode())
        res["EFI"] = h.hexdigest()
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
    """A boot entry for Arch's GRUB, not in the boot order. In the form of CalicOS's own: with or without the disk's place."""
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
            if i and x[:2] == b"\x04\x01" and struct.unpack_from("<Q", x, 8)[0] in [w[1] for w in want[:3]]:
                ours = b"".join(path[:i])
    name = "\\EFI\\ARCH\\grubx64.efi\0".encode("utf-16-le")
    path = (ours or b"") + struct.pack("<BBHIQQ", 4, 1, 42, 3, *want[2][1:]) + mbr[440:444] + bytes(12) + b"\x01\x01"
    path += struct.pack("<BBH", 4, 4, 4 + len(name)) + name + b"\x7f\xff\x04\x00"
    option = struct.pack("<IH", 1, len(path)) + "Arch Linux\0".encode("utf-16-le") + path
    number = next(n for n in range(0xA0, 0x200) if not variable(f"Boot{n:04X}")[0].exists())
    p, _ = variable(f"Boot{number:04X}")
    p.write_bytes(struct.pack("<I", 7) + option)
    if variable(f"Boot{number:04X}")[1] != option:
        raise No("the firmware didn't keep the boot entry")
    print(f"boot entry Boot{number:04X}, {'with the place of the disk' if ours else 'short, like the one of CalicOS'}")


def here_install(a):
    disk, mbr, want, arch = here_check(a)
    if arch:
        raise No("Arch is there already")
    if hashlib.sha256((FOLDER / "SHA256").read_bytes()).hexdigest() != a.saved:
        raise No("what was saved isn't what arrived")
    order = variable("BootOrder")[1]
    run("curl", "-sfI", "-m", "20", "-o", "/dev/null", "https://geo.mirror.pkgbuild.com/core/os/x86_64/core.db")
    start, size = want[3][1:]
    if mbr[440:444] == bytes(4):
        raise No("the partition table has no number of its own: the firmware couldn't find Arch")
    new = bytearray(mbr)
    new[498] = 0x83
    write(disk, 0, bytes(new))
    run("blockdev", "--rereadpt", disk)
    run("udevadm", "settle")
    for n in (1, 2, 3):
        run("blockdev", "--setro", part(disk, n))
    got = Path(f"/sys/class/block/{Path(part(disk, 4)).name}")
    if (int((got / "start").read_text()), int((got / "size").read_text())) != (start, size):
        raise No("partition 4 is not where it should be")
    run("wipefs", "-aq", part(disk, 4))
    run("mkfs.ext4", "-qF", "-L", "arch", part(disk, 4))
    print("E's place is Arch's now. Packages ...", flush=True)
    m = Path("/mnt")
    run("mount", part(disk, 4), m)
    run("systemctl", "stop", "reflector.service", ok=False)
    for _ in range(150):
        if subprocess.run(["systemctl", "is-active", "-q", "pacman-init.service"]).returncode == 0:
            break
        time.sleep(2)
    Path("/etc/pacman.d/mirrorlist").write_text(MIRROR)
    uuid = run("blkid", "-s", "UUID", "-o", "value", part(disk, 4)).strip()
    files = {
        "etc/fstab": f"UUID={uuid} / ext4 rw,relatime 0 1\n",
        # No menu: whatever fails comes back to the last lines of first.cfg, and the restart is CalicOS
        "boot/grub/grub.cfg": f"linux /boot/vmlinuz-linux root=UUID={uuid} rw panic=30\ninitrd /boot/initramfs-linux.img\nboot\n",
        "boot/grub/first.cfg": f"search.fs_uuid {uuid} root\nset prefix=($root)/boot/grub\nconfigfile $prefix/grub.cfg\n"
                               "echo Arch did not start. CalicOS follows.\nsleep 5\nreboot\n",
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
    run("arch-chroot", m, "grub-mkimage", "-O", "x86_64-efi", "-p", "/boot/grub", "-c", "/boot/grub/first.cfg", "-o", "/boot/grub/grubx64.efi",
        *"part_msdos part_gpt ext2 normal configfile linux search search_fs_uuid all_video efi_gop gzio echo sleep reboot test".split())
    grub = (m / "boot/grub/grubx64.efi").read_bytes()
    for name in ("vmlinuz-linux", "initramfs-linux.img"):
        if not (m / "boot" / name).stat().st_size:
            raise No(f"{name} is empty")
    print("HOSTKEY", " ".join((m / "etc/ssh/ssh_host_ed25519_key.pub").read_text().split()[:2]))
    run("umount", "-R", m)
    efi = Path("/run/calicos-efi")
    efi.mkdir(exist_ok=True)
    run("blockdev", "--setrw", part(disk, 3))
    run("mount", "-t", "vfat", part(disk, 3), efi)
    try:
        room = os.statvfs(efi)
        if room.f_bavail * room.f_bsize < 2 * len(grub):
            raise No("no room on the EFI partition")
        (efi / "EFI/ARCH").mkdir(parents=True, exist_ok=True)
        (efi / "EFI/ARCH/grubx64.efi").write_bytes(grub)
        os.sync()
    finally:
        run("umount", efi)
        run("blockdev", "--setro", part(disk, 3))
    with Look(disk, 3) as at:
        if (at / "EFI/ARCH/grubx64.efi").read_bytes() != grub:
            raise No("GRUB reads back different")
    boot_entry(disk, mbr, want)
    if variable("BootOrder")[1] != order:
        raise No("the firmware changed its boot order. Look at it before a restart")
    same(disk, want)


def same(disk, want):
    print("checksums again ...", flush=True)
    now, was = sums(disk, want), json.loads((FOLDER / "before.json").read_text())
    if now != was:
        raise No(f"CHANGED: {[k for k in was if was[k] != now[k]]}")
    print("C, D and what is before them: not a byte has changed. The EFI partition's other files are the same")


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


def here_settle(a):
    """For tests the disk is only read: their folder is /ram/calicos. CalicOS keeps local time in the clock chip."""
    if run("findmnt", "-no", "FSTYPE", "/").strip() != "ext4" or Path("/etc/hostname").read_text().strip() != a.hostname:
        raise No("this isn't the installed Arch")
    if not (Path("/usr/share/zoneinfo") / a.zone).is_file():
        raise No(f"no such time zone: {a.zone}")
    user = pwd.getpwnam(a.user)
    fstab = Path("/etc/fstab")
    if not any(x.split()[1:2] == ["/ram"] for x in fstab.read_text().splitlines() if not x.startswith("#")):
        with fstab.open("a") as f:
            f.write("tmpfs /ram tmpfs size=75%,mode=0755 0 0\n")
    for name, text in {
            "/etc/tmpfiles.d/calicos.conf": f"d /ram/calicos 0755 {user.pw_uid} {user.pw_gid}\n",
            "/etc/systemd/journald.conf.d/memory.conf": "[Journal]\nStorage=volatile\nRuntimeMaxUse=64M\n"}.items():
        Path(name).parent.mkdir(parents=True, exist_ok=True)
        Path(name).write_text(text)
    Path("/ram").mkdir(exist_ok=True)
    run("systemctl", "daemon-reload")
    if not os.path.ismount("/ram"):
        run("mount", "/ram")
    run("systemd-tmpfiles", "--create", "/etc/tmpfiles.d/calicos.conf")
    run("systemctl", "restart", "systemd-journald")
    run("timedatectl", "set-timezone", a.zone)
    run("timedatectl", "set-local-rtc", "1")
    print(run("findmnt", "-no", "TARGET,FSTYPE,SIZE", "/ram").strip() + f". /ram/calicos is {a.user}'s, and empty after each start")
    print(run("timedatectl", "show", "-p", "Timezone", "-p", "LocalRTC").strip())


def here_undo(a):
    disk, mbr, want, arch = find(a)
    if not arch:
        raise No("there is no Arch in E")
    if disk in run("findmnt", "-rno", "SOURCE"):
        raise No("Arch is running or mounted. Start the stick for this")
    first = (FOLDER / "first-2048-sectors").read_bytes()
    if table(first) != want or first[:494] != mbr[:494]:
        raise No("what was saved is of another disk")
    now, was = sums(disk, want), json.loads((FOLDER / "before.json").read_text())
    if [now[k] for k in ("table", "EFI")] != [was[k] for k in ("table", "EFI")]:     # CalicOS has used C and D since, of course
        raise No("the table or the EFI partition's other files have changed since the installation")
    write(disk, want[3][1], (FOLDER / "e-first-64M").read_bytes())
    run("blockdev", "--setrw", part(disk, 3))
    write(disk, want[2][1], (FOLDER / "efi-partition").read_bytes())
    run("blockdev", "--flushbufs", part(disk, 3))
    write(disk, 0, first[:S])
    for p in Path("/sys/firmware/efi/efivars").glob("Boot[0-9A-F][0-9A-F][0-9A-F][0-9A-F]-*"):
        if p.read_bytes()[10:].startswith("Arch Linux\0".encode("utf-16-le")):
            p.unlink()
    run("blockdev", "--rereadpt", disk)
    run("udevadm", "settle")
    if sums(disk, want) != now:
        raise No("CHANGED by undo, and that mustn't be")
    print("E is the drive it was. C, D and the EFI partition's other files: not a byte has changed")


# ------------------------------------------------ on this computer

class Far:
    def __init__(self, a):
        self.options, self.host = shlex.split(a.ssh), a.host

    def ssh(self, command, **kw):
        return subprocess.run(["ssh", *self.options, self.host, command], **kw)

    def step(self, step, a, **more):
        words = {"model": a.model, "disk-model": a.disk_model, "sectors": a.sectors, "erase-files": a.erase_files, "hostname": a.hostname,
                 "user": a.user, "zone": a.zone, "packages": a.packages, **more}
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
    p.add_argument("step", choices=("check", "install", "verify", "start", "settle", "undo", "save"))
    p.add_argument("host", help="as ssh knows it, for instance root@10.0.0.240")
    p.add_argument("--model", default="EliteDesk 705 G4", help="part of the computer's name")
    p.add_argument("--disk-model", default="BC501", help="part of the disk's model")
    p.add_argument("--sectors", type=int, default=250069680, help="the disk's size")
    p.add_argument("--erase-files", type=int, default=0, help="how many files on E may go (-1: E can't be read)")
    p.add_argument("--backup", type=Path, help="folder here for what is saved")
    p.add_argument("--key", default="", help="file with the public SSH key that may log in")
    p.add_argument("--hostname", default="hp")
    p.add_argument("--user", default=getpass.getuser())
    p.add_argument("--zone", default=os.path.realpath("/etc/localtime").partition("zoneinfo/")[2] or "UTC", help="Arch's time zone")
    p.add_argument("--packages", default="", help="instead of the usual ones, with commas")
    p.add_argument("--ssh", default="", help="more words for ssh")
    p.add_argument("--yes", action="store_true")
    p.add_argument("--saved", default="", help=argparse.SUPPRESS)
    a = p.parse_args()
    if a.host == "here":
        {"check": here_check, "save": here_save, "install": here_install, "verify": here_verify, "start": here_start, "settle": here_settle,
         "undo": here_undo}[a.step](a)
        return
    far = Far(a)
    far.ssh(f"umask 077; cat > {FOLDER}.py", input=Path(__file__).read_bytes(), check=True)
    if a.step in ("check", "start", "settle"):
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
    names = ("before.json", "SHA256") if a.step == "verify" else ("before.json", "SHA256", "first-2048-sectors", "e-first-64M", "efi-partition")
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

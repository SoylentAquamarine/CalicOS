#!/usr/bin/env python3
"""Arch beside CalicOS on a disk laid out like the HP's (tools/arch_beside_calicos.py), from the Arch stick's system.

  python3 -B tools/tests/arch_beside_vm.py IMAGE --iso archlinux-x86_64.iso

UEFI, one NVMe disk of 250069680 sectors: MBR, C 27 GB, D 1 GB, EFI 32 MB, E the rest. CalicOS starts from it, the
stick's system installs Arch in E's place, one start each way, a crash of Arch, undo. It needs the internet, 4 GB of
memory, about 10 GB of disk and half an hour (VM_LIMIT=3600).
"""
import argparse
import os
import shutil
import socket
import struct
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools import arch_beside_calicos as tool  # noqa: E402
from tools.tests import slot_vm as sv  # noqa: E402
from tools.tests.ssh_server_vm import keys_file  # noqa: E402

WORK = ROOT / "build/arch_beside"
SECTORS = 250069680
EN = tool.EN
DISK, VARS = WORK / "disk.raw", WORK / "vars.fd"
FAILED = []


def say(ok, what, more=""):
    print(f"{time.strftime('%H:%M:%S')} {'ok  ' if ok else 'FAIL'} {what}", "" if ok else str(more)[-1500:], flush=True)
    if not ok:
        FAILED.append(what)
    return bool(ok)


def make_disk(image):
    want = tool.layout(SECTORS)
    with DISK.open("wb") as f:
        f.truncate(SECTORS * 512)
    mbr = bytearray(512)
    mbr[:440] = bytes(range(1, 221)) * 2            # stands for the boot code: it must stay
    mbr[440:444] = b"CALI"
    for i, (kind, start, size) in enumerate(want):
        mbr[446 + 16*i:462 + 16*i] = struct.pack("<B3sB3sII", 0x80 * (not i), b"\xfe\xff\xff", kind, b"\xfe\xff\xff", start, size)
    mbr[510:] = b"\x55\xaa"
    tool.write(DISK, 0, bytes(mbr))
    image_mbr = tool.table(tool.read(image, 0, 1))
    for n, letter in enumerate("CDE"):
        kind, start, size = want[3 if letter == "E" else n]
        sv.run("mkfs.fat", "-F", "32", "-R", "32", "-n", f"DRIVE{letter}", f"--offset={start}", DISK, size // 2)
        if letter == "E":
            continue
        with sv.tempfile.TemporaryDirectory(dir=WORK) as d:
            source = f"{image}@@{image_mbr[n][1] * 512}"
            sv.run("mcopy", "-s", "-m", "-n", "-i", source, "::/*", d)
            for p in Path(d).rglob("Kernel*.BIN.C"):
                p.write_bytes(p.read_bytes().replace(b"CALICOS-DEV-USB!", b"CALICOS-DEV-NVME"))
            if letter == "C":
                (Path(d) / "etc/ssh").mkdir(parents=True, exist_ok=True)
                (Path(d) / "etc/ssh/Keys.HC").write_bytes(keys_file(WORK))
            sv.run("mcopy", "-s", "-m", "-b", "-i", f"{DISK}@@{start * 512}", *sorted(Path(d).iterdir()), "::/")
    # The HP's EFI partition is an old FAT16, and its firmware starts the loader on C
    sv.run("mkfs.fat", "-F", "16", "-s", "4", "-n", "TEMPLEEFI", f"--offset={want[2][1]}", DISK, EN // 2)
    with sv.tempfile.TemporaryDirectory(dir=WORK) as d:
        sv.run("mcopy", "-s", "-m", "-n", "-i", f"{image}@@{image_mbr[2][1] * 512}", "::/*", d)
        sv.run("mcopy", "-s", "-m", "-b", "-i", f"{DISK}@@{want[2][1] * 512}", *sorted(Path(d).iterdir()), "::/")


class Vm:
    def __init__(self, name, *more):
        with socket.create_server(("127.0.0.1", 0)) as s:
            self.port = s.getsockname()[1]
        self.name = name
        self.vm = subprocess.Popen(
            ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-cpu", "host", "-smp", "4", "-m", "4096", "-display", "none",
             "-global", "ICH9-LPC.noreboot=false", "-smbios", "type=1,manufacturer=HP,product=HP EliteDesk 705 G4 DM 65W",
             "-serial", f"file:{WORK}/{name}.serial", "-monitor", "stdio",
             "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd", "-drive", f"if=pflash,format=raw,file={VARS}",
             "-drive", f"id=n,if=none,format=raw,cache=unsafe,file={DISK}", "-device", "nvme,drive=n,serial=hp",
             "-nic", f"user,model=e1000e,hostfwd=tcp:127.0.0.1:{self.port}-:22", *more],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def __enter__(self):
        return self

    def __exit__(self, *_):
        if self.vm.poll() is None:
            self.tell(f"screendump {WORK}/{self.name}.ppm")
            time.sleep(1)
            self.vm.kill()
        self.vm.wait()

    def tell(self, command):
        try:
            self.vm.stdin.write(command.encode() + b"\n")
            self.vm.stdin.flush()
        except OSError:
            pass

    def options(self, alias):
        known = "/dev/null" if alias == "stick" else f"{WORK}/known"      # it makes a new host key at each start
        return ["-F", "none", "-p", str(self.port), "-i", str(WORK / "user"), "-o", "IdentitiesOnly=yes", "-o", "IdentityAgent=none",
                "-o", f"UserKnownHostsFile={known}", "-o", "GlobalKnownHostsFile=none", "-o", f"HostKeyAlias={alias}",
                "-o", "StrictHostKeyChecking=" + ("accept-new" if alias == "stick" else "yes"), "-o", "BatchMode=yes",
                "-o", "LogLevel=ERROR", "-o", "ConnectTimeout=5"]

    def ssh(self, alias, who, command, *more, seconds=30):
        try:
            r = subprocess.run(["ssh", "-n", *self.options(alias), *more, f"{who}@127.0.0.1", command], capture_output=True, text=True,
                               errors="replace", timeout=seconds)
            return r.returncode, r.stdout + r.stderr
        except subprocess.TimeoutExpired:
            return 255, "no answer in time"

    def wait(self, seconds, until):
        end = time.time() + seconds
        while time.time() < end and self.vm.poll() is None:
            if until():
                return True
            self.tell("info status")
            time.sleep(2)
        return False

    def calicos(self, seconds=240):
        return self.wait(seconds, lambda: "up-ok" in self.ssh("calicos", "temple", 'if (desktop_drawn) "up-ok\\n";')[1])

    def linux(self, alias, seconds=300):
        return self.wait(seconds, lambda: self.ssh(alias, "root", "true")[0] == 0)

    def ended(self, seconds):
        try:
            self.vm.wait(seconds)
            return True
        except subprocess.TimeoutExpired:
            return False

    def tool(self, step, alias, *more, limit=2400):
        r = subprocess.run([sys.executable, "-B", ROOT / "tools/arch_beside_calicos.py", step, "root@127.0.0.1", "--disk-model", "QEMU NVMe",
                            "--ssh", sv_join(self.options(alias)), "--backup", WORK / "backup", "--key", WORK / "user.pub", "--user", "tester", "--zone", "America/New_York",
                            *more], capture_output=True, text=True, errors="replace", timeout=limit)
        with (WORK / "tool.log").open("a") as f:
            f.write(f"#### {step} {more}\n{r.stdout}{r.stderr}\n")
        return r.returncode, r.stdout + r.stderr


def sv_join(words):
    import shlex
    return shlex.join(words)


STOP = ("-action", "reboot=shutdown")


def stick(iso):
    """The Arch stick's own system. Its kernel is started by the firmware's shortcut, so the boot list isn't touched."""
    seed = WORK / "seed.raw"
    if not seed.exists():
        with seed.open("wb") as f:
            f.truncate(33 << 20)
        sv.run("mkfs.fat", "-n", "CIDATA", seed)
        key = (WORK / "user.pub").read_text().strip()
        sv.run("mcopy", "-i", seed, "-", "::/user-data",
               data=f"#cloud-config\nusers:\n  - name: root\n    ssh_authorized_keys:\n      - {key}\n".encode())
        sv.run("mcopy", "-i", seed, "-", "::/meta-data", data=b"instance-id: test-1\n")
        for n in ("vmlinuz-linux", "initramfs-linux.img"):
            with (WORK / n).open("wb") as f:
                subprocess.run(["bsdtar", "-xOf", iso, f"arch/boot/x86_64/{n}"], stdout=f, check=True)
    words = subprocess.run(["bsdtar", "-xOf", iso, "loader/entries/01-archiso-linux.conf"], capture_output=True, text=True, check=True).stdout
    options = next(x for x in words.splitlines() if x.startswith("options")).split(None, 1)[1]
    return ("-kernel", WORK / "vmlinuz-linux", "-initrd", WORK / "initramfs-linux.img", "-append", options + " console=ttyS0", "-device", "qemu-xhci",
            "-drive", f"id=i,if=none,format=raw,readonly=on,file={iso}", "-device", "usb-storage,drive=i",
            "-drive", f"id=s,if=none,format=raw,readonly=on,file={seed}", "-device", "usb-storage,drive=s", *STOP)


def calicos_once(name):
    with Vm(name, *STOP) as vm:
        if say(vm.calicos(), f"CalicOS starts ({name})"):
            vm.ssh("calicos", "temple", 'Spawn(&Reboot,NULL,"Reboot");')
            say(vm.ended(90), "and goes down in order")


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("--iso", type=Path, required=True, action="append", help="more than once: the first that is there")
    p.add_argument("--packages", default="", help="fewer packages, for a quick try")
    a = p.parse_args()
    a.iso = next(x.resolve() for x in a.iso if x.exists())
    shutil.rmtree(WORK, ignore_errors=True)
    WORK.mkdir(parents=True)
    make_disk(a.image.resolve())
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", VARS)
    calicos_once("calicos-before")
    few = ("--packages", a.packages) if a.packages else ()
    with Vm("stick", *stick(a.iso)) as vm:
        if not say(vm.linux("stick"), "the stick's system is up, ssh with the key works"):
            return 1
        order = vm.ssh("stick", "root", "efibootmgr")[1]
        say("CalicOS" in order, "CalicOS is in the boot list", order)
        for words, why in ((("--model", "ProDesk"), "another computer"), (("--sectors", "250069679"), "another disk"),
                           (("--erase-files", "3"), "another number of files on E")):
            code, text = vm.tool("check", "stick", *words)
            say(code and "STOPPED" in text, f"it stops: {why}", text)
        code, text = vm.tool("check", "stick")
        say(not code, "the check passes", text)
        code, text = vm.tool("install", "stick", *few)
        say(not code and "Nothing has been changed" in text, "install without --yes only saves", text)
        shutil.rmtree(WORK / "backup", ignore_errors=True)
        code, text = vm.tool("install", "stick", "--yes", *few)
        if not say(not code and "not a byte has changed" in text, "installed. C, D, EFI and the table's start: not a byte has changed", text):
            return 1
        now = vm.ssh("stick", "root", "efibootmgr")[1]
        say([x for x in now.splitlines() if x.startswith("BootOrder")] == [x for x in order.splitlines() if x.startswith("BootOrder")],
            "the boot order is as it was", now)
        host = (WORK / "backup/arch-host-key.pub").read_text()
        with (WORK / "known").open("a") as f:
            f.write(f"arch {host}")
        code, text = vm.tool("start", "stick")
        say(not code and vm.ended(120), "the stick's system restarts for one start of Arch", text)
    with Vm("installed") as vm:
        if say(vm.linux("arch", 240), "Arch starts from the disk"):
            for what, command, want in (
                    ("virtual machines, and what the tests need", "test -c /dev/kvm && type qemu-system-x86_64 rsync zstd mcopy xorriso mkfs.exfat >/dev/null && python3 -c 'import PIL,numpy,cryptography' && echo good", "good"),
                    ("C, D and EFI are read-only, and not mounted", "blockdev --getro /dev/nvme0n1p1 /dev/nvme0n1p2 /dev/nvme0n1p3 | tr -d '\\n'; findmnt -rno SOURCE | grep -cE '^/dev/nvme0n1p[123]$'", "1110"),
                    ("its watchdog runs", "wdctl -o TIMEOUT -nr 2>/dev/null; journalctl -b | grep -ci 'hardware watchdog'", None),
                    ("no sleep, no desktop", "systemctl is-enabled suspend.target; systemctl get-default", "masked\nmulti-user.target"),
                    ("nothing failed", "systemctl --failed --no-legend | wc -l", "0")):
                if few and "tests need" in what:
                    continue
                code, text = vm.ssh("arch", "root", command)
                say(text.strip() == want if want else text.split()[-1:] not in ([], ["0"]), f"Arch: {what}", repr(text))
            say(vm.ssh("arch", "tester", "mkdir -p ~/.vmslots && id -un")[1].strip() == "tester", "Arch: the user logs in with the key")
            code, text = vm.ssh("arch", "root", "true", "-o", "PubkeyAuthentication=no")
            say(code == 255 and "(publickey)" in text, "Arch: no login by password", text)
            code, text = vm.tool("verify", "arch")
            say(not code and "not a byte has changed" in text, "after Arch's start: C, D and EFI the same", text)
            code, text = vm.tool("settle", "arch")
            say(not code, "settle", text)
            code, text = vm.tool("start", "arch")
            say(not code, "Arch asks for itself once more", text)
            time.sleep(20)
            say(vm.linux("arch", 240), "and starts again")
            text = vm.ssh("arch", "tester", "findmnt -no FSTYPE /ram; touch /ram/calicos/x && echo mine; "
                          "timedatectl show -p LocalRTC --value")[1]
            say(text.split() == ["tmpfs", "mine", "yes"], "after settle: /ram for the tests, local time in the clock", text)
            # As root: others can't look into these folders. The files from before settle stay on the disk
            text = vm.ssh("arch", "root", "test -f /run/log/journal/$(cat /etc/machine-id)/system.journal && echo memory; "
                          "find /var/log/journal -name '*.journal' -newermt \"$(uptime -s)\" | wc -l")[1]
            say(text.split() == ["memory", "0"], "the journal is in memory, and nothing of this start is on the disk", text)
            chip = vm.ssh("arch", "root", "echo $(( $(date -ud \"$(cat /sys/class/rtc/rtc0/date) $(cat /sys/class/rtc/rtc0/time)\" +%s) - $(date -ud \"$(date '+%F %T')\" +%s) ))")[1]
            say(chip.strip().lstrip("-").isdigit() and abs(int(chip)) < 5, "the clock chip has local time", chip)
            vm.ssh("arch", "root", "mv /boot/vmlinuz-linux /boot/away; sync")
            code, text = vm.tool("start", "arch")
            say(vm.calicos(400), "Arch's kernel is missing: CalicOS starts by itself", text)
    with Vm("repair", *stick(a.iso)) as vm:
        if say(vm.linux("stick"), "the stick's system puts the kernel back"):
            vm.ssh("stick", "root", "mount /dev/nvme0n1p4 /mnt && mv /mnt/boot/away /mnt/boot/vmlinuz-linux; umount /mnt")
            vm.tool("start", "stick")
            vm.ended(120)
    with Vm("crash") as vm:
        if say(vm.linux("arch", 240), "Arch starts again"):
            vm.ssh("arch", "root", "sync; echo 1 >/proc/sys/kernel/sysrq; (sleep 1; echo c >/proc/sysrq-trigger) >/dev/null 2>&1 &")
            say(vm.calicos(400), "Arch crashes: CalicOS starts by itself")
    calicos_once("calicos-after")
    with Vm("both") as vm:
        if say(vm.calicos(), "CalicOS starts, and then"):
            text = vm.ssh("calicos", "temple", 'BootOnce("Arch Linux");')[1]
            say(vm.linux("arch", 240), "CalicOS's own BootOnce starts Arch", text)
            say(vm.ssh("arch", "root", "efibootmgr | grep -c BootNext")[1].strip() == "0", "without the firmware's BootNext")
            vm.ssh("arch", "root", "systemctl reboot")
            time.sleep(10)
            say(vm.calicos(400), "an ordinary restart of Arch: CalicOS")
    with Vm("stick2", *stick(a.iso)) as vm:
        if say(vm.linux("stick"), "the stick's system again"):
            code, text = vm.tool("undo", "stick", "--yes")
            say("E is the drive it was" in text, "undo: E is a drive again", text)
            code, text = vm.tool("check", "stick")
            say(not code and "E has 0 files" in text, "and it's empty and readable", text)
            say("Arch Linux" not in vm.ssh("stick", "root", "efibootmgr")[1], "Arch's boot entry is gone")
            vm.ssh("stick", "root", "systemctl poweroff")
            vm.ended(60)
    say(tool.read(DISK, 0, 1)[:440] == bytes(range(1, 221)) * 2, "the boot code in front is the same")
    calicos_once("calicos-undone")
    print(f"{len(FAILED)} failed" if FAILED else "all passed")
    if not FAILED:
        DISK.unlink()
    return bool(FAILED)


if __name__ == "__main__":
    sys.exit(main())

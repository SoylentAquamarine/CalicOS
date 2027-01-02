#!/usr/bin/env python3
"""Another system, once: python3 -B tools/tests/next_vm.py IMAGE [other.efi setup.efi slow.efi]

BootOnce, the note it leaves, and the loader that follows it (Boot/UEFI/LdrNext.HC), on a disk laid out like the HP's. The
other system is tools/tests/uefi/other.c; the same program first writes the firmware's boot list. About 7 minutes.
"""
import re
import shutil
import socket
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import arch_beside_vm as ab, beside_vm as bv, slot_vm as sv  # noqa: E402

W = ROOT / "build/next"
ab.WORK, ab.DISK, ab.VARS = W, W / "disk.raw", W / "vars.fd"
SECOND = W / "second.raw"
say = ab.say
NOTE, LIST = "C:/etc/NEXTBOOT.TXT", "C:/etc/BOOTLIST.TXT"
LINES = ["- 00A0 Other system", "- 00A1 Comes back", "- 00A2 No file", "- 00A3 Twin", "- 00A4 Twin", "- 00A6 Whole disk",
         "- 00A7 $BK,1$ %s ??", "- 00A8 No such disk", "- 00A9 Arguments", "- 00AA Damaged"]


def programs():
    for name, more in (("other", []), ("setup", ["-DSETUP"]), ("slow", ["-DSLOW"])):
        subprocess.run(["clang", "-target", "x86_64-unknown-windows", "-ffreestanding", "-fno-stack-protector", "-fshort-wchar",
                        "-mno-red-zone", "-mno-stack-arg-probe", "-fno-builtin", "-O2", "-nostdlib", "-fuse-ld=lld-link",
                        "-Wl,-subsystem:efi_application", "-Wl,-entry:efi_main", *more, "-o", W / f"{name}.efi",
                        ROOT / "tools/tests/uefi/other.c"], check=True)


def second_disk():
    """A GPT disk with one EFI partition."""
    with SECOND.open("wb") as f:
        f.truncate(80 << 20)
    subprocess.run(["sfdisk", "-q", SECOND], input="label: gpt\nstart=2048, size=131072, type=U\n", text=True, check=True)
    sv.run("mkfs.fat", "-F", "32", "--offset=2048", SECOND, 65536)
    at = f"{SECOND}@@{2048 * 512}"
    sv.run("mmd", "-i", at, "::/EFI", "::/EFI/BOOT")
    sv.run("mcopy", "-i", at, W / "other.efi", "::/EFI/BOOT/BOOTX64.EFI")


class Vm(ab.Vm):
    def __init__(self, name, *more):
        super().__init__(name, "-drive", f"id=s,if=none,format=raw,cache=unsafe,file={SECOND}", "-device", "ide-hd,drive=s,bus=ide.0", *more)

    def heard(self):
        return (W / f"{self.name}.serial").read_bytes().decode("latin-1")

    def do(self, code):
        return self.ssh("calicos", "temple", code)[1]

    def restart(self, code='Spawn(&Reboot,NULL,"Reboot");'):
        """Run code that restarts CalicOS, and wait until it's gone. Gives what it said."""
        text = self.do(code)
        self.wait(60, lambda: "up-ok" not in self.do('"up-ok\\n";'))
        return text

    def log(self):
        """What the loader wrote."""
        r = subprocess.run(["mtype", "-i", f"{ab.DISK}@@{2048 * 512}", "::/TOSLOAD.TXT"], capture_output=True, env=sv.ENV)
        return r.stdout.decode("latin-1")


def once(which):
    """BootOnce in a task of its own: a session that restarts the computer itself isn't closed, and ssh waits for a minute."""
    return f'U0 Once(I64) {{BootOnce("{which}");}} Spawn(&Once,NULL,"Once");'


def note(text):
    return f'FileWrite("{NOTE}","{text}",{len(text)});Spawn(&Reboot,NULL,"Reboot");'


def main():
    image = Path(sys.argv[1]).resolve()
    given = [Path(x).resolve() for x in sys.argv[2:]]
    shutil.rmtree(W, ignore_errors=True)
    W.mkdir(parents=True)
    ab.make_disk(image)
    if given:
        shutil.copyfile(given[0], W / "other.efi")
        shutil.copyfile(given[1], W / "setup.efi")
        shutil.copyfile(given[2], W / "slow.efi")
    else:
        programs()
    second_disk()
    en = f"{ab.DISK}@@{54687744 * 512}"
    sv.run("mmd", "-i", en, "::/EFI/OTHER")
    for name in ("OTHER", "BACK"):
        sv.run("mcopy", "-i", en, W / "other.efi", f"::/EFI/OTHER/{name}.EFI")
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", ab.VARS)
    with Vm("setup", "-kernel", W / "setup.efi") as vm:
        if not say(vm.ended(90) and "SETUP done" in vm.heard(), "the firmware's boot list is made", vm.heard()):
            return 1

    # OVMF doesn't save a damaged entry, so it goes straight into its memory: the first piece says it is 580 bytes long
    path = b"\4\1\x44\2" + bytes(38) + b"\x7f\xff\4\0"
    bv.VARS = ab.VARS
    bv.set_var("Boot00AA", b"\1\0\0\0" + len(path).to_bytes(2, "little") + bv.wide("Damaged") + path)
    with Vm("a") as vm:
        if not say(vm.calicos(), "CalicOS starts"):
            return 1
        text = vm.do(f'U8 *bl=FileRead("{LIST}");"%$$Q\\n",bl;')
        lines = [x.strip() for x in text.replace("\\n", "\n").splitlines()]
        say(all(x in text or x.replace("$", "\\d") in text for x in LINES) and "Switched off" not in text, "the list has every entry that is on", text)
        say(any(re.match(r'"?\* 0080 CalicOS', x) for x in lines), "CalicOS is in the boot order", text)
        shown = vm.do("BootEntries;")
        say("00A0 Other system" in shown and "only when asked for" in shown and "%s" in shown, "BootEntries shows them", shown)
        ms = re.search(r"Boot entries: (\d+), variables looked at: (\d+), ms: (\d+)(?:, list written at ms: (\d+))?", vm.log())
        say(ms and int(ms[3]) <= 300, f"reading the firmware's list: {ms and ms[0]}", vm.log())
        for which, answer in (("Nobody", "no such entry"), ("Twin", "2 entries"), ("00A5", "no such entry"), ("", "")):
            text = vm.do(f'"=%d\\n",BootOnce("{which}");')
            say("=0" in text and answer in text, f"BootOnce refuses {which or 'nothing'}", text)
        say("up-ok" in vm.do(f'if (!FileFind("{NOTE}")) "up-ok\\n";'), "and leaves no note")

        for i, (what, code, why) in enumerate((
                ("the file comes back", once("Comes back"), "it came back"),
                ("no such file", once("00A2"), "not loaded"),
                ("a damaged entry", once("Damaged"), "its entry is damaged"),
                ("no such disk", once("No such disk"), "volumes that fit"),
                ("another name than the number's", note("00A0 Comes back"), "another name"),
                ("only a number", note("00A0"), "not understood"),
                ("an entry that is off", note("00A5 Switched off"), "another name"),
                ("a number that isn't there", note("00B1 Other system"), "there is no"),
                ("nonsense", note("zz" * 60), "not understood"))):
            before = vm.heard().count("OTHER ran")
            text = vm.restart(code)
            up = vm.calicos()
            log = vm.log()
            say(up and why in log, f"{what}: CalicOS starts", text + log[:1000].partition("NEXTBOOT")[2][:300])
            say(vm.heard().count("OTHER ran") - before == (i == 0), f"{what}: the other system ran {int(i == 0)} times", vm.heard())
            say("gone" in vm.do(f'if (!FileFind("{NOTE}")) "gone\\n";'), f"{what}: the note is gone")
        vm.restart(once("Arguments"))
        say(vm.calicos() and "WITH " + ("root=/dev/x and more, " * 14)[:300] + "!" in vm.heard(), "the entry's own arguments reach the file", vm.heard())
        vm.do(once("Other system"))
        say(vm.wait(120, lambda: re.search(r"OTHER ran:\\EFI\\OTHER\\OTHER.EFI", vm.heard())), "BootOnce by name: the other system runs", vm.heard())
        vm.tell("system_reset")
        say(vm.calicos(), "the start after that is CalicOS")
        vm.do(once("00A3"))
        say(vm.wait(120, lambda: vm.heard().count("OTHER.EFI") == 2), "BootOnce by number: it runs", vm.heard())
        vm.tell("system_reset")
        say(vm.calicos(), "and then CalicOS again")
        n = vm.heard().count("OTHER ran")
        vm.do(once("Whole disk"))
        say(vm.wait(120, lambda: vm.heard().count("OTHER ran") == n + 1), "an entry without a file: the firmware starts it", vm.heard())
        vm.tell("system_reset")
        say(vm.calicos(), "once")
        vm.restart()
        say(vm.calicos() and vm.heard().count("OTHER ran") == n + 1, "an ordinary restart is CalicOS")
        vm.restart()
        vm.calicos()
        old = vm.log()
        say("list written" not in old and "Boot entries" in old, "a list that is the same isn't written again", old)
    # A note the loader can't delete: it must never be followed
    sv.run("mcopy", "-o", "-i", f"{ab.DISK}@@{2048 * 512}", "-", "::/etc/NEXTBOOT.TXT", data=b"00A0 Other system")
    sv.run("mattrib", "+r", "-i", f"{ab.DISK}@@{2048 * 512}", "::/etc/NEXTBOOT.TXT")
    with Vm("locked") as vm:
        say(vm.calicos() and "OTHER ran" not in vm.heard(), "a note that can't be deleted isn't followed", vm.heard())
        say("not followed" in vm.log(), "and the log says so", vm.log())
    # A firmware so slow that there isn't time for all its entries
    c = f"{ab.DISK}@@{2048 * 512}"
    was = sv.run("mtype", "-i", c, "::/etc/BOOTLIST.TXT")
    sv.run("mcopy", "-i", c, "::/EFI/BOOT/BOOTX64.EFI", W / "real.efi")
    sv.run("mcopy", "-i", c, W / "real.efi", "::/EFI/BOOT/REAL.EFI")
    sv.run("mcopy", "-o", "-i", c, W / "slow.efi", "::/EFI/BOOT/BOOTX64.EFI")
    with Vm("slow") as vm:
        say(vm.calicos() and "SLOW" in vm.heard(), "CalicOS starts with a slow firmware", vm.heard())
        ms = re.search(r"looked at: (\d+), ms: (\d+), not all", vm.log())
        say(ms and int(ms[2]) < 400, f"it stops in time: {ms and ms[0]}", vm.log())
    say(was.count(b"\n") > 15 and sv.run("mtype", "-i", c, "::/etc/BOOTLIST.TXT") == was, "and the list stays as it was")
    print(f"{len(ab.FAILED)} failed" if ab.FAILED else "all passed")
    if not ab.FAILED:
        ab.DISK.unlink()
    return bool(ab.FAILED)


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""The Recycle Bin in QEMU, power cuts included: python3 -B tools/tests/bin_vm.py build/calicos-REV.raw

CalicOS runs BinT.HC once while every disk write is recorded. Then the writes of its last deletion are
replayed one by one: after each, the file must be complete in its old place or in the bin. Where it has
both names, that disk is started: CalicOS must leave the file in its old place only. About 2 minutes.
"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import power_cut as pc, slot_vm as sv  # noqa: E402

OLD, BIN, SIZE = "::/Home/BinT/Cut.TXT", "::/RecycleBin", 299999


def ssh_runner(source):
    """Exercise the image's SshRun and output hooks without keys or a network.
    Substitute only the channel sink and give the test its own symbols.
    """
    hooks = source[source.index(b"U0 SshCapChar("):source.index(b"\nU0 SshGlobalReq(")]  # The output hooks only
    run = source[source.index(b"I64 SshRun("):source.index(b"U0 SshPrompt(")]
    run = run.replace(b"  s->last_t=cnts.jiffies;\n", b"")  # The session's own clock: s is only a name here
    assert not re.search(rb"(?<!F)s->", run), "SshRun uses more of the session now"
    assert hooks.count(b"\n}\n") == 3, "other functions stand between the output hooks now"
    return (hooks + run).replace(b"CSsh *", b"U8 *").replace(b"Ssh", b"BinTSsh").replace(
        b"ssh_", b"bint_ssh_").replace(b"SSH_CAP_MAX", b"4096")


def inject(raw, task):
    c = f"{raw}@@{sv.C*512}"
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    if once.count(sv.MARK) != 1:
        raise RuntimeError("Once.HC has changed: no place for the test")
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(sv.MARK, b'Adam("#include \\"::/Home/BinT\\";");\n' + sv.MARK))
    if task:
        source = sv.run("mtype", "-i", c, "::/System/Network/Ssh/Ssh.HC")
        task = task.replace(b"// SSH_RUNNER", ssh_runner(source))
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/BinT.HC", data=task)


def record(raw, folder):
    """Run until the last file is written, and record every write."""
    log = folder / "log"
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-serial", f"file:{folder}/serial", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         *pc.qemu_args(raw, folder / "over.qcow2", log, "sata")],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    try:
        end, seen, done = time.time() + 150, 0, False
        while time.time() < end and not done and vm.poll() is None:
            vm.stdin.write(b"info status\n")  # see slot_vm.start
            vm.stdin.flush()
            time.sleep(0.25)
            with log.open("rb") as f:
                f.seek(max(0, seen - 64))
                new = f.read()
            seen += max(0, len(new) - 64)
            done = b"BINTEND TXT" in new
        time.sleep(1)
        vm.stdin.write(f"screendump {folder}/end.ppm\nquit\n".encode())
        vm.stdin.flush()
        vm.wait(20)
    finally:
        vm.kill()
        vm.wait()
    if not done:
        said = [x.replace(b"\0", b"") for x in log.read_bytes().split(b"\n") if b"Compile error" in x and b"BinT" in x]
        raise RuntimeError("the test program didn't finish. " + b"; ".join(said).decode("latin-1")[-200:])
    return log, pc.read_log(log)


def look(raw):
    """Which names the file has: (old place whole, in the bin whole)."""
    c = f"{raw}@@{sv.C*512}"
    whole = lambda data: len(data) == SIZE and not data.strip(b"x")
    old = whole(sv.run("mtype", "-i", c, OLD, ok=False))
    names = sv.run("mdir", "-b", "-i", c, BIN, ok=False).decode(errors="replace").split()
    return old, any(whole(sv.run("mtype", "-i", c, n, ok=False)) for n in names if n.endswith("-Cut.TXT"))


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / "build/binvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw, both = folder / "disk.raw", folder / "both.raw"
    sv.tagged(image, raw)
    inject(raw, (ROOT / "tools/tests/BinT.HC").read_bytes())
    log, entries = record(raw, folder)
    ready, stages, bad = False, [], 0
    with log.open("rb") as source, raw.open("r+b", buffering=0) as disk:
        for entry in entries:
            if not entry.write:
                continue
            source.seek(entry.offset)
            data = source.read(entry.blocks*512)
            disk.seek(entry.sector*512)
            disk.write(data)
            if b"BINREADYTXT" in data and not ready:
                ready = True
            if ready and not (stages and stages[-1] == "done"):
                now = look(raw)
                if not any(now):
                    bad += 1
                if now == (True, True) and not both.exists():
                    shutil.copyfile(raw, both)
                if not stages or stages[-1] != now:
                    stages.append(now)
                if b"BINDONE TXT" in data:
                    stages.append("done")
    c = f"{raw}@@{sv.C*512}"
    said = sv.run("mtype", "-i", c, "::/Logs/BinTEnd.TXT", ok=False).decode(errors="replace")
    print(said)
    print("the deleted file, as (old place, bin):", stages, f"{bad} moments without it")
    failed = ("BAD" in said or "ok typed deletes complete" not in said or
              said.count("ok ") < 18 or bad or stages[-2:] != [(False, True), "done"])
    if both.exists():
        b = f"{both}@@{sv.C*512}"
        inject(both, b"")
        sv.start(both, folder, 45)
        print("both names, after a start:", look(both))
        failed |= look(both) != (True, False)
        for n, disk in (("run", raw), ("repaired", both)):
            part = folder / "part"
            with disk.open("rb") as f, part.open("wb") as out:
                f.seek(sv.C*512)
                out.write(f.read(307200*512))
            check = subprocess.run(["fsck.fat", "-n", part], capture_output=True, text=True).stdout
            print(f"fsck.fat, {n}:", check.strip()[-600:])
    else:
        print("never saw both names")
        failed = True
    print("FAILED" if failed else "PASSED")
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())

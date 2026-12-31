#!/usr/bin/env python3
"""The rules of the games in QEMU: python3 -B tools/tests/games_vm.py build/calicos-REV.raw [--here]

CalicOS plays hundreds of games without a window and checks them. --here: with the worktree's src/Games
in place of the image's. Under a minute.
"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"  # by now the drivers and settings are loaded


def games(c):
    """Copy the worktree's games with a folder of their own."""
    for folder in (p for p in (ROOT / "src/Games").iterdir() if (p / "Run.HC").exists()):
        sv.run("mmd", "-i", c, f"::/Games/{folder.name}", ok=False)
        for file in folder.iterdir():
            sv.run("mdel", "-i", c, f"::/Games/{folder.name}/{file.name}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, str(file), f"::/Games/{folder.name}/{file.name}")


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / "build/gamesvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    if "--here" in sys.argv:
        games(c)
    for file in (ROOT / "tools/tests/games").iterdir():
        sv.run("mcopy", "-o", "-i", c, str(file), f"::/Home/{file.name}")
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'Adam("#include \\"::/Home/GamesT\\";");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    text = ""
    try:
        end = time.time() + 35
        while time.time() < end and "right" not in text and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            text = sv.run("mtype", "-i", c, "::/Home/GamesT.TXT", ok=False).decode(errors="replace")
        for key in "" if text else "spc down down down down right down ret".split():  # the system messages
            vm.stdin.write(f"sendkey {key}\n".encode())
            vm.stdin.flush()
            time.sleep(0.4)
        time.sleep(1)
        vm.stdin.write(f"screendump {folder}/end.ppm\n".encode())
        vm.stdin.flush()
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    print(text or f"no result: see {folder}/end.ppm")
    results = re.findall(r"(\d+) right, (\d+) wrong", text)
    sys.exit(not results or any(int(bad) or not int(good) for good, bad in results))


if __name__ == "__main__":
    main()

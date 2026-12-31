#!/usr/bin/env python3
"""Every one-file game in ring 3: python3 -B tools/tests/ring3_games_vm.py build/calicos-REV.raw [GAME ...]

Three at a time, each in a virtual machine of its own: start it as the Start menu does (ProgStart), press
some keys, take two pictures, then Shift-Esc. It must compile, show a picture, not fault, and end. About 20 s
for three, 4 minutes for all. The pictures are in build/ring3-games/NAME.png: look at them, a program can't.
For a fault: the function and line, from the compiler's map. --ring0 runs them as before, to compare.
"""
import re
import shutil
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
KEYS = ("spc", "right", "up", "spc")
FIRST = {"X-Caliber/Run": ("esc",), "Wenceslas": ("esc",)*3,  # Messages, before it starts
         "Programs/TimeClock/Run": ("i", "a", "esc", "o", "esc"),
         "ToTheFront/Run": ("ret",)*3 + ("esc",)}  # Seed, two players, the rules
MOUSE = {"X-Caliber/Run": ((268, 150), "SpaceWalk is lit: a click on its panel")}
MAKE = b"    res=Cmp(prj,,to);"
MAKE_MAP = b'    res=Cmp(prj,"::/Home/R3MAP",to);'
GUEST = r'''Adam("U0 R3Watch(CTask *t){while (TaskValidate(t)) Sleep(100);FileWrite(\"::/Home/GONE.TXT\",\"gone\",4);}\n");
Adam("Spawn(&R3Watch,0x%X,\"Watch\");\n",Fs);
Sleep(5000);
WinToTop(Fs);
FileWrite("::/Home/RES.TXT","start",5);
@RUN@
FileWrite("::/Home/RES.TXT","ended",5);
I64 mz;
U8 *mt,*dt=DocSave(DocPut);
FileWrite("::/Home/DOC.TXT",dt,StrLen(dt));
if (FileFind("::/Home/R3MAP.MAP.Z") && (mt=FileRead("::/Home/R3MAP.MAP.Z",&mz))) FileWrite("::/Home/MAP.TXT",mt,mz);
FileWrite("::/Home/END.TXT","end",3);
;
'''


def where(text, at):
    """The function and line of an address in a ring 3 program. The line tables are behind the map's text."""
    cut, at = text.find("\0"), at & 0x7FFFFFFF
    if cut < 0:
        return "no map"
    raw, tables, pos, best = text[cut+1:].encode("latin-1"), {}, 0, None
    while pos+16 <= len(raw):
        num, _, size, _ = struct.unpack_from("<4I", raw, pos)
        if not num:
            break
        tables[num] = raw[pos+16:pos+16+size]
        pos += 16+size
    for m in re.finditer(r'\$LK,"([^"]*)",A="FL:([^",]*),(\d+)",BI=(\d+)\$', text):
        table = tables.get(int(m[4]), b"")
        if len(table) < 12:
            continue
        first = struct.unpack_from("<I", table)[0]
        for i, a in enumerate(struct.unpack_from(f"<{(len(table)-8)//4}I", table, 8)):
            if a and a <= at and (not best or a > best[0]):
                best = (a, m[1], m[2], first+i)
    return best and f"{best[1]}, {best[2]} line {best[3]}"


def play(image, out, name, ring0):
    path, name = name, name.replace("/", "-")
    folder = out / name
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/Home/{f}.TXT", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    make = sv.run("mtype", "-i", c, "::/System/Ring3/Make.HC")
    assert once.count(HOOK) == 1 and make.count(MAKE) >= 1
    put("System/Ring3/Make.HC", make.replace(MAKE, MAKE_MAP, 1))
    where_at = path if path.startswith("Programs/") else "Games/" + path
    run = f'#include "C:/{where_at}"' if ring0 else f'ExePutS(ProgStart("C:/{where_at}.HC"));'
    put("Home/G.HC", GUEST.replace("@RUN@", run).encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/v.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(text):
        vm.stdin.write(text.encode() + b"\n")
        vm.stdin.flush()

    def wait(seconds, done=lambda: False):
        end = time.time() + seconds
        while time.time() < end and not done():
            for _ in range(2):  # QEMU on this PC misses finished disk reads unless it is spoken to
                say("info status")
                time.sleep(.25)

    shots = []

    def shot():
        shots.append(folder / f"{len(shots)}.ppm")
        say(f"screendump {shots[-1]}")
        wait(.5)
    try:
        wait(45, lambda: get("RES"))
        wait(3)
        shot()
        first = get("RES")
        for key in FIRST.get(path, ()) + KEYS:
            say("sendkey " + key)
            wait(.5)
        if path in MOUSE:
            (x, y), _ = MOUSE[path]
            for _ in range(10):
                say(f"mouse_move {x//10} {y//10}")
                time.sleep(.05)
            say("mouse_button 1")
            wait(.5)
            say("mouse_button 0")
        wait(1)
        shot()
        for _ in range(2):  # BlackDiamond drops what comes in the same moment as Shift, in ring 0 too: only Esc
            say("sendkey esc" if name == "BlackDiamond" else "sendkey shift-esc")
            wait(4, lambda: get("END"))
            if get("END") or name == "TicTacToe":
                break
        if name == "TicTacToe" and not get("END"):  # It never reads a key: its X
            for _ in range(2):  # The first click asks it, the second, two seconds later, ends it
                for _ in range(40):
                    say("mouse_move 10 -8")
                    time.sleep(.03)
                say("mouse_move -16 11")  # From the corner to the X
                time.sleep(.2)
                say("mouse_button 1")
                wait(.5)
                say("mouse_button 0")
                wait(3, lambda: get("GONE"))
        if "Logic" in name and not get("END"):  # It goes on asking, in ring 0 too
            say("sendkey ctrl-alt-c")
            wait(5, lambda: get("END"))
        shot()
        ended = bool(get("END") or get("GONE"))
        doc, symbols = get("DOC"), get("MAP")
        files = sv.run("mdir", "-b", "-/", "-i", c, "::/Home/Ring3", ok=False).decode()
        kept = "TimeClock" not in name or ring0 or "Files/TimeClock/TimeFile.DATA" in files
    finally:
        vm.kill()
        vm.wait()
    try:
        from PIL import Image
        pictures = [Image.open(s).convert("RGB") for s in shots]
        w, h = pictures[0].size
        both = Image.new("RGB", (len(shots)*w, h))
        for i, p in enumerate(pictures):
            both.paste(p, (i*w, 0))
        both.save(out / f"{name}.png")
    except ImportError:
        pass
    shutil.rmtree(folder)
    (out / f"{name}.txt").write_text(doc)
    fault = re.search(r"fault (\d+) at (\w+), address (\w+)", doc)
    if fault:
        return name, f"{fault[0]}: {where(symbols, int(fault[2], 16))}"
    bad = re.search(r"ERROR:|can't start|Not there for programs[^\n]*", doc)
    if bad:
        return name, bad[0] + " " + doc[bad.end():bad.end()+160].replace("\n", " ")
    if first != "start":
        return name, "not running after 3 s: " + (first or "no answer")
    if not kept:
        return name, "its file isn't in its own folder"
    return name, "" if ended else "didn't end after Shift-Esc"


def main():
    ring0 = "--ring0" in sys.argv
    args = [a for a in sys.argv[1:] if a != "--ring0"]
    image = Path(args[0]).resolve()
    names = args[1:] or sorted([p.stem for p in (ROOT / "src/Games").glob("*.HC")] +
                               [f"{p.parent.name}/Run" for p in (ROOT / "src/Games").glob("*/Run.HC")] +
                               ["Stadium/Stadium"] +
                               [f"Programs/{p}/Run" for p in ("Eyes", "Logic", "Span", "Strut", "TimeClock")])
    out = ROOT / "build" / ("ring3-games0" if ring0 else "ring3-games")
    out.mkdir(parents=True, exist_ok=True)
    failed = 0
    with ThreadPoolExecutor(3) as pool:
        for name, why in pool.map(lambda n: play(image, out, n, ring0), names):
            failed += bool(why)
            print(f"{'FAIL' if why else 'ok  '} {name}{': ' + why if why else ''}", flush=True)
    print(f"{failed} failed" if failed else "all passed", "- pictures in", out)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

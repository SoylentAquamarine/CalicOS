#!/usr/bin/env python3
"""The screen in QEMU: python3 -B tools/tests/video_vm.py IMAGE [--src] TEST [SIZE...]

time    tools/hp/DrawTime.HC at each size: how long one picture takes
same    every dot on the screen compared with what should be there: random changes, full colour, the pointer,
        windows, a program that ends. Then two pictures from outside, the second after a forced redraw
--src: with the display driver of this checkout. A SIZE is 1024x768, "scaled", a size the
firmware doesn't have: then the picture is enlarged. Without one: the three usual ones. Pictures and disks are in build/video.
"""
import re
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402
from tools.tests.ssh_guest import Guest  # noqa: E402

SIZES = ("640x480", "1024x768", "1920x1080")
SRC = ("System/Adam/Gr/GrDisp.HC",)
WORK = ROOT / "build/video"


def plain(text):
    return re.sub(r"\$[^$]*\$", "", text).replace("\r", "")


def guest(image, size, src, files=(), args=()):
    """A desktop at SIZE. None: no size chosen."""
    folder = WORK / re.sub(r"\W", "-", size or "none")
    folder.mkdir(parents=True, exist_ok=True)
    extra = list(files)
    if size:
        extra.append(("VIDEO.TXT", size.encode()))
    if src:
        extra += [(name, (ROOT / "src" / name).read_bytes()) for name in SRC]
    return Guest(image, folder, extra=extra, args=args)


def times(image, sizes, src):
    bad = 0
    tool = (ROOT / "tools/hp/DrawTime.HC").read_bytes()
    for size in sizes:
        g = guest(image, size, src, [("Home/DrawTime.HC", tool)])
        try:
            g.do("WinMax;Sleep(3000);")
            said = plain(g.do('ExeFile("C:/Home/DrawTime.HC");DrawTime;', 90))
            print(f"--- {size}\n{said.strip()}", flush=True)
            bad += "DrawTime: done" not in said
            g.shot("after")
        finally:
            g.stop()
    return bad


def same(image, sizes, src):
    bad = 0
    tool = (ROOT / "tools/tests/video/Same.HC").read_bytes()
    for size in sizes:
        g = guest(image, size, src, [("Home/Same.HC", tool)])
        try:
            g.do("Sleep(3000);")
            said = plain(g.do('ExeFile("C:/Home/Same.HC");VsRandom(300);VsDesktop;"screen %d %d drawn %d %d\\n",'
                              'efi_fb->width,efi_fb->height,GR_WIDTH,GR_HEIGHT;', 300))
            good = len(re.findall(r": 0 wrong of [1-9]", said)) == 3
            g.order("VsTwice;")
            time.sleep(0.7)
            one = g.shot("one").read_bytes()
            time.sleep(1.8)
            two = g.shot("two").read_bytes()
            g.answer(0)
            pictures = len(one) > 640*480*3 and one == two
            print(f"--- {size}: {'ok' if good and pictures else 'FAIL'}, pictures equal: {pictures}\n{said.strip()}", flush=True)
            bad += not (good and pictures)
        finally:
            g.stop()
    return bad


def main():
    words = [a for a in sys.argv[1:] if a != "--src"]
    image, test, sizes = Path(words[0]).resolve(), words[1], words[2:] or SIZES
    bad = {"time": times, "same": same}[test](image, sizes, "--src" in sys.argv)
    print(f"{bad} failed" if bad else "all passed")
    return int(bool(bad))


if __name__ == "__main__":
    sys.exit(main())

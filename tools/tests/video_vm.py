#!/usr/bin/env python3
"""The screen in QEMU: python3 -B tools/tests/video_vm.py IMAGE [--src] TEST [SIZE...]

time    tools/hp/DrawTime.HC at each size: how long one picture takes
same    every dot on the screen compared with what should be there: random changes, full colour, the pointer,
        windows, a program that ends. Then two pictures from outside, the second after a forced redraw
pick    PopUpPickFile: seconds until its list is there
own     no size chosen: which one does the loader take? With monitors of several sizes, a broken one and none
--src: with the display driver of this checkout. A SIZE is 1024x768, "scaled", a size the
firmware doesn't have: then the picture is enlarged. Without one: the three usual ones. Pictures and disks are in build/video.
"""
import re
import sys
import time
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402
from tools.tests.ssh_guest import Guest  # noqa: E402

SIZES = ("640x480", "1024x768", "1920x1080")
SRC = ("System/Adam/Gr/GrDisp.HC",)
WORK = ROOT / "build/video"


def plain(text):
    return re.sub(r"\$[^$]*\$", "", text).replace("\r", "")


class Screen(Guest):
    """own: nobody has chosen a size. slot_vm.tagged writes one, take it away again."""
    own = False

    def put(self, name, data):
        if self.own:
            sv.run("mdel", "-i", self.c, "::/VIDEO.TXT", ok=False)
        sv.run("mdel", "-i", self.c, f"::/{name}.Z", ok=False)  # the packed one in the image
        super().put(name, data)


class Own(Screen):
    own = True


def guest(image, size, src, files=(), args=(), name=None):
    """A desktop at SIZE. None: no size chosen."""
    folder = WORK / re.sub(r"\W", "-", name or size or "none")
    folder.mkdir(parents=True, exist_ok=True)
    extra = list(files)
    if size:
        extra.append(("VIDEO.TXT", size.encode()))
    if src:
        extra += [(name, (ROOT / "src" / name).read_bytes()) for name in SRC]
    return (Screen if size else Own)(image, folder, extra=extra, args=args)


def times(image, sizes, src):
    bad = 0
    tool = (ROOT / "tools/hp/DrawTime.HC").read_bytes()
    for size in sizes:
        g = guest(image, size, src, [("Home/DrawTime.HC", tool)])
        try:
            g.do("WinMax;Sleep(3000);")
            said = plain(g.do('ExeFile("C:/Home/DrawTime.HC");', 90))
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
            g.do('ExeFile("C:/Home/Same.HC");')
            said = plain(g.do('VsRandom(300);VsDesktop;"screen %d %d drawn %d %d\\n",'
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


def pick(image, sizes, src):
    bad = 0
    for size in sizes:
        g = guest(image, size, src, [("Home/PickT.HC", (ROOT / "tools/tests/video/Pick.HC").read_bytes())])
        try:
            g.do("Sleep(4000);")
            g.do('ExeFile("C:/Home/PickT.HC");')
            said = plain(g.do('VpTime;', 500))
            print(f"--- {size}\n{said.strip()}", flush=True)
            bad += said.count("list there") != 3
        finally:
            g.stop()
    return bad


def screen(w, h):
    """QEMU's screen with a monitor that is made for W x H."""
    return ("-vga", "none", "-device", f"VGA,edid=on,xres={w},yres={h},vgamem_mb=64")


# name: QEMU's screen, VIDEO.TXT, then what must come: screen, drawing size. None: whatever, but it must work
OWN = {
    "1920x1080": (screen(1920, 1080), None, (1920, 1080), (1920, 1080)),
    "1440x900": (screen(1440, 900), None, (1440, 900), (1440, 896)),
    "800x600": (screen(800, 600), None, (800, 600), (800, 600)),
    "3840x2160": (screen(3840, 2160), None, (1920, 1080), (1920, 1080)),
    "2560x1080": (screen(2560, 1080), None, None, None),
    "no-edid": (("-vga", "none", "-device", "VGA,edid=off"), None, None, None),
    "ramfb": (("-vga", "none", "-device", "ramfb"), None, None, None),
    "chosen": (screen(1920, 1080), "1024x768", (1024, 768), (1024, 768)),
    "chosen-small": (screen(1920, 1080), "640x480", (640, 480), (640, 480)),
    "scaled": (screen(1920, 1080), "scaled", (640, 480), (640, 480)),
    "nonsense": (screen(1920, 1080), "hello", (640, 480), (640, 480)),
    "half": (screen(1920, 1080), "1920x1080/2", (1920, 1080), (960, 536)),
}


def own(image, names, src):
    bad = 0
    for name in names:
        args, video, wide, drawn = OWN[name]
        g = guest(image, video, src, args=args, name="own-" + name)
        try:
            g.do("Sleep(3000);")
            said = plain(g.do('"screen %d %d drawn %d %d\\n",efi_fb->width,efi_fb->height,GR_WIDTH,GR_HEIGHT;'))
            got = [int(n) for n in re.search(r"screen (\d+) (\d+) drawn (\d+) (\d+)", said).groups()]
            shot = Image.open(g.shot("desktop")).convert("RGB")
            log = g.get("TOSLOAD.TXT").decode("latin-1")
            line = " / ".join(x.strip() for x in log.splitlines() if x.startswith(("Screen's own", "Using", "That size", "GOP modes (c")))
            fine = (wide in (None, tuple(got[:2]))) and (drawn in (None, tuple(got[2:]))) and shot.size == tuple(got[:2])
            fine = fine and ("Screen's own" in log) == (video is None)
            print("ok  " if fine else "FAIL", f"{name}: screen and drawing {got}, picture {shot.size}; {line}", flush=True)
            bad += not fine
        finally:
            g.stop()
    return bad


def main():
    words = [a for a in sys.argv[1:] if a != "--src"]
    image, test, sizes = Path(words[0]).resolve(), words[1], words[2:] or (tuple(OWN) if words[1] == "own" else SIZES)
    bad = {"time": times, "same": same, "pick": pick, "own": own}[test](image, sizes, "--src" in sys.argv)
    print(f"{bad} failed" if bad else "all passed")
    return int(bool(bad))


if __name__ == "__main__":
    sys.exit(main())

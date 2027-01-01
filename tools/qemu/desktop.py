#!/usr/bin/env python3
"""Is the CalicOS desktop on the screen? Used by tools/build.sh (step 5) and tools/qemu/smoke.py.

    python3 tools/qemu/desktop.py SCREENSHOT      # exit 0 if the desktop is up
"""
import sys

from PIL import Image

# The classic desktop at any size: teal background in the middle, grey taskbar below.
TEAL, GREY = (0, 170, 170), (170, 170, 170)
# QEMU's VGA (BIOS start) shows 168 where the UEFI frame buffer shows 170.
TOLERANCE = 3


def probes(image):
    w, h = image.size
    return ((w // 2, h * 5 // 12), TEAL), ((w // 2, h - 10), GREY)


def is_desktop(image):
    """image: a PIL RGB image."""
    if image.width < 640 or image.height < 480:
        return False
    return all(abs(a - b) <= TOLERANCE
               for point, want in probes(image)
               for a, b in zip(image.getpixel(point), want))


def main(argv):
    image = Image.open(argv[1]).convert('RGB')
    print('screen', image.size, *[image.getpixel(p) for p, _ in probes(image)])
    return 0 if is_desktop(image) else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))

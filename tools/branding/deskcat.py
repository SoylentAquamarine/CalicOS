#!/usr/bin/env python3
"""Draw the desktop cat's poses: python3 -B tools/branding/deskcat.py [preview.png]

Our own drawing, from circles and lines, in the colors of the logo's left cat. It writes
src/System/Settings/CatArt.HC. One letter a dot: k ink, w white, o orange, b black patch, p pink.
"""
import math
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
W, H, S = 40, 28, 5


def ellipse(cx, cy, rx, ry):
    return lambda x, y: ((x-cx)/rx)**2 + ((y-cy)/ry)**2 <= 1


def line(width, *pts):
    def hit(x, y):
        for (ax, ay), (bx, by) in zip(pts, pts[1:]):
            dx, dy = bx-ax, by-ay
            t = max(0, min(1, ((x-ax)*dx + (y-ay)*dy) / (dx*dx + dy*dy)))
            if math.hypot(x-ax-t*dx, y-ay-t*dy) <= width/2:
                return True
        return False
    return hit


def poly(*pts):
    def hit(x, y):
        inside = False
        for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
            if (ay > y) != (by > y) and x < (bx-ax)*(y-ay)/(by-ay) + ax:
                inside = not inside
        return inside
    return hit


def mask(shapes):
    n = [(i + .5)/S for i in range(S)]
    return {(x, y) for y in range(H) for x in range(W)
            if sum(any(s(x+i, y+j) for s in shapes) for i in n for j in n) * 2 > S*S}


class Pose:
    def __init__(self):
        self.dots = {}

    def part(self, shapes, *patches, fill="w"):
        """A filled shape with an ink line around it; patches color it inside."""
        m = mask(shapes)
        for x, y in m:
            edge = any((x+a, y+b) not in m for a, b in ((1, 0), (-1, 0), (0, 1), (0, -1)))
            self.dots[x, y] = "k" if edge else fill
        for color, shape in patches:
            for d in mask([shape]) & m:
                if self.dots[d] != "k":
                    self.dots[d] = color

    def dot(self, color, *places):
        for d in places:
            self.dots[d] = color

    def rows(self):
        return ["".join(self.dots.get((x, y), ".") for x in range(W)) for y in range(H)]


def head(p, x, y, eyes="open", side=True):
    """Orange ear at the back, black ear in front, like the logo's left cat."""
    p.part([ellipse(x, y, 7, 6.2), poly((x-6.5, y-2), (x-6, y-9.5), (x-0.5, y-5)),
            poly((x+.5, y-5), (x+5.5, y-9.5), (x+6.5, y-2))],
           ("o", ellipse(x-5, y-4, 5, 5.5)), ("b", ellipse(x+5.5, y-6.5, 3.6, 4)))
    ix, iy = int(x), int(y)
    a, b = (ix, ix+4) if side else (ix-3, ix+3)
    if eyes == "open":
        p.dot("k", (a, iy-1), (a, iy), (b, iy-1), (b, iy))
    else:
        p.dot("k", (a-1, iy), (a, iy+1), (a+1, iy), (b-1, iy), (b, iy+1), (b+1, iy))
    m = (a+b)//2
    p.dot("p", (m, iy+2), (m+1, iy+2))


def runner(back, front, tail, dy=0):
    p = Pose()
    p.part([line(3.6, *tail)], ("b", ellipse(*tail[-1], 4, 4)))
    for foot in (back[0], front[0]):  # the far legs
        x = 11 if foot is back[0] else 23
        p.part([line(4, (x, 17+dy), foot)])
    p.part([ellipse(17, 15+dy, 11, 6), *(line(4, (x, 17+dy), f) for x, f in ((12, back[1]), (22, front[1])))],
           ("o", ellipse(9, 13+dy, 5, 5)), ("b", ellipse(18, 10+dy, 4.5, 3.5)))
    head(p, 30, 11+dy)
    return p


def sitter(eyes="open", tail=0):
    p = Pose()
    p.part([line(3.8, (13, 25), (7, 25), (4, 22-tail), (5, 18-tail))], ("b", ellipse(5, 18-tail, 4, 4)))
    p.part([ellipse(18, 19, 8, 8.3), line(4, (22, 18), (24, 25.8)), line(4, (14, 25.5), (25, 25.5))],
           ("o", ellipse(12, 18, 4.5, 5)), ("b", ellipse(12.5, 24.5, 3, 2.5)))
    p.dot("k", (20, 22), (20, 23), (20, 24))
    head(p, 21, 10.5, eyes, side=False)
    return p


def sleeper(breath=0):
    p = Pose()
    p.part([ellipse(17, 21-breath*.5, 13, 6.4+breath*.5)], ("o", ellipse(10, 18, 6, 5)), ("b", ellipse(20, 15.5, 5, 3)))
    head(p, 28, 20, "shut", side=False)
    p.part([line(3.8, (5, 23), (11, 25.7), (20, 25.7))], ("b", ellipse(20, 25.7, 4, 4)))
    return p


def turned(rows):
    """Climbing: the runner with its head up."""
    return ["".join(rows[y][x] for y in range(H)) for x in reversed(range(W))]


def poses():
    a = runner(((2.5, 24), (5, 25.5)), ((33, 24.5), (30, 25.5)), ((7, 13), (2, 10), (2, 5)))
    b = runner(((15, 25.5), (17, 25.5)), ((19.5, 25.5), (22, 25.5)), ((7, 12), (3, 7), (6, 3)), dy=-1)
    c = runner(((9, 25.5), (13, 25.5)), ((21, 25.5), (25, 25.5)), ((7, 13), (2, 9), (3, 4)))
    ra, rb = a.rows(), b.rows()
    return [("run", ra), ("gather", rb), ("stand", c.rows()), ("sit", sitter().rows()), ("wag", sitter(tail=3).rows()),
            ("purr", sitter("shut").rows()), ("sleep", sleeper().rows()), ("breathe", sleeper(1).rows()),
            ("climb", turned(ra)), ("reach", turned(rb))]


def main():
    all_poses = poses()
    lines = ["//CatArt.HC - the desktop cat's poses, drawn by tools/branding/deskcat.py. Don't edit it here.",
             "//One letter a dot: k ink, w white, o orange, b black, p pink. 40 by 28; climbing 28 by 40."]
    lines += [f"#define CAT_{name.upper():<8}{i}" for i, (name, _) in enumerate(all_poses)]
    lines.append(f"U8 *cat_art[{len(all_poses)}]={{")
    for i, (_, rows) in enumerate(all_poses):
        lines += [f'  "{r}"' for r in rows]
        lines[-1] += "," if i < len(all_poses)-1 else "};"
    (ROOT / "src/System/Settings/CatArt.HC").write_text("\n".join(lines) + "\n")
    if len(sys.argv) > 1:
        from PIL import Image
        colors = {"k": (43, 43, 46), "w": (255, 255, 255), "o": (229, 138, 60), "b": (60, 60, 66), "p": (232, 138, 138)}
        im = Image.new("RGB", (44*5, 44*2), (0, 170, 170))
        for i, (_, rows) in enumerate(all_poses):
            for y, r in enumerate(rows):
                for x, ch in enumerate(r):
                    if ch != ".":
                        im.putpixel((i % 5*44 + x + 2, i//5*44 + y + 2), colors[ch])
        im.resize((im.width*6, im.height*6), Image.NEAREST).save(sys.argv[1])


if __name__ == "__main__":
    main()

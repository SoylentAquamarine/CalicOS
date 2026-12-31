#!/usr/bin/env python3
"""The last 1024 pointer movements of a CalicOS computer, as a real hand made them.

  python3 -B tools/pointer_log.py templemac [--save FILE.csv]

Reads memory over SSH, nothing else. Says for slow and fast movements how large the steps on the screen
were and how evenly the reports came. The file has: time in ms, 1 a mouse or 2 a trackpad, movement
it asked for (x, y), pointer (x, y)."""
import argparse
import csv
import re
import subprocess

ASK = ('I64 i,n=MinI64(ms_rec_cnt,1024);I32 *r;for (i=ms_rec_cnt-n;i<ms_rec_cnt;i++) '
       '{r=ms_rec+(i&1023)*8;"MR %d %d %d %d %d %d\\n",r[0],r[1],r[2],r[3],r[4],r[5];}')


def middle(values, part=.5):
    return sorted(values)[int((len(values) - 1) * part)] if values else 0


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("host")
    p.add_argument("--save")
    a = p.parse_args()
    said = subprocess.run(["ssh", "-n", "-o", "BatchMode=yes", "-o", "ConnectTimeout=20", a.host, ASK],
                          capture_output=True, timeout=120).stdout.decode("latin-1")
    rows = [tuple(map(int, m.groups())) for m in re.finditer(r"MR (-?\d+) (\d) (-?\d+) (-?\d+) (-?\d+) (-?\d+)", said)]
    if a.save:
        with open(a.save, "w", newline="") as f:
            csv.writer(f).writerows((t, k, x / 100, y / 100, px, py) for t, k, x, y, px, py in rows)
    for kind, name in (1, "mouse"), (2, "trackpad"):
        steps = {"slow": [], "fast": []}
        gaps = []
        for old, new in zip(rows, rows[1:]):
            t = new[0] - old[0]
            if new[1] != kind or old[1] != kind or not 0 <= t < 60:
                continue
            gaps.append(t)
            step = max(abs(new[4] - old[4]), abs(new[5] - old[5]))
            steps["slow" if step / max(t, 4) < .25 else "fast"].append(step)
        print(f"{name}: {sum(r[1] == kind for r in rows)} movements, between reports {middle(gaps)} ms, "
              f"9 of 10 under {middle(gaps, .9)} ms")
        for speed, s in steps.items():
            print(f"  {speed}: {len(s)}, step {middle(s)} pixels, 9 of 10 up to {middle(s, .9)}, largest {max(s, default=0)}")


if __name__ == "__main__":
    main()

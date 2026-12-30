#!/usr/bin/env python3
"""How much of the world's wired network hardware do CalicOS's drivers accept?

  git clone --depth 1 https://github.com/linuxhw/DevicePopulation
  python3 tools/driver_coverage.py DevicePopulation/README.md

Reads the device numbers from src/System/Drivers and compares them with how often each device
was seen by the users of linux-hardware.org (data: linuxhw/DevicePopulation, CC-BY-4.0, not
copied here). A number in a driver means it is accepted, not that it was tested.
"""
import re, sys
from pathlib import Path

DRV = Path(__file__).resolve().parent.parent / 'src/System/Drivers'
ADD = {'E1000.HC': ('8086', 'E1000Add'), 'E100.HC': ('8086', 'E100Add'),
       'RTL8168.HC': ('10ec', 'RTL8168Add'), 'NForce.HC': ('10de', 'NForceAdd')}

def ours():
    have = set()
    for name, (ven, fn) in ADD.items():
        text = (DRV / name).read_text(errors='replace')
        have |= {(ven, i.lower()) for i in re.findall(fn + r'\(0x([0-9A-Fa-f]{4})\)', text)}
    # Drivers that name their device in HwDriverAdd itself.
    for f in DRV.glob('*.HC'):
        for v, d in re.findall(r'HwDriverAdd\([^)]*,0x([0-9A-Fa-f]{4}),0x([0-9A-Fa-f]{4})', f.read_text(errors='replace')):
            have.add((v.lower(), d.lower()))
    return have

def seen(text, title):
    m = re.search(r'### ' + re.escape(title) + r' \(PCI\)\n(.*?)(?=\n### |\Z)', text, re.S)
    return [(a, b, f'{mf.strip()} {nm.strip()}', int(n)) for a, b, mf, nm, n in
            re.findall(r'\| pci:(\w{4})-(\w{4}) *\|([^|]*)\|([^|]*)\| *(\d+)', m.group(1))]

text, have = Path(sys.argv[1]).read_text(), ours()
rows = seen(text, 'Net/ethernet') + seen(text, 'Net/other')
total = sum(r[3] for r in rows)
print(f'Wired network: {100 * sum(r[3] for r in rows if r[:2] in have) / total:.1f}% of {total} seen')
print('Most common ones we do not accept:')
for a, b, name, n in sorted((r for r in rows if r[:2] not in have), key=lambda r: -r[3])[:25]:
    print(f'  {100 * n / total:5.2f}%  {a}:{b}  {name}')

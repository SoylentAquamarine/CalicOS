#!/usr/bin/env python3
"""Checks the finished boards: KiCad's rule check, and schematic against board, wire by wire."""
import os, re, subprocess, sys
import pcbnew
from readers import READERS, nets
bad = 0
for r in READERS:
    base = os.path.join(sys.argv[1], r["id"], r["id"])
    b = pcbnew.LoadBoard(base + ".kicad_pcb"); pcbnew.WriteDRCReport(b, base + ".drc", pcbnew.EDA_UNITS_MILLIMETRES, False)
    t = open(base + ".drc").read(); kinds = {}
    for k in re.findall(r"^\[(\w+)\]", t, re.M): kinds[k] = kinds.get(k, 0) + 1
    subprocess.run(["kicad-cli", "sch", "export", "netlist", "-o", base + ".net", base + ".kicad_sch"], check=True, stdout=subprocess.DEVNULL)
    sch = {}
    for name, body in re.findall(r'\(net \(code "\d+"\) \(name "([^"]*)"\)(.*?)(?=\n    \(net |\Z)', open(base + ".net").read(), re.S):
        nodes = set(re.findall(r'\(node \(ref "([^"]+)"\) \(pin "([^"]+)"\)', body))
        if len(nodes) > 1: sch[name.lstrip("/")] = nodes
    pcb = {}
    for f in b.GetFootprints():
        for p in f.Pads():
            if p.GetNetname(): pcb.setdefault(p.GetNetname(), set()).add((f.GetReference(), p.GetNumber()))
    same = sch == pcb == {n: set(v) for n, v in nets(r).items()}
    un = b.GetConnectivity().GetUnconnectedCount(True)
    print(r["id"], "schematic = board:", same, " unrouted:", un, " rule check:", kinds)
    bad += (not same) + un + sum(v for k, v in kinds.items() if k not in ("silk_overlap", "silk_over_copper", "silk_edge_clearance", "lib_footprint_issues", "lib_footprint_mismatch", "courtyards_overlap"))
sys.exit(bool(bad))

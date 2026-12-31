#!/usr/bin/env python3
"""Draws the schematics and circuit boards of all four readers with KiCad 7.

  make_boards.py OUTDIR [--route freerouting.jar | --reuse]
"""
import os, re, subprocess, sys, uuid
import pcbnew
from readers import READERS, parts, nets
LIB = "/usr/share/kicad/footprints/"
W, H = 100, 76
HOLES = [(4, 4), (96, 4), (4, 72), (96, 72)]
OX, OY = 50, 50            # where the board sits on the sheet
WARN = "EXPERIMENTAL - UNTESTED"

# ================================================================ schematic
def u(*a): return str(uuid.uuid5(uuid.NAMESPACE_URL, "/".join(map(str, a))))
def q(s): return '"' + str(s).replace('"', '\\"') + '"'
G = 2.54

def symbol_def(name, p, r):
    """library symbol text, and pin tips {num: (x, y, side)}; y up"""
    k, pins = p["kind"], p["pins"]
    out, tips = [], {}
    st = "(stroke (width 0.2) (type default))"
    if k == "box":
        nums = list(pins)
        if name.startswith("J1"):
            left, right = r["front"], r["back"]
        else:
            h = (len(nums) + 1) // 2
            left, right = nums[:h], nums[h:][::-1] if name[0] == "U" else nums[h:]
        rows = max(len(left), len(right)); hw = 5 * G if name[0] == "U" else 4 * G
        top = (rows - 1) / 2 * G
        top = round(top / 1.27) * 1.27
        out.append(f"(rectangle (start {-hw:.3f} {top+G:.3f}) (end {hw:.3f} {top-(rows)*G:.3f}) {st} (fill (type background)))")
        for i, n in enumerate(left):
            tips[n] = (-hw - G, top - i * G, "L")
        for i, n in enumerate(right):
            tips[n] = (hw + G, top - i * G, "R")
    else:
        tips = {1: (-2 * G, 0, "L"), 2: (2 * G, 0, "R")}
        def pl(pts, fill="none"): return "(polyline (pts " + " ".join(f"(xy {x} {y})" for x, y in pts) + f") {st} (fill (type {fill})))"
        if k == "R": out.append(f"(rectangle (start -2.54 1.016) (end 2.54 -1.016) {st} (fill (type none)))")
        if k in ("C", "CP"):
            out += [pl([(-.6, 1.8), (-.6, -1.8)]), pl([(.6, 1.8), (.6, -1.8)]), pl([(-2.54, 0), (-.6, 0)]), pl([(.6, 0), (2.54, 0)])]
            if k == "CP": out += [pl([(-2, 1.4), (-1.2, 1.4)]), pl([(-1.6, 1.8), (-1.6, 1.0)])]
        if k == "F": out += [f"(rectangle (start -2.54 .9) (end 2.54 -.9) {st} (fill (type none)))", pl([(-2.54, 0), (2.54, 0)])]
        if k == "D": out += [pl([(1.27, 1.27), (1.27, -1.27), (-1.27, 0), (1.27, 1.27)], "outline"), pl([(-1.27, 1.27), (-1.27, -1.27)]),
                             pl([(-2.54, 0), (-1.27, 0)]), pl([(1.27, 0), (2.54, 0)])]
        if k == "SW": out += [pl([(-2.54, 0), (-1.5, 0)]), pl([(1.5, 0), (2.54, 0)]), pl([(-1.5, 1), (1.5, 1)]), pl([(0, 1), (0, 2)])]
    pt = []
    for n, (x, y, s) in tips.items():
        hide = "" if k == "box" else " hide"
        pt.append(f'(pin passive line (at {x:.3f} {y:.3f} {0 if s=="L" else 180}) (length {G}) (name {q(pins[n][0])} (effects (font (size 1.1 1.1)))) (number {q(n)} (effects (font (size 1 1)))))')
    pn = "(pin_names (offset 0.6))" if k == "box" and not name.startswith("J1") else "(pin_names hide)"
    if k != "box": pn = "(pin_numbers hide) (pin_names hide)"
    ref = name.split("_")[0]
    t = f'(symbol {q("readers:"+name)} {pn} (in_bom yes) (on_board yes) (property "Reference" {q(ref.rstrip("0123456789"))} (at 0 0 0) (effects (font (size 1.27 1.27)))) (property "Value" "" (at 0 0 0) (effects (font (size 1.27 1.27)))) (property "Footprint" "" (at 0 0 0) (effects (font (size 1.27 1.27)) hide)) (property "Datasheet" "" (at 0 0 0) (effects (font (size 1.27 1.27)) hide))'
    t += f' (symbol {q(name+"_0_1")} ' + " ".join(out) + ")" + f' (symbol {q(name+"_1_1")} ' + " ".join(pt) + "))"
    return t, tips

SHEET = {"U5": (76, 76), "U1": (170, 52), "U2": (170, 104), "U3": (170, 156), "U4": (76, 158),
         "J1": (290, 80), "RN1": (290, 156), "RN2": (290, 190), "RN3": (290, 224)}
SMALL = ["C1", "C2", "C3", "C4", "C5", "C6", "C7", "F1", "R1", "R2", "R3", "R4", "R5", "D1", "SW1", "R6", "R7", "R8", "R9", "R10", "R11"]

def schematic(r, path):
    P = parts(r); root = u(r["id"], "root")
    libs, body = [], []
    small = [s for s in SMALL if s in P]
    pos = dict(SHEET)
    for i, s in enumerate(small): pos[s] = (50 + (i % 6) * 38, 216 + (i // 6) * 15)
    pos = {k: (round(x / 1.27) * 1.27, round(y / 1.27) * 1.27) for k, (x, y) in pos.items()}
    for ref, p in P.items():
        name = ref + "_" + p["kind"]
        t, tips = symbol_def(name, p, r); libs.append(t)
        x, y = pos[ref]
        ys = [v[1] for v in tips.values()]
        ry, vy = (y - max(ys) - 4.6, y - min(ys) + 5.2) if p["kind"] == "box" else (y - 3.2, y + 3.4)
        pins = " ".join(f'(pin {q(n)} (uuid {u(r["id"], ref, n)}))' for n in tips)
        body.append(f'(symbol (lib_id {q("readers:"+name)}) (at {x:.3f} {y:.3f} 0) (unit 1) (in_bom yes) (on_board yes) (dnp no) (uuid {u(r["id"], ref)})'
            f' (property "Reference" {q(ref)} (at {x:.3f} {ry:.3f} 0) (effects (font (size 1.5 1.5) bold)))'
            f' (property "Value" {q(p["value"])} (at {x:.3f} {vy:.3f} 0) (effects (font (size 1.27 1.27))))'
            f' (property "Footprint" "" (at {x:.3f} {y:.3f} 0) (effects (font (size 1.27 1.27)) hide)) (property "Datasheet" "" (at {x:.3f} {y:.3f} 0) (effects (font (size 1.27 1.27)) hide)) {pins}'
            f' (instances (project {q(r["id"])} (path {q("/"+root)} (reference {q(ref)}) (unit 1)))))')
        for n, (tx, ty, s) in tips.items():
            X, Y = x + tx, y - ty; net = p["pins"][n][1]
            if not net:
                body.append(f"(no_connect (at {X:.3f} {Y:.3f}) (uuid {u(r['id'], ref, n, 'nc')}))"); continue
            d = -G if s == "L" else G
            body.append(f"(wire (pts (xy {X:.3f} {Y:.3f}) (xy {X+d:.3f} {Y:.3f})) (stroke (width 0) (type default)) (uuid {u(r['id'], ref, n, 'w')}))")
            body.append(f'(label {q(net)} (at {X+d:.3f} {Y:.3f} {180 if s=="L" else 0}) (effects (font (size 1.27 1.27)) (justify {"right" if s=="L" else "left"} bottom)) (uuid {u(r["id"], ref, n, "l")}))')
    def text(s, x, y, size=1.8): body.append(f'(text {q(s)} (at {x} {y} 0) (effects (font (size {size} {size})) (justify left bottom)) (uuid {u(r["id"], s)}))')
    text(WARN + ". Nobody has built this yet.", 20, 20, 3)
    text("Slot: left column is the LABEL side of the cartridge, right column is the back.\\nTop to bottom here = left to right with the label facing you.", 225, 26)
    text("Wires with the same name are joined.", 20, 27)
    t = (f'(kicad_sch (version 20230121) (generator calicos_readers) (uuid {root}) (paper "A3")'
         f' (title_block (title {q(r["title"])}) (date "2026-12-30") (rev "0.1") (company "CalicOS") (comment 1 {q(WARN)}))'
         f' (lib_symbols {" ".join(libs)}) {" ".join(body)} (sheet_instances (path "/" (page "1"))))')
    open(path, "w").write(t)

# ==================================================================== board
MM = pcbnew.FromMM
def V(x, y): return pcbnew.VECTOR2I(MM(x), MM(y))

def pad(fp, num, x, y, drill, size, square=False):
    p = pcbnew.PAD(fp); p.SetNumber(str(num)); p.SetAttribute(pcbnew.PAD_ATTRIB_PTH)
    p.SetShape(pcbnew.PAD_SHAPE_RECT if square else pcbnew.PAD_SHAPE_CIRCLE)
    p.SetSize(V(size, size) if not isinstance(size, tuple) else V(*size))
    if isinstance(size, tuple): p.SetShape(pcbnew.PAD_SHAPE_OVAL)
    p.SetDrillSize(V(drill, drill)); p.SetLayerSet(p.PTHMask()); p.SetPosition(V(x, y)); p.SetPos0(V(x, y)); fp.Add(p)

def line(fp, x1, y1, x2, y2, layer, w=0.15):
    s = pcbnew.FP_SHAPE(fp); s.SetShape(pcbnew.SHAPE_T_SEGMENT); s.SetStart0(V(x1, y1)); s.SetEnd0(V(x2, y2))
    s.SetLayer(layer); s.SetWidth(MM(w)); s.SetDrawCoord(); fp.Add(s)
def rect(fp, x1, y1, x2, y2, layer, w=0.15):
    for a in ((x1, y1, x2, y1), (x2, y1, x2, y2), (x2, y2, x1, y2), (x1, y2, x1, y1)): line(fp, *a, layer, w)

def own_footprint(board, ref, p, r):
    fp = pcbnew.FOOTPRINT(board); k = p["fp"]; fp.SetAttributes(pcbnew.FP_THROUGH_HOLE)
    if k == "PICO":      # USB end at the left once turned over; see main()
        fp.SetFPID(pcbnew.LIB_ID("readers", "RaspberryPi_Pico"))
        for n in range(1, 41):
            c = (n - 1 if n <= 20 else 40 - n) * 2.54 - 24.13
            pad(fp, n, c, 8.89 if n <= 20 else -8.89, 1.02, 1.7, n == 1)
        rect(fp, -25.5, -10.5, 25.5, 10.5, pcbnew.F_SilkS); rect(fp, -27, -10.75, 25.75, 10.75, pcbnew.F_CrtYd, .05)
        rect(fp, -26.8, -4, -21.2, 4, pcbnew.F_SilkS)
    elif k == "FUSE":
        fp.SetFPID(pcbnew.LIB_ID("readers", "Fuse_Polymer_P5.08mm"))
        pad(fp, 1, 0, 0, 1.0, 1.8); pad(fp, 2, 5.08, 0, 1.0, 1.8)
        rect(fp, -1.2, -1.6, 6.3, 1.6, pcbnew.F_SilkS); rect(fp, -1.5, -1.8, 6.6, 1.8, pcbnew.F_CrtYd, .05)
    elif k == "EDGE":
        fp.SetFPID(pcbnew.LIB_ID("readers", "CardEdge_2x%d_P%.2fmm" % (len(r["front"]), r["pitch"])))
        n = len(r["front"]); x0 = -(n - 1) / 2 * r["pitch"]
        size = (1.75, 2.2) if r["pitch"] < 3 else 2.3
        for i, (f, b) in enumerate(zip(r["front"], r["back"])):
            pad(fp, f, x0 + i * r["pitch"], 2.54, r["drill"], size); pad(fp, b, x0 + i * r["pitch"], -2.54, r["drill"], size)
        L, D, _ = r["body"]
        rect(fp, -L / 2, -D / 2, L / 2, D / 2, pcbnew.F_SilkS); rect(fp, -L / 2 - .3, -D / 2 - .3, L / 2 + .3, D / 2 + .3, pcbnew.F_CrtYd, .05)
    fp.SetReference(ref); fp.SetValue(p["value"]); return fp

def label(board, s, x, y, layer, size=1.0, w=None):
    t = pcbnew.PCB_TEXT(board); t.SetText(s); t.SetPosition(V(OX + x, OY + y)); t.SetLayer(layer)
    t.SetTextSize(V(size, size)); t.SetTextThickness(MM(w or size * .15))
    if layer == pcbnew.B_SilkS: t.SetMirrored(True)
    board.Add(t)

def make_board(r, path):
    b = pcbnew.BOARD(); P = parts(r)
    ds = b.GetDesignSettings(); ds.SetCopperLayerCount(2)
    ds.m_TrackMinWidth = MM(.2); ds.m_ViasMinSize = MM(.6); ds.m_CopperEdgeClearance = MM(.4)
    ns = ds.m_NetSettings; d = ns.m_DefaultNetClass
    d.SetClearance(MM(.2)); d.SetTrackWidth(MM(.25)); d.SetViaDiameter(MM(.8)); d.SetViaDrill(MM(.4))
    netobj = {}
    for n in nets(r):
        netobj[n] = pcbnew.NETINFO_ITEM(b, n); b.Add(netobj[n])
    for ref, p in P.items():
        if ":" in p["fp"]:
            lib, name = p["fp"].split(":"); fp = pcbnew.FootprintLoad(LIB + lib + ".pretty", name)
            fp.SetReference(ref); fp.SetValue(p["value"])
        else: fp = own_footprint(b, ref, p, r)
        b.Add(fp)
        x, y, rot = p["pos"]
        if p["side"] == "B": fp.Flip(fp.GetPosition(), False)
        if ref == "U5": rot = 0
        if p["fp"].startswith("Package_DIP"): rot = 90
        if rot: fp.SetOrientationDegrees(rot)
        # centre the pads on the wanted spot
        pts = [q_.GetPosition() for q_ in fp.Pads()]
        cx = (min(a.x for a in pts) + max(a.x for a in pts)) // 2; cy = (min(a.y for a in pts) + max(a.y for a in pts)) // 2
        fp.Move(V(OX + x, OY + y) - pcbnew.VECTOR2I(cx, cy))
        for pd in fp.Pads():
            key = pd.GetNumber(); key = key if key in p["pins"] else (int(key) if key.isdigit() else key)
            net = p["pins"][key][1]
            if net: pd.SetNet(netobj[net])
        fp.Value().SetVisible(False)
        fp.Reference().SetTextSize(V(.9, .9)); fp.Reference().SetTextThickness(MM(.15))
        if ref[0] in "RCF" and ref[:2] != "RN":  # keep small parts' names readable
            fp.Reference().SetPosition(V(OX + x, OY + y))
        if ref == "J1": fp.Reference().SetPosition(V(OX + 50, OY + 7.8)); fp.Reference().SetVisible(False)
        if ref == "U5": fp.Reference().SetPosition(V(OX + 30, OY + 57))
    for i, (x, y) in enumerate(HOLES):
        fp = pcbnew.FootprintLoad(LIB + "MountingHole.pretty", "MountingHole_3.2mm_M3"); fp.SetReference("H%d" % (i + 1)); fp.SetValue("M3")
        b.Add(fp); fp.SetPosition(V(OX + x, OY + y)); fp.Reference().SetVisible(False); fp.Value().SetVisible(False)
    for a in ((0, 0, W, 0), (W, 0, W, H), (W, H, 0, H), (0, H, 0, 0)):
        s = pcbnew.PCB_SHAPE(b); s.SetShape(pcbnew.SHAPE_T_SEGMENT); s.SetLayer(pcbnew.Edge_Cuts); s.SetWidth(MM(.1))
        s.SetStart(V(OX + a[0], OY + a[1])); s.SetEnd(V(OX + a[2], OY + a[3])); b.Add(s)
    F, B = pcbnew.F_SilkS, pcbnew.B_SilkS
    label(b, r["short"], 50, 44, F, 2.0); label(b, "CARTRIDGE LABEL FACES THIS WAY", 50, 20.3, F, 1.1)
    label(b, WARN, 50, 47.5, F, 1.3); label(b, "CalicOS cartridge reader 0.1", 26, 57, F, 1.2)
    label(b, "FRONT", 50, 74.3, F, 1.2); label(b, "Slot, light and button go on this side.", 26, 60, F, 1)
    label(b, "All other parts go on this side.", 74, 42.6, B, 1); label(b, WARN, 84, 70.8, B, 1)
    label(b, "USB", 9, 60.5, B, 1)
    pcbnew.SaveBoard(path, b); return b

def read_ses(b, path):
    """copper from the router's session file (KiCad's own reader needs its window open)"""
    t = re.findall(r'"[^"]*"|[()]|[^\s()]+', open(path).read()); st = [[]]
    for k in t:
        if k == "(": st.append([])
        elif k == ")": x = st.pop(); st[-1].append(x)
        else: st[-1].append(k.strip('"'))
    def find(n, name): return [c for c in n if isinstance(c, list) and c and c[0] == name]
    routes = find(st[0][0], "routes")[0]; res = find(routes, "resolution")[0]; k = 1000 / float(res[2])  # um -> nm
    P_ = lambda x, y: pcbnew.VECTOR2I(round(float(x) * k), round(-float(y) * k))
    for net in find(find(routes, "network_out")[0], "net"):
        n = b.FindNet(net[1])
        for w in find(net, "wire"):
            p = find(w, "path")[0]; pts = [P_(p[i], p[i + 1]) for i in range(3, len(p) - 1, 2) if not isinstance(p[i], list)]
            for a, c in zip(pts, pts[1:]):
                s = pcbnew.PCB_TRACK(b); s.SetStart(a); s.SetEnd(c); s.SetWidth(round(float(p[2]) * k)); s.SetLayer(b.GetLayerID(p[1])); s.SetNet(n); b.Add(s)
        for v in find(net, "via"):
            s = pcbnew.PCB_VIA(b); s.SetPosition(P_(v[2], v[3])); s.SetWidth(MM(.8)); s.SetDrill(MM(.4)); s.SetNet(n); b.Add(s)

def finish(path, ses):
    b = pcbnew.LoadBoard(path)
    if ses: read_ses(b, ses)
    for z in (pcbnew.F_Cu, pcbnew.B_Cu):
        zone = pcbnew.ZONE(b); zone.SetLayer(z); zone.SetNet(b.FindNet("GND")); zone.SetLocalClearance(MM(.3)); zone.SetMinThickness(MM(.2)); zone.SetThermalReliefGap(MM(.25)); zone.SetThermalReliefSpokeWidth(MM(.35))
        o = zone.Outline(); o.NewOutline()
        for x, y in ((.6, .6), (W - .6, .6), (W - .6, H - .6), (.6, H - .6)): o.Append(MM(OX + x), MM(OY + y))
        b.Add(zone)
    pcbnew.ZONE_FILLER(b).Fill(b.Zones()); b.BuildConnectivity(); pcbnew.SaveBoard(path, b)
    return b.GetConnectivity().GetUnconnectedCount(True)

def main():
    out = sys.argv[1]; jar = sys.argv[sys.argv.index("--route") + 1] if "--route" in sys.argv else None
    for r in READERS:
        d = os.path.join(out, r["id"]); os.makedirs(d, exist_ok=True); base = os.path.join(d, r["id"])
        schematic(r, base + ".kicad_sch"); b = make_board(r, base + ".kicad_pcb")
        if "--reuse" in sys.argv:      # keep the routing from last time
            print(r["id"], "unrouted:", finish(base + ".kicad_pcb", base + ".ses"))
        elif jar:
            b = pcbnew.LoadBoard(base + ".kicad_pcb"); pcbnew.ExportSpecctraDSN(b, base + ".dsn")
            t = open(base + ".dsn").read()
            # wide wires for power: a class of their own
            names = [n for n in ("USB5V", "CART5V", "3V3") if n in t]
            i = t.index("(class kicad_default"); j = i; dep = 0
            while True:
                dep += t[j] == "("; dep -= t[j] == ")"; j += 1
                if dep == 0: break
            c = t[i:j]; c2 = c
            for n in names: c2 = c2.replace(" " + n + " ", " ").replace(" " + n + "\n", "\n")
            pw = '\n    (class power ' + " ".join(names) + '\n      (circuit (use_via Via[0-1]_800:400_um))\n      (rule (width 600) (clearance 200.1)))'
            t = t[:i] + c2 + pw + t[j:]; open(base + ".dsn", "w").write(t)
            subprocess.run(["xvfb-run", "-a", "java", "-jar", jar, "-de", base + ".dsn", "-do", base + ".ses", "-mp", "60"], timeout=900, stdout=open(base + ".log", "w"), stderr=subprocess.STDOUT)
            print(r["id"], "unrouted:", finish(base + ".kicad_pcb", base + ".ses"))
main()

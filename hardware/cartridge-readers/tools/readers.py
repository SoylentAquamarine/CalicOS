"""The four cartridge readers, as data: every part, every pin, every wire.

make_boards.py turns this into schematics and circuit boards. Change a wire
here and both change together.
"""
import string

SKIP = "GIOQ"  # letters never used on edge connectors
LET = [c for c in string.ascii_uppercase if c not in SKIP]  # A..Z, 22 letters

# ---------------------------------------------------------------- the slots
# pins: contact name -> net.  front/back: contacts from left to right with the
# box in front of you and the cartridge's LABEL FACING YOU.

def _2600():
    names = dict(zip(range(1, 25),
        "A7 A6 A5 A4 A3 A2 A1 A0 D0 D1 D2 GND D3 D4 D5 D6 D7 A12 A10 A11 A9 A8 CART5V GND".split()))
    return dict(id="atari2600", title="Atari 2600 cartridge reader", short="ATARI 2600",
        pins={str(k): v for k, v in names.items()},
        front=[str(i) for i in range(13, 25)], back=[str(i) for i in range(12, 0, -1)],
        pitch=2.54, drill=1.07, body=(37.08, 8.89, 15.24), u2=["A8", "A9", "A10", "A11", "A12", None, None, None],
        u3=None, straps=(0, 0), sense=None, pullups=None,
        conn="EDAC 345-024-540-201, or 345-024-520-201 on two 1x12 socket strips")

def _c64():
    num = "GND CART5V CART5V IRQ RW DOTCLK IO1 GAME EXROM IO2 ROML BA DMA D7 D6 D5 D4 D3 D2 D1 D0 GND".split()
    let = "GND ROMH RESET NMI PHI2 A15 A14 A13 A12 A11 A10 A9 A8 A7 A6 A5 A4 A3 A2 A1 A0 GND".split()
    p = {str(i + 1): n for i, n in enumerate(num)}
    p.update(zip(LET, let))
    return dict(id="c64", title="Commodore 64 and 128 cartridge reader", short="COMMODORE 64 / 128", pins=p,
        front=[str(i) for i in range(1, 23)], back=LET[:],
        pitch=2.54, drill=1.07, body=(62.48, 8.89, 15.24), u2=["A%d" % i for i in range(8, 16)],
        u3=["ROML", "ROMH", "IO1", "IO2", "RW", "PHI2", "RESET", "BA"], straps=(1, 0),
        sense=("EXROM", "GAME"), sense_pull=True, pullups=["IRQ", "NMI", "DMA", "DOTCLK"],
        conn="EDAC 345-044-540-201, or 345-044-520-201 on two 1x22 socket strips")

def _vic():
    num = "GND D0 D1 D2 D3 D4 D5 D6 D7 BLK1 BLK2 BLK3 BLK5 RAM1 RAM2 RAM3 VRW RW IRQ NC20 CART5V GND".split()
    let = "GND A0 A1 A2 A3 A4 A5 A6 A7 A8 A9 A10 A11 A12 A13 IO2 IO3 PHI2 NMI RESET NCY GND".split()
    p = {str(i + 1): n for i, n in enumerate(num)}
    p.update(zip(LET, let))
    return dict(id="vic20", title="Commodore VIC-20 cartridge reader", short="COMMODORE VIC-20", pins=p,
        front=[str(i) for i in range(22, 0, -1)], back=LET[::-1],
        pitch=3.9624, drill=1.27, body=(95.05, 8.71, 12.01), u2=["A8", "A9", "A10", "A11", "A12", "A13", "RESET", "RAM1"],
        u3=["BLK1", "BLK2", "BLK3", "BLK5", "IO2", "IO3", "RW", "PHI2"], straps=(0, 1),
        sense=None, pullups=["RESET", "RAM1", "RAM2", "RAM3", "VRW", "IRQ", "NMI"],
        conn="EDAC 307-044-520-201, held 3 mm off the board by the printed spacer")

def _a8():
    num = "S4 A3 A2 A1 A0 D4 D5 D2 D1 D0 D6 S5 CART5V RD5 CCTL".split()
    let = "RD4 GND A4 A5 A6 A7 A8 A9 A12 D3 D7 A11 A10 RW PHI2".split()
    p = {str(i + 1): n for i, n in enumerate(num)}
    p.update(zip(LET, let))
    return dict(id="atari8bit", title="Atari 400, 800, XL and XE cartridge reader", short="ATARI 400/800/XL/XE", pins=p,
        front=LET[:15][::-1], back=[str(i) for i in range(15, 0, -1)],
        pitch=2.54, drill=1.07, body=(44.70, 8.89, 15.24), u2=["A8", "A9", "A10", "A11", "A12", None, None, None],
        u3=["S4", "S5", "CCTL", "RW", "PHI2", None, None, None], straps=(1, 1),
        sense=("RD4", "RD5"), sense_pull=False, pullups=None,
        conn="EDAC 345-030-540-201, or 345-030-520-201 on two 1x15 socket strips")

READERS = [_2600(), _c64(), _vic(), _a8()]

# ------------------------------------------------------- the common circuit
PICO = {1: "GP0", 2: "GP1", 3: "GND", 4: "GP2", 5: "GP3", 6: "GP4", 7: "GP5", 8: "GND", 9: "GP6", 10: "GP7",
        11: "GP8", 12: "GP9", 13: "GND", 14: "GP10", 15: "GP11", 16: "GP12", 17: "GP13", 18: "GND", 19: "GP14",
        20: "GP15", 21: "GP16", 22: "GP17", 23: "GND", 24: "GP18", 25: "GP19", 26: "GP20", 27: "GP21", 28: "GND",
        29: "GP22", 30: "RUN", 31: "GP26", 32: "GP27", 33: "AGND", 34: "GP28", 35: "ADC_VREF", 36: "3V3",
        37: "3V3_EN", 38: "GND", 39: "VSYS", 40: "VBUS"}
GPIO = {**{"GP%d" % (2 + i): "PD%d" % i for i in range(8)},
        "GP10": "SER", "GP11": "SCK", "GP12": "LATCH", "GP13": "ADDR_OFF", "GP14": "DATA_OFF", "GP15": "DATA_IN",
        "GP16": "BUTTON", "GP17": "LED", "GP26": "CART_OK"}
HC595 = {1: "QB", 2: "QC", 3: "QD", 4: "QE", 5: "QF", 6: "QG", 7: "QH", 8: "GND", 9: "QH'", 10: "CLR", 11: "SCK",
         12: "LATCH", 13: "OE", 14: "SER", 15: "QA", 16: "VCC"}
HC245 = {1: "DIR", **{2 + i: "A%d" % (i + 1) for i in range(8)}, 10: "GND", **{11 + i: "B%d" % (8 - i) for i in range(8)},
         19: "OE", 20: "VCC"}

def parts(r):
    """ref -> dict(value, kind, fp, pins{num:(name,net)}, pos(x,y,rot), side)"""
    P = {}
    def add(ref, value, kind, fp, pins, x, y, rot=0, side="B"):
        P[ref] = dict(value=value, kind=kind, fp=fp, pins=pins, pos=(x, y, rot), side=side)
    def two(ref, value, kind, fp, a, b, x, y, rot=0, side="B"):
        add(ref, value, kind, fp, {1: ("1", a), 2: ("2", b)}, x, y, rot, side)

    pico = {}
    for n, name in PICO.items():
        net = {"GND": "GND", "AGND": "GND", "3V3": "3V3", "VBUS": "USB5V"}.get(name, GPIO.get(name))
        if name == "GP18" and r["straps"][0]: net = "GND"
        if name == "GP19" and r["straps"][1]: net = "GND"
        if r["sense"] and name == "GP20": net = "SENSE0"
        if r["sense"] and name == "GP21": net = "SENSE1"
        pico[n] = (name, net)
    add("U5", "Raspberry Pi Pico", "box", "PICO", pico, 25.5, 57, 0)

    def shift(ref, outs, ser, nxt, x):
        q = dict(zip(["Q" + c for c in "ABCDEFGH"], outs))
        net = {"GND": "GND", "VCC": "USB5V", "CLR": "USB5V", "SCK": "SCK", "LATCH": "LATCH", "OE": "ADDR_OFF",
               "SER": ser, "QH'": nxt, **q}
        add(ref, "SN74HCT595N", "box", "Package_DIP:DIP-16_W7.62mm", {n: (m, net[m]) for n, m in HC595.items()}, x, 36)
    shift("U1", ["A%d" % i for i in range(8)], "SER", "SER2", 12.4)
    shift("U2", r["u2"], "SER2", "SER3" if r["u3"] else None, 36)
    if r["u3"]: shift("U3", r["u3"], "SER3", None, 59.6)
    n245 = {"DIR": "DATA_IN", "GND": "GND", "VCC": "3V3", "OE": "DATA_OFF",
            **{"A%d" % (i + 1): "D%d" % i for i in range(8)}, **{"B%d" % (i + 1): "PD%d" % i for i in range(8)}}
    add("U4", "SN74LVC245AN", "box", "Package_DIP:DIP-20_W7.62mm", {n: (m, n245[m]) for n, m in HC245.items()}, 84, 36)

    def sip(ref, nets, x, y):
        nets = list(nets) + [None] * (8 - len(nets))
        add(ref, "8 x 10k, common pin 1", "box", "Resistor_THT:R_Array_SIP9",
            {1: ("COM", "CART5V"), **{i + 2: ("R%d" % (i + 1), n) for i, n in enumerate(nets)}}, x, y)
    sip("RN1", ["D%d" % i for i in range(8)], 84, 24.5)
    if r["u3"]: sip("RN2", r["u3"], 58, 24.5)
    if r["pullups"]: sip("RN3", r["pullups"], 32, 24.5)

    C = "Capacitor_THT:C_Disc_D5.0mm_W2.5mm_P5.00mm"
    R = "Resistor_THT:R_Axial_DIN0207_L6.3mm_D2.5mm_P7.62mm_Horizontal"
    E = "Capacitor_THT:CP_Radial_D5.0mm_P2.00mm"
    two("C1", "100nF", "C", C, "USB5V", "GND", 12.4, 29)
    two("C2", "100nF", "C", C, "USB5V", "GND", 36, 29)
    if r["u3"]: two("C3", "100nF", "C", C, "USB5V", "GND", 59.6, 29)
    two("C4", "100nF", "C", C, "3V3", "GND", 84, 29)
    two("C5", "100nF", "C", C, "CART5V", "GND", 10, 24)
    two("C6", "10uF 16V", "CP", E, "USB5V", "GND", 60, 67)
    two("C7", "10uF 16V", "CP", E, "CART5V", "GND", 68, 67)
    two("F1", "500mA resettable fuse", "F", "FUSE", "USB5V", "CART5V", 64, 73)
    two("R1", "10k", "R", R, "CART5V", "CART_OK", 60, 46)
    two("R2", "10k", "R", R, "CART_OK", "GND", 60, 49.5)
    two("R3", "10k", "R", R, "3V3", "ADDR_OFF", 60, 53)
    two("R4", "10k", "R", R, "3V3", "DATA_OFF", 60, 56.5)
    two("R5", "1k", "R", R, "LED", "LED_A", 60, 60)
    if r["sense"]:
        a, b = r["sense"]
        two("R6", "10k", "R", R, a, "SENSE0", 72, 46)
        two("R7", "20k", "R", R, "SENSE0", "GND", 72, 49.5)
        two("R8", "10k", "R", R, b, "SENSE1", 72, 53)
        two("R9", "20k", "R", R, "SENSE1", "GND", 72, 56.5)
        if r["sense_pull"]:
            two("R10", "3.3k", "R", R, "CART5V", a, 84, 46)
            two("R11", "3.3k", "R", R, "CART5V", b, 84, 49.5)
    two("D1", "LED 3mm", "D", "LED_THT:LED_D3.0mm", "GND", "LED_A", 76, 64, 0, "F")
    add("SW1", "6x6 button, 9.5mm tall", "SW", "Button_Switch_THT:SW_PUSH_6mm_H9.5mm",
        {1: ("1", "BUTTON"), 2: ("2", "GND")}, 88, 64, 0, "F")
    add("J1", r["short"] + " slot", "box", "EDGE",
        {k: (k, None if v.startswith("NC") else v) for k, v in r["pins"].items()}, 50, 14, 0, "F")
    return P

def nets(r):
    N = {}
    for ref, p in parts(r).items():
        for num, (name, net) in p["pins"].items():
            if net: N.setdefault(net, []).append((ref, str(num)))
    return N

if __name__ == "__main__":
    for r in READERS:
        N = nets(r)
        lone = {n: v for n, v in N.items() if len({a for a in v}) < 2}
        print(r["id"], "parts", len(parts(r)), "wires", len(N), "single-ended:", sorted(lone))
        assert set(r["front"]) | set(r["back"]) == set(r["pins"]) and len(r["front"]) == len(r["back"])
        # which contacts meet if the cartridge goes in backwards?
        sock = {("f", i): r["pins"][c] for i, c in enumerate(r["front"])}
        sock.update({("b", i): r["pins"][c] for i, c in enumerate(r["back"])})
        n = len(r["front"])
        print("   backwards:", [(v, sock["b" if s == "f" else "f", n - 1 - i]) for (s, i), v in sock.items() if v in ("CART5V", "GND")])

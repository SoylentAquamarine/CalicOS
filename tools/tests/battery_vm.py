#!/usr/bin/env python3
"""The battery icon in QEMU: python3 -B tools/tests/battery_vm.py build/calicos-REV.raw

Drivers/Battery.HC twice: as it is, asking QEMU's copy of Apple's controller, which has a few keys but
no battery; and with made-up answers in place of SmcAsk. About 20 seconds. Pictures in build/batvm.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"  # by now the drivers and settings are loaded
ASK = "Bool SmcAsk(U8 *key,U8 *buf,I64 len)\n"
# What a battery says: BNum, B0FC, B0RM, B0AC, BRSC (-1: no such key), BATP. Then percent, minutes, mains.
CASES = [
    ((1, 5000, 4000, 0x10000 - 2000, 80, 1), (80, 120, 0)),
    ((1, 5000, 0xA00F, 0x10000 - 2000, 80, 1), (80, 120, 0)),  # 4000 with the low byte first
    ((1, 5000, 0xA00F, 0x10000 - 2000, -1, 1), (80, 120, 0)),
    ((1, 5000, 4000, 1500, 80 << 8, 0), (80, -1, 1)),
    ((1, 5000, 5100, 0, 100, 0), (100, -1, 1)),
    ((1, 5000, 0, 0x10000 - 900, 0, 1), (0, 0, 0)),
    ((1, 2570, 2571, 10, -1, 1), (100, -1, 0)),
    ((0, 5000, 4000, 0, 80, 0), None),  # no battery in it
    ((1, 0, 4000, 0, 80, 0), None),
    ((1, 100, 0x7F7F, 0, 50, 0), None),
    ((1, -1, 4000, 0, 80, 0), None),
]
FAKE = '''I64 fake[6];
Bool SmcAsk(U8 *key,U8 *buf,I64 len)
{
  I64 v=-1;
  if (!MemCmp(key,"BNum",4)) v=fake[0];
  if (!MemCmp(key,"B0FC",4)) v=fake[1];
  if (!MemCmp(key,"B0RM",4)) v=fake[2];
  if (!MemCmp(key,"B0AC",4)) v=fake[3];
  if (!MemCmp(key,"BRSC",4)) v=fake[4];
  if (!MemCmp(key,"BATP",4)) v=fake[5];
  if (v<0) return FALSE;
  if (len==1) buf[0]=v;
  else {
    buf[0]=v>>8;
    buf[1]=v;
  }
  return TRUE;
}

Bool SmcAskReal(U8 *key,U8 *buf,I64 len)
'''


def program():
    """The test in Calico C."""
    # Arguments are worked out from the last to the first: ask on a line of its own.
    out = ['#include "::/Home/Bat1";', "Bool bk;U8 bt[4096],bb[8];*bt=0;MemSet(bb,0,8);",
           'bk=SmcAsk("REV ",bb,6);CatPrint(bt,"rev %d %02X %02X\\n",bk,bb[0],bb[1]);',
           'CatPrint(bt,"none %d\\n",SmcAsk("XXXX",bb,2));',
           'MemSet(bb,0,8);bk=SmcAsk("REV ",bb,6);CatPrint(bt,"rev %d %02X %02X\\n",bk,bb[0],bb[1]);',
           'CatPrint(bt,"src %d\\n",bat_src);', '#include "::/Home/Bat2";']
    for values, _ in CASES:
        out += [f"fake[{i}]={v};" for i, v in enumerate(values)]
        out.append('bk=BatSmcRead;CatPrint(bt,"case %d %d %d %d\\n",bk,bat_pct,bat_min,bat_mains);')
    out += [f"fake[{i}]={v};" for i, v in enumerate(CASES[0][0])]
    out.append("bat_src=BAT_SMC;BatSmcRead;BatIcon;")  # for the picture
    out.append('FileWrite("::/Home/BatT.TXT",bt,StrLen(bt));')
    return "\n".join(out) + "\n"


def main():
    image, folder = Path(sys.argv[1]).resolve(), ROOT / "build/batvm"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    source = (ROOT / "src/System/Drivers/Battery.HC").read_text()
    assert source.count(ASK) == 1
    # QEMU's keyboard isn't Apple's, so BatInit asks nobody: this file is only its functions here.
    source = source.replace("UsbMaker(0x05AC)", "FALSE")
    for name, text in (("Bat1.HC", source), ("Bat2.HC", source.replace(ASK, FAKE)), ("BatT.HC", program())):
        sv.run("mcopy", "-o", "-i", c, "-", f"::/Home/{name}", data=text.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'Adam("#include \\"::/Home/BatT\\";");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio", "-device", "isa-applesmc,osk=" + "x" * 64,
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(line, wait):
        vm.stdin.write((line + "\n").encode())
        vm.stdin.flush()
        time.sleep(wait)

    text = ""
    try:
        end = time.time() + 40
        while time.time() < end and "case" not in text and vm.poll() is None:
            for _ in range(8):
                say("info status", 0.25)  # see slot_vm.start
            text = sv.run("mtype", "-i", c, "::/Home/BatT.TXT", ok=False).decode(errors="replace")
        for _ in range(24):
            say("info status", 0.25)
        say(f"screendump {folder}/end.ppm", 1)
    finally:
        vm.kill()
        vm.wait()
    lines, bad = text.split("\n"), 0
    want = ["rev 1 01 13", "none 0", "rev 1 01 13", "src 0"]
    want += [None if w is None else "case 1 %d %d %d" % w for _, w in CASES]
    for i, w in enumerate(want):
        got = lines[i] if i < len(lines) else ""
        ok = got.startswith("case 0") if w is None else got == w
        bad += not ok
        print("ok  " if ok else "FAIL", got, "" if ok else f"instead of {w or 'case 0'}")
    print(f"{bad} of {len(want)} failed" if bad else f"all {len(want)} passed", f"- picture: {folder}/end.ppm")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

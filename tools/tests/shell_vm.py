#!/usr/bin/env python3
"""The command line in ring 3: python3 -B tools/tests/shell_vm.py IMAGE
Runs LINES one after another in one ring 3 program, in QEMU: each must know what the ones before it made.
"""
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
# a line, and what must be in the text afterwards ("" for nothing to look for)
LINES = [
    ('"first %d\\n",2+3;', "first 5"),
    ("I64 a=7;", ""),
    ('"second %d\\n",a*6;', "second 42"),
    ("a+=3;", ""),
    ('"third %d\\n",a;', "third 10"),
    ("I64 Twice(I64 n) {return 2*n;}", ""),
    ('"fourth %d\\n",Twice(a+1);', "fourth 22"),
    ("I64 Four(I64 n) {return Twice(Twice(n));}", ""),
    ('"fifth %d\\n",Four(5);', "fifth 20"),
    ("class CPt {I64 x,y; F64 w;};", ""),
    ("CPt pt[3]; pt[2].y=77; pt[1].w=2.5;", ""),
    ('"sixth %d %5.2f %d\\n",pt[2].y,pt[1].w,sizeof(CPt);', "sixth 77  2.50 24"),
    ('#define NUM 99', ""),
    ('"seventh %d\\n",NUM;', "seventh 99"),
    ("I64 (*fp)(I64 n); fp=&Twice;", ""),
    ('"eighth %d\\n",(*fp)(8);', "eighth 16"),
    ("U8 *st=StrNew(\"kept\"); I64 arr[4]={1,2,3,4};", ""),
    ('"ninth %s %d\\n",st,arr[3];', "ninth kept 4"),
    ("I64 Twice(I64 n) {return 200*n;}", ""),
    ('"tenth %d %d\\n",Twice(1),Four(1);', "tenth 200 4"),
    ("this is not a program;", ""),
    ('"eleventh %d\\n",a;', "eleventh 10"),
    ("throw('Mine');", "Stopped: 'Mine'"),
    ('try throw(\'In\'); catch {Fs->catch_except=TRUE; "twelfth\\n";}', "twelfth"),
    ('"thirteenth %5.3f %d\\n",Sqrt(2.0)`2.0,ToI64(Sin(0.0));', "thirteenth 2.000 0"),
    ('#exe {FileWrite("::/Home/RAN.TXT","ran",3);}', ""),
    ('#include "::/Home/G";', ""),
    ('for (a=0;a<3;a++) "%d,",a; "\\n";', "0,1,2,"),
    ('I64 big[10000]; big[9999]=5; "fourteenth %d\\n",big[9999]+big[0];', "fourteenth 5"),
    ('"last %d\\n",a;', "last 3"),
]
GUEST = r'''
U0 ShGo()
{
  U8 *t=FileRead("::/Home/LINES.TXT"),*b;
  I64 z,r,t0=cnts.jiffies,k;
  Bool old;
  DocClear;
  r=R3Shell(t);
  k=cnts.jiffies-t0;
  b=DocSave(DocPut,&z);
  FileWrite("::/Home/OUT.TXT",b,z);
  t0=cnts.jiffies;
  R3Shell("I64 q;");
  t=MStrPrint("result %d, %d lines in %d ms, one in %d ms\n",r,NN,k*1000/JIFFY_FREQ,(cnts.jiffies-t0)*1000/JIFFY_FREQ);
  FileWrite("::/Home/END.TXT",t,StrLen(t));
}
ShGo;
;
'''


def main():
    image = Path(sys.argv[1]).resolve()
    folder = ROOT / "build/shell"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/Home/{f}.TXT", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    put("Home/LINES.TXT", "\n".join(line for line, _ in LINES).encode())
    put("Home/G.HC", GUEST.replace("NN", str(len(LINES))).replace("  Bool old;\n", "").encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/v.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say_vm(text):
        vm.stdin.write(text.encode() + b"\n")
        vm.stdin.flush()
    try:
        end = time.time() + 90
        while time.time() < end and not get("END"):
            for _ in range(2):  # QEMU on this PC misses finished disk reads unless it is spoken to
                say_vm("info status")
                time.sleep(.25)
        say_vm(f"screendump {folder}/end.ppm")
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    out, failed = get("OUT"), 0
    (folder / "out.txt").write_text(out)
    plain = re.sub(r"\$[A-Z][^$]*\$", "", out)

    def say(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what)
    say(bool(get("END")), "finished: " + get("END").strip())
    for line, want in LINES:
        if want:
            say(want in plain, f"{line}  ->  {want}")
    say(not get("RAN"), "#exe doesn't run")
    say("only include sources in its own folder" in plain, "no source from elsewhere")
    print(f"{failed} failed" if failed else "all passed")
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

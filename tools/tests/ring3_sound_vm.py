#!/usr/bin/env python3
"""Sound that a program in ring 3 makes while it plays: python3 -B tools/tests/ring3_sound_vm.py IMAGE [--src]
The programs are in tools/tests/ring3_sound. QEMU writes what its sound card plays to build/ring3-sound/out.wav,
and the test looks for the tone in it. --src: src/System/Ring3, Sound.HC and Once.HC from this checkout.
"""
import shutil
import struct
import subprocess
import sys
import time
from array import array
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
GUEST = r'''
U0 Put(U8 *name,U8 *st)
{
  U8 *to=MStrPrint("::/Home/OUT/%s.TXT",name);
  FileWrite(to,st,StrLen(st));
  Free(to);
}
I64 Busy()
{//How many places in the mixer are taken
  I64 i,n=0;
  for (i=0;i<SND_VOICES;i++) if (sound_voices[i].type) n++;
  return n;
}
I64 Owned()
{
  I64 i,n=0;
  for (i=0;i<R3_SOUNDS;i++) if (r3_sounds[i].task) n++;
  return n;
}
U0 Off(I64)
{//Stops all sounds while a program has a stream
  while (!FileFind("~/Ring3/Files/Edge/off.TXT")) Sleep(50);
  SoundOff;
  FileWrite("~/Ring3/Files/Edge/offok.TXT","x",1);
}
U0 Edge()
{
  Spawn(&Off,NULL,"Off");
  R3App("::/Programs/Edge/Run.HC");
  SoundStop;		//Now there is no card
  FileWrite("~/Ring3/Files/Edge/nocard.TXT","x",1);
  R3App("::/Programs/Edge/Run.HC");
  SoundStart;
}
U0 Holds()
{//Programs that are ended while they play
  CTask *t[6];
  I64 i,j,full,dead,left,used0=0,used1,bad=0;
  U8 *st;
  for (i=0;i<6;i++) {	//More than there are places for
    t[i]=User("R3App(\"::/Programs/Hold/Run.HC\");\n");
    Sleep(1500);
  }
  full=Busy;
  for (i=0;i<6;i++) Kill(t[i]);
  Sleep(500);
  dead=Busy;		//Silent at once, without another program
  for (j=0;j<12;j++) {
    t[0]=User("R3App(\"::/Programs/Hold/Run.HC\");\n");
    Sleep(1000+j*41);
    if (!TaskValidate(t[0])) bad++;
    Kill(t[0]);
    Sleep(700);
    if (j==1) used0=sys_code_bp->used_u8s;
  }
  used1=sys_code_bp->used_u8s;
  R3SoundEnd(NULL);
  left=Owned;
  st=MStrPrint("%d %d %d %d %d",full,dead,left,(used1-used0)/1024,bad);
  Put("holds",st);
  Free(st);
}
Sleep(8000);
WinToTop(Fs);
DirMk("::/Home/OUT");
I64 busy0=Busy;
R3App("::/Programs/Play/Run.HC");
I64 z;
U8 *doc=DocSave(DocPut,&z);
FileWrite("::/Home/OUT/screen.TXT",doc,z);
doc=MStrPrint("%d %d %d",busy0,Busy,Owned);
Put("after",doc);
Edge;
Holds;
Put("END","x");
;
'''


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/ring3-sound"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/{f}", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    if "--src" in sys.argv:
        for f in sorted((ROOT / "src/System/Ring3").glob("*.HC")):
            sv.run("mcopy", "-o", "-i", c, f, f"::/System/Ring3/{f.name}")
        sv.run("mdel", "-i", c, "::/System/Kernel/KernelA.HH.Z", ok=False)
        sv.run("mcopy", "-o", "-i", c, ROOT / "src/System/Kernel/KernelA.HH", "::/System/Kernel/KernelA.HH")
        sv.run("mdel", "-i", c, "::/System/Drivers/Sound.HC.Z", ok=False)
        sv.run("mcopy", "-o", "-i", c, ROOT / "src/System/Drivers/Sound.HC", "::/System/Drivers/Sound.HC")
        sv.run("mcopy", "-o", "-i", c, ROOT / "src/System/StartUp/Once.HC", "::/System/StartUp/Once.HC")
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    for name in ("Play", "Hold", "Edge"):
        sv.run("mmd", "-i", c, f"::/Programs/{name}")
        put(f"Programs/{name}/Run.HC", (ROOT / f"tools/tests/ring3_sound/{name}.HC").read_bytes())
    put("Home/G.HC", GUEST.encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
         "-audiodev", f"wav,id=a,path={folder}/out.wav", "-device", "AC97,audiodev=a",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/v.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(text):
        vm.stdin.write(text.encode() + b"\n")
        vm.stdin.flush()

    def wait(seconds, done=lambda: False):
        end = time.time() + seconds
        while time.time() < end and not done():
            for _ in range(2):  # QEMU on this PC misses finished disk reads unless it is spoken to
                say("info status")
                time.sleep(.25)
        return done()
    began = time.time()
    try:
        wait(150, lambda: get("Home/OUT/END.TXT"))
        say(f"screendump {folder}/end.ppm")
        wait(1)
    finally:
        say("quit")  # So that it finishes the sound file
        try:
            vm.wait(10)
        except subprocess.TimeoutExpired:
            vm.kill()
            vm.wait()
    failed = 0

    def check(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)
    kept = lambda f, p="Play": get(f"Home/Ring3/Files/{p}/{f}.TXT")  # noqa: E731
    check(bool(get("Home/OUT/END.TXT")), f"finished, {time.time()-began:.0f} s")
    check(kept("open") == "1" and kept("card") == "1", "a stream, and a sound card")
    check(kept("walls") == "0", "wrong sizes and addresses, nothing without a stream: " + kept("walls"))
    check(kept("played") == str(-(-88200//2048)*2048) and kept("here") == "1", "all of it was played: " + kept("played"))
    print("     gaps:", kept("gaps"))
    check(kept("closed") == "-13", "nothing after closing")
    check(kept("many") == "50", "one after another, 50 times: " + kept("many"))
    check(get("Home/OUT/after.TXT") == "0 0 0", "the program left one open, and it is gone: " + get("Home/OUT/after.TXT"))
    check(kept("last", "Edge") == "0", "empty before the program could say it was the last: no gap: " + kept("last", "Edge"))
    check(kept("again", "Edge") == "1", "but one in the next song is a gap: " + kept("again", "Edge"))
    check(kept("put", "Edge") == "0" and kept("there", "Edge") == "0", "nothing fits after all sounds were stopped: " + kept("put", "Edge"))
    check(kept("none", "Edge") == "0", "no stream without a sound card: " + kept("none", "Edge"))
    check(sorted(kept("got", "Hold").split()[:6]) == ["0", "0", "1", "1", "1", "1"], "four programs at a time, not six")
    check("0" not in kept("got", "Hold").split()[6:], "and room again after they were ended")
    holds = get("Home/OUT/holds.TXT").split()
    check(len(holds) == 5 and holds[:3] == ["4", "0", "0"] and int(holds[3]) < 1024 and holds[4] == "0",
          f"ended while they play: places taken, after the end, left over, KB lost in 10, not running: {holds}")
    (folder / "screen.txt").write_text(get("Home/OUT/screen.TXT"))
    sound = (folder / "out.wav").read_bytes()  # The sizes in its head are only right if QEMU ended well: not used
    ch, rate = struct.unpack_from("<HI", sound, 22)
    left = array("h", sound[44:len(sound)//4*4])[::ch]
    # The tone: every stretch of 0.1 s with 44 waves of 441 Hz in it
    step, good = rate//10, 0
    for i in range(0, len(left)-step, step):
        part = left[i:i+step]
        ups = sum(a < 0 <= b for a, b in zip(part, part[1:]))
        good += 43 <= ups <= 45 and max(part) > 3000
    check(17 <= good <= 23, f"the tone is in what the card played: {good/10} s of 2")
    raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

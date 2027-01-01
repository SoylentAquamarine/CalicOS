#!/usr/bin/env python3
"""Sound handed over in pieces (SoundStreamNew in Drivers/Sound.HC): python3 -B tools/tests/stream_vm.py IMAGE [card...]

QEMU records what the sound card plays; every sample must be there, in order, once. About 20 seconds a card.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
FRAMES = 200000
CARDS = {"ac97": ["-device", "AC97,audiodev=a"], "es1370": ["-device", "ES1370,audiodev=a"],
         "hda": ["-device", "intel-hda", "-device", "hda-duplex,audiodev=a"],
         "virtio": ["-device", "virtio-sound-pci,audiodev=a"]}
PROGRAM = r'''
U8 st[4096];
I64 sn,si,sk,sp,sfree,sbig;
I16 *sb=MAlloc(8192*4),*sr=MAlloc(4096*4);
CSoundStream *t;
*st=0;
Sleep(1500);
sfree=Fs->data_heap->used_u8s;
t=SoundStreamNew(8192);
t->pause=TRUE;
sn=0;
while (sn<%d) {
  sk=MinI64(%d-sn,RandU16%%5000+1);
  for (si=0;si<sk;si++) {
    sb[si*2]=((sn+si)*7919+12345)&0xFFFF;
    sb[si*2+1]=((sn+si)*104729+54321)&0xFFFF;
  }
  sp=0;
  while (sp<sk) {
    si=SoundPut(t,sb+sp*2,sk-sp);
    sp+=si;
    if (!si) {
      t->pause=FALSE;
      Sleep(5);
    }
  }
  sn+=sk;
}
t->ending=TRUE;
while (t->out<t->in) Sleep(5);
Sleep(50);
CatPrint(st,"played %%d gaps %%d\n",t->out,t->gaps);
t->ending=FALSE;
MemSet(sb,0,8192*4);
SoundPut(t,sb,3000);
Sleep(300);
SoundPut(t,sb,3000);
Sleep(300);
CatPrint(st,"gaps %%d\n",t->gaps);
t->pause=TRUE;
SoundPut(t,sb,5000);
si=SoundRoom(t);
Sleep(100);
CatPrint(st,"paused %%d %%d\n",si,SoundRoom(t));
SoundFlush(t);
t->pause=FALSE;
Sleep(100);
CatPrint(st,"flushed %%d\n",SoundRoom(t));
CatPrint(st,"gaps %%d\n",t->gaps);
CatPrint(st,"recent %%d %%d\n",SoundRecent(sr,4096),SoundRecent(sr,5000));
SoundOff;
SoundStreamDel(t);
CatPrint(st,"refused %%d %%d\n",SoundStreamNew(5000),SoundStreamNew(512));
for (si=0;si<20;si++) {
  t=SoundStreamNew(8192);
  SoundStreamDel(t);
}
CatPrint(st,"voices %%d\n",SoundVoiceFree);
FileWrite("::/Home/StrT.TXT",st,StrLen(st));
''' % (FRAMES, FRAMES)
# One gap, not two: only running dry between samples counts. What was put in last ended, and the rest was flushed
WANT = [f"played {FRAMES} gaps 0", "gaps 1", "paused 3192 3192", "flushed 8192", "gaps 1", "recent 4096 0",
        "refused 0 0", "voices 0"]


def run(image, card):
    folder = ROOT / "build/streamvm" / card
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/StrT.HC", data=PROGRAM.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'Adam("#include \\"::/Home/StrT\\";");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-audiodev", f"wav,id=a,path={folder}/out.wav,out.frequency=44100,out.format=s16", *CARDS[card],
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)

    def say(line):
        vm.stdin.write((line + "\n").encode())
        vm.stdin.flush()

    text = ""
    try:
        end = time.time() + 60
        while time.time() < end and "voices" not in text and vm.poll() is None:
            for _ in range(8):
                say("info status")  # see slot_vm.start
                time.sleep(0.25)
            text = sv.run("mtype", "-i", c, "::/Home/StrT.TXT", ok=False).decode(errors="replace")
        say(f"screendump {folder}/end.ppm")
        time.sleep(0.5)
        say("quit")
        vm.wait(10)
    finally:
        vm.kill()
        vm.wait()
    raw.unlink()
    lines, bad = text.split("\n"), 0
    for i, w in enumerate(WANT):
        got = lines[i] if i < len(lines) else ""
        bad += got != w
        print("ok  " if got == w else "FAIL", card, got or "(nothing)", "" if got == w else f"instead of {w}")
    want = b"".join((((n * 7919 + 12345) & 0xFFFF) | ((n * 104729 + 54321) & 0xFFFF) << 16).to_bytes(4, "little")
                    for n in range(FRAMES))
    wav = (folder / "out.wav").read_bytes()[44:]
    at = wav.find(want[:64])
    same = 0
    if at >= 0:
        got = wav[at:at + len(want)]
        same = next((i for i in range(0, len(want), 4) if got[i:i + 4] != want[i:i + 4]), len(want)) // 4
    bad += same != FRAMES
    print("ok  " if same == FRAMES else "FAIL", card, f"{same} of {FRAMES} frames recorded exactly, from {at}")
    return bad


def main():
    image, bad = Path(sys.argv[1]).resolve(), 0
    for card in sys.argv[2:] or CARDS:
        bad += run(image, card)
    print(f"{bad} failed" if bad else "all passed")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""The music player in ring 3: python3 -B tools/tests/music_player_vm.py IMAGE [--src]
Four songs of one tone each. QEMU writes what the sound card plays to build/music-player/out.wav, and the test
looks which tone is heard when: a song opened in Files, one added with the system's window while another plays,
a folder, a double-click, a second file for the same window, the list after the next start, the old list.
About two minutes; pictures in build/music-player: look at them too. --src: this checkout's files.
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
SRC = ("System/Kernel/KernelA.HH", "System/Adam/DolDoc/DocFile.HC", "System/Adam/DolDoc/DocPopUp.HC",
       "System/Adam/ABlkDev/Explorer.HC", "System/Drivers/Sound.HC",
       *(f"System/Ring3/{f.name}" for f in sorted((ROOT / "src/System/Ring3").glob("*.HC"))),
       *(f"Programs/MusicPlayer/{f.name}" for f in sorted((ROOT / "src/Programs/MusicPlayer").iterdir())))
TONES = {"a-low": 64, "b-mid": 32, "c-high": 16, "d-top": 8}  # Bytes in a wave; 8287 of them a second
GUEST = r'''
U0 Put(U8 *name,I64 val)
{
  U8 *to=MStrPrint("::/Home/OUT/%s.TXT",name),*st=MStrPrint("%d",val);
  FileWrite(to,st,StrLen(st));
  Free(st);
  Free(to);
}
I64 Players(CTask **_t=NULL)
{
  I64 n=0;
  CTask *t=adam_task;
  do {
    if (!StrCmp(t->task_title,"Music")) {
      n++;
      if (_t) *_t=t;
    }
    t=t->next_task;
  } while (t!=adam_task);
  return n;
}
U0 Keys(U8 *name)
{//Wait for what the program writes down, and then for its window to close
  U8 *from="~/Ring3/Files/MusicPlayer/keys.TXT",*st,*to=MStrPrint("::/Home/OUT/%s-keys.TXT",name);
  CTask *t,*in=NULL;
  I64 i;
  if (!StrCmp(name,"disks")) from="~/Ring3/Files/OldDisks/keys.TXT";
  Del(from);
  if (!StrCmp(name,"files")) User("Explorer(\"C:/Home/Songs\");Exit;\n");
  Sleep(1500);
  Put(name,1);
  for (i=0;i<400 && !FileFind(from);i++) {
    Sleep(50);
    t=adam_task;
    do {
      if (!StrCmp(t->task_title,"Keys")) in=t;
      t=t->next_task;
    } while (t!=adam_task);
  }
  Sleep(1000);
  st=FileRead(from);
  if (!st) st=StrNew("nothing");
  st=MStrPrint("%s %d %d",st,in!=NULL,in && TaskValidate(in));
  FileWrite(to,st,StrLen(st));
}
CTask *pt;
Sleep(8000);
DirMk("::/Home/OUT");
ExOpenWith("::/Programs/MusicPlayer/Run.HC","C:/Home/Mus/b-mid.MOD",TRUE);
while (!Players) Sleep(50);
Sleep(3000);
Put("open",Players);	//Then: a, and c-high is picked
Sleep(16000);
ExOpenWith("::/Programs/MusicPlayer/Run.HC","C:/Home/Mus/a-low.MOD",TRUE);
Sleep(4000);
Put("second",Players(&pt));
WinToTop(pt);
MsSet(pt->pix_left+60,pt->pix_top+126+2*18+8);	//The third line
Sleep(500);
Put("mouse",1);		//Then: a double-click
Sleep(4000);
Put("double",Players);
Put("folder",1);	//Then: f and Enter
Sleep(8000);
Put("esc",1);		//Then: r, and Esc
Sleep(4000);
Put("closed",Players);
pt=User("%s\n",ProgStart("::/Programs/MusicPlayer/Run.HC"));
while (!Players) Sleep(50);
Sleep(3000);
Put("again",1);		//Then: Enter, on the first line
Sleep(5000);
Kill(pt);
Sleep(1500);
//Does any of the text that starts a program come to it as keys? One that writes down its keys takes their places
Del("::/Programs/MusicPlayer/Run.HC.Z");
Del("::/Programs/OldDisks/Run.HC.Z");
Copy("::/Home/Keys.HC","::/Programs/MusicPlayer/Run.HC");
Copy("::/Home/Keys.HC","::/Programs/OldDisks/Run.HC");
Keys("files");		//Then: Enter, on the song in the window of Files
pt=User("Explorer(\"C:/Home/Disks\");Exit;\n");
Keys("disks");		//Then: Enter, on the disk
User("R3App(\"::/Programs/MusicPlayer/Run.HC\");\nExit;\n");
Keys("wrong");		//With a new line before it they do come: the test sees them
Put("END",Players);
;
'''
STEPS = (("open", ("=1", "a", "=4", "down", "down", "down", "ret", "=3", "ret")), ("mouse", ("click", "click")),
         ("folder", ("f", "=4", "ret")), ("esc", ("r", "=1", "esc")), ("again", ("home", "ret")),
         ("files", ("ret",)), ("disks", ("ret",)))
KEYS = r'''//Takes the place of a program and writes down which keys come to it
U8 st[64];
I64 n=1,ch;
F64 end=tS+3;
WinTitle("Keys");
*st='[';
while (tS<end) {
  if (ScanKey(&ch) && n<60) st[n++]=ch;
  Sleep(10);
}
st[n++]=']';
FileWrite("keys.TXT",st,n);
;
'''


def song(wave):
    """Two patterns of one note, 15 s"""
    head = bytearray(1084)
    head[:4] = b"tone"
    n = 1024
    head[42:50] = struct.pack(">HBBHH", n//2, 0, 64, 0, n//2)
    head[950:954] = bytes([2, 127, 0, 0])
    head[1080:1084] = b"M.K."
    rows = bytearray(1024)
    rows[0:4] = bytes([428 >> 8, 428 & 255, 0x10, 0])
    data = bytes(60 if i % wave < wave//2 else 196 for i in range(n))
    return bytes(head) + bytes(rows) + data


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/music-player"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/{f}", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    if "--src" in sys.argv:
        for f in SRC:
            sv.run("mdel", "-i", c, f"::/{f}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, ROOT / "src" / f, "::/" + f)
    sv.run("mmd", "-i", c, "::/Home/Mus")
    for name, wave in TONES.items():
        put(f"Home/Mus/{name}.MOD", song(wave))
    put("Home/Mus/readme.TXT", b"no song")
    sv.run("mmd", "-i", c, "::/Home/Songs", "::/Home/Disks")
    put("Home/Songs/a-low.MOD", song(64))
    put("Home/Disks/x.ATR", bytes(92176))
    put("Home/Keys.HC", KEYS.encode())
    put("etc/Music.TXT", b"C:/Home/gone.MOD\n")
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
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
                time.sleep(.1)
        return done()
    out = lambda f: get(f"Home/OUT/{f}.TXT")  # noqa: E731
    began = time.time()
    lists = {}
    try:
        for i, (step, keys) in enumerate(STEPS):
            if not wait(60 if i else 90, lambda: out(step)):
                print("FAIL never came to", step, flush=True)
                break
            for n, key in enumerate(keys):
                if key[0] == "=":
                    wait(float(key[1:]))
                elif key == "click":
                    say("mouse_button 1")
                    time.sleep(.08)
                    say("mouse_button 0")
                    time.sleep(.08)
                else:
                    say(f"screendump {folder}/{step}-{n}.ppm")
                    wait(.5)
                    say("sendkey " + key)
                    wait(.3)
            wait(1.5)
            say(f"screendump {folder}/{step}-z.ppm")
            lists[step] = get("etc/Picked-MusicPlayer.TXT").split("\n")[:-1]
        wait(60, lambda: out("END"))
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
    check(out("END") == "0", f"finished, and the ended one is gone: {out('END')!r}, {time.time()-began:.0f} s")
    check(out("open") == out("second") == "1", "one window for both files")
    check(out("double") == "1", "a double-click doesn't close it")
    check(out("closed") == "0", "Esc does")
    full = [f"C:/Home/Mus/{n}.MOD" for n in ("b-mid", "c-high", "a-low", "d-top")]
    print("     the list at each step:", {k: [Path(p).stem for p in v] for k, v in lists.items()})
    check(lists.get("again") == ["C:/Home/gone.MOD"] + full, "the list: the old one, the opened, the picked, the folder's")
    check("music_repeat" in get("Home/Ring3/Num/MusicPlayer.TXT"), "Repeat is kept: " + get("Home/Ring3/Num/MusicPlayer.TXT").strip())
    check(get("etc/Music.TXT") == "C:/Home/gone.MOD\n", "the old list is as it was")
    for what, name in (("a song opened in Files", "files"), ("a disk opened in Files", "disks")):
        check(out(name + "-keys") == "[] 1 0", f"{what}: no key of the start text comes to the program, its window closes: {out(name + '-keys')!r}")
    check("Exit;" in out("wrong-keys"), f"and this test sees them when they come: {out('wrong-keys')!r}")
    sound = (folder / "out.wav").read_bytes()  # The sizes in its head are only right if QEMU ended well: not used
    ch, rate = struct.unpack_from("<HI", sound, 22)
    left = array("h", sound[44:len(sound)//4*4])[::ch]
    step, heard = rate//10, []
    for i in range(0, len(left)-step, step):  # Every 0.1 s: which tone
        part = left[i:i+step]
        ups = sum(a < 0 <= b for a, b in zip(part, part[1:])) * 10
        name = min(TONES, key=lambda n: abs(8287/TONES[n] - ups)) if max(part) > 500 else "-"
        if heard and heard[-1][0] == name:
            heard[-1][1] += 1
        else:
            heard.append([name, 1])
    print("     heard:", ", ".join(f"{n} {k/10} s" for n, k in heard))
    songs = []  # Less than 0.6 s is a change from one to the next, or a hole: those are counted below
    whole = []
    for n, k in heard:
        if k <= 1 and whole:
            continue
        if whole and whole[-1][0] == n:
            whole[-1][1] += k
        else:
            whole.append([n, k])
    songs = [n for n, k in whole if n != "-" and k > 5]
    fine, holes, quiet = rate//100, [], 0
    for i in range(0, len(left)-fine, fine):  # Every 0.01 s
        if max(left[i:i+fine]) == min(left[i:i+fine]) == 0:
            quiet += 1
        else:
            if 2 <= quiet < 50:
                holes.append(f"{quiet*10} ms at {i/rate:.1f} s")
            quiet = 0
    print("     short silences:", ", ".join(holes) or "none")
    check(songs == ["b-mid", "c-high", "a-low", "c-high", "b-mid"] or songs == ["b-mid", "c-high", "a-low", "c-high"],
          f"the right songs in turn: {songs}")
    first = next((k for n, k in heard if n == "b-mid"), 0)
    check(first > 80, f"no gap while the system's window was open: {first/10} s")
    raw.unlink()
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

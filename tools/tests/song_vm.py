#!/usr/bin/env python3
"""Songs as programs without rights, and Calico Music in ring 3: python3 -B tools/tests/song_vm.py IMAGE [--src]
First a program of tools/tests/song gives out songs that try everything they shouldn't, and ends them at any moment.
Then Calico Music itself: record, save, the JukeBox, load an old song and save it: the same notes and words.
About two minutes; pictures in build/song: look at them too. --src: this checkout's files.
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
SRC = ("System/Kernel/KernelA.HH", "System/Adam/DolDoc/DocFile.HC", "System/Adam/DolDoc/DocPopUp.HC",
       *(f"System/Ring3/{f.name}" for f in sorted((ROOT / "src/System/Ring3").glob("*.HC"))),
       *(f"Programs/CalicoMusic/{f.name}" for f in sorted((ROOT / "src/Programs/CalicoMusic").glob("*.*"))))
GUEST = r'''
U0 Put(U8 *name,U8 *st)
{
  U8 *to=MStrPrint("::/Home/OUT/%s.TXT",name);
  FileWrite(to,st,StrLen(st));
  Free(to);
}
CTask *SongTask(I64 *_n=NULL)
{
  CTask *t=adam_task,*res=NULL;
  I64 n=0;
  do {
    if (!StrNCmp(t->task_title,"Song: ",6)) {
      res=t;
      n++;
    }
    t=t->next_task;
  } while (t!=adam_task);
  if (_n) *_n=n;
  return res;
}
I64 Left()
{//Files that a song left in C:/Home
  CDirEntry *l=FilesFind("~/Ring3/Songs/*"),*d;
  I64 n=0;
  for (d=l;d;d=d->next) if (!(d->attr&RS_ATTR_DIR)) n++;
  DirTreeDel(l);
  return n;
}
Bool Asks()
{//The window with a question of the system
  CTask *t=adam_task->next_task;
  for (;t!=adam_task;t=t->next_task)
    if (!StrNCmp(t->task_title,"Permission",10)) return TRUE;
  return FALSE;
}
CTask *pt,*s,*watch;
I64 n,size,used;
U8 *st,*first=CAlloc(0x40000),*all=first;
Sleep(8000);
DirMk("::/Home/OUT");
used=sys_code_bp->used_u8s;
pt=User("R3App(\"::/Programs/Songs/Run.HC\");\n");
//It reads Evil.HC beside it. It didn't come with the system, so the system asks first
for (n=0;n<600 && !Asks;n++) Sleep(50);
Sleep(500);
Put("asks",MStrPrint("%d",Asks));
watch=NULL;
while (!FileFind("~/Ring3/Files/Songs/includes.TXT")) {	//What the bad song says in its window
  if ((s=SongTask) && DocPut(s) ) {
    if (!watch) Put("title",s->task_title);
    st=DocSave(DocPut(s),&size);
    if (watch!=s && StrLen(all)<0x8000) all+=StrLen(all);	//Another song: behind the first
    watch=s;
    if (StrLen(all)<=StrLen(st)<0x4000) StrCpy(all,st);
    Free(st);
  }
  Sleep(50);
}
Put("evil",first);
while (!FileFind("~/Ring3/Files/Songs/ready.TXT")) Sleep(50);
SongTask(&n);
Put("one",MStrPrint("%d",n));
Kill(pt);
Sleep(1000);
SongTask(&n);
Put("dead",MStrPrint("%d %d %d",n,Left,(sys_code_bp->used_u8s-used)/1024));
Put("tone",MStrPrint("%d",scrncast.ona));
pt=User("R3App(\"::/Programs/CalicoMusic/Run.HC\");Exit;\n");
Sleep(5000);
Put("music",MStrPrint("%X",pt));
while (TaskValidate(pt)) Sleep(100);
Sleep(1000);
SongTask(&n);
Put("END",MStrPrint("%d %d",n,Left));
;
'''
# H, G, H, J are recorded, played, saved as Tmp.HC. The JukeBox (Tmp, child, zdel, zrate): play the first, delete the third, rate the last
KEYS = ("@start", "z", "hold h", "hold g", "hold h", "hold j", "z", "@notes", "ctrl-left", "x", "=3", "@played", "1", "4",
        "ctrl-a", "=2", "@save", "esc", "=2", "@saved", "ctrl-o", "=2", "@juke", "ret", "=3", "@song", "right", "right", "delete", "=1", "9", "=1", "@rated",
        "shift-esc", "=1", "@back")


def notes(text):
    """Every note with its octave and length, and the words, of a song's source"""
    res, words, octave, length, tie = [], [], 4, "q", ""
    for call in re.findall(r'Play\((.*?)\);', text, re.S):
        parts = re.split(r'"\s*,\s*"', call)
        play = "".join(re.findall(r'[^"\s]+', parts[0]))
        for t in re.findall(r'M\d/\d|\(|\d|[whqest]t?\.?|[A-GR][b#]?', play):
            if t[0] == "M":
                res.append(t)
            elif t == "(":
                tie = t
            elif t.isdigit():
                octave = int(t)
            elif t[0].islower():
                length = t
            else:
                res.append(tie + (str(octave) if t != "R" else "") + length + t)
                tie = ""
        if len(parts) > 1:
            words += [w for w in re.sub(r'"\s*"', "", parts[1]).strip('" \n\t').split("\\0") if w.strip()]
    return res, words


def main():
    image = Path([a for a in sys.argv[1:] if a[0] != "-"][0]).resolve()
    folder = ROOT / "build/song"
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
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    sv.run("mmd", "-i", c, "::/Programs/Songs")
    put("Programs/Songs/Run.HC", (ROOT / "tools/tests/song/Songs.HC").read_bytes())
    put("Programs/Songs/Evil.HC", (ROOT / "tools/tests/song/Evil.HC").read_bytes())
    child = (ROOT / "src/Programs/CalicoMusic/Examples/childish.HC").read_text("latin-1")
    sv.run("mmd", "-i", c, "::/Home/CalicoMusic", ok=False)
    for f in ("child", "zdel", "zrate"):
        put(f"Home/CalicoMusic/{f}.HC", child.replace("//9", "//1").encode("latin-1"))  # Old songs: they are taken over
    put("Home/G.HC", GUEST.encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024", "-nic", "none",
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

    def press(keys):
        for key in keys:
            if key[0] == "=":
                wait(float(key[1:]))
            elif key[0] == "@":
                say(f"screendump {folder}/{press.n:02}-{key[1:]}.ppm")
                press.n += 1
                wait(1)
            elif key[:5] == "hold ":
                say(f"sendkey {key[5:]} 300")
                wait(.9)
            else:
                say("sendkey " + key)
                wait(.5)
    press.n = 0
    out = lambda f: get(f"Home/OUT/{f}.TXT")  # noqa: E731
    began = time.time()
    try:
        if wait(80, lambda: out("asks")):
            press(["@asks", "right", "ret"])     # Allow
        if wait(40, lambda: out("title")):
            press(["@evil0", "@evil1", "@evil2"])
        for n in range(12):
            if out("dead") or wait(12, lambda: out("dead")):
                break
            press([f"@test{n}"])
        if wait(20, lambda: out("music")):
            press(KEYS)
            press(["ctrl-o", "=1", "@juke2", "right", "esc", "=2", "@loaded", "ctrl-a", "=2"])
            press(["@save2", "esc", "=2", "@end", "shift-esc"])
        wait(20, lambda: out("END"))
        press(["@last"])
    finally:
        say("quit")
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
    kept = lambda f: get(f"Home/Ring3/Files/Songs/{f}.TXT")  # noqa: E731
    evil = out("evil")
    check(out("asks") == "1", "before it reads the folder it was started from, the system asks")
    check(kept("walls") == "0" and kept("none") == "0", f"wrong lengths and addresses: {kept('walls')} taken")
    check(kept("start") == "1" and out("title") == "Song: E vil  one ", f"a song runs, with a plain title: {out('title')!r}")
    check("Evil: 0" in evil and "GOT" not in evil, "no file, number, question, network, sound stream, song: "
          + " ".join(re.findall(r"GOT.*|Evil.*", evil)))
    check("5EC4E7" not in evil and kept("mem") == "1", "it can't read the memory of the program that gave it out")
    check(not get("Home/EXE.TXT"), "nothing of it runs while it is compiled")
    check(kept("mine") == "mine" and "mine=42" in get("Home/Ring3/Num/Songs.TXT"), "the program's file and number are as they were")
    check("PLAIN" in evil and not re.search(r"INSIDE\b(?!\")|TAKEN\d(?!\\?\")", evil), "a song can't take in the program's files")
    check(kept("ended") == "0", "it ends by itself")
    check(kept("loops") == "1" and kept("stopped") == "0", f"ended 14 times at any moment, {kept('worst')} ms at most")
    check(out("one") == "1", "one at a time")
    dead = out("dead").split()
    check(len(dead) == 3 and dead[:2] == ["0", "0"] and int(dead[2]) < 2048, f"gone with its program; songs, files left, KB: {dead}")
    check(out("tone") == "0", "and silent")
    mine = lambda f: get(f"Home/Ring3/Files/CalicoMusic/{f}")  # noqa: E731
    names = sv.run("mdir", "-b", "-i", c, "::/Home/Ring3/Files/CalicoMusic", ok=False).decode().split()
    print("     songs:", [n.split("/")[-1] for n in names])
    check(not mine("zdel.HC") and mine("zrate.HC") == child and get("Home/CalicoMusic/zdel.HC")[:3] == "//1",
          "one deleted, one rated, the old folder as it was")
    got = notes(mine("Tmp.HC"))
    check([n[-1] for n in got[0]] == ["C", "B", "C", "D"], f"recorded and saved: {got}")
    (folder / "Tmp.HC").write_text(mine("Tmp.HC"), "latin-1")
    (folder / "child.HC").write_text(mine("child.HC"), "latin-1")
    check(notes(mine("child.HC")) == notes(child) and len(notes(child)[0]) > 50, "an old song, loaded and saved: the same notes and words")
    check("tempo= 2.480" in mine("child.HC") and "factor= 0.902" in mine("child.HC"), "and the same speed")
    check(out("END") == "0 0", f"ended, no song and no file left: {out('END')!r}")
    raw.unlink()
    (folder / "evil.txt").write_text(evil)
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

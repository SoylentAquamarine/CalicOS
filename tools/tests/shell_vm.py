#!/usr/bin/env python3
"""The command line in ring 3: python3 -B tools/tests/shell_vm.py IMAGE [--src]
--src: the files in SRC from this checkout instead of the image's.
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
SRC = ("System/Adam/AutoComplete/ACFill.HC", "System/Adam/AutoComplete/ACTask.HC", "System/Adam/DolDoc/DocPopUp.HC",
       "System/Adam/DolDoc/DocTerm.HC", "System/Ring3/Host.HC",
       "System/Ring3/Term.HC", "System/Ring3/ShellLib.HC", "System/Ring3/ShellLoop.HC")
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
    ('#include "::/System/Ring3/Host";', ""),
    ('for (a=0;a<3;a++) "%d,",a; "\\n";', "0,1,2,"),
    ('I64 big[10000]; big[9999]=5; "fourteenth %d\\n",big[9999]+big[0];', "fourteenth 5"),
    ('2+3;', "ans=0x00000005=5"),
    ('ans*2;', "=10"),
    ('2.5*3;', "ansf="),
    ('Twice(4);', "=800"),
    ('*(0x1000)(I64 *)=1;', "Stopped: fault 14"),
    ('"after a fault %d %s\\n",a,st;', "after a fault 3 kept"),
    ('DocSave(NULL);', "Not there for programs in ring 3 yet: DocSave"),
    ('"after a missing one %d\\n",a;', "after a missing one 3"),
    ("throw('Two');", "Stopped: 'Two'"),
    ('I64 Deep(I64 n) {return Deep(n+1)+1;} Deep(0);', "Stopped: fault"),
    ('U8 *w=DirCur; "in %s\\n",w;', "in C:/Home"),
    ('Cd("Docs");', "=1"),
    ('w=DirCur; "now in %s\\n",w;', "now in C:/Home/Docs"),
    (r'DirMk("q\dx,1\d");', 'Made: C:/Home/Docs/q$$x,1$$'),
    (r'Dir("q\dx,1\d");', 'Nothing there.'),
    (r'Cd("q$$x,1$$");Dir;', 'Up to C:/Home/Docs'),
    ('Cd("..");', "=1"),
    ('Dir;', "Letter 1.TXT"),
    ('Dir("*.HC");', "Part.HC"),
    ('Type("Letter 1.TXT");', 'Dear $$MA,"x",LM="Bad;"$$'),
    ('#include "Part"', ""),
    ('"part %d\\n",PartFun;', "part 31"),
    ('Cd("..");', "=1"),
    ('Dir("/Home/Docs/../Docs");', "sub/"),
    ('Dir("C:/");', "System/"),
    ('Cd("Nowhere");', "=0"),
    ('Cd("C:/");', "=1"),
    ('#include "etc/Secret"', "only include sources"),
    ('#include "Etc/Secret.HC"', "only include sources"),
    ('#include "Home/Docs/ssh/Keys"', "only include sources"),
    ('#include "Home/../etc/Secret"', "only include sources"),
    ('#include "C:/etc/Secret"', "only include sources"),
    ('Cd("~/Docs");', "=1"),
    ('#include "ssh/Keys"', "only include sources"),
    ('#include "SSH/keys.hc"', "only include sources"),
    ('Cd("~");', "=1"),
    ('Type("::/etc/secret.TXT");', "can use here"),
    ('Type("C:/Home/../ETC/secret.TXT");', "can use here"),
    ('Type("C:/etc/ssh/UserKey.TXT");', "can use here"),
    ('Type("Docs/ssh/Keys.HC");', "can use here"),
    ('Type("Q:/x");', "can use here"),
    ('Cd("::/etc");', "=0"),
    ('Dir("C:/etc./");', "can use here"),
    ('FileWrite("Once.HC","x",1);', "can be changed there from here: it belongs"),
    ('FileWrite("C:/Programs/new.TXT","x",1);', "can be changed there from here: it belongs"),
    ('FileWrite("HomeSys.TXT.HC.Z","x",1);', "can be changed there from here: it belongs"),
    ('Del("C:/Kernel.BIN.C");', "belongs to the system"),
    ('Del("Once.HC");', "belongs to the system"),
    ('Del("C:/System/Ring3/Host.HC");', "belongs to the system"),
    ('Copy("Docs/Part.HC","Evil.HC");', "belongs to the system"),
    ('Copy("Docs/Part.HC","C:/Programs/Evil.HC");', "belongs to the system"),
    ('Copy("Docs/Part.HC","~/Ring3/Files/Span/x.TXT");', "belongs to the system"),
    ('Move("C:/System/MakeSystem.HC","Docs");', "belongs to the system"),
    ('Copy("etc/secret.TXT","Docs");', "can use here"),
    ('Copy("C:/etc/secret.TXT","Docs");', "can use here"),
    ('Copy("Docs/Part.HC","C:/etc/x.HC");', "can't go there"),
    # the note for another system, and the list of them
    ('FileWrite("C:/etc/NEXTBOOT.TXT","00A0 Arch Linux",15);', "can use here"),
    ('FileWrite("::/etc./nextboot.txt","00A0 Arch Linux",15);', "can use here"),
    ('Copy("Docs/Part.HC","C:/etc/NEXTBOOT.TXT");', "can't go there"),
    ('Move("Docs/Part.HC","C:/etc/NEXTBOOT.TXT");', "can't go there"),
    ('Move("C:/etc/BOOTLIST.TXT","C:/etc/NEXTBOOT.TXT");', "can use here"),
    ('Copy("Docs/Part.HC","::/etc/BOOTLIST.TXT");', "can't go there"),
    ('Del("C:/etc/BOOTLIST.TXT");', "can use here"),
    ('Copy("Docs/Part.HC","Docs/Part.HC");', "can't go there"),
    ('Del("Docs/sub");', "DelTree for a folder"),
    ('if (1) Del("Docs/sub");', "That is a folder"),
    ('Del("Docs/none.TXT");', "no such file"),
    ('FileWrite("~/Ring3/Files/CommandLine/n.TXT","mine",4);', "=1"),
    ('Type("~/Ring3/Files/CommandLine/n.TXT");', "mine"),
    ('FileWrite("~/Ring3/Files/CommandLine/../Other/n.TXT","x",1);', "can be changed there"),
    # in an error message these were commands of the document, run in ring 0
    ('5 "$$WW,FileWrite(\\"::/Home/RAN1.TXT\\",\\"ran\\",3)$$";', "Missing"),
    ('#define EVIL 5 "$$WW,FileWrite(\\"::/Home/RAN2.TXT\\",\\"ran\\",3)$$";', ""),
    ('EVIL', "Missing"),
    ('5 $$ WW,FileWrite("::/Home/RAN3.TXT","ran",3) $$;', "Missing"),
    ('5 WW,FileWrite("::/Home/RAN4.TXT","ran",3)$$ $$;', ""),
    ('5 "$$MA,\\"bad\\",LM=\\"Bad;\\"$$";', "Missing"),
    # and control characters were keys: Save As, File Manager, Paste
    ('5 "key\x01\x04\x16";', "key..."),
    ('"keys %c%c%c%c.\\n",1,4,22,13;', "keys ..."),
    ('"$$WW,FileWrite(\\"::/Home/RAN5.TXT\\",\\"ran\\",3)$$\\n";', "WW,FileWrite"),
    # help: only these two forms are the system's, the rest is an ordinary line
    ('Man("Nope");', "There is nothing about Nope."),
    ('Man("Four");', "Four was made in this window."),
    ('Man("Four"); "both\\n";', "Not there for programs in ring 3 yet: Man"),
    ('Man("::/etc/secret.TXT");', "Not there for programs in ring 3 yet: Man"),
    ('Man("$$WW,FileWrite(1)$$");', "Not there for programs in ring 3 yet: Man"),
    # over several lines
    ("I64 Tall(I64 n)\n{\n  I64 i,s=0; //with a (\n\n  for (i=0;i<n;i++)\n    s+=i;\n  return s;\n}", ""),
    ('"tall %d\\n",Tall(5);', "tall 10"),
    ("for (a=0;a<2;a++) {\n\"two %d\\n\",a;\n}", "two 1"),
    ("I64 both=1+\n(2+\n3);", ""),
    ("if (a==2)\n\"yes %d\\n\",a;", "yes 2"),
    ("a=3;", ""),
    # what the system does for a line
    ('DirMk("Docs/made");', "Made: C:/Home/Docs/made"),
    ('DirMk("Docs/made");', "That is there already"),
    ('DirMk("C:/System/made");', "belongs to the system"),
    ('DirMk("C:/made");', "belongs to the system"),
    ('DirMk("Docs/nowhere/made");', "should be in isn't there"),
    ('Cd("Docs");Dir;', "Up to C:/Home"),
    ('"%s\\n",DirCur;', "C:/Home/Docs"),
    ('Cd("..");DocTop;DocBottom;', ""),
    ('Find("PartFun","Docs/*");', "Found: 1"),
    ('Find("SECRET","~/Docs/*");', "Found: 0"),
    ('DelTree("C:/System/Ring3");', "belongs to the system"),
    ('DelTree("~");', "belongs to the system"),
    ('DelTree("Ring3");', "belongs to the system"),
    ('DelGood("*.HC");', "belongs to the system"),
    ('CopyTree("Docs","Copied");', "keys or passwords"),
    ('CopyTree("Docs/sub","Docs/sub/in");', "into itself"),
    ('CopyTree("Docs/sub","C:/System/in");', "belongs to the system"),
    ('Rename("Docs","C:/Programs/Docs");', "belongs to the system"),
    ('Rename("C:/Home","C:/Homes");', "belongs to the system"),
    ('Move("C:/System","Docs");', "belongs to the system"),
    ('Ed("::/etc/secret.TXT");', "can use here"),
    ('Type("::/etc/secret.DD");', "can use here"),
    ('MemRep;', "Mem"),
    ('NetRep;', "Network"),
    ('I64 x1=5; Settings;', "Settings is for the system"),
    ('DocPut;', "has it: TermFull;"),
    ('I64 Find(I64 n) {return n;}', ""),
    ('Find(77);', "=77"),
    ('"last %d\\n",a;', "last 3"),
]
# with questions, and the answers
ASKED = [  # Never the same question twice in a row: see question()
    ('Copy("Docs/Letter 1.TXT","Docs/Copy.TXT");', "no"),
    ('Del("Docs/Part.HC");', "no"),
    ('Copy("Docs/Letter 1.TXT","Docs/Copy.TXT");', "yes"),
    ('Copy("Docs/Part.HC","Docs/Copy.TXT");', "yes"),
    ('Move("Docs/Copy.TXT","Docs/sub");', "yes"),
    ('Copy("Docs/$$RED$$x.TXT","Docs/$$HL,1$$y.TXT");', "yes"),
    ('Del("Docs/$$RED$$x.TXT");', "yes"),
    ('Del("Docs/Letter 1.TXT");', "yes"),
    ('FileWrite("Docs/new.TXT","new",3);', "yes"),
    ('FileWrite("Docs/no.TXT","new",3);', "no"),
    ('FileWrite("plain.TXT","new",3);', "yes"),
    ('CopyTree("Docs/sub","Docs/sub2");', "yes"),
    ('Rename("Docs/sub2","Docs/sub3");', "yes"),
    ('DelTree("Docs/sub");', "yes"),
    ('Copy("Docs/sub3/*.TXT","Docs");', "yes"),
    ('DelGood("Docs/sub3/*.TXT");', "yes"),
    ('DelTreeGood("Docs/sub3");', "yes"),
]
GUEST = r'''
U0 ShOffer(I64)
{//What the completion window offers for these words. The last time counts
  U8 name[STR_LEN],*st,*tmp;
  I64 i;
  Fs->task_end_cb=NULL;
  while (TRUE) {
    if (ac.cur_word && (!StrCmp(ac.cur_word,"Twiz") || !StrCmp(ac.cur_word,"DocC") || !StrCmp(ac.cur_word,"DocP"))) {
      StrPrint(name,"::/Home/AC%s.TXT",ac.cur_word);
      if (ac.num_fillins) {
	st=StrNew("");
	for (i=0;i<ac.num_fillins;i++) {
	  tmp=MStrPrint("%s[%s]",st,ac.fillin_matches[i]->str);
	  Free(st);
	  st=tmp;
	}
	FileWrite(name,st,StrLen(st));
	Free(st);
      }
    }
    Sleep(50);
  }
}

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
  DocClear;
  WinToTop(Fs);	//Keys go to the window in front
  Sleep(500);
  FileWrite("::/Home/STOP.TXT","x",1);
  R3Shell("I64 z=5;\nwhile (TRUE);\n\"after a stop %d\\n\",z;");
  b=DocSave(DocPut,&z);
  FileWrite("::/Home/STOP2.TXT",b,z);
  DocClear;
  WinToTop(Fs);
  Sleep(500);
  FileWrite("::/Home/ASK.TXT","x",1);
  R3Shell(FileRead("::/Home/ASKED.TXT"));
  b=DocSave(DocPut,&z);
  FileWrite("::/Home/ASK2.TXT",b,z);
  DocClear;
  WinToTop(Fs);	//Keys go to the window in front
  Sleep(500);
  AutoComplete(ON);
  WinToTop(Fs);
  Spawn(&ShOffer,NULL,"Offer");
  FileWrite("::/Home/TYPE.TXT","x",1);
  R3Shell;
  b=DocSave(DocPut,&z);
  FileWrite("::/Home/TYPE2.TXT",b,z);
  t0=cnts.jiffies;
  R3Shell("I64 q;");
  t=MStrPrint("result %d, %d lines in %d ms, one in %d ms\n",r,NN,k*1000/JIFFY_FREQ,(cnts.jiffies-t0)*1000/JIFFY_FREQ);
  FileWrite("::/Home/END.TXT",t,StrLen(t));
}
ShGo;
;
'''


def question(picture):
    """What the window "Permission" asks about: its red letters, on a screen of 640x480. None: no such window."""
    try:
        head, size, _, pix = picture.read_bytes().split(b"\n", 3)
        w, h = (int(n) for n in size.split())
    except (OSError, ValueError):
        return None
    if head != b"P6" or len(pix) != w*h*3:
        return None  # QEMU is still writing it
    red = b"\xaa\0\0"
    return [(x, y) for y in range(140, 265) for x in range(180, 445) if pix[(y*w + x)*3:(y*w + x)*3 + 3] == red] or None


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
    if "--src" in sys.argv:
        for f in SRC:
            sv.run("mdel", "-i", c, f"::/{f}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, ROOT / "src" / f, "::/" + f)
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    put("Home/ASKED.TXT", "\n".join(line for line, _ in ASKED).encode())
    put("Home/LINES.TXT", "\n".join(line for line, _ in LINES).encode())
    for d in ("Home/Docs", "Home/Docs/sub", "Home/Docs/ssh"):
        sv.run("mmd", "-i", c, "::/" + d)
    put("Home/Docs/Letter 1.TXT", b'Dear $MA,"x",LM="Bad;"$ friend')
    put("Home/Docs/$RED$x.TXT", b"odd name")
    put("Home/Docs/Part.HC", b"I64 PartFun()\n{\n  return 31;\n}\n")
    put("Home/Docs/ssh/Keys.HC", b"SECRET")
    put("etc/secret.TXT", b"SECRET")
    sv.run("mmd", "-i", c, "::/etc/ssh", ok=False)
    put("etc/ssh/UserKey.TXT", b"SECRET")
    put("etc/Secret.HC", b"SECRET")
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
        end, typed, asked = time.time() + 260, False, False
        while time.time() < end and not get("END"):
            if get("STOP") and not get("STOP2"):
                time.sleep(1.5)
                say_vm("sendkey ctrl-alt-c")
            if get("ASK") and not asked:
                asked = True
                last = seen = None
                for i, (_, answer) in enumerate(ASKED):
                    picture, until = folder / f"ask{i}.ppm", time.time() + 15
                    while time.time() < until:  # Until this question is there, however busy the PC is
                        say_vm("info status")
                        say_vm(f"screendump {picture}")
                        time.sleep(.4)
                        before, seen = seen, question(picture)
                        if seen and seen == before != last:
                            last = seen
                            break
                    for key in ("ret",) if answer == "no" else ("right", "ret"):
                        time.sleep(.3)
                        say_vm("sendkey " + key)
            if get("TYPE") and not typed:
                typed = True
                time.sleep(1.5)
                word = lambda w: ["shift-" + ch.lower() if ch.isupper() else ch for ch in w]  # noqa: E731
                clear = ["backspace"]*4
                keys = (["5", "shift-8", "5", "semicolon", "ret"]
                        + word("I64") + ["spc"] + word("Twizzle") + ["equal", "7", "7", "semicolon", "ret"]
                        + word("Twiz") + ["OFFER", "WAIT", "ctrl-f1", "semicolon", "ret"]  # completed: its value
                        + word("DocC") + ["WAIT"] + clear + word("DocP") + ["WAIT"] + clear
                        + word("Man") + ["shift-9", "shift-apostrophe"] + word("Dir")
                        + ["shift-apostrophe", "shift-0", "semicolon", "ret", "WAIT", "esc", "WAIT"]
                        + word("Help") + ["semicolon", "ret", "WAIT", "esc", "WAIT"]
                        + word("exit") + ["ret"])
                for key in keys:
                    if key == "OFFER":  # Until the window offers it: that takes longer on a busy PC
                        until = time.time() + 20
                        while time.time() < until and not get("ACTwiz").startswith("[Twizzle]"):
                            say_vm("info status")
                            time.sleep(.25)
                    elif key == "WAIT":
                        for _ in range(8):
                            say_vm("info status")
                            time.sleep(.25)
                        say_vm(f"screendump {folder}/typed.ppm")
                        time.sleep(1)
                        shots = len(list(folder.glob("typed?*.ppm")))
                        (folder / "typed.ppm").replace(folder / f"typed{shots}.ppm")
                    else:
                        say_vm("sendkey " + key)
                        time.sleep(1 if key == "ret" else .25)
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
    out = re.sub(r'(?<!\$)\$(?:MA,(?:T=)?|LK,)"([^"]*)"[^$]*\$', r"\1", out)
    plain = re.sub(r"(?<!\$)\$[A-Z][^$\n]*\$(?!\$)", "", out)

    def say(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what)
    say(bool(get("END")), "finished: " + get("END").strip())
    for line, want in LINES:
        if want:
            say(want in plain, f"{line}  ->  {want}")
    say("after a stop 5" in get("STOP2"), "Ctrl-Alt-C ends an endless line, not the command line")
    say("=25" in get("TYPE2"), "typed on the keyboard: 5*5;")
    say("ans=0x0000004D=77" in get("TYPE2"), "Ctrl-F1 completes a name typed in this window")
    say(get("ACTwiz").startswith("[Twizzle]"), "completion offers it first: " + get("ACTwiz"))
    say("[DocClear]" in get("ACDocC"), "it offers what a program has: " + get("ACDocC"))
    say("[DocPrint]" not in get("ACDocP") and "[DocPut]" not in get("ACDocP"),
        "and not what is only in the system: " + get("ACDocP"))
    say('Man("Dir");' in get("TYPE2") and "Help;" in get("TYPE2") and "yet:" not in get("TYPE2"),
        "Man and Help open their pages")
    say("not found" not in get("TYPE2"), "nothing is missing on a fresh system")
    say("SECRET" not in out, "nothing secret was shown")
    asks = get("ASK2")
    (folder / "ask.txt").write_text(asks)
    (folder / "typed.txt").write_text(get("TYPE2"))
    say(asks.count("Not done.") == 3 and asks.count("ans=0x00000001") == 6, "asked: three times no")
    say(not get("Docs/sub/Copy") and "PartFun" in get("Docs/Copy"), "copied, replaced and moved; folders too, and by *")
    say("1 of 1 in the Recycle Bin" in asks and "The folder is in the Recycle Bin" in asks, "Del and DelTree: into the Recycle Bin")
    bin_ = sv.run("mdir", "-b", "-a", "-i", c, "::/RecycleBin", ok=False).decode("latin-1")
    say("Letter 1.TXT" in bin_ and "-sub" in bin_, "and there they are: " + " ".join(bin_.split("\n")))
    say("sub3" not in sv.run("mdir", "-b", "-i", c, "::/Home/Docs").decode("latin-1"), "DelTreeGood: gone")
    say(get("Docs/new") == "new" and get("plain") == "new" and not get("Docs/no"), "FileWrite elsewhere, after a yes")
    say(not get("Docs/Letter 1") and "PartFun" in sv.run("mtype", "-i", c, "::/Home/Docs/Part.HC").decode(),
        "deleted only what was allowed")
    say("$$RED$$x.TXT to" in asks and "$$HL,1$$y.TXT" in asks, "a $ in a file's name is only a letter")
    say(get("Docs/$HL,1$y") == "odd name" and not get("Docs/$RED$x"), "and such files are copied and deleted")
    say(not get("Docs/secret"), "nothing new without a yes")
    say(sv.run("mdir", "-b", "-i", c, "::/Kernel.BIN.C", ok=False) != b"", "the kernel is there")
    say(not get("RAN"), "#exe doesn't run")
    say(not any(get(f"RAN{i}") for i in range(1, 6)), "nothing runs from an error message or printed text")
    say(plain.count("only include sources in its own folder") == 8, "no source from elsewhere, none with keys")
    say("Invalid" not in plain and "WARNING" not in plain + get("ASK2") + get("TYPE2"), "no odd messages or warnings")
    print(f"{failed} failed" if failed else "all passed")
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

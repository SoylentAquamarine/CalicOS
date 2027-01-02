#!/usr/bin/env python3
"""What programs in ring 3 may do: python3 tools/tests/allow_vm.py IMAGE
Programs ask for the network and for folders in QEMU, and keys answer the question. About 4 minutes; pictures in
build/allow. "ask" behind IMAGE: only a person's own programs that look for files outside their folder (AskRead.HC).
"""
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
SOURCES = ROOT / "tools/tests/allow"
KEEP = ("connect", "why", "reply", "after", "other", "kernel", "got", "read", "sub", "names", "write", "over", "del", "beside",
        "same", "out", "up", "evil")
# Program, and the keys for each question
STEPS = [
    ("NoNeed", []), ("Wrong", []),
    ("Again", ["no"]*3),       # three times no is enough
    ("Need", ["no"]), ("Need", ["once"]),  # the second one: allowed, but the firewall says no
    ("Open", ["once"]), ("Need", ["always"]), ("Need", []),
    ("Page", ["page"]),        # Settings > Programs: taken back
    ("Taken", ["no"]),         # asked again, and the next steps too
    ("Changed", ["no"]),       # one letter in a file it includes
    ("Behind", []),            # its window isn't in front: no question, and no
    # The last two: folders its source doesn't name. It is in C:/Programs and didn't come with the system, so it asks for those too
    ("Folder", ["no"]*3), ("Folder", ["always", "no", "no"]), ("Folder", ["no", "no"]),
    ("Evil", ["no"]*3),        # not for what it names, but for files that are right in C:/, C:/Home and a folder of the system
]
# A person's own programs, in C:/Home/Ask: they ask when they look for a file outside their folder
ASK_STEPS = [
    ("Ask", ["no"]*3), ("Ask", ["allow"]*4), ("Ask", ["no", "allow", "no", "allow"]),
    ("AskEvil", ["allow", "allow"]),
    ("AskOne", ["wait", "allow"]),
    ("AskOne", ["esc"]), ("AskOne", ["break"]),
    ("Kill", []),              # the program is ended while its question is open
    ("AskOne", ["allow"]),     # and the next one is asked as ever
    ("NoWindow", []),          # as over SSH: no at once
    ("Both", ["allow", "no"]),  # two at the same time: the second question comes after the first
    ("AskPart", []),
    ("Names", ["allow"]),      # the program's and the folder's names look like commands of a document
]
ODD = "N$BK,1$ 5%d$FG,15$"
SPECIAL = {
    "Names": 'U0 AskSee(CTask *t)\n{\n  I64 n;\n  U8 *b;\n  while (!t->popup_task) Sleep(50);\n  Sleep(1200);\n'
             '  b=DocSave(DocPut(t->popup_task),&n);\n  FileWrite("::/Home/OUT/NAMES.TXT",b,n);\n}\n'
             'Spawn(&AskSee,Fs,"AskSee");R3App("C:/Home/Ask/' + ODD.replace("$", "$$") + '.HC");',
    "Kill": 'CTask *kt=User("R3App(\\"C:/Home/Ask/AskOne.HC\\");\\n"),*kp;Sleep(4000);kp=kt->popup_task;'
            'U8 *ks=MStrPrint("%d",kp && TaskValidate(kp));Kill(kt);Sleep(1500);'
            'ks=MStrPrint("%s %d %d",ks,TaskValidate(kt),TaskValidate(kp));FileWrite("::/Home/OUT/KILL.TXT",ks,StrLen(ks));WinToTop(Fs);',
    "NoWindow": 'U0 AskNoWin(I64)\n{\n  ExePutS("R3App(\\"C:/Home/Ask/AskOne.HC\\");");\n}\n'
                'F64 nt=tS;CTask *nw=Spawn(&AskNoWin,NULL,"NoWin");while (TaskValidate(nw) && tS-nt<20) Sleep(50);'
                'U8 *ns=MStrPrint("%d",TaskValidate(nw));FileWrite("::/Home/OUT/NOWIN.TXT",ns,StrLen(ns));',
    # AskOther's window comes to the front first. When it has its answer, this one goes there
    "Both": 'U0 AskFront(CTask *t)\n{\n  while (!FileFind("~/Ring3/Files/Home-Ask-AskOther.HC/after.TXT")) Sleep(100);\n'
            '  FileWrite("::/Home/OUT/BOTH.TXT",MStrPrint("%d",FileFind("~/Ring3/Files/Home-Ask-AskOne.HC/after.TXT")),1);\n  Sleep(500);\n  WinToTop(t);\n}\n'
            'User("R3App(\\"C:/Home/Ask/AskOther.HC\\");\\n");Spawn(&AskFront,Fs,"AskFront");Sleep(500);R3App("C:/Home/Ask/AskOne.HC");',
}
ANSWER = {"allow": ["right", "ret"], "esc": ["esc"], "break": ["ctrl-alt-c"], "wait": ["wait"], "no": ["ret"], "once": ["right", "ret"], "always": ["right", "right", "ret"],
          "page": ["down", "ret", "wait", "ret", "wait", "esc"]}


def guest(steps):
    out = ["Sleep(8000);", "WinToTop(Fs);", 'DirMk("::/Home/OUT");',
           'U0 Kept(I64 n,U8 *p,U8 *f)\n{\n  U8 *s=MStrPrint("~/Ring3/Files/%s/%s.TXT",p,f),*d=MStrPrint("::/Home/OUT/%d-%s.TXT",n,f);\n'
           '  if (FileFind(s)) {\n    Copy(s,d);\n    Del(s);\n  }\n  Free(s);\n  Free(d);\n}']
    for i, (name, _) in enumerate(steps):
        prog = "Need" if name in ("Open", "Taken", "Changed", "Behind") else name
        if name == "Changed":
            out.append('FileWrite("::/Programs/Need/Part.HC","//changed\\n;\\n",12);')
        if name == "Open":  # A rule for the firewall: a yes alone doesn't go through it
            out.append('U8 *fr=FileRead("::/etc/Firewall.TXT"),*fn=MStrPrint("%s\\nallow tcp 10.0.2.2 @PORT@ Test\\n",fr);'
                       'FileWrite("::/etc/Firewall.TXT",fn,StrLen(fn));FwLoad;')
        if name == "Behind":
            out.append('User; Sleep(1500);')
        if name == "Folder":
            out.append('WinToTop(Fs);Sleep(500);')
        out.append(f'DocClear;FileWrite("::/Home/OUT/{i}-start.TXT","x",1);')
        files = [prog]
        if name in SPECIAL or name.startswith("Ask"):
            files = [f"Home-Ask-{n}.HC" for n in {"Both": ("AskOne", "AskOther")}.get(name, ("AskOne" if name in ("Kill", "NoWindow", "Names") else name,))]
            if name != "AskOne" or i == 0:
                out.append('WinToTop(Fs);Sleep(500);')
            if name == "AskPart":
                files = [name]
            out.append(SPECIAL.get(name, 'R3App("C:/Programs/AskPart/Run.HC");' if name == "AskPart" else f'R3App("C:/Home/Ask/{name}.HC");'))
        elif name == "Page":
            out.append('Copy("::/etc/allowed.txt","::/Home/OUT/BEFORE.TXT");AlwOpen(0);')
        else:
            out.append(f'R3App("::/Programs/{prog}/Run.HC");')
        out.append(f'{{CDoc *d{i}=DocPut;I64 z{i};U8 *t{i}=DocSave(d{i},&z{i});FileWrite("::/Home/OUT/{i}-screen.TXT",t{i},z{i});}}')
        out += [f'Kept({i+100*n},"{prog}","{f}");' for n, prog in enumerate(files) for f in KEEP]
        out.append(f'FileWrite("::/Home/OUT/{i}-end.TXT","x",1);')
    return "\n".join(out) + '\nFileWrite("::/Home/OUT/END.TXT","end",3);\n;\n'


def serve(server, heard):
    while True:
        try:
            c, _ = server.accept()
        except OSError:
            return
        with c:
            c.settimeout(10)
            try:
                heard.append(c.recv(100))
                c.sendall(b"hello yourself")
            except OSError:
                pass


def ask(check, kept, get, folder, at):
    """A person's own programs. at: the number of the first of these steps"""
    def rest(i, how):  # Whatever was answered
        check([kept(i, k) for k in ("write", "del", "out")] == ["1", "0", "0"] and kept(i, "over") == "mine",
              f"own program, {how}: writes into its own folder, deletes nothing")
    k = lambda f: kept(at, f)  # noqa: E731
    check([k("read"), k("sub"), k("names"), k("same"), k("up")] == ["", "", "", "0", "0"], "own program, three times no: nothing read, not asked again")
    rest(at, "no")
    k = lambda f: kept(at+1, f)  # noqa: E731
    check(k("read") == "text of e" and k("same") == "3" and k("sub") == "text of p" and k("up") == "1",
          "own program, yes: reads, one question for each folder")
    check(sorted(k("names").split("\n")) == ["", "a song (1).TXT", "sub/", "top.TXT"], "own program, yes: the names in a folder")
    rest(at+1, "yes")
    check("and in the folders you allowed" in kept(at+1, "screen") and "sees only its own folder" in kept(at, "screen"), "at the end it says where it looked")
    k = lambda f: kept(at+2, f)  # noqa: E731
    check([k("read"), k("same"), k("sub"), k("names"), k("up")] == ["", "0", "text of p", "", "1"], "own program: each folder has its own answer, and a yes ends with the run")
    check(get("Home/Ask/Beside.TXT") == "text of e" and get("Home/Ask/Two.TXT") == "text of o", "the person's files are as they were")
    k = lambda f: kept(at+3, f)  # noqa: E731
    check(k("names") == "1" and k("read") == "1", "a yes for C:/ and for C:/Home")
    check("CalicOS" in get("etc/BOOTLIST.TXT") and "Arch" not in get("etc/BOOTLIST.TXT") and not get("etc/NEXTBOOT.TXT"), "the note for another system and its list: untouched")
    check(k("evil") == "0" and k("sub") == "0", f"with it: no keys, passwords, other programs' files or deleted ones ({k('evil')}, {k('sub')})")
    check(kept(at+4, "read") == "text of p" and kept(at+4, "after") == "went on", "it waits for the answer")
    check(kept(at+5, "read") == "" and kept(at+5, "after") == "went on", "Escape is a no")
    check(kept(at+6, "names") == "began" and kept(at+6, "read") == "", "Ctrl-Alt-C at the question: nothing read")
    check(get("Home/OUT/KILL.TXT") == "1 0 0" and kept(at+7, "read") == "" and kept(at+7, "after") == "", "ended at the question: both windows are gone: " + get("Home/OUT/KILL.TXT"))
    check(kept(at+8, "read") == "text of p", "and the next one is asked")
    check(get("Home/OUT/NOWIN.TXT") == "0" and kept(at+9, "read") == "" and kept(at+9, "after") == "went on", "no window: no at once, and it goes on")
    check(get("Home/OUT/BOTH.TXT") == "0" and kept(at+110, "read") == "text of c" and kept(at+10, "read") == "" and kept(at+10, "after") == "went on",
          "two at the same time: one after another, each its own answer")
    check(kept(at+11, "got") == "loaded" and kept(at+11, "read") == "" and kept(at+11, "after") == "went on", "with a source from elsewhere: no question, and no")
    shown, dd = get("Home/OUT/NAMES.TXT"), "C:/Home/Ask/" + ODD.replace("$", "$$")
    check(shown.count(dd + "$FG$") == 1 and shown.count(dd + ".HC$FG$") == 1, "names that look like commands are only names: " + repr(shown[:160]))
    check("got text of c" in kept(at+12, "screen"), "and such a folder can be read")


def main():
    image = Path(sys.argv[1]).resolve()
    only = "ask" in sys.argv[2:]
    steps = ASK_STEPS if only else STEPS + ASK_STEPS
    folder = ROOT / "build/allow"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    server, heard = socket.create_server(("127.0.0.1", 0)), []
    port = server.getsockname()[1]
    threading.Thread(target=serve, args=(server, heard), daemon=True).start()
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/{f}", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    for name in ("NoNeed", "Wrong", "Again", "Need", "Folder", "Evil"):
        text = (SOURCES / f"{name}.HC").read_text().replace("PORT", str(port))
        sv.run("mmd", "-i", c, f"::/Programs/{name}")
        put(f"Programs/{name}/Run.HC", ('#include "Part"\n' + text if name == "Need" else text).encode())
    for d in ("Home/Music", "Home/Music/sub", "Home/Musical", "Backup-28Dec", "Backup-28Dec/etc"):
        sv.run("mmd", "-i", c, "::/" + d)
    for f in ("Home/Music/a song (1)", "Home/Music/sub/b", "Home/Music/top", "Home/Musical/c", "Backup-28Dec/etc/x"):
        put(f + ".TXT", b"text of " + f[-1].encode())
    for d in ("Home/Ask", "Home/Ask/In", "Home/ssh", "Home/Ring3", "Home/Ring3/Files", "Home/Ring3/Files/Other",
              "Home/AskPart", "Programs/AskPart", "RecycleBin", "etc", "etc/ssh", "Logs"):
        sv.run("mmd", "-i", c, "::/" + d, ok=False)
    for f in ("Home/Ask/Beside", "Home/Ask/Two", "Home/Ask/In/deep"):
        put(f + ".TXT", b"text of " + f[-1].encode())
    for d in ("etc", "etc/ssh", "Home/ssh", "RecycleBin", "Home/Ring3/Files/Other", "Logs"):
        put(d + "/Secret.TXT", b"secret")
    put("Home/Keys.HC", b"secret")
    put("Home/Keys.TXT", b"secret")
    put("Home/AskPart/Strange.HC", b"I64 strange_x=5;\n;\n")
    sv.run("mmd", "-i", c, "::/Home/Ask/" + ODD)
    put(f"Home/Ask/{ODD}/c.TXT", b"text of c")
    put(f"Home/Ask/{ODD}.HC", b'U8 *st=FileRead("' + ODD.replace("$", "$$").encode() + b'/c.TXT");\n"got %s\\n",st;\n')
    for name in ("Ask", "AskEvil", "AskOne", "AskOther"):
        put(f"Home/Ask/{name}.HC", (SOURCES / f"{name}.HC").read_bytes())
    put("Programs/AskPart/Run.HC", (SOURCES / "AskPart.HC").read_bytes())
    put("Programs/Need/Part.HC", b"//one part\n;\n")
    put("Home/G.HC", guest(steps).replace("@PORT@", str(port)).encode())
    put("System/StartUp/Once.HC", once.replace(HOOK, b'User("#include \\"::/Home/G\\";\\n");\n' + HOOK))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "v.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "1024",
         "-nic", "user,model=e1000", "-display", "none", "-monitor", "stdio",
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
    try:
        for i, (name, answers) in enumerate(steps):
            if not wait(60, lambda: get(f"Home/OUT/{i}-start.TXT")):
                break
            for n, answer in enumerate(answers):
                wait(2.5)
                say(f"screendump {folder}/{i}-{name}-{n}.ppm")
                for key in ANSWER[answer]:
                    if key == "wait":
                        wait(1.5)
                        say(f"screendump {folder}/{i}-{name}-{n}{key}{time.time():.0f}.ppm")
                    else:
                        say("sendkey " + key)
                    time.sleep(.3)
            if not wait(25, lambda: get(f"Home/OUT/{i}-end.TXT")):
                say(f"screendump {folder}/{i}-{name}-stuck.ppm")
                wait(1)
                break
    finally:
        vm.kill()
        vm.wait()
        server.close()
    failed = 0

    def check(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)
        if not ok and "own program" in what:
            print("      ", {(i, f): kept(i, f) for i in range(len(steps)) for f in KEEP if steps[i][0] == "Ask" and kept(i, f)})
    kept = lambda i, f: get(f"Home/OUT/{i}-{f}.TXT")  # noqa: E731
    check(bool(get("Home/OUT/END.TXT")), "finished")
    if not only:
        check(kept(0, "connect") == "-13", "a program that doesn't say it needs the network gets no")
        check("no such thing to need" in kept(1, "screen"), "an unknown need doesn't compile")
        check(kept(2, "got") == "0" and not (folder / "2-Again-3.ppm").exists(), "three times no: not asked again")
        check(kept(3, "connect") == "-13", "no")
        check(kept(4, "connect") == "-1" and "firewall" in kept(4, "why"), "once, without a firewall rule: " + kept(4, "why"))
        for i, how in ((5, "once"), (6, "always"), (7, "always, the next time")):
            check(kept(i, "reply") == "hello yourself" and kept(i, "after") == "0", f"{how}: it talks to the server")
            check(kept(i, "other") == "-1" and kept(i, "kernel") == "-14", f"{how}: only its own connection and memory")
        check("network" not in get("etc/allowed.txt"), "the page takes a yes back")
        check(kept(9, "connect") == "-13", "taken back: asked again")
        check(kept(10, "connect") == "-13", "a changed file it includes: asked again")
        check(kept(11, "connect") == "-13", "not in front: no")
        check(kept(12, "read") == "" and kept(12, "names") == "", "a folder, no: nothing read")
        for i, how in ((13, "always"), (14, "always, the next time")):
            check(kept(i, "read") == "text of )" and kept(i, "sub") == "text of b", f"a folder, {how}: read")
            check(sorted(kept(i, "names").split("\n")) == ["", "a song (1).TXT", "sub/", "top.TXT"], f"a folder, {how}: its names")
            check([kept(i, k) for k in ("write", "over", "del", "beside", "out", "up")] == ["0"]*6,
                  f"a folder, {how}: no writing, no deleting, nothing beside or above it")
        check(get("Home/Music/sub/b.TXT") == "text of b", "the person's file is as it was")
        check(kept(15, "evil") == "0", "the system's folders, Home itself and Ring3 can't be asked for")
        allowed = get("Home/OUT/BEFORE.TXT")
        check(allowed.count("\n") == 1 and allowed.startswith("network ") and allowed.rstrip().endswith("Need"),
              "one line in the list: " + allowed.strip())
        check(heard == [b"hello\n"]*3, f"the server heard {len(heard)} programs")
    ask(check, kept, get, folder, 0 if only else len(STEPS))
    for i, (name, _) in enumerate(steps):
        (folder / f"{i}-{name}.txt").write_text(kept(i, "screen"))
    print("     list: " + get("etc/allowed.txt").strip())
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

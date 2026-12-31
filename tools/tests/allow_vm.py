#!/usr/bin/env python3
"""What programs in ring 3 may do: python3 tools/tests/allow_vm.py IMAGE
Programs ask for the network in QEMU, and keys answer the question. About 90 s; pictures in build/allow.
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
        "out", "up", "evil")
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
    ("Folder", ["no"]), ("Folder", ["always"]), ("Folder", []),
    ("Evil", []),
]
ANSWER = {"no": ["ret"], "once": ["right", "ret"], "always": ["right", "right", "ret"],
          "page": ["down", "ret", "wait", "ret", "wait", "esc"]}


def guest():
    out = ["Sleep(8000);", "WinToTop(Fs);", 'DirMk("::/Home/OUT");',
           'U0 Kept(I64 n,U8 *p,U8 *f)\n{\n  U8 *s=MStrPrint("~/Ring3/Files/%s/%s.TXT",p,f),*d=MStrPrint("::/Home/OUT/%d-%s.TXT",n,f);\n'
           '  if (FileFind(s)) {\n    Copy(s,d);\n    Del(s);\n  }\n  Free(s);\n  Free(d);\n}']
    for i, (name, _) in enumerate(STEPS):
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
        if name == "Page":
            out.append('Copy("::/etc/allowed.txt","::/Home/OUT/BEFORE.TXT");AlwOpen(0);')
        else:
            out.append(f'R3App("::/Programs/{prog}/Run.HC");')
        out.append(f'{{CDoc *d{i}=DocPut;I64 z{i};U8 *t{i}=DocSave(d{i},&z{i});FileWrite("::/Home/OUT/{i}-screen.TXT",t{i},z{i});}}')
        out += [f'Kept({i},"{prog}","{f}");' for f in KEEP]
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


def main():
    image = Path(sys.argv[1]).resolve()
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
    put("Programs/Need/Part.HC", b"//one part\n;\n")
    put("Home/G.HC", guest().replace("@PORT@", str(port)).encode())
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
        for i, (name, answers) in enumerate(STEPS):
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
            if not wait(12, lambda: get(f"Home/OUT/{i}-end.TXT")):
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
    kept = lambda i, f: get(f"Home/OUT/{i}-{f}.TXT")  # noqa: E731
    check(bool(get("Home/OUT/END.TXT")), "finished")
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
    for i, (name, _) in enumerate(STEPS):
        (folder / f"{i}-{name}.txt").write_text(kept(i, "screen"))
    print("     list: " + get("etc/allowed.txt").strip())
    print(f"{failed} failed" if failed else "all passed", "- pictures in", folder)
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

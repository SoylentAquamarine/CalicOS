#!/usr/bin/env python3
"""Calico C programs in ring 3: python3 -B tools/tests/ring3_vm.py build/calicos-REV.raw [--lib] [--keep]

Compiles tools/tests/ring3/*.HC in CalicOS, runs each in ring 3 and compares its output and result; then the tests in
machine code (R3TestEvery). Half a minute. --lib: src/System/Ring3 from this checkout instead of the image's.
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

AFTER = b"    //USB hot-plug"
# name: what R3Wait gives, text that must be in the output, text that must not
CASES = {
    "Basic": (0, "end", "BAD"),
    "Peek": (-1, "before", "after"),
    "Loop": (-2, "loop", "BAD"),
    "Absent": (-5, "DocSave", "after"),
    "Absent2": (-5, "EdLite", "after"),
    "Throw": (1, "Oops", "after"),
    "Values": (0, "end", "BAD"),
    "Tasks": (0, "end", "BAD"),
    "Window": (0, "end", "BAD"),
    "Files": (0, "end", "BAD"),
    "Numbers": (0, "end", "BAD"),
    "Sums": (0, "end", "BAD"),
    "Log": (0, "end", "BAD"),
    # these must not compile: the compiler is in ring 0
    "Exe": (-99, "can't have #exe", "result 0"),
    "Steal": (-99, "only include sources in its own folder", "result 0"),
    "Steal2": (-99, "only include sources in its own folder", "result 0"),
    "Steal3": (-99, "can't take in a binary file", "result 0"),
    "DocCmd": (-99, "a document command it can't have", "result 0"),
    "DocCmd2": (-99, "a document command it can't have", "result 0"),
    "Many": (0, "end 4000", "BAD"),     # written below: more names than the table in Cmp once had room for
    "End": (0, "end", "BAD"),            # its last letter is the ; of a value that is worked out when it starts
    "EndInc": (0, "end last", "BAD"),
    "Line1": (-99, "ERROR", "result 0"),    # an error in the last line, without and with an Enter behind it
    "Line2": (-99, "ERROR", "result 0"),
    "RegOld": (0, "x$y z$ 7", "BAD"),      # a setting as an older build wrote it, see below
    "DocReg": (-99, "a document command it can't have", "result 0"),
    "ConstCall": (-99, "Only a constant can be here", "result 0"),
    "ConstRead": (-99, "Only a constant can be here", "result 0"),
    "ConstAsm": (-99, "Only a constant can be here", "result 0"),
    "ConstDiv": (-99, "Only a constant can be here", "result 0"),
    "ConstZero": (-99, "Only a constant can be here", "result 0"),
}
RUN = '''CTask *r3_no;
U0 R3No(CTask *t)
{
  while (TRUE) {
    if (t->popup_task && TaskValidate(t->popup_task)) TaskMsg(t->popup_task,0,MSG_KEY_DOWN,CH_ESC,SC_ESC,0);
    else if (t!=sys_focus_task) WinToTop(t);	//A question waits until its window is in front
    Sleep(300);
  }
}
U0 R3One(U8 *n)
{
  U8 src[STR_LEN],out[STR_LEN],bin[STR_LEN],*b,*txt=NULL;
  CR3Proc *p;
  I64 size,res=-99;
  StrPrint(src,"::/Home/R3/%s.HC",n);
  StrPrint(out,"::/Home/R3/%s",n);
  StrPrint(bin,"::/Home/R3/%s.BIN.Z",n);
  DocClear;
  if (!StrCmp(n,"Window") || !StrCmp(n,"Files"))	//In a window of the system
  {//Files that are there, elsewhere: nobody is here to answer, so the answer is no
    r3_no=Spawn(&R3No,Fs,"R3No");
    res=R3App(src);
    Kill(r3_no);
  } else if (!R3Make(src,out)) {
    if (b=FileRead(bin,&size)) {
      StrPrint(src,"::/Home/R3/%s.RAW",n);
      FileWrite(src,b,size);
      Free(b);
    }
    if (p=R3SpawnFile(bin,n)) {
      if (!StrCmp(n,"Loop")) {
	Sleep(300);
	R3Stop(p);
      }
      for (size=0;size<500 && !p->done;size++) Sleep(10);
      txt=MStrPrint("fault %d at %X, address %X\\n%s",p->fvec,p->frip,p->cr2,p->out);
      if (!p->done) R3Stop(p);
      res=R3Wait(p,2000,FALSE);
    }
  }
  if (!txt) {
    b=DocSave(DocPut);
    txt=MStrPrint("not started\\n%s",b);
    Free(b);
  }
  b=MStrPrint("result %d\\n%s",res,txt);
  StrPrint(src,"::/Home/R3/%s.TXT",n);
  FileWrite(src,b,StrLen(b));
  Free(txt);
  Free(b);
}
'''


def put_cases(c):
    """The programs of CASES and what they need, on the image c, in C:/Home/R3, which is there. vbox_vm.py uses it too."""
    for n in CASES:
        if n != "Many":
            sv.run("mcopy", "-o", "-i", c, str(ROOT / f"tools/tests/ring3/{n}.HC"), "::/Home/R3/")
    for d in ("", "/Reg", "/Reg/Home-R3-RegOld.HC"):
        sv.run("mmd", "-i", c, "::/Home/Ring3" + d, ok=False)
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/Ring3/Reg/Home-R3-RegOld.HC/Test-Old.TXT", data=b'U8 *ro="x$y z$$";I64 rn=7;\n')
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/Ring3/Toggle.DD",
           data=b'$MU,"x",LE=FileWrite("::/Home/R3/RING0.TXT","ran",3)$\n')
    sv.run("mcopy", "-o", "-i", c, str(ROOT / "tools/tests/ring3/End0.HC"), "::/Home/R3/")
    names = "".join(f"I64 Fn{i}{'x' * 120}() {{return {i};}}\n" for i in range(4001))
    names += f'"end %d\\n",Fn4000{"x" * 120}();\n;\n'
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/R3/Many.HC", data=names.encode())


def main():
    args = [a for a in sys.argv[1:] if a[0] != "-"]
    folder = ROOT / "build/ring3"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(Path(args[0]).resolve(), raw)
    c = f"{raw}@@{sv.C*512}"
    sv.run("mmd", "-i", c, "::/Home/R3")
    sv.run("mmd", "-i", c, "::/etc/ssh", ok=False)       # Files.HC tries to read it
    sv.run("mcopy", "-o", "-i", c, "-", "::/etc/ssh/UserKey.TXT", data=b"SECRET")
    put_cases(c)
    if "--lib" in sys.argv:
        for f in (ROOT / "src/System/Ring3").glob("*.HC"):
            sv.run("mdel", "-i", c, f"::/System/Ring3/{f.name}.Z", ok=False)
            sv.run("mcopy", "-o", "-i", c, str(f), "::/System/Ring3/")
    run = RUN + "".join(f'R3One("{n}");\n' for n in CASES)
    run += ('U8 *r3_n1=R3ProgName("C:/Games/X-Y/Run.HC"),*r3_n2=R3ProgName("C:/Games/X/Y.HC"),*r3_n3=R3ProgName("A:/Games/X-Y/Run");\n'
            'if (!StrCmp(r3_n1,"Games-X#2DY") && !StrCmp(r3_n2,"Games-X-Y.HC") && !StrCmp(r3_n3,"#A-Games-X#2DY") && FileNameChk(r3_n1) &&\n'
            '      FileNameChk(r3_n3)) FileWrite("::/Home/R3/NAMES.TXT","yes",3);\n')
    run += ('r3_n1=R3FilesDir("C:/Documents/My programs/A long name (1).HC");\nr3_n2=R3FilesDir("C:/documents/my programs/a long name (1).hc");\n'
            'r3_n3=R3FilesDir("C:/Documents/My programs/A long name (2).HC");\n'
            'if (FileNameChk(StrLastOcc(r3_n1,"/")+1) && !StrICmp(r3_n1,r3_n2) && StrICmp(r3_n1,r3_n3)) FileWrite("::/Home/R3/LONG.TXT","yes",3);\n')
    run += ('CDoc *r3_doc=DocRead("~/Ring3/Files/Home-R3-Files.HC/Evil.DD");\n'
            'if (r3_doc->flags&DOCF_PLAIN_TEXT && r3_doc->head.next!=r3_doc && ProgWalled("~/Ring3/Files/X/Y.HC") && !ProgWalled("~/Y.HC")) FileWrite("::/Home/R3/PLAIN.TXT","yes",3);\n')
    run += 'r3_doc=DocRead("~/Ring3/Toggle.DD");\nDocFlagsToggle(r3_doc,DOCF_PLAIN_TEXT);\n'      # Ctrl-T: as a document, and still nothing of it runs
    # AMD's sysret takes the privilege bits of SS from STAR. Intel's and QEMU's set them, so no program can show it here
    run += ('I64 (*r3_rd)(I64 msr)=HashFind("_R3_RDMSR",adam_task->hash_table,HTT_EXPORT_SYS_SYM)(CHashExport *)->val;\n'
            'U8 *r3_star=MStrPrint("%X",(*r3_rd)(0xC0000081)>>48);\nFileWrite("::/Home/R3/STAR.TXT",r3_star,StrLen(r3_star));\n')
    # the same file for ring 0: as a module, then at once
    run += ('I64 r3_e=Cmp("::/Home/R3/End0.HC",,"::/Home/R3/End0");\nExeFile("::/Home/R3/End0");\n'
            'if (!r3_e && !StrCmp(ew,"last")) FileWrite("::/Home/R3/END0.TXT","yes",3);\n')
    run += 'FileWrite("::/Home/R3/DONE1.TXT","done",4);\n#include "::/System/Ring3/R3Test"\nR3TestEvery;\n'
    run += 'U8 *r3_txt=DocSave(DocPut);\nFileWrite("::/Home/R3/OLD.TXT",r3_txt,StrLen(r3_txt));\n'
    run += 'FileWrite("::/Home/R3/DONE.TXT","done",4);\n;\n'
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/R3/Run.HC", data=run.encode())
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/R3/Run\\";\\n");\n' + AFTER))
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "ide-hd,drive=d,bus=ide.0"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
    done = False
    try:
        end = time.time() + 75
        while time.time() < end and not done and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            done = sv.run("mtype", "-i", c, "::/Home/R3/DONE.TXT", ok=False) == b"done"
        if not done:
            vm.stdin.write(f"screendump {folder}/end.ppm\n".encode())
            vm.stdin.flush()
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    bad = 0

    def say(ok, text):
        nonlocal bad
        bad += not ok
        print("ok  " if ok else "FAIL", text)

    for n, (want, there, gone) in CASES.items():
        out = sv.run("mtype", "-i", c, f"::/Home/R3/{n}.TXT", ok=False).decode("latin-1")
        (folder / f"{n}.TXT").write_text(out)
        data = sv.run("mtype", "-i", c, f"::/Home/R3/{n}.RAW", ok=False)
        (folder / f"{n}.img").write_bytes(data[32:])  # objdump -D -b binary -m i386:x86-64
        ok = out.startswith(f"result {want}\n") and there in out and gone not in out
        say(ok, f"{n}: {' / '.join(out.split(chr(10))[:2])}")
        if not ok:
            print("     " + out.replace("\n", "\n     "))
    say(sv.run("mtype", "-i", c, "::/Home/R3/RING0.TXT", ok=False) == b"", "nothing of a program ran in the compiler")
    say(sv.run("mtype", "-i", c, "::/Home/R3/PLAIN.TXT", ok=False) == b"yes", "a program's file opens as plain text")
    say(sv.run("mtype", "-i", c, "::/Home/R3/NAMES.TXT", ok=False) == b"yes", "every program has a name of its own")
    say(sv.run("mtype", "-i", c, "::/Home/R3/LONG.TXT", ok=False) == b"yes", "a program with a long path has a folder of its own too")
    say(sv.run("mtype", "-i", c, "::/Home/R3/END0.TXT", ok=False) == b"yes", "ring 0 compiles a file that ends with its last ;")
    lines = [re.findall(r"Line\d\.HC(?:\.Z)?,(\d+)", (folder / f"Line{i}.TXT").read_text()) for i in (1, 2)]
    say(lines[0] and lines[0] == lines[1], f"an error in the last line has the same number with and without an Enter: {lines}")
    star = sv.run("mtype", "-i", c, "::/Home/R3/STAR.TXT", ok=False).decode()
    say(star == "6B", f"sysret's selectors say ring 3, for AMD: {star}")
    there = sv.run("mdir", "-b", "-/", "-i", c, "::/Home/Ring3", ok=False).decode()
    say("Files/Home-R3-Files.HC/one/two/b.DATA" in there and "k.DATA" not in there, "its files are in its own folder")
    old = sv.run("mtype", "-i", c, "::/Home/R3/OLD.TXT", ok=False).decode("latin-1")
    (folder / "OLD.TXT").write_text(old)
    say(done and "every test done" in old and "FAIL" not in old, f"machine code: {len(re.findall(' ok ', old))} tests")
    print(f"{bad} failed, see {folder}" if bad else "all passed")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()

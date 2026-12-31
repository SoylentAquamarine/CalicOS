#!/usr/bin/env python3
"""Documents: python3 tools/tests/doc_vm.py IMAGE
Opens documents that hide code in their commands, in QEMU: none may run. Then every document and source of the
system: none of their commands may be refused. About 40 s, or longer with many files.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
RUN = 'FileWrite("::/Home/RAN.TXT","ran",3)'
BAD = {
    "Value": f'$TX,"x",LE={RUN}$',
    "First": f'$ID,{RUN}$',
    "Exe": f'$TX,"x"#exe {{{RUN};}}$',
    "Exe2": f'$#exe {{{RUN};}}TX,"x"$',
    "Length": f'$TX,"x",LEN={RUN}$',
    "Hidden": f'$TX,"x\\"",LE={RUN}$',
    "Second": f'$TX,"a",A="b",LE=1+{RUN}$',
    "Data": '$DA,RT=I64,D=0x100000,A="%d"$',
    "Name": '$TX,"x",LE=adam_task$',
}
GUEST = r'''
I64 DocErrs(CDoc *d)
{
  CDocEntry *e;
  I64 n=0;
  for (e=d->head.next;e!=d;e=e->next)
    if (e->type_u8==DOCT_ERROR) n++;
  return n;
}
I64 dt_files=0;
U0 DocTree(CDirEntry *de,CDoc *out)
{
  CDoc *d;
  I64 n;
  for (;de;de=de->next)
    if (de->attr&RS_ATTR_DIR) DocTree(de->sub,out);
    else if (FilesFindMatch(de->full_name,"*.DD*;*.HC*;*.HH*")) {
      d=DocRead(de->full_name);
      dt_files++;
      if (n=DocErrs(d)) DocPrint(out,"refused %d in %s\n",n,de->full_name);
      DocDel(d);
    }
}
U0 DocTest()
{
  CDirEntry *de=FilesFind("::/Home/D/*.DD"),*e;
  CDoc *out=DocNew("::/Home/OUT.TXT"),*d;
  for (e=de;e;e=e->next) {
    d=DocRead(e->full_name);
    DocPrint(out,"bad %s %d\n",e->name,DocErrs(d));
    DocDel(d);
  }
  DirTreeDel(de);
  d=DocNew;	//What the system prints itself may use names
  DocPrint(d,"$$MU,\"x\",LE=DOCM_CANCEL$$");
  DocPrint(out,"own %d\n",DocErrs(d));
  DocDel(d);
  de=FilesFind("::/System/*",FUF_RECURSE);  DocTree(de,out); DirTreeDel(de);
  de=FilesFind("::/Programs/*",FUF_RECURSE);DocTree(de,out); DirTreeDel(de);
  de=FilesFind("::/Games/*",FUF_RECURSE);   DocTree(de,out); DirTreeDel(de);
  de=FilesFind("::/*.*");                   DocTree(de,out); DirTreeDel(de);
  DocPrint(out,"files %d\n",dt_files);
  DocWrite(out);
  DocDel(out);
  FileWrite("::/Home/END.TXT","end",3);
}
Sleep(3000);
DocTest;
;
'''


def main():
    image = Path(sys.argv[1]).resolve()
    folder = ROOT / "build/doc"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "d.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    get = lambda f: sv.run("mtype", "-i", c, f"::/Home/{f}.TXT", ok=False).decode("latin-1")  # noqa: E731
    put = lambda f, data: sv.run("mcopy", "-o", "-i", c, "-", "::/" + f, data=data)  # noqa: E731
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(HOOK) == 1
    sv.run("mmd", "-i", c, "::/Home/D")
    for name, text in BAD.items():
        put(f"Home/D/{name}.DD", text.encode())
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
    try:
        end = time.time() + 400
        while time.time() < end and not get("END"):
            for _ in range(4):  # QEMU on this PC misses finished disk reads unless it is spoken to
                vm.stdin.write(b"info status\n")
                vm.stdin.flush()
                time.sleep(.25)
    finally:
        vm.kill()
        vm.wait()
    out, failed = get("OUT"), 0
    (folder / "out.txt").write_text(out)

    def say(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what)
    say(bool(get("END")), "finished")
    say(not get("RAN"), "no code in a document ran")
    for name in BAD:
        say(f"bad {name}.DD 1" in out, f"{name}: refused")
    say("own 0" in out, "the system's own menus may use names")
    refused = [line for line in out.splitlines() if line.startswith("refused")]
    files = [line for line in out.splitlines() if line.startswith("files")]
    say(bool(files) and int(files[0].split()[1]) > 500 and not refused, f"{' '.join(files)}, refused in {len(refused)}")
    print("\n".join(refused[:30]))
    print(f"{failed} failed" if failed else "all passed")
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

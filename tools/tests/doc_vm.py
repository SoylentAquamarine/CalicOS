#!/usr/bin/env python3
"""Documents: python3 tools/tests/doc_vm.py IMAGE [names]
Opens documents that hide code in their commands, in QEMU: none may run. Then every document and source of the
system: none of their commands may be refused. Then names from disks that hold such commands, in lists, prompts
and the file manager, and links to an address: nothing may run, and everything must still open. About 60 s.
"""
import os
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
DIRS = ["$x$ID,NmF()$", "$#exe{NmF()}$", "$ID,NmF()$", "a$b", "two$$", "it's (x) [y] {z}, 50% & #1", "Größe ä",
        "plain folder"]
FILES = ["$y$ID,NmF()$.HC", "$ID,NmF()$.HC", "c$d.HC", "it's (x) [y] {z}, 5% & #1.HC", "Übung ß.HC", "plain.HC"]
LINKS = {"Call": "AD:NmF()", "Call2": "AD:NmF(),64", "Sum": "AD:1+NmF()", "Name": "AD:NmF", "Exe": "AD:#exe {NmF();}"}
# In the system's own task, so that every window knows NmF
ADAM = r'''
public I64 nm_ran=0,nm_ok=0;
public U8 nm_st[512];
public I64 NmF()
{
  nm_ran++;
  return 0;
}
public I64 NMF()
{
  nm_ran++;
  return 0;
}
public CDocEntry *NmFind(CDoc *d,U8 *tag)
{
  CDocEntry *e=d->head.last;
  while (e!=d && !(e->tag && e->de_flags&(DOCEF_LEFT_MACRO|DOCEF_LINK) && !StrCmp(e->tag,tag)))
    e=e->last;
  if (e==d) return NULL;
  return e;
}
public U0 NmClick()
{//A click on what is called nm_st, in the window's own task
  CDoc *d=DocPut;
  CDocEntry *e=NmFind(d,nm_st);
  if (e) {
    d->cmd_U8=CH_SPACE;
    DocEntryRun(d,e,TRUE);	//TRUE: what a click does once GetStr has seen it
    DocUnlock(d);
  }
}
public U0 NmLink()
{//A click on the link in the document nm_st
  CDoc *d=DocRead(nm_st);
  CDocEntry *e=NmFind(d,"x");
  if (e) {
    d->cmd_U8=CH_SPACE;
    DocEntryRun(d,e,TRUE);	//TRUE: what a click does once GetStr has seen it
    DocUnlock(d);
  }
}
'''
NAMES = r'''
Adam("#include \"::/Home/Adam\";");
CDoc *nm_out=DocNew("::/Home/OUT2.TXT");
U0 NmSay(Bool ok,U8 *what,U8 *name="")
{
  if (ok) DocPrint(nm_out,"ok %s %Q\n",what,name);
  else DocPrint(nm_out,"no %s %Q\n",what,name);
  DocWrite(nm_out);
}
U0 NmRan(U8 *what,U8 *name="")
{//Nothing may have run since the last time
  Sleep(300);
  NmSay(!nm_ran,what,name);
  nm_ran=0;
}
U0 NmPoke(CBlkDev *bd,U8 *old,U8 *new)
{//A name that only another system could have written
  U8 *p=bd->RAM_dsk,*end=p+(bd->max_blk+1)*BLK_SIZE-CDIR_FILENAME_LEN;
  I64 n=StrLen(old)+1;
  while (p<end) {
    if (!MemCmp(p,old,n)) StrCpy(p,new);
    p++;
  }
}
U0 NmDirs(CTask *w,U8 *top,Bool open=TRUE)
{//Each folder in top: list it, click it, be there
  U8 *mask=MStrPrint("%s/*",top);
  CDirEntry *de=FilesFind(mask,FUF_JUST_DIRS),*e;
  I64 i;
  for (e=de;e;e=e->next)
    if (*e->name!='.') {
      XTalkWait(w,"Cd(\"%s\");Dir;\n",top);
      NmRan("list",e->name);
      StrCpy(nm_st,e->name);
      NmSay(NmFind(DocPut(w),nm_st)!=NULL,"is a button",e->name);
      XTalkWait(w,"NmClick;\n");
      NmRan("click and prompt",e->name);
      if (open) {
	for (i=0;i<20 && StrCmp(w->cur_dir,e->full_name+2);i++) Sleep(100);
	NmSay(!StrCmp(w->cur_dir,e->full_name+2),"opens",e->name);
	if (i==20) DocPrint(nm_out,"is in %Q\n",w->cur_dir);
      }
    }
  DirTreeDel(de);
  Free(mask);
}
I64 NmDoc(CDoc *d,CDirEntry *de)
{//How many entries of a file manager's page have the right name
  I64 n=0;
  CDocEntry *e;
  for (;de;de=de->next) {
    for (e=d->head.next;e!=d;e=e->next)
      if (e->user_data==de && e->tag && StrFind(de->name,e->tag)) n++;
    if (de->sub) n+=NmDoc(d,de->sub);
  }
  return n;
}
U0 NmLinkTo(U8 *link,U8 *file)
{
  U8 *st=DocLinkFile(link);
  NmSay(st && StrFind(file,st),"address link",link);
  Free(st);
}
U0 NmRedSea(CTask *w)
{//RedSea lets every letter through: quotation marks and "\\" too
  CBlkDev *bd;
  CDirEntry *de,*e;
  I64 n;
  if (Let2Drv('B',FALSE)) bd=Let2Drv('B')->bd;
  else {
    bd=BlkDevNextFreeSlot('B',BDT_RAM);
    bd->max_blk=8191;
    bd->drv_offset=128;
    BlkDevAdd(bd,,FALSE,FALSE);
  }
  NmSay(TRUE,"RAM drive");
  DirMk("B:/N");
  DirMk("B:/N/QDIR1");
  DirMk("B:/N/QDIR2");
  FileWrite("B:/N/QFILE1","x",1);
  NmSay(TRUE,"RAM files");
  NmPoke(bd,"QDIR1","q\",LE=NmF(),A=\"");
  NmPoke(bd,"QDIR2","r\\\");NmF;(\\\"");
  NmPoke(bd,"QFILE1","f\",LE=NmF(),T=\"");
  de=FilesFind("B:/N/*");
  n=0;
  for (e=de;e;e=e->next) if (StrOcc(e->name,'"')) n++;
  DirTreeDel(de);
  NmSay(n==3,"names with quotation marks are there");
  NmDirs(w,"B:/N",FALSE);	//FileNameChk refuses them: they never opened
}
U0 NmTest()
{
  CTask *w=User,*w2;
  CDirEntry *de,*e;
  CDoc *d;
  CDocEntry *l;
  U8 *st,*st2,buf[STR_LEN];
  I64 i,n;
  NmDirs(w,"C:/Home/N");

  XTalkWait(w,"Cd(\"C:/Home/N\");Dir;\n");
  de=FilesFind("C:/Home/N/*",FUF_JUST_FILES);
  for (e=de;e;e=e->next) {
    st=NULL;
    if (l=NmFind(DocPut(w),e->name)) {
      st2=DocEntryLink(DocPut(w),l);
      st=DocLinkFile(st2);
      Free(st2);
    }
    NmSay(st && !StrCmp(st,e->full_name),"link leads to",e->name);
    Free(st);
    StrCpy(nm_st,e->full_name);
    nm_ok=0;
    st=R3FilesDir(nm_st);	//It runs in ring 3 and can write only in this folder
    st2=MStrPrint("%s/RAN.TXT",st);
    w2=User("PopUpFile(nm_st);\n");
    for (i=0;i<50 && !nm_ok;i++) {
      Sleep(200);
      if (FileFind(st2)) nm_ok=1;
    }
    Free(st);
    Free(st2);
    NmSay(nm_ok==1,"F5 runs",e->name);
    NmRan("F5",e->name);
    if (TaskValidate(w2) && w2->popup_task) Kill(w2->popup_task);
    Kill(w2);
  }
  DirTreeDel(de);

  n=0;
  de=FilesFind("C:/Home/N/*",FUF_RECURSE);
  for (e=de;e;e=e->next) n++;
  d=DocNew;
  DirFileDoc(d,de);
  i=NmDoc(d,de);
  NmRan("file manager's page");
  NmSay(i==n && n>10,"file manager's names");
  DocDel(d);
  DirTreeDel(de);
  w2=User("Cd(\"C:/Home/N\");FileMgr;\n");
  Sleep(3000);
  NmRan("file manager");
  Kill(w2);
  w2=User("LineRep(\"C:/Home/N/*\");SizeRep(\"C:/Home/N/*\");NewFiles(\"C:/Home/N/*\");\n");
  Sleep(1500);
  NmRan("reports of files");
  Kill(w2);

  XTalkWait(w,"DrvRep;DiskRep;\n");	//C's label is a command too
  NmRan("label");
  XTalkWait(w,"Cd(\"C:/Home/$$$$ID,NmF()$$$$/no\");FileRead(\"C:/Home/$$$$ID,NmF()$$$$\");\n");
  NmRan("errors");

  try
    NmRedSea(w);
  catch {
    Fs->catch_except=TRUE;
    DocPrint(nm_out,"no RAM drive: %c %P %P %P\n",Fs->except_ch,Fs->except_callers[0],Fs->except_callers[1],
	  Fs->except_callers[2]);
    DocWrite(nm_out);
  }

  de=FilesFind("::/Home/L/*.DD");
  for (e=de;e;e=e->next) {
    w2=User;
    StrCpy(nm_st,e->full_name);
    XTalk(w2,"NmLink;\n");
    Sleep(700);
    NmRan("address link clicked",e->name);
    Kill(w2);
  }
  DirTreeDel(de);
  NmLinkTo("AD:DocRead","/DocFile.HC");
  NmLinkTo("AD:&DocRead","/DocFile.HC");
  NmLinkTo("AD: & DocRead ,64","/DocFile.HC");
  NmLinkTo("AD:FilesFind","/System/Kernel/");
  NmLinkTo("AD:NmF","/Home/Adam.HC");
  StrPrint(buf,"AD:0x%X",&DocRead);
  NmLinkTo(buf,"/DocFile.HC");
  StrPrint(buf,"AD:%d,64",&DocRead);
  NmLinkTo(buf,"/DocFile.HC");
  NmRan("address links");
  Kill(w);
}
NmTest;
NmSay(TRUE,"end");
FileWrite("::/Home/END2.TXT","end",3);
;
'''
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
  User("#include \"::/Home/Names\";\n");
}
Sleep(3000);
DocTest;
;
'''
ONLY_NAMES = 'FileWrite("::/Home/END.TXT","end",3);User("#include \\"::/Home/Names\\";\\n");;\n'


def main():
    image = Path(sys.argv[1]).resolve()
    only = sys.argv[2:] == ["names"]  # leave out the first part
    folder = ROOT / f"build/doc-{image.stem}"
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
    put("Home/G.HC", (ONLY_NAMES if only else GUEST).encode())
    put("Home/Adam.HC", ADAM.encode())
    put("Home/Names.HC", NAMES.encode())
    sv.run("mmd", "-i", c, "::/Home/N", "::/Home/L")
    for name in DIRS:
        sv.run("mmd", "-i", c, f"::/Home/N/{name}")
    for name in FILES:
        put(f"Home/N/{name}", b'FileWrite("RAN.TXT","x",1);\n')
    for name, link in LINKS.items():
        put(f"Home/L/{name}.DD", f'$LK,"x",A="{link}"$'.encode())
    sv.run("mlabel", "-i", c, "::$ID,NMF()$")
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
        end = time.time() + int(os.environ.get("DOC_SECONDS", 400))
        while time.time() < end and not get("END2"):
            for _ in range(4):  # QEMU on this PC misses finished disk reads unless it is spoken to
                vm.stdin.write(b"info status\n")
                vm.stdin.flush()
                time.sleep(.25)
        if not get("END2"):  # what the screen says
            vm.stdin.write(f"screendump {folder}/stuck.ppm\n".encode())
            vm.stdin.flush()
            time.sleep(1)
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
    for name in () if only else BAD:
        say(f"bad {name}.DD 1" in out, f"{name}: refused")
    say(only or "own 0" in out, "the system's own menus may use names")
    refused = [line for line in out.splitlines() if line.startswith("refused")]
    files = [line for line in out.splitlines() if line.startswith("files")]
    say(only or bool(files) and int(files[0].split()[1]) > 500 and not refused, f"{' '.join(files)}, refused in {len(refused)}")
    print("\n".join(refused[:30]))
    names = get("OUT2")
    (folder / "names.txt").write_text(names)
    say(bool(get("END2")), "names: finished")
    say(names.count("ok opens ") + names.count("no opens ") == len(DIRS), "names: every folder was tried")
    say(names.count(" click and prompt ") == len(DIRS) + 2, "names: every folder was clicked")
    say(names.count(" F5 runs ") == len(FILES), "names: every file was tried")
    for line in names.splitlines():
        if line.startswith("no "):
            say(False, "names: " + line[3:])
    print(names.count("\nok ") + names.startswith("ok "), "things about names are right")
    print(f"{failed} failed" if failed else "all passed")
    return failed


if __name__ == "__main__":
    sys.exit(bool(main()))

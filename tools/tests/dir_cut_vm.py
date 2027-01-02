"""Tasks that are ended while they make, delete, rename or move something: what is left on the disk?

    dir_cut_vm.py IMAGE [fat red]

In QEMU, on a second SATA disk. Each operation is done many times, each time in a folder of its own. A hook on the
disk's transfer function marks the task as "to be ended" after its 1st transfer, then the 2nd, and so on, and gives
the scheduler 3 ms to do it. That is what Ctrl-Alt-X, the shutdown and the end of a parent do to it on a slow disk.
After each operation the disk is copied and read here: space that nobody owns, two names for the same clusters, names
that lead to free clusters, folders whose '..' is missing or leads elsewhere.
"""

from pathlib import Path
import shutil
import struct
import subprocess
import sys
import time

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv, storage_vm as st  # noqa: E402

GUEST = st.COMMON + r'''
I64 dc_n=0,dc_cut=0,dc_op=0;	//Transfers so far, the one after which the task is to be ended
U8 dc_dir[64];
Bool dc_done=FALSE;
Bool (*dc_real)(U8 *buf,I64 blk,I64 cnt,Bool wr);
Bool DcXfer(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  Bool r=(*dc_real)(buf,blk,cnt,wr);
  if (!StrCmp(Fs->task_name,"Cutter")) {
    if (++dc_n==dc_cut) {
      LBts(&Fs->task_flags,TASKf_KILL_TASK);
      Busy(3000);	//The timer's next tick ends it, if it may be ended
    }
  }
  return r;
}
U0 DcOut(U8 *fmt,...)
{
  U8 *b=StrPrintJoin(NULL,fmt,argc,argv),*p=b;
  while (*p) OutU8(0xE9,*p++);
  Free(b);
}
U8 *Dn(U8 *rest)
{
  return MStrPrint("%s/%s",dc_dir,rest);
}
U0 DcReady(I64 op)
{
  I64 i;
  DirMk(dc_dir);
  switch (op) {
    case 1:	//The folder's block is full: it has to grow
      for (i=0;i<14;i++) Put(Dn(MStrPrint("F%02d",i)),600,i);
      break;
    case 2:
      Put(Dn("A long name of a file.TXT"),5000,1);
      break;
    case 3:
      for (i=0;i<5;i++) Put(Dn(MStrPrint("Number %d of five.TXT",i)),3000,i);
      break;
    case 5: case 9:
      Put(Dn("One.TXT"),5000,1);
      break;
    case 7:
      Put(Dn("One.TXT"),5000,1);
      DirMk(Dn("Sub"));
      break;
    case 4: case 6: case 8:
      DirMk(Dn("Sub"));
      DirMk(Dn("Sub/Low"));
      Put(Dn("Sub/Low/In.TXT"),3000,2);
      Put(Dn("Sub/Two.TXT"),3000,3);
      DirMk(Dn("To"));
      break;
  }
}
U0 DcDo(I64)
{
  Silent;
  switch (dc_op) {
    case 0: case 1: DirMk(Dn("New"));		break;
    case 2: Del(Dn("A long name of a file.TXT"));	break;
    case 3: Del(Dn("*"));			break;
    case 4: DelTree(Dn("Sub"));			break;
    case 5: FileMove(Dn("One.TXT"),Dn("Another name.TXT"));	break;
    case 6: FileMove(Dn("Sub"),Dn("Another name"));	break;
    case 7: FileMove(Dn("One.TXT"),Dn("Sub/One.TXT"));	break;
    case 8: FileMove(Dn("Sub"),Dn("To/Sub"));	break;
    case 9: Touch(Dn("One.TXT"),"+H");		break;
  }
  dc_done=TRUE;
}
U0 DcSweep(U8 let,U8 *name,I64 op)
{
  I64 k,ended=0,all=0;
  CTask *t;
  CBlkDev *bd=Let2BlkDev(let);
  for (k=1;k<70;k++) {
    StrPrint(dc_dir,"%C:/%s%02d",let,name,k);
    DcReady(op);
    dc_op=op;
    dc_done=FALSE;
    dc_n=0;
    dc_cut=k;
    t=Spawn(&DcDo,NULL,"Cutter");
    while (TaskValidate(t)) Sleep(1);
    dc_cut=0;
    all++;
    if (!dc_done) ended++;
    if (dc_n<k) break;	//It was through before its turn came
  }
  DrvsFlushAll;
  DcOut("SNAP %s %d %d\n",name,all,ended);
  Sleep(4000);
}
U0 DcAll()
{
  U8 l,d=0,*names="mkdir\0mkgrow\0del\0delmany\0deltree\0rename\0rendir\0move\0movedir\0touch\0";
  I64 i;
  CBlkDev *bd;
  while (!desktop_drawn) Sleep(100);
  Sleep(2000);
  Silent;
  for (l='D';l<='Z' && !d;l++)
    if (Let2Drv(l,FALSE)) {
      if (FileFind(N(l,"@MARK@.TXT"))) d=l;
    }
  if (!d) {
    DcOut("NODISK\n");
    return;
  }
  if (@RED@) Fmt(d,TRUE,FALSE,FSt_REDSEA);
  bd=Let2BlkDev(d);
  dc_real=bd->RAM_dsk;
  bd->RAM_dsk=&DcXfer;
  for (i=0;i<10;i++)
    if (!@RED@ || i!=7 && i!=8) DcSweep(d,ListSub(i,names),i);
  bd->RAM_dsk=dc_real;
  DcOut("END\n");
}
DcAll;
'''


class Found:
    def __init__(self):
        self.owner, self.shared, self.freed, self.dots, self.size = {}, [], [], [], []
        self.lost = 0

    def own(self, block, name):
        if block in self.owner:
            self.shared.append((self.owner[block], name))
            return False
        self.owner[block] = name
        return True


def fat(data):
    """What is wrong on a FAT32 volume"""
    f = Found()
    reserved, = struct.unpack_from("<H", data, 14)
    spc, copies = data[13], data[16]
    sects, per_fat = struct.unpack_from("<II", data, 32)
    root, = struct.unpack_from("<I", data, 44)
    first = reserved + copies*per_fat
    count = (sects - first)//spc
    table = [x & 0xFFFFFFF for x in struct.unpack_from(f"<{count + 2}I", data, reserved*512)]

    def chain(c, name):
        out = []
        while 2 <= c < count + 2:
            if not table[c]:
                f.freed.append(name)
                break
            if not f.own(c, name):
                break
            out.append(c)
            c = table[c]
        return out

    def walk(c, path, parent):
        body = b"".join(data[(first + (x - 2)*spc)*512:][:spc*512] for x in chain(c, path or "/"))
        long, subs = [], []
        entries = [body[i:i + 32] for i in range(0, len(body), 32)]
        if path and (len(entries) < 2 or entries[1][:11] != b"..         "):
            f.dots.append(path + " has no '..'")
        for e in entries:
            if not e or not e[0]:
                break
            if e[0] == 0xE5:
                long = []
                continue
            if e[11] & 0x3F == 15:
                long.insert(0, (e[1:11] + e[14:26] + e[28:32]).decode("utf-16-le").split("\0")[0])
                continue
            clus = struct.unpack_from("<H", e, 26)[0] | struct.unpack_from("<H", e, 20)[0] << 16
            size, = struct.unpack_from("<I", e, 28)
            name = "".join(long) or e[:11].decode("latin-1").strip()
            long = []
            if e[:11] == b"..         ":
                if clus != (0 if parent == root else parent):
                    f.dots.append(f"{path}/.. leads to cluster {clus}, not {parent}")
            elif e[0] != 0x2E and not e[11] & 8:
                subs.append((clus, f"{path}/{name}", e[11] & 16, size))
        for clus, name, folder, size in subs:
            if folder:
                if clus in f.owner:
                    f.shared.append((f.owner[clus], name))
                else:
                    walk(clus, name, c)
            elif clus and len(chain(clus, name))*spc*512 < size and name not in f.freed and not any(name in x for x in f.shared):
                f.size.append(name)
    walk(root, "", root)
    f.lost = sum(1 for c in range(2, count + 2) if table[c] and c not in f.owner)
    return f


def red(data, at):
    """What is wrong on a RedSea volume. Its block numbers count from the disk's start."""
    f = Found()
    _, _, root, bits = struct.unpack_from("<4Q", data, 8)
    base = at + bits        # Of the bitmap's first bit: the bitmap's own last block
    bitmap = data[512:(1 + bits)*512]
    used = {base + i for i in range(1, len(data)//512 - bits) if bitmap[i >> 3] >> (i & 7) & 1}

    def extent(c, size, name):
        for b in range(c, c + (size + 511)//512):
            if b not in used:
                f.freed.append(name)
                return
            if not f.own(b, name):
                return

    def walk(c, size, path, parent):
        extent(c, size, path or "/")
        body = data[(c - at)*512:][:size]
        entries = [struct.unpack_from("<H38sQQQ", body, i) for i in range(0, len(body) - 63, 64)]
        if len(entries) < 2 or entries[1][1].split(b"\0")[0] != b"..":
            f.dots.append((path or "/") + " has no '..'")
        elif path and entries[1][2] != parent:
            f.dots.append(f"{path}/.. leads to block {entries[1][2]}, not {parent}")
        for attr, name, clus, size, _ in entries[2:]:
            if not name[0]:
                break
            if attr & 0x100:
                continue
            name = path + "/" + name.split(b"\0")[0].decode("latin-1")
            if attr & 16:
                if clus in f.owner:
                    f.shared.append((f.owner[clus], name))
                else:
                    walk(clus, size, name, c)
            else:
                extent(clus, size, name)
    walk(root, struct.unpack_from("<Q", data, (root - at)*512 + 48)[0], "", root)
    f.lost = len(used - set(f.owner))
    return f


def one(image, kind, say):
    folder = ROOT / "build/dir-cut" / kind
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    extra, port = folder / "extra.raw", folder / "port.txt"
    st.test_disk(extra, True)
    code = GUEST.replace("@RED@", str(int(kind == "red"))).replace("@MARK@", "REDMARK" if kind == "red" else "FATMARK")
    raw, c = st.boot_disk(image, folder, code)
    at, mb = (st.RED_AT, st.RED_MB) if kind == "red" else (st.FAT_AT, st.FAT_MB)
    log = (folder / "qemu.txt").open("wb")
    p = subprocess.Popen(
        ["qemu-system-x86_64", "-name", f"dircut-{kind}", "-machine", "q35", "-accel", "kvm", "-smp", "2", "-m", "2048", "-nic", "none",
         "-display", "none", "-monitor", "stdio", "-debugcon", f"file:{port}", "-global", "isa-debugcon.iobase=0xe9",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd", *st.sata(raw), *st.sata(extra, "e", 1)],
        stdin=subprocess.PIPE, stdout=log, stderr=log, text=True)
    began = last = time.time()
    seen, lost, old, text, names = 0, 0, set(), "", []
    try:
        while time.time() < began + 600 and p.poll() is None and "END\n" not in text and "NODISK" not in text:
            time.sleep(.1)
            p.stdin.write("info status\n")      # Asking often keeps QEMU going: see slot_vm.start
            p.stdin.flush()
            text = port.read_text("latin-1") if port.exists() else ""
            snaps = [x.split() for x in text.split("\n")[:-1] if x.startswith("SNAP ")]
            if len(snaps) <= seen:
                if time.time() > last + 90:
                    break       # Nothing for so long: see end.ppm
                continue
            last = time.time()
            _, name, times, ended = snaps[seen]
            seen += 1
            time.sleep(.5)
            with extra.open("rb") as f:
                f.seek(at*512)
                data = f.read(mb*2048*512)
            got = red(data, at) if kind == "red" else fat(data)
            what = []
            if got.lost > lost:
                what.append(f"{got.lost - lost} blocks or clusters that nobody owns")
            lost = got.lost
            for word, items in (("same clusters twice: ", got.shared), ("leads to free clusters: ", got.freed), ("'..': ", got.dots),
                                ("longer than its clusters: ", got.size)):
                new = [str(x) for x in items if str(x) not in old]
                old.update(new)
                if new:
                    what.append(f"{word}{len(new)} times, {new[0]}")
            names.append(name)
            say(not what and ended == "0", f"{kind} {name}: {times} tries, ended in the middle {ended} times" + "".join("; " + x for x in what))
        p.stdin.write(f"screendump {folder}/end.ppm\n")
        p.stdin.flush()
        time.sleep(1)
    except BrokenPipeError:
        pass
    finally:
        p.kill()
        p.wait()
        log.close()
    want = 8 if kind == "red" else 10
    say(len(names) == want and "END\n" in text, f"{kind}: all operations were tried ({len(names)} of {want}) in {time.time() - began:.0f} s")
    if len(names) != want:
        for name in sv.run("mdir", "-b", "-i", c, "::/Logs", ok=False).decode("latin-1").split():
            for line in sv.run("mtype", "-i", c, name, ok=False).decode("latin-1").splitlines():
                if "ompile error" in line or "Except:" in line:
                    print("      log:", line[:220])
    raw.unlink()


def main():
    image = Path(sys.argv[1]).resolve()
    failed = 0

    def say(ok, what):
        nonlocal failed
        failed += not ok
        print("ok  " if ok else "FAIL", what, flush=True)
    for kind in sys.argv[2:] or ["fat", "red"]:
        one(image, kind, say)
    print(f"{failed} failed" if failed else "all passed")
    return bool(failed)


if __name__ == "__main__":
    sys.exit(main())

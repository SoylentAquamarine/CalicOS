#!/usr/bin/env python3
"""How much does saving cost? python3 -B tools/tests/disk_writes_vm.py build/calicos-REV.raw [sata] [nvme] [usb] [--sql]

CalicOS saves, copies and deletes files and works with a SQLite database on a second disk. QEMU records each
write command and each flush (the order to the disk to put down for good what it still keeps in its own memory).
Prints for each job how many there were and how large. A disk with turning plates needs about 0.01 s for each
flush, however little was written, so on real computers that number counts more than the bytes. No pass or fail.
--sql: only the database.
"""
import shutil
import subprocess
import sys
import tempfile
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import power_cut as pc, slot_vm as sv, storage_vm as st  # noqa: E402

AT, MB, MARK = 2048, 300, 20        # The volume, and its spare sector that the marks go to
JOBS = st.LOGS + r'''
Bool (*lc_real)(U8 *buf,I64 blk,I64 cnt,Bool wr);
I64 lc_w=0,lc_f=0;
Bool LcXfer(U8 *buf,I64 blk,I64 cnt,Bool wr)
{//Counts what the system's own disk is asked for
  if (wr && cnt>0) lc_w++;
  if (wr==TRUE) lc_f++;
  return (*lc_real)(buf,blk,cnt,wr);
}
U0 LogJob()
{//Each of the eight log files gets a line. What does it cost to write them?
  I64 i,j,n;
  F64 t;
  CBlkDev *bd=Let2Drv(':')->bd;
  U8 *part="\x01\x07\x0D\x13\x16\x1A\x1D\x20";
  for (i=0;i<300 && !lw_writes;i++) Sleep(100);
  Sleep(3000);
  lc_real=bd->RAM_dsk;
  bd->RAM_dsk=&LcXfer;
  for (i=0;i<5;i++) {
    n=lw_writes;
    for (j=0;j<8;j++) LogPut(part[j],LL_NOTE,"disk_writes_vm, round %d",i);
    lc_w=lc_f=0;
    lw_next=0;
    t=tS+20;
    while (lw_writes<n+8 && tS<t) Sleep(10);
    Sleep(200);
    CatPrint(so,"log round %d: %d files, %d writes, %d flushes\n",i,lw_writes-n,lc_w,lc_f);
    Sleep(3000);
  }
  bd->RAM_dsk=lc_real;
}
CDrv *dw=NULL;
U8 dl=0,dmark[512];
F64 dt;
U0 Job(U8 *name)
{//The mark goes to a sector that FAT doesn't use. All before it belongs to the job before
  if (*dmark) CatPrint(so,"ms %s %d\n",dmark+8,ToI64((tS-dt)*1000));
  MemSet(dmark,0,512);
  StrCpy(dmark,"JOBMARK ");
  StrCpy(dmark+8,name);
  BlkWrite(dw,dmark,dw->drv_offset+20,1);
  dt=tS;
}
U0 Main()
{
  U8 l,*b,n[STR_LEN];
  I64 i;
  for (l='D';l<='S';l++)
    if (Let2Drv(l,FALSE) && FileFind(N(l,"FATMARK.TXT"))) dl=l;
  Say("the disk is found",dl);
  if (!dl) return;
  dw=Let2Drv(dl);
  if (ONLY_SQL) return;
  b=Pat(64<<20,1);
  Job("large");
  Say("64 MB",FileWrite(N(dl,"Large.BIN"),b,64<<20));
  Job("copy");
  Say("copied",Cp(N(dl,"Large.BIN"),N(dl,"Copy.BIN")));
  Job("delete-large");
  Del(N(dl,"Large.BIN"),FALSE,FALSE,FALSE);
  Job("folder");
  StrPrint(n,"%c:/Many",dl);
  DirMk(n);
  Job("small");
  for (i=0;i<300;i++) {
    StrPrint(n,"%c:/Many/File%d.BIN",dl,i);
    if (!FileWrite(n,b,i*37+1)) sbad++;
  }
  Job("small-again");
  for (i=0;i<300;i++) {
    StrPrint(n,"%c:/Many/File%d.BIN",dl,i);
    if (!FileWrite(n,b,i*37+2)) sbad++;
  }
  Job("delete-small");
  StrPrint(n,"%c:/Many/*",dl);
  Say("300 deleted",Del(n,FALSE,FALSE,FALSE)==300);
  Job("log-files");
  Say("eight files",Logs(dl,0,1000));
  Job("log-lines");
  Say("a line for each",Logs(dl,1000,1040));
  Job("system");
  StrPrint(n,"%c:/SystemB",dl);
  CopyTree("C:/System",n);
  Job("load");
  Free(b);
  LogJob;
  Say("the small files",!sbad);
}
try
  Main;
catch {
  Fs->catch_except=TRUE;
  Say("no exception",FALSE);
}
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
I64 sq_i;
for (sq_i=0;sq_i<600 && !(desktop_drawn && HashFind("SqlLoad",Fs->hash_table,HTG_ALL));sq_i++) Sleep(100);
SqlLoad;
sq_i=0;	//The next line's first word is read before SqlLoad has run
Csqlite3 *sq_db=NULL;
I64 Sq(U8 *st) {return sqlite3_exec(sq_db,st,NULL,NULL,NULL);}
U0 Main2()
{
  U8 n[STR_LEN];
  StrPrint(n,"%c:/Test.db",dl);
  Job("sql-table");
  Say("open",!sqlite3_open(n,&sq_db));
  Say("table",!Sq("CREATE TABLE t(id INTEGER PRIMARY KEY,k INTEGER,name TEXT);CREATE INDEX tk ON t(k);"));
  Job("sql-fill");
  Say("fill",!Sq("BEGIN;WITH RECURSIVE c(x) AS (SELECT 1 UNION ALL SELECT x+1 FROM c WHERE x<20000) INSERT INTO t SELECT x,x*7%1000,'row '||x FROM c;COMMIT;"));
  sqlite3_close(sq_db);
  sqlite3_open(n,&sq_db);
  Job("sql-delete");
  Say("delete",!Sq("DELETE FROM t WHERE k<500"));
  Job("sql-one-row");
  Say("one row",!Sq("UPDATE t SET name='x' WHERE id=100"));
  sqlite3_close(sq_db);
  Job("end");
}
try
  Main2;
catch {
  Fs->catch_except=TRUE;
  Say("no exception in SQLite",FALSE);
}
CatPrint(so,"END\n");
FileWrite("C:/Home/StOut.TXT",so,StrLen(so));
;
'''


def disk(path):
    with path.open("wb") as f:
        f.truncate((AT + (MB + 1)*2048)*512)
    subprocess.run(["sfdisk", "-q", str(path)], input=f"label: dos\nstart={AT}, size={MB*2048}, type=c\n".encode(), check=True)
    sv.run("mkfs.fat", "-F", "32", "-s", "4", f"--offset={AT}", path, MB*1024)
    sv.run("mcopy", "-i", f"{path}@@{AT*512}", "-", "::/FATMARK.TXT", data=b"x")


def count(log, size):
    """job -> (writes, bytes, flushes, how many of each size in sectors, how often each sector was written)"""
    jobs, name = {}, None
    with log.open("rb") as f:
        for e in pc.read_log(log, size):
            if e.write and e.sector == AT + MARK:
                f.seek(e.offset + 8)
                name = f.read(32).split(b"\0")[0].decode()
                jobs[name] = [0, 0, 0, Counter(), Counter()]
                skip = True     # The flush behind the mark isn't the job's
                continue
            if name is None:
                continue
            job = jobs[name]
            if e.write:
                job[0] += 1
                job[1] += e.blocks*512
                job[3][e.blocks] += 1
                job[4][e.sector] += 1
            if e.flags & pc.FLUSH:
                if not skip:
                    job[2] += 1
                skip = False
            elif e.write:
                skip = False
    return jobs


def main():
    image = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(dir=ROOT / "build", prefix="writes-") as d:
        for bus in [a for a in sys.argv[2:] if a[0] != "-"] or ["sata", "nvme"]:
            folder = Path(d) / bus
            folder.mkdir()
            extra, log = folder / "extra.raw", folder / "writes.log"
            disk(extra)
            raw, c = st.boot_disk(image, folder, st.COMMON + JOBS.replace("ONLY_SQL", str(int("--sql" in sys.argv))))
            args = [a.replace("bus=ide.0", "bus=ide.1") for a in pc.qemu_args(extra, folder / "top.qcow2", log, bus)]
            text, said = st.vm(folder, st.sata(raw) + args, 240,
                            lambda: sv.run("mtype", "-i", c, "::/Home/StOut.TXT", ok=False).decode("latin-1"))
            ms = {x.split()[1]: int(x.split()[2]) for x in text.splitlines() if x.startswith("ms ")}
            print(f"== {bus}" + ("" if "END\n" in text else ": THE PROGRAM DID NOT END"))
            if "END\n" not in text:
                print(text[-500:], said[-300:])
                shutil.copy(folder / "end.ppm", ROOT / "build/writes-end.ppm")
            print("\n".join(x for x in text.splitlines() if x.startswith("FAIL") or x.startswith("log round")))
            print(f"{'job':14}{'ms':>7}{'writes':>8}{'flushes':>9}{'MB':>8}  sizes in sectors x how many; most written sectors")
            for name, (w, size, fl, sizes, where) in count(log, extra.stat().st_size).items():
                if name in ("end", "load"):
                    continue
                print(f"{name:14}{ms.get(name, -1):7}{w:8}{fl:9}{size/2**20:8.1f}  "
                      + " ".join(f"{s}x{n}" for s, n in sizes.most_common(6)) + "; "
                      + " ".join(f"{s - AT}x{n}" for s, n in where.most_common(4)))
            sys.stdout.flush()
            for f in folder.glob("*"):
                f.unlink()


if __name__ == "__main__":
    main()

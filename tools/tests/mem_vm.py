#!/usr/bin/env python3
"""Memory with holes, in QEMU: python3 -B tools/tests/mem_vm.py build/calicos-REV.raw

The HP's firmware keeps two small pieces for itself at 162 and 176 MB. Here the memory map the UEFI
loader gives the kernel gets the same holes just before the kernel starts, and they are filled with a
pattern. CalicOS must start its desktop, use more than what lies before the first hole, and leave
the holes alone. Windows for devices above 4 GB must end before the memory does. With 4 GB and 16 GB, in safe mode, and once without holes. "twice": the map lists the
memory twice and the holes on top of it, as some firmware does. About a minute.
"""
import shutil
import struct
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import efi_m4, efi_m6, slot_vm as sv  # noqa: E402

TABLE, SIZE, COUNT = 0x7C00 + 68, 20, 46  # The kernel's mem_E820; two more entries hold the handoff
HOLES = ((0xA200000, 0xA20A000), (0xB000000, 0xB020000))
MB = 1 << 20
TASK = b"""U8 *big_line="I64 rn=0,ri,rj,rb=0,rend=0,*rq,*rp[8];\\n"
	"while (rn<8 && !rend) {try rp[rn]=MAlloc(0x8000000); catch {Fs->catch_except=TRUE;rend=1;}"
	" if (!rend) {rq=rp[rn++];for (ri=0;ri<0x1000000;ri+=512) rq[ri]=&rq[ri];}}\\n"
	"for (rj=0;rj<rn;rj++) {rq=rp[rj];for (ri=0;ri<0x1000000;ri+=512) if (rq[ri]!=&rq[ri]) rb++;}\\n"
	"\\"R3GOT %d %d\\\\n\\",rn,rb;";
U0 TestMem(I64)
{//Fill 3/4 of what is free, in pieces of 4 MB (the allocator rounds up to a power of two), look
//at every piece, give it back.
  U8 *a[512],*st;
  I64 i,j,n,k=0x400000,bad=0,past=0;
  for (i=0;i<240 && !desktop_drawn;i++) Sleep(500);
  Sleep(3000);
  n=MinI64(512,(sys_code_bp->alloced_u8s-sys_code_bp->used_u8s)*3/4/(k+0x10000));
  for (i=0;i<n;i++) {
    try a[i]=MAlloc(k);
    catch {//Free memory in smaller pieces than we ask for
      Fs->catch_except=TRUE;
      n=i;
    }
    if (i==n) break;
    MemSet(a[i],i+1,k);
    if (a[i](I64)>0xA20A000) past++;
  }
  for (i=0;i<n;i++) {
    for (j=0;j<k;j+=511) if (a[i][j]!=((i+1)&0xFF)) bad++;
    Free(a[i]);
  }
  //Take every window for devices above 4 GB, then none may be left, and all RAM still be at its own address
  I64 wins=0,moved=0,one,top=(mem_physical_space(I64)+0x3FFFFFFF)&~0x3FFFFFFF;
  U8 *w[64];
  one=1;
  while (wins<64 && (w[wins]=Mem64DevAlloc(&one))) wins++;
  for (i=0;i<top;i+=mem_page_size) if (*MemPageTable(i)&0xFFFFFFE00000!=i) moved++;
  for (i=wins-1;i>=0;i--) Mem64DevFree(w[i],1);
  //Above 2 GB: nearly all of it, in pieces of 32 MB, each word its own address; then again from the start
  I64 hn=0,hbad=0,hlow=0,hmb=0,hc=0,*q,*h[600];
  if (sys_high_bp) {
    hmb=sys_high_bp->alloced_u8s>>20;
    hc=blkdev.cache_base(I64)>>20;
    while (hn<600 && sys_high_bp->alloced_u8s-sys_high_bp->used_u8s>80<<20) {
      q=h[hn++]=MAllocHigh(0x2000000);
      if (q(I64)<0x80000000) hlow++;
      for (i=0;i<0x400000;i+=64) q[i]=&q[i];
    }
    for (j=0;j<hn;j++) {
      q=h[j];
      for (i=0;i<0x400000;i+=64) if (q[i]!=&q[i]) hbad++;
      Free(q);
    }
  }
  //All of that was freed in pieces of 4 and 32 MB. One block of 256 MB needs neighbours joined again
  I64 whole=0;
  U8 *w=NULL;
  try w=MAlloc(0x10000000);
  catch Fs->catch_except=TRUE;
  if (w) {
    whole=1;
    Free(w);
  }
  //A program in ring 3 asks for 8 pieces of 128 MB, writes each word's address into it and looks again
  CTask *term=User;
  CDoc *doc;
  I64 got=-1,wrong=-1;
  XTalkWait(term,"R3Shell(big_line);\\n");
  if (doc=DocPut(term)) {
    U8 *all=DocSave(doc),*at=all,*last=NULL;
    while (at=StrFind("R3GOT ",at)) last=at+=6;
    FileWrite("::/Logs/MemDoc.TXT",all,StrLen(all));
    if (last) {
      got=Str2I64(last,,&last);
      wrong=Str2I64(last);
    }
  }
  st=MStrPrint("%d %d %d %d %d %d %d %d %d %d %d %d %d %d %d ",desktop_drawn,sys_code_bp->alloced_u8s,n,past,bad,wins,moved,hmb,hn,hlow,hbad,hc,got,wrong,whole);
  FileWrite("::/Logs/Mem.TXT",st,StrLen(st));
}
Spawn(&TestMem,NULL,"TestMem");
"""


def holes(gdb, twice):
    """Cut HOLES out of the usable ranges, as the firmware's map would have them. twice: overlapping."""
    raw = bytes.fromhex(gdb(f"m{TABLE:x},{SIZE*COUNT:x}"))
    ranges = []
    for i in range(COUNT):
        base, size, kind = struct.unpack_from("<QQB", raw, i*SIZE)
        if not kind:
            break
        ranges.append((base, base + size, kind))
    for low, high in HOLES:
        i = next(i for i, (a, b, kind) in enumerate(ranges) if kind == 1 and a < low and high < b)
        a, b, _ = ranges[i]
        if twice:
            ranges += [(a, b, 1), (low, high, 4)]
            continue
        ranges[i:i + 1] = [(a, low, 1), (low, high, 4), (high, b, 1)]
    if len(ranges) >= COUNT:
        raise RuntimeError("the memory map is full")
    new = b"".join(struct.pack("<QQBxxx", a, b - a, kind) for a, b, kind in ranges).ljust(SIZE*COUNT, b"\0")
    if gdb(f"M{TABLE:x},{len(new):x}:{new.hex()}") != "OK":
        raise RuntimeError("the memory map can't be changed")
    for low, high in HOLES:
        for at in range(low, high, 0x400):
            gdb(f"M{at:x},400:" + "a5"*0x400)


def test(image, name, memory, key, cut):
    work = efi_m4.WORK
    disk, fd = work / "disk.raw", work / "vars.fd"
    sv.tagged(image, disk)
    c = f"{disk}@@{sv.C*512}"
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    if once.count(sv.MARK) != 1:
        raise RuntimeError("Once.HC has changed: no place for the test")
    # In safe mode there is no desktop and only some 12 MB are free, so 1 MB pieces; a second or two after the marker everything is loaded.
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(sv.MARK, b'Adam("#include \\"::/Home/TestMem\\";");\n' + sv.MARK))
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/TestMem.HC",
           data=TASK.replace(b"i<240 &&", b"i<20 &&").replace(b"k=0x400000", b"k=0x100000") if key == "3" else TASK)
    kernel = sv.run("mtype", "-i", c, "::/Kernel.BIN.C")
    _, entry = efi_m6.spin(kernel, b"K")
    shutil.copy(efi_m6.FW / "OVMF_VARS.4m.fd", fd)
    fd.chmod(0o644)
    case = efi_m6.gdb_case(key, disk="fixed")
    case.memory = memory
    with efi_m4.Vm(name, disk, fd, case) as vm:
        efi_m6.begin(vm, case)
        if cut:
            gdb = efi_m6.Gdb(vm.dir / "gdb")
            gdb.run_to(0x7C20 + entry)  # EIP counts from behind the file header of the kernel at 0x7C00
            holes(gdb, name.startswith("twice"))
            gdb.close()
        said, end = b"", time.time() + 60
        while time.time() < end and not said:
            time.sleep(1)
            vm.monitor("info status")  # see slot_vm.start
            said = sv.run("mtype", "-i", c, "::/Logs/Mem.TXT", ok=False)
        for low, high in HOLES if cut else ():
            path = vm.dir / "hole"
            path.unlink(missing_ok=True)
            vm.monitor(f'pmemsave {low:#x} {high-low} "{path}"')
            until = time.time() + 10  # A busy PC takes a moment
            while time.time() < until and not (path.exists() and path.stat().st_size == high - low):
                time.sleep(0.1)
            if path.read_bytes() != b"\xa5"*(high - low):
                raise RuntimeError(f"the hole at {low:#x} was written to")
    if not said:
        raise RuntimeError("nothing heard from the desktop")
    drawn, pool, count, past, bad, windows, moved, high_mb, pieces, low_ones, high_bad, cache, r3_got, r3_wrong, whole = map(int, said.split())
    print(f"{name}: {pool/MB:.0f} MB, {past} of {count} pieces behind the holes, {bad} damaged; {windows} windows for devices, {moved} pages of RAM moved; above 2 GB {high_mb} MB, {pieces} pieces, {low_ones} below, {high_bad} damaged, disk cache at {cache} MB; ring 3 got {r3_got} x 128 MB, {r3_wrong} wrong; 256 MB in one block: {whole}", flush=True)
    low, high = (100, 128) if key == "3" else (1900, 2048)
    if moved or not 8 <= windows <= 16:
        raise RuntimeError("device windows and memory overlap")
    wanted = 0 if key == "3" else memory - 2200
    if high_bad or low_ones or high_mb < wanted or (key == "3" and high_mb) or (wanted and (cache < 2048 or pieces*32 < high_mb*0.7)):
        raise RuntimeError("memory above 2 GB is not as it must be")
    if key == "1" and not whole:
        raise RuntimeError("freed pieces are not joined again")
    if key == "1" and (r3_wrong or r3_got < (8 if memory > 8000 else 5)):
        raise RuntimeError("a ring 3 program doesn't get the memory above 2 GB")
    if bad or (key == "1" and not drawn) or not low < pool/MB < high or (key == "1" and (count < 300 or cut and not past)):
        raise RuntimeError("not as it must be")


def main():
    if len(sys.argv) == 2:  # Every case in a process of its own, two at a time
        jobs = [[sys.executable, "-B", __file__, sys.argv[1], n] for n in ("plain-4", "holes-4", "holes-16", "holes-safe", "twice-4")]
        with ThreadPoolExecutor(2) as pool:
            return int(any(list(pool.map(lambda job: subprocess.run(job).returncode, jobs))))  # list: any() alone drops the rest after a failure
    image, failed = Path(sys.argv[1]).resolve(), 0
    efi_m4.WORK = efi_m6.WORK = ROOT / "build" / f"memvm-{sys.argv[2]}"
    shutil.rmtree(efi_m4.WORK, ignore_errors=True)
    efi_m4.WORK.mkdir(parents=True)
    for name, memory, key, cut in (("plain-4", 4096, "1", False), ("holes-4", 4096, "1", True),
                                   ("holes-16", 16384, "1", True), ("holes-safe", 4096, "3", True),
                                   ("twice-4", 4096, "1", True)):
        if name != sys.argv[2]:
            continue
        try:
            test(image, name, memory, key, cut)
            print("PASS", name, flush=True)
        except (RuntimeError, OSError, ValueError, StopIteration) as error:
            failed += 1
            print("FAIL", name, repr(error), flush=True)
    if not failed:
        shutil.rmtree(efi_m4.WORK)
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())

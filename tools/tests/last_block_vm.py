#!/usr/bin/env python3
"""The end of a file's last block must be zeros: python3 -B tools/tests/last_block_vm.py build/calicos-REV.raw

CalicOS writes files of several lengths from a buffer with 0xAA behind the text. None of that may be on the disk.
The files are read back too. Half a minute.
"""
import shutil
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import slot_vm as sv  # noqa: E402

AFTER = b"    //USB hot-plug"
SIZES = (1, 100, 511, 512, 513, 4096, 4097, 33000, 200001)
PROGRAM = ('''I64 lb[%d]={%s},li,lj;
U8 *lp,ln[STR_LEN];
for (li=0;li<%d;li++) {
  lp=MAlloc(lb[li]+1024);
  MemSet(lp,0xAA,lb[li]+1024);
  for (lj=0;lj<lb[li];lj++) lp[lj]='A'+li;
  StrPrint(ln,"::/Home/LB%%d.DAT",li);
  FileWrite(ln,lp,lb[li]);
  Free(lp);
}
FileWrite("::/Home/LBdone.TXT","done",4);
;
''' % (len(SIZES), ",".join(map(str, SIZES)), len(SIZES))).encode()


def main():
    folder = ROOT / "build/lastblock"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(Path(sys.argv[1]).resolve(), raw)
    c = f"{raw}@@{sv.C*512}"
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/LB.HC", data=PROGRAM)
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    assert once.count(AFTER) == 1, "Once.HC has changed: no place for the test"
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/LB\\";\\n");\n' + AFTER))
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
        end = time.time() + 60
        while time.time() < end and not done and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            done = sv.run("mtype", "-i", c, "::/Home/LBdone.TXT", ok=False) == b"done"
        time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    bad = not done
    disk = raw.read_bytes()
    for i, size in enumerate(SIZES):
        letter = bytes([65 + i])
        right = sv.run("mtype", "-i", c, f"::/Home/LB{i}.DAT", ok=False) == letter*size
        left = size % 512
        # The last block: the text's end, then 0xAA if other memory was written
        leak = left and disk.count(letter*min(left, 16) + b"\xAA"*(512 - left)) > 0
        tail = not left or any(disk[k:k+512] == letter*left + bytes(512 - left) for k in blocks(disk, letter*left + b"\0", left))
        ok = right and not leak and tail
        bad += not ok
        print("ok  " if ok else "FAIL", f"{size} bytes: read back {right}, other memory on the disk {bool(leak)}")
    print(f"{bad} failed" if bad else "all passed")
    sys.exit(bool(bad))


def blocks(disk, what, left):
    """Places where a block starts with these bytes."""
    k = disk.find(what)
    while k >= 0:
        if k % 512 == 0:
            yield k
        k = disk.find(what, k + 1)


if __name__ == "__main__":
    main()

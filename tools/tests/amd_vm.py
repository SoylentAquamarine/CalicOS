#!/usr/bin/env python3
"""Ring 3 on computers with AMD's name: python3 -B tools/tests/amd_vm.py build/calicos-REV.raw [MODEL ...]

Starts the image from an NVMe disk on processors that QEMU works out itself (no KVM): max, qemu64, EPYC and
Opteron_G5, one after another. With AMD's name the firmware's memory map has a reserved range that ends at
1 TB. It isn't memory: CalicOS once mapped all of it, and no ring 3 program started (known problem 94).
On each: a program makes system calls in ring 3 and ends well, the end of memory is the end of usable memory,
and the NVMe's registers can be reached where the firmware put them. Without KVM it is slow: some two
minutes each. It can't show what AMD's own sysret does (QEMU's sets the selector's bits): see ring3_vm.py.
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
MODELS = ("max", "qemu64", "EPYC", "Opteron_G5")
LIMIT = 200  # Seconds for one, so that all four stay under a quarter of an hour
# The expected end of memory comes from the list itself. 0x7C44: the kernel's mem_E820
RUN = rb'''U0 AmdT()
{
  CMemE820 *r;
  CR3Proc *p;
  I64 end=1<<32,all=0,h,b,d,f,bar=0,res=-99,i;
  U8 *st,*src="I64 i,n=0;\nfor (i=0;i<1000;i++) n+=i;\n\"sum %d\\n\",n;\nSleep(20);\n\"end\\n\";\n",*out="";
  for (r=0x7C44;r->type;r++) {
    h=r->base(I64)+r->len;
    all=MaxI64(all,h);
    if (r->type==1 || r->type==3 || r->type==4) end=MaxI64(end,h);
  }
  for (b=0;b<4;b++)
    for (d=0;d<32;d++)
      for (f=0;f<8;f++)
	if (PCIReadU32(b,d,f,0)!=0xFFFFFFFF && PCIReadU32(b,d,f,8)>>8==0x010802)
	  bar=PCIReadU32(b,d,f,0x14)<<32|PCIReadU32(b,d,f,0x10)&~0xF;
  FileWrite("::/Home/AmdP.HC",src,StrLen(src));
  if (!R3Make("::/Home/AmdP.HC","::/Home/AmdP") && (p=R3SpawnFile("::/Home/AmdP.BIN.Z","AmdP"))) {
    for (i=0;i<3000 && !p->done;i++) Sleep(10);
    out=StrNew(p->out);
    if (!p->done) R3Stop(p);
    res=R3Wait(p,5000,FALSE);
  }
  for (i=0;out[i];i++) if (out[i]=='\n') out[i]='/';
  st=MStrPrint("top=%X want=%X list=%X bar=%X res=%d out=%s ",mem_physical_space,end,all,bar,res,out);
  FileWrite("::/Home/Amd.TXT",st,StrLen(st));
}
AmdT;
;
'''


def one(image, model):
    folder = ROOT / "build/amd"
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    raw = folder / "disk.raw"
    sv.tagged(image, raw)
    c = f"{raw}@@{sv.C*512}"
    once = sv.run("mtype", "-i", c, "::/System/StartUp/Once.HC")
    if once.count(AFTER) != 1:
        raise RuntimeError("Once.HC has changed: no place for the test")
    sv.run("mcopy", "-o", "-i", c, "-", "::/System/StartUp/Once.HC",
           data=once.replace(AFTER, b'User("#include \\"::/Home/AmdT\\";\\n");\n' + AFTER))
    sv.run("mcopy", "-o", "-i", c, "-", "::/Home/AmdT.HC", data=RUN)
    shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
    begun = time.time()
    vm = subprocess.Popen(
        ["qemu-system-x86_64", "-machine", "q35", "-accel", "tcg,thread=multi", "-cpu", model, "-smp", "2", "-m", "4096",
         "-nic", "none", "-display", "none", "-monitor", "stdio",
         "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
         "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
         "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={raw}", "-device", "nvme,serial=calicos,drive=d"],
        stdin=subprocess.PIPE, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    said = ""
    try:
        while time.time() - begun < LIMIT and not said and vm.poll() is None:
            for _ in range(8):
                vm.stdin.write(b"info status\n")  # see slot_vm.start
                vm.stdin.flush()
                time.sleep(0.25)
            said = sv.run("mtype", "-i", c, "::/Home/Amd.TXT", ok=False).decode("latin-1")
        if not said:
            vm.stdin.write(f"screendump {folder}/end.ppm\n".encode())
            vm.stdin.flush()
            time.sleep(1)
    finally:
        vm.kill()
        vm.wait()
    print(f"{model}: {time.time() - begun:.0f} s: {said or 'nothing heard'}", flush=True)
    got = dict(re.findall(r"(\w+)=(\S*)", said))
    wrong = []
    if got.get("res") != "0" or "sum" not in said or "/end/" not in said:
        wrong.append("the ring 3 program didn't run to its end")
    if not said or got["top"] != got["want"]:
        wrong.append("the end of memory is wrong")
    if said and int(got["list"], 16) != 1 << 40:
        wrong.append("the map has no range up to 1 TB, so this tests nothing")
    if said and int(got["bar"], 16) < 1 << 32:
        wrong.append("the NVMe's registers aren't above 4 GB, so its window isn't tested")
    print("FAIL" if wrong else "PASS", model, "; ".join(wrong), flush=True)
    return not wrong


def main():
    image = Path(sys.argv[1]).resolve()
    good = [one(image, m) for m in sys.argv[2:] or MODELS]
    if all(good):
        shutil.rmtree(ROOT / "build/amd")
    return int(not all(good))


if __name__ == "__main__":
    sys.exit(main())

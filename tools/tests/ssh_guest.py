"""A CalicOS in QEMU that takes orders, for ssh_client_vm.py: no program of its own.

Two tasks in the guest call back to this computer over QEMU's user network. One has a window: what it
prints comes back. The other works in the background and answers with the text in the variable "rb", also
while the first is busy. The network is QEMU's: the guest sees this computer's loopback as 10.0.2.2.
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
from tools.qtype import key  # noqa: E402
from tools.tests import slot_vm as sv  # noqa: E402

HOOK = b"    //USB hot-plug"
FILES = ["System/StartUp/NetBoot.HC"] + [f"System/Network/{n}.HC" for n in
                                         ("Net", "NetCfg", "NetTCP", "NetCmd", "Fw", "NetTime", "NetText")] + [f"System/Network/Ssh/{n}.HC" for n in
                                         ("SshPkt", "Ssh", "SshTerm", "SshOut", "MakeSshOut")] + ["System/Update/Update.HC"]
TASKS = r'''
U8 *rb=NULL;
Bool GuRead(I64 c,U8 *d,I64 n)
{
  I64 k;
  while (n>0) {
    k=TCPRecv(c,d,n,3600000);
    if (k<=0) return FALSE;
    d+=k; n-=k;
  }
  return TRUE;
}
U0 GuRun(I64 port)
{
  U8 len[16],*code,*b,noreg *none="";
  I64 noreg c=-1,n;
  for (n=0;n<300 && (!net.up || !net.ip || !HashFind("Ssh",Fs->hash_table,HTT_FUN));n++) Sleep(200);
  while (c<0) {
    c=TCPConnect("10.0.2.2",port);
    if (c<0) Sleep(500);
  }
  while (TRUE) {
    MemSet(len,0,16);
    if (!GuRead(c,len,8)) break;
    n=Str2I64(len);
    code=CAlloc(n+1);
    if (!GuRead(c,code,n)) break;
    if (DocPut) {
      DocClear;
      WinToTop(Fs);	//Keys go to the window in front
      Sleep(200);
    } else rb=NULL;
    try
      ExePutS(code);
    catch {
      Fs->catch_except=TRUE;
      rb=MStrPrint("EXCEPTION %c",Fs->except_ch);
      "\nEXCEPTION %c\n",Fs->except_ch;
    }
    Free(code);
    if (DocPut) b=DocSave(DocPut,&n);
    else {
      b=rb;
      if (!b) b=none;
      n=StrLen(b);
    }
    StrPrint(len,"%8d",n);
    TCPSend(c,len,8);
    TCPSend(c,b,n);
  }
}
'''


class Guest:
    def __init__(self, image, folder, inject=False, cpu="host", extra=(), nic="user,model=e1000,id=net", args=()):
        self.folder, self.raw = folder, folder / "disk.raw"
        shutil.rmtree(folder / "vm", ignore_errors=True)
        sv.tagged(image, self.raw)
        self.c = f"{self.raw}@@{sv.C*512}"
        if inject:
            for name in FILES:
                self.put(name, (ROOT / "src" / name).read_bytes())
                sv.run("mdel", "-i", self.c, "::/" + name + ".Z", ok=False)
        self.ears = [socket.create_server(("127.0.0.1", 0)) for _ in range(2)]
        ports = [e.getsockname()[1] for e in self.ears]
        rules = b"allow udp dns 53 Look up names\n" + b"".join(b"allow tcp 10.0.2.2 %d test\n" % p for p in ports)
        self.put("etc/Firewall.TXT", rules)
        self.put("Home/Gu.HC", TASKS.encode())
        self.put("Home/GuBack.HC", b'#include "::/Home/Gu"\nU0 GuBack(I64) {GuRun(%d);}\n'
                                   b'Spawn(&GuBack,NULL,"GuBack");\n;\n' % ports[1])
        sv.run("mmd", "-i", self.c, "::/etc/ssh", "::/Home/Dev", ok=False)
        for name, data in extra:
            self.put(name, data)
        once = sv.run("mtype", "-i", self.c, "::/System/StartUp/Once.HC")
        assert once.count(HOOK) == 1
        start = (b'Adam("ExeFile(\\"::/Home/GuBack\\");");\n'
                 b'User("#include \\"::/Home/Gu\\";WinBorder(ON);WinSize(1,78,3,50);WinTallNew;GuRun(%d);\\n");\n' % ports[0])
        self.put("System/StartUp/Once.HC", once.replace(HOOK, start + HOOK))
        shutil.copyfile(sv.FW / "OVMF_VARS.4m.fd", folder / "vars.fd")
        self.vm = subprocess.Popen(
            ["qemu-system-x86_64", "-name", "sshout", "-machine", "q35", "-accel", "kvm", "-cpu", cpu, "-smp", "2",
             "-m", "1024", "-nic", nic, "-display", "none", "-monitor", "stdio",
             "-serial", f"file:{folder}/serial",
             "-drive", f"if=pflash,format=raw,readonly=on,file={sv.FW}/OVMF_CODE.4m.fd",
             "-drive", f"if=pflash,format=raw,cache=unsafe,file={folder}/vars.fd",
             "-drive", f"id=d,if=none,format=raw,cache=unsafe,file={self.raw}", "-device", "ide-hd,drive=d,bus=ide.0", *args],
            stdin=subprocess.PIPE, stdout=subprocess.DEVNULL)
        self.lock = threading.Lock()
        self.alive = True
        threading.Thread(target=self.tick, daemon=True).start()
        self.tasks = []
        for ear in self.ears:
            ear.settimeout(150)
            try:
                self.tasks.append(ear.accept()[0])
            except TimeoutError:
                self.shot("late")
                self.stop()
                raise RuntimeError("the guest didn't call back: see " + str(folder / "late.ppm")) from None
        self.log = lambda: self.ask("rb=SysLogTxt;")

    def put(self, name, data):
        sv.run("mcopy", "-o", "-i", self.c, "-", "::/" + name, data=data)

    def get(self, name):
        """Only after stop(), or for files that were written long ago."""
        return sv.run("mtype", "-i", self.c, "::/" + name, ok=False)

    def monitor(self, line):
        with self.lock:
            try:
                self.vm.stdin.write(line.encode() + b"\n")
                self.vm.stdin.flush()
            except (BrokenPipeError, ValueError):
                pass

    def tick(self):
        while self.alive:       # QEMU here misses finished disk reads unless it is spoken to (slot_vm.py)
            self.monitor("info status")
            time.sleep(0.25)

    def order(self, code, which=0):
        data = code.encode("latin-1")
        self.tasks[which].sendall(b"%8d" % len(data) + data)

    def answer(self, which=0, seconds=60):
        s = self.tasks[which]
        s.settimeout(seconds)

        def take(n):
            out = b""
            while len(out) < n:
                part = s.recv(n - len(out))
                if not part:
                    raise RuntimeError("the guest has gone")
                out += part
            return out
        return take(int(take(8))).decode("latin-1")

    def do(self, code, seconds=60):
        """Run Calico C in the window. What the window shows then, as a document."""
        self.order(code)
        return self.answer(0, seconds)

    def ask(self, code, seconds=30):
        """Run Calico C in the background. It leaves its answer in rb."""
        self.order(code, 1)
        return self.answer(1, seconds)

    def num(self, what):
        return int(self.ask(f'rb=MStrPrint("%d",{what});'))

    def key(self, *names, pause=0.04):
        for name in names:
            self.monitor("sendkey " + name)
            time.sleep(pause)

    def type(self, text):
        self.key(*[key(c) for c in text])

    def shot(self, name):
        path = self.folder / f"{name}.ppm"
        self.monitor(f"screendump {path}")
        time.sleep(1)
        return path

    def stop(self):
        self.alive = False
        time.sleep(0.5)
        self.vm.kill()
        self.vm.wait()
        for s in self.tasks + self.ears:
            s.close()

#!/usr/bin/env python3
"""The SSH client in QEMU: python3 -B tools/tests/ssh_client_vm.py IMAGE [--inject] [--only PART,...] [--weak]

Two servers on this computer's loopback: a real OpenSSH with keys made for this run (build/ssh_client-PART), and
ssh_bad_server.py, which breaks the rules in many ways. The system's sshd and ~/.ssh are not used.
The screen is compared with tmux, which reads the same bytes. Parts: bad, run, copy, put, left, dead, cable, card, use, large, screen, term, end.
--inject: put this worktree's SSH files into the copy of the image. --weak: a processor without RDRAND.
"""
import argparse
import getpass
import os
import random
import re
import shutil
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT))
from tools.tests import ssh_bad_server as bad  # noqa: E402
from tools.tests.ssh_guest import Guest  # noqa: E402

DUMP = r'''
U8 *VtDump(CVt *v)
{//The screen as text. Letters as in our font, pictures of our own as "?"
  I64 x,y,c;
  U8 *res,*d;
  if (!v) return StrNew("no screen");
  d=res=MAlloc((v->cols+1)*v->rows+1);
  for (y=0;y<v->rows;y++) {
    for (x=0;x<v->cols;x++) {
      c=VtGet(v,x,y)&0xFFF;
      if (c>255 || c<32) c='?';
      *d++=c;
    }
    *d++='\n';
  }
  *d=0;
  return res;
}
I64 TcpUsed()
{//Places for connections that nobody else can have now
  I64 i,n=0;
  for (i=0;i<TCP_NUM;i++)
    if (tcp_conns[i].state && !(tcp_conns[i].state==TCPS_WAIT && tcp_conns[i].closed)) n++;
  return n;
}
Bool net_takes=TRUE;
Bool NetNone(CHwDev *,U8 *,I64) {return net_takes;}	//A card that sends nothing, and says so or not
I64 disk_n=0;
Bool (*disk_cb)(U8 *buf,I64 blk,I64 cnt,Bool wr);
Bool DiskCount(U8 *buf,I64 blk,I64 cnt,Bool wr)
{
  if (!wr) disk_n+=cnt;
  return (*disk_cb)(buf,blk,cnt,wr);
}
U0 RunBack(U8 *who) {SshRun(who,"x");}
CVt *VtTest(U8 *file,I64 cols,I64 rows)
{
  I64 n;
  U8 *b=FileRead(file,&n);
  CVt *v=VtNew(cols,rows,TRUE);
  VtFeed(v,b,n);
  VtPaint(v);
  Free(b);
  return v;
}
'''


class Tests:
    def __init__(self, args):
        # One folder for each choice of parts: gate runs them side by side, and one cleared what another used
        self.folder = ROOT / ("build/ssh_client-" + args.only.partition(",")[0])
        shutil.rmtree(self.folder, ignore_errors=True)
        self.folder.mkdir(parents=True)
        self.failed = 0
        self.bad = bad.Server()
        self.sshd_start()
        self.streams = self.screens_make()
        extra = [(f"Home/V{i}.BIN", data) for i, (_, data, _, _, _) in enumerate(self.streams)]
        self.big = random.Random(5).randbytes(700001)
        extra.append(("Home/Big.BIN", self.big))
        t = time.time()
        self.g = Guest(args.image.resolve(), self.folder, args.inject, "qemu64" if args.weak else "host", extra)
        print(f"the guest is ready after {time.time()-t:.0f} s")
        self.weak, self.fault = args.weak, args.fault
        self.claude = shutil.which("claude") if args.claude else None
        self.me = f"{getpass.getuser()}@10.0.2.2:{self.port}"
        self.them = f"guest@10.0.2.2:{self.bad.port}"
        self.g.ask(DUMP)
        self.g.do(DUMP)
        self.rules = self.g.num("fw.rule_num")
        self.places = self.g.num("TcpUsed")

    def say(self, ok, what, more=""):
        self.failed += not ok
        print("ok  " if ok else "FAIL", what, ("" if ok else str(more)[-700:]), flush=True)

    # ---- the servers

    def sshd_start(self, more=""):
        d = self.folder / "sshd"
        d.mkdir(exist_ok=True)
        d.chmod(0o700)
        if not (d / "host").exists():
            subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-C", "test", "-f", d / "host"], check=True)
            (d / "authorized").touch(0o600)
            with socket.create_server(("127.0.0.1", 0)) as s:
                self.port = s.getsockname()[1]
        (d / "conf").write_text(
            f"{more}\nListenAddress 127.0.0.1\nHostKey {d}/host\nAuthorizedKeysFile {d}/authorized\nPidFile {d}/pid\n"
            "UsePAM no\nStrictModes no\nPasswordAuthentication no\nKbdInteractiveAuthentication no\n"
            f"AllowUsers {getpass.getuser()}\nLogLevel VERBOSE\n")
        self.sshd = subprocess.Popen(["/usr/bin/sshd", "-f", d / "conf", "-D", "-e", "-p", str(self.port)],
                                     stderr=(d / "log").open("ab"))
        time.sleep(0.5)

    def sshd_again(self, more=""):
        self.sshd.terminate()
        self.sshd.wait()
        self.sshd_start(more)

    # ---- help

    def press(self, *keys, after=1.0):
        """Keys pressed while the window's task is busy."""
        def go():
            for k in keys:
                time.sleep(after)
                self.g.key(k)
        threading.Thread(target=go, daemon=True).start()

    def run(self, who, command, seconds=60):
        command = command.replace("\\", "\\\\").replace('"', '\\"').replace("$", "$$")
        return self.g.do(f'"code %d\\n",SshRun("{who}","{command}");', seconds)

    def forget(self):
        self.g.do(f'SshForget("10.0.2.2:{self.bad.port}");')

    def clean(self, what):
        """Nothing of a connection may stay."""
        want = f"{self.rules} 0 {self.places}"
        t = time.time()
        while (got := self.g.ask('rb=MStrPrint("%d %d %d",fw.rule_num,sshc_all!=NULL,TcpUsed);')) != want and time.time() - t < 12:
            time.sleep(.5)
        self.say(got == want, f"{what}: the firewall's rule is gone, the connection, and its place", f"{got}, not {want}")

    # ---- the parts

    def part_key(self):
        if self.weak:
            o = self.run(self.me, "ls")
            self.say("Make your key first" in o, "a poor generator and no key: no connection", o)
        self.press("n")
        o = self.g.do("SshMyKey;")
        self.say("Make one" in o and "ssh-ed25519" not in o, "a no makes no key", o)
        self.press("y")
        if self.weak:
            threading.Timer(3, lambda: self.g.key(*("asdfjklg"*9), pause=0.06)).start()
        o = self.g.do("SshMyKey;")
        m = re.search(r"ssh-ed25519 (\S{68}) calicos", o)
        self.say(bool(m), "a yes makes a key", o)
        self.say(("60 letters" in o) == self.weak, "typing is asked for only without RDRAND", o)
        self.line = m.group(0)
        (self.folder / "pub").write_text(self.line + "\n")
        r = subprocess.run(["ssh-keygen", "-lf", self.folder / "pub"], capture_output=True, text=True)
        self.say(r.stdout.split()[1] in o, "OpenSSH reads the key and has the same fingerprint", r)
        self.say(self.line in self.g.do("SshMyKey;"), "it stays the same key")

    def part_first(self):
        """The first visit, a no, a yes, and a key that isn't known there"""
        fp = subprocess.run(["ssh-keygen", "-lf", self.folder / "sshd/host.pub"], capture_output=True, text=True)
        self.press("n")
        o = self.run(self.me, "echo one")
        self.say(fp.stdout.split()[1] in o, "the first visit shows the right fingerprint", o)
        self.say("Not connected" in o and "code -1" in o, "a no: no connection", o)
        self.press("y")
        o = self.run(self.me, "echo one")
        self.say("doesn't let" in o and "code -1" in o, "a key that isn't known there is refused, and told so", o)
        (self.folder / "sshd/authorized").write_text(self.line + "\n")
        o = self.run(self.me, "echo one")
        self.say("one\n" in o and "code 0" in o and "first visit" not in o, "then it logs in, without asking again", o)
        self.clean("after a login")

    def part_run(self):
        o = self.run(self.me, "echo out; echo err >&2; exit 7")
        self.say("out\n" in o and "err\n" in o and "code 7" in o, "both outputs and the exit code", o)
        o = self.run(self.me, "echo 'costs $5'; printf '\\033[31mred\\033[0m \\342\\224\\200\\n'")
        self.say("costs $$5" in o and "red \xc4" in o, "a dollar sign, colours left out, a line drawn", o)
        t = time.time()
        o = self.run(self.me, "seq 60000 | tail -n 20000 | tail -c 60000")
        self.say("60000\n" in o and "code 0" in o, f"60 KB of text in {time.time()-t:.1f} s", o[-300:])
        o = self.run(self.me, "kill -9 $$")
        self.say("signal KILL" in o, "a program that is killed", o)
        o = self.run("nobody2@10.0.2.2:%d" % self.port, "ls")
        self.say("doesn't let nobody2 in" in o, "another user is refused", o)
        for who, want in (("a b@x", "Write it"), ("-x@y", "Write it"), ("a@b:0", "Write it"), ("a@b:99999", "Write it"),
                          ("a@", "Write it"), ("a@b$$c", "Write it"), ("a@10.0.2.2:1", "port 1:"),
                          ("a@nowhere.invalid", "can't be found")):
            o = self.run(who, "ls")
            self.say(want in o and "code -1" in o, f"the address {who}", o)
        self.clean("after wrong addresses")
        self.sshd_again("RekeyLimit 200K\nLogLevel DEBUG1")
        t = time.time()
        o = self.run(self.me, "head -c 3000000 /dev/zero | tr '\\0' x | fold -w 100 | md5sum; seq 200000 | tail -c 900000", 120)
        n = (self.folder / "sshd/log").read_text().count("rekeying")
        self.say("200000\n" in o and "code 0" in o and n > 3, f"new keys every 200 KB, 900 KB of text in {time.time()-t:.1f} s ({n} lines about it in its log)",
                 o[-300:])
        self.sshd_again()
        # Ctrl-Alt-C
        self.press("ctrl-alt-c", after=3)
        t = time.time()
        o = self.run(self.me, "sleep 50")
        self.say("Stopped." in o and time.time() - t < 20, "Ctrl-Alt-C stops waiting", o)
        self.clean("after Ctrl-Alt-C")
        # the rules are read again
        threading.Timer(3, lambda: self.g.ask("FwLoad;")).start()
        o = self.run(self.me, "sleep 50")
        self.say("rules were read again" in o, "FwLoad in between ends the connection, with the reason", o)
        # another host key
        d = self.folder / "sshd"
        (d / "host").rename(d / "host.old")
        subprocess.run(["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", d / "host"], check=True, input=b"y\n",
                       stdout=subprocess.DEVNULL)
        self.sshd_again()
        o = self.run(self.me, "echo reached")
        self.say("CHANGED" in o and "STOP" in o and "reached\n" not in o and "code -1" in o,
                 "a changed host key: refused, and said clearly", o)
        was, now = (subprocess.run(["ssh-keygen", "-lf", d / f], capture_output=True, text=True).stdout.split()[1]
                    for f in ("host.old", "host"))
        self.say(f"Before: {was}" in o and f"Now:    {now}" in o, "both keys are shown the same way", o)
        self.say(f'SshForget("10.0.2.2:{self.port}")' in o, "and how to forget the right one", o)
        (d / "host").unlink()
        (d / "host.old").rename(d / "host")
        self.sshd_again()
        self.say("reached\n" in self.run(self.me, "echo reached"), "the old key again: it works again")
        self.g.do('U8 *kh=FileRead("::/etc/ssh/KnownHosts.TXT");FileWrite("::/Home/Kh.TXT",kh,StrLen(kh));'
                  f'kh[StrLen("[10.0.2.2]:{self.port} ssh-ed25519 ")+5]=\' \';kh[StrLen(kh)-3]=0;'
                  'FileWrite("::/etc/ssh/KnownHosts.TXT",kh,StrLen(kh));')
        o = self.run(self.me, "echo reached")
        self.say("list of known computers is damaged" in o and "reached\n" not in o, "a damaged list: refused", o)
        self.g.do('Copy("::/Home/Kh.TXT","::/etc/ssh/KnownHosts.TXT");')

    def part_bad(self):
        b = self.bad
        b.fault = "good"
        self.press("y")
        o = self.run(self.them, "test")
        self.say("answer to test" in o and "code 5" in o, "the test's own server, when it is good", o + str(b.error))
        self.say(b.last.key_ok, "the client's signature is right")
        for name, want in [f for f in bad.FAULTS if self.fault in f[0]]:
            b.fault = name
            t = time.time()
            o = self.run(self.them, "test", 120)
            self.say(want in o and "code -1" in o and time.time() - t < 45, f"{name}: refused in {time.time()-t:.1f} s",
                     o[-400:] + str(b.error))
        self.clean("after all of them")
        for name in ("silence", "a packet that stops halfway"):
            b.fault = name
            t = time.time()
            o = self.run(self.them, "test", 120)
            self.say("stopped in the middle" in o and "code -1" in o, f"{name}: given up after {time.time()-t:.0f} s", o)
        b.fault = "a window past 32 bits"
        o = self.run(self.them, "test")
        self.say("still here" in o and "code 0" in o, "a window past 32 bits is cut", o)
        b.fault = "new keys often"
        o = self.run(self.them, "test")
        self.say(all(f"part {i}\n" in o for i in range(12)) and "code 0" in o, "new keys 12 times", o)
        for name in ("commands for the document", "a banner with commands", "hangs up with commands"):
            b.fault = name
            o = self.run(self.them, "test")
            if name == "commands for the document":
                self.say("$$WW,FileWrite" in o and "$$5 %s %d %n" in o and "code 3" in o, "commands are shown as text", o)
        self.say(self.g.num('FileFind("::/Home/EVIL.TXT")!=0') == 0, "and nothing of it was run")
        for name, want in (("a file without a size", "no size"), ("a file of 99 GB", "too large"),
                           ("a file with more", "more than"), ("a file with less", "didn't arrive whole")):
            b.fault = name
            o = self.g.do(f'"got %d\\n",SshGet("{self.them}","x","C:/Home/Bad.TXT");')
            self.say(want in o and "got 0" in o, f"{name}: refused", o)
        self.say(self.g.num('FileFind("::/Home/Bad.TXT")!=0') == 0, "and no file was written")
        # a password
        b.fault = "password only"
        words = ["wrong", "", bad.PASSWORD.decode()]

        def typing():
            for w in words:
                time.sleep(2)
                for c in w:
                    self.g.key({"$": "shift-4"}.get(c) or key_of(c))
                self.g.key("ret")
        threading.Thread(target=typing, daemon=True).start()
        o = self.run(self.them, "test")
        self.say("answer to test" in o and b.last.password == bad.PASSWORD, "a password, right the third time", o)
        self.say("wrong" not in o and "pass$" not in o, "it isn't shown", o)
        self.say(self.g.num('StrMatch("wrong",SysLogTxt)!=0') == 0, "or logged")
        self.press("esc", after=2)
        o = self.run(self.them, "test")
        self.say("Not logged in" in o, "Esc leaves the question", o)
        b.fault = "good"
        o = self.g.do(f'SshForget("10.0.2.2:{b.port}");SshForget("10.0.2.2:{b.port}");')
        self.say("is forgotten" in o and "wasn't known" in o, "SshForget", o)
        self.say(b"10.0.2.2" in self.g.ask('rb=FileRead("::/etc/ssh/KnownHosts.TXT");').encode("latin-1"),
                 "the other computer is still known")

    def part_copy(self):
        d = self.folder / "files"
        d.mkdir(exist_ok=True)
        t = time.time()
        o = self.g.do(f'"put %d\\n",SshPut("{self.me}","C:/Home/Big.BIN","{d}/it\'s big $$HOME");', 120)
        there = d / "it's big $HOME"
        self.say("put 1" in o and there.exists() and there.read_bytes() == self.big,
                 f"700 KB to there in {time.time()-t:.1f} s, with an odd name", o)
        self.say(len(list(d.iterdir())) == 1, "nothing else stays there", list(d.iterdir()))
        there.write_bytes(self.big[::-1])
        there.chmod(0o750)
        t = time.time()
        o = self.g.do(f'"get %d\\n",SshGet("{self.me}","{d}/it\'s big $$HOME","C:/Home/Back.BIN");', 120)
        same = self.g.do('I64 cz,cy,ci,cb=0;U8 *ca=FileRead("C:/Home/Big.BIN",&cz),*cc=FileRead("C:/Home/Back.BIN",&cy);'
                         'if (cz!=cy) cb=1; else for (ci=0;ci<cz;ci++) if (ca[ci]!=cc[cz-1-ci]) cb++;"differ %d\\n",cb;')
        self.say("get 1" in o and "differ 0" in same, f"700 KB from there in {time.time()-t:.1f} s", o + same)
        o = self.g.do(f'FileWrite("C:/Home/Mode.TXT","new one",7);"put %d\\n",SshPut("{self.me}","C:/Home/Mode.TXT","{d}/it\'s big $$HOME");')
        self.say("put 1" in o and there.read_bytes() == b"new one" and there.stat().st_mode & 0o777 == 0o750,
                 "a file is replaced and keeps its permissions", o + oct(there.stat().st_mode))
        (d / "empty").touch()
        o = self.g.do(f'"get %d\\n",SshGet("{self.me}","{d}/empty","C:/Home/Empty.BIN");')
        self.say("get 1" in o, "an empty file", o)
        o = self.g.do(f'"get %d\\n",SshGet("{self.me}","{d}/none","C:/Home/None.BIN");')
        self.say("get 0" in o and "No such file" in o, "a file that isn't there", o)
        self.press("n")
        o = self.g.do(f'"get %d\\n",SshGet("{self.me}","{d}/empty","C:/Home/Back.BIN");')
        self.say("Replace it" in o and "get 0" in o, "a file that is here already: a no keeps it", o)
        o = self.g.do(f'"put %d\\n",SshPut("{self.me}","C:/Home/Big.BIN","/proc/x");')
        self.say("put 0" in o, "a place where nothing can be written", o)
        o = self.g.do(f'"put %d\\n",SshPut("{self.me}","C:/Home/Nothing.BIN","{d}/n");')
        self.say("put 0" in o and "no file" in o, "no such file here", o)
        self.press("y")
        o = self.g.do(f'DirMk("C:/Home/Folder");"get %d\\n",SshGet("{self.me}","{d}/empty","C:/Home/Folder");')
        self.say("get 0" in o and "can't be written" in o, "a place here where nothing can be written", o)
        self.clean("after copying")

    def part_left(self):
        """What a connection leaves behind, when it ends at a bad moment"""
        b, g = self.bad, self.g

        def places(what, seconds):
            t = time.time()
            while (n := g.num("TcpUsed")) != self.places and time.time() - t < seconds:
                time.sleep(.5)
            self.say(n == self.places, f"{what}: its place for a connection is free after {time.time()-t:.0f} s", n)

        b.fault = "good"
        self.press("y")
        self.run(self.them, "test")
        places("a normal end", 3)
        b.fault, b.play = "play", lambda p: p.hold()
        self.press("ctrl-alt-c", after=4)
        o = self.run(self.them, "test")
        t = time.time()
        while b.error is None and time.time() - t < 5:
            time.sleep(.1)
        self.say("Stopped" in o and b.error is not None, f"Ctrl-Alt-C: the other computer notices after {time.time()-t:.1f} s", o)
        self.clean("Ctrl-Alt-C")
        places("Ctrl-Alt-C", 3)
        b.fault, b.play = "good", None
        self.forget()
        # a computer that doesn't answer the call: its queue is full
        with socket.create_server(("127.0.0.1", 0), backlog=0) as ear:
            port = ear.getsockname()[1]
            full = [socket.socket() for _ in range(4)]
            for s in full:
                s.setblocking(False)
                s.connect_ex(("127.0.0.1", port))
            self.press("ctrl-alt-c", after=4)
            o = self.run(f"a@10.0.2.2:{port}", "x")
            self.say("Stopped" in o, "Ctrl-Alt-C while calling", o)
            self.clean("Ctrl-Alt-C while calling")
            places("Ctrl-Alt-C while calling", 10)
            g.ask(f'CTask *bt=Spawn(&RunBack,"a@10.0.2.2:{port}","RunBack");Sleep(3000);rb=MStrPrint("%d",TcpUsed);Kill(bt);')
            time.sleep(1)
            self.clean("a task killed while calling")
            places("a task killed while calling", 10)
            for s in full:
                s.close()
        # a name server that doesn't answer
        def question():
            n = g.num("NetUDPOpen(0x0A000203,53)")
            g.ask(f"NetUDPClose({n});")
            return n

        before = question()
        g.ask("I64 dn1=net.dns1,dn2=net.dns2;net.dns1=net.dns2=0x0A000232;")    # nobody has this address
        self.press("ctrl-alt-c", after=3)
        o = self.run("a@slow.invalid", "x")
        g.ask("net.dns1=dn1;net.dns2=dn2;")
        time.sleep(11)
        n = question()
        self.say("Stopped" in o and n == before, "Ctrl-Alt-C while a name is looked up: the place for questions is free again", (n, o))
        # the updater's rule must not come between
        o = g.ask('CSshC *uc=SshcNew("a@b");upd.busy=TRUE;rb=MStrPrint("%d",SshcRuleAdd(uc,"10.0.2.2"));'
                  'upd.busy=FALSE;SshcEnd(uc);')
        self.say(o == "0", "no rule while an update has one", o)
        self.clean("after that")
        # while nobody types: only messages that the client deals with by itself
        self.sshd_again("RekeyLimit default 10\nLogLevel DEBUG1")
        g.order(f'"code %d\\n",Ssh("{self.me}");')
        self.until("$", 20)
        time.sleep(45)
        self.typed("echo still_$((1+1))")
        s = self.until("still_2", 5)
        self.say("still_2" in s, "a quiet terminal stays when the server wants new keys", s[:300])
        if "still_2" in s:
            self.typed("exit")
        o = g.answer(0, 60)
        self.say("code 0" in o, "and ends well", o)
        self.sshd_again()
        b.fault = "good"
        self.press("y")
        self.run(self.them, "test")
        b.fault, b.play = "play", lambda p: (p.send(b"\x50" + bad.st(b"keepalive@test") + b"\1"), time.sleep(40),
                                             p.data(b"awake"), time.sleep(3), p.end())
        g.order(f'"code %d\\n",Ssh("{self.them}");')
        s = self.until("awake", 60)
        o = g.answer(0, 60)
        self.say("awake" in s and "code 0" in o, "and when it asks for a sign of life and then says nothing for 40 s", o + s[:300])
        b.fault, b.play = "good", None
        self.forget()

    def part_put(self):
        """SshPut, when something goes wrong there. Programs of our own take the place of cat and mv."""
        g, d = self.g, self.folder / "up"
        d.mkdir(exist_ok=True)
        bin_ = self.folder / "bin"
        bin_.mkdir(exist_ok=True)
        old, small = b"the old file\n", self.big[:300000]
        g.do('I64 pz;U8 *pb=FileRead("C:/Home/Big.BIN",&pz);FileWrite("C:/Home/Up1.BIN",pb,300000);'
             'FileWrite("C:/Home/Up2.BIN",pb+1000,300000);Free(pb);')
        up = lambda here, there: g.do(f'"put %d\\n",SshPut("{self.me}","C:/Home/{here}.BIN","{there}");', 120)  # noqa: E731
        names = lambda: sorted(p.name for p in d.iterdir())  # noqa: E731
        # somebody's own file with the name that the first version used
        (d / "a").write_bytes(old)
        (d / "a.calicos-part").write_bytes(b"mine")
        o = up("Up1", f"{d}/a")
        self.say("put 1" in o and (d / "a").read_bytes() == small, "a file is replaced", o)
        self.say(names() == ["a", "a.calicos-part"] and (d / "a.calicos-part").read_bytes() == b"mine",
                 "a file with a name like ours stays", names())
        o = up("Up1", f"{d}/new")
        self.say("put 1" in o and (d / "new").stat().st_mode & 0o777 == 0o644, "a new file has the usual permissions",
                 o + oct((d / "new").stat().st_mode) if (d / "new").exists() else o)
        # the disk is full while the old file is being replaced: cat from a file writes 10 bytes and fails
        real = shutil.which("cat")
        (bin_ / "cat").write_text(f"#!/bin/sh\nif [ -f /dev/stdin ]; then head -c 10; exit 1; fi\nexec {real}\n")
        (bin_ / "cat").chmod(0o755)
        force = f"ForceCommand PATH={bin_}:$PATH; eval \"$SSH_ORIGINAL_COMMAND\""
        self.sshd_again(force)
        (d / "a").write_bytes(old)
        o = up("Up1", f"{d}/a")
        now = (d / "a").read_bytes()
        self.say(now == (small if "put 1" in o else old), "no room for a second copy there: the old file or the new one, whole",
                 o + repr(now[:20]))
        (bin_ / "cat").unlink()

        def instead(name, script):
            (bin_ / name).write_text("#!/bin/sh\n" + script.replace("REAL", shutil.which(name)) + "\n")
            (bin_ / name).chmod(0o755)
            (d / "a").write_bytes(old)

        instead("mv", "exit 1")
        o = up("Up1", f"{d}/a")
        self.say("put 0" in o and "not changed" in o and (d / "a").read_bytes() == old and len(names()) == 3,
                 "mv fails there: the old file stays, and nothing else", o + str(names()))
        instead("mv", 'REAL "$@"; exit 1')
        o = up("Up1", f"{d}/a")
        self.say("put 0" in o and "not changed" not in o and "isn't certain" in o and (d / "a").read_bytes() == small and len(names()) == 3,
                 "stopped just after the file was replaced: no promise about the old one", o + str(names()))
        instead("mv", 'for d; do :; done; [ -e "$d" ] || mkdir "$d"; exec REAL "$@"')
        o = up("Up1", f"{d}/late")
        self.say("put 0" in o and "not changed" in o and (d / "late").is_dir() and not list((d / "late").iterdir()) and len(names()) == 4,
                 "a folder of that name is made meanwhile: no success, and nothing in it", o + str([str(x) for x in d.rglob("*")]))
        for p in [*(d / "late").iterdir(), d / "late"]:
            p.rmdir() if p.is_dir() else p.unlink()
        instead("mv", 'case $1 in *T*) echo "mv: illegal option" >&2; exit 64;; esac; exec REAL "$@"')
        o = up("Up1", f"{d}/a")
        self.say("put 1" in o and (d / "a").read_bytes() == small and len(names()) == 3, "a mv that isn't GNU's", o + str(names()))
        (bin_ / "mv").unlink()
        instead("cp", "exit 1")
        (d / "a").chmod(0o640)
        o = up("Up1", f"{d}/a")
        (bin_ / "cp").unlink()
        self.say("put 1" in o and (d / "a").read_bytes() == small and (d / "a").stat().st_mode & 0o777 == 0o640 and len(names()) == 3,
                 "cp fails there: replaced all the same, with the same permissions", o + str(names()))
        (d / "a").write_bytes(old)
        (d / "a").chmod(0o200)
        o = up("Up1", f"{d}/a")
        mode = (d / "a").stat().st_mode & 0o777
        (d / "a").chmod(0o644)
        self.say("put 1" in o and (d / "a").read_bytes() == small and mode == 0o200 and len(names()) == 3,
                 "a file that can be written but not read", o + oct(mode) + str(names()))
        (d / "a").write_bytes(old)
        self.sshd_again('ForceCommand ulimit -f 50; eval "$SSH_ORIGINAL_COMMAND"')
        o = up("Up1", f"{d}/a")
        self.say("put 0" in o and (d / "a").read_bytes() == old and len(names()) == 3,
                 "no room for the new file there: the old file stays, and nothing else", o + str(names()))
        self.sshd_again()
        # other kinds of names
        (d / "link").symlink_to("a")
        o = up("Up1", f"{d}/link")
        self.say("put 1" in o and (d / "link").is_symlink() and (d / "a").read_bytes() == small, "through a link to a file", o)
        (d / "link").unlink()
        (d / "folder").mkdir()
        o = up("Up1", f"{d}/folder")
        self.say("put 0" in o and not list((d / "folder").iterdir()), "a folder of that name: refused", o)
        (d / "a").write_bytes(old)
        (d / "a").chmod(0o444)
        o = up("Up1", f"{d}/a")
        self.say("put 0" in o and (d / "a").read_bytes() == old, "a file that may not be written: refused", o)
        (d / "a").chmod(0o644)
        # two at the same time: none goes on before both have begun to write
        gate = self.folder / "gate"
        gate.mkdir(exist_ok=True)
        for p in gate.iterdir():
            p.unlink()
        instead("cat", f'touch {gate}/$$; n=0; while [ $(ls {gate} | wc -l) -lt 2 ] && [ $n -lt 200 ]; do sleep .1; n=$((n+1)); done; exec REAL "$@"')
        self.sshd_again(force)
        before = names()
        g.order(f'"put %d\\n",SshPut("{self.me}","C:/Home/Up1.BIN","{d}/two");')
        o2 = g.ask(f'rb=MStrPrint("put %d",SshPut("{self.me}","C:/Home/Up2.BIN","{d}/two"));', 60)
        o = g.answer(0, 60)
        now = (d / "two").read_bytes() if (d / "two").exists() else b""
        (bin_ / "cat").unlink()
        self.say("put 1" in o and "put 1" in o2 and len(list(gate.iterdir())) >= 2 and now in (small, self.big[1000:301000])
                 and names() == sorted(before + ["two"]), "two at the same time: one of them, whole, and nothing else",
                 o + o2 + str(len(now)) + str(names()))
        # the connection goes while the last step is under way
        mark = self.folder / "reached"
        mark.unlink(missing_ok=True)
        (d / "a").write_bytes(old)
        before = names()
        (bin_ / "mv").write_text(f"#!/bin/sh\ntouch {mark}\np=$(ps -o ppid= -p $PPID)\ncase $(ps -o comm= -p $p) in sshd*) kill -9 $p;; esac\nexec {shutil.which('mv')} \"$@\"\n")
        (bin_ / "mv").chmod(0o755)
        self.sshd_again(force)
        o = up("Up1", f"{d}/a")
        (bin_ / "mv").unlink()
        self.sshd_again()
        self.say("put 0" in o and "isn't certain" in o and mark.exists() and (d / "a").read_bytes() == small and names() == before,
                 "the connection goes at the last moment: no promise about the old file", o + str(names()))
        self.clean("after all that")

    def part_dead(self):
        """Nobody at the other end any more, and nobody says so. Takes long: these are real waits."""
        b, g = self.bad, self.g
        b.fault = "good"
        self.press("y")
        self.run(self.them, "test")
        t = time.time()
        o = self.run(self.me, "sleep 100; echo awake", 150)
        self.say("awake" in o and "code 0" in o, f"a command that is quiet for {time.time()-t:.0f} s is left alone", o)

        def quiet(p):
            while getattr(p, "pings", 0) < 3:
                p.event()
            p.data(b"still here\n")
            p.end(0)
        b.fault, b.play = "play", quiet
        t = time.time()
        o = self.run(self.them, "x", 100)
        self.say("still here" in o and "code 0" in o and 40 <= time.time() - t <= 60, f"three questions in {time.time()-t:.0f} s, each answered", o)
        b.fault, b.play = "play", lambda p: p.hold()
        for what, code in (("a command", f'SshRun("{self.them}","x")'), ("a terminal", f'Ssh("{self.them}")')):
            t = time.time()
            try:
                o = g.do(f'"code %d\\n",{code};', 130)
            except TimeoutError:
                o = "still waiting"
                g.key("ctrl-alt-c")
                g.answer(0, 30)
            self.say("doesn't answer" in o and "code -1" in o and 65 <= time.time() - t <= 90, f"{what}, when the other side is silent: ended after {time.time()-t:.0f} s", o)
            self.clean(what)
        b.fault, b.play = "good", None
        self.forget()

    def part_cable(self):
        """The cable is out, with something on its way"""
        g = self.g
        with socket.create_server(("127.0.0.1", 0)) as ear:
            port = ear.getsockname()[1]
            g.order(f'U0 (*dcb)()=Fs->task_end_cb;CSshC *dq=SshcNew("a@b:{port}");I64 dc,dt;SshcRuleAdd(dq,"10.0.2.2");'
                    f'dc=TCPConnect("10.0.2.2",{port});Sleep(3000);TCPSend(dc,"hello",5);dt=cnts.jiffies;'
                    'while (TCPFind(dc) && TCPFind(dc)->state==TCPS_OPEN && cnts.jiffies-dt<150*JIFFY_FREQ) Sleep(100);'
                    '"gone after %d s\\n",(cnts.jiffies-dt)/JIFFY_FREQ;"%s\\n",TCPError(dc);TCPAbort(dc);SshcShut(dq);Fs->task_end_cb=dcb;')
            ear.settimeout(20)
            sock = ear.accept()[0]
            time.sleep(1)
            g.monitor("set_link net off")
            time.sleep(158)
            g.monitor("set_link net on")
            o = g.answer(0, 100)
            sock.close()
        n = int((re.search(r"gone after (\d+) s", o) or [0, 999])[1])
        self.say(90 <= n <= 115, f"a connection whose cable is out is given up after {n} s", o)
        self.clean("after it")

    def part_card(self):
        """The network card takes nothing more, with something on its way"""
        g = self.g
        with socket.create_server(("127.0.0.1", 0)) as ear:
            port = ear.getsockname()[1]
            o = g.do(f'U0 (*dcb)()=Fs->task_end_cb;CSshC *dq=SshcNew("a@b:{port}");I64 dc,dt,ds=net.hw->driver->net_send;'
                     f'SshcRuleAdd(dq,"10.0.2.2");dc=TCPConnect("10.0.2.2",{port});Sleep(1000);'
                     'net_takes=TRUE;net.hw->driver->net_send=&NetNone;TCPSend(dc,"hello",5);dt=cnts.jiffies;Sleep(100);net_takes=FALSE;'
                     'while (TCPFind(dc) && TCPFind(dc)->state==TCPS_OPEN && cnts.jiffies-dt<130*JIFFY_FREQ) Sleep(100);'
                     'net.hw->driver->net_send=ds;'
                     '"gone after %d s\\n",(cnts.jiffies-dt)/JIFFY_FREQ;"%s\\n",TCPError(dc);TCPAbort(dc);SshcShut(dq);Fs->task_end_cb=dcb;', 200)
        n = int((re.search(r"gone after (\d+) s", o) or [0, 999])[1])
        self.say(90 <= n <= 115, f"a connection whose card takes nothing is given up after {n} s", o)
        self.clean("after it")

    def part_use(self):
        """What a person or a program notices"""
        b, g = self.bad, self.g
        # the firewall's list, when connections overlap
        o = g.ask('U0 (*ucb)()=Fs->task_end_cb;CSshC *ua=SshcNew("a@b"),*ub;I64 ui,uo=SshcRuleAdd(ua,"10.0.2.2"),um=0;'
                  'for (ui=0;ui<40;ui++) {ub=SshcNew("a@b");uo+=SshcRuleAdd(ub,"10.0.2.2");SshcShut(ua);ua=ub;um=MaxI64(um,fw.rule_num);}'
                  'SshcShut(ua);Fs->task_end_cb=ucb;rb=MStrPrint("%d of 41, %d",uo,um);')
        self.say(o == f"41 of 41, {self.rules+2}", "40 connections that overlap: the firewall's list doesn't grow", o)
        self.clean("after them")
        b.fault = "good"
        self.press("y")
        self.run(self.them, "test")
        # exactly the most, and one more
        most = 0x400000
        for extra in (0, 1):
            b.fault, b.play = "play", lambda p: (p.data((b"x"*99 + b"\n")*(most//100) + b"y"*(most % 100 + extra)), p.end(0))  # noqa: B023
            o = self.run(self.them, "test", 120)
            n = len(re.search(r"(y*)(\$|\n|code|$)", o[o.rfind("x")+1:].lstrip("\n"))[1])      # the window keeps only the end
            self.say(n == most % 100 and ("without an end" in o) == bool(extra) and f"code {-extra}" in o,
                     f"an answer of 4 MB and {extra} bytes: its last letters", f"{n} of {most % 100}" + o[-200:])

        def window(play):
            b.fault, b.play = "play", play
            g.order(f'"code %d\\n",Ssh("{self.them}");')
            self.until("ready", 20)

        def typed(n, seconds=10):
            t = time.time()
            while len(b.last.got) < n and time.time() - t < seconds:
                time.sleep(.2)
            time.sleep(.5)
            return b.last.got

        def listen(p):
            while True:
                p.event()
        # many keys at once
        window(lambda p: (p.data(b"ready"), listen(p)))
        g.ask("I64 ki;for (ki=0;ki<5000;ki++) PostMsg(sshc_all->task,MSG_KEY_DOWN,'a'+ki%26,0,0);")
        got = typed(5000)
        self.say(got == bytes(97 + i % 26 for i in range(5000)), "5000 keys at once: all arrive, in order", len(got))
        g.key("ctrl-alt-c")
        g.answer(0, 20)
        # the clipboard
        fill = lambda ch, n: (f'DocRst(sys_clip_doc,TRUE);U8 *cb=MAlloc({n}+1);MemSet(cb,{ch},{n});cb[{n}]=0;'  # noqa: E731
                              'DocPrint(sys_clip_doc,"%s",cb);Free(cb);')
        clip = 'DocRst(sys_clip_doc,TRUE);DocPrint(sys_clip_doc,"one $$$$5\n\ttw%co %%",0xC4);'
        want = "one $5\r\ttw─o %".encode()
        for mode, name, want in ((b"", "", want), (b"\x1b[?2004h", ", between its marks", b"\x1b[200~" + want + b"\x1b[201~")):
            window(lambda p: (p.data(mode + b"ready"), listen(p)))  # noqa: B023
            g.ask(clip)
            g.key("shift-insert")
            g.type("z")
            got = typed(len(want) + 1)
            self.say(got == want + b"z", f"Shift-Insert sends the clipboard{name}", got)
            for ch, size in (("'q'", 50000), ("0xC4", 20000)):       # the second: three bytes each
                g.ask(fill(ch, size))
                want = ("q" if size == 50000 else "─").encode() * size
                if mode:
                    want = b"\x1b[200~" + want + b"\x1b[201~"
                b.last.got = b""
                g.key("shift-insert")
                got = typed(len(want))
                self.say(got == want, f"a clipboard of {size} letters{name}", (len(got), len(want)))
            g.key("ctrl-alt-c")
            g.answer(0, 20)
        b.fault, b.play = "good", None
        # the program asks for something while the clipboard is being sent
        def asks(p):
            p.data(b"\x1b[?2004hready")
            while len(p.got) < 2000:
                p.event()
            p.data(b"\x1b[6n")
            listen(p)
        window(asks)
        g.ask(fill("'q'", 50000))
        g.key("shift-insert")
        want = b"\x1b[200~" + b"q"*50000 + b"\x1b[201~" + b"\x1b[1;6R"
        got = typed(len(want))
        self.say(got == want, "an answer of the screen comes after the pasted text", (len(got), got.find(b"\x1b[1;6R")))
        g.key("ctrl-alt-c")
        g.answer(0, 20)
        # many questions at once. 300000: more than it may send before we have answered some
        for many in (3000, 300000):
            window(lambda p: (p.send(b"\x5d" + bad.u32(0) + bad.u32(1 << 22)), p.data(b"\x1b[5n"*many + b"ready"), listen(p)))  # noqa: B023
            got = typed(4*many, 60)
            self.say(got == b"\x1b[0n"*many, f"{many} questions to the screen: each gets its answer", len(got))
            g.key("ctrl-alt-c")
            g.answer(0, 20)
        # no memory for the clipboard
        window(lambda p: (p.data(b"ready"), listen(p)))
        g.ask('DocRst(sys_clip_doc,TRUE);DocPrint(sys_clip_doc,"x");CDocEntry *ge=sys_clip_doc->head.next;while (ge->type_u8!=DOCT_TEXT) ge=ge->next;'
              "U8 *gt=ge->tag,*gb=MAlloc(330000001);MemSet(gb,'q',330000000);gb[330000000]=0;ge->tag=gb;", 60)
        g.key("shift-insert")
        o = g.answer(0, 30)
        locked = g.ask('ge->tag=gt;Free(gb);rb=MStrPrint("%d",Bt(&sys_clip_doc->locked_flags,DOClf_LOCKED));LBtr(&sys_clip_doc->locked_flags,DOClf_LOCKED);')
        self.say("code -1" in o and locked == "0", "no memory for a huge clipboard: the clipboard isn't locked", locked + o)
        self.clean("after that")
        b.fault, b.play = "good", None
        # how the program there ended
        for end, want in (("exit 7", "ended with the code 7"), ("kill -9 $$", "signal KILL")):
            g.order(f'"code %d\\n",Ssh("{self.me}");')
            self.until("$", 20)
            self.typed(end)
            o = g.answer(0, 30)
            self.say(want in o, f"{end}: said at the end", o)
        b.fault, b.play = "play", lambda p: (p.data(b"ready"), p.end(3221225477))
        o = self.run(self.them, "x")
        self.say("code 3221225477" in o, "an exit code of 32 bits", o)
        b.fault, b.play = "good", None
        # a list that can't be written, or read
        nofile = 'CDrv *nd=Let2Drv(\'C\');nd->fat_no_mirror=TRUE;'
        o = g.do(nofile + f'SshForget("10.0.2.2:{b.port}");nd->fat_no_mirror=FALSE;')
        self.say("is forgotten" not in o and "can't be" in o, "SshForget on a disk that can't be written", o)
        o = self.run(self.them, "x")
        self.say("answer to x" in o, "and the key is still known", o)
        self.forget()
        o = g.do(f'SshForget("10.0.2.2:{b.port}");')
        self.say("wasn't known" in o, "SshForget", o)
        hosts = "::/etc/ssh/KnownHosts.TXT"
        o = g.do(f'I64 hz;U8 *hb=FileRead("{hosts}",&hz);Del("{hosts}");DirMk("{hosts}");SshForget("10.0.2.2:{b.port}");'
                 f'Del("{hosts}",,TRUE);"back %d\\n",FileWrite("{hosts}",hb,hz)!=0;')
        self.say("can't be read" in o and "known" not in o and "back 1" in o, "SshForget when the list can't be read", o)
        # the screen when the window gets smaller
        shots = (("the shell's screen under a program for the whole screen", b"one\r\ntwo\r\nsh> \x1b[?1049h\x1b[10;1Hbelow", b"\x1b[?1049lX", "one\ntwo\nsh> X"),
                 ("the cursor after such a program, at the bottom", b"1\r\n2\r\n3\r\n4\r\n5\r\n6\r\nsh> \x1b[?1049h\x1b[H", b"\x1b[?1049lX",
                  "3\n4\n5\n6\nsh> X"),
                 ("the shell's last line under an older program", b"1\r\n2\r\n3\r\n4\r\n5\r\n6\r\nsh> \x1b[?1047h\x1b[H", b"\x1b[?1047lX",
                  "X\n4\n5\n6\nsh>"))
        for name, one, two, want in shots:
            o = g.ask('CVt *sv=VtNew(20,10,TRUE);U8 *s1="%s",*s2="%s";VtFeed(sv,s1,StrLen(s1));VtSize(sv,20,5,TRUE);'
                      'VtFeed(sv,s2,StrLen(s2));rb=VtDump(sv);VtDel(sv);' % tuple(
                          "".join(f"\\x{c:02X}" for c in x) for x in (one, two)))
            got = "\n".join(line.rstrip() for line in o.splitlines()).rstrip("\n")
            self.say(got == want, name, repr(got))

    def part_large(self):
        """Files that are too large to send"""
        g = self.g
        # a file that is too large here: it must not even be read
        o = g.do('U8 *lb=CAlloc(17000000);FileWrite("C:/Home/Large.BIN",lb,17000000);Free(lb);CBlkDev *lc=Let2Drv(\'C\')->bd;'
                 'disk_cb=lc->RAM_dsk;lc->RAM_dsk=&DiskCount;'
                 'DskCacheInvalidate(Let2Drv(\'C\'));disk_n=0;Free(FileRead("C:/Home/Large.BIN"));"whole %d\\n",disk_n;'
                 f'DskCacheInvalidate(Let2Drv(\'C\'));disk_n=0;"put %d\\n",SshPut("{self.me}","C:/Home/Large.BIN","/tmp/calicos-large");"read %d\\n",disk_n;'
                 'lc->RAM_dsk=disk_cb;Del("C:/Home/Large.BIN");')
        whole, part = (int((re.search(w + r" (\d+)", o) or [0, -1])[1]) for w in ("whole", "read"))
        self.say("too large" in o and "put 0" in o and whole > 30000 and 0 <= part < 10000,
                 f"a file of 17 MB isn't sent, and not read: {part} blocks, not {whole}", o)
        # a packed one that says it is 900 MB
        g.do('U8 *lb=CAlloc(100000);FileWrite("C:/Home/Pack.BIN.Z",lb,100000);')
        o = g.do(f'"put %d\\n",SshPut("{self.me}","C:/Home/Pack.BIN.Z","{self.folder}/packed");')
        self.say("put 1" in o and (self.folder / "packed").read_bytes() == bytes(100000), "a packed file is sent unpacked", o)
        g.do('CFile *pf=FOpen("C:/Home/Pack.BIN.Z","w+");U8 *pk=MAlloc(512);FBlkRead(pf,pk,0,1);pk(CArcCompress *)->expanded_size=900000000;'
             'FBlkWrite(pf,pk,0,1);FClose(pf);')
        again = f'SshPut("{self.me}","C:/Home/Pack.BIN.Z","{self.folder}/packed")'
        o = g.do(f'"put %d\\n",{again};')
        self.say("put 0" in o and "too large" in o, "a small packed file that would be 900 MB", o)
        o = g.do(f'I64 hu=Fs->data_heap->used_u8s,hi;for (hi=0;hi<10;hi++) {again};"more %d\\n",Fs->data_heap->used_u8s-hu;')
        n = int((re.search(r"more (-?\d+)", o) or [0, 999999])[1])
        self.say(n < 20000, f"10 times that leaves {n} bytes behind", o)
        o = g.do('Del("C:/Home/Pack.BIN.Z");')

    # ---- the screen, compared with tmux

    def screens_make(self):
        res = [("letters, wrapping, tabs", b"abc\tdef\r\n" + b"0123456789"*17 + b"\r\nx\x08y\x07z\r\n", 80, 24, None),
               ("lines and accents", "┌──┬──┐\r\n│é │ü │\r\n╞══╪══╡\r\n└──┴──┘ ½ ± ░▒▓█ α\r\n".encode(), 80, 24, None),
               # Here tmux and xterm differ. These follow xterm.
               ("the old line set", b"\x1b(0lqqk\r\nx  x\r\nmqqj\x1b(B ok\x0e\x1b)0qq\x0f\r\n", 80, 24,
                "┌──┐\n│  │\n└──┘ ok──"),
               ("lines are only deleted inside the scrolling part", b"a\r\nb\r\nc\r\nd\x1b[3;4r\x1b[2;1H\x1b[M\x1b[3;1H\x1b[MX",
                80, 24, "a\nb\nX"),
               ("after a deleted line the cursor is at the left", b"a\r\nbcd\x1b[MX", 80, 24, "a\nX"),
               ("places counted from the scrolling part", b"\x1b[3;5r\x1b[?6h\x1b[HX\x1b[2;3HY\x1b[99;1HZ\x1b[?6l\x1b[HA", 80, 24,
                "A\n\nX\n  Y\nZ"),
               ("back from the last column", b"x"*80 + b"\bA\r\n" + b"y"*80 + b"\x1b[DB\r\n" + b"z"*80 + b"C", 80, 24,
                "x"*78 + "Ax\n" + "y"*78 + "By\n" + "z"*80 + "\nC"),
               ("a cursor that is kept in the last column", b"x"*80 + b"\x1b7\r\x1b8F\r\n" + b"y"*80 + b"\x1b[?1049h\x1b[H\x1b[?1049lG", 80, 24,
                "x"*80 + "\nF\n" + "y"*80 + "\nG"),
               ("letters that push others on", b"world\r\nzz\x1b[H\x1b[4hhello \x1b[1;80HAB\x1b[4l", 80, 24,
                "hello world" + " "*68 + "A\nBzz"),
               ("more blanks than the line has", b"abcdef\x1b[1;3H\x1b[9999@X", 80, 24, "abX")]
        for seed in range(12):
            res.append((f"random commands {seed}", b"".join(self.noise(seed)), 80, 24, None))
        return res

    def noise(self, seed):
        r = random.Random(seed)
        n = lambda m: r.choice(("", str(r.randint(0, m)), str(r.randint(0, m)), "9999"))  # noqa: E731
        out = []
        for _ in range(900):
            k = r.random()
            if k < .45:
                out.append("".join(r.choice("abcdefgh XYZ0123") for _ in range(r.randint(1, 30))))
            elif k < .55:
                out.append(r.choice(("\r\n", "\n", "\r", "\b", "\t", "\x1bM", "\x1bD", "\x1bE")))
            elif k < .65:
                out.append(f"\x1b[{n(26)};{n(85)}H")
            elif k < .70:
                a = r.randint(1, 20)
                out.append(f"\x1b[{a};{r.randint(a+1, 24)}r")
            elif k < .72:
                out.append("\x1b[r")
            elif k < .75:
                out.append(f"\x1b[{r.choice((0, 1, 31, 42, 7, 27, '38;5;120', '48;2;10;20;200', '1;4;93'))}m")
            elif k < .77:
                out.append(r.choice(("\x1b7", "\x1b8")))
            elif k < .82:
                out.append(f"\x1b[{r.choice(('', '0', '1', '2'))}{r.choice('JK')}")
            elif k < .87:                                # tmux and xterm agree inside the scrolling part only
                a = r.randint(1, 20)
                b = r.randint(a+1, 24)
                out.append(f"\x1b[{a};{b}r\x1b[{r.randint(a, b)};{r.randint(1, 80)}H\x1b[{n(12)}{r.choice('LM')}\r")
            elif k < .89:
                out.append(f"\x1b[{r.randint(1, 12)}@")
            else:
                out.append(f"\x1b[{n(12)}{r.choice('ABCDEFGdPXST')}")
        # After a letter in the last column, tmux counts from one place further right than xterm
        return [(f"\x1b[{r.randint(1, 80)}G" if part[-1] in "\bABCDEFdPX@JK" else "").encode() + part.encode() for part in out]

    def tmux(self, data, cols, rows):
        """The same bytes on tmux's screen, as text."""
        f = self.folder / "stream"
        f.write_bytes(data)
        t = ["tmux", "-L", f"calicos-test-{os.getpid()}", "-f", "/dev/null"]
        subprocess.run([*t, "-u", "new-session", "-d", "-x", str(cols), "-y", str(rows),
                        f"stty raw -echo; cat '{f}'; printf '\\033]2;finished\\007'; sleep 100"], check=True)
        try:
            subprocess.run([*t, "set", "-g", "status", "off"], check=True)
            for _ in range(100):
                time.sleep(.05)
                title = subprocess.run([*t, "display", "-p", "#{pane_title} #{pane_width}x#{pane_height}"],
                                       capture_output=True, text=True).stdout
                if title.startswith("finished"):
                    break
            return title.strip(), subprocess.run([*t, "capture-pane", "-p"], capture_output=True, text=True).stdout
        finally:
            subprocess.run([*t, "kill-server"], capture_output=True)

    def part_screen(self):
        for i, (name, data, cols, rows, known) in enumerate(self.streams):
            title, want = (f"finished {cols}x{rows}", known) if known else self.tmux(data, cols, rows)
            got = self.g.ask(f'CVt *v{i}=VtTest("::/Home/V{i}.BIN",{cols},{rows});rb=VtDump(v{i});VtDel(v{i});')
            a = [line.rstrip() for line in got.encode("latin-1").decode("cp437").splitlines()]
            b = [line.rstrip() for line in want.expandtabs(8).splitlines()]
            b += [""]*(rows - len(b))
            wrong = [(y, p, q) for y, (p, q) in enumerate(zip(a, b)) if p != q]
            self.say(title == f"finished {cols}x{rows}" and len(a) == rows and not wrong, f"{'screen' if known else 'as in tmux'}: {name}",
                     (title, wrong[:3]))
        self.bad.play = lambda p: (p.data(b"\x1b[Hx" + b"\x1b[9999b\x1b[9999L\x1b[9999S"*30000),
                                   p.data(b"\x1bcquiet"), time.sleep(3), p.end())
        self.bad.fault = "play"
        self.press("y")
        self.g.order(f'"code %d\\n",Ssh("{self.them}");')
        time.sleep(3)
        slow, t, seen = 0, time.time(), ""
        while time.time() - t < 60 and "quiet" not in seen:
            t1 = time.time()
            seen = self.screen()
            slow = max(slow, time.time() - t1)
            time.sleep(.1)
        self.g.answer(0, 60)
        self.say("quiet" in seen and slow < 2, f"90000 commands that are much work: {time.time()-t:.0f} s, the rest of "
                 f"CalicOS waited at most {slow:.1f} s")
        # what no program sends on purpose
        r = random.Random(99)
        start = [b"\x1b[", b"\x1b]", b"\x1bP", b"\x1b(", b"\x1b[?", b"\xf0", b"\xe2\x94", b"\x1b[38:2:", b"\x1b[;;;;"]
        junk = b"".join(r.choice(start) + bytes(r.choice(b"0123456789;:?>!$ hlmrHJKLMPXSTbncu@ABCDdg\x07\x1b\x18\x9b\xff")
                                                for _ in range(r.randint(0, 40))) for _ in range(30000))
        self.bad.play = lambda p: (p.data(junk), p.data(b"\x1bc\x1b[2J\x1b[Hquiet"), time.sleep(3), p.end())
        self.bad.fault = "play"
        self.press("y")
        t = time.time()
        self.g.order(f'"code %d\\n",Ssh("{self.them}");')
        seen = ""
        while time.time() - t < 90 and "quiet" not in seen:
            time.sleep(1)
            seen = self.g.ask("rb=NULL;if (sshc_all) rb=VtDump(sshc_all->vt);")
        o = self.g.answer(0, 60)
        self.say("quiet" in seen and "code 0" in o, f"{len(junk)>>10} KB of nonsense in {time.time()-t:.0f} s: still well",
                 o + seen[:300])
        self.bad.fault, self.bad.play = "good", None

    # ---- the terminal

    def screen(self):
        return self.g.ask("rb=NULL;if (sshc_all) rb=VtDump(sshc_all->vt);")

    def until(self, what, seconds=15):
        t = time.time()
        s = ""
        while time.time() - t < seconds:
            s = self.screen()
            if what in s:
                return s
            time.sleep(.3)
        return s

    def part_term(self):
        g = self.g
        g.order(f'"code %d\\n",Ssh("{self.me}");')
        self.until("$", 20)
        self.typed("exec bash --norc --noprofile")
        time.sleep(1)
        self.typed("PS1='ready$ '; clear")
        s = self.until("ready$")
        self.say("ready$" in s, "a shell in the window", s[:300])
        self.typed("stty size; echo $TERM; stty -a | grep -o 'erase = ..'; echo a_$((6*7))")
        s = self.until("a_42")
        size = g.ask('rb=MStrPrint("%d %d",sshc_all->vt->rows,sshc_all->vt->cols);')
        self.say(f"\n{size} " in s and "xterm-256color" in s and "erase = ^?" in s, f"the window's size is told: {size}", s[:900])
        g.shot("shell")
        g.type("echo wrong")
        g.key("ctrl-a", "ctrl-k")
        self.typed("echo 'left'")
        s = self.until("left\n")
        g.type("echo ac")
        g.key("left")
        g.type("b")
        g.key("right", "d", "backspace", "ret")
        s = self.until("\nabc ")
        self.say("\nabc " in s, "arrows, Backspace, Ctrl keys", s[:900])
        self.typed("sleep 100")
        time.sleep(1)
        g.key("ctrl-c")
        self.typed("echo go_$((1+1))")
        self.say("go_2" in self.until("go_2"), "Ctrl-C stops a program there")
        self.typed("yes")
        time.sleep(2)
        g.key("ctrl-c")
        t = time.time()
        time.sleep(1)
        self.typed("clear; echo st_$((1+1))op")
        self.say("st_2op" in self.until("st_2op", 20), f"Ctrl-C stops a flood of lines, seen after {time.time()-t:.0f} s")
        # full-screen programs
        self.typed(f"seq 500 > /tmp/calicos-ssh-test-{os.getpid()}; less /tmp/calicos-ssh-test-{os.getpid()}")
        s = self.until(f"calicos-ssh-test-{os.getpid()} ")
        g.key("spc")
        time.sleep(1)
        g.key("shift-g")
        s = self.until("500 ")
        self.say("\n500 " in s and "(END)" in s, "less: Space, G", s[-400:])
        g.key("pgup")
        time.sleep(1)
        s = self.screen()
        self.say("\n500 " not in s, "less: PageUp", s[-400:])
        g.shot("less")
        g.key("q")
        self.typed("top -d 1")
        s = self.until("load average")
        time.sleep(2)
        g.shot("top")
        s = self.screen()
        self.say("load average" in s and "PID" in s and "%CPU" in s, "top", s[:300])
        g.key("q")
        time.sleep(.5)
        self.typed(f"vim -u NONE /tmp/calicos-ssh-test-{os.getpid()}")
        self.until("500L")
        g.key("i")
        g.type("hello ")
        g.key("esc")
        time.sleep(1.2)
        g.key("down", "down", "d", "d")
        time.sleep(.5)
        s = self.screen()
        self.say("hello 1 " in s and "\n3 " not in s and "\n4 " in s, "vim: typing, Esc, arrows, dd", s[:400])
        g.shot("vim")
        g.type(":wq")
        g.key("ret")
        time.sleep(.5)
        self.typed(f"clear; head -n 3 /tmp/calicos-ssh-test-{os.getpid()}; rm /tmp/calicos-ssh-test-{os.getpid()}")
        s = self.until("hello 1")
        self.say("hello 1 " in s and "\n4 " in s, "and what vim saved", s[:300])
        self.typed("python3 -c \"import curses as c;c.wrapper(lambda s:(s.box(),s.addstr(3,3,str(s.getmaxyx())),"
                   "[s.addstr(5,3,str(s.getch())+'  ') for i in range(4)]))\"")
        self.until("(", 10)
        time.sleep(1)
        g.key("f5")
        time.sleep(.6)
        s1 = self.screen()
        g.key("home")
        time.sleep(.6)
        s2 = self.screen()
        self.say(" 269 " in s1 and " 262 " in s2 and s1[0] == "\xda", "curses: a frame, F5, Home", s1[:500])
        g.shot("curses")
        g.key("a", "a")
        if shutil.which("htop"):
            self.typed("htop")
            s = self.until("F10Quit")
            time.sleep(1.5)
            self.say("PID" in s and "F1Help" in s, "htop", s[:900])
            g.shot("htop")
            g.key("f10")
            time.sleep(.5)
        self.typed(f"clear; tmux -L calicos-test2-{os.getpid()} -f /dev/null new -s calicos")
        self.until("[calicos]")
        g.key("ctrl-b", "shift-apostrophe")     # two halves
        time.sleep(1.5)
        self.typed("echo half_$((1+1))")
        s = self.until("half_2")
        self.say("half_2" in s and "[calicos]" in s and "\xc4"*20 in s, "tmux, in two halves", s)
        g.shot("tmux")
        self.typed("tmux kill-server")
        self.until("exited")
        if self.claude:                         # only its first screen: with no settings it can do nothing yet
            self.typed(f"clear; cd {self.folder}/files; CLAUDE_CONFIG_DIR={self.folder}/claude {self.claude}")
            self.until("elcome", 40)
            time.sleep(6)
            g.shot("claude")
            g.key("ctrl-c", "ctrl-c", pause=.3)
            time.sleep(3)
            g.key("ctrl-c", "ctrl-c", pause=.3)
            time.sleep(1)
            print("note see claude.ppm")
        # another size
        self.typed("clear")
        g.ask("CTask *tt=sshc_all->task;WinHorz(tt->win_left,tt->win_left+49,tt);WinVert(tt->win_top,tt->win_top+19,tt);")
        time.sleep(1)
        self.typed("clear; stty size; tput cols")
        s = self.until("50")
        self.say("\n10 50 " in "\n" + s, "a smaller window: the size is told again", s[:300])
        self.typed("seq 300")
        self.until("299")           # not 300: that is in the line just typed, and lines that still come move the view
        time.sleep(.5)
        g.key("shift-pgup")
        time.sleep(1)
        n = g.num("sshc_all->vt->view")
        self.say(n == 9, "Shift-PageUp looks back", n)
        g.shot("back")
        self.typed("exit")
        o = g.answer(0, 20)
        self.say("closed" in o and "code 0" in o, "exit ends it", o)
        self.clean("after the terminal")
        # hanging up
        g.order(f'"code %d\\n",Ssh("{self.me}",TRUE);')
        self.until("$", 20)
        size = g.ask('rb=MStrPrint("%d %d",sshc_all->vt->rows,sshc_all->vt->cols);')
        self.say(size == "30 80", f"without a frame: {size}", size)
        g.shot("whole")
        g.key("ctrl-alt-c")
        o = g.answer(0, 20)
        self.say("Stopped" in o and "closed" in o, "Ctrl-Alt-C hangs up", o)
        self.clean("after hanging up")
        g.shot("after")

    def typed(self, text):
        for c in text:
            self.g.key(key_of(c), pause=0.03)
        self.g.key("ret")
        time.sleep(.3)

    def part_end(self):
        """The window is closed while connected"""
        self.g.order(f'Ssh("{self.me}");')
        self.until("$", 20)
        self.g.ask("Kill(sshc_all->task,FALSE);Sleep(1500);")
        self.places -= 1        # the window's task also had this test's own connection, which ends with it
        self.clean("the window was closed")
        self.g.shot("closed")
        time.sleep(1)
        log = (self.folder / "sshd/log").read_text()
        self.say(log.count("Starting session: shell") >= 1, "the other computer saw it")
        no_key = self.g.log()
        self.say("CalicOS-SSH-key" not in no_key, "the log has no key")
        self.say("Compile error" not in no_key and "xcept:" not in no_key.replace("Except:Break", ""), "no errors in the log",
                 no_key[-600:])


def key_of(c):
    from tools.qtype import key
    return {"$": "shift-4", "^": "shift-6", "@": "shift-2", "|": "shift-backslash", "~": "shift-grave_accent",
            "`": "grave_accent", "?": "shift-slash"}.get(c) or key(c)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("--inject", action="store_true")
    p.add_argument("--weak", action="store_true")
    p.add_argument("--claude", action="store_true", help="also take a picture of Claude Code's first screen")
    p.add_argument("--fault", default="", help="only the broken answers with this in their name")
    p.add_argument("--only", default="run,bad,copy,put,left,dead,cable,card,use,large,screen,term,end")
    args = p.parse_args()
    t = Tests(args)
    began = time.time()
    try:
        t.part_key()
        t.part_first()
        for part in args.only.split(","):
            print("----", part)
            getattr(t, "part_" + part)()
    except Exception:
        t.g.shot("trouble")
        raise
    finally:
        t.g.stop()
        t.sshd.terminate()
        (t.folder / "disk.raw").unlink(missing_ok=True)
    print(f"{time.time()-began:.0f} s;", f"{t.failed} failed" if t.failed else "all passed")
    return bool(t.failed)


if __name__ == "__main__":
    sys.exit(main())

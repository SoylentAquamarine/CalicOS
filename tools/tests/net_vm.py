#!/usr/bin/env python3
"""The network's weak spots in QEMU: python3 -B tools/tests/net_vm.py IMAGE [--inject] [--only PART,...]

arp    asking who has an address, telling the others, hearing of a clash       places  calls nobody takes
reuse  many short SSH commands in a row       owner  the program with a connection is stopped
over   more output than the client has room for, in one packet of lines        torn    a packet sent in part
dead   the other side has gone, and a caller that never logs in (8 minutes)
quiet  a silent session, and a long command that lets nothing else run (5 minutes)
gone   a session whose computer has gone (2 minutes)       idle  half an hour of silence, with the clock moved
packets NetTest.HC
tcp    NetTCPTest.HC                          last   DHCP from another server, an address that is taken
rule   the firewall's rule goes before the connection does      busy   the card takes nothing for a while
update the updater's connections
Each part starts where the one before it stopped; "last" must be the last one. "idle" comes before "places": QEMU's network
goes on calling for 75 s for a caller who was turned away there and has long gone. Only QEMU's own network is used.
--inject: put this worktree's network files into the copy of the image.
"""
import argparse
import os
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
from tools import net_tcp_server as server  # noqa: E402
from tools.tests.ssh_guest import Guest  # noqa: E402
from tools.tests.ssh_server_vm import keys_file  # noqa: E402

HELP = r'''
I64 nv_port=0,nv_qn=0,nv_x;	//Frames of TCP port nv_port disappear. nv_q: a frame that is to arrive
U8 nv_q[2048];
Bool (*nv_send)(CHwDev *hw,U8 *buf,I64 size);
I64 (*nv_recv)(CHwDev *hw,U8 *dst,I64 max);
Bool NvHit(U8 *b,I64 n)
{
  if (!nv_port || n<54 || b[12]!=8 || b[13] || b[23]!=6) return FALSE;
  return (b[34]<<8|b[35])==nv_port || (b[36]<<8|b[37])==nv_port;
}
Bool NvSend(CHwDev *hw,U8 *buf,I64 size)
{
  if (NvHit(buf,size)) return TRUE;
  return (*nv_send)(hw,buf,size);
}
I64 NvRecv(CHwDev *hw,U8 *dst,I64 max)
{
  I64 n=nv_qn;
  if (n) {
    MemCpy(dst,nv_q,n);
    nv_qn=0;
    return n;
  }
  n=(*nv_recv)(hw,dst,max);
  if (n>0 && NvHit(dst,n)) return -1;
  return n;
}
U0 NvHook()
{
  nv_send=net.hw->driver->net_send;
  nv_recv=net.hw->driver->net_recv;
  net.hw->driver->net_send=&NvSend;
  net.hw->driver->net_recv=&NvRecv;
}
U0 NvLift(I64) {Sleep(33000);nv_port=0;}
U0 NvRule(U8 *proto,I64 port)
{
  U8 *st=MStrPrint("allow %s 10.0.2.2 %d test",proto,port);
  if (FwParseLine(st,&fw_rules[fw.rule_num])) fw.rule_num++;
  Free(st);
}
I64 TcpUsed()
{//Places for connections that nobody else can have now
  I64 i,n=0;
  for (i=0;i<TCP_NUM;i++)
    if (tcp_conns[i].state && !(tcp_conns[i].state==TCPS_WAIT && tcp_conns[i].closed)) n++;
  return n;
}
I64 UdpKept()
{//Places for questions that never become free by themselves
  I64 i,n=0;
  for (i=0;i<NET_UDP_NUM;i++)
    if (net_udp[i].open && !net_udp[i].until) n++;
  return n;
}
I64 NvAsk(I64 src,I64 dst) {return NetSendFrame(net_tx,NetBuildARP(net_tx,NET_BUF,1,net.mac,src,0,dst));}
I64 nv_sends=0,nv_conn=-1;	//What the firewall did with the rule taken away, and what it cost
U8 *nv_err=NULL;
I64 NvRuleFind(I64 port)
{
  I64 i;
  for (i=0;i<fw.rule_num;i++)
    if (fw_rules[i].port==port) return i;
  return -1;
}
U0 NvRuleOff(I64 port)
{//It stays in its place but fits nothing
  I64 i=NvRuleFind(port);
  if (i>=0) fw_rules[i].proto=0xFF;
}
U0 NvRuleOn(I64 port)
{
  I64 i=NvRuleFind(port);
  if (i>=0) fw_rules[i].proto=NET_TCP;
}
F64 NvCost(I64 ms)
{//Microseconds for one round of the connections' clock, called once more each millisecond
  I64 i,t0,sum=0;
  for (i=0;i<ms;i++) {
    t0=GetTSC;
    TCPTick;
    sum+=GetTSC-t0;
    Sleep(1);
  }
  return ToF64(sum)*1000000/cnts.time_stamp_freq/ms;
}
I64 NvLines()
{//Lines about the firewall in the log, whatever number they name
  U8 *st=SysLogTxt,*s=st;
  I64 n=0;
  while (s=StrMatch("Not let ",s)) {n++;s++;}
  Free(st);
  return n;
}
I64 NvBusy(CHwDev *,U8 *,I64) {nv_sends++;return FALSE;}
U0 NvTalk(I64 port)
{//Sends without an end, and remembers why it stopped
  U8 *b=CAlloc(4096);
  nv_conn=TCPConnect("10.0.2.2",port);
  while (TCPSend(nv_conn,b,4096)==4096);
  nv_err=TCPError(nv_conn);
  TCPClose(nv_conn);
  while (TRUE) Sleep(1000);
}
U0 NvListen(I64 port)
{//Only waits for what comes
  U8 b[512];
  nv_conn=TCPConnect("10.0.2.2",port);
  while (TCPRecv(nv_conn,b,512,60000)>0);
  nv_err=TCPError(nv_conn);
  TCPClose(nv_conn);
  while (TRUE) Sleep(1000);
}
U0 NvCall(I64 port) {TCPConnect("10.0.2.2",port);while (TRUE) Sleep(1000);}
U0 NvFetch(I64 port)
{
  try NetFetch("10.0.2.2",,port);
  catch Fs->catch_except=TRUE;
  while (TRUE) Sleep(1000);
}
U0 NvTime(I64) {NtpAsk(0x0A000202,&nv_x);while (TRUE) Sleep(1000);}
U0 NvSay(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv),*s=st;
  I64 i;
  while (*s) {
    for (i=0;i<1000000 && !(InU8(0x3FD)&0x20);i++);
    OutU8(0x3F8,*s++);
  }
  Free(st);
}
U0 NvTake(U8 *ip)
{
  net_cfg.auto_ip=FALSE;
  StrCpy(net_cfg.ip,ip);
  StrCpy(net_cfg.mask,"255.255.255.0");
  *net_cfg.gate=0;
  NetCfgStart;
  Sleep(3000);
  NvSay("NV take %s: state %d address %08X\n",ip,net_cfg_state,net.ip);
}
U0 NvLast(I64)
{//Our orders come over the network too, so the answers leave through the serial port
  I64 n=net_cfg_losses;
  net.dns1=0x0A000209;
  net_cfg_offer.server=0x0A00024D;	//Our server has gone. Another one is there
  net_cfg_offer.lease=80;
  net_cfg_lease_t0=cnts.jiffies-72*JIFFY_FREQ;
  net_cfg_rebind=FALSE;
  NetCfgGo(NC_RENEW);
  Sleep(12000);
  NvSay("NV rebind: lost %d server %08X lease %d\n",net_cfg_losses-n,net_cfg_offer.server,net_cfg_offer.lease);
  NvTake("10.0.2.2");
  NvTake("10.0.2.50");
  NvSay("NV end\n");
}
'''


class Tests:
    def __init__(self, args):
        self.folder = ROOT / "build/net_vm" / args.name
        shutil.rmtree(self.folder, ignore_errors=True)
        self.folder.mkdir(parents=True)
        self.failed = 0
        with socket.create_server(("127.0.0.1", 0)) as s:
            self.port = s.getsockname()[1]
        subprocess.run([sys.executable, "-B", ROOT / "tools/net_vectors.py", self.folder / "Vectors.BIN"], check=True,
                       stdout=subprocess.DEVNULL)
        extra = [(f"Home/{n}", (self.folder / n).read_bytes()) for n in ("Vectors.BIN", "Vectors2.BIN")]
        extra += [("etc/ssh/Keys.HC", keys_file(self.folder)), ("Home/Nv.HC", HELP.encode())]
        self.g = g = Guest(args.image.resolve(), self.folder, args.inject, extra=extra,
                           nic=f"user,model=e1000,id=net,hostfwd=tcp:127.0.0.1:{self.port}-:22")
        g.ask('Adam("#include \\"::/Home/Nv\\";NvHook;");Sleep(3000);')
        log = g.log()
        self.say("Compile error" not in log and g.num("nv_send!=NULL") == 1, "no compile errors at the start", log)
        self.ear = socket.create_server(("127.0.0.1", 0))
        self.ear.settimeout(20)
        self.eport = self.ear.getsockname()[1]
        g.ask(f'NvRule("tcp",{self.eport});NvRule("udp",123);')
        for _ in range(60):
            if "ssh-ok" in self.ssh('"ssh-ok\\n";').stdout:
                break
            time.sleep(1)
        else:
            raise RuntimeError("no SSH")
        self.places()
        self.base = g.num("TcpUsed")

    def say(self, ok, what, more=""):
        self.failed += not ok
        print("ok  " if ok else "FAIL", what, "" if ok else str(more)[-900:], flush=True)

    def argv(self, *command):
        return ["ssh", "-F", "none", "-p", str(self.port), "-i", self.folder / "user", "-o", "IdentitiesOnly=yes", "-o",
                "IdentityAgent=none", "-o", f"UserKnownHostsFile={self.folder}/known", "-o", "GlobalKnownHostsFile=none",
                "-o", "HostKeyAlias=calicos", "-o", "BatchMode=yes", "-o", "LogLevel=ERROR", "temple@127.0.0.1", *command]

    def ssh(self, *command, text=None, seconds=60):
        try:
            return subprocess.run(self.argv(*command), input=text, capture_output=True, text=True, timeout=seconds,
                                  encoding="latin-1")
        except subprocess.TimeoutExpired as e:
            return subprocess.CompletedProcess(e.cmd, 999, (e.stdout or b"").decode("latin-1"),
                                               f"nothing for {seconds} s " + (e.stderr or b"").decode("latin-1"))

    def call(self, text=b""):
        """A plain connection to the SSH port"""
        s = socket.create_connection(("127.0.0.1", self.port), timeout=20)
        s.sendall(text)
        return s

    def places(self, want=None, seconds=15):
        """Wait until so many places are in use. Without a number: until it stays the same for a while"""
        t, n = time.time(), self.g.num("TcpUsed")
        if want is None:
            time.sleep(3)
        while want is not None and n != want and time.time() - t < seconds:
            time.sleep(.3)
            n = self.g.num("TcpUsed")
        return n

    def state(self):
        """What the connections look like from inside, for a fault"""
        return self.g.ask('I64 si;CTCP *sc;CSsh *sy=ssh_cur;rb=MStrPrint("full %d ms ago",cnts.jiffies-tcp_full_t);'
                          'for (si=0;si<TCP_NUM;si++) {sc=&tcp_conns[si];rb=MStrPrint("%s\n%d: state %d port %d-%d heard %d taken %d '
                          'closed %d in %d out %d wnd %d flight %d again %d probe %d asks %d",rb,si,sc->state,sc->port,sc->my_port,sc->heard,'
                          'sc->taken,sc->closed,sc->in_len,sc->out_len,sc->wnd,TCPDiff(sc->nxt,sc->una),sc->again_at-cnts.jiffies,'
                          'sc->probe_at-cnts.jiffies,sc->ask_n);}if (sy) rb=MStrPrint("%s\nssh: open %d done %d win %d late %d eof %d '
                          'line %d authed %d",rb,sy->ch_open,sy->done,sy->ch_win,sy->late_n,sy->late_eof,sy->line_len,sy->authed);'
                          'rb=MStrPrint("%s\n%s",rb,ssh_log+MaxI64(0,StrLen(ssh_log)-400));')

    # ---- the parts

    def part_arp(self):
        g = self.g
        o = g.ask('I64 a1=net.ip,a2=net.mask,a3=net.gate,a4,a5,a6=net.conflicts,a7;net.ip=net.mask=net.gate=0;'
                  'net.probe_ip=0x0A000207;a4=NvAsk(0,net.probe_ip);a7=NvAsk(0,0x0A000208);net.probe_ip=0;net.ip=a1;net.mask=a2;net.gate=a3;'
                  'a5=NvAsk(net.ip,net.ip);'
                  'nv_qn=NetBuildARP(nv_q,2048,2,0x020000000099,net.ip,net.mac,0x0A000202);Sleep(100);'
                  'rb=MStrPrint("%d %d %d %d",a4,a5,net.conflicts-a6,a7);').split()
        self.say(o[0] == "1", "without an address: the question who has the one we want goes out", o)
        self.say(o[3] == "0", "but no question about others", o)
        self.say(o[1] == "1", "the news that an address is ours goes out", o)
        self.say(o[2] == "1", "another computer with our address is noticed", o)

    def part_rule(self):
        """The firewall's rule is taken away: while sending, receiving, calling and closing"""
        g, p = self.g, self.eport
        sink = []

        def drain(s):
            try:
                while s.recv(65536):
                    pass
            except OSError:
                pass
        g.ask("I64 rl,rd;F64 rc;rl=NvLines;")
        for what, fun in (("sending", "NvTalk"), ("waiting for data", "NvListen")):
            o = g.ask(f'nv_err=NULL;CTask *rt=Spawn(&{fun},{p},"NvRule");Sleep(300);rb=MStrPrint("%d",nv_conn>=0);')
            s = self.ear.accept()[0]
            sink.append(s)
            threading.Thread(target=drain, args=(s,), daemon=True).start()
            time.sleep(1)
            o = g.ask(f'rd=fw.drops_out;NvRuleOff({p});rc=NvCost(2000);rb=MStrPrint("%d %.1f %s",fw.drops_out-rd,rc,nv_err);')
            n, cost, why = o.split(" ", 2)
            self.say(int(n) < 20 and float(cost) < 20, f"{what}: {n} refused packets in 2 s, {cost} us for a round", o)
            self.say("firewall" in why, f"{what}: the program is told: {why}")
            m = self.places(self.base, 3)
            self.say(m == self.base, "and its place is free", m)
            g.ask(f"Kill(rt);NvRuleOn({p});")
        o = g.ask(f'I64 rx=TCPConnect("10.0.2.2",{p});rd=fw.drops_out;TCPSend(rx,"bye",3);TCPClose(rx);NvRuleOff({p});'
                  'rc=NvCost(4000);rb=MStrPrint("%d %.1f",fw.drops_out-rd,rc);')
        sink.append(self.ear.accept()[0])
        n, cost = o.split()
        self.say(int(n) < 20 and float(cost) < 20, f"closing: {n} refused packets in 4 s, {cost} us for a round")
        m = self.places(self.base, 3)
        self.say(m == self.base, "and its place is free", m)
        # two at a time, whose refusals take turns; the other computer goes on sending to one of them
        g.ask(f"NvRuleOn({p});")
        o = g.ask(f'I64 ra,rk=TCPConnect("10.0.2.2",{p});ra=TCPConnect("10.0.2.2",{p});TCPClose(ra);TCPClose(rk);NvRuleOff({p});'
                  'rc=NvCost(4000);rb=MStrPrint("%d",TcpUsed);')
        for _ in range(2):
            s = self.ear.accept()[0]
            sink.append(s)
            s.sendall(b"x" * 100)
        o = g.ask(f"rd=fw.drops_out;NvRuleOn({p});"
                  f'I64 rj,re=fw.drops_out;for (rj=0;rj<5000;rj++) {{FwDrop(TRUE,NET_TCP,0x0A000202,{p});FwDrop(FALSE,NET_TCP,0x0A000202,5);'
                  '}rb=MStrPrint("%d",fw.drops_out-re);', 60)
        self.say(o == "5000", "5000 refusals of each of two kinds, in turns", o)
        time.sleep(12)
        n = g.num("NvLines-rl")
        log = [s for s in g.ask("rb=SysLogTxt;").splitlines() if "Not let" in s]
        self.say(n <= 16, f"all of this is {n} lines in the log", "\n".join(log[-20:]))
        self.say(any(re.search(r"port 5, 4999 times more", s) for s in log), "with the number of repeats", "\n".join(log[-20:]))
        o = g.do("FwRep;")
        self.say("5000 times" in o, "FwRep shows it too", o[-900:])
        for s in sink:
            s.close()

    def part_busy(self):
        """The card takes nothing from the first byte on, then takes it again"""
        g = self.g
        g.ask(f'I64 bc=TCPConnect("10.0.2.2",{self.eport}),(*bs)(CHwDev *hw,U8 *buf,I64 size);')
        s = self.ear.accept()[0]
        s.settimeout(30)
        time.sleep(1)
        o = g.ask('bs=net.hw->driver->net_send;nv_sends=0;net.hw->driver->net_send=&NvBusy;TCPSend(bc,"hello",5);Sleep(3000);'
                  'net.hw->driver->net_send=bs;rb=MStrPrint("%d",nv_sends);')
        self.say(3 <= int(o) < 40, f"the card takes nothing for 3 s: {o} tries")
        t = time.time()
        got = s.recv(100)
        self.say(got == b"hello" and time.time() - t < 3, f"then it arrives after {time.time()-t:.1f} s", got)
        g.ask("TCPClose(bc);")
        s.close()
        self.places(self.base)

    def part_places(self):
        """This test itself uses two of the four places"""
        g = self.g
        time.sleep(12)          # no place is left that waits for late repeats: TCPConnect() may take that
        calls = [self.call() for _ in range(3)]
        time.sleep(2)
        o = g.ask(f'I64 pc=TCPConnect("10.0.2.2",{self.eport},2000);rb=MStrPrint("%d %s",pc>=0,TCPError);TCPClose(pc);')
        if o.startswith("1"):
            self.ear.accept()[0].close()
        self.say(o.startswith("1"), "three callers at the SSH port leave a place for our own programs", o)
        for s in calls:
            s.close()
        n = self.places(self.base, 60)
        self.say(n == self.base, "and all places are free after they have gone", n)
        g.ask("SshStop;I64 pw;for (pw=0;pw<300 && ssh_task;pw++) Sleep(100);TCPListen(22);", 60)
        s = self.call()
        n = self.places(self.base + 1)
        g.ask("TCPListen(0);")
        s.close()
        m = self.places(self.base)
        self.say(n == self.base + 1 and m == self.base, "a call that nobody took goes when the server stops", (n, m))
        if m != self.base:      # let the server take it, for the parts after this one
            g.ask("TCPListen(22);")
        g.ask("SshStart;")
        time.sleep(25 if m != self.base else 1)

    def part_reuse(self):
        times = []
        for i in range(8):
            t = time.time()
            r = self.ssh(f'"n{i}\\n";')
            times.append(time.time() - t if f"n{i}" in r.stdout else 99)
        self.say(max(times) < 3, "8 SSH commands in a row: " + " ".join(f"{t:.1f}" for t in times) + " s")
        self.places(self.base)

    def part_owner(self):
        g = self.g
        for what, kill in (("killed", "FALSE"), ("stopped with Ctrl-Alt-C", "FALSE,TRUE")):
            fun = "NvCall" if kill == "FALSE" else "NvFetch"
            g.ask(f'CTask *ot=Spawn(&{fun},{self.eport},"NvCall");')
            sock = self.ear.accept()[0]
            n = self.places(self.base + 1)
            g.ask(f"Kill(ot,{kill});")
            sock.settimeout(5)
            try:
                while sock.recv(4096):
                    pass
            except OSError:     # broken off, or nothing came
                pass
            sock.close()
            m = self.places(self.base, 5)
            self.say(n == self.base + 1 and m == self.base, f"a program with a connection is {what}: the place is free", (n, m))
            g.ask("if (TaskValidate(ot)) Kill(ot);")
        n = g.num("UdpKept")
        g.ask('CTask *nt=Spawn(&NvTime,NULL,"NvTime");Sleep(500);I64 nk=UdpKept;Kill(nt);')
        m = g.num("UdpKept")
        self.say(m == n, "killed while it asks for the time: the place for questions isn't lost", (n, m))

    def part_update(self):
        """The updater: a list that isn't signed, and one that never comes"""
        g = self.g
        g.ask(f'DirMk("C:/etc");FileWrite("C:/etc/Update.TXT","10.0.2.2 {self.eport}",{len(str(self.eport)) + 9});')
        asked = []

        def serve():
            for answer in (b"[1]" * 3000, b"s" * 64):
                c = self.ear.accept()[0]
                asked.append(c.recv(4096).split(b" ")[1])
                c.sendall(b"HTTP/1.0 200 OK\r\nContent-Length: %d\r\n\r\n" % len(answer) + answer)
                c.close()
        w = threading.Thread(target=serve)
        w.start()
        o = g.do("UpdInstall;", 60)
        w.join(20)
        self.say("isn't signed" in o and asked == [b"/manifest.json", b"/manifest.sig"], "the updater fetches the list and its signature", (o, asked))
        for what, answer in (("asks for the list", b""), ("gets it", b"HTTP/1.0 200 OK\r\nContent-Length: 9000\r\n\r\nxx")):
            g.ask('U0 NvUpd(I64) {UpdInstall;while (TRUE) Sleep(1000);}CTask *ot=Spawn(&NvUpd,NULL,"NvUpd");')
            sock = self.ear.accept()[0]
            sock.recv(4096)
            sock.sendall(answer)
            time.sleep(1)
            n = g.num("TcpUsed")
            g.ask("Kill(ot,FALSE,TRUE);")
            time.sleep(1)
            sock.close()
            m = self.places(self.base, 5)
            busy = g.num("upd.busy")
            self.say(n == self.base + 1 and m == self.base and not busy, f"Ctrl-Alt-C while it {what}: the place is free", (n, m, busy))
            g.ask("if (TaskValidate(ot)) Kill(ot);")

    def part_over(self):
        """The client takes nothing for a while, and we go on typing"""
        line = 'for (k=0;k<4000;k++) "{:02d} ------------------------------------------------------\\n";"MARK{:02d}\\n";\n'
        text = "I64 k;\n" + "".join(line.format(i, i) for i in range(16))
        p = subprocess.Popen(self.argv(), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        t = time.time()
        p.stdin.write(text.encode())
        p.stdin.flush()
        time.sleep(8)
        p.stdin.write(b'"MARK%d\\n",16;\n')
        p.stdin.flush()
        time.sleep(1)
        p.stdin.close()
        out = []
        reader = threading.Thread(target=lambda: out.extend(iter(lambda: p.stdout.read1(65536), b"")))
        reader.start()
        reader.join(60)
        try:                    # its output ends a moment before the program does
            code = p.wait(10)
        except subprocess.TimeoutExpired:
            code = None
        more = "" if code == 0 else self.state()
        p.kill()
        reader.join()
        got = re.findall(rb"MARK(\d\d)\r?\n", b"".join(out))
        self.say(got == [b"%02d" % i for i in range(17)],
                 f"4 MB of output for a client that is slow to take it: all lines run, in order ({time.time()-t:.0f} s)", got)
        self.say(code == 0, "and the session ends when the input does", f"{code} {more}")
        r = self.ssh('"after\\n";', seconds=40)
        self.say("after" in r.stdout, "the server still works", r)

    def part_torn(self):
        line = 'for (k=0;k<4000;k++) "{:02d} ------------------------------------------------------\\n";\n'
        text = 'I64 k;\nSpawn(&NvLift,NULL,"NvLift");nv_port=22;\n' + "".join(line.format(i) for i in range(6))
        t = time.time()
        r = self.ssh("-v", text=text, seconds=140)
        end = " / ".join(r.stderr.strip().splitlines()[-4:])
        bad = re.search("corrupt|bad packet|padding|incorrect|invalid", end, re.I)
        self.say(r.returncode == 255 and not bad,
                 f"33 s without network during output: no torn packet ({r.returncode} after {time.time()-t:.0f} s: {end})")
        r = self.ssh('"after\\n";', seconds=60)
        self.say("after" in r.stdout, "the server works afterwards", r)

    def part_dead(self):
        g = self.g
        g.ask(f'I64 xc=TCPConnect("10.0.2.2",{self.eport});')
        sock = self.ear.accept()[0]
        g.ask(f"nv_port={self.eport};")
        t, caller = time.time(), self.call(b"SSH-2.0-silent\r\n")
        caller.settimeout(170)
        gone = []

        def watch():
            try:
                while caller.recv(4096):
                    pass
            except OSError as e:
                if isinstance(e, TimeoutError):
                    return
            gone.append(time.time() - t)
        w = threading.Thread(target=watch)
        w.start()
        end = None
        while time.time() - t < 340 and not end:
            time.sleep(2)
            if g.ask("rb=StrNew(TCPError(xc));"):
                end = time.time() - t
        self.say(end and 280 < end < 325, f"a quiet connection whose other side has gone ends after {end or 999:.0f} s")
        w.join()
        self.say(bool(gone) and 110 < gone[0] < 135, f"a caller who never logs in is sent away after {(gone or [999])[0]:.0f} s")
        g.ask("TCPClose(xc);nv_port=0;")
        sock.close()
        caller.close()
        # A name without an end of line, a letter now and then
        t, caller = time.time(), self.call()
        caller.settimeout(.1)
        while time.time() - t < 140:
            try:
                caller.sendall(b"x\n")
                time.sleep(3)
                while caller.recv(4096):
                    pass
                break
            except TimeoutError:
                pass
            except OSError:
                break
        n = time.time() - t
        caller.close()
        self.say(110 < n < 135, f"also one who goes on talking, after {n:.0f} s")
        self.say("alive" in g.do('"alive\\n";'), "connections that were only quiet are still there")
        r = self.ssh('"after\\n";', seconds=40)
        self.say("after" in r.stdout, "and SSH works", r)

    def session(self):
        p = subprocess.Popen(self.argv(), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        p.text = b""

        def read():
            while d := p.stdout.read1(65536):
                p.text += d
        threading.Thread(target=read, daemon=True).start()
        return p

    def line(self, p, code, want, seconds):
        t = time.time()
        try:
            p.stdin.write(code.encode() + b"\n")
            p.stdin.flush()
        except OSError:
            return None
        while want not in p.text and time.time() - t < seconds and p.poll() is None:
            time.sleep(.1)
        return time.time() - t if want in p.text else None

    def part_quiet(self):
        p = self.session()
        self.line(p, '"one%d\\n",1;', b"one1", 20)
        time.sleep(200)
        n = self.line(p, '"two%d\\n",2;', b"two2", 10)
        self.say(n is not None, "a session that was silent for 200 s goes on", p.text[-300:])
        n = self.line(p, 'I64 qt=cnts.jiffies;while (cnts.jiffies-qt<130000);"three%d\\n",3;', b"three3", 170)
        self.say(n is not None and n > 120, f"a command of {n or 0:.0f} s that lets nothing else run: its answer comes", p.text[-300:])
        n = self.line(p, '"four%d\\n",4;', b"four4", 10)
        self.say(n is not None, "and the session goes on", p.text[-300:])
        p.stdin.close()
        try:
            p.wait(20)
        except subprocess.TimeoutExpired:
            p.kill()
        self.say("alive" in self.g.do('"alive\\n";'), "the other connections too")

    def part_gone(self):
        p = self.session()
        n = self.line(p, '"one%d\\n",1;', b"one1", 20)
        # only this connection: another port later, and no word of its end may come through
        self.g.ask("I64 gi;for (gi=0;gi<TCP_NUM;gi++) if (tcp_conns[gi].heard && tcp_conns[gi].state==TCPS_OPEN) "
                   "nv_port=tcp_conns[gi].port;")
        self.say(n is not None and self.g.num("nv_port") > 1024 and self.g.num("ssh_cur!=0") == 1, "a session whose network goes away",
                 (n, p.text, self.g.num("nv_port"), self.g.ask(
                     'I64 gj;for (gj=0;gj<TCP_NUM;gj++) rb=MStrPrint("%s %d:%d:%d",rb,tcp_conns[gj].state,tcp_conns[gj].port,tcp_conns[gj].my_port);')))
        p.kill()
        time.sleep(110)
        r = self.ssh('"after\\n";', seconds=30)
        self.say("after" in r.stdout, "110 s after a session's computer has gone others can log in", r)
        self.g.ask("nv_port=0;")

    def part_idle(self):
        g, old = self.g, "ssh_cur(CSsh *)->last_t-=31*60*1000;"
        p = self.session()
        self.line(p, '"one%d\\n",1;', b"one1", 20)
        g.ask(old)
        time.sleep(3)
        n = self.line(p, '"two%d\\n",2;', b"two2", 10)
        self.say(n is not None, "half an hour of silence: the session stays while nobody else calls", self.state())
        g.ask(old)
        r = self.ssh('"after\\n";', seconds=30)
        self.say("after" in r.stdout, "and makes room when somebody does", r)
        p.kill()

    def part_packets(self):
        src = (ROOT / "src/System/Network/NetTest.HC").read_text("latin-1").replace('"T:/', '"C:/Home/')
        o = self.g.do(src + "\nNetTestAll(200000);", 300)
        found = re.findall(r"(?:wrong|broken|bad)=(\d+)", o)
        self.say("DONE" in o and len(found) >= 5 and not any(map(int, found)), "NetTestAll", o)
        print(o)

    def part_tcp(self):
        server.HOST = "127.0.0.1"
        base = 20000 + os.getpid() % 1000 * 10     # two of these tests can run at a time
        for a in ((1, server.give), (2, server.take), (3, lambda c: server.take(c, True), 4096), (4, server.cut)):
            threading.Thread(target=server.serve, args=(base + a[0], *a[1:]), daemon=True).start()
        src = (ROOT / "src/System/Network/NetTest.HC").read_text("latin-1")
        src = src[src.index("U64 nt_rnd"):src.index("I64 NtHash")]
        src += (ROOT / "src/System/Network/NetTCPTest.HC").read_text("latin-1")
        src = src.replace('"10.77.0.1"', '"10.0.2.2"').replace("10.77.0.", "10.0.2.")
        src = re.sub(r"\b7(?:00|99)([1-49])\b", lambda m: str(base + int(m[1])), src)
        o = self.g.do(src + '\nI64 tp;for (tp=1;tp<=9;tp++) NvRule("tcp",%d+tp);' % base +
                      'FwParseLine("allow tcp 10.0.2.200 80 test",&fw_rules[fw.rule_num++]);NetTCPTest1;NetTCPTest2;', 400)
        print(o)
        self.say(o.count("PASS") == 21 and "FAIL " not in o and o.count("DONE") == 2, "NetTCPTest1 and 2")
        o = self.g.do('I64 cn=0,ci;for (ci=0;ci<30;ci++) if (!StrCmp(TtCut,"The other machine broke the connection.")) cn++;"cut %d\\n",cn;', 120)
        self.say("cut 30" in o, "30 connections that the other side breaks off", o)

    def part_last(self):
        self.g.ask('Spawn(&NvLast,NULL,"NvLast");')
        path, t = self.folder / "serial", time.time()
        while "NV end" not in (o := path.read_text("latin-1")) and time.time() - t < 60:
            time.sleep(1)
        o = "\n".join(re.findall("NV .*", o))
        self.say(re.search(r"lost 0 server 0A000202 lease [1-9]\d{3}", o), "another DHCP server keeps our address going", o)
        self.say("take 10.0.2.2: state 7 address 00000000" in o, "an address that another computer has isn't taken", o)
        self.say("take 10.0.2.50: state 4 address 0A000232" in o, "a free one is", o)


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("image", type=Path)
    p.add_argument("--inject", action="store_true")
    p.add_argument("--name", default="run", help="the folder in build/net_vm, for two runs at a time")
    p.add_argument("--only", default="arp,idle,rule,busy,places,reuse,owner,update,over,torn,packets,tcp,last")
    args = p.parse_args()
    t = Tests(args)
    began = time.time()
    try:
        for part in args.only.split(","):
            print("----", part, flush=True)
            getattr(t, "part_" + part)()
    finally:
        t.g.stop()
        (t.folder / "disk.raw").unlink(missing_ok=True)
    print(f"{time.time()-began:.0f} s;", f"{t.failed} failed" if t.failed else "all passed")
    return bool(t.failed)


if __name__ == "__main__":
    sys.exit(main())

#help_index "Network"
//Fw.HC - the firewall. Every packet in and out passes FwIn() or FwOut(), called from the two
//doors in Net.HC: NetTake() and NetSendFrame(). Design: FIREWALL.md.
//
//WHAT GETS IN: answers from places a rule allows, DHCP, and SSH calls from our own network
//(TCPListen, NetTCP.HC). Nothing else. There is no rule type for letting strangers in.
//WHAT GETS OUT: only what a rule allows, plus DHCP and the answers to SSH callers.
//On top of this, Net.HC and NetTCP.HC only take answers that match a conversation we started
//(a UDP slot, a ping or a TCP connection), so the firewall's rules and that memory work together.
//
//RULES are in ::/etc/Firewall.TXT, one a line. The file is read as text and never run:
//  allow udp dns 53 Look up names
//  allow tcp 10.77.0.154 8080 A test page
//  allow any 10.77.0.0/24 Private test network
//protocol: tcp, udp, icmp or any. Address: a number address, a range with /bits, or one of the
//words dns (our name servers), gateway (our router) or lan (our own network). Port: 1 to 65535,
//or left out for any. The rest of the line says why. Lines starting with # are notes.
//A line that makes no sense stops the network from starting, with a message saying which line.
//
//  FwRep;		//The rules, and what was stopped
//  FwLoad;		//Read the rules file again
//  FwPanic;		//Cut the network off now. FwPanic(FALSE) allows it again.

#define FW_FILE		"::/etc/Firewall.TXT"
#define FW_RULE_NUM	32
#define FW_LOG_NUM	256

#define FWA_IP		0	//An address or a range
#define FWA_DNS		1
#define FWA_GATE	2
#define FWA_LAN		3

class CFwRule
{
  I64	proto,			//NET_TCP, NET_UDP, NET_ICMP, or 0 for any
	kind,ip,mask,port;	//port 0: any
  U8	why[48];
};

class CFwDrop
{//What was stopped. Addresses and ports only, never the contents.
  I64	time,proto,ip,port;	//time: of the last one
  Bool	out;
  I64	n,more,			//How often in all, and how often since the last line in the log
	since,say_at,gap;	//Of that line, and when the next one may come
};

class CFwState
{
  Bool	ready,			//Rules loaded and the self-test passed
	panic,			//FwPanic: nothing goes in or out
	testing;		//The self-test is running: don't log
  I64	rule_num,
	passed_in,passed_out,
	drops_in,drops_out,
	log_next;
  U8	err[128];		//Why it isn't ready
};

#define FW_SAME		(60*JIFFY_FREQ)	//The same again after so long is something new
#define FW_SAY_FIRST	(10*JIFFY_FREQ)	//Repeats are only counted. Their number gets a line after this
#define FW_SAY_MOST	(3600*JIFFY_FREQ)	//and then less and less often

CFwState fw;
I64 fw_tick_at=0;
CFwRule fw_rules[FW_RULE_NUM];
CFwDrop fw_log[FW_LOG_NUM];
MemSet(&fw,0,sizeof(CFwState));
MemSet(fw_log,0,sizeof(CFwDrop)*FW_LOG_NUM);

U8 *fw_dft_rules=
"# CalicOS firewall rules. Read as text, never run. See Settings > Firewall.\n"
"# One rule a line:  allow <tcp|udp|icmp|any> <address> [port] [why]\n"
"# Address: 10.0.0.5, a range like 10.77.0.0/24, or dns, gateway, lan.\n"
"# Nothing comes in except answers, DHCP, and SSH from your own network.\n"
"allow udp dns 53 Look up names\n"
"allow icmp gateway Ping the router\n"
"allow any 10.77.0.0/24 Private test network in VirtualBox\n"
"allow udp 162.159.200.1 123 Clock: time.cloudflare.com\n"
"allow udp 216.239.35.0 123 Clock: time.google.com\n";

//================================ Checking

Bool FwOwnNet(I64 ip)
{//On our own network: same address and mask, or both automatic private addresses.
  if (NetIsPrivate(ip))
    return TRUE;
  return net.ip && net.mask && (ip&net.mask)==(net.ip&net.mask) &&
	ip!=net.ip && (ip|net.mask)!=0xFFFFFFFF;
}

Bool FwRuleFits(CFwRule *r,I64 proto,I64 ip,I64 port)
{
  if (r->proto && r->proto!=proto)
    return FALSE;
  if (r->port && r->port!=port)
    return FALSE;
  if (!ip)
    return FALSE;
  switch (r->kind) {
    case FWA_IP:   return (ip&r->mask)==r->ip;
    case FWA_DNS:  return ip==net.dns1 || ip==net.dns2;
    case FWA_GATE: return ip==net.gate;
    case FWA_LAN:  return FwOwnNet(ip);
  }
  return FALSE;
}

Bool FwAllows(I64 proto,I64 ip,I64 port)
{//Is there a rule for this place? Port 0 for ICMP.
  I64 i;
  if (!fw.ready || fw.panic)
    return FALSE;
  for (i=0;i<fw.rule_num;i++)
    if (FwRuleFits(&fw_rules[i],proto,ip,port))
      return TRUE;
  return FALSE;
}

Bool FwTCP(I64 ip,I64 port,I64 my_port)
{//May this connection still send? FALSE is an answer for good: its rule is gone, or FwPanic. While the
//rules are being read nobody knows yet: TRUE, and the packet counts as lost.
  if (fw.panic)
    return FALSE;
  return !fw.ready || tcp_listen_port && my_port==tcp_listen_port && FwOwnNet(ip) ||
	FwAllows(NET_TCP,ip,port);
}

U0 FwSayMore(CFwDrop *d)
{//One line for all the repeats since the last one
  U8 *st="in: protocol %d from";
  if (!d->more)
    return;
  if (d->out)
    st="out: protocol %d to";
  st=MStrPrint("Not let %s %%d.%%d.%%d.%%d port %%d, %%d times more in %%d s",st);
  LogPut(LP_FIREWALL,LL_DETAIL,st,d->proto,d->ip.u8[3],d->ip.u8[2],d->ip.u8[1],d->ip.u8[0],d->port,
	d->more,(d->time-d->since+JIFFY_FREQ-1)/JIFFY_FREQ);
  Free(st);
  d->more=0;
  d->since=cnts.jiffies;
}

U0 FwTick(Bool all=FALSE)
{//Called by the Net task. Once a second: what was only counted gets its line.
  I64 i,now=cnts.jiffies;
  CFwDrop *d;
  if (now<fw_tick_at && !all)
    return;
  fw_tick_at=now+JIFFY_FREQ;
  for (i=0;i<FW_LOG_NUM;i++) {
    d=&fw_log[i];
    if (d->more && (all || now>=d->say_at || now-d->time>=FW_SAME)) {
      FwSayMore(d);
      d->gap=MinI64(d->gap*2,FW_SAY_MOST);
      d->say_at=now+d->gap;
    }
  }
}

U0 FwDrop(Bool out,I64 proto,I64 ip,I64 port)
{
  CFwDrop *d;
  I64 i,now=cnts.jiffies;
  if (fw.testing)
    return;
  if (out)
    fw.drops_out++;
  else
    fw.drops_in++;
  for (i=0;i<FW_LOG_NUM;i++) {
    d=&fw_log[i];
    if (d->n && d->ip==ip && d->port==port && d->proto==proto && d->out==out && now-d->time<FW_SAME) {
      d->time=now;
      d->n++;
      d->more++;
      return;
    }
  }
  d=&fw_log[fw.log_next];
  fw.log_next=(fw.log_next+1)%FW_LOG_NUM;
  FwSayMore(d);
  d->time=d->since=now;
  d->n=1;
  d->more=0;
  d->gap=FW_SAY_FIRST;
  d->say_at=now+d->gap;
  d->out=out;
  d->proto=proto;
  d->ip=ip;
  d->port=port;
  if (out) LogPut(LP_FIREWALL,LL_DETAIL,"Not let out: protocol %d to %d.%d.%d.%d port %d",proto,
	  ip.u8[3],ip.u8[2],ip.u8[1],ip.u8[0],port);
  else LogPut(LP_FIREWALL,LL_DETAIL,"Not let in: protocol %d from %d.%d.%d.%d port %d",proto,
	  ip.u8[3],ip.u8[2],ip.u8[1],ip.u8[0],port);
}

Bool FwSSH(CNetPkt *p,Bool out)
{//SSH: a call to our listening port from our own network, and our answers to it.
  if (p->ip_proto!=NET_TCP || !tcp_listen_port)
    return FALSE;
  if (out)
    return p->src_port==tcp_listen_port && FwOwnNet(p->ip_dst);
  return p->dst_port==tcp_listen_port && FwOwnNet(p->ip_src);
}

Bool FwDHCP(CNetPkt *p,Bool out)
{
  if (p->ip_proto!=NET_UDP)
    return FALSE;
  if (out)
    return p->src_port==68 && p->dst_port==67;
  return p->src_port==67 && p->dst_port==68;
}

Bool FwIn(CNetPkt *p)
{//An IP packet for us, already checked by NetPktParse. TRUE: let it in.
  Bool ok=FALSE;
  if (fw.ready && !fw.panic) {
    if (p->ip_dst==NET_IP_ALL)
      ok=FwDHCP(p,FALSE);
    else if (FwDHCP(p,FALSE) || FwSSH(p,FALSE))
      ok=TRUE;
    else if (p->ip_proto==NET_ICMP)
      ok=FwAllows(NET_ICMP,p->ip_src,0);
    else
      ok=FwAllows(p->ip_proto,p->ip_src,p->src_port);
  }
  if (ok)
    fw.passed_in++;
  else
    FwDrop(FALSE,p->ip_proto,p->ip_src,p->dst_port);
  return ok;
}

Bool FwOut(CNetPkt *p)
{//An IP packet we are about to send, from our own address. TRUE: let it out.
  Bool ok=FALSE;
  if (fw.ready && !fw.panic) {
    if (FwDHCP(p,TRUE) || FwSSH(p,TRUE))
      ok=TRUE;
    else if (p->ip_proto==NET_ICMP)
      ok=FwAllows(NET_ICMP,p->ip_dst,0);
    else
      ok=FwAllows(p->ip_proto,p->ip_dst,p->dst_port);
  }
  if (ok)
    fw.passed_out++;
  else
    FwDrop(TRUE,p->ip_proto,p->ip_dst,p->dst_port);
  return ok;
}

Bool FwARP(I64 ip)
{//ARP only reaches our own network: asking for the router or a machine here, answering one. Also our
//own address and the one we are about to take: does anybody else have it? (NetCfg.HC)
  if (!fw.ready || fw.panic)
    return FALSE;
  return !ip || ip==net.ip || ip==net.probe_ip || FwOwnNet(ip) || (net.gate && ip==net.gate);
}

Bool FwReady()
{
  return fw.ready && !fw.panic;
}

//================================ Rules file

U8 *FwWord(U8 *s,U8 *dst,I64 max)
{//Copy one word from s into dst. Returns where the next one starts.
  I64 n=0;
  while (*s==' ' || *s=='\t')
    s++;
  while (*s && *s!=' ' && *s!='\t' && *s!='\n' && *s!='\r') {
    if (n<max-1)
      dst[n++]=*s;
    s++;
  }
  dst[n]=0;
  return s;
}

Bool FwParseLine(U8 *line,CFwRule *r)
{//One rule. FALSE if it makes no sense.
  U8 w[64],*s=line,*slash;
  I64 bits;
  MemSet(r,0,sizeof(CFwRule));
  s=FwWord(s,w,64);
  if (StrCmp(w,"allow"))
    return FALSE;
  s=FwWord(s,w,64);
  if (!StrCmp(w,"tcp")) r->proto=NET_TCP;
  else if (!StrCmp(w,"udp")) r->proto=NET_UDP;
  else if (!StrCmp(w,"icmp")) r->proto=NET_ICMP;
  else if (StrCmp(w,"any")) return FALSE;
  s=FwWord(s,w,64);
  if (!StrCmp(w,"dns")) r->kind=FWA_DNS;
  else if (!StrCmp(w,"gateway")) r->kind=FWA_GATE;
  else if (!StrCmp(w,"lan")) r->kind=FWA_LAN;
  else {
    r->kind=FWA_IP;
    bits=32;
    if (slash=StrFirstOcc(w,"/")) {
      *slash=0;
      bits=Str2I64(slash+1);
      if (bits<8 || bits>32)		//Wider than /8 would open too much by mistake
	return FALSE;
    }
    if (!(r->ip=NetIPParse(w)))
      return FALSE;
    r->mask=(0xFFFFFFFF<<(32-bits))&0xFFFFFFFF;
    if (r->ip&~r->mask)			//10.77.0.5/24: the range must start at its beginning
      return FALSE;
  }
  while (*s==' ' || *s=='\t')
    s++;
  if ('0'<=*s<='9') {
    s=FwWord(s,w,64);
    r->port=Str2I64(w);
    if (r->port<1 || r->port>65535 || r->proto==NET_ICMP)
      return FALSE;
  }
  while (*s==' ' || *s=='\t')
    s++;
  bits=0;
  while (*s && bits<47)
    r->why[bits++]=*s++;
  r->why[bits]=0;
  if (slash=StrFirstOcc(r->why,"\r\n"))
    *slash=0;
  return TRUE;
}

public Bool FwLoad()
{//Read the rules. If the file is missing it is made with the starting rules. On any mistake
//the old rules stay, the network can't start, and fw.err says which line.
  U8 *buf,*s,*e,line[256],w[16];
  I64 n=0,num=0,len;
  CFwRule rules[FW_RULE_NUM];
  if (!FileFind(FW_FILE))
    FileWrite(FW_FILE,fw_dft_rules,StrLen(fw_dft_rules));
  if (!(buf=FileRead(FW_FILE))) {
    StrCpy(fw.err,"The rules file can't be read.");
    fw.ready=FALSE;
    return FALSE;
  }
  s=buf;
  while (*s) {
    n++;
    e=s;
    while (*e && *e!='\n')
      e++;
    len=MinI64(e-s,255);
    MemCpy(line,s,len);
    line[len]=0;
    FwWord(line,w,16);
    if (*w && *w!='#') {
      if (num==FW_RULE_NUM) {
	StrPrint(fw.err,"More than %d rules.",FW_RULE_NUM);
	Free(buf);
	fw.ready=FALSE;
	return FALSE;
      }
      if (!FwParseLine(line,&rules[num])) {
	StrPrint(fw.err,"Line %d of the rules makes no sense.",n);
	Free(buf);
	fw.ready=FALSE;
	return FALSE;
      }
      num++;
    }
    s=e;
    if (*s)
      s++;
  }
  Free(buf);
  MemCpy(fw_rules,rules,sizeof(CFwRule)*num);	//Nothing here sleeps, so the Net task can't
  fw.rule_num=num;				//see half of the new list.
  return TRUE;
}

//================================ Self-test

Bool FwTestPkt(Bool out,I64 proto,I64 src,I64 dst,I64 sport,I64 dport)
{
  CNetPkt p;
  MemSet(&p,0,sizeof(CNetPkt));
  p.eth_type=NET_TYPE_IP;
  p.ip_proto=proto;
  p.ip_src=src;
  p.ip_dst=dst;
  p.src_port=sport;
  p.dst_port=dport;
  if (out)
    return FwOut(&p);
  return FwIn(&p);
}

Bool FwTest()
{//Made-up packets with made-up settings. The real ones are put back afterwards.
  CFwRule save_rules[FW_RULE_NUM];
  I64 save_num=fw.rule_num,ip=net.ip,mask=net.mask,gate=net.gate,d1=net.dns1,d2=net.dns2,
	lp=tcp_listen_port,bad=0,probe=net.probe_ip,pin=fw.passed_in,pout=fw.passed_out;
  Bool save_ready=fw.ready,save_panic=fw.panic;
  MemCpy(save_rules,fw_rules,sizeof(CFwRule)*FW_RULE_NUM);
  fw.testing=TRUE;
  fw.ready=TRUE;
  fw.panic=FALSE;
  net.ip=0x0A000032; net.mask=0xFFFFFF00; net.gate=0x0A000001;	//10.0.0.50/24
  net.dns1=0x0A000001; net.dns2=0;
  tcp_listen_port=22;
  fw.rule_num=0;
  FwParseLine("allow udp dns 53 test",&fw_rules[fw.rule_num++]);
  FwParseLine("allow tcp 10.77.0.0/24 test",&fw_rules[fw.rule_num++]);
  FwParseLine("allow tcp 8.8.4.4 443 test",&fw_rules[fw.rule_num++]);
  //Must pass
  bad+=!FwTestPkt(TRUE,NET_UDP,net.ip,0x0A000001,5000,53);	//DNS question
  bad+=!FwTestPkt(FALSE,NET_UDP,0x0A000001,net.ip,53,5000);	//Its answer
  bad+=!FwTestPkt(FALSE,NET_TCP,0x0A000007,net.ip,40000,22);	//SSH from home
  bad+=!FwTestPkt(TRUE,NET_TCP,net.ip,0x0A000007,22,40000);	//Our SSH answer
  bad+=!FwTestPkt(TRUE,NET_TCP,net.ip,0x0A4D0001,40000,7001);	//Test network
  bad+=!FwTestPkt(TRUE,NET_TCP,net.ip,0x08080404,40000,443);
  bad+=!FwTestPkt(FALSE,NET_UDP,0,NET_IP_ALL,67,68);		//DHCP offer
  //Must be stopped
  bad+=FwTestPkt(FALSE,NET_TCP,0x08080808,net.ip,40000,22);	//SSH from the internet
  bad+=FwTestPkt(FALSE,NET_TCP,0x0A000007,net.ip,40000,23);	//Another port from home
  bad+=FwTestPkt(TRUE,NET_TCP,net.ip,0x0A000007,40000,80);	//Home machine, no rule
  bad+=FwTestPkt(TRUE,NET_UDP,net.ip,0x08080808,5000,53);	//Not our name server
  bad+=FwTestPkt(TRUE,NET_TCP,net.ip,0x08080404,40000,80);	//Wrong port
  bad+=FwTestPkt(TRUE,NET_TCP,net.ip,0x0A4E0001,40000,7001);	//Just outside the range
  bad+=FwTestPkt(FALSE,NET_ICMP,0x0A000001,net.ip,0,0);	//Ping with no rule
  bad+=FwTestPkt(FALSE,NET_UDP,0x0A000001,NET_IP_ALL,5000,53);	//Broadcast, not DHCP
  bad+=FwARP(0x08080808);
  bad+=!FwARP(0x0A000007);
  bad+=!FwARP(net.ip);			//Telling that it is ours, hearing that it isn't
  net.ip=net.mask=net.gate=0;		//Before we have an address: only the one we want
  net.probe_ip=0x0A000033;
  bad+=!FwARP(0x0A000033);
  bad+=FwARP(0x0A000034);
  net.probe_ip=0;
  net.ip=0x0A000032; net.mask=0xFFFFFF00; net.gate=0x0A000001;
  fw.panic=TRUE;
  bad+=FwTestPkt(TRUE,NET_UDP,net.ip,0x0A000001,5000,53);	//Panic stops everything
  bad+=FwTestPkt(FALSE,NET_TCP,0x0A000007,net.ip,40000,22);
  MemCpy(fw_rules,save_rules,sizeof(CFwRule)*FW_RULE_NUM);
  fw.rule_num=save_num;
  net.probe_ip=probe;
  net.ip=ip; net.mask=mask; net.gate=gate; net.dns1=d1; net.dns2=d2;
  tcp_listen_port=lp;
  fw.passed_in=pin; fw.passed_out=pout;
  fw.ready=save_ready;
  fw.panic=save_panic;
  fw.testing=FALSE;
  return !bad;
}

Bool FwTestParse()
{
  CFwRule r;
  I64 bad=0;
  bad+=FwParseLine("allow tcp 10.0.0.0/4 x",&r);	//Too wide
  bad+=FwParseLine("allow tcp 10.0.0.5/24 x",&r);	//Not the start of a range
  bad+=FwParseLine("allow tcp 10.0.0.5 70000 x",&r);	//No such port
  bad+=FwParseLine("allow icmp gateway 5 x",&r);		//ICMP has no ports
  bad+=FwParseLine("allow web 10.0.0.5",&r);		//No such protocol
  bad+=FwParseLine("deny tcp 10.0.0.5",&r);		//Only "allow" exists
  bad+=FwParseLine("allow tcp example.com 80",&r);	//Names can be made to point elsewhere
  bad+=!FwParseLine("allow tcp 10.77.0.154 8080 Test page",&r);
  bad+=r.port!=8080 || r.ip!=0x0A4D009A || StrCmp(r.why,"Test page");
  return !bad;
}

public Bool FwStart()
{//Load the rules and test. Until this passes, the network can't start.
  fw.ready=FALSE;
  if (!FwTestParse() || !FwTest()) {
    StrCpy(fw.err,"The firewall failed its own test.");
    return FALSE;
  }
  if (!FwLoad())
    return FALSE;
  *fw.err=0;
  fw.ready=TRUE;
  return TRUE;
}

//================================ Commands

public U0 FwPanic(Bool on=TRUE)
{//Cut the network off at once, and keep it off until FwPanic(FALSE).
  fw.panic=on;
  if (on) {
    NetDown;
    "The firewall has cut the network off. FwPanic(FALSE); allows it again.\n";
  } else
    "The network may be started again.\n";
}

U8 *FwProtoSt(I64 proto)
{
  switch (proto) {
    case 0:	   return "any";
    case NET_TCP:  return "tcp";
    case NET_UDP:  return "udp";
    case NET_ICMP: return "icmp";
  }
  return "?";
}

U0 FwRuleSt(U8 *dst,CFwRule *r)
{
  U8 a[32],st[16];
  I64 bits=0,m=r->mask;
  switch (r->kind) {
    case FWA_DNS:  StrCpy(a,"dns"); break;
    case FWA_GATE: StrCpy(a,"gateway"); break;
    case FWA_LAN:  StrCpy(a,"lan"); break;
    default:
      while (m&0x80000000) {
	bits++;
	m=(m<<1)&0xFFFFFFFF;
      }
      if (bits==32)
	StrCpy(a,NetIPSt(st,r->ip));
      else
	StrPrint(a,"%s/%d",NetIPSt(st,r->ip),bits);
  }
  if (r->port)
    StrPrint(dst,"%-5s %-18s %-5d %s",FwProtoSt(r->proto),a,r->port,r->why);
  else
    StrPrint(dst,"%-5s %-18s any   %s",FwProtoSt(r->proto),a,r->why);
}

public U0 FwRep(I64 last=16)
{//The rules, the counts, and the last few things stopped.
  I64 i,j,n=0;
  U8 st[128],ip[16],times[32];
  Bool shown[FW_LOG_NUM];
  CFwDrop *d;
  MemSet(shown,0,sizeof(shown));
  if (fw.panic)
    "$$RED$$The network is cut off (FwPanic). FwPanic(FALSE); allows it again.$$FG$$\n";
  else if (!fw.ready)
    "$$RED$$Not ready: %s The network can't start.$$FG$$\n",fw.err;
  "\n$$PURPLE$$Allowed out$$FG$$ (%s)\n",FW_FILE;
  "  proto address            port  why\n";
  for (i=0;i<fw.rule_num;i++) {
    FwRuleSt(st,&fw_rules[i]);
    "  %Q\n",st;	//A reason is anyone's text
  }
  "  ...and always: DHCP, and answers to SSH callers from our own network.\n";
  "\n$$PURPLE$$Allowed in$$FG$$\n"
	"  Answers from the places above, DHCP, and SSH calls from our own network.\n";
  "\n$$PURPLE$$Counts$$FG$$\n";
  "  In:  %d let in, %d stopped\n",fw.passed_in,fw.drops_in;
  "  Out: %d let out, %d stopped\n",fw.passed_out,fw.drops_out;
  for (i=0;i<FW_LOG_NUM && n<last;i++) {
    d=NULL;
    for (j=0;j<FW_LOG_NUM;j++)		//A repeat stays in its place, so the order is by time
      if (fw_log[j].n && !shown[j] && (!d || fw_log[j].time>d->time))
	d=&fw_log[j];
    if (!d)
      break;
    shown[d-fw_log]=TRUE;
    *times=0;
    if (d->n>1)
      StrPrint(times,", %d times",d->n);
    if (!n)
      "\n$$PURPLE$$Last stopped$$FG$$ (newest first)\n";
    if (d->out)
      "  %5ds ago  out  %-4s to   %s port %d%s\n",(cnts.jiffies-d->time)/JIFFY_FREQ,
	    FwProtoSt(d->proto),NetIPSt(ip,d->ip),d->port,times;
    else
      "  %5ds ago  in   %-4s from %s to port %d%s\n",(cnts.jiffies-d->time)/JIFFY_FREQ,
	    FwProtoSt(d->proto),NetIPSt(ip,d->ip),d->port,times;
    n++;
  }
}

//================================ Settings icon

U0 FwPic(CDC *dc,I64 x,I64 y,I64)
{//A brick wall: four rows, every other one starting with half a brick.
  I64 r,c;
  IcwBox(dc,x+10,y+6,45,33,LTGRAY);		//Mortar
  for (r=0;r<4;r++)
    if (r&1) {
      IcwBox(dc,x+11,y+7+r*8,4,7,RED);
      for (c=0;c<3;c++)
	IcwBox(dc,x+16+c*11,y+7+r*8,10,7,RED);
      IcwBox(dc,x+49,y+7+r*8,5,7,RED);
    } else
      for (c=0;c<4;c++)
	IcwBox(dc,x+11+c*11,y+7+r*8,10,7,RED);
}

U0 FwStatus(U8 *st,I64)
{
  if (fw.panic)
    StrCpy(st,"cut off");
  else if (fw.ready)
    StrPrint(st,"on, %d rules",fw.rule_num);
  else
    StrCpy(st,"not ready");
}

U0 FwOpen(I64)
{
  CDoc *doc;
  I64 choice;
  U8 st[16];
  do {
    FwStatus(st,0);
    doc=SetMenu("Firewall","Status: %s. %d stopped coming in, %d going out.\n",
	  st,fw.drops_in,fw.drops_out);
    DocPrint(doc,"$$MU,\"Show the rules and what was stopped\",LE=1$$\n"
	  "$$MU,\"Change the rules\",LE=2$$\n$$MU,\"Read the rules again\",LE=3$$\n");
    if (fw.panic)
      DocPrint(doc,"$$MU,\"Allow the network again\",LE=5$$\n");
    else
      DocPrint(doc,"$$MU,\"Cut the network off now\",LE=4$$\n");
    choice=SetMenuRun(doc);
    switch (choice) {
      case 1: PopUpPrint("WinTallNew;WinTitle(\"Firewall\");FwRep;ViewOnly;"); break;
      case 2:
	Ed(FW_FILE);
      case 3:
	if (FwLoad)
	  PopUpOk("The rules are read and in use.");
	else
	  PopUpOk(fw.err);
	break;
      case 4: FwPanic(TRUE); break;
      case 5: FwPanic(FALSE); break;
    }
  } while (choice);
}

if (!FwStart)
  "Firewall: %s\n",fw.err;
SettingAdd("Firewall","What may go in and out",&FwPic,&FwOpen,&FwStatus);

#help_index "Network;Network/SSH"
//SshOut.HC - the SSH client: work on another computer from here. See docs/ssh/CLIENT.md.
//
//  Ssh("user@address");			//A terminal there. Ctrl-Alt-C hangs up.
//  SshRun("user@address","ls");		//One command. Shows its answer, returns its exit code
//  SshGet("user@address","there.txt","C:/Home/Here.TXT");	//Copy a file from there
//  SshPut("user@address","C:/Home/Here.TXT","there.txt");	//and to there
//  SshMyKey;		//Your key. Made when you ask for it. Shows the half that goes there
//  SshForget("address");	//That computer has a new key, and you know why
//An address may end in :port.
//
//HOW IT IS PROTECTED
// - The same methods as the server, one of each: curve25519-sha256, ssh-ed25519,
//   chacha20-poly1305@openssh.com. The strict key exchange (against the Terrapin attack) is a must.
// - The other computer's key is shown at the first visit and kept in KnownHosts.TXT. Another key
//   later: no connection. Nothing about the person is sent before that check.
// - The firewall gets one rule, for this address and port, and loses it at the end, however that comes.
// - What the other side sends is checked and shown as text. It is never run, and never a document
//   command. See SshTerm.HC for the screen.
// - The secret half of the person's key stays in ::/etc/ssh, where no program in ring 3 may read.
//   Passwords are typed without showing, sent sealed, wiped, and never written down.
//
//THIS FILE'S SshRun hides a function of the same name inside Ssh.HC (the server), which was
//compiled before and goes on using its own. So load this one last, as NetBoot.HC does.

#define SSHC_KEY_FILE	"::/etc/ssh/UserKey.TXT"
#define SSHC_HOSTS	"::/etc/ssh/KnownHosts.TXT"
#define SSHC_KEY_MARK	"CalicOS-SSH-key-1 "	//Then the secret as 64 hex digits
#define SSHC_HOSTS_MAX	0x40000
#define SSHC_STEP_MS	30000		//Longest wait for an answer, and for one whole packet
#define SSHC_SHOW_MAX	0x400000	//Most text SshRun shows
#define SSHC_FILE_MAX	0x1000000	//Largest file to copy: 16 MB
#define SSHC_PING_S	15		//So long without a word: ask whether anybody is there
#define SSHC_PINGS	4		//Not answered so often: nobody is
#define SSHC_KEYS	1024		//Typed, but not sent yet
#define SSHC_KEY_MOST	32		//Bytes that one key can become
#define SSHC_GONE	-1
#define SSHC_KEPT	90		//See sshc_put
#define SSHC_RULE_OLD	"SSH out, ended"

#define SSHC_CH_EXT	95		//Data for the error output
#define SSHC_BANNER	53
#define SSHC_REQ_OK	81

#define SSHC_SHOW	0		//Where the channel's data goes: text in the window
#define SSHC_SCREEN	1		//the terminal
#define SSHC_FILE	2		//a file in memory

class CSshC:CSsh
{
  CSshC	*next;
  CTask	*task;
  U0	(*old_cb)();		//Its own clean-up at the end of the task
  U8	user[64],host[256],name[272],why[256],rule[48];
  I64	port,deadline,room,exit;
  U8	host_pk[32],mix[64];	//mix: makes our one-time secrets harder to guess
  U8	seed[32],pw[128];	//Here, not on the stack: SshcShut wipes them in every case
  Bool	have_host,ruled,ch_eof,ch_shut,refused,cut;
  U8	auth_list[128];

  I64	mode;
  CVt	*vt;			//SSHC_SCREEN
  U8	keys[SSHC_KEYS];
  U8	*clip;			//Being pasted: clip_at of clip_n bytes are sent
  I64	clip_n,clip_at;
  I64	keys_n,rule_t,say_n;	//say_n: so much of the screen's answers is next
  I64	left;			//Of what SshcSend has to send. -1: nothing was asked for yet
  I64	heard_t,ping_t,pings,owed;	//Signs of life. owed: answers that may still come
  I64	esc,shown,u_left,u_val,line_n;	//SSHC_SHOW
  U8	*show;
  U8	sig[40];		//The signal that ended the program there
  U8	*file,head[32];		//SSHC_FILE: first a line with the size, then exactly that much
  I64	file_n,file_size,head_n;
};

CSshC *sshc_all=NULL;		//Every connection, so that the end of a task finds its own
I64 sshc_num=0;

//================================ Words

U0 SshcFail(CSshC *s,U8 *fmt,...)
{//Why it ends. The first reason counts. Always our own words or cleaned ones.
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv);
  if (!*s->why) {
    st[MinI64(StrLen(st),255)]=0;
    StrCpy(s->why,st);
  }
  Free(st);
  s->done=TRUE;
}

U0 SshcClean(U8 *dst,U8 *src,I64 n,I64 size)
{//Text from outside: plain letters only, cut to size. No dollar signs.
  I64 i=0,ch;
  while (n-->0 && i<size-1) {
    ch=*src++;
    if (ch<CH_SPACE || ch>126 || ch=='$$') ch='.';
    dst[i++]=ch;
  }
  dst[i]=0;
}

U8 *sshc_64="ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

U0 Sshc64(U8 *dst,U8 *src,I64 n,Bool pad)
{//Base64
  I64 v,k,i;
  while (n>0) {
    k=MinI64(n,3);
    v=src[0]<<16;
    if (k>1) v|=src[1]<<8;
    if (k>2) v|=src[2];
    for (i=0;i<4;i++)
      if (i<=k)
	*dst++=sshc_64[(v>>(18-(6*i)))&63];
      else if (pad)
	*dst++='=';
    src+=k;
    n-=k;
  }
  *dst=0;
}

U0 SshcBlob(U8 *blob,U8 *pk)
{//A public key as SSH writes it: 51 bytes
  CSshB b;
  SbInit(&b,blob,51);
  SbCStr(&b,"ssh-ed25519");
  SbStr(&b,pk,32);
}

Bool Sshc64Key(U8 *pk,U8 *st)
{//The key out of 68 letters of base64: the last 32 of 51 bytes
  U8 b[51];
  I64 i,k,v=0;
  for (i=0;i<68;i++) {
    k=0;
    while (k<64 && sshc_64[k]!=st[i])
      k++;
    if (k==64) return FALSE;
    v=(v<<6)|k;
    if ((i&3)==3) {
      b[i/4*3]=v>>16; b[(i/4*3)+1]=v>>8; b[(i/4*3)+2]=v;
      v=0;
    }
  }
  MemCpy(pk,b+19,32);
  return TRUE;
}

U0 SshcPrint(U8 *dst,U8 *pk)
{//Its fingerprint, as ssh-keygen -l shows it. dst: 64 bytes
  U8 blob[51],h[32];
  SshcBlob(blob,pk);
  Sha256(blob,51,h);
  StrCpy(dst,"SHA256:");
  Sshc64(dst+7,h,32,FALSE);
}

Bool SshcAsk()
{//Is there a window to ask in? The SSH server's own task, for one, has none.
  return DocPut && Bt(&Fs->display_flags,DISPLAYf_SHOW);
}

Bool SshcAddr(CSshC *s,U8 *addr)
{//user@address or user@address:port. Only letters that can't mean anything else.
  I64 n=0,ch;
  U8 *a=addr;
  while (*a && *a!='@') {
    ch=*a++;
    if (n>=32 || !('a'<=ch<='z' || 'A'<=ch<='Z' || '0'<=ch<='9' || ch=='_' || ch=='.' || ch=='-') ||
	  !n && (ch=='-' || ch=='.')) return FALSE;
    s->user[n++]=ch;
  }
  s->user[n]=0;
  if (!n || *a++!='@') return FALSE;
  n=0;
  while (*a && *a!=':') {
    if (n>=253) return FALSE;
    ch=*a++;
    if ('A'<=ch<='Z') ch+=32;
    s->host[n++]=ch;
  }
  s->host[n]=0;
  if (!DNSNameOk(s->host) || *s->host=='-') return FALSE;
  s->port=SSH_PORT;
  if (*a==':') {
    a++;
    n=s->port=0;
    while ('0'<=*a<='9' && n++<5)
      s->port=(s->port*10)+*a++-'0';
    if (*a || !(1<=s->port<=65535)) return FALSE;
  }
  if (s->port==SSH_PORT)
    StrCpy(s->name,s->host);
  else
    StrPrint(s->name,"[%s]:%d",s->host,s->port);	//As OpenSSH writes it
  return TRUE;
}

//================================ The firewall's rule

I64 SshcRuleFind(U8 *why)
{
  I64 i;
  for (i=0;i<fw.rule_num;i++)
    if (!StrCmp(fw_rules[i].why,why))
      return i;
  return -1;
}

Bool SshcRuleAdd(CSshC *s,U8 *ip)
{//This address and port, and only while we are connected
  I64 i,n;
  U8 *st;
  CFwRule r;
  if (upd.busy) {		//Again: looking up the name took time. Nothing sleeps from here on
    SshcFail(s,"An update is being fetched. Try again when it is done.");
    return FALSE;
  }
  if (!FwReady) {
    SshcFail(s,"The firewall isn't ready, or has cut the network off. See FwRep;");
    return FALSE;
  }
  StrPrint(s->rule,"SSH out, connection %d",++sshc_num);
  st=MStrPrint("allow tcp %s %d %s",ip,s->port,s->rule);
  i=FwParseLine(st,&r);
  Free(st);
  n=SshcRuleFind(SSHC_RULE_OLD);	//The place of an ended one. Otherwise the end
  if (n<0) n=fw.rule_num;
  if (!i || n>=FW_RULE_NUM) {
    SshcFail(s,"The firewall has no room for another rule.");
    return FALSE;
  }
  s->ruled=TRUE;		//First: then it is taken away, whatever happens
  MemCpy(&fw_rules[n],&r,sizeof(CFwRule));
  if (n==fw.rule_num) fw.rule_num++;
  return TRUE;
}

U0 SshcRuleDel(CSshC *s)
{//Others remember the places of their rules (Update.HC), so none may move. A rule in the middle
//becomes one that fits nothing, and goes when it is the last, or is used again.
  CFwRule *r;
  I64 i;
  if (!s->ruled) return;
  s->ruled=FALSE;
  while ((i=SshcRuleFind(s->rule))>=0) {
    r=&fw_rules[i];
    MemSet(r,0,sizeof(CFwRule));
    r->proto=0xFF;		//No packet has this
    r->mask=0xFFFFFFFF;
    StrCpy(r->why,SSHC_RULE_OLD);
  }
  while (fw.rule_num && fw_rules[fw.rule_num-1].proto==0xFF)
    fw.rule_num--;
}

//================================ Packets

Bool SshcRuleGone(CSshC *s)
{//TCP notices it too and ends the connection. This is the clearer reason, so it is asked first.
  if (!s->ruled || !fw.panic && SshcRuleFind(s->rule)>=0) return FALSE;
  s->cut=TRUE;
  SshcFail(s,"The firewall doesn't allow this connection any more: its rules were read again.");
  return TRUE;
}

Bool SshcWatch(CSshC *s)
{//Once a second: is our rule still there? FwLoad throws it away, and then nothing would arrive.
  if (cnts.jiffies-s->rule_t<JIFFY_FREQ) return TRUE;
  s->rule_t=cnts.jiffies;
  return !SshcRuleGone(s);
}

extern Bool SshcSendB(CSshC *s,CSshB *b);

Bool SshcAlive(CSshC *s)
{//When we wait without an end, a dead network would never be noticed. So ask now and then. A program
//there may be quiet for hours: its computer answers all the same.
  CSshB b;
  CTCP *c=TCPFind(s->tcp);
  I64 t=cnts.jiffies;
  if (!s->authed || !c || t-MaxI64(s->heard_t,s->ping_t)<SSHC_PING_S*JIFFY_FREQ) return TRUE;
  if (s->pings>=SSHC_PINGS) {
    s->cut=TRUE;		//Nobody hears a goodbye
    SshcFail(s,"The other computer doesn't answer any more.");
    return FALSE;
  }
  s->pings++;
  s->ping_t=t;
  if (c->out_len>TCP_RING/2) return TRUE;	//No room. That it isn't taken counts too
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_GLOBAL_REQ);
  SbCStr(&b,"keepalive@openssh.com");	//Nobody has to know it: a no is an answer
  SbByte(&b,1);
  s->owed++;
  return SshcSendB(s,&b);
}

Bool SshcReady(CSshC *s)
{//Is there something to read, or an end to notice?
  CTCP *c=TCPFind(s->tcp);
  return !c || c->in_len || c->state!=TCPS_OPEN || c->fin_got || !net.up;
}

Bool SshcRead(CSshC *s,U8 *d,I64 n)
{//Exactly n bytes, before the deadline of the packet they belong to
  I64 k;
  while (n>0) {
    if (cnts.jiffies>=s->deadline) {
      SshcFail(s,"The other computer stopped in the middle of an answer.");
      return FALSE;
    }
    if (SshcReady(s)) {
      k=TCPRecv(s->tcp,d,n,1);
      if (k<=0) {
	if (!SshcRuleGone(s)) SshcFail(s,"The other computer ended the connection. %s",TCPError(s->tcp));
	return FALSE;
      }
      d+=k; n-=k;
    } else
      Sleep(1);
  }
  return TRUE;
}

Bool SshcSendB(CSshC *s,CSshB *b)
{
  Bool ok=SshSendB(s,b);
  if (!ok && !SshcRuleGone(s)) SshcFail(s,"The connection broke. %s",TCPError(s->tcp));
  return ok;
}

U0 SshcBye(CSshC *s,I64 code,U8 *st)
{//Tell the other side that we go. Our own words only.
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_DISCONNECT);
  SbU32(&b,code);
  SbCStr(&b,st);
  SbCStr(&b,"");
  SshSendB(s,&b);
}

U0 SshcBad(CSshC *s,U8 *what)
{//It broke the rules
  if (!s->done) SshcBye(s,2,what);
  SshcFail(s,"The other computer sent something wrong: %s. The connection was ended.",what);
}

U0 SshcHungUp(CSshC *s)
{//It says goodbye, and perhaps why
  CSshR r;
  U8 *d,st[200];
  I64 n;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  RdU32(&r);
  d=RdStr(&r,&n);
  SshcClean(st,d,n,200);
  SshcFail(s,"The other computer hung up: %s",st);
}

extern U0 SshcDraw(CTask *task,CDC *dc);
extern Bool SshcKex(CSshC *s,Bool first);

I64 SshcGet(CSshC *s,I64 ms,Bool one=FALSE)
{//The next message that means something to us, in s->pl. Its number, or SSHC_GONE.
//ms: how long to wait for it, 0: for ever. one: take one message only, and return 0 if it was of
//the kind that is dealt with here (a sign of life, new keys). Nothing else may follow for hours.
  I64 t0=cnts.jiffies,n;
  CSshR r;
  CSshB b;
  while (!s->done) {
    while (!SshcReady(s)) {
      if (ms && cnts.jiffies-t0>=ms*JIFFY_FREQ/1000) {
	SshcFail(s,"The other computer doesn't answer.");
	return SSHC_GONE;
      }
      if (!SshcWatch(s) || !ms && !SshcAlive(s)) return SSHC_GONE;
      Sleep(1);
    }
    s->deadline=cnts.jiffies+(SSHC_STEP_MS*JIFFY_FREQ/1000);
    if (!SshRecvPkt(s)) {
      if (!*s->why) SshcBad(s,"a packet that is damaged");
      return SSHC_GONE;
    }
    s->heard_t=cnts.jiffies;
    s->pings=0;
    if (s->owed && (s->pl[0]==SSH_REQ_FAIL || s->pl[0]==SSHC_REQ_OK)) {
      s->owed--;			//The answer to SshcAlive
      s->pl[0]=SSH_IGNORE;
    }
    if (s->seq_in>0xF0000000 || s->seq_out>0xF0000000) {
      SshcFail(s,"This connection has been used for too long. Connect again.");
      return SSHC_GONE;
    }
    RdInit(&r,s->pl,s->pl_len);
    RdByte(&r);
    switch (s->pl[0]) {
      case SSH_DISCONNECT:
	SshcHungUp(s);
	return SSHC_GONE;
      case SSH_IGNORE:
      case SSH_DEBUG:
      case SSH_UNIMPL:
      case SSHC_BANNER:
	break;
      case SSH_GLOBAL_REQ:
	RdStr(&r,&n);
	if (RdByte(&r) && !r.bad) {
	  SbInit(&b,s->mb,SSH_MAX_PKT);
	  SbByte(&b,SSH_REQ_FAIL);
	  if (!SshcSendB(s,&b)) return SSHC_GONE;
	}
	break;
      case SSH_KEXINIT:
	if (!s->authed) {
	  SshcBad(s,"new keys before the login");
	  return SSHC_GONE;
	}
	if (!SshcKex(s,FALSE)) return SSHC_GONE;
	break;
      default:
	return s->pl[0];
    }
    if (one) return 0;
    if (ms && cnts.jiffies-t0>=ms*JIFFY_FREQ/1000)	//It talks, but never answers
      SshcFail(s,"The other computer doesn't answer.");
  }
  return SSHC_GONE;
}

//================================ Key exchange

Bool SshcOffer(CSshR *r,U8 *name)
{
  I64 n;
  U8 *l=RdStr(r,&n);
  return !r->bad && SshHasName(l,n,name);
}

Bool SshcKexCheck(CSshC *s)
{//Do they have our methods? They must offer every one.
  CSshR r;
  I64 i,n;
  U8 *l,*miss=NULL;
  RdInit(&r,s->i_s,s->i_s_len);
  for (i=0;i<17;i++)
    RdByte(&r);
  l=RdStr(&r,&n);
  if (!SshHasName(l,n,"curve25519-sha256") && !SshHasName(l,n,"curve25519-sha256@libssh.org"))
    miss="curve25519-sha256";
  if (!s->authed && !SshHasName(l,n,"kex-strict-s-v00@openssh.com") && !miss)
    miss="the strict key exchange (OpenSSH has it since 9.6)";
  if (!SshcOffer(&r,"ssh-ed25519") && !miss) miss="an ssh-ed25519 key";
  for (i=0;i<2;i++)
    if (!SshcOffer(&r,"chacha20-poly1305@openssh.com") && !miss)
      miss="chacha20-poly1305@openssh.com";
  RdStr(&r,&n);
  RdStr(&r,&n);
  for (i=0;i<2;i++)
    if (!SshcOffer(&r,"none") && !miss) miss="sending without compression";
  RdStr(&r,&n);
  RdStr(&r,&n);
  i=RdByte(&r);
  RdU32(&r);
  if (r.bad || r.pos!=r.n) SshcBad(s,"a list of methods that is damaged");
  else if (i) SshcBad(s,"a guess at the method");	//Allowed, but OpenSSH doesn't do it
  else if (miss)
    SshcFail(s,"That computer's SSH is too old for us, or set up without it: %s is missing.",miss);
  return !*s->why;
}

I64 SshcHostLook(CSshC *s,U8 *pk,U8 *old)
{//What do we know about this computer's key? 0 nothing, 1 it is right, 2 it was another one (its
//fingerprint in old), 3 our list is damaged.
  U8 *buf,*l,*e,*w,want[80],blob[51],was[32];
  I64 res=0,n=StrLen(s->name),size;
  *old=0;
  if (!FileFind(SSHC_HOSTS)) return 0;
  if (!(buf=FileRead(SSHC_HOSTS,&size))) return 3;
  SshcBlob(blob,pk);
  Sshc64(want,blob,51,TRUE);
  if (size>SSHC_HOSTS_MAX || StrLen(buf)!=size) res=3;
  l=buf;
  while (*l && res!=1 && res!=3) {
    e=l;
    while (*e && *e!='\n')
      e++;
    if (*e) *e++=0;
    if (w=StrFirstOcc(l,"\r")) *w=0;
    if (!StrNCmp(l,s->name,n) && l[n]==' ') {	//Our line. It must be right in every letter
      w=l+n+1;
      if (StrNCmp(w,"ssh-ed25519 ",12) || StrLen(w+12)!=68)
	res=3;
      else if (!StrCmp(w+12,want))
	res=1;
      else {
	res=2;
	if (!Sshc64Key(was,w+12)) res=3;
	else SshcPrint(old,was);
      }
    }
    l=e;
  }
  Free(buf);
  return res;
}

Bool SshcHostKeep(CSshC *s,U8 *pk)
{
  U8 *old=NULL,*new,b64[80],blob[51],was[80];
  if (FileFind(SSHC_HOSTS) && !(old=FileRead(SSHC_HOSTS))) return FALSE;
  SshcBlob(blob,pk);
  Sshc64(b64,blob,51,TRUE);
  if (old && *old && old[StrLen(old)-1]!='\n')
    new=MStrPrint("%s\n%s ssh-ed25519 %s\n",old,s->name,b64);
  else if (old)
    new=MStrPrint("%s%s ssh-ed25519 %s\n",old,s->name,b64);
  else
    new=MStrPrint("%s ssh-ed25519 %s\n",s->name,b64);
  FileWrite(SSHC_HOSTS,new,StrLen(new));
  Free(old);
  Free(new);
  return SshcHostLook(s,pk,was)==1;	//It must really be there
}

Bool SshcHostCheck(CSshC *s,U8 *pk)
{//Is it the computer it was before? The first time, the person decides.
  U8 now[64],old[80];
  I64 k=SshcHostLook(s,pk,old);
  SshcPrint(now,pk);
  switch (k) {
    case 1: return TRUE;
    case 2:
      SshcFail(s,"STOP. %s shows another key than before. Either it was set up again, or somebody "
	    "is in between and wants to read along.",s->name);
      "\n$$RED$$The key of %s has CHANGED.$$FG$$\n",s->name;
      "Now:    %s\nBefore: %s\n",now,old;
      "Nothing was sent. Only if you know why it changed: SshForget(\"%s",s->host;
      if (s->port!=SSH_PORT) ":%d",s->port;
      "\");\n";
      return FALSE;
    case 3:
      SshcFail(s,"The list of known computers is damaged: %s. Look at it in the editor.",SSHC_HOSTS);
      return FALSE;
  }
  if (!SshcAsk) {
    SshcFail(s,"%s isn't known yet. Connect once from a terminal: Ssh(\"%s@%s\");",s->name,s->user,s->host);
    return FALSE;
  }
  "\nThis is the first visit to %s. Its key:\n\n  $$PURPLE$$%s$$FG$$\n\n",s->name,now;
  "Compare it with the real one. That computer shows it with\n"
	"  ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub\n"
	"It is kept from now on, and another key will be refused.\nIs it the same key ";
  if (!YorN) {
    SshcFail(s,"Not connected. Nothing was kept.");
    return FALSE;
  }
  if (!SshcHostKeep(s,pk)) {
    SshcFail(s,"The key can't be kept in %s, so there is no connection.",SSHC_HOSTS);
    return FALSE;
  }
  return TRUE;
}

I64 SshcKexGet(CSshC *s,Bool first)
{//During an exchange only its own messages may come. Later ones also the empty kinds.
  I64 k;
  s->deadline=cnts.jiffies+(SSHC_STEP_MS*JIFFY_FREQ/1000);	//For all of it
  while (!s->done) {
    if (!SshRecvPkt(s)) {
      if (!*s->why) SshcBad(s,"a packet that is damaged");
      return SSHC_GONE;
    }
    k=s->pl[0];
    if (k==SSH_DISCONNECT) {
      SshcHungUp(s);
      return SSHC_GONE;
    }
    if (first || k!=SSH_IGNORE && k!=SSH_DEBUG) return k;
  }
  return SSHC_GONE;
}

Bool SshcKex(CSshC *s,Bool first)
{//Agree on new keys, and make sure who is there. Not the first: their KEXINIT is in s->pl.
  CSshR r,kr;
  CSshB b;
  CSha256 c;
  U8 *blob,*pk,*qs,*sg,*sig,seed[96],eph[64],qc[32],k[32],h[32],zero[32],host[32];
  I64 i,n,bn,sn;
  Bool ok=FALSE;

  SbInit(&b,s->i_c,1024);
  SbByte(&b,SSH_KEXINIT);
  for (i=0;i<16;i++)
    SbByte(&b,NetRand);
  SbCStr(&b,"curve25519-sha256,curve25519-sha256@libssh.org,kex-strict-c-v00@openssh.com");
  SbCStr(&b,"ssh-ed25519");
  SbCStr(&b,"chacha20-poly1305@openssh.com");
  SbCStr(&b,"chacha20-poly1305@openssh.com");
  SbCStr(&b,"hmac-sha2-256");		//Not used with chacha20-poly1305, but may not be empty
  SbCStr(&b,"hmac-sha2-256");
  SbCStr(&b,"none");
  SbCStr(&b,"none");
  SbCStr(&b,"");
  SbCStr(&b,"");
  SbByte(&b,0);
  SbU32(&b,0);
  s->i_c_len=b.n;
  if (first) {
    if (!SshSendPkt(s,s->i_c,s->i_c_len)) {
      SshcFail(s,"The connection broke. %s",TCPError(s->tcp));
      return FALSE;
    }
    if (SshcKexGet(s,TRUE)!=SSH_KEXINIT) {
      SshcBad(s,"no list of methods");
      return FALSE;
    }
  }
  if (s->pl_len>8192) {
    SshcBad(s,"a list of methods that is too long");
    return FALSE;
  }
  Free(s->i_s);
  s->i_s=MAlloc(s->pl_len);
  MemCpy(s->i_s,s->pl,s->pl_len);
  s->i_s_len=s->pl_len;
  if (!SshcKexCheck(s)) return FALSE;
  if (!first && !SshSendPkt(s,s->i_c,s->i_c_len)) {
    SshcFail(s,"The connection broke. %s",TCPError(s->tcp));
    return FALSE;
  }

  MemCpy(seed,s->mix,64);		//A one-time secret. Even with a poor generator nobody can
  for (i=64;i<96;i++)			//guess it who doesn't have the person's key: mix comes from it
    seed[i]=NetRand;
  Sha512(seed,96,s->mix);
  for (i=0;i<96;i++)
    seed[i]=seed[i]^NetRand;
  Sha512(seed,96,eph);
  MemSet(seed,0,96);
  X25519Base(qc,eph);
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_ECDH_INIT);
  SbStr(&b,qc,32);
  if (!SshcSendB(s,&b)) return FALSE;

  if (SshcKexGet(s,first)!=SSH_ECDH_REPLY) {
    SshcBad(s,"no answer to the key exchange");
    return FALSE;
  }
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  blob=RdStr(&r,&bn);
  qs=RdStr(&r,&n);
  sg=RdStr(&r,&sn);
  if (r.bad || r.pos!=r.n || n!=32) {
    SshcBad(s,"a key exchange that is damaged");
    return FALSE;
  }
  RdInit(&kr,blob,bn);
  ok=RdIs(&kr,"ssh-ed25519");
  pk=RdStr(&kr,&n);
  if (!ok || kr.bad || n!=32 || kr.pos!=kr.n) {
    SshcBad(s,"a host key of another kind");
    return FALSE;
  }
  RdInit(&kr,sg,sn);
  ok=RdIs(&kr,"ssh-ed25519");
  sig=RdStr(&kr,&n);
  if (!ok || kr.bad || n!=64 || kr.pos!=kr.n) {
    SshcBad(s,"a signature of another kind");
    return FALSE;
  }
  X25519(k,eph,qs);
  MemSet(eph,0,64);
  MemSet(zero,0,32);
  if (!MemCmp(k,zero,32)) {
    SshcBad(s,"a key exchange value that gives no secret");
    return FALSE;
  }
  Sha256Init(&c);
  ShaStr(&c,"SSH-2.0-CalicOS_SSH",19);
  ShaStr(&c,s->v_c,StrLen(s->v_c));
  ShaStr(&c,s->i_c,s->i_c_len);
  ShaStr(&c,s->i_s,s->i_s_len);
  ShaStr(&c,blob,bn);
  ShaStr(&c,qc,32);
  ShaStr(&c,qs,32);
  ShaMpint(&c,k);
  Sha256Fin(&c,h);
  ok=Ed25519Verify(sig,h,32,pk);
  if (!ok) {
    SshcBad(s,"a signature that is wrong: it doesn't own the key it shows");
    return FALSE;
  }
  MemCpy(host,pk,32);
  if (first) {
    MemCpy(s->sid,h,32);
    if (!SshcHostCheck(s,host)) {	//May wait for the person. Only now is anything about them sent
      SshcBye(s,11,"Not connected.");
      return FALSE;
    }
    MemCpy(s->host_pk,host,32);
  } else if (MemCmp(s->host_pk,host,32)) {
    SshcBad(s,"another host key in the middle of a connection");
    return FALSE;
  }

  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_NEWKEYS);
  if (!SshcSendB(s,&b)) return FALSE;
  SshKey(s->k_out,k,h,s->sid,'C');
  s->enc_out=TRUE;
  s->seq_out=0;			//The strict exchange counts from 0 again
  if (SshcKexGet(s,first)!=SSH_NEWKEYS || s->pl_len!=1) {
    SshcBad(s,"no switch to the new keys");
    return FALSE;
  }
  SshKey(s->k_in,k,h,s->sid,'D');
  s->enc_in=TRUE;
  s->seq_in=0;
  MemSet(k,0,32);
  s->have_host=TRUE;
  return TRUE;
}

//================================ The person's own key

Bool SshcSeed(U8 *seed)
{//The secret half, from its file. FALSE: there is none, or it is damaged.
  U8 *b;
  I64 i,k,v,n=StrLen(SSHC_KEY_MARK),size;
  Bool ok=FALSE;
  if (!FileFind(SSHC_KEY_FILE) || !(b=FileRead(SSHC_KEY_FILE,&size))) return FALSE;
  if (size>=n+64 && !StrNCmp(b,SSHC_KEY_MARK,n)) {
    ok=TRUE;
    for (i=0;i<64;i++) {
      k=b[n+i];
      v=0;
      if ('0'<=k<='9') v=k-'0';
      else if ('A'<=k<='F') v=k-'A'+10;
      else ok=FALSE;
      if (i&1) seed[i>>1]=(seed[i>>1]<<4)|v;
      else seed[i>>1]=v;
    }
  }
  MemSet(b,0,size);
  Free(b);
  if (!ok) MemSet(seed,0,32);
  return ok;
}

U0 SshcKeyShow(U8 *seed)
{
  U8 pk[32],blob[51],b64[80],st[64];
  Ed25519Pub(pk,seed);
  SshcBlob(blob,pk);
  Sshc64(b64,blob,51,TRUE);
  SshcPrint(st,pk);
  "Your public key. This line may be seen by anybody. It belongs on the other computer, as one\n"
	"line in the file .ssh/authorized_keys of your user there:\n\n";
  "$$PURPLE$$ssh-ed25519 %s calicos$$FG$$\n\n%s\n",b64,st;
}

Bool SshcKeyMake(U8 *seed)
{//32 bytes nobody can guess. A processor without a generator of its own isn't enough for a key
//that is used for years: then the person's typing helps. The moment of each key, in billionths of
//a second, can't be known to anybody.
  CSha512 c;
  U8 h[64],*st;
  I64 i,x,ch,last=0;
  Sha512Init(&c);
  for (i=0;i<64;i++) {
    x=NetRand;
    Sha512Upd(&c,&x,8);
  }
  if (net_rand_weak) {
    "This processor can't make good random numbers. Please type about 60 letters, any letters,\n"
	  "not evenly. They are not shown or kept.\n";
    i=0;
    while (i<60) {
      ch=GetChar(,FALSE);
      x=GetTSC;
      Sha512Upd(&c,&x,8);
      Sha512Upd(&c,&ch,8);
      if (ch!=last) {		//A key held down repeats evenly: it doesn't count
	i++;
	".";
      }
      last=ch;
    }
    "\n";
  }
  x=GetTSC;
  Sha512Upd(&c,&x,8);
  Sha512Fin(&c,h);
  MemCpy(seed,h,32);
  MemSet(h,0,64);
  MemSet(&c,0,sizeof(CSha512));
  st=CAlloc(StrLen(SSHC_KEY_MARK)+80);
  StrCpy(st,SSHC_KEY_MARK);
  for (i=0;i<32;i++)
    CatPrint(st,"%02X",seed[i]);
  CatPrint(st,"\n");
  if (!FileFind("::/etc/ssh",,FUF_JUST_DIRS)) DirMk("::/etc/ssh");
  FileWrite(SSHC_KEY_FILE,st,StrLen(st));
  MemSet(st,0,StrLen(st));
  Free(st);
  MemCpy(h,seed,32);
  i=SshcSeed(seed) && !MemCmp(h,seed,32);	//Read back: is it really there?
  MemSet(h,0,64);
  return i;
}

public U0 SshMyKey()
{//Show the public half of your key. If you have none: make one, after asking.
  U8 seed[32];
  if (SshcSeed(seed))
    SshcKeyShow(seed);
  else if (FileFind(SSHC_KEY_FILE))
    "The file %s is damaged. Nothing was changed. Delete it to make a new key.\n",SSHC_KEY_FILE;
  else if (!SshcAsk)
    "You have no key yet. Type SshMyKey; in a terminal.\n";
  else {
    "You have no key for logging in to other computers yet. The secret half will be kept on this\n"
	  "computer, in %s, and is never sent. Whoever has this disk can read it.\nMake one ",SSHC_KEY_FILE;
    if (YorN) {
      if (SshcKeyMake(seed)) SshcKeyShow(seed);
      else "The key can't be written. There is no new key.\n";
    }
  }
  MemSet(seed,0,32);
}

public U0 SshForget(U8 *address)
{//Forget the key of a computer, "address" or "address:port". The next visit is a first one again.
  CSshC *s=CAlloc(sizeof(CSshC));
  U8 *st=MStrPrint("x@%s",address),*b,*l,*e,*out,ch;
  I64 n=0,k,size;
  Bool ok=TRUE;
  if (!SshcAddr(s,st))
    "That is no address.\n";
  else if (FileFind(SSHC_HOSTS) && (b=FileRead(SSHC_HOSTS,&size))) {
    out=CAlloc(size+1);
    k=StrLen(s->name);
    l=b;
    while (*l) {
      e=l;
      while (*e && *e!='\n')
	e++;
      if (*e) e++;
      ch=*e;
      *e=0;
      if (!StrNCmp(l,s->name,k) && l[k]==' ') n++;
      else StrCpy(out+StrLen(out),l);
      *e=ch;
      l=e;
    }
    if (n) ok=FileWrite(SSHC_HOSTS,out,StrLen(out))!=0;
    if (!ok) "$$RED$$%s can't be written. %s is still known.$$FG$$\n",SSHC_HOSTS,s->name;
    Free(out);
    Free(b);
  } else if (FileFind(SSHC_HOSTS)) {
    ok=FALSE;
    "$$RED$$%s can't be read.$$FG$$\n",SSHC_HOSTS;
  }
  if (*s->name && ok) {
    if (n) "%s is forgotten.\n",s->name;
    else "%s wasn't known.\n",s->name;
  }
  Free(st);
  Free(s);
}

//================================ Logging in

I64 SshcAuthGet(CSshC *s)
{//The answer to a try: TRUE, FALSE or SSHC_GONE
  CSshR r;
  U8 *l;
  I64 n,k=SshcGet(s,SSHC_STEP_MS);
  if (k==SSH_AUTH_OK) {
    s->authed=TRUE;
    return TRUE;
  }
  if (k==SSH_AUTH_FAIL) {
    RdInit(&r,s->pl,s->pl_len);
    RdByte(&r);
    l=RdStr(&r,&n);
    SshcClean(s->auth_list,l,n,128);
    return FALSE;
  }
  if (k==SSH_AUTH_PK_OK) return FALSE;	//It wants a new password: not here
  if (k!=SSHC_GONE) SshcBad(s,"no answer to the login");
  return SSHC_GONE;
}

I64 SshcAuthKey(CSshC *s,U8 *seed)
{//Prove that we have the key: sign this connection's number
  CSshB b;
  U8 pk[32],blob[51],sig[64],msg[512];
  Ed25519Pub(pk,seed);
  SshcBlob(blob,pk);
  SbInit(&b,msg,512);		//What is signed: the session, then the request without its signature
  SbStr(&b,s->sid,32);
  SbByte(&b,SSH_AUTH_REQ);
  SbCStr(&b,s->user);
  SbCStr(&b,"ssh-connection");
  SbCStr(&b,"publickey");
  SbByte(&b,1);
  SbCStr(&b,"ssh-ed25519");
  SbStr(&b,blob,51);
  Ed25519Sign(sig,msg,b.n,seed,pk);
  SbU32(&b,83);			//The signature: 4+11 bytes of name, 4+64 of itself
  SbCStr(&b,"ssh-ed25519");
  SbStr(&b,sig,64);
  MemCpy(s->mb,msg+36,b.n-36);	//The session is only signed, not sent
  b.d=s->mb;
  b.n-=36;
  if (!SshcSendB(s,&b)) return SSHC_GONE;
  return SshcAuthGet(s);
}

I64 SshcAuthPass(CSshC *s)
{//A typed password. It isn't shown, not even its length, and doesn't stay anywhere.
  CSshB b;
  U8 *pw=s->pw;
  I64 n=0,ch=0;
  "Password for %s on %s (not shown): ",s->user,s->name;
  while (ch!='\n') {
    ch=GetChar(,FALSE);
    if (ch==CH_ESC || ch==CH_SHIFT_ESC) {
      MemSet(pw,0,128);
      "\n";
      SshcFail(s,"Not logged in.");
      return SSHC_GONE;
    }
    if (ch==CH_BACKSPACE) {
      if (n) pw[--n]=0;
    } else if (CH_SPACE<=ch<=126 && n<127)
      pw[n++]=ch;
  }
  "\n";
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_AUTH_REQ);
  SbCStr(&b,s->user);
  SbCStr(&b,"ssh-connection");
  SbCStr(&b,"password");
  SbByte(&b,0);
  SbStr(&b,pw,n);
  MemSet(pw,0,128);
  ch=SshcSendB(s,&b);
  MemSet(s->mb,0,1024);
  if (!ch) return SSHC_GONE;
  return SshcAuthGet(s);
}

Bool SshcLogin(CSshC *s,U8 *seed,Bool have_key)
{
  CSshB b;
  CSshR r;
  I64 k=FALSE,i;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_SERVICE_REQ);
  SbCStr(&b,"ssh-userauth");
  if (!SshcSendB(s,&b)) return FALSE;
  if (SshcGet(s,SSHC_STEP_MS)!=SSH_SERVICE_OK) {
    SshcBad(s,"no login service");
    return FALSE;
  }
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  if (!RdIs(&r,"ssh-userauth")) {
    SshcBad(s,"another service");
    return FALSE;
  }
  if (have_key) k=SshcAuthKey(s,seed);
  else {				//Which ways are there? This one is always refused
    SbInit(&b,s->mb,SSH_MAX_PKT);
    SbByte(&b,SSH_AUTH_REQ);
    SbCStr(&b,s->user);
    SbCStr(&b,"ssh-connection");
    SbCStr(&b,"none");
    if (!SshcSendB(s,&b)) return FALSE;
    k=SshcAuthGet(s);
  }
  if (k==FALSE && SshHasName(s->auth_list,StrLen(s->auth_list),"password") && SshcAsk)
    for (i=0;i<3 && k==FALSE;i++)
      k=SshcAuthPass(s);
  if (k==FALSE) {
    if (have_key)
      SshcFail(s,"%s doesn't let %s in with your key. SshMyKey; shows the line that belongs in "
	    ".ssh/authorized_keys there.",s->name,s->user);
    else
      SshcFail(s,"%s wants a key, and you have none yet. Make one with SshMyKey;",s->name);
  }
  return k==TRUE;
}

//================================ Starting and ending a connection

U0 SshcShut(CSshC *s)
{//The end, however it came: also from a killed task. Wipes what is secret.
  CSshC **p=&sshc_all;
  if (s->vt && s->task->draw_it==&SshcDraw) s->task->draw_it=NULL;
  if (s->tcp>=0) {
    TCPAbort(s->tcp);		//At once, while the rule still lets it out. SshcPart is the polite way
    s->tcp=-1;
  }
  SshcRuleDel(s);
  while (*p) {
    if (*p==s) *p=s->next;
    else p=&(*p)->next;
  }
  VtDel(s->vt);
  if (s->ib) MemSet(s->ib,0,SSH_MAX_PKT);
  if (s->mb) MemSet(s->mb,0,SSH_MAX_PKT);
  Free(s->ib); Free(s->ob); Free(s->mb); Free(s->i_c); Free(s->i_s);
  Free(s->show);
  Free(s->clip);
  Free(s->file);
  MemSet(s,0,sizeof(CSshC));
  Free(s);
}

U0 SshcPart(CSshC *s)
{//Say goodbye and wait until it has arrived, 2 seconds at most. Without the rule nothing gets out.
  CTCP *c=TCPFind(s->tcp);
  I64 t0=cnts.jiffies;
  if (!c || c->state!=TCPS_OPEN || s->cut || c->out_len>TCP_RING/2) return;	//SshcShut breaks it off
  if (s->enc_out) SshcBye(s,11,"Goodbye.");
  c->in_len=0;
  c->fin_want=TRUE;
  while (TCPFind(s->tcp)==c && c->state==TCPS_OPEN && cnts.jiffies-t0<2*JIFFY_FREQ) {
    c->in_len=0;		//Nobody reads it any more
    Sleep(1);
  }
  if (TCPFind(s->tcp)==c && c->state==TCPS_WAIT) {
    TCPClose(s->tcp);
    s->tcp=-1;
  }
}

U0 SshcTaskEnd()
{//The window was closed while connected
  CSshC *s=sshc_all,*s1;
  U0 (*cb)();
  cb=NULL;
  while (s) {
    s1=s->next;
    if (s->task==Fs) {
      cb=s->old_cb;
      SshcShut(s);
    }
    s=s1;
  }
  Fs->task_end_cb=cb;
  Exit;
}

Bool SshcVersion(CSshC *s)
{//Each side starts with a line that names its version. Others may come before it, a few.
  I64 n=0,lines=0;
  U8 ch;
  if (TCPSend(s->tcp,"SSH-2.0-CalicOS_SSH\r\n",21)!=21) {
    SshcFail(s,"The connection broke.");
    return FALSE;
  }
  s->deadline=cnts.jiffies+(SSHC_STEP_MS*JIFFY_FREQ/1000);	//For all of it
  while (SshcRead(s,&ch,1)) {
    if (ch=='\n') {
      if (n && s->v_c[n-1]=='\r') n--;
      s->v_c[n]=0;
      if (!StrNCmp(s->v_c,"SSH-",4)) {
	if (!StrNCmp(s->v_c,"SSH-2.0-",8)) return TRUE;
	SshcFail(s,"That computer has an old SSH that isn't safe any more.");
	return FALSE;
      }
      n=0;
      if (++lines>50) break;
    } else {
      if (n>=250 || ch<CH_SPACE && ch!='\r' && ch!='\t') break;
      s->v_c[n++]=ch;
    }
  }
  SshcFail(s,"There is no SSH at that address and port.");
  return FALSE;
}

Bool SshcOpen(CSshC *s)
{//Name, firewall, call, keys, login
  U8 ip_st[16],*seed=s->seed;
  I64 ip;
  Bool have_key,ok;
  if (upd.busy) {		//The updater adds and removes a firewall rule too: one at a time
    SshcFail(s,"An update is being fetched. Try again when it is done.");
    return FALSE;
  }
  if (!net.up || !net.ip) {
    SshcFail(s,"The network is off, or has no address yet.");
    return FALSE;
  }
  if (!(ip=NetLookup(s->host))) {
    SshcFail(s,"The name %s can't be found.",s->host);
    return FALSE;
  }
  have_key=SshcSeed(seed);
  if (net_rand_weak && !have_key) {
    SshcFail(s,"This processor can't make good random numbers. Make your key first: SshMyKey;");
    return FALSE;
  }
  Sha512(seed,32,s->mix);
  s->mix[0]^=1;
  Sha512(s->mix,64,s->mix);		//Nothing of the signing key itself
  NetIPSt(ip_st,ip);
  if (SshcRuleAdd(s,ip_st)) {
    s->tcp=TCPConnect(ip_st,s->port);
    if (s->tcp<0) SshcFail(s,"%s port %d: %s",ip_st,s->port,TCPError);
  }
  ok=s->tcp>=0 && !s->done;
  if (ok) ok=SshcVersion(s);
  if (ok) ok=SshcKex(s,TRUE);
  if (ok) ok=SshcLogin(s,seed,have_key);
  MemSet(seed,0,32);
  return ok;
}

CSshC *SshcNew(U8 *addr)
{
  CSshC *s=CAlloc(sizeof(CSshC));
  s->tcp=-1;
  if (!SshcAddr(s,addr)) {
    "Write it like this: \"user@address\" or \"user@address:port\".\n";
    Free(s);
    return NULL;
  }
  s->ib=MAlloc(SSH_MAX_PKT+64);
  s->ob=MAlloc(SSH_MAX_PKT+64);
  s->mb=MAlloc(SSH_MAX_PKT);
  s->i_c=MAlloc(1024);
  s->show=MAlloc(1024+8);
  s->read=&SshcRead;
  s->task=Fs;
  s->exit=s->left=-1;
  s->old_cb=Fs->task_end_cb;
  s->next=sshc_all;
  sshc_all=s;
  Fs->task_end_cb=&SshcTaskEnd;
  return s;
}

I64 SshcEnd(CSshC *s)
{//Say why, clean up. Returns the exit code, or -1.
  I64 res=s->exit;
  U0 (*cb)();
  cb=s->old_cb;
  BreakLock;			//Ctrl-Alt-C has to wait, or the firewall's rule could stay
  try {
    if (*s->why) "$$RED$$%s$$FG$$\n",s->why;
    SshcPart(s);
  } catch			//Pressed twice: that gets through
    Fs->catch_except=TRUE;
  SshcShut(s);
  Fs->task_end_cb=cb;		//Only now: a window closed while we waited cleans up too
  BreakUnlock;
  return res;
}

//================================ The channel

Bool SshcChanOpen(CSshC *s)
{
  CSshB b;
  CSshR r;
  U8 *d,st[200];
  I64 k,n;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_OPEN);
  SbCStr(&b,"session");
  SbU32(&b,0);
  SbU32(&b,SSH_WIN);
  SbU32(&b,32768);
  if (!SshcSendB(s,&b)) return FALSE;
  k=SshcGet(s,SSHC_STEP_MS);
  if (k==SSHC_GONE) return FALSE;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  if (RdU32(&r) || k!=SSH_CH_OPEN_OK && k!=SSH_CH_OPEN_NO || r.bad) {
    SshcBad(s,"no answer to opening a channel");
    return FALSE;
  }
  if (k==SSH_CH_OPEN_NO) {
    RdU32(&r);
    d=RdStr(&r,&n);
    SshcClean(st,d,n,200);
    SshcFail(s,"The other computer opens no channel: %s",st);
    return FALSE;
  }
  s->ch_peer=RdU32(&r);
  s->ch_win=RdU32(&r);
  s->ch_max=MinI64(RdU32(&r),16384);
  if (r.bad || s->ch_max<256) {
    SshcBad(s,"a channel that is too small");
    return FALSE;
  }
  s->room=SSH_WIN;
  s->ch_open=TRUE;
  return TRUE;
}

U0 SshcChanMsg(CSshC *s,I64 type)
{//One of the messages that hold only the channel's number
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,type);
  SbU32(&b,s->ch_peer);
  SshcSendB(s,&b);
}

U0 SshcShowOut(CSshC *s)
{
  if (s->line_n) {
    s->show[s->line_n]=0;
    "%s",s->show;		//Never as the format itself
    s->line_n=0;
  }
}

U0 SshcShowPut(CSshC *s,I64 ch)
{//A letter of our font into the window. A dollar sign is doubled: then it is only a letter.
  if (s->line_n>1000) SshcShowOut(s);
  if (ch=='$$') s->show[s->line_n++]='$$';
  s->show[s->line_n++]=ch;
}

U0 SshcShow(CSshC *s,U8 *d,I64 n)
{//Text of one command. Escape sequences are left out, UTF-8 becomes our letters.
  I64 ch,g;
  while (n-->0) {
    ch=*d++;
    if (s->shown>=SSHC_SHOW_MAX) {
      SshcShowOut(s);
      SshcFail(s,"It answers without an end. Stopped after %d MB.",SSHC_SHOW_MAX>>20);
      return;
    }
    s->shown++;			//All of it counts, also what isn't shown
    if (ch==CH_ESC) s->esc=1;
    else if (s->esc==1) {		//Just after ESC
      if (ch=='[') s->esc=2;
      else if (ch==']' || ch=='P' || ch=='X' || ch=='^' || ch=='_') s->esc=3;
      else if (ch>=0x30) s->esc=0;
    } else if (s->esc==2) {
      if (0x40<=ch<=0x7E) s->esc=0;
    } else if (s->esc==3) {
      if (ch==7) s->esc=0;
    } else {
      g=0;
      if (ch>=0xC2) {
	s->u_left=1+(ch>=0xE0)+(ch>=0xF0);
	s->u_val=ch&(0x3F>>s->u_left);
      } else if (ch>=0x80) {
	if (s->u_left) {
	  s->u_val=(s->u_val<<6)|(ch&0x3F);
	  if (!--s->u_left && s->u_val>=0xA0) {
	    g=VtGlyphOf(s->u_val);
	    if (g>255) g='*';
	  }
	} else
	  g='?';
      } else {
	s->u_left=0;
	if (ch=='\n' || ch=='\t' || CH_SPACE<=ch<=126) g=ch;
      }
      if (g) SshcShowPut(s,g);
    }
  }
  SshcShowOut(s);
}

U0 SshcFileGot(CSshC *s,U8 *d,I64 n)
{//A line with the size, then exactly that many bytes
  I64 ch,i;
  while (n>0 && !s->file && !s->done) {
    ch=*d++;
    n--;
    if (ch=='\n' && s->head_n) {
      s->head[s->head_n]=0;
      for (i=0;i<s->head_n;i++) {
	if (!('0'<=s->head[i]<='9')) {
	  SshcBad(s,"no size of the file");
	  return;
	}
	s->file_size=(s->file_size*10)+s->head[i]-'0';
      }
      if (s->file_size>SSHC_FILE_MAX) {
	SshcFail(s,"That file is too large: %d bytes. The most is %d MB.",s->file_size,SSHC_FILE_MAX>>20);
	return;
      }
      s->file=MAlloc(s->file_size+1);
    } else if (ch!=CH_SPACE) {
      if (s->head_n>=12) {
	SshcBad(s,"no size of the file");
	return;
      }
      s->head[s->head_n++]=ch;
    }
  }
  if (n>0 && !s->done) {
    if (n>s->file_size-s->file_n)
      SshcBad(s,"more than the file's size");
    else {
      MemCpy(s->file+s->file_n,d,n);
      s->file_n+=n;
    }
  }
}

U0 SshcRoom(CSshC *s)
{//Let the other side send more. Not while many answers of the screen wait: it could ask for more and
//more without taking any.
  CSshB b;
  if (s->done || s->ch_shut || s->room>=SSH_WIN/2 || s->vt && s->vt->out_n-s->vt->out_at>VT_OUT) return;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_WINDOW);
  SbU32(&b,s->ch_peer);
  SbU32(&b,SSH_WIN-s->room);
  if (SshcSendB(s,&b)) s->room=SSH_WIN;
}

U0 SshcData(CSshC *s,CSshR *r,Bool err)
{//Data of the channel, up to the room we gave
  U8 *d;
  I64 n;
  if (err) RdU32(r);
  d=RdStr(r,&n);
  if (r->bad || s->ch_eof || n>s->room || n>32768) {
    SshcBad(s,"data that we have no room for");
    return;
  }
  s->room-=n;
  switch (s->mode) {	//d points into the packet: use it up before anything else is received
    case SSHC_SHOW: SshcShow(s,d,n); break;
    case SSHC_SCREEN:
      if (s->vt) VtFeed(s->vt,d,n);
      break;
    case SSHC_FILE:
      if (err) SshcShow(s,d,n);
      else SshcFileGot(s,d,n);
      break;
  }
  SshcRoom(s);
}

U0 SshcRequest(CSshC *s,CSshR *r)
{//The other side tells how the program ended. It can't ask for anything else.
  I64 n,m,want;
  U8 *type=RdStr(r,&n),*d;
  want=RdByte(r);
  if (r->bad) {
    SshcBad(s,"a request that is damaged");
    return;
  }
  if (n==11 && !MemCmp(type,"exit-status",11)) {
    s->exit=RdU32(r);		//Windows has codes of 32 bits
    if (r->bad) SshcBad(s,"a request that is damaged");
  } else if (n==11 && !MemCmp(type,"exit-signal",11)) {
    d=RdStr(r,&m);
    SshcClean(s->sig,d,m,40);
    s->exit=255;
    if (s->mode!=SSHC_SCREEN) "\n(ended by the signal %s)\n",s->sig;
  }
  if (want && !s->done) SshcChanMsg(s,SSH_CH_NO);
}

I64 SshcStep(CSshC *s,I64 ms=0,Bool one=FALSE)
{//Take one message and act on it. Its number, SSHC_GONE, or 0 (see SshcGet).
  CSshR r;
  I64 k=SshcGet(s,ms,one);
  if (k==SSHC_GONE || !k) return k;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  if (!(SSH_CH_WINDOW<=k<=SSH_CH_NO) || !s->ch_open || RdU32(&r) || r.bad) {
    SshcBad(s,"a message that doesn't fit");	//Our only channel has the number 0
    return SSHC_GONE;
  }
  switch (k) {
    case SSH_CH_WINDOW:
      s->ch_win=MinI64(s->ch_win+RdU32(&r),0xFFFFFFFF);
      break;
    case SSH_CH_DATA: SshcData(s,&r,FALSE); break;
    case SSHC_CH_EXT: SshcData(s,&r,TRUE); break;
    case SSH_CH_EOF:  s->ch_eof=TRUE; break;
    case SSH_CH_REQ:  SshcRequest(s,&r); break;
    case SSH_CH_CLOSE:
      s->ch_eof=s->ch_shut=TRUE;
      SshcChanMsg(s,SSH_CH_CLOSE);
      s->ch_open=FALSE;
      break;
  }
  if (s->done) return SSHC_GONE;
  return k;
}

Bool SshcAskFor(CSshC *s,U8 *what,U8 *st)
{//Start a command ("exec") or the login program ("shell", st NULL), and wait for the yes
  CSshB b;
  I64 k;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_REQ);
  SbU32(&b,s->ch_peer);
  SbCStr(&b,what);
  SbByte(&b,1);
  if (st) SbCStr(&b,st);
  if (b.over) {
    SshcFail(s,"That command is too long.");
    return FALSE;
  }
  if (!SshcSendB(s,&b)) return FALSE;
  do k=SshcStep(s,SSHC_STEP_MS);
  while (k!=SSHC_GONE && k!=SSH_CH_OK && k!=SSH_CH_NO && !s->ch_shut);
  if (k==SSH_CH_OK) return TRUE;
  SshcFail(s,"The other computer refused to start it.");
  return FALSE;
}

Bool SshcSend(CSshC *s,U8 *d,I64 n)
{//All of it, in pieces that fit
  CSshB b;
  I64 k;
  while (n>0 && !s->done) {
    if (s->ch_shut) {
      SshcFail(s,"The other side ended before it had everything.");
      return FALSE;
    }
    if (s->ch_win<=0 || SshcReady(s))
      SshcStep(s,SSHC_STEP_MS,TRUE);
    else {
      k=MinI64(n,MinI64(s->ch_win,s->ch_max));
      SbInit(&b,s->mb,SSH_MAX_PKT);
      SbByte(&b,SSH_CH_DATA);
      SbU32(&b,s->ch_peer);
      SbStr(&b,d,k);
      s->left=n-k;		//Before it goes: if we are stopped now, it may have arrived
      if (!SshcSendB(s,&b)) return FALSE;
      s->ch_win-=k;
      d+=k;
      n-=k;
    }
  }
  return !s->done;
}

U0 SshcToEnd(CSshC *s)
{//Until the program there has ended
  while (!s->done && !s->ch_shut)
    SshcStep(s);
}

U0 SshcCaught(CSshC *s)
{//In a catch: Ctrl-Alt-C, or an error of ours. The connection ends in an orderly way.
  BreakLock;			//Until SshcEnd is done
  Fs->catch_except=TRUE;
  s->cut=TRUE;			//Perhaps in the middle of a packet: nothing more can be sent
  if (Fs->except_ch=='Break') SshcFail(s,"Stopped.");
  else SshcFail(s,"An error in the SSH client: %c",Fs->except_ch);
}

public I64 SshRun(U8 *address,U8 *command)
{//Run one command on another computer and show its answer. Its exit code, or -1 if there was
//no connection. The command gets no input.
  CSshC noreg *s=SshcNew(address);
  if (!s) return -1;
  try {
    if (SshcOpen(s) && SshcChanOpen(s) && SshcAskFor(s,"exec",command)) {
      if (!s->ch_shut) SshcChanMsg(s,SSH_CH_EOF);
      SshcToEnd(s);
    }
  } catch
    SshcCaught(s);
  if (*s->why) s->exit=-1;
  return SshcEnd(s);
}

//================================ Copying files

U8 *SshcQuote(U8 *path)
{//A path for the shell there, in quotes, so that no letter in it means anything. NULL: not a path.
//Paths that don't start with / begin in the person's own folder. They get a ./, so that none looks
//like an option.
  U8 *res,*d;
  I64 n=StrLen(path);
  if (!StrNCmp(path,"~/",2)) {
    path+=2;
    n-=2;
  }
  if (!(1<=n<=1000)) return NULL;
  d=res=CAlloc((4*n)+5);
  *d++='\'';
  if (*path!='/') {
    *d++='.';
    *d++='/';
  }
  while (*path) {
    if (*path<CH_SPACE || *path>126) {
      Free(res);
      return NULL;
    }
    if (*path=='\'') {
      StrCpy(d,"'\\''");
      d+=4;
    } else
      *d++=*path;
    path++;
  }
  *d++='\'';
  *d=0;
  return res;
}

public Bool SshGet(U8 *address,U8 *there,U8 *here)
{//Copy the file "there" on another computer to the file "here". Up to 16 MB. TRUE: it is here, whole.
  CSshC noreg *s;
  U8 noreg *q=SshcQuote(there),*cmd,name[256];
  Bool noreg ok=FALSE;
  SshcClean(name,here,StrLen(here),256);	//To print it
  if (!q || !*here) {
    "The name of a file is missing, or has letters that don't work over SSH.\n";
    Free(q);
    return FALSE;
  }
  if (!(s=SshcNew(address))) {
    Free(q);
    return FALSE;
  }
  s->mode=SSHC_FILE;
  try {
    if (FileFind(here)) {
      if (SshcAsk) {
	"%s is there already. Replace it ",name;
	if (!YorN) SshcFail(s,"Nothing was copied.");
      } else
	SshcFail(s,"%s is there already.",name);
    }
    if (!s->done && SshcOpen(s) && SshcChanOpen(s)) {
      cmd=MStrPrint("wc -c <%s && cat <%s",q,q);
      ok=SshcAskFor(s,"exec",cmd);
      Free(cmd);
      if (ok && !s->ch_shut) SshcChanMsg(s,SSH_CH_EOF);
      SshcToEnd(s);
      ok=FALSE;
      if (!*s->why) {
	if (s->exit || !s->file || s->file_n!=s->file_size)
	  SshcFail(s,"The file didn't arrive whole. Nothing was written here.");
	else {
	  if (FileWrite(here,s->file,s->file_n)) ok=TRUE;	//An older file there proves nothing
	  else SshcFail(s,"%s can't be written.",name);
	}
      }
      if (ok) "%d bytes copied to %s\n",s->file_n,name;
    }
  } catch {
    SshcCaught(s);
    ok=FALSE;
  }
  Free(q);
  SshcEnd(s);
  return ok;
}

//What the shell there does for SshPut. The new file gets a name of its own beside the old one (mktemp),
//with the old one's permissions (cp -p; =rw: the usual ones). If the old one can't be read, or there
//is no room for another copy of it, only its mode is asked for (stat, as GNU and as BSD write it).
//Only when it is whole it takes the old one's place, in one step (mv): there is no moment without a
//whole file. A link is followed first. If a folder of that name was made meanwhile, mv would put the
//file into it: -T says no. Where mv doesn't know -T (not GNU), we look just before.
//However it ends, the file with the odd name goes (trap). It ends with 90 (SSHC_KEPT) only if the old
//file is surely unchanged: the new one never took its place.
//%s: the name in quotes. %d: the size.
U8 *sshc_put="d=%s; if [ -L \"$$d\" ]; then d=$$(readlink -f \"$$d\") || exit 90; fi; "
"if [ -e \"$$d\" ] && { [ ! -f \"$$d\" ] || [ ! -w \"$$d\" ]; }; then "
"echo \"This can't be replaced: $$d\" >&2; exit 90; fi; "
"p=$$(mktemp \"$$d.calicos-XXXXXX\") || exit 90; trap 'rm -f \"$$p\"' EXIT; trap 'exit 1' HUP INT TERM; m=; "
"if [ ! -e \"$$d\" ]; then chmod =rw \"$$p\"; elif ! cp -p \"$$d\" \"$$p\" 2>/dev/null; then "
"m=$$(stat -c %%a \"$$d\" 2>/dev/null || stat -f %%Lp \"$$d\"); fi || exit 90; "
"cat >\"$$p\" && [ $$(wc -c <\"$$p\") -eq %d ] && { [ -z \"$$m\" ] || chmod \"$$m\" \"$$p\"; } || exit 90; "
"mv -fT \"$$p\" \"$$d\" 2>/dev/null || { [ -e \"$$p\" ] && [ ! -d \"$$d\" ] && mv -f \"$$p\" \"$$d\"; } || "
"{ [ ! -e \"$$p\" ] || exit 90; exit 1; }";

I64 SshcSizeOf(U8 *here)
{//How large is this file, unpacked? -1: there is none. It isn't read: it may be far too large.
  CDirEntry de;
  CFile *f;
  U8 blk[BLK_SIZE];
  CArcCompress *arc=blk;
  I64 res=-1;
  MemSet(&de,0,sizeof(CDirEntry));
  if (FileFind(here,&de,FUF_JUST_FILES)) {
    res=de.size;
    if (FileAttr(here)&RS_ATTR_COMPRESSED && res>=sizeof(CArcCompress) && (f=FOpen(here,"r"))) {
      if (FBlkRead(f,blk,0,1)) res=MaxI64(res,arc->expanded_size);	//FileRead would unpack it
      FClose(f);
    }
  }
  Free(de.full_name);
  return res;
}

public Bool SshPut(U8 *address,U8 *here,U8 *there)
{//Copy the file "here" to the file "there" on another computer. Up to 16 MB. An older one there
//is replaced, but only when all of the new one has arrived. TRUE: it is there, whole.
  CSshC noreg *s;
  U8 noreg *q=SshcQuote(there),noreg *buf=NULL,*cmd,name[256];
  I64 noreg size=0;
  Bool noreg ok=FALSE,noreg tried=FALSE,sure;
  SshcClean(name,here,StrLen(here),256);
  if (!q)
    "The name of a file is missing, or has letters that don't work over SSH.\n";
  else if (s=SshcNew(address)) {
    try {
      size=SshcSizeOf(here);
      if (size<0) SshcFail(s,"There is no file %s.",name);
      else if (size<=SSHC_FILE_MAX && !(buf=FileRead(here,&size))) SshcFail(s,"%s can't be read.",name);
      if (size>SSHC_FILE_MAX) SshcFail(s,"That file is too large. The most is %d MB.",SSHC_FILE_MAX>>20);
      if (!s->done && SshcOpen(s) && SshcChanOpen(s)) {
	cmd=MStrPrint(sshc_put,q,size);
	s->left=size;
	tried=TRUE;
	ok=SshcAskFor(s,"exec",cmd);
	Free(cmd);
	if (ok) ok=SshcSend(s,buf,size);
	if (ok && !s->ch_shut) SshcChanMsg(s,SSH_CH_EOF);
	if (ok) SshcToEnd(s);
	ok=!*s->why && !s->exit;
	if (ok) "%s copied, %d bytes\n",name,size;
	else {
	  if (s->exit==SSHC_KEPT) SshcFail(s,"The file wasn't copied.");
	  else SshcFail(s,"The other computer didn't confirm that the file was copied.");
	}
      }
    } catch {
      SshcCaught(s);
      ok=FALSE;
    }
    sure=s->left || s->exit==SSHC_KEPT && !*s->sig;	//Without the last piece nothing is replaced
    SshcEnd(s);
    if (!ok && tried) {
      if (sure) "If there was a file of that name there, it was not changed.\n";
      else "It isn't certain which file is there now: the old one or the new one. It is whole.\n";
    }
  }
  Free(q);
  Free(buf);
  return ok;
}

//================================ The terminal

U0 SshcDraw(CTask *task,CDC *dc)
{//The window manager wants the window's contents. It may be another task's turn: only look.
  CSshC *s=sshc_all;
  CVt *v;
  I64 y;
  while (s && (s->task!=task || !s->vt))
    s=s->next;
  if (!s) return;
  v=s->vt;
  y=v->dc->height;
  dc->color=BLACK;
  GrRect(dc,-task->scroll_x,y-task->scroll_y,task->pix_right-task->pix_left+1,
	task->pix_bottom-task->pix_top+1-y);	//Half a line may be left at the bottom
  GrBlot(dc,-task->scroll_x,-task->scroll_y,v->dc);
}

I64 SshcWindow(Bool tall)
{//This window's size in letters: columns, and rows times 65536
  I64 h=8;
  if (tall) h=16;
  return ClampI64((Fs->pix_right-Fs->pix_left+1)/8,2,VT_COLS_MAX)|
	(ClampI64((Fs->pix_bottom-Fs->pix_top+1)/h,2,VT_ROWS_MAX)<<16);
}

U0 SshcSizeTell(CSshC *s,Bool first)
{//Ask for a terminal of our size, or say that the size changed
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_REQ);
  SbU32(&b,s->ch_peer);
  if (first) {
    SbCStr(&b,"pty-req");
    SbByte(&b,1);
    SbCStr(&b,"xterm-256color");
  } else {
    SbCStr(&b,"window-change");
    SbByte(&b,0);
  }
  SbU32(&b,s->vt->cols);
  SbU32(&b,s->vt->rows);
  SbU32(&b,0);
  SbU32(&b,0);
  if (first) {
    SbU32(&b,11);
    SbByte(&b,3); SbU32(&b,127);	//The key that takes back a letter sends 127
    SbByte(&b,42); SbU32(&b,1);		//We speak UTF-8
    SbByte(&b,0);
  }
  SshcSendB(s,&b);
}

U0 SshcKeyAdd(CSshC *s,U8 *d,I64 n)
{//Typed, or an answer of the screen. The caller has looked whether there is room.
  if (s->keys_n+n<=SSHC_KEYS) {
    MemCpy(s->keys+s->keys_n,d,n);
    s->keys_n+=n;
  }
}

U0 SshcPasteByte(CSshC *s,I64 ch)
{//One of our letters, as UTF-8
  U8 *d=s->clip+s->clip_n;
  if (ch==CH_SHIFT_SPACE) ch=CH_SPACE;
  if (ch>=0x80) ch=vt_437[ch-0x80];
  else if (ch=='\n') ch='\r';		//As the key Enter
  else if (ch!='\t' && !(CH_SPACE<=ch<=126)) return;	//Above all no ESC: it could end the marks
  if (ch<0x80) *d++=ch;
  else if (ch<0x800) {
    *d++=0xC0|(ch>>6);
    *d++=0x80|(ch&0x3F);
  } else {
    *d++=0xE0|(ch>>12);
    *d++=0x80|((ch>>6)&0x3F);
    *d++=0x80|(ch&0x3F);
  }
  s->clip_n=d-s->clip;
}

U0 SshcPaste(CSshC *s)
{//The clipboard's text, as if typed. Programs that want it get marks around it (ESC[200~), so that
//they don't take it for commands. SshcTerm sends it bit by bit.
  CDoc noreg *doc=sys_clip_doc;
  CDocEntry *e;
  Bool noreg unlock=DocLock(doc);
  U8 *st;
  I64 n=0;
  Free(s->clip);
  s->clip=NULL;
  try {
    for (e=doc->head.next;e!=doc;e=e->next) {
      n++;
      if (e->de_flags&DOCEF_TAG && e->tag) n+=StrLen(e->tag);
    }
    s->clip=MAlloc(3*n+16);
    s->clip_n=s->clip_at=0;
    if (s->vt->paste) {
      MemCpy(s->clip,"\x1B[200~",6);
      s->clip_n=6;
    }
    for (e=doc->head.next;e!=doc;e=e->next)
      if (e->type_u8==DOCT_NEW_LINE) SshcPasteByte(s,'\n');
      else if (e->type_u8==DOCT_TAB) SshcPasteByte(s,'\t');
      else if (e->de_flags&DOCEF_TAG && (st=e->tag))
	while (*st)
	  SshcPasteByte(s,*st++);
    if (s->vt->paste) {
      MemCpy(s->clip+s->clip_n,"\x1B[201~",6);
      s->clip_n+=6;
    }
  } catch
    if (unlock) DocUnlock(doc);	//Then on to Ssh, which ends. Everybody else needs the clipboard
  if (unlock) DocUnlock(doc);
}

U0 SshcPasteMore(CSshC *s)
{//The next piece, as much as there is room for. Never a part of a letter.
  I64 n=MinI64(s->clip_n-s->clip_at,SSHC_KEYS-s->keys_n);
  if (n>0 && s->clip_at+n<s->clip_n)
    while (n && (s->clip[s->clip_at+n]&0xC0)==0x80)
      n--;
  if (n>0) {
    SshcKeyAdd(s,s->clip+s->clip_at,n);
    s->clip_at+=n;
  }
  if (s->clip_at>=s->clip_n) {
    Free(s->clip);
    s->clip=NULL;
  }
}

U0 SshcSayMore(CSshC *s)
{//The screen's answers, as much as there is room for
  CVt *v=s->vt;
  I64 n=MinI64(s->say_n,SSHC_KEYS-s->keys_n);
  if (n<=0) return;
  SshcKeyAdd(s,v->out+v->out_at,n);
  v->out_at+=n;
  s->say_n-=n;
  if (v->out_at==v->out_n) v->out_at=v->out_n=0;
}

U0 SshcKeysSend(CSshC *s)
{//As much as goes without waiting
  CTCP *c=TCPFind(s->tcp);
  CSshB b;
  I64 n=MinI64(s->keys_n,MinI64(s->ch_win,s->ch_max));
  if (n<=0 || !c || c->out_len>TCP_RING/2 || s->ch_shut) return;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_DATA);
  SbU32(&b,s->ch_peer);
  SbStr(&b,s->keys,n);
  if (!SshcSendB(s,&b)) return;
  s->ch_win-=n;
  s->keys_n-=n;
  MemCpy(s->keys,s->keys+n,s->keys_n);
}

U0 SshcKeyDo(CSshC *s,I64 ch,I64 sc)
{
  U8 st[32];
  CVt *v=s->vt;
  I64 k=sc.u8[0];
  if (sc&SCF_SHIFT && !(sc&(SCF_CTRL|SCF_ALT)) && (k==SC_PAGE_UP || k==SC_PAGE_DOWN) && !v->alt) {
    if (k==SC_PAGE_UP) v->view=MinI64(v->view+v->rows-1,v->back_n);	//Look back
    else v->view=MaxI64(v->view-v->rows+1,0);
    v->dirty=TRUE;
    return;
  }
  if (sc&SCF_SHIFT && !(sc&(SCF_CTRL|SCF_ALT)) && k==SC_INS) {	//As in the editor
    SshcPaste(s);
    if (v->view) {
      v->view=0;
      v->dirty=TRUE;
    }
    return;
  }
  k=VtKey(v,ch,sc,st);
  if (k && v->view) {
    v->view=0;
    v->dirty=TRUE;
  }
  SshcKeyAdd(s,st,k);
}

U0 SshcTerm(CSshC *s)
{//Until the login program there ends
  CVt *v=s->vt;
  I64 ch,sc,n,size,paint_t=0;
  Bool tall,busy,focus;
  while (!s->done && !s->ch_shut) {
    busy=FALSE;
    if (!s->say_n) {			//Nothing may come between the letters of an answer
      if (s->clip) SshcPasteMore(s);	//Keys typed after it have to wait
      while (!s->clip && s->keys_n+SSHC_KEY_MOST<=SSHC_KEYS && ScanKey(&ch,&sc)) {	//The rest can wait
	SshcKeyDo(s,ch,sc);
	busy=TRUE;
      }
      if (!s->clip) s->say_n=v->out_n-v->out_at;	//Never into pasted text
    }
    SshcSayMore(s);
    SshcRoom(s);
    if (s->keys_n) SshcKeysSend(s);
    for (n=0;n<16 && !s->done && !s->ch_shut && SshcReady(s);n++) {	//A few, then keys again
      SshcStep(s,SSHC_STEP_MS,TRUE);
      busy=TRUE;
    }
    if (!s->done && SshcWatch(s)) SshcAlive(s);
    tall=Bt(&Fs->display_flags,DISPLAYf_TALL_TEXT);
    size=SshcWindow(tall);
    if (!s->done && !s->ch_shut && (size!=(v->cols|(v->rows<<16)) || tall!=v->tall)) {
      VtSize(v,size&0xFFFF,size>>16,tall);
      SshcSizeTell(s,FALSE);
    }
    focus=Fs==sys_focus_task;
    if (focus!=v->focus) {
      v->focus=focus;
      v->dirty=TRUE;
    }
    if ((v->dirty || v->all) && cnts.jiffies-paint_t>=JIFFY_FREQ/60) {
      paint_t=cnts.jiffies;
      VtPaint(v);
    }
    if (busy) Yield;
    else Sleep(2);
  }
}

public I64 Ssh(U8 *address,Bool whole=FALSE)
{//Work on another computer: a terminal there, in this window. exit (or Ctrl-D) ends it, and so
//does Ctrl-Alt-C. Shift-PageUp looks back. whole: use the whole screen, without a frame.
  CSshC noreg *s;
  Bool noreg pushed=FALSE,tall;
  U8 st[STR_LEN];
  I64 size;
  if (!SshcAsk) {
    "Ssh needs a window. For one command use SshRun.\n";
    return -1;
  }
  if (!(s=SshcNew(address))) return -1;
  try {
    "Connecting to %s. Ctrl-Alt-C stops.\n",s->name;
    if (SshcOpen(s) && SshcChanOpen(s)) {
      SettingsPush(,TSF_SAME_SONG);
      pushed=TRUE;
      StrPrint(st,"SSH %.60s",s->host);
      WinTitle(st);
      if (whole) {
	WinBorder(OFF);
	WinHorz(0,TEXT_COLS-1);		//All of it: 80 x 30 tall letters
	WinVert(0,TEXT_ROWS-1);
      } else {
	WinHorz(WinAreaLeft+1,WinAreaRight-wf_rgt);
	WinVert(WinAreaTop+wf_top,WinAreaBot-wf_bot);
      }
      tall=Bt(&Fs->display_flags,DISPLAYf_TALL_TEXT);
      size=SshcWindow(tall);
      s->vt=VtNew(size&0xFFFF,size>>16,tall);
      s->mode=SSHC_SCREEN;
      SshcSizeTell(s,TRUE);
      size=0;
      while (!s->done && size!=SSH_CH_OK && size!=SSH_CH_NO)
	size=SshcStep(s,SSHC_STEP_MS);
      if (size==SSH_CH_NO) SshcFail(s,"The other computer gives no terminal.");
      if (!s->done && SshcAskFor(s,"shell",NULL)) {
	VtPaint(s->vt);
	Fs->draw_it=&SshcDraw;
	SshcTerm(s);
      }
    }
  } catch
    SshcCaught(s);
  BreakLock;			//Until SshcEnd is done
  if (pushed) {
    Fs->draw_it=NULL;		//Before the picture goes
    SettingsPop(,TSF_SAME_SONG);
  }
  if (!*s->why) {		//Nobody could see it on the other screen
    if (*s->sig) "The program there was ended by the signal %s.\n",s->sig;
    else if (s->exit>0) "The program there ended with the code %d.\n",s->exit;
  }
  "Connection to %s closed.\n",s->name;
  if (*s->why) s->exit=-1;
  return SshcEnd(s);
}
;

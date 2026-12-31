#help_index "Network;Network/SSH"
//Ssh.HC - an SSH server, so the machine can be used from another computer on the home network.
//Steve asked for it on 26 Dec 2026. It is the one door into CalicOS, so it is kept small:
//
// - Only machines on our own network can reach it (TCPListen, NetTCP.HC). The firewall (Fw.HC)
//   lets in nothing else.
// - One method of each kind, all modern: curve25519-sha256 to agree keys, ssh-ed25519 for the
//   machine's key and for logging in, chacha20-poly1305@openssh.com to scramble and seal.
// - Login only with a key listed in Keys.HC. No passwords exist, so none can be guessed.
// - One connection at a time. Strangers get 10 tries, then the connection is dropped.
// - Each line you send is Calico C, run in the SSH task. Its output comes back to you.
//
//Exceptions and compiler errors are caught and sent back. Both first wait for the Adam task
//(AdamLog, AdamErr), so a command hangs while Adam is busy with something else.
//
//Keys.HC is made by the build from keys kept OUTSIDE the repository: ssh_host_seed (this
//machine's secret) and ssh_auth_keys (public keys allowed in). See tools/ssh-keys.py.
//Follows RFC 4253 (transport), 4252 (login), 4254 (channels), 8731 (curve25519),
//8709 (ed25519) and OpenSSH's PROTOCOL.chacha20poly1305 and strict key exchange.

#define SSH_PORT	22
#define SSH_MAX_PKT	36000		//Largest packet we take. Channel data is at most 32 KB.
#define SSH_WIN		0x100000	//Room we give the other side to send in
#define SSH_CAP_MAX	0x40000		//Most output kept from one command
#define SSH_IDLE_MS	(30*60*1000)	//Silence before we hang up

#define SSH_DISCONNECT	1
#define SSH_IGNORE	2
#define SSH_UNIMPL	3
#define SSH_DEBUG	4
#define SSH_SERVICE_REQ	5
#define SSH_SERVICE_OK	6
#define SSH_KEXINIT	20
#define SSH_NEWKEYS	21
#define SSH_ECDH_INIT	30
#define SSH_ECDH_REPLY	31
#define SSH_AUTH_REQ	50
#define SSH_AUTH_FAIL	51
#define SSH_AUTH_OK	52
#define SSH_AUTH_PK_OK	60
#define SSH_GLOBAL_REQ	80
#define SSH_REQ_FAIL	82
#define SSH_CH_OPEN	90
#define SSH_CH_OPEN_OK	91
#define SSH_CH_OPEN_NO	92
#define SSH_CH_WINDOW	93
#define SSH_CH_DATA	94
#define SSH_CH_EOF	96
#define SSH_CH_CLOSE	97
#define SSH_CH_REQ	98
#define SSH_CH_OK	99
#define SSH_CH_NO	100

class CSshB
{//A message being built. Writing past cap is refused and remembered.
  U8	*d;
  I64	n,cap;
  Bool	over;
};

class CSshR
{//A message being read. Reading past the end gives zeros and sets bad.
  U8	*d;
  I64	n,pos;
  Bool	bad;
};

class CSsh
{
  I64	tcp,ip;
  U8	v_c[256];		//Their version line, without CR LF
  U8	*i_c,*i_s;		//Both KEXINIT messages, for the exchange hash
  I64	i_c_len,i_s_len;
  U8	sid[32];		//Session id: the first exchange hash
  Bool	enc_in,enc_out,strict,authed,done;
  U8	k_in[64],k_out[64];	//32 bytes main key, then 32 bytes length key
  I64	seq_in,seq_out;
  U8	*ib,*ob,*mb;		//Packet in, packet out, message being built
  U8	*pl;			//Payload of the last packet received
  I64	pl_len,tries;
  I64	ch_peer,ch_win,ch_max,ch_got;	//The one channel: their number, room, packet size
  Bool	ch_open,pty;
  U8	line[1024];
  I64	line_len;
};

U8 ssh_host_pk[32];
Bool ssh_on=FALSE;
CTask *ssh_task=NULL;
U8 *ssh_log=NULL;		//Last few KB of what happened, for the boot log and SshRep
U8 *ssh_cap=NULL;		//Output of the command being run, NULL when none
I64 ssh_cap_len,ssh_cap_dollar;

U0 SshLog(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n;
  if (!ssh_log)
    ssh_log=CAlloc(4096,adam_task);
  n=StrLen(ssh_log);
  if (n+StrLen(st)+32>4000) {		//Keep the newest half
    MemCpy(ssh_log,ssh_log+n/2,n-n/2+1);
    n=StrLen(ssh_log);
  }
  CatPrint(ssh_log,"%5.0fs %s\n",tS,st);
  LogPut(LP_SSH,LL_DETAIL,"%s",st);
  Free(st);
}

//================================ Building and reading messages

U0 SbInit(CSshB *b,U8 *mem,I64 cap)
{
  b->d=mem; b->n=0; b->cap=cap; b->over=FALSE;
}

U0 SbByte(CSshB *b,I64 v)
{
  if (b->n<b->cap)
    b->d[b->n++]=v;
  else
    b->over=TRUE;
}

U0 SbU32(CSshB *b,I64 v)
{
  SbByte(b,v>>24); SbByte(b,v>>16); SbByte(b,v>>8); SbByte(b,v);
}

U0 SbBytes(CSshB *b,U8 *d,I64 n)
{
  if (n<0 || b->n+n>b->cap)
    b->over=TRUE;
  else {
    MemCpy(b->d+b->n,d,n);
    b->n+=n;
  }
}

U0 SbStr(CSshB *b,U8 *d,I64 n)
{
  SbU32(b,n);
  SbBytes(b,d,n);
}

U0 SbCStr(CSshB *b,U8 *st)
{
  SbStr(b,st,StrLen(st));
}

U0 SbMpint(CSshB *b,U8 *k)
{//32 bytes, read as one big-endian number (RFC 8731)
  I64 i=0;
  while (i<32 && !k[i])
    i++;
  if (i<32 && k[i]&0x80) {
    SbU32(b,33-i);
    SbByte(b,0);
  } else
    SbU32(b,32-i);
  SbBytes(b,k+i,32-i);
}

U0 RdInit(CSshR *r,U8 *d,I64 n)
{
  r->d=d; r->n=n; r->pos=0; r->bad=FALSE;
}

I64 RdByte(CSshR *r)
{
  if (r->pos>=r->n) {
    r->bad=TRUE;
    return 0;
  }
  return r->d[r->pos++];
}

I64 RdU32(CSshR *r)
{
  I64 v=RdByte(r)<<24;
  v|=RdByte(r)<<16;
  v|=RdByte(r)<<8;
  return v|RdByte(r);
}

U8 *RdStr(CSshR *r,I64 *_n)
{//Points into the message. Not a copy, and not ended by a 0!
  I64 n=RdU32(r);
  U8 *res;
  if (r->bad || n>r->n-r->pos) {
    r->bad=TRUE;
    *_n=0;
    return "";
  }
  res=r->d+r->pos;
  r->pos+=n;
  *_n=n;
  return res;
}

Bool RdIs(CSshR *r,U8 *st)
{//Is the next string exactly st?
  I64 n;
  U8 *d=RdStr(r,&n);
  if (r->bad || n!=StrLen(st)) return FALSE;
  return !MemCmp(d,st,n);
}

Bool SshHasName(U8 *list,I64 n,U8 *name)
{//Is name in a comma-separated list?
  I64 i=0,j,k=StrLen(name);
  while (i<n) {
    j=i;
    while (j<n && list[j]!=',')
      j++;
    if (j-i==k && !MemCmp(list+i,name,k))
      return TRUE;
    i=j+1;
  }
  return FALSE;
}

//================================ Packets

Bool SshReadN(CSsh *s,U8 *d,I64 n)
{
  I64 k;
  while (n>0) {
    k=TCPRecv(s->tcp,d,n,SSH_IDLE_MS);
    if (k<=0)
      return FALSE;
    d+=k; n-=k;
  }
  return TRUE;
}

U0 SshNonce(U8 *nonce,I64 seq)
{//The packet number, as 8 big-endian bytes
  MemSet(nonce,0,4);
  nonce[4]=seq>>24; nonce[5]=seq>>16; nonce[6]=seq>>8; nonce[7]=seq;
}

U0 SshPolyKey(U8 *key,U8 *nonce,U8 *pk)
{
  U8 zero[32];
  MemSet(zero,0,32);
  ChaCha20(key,nonce,0,zero,pk,32);
}

Bool SshRecvPkt(CSsh *s)
{//One packet into s->pl. FALSE if the connection broke or the packet is bad.
  U8 *b=s->ib,nonce[8],lb[4],pk[32],tag[16];
  I64 len,pad;
  if (!SshReadN(s,b,4))
    return FALSE;
  if (s->enc_in) {
    SshNonce(nonce,s->seq_in);
    ChaCha20(s->k_in+32,nonce,0,b,lb,4);
  } else
    MemCpy(lb,b,4);
  len=(lb[0]<<24)|(lb[1]<<16)|(lb[2]<<8)|lb[3];
  if (len<8 || len>SSH_MAX_PKT) {
    SshLog("bad packet length %d",len);
    return FALSE;
  }
  if (s->enc_in) {
    if (!SshReadN(s,b+4,len+16))
      return FALSE;
    SshPolyKey(s->k_in,nonce,pk);
    Poly1305(tag,b,4+len,pk);
    if (MemCmp(tag,b+4+len,16)) {	//Damaged or forged: never use it
      SshLog("bad seal on packet %d",s->seq_in);
      return FALSE;
    }
    ChaCha20(s->k_in,nonce,1,b+4,b+4,len);
  } else if (!SshReadN(s,b+4,len))
    return FALSE;
  pad=b[4];
  if (pad<4 || pad>len-2)
    return FALSE;
  s->pl=b+5;
  s->pl_len=len-1-pad;
  s->seq_in=(s->seq_in+1)&0xFFFFFFFF;
  return TRUE;
}

Bool SshSendPkt(CSsh *s,U8 *p,I64 n)
{
  U8 *b=s->ob,nonce[8],pk[32];
  I64 pad,len,i;
  if (n<0 || n>SSH_MAX_PKT-64)
    return FALSE;
  if (s->enc_out)		//The length isn't counted for the 8-byte blocks here
    pad=8-((1+n)&7);
  else
    pad=8-((5+n)&7);
  if (pad<4)
    pad+=8;
  len=1+n+pad;
  b[0]=len>>24; b[1]=len>>16; b[2]=len>>8; b[3]=len;
  b[4]=pad;
  MemCpy(b+5,p,n);
  for (i=0;i<pad;i++)
    b[5+n+i]=NetRand;
  if (s->enc_out) {
    SshNonce(nonce,s->seq_out);
    ChaCha20(s->k_out+32,nonce,0,b,b,4);
    ChaCha20(s->k_out,nonce,1,b+4,b+4,len);
    SshPolyKey(s->k_out,nonce,pk);
    Poly1305(b+4+len,b,4+len,pk);
    len+=16;
  }
  s->seq_out=(s->seq_out+1)&0xFFFFFFFF;
  return TCPSend(s->tcp,b,4+len)==4+len;
}

Bool SshSendB(CSsh *s,CSshB *b)
{
  if (b->over)
    return FALSE;
  return SshSendPkt(s,b->d,b->n);
}

U0 SshDisconnect(CSsh *s,U8 *why)
{
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_DISCONNECT);
  SbU32(&b,2);			//Protocol error
  SbCStr(&b,why);
  SbCStr(&b,"");
  SshSendB(s,&b);
  SshLog("hung up: %s",why);
  s->done=TRUE;
}

//================================ Key exchange

U0 ShaStr(CSha256 *c,U8 *d,I64 n)
{
  U8 l[4];
  l[0]=n>>24; l[1]=n>>16; l[2]=n>>8; l[3]=n;
  Sha256Upd(c,l,4);
  Sha256Upd(c,d,n);
}

U0 ShaMpint(CSha256 *c,U8 *k)
{
  U8 tmp[40];
  CSshB b;
  SbInit(&b,tmp,40);
  SbMpint(&b,k);
  Sha256Upd(c,tmp,b.n);
}

U0 SshKey(U8 *out,U8 *k,U8 *h,U8 *sid,I64 letter)
{//64 bytes of key for one direction (RFC 4253 7.2)
  CSha256 c;
  U8 x=letter;
  Sha256Init(&c); ShaMpint(&c,k); Sha256Upd(&c,h,32); Sha256Upd(&c,&x,1); Sha256Upd(&c,sid,32);
  Sha256Fin(&c,out);
  Sha256Init(&c); ShaMpint(&c,k); Sha256Upd(&c,h,32); Sha256Upd(&c,out,32);
  Sha256Fin(&c,out+32);
}

U0 SshKexInitMake(CSsh *s)
{
  CSshB b;
  I64 i;
  SbInit(&b,s->i_s,1024);
  SbByte(&b,SSH_KEXINIT);
  for (i=0;i<16;i++)
    SbByte(&b,NetRand);
  SbCStr(&b,"curve25519-sha256,curve25519-sha256@libssh.org,kex-strict-s-v00@openssh.com");
  SbCStr(&b,"ssh-ed25519");
  SbCStr(&b,"chacha20-poly1305@openssh.com");
  SbCStr(&b,"chacha20-poly1305@openssh.com");
  SbCStr(&b,"hmac-sha2-256");	//Not used with chacha20-poly1305, but may not be empty
  SbCStr(&b,"hmac-sha2-256");
  SbCStr(&b,"none");
  SbCStr(&b,"none");
  SbCStr(&b,"");
  SbCStr(&b,"");
  SbByte(&b,0);
  SbU32(&b,0);
  s->i_s_len=b.n;
}

Bool SshKexCheck(CSsh *s)
{//Does their KEXINIT offer what we have?
  CSshR r;
  U8 *l;
  I64 n,i;
  Bool ok=TRUE;
  RdInit(&r,s->i_c,s->i_c_len);
  RdByte(&r);
  for (i=0;i<16;i++)
    RdByte(&r);
  l=RdStr(&r,&n);
  ok=ok && (SshHasName(l,n,"curve25519-sha256") || SshHasName(l,n,"curve25519-sha256@libssh.org"));
  s->strict=SshHasName(l,n,"kex-strict-c-v00@openssh.com");
  l=RdStr(&r,&n);
  ok=ok && SshHasName(l,n,"ssh-ed25519");
  l=RdStr(&r,&n);
  ok=ok && SshHasName(l,n,"chacha20-poly1305@openssh.com");
  l=RdStr(&r,&n);
  ok=ok && SshHasName(l,n,"chacha20-poly1305@openssh.com");
  RdStr(&r,&n);
  RdStr(&r,&n);
  l=RdStr(&r,&n);
  ok=ok && SshHasName(l,n,"none");
  l=RdStr(&r,&n);
  ok=ok && SshHasName(l,n,"none");
  return ok && !r.bad;
}

Bool SshKex(CSsh *s)
{//Agree on keys, prove who we are, and switch scrambling on.
  CSshR r;
  CSshB b;
  CSha256 c;
  U8 *qc,eph[64],qs[32],k[32],h[32],ks[64],sig[64],sb[96],zero[32];
  I64 n,i;
  CSshB kb,sgb;
  SbInit(&kb,ks,64);
  SbCStr(&kb,"ssh-ed25519");
  SbStr(&kb,ssh_host_pk,32);

  SshKexInitMake(s);
  if (!SshSendPkt(s,s->i_s,s->i_s_len))
    return FALSE;
  if (!SshRecvPkt(s) || !s->pl_len || s->pl[0]!=SSH_KEXINIT || s->pl_len>4096) {
    SshDisconnect(s,"Expected KEXINIT.");
    return FALSE;
  }
  s->i_c=MAlloc(s->pl_len);
  MemCpy(s->i_c,s->pl,s->pl_len);
  s->i_c_len=s->pl_len;
  if (!SshKexCheck(s)) {
    SshDisconnect(s,"This server only speaks curve25519-sha256, ssh-ed25519 and "
	  "chacha20-poly1305@openssh.com.");
    return FALSE;
  }
  if (!SshRecvPkt(s) || s->pl[0]!=SSH_ECDH_INIT) {
    SshDisconnect(s,"Expected KEX_ECDH_INIT.");
    return FALSE;
  }
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  qc=RdStr(&r,&n);
  if (r.bad || n!=32) {
    SshDisconnect(s,"Bad key exchange value.");
    return FALSE;
  }
  for (i=0;i<32;i++)		//A fresh secret, never used again. (Not *(eph(U64 *)+i):
    eph[i]=NetRand;		//in Calico C that wrote somewhere else entirely.)
  Sha512(eph,32,eph);
  X25519Base(qs,eph);
  X25519(k,eph,qc);
  MemSet(eph,0,64);
  MemSet(zero,0,32);
  if (!MemCmp(k,zero,32)) {
    SshDisconnect(s,"Bad key exchange value.");
    return FALSE;
  }
  Sha256Init(&c);
  ShaStr(&c,s->v_c,StrLen(s->v_c));
  ShaStr(&c,"SSH-2.0-CalicOS_SSH",19);
  ShaStr(&c,s->i_c,s->i_c_len);
  ShaStr(&c,s->i_s,s->i_s_len);
  ShaStr(&c,ks,kb.n);
  ShaStr(&c,qc,32);
  ShaStr(&c,qs,32);
  ShaMpint(&c,k);
  Sha256Fin(&c,h);
  Ed25519Sign(sig,h,32,ssh_host_seed,ssh_host_pk);
  SbInit(&sgb,sb,96);
  SbCStr(&sgb,"ssh-ed25519");
  SbStr(&sgb,sig,64);

  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_ECDH_REPLY);
  SbStr(&b,ks,kb.n);
  SbStr(&b,qs,32);
  SbStr(&b,sb,sgb.n);
  if (!SshSendB(s,&b))
    return FALSE;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_NEWKEYS);
  if (!SshSendB(s,&b))
    return FALSE;
  MemCpy(s->sid,h,32);
  SshKey(s->k_in,k,h,s->sid,'C');
  SshKey(s->k_out,k,h,s->sid,'D');
  MemSet(k,0,32);
  s->enc_out=TRUE;
  if (s->strict)
    s->seq_out=0;
  if (!SshRecvPkt(s) || s->pl[0]!=SSH_NEWKEYS) {
    SshDisconnect(s,"Expected NEWKEYS.");
    return FALSE;
  }
  s->enc_in=TRUE;
  if (s->strict)
    s->seq_in=0;
  return TRUE;
}

//================================ Logging in

Bool SshKeyAllowed(U8 *pk)
{
  I64 i;
  for (i=0;i<ssh_auth_num;i++)
    if (!MemCmp(ssh_auth_keys+32*i,pk,32))
      return TRUE;
  return FALSE;
}

U0 SshAuthFail(CSsh *s)
{
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_AUTH_FAIL);
  SbCStr(&b,"publickey");
  SbByte(&b,0);
  SshSendB(s,&b);
  if (++s->tries>=10)
    SshDisconnect(s,"Too many tries.");
}

U0 SshAuth(CSsh *s)
{//One USERAUTH_REQUEST is in s->pl
  CSshR r,kr;
  CSshB b;
  U8 *user,*svc,*alg,*blob,*sg,*kpk,*sig;
  I64 un,sn,an,bn,gn,kn,gl,has_sig;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  user=RdStr(&r,&un);
  svc=RdStr(&r,&sn);
  if (!RdIs(&r,"publickey")) {
    SshAuthFail(s);
    return;
  }
  has_sig=RdByte(&r);
  alg=RdStr(&r,&an);
  blob=RdStr(&r,&bn);
  RdInit(&kr,blob,bn);
  if (r.bad || an!=11 || MemCmp(alg,"ssh-ed25519",11) || !RdIs(&kr,"ssh-ed25519")) {
    SshAuthFail(s);
    return;
  }
  kpk=RdStr(&kr,&kn);
  if (kr.bad || kn!=32 || !SshKeyAllowed(kpk)) {
    SshLog("key not allowed");
    LogPut(LP_SSH,LL_WARNING,"Refused, unknown key, from %d.%d.%d.%d",s->ip.u8[3],s->ip.u8[2],s->ip.u8[1],s->ip.u8[0]);
    SshAuthFail(s);
    return;
  }
  if (!has_sig) {		//"Would this key do?" Yes.
    SbInit(&b,s->mb,SSH_MAX_PKT);
    SbByte(&b,SSH_AUTH_PK_OK);
    SbStr(&b,alg,an);
    SbStr(&b,blob,bn);
    SshSendB(s,&b);
    return;
  }
  sg=RdStr(&r,&gn);
  RdInit(&kr,sg,gn);
  if (r.bad || !RdIs(&kr,"ssh-ed25519")) {
    SshAuthFail(s);
    return;
  }
  sig=RdStr(&kr,&gl);
  if (kr.bad || gl!=64) {
    SshAuthFail(s);
    return;
  }
  //What the key signed: session id, then this request up to the signature (RFC 4252 7)
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbStr(&b,s->sid,32);
  SbByte(&b,SSH_AUTH_REQ);
  SbStr(&b,user,un);
  SbStr(&b,svc,sn);
  SbCStr(&b,"publickey");
  SbByte(&b,1);
  SbStr(&b,alg,an);
  SbStr(&b,blob,bn);
  if (b.over || !Ed25519Verify(sig,b.d,b.n,kpk)) {
    SshLog("bad signature");
    LogPut(LP_SSH,LL_WARNING,"Refused, wrong signature, from %d.%d.%d.%d",s->ip.u8[3],s->ip.u8[2],s->ip.u8[1],s->ip.u8[0]);
    SshAuthFail(s);
    return;
  }
  s->authed=TRUE;
  SshLog("logged in");
  LogPut(LP_SSH,LL_NOTE,"Login from %d.%d.%d.%d",s->ip.u8[3],s->ip.u8[2],s->ip.u8[1],s->ip.u8[0]);
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_AUTH_OK);
  SshSendB(s,&b);
}

//================================ Running Calico C, and catching what it prints

U0 SshCapChar(I64 ch)
{//DolDoc commands ($$FG$$ and so on) are left out. $$$$ is a dollar sign.
  if (ssh_cap_dollar==1) {	//Just after a $$
    if (ch=='$$') {
      if (ssh_cap_len<SSH_CAP_MAX)
	ssh_cap[ssh_cap_len++]='$$';
      ssh_cap_dollar=0;
    } else
      ssh_cap_dollar=2;
    return;
  }
  if (ssh_cap_dollar==2) {	//Inside a command
    if (ch=='$$')
      ssh_cap_dollar=0;
    return;
  }
  if (ch=='$$') {
    ssh_cap_dollar=1;
    return;
  }
  if (ch=='\n' && ssh_cap_len<SSH_CAP_MAX)
    ssh_cap[ssh_cap_len++]='\r';
  if ((ch>=32 || ch=='\n' || ch=='\t') && ssh_cap_len<SSH_CAP_MAX)
    ssh_cap[ssh_cap_len++]=ch;
}

//Everything the SSH task prints stops here: it has no window. While a command runs it is kept.
//(Silent would not do: it switches these hooks off too.)
Bool SshPutKey(I64 ch,I64 sc)
{
  no_warn sc;
  if (!ssh_task || Fs!=ssh_task)
    return FALSE;
  if (ssh_cap && 0<ch<256)
    SshCapChar(ch);
  return TRUE;
}

Bool SshPutS(U8 *st)
{
  if (!ssh_task || Fs!=ssh_task)
    return FALSE;
  if (ssh_cap)
    while (*st)
      SshCapChar(*st++);
  return TRUE;
}

Bool SshChanSend(CSsh *s,U8 *d,I64 n)
{//Data to the other side, within its room and packet size
  CSshB b;
  I64 k;
  CSshR r;
  while (n>0 && !s->done) {
    if (s->ch_win<=0) {		//Wait for room. Only WINDOW_ADJUST matters now.
      if (!SshRecvPkt(s))
	return FALSE;
      if (s->pl[0]==SSH_CH_WINDOW) {
	RdInit(&r,s->pl,s->pl_len);
	RdByte(&r);
	RdU32(&r);
	s->ch_win+=RdU32(&r);
      } else if (s->pl[0]==SSH_CH_CLOSE || s->pl[0]==SSH_DISCONNECT)
	return FALSE;
    } else {
      k=MinI64(MinI64(n,s->ch_win),MinI64(s->ch_max,16384));
      SbInit(&b,s->mb,SSH_MAX_PKT);
      SbByte(&b,SSH_CH_DATA);
      SbU32(&b,s->ch_peer);
      SbStr(&b,d,k);
      if (!SshSendB(s,&b))
	return FALSE;
      s->ch_win-=k;
      d+=k; n-=k;
    }
  }
  return TRUE;
}

I64 SshRun(CSsh *s,U8 *code)
{//Run one piece of Calico C and send back what it printed. 0 if it went well.
  I64 res=0;
  U8 *cap=MAlloc(SSH_CAP_MAX+16),*cmd=NULL;
  ssh_cap_len=0;
  ssh_cap_dollar=0;
  ssh_cap=cap;
  try {
    cmd=BinCommand(code,TRUE);
    if (cmd) ExePutS(cmd);
    else ExePutS(code);
  } catch {
    Fs->catch_except=TRUE;
    ssh_cap=NULL;
    cap[ssh_cap_len]=0;
    CatPrint(cap,"\r\n[exception '%c']\r\n",Fs->except_ch);
    ssh_cap_len=StrLen(cap);
    res=1;
  }
  ssh_cap=NULL;
  Free(cmd);
  cap[ssh_cap_len]=0;
  if (StrMatch("ERROR:",cap))	//The compiler reports its errors without an exception
    res=1;
  SshChanSend(s,cap,ssh_cap_len);
  Free(cap);
  return res;
}

U0 SshPrompt(CSsh *s)
{
  SshChanSend(s,"CalicOS> ",9);
}

U0 SshLineDone(CSsh *s)
{
  s->line[s->line_len]=0;
  s->line_len=0;
  if (s->pty)
    SshChanSend(s,"\r\n",2);
  if (*s->line)
    SshRun(s,s->line);
  SshPrompt(s);
}

U0 SshShellIn(CSsh *s,U8 *d,I64 n)
{//Keys typed in the shell
  I64 i,ch;
  for (i=0;i<n && !s->done;i++) {
    ch=d[i];
    if (ch=='\r' || ch=='\n') {
      if (ch=='\r' || !s->pty)	//A terminal sends CR. Ignore an LF after it.
	SshLineDone(s);
    } else if (ch==8 || ch==127) {
      if (s->line_len) {
	s->line_len--;
	if (s->pty)
	  SshChanSend(s,"\b \b",3);
      }
    } else if (ch==4 && !s->line_len) {	//Ctrl-D: goodbye
      s->done=TRUE;
    } else if (ch==3) {			//Ctrl-C: forget the line
      s->line_len=0;
      if (s->pty)
	SshChanSend(s,"^C\r\n",4);
      SshPrompt(s);
    } else if (ch>=32 && s->line_len<1023) {
      s->line[s->line_len++]=ch;
      if (s->pty)
	SshChanSend(s,&d[i],1);
    }
  }
}

//================================ Channels

U0 SshChanEnd(CSsh *s,I64 status)
{
  CSshB b;
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_REQ);
  SbU32(&b,s->ch_peer);
  SbCStr(&b,"exit-status");
  SbByte(&b,0);
  SbU32(&b,status);
  SshSendB(s,&b);
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_EOF);
  SbU32(&b,s->ch_peer);
  SshSendB(s,&b);
  SbInit(&b,s->mb,SSH_MAX_PKT);
  SbByte(&b,SSH_CH_CLOSE);
  SbU32(&b,s->ch_peer);
  SshSendB(s,&b);
  s->ch_open=FALSE;
}

U0 SshChanReq(CSsh *s)
{
  CSshR r;
  CSshB b;
  U8 *type,*cmd,*code;
  I64 tn,cn,want,ok=FALSE,status;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  RdU32(&r);
  type=RdStr(&r,&tn);
  want=RdByte(&r);
  if (r.bad)
    return;
  if (tn==7 && !MemCmp(type,"pty-req",7)) {
    s->pty=TRUE;
    ok=TRUE;
  } else if (tn==3 && !MemCmp(type,"env",3))
    ok=TRUE;
  else if (tn==13 && !MemCmp(type,"window-change",13))
    ok=TRUE;
  else if (tn==5 && !MemCmp(type,"shell",5))
    ok=TRUE;
  else if (tn==4 && !MemCmp(type,"exec",4)) {
    cmd=RdStr(&r,&cn);
    ok=!r.bad;
  }
  if (want) {
    SbInit(&b,s->mb,SSH_MAX_PKT);
    if (ok)
      SbByte(&b,SSH_CH_OK);
    else
      SbByte(&b,SSH_CH_NO);
    SbU32(&b,s->ch_peer);
    SshSendB(s,&b);
  }
  if (!ok)
    return;
  if (tn==5) {
    SshChanSend(s,"CalicOS. Each line is Calico C. Ctrl-D leaves.\r\n",47);
    SshPrompt(s);
  } else if (tn==4) {		//Run it, send the output, and finish the channel
    code=MAlloc(cn+1);
    MemCpy(code,cmd,cn);
    code[cn]=0;
    SshLog("exec %d bytes",cn);
    status=SshRun(s,code);
    Free(code);
    SshChanEnd(s,status);
  }
}

U0 SshChanOpen(CSsh *s)
{
  CSshR r;
  CSshB b;
  I64 peer,win,max;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  SbInit(&b,s->mb,SSH_MAX_PKT);
  if (RdIs(&r,"session") && !s->ch_open) {
    peer=RdU32(&r);
    win=RdU32(&r);
    max=RdU32(&r);
    s->ch_peer=peer;
    s->ch_win=win;
    s->ch_max=ClampI64(max,256,32768);
    s->ch_got=0;
    s->ch_open=TRUE;
    s->pty=FALSE;
    s->line_len=0;
    SbByte(&b,SSH_CH_OPEN_OK);
    SbU32(&b,peer);
    SbU32(&b,0);			//Our number for it
    SbU32(&b,SSH_WIN);
    SbU32(&b,32768);
  } else {
    peer=RdU32(&r);
    SbByte(&b,SSH_CH_OPEN_NO);
    SbU32(&b,peer);
    SbU32(&b,1);			//Not allowed
    SbCStr(&b,"Only one session, and nothing else.");
    SbCStr(&b,"");
  }
  SshSendB(s,&b);
}

U0 SshChanData(CSsh *s)
{
  CSshR r;
  CSshB b;
  U8 *d;
  I64 n;
  RdInit(&r,s->pl,s->pl_len);
  RdByte(&r);
  RdU32(&r);
  d=RdStr(&r,&n);
  if (r.bad || !s->ch_open)
    return;
  s->ch_got+=n;
  if (s->ch_got>=SSH_WIN/2) {	//Give the room back
    SbInit(&b,s->mb,SSH_MAX_PKT);
    SbByte(&b,SSH_CH_WINDOW);
    SbU32(&b,s->ch_peer);
    SbU32(&b,s->ch_got);
    SshSendB(s,&b);
    s->ch_got=0;
  }
  SshShellIn(s,d,n);
}

//================================ One connection

U0 SshSession(CSsh *s)
{
  CSshR r;
  CSshB b;
  U8 ch;
  I64 n=0;
  TCPSend(s->tcp,"SSH-2.0-CalicOS_SSH\r\n",21);
  while (TRUE) {		//Their version line. Lines before it are allowed and skipped.
    if (TCPRecv(s->tcp,&ch,1,20000)!=1)
      return;
    if (ch=='\n') {
      s->v_c[n]=0;
      if (n && s->v_c[n-1]=='\r')
	s->v_c[n-1]=0;
      if (!MemCmp(s->v_c,"SSH-2.0-",8))
	break;
      n=0;
    } else if (n<255)
      s->v_c[n++]=ch;
    else
      return;
  }
  SshLog("client %s",s->v_c);
  if (!SshKex(s))
    return;
  while (!s->done && SshRecvPkt(s)) {
    if (!s->pl_len)
      break;
    switch (s->pl[0]) {
      case SSH_DISCONNECT:
	s->done=TRUE;
	break;
      case SSH_IGNORE:
      case SSH_DEBUG:
      case SSH_UNIMPL:
	break;
      case SSH_SERVICE_REQ:
	RdInit(&r,s->pl,s->pl_len);
	RdByte(&r);
	SbInit(&b,s->mb,SSH_MAX_PKT);
	if (RdIs(&r,"ssh-userauth") && !s->authed) {
	  SbByte(&b,SSH_SERVICE_OK);
	  SbCStr(&b,"ssh-userauth");
	  SshSendB(s,&b);
	} else
	  SshDisconnect(s,"Service not available.");
	break;
      case SSH_AUTH_REQ:
	if (!s->authed)
	  SshAuth(s);
	break;
      case SSH_GLOBAL_REQ:
	RdInit(&r,s->pl,s->pl_len);
	RdByte(&r);
	RdStr(&r,&n);
	if (RdByte(&r)) {
	  SbInit(&b,s->mb,SSH_MAX_PKT);
	  SbByte(&b,SSH_REQ_FAIL);
	  SshSendB(s,&b);
	}
	break;
      case SSH_KEXINIT:
	SshDisconnect(s,"Changing keys is not supported. Connect again.");
	break;
      default:
	if (!s->authed) {	//Nothing else before logging in
	  SshDisconnect(s,"Log in first.");
	  break;
	}
	switch (s->pl[0]) {
	  case SSH_CH_OPEN:	SshChanOpen(s); break;
	  case SSH_CH_REQ:	SshChanReq(s); break;
	  case SSH_CH_DATA:	SshChanData(s); break;
	  case SSH_CH_WINDOW:
	    RdInit(&r,s->pl,s->pl_len);
	    RdByte(&r);
	    RdU32(&r);
	    s->ch_win+=RdU32(&r);
	    break;
	  case SSH_CH_EOF:
	    if (s->ch_open && !s->pty) {
	      if (s->line_len)
		SshLineDone(s);
	      SshChanEnd(s,0);
	    }
	    break;
	  case SSH_CH_CLOSE:
	    if (s->ch_open)
	      SshChanEnd(s,0);
	    s->done=TRUE;
	    break;
	  case SSH_CH_OK:
	  case SSH_CH_NO:
	    break;
	  default:
	    SbInit(&b,s->mb,SSH_MAX_PKT);
	    SbByte(&b,SSH_UNIMPL);
	    SbU32(&b,(s->seq_in-1)&0xFFFFFFFF);
	    SshSendB(s,&b);
	}
    }
  }
  if (s->ch_open && !s->done)
    SshChanEnd(s,0);
}

U0 SshServe(I64 h)
{//One connection, start to end
  CSsh *s=CAlloc(sizeof(CSsh));
  U8 st[16];
  s->tcp=h;
  s->ip=tcp_conns[h&0xFF].ip;
  s->ib=MAlloc(SSH_MAX_PKT+64);
  s->ob=MAlloc(SSH_MAX_PKT+64);
  s->mb=MAlloc(SSH_MAX_PKT);
  s->i_s=MAlloc(1024);
  SshLog("call from %s",NetIPSt(st,s->ip));
  try
    SshSession(s);
  catch {
    Fs->catch_except=TRUE;
    SshLog("crashed");
  }
  TCPClose(h);
  SshLog("closed");
  MemSet(s->k_in,0,64);
  MemSet(s->k_out,0,64);
  Free(s->ib); Free(s->ob); Free(s->mb); Free(s->i_s); Free(s->i_c);
  Free(s);
}

U0 SshTask(I64 dummy=0)
{
  I64 h;
  no_warn dummy;
  TCPListen(SSH_PORT);
  SshLog("listening on port %d",SSH_PORT);
  while (ssh_on) {
    if ((h=TCPAccept(5000))<0) {
      if (!net.up)
	Sleep(1000);
      TCPListen(SSH_PORT);	//Again, in case the network was restarted
    } else
      SshServe(h);
  }
  TCPListen(0);
  ssh_task=NULL;
}

public U0 SshStart()
{//Let the keys in Keys.HC log in from the home network
  if (ssh_on)
    return;
  Ed25519Pub(ssh_host_pk,ssh_host_seed);
  ssh_on=TRUE;
  ssh_task=Spawn(&SshTask,NULL,"SSH",,,0x80000);
}

public U0 SshStop()
{
  ssh_on=FALSE;
  TCPListen(0);
}

public U0 SshRep()
{
  if (ssh_on)
    "SSH on, port %d\n",SSH_PORT;
  else
    "SSH off\n";
  if (ssh_log)
    "%s",ssh_log;
}

KeyDevAdd(&SshPutKey,&SshPutS,0x10000001,FALSE);

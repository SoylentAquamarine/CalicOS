#help_index "Network;Network/SSH"
//SshPkt.HC - what both ends of an SSH connection share: building and reading messages, sealing and
//opening packets, and working out the keys. Ssh.HC is the server, SshOut.HC the client.
//Follows RFC 4253 and OpenSSH's PROTOCOL.chacha20poly1305. Everything read here comes from a
//stranger: reading past the end of a message gives zeros and sets "bad".

#define SSH_PORT	22
#define SSH_MAX_PKT	36000		//Largest packet we take. Channel data is at most 32 KB.
#define SSH_WIN		0x100000	//Room we give the other side to send in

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
  Bool	(*read)(CSsh *s,U8 *d,I64 n);	//Fetches n bytes: how long that may take differs
  U8	line[1024];
  I64	line_len;
  I64	call_t,last_t;		//When they called, and when we last heard something or ran a command
  U8	*late;			//What was typed while we waited for room to send
  I64	late_n,late_cap;
  Bool	late_eof;		//And that nothing more comes
  Bool	torn;			//A packet left only in part: nothing may follow it
};

U8 *ssh_log=NULL;		//Last few KB of what happened, for the boot log and SshRep

U0 SshLog(U8 *fmt,...)
{
  U8 *st=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n;
  for (n=0;st[n];n++)			//It may hold words of a stranger: no document commands
    if (st[n]<CH_SPACE || st[n]>126 || st[n]=='$$') st[n]='.';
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
  if (!(*s->read)(s,b,4))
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
    if (!(*s->read)(s,b+4,len+16))
      return FALSE;
    SshPolyKey(s->k_in,nonce,pk);
    Poly1305(tag,b,4+len,pk);
    if (MemCmp(tag,b+4+len,16)) {	//Damaged or forged: never use it
      SshLog("bad seal on packet %d",s->seq_in);
      return FALSE;
    }
    ChaCha20(s->k_in,nonce,1,b+4,b+4,len);
  } else if (!(*s->read)(s,b+4,len))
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
  if (n<0 || n>SSH_MAX_PKT-64 || s->torn)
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
  if (TCPSend(s->tcp,b,4+len)==4+len)
    return TRUE;
  s->torn=s->done=TRUE;		//The other side would take the next one for the rest of this one
  return FALSE;
}

Bool SshSendB(CSsh *s,CSshB *b)
{
  if (b->over)
    return FALSE;
  return SshSendPkt(s,b->d,b->n);
}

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

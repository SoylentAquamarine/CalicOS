#help_index "Network/IDS"
#define IDS_RULES "C:/etc/IDS.TXT"
#define IDS_EVENTS "C:/etc/IDSEvents.TXT"
#define IDS_LIMIT 32768

class CIdsRule
{
  I64 proto,src,dst,sport,dport,len;
  U8 pattern[32],msg[65];
};

class CIdsPeer
{
  I64 src,dst,start,count,ports[8],fail_start,fail;
};

class CIdsAttempt
{
  I64 src,dst,port,when;
};

class CIds
{
  CIdsRule rules[16];
  CIdsPeer peers[32];
  CIdsAttempt pending[64];
  I64 nr,peer_next,syn_next,used,alerts,quiet,lost;
  U8 events[IDS_LIMIT+BLK_SIZE];
};

I64 IdsRead(U8 *name,U8 *buf,I64 max)
{//Caller supplies a whole number of blocks plus a terminator.
  CFile *f;
  I64 n;
  if (!(f=FOpen(name,"r")))
    return -1;
  n=FSize(f);
  if (n<0 || n>max || (n && !FBlkRead(f,buf,0,(n+BLK_SIZE-1)/BLK_SIZE)))
    n=-1;
  FClose(f);
  if (n>=0)
    buf[n]=0;
  return n;
}

I64 IdsPort(U8 *s)
{
  I64 n=0;
  if (!StrCmp(s,"any"))
    return 0;
  if (!*s || *s=='0')
    return -1;
  while (*s) {
    if (*s<'0' || *s>'9')
      return -1;
    n=n*10+*s++-'0';
    if (n>65535)
      return -1;
  }
  return n;
}

I64 IdsHex(U8 ch)
{
  if ('0'<=ch<='9') return ch-'0';
  if ('a'<=ch<='f') return ch-'a'+10;
  if ('A'<=ch<='F') return ch-'A'+10;
  return -1;
}

Bool IdsLine(CIdsRule *r,U8 *s)
{//Line length checked before FwWord so no field can be truncated.
  U8 w[161];
  I64 i,n,a,b;
  s=FwWord(s,w,161);
  if (!StrCmp(w,"tcp")) r->proto=NET_TCP;
  else if (!StrCmp(w,"udp")) r->proto=NET_UDP;
  else if (!StrCmp(w,"icmp")) r->proto=NET_ICMP;
  else if (StrCmp(w,"any")) return FALSE;
  s=FwWord(s,w,161);
  if (StrCmp(w,"any") && !(r->src=NetIPParse(w))) return FALSE;
  s=FwWord(s,w,161);
  if ((r->sport=IdsPort(w))<0) return FALSE;
  s=FwWord(s,w,161);
  if (StrCmp(w,"any") && !(r->dst=NetIPParse(w))) return FALSE;
  s=FwWord(s,w,161);
  if ((r->dport=IdsPort(w))<0) return FALSE;
  if (r->proto==NET_ICMP && (r->sport || r->dport)) return FALSE;
  s=FwWord(s,w,161);
  if (StrCmp(w,"-")) {
    n=StrLen(w);
    if (!n || n>64 || (n&1)) return FALSE;
    for (i=0;i<n;i+=2) {
      a=IdsHex(w[i]);
      b=IdsHex(w[i+1]);
      if (a<0 || b<0) return FALSE;
      r->pattern[r->len++]=a*16+b;
    }
  }
  while (*s==' ' || *s=='\t') s++;
  n=StrLen(s);
  if (!n || n>64) return FALSE;
  for (i=0;i<n;i++)
    if (s[i]<32 || s[i]>126 || s[i]==36) return FALSE;
  StrCpy(r->msg,s);
  return TRUE;
}

Bool IdsLoad(CIds *d)
{
  U8 *sample="# proto src sport dst dport hex message\n"
             "icmp any any any any - ICMP traffic\n"
             "tcp any any any 22 5353482D SSH client banner\n";
  U8 buf[4097],*s;
  I64 i,n,start=0,line=1;
  if (!FileFind(IDS_RULES)) {
    MemSet(buf,0,BLK_SIZE);
    StrCpy(buf,sample);
    if (!FileWrite(IDS_RULES,buf,StrLen(buf))) return FALSE;
  }
  n=IdsRead(IDS_RULES,buf,4096);
  if (n<0) return FALSE;
  for (i=0;i<=n;i++) {
    if (i<n && !buf[i]) return FALSE;
    if (i==n || buf[i]=='\n') {
      buf[i]=0;
      if (i>start && buf[i-1]=='\r') buf[i-1]=0;
      s=buf+start;
      if (StrLen(s)>160 || StrFirstOcc(s,"\r")) {
        "Bad IDS line %d\n",line;
        return FALSE;
      }
      while (*s==' ' || *s=='\t') s++;
      if (*s && *s!='#') {
        if (d->nr>=16 || !IdsLine(&d->rules[d->nr],s)) {
          "Bad IDS rule on line %d\n",line;
          return FALSE;
        }
        d->nr++;
      }
      start=i+1;
      line++;
    }
  }
  return TRUE;
}

Bool IdsMatch(CIdsRule *r,CNetPkt *p)
{
  I64 i,n=p->data_len;
  if ((r->proto && r->proto!=p->ip_proto) ||
      (r->src && r->src!=p->ip_src) || (r->dst && r->dst!=p->ip_dst) ||
      (r->sport && r->sport!=p->src_port) || (r->dport && r->dport!=p->dst_port))
    return FALSE;
  if (!r->len) return TRUE;
  if (n>256) n=256;
  for (i=0;i+r->len<=n;i++)
    if (p->data[i]==r->pattern[0] && !MemCmp(p->data+i,r->pattern,r->len))
      return TRUE;
  return FALSE;
}

F64 ids_next=0;

U0 IdsAlert(CIds *d,I64 stamp,I64 src,I64 dst,I64 port,U8 *msg)
{//Throttle on processing time even when draining a backlog.
  U8 a[16],b[16],line[192];
  I64 n;
  if (tS<ids_next) {
    d->quiet++;
    return;
  }
  ids_next=tS+2.0;
  StrPrint(line,"IDS %d %s -> %s:%d %s\n",stamp,NetIPSt(a,src),NetIPSt(b,dst),port,msg);
  LogPut(LP_INTRUSION,LL_WARNING,"%s",line);
  d->alerts++;
  n=StrLen(line);
  if (d->used+n>IDS_LIMIT)
    d->used=0;
  MemCpy(d->events+d->used,line,n);
  d->used+=n;
  MemSet(d->events+d->used,0,BLK_SIZE);
  if (!FileWrite(IDS_EVENTS,d->events,d->used))
    "IDS event write failed.\n";
}

CIdsPeer *IdsPeer(CIds *d,I64 src,I64 dst)
{
  I64 i;
  CIdsPeer *q;
  for (i=0;i<32;i++) {
    q=&d->peers[i];
    if (q->src==src && q->dst==dst) return q;
  }
  q=&d->peers[d->peer_next++%32];
  MemSet(q,0,sizeof(CIdsPeer));
  q->src=src;
  q->dst=dst;
  return q;
}

U0 IdsFail(CIds *d,CIdsAttempt *a,I64 now)
{
  CIdsPeer *q=IdsPeer(d,a->src,a->dst);
  if (!q->fail || now-q->fail_start>=60) {
    q->fail_start=now;
    q->fail=0;
  }
  if (++q->fail==3)
    IdsAlert(d,now,a->src,a->dst,22,"Repeated SSH connection failures");
  a->port=0;
}

U0 IdsExpire(CIds *d,I64 now)
{
  I64 i;
  CIdsAttempt *a;
  for (i=0;i<64;i++) {
    a=&d->pending[i];
    if (a->port && now-a->when>=10)
      IdsFail(d,a,now);
  }
}

U0 IdsTCP(CIds *d,CNetPkt *p,Bool sent,I64 now)
{
  I64 i,f=p->tcp_flags,src=p->ip_src,dst=p->ip_dst,port=p->src_port;
  CIdsPeer *q;
  CIdsAttempt *a;
  Bool syn=!sent && (f&TCPF_SYN) && !(f&TCPF_ACK);
  if (syn) {
    q=IdsPeer(d,src,dst);
    if (!q->count || now-q->start>=10) {
      q->start=now;
      q->count=0;
    }
    for (i=0;i<q->count && q->ports[i]!=p->dst_port;i++)
      ;
    if (i==q->count && i<8) {
      q->ports[q->count++]=p->dst_port;
      if (q->count==8)
        IdsAlert(d,now,src,dst,p->dst_port,"Possible TCP port scan");
    }
  }
  if (sent) {
    if (port!=22) return;
    src=p->ip_dst;
    dst=p->ip_src;
    port=p->dst_port;
  } else if (p->dst_port!=22)
    return;
  for (i=0;i<64;i++) {
    a=&d->pending[i];
    if (a->port==port && a->src==src && a->dst==dst) {
      if (f&TCPF_RST)
        IdsFail(d,a,now);
      else if (!sent && !syn && (f&TCPF_ACK))
        a->port=0;
      return;
    }
  }
  if (syn) {
    a=&d->pending[d->syn_next++%64];
    a->src=src;
    a->dst=dst;
    a->port=port;
    a->when=now;
  }
}

U0 IdsFrame(CIds *d,CCapFrame *f)
{
  CNetPkt p;
  I64 i,now=f->usec/1000000;
  IdsExpire(d,now);
  if (f->size<=0 || f->size>NET_BUF ||
      NetPktParse(&p,f->data,f->size)!=NETR_OK || p.eth_type!=NET_TYPE_IP)
    return;
  if (p.ip_proto==NET_TCP)
    IdsTCP(d,&p,f->sent,now);
  for (i=0;i<d->nr;i++)
    if (IdsMatch(&d->rules[i],&p)) {
      IdsAlert(d,now,p.ip_src,p.ip_dst,p.dst_port,d->rules[i].msg);
      return;
    }
}

public U0 IDS(I64 seconds=60)
{//Own the capture only for the duration of this foreground command.
  CIds *d;
  CCapFrame f;
  I64 seq=1,last;
  F64 end;
  Bool active=FALSE;
  if (seconds<1 || seconds>86400 || Gs->num || CapAlive) {
    "IDS needs CPU 0, free capture and 1-86400 seconds.\n";
    return;
  }
  if (!(d=CAlloc(sizeof(CIds)))) return;
  try {
    if (FileFind(IDS_EVENTS))
      d->used=IdsRead(IDS_EVENTS,d->events,IDS_LIMIT);
    if (d->used<0 || !IdsLoad(d))
      "Check IDS.TXT and IDSEvents.TXT in C:/etc.\n";
    else if (CapAlive || !Capture(TRUE))
      "IDS capture unavailable.\n";
    else {
      active=TRUE;
      "IDS watching for %d seconds with %d rules.\n",seconds,d->nr;
      end=tS+ToF64(seconds);
      while (tS<end && CapMine) {
        last=CapLast;
        if (last-seq>=CAP_COUNT) {
          d->lost+=last-CAP_COUNT+1-seq;
          seq=last-CAP_COUNT+1;
        }
        if (last<seq)
          IdsExpire(d,(cap_epoch+ToI64((tS-cap_begin)*1000000.0))/1000000);
        if (last>seq+31) last=seq+31;
        while (seq<=last) {
          if (CapRead(seq,&f))
            IdsFrame(d,&f);
          else
            d->lost++;
          seq++;
        }
        Sleep(10);
      }
    }
  } catch {
    Fs->catch_except=TRUE;
    "IDS interrupted.\n";
  }
  if (active && CapMine) CapClear;
  "IDS alerts %d, suppressed %d, overwritten %d.\n",d->alerts,d->quiet,d->lost;
  Free(d);
}

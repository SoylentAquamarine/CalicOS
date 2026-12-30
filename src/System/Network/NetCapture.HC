#help_index "Network/Capture"
//Like NetTake, all ring operations run on CPU 0 without yielding.
#define CAP_COUNT 128

public class CCapFrame
{
  I64 seq,usec,size;
  Bool sent;
  U8 data[NET_BUF];
};

CCapFrame cap_ring[CAP_COUNT];
CTask *cap_owner=NULL;
I64 cap_task,cap_seq=0,cap_proto,cap_host,cap_port,cap_epoch;
F64 cap_begin;

Bool CapAlive()
{
  return cap_owner && TaskValidate(cap_owner) && cap_owner->task_num==cap_task;
}

Bool CapMine()
{
  return !Gs->num && Fs==cap_owner && Fs->task_num==cap_task;
}

public Bool Capture(Bool on,U8 *proto=NULL,U8 *host=NULL,I64 port=0)
{//Validate before replacing a session. Stopping keeps the last frames.
  I64 kind=0,ip=0,t,utc;
  CDateStruct ds;
  if (Gs->num || (CapAlive && !CapMine))
    return FALSE;
  if (!on) {
    cap_on=FALSE;
    return TRUE;
  }
  if (proto) {
    if (!StrICmp(proto,"ARP")) kind=NET_TYPE_ARP;
    else if (!StrICmp(proto,"IP")) kind=NET_TYPE_IP;
    else if (!StrICmp(proto,"ICMP")) kind=NET_ICMP;
    else if (!StrICmp(proto,"TCP")) kind=NET_TCP;
    else if (!StrICmp(proto,"UDP")) kind=NET_UDP;
    else if (!StrICmp(proto,"DNS")) kind=53;
    else return FALSE;
  }
  if (host) {
    ip=NetIPParse(host);
    if (!ip)
      return FALSE;
  }
  if (port<0 || port>65535)
    return FALSE;

  //Invert NetTimeLocal once. Use elapsed time across subsequent clock changes.
  Date2Struct(&ds,Now);
  t=NtpDays(ds.year,ds.mon,ds.day_of_mon)*86400+ds.hour*3600+ds.min*60+ds.sec;
  utc=t-SetNum("time_zone",-300,-720,840)*60;
  utc+=t-NetTimeLocal(utc);
  if (utc<0 || utc>0xFFFFFFFF || (CapAlive && !CapMine))
    return FALSE;
  cap_begin=tS;
  cap_epoch=utc*1000000+ds.sec100*10000+ds.sec10000*100;
  cap_owner=Fs;
  cap_task=Fs->task_num;
  cap_proto=kind;
  cap_host=ip;
  cap_port=port;
  cap_seq=0;
  MemSet(cap_ring,0,sizeof(CCapFrame)*CAP_COUNT);
  cap_on=TRUE;
  return TRUE;
}

public Bool CapClear()
{
  if (Gs->num || (CapAlive && !CapMine))
    return FALSE;
  cap_on=FALSE;
  cap_seq=0;
  MemSet(cap_ring,0,sizeof(CCapFrame)*CAP_COUNT);
  cap_owner=NULL;
  return TRUE;
}

Bool CapMatch(CNetPkt *p)
{
  if (p->reason)
    return !cap_proto && !cap_host && !cap_port;
  if (cap_proto==53) {
    if (p->src_port!=53 && p->dst_port!=53)
      return FALSE;
  } else if (cap_proto && cap_proto!=p->eth_type && cap_proto!=p->ip_proto)
    return FALSE;
  if (cap_host && cap_host!=p->ip_src && cap_host!=p->ip_dst &&
      cap_host!=p->arp_src_ip && cap_host!=p->arp_dst_ip)
    return FALSE;
  return !cap_port || cap_port==p->src_port || cap_port==p->dst_port;
}

U0 CapRecord(CNetPkt *p,U8 *buf,I64 size,Bool sent)
{
  CCapFrame *f;
  if (!CapAlive) {
    CapClear;
    return;
  }
  if (size<=0 || size>NET_BUF || !CapMatch(p))
    return;
  f=&cap_ring[cap_seq%CAP_COUNT];
  f->seq=++cap_seq;
  f->usec=cap_epoch+ToI64((tS-cap_begin)*1000000.0);
  f->sent=sent;
  f->size=size;
  MemCpy(f->data,buf,size);
}

public I64 CapLast()
{//Sequence numbers start at one on each Capture(TRUE).
  if (!CapMine)
    return -1;
  return cap_seq;
}

public Bool CapRead(I64 seq,CCapFrame *dst)
{//Copy out. Never lend a pointer into the live ring.
  CCapFrame *f;
  if (!CapMine || !dst || seq<=0 || seq>cap_seq || seq<=cap_seq-CAP_COUNT)
    return FALSE;
  f=&cap_ring[(seq-1)%CAP_COUNT];
  MemCpy(dst,f,sizeof(CCapFrame));
  return TRUE;
}

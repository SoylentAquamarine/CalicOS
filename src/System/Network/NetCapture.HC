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
  if (!cap_owner || !TaskValidate(cap_owner)) return FALSE;
  return cap_owner->task_num==cap_task;
}

Bool CapMine()
{
  return !Gs->num && Fs==cap_owner && Fs->task_num==cap_task;
}

public Bool Capture(Bool on,U8 *proto=NULL,U8 *host=NULL,I64 port=0)
{//Validate before replacing a session. Stopping keeps the last frames.
  I64 kind=0,ip=0,t,utc;
  CDateStruct ds;
  F64 stamp;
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
  stamp=tS;
  Date2Struct(&ds,Now+local_time_offset);
  t=NtpDays(ds.year,ds.mon,ds.day_of_mon)*86400+ds.hour*3600+ds.min*60+ds.sec;
  utc=t-SetNum("time_zone",-300,-720,840)*60;
  utc+=t-NetTimeLocal(utc);
  if (utc<0 || utc>0xFFFFFFFF || (CapAlive && !CapMine))
    return FALSE;
  cap_begin=stamp;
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

U0 CapDNS(CNetPkt *p)
{//Show the fixed header only. TCP has a two-byte message length.
  CPktRd rd;
  I64 n,id,flags;
  if (p->src_port!=53 && p->dst_port!=53)
    return;
  " DNS";
  PktRdInit(&rd,p->data,p->data_len);
  if (p->ip_proto==NET_TCP) {
    n=PktU16(&rd);
    if (rd.bad || n<12 || n>PktLeft(&rd))
      return;
  }
  if (!PktHas(&rd,12))
    return;
  id=PktU16(&rd);
  flags=PktU16(&rd);
  if (!rd.bad) {
    if (flags&0x8000)
      " reply %04X rc=%d",id,flags&15;
    else
      " query %04X",id;
  }
}

U0 CapLine(CCapFrame *f)
{
  CNetPkt p;
  CPktRd rd;
  I64 src,dst,kind;
  U8 a[16],b[16],*dir="RX",*name="UDP";
  if (f->sent)
    dir="TX";
  "%d %d.%06d %s %d ",f->seq,f->usec/1000000,f->usec%1000000,dir,f->size;
  if (NetPktParse(&p,f->data,f->size)!=NETR_OK) {
    PktRdInit(&rd,f->data,f->size);
    dst=PktMAC(&rd);
    src=PktMAC(&rd);
    kind=PktU16(&rd);
    if (!rd.bad)
      "Eth %012X>%012X %04X ",src,dst,kind;
    "%s",NetReason(p.reason);
  } else if (p.eth_type==NET_TYPE_ARP) {
    if (p.arp_op==1)
      "ARP who has %s? tell %s",NetIPSt(a,p.arp_dst_ip),NetIPSt(b,p.arp_src_ip);
    else
      "ARP %s is %012X",NetIPSt(a,p.arp_src_ip),p.arp_src_mac;
  } else {
    NetIPSt(a,p.ip_src);
    NetIPSt(b,p.ip_dst);
    if (p.ip_proto==NET_ICMP)
      "IPv4 ICMP %s>%s type=%d code=%d",a,b,p.icmp_type,p.icmp_code;
    else {
      if (p.ip_proto==NET_TCP)
	name="TCP";
      "IPv4 %s %s:%d>%s:%d",name,a,p.src_port,b,p.dst_port;
      if (p.ip_proto==NET_TCP)
	" flags=%02X",p.tcp_flags;
      CapDNS(&p);
    }
  }
  "\n";
}

public U0 CapRep(I64 last=CAP_COUNT)
{
  I64 i,n=CapLast;
  CCapFrame f;
  if (n<0) {
    "No capture in this task.\n";
    return;
  }
  if (last<1 || last>CAP_COUNT)
    last=CAP_COUNT;
  if (cap_on)
    "Live";
  else
    "Stopped";
  "  %d matched",n;
  if (n>CAP_COUNT)
    "  %d overwritten",n-CAP_COUNT;
  "\n";
  for (i=n-last+1;i<=n;i++)
    if (i>0) {
      if (CapRead(i,&f))
	CapLine(&f);
      else
	"%d overwritten\n",i;
    }
}

public Bool PcapSave(U8 *filename)
{//Classic little-endian microsecond PCAP, LINKTYPE_ETHERNET. Finish the
//snapshot before FileWrite can yield. Pad the allocation for block writes.
  U8 *buf,*w;
  CCapFrame *f;
  I64 i,n,len,c=0;
  if (!CapMine || !filename || !*filename)
    return FALSE;
  buf=CAlloc(24+CAP_COUNT*(16+NET_BUF)+BLK_SIZE);
  if (!buf)
    return FALSE;
  buf(U32 *)[0]=0xA1B2C3D4;
  buf(U16 *)[2]=2;
  buf(U16 *)[3]=4;
  buf(U32 *)[4]=NET_BUF;
  buf(U32 *)[5]=1;
  w=buf+24;
  n=cap_seq;
  i=1;
  if (n>CAP_COUNT)
    i=n-CAP_COUNT+1;
  for (;i<=n;i++) {
    f=&cap_ring[(i-1)%CAP_COUNT];
    w(U32 *)[0]=f->usec/1000000;
    w(U32 *)[1]=f->usec%1000000;
    w(U32 *)[2]=f->size;
    w(U32 *)[3]=f->size;
    MemCpy(w+16,f->data,f->size);
    w+=16+f->size;
  }
  len=w-buf;
  try {
    c=FileWrite(filename,buf,len);
  } catch {
    Fs->catch_except=TRUE;
  }
  Free(buf);
  return c>0;
}

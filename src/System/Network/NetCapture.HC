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

I64 CapKind(U8 *proto)
{//A protocol name to the number CapMatch() takes. 53 stands for DNS. -1: unknown.
  if (!StrICmp(proto,"ARP")) return NET_TYPE_ARP;
  if (!StrICmp(proto,"IP")) return NET_TYPE_IP;
  if (!StrICmp(proto,"ICMP")) return NET_ICMP;
  if (!StrICmp(proto,"TCP")) return NET_TCP;
  if (!StrICmp(proto,"UDP")) return NET_UDP;
  if (!StrICmp(proto,"DNS")) return 53;
  return -1;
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
    kind=CapKind(proto);
    if (kind<0)
      return FALSE;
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

Bool CapMatch(CNetPkt *p,I64 kind,I64 host,I64 port)
{//Does a parsed frame pass a filter? 0 means "any". The packet viewer uses this for its
//own filter too. A refused frame has no fields, so it only passes an empty filter.
  if (p->reason)
    return !kind && !host && !port;
  if (kind==53) {
    if (p->src_port!=53 && p->dst_port!=53)
      return FALSE;
  } else if (kind && kind!=p->eth_type && kind!=p->ip_proto)
    return FALSE;
  if (host && host!=p->ip_src && host!=p->ip_dst &&
      host!=p->arp_src_ip && host!=p->arp_dst_ip)
    return FALSE;
  return !port || port==p->src_port || port==p->dst_port;
}

U0 CapRecord(CNetPkt *p,U8 *buf,I64 size,Bool sent)
{
  CCapFrame *f;
  if (!CapAlive) {
    CapClear;
    return;
  }
  if (size<=0 || size>NET_BUF || !CapMatch(p,cap_proto,cap_host,cap_port))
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

U0 CapDNS(CNetPkt *p,U8 *dst)
{//Describe the fixed header only, into dst (32 bytes). TCP has a two-byte message length.
  CPktRd rd;
  I64 n,id,flags;
  *dst=0;
  if (p->src_port!=53 && p->dst_port!=53)
    return;
  StrCpy(dst," DNS");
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
      CatPrint(dst," reply %04X rc=%d",id,flags&15);
    else
      CatPrint(dst," query %04X",id);
  }
}

U0 CapLine(CCapFrame *f)
{
  CNetPkt p;
  CPktRd rd;
  I64 src,dst,kind;
  U8 a[16],b[16],dns[32],*dir="RX",*name="UDP";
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
      CapDNS(&p,dns);
      "%s",dns;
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

//---- PCAP files (classic format). The packet viewer saves and opens them with these too.
#define PCAP_HDR	24
#define PCAP_REC	16
#define PCAP_MAX_FILE	0x1000000	//16 MB: PcapLoad reads the whole file into memory

public class CPcapInfo
{
  I64 count,	//Frames stored
    cut,	//Frames longer than NET_BUF, of which only the start was kept
    more;	//TRUE: the file holds more frames than there was room for
  U8 msg[80];	//Why loading failed, or what is wrong with the file. "" if nothing.
};

Bool PcapWrite(U8 *filename,CCapFrame *ring,I64 slots,I64 first,I64 n)
{//Write n frames of a ring of "slots" frames, starting at slot "first": little-endian,
//microseconds, LINKTYPE_ETHERNET. The snapshot is finished before FileWrite can yield,
//so the ring may change meanwhile. Pad the allocation for block writes.
  U8 *buf,*w;
  CCapFrame *f;
  I64 i,len=PCAP_HDR,c=0;
  if (!filename || !*filename || !ring || n<0 || n>slots)
    return FALSE;
  for (i=0;i<n;i++)
    len+=PCAP_REC+ring[(first+i)%slots].size;
  buf=CAlloc(len+BLK_SIZE);
  buf(U32 *)[0]=0xA1B2C3D4;
  buf(U16 *)[2]=2;
  buf(U16 *)[3]=4;
  buf(U32 *)[4]=NET_BUF;
  buf(U32 *)[5]=1;
  w=buf+PCAP_HDR;
  for (i=0;i<n;i++) {
    f=&ring[(first+i)%slots];
    w(U32 *)[0]=f->usec/1000000;
    w(U32 *)[1]=f->usec%1000000;
    w(U32 *)[2]=f->size;
    w(U32 *)[3]=f->size;
    MemCpy(w+PCAP_REC,f->data,f->size);
    w+=PCAP_REC+f->size;
  }
  try {
    c=FileWrite(filename,buf,len);
  } catch {
    Fs->catch_except=TRUE;
  }
  Free(buf);
  return c!=0;
}

public Bool PcapSave(U8 *filename)
{//The capture ring to a file. Only for the task that owns the capture.
  I64 n=cap_seq,first=0;
  if (!CapMine)
    return FALSE;
  if (n>CAP_COUNT) {
    first=n%CAP_COUNT;	//Slot of the oldest frame still there
    n=CAP_COUNT;
  }
  return PcapWrite(filename,cap_ring,CAP_COUNT,first,n);
}

I64 PcapU32(U8 *p,Bool swap)
{//A 32-bit number in the file's byte order
  if (swap)
    return p[0]<<24+p[1]<<16+p[2]<<8+p[3];
  return p[3]<<24+p[2]<<16+p[1]<<8+p[0];
}

Bool PcapFind(U8 *filename,CDirEntry *de)
{//FileFind() for a name somebody typed: a drive that isn't there must not throw.
  Bool res=FALSE;
  try {
    res=FileFind(filename,de);
  } catch {
    Fs->catch_except=TRUE;
  }
  if (res)
    Free(de->full_name);	//Only the numbers are wanted
  return res;
}

public Bool PcapLoad(U8 *filename,CCapFrame *dst,I64 max,CPcapInfo *info)
{//Read up to max frames of an Ethernet PCAP file into dst[0..]. The file is untrusted:
//every length is checked against what is really there before it is used.
//FALSE: not loaded, see info->msg. TRUE with a msg: damaged, the frames before the
//damage were kept.
  CDirEntry de;
  U8 *buf=NULL,*p,*end;
  I64 size=0,magic,frac,keep,len,div=1;
  Bool swap=FALSE,res=FALSE;
  CCapFrame *f;
  MemSet(info,0,sizeof(CPcapInfo));
  if (!filename || !*filename || !PcapFind(filename,&de)) {
    StrCpy(info->msg,"No such file.");
    return FALSE;
  }
  if (de.attr&RS_ATTR_DIR) {
    StrCpy(info->msg,"That is a folder.");
    return FALSE;
  }
  if (de.size>PCAP_MAX_FILE) {
    StrCpy(info->msg,"The file is larger than 16 MB.");
    return FALSE;
  }
  try {
    buf=FileRead(filename,&size);
  } catch {
    Fs->catch_except=TRUE;
    buf=NULL;
  }
  if (!buf) {
    StrCpy(info->msg,"The file can't be read.");
    return FALSE;
  }
  if (size<PCAP_HDR) {
    StrCpy(info->msg,"Not a PCAP file: too short.");
  } else {
    magic=PcapU32(buf,FALSE);
    if (magic==0xD4C3B2A1 || magic==0x4D3CB2A1)
      swap=TRUE;
    magic=PcapU32(buf,swap);
    if (magic==0xA1B23C4D)		//Nanoseconds
      div=1000;
    if (magic!=0xA1B2C3D4 && magic!=0xA1B23C4D)
      StrCpy(info->msg,"Not a PCAP file (pcapng is not supported).");
    else if ((PcapU32(buf+20,swap)&0xFFFF)!=1)
      StrCpy(info->msg,"Not an Ethernet capture.");
    else
      res=TRUE;
  }
  if (res) {
    p=buf+PCAP_HDR;
    end=buf+size;
    while (p<end) {
      if (info->count>=max) {
	info->more=TRUE;
	break;
      }
      len=0;
      frac=0;
      if (end-p>=PCAP_REC) {
	len=PcapU32(p+8,swap);
	frac=PcapU32(p+4,swap)/div;
      }
      if (len<=0 || len>end-p-PCAP_REC || frac>=1000000) {
	StrPrint(info->msg,"Damaged file: bad record after frame %d.",info->count);
	break;
      }
      keep=len;
      if (keep>NET_BUF) {
	keep=NET_BUF;
	info->cut++;
      }
      f=&dst[info->count];
      f->seq=++info->count;
      f->usec=PcapU32(p,swap)*1000000+frac;
      f->sent=FALSE;
      f->size=keep;
      MemCpy(f->data,p+PCAP_REC,keep);
      p+=PCAP_REC+len;
    }
  }
  Free(buf);
  return res;
}

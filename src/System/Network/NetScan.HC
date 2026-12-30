#help_index "Network/Diagnostics"
//Passive snapshot. A zero port denotes a cache entry.
public class CNetScanRow
{
  I64 ip,mac,port,state;
  Bool closed;
};

public class CNetScanResult
{
  I64 count;
  CNetScanRow rows[NET_ARP_NUM+TCP_NUM];
};

U8 *NetScanService(I64 port)
{
  switch (port) {
    case 22: return "ssh";
    case 25: return "smtp";
    case 53: return "dns";
    case 80: return "http";
    case 443: return "https";
    case 8080: return "http-alt";
  }
  return "-";
}

I64 NetScanNumber(U8 *s)
{
  I64 n=0;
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

public Bool NetScanRead(CNetScanResult *out,U8 *host=NULL,U8 *ports=NULL)
{//Filter the local tables on CPU 0 without yielding.
  I64 i,n,ip,base=net.ip,mask=net.mask,lo=1,hi=65535;
  U8 buf[16],*sep;
  CTCP *c;
  CNetScanRow *r;
  out->count=0;
  if (Gs->num || !net.up || !base || !mask)
    return FALSE;
  if (host) {
    if (StrLen(host)>18)
      return FALSE;
    sep=StrFirstOcc(host,"/");
    n=StrLen(host);
    mask=0xFFFFFFFF;
    if (sep) {
      n=sep-host;
      i=NetScanNumber(sep+1);
      if (i<24 || i>32)
        return FALSE;
      mask=(mask<<(32-i))&0xFFFFFFFF;
    }
    if (n>15 || mask<net.mask)
      return FALSE;
    MemCpy(buf,host,n);
    buf[n]=0;
    base=NetIPParse(buf);
    if (!base || (base&mask)!=base || (base&net.mask)!=(net.ip&net.mask))
      return FALSE;
  }
  if (ports) {
    if (StrLen(ports)>11)
      return FALSE;
    sep=StrFirstOcc(ports,"-");
    if (sep) {
      n=sep-ports;
      MemCpy(buf,ports,n);
      buf[n]=0;
      lo=NetScanNumber(buf);
      hi=NetScanNumber(sep+1);
    } else
      lo=hi=NetScanNumber(ports);
    if (lo<1 || hi<lo)
      return FALSE;
  } else {
    for (i=0;i<NET_ARP_NUM;i++) {
      ip=net.arp[i].ip;
      if (net.arp[i].mac && (ip&mask)==(base&mask)) {
        r=&out->rows[out->count++];
        MemSet(r,0,sizeof(CNetScanRow));
        r->ip=ip;
        r->mac=net.arp[i].mac;
      }
    }
  }
  for (i=0;i<TCP_NUM;i++) {
    c=&tcp_conns[i];
    if (c->state!=TCPS_FREE && (c->ip&mask)==(base&mask) &&
        lo<=c->port<=hi) {
      r=&out->rows[out->count++];
      r->ip=c->ip;
      r->mac=0;
      r->port=c->port;
      r->state=c->state;
      r->closed=c->closed;
    }
  }
  return TRUE;
}

public U0 NetScan(U8 *host=NULL,U8 *ports=NULL)
{
  CNetScanResult report;
  CNetScanRow *r;
  I64 i;
  U8 st[16],*state;
  if (!NetScanRead(&report,host,ports)) {
    "Check NetUp, CPU 0, local IPv4 prefix and port filter. See NetScan help.\n";
    return;
  }
  "Local observations (%d). No probes sent.\n",report.count;
  for (i=0;i<report.count;i++) {
    r=&report.rows[i];
    "%-15ts ",NetIPSt(st,r->ip);
    if (!r->port)
      "ARP cache %012X\n",r->mac;
    else {
      switch (r->state) {
        case TCPS_CALLING: state="calling"; break;
        case TCPS_HEARD: state="incoming"; break;
        case TCPS_OPEN: state="open"; if (r->closed) state="closing"; break;
        case TCPS_WAIT: state="finished"; break;
        default: state="broken";
      }
      "TCP peer %5d %-8ts %s\n",r->port,NetScanService(r->port),state;
    }
  }
}

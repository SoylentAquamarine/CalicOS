//NetLib.HC - the network, for programs in ring 3. The source needs a line at its top, such as
//	#needs network "to fetch the forecast"
//and the person is asked the first time. The names are the system's own.
I64 R3NetDo(I64 what,U8 *buf=NULL,I64 size=0,I64 num=0,I64 port=0,I64 ms=0)
{
  CR3Net io;
  io.buf=buf;
  io.size=size;
  io.ms=ms;
  io.num=num;
  io.port=port;
  return R3Sys(R3S_NET,what,&io);
}
Bool NetAllowed()
{//Ask now, before it is needed. FALSE: the person said no, or the source doesn't say it needs it
  return !R3NetDo(R3N_ASK);
}
I64 NetLookup(U8 *name,I64 *_reason=NULL)
{//A name's address, or 0
  I64 res=R3NetDo(R3N_LOOKUP,name);
  if (_reason) *_reason=0;
  if (res<0) return 0;
  return res;
}
I64 DnsLookup(U8 *name)
{
  return NetLookup(name);
}
I64 TCPConnect(U8 *name,I64 port,I64 ms=20000)
{//A number for the other functions, or below 0
  return R3NetDo(R3N_CONNECT,name,0,0,port,ms);
}
I64 TCPSend(I64 h,U8 *data,I64 len,I64 ms=30000)
{//How many bytes were taken. Less than len means trouble
  I64 n,k,done=0;
  while (done<len) {
    k=MinI64(len-done,0x8000);
    n=R3NetDo(R3N_SEND,data+done,k,h,0,ms);
    if (n>0) done+=n;
    if (n<k) break;
  }
  return done;
}
I64 TCPRecv(I64 h,U8 *dst,I64 max,I64 ms=30000)
{//Up to max bytes, 0 when the other side has finished, -1 for trouble or nothing in ms.
//Its picture goes on meanwhile
  I64 n,t=0;
  while (TRUE) {
    n=R3NetDo(R3N_RECV,dst,MinI64(max,0x10000),h,0,30);
    if (n>=0) return n;
    t+=30;
    if (n!=R3N_NONE || t>=ms) return -1;
    if (Fs->draw_it) Refresh;
  }
}
U8 r3_net_err[128];
U8 *TCPError(I64 h=-1)
{//Why it went wrong, in words
  I64 n=R3NetDo(R3N_ERROR,r3_net_err,128,h);
  if (n==R3_EACCES) return "This program isn't allowed to use the network.";
  if (n<0) *r3_net_err=0;
  return r3_net_err;
}
U0 TCPClose(I64 h)
{
  R3NetDo(R3N_CLOSE,NULL,0,h);
}
;

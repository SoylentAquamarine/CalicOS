//Asks for the network, talks to the test's server, and writes down what came back
#needs network "to talk to $$the$$ test, $$MA,\"x\"$$"
U0 Keep(U8 *name,I64 n)
{
  U8 *st=MStrPrint("%d",n);
  FileWrite(name,st,StrLen(st));
}
U0 Talk()
{
  U8 buf[64],*out;
  I64 h=TCPConnect("10.0.2.2",PORT),n;
  Keep("connect.TXT",h);
  if (h<0) {
    FileWrite("why.TXT",TCPError,StrLen(TCPError));
    return;
  }
  TCPSend(h,"hello\n",6);
  if ((n=TCPRecv(h,buf,63))>0) FileWrite("reply.TXT",buf,n);
  Keep("after.TXT",TCPRecv(h,buf,63));	//The other side has finished
  Keep("other.TXT",TCPRecv(h+1,buf,63));	//Not its own
  TCPClose(h);
  out=0x100000;
  Keep("kernel.TXT",R3NetDo(R3N_LOOKUP,out));
}
Talk;
;

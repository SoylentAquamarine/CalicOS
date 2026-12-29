//Build helper, loaded into Adam by tools/build-image.sh: Mk(k) writes "M<k>." to COM1,
//which VirtualBox saves to a file on the build machine. tools/tstype.sh waits for it, so a
//typed step takes as long as it really does, not a fixed worst-case time.
U0 Mk(I64 k)
{
  U8 b[32],*s=b;
  StrPrint(b,"M%d.\n",k);
  while (*s) {
    while (!(InU8(0x3FD)&0x20))
      Yield;
    OutU8(0x3F8,*s++);
  }
}

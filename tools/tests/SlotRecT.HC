//Runs the cases of slot_rec_vectors.py: put it, SlotRec.HC and SlotRec.DAT in C:/Temp, then #include it.
#include "C:/Temp/SlotRec.HC"

U0 SlotRecT()
{
  I64 size,n,i,j,bad=0,made=0;
  U8 *d=FileRead("C:/Temp/SlotRec.DAT",&size),*p,*build,*out=MAlloc(512);
  U32i *w,*a;
  n=size/2048;
  for (i=0;i<n;i++) {
    p=d+i*2048;
    w=p+1024;
    a=p+1056;
    build=NULL;
    if (w[3]) build=p+1040;
    j=0;
    if (SlotChoose(p,p+512,w[0])!=a[0]) j|=1;
    if (SlotOverwrite(p,p+512,w[0])!=a[1]) j|=2;
    if (SlotBoot(p,p+512,w[0])!=a[2]) j|=4;
    if (SlotNext(p,p+512,w[0],w[1],w[2],build,out)!=a[3]) j|=8;
    else if (a[3]) {
      made++;
      if (MemCmp(out,p+1536,512)) j|=16;
    }
    if (j) {
      if (bad<10) "case %d: wrong %X\n",i,j;
      bad++;
    }
  }
  "%d cases, %d records made, %d wrong\n",n,made,bad;
  Free(out);
  Free(d);
}
SlotRecT;

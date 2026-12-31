//Recorded-like finger and mouse movements into the kernel's code. What the pointer does is written down.
U8 *po=CAlloc(16384);
U0 (*tp)(U8 *d,U8 *r,I64 n)=HashFind("TpRep",Fs->hash_table,HTT_EXPORT_SYS_SYM)(CHashExport *)->val;
U8 *pd=CAlloc(4096);
U8 *pr=CAlloc(256);
F64 fx,fy;
U0 Pause8() {I64 t=cnts.jiffies+8;while (cnts.jiffies<t) Yield;}
U0 Rep(I64 nf,I64 b=0) {pr[15]=b;(pr+32)(I16 *)[0]=fx;(pr+34)(I16 *)[0]=fy;(pr+46)(I16 *)[0]=nf*500;(*tp)(pd,pr,58);Pause8;}
U0 Lift() {pr[15]=0;(pr+46)(I16 *)[0]=0;(*tp)(pd,pr,58);Pause8;}
U0 Go(U8 *name,F64 mms,F64 mm,F64 shake=0)
{//A finger going right: mm millimeters at mms a second
  I64 i,n=mm/mms*125,x0,y0,x,last,big=0,back=0;
  MsSet(200,300);Sleep(60);
  fx=-3000;fy=2000;
  Lift;Rep(1);Rep(1);
  x0=last=ms_hard.pos.x+ms.offset.x;y0=ms_hard.pos.y+ms.offset.y;
  for (i=0;i<n;i++) {
    fx+=mms*91/125+shake*(1-2*(i&1));
    fy+=shake*(1-2*(i>>1&1));
    Rep(1);
    x=ms_hard.pos.x+ms.offset.x;
    if (x-last>big) big=x-last;
    if (x<last) back++;
    last=x;
  }
  Lift;
  CatPrint(po,"%s: %5.1f mm at %5.1f mm/s: %d pixels, %5.1f a mm, largest step %d, steps back %d, sideways %d\n",name,mm,mms,last-x0,(last-x0)/mm,big,back,ms_hard.pos.y+ms.offset.y-y0);
}
U0 Mouse(U8 *name,I64 step,I64 n,I64 speed)
{
  I64 i,x,x0,last,seen=0,big=0;
  ms_hard.scale.x=ms_hard.scale.y=speed/10.0;
  MsSet(100,300);Sleep(150);
  x0=last=ms_hard.pos.x+ms.offset.x;
  for (i=0;i<n;i++) {
    FifoU8Ins(ms_hard.fifo2,8);FifoU8Ins(ms_hard.fifo2,step);FifoU8Ins(ms_hard.fifo2,0);
    if (ms_hard.pkt_size==4) FifoU8Ins(ms_hard.fifo2,0);
    Pause8;Pause8;
    x=ms_hard.pos.x+ms.offset.x;
    if (x!=last) seen++;
    if (x-last>big) big=x-last;
    last=x;
  }
  Sleep(60);
  CatPrint(po,"%s: %d reports of %d, speed %d: %d pixels, moved %d times, largest step %d\n",name,n,step,speed,ms_hard.pos.x+ms.offset.x-x0,seen,big);
}
U0 Ptr(I64)
{
  while (!desktop_drawn) Sleep(200);
  Sleep(2500);
  Go("slow",5,5);Go("aiming",15,10);Go("normal",80,40);Go("swipe",400,60);
  Go("trembling",2,3,6);Go("resting",0.01,0.02,8);
  Mouse("mouse slow",1,60,10);Mouse("mouse slow",1,60,25);Mouse("mouse fast",40,8,10);
  ms_hard.scale.x=ms_hard.scale.y=1;
  FileWrite("::/Home/Out.TXT",po,StrLen(po));
}
Spawn(&Ptr,NULL,"Ptr");

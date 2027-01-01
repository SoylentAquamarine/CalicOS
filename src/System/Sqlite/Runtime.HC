//Runtime.HC - made by tools/sqlite-translate from SQLite 3.55.0
//(source id 2026-12-07 14:18:39 c63252be05c68d554991a6c822b67595ea358916c16f2c27d1c611000e56a985).
//Don't edit: change the converter or its overrides/ and run it again.
//
//The author disclaims copyright to this source code.  In place of
//a legal notice, here is a blessing:
//
//    May you do good and not evil.
//    May you find forgiveness for yourself and forgive others.
//    May you share freely, never taking more than you give.
//This file is a copy of tools/sqlite-translate/runtime/Runtime.HC, which is
//written by hand: change it there.

//Runtime.HC - what the translated SQLite needs and Calico C doesn't have as C has it.
//Written by hand. Included before everything else of the translation.
//
//The converter keeps one rule: the 64 bits of every value equal the value C gives it. These
//functions do that where an operator can't. A parameter of a small type isn't enough, as a
//register keeps all 64 bits.

I64 SqI32(I64 x)
{//The low 32 bits as a signed number.
  return x<<32>>32;
}

I64 SqI16(I64 x)
{
  return x<<48>>48;
}

I64 SqI8(I64 x)
{
  return x<<56>>56;
}

U64 SqU64(I64 x)
{//The same bits, seen as unsigned: for / % >> and comparisons.
  return x;
}

I64 SqI64(U64 x)
{//The same bits, seen as signed.
  return x;
}

U8 *SqPtr(I64 x)
{//A number used as an address.
  return x;
}

I64 SqPtrInt(U8 *p)
{//An address used as a number: + would otherwise count in elements.
  return p;
}

F64 SqF(I64 bits)
{//The F64 with these bits. Calico C reads many fraction constants wrongly.
  F64 *p=&bits;
  return *p;
}

F64 SqU64ToF64(U64 u)
{//Calico C converts U64 as signed.
  F64 f;
  I64 i;
  if (u<0x8000000000000000) {
    i=u;
    f=i;
  } else {
    i=u>>1|u&1;
    f=i;
    f*=2;
  }
  return f;
}

U64 SqF64ToU64(F64 f)
{
  F64 two63=SqF(0x43E0000000000000);
  I64 i;
  if (f<two63) {
    i=f;
    return i;
  }
  f-=two63;
  i=f;
  return i+0x8000000000000000;
}

//---- the x87 control word
//SQLite expects F64 results rounded to 53 bits, as on the machines it usually runs on.
//CalicOS starts every task with 64 bits, which differs in the last bit now and then (probe P11,
//and test basics.py). The kernel keeps the word per task (FXSAVE, Sched.HC), so changing it
//does not reach other tasks. Every entry into SQLite that may calculate must do
//
//    U16 cw=SqFpuEnter; ... SqFpuLeave(cw);
//
//and restore it on a throw as well. What can go wrong: a callback into the caller's own code
//runs at 53 bits, and a missing SqFpuLeave() leaves the task there.

U16 SqFpuEnter()
{//Round to 53 bits (precision field, bits 8 and 9, = 2). Returns the word to put back.
  U16 old=Fstcw;
  Fldcw(old&0xFCFF|0x200);
  return old;
}

U0 SqFpuLeave(U16 old)
{
  Fldcw(old);
}

//---- comparing F64 as C does: Calico C finds nan==nan, nan<1, nan>1 and (against a constant) -0.0<0.0 true

I64 SqFNaN(F64 a)
{
  I64 *p=&a;
  return *p&0x7FFFFFFFFFFFFFFF>0x7FF0000000000000;
}

I64 SqFZeros(F64 a,F64 b)
{//Both zero, of either sign?
  I64 *p=&a,*q=&b;
  return (*p|*q)&0x7FFFFFFFFFFFFFFF==0;
}

I64 SqFEq(F64 a,F64 b)
{
  if (SqFNaN(a) || SqFNaN(b))
    return FALSE;
  if (SqFZeros(a,b))
    return TRUE;
  return a==b;
}

I64 SqFNe(F64 a,F64 b)
{
  return !SqFEq(a,b);
}

I64 SqFLt(F64 a,F64 b)
{
  if (SqFNaN(a) || SqFNaN(b) || SqFZeros(a,b))
    return FALSE;
  return a<b;
}

I64 SqFLe(F64 a,F64 b)
{
  if (SqFNaN(a) || SqFNaN(b))
    return FALSE;
  if (SqFZeros(a,b))
    return TRUE;
  return a<=b;
}

//---- memory (mem1.c calls these where C calls malloc, free and realloc)

U8 *SqMalloc(I64 n)
{//NULL when memory runs out, as C's malloc: MAlloc throws 'OutMem' instead.
  U8 *p=NULL;
  try {
    p=MAlloc(n);
  } catch {
    if (Fs->except_ch=='OutMem')
      Fs->catch_except=TRUE;
  }
  return p;
}

U0 SqFree(U8 *p)
{
  Free(p);
}

U8 *SqRealloc(U8 *p,I64 n)
{//On failure the old block stays, as with C's realloc.
  I64 old;
  U8 *q=SqMalloc(n);
  if (q && p) {
    old=MSize(p);
    if (old>n)
      old=n;
    MemCpy(q,p,old);
    Free(p);
  }
  return q;
}

//---- the sign bit of an F64 (fabs and signbit)

F64 SqFAbs(F64 a)
{
  I64 *p=&a;
  *p&=0x7FFFFFFFFFFFFFFF;
  return a;
}

I64 SqSignBit(F64 a)
{
  U64 *p=&a;
  return *p>>63;
}

//---- the C library's functions, with C's results

U8 *SqMemCpy(U8 *d,U8 *s,I64 n)
{
  MemCpy(d,s,n);
  return d;
}

U8 *SqMemSet(U8 *d,I64 v,I64 n)
{
  MemSet(d,v,n);
  return d;
}

U8 *SqMemMove(U8 *d,U8 *s,I64 n)
{//MemCpy copies upwards, which spoils a move to a higher place that overlaps: that one goes from
 //the end, 8 bytes at a time. What a piece overwrites has been read before.
  if (d<=s || d>=s+n)
    MemCpy(d,s,n);
  else {
    while (n>=8) {
      n-=8;
      *(d+n)(I64 *)=*(s+n)(I64 *);
    }
    while (n>0) {
      n--;
      d[n]=s[n];
    }
  }
  return d;
}

I64 SqMemCmp(U8 *a,U8 *b,I64 n)
{//8 bytes at a time while they are equal.
  while (n>=8 && *a(I64 *)==*b(I64 *)) {
    a+=8;
    b+=8;
    n-=8;
  }
  while (n>0) {
    if (*a!=*b)
      return *a-*b;
    a++;
    b++;
    n--;
  }
  return 0;
}

I64 SqStrLen(U8 *s)
{
  U8 *p=s;
  while (*p)
    p++;
  return p-s;
}

I64 SqStrNCmp(U8 *a,U8 *b,I64 n)
{
  I64 i;
  for (i=0;i<n;i++) {
    if (a[i]!=b[i])
      return a[i]-b[i];
    if (!a[i])
      return 0;
  }
  return 0;
}

I64 SqStrCmp(U8 *a,U8 *b)
{
  while (*a && *a==*b) {
    a++;
    b++;
  }
  return *a-*b;
}

U8 *SqStrChr(U8 *s,I64 c)
{
  c&=255;
  while (TRUE) {
    if (*s==c)
      return s;
    if (!*s)
      return NULL;
    s++;
  }
}

U8 *SqStrRChr(U8 *s,I64 c)
{
  U8 *found=NULL;
  c&=255;
  while (TRUE) {
    if (*s==c)
      found=s;
    if (!*s)
      return found;
    s++;
  }
}

I64 SqStrSpn(U8 *s,U8 *set)
{
  I64 n=0;
  while (s[n] && SqStrChr(set,s[n]))
    n++;
  return n;
}

I64 SqStrCSpn(U8 *s,U8 *set)
{
  I64 n=0;
  while (s[n] && !SqStrChr(set,s[n]))
    n++;
  return n;
}

U0 SqPrintf(U8 *fmt,...)
{//The C library's printf, used only by the original's debugging output.
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  "%s",s;
  Free(s);
}

U0 SqFPrintf(U8 *file,U8 *fmt,...)
{//fprintf of the original's debugging output: everything goes to the terminal.
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  no_warn file;
  "%s",s;
  Free(s);
}

U0 SqFFlush(U8 *file)
{//Nothing is held back.
  no_warn file;
}

U0 SqAbort()
{//The original calls abort() only in its debugging helpers.
  "SqAbort\n";
  throw('SqAbort');
}

U0 SqAssert(I64 ok,U8 *text)
{//A live assert of the original: only in a translation made with --asserts.
  if (!ok) {
    "SqAssert failed: %s\n",text;
    throw('SqAssert');
  }
}

U0 SqStub(U8 *name)
{//A function of the original that isn't translated yet.
  "Not translated: %s\n",name;
  throw('SqStub');
}

//---- a long statement lets the other tasks run
//CalicOS tasks give the processor away themselves. The converter turns the original's every
//look at the interrupt flag into SqInterrupted(): the engine looks once a loop, the parser, the
//planner and integrity_check now and then. Loops that never look have SqBreathe() put in
//(cfront.py, BREATHE). At most once in SQ_BREATHE_MS the task yields there.
//
//This happens inside the lock of Api.HC, so no other task gets into a locked part of SQLite
//meanwhile: it only gets the processor. sqlite3_progress_handler stays left out.
//
//Ctrl-Alt-C: Api.HC holds it back (BreakLock) while a call is under way. SqInterrupted() sees
//it waiting and interrupts the statement, as sqlite3_interrupt() would; it is thrown when the
//call returns. The kernel drops the lock at the first press, so it is taken again here, or a
//FAT call inside SQLite would throw it half way. A second press with nothing yielding in
//between breaks through, which is the way out of a callback that never ends.

#define SQ_BREATHE_MS	10

I64 sq_breathe_at=0;
I64 sq_api_depth=0;		//calls under way (Api.HC)

U0 SqBreakHold()
{//A Ctrl-Alt-C is waiting: keep it waiting.
  if (sq_api_depth && Bt(&Fs->task_flags,TASKf_PENDING_BREAK))
    BreakLock;
}

U0 SqBreathe()
{
  if (cnts.jiffies>=sq_breathe_at) {
    Yield;
    sq_breathe_at=cnts.jiffies+SQ_BREATHE_MS*JIFFY_FREQ/1000;
    SqBreakHold;
  }
}

I32 SqInterrupted(I32 *flag)
{//Where the original reads db->u1.isInterrupted.
  SqBreathe;
  if (Bt(&Fs->task_flags,TASKf_PENDING_BREAK)) {
    SqBreakHold;
    *flag=1;
  }
  return *flag;
}

//---- the stack

//A task's stack is 256 KB and nothing guards its end: what goes past it damages the heap. The
//code generator calls itself for each term of a compound SELECT (1.3 KB each) and for each
//trigger that fires another (2.1 KB), and the original allows 500 and 1,000 of them. So the
//two functions on those paths ask first (the converter puts the question in: decls.py,
//GUARDS). SELECTs nested in FROM clauses are held by the limit on expression depth (100).
#define SQ_STACK_MARGIN	0xC000		//one more level and everything below it
#define SQ_TOO_DEEP	"statement is nested too deeply"

I64 SqStackLow()
{
  CTaskStk *stk=Fs->stk;
  U8 *base=&stk->stk_base,*sp=GetRSP;
  return base<=sp && sp<base+stk->stk_size && sp-base<SQ_STACK_MARGIN;
}
;;

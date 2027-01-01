//Basics.HC - the in-system half of basics.py (step 9, milestone C): number text, printf,
//malloc and mem1, a few util functions and the x87 control word, on the whole translation
//compiled in memory with live asserts. It runs the cases of C:/Temp/Cases.TXT and writes one
//line for each to C:/Temp/Test.TXT; the host does the same with the original and compares.
//
//There is no sqlite3_initialize() here: the OS layer is still a stub. The options have
//SQLITE_OMIT_AUTOINIT, so printf and malloc only need the allocator, which this sets up with
//sqlite3_config(SQLITE_CONFIG_MEMSTATUS,1) and sqlite3MallocInit(), as the host side does.
//
//A case: a letter, then arguments separated by one blank. Numbers are in hex; strings are hex
//bytes, "-" for the empty one and "~" for NULL.
//
//Everything but the memory cases runs twice: with the task's own x87 word, and with 53 bits
//while a second task calculates with the default word. Both outputs must be the same bytes.
//The stack is painted before the cases and searched after them.

#include "C:/Temp/Sq/Files"

#define CB_CAP		0x10000		//one snprintf buffer
#define CB_STR		0x4000		//one string argument

U8 *cb_in,*cb_out,*cb_buf,*cb_fmt,*cb_tmp,*cb_s[8],*cb_slot[16];
I64 cb_size[16];
U8 *cb_digits="0123456789ABCDEF";
I64 cb_fpu;				//2nd pass: 53 bits
I64 cb_run,cb_stop,cb_other_rounds,cb_other_bad,cb_word_bad;

I64 CbDigit(I64 c)
{
  if (c>='a')
    return c-'a'+10;
  if (c>='A')
    return c-'A'+10;
  return c-'0';
}

I64 CbEnd(I64 c)
{
  return !c || c==' ' || c=='\n' || c=='\r';
}

I64 CbNum()
{//The next hex number.
  I64 n=0;
  while (*cb_in==' ')
    cb_in++;
  while (!CbEnd(*cb_in))
    n=n<<4+CbDigit(*cb_in++);
  return n;
}

U8 *CbStr(U8 *buf)
{//The next string into buf, with a zero after it. NULL for "~".
  I64 n=0;
  while (*cb_in==' ')
    cb_in++;
  if (*cb_in=='~') {
    cb_in++;
    return NULL;
  }
  if (*cb_in=='-')
    cb_in++;
  else
    while (!CbEnd(*cb_in)) {
      buf[n++]=CbDigit(cb_in[0])<<4+CbDigit(cb_in[1]);
      cb_in+=2;
    }
  buf[n]=0;
  return buf;
}

U0 CbOut(U8 *fmt,...)
{
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n=StrLen(s);
  MemCpy(cb_out,s,n+1);
  cb_out+=n;
  Free(s);
}

U0 CbHexN(U8 *p,I64 n)
{
  I64 i,c;
  for (i=0;i<n;i++) {
    c=p[i]>>4;
    *cb_out++=cb_digits[c];
    c=p[i]&15;
    *cb_out++=cb_digits[c];
  }
  *cb_out=0;
}

U0 CbText(U8 *s)
{//A string that may be NULL, as hex.
  if (!s)
    CbOut("~");
  else if (!*s)
    CbOut("-");
  else
    CbHexN(s,StrLen(s));
}

//---- the va_list route

U8 *CbVS(I64 n,U8 *buf,U8 *fmt,...)
{
  no_warn argc;
  return sqlite3_vsnprintf(n,buf,fmt,argv);
}

U8 *CbVM(U8 *fmt,...)
{
  no_warn argc;
  return sqlite3_vmprintf(fmt,argv);
}

U0 CbVA(Csqlite3_str *s,U8 *fmt,...)
{
  no_warn argc;
  sqlite3_str_vappendf(s,fmt,argv);
}

//---- printf

U0 CbPrintf()
{
  I64 route,size,n,i,t,last,a[8];
  I32 counts[8];
  U8 *fmt,*r,*s;
  Csqlite3_str *p;

  route=CbNum;
  size=CbNum;
  fmt=CbStr(cb_fmt);
  n=CbNum;
  MemSet(a,0,sizeof(a));
  for (i=0;i<8;i++)
    counts[i]=0x55;
  for (i=0;i<n;i++) {
    while (*cb_in==' ')
      cb_in++;
    t=*cb_in++;
    switch (t) {
      case 's':
	a[i]=CbStr(cb_s[i]);
	break;
      case 'z':			//a string printf frees: it must come from sqlite3
	s=CbStr(cb_s[i]);
	if (s)
	  a[i]=sqlite3_mprintf("%s",s);
	break;
      case 'n':
	a[i]=&counts[i];
	break;
      default:			//i, p: the number; d: the bits of an F64
	a[i]=CbNum;
    }
  }
  switch (route) {
    case 0:
    case 2:
      MemSet(cb_buf,'#',CB_CAP);
      if (!route)
	r=sqlite3_snprintf(size,cb_buf,fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      else
	r=CbVS(size,cb_buf,fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      //everything written, and one byte more would show a write past the size
      last=size+16;
      if (last>CB_CAP)
	last=CB_CAP;
      while (last && cb_buf[last-1]=='#')
	last--;
      CbOut("%d ",r==cb_buf);
      CbHexN(cb_buf,last);
      break;
    case 1:
    case 3:
      if (route==1)
	r=sqlite3_mprintf(fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      else
	r=CbVM(fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      CbText(r);
      sqlite3_free(r);
      break;
    default:
      p=sqlite3_str_new(NULL);
      if (route==4)
	sqlite3_str_appendf(p,fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      else
	CbVA(p,fmt,a[0],a[1],a[2],a[3],a[4],a[5],a[6],a[7]);
      sqlite3_str_append(p,"<>xx",2);
      sqlite3_str_appendchar(p,3,'.');
      sqlite3_str_appendall(p,"end");
      CbOut("%d %d ",sqlite3_str_errcode(p),sqlite3_str_length(p));
      CbText(sqlite3_str_value(p));
      if (size&1) {
	sqlite3_str_reset(p);
	sqlite3_str_appendall(p,"again");
      }
      r=sqlite3_str_finish(p);
      CbOut(" ");
      CbText(r);
      sqlite3_free(r);
  }
  for (i=0;i<n;i++)
    if (a[i]==&counts[i])
      CbOut(" n=%d",counts[i]);
}

//---- numbers

#define CB_NINE "%!.17g|%!.15g|%.17g|%.15g|%g|%.20e|%f|%!.26g|%!0.20f"

U0 CbNine(F64 r)
{//One number nine ways, as real F64 arguments.
  sqlite3_snprintf(CB_CAP,cb_buf,CB_NINE,r,r,r,r,r,r,r,r,r);
  CbOut("%s",cb_buf);
}

U0 CbNumberCase(I64 op)
{
  I64 v,rc,y,n,i,h;
  F64 r,back;
  U8 *s,*q;

  switch (op) {
    case 'A':			//text to F64, and the result to text
      s=CbStr(cb_tmp);
      r=0.0;
      rc=sqlite3AtoF(s,&r);
      v=*(&r)(I64 *);
      CbOut("%d %X ",rc,v);
      CbNine(r);
      break;
    case 'B':			//F64 to text, and back
      v=CbNum;
      r=*(&v)(F64 *);
      CbNine(r);
      q=sqlite3_mprintf("%!.17g",r);
      back=0.0;
      rc=sqlite3AtoF(q,&back);
      sqlite3_free(q);
      v=*(&back)(I64 *);
      CbOut(" %d %X",rc,v);
      break;
    case 'I':			//integers at the limits
      v=CbNum;
      sqlite3_snprintf(CB_CAP,cb_buf,"%lld|%llu|%llx|%llX|%llo|%,lld|%d|%u|%ld|%+lld",
		       v,v,v,v,v,v,v,v,v,v);
      CbOut("%s",cb_buf);
      sqlite3_snprintf(64,cb_tmp,"%lld",v);
      y=0x55;
      n=sqlite3Strlen30(cb_tmp);
      rc=sqlite3Atoi64(cb_tmp,&y,n,SQLITE_UTF8);
      r=0.0;
      CbOut(" %d %d %X",n,rc,y);
      rc=sqlite3AtoF(cb_tmp,&r);
      y=*(&r)(I64 *);
      CbOut(" %d %X",rc,y);
      break;
    case 'U':			//sqlite3Dequote and sqlite3Strlen30
      s=CbStr(cb_tmp);
      CbOut("%d ",sqlite3Strlen30(s));
      sqlite3Dequote(s);
      CbText(s);
      break;
    case 'J':			//F64 to integer
      v=CbNum;
      y=CbNum;
      r=*(&v)(F64 *);
      CbOut("%X %d",sqlite3RealToI64(r),sqlite3RealSameAsInt(r,y));
      break;
    case 'V':			//SqMemMove and SqMemCmp: to, from, bytes, another byte at
      v=CbNum;
      y=CbNum;
      n=CbNum;
      rc=CbNum;
      for (i=0;i<0x400;i++)
	cb_tmp[i]=(i*i*7+i*13)>>3;
      SqMemMove(cb_tmp+v,cb_tmp+y,n);
      h=0;
      for (i=0;i<0x400;i++)
	h=h*31+cb_tmp[i];
      MemCpy(cb_buf+3,cb_tmp+v,n);
      if (rc<n)
	cb_buf[3+rc]^=0x81;
      y=SqMemCmp(cb_buf+3,cb_tmp+v,n);
      CbOut("%X %d %d",h,(y>0)-(y<0),SqMemCmp(cb_tmp+v,cb_tmp+v,n));
      break;
    default:
      CbOut("unknown case");
  }
}

//---- the x87 control word

F64 cb_fix[256];
F64 cb_fix_sum,cb_fix_err;

U0 CbSum(F64 *v,I64 n,F64 *sum,F64 *err,I64 yield)
{//The sum of func.c's sum(), which calculates with every addend.
  CSumCtx c;
  I64 i;
  MemSet(&c,0,sizeof(CSumCtx));
  for (i=0;i<n;i++) {
    kahanBabuskaNeumaierStep(&c,v[i]);
    if (yield && !(i&7))
      Yield;
  }
  *sum=c.rSum;
  *err=c.rErr;
}

U0 CbOther(I64)
{//A second task with the default word: its sum must not change while ours is at 53 bits.
  F64 sum,err;
  U16 word=Fstcw;
  I64 *a=&sum,*b=&err,*x=&cb_fix_sum,*y=&cb_fix_err;
  while (!cb_stop) {
    CbSum(cb_fix,256,&sum,&err,TRUE);
    if (*a!=*x || *b!=*y || Fstcw!=word)
      cb_other_bad++;
    cb_other_rounds++;
    Yield;
  }
  cb_run=FALSE;
}

U0 CbSumCase()
{//Twice: with the task's word, then between SqFpuEnter and SqFpuLeave.
  I64 n,i,pass,*v;
  F64 vals[64],sum,err,*f;
  U16 word=Fstcw,old;
  n=CbNum;
  v=&vals[0];	//casting the array itself would read its contents
  f=&vals[0];
  for (i=0;i<n;i++)
    v[i]=CbNum;
  for (pass=0;pass<2;pass++) {
    if (pass)
      old=SqFpuEnter;
    CbSum(f,n,&sum,&err,TRUE);
    if (pass) {
      SqFpuLeave(old);
      CbOut(" ");
    }
    if (Fstcw!=word)
      cb_word_bad++;
    CbOut("%X %X",*(&sum)(I64 *),*(&err)(I64 *));
  }
}

//---- memory

U0 CbFill(I64 slot,I64 from,I64 to)
{
  I64 i;
  for (i=from;i<to;i++)
    cb_slot[slot][i]=slot*37+i*11;
}

I64 CbCheck(I64 slot,I64 n)
{
  I64 i;
  for (i=0;i<n;i++)
    if (cb_slot[slot][i]!=(slot*37+i*11)&255)
      return 0;
  return 1;
}

U0 CbMemory()
{
  I64 op,slot,n,keep,had,extra,cur,high;
  U8 *q;
  while (*cb_in==' ')
    cb_in++;
  op=*cb_in++;
  slot=CbNum;
  n=CbNum;
  had=cb_size[slot];
  extra=0;
  keep=1;
  switch (op) {
    case 'm':
    case 'M':
      sqlite3_free(cb_slot[slot]);
      cb_size[slot]=0;
      if (op=='m')
	q=sqlite3_malloc(SqI32(n));
      else
	q=sqlite3_malloc64(n);
      cb_slot[slot]=q;
      if (q) {
	cb_size[slot]=n;
	CbFill(slot,0,n);
      }
      extra=q!=0;
      break;
    case 'r':
    case 'R':
      if (op=='r') {
	n=SqI32(n);
	q=sqlite3_realloc(cb_slot[slot],n);
	if (n<0)
	  n=0;
      } else
	q=sqlite3_realloc64(cb_slot[slot],n);
      extra=q!=0;
      if (q) {
	cb_slot[slot]=q;
	cb_size[slot]=n;
	if (had>n)
	  had=n;
	keep=CbCheck(slot,had);
	CbFill(slot,had,n);
      } else if (!n) {
	cb_slot[slot]=NULL;
	cb_size[slot]=0;
      } else
	keep=CbCheck(slot,had);
      break;
    case 'F':
      sqlite3_free(cb_slot[slot]);
      cb_slot[slot]=NULL;
      cb_size[slot]=0;
      break;
    case 'S':
      keep=CbCheck(slot,cb_size[slot]);
      break;
    case 'L':
      extra=sqlite3_soft_heap_limit64(n);
      break;
    case 'D':
      extra=sqlite3_hard_heap_limit64(n);
      break;
    case 'H':
      extra=sqlite3_memory_highwater(n);
      break;
    case 'T':
      extra=sqlite3_status64(slot,&cur,&high,n);
      CbOut("%d %d ",cur,high);
      slot=0;
      break;
  }
  CbOut("%d %d %d %d %d",extra,sqlite3_msize(cb_slot[slot]),sqlite3_memory_used,
	sqlite3HeapNearlyFull,keep);
}

U0 CbOutOfMemory()
{//Only here: MAlloc() itself refuses. The host would give the memory, so the answer is fixed.
  I64 used=sqlite3_memory_used,huge=0x7FFFFE00;
  U8 *p=sqlite3_malloc64(100),*q,*r,*m;
  I64 i,ok=1;
  for (i=0;i<100;i++)
    p[i]=i;
  q=sqlite3_malloc64(huge);
  r=sqlite3_realloc64(p,huge);
  m=sqlite3_mprintf("%.*c",0x7FFF0000,'x');
  for (i=0;i<100;i++)
    if (p[i]!=i)
      ok=0;
  CbOut("%d %d %d %d %d",q==0,r==0,m==0,ok,sqlite3_memory_used-used);
  sqlite3_free(p);
  CbOut(" %d",sqlite3_memory_used-used);
}

//---- calls as a program writes them: literals, narrow locals and fields, function results

class CCbMix
{
  U8 b;
  I8 sb;
  U16 w;
  I32 i;
  U32 u;
  F64 f;
  U8 *s;
};

F64 CbHalf()
{
  return 0.5;
}

U0 CbDirect()
{
  CCbMix m,*p=&m;
  I32 i=-5,noreg j=0x7FFFFFFF;
  U32 u=0xFFFFFFFF;
  U8 c='A',*name="tab's";
  F64 x=2.5,y=-0.1;
  I64 big=0x8000000000000000;
  p->b=200;
  p->sb=-100;
  p->w=65535;
  p->i=-2000000000;
  p->u=4000000000;
  p->f=1.0e300;
  p->s="x\"y";
  sqlite3_snprintf(CB_CAP,cb_buf,"%d %d %u %c %c %s %q %Q",i,j,u,c,'z',name,name,name);
  CbText(cb_buf);
  sqlite3_snprintf(CB_CAP,cb_buf," %d %d %d %d %u %g %s %w",p->b,p->sb,p->w,p->i,p->u,p->f,p->s,
		   p->s);
  CbText(cb_buf);
  sqlite3_snprintf(CB_CAP,cb_buf," %f %.3f %g %!.15g %f %d %lld %g %s",x,y,CbHalf,x+y,1.5,7,big,
		   -x,NULL);
  CbText(cb_buf);
  sqlite3_snprintf(CB_CAP,cb_buf," %d|%x|%s|%d|%.3f|%Q|%d|%g|%c|%lld|%g",42,255,"hi",-1,x,name,
		   43,y,'!',big,3.25);
  CbText(cb_buf);
  sqlite3_snprintf(100,cb_buf,"%d|%d",42,43);
  CbText(cb_buf);
}

//---- the run

U0 CbCase(I64 op)
{
  U16 word=Fstcw,old;
  if (op=='P' || op=='N' || op=='A' || op=='B' || op=='I' || op=='U' || op=='J' || op=='Q' ||
      op=='V') {
    if (cb_fpu)
      old=SqFpuEnter;
    if (op=='P' || op=='N')
      CbPrintf;
    else if (op=='Q')
      CbDirect;
    else
      CbNumberCase(op);
    if (cb_fpu) {
      SqFpuLeave(old);
      Yield;
    }
    if (Fstcw!=word)
      cb_word_bad++;
  } else if (op=='K')
    CbSumCase;
  else if (op=='M')
    CbMemory;
  else if (op=='O')
    CbOutOfMemory;
  else
    CbOut("unknown case");
}

I64 CbTwice(I64 op)
{//N is printf under a memory limit, which only the first pass sets.
  return op!='K' && op!='M' && op!='N' && op!='O';
}

U0 CbPass(U8 *cases,I64 all)
{//all: every case. Else only those that run twice.
  I64 op;
  cb_in=cases;
  while (*cb_in) {
    op=*cb_in++;
    if (all || CbTwice(op)) {
      CbCase(op);
      CbOut("\n");
    }
    while (*cb_in && *cb_in++!='\n');
  }
}

U0 CbRun()
{
  I64 size,i,heap,used,depth;
  U8 *cases=FileRead("C:/Temp/Cases.TXT",&size),*out=MAlloc(0x2000000),*out2,*one;
  U8 *lo,*hi,*low;
  CTaskStk *stk=Fs->stk;
  CTask *other;

  //Calico C does not zero a program's globals
  cb_fpu=cb_run=cb_stop=cb_other_rounds=cb_other_bad=cb_word_bad=0;
  MemSet(cb_slot,0,sizeof(cb_slot));
  MemSet(cb_size,0,sizeof(cb_size));
  cb_buf=MAlloc(CB_CAP+64);
  cb_fmt=MAlloc(CB_STR);
  cb_tmp=MAlloc(CB_STR);
  for (i=0;i<8;i++)
    cb_s[i]=MAlloc(CB_STR);
  out2=MAlloc(0x2000000);

  SqInitTables;
  sqlite3_config(SQLITE_CONFIG_MEMSTATUS,1);
  "malloc init %d\n",sqlite3MallocInit;

  //paint the free part of the stack
  lo=&stk->stk_base;
  hi=lo+stk->stk_size;
  MemSet(lo,0xA5,GetRSP-lo-0x200);
  heap=Fs->data_heap->used_u8s;

  cb_out=out;
  CbPass(cases,TRUE);
  one=cb_out;
  used=sqlite3_memory_used;
  heap=Fs->data_heap->used_u8s-heap;	//before anything is printed: that allocates too
  "bytes sqlite holds at the end: %d\n",used;
  "heap growth: %d\n",heap;

  low=lo;
  while (low<hi && *low==0xA5)
    low++;
  depth=hi-low;
  "stack: size %d, deepest use %d, of it below this function %d\n",stk->stk_size,depth,
	depth-(hi-GetRSP);

  //the second pass: 53 bits, with another task calculating
  for (i=0;i<256;i++)
    cb_fix[i]=ToF64(1000003*i%977+1)/ToF64(i*i+3)-ToF64(i%5)/7.0;
  CbSum(cb_fix,256,&cb_fix_sum,&cb_fix_err,FALSE);
  cb_run=TRUE;
  other=Spawn(&CbOther,NULL,"Cb other",Gs->num);	//the same core: they take turns
  cb_fpu=TRUE;
  cb_out=out2;
  CbPass(cases,FALSE);
  cb_stop=TRUE;
  while (cb_run)
    Sleep(10);

  //compare with the first pass, line by line
  {
    U8 *a=out,*b=out2,*c=cases;
    I64 lines=0,differ=0,op,same;
    while (*c) {
      op=*c;
      while (*c && *c++!='\n');
      same=TRUE;
      if (CbTwice(op)) {
	while (*a && *b && *a!='\n' && *a==*b)
	  a++,b++;
	same=*a=='\n' && *b=='\n';
	while (*b && *b++!='\n');
	lines++;
	if (!same)
	  differ++;
      }
      while (*a && *a++!='\n');
    }
    "53 bits: %d lines compared, %d differ; control word wrong %d times\n",lines,differ,
	  cb_word_bad;
    "other task: %d rounds, %d wrong\n",cb_other_rounds,cb_other_bad;
    cb_out=one;
    CbOut("END %d %d %d %d %d %d\n",used,differ,cb_word_bad,cb_other_bad,
	  cb_other_rounds>0,depth);
  }
  FileWrite("C:/Temp/Test.TXT",out,cb_out-out);
}

CbRun;;

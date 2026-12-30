F64 Clamp(F64 d,F64 lo,F64 hi)
{//Clamp to F64 [] range.
  if (d<lo)
    return lo;
  if (d>hi)
    return hi;
  return d;
}

F64 Min(F64 n1,F64 n2)
{//Min of two F64s.
  if (n1<=n2)
    return n1;
  else
    return n2;
}

F64 Max(F64 n1,F64 n2)
{//Max of two F64s.
  if (n1>=n2)
    return n1;
  else
    return n2;
}

//Decimal to F64, exact. The number is a long integer b[0..n-1], 32 bits per U32, lowest first,
//times a power of ten. No F64 arithmetic: that rounds twice (x87) and to begin with needs
//powers of ten which an F64 can't hold.
#define DEC_DIGITS	800	//Digits kept. 767 decide every case; a rest only counts as "more".
#define DEC_U32S	220	//800 digits: 84, and 1130 powers of ten below the point: 121.

I64 DecMulAdd(U32 *b,I64 n,I64 mul,I64 add)
{//b=b*mul+add. mul at most 10^9. Returns the new n, 0 for the number 0.
  I64 i;
  for (i=0;i<n;i++) {
    add+=b[i]*mul; //Below 2^62
    b[i]=add;
    add>>=32;
  }
  if (add)
    b[n++]=add;
  return n;
}

I64 DecBit(U32 *b,I64 i)
{//Bit i of b, 0 below bit 0.
  if (i<0)
    return 0;
  return b[i>>5]>>(i&31)&1;
}

F64 DecU32s2F64(U32 *b,I64 n,I64 e,Bool more)
{/*The F64 nearest to b*10^e, on a tie the even one. more: the number is a little
larger than b says. b has room for DEC_U32S and is changed. Above the F64 range
it returns infinity, below it 0.
*/
  I64 i,w=0,r,d,top,exp,keep,lo,m;
  if (!n || e<-1130)
    return 0.0;
  if (e>310)
    return ì;
  while (e>=9) {
    n=DecMulAdd(b,n,1000000000,0);
    e-=9;
  }
  while (e>0) {
    n=DecMulAdd(b,n,10,0);
    e--;
  }
  if (e<0) {
    //Shift left by w U32s, so that at least 64 bits are left after dividing by 10^-e.
    w=-e*10/96+3;
    for (i=n-1;i>=0;i--)
      b[i+w]=b[i];
    MemSet(b,0,w*sizeof(U32));
    n+=w;
    while (e<0) {
      if (e<=-9) {
	d=1000000000;
	e+=9;
      } else {
	d=10;
	e++;
      }
      r=0;
      for (i=n-1;i>=0;i--) {
	r=r<<32+b[i]; //Below 2^62
	b[i]=r/d;
	r=r%d;
      }
      if (r)
	more=TRUE;
      while (!b[n-1])
	n--;
    }
  }
  i=b[n-1];
  top=(n-1)*32+Bsr(i);	//Highest bit
  exp=top-w*32;		//Its power of two
  if (exp>1023)
    return ì;
  keep=53;
  if (exp<-1022)
    keep=exp+1022+53;	//Denormal: fewer bits
  if (keep<0)
    return 0.0;
  lo=top+1-keep;	//Lowest bit that is kept
  m=0;
  for (i=top;i>=lo;i--)
    m=m<<1+DecBit(b,i);
  if (DecBit(b,lo-1)) {	//At least half: up, but on a tie only if m is odd.
    for (i=lo-2;i>=0 && !more;i--)
      if (DecBit(b,i))
	more=TRUE;
    if (more || m&1)
      m++;
  }
  if (exp>=-1022)
    m+=(exp+1022)<<52;	//m's own bit 52 adds the last 1, a carry in m the next power.
  return m(F64);
}

F64 Dec2F64(I64 m,I64 e)
{//m*10^e, m not negative. The nearest F64.
  U32 b[DEC_U32S];
  I64 n;
  n=DecMulAdd(b,0,0,m&0xFFFFFFFF);
  if (m>>32) {
    b[0]=m;
    b[1]=m>>32;
    n=2;
  }
  return DecU32s2F64(b,n,e,FALSE);
}

F64 Pow10I64(I64 i)
{//F64 int powers of ten.
  if (i>308)
    return ì;
  else if (i<-308)
    return 0.0;
  else
    return pow10_I64[i+309];
}

U64 FloorU64(U64 num,U64 to)
{//Int multiples of num.
  return num-num%to;
}

U64 CeilU64(U64 num,U64 to)
{//Int multiples of num.
  num+=to-1;
  return num-num%to;
}

I64 RoundI64(I64 num,I64 to)
{//Int multiples of num.
  return num-num%to;
}

I64 FloorI64(I64 num,I64 to)
{//Int multiples of num.
  if (num>=0)
    return num-num%to;
  else {
    num++;
    return num-num%to-to;
  }
}

I64 CeilI64(I64 num,I64 to)
{//Int multiples of num.
  if (num>=0) {
    num+=to-1;
    return num-num%to;
  } else {
    num+=to-1;
    return num-num%to-to;
  }
}

//See $LK,"::/System/Help/Credits.DD"$.
#define LIN_CONGRUE_A	6364136223846793005
#define LIN_CONGRUE_C	1442695040888963407

I16 RandI16()
{//Random I16.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res.i16[0];
}

U16 RandU16()
{//Random U16.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res.u16[0];
}

I32 RandI32()
{//Random I32.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res.i32[0];
}

U32 RandU32()
{//Random U32.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res.u32[0];
}

I64 RandI64()
{//Random I64.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res;
}

U64 RandU64()
{//Random U64.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return res;
}

F64 Rand()
{//Random F64.
  I64 res=Fs->rand_seed;
  res=LIN_CONGRUE_A*res^(res&0xFFFFFFFF0000)>>16+LIN_CONGRUE_C;
  if (!Bt(&Fs->task_flags,TASKf_NONTIMER_RAND))
    res^=GetTSC;
  Fs->rand_seed=res;
  return (res&0x3FFFFFFFFFFFFFFF)/ToF64(0x4000000000000000);
}

I64 Seed(I64 seed=0,CTask *task=NULL)
{//Set $LK,"Rand",A="MN:Rand"$() seed. Zero for timer-based.
  if (!task) task=Fs;
  if (seed) {
    LBts(&task->task_flags,TASKf_NONTIMER_RAND);
    return task->rand_seed=seed;
  } else {
    LBtr(&task->task_flags,TASKf_NONTIMER_RAND);
    return task->rand_seed^=GetTSC;
  }
}

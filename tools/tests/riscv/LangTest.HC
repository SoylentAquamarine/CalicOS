/*Copied without a change from the ARM64 port: src/System/Arch/Arm64/LangTest.HC
of branch arm64/start at 5730d00. There it compares the ARM64 compiler with
the x86-64 one; here tools/tests/riscv_vm.py does the same for RISC-V. When
the two ports are joined, one copy is left, in a place both use.
LangRv.HC and LangX86.HC include this and supply TPut().*/

/*The same calculations on x86-64 and ARM64, to compare the two compilers.
LangX86.HC and LangArm.HC include this and supply TPut(). Each line is a name
and a 64-bit result. Values come from variables and arguments where they can,
so that the compiler can't work them out beforehand.*/

class CTPack
{
  U8	a;
  I32	b;
  U16	c;
  I64	d;
  I8	e[3];
  F64	f;
};

class CTNode
{
  CTNode *next,*last;
  I64	num;
};

I64 t_cnt=5;
I64 t_arr[4]={10,20,30,40};
U8 *t_str="global string";
U8 t_bytes[16];
F64 t_flt=2.5;

U0 TS(U8 *st)
{
  while (*st)
    TPut(*st++);
}

U0 T(U8 *name,U64 i)
{
  I64 k,d;
  TS(name);
  TPut(' ');
  for (k=60;k>=0;k-=4) {
    d=i>>k&15;
    if (d>9)
      TPut('A'+d-10);
    else
      TPut('0'+d);
  }
  TPut('\n');
}

U0 TF(U8 *name,F64 d)
{//The bits of an F64
  T(name,d(I64));
}

U0 TInt(I64 a,I64 b,U64 ua,U64 ub)
{
  T("add",a+b); T("sub",a-b); T("mul",a*b); T("div",a/b); T("mod",a%b);
  T("udiv",ua/ub); T("umod",ua%ub);
  T("and",a&b); T("or",a|b); T("xor",a^b); T("com",~a); T("neg",-a);
  T("not",!a); T("notnot",!!a);
  T("shl",a<<(b&15)); T("shr",a>>(b&15)); T("ushr",ua>>(b&15));
  T("shlc",a<<3); T("shrc",a>>3); T("ushrc",ua>>3);
  T("addc",a+1); T("addb",a+0x12345); T("addh",a+0x123456789A);
  T("subc",a-1); T("subb",a-0x12345); T("subh",a-0x123456789A); T("rsub",7-a);
  T("mulc",a*10); T("divc",a/10); T("modc",a%10); T("div8",a/8);
  T("umod8",ua%8); T("mod8",a%8);
  T("eq",a==b); T("ne",a!=b); T("lt",a<b); T("ge",a>=b); T("gt",a>b);
  T("le",a<=b);
  T("ult",ua<ub); T("uge",ua>=ub); T("ugt",ua>ub); T("ule",ua<=ub);
  T("andand",a&&b); T("oror",a||b); T("xorxor",a^^b);
  T("range",-100<a<100); T("range2",0<=a<=b<1000);
  T("prec",a+b*3-(a^b)&0xFF|b<<2);
  T("deep",a+(b+(a+(b+(a+(b+(a+(b+1))))))));
}

U0 TFlt(F64 a,F64 b,I64 i)
{
  TF("fadd",a+b); TF("fsub",a-b); TF("fmul",a*b); TF("fdiv",a/b);
  TF("fneg",-a); TF("fmix",a+i); TF("fmix2",i*b); TF("fmixc",a*3);
  T("ftoi",ToI64(a)); TF("itof",ToF64(i)); TF("fsqr",Sqr(a));
  TF("fabs",Abs(-a)); TF("fsqrt",Sqrt(Abs(b)));
  T("flt",a<b); T("fge",a>=b); T("fgt",a>b); T("fle",a<=b);
  T("feq",a==b); T("fne",a!=b); T("frange",-10.0<a<10.0);
  if (a<b) TS("f less\n"); else TS("f not less\n");
  if (-10.0<a<10.0) TS("f in\n"); else TS("f out\n");
  TF("fmod",a%b);
}

I64 TRetInt(F64 d)
{
  return d;
}

F64 TRetFlt(I64 i)
{
  return i;
}

U0 TMem()
{
  CTPack p,*q=&p;
  //noreg: x86-64 doesn't cut small variables to their size in a register.
  U8 noreg u8=0xFE,*s;
  I8 noreg i8=0x7E;
  U16 noreg u16=0xFFFE;
  I16 noreg i16=0x7FFE;
  U32 noreg u32=0xFFFFFFFE;
  I32 noreg i32=0x7FFFFFFE;
  I64 i64=0x0123456789ABCDEF,i,*ip=t_arr;
  F64 f=1.5;
  p.a=0x81; p.b=-5; p.c=0xABCD; p.d=0x1122334455667788; p.e[1]=-3; p.f=0.75;
  T("size",sizeof(CTPack)); T("off",offset(CTPack.f));
  T("p.a",q->a); T("p.b",q->b); T("p.c",q->c); T("p.d",q->d);
  T("p.e",q->e[1]); TF("p.f",q->f);
  T("u8++",u8++); T("u8",u8); T("++u8",++u8); T("u8w",++u8);
  T("i8++",i8++); T("++i8",++i8); T("i8",i8);
  u16+=5; T("u16",u16); i16+=5; T("i16",i16);
  u32+=5; T("u32",u32); i32+=5; T("i32",i32);
  T("sub",i64.u8[1]); T("sub2",i64.u16[2]); T("sub4",i64.i32[1]);
  i64.u8[7]=0x99; T("sub=",i64); T("--",--i64); T("--p",i64--); T("i64",i64);
  i64+=t_cnt; T("+=",i64); i64-=3; T("-=",i64); i64*=7; T("*=",i64);
  i64/=11; T("/=",i64); i64%=1000003; T("%=",i64); i64<<=t_cnt; T("<<=",i64);
  i64>>=2; T(">>=",i64); i64&=0xFFF0F; T("&=",i64); i64|=0x1000; T("|=",i64);
  i64^=t_cnt; T("^=",i64);
  f+=1; TF("f+=",f); f*=3; TF("f*=",f); f/=2.0; TF("f/=",f); f-=t_cnt;
  TF("f-=",f); f++; TF("f++",f); --f; TF("--f",f);
  i=7; i+=1.75; T("i+=f",i); i=9.9; T("i=f",i); f=i; TF("f=i",f);
  T("*p++",*ip++); T("*p++2",*ip++); T("*p",*ip); T("p diff",ip-t_arr);
  T("*--p",*--ip); T("p[2]",ip[2]);
  *ip++=77; *ip--=88; T("arr1",t_arr[1]); T("arr2",t_arr[2]);
  t_arr[1]=20; t_arr[2]=30;
  s=t_bytes; for (i=0;i<16;i++) *s++=i*17;
  s=t_bytes; T("bytes",*s(I64 *)); T("unal",*(t_bytes+3)(I64 *));
  T("unal4",*(t_bytes+5)(I32 *));
  TS(t_str); TS("\n"); T("strlen",StrLen(t_str));
  i=t_arr[3]=5; T("chain",i+t_arr[3]); t_arr[3]=40;
  T("cast",f(I64)); T("cast2",(i+0x1FF)(U8)); T("addr",&t_arr[2]-&t_arr[0]);
}

I64 TFact(I64 n)
{
  if (n<2)
    return 1;
  return n*TFact(n-1);
}

I64 TMany(I64 a,I64 b,I64 c,I64 d,I64 e,I64 f,I64 g,I64 h,I64 i,I64 j,
	I64 k,I64 l)
{
  return a+b*2+c*3+d*4+e*5+f*6+g*7+h*8+i*9+j*10+k*11+l*12;
}

I64 TSum(I64 n,...)
{
  I64 i,res=n;
  for (i=0;i<argc;i++)
    res=res*10+argv[i];
  return res;
}

I64 TDft(I64 a,I64 b=4,U8 *st="dft")
{
  return a*b+StrLen(st);
}

I64 TNarrow(U8 a,I16 b,I32 c)
{
  return a+b+c;
}

I64 TTwice(I64 (*f)(I64 n),I64 n)
{
  return (*f)(n)+(*f)(n+1);
}

U0 TCalls()
{
  I64 (*fp)(I64 n);
  T("fact",TFact(20));
  T("many",TMany(1,2,3,4,5,6,7,8,9,10,11,12));
  T("nest",TMany(TFact(3),TFact(4),3,TMany(1,1,1,1,1,1,1,1,1,1,1,1),5,6,7,8,
	9,10,TFact(5),12));
  T("sum0",TSum(9)); T("sum3",TSum(1,2,3,4)); T("sum",TSum(1,TSum(2,3),TSum(4)));
  T("dft",TDft(3)); T("dft2",TDft(3,5)); T("dft3",TDft(3,,"longer"));
  T("narrow",TNarrow(0x1FF,0x18000,0x180000000));
  T("ptr",TTwice(&TFact,5));
  fp=&TFact; T("fp",(*fp)(6)+(*fp)(3));
  T("reti",TRetInt(-7.9)); TF("retf",TRetFlt(-7));
}

U0 TSwitch(I64 i)
{
  switch (i) {
    case 1: TS("one\n"); break;
    case 2: TS("two, "); //On into 3
    case 3: TS("three\n"); break;
    case 5 ... 8: TS("five to eight\n"); break;
    start:
      TS("(");
      case 10: TS("ten"); break;
      case 11: TS("eleven"); break;
    end:
      TS(")\n");
      break;
    default: TS("default\n");
  }
}

U0 TFlow()
{
  I64 i,j,k=0;
  for (i=-1;i<13;i++)
    TSwitch(i);
  for (i=0;i<10;i++)
    for (j=0;j<10;j++) {
      if (i==j || i>7 && j<3)
	k+=i*j;
      if (j==8 && !(i&1))
	break;
    }
  T("loops",k);
  i=10; do k+=i; while (--i); T("do",k);
  i=10; while (i--) k-=i; T("while",k); T("i",i);
  while (TRUE) {
    k++;
    if (k>1000) goto out;
  }
out:
  T("goto",k);
  if (5<k<2000) TS("chain yes\n"); else TS("chain no\n");
  if (5<i<2000) TS("chain yes\n"); else TS("chain no\n");
  if (k&4) TS("bit\n"); else TS("no bit\n");
}

U0 TIntern(I64 a)
{
  I64 bits[2],x=1000,y=7;
  U64 q=1000003;
  CTNode head,n1,n2,n3,*n;
  bits[0]=a; bits[1]=0;
  T("bsf",Bsf(a)); T("bsr",Bsr(a)); T("bsf0",Bsf(bits[1])); T("bsr0",Bsr(bits[1]));
  T("bt",Bt(bits,5)); T("bts",Bts(bits,70)); T("bts",Bts(bits,70));
  T("bits1",bits[1]); T("btr",Btr(bits,70)); T("btc",Btc(bits,65));
  T("lbts",LBts(bits,99)); T("lbtr",LBtr(bits,99)); T("lbtc",LBtc(bits,64));
  T("bits0",bits[0]); T("bits1",bits[1]);
  if (Bt(bits,64)) TS("set\n"); else TS("clear\n");
  if (!LBts(bits,66)) TS("was clear\n"); T("bits1",bits[1]);
  T("upper",ToUpper('q')); T("upper",ToUpper('Q')); T("upper",ToUpper('['));
  T("abs",AbsI64(-a)); T("sign",SignI64(-a)); T("sign",SignI64(a));
  T("sign",SignI64(bits[1]-bits[1]));
  T("min",MinI64(-a,a)); T("max",MaxI64(-a,a)); T("minu",MinU64(-a,a));
  T("maxu",MaxU64(-a,a)); T("sqr",SqrI64(a)); T("bool",ToBool(a));
  T("modu",ModU64(&q,10)); T("q",q);
  SwapI64(&x,&y); T("x",x); T("y",y);
  SwapU8(&x,&y); T("x",x); T("y",y);
  lock x+=5; T("lock+=",x); lock x++; T("lock++",x); lock --y; T("lock--",y);
  n1.num=1; n2.num=2; n3.num=3;
  QueInit(&head); QueIns(&n1,&head); QueIns(&n2,&n1); QueInsRev(&n3,&n2);
  for (n=head.next;n!=&head;n=n->next) T("que",n->num);
  QueRem(&n3);
  for (n=head.last;n!=&head;n=n->last) T("que",n->num);
}

U0 TBig()
{//More locals than a short offset reaches
  I64 a[1000],i,res=0;
  U8 b[5000];
  for (i=0;i<1000;i++) a[i]=i*i;
  for (i=0;i<5000;i++) b[i]=i;
  for (i=0;i<1000;i+=37) res+=a[i]^b[i*5];
  T("big",res);
}

U0 LangTest()
{
  static I64 runs=41;
  T("static",++runs);
  TInt(1234567,-89,1234567,89);
  TInt(-0x7000000012345678,17,-0x7000000012345678,17);
  TInt(0,5,0,5);
  TInt(5,5,5,-5);
  TFlt(3.25,-1.5,12); TFlt(1e10,3.0,-7); TFlt(-2.5,t_flt,t_cnt);
  TMem;
  TCalls;
  TFlow;
  TIntern(0x50A0);
  TBig;
  TS("done\n");
}

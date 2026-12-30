//CcReg.HC - a pointer kept in the register CR_REG. #included by CcFix.HC once for each register,
//with CR_REG defined. Up to Calico C 0.8 every use of one in R12 read or wrote somewhere else:
//[R12], like [RSP], needs an extra byte that the compiler left out.

class CCrS
{
  I64 a;
  U8  b;
  I16 c;
  U32 d;
  F64 f;
  I64 far[40];
  CCrS *next;
};

CCrS cr_s[3];
I64 cr_a[300];
I64 cr_calls;

I64 CrAdd(I64 x,I64 y)
{
  cr_calls++;
  return x+y;
}

U0 CrRead()
{
  I64 reg CR_REG *p=&cr_a[8];
  I64 i;
  for (i=0;i<300;i++) cr_a[i]=1000+i;
  CfCheck("reg *p",*p,1008);
  CfCheck("reg p[1]",p[1],1009);
  CfCheck("reg p[-2]",p[-2],1006);
  CfCheck("reg p[100]",p[100],1108);
  i=3;
  CfCheck("reg p[i]",p[i],1011);
  CfCheck("reg *p+*p",*p+*p,2016);
  CfCheck("reg p[1]-*p",p[1]-*p,1);
  CfCheck("reg *p as U8",*p(U8 *),1008&0xFF);
  CfCheck("reg *p as I16",*p(I16 *),1008);
  CfCheck("reg *p as U32",*p(U32 *),1008);
  CfCheck("reg *p++",*p++,1008);
  CfCheck("reg after p++",*p,1009);
  CfCheck("reg *--p",*--p,1008);
  p+=4;
  CfCheck("reg p+=4",*p,1012);
  CfCheck("reg call",CrAdd(*p,p[1]),2025);
  CfCheck("reg after call",p==&cr_a[12],TRUE);
  if (*p==1012 && p[1]>*p) i=1; else i=0;
  CfCheck("reg if",i,1);
  CfCheck("reg !*p",!*p,0);
  CfCheck("reg -*p",-*p,-1012);
  CfCheck("reg *p*3/4",*p*3/4,759);
  CfCheck("reg 1<<p[0]-1010",1<<(p[0]-1010),4);
}

U0 CrWrite()
{
  I64 reg CR_REG *p=&cr_a[8];
  I64 i;
  for (i=0;i<300;i++) cr_a[i]=0;
  *p=5;		CfCheck("reg *p=",cr_a[8],5);
  p[1]=6;	CfCheck("reg p[1]=",cr_a[9],6);
  p[200]=7;	CfCheck("reg p[200]=",cr_a[208],7);
  *p+=10;	CfCheck("reg *p+=",cr_a[8],15);
  *p-=1;	CfCheck("reg *p-=1",cr_a[8],14);
  *p*=3;	CfCheck("reg *p*=",cr_a[8],42);
  *p/=2;	CfCheck("reg *p/=",cr_a[8],21);
  *p%=16;	CfCheck("reg *p%=",cr_a[8],5);
  *p<<=4;	CfCheck("reg *p<<=",cr_a[8],80);
  *p>>=1;	CfCheck("reg *p>>=",cr_a[8],40);
  *p|=3;	CfCheck("reg *p|=",cr_a[8],43);
  *p&=0xF;	CfCheck("reg *p&=",cr_a[8],11);
  *p^=1;	CfCheck("reg *p^=",cr_a[8],10);
  (*p)++;	CfCheck("reg (*p)++",cr_a[8],11);
  (*p)--;	CfCheck("reg (*p)--",cr_a[8],10);
  *p+=0x12345;	CfCheck("reg *p+=large",cr_a[8],0x1234F);
  *p=0x123456789AB; CfCheck("reg *p=64 bits",cr_a[8],0x123456789AB);
  *p=0;
  *p(U8 *)=0x7F; CfCheck("reg *p(U8 *)=",cr_a[8],0x7F);
  *p(I16 *)=0x1234; CfCheck("reg *p(I16 *)=",cr_a[8],0x1234);
  *p(U32 *)=0x89ABCDEF; CfCheck("reg *p(U32 *)=",cr_a[8],0x89ABCDEF);
  Bts(p,40);	CfCheck("reg Bts",Bt(&cr_a[8],40),1);
  for (i=0;i<10;i++) *p++=i;
  CfCheck("reg *p++=i, last",cr_a[17],9);
  CfCheck("reg *p++=i, end",p==&cr_a[18],TRUE);
  CfCheck("reg nothing beside it",cr_a[7]+cr_a[18],0);
}

U0 CrClass()
{
  CCrS reg CR_REG *s=cr_s;
  F64 f;
  MemSet(cr_s,0,sizeof(cr_s));
  s->a=1; s->b=200; s->c=-3; s->d=4000000000; s->f=2.5; s->far[39]=77; s->next=&cr_s[1];
  CfCheck("reg s->a",cr_s[0].a,1);
  CfCheck("reg s->b",cr_s[0].b,200);
  CfCheck("reg s->c",cr_s[0].c,-3);
  CfCheck("reg s->d",cr_s[0].d,4000000000);
  CfCheck("reg s->f",cr_s[0].f==2.5,TRUE);
  CfCheck("reg s->far[39]",cr_s[0].far[39],77);
  CfCheck("reg read back",s->a+s->b+s->c+s->far[39],275);
  f=s->f*2.0+s->f;
  CfCheck("reg F64 sum",ToI64(f*10),75);
  s->f+=1.5;
  CfCheck("reg F64 +=",ToI64(cr_s[0].f*10),40);
  s->next->a=9;
  CfCheck("reg s->next->a",cr_s[1].a,9);
  s=s->next;
  CfCheck("reg s=s->next",s->a,9);
  s++;
  s->a=10;
  CfCheck("reg s++",cr_s[2].a,10);
}

U0 CrStep()
{//++*p and --*p change the value. Up to Calico C 0.8 they moved p, as *++p does.
  I64 reg CR_REG *p=&cr_a[8];
  I64 x,*q=&cr_a[8],**pp=&q;
  U8 *b=&cr_a[20];
  I16 *w=&cr_a[21];
  F64 *f=&cr_a[22];
  CCrS *s=cr_s;
  for (x=0;x<300;x++) cr_a[x]=100*x;
  x=++*p;	CfCheck("x=++*p, x",x,801);
  CfCheck("++*p, value",cr_a[8],801);
  CfCheck("++*p, pointer",p==&cr_a[8],TRUE);
  x=--*p;	CfCheck("x=--*p, x",x,800);
  --*p;		CfCheck("--*p;",cr_a[8],799);
  ++*p;		CfCheck("++*p;",cr_a[8],800);
  CfCheck("--*p, pointer",p==&cr_a[8],TRUE);
  x=++*q+1;	CfCheck("++*q+1",x,802);
  ++**pp;	CfCheck("++**pp",cr_a[8],802);
  CfCheck("++**pp, pointer",q==&cr_a[8],TRUE);
  ++*pp;	CfCheck("++*pp moves q",q==&cr_a[9],TRUE);
  --*pp;	CfCheck("--*pp moves q back",q==&cr_a[8],TRUE);
  x=*++*pp;	CfCheck("*++*pp",x,900);
  x=*++p;	CfCheck("*++p still moves p",x,900);
  CfCheck("*++p, pointer",p==&cr_a[9],TRUE);
  x=*--p;	CfCheck("*--p still moves p",x,802);
  ++*(p+2);	CfCheck("++*(p+2)",cr_a[10],1001);
  ++*p++;	CfCheck("++*p++, value",cr_a[8],803);
  CfCheck("++*p++, pointer",p==&cr_a[9],TRUE);
  *b=255; cr_a[20]=255; ++*b;	CfCheck("++*b, U8 wraps",cr_a[20],0);
  cr_a[21]=0; --*w;	CfCheck("--*w, I16",*w,-1);
  CfCheck("--*w, nothing beside it",cr_a[21],0xFFFF);
  *f=1.5; ++*f;	CfCheck("++*f, F64",ToI64(*f*10),25);
  s->a=4; q=&s->a; ++*q;	CfCheck("++*q, member",s->a,5);
  if (--*q==4) x=1; else x=0;	CfCheck("if (--*q==4)",x,1);
  s->next=&cr_s[1]; ++*&s->next;	CfCheck("++*&s->next",s->next==&cr_s[2],TRUE);
}

Bool CrIs(I64 reg CR_REG *p)
{//The smallest function that went wrong: a compare whose result is used as a value.
  return *p==7;
}

U0 CrCompare()
{//Up to 0.8 wrong for R12 and R13: this compare had an encoder of its own.
  I64 reg CR_REG *p=&cr_a[8];
  I64 x,i=1;
  cr_a[8]=7; cr_a[9]=-5; cr_a[10]=100000; cr_a[200]=8;
  CfCheck("return *p==7",CrIs(&cr_a[8]),1);
  CfCheck("return *p==7, no",CrIs(&cr_a[9]),0);
  x=*p==7;	CfCheck("x=*p==7",x,1);
  x=*p!=7;	CfCheck("x=*p!=7",x,0);
  x=*p<8;	CfCheck("x=*p<8",x,1);
  x=*p>7;	CfCheck("x=*p>7",x,0);
  x=*p<=6;	CfCheck("x=*p<=6",x,0);
  x=*p>=7;	CfCheck("x=*p>=7",x,1);
  x=*p<100000;	CfCheck("x=*p<100000",x,1);
  x=*p==-70000;	CfCheck("x=*p==-70000",x,0);
  x=p[1]==-5;	CfCheck("x=p[1]==-5",x,1);
  x=p[1]<0;	CfCheck("x=p[1]<0",x,1);
  x=p[2]==100000; CfCheck("x=p[2]==100000",x,1);
  x=p[192]==8;	CfCheck("x=p[192]==8",x,1);
  x=p[i]==-5;	CfCheck("x=p[i]==-5",x,1);
  x=(*p==7)+(p[1]==-5)+(p[2]==1);	CfCheck("sum of compares",x,2);
  x=5<*p<8;	CfCheck("x=5<*p<8",x,1);
}

I64 *CrGiveP()
{
  cr_calls++;
  return &cr_a[8];
}

U0 CrStep2()
{//Steps with other expressions around them.
  I64 reg CR_REG *p=&cr_a[8];
  I64 x,i,*v[3];
  I64 *(*fp)();
  F64 f[2];
  U8 *b,**bb=&b;
  CCrS *s=cr_s,**ss=&s;
  for (i=0;i<300;i++) cr_a[i]=100*i;
  cr_a[0]=1;
  x=++p[-1+*cr_a];	CfCheck("++p[-1+*q]",x,801);
  CfCheck("++p[-1+*q], index kept",cr_a[0],1);
  v[0]=&cr_a[3]; v[1]=&cr_a[4]; i=0;
  x=++*v[i++];	CfCheck("++*v[i++]",x,301);
  CfCheck("++*v[i++], i",i,1);
  CfCheck("++*v[i++], v",v[0]==&cr_a[3],TRUE);
  cr_calls=0; fp=&CrGiveP;
  x=++*CrGiveP();	CfCheck("++*f()",x,802);
  CfCheck("++*f(), calls",cr_calls,1);
  x=++*(CrGiveP());	CfCheck("++*(f())",x,803);
  x=++*fp();	CfCheck("++*fp()",x,804);
  CfCheck("++*fp(), fp",fp==&CrGiveP,TRUE);
  b=&cr_a[5]; ++*bb;	CfCheck("++*bb, U8 **",b-&cr_a[5](U8 *),1);
  ++*ss;	CfCheck("++*ss, class **",s==&cr_s[1],TRUE);
  s->next=&cr_a[8]; ++*s->next(I64 *);	CfCheck("++*s->next(I64 *)",cr_a[8],805);
  f[0]=3.0; f[1]=--*f;	CfCheck("x=--*f",ToI64(f[1]*10),20);
  if (--*f==1.0) x=1; else x=0;	CfCheck("if (--*f==1.0)",x,1);
  i=0; if (i && ++*p) x=2;	CfCheck("i && ++*p, skipped",cr_a[8],805);
  x=-++*p;	CfCheck("-++*p",x,-806);
  x=!--*p;	CfCheck("!--*p",x,0);
  x=10 - --*p;	CfCheck("10 - --*p",x,-794);
}

CrCompare;
CrStep2;
CrStep;
CrRead;
CrWrite;
CrClass;

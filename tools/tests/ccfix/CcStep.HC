//CcStep.HC - a cast or "->" directly after ++, --, += or -= must not change how far the pointer
//moves. #included by CcFix.HC, which has CfCheck(). In C, too, an I64 pointer moves by 8 and a
//pointer to a class by the size of the class. Up to Calico C 0.7 many of these moved it by
//the size of what was loaded or cast to, and the one with cs_v[i]+=1 crashed the compiler.

class CCsS
{
  I64 *p;
  I64 **pp;
};

I64 cs_a[16];
I64 *cs_v[4];
I64 *cs_g;

U8 *CsPtr(I64 x)
{//As Runtime.HC's SqPtr.
  return x;
}

U0 CsSay(U8 *what,U8 *now,I64 want)
{//now: where the pointer is; it started at &cs_a[8].
  U8 *base=&cs_a[8];
  I64 moved=now-base;
  CfCheck(what,moved,want);
}

U0 CsRegister()
{//p in a register.
  I64 *p,*q;
  I64 x;
  p=&cs_a[8]; x=*(p++)(I32 *);		CsSay("*(p++)(I32 *)",p,8);
  p=&cs_a[8]; x=*(++p)(I32 *);		CsSay("*(++p)(I32 *)",p,8);
  p=&cs_a[8]; x=*(p--)(I32 *);		CsSay("*(p--)(I32 *)",p,-8);
  p=&cs_a[8]; x=*(--p)(I32 *);		CsSay("*(--p)(I32 *)",p,-8);
  p=&cs_a[8]; x=(p++)(I64);		CsSay("(p++)(I64)",p,8);
  p=&cs_a[8]; x=(p++)(U8 *);		CsSay("(p++)(U8 *)",p,8);
  p=&cs_a[8]; x=*(((p++)))(I32 *);	CsSay("*(((p++)))(I32 *)",p,8);
  p=&cs_a[8]; x=((p++)(I32 *))(U8 *);	CsSay("((p++)(I32 *))(U8 *)",p,8);
  p=&cs_a[8]; x=(p++)(I32 *)[0];	CsSay("(p++)(I32 *)[0]",p,8);
  p=&cs_a[8]; x=*(p+=1)(I32 *);		CsSay("*(p+=1)(I32 *)",p,8);
  p=&cs_a[8]; x=*(p-=1)(I32 *);		CsSay("*(p-=1)(I32 *)",p,-8);
  p=&cs_a[8]; q=&cs_a[9]; x=*(p=q)(I32 *); CsSay("*(p=q)(I32 *)",p,8);
  p=&cs_a[8]; x=*(p++ +0)(I32 *);	CsSay("*(p++ +0)(I32 *)",p,8);
  p=&cs_a[8]; q=p++; x=*q(I32 *);	CsSay("q=p++; *q(I32 *)",p,8);
  p=&cs_a[8]; x=*CsPtr(p++)(I32 *);	CsSay("*CsPtr(p++)(I32 *)",p,8);
  p=&cs_a[8]; x=*CsPtr(++p)(I32 *);	CsSay("*CsPtr(++p)(I32 *)",p,8);
  p=&cs_a[8]; x=*CsPtr(p--)(I32 *);	CsSay("*CsPtr(p--)(I32 *)",p,-8);
  p=&cs_a[8]; x=*CsPtr(--p)(I32 *);	CsSay("*CsPtr(--p)(I32 *)",p,-8);
  p=&cs_a[8]; x=CsPtr(p++)(I32 *)[0];	CsSay("CsPtr(p++)(I32 *)[0]",p,8);
  p=&cs_a[8]; x=*CsPtr(p+=1)(I32 *);	CsSay("*CsPtr(p+=1)(I32 *)",p,8);
  p=&cs_a[8]; x=(p++)[0];		CsSay("(p++)[0], no cast",p,8);
  p=&cs_a[8]; x=*p++;			CsSay("*p++",p,8);
  p=&cs_a[8]; x=(*p++)(I8);		CsSay("(*p++)(I8), a cast of the load",p,8);
  p=&cs_a[8]; x=(*p++)(U8 *);		CsSay("(*p++)(U8 *), right as 8 bytes are loaded",p,8);
  p=&cs_a[8]; x=*(&p[0])(I32 *);	CsSay("*(&p[0])(I32 *)",p,0);
}

U0 CsMemory()
{//p in memory, because its address is taken.
  I64 *p,**taken,x;
  taken=&p;
  p=&cs_a[8]; x=*(p++)(I32 *);		CsSay("memory *(p++)(I32 *)",p,8);
  p=&cs_a[8]; x=*(++p)(I32 *);		CsSay("memory *(++p)(I32 *)",p,8);
  p=&cs_a[8]; x=*(p+=1)(I32 *);		CsSay("memory *(p+=1)(I32 *)",p,8);
  p=&cs_a[8]; x=*CsPtr(p++)(I32 *);	CsSay("memory *CsPtr(p++)(I32 *)",p,8);
  no_warn x;
}

U0 CsOthers()
{//A global, members, array elements, pointer to pointer.
  CCsS s,*ps=&s;
  I64 x,i=1;
  I64 *p,**pp;
  cs_g=&cs_a[8]; x=*(cs_g++)(I32 *);	CsSay("global *(g++)(I32 *)",cs_g,8);
  s.p=&cs_a[8]; x=*(s.p++)(I32 *);	CsSay("*(s.p++)(I32 *)",s.p,8);
  s.p=&cs_a[8]; x=*(ps->p++)(I32 *);	CsSay("*(ps->p++)(I32 *)",s.p,8);
  s.p=&cs_a[8]; x=*(++ps->p)(I32 *);	CsSay("*(++ps->p)(I32 *)",s.p,8);
  s.p=&cs_a[8]; x=*(ps->p+=1)(I32 *);	CsSay("*(ps->p+=1)(I32 *)",s.p,8);
  cs_v[1]=&cs_a[8]; x=*(cs_v[i]++)(I32 *); CsSay("*(v[i]++)(I32 *)",cs_v[1],8);
  cs_v[1]=&cs_a[8]; x=*(cs_v[i]+=1)(I32 *); CsSay("*(v[i]+=1)(I32 *)",cs_v[1],8);
  cs_v[1]=&cs_a[8]; x=*(cs_v[i]-=1)(I32 *); CsSay("*(v[i]-=1)(I32 *)",cs_v[1],-8);
  cs_v[1]=&cs_a[8]; x=*(--cs_v[i])(I32 *); CsSay("*(--v[i])(I32 *)",cs_v[1],-8);
  p=&cs_a[8]; pp=&p; x=*((*pp)++)(I32 *); CsSay("*((*pp)++)(I32 *)",p,8);
  cs_v[1]=&cs_a[8]; pp=&cs_v[1]; x=*(pp++)(I32 **); CsSay("(pp++)(I32 **)",cs_v[1]+(pp-&cs_v[2]),8);
  s.p=&cs_a[8]; x=*CsPtr(ps->p++)(I32 *); CsSay("*CsPtr(ps->p++)(I32 *)",s.p,8);
  cs_v[1]=&cs_a[8]; x=*CsPtr(cs_v[i]++)(I32 *); CsSay("*CsPtr(v[i]++)(I32 *)",cs_v[1],8);
  p=&cs_a[8]; pp=&p; x=*CsPtr((*pp)++)(I32 *); CsSay("*CsPtr((*pp)++)(I32 *)",p,8);
  p=&cs_a[8]; x=(p+1)(I32 *);		CsSay("(p+1)(I32 *), p stays",p,0);
  no_warn x;
}

class CCsR
{//24 bytes.
  I32 a;
  I32 b;
  I64 c[2];
};

CCsR cs_r[4];

U0 CsSayR(U8 *what,CCsR *now,I64 want)
{//now started at &cs_r[2].
  U8 *to=now,*base=&cs_r[2];
  I64 moved=to-base;
  CfCheck(what,moved,want);
}

U0 CsFused()
{//No cast here, or one around the LOAD: the optimizer joins "step, then load" into one
  //instruction, which takes the step from the class that is loaded.
  CCsR *p;
  I64 x;
  p=&cs_r[2]; x=(p++)->a;		CsSayR("(p++)->a, first member",p,24);
  p=&cs_r[2]; x=(p--)->a;		CsSayR("(p--)->a, first member",p,-24);
  p=&cs_r[2]; x=(p++)->b;		CsSayR("(p++)->b, second member",p,24);
  p=&cs_r[2]; x=(p++)->c[0];		CsSayR("(p++)->c[0]",p,24);
  p=&cs_r[2]; (p++)->a=1;		CsSayR("(p++)->a=1",p,24);
  p=&cs_r[2]; (p++)->a+=1;		CsSayR("(p++)->a+=1",p,24);
  p=&cs_r[2]; x=(p++)->a++;		CsSayR("(p++)->a++",p,24);
  p=&cs_r[2]; x=(++p)->a;		CsSayR("(++p)->a",p,24);
  p=&cs_r[2]; x=(p+=1)->a;		CsSayR("(p+=1)->a",p,24);
  p=&cs_r[2]; x=1+(p++)->a;		CsSayR("1+(p++)->a",p,24);
  p=&cs_r[2]; x=((p++)->a)(I64);	CsSayR("((p++)->a)(I64), a cast of the member",p,24);
  no_warn x;
}

class CCsH
{//a pointer with a marked neighbour, to see what an assignment stores.
  CCsR *p;
  I64 guard;
};

CCsR *cs_gr;
I64 cs_gguard;

U0 CsStored(U8 *what,CCsR *p,I64 guard,I64 got)
{//After (p=&cs_r[2])->b : p must be &cs_r[2], the neighbour untouched, b read.
  U8 *to=p,*base=&cs_r[2];
  CfCheck(what,to-base,0);
  CfCheck("  what it read",got,77);
  CfCheck("  its neighbour",guard,0x1234567812345678);
}

U0 CsAssigned()
{//"->" also rewrites the class of an assignment in brackets.
  CCsR *p,*v[3];
  CCsH h,*ph=&h;
  I64 x,i=1;
  CCsR *m,**taken=&m;
  cs_r[2].b=77;
  cs_r[2].c[1]=0x55;
  p=NULL; x=(p=&cs_r[2])->b;		CsStored("(p=q)->b, register",p,0x1234567812345678,x);
  m=NULL; x=(m=&cs_r[2])->b;		CsStored("(p=q)->b, memory",m,0x1234567812345678,x);
  h.p=NULL; h.guard=0x1234567812345678;
  x=(h.p=&cs_r[2])->b;			CsStored("(s.p=q)->b",h.p,h.guard,x);
  h.p=NULL; x=(ph->p=&cs_r[2])->b;	CsStored("(ps->p=q)->b",h.p,h.guard,x);
  cs_gr=NULL; cs_gguard=0x1234567812345678;
  x=(cs_gr=&cs_r[2])->b;		CsStored("(global=q)->b",cs_gr,cs_gguard,x);
  v[2]=0x1234567812345678(CCsR *); v[1]=NULL;
  x=(v[i]=&cs_r[2])->b;			CsStored("(v[i]=q)->b",v[1],v[2],x);
  h.p=NULL; (h.p=&cs_r[2])->c[0]=9;	CsStored("(s.p=q)->c[0]=9",h.p,h.guard,cs_r[2].b);
  no_warn x,taken;
}

U0 CsArrows()
{//"->" and "[]" after a step, and a step through a pointer to pointers.
  CCsR *p,*v[4],**pp;
  I32 *q;
  I64 x,i=1;
  p=&cs_r[2]; x=(++p)->b;		CsSayR("(++p)->b",p,24);
  p=&cs_r[2]; x=(--p)->c[1];		CsSayR("(--p)->c[1]",p,-24);
  p=&cs_r[2]; x=(p+=1)->b;		CsSayR("(p+=1)->b",p,24);
  p=&cs_r[2]; x=(p++)[0].b;		CsSayR("(p++)[0].b",p,24);
  p=&cs_r[2]; x=(p++)[1].b;		CsSayR("(p++)[1].b",p,24);
  p=&cs_r[2]; x=(++p)[0].b;		CsSayR("(++p)[0].b",p,24);
  //"(*p++).b" is refused by the compiler ("Must be address, not value"), so it cannot occur.
  p=&cs_r[2]; q=&p->a; x=*q++;		CsSayR("*q++ of I32, p stays",p,0);
  p=&cs_r[2]; x=CsPtr(p++)(CCsR *)->a;	CsSayR("CsPtr(p++)(CCsR *)->a",p,24);
  p=&cs_r[2]; x=CsPtr(++p)(CCsR *)->b;	CsSayR("CsPtr(++p)(CCsR *)->b",p,24);
  v[1]=&cs_r[2]; v[2]=&cs_r[3]; pp=&v[1]; x=CsPtr(*pp++)(CCsR *)->b;
  CfCheck("CsPtr(*pp++)(CCsR *)->b, pp",pp==&v[2],TRUE);
  v[1]=&cs_r[2]; v[2]=&cs_r[3]; pp=&v[1]; x=(*pp++)->b;
  CfCheck("(*pp++)->b, pp",pp==&v[2],TRUE);
  no_warn x;
}

U0 CsValues()
{//What is read and written, not only how far the pointer goes.
  I64 *p,x,y,n;
  F64 *f,g[4],h;
  I32 *c;
  U8 *b;
  cs_a[7]=0x33333333FFFFFFFD;
  cs_a[8]=0x11111111FFFFFFFE;
  cs_a[9]=0x2222222200000007;
  p=&cs_a[8]; x=*(p++)(I32 *);	CfCheck("reads *(p++)(I32 *)",x,-2);
  y=*(p--)(I32 *);		CfCheck("reads *(p--)(I32 *)",y,7);
  x=*(--p)(I32 *);		CfCheck("reads *(--p)(I32 *)",x,-3);
  x=*(++p)(U8 *);		CfCheck("reads *(++p)(U8 *)",x,0xFE);
  x=*(p+=1)(I16 *);		CfCheck("reads *(p+=1)(I16 *)",x,7);
  p=&cs_a[8]; x=(*p++)(I8);	CfCheck("reads (*p++)(I8)",x,-2);
  p=&cs_a[8]; x=(p++)(I64);	CfCheck("value (p++)(I64)",x==&cs_a[8],TRUE);
  p=&cs_a[8]; x=(++p)(I64);	CfCheck("value (++p)(I64)",x==&cs_a[9],TRUE);
  p=&cs_a[8]; *(p++)(I32 *)=5;	CfCheck("*(p++)(I32 *)=5 moves",p-&cs_a[8],1);
  CfCheck("*(p++)(I32 *)=5 writes",cs_a[8],0x1111111100000005);
  p=&cs_a[8]; *(p++)(I32 *)+=2;	CfCheck("*(p++)(I32 *)+=2 moves",p-&cs_a[8],1);
  CfCheck("*(p++)(I32 *)+=2 writes",cs_a[8],0x1111111100000007);
  p=&cs_a[8]; *(p++)(U8 *)=9;	CfCheck("*(p++)(U8 *)=9 writes",cs_a[8],0x1111111100000009);
  cs_a[8]=0; b=&cs_a[8]; *(b++)(I64 *)=-1; CfCheck("*(b++)(I64 *)=-1 moves",b-&cs_a[8](U8 *),1);
  CfCheck("*(b++)(I64 *)=-1 writes",cs_a[8],-1);
  g[0]=1.5; g[1]=2.5; g[2]=3.5;
  f=g; h=*(f++)(F64 *)+*(f++);	CfCheck("F64 *(f++)(F64 *)",h==4.0 && f==&g[2],TRUE);
  f=g; x=*(f++)(I64 *);		CfCheck("bits of an F64",x,0x3FF8000000000000);
  CfCheck("bits of an F64 moves",f==&g[1],TRUE);
  p=g; h=*(p++)(F64 *);		CfCheck("F64 through an I64 pointer",h==1.5 && p==&g[1](I64 *),TRUE);
  n=300; x=(n++)(U8);		CfCheck("(n++)(U8), a number: n",n,301);
  n=300; x=(++n)(U8 *);		CfCheck("(++n)(U8 *), a number: n",n,301);
  n=300; x=(n+=5)(I64);		CfCheck("(n+=5)(I64), a number: n",n,305);
  CfCheck("(n+=5)(I64), a number: value",x,305);
  p=&cs_a[8]; n=4; c=(p+n)(I32 *); CfCheck("(p+n)(I32 *)",c-p(I32 *),8);
  p=&cs_a[8]; n=0;
  while (*(p++)(I32 *)!=7 && n<4) {
    n++;
    cs_a[9]=7;
  }
  CfCheck("in a condition",p-&cs_a[8],2);
}

//--- += on a pointer in an array, without a cast: crashed the compiler too.
I64 csy_a[16];
I64 *csy_v[4];
U8 *csy_b[4];
class CCsY {I32 a,b; I64 c[2];};
CCsY csy_r[4],*csy_q[4];
class CCsZ {I64 z; I64 *m[3]; CCsY *n;};
CCsZ csy_z[3];
U0 CsAddTo(){
  I64 i=1,*l[3],**pp;
  CCsZ *z=csy_z;
  csy_v[1]=&csy_a[8]; csy_v[i]+=1; CfCheck("global v[i]+=1",csy_v[1](U8 *)-&csy_a[8](U8 *),8);
  csy_v[1]=&csy_a[8]; csy_v[1]+=1; CfCheck("global v[1]+=1",csy_v[1](U8 *)-&csy_a[8](U8 *),8);
  csy_v[1]=&csy_a[8]; csy_v[i]-=2; CfCheck("global v[i]-=2",csy_v[1](U8 *)-&csy_a[8](U8 *),-16);
  csy_v[1]=&csy_a[8]; csy_v[i]+=i; CfCheck("global v[i]+=i",csy_v[1](U8 *)-&csy_a[8](U8 *),8);
  l[1]=&csy_a[8]; l[i]+=1; CfCheck("local l[i]+=1",l[1](U8 *)-&csy_a[8](U8 *),8);
  csy_b[1]=&csy_a[8]; csy_b[i]+=3; CfCheck("U8 b[i]+=3",csy_b[1]-&csy_a[8](U8 *),3);
  csy_q[1]=&csy_r[1]; csy_q[i]+=1; CfCheck("class q[i]+=1",csy_q[1](U8 *)-&csy_r[1](U8 *),24);
  csy_q[1]=&csy_r[1]; csy_q[i]++; CfCheck("class q[i]++",csy_q[1](U8 *)-&csy_r[1](U8 *),24);
  csy_v[1]=&csy_a[8]; pp=csy_v; pp[i]+=1; CfCheck("pp[i]+=1",csy_v[1](U8 *)-&csy_a[8](U8 *),8);
  csy_v[1]=&csy_a[8]; *(pp+i)+=1; CfCheck("*(pp+i)+=1",csy_v[1](U8 *)-&csy_a[8](U8 *),8);
  z[1].m[2]=&csy_a[8]; z[i].m[i+1]+=1; CfCheck("z[i].m[i+1]+=1",z[1].m[2](U8 *)-&csy_a[8](U8 *),8);
  z[1].n=&csy_r[1]; z[i].n+=1; CfCheck("z[i].n+=1",z[1].n(U8 *)-&csy_r[1](U8 *),24);
  csy_v[1]=&csy_a[8]; pp=csy_v[i]+=1; CfCheck("x=v[i]+=1, value",pp==&csy_a[9],TRUE);
  z++; z->n=&csy_r[1]; z->n+=1; CfCheck("z->n+=1",z->n(U8 *)-&csy_r[1](U8 *),24);
}

CsRegister;
CsMemory;
CsOthers;
CsFused;
CsAssigned;
CsArrows;
CsValues;
CsAddTo;

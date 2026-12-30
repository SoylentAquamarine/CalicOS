//CastStep.HC - how far does a pointer really move when a postfix cast stands directly around
//a step or an assignment? (docs/SQLITE-CALICO-C.md section 3, "A cast around a step".)
//The cast puts its class on the LAST instruction of what it follows; ++ and -- take their
//step from that class. So the converter never writes such a shape, and this test keeps the
//measurements. Run:  tools/tests/sqlite/vm.sh run cast BASE tools/tests/sqlite/CastStep.HC
//"->" does the same as a cast, and a load through p++ takes the step from what is loaded.
//Each line: the shape, the bytes moved. C moves an I64 pointer by 8 for every ++.
//A line that ends in "WRONG" differs from C; the SAFE lines are what the converter writes,
//and they must all be right: the job fails (ERROR) if one isn't.

class CCsS
{
  I64 *p;
  I64 **pp;
};

I64 cs_a[16];
I64 *cs_v[4];
I64 *cs_g;
I64 cs_bad,cs_wrong;

U8 *CsPtr(I64 x)
{//As Runtime.HC's SqPtr.
  return x;
}

U0 CsSay(U8 *what,U8 *now,I64 want,I64 safe)
{//now: where the pointer is; it started at &cs_a[8].
  U8 *base=&cs_a[8];
  I64 moved=now-base;
  "%s|%d",what,moved;
  if (moved!=want) {
    cs_wrong++;
    "|WRONG";
    if (safe) {
      cs_bad++;
      " ERROR";
    }
  }
  "\n";
}

U0 CsRegister()
{//p in a register.
  I64 *p,*q;
  I64 x;
  p=&cs_a[8]; x=*(p++)(I32 *);		CsSay("*(p++)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(++p)(I32 *);		CsSay("*(++p)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(p--)(I32 *);		CsSay("*(p--)(I32 *)",p,-8,0);
  p=&cs_a[8]; x=*(--p)(I32 *);		CsSay("*(--p)(I32 *)",p,-8,0);
  p=&cs_a[8]; x=(p++)(I64);		CsSay("(p++)(I64)",p,8,0);
  p=&cs_a[8]; x=(p++)(U8 *);		CsSay("(p++)(U8 *)",p,8,0);
  p=&cs_a[8]; x=*(((p++)))(I32 *);	CsSay("*(((p++)))(I32 *)",p,8,0);
  p=&cs_a[8]; x=((p++)(I32 *))(U8 *);	CsSay("((p++)(I32 *))(U8 *)",p,8,0);
  p=&cs_a[8]; x=(p++)(I32 *)[0];	CsSay("(p++)(I32 *)[0]",p,8,0);
  p=&cs_a[8]; x=*(p+=1)(I32 *);		CsSay("*(p+=1)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(p-=1)(I32 *);		CsSay("*(p-=1)(I32 *)",p,-8,0);
  p=&cs_a[8]; q=&cs_a[9]; x=*(p=q)(I32 *); CsSay("*(p=q)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(p++ +0)(I32 *);	CsSay("*(p++ +0)(I32 *)",p,8,0);
  p=&cs_a[8]; q=p++; x=*q(I32 *);	CsSay("SAFE q=p++; *q(I32 *)",p,8,1);
  p=&cs_a[8]; x=*CsPtr(p++)(I32 *);	CsSay("SAFE *CsPtr(p++)(I32 *)",p,8,1);
  p=&cs_a[8]; x=*CsPtr(++p)(I32 *);	CsSay("SAFE *CsPtr(++p)(I32 *)",p,8,1);
  p=&cs_a[8]; x=*CsPtr(p--)(I32 *);	CsSay("SAFE *CsPtr(p--)(I32 *)",p,-8,1);
  p=&cs_a[8]; x=*CsPtr(--p)(I32 *);	CsSay("SAFE *CsPtr(--p)(I32 *)",p,-8,1);
  p=&cs_a[8]; x=CsPtr(p++)(I32 *)[0];	CsSay("SAFE CsPtr(p++)(I32 *)[0]",p,8,1);
  p=&cs_a[8]; x=*CsPtr(p+=1)(I32 *);	CsSay("SAFE *CsPtr(p+=1)(I32 *)",p,8,1);
  p=&cs_a[8]; x=(p++)[0];		CsSay("SAFE (p++)[0], no cast",p,8,1);
  p=&cs_a[8]; x=*p++;			CsSay("SAFE *p++",p,8,1);
  p=&cs_a[8]; x=(*p++)(I8);		CsSay("(*p++)(I8), a cast of the load",p,8,0);
  p=&cs_a[8]; x=(*p++)(U8 *);		CsSay("(*p++)(U8 *), right as 8 bytes are loaded",p,8,0);
  p=&cs_a[8]; x=*(&p[0])(I32 *);	CsSay("SAFE *(&p[0])(I32 *)",p,0,1);
}

U0 CsMemory()
{//p in memory, because its address is taken.
  I64 *p,**taken,x;
  taken=&p;
  p=&cs_a[8]; x=*(p++)(I32 *);		CsSay("memory *(p++)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(++p)(I32 *);		CsSay("memory *(++p)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*(p+=1)(I32 *);		CsSay("memory *(p+=1)(I32 *)",p,8,0);
  p=&cs_a[8]; x=*CsPtr(p++)(I32 *);	CsSay("SAFE memory *CsPtr(p++)(I32 *)",p,8,1);
  no_warn x;
}

U0 CsOthers()
{//A global, members, array elements, pointer to pointer.
  CCsS s,*ps=&s;
  I64 x,i=1;
  I64 *p,**pp;
  cs_g=&cs_a[8]; x=*(cs_g++)(I32 *);	CsSay("global *(g++)(I32 *)",cs_g,8,0);
  s.p=&cs_a[8]; x=*(s.p++)(I32 *);	CsSay("*(s.p++)(I32 *)",s.p,8,0);
  s.p=&cs_a[8]; x=*(ps->p++)(I32 *);	CsSay("*(ps->p++)(I32 *)",s.p,8,0);
  s.p=&cs_a[8]; x=*(++ps->p)(I32 *);	CsSay("*(++ps->p)(I32 *)",s.p,8,0);
  s.p=&cs_a[8]; x=*(ps->p+=1)(I32 *);	CsSay("*(ps->p+=1)(I32 *)",s.p,8,0);
  cs_v[1]=&cs_a[8]; x=*(cs_v[i]++)(I32 *); CsSay("*(v[i]++)(I32 *)",cs_v[1],8,0);
  //Not here: *(cs_v[i]+=1)(I32 *) crashes the COMPILER (General Protection in OptClassFwd).
  p=&cs_a[8]; pp=&p; x=*((*pp)++)(I32 *); CsSay("*((*pp)++)(I32 *)",p,8,0);
  cs_v[1]=&cs_a[8]; pp=&cs_v[1]; x=*(pp++)(I32 **); CsSay("(pp++)(I32 **)",cs_v[1]+(pp-&cs_v[2]),8,0);
  s.p=&cs_a[8]; x=*CsPtr(ps->p++)(I32 *); CsSay("SAFE *CsPtr(ps->p++)(I32 *)",s.p,8,1);
  cs_v[1]=&cs_a[8]; x=*CsPtr(cs_v[i]++)(I32 *); CsSay("SAFE *CsPtr(v[i]++)(I32 *)",cs_v[1],8,1);
  p=&cs_a[8]; pp=&p; x=*CsPtr((*pp)++)(I32 *); CsSay("SAFE *CsPtr((*pp)++)(I32 *)",p,8,1);
  p=&cs_a[8]; x=(p+1)(I32 *);		CsSay("SAFE (p+1)(I32 *), p stays",p,0,1);
  no_warn x;
}

class CCsR
{//24 bytes.
  I32 a;
  I32 b;
  I64 c[2];
};

CCsR cs_r[4];

U0 CsSayR(U8 *what,CCsR *now,I64 want,I64 safe)
{//now started at &cs_r[2].
  U8 *to=now,*base=&cs_r[2];
  I64 moved=to-base;
  "%s|%d",what,moved;
  if (moved!=want) {
    cs_wrong++;
    "|WRONG";
    if (safe) {
      cs_bad++;
      " ERROR";
    }
  }
  "\n";
}

U0 CsFused()
{//No cast here, or one around the LOAD: the optimizer joins "step, then load" into one
  //instruction, which takes the step from the class that is loaded.
  CCsR *p;
  I64 x;
  p=&cs_r[2]; x=(p++)->a;		CsSayR("(p++)->a, first member",p,24,0);
  p=&cs_r[2]; x=(p--)->a;		CsSayR("(p--)->a, first member",p,-24,0);
  p=&cs_r[2]; x=(p++)->b;		CsSayR("(p++)->b, second member",p,24,0);
  p=&cs_r[2]; x=(p++)->c[0];		CsSayR("(p++)->c[0]",p,24,0);
  p=&cs_r[2]; (p++)->a=1;		CsSayR("(p++)->a=1",p,24,0);
  p=&cs_r[2]; (p++)->a+=1;		CsSayR("(p++)->a+=1",p,24,0);
  p=&cs_r[2]; x=(p++)->a++;		CsSayR("(p++)->a++",p,24,0);
  p=&cs_r[2]; x=(++p)->a;		CsSayR("(++p)->a",p,24,0);
  p=&cs_r[2]; x=(p+=1)->a;		CsSayR("(p+=1)->a",p,24,0);
  p=&cs_r[2]; x=1+(p++)->a;		CsSayR("1+(p++)->a",p,24,0);
  p=&cs_r[2]; x=((p++)->a)(I64);	CsSayR("((p++)->a)(I64), a cast of the member",p,24,0);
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
  "SAFE %s|%d",what,to-base;
  if (p!=&cs_r[2] || guard!=0x1234567812345678 || got!=77) {
    cs_bad++;
    "|WRONG ERROR guard %X got %d",guard,got;
  }
  "\n";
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
  p=&cs_r[2]; x=(++p)->b;		CsSayR("(++p)->b",p,24,0);
  p=&cs_r[2]; x=(--p)->c[1];		CsSayR("(--p)->c[1]",p,-24,0);
  p=&cs_r[2]; x=(p+=1)->b;		CsSayR("(p+=1)->b",p,24,0);
  p=&cs_r[2]; x=(p++)[0].b;		CsSayR("(p++)[0].b",p,24,0);
  p=&cs_r[2]; x=(p++)[1].b;		CsSayR("(p++)[1].b",p,24,0);
  p=&cs_r[2]; x=(++p)[0].b;		CsSayR("(++p)[0].b",p,24,0);
  //"(*p++).b" is refused by the compiler ("Must be address, not value"), so it cannot occur.
  p=&cs_r[2]; q=&p->a; x=*q++;		CsSayR("SAFE *q++ of I32, p stays",p,0,1);
  p=&cs_r[2]; x=CsPtr(p++)(CCsR *)->a;	CsSayR("SAFE CsPtr(p++)(CCsR *)->a",p,24,1);
  p=&cs_r[2]; x=CsPtr(++p)(CCsR *)->b;	CsSayR("SAFE CsPtr(++p)(CCsR *)->b",p,24,1);
  v[1]=&cs_r[2]; v[2]=&cs_r[3]; pp=&v[1]; x=CsPtr(*pp++)(CCsR *)->b;
  "SAFE CsPtr(*pp++)(CCsR *)->b, pp|%d",pp-&v[1](CCsR **);
  if (pp!=&v[2]) {
    "|WRONG ERROR";
    cs_bad++;
  }
  "\n";
  v[1]=&cs_r[2]; v[2]=&cs_r[3]; pp=&v[1]; x=(*pp++)->b;
  "(*pp++)->b, pp|%d",pp-&v[1](CCsR **);
  if (pp!=&v[2]) {
    "|WRONG";
    cs_wrong++;
  }
  "\n";
  no_warn x;
}

U0 CsValues()
{//What is read, not only how far: the step's old or new place, 4 bytes, sign extended.
  I64 *p,x,y,n=4;
  I32 *c;
  p=&cs_a[8];
  cs_a[8]=0x11111111FFFFFFFE;
  cs_a[9]=0x2222222200000007;
  x=*CsPtr(p++)(I32 *);
  y=*CsPtr(p++)(I32 *);
  "SAFE values|%d %d",x,y;
  if (x!=-2 || y!=7)
    "|WRONG ERROR", cs_bad++;
  "\n";
  c=(p+n)(I32 *);	//scaled by the old class, I64
  "(p+n)(I32 *) adds|%d\n",c-p(I32 *);
}

CsRegister;
CsMemory;
CsOthers;
CsFused;
CsAssigned;
CsArrows;
CsValues;
"shapes that differ from C: %d, wrong SAFE shapes: %d\n",cs_wrong,cs_bad;

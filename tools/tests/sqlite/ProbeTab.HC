//ProbeTab.HC - tables with strings and function addresses, the shape SQLite's tables have.
//Probe.HC compiles it in memory; ProbeTabA.HC compiles it to a file with Cmp. PT(x) can't be
//a macro, so the names get their Pt or Pta prefix from PROBE_AOT blocks.

#ifdef PROBE_AOT
#define PtOne	PtaOne
#define PtLate	PtaLate
#define PtRun	PtaRun
#define PtQ	PtaQ
#define PtStatic PtaStatic
#define PtAddrOne PtaAddrOne
#define PtAddrLate PtaAddrLate
#define PtFn	PtaFn
#define PtAddrTarget PtaAddrTarget
#define PtAddrU16 PtaAddrU16
#define PtStaticFn PtaStaticFn
#define PtAddrCheck PtaAddrCheck
#define pt_target pta_target
#define pt_ptr	pta_ptr
#define CPtDef	CPtaDef
#define CPtCfg	CPtaCfg
#define pt_def	pta_def
#define pt_u16	pta_u16
#define pt_i8	pta_i8
#define pt_names pta_names
#define pt_grid	pta_grid
#define pt_cfg	pta_cfg
#define pt_str	pta_str
#define pt_auto	pta_auto
#define pt_bad	pta_bad
#define pt_big	pta_big
#define PT_BIG_N PTA_BIG_N
#endif

I64 pt_bad=0;

I64 PtOne(I64 x) {return x+1;}
//Every function a table holds must be compiled before the table (see Probe.HC 7.x, 13).
I64 PtLate(I64 x) {return x*2;}

class CPtDef
{
  U8 *zName;
  I64 (*x)(I64 a);
  I32 n;
  U8 flags;
  U16 op;
};

CPtDef pt_def[3]={
  {"one",&PtOne,-1,3,500},
  {"late",&PtLate,2,4,600},
  {"none",NULL,3,5,700}
};

U16 pt_u16[6]={0,1,0xFFFF,2566,7,8};
I8 pt_i8[4]={-1,127,-128,0};
U8 *pt_names[4]={"a","bb","c$$c",NULL};
U8 pt_grid[3][4]={{1,2,3,4},{5,6,7,8},{9,10,11,12}};
U8 *pt_str="x$$y" "z";
I16 pt_auto[3]={-5,6,-7};	//"pt_auto[]" is refused (see 7.34)

I64 pt_target=5;
U8 *pt_ptr[3]={&pt_target,pt_u16,&pt_u16[0]};

class CPtCfg
{
  I32 a;
  I32 b[2];
  CPtDef d;
  I64 (*f)(I64 a);
  F64 r;
};

CPtCfg pt_cfg={1,{2,3},{"in",&PtOne,9,1,2},&PtLate,2.5};

#include "C:/Temp/ProbeBig.HC"

U0 PtQ(U8 *out,U8 *tag,I64 n,U8 *what,I64 want,I64 got)
{
  if (want==got)
    CatPrint(out,"%s.%d OK   %s: %d\n",tag,n,what,got);
  else {
    pt_bad++;
    CatPrint(out,"%s.%d DIFF %s: want %d, got %d\n",tag,n,what,want,got);
  }
}

U8 *PtAddrOne() {U8 *p=&PtOne; return p;}
U8 *PtAddrLate() {U8 *p=&PtLate; return p;}

U8 *PtAddrTarget() {U8 *p=&pt_target; return p;}
U8 *PtAddrU16() {U8 *p=pt_u16; return p;}

U8 *PtStaticFn()
{
  static U8 *a[1]={&PtOne};
  return a[0];
}

U0 PtAddrCheck(U8 *out,U8 *tag,I64 n,U8 *what,U8 *held,U8 *real)
{
  if (held==real)
    CatPrint(out,"%s.%d OK   %s\n",tag,n,what);
  else {
    pt_bad++;
    CatPrint(out,"%s.%d DIFF %s: it is at %X, the table holds %X\n",tag,n,what,real,held);
  }
}

U0 PtFn(U8 *out,U8 *tag,I64 n,U8 *what,U8 *held,U8 *real,I64 arg,I64 want)
{//Call through a table's address only if it is the function's: a wrong one hangs the system.
  I64 (*f)(I64 a);
  if (held==real) {
    f=held;
    PtQ(out,tag,n,what,want,f(arg));
  } else {
    pt_bad++;
    CatPrint(out,"%s.%d DIFF %s: the function is at %X, the table holds %X\n",tag,n,what,real,held);
  }
}

I64 PtStatic(I64 i)
{
  static U16 aCost[4]={10,20,30,40};
  static U8 *azMode[2]={"delete","wal"};
  static I64 calls=0;
  calls++;
  return aCost[i]+StrLen(azMode[i&1])*100+calls*10000;
}

I64 PtRun(U8 *out,U8 *tag)
{
  I64 i,s=0;
  PtQ(out,tag,1,"string in a table",3,StrLen(pt_def[0].zName));
  PtFn(out,tag,2,"function address in a table",pt_def[0].x,PtAddrOne,7,8);
    PtFn(out,tag,3,"address of a second function in a table",pt_def[1].x,PtAddrLate,7,14);
  PtQ(out,tag,4,"I32 -1 in a table",-1,pt_def[0].n);
  PtQ(out,tag,5,"U16 after U8",600,pt_def[1].op);
  PtQ(out,tag,6,"NULL entry",TRUE,!pt_def[2].x);
  PtQ(out,tag,7,"U16 table",0xFFFF,pt_u16[2]);
  PtQ(out,tag,8,"I8 table",-129,pt_i8[0]+pt_i8[2]);
  PtQ(out,tag,9,"U8 * table",3,StrLen(pt_names[2]));
  PtQ(out,tag,10,"2D table",7,pt_grid[1][2]);
  PtQ(out,tag,11,"string variable, $$ and joined",4,StrLen(pt_str));
  PtQ(out,tag,12,"negative values",-7,pt_auto[2]);
  PtQ(out,tag,13,"nested class initialiser, array",5,pt_cfg.b[0]+pt_cfg.b[1]);
  PtQ(out,tag,14,"nested class initialiser, inner",3,StrLen(pt_cfg.d.zName)+1);
  PtFn(out,tag,15,"nested function address",pt_cfg.d.x,PtAddrOne,9,10);
  PtFn(out,tag,16,"function address in a single class",pt_cfg.f,PtAddrLate,9,18);
  PtQ(out,tag,17,"F64 in a table",TRUE,pt_cfg.r==2.5);
  PtQ(out,tag,18,"static table in a function",10320,PtStatic(1));
  PtQ(out,tag,19,"static local keeps its value",20610,PtStatic(0));
  for (i=0;i<PT_BIG_N;i++)
    s+=pt_big[i];
  PtQ(out,tag,20,"2566-entry table, sum",PT_BIG_SUM,s);
  PtAddrCheck(out,tag,22,"address of a global variable in a table",pt_ptr[0],PtAddrTarget);
  PtAddrCheck(out,tag,23,"name of a global array in a table",pt_ptr[1],PtAddrU16);
  PtAddrCheck(out,tag,25,"&array[0] of a global in a table",pt_ptr[2],PtAddrU16);
  PtAddrCheck(out,tag,24,"function address in a static table in a function",PtStaticFn,PtAddrOne);
  //The way that works in both: fill the table in at run time.
  pt_def[0].x=&PtOne;
  PtQ(out,tag,21,"address stored at run time",8,pt_def[0].x(7));
  return pt_bad;
}
;;

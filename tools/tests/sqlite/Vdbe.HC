//Vdbe.HC - step 12, the engine (vdbe.py): a loader for instruction lists and the calls around
//them. A script, one command a line, each answered with a line (a few with several). vdbe.py
//runs the same script on the original, and the two answers must be the same.
//
//A program is built as the original's code generator builds one: sqlite3VdbeCreate, one
//sqlite3VdbeAddOp3 for each instruction (address 0 is OP_Init), its P4 set the way the code
//generator does it, then sqlite3VdbeMakeReady. So the engine gets nothing it wouldn't get from
//the parser, which does not take part.
//
//vdbe.py's Engine class does the same thing for the yardstick. Keep the two in step.

I64 sq_opc[256];		//executions of each opcode: the job puts a count into vdbe.HC

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"
#include "C:/Temp/VfsShim"

#define VD_DB	4		//connections
#define VD_ST	24		//statements
#define VD_MEM	16		//single memory cells
#define VD_BUF	0x40000		//the largest text or blob of a command
#define VD_PAD	4096		//zeros round a record that may be damaged

class CVdDb
{
  Bool gone;		//closed: sqlite3_close(_v2) said OK
  Csqlite3 *db;
  I64 hook_ret;			//what the commit hook answers
};

class CVdSt
{
  CParse *parse;
  CVdbe *v;
  I64 db;
  Bool ready;
};

CVdDb vd[VD_DB];
CVdSt vs[VD_ST];
CMem *vm_cell[VD_MEM];
U8 *vd_a,*vd_b,*vd_c;		//buffers for the bytes of a command
U8 vd_word[256];
I64 vd_agg_final;

U8 *VdHex(U8 *out,I64 *len)
{//The next word, pairs of hex digits, into out, with a 0 behind. "-" is nothing.
  I64 n=0,a,b;
  while (*t_in==' ')
    t_in++;
  if (*t_in=='-')
    t_in++;
  while (*t_in>' ' && t_in[1]>' ') {
    a=t_in[0]-'0';
    b=t_in[1]-'0';
    if (a>9)
      a-='A'-'0'-10;
    if (b>9)
      b-='A'-'0'-10;
    out[n++]=a*16+b;
    t_in+=2;
  }
  out[n]=0;
  *len=n;
  return out;
}

U8 *VdName()
{//The next word as a name.
  if (!TWord(vd_word))
    vd_word[0]=0;
  return vd_word;
}

F64 VdF(I64 bits)
{
  F64 *p=&bits;
  return *p;
}

I64 VdBits(F64 f)
{
  I64 *p=&f;
  return *p;
}

U0 TOutBytes(U8 *p,I64 n)
{//Bytes as hex, or their length and hash when there are many.
  I64 i;
  if (!p) {
    TOut("null");
    return;
  }
  if (n>48) {
    TOut("#%d:%X",n,THash(p,n));
    return;
  }
  for (i=0;i<n;i++)
    TOut("%02X",p[i]);
}

U0 TOutText(U8 *s)
{//A message on one line.
  U8 buf[200];
  I64 i=0;
  if (!s) {
    TOut("null");
    return;
  }
  while (s[i] && i<198) {
    buf[i]=s[i];
    if (buf[i]=='\n' || buf[i]=='\r')
      buf[i]='|';
    i++;
  }
  buf[i]=0;
  TOut("%s",buf);
}

//---- one memory cell

U0 VdMemOut(CMem *m)
{//Flags and value as they are, without any conversion.
  I64 f=m->flags,n;
  U8 *z;
  if (f==MEM_Undefined) {
    TOut(" U");
    return;
  }
  if (f&MEM_Agg) {
    TOut(" agg");
    return;
  }
  if (f&MEM_Blob && f&MEM_Dyn) {	//a row set, a frame: the sizes differ between the two
    TOut(" obj");
    return;
  }
  TOut(" %X",f);
  if (f&(MEM_Int|MEM_IntReal))
    TOut(":i%d",m->u.i);
  if (f&MEM_Real)
    TOut(":r%X",VdBits(m->u.r));
  if (f&(MEM_Str|MEM_Blob)) {
    n=m->n;
    z=m->z;
    TOut(":e%d:%d:",m->enc,n);
    TOutBytes(z,n);
    if (f&MEM_Zero)
      TOut("+%d",m->u.nZero);
  }
  if (f&MEM_Subtype)
    TOut(":s%d",m->eSubtype);
}

U0 VdValue(CMem *v)
{//A value through the public functions, in the order that converts nothing.
  I64 t=sqlite3_value_type(v);
  U8 *z;
  if (t==SQLITE_INTEGER)
    TOut("i%d",sqlite3_value_int64(v));
  else if (t==SQLITE_FLOAT)
    TOut("f%X",VdBits(sqlite3_value_double(v)));
  else if (t==SQLITE_TEXT) {
    z=sqlite3_value_text(v);
    TOut("t");
    TOutBytes(z,sqlite3_value_bytes(v));
  } else if (t==SQLITE_BLOB) {
    z=sqlite3_value_blob(v);
    TOut("b");
    TOutBytes(z,sqlite3_value_bytes(v));
    if (!z)
      TOut(":%d",sqlite3_value_bytes(v));
  } else
    TOut("n");
}

U0 VdCol(CVdbe *s,I64 i)
{
  I64 t=sqlite3_column_type(s,i);
  U8 *z;
  if (t==SQLITE_INTEGER)
    TOut(" i%d",sqlite3_column_int64(s,i));
  else if (t==SQLITE_FLOAT)
    TOut(" f%X",VdBits(sqlite3_column_double(s,i)));
  else if (t==SQLITE_TEXT) {
    z=sqlite3_column_text(s,i);
    TOut(" t");
    TOutBytes(z,sqlite3_column_bytes(s,i));
  } else if (t==SQLITE_BLOB) {
    z=sqlite3_column_blob(s,i);
    TOut(" b");
    TOutBytes(z,sqlite3_column_bytes(s,i));
  } else
    TOut(" n");
}

//---- functions of our own, to reach the calls a function can make

U0 VdfValue(Csqlite3_context *ctx,I32 argc,CMem **argv)
{//tv(code,x): one accessor of x, then what x has become.
  I64 code=sqlite3_value_int(argv[0]),t;
  CMem *x=argv[argc-1],*d;
  U8 *z,*start=t_end,*res;
  if (code==0)
    TOut("%d",sqlite3_value_int(x));
  else if (code==1)
    TOut("%d",sqlite3_value_int64(x));
  else if (code==2)
    TOut("%X",VdBits(sqlite3_value_double(x)));
  else if (code==3) {
    z=sqlite3_value_text(x);
    TOutBytes(z,sqlite3_value_bytes(x));
  } else if (code==4) {
    z=sqlite3_value_blob(x);
    TOutBytes(z,sqlite3_value_bytes(x));
  } else if (code==5)
    TOut("%d",sqlite3_value_bytes(x));
  else if (code==6) {
    t=sqlite3_value_numeric_type(x);
    TOut("%d",t);
  } else if (code==7)
    TOut("%d",sqlite3_value_subtype(x));
  else if (code==8) {
    d=sqlite3_value_dup(x);
    VdValue(d);
    sqlite3_value_free(d);
  } else if (code==9)
    TOut("%d %d %d",sqlite3_value_frombind(x),sqlite3_value_nochange(x),
	  sqlite3_value_encoding(x));
  else
    TOut("?");
  TOut("/%d",sqlite3_value_type(x));
  //the line so far becomes the function's result
  res=sqlite3_mprintf("%s",start);
  t_end=start;
  *t_end=0;
  sqlite3_result_text(ctx,res,-1,SQLITE_TRANSIENT);
  sqlite3_free(res);
}

U0 VdfAuxFree(U8 *p)
{
  sqlite3_free(p);
}

U0 VdfResult(Csqlite3_context *ctx,I32 argc,CMem **argv)
{//rs(code,x): one way of giving a result.
  I64 code=sqlite3_value_int(argv[0]),n;
  CMem *x=argv[argc-1];
  U8 *z,*aux;
  Csqlite3 *db;
  if (code==0)
    sqlite3_result_null(ctx);
  else if (code==1)
    sqlite3_result_int(ctx,sqlite3_value_int(x));
  else if (code==2)
    sqlite3_result_int64(ctx,sqlite3_value_int64(x));
  else if (code==3)
    sqlite3_result_double(ctx,sqlite3_value_double(x));
  else if (code==4) {
    z=sqlite3_value_text(x);
    sqlite3_result_text(ctx,z,sqlite3_value_bytes(x),SQLITE_TRANSIENT);
  } else if (code==5) {
    z=sqlite3_value_blob(x);
    sqlite3_result_blob(ctx,z,sqlite3_value_bytes(x),SQLITE_TRANSIENT);
  } else if (code==6)
    sqlite3_result_zeroblob(ctx,sqlite3_value_int(x));
  else if (code==7) {
    n=sqlite3_value_int64(x);
    if (sqlite3_result_zeroblob64(ctx,n))
      sqlite3_result_error_toobig(ctx);
  } else if (code==8)
    sqlite3_result_error(ctx,"boom",-1);
  else if (code==9) {
    sqlite3_result_error(ctx,"code",-1);
    sqlite3_result_error_code(ctx,sqlite3_value_int(x));
  } else if (code==10)
    sqlite3_result_error_toobig(ctx);
  else if (code==11)
    sqlite3_result_error_nomem(ctx);
  else if (code==12)
    sqlite3_result_value(ctx,x);
  else if (code==13) {
    sqlite3_result_int(ctx,5);
    sqlite3_result_subtype(ctx,sqlite3_value_int(x));
  } else if (code==14) {
    z=sqlite3_value_text(x);
    sqlite3_result_text64(ctx,z,sqlite3_value_bytes(x),SQLITE_TRANSIENT,SQLITE_UTF8);
  } else if (code==15) {
    z=sqlite3_value_blob(x);
    sqlite3_result_blob64(ctx,z,sqlite3_value_bytes(x),SQLITE_TRANSIENT);
  } else if (code==16)
    sqlite3_result_text(ctx,"static text",6,SQLITE_STATIC);
  else if (code==17) {
    aux=sqlite3_get_auxdata(ctx,1);
    if (aux) {
      z=sqlite3_mprintf("aux:%s",aux);
      sqlite3_result_text(ctx,z,-1,SQLITE_TRANSIENT);
      sqlite3_free(z);
    } else {
      z=sqlite3_mprintf("%s",sqlite3_value_text(x));
      sqlite3_set_auxdata(ctx,1,z,&VdfAuxFree);
      sqlite3_result_text(ctx,"new",-1,SQLITE_STATIC);
    }
  } else if (code==18) {
    db=sqlite3_context_db_handle(ctx);
    sqlite3_interrupt(db);
    sqlite3_result_int(ctx,sqlite3_is_interrupted(db));
  } else if (code==19) {
    aux=sqlite3_user_data(ctx);
    sqlite3_result_int64(ctx,aux);
  } else
    sqlite3_result_int(ctx,-1);
}

U0 VdfStep(Csqlite3_context *ctx,I32 argc,CMem **argv)
{//ag(x) and aw(x): rows counted, their integers added.
  I64 *a=sqlite3_aggregate_context(ctx,16);
  if (!a)
    return;
  if (argc && sqlite3_value_type(argv[0])==SQLITE_TEXT &&
	!StrCmp(sqlite3_value_text(argv[0]),"err")) {
    sqlite3_result_error(ctx,"step refused",-1);
    return;
  }
  a[0]++;
  if (argc)
    a[1]+=sqlite3_value_int64(argv[0]);
}

U0 VdfInverse(Csqlite3_context *ctx,I32 argc,CMem **argv)
{
  I64 *a=sqlite3_aggregate_context(ctx,16);
  if (!a)
    return;
  a[0]--;
  if (argc)
    a[1]-=sqlite3_value_int64(argv[0]);
}

U0 VdfValueNow(Csqlite3_context *ctx)
{
  I64 *a=sqlite3_aggregate_context(ctx,0);
  if (a)
    sqlite3_result_int64(ctx,a[0]*1000000+a[1]);
  else
    sqlite3_result_int(ctx,-5);
}

U0 VdfFinal(Csqlite3_context *ctx)
{
  vd_agg_final++;
  VdfValueNow(ctx);
}

I32 VdCollRev(U8 *user,I32 n1,U8 *z1,I32 n2,U8 *z2)
{//backwards byte order
  I64 i,n=n1,rc=0;
  no_warn user;
  if (n2<n)
    n=n2;
  for (i=0;i<n && !rc;i++)
    rc=z1[i]-z2[i];
  if (!rc)
    rc=n1-n2;
  return -rc;
}

I32 VdCollLen(U8 *user,I32 n1,U8 *z1,I32 n2,U8 *z2)
{//by length only
  no_warn user,z1,z2;
  return n1-n2;
}

//---- hooks

U0 VdUpdateHook(U8 *arg,I32 op,U8 *zdb,U8 *ztab,I64 rowid)
{
  no_warn arg;
  TOut("h update %d %s %s %d\n",op,zdb,ztab,rowid);
}

I32 VdCommitHook(U8 *arg)
{
  CVdDb *d=arg(CVdDb *);
  TOut("h commit %d\n",d->hook_ret);
  return d->hook_ret;
}

U0 VdRollbackHook(U8 *arg)
{
  no_warn arg;
  TOut("h rollback\n");
}

//---- connections

U0 VdOpen(I64 d)
{//O d name pagesize journalmode autovacuum cache
  U8 name[256];
  I64 ps,jm,av,cache,rc;
  Csqlite3 *db=NULL;
  CBtree *bt;
  StrCpy(name,VdName);
  ps=TNum;
  jm=TNum;
  av=TNum;
  cache=TNum;
  rc=sqlite3_open(name,&db);
  vd[d].db=db;
  vd[d].gone=FALSE;
  vd[d].hook_ret=0;
  if (rc) {
    TOut("%d\n",rc);
    return;
  }
  bt=db->aDb[0].pBt;
  rc=sqlite3BtreeSetPageSize(bt,ps,0,0);
  sqlite3BtreeSetAutoVacuum(bt,av);
  sqlite3BtreeSetCacheSize(bt,cache);
  jm=sqlite3PagerSetJournalMode(sqlite3BtreePager(bt),jm);
  TOut("%d %d %d\n",rc,sqlite3BtreeGetPageSize(bt),jm);
}

U0 VdFuncs(Csqlite3 *db)
{
  I64 rc;
  rc=sqlite3_create_function(db,"tv",-1,SQLITE_UTF8,NULL,&VdfValue,NULL,NULL);
  rc|=sqlite3_create_function(db,"rs",-1,SQLITE_UTF8,SqPtr(1234),&VdfResult,NULL,NULL);
  rc|=sqlite3_create_function(db,"ag",-1,SQLITE_UTF8,NULL,NULL,&VdfStep,&VdfFinal);
  rc|=sqlite3_create_window_function(db,"aw",-1,SQLITE_UTF8,NULL,&VdfStep,&VdfFinal,
	&VdfValueNow,&VdfInverse,NULL);
  rc|=sqlite3_create_collation(db,"rev",SQLITE_UTF8,NULL,&VdCollRev);
  rc|=sqlite3_create_collation(db,"bylen",SQLITE_UTF8,NULL,&VdCollLen);
  TOut("%d\n",rc);
}

//---- building a program

U0 VdNew(I64 s,I64 d,I64 explain)
{
  CParse *p=MAlloc(sizeof(CParse));
  MemSet(p,0,sizeof(CParse));
  p->db=vd[d].db;
  p->explain=explain;
  vs[s].parse=p;
  vs[s].db=d;
  vs[s].ready=FALSE;
  vs[s].v=sqlite3VdbeCreate(p);
}

U8 *VdDbDup(Csqlite3 *db,U8 *src,I64 n)
{//n bytes and a 0, in the database's memory.
  U8 *z=sqlite3DbMallocRawNN(db,n+1);
  MemCpy(z,src,n);
  z[n]=0;
  return z;
}

CKeyInfo *VdKeyInfo(Csqlite3 *db)
{//nkey nall, then for each field: collation (- for none) and sort flags.
  I64 nk=TNum,nall=TNum,i,n;
  CKeyInfo *k=sqlite3KeyInfoAlloc(db,nk,nall-nk);
  for (i=0;i<nall;i++) {
    VdName;
    if (StrCmp(vd_word,"-"))
      k->aColl[i]=sqlite3FindCollSeq(db,SQLITE_UTF8,vd_word,0);
    else
      k->aColl[i]=NULL;
    n=TNum;
    k->aSortFlags[i]=n;
  }
  return k;
}

CMem *VdMemSpec(Csqlite3 *db)
{//A value: n | i number | r bits | t hex | b hex.
  CMem *m=sqlite3ValueNew(db);
  I64 n;
  U8 *z;
  VdName;
  if (vd_word[0]=='i')
    sqlite3VdbeMemSetInt64(m,TNum);
  else if (vd_word[0]=='r')
    sqlite3VdbeMemSetDouble(m,VdF(TNum));
  else if (vd_word[0]=='t' || vd_word[0]=='b') {
    z=VdHex(vd_c,&n);
    if (vd_word[0]=='t')
      sqlite3VdbeMemSetStr(m,z,n,SQLITE_UTF8,SQLITE_TRANSIENT);
    else
      sqlite3VdbeMemSetStr(m,z,n,0,SQLITE_TRANSIENT);
  }
  return m;
}

CTable *VdTable(Csqlite3 *db)
{//A table as the schema holds it: name tabFlags iPKey nNVCol nCol, then for each column
//its name, affinity, type code and flags.
  I64 i,n;
  CTable *t=sqlite3DbMallocZero(db,sizeof(CTable));
  VdName;
  t->zName=VdDbDup(db,vd_word,StrLen(vd_word));
  t->tabFlags=TNum;
  t->iPKey=TNum;
  t->nNVCol=TNum;
  n=TNum;
  t->nCol=n;
  t->aCol=sqlite3DbMallocZero(db,(n+1)*sizeof(CColumn));
  t->nTabRef=1;
  for (i=0;i<n;i++) {
    VdName;
    t->aCol[i].zCnName=VdDbDup(db,vd_word,StrLen(vd_word));
    t->aCol[i].affinity=TNum;
    t->aCol[i].eCType=TNum;
    t->aCol[i].colFlags=TNum;
  }
  return t;
}

//The tables and indexes made for a program are never freed: OP_Insert and the others do not own
//their P4, and the program may run again. SQLite's allocation count includes them, as the
//original's does.

U0 VdOp(I64 s)
{//I s op p1 p2 p3 p5 type ...
  I64 op,p1,p2,p3,p5,addr,n,i,nArg,call;
  CVdbe *v=vs[s].v;
  CParse *parse=vs[s].parse;
  Csqlite3 *db=parse->db;
  U8 type[256],*z;
  I32 *ai;
  CCollSeq *coll;
  CFuncDef *def;
  CTable *tab;
  CIndex *idx;
  op=TNum;
  p1=TNum;
  p2=TNum;
  p3=TNum;
  p5=TNum;
  StrCpy(type,VdName);
  if (!StrCmp(type,"func")) {		//func name defargs argc purity
    z=VdName;
    z=VdDbDup(db,z,StrLen(z));
    n=TNum;
    nArg=TNum;
    call=TNum;
    def=sqlite3FindFunction(db,z,n,SQLITE_UTF8,0);
    sqlite3DbFree(db,z);
    if (!def) {
      TOut("nofunc\n");
      return;
    }
    addr=sqlite3VdbeAddFunctionCall(parse,p1,p2,p3,nArg,def,call);
    sqlite3VdbeChangeP5(v,p5);
    return;
  }
  addr=sqlite3VdbeAddOp3(v,op,p1,p2,p3);
  if (p5)
    sqlite3VdbeChangeP5(v,p5);
  if (!StrCmp(type,"-"))
    return;
  if (!StrCmp(type,"i")) {
    n=TNum;
    sqlite3VdbeChangeP4(v,addr,SqPtr(n),P4_INT32);
  } else if (!StrCmp(type,"s")) {
    z=VdHex(vd_c,&n);
    sqlite3VdbeChangeP4(v,addr,VdDbDup(db,z,n),P4_DYNAMIC);
  } else if (!StrCmp(type,"k")) {
    sqlite3VdbeChangeP4(v,addr,VdKeyInfo(db),P4_KEYINFO);
  } else if (!StrCmp(type,"coll")) {
    coll=sqlite3FindCollSeq(db,SQLITE_UTF8,VdName,0);
    sqlite3VdbeChangeP4(v,addr,coll,P4_COLLSEQ);
  } else if (!StrCmp(type,"def")) {	//def name nArg
    z=VdName;
    z=VdDbDup(db,z,StrLen(z));
    n=TNum;
    def=sqlite3FindFunction(db,z,n,SQLITE_UTF8,0);
    sqlite3DbFree(db,z);
    if (!def) {
      TOut("nofunc\n");
      return;
    }
    sqlite3VdbeChangeP4(v,addr,def,P4_FUNCDEF);
  } else if (!StrCmp(type,"mem")) {
    sqlite3VdbeChangeP4(v,addr,VdMemSpec(db),P4_MEM);
  } else if (!StrCmp(type,"ai")) {	//ai count numbers: the array as it is
    n=TNum;
    ai=sqlite3DbMallocZero(db,(n+1)*4);
    for (i=0;i<n;i++)
      ai[i]=TNum;
    sqlite3VdbeChangeP4(v,addr,ai,P4_INTARRAY);
  } else if (!StrCmp(type,"tab")) {
    tab=VdTable(db);
    sqlite3VdbeChangeP4(v,addr,tab,P4_TABLE);
  } else if (!StrCmp(type,"idx")) {	//idx nColumn columns, then the table
    n=TNum;
    idx=sqlite3DbMallocZero(db,sizeof(CIndex));
    idx->nColumn=n;
    idx->aiColumn=sqlite3DbMallocZero(db,(n+1)*2);
    for (i=0;i<n;i++)
      idx->aiColumn[i]=TNum;
    idx->pTable=VdTable(db);
    sqlite3VdbeChangeP4(v,addr,idx,P4_INDEX);
  } else
    TOut("?? p4 %s\n",type);
}

U0 VdSub(I64 s,I64 addr,I64 s2,I64 nMem,I64 nCsr,I64 token)
{//The instructions built in statement s2 become the program of OP_Program at addr of s.
  CSubProgram *sub=sqlite3DbMallocZero(vd[vs[s].db].db,sizeof(CSubProgram));
  I32 nOp=0,nArg=0;
  sqlite3VdbeLinkSubProgram(vs[s].v,sub);
  sub->aOp=sqlite3VdbeTakeOpArray(vs[s2].v,&nOp,&nArg);
  sub->nOp=nOp;
  sub->nMem=nMem;
  sub->nCsr=nCsr;
  sub->token=SqPtr(token);
  sqlite3VdbeDelete(vs[s2].v);
  Free(vs[s2].parse);
  vs[s2].v=NULL;
  sqlite3VdbeChangeP4(vs[s].v,addr,sub,P4_SUBPROGRAM);
}

U0 VdSelf(I64 s,I64 addr,I64 at)
{//The OP_Program at instruction at of the program at addr calls its own program.
  CVdbeOp *op=&vs[s].v->aOp[addr];
  CSubProgram *sub=op->p4.pProgram;
  sub->aOp[at].p4type=P4_SUBPROGRAM;
  sub->aOp[at].p4.pProgram=sub;
}

U0 VdStepRows(I64 s,I64 max)
{//Step until no more rows (or max of them): a line each, then the final result.
  CVdbe *v=vs[s].v;
  Csqlite3 *db=vd[vs[s].db].db;
  I64 rc,i,n,rows=0;
  while (rows<max) {
    rc=sqlite3_step(v);
    if (rc!=SQLITE_ROW)
      break;
    rows++;
    n=sqlite3_data_count(v);
    TOut("row");
    for (i=0;i<n;i++)
      VdCol(v,i);
    TOut("\n");
  }
  if (rows>=max && rc==SQLITE_ROW)
    TOut("= %d paused %d\n",rc,rows);
  else {
    TOut("= %d rows %d ext %d msg ",rc,rows,sqlite3_extended_errcode(db));
    TOutText(sqlite3_errmsg(db));
    TOut("\n");
  }
}

U0 VdRegs(I64 s,I64 lo,I64 hi)
{
  CVdbe *v=vs[s].v;
  I64 i;
  TOut("regs");
  for (i=lo;i<=hi && i<v->nMem;i++)
    //MEM_Ephem text or blob of a stopped program points into a page given back.
    if (v->eVdbeState!=VDBE_RUN_STATE && v->aMem[i].flags&MEM_Ephem &&
	v->aMem[i].flags&(MEM_Str|MEM_Blob))
      TOut(" ephem");
    else
      VdMemOut(&v->aMem[i]);
  TOut("\n");
}

U0 VdList(I64 s,I64 mode)
{//EXPLAIN of the statement: every column but the comment, which only a debug build has.
  CVdbe *v=vs[s].v;
  I64 rc,i,n;
  rc=sqlite3_stmt_explain(v,mode);
  TOut("explain %d %d %d\n",rc,sqlite3_stmt_isexplain(v),sqlite3_column_count(v));
  while ((rc=sqlite3_step(v))==SQLITE_ROW) {
    n=sqlite3_column_count(v);
    if (mode==1)
      n=7;			//addr opcode p1 p2 p3 p4 p5
    TOut("x");
    for (i=0;i<n;i++)
      VdCol(v,i);
    TOut("\n");
  }
  TOut("= %d\n",rc);
  sqlite3_reset(v);
  sqlite3_stmt_explain(v,0);
}

U0 VdBind(I64 s,I64 i,U8 *kind)
{
  CVdbe *v=vs[s].v;
  I64 rc,n;
  U8 *z;
  CMem *m;
  if (!StrCmp(kind,"null"))
    rc=sqlite3_bind_null(v,i);
  else if (!StrCmp(kind,"int"))
    rc=sqlite3_bind_int(v,i,TNum);
  else if (!StrCmp(kind,"int64"))
    rc=sqlite3_bind_int64(v,i,TNum);
  else if (!StrCmp(kind,"double"))
    rc=sqlite3_bind_double(v,i,VdF(TNum));
  else if (!StrCmp(kind,"text")) {
    z=VdHex(vd_c,&n);
    rc=sqlite3_bind_text(v,i,z,n,SQLITE_TRANSIENT);
  } else if (!StrCmp(kind,"textz")) {	//length from the 0 byte
    z=VdHex(vd_c,&n);
    rc=sqlite3_bind_text(v,i,z,-1,SQLITE_TRANSIENT);
  } else if (!StrCmp(kind,"text64")) {
    z=VdHex(vd_c,&n);
    rc=sqlite3_bind_text64(v,i,z,n,SQLITE_TRANSIENT,SQLITE_UTF8);
  } else if (!StrCmp(kind,"blob")) {
    z=VdHex(vd_c,&n);
    rc=sqlite3_bind_blob(v,i,z,n,SQLITE_TRANSIENT);
  } else if (!StrCmp(kind,"blob64")) {
    z=VdHex(vd_c,&n);
    rc=sqlite3_bind_blob64(v,i,z,n,SQLITE_TRANSIENT);
  } else if (!StrCmp(kind,"zero"))
    rc=sqlite3_bind_zeroblob(v,i,TNum);
  else if (!StrCmp(kind,"zero64"))
    rc=sqlite3_bind_zeroblob64(v,i,TNum);
  else if (!StrCmp(kind,"value")) {
    m=VdMemSpec(vd[vs[s].db].db);
    rc=sqlite3_bind_value(v,i,m);
    sqlite3ValueFree(m);
  } else
    rc=-1;
  TOut("%d\n",rc);
}

U0 VdInfo(I64 s)
{
  CVdbe *v=vs[s].v;
  Csqlite3 *db=vd[vs[s].db].db;
  I64 i;
  TOut("info %d %d %d %d",sqlite3_changes(db),sqlite3_total_changes(db),
	sqlite3_last_insert_rowid(db),sqlite3_get_autocommit(db));
  if (v) {
    TOut(" | %d %d %d %d %d %d |",sqlite3_stmt_busy(v),sqlite3_stmt_readonly(v),
	  sqlite3_data_count(v),sqlite3_column_count(v),sqlite3_bind_parameter_count(v),
	  sqlite3_stmt_isexplain(v));
    for (i=1;i<=8;i++)		//full scan steps, sorts, automatic indexes, VM steps, ...
      TOut(" %d",sqlite3_stmt_status(v,i,0));
  }
  TOut("\n");
}

U0 VdColAs(I64 s,I64 i,I64 how)
{//Column i through one accessor, then its type: conversions in the order asked for.
  CVdbe *v=vs[s].v;
  U8 *z;
  CMem *m,*d;
  TOut("col ");
  if (how==0)
    TOut("%d",sqlite3_column_int(v,i));
  else if (how==1)
    TOut("%d",sqlite3_column_int64(v,i));
  else if (how==2)
    TOut("%X",VdBits(sqlite3_column_double(v,i)));
  else if (how==3) {
    z=sqlite3_column_text(v,i);
    TOutBytes(z,sqlite3_column_bytes(v,i));
  } else if (how==4) {
    z=sqlite3_column_blob(v,i);
    TOutBytes(z,sqlite3_column_bytes(v,i));
  } else if (how==5)
    TOut("%d",sqlite3_column_bytes(v,i));
  else if (how==6) {
    m=sqlite3_column_value(v,i);
    d=sqlite3_value_dup(m);
    VdValue(d);
    sqlite3_value_free(d);
  } else if (how==7) {
    z=sqlite3_column_name(v,i);
    TOutText(z);
  }
  TOut(" %d\n",sqlite3_column_type(v,i));
}

U0 VdSorterPoke(I64 s,I64 cur,I64 mn,I64 mx,I64 bulk)
{//TEMP_STORE=3 keeps a sorter in memory for ever. Give an open one limits, as a build with
//temporary files would have them, so that it writes runs to files and merges them.
  CVdbeCursor *c=vs[s].v->apCsr[cur];
  CVdbeSorter *p=c->uc.pSorter;
  p->mnPmaSize=mn;
  p->mxPmaSize=mx;
  if (bulk && !p->list.aMemory) {
    p->nMemory=bulk;
    p->list.aMemory=sqlite3Malloc(bulk);
  }
  TOut("ok\n");
}

#include "C:/Temp/VdbeMem"	//the commands on single cells and records

//---- one command

U0 VdLine(U8 *cmd)
{
  I64 d,s,i,n,k,a,b,rc;
  U8 *z,name[256];
  Csqlite3 *db;
  if (!StrCmp(cmd,"I")) {
    s=TNum;
    VdOp(s);
    return;			//no line: a program is one answer, from RDY
  }
  if (!StrCmp(cmd,"O")) {
    VdOpen(TNum);
  } else if (!StrCmp(cmd,"X")) {	//X d v2
    d=TNum;
    if (TNum)
      rc=sqlite3_close_v2(vd[d].db);
    else
      rc=sqlite3_close(vd[d].db);
    if (!rc)		//the pointer stays: statements of a closed_v2 one still use it
      vd[d].gone=TRUE;
    TOut("%d\n",rc);
  } else if (!StrCmp(cmd,"N")) {	//N s d explain
    s=TNum;
    d=TNum;
    VdNew(s,d,TNum);
  } else if (!StrCmp(cmd,"CC")) {	//CC s: the statement's changes are counted
    s=TNum;
    sqlite3VdbeCountChanges(vs[s].v);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"U")) {
    s=TNum;
    i=TNum;
    if (i==1)			//the temp database is opened by the code generator
      sqlite3OpenTempDatabase(vs[s].parse);
    sqlite3VdbeUsesBtree(vs[s].v,i);
  } else if (!StrCmp(cmd,"SUB")) {	//SUB s addr s2 nMem nCsr token
    s=TNum;
    a=TNum;
    b=TNum;
    n=TNum;
    k=TNum;
    VdSub(s,a,b,n,k,TNum);
  } else if (!StrCmp(cmd,"SELF")) {	//SELF s addr subaddr
    s=TNum;
    a=TNum;
    VdSelf(s,a,TNum);
  } else if (!StrCmp(cmd,"RDY")) {	//RDY s nMem nCursor nVar multiwrite mayabort initP1 initP2 ncol
    s=TNum;
    vs[s].parse->nMem=TNum;
    vs[s].parse->nTab=TNum;
    vs[s].parse->nVar=TNum;
    vs[s].parse->isMultiWrite=TNum;
    vs[s].parse->mayAbort=TNum;
    sqlite3VdbeChangeP1(vs[s].v,0,TNum);
    sqlite3VdbeChangeP2(vs[s].v,0,TNum);
    n=TNum;
    if (n)			//the code generator never asks for none
      sqlite3VdbeSetNumCols(vs[s].v,n);
    for (i=0;i<n;i++)
      sqlite3VdbeSetColName(vs[s].v,i,0,VdName,SQLITE_TRANSIENT);
    sqlite3VdbeMakeReady(vs[s].v,vs[s].parse);
    vs[s].ready=TRUE;
    TOut("rdy %d %d\n",vs[s].v->nOp,vs[s].v->nMem);
  } else if (!StrCmp(cmd,"SQL")) {	//SQL s flags hex
    s=TNum;
    k=TNum;
    z=VdHex(vd_c,&n);
    sqlite3VdbeSetSql(vs[s].v,z,n,k);
  } else if (!StrCmp(cmd,"XSQL")) {
    s=TNum;
    z=sqlite3_expanded_sql(vs[s].v);
    TOut("sql ");
    TOutText(z);
    sqlite3_free(z);
    TOut("\n");
  } else if (!StrCmp(cmd,"G")) {	//G s maxrows
    s=TNum;
    VdStepRows(s,TNum);
  } else if (!StrCmp(cmd,"R")) {
    s=TNum;
    rc=sqlite3_reset(vs[s].v);
    TOut("%d ",rc);
    TOutText(sqlite3_errmsg(vd[vs[s].db].db));
    TOut("\n");
  } else if (!StrCmp(cmd,"F")) {
    s=TNum;
    d=vs[s].db;
    rc=sqlite3_finalize(vs[s].v);
    Free(vs[s].parse);
    vs[s].v=NULL;
    vs[s].parse=NULL;
    if (!vd[d].gone) {
      TOut("%d ",rc);
      TOutText(sqlite3_errmsg(vd[d].db));
      TOut("\n");
    } else
      TOut("%d\n",rc);
  } else if (!StrCmp(cmd,"REG")) {
    s=TNum;
    a=TNum;
    VdRegs(s,a,TNum);
  } else if (!StrCmp(cmd,"EXPL")) {
    s=TNum;
    VdList(s,TNum);
  } else if (!StrCmp(cmd,"B")) {	//B s index kind value
    s=TNum;
    i=TNum;
    StrCpy(name,VdName);
    VdBind(s,i,name);
  } else if (!StrCmp(cmd,"BC")) {
    s=TNum;
    TOut("%d\n",sqlite3_clear_bindings(vs[s].v));
  } else if (!StrCmp(cmd,"INF")) {
    VdInfo(TNum);
  } else if (!StrCmp(cmd,"COL")) {
    s=TNum;
    i=TNum;
    VdColAs(s,i,TNum);
  } else if (!StrCmp(cmd,"PMA")) {	//PMA s cursor min max bulk
    s=TNum;
    i=TNum;
    a=TNum;
    b=TNum;
    VdSorterPoke(s,i,a,b,TNum);
  } else if (!StrCmp(cmd,"FUNCS")) {
    VdFuncs(vd[TNum].db);
  } else if (!StrCmp(cmd,"HOOKS")) {	//HOOKS d commit-answer
    d=TNum;
    vd[d].hook_ret=TNum;
    sqlite3_update_hook(vd[d].db,&VdUpdateHook,NULL);
    sqlite3_commit_hook(vd[d].db,&VdCommitHook,&vd[d]);
    sqlite3_rollback_hook(vd[d].db,&VdRollbackHook,NULL);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"LIM")) {
    d=TNum;
    i=TNum;
    TOut("%d\n",sqlite3_limit(vd[d].db,i,TNum));
  } else if (!StrCmp(cmd,"CFG")) {	//CFG d op value
    d=TNum;
    i=TNum;
    n=TNum;
    a=0;
    rc=sqlite3_db_config(vd[d].db,i,n,&a);
    TOut("%d %d\n",rc,a(I32));
  } else if (!StrCmp(cmd,"INTR")) {
    sqlite3_interrupt(vd[TNum].db);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"DBINFO")) {
    d=TNum;
    db=vd[d].db;
    TOut("db %d %d %d %d %d %d\n",sqlite3_get_autocommit(db),sqlite3_total_changes(db),
	  sqlite3_txn_state(db,NULL),db->nSavepoint,db->nStatement,sqlite3_next_stmt(db,NULL)!=0);
  } else if (!StrCmp(cmd,"H")) {	//H name: the file's size and hash
    z=NULL;
    if (FileFind(VdName))
      SqOsOthers("",0);		//in a transaction the layer may hold writes back: the disk gets them
      z=FileRead(vd_word,&n);
    if (z)
      TOut("%d %X\n",n,THash(z,n));
    else
      TOut("none\n");
    Free(z);
  } else if (!StrCmp(cmd,"DIE")) {
    sh_left=TNum;
    sh_torn=TNum;
    sh_dead=FALSE;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"REVIVE")) {
    TOut("%d\n",sh_dead);
    sh_left=-1;
    sh_dead=FALSE;
  } else if (!StrCmp(cmd,"TRACE")) {
    sh_trace=TNum;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"SAY")) {
    TOut("say %s\n",VdName);
  } else
    VdMemCmd(cmd);
}

I64 VdAllocs()
{//Allocations SQLite holds (SQLITE_STATUS_MALLOC_COUNT).
  I32 cur=0,high=0;
  sqlite3_status(9,&cur,&high,0);
  return cur;
}

I64 OtFiles()
{//Files the operating system layer holds open.
  CSqNode *n=sq_os_nodes;
  I64 count=0;
  while (n) {
    count++;
    n=n->next;
  }
  return count;
}

U0 VdEcho()
{
  U8 line[80];
  I64 i;
  for (i=0;i<79 && t_in[i] && t_in[i]!='\n';i++)
    line[i]=t_in[i];
  line[i]=0;
  SqSerial("> %s\n",line);
}

U0 VdMain()
{
  U8 cmd[256];
  I64 before=0,n=0,i,depth;
  U8 *lo,*hi,*low;
  CTaskStk *stk=Fs->stk;
  I64 sq_before=0;
  U16 cw;
  Bool echo=FileFind("C:/Temp/Echo.TXT")!=0;
  MemSet(vd,0,VD_DB*sizeof(CVdDb));
  MemSet(vs,0,VD_ST*sizeof(CVdSt));
  MemSet(vm_cell,0,VD_MEM*8);
  MemSet(sq_opc,0,256*8);
  vd_agg_final=0;
  SqInitTables;
  cw=SqFpuEnter;		//53 bits, as every entry of the database will (step 13)
  sqlite3Config.bMemstat=1;	//count what SQLite holds, to name a leak
  i=sqlite3_initialize;
  ShInit;
  vd_a=MAlloc(VD_BUF);
  vd_b=MAlloc(VD_BUF);
  vd_c=MAlloc(VD_BUF);
  TStart("C:/Temp/Ops.TXT");
  TOut("# init %d\n",i);
  //paint the free part of the stack
  lo=&stk->stk_base;
  hi=lo+stk->stk_size;
  MemSet(lo,0xA5,GetRSP-lo-0x200);
  while (*t_in) {
    if (echo)
      VdEcho;
    if (TWord(cmd)) {
      try {
	if (!StrCmp(cmd,"MEMBASE")) {
	  before=TUsed;
	  sq_before=VdAllocs;
	  TOut("ok\n");
	} else if (!StrCmp(cmd,"MEM")) {
	  TOut("# mem %d %d\n",TUsed-before,OtFiles);
	  //compared with the original's: the same script leaves as many allocations
	  TOut("allocs %d\n",VdAllocs-sq_before);
	} else
	  VdLine(cmd);
      } catch {
	//a live assert, or a fault inside SQLite: the script can't go on
	TOut("THROW %s line %d %X\n",cmd,n,Fs->except_ch);
	Fs->catch_except=TRUE;
	while (*t_in)
	  t_in++;
      }
    }
    TEndLine;
    n++;
    if (!(n%2000))
      SqSerial("cmd %d\n",n);
  }
  low=lo;
  while (low<hi && *low==0xA5)
    low++;
  depth=hi-low;
  TOut("# stack %d of %d\n",depth,stk->stk_size);
  TOut("# opcodes");
  for (i=0;i<256;i++)
    if (sq_opc[i])
      TOut(" %d:%d",i,sq_opc[i]);
  TOut("\nEND %d\n",n);
  SqFpuLeave(cw);
  TSave("C:/Temp/Test.TXT");
}

VdMain;

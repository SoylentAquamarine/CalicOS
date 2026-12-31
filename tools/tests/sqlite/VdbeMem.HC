//VdbeMem.HC - part of Vdbe.HC (step 12): the functions of vdbemem.c and vdbeaux.c called one
//by one on single memory cells, and records compared and unpacked. vdbe.py's Engine does the
//same for the yardstick.

U0 VdMemOne(I64 i)
{//The cell as it is.
  TOut("cell");
  VdMemOut(vm_cell[i]);
  TOut("\n");
}

U0 VdMemSet(I64 i,Csqlite3 *db)
{//n | i number | r bits | t hex | T hex (static) | b hex | z n
  CMem *m=vm_cell[i];
  I64 n;
  U8 *z;
  VdName;
  if (vd_word[0]=='n')
    sqlite3VdbeMemSetNull(m);
  else if (vd_word[0]=='i')
    sqlite3VdbeMemSetInt64(m,TNum);
  else if (vd_word[0]=='r') {
    sqlite3VdbeMemSetNull(m);
    sqlite3VdbeMemSetDouble(m,VdF(TNum));
  } else if (vd_word[0]=='t') {
    z=VdHex(vd_c,&n);
    sqlite3VdbeMemSetStr(m,z,n,SQLITE_UTF8,SQLITE_TRANSIENT);
  } else if (vd_word[0]=='T') {	//no copy: the bytes stay where they are
    z=VdHex(vd_c,&n);
    z=VdDbDup(db,z,n);
    sqlite3VdbeMemSetStr(m,z,n,SQLITE_UTF8,SQLITE_STATIC);
  } else if (vd_word[0]=='b') {
    z=VdHex(vd_c,&n);
    sqlite3VdbeMemSetStr(m,z,n,0,SQLITE_TRANSIENT);
  } else if (vd_word[0]=='z')
    sqlite3VdbeMemSetZeroBlob(m,TNum);
}

U0 VdMemFn(I64 i)
{//MF i function argument
  CMem *m=vm_cell[i],*d;
  U8 fn[32],*z;
  I64 a,rc=0;
  F64 f;
  StrCpy(fn,VdName);
  a=TNum;
  TOut("mf ");
  if (!StrCmp(fn,"str")) {	//only for a number that has no text yet
    if (m->flags&(MEM_Int|MEM_Real|MEM_IntReal) && !(m->flags&(MEM_Str|MEM_Blob|MEM_Zero)))
      rc=sqlite3VdbeMemStringify(m,SQLITE_UTF8,a);
  }
  else if (!StrCmp(fn,"int"))
    rc=sqlite3VdbeMemIntegerify(m);
  else if (!StrCmp(fn,"real"))
    rc=sqlite3VdbeMemRealify(m);
  else if (!StrCmp(fn,"num"))
    rc=sqlite3VdbeMemNumerify(m);
  else if (!StrCmp(fn,"cast"))
    rc=sqlite3VdbeMemCast(m,a,SQLITE_UTF8);
  else if (!StrCmp(fn,"aff"))
    sqlite3ValueApplyAffinity(m,a,SQLITE_UTF8);
  else if (!StrCmp(fn,"intaff")) {
    if (m->flags&MEM_Real)
      sqlite3VdbeIntegerAffinity(m,a);
  } else if (!StrCmp(fn,"getint"))
    rc=sqlite3VdbeIntValue(m);
  else if (!StrCmp(fn,"getreal")) {
    f=sqlite3VdbeRealValue(m);
    rc=VdBits(f);
  } else if (!StrCmp(fn,"getbool"))
    rc=sqlite3VdbeBooleanValue(m,a);
  else if (!StrCmp(fn,"writeable"))
    rc=sqlite3VdbeMemMakeWriteable(m);
  else if (!StrCmp(fn,"nulterm"))
    rc=sqlite3VdbeMemNulTerminate(m);
  else if (!StrCmp(fn,"toobig"))
    rc=sqlite3VdbeMemTooBig(m);
  else if (!StrCmp(fn,"vtext")) {
    z=sqlite3_value_text(m);
    TOutBytes(z,sqlite3_value_bytes(m));
  } else if (!StrCmp(fn,"vblob")) {
    z=sqlite3_value_blob(m);
    TOutBytes(z,sqlite3_value_bytes(m));
  } else if (!StrCmp(fn,"vbytes"))
    rc=sqlite3_value_bytes(m);
  else if (!StrCmp(fn,"vint"))
    rc=sqlite3_value_int(m);
  else if (!StrCmp(fn,"vint64"))
    rc=sqlite3_value_int64(m);
  else if (!StrCmp(fn,"vdouble"))
    rc=VdBits(sqlite3_value_double(m));
  else if (!StrCmp(fn,"vtype"))
    rc=sqlite3_value_type(m);
  else if (!StrCmp(fn,"vnumtype"))
    rc=sqlite3_value_numeric_type(m);
  else if (!StrCmp(fn,"vdup")) {
    d=sqlite3_value_dup(m);
    if (d) {
      VdMemOut(d);
      sqlite3_value_free(d);
    }
  } else if (!StrCmp(fn,"release")) {	//what is left may only be set anew
    sqlite3VdbeMemRelease(m);
    sqlite3VdbeMemSetNull(m);
  }
  TOut(" %d :",rc);
  VdMemOut(m);
  TOut("\n");
}

I64 VdSign(I64 x)
{
  if (x<0)
    return -1;
  return x>0;
}

U8 *VdRecord(U8 *buf,I64 *len)
{//A record that may be damaged, with zeros behind it.
  U8 *z=VdHex(buf,len);
  MemSet(z+*len,0,VD_PAD);
  return z;
}

U0 VdCompare(Csqlite3 *db,Bool cmp)
{//CMP d keyinfo recordB recordA default_rc nfield   or   UNP d keyinfo recordB
  CKeyInfo *ki=VdKeyInfo(db);
  CUnpackedRecord *r=sqlite3VdbeAllocUnpackedRecord(ki);
  I32 (*f)(I32 n,U8 *k,CUnpackedRecord *p);
  I64 na=0,nb,i,dflt,nf,rc,rc2;
  U8 *a,*b;
  b=VdRecord(vd_b,&nb);
  if (cmp)
    a=VdRecord(vd_a,&na);
  dflt=TNum;
  nf=TNum;
  r->default_rc=0;
  r->eqSeen=0;
  r->errCode=0;
  sqlite3VdbeRecordUnpack(nb,b,r);
  TOut("unp %d %d",r->nField,r->errCode);
  if (!cmp) {
    for (i=0;i<r->nField;i++)
      VdMemOut(&r->aMem[i]);
    TOut("\n");
  } else {
    if (nf && nf<r->nField)
      r->nField=nf;
    r->default_rc=dflt;
    if (r->nField && !r->errCode) {
      rc=sqlite3VdbeRecordCompare(na,a,r);
      TOut(" cmp %d %d %d",VdSign(SqI32(rc)),r->errCode,r->eqSeen);
      r->errCode=0;
      r->eqSeen=0;
      f=sqlite3VdbeFindCompare(r);
      rc2=f(na,a,r);
      TOut(" find %d %d %d",VdSign(SqI32(rc2)),r->errCode,r->eqSeen);
    }
    TOut("\n");
  }
  sqlite3DbFree(db,r);
  sqlite3KeyInfoUnref(ki);
}

U0 VdMemCmd(U8 *cmd)
{
  I64 i,j,k;
  Csqlite3 *db;
  CCollSeq *coll;
  if (!StrCmp(cmd,"MINIT")) {		//MINIT d: cells of this connection
    db=vd[TNum].db;
    for (i=0;i<VD_MEM;i++)
      vm_cell[i]=sqlite3ValueNew(db);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"MEND")) {
    for (i=0;i<VD_MEM;i++) {
      sqlite3ValueFree(vm_cell[i]);
      vm_cell[i]=NULL;
    }
    TOut("ok\n");
  } else if (!StrCmp(cmd,"M")) {	//M d i value
    db=vd[TNum].db;
    i=TNum;
    VdMemSet(i,db);
    VdMemOne(i);
  } else if (!StrCmp(cmd,"MD")) {
    VdMemOne(TNum);
  } else if (!StrCmp(cmd,"MF")) {
    VdMemFn(TNum);
  } else if (!StrCmp(cmd,"MCP")) {	//MCP to from how
    i=TNum;
    j=TNum;
    k=TNum;
    if (k==0)
      sqlite3VdbeMemCopy(vm_cell[i],vm_cell[j]);
    else if (k==1)
      sqlite3VdbeMemShallowCopy(vm_cell[i],vm_cell[j],MEM_Ephem);
    else
      sqlite3VdbeMemMove(vm_cell[i],vm_cell[j]);
    VdMemOne(i);
    VdMemOne(j);
  } else if (!StrCmp(cmd,"MC")) {	//MC d i j collation
    db=vd[TNum].db;
    i=TNum;
    j=TNum;
    VdName;
    coll=NULL;
    if (StrCmp(vd_word,"-"))
      coll=sqlite3FindCollSeq(db,SQLITE_UTF8,vd_word,0);
    TOut("mc %d\n",VdSign(SqI32(sqlite3MemCompare(vm_cell[i],vm_cell[j],coll))));
  } else if (!StrCmp(cmd,"CMP")) {
    VdCompare(vd[TNum].db,TRUE);
  } else if (!StrCmp(cmd,"UNP")) {
    VdCompare(vd[TNum].db,FALSE);
  } else
    TOut("?? %s\n",cmd);
}
;;

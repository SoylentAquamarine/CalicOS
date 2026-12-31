//First.HC - step 13, "First SQL" (first.py): runs the statements of a script through the public
//functions and writes down everything they say. first.py runs the same script on the original;
//the two lists of lines must be the same. first.py puts the lines in front that load the
//database, as compiled in memory or as the file Cmp made.
//
//A line of the script is a letter, then words:
//  S hex        a statement (or several)
//  E hex        the same through sqlite3_exec
//  L hex        prepare now, step after the next statement (the schema may have changed)
//  B v v ...    values for the next statement: i:N f:BITS t:HEX b:HEX z:N n
//  T            run the next statement twice (sqlite3_reset in between)
//  C n          use connection n
//  O            close every connection and open the database again
//  N            close, say what the database files hold, delete them and open (take_tests.py)
//
//Lines that start with "# " are not compared.

#define FI_CONNS	2
#define FI_BUF		0x40000
#define FI_DB		"C:/Temp/F.db"

Csqlite3 *fi_db[FI_CONNS];
I64 fi_cur=0,fi_twice=0,fi_rows=0;
U8 *fi_a,*fi_val[32];
I64 fi_nval=0;
Csqlite3_stmt *fi_late=NULL;

U8 *FiText(U8 *out,I64 *len)
{//The next word, pairs of hex digits, into out, with a 0 behind. "-" is nothing.
  I64 n=0,a,b;
  while (*t_in==' ')
    t_in++;
  if (*t_in=='-')
    t_in++;
  while (*t_in>' ' && t_in[1]>' ' && n<FI_BUF-1) {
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

U0 FiBytes(U8 *p,I64 n)
{//Bytes as hex, or their length and hash.
  I64 i;
  if (!p)
    TOut("null");
  else if (n>100)
    TOut("#%d:%X",n,THash(p,n));
  else
    for (i=0;i<n;i++)
      TOut("%02X",p[i]);
}

U0 FiStr(U8 *s)
{
  if (s)
    FiBytes(s,StrLen(s));
  else
    TOut("null");
}

U0 FiRow(Csqlite3_stmt *st)
{
  I64 i,n=sqlite3_data_count(st),type;
  F64 f;
  I64 *bits=&f;
  U8 *p;
  TOut("R");
  for (i=0;i<n;i++) {
    type=sqlite3_column_type(st,i);
    if (type==1)
      TOut(" i%d",sqlite3_column_int64(st,i));
    else if (type==2) {
      f=sqlite3_column_double(st,i);
      TOut(" f%X",*bits);
    } else if (type==3) {
      p=sqlite3_column_text(st,i);
      TOut(" t");
      FiBytes(p,sqlite3_column_bytes(st,i));
    } else if (type==4) {
      p=sqlite3_column_blob(st,i);
      TOut(" b");
      FiBytes(p,sqlite3_column_bytes(st,i));
    } else
      TOut(" n");
  }
  TOut("\n");
}

U0 FiError(U8 *what,I64 rc)
{
  Csqlite3 *db=fi_db[fi_cur];
  TOut("%s %d %d %d ",what,rc,sqlite3_extended_errcode(db),sqlite3_error_offset(db));
  FiStr(sqlite3_errmsg(db));
  TOut("\n");
}

U0 FiStatus()
{
  Csqlite3 *db=fi_db[fi_cur];
  TOut("C %d %d %d %d\n",sqlite3_changes(db),sqlite3_total_changes(db),
      sqlite3_last_insert_rowid(db),sqlite3_get_autocommit(db));
}

U0 FiHead(Csqlite3_stmt *st)
{
  I64 i,n=sqlite3_column_count(st);
  TOut("N %d %d %d",n,sqlite3_bind_parameter_count(st),sqlite3_stmt_readonly(st));
  for (i=0;i<n;i++) {
    TOut(" ");
    FiStr(sqlite3_column_name(st,i));
    TOut(":");
    FiStr(sqlite3_column_decltype(st,i));
  }
  TOut("\n");
}

U0 FiBind(Csqlite3_stmt *st)
{
  I64 i,j,n,a,b,rc,v;
  U8 *s;
  F64 *f=&v;
  for (i=0;i<fi_nval;i++) {
    s=fi_val[i];
    v=0;
    j=2;
    n=0;
    if (s[0]=='i') {
      if (s[2]=='-')
	j=3;
      while (s[j])
	v=v*10+s[j++]-'0';
      if (s[2]=='-')
	v=-v;
      rc=sqlite3_bind_int64(st,i+1,v);
    } else if (s[0]=='f' || s[0]=='t' || s[0]=='b') {
      while (s[j] && s[j+1]) {
	a=s[j]-'0';
	b=s[j+1]-'0';
	if (a>9)
	  a-='A'-'0'-10;
	if (b>9)
	  b-='A'-'0'-10;
	fi_a[n++]=a*16+b;
	v=v<<8|(a*16+b);
	j+=2;
      }
      fi_a[n]=0;
      if (s[0]=='f')
	rc=sqlite3_bind_double(st,i+1,*f);
      else if (s[0]=='t')
	rc=sqlite3_bind_text(st,i+1,fi_a,n,SQLITE_TRANSIENT);
      else
	rc=sqlite3_bind_blob(st,i+1,fi_a,n,SQLITE_TRANSIENT);
    } else if (s[0]=='z') {
      while (s[j])
	v=v*10+s[j++]-'0';
      rc=sqlite3_bind_zeroblob(st,i+1,v);
    } else
      rc=sqlite3_bind_null(st,i+1);
    TOut("B %d\n",rc);
  }
}

U0 FiSteps(Csqlite3_stmt *st)
{
  I64 rc,n=0;
  while (TRUE) {
    rc=sqlite3_step(st);
    if (rc!=SQLITE_ROW)
      break;
    fi_rows++;
    if (n<2000)
      FiRow(st);
    n++;
  }
  TOut("rows %d\n",n);
  FiError("D",rc);
}

U0 FiExplain(U8 *prefix,U8 *sql)
{//The instruction list (or query plan) of the first statement of sql.
  Csqlite3 *db=fi_db[fi_cur];
  Csqlite3_stmt *st=NULL;
  U8 *tail=NULL,*all=MStrPrint("%s%s",prefix,sql);
  I64 rc=sqlite3_prepare_v2(db,all,-1,&st,&tail);
  if (rc)
    FiError("XP",rc);
  else if (st) {
    FiSteps(st);
    sqlite3_finalize(st);
  }
  Free(all);
}

Bool FiStarts(U8 *s,U8 *word)
{
  while (*s==' ' || *s=='\n')
    s++;
  while (*word) {
    if (ToUpper(*s)!=*word)
      return FALSE;
    s++;
    word++;
  }
  return TRUE;
}

U0 FiStatement(U8 *sql)
{
  Csqlite3 *db=fi_db[fi_cur];
  Csqlite3_stmt *st;
  U8 *p=sql,*tail;
  I64 rc,round,len;
  //preparing a PRAGMA may already do what it says
  if (!FiStarts(p,"PRAGMA") && !FiStarts(p,"EXPLAIN")) {
    FiExplain("EXPLAIN ",p);
    FiExplain("EXPLAIN QUERY PLAN ",p);
  }
  while (*p) {
    st=NULL;
    tail=NULL;
    rc=sqlite3_prepare_v2(db,p,-1,&st,&tail);
    len=-1;
    if (tail)
      len=tail-sql;
    TOut("tail %d stmt %d\n",len,st!=NULL);
    FiError("P",rc);
    if (rc)
      break;
    if (st) {
      FiHead(st);
      FiBind(st);
      FiSteps(st);
      for (round=0;round<fi_twice;round++) {
	TOut("reset %d\n",sqlite3_reset(st));
	FiSteps(st);
      }
      FiError("F",sqlite3_finalize(st));
      FiStatus;
    }
    if (!tail || tail==p)
      break;
    p=tail;
  }
}

I32 FiCallback(U8 *arg,I32 n,U8 **vals,U8 **names)
{
  I64 i;
  no_warn arg;
  TOut("cb");
  for (i=0;i<n;i++) {
    TOut(" ");
    FiStr(names[i]);
    TOut("=");
    FiStr(vals[i]);
  }
  TOut("\n");
  return 0;
}

U0 FiExec(U8 *sql)
{
  U8 *err=NULL;
  I64 rc=sqlite3_exec(fi_db[fi_cur],sql,&FiCallback,NULL,&err);
  TOut("exec %d ",rc);
  FiStr(err);
  TOut("\n");
  sqlite3_free(err);
  FiStatus;
}

U0 FiOpen()
{
  I64 i,rc;
  for (i=0;i<FI_CONNS;i++) {
    fi_db[i]=NULL;
    rc=sqlite3_open(FI_DB,&fi_db[i]);
    TOut("open %d\n",rc);
  }
  fi_cur=0;
}

U0 FiClose()
{
  I64 i;
  if (fi_late) {
    TOut("late-finalize %d\n",sqlite3_finalize(fi_late));
    fi_late=NULL;
  }
  for (i=0;i<FI_CONNS;i++)
    TOut("close %d\n",sqlite3_close(fi_db[i]));
}

U0 FiLateStep()
{
  if (fi_late) {
    FiSteps(fi_late);
    FiHead(fi_late);
    FiError("F",sqlite3_finalize(fi_late));
    fi_late=NULL;
  }
}

U0 FiNew()
{//A new database: first the files as they are now, as their length and hash.
  U8 *names[3],*data,*journal;
  I64 i,size;
  names[0]=FI_DB;
  names[1]="C:/Temp/Two.db";
  names[2]="C:/Temp/Copy.db";
  FiClose;
  for (i=0;i<3;i++) {
    data=NULL;
    size=0;
    if (FileFind(names[i]))
      data=FileRead(names[i],&size);
    if (size)
      TOut("db %d %d %X\n",i,size,THash(data,size));
    else
      TOut("db %d -\n",i);
    Free(data);
    Del(names[i],FALSE,FALSE,FALSE);
    journal=MStrPrint("%s-journal",names[i]);
    Del(journal,FALSE,FALSE,FALSE);
    Free(journal);
  }
  FiOpen;
}

I64 FiNow(Csqlite3_vfs *vfs,I64 *out)
{
  no_warn vfs;
  *out=2461405*86400000;
  return 0;
}

#include "C:/Temp/Stress"

U0 FiLine(U8 *cmd,U8 *sql)
{
  I64 len,rc;
  U8 *tail=NULL,word[2200];
  if (cmd[0]=='S' || cmd[0]=='E') {
    FiText(sql,&len);
    if (cmd[0]=='S')
      FiStatement(sql);
    else
      FiExec(sql);
    FiLateStep;
    while (fi_nval)
      Free(fi_val[--fi_nval]);
    fi_twice=0;
  } else if (cmd[0]=='L') {
    FiText(sql,&len);
    fi_late=NULL;
    rc=sqlite3_prepare_v2(fi_db[fi_cur],sql,-1,&fi_late,&tail);
    FiError("P",rc);
  } else if (cmd[0]=='B') {
    while (fi_nval<32 && TWord(word))
      fi_val[fi_nval++]=StrNew(word);
  } else if (cmd[0]=='T')
    fi_twice=1;
  else if (cmd[0]=='C')
    fi_cur=TNum;
  else if (cmd[0]=='O') {
    FiClose;
    FiOpen;
  } else if (cmd[0]=='N')
    FiNew;
  else
    FiExtra(cmd);
}

U0 FiMain()
{
  U8 cmd[2200],*sql,*lo,*hi,*low;
  I64 n=0,i,used,allocs;
  CTaskStk *stk=Fs->stk;
  I32 cur=0,high=0;
  F64 t0;
  if (FileFind("C:/Temp/Oom.TXT"))
    FiMemHook;
  i=sqlite3_initialize;
  if (FileFind("C:/Temp/Seed.TXT"))
    sh_seed=Str2I64(FileRead("C:/Temp/Seed.TXT"));
  ShInit;
  sh_vfs.iVersion=2;
  sh_vfs.xCurrentTimeInt64=&FiNow;
  sqlite3_randomness(0,NULL);		//seed again, from the shim
  fi_a=MAlloc(FI_BUF);
  sql=MAlloc(FI_BUF);
  TStart("C:/Temp/Ops.TXT");
  TOut("# init %d\n",i);
  sqlite3_status(9,&cur,&high,0);	//SQLITE_STATUS_MALLOC_COUNT
  allocs=cur;
  used=TUsed;
  //paint the free part of the stack
  lo=&stk->stk_base;
  hi=lo+stk->stk_size;
  MemSet(lo,0xA5,GetRSP-lo-0x200);
  t0=tS;
  FiOpen;
  while (*t_in) {
    if (TWord(cmd)) {
      n++;
      TOut("say %d\n",n);
      SqSerial("cmd %d\n",n);
      try
	FiLine(cmd,sql);
      catch {
	//a live assert, or a fault inside SQLite: the script can't go on
	TOut("THROW line %d %X\n",n,Fs->except_ch);
	Fs->catch_except=TRUE;
	while (*t_in)
	  t_in++;
      }
    }
    TEndLine;
  }
  FiClose;
  TOut("# run %5.2f s, %d rows\n",tS-t0,fi_rows);
  low=lo;
  while (low<hi && *low==0xA5)
    low++;
  TOut("# stack %d of %d\n",hi-low,stk->stk_size);
  sqlite3_status(9,&cur,&high,0);
  TOut("# files %d\n",FiFiles);
  TOut("allocs %d\n",cur-allocs);
  TOut("# heap %d\n",TUsed-used);
  TOut("# shutdown %d\n",sqlite3_shutdown);
  TOut("# heap after shutdown %d\n",TUsed-used);
  TOut("# opcodes");
  FiOpcodes;
  TOut("\nEND %d\n",n);
  TSave("C:/Temp/Test.TXT");
}

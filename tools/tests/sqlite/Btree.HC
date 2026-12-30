//Btree.HC - step 11, the B-tree functions (btree.py): a script of calls, one a line, each answered
//with a line. btree.py makes the script while it runs the same calls on the original's btree.c,
//and compares line by line. Both sides must do exactly the same things: every guard here (a
//cursor that may not be used, no write transaction) is the same in btree.py's Yard.
//
//A "slot" is a database: a connection from sqlite3_open(":memory:") whose main B-tree is swapped
//for the one opened on the file, so that btree.c and backup.c find everything a connection has.

#include "C:/Temp/Sq/Files"
#include "C:/Temp/TLib"
#include "C:/Temp/VfsShim"

#define BT_N	4		//slots
#define CU_N	10		//cursors
#define BT_BUF	0x40000		//the largest key or data

//kinds of tree
#define KD_INT	0		//integer keys: CREATE TABLE t(a INTEGER PRIMARY KEY,v)
#define KD_BLOB	1		//WITHOUT ROWID, the key a blob
#define KD_TEXT	2		//                       a text
#define KD_NUM	3		//                       an integer
#define KD_IDX	4		//an index on (b), its entries (b,rowid)

class CSlot
{
  Csqlite3 *db;
  CBtree *bt;
  CBtree *mem;			//the :memory: B-tree the connection came with
};

class CCur
{
  CBtCursor *c;
  I64 slot,kind,stale;		//stale: only FIRST, LAST and the seeks may follow
  CKeyInfo *ki;
  CUnpackedRecord *rec;
};

CSlot bs[BT_N];
CCur cu[CU_N];
CCur *bt_c;			//the cursor of the command
U8 *bt_key,*bt_data,*bt_read,*bt_rec;
Csqlite3_backup *bt_bk;
I64 bt_walk_max=100000;
Bool bt_echo=FALSE;		//every command to the serial port first, to find a crash

U8 *THex(U8 *out,I64 *len)
{//The next word, pairs of hex digits, into out.
  I64 n=0,a,b;
  while (*t_in==' ')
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
  *len=n;
  return out;
}

//---- records, as btree.py's record()

I64 RecIntType(I64 v)
{
  if (v>=-128 && v<=127)
    return 1;
  if (v>=-32768 && v<=32767)
    return 2;
  if (v>=-8388608 && v<=8388607)
    return 3;
  if (v>=-2147483648 && v<=2147483647)
    return 4;
  return 6;
}

I64 RecIntLen(I64 type)
{
  if (type<=4)
    return type;
  return 8;
}

I64 MkRec(U8 *out,I64 nf,I64 *type,U8 **ptr,I64 *len,I64 *num)
{//A record: header size, a serial type for each field, the fields. type: 0 NULL, 1 integer
//(num), 12 blob, 13 text (ptr, len).
  I64 i,j,h=0,hs,st[4],n,at;
  for (i=0;i<nf;i++) {
    if (type[i]==1)
      st[i]=RecIntType(num[i]);
    else if (type[i]>=12)
      st[i]=type[i]+2*len[i];
    else
      st[i]=0;
    h+=sqlite3VarintLen(st[i]);
  }
  hs=h+1;
  while (hs!=h+sqlite3VarintLen(hs))
    hs=h+sqlite3VarintLen(hs);
  at=sqlite3PutVarint(out,hs);
  for (i=0;i<nf;i++)
    at+=sqlite3PutVarint(out+at,st[i]);
  for (i=0;i<nf;i++) {
    if (type[i]==1) {
      n=RecIntLen(st[i]);
      for (j=n-1;j>=0;j--)
	out[at++]=num[i]>>(8*j)&255;
    } else if (type[i]>=12) {
      MemCpy(out+at,ptr[i],len[i]);
      at+=len[i];
    }
  }
  return at;
}

I64 MkKey(U8 *out,I64 kind,I64 id,I64 seed,I64 len,I64 *type,U8 **ptr,I64 *flen,I64 *num)
{//Field 0 of a WITHOUT ROWID key; it starts with the number id, so that different ids are
//different keys.
  I64 i,n;
  if (kind==KD_NUM) {
    type[0]=1;
    num[0]=(id-2000)*1000003;
    return 0;
  }
  if (kind==KD_TEXT) {
    n=id;
    for (i=7;i>=0;i--) {
      out[i]='0'+n%10;
      n/=10;
    }
    for (i=0;i<len;i++)
      out[8+i]='a'+(seed+i)%26;
    type[0]=13;
    flen[0]=8+len;
  } else {
    for (i=0;i<4;i++)
      out[i]=id>>(24-8*i)&255;
    TPattern(out+4,len,seed);
    type[0]=12;
    flen[0]=4+len;
  }
  ptr[0]=out;
  return 0;
}

I64 MkWrRec(I64 kind,I64 id,I64 kseed,I64 klen,I64 vseed,I64 vlen,I64 nf)
{//The record of a WITHOUT ROWID row (nf 2), or of its key alone (nf 1), in bt_rec.
  I64 type[2],flen[2],num[2];
  U8 *ptr[2];
  MkKey(bt_key,kind,id,kseed,klen,type,ptr,flen,num);
  if (nf>1) {
    TPattern(bt_data,vlen,vseed);
    type[1]=12;
    ptr[1]=bt_data;
    flen[1]=vlen;
  }
  return MkRec(bt_rec,nf,type,ptr,flen,num);
}

I64 MkIdxRec(U8 *b,I64 blen,I64 rowid)
{//An index entry (b,rowid), in bt_rec.
  I64 type[2],flen[2],num[2];
  U8 *ptr[2];
  type[0]=12;
  ptr[0]=b;
  flen[0]=blen;
  type[1]=1;
  num[1]=rowid;
  return MkRec(bt_rec,2,type,ptr,flen,num);
}

U0 CuUnpack(CCur *u,I64 n,U8 *key,I64 nf)
{//The key unpacked, for a seek; nf 0: as many fields as it has.
  u->rec->nField=u->ki->nAllField+1;
  u->rec->default_rc=0;
  u->rec->eqSeen=0;		//nothing else sets it
  sqlite3VdbeRecordUnpack(n,key,u->rec);
  if (nf)
    u->rec->nField=nf;
}

I64 MkRow(I64 vseed,I64 vlen,I64 nzero)
{//The record (NULL,v) of a row of an integer-key table, in bt_rec. The last nzero bytes of v
//are zero and left out: CBtreePayload's nZero says so. The result is the length without them.
  I64 type[2],flen[2],num[2];
  U8 *ptr[2];
  TPattern(bt_data,vlen,vseed);
  MemSet(bt_data+vlen,0,nzero);
  type[0]=0;
  type[1]=12;
  ptr[1]=bt_data;
  flen[1]=vlen+nzero;
  return MkRec(bt_rec,2,type,ptr,flen,num)-nzero;
}

//---- reading

U64 THashAdd(U64 h,U64 x)
{
  return (h^x)*0x100000001B3;
}

Bool CuRestore(CCur *u,I64 *rc)
{//FALSE: the cursor is not on a row.
  I32 diff=0;
  *rc=0;
  if (sqlite3BtreeCursorHasMoved(u->c))
    *rc=sqlite3BtreeCursorRestore(u->c,&diff);
  return !*rc && sqlite3BtreeCursorIsValidNN(u->c);
}

U0 CuKey(CCur *u)
{//What the cursor is on.
  I64 rc,size,key=0,off,amt,got,r2,r3;
  U32 local=0;
  U8 *p;
  U64 h1=0,h2=0,h3=0;
  if (u->stale) {
    TOut("stale\n");
    return;
  }
  if (!CuRestore(u,&rc)) {
    TOut("eof %d\n",rc);
    return;
  }
  if (u->kind==KD_INT)
    key=sqlite3BtreeIntegerKey(u->c);
  size=sqlite3BtreePayloadSize(u->c);
  if (size>BT_BUF) {		//only a damaged file says so
    TOut("big %d\n",size);
    return;
  }
  p=sqlite3BtreePayloadFetch(u->c,&local);
  if (local<=BT_BUF && p)
    h3=THash(p,local);
  //a piece in the middle first (this fills the list of overflow pages), then all
  off=size/3;
  amt=size-off;
  if (amt>700)
    amt=700;
  r2=0;
  if (amt>0) {
    r2=sqlite3BtreePayload(u->c,off,amt,bt_read);
    if (!r2)
      h2=THash(bt_read,amt);
  }
  r3=sqlite3BtreePayload(u->c,0,size,bt_read);
  if (!r3)
    h1=THash(bt_read,size);
  got=size-5;
  if (got<0)
    got=0;
  if (!sqlite3BtreePayload(u->c,got,size-got,bt_read))
    h2=THashAdd(h2,THash(bt_read,size-got));
  TOut("k %d %d %X %d %X %d %X\n",key,size,h1,local,h3,r2|r3,h2);
}

U0 CuWalk(CCur *u,I64 back)
{//Every row, forwards or backwards: how many, and one hash of keys and payloads.
  I32 res=0;
  I64 rc,n=0,size;
  U64 h=0;
  if (back)
    rc=sqlite3BtreeLast(u->c,&res);
  else
    rc=sqlite3BtreeFirst(u->c,&res);
  u->stale=0;
  if (!rc && res)
    rc=SQLITE_DONE;
  while (!rc && n<bt_walk_max) {
    if (u->kind==KD_INT)
      h=THashAdd(h,sqlite3BtreeIntegerKey(u->c));
    size=sqlite3BtreePayloadSize(u->c);
    h=THashAdd(h,size);
    if (size<=BT_BUF) {
      rc=sqlite3BtreePayload(u->c,0,size,bt_read);
      if (!rc)
	h=THashAdd(h,THash(bt_read,size));
    }
    n++;
    if (!rc) {
      if (back)
	rc=sqlite3BtreePrevious(u->c,0);
      else
	rc=sqlite3BtreeNext(u->c,0);
    }
  }
  TOut("walk %d %d %X\n",rc,n,h);
}

//---- changes

Bool CuWritable(CCur *u)
{
  return sqlite3BtreeTxnState(bs[u->slot].bt)==2;
}

I64 CuSeekWr(CCur *u,I64 n,U8 *key,I32 *res)
{//Seek a WITHOUT ROWID or index entry by its key fields.
  CuUnpack(u,n,key,u->ki->nKeyField);
  return sqlite3BtreeIndexMoveto(u->c,u->rec,res);
}

I64 CuInsert(CCur *u,I64 rowid,U8 *data,I64 ndata,I64 nzero,I64 flags,I64 mode)
{//Insert. mode 0: the cursor isn't placed first; 1: a seek, its result passed on; 2: if the key
//is past the last one, BTREE_APPEND. For other trees than KD_INT the key is bt_rec (ndata).
  CBtreePayload x;
  I32 res=0,hint=0;
  I64 rc=0,size,m;
  MemSet(&x,0,sizeof(CBtreePayload));
  if (u->kind==KD_INT) {
    x.nKey=rowid;
    x.pData=data;
    x.nData=ndata;
    x.nZero=nzero;
  } else {
    x.pKey=data;
    x.nKey=ndata;
    //what VDBE gives: the unpacked key, so that an entry with the same key is replaced
    CuUnpack(u,ndata,data,u->ki->nKeyField);
    x.aMem=u->rec->aMem;
    x.nMem=u->ki->nKeyField;
  }
  if (mode==1) {
    if (u->kind==KD_INT)
      rc=sqlite3BtreeTableMoveto(u->c,rowid,0,&res);
    else
      rc=sqlite3BtreeIndexMoveto(u->c,u->rec,&res);
    hint=res;
  } else if (mode==2) {
    rc=sqlite3BtreeLast(u->c,&res);
    if (!rc && !res) {
      if (u->kind==KD_INT) {
	if (sqlite3BtreeIntegerKey(u->c)<rowid)
	  hint=-1;
      } else {
	size=sqlite3BtreePayloadSize(u->c);
	if (size<=BT_BUF) {
	  rc=sqlite3BtreePayload(u->c,0,size,bt_read);
	  if (!rc && sqlite3VdbeRecordCompare(size,bt_read,u->rec)<0)
	    hint=-1;
	  u->rec->errCode=0;
	}
      }
      if (hint)
	flags|=BTREE_APPEND;
    }
  }
  //The function's contract for BTREE_SAVEPOSITION: no seek result for a table; for the other
  //trees the cursor must already be on the entry.
  if (flags&BTREE_SAVEPOSITION) {
    if (u->kind==KD_INT)
      hint=0;
    else if (mode!=1 || hint)
      flags&=~BTREE_SAVEPOSITION;
  }
  m=flags&BTREE_SAVEPOSITION;
  if (!rc)
    rc=sqlite3BtreeInsert(u->c,&x,flags,hint);
  u->stale=!m || rc;
  return rc;
}

I64 CuDelete(CCur *u,I64 flags)
{//-1: the cursor is on no row.
  I64 rc;
  if (u->stale || !CuRestore(u,&rc))
    return -1;
  rc=sqlite3BtreeDelete(u->c,flags);
  u->stale=!(flags&BTREE_SAVEPOSITION) || rc;
  return rc;
}

//---- the big run: a table (rowid,b,c) and an index on b

U0 BigB(I64 rowid,U8 *b,I64 *blen)
{//b of a row: its first bytes scatter the rows over the index.
  I64 h=rowid*2654435761&0xFFFFFFFF,i;
  for (i=0;i<4;i++)
    b[i]=h>>(24-8*i)&255;
  *blen=4+rowid*7%24;
  TPattern(b+4,*blen-4,rowid);
}

I64 BigLen(I64 rowid,I64 ver)
{//Length of c: mostly small, one row in 97 up to 100,000 bytes.
  if (!(rowid%97))
    return (rowid*37+ver*1009)%100001;
  return (rowid*31+ver*7)%180;
}

I64 BigRow(I64 rowid,I64 ver)
{//The table's record (NULL,b,c) in bt_rec.
  I64 type[3],flen[3],num[3],blen;
  U8 *ptr[3],b[64];
  BigB(rowid,b,&blen);
  type[0]=0;
  type[1]=12;
  ptr[1]=b;
  flen[1]=blen;
  type[2]=12;
  flen[2]=BigLen(rowid,ver);
  TPattern(bt_data,flen[2],rowid*3+ver);
  ptr[2]=bt_data;
  return MkRec(bt_rec,3,type,ptr,flen,num);
}

U0 CmdBig(U8 *cmd)
{//BIG ct ci from count step: put rows in. BIGDEL: take them out. BIGUPD: new c, same b.
  CCur *t=&cu[TNum],*x=&cu[TNum];
  I64 from=TNum,count=TNum,step=TNum,i,n,rc=0,blen,done=0;
  U8 b[64];
  I32 res;
  if (!t->c || !x->c || !CuWritable(t)) {
    TOut("notxn\n");
    return;
  }
  for (i=0;i<count && !rc;i++) {
    n=from+i*step;
    BigB(n,b,&blen);
    if (!StrCmp(cmd,"BIG")) {
      rc=CuInsert(t,n,bt_rec,BigRow(n,0),0,0,i&1);
      if (!rc)
	rc=CuInsert(x,0,bt_rec,MkIdxRec(b,blen,n),0,0,0);
      done++;
    } else if (!StrCmp(cmd,"BIGDEL")) {
      rc=sqlite3BtreeTableMoveto(t->c,n,0,&res);
      t->stale=0;
      if (!rc && !res) {
	rc=CuDelete(t,0);
	if (!rc)
	  rc=CuSeekWr(x,MkIdxRec(b,blen,n),bt_rec,&res);
	x->stale=0;
	if (!rc && !res) {
	  rc=CuDelete(x,0);
	  done++;
	}
      }
    } else {
      rc=sqlite3BtreeTableMoveto(t->c,n,0,&res);
      t->stale=0;
      if (!rc && !res) {
	rc=CuInsert(t,n,bt_rec,BigRow(n,1),0,0,1);
	done++;
      }
    }
    if (!((i+1)%5000))
      SqSerial("row %d\n",i+1);
  }
  TOut("%d %d\n",rc,done);
}

//---- slots and cursors

U0 SlOpen(I64 b)
{//O b path pagesize reserve autovac btflags cache journalmode
  U8 name[256],*z=NULL;
  I64 psize,reserve,av,flags,cache,mode,rc,vfsflags=0x106;
  CSlot *s=&bs[b];
  TWord(name);
  psize=TNum;
  reserve=TNum;
  av=TNum;
  flags=TNum;
  cache=TNum;
  mode=TNum;
  if (StrCmp(name,"-")) {
    z=CAlloc(StrLen(name)+8);		//the pager reads parameters behind the name
    StrCpy(z,name);
  } else
    vfsflags=0x21E;			//a temporary file of its own
  rc=sqlite3_open(":memory:",&s->db);
  if (!rc)
    rc=sqlite3BtreeOpen(&sh_vfs,z,s->db,&s->bt,flags,vfsflags);
  Free(z);
  if (rc) {
    s->bt=NULL;
    sqlite3_close(s->db);
    s->db=NULL;
    TOut("%d\n",rc);
    return;
  }
  s->mem=s->db->aDb[0].pBt;
  s->db->aDb[0].pBt=s->bt;
  sqlite3BtreeSetCacheSize(s->bt,cache);
  rc=sqlite3BtreeSetPageSize(s->bt,psize,reserve,0);
  sqlite3BtreeSetAutoVacuum(s->bt,av);
  mode=sqlite3PagerSetJournalMode(sqlite3BtreePager(s->bt),mode);
  TOut("%d %d %d %d %d\n",rc,sqlite3BtreeGetPageSize(s->bt),sqlite3BtreeGetAutoVacuum(s->bt),
	mode,sqlite3BtreeIsReadonly(s->bt));
}

U0 CuClose(I64 i)
{
  CCur *u=&cu[i];
  if (!u->c)
    return;
  sqlite3BtreeCloseCursor(u->c);
  Free(u->c);
  if (u->rec)
    sqlite3DbFree(bs[u->slot].db,u->rec);
  if (u->ki)
    sqlite3KeyInfoUnref(u->ki);
  MemSet(u,0,sizeof(CCur));
}

U0 SlClose(I64 b)
{
  CSlot *s=&bs[b];
  I64 i,rc;
  if (!s->db) {
    TOut("-\n");
    return;
  }
  for (i=0;i<CU_N;i++)
    if (cu[i].c && cu[i].slot==b)
      CuClose(i);
  s->db->aDb[0].pBt=s->mem;
  rc=sqlite3BtreeClose(s->bt);
  i=sqlite3_close(s->db);
  s->db=NULL;
  s->bt=NULL;
  TOut("%d %d\n",rc,i);
}

U0 CuOpen(I64 i)
{//CUR c b root wr kind desc
  I64 b=TNum,root=TNum,wr=TNum,kind=TNum,desc=TNum,rc;
  CCur *u=&cu[i];
  CSlot *s=&bs[b];
  CuClose(i);
  if (!s->bt || !sqlite3BtreeTxnState(s->bt) || (wr && sqlite3BtreeTxnState(s->bt)!=2)) {
    TOut("notxn\n");
    return;
  }
  u->slot=b;
  u->kind=kind;
  u->stale=1;
  u->c=CAlloc(sqlite3BtreeCursorSize());
  sqlite3BtreeCursorZero(u->c);
  if (kind!=KD_INT) {
    if (kind==KD_IDX)
      u->ki=sqlite3KeyInfoAlloc(s->db,2,0);
    else
      u->ki=sqlite3KeyInfoAlloc(s->db,1,1);
    u->ki->aSortFlags[0]=desc;
    u->rec=sqlite3VdbeAllocUnpackedRecord(u->ki);
  }
  if (wr)
    wr=BTREE_WRCSR;
  rc=sqlite3BtreeCursor(s->bt,root,wr,u->ki,u->c);
  TOut("%d\n",rc);
  if (rc)
    CuClose(i);
}

U0 CmdCheck(I64 b)
{//CHK b max n root...: PRAGMA integrity_check of the trees.
  I64 mx=TNum,n=TNum,i,rc;
  U32 *root=CAlloc(n*4+4);
  CMem *cnt=CAlloc(n*sizeof(CMem)+sizeof(CMem));
  U8 *msg=NULL,*p=cnt;
  I32 nerr=0;
  for (i=0;i<n;i++)
    root[i]=TNum;
  rc=sqlite3BtreeIntegrityCheck(bs[b].db,bs[b].bt,root,cnt,n,mx,&nerr,&msg);
  TOut("%d %d",rc,nerr);
  for (i=0;i<n;i++)
    TOut(" %d",sqlite3_value_int64((p+i*sizeof(CMem))(CMem *)));
  if (msg) {
    TOut(" %X ",THash(msg,StrLen(msg)));
    for (i=0;msg[i] && i<60;i++)
      if (msg[i]=='\n' || msg[i]=='$$')
	TOut("|");
      else
	TOut("%c",msg[i]);
    sqlite3_free(msg);
  }
  TOut("\n");
  Free(root);
  Free(cnt);
}

U0 FileHash(U8 *name)
{
  U8 *d;
  I64 size=0;
  CDirEntry de;
  if (FileFind(name,&de,FUF_JUST_FILES)) {
    Free(de.full_name);
    d=FileRead(name,&size);
    TOut("%d %X\n",size,THash(d,size));
    Free(d);
  } else
    TOut("none\n");
}

//---- one line

U0 BtCursorCmd(U8 *cmd)
{
  I64 i=TNum,k,n,rc=0,a,d,e,f,g,h;
  I32 res=0;
  CCur *u=&cu[i];
  if (!StrCmp(cmd,"CUR")) {
    CuOpen(i);
    return;
  }
  if (!u->c) {
    TOut("nocur\n");
    return;
  }
  if (!StrCmp(cmd,"CC")) {
    CuClose(i);
    TOut("ok\n");
  } else if (!StrCmp(cmd,"FIRST") || !StrCmp(cmd,"LAST")) {
    if (*cmd=='F')
      rc=sqlite3BtreeFirst(u->c,&res);
    else
      rc=sqlite3BtreeLast(u->c,&res);
    u->stale=rc!=0;
    TOut("%d %d\n",rc,res);
  } else if (!StrCmp(cmd,"NEXT") || !StrCmp(cmd,"PREV")) {
    if (u->stale) {
      TOut("stale\n");
      return;
    }
    if (*cmd=='N')
      rc=sqlite3BtreeNext(u->c,0);
    else
      rc=sqlite3BtreePrevious(u->c,0);
    u->stale=rc && rc!=SQLITE_DONE;
    TOut("%d %d\n",rc,sqlite3BtreeEof(u->c));
  } else if (!StrCmp(cmd,"EMPTY")) {
    if (sqlite3BtreeCursorIsValidNN(u->c)) {	//the original never asks then (NEVER())
      TOut("valid\n");
      return;
    }
    rc=sqlite3BtreeIsEmpty(u->c,&res);
    u->stale=1;
    TOut("%d %d\n",rc,res);
  } else if (!StrCmp(cmd,"KEY")) {
    CuKey(u);
  } else if (!StrCmp(cmd,"WALK")) {
    CuWalk(u,TNum);
  } else if (!StrCmp(cmd,"SEEK")) {	//SEEK c key bias
    k=TNum;
    a=TNum;
    rc=sqlite3BtreeTableMoveto(u->c,k,a,&res);
    u->stale=rc!=0;
    n=0;
    if (res<0)
      n=-1;
    if (res>0)
      n=1;
    TOut("%d %d\n",rc,n);
  } else if (!StrCmp(cmd,"ISEEK")) {	//ISEEK c id kseed klen fields
    k=TNum;
    a=TNum;
    d=TNum;
    e=TNum;
    n=MkWrRec(u->kind,k,a,d,0,0,1);
    CuUnpack(u,n,bt_rec,e);
    rc=sqlite3BtreeIndexMoveto(u->c,u->rec,&res);
    u->stale=rc!=0;
    n=0;
    if (res<0)
      n=-1;
    if (res>0)
      n=1;
    TOut("%d %d %d\n",rc,n,u->rec->eqSeen);
  } else if (!StrCmp(cmd,"HSEEK")) {	//HSEEK c fields hex: a seek for a whole record
    e=TNum;
    THex(bt_rec,&n);
    CuUnpack(u,n,bt_rec,e);
    rc=sqlite3BtreeIndexMoveto(u->c,u->rec,&res);
    u->stale=rc!=0;
    n=0;
    if (res<0)
      n=-1;
    if (res>0)
      n=1;
    TOut("%d %d\n",rc,n);
  } else if (!StrCmp(cmd,"INS")) {	//INS c rowid vseed vlen nzero flags mode
    k=TNum;
    a=TNum;
    d=TNum;
    e=TNum;
    f=TNum;
    g=TNum;
    if (!CuWritable(u)) {
      TOut("notxn\n");
      return;
    }
    n=MkRow(a,d,e);
    TOut("%d\n",CuInsert(u,k,bt_rec,n,e,f,g));
  } else if (!StrCmp(cmd,"IINS")) {	//IINS c id kseed klen vseed vlen flags mode
    k=TNum;
    a=TNum;
    d=TNum;
    e=TNum;
    f=TNum;
    g=TNum;
    h=TNum;
    if (!CuWritable(u)) {
      TOut("notxn\n");
      return;
    }
    n=MkWrRec(u->kind,k,a,d,e,f,2);
    TOut("%d\n",CuInsert(u,0,bt_rec,n,0,g,h));
  } else if (!StrCmp(cmd,"RAW")) {	//RAW c rowid hex: a row of sqlite_schema
    k=TNum;
    THex(bt_rec,&n);
    if (!CuWritable(u)) {
      TOut("notxn\n");
      return;
    }
    TOut("%d\n",CuInsert(u,k,bt_rec,n,0,0,1));
  } else if (!StrCmp(cmd,"DEL")) {
    a=TNum;
    if (!CuWritable(u)) {
      TOut("notxn\n");
      return;
    }
    TOut("%d\n",CuDelete(u,a));
  } else if (!StrCmp(cmd,"COUNT")) {
    k=0;
    rc=sqlite3BtreeCount(bs[u->slot].db,u->c,&k);
    u->stale=1;
    TOut("%d %d\n",rc,k);
  } else if (!StrCmp(cmd,"CLRC")) {
    if (!CuWritable(u)) {
      TOut("notxn\n");
      return;
    }
    rc=sqlite3BtreeClearTableOfCursor(u->c);
    u->stale=1;
    TOut("%d\n",rc);
  } else
    TOut("?? %s\n",cmd);
}

U0 CmdCopy()
{//XFER dst src: every row of src appended to dst with sqlite3BtreeTransferRow, as VACUUM does.
  CCur *d=&cu[TNum],*s=&cu[TNum];
  I32 res=0;
  I64 rc,n=0,key=0;
  CBtreePayload x;
  if (!d->c || !s->c || !CuWritable(d)) {
    TOut("notxn\n");
    return;
  }
  rc=sqlite3BtreeFirst(s->c,&res);
  s->stale=rc!=0;
  if (!rc && res)
    rc=SQLITE_DONE;
  while (!rc) {
    if (s->kind==KD_INT)
      key=sqlite3BtreeIntegerKey(s->c);
    rc=sqlite3BtreeLast(d->c,&res);
    if (!rc)
      rc=sqlite3BtreeTransferRow(d->c,s->c,key);
    if (!rc) {
      MemSet(&x,0,sizeof(CBtreePayload));
      x.nKey=key;
      rc=sqlite3BtreeInsert(d->c,&x,BTREE_PREFORMAT|BTREE_APPEND,-1);
    }
    if (!rc) {
      n++;
      rc=sqlite3BtreeNext(s->c,0);
    }
  }
  d->stale=1;
  TOut("%d %d\n",rc,n);
}

U0 BtLine(U8 *cmd)
{
  U8 a[256],b[256];
  I64 i,k,n,rc,rc2;
  U32 u,pg;
  I32 moved;
  CSlot *s;
  if (!StrCmp(cmd,"SAY")) {
    TWord(a);
    TWord(b);
    SqSerial("SQ-%s %s\n",a,b);
  } else if (!StrCmp(cmd,"O"))
    SlOpen(TNum);
  else if (!StrCmp(cmd,"X"))
    SlClose(TNum);
  else if (!StrCmp(cmd,"H")) {
    TWord(a);
    FileHash(a);
  } else if (!StrCmp(cmd,"ECHO")) {
    bt_echo=TNum;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"WALKMAX")) {
    bt_walk_max=TNum;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"TRACE")) {
    sh_trace=TNum;
    TOut("ok\n");
  } else if (!StrCmp(cmd,"TIME")) {
    k=tS*1000;
    TOut("# time %d ms\n",k);
  } else if (!StrCmp(cmd,"CUR") || !StrCmp(cmd,"CC") || !StrCmp(cmd,"FIRST") ||
	!StrCmp(cmd,"LAST") || !StrCmp(cmd,"NEXT") || !StrCmp(cmd,"PREV") || !StrCmp(cmd,"EMPTY") ||
	!StrCmp(cmd,"KEY") || !StrCmp(cmd,"WALK") || !StrCmp(cmd,"SEEK") || !StrCmp(cmd,"ISEEK") ||
	!StrCmp(cmd,"HSEEK") || !StrCmp(cmd,"INS") || !StrCmp(cmd,"IINS") || !StrCmp(cmd,"RAW") ||
	!StrCmp(cmd,"DEL") ||
	!StrCmp(cmd,"COUNT") || !StrCmp(cmd,"CLRC"))
    BtCursorCmd(cmd);
  else if (!StrCmp(cmd,"XFER"))
    CmdCopy;
  else if (!StrCmp(cmd,"BIG") || !StrCmp(cmd,"BIGDEL") || !StrCmp(cmd,"BIGUPD"))
    CmdBig(cmd);
  else if (!StrCmp(cmd,"BKS")) {	//BKS pages
    n=TNum;
    if (!bt_bk) {
      TOut("nobackup\n");
      return;
    }
    rc=sqlite3_backup_step(bt_bk,n);
    TOut("%d %d %d\n",rc,sqlite3_backup_remaining(bt_bk),sqlite3_backup_pagecount(bt_bk));
  } else if (!StrCmp(cmd,"BKF")) {
    TOut("%d\n",sqlite3_backup_finish(bt_bk));
    bt_bk=NULL;
  } else {
    i=TNum;
    if (i<0 || i>=BT_N) {
      TOut("?? %s\n",cmd);
      return;
    }
    s=&bs[i];
    if (!s->bt) {
      TOut("closed\n");
      return;
    }
    if (!StrCmp(cmd,"B")) {		//B b wrflag
      k=TNum;
      u=0;
      rc=sqlite3BtreeBeginTrans(s->bt,k,&u);
      TOut("%d %d %d\n",rc,sqlite3BtreeTxnState(s->bt),u);
    } else if (!StrCmp(cmd,"C")) {
      rc=sqlite3BtreeCommitPhaseOne(s->bt,NULL);
      rc2=-1;
      if (!rc)
	rc2=sqlite3BtreeCommitPhaseTwo(s->bt,0);
      TOut("%d %d\n",rc,rc2);
    } else if (!StrCmp(cmd,"R")) {	//R b tripcode writeonly
      k=TNum;
      n=TNum;
      rc=sqlite3BtreeRollback(s->bt,k,n);
      TOut("%d %d\n",rc,sqlite3BtreeTxnState(s->bt));
    } else if (!StrCmp(cmd,"STMT")) {
      n=TNum;
      if (sqlite3BtreeTxnState(s->bt)!=2) {
	TOut("notxn\n");
	return;
      }
      TOut("%d\n",sqlite3BtreeBeginStmt(s->bt,n));
    } else if (!StrCmp(cmd,"SP")) {	//SP b op index: 1 release, 2 roll back
      k=TNum;
      n=TNum;
      TOut("%d\n",sqlite3BtreeSavepoint(s->bt,k,n));
    } else if (!StrCmp(cmd,"INFO")) {
      TOut("%d %d %d %d %d %d\n",sqlite3BtreeGetPageSize(s->bt),sqlite3BtreeLastPage(s->bt),
	    sqlite3BtreeGetAutoVacuum(s->bt),sqlite3BtreeGetReserveNoMutex(s->bt),
	    sqlite3BtreeTxnState(s->bt),0);
    } else if (!StrCmp(cmd,"GM")) {
      k=TNum;
      if (!sqlite3BtreeTxnState(s->bt)) {
	TOut("notxn\n");
	return;
      }
      u=0;
      sqlite3BtreeGetMeta(s->bt,k,&u);
      TOut("%d\n",u);
    } else if (!StrCmp(cmd,"CHK")) {
      if (!sqlite3BtreeTxnState(s->bt)) {
	TOut("notxn\n");
	return;
      }
      CmdCheck(i);
    } else if (!StrCmp(cmd,"BK")) {	//BK dst src
      k=TNum;
      bt_bk=sqlite3_backup_init(s->db,"main",bs[k].db,"main");
      if (bt_bk)
	TOut("ok\n");
      else
	TOut("%d\n",sqlite3_errcode(s->db));
    } else if (sqlite3BtreeTxnState(s->bt)!=2) {
      TOut("notxn\n");
    } else if (!StrCmp(cmd,"MK")) {
      k=TNum;
      pg=0;
      rc=sqlite3BtreeCreateTable(s->bt,&pg,k);
      TOut("%d %d\n",rc,pg);
    } else if (!StrCmp(cmd,"DROP")) {
      for (k=0;k<CU_N;k++)
	if (cu[k].c && cu[k].slot==i)
	  CuClose(k);
      moved=0;
      rc=sqlite3BtreeDropTable(s->bt,TNum,&moved);
      TOut("%d %d\n",rc,moved);
    } else if (!StrCmp(cmd,"CLR")) {
      k=0;
      rc=sqlite3BtreeClearTable(s->bt,TNum,&k);
      TOut("%d %d\n",rc,k);
    } else if (!StrCmp(cmd,"SM")) {
      k=TNum;
      n=TNum;
      TOut("%d\n",sqlite3BtreeUpdateMeta(s->bt,k,n));
    } else if (!StrCmp(cmd,"VAC")) {
      TOut("%d\n",sqlite3BtreeIncrVacuum(s->bt));
    } else if (!StrCmp(cmd,"CPF")) {	//CPF dst src: sqlite3BtreeCopyFile
      k=TNum;
      TOut("%d\n",sqlite3BtreeCopyFile(s->bt,bs[k].bt));
    } else
      TOut("?? %s\n",cmd);
  }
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

U0 BtEcho()
{
  U8 line[80];
  I64 i;
  for (i=0;i<79 && t_in[i] && t_in[i]!='\n';i++)
    line[i]=t_in[i];
  line[i]=0;
  SqSerial("> %s\n",line);
}

U0 BtMain()
{
  U8 cmd[256];
  I64 before=0,n=0,i,depth;
  U8 *lo,*hi,*low;
  CTaskStk *stk=Fs->stk;
  MemSet(bs,0,BT_N*sizeof(CSlot));
  MemSet(cu,0,CU_N*sizeof(CCur));
  bt_bk=NULL;
  SqInitTables;
  i=sqlite3_initialize;
  ShInit;
  bt_key=MAlloc(BT_BUF);
  bt_data=MAlloc(BT_BUF);
  bt_read=MAlloc(BT_BUF);
  bt_rec=MAlloc(BT_BUF);
  TStart("C:/Temp/Ops.TXT");
  TOut("# init %d\n",i);
  //paint the free part of the stack
  lo=&stk->stk_base;
  hi=lo+stk->stk_size;
  MemSet(lo,0xA5,GetRSP-lo-0x200);
  while (*t_in) {
    if (bt_echo)
      BtEcho;
    if (TWord(cmd)) {
      try {
	if (!StrCmp(cmd,"MEMBASE")) {
	  before=TUsed;
	  TOut("ok\n");
	} else if (!StrCmp(cmd,"MEM"))
	  TOut("# mem %d %d\n",TUsed-before,OtFiles);
	else
	  BtLine(cmd);
      } catch {
	//a live assert, or a fault inside SQLite: the script can't go on
	TOut("THROW %s line %d\n",cmd,n);
	Fs->catch_except=TRUE;
	while (*t_in)
	  t_in++;
      }
    }
    TEndLine;
    n++;
    if (!(n%1000))
      SqSerial("cmd %d\n",n);
  }
  low=lo;
  while (low<hi && *low==0xA5)
    low++;
  depth=hi-low;
  TOut("# stack %d of %d\n",depth,stk->stk_size);
  TOut("END %d\n",n);
  TSave("C:/Temp/Test.TXT");
}

BtMain;

//Conv.HC - the in-system half of convtest.py: run the translated functions on the cases in
//C:/Temp/Cases.TXT and write one line of results for each to C:/Temp/Test.TXT. The host does
//the same with the original and compares.
//
//A case: a letter, then arguments separated by one blank. Numbers are in hex; strings are
//written as hex bytes, "-" for the empty one.

#include "C:/Temp/Sq/MakeSqlite"
#include "C:/Temp/ConvMem"

U8 *cv_in,*cv_out;

I64 CvDigit(I64 c)
{
  if (c>='a')
    return c-'a'+10;
  if (c>='A')
    return c-'A'+10;
  return c-'0';
}

I64 CvNum()
{//The next hex number.
  I64 n=0;
  while (*cv_in==' ')
    cv_in++;
  while (*cv_in && *cv_in!=' ' && *cv_in!='\n' && *cv_in!='\r')
    n=n<<4+CvDigit(*cv_in++);
  return n;
}

I64 CvStr(U8 *buf)
{//The next string into buf, with a zero after it. Returns its length.
  I64 n=0;
  while (*cv_in==' ')
    cv_in++;
  if (*cv_in=='-')
    cv_in++;
  else
    while (*cv_in && *cv_in!=' ' && *cv_in!='\n' && *cv_in!='\r') {
      buf[n++]=CvDigit(cv_in[0])<<4+CvDigit(cv_in[1]);
      cv_in+=2;
    }
  buf[n]=0;
  return n;
}

U0 CvOut(U8 *fmt,...)
{
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n=StrLen(s);
  MemCpy(cv_out,s,n+1);
  cv_out+=n;
  Free(s);
}

U0 CvHex(U8 *p,I64 n)
{
  I64 i;
  for (i=0;i<n;i++)
    CvOut("%02X",p[i]);
}

I64 CvVarint32(U8 *p,U32 *v)
{//As the original's macro: the function is only for numbers of two bytes and more.
  if (*p<0x80) {
    *v=*p;
    return 1;
  }
  return sqlite3GetVarint32(p,v);
}

U0 CvCase(I64 op)
{
  U8 buf[1024],b2[1024],bytes[64],*z,*zz;
  I64 i,n,m,rc,x,y,v64;
  U64 u64,got;
  U32 u32;
  I32 i32;
  F64 r;
  CFpDecode s;
  CBitvec *bv;
  CRowSet *rs;
  CSqHash hash;
  Csqlite3 *db;
  U8 *names[64];
  I32 prog[64];

  switch (op) {
    case 'H':				//strHash
      CvStr(buf);
      CvOut("%X",strHash(buf));
      break;
    case 'A':				//sqlite3AtoF
      CvStr(buf);
      v64=0x1234;
      MemCpy(&r,&v64,8);
      rc=sqlite3AtoF(buf,&r);
      MemCpy(&v64,&r,8);
      CvOut("%d %X",rc,v64);
      break;
    case 'F':				//sqlite3FpDecode
      v64=CvNum;
      x=SqI32(CvNum);
      y=SqI32(CvNum);
      MemCpy(&r,&v64,8);
      MemSet(&s,0,sizeof(CFpDecode));
      sqlite3FpDecode(&s,r,x,y);
      CvOut("%d %d ",s.sign,s.isSpecial);
      if (!s.isSpecial) {
	CvOut("%d %d ",s.n,s.iDP);
	CvHex(s.z,s.n);
      }
      break;
    case 'V':				//varints, from a number
      u64=CvNum;
      MemSet(bytes,0,64);
      n=sqlite3PutVarint(bytes,u64);
      CvOut("%d ",n);
      CvHex(bytes,n);
      m=sqlite3GetVarint(bytes,&got);
      CvOut(" %d %X",m,got);
      m=CvVarint32(bytes,&u32);
      CvOut(" %d %X %d",m,u32,sqlite3VarintLen(u64));
      sqlite3Put4byte(bytes,u64&0xFFFFFFFF);
      CvOut(" %X",sqlite3Get4byte(bytes));
      break;
    case 'G':				//varints, from any bytes
      MemSet(bytes,0,64);
      CvStr(bytes);
      m=sqlite3GetVarint(bytes,&got);
      CvOut("%d %X",m,got);
      m=CvVarint32(bytes,&u32);
      CvOut(" %d %X %X",m,u32,sqlite3Get4byte(bytes));
      break;
    case 'I':				//integer to text and back
      v64=CvNum;
      n=sqlite3Int64ToText(v64,buf);
      CvOut("%d %s",n,buf);
      y=0x55;
      rc=sqlite3Atoi64(buf,&y,n,SQLITE_UTF8);
      CvOut(" %d %X",rc,y);
      break;
    case 'N':				//text to integer, three ways
      n=CvStr(buf);
      y=0x55;
      rc=sqlite3Atoi64(buf,&y,n,SQLITE_UTF8);
      CvOut("%d %X",rc,y);
      i32=0x55;
      rc=sqlite3GetInt32(buf,&i32);
      CvOut(" %d %d",rc,i32);
      y=0x55;
      rc=sqlite3DecOrHexToI64(buf,&y);
      CvOut(" %d %X",rc,y);
      u32=0x55;
      rc=sqlite3GetUInt32(buf,&u32);
      CvOut(" %d %X %d",rc,u32,sqlite3Atoi(buf));
      break;
    case 'S':				//case-blind comparing
      CvStr(buf);
      CvStr(b2);
      x=CvNum;
      rc=sqlite3_stricmp(buf,b2);
      y=sqlite3_strnicmp(buf,b2,x);
      CvOut("%d %d %d",rc,y,sqlite3StrIHash(buf));
      break;
    case 'U':				//utf8
      CvStr(buf);
      x=SqI32(CvNum);
      CvOut("%d %d",sqlite3Utf8CharLen(buf,-1),sqlite3Utf8CharLen(buf,x));
      z=buf;
      while (*z)
	CvOut(" %X",sqlite3Utf8Read(&z));
      z=buf;
      if (*z) {
	rc=sqlite3Utf8ReadLimited(z,StrLen(z),&u32);
	CvOut(" %d %X",rc,u32);
      }
      break;
    case 'O':				//a character to utf8
      u32=CvNum;
      n=sqlite3AppendOneUtf8Character(buf,u32);
      CvOut("%d ",n);
      CvHex(buf,n);
      break;
    case 'L':				//logarithmic estimates
      u64=CvNum;
      x=SqI16(CvNum);
      y=SqI16(CvNum);
      v64=CvNum;
      MemCpy(&r,&v64,8);
      CvOut("%d %X %d %d",sqlite3LogEst(u64),sqlite3LogEstToInt(sqlite3LogEst(u64)),
	    sqlite3LogEstAdd(x,y),sqlite3LogEstFromDouble(r));
      break;
    case 'M':				//checked arithmetic
      x=CvNum;
      y=CvNum;
      v64=x;
      rc=sqlite3AddInt64(&v64,y);
      CvOut("%d %X",rc,v64);
      v64=x;
      rc=sqlite3SubInt64(&v64,y);
      CvOut(" %d %X",rc,v64);
      v64=x;
      rc=sqlite3MulInt64(&v64,y);
      CvOut(" %d %X %d",rc,v64,sqlite3AbsInt32(SqI32(x)));
      break;
    case 'R':				//random numbers, seeded with zeros
      x=CvNum;
      sqlite3_randomness(x,buf);
      CvHex(buf,x);
      break;
    case 'B':				//the original's own bit vector test
      x=SqI32(CvNum);
      n=0;
      while (*cv_in==' ') {
	prog[n++]=CvNum;
      }
      CvOut("%d",sqlite3BitvecBuiltinTest(x,prog));
      break;
    case 'T':				//bit vector: set, clear, look
      x=CvNum;				//size
      y=CvNum;				//number of operations
      v64=CvNum;				//seed
      bv=sqlite3BitvecCreate(x);
      m=0;
      for (i=0;i<y;i++) {
	v64=v64*6364136223846793005+1442695040888963407;
	n=((v64>>33)&0x7FFFFFFF)%x+1;
	if ((v64>>20)&7) {
	  if (sqlite3BitvecSet(bv,n))
	    CvOut("set failed ");
	} else
	  sqlite3BitvecClear(bv,n,buf);
	m=m*31+sqlite3BitvecTest(bv,((v64>>40)&0xFFFFF)%x+1);
      }
      for (i=1;i<=x;i++)
	m=m*31+sqlite3BitvecTest(bv,i);
      CvOut("%d %X",sqlite3BitvecSize(bv),m);
      sqlite3BitvecDestroy(bv);
      break;
    case 'W':				//row set
      y=CvNum;				//number of rows
      v64=CvNum;				//seed
      x=CvNum;				//range
      db=CAlloc(sizeof(Csqlite3));
      rs=sqlite3RowSetInit(db);
      for (i=0;i<y;i++) {
	v64=v64*6364136223846793005+1442695040888963407;
	sqlite3RowSetInsert(rs,((v64>>33)&0x7FFFFFFF)%x-x/2);
      }
      n=0;
      m=0;
      while (sqlite3RowSetNext(rs,&v64)) {
	m=m*31+v64;
	n++;
      }
      CvOut("%d %X",n,m);
      sqlite3RowSetClear(rs);
      //insert in batches and ask between them
      for (i=0;i<y;i++) {
	rc=sqlite3RowSetTest(rs,i/50,i*7%x);
	m=m*3+rc;
	sqlite3RowSetInsert(rs,i*13%x);
      }
      CvOut(" %X",m);
      sqlite3RowSetDelete(rs);
      Free(db);
      break;
    case 'K':				//hash table
      y=CvNum;				//number of names
      sqlite3HashInit(&hash);
      for (i=0;i<y;i++) {
	names[i]=CAlloc(64);
	CvStr(names[i]);
	zz=sqlite3HashInsert(&hash,names[i],i+1);
	CvOut("%d ",zz);
      }
      for (i=0;i<y;i++) {
	zz=sqlite3HashFind(&hash,names[i]);
	CvOut("%d ",zz);
	if (i%3==0) {
	  zz=sqlite3HashInsert(&hash,names[i],NULL);
	  CvOut("%d ",zz);
	}
      }
      for (i=0;i<y;i++)
	CvOut("%d ",sqlite3HashFind(&hash,names[i]));
      CvOut("%d",hash.count);
      sqlite3HashClear(&hash);
      for (i=0;i<y;i++)
	Free(names[i]);
      break;
    default:
      CvOut("unknown case");
  }
}

U0 CvRun()
{
  I64 size,op,n=0;
  U8 *cases=FileRead("C:/Temp/Cases.TXT",&size),*out=MAlloc(0x800000);
  cv_in=cases;
  cv_out=out;
  SqInitTables;
  while (*cv_in) {
    op=*cv_in++;
    CvCase(op);
    CvOut("\n");
    while (*cv_in && *cv_in++!='\n');
    n++;
  }
  FileWrite("C:/Temp/Test.TXT",out,cv_out-out);
  "%d cases done\n",n;
  Free(out);
  Free(cases);
}

CvRun;;

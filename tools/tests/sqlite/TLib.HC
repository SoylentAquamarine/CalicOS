//TLib.HC - what the jobs of step 10 share: reading a script of commands and writing results.
//A command is a line: a word, then numbers (decimal, may start with '-') or words.

U8 *t_in;		//the rest of the script
U8 *t_out,*t_end;	//the results
#define T_OUT_SIZE	0x6000000
Bool t_full=FALSE;	//results dropped: the list is cut off

U0 TStart(U8 *script)
{
  t_in=FileRead(script);
  t_out=MAlloc(T_OUT_SIZE);
  t_end=t_out;
  *t_end=0;
}

U0 TOut(U8 *fmt,...)
{
  U8 *s=StrPrintJoin(NULL,fmt,argc,argv);
  I64 n=StrLen(s);
  if (t_end+n<t_out+T_OUT_SIZE-1) {
    MemCpy(t_end,s,n+1);
    t_end+=n;
  } else if (!t_full) {
    t_full=TRUE;
    "ERROR: the results do not fit in T_OUT_SIZE\n";
  }
  Free(s);
}

U0 TSave(U8 *name)
{
  FileWrite(name,t_out,t_end-t_out);
}

U8 *TWord(U8 *buf)
{//The next word of this line into buf; NULL at the line's end.
  I64 n=0;
  while (*t_in==' ')
    t_in++;
  while (*t_in && *t_in!=' ' && *t_in!='\n' && n<250) {
    buf[n++]=*t_in;
    t_in++;
  }
  buf[n]=0;
  if (!n)
    return NULL;
  return buf;
}

I64 TNum(I64 dft=0)
{
  U8 buf[256];
  I64 n=0,i=0;
  if (!TWord(buf))
    return dft;
  if (buf[0]=='-')
    i=1;
  while (buf[i]) {
    n=n*10+buf[i]-'0';
    i++;
  }
  if (buf[0]=='-')
    return -n;
  return n;
}

U0 TEndLine()
{
  while (*t_in && *t_in!='\n')
    t_in++;
  if (*t_in)
    t_in++;
}

U0 TPattern(U8 *p,I64 len,I64 seed)
{//The same bytes as pattern() of step10.py.
  I64 i;
  for (i=0;i<len;i++)
    p[i]=seed*7+i*13+(i>>8)*31+(i>>16);
}

U64 THash(U8 *p,I64 len)
{//FNV-1a, 64 bits.
  U64 h=0xCBF29CE484222325;
  I64 i;
  for (i=0;i<len;i++) {
    h^=p[i];
    h*=0x100000001B3;
  }
  return h;
}

I64 TUsed()
{//Bytes of the task's heap in use: what a test must give back.
  return Fs->data_heap->used_u8s;
}
;;

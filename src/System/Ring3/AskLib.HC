//AskLib.HC - questions with a typed answer, for programs in ring 3. The system does the typing; what it
//means is worked out here. In ring 0 GetI64 gives the answer to the compiler, which a program can't have.
U8 *GetStr(U8 *msg=NULL,U8 *dft=NULL,I64 flags=0)
{//One line typed by the person, or dft if it is empty. Free it
  U8 *buf=CAlloc(R3_ASK_MAX);
  no_warn flags;
  if (msg) "" msg,dft;
  R3Sys(R3S_WIN,R3W_ASK,buf);
  if (!*buf && dft) {
    Free(buf);
    return StrNew(dft);
  }
  return buf;
}
U8 *PopUpFileName(U8 *dft=NULL,I64 dof_flags=0)
{//Let the person choose a file's name. NULL if they don't. It ends up in the program's own folder
  U8 *buf=CAlloc(R3_ASK_MAX);
  no_warn dof_flags;
  if (!dft) dft="";
  if (R3Sys(R3S_WIN,R3W_FNAME,dft,buf)==TRUE) return buf;
  Free(buf);
  return NULL;
}
Bool YorN()
{//Wait for Y or N
  I64 ch;
  "(y or n)? ";
  while (TRUE) {
    ch=ToUpper(GetChar(,FALSE));
    if (ch=='Y') {
      "YES\n";
      return TRUE;
    }
    if (ch=='N') {
      "NO\n";
      return FALSE;
    }
  }
}

U8 *r3_sum;		//What is still to be read of a sum
Bool r3_sum_ok;
U0 R3SumSkip()
{
  while (*r3_sum==CH_SPACE || *r3_sum=='\t') r3_sum++;
}
extern F64 R3SumAdd(I64 depth);
F64 R3SumOne(I64 depth)
{//A number, pi, or something in parentheses, with a sign or without
  F64 res;
  U8 *end;
  R3SumSkip;
  if (depth>50) {
    r3_sum_ok=FALSE;
    return 0;
  }
  if (*r3_sum=='-') {
    r3_sum++;
    return -R3SumOne(depth+1);
  }
  if (*r3_sum=='+') {
    r3_sum++;
    return R3SumOne(depth+1);
  }
  if (*r3_sum=='(') {
    r3_sum++;
    res=R3SumAdd(depth+1);
    R3SumSkip;
    if (*r3_sum==')') r3_sum++;
    else r3_sum_ok=FALSE;
    return res;
  }
  if (!StrNICmp(r3_sum,"pi",2)) {
    r3_sum+=2;
    return pi;
  }
  end=r3_sum;
  if (*r3_sum=='0' && ToUpper(r3_sum[1])=='X') res=Str2I64(r3_sum+2,16,&end);
  else if ('0'<=*r3_sum<='9' || *r3_sum=='.') res=Str2F64(r3_sum,&end);
  if (end==r3_sum) {
    r3_sum_ok=FALSE;
    return 0;
  }
  r3_sum=end;
  return res;
}
F64 R3SumMul(I64 depth)
{
  F64 res=R3SumOne(depth),d;
  I64 ch;
  while (TRUE) {
    R3SumSkip;
    ch=*r3_sum;
    if (ch!='*' && ch!='/') return res;
    r3_sum++;
    d=R3SumOne(depth);
    if (ch=='*') res*=d;
    else if (d) res/=d;
    else r3_sum_ok=FALSE;
  }
}
F64 R3SumAdd(I64 depth)
{
  F64 res=R3SumMul(depth);
  while (TRUE) {
    R3SumSkip;
    if (*r3_sum=='+') {
      r3_sum++;
      res+=R3SumMul(depth);
    } else if (*r3_sum=='-') {
      r3_sum++;
      res-=R3SumMul(depth);
    } else
      return res;
  }
}
Bool R3Sum(U8 *st,F64 *_res)
{//Work out what was typed: numbers, + - * / and parentheses. FALSE if it is anything else
  r3_sum=st;
  r3_sum_ok=TRUE;
  *_res=R3SumAdd(0);
  R3SumSkip;
  return r3_sum_ok && !*r3_sum;
}
I64 GetI64(U8 *msg=NULL,I64 dft=0,I64 lo=I64_MIN,I64 hi=I64_MAX)
{//Ask for a whole number from lo to hi
  U8 *st,*end;
  F64 d;
  I64 res;
  Bool okay;
  while (TRUE) {
    if (msg) "" msg,dft;
    st=GetStr;
    if (!*st) {
      Free(st);
      return dft;
    }
    res=Str2I64(st,10,&end);	//All 64 bits, if it is only a number
    if (end==st || *end) {
      if (okay=R3Sum(st,&d)) res=d;
    } else
      okay=TRUE;
    Free(st);
    if (okay && lo<=res<=hi) return res;
  }
}
F64 GetF64(U8 *msg=NULL,F64 dft=0,F64 lo=F64_MIN,F64 hi=F64_MAX)
{//Ask for a number from lo to hi
  U8 *st;
  F64 res;
  Bool okay;
  while (TRUE) {
    if (msg) "" msg,dft;
    st=GetStr;
    if (!*st) {
      Free(st);
      return dft;
    }
    okay=R3Sum(st,&res);
    Free(st);
    if (okay && lo<=res<=hi) return res;
  }
}
U8 *PopUpGetStr(U8 *header=NULL)
{//Ask in a small window. Free it
  U8 *buf=CAlloc(R3_ASK_MAX);
  if (!header) header="";
  R3Sys(R3S_WIN,R3W_ASKPOP,header,buf);
  return buf;
}
F64 PopUpGetF64(U8 *msg,F64 dft,F64 lo=F64_MIN,F64 hi=F64_MAX)
{//Ask for a number in a small window
  U8 *q=MStrPrint(msg,dft),*st;
  F64 res;
  Bool okay=FALSE;
  while (!okay) {
    st=PopUpGetStr(q);
    if (*st) {
      if (okay=R3Sum(st,&res))
	if (!(lo<=res<=hi)) okay=FALSE;
    } else {
      res=dft;
      okay=TRUE;
    }
    Free(st);
  }
  Free(q);
  return res;
}
I64 PopUpGetI64(U8 *msg,I64 dft,I64 lo=I64_MIN,I64 hi=I64_MAX)
{//Ask for a whole number in a small window
  U8 *q=MStrPrint(msg,dft),*st;
  F64 d;
  I64 res;
  Bool okay=FALSE;
  while (!okay) {
    st=PopUpGetStr(q);
    if (*st) {
      if (okay=R3Sum(st,&d)) {
	res=d;
	if (!(lo<=res<=hi)) okay=FALSE;
      }
    } else {
      res=dft;
      okay=TRUE;
    }
    Free(st);
  }
  Free(q);
  return res;
}
;

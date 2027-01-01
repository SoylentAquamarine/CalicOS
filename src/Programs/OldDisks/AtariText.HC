//AtariText.HC - makes Atari text and BASIC programs readable.

U8 *AtTextOf(U8 *src,I64 size,I64 *_size)
{//Atari text (ATASCII) as normal text: lines end with 9B there. NULL: this isn't text.
  I64 i,c,lines=0,odd=0;
  U8 *res;
  if (!size) return NULL;
  for (i=0;i<size;i++) {
    c=src[i];
    if (c==0x9B) lines++;
    else {
      if (c>=0x80) odd++;		//Bright letters: a few are fine
      c&=0x7F;
      if (c<CH_SPACE || c==0x7B || c==0x7D || c==0x7E) odd++;
    }
  }
  if (!lines || odd*10>size) return NULL;
  res=CAlloc(size+1);
  for (i=0;i<size;i++) {
    c=src[i];
    if (c==0x9B) c='\n';
    else {
      c&=0x7F;
      if (c==0x7F) c='\t';
      else if (c<CH_SPACE || c==0x60 || c==0x7B || c>0x7C) c='*';	//A drawing sign
    }
    res[i]=c;
  }
  *_size=size;
  return res;
}

#define AT_CMD_LET	54	//LET that wasn't typed
#define AT_CMD_ERROR	55
U8 *at_cmd="REM\0DATA\0INPUT\0COLOR\0LIST\0ENTER\0LET\0IF\0FOR\0NEXT\0GOTO\0GO TO\0GOSUB\0TRAP\0"
  "BYE\0CONT\0COM\0CLOSE\0CLR\0DEG\0DIM\0END\0NEW\0OPEN\0LOAD\0SAVE\0STATUS\0NOTE\0POINT\0XIO\0"
  "ON\0POKE\0PRINT\0RAD\0READ\0RESTORE\0RETURN\0RUN\0STOP\0POP\0?\0GET\0PUT\0GRAPHICS\0PLOT\0"
  "POSITION\0DOS\0DRAWTO\0SETCOLOR\0LOCATE\0SOUND\0LPRINT\0CSAVE\0CLOAD\0";

#define AT_OP_FIRST	0x12
#define AT_OP_EOL	0x16	//Not printed; the ~ holds its place
#define AT_OP_LAST	0x54
U8 *at_op=",\0$$\0:\0;\0~\0 GOTO \0 GOSUB \0 TO \0 STEP \0 THEN \0#\0<=\0<>\0>=\0<\0>\0=\0^\0*\0+\0-\0"
  "/\0 NOT \0 OR \0 AND \0(\0)\0=\0=\0<=\0<>\0>=\0<\0>\0=\0+\0-\0(\0(\0(\0(\0(\0,\0STR$$\0CHR$$\0"
  "USR\0ASC\0VAL\0LEN\0ADR\0ATN\0COS\0PEEK\0SIN\0RND\0FRE\0EXP\0LOG\0CLOG\0SQR\0SGN\0ABS\0INT\0"
  "PADDLE\0STICK\0PTRIG\0STRIG\0";

class CAtOut
{
  U8	*st;
  I64	n,max;
};

U0 AtPut(CAtOut *o,U8 *st)
{
  I64 len=StrLen(st);
  U8 *grown;
  if (o->n+len+1>o->max) {
    o->max=(o->n+len+1)*2+1024;
    grown=CAlloc(o->max);
    if (o->st) MemCpy(grown,o->st,o->n);
    Free(o->st);
    o->st=grown;
  }
  MemCpy(o->st+o->n,st,len+1);
  o->n+=len;
}

U0 AtPutRaw(CAtOut *o,U8 *src,I64 n)
{//Letters inside quotes, REM and DATA
  U8 st[2];
  st[1]=0;
  while (n-->0) {
    st[0]=*src++&0x7F;
    if (st[0]<CH_SPACE || st[0]==0x60 || st[0]==0x7B || st[0]>0x7C) st[0]='*';
    AtPut(o,st);
  }
}

U0 AtPutNum(CAtOut *o,U8 *b)
{//Atari numbers: a power of 100, and ten decimal digits, two in a byte
  I64 i,first=0,last=9,point;
  U8 dig[12],st[40],*p=st;
  if (!b[0]) {
    AtPut(o,"0");
    return;
  }
  for (i=0;i<5;i++) {
    dig[i*2]=(b[i+1]>>4)+'0';
    dig[i*2+1]=(b[i+1]&15)+'0';
  }
  point=((b[0]&0x7F)-63)*2;		//Digits before the point
  while (first<9 && dig[first]=='0') first++;
  while (last>first && dig[last]=='0') last--;
  if (b[0]&0x80) *p++='-';
  if (0<=point<=10) {
    for (i=first;i<point;i++) *p++=dig[i];
    if (last>=point) {
      if (first>=point) *p++='0';
      *p++='.';
      for (i=point;i<=last;i++) *p++=dig[i];
    }
    *p=0;
  } else {
    *p++=dig[first];
    if (last>first) {
      *p++='.';
      for (i=first+1;i<=last;i++) *p++=dig[i];
    }
    i=point-first-1;
    if (i<0) StrPrint(p,"E-%02d",-i);
    else StrPrint(p,"E+%02d",i);
  }
  AtPut(o,st);
}

U0 AtPutVar(CAtOut *o,U8 *p,U8 *end)
{//The last letter of a variable's name has its top bit set
  U8 st[2];
  Bool more=TRUE;
  st[1]=0;
  while (more && p<end) {
    st[0]=*p&0x7F;
    if (*p>=0x80) more=FALSE;
    if (st[0]!='(') AtPutRaw(o,st,1);	//An array's ( comes as a sign of its own
    p++;
  }
}

U8 *AtBasicOf(U8 *b,I64 size,I64 *_size)
{//A saved Atari BASIC program as a listing. NULL: this isn't one.
  I64 base,names_end,line,end,pos,stop,stmt,cmd,tok,num,n=0,i,last=-1;
  U8 *names[128],*p,st[16];
  CAtOut o;
  Bool more;
  if (size<20) return NULL;
  if (AtW(b)) return NULL;
  base=AtW(b+2)-14;			//Atari's address of the file's first byte
  if (base<0) return NULL;
  for (i=4;i<14;i+=2)			//Seven addresses, each at or after the one before
    if (AtW(b+i)<AtW(b+i-2)) return NULL;
  names_end=AtW(b+4)-base;
  line=AtW(b+8)-base;
  end=AtW(b+12)-base;
  if (line>=size || names_end>size) return NULL;
  if (end>size) end=size;
  MemSet(names,0,sizeof(names));
  p=b+14;
  while (p<b+names_end && n<128) {
    names[n++]=p;
    while (p<b+names_end && *p<0x80) p++;
    p++;
  }
  MemSet(&o,0,sizeof(CAtOut));
  while (line+3<=end) {
    num=AtW(b+line);
    stop=line+b[line+2];
    if (num>=32768 || num<=last || stop<=line+3 || stop>end) break;	//32768: SAVE itself
    last=num;
    StrPrint(st,"%d ",num);
    AtPut(&o,st);
    pos=line+3;
    more=TRUE;
    while (more && pos+1<stop) {
      stmt=line+b[pos++];		//Where this statement ends
      if (stmt<=pos || stmt>stop) stmt=stop;
      cmd=b[pos++];
      if (cmd<AT_CMD_LET) {
	AtPut(&o,LstSub(cmd,at_cmd));
	AtPut(&o," ");
      } else if (cmd==AT_CMD_ERROR)
	AtPut(&o,"ERROR-  ");
      if (cmd<2 || cmd==AT_CMD_ERROR) {	//REM and DATA: as typed
	i=pos;
	while (i<stmt && b[i]!=0x9B) i++;
	AtPutRaw(&o,b+pos,i-pos);
	more=FALSE;
      } else
	while (pos<stmt) {
	  tok=b[pos++];
	  if (tok>=0x80) {
	    if (names[tok-0x80]) AtPutVar(&o,names[tok-0x80],b+names_end);
	    else AtPut(&o,"?");
	  } else if (tok==0x0E) {
	    if (pos+6<=stmt) AtPutNum(&o,b+pos);
	    pos+=6;
	  } else if (tok==0x0F && pos<stmt) {
	    i=b[pos++];
	    if (pos+i>stmt) i=stmt-pos;
	    AtPut(&o,"\"");
	    AtPutRaw(&o,b+pos,i);
	    AtPut(&o,"\"");
	    pos+=i;
	  } else if (AT_OP_FIRST<=tok<=AT_OP_LAST && tok!=AT_OP_EOL)
	    AtPut(&o,LstSub(tok-AT_OP_FIRST,at_op));
	}
      pos=stmt;
    }
    AtPut(&o,"\n");
    line=stop;
  }
  if (last<0) {
    Free(o.st);
    return NULL;
  }
  *_size=o.n;
  return o.st;
}

U8 *ODReadable(CAtFile *f,I64 *_size)
{//A file as text that people can read, or NULL. Free it
  U8 *res=AtBasicOf(f->data,f->size,_size);
  if (!res) res=AtTextOf(f->data,f->size,_size);
  return res;
}

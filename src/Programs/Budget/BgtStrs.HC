#define SFT_GENERIC 1

//Old DD files use foreground commands and doubled dollar signs. New files are plain lines.
U8 **StrFileRead(U8 *name,I64 *_max_num,U8 **_colors=NULL,Bool accounts=FALSE)
{
  I64 i,n=0,color=BLACK;
  U8 *buf,*s,*line,*p,*dst,**res,*colors,*cmd;
  I64 c;
  *_max_num=0;
  if (!name) return CAlloc(sizeof(U8 *));
  if (!(buf=FileRead(name))) return NULL;
  n=StrOcc(buf,'\n')+1;
  res=CAlloc((n+1)*sizeof(U8 *));
  colors=CAlloc(n+1);
  s=buf;
  while (*s) {
    line=s;
    while (*s && *s!='\n') s++;
    if (*s) *s++=0;
    if (!*line) continue;
    if (!bgt_slot) {
      dst=p=line;
      while (*p) {
	if (*p==CH_CURSOR || *p==13) p++;
	else if (*p!='$$') *dst++=*p++;
	else if (p[1]=='$$') {
	  *dst++='$$';
	  p+=2;
	} else {
	  cmd=++p;
	  while (*p && *p!='$$') p++;
	  if (!*p) return NULL;
	  *p++=0;
	  if (!StrNCmp(cmd,"FG,",3)) cmd+=3;
	  if (!StrCmp(cmd,"FG")) color=BLACK;
	  else if ('0'<=*cmd<='9') color=Str2I64(cmd)&15;
	  else if ((c=DefineMatch(cmd,"ST_COLORS",LMF_EXACT))>=0) color=c;
	}
      }
      *dst=0;
      if (!*line) continue;
    }
    if (accounts) {
      i=*_max_num+1;
      if (bgt_slot) {
	color=Str2I64(line,,&line);
	if (*line++!=',') return NULL;
      }
    } else {
      i=Str2I64(line,,&line);
      if (*line++!=',') return NULL;
    }
    if (!(0<=i<=n) || res[i] || StrLen(line)>=512) return NULL;
    res[i]=StrNew(line);
    colors[i]=color&15;
    if (i>*_max_num) *_max_num=i;
  }
  Free(buf);
  if (_colors) *_colors=colors;
  else Free(colors);
  return res;
}

public U0 StrFileArrDel(U8 **a,I64 max_num)
{
  I64 i;
  for (i=0;i<=max_num;i++)
    Free(a[i]);
  Free(a);
}

public I64 StrFileAdd(U8 *st,I64 *_num,
	CHashTable *table,I64 color=COLOR_INVALID)
{
  CHashGeneric *tmph;
  if (!st) return 0;
  if (!(tmph=HashFind(st,table,SFT_GENERIC))) {
    tmph=CAlloc(sizeof(CHashGeneric));
    tmph->type=SFT_GENERIC;
    tmph->str=StrNew(st);
    tmph->user_data0=(*_num)++;
    HashAdd(tmph,table);
  }
  if (color!=COLOR_INVALID)
    tmph->user_data1=color;
  return tmph->user_data0;
}

I64 StrEntriesCompare(CHashGeneric *h1,CHashGeneric *h2)
{
  return h1->user_data0-h2->user_data0;
}

Bool StrFileWrite(U8 *name,CHashTable *table,Bool accounts=FALSE)
{
  I64 i,n=0,size=1,value;
  CHashGeneric *h,**a;
  U8 *buf,*dst;
  Bool ok;
  for (i=0;i<=table->mask;i++)
    for (h=table->body[i];h;h=h->next) {
      size+=StrLen(h->str)+24;
      n++;
    }
  a=CAlloc(n*sizeof(CHashGeneric *));
  n=0;
  for (i=0;i<=table->mask;i++)
    for (h=table->body[i];h;h=h->next) a[n++]=h;
  QSortI64(a,n,&StrEntriesCompare);
  dst=buf=CAlloc(size);
  for (i=0;i<n;i++) {
    h=a[i];
    value=h->user_data0;
    if (accounts) value=h->user_data1&15;
    StrPrint(dst,"%d,%s\n",value,h->str);
    dst+=StrLen(dst);
  }
  if (dst==buf) *dst++='\n';
  ok=FileWrite(name,buf,dst-buf);
  Free(buf);
  Free(a);
  return ok;
}

public U0 StrFileDel(CHashTable *table)
{
  I64 i;
  CHashGeneric *tmph,*tmph1;
  if (!table) return;
  for (i=0;i<=table->mask;i++) {
    tmph=table->body[i];
    while (tmph) {
      tmph1=tmph->next;
      Free(tmph->str);
      Free(tmph);
      tmph=tmph1;
    }
  }
  Free(table->body);
  Free(table);
}

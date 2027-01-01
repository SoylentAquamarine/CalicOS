//AllowWin.HC - Settings > Programs: what programs may always do, and taking it back
#define ALW_MAX	100

U8 *AlwLine(I64 num)
{//Line num of the list, without its end. NULL if there is none. Free it
  U8 *all,*st,*end,*res=NULL;
  if (!FileFind(R3_ALLOWED) || !(all=FileRead(R3_ALLOWED))) return NULL;
  for (st=all;*st && !res;st=end) {
    for (end=st;*end && *end!='\n';end++);
    if (*end) *end++=0;
    if (*st && !num--) res=StrNew(st);
  }
  Free(all);
  return res;
}

U0 AlwDel(U8 *line)
{//Take this one back. Programs that run now are asked again too
  U8 *all,*st,*end,*new,*tmp;
  if (FileFind(R3_ALLOWED) && (all=FileRead(R3_ALLOWED))) {
    new=StrNew("");
    for (st=all;*st;st=end) {
      for (end=st;*end && *end!='\n';end++);
      if (*end) *end++=0;
      if (*st && StrCmp(st,line)) {
	tmp=MStrPrint("%s%s\n",new,st);
	Free(new);
	new=tmp;
      }
    }
    FileWrite(R3_ALLOWED,new,StrLen(new));
    Free(new);
    Free(all);
  }
  r3_allow_gen++;
}

U8 *AlwKept(I64 num)
{//The list of files that a program remembers: number num of them. NULL if there is none. Free it. See Picked.HC
  CDirEntry *list=FilesFind("::/etc/Picked-*.TXT"),*d;
  U8 *res=NULL;
  for (d=list;d && !res;d=d->next)
    if (d->size>1 && !num--) res=StrNew(d->full_name);	//An empty one was taken back
  DirTreeDel(list);
  return res;
}

U8 *AlwKeptShow(U8 *file)
{//For people. Free it
  U8 *name=StrNew(StrFirstOcc(file,"-")+1),*buf,*st,*res;
  I64 n=0;
  *StrLastOcc(name,".")=0;
  if (buf=FileRead(file))
    for (st=buf;*st;st++)
      if (*st=='\n') n++;
  Free(buf);
  st=MStrPrint("%-24s remembers %d files you gave it",name,n);
  res=R3Exact(st);
  Free(st);
  Free(name);
  return res;
}

U8 *AlwShow(U8 *line)
{//"network CHECKSUM DATE NAME" for people. Free it
  U8 *what=StrNew(line),*st,*date,*name="?",*res;
  date="";
  for (st=what;*st && *st!=' ';st++);
  if (*st) {
    *st++=0;
    if (st=StrFirstOcc(st," ")) {
      date=++st;
      if (st=StrFirstOcc(st," ")) {
	*st++=0;
	name=st;
      }
    }
  }
  for (st=what;*st;st++)
    if (*st=='*') *st=' ';	//See R3Word
  st=MStrPrint("%-24s %-9s since %s",name,what,date);
  res=R3Exact(st);
  Free(st);
  Free(what);
  return res;
}

U0 AlwPic(CDC *dc,I64 x,I64 y,I64)
{//A window with a green tick
  I64 i;
  IcwBox(dc,x+12,y+4,40,34,BLACK);
  IcwBox(dc,x+13,y+5,38,32,WHITE);
  IcwBox(dc,x+13,y+5,38,7,BLUE);
  for (i=0;i<6;i++) IcwBox(dc,x+22+i,y+22+i,3,4,GREEN);
  for (i=0;i<12;i++) IcwBox(dc,x+28+i,y+27-i,3,4,GREEN);
}

U0 AlwStatus(U8 *st,I64)
{
  I64 n=0;
  U8 *line;
  while (n<ALW_MAX && (line=AlwLine(n))) {
    n++;
    Free(line);
  }
  if (!n) StrCpy(st,"Nothing allowed");
  else StrPrint(st,"%d allowed",n);
}

U0 AlwOpen(I64)
{
  CDoc *doc;
  U8 *line,*show,*ask;
  I64 i,n,m;
  do {
    doc=SetMenu("Programs","What you always allowed. Choose one to take it back.\n");
    for (n=0;n<ALW_MAX && (line=AlwLine(n));n++) {
      show=AlwShow(line);
      DocPrint(doc,"$$MU,\"%$$Q\",LE=%d,RE=%d$$\n",show,n+1,n+1);
      Free(show);
      Free(line);
    }
    for (m=0;m<ALW_MAX && (line=AlwKept(m));m++) {
      show=AlwKeptShow(line);
      DocPrint(doc,"$$MU,\"%$$Q\",LE=%d,RE=%d$$\n",show,1000+m,1000+m);
      Free(show);
      Free(line);
    }
    if (!n && !m) DocPrint(doc,"\nNothing so far. A program asks when it wants to use the network.\n");
    if ((i=SetMenuRun(doc))>=1000) {
      if (line=AlwKept(i-1000)) {
	show=AlwKeptShow(line);
	ask=MStrPrint("\n Forget its list? The files themselves stay.\n\n %Q\n\n",show);
	if (PopUpNoYes(ask)) {
	  FileWrite(line,"\n",1);
	  r3_kept_gen++;	//One that runs now forgets them too
	}
	Free(ask);
	Free(show);
	Free(line);
      }
    } else if (i)
      if (line=AlwLine(i-1)) {
	show=AlwShow(line);
	ask=MStrPrint("\n Take this back?\n\n %Q\n\n",show);
	if (PopUpNoYes(ask)) AlwDel(line);
	Free(ask);
	Free(show);
	Free(line);
      }
  } while (i);
}

SettingAdd("Programs","What they are allowed to do",&AlwPic,&AlwOpen,&AlwStatus);
;

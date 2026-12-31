//Reading the log (docs/LOGGING.md): dmesg; LogShow; LogText. LogFiles.HC writes the files.

#define LS_MAX		2000	//Lines shown, if nothing else is asked for
#define LS_TEXTS	(LW_FILES*(LW_KEEP_MAX+1)+1)

class CLsFilter
{
  I64	parts,		//A bit for each part, 0: all
	level,		//This and worse, -1: all
	lo,hi,		//Starts
	max;
  U8	from[20],to[20];	//"2026-12-31 15:26:07", empty: no limit
};

class CLsLine
{
  I64	start,num;
  U8	*st;
};

class CLsList
{
  CLsLine *l;
  I64	num,max;
};

U0 LsWhen(U8 *dst,CDate cdt)
{
  CDateStruct ds;
  Date2Struct(&ds,cdt+local_time_offset);
  LwFmt(dst,20,"%04d-%02d-%02d %02d:%02d:%02d",ds.year,ds.mon,ds.day_of_mon,ds.hour,ds.min,ds.sec);
}

Bool LsWord(CLsFilter *f,U8 *w)
{//One word of what is asked for
  I64 i,n;
  U8 *e;
  if ((i=LstMatch(w,log_level_names,LMF_EXACT))>=0) f->level=i;
  else if ((i=LstMatch(w,log_part_names,LMF_EXACT))>=0) f->parts|=1<<i;
  else if ((i=LstMatch(w,lw_names,LMF_EXACT|LMF_IGNORE_CASE))>=0) {
    for (n=0;n<LP_NUM;n++)
      if (lw_part_file[n]==i) f->parts|=1<<n;
  } else if (!StrCmp(w,"all")) f->lo=0;
  else if (!StrNCmp(w,"start=",6)) {
    f->lo=Str2I64(w+6);
    if (f->lo<=0) f->lo+=lw_start;
    f->hi=f->lo;
  } else if (!StrNCmp(w,"starts=",7)) {//The last so many
    f->hi=lw_start;
    f->lo=lw_start+1-MaxI64(1,Str2I64(w+7));
  } else if (!StrNCmp(w,"max=",4)) f->max=MaxI64(1,Str2I64(w+4));
  else if (!StrCmp(w,"today")) {
    f->lo=0;
    LsWhen(f->from,Now);
    StrCpy(f->from+11,"00:00:00");
  } else if ('0'<=*w<='9') {
    f->lo=0;
    n=Str2I64(w,10,&e);
    if (StrLen(w)==10 && w[4]=='-' && w[7]=='-') {
      StrCpy(f->from,w);
      StrCpy(f->from+10," 00:00:00");
      StrCpy(f->to,w);
      StrCpy(f->to+10," 23:59:59");
    } else {
      if (*e=='m') n*=60;
      else if (*e=='h') n*=3600;
      else if (*e=='d') n*=86400;
      else if (*e!='s') return FALSE;
      if (e[1]) return FALSE;
      LsWhen(f->from,Now-ClampI64(n,0,1000000000)*CDATE_FREQ);
    }
  } else return FALSE;
  return TRUE;
}

Bool LsFilter(CLsFilter *f,U8 *what)
{
  U8 *a=StrNew(what),*s=a,*w;
  Bool ok=TRUE;
  MemSet(f,0,sizeof(CLsFilter));
  f->level=-1;
  f->lo=f->hi=lw_start;
  f->max=LS_MAX;
  while (*s && ok) {
    while (*s==CH_SPACE) s++;
    w=s;
    while (*s && *s!=CH_SPACE) s++;
    if (*s) *s++=0;
    if (*w && !LsWord(f,w)) {
      ok=FALSE;
      "The log doesn't know this word. It knows the levels error, warning, note, detail and debug;\n";
      "the parts";
      for (w=log_part_names;*w;w+=StrLen(w)+1) " %s",w;
      ";\nthe files' names; 30m, 2h, 7d, today, 2026-12-31, all; start=-1, start=41, starts=3; max=5000.\n";
    }
  }
  Free(a);
  return ok;
}

U8 *LsSkip(U8 *s,I64 words)
{//Behind that many words
  while (words-->0) {
    while (*s && *s!=CH_SPACE && *s!='\n') s++;
    if (*s==CH_SPACE) s++;
  }
  return s;
}

I64 LsList(U8 *s,U8 *list)
{//Which word of a list stands at s? -1: none
  I64 n=0,i=0;
  while (s[n]>CH_SPACE) n++;
  while (*list) {
    if (!StrNCmp(s,list,n) && !list[n]) return i;
    list+=StrLen(list)+1;
    i++;
  }
  return -1;
}

Bool LsFits(CLsFilter *f,CLsLine *l)
{//Reads the line's start and number too
  U8 *s=l->st,*w;
  I64 part,level;
  w=LsSkip(s,2);
  l->start=Str2I64(w);
  w=LsSkip(w,2);
  l->num=Str2I64(w);
  if (!(f->lo<=l->start<=f->hi) || !l->num) return FALSE;
  if (*f->from && StrNCmp(s,f->from,19)<0) return FALSE;
  if (*f->to && (StrNCmp(s,f->to,19)>0 || *s=='-')) return FALSE;
  w=LsSkip(w,1);
  level=LsList(w,log_level_names);
  if (f->level>=0 && level>f->level) return FALSE;
  if (f->parts) {
    part=LsList(LsSkip(w,1),log_part_names);
    if (part<0 || !Bt(&f->parts,part)) return FALSE;
  }
  return TRUE;
}

U0 LsAdd(CLsList *a,CLsLine *l)
{
  CLsLine *big;
  if (a->num==a->max) {
    big=MAlloc(2*a->max*sizeof(CLsLine));
    MemCpy(big,a->l,a->num*sizeof(CLsLine));
    Free(a->l);
    a->l=big;
    a->max*=2;
  }
  MemCpy(&a->l[a->num++],l,sizeof(CLsLine));
}

U0 LsLines(CLsFilter *f,CLsList *a,U8 *txt)
{//Every line of a text that fits
  CLsLine l;
  while (*txt) {
    l.st=txt;
    if (LsFits(f,&l)) LsAdd(a,&l);
    while (*txt && *txt!='\n') txt++;
    if (*txt) txt++;
  }
}

U8 *LsMemory(CLsFilter *f)
{//The lines in memory, as they would stand in the files. NULL: not asked for
  CLogPos *pos;
  CLogLine *l;
  I64 n=0,size=0x10000,us=LogTime;
  CDate now=Now;
  U8 *res,*big;
  if (!(f->lo<=lw_start<=f->hi)) return NULL;
  pos=CAlloc(sizeof(CLogPos));
  l=MAlloc(sizeof(CLogLine));
  res=MAlloc(size);
  while (LogNext(pos,l))
    if (!f->parts || Bt(&f->parts,l->part)) {
      if (n+LW_LINE>size) {
	big=MAlloc(size*2);
	MemCpy(big,res,n);
	Free(res);
	res=big;
	size*=2;
      }
      n+=LwLine(res+n,l,lw_start,LwDate(l->us,us,now));
    }
  res[n]=0;
  Free(pos);
  Free(l);
  return res;
}

I64 LsComp(CLsLine *a,CLsLine *b)
{
  if (a->start!=b->start) return a->start-b->start;
  return a->num-b->num;
}

public U8 *LogText(U8 *what="",I64 *_num=NULL)
{//The lines of the log that fit, as one text in the right order: Free it after. NULL: not understood.
//See $LK,"LogShow",A="MN:LogShow"$ for the words.
  CLsFilter f;
  CLsList a;
  CLsLine first;
  U8 *text[LS_TEXTS],*res=NULL,name[80],*d,*s;
  I64 i,k,p,n=0,bytes=0;
  Bool more;
  if (!LsFilter(&f,what)) return NULL;
  a.num=0;
  a.max=1024;
  a.l=MAlloc(a.max*sizeof(CLsLine));
  for (i=0;i<LW_FILES;i++) {
    more=!f.parts;
    for (p=0;p<LP_NUM && !more;p++)
      if (Bt(&f.parts,p) && lw_part_file[p]==i) more=TRUE;
    for (k=0;k<=LW_KEEP_MAX && more;k++) {
      LwName(name,i,k);
      more=FileFind(name);
      if (more && (text[n]=FileRead(name))) {
	LsLines(&f,&a,text[n]);
	first.st=text[n++];	//Do older ones have to be read too?
	LsFits(&f,&first);
	if (first.start<f.lo) more=FALSE;
	if (*f.from && *first.st!='-' && StrNCmp(first.st,f.from,19)<0) more=FALSE;
      }
    }
  }
  if (text[n]=LsMemory(&f)) LsLines(&f,&a,text[n++]);
  QSort(a.l,a.num,sizeof(CLsLine),&LsComp);
  k=0;
  for (i=0;i<a.num;i++)	//In a file and in memory: once is enough
    if (!k || LsComp(&a.l[i],&a.l[k-1])) {
      MemCpy(&a.l[k],&a.l[i],sizeof(CLsLine));
      k++;
    }
  i=MaxI64(0,k-f.max);
  if (_num) *_num=k-i;
  for (p=i;p<k;p++) {
    s=a.l[p].st;
    while (*s && *s!='\n') s++;
    bytes+=s-a.l[p].st+1;
  }
  res=MAlloc(bytes+100);
  *res=0;
  if (i) StrPrint(res,"(%d older lines left out, max=%d shows them)\n",i,k);
  d=res+StrLen(res);
  for (;i<k;i++) {
    s=a.l[i].st;
    while (*s && *s!='\n') *d++=*s++;
    *d++='\n';
  }
  *d=0;
  Free(a.l);
  while (n) Free(text[--n]);
  return res;
}

U0 LsPrint(U8 *st)
{//A dollar sign in a line is just that. Errors and warnings are red
  U8 *b,*d,*e;
  I64 level;
  while (*st) {
    e=st;
    while (*e && *e!='\n') e++;
    b=d=MAlloc(2*(e-st)+32);
    level=LsList(LsSkip(st,1),log_level_names);	//From memory
    if (level<0) level=LsList(LsSkip(st,5),log_level_names);
    if (0<=level<=LL_WARNING) {
      StrCpy(d,"$$FG,4$$");
      d+=StrLen(d);
    }
    while (st<e) {
      if (*st=='$$') *d++='$$';
      *d++=*st++;
    }
    if (0<=level<=LL_WARNING) {
      StrCpy(d,"$$FG$$");
      d+=StrLen(d);
    }
    *d++='\n';
    *d=0;
    "%s",b;
    Free(b);
    if (*st) st++;
  }
}

public U0 LogShow(U8 *what="")
{//The log: LogShow; for this start. LogShow("usb"); one part or file. LogShow("error"); this level and
//worse. LogShow("usb warning 1h"); the last hour. Also 30m, 7d, today, 2026-12-31, all, start=-1 for the
//start before this one, and max=5000 for more lines. dmesg; is this start, from memory.
  U8 *st=LogText(what);
  if (st) {
    if (*st) LsPrint(st);
    else "Nothing in the log fits.\n";
    Free(st);
  }
}

public U8 *LogMemText(U8 *what="")
{//This start from memory, shorter: seconds, level, part, task, text. Free it after. NULL: not understood.
  CLsFilter f;
  CLogPos *pos;
  CLogLine *l;
  U8 *res,*big;
  I64 n=0,size=0x10000;
  if (!LsFilter(&f,what)) return NULL;
  pos=CAlloc(sizeof(CLogPos));
  l=MAlloc(sizeof(CLogLine));
  res=MAlloc(size);
  while (LogNext(pos,l))
    if ((!f.parts || Bt(&f.parts,l->part)) && (f.level<0 || l->level<=f.level)) {
      if (n+2*LW_LINE>size) {
	big=MAlloc(size*2);
	MemCpy(big,res,n);
	Free(res);
	res=big;
	size*=2;
      }
      if (pos->lost) {
	n+=LwFmt(res+n,LW_LINE,"(%d lines are no longer in memory, LogShow; may have them)\n",pos->lost);
	pos->lost=0;
      }
      n+=LwFmt(res+n,LW_LINE,"%d.%03d %z %z %s %s\n",l->us/1000000,l->us/1000%1000,l->level,log_level_names,
	    l->part,log_part_names,l->task,l->text);
    }
  res[n]=0;
  Free(pos);
  Free(l);
  return res;
}

public U0 dmesg(U8 *what="")
{//The messages of this start, from memory. dmesg("usb warning"); shows only some: see LogShow.
  U8 *st=LogMemText(what);
  if (st) {
    LsPrint(st);
    Free(st);
  }
}

//------------------------------- a report for somebody who helps

#define LS_HIDE_MAX	64

I64 LsAddress(U8 *s)
{//How long is the network address that stands at s? 0: none does
  I64 i=0,k,n;
  for (k=0;k<4;k++) {//10.0.0.1
    n=0;
    while ('0'<=s[i]<='9') {
      i++;
      n++;
    }
    if (!(1<=n<=3)) break;
    if (k<3) {
      if (s[i]!='.') break;
      i++;
    }
  }
  if (k==4 && s[i]!='.') return i;
  if (k==4 && !('0'<=s[i+1]<='9')) return i;	//A full stop behind it
  for (k=0;k<6;k++) {//A card's: 00:11:22:33:44:55
    if (!Bt(char_bmp_hex_numeric,s[3*k]) || !Bt(char_bmp_hex_numeric,s[3*k+1])) return 0;
    if (k<5 && s[3*k+2]!=':' && s[3*k+2]!='-') return 0;
  }
  return 17;
}

U8 *LsHide(U8 *st)
{//The same text with "address 1", "address 2" for network addresses: the same number, the same address
  U8 *seen[LS_HIDE_MAX],*res,*d,was=' ';
  I64 len[LS_HIDE_MAX],num=0,n,i;
  d=res=MAlloc(3*StrLen(st)+32);
  while (*st) {
    n=0;
    if (!Bt(char_bmp_alpha_numeric,was) && was!='.' && was!=':') n=LsAddress(st);
    if (n) {
      for (i=0;i<num;i++)
	if (len[i]==n && !StrNCmp(seen[i],st,n)) break;
      if (i==num && num<LS_HIDE_MAX) {
	seen[num]=st;
	len[num++]=n;
      }
      if (i<LS_HIDE_MAX) StrPrint(d,"address %d",i+1);
      else StrCpy(d,"address ?");
      d+=StrLen(d);
      st+=n;
      was=' ';
    } else
      was=*d++=*st++;
  }
  *d=0;
  return res;
}

U8 *LsTail(U8 *st,I64 lines)
{//Where do its last lines begin?
  U8 *s=st+StrLen(st);
  while (s>st && lines) {
    s--;
    while (s>st && s[-1]!='\n') s--;
    lines--;
  }
  return s;
}

public U8 *LogReportText()
{//Version, computer, the last crash, errors and warnings of the last three starts, and the devices. Free it
  U8 name[80],*crash=NULL,*warn,*all,*res,*pci=NULL,**at;
  CHashGlblVar *v=HashFind("boot_pci_txt",adam_task->hash_table,HTT_GLBL_VAR);	//BootLog.HC comes later
  if (v) {
    at=v->data_addr;
    pci=*at;
  }
  LwName(name,LW_CRASH);
  if (FileFind(name)) crash=FileRead(name);
  if (!crash) crash=StrNew("None.\n");
  if (!pci) pci="Not looked at yet.\n";
  warn=LogText("warning starts=3 max=300");
  all=MStrPrint("CalicOS report\n\nVersion %s%s, start %d, running for %d s\n%d processors\n\n"
	"The last crash, and the lines before it:\n%s\nErrors and warnings, the last three starts:\n%s\n%s",
	LwExport("calicos_ver"),LwExport("calicos_build"),lw_start,ToI64(tS),mp_cnt,
	LsTail(crash,45),warn,pci);
  res=LsHide(all);
  Free(crash);
  Free(warn);
  Free(all);
  return res;
}

public U0 LogReport()
{//What somebody needs who helps. It is only shown: nothing is sent. Network addresses are left out
  U8 *st=LogReportText;
  LsPrint(st);
  Free(st);
  "\nNothing of this was sent anywhere. To keep it in a file:\n"
	"U8 *r=LogReportText;FileWrite(\"~/Report.TXT\",r,StrLen(r));Free(r);\n";
}

//Make.HC - compile a Calico C program for ring 3 (docs/ring3/README.md)
#include "::/System/Network/Ssh/Sha256"

U8 *R3ProgName(U8 *src)
{//A name for what a program keeps, different for every program: C:/Games/Zing.HC is Games-Zing.HC,
//C:/Programs/Span/Run.HC is Span, the same on a drive D is #D-Span. Free it
  U8 *abs=FileNameAbs(src),*st,*s,*res;
  I64 i=0,n;
  Bool own=FALSE;	//A program with a folder of its own
  n=StrLen(abs);
  if (n>2 && !StrICmp(abs+n-2,".Z")) abs[n-=2]=0;
  if (n>3 && !StrICmp(abs+n-3,".HC")) abs[n-=3]=0;
  st=StrLastOcc(abs,"/");
  if (st && StrOcc(abs,'/')>1 && (!StrICmp(st,"/Run") || !StrICmp(st,"/Load"))) {
    *st=0;
    own=TRUE;
  }
  st=abs+3;
  if (own && !StrNICmp(st,"Programs/",9)) st+=9;
  res=CAlloc(3*StrLen(st)+8);
  if (*abs!='C' && *abs!='c') {
    StrPrint(res,"#%c-",*abs);
    i=3;
  }
  for (s=st;*s;s++)
    if ('A'<=*s<='Z' || 'a'<=*s<='z' || '0'<=*s<='9' || *s=='_') res[i++]=*s;
    else if (*s=='/') res[i++]='-';
    else {
      StrPrint(res+i,"#%02X",*s);
      i+=3;
    }
  if (!own) StrCpy(res+i,".HC");
  Free(abs);
  return res;
}

U8 *R3ProgFile(U8 *prog,I64 max)
{//That name for a file or folder of at most max letters, 26 or more. A longer one gets its first six letters, ##
//and a checksum: no other name has ##, and nobody can make another program with the same one. Free it
  CSha256 c;
  U8 *st,sum[32];
  I64 i;
  if (StrLen(prog)<=max) return StrNew(prog);
  st=StrNew(prog);
  for (i=0;st[i];i++) st[i]=ToUpper(st[i]);	//Large or small letters: it is the same file
  Sha256Init(&c);
  Sha256Upd(&c,st,StrLen(st));
  Sha256Fin(&c,sum);
  Free(st);
  st=CAlloc(27);
  for (i=0;i<6;i++) st[i]=prog[i];
  st[6]=st[7]='#';
  for (i=0;i<9;i++) StrPrint(st+8+2*i,"%02X",sum[i]);
  return st;
}

U8 *R3RegFile(U8 *prog,U8 *path)
{//Where a program's setting is kept. NULL if the name isn't fit for one. It is compiled into the program,
//so each has its own: one program could otherwise write code that runs as another
  U8 *dir=R3ProgFile(prog,CDIR_FILENAME_LEN-1),*res=MStrPrint("~/Ring3/Reg/%s/%s.TXT",dir,path),*st;
  st=res+StrLen(dir)+13;
  Free(dir);
  for (;*st;st++)
    if (*st=='/') *st='-';
    else if (!('A'<=*st<='Z') && !('a'<=*st<='z') && !('0'<=*st<='9') && *st!='-' && *st!='_' &&
	  (*st!='.' || StrCmp(st,".TXT"))) {
      Free(res);
      return NULL;
    }
  return res;
}

U8 *R3Quoted(U8 **_st)
{//The text between quotes at *_st, and *_st behind it. NULL if there is none
  U8 *st=*_st,*res,*dst;
  while (*st==CH_SPACE || *st=='\t' || *st=='\n' || *st==',') st++;
  if (*st++!='"') return NULL;
  res=dst=MAlloc(StrLen(st)+1);
  while (*st && *st!='"') {
    if (*st=='\\') {
      st++;
      if (*st=='n') *dst++='\n';
      else if (*st=='t') *dst++='\t';
      else *dst++=*st;
      if (!*st) break;
    } else
      *dst++=*st;
    st++;
  }
  *dst=0;
  if (*st) st++;
  *_st=st;
  while (*st==CH_SPACE || *st=='\t' || *st=='\n') st++;
  if (*st=='"') {//Strings one after another are one string
    *_st=st;
    if (st=R3Quoted(_st)) {
      dst=MStrPrint("%s%s",res,st);
      Free(res);
      Free(st);
      res=dst;
    }
  }
  return res;
}

U8 *R3Dollars(U8 *txt)
{//A dollar sign is two in a source: one begins a command, and then the program can't be compiled. Free it
  U8 *res=MAlloc(2*StrLen(txt)+1),*d=res;
  while (*txt) {
    if (*txt=='$$') {
      *d++='$$';
      if (txt[1]=='$$') txt++;	//Two already
    }
    *d++=*txt++;
  }
  *d=0;
  return res;
}

U0 R3RegsScan(U8 *prog,U8 *file,U8 **_res,U8 **_paths,I64 depth)
{//One source, then those it includes. *_res: the text of the settings, *_paths: their names, one a line
  U8 *buf,*st,*path,*val,*name,*kept,*tmp,*dir;
  if (depth>8 || !FileFind(file,,FUF_Z_OR_NOT_Z) || !(buf=FileRead(file))) return;
  for (st=buf;st=StrMatch("RegDft(",st);) {
    st+=7;
    if (path=R3Quoted(&st)) {
      if (val=R3Quoted(&st)) {
	if (name=R3RegFile(prog,path)) {
	  if (FileFind(name) && (kept=FileRead(name))) {
	    Free(val);
	    val=R3Dollars(kept);	//An older system wrote them as they were
	    Free(kept);
	  }
	  tmp=MStrPrint("%s%s\n",*_res,val);
	  Free(*_res);
	  *_res=tmp;
	  tmp=MStrPrint("%s%s\n",*_paths,path);
	  Free(*_paths);
	  *_paths=tmp;
	  Free(name);
	}
	Free(val);
      }
      Free(path);
    }
  }
  for (st=buf;st=StrMatch("#include",st);) {
    st+=8;
    if (path=R3Quoted(&st)) {
      if (*path!=':' && *path!='/' && *path!='~' && path[1]!=':') {//Its own parts only, not the system's
	dir=StrNew(file);
	if (StrLastOcc(dir,"/")) *StrLastOcc(dir,"/")=0;
	tmp=MStrPrint("%s/%s",dir,path);
	name=ExtDft(tmp,"HC.Z");
	R3RegsScan(prog,name,_res,_paths,depth+1);
	Free(name);
	Free(tmp);
	Free(dir);
      }
      Free(path);
    }
  }
  Free(buf);
}

U8 *R3Regs(U8 *src,U8 **_paths)
{//RegDft in a source makes variables that the system keeps from one time to the next. Their text,
//kept or as given there, goes in front of the program: it is compiled with it, for ring 3 too.
  U8 *res=StrNew(""),*paths=StrNew(""),*tmp,*st,*prog=R3ProgName(src);
  R3RegsScan(prog,src,&res,&paths,0);
  Free(prog);
  if (_paths) {
    tmp=CAlloc(StrLen(paths)+2);	//As a list: a zero after each, two at the end
    StrCpy(tmp,paths);
    for (st=tmp;*st;st++)
      if (*st=='\n') *st=0;
    *_paths=tmp;
  }
  Free(paths);
  return res;
}

U0 R3NotesDel(CCmpNote *n)
{
  CCmpNote *n1;
  for (;n;n=n1) {
    n1=n->next;
    Free(n->name);
    Free(n->text);
    Free(n);
  }
}

U0 R3Caught(Bool all=FALSE)
{//In a catch: the disk gave an error, or there is no memory. It ends here, and nobody waits for the disk.
//Ctrl-Alt-C goes on to who started the program, if not all
  if (all || Fs->except_ch!='Break') Fs->catch_except=TRUE;
  DrvsRelease();
  BlkDevsRelease();
}

U0 R3DelSafe(U8 *name)
{//Delete a file of the system's own. If that can't be done there is more to do after it
  try
    Del(name,FALSE,FALSE,FALSE);
  catch
    R3Caught;
}

U0 R3CdSafe(U8 *dir)
{
  try
    Cd(dir);
  catch
    R3Caught;
}

public I64 R3Make(U8 *src,U8 *out,U8 **_regs=NULL,CCmpNote **_notes=NULL)
{//Compile src, with Ring3/Lib in front, to out (.BIN). The number of errors.
//The compiler runs in ring 0. OPTf_NO_EXE keeps it from running anything in src while it compiles.
  U8 *abs=FileNameAbs(src),*to=FileNameAbs(out),*prj=MStrPrint("%s.PRJ",to),*regs=R3Regs(abs,_regs),
	*dir=StrNew(abs),*was=DirCur,*st,*old_dir=Fs->cmp_dir;
  I64 res;
  CCmpNote *old_notes=Fs->cmp_notes;
  Bool walled=LBts(&Fs->display_flags,DISPLAYf_WALLED);	//All that the compiler says about it
  if (StrLastOcc(dir,"/")) *StrLastOcc(dir,"/")=0;
  st=MStrPrint("#exe {Option(OPTf_HIGH_ADDR,ON);Option(OPTf_WARN_HEADER_MISMATCH,OFF);};\n"
	"#define GR_WIDTH %d\n#define GR_HEIGHT %d\n#include \"::/System/Ring3/Lib\"\n"
	"#exe {Option(OPTf_WARN_HEADER_MISMATCH,ON);Option(OPTf_NO_EXE,ON);};\n"
	"#define __DIR__ \"%$$Q\"\n#define __FILE__ \"%$$Q\"\n#define __LINE__ 0\n#define __CMD_LINE__ 1\n"
	"#define __DATE__ \"%D\"\n#define __TIME__ \"%T\"\n#define mp_cnt 1\n#define Gs (&r3_cpu)\n#define GrPeek R3Peek\n"	//Those are #exe in the system
	"%s#include \"%$$Q\"\n;\n",GR_WIDTH,GR_HEIGHT,dir,abs,Now,Now,regs,abs);
  Fs->cmp_dir=dir;
  Fs->cmp_notes=NULL;
  try {
    FileWrite(prj,st,StrLen(st));
    Cd(dir);	//Its #includes are looked for next to it
    res=Cmp(prj,,to);
  } catch {
    R3Caught(TRUE);
    "$$RED$$It couldn't be compiled: %c$$FG$$\n",Fs->except_ch;	//OutMem and the like
    res=1;
  }
  GetOutOfDollar;	//A command that is begun ends here
  LBEqu(&Fs->display_flags,DISPLAYf_WALLED,walled);
  Fs->cmp_dir=old_dir;
  if (_notes) *_notes=Fs->cmp_notes;
  else R3NotesDel(Fs->cmp_notes);
  Fs->cmp_notes=old_notes;
  R3CdSafe(was);
  R3DelSafe(prj);
  Free(st);
  Free(was);
  Free(to);
  Free(dir);
  Free(regs);
  Free(prj);
  Free(abs);
  return res;
}
public I64 R3MakeLine(U8 *line,U8 *dir,U8 *out,CCmpNote **_notes=NULL)
{//Compile a line for the command line in ring 3: it knows the names of what this task compiled before.
//The number of errors. dir: where its #includes are. *_notes: every source it took in, as it was then
  U8 *to=FileNameAbs(out),*prj=MStrPrint("%s.PRJ",to),*was=DirCur,*st,*old_dir=Fs->cmp_dir;
  I64 res;
  CCmpNote *old_notes=Fs->cmp_notes;
  Bool walled=LBts(&Fs->display_flags,DISPLAYf_WALLED);	//All that the compiler says about it
  st=MStrPrint("#exe {Option(OPTf_HIGH_ADDR,ON);Option(OPTf_WARN_HEADER_MISMATCH,OFF);Option(OPTf_NO_EXE,ON);};\n%s\n;\n",line);
  Fs->cmp_dir=dir;
  Fs->cmp_notes=NULL;
  try {
    FileWrite(prj,st,StrLen(st));
    Cd(dir);
    res=Cmp(prj,,to);
  } catch {
    R3Caught(TRUE);
    "$$RED$$It couldn't be compiled: %c$$FG$$\n",Fs->except_ch;	//OutMem and the like
    res=1;
  }
  GetOutOfDollar;	//A command that is begun ends here
  LBEqu(&Fs->display_flags,DISPLAYf_WALLED,walled);
  Fs->cmp_dir=old_dir;
  if (_notes) *_notes=Fs->cmp_notes;
  else R3NotesDel(Fs->cmp_notes);
  Fs->cmp_notes=old_notes;
  R3CdSafe(was);
  R3DelSafe(prj);
  Free(st);
  Free(was);
  Free(to);
  Free(prj);
  return res;
}
;

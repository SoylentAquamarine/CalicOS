//Make.HC - compile a Calico C program for ring 3 (docs/ring3/README.md)
U8 *R3RegFile(U8 *path)
{//Where a program's setting is kept. NULL if the name isn't fit for one
  U8 *res=MStrPrint("~/Ring3/%s.TXT",path),*st;
  for (st=res+8;*st;st++)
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
  return res;
}

U8 *R3Regs(U8 *src,U8 **_paths)
{//RegDft in a source makes variables that the system keeps from one time to the next. Their text,
//kept or as given there, goes in front of the program: it is compiled with it, for ring 3 too.
  U8 *buf=FileRead(src),*st=buf,*path,*val,*name,*kept,*res=StrNew(""),*tmp,*paths=StrNew("");
  while (st && (st=StrMatch("RegDft(",st))) {
    st+=7;
    if (path=R3Quoted(&st)) {
      if (val=R3Quoted(&st)) {
	if (name=R3RegFile(path)) {
	  if (FileFind(name) && (kept=FileRead(name))) {
	    Free(val);
	    val=kept;
	  }
	  tmp=MStrPrint("%s%s\n",res,val);
	  Free(res);
	  res=tmp;
	  tmp=MStrPrint("%s%s\n",paths,path);
	  Free(paths);
	  paths=tmp;
	  Free(name);
	}
	Free(val);
      }
      Free(path);
    }
  }
  Free(buf);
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

public I64 R3Make(U8 *src,U8 *out,U8 **_regs=NULL)
{//Compile src, with Ring3/Lib in front, to out (.BIN). The number of errors.
//The compiler runs in ring 0. OPTf_NO_EXE keeps it from running anything in src while it compiles.
  U8 *abs=FileNameAbs(src),*prj=MStrPrint("%s.PRJ",out),*regs=R3Regs(abs,_regs),
	*dir=StrNew(abs),*st;
  I64 res;
  if (StrLastOcc(dir,"/")) *StrLastOcc(dir,"/")=0;
  st=MStrPrint("#exe {Option(OPTf_HIGH_ADDR,ON);Option(OPTf_WARN_HEADER_MISMATCH,OFF);};\n"
	"#define GR_WIDTH %d\n#define GR_HEIGHT %d\n#include \"::/System/Ring3/Lib\"\n"
	"#exe {Option(OPTf_WARN_HEADER_MISMATCH,ON);Option(OPTf_NO_EXE,ON);};\n"
	"#define __DIR__ \"%s\"\n#define __FILE__ \"%s\"\n#define __LINE__ 0\n#define __CMD_LINE__ 1\n"
	"#define __DATE__ \"%D\"\n#define __TIME__ \"%T\"\n#define mp_cnt 1\n#define Gs (&r3_cpu)\n#define GrPeek R3Peek\n"	//Those are #exe in the system
	"%s#include \"%s\"\n;\n",GR_WIDTH,GR_HEIGHT,dir,abs,Now,Now,regs,abs);
  FileWrite(prj,st,StrLen(st));
  res=Cmp(prj,,out);
  Del(prj,FALSE,FALSE,FALSE);
  Free(st);
  Free(dir);
  Free(regs);
  Free(prj);
  Free(abs);
  return res;
}
;

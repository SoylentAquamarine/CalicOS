//Make.HC - compile a Calico C program for ring 3 and start it (docs/ring3/README.md)
public I64 R3Make(U8 *src,U8 *out)
{//Compile src, with Ring3/Lib in front, to out (.BIN). The number of errors.
  U8 *abs=FileNameAbs(src),*prj=MStrPrint("%s.PRJ",out),
	*st=MStrPrint("#exe {Option(OPTf_HIGH_ADDR,ON);Option(OPTf_WARN_HEADER_MISMATCH,OFF);};\n#define GR_WIDTH %d\n#define GR_HEIGHT %d\n#include \"::/System/Ring3/Lib\"\n#exe {Option(OPTf_WARN_HEADER_MISMATCH,ON);};\n#include \"%s\"\n;\n",GR_WIDTH,GR_HEIGHT,abs);
  I64 res;
  FileWrite(prj,st,StrLen(st));
  res=Cmp(prj,,out);
  Del(prj,FALSE,FALSE,FALSE);
  Free(st);
  Free(prj);
  Free(abs);
  return res;
}
;

//Starting values: constant, worked out when the program starts, text, a table; default arguments
I64 n=6*7,len=StrLen("abcd"),a[3*2+1],c[ToI64(9.0/(2-0.5))+100/7+3],b[4096/(7*7)+100%(2<<3|1)];
U8 *words[3]={"one","two","three"};
F64 half=1.0/2;
I64 size=4096/(7*7)+100%(2<<3|1);
I64 Two(I64 x=1<<4,U8 *st="def")
{
  return x+StrLen(st);
}
if (n!=42 || len!=4 || sizeof(I64)*7!=56 || half!=0.5) "BAD values\n";
if (StrCmp(words[0],"one") || StrCmp(words[2],"three")) "BAD table\n";
if (Two!=19 || Two(1)!=4) "BAD defaults\n";
a[6]=5;
if (GrPlot(,10,10) && GrPeek(,10,10)!=gr.dc->color.c0.color) "BAD plot\n";
if (size!=98) "BAD size\n";
"end\n";
;

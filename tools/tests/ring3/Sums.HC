//What GetI64 and GetF64 make of a typed answer. Nothing typed may reach the compiler
U0 Sum(U8 *st,Bool okay,F64 want=0)
{
  F64 got;
  Bool res=R3Sum(st,&got);
  if (res!=okay || okay && Abs(got-want)>1e-9) "BAD %s: %d %n\n",st,res,got;
}
Sum("7",TRUE,7);
Sum(" 2 + 3*4 ",TRUE,14);
Sum("(2+3)*-4",TRUE,-20);
Sum("10/4-1",TRUE,1.5);
Sum("8-3-2",TRUE,3);
Sum("0x1F",TRUE,31);
Sum("2*pi",TRUE,2*pi);
Sum(".5",TRUE,0.5);
Sum("",FALSE);
Sum("1/0",FALSE);
Sum("2+",FALSE);
Sum("(2",FALSE);
Sum("2)",FALSE);
Sum("Dir;",FALSE);
Sum("3 Dir",FALSE);
Sum("((((((((((((((((((((((((((((((((((((((((((((((((((((((((((((1",FALSE);
"end\n";
;

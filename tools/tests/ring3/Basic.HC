//Calico C in ring 3: each line says what is tested and "ok" or "BAD"
I64 nums[4]={3,1,4,1},total;
U8 *names[3]={"one","two","three"};
class CPair { I64 a; U8 name[16]; F64 f; };
CPair pair;
U0 Ok(U8 *what,Bool good)
{
  if (good) "ok %s\n",what;
  else "BAD %s\n",what;
}
I64 Near(I64 i)
{//A table of bytes
  switch (i) {
    case 1: return 10;
    case 2: return 20;
    case 5: return 50;
    case 9: return 90;
  }
  return 0;
}
I64 Far(I64 i)
{//Too long for a table of bytes
  I64 r=0;
  switch (i) {
    case 0: r=nums[0]*nums[1]+nums[2]*nums[3]+total; r=r*3+nums[0]; r=r*5+nums[1]; r=r*7+nums[2]; break;
    case 1: r=nums[1]*nums[1]+nums[2]*nums[3]+total; r=r*3+nums[0]; r=r*5+nums[1]; r=r*7+nums[2]; break;
    case 2: r=nums[2]*nums[1]+nums[2]*nums[3]+total; r=r*3+nums[0]; r=r*5+nums[1]; r=r*7+nums[2]; break;
    case 3: r=nums[3]*nums[1]+nums[2]*nums[3]+total; r=r*3+nums[0]; r=r*5+nums[1]; r=r*7+nums[2]; break;
    case 4: r=77; break;
  }
  return r;
}
I64 Twice(I64 a,I64 b=2) { return a*b; }
I64 Count()
{
  static I64 n=0;
  return ++n;
}
I64 Deep(I64 n)
{
  U8 fill[1000];
  fill[0]=n;
  if (n) return Deep(n-1)+fill[0]-n+1;
  return 0;
}
I64 Catch(I64 how)
{
  I64 r=0;
  try {
    if (how) throw('Test');
    r=1;
  } catch {
    if (Fs->except_ch=='Test') r=2;
    Fs->catch_except=TRUE;
  }
  return r;
}
U0 Every()
{
  U8 buf[200],*a,*b;
  I64 i,j,s,(*fp)(I64 a,I64 b);
  F64 f=2.0;
  Ok("text",!StrCmp(names[2],"three"));
  Ok("switch, bytes",Near(1)==10 && Near(5)==50 && Near(9)==90 && !Near(3) && !Near(100));
  Ok("switch, long",Far(0)==Far(0) && Far(4)==77 && Far(0)!=Far(3) && !Far(9));
  fp=&Twice;
  Ok("function address",(*fp)(21,2)==42 && Twice(4)==8);
  Count; Count;
  Ok("static",Count==3);
  pair.a=5;
  StrCpy(pair.name,"pair");
  pair.f=1.5;
  Ok("class",pair.a*pair.f==7.5 && StrLen(pair.name)==4);
  StrPrint(buf,"%d %5.2f %s %X %c",-12,Sqrt(f),names[0],0xBEEF,'x');
  Ok("StrPrint",!StrCmp(buf,"-12  1.41 one BEEF x"));
  Ok("math",Abs(Sin(pi/6)-0.5)<1e-9 && Floor(2.7)==2 && Round(2.7)==3 && Abs(Exp(Ln(5))-5)<1e-9);
  Ok("stack",Deep(100)==100);
  s=0;
  for (i=1;i<300;i++) {//Memory, given back and taken again
    a=MAlloc(i*37);
    MemSet(a,i,i*37);
    if (MSize(a)<i*37) s++;
    b=CAlloc(i*3);
    for (j=0;j<i*3;j++) if (b[j]) s++;
    for (j=0;j<i*37;j++) if (a[j]!=i&255) s++;
    Free(a);
    Free(b);
  }
  Ok("memory",!s);
  a=MAlloc(5000000);
  a[4999999]=9;
  Ok("a large piece",a[4999999]==9 && !a[0]);
  Free(a);
  Ok("try",Catch(0)==1 && Catch(1)==2 && Catch(1)==2);
  Ok("Fs",Fs->addr==Fs);
}
Every;
total=5;
Ok("statements at the top",total==5);
"end\n";
;

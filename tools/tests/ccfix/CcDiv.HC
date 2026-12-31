#ifndef CD_EXAMPLES
#define CD_EXAMPLES 1
U0 CdExamples(I64 a,I64 b,I64 m)
{
  CfCheck("signed half",a/2,-2);
  CfCheck("signed 128",b/128,-2);
  CfCheck("signed remainder",a%2,-1);
  CfCheck("signed reconstruction",(a/2)*2+a%2,a);
  CfCheck("signed shift",a>>1,-3);
  CfCheck("signed folded",(-5)/2,-2);
  CfCheck("signed folded 128",(-300)/128,-2);
  CfCheck("zero quotient condition",ToBool((a+4)/2),0);
  CfCheck("minimum divisor",b/I64_MIN,0);
  CfCheck("minimum exact",m/I64_MIN,1);
  CfCheck("minimum by two",m/2,-0x4000000000000000);
  CfCheck("nested quotient",(a/2)/2,-1);
  CfCheck("signed compound",(b/=128),-2);
  CfCheck("signed stored",b,-2);
}
CdExamples(-5,-300,I64_MIN);
#endif

//Included once per integer type. The host writes 63 cases so the divisor
//in each operation is a literal. A loop over d alone would only test IDIV.
I64 CdTry(CD_TYPE x,CD_WIDE d,I64 k,CD_TYPE *p)
{
  CD_TYPE v=x,a[2];
  I64 q=x/d,r=x%d;
  a[0]=37;
  a[1]=x;
  *p=x;
  switch (k) {
#include "C:/Temp/CdPowers.HC";
  }
  if (v!=q || a[1]!=q || *p!=q || a[0]!=37) return 5;
  if (q*d+r!=x) return 6;
  return 0;
}

U0 CdRun()
{
  I64 i,k,d,err;
  CD_TYPE p,values[8];
  values[0]=CD_LOW;
  values[1]=CD_LOW+1;
  values[2]=CD_HIGH;
  values[3]=0;
  values[4]=5;
  values[5]=-5;
  values[6]=-300;
  values[7]=-1;
  for (k=0;k<=62;k++) {
    d=1<<k;
    for (i=0;i<8;i++) {
      err=CdTry(values[i],d,k,&p);
      if (err) {
        "division %d by 2^%d\n",values[i],k;
        CfCheck(CD_LABEL,err,0);
        return;
      }
    }
  }
  CfCheck(CD_LABEL,0,0);
}
CdRun;

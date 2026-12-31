//A catch whose own code throws. It goes to the catch outside it, and each catch runs once. Before
//31 Dec 2026 the inner one was called again and again until the stack had run over.
I64 cc_in,cc_out,cc_ch;

U0 CcCatch1()
{
  cc_in=cc_out=cc_ch=0;
  try {
    try
      throw('First',TRUE);
    catch {
      cc_in++;
      if (cc_in<20) throw('Second',TRUE);
      Fs->catch_except=TRUE;	//Only in a system without the repair
    }
  } catch {
    cc_out++;
    cc_ch=Fs->except_ch;
    Fs->catch_except=TRUE;
  }
  CfCheck("catch throws: inner",cc_in,1);
  CfCheck("catch throws: outer",cc_out,1);
  CfCheck("catch throws: which",cc_ch,'Second');
}

U0 CcCatch3(I64 n)
{
  try
    throw('A',TRUE);
  catch
    if (n&1) throw('B',TRUE);
    else Fs->catch_except=TRUE;
}

U0 CcCatch2()
{//A try inside a catch keeps what it catches, and the task's list is as it was
  I64 local=1234,n=0;
  CExcept *was=Fs->last_except;
  cc_in=cc_out=0;
  try
    throw('First',TRUE);
  catch {
    try
      throw('Within',TRUE);
    catch {
      cc_in++;
      Fs->catch_except=TRUE;
    }
    cc_out++;
    Fs->catch_except=TRUE;
  }
  CfCheck("try in a catch: inner",cc_in,1);
  CfCheck("try in a catch: outer",cc_out,1);
  CfCheck("try in a catch: local",local,1234);
  for (n=0;n<1000;n++)
    try
      CcCatch3(n);
    catch
      Fs->catch_except=TRUE;
  CfCheck("a thousand times",n,1000);
  CfCheck("nothing left in the list",Fs->last_except==was,TRUE);
}

U0 CcCatch4()
{//A catch that handled one of its own and then passes on what it came for: the outer catch gets
//the first one, and the inner one's TRUE doesn't count for it
  I64 local=5678;
  cc_in=cc_out=cc_ch=0;
  try {
    try
      throw('First',TRUE);
    catch {
      try
	throw('Within',TRUE);
      catch {
	cc_in++;
	Fs->catch_except=TRUE;
      }
      if (Fs->except_ch=='First') cc_in+=10;
    }
    cc_in+=100;		//Never here: the first catch didn't take it
  } catch {
    cc_out++;
    cc_ch=Fs->except_ch;
    Fs->catch_except=TRUE;
  }
  CfCheck("passes on: inner",cc_in,11);
  CfCheck("passes on: outer",cc_out,1);
  CfCheck("passes on: which",cc_ch,'First');
  CfCheck("passes on: local",local,5678);
}

U0 CcTaken()
{
  try
    throw('First',TRUE);
  catch {
    try
      throw('Within',TRUE);
    catch
      Fs->catch_except=TRUE;
    Fs->catch_except=TRUE;
  }
}

U0 CcCatch5()
{//The caller's variables, which may be in registers
  I64 reg RSI a=1,reg RDI b=2,reg R10 c=3,reg R11 d=4,reg R12 e=5,reg R13 f=6,reg R14 g=7,reg R15 h=8;
  CcTaken;
  a=a+10*b+100*c+1000*d+10000*e+100000*f+1000000*g+10000000*h;
  CfCheck("registers of the caller",a,87654321);
}

CcCatch1;
CcCatch2;
CcCatch4;
CcCatch5;

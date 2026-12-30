//Continue.HC - test of 'continue' (docs/SQLITE-CALICO-C.md 1.2). Run by lang.sh with the new
//compiler. It writes C:/Temp/Test.TXT: one line a check, then PASS or FAILED.

U8 ct_out[0x2000];
I64 ct_fails=0,ct_checks=0;

U0 CtCheck(U8 *name,I64 got,I64 want)
{
  ct_checks++;
  if (got!=want) {
    ct_fails++;
    CatPrint(ct_out,"FAIL %s: got %d, want %d\n",name,got,want);
  }
}

//Each loop leaves out its first round (0), round 2 and its last (5): 1+3+4=8.
I64 CtFor()
{//The step must still run, or this would not end.
  I64 i,s=0;
  for (i=0;i<6;i++) {
    if (i==0 || i==2 || i==5)
      continue;
    s+=i;
  }
  return s*100+i;		//806
}

I64 CtWhile()
{//continue goes to the condition.
  I64 i=-1,s=0,tests=0;
  while (++tests && i<5) {
    i++;
    if (i==0 || i==2 || i==5)
      continue;
    s+=i;
  }
  return s*100+tests;		//807
}

I64 CtDo()
{//continue goes to the condition, not to the top: the last round must still end the loop.
  I64 i=0,s=0,tops=0;
  do {
    tops++;
    if (i==0 || i==2 || i==5)
      continue;
    s+=i;
  } while (++i<6);
  return s*100+tops;		//806
}

I64 CtNested()
{//Only the nearest loop. Also a body that is nothing but continue.
  I64 i,j,k=0,s=0;
  for (i=0;i<4;i++) {
    for (j=0;j<4;j++) {
      if (j==1)
	continue;
      s+=1;
    }
    while (k<2) {
      k++;
      continue;
    }
    do
      if (i>0)
	continue;
    while (FALSE);
    if (i==1)
      continue;
    s+=100;
  }
  for (i=0;i<3;i++)
    continue;
  return s*10+i+k*1000;		//12 inner + 300 = 312: 3120+3+2000
}

I64 CtIfElse()
{
  I64 i,s=0;
  for (i=0;i<6;i++) {
    if (i<2) {
      {
	continue;
      }
    } else if (i<4)
      s+=i;
    else
      continue;
    s+=10;
  }
  return s;			//2+3+20
}

I64 CtSwitch()
{//In a switch, continue goes on with the loop around it; break leaves only the switch.
  I64 i,s=0;
  for (i=0;i<8;i++) {
    switch (i) {
      case 0:
	continue;
      case 1:
	s+=1;
	break;
      case 2...3:
	if (i==3)
	  continue;
	s+=2;
	break;
      case 4:
	switch (i) {		//A switch in a switch
	  case 4:
	    continue;
	}
	s+=1000000;
	break;
      case 7:
	continue;		//The last round
      default:
	s+=4;
    }
    s+=100;
  }
  return s*10+i;		//i=1,2: 1+2; 5,6: 8; after the switch 4 rounds
}

I64 CtStart()
{//Cases between start: and end:, whose shared code is run as a subroutine.
  I64 i,s=0,shared=0,after=0;
  for (i=0;i<6;i++) {
    switch (i) {
      start:
	shared++;
	case 0:
	  if (i==0)
	    continue;
	  s+=1000;
	  break;
	case 1:
	  continue;
	case 2:
	  s+=1;
	  break;
      end:
	after++;
	break;
      case 3:
	continue;
      default:
	s+=10;
    }
    s+=100;
  }
  return s*10000+shared*100+after*10+i;
}

I64 CtStartLoop()
{//A loop of its own inside the shared code may use continue.
  I64 i,j,s=0;
  for (i=0;i<2;i++) {
    switch (i) {
      start:
	for (j=0;j<3;j++) {
	  if (j==1)
	    continue;
	  s++;
	}
	case 0:
	  break;
	case 1:
	  break;
      end:
	break;
    }
  }
  return s;			//4
}

I64 CtInTry()
{//A loop inside try, and inside catch, may use it.
  I64 i,s=0;
  try {
    for (i=0;i<4;i++) {
      if (i==1)
	continue;
      s+=1;
    }
    throw('Ct');
  } catch {
    for (i=0;i<4;i++) {
      if (i==1)
	continue;
      s+=10;
    }
    Fs->catch_except=TRUE;
  }
  return s;			//33
}

I64 CtRegs()
{//Many live variables, so some are in registers and some on the stack.
  I64 a=1,b=2,c=3,d=4,e=5,f=6,g=7,h=8,i,s=0;
  for (i=0;i<10;i++) {
    a+=b; c+=d;
    if (i&1)
      continue;
    e+=f; g+=h;
    s+=a+c+e+g;
  }
  return s+a*1000+c*100000;	//a=21 c=43; e=11+6k, g=15+8k, k=0..4, s=36+26k summed
}

Bool CtRefused(U8 *src)
{//TRUE if the compiler refuses src. Nothing is run.
  CCmpCtrl *cc=CmpCtrlNew(src,CCF_DONT_FREE_BUF);
  Bool res=FALSE;
  U8 *mc;
  I64 type;
  QueIns(cc,Fs->last_cc);
  try {
    Lex(cc);
    while (cc->token) {
      mc=LexStmt2Bin(cc,&type);
      if (mc!=INVALID_PTR)
	Free(mc);
    }
  } catch {
    res=Fs->except_ch=='Compiler';
    Fs->catch_except=TRUE;
  }
  QueRem(cc);
  return res;
}

//Statements at the top level of a file are compiled one by one; continue works there too.
I64 ct_i,ct_top=0;
for (ct_i=0;ct_i<5;ct_i++) {
  if (ct_i==2)
    continue;
  ct_top+=ct_i;
}

U0 CtMain()
{
  CtCheck("for",CtFor,806);
  CtCheck("while",CtWhile,807);
  CtCheck("do",CtDo,806);
  CtCheck("nested",CtNested,5123);
  CtCheck("if and braces",CtIfElse,25);
  //i=1: 1+100. i=2: 2+100. i=5,6: 4+100 each. 0,3,4,7 continue.
  CtCheck("switch",CtSwitch,(1+2+4+4+400)*10+8);
  //shared runs for i=0,1,2. i=0 continue; 1 continue; 2: s+=1, after++, s+=100; 3 continue;
  //4,5: s+=10+100.
  CtCheck("start/end",CtStart,321*10000+300+10+6);
  CtCheck("loop in shared code",CtStartLoop,4);
  CtCheck("loops in try and catch",CtInTry,33);
  CtCheck("registers",CtRegs,440+21*1000+43*100000);
  CtCheck("top level",ct_top,8);
  //These must all be refused.
  CtCheck("outside a loop",CtRefused("U0 CtBad1() { continue; }"),TRUE);
  CtCheck("top level outside a loop",CtRefused("continue;"),TRUE);
  CtCheck("after a loop",CtRefused("U0 CtBad2() { while (FALSE) ; continue; }"),TRUE);
  CtCheck("switch without a loop",
	CtRefused("U0 CtBad3(I64 i) { switch (i) { case 1: continue; } }"),TRUE);
  CtCheck("try in a loop",
	CtRefused("U0 CtBad4() { while (TRUE) { try { continue; } catch ; } }"),TRUE);
  CtCheck("catch in a loop",
	CtRefused("U0 CtBad5() { while (TRUE) { try ; catch { continue; } } }"),TRUE);
  CtCheck("lock in a loop",CtRefused("U0 CtBad6() { while (TRUE) lock { continue; } }"),TRUE);
  CtCheck("shared code after start:",CtRefused(
	"U0 CtBad7(I64 i) { while (TRUE) switch (i) { start: continue; case 1: break; end: break; } }"),
	TRUE);
  CtCheck("for step",CtRefused("U0 CtBad8() { I64 i; for (i=0;i<3;continue) i++; }"),TRUE);
  CatPrint(ct_out,"%d checks, %d failed\n",ct_checks,ct_fails);
  if (ct_fails)
    CatPrint(ct_out,"FAILED\n");
  else
    CatPrint(ct_out,"PASS\n");
  FileWrite("C:/Temp/Test.TXT",ct_out,StrLen(ct_out));
}

CtMain;;

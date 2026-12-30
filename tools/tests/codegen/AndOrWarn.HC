//AndOrWarn.HC - test of OPTf_WARN_AND_OR_VALUE (docs/SQLITE-CALICO-C.md 1.3). Run by lang.sh
//with the new compiler. It writes C:/Temp/Test.TXT: one line a failure, then PASS or FAILED.

U8 aw_out[0x2000];
I64 aw_fails=0,aw_checks=0;

I64 AwWarns(U8 *src,Bool on=TRUE)
{//How many warnings compiling src gives, with the option on or off. -1: it didn't compile.
//Nothing is run. Other warnings would be counted too, so the snippets give none.
  CCmpCtrl *cc=CmpCtrlNew(src,CCF_DONT_FREE_BUF);
  I64 res,type;
  U8 *mc;
  QueIns(cc,Fs->last_cc);
  BEqu(&cc->opts,OPTf_WARN_AND_OR_VALUE,on);
  try {
    Lex(cc);
    while (cc->token) {
      mc=LexStmt2Bin(cc,&type);
      if (mc!=INVALID_PTR)
	Free(mc);
    }
    res=cc->warning_cnt;
  } catch {
    res=-1;
    Fs->catch_except=TRUE;
  }
  QueRem(cc);
  return res;
}

U0 AwCheck(U8 *src,I64 want,Bool on=TRUE)
{
  I64 got=AwWarns(src,on);
  aw_checks++;
  if (got!=want) {
    aw_fails++;
    CatPrint(aw_out,"FAIL %d warnings, want %d: %s\n",got,want,src);
  }
}

U0 AwMain()
{
  //Used as a value: must warn.
  AwCheck("I64 Aw01(I64 a,I64 b) { return a&&b; }",1);
  AwCheck("I64 Aw02(I64 a,I64 b) { return a||b; }",1);
  AwCheck("I64 Aw03(I64 a,I64 b) { I64 x; x=a||b; return x; }",1);
  AwCheck("I64 Aw04(I64 a,I64 b) { return AbsI64(a&&b); }",1);
  AwCheck("U0 Aw05F(I64 v) { no_warn v; } U0 Aw05(I64 a,I64 b) { Aw05F(a&&b); }",1);
  AwCheck("I64 Aw06(I64 a,I64 b) { return !(a&&b); }",1);
  AwCheck("I64 Aw07(I64 *p) { return p && *p; }",1);
  AwCheck("I64 Aw08(I64 a,I64 b,I64 c) { I64 x=a&&b||c; return x; }",2);
  AwCheck("I64 Aw09(I64 a,I64 b) { if ((a&&b)==1) return 1; return 0; }",1);
  AwCheck("I64 Aw10(I64 a,I64 b) { return 5<a<10 && b; }",1);
  //Conditions: no warning.
  AwCheck("I64 Aw20(I64 a,I64 b) { if (a&&b) return 1; return 0; }",0);
  AwCheck("I64 Aw21(I64 a,I64 b,I64 c) { while (a||b&&c) { a=0; b=0; } return a; }",0);
  AwCheck("I64 Aw22(I64 a,I64 b) { if (!(a&&b)) return 1; return 0; }",0);
  AwCheck("I64 Aw23(I64 a,I64 b) { for (;a&&b;) a=0; return a; }",0);
  AwCheck("I64 Aw24(I64 a,I64 b) { do a--; while (a>0 && b); return a; }",0);
  AwCheck("I64 Aw25(I64 a,I64 b,I64 c) { if ((a||b)&&!(c||a)) return 1; else return 0; }",0);
  AwCheck("I64 Aw26(I64 i) { return 5<i<10; }",0);
  AwCheck("I64 Aw27(I64 i) { if (5<i<10 && i!=7) return 1; return 0; }",0);
  AwCheck("I64 Aw28(I64 a,I64 b) { return a^^b; }",0);	//Both sides must run anyway
  //Off by default: a fresh compile has the option off.
  AwCheck("I64 Aw30(I64 a,I64 b) { return a&&b; }",0,FALSE);
  //The way a program turns it on.
  AwCheck("#exe {Option(OPTf_WARN_AND_OR_VALUE,ON);}\nI64 Aw31(I64 a,I64 b) { return a&&b; }",
	1,FALSE);
  CatPrint(aw_out,"%d checks, %d failed\n",aw_checks,aw_fails);
  if (aw_fails)
    CatPrint(aw_out,"FAILED\n");
  else
    CatPrint(aw_out,"PASS\n");
  FileWrite("C:/Temp/Test.TXT",aw_out,StrLen(aw_out));
}

AwMain;;

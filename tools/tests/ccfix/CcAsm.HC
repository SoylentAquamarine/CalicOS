//CcAsm.HC - the assembler's addresses with two registers, checked byte by byte. #included by
//CcFix.HC. Up to Calico C 0.8 [R12+RCX] became [RCX], and [R12+RCX*8] became [RSP+RCX*8].

asm {
_CF_ASM::
	MOV	RAX,[R12+RCX]
	MOV	RAX,[R12+RCX*8]
	MOV	RAX,[RCX*8+R12]
	MOV	RAX,[RSP+RCX*8]
	MOV	RAX,[RCX+RSP]
	MOV	RAX,[R12+RSP]
	MOV	RAX,[RAX+R12*8]
	MOV	RAX,[R13+RCX*4]
	MOV	RAX,[R12]
	MOV	RAX,16[R12]
	MOV	RAX,[RSP]
	MOV	RAX,[RAX+RCX*8]
	MOV	RAX,[R12*8]
	MOV	RAX,16[R12+RCX*8]
_CF_ASM_END::
	RET
}
_extern _CF_ASM U0 CfAsm();
_extern _CF_ASM_END U0 CfAsmEnd();

U0 CaTest()
{
  U8 *want="498B040C498B04CC498B04CC488B04CC488B040C4A8B04244A8B04E0498B448D00498B0424498B442410488B0424488B04C84A8B04E500000000498B44CC10",*now=&CfAsm;
  I64 i,j,bad=-1,n=StrLen(want)/2;
  CfCheck("assembler, length",&CfAsmEnd(U8 *)-now,n);
  for (i=0;i<n && bad<0;i++) {
    j=want[2*i]-'0';
    if (j>9) j-=7;
    j=j*16+want[2*i+1]-'0';
    if ('A'<=want[2*i+1]) j-=7;
    if (now[i]!=j) bad=i;
  }
  CfCheck("assembler, first wrong byte",bad,-1);
}
CaTest;

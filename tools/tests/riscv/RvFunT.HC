//RvFunT.HC - tools/tests/riscv_vm.py runs it in CalicOS after RvGenT.HC. It compiles the
//projects for RISC-V with RvFun and runs the language test on x86-64 for the comparison.
#include "C:/Temp/RvDrive.HC"

"RVT rule %d\n",RvCompile("C:/Temp/RuleRv.HC","C:/Temp/RuleRv.IMG");
"RVT lang %d\n",RvCompile("C:/Temp/LangRv.HC","C:/Temp/LangRv.IMG");
#include "C:/Temp/LangX86.HC"
"RVT x86 %d\n",tx_len;
"RVT lang again %d\n",RvCompile("C:/Temp/LangRv.HC","C:/Temp/LangRv2.IMG");
"RVT assign %d %d %d\n",RvCompile("C:/Temp/AssignMem.HC","C:/Temp/AssignMem.IMG"),
	RvCompile("C:/Temp/AssignLoc.HC","C:/Temp/AssignLoc.IMG"),
	RvCompile("C:/Temp/AssignMore.HC","C:/Temp/AssignMore.IMG");
"RVT fun end\n";

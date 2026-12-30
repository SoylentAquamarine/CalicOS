//CcFixB.HC - part of CcFix.HC. The address of an imported function isn't known when the file
//is loaded: Cmp must refuse this table, as it always did.
#include "/System/Kernel/KernelA.HH"
#include "/System/Compiler/CompilerA.HH"
#exe {Option(OPTf_EXTERNS_TO_IMPORTS,ON);};
#include "/System/Kernel/KernelB.HH"
#include "/System/Kernel/KernelC.HH"
#exe {Option(OPTf_EXTERNS_TO_IMPORTS,OFF);};

I64 cfb_tab[1]={&FileRead};

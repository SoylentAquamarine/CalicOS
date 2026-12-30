//ProbeTab.HC compiled to a file: Cmp starts from nothing, not even I64, so it needs the
//kernel's headers first, the way Compiler.PRJ includes them.
#include "/System/Kernel/KernelA.HH"
#include "/System/Compiler/CompilerA.HH"
#exe {Option(OPTf_EXTERNS_TO_IMPORTS,ON);};
#include "/System/Kernel/KernelB.HH"
#include "/System/Kernel/KernelC.HH"
#exe {Option(OPTf_EXTERNS_TO_IMPORTS,OFF);};
#define PROBE_AOT 1
#include "C:/Temp/ProbeTab.HC"

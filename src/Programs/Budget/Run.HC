#needs read "~/Budget" "to import your previous accounts and entries on first use"
#ifjit	//Started with #include, as the Start menu does: it needs what only programs in ring 3 have
R3App(__DIR__ "/Run.HC");
#else
Cd(__DIR__);;
#include "Load"
ProgHelp(__DIR__ "/Help.DD");
Budget;
ProgHelp;
#endif
;

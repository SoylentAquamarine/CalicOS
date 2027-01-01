#ifjit	//Started with #include: it needs what only programs in ring 3 have
R3App(__DIR__ "/Run.HC");
#else
#needs parts "AIs" "the players that come with it"
#needs parts "~/ToTheFront" "players you wrote yourself"
Cd(__DIR__);;
#include "Load"
ProgHelp(__DIR__ "/Help.DD");
ToTheFront;
ProgHelp;
#endif

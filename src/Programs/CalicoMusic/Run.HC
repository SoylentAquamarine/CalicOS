//Calico Music: write songs, play them, keep them.
#ifjit	//Started with #include: it needs what only programs in ring 3 have
R3App(__DIR__ "/Run.HC");
#else
Cd(__DIR__);;
#include "Load"
ProgHelp(__DIR__ "/Help.DD");
CalicoMusic;
ProgHelp;;
#endif

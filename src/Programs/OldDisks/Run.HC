//Old disks: opens a disk image of an Atari. Files does this for you; started alone it asks for one.
#ifjit	//Started with #include: it needs what only programs in ring 3 have
R3App(__DIR__ "/Run.HC");
#else
Cd(__DIR__);;
#include "Load"
I64 od_file=PickGiven;
if (!od_file) od_file=PickFile;
if (od_file) OldDisk(od_file);
#endif

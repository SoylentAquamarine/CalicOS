Cd(__DIR__);;

//If these are not present in /Home, it uses the version in the root dir.  You
//can make your own, modified, version of these files in your /Home directory.
#include "~/HomeLocalize"
#include "/System/Adam/Opt/Boot/MakeBoot"
#include "/System/Adam/Opt/Utils/MakeUtils"
#include "~/HomeWrappers"
MapFileLoad("::/System/Kernel/Kernel");
MapFileLoad("::/System/Compiler/Compiler");

#include "::/Programs/CalicoMusic/Load"
#include "~/CalicOS/MakeCalicOS"
#include "~/HomeKeyPlugIns"
#include "~/HomeSys"
Cd("..");;

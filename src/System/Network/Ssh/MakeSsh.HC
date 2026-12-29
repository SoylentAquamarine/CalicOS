//MakeSsh.HC - loads the SSH server into the Adam task. Needs the network (MakeNetAll) first,
//and Keys.HC, which the build makes (tools/ssh-keys.py). NetBoot.HC loads this and starts it.
Cd(__DIR__);;
#include "::/etc/ssh/Keys"
#include "Crypto"
#include "Ssh"

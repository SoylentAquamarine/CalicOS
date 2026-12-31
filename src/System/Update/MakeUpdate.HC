//MakeUpdate.HC - loads the updater into the Adam task, after the network and Settings.
Cd(__DIR__);;
if (!HashFind("Ed25519Verify",Fs->hash_table,HTT_FUN))
  ExeFile("::/System/Network/Ssh/Crypto");
#include "Update"

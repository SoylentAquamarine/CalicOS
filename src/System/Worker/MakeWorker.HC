//MakeWorker.HC - loads the test worker into the Adam task, after the network, the settings and the updater.
Cd(__DIR__);;
if (!HashFind("Ed25519Verify",Fs->hash_table,HTT_FUN))
  ExeFile("::/System/Network/Ssh/Crypto");
#include "Worker"
WkStart;

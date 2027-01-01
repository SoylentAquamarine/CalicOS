//MakeSshOut.HC - loads the SSH client into the Adam task, after the network, the updater and, if
//this computer has one, the SSH server: they share Crypto.HC and SshPkt.HC, which are loaded once.
if (!HashFind("Ed25519Verify",Fs->hash_table,HTT_FUN))
  ExeFile("::/System/Network/Ssh/Crypto");
if (!HashFind("SshSendPkt",Fs->hash_table,HTT_FUN))
  ExeFile("::/System/Network/Ssh/SshPkt");
ExeFile("::/System/Network/Ssh/SshTerm");
ExeFile("::/System/Network/Ssh/SshOut");

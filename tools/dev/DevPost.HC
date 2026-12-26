//DevPost.HC - put after NetBoot.HC by tools/qemu-dev.sh. DEV_RUN is replaced by the test file.
try
  ExeFile("C:/Home/Dev/DEV_RUN");
catch {
  Fs->catch_except=TRUE;
  "\nDEV: EXCEPTION in DEV_RUN\n";
}
FileWrite("C:/Home/Dev/Log.TXT",dev_log,dev_len);
if (StrCmp("DEV_RUN","SshUp.HC") && !FileFind("C:/Home/Dev/Done.TXT"))
  FileWrite("C:/Home/Dev/Done.TXT","1",1);

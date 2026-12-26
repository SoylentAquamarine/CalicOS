//SshUp.HC - for tools/qemu-dev.sh: keeps Out.TXT up to date with the address and the SSH log,
//every 5 s for 15 minutes. In its own task: Adam must stay free, because exceptions and compiler
//errors anywhere wait for Adam (AdamLog, AdamErr).
U0 SshUpTask(I64 dummy=0)
{
  I64 i;
  U8 *o;
  no_warn dummy;
  for (i=0;i<180 && !(net.ip && ssh_task);i++)
    Sleep(1000);
  for (i=0;i<180;i++) {
    o=MStrPrint("ip %X ssh_on %d\n%s",net.ip,ssh_on,ssh_log);
    FileWrite("C:/Home/Dev/Out.TXT",o,StrLen(o));
    Free(o);
    if (!i)
      FileWrite("C:/Home/Dev/Done.TXT","1",1);
    Sleep(5000);
  }
}
Spawn(&SshUpTask,NULL,"SshUp");

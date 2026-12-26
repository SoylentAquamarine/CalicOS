//DevPre.HC - put in front of BootLog.HC by tools/qemu-dev.sh: keeps everything Adam prints.
U8 *dev_log=CAlloc(0x40000);
I64 dev_len=0;
Bool DevPutKey(I64 ch,I64 sc)
{
  no_warn sc;
  if (Fs==adam_task && dev_len<0x3FFFF && 0<ch<256)
    dev_log[dev_len++]=ch;
  return FALSE;
}
Bool DevPutS(U8 *st)
{
  if (Fs==adam_task)
    while (*st && dev_len<0x3FFFF)
      dev_log[dev_len++]=*st++;
  return FALSE;
}
KeyDevAdd(&DevPutKey,&DevPutS,0x10000002,FALSE);
U0 DevLogTask(I64 dummy=0)
{//Save the log every 5 s, so that it is there even if something fails
  I64 i;
  no_warn dummy;
  for (i=0;i<200;i++) {
    Sleep(5000);
    FileWrite("C:/Home/Dev/Log.TXT",dev_log,dev_len);
  }
}
Spawn(&DevLogTask,NULL,"DevLog");

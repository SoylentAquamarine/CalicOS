//Several tasks in one program: they take turns when one waits
I64 cnt[3],ended=0,order=0,last=-1;
U0 EndCB()
{
  ended++;
  Exit;
}
U0 Worker(I64 i)
{
  I64 local=i*100;
  Fs->task_end_cb=&EndCB;
  while (cnt[i]<20) {
    cnt[i]++;
    if (last!=i) order++;
    last=i;
    Sleep(5);
    if (local!=i*100) "BAD local\n";
    try
      if (cnt[i]==10) throw('Ten');
    catch {
      if (Fs->except_ch!='Ten') "BAD throw\n";
      Fs->catch_except=TRUE;
    }
  }
}
U0 Forever(I64 i)
{
  Fs->task_end_cb=&EndCB;
  no_warn i;
  while (TRUE) Sleep(1);
}
U0 Main()
{
  CTask *t[3],*f;
  I64 i;
  for (i=0;i<3;i++) t[i]=Spawn(&Worker,i,"Worker",,Fs);
  f=Spawn(&Forever,NULL,"Forever",,Fs);
  for (i=0;i<3;i++) DeathWait(&t[i]);
  if (cnt[0]!=20 || cnt[1]!=20 || cnt[2]!=20) "BAD counts\n";
  if (order<30) "BAD turns %d\n",order;
  if (!TaskValidate(f)) "BAD: ended by itself\n";
  Suspend(f);
  Sleep(20);
  Suspend(f,FALSE);
  Kill(f);
  if (TaskValidate(f) || ended!=4) "BAD end %d\n",ended;
  "end\n";
}
Main;
;

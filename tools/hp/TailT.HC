CTask *boot_once_task=NULL;	//The boot shell that runs Once.HC (Once.HC sets it)

U0 BootDocTail(U8 *s,U8 *title,CTask *task)
{//The end of a task's text: errors from loading the drivers and network land there.
  I64 n,i,j;
  U8 *d;
  if (!task || !TaskValidate(task) || !task->put_doc)
    return;
  try {
    d=DocSave(task->put_doc,&n);
    i=n-1500;
    if (i<0) i=0;
    CatPrint(s,"%s says:\n",title);
    j=StrLen(s);
    for (;i<n;i++)
      if (d[i]=='\n' || d[i]>=32 && d[i]<127)
	s[j++]=d[i];
    s[j++]='\n';
    s[j]=0;
    Free(d);
  } catch
    Fs->catch_except=TRUE;
}

U0 BootAdamTail(U8 *s)
{//Every task's window (at most 20): Adam first, then the boot shell and the rest.
  CTask *t=adam_task;
  I64 k=0;
  do {
    BootDocTail(s,t->task_name,t);
    t=t->next_task;
  } while (t!=adam_task && ++k<20);
}

U8 *tt_s=CAlloc(50000);
BootAdamTail(tt_s);
"len %d\n",StrLen(tt_s);

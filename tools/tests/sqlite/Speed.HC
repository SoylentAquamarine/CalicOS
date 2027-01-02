//Speed.HC - speed.py: the time of each statement of C:/Temp/Speed.SQL, one a line, and where the
//time goes: with the word "profile" in Ops.TXT the timer notes 1000 times a second which
//function runs and who called it. speed.py puts the lines that load SQLite in front.

#define SP_DEPTH	16
#define SP_MAX		0x200000

I64 *sp_buf=NULL,sp_cnt=0,sp_on=0;
CTask *sp_task=NULL;

U0 SpTick(CTask *task)
{//In the timer interrupt. A sample is SP_DEPTH addresses, the running function first.
  I64 k,a;
  if (sp_on && sp_cnt+SP_DEPTH<=SP_MAX) {
    for (k=0;k<SP_DEPTH;k++) {
      a=0;
      if (task==sp_task || !k)
	a=TaskCaller(task,k,TRUE);
      if (task==Gs->idle_task)
	a=0;
      sp_buf[sp_cnt++]=a;
    }
  }
}

I64 SpCompare(I64 a,I64 b)
{
  return a-b;
}

U0 SpReport()
{//First the name of each address, then the samples. speed.py adds them up.
  I64 i,k,last=0,*all=MAlloc(sp_cnt*8+8);
  MemCpy(all,sp_buf,sp_cnt*8);
  QSortI64(all,sp_cnt,&SpCompare);
  for (i=0;i<sp_cnt;i++)
    if (all[i]!=last) {
      last=all[i];
      TOut("A %X %p\n",last,last);
    }
  Free(all);
  for (i=0;i<sp_cnt;i+=SP_DEPTH) {
    TOut("S");
    for (k=0;k<SP_DEPTH && sp_buf[i+k];k++)
      TOut(" %X",sp_buf[i+k]);
    TOut("\n");
  }
}

U0 SpMain()
{
  Csqlite3 *db=NULL;
  U8 *script,*line,*next,*err=NULL;
  F64 t;
  I64 rc,n=0,first=0;
  Bool prof;
  TStart("C:/Temp/Ops.TXT");
  prof=StrFind("profile",t_in)!=NULL;
  if (prof) {
    sp_buf=MAlloc(SP_MAX*8);
    sp_task=Fs;
    Gs->profiler_timer_irq=&SpTick;
  }
  sqlite3_initialize;
  script=FileRead("C:/Temp/Speed.SQL");
  Del("C:/Temp/speed.db",FALSE,FALSE,FALSE);
  if (sqlite3_open("C:/Temp/speed.db",&db))
    TOut("FAIL open\n");
  line=script;
  while (*line) {
    next=StrFirstOcc(line,"\n");
    *next++=0;
    first=sp_cnt;
    sp_on=prof;
    t=tS;
    rc=sqlite3_exec(db,line,NULL,NULL,&err);
    t=tS-t;
    sp_on=0;
    TOut("T %d %0.6f\n",n,t);
    if (rc)
      TOut("FAIL %d: %d %s\n",n,rc,err);
    sqlite3_free(err);
    err=NULL;
    SqSerial("T %d %0.3f\n",n,t);
    if (prof) {
      SpReport;
      sp_cnt=0;
    }
    n++;
    line=next;
  }
  sqlite3_close(db);
  Gs->profiler_timer_irq=NULL;
  TOut("END\n");
  TSave("C:/Temp/Test.TXT");
}

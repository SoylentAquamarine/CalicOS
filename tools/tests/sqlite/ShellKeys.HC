//ShellKeys.HC - step 17, the typed half of shell.py. Each SQ-KEYS line on the serial port asks
//shell.py to type; what the terminal then holds goes to a file.

U8 *ts_log=StrNew("");

U0 TsLog(U8 *fmt,...)
{
  U8 *a=StrPrintJoin(NULL,fmt,argc,argv),*b=MStrPrint("%s%s\n",ts_log,a);
  Free(a);
  Free(ts_log);
  ts_log=b;
  FileWrite("C:/Temp/Log.TXT",ts_log,StrLen(ts_log));
}

U0 TsSave(U8 *file)
{
  I64 size;
  U8 *p=DocSave(DocPut,&size);
  FileWrite(file,p,size);
  Free(p);
}

I64 ts_t=cnts.jiffies,ts_m=TaskMemUsed(adam_task);
SqlLoad;
TsLog("load_ms %d",cnts.jiffies-ts_t);
TsLog("load_bytes %d",TaskMemUsed(adam_task)-ts_m);
TsSave("C:/Temp/load.DD");	//shell.py: nothing was compiled again

DocClear;
SqSerial("SQ-KEYS help\n");
Sql("C:/Home/my.db");
TsSave("C:/Temp/khelp.DD");

DocClear;
SqSerial("SQ-KEYS shell\n");
Sql("C:/Temp/q.db");
TsSave("C:/Temp/kshell.DD");
TsLog("quit_journal %d",FileFind("C:/Temp/q.db-journal"));
DocClear;
TsLog("rc_after %d",Sql("C:/Temp/q.db",".tables\nSELECT count(*) AS n FROM q; INSERT INTO q VALUES('later');"));
TsSave("C:/Temp/after.DD");

//Shift-Esc in a window of its own.
U0 TsEsc()
{
  CTask *t=User;
  I64 i,seen=0;
  Sleep(1000);
  XTalk(t,"Sql(\"C:/Temp/q.db\");\n");
  Sleep(1500);
  SqSerial("SQ-KEYS esc\n");
  for (i=0;i<600 && TaskValidate(t);i++) {
    if (FileFind("C:/Temp/q.db-journal"))
      seen=1;
    Sleep(100);
  }
  Sleep(2000);
  TsLog("esc_journal_seen %d",seen);
  TsLog("esc_dead %d",!TaskValidate(t));
  TsLog("esc_journal %d",FileFind("C:/Temp/q.db-journal"));
}
TsEsc;
TsLog("END");

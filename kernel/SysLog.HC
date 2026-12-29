//CalicOS system log: messages from drivers and services go here, not onto whatever window is
//in front. The last SYSLOG_SIZE bytes are kept in memory, oldest dropped first; each line
//starts with the seconds since start-up. Shown by Start > System > Messages (SysLogTxt).
#define SYSLOG_SIZE	0x10000

U8 *syslog_buf=NULL;
I64 syslog_len=0,syslog_lock=0;

public U0 SysLog(U8 *fmt,...)
{//Add a message to the system log. Thread safe; never prints.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv),*line;
  I64 n,drop;
  line=MStrPrint("%8.3f %s",tS,buf);
  n=StrLen(line);
  if (n>SYSLOG_SIZE/2) n=SYSLOG_SIZE/2;
  while (LBts(&syslog_lock,0))
    Yield;
  if (!syslog_buf) syslog_buf=CAlloc(SYSLOG_SIZE+1);
  if (syslog_len+n>SYSLOG_SIZE) {//Drop whole old lines
    drop=syslog_len+n-SYSLOG_SIZE;
    while (drop<syslog_len && syslog_buf[drop-1]!='\n')
      drop++;
    MemCpy(syslog_buf,syslog_buf+drop,syslog_len-drop);
    syslog_len-=drop;
  }
  MemCpy(syslog_buf+syslog_len,line,n);
  syslog_len+=n;
  syslog_buf[syslog_len]=0;
  LBtr(&syslog_lock,0);
  Free(line);
  Free(buf);
}

public U8 *SysLogTxt()
{//The system log as one text, a copy: Free it after.
  U8 *res;
  while (LBts(&syslog_lock,0))
    Yield;
  if (syslog_buf)
    res=StrNew(syslog_buf);
  else
    res=StrNew("");
  LBtr(&syslog_lock,0);
  return res;
}

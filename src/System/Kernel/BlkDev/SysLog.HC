//CalicOS system log: messages from drivers and services go here, not onto whatever window is
//in front. The last SYSLOG_SIZE bytes are kept in memory, oldest dropped first; each line
//starts with the seconds since start-up. Shown by Start > System > Messages (Console).
#define SYSLOG_SIZE	0x10000

U8 *syslog_buf=NULL;
I64 syslog_len=0,syslog_lock=0,
	syslog_total=0;	//bytes logged since start-up, dropped ones included

U0 SysLogLock()
{//Interrupts off on this CPU while the lock is held, and spin, never Yield: SysLog is also
//called from interrupt handlers (USB messages from KbdMsHndlr). One that Yielded for a lock
//its own interrupted task held hung the whole machine, the HP's first SysLog kernel included.
  while (LBts(&syslog_lock,0))
    ;
}

public U0 SysLog(U8 *fmt,...)
{//Add a message to the system log. Any task, any CPU, also inside interrupts; never prints.
  U8 *buf=StrPrintJoin(NULL,fmt,argc,argv),*line,*nb=NULL;
  I64 n,drop;
  line=MStrPrint("%8.3f %s",tS,buf);
  n=StrLen(line);
  if (n>SYSLOG_SIZE/2) n=SYSLOG_SIZE/2;
  if (!syslog_buf) nb=CAlloc(SYSLOG_SIZE+1); //Allocate outside the lock
  PUSHFD
  CLI
  SysLogLock;
  if (!syslog_buf) {
    syslog_buf=nb;
    nb=NULL;
  }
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
  syslog_total+=n;
  LBtr(&syslog_lock,0);
  POPFD
  Free(nb);
  Free(line);
  Free(buf);
}

public U8 *SysLogTxt()
{//The system log as one text, a copy: Free it after.
  U8 *res=CAlloc(SYSLOG_SIZE+1); //Allocate outside the lock
  PUSHFD
  CLI
  SysLogLock;
  if (syslog_buf)
    MemCpy(res,syslog_buf,syslog_len+1);
  LBtr(&syslog_lock,0);
  POPFD
  return res;
}

public I64 SysLogTotal()
{//Bytes logged since start-up. Larger than before: there are new messages.
  return syslog_total;
}

public U8 *SysLogSince(I64 *_pos)
{//What was logged after position *_pos (0: everything still kept), a copy: Free it after.
//*_pos becomes the position after it.
  I64 i;
  U8 *res=CAlloc(SYSLOG_SIZE+1); //Allocate outside the lock
  PUSHFD
  CLI
  SysLogLock;
  i=*_pos-(syslog_total-syslog_len);
  if (i<0) i=0;	//Older ones were dropped
  if (syslog_buf && i<syslog_len)
    MemCpy(res,syslog_buf+i,syslog_len-i+1);
  *_pos=syslog_total;
  LBtr(&syslog_lock,0);
  POPFD
  return res;
}

//Beat.HC - verbose network heartbeat for finding drops and freezes (28 Dec 2026, temporary).
//Every second, from the last CPU, one UDP datagram to the configured test receiver (10.0.0.154:9999): uptime,
//mouse, frame counters, firewall drops, the ARP table, the main tasks' run counts, and every
//new line of the SSH log and of the firewall's drop list.
I64 beat2_slot=-1;
U0 Beat2Task(I64)
{
  U8 *buf=MAlloc(1500),*p,st[16];
  I64 i,ssh_seen=0,n,fw_seen=fw.log_next,ref;
  CTask *t,*t0;
  CFwDrop *d;
  while (TRUE) {
    p=buf;
    ref=0;
    for (i=0;i<NETR_NUM;i++)
      ref+=net.refused[i];
    StrPrint(p,"%d ms %d,%d ip %X up %d sent %d got %d cdrop %d unw %d ref %d conf %d fw in %d out %d |",
	  cnts.jiffies,ms.pos.x,ms.pos.y,net.ip,net.up,net.sent,net.got,net.card_drops,
	  net.unwanted,ref,net.conflicts,fw.drops_in,fw.drops_out);
    p+=StrLen(p);
    for (i=0;i<NET_ARP_NUM;i++)
      if (net.arp[i].ip) {
	StrPrint(p," arp %s=%X",NetIPSt(st,net.arp[i].ip),net.arp[i].mac);
	p+=StrLen(p);
      }
    StrCpy(p," |");
    p+=2;
    for (i=0;i<mp_cnt;i++) {
      t0=cpu_structs[i].seth_task;
      t=t0;
      n=0;
      do {
	if (!StrCmp(t->task_name,"Net") || !StrCmp(t->task_name,"SSH") ||
	      !StrCmp(t->task_name,"Window Mgr")) {
	  StrPrint(p," %s=%d",t->task_name,t->swap_cnter);
	  p+=StrLen(p);
	}
	t=t->next_task;
      } while (t!=t0 && n++<64);
    }
    while (fw_seen!=fw.log_next && p-buf<1200) {	//New firewall drops
      d=&fw_log[fw_seen];
      if (d->out)
	StrPrint(p," | FW out %d %s:%d",d->proto,NetIPSt(st,d->ip),d->port);
      else
	StrPrint(p," | FW in %d %s:%d",d->proto,NetIPSt(st,d->ip),d->port);
      p+=StrLen(p);
      fw_seen=(fw_seen+1)%FW_LOG_NUM;
    }
    if (ssh_log) {				//New SSH log text
      n=StrLen(ssh_log);
      if (n<ssh_seen)
	ssh_seen=0;			//The log was halved
      if (n>ssh_seen && p-buf<1200) {
	StrPrint(p," | SSH ");
	p+=StrLen(p);
	i=MinI64(n-ssh_seen,1400-(p-buf));
	MemCpy(p,ssh_log+ssh_seen,i);
	p+=i;
	ssh_seen+=i;
      }
    }
    if (beat2_slot>=0)
      NetUDPSend(beat2_slot,buf,p-buf);
    Sleep(1000);
  }
}
beat2_slot=NetUDPOpen(0x0A00009A,9999);
Spawn(&Beat2Task,NULL,"Beat2",mp_cnt-1);
"beat2 started, slot %d\n",beat2_slot;

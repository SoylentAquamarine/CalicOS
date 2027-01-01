//NetBoot.HC - runs in the Adam task after the drivers and network are loaded (desktop mode).
//Starts the network in its own task, so the desktop doesn't wait, and puts what happened
//into boot_net_txt, which the BootLog task (BootLog.HC) writes to BootLog.TXT on the stick.
//If ::/etc/ssh/Keys.HC exists (the build puts it there), the SSH server is loaded and started too.

Bool net_boot_ssh=FALSE;
if (FileFind("::/etc/ssh/Keys.HC")) {
  try {
    ExeFile("::/System/Network/Ssh/MakeSsh.HC");
    net_boot_ssh=TRUE;
  } catch
    Fs->catch_except=TRUE;
}

try	//Settings > Updates. After SSH, which loads the same arithmetic.
  ExeFile("::/System/Update/MakeUpdate.HC");
catch
  Fs->catch_except=TRUE;

try	//The SSH client: Ssh("user@address"); After the two above
  ExeFile("::/System/Network/Ssh/MakeSshOut.HC");
catch
  Fs->catch_except=TRUE;

try	//The test worker. It does nothing unless this computer has an address and a key for it.
  ExeFile("::/System/Worker/MakeWorker.HC");
catch
  Fs->catch_except=TRUE;

U8 *boot_net_first="Network: starting\n";

U0 NetBootNote()
{
  CHwDev *hw=hw_dev_head.next;
  U8 *s=CAlloc(16384),st[16],*dn,*sl,live[4096],*old;
  I64 i;
  CHashGlblVar *v;
  CatPrint(s,"Network:\n");
  while (hw!=&hw_dev_head) {
    if (hw->bus_type==HW_BUS_PCI && hw->base_code==2) {	//Network controllers
      dn="none";
      if (hw->driver)
	dn=hw->driver->name;
      CatPrint(s,"  card %02X:%02X.%X %04X:%04X rev %02X io %X driver %s\n",
	    hw->bus,hw->dev,hw->fun,hw->vendor,hw->dev_id,hw->rev,hw->io,
	    dn);
    }
    hw=hw->next;
  }
  if (*rtl_diag)
    CatPrint(s,"  RTL8168: %s\n",rtl_diag);
  if (*nf_diag)
    CatPrint(s,"  NForce: %s; received %d good, %d bad\n",nf_diag,nf_rx_got,nf_rx_bad);
  if (net.hw && !StrCmp(net.hw->driver->name,"RTL8168")) {
    RTL8168Live(net.hw,live);
    CatPrint(s,"  RTL8168 now: %s\n",live);
  }
  CatPrint(s,"  card drops %d, unwanted %d\n",net.card_drops,net.unwanted);
  CatPrint(s,"  refused:");
  for (i=0;i<NETR_NUM;i++)
    CatPrint(s," %d",net.refused[i]);
  CatPrint(s,"\n");
  if (net.hw && !StrCmp(net.hw->driver->name,"RTL8168"))
    CatPrint(s,"  first frames (status:bytes):\n%s",rtl_dump);
  if (net.up) {
    CatPrint(s,"  up, address %s",NetIPSt(st,net.ip));
    CatPrint(s,", gateway %s",NetIPSt(st,net.gate));
    CatPrint(s,", sent %d got %d\n",net.sent,net.got);
  } else
    CatPrint(s,"  down\n");
  if (*net_cfg_msg)
    CatPrint(s,"  %s\n",net_cfg_msg);
  CatPrint(s,"  time: %s\n",ntp_last);
  if (v=HashFind("ssh_log",adam_task->hash_table,HTT_GLBL_VAR))	//Only if SSH is loaded
    if (MemCpy(&sl,v->data_addr,8) && sl)
      CatPrint(s,"SSH:\n%s",sl);
  old=boot_net_txt;
  boot_net_txt=s;
  if (old && old!=boot_net_first)
    Free(old);
}

U0 NetBootNoteTry()
{//Memory can be full just now. Uncaught, that stopped the whole machine: the note waits a turn.
  try
    NetBootNote;
  catch
    Fs->catch_except=TRUE;
}

U0 NetBootTask(I64 dummy=0)
{
  Bool time_set=FALSE;
  I64 time_tries=0;
  no_warn dummy;
  Silent;		//No window: nothing to print to
  boot_net_txt=boot_net_first;
  NetUp;
  if (net_boot_ssh)
    ExePutS("SshStart;");
  NetBootNoteTry;
  while (TRUE) {	//Keep the note current: the address may come later. BootLog writes it.
    if (!time_set && time_tries<6 && net.ip) {	//The clock, once, when there is an address
      time_tries++;
      time_set=NetTime(TRUE);
    }
    Sleep(10000);
    NetBootNoteTry;
  }
}

Spawn(&NetBootTask,NULL,"NetBoot");

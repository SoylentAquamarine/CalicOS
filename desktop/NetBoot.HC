//NetBoot.HC - runs in the Adam task after the drivers and network are loaded (desktop mode).
//Starts the network in its own task, so the desktop doesn't wait, and puts what happened
//into boot_net_txt, which BootLog.HC writes to BootLog.TXT on the stick.

U0 NetBootNote()
{
  CHwDev *hw=hw_dev_head.next;
  U8 *s=CAlloc(4096),st[16],*dn;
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
  CatPrint(s,"  RTL8168: %s\n",rtl_diag);
  if (net.up) {
    CatPrint(s,"  up, address %s",NetIPSt(st,net.ip));
    CatPrint(s,", gateway %s",NetIPSt(st,net.gate));
    CatPrint(s,", sent %d got %d\n",net.sent,net.got);
  } else
    CatPrint(s,"  down\n");
  if (*net_cfg_msg)
    CatPrint(s,"  %s\n",net_cfg_msg);
  boot_net_txt=s;	//Old text is leaked on purpose: a few KB, a few times
}

U0 NetBootTask(I64 dummy=0)
{
  no_warn dummy;
  Silent;		//No window: nothing to print to
  boot_net_txt="Network: starting\n";
  NetUp;
  NetBootNote;
  BootLogSave;
  while (TRUE) {	//Keep the log current: the address may come later
    Sleep(30000);
    NetBootNote;
  }
}

Spawn(&NetBootTask,NULL,"NetBoot");
